# ==============================================================================
# Windows 11 초기 환경 최적화 · 드라이버 & 필수 앱 · PC 유지보수 · 백업 GUI 툴 (v8.6 Pro)
# - 비동기 Runspace 백그라운드 실행 및 실시간 작업 중지(Cancel) 지원
# - 작업 종료 시 Bg-RestoreButtons 이중 안전 복구(finally + DispatcherTimer) 적용
# - optimizer_config.json 사용자 설정 저장/불러오기 & 외부 apps.json 동적 로딩 지원
# - 실시간 리소스 모니터링 · 적용 상태 자동 감지 · 포맷 백업/마이그레이션 · 고급 유틸리티 통합
# ==============================================================================

# 0. 관리자 권한 자동 승격
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    if (-not [string]::IsNullOrWhiteSpace($PSCommandPath)) {
        try {
            Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`"" -Verb RunAs -ErrorAction Stop
        } catch {
            # UAC 취소 또는 승격 실패 시 안전 종료
        }
    }
    exit
}

$ProgressPreference = 'SilentlyContinue'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

# 실행 기준 경로 및 설정/로그 파일 경로 설정 (.ps1 직접 실행과 ps2exe 컴파일 .exe 모두 호환)
if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $ScriptDir = $PSScriptRoot.TrimEnd('\')
} else {
    $ScriptDir = [System.AppDomain]::CurrentDomain.BaseDirectory.TrimEnd('\')
}
if ([string]::IsNullOrWhiteSpace($ScriptDir)) {
    $ScriptDir = [Environment]::GetFolderPath("Desktop")
}
$LogFilePath    = Join-Path $ScriptDir ("Win11_Optimizer_" + (Get-Date).ToString("yyyyMMdd_HHmmss") + ".log")
$ConfigFilePath = Join-Path $ScriptDir "optimizer_config.json"
$AppsJsonPath   = Join-Path $ScriptDir "apps.json"

# 1. Win32 API 정의 (다중 모니터 주 모니터 판별 및 주사율 일괄 변경)
$win32Code = @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

public class DockWindowInfo {
    public long Hwnd;
    public int Pid;
    public string Title;
    public bool IsMinimized;
}

public class DockRunningApp {
    public string ProcName;
    public string ExePath;
    public string DisplayName;
    public int WindowCount;
    public long FirstHwnd;
}

public class NativeMonitorInfo {
    public string DeviceName;
    public bool IsPrimary;
    public int Left;
    public int Top;
    public int Right;
    public int Bottom;
    public int WorkLeft;
    public int WorkTop;
    public int WorkRight;
    public int WorkBottom;
    public int Width { get { return Right - Left; } }
    public int Height { get { return Bottom - Top; } }
    public int WorkWidth { get { return WorkRight - WorkLeft; } }
    public int WorkHeight { get { return WorkBottom - WorkTop; } }
}

public class DisplayHelper {
    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    public static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);

    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    public static extern bool EnumDisplaySettings(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode);

    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    public static extern int ChangeDisplaySettingsEx(string lpszDeviceName, ref DEVMODE lpDevMode, IntPtr hwnd, uint dwflags, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    public static extern int ChangeDisplaySettingsEx(string lpszDeviceName, IntPtr lpDevMode, IntPtr hwnd, uint dwflags, IntPtr lParam);

    public const int ENUM_CURRENT_SETTINGS = -1;
    public const uint CDS_UPDATEREGISTRY = 0x00000001;
    public const uint CDS_GLOBAL = 0x00000008;
    public const uint CDS_NORESET = 0x10000000;
    public const int DISP_CHANGE_SUCCESSFUL = 0;
    public const int DISPLAY_DEVICE_ATTACHED_TO_DESKTOP = 0x00000001;
    public const int DISPLAY_DEVICE_PRIMARY_DEVICE = 0x00000004;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string DeviceKey;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX;
        public int dmPositionY;
        public int dmDisplayOrientation;
        public int dmDisplayFixedOutput;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
        public int dmICMMethod;
        public int dmICMIntent;
        public int dmMediaType;
        public int dmDitherType;
        public int dmReserved1;
        public int dmReserved2;
        public int dmPanningWidth;
        public int dmPanningHeight;
    }

    public static string[] SetAllMonitorsMaxRefreshRate() {
        List<string> logs = new List<string>();
        bool anyChanged = false;

        DISPLAY_DEVICE d = new DISPLAY_DEVICE();
        d.cb = Marshal.SizeOf(d);

        for (uint devNum = 0; EnumDisplayDevices(null, devNum, ref d, 0); devNum++) {
            if ((d.StateFlags & DISPLAY_DEVICE_ATTACHED_TO_DESKTOP) != 0) {
                string shortName = d.DeviceName.Replace("\\\\.\\", "");
                bool isPrimary = (d.StateFlags & DISPLAY_DEVICE_PRIMARY_DEVICE) != 0;
                string roleTag = isPrimary ? " [주 모니터]" : " [보조 모니터]";

                DEVMODE current = new DEVMODE();
                current.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));

                if (!EnumDisplaySettings(d.DeviceName, ENUM_CURRENT_SETTINGS, ref current)) {
                    logs.Add(string.Format("{0}{1}: 현재 디스플레이 정보를 읽을 수 없습니다.", shortName, roleTag));
                    d.cb = Marshal.SizeOf(d);
                    continue;
                }

                int oldHz = current.dmDisplayFrequency;
                int maxHz = oldHz;

                DEVMODE mode = new DEVMODE();
                mode.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
                int i = 0;
                while (EnumDisplaySettings(d.DeviceName, i, ref mode)) {
                    if (mode.dmPelsWidth == current.dmPelsWidth &&
                        mode.dmPelsHeight == current.dmPelsHeight &&
                        mode.dmBitsPerPel == current.dmBitsPerPel) {
                        if (mode.dmDisplayFrequency > maxHz) {
                            maxHz = mode.dmDisplayFrequency;
                        }
                    }
                    i++;
                }

                if (maxHz == oldHz) {
                    logs.Add(string.Format("{0}{1} ({2}x{3}): 이미 최대 주사율({4}Hz) 상태입니다.", shortName, roleTag, current.dmPelsWidth, current.dmPelsHeight, maxHz));
                } else {
                    current.dmDisplayFrequency = maxHz;
                    current.dmFields = 0x00400000;

                    int res = ChangeDisplaySettingsEx(d.DeviceName, ref current, IntPtr.Zero, CDS_UPDATEREGISTRY | CDS_GLOBAL | CDS_NORESET, IntPtr.Zero);
                    if (res == DISP_CHANGE_SUCCESSFUL) {
                        anyChanged = true;
                        logs.Add(string.Format("{0}{1} ({2}x{3}): 주사율 변경 완료 ({4}Hz -> {5}Hz)", shortName, roleTag, current.dmPelsWidth, current.dmPelsHeight, oldHz, maxHz));
                    } else {
                        logs.Add(string.Format("{0}{1}: 주사율 변경 실패 (오류 코드: {2})", shortName, roleTag, res));
                    }
                }
            }
            d.cb = Marshal.SizeOf(d);
        }

        if (anyChanged) {
            ChangeDisplaySettingsEx(null, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero);
        }

        if (logs.Count == 0) {
            logs.Add("활성화된 모니터를 찾을 수 없습니다.");
        }

        return logs.ToArray();
    }
}

public class SystemToolsHelper {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public class MEMORYSTATUSEX {
        public uint dwLength;
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
        public MEMORYSTATUSEX() {
            this.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct FILETIME {
        public uint dwLowDateTime;
        public uint dwHighDateTime;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct PERFORMANCE_INFORMATION {
        public uint cb;
        public IntPtr CommitTotal;
        public IntPtr CommitLimit;
        public IntPtr CommitPeak;
        public IntPtr PhysicalTotal;
        public IntPtr PhysicalAvailable;
        public IntPtr SystemCache;
        public IntPtr KernelTotal;
        public IntPtr KernelPaged;
        public IntPtr KernelNonpaged;
        public IntPtr PageSize;
        public uint HandleCount;
        public uint ProcessCount;
        public uint ThreadCount;
    }

    [DllImport("psapi.dll", SetLastError = true)]
    public static extern bool GetPerformanceInfo(out PERFORMANCE_INFORMATION pPerformanceInformation, uint cb);

    [DllImport("gdi32.dll", SetLastError = true)]
    public static extern bool DeleteObject(IntPtr hObject);

    public static int GetProcessCount() {
        try {
            PERFORMANCE_INFORMATION pi = new PERFORMANCE_INFORMATION();
            pi.cb = (uint)Marshal.SizeOf(typeof(PERFORMANCE_INFORMATION));
            if (GetPerformanceInfo(out pi, pi.cb)) {
                return (int)pi.ProcessCount;
            }
        } catch {}
        return 0;
    }

    [return: MarshalAs(UnmanagedType.Bool)]
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool GlobalMemoryStatusEx([In, Out] MEMORYSTATUSEX lpBuffer);

    [return: MarshalAs(UnmanagedType.Bool)]
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetSystemTimes(out FILETIME lpIdleTime, out FILETIME lpKernelTime, out FILETIME lpUserTime);

    [return: MarshalAs(UnmanagedType.Bool)]
    [DllImport("psapi.dll", SetLastError = true)]
    public static extern bool EmptyWorkingSet(IntPtr hProcess);

    private static ulong _prevIdle = 0;
    private static ulong _prevKernel = 0;
    private static ulong _prevUser = 0;
    private static bool _hasPrev = false;

    private static ulong ToUInt64(FILETIME ft) {
        return (((ulong)ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
    }

    public static int GetCpuUsagePercent() {
        FILETIME idle, kernel, user;
        if (!GetSystemTimes(out idle, out kernel, out user)) return -1;
        ulong curIdle = ToUInt64(idle);
        ulong curKernel = ToUInt64(kernel);
        ulong curUser = ToUInt64(user);

        if (!_hasPrev) {
            _prevIdle = curIdle; _prevKernel = curKernel; _prevUser = curUser;
            _hasPrev = true;
            return 0;
        }

        ulong diffIdle = curIdle - _prevIdle;
        ulong diffKernel = curKernel - _prevKernel;
        ulong diffUser = curUser - _prevUser;
        _prevIdle = curIdle; _prevKernel = curKernel; _prevUser = curUser;

        ulong total = diffKernel + diffUser;
        if (total == 0) return 0;
        double busy = (double)(total - diffIdle) * 100.0 / (double)total;
        if (busy < 0) busy = 0;
        if (busy > 100) busy = 100;
        return (int)Math.Round(busy);
    }

    public static double[] GetMemorySnapshotGB() {
        MEMORYSTATUSEX mem = new MEMORYSTATUSEX();
        if (!GlobalMemoryStatusEx(mem)) return new double[] { 0, 0, 0, 0 };
        double totalGb = mem.ullTotalPhys / (1024.0 * 1024.0 * 1024.0);
        double availGb = mem.ullAvailPhys / (1024.0 * 1024.0 * 1024.0);
        double usedGb  = totalGb - availGb;
        return new double[] { totalGb, usedGb, availGb, (double)mem.dwMemoryLoad };
    }

    public static int TrimAllWorkingSets() {
        int count = 0;
        System.Diagnostics.Process[] procs = System.Diagnostics.Process.GetProcesses();
        foreach (System.Diagnostics.Process p in procs) {
            try {
                if (p.Id > 4 && EmptyWorkingSet(p.Handle)) {
                    count++;
                }
            } catch {
            } finally {
                try { p.Dispose(); } catch {}
            }
        }
        return count;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct APPBARDATA {
        public uint cbSize;
        public IntPtr hWnd;
        public uint uCallbackMessage;
        public uint uEdge;
        public RECT rc;
        public IntPtr lParam;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [DllImport("shell32.dll", SetLastError = true)]
    public static extern IntPtr SHAppBarMessage(uint dwMessage, ref APPBARDATA pData);

    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);

    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern IntPtr FindWindowEx(IntPtr hwndParent, IntPtr hwndChildAfter, string lpszClass, string lpszWindow);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    public static bool IsTaskbarVisible() {
        try {
            IntPtr h = FindWindow("Shell_TrayWnd", null);
            if (h == IntPtr.Zero) return false;
            return IsWindowVisible(h);
        } catch {
            return true;
        }
    }

    public static bool SetTaskbarCompletelyHidden(bool hide) {
        try {
            if (!hide) {
                RestoreTaskbarAlphaAndHide(false);
            }
            if (hide) {
                SetTaskbarAutoHide(true);
            }
            int cmd = hide ? 0 : 5; // SW_HIDE : SW_SHOW
            IntPtr hMain = FindWindow("Shell_TrayWnd", null);
            if (hMain != IntPtr.Zero) {
                ShowWindow(hMain, cmd);
            }
            IntPtr hSec = IntPtr.Zero;
            while (true) {
                hSec = FindWindowEx(IntPtr.Zero, hSec, "Shell_SecondaryTrayWnd", null);
                if (hSec == IntPtr.Zero) break;
                ShowWindow(hSec, cmd);
            }
            return !IsTaskbarVisible();
        } catch {
            return false;
        }
    }

    public static bool GetTaskbarAutoHide() {
        try {
            APPBARDATA abd = new APPBARDATA();
            abd.cbSize = (uint)Marshal.SizeOf(typeof(APPBARDATA));
            abd.hWnd = FindWindow("Shell_TrayWnd", null);
            IntPtr state = SHAppBarMessage(0x00000004, ref abd); // ABM_GETSTATE
            return ((state.ToInt64() & 0x01) != 0); // ABS_AUTOHIDE
        } catch {
            return false;
        }
    }

    public static bool SetTaskbarAutoHide(bool enable) {
        try {
            APPBARDATA abd = new APPBARDATA();
            abd.cbSize = (uint)Marshal.SizeOf(typeof(APPBARDATA));
            abd.hWnd = FindWindow("Shell_TrayWnd", null);
            abd.lParam = (IntPtr)(enable ? 0x01 : 0x02); // ABS_AUTOHIDE : ABS_ALWAYSONTOP
            SHAppBarMessage(0x0000000A, ref abd); // ABM_SETSTATE
            return GetTaskbarAutoHide();
        } catch {
            return false;
        }
    }

    public static int[] RegisterBottomAppBar(long hwndVal, int screenLeft, int screenTop, int screenRight, int screenBottom, int heightPx, bool flushToBottom) {
        try {
            IntPtr hWnd = new IntPtr(hwndVal);
            if (hWnd == IntPtr.Zero) return null;
            APPBARDATA abd = new APPBARDATA();
            abd.cbSize = (uint)Marshal.SizeOf(typeof(APPBARDATA));
            abd.hWnd = hWnd;
            abd.uCallbackMessage = 0x0400 + 201; // WM_USER + 201
            SHAppBarMessage(0x00000000, ref abd); // ABM_NEW

            abd.uEdge = 3; // ABE_BOTTOM
            abd.rc.Left = screenLeft;
            abd.rc.Right = screenRight;
            abd.rc.Bottom = screenBottom;
            abd.rc.Top = screenBottom - heightPx;
            SHAppBarMessage(0x00000002, ref abd); // ABM_QUERYPOS
            if (flushToBottom) {
                // 작업 표시줄 숨김/자동숨김 시 숨겨진 작업 표시줄 높이(48px)만큼 뜨는 현상 제거 -> 모니터 최하단 밀착 예약
                abd.rc.Bottom = screenBottom;
            }
            abd.rc.Top = abd.rc.Bottom - heightPx;
            SHAppBarMessage(0x00000003, ref abd); // ABM_SETPOS
            return new int[] { abd.rc.Left, abd.rc.Top, abd.rc.Right, abd.rc.Bottom };
        } catch {
            return null;
        }
    }

    public static void UnregisterAppBar(long hwndVal) {
        try {
            IntPtr hWnd = new IntPtr(hwndVal);
            if (hWnd == IntPtr.Zero) return;
            APPBARDATA abd = new APPBARDATA();
            abd.cbSize = (uint)Marshal.SizeOf(typeof(APPBARDATA));
            abd.hWnd = hWnd;
            SHAppBarMessage(0x00000001, ref abd); // ABM_REMOVE
        } catch {}
    }

    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowTextLength(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    public static extern IntPtr GetWindow(IntPtr hWnd, uint uCmd);

    [DllImport("user32.dll", EntryPoint = "GetWindowLong")]
    public static extern int GetWindowLong(IntPtr hWnd, int nIndex);

    [DllImport("user32.dll")]
    public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

    [DllImport("kernel32.dll")]
    public static extern uint GetCurrentThreadId();

    private static Dictionary<long, long> _hwndFirstSeenOrder = new Dictionary<long, long>();
    private static long _nextHwndOrder = 1;
    private static readonly object _hwndOrderLock = new object();

    public static DockWindowInfo[] GetWindowsByProcessName(string procName) {
        List<DockWindowInfo> results = new List<DockWindowInfo>();
        if (string.IsNullOrEmpty(procName)) return results.ToArray();
        try {
            string norm = procName.Trim().ToLowerInvariant();
            if (norm.EndsWith(".exe")) norm = norm.Substring(0, norm.Length - 4);
            bool isExplorer = (norm == "explorer");
            bool isCalc = (norm == "calc" || norm == "calculator" || norm == "calculatorapp");

            Dictionary<uint, long> targetPidStartTicks = new Dictionary<uint, long>();
            Process[] procs = Process.GetProcessesByName(norm);
            for (int i = 0; i < procs.Length; i++) {
                try {
                    long st = 0;
                    try { st = procs[i].StartTime.Ticks; } catch {}
                    targetPidStartTicks[(uint)procs[i].Id] = st;
                } catch {}
                try { procs[i].Dispose(); } catch {}
            }
            if (isCalc) {
                Process[] afh = Process.GetProcessesByName("ApplicationFrameHost");
                for (int i = 0; i < afh.Length; i++) {
                    try {
                        long st = 0;
                        try { st = afh[i].StartTime.Ticks; } catch {}
                        targetPidStartTicks[(uint)afh[i].Id] = st;
                    } catch {}
                    try { afh[i].Dispose(); } catch {}
                }
            }
            if (targetPidStartTicks.Count == 0) return results.ToArray();

            EnumWindows(delegate(IntPtr hWnd, IntPtr lParam) {
                try {
                    if (!IsWindowVisible(hWnd)) return true;
                    uint pid = 0;
                    GetWindowThreadProcessId(hWnd, out pid);
                    if (!targetPidStartTicks.ContainsKey(pid)) return true;

                    int len = GetWindowTextLength(hWnd);
                    if (len <= 0) return true;

                    if (GetWindow(hWnd, 4) != IntPtr.Zero) return true;
                    int exStyle = GetWindowLong(hWnd, -20);
                    if ((exStyle & 0x00000080) != 0 && (exStyle & 0x00040000) == 0) return true;

                    StringBuilder cls = new StringBuilder(128);
                    GetClassName(hWnd, cls, cls.Capacity);
                    string clsName = cls.ToString();
                    if (isExplorer) {
                        if (clsName != "CabinetWClass" && clsName != "ExploreWClass" && clsName != "OperationStatusWindow") return true;
                    }

                    StringBuilder sb = new StringBuilder(len + 2);
                    GetWindowText(hWnd, sb, sb.Capacity);
                    string title = sb.ToString().Trim();
                    if (string.IsNullOrEmpty(title)) return true;

                    if (isCalc && clsName == "ApplicationFrameWindow") {
                        string tl = title.ToLowerInvariant();
                        if (tl.IndexOf("계산기") < 0 && tl.IndexOf("calculator") < 0) return true;
                    }

                    DockWindowInfo info = new DockWindowInfo();
                    info.Hwnd = hWnd.ToInt64();
                    info.Pid = (int)pid;
                    info.Title = title;
                    info.IsMinimized = IsIconic(hWnd);
                    results.Add(info);
                } catch {}
                return true;
            }, IntPtr.Zero);

            // Z-order(최근 클릭순) 대신 실행/생성 순서로 고정 정렬 (창을 클릭해도 썸네일 순서가 뒤바뀌지 않음)
            if (results.Count > 1) {
                lock (_hwndOrderLock) {
                    List<long> unseen = new List<long>();
                    for (int i = 0; i < results.Count; i++) {
                        if (!_hwndFirstSeenOrder.ContainsKey(results[i].Hwnd)) {
                            unseen.Add(results[i].Hwnd);
                        }
                    }
                    if (unseen.Count > 0) {
                        unseen.Sort();
                        for (int i = 0; i < unseen.Count; i++) {
                            _hwndFirstSeenOrder[unseen[i]] = _nextHwndOrder++;
                        }
                    }
                    results.Sort(delegate(DockWindowInfo a, DockWindowInfo b) {
                        long sa = 0, sb = 0;
                        targetPidStartTicks.TryGetValue((uint)a.Pid, out sa);
                        targetPidStartTicks.TryGetValue((uint)b.Pid, out sb);
                        int c = sa.CompareTo(sb);
                        if (c != 0) return c;
                        long oa = 0, ob = 0;
                        _hwndFirstSeenOrder.TryGetValue(a.Hwnd, out oa);
                        _hwndFirstSeenOrder.TryGetValue(b.Hwnd, out ob);
                        return oa.CompareTo(ob);
                    });
                }
            } else if (results.Count == 1) {
                lock (_hwndOrderLock) {
                    if (!_hwndFirstSeenOrder.ContainsKey(results[0].Hwnd)) {
                        _hwndFirstSeenOrder[results[0].Hwnd] = _nextHwndOrder++;
                    }
                }
            }
        } catch {}
        return results.ToArray();
    }

    public static string GetForegroundProcessName() {
        try {
            IntPtr fg = GetForegroundWindow();
            if (fg == IntPtr.Zero) return "";
            uint pid = 0;
            GetWindowThreadProcessId(fg, out pid);
            if (pid == 0) return "";
            using (Process p = Process.GetProcessById((int)pid)) {
                return (p != null && !string.IsNullOrEmpty(p.ProcessName)) ? p.ProcessName : "";
            }
        } catch {
            return "";
        }
    }

    public static bool ActivateWindow(long hwndVal) {
        try {
            IntPtr hWnd = new IntPtr(hwndVal);
            if (hWnd == IntPtr.Zero) return false;
            if (IsIconic(hWnd)) {
                ShowWindow(hWnd, 9); // SW_RESTORE (동기 복원 후 포그라운드 전환)
            } else {
                ShowWindow(hWnd, 5); // SW_SHOW
            }
            IntPtr fg = GetForegroundWindow();
            uint fgPid = 0, tgtPid = 0;
            uint fgTid  = (fg != IntPtr.Zero) ? GetWindowThreadProcessId(fg, out fgPid) : 0;
            uint tgtTid = GetWindowThreadProcessId(hWnd, out tgtPid);
            uint curTid = GetCurrentThreadId();
            bool attFg = false, attTgt = false;
            if (fgTid != 0 && fgTid != curTid) {
                attFg = AttachThreadInput(curTid, fgTid, true);
            }
            if (tgtTid != 0 && tgtTid != curTid && tgtTid != fgTid) {
                attTgt = AttachThreadInput(curTid, tgtTid, true);
            }
            try {
                // HWND_TOP (0), SWP_NOMOVE | SWP_NOSIZE
                SetWindowPos(hWnd, IntPtr.Zero, 0, 0, 0, 0, 0x0001 | 0x0002);
                BringWindowToTop(hWnd);
                bool ok = SetForegroundWindow(hWnd);
                if (!ok) {
                    // Windows 11 포그라운드 잠금 우회: Alt 키 탭 후 재시도
                    keybd_event(0x12, 0, 0, UIntPtr.Zero); // VK_MENU down
                    keybd_event(0x12, 0, 2, UIntPtr.Zero); // VK_MENU up
                    SetForegroundWindow(hWnd);
                }
            } finally {
                if (attTgt) AttachThreadInput(curTid, tgtTid, false);
                if (attFg)  AttachThreadInput(curTid, fgTid, false);
            }
            return true;
        } catch {
            return false;
        }
    }

    [DllImport("dwmapi.dll")]
    public static extern int DwmGetWindowAttribute(IntPtr hwnd, int dwAttribute, out int pvAttribute, int cbAttribute);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, uint dwProcessId);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool QueryFullProcessImageName(IntPtr hProcess, int dwFlags, StringBuilder lpExeName, ref int lpdwSize);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);

    private static string TryGetProcessExePath(uint pid) {
        IntPtr hProc = IntPtr.Zero;
        try {
            hProc = OpenProcess(0x1000, false, pid); // PROCESS_QUERY_LIMITED_INFORMATION
            if (hProc != IntPtr.Zero) {
                StringBuilder sb = new StringBuilder(512);
                int sz = sb.Capacity;
                if (QueryFullProcessImageName(hProc, 0, sb, ref sz) && sz > 0) {
                    return sb.ToString();
                }
            }
        } catch {} finally {
            if (hProc != IntPtr.Zero) { try { CloseHandle(hProc); } catch {} }
        }
        return "";
    }

    public static DockRunningApp[] GetAllRunningApps() {
        Dictionary<string, DockRunningApp> map = new Dictionary<string, DockRunningApp>(StringComparer.OrdinalIgnoreCase);
        List<DockRunningApp> ordered = new List<DockRunningApp>();
        try {
            int selfPid = Process.GetCurrentProcess().Id;
            EnumWindows(delegate(IntPtr hWnd, IntPtr lParam) {
                try {
                    if (!IsWindowVisible(hWnd)) return true;
                    int len = GetWindowTextLength(hWnd);
                    if (len <= 0) return true;
                    if (GetWindow(hWnd, 4) != IntPtr.Zero) return true;
                    int exStyle = GetWindowLong(hWnd, -20);
                    if ((exStyle & 0x00000080) != 0 && (exStyle & 0x00040000) == 0) return true;

                    int cloaked = 0;
                    try {
                        if (DwmGetWindowAttribute(hWnd, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
                    } catch {}

                    uint pid = 0;
                    GetWindowThreadProcessId(hWnd, out pid);
                    if (pid == 0 || (int)pid == selfPid) return true;

                    string exePath = TryGetProcessExePath(pid);
                    if (string.IsNullOrEmpty(exePath)) return true;
                    string procName = System.IO.Path.GetFileNameWithoutExtension(exePath);
                    if (string.IsNullOrEmpty(procName)) return true;
                    string pl = procName.ToLowerInvariant();

                    // 시스템 셸/호스트/자기 자신 제외
                    if (pl == "textinputhost" || pl == "searchhost" || pl == "startmenuexperiencehost" ||
                        pl == "shellexperiencehost" || pl == "lockapp" || pl == "applicationframehost" ||
                        pl == "win11_optimizer_pro" || pl == "systemsettings" || pl == "widgets") {
                        return true;
                    }

                    StringBuilder cls = new StringBuilder(128);
                    GetClassName(hWnd, cls, cls.Capacity);
                    string clsName = cls.ToString();
                    if (pl == "explorer") {
                        if (clsName != "CabinetWClass" && clsName != "ExploreWClass" && clsName != "OperationStatusWindow") return true;
                    }

                    StringBuilder sb = new StringBuilder(len + 2);
                    GetWindowText(hWnd, sb, sb.Capacity);
                    string title = sb.ToString().Trim();
                    if (string.IsNullOrEmpty(title)) return true;

                    DockRunningApp existing;
                    if (map.TryGetValue(pl, out existing)) {
                        existing.WindowCount++;
                    } else {
                        DockRunningApp app = new DockRunningApp();
                        app.ProcName = procName;
                        app.ExePath = exePath;
                        app.DisplayName = procName;
                        try {
                            FileVersionInfo fvi = FileVersionInfo.GetVersionInfo(exePath);
                            if (fvi != null && !string.IsNullOrEmpty(fvi.FileDescription) && fvi.FileDescription.Trim().Length > 0) {
                                app.DisplayName = fvi.FileDescription.Trim();
                            }
                        } catch {}
                        app.WindowCount = 1;
                        app.FirstHwnd = hWnd.ToInt64();
                        map[pl] = app;
                        ordered.Add(app);
                    }
                } catch {}
                return true;
            }, IntPtr.Zero);
        } catch {}
        return ordered.ToArray();
    }

    [DllImport("user32.dll")]
    public static extern IntPtr GetShellWindow();

    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern bool OpenProcessToken(IntPtr ProcessHandle, uint DesiredAccess, out IntPtr TokenHandle);

    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern bool DuplicateTokenEx(
        IntPtr hExistingToken,
        uint dwDesiredAccess,
        IntPtr lpTokenAttributes,
        int ImpersonationLevel,
        int TokenType,
        out IntPtr phNewToken);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct STARTUPINFO {
        public int cb;
        public string lpReserved;
        public string lpDesktop;
        public string lpTitle;
        public int dwX;
        public int dwY;
        public int dwXSize;
        public int dwYSize;
        public int dwXCountChars;
        public int dwYCountChars;
        public int dwFillAttribute;
        public int dwFlags;
        public short wShowWindow;
        public short cbReserved2;
        public IntPtr lpReserved2;
        public IntPtr hStdInput;
        public IntPtr hStdOutput;
        public IntPtr hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_INFORMATION {
        public IntPtr hProcess;
        public IntPtr hThread;
        public int dwProcessId;
        public int dwThreadId;
    }

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool CreateProcessWithTokenW(
        IntPtr hToken,
        uint dwLogonFlags,
        string lpApplicationName,
        string lpCommandLine,
        uint dwCreationFlags,
        IntPtr lpEnvironment,
        string lpCurrentDirectory,
        ref STARTUPINFO lpStartupInfo,
        out PROCESS_INFORMATION lpProcessInformation);

    public static bool StartProcessNormal(string filePath, string arguments, string workingDir) {
        if (string.IsNullOrEmpty(filePath)) return false;
        IntPtr hShellProc = IntPtr.Zero;
        IntPtr hShellToken = IntPtr.Zero;
        IntPtr hPrimaryToken = IntPtr.Zero;
        try {
            IntPtr hShellWnd = GetShellWindow();
            if (hShellWnd != IntPtr.Zero) {
                uint shellPid = 0;
                GetWindowThreadProcessId(hShellWnd, out shellPid);
                if (shellPid != 0) {
                    hShellProc = OpenProcess(0x0400, false, shellPid); // PROCESS_QUERY_INFORMATION
                    if (hShellProc != IntPtr.Zero && OpenProcessToken(hShellProc, 0x0002, out hShellToken)) { // TOKEN_DUPLICATE
                        if (DuplicateTokenEx(hShellToken, 0x018B, IntPtr.Zero, 2, 1, out hPrimaryToken)) {
                            STARTUPINFO si = new STARTUPINFO();
                            si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
                            PROCESS_INFORMATION pi = new PROCESS_INFORMATION();
                            string cmdLine = "\"" + filePath + "\"";
                            if (!string.IsNullOrEmpty(arguments)) {
                                cmdLine += " " + arguments;
                            }
                            string dir = !string.IsNullOrEmpty(workingDir) ? workingDir : System.IO.Path.GetDirectoryName(filePath);
                            if (CreateProcessWithTokenW(hPrimaryToken, 0, filePath, cmdLine, 0, IntPtr.Zero, dir, ref si, out pi)) {
                                if (pi.hProcess != IntPtr.Zero) { try { CloseHandle(pi.hProcess); } catch {} }
                                if (pi.hThread != IntPtr.Zero) { try { CloseHandle(pi.hThread); } catch {} }
                                return true;
                            }
                        }
                    }
                }
            }
        } catch {} finally {
            if (hPrimaryToken != IntPtr.Zero) { try { CloseHandle(hPrimaryToken); } catch {} }
            if (hShellToken != IntPtr.Zero) { try { CloseHandle(hShellToken); } catch {} }
            if (hShellProc != IntPtr.Zero) { try { CloseHandle(hShellProc); } catch {} }
        }
        return false;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct DWM_THUMBNAIL_PROPERTIES {
        public uint dwFlags;
        public RECT rcDestination;
        public RECT rcSource;
        public byte opacity;
        [MarshalAs(UnmanagedType.Bool)]
        public bool fVisible;
        [MarshalAs(UnmanagedType.Bool)]
        public bool fSourceClientAreaOnly;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct SIZE_STRUCT {
        public int cx;
        public int cy;
    }

    [DllImport("dwmapi.dll")]
    public static extern int DwmRegisterThumbnail(IntPtr hwndDestination, IntPtr hwndSource, out IntPtr phThumbnailId);

    [DllImport("dwmapi.dll")]
    public static extern int DwmUnregisterThumbnail(IntPtr hThumbnailId);

    [DllImport("dwmapi.dll")]
    public static extern int DwmUpdateThumbnailProperties(IntPtr hThumbnailId, ref DWM_THUMBNAIL_PROPERTIES ptnProperties);

    [DllImport("dwmapi.dll")]
    public static extern int DwmQueryThumbnailSourceSize(IntPtr hThumbnailId, out SIZE_STRUCT pSize);

    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int dwAttribute, ref int pvAttribute, int cbAttribute);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    public static void SetWindowRoundedCorners(long hwndVal) {
        try {
            IntPtr hWnd = new IntPtr(hwndVal);
            if (hWnd == IntPtr.Zero) return;
            int pref = 2; // DWMWCP_ROUND
            DwmSetWindowAttribute(hWnd, 33, ref pref, 4);
        } catch {}
    }

    public static long RegisterLiveThumbnail(long destHwndVal, long srcHwndVal, int left, int top, int right, int bottom) {
        try {
            IntPtr dest = new IntPtr(destHwndVal);
            IntPtr src  = new IntPtr(srcHwndVal);
            if (dest == IntPtr.Zero || src == IntPtr.Zero) return 0;
            IntPtr hThumb = IntPtr.Zero;
            int hr = DwmRegisterThumbnail(dest, src, out hThumb);
            if (hr != 0 || hThumb == IntPtr.Zero) return 0;

            int boxW = right - left;
            int boxH = bottom - top;
            if (boxW <= 4 || boxH <= 4) {
                DwmUnregisterThumbnail(hThumb);
                return 0;
            }

            int dstL = left, dstT = top, dstR = right, dstB = bottom;
            SIZE_STRUCT srcSz = new SIZE_STRUCT();
            if (DwmQueryThumbnailSourceSize(hThumb, out srcSz) == 0 && srcSz.cx > 0 && srcSz.cy > 0) {
                double scaleX = (double)boxW / (double)srcSz.cx;
                double scaleY = (double)boxH / (double)srcSz.cy;
                double sc = (scaleX < scaleY) ? scaleX : scaleY;
                int fitW = (int)Math.Round(srcSz.cx * sc);
                int fitH = (int)Math.Round(srcSz.cy * sc);
                if (fitW < 8) fitW = 8;
                if (fitH < 8) fitH = 8;
                dstL = left + (boxW - fitW) / 2;
                dstT = top + (boxH - fitH) / 2;
                dstR = dstL + fitW;
                dstB = dstT + fitH;
            }

            DWM_THUMBNAIL_PROPERTIES props = new DWM_THUMBNAIL_PROPERTIES();
            props.dwFlags = 0x1 | 0x4 | 0x8 | 0x10;
            props.rcDestination = new RECT();
            props.rcDestination.Left = dstL;
            props.rcDestination.Top = dstT;
            props.rcDestination.Right = dstR;
            props.rcDestination.Bottom = dstB;
            props.opacity = 255;
            props.fVisible = true;
            props.fSourceClientAreaOnly = false;
            DwmUpdateThumbnailProperties(hThumb, ref props);
            return hThumb.ToInt64();
        } catch {
            return 0;
        }
    }

    public static void UnregisterLiveThumbnail(long thumbIdVal) {
        try {
            if (thumbIdVal != 0) {
                DwmUnregisterThumbnail(new IntPtr(thumbIdVal));
            }
        } catch {}
    }

    public static void CloseWindowGracefully(long hwndVal) {
        try {
            if (hwndVal != 0) {
                PostMessage(new IntPtr(hwndVal), 0x0010, IntPtr.Zero, IntPtr.Zero); // WM_CLOSE
            }
        } catch {}
    }

    [DllImport("user32.dll")]
    public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    public static void AdjustVolume(int delta) {
        try {
            byte vk = (delta == 0) ? (byte)0xAD : ((delta > 0) ? (byte)0xAF : (byte)0xAE); // MUTE / VOL_UP / VOL_DOWN
            int steps = (delta == 0) ? 1 : Math.Min(5, Math.Abs(delta));
            for (int i = 0; i < steps; i++) {
                keybd_event(vk, 0, 0, UIntPtr.Zero);
                keybd_event(vk, 0, 2, UIntPtr.Zero); // KEYEVENTF_KEYUP
            }
        } catch {}
    }

    public static void SendWinKeyCombo(byte vk) {
        try {
            const byte VK_LWIN = 0x5B;
            const uint KEYEVENTF_KEYUP = 0x0002;
            keybd_event(VK_LWIN, 0, 0, UIntPtr.Zero);
            if (vk != 0) {
                keybd_event(vk, 0, 0, UIntPtr.Zero);
                keybd_event(vk, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
            }
            keybd_event(VK_LWIN, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        } catch {}
    }

    public static bool IsTrayOverflowVisible() {
        try {
            IntPtr h1 = FindWindow("TopLevelWindowForOverflowXamlIsland", null);
            if (h1 != IntPtr.Zero && IsWindowVisible(h1)) return true;
            IntPtr h2 = FindWindow("NotifyIconOverflowWindow", null);
            if (h2 != IntPtr.Zero && IsWindowVisible(h2)) return true;
        } catch {}
        return false;
    }

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetLayeredWindowAttributes(IntPtr hwnd, uint crKey, byte bAlpha, uint dwFlags);

    public static void RestoreTaskbarAlphaAndHide(bool reHide) {
        try {
            IntPtr hTray = FindWindow("Shell_TrayWnd", null);
            if (hTray != IntPtr.Zero) {
                if (reHide) ShowWindow(hTray, 0); // SW_HIDE
                int ex = GetWindowLong(hTray, -20);
                if ((ex & 0x00080000) != 0) {
                    SetLayeredWindowAttributes(hTray, 0, 255, 2); // LWA_ALPHA = 255
                    SetWindowLong(hTray, -20, ex & ~0x00080000);
                }
            }
            IntPtr hSec = IntPtr.Zero;
            while (true) {
                hSec = FindWindowEx(IntPtr.Zero, hSec, "Shell_SecondaryTrayWnd", null);
                if (hSec == IntPtr.Zero) break;
                if (reHide) ShowWindow(hSec, 0);
                int exs = GetWindowLong(hSec, -20);
                if ((exs & 0x00080000) != 0) {
                    SetLayeredWindowAttributes(hSec, 0, 255, 2);
                    SetWindowLong(hSec, -20, exs & ~0x00080000);
                }
            }
        } catch {}
    }

    public static void CloseSystemTrayOverflow(bool reHideTaskbar) {
        try {
            IntPtr h1 = FindWindow("TopLevelWindowForOverflowXamlIsland", null);
            IntPtr h2 = FindWindow("NotifyIconOverflowWindow", null);
            IntPtr target = (h1 != IntPtr.Zero && IsWindowVisible(h1)) ? h1 : ((h2 != IntPtr.Zero && IsWindowVisible(h2)) ? h2 : IntPtr.Zero);
            if (target != IntPtr.Zero) {
                // ShowWindow(SW_HIDE) 대신 네이티브 ESC 닫기 + 바탕화면 포커스 이동으로 XAML 내부 상태까지 깔끔히 초기화
                SetForegroundWindow(target);
                System.Threading.Thread.Sleep(30);
                keybd_event(0x1B, 0, 0, UIntPtr.Zero); // VK_ESCAPE
                keybd_event(0x1B, 0, 2, UIntPtr.Zero); // KEYEVENTF_KEYUP
                System.Threading.Thread.Sleep(60);
                IntPtr hShell = GetShellWindow();
                if (hShell != IntPtr.Zero) SetForegroundWindow(hShell);
            }
            RestoreTaskbarAlphaAndHide(reHideTaskbar);
            if (reHideTaskbar) {
                SetTaskbarCompletelyHidden(true);
            }
        } catch {}
    }

    public static bool OpenSystemTrayOverflow() {
        bool wasHidden = false;
        try {
            // 이전 포커스가 트레이 내부 아이콘에 남아있지 않도록 먼저 셸/바탕화면으로 포커스 초기화
            IntPtr hShell = GetShellWindow();
            if (hShell != IntPtr.Zero) {
                SetForegroundWindow(hShell);
                System.Threading.Thread.Sleep(30);
            }
            IntPtr hTray = FindWindow("Shell_TrayWnd", null);
            if (hTray != IntPtr.Zero && !IsWindowVisible(hTray)) {
                wasHidden = true;
                // 작업 표시줄을 투명(Alpha=0)으로 만든 채 활성화해 작업 표시줄 노출 없이 트레이 팝업만 띄움
                int ex = GetWindowLong(hTray, -20);
                SetWindowLong(hTray, -20, ex | 0x00080000); // WS_EX_LAYERED
                SetLayeredWindowAttributes(hTray, 0, 0, 2); // Alpha = 0 (완전 투명)
                // 보조 모니터 작업 표시줄도 함께 투명 처리해 Win+B 시 다른 모니터에 나타나는 현상 차단
                IntPtr hSec = IntPtr.Zero;
                while (true) {
                    hSec = FindWindowEx(IntPtr.Zero, hSec, "Shell_SecondaryTrayWnd", null);
                    if (hSec == IntPtr.Zero) break;
                    int exs = GetWindowLong(hSec, -20);
                    SetWindowLong(hSec, -20, exs | 0x00080000);
                    SetLayeredWindowAttributes(hSec, 0, 0, 2);
                }
                ShowWindow(hTray, 5); // SW_SHOW
                System.Threading.Thread.Sleep(75);
            }
            // Win+B로 트레이 '^' 화살표에 포커스 후 Space로 숨겨진 아이콘 팝업 열기
            SendWinKeyCombo(0x42); // 'B'
            System.Threading.Thread.Sleep(115);
            keybd_event(0x20, 0, 0, UIntPtr.Zero); // VK_SPACE
            keybd_event(0x20, 0, 2, UIntPtr.Zero); // KEYEVENTF_KEYUP
        } catch {}
        return wasHidden;
    }

    [DllImport("imm32.dll")]
    public static extern IntPtr ImmGetDefaultIMEWnd(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    public static bool IsKoreanImeActive() {
        try {
            IntPtr fg = GetForegroundWindow();
            if (fg == IntPtr.Zero) return false;
            IntPtr ime = ImmGetDefaultIMEWnd(fg);
            if (ime == IntPtr.Zero) return false;
            // WM_IME_CONTROL (0x0283), IMC_GETOPENSTATUS (0x0005)
            IntPtr res = SendMessage(ime, 0x0283, new IntPtr(0x0005), IntPtr.Zero);
            return (res != IntPtr.Zero);
        } catch {
            return false;
        }
    }

    public static void ToggleKoreanIme() {
        try {
            const byte VK_HANGUL = 0x15;
            keybd_event(VK_HANGUL, 0, 0, UIntPtr.Zero);
            keybd_event(VK_HANGUL, 0, 2, UIntPtr.Zero);
        } catch {}
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct SHQUERYRBINFO {
        public int cbSize;
        public long i64Size;
        public long i64NumItems;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    public static extern int SHQueryRecycleBin(string pszRootPath, ref SHQUERYRBINFO pSHQueryRBInfo);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    public static extern int SHEmptyRecycleBin(IntPtr hwnd, string pszRootPath, uint dwFlags);

    public static long[] GetRecycleBinStats() {
        try {
            SHQUERYRBINFO info = new SHQUERYRBINFO();
            info.cbSize = Marshal.SizeOf(typeof(SHQUERYRBINFO));
            if (SHQueryRecycleBin(null, ref info) == 0) {
                return new long[] { info.i64NumItems, info.i64Size };
            }
        } catch {}
        return new long[] { 0, 0 };
    }

    public static bool EmptyRecycleBinNow() {
        try {
            // SHERB_NOCONFIRMATION (0x1) | SHERB_NOPROGRESSUI (0x2)
            return (SHEmptyRecycleBin(IntPtr.Zero, null, 0x0001 | 0x0002) == 0);
        } catch {
            return false;
        }
    }

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    [DllImport("user32.dll", EntryPoint = "SetWindowLong")]
    public static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

    public delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdcMonitor, ref RECT lprcMonitor, IntPtr dwData);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct MONITORINFOEX {
        public int cbSize;
        public RECT rcMonitor;
        public RECT rcWork;
        public uint dwFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string szDevice;
    }

    [DllImport("user32.dll")]
    public static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumProc lpfnEnum, IntPtr dwData);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFOEX lpmi);

    public static NativeMonitorInfo[] GetAllMonitorsPhysical() {
        List<NativeMonitorInfo> list = new List<NativeMonitorInfo>();
        try {
            EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr hMon, IntPtr hdc, ref RECT r, IntPtr data) {
                try {
                    MONITORINFOEX mi = new MONITORINFOEX();
                    mi.cbSize = Marshal.SizeOf(typeof(MONITORINFOEX));
                    if (GetMonitorInfo(hMon, ref mi)) {
                        NativeMonitorInfo info = new NativeMonitorInfo();
                        info.DeviceName = mi.szDevice ?? "";
                        info.IsPrimary = ((mi.dwFlags & 1) != 0);
                        info.Left = mi.rcMonitor.Left;
                        info.Top = mi.rcMonitor.Top;
                        info.Right = mi.rcMonitor.Right;
                        info.Bottom = mi.rcMonitor.Bottom;
                        info.WorkLeft = mi.rcWork.Left;
                        info.WorkTop = mi.rcWork.Top;
                        info.WorkRight = mi.rcWork.Right;
                        info.WorkBottom = mi.rcWork.Bottom;
                        list.Add(info);
                    }
                } catch {}
                return true;
            }, IntPtr.Zero);
        } catch {}
        return list.ToArray();
    }

    public static int[] GetWindowPhysicalRect(long hwndVal) {
        try {
            IntPtr hWnd = new IntPtr(hwndVal);
            if (hWnd == IntPtr.Zero) return null;
            RECT r = new RECT();
            if (GetWindowRect(hWnd, out r)) {
                return new int[] { r.Left, r.Top, r.Right, r.Bottom };
            }
        } catch {}
        return null;
    }

    public static bool MoveWindowPhysical(long hwndVal, int x, int y) {
        try {
            IntPtr hWnd = new IntPtr(hwndVal);
            if (hWnd == IntPtr.Zero) return false;
            // SWP_NOSIZE (0x0001) | SWP_NOZORDER (0x0004) | SWP_NOACTIVATE (0x0010)
            return SetWindowPos(hWnd, IntPtr.Zero, x, y, 0, 0, 0x0001 | 0x0004 | 0x0010);
        } catch {
            return false;
        }
    }

    public static bool EnsureWindowTopmost(long hwndVal) {
        try {
            IntPtr hWnd = new IntPtr(hwndVal);
            if (hWnd == IntPtr.Zero) return false;
            // HWND_TOPMOST (-1), SWP_NOSIZE (0x0001) | SWP_NOMOVE (0x0002) | SWP_NOACTIVATE (0x0010)
            return SetWindowPos(hWnd, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010);
        } catch {
            return false;
        }
    }

    public static bool SetWindowClickThrough(long hwndVal, bool enable) {
        try {
            IntPtr hWnd = new IntPtr(hwndVal);
            if (hWnd == IntPtr.Zero) return false;
            int exStyle = GetWindowLong(hWnd, -20); // GWL_EXSTYLE
            if (enable) {
                exStyle |= 0x00000020; // WS_EX_TRANSPARENT
            } else {
                exStyle &= ~0x00000020;
            }
            SetWindowLong(hWnd, -20, exStyle);
            return true;
        } catch {
            return false;
        }
    }
}
"@

if (-not ([System.Management.Automation.PSTypeName]'DisplayHelper').Type) {
    Add-Type -TypeDefinition $win32Code -Language CSharp
}
