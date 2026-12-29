using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace Win11OptimizerPro {
    internal static class NativeDockManager {
        private static readonly List<NativeDockWindow> _docks = new List<NativeDockWindow>();
        private static bool _closingAll;
        private static bool _syncingAll;

        public static bool IsAnyVisible {
            get {
                foreach (NativeDockWindow d in _docks) {
                    if (d != null && d.IsVisible) return true;
                }
                return false;
            }
        }

        public static bool Toggle() {
            if (IsAnyVisible) {
                CloseAll();
                return false;
            }
            ShowAll();
            return true;
        }

        public static void ShowAll() {
            if (IsAnyVisible) return;
            _docks.Clear();

            NativeMonitorInfo[] all = SystemToolsHelper.GetAllMonitorsPhysical();
            List<NativeMonitorInfo> ordered = new List<NativeMonitorInfo>();
            if (all != null && all.Length > 0) {
                foreach (NativeMonitorInfo m in all) if (m.IsPrimary) ordered.Add(m);
                foreach (NativeMonitorInfo m in all) if (!m.IsPrimary) ordered.Add(m);
            }
            if (ordered.Count == 0) {
                System.Windows.Forms.Screen ps = System.Windows.Forms.Screen.PrimaryScreen;
                ordered.Add(new NativeMonitorInfo {
                    DeviceName = ps.DeviceName, IsPrimary = true,
                    Left = ps.Bounds.Left, Top = ps.Bounds.Top, Right = ps.Bounds.Right, Bottom = ps.Bounds.Bottom,
                    WorkLeft = ps.WorkingArea.Left, WorkTop = ps.WorkingArea.Top, WorkRight = ps.WorkingArea.Right, WorkBottom = ps.WorkingArea.Bottom
                });
            }

            DockSettingsData cfg = WidgetCommon.LoadDockSettings();
            if (cfg.HideTaskbarCompletely) {
                try { SystemToolsHelper.SetTaskbarCompletelyHidden(true); } catch {}
            }

            for (int i = 0; i < ordered.Count; i++) {
                NativeDockWindow dw = new NativeDockWindow(ordered[i], i == 0);
                _docks.Add(dw);
                dw.Open();
            }
            NativeWidgetHost.NotifyStateChanged();
        }

        public static void CloseAll() {
            if (_closingAll) return;
            _closingAll = true;
            try {
                List<NativeDockWindow> copy = new List<NativeDockWindow>(_docks);
                foreach (NativeDockWindow d in copy) {
                    try { d.Close(); } catch {}
                }
                _docks.Clear();
            } finally {
                _closingAll = false;
                RestoreTaskbarSafety();
                NativeWidgetHost.NotifyStateChanged();
            }
        }

        internal static void OnDockClosed(NativeDockWindow closedDock) {
            _docks.Remove(closedDock);
            if (_docks.Count == 0) {
                RestoreTaskbarSafety();
                NativeWidgetHost.NotifyStateChanged();
            }
        }

        private static void RestoreTaskbarSafety() {
            try {
                DockSettingsData cfg = WidgetCommon.LoadDockSettings();
                if (cfg.HideTaskbarCompletely || !SystemToolsHelper.IsTaskbarVisible()) {
                    SystemToolsHelper.SetTaskbarCompletelyHidden(false);
                }
            } catch {}
        }

        internal static double GetScaleForPoint(int pxX, int pxY) {
            foreach (NativeDockWindow d in new List<NativeDockWindow>(_docks)) {
                if (d != null && d.IsVisible && d.TargetMonitor != null) {
                    NativeMonitorInfo m = d.TargetMonitor;
                    if (pxX >= m.Left && pxX <= m.Right && pxY >= m.Top && pxY <= m.Bottom) {
                        return d.CurrentScale;
                    }
                }
            }
            return 1.0;
        }

        internal static void RefreshWeatherAllDocks(bool force) {
            WidgetCommon.FetchWeatherSharedAsync(force, delegate(WeatherSnapshot snap) {
                foreach (NativeDockWindow d in new List<NativeDockWindow>(_docks)) {
                    if (d != null && d.IsVisible) {
                        d.ApplyWeatherSnapshot(snap);
                    }
                }
            });
        }

        internal static void SyncAllDocks(bool syncItems, bool syncSettings) {
            if (_syncingAll) return;
            _syncingAll = true;
            try {
                List<DockItemData> items = syncItems ? WidgetCommon.LoadDockItems() : null;
                DockSettingsData cfg = syncSettings ? WidgetCommon.LoadDockSettings() : null;
                foreach (NativeDockWindow d in new List<NativeDockWindow>(_docks)) {
                    if (d != null && d.IsVisible) {
                        d.ApplySync(items, cfg);
                    }
                }
            } finally {
                _syncingAll = false;
            }
        }
    }

    internal sealed class DockSlotRef {
        public DockItemData Item;
        public string ProcName;
        public int WinCount;
        public int LastWinCount;
        public string LastTitleSig;
        public string LastBadge;
        public bool IsFlashing;
        public Button Btn;
        public Ellipse Dot;
        public ProgressBar ProgressBar;
        public TextBlock ProgressBadge;
        public string StatusNote;
        public FrameworkElement Anchor;
    }

    internal sealed class NativeDockWindow {
        private const int HOTKEY_SPOTLIGHT = 9001;

        private NativeMonitorInfo _mon;
        private readonly string _deviceName;
        private readonly bool _isPrimary;

        private Window _win;
        private StackPanel _rootStack;
        private ScaleTransform _rootScale;
        private TranslateTransform _entryTrans;
        private double _currentScale = 1.0;
        private Border _hoverPill;
        private TextBlock _hoverName;
        private Border _capsule;
        private StackPanel _itemsPanel;
        private Border _sepRunning;
        private StackPanel _runningPanel;
        private StackPanel _trayBarPanel;
        private Button _btnTrayUp;
        private Button _btnIme;
        private Button _btnNetBat;
        private System.Windows.Shapes.Path _icoNetPath;
        private TextBlock _txtBatPct;
        private Button _btnClock;
        private TextBlock _txtDockTime;
        private TextBlock _txtDockDate;
        private Button _btnWeather;
        private TextBlock _txtWeatherTop;
        private TextBlock _txtWeatherBot;
        private Button _btnSysHud;
        private TextBlock _txtDockCpu;
        private TextBlock _txtDockRam;
        private Window _dockHudFlyout;
        private DateTime _lastWeatherCheckUtc = DateTime.MinValue;
        private Window _dockCalWin;
        private Window _appBarHostWin;
        private long _appBarHwnd;
        private int _reservedBottomPx;
        private Border _hotZone;

        private List<DockItemData> _items = new List<DockItemData>();
        private readonly List<DockSlotRef> _slotRefs = new List<DockSlotRef>();
        private readonly Dictionary<string, string> _unpinnedTitleCache = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, Button> _unpinnedBtnMap = new Dictionary<string, Button>(StringComparer.OrdinalIgnoreCase);
        private readonly HashSet<string> _flashingUnpinned = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        private DockSettingsData _cfg = new DockSettingsData();

        private bool _isHidden;
        private bool _menuOpen;
        private bool _dialogOpen;
        private bool _isDragging;
        private volatile bool _trayOverflowActive;
        private DateTime _lastActiveUtc = DateTime.UtcNow;
        private DispatcherTimer _idleTimer;
        private int _tickCount;
        private string _lastRunningSig = "";

        // Live DWM preview state
        private Window _switcherWin;
        private readonly List<long> _thumbIds = new List<long>();
        private DispatcherTimer _previewHoverTimer;
        private DispatcherTimer _previewCloseTimer;
        private FrameworkElement _pendingAnchor;
        private DockItemData _pendingItem;
        private string _pendingProcName;

        public bool IsVisible { get { return _win != null && _win.IsVisible; } }
        public NativeMonitorInfo TargetMonitor { get { return _mon; } }
        public double CurrentScale { get { return _currentScale; } }
        public bool HideTaskbarCompletely { get { return _cfg.HideTaskbarCompletely; } }

        public NativeDockWindow(NativeMonitorInfo monitor, bool isPrimary) {
            _mon = monitor;
            _deviceName = (monitor != null) ? (monitor.DeviceName ?? "") : "";
            _isPrimary = isPrimary;
        }

        private void RefreshMonitorInfo() {
            try {
                NativeMonitorInfo[] all = SystemToolsHelper.GetAllMonitorsPhysical();
                if (all != null) {
                    foreach (NativeMonitorInfo m in all) {
                        if (m.DeviceName == _deviceName) { _mon = m; return; }
                    }
                }
            } catch {}
        }

        private System.Drawing.Rectangle GetMonitorBounds() {
            return new System.Drawing.Rectangle(_mon.Left, _mon.Top, _mon.Width, _mon.Height);
        }

        private System.Drawing.Rectangle GetMonitorWorkArea() {
            return new System.Drawing.Rectangle(_mon.WorkLeft, _mon.WorkTop, _mon.WorkWidth, _mon.WorkHeight);
        }

        public void Close() {
            if (_win != null) {
                try { _win.Close(); } catch {}
            }
        }

        public void Open() {
            string xaml = @"
<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
        xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
        Title=""App Dock"" SizeToContent=""WidthAndHeight""
        WindowStartupLocation=""Manual"" Left=""-32000"" Top=""-32000""
        WindowStyle=""None"" AllowsTransparency=""True"" Background=""Transparent""
        Topmost=""True"" ShowInTaskbar=""False"" ResizeMode=""NoResize"" AllowDrop=""True""
        FontFamily=""Malgun Gothic"">
    <Grid x:Name=""DockOuterGrid"">
        <StackPanel x:Name=""DockRootStack"" Margin=""14,6,14,0"" Opacity=""1"">
            <StackPanel.LayoutTransform>
                <ScaleTransform x:Name=""DockRootScale"" ScaleX=""1"" ScaleY=""1""/>
            </StackPanel.LayoutTransform>
            <StackPanel.RenderTransform>
                <TranslateTransform x:Name=""DockEntryTrans"" Y=""0""/>
            </StackPanel.RenderTransform>

            <Border x:Name=""BdrDockHoverPill"" HorizontalAlignment=""Center"" Margin=""0,0,0,6""
                    Background=""#E60F172A"" BorderBrush=""#8838BDF8"" BorderThickness=""1"" CornerRadius=""10"" Padding=""10,3"" Opacity=""0"">
                <TextBlock x:Name=""TxtDockHoverName"" Text="""" Foreground=""#F8FAFC"" FontSize=""11.5"" FontWeight=""Bold""/>
            </Border>

            <Border x:Name=""DockGlassCapsule"" CornerRadius=""18,18,10,10"" Padding=""14,8,14,6"" BorderThickness=""1.3"">
                <Border.Background>
                    <LinearGradientBrush StartPoint=""0,0"" EndPoint=""0,1"">
                        <GradientStop Color=""#E81E293B"" Offset=""0.0""/>
                        <GradientStop Color=""#F20F172A"" Offset=""1.0""/>
                    </LinearGradientBrush>
                </Border.Background>
                <Border.BorderBrush>
                    <LinearGradientBrush StartPoint=""0,0"" EndPoint=""0,1"">
                        <GradientStop Color=""#7794A3B8"" Offset=""0.0""/>
                        <GradientStop Color=""#4438BDF8"" Offset=""1.0""/>
                    </LinearGradientBrush>
                </Border.BorderBrush>
                <StackPanel Orientation=""Horizontal"" VerticalAlignment=""Bottom"">
                    <Border x:Name=""SlotDockStart"" Background=""Transparent"" Padding=""0,0,4,0"">
                        <Button x:Name=""BtnDockStart"" Content=""⊞"" Width=""42"" Height=""42"" Background=""#380284C7"" Foreground=""#38BDF8""
                                BorderBrush=""#6638BDF8"" BorderThickness=""1"" FontSize=""19"" FontWeight=""Bold"" Cursor=""Hand"" RenderTransformOrigin=""0.5,0.9"">
                            <Button.RenderTransform><TransformGroup><ScaleTransform x:Name=""ScStart"" ScaleX=""1"" ScaleY=""1""/><TranslateTransform x:Name=""TrStart"" Y=""0""/></TransformGroup></Button.RenderTransform>
                        </Button>
                    </Border>
                    <Border Width=""1.2"" Height=""36"" Background=""#4494A3B8"" Margin=""4,0,6,6"" VerticalAlignment=""Center""/>
                    <StackPanel x:Name=""PnlDockItems"" Orientation=""Horizontal"" VerticalAlignment=""Bottom""/>
                    <Border x:Name=""SepDockRunning"" Width=""1.2"" Height=""36"" Background=""#4494A3B8"" Margin=""6,0,6,6"" VerticalAlignment=""Center"" Visibility=""Collapsed""/>
                    <StackPanel x:Name=""PnlDockRunning"" Orientation=""Horizontal"" VerticalAlignment=""Bottom""/>
                    <Border Width=""1.2"" Height=""36"" Background=""#4494A3B8"" Margin=""8,0,8,6"" VerticalAlignment=""Center""/>

                    <Border x:Name=""SlotDockSearch"" Background=""Transparent"" Padding=""3,0"">
                        <Button x:Name=""BtnDockSearch"" Content=""🔍"" Width=""42"" Height=""42"" Background=""#3338BDF8"" Foreground=""#E0F2FE""
                                BorderBrush=""#5538BDF8"" BorderThickness=""1"" FontSize=""17"" Cursor=""Hand"" RenderTransformOrigin=""0.5,0.9"">
                            <Button.RenderTransform><TransformGroup><ScaleTransform x:Name=""ScSearch"" ScaleX=""1"" ScaleY=""1""/><TranslateTransform x:Name=""TrSearch"" Y=""0""/></TransformGroup></Button.RenderTransform>
                        </Button>
                    </Border>
                    <Border x:Name=""SlotDockVolume"" Background=""Transparent"" Padding=""3,0"">
                        <Button x:Name=""BtnDockVolume"" Content=""🔊"" Width=""42"" Height=""42"" Background=""#33475569"" Foreground=""#F1F5F9""
                                BorderBrush=""#5564748B"" BorderThickness=""1"" FontSize=""17"" Cursor=""Hand"" RenderTransformOrigin=""0.5,0.9"">
                            <Button.RenderTransform><TransformGroup><ScaleTransform x:Name=""ScVolume"" ScaleX=""1"" ScaleY=""1""/><TranslateTransform x:Name=""TrVolume"" Y=""0""/></TransformGroup></Button.RenderTransform>
                        </Button>
                    </Border>
                    <Border x:Name=""SlotDockTrash"" Background=""Transparent"" Padding=""3,0"">
                        <Button x:Name=""BtnDockTrash"" Content=""🗑"" Width=""42"" Height=""42"" Background=""#33475569"" Foreground=""#F1F5F9""
                                BorderBrush=""#5564748B"" BorderThickness=""1"" FontSize=""17"" Cursor=""Hand"" RenderTransformOrigin=""0.5,0.9"">
                            <Button.RenderTransform><TransformGroup><ScaleTransform x:Name=""ScTrash"" ScaleX=""1"" ScaleY=""1""/><TranslateTransform x:Name=""TrTrash"" Y=""0""/></TransformGroup></Button.RenderTransform>
                        </Button>
                    </Border>
                    <Border x:Name=""SlotDockOpenMain"" Background=""Transparent"" Padding=""3,0"">
                        <Button x:Name=""BtnDockOpenMain"" Content=""⚙"" Width=""42"" Height=""42"" Background=""#330284C7"" Foreground=""#E0F2FE""
                                BorderBrush=""#5538BDF8"" BorderThickness=""1"" FontSize=""17"" Cursor=""Hand"" RenderTransformOrigin=""0.5,0.9"">
                            <Button.RenderTransform><TransformGroup><ScaleTransform x:Name=""ScOpenMain"" ScaleX=""1"" ScaleY=""1""/><TranslateTransform x:Name=""TrOpenMain"" Y=""0""/></TransformGroup></Button.RenderTransform>
                        </Button>
                    </Border>
                    <Border x:Name=""SlotDockTaskMgr"" Background=""Transparent"" Padding=""3,0"">
                        <Button x:Name=""BtnDockTaskMgr"" Content=""📊"" Width=""42"" Height=""42"" Background=""#33475569"" Foreground=""#F1F5F9""
                                BorderBrush=""#5564748B"" BorderThickness=""1"" FontSize=""16"" Cursor=""Hand"" RenderTransformOrigin=""0.5,0.9"">
                            <Button.RenderTransform><TransformGroup><ScaleTransform x:Name=""ScTaskMgr"" ScaleX=""1"" ScaleY=""1""/><TranslateTransform x:Name=""TrTaskMgr"" Y=""0""/></TransformGroup></Button.RenderTransform>
                        </Button>
                    </Border>
                    <Border x:Name=""SlotDockReboot"" Background=""Transparent"" Padding=""3,0"">
                        <Button x:Name=""BtnDockReboot"" Content=""🔄"" Width=""42"" Height=""42"" Background=""#33D97706"" Foreground=""#FDE68A""
                                BorderBrush=""#55F59E0B"" BorderThickness=""1"" FontSize=""16"" Cursor=""Hand"" RenderTransformOrigin=""0.5,0.9"">
                            <Button.RenderTransform><TransformGroup><ScaleTransform x:Name=""ScReboot"" ScaleX=""1"" ScaleY=""1""/><TranslateTransform x:Name=""TrReboot"" Y=""0""/></TransformGroup></Button.RenderTransform>
                        </Button>
                    </Border>
                    <Border x:Name=""SlotDockShutdown"" Background=""Transparent"" Padding=""3,0"">
                        <Button x:Name=""BtnDockShutdown"" Content=""⏻"" Width=""42"" Height=""42"" Background=""#33DC2626"" Foreground=""#FCA5A5""
                                BorderBrush=""#55EF4444"" BorderThickness=""1"" FontSize=""16"" Cursor=""Hand"" RenderTransformOrigin=""0.5,0.9"">
                            <Button.RenderTransform><TransformGroup><ScaleTransform x:Name=""ScShut"" ScaleX=""1"" ScaleY=""1""/><TranslateTransform x:Name=""TrShut"" Y=""0""/></TransformGroup></Button.RenderTransform>
                        </Button>
                    </Border>

                    <!-- 작업 표시줄 완전 대체 상태 바 (한/영 · 네트워크/배터리 · 알림/트레이 · 대형 미니 시계 · 바탕화면 보기) -->
                    <StackPanel x:Name=""PnlDockTrayBar"" Orientation=""Horizontal"" VerticalAlignment=""Center"">
                        <Border Width=""1.2"" Height=""36"" Background=""#4494A3B8"" Margin=""6,0,6,0"" VerticalAlignment=""Center""/>
                        <Button x:Name=""BtnDockTrayUp"" Content=""▲"" Width=""26"" Height=""40"" Margin=""0,0,4,0""
                                Background=""#28334155"" Foreground=""#CBD5E1"" BorderBrush=""#4464748B"" BorderThickness=""1""
                                FontSize=""10.5"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""시스템 트레이(숨겨진 아이콘) 열기""/>
                        <Button x:Name=""BtnDockIme"" Content=""EN"" Width=""30"" Height=""40"" Margin=""0,0,4,0""
                                Background=""#28334155"" Foreground=""#CBD5E1"" BorderBrush=""#4464748B"" BorderThickness=""1""
                                FontSize=""11.5"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""한/영 입력 상태 (클릭하여 전환)""/>
                        <Button x:Name=""BtnDockNetBat"" MinWidth=""38"" Height=""40"" Padding=""7,0"" Margin=""0,0,4,0""
                                Background=""#28334155"" Foreground=""#E2E8F0"" BorderBrush=""#4464748B"" BorderThickness=""1""
                                Cursor=""Hand"" ToolTip=""네트워크 상태 · 클릭하여 Windows 빠른 설정(Win+A)"">
                            <StackPanel Orientation=""Horizontal"" VerticalAlignment=""Center"" HorizontalAlignment=""Center"">
                                <Viewbox Width=""18"" Height=""18"" VerticalAlignment=""Center"">
                                    <Canvas Width=""24"" Height=""24"">
                                        <Path x:Name=""IcoDockNetPath"" Fill=""#34D399"" Data=""M20,4H4C2.9,4 2,4.9 2,6V15C2,16.1 2.9,17 4,17H10V19H8V21H16V19H14V17H20C21.1,17 22,16.1 22,15V6C22,4.9 21.1,4 20,4M20,15H4V6H20V15Z""/>
                                    </Canvas>
                                </Viewbox>
                                <TextBlock x:Name=""TxtDockBatPct"" Text="""" Foreground=""#E2E8F0"" FontSize=""10.5"" FontWeight=""Bold""
                                           VerticalAlignment=""Center"" Margin=""4,0,0,0"" Visibility=""Collapsed""/>
                            </StackPanel>
                        </Button>
                        <Button x:Name=""BtnDockNotif"" Content=""🔔"" Width=""32"" Height=""40"" Margin=""0,0,5,0""
                                Background=""#28334155"" Foreground=""#FDE68A"" BorderBrush=""#4464748B"" BorderThickness=""1""
                                FontSize=""14"" Cursor=""Hand"" ToolTip=""클릭: 알림 센터(Win+N) / 우클릭: 시스템 트레이(Win+B)""/>
                        <Button x:Name=""BtnDockSysHud"" Height=""42"" MinWidth=""68"" Padding=""7,2"" Margin=""0,0,5,0""
                                Background=""#281E293B"" Foreground=""#F8FAFC"" BorderBrush=""#4438BDF8"" BorderThickness=""1""
                                Cursor=""Hand"" ToolTip=""클릭: LIVE HUD 제어 센터 열기 / 우클릭: RAM 정리 · 플로팅 HUD"">
                            <StackPanel VerticalAlignment=""Center"">
                                <TextBlock x:Name=""TxtDockCpu"" Text=""CPU --%"" Foreground=""#38BDF8"" FontSize=""10.5"" FontWeight=""Bold"" FontFamily=""Consolas"" HorizontalAlignment=""Center""/>
                                <TextBlock x:Name=""TxtDockRam"" Text=""RAM --%"" Foreground=""#34D399"" FontSize=""10.5"" FontWeight=""Bold"" FontFamily=""Consolas"" HorizontalAlignment=""Center""/>
                            </StackPanel>
                        </Button>
                        <Button x:Name=""BtnDockWeather"" Height=""42"" MinWidth=""74"" Padding=""8,2"" Margin=""0,0,5,0""
                                Background=""#281E293B"" Foreground=""#F8FAFC"" BorderBrush=""#4464748B"" BorderThickness=""1""
                                Cursor=""Hand"" ToolTip=""클릭: 전국 날씨 지역 설정 / 우클릭: 지금 새로고침"">
                            <StackPanel VerticalAlignment=""Center"">
                                <TextBlock x:Name=""TxtDockWeatherTop"" Text=""⛅ --°"" Foreground=""#FDE047"" FontSize=""12.5"" FontWeight=""Bold"" HorizontalAlignment=""Center""/>
                                <TextBlock x:Name=""TxtDockWeatherBot"" Text=""날씨 로딩"" Foreground=""#94A3B8"" FontSize=""9.5"" FontWeight=""SemiBold"" HorizontalAlignment=""Center"" MaxWidth=""76"" TextTrimming=""CharacterEllipsis""/>
                            </StackPanel>
                        </Button>
                        <Button x:Name=""BtnDockClock"" Height=""42"" MinWidth=""82"" Padding=""10,2"" Margin=""0,0,5,0""
                                Background=""#380F172A"" Foreground=""#F8FAFC"" BorderBrush=""#5538BDF8"" BorderThickness=""1""
                                Cursor=""Hand"" ToolTip=""클릭하여 미니 달력 열기/닫기"">
                            <StackPanel VerticalAlignment=""Center"">
                                <TextBlock x:Name=""TxtDockTime"" Text=""00:00:00"" Foreground=""#F8FAFC"" FontSize=""14.5"" FontWeight=""Bold"" FontFamily=""Consolas"" HorizontalAlignment=""Center""/>
                                <TextBlock x:Name=""TxtDockDate"" Text=""1월 1일 (월)"" Foreground=""#94A3B8"" FontSize=""10"" FontWeight=""SemiBold"" HorizontalAlignment=""Center""/>
                            </StackPanel>
                        </Button>
                        <Button x:Name=""BtnDockDesktop"" Width=""9"" Height=""42"" Content=""""
                                Background=""#4464748B"" BorderBrush=""#6694A3B8"" BorderThickness=""1""
                                Cursor=""Hand"" ToolTip=""바탕화면 보기 (Win+D)""/>
                    </StackPanel>
                </StackPanel>
            </Border>
        </StackPanel>
        <Border x:Name=""BdrDockHotZone"" Height=""4"" MinWidth=""540"" VerticalAlignment=""Bottom"" HorizontalAlignment=""Center""
                Background=""#01000000"" IsHitTestVisible=""False"" Visibility=""Collapsed""/>
    </Grid>
</Window>";

            _win = (Window)XamlReader.Parse(xaml);
            _rootStack    = (StackPanel)_win.FindName("DockRootStack");
            _rootScale    = (ScaleTransform)_win.FindName("DockRootScale");
            _entryTrans   = (TranslateTransform)_win.FindName("DockEntryTrans");
            _hoverPill    = (Border)_win.FindName("BdrDockHoverPill");
            _hoverName    = (TextBlock)_win.FindName("TxtDockHoverName");
            _capsule      = (Border)_win.FindName("DockGlassCapsule");
            _itemsPanel   = (StackPanel)_win.FindName("PnlDockItems");
            _sepRunning   = (Border)_win.FindName("SepDockRunning");
            _runningPanel = (StackPanel)_win.FindName("PnlDockRunning");
            _trayBarPanel = (StackPanel)_win.FindName("PnlDockTrayBar");
            _btnTrayUp    = (Button)_win.FindName("BtnDockTrayUp");
            _btnIme       = (Button)_win.FindName("BtnDockIme");
            _btnNetBat    = (Button)_win.FindName("BtnDockNetBat");
            _icoNetPath   = (System.Windows.Shapes.Path)_win.FindName("IcoDockNetPath");
            _txtBatPct    = (TextBlock)_win.FindName("TxtDockBatPct");
            _btnClock     = (Button)_win.FindName("BtnDockClock");
            _txtDockTime  = (TextBlock)_win.FindName("TxtDockTime");
            _txtDockDate  = (TextBlock)_win.FindName("TxtDockDate");
            _btnWeather   = (Button)_win.FindName("BtnDockWeather");
            _txtWeatherTop = (TextBlock)_win.FindName("TxtDockWeatherTop");
            _txtWeatherBot = (TextBlock)_win.FindName("TxtDockWeatherBot");
            _btnSysHud    = (Button)_win.FindName("BtnDockSysHud");
            _txtDockCpu   = (TextBlock)_win.FindName("TxtDockCpu");
            _txtDockRam   = (TextBlock)_win.FindName("TxtDockRam");
            _hotZone      = (Border)_win.FindName("BdrDockHotZone");

            _items = WidgetCommon.LoadDockItems();
            _cfg   = WidgetCommon.LoadDockSettings();
            if (_trayBarPanel != null) {
                _trayBarPanel.Visibility = _cfg.ShowTaskbarTrayBar ? Visibility.Visible : Visibility.Collapsed;
            }

            WireSystemButtons();
            SetupPreviewTimers();

            _win.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                ContextMenu cm = BuildContextMenu(null, -1);
                cm.PlacementTarget = _win;
                cm.IsOpen = true;
                e.Handled = true;
            };

            _win.DragEnter += delegate {
                _isDragging = true;
                _lastActiveUtc = DateTime.UtcNow;
                if (_isHidden) ShowDock();
                _hoverName.Text = "여기에 놓아 독에 추가하세요!";
                _hoverPill.Opacity = 1.0;
            };
            _win.DragLeave += delegate {
                _isDragging = false;
                _lastActiveUtc = DateTime.UtcNow;
                _hoverPill.Opacity = 0.0;
            };
            _win.Drop += delegate(object s, DragEventArgs e) {
                _isDragging = false;
                _lastActiveUtc = DateTime.UtcNow;
                _hoverPill.Opacity = 0.0;
                if (e.Data.GetDataPresent(DataFormats.FileDrop)) {
                    string[] dropped = e.Data.GetData(DataFormats.FileDrop) as string[];
                    if (dropped != null && dropped.Length > 0) {
                        int added = 0;
                        foreach (string fp in dropped) {
                            if (File.Exists(fp) || Directory.Exists(fp)) {
                                string nm = System.IO.Path.GetFileNameWithoutExtension(fp);
                                if (string.IsNullOrWhiteSpace(nm)) nm = System.IO.Path.GetFileName(fp);
                                _items.Add(new DockItemData { Name = nm, Path = fp });
                                added++;
                            }
                        }
                        if (added > 0) {
                            WidgetCommon.SaveDockItems(_items);
                            NativeDockManager.SyncAllDocks(true, false);
                        }
                    }
                }
            };

            _win.SizeChanged += delegate { Recenter(); };

            _win.ContentRendered += delegate {
                ApplyMonitorResolutionScale();
                UpdateAppBarReservation();
                Recenter();
                try {
                    Duration dur = new Duration(TimeSpan.FromMilliseconds(260));
                    CubicEase ease = new CubicEase { EasingMode = EasingMode.EaseOut };
                    _win.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0.0, 1.0, dur));
                    _entryTrans.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(26.0, 0.0, dur) { EasingFunction = ease });
                } catch { _win.Opacity = 1.0; }

                if (_isPrimary) {
                    try {
                        IntPtr h = new WindowInteropHelper(_win).Handle;
                        if (h != IntPtr.Zero) {
                            SystemToolsHelper.RegisterHotKey(h, HOTKEY_SPOTLIGHT, 0x0001, 0x20); // Alt+Space
                            HwndSource src = HwndSource.FromHwnd(h);
                            if (src != null) src.AddHook(WndProcHook);
                        }
                    } catch {}
                }
            };

            _win.Closed += delegate {
                try { if (_idleTimer != null) _idleTimer.Stop(); } catch {}
                try { if (_previewHoverTimer != null) _previewHoverTimer.Stop(); } catch {}
                try { if (_previewCloseTimer != null) _previewCloseTimer.Stop(); } catch {}
                try { if (_dockCalWin != null) _dockCalWin.Close(); } catch {}
                try { if (_dockHudFlyout != null) _dockHudFlyout.Close(); } catch {}
                RemoveAppBarReservation();
                CloseSwitcher();
                if (_isPrimary) {
                    try {
                        IntPtr h = new WindowInteropHelper(_win).Handle;
                        if (h != IntPtr.Zero) SystemToolsHelper.UnregisterHotKey(h, HOTKEY_SPOTLIGHT);
                    } catch {}
                }
                NativeDockManager.OnDockClosed(this);
            };

            RenderItems();
            RefreshRunningDotsAndUnpinned();
            UpdateTrayBarStatus();
            RefreshDockWeather(false);

            _idleTimer = new DispatcherTimer();
            _idleTimer.Interval = TimeSpan.FromMilliseconds(200);
            _idleTimer.Tick += OnIdleTick;
            _idleTimer.Start();

            _win.Opacity = 0.0;
            _win.Show();
            Recenter();
        }

        private IntPtr WndProcHook(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled) {
            if (msg == 0x0312 && wParam.ToInt32() == HOTKEY_SPOTLIGHT) {
                NativeSpotlightWindow.Show();
                handled = true;
            }
            return IntPtr.Zero;
        }

        private void WireSystemButtons() {
            AttachHoverZoom((Border)_win.FindName("SlotDockStart"),    (ScaleTransform)_win.FindName("ScStart"),    (TranslateTransform)_win.FindName("TrStart"),    "Windows 시작 메뉴 (우클릭: 빠른 도구)");
            AttachHoverZoom((Border)_win.FindName("SlotDockSearch"),   (ScaleTransform)_win.FindName("ScSearch"),   (TranslateTransform)_win.FindName("TrSearch"),   "빠른 검색 (Alt+Space)");
            AttachHoverZoom((Border)_win.FindName("SlotDockVolume"),   (ScaleTransform)_win.FindName("ScVolume"),   (TranslateTransform)_win.FindName("TrVolume"),   "볼륨 (휠 조절 · 클릭 음소거)");
            AttachHoverZoom((Border)_win.FindName("SlotDockTrash"),    (ScaleTransform)_win.FindName("ScTrash"),    (TranslateTransform)_win.FindName("TrTrash"),    "휴지통 (우클릭 비우기)");
            AttachHoverZoom((Border)_win.FindName("SlotDockOpenMain"), (ScaleTransform)_win.FindName("ScOpenMain"), (TranslateTransform)_win.FindName("TrOpenMain"), "메인 창 열기");
            AttachHoverZoom((Border)_win.FindName("SlotDockTaskMgr"),  (ScaleTransform)_win.FindName("ScTaskMgr"),  (TranslateTransform)_win.FindName("TrTaskMgr"),  "작업 관리자");
            AttachHoverZoom((Border)_win.FindName("SlotDockReboot"),   (ScaleTransform)_win.FindName("ScReboot"),   (TranslateTransform)_win.FindName("TrReboot"),   "PC 재부팅");
            AttachHoverZoom((Border)_win.FindName("SlotDockShutdown"), (ScaleTransform)_win.FindName("ScShut"),     (TranslateTransform)_win.FindName("TrShut"),     "PC 종료");

            Button btnStart   = (Button)_win.FindName("BtnDockStart");
            Button btnSearch  = (Button)_win.FindName("BtnDockSearch");
            Button btnVol     = (Button)_win.FindName("BtnDockVolume");
            Button btnTrash   = (Button)_win.FindName("BtnDockTrash");
            Button btnMain    = (Button)_win.FindName("BtnDockOpenMain");
            Button btnTm      = (Button)_win.FindName("BtnDockTaskMgr");
            Button btnReb     = (Button)_win.FindName("BtnDockReboot");
            Button btnShut    = (Button)_win.FindName("BtnDockShutdown");
            Button btnTrayUp  = (Button)_win.FindName("BtnDockTrayUp");
            Button btnNotif   = (Button)_win.FindName("BtnDockNotif");
            Button btnClock   = (Button)_win.FindName("BtnDockClock");
            Button btnDesktop = (Button)_win.FindName("BtnDockDesktop");

            if (btnStart != null) {
                btnStart.Click += delegate { SystemToolsHelper.SendWinKeyCombo(0); };
                btnStart.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                    ContextMenu cm = new ContextMenu();
                    cm.Opened += delegate { _menuOpen = true; };
                    cm.Closed += delegate { _menuOpen = false; _lastActiveUtc = DateTime.UtcNow; };
                    MenuItem m1 = new MenuItem { Header = "⚙  Windows 설정" };
                    m1.Click += delegate { try { Process.Start(new ProcessStartInfo("ms-settings:") { UseShellExecute = true }); } catch {} };
                    MenuItem m2 = new MenuItem { Header = "📂  파일 탐색기" };
                    m2.Click += delegate { WidgetCommon.StartAppNormal("explorer.exe"); };
                    MenuItem m3 = new MenuItem { Header = "💻  터미널 / PowerShell" };
                    m3.Click += delegate { WidgetCommon.StartAppNormal("powershell.exe"); };
                    MenuItem m4 = new MenuItem { Header = "🔧  장치 관리자" };
                    m4.Click += delegate { try { Process.Start(new ProcessStartInfo("devmgmt.msc") { UseShellExecute = true }); } catch {} };
                    MenuItem m5 = new MenuItem { Header = "▶  실행 (Win+R)" };
                    m5.Click += delegate { SystemToolsHelper.SendWinKeyCombo(0x52); };
                    cm.Items.Add(m1); cm.Items.Add(m2); cm.Items.Add(m3); cm.Items.Add(m4); cm.Items.Add(new Separator()); cm.Items.Add(m5);
                    cm.PlacementTarget = btnStart; cm.IsOpen = true; e.Handled = true;
                };
            }
            if (_btnIme != null) {
                _btnIme.Click += delegate { SystemToolsHelper.ToggleKoreanIme(); UpdateTrayBarStatus(); };
            }
            if (_btnNetBat != null) {
                _btnNetBat.Click += delegate { SystemToolsHelper.SendWinKeyCombo(0x41); }; // Win+A 빠른 설정
            }
            Action<bool> setTrayArrow = delegate(bool opened) {
                if (_btnTrayUp == null || _win == null) return;
                try {
                    _win.Dispatcher.BeginInvoke(new Action(delegate {
                        _btnTrayUp.Content = opened ? "▼" : "▲";
                        _btnTrayUp.Foreground = WidgetCommon.GetBrush(opened ? "#38BDF8" : "#CBD5E1");
                        _btnTrayUp.ToolTip = opened ? "시스템 트레이 닫기" : "시스템 트레이(숨겨진 아이콘) 열기";
                    }));
                } catch {}
            };
            Action toggleTrayOverflow = delegate {
                if (_trayOverflowActive || SystemToolsHelper.IsTrayOverflowVisible()) {
                    _trayOverflowActive = false;
                    setTrayArrow(false);
                    System.Threading.ThreadPool.QueueUserWorkItem(delegate {
                        SystemToolsHelper.CloseSystemTrayOverflow(_cfg.HideTaskbarCompletely);
                    });
                    return;
                }
                _trayOverflowActive = true;
                setTrayArrow(true);
                System.Threading.ThreadPool.QueueUserWorkItem(delegate {
                    try {
                        bool tempShown = SystemToolsHelper.OpenSystemTrayOverflow();
                        System.Threading.Thread.Sleep(450);
                        for (int wait = 0; wait < 120; wait++) {
                            if (!_trayOverflowActive || !SystemToolsHelper.IsTrayOverflowVisible()) break;
                            System.Threading.Thread.Sleep(200);
                        }
                        if (tempShown) {
                            SystemToolsHelper.RestoreTaskbarAlphaAndHide(_cfg.HideTaskbarCompletely);
                            if (_cfg.HideTaskbarCompletely) {
                                try { SystemToolsHelper.SetTaskbarCompletelyHidden(true); } catch {}
                            }
                        }
                    } finally {
                        _trayOverflowActive = false;
                        setTrayArrow(false);
                    }
                });
            };
            if (btnTrayUp != null) {
                btnTrayUp.Click += delegate { toggleTrayOverflow(); };
            }
            if (btnNotif != null) {
                btnNotif.Click += delegate { SystemToolsHelper.SendWinKeyCombo(0x4E); }; // Win+N 알림 센터
                btnNotif.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                    toggleTrayOverflow();
                    e.Handled = true;
                };
            }
            if (_btnSysHud != null) {
                _btnSysHud.Click += delegate { ToggleDockHudFlyout(); };
                _btnSysHud.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                    ContextMenu cm = new ContextMenu();
                    cm.Opened += delegate { _menuOpen = true; };
                    cm.Closed += delegate { _menuOpen = false; _lastActiveUtc = DateTime.UtcNow; };
                    MenuItem mTrim = new MenuItem { Header = "🧹  RAM 유휴 메모리 즉시 정리" };
                    mTrim.Click += delegate {
                        System.Threading.ThreadPool.QueueUserWorkItem(delegate {
                            try { SystemToolsHelper.TrimAllWorkingSets(); } catch {}
                        });
                    };
                    MenuItem mFloat = new MenuItem { Header = NativeHudWindow.IsCurrentVisible ? "📌  독립 플로팅 HUD 닫기" : "📌  독립 플로팅 HUD 떼어내기" };
                    mFloat.Click += delegate { NativeWidgetHost.ToggleHud(); };
                    MenuItem mTm = new MenuItem { Header = "📊  작업 관리자 열기" };
                    mTm.Click += delegate { try { Process.Start("taskmgr.exe"); } catch {} };
                    cm.Items.Add(mTrim); cm.Items.Add(mFloat); cm.Items.Add(new Separator()); cm.Items.Add(mTm);
                    cm.PlacementTarget = _btnSysHud; cm.IsOpen = true; e.Handled = true;
                };
            }
            if (_btnWeather != null) {
                _btnWeather.Click += delegate {
                    _dialogOpen = true;
                    try {
                        NativeHudWindow.ShowCityPickerDialogStatic(delegate {
                            NativeDockManager.RefreshWeatherAllDocks(true);
                            NativeHudWindow.RefreshCurrentWeatherIfOpen();
                        });
                    } finally {
                        _dialogOpen = false;
                        _lastActiveUtc = DateTime.UtcNow;
                    }
                };
                _btnWeather.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                    if (_txtWeatherBot != null) _txtWeatherBot.Text = "새로고침...";
                    NativeDockManager.RefreshWeatherAllDocks(true);
                    e.Handled = true;
                };
            }
            if (_btnClock != null) {
                _btnClock.Click += delegate { ToggleDockCalendar(); };
            }
            if (btnDesktop != null) {
                btnDesktop.Click += delegate { SystemToolsHelper.SendWinKeyCombo(0x44); }; // Win+D 바탕화면 보기
            }

            // Main app icon
            try {
                ImageSource ico = WidgetCommon.GetWpfIconFromPath(Process.GetCurrentProcess().MainModule.FileName);
                if (ico != null) {
                    btnMain.Content = new Image { Source = ico, Width = 24, Height = 24 };
                }
            } catch {}

            btnSearch.Click += delegate { NativeSpotlightWindow.Show(); };
            btnVol.Click += delegate { SystemToolsHelper.AdjustVolume(0); };
            btnVol.PreviewMouseWheel += delegate(object s, MouseWheelEventArgs e) {
                SystemToolsHelper.AdjustVolume(e.Delta > 0 ? 1 : -1);
                e.Handled = true;
            };
            btnVol.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                ContextMenu cm = new ContextMenu();
                MenuItem m1 = new MenuItem { Header = "🔇  음소거 전환" };
                m1.Click += delegate { SystemToolsHelper.AdjustVolume(0); };
                MenuItem m2 = new MenuItem { Header = "🎚  Windows 소리 설정 열기" };
                m2.Click += delegate { try { Process.Start(new ProcessStartInfo("ms-settings:sound") { UseShellExecute = true }); } catch {} };
                cm.Items.Add(m1); cm.Items.Add(m2);
                cm.PlacementTarget = btnVol; cm.IsOpen = true; e.Handled = true;
            };

            btnTrash.Click += delegate {
                try { Process.Start(new ProcessStartInfo("shell:RecycleBinFolder") { UseShellExecute = true }); } catch {}
            };
            btnTrash.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                long[] st = SystemToolsHelper.GetRecycleBinStats();
                ContextMenu cm = new ContextMenu();
                MenuItem mInfo = new MenuItem { Header = string.Format("🗑  휴지통: {0}개 ({1:0.0} MB)", st[0], st[1] / (1024.0 * 1024.0)), IsEnabled = false };
                MenuItem mOpen = new MenuItem { Header = "📂  휴지통 열기" };
                mOpen.Click += delegate { try { Process.Start(new ProcessStartInfo("shell:RecycleBinFolder") { UseShellExecute = true }); } catch {} };
                MenuItem mEmpty = new MenuItem { Header = "🧹  휴지통 비우기" };
                mEmpty.Click += delegate { SystemToolsHelper.EmptyRecycleBinNow(); };
                cm.Items.Add(mInfo); cm.Items.Add(new Separator()); cm.Items.Add(mOpen); cm.Items.Add(mEmpty);
                cm.PlacementTarget = btnTrash; cm.IsOpen = true; e.Handled = true;
            };

            btnMain.Click += delegate { NativeWidgetHost.RequestOpenMain(); };
            btnTm.Click   += delegate { try { Process.Start("taskmgr.exe"); } catch {} };
            btnReb.Click  += delegate {
                if (MessageBox.Show("지금 PC를 재부팅하시겠습니까?", "PC 재부팅 확인", MessageBoxButton.YesNo, MessageBoxImage.Question) == MessageBoxResult.Yes) {
                    try { Process.Start("shutdown.exe", "/r /t 0"); } catch {}
                }
            };
            btnShut.Click += delegate {
                if (MessageBox.Show("지금 PC를 완전히 종료하시겠습니까?", "PC 종료 확인", MessageBoxButton.YesNo, MessageBoxImage.Warning) == MessageBoxResult.Yes) {
                    try { Process.Start("shutdown.exe", "/s /t 0"); } catch {}
                }
            };
        }

        private void AttachHoverZoom(FrameworkElement stationarySlot, ScaleTransform sc, TranslateTransform tr, string label) {
            stationarySlot.MouseEnter += delegate {
                _lastActiveUtc = DateTime.UtcNow;
                AnimateZoom(sc, tr, 1.24, -8.0);
                _hoverName.Text = label;
                _hoverPill.Opacity = 1.0;
            };
            stationarySlot.MouseLeave += delegate {
                AnimateZoom(sc, tr, 1.0, 0.0);
                _hoverPill.Opacity = 0.0;
            };
        }

        private static void AnimateZoom(ScaleTransform sc, TranslateTransform tr, double scale, double ty) {
            Duration dur = new Duration(TimeSpan.FromMilliseconds(130));
            CubicEase ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            sc.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(scale, dur) { EasingFunction = ease });
            sc.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(scale, dur) { EasingFunction = ease });
            tr.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(ty, dur) { EasingFunction = ease });
        }

        private static void SetButtonFlash(Button btn, bool enable, string normalBgHex, string normalBorderHex) {
            if (btn == null) return;
            try {
                if (enable) {
                    SolidColorBrush bg = new SolidColorBrush((Color)ColorConverter.ConvertFromString(normalBgHex));
                    SolidColorBrush bd = new SolidColorBrush((Color)ColorConverter.ConvertFromString(normalBorderHex));
                    btn.Background = bg;
                    btn.BorderBrush = bd;
                    Duration dur = new Duration(TimeSpan.FromMilliseconds(620));
                    ColorAnimation bgAnim = new ColorAnimation((Color)ColorConverter.ConvertFromString("#CCEA580C"), dur) {
                        AutoReverse = true,
                        RepeatBehavior = RepeatBehavior.Forever
                    };
                    ColorAnimation bdAnim = new ColorAnimation((Color)ColorConverter.ConvertFromString("#FFFBBF24"), dur) {
                        AutoReverse = true,
                        RepeatBehavior = RepeatBehavior.Forever
                    };
                    bg.BeginAnimation(SolidColorBrush.ColorProperty, bgAnim);
                    bd.BeginAnimation(SolidColorBrush.ColorProperty, bdAnim);
                } else {
                    btn.Background = WidgetCommon.GetBrush(normalBgHex);
                    btn.BorderBrush = WidgetCommon.GetBrush(normalBorderHex);
                }
            } catch {}
        }

        private static void AnimateBounce(TranslateTransform tr) {
            try {
                DoubleAnimation up = new DoubleAnimation(-15.0, new Duration(TimeSpan.FromMilliseconds(120))) {
                    AutoReverse = true,
                    EasingFunction = new BounceEase { Bounces = 1, Bounciness = 2.0, EasingMode = EasingMode.EaseOut }
                };
                tr.BeginAnimation(TranslateTransform.YProperty, up);
            } catch {}
        }

        internal void ApplySync(List<DockItemData> newItems, DockSettingsData newCfg) {
            if (newItems != null) {
                _items = new List<DockItemData>(newItems);
                RenderItems();
                RefreshRunningDotsAndUnpinned();
                ApplyMonitorResolutionScale();
                Recenter();
            }
            if (newCfg != null) {
                _cfg = newCfg;
                _lastActiveUtc = DateTime.UtcNow;
                if (_trayBarPanel != null) {
                    _trayBarPanel.Visibility = _cfg.ShowTaskbarTrayBar ? Visibility.Visible : Visibility.Collapsed;
                }
                if (!_cfg.AutoHide && _isHidden) ShowDock();
                ApplyMonitorResolutionScale();
                UpdateAppBarReservation();
                Recenter();
            }
        }

        private void RenderItems() {
            _itemsPanel.Children.Clear();
            _slotRefs.Clear();

            for (int i = 0; i < _items.Count; i++) {
                DockItemData item = _items[i];
                int idx = i;
                string procName = WidgetCommon.GetDockProcessName(item.Path);

                StackPanel slot = new StackPanel {
                    Orientation = Orientation.Vertical,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Background = Brushes.Transparent,
                    Margin = new Thickness(3, 0, 3, 0)
                };

                ScaleTransform sc = new ScaleTransform(1, 1);
                TranslateTransform tr = new TranslateTransform(0, 0);
                TransformGroup tg = new TransformGroup();
                tg.Children.Add(sc); tg.Children.Add(tr);

                Button btn = new Button {
                    Width = 44, Height = 44,
                    Background = WidgetCommon.GetBrush("#33334155"),
                    BorderBrush = WidgetCommon.GetBrush("#4464748B"),
                    BorderThickness = new Thickness(1),
                    Cursor = Cursors.Hand,
                    RenderTransformOrigin = new Point(0.5, 0.9),
                    RenderTransform = tg
                };

                Grid iconGrid = new Grid { Width = 40, Height = 40 };
                ImageSource ico = WidgetCommon.GetWpfIconFromPath(item.Path);
                if (ico != null) {
                    iconGrid.Children.Add(new Image { Source = ico, Width = 28, Height = 28, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center });
                } else {
                    iconGrid.Children.Add(new TextBlock {
                        Text = string.IsNullOrEmpty(item.Name) ? "?" : item.Name.Substring(0, 1),
                        Foreground = Brushes.White, FontSize = 16, FontWeight = FontWeights.Bold,
                        HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
                    });
                }

                ProgressBar pBar = new ProgressBar {
                    Height = 4, Minimum = 0, Maximum = 100, Value = 0,
                    VerticalAlignment = VerticalAlignment.Bottom,
                    Margin = new Thickness(2, 0, 2, 1),
                    Background = WidgetCommon.GetBrush("#990F172A"),
                    Foreground = WidgetCommon.GetBrush("#22C55E"),
                    BorderThickness = new Thickness(0),
                    Visibility = Visibility.Collapsed
                };
                TextBlock pBadge = new TextBlock {
                    Text = "", FontSize = 8.5, FontWeight = FontWeights.Bold,
                    Foreground = Brushes.White,
                    Background = WidgetCommon.GetBrush("#DD15803D"),
                    Padding = new Thickness(3, 0, 3, 0),
                    HorizontalAlignment = HorizontalAlignment.Right,
                    VerticalAlignment = VerticalAlignment.Top,
                    Visibility = Visibility.Collapsed
                };
                iconGrid.Children.Add(pBar);
                iconGrid.Children.Add(pBadge);
                btn.Content = iconGrid;

                Ellipse dot = new Ellipse {
                    Width = 6, Height = 5,
                    Fill = WidgetCommon.GetBrush("#34D399"),
                    Opacity = 0.0,
                    Margin = new Thickness(0, 4, 0, 0),
                    HorizontalAlignment = HorizontalAlignment.Center
                };

                slot.Children.Add(btn);
                slot.Children.Add(dot);

                DockSlotRef sref = new DockSlotRef { Item = item, ProcName = procName, Btn = btn, Dot = dot, ProgressBar = pBar, ProgressBadge = pBadge, StatusNote = "", LastTitleSig = "", LastBadge = "", Anchor = slot };
                _slotRefs.Add(sref);

                slot.MouseEnter += delegate {
                    _lastActiveUtc = DateTime.UtcNow;
                    AnimateZoom(sc, tr, 1.28, -9.0);
                    _hoverName.Text = string.IsNullOrEmpty(sref.StatusNote) ? item.Name : (item.Name + "  ·  " + sref.StatusNote);
                    _hoverPill.Opacity = 1.0;
                    if (!string.IsNullOrEmpty(procName) && sref.WinCount > 0) {
                        SchedulePreview(slot, item, procName);
                    } else {
                        SchedulePreviewClose();
                    }
                };
                slot.MouseLeave += delegate {
                    AnimateZoom(sc, tr, 1.0, 0.0);
                    _hoverPill.Opacity = 0.0;
                    SchedulePreviewClose();
                };

                btn.Click += delegate {
                    AnimateBounce(tr);
                    _previewHoverTimer.Stop();
                    CloseSwitcher();
                    if (sref.IsFlashing) {
                        sref.IsFlashing = false;
                        SetButtonFlash(btn, false, "#33334155", "#4464748B");
                        sref.Dot.Fill = WidgetCommon.GetBrush("#34D399");
                    }
                    if (!string.IsNullOrEmpty(procName)) {
                        DockWindowInfo[] wins = SystemToolsHelper.GetWindowsByProcessName(procName);
                        if (wins != null && wins.Length == 1) {
                            SystemToolsHelper.ActivateWindow(wins[0].Hwnd);
                            return;
                        } else if (wins != null && wins.Length > 1) {
                            ShowSwitcher(slot, item, procName, wins);
                            return;
                        }
                    }
                    WidgetCommon.StartAppNormal(item.Path);
                };

                btn.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                    CloseSwitcher();
                    ContextMenu cm = BuildContextMenu(item, idx);
                    cm.PlacementTarget = btn;
                    cm.IsOpen = true;
                    e.Handled = true;
                };

                _itemsPanel.Children.Add(slot);
            }
        }

        private static void CheckActiveDownloads(out string chromiumNote, out string firefoxNote) {
            chromiumNote = "";
            firefoxNote = "";
            try {
                string dlDir = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
                if (!Directory.Exists(dlDir)) return;
                DateTime cutoff = DateTime.UtcNow.AddSeconds(-30);
                foreach (string fp in Directory.EnumerateFiles(dlDir)) {
                    string ext = System.IO.Path.GetExtension(fp);
                    if (string.IsNullOrEmpty(ext)) continue;
                    bool isCr = ext.Equals(".crdownload", StringComparison.OrdinalIgnoreCase) || ext.Equals(".opdownload", StringComparison.OrdinalIgnoreCase);
                    bool isFf = ext.Equals(".part", StringComparison.OrdinalIgnoreCase);
                    if (!isCr && !isFf) continue;
                    try {
                        FileInfo fi = new FileInfo(fp);
                        if (fi.LastWriteTimeUtc < cutoff) continue;
                        double mb = fi.Length / (1024.0 * 1024.0);
                        string note = (mb >= 1.0) ? string.Format("⬇ 다운로드 중 ({0:0.1} MB)", mb) : "⬇ 다운로드 중";
                        if (isCr && string.IsNullOrEmpty(chromiumNote)) chromiumNote = note;
                        if (isFf && string.IsNullOrEmpty(firefoxNote)) firefoxNote = note;
                    } catch {}
                }
            } catch {}
        }

        private static bool TryExtractWindowProgress(DockWindowInfo[] wins, string procLower, out int pct, out bool indeterminate, out string note) {
            pct = -1;
            indeterminate = false;
            note = "";
            if (wins == null || wins.Length == 0) return false;
            foreach (DockWindowInfo w in wins) {
                if (w == null || string.IsNullOrWhiteSpace(w.Title)) continue;
                System.Text.RegularExpressions.Match m = System.Text.RegularExpressions.Regex.Match(w.Title, @"(\d{1,3})\s*%");
                if (m.Success) {
                    int v;
                    if (int.TryParse(m.Groups[1].Value, out v) && v >= 0 && v <= 100) {
                        pct = v;
                        note = string.Format("{0}% 진행 중", v);
                        return true;
                    }
                }
                if (procLower == "explorer") {
                    string t = w.Title;
                    if (t.IndexOf("복사", StringComparison.OrdinalIgnoreCase) >= 0 ||
                        t.IndexOf("이동", StringComparison.OrdinalIgnoreCase) >= 0 ||
                        t.IndexOf("삭제", StringComparison.OrdinalIgnoreCase) >= 0 ||
                        t.IndexOf("Copying", StringComparison.OrdinalIgnoreCase) >= 0 ||
                        t.IndexOf("Moving", StringComparison.OrdinalIgnoreCase) >= 0) {
                        indeterminate = true;
                        note = "파일 전송 중";
                        return true;
                    }
                }
            }
            return false;
        }

        private void RefreshRunningDotsAndUnpinned() {
            string crDlNote, ffDlNote;
            CheckActiveDownloads(out crDlNote, out ffDlNote);
            string fgProc = (SystemToolsHelper.GetForegroundProcessName() ?? "").Trim().ToLowerInvariant();

            HashSet<string> pinnedProcs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (DockSlotRef sr in _slotRefs) {
                if (!string.IsNullOrEmpty(sr.ProcName)) pinnedProcs.Add(sr.ProcName);
                int cnt = 0;
                DockWindowInfo[] wins = null;
                if (!string.IsNullOrEmpty(sr.ProcName)) {
                    wins = SystemToolsHelper.GetWindowsByProcessName(sr.ProcName);
                    cnt = (wins != null) ? wins.Length : 0;
                }
                sr.WinCount = cnt;
                if (cnt >= 2) {
                    sr.Dot.Width = 12; sr.Dot.Opacity = 1.0;
                } else if (cnt == 1) {
                    sr.Dot.Width = 6; sr.Dot.Opacity = 1.0;
                } else {
                    sr.Dot.Opacity = 0.0;
                }

                // 진행률 / 다운로드 / 메신저 알림 배지 업데이트
                string pl = (sr.ProcName ?? "").ToLowerInvariant();
                bool isFg = (!string.IsNullOrEmpty(pl) && pl == fgProc);
                int pct = -1; bool indet = false; string note = "";
                bool hasProg = (cnt > 0) && TryExtractWindowProgress(wins, pl, out pct, out indet, out note);
                if (!hasProg && cnt > 0) {
                    bool isCrBrowser = (pl == "chrome" || pl == "msedge" || pl == "brave" || pl == "whale" || pl == "opera" || pl == "vivaldi");
                    if (isCrBrowser && !string.IsNullOrEmpty(crDlNote)) {
                        hasProg = true; indet = true; pct = -1; note = crDlNote;
                    } else if (pl == "firefox" && !string.IsNullOrEmpty(ffDlNote)) {
                        hasProg = true; indet = true; pct = -1; note = ffDlNote;
                    }
                }
                string unreadBadge = "";
                System.Text.StringBuilder titleSigSb = new System.Text.StringBuilder();
                if (cnt > 0 && wins != null) {
                    bool isMsgApp = (pl.Contains("kakao") || pl.Contains("discord") || pl.Contains("slack") ||
                                     pl.Contains("teams") || pl.Contains("telegram") || pl.Contains("line") ||
                                     pl.Contains("outlook") || pl.Contains("thunderbird"));
                    foreach (DockWindowInfo w in wins) {
                        if (w == null || string.IsNullOrWhiteSpace(w.Title)) continue;
                        titleSigSb.Append(w.Title).Append('|');
                        if (!hasProg && isMsgApp && string.IsNullOrEmpty(unreadBadge)) {
                            System.Text.RegularExpressions.Match um = System.Text.RegularExpressions.Regex.Match(w.Title, @"[\(\[](\d{1,3})[\)\]]");
                            if (um.Success) { unreadBadge = um.Groups[1].Value; }
                            else if (w.Title.Contains("•") || w.Title.EndsWith("*")) { unreadBadge = "●"; }
                        }
                    }
                }
                string curTitleSig = titleSigSb.ToString();

                // 백그라운드 프로그램 변경사항(제목 변경 · 새 창/대화상자 · 새 알림 배지) 감지 시 깜박임 이펙트 시작
                if (cnt == 0 || isFg) {
                    if (sr.IsFlashing) {
                        sr.IsFlashing = false;
                        SetButtonFlash(sr.Btn, false, "#33334155", "#4464748B");
                        sr.Dot.Fill = WidgetCommon.GetBrush("#34D399");
                    }
                } else {
                    bool titleChanged = (!string.IsNullOrEmpty(sr.LastTitleSig) && !string.IsNullOrEmpty(curTitleSig) && curTitleSig != sr.LastTitleSig);
                    bool countIncreased = (sr.LastWinCount > 0 && cnt > sr.LastWinCount);
                    bool badgeChanged = (!string.IsNullOrEmpty(unreadBadge) && unreadBadge != sr.LastBadge);
                    if ((titleChanged || countIncreased || badgeChanged) && !sr.IsFlashing) {
                        sr.IsFlashing = true;
                        SetButtonFlash(sr.Btn, true, "#33334155", "#4464748B");
                        sr.Dot.Fill = WidgetCommon.GetBrush("#FB923C");
                    }
                }
                sr.LastWinCount = cnt;
                sr.LastTitleSig = curTitleSig;
                sr.LastBadge = unreadBadge;

                sr.StatusNote = hasProg ? note : (!string.IsNullOrEmpty(unreadBadge) ? ("새 알림 (" + unreadBadge + ")") : (sr.IsFlashing ? "변경 알림" : ""));
                if (sr.ProgressBar != null) {
                    if (hasProg) {
                        sr.ProgressBar.Visibility = Visibility.Visible;
                        sr.ProgressBar.IsIndeterminate = indet;
                        if (!indet && pct >= 0) sr.ProgressBar.Value = pct;
                        if (sr.ProgressBadge != null) {
                            sr.ProgressBadge.Background = WidgetCommon.GetBrush("#DD15803D");
                            sr.ProgressBadge.Text = (!indet && pct >= 0) ? (pct + "%") : "⬇";
                            sr.ProgressBadge.Visibility = Visibility.Visible;
                        }
                    } else if (!string.IsNullOrEmpty(unreadBadge)) {
                        sr.ProgressBar.Visibility = Visibility.Collapsed;
                        sr.ProgressBar.IsIndeterminate = false;
                        if (sr.ProgressBadge != null) {
                            sr.ProgressBadge.Background = WidgetCommon.GetBrush("#EEEF4444");
                            sr.ProgressBadge.Text = unreadBadge;
                            sr.ProgressBadge.Visibility = Visibility.Visible;
                        }
                    } else {
                        sr.ProgressBar.Visibility = Visibility.Collapsed;
                        sr.ProgressBar.IsIndeterminate = false;
                        if (sr.ProgressBadge != null) sr.ProgressBadge.Visibility = Visibility.Collapsed;
                    }
                }
            }

            DockRunningApp[] running = SystemToolsHelper.GetAllRunningApps();
            List<DockRunningApp> unpinned = new List<DockRunningApp>();
            System.Text.StringBuilder sig = new System.Text.StringBuilder();
            if (running != null) {
                foreach (DockRunningApp app in running) {
                    if (app == null || string.IsNullOrWhiteSpace(app.ProcName)) continue;
                    if (pinnedProcs.Contains(app.ProcName)) continue;
                    if (app.ProcName.Equals("Win11_Optimizer_Pro", StringComparison.OrdinalIgnoreCase)) continue;
                    unpinned.Add(app);
                    sig.Append(app.ProcName).Append(':').Append(app.WindowCount).Append('|');

                    // 미고정 실행 앱도 백그라운드 변경사항 감지 시 깜박임 알림 적용
                    string upl = app.ProcName.ToLowerInvariant();
                    bool uFg = (upl == fgProc);
                    DockWindowInfo[] uWins = SystemToolsHelper.GetWindowsByProcessName(app.ProcName);
                    System.Text.StringBuilder uSb = new System.Text.StringBuilder();
                    if (uWins != null) {
                        foreach (DockWindowInfo uw in uWins) {
                            if (uw != null && !string.IsNullOrWhiteSpace(uw.Title)) uSb.Append(uw.Title).Append('|');
                        }
                    }
                    string uCurTitle = uSb.ToString();
                    string uPrevTitle;
                    bool hasPrev = _unpinnedTitleCache.TryGetValue(app.ProcName, out uPrevTitle);
                    _unpinnedTitleCache[app.ProcName] = uCurTitle;

                    Button existingBtn;
                    _unpinnedBtnMap.TryGetValue(app.ProcName, out existingBtn);
                    if (uFg) {
                        if (_flashingUnpinned.Remove(app.ProcName) && existingBtn != null) {
                            SetButtonFlash(existingBtn, false, "#2838BDF8", "#4438BDF8");
                        }
                    } else if (hasPrev && !string.IsNullOrEmpty(uPrevTitle) && !string.IsNullOrEmpty(uCurTitle) && uCurTitle != uPrevTitle) {
                        if (_flashingUnpinned.Add(app.ProcName) && existingBtn != null) {
                            SetButtonFlash(existingBtn, true, "#2838BDF8", "#4438BDF8");
                        }
                    }
                }
            }

            string newSig = sig.ToString();
            if (newSig == _lastRunningSig) return;
            _lastRunningSig = newSig;

            _runningPanel.Children.Clear();
            _unpinnedBtnMap.Clear();
            _sepRunning.Visibility = (unpinned.Count > 0) ? Visibility.Visible : Visibility.Collapsed;

            foreach (DockRunningApp app in unpinned) {
                DockRunningApp localApp = app;
                DockItemData pseudoItem = new DockItemData { Name = localApp.DisplayName ?? localApp.ProcName, Path = localApp.ExePath ?? "" };

                StackPanel slot = new StackPanel {
                    Orientation = Orientation.Vertical,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Background = Brushes.Transparent,
                    Margin = new Thickness(3, 0, 3, 0)
                };
                ScaleTransform sc = new ScaleTransform(1, 1);
                TranslateTransform tr = new TranslateTransform(0, 0);
                TransformGroup tg = new TransformGroup();
                tg.Children.Add(sc); tg.Children.Add(tr);

                Button btn = new Button {
                    Width = 44, Height = 44,
                    Background = WidgetCommon.GetBrush("#2838BDF8"),
                    BorderBrush = WidgetCommon.GetBrush("#4438BDF8"),
                    BorderThickness = new Thickness(1),
                    Cursor = Cursors.Hand,
                    RenderTransformOrigin = new Point(0.5, 0.9),
                    RenderTransform = tg
                };
                _unpinnedBtnMap[localApp.ProcName] = btn;
                if (_flashingUnpinned.Contains(localApp.ProcName)) {
                    SetButtonFlash(btn, true, "#2838BDF8", "#4438BDF8");
                }

                ImageSource ico = WidgetCommon.GetWpfIconFromPath(localApp.ExePath);
                if (ico != null) {
                    btn.Content = new Image { Source = ico, Width = 28, Height = 28 };
                } else {
                    btn.Content = new TextBlock { Text = localApp.ProcName.Substring(0, 1).ToUpper(), Foreground = Brushes.White, FontWeight = FontWeights.Bold };
                }

                Ellipse dot = new Ellipse {
                    Width = localApp.WindowCount >= 2 ? 12 : 6, Height = 5,
                    Fill = WidgetCommon.GetBrush("#38BDF8"),
                    Opacity = 1.0,
                    Margin = new Thickness(0, 4, 0, 0),
                    HorizontalAlignment = HorizontalAlignment.Center
                };
                slot.Children.Add(btn);
                slot.Children.Add(dot);

                slot.MouseEnter += delegate {
                    _lastActiveUtc = DateTime.UtcNow;
                    AnimateZoom(sc, tr, 1.26, -9.0);
                    _hoverName.Text = _flashingUnpinned.Contains(localApp.ProcName) ? (localApp.ProcName + "  ·  변경 알림") : localApp.ProcName;
                    _hoverPill.Opacity = 1.0;
                    SchedulePreview(slot, pseudoItem, localApp.ProcName);
                };
                slot.MouseLeave += delegate {
                    AnimateZoom(sc, tr, 1.0, 0.0);
                    _hoverPill.Opacity = 0.0;
                    SchedulePreviewClose();
                };
                btn.Click += delegate {
                    AnimateBounce(tr);
                    _previewHoverTimer.Stop();
                    CloseSwitcher();
                    if (_flashingUnpinned.Remove(localApp.ProcName)) {
                        SetButtonFlash(btn, false, "#2838BDF8", "#4438BDF8");
                    }
                    DockWindowInfo[] wins = SystemToolsHelper.GetWindowsByProcessName(localApp.ProcName);
                    if (wins != null && wins.Length == 1) {
                        SystemToolsHelper.ActivateWindow(wins[0].Hwnd);
                    } else if (wins != null && wins.Length > 1) {
                        ShowSwitcher(slot, pseudoItem, localApp.ProcName, wins);
                    }
                };
                btn.MouseRightButtonUp += delegate(object s, MouseButtonEventArgs e) {
                    CloseSwitcher();
                    ContextMenu cm = new ContextMenu();
                    cm.Opened += delegate { _menuOpen = true; };
                    cm.Closed += delegate { _menuOpen = false; _lastActiveUtc = DateTime.UtcNow; };
                    if (!string.IsNullOrWhiteSpace(localApp.ExePath)) {
                        MenuItem miPin = new MenuItem { Header = "📌  독에 고정" };
                        miPin.Click += delegate {
                            _items.Add(new DockItemData { Name = localApp.ProcName, Path = localApp.ExePath });
                            WidgetCommon.SaveDockItems(_items);
                            NativeDockManager.SyncAllDocks(true, false);
                        };
                        cm.Items.Add(miPin);
                    }
                    MenuItem miCloseWin = new MenuItem { Header = "✕  창 닫기" };
                    miCloseWin.Click += delegate {
                        DockWindowInfo[] wins = SystemToolsHelper.GetWindowsByProcessName(localApp.ProcName);
                        if (wins != null && wins.Length > 0) SystemToolsHelper.CloseWindowGracefully(wins[0].Hwnd);
                    };
                    cm.Items.Add(miCloseWin);
                    cm.PlacementTarget = btn; cm.IsOpen = true; e.Handled = true;
                };

                _runningPanel.Children.Add(slot);
            }
        }

        private void SetupPreviewTimers() {
            _previewHoverTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(220) };
            _previewHoverTimer.Tick += delegate {
                _previewHoverTimer.Stop();
                if (_pendingAnchor != null && !string.IsNullOrEmpty(_pendingProcName)) {
                    DockWindowInfo[] wins = SystemToolsHelper.GetWindowsByProcessName(_pendingProcName);
                    if (wins != null && wins.Length > 0) {
                        ShowSwitcher(_pendingAnchor, _pendingItem, _pendingProcName, wins);
                    }
                }
            };

            _previewCloseTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(120) };
            _previewCloseTimer.Tick += delegate {
                _previewCloseTimer.Stop();
                if (_switcherWin != null && _switcherWin.IsVisible && !_switcherWin.IsMouseOver) {
                    CloseSwitcher();
                }
            };
        }

        private void SchedulePreview(FrameworkElement anchor, DockItemData item, string procName) {
            _previewCloseTimer.Stop();
            _pendingAnchor = anchor;
            _pendingItem = item;
            _pendingProcName = procName;
            _previewHoverTimer.Stop();
            _previewHoverTimer.Start();
        }

        private void SchedulePreviewClose() {
            _previewHoverTimer.Stop();
            _previewCloseTimer.Stop();
            _previewCloseTimer.Start();
        }

        private void CloseSwitcher() {
            foreach (long tid in _thumbIds) {
                try { SystemToolsHelper.UnregisterLiveThumbnail(tid); } catch {}
            }
            _thumbIds.Clear();
            if (_switcherWin != null) {
                try { _switcherWin.Close(); } catch {}
                _switcherWin = null;
            }
        }

        private void ShowSwitcher(FrameworkElement anchor, DockItemData item, string procName, DockWindowInfo[] wins) {
            CloseSwitcher();
            if (wins == null || wins.Length == 0) return;

            Window sw = new Window {
                Title = "Window Preview",
                SizeToContent = SizeToContent.WidthAndHeight,
                WindowStartupLocation = WindowStartupLocation.Manual,
                Left = -32000, Top = -32000,
                WindowStyle = WindowStyle.None,
                AllowsTransparency = false,
                Background = WidgetCommon.GetBrush("#0F172A"),
                Topmost = true, ShowInTaskbar = false, ResizeMode = ResizeMode.NoResize,
                FontFamily = new FontFamily("Malgun Gothic")
            };

            StackPanel rootSw = new StackPanel { Margin = new Thickness(10, 8, 10, 10) };

            Grid topHdr = new Grid { Margin = new Thickness(4, 0, 4, 6) };
            topHdr.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topHdr.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            StackPanel titleSp = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleSp.Children.Add(new TextBlock {
                Text = (item != null && !string.IsNullOrWhiteSpace(item.Name)) ? item.Name : procName,
                Foreground = WidgetCommon.GetBrush("#F8FAFC"), FontSize = 12, FontWeight = FontWeights.Bold,
                Margin = new Thickness(0, 0, 6, 0)
            });
            titleSp.Children.Add(new TextBlock {
                Text = string.Format("({0}개 창)", wins.Length),
                Foreground = WidgetCommon.GetBrush("#38BDF8"), FontSize = 10.5, FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center
            });
            Grid.SetColumn(titleSp, 0);
            topHdr.Children.Add(titleSp);

            if (item != null && !string.IsNullOrWhiteSpace(item.Path)) {
                Button btnNewInst = new Button {
                    Content = "＋ 새 창", Height = 21, Padding = new Thickness(8, 0, 8, 0),
                    Background = WidgetCommon.GetBrush("#330284C7"), Foreground = WidgetCommon.GetBrush("#E0F2FE"),
                    BorderBrush = WidgetCommon.GetBrush("#5538BDF8"), BorderThickness = new Thickness(1),
                    FontSize = 10, FontWeight = FontWeights.Bold, Cursor = Cursors.Hand
                };
                btnNewInst.Click += delegate {
                    CloseSwitcher();
                    WidgetCommon.StartAppNormal(item.Path);
                };
                Grid.SetColumn(btnNewInst, 1);
                topHdr.Children.Add(btnNewInst);
            }
            rootSw.Children.Add(topHdr);

            RefreshMonitorInfo();
            List<KeyValuePair<Border, long>> thumbSlots = new List<KeyValuePair<Border, long>>();

            if (wins.Length > 10) {
                // 11개 이상일 때는 화면을 가리지 않도록 깔끔한 스크롤 목록(List) 모드로 전체 창 표시
                ImageSource listIco = (item != null && !string.IsNullOrWhiteSpace(item.Path))
                    ? WidgetCommon.GetWpfIconFromPath(item.Path) : null;
                StackPanel listPanel = new StackPanel { Width = 340 };
                for (int i = 0; i < wins.Length; i++) {
                    DockWindowInfo wi = wins[i];
                    long hwndTarget = wi.Hwnd;
                    Border row = new Border {
                        Background = WidgetCommon.GetBrush("#1E293B"),
                        BorderBrush = WidgetCommon.GetBrush("#334155"),
                        BorderThickness = new Thickness(1),
                        CornerRadius = new CornerRadius(7),
                        Margin = new Thickness(0, 0, 0, 4),
                        Padding = new Thickness(8, 6, 6, 6),
                        Cursor = Cursors.Hand
                    };
                    Grid rg = new Grid();
                    rg.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    rg.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    rg.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    if (listIco != null) {
                        Image im = new Image { Source = listIco, Width = 16, Height = 16, Margin = new Thickness(0, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center };
                        Grid.SetColumn(im, 0);
                        rg.Children.Add(im);
                    } else {
                        TextBlock idxTb = new TextBlock {
                            Text = (i + 1).ToString() + ".", Foreground = WidgetCommon.GetBrush("#38BDF8"),
                            FontSize = 11, FontWeight = FontWeights.Bold, Margin = new Thickness(0, 0, 7, 0), VerticalAlignment = VerticalAlignment.Center
                        };
                        Grid.SetColumn(idxTb, 0);
                        rg.Children.Add(idxTb);
                    }

                    TextBlock titleTb = new TextBlock {
                        Text = string.IsNullOrWhiteSpace(wi.Title) ? procName : wi.Title,
                        Foreground = WidgetCommon.GetBrush("#F1F5F9"), FontSize = 11.5, FontWeight = FontWeights.SemiBold,
                        TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 6, 0)
                    };
                    Grid.SetColumn(titleTb, 1);
                    rg.Children.Add(titleTb);

                    Button btnX = new Button {
                        Content = "✕", Width = 22, Height = 20, FontSize = 9.5,
                        Background = WidgetCommon.GetBrush("#44EF4444"), Foreground = WidgetCommon.GetBrush("#FCA5A5"),
                        BorderThickness = new Thickness(0), Cursor = Cursors.Hand
                    };
                    Grid.SetColumn(btnX, 2);
                    rg.Children.Add(btnX);

                    row.Child = rg;
                    row.MouseEnter += delegate { row.Background = WidgetCommon.GetBrush("#3338BDF8"); row.BorderBrush = WidgetCommon.GetBrush("#6638BDF8"); };
                    row.MouseLeave += delegate { row.Background = WidgetCommon.GetBrush("#1E293B"); row.BorderBrush = WidgetCommon.GetBrush("#334155"); };
                    row.MouseLeftButtonUp += delegate {
                        CloseSwitcher();
                        SystemToolsHelper.ActivateWindow(hwndTarget);
                    };
                    btnX.Click += delegate(object s, RoutedEventArgs e) {
                        e.Handled = true;
                        SystemToolsHelper.CloseWindowGracefully(hwndTarget);
                        CloseSwitcher();
                    };
                    listPanel.Children.Add(row);
                }
                ScrollViewer sv = new ScrollViewer {
                    MaxHeight = 420,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                    Content = listPanel
                };
                rootSw.Children.Add(sv);
            } else {
                // 10개 이하일 때는 실시간 DWM GPU 썸네일 카드(WrapPanel 자동 줄바꿈)
                double swDpiX = 1.0;
                try {
                    PresentationSource psSw = PresentationSource.FromVisual(_win);
                    if (psSw != null && psSw.CompositionTarget != null) {
                        swDpiX = Math.Max(0.5, psSw.CompositionTarget.TransformToDevice.M11);
                    }
                } catch {}
                double monEffW = (_mon != null && _mon.Width > 0) ? (_mon.Width / swDpiX) : 1600.0;
                int maxCols = Math.Max(3, Math.Min(5, (int)Math.Floor((monEffW - 48.0) / 208.0)));
                WrapPanel cards = new WrapPanel { Orientation = Orientation.Horizontal, MaxWidth = maxCols * 208.0 };

                for (int i = 0; i < wins.Length; i++) {
                    DockWindowInfo wi = wins[i];
                    Border card = new Border {
                        Width = 200, Background = WidgetCommon.GetBrush("#1E293B"),
                        BorderBrush = WidgetCommon.GetBrush("#334155"), BorderThickness = new Thickness(1),
                        CornerRadius = new CornerRadius(10), Margin = new Thickness(4), Padding = new Thickness(6),
                        Cursor = Cursors.Hand
                    };
                    StackPanel sp = new StackPanel();
                    Grid hdr = new Grid { Margin = new Thickness(0, 0, 0, 5) };
                    hdr.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    hdr.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    TextBlock tb = new TextBlock {
                        Text = string.IsNullOrWhiteSpace(wi.Title) ? procName : wi.Title,
                        Foreground = WidgetCommon.GetBrush("#F1F5F9"), FontSize = 11, FontWeight = FontWeights.SemiBold,
                        TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center
                    };
                    Button btnX = new Button {
                        Content = "✕", Width = 20, Height = 18, FontSize = 9.5,
                        Background = WidgetCommon.GetBrush("#44EF4444"), Foreground = WidgetCommon.GetBrush("#FCA5A5"),
                        BorderThickness = new Thickness(0), Cursor = Cursors.Hand
                    };
                    Grid.SetColumn(tb, 0); Grid.SetColumn(btnX, 1);
                    hdr.Children.Add(tb); hdr.Children.Add(btnX);

                    Border thumbBox = new Border {
                        Width = 186, Height = 108, Background = WidgetCommon.GetBrush("#0B1120"),
                        CornerRadius = new CornerRadius(6)
                    };
                    sp.Children.Add(hdr);
                    sp.Children.Add(thumbBox);
                    card.Child = sp;

                    long hwndTarget = wi.Hwnd;
                    card.MouseLeftButtonUp += delegate {
                        CloseSwitcher();
                        SystemToolsHelper.ActivateWindow(hwndTarget);
                    };
                    btnX.Click += delegate(object s, RoutedEventArgs e) {
                        e.Handled = true;
                        SystemToolsHelper.CloseWindowGracefully(hwndTarget);
                        CloseSwitcher();
                    };

                    thumbSlots.Add(new KeyValuePair<Border, long>(thumbBox, hwndTarget));
                    cards.Children.Add(card);
                }

                rootSw.Children.Add(cards);
            }
            sw.Content = rootSw;
            sw.MouseEnter += delegate { _previewCloseTimer.Stop(); _lastActiveUtc = DateTime.UtcNow; };
            sw.MouseLeave += delegate { SchedulePreviewClose(); };
            sw.Closed += delegate {
                foreach (long tid in _thumbIds) { try { SystemToolsHelper.UnregisterLiveThumbnail(tid); } catch {} }
                _thumbIds.Clear();
                if (_switcherWin == sw) _switcherWin = null;
            };
            sw.ContentRendered += delegate {
                try {
                    long destHwnd = new WindowInteropHelper(sw).Handle.ToInt64();
                    SystemToolsHelper.SetWindowRoundedCorners(destHwnd);
                    int[] swRect = SystemToolsHelper.GetWindowPhysicalRect(destHwnd);
                    RefreshMonitorInfo();
                    System.Drawing.Rectangle area = _cfg.HideTaskbarCompletely ? GetMonitorBounds() : GetMonitorWorkArea();
                    if (swRect != null && swRect.Length == 4) {
                        int swW = swRect[2] - swRect[0];
                        int swH = swRect[3] - swRect[1];
                        Point ptScr = anchor.PointToScreen(new Point(anchor.ActualWidth / 2.0, 0));
                        int pxL = (int)Math.Round(ptScr.X - swW / 2.0);
                        pxL = Math.Max(area.Left + 8, Math.Min(area.Right - swW - 8, pxL));
                        int pxT = Math.Max(area.Top + 8, (int)Math.Round(ptScr.Y) - swH - 12);
                        SystemToolsHelper.MoveWindowPhysical(destHwnd, pxL, pxT);
                    }
                    PresentationSource ps = PresentationSource.FromVisual(sw);
                    Matrix toDev = (ps != null && ps.CompositionTarget != null) ? ps.CompositionTarget.TransformToDevice : Matrix.Identity;
                    foreach (KeyValuePair<Border, long> kv in thumbSlots) {
                        Border box = kv.Key;
                        Point p1 = toDev.Transform(box.TransformToAncestor(sw).Transform(new Point(0, 0)));
                        Point p2 = toDev.Transform(box.TransformToAncestor(sw).Transform(new Point(box.ActualWidth, box.ActualHeight)));
                        long tid = SystemToolsHelper.RegisterLiveThumbnail(destHwnd, kv.Value, (int)Math.Round(p1.X), (int)Math.Round(p1.Y), (int)Math.Round(p2.X), (int)Math.Round(p2.Y));
                        if (tid != 0) _thumbIds.Add(tid);
                    }
                } catch {}
            };

            _switcherWin = sw;
            sw.Show();
        }

        private ContextMenu BuildContextMenu(DockItemData targetItem, int targetIdx) {
            ContextMenu cm = new ContextMenu();
            cm.Opened += delegate { _menuOpen = true; _lastActiveUtc = DateTime.UtcNow; };
            cm.Closed += delegate { _menuOpen = false; _lastActiveUtc = DateTime.UtcNow; };

            if (targetItem != null) {
                MenuItem miRun = new MenuItem { Header = string.Format("▶  '{0}' 새 창으로 실행 (일반)", targetItem.Name), FontWeight = FontWeights.Bold };
                miRun.Click += delegate { WidgetCommon.StartAppNormal(targetItem.Path); };
                cm.Items.Add(miRun);

                MenuItem miAdm = new MenuItem { Header = string.Format("🛡  '{0}' 관리자 권한으로 실행", targetItem.Name) };
                miAdm.Click += delegate { WidgetCommon.StartAppAdmin(targetItem.Path); };
                cm.Items.Add(miAdm);

                if (targetIdx > 0) {
                    MenuItem miL = new MenuItem { Header = "◀  왼쪽으로 이동" };
                    miL.Click += delegate {
                        DockItemData tmp = _items[targetIdx - 1];
                        _items[targetIdx - 1] = _items[targetIdx];
                        _items[targetIdx] = tmp;
                        WidgetCommon.SaveDockItems(_items);
                        NativeDockManager.SyncAllDocks(true, false);
                    };
                    cm.Items.Add(miL);
                }
                if (targetIdx >= 0 && targetIdx < _items.Count - 1) {
                    MenuItem miR = new MenuItem { Header = "▶  오른쪽으로 이동" };
                    miR.Click += delegate {
                        DockItemData tmp = _items[targetIdx + 1];
                        _items[targetIdx + 1] = _items[targetIdx];
                        _items[targetIdx] = tmp;
                        WidgetCommon.SaveDockItems(_items);
                        NativeDockManager.SyncAllDocks(true, false);
                    };
                    cm.Items.Add(miR);
                }

                MenuItem miDel = new MenuItem { Header = string.Format("✕  '{0}' 독에서 제거", targetItem.Name) };
                miDel.Click += delegate {
                    _items.Remove(targetItem);
                    WidgetCommon.SaveDockItems(_items);
                    NativeDockManager.SyncAllDocks(true, false);
                };
                cm.Items.Add(miDel);
                cm.Items.Add(new Separator());
            }

            MenuItem miAdd = new MenuItem { Header = "＋  프로그램 추가 (검색 · 파일 · 폴더)" };
            miAdd.Click += delegate {
                _dialogOpen = true;
                try {
                    ShowDockAppPicker();
                } finally { _dialogOpen = false; _lastActiveUtc = DateTime.UtcNow; }
            };
            cm.Items.Add(miAdd);

            MenuItem miAh = new MenuItem {
                Header = _cfg.AutoHide
                    ? string.Format("✓  앱 독 자동 숨김 ({0}초 후 숨김 / 마우스오버): ON", _cfg.AutoHideDelaySec)
                    : string.Format("👁  앱 독 자동 숨김 ({0}초 후 숨김 / 마우스오버): OFF", _cfg.AutoHideDelaySec)
            };
            miAh.Click += delegate {
                _cfg.AutoHide = !_cfg.AutoHide;
                WidgetCommon.SaveDockSettings(_cfg);
                NativeDockManager.SyncAllDocks(false, true);
            };
            cm.Items.Add(miAh);

            bool tbAuto = SystemToolsHelper.GetTaskbarAutoHide();
            MenuItem miTb = new MenuItem { Header = tbAuto ? "✓  작업 표시줄 자동 숨기기: ON (클릭하여 해제)" : "⬇  작업 표시줄 자동 숨기기: OFF (클릭하여 켜기)" };
            miTb.Click += delegate {
                SystemToolsHelper.SetTaskbarAutoHide(!tbAuto);
                Recenter();
            };
            cm.Items.Add(miTb);

            bool tbFull = !SystemToolsHelper.IsTaskbarVisible();
            MenuItem miTbFull = new MenuItem { Header = tbFull ? "✓  작업 표시줄 완전 숨김 (독 단독): ON (클릭하여 복원)" : "🙈  작업 표시줄 완전 숨김 (독 종료 시 자동 복원): OFF" };
            miTbFull.Click += delegate {
                bool next = !tbFull;
                SystemToolsHelper.SetTaskbarCompletelyHidden(next);
                _cfg.HideTaskbarCompletely = next;
                WidgetCommon.SaveDockSettings(_cfg);
                NativeDockManager.SyncAllDocks(false, true);
            };
            cm.Items.Add(miTbFull);

            MenuItem miTrayBar = new MenuItem { Header = _cfg.ShowTaskbarTrayBar ? "✓  작업 표시줄 상태 바 (시계·한/영·네트워크·알림): ON" : "🕒  작업 표시줄 상태 바 (시계·한/영·네트워크·알림): OFF" };
            miTrayBar.Click += delegate {
                _cfg.ShowTaskbarTrayBar = !_cfg.ShowTaskbarTrayBar;
                WidgetCommon.SaveDockSettings(_cfg);
                NativeDockManager.SyncAllDocks(false, true);
            };
            cm.Items.Add(miTrayBar);

            bool autoStart = WidgetCommon.TestAutoTaskScheduled("Win11_Optimizer_AutoDock");
            MenuItem miAuto = new MenuItem { Header = autoStart ? "✓  시작 시 앱 독 자동실행: ON (클릭하여 해제)" : "🚀  시작 시 앱 독 자동실행: OFF (클릭하여 등록)" };
            miAuto.Click += delegate {
                bool next = WidgetCommon.SetAutoTaskStartup("Win11_Optimizer_AutoDock", "-DockOnly", !autoStart);
                MessageBox.Show(next ? "Windows 시작 시 앱 독 자동 실행이 등록되었습니다!" : "Windows 시작 시 앱 독 자동 실행이 해제되었습니다.",
                    "앱 독 시작 자동실행", MessageBoxButton.OK, MessageBoxImage.Information);
            };
            cm.Items.Add(miAuto);

            cm.Items.Add(new Separator());

            MenuItem miMain = new MenuItem { Header = "⚙  메인 창 열기" };
            miMain.Click += delegate { NativeWidgetHost.RequestOpenMain(); };
            cm.Items.Add(miMain);

            MenuItem miClose = new MenuItem { Header = "✕  앱 독 닫기" };
            miClose.Click += delegate { NativeDockManager.CloseAll(); };
            cm.Items.Add(miClose);

            return cm;
        }

        private void ShowDockAppPicker() {
            string xaml = @"
<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
        xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
        Title=""앱 독 프로그램 추가"" Width=""480"" Height=""460""
        WindowStartupLocation=""CenterScreen"" ResizeMode=""NoResize"" Topmost=""True""
        Background=""#0F172A"" Foreground=""#F1F5F9"" FontFamily=""Malgun Gothic"">
    <Grid Margin=""14"">
        <Grid.RowDefinitions>
            <RowDefinition Height=""Auto""/>
            <RowDefinition Height=""Auto""/>
            <RowDefinition Height=""*""/>
            <RowDefinition Height=""Auto""/>
        </Grid.RowDefinitions>
        <TextBlock x:Name=""TxtPickStatus"" Grid.Row=""0"" Text=""설치된 앱을 검색해 더블클릭하거나 [선택 앱 추가]로 여러 개를 연속 추가할 수 있습니다.""
                   Foreground=""#94A3B8"" FontSize=""11"" Margin=""0,0,0,8"" TextWrapping=""Wrap""/>
        <TextBox x:Name=""TxtPickSearch"" Grid.Row=""1"" Height=""30"" Padding=""8,4"" FontSize=""12.5"" Margin=""0,0,0,8""
                 Background=""#1E293B"" Foreground=""White"" BorderBrush=""#38BDF8"" VerticalContentAlignment=""Center""/>
        <ListBox x:Name=""LstPickApps"" Grid.Row=""2"" Background=""#162033"" Foreground=""#F1F5F9""
                 BorderBrush=""#334155"" FontSize=""12"" Margin=""0,0,0,10""/>
        <Grid Grid.Row=""3"">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width=""Auto""/>
                <ColumnDefinition Width=""Auto""/>
                <ColumnDefinition Width=""*""/>
                <ColumnDefinition Width=""Auto""/>
                <ColumnDefinition Width=""Auto""/>
            </Grid.ColumnDefinitions>
            <Button x:Name=""BtnPickFile"" Grid.Column=""0"" Content=""직접 파일 찾기"" Width=""98"" Height=""30"" Margin=""0,0,6,0""
                    Background=""#334155"" Foreground=""White"" BorderThickness=""0"" Cursor=""Hand""/>
            <Button x:Name=""BtnPickFolder"" Grid.Column=""1"" Content=""폴더 추가"" Width=""74"" Height=""30""
                    Background=""#334155"" Foreground=""White"" BorderThickness=""0"" Cursor=""Hand""/>
            <Button x:Name=""BtnPickAdd"" Grid.Column=""3"" Content=""선택 앱 추가"" Width=""96"" Height=""30"" Margin=""0,0,6,0""
                    Background=""#0284C7"" Foreground=""White"" FontWeight=""Bold"" BorderThickness=""0"" Cursor=""Hand""/>
            <Button x:Name=""BtnPickClose"" Grid.Column=""4"" Content=""닫기"" Width=""60"" Height=""30""
                    Background=""#475569"" Foreground=""White"" BorderThickness=""0"" Cursor=""Hand""/>
        </Grid>
    </Grid>
</Window>";

            Window dlg = (Window)XamlReader.Parse(xaml);
            TextBlock txtStatus = (TextBlock)dlg.FindName("TxtPickStatus");
            TextBox txtSearch = (TextBox)dlg.FindName("TxtPickSearch");
            ListBox lst = (ListBox)dlg.FindName("LstPickApps");
            Button btnFile = (Button)dlg.FindName("BtnPickFile");
            Button btnFolder = (Button)dlg.FindName("BtnPickFolder");
            Button btnAdd = (Button)dlg.FindName("BtnPickAdd");
            Button btnClose = (Button)dlg.FindName("BtnPickClose");

            List<DockItemData> candidates = new List<DockItemData>();
            HashSet<string> seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            string[] dirs = new string[] {
                System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonStartMenu), "Programs"),
                System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.StartMenu), "Programs"),
                Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory)
            };
            foreach (string dir in dirs) {
                if (!Directory.Exists(dir)) continue;
                try {
                    foreach (string lnk in Directory.GetFiles(dir, "*.lnk", SearchOption.AllDirectories)) {
                        string nm = System.IO.Path.GetFileNameWithoutExtension(lnk);
                        if (string.IsNullOrWhiteSpace(nm) || nm.IndexOf("Uninstall", StringComparison.OrdinalIgnoreCase) >= 0) continue;
                        if (seen.Add(nm)) candidates.Add(new DockItemData { Name = nm, Path = lnk });
                    }
                } catch {}
            }
            candidates.Sort(delegate(DockItemData a, DockItemData b) { return string.Compare(a.Name, b.Name, StringComparison.OrdinalIgnoreCase); });

            Action renderList = delegate {
                string q = (txtSearch.Text ?? "").Trim();
                lst.Items.Clear();
                foreach (DockItemData c in candidates) {
                    if (string.IsNullOrEmpty(q) || c.Name.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0) {
                        lst.Items.Add(new ListBoxItem { Content = c.Name, Tag = c });
                    }
                }
            };

            Action<DockItemData> addItem = delegate(DockItemData item) {
                if (item == null) return;
                _items.Add(new DockItemData { Name = item.Name, Path = item.Path });
                WidgetCommon.SaveDockItems(_items);
                NativeDockManager.SyncAllDocks(true, false);
                txtStatus.Text = string.Format("✓ '{0}' 추가 완료! 계속 선택하거나 [닫기]를 누르세요.", item.Name);
            };

            txtSearch.TextChanged += delegate { renderList(); };
            btnAdd.Click += delegate {
                ListBoxItem lbi = lst.SelectedItem as ListBoxItem;
                if (lbi != null) addItem(lbi.Tag as DockItemData);
            };
            lst.MouseDoubleClick += delegate {
                ListBoxItem lbi = lst.SelectedItem as ListBoxItem;
                if (lbi != null) addItem(lbi.Tag as DockItemData);
            };
            btnFile.Click += delegate {
                Microsoft.Win32.OpenFileDialog ofd = new Microsoft.Win32.OpenFileDialog {
                    Title = "앱 독에 추가할 프로그램 또는 바로가기 선택",
                    Filter = "실행 파일 및 바로가기 (*.exe;*.lnk;*.bat;*.cmd)|*.exe;*.lnk;*.bat;*.cmd|모든 파일 (*.*)|*.*"
                };
                if (ofd.ShowDialog() == true && !string.IsNullOrWhiteSpace(ofd.FileName)) {
                    addItem(new DockItemData { Name = System.IO.Path.GetFileNameWithoutExtension(ofd.FileName), Path = ofd.FileName });
                }
            };
            btnFolder.Click += delegate {
                using (System.Windows.Forms.FolderBrowserDialog fbd = new System.Windows.Forms.FolderBrowserDialog()) {
                    fbd.Description = "앱 독에 추가할 폴더 선택";
                    if (fbd.ShowDialog() == System.Windows.Forms.DialogResult.OK && !string.IsNullOrWhiteSpace(fbd.SelectedPath)) {
                        string nm = System.IO.Path.GetFileName(fbd.SelectedPath.TrimEnd('\\'));
                        if (string.IsNullOrWhiteSpace(nm)) nm = fbd.SelectedPath;
                        addItem(new DockItemData { Name = nm, Path = fbd.SelectedPath });
                    }
                }
            };
            btnClose.Click += delegate { dlg.Close(); };

            renderList();
            dlg.ShowDialog();
        }

        private void ApplyMonitorResolutionScale() {
            if (_rootStack == null || _rootScale == null || _win == null) return;
            try {
                RefreshMonitorInfo();
                double dpiX = 1.0, dpiY = 1.0;
                try {
                    PresentationSource ps = PresentationSource.FromVisual(_win);
                    if (ps != null && ps.CompositionTarget != null) {
                        dpiX = Math.Max(0.5, ps.CompositionTarget.TransformToDevice.M11);
                        dpiY = Math.Max(0.5, ps.CompositionTarget.TransformToDevice.M22);
                    }
                } catch {}

                double effW = _mon.Width / dpiX;
                double effH = _mon.Height / dpiY;

                // 각 모니터의 논리 해상도(1080p 기준)에 비례해 자연스럽게 스케일 계산 (0.78x ~ 1.25x)
                double baseScale = 1.0 + ((effH - 1080.0) / 1080.0) * 0.45;
                if (baseScale < 0.78) baseScale = 0.78;
                if (baseScale > 1.25) baseScale = 1.25;

                // 가로 폭이 좁은 모니터(세로 모니터/저해상도)에서는 화면 폭 94% 이내로 자동 축소해 잘림 방지
                double prevScale = (_rootScale.ScaleX > 0.1) ? _rootScale.ScaleX : 1.0;
                double unscaledW = (_win.ActualWidth > 50) ? (_win.ActualWidth / prevScale) : 0;
                double finalScale = baseScale;
                if (unscaledW > 50 && (unscaledW * finalScale) > (effW * 0.94)) {
                    finalScale = Math.Max(0.55, (effW * 0.94) / unscaledW);
                }

                finalScale = Math.Round(finalScale, 3);
                if (Math.Abs(_currentScale - finalScale) > 0.015) {
                    _currentScale = finalScale;
                    _rootScale.ScaleX = finalScale;
                    _rootScale.ScaleY = finalScale;
                    _win.UpdateLayout();
                }
            } catch {}
        }

        private void RemoveAppBarReservation() {
            _reservedBottomPx = 0;
            if (_appBarHwnd != 0) {
                try { SystemToolsHelper.UnregisterAppBar(_appBarHwnd); } catch {}
                _appBarHwnd = 0;
            }
            if (_appBarHostWin != null) {
                try { _appBarHostWin.Close(); } catch {}
                _appBarHostWin = null;
            }
        }

        private void UpdateAppBarReservation() {
            // 항상 표시(AutoHide == false)일 때만 해당 모니터 하단 작업 영역을 예약해 최대화 창이 앱 독을 침범하지 않도록 보호
            if (_cfg.AutoHide) {
                RemoveAppBarReservation();
                return;
            }
            try {
                RemoveAppBarReservation();
                RefreshMonitorInfo();

                // PointToScreen으로 독 캡슐(DockGlassCapsule)의 실제 물리 픽셀 높이를 직접 측정해 창 하단과 0px 완전 밀착
                int reserveH = 0;
                try {
                    if (_capsule != null && _capsule.ActualHeight > 20.0) {
                        Point pTop = _capsule.PointToScreen(new Point(0, 0));
                        Point pBot = _capsule.PointToScreen(new Point(0, _capsule.ActualHeight));
                        reserveH = (int)Math.Floor(pBot.Y - pTop.Y) - 1;
                    }
                } catch {}
                if (reserveH < 44) {
                    double dpiScaleY = 1.0;
                    try {
                        PresentationSource ps = PresentationSource.FromVisual(_win);
                        if (ps != null && ps.CompositionTarget != null) {
                            dpiScaleY = ps.CompositionTarget.TransformToDevice.M22;
                        }
                    } catch {}
                    reserveH = (int)Math.Round(66.0 * _currentScale * dpiScaleY);
                }

                Window host = new Window {
                    Title = "DockAppBarHost",
                    Width = 1, Height = 1,
                    WindowStartupLocation = WindowStartupLocation.Manual,
                    Left = -32000, Top = -32000,
                    WindowStyle = WindowStyle.None,
                    AllowsTransparency = true,
                    Background = Brushes.Transparent,
                    Opacity = 0.0,
                    ShowInTaskbar = false,
                    ShowActivated = false,
                    IsHitTestVisible = false,
                    ResizeMode = ResizeMode.NoResize
                };
                host.Show();
                long ah = new WindowInteropHelper(host).Handle.ToInt64();
                if (ah != 0) {
                    bool flushBottom = _cfg.HideTaskbarCompletely || SystemToolsHelper.GetTaskbarAutoHide();
                    int[] rc = SystemToolsHelper.RegisterBottomAppBar(ah, _mon.Left, _mon.Top, _mon.Right, _mon.Bottom, reserveH, flushBottom);
                    _appBarHostWin = host;
                    _appBarHwnd = ah;
                    if (rc != null && rc.Length == 4) {
                        _reservedBottomPx = rc[3];
                    }
                    // ABM_SETPOS 직후 Windows Explorer가 작업 표시줄을 다시 띄우거나 독 창을 위로 밀어내는 현상 방지
                    if (_cfg.HideTaskbarCompletely && !_trayOverflowActive) {
                        try { SystemToolsHelper.SetTaskbarCompletelyHidden(true); } catch {}
                    }
                    DispatcherTimer snapT = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(160) };
                    int snapCount = 0;
                    snapT.Tick += delegate {
                        snapCount++;
                        Recenter();
                        if (snapCount >= 3) snapT.Stop();
                    };
                    snapT.Start();
                } else {
                    host.Close();
                }
            } catch {}
        }

        private void Recenter() {
            try {
                RefreshMonitorInfo();
                System.Drawing.Rectangle b = GetMonitorBounds();
                System.Drawing.Rectangle area = _cfg.HideTaskbarCompletely ? b : GetMonitorWorkArea();
                long hwnd = new WindowInteropHelper(_win).Handle.ToInt64();
                if (hwnd != 0) {
                    int[] wr = SystemToolsHelper.GetWindowPhysicalRect(hwnd);
                    if (wr != null && wr.Length == 4 && (wr[2] - wr[0]) > 10 && (wr[3] - wr[1]) > 10) {
                        int pw = wr[2] - wr[0];
                        int ph = wr[3] - wr[1];
                        int tx = area.Left + Math.Max(0, (area.Width - pw) / 2);
                        // 작업 표시줄 완전 숨김 또는 자동 숨김일 때는 하단 여백 0px로 모니터 실제 물리 최하단(Bottom)에 밀착
                        bool flushBottom = _cfg.HideTaskbarCompletely || SystemToolsHelper.GetTaskbarAutoHide();
                        int anchorBottom = flushBottom
                            ? b.Bottom
                            : ((!_cfg.AutoHide && _reservedBottomPx > 0) ? _reservedBottomPx : area.Bottom);
                        int ty = Math.Max(b.Top, anchorBottom - ph);
                        SystemToolsHelper.MoveWindowPhysical(hwnd, tx, ty);
                        return;
                    }
                }
            } catch {}
        }

        private void ShowDock() {
            _lastActiveUtc = DateTime.UtcNow;
            if (!_isHidden) return;
            _isHidden = false;
            try {
                long dh = new WindowInteropHelper(_win).Handle.ToInt64();
                if (dh != 0) SystemToolsHelper.EnsureWindowTopmost(dh);
            } catch {}
            _hotZone.Visibility = Visibility.Collapsed;
            _rootStack.IsHitTestVisible = true;
            Duration dur = new Duration(TimeSpan.FromMilliseconds(180));
            CubicEase ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            _rootStack.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(1.0, dur));
            _entryTrans.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(0.0, dur) { EasingFunction = ease });
        }

        private void HideDock() {
            if (_isHidden || !_cfg.AutoHide) return;
            _isHidden = true;
            _hoverPill.Opacity = 0.0;
            _rootStack.IsHitTestVisible = false;
            _hotZone.Visibility = Visibility.Visible;
            Duration dur = new Duration(TimeSpan.FromMilliseconds(160));
            CubicEase ease = new CubicEase { EasingMode = EasingMode.EaseIn };
            _rootStack.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0.0, dur));
            _entryTrans.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(88.0, dur) { EasingFunction = ease });
        }

        private void ToggleDockCalendar() {
            if (_dockCalWin != null && _dockCalWin.IsVisible) {
                _dockCalWin.Close();
                _dockCalWin = null;
                return;
            }

            DateTime viewMonth = new DateTime(DateTime.Today.Year, DateTime.Today.Month, 1);
            string xaml = @"
<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
        xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
        Title=""Dock Calendar"" Width=""272"" SizeToContent=""Height""
        WindowStartupLocation=""Manual"" Left=""-32000"" Top=""-32000""
        WindowStyle=""None"" AllowsTransparency=""True"" Background=""Transparent""
        Topmost=""True"" ShowInTaskbar=""False"" ResizeMode=""NoResize""
        FontFamily=""Malgun Gothic"">
    <Border CornerRadius=""14"" Background=""#F20F172A"" BorderBrush=""#6638BDF8"" BorderThickness=""1.3"" Padding=""12,10"">
        <StackPanel>
            <Grid Margin=""0,0,0,8"">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width=""Auto""/>
                    <ColumnDefinition Width=""*""/>
                    <ColumnDefinition Width=""Auto""/>
                    <ColumnDefinition Width=""Auto""/>
                </Grid.ColumnDefinitions>
                <Button x:Name=""BtnCalPrev"" Grid.Column=""0"" Content=""◀"" Width=""24"" Height=""22"" Background=""#33475569"" Foreground=""White"" BorderThickness=""0"" Cursor=""Hand""/>
                <TextBlock x:Name=""TxtCalMonth"" Grid.Column=""1"" Text="""" Foreground=""#F8FAFC"" FontSize=""13"" FontWeight=""Bold"" HorizontalAlignment=""Center"" VerticalAlignment=""Center""/>
                <Button x:Name=""BtnCalToday"" Grid.Column=""2"" Content=""오늘"" Padding=""6,0"" Height=""22"" Margin=""0,0,4,0"" Background=""#3338BDF8"" Foreground=""#E0F2FE"" BorderThickness=""0"" FontSize=""10.5"" Cursor=""Hand""/>
                <Button x:Name=""BtnCalNext"" Grid.Column=""3"" Content=""▶"" Width=""24"" Height=""22"" Background=""#33475569"" Foreground=""White"" BorderThickness=""0"" Cursor=""Hand""/>
            </Grid>
            <UniformGrid x:Name=""UgCalDays"" Columns=""7""/>
            <Border BorderBrush=""#33475569"" BorderThickness=""0,1,0,0"" Margin=""0,8,0,0"" Padding=""0,6,0,0"">
                <TextBlock x:Name=""TxtCalFooter"" Text="""" Foreground=""#94A3B8"" FontSize=""10.5"" HorizontalAlignment=""Center""/>
            </Border>
        </StackPanel>
    </Border>
</Window>";

            Window cw = (Window)XamlReader.Parse(xaml);
            _dockCalWin = cw;
            _dialogOpen = true;

            TextBlock txtMonth = (TextBlock)cw.FindName("TxtCalMonth");
            TextBlock txtFooter = (TextBlock)cw.FindName("TxtCalFooter");
            System.Windows.Controls.Primitives.UniformGrid ug = (System.Windows.Controls.Primitives.UniformGrid)cw.FindName("UgCalDays");
            Button btnPrev = (Button)cw.FindName("BtnCalPrev");
            Button btnNext = (Button)cw.FindName("BtnCalNext");
            Button btnToday = (Button)cw.FindName("BtnCalToday");

            Action renderCal = delegate {
                txtMonth.Text = string.Format("{0:yyyy}년 {0:M}월", viewMonth);
                ug.Children.Clear();
                string[] hdrs = new string[] { "일", "월", "화", "수", "목", "금", "토" };
                for (int i = 0; i < 7; i++) {
                    TextBlock h = new TextBlock {
                        Text = hdrs[i], FontSize = 10.5, FontWeight = FontWeights.Bold,
                        HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 5),
                        Foreground = WidgetCommon.GetBrush(i == 0 ? "#F87171" : (i == 6 ? "#60A5FA" : "#94A3B8"))
                    };
                    ug.Children.Add(h);
                }
                int startDow = (int)viewMonth.DayOfWeek;
                int daysInMonth = DateTime.DaysInMonth(viewMonth.Year, viewMonth.Month);
                for (int i = 0; i < startDow; i++) ug.Children.Add(new Border());
                DateTime today = DateTime.Today;
                for (int d = 1; d <= daysInMonth; d++) {
                    DateTime dt = new DateTime(viewMonth.Year, viewMonth.Month, d);
                    bool isToday = (dt == today);
                    Border cell = new Border {
                        CornerRadius = new CornerRadius(6), Margin = new Thickness(1), Padding = new Thickness(0, 4, 0, 4),
                        Background = WidgetCommon.GetBrush(isToday ? "#0284C7" : "#00000000"),
                        Child = new TextBlock {
                            Text = d.ToString(), FontSize = 11.5, FontWeight = isToday ? FontWeights.Bold : FontWeights.Normal,
                            HorizontalAlignment = HorizontalAlignment.Center,
                            Foreground = WidgetCommon.GetBrush(isToday ? "#FFFFFF" : (dt.DayOfWeek == DayOfWeek.Sunday ? "#FCA5A5" : (dt.DayOfWeek == DayOfWeek.Saturday ? "#93C5FD" : "#E2E8F0")))
                        }
                    };
                    ug.Children.Add(cell);
                }
                if (txtFooter != null) {
                    System.Globalization.Calendar cal = System.Globalization.CultureInfo.InvariantCulture.Calendar;
                    int weekNum = cal.GetWeekOfYear(today, System.Globalization.CalendarWeekRule.FirstDay, DayOfWeek.Sunday);
                    txtFooter.Text = string.Format("오늘: {0:yyyy-MM-dd}  ·  {1}주차 ({2}일째)", today, weekNum, today.DayOfYear);
                }
            };

            btnPrev.Click += delegate { viewMonth = viewMonth.AddMonths(-1); renderCal(); };
            btnNext.Click += delegate { viewMonth = viewMonth.AddMonths(1); renderCal(); };
            btnToday.Click += delegate { viewMonth = new DateTime(DateTime.Today.Year, DateTime.Today.Month, 1); renderCal(); };

            cw.ContentRendered += delegate {
                try {
                    long cHwnd = new WindowInteropHelper(cw).Handle.ToInt64();
                    int[] cr = SystemToolsHelper.GetWindowPhysicalRect(cHwnd);
                    RefreshMonitorInfo();
                    System.Drawing.Rectangle area = _cfg.HideTaskbarCompletely ? GetMonitorBounds() : GetMonitorWorkArea();
                    if (cr != null && cr.Length == 4 && _btnClock != null) {
                        int cwW = cr[2] - cr[0];
                        int cwH = cr[3] - cr[1];
                        Point ptScr = _btnClock.PointToScreen(new Point(_btnClock.ActualWidth / 2.0, 0));
                        int pxL = (int)Math.Round(ptScr.X - cwW / 2.0);
                        pxL = Math.Max(area.Left + 8, Math.Min(area.Right - cwW - 8, pxL));
                        int pxT = Math.Max(area.Top + 8, (int)Math.Round(ptScr.Y) - cwH - 12);
                        SystemToolsHelper.MoveWindowPhysical(cHwnd, pxL, pxT);
                    }
                } catch {}
            };
            cw.Deactivated += delegate { try { cw.Close(); } catch {} };
            cw.Closed += delegate {
                if (_dockCalWin == cw) _dockCalWin = null;
                _dialogOpen = false;
                _lastActiveUtc = DateTime.UtcNow;
            };

            renderCal();
            cw.Show();
            cw.Activate();
        }

        private static string GetActiveNetworkMode() {
            // 반환: "wifi" | "wired" | "none"
            try {
                if (!System.Net.NetworkInformation.NetworkInterface.GetIsNetworkAvailable()) return "none";
                bool hasWifi = false;
                bool hasWired = false;
                foreach (System.Net.NetworkInformation.NetworkInterface ni in System.Net.NetworkInformation.NetworkInterface.GetAllNetworkInterfaces()) {
                    if (ni.OperationalStatus != System.Net.NetworkInformation.OperationalStatus.Up) continue;
                    if (ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.Loopback ||
                        ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.Tunnel) continue;
                    string desc = (ni.Description ?? "").ToLowerInvariant();
                    if (desc.Contains("virtual") || desc.Contains("vmware") || desc.Contains("hyper-v") ||
                        desc.Contains("vbox") || desc.Contains("wsl") || desc.Contains("bluetooth") || desc.Contains("tap-")) continue;

                    System.Net.NetworkInformation.IPInterfaceProperties ipProps = ni.GetIPProperties();
                    if (ipProps == null || ipProps.GatewayAddresses == null || ipProps.GatewayAddresses.Count == 0) continue;

                    if (ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.Wireless80211) {
                        hasWifi = true;
                    } else if (ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.Ethernet ||
                               ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.GigabitEthernet ||
                               ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.FastEthernetT) {
                        hasWired = true;
                    }
                }
                if (hasWired) return "wired";
                if (hasWifi) return "wifi";
                return "wired";
            } catch {
                return "none";
            }
        }

        private void UpdateTrayBarStatus() {
            if (!_cfg.ShowTaskbarTrayBar) return;
            try {
                DateTime now = DateTime.Now;
                string[] days = new string[] { "일", "월", "화", "수", "목", "금", "토" };
                if (_txtDockTime != null) _txtDockTime.Text = now.ToString("HH:mm:ss");
                if (_txtDockDate != null) _txtDockDate.Text = string.Format("{0}월 {1}일 ({2})", now.Month, now.Day, days[(int)now.DayOfWeek]);
            } catch {}
            try {
                if (_btnIme != null) {
                    bool isKo = SystemToolsHelper.IsKoreanImeActive();
                    _btnIme.Content = isKo ? "한" : "EN";
                    _btnIme.Foreground = WidgetCommon.GetBrush(isKo ? "#38BDF8" : "#CBD5E1");
                }
            } catch {}
            try {
                if (_icoNetPath != null && _btnNetBat != null) {
                    string mode = GetActiveNetworkMode();
                    if (mode == "wifi") {
                        // 무선 Wi-Fi 신호 파형 아이콘
                        _icoNetPath.Data = Geometry.Parse("M12,18C11.17,18 10.5,18.67 10.5,19.5C10.5,20.33 11.17,21 12,21C12.83,21 13.5,20.33 13.5,19.5C13.5,18.67 12.83,18 12,18M12,14C9.79,14 7.79,14.9 6.34,16.34L7.76,17.76C8.84,16.67 10.34,16 12,16C13.66,16 15.16,16.67 16.24,17.76L17.66,16.34C16.21,14.9 14.21,14 12,14M12,10C8.69,10 5.69,11.34 3.51,13.51L4.93,14.93C6.74,13.12 9.24,12 12,12C14.76,12 17.26,13.12 19.07,14.93L20.49,13.51C18.31,11.34 15.31,10 12,10M12,6C7.58,6 3.58,7.79 0.69,10.69L2.1,12.1C4.64,9.56 8.14,8 12,8C15.86,8 19.36,9.56 21.9,12.1L23.31,10.69C20.42,7.79 16.42,6 12,6Z");
                        _icoNetPath.Fill = WidgetCommon.GetBrush("#38BDF8");
                        _btnNetBat.ToolTip = "무선 인터넷 연결됨 (Wi-Fi) · 클릭하여 빠른 설정(Win+A)";
                    } else if (mode == "wired") {
                        // 유선 이더넷 모니터 + LAN 포트 아이콘
                        _icoNetPath.Data = Geometry.Parse("M20,3H4C2.89,3 2,3.89 2,5V15C2,16.1 2.89,17 4,17H11V19H7V21H17V19H13V17H20C21.1,17 22,16.1 22,15V5C22,3.89 21.1,3 20,3M20,15H4V5H20V15Z");
                        _icoNetPath.Fill = WidgetCommon.GetBrush("#34D399");
                        _btnNetBat.ToolTip = "유선 인터넷 연결됨 (이더넷 LAN) · 클릭하여 빠른 설정(Win+A)";
                    } else {
                        // 인터넷 연결 끊김 아이콘
                        _icoNetPath.Data = Geometry.Parse("M12,2C6.48,2 2,6.48 2,12C2,17.52 6.48,22 12,22C17.52,22 22,17.52 22,12C22,6.48 17.52,2 12,2M13,17H11V15H13V17M13,13H11V7H13V13Z");
                        _icoNetPath.Fill = WidgetCommon.GetBrush("#F87171");
                        _btnNetBat.ToolTip = "인터넷 연결 끊김 · 클릭하여 네트워크 설정(Win+A)";
                    }

                    if (_txtBatPct != null) {
                        System.Windows.Forms.PowerStatus ps = System.Windows.Forms.SystemInformation.PowerStatus;
                        if (ps.BatteryChargeStatus != System.Windows.Forms.BatteryChargeStatus.NoSystemBattery && ps.BatteryLifePercent <= 1.0f) {
                            int bp = (int)Math.Round(ps.BatteryLifePercent * 100);
                            string batIco = (ps.PowerLineStatus == System.Windows.Forms.PowerLineStatus.Online) ? "⚡" : "🔋";
                            _txtBatPct.Text = string.Format("{0}{1}%", batIco, bp);
                            _txtBatPct.Visibility = Visibility.Visible;
                        } else {
                            _txtBatPct.Visibility = Visibility.Collapsed;
                        }
                    }
                }
            } catch {}

            try {
                if (_txtDockCpu != null && _txtDockRam != null) {
                    int cPct, rPct; double uGb, tGb;
                    WidgetCommon.GetQuickCpuRam(out cPct, out rPct, out uGb, out tGb);
                    _txtDockCpu.Text = string.Format("CPU {0,2}%", cPct);
                    _txtDockCpu.Foreground = WidgetCommon.GetBrush(cPct >= 90 ? "#F87171" : (cPct >= 75 ? "#FBBF24" : "#38BDF8"));
                    _txtDockRam.Text = string.Format("RAM {0,2}%", rPct);
                    _txtDockRam.Foreground = WidgetCommon.GetBrush(rPct >= 92 ? "#F87171" : (rPct >= 80 ? "#FBBF24" : "#34D399"));
                    if (_btnSysHud != null) {
                        _btnSysHud.ToolTip = string.Format("CPU {0}%  |  RAM {1}% ({2:0.1}/{3:0.1}GB)\n클릭: LIVE HUD 제어 센터 열기 / 우클릭: RAM 정리 · 플로팅 HUD",
                            cPct, rPct, uGb, tGb);
                    }
                }
            } catch {}
        }

        private void ToggleDockHudFlyout() {
            if (_dockHudFlyout != null && _dockHudFlyout.IsVisible) {
                _dockHudFlyout.Close();
                _dockHudFlyout = null;
                return;
            }

            string xaml = @"
<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
        xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
        Title=""Dock LIVE HUD"" Width=""292"" SizeToContent=""Height""
        WindowStartupLocation=""Manual"" Left=""-32000"" Top=""-32000""
        WindowStyle=""None"" AllowsTransparency=""True"" Background=""Transparent""
        Topmost=""True"" ShowInTaskbar=""False"" ResizeMode=""NoResize""
        FontFamily=""Malgun Gothic"">
    <Border CornerRadius=""15"" Background=""#F20F172A"" BorderBrush=""#6638BDF8"" BorderThickness=""1.3"" Padding=""13,10,13,11"">
        <StackPanel>
            <Grid Margin=""0,0,0,8"">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width=""*""/>
                    <ColumnDefinition Width=""Auto""/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column=""0"" Orientation=""Horizontal"" VerticalAlignment=""Center"">
                    <Ellipse Width=""7"" Height=""7"" Fill=""#34D399"" Margin=""0,0,6,0""/>
                    <TextBlock Text=""LIVE HUD 제어 센터"" Foreground=""#F8FAFC"" FontSize=""11.5"" FontWeight=""Bold""/>
                </StackPanel>
                <StackPanel Grid.Column=""1"" Orientation=""Horizontal"">
                    <Button x:Name=""BtnFlyDetach"" Content=""📌 플로팅"" Height=""20"" Padding=""7,0"" Margin=""0,0,4,0""
                            Background=""#330284C7"" Foreground=""#E0F2FE"" BorderBrush=""#5538BDF8"" BorderThickness=""1""
                            FontSize=""9.5"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""바탕화면 독립 플로팅 HUD로 떼어내기""/>
                    <Button x:Name=""BtnFlyClose"" Content=""✕"" Width=""20"" Height=""20""
                            Background=""#33EF4444"" Foreground=""#FCA5A5"" BorderBrush=""#44EF4444"" BorderThickness=""1""
                            FontSize=""10"" FontWeight=""Bold"" Cursor=""Hand""/>
                </StackPanel>
            </Grid>

            <Grid Margin=""0,0,0,2"">
                <TextBlock Text=""CPU"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""Bold""/>
                <TextBlock x:Name=""TxtFlyCpu"" Text=""0%"" Foreground=""#38BDF8"" FontSize=""10.5"" FontWeight=""Bold"" HorizontalAlignment=""Right""/>
            </Grid>
            <ProgressBar x:Name=""PbFlyCpu"" Height=""5"" Minimum=""0"" Maximum=""100"" Value=""0"" Background=""#334155"" Foreground=""#38BDF8"" BorderThickness=""0"" Margin=""0,0,0,6""/>

            <Grid Margin=""0,0,0,2"">
                <TextBlock Text=""GPU"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""Bold""/>
                <TextBlock x:Name=""TxtFlyGpu"" Text=""감지 중"" Foreground=""#A78BFA"" FontSize=""10.5"" FontWeight=""Bold"" HorizontalAlignment=""Right""/>
            </Grid>
            <ProgressBar x:Name=""PbFlyGpu"" Height=""5"" Minimum=""0"" Maximum=""100"" Value=""0"" Background=""#334155"" Foreground=""#A78BFA"" BorderThickness=""0"" Margin=""0,0,0,6""/>

            <Grid Margin=""0,0,0,2"">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width=""Auto""/>
                    <ColumnDefinition Width=""*""/>
                    <ColumnDefinition Width=""Auto""/>
                </Grid.ColumnDefinitions>
                <TextBlock Grid.Column=""0"" Text=""RAM"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""Bold"" VerticalAlignment=""Center""/>
                <TextBlock x:Name=""TxtFlyRam"" Grid.Column=""1"" Text=""0%"" Foreground=""#34D399"" FontSize=""10.5"" FontWeight=""Bold"" HorizontalAlignment=""Right"" VerticalAlignment=""Center"" Margin=""0,0,5,0""/>
                <Button x:Name=""BtnFlyTrim"" Grid.Column=""2"" Content=""정리"" Width=""32"" Height=""17""
                        Background=""#3310B981"" Foreground=""#6EE7B7"" BorderBrush=""#5510B981"" BorderThickness=""1""
                        FontSize=""9"" FontWeight=""Bold"" Cursor=""Hand""/>
            </Grid>
            <ProgressBar x:Name=""PbFlyRam"" Height=""5"" Minimum=""0"" Maximum=""100"" Value=""0"" Background=""#334155"" Foreground=""#34D399"" BorderThickness=""0"" Margin=""0,0,0,6""/>

            <Grid Margin=""0,0,0,2"">
                <TextBlock Text=""C: 드라이브"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""Bold""/>
                <TextBlock x:Name=""TxtFlyDisk"" Text=""-"" Foreground=""#FBBF24"" FontSize=""10.5"" FontWeight=""Bold"" HorizontalAlignment=""Right""/>
            </Grid>
            <ProgressBar x:Name=""PbFlyDisk"" Height=""5"" Minimum=""0"" Maximum=""100"" Value=""0"" Background=""#334155"" Foreground=""#FBBF24"" BorderThickness=""0"" Margin=""0,0,0,7""/>

            <Border Background=""#380F172A"" BorderBrush=""#33475569"" BorderThickness=""1"" CornerRadius=""8"" Padding=""8,5"" Margin=""0,0,0,7"">
                <StackPanel>
                    <Grid Margin=""0,0,0,3"">
                        <TextBlock Text=""네트워크"" Foreground=""#94A3B8"" FontSize=""10"" FontWeight=""Bold""/>
                        <TextBlock x:Name=""TxtFlyNet"" Text=""↓ 0 KB/s  ↑ 0 KB/s"" Foreground=""#38BDF8"" FontSize=""10"" FontWeight=""Bold"" HorizontalAlignment=""Right""/>
                    </Grid>
                    <Canvas Height=""24"" Width=""246"" ClipToBounds=""True"">
                        <Polyline x:Name=""PlFlyNet"" Stroke=""#38BDF8"" StrokeThickness=""1.6"" Points=""0,22 246,22""/>
                    </Canvas>
                </StackPanel>
            </Border>

            <Border Background=""#441E293B"" CornerRadius=""7"" Padding=""8,4"">
                <TextBlock x:Name=""TxtFlyMeta"" Text=""프로세스: -  |  가동: -"" Foreground=""#CBD5E1"" FontSize=""10"" HorizontalAlignment=""Center""/>
            </Border>
        </StackPanel>
    </Border>
</Window>";

            Window fw = (Window)XamlReader.Parse(xaml);
            _dockHudFlyout = fw;
            _dialogOpen = true;

            Button btnDetach = (Button)fw.FindName("BtnFlyDetach");
            Button btnClose  = (Button)fw.FindName("BtnFlyClose");
            Button btnTrim   = (Button)fw.FindName("BtnFlyTrim");
            TextBlock txtCpu = (TextBlock)fw.FindName("TxtFlyCpu");
            ProgressBar pbCpu = (ProgressBar)fw.FindName("PbFlyCpu");
            TextBlock txtGpu = (TextBlock)fw.FindName("TxtFlyGpu");
            ProgressBar pbGpu = (ProgressBar)fw.FindName("PbFlyGpu");
            TextBlock txtRam = (TextBlock)fw.FindName("TxtFlyRam");
            ProgressBar pbRam = (ProgressBar)fw.FindName("PbFlyRam");
            TextBlock txtDisk = (TextBlock)fw.FindName("TxtFlyDisk");
            ProgressBar pbDisk = (ProgressBar)fw.FindName("PbFlyDisk");
            TextBlock txtNet = (TextBlock)fw.FindName("TxtFlyNet");
            Polyline plNet   = (Polyline)fw.FindName("PlFlyNet");
            TextBlock txtMeta = (TextBlock)fw.FindName("TxtFlyMeta");

            long prevRx = -1, prevTx = -1;
            DateTime prevNetUtc = DateTime.MinValue;
            Queue<double> netHist = new Queue<double>();
            bool gpuBusy = false;
            int gpuPct = -1, gpuTemp = -1;
            string gpuLabel = "감지 중";
            bool flyClosed = false;

            Action updateFly = delegate {
                if (flyClosed) return;
                int cPct, rPct; double uGb, tGb;
                WidgetCommon.GetQuickCpuRam(out cPct, out rPct, out uGb, out tGb);
                txtCpu.Text = cPct + "%";
                pbCpu.Value = cPct;
                txtRam.Text = string.Format("{0}% ({1:0.0}/{2:0.0}GB)", rPct, uGb, tGb);
                pbRam.Value = rPct;

                if (!gpuBusy) {
                    gpuBusy = true;
                    System.Threading.ThreadPool.QueueUserWorkItem(delegate {
                        try {
                            ProcessStartInfo psi = new ProcessStartInfo("nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits");
                            psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.CreateNoWindow = true;
                            using (Process p = Process.Start(psi)) {
                                if (p != null) {
                                    string line = p.StandardOutput.ReadLine();
                                    p.WaitForExit(1200);
                                    if (!string.IsNullOrWhiteSpace(line)) {
                                        string[] parts = line.Split(',');
                                        int u, t;
                                        if (parts.Length >= 2 && int.TryParse(parts[0].Trim(), out u) && int.TryParse(parts[1].Trim(), out t)) {
                                            gpuPct = u; gpuTemp = t;
                                            return;
                                        }
                                    }
                                }
                            }
                        } catch { gpuLabel = "내장/미지원"; }
                        finally { gpuBusy = false; }
                    });
                }
                if (gpuPct >= 0) {
                    txtGpu.Text = (gpuTemp > 0) ? string.Format("{0}% · {1}°C", gpuPct, gpuTemp) : (gpuPct + "%");
                    pbGpu.Value = gpuPct;
                } else {
                    txtGpu.Text = gpuLabel;
                    pbGpu.Value = 0;
                }

                try {
                    DriveInfo di = new DriveInfo("C");
                    if (di.IsReady && di.TotalSize > 0) {
                        double usedPct = ((double)(di.TotalSize - di.AvailableFreeSpace) / di.TotalSize) * 100.0;
                        double freeGb  = di.AvailableFreeSpace / (1024.0 * 1024.0 * 1024.0);
                        txtDisk.Text = string.Format("{0:0}% (여유 {1:0.0}GB)", usedPct, freeGb);
                        pbDisk.Value = usedPct;
                    }
                } catch {}

                try {
                    long rx = 0, tx = 0;
                    foreach (System.Net.NetworkInformation.NetworkInterface ni in System.Net.NetworkInformation.NetworkInterface.GetAllNetworkInterfaces()) {
                        if (ni.OperationalStatus != System.Net.NetworkInformation.OperationalStatus.Up) continue;
                        if (ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.Loopback) continue;
                        System.Net.NetworkInformation.IPv4InterfaceStatistics st = ni.GetIPv4Statistics();
                        rx += st.BytesReceived; tx += st.BytesSent;
                    }
                    DateTime now = DateTime.UtcNow;
                    if (prevRx >= 0 && prevNetUtc != DateTime.MinValue) {
                        double sec = Math.Max(0.2, (now - prevNetUtc).TotalSeconds);
                        double rxKb = Math.Max(0, (rx - prevRx) / 1024.0 / sec);
                        double txKb = Math.Max(0, (tx - prevTx) / 1024.0 / sec);
                        string rStr = (rxKb >= 1024.0) ? string.Format("{0:0.0} MB/s", rxKb / 1024.0) : string.Format("{0:0} KB/s", rxKb);
                        string tStr = (txKb >= 1024.0) ? string.Format("{0:0.0} MB/s", txKb / 1024.0) : string.Format("{0:0} KB/s", txKb);
                        txtNet.Text = string.Format("↓ {0}  ↑ {1}", rStr, tStr);

                        netHist.Enqueue(rxKb + txKb);
                        while (netHist.Count > 24) netHist.Dequeue();
                        double maxV = 50.0;
                        foreach (double v in netHist) if (v > maxV) maxV = v;
                        PointCollection pts = new PointCollection();
                        int k = 0;
                        double step = 246.0 / Math.Max(1, netHist.Count - 1);
                        foreach (double v in netHist) {
                            double x = (netHist.Count == 1) ? 246.0 : (k * step);
                            double y = 22.0 - Math.Min(20.0, (v / maxV) * 20.0);
                            pts.Add(new Point(x, y));
                            k++;
                        }
                        plNet.Points = pts;
                    }
                    prevRx = rx; prevTx = tx; prevNetUtc = now;
                } catch {}

                try {
                    int pCnt = Process.GetProcesses().Length;
                    TimeSpan up = TimeSpan.FromSeconds((double)Stopwatch.GetTimestamp() / Stopwatch.Frequency);
                    string upStr = (up.Days >= 1) ? string.Format("{0}일 {1}시간", up.Days, up.Hours) : string.Format("{0}시간 {1}분", up.Hours, up.Minutes);
                    txtMeta.Text = string.Format("프로세스: {0}개  |  가동: {1}", pCnt, upStr);
                } catch {}
            };

            DispatcherTimer flyTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(1200) };
            flyTimer.Tick += delegate { updateFly(); };

            btnDetach.Click += delegate {
                fw.Close();
                if (!NativeHudWindow.IsCurrentVisible) NativeWidgetHost.ToggleHud();
            };
            btnClose.Click += delegate { fw.Close(); };
            btnTrim.Click += delegate {
                btnTrim.IsEnabled = false; btnTrim.Content = "...";
                System.Threading.ThreadPool.QueueUserWorkItem(delegate {
                    try { SystemToolsHelper.TrimAllWorkingSets(); } catch {}
                    if (!flyClosed) {
                        fw.Dispatcher.BeginInvoke(new Action(delegate {
                            btnTrim.Content = "완료"; btnTrim.IsEnabled = true;
                            updateFly();
                        }));
                    }
                });
            };

            fw.ContentRendered += delegate {
                try {
                    long fHwnd = new WindowInteropHelper(fw).Handle.ToInt64();
                    int[] fr = SystemToolsHelper.GetWindowPhysicalRect(fHwnd);
                    RefreshMonitorInfo();
                    System.Drawing.Rectangle area = _cfg.HideTaskbarCompletely ? GetMonitorBounds() : GetMonitorWorkArea();
                    if (fr != null && fr.Length == 4 && _btnSysHud != null) {
                        int fwW = fr[2] - fr[0];
                        int fwH = fr[3] - fr[1];
                        Point ptScr = _btnSysHud.PointToScreen(new Point(_btnSysHud.ActualWidth / 2.0, 0));
                        int pxL = (int)Math.Round(ptScr.X - fwW / 2.0);
                        pxL = Math.Max(area.Left + 8, Math.Min(area.Right - fwW - 8, pxL));
                        int pxT = Math.Max(area.Top + 8, (int)Math.Round(ptScr.Y) - fwH - 12);
                        SystemToolsHelper.MoveWindowPhysical(fHwnd, pxL, pxT);
                    }
                } catch {}
            };
            fw.Deactivated += delegate { try { fw.Close(); } catch {} };
            fw.Closed += delegate {
                flyClosed = true;
                try { flyTimer.Stop(); } catch {}
                if (_dockHudFlyout == fw) _dockHudFlyout = null;
                _dialogOpen = false;
                _lastActiveUtc = DateTime.UtcNow;
            };

            updateFly();
            flyTimer.Start();
            fw.Show();
            fw.Activate();
        }

        private void RefreshDockWeather(bool force) {
            _lastWeatherCheckUtc = DateTime.UtcNow;
            WidgetCommon.FetchWeatherSharedAsync(force, delegate(WeatherSnapshot snap) {
                ApplyWeatherSnapshot(snap);
            });
        }

        internal void ApplyWeatherSnapshot(WeatherSnapshot snap) {
            if (_win == null || !_win.IsVisible) return;
            try {
                _win.Dispatcher.BeginInvoke(new Action(delegate {
                    if (_txtWeatherTop == null || _txtWeatherBot == null) return;
                    if (snap != null && snap.Valid) {
                        _txtWeatherTop.Text = string.Format("{0} {1:0.0}°", snap.Icon, snap.Temp);
                        _txtWeatherBot.Text = string.Format("{0} · {1}", snap.City, snap.Desc);
                        if (_btnWeather != null) {
                            _btnWeather.ToolTip = string.Format("{0} {1:0.0}°C ({2}) · 습도 {3}% · 바람 {4:0.0} km/h\n클릭: 전국 날씨 지역 설정 / 우클릭: 지금 새로고침",
                                snap.City, snap.Temp, snap.Desc, snap.Humidity, snap.Wind);
                        }
                    } else {
                        _txtWeatherTop.Text = "⛅ --°";
                        _txtWeatherBot.Text = "날씨 확인";
                    }
                }));
            } catch {}
        }

        private void OnIdleTick(object sender, EventArgs e) {
            _tickCount = (_tickCount + 1) % 10;
            if (_isPrimary && (_tickCount % 5 == 0) && _cfg.HideTaskbarCompletely && !_trayOverflowActive) {
                try {
                    if (SystemToolsHelper.IsTaskbarVisible()) {
                        SystemToolsHelper.SetTaskbarCompletelyHidden(true);
                    }
                } catch {}
            }
            if ((_tickCount % 2 == 0) && !_isHidden) {
                UpdateTrayBarStatus();
                if (_cfg.ShowTaskbarTrayBar && (DateTime.UtcNow - _lastWeatherCheckUtc).TotalMinutes >= 15.0) {
                    RefreshDockWeather(false);
                }
            }
            if (_tickCount == 0 && !_isHidden) {
                RefreshRunningDotsAndUnpinned();
                // Windows Explorer가 AppBar 영역 밖으로 독을 밀어올린 경우 재밀착 + 항상 최상위(HWND_TOPMOST) 유지
                try {
                    long dh = new WindowInteropHelper(_win).Handle.ToInt64();
                    if (dh != 0) {
                        bool anyPopup = _menuOpen || _dialogOpen || _trayOverflowActive ||
                                        (_switcherWin != null && _switcherWin.IsVisible) ||
                                        (_dockCalWin != null && _dockCalWin.IsVisible) ||
                                        (_dockHudFlyout != null && _dockHudFlyout.IsVisible);
                        if (!anyPopup) {
                            SystemToolsHelper.EnsureWindowTopmost(dh);
                        }
                        int[] dwr = SystemToolsHelper.GetWindowPhysicalRect(dh);
                        if (dwr != null && dwr.Length == 4) {
                            bool fb = _cfg.HideTaskbarCompletely || SystemToolsHelper.GetTaskbarAutoHide();
                            int expectedB = fb ? _mon.Bottom : ((!_cfg.AutoHide && _reservedBottomPx > 0) ? _reservedBottomPx : _mon.WorkBottom);
                            if (Math.Abs(dwr[3] - expectedB) > 4) {
                                Recenter();
                            }
                        }
                    }
                } catch {}
            }

            if (!_cfg.AutoHide) return;

            System.Drawing.Point cur = System.Windows.Forms.Cursor.Position;
            System.Drawing.Rectangle bnd = GetMonitorBounds();
            System.Drawing.Rectangle wk  = GetMonitorWorkArea();
            System.Drawing.Rectangle area = _cfg.HideTaskbarCompletely ? bnd : wk;
            long hwnd = new WindowInteropHelper(_win).Handle.ToInt64();
            int[] wr = (hwnd != 0) ? SystemToolsHelper.GetWindowPhysicalRect(hwnd) : null;
            int dLeft = (wr != null && wr.Length == 4) ? wr[0] : area.Left;
            int dTop  = (wr != null && wr.Length == 4) ? wr[1] : area.Bottom - 90;
            int dRight = (wr != null && wr.Length == 4) ? wr[2] : area.Right;
            int dW = Math.Max(300, dRight - dLeft);

            if (!_isHidden) {
                bool inDock = (cur.X >= dLeft - 16 && cur.X <= dRight + 16 &&
                               cur.Y >= dTop - 18 && cur.Y <= bnd.Bottom + 48);
                bool swOpen = (_switcherWin != null && _switcherWin.IsVisible);
                if (inDock || _menuOpen || swOpen || _dialogOpen || _isDragging) {
                    _lastActiveUtc = DateTime.UtcNow;
                } else if ((DateTime.UtcNow - _lastActiveUtc).TotalSeconds >= _cfg.AutoHideDelaySec) {
                    HideDock();
                }
            } else {
                int zoneW = Math.Max(620, dW + 140);
                double center = area.Left + (area.Width / 2.0);
                int minX = Math.Max(bnd.Left, (int)Math.Floor(center - zoneW / 2.0));
                int maxX = Math.Min(bnd.Right, (int)Math.Ceiling(center + zoneW / 2.0));
                // 작업 표시줄이 보일 때는 딱 작업 표시줄 높이(WorkingArea.Bottom) 이하, 숨김/자동숨김일 때는 화면 최하단 6px에서만 반응
                int triggerTopY = (!_cfg.HideTaskbarCompletely && (bnd.Bottom - wk.Bottom) > 8)
                    ? wk.Bottom
                    : (bnd.Bottom - 6);
                if (cur.X >= minX && cur.X <= maxX && cur.Y >= triggerTopY && cur.Y <= bnd.Bottom + 4) {
                    ShowDock();
                }
            }
        }
    }
}
