# ==============================================================================
# 8. 데스크톱 위젯 모듈 (실시간 HUD 모니터 · macOS 앱 독 · 다중 창 스위처)
#    - src/02_Core_Engine.ps1에서 분리된 독립 위젯 모듈
# ==============================================================================

# ==============================================================================
# 반투명 실시간 시스템 모니터 오버레이 (HUD 위젯) + Windows 로그인 자동 시작
# ==============================================================================
$SyncHash.HudWindow = $null
$SyncHash.HudTimer  = $null

function Test-AutoHudScheduled {
    try {
        # Get-ScheduledTask(CIM/WMI) 호출 지연(0.5~2초) 제거: TaskCache 레지스트리/Tasks 파일 직접 조회 (< 0.1ms)
        if (Test-Path -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Win11_Optimizer_AutoHud") { return $true }
        if (Test-Path -LiteralPath "$env:SystemRoot\System32\Tasks\Win11_Optimizer_AutoHud") { return $true }
        return $false
    } catch { return $false }
}

function Set-AutoHudStartup([bool]$Enable) {
    $taskName = "Win11_Optimizer_AutoHud"
    if ($Enable) {
        $curProc = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        if ($curProc -match 'Win11_Optimizer_Pro\.exe$') {
            $action = New-ScheduledTaskAction -Execute $curProc -Argument "-HudOnly" -WorkingDirectory (Split-Path -Path $curProc -Parent)
        } else {
            $guiPs1 = Join-Path $ScriptDir "Win11_Optimizer_GUI.ps1"
            $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$guiPs1`" -HudOnly" -WorkingDirectory $ScriptDir
        }
        $trigger   = New-ScheduledTaskTrigger -AtLogOn
        $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
        $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description "Windows 로그인 시 Win11_Optimizer_Pro 실시간 반투명 HUD 자동 실행" -Force -ErrorAction Stop | Out-Null
        return $true
    } else {
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
        return $false
    }
}

$SyncHash.NativeWidgetsConfigured = $false
function Ensure-NativeWidgetsBridge {
    if (-not ([System.Management.Automation.PSTypeName]'Win11OptimizerPro.NativeWidgetHost').Type) { return $false }
    if (-not $SyncHash.NativeWidgetsConfigured) {
        $SyncHash.NativeWidgetsConfigured = $true
        $openMainCb = [Action]{
            try { Open-MainWindowOrRelaunch -SyncRef $SyncHash -BaseDir $ScriptDir -ForceRelaunch $false } catch {}
        }
        $stateCb = [Action]{
            try {
                if ($null -ne $SyncHash.BtnToggleHud -and (-not $SyncHash.MainWindowClosed)) {
                    $SyncHash.BtnToggleHud.Content = if ([Win11OptimizerPro.NativeWidgetHost]::IsHudVisible) { "HUD 끄기" } else { "HUD 모니터" }
                }
                if ($null -ne $SyncHash.BtnToggleDock -and (-not $SyncHash.MainWindowClosed)) {
                    $SyncHash.BtnToggleDock.Content = if ([Win11OptimizerPro.NativeWidgetHost]::IsDockVisible) { "독 끄기" } else { "앱 독" }
                }
                if (($SyncHash.MainWindowClosed -or $SyncHash.MainWindowHiddenForWidgets) -and (-not [Win11OptimizerPro.NativeWidgetHost]::AnyWidgetVisible)) {
                    try { [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() } catch {}
                }
            } catch {}
        }
        [Win11OptimizerPro.NativeWidgetHost]::ConfigureCallbacks($openMainCb, $stateCb)
    }
    return $true
}

function Toggle-SystemHudOverlay {
    param([switch]$ModalMode)
    if (-not $ModalMode -and (Ensure-NativeWidgetsBridge)) {
        $opened = [Win11OptimizerPro.NativeWidgetHost]::ToggleHud()
        if ($opened) {
            Write-UiLog "[HUD 모니터] 순수 C# 네이티브 LIVE HUD 위젯을 실행했습니다."
        } else {
            Write-UiLog "[HUD 모니터] LIVE HUD 위젯을 닫았습니다."
        }
        return
    }
    if (-not $ModalMode -and $null -ne $SyncHash.HudWindow -and $SyncHash.HudWindow.IsVisible) {
        try { if ($null -ne $SyncHash.HudTimer) { $SyncHash.HudTimer.Stop() } } catch {}
        try { $SyncHash.HudWindow.Close() } catch {}
        $SyncHash.HudWindow = $null
        $SyncHash.HudTimer  = $null
        if ($null -ne $SyncHash.BtnToggleHud) { $SyncHash.BtnToggleHud.Content = "HUD 모니터" }
        Write-UiLog "[HUD 모니터] 반투명 시스템 모니터 오버레이를 닫았습니다."
        return
    }

    [xml]$hudXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="System HUD"
        Width="276" SizeToContent="Height"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize" Opacity="0.84"
        FontFamily="Malgun Gothic">
    <Border x:Name="HudRootBorder" Background="#E60F172A" BorderBrush="#8838BDF8" BorderThickness="1.2" CornerRadius="10" Padding="12,10">
        <StackPanel>
            <!-- 상단 타이틀 & 투명도/고정/닫기 바 (드래그 이동 가능) -->
            <Grid Margin="0,0,0,8">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                    <Ellipse Width="7" Height="7" Fill="#38BDF8" Margin="0,0,6,0" VerticalAlignment="Center"/>
                    <TextBlock x:Name="TxtHudTitle" Text="실시간 HUD" Foreground="#F8FAFC" FontSize="11.5" FontWeight="Bold" VerticalAlignment="Center"/>
                </StackPanel>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button x:Name="BtnHudOpDown" Content="−" Width="18" Height="20" Margin="0,0,2,0"
                            Background="#1E293B" Foreground="#CBD5E1" BorderBrush="#334155" BorderThickness="1" FontSize="11" FontWeight="Bold" ToolTip="더 투명하게"/>
                    <Button x:Name="BtnHudOpUp" Content="+" Width="18" Height="20" Margin="0,0,3,0"
                            Background="#1E293B" Foreground="#CBD5E1" BorderBrush="#334155" BorderThickness="1" FontSize="11" FontWeight="Bold" ToolTip="더 선명하게"/>
                    <Button x:Name="BtnHudCollapse" Content="▲" Width="20" Height="20" Margin="0,0,3,0"
                            Background="#1E293B" Foreground="#38BDF8" BorderBrush="#334155" BorderThickness="1" FontSize="9.5" FontWeight="Bold" ToolTip="시스템 지표 접기/펴기 (날짜·날씨 미니 모드)"/>
                    <Button x:Name="BtnHudGhost" Content="투과" Width="30" Height="20" Margin="0,0,2,0"
                            Background="#334155" Foreground="#E2E8F0" BorderThickness="0" FontSize="9.5" FontWeight="Bold" ToolTip="클릭 통과 오버레이 모드 (게임/작업 중 뒤쪽 창 클릭 · Ctrl+Alt+H로 해제)"/>
                    <Button x:Name="BtnHudPin" Content="고정" Width="32" Height="20" Margin="0,0,2,0"
                            Background="#475569" Foreground="White" BorderThickness="0" FontSize="9.5" FontWeight="Bold" ToolTip="현재 위치에 HUD 고정(드래그 잠금 + 항상 위) 켜기/끄기"/>
                    <Button x:Name="BtnHudClose" Content="✕" Width="19" Height="20"
                            Background="#991B1B" Foreground="White" BorderThickness="0" FontSize="10" FontWeight="Bold" ToolTip="HUD 닫기"/>
                </StackPanel>
            </Grid>

            <!-- 현재 날짜 및 시간 (초 단위 · 클릭 시 달력 팝업) -->
            <Border x:Name="BdrHudClock" Background="#801E293B" BorderBrush="#334155" BorderThickness="1" CornerRadius="6" Padding="8,6" Margin="0,0,0,6"
                    Cursor="Hand" ToolTip="클릭하여 미니 달력 열기 / 닫기">
                <StackPanel HorizontalAlignment="Center">
                    <TextBlock x:Name="TxtHudDate" Text="0000-00-00 (-)" Foreground="#CBD5E1" FontSize="13.5" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,0,0,1"/>
                    <TextBlock x:Name="TxtHudTime" Text="00:00:00" Foreground="#F8FAFC" FontSize="26" FontWeight="Bold" FontFamily="Consolas, Malgun Gothic" HorizontalAlignment="Center"/>
                </StackPanel>
            </Border>

            <!-- 현재 지역 날씨 및 온도 -->
            <Border x:Name="BdrHudWeather" Background="#801E293B" BorderBrush="#334155" BorderThickness="1" CornerRadius="6" Padding="8,5" Margin="0,0,0,8">
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock x:Name="TxtHudWeatherIcon" Text="🌤️" FontSize="15" VerticalAlignment="Center" Margin="0,0,5,0"/>
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock x:Name="TxtHudWeatherLoc" Text="위치 확인 중..." Foreground="#E2E8F0" FontSize="10.5" FontWeight="Bold" TextTrimming="CharacterEllipsis" MaxWidth="112"/>
                            <TextBlock x:Name="TxtHudWeatherDesc" Text="날씨 불러오는 중..." Foreground="#94A3B8" FontSize="9.5" TextTrimming="CharacterEllipsis" MaxWidth="112"/>
                        </StackPanel>
                    </StackPanel>
                    <TextBlock x:Name="TxtHudTemp" Grid.Column="1" Text="--°C" Foreground="#FDE047" FontSize="16" FontWeight="Bold" FontFamily="Consolas, Malgun Gothic" VerticalAlignment="Center" Margin="4,0,4,0"/>
                    <Button x:Name="BtnHudWeatherLoc" Grid.Column="2" Content="📍" Width="19" Height="19" Margin="0,0,2,0"
                            Background="#1E293B" Foreground="#38BDF8" BorderBrush="#334155" BorderThickness="1" FontSize="9.5" VerticalAlignment="Center"
                            ToolTip="지역 직접 지정 (도시/구 검색 · 자동 감지 전환)"/>
                    <Button x:Name="BtnHudWeatherRefresh" Grid.Column="3" Content="↻" Width="19" Height="19"
                            Background="#1E293B" Foreground="#94A3B8" BorderBrush="#334155" BorderThickness="1" FontSize="10.5" FontWeight="Bold" VerticalAlignment="Center"
                            ToolTip="현재 지역 날씨 새로고침 (15분마다 자동 갱신)"/>
                </Grid>
            </Border>

            <!-- 접기/펴기 가능한 시스템 지표 & 하단 바 영역 -->
            <StackPanel x:Name="PnlHudDetails">
            <!-- CPU -->
            <Grid Margin="0,0,0,2">
                <TextBlock Text="CPU 사용률" Foreground="#94A3B8" FontSize="11" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtHudCpu" Text="측정 중..." HorizontalAlignment="Right" Foreground="#38BDF8" FontSize="11.5" FontWeight="Bold"/>
            </Grid>
            <ProgressBar x:Name="PrgHudCpu" Height="6" Minimum="0" Maximum="100" Value="0" Background="#1E293B" Foreground="#38BDF8" BorderThickness="0" Margin="0,0,0,7"/>

            <!-- GPU 사용률 및 온도 -->
            <Grid Margin="0,0,0,2">
                <TextBlock Text="GPU 사용률 / 온도" Foreground="#94A3B8" FontSize="11" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtHudGpu" Text="측정 중..." HorizontalAlignment="Right" Foreground="#A78BFA" FontSize="11" FontWeight="Bold"/>
            </Grid>
            <ProgressBar x:Name="PrgHudGpu" Height="6" Minimum="0" Maximum="100" Value="0" Background="#1E293B" Foreground="#A78BFA" BorderThickness="0" Margin="0,0,0,7"/>

            <!-- RAM + 미니 정리 버튼 -->
            <Grid Margin="0,0,0,2">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock Grid.Column="0" Text="메모리 (RAM)" Foreground="#94A3B8" FontSize="11" FontWeight="SemiBold" VerticalAlignment="Center"/>
                <TextBlock x:Name="TxtHudRam" Grid.Column="1" Text="측정 중..." HorizontalAlignment="Right" Foreground="#34D399" FontSize="11" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,6,0"/>
                <Button x:Name="BtnHudTrimRam" Grid.Column="2" Content="정리" Width="32" Height="17"
                        Background="#065F46" Foreground="#A7F3D0" BorderThickness="0" FontSize="9.5" FontWeight="Bold" ToolTip="RAM 워킹셋 즉시 정리"/>
            </Grid>
            <ProgressBar x:Name="PrgHudRam" Height="6" Minimum="0" Maximum="100" Value="0" Background="#1E293B" Foreground="#34D399" BorderThickness="0" Margin="0,0,0,8"/>

            <!-- OS 드라이브 -->
            <Grid Margin="0,0,0,2">
                <TextBlock x:Name="TxtHudDriveLabel" Text="C: 드라이브" Foreground="#94A3B8" FontSize="11" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtHudDrive" Text="측정 중..." HorizontalAlignment="Right" Foreground="#FBBF24" FontSize="11" FontWeight="Bold"/>
            </Grid>
            <ProgressBar x:Name="PrgHudDrive" Height="6" Minimum="0" Maximum="100" Value="0" Background="#1E293B" Foreground="#FBBF24" BorderThickness="0" Margin="0,0,0,8"/>

            <!-- 실시간 네트워크 속도 & 듀얼 스파크라인 그래프 -->
            <Grid Margin="0,0,0,3">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="네트워크" Foreground="#94A3B8" FontSize="11" FontWeight="SemiBold"/>
                    <TextBlock Text=" (↓" Foreground="#38BDF8" FontSize="10" FontWeight="Bold"/>
                    <TextBlock Text="·" Foreground="#64748B" FontSize="10"/>
                    <TextBlock Text="↑)" Foreground="#F472B6" FontSize="10" FontWeight="Bold"/>
                </StackPanel>
                <TextBlock x:Name="TxtHudNet" Text="↓ 0.0 KB/s  ↑ 0.0 KB/s" HorizontalAlignment="Right" Foreground="#E2E8F0" FontSize="10.5" FontWeight="Bold"/>
            </Grid>
            <Border Background="#801E293B" BorderBrush="#334155" BorderThickness="1" CornerRadius="6" Padding="4,3" Margin="0,0,0,8">
                <Grid>
                    <Canvas x:Name="CvsHudNetGraph" Width="242" Height="38" ClipToBounds="True">
                        <Line X1="0" Y1="13" X2="242" Y2="13" Stroke="#334155" StrokeThickness="0.7" StrokeDashArray="2 3"/>
                        <Line X1="0" Y1="26" X2="242" Y2="26" Stroke="#334155" StrokeThickness="0.7" StrokeDashArray="2 3"/>
                        <Polyline x:Name="PlHudNetTx" Stroke="#F472B6" StrokeThickness="1.3" StrokeLineJoin="Round"/>
                        <Polyline x:Name="PlHudNetRx" Stroke="#38BDF8" StrokeThickness="1.7" StrokeLineJoin="Round"/>
                    </Canvas>
                    <TextBlock x:Name="TxtHudNetScale" Text="100 KB/s" HorizontalAlignment="Right" VerticalAlignment="Top" Foreground="#64748B" FontSize="8.5" FontWeight="SemiBold" Margin="0,-1,2,0"/>
                </Grid>
            </Border>

            <!-- 하단 요약 (프로세스 수 · 가동 시간 · 투명도) -->
            <Border Background="#991E293B" CornerRadius="6" Padding="8,5" Margin="0,0,0,6">
                <Grid>
                    <TextBlock x:Name="TxtHudMeta" Text="프로세스: -  |  가동: -" Foreground="#CBD5E1" FontSize="10.5"/>
                    <TextBlock x:Name="TxtHudOpacity" Text="84%" HorizontalAlignment="Right" Foreground="#64748B" FontSize="10" FontWeight="Bold"/>
                </Grid>
            </Border>

            <!-- 하단 시작 자동실행 등록 & 메인 앱 열기 바 -->
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <Button x:Name="BtnHudAutoStart" Grid.Column="0" Content="시작 시 HUD 자동실행: OFF" Height="22" Margin="0,0,5,0"
                        Background="#1E293B" Foreground="#94A3B8" BorderBrush="#334155" BorderThickness="1" FontSize="10" FontWeight="Bold"
                        ToolTip="Windows 로그인 시 UAC 팝업 없이 반투명 HUD만 자동으로 띄우도록 작업 스케줄러에 등록/해제합니다."/>
                <Button x:Name="BtnHudOpenMain" Grid.Column="1" Content="메인 열기" Width="56" Height="22"
                        Background="#1E3A8A" Foreground="#BFDBFE" BorderBrush="#2563EB" BorderThickness="1" FontSize="10" FontWeight="Bold"
                        ToolTip="Win11_Optimizer_Pro 전체 설정 창을 엽니다."/>
            </Grid>
            </StackPanel>
        </StackPanel>
    </Border>
</Window>
"@

    $hudRdr = New-Object System.Xml.XmlNodeReader $hudXaml
    $hudWin = [Windows.Markup.XamlReader]::Load($hudRdr)

    try {
        $wa = [System.Windows.SystemParameters]::WorkArea
        $hudWin.Left = [Math]::Max($wa.Left + 8, $wa.Right - $hudWin.Width - 18)
        $hudWin.Top  = $wa.Top + 18
    } catch {}

    $weatherState = [hashtable]::Synchronized(@{
        Fetching     = $false
        Dirty        = $false
        Icon         = "🌤️"
        Loc          = "위치 확인 중..."
        Desc         = "날씨 불러오는 중..."
        TempText     = "--°C"
        TempVal      = [double]::NaN
        LastFetchUtc = [DateTime]::MinValue
        ConfigPath   = (Join-Path $ScriptDir "hud_weather.json")
        Ps           = $null
        Handle       = $null
    })

    $gpuState = [hashtable]::Synchronized(@{
        Fetching     = $false
        Dirty        = $false
        UsagePct     = -1
        TempC        = -1
        Text         = "감지 중..."
        LastFetchUtc = [DateTime]::MinValue
        Ps           = $null
        Handle       = $null
    })

    $ctx = @{
        Win               = $hudWin
        TxtTitle          = $hudWin.FindName("TxtHudTitle")
        BtnCollapse       = $hudWin.FindName("BtnHudCollapse")
        BdrWeather        = $hudWin.FindName("BdrHudWeather")
        PnlDetails        = $hudWin.FindName("PnlHudDetails")
        IsCollapsed       = $false
        HudCfgPath        = (Join-Path $ScriptDir "hud_settings.json")
        BtnGhost          = $hudWin.FindName("BtnHudGhost")
        BdrClock          = $hudWin.FindName("BdrHudClock")
        CalWin            = $null
        IsClickThrough    = $false
        TxtDate           = $hudWin.FindName("TxtHudDate")
        TxtTime           = $hudWin.FindName("TxtHudTime")
        TxtWeatherIcon    = $hudWin.FindName("TxtHudWeatherIcon")
        TxtWeatherLoc     = $hudWin.FindName("TxtHudWeatherLoc")
        TxtWeatherDesc    = $hudWin.FindName("TxtHudWeatherDesc")
        TxtTemp           = $hudWin.FindName("TxtHudTemp")
        BtnWeatherLoc     = $hudWin.FindName("BtnHudWeatherLoc")
        BtnWeatherRefresh = $hudWin.FindName("BtnHudWeatherRefresh")
        WeatherState      = $weatherState
        GpuState          = $gpuState
        TickCount         = 0
        TxtCpu            = $hudWin.FindName("TxtHudCpu")
        PrgCpu            = $hudWin.FindName("PrgHudCpu")
        TxtGpu            = $hudWin.FindName("TxtHudGpu")
        PrgGpu            = $hudWin.FindName("PrgHudGpu")
        TxtRam     = $hudWin.FindName("TxtHudRam")
        PrgRam     = $hudWin.FindName("PrgHudRam")
        TxtDrvLbl  = $hudWin.FindName("TxtHudDriveLabel")
        TxtDrv       = $hudWin.FindName("TxtHudDrive")
        PrgDrv       = $hudWin.FindName("PrgHudDrive")
        TxtNet       = $hudWin.FindName("TxtHudNet")
        TxtNetScale  = $hudWin.FindName("TxtHudNetScale")
        PlNetRx      = $hudWin.FindName("PlHudNetRx")
        PlNetTx      = $hudWin.FindName("PlHudNetTx")
        NetRxHist    = (New-Object System.Collections.ArrayList)
        NetTxHist    = (New-Object System.Collections.ArrayList)
        NetPrevRx    = [long]-1
        NetPrevTx    = [long]-1
        NetPrevTime  = [DateTime]::UtcNow
        TxtMeta      = $hudWin.FindName("TxtHudMeta")
        TxtOp      = $hudWin.FindName("TxtHudOpacity")
        BtnOpDown  = $hudWin.FindName("BtnHudOpDown")
        BtnOpUp    = $hudWin.FindName("BtnHudOpUp")
        BtnPin     = $hudWin.FindName("BtnHudPin")
        BtnClose     = $hudWin.FindName("BtnHudClose")
        BtnTrimRam   = $hudWin.FindName("BtnHudTrimRam")
        BtnAutoStart = $hudWin.FindName("BtnHudAutoStart")
        BtnOpenMain  = $hudWin.FindName("BtnHudOpenMain")
        SyncHash     = $SyncHash
        ScriptDir    = $ScriptDir
        ModalMode    = [bool]$ModalMode
        IsLocked     = $false
        RootBorder   = $hudWin.FindName("HudRootBorder")
    }
    $hudWin.Tag            = $ctx
    $ctx.BtnOpDown.Tag     = $ctx
    $ctx.BtnOpUp.Tag       = $ctx
    $ctx.BtnPin.Tag        = $ctx
    $ctx.BtnClose.Tag      = $ctx
    $ctx.BtnTrimRam.Tag    = $ctx
    $ctx.BtnAutoStart.Tag  = $ctx
    $ctx.BtnOpenMain.Tag   = $ctx
    $ctx.BtnWeatherLoc.Tag = $ctx
    $ctx.BtnWeatherRefresh.Tag = $ctx
    $ctx.BtnGhost.Tag      = $ctx
    $ctx.BdrClock.Tag      = $ctx
    $ctx.BtnCollapse.Tag   = $ctx

    # HUD 날짜/날씨 외 나머지 영역 접기/펴기 (hud_settings.json 영구 저장 + 화면 이탈 방지 자동 위치 보정)
    $applyHudCollapse = {
        param($c, [bool]$collapsed, [bool]$save = $true)
        if ($null -eq $c) { return }
        $beforeRect = $null
        try {
            if ($null -ne $c.Win -and $c.Win.IsVisible) {
                $hBefore = (New-Object System.Windows.Interop.WindowInteropHelper($c.Win)).Handle.ToInt64()
                if ($hBefore -ne 0) { $beforeRect = [SystemToolsHelper]::GetWindowPhysicalRect($hBefore) }
            }
        } catch {}

        $c.IsCollapsed = $collapsed
        if ($null -ne $c.PnlDetails) {
            $c.PnlDetails.Visibility = if ($collapsed) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
        }
        if ($null -ne $c.BdrWeather) {
            $c.BdrWeather.Margin = if ($collapsed) { New-Object System.Windows.Thickness(0, 0, 0, 0) } else { New-Object System.Windows.Thickness(0, 0, 0, 8) }
        }
        if ($null -ne $c.BtnCollapse) {
            $c.BtnCollapse.Content = if ($collapsed) { "▼" } else { "▲" }
            $c.BtnCollapse.ToolTip = if ($collapsed) { "시스템 지표 펼치기 (CPU/GPU/RAM/네트워크)" } else { "시스템 지표 접기 (날짜·날씨 미니 모드)" }
        }
        if ($save -and (-not [string]::IsNullOrWhiteSpace([string]$c.HudCfgPath))) {
            try {
                $j = ([PSCustomObject]@{ Collapsed = $collapsed } | ConvertTo-Json -Compress)
                [System.IO.File]::WriteAllText($c.HudCfgPath, $j, (New-Object System.Text.UTF8Encoding($false)))
            } catch {}
        }
        if (-not $collapsed -and $null -ne $c.UpdateFn) {
            try { & $c.UpdateFn $c $true } catch {}
        }
        try {
            if ($null -ne $c.Win -and $c.Win.IsVisible) {
                $c.Win.UpdateLayout()
                $hNow = (New-Object System.Windows.Interop.WindowInteropHelper($c.Win)).Handle.ToInt64()
                if ($hNow -ne 0) {
                    $curRect = [SystemToolsHelper]::GetWindowPhysicalRect($hNow)
                    if ($null -ne $curRect -and $curRect.Length -eq 4) {
                        $physW = $curRect[2] - $curRect[0]
                        $physH = $curRect[3] - $curRect[1]
                        $cx = if ($null -ne $beforeRect -and $beforeRect.Length -eq 4) { [int](($beforeRect[0] + $beforeRect[2]) / 2) } else { [int](($curRect[0] + $curRect[2]) / 2) }
                        $cy = if ($null -ne $beforeRect -and $beforeRect.Length -eq 4) { [int](($beforeRect[1] + $beforeRect[3]) / 2) } else { [int](($curRect[1] + $curRect[3]) / 2) }
                        $scr = [System.Windows.Forms.Screen]::FromPoint((New-Object System.Drawing.Point($cx, $cy)))
                        $area = $scr.WorkingArea
                        $tx = $curRect[0]
                        $ty = $curRect[1]
                        if (-not $collapsed) {
                            if (($ty + $physH) -gt ($area.Bottom - 6)) {
                                $anchorB = if ($null -ne $beforeRect -and $beforeRect.Length -eq 4) { [Math]::Min($beforeRect[3], $area.Bottom - 6) } else { $area.Bottom - 6 }
                                $c.ExpandedUpward = $true
                                $c.AnchorBottomPx = $anchorB
                                $ty = [Math]::Max($area.Top + 6, $anchorB - $physH)
                            } else {
                                $c.ExpandedUpward = $false
                            }
                        } elseif ($c.ExpandedUpward -and $c.AnchorBottomPx -gt 0) {
                            $ty = [Math]::Max($area.Top + 6, [Math]::Min($area.Bottom - $physH - 6, $c.AnchorBottomPx - $physH))
                            $c.ExpandedUpward = $false
                        }
                        $tx = [Math]::Max($area.Left + 6, [Math]::Min($area.Right - $physW - 6, $tx))
                        $ty = [Math]::Max($area.Top + 6, [Math]::Min($area.Bottom - $physH - 6, $ty))
                        if ($tx -ne $curRect[0] -or $ty -ne $curRect[1]) {
                            [void][SystemToolsHelper]::MoveWindowPhysical($hNow, $tx, $ty)
                        }
                    }
                }
            }
        } catch {}
    }
    $ctx.ApplyCollapseFn = $applyHudCollapse
    $ctx.BtnCollapse.Add_Click({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c -and $null -ne $c.ApplyCollapseFn) {
            & $c.ApplyCollapseFn $c (-not $c.IsCollapsed) $true
        }
    })
    try {
        if (Test-Path -LiteralPath $ctx.HudCfgPath) {
            $hcRaw = [System.IO.File]::ReadAllText($ctx.HudCfgPath, [System.Text.Encoding]::UTF8)
            if (-not [string]::IsNullOrWhiteSpace($hcRaw)) {
                $hcObj = $hcRaw | ConvertFrom-Json
                if ($null -ne $hcObj -and $hcObj.Collapsed) {
                    & $applyHudCollapse $ctx $true $false
                }
            }
        }
    } catch {}

    # HUD 시계 클릭 시 다크 글래스 미니 달력 팝업 토글 (PreviewMouseLeftButtonDown + Handled로 DragMove 충돌 방지)
    $ctx.BdrClock.Add_MouseEnter({ param($s, $e); $s.BorderBrush = (Get-FrozenBrush "#38BDF8") })
    $ctx.BdrClock.Add_MouseLeave({ param($s, $e); $s.BorderBrush = (Get-FrozenBrush "#334155") })
    $ctx.BdrClock.Add_PreviewMouseLeftButtonDown({
        param($s, $e)
        $e.Handled = $true
        $c = $s.Tag
        if ($null -eq $c) { return }
        if ($null -ne $c.CalWin -and $c.CalWin.IsVisible) {
            try { $c.CalWin.Close() } catch {}
            $c.CalWin = $null
            return
        }

        [xml]$calXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="HUD 달력"
        Width="296" SizeToContent="Height" WindowStartupLocation="Manual" Left="-32000" Top="-32000"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        FontFamily="Malgun Gothic">
    <Border Background="#F20F172A" BorderBrush="#8838BDF8" BorderThickness="1.3" CornerRadius="12" Padding="12,10" Margin="8">
        <Border.Effect>
            <DropShadowEffect Color="#000000" BlurRadius="20" ShadowDepth="5" Opacity="0.6"/>
        </Border.Effect>
        <StackPanel>
            <Grid Margin="0,0,0,8">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <Button x:Name="BtnCalPrev" Grid.Column="0" Content="◀" Width="24" Height="24"
                        Background="#1E293B" Foreground="#CBD5E1" BorderBrush="#334155" BorderThickness="1" FontSize="10" Cursor="Hand"/>
                <TextBlock x:Name="TxtCalMonth" Grid.Column="1" Text="2026년 12월" Foreground="#F8FAFC" FontSize="14" FontWeight="Bold"
                           HorizontalAlignment="Center" VerticalAlignment="Center"/>
                <Button x:Name="BtnCalNext" Grid.Column="2" Content="▶" Width="24" Height="24" Margin="0,0,4,0"
                        Background="#1E293B" Foreground="#CBD5E1" BorderBrush="#334155" BorderThickness="1" FontSize="10" Cursor="Hand"/>
                <Button x:Name="BtnCalToday" Grid.Column="3" Content="오늘" Height="24" Padding="7,0"
                        Background="#0369A1" Foreground="White" BorderThickness="0" FontSize="10.5" FontWeight="Bold" Cursor="Hand"/>
            </Grid>
            <UniformGrid Columns="7" Margin="0,0,0,4">
                <TextBlock Text="일" Foreground="#F87171" FontSize="11" FontWeight="Bold" HorizontalAlignment="Center"/>
                <TextBlock Text="월" Foreground="#94A3B8" FontSize="11" FontWeight="Bold" HorizontalAlignment="Center"/>
                <TextBlock Text="화" Foreground="#94A3B8" FontSize="11" FontWeight="Bold" HorizontalAlignment="Center"/>
                <TextBlock Text="수" Foreground="#94A3B8" FontSize="11" FontWeight="Bold" HorizontalAlignment="Center"/>
                <TextBlock Text="목" Foreground="#94A3B8" FontSize="11" FontWeight="Bold" HorizontalAlignment="Center"/>
                <TextBlock Text="금" Foreground="#94A3B8" FontSize="11" FontWeight="Bold" HorizontalAlignment="Center"/>
                <TextBlock Text="토" Foreground="#60A5FA" FontSize="11" FontWeight="Bold" HorizontalAlignment="Center"/>
            </UniformGrid>
            <UniformGrid x:Name="GridCalDays" Columns="7" Rows="6"/>
            <Border Height="1" Background="#334155" Margin="0,7,0,6"/>
            <TextBlock x:Name="TxtCalFooter" Text="" Foreground="#94A3B8" FontSize="10.5" HorizontalAlignment="Center"/>
        </StackPanel>
    </Border>
</Window>
"@
        $calRdr = New-Object System.Xml.XmlNodeReader $calXaml
        $calWin = [Windows.Markup.XamlReader]::Load($calRdr)

        $calCtx = @{
            Win      = $calWin
            HudCtx   = $c
            TxtMonth = $calWin.FindName("TxtCalMonth")
            GridDays = $calWin.FindName("GridCalDays")
            TxtFoot  = $calWin.FindName("TxtCalFooter")
            ViewDate = (Get-Date -Day 1).Date
        }
        $calWin.Tag = $calCtx
        $calWin.FindName("BtnCalPrev").Tag  = $calCtx
        $calWin.FindName("BtnCalNext").Tag  = $calCtx
        $calWin.FindName("BtnCalToday").Tag = $calCtx

        $renderCal = {
            param($cc)
            $today = [DateTime]::Today
            $vd = $cc.ViewDate
            $cc.TxtMonth.Text = ("{0}년 {1}월" -f $vd.Year, $vd.Month)
            $cc.GridDays.Children.Clear()

            $firstDow = [int]$vd.DayOfWeek
            $startDt  = $vd.AddDays(-$firstDow)
            for ($i = 0; $i -lt 42; $i++) {
                $d = $startDt.AddDays($i)
                $inCur = ($d.Month -eq $vd.Month)
                $isToday = ($d.Date -eq $today)

                $cell = New-Object System.Windows.Controls.Border
                $cell.Height = 28
                $cell.Margin = New-Object System.Windows.Thickness(1.5)
                $cell.CornerRadius = New-Object System.Windows.CornerRadius(6)
                if ($isToday) {
                    $cell.Background = (Get-FrozenBrush "#0284C7")
                    $cell.BorderBrush = (Get-FrozenBrush "#38BDF8")
                    $cell.BorderThickness = New-Object System.Windows.Thickness(1)
                } else {
                    $cell.Background = [System.Windows.Media.Brushes]::Transparent
                }

                $tb = New-Object System.Windows.Controls.TextBlock
                $tb.Text = [string]$d.Day
                $tb.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
                $tb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
                $tb.FontSize = 11.5
                if ($isToday) {
                    $tb.Foreground = [System.Windows.Media.Brushes]::White
                    $tb.FontWeight = [System.Windows.FontWeights]::Bold
                } elseif (-not $inCur) {
                    $tb.Foreground = (Get-FrozenBrush "#475569")
                } elseif ($d.DayOfWeek -eq [DayOfWeek]::Sunday) {
                    $tb.Foreground = (Get-FrozenBrush "#F87171")
                    $tb.FontWeight = [System.Windows.FontWeights]::SemiBold
                } elseif ($d.DayOfWeek -eq [DayOfWeek]::Saturday) {
                    $tb.Foreground = (Get-FrozenBrush "#60A5FA")
                    $tb.FontWeight = [System.Windows.FontWeights]::SemiBold
                } else {
                    $tb.Foreground = (Get-FrozenBrush "#E2E8F0")
                }
                $cell.Child = $tb
                [void]$cc.GridDays.Children.Add($cell)
            }
            $dowKor = @("일","월","화","수","목","금","토")[[int]$today.DayOfWeek]
            $wkNum = [System.Globalization.CultureInfo]::InvariantCulture.Calendar.GetWeekOfYear($today, [System.Globalization.CalendarWeekRule]::FirstFourDayWeek, [DayOfWeek]::Monday)
            $cc.TxtFoot.Text = ("오늘: {0}년 {1}월 {2}일 ({3})  ·  {4}주차" -f $today.Year, $today.Month, $today.Day, $dowKor, $wkNum)
        }
        $calCtx.RenderFn = $renderCal

        $calWin.FindName("BtnCalPrev").Add_Click({ param($bs, $be); $bs.Tag.ViewDate = $bs.Tag.ViewDate.AddMonths(-1); & $bs.Tag.RenderFn $bs.Tag })
        $calWin.FindName("BtnCalNext").Add_Click({ param($bs, $be); $bs.Tag.ViewDate = $bs.Tag.ViewDate.AddMonths(1);  & $bs.Tag.RenderFn $bs.Tag })
        $calWin.FindName("BtnCalToday").Add_Click({ param($bs, $be); $t = [DateTime]::Today; $bs.Tag.ViewDate = (New-Object DateTime($t.Year, $t.Month, 1)); & $bs.Tag.RenderFn $bs.Tag })
        $calWin.Add_KeyDown({ param($ws, $we); if ($we.Key -eq [System.Windows.Input.Key]::Escape) { $ws.Close() } })
        $calWin.Add_Deactivated({ param($ws, $we); try { $ws.Close() } catch {} })
        $calWin.Add_Closed({ param($ws, $we); if ($null -ne $ws.Tag -and $null -ne $ws.Tag.HudCtx) { $ws.Tag.HudCtx.CalWin = $null } })
        $calWin.Add_ContentRendered({
            param($ws, $we)
            try {
                $hc = $ws.Tag.HudCtx
                $wa = [System.Windows.SystemParameters]::WorkArea
                $leftPos = $hc.Win.Left - $ws.ActualWidth - 4
                if ($leftPos -lt ($wa.Left + 6)) { $leftPos = $hc.Win.Left + $hc.Win.ActualWidth + 4 }
                $leftPos = [Math]::Max($wa.Left + 6, [Math]::Min($wa.Right - $ws.ActualWidth - 6, $leftPos))
                $topPos  = [Math]::Max($wa.Top + 6, [Math]::Min($wa.Bottom - $ws.ActualHeight - 6, $hc.Win.Top))
                $ws.Left = $leftPos
                $ws.Top  = $topPos
            } catch {}
        })

        & $renderCal $calCtx
        $c.CalWin = $calWin
        $calWin.Show()
        try { $calWin.Activate() | Out-Null } catch {}
    })

    # 클릭 통과(WS_EX_TRANSPARENT) 모드 토글 함수 (Ctrl + Alt + H 전역 단축키 & 투과 버튼 공용)
    $toggleClickThroughFn = {
        param($c)
        if ($null -eq $c -or $null -eq $c.Win) { return }
        try {
            $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($c.Win)).Handle.ToInt64()
            if ($hwnd -eq 0) { return }
            $c.IsClickThrough = (-not $c.IsClickThrough)
            [void][SystemToolsHelper]::SetWindowClickThrough($hwnd, $c.IsClickThrough)
            if ($c.IsClickThrough) {
                $c.BtnGhost.Content = "투과됨"
                $c.BtnGhost.Background = (Get-FrozenBrush "#7C3AED")
                if ($null -ne $c.TxtTitle) { $c.TxtTitle.Text = "투과 중 (Ctrl+Alt+H)" }
                if ($null -ne $c.RootBorder) { $c.RootBorder.BorderBrush = (Get-FrozenBrush "#88A78BFA") }
            } else {
                $c.BtnGhost.Content = "투과"
                $c.BtnGhost.Background = (Get-FrozenBrush "#334155")
                if ($null -ne $c.TxtTitle) { $c.TxtTitle.Text = "실시간 HUD" }
                if ($null -ne $c.RootBorder) { $c.RootBorder.BorderBrush = (Get-FrozenBrush $(if ($c.IsLocked) { "#FF38BDF8" } else { "#8838BDF8" })) }
            }
        } catch {}
    }
    $ctx.ToggleClickThroughFn = $toggleClickThroughFn
    $ctx.BtnGhost.Add_Click({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c -and $null -ne $c.ToggleClickThroughFn) { & $c.ToggleClickThroughFn $c }
    })

    # GPU 사용률 및 온도 비동기 조회 함수 (NVIDIA nvidia-smi 우선 -> Windows GPU 3D 엔진 카운터 폴백)
    $fetchGpuFn = {
        param($gs)
        if ($null -eq $gs -or $gs.Fetching) { return }
        $gs.Fetching = $true
        $gs.LastFetchUtc = [DateTime]::UtcNow
        try {
            if ($null -ne $gs.Ps) {
                try { $gs.Ps.Dispose() } catch {}
                $gs.Ps = $null; $gs.Handle = $null
            }
            $ps = [PowerShell]::Create()
            $null = $ps.AddScript({
                param($st)
                try {
                    $uPct = -1; $tC = -1
                    $nvCmd = Get-Command "nvidia-smi.exe" -ErrorAction SilentlyContinue
                    $nvPath = if ($null -ne $nvCmd) { $nvCmd.Source } elseif (Test-Path "$env:SystemRoot\System32\nvidia-smi.exe") { "$env:SystemRoot\System32\nvidia-smi.exe" } else { $null }
                    if ($null -ne $nvPath) {
                        $psi = New-Object System.Diagnostics.ProcessStartInfo
                        $psi.FileName = $nvPath
                        $psi.Arguments = "--query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits"
                        $psi.RedirectStandardOutput = $true
                        $psi.UseShellExecute = $false
                        $psi.CreateNoWindow = $true
                        $p = [System.Diagnostics.Process]::Start($psi)
                        $out = $p.StandardOutput.ReadToEnd()
                        $p.WaitForExit(1500) | Out-Null
                        if (-not [string]::IsNullOrWhiteSpace($out)) {
                            $firstLine = ($out -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 } | Select-Object -First 1)
                            $parts = $firstLine -split ','
                            if ($parts.Count -ge 2) {
                                $uPct = [int][Math]::Min(100, [Math]::Max(0, [int]$parts[0].Trim()))
                                $tC   = [int]$parts[1].Trim()
                            }
                        }
                    }
                    if ($uPct -lt 0) {
                        try {
                            $ctr = Get-Counter '\GPU Engine(*engtype_3D)\Utilization Percentage' -ErrorAction Stop
                            $sum = ($ctr.CounterSamples | Measure-Object -Property CookedValue -Sum).Sum
                            $uPct = [int][Math]::Min(100, [Math]::Max(0, [Math]::Round($sum)))
                        } catch {}
                    }
                    $st.UsagePct = $uPct
                    $st.TempC    = $tC
                    if ($uPct -ge 0 -and $tC -gt 0) {
                        $st.Text = "${uPct}%  ·  ${tC}°C"
                    } elseif ($uPct -ge 0) {
                        $st.Text = "${uPct}%"
                    } else {
                        $st.Text = "지원 안됨"
                    }
                } catch {} finally {
                    $st.Dirty    = $true
                    $st.Fetching = $false
                }
            }).AddArgument($gs)
            $gs.Ps     = $ps
            $gs.Handle = $ps.BeginInvoke()
        } catch {
            $gs.Fetching = $false
        }
    }
    $ctx.FetchGpuFn = $fetchGpuFn

    # 현재 지역 날씨 비동기 조회 함수 (사용자 지정 지역 우선 -> ip-api + Open-Meteo -> wttr.in 폴백)
    $fetchWeatherFn = {
        param($ws)
        if ($null -eq $ws -or $ws.Fetching) { return }
        $ws.Fetching = $true
        $ws.LastFetchUtc = [DateTime]::UtcNow
        try {
            if ($null -ne $ws.Ps) {
                try { $ws.Ps.Dispose() } catch {}
                $ws.Ps = $null
                $ws.Handle = $null
            }
            $ps = [PowerShell]::Create()
            $null = $ps.AddScript({
                param($state)
                try {
                    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
                    $ok = $false
                    $targetLat = $null
                    $targetLon = $null
                    $locName   = $null

                    # 0차: 사용자가 직접 지정한 지역(hud_weather.json) 우선 적용
                    try {
                        if (-not [string]::IsNullOrWhiteSpace([string]$state.ConfigPath) -and (Test-Path -LiteralPath $state.ConfigPath)) {
                            $cfgRaw = [System.IO.File]::ReadAllText($state.ConfigPath, [System.Text.Encoding]::UTF8)
                            if (-not [string]::IsNullOrWhiteSpace($cfgRaw)) {
                                $cfg = $cfgRaw | ConvertFrom-Json
                                if ($null -ne $cfg -and $cfg.Mode -eq 'Manual' -and $null -ne $cfg.Lat -and $null -ne $cfg.Lon -and (-not [string]::IsNullOrWhiteSpace([string]$cfg.Name))) {
                                    $targetLat = [double]$cfg.Lat
                                    $targetLon = [double]$cfg.Lon
                                    $locName   = [string]$cfg.Name
                                }
                            }
                        }
                    } catch {}

                    # 1차: 자동 모드일 때 ip-api(한국어 시/구)로 위경도 획득
                    if ($null -eq $targetLat -or $null -eq $targetLon) {
                        try {
                            $geo = Invoke-RestMethod -Uri "http://ip-api.com/json/?lang=ko&fields=status,city,district,regionName,lat,lon" -TimeoutSec 5 -ErrorAction Stop
                            if ($null -ne $geo -and $geo.status -eq 'success' -and $null -ne $geo.lat -and $null -ne $geo.lon) {
                                $cName = [string]$geo.city
                                $dName = [string]$geo.district
                                $rName = [string]$geo.regionName
                                if (-not [string]::IsNullOrWhiteSpace($cName) -and (-not [string]::IsNullOrWhiteSpace($dName)) -and ($dName -ne $cName)) {
                                    $locName = "$cName $dName"
                                } elseif (-not [string]::IsNullOrWhiteSpace($cName)) {
                                    $locName = $cName
                                } elseif (-not [string]::IsNullOrWhiteSpace($rName)) {
                                    $locName = $rName
                                } else {
                                    $locName = "현재 지역"
                                }
                                $targetLat = [double]$geo.lat
                                $targetLon = [double]$geo.lon
                            }
                        } catch {}
                    }

                    # Open-Meteo 고속 무료 날씨 조회
                    if ($null -ne $targetLat -and $null -ne $targetLon) {
                        try {
                            $latStr = $targetLat.ToString([System.Globalization.CultureInfo]::InvariantCulture)
                            $lonStr = $targetLon.ToString([System.Globalization.CultureInfo]::InvariantCulture)
                            $omUrl = "https://api.open-meteo.com/v1/forecast?latitude=$latStr&longitude=$lonStr&current=temperature_2m,relative_humidity_2m,apparent_temperature,weather_code&timezone=auto"
                            $om = Invoke-RestMethod -Uri $omUrl -TimeoutSec 5 -ErrorAction Stop
                            if ($null -ne $om -and $null -ne $om.current) {
                                $tVal  = [double]$om.current.temperature_2m
                                $fVal  = [double]$om.current.apparent_temperature
                                $hVal  = [int][Math]::Round([double]$om.current.relative_humidity_2m)
                                $wCode = [int]$om.current.weather_code
                                $wIcon = "🌤️"; $wTxt = "구름"
                                switch ($wCode) {
                                    0 { $wIcon = "☀️"; $wTxt = "맑음" }
                                    { $_ -in 1, 2 } { $wIcon = "🌤️"; $wTxt = "대체로 맑음" }
                                    3 { $wIcon = "☁️"; $wTxt = "흐림" }
                                    { $_ -in 45, 48 } { $wIcon = "🌫️"; $wTxt = "안개" }
                                    { $_ -in 51, 53, 55, 56, 57 } { $wIcon = "🌦️"; $wTxt = "이슬비" }
                                    { $_ -in 61, 63, 65, 66, 67 } { $wIcon = "🌧️"; $wTxt = "비" }
                                    { $_ -in 71, 73, 75, 77 } { $wIcon = "❄️"; $wTxt = "눈" }
                                    { $_ -in 80, 81, 82 } { $wIcon = "🌧️"; $wTxt = "소나기" }
                                    { $_ -in 85, 86 } { $wIcon = "🌨️"; $wTxt = "눈보라" }
                                    { $_ -in 95, 96, 99 } { $wIcon = "⛈️"; $wTxt = "뇌우" }
                                }
                                $state.Icon     = $wIcon
                                $state.Loc      = $locName
                                $state.Desc     = ("{0} · 체감 {1:N0}° · 습도 {2}%" -f $wTxt, $fVal, $hVal)
                                $state.TempVal  = $tVal
                                $state.TempText = ("{0:N1}°C" -f $tVal)
                                $ok = $true
                            }
                        } catch {}
                    }

                    # 2차 폴백: wttr.in JSON API
                    if (-not $ok) {
                        try {
                            $wt = Invoke-RestMethod -Uri "https://wttr.in/?format=j1&lang=ko" -TimeoutSec 6 -ErrorAction Stop
                            if ($null -ne $wt -and $null -ne $wt.current_condition -and $wt.current_condition.Count -gt 0) {
                                $cc = $wt.current_condition[0]
                                $wtLoc = "현재 지역"
                                if ($null -ne $wt.nearest_area -and $wt.nearest_area.Count -gt 0 -and $null -ne $wt.nearest_area[0].areaName) {
                                    $wtLoc = [string]$wt.nearest_area[0].areaName[0].value
                                }
                                $tVal = [double]$cc.temp_C
                                $fVal = [double]$cc.FeelsLikeC
                                $hVal = [string]$cc.humidity
                                $wTxt = if ($null -ne $cc.lang_ko -and $cc.lang_ko.Count -gt 0) { [string]$cc.lang_ko[0].value } else { [string]$cc.weatherDesc[0].value }
                                $wIcon = if ($wTxt -match '비|소나기') { "🌧️" } elseif ($wTxt -match '눈') { "❄️" } elseif ($wTxt -match '뇌우|천둥') { "⛈️" } elseif ($wTxt -match '안개') { "🌫️" } elseif ($wTxt -match '맑') { "☀️" } else { "☁️" }
                                $state.Icon     = $wIcon
                                $state.Loc      = $wtLoc
                                $state.Desc     = ("{0} · 체감 {1:N0}° · 습도 {2}%" -f $wTxt, $fVal, $hVal)
                                $state.TempVal  = $tVal
                                $state.TempText = ("{0:N1}°C" -f $tVal)
                                $ok = $true
                            }
                        } catch {}
                    }

                    if (-not $ok) {
                        $state.Icon     = "🌐"
                        $state.Loc      = "날씨 오프라인"
                        $state.Desc     = "네트워크 확인 후 ↻ 클릭"
                        $state.TempVal  = [double]::NaN
                        $state.TempText = "--°C"
                    }
                } catch {} finally {
                    $state.Dirty    = $true
                    $state.Fetching = $false
                }
            }).AddArgument($ws)
            $ws.Ps     = $ps
            $ws.Handle = $ps.BeginInvoke()
        } catch {
            $ws.Fetching = $false
        }
    }
    $ctx.FetchWeatherFn = $fetchWeatherFn

    # 지역 직접 지정 팝업 (ISP IP 위치 오차 해결: 도시/구/동 검색 + 주요 도시 빠른 선택 + 자동 감지 복원)
    $ctx.BtnWeatherLoc.Add_Click({
        param($s, $e)
        $c = $s.Tag
        if ($null -eq $c) { return }

        [xml]$locXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="HUD 날씨 지역 설정"
        Width="350" Height="390" WindowStartupLocation="CenterScreen" ResizeMode="NoResize"
        Topmost="True" Background="#0F172A" Foreground="#F8FAFC" FontFamily="Malgun Gothic">
    <Grid Margin="14">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <TextBlock Grid.Row="0" Text="📍 HUD 날씨 지역 설정" Foreground="#38BDF8" FontSize="14" FontWeight="Bold" Margin="0,0,0,4"/>
        <TextBlock Grid.Row="1" Text="통신사 IP 위치가 다를 경우 거주 도시·구 이름을 검색해 지정하세요." Foreground="#94A3B8" FontSize="11" TextWrapping="Wrap" Margin="0,0,0,8"/>
        <Grid Grid.Row="2" Margin="0,0,0,8">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBox x:Name="TxtLocQuery" Grid.Column="0" Height="28" Padding="6,4" Background="#1E293B" Foreground="#F8FAFC" BorderBrush="#475569" FontSize="12" VerticalContentAlignment="Center"/>
            <Button x:Name="BtnLocSearch" Grid.Column="1" Content="검색" Width="56" Height="28" Margin="6,0,0,0"
                    Background="#0284C7" Foreground="White" BorderThickness="0" FontSize="12" FontWeight="Bold" Cursor="Hand"/>
        </Grid>
        <ListBox x:Name="LstLocResults" Grid.Row="3" Background="#1E293B" Foreground="#F1F5F9" BorderBrush="#334155" FontSize="12" Padding="2" Margin="0,0,0,10"/>
        <Grid Grid.Row="4">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Button x:Name="BtnLocAuto" Grid.Column="0" Content="자동 감지(IP)" Height="28" Padding="10,0"
                    Background="#334155" Foreground="#E2E8F0" BorderThickness="0" FontSize="11" FontWeight="Bold" Cursor="Hand"/>
            <Button x:Name="BtnLocApply" Grid.Column="2" Content="선택 지역 적용" Height="28" Padding="14,0"
                    Background="#0F766E" Foreground="White" BorderThickness="0" FontSize="11.5" FontWeight="Bold" Cursor="Hand"/>
        </Grid>
    </Grid>
</Window>
"@
        $lRdr = New-Object System.Xml.XmlNodeReader $locXaml
        $lWin = [Windows.Markup.XamlReader]::Load($lRdr)
        $txtQ    = $lWin.FindName("TxtLocQuery")
        $btnSrch = $lWin.FindName("BtnLocSearch")
        $lstRes  = $lWin.FindName("LstLocResults")
        $btnAuto = $lWin.FindName("BtnLocAuto")
        $btnApp  = $lWin.FindName("BtnLocApply")

        $presets = @(
            [PSCustomObject]@{ Display = "서울특별시 (대한민국)";       Name = "서울";   Lat = 37.5665; Lon = 126.9780 },
            [PSCustomObject]@{ Display = "인천광역시 (대한민국)";       Name = "인천";   Lat = 37.4563; Lon = 126.7052 },
            [PSCustomObject]@{ Display = "경기도 수원시 (대한민국)";    Name = "수원";   Lat = 37.2636; Lon = 127.0286 },
            [PSCustomObject]@{ Display = "경기도 성남시 (대한민국)";    Name = "성남";   Lat = 37.4201; Lon = 127.1262 },
            [PSCustomObject]@{ Display = "경기도 용인시 (대한민국)";    Name = "용인";   Lat = 37.2411; Lon = 127.1776 },
            [PSCustomObject]@{ Display = "경기도 고양시 (대한민국)";    Name = "고양";   Lat = 37.6584; Lon = 126.8320 },
            [PSCustomObject]@{ Display = "대전광역시 (대한민국)";       Name = "대전";   Lat = 36.3504; Lon = 127.3845 },
            [PSCustomObject]@{ Display = "대구광역시 (대한민국)";       Name = "대구";   Lat = 35.8714; Lon = 128.6014 },
            [PSCustomObject]@{ Display = "부산광역시 (대한민국)";       Name = "부산";   Lat = 35.1796; Lon = 129.0756 },
            [PSCustomObject]@{ Display = "광주광역시 (대한민국)";       Name = "광주";   Lat = 35.1595; Lon = 126.8526 },
            [PSCustomObject]@{ Display = "울산광역시 (대한민국)";       Name = "울산";   Lat = 35.5384; Lon = 129.3114 },
            [PSCustomObject]@{ Display = "세종특별자치시 (대한민국)";   Name = "세종";   Lat = 36.4800; Lon = 127.2890 },
            [PSCustomObject]@{ Display = "제주특별자치도 (대한민국)";   Name = "제주";   Lat = 33.4996; Lon = 126.5312 }
        )
        $lstRes.DisplayMemberPath = "Display"
        foreach ($pr in $presets) { [void]$lstRes.Items.Add($pr) }

        $lCtx = @{ Win = $lWin; HudCtx = $c; TxtQ = $txtQ; Lst = $lstRes }
        $btnSrch.Tag = $lCtx
        $txtQ.Tag    = $lCtx
        $btnApp.Tag  = $lCtx
        $btnAuto.Tag = $lCtx
        $lstRes.Tag  = $lCtx

        $doSearch = {
            param($lc)
            $q = $lc.TxtQ.Text.Trim()
            if ([string]::IsNullOrWhiteSpace($q)) { return }
            try {
                [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
                $enc = [System.Uri]::EscapeDataString($q)
                $res = Invoke-RestMethod -Uri "https://geocoding-api.open-meteo.com/v1/search?name=$enc&count=10&language=ko&format=json" -TimeoutSec 5 -ErrorAction Stop
                $lc.Lst.Items.Clear()
                if ($null -ne $res -and $null -ne $res.results -and $res.results.Count -gt 0) {
                    foreach ($r in $res.results) {
                        $adm = if (-not [string]::IsNullOrWhiteSpace([string]$r.admin1)) { "$($r.admin1), " } else { "" }
                        $cty = [string]$r.country
                        $disp = "$($r.name) ($adm$cty)"
                        [void]$lc.Lst.Items.Add([PSCustomObject]@{
                            Display = $disp
                            Name    = [string]$r.name
                            Lat     = [double]$r.latitude
                            Lon     = [double]$r.longitude
                        })
                    }
                    $lc.Lst.SelectedIndex = 0
                } else {
                    [System.Windows.MessageBox]::Show("'$q'에 해당하는 지역을 찾지 못했습니다.`n시/군/구 단위 이름(예: 수원, 분당, 부산, 천안)으로 검색해 보세요.", "검색 결과 없음", "OK", "Information")
                }
            } catch {
                [System.Windows.MessageBox]::Show("지역 검색 오류: $($_.Exception.Message)", "오류", "OK", "Warning")
            }
        }
        $lCtx.SearchFn = $doSearch

        $btnSrch.Add_Click({ param($s, $e); & $s.Tag.SearchFn $s.Tag })
        $txtQ.Add_KeyDown({
            param($s, $e)
            if ($e.Key -eq [System.Windows.Input.Key]::Enter) { & $s.Tag.SearchFn $s.Tag }
        })
        $applySelected = {
            param($lc)
            $sel = $lc.Lst.SelectedItem
            if ($null -eq $sel) {
                [System.Windows.MessageBox]::Show("목록에서 적용할 지역을 선택해 주세요.", "지역 선택", "OK", "Information")
                return
            }
            try {
                $cfgJson = ([PSCustomObject]@{ Mode = "Manual"; Name = [string]$sel.Name; Lat = [double]$sel.Lat; Lon = [double]$sel.Lon } | ConvertTo-Json -Compress)
                [System.IO.File]::WriteAllText($lc.HudCtx.WeatherState.ConfigPath, $cfgJson, (New-Object System.Text.UTF8Encoding($false)))
                if ($null -ne $lc.HudCtx.TxtWeatherLoc)  { $lc.HudCtx.TxtWeatherLoc.Text  = [string]$sel.Name }
                if ($null -ne $lc.HudCtx.TxtWeatherDesc) { $lc.HudCtx.TxtWeatherDesc.Text = "날씨 불러오는 중..." }
                $lc.HudCtx.WeatherState.Fetching = $false
                & $lc.HudCtx.FetchWeatherFn $lc.HudCtx.WeatherState
                $lc.Win.Close()
            } catch {}
        }
        $lCtx.ApplyFn = $applySelected

        $btnApp.Add_Click({ param($s, $e); & $s.Tag.ApplyFn $s.Tag })
        $lstRes.Add_MouseDoubleClick({ param($s, $e); if ($null -ne $s.SelectedItem) { & $s.Tag.ApplyFn $s.Tag } })
        $btnAuto.Add_Click({
            param($s, $e)
            $lc = $s.Tag
            try {
                $cfgJson = ([PSCustomObject]@{ Mode = "Auto"; Name = ""; Lat = 0; Lon = 0 } | ConvertTo-Json -Compress)
                [System.IO.File]::WriteAllText($lc.HudCtx.WeatherState.ConfigPath, $cfgJson, (New-Object System.Text.UTF8Encoding($false)))
                if ($null -ne $lc.HudCtx.TxtWeatherLoc)  { $lc.HudCtx.TxtWeatherLoc.Text  = "자동 감지 중..." }
                if ($null -ne $lc.HudCtx.TxtWeatherDesc) { $lc.HudCtx.TxtWeatherDesc.Text = "날씨 불러오는 중..." }
                $lc.HudCtx.WeatherState.Fetching = $false
                & $lc.HudCtx.FetchWeatherFn $lc.HudCtx.WeatherState
                $lc.Win.Close()
            } catch {}
        })

        $lWin.ShowDialog() | Out-Null
    })

    $ctx.BtnWeatherRefresh.Add_Click({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c -and $null -ne $c.FetchWeatherFn) {
            if ($null -ne $c.TxtWeatherDesc) { $c.TxtWeatherDesc.Text = "날씨 갱신 중..." }
            & $c.FetchWeatherFn $c.WeatherState
        }
    })

    # 시작 시 자동실행 현재 상태 반영
    $isAutoOn = Test-AutoHudScheduled
    if ($isAutoOn) {
        $ctx.BtnAutoStart.Content    = "시작 시 HUD 자동실행: ON"
        $ctx.BtnAutoStart.Background = (Get-FrozenBrush "#065F46")
        $ctx.BtnAutoStart.Foreground = (Get-FrozenBrush "#A7F3D0")
    }

    $ctx.BtnAutoStart.Add_Click({
        param($s, $e)
        try {
            $c = $s.Tag
            $curOn = Test-AutoHudScheduled
            $newState = Set-AutoHudStartup (-not $curOn)
            if ($newState) {
                $s.Content    = "시작 시 HUD 자동실행: ON"
                $s.Background = (Get-FrozenBrush "#065F46")
                $s.Foreground = (Get-FrozenBrush "#A7F3D0")
                if (-not $c.ModalMode) { Write-UiLog "[HUD 자동시작] Windows 로그인 시 HUD 자동 실행이 등록되었습니다. (작업 스케줄러: Win11_Optimizer_AutoHud)" }
                [System.Windows.MessageBox]::Show("Windows 시작 시 HUD 자동 실행이 등록되었습니다!`n다음 로그인부터 반투명 HUD가 자동으로 띄워집니다.", "시작 자동실행 등록 완료", "OK", "Information")
            } else {
                $s.Content    = "시작 시 HUD 자동실행: OFF"
                $s.Background = (Get-FrozenBrush "#1E293B")
                $s.Foreground = (Get-FrozenBrush "#94A3B8")
                if (-not $c.ModalMode) { Write-UiLog "[HUD 자동시작] Windows 로그인 시 HUD 자동 실행이 해제되었습니다." }
                [System.Windows.MessageBox]::Show("Windows 시작 시 HUD 자동 실행이 해제되었습니다.", "시작 자동실행 해제 완료", "OK", "Information")
            }
        } catch {
            [System.Windows.MessageBox]::Show("시작 자동실행 설정 실패: $($_.Exception.Message)", "오류", "OK", "Error")
        }
    })

    $ctx.BtnOpenMain.Add_Click({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c) { Open-MainWindowOrRelaunch -SyncRef $c.SyncHash -BaseDir $c.ScriptDir -ForceRelaunch $c.ModalMode }
    })

    $ctx.TxtDrvLbl.Text = "$($env:SystemDrive) 드라이브"
    for ($hi = 0; $hi -lt 30; $hi++) {
        [void]$ctx.NetRxHist.Add([double]0)
        [void]$ctx.NetTxHist.Add([double]0)
    }

    # 드래그 이동 지원 (위치 고정 시 드래그 잠금, $s.Tag 사용으로 ps2exe 스코프 완전 독립)
    $hudWin.Add_MouseLeftButtonDown({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c -and $c.IsLocked) { return }
        if ($e.LeftButton -eq [System.Windows.Input.MouseButtonState]::Pressed) {
            try { $s.DragMove() } catch {}
        }
    })

    $ctx.BtnOpDown.Add_Click({
        param($s, $e)
        try {
            $c = $s.Tag
            if ($null -eq $c -or $null -eq $c.Win) { return }
            $next = [Math]::Max(0.30, [Math]::Round($c.Win.Opacity - 0.10, 2))
            $c.Win.Opacity = $next
            $c.TxtOp.Text = "$([int]($next * 100))%"
        } catch {}
    })
    $ctx.BtnOpUp.Add_Click({
        param($s, $e)
        try {
            $c = $s.Tag
            if ($null -eq $c -or $null -eq $c.Win) { return }
            $next = [Math]::Min(0.98, [Math]::Round($c.Win.Opacity + 0.10, 2))
            $c.Win.Opacity = $next
            $c.TxtOp.Text = "$([int]($next * 100))%"
        } catch {}
    })
    $ctx.BtnPin.Add_Click({
        param($s, $e)
        try {
            $c = $s.Tag
            if ($null -eq $c -or $null -eq $c.Win) { return }
            $c.IsLocked = (-not $c.IsLocked)
            if ($c.IsLocked) {
                $c.Win.Topmost = $true
                try { $c.Win.Activate() | Out-Null } catch {}
                $c.BtnPin.Content = "고정됨"
                $c.BtnPin.Background = (Get-FrozenBrush "#0284C7")
                if ($null -ne $c.RootBorder) {
                    $c.RootBorder.BorderBrush = (Get-FrozenBrush "#FF38BDF8")
                }
            } else {
                $c.BtnPin.Content = "고정"
                $c.BtnPin.Background = (Get-FrozenBrush "#475569")
                if ($null -ne $c.RootBorder) {
                    $c.RootBorder.BorderBrush = (Get-FrozenBrush "#8838BDF8")
                }
            }
        } catch {}
    })
    $ctx.BtnTrimRam.Add_Click({
        param($s, $e)
        try {
            $beforeMem = [SystemToolsHelper]::GetMemorySnapshotGB()
            $trimmed = [SystemToolsHelper]::TrimAllWorkingSets()
            $afterMem  = [SystemToolsHelper]::GetMemorySnapshotGB()
            $freedMb = [Math]::Max(0, [int](($beforeMem[1] - $afterMem[1]) * 1024))
            Write-UiLog "[HUD RAM 정리] 프로세스 ${trimmed}개 워킹셋 정리 완료 (약 ${freedMb} MB 확보)"
        } catch {}
    })

    $hudTimer = New-Object System.Windows.Threading.DispatcherTimer
    $hudTimer.Interval = [TimeSpan]::FromMilliseconds(500)
    $hudTimer.Tag = $ctx
    $ctx.Timer = $hudTimer

    $updateHudFn = {
        param($c, [bool]$ForceFull = $false)
        if ($null -eq $c -or $null -eq $c.Win) { return }
        try {
            $now = [DateTime]::Now
            $dowNames = @("일","월","화","수","목","금","토")
            if ($null -ne $c.TxtDate) { $c.TxtDate.Text = ("{0:yyyy-MM-dd} ({1})" -f $now, $dowNames[[int]$now.DayOfWeek]) }
            if ($null -ne $c.TxtTime) { $c.TxtTime.Text = $now.ToString("HH:mm:ss") }

            # 비동기 날씨 결과 UI 반영 & 15분 주기 자동 갱신
            if ($null -ne $c.WeatherState) {
                if ($c.WeatherState.Dirty) {
                    $c.WeatherState.Dirty = $false
                    if ($null -ne $c.TxtWeatherIcon) { $c.TxtWeatherIcon.Text = [string]$c.WeatherState.Icon }
                    if ($null -ne $c.TxtWeatherLoc)  { $c.TxtWeatherLoc.Text  = [string]$c.WeatherState.Loc }
                    if ($null -ne $c.TxtWeatherDesc) { $c.TxtWeatherDesc.Text = [string]$c.WeatherState.Desc }
                    if ($null -ne $c.TxtTemp) {
                        $c.TxtTemp.Text = [string]$c.WeatherState.TempText
                        $tv = $c.WeatherState.TempVal
                        $tHex = if (-not [double]::IsNaN($tv) -and $tv -le 0.0) { "#38BDF8" } elseif (-not [double]::IsNaN($tv) -and $tv -ge 28.0) { "#FB923C" } else { "#FDE047" }
                        $c.TxtTemp.Foreground = Get-FrozenBrush $tHex
                    }
                    if ($null -ne $c.WeatherState.Ps -and $null -ne $c.WeatherState.Handle -and $c.WeatherState.Handle.IsCompleted) {
                        try { $c.WeatherState.Ps.EndInvoke($c.WeatherState.Handle) | Out-Null } catch {}
                        try { $c.WeatherState.Ps.Dispose() } catch {}
                        $c.WeatherState.Ps = $null
                        $c.WeatherState.Handle = $null
                    }
                } elseif ((-not $c.WeatherState.Fetching) -and $null -ne $c.FetchWeatherFn -and (([DateTime]::UtcNow - $c.WeatherState.LastFetchUtc).TotalMinutes -ge 15)) {
                    & $c.FetchWeatherFn $c.WeatherState
                }
            }

            if ($c.IsCollapsed) { return }

            # 비동기 GPU 사용률/온도 UI 반영 & 3초 주기 갱신
            if ($null -ne $c.GpuState) {
                if ($c.GpuState.Dirty) {
                    $c.GpuState.Dirty = $false
                    if ($null -ne $c.TxtGpu) { $c.TxtGpu.Text = [string]$c.GpuState.Text }
                    $gu = [int]$c.GpuState.UsagePct
                    $gt = [int]$c.GpuState.TempC
                    if ($null -ne $c.PrgGpu) { $c.PrgGpu.Value = if ($gu -ge 0) { $gu } else { 0 } }
                    $gpuHex = if ($gt -ge 85 -or $gu -ge 90) { "#EF4444" } elseif ($gt -ge 75 -or $gu -ge 70) { "#F59E0B" } else { "#A78BFA" }
                    $gpuBrush = Get-FrozenBrush $gpuHex
                    if ($null -ne $c.TxtGpu) { $c.TxtGpu.Foreground = $gpuBrush }
                    if ($null -ne $c.PrgGpu) { $c.PrgGpu.Foreground = $gpuBrush }
                    if ($null -ne $c.GpuState.Ps -and $null -ne $c.GpuState.Handle -and $c.GpuState.Handle.IsCompleted) {
                        try { $c.GpuState.Ps.EndInvoke($c.GpuState.Handle) | Out-Null } catch {}
                        try { $c.GpuState.Ps.Dispose() } catch {}
                        $c.GpuState.Ps = $null; $c.GpuState.Handle = $null
                    }
                } elseif ((-not $c.GpuState.Fetching) -and $null -ne $c.FetchGpuFn -and (([DateTime]::UtcNow - $c.GpuState.LastFetchUtc).TotalSeconds -ge 3.0)) {
                    & $c.FetchGpuFn $c.GpuState
                }
            }

            if (-not $ForceFull) {
                $c.TickCount = ($c.TickCount + 1) % 3
                if ($c.TickCount -ne 0) { return }
            }

            $cpuPct = [int][Math]::Round([SystemToolsHelper]::GetCpuUsagePercent())
            $mem    = [SystemToolsHelper]::GetMemorySnapshotGB()
            $totGb  = "{0:N1}" -f $mem[0]
            $usedGb = "{0:N1}" -f $mem[1]
            $memPct = [int]$mem[3]

            $drvInfo = New-Object System.IO.DriveInfo($env:SystemDrive)
            $drvTotGb  = [Math]::Max(0.1, $drvInfo.TotalSize / 1GB)
            $drvFreeGb = $drvInfo.AvailableFreeSpace / 1GB
            $drvUsedPct = [int][Math]::Min(100, [Math]::Max(0, [Math]::Round((($drvTotGb - $drvFreeGb) / $drvTotGb) * 100)))

            $c.TxtCpu.Text = "${cpuPct}%"
            $c.PrgCpu.Value = $cpuPct
            $cpuHex = if ($cpuPct -ge 85) { "#EF4444" } elseif ($cpuPct -ge 65) { "#F59E0B" } else { "#38BDF8" }
            $cpuBrush = Get-FrozenBrush $cpuHex
            $c.TxtCpu.Foreground = $cpuBrush; $c.PrgCpu.Foreground = $cpuBrush

            $c.TxtRam.Text = "${usedGb}/${totGb} GB (${memPct}%)"
            $c.PrgRam.Value = $memPct
            $ramHex = if ($memPct -ge 85) { "#EF4444" } elseif ($memPct -ge 70) { "#F59E0B" } else { "#34D399" }
            $ramBrush = Get-FrozenBrush $ramHex
            $c.TxtRam.Foreground = $ramBrush; $c.PrgRam.Foreground = $ramBrush

            $c.TxtDrv.Text = ("여유 {0:N1} GB ({1}%)" -f $drvFreeGb, $drvUsedPct)
            $c.PrgDrv.Value = $drvUsedPct
            $drvHex = if ($drvUsedPct -ge 90) { "#EF4444" } elseif ($drvUsedPct -ge 80) { "#F59E0B" } else { "#FBBF24" }
            $drvBrush = Get-FrozenBrush $drvHex
            $c.TxtDrv.Foreground = $drvBrush; $c.PrgDrv.Foreground = $drvBrush

            # 실시간 네트워크 송수신 속도 측정 및 듀얼 스파크라인 그래프 갱신
            try {
                [long]$sumRx = 0
                [long]$sumTx = 0
                $nics = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
                foreach ($ni in $nics) {
                    if ($ni.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
                        $ni.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback -and
                        $ni.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Tunnel) {
                        try {
                            $st = $ni.GetIPv4Statistics()
                            $sumRx += [long]$st.BytesReceived
                            $sumTx += [long]$st.BytesSent
                        } catch {}
                    }
                }
                $nowUtc = [DateTime]::UtcNow
                [double]$rxBps = 0
                [double]$txBps = 0
                if ($c.NetPrevRx -ge 0) {
                    $dtSec = ($nowUtc - $c.NetPrevTime).TotalSeconds
                    if ($dtSec -gt 0.1) {
                        $dRx = $sumRx - $c.NetPrevRx
                        $dTx = $sumTx - $c.NetPrevTx
                        if ($dRx -gt 0) { $rxBps = $dRx / $dtSec }
                        if ($dTx -gt 0) { $txBps = $dTx / $dtSec }
                    }
                }
                $c.NetPrevRx   = $sumRx
                $c.NetPrevTx   = $sumTx
                $c.NetPrevTime = $nowUtc

                if ($c.NetRxHist.Count -ge 30) { $c.NetRxHist.RemoveAt(0) }
                if ($c.NetTxHist.Count -ge 30) { $c.NetTxHist.RemoveAt(0) }
                [void]$c.NetRxHist.Add($rxBps)
                [void]$c.NetTxHist.Add($txBps)

                $fmtNet = {
                    param([double]$bps)
                    if ($bps -ge 1048576) { return ("{0:N1} MB/s" -f ($bps / 1048576)) }
                    elseif ($bps -ge 1024) { return ("{0:N1} KB/s" -f ($bps / 1024)) }
                    else { return ("{0:N0} B/s" -f $bps) }
                }
                $c.TxtNet.Text = ("↓ {0}  ↑ {1}" -f (& $fmtNet $rxBps), (& $fmtNet $txBps))

                [double]$maxBps = 102400.0
                foreach ($v in $c.NetRxHist) { if ($v -gt $maxBps) { $maxBps = $v } }
                foreach ($v in $c.NetTxHist) { if ($v -gt $maxBps) { $maxBps = $v } }
                $c.TxtNetScale.Text = (& $fmtNet $maxBps)

                $gW = 242.0
                $gH = 36.0
                $nPts = $c.NetRxHist.Count
                $stepX = if ($nPts -gt 1) { $gW / ($nPts - 1) } else { $gW }
                $rxPts = New-Object System.Windows.Media.PointCollection
                $txPts = New-Object System.Windows.Media.PointCollection
                for ($pi = 0; $pi -lt $nPts; $pi++) {
                    $px = [Math]::Round($pi * $stepX, 1)
                    $ry = [Math]::Round($gH - ([Math]::Min(1.0, $c.NetRxHist[$pi] / $maxBps) * ($gH - 3.0)) + 1.0, 1)
                    $ty = [Math]::Round($gH - ([Math]::Min(1.0, $c.NetTxHist[$pi] / $maxBps) * ($gH - 3.0)) + 1.0, 1)
                    $rxPts.Add((New-Object System.Windows.Point($px, $ry)))
                    $txPts.Add((New-Object System.Windows.Point($px, $ty)))
                }
                $c.PlNetRx.Points = $rxPts
                $c.PlNetTx.Points = $txPts
            } catch {}

            $procCnt = [SystemToolsHelper]::GetProcessCount()
            if ($procCnt -le 0) { $procCnt = (Get-Process -ErrorAction SilentlyContinue).Count }
            $upSpan = [TimeSpan]::FromMilliseconds([Environment]::TickCount -band 0x7FFFFFFF)
            $upStr = if ($upSpan.Days -gt 0) { "$($upSpan.Days)일 $($upSpan.Hours)시간" } else { "$($upSpan.Hours)시간 $($upSpan.Minutes)분" }
            $c.TxtMeta.Text = "프로세스: ${procCnt}개  |  가동: $upStr"
        } catch {}
    }
    $ctx.UpdateFn = $updateHudFn

    $hudTimer.Add_Tick({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c -and $null -ne $c.UpdateFn) { & $c.UpdateFn $c $false }
    })

    $ctx.BtnClose.Add_Click({
        param($s, $e)
        try {
            $c = $s.Tag
            if ($null -ne $c -and $null -ne $c.Win) { $c.Win.Close() }
        } catch {}
    })
    $hudWin.Add_Closed({
        param($s, $e)
        try {
            $c = $s.Tag
            if ($null -ne $c -and $null -ne $c.Timer) { $c.Timer.Stop() }
            if ($null -ne $c -and $null -ne $c.CalWin) { try { $c.CalWin.Close() } catch {}; $c.CalWin = $null }
            if ($null -ne $c -and $null -ne $c.WeatherState -and $null -ne $c.WeatherState.Ps) {
                try { $c.WeatherState.Ps.Stop() } catch {}
                try { $c.WeatherState.Ps.Dispose() } catch {}
                $c.WeatherState.Ps = $null
            }
            if ($null -ne $c -and $null -ne $c.GpuState -and $null -ne $c.GpuState.Ps) {
                try { $c.GpuState.Ps.Stop() } catch {}
                try { $c.GpuState.Ps.Dispose() } catch {}
                $c.GpuState.Ps = $null
            }
            try {
                $hh = (New-Object System.Windows.Interop.WindowInteropHelper($s)).Handle
                if ($hh -ne [IntPtr]::Zero) { [void][SystemToolsHelper]::UnregisterHotKey($hh, 9002) }
            } catch {}
            if ($null -ne $c -and $null -ne $c.SyncHash) {
                $c.SyncHash.HudWindow = $null
                $c.SyncHash.HudTimer  = $null
                if ($null -ne $c.SyncHash.BtnToggleHud -and (-not $c.SyncHash.MainWindowClosed)) { $c.SyncHash.BtnToggleHud.Content = "HUD 모니터" }
                if ($c.SyncHash.MainWindowClosed -or $c.SyncHash.MainWindowHiddenForWidgets) {
                    $dockAlive = ($null -ne $c.SyncHash.DockWindow -and $c.SyncHash.DockWindow.IsVisible)
                    if (-not $dockAlive) {
                        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown()
                    }
                }
            }
        } catch {}
    })

    $hudWin.Add_SourceInitialized({
        param($s, $e)
        try {
            $hh = (New-Object System.Windows.Interop.WindowInteropHelper($s)).Handle
            if ($hh -ne [IntPtr]::Zero) {
                # Ctrl + Alt + H 전역 단축키 등록 (클릭 통과 모드 토글)
                [void][SystemToolsHelper]::RegisterHotKey($hh, 9002, 0x0003, 0x48)
                $hSrc = [System.Windows.Interop.HwndSource]::FromHwnd($hh)
                if ($null -ne $hSrc) {
                    $hSrc.AddHook([System.Windows.Interop.HwndSourceHook]{
                        param($hwnd, $msg, $wParam, $lParam, [ref]$handled)
                        if ($msg -eq 0x0312 -and $wParam.ToInt32() -eq 9002) {
                            if ($null -ne $SyncHash.HudWindow -and $null -ne $SyncHash.HudWindow.Tag) {
                                $hc = $SyncHash.HudWindow.Tag
                                if ($null -ne $hc.ToggleClickThroughFn) { & $hc.ToggleClickThroughFn $hc }
                            }
                            $handled = $true
                        }
                        return [IntPtr]::Zero
                    })
                }
            }
        } catch {}
    })

    $SyncHash.HudWindow = $hudWin
    $SyncHash.HudTimer  = $hudTimer
    & $fetchWeatherFn $weatherState
    & $fetchGpuFn $gpuState
    & $updateHudFn $ctx $true
    $hudTimer.Start()
    if ($ModalMode) {
        $hudWin.ShowDialog() | Out-Null
    } else {
        $hudWin.Show()
        if ($null -ne $SyncHash.BtnToggleHud) { $SyncHash.BtnToggleHud.Content = "HUD 끄기" }
        Write-UiLog "[HUD 모니터] 반투명 실시간 시스템 모니터 오버레이를 띄웠습니다. (드래그 이동 · +/- 투명도 조절 · 시작 자동실행)"
    }
}

$SyncHash.BtnToggleHud.Add_Click({
    Toggle-SystemHudOverlay
})

# ==============================================================================
# macOS 스타일 화면 하단 중앙 플로팅 앱 독 (Dock)
# ==============================================================================
$SyncHash.DockWindow = $null
$SyncHash.DockWindows = New-Object System.Collections.ArrayList
$SyncHash.ClosingAllDocks = $false
$SyncHash.SyncingDocks = $false
$SyncHash.DockConfigPath = Join-Path $ScriptDir "dock_items.json"

function Get-DockDefaultItems {
    $list = New-Object System.Collections.ArrayList
    $candidates = @(
        @{ Name = "탐색기";   Path = "$env:SystemRoot\explorer.exe" },
        @{ Name = "메모장";   Path = "$env:SystemRoot\System32\notepad.exe" },
        @{ Name = "계산기";   Path = "$env:SystemRoot\System32\calc.exe" },
        @{ Name = "Chrome";   Path = "C:\Program Files\Google\Chrome\Application\chrome.exe" },
        @{ Name = "Edge";     Path = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" }
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c.Path) {
            [void]$list.Add([PSCustomObject]@{ Name = $c.Name; Path = $c.Path })
        }
    }
    return @($list.ToArray())
}

function Load-DockItems {
    $cfgPath = $SyncHash.DockConfigPath
    $list = New-Object System.Collections.ArrayList
    if (Test-Path -LiteralPath $cfgPath) {
        try {
            $raw = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8)
            if (-not [string]::IsNullOrWhiteSpace($raw)) {
                $parsed = $raw | ConvertFrom-Json
                $arr = if ($parsed -is [System.Array]) { $parsed } elseif ($null -ne $parsed) { @($parsed) } else { @() }
                foreach ($it in $arr) {
                    if ($null -ne $it -and ($it.Path -is [string]) -and (-not [string]::IsNullOrWhiteSpace($it.Path))) {
                        [void]$list.Add([PSCustomObject]@{ Name = [string]$it.Name; Path = [string]$it.Path })
                    }
                }
            }
        } catch {}
    }
    if ($list.Count -eq 0) { return @(Get-DockDefaultItems) }
    return @($list.ToArray())
}

function Save-DockItems($items) {
    try {
        $arr = @($items | ForEach-Object { [PSCustomObject]@{ Name = [string]$_.Name; Path = [string]$_.Path } })
        $json = if ($arr.Count -eq 0) { "[]" } elseif ($arr.Count -eq 1) { "[" + ($arr[0] | ConvertTo-Json -Compress) + "]" } else { ($arr | ConvertTo-Json -Depth 3) }
        [System.IO.File]::WriteAllText($SyncHash.DockConfigPath, $json, (New-Object System.Text.UTF8Encoding($false)))
        Sync-AllAppDocks -SyncItems
    } catch {}
}

function Load-DockSettings {
    $res = @{ AutoHide = $true; AutoHideDelaySec = 1.5; HideTaskbarCompletely = $false }
    try {
        $sp = Join-Path $ScriptDir "dock_settings.json"
        if (Test-Path -LiteralPath $sp) {
            $raw = [System.IO.File]::ReadAllText($sp, [System.Text.Encoding]::UTF8)
            if (-not [string]::IsNullOrWhiteSpace($raw)) {
                $obj = $raw | ConvertFrom-Json
                if ($null -ne $obj.AutoHide) { $res.AutoHide = [bool]$obj.AutoHide }
                if ($null -ne $obj.AutoHideDelaySec -and [double]$obj.AutoHideDelaySec -ge 0.5 -and [double]$obj.AutoHideDelaySec -le 30.0) {
                    $res.AutoHideDelaySec = [double]$obj.AutoHideDelaySec
                }
                if ($null -ne $obj.HideTaskbarCompletely) {
                    $res.HideTaskbarCompletely = [bool]$obj.HideTaskbarCompletely
                }
            }
        }
    } catch {}
    return $res
}

function Save-DockSettings([bool]$AutoHide, [double]$DelaySec = 1.5, [bool]$HideTaskbarCompletely = $false) {
    try {
        $sp = Join-Path $ScriptDir "dock_settings.json"
        $json = ([PSCustomObject]@{ AutoHide = $AutoHide; AutoHideDelaySec = $DelaySec; HideTaskbarCompletely = $HideTaskbarCompletely } | ConvertTo-Json -Compress)
        [System.IO.File]::WriteAllText($sp, $json, (New-Object System.Text.UTF8Encoding($false)))
        Sync-AllAppDocks -SyncSettings
    } catch {}
}

function Close-AllAppDocks {
    if ($SyncHash.ClosingAllDocks) { return }
    $SyncHash.ClosingAllDocks = $true
    try {
        $list = New-Object System.Collections.ArrayList
        if ($null -ne $SyncHash.DockWindows) {
            foreach ($dw in @($SyncHash.DockWindows)) {
                if ($null -ne $dw) { [void]$list.Add($dw) }
            }
        }
        if ($null -ne $SyncHash.DockWindow -and (-not $list.Contains($SyncHash.DockWindow))) {
            [void]$list.Add($SyncHash.DockWindow)
        }
        foreach ($dw in $list) {
            try { $dw.Close() } catch {}
        }
        if ($null -ne $SyncHash.DockWindows) { $SyncHash.DockWindows.Clear() }
        $SyncHash.DockWindow = $null
    } finally {
        $SyncHash.ClosingAllDocks = $false
    }
}

function Sync-AllAppDocks {
    param([switch]$SyncItems, [switch]$SyncSettings)
    if ($SyncHash.SyncingDocks -or $null -eq $SyncHash.DockWindows -or $SyncHash.DockWindows.Count -le 1) { return }
    $SyncHash.SyncingDocks = $true
    try {
        $latestItems = if ($SyncItems) { @(Load-DockItems) } else { $null }
        $latestCfg   = if ($SyncSettings) { Load-DockSettings } else { $null }
        foreach ($dw in @($SyncHash.DockWindows)) {
            if ($null -eq $dw -or (-not $dw.IsVisible)) { continue }
            $ctx = $dw.Tag
            if ($null -eq $ctx) { continue }
            if ($SyncItems -and $null -ne $latestItems) {
                $newList = New-Object System.Collections.ArrayList
                foreach ($it in $latestItems) { [void]$newList.Add($it) }
                $ctx.Items = $newList
                if ($null -ne $ctx.RenderFn) { & $ctx.RenderFn $ctx }
            }
            if ($SyncSettings -and $null -ne $latestCfg) {
                $ctx.AutoHide = [bool]$latestCfg.AutoHide
                $ctx.AutoHideDelaySec = [double]$latestCfg.AutoHideDelaySec
                $ctx.HideTaskbarCompletely = [bool]$latestCfg.HideTaskbarCompletely
                $ctx.LastActiveUtc = [DateTime]::UtcNow
                if (-not $ctx.AutoHide -and $ctx.IsHidden -and $null -ne $ctx.ShowDockFn) {
                    & $ctx.ShowDockFn $ctx
                }
                if ($null -ne $ctx.RecenterFn) { & $ctx.RecenterFn $dw }
            }
        }
    } catch {}
    finally {
        $SyncHash.SyncingDocks = $false
    }
}

function Get-DockProcessName([string]$FilePath) {
    if ([string]::IsNullOrWhiteSpace($FilePath)) { return "" }
    try {
        $target = $FilePath
        if ($target -match '\.lnk$' -and (Test-Path -LiteralPath $target)) {
            $ws = $null
            try {
                $ws = New-Object -ComObject WScript.Shell
                $sc = $ws.CreateShortcut($target)
                if (-not [string]::IsNullOrWhiteSpace($sc.TargetPath)) { $target = $sc.TargetPath }
            } catch {} finally {
                if ($null -ne $ws) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ws) } catch {} }
            }
        }
        if (Test-Path -LiteralPath $target -PathType Container) { return "explorer" }
        return [System.IO.Path]::GetFileNameWithoutExtension($target)
    } catch {
        return ""
    }
}

function Start-DockAppNormal([string]$FilePath) {
    if ([string]::IsNullOrWhiteSpace($FilePath) -or (-not (Test-Path -LiteralPath $FilePath))) {
        throw "프로그램 경로를 찾을 수 없습니다:`n$FilePath"
    }
    $target  = $FilePath
    $argStr  = ""
    $workDir = ""

    if ($target -match '\.lnk$') {
        $ws = $null
        try {
            $ws = New-Object -ComObject WScript.Shell
            $sc = $ws.CreateShortcut($target)
            if ($null -ne $sc -and (-not [string]::IsNullOrWhiteSpace($sc.TargetPath)) -and (Test-Path -LiteralPath $sc.TargetPath)) {
                $target  = [string]$sc.TargetPath
                $argStr  = [string]$sc.Arguments
                $workDir = [string]$sc.WorkingDirectory
            }
        } catch {} finally {
            if ($null -ne $ws) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ws) } catch {} }
        }
    }

    if ($target -match '\.exe$' -and (Test-Path -LiteralPath $target -PathType Leaf)) {
        if ([string]::IsNullOrWhiteSpace($workDir)) { $workDir = Split-Path -Path $target -Parent }
        if ([SystemToolsHelper]::StartProcessNormal($target, $argStr, $workDir)) {
            return
        }
    }

    # 폴더/바로가기/문서 또는 폴백: 비관리자 explorer.exe 셸을 통해 일반 사용자 권한으로 실행
    Start-Process -FilePath "explorer.exe" -ArgumentList ('"' + $FilePath + '"') -ErrorAction Stop
}

function Start-DockAppAdmin([string]$FilePath) {
    if ([string]::IsNullOrWhiteSpace($FilePath) -or (-not (Test-Path -LiteralPath $FilePath))) {
        throw "프로그램 경로를 찾을 수 없습니다:`n$FilePath"
    }
    Start-Process -FilePath $FilePath -Verb RunAs -ErrorAction Stop
}

function Show-DockWindowSwitcher {
    param($DockCtx, $AnchorBtn, $Item, $Windows, [string]$ProcName = "")
    if ($null -eq $DockCtx -or $null -eq $Item) { return }
    $normProc = if (-not [string]::IsNullOrWhiteSpace($ProcName)) { $ProcName.ToLowerInvariant() } else { (Get-DockProcessName $Item.Path).ToLowerInvariant() }
    if ($null -ne $DockCtx.SwitcherWin -and $DockCtx.SwitcherWin.IsVisible -and $DockCtx.SwitcherProcName -eq $normProc) {
        return
    }
    try {
        if ($null -ne $DockCtx.SwitcherWin) {
            try { $DockCtx.SwitcherWin.Close() } catch {}
            $DockCtx.SwitcherWin = $null
        }
    } catch {}

    # DwmRegisterThumbnail은 비레이어드(AllowsTransparency=False) HWND에서 실시간 GPU 썸네일을 렌더링함
    [xml]$swXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="창 미리보기"
        WindowStartupLocation="Manual" Left="-32000" Top="-32000"
        SizeToContent="WidthAndHeight" MaxWidth="920"
        WindowStyle="None" AllowsTransparency="False" Background="#0F172A"
        Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize"
        FontFamily="Malgun Gothic">
    <Border Background="#0F172A" BorderBrush="#38BDF8" BorderThickness="1.3" Padding="10,8">
        <StackPanel>
            <Grid Margin="2,0,2,8">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Image x:Name="ImgSwIcon" Width="17" Height="17" Margin="0,0,7,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                    <TextBlock x:Name="TxtSwTitle" Text="실행 중인 창" Foreground="#F8FAFC" FontSize="12.5" FontWeight="Bold" VerticalAlignment="Center"/>
                    <TextBlock x:Name="TxtSwCount" Text="" Foreground="#38BDF8" FontSize="11" FontWeight="Bold" VerticalAlignment="Center" Margin="8,0,0,0"/>
                </StackPanel>
                <Button x:Name="BtnSwNewInstance" Content="＋ 새 창" HorizontalAlignment="Right" Height="22" Padding="9,0"
                        Background="#0F766E" Foreground="#F0FDFA" BorderBrush="#14B8A6" BorderThickness="1"
                        FontSize="10.5" FontWeight="Bold" Cursor="Hand"/>
            </Grid>
            <ScrollViewer MaxWidth="892" MaxHeight="360" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Auto">
                <WrapPanel x:Name="PnlSwThumbs" Orientation="Horizontal" MaxWidth="892"/>
            </ScrollViewer>
        </StackPanel>
    </Border>
</Window>
"@

    $swRdr = New-Object System.Xml.XmlNodeReader $swXaml
    $swWin = [Windows.Markup.XamlReader]::Load($swRdr)

    $imgSw     = $swWin.FindName("ImgSwIcon")
    $txtTit    = $swWin.FindName("TxtSwTitle")
    $txtCnt    = $swWin.FindName("TxtSwCount")
    $pnlThumbs = $swWin.FindName("PnlSwThumbs")
    $btnNew    = $swWin.FindName("BtnSwNewInstance")

    $txtTit.Text = [string]$Item.Name
    $txtCnt.Text = "($($Windows.Count)개 창)"
    $ic = Get-WpfIconFromPath $Item.Path
    if ($null -ne $ic) {
        $imgSw.Source = $ic
        $imgSw.Visibility = [System.Windows.Visibility]::Visible
    }

    $thumbSlots = New-Object System.Collections.ArrayList
    $thumbIds   = New-Object System.Collections.ArrayList

    foreach ($w in @($Windows | Select-Object -First 20)) {
        $card = New-Object System.Windows.Controls.Border
        $card.Width = 212
        $card.Margin = New-Object System.Windows.Thickness(4)
        $card.Padding = New-Object System.Windows.Thickness(6, 5, 6, 6)
        $card.CornerRadius = New-Object System.Windows.CornerRadius(7)
        $card.Background = (Get-FrozenBrush "#1E293B")
        $card.BorderBrush = (Get-FrozenBrush "#334155")
        $card.BorderThickness = New-Object System.Windows.Thickness(1.2)
        $card.Cursor = [System.Windows.Input.Cursors]::Hand
        $card.ToolTip = [string]$w.Title

        $cardStack = New-Object System.Windows.Controls.StackPanel

        # 카드 상단: 상태 도트 + 창 제목 + 개별 창 닫기(✕) 버튼
        $hdrGrid = New-Object System.Windows.Controls.Grid
        $hdrGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 5)
        $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = [System.Windows.GridLength]::Auto
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
        [void]$hdrGrid.ColumnDefinitions.Add($c0)
        [void]$hdrGrid.ColumnDefinitions.Add($c1)
        [void]$hdrGrid.ColumnDefinitions.Add($c2)

        $dot = New-Object System.Windows.Shapes.Ellipse
        $dot.Width = 6; $dot.Height = 6
        $dot.Margin = New-Object System.Windows.Thickness(0, 0, 5, 0)
        $dot.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $dot.Fill = (Get-FrozenBrush $(if ($w.IsMinimized) { "#94A3B8" } else { "#34D399" }))
        [System.Windows.Controls.Grid]::SetColumn($dot, 0)

        $prefix = if ($w.IsMinimized) { "[최소화] " } else { "" }
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = "$prefix$([string]$w.Title)"
        $tb.Foreground = (Get-FrozenBrush "#F1F5F9")
        $tb.FontSize = 10.5
        $tb.FontWeight = [System.Windows.FontWeights]::SemiBold
        $tb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $tb.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
        [System.Windows.Controls.Grid]::SetColumn($tb, 1)

        $btnCloseWin = New-Object System.Windows.Controls.Button
        $btnCloseWin.Content = "✕"
        $btnCloseWin.Width = 17; $btnCloseWin.Height = 17
        $btnCloseWin.Margin = New-Object System.Windows.Thickness(4, 0, 0, 0)
        $btnCloseWin.Background = (Get-FrozenBrush "#334155")
        $btnCloseWin.Foreground = (Get-FrozenBrush "#CBD5E1")
        $btnCloseWin.BorderThickness = New-Object System.Windows.Thickness(0)
        $btnCloseWin.FontSize = 9.5
        $btnCloseWin.ToolTip = "이 창 닫기"
        $btnCloseWin.Tag = @{ Hwnd = [long]$w.Hwnd; SwWin = $swWin; DockCtx = $DockCtx }
        $btnCloseWin.Add_Click({
            param($s, $e)
            $e.Handled = $true
            try {
                $t = $s.Tag
                [SystemToolsHelper]::CloseWindowGracefully($t.Hwnd)
                if ($null -ne $t.SwWin) { $t.SwWin.Close() }
                if ($null -ne $t.DockCtx) { $t.DockCtx.LastRunningSig = "" }
            } catch {}
        })
        [System.Windows.Controls.Grid]::SetColumn($btnCloseWin, 2)

        [void]$hdrGrid.Children.Add($dot)
        [void]$hdrGrid.Children.Add($tb)
        [void]$hdrGrid.Children.Add($btnCloseWin)

        # 실시간 DWM 썸네일이 합성되는 슬롯 (200x118)
        $thumbBox = New-Object System.Windows.Controls.Border
        $thumbBox.Width = 200
        $thumbBox.Height = 118
        $thumbBox.Background = (Get-FrozenBrush "#090E1A")
        $thumbBox.CornerRadius = New-Object System.Windows.CornerRadius(4)

        [void]$cardStack.Children.Add($hdrGrid)
        [void]$cardStack.Children.Add($thumbBox)
        $card.Child = $cardStack

        $card.Tag = @{ Hwnd = [long]$w.Hwnd; SwWin = $swWin }
        $card.Add_MouseEnter({
            param($s, $e)
            $s.Background = (Get-FrozenBrush "#283A56")
            $s.BorderBrush = (Get-FrozenBrush "#38BDF8")
        })
        $card.Add_MouseLeave({
            param($s, $e)
            $s.Background = (Get-FrozenBrush "#1E293B")
            $s.BorderBrush = (Get-FrozenBrush "#334155")
        })
        $card.Add_MouseLeftButtonUp({
            param($s, $e)
            try {
                $t = $s.Tag
                [void][SystemToolsHelper]::ActivateWindow($t.Hwnd)
                if ($null -ne $t.SwWin) { $t.SwWin.Close() }
            } catch {}
        })

        [void]$thumbSlots.Add(@{ Box = $thumbBox; Hwnd = [long]$w.Hwnd })
        [void]$pnlThumbs.Children.Add($card)
    }

    $btnNew.Tag = @{ Path = [string]$Item.Path; SwWin = $swWin }
    $btnNew.Add_Click({
        param($s, $e)
        try {
            $t = $s.Tag
            if (-not [string]::IsNullOrWhiteSpace($t.Path) -and (Test-Path -LiteralPath $t.Path)) {
                Start-DockAppNormal $t.Path
            }
            if ($null -ne $t.SwWin) { $t.SwWin.Close() }
        } catch {}
    })

    $swWin.Tag = @{ DockCtx = $DockCtx; Anchor = $AnchorBtn; Slots = $thumbSlots; ThumbIds = $thumbIds }
    $swWin.Add_KeyDown({
        param($s, $e)
        if ($e.Key -eq [System.Windows.Input.Key]::Escape) { $s.Close() }
    })
    $swWin.Add_MouseEnter({
        param($s, $e)
        $dc = $s.Tag.DockCtx
        if ($null -ne $dc) {
            $dc.LastActiveUtc = [DateTime]::UtcNow
            if ($null -ne $dc.PreviewCloseTimer) { $dc.PreviewCloseTimer.Stop() }
        }
    })
    $swWin.Add_MouseLeave({
        param($s, $e)
        $dc = $s.Tag.DockCtx
        if ($null -ne $dc -and $null -ne $dc.ScheduleClosePreviewFn) {
            & $dc.ScheduleClosePreviewFn $dc
        }
    })
    $swWin.Add_Closed({
        param($s, $e)
        try {
            foreach ($tid in @($s.Tag.ThumbIds)) {
                [SystemToolsHelper]::UnregisterLiveThumbnail([long]$tid)
            }
            $s.Tag.ThumbIds.Clear()
            $dc = $s.Tag.DockCtx
            if ($null -ne $dc) {
                $dc.SwitcherOpen = $false
                $dc.SwitcherWin = $null
                $dc.SwitcherProcName = ""
                $dc.LastActiveUtc = [DateTime]::UtcNow
            }
        } catch {}
    })
    $swWin.Add_ContentRendered({
        param($s, $e)
        try {
            $dc = $s.Tag.DockCtx
            $ab = $s.Tag.Anchor
            $destHwnd = (New-Object System.Windows.Interop.WindowInteropHelper($s)).Handle.ToInt64()
            $swRect = [SystemToolsHelper]::GetWindowPhysicalRect($destHwnd)

            # 멀티 모니터 지원: 해당 독이 위치한 모니터의 물리 영역 기준으로 정확히 배치
            $scr = if ($null -ne $dc -and $null -ne $dc.TargetScreen) { $dc.TargetScreen } else { [System.Windows.Forms.Screen]::PrimaryScreen }
            $sArea = if ($null -ne $dc -and $dc.HideTaskbarCompletely) { $scr.Bounds } else { $scr.WorkingArea }

            if ($null -ne $swRect -and $swRect.Length -eq 4) {
                $swPhysW = $swRect[2] - $swRect[0]
                $swPhysH = $swRect[3] - $swRect[1]
                $centerPxX = $sArea.Left + [int]($sArea.Width / 2)
                $topAnchorPxY = $sArea.Bottom - 80
                if ($null -ne $ab) {
                    $ptScr = $ab.PointToScreen((New-Object System.Windows.Point(($ab.ActualWidth / 2), 0)))
                    $centerPxX = [int][Math]::Round($ptScr.X)
                    $topAnchorPxY = [int][Math]::Round($ptScr.Y)
                }
                $pxLeft = [int][Math]::Round($centerPxX - ($swPhysW / 2.0))
                $pxLeft = [Math]::Max($sArea.Left + 8, [Math]::Min($sArea.Right - $swPhysW - 8, $pxLeft))
                $pxTop  = [Math]::Max($sArea.Top + 8, $topAnchorPxY - $swPhysH - 12)
                [void][SystemToolsHelper]::MoveWindowPhysical($destHwnd, $pxLeft, $pxTop)
            } else {
                $wa = [System.Windows.SystemParameters]::WorkArea
                $centerX = $wa.Left + ($wa.Width / 2)
                $topAnchor = $dc.Win.Top
                if ($null -ne $ab -and $null -ne $dc.Win) {
                    $ptScr = $ab.PointToScreen((New-Object System.Windows.Point(($ab.ActualWidth / 2), 0)))
                    $src = [System.Windows.PresentationSource]::FromVisual($dc.Win)
                    if ($null -ne $src -and $null -ne $src.CompositionTarget) {
                        $ptDip = $src.CompositionTarget.TransformFromDevice.Transform($ptScr)
                        $centerX = $ptDip.X
                        $topAnchor = $ptDip.Y
                    }
                }
                $left = $centerX - ($s.ActualWidth / 2)
                $left = [Math]::Max($wa.Left + 6, [Math]::Min($wa.Right - $s.ActualWidth - 6, $left))
                $top  = [Math]::Max($wa.Top + 6, $topAnchor - $s.ActualHeight - 10)
                $s.Left = $left
                $s.Top  = $top
            }

            [SystemToolsHelper]::SetWindowRoundedCorners($destHwnd)

            $swSrc = [System.Windows.PresentationSource]::FromVisual($s)
            $toDev = if ($null -ne $swSrc -and $null -ne $swSrc.CompositionTarget) { $swSrc.CompositionTarget.TransformToDevice } else { [System.Windows.Media.Matrix]::Identity }

            foreach ($sl in @($s.Tag.Slots)) {
                try {
                    $box = $sl.Box
                    $relTopLeft = $box.TransformToAncestor($s).Transform((New-Object System.Windows.Point(0, 0)))
                    $relBotRight = $box.TransformToAncestor($s).Transform((New-Object System.Windows.Point($box.ActualWidth, $box.ActualHeight)))
                    $p1 = $toDev.Transform($relTopLeft)
                    $p2 = $toDev.Transform($relBotRight)
                    $tid = [SystemToolsHelper]::RegisterLiveThumbnail($destHwnd, [long]$sl.Hwnd, [int][Math]::Round($p1.X), [int][Math]::Round($p1.Y), [int][Math]::Round($p2.X), [int][Math]::Round($p2.Y))
                    if ($tid -ne 0) { [void]$s.Tag.ThumbIds.Add($tid) }
                } catch {}
            }
        } catch {}
    })

    $DockCtx.SwitcherOpen     = $true
    $DockCtx.SwitcherWin      = $swWin
    $DockCtx.SwitcherProcName = $normProc
    $DockCtx.LastActiveUtc    = [DateTime]::UtcNow
    $swWin.Show()
}

function Get-WpfIconFromPath([string]$FilePath) {
    try {
        if ([string]::IsNullOrWhiteSpace($FilePath) -or (-not (Test-Path -LiteralPath $FilePath))) { return $null }
        $cacheKey = $FilePath.Trim().ToLowerInvariant()
        if ($null -ne $SyncHash.IconCache -and $SyncHash.IconCache.ContainsKey($cacheKey)) {
            return $SyncHash.IconCache[$cacheKey]
        }
        Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue
        $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($FilePath)
        if ($null -eq $ico) { return $null }
        $bmp = $ico.ToBitmap()
        $hBmp = $bmp.GetHbitmap()
        try {
            $src = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHBitmap(
                $hBmp,
                [IntPtr]::Zero,
                [System.Windows.Int32Rect]::Empty,
                [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions()
            )
            $src.Freeze()
            if ($null -ne $SyncHash.IconCache) { $SyncHash.IconCache[$cacheKey] = $src }
            return $src
        } finally {
            if ($hBmp -ne [IntPtr]::Zero) { try { [void][SystemToolsHelper]::DeleteObject($hBmp) } catch {} }
            try { $bmp.Dispose() } catch {}
            try { $ico.Dispose() } catch {}
        }
    } catch {
        return $null
    }
}

function Get-InstalledDockCandidates {
    $seen = @{}
    $res  = New-Object System.Collections.ArrayList
    $roots = @(
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs",
        "$env:APPDATA\Microsoft\Windows\Start Menu\Programs",
        [Environment]::GetFolderPath("Desktop"),
        [Environment]::GetFolderPath("CommonDesktopDirectory")
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_) }

    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch {}

    foreach ($r in $roots) {
        $lnks = @(Get-ChildItem -LiteralPath $r -Recurse -Filter "*.lnk" -File -ErrorAction SilentlyContinue)
        foreach ($lf in $lnks) {
            $name = [System.IO.Path]::GetFileNameWithoutExtension($lf.Name)
            if ($name -match '(?i)uninstall|제거|readme|help|도움말|manual|website') { continue }
            $targetPath = $lf.FullName
            if ($null -ne $shell) {
                try {
                    $sc = $shell.CreateShortcut($lf.FullName)
                    if ($sc -and $sc.TargetPath -and (Test-Path -LiteralPath $sc.TargetPath) -and ($sc.TargetPath -match '\.exe$')) {
                        $targetPath = $sc.TargetPath
                    }
                } catch {}
            }
            $key = $name.ToLowerInvariant()
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                [void]$res.Add([PSCustomObject]@{
                    Name = $name
                    Path = $targetPath
                    Type = "설치된 앱"
                })
            }
        }
    }
    if ($null -ne $shell) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell) } catch {} }

    # 기본 Windows 유틸리티 보강
    foreach ($bi in @(
        @{ Name = "파일 탐색기"; Path = "$env:SystemRoot\explorer.exe" },
        @{ Name = "메모장";      Path = "$env:SystemRoot\System32\notepad.exe" },
        @{ Name = "계산기";      Path = "$env:SystemRoot\System32\calc.exe" },
        @{ Name = "작업 관리자"; Path = "$env:SystemRoot\System32\Taskmgr.exe" },
        @{ Name = "명령 프롬프트"; Path = "$env:SystemRoot\System32\cmd.exe" }
    )) {
        $k = $bi.Name.ToLowerInvariant()
        if ((Test-Path -LiteralPath $bi.Path) -and (-not $seen.ContainsKey($k))) {
            $seen[$k] = $true
            [void]$res.Add([PSCustomObject]@{ Name = $bi.Name; Path = $bi.Path; Type = "Windows 기본" })
        }
    }
    return @($res | Sort-Object Name)
}

function Show-DockAppPicker {
    param($DockCtx)
    [xml]$dockPickXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="앱 독에 프로그램 추가"
        Width="560" Height="490" WindowStartupLocation="CenterScreen" ResizeMode="CanResizeWithGrip"
        Topmost="True"
        Background="{DynamicResource BrushWindowBg}" Foreground="{DynamicResource BrushTextPrimary}" FontFamily="Malgun Gothic">
    <Grid Margin="14">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="하단 앱 독(Dock)에 추가할 프로그램을 선택하세요" FontSize="14.5" FontWeight="Bold" Foreground="{DynamicResource BrushTextPrimary}"/>
            <TextBlock x:Name="TxtDockPickStatus" Text="설치된 앱을 검색해 더블클릭하거나 [선택 앱 추가]로 여러 개를 연속 추가할 수 있습니다." FontSize="11.5" Foreground="{DynamicResource BrushTextSecondary}" Margin="0,2,0,0"/>
        </StackPanel>

        <Grid Grid.Row="1" Margin="0,0,0,8">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <TextBlock Grid.Column="0" Text="앱 검색:" VerticalAlignment="Center" FontSize="12" FontWeight="Bold" Margin="0,0,8,0" Foreground="{DynamicResource BrushTextSecondary}"/>
            <TextBox x:Name="TxtDockSearch" Grid.Column="1" Height="30" Padding="8,4" FontSize="12"
                     Background="{DynamicResource BrushTabActiveBg}" Foreground="{DynamicResource BrushTextPrimary}" BorderBrush="{DynamicResource BrushControlBorder}"/>
        </Grid>

        <ListView x:Name="LstDockPick" Grid.Row="2" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" Background="{DynamicResource BrushTabActiveBg}">
            <ListView.View>
                <GridView>
                    <GridViewColumn Header="프로그램 이름" Width="190" DisplayMemberBinding="{Binding Name}"/>
                    <GridViewColumn Header="구분" Width="85" DisplayMemberBinding="{Binding Type}"/>
                    <GridViewColumn Header="경로" Width="235" DisplayMemberBinding="{Binding Path}"/>
                </GridView>
            </ListView.View>
        </ListView>

        <Grid Grid.Row="3" Margin="0,10,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0" Orientation="Horizontal">
                <Button x:Name="BtnPickFile" Content="직접 파일 찾기" Width="104" Height="32" Margin="0,0,6,0"
                        Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontSize="11.5" FontWeight="Bold" BorderThickness="0"/>
                <Button x:Name="BtnPickFolder" Content="폴더 추가" Width="78" Height="32"
                        Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontSize="11.5" FontWeight="Bold" BorderThickness="0"/>
            </StackPanel>
            <StackPanel Grid.Column="2" Orientation="Horizontal">
                <Button x:Name="BtnPickAdd" Content="선택 앱 추가" Width="102" Height="32" Margin="0,0,6,0"
                        Background="{DynamicResource BrushAccentPrimary}" Foreground="{DynamicResource BrushAccentForeground}" FontSize="12" FontWeight="Bold" BorderThickness="0"/>
                <Button x:Name="BtnPickClose" Content="닫기" Width="66" Height="32"
                        Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontSize="11.5" FontWeight="SemiBold" BorderThickness="0"/>
            </StackPanel>
        </Grid>
    </Grid>
</Window>
"@

    $pRdr = New-Object System.Xml.XmlNodeReader $dockPickXaml
    $pDlg = [Windows.Markup.XamlReader]::Load($pRdr)
    Apply-WindowTheme $pDlg

    $allApps = Get-InstalledDockCandidates
    $pCtx = @{
        Dlg       = $pDlg
        DockCtx   = $DockCtx
        AllApps   = $allApps
        TxtStatus = $pDlg.FindName("TxtDockPickStatus")
        TxtBox    = $pDlg.FindName("TxtDockSearch")
        List    = $pDlg.FindName("LstDockPick")
        BtnAdd  = $pDlg.FindName("BtnPickAdd")
        BtnFile = $pDlg.FindName("BtnPickFile")
        BtnFld  = $pDlg.FindName("BtnPickFolder")
        BtnCls  = $pDlg.FindName("BtnPickClose")
    }
    $pCtx.List.ItemsSource = $allApps
    $pCtx.TxtBox.Tag  = $pCtx
    $pCtx.List.Tag    = $pCtx
    $pCtx.BtnAdd.Tag  = $pCtx
    $pCtx.BtnFile.Tag = $pCtx
    $pCtx.BtnFld.Tag  = $pCtx
    $pCtx.BtnCls.Tag  = $pCtx

    $pCtx.TxtBox.Add_TextChanged({
        param($s, $e)
        $c = $s.Tag
        $q = $s.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($q)) {
            $c.List.ItemsSource = $c.AllApps
        } else {
            $c.List.ItemsSource = @($c.AllApps | Where-Object { $_.Name.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or $_.Path.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })
        }
    })

    $addSelectedFn = {
        param($c)
        $sel = $c.List.SelectedItem
        if ($null -eq $sel) {
            [System.Windows.MessageBox]::Show("추가할 프로그램을 목록에서 먼저 선택해 주세요.", "안내", "OK", "Information")
            return
        }
        [void]$c.DockCtx.Items.Add([PSCustomObject]@{ Name = [string]$sel.Name; Path = [string]$sel.Path })
        Save-DockItems $c.DockCtx.Items
        & $c.DockCtx.RenderFn $c.DockCtx
        Write-UiLog "[앱 독] '$($sel.Name)' 추가 완료"
        if ($null -ne $c.TxtStatus) {
            $c.TxtStatus.Text = "✓ '$($sel.Name)' 추가 완료! (현재 독 앱: $($c.DockCtx.Items.Count)개 — 계속 추가할 수 있습니다)"
        }
    }
    $pCtx.AddFn = $addSelectedFn

    $pCtx.BtnAdd.Add_Click({
        param($s, $e)
        $c = $s.Tag
        & $c.AddFn $c
    })
    $pCtx.List.Add_MouseDoubleClick({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c.List.SelectedItem) { & $c.AddFn $c }
    })
    $pCtx.BtnFile.Add_Click({
        param($s, $e)
        $c = $s.Tag
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        try {
            $ofd.Title = "독에 추가할 실행 파일(.exe / .lnk)을 선택하세요"
            $ofd.Filter = "실행 파일 및 바로가기 (*.exe;*.lnk;*.bat)|*.exe;*.lnk;*.bat|모든 파일 (*.*)|*.*"
            if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $fp = $ofd.FileName
                $nm = [System.IO.Path]::GetFileNameWithoutExtension($fp)
                [void]$c.DockCtx.Items.Add([PSCustomObject]@{ Name = $nm; Path = $fp })
                Save-DockItems $c.DockCtx.Items
                & $c.DockCtx.RenderFn $c.DockCtx
                Write-UiLog "[앱 독] '$nm' 파일 추가 완료"
                if ($null -ne $c.TxtStatus) {
                    $c.TxtStatus.Text = "✓ '$nm' 파일 추가 완료! (현재 독 앱: $($c.DockCtx.Items.Count)개 — 계속 추가 가능)"
                }
            }
        } catch {} finally { $ofd.Dispose() }
    })
    $pCtx.BtnFld.Add_Click({
        param($s, $e)
        $c = $s.Tag
        $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
        try {
            $fbd.Description = "독에 바로가기로 추가할 폴더를 선택하세요"
            if ($fbd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $fp = $fbd.SelectedPath
                $nm = Split-Path -Path $fp -Leaf
                if ([string]::IsNullOrWhiteSpace($nm)) { $nm = $fp }
                [void]$c.DockCtx.Items.Add([PSCustomObject]@{ Name = $nm; Path = $fp })
                Save-DockItems $c.DockCtx.Items
                & $c.DockCtx.RenderFn $c.DockCtx
                Write-UiLog "[앱 독] '$nm' 폴더 추가 완료"
                if ($null -ne $c.TxtStatus) {
                    $c.TxtStatus.Text = "✓ '$nm' 폴더 추가 완료! (현재 독 앱: $($c.DockCtx.Items.Count)개 — 계속 추가 가능)"
                }
            }
        } catch {} finally { $fbd.Dispose() }
    })
    $pCtx.BtnCls.Add_Click({
        param($s, $e)
        $s.Tag.Dlg.Close()
    })

    $pDlg.ShowDialog() | Out-Null
}

function Show-DockSpotlightLauncher {
    param($DockCtx)
    if ($null -ne $SyncHash.SpotlightWin -and $SyncHash.SpotlightWin.IsVisible) {
        try { $SyncHash.SpotlightWin.Close() } catch {}
        $SyncHash.SpotlightWin = $null
        return
    }

    [xml]$spotXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="빠른 실행 (Spotlight)"
        Width="560" SizeToContent="Height" MaxHeight="480"
        WindowStartupLocation="Manual"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        FontFamily="Malgun Gothic">
    <Border Background="#F50F172A" BorderBrush="#8838BDF8" BorderThickness="1.4" CornerRadius="14" Padding="14,12" Margin="10">
        <Border.Effect>
            <DropShadowEffect Color="#000000" BlurRadius="24" ShadowDepth="6" Opacity="0.65"/>
        </Border.Effect>
        <StackPanel>
            <Grid Margin="0,0,0,8">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock Grid.Column="0" Text="🔍" FontSize="18" VerticalAlignment="Center" Margin="2,0,10,0"/>
                <TextBox x:Name="TxtSpotQuery" Grid.Column="1" Height="34" FontSize="15.5" FontWeight="SemiBold"
                         Background="#1E293B" Foreground="#F8FAFC" CaretBrush="#38BDF8"
                         BorderBrush="#334155" BorderThickness="1" Padding="10,5" VerticalContentAlignment="Center"/>
                <TextBlock Grid.Column="2" Text="Alt+Space" Foreground="#64748B" FontSize="10.5" FontWeight="Bold"
                           VerticalAlignment="Center" Margin="8,0,2,0"/>
            </Grid>
            <TextBlock x:Name="TxtSpotHint" Text="앱 이름 · Windows 도구 · 수식(예: 1280*1.1) 입력  |  Enter: 일반 실행 · Ctrl+Enter: 관리자 실행 · Esc: 닫기"
                       Foreground="#94A3B8" FontSize="10.5" Margin="2,0,2,6"/>
            <ListBox x:Name="LstSpotResults" MaxHeight="310" Background="#162033" Foreground="#F1F5F9"
                     BorderBrush="#334155" BorderThickness="1" FontSize="12.5" Padding="3"
                     ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
        </StackPanel>
    </Border>
</Window>
"@

    $spRdr = New-Object System.Xml.XmlNodeReader $spotXaml
    $spWin = [Windows.Markup.XamlReader]::Load($spRdr)

    try {
        $wa = [System.Windows.SystemParameters]::WorkArea
        $spWin.Left = $wa.Left + [Math]::Max(8, [Math]::Floor(($wa.Width - $spWin.Width) / 2))
        $spWin.Top  = $wa.Top + [Math]::Max(24, [Math]::Floor($wa.Height * 0.16))
        $spWin.Add_ContentRendered({
            param($s, $e)
            try {
                $curScr = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position)
                $sArea = $curScr.WorkingArea
                $sh = (New-Object System.Windows.Interop.WindowInteropHelper($s)).Handle.ToInt64()
                $sr = [SystemToolsHelper]::GetWindowPhysicalRect($sh)
                if ($null -ne $sr -and $sr.Length -eq 4) {
                    $sw = $sr[2] - $sr[0]
                    $tx = $sArea.Left + [Math]::Max(8, [int][Math]::Floor(($sArea.Width - $sw) / 2.0))
                    $ty = $sArea.Top + [Math]::Max(24, [int][Math]::Floor($sArea.Height * 0.16))
                    [void][SystemToolsHelper]::MoveWindowPhysical($sh, $tx, $ty)
                }
            } catch {}
        })
    } catch {}

    # 설치된 앱 목록 캐시 (최초 1회 스캔 후 즉시 재사용)
    if ($null -eq $SyncHash.SpotlightCache -or $SyncHash.SpotlightCache.Count -eq 0) {
        $allCands = New-Object System.Collections.ArrayList
        foreach ($qItem in @(
            @{ Name = "Windows 설정";      Path = "ms-settings:";             Type = "시스템"; IsUri = $true },
            @{ Name = "제어판";            Path = "control.exe";              Type = "시스템"; IsUri = $false },
            @{ Name = "장치 관리자";       Path = "devmgmt.msc";              Type = "시스템"; IsUri = $false },
            @{ Name = "디스크 관리";       Path = "diskmgmt.msc";             Type = "시스템"; IsUri = $false },
            @{ Name = "서비스 관리";       Path = "services.msc";             Type = "시스템"; IsUri = $false },
            @{ Name = "작업 관리자";       Path = "$env:SystemRoot\System32\Taskmgr.exe"; Type = "시스템"; IsUri = $false },
            @{ Name = "PowerShell";        Path = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"; Type = "도구"; IsUri = $false },
            @{ Name = "명령 프롬프트 (CMD)"; Path = "$env:SystemRoot\System32\cmd.exe"; Type = "도구"; IsUri = $false },
            @{ Name = "그림판";            Path = "mspaint.exe";              Type = "도구"; IsUri = $false },
            @{ Name = "캡처 도구";         Path = "ms-screenclip:";           Type = "도구"; IsUri = $true },
            @{ Name = "휴지통 열기";       Path = "shell:RecycleBinFolder";   Type = "시스템"; IsUri = $true }
        )) {
            [void]$allCands.Add([PSCustomObject]@{
                Display = "[$($qItem.Type)]  $($qItem.Name)"
                Name    = $qItem.Name
                Path    = $qItem.Path
                IsUri   = $qItem.IsUri
                IsCalc  = $false
            })
        }
        foreach ($app in @(Get-InstalledDockCandidates)) {
            [void]$allCands.Add([PSCustomObject]@{
                Display = "[$($app.Type)]  $($app.Name)"
                Name    = [string]$app.Name
                Path    = [string]$app.Path
                IsUri   = $false
                IsCalc  = $false
            })
        }
        $SyncHash.SpotlightCache = @($allCands.ToArray())
    }

    $txtQ = $spWin.FindName("TxtSpotQuery")
    $lstR = $spWin.FindName("LstSpotResults")
    $lstR.DisplayMemberPath = "Display"

    $spCtx = @{
        Win     = $spWin
        DockCtx = $DockCtx
        TxtQ    = $txtQ
        LstR    = $lstR
        Items   = $SyncHash.SpotlightCache
        SyncHash = $SyncHash
    }
    $spWin.Tag = $spCtx
    $txtQ.Tag  = $spCtx
    $lstR.Tag  = $spCtx

    $filterSpot = {
        param($sc)
        $q = $sc.TxtQ.Text.Trim()
        $sc.LstR.Items.Clear()

        # 수식 계산기 지원 (예: 1280*1.1 또는 =25000/12)
        $expr = $q.TrimStart('=').Trim()
        if ($expr -match '^[\d\s\+\-\*\/\(\)\.]+$' -and $expr -match '[\+\-\*\/]') {
            try {
                $dt = New-Object System.Data.DataTable
                $val = $dt.Compute($expr, $null)
                if ($null -ne $val) {
                    $valStr = [string]$val
                    [void]$sc.LstR.Items.Add([PSCustomObject]@{
                        Display = "[계산 결과]  $expr  =  $valStr   (Enter: 클립보드 복사)"
                        Name    = $valStr
                        Path    = $valStr
                        IsUri   = $false
                        IsCalc  = $true
                    })
                }
            } catch {}
        }

        $cnt = 0
        foreach ($it in $sc.Items) {
            if ([string]::IsNullOrWhiteSpace($q) -or $it.Name.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or $it.Path.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                [void]$sc.LstR.Items.Add($it)
                $cnt++
                if ($cnt -ge 18) { break }
            }
        }
        if ($sc.LstR.Items.Count -gt 0) { $sc.LstR.SelectedIndex = 0 }
    }
    $spCtx.FilterFn = $filterSpot

    $execSpot = {
        param($sc, [bool]$asAdmin = $false)
        $sel = $sc.LstR.SelectedItem
        if ($null -eq $sel) { return }
        try {
            if ($sel.IsCalc) {
                [System.Windows.Clipboard]::SetText([string]$sel.Path)
                $sc.Win.Close()
                return
            }
            $p = [string]$sel.Path
            if ($sel.IsUri -or $p -match '^(ms-|shell:)' -or ($p -notmatch '[\\/]')) {
                if ($asAdmin) { Start-Process -FilePath $p -Verb RunAs } else { Start-Process -FilePath "explorer.exe" -ArgumentList ('"' + $p + '"') }
            } elseif ($asAdmin) {
                Start-DockAppAdmin $p
            } else {
                Start-DockAppNormal $p
            }
            $sc.Win.Close()
        } catch {
            try { Start-Process -FilePath ([string]$sel.Path) } catch {}
            try { $sc.Win.Close() } catch {}
        }
    }
    $spCtx.ExecFn = $execSpot

    $txtQ.Add_TextChanged({ param($s, $e); & $s.Tag.FilterFn $s.Tag })
    $txtQ.Add_PreviewKeyDown({
        param($s, $e)
        $sc = $s.Tag
        if ($e.Key -eq [System.Windows.Input.Key]::Escape) {
            $sc.Win.Close(); $e.Handled = $true
        } elseif ($e.Key -eq [System.Windows.Input.Key]::Down) {
            if ($sc.LstR.Items.Count -gt 0) {
                $sc.LstR.SelectedIndex = [Math]::Min($sc.LstR.Items.Count - 1, $sc.LstR.SelectedIndex + 1)
                $sc.LstR.ScrollIntoView($sc.LstR.SelectedItem)
            }
            $e.Handled = $true
        } elseif ($e.Key -eq [System.Windows.Input.Key]::Up) {
            if ($sc.LstR.Items.Count -gt 0) {
                $sc.LstR.SelectedIndex = [Math]::Max(0, $sc.LstR.SelectedIndex - 1)
                $sc.LstR.ScrollIntoView($sc.LstR.SelectedItem)
            }
            $e.Handled = $true
        } elseif ($e.Key -eq [System.Windows.Input.Key]::Enter) {
            $isCtrl = (([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0)
            & $sc.ExecFn $sc $isCtrl
            $e.Handled = $true
        }
    })
    $lstR.Add_MouseDoubleClick({
        param($s, $e)
        $isCtrl = (([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0)
        & $s.Tag.ExecFn $s.Tag $isCtrl
    })
    $spWin.Add_Deactivated({ param($s, $e); try { $s.Close() } catch {} })
    $spWin.Add_Closed({
        param($s, $e)
        try {
            $sc = $s.Tag
            if ($null -ne $sc -and $null -ne $sc.SyncHash) { $sc.SyncHash.SpotlightWin = $null }
            if ($null -ne $sc -and $null -ne $sc.DockCtx) {
                $sc.DockCtx.DialogOpen = $false
                $sc.DockCtx.LastActiveUtc = [DateTime]::UtcNow
            }
        } catch {}
    })

    if ($null -ne $DockCtx) {
        $DockCtx.DialogOpen = $true
        $DockCtx.LastActiveUtc = [DateTime]::UtcNow
    }
    $SyncHash.SpotlightWin = $spWin
    & $filterSpot $spCtx
    $spWin.Show()
    try { $spWin.Activate() | Out-Null; $txtQ.Focus() | Out-Null } catch {}
}

function Test-AutoDockScheduled {
    try {
        # Get-ScheduledTask(CIM/WMI) 호출 지연(0.5~2초) 제거: TaskCache 레지스트리/Tasks 파일 직접 조회 (< 0.1ms)
        if (Test-Path -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\TaskCache\Tree\Win11_Optimizer_AutoDock") { return $true }
        if (Test-Path -LiteralPath "$env:SystemRoot\System32\Tasks\Win11_Optimizer_AutoDock") { return $true }
        return $false
    } catch { return $false }
}

function Set-AutoDockStartup([bool]$Enable) {
    $taskName = "Win11_Optimizer_AutoDock"
    if ($Enable) {
        $curProc = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        if ($curProc -match 'Win11_Optimizer_Pro\.exe$') {
            $action = New-ScheduledTaskAction -Execute $curProc -Argument "-DockOnly" -WorkingDirectory (Split-Path -Path $curProc -Parent)
        } else {
            $guiPs1 = Join-Path $ScriptDir "Win11_Optimizer_GUI.ps1"
            $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$guiPs1`" -DockOnly" -WorkingDirectory $ScriptDir
        }
        $trigger   = New-ScheduledTaskTrigger -AtLogOn
        $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
        $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description "Windows 로그인 시 Win11_Optimizer_Pro 하단 앱 독(Dock) 자동 실행" -Force -ErrorAction Stop | Out-Null
        return $true
    } else {
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
        return $false
    }
}

function New-SingleMonitorAppDock {
    param(
        [System.Windows.Forms.Screen]$TargetScreen,
        [bool]$IsPrimaryInstance = $true,
        [switch]$ModalMode
    )
    if ($null -eq $TargetScreen) { $TargetScreen = [System.Windows.Forms.Screen]::PrimaryScreen }

    [xml]$dockXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="App Dock"
        SizeToContent="WidthAndHeight"
        WindowStartupLocation="Manual" Left="-32000" Top="-32000"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize" AllowDrop="True"
        FontFamily="Malgun Gothic">
    <Grid x:Name="DockOuterGrid">
    <StackPanel x:Name="DockRootStack" Margin="14,6,14,8" Opacity="1">
        <StackPanel.RenderTransform>
            <TranslateTransform x:Name="DockEntryTrans" Y="0"/>
        </StackPanel.RenderTransform>

        <!-- 호버 시 아이콘 위에 부드럽게 나타나는 플로팅 앱 이름 배지 -->
        <Border x:Name="BdrDockHoverPill" HorizontalAlignment="Center" Margin="0,0,0,8"
                Background="#E60F172A" BorderBrush="#8838BDF8" BorderThickness="1" CornerRadius="10" Padding="10,3" Opacity="0">
            <TextBlock x:Name="TxtDockHoverName" Text="" Foreground="#F8FAFC" FontSize="11.5" FontWeight="Bold"/>
        </Border>

        <!-- macOS 글래스 독 캡슐 본체 -->
        <Border x:Name="DockGlassCapsule" CornerRadius="20" Padding="14,10,14,8" BorderThickness="1.3">
            <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                    <GradientStop Color="#E81E293B" Offset="0.0"/>
                    <GradientStop Color="#F00F172A" Offset="0.55"/>
                    <GradientStop Color="#F5090E1A" Offset="1.0"/>
                </LinearGradientBrush>
            </Border.Background>
            <Border.BorderBrush>
                <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                    <GradientStop Color="#AA7DD3FC" Offset="0.0"/>
                    <GradientStop Color="#5538BDF8" Offset="0.5"/>
                    <GradientStop Color="#331E293B" Offset="1.0"/>
                </LinearGradientBrush>
            </Border.BorderBrush>
            <Border.Effect>
                <DropShadowEffect Color="#000000" BlurRadius="22" ShadowDepth="6" Opacity="0.55"/>
            </Border.Effect>
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                <StackPanel x:Name="PnlDockItems" Orientation="Horizontal" VerticalAlignment="Center"/>
                <TextBlock x:Name="TxtDockEmptyHint" Text="우클릭하여 프로그램 추가" Foreground="#94A3B8" FontSize="11.5" FontWeight="SemiBold"
                           VerticalAlignment="Center" Margin="8,4" Visibility="Collapsed"/>
                <Border x:Name="SepDockRunning" Width="1.2" Height="32" Background="#475569" Margin="6,0,6,0" CornerRadius="1" Visibility="Collapsed"/>
                <StackPanel x:Name="PnlDockRunning" Orientation="Horizontal" VerticalAlignment="Center"/>
                <Border Width="1.2" Height="36" Background="#475569" Margin="8,0,6,0" CornerRadius="1"/>
                <Border x:Name="SlotDockSearch" Background="Transparent" Padding="3,0,4,0">
                    <Button x:Name="BtnDockSearch" Content="🔍" Width="44" Height="44"
                            Background="#0F766E" Foreground="White" BorderBrush="#2DD4BF" BorderThickness="1"
                            FontSize="17" FontWeight="Bold" Cursor="Hand" ToolTip="Spotlight 빠른 앱 검색 · 계산기 (Alt + Space)">
                        <Button.RenderTransform>
                            <TransformGroup>
                                <ScaleTransform x:Name="ScDockSearch" ScaleX="1" ScaleY="1"/>
                                <TranslateTransform x:Name="TrDockSearch" Y="0"/>
                            </TransformGroup>
                        </Button.RenderTransform>
                    </Button>
                </Border>
                <Border x:Name="SlotDockVolume" Background="Transparent" Padding="3,0,4,0">
                    <Button x:Name="BtnDockVolume" Content="🔊" Width="44" Height="44"
                            Background="#1E3A8A" Foreground="White" BorderBrush="#60A5FA" BorderThickness="1"
                            FontSize="17" FontWeight="Bold" Cursor="Hand" ToolTip="볼륨 제어 (마우스 휠: 음량 조절 · 좌클릭: 음소거 · 우클릭: 볼륨 믹서)">
                        <Button.RenderTransform>
                            <TransformGroup>
                                <ScaleTransform x:Name="ScDockVolume" ScaleX="1" ScaleY="1"/>
                                <TranslateTransform x:Name="TrDockVolume" Y="0"/>
                            </TransformGroup>
                        </Button.RenderTransform>
                    </Button>
                </Border>
                <Border x:Name="SlotDockTrash" Background="Transparent" Padding="3,0,4,0">
                    <Button x:Name="BtnDockTrash" Content="🗑" Width="44" Height="44"
                            Background="#334155" Foreground="#E2E8F0" BorderBrush="#64748B" BorderThickness="1"
                            FontSize="17" FontWeight="Bold" Cursor="Hand" ToolTip="휴지통 (좌클릭: 열기 · 우클릭: 비우기)">
                        <Button.RenderTransform>
                            <TransformGroup>
                                <ScaleTransform x:Name="ScDockTrash" ScaleX="1" ScaleY="1"/>
                                <TranslateTransform x:Name="TrDockTrash" Y="0"/>
                            </TransformGroup>
                        </Button.RenderTransform>
                    </Button>
                </Border>
                <Border Width="1.2" Height="32" Background="#334155" Margin="4,0,4,0" CornerRadius="1"/>
                <Border x:Name="SlotDockOpenMain" Background="Transparent" Padding="3,0,4,0">
                    <Button x:Name="BtnDockOpenMain" Content="⚙" Width="44" Height="44"
                            Background="#4F46E5" Foreground="White" BorderBrush="#818CF8" BorderThickness="1"
                            FontSize="19" FontWeight="Bold" Cursor="Hand" ToolTip="Win11_Optimizer_Pro 메인 창 열기">
                        <Button.RenderTransform>
                            <TransformGroup>
                                <ScaleTransform x:Name="ScDockOpenMain" ScaleX="1" ScaleY="1"/>
                                <TranslateTransform x:Name="TrDockOpenMain" Y="0"/>
                            </TransformGroup>
                        </Button.RenderTransform>
                    </Button>
                </Border>
                <Border x:Name="SlotDockTaskMgr" Background="Transparent" Padding="3,0,4,0">
                    <Button x:Name="BtnDockTaskMgr" Content="📊" Width="44" Height="44"
                            Background="#0369A1" Foreground="White" BorderBrush="#38BDF8" BorderThickness="1"
                            FontSize="17" FontWeight="Bold" Cursor="Hand" ToolTip="작업 관리자 실행 (Taskmgr.exe)">
                        <Button.RenderTransform>
                            <TransformGroup>
                                <ScaleTransform x:Name="ScDockTaskMgr" ScaleX="1" ScaleY="1"/>
                                <TranslateTransform x:Name="TrDockTaskMgr" Y="0"/>
                            </TransformGroup>
                        </Button.RenderTransform>
                    </Button>
                </Border>
                <Border x:Name="SlotDockReboot" Background="Transparent" Padding="3,0,4,0">
                    <Button x:Name="BtnDockReboot" Content="↻" Width="44" Height="44"
                            Background="#D97706" Foreground="White" BorderBrush="#FBBF24" BorderThickness="1"
                            FontSize="20" FontWeight="Bold" Cursor="Hand" ToolTip="PC 재부팅 (클릭 시 확인)">
                        <Button.RenderTransform>
                            <TransformGroup>
                                <ScaleTransform x:Name="ScDockReboot" ScaleX="1" ScaleY="1"/>
                                <TranslateTransform x:Name="TrDockReboot" Y="0"/>
                            </TransformGroup>
                        </Button.RenderTransform>
                    </Button>
                </Border>
                <Border x:Name="SlotDockShutdown" Background="Transparent" Padding="3,0,2,0">
                    <Button x:Name="BtnDockShutdown" Content="⏻" Width="44" Height="44"
                            Background="#B91C1C" Foreground="White" BorderBrush="#F87171" BorderThickness="1"
                            FontSize="18" FontWeight="Bold" Cursor="Hand" ToolTip="PC 종료 (클릭 시 확인)">
                        <Button.RenderTransform>
                            <TransformGroup>
                                <ScaleTransform x:Name="ScDockShutdown" ScaleX="1" ScaleY="1"/>
                                <TranslateTransform x:Name="TrDockShutdown" Y="0"/>
                            </TransformGroup>
                        </Button.RenderTransform>
                    </Button>
                </Border>
            </StackPanel>
        </Border>
    </StackPanel>
    <!-- 자동 숨김 상태에서 마우스오버 시 독을 다시 띄우는 최하단 감지 바 (넓은 감지 범위) -->
    <Border x:Name="DockHotZone" VerticalAlignment="Bottom" HorizontalAlignment="Stretch"
            MinWidth="540" Height="22" Background="#01000000" Visibility="Collapsed" Cursor="Hand"
            ToolTip="마우스를 올리면 앱 독이 다시 나타납니다">
        <Border Width="96" Height="3.5" VerticalAlignment="Bottom" Margin="0,0,0,1"
                CornerRadius="2" Background="#9938BDF8"/>
    </Border>
    </Grid>
</Window>
"@

    $dRdr = New-Object System.Xml.XmlNodeReader $dockXaml
    $dWin = [Windows.Markup.XamlReader]::Load($dRdr)

    $dockItems = New-Object System.Collections.ArrayList
    foreach ($di in @(Load-DockItems)) {
        if ($null -ne $di -and ($di.Path -is [string]) -and (-not [string]::IsNullOrWhiteSpace($di.Path))) {
            [void]$dockItems.Add([PSCustomObject]@{ Name = [string]$di.Name; Path = [string]$di.Path })
        }
    }
    $dockCfg = Load-DockSettings
    $dCtx = @{
        Win        = $dWin
        RootStack  = $dWin.FindName("DockRootStack")
        HotZone    = $dWin.FindName("DockHotZone")
        Capsule    = $dWin.FindName("DockGlassCapsule")
        HoverPill  = $dWin.FindName("BdrDockHoverPill")
        HoverName  = $dWin.FindName("TxtDockHoverName")
        EntryTrans = $dWin.FindName("DockEntryTrans")
        Panel      = $dWin.FindName("PnlDockItems")
        SepRunning = $dWin.FindName("SepDockRunning")
        PanelRunning = $dWin.FindName("PnlDockRunning")
        LastRunningSig = ""
        EmptyHint  = $dWin.FindName("TxtDockEmptyHint")
        SlotSearch   = $dWin.FindName("SlotDockSearch")
        SlotVolume   = $dWin.FindName("SlotDockVolume")
        SlotTrash    = $dWin.FindName("SlotDockTrash")
        BtnSearch    = $dWin.FindName("BtnDockSearch")
        BtnVolume    = $dWin.FindName("BtnDockVolume")
        BtnTrash     = $dWin.FindName("BtnDockTrash")
        ScSearch     = $dWin.FindName("ScDockSearch")
        TrSearch     = $dWin.FindName("TrDockSearch")
        ScVolume     = $dWin.FindName("ScDockVolume")
        TrVolume     = $dWin.FindName("TrDockVolume")
        ScTrash      = $dWin.FindName("ScDockTrash")
        TrTrash      = $dWin.FindName("TrDockTrash")
        SlotOpenMain = $dWin.FindName("SlotDockOpenMain")
        SlotTaskMgr  = $dWin.FindName("SlotDockTaskMgr")
        SlotReboot   = $dWin.FindName("SlotDockReboot")
        SlotShut     = $dWin.FindName("SlotDockShutdown")
        BtnOpenMain  = $dWin.FindName("BtnDockOpenMain")
        BtnTaskMgr = $dWin.FindName("BtnDockTaskMgr")
        BtnReboot  = $dWin.FindName("BtnDockReboot")
        BtnShut    = $dWin.FindName("BtnDockShutdown")
        ScOpenMain = $dWin.FindName("ScDockOpenMain")
        TrOpenMain = $dWin.FindName("TrDockOpenMain")
        ScTaskMgr  = $dWin.FindName("ScDockTaskMgr")
        TrTaskMgr  = $dWin.FindName("TrDockTaskMgr")
        ScReboot   = $dWin.FindName("ScDockReboot")
        TrReboot   = $dWin.FindName("TrDockReboot")
        ScShut     = $dWin.FindName("ScDockShutdown")
        TrShut     = $dWin.FindName("TrDockShutdown")
        Items      = $dockItems
        SlotRefs   = (New-Object System.Collections.ArrayList)
        SyncHash   = $SyncHash
        ScriptDir  = $ScriptDir
        ModalMode  = [bool]$ModalMode
        TargetScreen          = $TargetScreen
        ScreenDeviceName      = [string]$TargetScreen.DeviceName
        IsPrimaryInstance     = [bool]$IsPrimaryInstance
        AutoHide              = [bool]$dockCfg.AutoHide
        AutoHideDelaySec      = [double]$dockCfg.AutoHideDelaySec
        HideTaskbarCompletely = [bool]$dockCfg.HideTaskbarCompletely
        IsHidden         = $false
        MenuOpen         = $false
        SwitcherOpen      = $false
        SwitcherWin       = $null
        SwitcherProcName  = ""
        PreviewHoverTimer = $null
        PreviewCloseTimer = $null
        PendingPreview    = $null
        DialogOpen       = $false
        IsDragging       = $false
        LastActiveUtc    = [DateTime]::UtcNow
        TimerTick        = 0
        IdleTimer        = $null
    }
    $dWin.Tag = $dCtx

    # 메인 열기 버튼에 앱 아이콘 적용 (추출 성공 시)
    $curAppExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $mainIconSrc = if ($curAppExe -match 'Win11_Optimizer_Pro\.exe$') { Get-WpfIconFromPath $curAppExe } else { Get-WpfIconFromPath (Join-Path $ScriptDir "optimizer.ico") }
    if ($null -ne $mainIconSrc) {
        $mImg = New-Object System.Windows.Controls.Image
        $mImg.Source = $mainIconSrc; $mImg.Width = 28; $mImg.Height = 28
        $dCtx.BtnOpenMain.Content = $mImg
    }

    # 작업 관리자 버튼 실제 아이콘 적용 (추출 성공 시)
    $tmIcon = Get-WpfIconFromPath "$env:SystemRoot\System32\Taskmgr.exe"
    if ($null -ne $tmIcon) {
        $tmImg = New-Object System.Windows.Controls.Image
        $tmImg.Source = $tmIcon; $tmImg.Width = 28; $tmImg.Height = 28
        $dCtx.BtnTaskMgr.Content = $tmImg
    }

    # 기본 내장 메인 창 / 작업 관리자 / PC 재부팅 / PC 종료 버튼 호버 애니메이션 및 클릭 핸들러
    $dCtx.BtnSearch.RenderTransformOrigin   = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnVolume.RenderTransformOrigin   = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnTrash.RenderTransformOrigin    = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnOpenMain.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnTaskMgr.RenderTransformOrigin  = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnReboot.RenderTransformOrigin   = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnShut.RenderTransformOrigin     = New-Object System.Windows.Point(0.5, 0.9)
    $tagSearch   = @{ Ctx = $dCtx; Scale = $dCtx.ScSearch;   Trans = $dCtx.TrSearch;   Label = "빠른 검색 (Alt+Space)"; Kind = "Search" }
    $tagVolume   = @{ Ctx = $dCtx; Scale = $dCtx.ScVolume;   Trans = $dCtx.TrVolume;   Label = "볼륨 (휠: 조절 · 클릭: 음소거)"; Kind = "Volume" }
    $tagTrash    = @{ Ctx = $dCtx; Scale = $dCtx.ScTrash;    Trans = $dCtx.TrTrash;    Label = "휴지통"; Kind = "Trash" }
    $tagOpenMain = @{ Ctx = $dCtx; Scale = $dCtx.ScOpenMain; Trans = $dCtx.TrOpenMain; Label = "메인 창 열기"; Kind = "Sys" }
    $tagTaskMgr  = @{ Ctx = $dCtx; Scale = $dCtx.ScTaskMgr;  Trans = $dCtx.TrTaskMgr;  Label = "작업 관리자"; Kind = "Sys" }
    $tagReboot   = @{ Ctx = $dCtx; Scale = $dCtx.ScReboot;   Trans = $dCtx.TrReboot;   Label = "PC 재부팅"; Kind = "Sys" }
    $tagShut     = @{ Ctx = $dCtx; Scale = $dCtx.ScShut;     Trans = $dCtx.TrShut;     Label = "PC 종료"; Kind = "Sys" }
    $dCtx.BtnSearch.Tag    = $tagSearch;   $dCtx.SlotSearch.Tag   = $tagSearch
    $dCtx.BtnVolume.Tag    = $tagVolume;   $dCtx.SlotVolume.Tag   = $tagVolume
    $dCtx.BtnTrash.Tag     = $tagTrash;    $dCtx.SlotTrash.Tag    = $tagTrash
    $dCtx.BtnOpenMain.Tag  = $tagOpenMain; $dCtx.SlotOpenMain.Tag = $tagOpenMain
    $dCtx.BtnTaskMgr.Tag   = $tagTaskMgr;  $dCtx.SlotTaskMgr.Tag  = $tagTaskMgr
    $dCtx.BtnReboot.Tag    = $tagReboot;   $dCtx.SlotReboot.Tag   = $tagReboot
    $dCtx.BtnShut.Tag      = $tagShut;     $dCtx.SlotShut.Tag     = $tagShut
    # 변형되지 않는 고정 외곽 Border 슬롯에 호버 이벤트를 연결해 우측 시스템/유틸 버튼 경계 진동 방지
    foreach ($sysSlot in @($dCtx.SlotSearch, $dCtx.SlotVolume, $dCtx.SlotTrash, $dCtx.SlotOpenMain, $dCtx.SlotTaskMgr, $dCtx.SlotReboot, $dCtx.SlotShut)) {
        $sysSlot.Add_MouseEnter({
            param($s, $e)
            try {
                $t = $s.Tag
                $dur = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(160))
                $ease = New-Object System.Windows.Media.Animation.BackEase; $ease.Amplitude = 0.3; $ease.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
                $aSx = New-Object System.Windows.Media.Animation.DoubleAnimation(1.28, $dur); $aSx.EasingFunction = $ease
                $aSy = New-Object System.Windows.Media.Animation.DoubleAnimation(1.28, $dur); $aSy.EasingFunction = $ease
                $aTy = New-Object System.Windows.Media.Animation.DoubleAnimation(-9.0, $dur); $aTy.EasingFunction = $ease
                $t.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $aSx)
                $t.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $aSy)
                $t.Trans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $aTy)
                if ($t.Kind -eq "Trash") {
                    $rb = [SystemToolsHelper]::GetRecycleBinStats()
                    if ($rb[0] -gt 0) {
                        $mb = [Math]::Round($rb[1] / 1MB, 1)
                        $t.Ctx.HoverName.Text = "휴지통 ($($rb[0])개 · ${mb} MB)"
                    } else {
                        $t.Ctx.HoverName.Text = "휴지통 (비어 있음)"
                    }
                } else {
                    $t.Ctx.HoverName.Text = $t.Label
                }
                $t.Ctx.HoverPill.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, $dur)))
                if ($null -ne $t.Ctx.SwitcherWin -and $t.Ctx.SwitcherWin.IsVisible) {
                    try { $t.Ctx.SwitcherWin.Close() } catch {}
                }
            } catch {}
        })
        $sysSlot.Add_MouseLeave({
            param($s, $e)
            try {
                $t = $s.Tag
                $dur = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(180))
                $t.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, $dur)))
                $t.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, $dur)))
                $t.Trans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(0.0, $dur)))
                $t.Ctx.HoverPill.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(0.0, $dur)))
            } catch {}
        })
    }

    # Spotlight 빠른 검색 · 볼륨 휠/음소거 · 휴지통 핸들러
    $dCtx.BtnSearch.Add_Click({
        param($s, $e)
        Show-DockSpotlightLauncher -DockCtx $s.Tag.Ctx
    })
    $dCtx.BtnVolume.Add_Click({
        param($s, $e)
        try {
            [SystemToolsHelper]::AdjustVolume(0)
            $s.Content = if ($s.Content -eq "🔊") { "🔇" } else { "🔊" }
        } catch {}
    })
    $dCtx.SlotVolume.Add_PreviewMouseWheel({
        param($s, $e)
        try {
            $step = if ($e.Delta -gt 0) { 2 } else { -2 }
            [SystemToolsHelper]::AdjustVolume($step)
            if ($null -ne $s.Tag.Ctx.BtnVolume) { $s.Tag.Ctx.BtnVolume.Content = "🔊" }
            $e.Handled = $true
        } catch {}
    })
    $dCtx.BtnVolume.Add_MouseRightButtonUp({
        param($s, $e)
        try { Start-Process -FilePath "explorer.exe" -ArgumentList "ms-settings:apps-volume"; $e.Handled = $true } catch {}
    })
    $dCtx.BtnTrash.Add_Click({
        param($s, $e)
        try { Start-Process -FilePath "explorer.exe" -ArgumentList "shell:RecycleBinFolder" } catch {}
    })
    $dCtx.BtnTrash.Add_MouseRightButtonUp({
        param($s, $e)
        try {
            $c = $s.Tag.Ctx
            $rb = [SystemToolsHelper]::GetRecycleBinStats()
            $cm = New-Object System.Windows.Controls.ContextMenu
            $cm.Tag = $c
            $cm.Add_Opened({ param($ms, $me); if ($null -ne $ms.Tag) { $ms.Tag.MenuOpen = $true; $ms.Tag.LastActiveUtc = [DateTime]::UtcNow } })
            $cm.Add_Closed({ param($ms, $me); if ($null -ne $ms.Tag) { $ms.Tag.MenuOpen = $false; $ms.Tag.LastActiveUtc = [DateTime]::UtcNow } })

            $miOpenRb = New-Object System.Windows.Controls.MenuItem
            $miOpenRb.Header = "📂  휴지통 열기"
            $miOpenRb.Add_Click({ try { Start-Process -FilePath "explorer.exe" -ArgumentList "shell:RecycleBinFolder" } catch {} })
            [void]$cm.Items.Add($miOpenRb)

            $miEmptyRb = New-Object System.Windows.Controls.MenuItem
            $mb = [Math]::Round($rb[1] / 1MB, 1)
            $miEmptyRb.Header = if ($rb[0] -gt 0) { "🗑  휴지통 비우기 ($($rb[0])개 · ${mb} MB)" } else { "🗑  휴지통 비우기 (비어 있음)" }
            $miEmptyRb.IsEnabled = ($rb[0] -gt 0)
            $miEmptyRb.Tag = @{ Ctx = $c; Count = $rb[0]; Mb = $mb }
            $miEmptyRb.Add_Click({
                param($ms, $me)
                $rt = $ms.Tag
                $ans = [System.Windows.MessageBox]::Show("휴지통의 $($rt.Count)개 항목(약 $($rt.Mb) MB)을 영구 삭제하시겠습니까?", "휴지통 비우기 확인", "YesNo", "Question")
                if ($ans -eq "Yes") {
                    if ([SystemToolsHelper]::EmptyRecycleBinNow()) {
                        if (-not $rt.Ctx.ModalMode) { Write-UiLog "[앱 독 휴지통] $($rt.Count)개 항목(약 $($rt.Mb) MB)을 비웠습니다." }
                    }
                }
            })
            [void]$cm.Items.Add($miEmptyRb)

            $cm.PlacementTarget = $s
            $cm.IsOpen = $true
            $e.Handled = $true
        } catch {}
    })
    $dCtx.BtnOpenMain.Add_Click({
        param($s, $e)
        $c = $s.Tag.Ctx
        if ($null -ne $c) { Open-MainWindowOrRelaunch -SyncRef $c.SyncHash -BaseDir $c.ScriptDir -ForceRelaunch $c.ModalMode }
    })
    $dCtx.BtnTaskMgr.Add_Click({
        try { Start-Process -FilePath "taskmgr.exe" -ErrorAction Stop } catch {
            [System.Windows.MessageBox]::Show("작업 관리자 실행 실패: $($_.Exception.Message)", "오류", "OK", "Error")
        }
    })
    $dCtx.BtnReboot.Add_Click({
        $ans = [System.Windows.MessageBox]::Show("지금 PC를 재부팅하시겠습니까?`n(저장하지 않은 작업은 모두 닫힙니다.)", "PC 재부팅 확인", "YesNo", "Question")
        if ($ans -eq "Yes") {
            Write-UiLog "[앱 독 전원] 사용자 요청으로 시스템을 재부팅합니다..."
            try { Restart-Computer -Force -ErrorAction Stop } catch { Write-UiLog "[오류] 재부팅 실패: $($_.Exception.Message)" }
        }
    })
    $dCtx.BtnShut.Add_Click({
        $ans = [System.Windows.MessageBox]::Show("지금 PC를 완전히 종료하시겠습니까?`n(저장하지 않은 작업은 모두 닫힙니다.)", "PC 종료 확인", "YesNo", "Warning")
        if ($ans -eq "Yes") {
            Write-UiLog "[앱 독 전원] 사용자 요청으로 시스템을 종료합니다..."
            try { Stop-Computer -Force -ErrorAction Stop } catch { Write-UiLog "[오류] 시스템 종료 실패: $($_.Exception.Message)" }
        }
    })

    # 전용 우클릭 컨텍스트 메뉴 생성기 (아이콘 위 / 독 배경 위 공통 지원)
    $buildDockMenuFn = {
        param($c, $targetItem, [int]$targetIdx)
        $cm = New-Object System.Windows.Controls.ContextMenu
        $cm.Tag = $c
        $cm.Add_Opened({
            param($s, $e)
            if ($null -ne $s.Tag) { $s.Tag.MenuOpen = $true; $s.Tag.LastActiveUtc = [DateTime]::UtcNow }
        })
        $cm.Add_Closed({
            param($s, $e)
            if ($null -ne $s.Tag) { $s.Tag.MenuOpen = $false; $s.Tag.LastActiveUtc = [DateTime]::UtcNow }
        })

        if ($null -ne $targetItem) {
            $miRun = New-Object System.Windows.Controls.MenuItem
            $miRun.Header = "▶  '$($targetItem.Name)' 새 창으로 실행 (일반)"
            $miRun.FontWeight = [System.Windows.FontWeights]::Bold
            $miRun.Tag = @{ Item = $targetItem }
            $miRun.Add_Click({
                param($s, $e)
                try {
                    $p = [string]$s.Tag.Item.Path
                    Start-DockAppNormal $p
                } catch {}
            })
            [void]$cm.Items.Add($miRun)

            $miRunAdmin = New-Object System.Windows.Controls.MenuItem
            $miRunAdmin.Header = "🛡  '$($targetItem.Name)' 관리자 권한으로 실행"
            $miRunAdmin.Tag = @{ Item = $targetItem }
            $miRunAdmin.Add_Click({
                param($s, $e)
                try {
                    $p = [string]$s.Tag.Item.Path
                    Start-DockAppAdmin $p
                } catch {}
            })
            [void]$cm.Items.Add($miRunAdmin)

            if ($targetIdx -gt 0) {
                $miLeft = New-Object System.Windows.Controls.MenuItem
                $miLeft.Header = "◀  왼쪽으로 이동"
                $miLeft.Tag = @{ Ctx = $c; Idx = $targetIdx }
                $miLeft.Add_Click({
                    param($s, $e)
                    $t = $s.Tag; $i = $t.Idx
                    if ($i -gt 0 -and $i -lt $t.Ctx.Items.Count) {
                        $tmp = $t.Ctx.Items[$i - 1]
                        $t.Ctx.Items[$i - 1] = $t.Ctx.Items[$i]
                        $t.Ctx.Items[$i] = $tmp
                        Save-DockItems $t.Ctx.Items
                        & $t.Ctx.RenderFn $t.Ctx
                    }
                })
                [void]$cm.Items.Add($miLeft)
            }
            if ($targetIdx -ge 0 -and $targetIdx -lt ($c.Items.Count - 1)) {
                $miRight = New-Object System.Windows.Controls.MenuItem
                $miRight.Header = "▶  오른쪽으로 이동"
                $miRight.Tag = @{ Ctx = $c; Idx = $targetIdx }
                $miRight.Add_Click({
                    param($s, $e)
                    $t = $s.Tag; $i = $t.Idx
                    if ($i -ge 0 -and $i -lt ($t.Ctx.Items.Count - 1)) {
                        $tmp = $t.Ctx.Items[$i + 1]
                        $t.Ctx.Items[$i + 1] = $t.Ctx.Items[$i]
                        $t.Ctx.Items[$i] = $tmp
                        Save-DockItems $t.Ctx.Items
                        & $t.Ctx.RenderFn $t.Ctx
                    }
                })
                [void]$cm.Items.Add($miRight)
            }

            $miDel = New-Object System.Windows.Controls.MenuItem
            $miDel.Header = "✕  '$($targetItem.Name)' 독에서 제거"
            $miDel.Tag = @{ Ctx = $c; Item = $targetItem }
            $miDel.Add_Click({
                param($s, $e)
                $t = $s.Tag
                $t.Ctx.Items.Remove($t.Item)
                Save-DockItems $t.Ctx.Items
                & $t.Ctx.RenderFn $t.Ctx
                Write-UiLog "[앱 독] '$($t.Item.Name)' 아이콘 제거됨"
            })
            [void]$cm.Items.Add($miDel)
            [void]$cm.Items.Add((New-Object System.Windows.Controls.Separator))
        }

        $miAdd = New-Object System.Windows.Controls.MenuItem
        $miAdd.Header = "＋  프로그램 추가 (검색 · 파일 · 폴더)"
        $miAdd.Tag = $c
        $miAdd.Add_Click({
            param($s, $e)
            $ctxRef = $s.Tag
            if ($null -ne $ctxRef) { $ctxRef.DialogOpen = $true }
            try { Show-DockAppPicker -DockCtx $ctxRef } finally {
                if ($null -ne $ctxRef) { $ctxRef.DialogOpen = $false; $ctxRef.LastActiveUtc = [DateTime]::UtcNow }
            }
        })
        [void]$cm.Items.Add($miAdd)

        $miAutoHide = New-Object System.Windows.Controls.MenuItem
        $miAutoHide.Header = if ($c.AutoHide) { "✓  앱 독 자동 숨김 ($($c.AutoHideDelaySec)초 후 숨김 / 마우스오버): ON" } else { "👁  앱 독 자동 숨김 ($($c.AutoHideDelaySec)초 후 숨김 / 마우스오버): OFF" }
        $miAutoHide.Tag = $c
        $miAutoHide.Add_Click({
            param($s, $e)
            $ctxRef = $s.Tag
            if ($null -ne $ctxRef) {
                $ctxRef.AutoHide = (-not $ctxRef.AutoHide)
                Save-DockSettings $ctxRef.AutoHide $ctxRef.AutoHideDelaySec $ctxRef.HideTaskbarCompletely
                $ctxRef.LastActiveUtc = [DateTime]::UtcNow
                if (-not $ctxRef.AutoHide -and $ctxRef.IsHidden -and $null -ne $ctxRef.ShowDockFn) {
                    & $ctxRef.ShowDockFn $ctxRef
                }
                if (-not $ctxRef.ModalMode) {
                    Write-UiLog "[앱 독] 앱 독 자동 숨김 -> $(if ($ctxRef.AutoHide) { "ON ($($ctxRef.AutoHideDelaySec)초 후 숨김 · 마우스오버 복귀)" } else { 'OFF (항상 표시)' })"
                }
            }
        })
        [void]$cm.Items.Add($miAutoHide)

        $isTbHide = $false
        try { $isTbHide = [SystemToolsHelper]::GetTaskbarAutoHide() } catch {}
        $miTb = New-Object System.Windows.Controls.MenuItem
        $miTb.Header = if ($isTbHide) { "✓  작업 표시줄 자동 숨기기: ON (클릭하여 해제)" } else { "⬇  작업 표시줄 자동 숨기기: OFF (클릭하여 켜기)" }
        $miTb.Tag = $c
        $miTb.Add_Click({
            param($s, $e)
            try {
                $ctxRef = $s.Tag
                $curHide = [SystemToolsHelper]::GetTaskbarAutoHide()
                $newHide = [SystemToolsHelper]::SetTaskbarAutoHide(-not $curHide)
                Write-UiLog "[앱 독] Windows 작업 표시줄 자동 숨기기 -> $(if ($newHide) { 'ON (자동 숨김)' } else { 'OFF (항상 표시)' })"
                Start-Sleep -Milliseconds 150
                if ($null -ne $ctxRef -and $null -ne $ctxRef.RecenterFn) { & $ctxRef.RecenterFn $ctxRef.Win }
            } catch {
                Write-UiLog "[오류] 작업 표시줄 자동 숨기기 변경 실패: $($_.Exception.Message)"
            }
        })
        [void]$cm.Items.Add($miTb)

        $isTbFullHide = $false
        try { $isTbFullHide = (-not [SystemToolsHelper]::IsTaskbarVisible()) } catch {}
        $miTbFull = New-Object System.Windows.Controls.MenuItem
        $miTbFull.Header = if ($isTbFullHide) { "✓  작업 표시줄 완전 숨김 (독 단독): ON (클릭하여 복원)" } else { "🙈  작업 표시줄 완전 숨김 (독 종료 시 자동 복원): OFF" }
        $miTbFull.Tag = $c
        $miTbFull.Add_Click({
            param($s, $e)
            try {
                $ctxRef = $s.Tag
                $curHidden = (-not [SystemToolsHelper]::IsTaskbarVisible())
                $newHidden = (-not $curHidden)
                [void][SystemToolsHelper]::SetTaskbarCompletelyHidden($newHidden)
                $ctxRef.HideTaskbarCompletely = $newHidden
                Save-DockSettings $ctxRef.AutoHide $ctxRef.AutoHideDelaySec $ctxRef.HideTaskbarCompletely
                if (-not $ctxRef.ModalMode) {
                    Write-UiLog "[앱 독] Windows 작업 표시줄 완전 숨김 -> $(if ($newHidden) { 'ON (완전 숨김 · 독 종료 시 자동 복원)' } else { 'OFF (작업 표시줄 복원)' })"
                }
                Start-Sleep -Milliseconds 120
                if ($null -ne $ctxRef -and $null -ne $ctxRef.RecenterFn) { & $ctxRef.RecenterFn $ctxRef.Win }
            } catch {
                Write-UiLog "[오류] 작업 표시줄 완전 숨김 전환 실패: $($_.Exception.Message)"
            }
        })
        [void]$cm.Items.Add($miTbFull)

        $isDockAuto = Test-AutoDockScheduled
        $miDockAuto = New-Object System.Windows.Controls.MenuItem
        $miDockAuto.Header = if ($isDockAuto) { "✓  시작 시 앱 독 자동실행: ON (클릭하여 해제)" } else { "🚀  시작 시 앱 독 자동실행: OFF (클릭하여 등록)" }
        $miDockAuto.Tag = $c
        $miDockAuto.Add_Click({
            param($s, $e)
            try {
                $curOn = Test-AutoDockScheduled
                $newOn = Set-AutoDockStartup (-not $curOn)
                if ($newOn) {
                    if (-not $s.Tag.ModalMode) { Write-UiLog "[앱 독 자동시작] Windows 로그인 시 앱 독 자동 실행 등록 완료 (Win11_Optimizer_AutoDock)" }
                    [System.Windows.MessageBox]::Show("Windows 시작 시 앱 독 자동 실행이 등록되었습니다!`n다음 로그인부터 하단 중앙 앱 독이 자동으로 띄워집니다.", "앱 독 시작 자동실행 등록", "OK", "Information")
                } else {
                    if (-not $s.Tag.ModalMode) { Write-UiLog "[앱 독 자동시작] Windows 로그인 시 앱 독 자동 실행이 해제되었습니다." }
                    [System.Windows.MessageBox]::Show("Windows 시작 시 앱 독 자동 실행이 해제되었습니다.", "앱 독 시작 자동실행 해제", "OK", "Information")
                }
            } catch {
                [System.Windows.MessageBox]::Show("시작 자동실행 설정 실패: $($_.Exception.Message)", "오류", "OK", "Error")
            }
        })
        [void]$cm.Items.Add($miDockAuto)

        [void]$cm.Items.Add((New-Object System.Windows.Controls.Separator))

        $miMain = New-Object System.Windows.Controls.MenuItem
        $miMain.Header = "⚙  메인 창 열기"
        $miMain.Tag = $c
        $miMain.Add_Click({
            param($s, $e)
            $t = $s.Tag
            if ($null -ne $t) { Open-MainWindowOrRelaunch -SyncRef $t.SyncHash -BaseDir $t.ScriptDir -ForceRelaunch $t.ModalMode }
        })
        [void]$cm.Items.Add($miMain)

        $miClose = New-Object System.Windows.Controls.MenuItem
        $miClose.Header = "✕  앱 독 닫기"
        $miClose.Tag = $c
        $miClose.Add_Click({
            param($s, $e)
            Close-AllAppDocks
        })
        [void]$cm.Items.Add($miClose)

        return $cm
    }
    $dCtx.BuildMenuFn = $buildDockMenuFn

    # 독 배경 우클릭 메뉴
    $dWin.Add_MouseRightButtonUp({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c -and $null -ne $c.BuildMenuFn) {
            $cm = & $c.BuildMenuFn $c $null -1
            $cm.PlacementTarget = $s
            $cm.IsOpen = $true
            $e.Handled = $true
        }
    })

    $recenterDock = {
        param($w)
        try {
            $c = $w.Tag
            $scr = $null
            if ($null -ne $c -and (-not [string]::IsNullOrWhiteSpace($c.ScreenDeviceName))) {
                $scr = @([System.Windows.Forms.Screen]::AllScreens | Where-Object { $_.DeviceName -eq $c.ScreenDeviceName } | Select-Object -First 1)[0]
            }
            if ($null -eq $scr -and $null -ne $c -and $null -ne $c.TargetScreen) { $scr = $c.TargetScreen }
            if ($null -eq $scr) { $scr = [System.Windows.Forms.Screen]::PrimaryScreen }
            if ($null -ne $c) { $c.TargetScreen = $scr }

            $sArea = if ($null -ne $c -and $c.HideTaskbarCompletely) { $scr.Bounds } else { $scr.WorkingArea }
            $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($w)).Handle.ToInt64()
            if ($hwnd -ne 0) {
                $wr = [SystemToolsHelper]::GetWindowPhysicalRect($hwnd)
                if ($null -ne $wr -and $wr.Length -eq 4 -and ($wr[2] - $wr[0]) -gt 10 -and ($wr[3] - $wr[1]) -gt 10) {
                    $physW = $wr[2] - $wr[0]
                    $physH = $wr[3] - $wr[1]
                    $tx = $sArea.Left + [Math]::Max(0, [int][Math]::Floor(($sArea.Width - $physW) / 2.0))
                    $ty = [Math]::Max($sArea.Top, $sArea.Bottom - $physH)
                    [void][SystemToolsHelper]::MoveWindowPhysical($hwnd, $tx, $ty)
                    return
                }
            }
            $wa = [System.Windows.SystemParameters]::WorkArea
            $w.Left = $wa.Left + [Math]::Max(0, [Math]::Floor(($wa.Width - $w.ActualWidth) / 2))
            $w.Top  = [Math]::Max($wa.Top, $wa.Bottom - $w.ActualHeight)
        } catch {}
    }
    $dCtx.RecenterFn = $recenterDock

    # 앱 독 자동 숨김 / 마우스오버 복귀 애니메이션
    $showDockFn = {
        param($c)
        if ($null -eq $c) { return }
        $c.LastActiveUtc = [DateTime]::UtcNow
        if (-not $c.IsHidden) { return }
        $c.IsHidden = $false
        try {
            if ($null -ne $c.HotZone)   { $c.HotZone.Visibility = [System.Windows.Visibility]::Collapsed }
            if ($null -ne $c.RootStack) { $c.RootStack.IsHitTestVisible = $true }
            $dur  = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(180))
            $ease = New-Object System.Windows.Media.Animation.CubicEase
            $ease.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
            $aOp = New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, $dur)
            $aUp = New-Object System.Windows.Media.Animation.DoubleAnimation(0.0, $dur)
            $aUp.EasingFunction = $ease
            if ($null -ne $c.RootStack)  { $c.RootStack.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $aOp) }
            if ($null -ne $c.EntryTrans) { $c.EntryTrans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $aUp) }
        } catch {}
    }
    $hideDockFn = {
        param($c)
        if ($null -eq $c -or $c.IsHidden -or (-not $c.AutoHide)) { return }
        $c.IsHidden = $true
        try {
            if ($null -ne $c.HoverPill) { $c.HoverPill.Opacity = 0.0 }
            if ($null -ne $c.RootStack) { $c.RootStack.IsHitTestVisible = $false }
            if ($null -ne $c.HotZone)   { $c.HotZone.Visibility = [System.Windows.Visibility]::Visible }
            $dur  = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(160))
            $ease = New-Object System.Windows.Media.Animation.CubicEase
            $ease.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseIn
            $aOp = New-Object System.Windows.Media.Animation.DoubleAnimation(0.0, $dur)
            $aDn = New-Object System.Windows.Media.Animation.DoubleAnimation(88.0, $dur)
            $aDn.EasingFunction = $ease
            if ($null -ne $c.RootStack)  { $c.RootStack.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $aOp) }
            if ($null -ne $c.EntryTrans) { $c.EntryTrans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $aDn) }
        } catch {}
    }
    $refreshRunningDotsFn = {
        param($c)
        if ($null -eq $c -or $null -eq $c.SlotRefs) { return }
        try {
            $pinnedProcs = @{}
            foreach ($slot in $c.SlotRefs) {
                $pn = [string]$slot.ProcName
                if (-not [string]::IsNullOrWhiteSpace($pn)) { $pinnedProcs[$pn.ToLowerInvariant()] = $true }
                $cnt = 0
                if (-not [string]::IsNullOrWhiteSpace($pn)) {
                    $cnt = @([SystemToolsHelper]::GetWindowsByProcessName($pn)).Count
                }
                $slot.WinCount = $cnt
                if ($cnt -ge 2) {
                    $slot.Dot.Width = 12
                    $slot.Dot.Height = 5
                    $slot.Dot.Fill = (Get-FrozenBrush "#34D399")
                    $slot.Dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
                    $slot.Dot.Opacity = 1.0
                } elseif ($cnt -eq 1) {
                    $slot.Dot.Width = 6
                    $slot.Dot.Height = 6
                    $slot.Dot.Fill = (Get-FrozenBrush "#38BDF8")
                    $slot.Dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
                    $slot.Dot.Opacity = 0.95
                } else {
                    $slot.Dot.Width = 5
                    $slot.Dot.Height = 5
                    $slot.Dot.Fill = (Get-FrozenBrush "#38BDF8")
                    $slot.Dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
                    $slot.Dot.Opacity = 0.0
                }
            }

            # 미등록 실행 중 프로그램 자동 감지 및 동적 섹션(PnlDockRunning) 갱신
            if ($null -ne $c.PanelRunning) {
                $allRunning = @([SystemToolsHelper]::GetAllRunningApps())
                $unpinned = @($allRunning | Where-Object {
                    $null -ne $_ -and (-not [string]::IsNullOrWhiteSpace($_.ProcName)) -and (-not $pinnedProcs.ContainsKey($_.ProcName.ToLowerInvariant()))
                } | Select-Object -First 12)

                $sig = (@($unpinned | ForEach-Object { "$($_.ProcName.ToLowerInvariant()):$($_.WindowCount)" }) -join '|')
                if ($sig -ne $c.LastRunningSig) {
                    $c.LastRunningSig = $sig
                    $c.PanelRunning.Children.Clear()

                    if ($null -ne $c.SepRunning) {
                        $c.SepRunning.Visibility = if ($unpinned.Count -gt 0 -and $c.Items.Count -gt 0) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
                    }

                    foreach ($ra in $unpinned) {
                        $rStack = New-Object System.Windows.Controls.StackPanel
                        $rStack.Orientation = [System.Windows.Controls.Orientation]::Vertical
                        $rStack.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
                        $rStack.Background = [System.Windows.Media.Brushes]::Transparent
                        $rStack.Margin = New-Object System.Windows.Thickness(0)

                        $rBtn = New-Object System.Windows.Controls.Button
                        $rBtn.Width = 44
                        $rBtn.Height = 44
                        $rBtn.Margin = New-Object System.Windows.Thickness(4, 0, 4, 0)
                        $rBtn.Background = (Get-FrozenBrush "#22FFFFFF")
                        $rBtn.BorderBrush = (Get-FrozenBrush "#6634D399")
                        $rBtn.BorderThickness = New-Object System.Windows.Thickness(1)
                        $rBtn.Cursor = [System.Windows.Input.Cursors]::Hand
                        $rBtn.ToolTip = "$($ra.DisplayName) (실행 중 · $($ra.WindowCount)개 창)`n좌클릭: 창 전환 · Shift+클릭: 새 창 · 우클릭: 독에 고정"

                        $rtg = New-Object System.Windows.Media.TransformGroup
                        $rsc = New-Object System.Windows.Media.ScaleTransform(1.0, 1.0)
                        $rtr = New-Object System.Windows.Media.TranslateTransform(0, 0)
                        $rtg.Children.Add($rsc) | Out-Null
                        $rtg.Children.Add($rtr) | Out-Null
                        $rBtn.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0.9)
                        $rBtn.RenderTransform = $rtg

                        $rIcon = Get-WpfIconFromPath $ra.ExePath
                        if ($null -ne $rIcon) {
                            $rImg = New-Object System.Windows.Controls.Image
                            $rImg.Source = $rIcon; $rImg.Width = 30; $rImg.Height = 30
                            $rBtn.Content = $rImg
                        } else {
                            $rlbl = if ($ra.DisplayName.Length -gt 2) { $ra.DisplayName.Substring(0, 2) } else { $ra.DisplayName }
                            $rBtn.Content = $rlbl
                            $rBtn.Foreground = [System.Windows.Media.Brushes]::White
                            $rBtn.FontWeight = [System.Windows.FontWeights]::Bold
                            $rBtn.FontSize = 12
                        }

                        $rDot = New-Object System.Windows.Shapes.Ellipse
                        $rDot.Width  = if ($ra.WindowCount -ge 2) { 12 } else { 6 }
                        $rDot.Height = if ($ra.WindowCount -ge 2) { 5 } else { 6 }
                        $rDot.Fill   = if ($ra.WindowCount -ge 2) { Get-FrozenBrush "#34D399" } else { Get-FrozenBrush "#38BDF8" }
                        $rDot.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
                        $rDot.Margin = New-Object System.Windows.Thickness(0, 4, 0, 0)
                        $rDot.Opacity = 0.95

                        $rItem = [PSCustomObject]@{ Name = [string]$ra.DisplayName; Path = [string]$ra.ExePath }
                        $rTagObj = @{ Ctx = $c; App = $ra; Item = $rItem; Btn = $rBtn; Scale = $rsc; Trans = $rtr }
                        $rBtn.Tag   = $rTagObj
                        $rStack.Tag = $rTagObj

                        # 변형되지 않는 고정 부모($rStack)에 호버 이벤트를 연결해 아이콘 경계 진동(지터) 방지
                        $rStack.Add_MouseEnter({
                            param($s, $e)
                            try {
                                $t = $s.Tag
                                $dur = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(160))
                                $ease = New-Object System.Windows.Media.Animation.BackEase; $ease.Amplitude = 0.3; $ease.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
                                $aSx = New-Object System.Windows.Media.Animation.DoubleAnimation(1.32, $dur); $aSx.EasingFunction = $ease
                                $aSy = New-Object System.Windows.Media.Animation.DoubleAnimation(1.32, $dur); $aSy.EasingFunction = $ease
                                $aTy = New-Object System.Windows.Media.Animation.DoubleAnimation(-10.0, $dur); $aTy.EasingFunction = $ease
                                $t.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $aSx)
                                $t.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $aSy)
                                $t.Trans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $aTy)
                                $t.Ctx.HoverName.Text = if ($t.App.WindowCount -ge 2) { "$($t.App.DisplayName) ($($t.App.WindowCount)개 창)" } else { "$($t.App.DisplayName) (실행 중)" }
                                $t.Ctx.HoverPill.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, $dur)))
                                if ($null -ne $t.Ctx.ScheduleHoverPreviewFn) {
                                    & $t.Ctx.ScheduleHoverPreviewFn $t.Ctx $s $t.Btn $t.Item $t.App.ProcName ([int]$t.App.WindowCount)
                                }
                            } catch {}
                        })
                        $rStack.Add_MouseLeave({
                            param($s, $e)
                            try {
                                $t = $s.Tag
                                $dur = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(180))
                                $t.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, $dur)))
                                $t.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, $dur)))
                                $t.Trans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(0.0, $dur)))
                                $t.Ctx.HoverPill.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(0.0, $dur)))
                                if ($null -ne $t.Ctx.ScheduleClosePreviewFn) {
                                    & $t.Ctx.ScheduleClosePreviewFn $t.Ctx
                                }
                            } catch {}
                        })
                        $rBtn.Add_Click({
                            param($s, $e)
                            try {
                                $t = $s.Tag
                                $t.Ctx.LastActiveUtc = [DateTime]::UtcNow
                                $shiftHeld = (([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0)
                                if (-not $shiftHeld) {
                                    $openWins = @([SystemToolsHelper]::GetWindowsByProcessName($t.App.ProcName))
                                    if ($openWins.Count -ge 2) {
                                        Show-DockWindowSwitcher -DockCtx $t.Ctx -AnchorBtn $s -Item $t.Item -Windows $openWins
                                        return
                                    } elseif ($openWins.Count -eq 1) {
                                        $mb = New-Object System.Windows.Media.Animation.DoubleAnimation(-12.0, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(110))))
                                        $mb.AutoReverse = $true
                                        $t.Trans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $mb)
                                        [void][SystemToolsHelper]::ActivateWindow($openWins[0].Hwnd)
                                        return
                                    }
                                }
                                if (Test-Path -LiteralPath $t.App.ExePath) { Start-DockAppNormal $t.App.ExePath }
                            } catch {}
                        })
                        $rBtn.Add_MouseRightButtonUp({
                            param($s, $e)
                            try {
                                $t = $s.Tag
                                $cm = New-Object System.Windows.Controls.ContextMenu
                                $cm.Tag = $t.Ctx
                                $cm.Add_Opened({ param($ms, $me); if ($null -ne $ms.Tag) { $ms.Tag.MenuOpen = $true; $ms.Tag.LastActiveUtc = [DateTime]::UtcNow } })
                                $cm.Add_Closed({ param($ms, $me); if ($null -ne $ms.Tag) { $ms.Tag.MenuOpen = $false; $ms.Tag.LastActiveUtc = [DateTime]::UtcNow } })

                                $miPin = New-Object System.Windows.Controls.MenuItem
                                $miPin.Header = "📌  '$($t.App.DisplayName)' 독에 고정 (영구 추가)"
                                $miPin.FontWeight = [System.Windows.FontWeights]::Bold
                                $miPin.Tag = $t
                                $miPin.Add_Click({
                                    param($ms, $me)
                                    $rt = $ms.Tag
                                    [void]$rt.Ctx.Items.Add([PSCustomObject]@{ Name = [string]$rt.App.DisplayName; Path = [string]$rt.App.ExePath })
                                    Save-DockItems $rt.Ctx.Items
                                    $rt.Ctx.LastRunningSig = ""
                                    & $rt.Ctx.RenderFn $rt.Ctx
                                    if (-not $rt.Ctx.ModalMode) { Write-UiLog "[앱 독] 실행 중이던 '$($rt.App.DisplayName)'을(를) 독에 고정했습니다." }
                                })
                                [void]$cm.Items.Add($miPin)

                                $miNew = New-Object System.Windows.Controls.MenuItem
                                $miNew.Header = "▶  '$($t.App.DisplayName)' 새 창으로 실행 (일반)"
                                $miNew.Tag = $t.App.ExePath
                                $miNew.Add_Click({ param($ms, $me); try { Start-DockAppNormal $ms.Tag } catch {} })
                                [void]$cm.Items.Add($miNew)

                                $miAdm = New-Object System.Windows.Controls.MenuItem
                                $miAdm.Header = "🛡  '$($t.App.DisplayName)' 관리자 권한으로 실행"
                                $miAdm.Tag = $t.App.ExePath
                                $miAdm.Add_Click({ param($ms, $me); try { Start-DockAppAdmin $ms.Tag } catch {} })
                                [void]$cm.Items.Add($miAdm)

                                $cm.PlacementTarget = $s
                                $cm.IsOpen = $true
                                $e.Handled = $true
                            } catch {}
                        })

                        [void]$rStack.Children.Add($rBtn)
                        [void]$rStack.Children.Add($rDot)
                        [void]$c.PanelRunning.Children.Add($rStack)
                    }

                    $c.Win.UpdateLayout()
                    if ($null -ne $c.RecenterFn) { & $c.RecenterFn $c.Win }
                }
            }
        } catch {}
    }
    $dCtx.ShowDockFn    = $showDockFn
    $dCtx.HideDockFn    = $hideDockFn
    $dCtx.RefreshDotsFn = $refreshRunningDotsFn

    # 다중 창 앱 마우스오버 시 200ms 후 실시간 썸네일 미리보기 표시 / 320ms 유예 후 자동 닫기
    $prevHoverTimer = New-Object System.Windows.Threading.DispatcherTimer
    $prevHoverTimer.Interval = [TimeSpan]::FromMilliseconds(200)
    $prevHoverTimer.Tag = $dCtx
    $dCtx.PreviewHoverTimer = $prevHoverTimer
    $prevHoverTimer.Add_Tick({
        param($s, $e)
        $s.Stop()
        $c = $s.Tag
        if ($null -eq $c -or $null -eq $c.PendingPreview) { return }
        try {
            $pp = $c.PendingPreview
            $c.PendingPreview = $null
            if ($null -ne $pp.HoverTarget -and $pp.HoverTarget.IsMouseOver -and (-not [string]::IsNullOrWhiteSpace([string]$pp.ProcName))) {
                $wins = @([SystemToolsHelper]::GetWindowsByProcessName([string]$pp.ProcName))
                if ($wins.Count -ge 1) {
                    Show-DockWindowSwitcher -DockCtx $c -AnchorBtn $pp.Btn -Item $pp.Item -Windows $wins -ProcName ([string]$pp.ProcName)
                }
            }
        } catch {}
    })

    $prevCloseTimer = New-Object System.Windows.Threading.DispatcherTimer
    $prevCloseTimer.Interval = [TimeSpan]::FromMilliseconds(120)
    $prevCloseTimer.Tag = $dCtx
    $dCtx.PreviewCloseTimer = $prevCloseTimer
    $prevCloseTimer.Add_Tick({
        param($s, $e)
        $s.Stop()
        $c = $s.Tag
        if ($null -eq $c -or $null -eq $c.SwitcherWin) { return }
        try {
            $sw = $c.SwitcherWin
            if (-not $sw.IsVisible) { return }
            $curPt = [System.Windows.Forms.Cursor]::Position
            $dipX = [double]$curPt.X; $dipY = [double]$curPt.Y
            $pSrc = [System.Windows.PresentationSource]::FromVisual($sw)
            if ($null -ne $pSrc -and $null -ne $pSrc.CompositionTarget) {
                $dipPt = $pSrc.CompositionTarget.TransformFromDevice.Transform((New-Object System.Windows.Point($curPt.X, $curPt.Y)))
                $dipX = $dipPt.X; $dipY = $dipPt.Y
            }
            $inSw = ($dipX -ge ($sw.Left - 4) -and $dipX -le ($sw.Left + $sw.ActualWidth + 4) -and
                     $dipY -ge ($sw.Top - 4)  -and $dipY -le ($sw.Top + $sw.ActualHeight + 14))
            $inTargetIcon = ($null -ne $c.SwitcherHoverTarget -and $c.SwitcherHoverTarget.IsMouseOver)
            if (-not $inSw -and (-not $inTargetIcon)) {
                $sw.Close()
            }
        } catch {}
    })

    $dCtx.ScheduleHoverPreviewFn = {
        param($c, $hoverTarget, $btn, $item, [string]$procName, [int]$winCount)
        if ($null -eq $c) { return }
        if ($null -ne $c.PreviewCloseTimer) { $c.PreviewCloseTimer.Stop() }
        if ($null -ne $c.PreviewHoverTimer) { $c.PreviewHoverTimer.Stop() }
        if ($winCount -ge 1 -and (-not [string]::IsNullOrWhiteSpace($procName))) {
            $c.SwitcherHoverTarget = $hoverTarget
            $c.PendingPreview = @{ HoverTarget = $hoverTarget; Btn = $btn; Item = $item; ProcName = $procName }
            $c.PreviewHoverTimer.Start()
        } else {
            $c.PendingPreview = $null
            if ($null -ne $c.SwitcherWin -and $c.SwitcherWin.IsVisible) {
                try { $c.SwitcherWin.Close() } catch {}
            }
        }
    }
    $dCtx.ScheduleClosePreviewFn = {
        param($c)
        if ($null -eq $c) { return }
        if ($null -ne $c.PreviewHoverTimer) { $c.PreviewHoverTimer.Stop() }
        $c.PendingPreview = $null
        if ($null -ne $c.SwitcherWin -and $c.SwitcherWin.IsVisible -and $null -ne $c.PreviewCloseTimer) {
            $c.PreviewCloseTimer.Stop()
            $c.PreviewCloseTimer.Start()
        }
    }

    # macOS 파도(Wave) 확대 애니메이션 함수 (중심 아이콘 1.42x, 좌우 인접 아이콘 1.18x, 나머지 1.0x)
    $animateWaveFn = {
        param($c, [int]$hoverIdx)
        $dur  = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(180))
        $ease = New-Object System.Windows.Media.Animation.BackEase
        $ease.Amplitude = 0.35
        $ease.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut

        for ($i = 0; $i -lt $c.SlotRefs.Count; $i++) {
            $slot = $c.SlotRefs[$i]
            $dist = if ($hoverIdx -lt 0) { 99 } else { [Math]::Abs($i - $hoverIdx) }
            $slot.IsHovered = ($dist -eq 0)
            $tScale = if ($dist -eq 0) { 1.42 } elseif ($dist -eq 1) { 1.18 } else { 1.0 }
            $tY     = if ($dist -eq 0) { -12.0 } elseif ($dist -eq 1) { -5.0 } else { 0.0 }
            $dotOp  = if ($slot.WinCount -gt 0) { 1.0 } else { 0.0 }

            $aSx = New-Object System.Windows.Media.Animation.DoubleAnimation($tScale, $dur)
            $aSy = New-Object System.Windows.Media.Animation.DoubleAnimation($tScale, $dur)
            $aTy = New-Object System.Windows.Media.Animation.DoubleAnimation($tY, $dur)
            $aSx.EasingFunction = $ease; $aSy.EasingFunction = $ease; $aTy.EasingFunction = $ease
            $slot.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $aSx)
            $slot.Scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $aSy)
            $slot.Trans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $aTy)

            $aDot = New-Object System.Windows.Media.Animation.DoubleAnimation($dotOp, $dur)
            $slot.Dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $aDot)
        }

        if ($hoverIdx -ge 0 -and $hoverIdx -lt $c.SlotRefs.Count) {
            $hSlot = $c.SlotRefs[$hoverIdx]
            $c.HoverName.Text = if ($hSlot.WinCount -ge 2) { "$($hSlot.Item.Name) ($($hSlot.WinCount)개 창)" } elseif ($hSlot.WinCount -eq 1) { "$($hSlot.Item.Name) (실행 중)" } else { $hSlot.Item.Name }
            $aPill = New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(140))))
            $c.HoverPill.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $aPill)
        } else {
            $aPill = New-Object System.Windows.Media.Animation.DoubleAnimation(0.0, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(180))))
            $c.HoverPill.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $aPill)
        }
    }
    $dCtx.WaveFn = $animateWaveFn

    $renderDock = {
        param($c)
        if ($null -eq $c -or $null -eq $c.Panel) { return }
        $c.Panel.Children.Clear()
        $c.SlotRefs.Clear()
        $idx = 0
        foreach ($item in @($c.Items)) {
            $curIdx = $idx
            $slotStack = New-Object System.Windows.Controls.StackPanel
            $slotStack.Orientation = [System.Windows.Controls.Orientation]::Vertical
            $slotStack.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
            $slotStack.Background = [System.Windows.Media.Brushes]::Transparent
            $slotStack.Margin = New-Object System.Windows.Thickness(0)

            $btn = New-Object System.Windows.Controls.Button
            $btn.Width = 46
            $btn.Height = 46
            $btn.Margin = New-Object System.Windows.Thickness(5, 0, 5, 0)
            $btn.Background = (Get-FrozenBrush "#28FFFFFF")
            $btn.BorderBrush = (Get-FrozenBrush "#4494A3B8")
            $btn.BorderThickness = New-Object System.Windows.Thickness(1)
            $btn.ToolTip = "$($item.Name)`n$($item.Path)`n(좌클릭: 실행/창 전환 · Shift+클릭: 새 창 · 드래그: 순서 변경 · 우클릭: 독 메뉴)"
            $btn.Cursor = [System.Windows.Input.Cursors]::Hand
            $btn.AllowDrop = $true

            $tg = New-Object System.Windows.Media.TransformGroup
            $sc = New-Object System.Windows.Media.ScaleTransform(1.0, 1.0)
            $tr = New-Object System.Windows.Media.TranslateTransform(0, 0)
            $tg.Children.Add($sc) | Out-Null
            $tg.Children.Add($tr) | Out-Null
            $btn.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0.9)
            $btn.RenderTransform = $tg

            $iconSrc = Get-WpfIconFromPath $item.Path
            if ($null -ne $iconSrc) {
                $img = New-Object System.Windows.Controls.Image
                $img.Source = $iconSrc
                $img.Width = 32
                $img.Height = 32
                $btn.Content = $img
            } else {
                $lbl = if ($item.Name.Length -gt 2) { $item.Name.Substring(0, 2) } else { $item.Name }
                $btn.Content = $lbl
                $btn.Foreground = [System.Windows.Media.Brushes]::White
                $btn.FontWeight = [System.Windows.FontWeights]::Bold
                $btn.FontSize = 12.5
            }

            # 아이콘 하단 시안 글로우 점등 도트
            $dot = New-Object System.Windows.Shapes.Ellipse
            $dot.Width = 5
            $dot.Height = 5
            $dot.Fill = (Get-FrozenBrush "#38BDF8")
            $dot.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
            $dot.Margin = New-Object System.Windows.Thickness(0, 4, 0, 0)
            $dot.Opacity = 0

            $slotObj = @{ Ctx = $c; Item = $item; Index = $curIdx; Btn = $btn; Scale = $sc; Trans = $tr; Dot = $dot; DragStart = $null; ProcName = (Get-DockProcessName $item.Path); WinCount = 0; IsHovered = $false }
            [void]$c.SlotRefs.Add($slotObj)
            $btn.Tag       = $slotObj
            $slotStack.Tag = $slotObj

            # 아이콘 드래그 앤 드롭 순서 변경
            $btn.Add_PreviewMouseLeftButtonDown({
                param($s, $e)
                try { $s.Tag.DragStart = $e.GetPosition($null) } catch {}
            })
            $btn.Add_PreviewMouseMove({
                param($s, $e)
                try {
                    $t = $s.Tag
                    if ($e.LeftButton -eq [System.Windows.Input.MouseButtonState]::Pressed -and $null -ne $t.DragStart) {
                        $curPos = $e.GetPosition($null)
                        if ([Math]::Abs($curPos.X - $t.DragStart.X) -ge 8 -or [Math]::Abs($curPos.Y - $t.DragStart.Y) -ge 8) {
                            $t.DragStart = $null
                            [System.Windows.DragDrop]::DoDragDrop($s, "DOCK_REORDER:$($t.Index)", [System.Windows.DragDropEffects]::Move) | Out-Null
                        }
                    }
                } catch {}
            })
            $btn.Add_Drop({
                param($s, $e)
                try {
                    $t = $s.Tag
                    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::StringFormat)) {
                        $raw = [string]$e.Data.GetData([System.Windows.DataFormats]::StringFormat)
                        if ($raw -match '^DOCK_REORDER:(\d+)$') {
                            $fromIdx = [int]$Matches[1]
                            $toIdx   = [int]$t.Index
                            if ($fromIdx -ne $toIdx -and $fromIdx -ge 0 -and $fromIdx -lt $t.Ctx.Items.Count -and $toIdx -ge 0 -and $toIdx -lt $t.Ctx.Items.Count) {
                                $moved = $t.Ctx.Items[$fromIdx]
                                $t.Ctx.Items.RemoveAt($fromIdx)
                                $t.Ctx.Items.Insert($toIdx, $moved)
                                Save-DockItems $t.Ctx.Items
                                & $t.Ctx.RenderFn $t.Ctx
                            }
                            $e.Handled = $true
                        }
                    }
                } catch {}
            })

            # 변형되지 않는 고정 슬롯($slotStack)에 호버 이벤트를 연결해 아이콘 경계 진동(지터) 방지
            $slotStack.Add_MouseEnter({
                param($s, $e)
                try {
                    $t = $s.Tag
                    & $t.Ctx.WaveFn $t.Ctx $t.Index
                    if ($null -ne $t.Ctx.ScheduleHoverPreviewFn) {
                        & $t.Ctx.ScheduleHoverPreviewFn $t.Ctx $s $t.Btn $t.Item $t.ProcName ([int]$t.WinCount)
                    }
                } catch {}
            })
            $slotStack.Add_MouseLeave({
                param($s, $e)
                try {
                    $t = $s.Tag
                    & $t.Ctx.WaveFn $t.Ctx -1
                    if ($null -ne $t.Ctx.ScheduleClosePreviewFn) {
                        & $t.Ctx.ScheduleClosePreviewFn $t.Ctx
                    }
                } catch {}
            })
            $btn.Add_Click({
                param($s, $e)
                try {
                    $t = $s.Tag
                    $t.Ctx.LastActiveUtc = [DateTime]::UtcNow
                    $p = [string]$t.Item.Path
                    $shiftHeld = (([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0)

                    if (-not $shiftHeld -and (-not [string]::IsNullOrWhiteSpace($t.ProcName))) {
                        $openWins = @([SystemToolsHelper]::GetWindowsByProcessName($t.ProcName))
                        if ($openWins.Count -ge 2) {
                            Show-DockWindowSwitcher -DockCtx $t.Ctx -AnchorBtn $s -Item $t.Item -Windows $openWins
                            return
                        } elseif ($openWins.Count -eq 1) {
                            $miniBounce = New-Object System.Windows.Media.Animation.DoubleAnimation(-12.0, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(110))))
                            $miniBounce.AutoReverse = $true
                            $t.Trans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $miniBounce)
                            [void][SystemToolsHelper]::ActivateWindow($openWins[0].Hwnd)
                            return
                        }
                    }

                    # macOS 클릭 바운스 애니메이션 (새 창 실행)
                    $bounce = New-Object System.Windows.Media.Animation.DoubleAnimation(-22.0, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(160))))
                    $bounce.AutoReverse = $true
                    $bounce.RepeatBehavior = New-Object System.Windows.Media.Animation.RepeatBehavior(1.5)
                    $be = New-Object System.Windows.Media.Animation.SineEase
                    $be.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
                    $bounce.EasingFunction = $be
                    $t.Trans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $bounce)

                    if (-not [string]::IsNullOrWhiteSpace($p) -and (Test-Path -LiteralPath $p)) {
                        Start-DockAppNormal $p
                    } else {
                        [System.Windows.MessageBox]::Show("프로그램 경로를 찾을 수 없습니다:`n$p", "실행 실패", "OK", "Warning")
                    }
                } catch {
                    [System.Windows.MessageBox]::Show("실행 오류: $($_.Exception.Message)", "오류", "OK", "Error")
                }
            })
            $btn.Add_MouseRightButtonUp({
                param($s, $e)
                try {
                    $t = $s.Tag
                    $cm = & $t.Ctx.BuildMenuFn $t.Ctx $t.Item $t.Index
                    $cm.PlacementTarget = $s
                    $cm.IsOpen = $true
                    $e.Handled = $true
                } catch {}
            })

            [void]$slotStack.Children.Add($btn)
            [void]$slotStack.Children.Add($dot)
            [void]$c.Panel.Children.Add($slotStack)
            $idx++
        }
        if ($null -ne $c.EmptyHint) {
            $c.EmptyHint.Visibility = if ($c.Items.Count -eq 0) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
        }
        try {
            $c.Win.UpdateLayout()
            & $c.RecenterFn $c.Win
            $c.LastRunningSig = ""
            if ($null -ne $c.RefreshDotsFn) { & $c.RefreshDotsFn $c }
        } catch {}
    }
    $dCtx.RenderFn = $renderDock

    # 자동 숨김 마우스오버 복귀 및 활동 감지 핸들러
    if ($null -ne $dCtx.HotZone) {
        $dCtx.HotZone.Tag = $dCtx
        $dCtx.HotZone.Add_MouseEnter({
            param($s, $e)
            $c = $s.Tag
            if ($null -ne $c -and $null -ne $c.ShowDockFn) { & $c.ShowDockFn $c }
        })
    }
    $dWin.Add_MouseEnter({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c) {
            $c.LastActiveUtc = [DateTime]::UtcNow
            if ($c.IsHidden -and $null -ne $c.ShowDockFn) { & $c.ShowDockFn $c }
        }
    })
    $dWin.Add_MouseMove({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c) { $c.LastActiveUtc = [DateTime]::UtcNow }
    })

    # 자동 숨김 + 실행 중 창 상태 표시 + 실제 커서 좌표 기반 마우스오버 감지 통합 타이머 (200ms)
    $dockIdleTimer = New-Object System.Windows.Threading.DispatcherTimer
    $dockIdleTimer.Interval = [TimeSpan]::FromMilliseconds(200)
    $dockIdleTimer.Tag = $dCtx
    $dCtx.IdleTimer = $dockIdleTimer
    $dockIdleTimer.Add_Tick({
        param($s, $e)
        $c = $s.Tag
        if ($null -eq $c -or $null -eq $c.Win) { return }
        try {
            $c.TimerTick = ($c.TimerTick + 1) % 10
            if ($c.TimerTick -eq 0 -and (-not $c.IsHidden) -and $null -ne $c.RefreshDotsFn) {
                & $c.RefreshDotsFn $c
            }

            if ($c.AutoHide) {
                # 멀티 모니터 혼합 DPI 환경에서도 100% 정확한 물리 픽셀 좌표 기준 마우스 감지
                $curPt = [System.Windows.Forms.Cursor]::Position
                $pxX = [int]$curPt.X
                $pxY = [int]$curPt.Y

                $scr = if ($null -ne $c.TargetScreen) { $c.TargetScreen } else { [System.Windows.Forms.Screen]::PrimaryScreen }
                $sArea = if ($c.HideTaskbarCompletely) { $scr.Bounds } else { $scr.WorkingArea }
                $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($c.Win)).Handle.ToInt64()
                $wr = if ($hwnd -ne 0) { [SystemToolsHelper]::GetWindowPhysicalRect($hwnd) } else { $null }

                $dLeftPx = if ($null -ne $wr -and $wr.Length -eq 4) { $wr[0] } else { $sArea.Left }
                $dTopPx  = if ($null -ne $wr -and $wr.Length -eq 4) { $wr[1] } else { $sArea.Bottom - 90 }
                $dRightPx = if ($null -ne $wr -and $wr.Length -eq 4) { $wr[2] } else { $sArea.Right }
                $dWPx    = [Math]::Max(300, ($dRightPx - $dLeftPx))

                if (-not $c.IsHidden) {
                    $inDock = ($pxX -ge ($dLeftPx - 16) -and $pxX -le ($dRightPx + 16) -and
                               $pxY -ge ($dTopPx - 18)  -and $pxY -le ($scr.Bounds.Bottom + 48))
                    if ($inDock -or $c.MenuOpen -or $c.SwitcherOpen -or $c.DialogOpen -or $c.IsDragging) {
                        $c.LastActiveUtc = [DateTime]::UtcNow
                    } elseif (([DateTime]::UtcNow - $c.LastActiveUtc).TotalSeconds -ge $c.AutoHideDelaySec) {
                        if ($null -ne $c.HideDockFn) { & $c.HideDockFn $c }
                    }
                } else {
                    # 숨김 상태: 작업 표시줄이 보이면 작업 표시줄 높이(WorkingArea.Bottom) 이하, 숨김/자동숨김이면 화면 최하단 6px에서만 복귀
                    $zoneW = [Math]::Max(620, $dWPx + 140)
                    $zoneCenter = $sArea.Left + ($sArea.Width / 2.0)
                    $zMinX = [Math]::Max($scr.Bounds.Left, [int][Math]::Floor($zoneCenter - ($zoneW / 2.0)))
                    $zMaxX = [Math]::Min($scr.Bounds.Right, [int][Math]::Ceiling($zoneCenter + ($zoneW / 2.0)))
                    $triggerTopY = if ((-not $c.HideTaskbarCompletely) -and (($scr.Bounds.Bottom - $scr.WorkingArea.Bottom) -gt 8)) { $scr.WorkingArea.Bottom } else { $scr.Bounds.Bottom - 6 }
                    $inRevealZone = ($pxX -ge $zMinX -and
                                     $pxX -le $zMaxX -and
                                     $pxY -ge $triggerTopY -and
                                     $pxY -le ($scr.Bounds.Bottom + 4))
                    if ($inRevealZone) {
                        if ($null -ne $c.ShowDockFn) { & $c.ShowDockFn $c }
                    }
                }
            }
        } catch {}
    })

    # 드래그 앤 드롭 시각 피드백 + 자동 등록
    $dWin.Add_DragEnter({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c) {
            $c.IsDragging = $true
            $c.LastActiveUtc = [DateTime]::UtcNow
            if ($c.IsHidden -and $null -ne $c.ShowDockFn) { & $c.ShowDockFn $c }
        }
        if ($null -ne $c -and $null -ne $c.Capsule) {
            $c.Capsule.BorderBrush = (Get-FrozenBrush "#FF38BDF8")
            $c.HoverName.Text = "여기에 놓아 독에 추가하세요!"
            $c.HoverPill.Opacity = 1.0
        }
    })
    $dWin.Add_DragLeave({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c) {
            $c.IsDragging = $false
            $c.LastActiveUtc = [DateTime]::UtcNow
            $c.HoverPill.Opacity = 0.0
        }
    })
    $dWin.Add_Drop({
        param($s, $e)
        try {
            $c = $s.Tag
            $c.IsDragging = $false
            $c.LastActiveUtc = [DateTime]::UtcNow
            $c.HoverPill.Opacity = 0.0
            if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
                $dropped = @($e.Data.GetData([System.Windows.DataFormats]::FileDrop))
                $added = 0
                foreach ($fp in $dropped) {
                    if (Test-Path -LiteralPath $fp) {
                        $nm = [System.IO.Path]::GetFileNameWithoutExtension($fp)
                        if ([string]::IsNullOrWhiteSpace($nm)) { $nm = Split-Path -Path $fp -Leaf }
                        [void]$c.Items.Add([PSCustomObject]@{ Name = $nm; Path = $fp })
                        $added++
                    }
                }
                if ($added -gt 0) {
                    Save-DockItems $c.Items
                    & $c.RenderFn $c
                    Write-UiLog "[앱 독] 드래그 앤 드롭으로 ${added}개 항목을 독에 등록했습니다."
                }
            }
        } catch {}
    })

    $dWin.Add_SizeChanged({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c -and $null -ne $c.RecenterFn) { & $c.RecenterFn $s }
    })

    $dWin.Add_Closed({
        param($s, $e)
        $c = $s.Tag
        if ($null -ne $c) {
            try { if ($null -ne $c.IdleTimer) { $c.IdleTimer.Stop() } } catch {}
            try { if ($null -ne $c.PreviewHoverTimer) { $c.PreviewHoverTimer.Stop() } } catch {}
            try { if ($null -ne $c.PreviewCloseTimer) { $c.PreviewCloseTimer.Stop() } } catch {}
            try { if ($null -ne $c.SwitcherWin) { $c.SwitcherWin.Close() } } catch {}
            if ($c.IsPrimaryInstance) {
                try {
                    $dh = (New-Object System.Windows.Interop.WindowInteropHelper($s)).Handle
                    if ($dh -ne [IntPtr]::Zero) { [void][SystemToolsHelper]::UnregisterHotKey($dh, 9001) }
                } catch {}
            }
        }
        if ($null -ne $c -and $null -ne $c.SyncHash) {
            if ($null -ne $c.SyncHash.DockWindows) {
                try { [void]$c.SyncHash.DockWindows.Remove($s) } catch {}
            }
            if ($c.SyncHash.DockWindow -eq $s) {
                $c.SyncHash.DockWindow = if ($null -ne $c.SyncHash.DockWindows -and $c.SyncHash.DockWindows.Count -gt 0) { $c.SyncHash.DockWindows[0] } else { $null }
            }
            $anyDockAlive = ($null -ne $c.SyncHash.DockWindows -and $c.SyncHash.DockWindows.Count -gt 0)
            if (-not $anyDockAlive) {
                # 안전장치: 모든 앱 독 종료 시 숨겼던 Windows 작업 표시줄 자동 복원
                try {
                    if ($c.HideTaskbarCompletely -or (-not [SystemToolsHelper]::IsTaskbarVisible())) {
                        [void][SystemToolsHelper]::SetTaskbarCompletelyHidden($false)
                    }
                } catch {}
                if ($null -ne $c.SyncHash.BtnToggleDock -and (-not $c.SyncHash.MainWindowClosed)) { $c.SyncHash.BtnToggleDock.Content = "앱 독" }
                if ($c.ModalMode -or $c.SyncHash.MainWindowClosed -or $c.SyncHash.MainWindowHiddenForWidgets) {
                    $hudAlive = ($null -ne $c.SyncHash.HudWindow -and $c.SyncHash.HudWindow.IsVisible)
                    if (-not $hudAlive) {
                        try { [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() } catch {}
                    }
                }
            }
        }
    })

    if ($null -eq $SyncHash.DockWindows) { $SyncHash.DockWindows = New-Object System.Collections.ArrayList }
    [void]$SyncHash.DockWindows.Add($dWin)
    if ($IsPrimaryInstance) {
        $SyncHash.DockWindow = $dWin
        if ($dCtx.HideTaskbarCompletely) {
            try { [void][SystemToolsHelper]::SetTaskbarCompletelyHidden($true) } catch {}
        }
    }
    & $renderDock $dCtx
    $dWin.Opacity = 0.0
    $dCtx.LastActiveUtc = [DateTime]::UtcNow
    $dockIdleTimer.Start()

    # 독 등장 애니메이션 (ContentRendered 시점에 실행해 ModalMode / 일반 Show 모두 지원)
    $dWin.Add_ContentRendered({
        param($s, $e)
        $c = $s.Tag
        try {
            if ($null -ne $c -and $null -ne $c.RecenterFn) { & $c.RecenterFn $s }
            $inDur  = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(280))
            $inEase = New-Object System.Windows.Media.Animation.CubicEase
            $inEase.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
            $aOp = New-Object System.Windows.Media.Animation.DoubleAnimation(0.0, 1.0, $inDur)
            $aUp = New-Object System.Windows.Media.Animation.DoubleAnimation(26.0, 0.0, $inDur)
            $aUp.EasingFunction = $inEase
            $s.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $aOp)
            if ($null -ne $c -and $null -ne $c.EntryTrans) {
                $c.EntryTrans.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $aUp)
            }
            if ($null -ne $c) {
                $c.LastActiveUtc = [DateTime]::UtcNow
                if ($null -ne $c.IdleTimer) { $c.IdleTimer.Start() }
                # 전역 단축키 Alt + Space 등록 (Spotlight 빠른 검색 호출, 주 모니터 독에서만 1회 등록)
                if ($c.IsPrimaryInstance) {
                    try {
                        $dh = (New-Object System.Windows.Interop.WindowInteropHelper($s)).Handle
                        if ($dh -ne [IntPtr]::Zero) {
                            [void][SystemToolsHelper]::RegisterHotKey($dh, 9001, 0x0001, 0x20)
                            $hSrc = [System.Windows.Interop.HwndSource]::FromHwnd($dh)
                            if ($null -ne $hSrc) {
                                $hSrc.AddHook([System.Windows.Interop.HwndSourceHook]{
                                    param($hwnd, $msg, $wParam, $lParam, [ref]$handled)
                                    if ($msg -eq 0x0312 -and $wParam.ToInt32() -eq 9001) {
                                        Show-DockSpotlightLauncher -DockCtx $SyncHash.DockWindow.Tag
                                        $handled = $true
                                    }
                                    return [IntPtr]::Zero
                                })
                            }
                        }
                    } catch {}
                }
            }
        } catch {
            $s.Opacity = 1.0
        }
    })

    $dWin.Show()
    & $recenterDock $dWin
    return $dWin
}

function Toggle-AppDockOverlay {
    param([switch]$ModalMode)
    if (-not $ModalMode -and (Ensure-NativeWidgetsBridge)) {
        $opened = [Win11OptimizerPro.NativeWidgetHost]::ToggleDock()
        if ($opened) {
            Write-UiLog "[앱 독] 순수 C# 네이티브 멀티 모니터 앱 독을 실행했습니다."
        } else {
            Write-UiLog "[앱 독] 전체 모니터 앱 실행 독을 닫았습니다."
        }
        return
    }
    $hasOpen = (($null -ne $SyncHash.DockWindows -and $SyncHash.DockWindows.Count -gt 0) -or ($null -ne $SyncHash.DockWindow -and $SyncHash.DockWindow.IsVisible))
    if (-not $ModalMode -and $hasOpen) {
        Close-AllAppDocks
        if ($null -ne $SyncHash.BtnToggleDock) { $SyncHash.BtnToggleDock.Content = "앱 독" }
        Write-UiLog "[앱 독] 전체 모니터 하단 앱 실행 독을 닫았습니다."
        return
    }

    $allScreens = @([System.Windows.Forms.Screen]::AllScreens)
    if ($allScreens.Count -eq 0) { $allScreens = @([System.Windows.Forms.Screen]::PrimaryScreen) }
    $orderedScreens = @($allScreens | Where-Object { $_.Primary }) + @($allScreens | Where-Object { -not $_.Primary })
    if ($orderedScreens.Count -eq 0) { $orderedScreens = $allScreens }

    for ($si = 0; $si -lt $orderedScreens.Count; $si++) {
        $isPrimary = ($si -eq 0)
        New-SingleMonitorAppDock -TargetScreen $orderedScreens[$si] -IsPrimaryInstance $isPrimary -ModalMode:$ModalMode | Out-Null
    }

    if ($ModalMode) {
        [System.Windows.Threading.Dispatcher]::Run()
    } else {
        if ($null -ne $SyncHash.BtnToggleDock) { $SyncHash.BtnToggleDock.Content = "독 끄기" }
        Write-UiLog "[앱 독] 전체 모니터($($orderedScreens.Count)대) 하단 중앙에 macOS 스타일 플로팅 독을 실행했습니다."
    }
}

$SyncHash.BtnToggleDock.Add_Click({
    Toggle-AppDockOverlay
})
