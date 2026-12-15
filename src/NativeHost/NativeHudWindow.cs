using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace Win11OptimizerPro {
    internal sealed class NativeHudWindow {
        private static NativeHudWindow _current;

        public static bool IsCurrentVisible {
            get { return _current != null && _current._win != null && _current._win.IsVisible; }
        }

        public static bool Toggle() {
            if (IsCurrentVisible) {
                CloseCurrent();
                return false;
            }
            ShowNew();
            return true;
        }

        public static void ShowNew() {
            if (IsCurrentVisible) return;
            _current = new NativeHudWindow();
            _current.Open();
        }

        public static void CloseCurrent() {
            if (_current != null) {
                try { _current._win.Close(); } catch {}
                _current = null;
            }
        }

        private Window _win;
        private Window _calWin;
        private DispatcherTimer _timer;
        private DateTime _lastMetricUtc = DateTime.MinValue;
        private DateTime _lastWeatherUtc = DateTime.MinValue;
        private bool _isCollapsed;
        private bool _isPinned;
        private bool _expandedUpward;
        private int _anchorBottomPx;
        private double _userOpacity = 0.88;
        private bool _clickThrough;
        private bool _weatherBusy;
        private bool _gpuBusy;
        private volatile int _cpuPct;
        private volatile int _gpuPct = -1;
        private volatile int _gpuTemp = -1;
        private string _gpuLabel = "";
        private long _prevRxBytes = -1;
        private long _prevTxBytes = -1;
        private DateTime _prevNetUtc = DateTime.MinValue;
        private readonly Queue<double> _netHistory = new Queue<double>();
        private PerformanceCounter _cpuCounter;
        private bool _disposed;

        // UI Controls
        private Button _btnOpDown;
        private Button _btnOpUp;
        private Button _btnCollapse;
        private Button _btnPass;
        private Button _btnPin;
        private Button _btnClose;
        private TextBlock _txtOpacity;
        private Border _bdrClock;
        private Border _bdrWeather;
        private StackPanel _pnlFull;
        private Grid _pnlMiniBar;
        private ScaleTransform _miniBarScale;
        private Border _bdrMiniClock;
        private TextBlock _txtMiniTime;
        private TextBlock _txtMiniDate;
        private Border _bdrMiniWeather;
        private TextBlock _txtMiniWTop;
        private TextBlock _txtMiniWBot;
        private Button _btnMiniExpand;
        private Button _btnMiniClose;
        private StackPanel _pnlDetails;
        private TextBlock _txtDate;
        private TextBlock _txtTime;
        private TextBlock _txtWeatherIcon;
        private TextBlock _txtWeatherMain;
        private TextBlock _txtWeatherSub;
        private Button _btnCity;
        private Button _btnWeatherRefresh;
        private Button _btnTrimRam;
        private TextBlock _txtMeta;
        private TextBlock _txtCpu;
        private ProgressBar _pbCpu;
        private TextBlock _txtGpu;
        private ProgressBar _pbGpu;
        private TextBlock _txtRam;
        private ProgressBar _pbRam;
        private TextBlock _txtDisk;
        private ProgressBar _pbDisk;
        private TextBlock _txtNet;
        private Polyline _plNet;
        private Button _btnAuto;
        private Button _btnOpenMain;

        private const int HOTKEY_CLICKTHROUGH = 9002;

        private void Open() {
            string xaml = @"
<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
        xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
        Title=""Win11 Live HUD"" SizeToContent=""WidthAndHeight""
        WindowStyle=""None"" AllowsTransparency=""True"" Background=""Transparent""
        Topmost=""True"" ShowInTaskbar=""False"" ResizeMode=""NoResize""
        FontFamily=""Malgun Gothic"">
    <Border x:Name=""BdrHudRoot"" CornerRadius=""16"" BorderThickness=""1.2"" BorderBrush=""#5538BDF8"" Padding=""13,10,13,11"">
        <Border.Background>
            <LinearGradientBrush StartPoint=""0,0"" EndPoint=""0,1"">
                <GradientStop Color=""#E80F172A"" Offset=""0.0""/>
                <GradientStop Color=""#F01E293B"" Offset=""1.0""/>
            </LinearGradientBrush>
        </Border.Background>
        <Grid>
            <!-- 접힘 상태 전용: 앱 독과 픽셀 단위 동일 높이의 슬림 가로 미니 바 -->
            <Grid x:Name=""PnlHudMiniBar"" Height=""54"" Visibility=""Collapsed"">
                <Grid.LayoutTransform>
                    <ScaleTransform x:Name=""MiniBarScale"" ScaleX=""1"" ScaleY=""1""/>
                </Grid.LayoutTransform>
                <StackPanel Orientation=""Horizontal"" VerticalAlignment=""Center"">
                    <Border x:Name=""BdrMiniClock"" Background=""#440F172A"" BorderBrush=""#4438BDF8"" BorderThickness=""1""
                            CornerRadius=""9"" Padding=""12,2"" Margin=""0,0,6,0"" Cursor=""Hand"" ToolTip=""클릭하여 미니 달력 열기/닫기"">
                        <StackPanel VerticalAlignment=""Center"">
                            <TextBlock x:Name=""TxtMiniTime"" Text=""--:--:--"" Foreground=""#F8FAFC"" FontFamily=""Consolas"" FontSize=""21"" FontWeight=""Bold"" Margin=""0,-2,0,-2"" HorizontalAlignment=""Center""/>
                            <TextBlock x:Name=""TxtMiniDate"" Text=""--월 --일 (-)"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""SemiBold"" HorizontalAlignment=""Center""/>
                        </StackPanel>
                    </Border>
                    <Border x:Name=""BdrMiniWeather"" Background=""#401E293B"" BorderBrush=""#4464748B"" BorderThickness=""1""
                            CornerRadius=""9"" Padding=""10,2"" Margin=""0,0,6,0"" Cursor=""Hand"" ToolTip=""클릭하여 날씨 지역 설정"">
                        <StackPanel VerticalAlignment=""Center"">
                            <TextBlock x:Name=""TxtMiniWTop"" Text=""⛅ --°"" Foreground=""#FDE047"" FontSize=""13"" FontWeight=""Bold"" HorizontalAlignment=""Center""/>
                            <TextBlock x:Name=""TxtMiniWBot"" Text=""날씨 로딩"" Foreground=""#94A3B8"" FontSize=""10"" FontWeight=""SemiBold"" HorizontalAlignment=""Center"" MaxWidth=""86"" TextTrimming=""CharacterEllipsis""/>
                        </StackPanel>
                    </Border>
                    <Button x:Name=""BtnMiniExpand"" Content=""▼"" Width=""26"" Height=""42"" Margin=""0,0,4,0""
                            Background=""#33475569"" Foreground=""#38BDF8"" BorderBrush=""#4464748B"" BorderThickness=""1""
                            FontSize=""10.5"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""상세 HUD 펼치기""/>
                    <Button x:Name=""BtnMiniClose"" Content=""✕"" Width=""24"" Height=""42""
                            Background=""#33EF4444"" Foreground=""#FCA5A5"" BorderBrush=""#44EF4444"" BorderThickness=""1""
                            FontSize=""10.5"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""HUD 닫기""/>
                </StackPanel>
            </Grid>

            <!-- 펼침 상태: 전체 세로 HUD -->
            <StackPanel x:Name=""PnlHudFull"" Width=""266"">
            <Grid Margin=""0,0,0,7"">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width=""*""/>
                    <ColumnDefinition Width=""Auto""/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column=""0"" Orientation=""Horizontal"" VerticalAlignment=""Center"">
                    <Ellipse Width=""7"" Height=""7"" Fill=""#34D399"" Margin=""0,0,6,0""/>
                    <TextBlock Text=""LIVE HUD"" Foreground=""#E2E8F0"" FontSize=""11"" FontWeight=""Bold""/>
                </StackPanel>
                <StackPanel Grid.Column=""1"" Orientation=""Horizontal"">
                    <Button x:Name=""BtnHudOpDown"" Content=""−"" Width=""19"" Height=""20"" Margin=""0,0,2,0""
                            Background=""#33475569"" Foreground=""#CBD5E1"" BorderBrush=""#4464748B"" BorderThickness=""1""
                            FontSize=""11"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""더 투명하게""/>
                    <Button x:Name=""BtnHudOpUp"" Content=""+"" Width=""19"" Height=""20"" Margin=""0,0,4,0""
                            Background=""#33475569"" Foreground=""#CBD5E1"" BorderBrush=""#4464748B"" BorderThickness=""1""
                            FontSize=""11"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""더 선명하게""/>
                    <Button x:Name=""BtnHudCollapse"" Content=""▲"" Width=""22"" Height=""20"" Margin=""0,0,3,0""
                            Background=""#33475569"" Foreground=""#38BDF8"" BorderBrush=""#4464748B"" BorderThickness=""1""
                            FontSize=""9.5"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""날짜·날씨만 남기고 접기/펴기""/>
                    <Button x:Name=""BtnHudPass"" Content=""투과"" Width=""30"" Height=""20"" Margin=""0,0,3,0""
                            Background=""#33475569"" Foreground=""#CBD5E1"" BorderBrush=""#4464748B"" BorderThickness=""1""
                            FontSize=""9.5"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""마우스 투과 전환 (Ctrl+Alt+H)""/>
                    <Button x:Name=""BtnHudPin"" Content=""고정"" Width=""30"" Height=""20"" Margin=""0,0,3,0""
                            Background=""#33475569"" Foreground=""#CBD5E1"" BorderBrush=""#4464748B"" BorderThickness=""1""
                            FontSize=""9.5"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""현재 위치에 HUD 고정(드래그 잠금)""/>
                    <Button x:Name=""BtnHudClose"" Content=""✕"" Width=""20"" Height=""20""
                            Background=""#33EF4444"" Foreground=""#FCA5A5"" BorderBrush=""#44EF4444"" BorderThickness=""1""
                            FontSize=""10"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""HUD 닫기""/>
                </StackPanel>
            </Grid>

            <Border x:Name=""BdrHudClock"" Background=""#440F172A"" BorderBrush=""#3338BDF8"" BorderThickness=""1""
                    CornerRadius=""11"" Padding=""10,8,10,7"" Margin=""0,0,0,7"" Cursor=""Hand"" ToolTip=""클릭하여 미니 달력 열기/닫기"">
                <StackPanel HorizontalAlignment=""Center"">
                    <TextBlock x:Name=""TxtHudDate"" Text=""----년 --월 --일 (-)"" Foreground=""#94A3B8""
                               FontSize=""13.5"" FontWeight=""SemiBold"" HorizontalAlignment=""Center""/>
                    <TextBlock x:Name=""TxtHudTime"" Text=""--:--:--"" Foreground=""#F8FAFC""
                               FontFamily=""Consolas"" FontSize=""26"" FontWeight=""Bold""
                               HorizontalAlignment=""Center"" Margin=""0,1,0,0""/>
                </StackPanel>
            </Border>

            <Border x:Name=""BdrHudWeather"" Background=""#401E293B"" BorderBrush=""#3364748B"" BorderThickness=""1""
                    CornerRadius=""10"" Padding=""9,6,8,6"" Margin=""0,0,0,8"">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width=""Auto""/>
                        <ColumnDefinition Width=""*""/>
                        <ColumnDefinition Width=""Auto""/>
                        <ColumnDefinition Width=""Auto""/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name=""TxtWeatherIcon"" Grid.Column=""0"" Text=""⛅"" FontSize=""20"" VerticalAlignment=""Center"" Margin=""0,0,8,0""/>
                    <StackPanel Grid.Column=""1"" VerticalAlignment=""Center"">
                        <TextBlock x:Name=""TxtWeatherMain"" Text=""날씨 불러오는 중..."" Foreground=""#F1F5F9"" FontSize=""11.5"" FontWeight=""Bold"" TextTrimming=""CharacterEllipsis""/>
                        <TextBlock x:Name=""TxtWeatherSub"" Text=""위치 감지 중"" Foreground=""#94A3B8"" FontSize=""10"" TextTrimming=""CharacterEllipsis""/>
                    </StackPanel>
                    <Button x:Name=""BtnHudCity"" Grid.Column=""2"" Content=""📍"" Width=""22"" Height=""22"" Margin=""4,0,3,0""
                            Background=""#3338BDF8"" Foreground=""#E0F2FE"" BorderBrush=""#5538BDF8"" BorderThickness=""1""
                            FontSize=""10.5"" Cursor=""Hand"" VerticalAlignment=""Center"" ToolTip=""날씨 지역 직접 설정""/>
                    <Button x:Name=""BtnHudWeatherRefresh"" Grid.Column=""3"" Content=""↻"" Width=""22"" Height=""22""
                            Background=""#33475569"" Foreground=""#CBD5E1"" BorderBrush=""#5564748B"" BorderThickness=""1""
                            FontSize=""11.5"" FontWeight=""Bold"" Cursor=""Hand"" VerticalAlignment=""Center"" ToolTip=""날씨 지금 새로고침""/>
                </Grid>
            </Border>

            <StackPanel x:Name=""PnlHudDetails"">
                <Grid Margin=""0,0,0,2"">
                    <TextBlock Text=""CPU"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""Bold""/>
                    <TextBlock x:Name=""TxtHudCpu"" Text=""0%"" Foreground=""#38BDF8"" FontSize=""10.5"" FontWeight=""Bold"" HorizontalAlignment=""Right""/>
                </Grid>
                <ProgressBar x:Name=""PbHudCpu"" Height=""5"" Minimum=""0"" Maximum=""100"" Value=""0"" Background=""#334155"" Foreground=""#38BDF8"" BorderThickness=""0"" Margin=""0,0,0,6""/>

                <Grid Margin=""0,0,0,2"">
                    <TextBlock Text=""GPU"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""Bold""/>
                    <TextBlock x:Name=""TxtHudGpu"" Text=""감지 중"" Foreground=""#A78BFA"" FontSize=""10.5"" FontWeight=""Bold"" HorizontalAlignment=""Right""/>
                </Grid>
                <ProgressBar x:Name=""PbHudGpu"" Height=""5"" Minimum=""0"" Maximum=""100"" Value=""0"" Background=""#334155"" Foreground=""#A78BFA"" BorderThickness=""0"" Margin=""0,0,0,6""/>

                <Grid Margin=""0,0,0,2"">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width=""Auto""/>
                        <ColumnDefinition Width=""*""/>
                        <ColumnDefinition Width=""Auto""/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Grid.Column=""0"" Text=""RAM"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""Bold"" VerticalAlignment=""Center""/>
                    <TextBlock x:Name=""TxtHudRam"" Grid.Column=""1"" Text=""0%"" Foreground=""#34D399"" FontSize=""10.5"" FontWeight=""Bold"" HorizontalAlignment=""Right"" VerticalAlignment=""Center"" Margin=""0,0,5,0""/>
                    <Button x:Name=""BtnHudTrimRam"" Grid.Column=""2"" Content=""정리"" Width=""32"" Height=""17""
                            Background=""#3310B981"" Foreground=""#6EE7B7"" BorderBrush=""#5510B981"" BorderThickness=""1""
                            FontSize=""9"" FontWeight=""Bold"" Cursor=""Hand"" ToolTip=""실행 중인 프로세스 유휴 메모리(Working Set) 즉시 정리""/>
                </Grid>
                <ProgressBar x:Name=""PbHudRam"" Height=""5"" Minimum=""0"" Maximum=""100"" Value=""0"" Background=""#334155"" Foreground=""#34D399"" BorderThickness=""0"" Margin=""0,0,0,6""/>

                <Grid Margin=""0,0,0,2"">
                    <TextBlock Text=""C: 드라이브"" Foreground=""#94A3B8"" FontSize=""10.5"" FontWeight=""Bold""/>
                    <TextBlock x:Name=""TxtHudDisk"" Text=""-"" Foreground=""#FBBF24"" FontSize=""10.5"" FontWeight=""Bold"" HorizontalAlignment=""Right""/>
                </Grid>
                <ProgressBar x:Name=""PbHudDisk"" Height=""5"" Minimum=""0"" Maximum=""100"" Value=""0"" Background=""#334155"" Foreground=""#FBBF24"" BorderThickness=""0"" Margin=""0,0,0,7""/>

                <Border Background=""#380F172A"" BorderBrush=""#33475569"" BorderThickness=""1"" CornerRadius=""8"" Padding=""8,5"" Margin=""0,0,0,8"">
                    <StackPanel>
                        <Grid Margin=""0,0,0,3"">
                            <TextBlock Text=""네트워크"" Foreground=""#94A3B8"" FontSize=""10"" FontWeight=""Bold""/>
                            <TextBlock x:Name=""TxtHudNet"" Text=""↓ 0 KB/s  ↑ 0 KB/s"" Foreground=""#38BDF8"" FontSize=""10"" FontWeight=""Bold"" HorizontalAlignment=""Right""/>
                        </Grid>
                        <Canvas Height=""24"" Width=""246"" ClipToBounds=""True"">
                            <Polyline x:Name=""PlHudNet"" Stroke=""#38BDF8"" StrokeThickness=""1.6"" Points=""0,22 246,22""/>
                        </Canvas>
                    </StackPanel>
                </Border>

                <Border Background=""#441E293B"" CornerRadius=""7"" Padding=""8,4"" Margin=""0,0,0,6"">
                    <Grid>
                        <TextBlock x:Name=""TxtHudMeta"" Text=""프로세스: -  |  가동: -"" Foreground=""#CBD5E1"" FontSize=""10"" VerticalAlignment=""Center""/>
                        <TextBlock x:Name=""TxtHudOpacity"" Text=""88%"" Foreground=""#94A3B8"" FontSize=""10"" FontWeight=""Bold"" HorizontalAlignment=""Right"" VerticalAlignment=""Center""/>
                    </Grid>
                </Border>

                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width=""*""/>
                        <ColumnDefinition Width=""Auto""/>
                    </Grid.ColumnDefinitions>
                    <Button x:Name=""BtnHudAuto"" Grid.Column=""0"" Content=""시작 자동실행: OFF"" Height=""24"" Margin=""0,0,6,0""
                            Background=""#33475569"" Foreground=""#CBD5E1"" BorderBrush=""#4464748B"" BorderThickness=""1""
                            FontSize=""10"" FontWeight=""SemiBold"" Cursor=""Hand""/>
                    <Button x:Name=""BtnHudOpenMain"" Grid.Column=""1"" Content=""메인 열기"" Width=""66"" Height=""24""
                            Background=""#0284C7"" Foreground=""White"" BorderBrush=""#38BDF8"" BorderThickness=""1""
                            FontSize=""10.5"" FontWeight=""Bold"" Cursor=""Hand""/>
                </Grid>
            </StackPanel>
        </StackPanel>
        </Grid>
    </Border>
</Window>";

            _win = (Window)XamlReader.Parse(xaml);

            _btnOpDown      = (Button)_win.FindName("BtnHudOpDown");
            _btnOpUp        = (Button)_win.FindName("BtnHudOpUp");
            _btnCollapse    = (Button)_win.FindName("BtnHudCollapse");
            _btnPass        = (Button)_win.FindName("BtnHudPass");
            _btnPin         = (Button)_win.FindName("BtnHudPin");
            _btnClose       = (Button)_win.FindName("BtnHudClose");
            _txtOpacity     = (TextBlock)_win.FindName("TxtHudOpacity");
            _bdrClock       = (Border)_win.FindName("BdrHudClock");
            _bdrWeather     = (Border)_win.FindName("BdrHudWeather");
            _pnlFull        = (StackPanel)_win.FindName("PnlHudFull");
            _pnlMiniBar     = (Grid)_win.FindName("PnlHudMiniBar");
            _miniBarScale   = (ScaleTransform)_win.FindName("MiniBarScale");
            _bdrMiniClock   = (Border)_win.FindName("BdrMiniClock");
            _txtMiniTime    = (TextBlock)_win.FindName("TxtMiniTime");
            _txtMiniDate    = (TextBlock)_win.FindName("TxtMiniDate");
            _bdrMiniWeather = (Border)_win.FindName("BdrMiniWeather");
            _txtMiniWTop    = (TextBlock)_win.FindName("TxtMiniWTop");
            _txtMiniWBot    = (TextBlock)_win.FindName("TxtMiniWBot");
            _btnMiniExpand  = (Button)_win.FindName("BtnMiniExpand");
            _btnMiniClose   = (Button)_win.FindName("BtnMiniClose");
            _pnlDetails     = (StackPanel)_win.FindName("PnlHudDetails");
            _txtDate        = (TextBlock)_win.FindName("TxtHudDate");
            _txtTime        = (TextBlock)_win.FindName("TxtHudTime");
            _txtWeatherIcon = (TextBlock)_win.FindName("TxtWeatherIcon");
            _txtWeatherMain = (TextBlock)_win.FindName("TxtWeatherMain");
            _txtWeatherSub  = (TextBlock)_win.FindName("TxtWeatherSub");
            _btnCity        = (Button)_win.FindName("BtnHudCity");
            _btnWeatherRefresh = (Button)_win.FindName("BtnHudWeatherRefresh");
            _btnTrimRam     = (Button)_win.FindName("BtnHudTrimRam");
            _txtMeta        = (TextBlock)_win.FindName("TxtHudMeta");
            _txtCpu         = (TextBlock)_win.FindName("TxtHudCpu");
            _pbCpu          = (ProgressBar)_win.FindName("PbHudCpu");
            _txtGpu         = (TextBlock)_win.FindName("TxtHudGpu");
            _pbGpu          = (ProgressBar)_win.FindName("PbHudGpu");
            _txtRam         = (TextBlock)_win.FindName("TxtHudRam");
            _pbRam          = (ProgressBar)_win.FindName("PbHudRam");
            _txtDisk        = (TextBlock)_win.FindName("TxtHudDisk");
            _pbDisk         = (ProgressBar)_win.FindName("PbHudDisk");
            _txtNet         = (TextBlock)_win.FindName("TxtHudNet");
            _plNet          = (Polyline)_win.FindName("PlHudNet");
            _btnAuto        = (Button)_win.FindName("BtnHudAuto");
            _btnOpenMain    = (Button)_win.FindName("BtnHudOpenMain");

            Rect wa = SystemParameters.WorkArea;
            _win.Left = Math.Max(wa.Left + 8, wa.Right - 292.0 - 18);
            _win.Top  = wa.Top + 18;

            _win.MouseLeftButtonDown += delegate(object s, MouseButtonEventArgs e) {
                if (e.ButtonState == MouseButtonState.Pressed && !_clickThrough && !_isPinned) {
                    _expandedUpward = false;
                    try { _win.DragMove(); } catch {}
                }
            };

            _bdrClock.PreviewMouseLeftButtonDown += delegate(object s, MouseButtonEventArgs e) {
                e.Handled = true;
                ToggleMiniCalendar();
            };
            if (_bdrMiniClock != null) {
                _bdrMiniClock.PreviewMouseLeftButtonDown += delegate(object s, MouseButtonEventArgs e) {
                    e.Handled = true;
                    ToggleMiniCalendar();
                };
            }
            if (_bdrMiniWeather != null) {
                _bdrMiniWeather.PreviewMouseLeftButtonDown += delegate(object s, MouseButtonEventArgs e) {
                    e.Handled = true;
                    ShowCityPickerDialog();
                };
            }
            if (_btnMiniExpand != null) {
                _btnMiniExpand.Click += delegate { ApplyCollapse(false, true); };
            }
            if (_btnMiniClose != null) {
                _btnMiniClose.Click += delegate { _win.Close(); };
            }

            _btnOpDown.Click += delegate {
                ApplyOpacity(Math.Max(0.30, Math.Round(_userOpacity - 0.10, 2)), true);
            };
            _btnOpUp.Click += delegate {
                ApplyOpacity(Math.Min(1.00, Math.Round(_userOpacity + 0.10, 2)), true);
            };
            _btnPin.Click += delegate {
                ApplyPin(!_isPinned, true);
            };

            _btnCollapse.Click += delegate {
                ApplyCollapse(!_isCollapsed, true);
            };

            _btnPass.Click += delegate {
                ToggleClickThrough();
            };

            _btnClose.Click += delegate {
                _win.Close();
            };

            _btnCity.Click += delegate {
                ShowCityPickerDialog();
            };

            _btnWeatherRefresh.Click += delegate {
                _txtWeatherSub.Text = "새로고침 중...";
                FetchWeatherAsync(true);
            };

            _btnTrimRam.Click += delegate {
                _btnTrimRam.IsEnabled = false;
                _btnTrimRam.Content = "...";
                ThreadPool.QueueUserWorkItem(delegate {
                    int trimmed = 0;
                    try { trimmed = SystemToolsHelper.TrimAllWorkingSets(); } catch {}
                    if (!_disposed && _win != null) {
                        _win.Dispatcher.BeginInvoke(new Action(delegate {
                            _btnTrimRam.Content = "완료";
                            _btnTrimRam.ToolTip = string.Format("방금 {0}개 프로세스 메모리 정리 완료", trimmed);
                            _btnTrimRam.IsEnabled = true;
                            _lastMetricUtc = DateTime.MinValue;
                            UpdateMetrics();
                            DispatcherTimer resetT = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
                            resetT.Tick += delegate { resetT.Stop(); _btnTrimRam.Content = "정리"; };
                            resetT.Start();
                        }));
                    }
                });
            };

            _btnAuto.Click += delegate {
                bool cur = WidgetCommon.TestAutoTaskScheduled("Win11_Optimizer_AutoHud");
                bool next = WidgetCommon.SetAutoTaskStartup("Win11_Optimizer_AutoHud", "-HudOnly", !cur);
                UpdateAutoButton(next);
            };

            _btnOpenMain.Click += delegate {
                NativeWidgetHost.RequestOpenMain();
            };

            _win.ContentRendered += delegate {
                try {
                    IntPtr h = new WindowInteropHelper(_win).Handle;
                    if (h != IntPtr.Zero) {
                        // Ctrl (0x2) | Alt (0x1) + 'H' (0x48)
                        SystemToolsHelper.RegisterHotKey(h, HOTKEY_CLICKTHROUGH, 0x0002 | 0x0001, 0x48);
                        HwndSource src = HwndSource.FromHwnd(h);
                        if (src != null) {
                            src.AddHook(WndProcHook);
                        }
                    }
                } catch {}
            };

            _win.Closed += delegate {
                _disposed = true;
                try { if (_timer != null) _timer.Stop(); } catch {}
                try { if (_calWin != null) _calWin.Close(); } catch {}
                try { if (_cpuCounter != null) _cpuCounter.Dispose(); } catch {}
                try {
                    IntPtr h = new WindowInteropHelper(_win).Handle;
                    if (h != IntPtr.Zero) SystemToolsHelper.UnregisterHotKey(h, HOTKEY_CLICKTHROUGH);
                } catch {}
                if (_current == this) _current = null;
                NativeWidgetHost.NotifyStateChanged();
            };

            HudSettingsData cfg = WidgetCommon.LoadHudSettings();
            double initOp = (cfg.Opacity >= 0.30 && cfg.Opacity <= 1.00) ? cfg.Opacity : 0.88;
            ApplyOpacity(initOp, false);
            ApplyPin(cfg.IsPinned, false);
            ApplyCollapse(cfg.IsCollapsed, false);
            UpdateAutoButton(WidgetCommon.TestAutoTaskScheduled("Win11_Optimizer_AutoHud"));

            // Initialize CPU counter on background thread so window appears in < 100ms
            ThreadPool.QueueUserWorkItem(delegate {
                try {
                    _cpuCounter = new PerformanceCounter("Processor", "% Processor Time", "_Total", true);
                    _cpuCounter.NextValue();
                } catch {}
            });

            UpdateClock();
            FetchWeatherAsync(false);

            _timer = new DispatcherTimer();
            _timer.Interval = TimeSpan.FromMilliseconds(500);
            _timer.Tick += OnTick;
            _timer.Start();

            _win.Show();
        }

        private IntPtr WndProcHook(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled) {
            if (msg == 0x0312 && wParam.ToInt32() == HOTKEY_CLICKTHROUGH) {
                ToggleClickThrough();
                handled = true;
            }
            return IntPtr.Zero;
        }

        private void ToggleClickThrough() {
            _clickThrough = !_clickThrough;
            try {
                long h = new WindowInteropHelper(_win).Handle.ToInt64();
                SystemToolsHelper.SetWindowClickThrough(h, _clickThrough);
                _win.Opacity = _clickThrough ? Math.Min(_userOpacity, 0.62) : _userOpacity;
                _btnPass.Content = _clickThrough ? "해제" : "투과";
                _btnPass.Background = WidgetCommon.GetBrush(_clickThrough ? "#CC0284C7" : "#33475569");
            } catch {}
        }

        private void SaveHudState() {
            WidgetCommon.SaveHudSettings(new HudSettingsData {
                IsCollapsed = _isCollapsed,
                Opacity = _userOpacity,
                IsPinned = _isPinned
            });
        }

        private void ApplyOpacity(double val, bool save) {
            _userOpacity = Math.Max(0.30, Math.Min(1.00, val));
            if (!_clickThrough && _win != null) _win.Opacity = _userOpacity;
            int pct = (int)Math.Round(_userOpacity * 100);
            if (_txtOpacity != null) _txtOpacity.Text = pct + "%";
            if (_btnOpDown != null) _btnOpDown.ToolTip = "더 투명하게 (현재 " + pct + "%)";
            if (_btnOpUp != null) _btnOpUp.ToolTip = "더 선명하게 (현재 " + pct + "%)";
            if (save) SaveHudState();
        }

        private void ApplyPin(bool pinned, bool save) {
            _isPinned = pinned;
            if (_btnPin != null) {
                _btnPin.Content = pinned ? "잠금" : "고정";
                _btnPin.Background = WidgetCommon.GetBrush(pinned ? "#CC0284C7" : "#33475569");
                _btnPin.Foreground = WidgetCommon.GetBrush(pinned ? "#FFFFFF" : "#CBD5E1");
            }
            if (save) SaveHudState();
        }

        private void UpdateAutoButton(bool isOn) {
            _btnAuto.Content = isOn ? "✓ 시작 자동실행: ON" : "시작 자동실행: OFF";
            _btnAuto.Background = WidgetCommon.GetBrush(isOn ? "#44059669" : "#33475569");
            _btnAuto.Foreground = WidgetCommon.GetBrush(isOn ? "#6EE7B7" : "#CBD5E1");
        }

        private void ApplyCollapse(bool collapsed, bool save) {
            int[] beforeRect = null;
            long hwndBefore = 0;
            try {
                if (_win != null && _win.IsVisible) {
                    hwndBefore = new WindowInteropHelper(_win).Handle.ToInt64();
                    if (hwndBefore != 0) beforeRect = SystemToolsHelper.GetWindowPhysicalRect(hwndBefore);
                }
            } catch {}

            _isCollapsed = collapsed;
            if (_pnlFull != null && _pnlMiniBar != null) {
                _pnlFull.Visibility = collapsed ? Visibility.Collapsed : Visibility.Visible;
                _pnlMiniBar.Visibility = collapsed ? Visibility.Visible : Visibility.Collapsed;
            }
            Border rootBdr = _win.FindName("BdrHudRoot") as Border;
            if (rootBdr != null) {
                // 현재 모니터 앱 독 스케일과 동일하게 맞춰 픽셀 단위 1:1 높이 일치
                double dockSc = 1.0;
                try {
                    int cx = (beforeRect != null && beforeRect.Length == 4) ? ((beforeRect[0] + beforeRect[2]) / 2) : 100;
                    int cy = (beforeRect != null && beforeRect.Length == 4) ? ((beforeRect[1] + beforeRect[3]) / 2) : 100;
                    dockSc = NativeDockManager.GetScaleForPoint(cx, cy);
                } catch {}
                if (_miniBarScale != null) {
                    _miniBarScale.ScaleX = dockSc;
                    _miniBarScale.ScaleY = dockSc;
                }
                double padV = Math.Round(8.0 * dockSc);
                rootBdr.Padding = collapsed ? new Thickness(11, padV, 11, padV) : new Thickness(13, 10, 13, 11);
            }
            _pnlDetails.Visibility = collapsed ? Visibility.Collapsed : Visibility.Visible;
            _bdrWeather.Margin = collapsed ? new Thickness(0) : new Thickness(0, 0, 0, 8);
            _btnCollapse.Content = collapsed ? "▼" : "▲";
            _btnCollapse.ToolTip = collapsed ? "상세 모니터 펼치기" : "날짜·날씨만 남기고 접기";
            if (save) SaveHudState();
            if (!collapsed) {
                _lastMetricUtc = DateTime.MinValue;
                UpdateMetrics();
            }

            if (_win != null && _win.IsVisible) {
                _win.Dispatcher.BeginInvoke(DispatcherPriority.Loaded, new Action(delegate {
                    ClampPositionAfterResize(collapsed, beforeRect);
                }));
            }
        }

        private void ClampPositionAfterResize(bool collapsed, int[] beforeRect) {
            try {
                if (_win == null || !_win.IsVisible) return;
                long hwnd = new WindowInteropHelper(_win).Handle.ToInt64();
                if (hwnd == 0) return;
                int[] curRect = SystemToolsHelper.GetWindowPhysicalRect(hwnd);
                if (curRect == null || curRect.Length != 4) return;

                int physW = curRect[2] - curRect[0];
                int physH = curRect[3] - curRect[1];
                int refCx = (beforeRect != null && beforeRect.Length == 4) ? ((beforeRect[0] + beforeRect[2]) / 2) : ((curRect[0] + curRect[2]) / 2);
                int refCy = (beforeRect != null && beforeRect.Length == 4) ? ((beforeRect[1] + beforeRect[3]) / 2) : ((curRect[1] + curRect[3]) / 2);

                System.Windows.Forms.Screen scr = System.Windows.Forms.Screen.FromPoint(new System.Drawing.Point(refCx, refCy));
                System.Drawing.Rectangle area = scr.WorkingArea;

                int targetX = curRect[0];
                int targetY = curRect[1];

                if (!collapsed) {
                    // 펼칠 때 화면 하단을 벗어나면 아래쪽 모서리를 기준으로 위로 펼쳐짐
                    if (targetY + physH > area.Bottom - 6) {
                        int anchorB = (beforeRect != null && beforeRect.Length == 4) ? Math.Min(beforeRect[3], area.Bottom - 6) : (area.Bottom - 6);
                        _expandedUpward = true;
                        _anchorBottomPx = anchorB;
                        targetY = Math.Max(area.Top + 6, anchorB - physH);
                    } else {
                        _expandedUpward = false;
                    }
                } else {
                    // 위로 펼쳐졌던 상태였다면 접을 때 원래 하단 위치로 자연스럽게 복귀
                    if (_expandedUpward && _anchorBottomPx > 0) {
                        targetY = Math.Max(area.Top + 6, Math.Min(area.Bottom - physH - 6, _anchorBottomPx - physH));
                        _expandedUpward = false;
                    }
                }

                targetX = Math.Max(area.Left + 6, Math.Min(area.Right - physW - 6, targetX));
                targetY = Math.Max(area.Top + 6, Math.Min(area.Bottom - physH - 6, targetY));

                if (targetX != curRect[0] || targetY != curRect[1]) {
                    SystemToolsHelper.MoveWindowPhysical(hwnd, targetX, targetY);
                }
            } catch {}
        }

        private void OnTick(object sender, EventArgs e) {
            if (_disposed) return;
            UpdateClock();
            if ((DateTime.UtcNow - _lastWeatherUtc).TotalMinutes >= 15.0) {
                FetchWeatherAsync(false);
            }
            if ((DateTime.UtcNow - _lastMetricUtc).TotalSeconds >= 1.45) {
                _lastMetricUtc = DateTime.UtcNow;
                // 다른 최상위 창·Win+D·시작 메뉴 이후에도 HUD가 항상 최상위(HWND_TOPMOST)를 유지하도록 포커스 비침해 재고정
                try {
                    bool calOpen = (_calWin != null && _calWin.IsVisible);
                    if (!calOpen && _win != null && _win.IsVisible) {
                        long hh = new WindowInteropHelper(_win).Handle.ToInt64();
                        if (hh != 0) SystemToolsHelper.EnsureWindowTopmost(hh);
                    }
                } catch {}
                if (!_isCollapsed) {
                    UpdateMetrics();
                }
            }
        }

        private void UpdateClock() {
            DateTime now = DateTime.Now;
            string[] days = new string[] { "일", "월", "화", "수", "목", "금", "토" };
            _txtDate.Text = string.Format("{0:yyyy}년 {0:MM}월 {0:dd}일 ({1})", now, days[(int)now.DayOfWeek]);
            _txtTime.Text = now.ToString("HH:mm:ss");
            if (_txtMiniTime != null) _txtMiniTime.Text = now.ToString("HH:mm:ss");
            if (_txtMiniDate != null) _txtMiniDate.Text = string.Format("{0}월 {1}일 ({2})", now.Month, now.Day, days[(int)now.DayOfWeek]);
        }

        private void UpdateMetrics() {
            // CPU (read on ThreadPool to prevent any counter stutter)
            ThreadPool.QueueUserWorkItem(delegate {
                if (_disposed || _cpuCounter == null) return;
                try {
                    int val = (int)Math.Round(_cpuCounter.NextValue());
                    if (val < 0) val = 0; if (val > 100) val = 100;
                    _cpuPct = val;
                } catch {}
            });
            _txtCpu.Text = _cpuPct + "%";
            _pbCpu.Value = _cpuPct;

            // GPU (async nvidia-smi)
            PollGpuAsync();
            if (_gpuPct >= 0) {
                _txtGpu.Text = (_gpuTemp > 0) ? string.Format("{0}% · {1}°C", _gpuPct, _gpuTemp) : (_gpuPct + "%");
                _pbGpu.Value = _gpuPct;
            } else {
                _txtGpu.Text = string.IsNullOrEmpty(_gpuLabel) ? "N/A" : _gpuLabel;
                _pbGpu.Value = 0;
            }

            // RAM
            try {
                WidgetCommon.MEMORYSTATUSEX ms = new WidgetCommon.MEMORYSTATUSEX();
                ms.dwLength = (uint)System.Runtime.InteropServices.Marshal.SizeOf(typeof(WidgetCommon.MEMORYSTATUSEX));
                if (WidgetCommon.GlobalMemoryStatusEx(ref ms)) {
                    double totalGb = ms.ullTotalPhys / (1024.0 * 1024.0 * 1024.0);
                    double usedGb  = (ms.ullTotalPhys - ms.ullAvailPhys) / (1024.0 * 1024.0 * 1024.0);
                    _txtRam.Text = string.Format("{0}% ({1:0.0}/{2:0.0}GB)", ms.dwMemoryLoad, usedGb, totalGb);
                    _pbRam.Value = ms.dwMemoryLoad;
                }
            } catch {}

            // C: Drive
            try {
                DriveInfo di = new DriveInfo("C");
                if (di.IsReady && di.TotalSize > 0) {
                    double usedPct = ((double)(di.TotalSize - di.AvailableFreeSpace) / di.TotalSize) * 100.0;
                    double freeGb  = di.AvailableFreeSpace / (1024.0 * 1024.0 * 1024.0);
                    _txtDisk.Text = string.Format("{0:0}% (여유 {1:0.0}GB)", usedPct, freeGb);
                    _pbDisk.Value = usedPct;
                }
            } catch {}

            // Network + Sparkline
            try {
                long rx = 0, tx = 0;
                foreach (NetworkInterface ni in NetworkInterface.GetAllNetworkInterfaces()) {
                    if (ni.OperationalStatus != OperationalStatus.Up) continue;
                    if (ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                    IPv4InterfaceStatistics st = ni.GetIPv4Statistics();
                    rx += st.BytesReceived;
                    tx += st.BytesSent;
                }
                DateTime now = DateTime.UtcNow;
                if (_prevRxBytes >= 0 && _prevNetUtc != DateTime.MinValue) {
                    double sec = Math.Max(0.2, (now - _prevNetUtc).TotalSeconds);
                    double rxKb = Math.Max(0, (rx - _prevRxBytes) / 1024.0 / sec);
                    double txKb = Math.Max(0, (tx - _prevTxBytes) / 1024.0 / sec);
                    _txtNet.Text = string.Format("↓ {0}  ↑ {1}", FormatRate(rxKb), FormatRate(txKb));

                    _netHistory.Enqueue(rxKb + txKb);
                    while (_netHistory.Count > 24) _netHistory.Dequeue();

                    double maxVal = 50.0;
                    foreach (double v in _netHistory) if (v > maxVal) maxVal = v;
                    PointCollection pts = new PointCollection();
                    int idx = 0;
                    double step = 246.0 / Math.Max(1, _netHistory.Count - 1);
                    foreach (double v in _netHistory) {
                        double x = (_netHistory.Count == 1) ? 246.0 : (idx * step);
                        double y = 22.0 - Math.Min(20.0, (v / maxVal) * 20.0);
                        pts.Add(new System.Windows.Point(x, y));
                        idx++;
                    }
                    _plNet.Points = pts;
                }
                _prevRxBytes = rx;
                _prevTxBytes = tx;
                _prevNetUtc = now;
            } catch {}

            // 프로세스 수 및 시스템 가동 시간
            try {
                int procCnt = Process.GetProcesses().Length;
                TimeSpan up = TimeSpan.FromSeconds((double)Stopwatch.GetTimestamp() / Stopwatch.Frequency);
                string upStr = (up.Days >= 1)
                    ? string.Format("{0}일 {1}시간", up.Days, up.Hours)
                    : string.Format("{0}시간 {1}분", up.Hours, up.Minutes);
                if (_txtMeta != null) _txtMeta.Text = string.Format("프로세스: {0}개  |  가동: {1}", procCnt, upStr);
            } catch {}
        }

        private static string FormatRate(double kbps) {
            if (kbps >= 1024.0) return string.Format("{0:0.0} MB/s", kbps / 1024.0);
            return string.Format("{0:0} KB/s", kbps);
        }

        private void PollGpuAsync() {
            if (_gpuBusy) return;
            _gpuBusy = true;
            ThreadPool.QueueUserWorkItem(delegate {
                try {
                    ProcessStartInfo psi = new ProcessStartInfo("nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits");
                    psi.UseShellExecute = false;
                    psi.RedirectStandardOutput = true;
                    psi.CreateNoWindow = true;
                    using (Process p = Process.Start(psi)) {
                        if (p != null) {
                            string line = p.StandardOutput.ReadLine();
                            p.WaitForExit(1500);
                            if (!string.IsNullOrWhiteSpace(line)) {
                                string[] parts = line.Split(',');
                                int u, t;
                                if (parts.Length >= 2 && int.TryParse(parts[0].Trim(), out u) && int.TryParse(parts[1].Trim(), out t)) {
                                    _gpuPct = u;
                                    _gpuTemp = t;
                                    return;
                                }
                            }
                        }
                    }
                } catch {
                    _gpuLabel = "내장/미지원";
                } finally {
                    _gpuBusy = false;
                }
            });
        }

        private void FetchWeatherAsync(bool force) {
            if (_weatherBusy && !force) return;
            _weatherBusy = true;
            _lastWeatherUtc = DateTime.UtcNow;
            HudWeatherConfig wcfg = WidgetCommon.LoadWeatherConfig();

            ThreadPool.QueueUserWorkItem(delegate {
                try {
                    ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12 | SecurityProtocolType.Tls11 | SecurityProtocolType.Tls;
                    string city = wcfg.City;
                    double lat = wcfg.Lat;
                    double lon = wcfg.Lon;

                    using (WebClient wc = new WebClient()) {
                        wc.Encoding = Encoding.UTF8;
                        wc.Headers.Add("User-Agent", "Win11_Optimizer_Pro/8.1");
                        JavaScriptSerializer js = new JavaScriptSerializer();

                        if (!string.Equals(wcfg.Mode, "manual", StringComparison.OrdinalIgnoreCase) || (lat == 0 && lon == 0)) {
                            try {
                                string ipJson = wc.DownloadString("http://ip-api.com/json/?lang=ko");
                                Dictionary<string, object> ipObj = js.Deserialize<Dictionary<string, object>>(ipJson);
                                if (ipObj != null && ipObj.ContainsKey("lat") && ipObj.ContainsKey("lon")) {
                                    lat = Convert.ToDouble(ipObj["lat"]);
                                    lon = Convert.ToDouble(ipObj["lon"]);
                                    city = ipObj.ContainsKey("city") ? Convert.ToString(ipObj["city"]) : "현재 위치";
                                }
                            } catch {
                                lat = 37.5665; lon = 126.9780; city = "서울";
                            }
                        }

                        string url = string.Format(CultureInfo.InvariantCulture,
                            "https://api.open-meteo.com/v1/forecast?latitude={0:0.####}&longitude={1:0.####}&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m&timezone=auto",
                            lat, lon);
                        string raw = wc.DownloadString(url);
                        Dictionary<string, object> root = js.Deserialize<Dictionary<string, object>>(raw);
                        if (root != null && root.ContainsKey("current")) {
                            Dictionary<string, object> cur = root["current"] as Dictionary<string, object>;
                            if (cur != null) {
                                double temp = Convert.ToDouble(cur["temperature_2m"]);
                                int hum = Convert.ToInt32(cur["relative_humidity_2m"]);
                                int code = Convert.ToInt32(cur["weather_code"]);
                                double wind = Convert.ToDouble(cur["wind_speed_10m"]);
                                string icon, desc;
                                DecodeWmo(code, out icon, out desc);

                                if (!_disposed && _win != null) {
                                    _win.Dispatcher.BeginInvoke(new Action(delegate {
                                        _txtWeatherIcon.Text = icon;
                                        _txtWeatherMain.Text = string.Format("{0}  {1:0.0}°C  ({2})", city, temp, desc);
                                        _txtWeatherSub.Text  = string.Format("습도 {0}% · 바람 {1:0.0} km/h", hum, wind);
                                        if (_txtMiniWTop != null) _txtMiniWTop.Text = string.Format("{0} {1:0.0}°", icon, temp);
                                        if (_txtMiniWBot != null) _txtMiniWBot.Text = string.Format("{0} · {1}", city, desc);
                                    }));
                                }
                            }
                        }
                    }
                } catch {
                    if (!_disposed && _win != null) {
                        _win.Dispatcher.BeginInvoke(new Action(delegate {
                            _txtWeatherMain.Text = "날씨 조회 실패";
                            _txtWeatherSub.Text  = "네트워크 또는 지역 설정 확인";
                        }));
                    }
                } finally {
                    _weatherBusy = false;
                }
            });
        }

        private static void DecodeWmo(int code, out string icon, out string desc) {
            if (code == 0) { icon = "☀️"; desc = "맑음"; return; }
            if (code <= 3) { icon = "⛅"; desc = "구름 조금"; return; }
            if (code == 45 || code == 48) { icon = "🌫️"; desc = "안개"; return; }
            if (code >= 51 && code <= 67) { icon = "🌧️"; desc = "비"; return; }
            if (code >= 71 && code <= 77) { icon = "❄️"; desc = "눈"; return; }
            if (code >= 80 && code <= 82) { icon = "🌦️"; desc = "소나기"; return; }
            if (code >= 95) { icon = "⛈️"; desc = "뇌우"; return; }
            icon = "☁️"; desc = "흐림";
        }

        internal static void RefreshCurrentWeatherIfOpen() {
            if (_current != null && _current._win != null && _current._win.IsVisible) {
                _current.FetchWeatherAsync(true);
            }
        }

        private void ShowCityPickerDialog() {
            ShowCityPickerDialogStatic(delegate {
                FetchWeatherAsync(true);
                NativeDockManager.RefreshWeatherAllDocks(true);
            });
        }

        internal static void ShowCityPickerDialogStatic(Action onCityChanged) {
            string xaml = @"
<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
        xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
        Title=""날씨 지역 설정 (전국 시·군·구·동 검색)"" Width=""380"" SizeToContent=""Height""
        WindowStartupLocation=""CenterScreen"" ResizeMode=""NoResize"" Topmost=""True""
        Background=""#0F172A"" Foreground=""#F1F5F9"" FontFamily=""Malgun Gothic"">
    <StackPanel Margin=""14"">
        <TextBlock Text=""전국 주요 도시 빠른 선택"" FontSize=""12"" FontWeight=""Bold"" Foreground=""#94A3B8"" Margin=""0,0,0,6""/>
        <WrapPanel x:Name=""WpPresets"" Margin=""0,0,0,10""/>
        <TextBlock Text=""전국 시·군·구·읍·면·동 또는 해외 도시 검색"" FontSize=""12"" FontWeight=""Bold"" Foreground=""#94A3B8"" Margin=""0,0,0,5""/>
        <Grid Margin=""0,0,0,6"">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width=""*""/>
                <ColumnDefinition Width=""Auto""/>
            </Grid.ColumnDefinitions>
            <TextBox x:Name=""TxtCitySearch"" Height=""30"" VerticalContentAlignment=""Center"" Padding=""8,0""
                     Background=""#1E293B"" Foreground=""White"" BorderBrush=""#38BDF8"" FontSize=""12.5""/>
            <Button x:Name=""BtnCitySearch"" Grid.Column=""1"" Content=""검색"" Width=""58"" Height=""30"" Margin=""6,0,0,0""
                    Background=""#0284C7"" Foreground=""White"" FontWeight=""Bold"" BorderThickness=""0"" Cursor=""Hand""/>
        </Grid>
        <TextBlock x:Name=""TxtCityStatus"" Text=""예: 분당, 강남구, 평택, 여수, 속초, 서귀포, 도쿄 (Enter 검색)""
                   Foreground=""#64748B"" FontSize=""10.5"" Margin=""0,0,0,6""/>
        <ListBox x:Name=""LstCityResults"" MaxHeight=""170"" Visibility=""Collapsed"" Margin=""0,0,0,8""
                 Background=""#162033"" Foreground=""#F1F5F9"" BorderBrush=""#334155"" FontSize=""11.5""/>
        <Button x:Name=""BtnCityAuto"" Content=""🌐 IP 기반 자동 위치로 복원"" Height=""28""
                Background=""#334155"" Foreground=""#E2E8F0"" BorderThickness=""0"" Cursor=""Hand""/>
    </StackPanel>
</Window>";
            Window dlg = (Window)XamlReader.Parse(xaml);
            WrapPanel wp = (WrapPanel)dlg.FindName("WpPresets");
            TextBox txtSearch = (TextBox)dlg.FindName("TxtCitySearch");
            Button btnSearch = (Button)dlg.FindName("BtnCitySearch");
            TextBlock txtStatus = (TextBlock)dlg.FindName("TxtCityStatus");
            ListBox lstResults = (ListBox)dlg.FindName("LstCityResults");
            Button btnAuto = (Button)dlg.FindName("BtnCityAuto");

            object[,] presets = new object[,] {
                { "서울", 37.5665, 126.9780 }, { "부산", 35.1796, 129.0756 }, { "인천", 37.4563, 126.7052 }, { "대구", 35.8714, 128.6014 },
                { "대전", 36.3504, 127.3845 }, { "광주", 35.1595, 126.8526 }, { "울산", 35.5384, 129.3114 }, { "세종", 36.4800, 127.2890 },
                { "수원", 37.2636, 127.0286 }, { "창원", 35.2279, 128.6811 }, { "청주", 36.6424, 127.4890 }, { "전주", 35.8242, 127.1480 },
                { "천안", 36.8151, 127.1139 }, { "강릉", 37.7519, 128.8761 }, { "포항", 36.0190, 129.3435 }, { "제주", 33.4996, 126.5312 }
            };
            for (int i = 0; i < presets.GetLength(0); i++) {
                string cName = (string)presets[i, 0];
                double cLat = (double)presets[i, 1];
                double cLon = (double)presets[i, 2];
                Button b = new Button();
                b.Content = cName;
                b.Margin = new Thickness(0, 0, 4, 4);
                b.Padding = new Thickness(8, 3, 8, 3);
                b.FontSize = 11;
                b.Cursor = Cursors.Hand;
                b.Background = WidgetCommon.GetBrush("#1E293B");
                b.Foreground = WidgetCommon.GetBrush("#E2E8F0");
                b.BorderBrush = WidgetCommon.GetBrush("#334155");
                b.Click += delegate {
                    WidgetCommon.SaveWeatherConfig(new HudWeatherConfig { Mode = "manual", City = cName, Lat = cLat, Lon = cLon });
                    if (onCityChanged != null) onCityChanged();
                    dlg.Close();
                };
                wp.Children.Add(b);
            }

            Action doSearch = delegate {
                string q = (txtSearch.Text ?? "").Trim();
                if (string.IsNullOrEmpty(q)) return;
                btnSearch.IsEnabled = false;
                txtStatus.Text = "'" + q + "' 검색 중...";
                lstResults.Items.Clear();

                ThreadPool.QueueUserWorkItem(delegate {
                    List<HudWeatherConfig> found = new List<HudWeatherConfig>();
                    List<string> labels = new List<string>();
                    try {
                        ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12 | SecurityProtocolType.Tls11 | SecurityProtocolType.Tls;
                        JavaScriptSerializer js = new JavaScriptSerializer();

                        // 1차: OpenStreetMap Nominatim (대한민국 전국 시/군/구/읍/면/동 완벽 지원)
                        try {
                            using (WebClient wc = new WebClient()) {
                                wc.Encoding = Encoding.UTF8;
                                wc.Headers.Add("User-Agent", "Win11_Optimizer_Pro/8.1 (desktop-weather-widget)");
                                wc.Headers.Add("Accept-Language", "ko-KR,ko;q=0.9");
                                string nomUrl = "https://nominatim.openstreetmap.org/search?format=json&addressdetails=1&countrycodes=kr&limit=10&q=" + Uri.EscapeDataString(q);
                                string raw = wc.DownloadString(nomUrl);
                                System.Collections.IList arr = js.DeserializeObject(raw) as System.Collections.IList;
                                if (arr != null) {
                                    foreach (object obj in arr) {
                                        Dictionary<string, object> r = obj as Dictionary<string, object>;
                                        if (r == null || !r.ContainsKey("lat") || !r.ContainsKey("lon")) continue;
                                        double lat = Convert.ToDouble(r["lat"], CultureInfo.InvariantCulture);
                                        double lon = Convert.ToDouble(r["lon"], CultureInfo.InvariantCulture);
                                        string disp = r.ContainsKey("display_name") ? Convert.ToString(r["display_name"]) : q;
                                        string shortName = r.ContainsKey("name") ? Convert.ToString(r["name"]) : q;
                                        if (string.IsNullOrWhiteSpace(shortName)) shortName = q;
                                        found.Add(new HudWeatherConfig { Mode = "manual", City = shortName, Lat = lat, Lon = lon });
                                        labels.Add(string.Format("📍 {0}  ({1})", shortName, disp));
                                    }
                                }
                            }
                        } catch {}

                        // 2차 폴백: Open-Meteo Geocoding (해외 도시 또는 Nominatim 결과 없을 때)
                        if (found.Count == 0) {
                            try {
                                using (WebClient wc = new WebClient()) {
                                    wc.Encoding = Encoding.UTF8;
                                    wc.Headers.Add("User-Agent", "Win11_Optimizer_Pro/8.1");
                                    string omUrl = "https://geocoding-api.open-meteo.com/v1/search?name=" + Uri.EscapeDataString(q) + "&count=10&language=ko";
                                    string raw = wc.DownloadString(omUrl);
                                    Dictionary<string, object> root = js.Deserialize<Dictionary<string, object>>(raw);
                                    if (root != null && root.ContainsKey("results")) {
                                        System.Collections.IList arr = root["results"] as System.Collections.IList;
                                        if (arr != null) {
                                            foreach (object obj in arr) {
                                                Dictionary<string, object> r = obj as Dictionary<string, object>;
                                                if (r == null || !r.ContainsKey("latitude") || !r.ContainsKey("longitude")) continue;
                                                string nm = Convert.ToString(r["name"]);
                                                string admin = r.ContainsKey("admin1") ? Convert.ToString(r["admin1"]) : "";
                                                string ctry = r.ContainsKey("country") ? Convert.ToString(r["country"]) : "";
                                                found.Add(new HudWeatherConfig {
                                                    Mode = "manual",
                                                    City = nm,
                                                    Lat = Convert.ToDouble(r["latitude"], CultureInfo.InvariantCulture),
                                                    Lon = Convert.ToDouble(r["longitude"], CultureInfo.InvariantCulture)
                                                });
                                                labels.Add(string.Format("🌍 {0}  ({1} {2})", nm, ctry, admin).Trim());
                                            }
                                        }
                                    }
                                }
                            } catch {}
                        }
                    } catch {}

                    dlg.Dispatcher.BeginInvoke(new Action(delegate {
                        btnSearch.IsEnabled = true;
                        lstResults.Items.Clear();
                        if (found.Count == 0) {
                            lstResults.Visibility = Visibility.Collapsed;
                            txtStatus.Text = "'" + q + "' 검색 결과가 없습니다. 다른 지명으로 입력해 보세요.";
                        } else {
                            for (int k = 0; k < found.Count; k++) {
                                lstResults.Items.Add(new ListBoxItem { Content = labels[k], Tag = found[k] });
                            }
                            lstResults.Visibility = Visibility.Visible;
                            txtStatus.Text = string.Format("총 {0}개 지역 검색됨 — 아래 항목을 클릭하면 즉시 적용됩니다.", found.Count);
                        }
                    }));
                });
            };

            btnSearch.Click += delegate { doSearch(); };
            txtSearch.KeyDown += delegate(object s, KeyEventArgs e) {
                if (e.Key == Key.Enter) { doSearch(); e.Handled = true; }
            };
            lstResults.SelectionChanged += delegate {
                ListBoxItem lbi = lstResults.SelectedItem as ListBoxItem;
                if (lbi != null && lbi.Tag is HudWeatherConfig) {
                    WidgetCommon.SaveWeatherConfig((HudWeatherConfig)lbi.Tag);
                    if (onCityChanged != null) onCityChanged();
                    dlg.Close();
                }
            };

            btnAuto.Click += delegate {
                WidgetCommon.SaveWeatherConfig(new HudWeatherConfig { Mode = "auto", City = "" });
                if (onCityChanged != null) onCityChanged();
                dlg.Close();
            };

            dlg.ShowDialog();
        }

        private void ToggleMiniCalendar() {
            if (_calWin != null && _calWin.IsVisible) {
                _calWin.Close();
                _calWin = null;
                return;
            }

            DateTime viewMonth = new DateTime(DateTime.Today.Year, DateTime.Today.Month, 1);
            string xaml = @"
<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
        xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
        Title=""Mini Calendar"" Width=""264"" SizeToContent=""Height""
        WindowStartupLocation=""Manual"" Left=""-32000"" Top=""-32000""
        WindowStyle=""None"" AllowsTransparency=""True"" Background=""Transparent""
        Topmost=""True"" ShowInTaskbar=""False"" ResizeMode=""NoResize""
        FontFamily=""Malgun Gothic"">
    <Border CornerRadius=""14"" Background=""#F20F172A"" BorderBrush=""#6638BDF8"" BorderThickness=""1.2"" Padding=""12,10"">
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

            _calWin = (Window)XamlReader.Parse(xaml);
            TextBlock txtMonth = (TextBlock)_calWin.FindName("TxtCalMonth");
            TextBlock txtFooter = (TextBlock)_calWin.FindName("TxtCalFooter");
            System.Windows.Controls.Primitives.UniformGrid ug = (System.Windows.Controls.Primitives.UniformGrid)_calWin.FindName("UgCalDays");
            Button btnPrev = (Button)_calWin.FindName("BtnCalPrev");
            Button btnNext = (Button)_calWin.FindName("BtnCalNext");
            Button btnToday = (Button)_calWin.FindName("BtnCalToday");

            Action renderCal = delegate {
                txtMonth.Text = string.Format("{0:yyyy}년 {0:M}월", viewMonth);
                ug.Children.Clear();
                string[] hdrs = new string[] { "일", "월", "화", "수", "목", "금", "토" };
                for (int i = 0; i < 7; i++) {
                    TextBlock h = new TextBlock();
                    h.Text = hdrs[i];
                    h.FontSize = 10.5;
                    h.FontWeight = FontWeights.Bold;
                    h.HorizontalAlignment = HorizontalAlignment.Center;
                    h.Margin = new Thickness(0, 0, 0, 5);
                    h.Foreground = WidgetCommon.GetBrush(i == 0 ? "#F87171" : (i == 6 ? "#60A5FA" : "#94A3B8"));
                    ug.Children.Add(h);
                }
                int startDow = (int)viewMonth.DayOfWeek;
                int daysInMonth = DateTime.DaysInMonth(viewMonth.Year, viewMonth.Month);
                for (int i = 0; i < startDow; i++) ug.Children.Add(new Border());
                DateTime today = DateTime.Today;
                for (int d = 1; d <= daysInMonth; d++) {
                    DateTime dt = new DateTime(viewMonth.Year, viewMonth.Month, d);
                    bool isToday = (dt == today);
                    Border cell = new Border();
                    cell.CornerRadius = new CornerRadius(6);
                    cell.Margin = new Thickness(1);
                    cell.Padding = new Thickness(0, 4, 0, 4);
                    cell.Background = WidgetCommon.GetBrush(isToday ? "#0284C7" : "#00000000");
                    TextBlock tb = new TextBlock();
                    tb.Text = d.ToString();
                    tb.FontSize = 11.5;
                    tb.FontWeight = isToday ? FontWeights.Bold : FontWeights.Normal;
                    tb.HorizontalAlignment = HorizontalAlignment.Center;
                    tb.Foreground = WidgetCommon.GetBrush(isToday ? "#FFFFFF" : (dt.DayOfWeek == DayOfWeek.Sunday ? "#FCA5A5" : (dt.DayOfWeek == DayOfWeek.Saturday ? "#93C5FD" : "#E2E8F0")));
                    cell.Child = tb;
                    ug.Children.Add(cell);
                }
                if (txtFooter != null) {
                    System.Globalization.Calendar cal = CultureInfo.InvariantCulture.Calendar;
                    int weekNum = cal.GetWeekOfYear(today, CalendarWeekRule.FirstDay, DayOfWeek.Sunday);
                    txtFooter.Text = string.Format("오늘: {0:yyyy-MM-dd}  ·  {1}주차 ({2}일째)", today, weekNum, today.DayOfYear);
                }
            };

            btnPrev.Click += delegate { viewMonth = viewMonth.AddMonths(-1); renderCal(); };
            btnNext.Click += delegate { viewMonth = viewMonth.AddMonths(1); renderCal(); };
            btnToday.Click += delegate { viewMonth = new DateTime(DateTime.Today.Year, DateTime.Today.Month, 1); renderCal(); };

            _calWin.ContentRendered += delegate {
                try {
                    Rect wa = SystemParameters.WorkArea;
                    double left = _win.Left - _calWin.ActualWidth - 8;
                    if (left < wa.Left + 6) left = _win.Left + _win.ActualWidth + 8;
                    double top = Math.Max(wa.Top + 6, Math.Min(wa.Bottom - _calWin.ActualHeight - 6, _win.Top + 34));
                    _calWin.Left = left;
                    _calWin.Top = top;
                } catch {}
            };
            _calWin.Deactivated += delegate {
                try { if (_calWin != null) _calWin.Close(); } catch {}
            };
            _calWin.Closed += delegate { _calWin = null; };

            renderCal();
            _calWin.Show();
            _calWin.Activate();
        }
    }
}
