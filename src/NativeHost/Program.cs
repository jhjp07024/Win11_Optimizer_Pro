using System;
using System.IO;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using System.Management.Automation;
using System.Management.Automation.Runspaces;

namespace Win11OptimizerPro {
    internal static class Program {
        [STAThread]
        private static int Main(string[] args) {
            try {
                bool isHudOnly = false;
                bool isDockOnly = false;
                if (args != null) {
                    foreach (string a in args) {
                        if (string.Equals(a, "-HudOnly", StringComparison.OrdinalIgnoreCase) ||
                            string.Equals(a, "/HudOnly", StringComparison.OrdinalIgnoreCase)) {
                            isHudOnly = true;
                        } else if (string.Equals(a, "-DockOnly", StringComparison.OrdinalIgnoreCase) ||
                                   string.Equals(a, "/DockOnly", StringComparison.OrdinalIgnoreCase)) {
                            isDockOnly = true;
                        }
                    }
                }

                // 위젯 단독 실행 시 PowerShell 런타임을 전혀 로드하지 않고 순수 C# WPF 네이티브로 즉시 기동 (~0.1초, ~30MB RAM)
                if (isHudOnly || isDockOnly) {
                    NativeWidgetHost.RunStandalone(isHudOnly, isDockOnly);
                    return 0;
                }

                string scriptText = LoadEmbeddedScript("Win11_Optimizer_GUI.ps1");
                if (string.IsNullOrEmpty(scriptText)) {
                    MessageBox.Show(
                        "내장된 애플리케이션 리소스(Win11_Optimizer_GUI.ps1)를 찾을 수 없습니다.",
                        "Win11_Optimizer_Pro",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Error);
                    return 1;
                }

                InitialSessionState iss = InitialSessionState.CreateDefault();
                using (Runspace runspace = RunspaceFactory.CreateRunspace(iss)) {
                    runspace.ApartmentState = ApartmentState.STA;
                    runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                    runspace.Open();

                    using (PowerShell ps = PowerShell.Create()) {
                        ps.Runspace = runspace;
                        ps.AddScript(scriptText);
                        ps.Invoke();

                        if (ps.HadErrors && ps.Streams.Error.Count > 0) {
                            ErrorRecord firstErr = ps.Streams.Error[0];
                            if (firstErr != null && firstErr.Exception != null) {
                                // Only show fatal startup errors when no UI window stayed open
                                string msg = firstErr.Exception.Message;
                                if (!string.IsNullOrEmpty(msg) &&
                                    msg.IndexOf("PipelineStopped", StringComparison.OrdinalIgnoreCase) < 0) {
                                    // Non-fatal script errors are handled inside the WPF app's Write-UiLog
                                }
                            }
                        }
                    }
                    runspace.Close();
                }
                return 0;
            } catch (Exception ex) {
                MessageBox.Show(
                    "Win11_Optimizer_Pro 실행 중 오류가 발생했습니다:\n\n" + ex.Message,
                    "Win11_Optimizer_Pro 오류",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return 1;
            }
        }

        private static string LoadEmbeddedScript(string resourceName) {
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream stream = asm.GetManifestResourceStream(resourceName)) {
                if (stream == null) {
                    return null;
                }
                using (StreamReader reader = new StreamReader(stream, Encoding.UTF8, true)) {
                    return reader.ReadToEnd();
                }
            }
        }
    }
}
