using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Win11OptimizerPro {
    public class DockItemData {
        public string Name { get; set; }
        public string Path { get; set; }
    }

    public class DockSettingsData {
        public bool AutoHide { get; set; }
        public double AutoHideDelaySec { get; set; }
        public bool HideTaskbarCompletely { get; set; }
        public bool ShowTaskbarTrayBar { get; set; }

        public DockSettingsData() {
            AutoHide = true;
            AutoHideDelaySec = 1.5;
            HideTaskbarCompletely = false;
            ShowTaskbarTrayBar = true;
        }
    }

    public class HudSettingsData {
        public bool IsCollapsed { get; set; }
        public double Opacity { get; set; }
        public bool IsPinned { get; set; }
        public HudSettingsData() {
            IsCollapsed = false;
            Opacity = 0.88;
            IsPinned = false;
        }
    }

    public class HudWeatherConfig {
        public string Mode { get; set; }
        public string City { get; set; }
        public double Lat { get; set; }
        public double Lon { get; set; }
        public HudWeatherConfig() { Mode = "auto"; City = ""; }
    }

    public class WeatherSnapshot {
        public string Icon { get; set; }
        public string City { get; set; }
        public double Temp { get; set; }
        public string Desc { get; set; }
        public int Humidity { get; set; }
        public double Wind { get; set; }
        public bool Valid { get; set; }
        public DateTime FetchedUtc { get; set; }
    }

    internal static class WidgetCommon {
        [DllImport("gdi32.dll")]
        private static extern bool DeleteObject(IntPtr hObject);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        public struct MEMORYSTATUSEX {
            public uint dwLength;
            public uint dwMemoryLoad;
            public ulong ullTotalPhys;
            public ulong ullAvailPhys;
            public ulong ullTotalPageFile;
            public ulong ullAvailPageFile;
            public ulong ullTotalVirtual;
            public ulong ullAvailVirtual;
            public ulong ullAvailExtendedVirtual;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

        private static readonly Dictionary<string, SolidColorBrush> _brushCache = new Dictionary<string, SolidColorBrush>(StringComparer.OrdinalIgnoreCase);
        private static readonly Dictionary<string, ImageSource> _iconCache = new Dictionary<string, ImageSource>(StringComparer.OrdinalIgnoreCase);
        private static readonly JavaScriptSerializer _json = new JavaScriptSerializer { MaxJsonLength = 4 * 1024 * 1024 };

        public static string ScriptDir {
            get {
                try {
                    string baseDir = AppDomain.CurrentDomain.BaseDirectory;
                    if (!string.IsNullOrEmpty(baseDir)) return baseDir.TrimEnd('\\');
                } catch {}
                return Environment.CurrentDirectory;
            }
        }

        public static SolidColorBrush GetBrush(string hex) {
            if (string.IsNullOrEmpty(hex)) hex = "#FFFFFFFF";
            SolidColorBrush b;
            if (_brushCache.TryGetValue(hex, out b)) return b;
            try {
                System.Windows.Media.Color c = (System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString(hex);
                b = new SolidColorBrush(c);
                b.Freeze();
                _brushCache[hex] = b;
                return b;
            } catch {
                return System.Windows.Media.Brushes.Transparent;
            }
        }

        public static ImageSource GetWpfIconFromPath(string filePath) {
            if (string.IsNullOrWhiteSpace(filePath)) return null;
            string key = filePath.Trim().ToLowerInvariant();
            ImageSource cached;
            if (_iconCache.TryGetValue(key, out cached)) return cached;

            try {
                string target = filePath;
                if (target.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase) && File.Exists(target)) {
                    string resolved = ResolveShortcutTarget(target);
                    if (!string.IsNullOrEmpty(resolved) && File.Exists(resolved)) target = resolved;
                }
                if (!File.Exists(target)) return null;

                using (Icon ico = Icon.ExtractAssociatedIcon(target)) {
                    if (ico == null) return null;
                    using (Bitmap bmp = ico.ToBitmap()) {
                        IntPtr hBmp = bmp.GetHbitmap();
                        try {
                            BitmapSource src = Imaging.CreateBitmapSourceFromHBitmap(
                                hBmp, IntPtr.Zero, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
                            src.Freeze();
                            _iconCache[key] = src;
                            return src;
                        } finally {
                            DeleteObject(hBmp);
                        }
                    }
                }
            } catch {
                return null;
            }
        }

        public static string ResolveShortcutTarget(string lnkPath) {
            try {
                Type t = Type.GetTypeFromProgID("WScript.Shell");
                if (t == null) return null;
                object shell = Activator.CreateInstance(t);
                object sc = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { lnkPath });
                string target = sc.GetType().InvokeMember("TargetPath", BindingFlags.GetProperty, null, sc, null) as string;
                Marshal.ReleaseComObject(sc);
                Marshal.ReleaseComObject(shell);
                return target;
            } catch {
                return null;
            }
        }

        public static string GetDockProcessName(string filePath) {
            if (string.IsNullOrWhiteSpace(filePath)) return "";
            try {
                string target = filePath;
                if (target.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase) && File.Exists(target)) {
                    string r = ResolveShortcutTarget(target);
                    if (!string.IsNullOrEmpty(r)) target = r;
                }
                string ext = Path.GetExtension(target);
                if (!string.IsNullOrEmpty(ext) && ext.Equals(".exe", StringComparison.OrdinalIgnoreCase)) {
                    return Path.GetFileNameWithoutExtension(target);
                }
            } catch {}
            return "";
        }

        public static bool TestAutoTaskScheduled(string taskName) {
            try {
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\" + taskName)) {
                    if (k != null) return true;
                }
            } catch {}
            try {
                string taskFile = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\Tasks\" + taskName);
                if (File.Exists(taskFile)) return true;
            } catch {}
            return false;
        }

        public static bool SetAutoTaskStartup(string taskName, string argFlag, bool enable) {
            try {
                string exePath = Process.GetCurrentProcess().MainModule.FileName;
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "schtasks.exe");
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.WindowStyle = ProcessWindowStyle.Hidden;

                if (enable) {
                    string tr = string.Format("\\\"{0}\\\" {1}", exePath, argFlag);
                    psi.Arguments = string.Format("/Create /TN \"{0}\" /TR \"{1}\" /SC ONLOGON /RL HIGHEST /F", taskName, tr);
                } else {
                    psi.Arguments = string.Format("/Delete /TN \"{0}\" /F", taskName);
                }
                using (Process p = Process.Start(psi)) {
                    if (p != null) p.WaitForExit(5000);
                }
                return TestAutoTaskScheduled(taskName);
            } catch {
                return false;
            }
        }

        public static void StartAppNormal(string filePath) {
            if (string.IsNullOrWhiteSpace(filePath)) return;
            try {
                bool ok = SystemToolsHelper.StartProcessNormal(filePath, "", "");
                if (!ok) {
                    ProcessStartInfo psi = new ProcessStartInfo(filePath);
                    psi.UseShellExecute = true;
                    Process.Start(psi);
                }
            } catch {}
        }

        public static void StartAppAdmin(string filePath) {
            if (string.IsNullOrWhiteSpace(filePath)) return;
            try {
                ProcessStartInfo psi = new ProcessStartInfo(filePath);
                psi.UseShellExecute = true;
                psi.Verb = "runas";
                Process.Start(psi);
            } catch {}
        }

        public static T LoadJson<T>(string filePath) where T : new() {
            try {
                if (File.Exists(filePath)) {
                    string raw = File.ReadAllText(filePath, Encoding.UTF8);
                    if (!string.IsNullOrWhiteSpace(raw)) {
                        T obj = _json.Deserialize<T>(raw);
                        if (obj != null) return obj;
                    }
                }
            } catch {}
            return new T();
        }

        public static void SaveJson(string filePath, object obj) {
            try {
                string raw = _json.Serialize(obj);
                File.WriteAllText(filePath, raw, new UTF8Encoding(false));
            } catch {}
        }

        public static List<DockItemData> LoadDockItems() {
            string path = Path.Combine(ScriptDir, "dock_items.json");
            List<DockItemData> list = new List<DockItemData>();
            try {
                if (File.Exists(path)) {
                    string raw = File.ReadAllText(path, Encoding.UTF8);
                    if (!string.IsNullOrWhiteSpace(raw)) {
                        DockItemData[] arr = _json.Deserialize<DockItemData[]>(raw);
                        if (arr != null) {
                            foreach (DockItemData it in arr) {
                                if (it != null && !string.IsNullOrWhiteSpace(it.Path)) list.Add(it);
                            }
                        }
                    }
                }
            } catch {}

            if (list.Count == 0) {
                string winDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
                string[,] defaults = new string[,] {
                    { "탐색기", Path.Combine(winDir, "explorer.exe") },
                    { "메모장", Path.Combine(winDir, @"System32\notepad.exe") },
                    { "계산기", Path.Combine(winDir, @"System32\calc.exe") },
                    { "Chrome", @"C:\Program Files\Google\Chrome\Application\chrome.exe" },
                    { "Edge",   @"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" }
                };
                for (int i = 0; i < defaults.GetLength(0); i++) {
                    if (File.Exists(defaults[i, 1])) {
                        list.Add(new DockItemData { Name = defaults[i, 0], Path = defaults[i, 1] });
                    }
                }
            }
            return list;
        }

        public static void SaveDockItems(List<DockItemData> items) {
            string path = Path.Combine(ScriptDir, "dock_items.json");
            SaveJson(path, items);
        }

        public static DockSettingsData LoadDockSettings() {
            string path = Path.Combine(ScriptDir, "dock_settings.json");
            DockSettingsData cfg = LoadJson<DockSettingsData>(path);
            if (cfg.AutoHideDelaySec < 0.5 || cfg.AutoHideDelaySec > 30.0) cfg.AutoHideDelaySec = 1.5;
            return cfg;
        }

        public static void SaveDockSettings(DockSettingsData cfg) {
            string path = Path.Combine(ScriptDir, "dock_settings.json");
            SaveJson(path, cfg);
        }

        public static HudSettingsData LoadHudSettings() {
            return LoadJson<HudSettingsData>(Path.Combine(ScriptDir, "hud_settings.json"));
        }

        public static void SaveHudSettings(HudSettingsData cfg) {
            SaveJson(Path.Combine(ScriptDir, "hud_settings.json"), cfg);
        }

        public static HudWeatherConfig LoadWeatherConfig() {
            return LoadJson<HudWeatherConfig>(Path.Combine(ScriptDir, "hud_weather.json"));
        }

        public static void SaveWeatherConfig(HudWeatherConfig cfg) {
            SaveJson(Path.Combine(ScriptDir, "hud_weather.json"), cfg);
            _cachedWeather = null;
        }

        private static WeatherSnapshot _cachedWeather;
        private static readonly object _weatherLock = new object();

        // 멀티 모니터 앱 독이 공유하는 경량 CPU/RAM 샘플러 (중복 PerformanceCounter 방지)
        private static PerformanceCounter _sharedCpuCounter;
        private static bool _sharedCpuInitStarted;
        private static volatile int _sharedCpuPct;
        private static DateTime _lastSharedSampleUtc = DateTime.MinValue;
        private static bool _sharedCpuBusy;

        public static void GetQuickCpuRam(out int cpuPct, out int ramPct, out double usedGb, out double totalGb) {
            if (!_sharedCpuInitStarted) {
                _sharedCpuInitStarted = true;
                System.Threading.ThreadPool.QueueUserWorkItem(delegate {
                    try {
                        _sharedCpuCounter = new PerformanceCounter("Processor", "% Processor Time", "_Total", true);
                        _sharedCpuCounter.NextValue();
                    } catch {}
                });
            }
            if (!_sharedCpuBusy && _sharedCpuCounter != null && (DateTime.UtcNow - _lastSharedSampleUtc).TotalSeconds >= 1.4) {
                _sharedCpuBusy = true;
                _lastSharedSampleUtc = DateTime.UtcNow;
                System.Threading.ThreadPool.QueueUserWorkItem(delegate {
                    try {
                        int v = (int)Math.Round(_sharedCpuCounter.NextValue());
                        if (v < 0) v = 0; if (v > 100) v = 100;
                        _sharedCpuPct = v;
                    } catch {}
                    finally { _sharedCpuBusy = false; }
                });
            }
            cpuPct = _sharedCpuPct;
            ramPct = 0; usedGb = 0; totalGb = 0;
            try {
                MEMORYSTATUSEX ms = new MEMORYSTATUSEX();
                ms.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
                if (GlobalMemoryStatusEx(ref ms)) {
                    ramPct = (int)ms.dwMemoryLoad;
                    totalGb = ms.ullTotalPhys / (1024.0 * 1024.0 * 1024.0);
                    usedGb  = (ms.ullTotalPhys - ms.ullAvailPhys) / (1024.0 * 1024.0 * 1024.0);
                }
            } catch {}
        }

        public static void DecodeWmoCode(int code, out string icon, out string desc) {
            if (code == 0) { icon = "☀️"; desc = "맑음"; return; }
            if (code <= 3) { icon = "⛅"; desc = "구름 조금"; return; }
            if (code == 45 || code == 48) { icon = "🌫️"; desc = "안개"; return; }
            if (code >= 51 && code <= 67) { icon = "🌧️"; desc = "비"; return; }
            if (code >= 71 && code <= 77) { icon = "❄️"; desc = "눈"; return; }
            if (code >= 80 && code <= 82) { icon = "🌦️"; desc = "소나기"; return; }
            if (code >= 95) { icon = "⛈️"; desc = "뇌우"; return; }
            icon = "☁️"; desc = "흐림";
        }

        public static void FetchWeatherSharedAsync(bool force, Action<WeatherSnapshot> callback) {
            if (!force && _cachedWeather != null && _cachedWeather.Valid &&
                (DateTime.UtcNow - _cachedWeather.FetchedUtc).TotalMinutes < 15.0) {
                if (callback != null) callback(_cachedWeather);
                return;
            }
            HudWeatherConfig wcfg = LoadWeatherConfig();
            System.Threading.ThreadPool.QueueUserWorkItem(delegate {
                WeatherSnapshot snap = new WeatherSnapshot { Valid = false, Icon = "⛅", City = wcfg.City ?? "", Desc = "" };
                try {
                    System.Net.ServicePointManager.SecurityProtocol =
                        System.Net.SecurityProtocolType.Tls12 | System.Net.SecurityProtocolType.Tls11 | System.Net.SecurityProtocolType.Tls;
                    string city = wcfg.City;
                    double lat = wcfg.Lat;
                    double lon = wcfg.Lon;

                    using (System.Net.WebClient wc = new System.Net.WebClient()) {
                        wc.Encoding = Encoding.UTF8;
                        wc.Headers.Add("User-Agent", "Win11_Optimizer_Pro/8.4");
                        JavaScriptSerializer js = new JavaScriptSerializer();

                        if (!string.Equals(wcfg.Mode, "manual", StringComparison.OrdinalIgnoreCase) || (lat == 0 && lon == 0)) {
                            try {
                                string ipJson = wc.DownloadString("http://ip-api.com/json/?lang=ko");
                                Dictionary<string, object> ipObj = js.Deserialize<Dictionary<string, object>>(ipJson);
                                if (ipObj != null && ipObj.ContainsKey("lat") && ipObj.ContainsKey("lon")) {
                                    lat = Convert.ToDouble(ipObj["lat"], System.Globalization.CultureInfo.InvariantCulture);
                                    lon = Convert.ToDouble(ipObj["lon"], System.Globalization.CultureInfo.InvariantCulture);
                                    city = ipObj.ContainsKey("city") ? Convert.ToString(ipObj["city"]) : "현재 위치";
                                }
                            } catch {
                                lat = 37.5665; lon = 126.9780; city = "서울";
                            }
                        }

                        string url = string.Format(System.Globalization.CultureInfo.InvariantCulture,
                            "https://api.open-meteo.com/v1/forecast?latitude={0:0.####}&longitude={1:0.####}&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m&timezone=auto",
                            lat, lon);
                        string raw = wc.DownloadString(url);
                        Dictionary<string, object> root = js.Deserialize<Dictionary<string, object>>(raw);
                        if (root != null && root.ContainsKey("current")) {
                            Dictionary<string, object> cur = root["current"] as Dictionary<string, object>;
                            if (cur != null) {
                                string ico, desc;
                                DecodeWmoCode(Convert.ToInt32(cur["weather_code"]), out ico, out desc);
                                snap.Icon = ico;
                                snap.City = string.IsNullOrWhiteSpace(city) ? "현재 위치" : city;
                                snap.Temp = Convert.ToDouble(cur["temperature_2m"], System.Globalization.CultureInfo.InvariantCulture);
                                snap.Desc = desc;
                                snap.Humidity = Convert.ToInt32(cur["relative_humidity_2m"]);
                                snap.Wind = Convert.ToDouble(cur["wind_speed_10m"], System.Globalization.CultureInfo.InvariantCulture);
                                snap.Valid = true;
                                snap.FetchedUtc = DateTime.UtcNow;
                                lock (_weatherLock) { _cachedWeather = snap; }
                            }
                        }
                    }
                } catch {}
                if (callback != null) callback(snap);
            });
        }
    }

    public static class NativeWidgetHost {
        private static Action _openMainCallback;
        private static Action _stateChangedCallback;
        private static bool _standaloneMode;

        public static bool IsStandaloneMode { get { return _standaloneMode; } }

        public static void ConfigureCallbacks(Action openMain, Action onStateChanged) {
            _openMainCallback = openMain;
            _stateChangedCallback = onStateChanged;
        }

        public static bool IsHudVisible {
            get { return NativeHudWindow.IsCurrentVisible; }
        }

        public static bool IsDockVisible {
            get { return NativeDockManager.IsAnyVisible; }
        }

        public static bool AnyWidgetVisible {
            get { return IsHudVisible || IsDockVisible; }
        }

        public static bool ToggleHud() {
            bool nowOpen = NativeHudWindow.Toggle();
            NotifyStateChanged();
            return nowOpen;
        }

        public static bool ToggleDock() {
            bool nowOpen = NativeDockManager.Toggle();
            NotifyStateChanged();
            return nowOpen;
        }

        public static void CloseAll() {
            try { NativeHudWindow.CloseCurrent(); } catch {}
            try { NativeDockManager.CloseAll(); } catch {}
            NotifyStateChanged();
        }

        public static void RequestOpenMain() {
            if (!_standaloneMode && _openMainCallback != null) {
                try {
                    _openMainCallback();
                    return;
                } catch {}
            }
            try {
                string exe = Process.GetCurrentProcess().MainModule.FileName;
                ProcessStartInfo psi = new ProcessStartInfo(exe);
                psi.WorkingDirectory = WidgetCommon.ScriptDir;
                psi.UseShellExecute = true;
                Process.Start(psi);
            } catch {}
        }

        internal static void NotifyStateChanged() {
            try {
                if (_stateChangedCallback != null) _stateChangedCallback();
            } catch {}
            if (_standaloneMode && !IsHudVisible && !IsDockVisible) {
                try { Dispatcher.CurrentDispatcher.InvokeShutdown(); } catch {}
            }
        }

        public static void RunStandalone(bool hudOnly, bool dockOnly) {
            _standaloneMode = true;
            if (hudOnly) NativeHudWindow.ShowNew();
            if (dockOnly) NativeDockManager.ShowAll();
            if (AnyWidgetVisible) {
                Dispatcher.Run();
            }
        }
    }
}
