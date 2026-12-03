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

            System.Windows.Forms.Screen[] all = System.Windows.Forms.Screen.AllScreens;
            List<System.Windows.Forms.Screen> ordered = new List<System.Windows.Forms.Screen>();
            if (all != null && all.Length > 0) {
                foreach (System.Windows.Forms.Screen s in all) if (s.Primary) ordered.Add(s);
                foreach (System.Windows.Forms.Screen s in all) if (!s.Primary) ordered.Add(s);
            }
            if (ordered.Count == 0) ordered.Add(System.Windows.Forms.Screen.PrimaryScreen);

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
        public Ellipse Dot;
        public ProgressBar ProgressBar;
        public TextBlock ProgressBadge;
        public string StatusNote;
        public FrameworkElement Anchor;
    }

    internal sealed class NativeDockWindow {
        private const int HOTKEY_SPOTLIGHT = 9001;

        private System.Windows.Forms.Screen _screen;
        private readonly string _deviceName;
        private readonly bool _isPrimary;

        private Window _win;
        private StackPanel _rootStack;
        private TranslateTransform _entryTrans;
        private Border _hoverPill;
        private TextBlock _hoverName;
        private Border _capsule;
        private StackPanel _itemsPanel;
        private Border _sepRunning;
        private StackPanel _runningPanel;
        private Border _hotZone;

        private List<DockItemData> _items = new List<DockItemData>();
        private readonly List<DockSlotRef> _slotRefs = new List<DockSlotRef>();
        private DockSettingsData _cfg = new DockSettingsData();

        private bool _isHidden;
        private bool _menuOpen;
        private bool _dialogOpen;
        private bool _isDragging;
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
        public System.Windows.Forms.Screen TargetScreen { get { return _screen; } }
        public bool HideTaskbarCompletely { get { return _cfg.HideTaskbarCompletely; } }

        public NativeDockWindow(System.Windows.Forms.Screen screen, bool isPrimary) {
            _screen = screen ?? System.Windows.Forms.Screen.PrimaryScreen;
            _deviceName = _screen.DeviceName;
            _isPrimary = isPrimary;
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
        <StackPanel x:Name=""DockRootStack"" Margin=""14,6,14,8"" Opacity=""1"">
            <StackPanel.RenderTransform>
                <TranslateTransform x:Name=""DockEntryTrans"" Y=""0""/>
            </StackPanel.RenderTransform>

            <Border x:Name=""BdrDockHoverPill"" HorizontalAlignment=""Center"" Margin=""0,0,0,8""
                    Background=""#E60F172A"" BorderBrush=""#8838BDF8"" BorderThickness=""1"" CornerRadius=""10"" Padding=""10,3"" Opacity=""0"">
                <TextBlock x:Name=""TxtDockHoverName"" Text="""" Foreground=""#F8FAFC"" FontSize=""11.5"" FontWeight=""Bold""/>
            </Border>

            <Border x:Name=""DockGlassCapsule"" CornerRadius=""20"" Padding=""14,10,14,8"" BorderThickness=""1.3"">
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
                </StackPanel>
            </Border>
        </StackPanel>
        <Border x:Name=""BdrDockHotZone"" Height=""4"" MinWidth=""540"" VerticalAlignment=""Bottom"" HorizontalAlignment=""Center""
                Background=""#01000000"" IsHitTestVisible=""False"" Visibility=""Collapsed""/>
    </Grid>
</Window>";

            _win = (Window)XamlReader.Parse(xaml);
            _rootStack    = (StackPanel)_win.FindName("DockRootStack");
            _entryTrans   = (TranslateTransform)_win.FindName("DockEntryTrans");
            _hoverPill    = (Border)_win.FindName("BdrDockHoverPill");
            _hoverName    = (TextBlock)_win.FindName("TxtDockHoverName");
            _capsule      = (Border)_win.FindName("DockGlassCapsule");
            _itemsPanel   = (StackPanel)_win.FindName("PnlDockItems");
            _sepRunning   = (Border)_win.FindName("SepDockRunning");
            _runningPanel = (StackPanel)_win.FindName("PnlDockRunning");
            _hotZone      = (Border)_win.FindName("BdrDockHotZone");

            _items = WidgetCommon.LoadDockItems();
            _cfg   = WidgetCommon.LoadDockSettings();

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
            AttachHoverZoom((Border)_win.FindName("SlotDockSearch"),   (ScaleTransform)_win.FindName("ScSearch"),   (TranslateTransform)_win.FindName("TrSearch"),   "빠른 검색 (Alt+Space)");
            AttachHoverZoom((Border)_win.FindName("SlotDockVolume"),   (ScaleTransform)_win.FindName("ScVolume"),   (TranslateTransform)_win.FindName("TrVolume"),   "볼륨 (휠 조절 · 클릭 음소거)");
            AttachHoverZoom((Border)_win.FindName("SlotDockTrash"),    (ScaleTransform)_win.FindName("ScTrash"),    (TranslateTransform)_win.FindName("TrTrash"),    "휴지통 (우클릭 비우기)");
            AttachHoverZoom((Border)_win.FindName("SlotDockOpenMain"), (ScaleTransform)_win.FindName("ScOpenMain"), (TranslateTransform)_win.FindName("TrOpenMain"), "메인 창 열기");
            AttachHoverZoom((Border)_win.FindName("SlotDockTaskMgr"),  (ScaleTransform)_win.FindName("ScTaskMgr"),  (TranslateTransform)_win.FindName("TrTaskMgr"),  "작업 관리자");
            AttachHoverZoom((Border)_win.FindName("SlotDockReboot"),   (ScaleTransform)_win.FindName("ScReboot"),   (TranslateTransform)_win.FindName("TrReboot"),   "PC 재부팅");
            AttachHoverZoom((Border)_win.FindName("SlotDockShutdown"), (ScaleTransform)_win.FindName("ScShut"),     (TranslateTransform)_win.FindName("TrShut"),     "PC 종료");

            Button btnSearch = (Button)_win.FindName("BtnDockSearch");
            Button btnVol    = (Button)_win.FindName("BtnDockVolume");
            Button btnTrash  = (Button)_win.FindName("BtnDockTrash");
            Button btnMain   = (Button)_win.FindName("BtnDockOpenMain");
            Button btnTm     = (Button)_win.FindName("BtnDockTaskMgr");
            Button btnReb    = (Button)_win.FindName("BtnDockReboot");
            Button btnShut   = (Button)_win.FindName("BtnDockShutdown");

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
            }
            if (newCfg != null) {
                _cfg = newCfg;
                _lastActiveUtc = DateTime.UtcNow;
                if (!_cfg.AutoHide && _isHidden) ShowDock();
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

                DockSlotRef sref = new DockSlotRef { Item = item, ProcName = procName, Dot = dot, ProgressBar = pBar, ProgressBadge = pBadge, StatusNote = "", Anchor = slot };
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
                    CloseSwitcher();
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

                // 진행률 / 다운로드 표시 업데이트 (탐색기 복사·이동, 브라우저 다운로드, 압축/설치 % 진행)
                string pl = (sr.ProcName ?? "").ToLowerInvariant();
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
                sr.StatusNote = hasProg ? note : "";
                if (sr.ProgressBar != null) {
                    if (hasProg) {
                        sr.ProgressBar.Visibility = Visibility.Visible;
                        sr.ProgressBar.IsIndeterminate = indet;
                        if (!indet && pct >= 0) sr.ProgressBar.Value = pct;
                        if (sr.ProgressBadge != null) {
                            sr.ProgressBadge.Text = (!indet && pct >= 0) ? (pct + "%") : "⬇";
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
                }
            }

            string newSig = sig.ToString();
            if (newSig == _lastRunningSig) return;
            _lastRunningSig = newSig;

            _runningPanel.Children.Clear();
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
                    _hoverName.Text = localApp.ProcName;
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
                    CloseSwitcher();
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

            StackPanel cards = new StackPanel { Orientation = Orientation.Horizontal };
            List<KeyValuePair<Border, long>> thumbSlots = new List<KeyValuePair<Border, long>>();

            int maxCards = Math.Min(5, wins.Length);
            for (int i = 0; i < maxCards; i++) {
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
                    System.Drawing.Rectangle area = _cfg.HideTaskbarCompletely ? _screen.Bounds : _screen.WorkingArea;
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

        private void Recenter() {
            try {
                foreach (System.Windows.Forms.Screen s in System.Windows.Forms.Screen.AllScreens) {
                    if (s.DeviceName == _deviceName) { _screen = s; break; }
                }
                System.Drawing.Rectangle area = _cfg.HideTaskbarCompletely ? _screen.Bounds : _screen.WorkingArea;
                long hwnd = new WindowInteropHelper(_win).Handle.ToInt64();
                if (hwnd != 0) {
                    int[] wr = SystemToolsHelper.GetWindowPhysicalRect(hwnd);
                    if (wr != null && wr.Length == 4 && (wr[2] - wr[0]) > 10 && (wr[3] - wr[1]) > 10) {
                        int pw = wr[2] - wr[0];
                        int ph = wr[3] - wr[1];
                        int tx = area.Left + Math.Max(0, (area.Width - pw) / 2);
                        int ty = Math.Max(area.Top, area.Bottom - ph);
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

        private void OnIdleTick(object sender, EventArgs e) {
            _tickCount = (_tickCount + 1) % 10;
            if (_tickCount == 0 && !_isHidden) {
                RefreshRunningDotsAndUnpinned();
            }

            if (!_cfg.AutoHide) return;

            System.Drawing.Point cur = System.Windows.Forms.Cursor.Position;
            System.Drawing.Rectangle area = _cfg.HideTaskbarCompletely ? _screen.Bounds : _screen.WorkingArea;
            long hwnd = new WindowInteropHelper(_win).Handle.ToInt64();
            int[] wr = (hwnd != 0) ? SystemToolsHelper.GetWindowPhysicalRect(hwnd) : null;
            int dLeft = (wr != null && wr.Length == 4) ? wr[0] : area.Left;
            int dTop  = (wr != null && wr.Length == 4) ? wr[1] : area.Bottom - 90;
            int dRight = (wr != null && wr.Length == 4) ? wr[2] : area.Right;
            int dW = Math.Max(300, dRight - dLeft);

            if (!_isHidden) {
                bool inDock = (cur.X >= dLeft - 16 && cur.X <= dRight + 16 &&
                               cur.Y >= dTop - 18 && cur.Y <= _screen.Bounds.Bottom + 48);
                bool swOpen = (_switcherWin != null && _switcherWin.IsVisible);
                if (inDock || _menuOpen || swOpen || _dialogOpen || _isDragging) {
                    _lastActiveUtc = DateTime.UtcNow;
                } else if ((DateTime.UtcNow - _lastActiveUtc).TotalSeconds >= _cfg.AutoHideDelaySec) {
                    HideDock();
                }
            } else {
                int zoneW = Math.Max(620, dW + 140);
                double center = area.Left + (area.Width / 2.0);
                int minX = Math.Max(_screen.Bounds.Left, (int)Math.Floor(center - zoneW / 2.0));
                int maxX = Math.Min(_screen.Bounds.Right, (int)Math.Ceiling(center + zoneW / 2.0));
                // 작업 표시줄이 보일 때는 딱 작업 표시줄 높이(WorkingArea.Bottom) 이하, 숨김/자동숨김일 때는 화면 최하단 6px에서만 반응
                int triggerTopY = (!_cfg.HideTaskbarCompletely && (_screen.Bounds.Bottom - _screen.WorkingArea.Bottom) > 8)
                    ? _screen.WorkingArea.Bottom
                    : (_screen.Bounds.Bottom - 6);
                if (cur.X >= minX && cur.X <= maxX && cur.Y >= triggerTopY && cur.Y <= _screen.Bounds.Bottom + 4) {
                    ShowDock();
                }
            }
        }
    }
}
