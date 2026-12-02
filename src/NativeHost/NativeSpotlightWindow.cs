using System;
using System.Collections.Generic;
using System.Data;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;

namespace Win11OptimizerPro {
    internal sealed class SpotlightEntry {
        public string Display { get; set; }
        public string Name { get; set; }
        public string Path { get; set; }
        public bool IsUri { get; set; }
        public bool IsCalc { get; set; }
        public string CalcResult { get; set; }
        public override string ToString() { return Display; }
    }

    internal static class NativeSpotlightWindow {
        private static Window _currentWin;
        private static List<SpotlightEntry> _cache;

        public static void Show() {
            if (_currentWin != null && _currentWin.IsVisible) {
                try { _currentWin.Activate(); } catch {}
                return;
            }

            string xaml = @"
<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
        xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
        Title=""Spotlight 빠른 검색"" Width=""540"" SizeToContent=""Height""
        WindowStartupLocation=""Manual"" Left=""-32000"" Top=""-32000""
        WindowStyle=""None"" AllowsTransparency=""True"" Background=""Transparent""
        Topmost=""True"" ShowInTaskbar=""False"" ResizeMode=""NoResize""
        FontFamily=""Malgun Gothic"">
    <Border CornerRadius=""16"" Background=""#F20F172A"" BorderBrush=""#8838BDF8"" BorderThickness=""1.4"" Padding=""14"">
        <StackPanel>
            <Grid Margin=""0,0,0,8"">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width=""Auto""/>
                    <ColumnDefinition Width=""*""/>
                    <ColumnDefinition Width=""Auto""/>
                </Grid.ColumnDefinitions>
                <TextBlock Grid.Column=""0"" Text=""🔍"" FontSize=""18"" VerticalAlignment=""Center"" Margin=""0,0,10,0""/>
                <TextBox x:Name=""TxtSpotQuery"" Grid.Column=""1"" Height=""34"" FontSize=""15"" FontWeight=""SemiBold""
                         Background=""#1E293B"" Foreground=""#F8FAFC"" CaretBrush=""#38BDF8""
                         BorderBrush=""#334155"" BorderThickness=""1"" Padding=""10,5"" VerticalContentAlignment=""Center""/>
                <TextBlock Grid.Column=""2"" Text=""ESC 닫기"" Foreground=""#64748B"" FontSize=""10.5"" VerticalAlignment=""Center"" Margin=""10,0,0,0""/>
            </Grid>
            <ListBox x:Name=""LstSpotResults"" MaxHeight=""310"" Background=""#162033"" Foreground=""#F1F5F9""
                     BorderBrush=""#334155"" BorderThickness=""1"" FontSize=""12.5"" Padding=""3""
                     ScrollViewer.HorizontalScrollBarVisibility=""Disabled""/>
        </StackPanel>
    </Border>
</Window>";

            Window win = (Window)XamlReader.Parse(xaml);
            _currentWin = win;

            TextBox txtQ = (TextBox)win.FindName("TxtSpotQuery");
            ListBox lst = (ListBox)win.FindName("LstSpotResults");

            EnsureCache();

            Action filterFn = delegate {
                string q = (txtQ.Text ?? "").Trim();
                lst.Items.Clear();

                if (!string.IsNullOrEmpty(q) && Regex.IsMatch(q, @"^[\d\.\+\-\*\/\(\)\s]+$") && Regex.IsMatch(q, @"[\+\-\*\/]")) {
                    try {
                        object val = new DataTable().Compute(q, null);
                        if (val != null) {
                            string res = Convert.ToString(val);
                            lst.Items.Add(new SpotlightEntry {
                                Display = string.Format("🧮  계산 결과:  {0}  =  {1}   (Enter 복사)", q, res),
                                Name = res,
                                IsCalc = true,
                                CalcResult = res
                            });
                        }
                    } catch {}
                }

                int count = 0;
                foreach (SpotlightEntry item in _cache) {
                    if (string.IsNullOrEmpty(q) || item.Name.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0) {
                        lst.Items.Add(item);
                        count++;
                        if (count >= 16) break;
                    }
                }
                if (lst.Items.Count > 0) lst.SelectedIndex = 0;
            };

            Action launchSelected = delegate {
                SpotlightEntry sel = lst.SelectedItem as SpotlightEntry;
                if (sel == null) return;
                if (sel.IsCalc) {
                    try { Clipboard.SetText(sel.CalcResult); } catch {}
                    win.Close();
                    return;
                }
                win.Close();
                if (sel.IsUri) {
                    try {
                        ProcessStartInfo psi = new ProcessStartInfo(sel.Path);
                        psi.UseShellExecute = true;
                        Process.Start(psi);
                    } catch {}
                } else {
                    WidgetCommon.StartAppNormal(sel.Path);
                }
            };

            txtQ.TextChanged += delegate { filterFn(); };
            txtQ.PreviewKeyDown += delegate(object s, KeyEventArgs e) {
                if (e.Key == Key.Escape) {
                    win.Close();
                    e.Handled = true;
                } else if (e.Key == Key.Down) {
                    if (lst.Items.Count > 0) lst.SelectedIndex = Math.Min(lst.Items.Count - 1, lst.SelectedIndex + 1);
                    e.Handled = true;
                } else if (e.Key == Key.Up) {
                    if (lst.Items.Count > 0) lst.SelectedIndex = Math.Max(0, lst.SelectedIndex - 1);
                    e.Handled = true;
                } else if (e.Key == Key.Enter) {
                    launchSelected();
                    e.Handled = true;
                }
            };
            lst.MouseDoubleClick += delegate { launchSelected(); };
            win.Deactivated += delegate {
                try { win.Close(); } catch {}
            };
            win.Closed += delegate {
                if (_currentWin == win) _currentWin = null;
            };
            win.ContentRendered += delegate {
                try {
                    System.Windows.Forms.Screen curScr = System.Windows.Forms.Screen.FromPoint(System.Windows.Forms.Cursor.Position);
                    System.Drawing.Rectangle area = curScr.WorkingArea;
                    long hwnd = new WindowInteropHelper(win).Handle.ToInt64();
                    int[] wr = SystemToolsHelper.GetWindowPhysicalRect(hwnd);
                    if (wr != null && wr.Length == 4) {
                        int sw = wr[2] - wr[0];
                        int tx = area.Left + Math.Max(8, (area.Width - sw) / 2);
                        int ty = area.Top + Math.Max(24, (int)(area.Height * 0.16));
                        SystemToolsHelper.MoveWindowPhysical(hwnd, tx, ty);
                    }
                } catch {}
            };

            filterFn();
            win.Show();
            try { win.Activate(); txtQ.Focus(); } catch {}
        }

        private static void EnsureCache() {
            if (_cache != null && _cache.Count > 0) return;
            _cache = new List<SpotlightEntry>();
            string winDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
            object[,] sysTools = new object[,] {
                { "시스템", "Windows 설정", "ms-settings:", true },
                { "시스템", "제어판", "control.exe", false },
                { "시스템", "장치 관리자", "devmgmt.msc", false },
                { "시스템", "디스크 관리", "diskmgmt.msc", false },
                { "시스템", "서비스 관리", "services.msc", false },
                { "시스템", "작업 관리자", Path.Combine(winDir, @"System32\Taskmgr.exe"), false },
                { "도구", "PowerShell", Path.Combine(winDir, @"System32\WindowsPowerShell\v1.0\powershell.exe"), false },
                { "도구", "명령 프롬프트 (CMD)", Path.Combine(winDir, @"System32\cmd.exe"), false },
                { "도구", "그림판", "mspaint.exe", false },
                { "도구", "캡처 도구", "ms-screenclip:", true },
                { "시스템", "휴지통 열기", "shell:RecycleBinFolder", true }
            };
            for (int i = 0; i < sysTools.GetLength(0); i++) {
                _cache.Add(new SpotlightEntry {
                    Display = string.Format("[{0}]  {1}", sysTools[i, 0], sysTools[i, 1]),
                    Name = (string)sysTools[i, 1],
                    Path = (string)sysTools[i, 2],
                    IsUri = (bool)sysTools[i, 3]
                });
            }

            HashSet<string> seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            string[] dirs = new string[] {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonStartMenu), "Programs"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.StartMenu), "Programs"),
                Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory)
            };
            foreach (string dir in dirs) {
                if (!Directory.Exists(dir)) continue;
                try {
                    foreach (string lnk in Directory.GetFiles(dir, "*.lnk", SearchOption.AllDirectories)) {
                        string nm = Path.GetFileNameWithoutExtension(lnk);
                        if (string.IsNullOrWhiteSpace(nm) || nm.IndexOf("Uninstall", StringComparison.OrdinalIgnoreCase) >= 0) continue;
                        if (seen.Add(nm)) {
                            _cache.Add(new SpotlightEntry {
                                Display = "[앱]  " + nm,
                                Name = nm,
                                Path = lnk,
                                IsUri = false
                            });
                        }
                    }
                } catch {}
            }
        }
    }
}
