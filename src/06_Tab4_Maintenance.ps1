# ==============================================================================
# 탭 4: PC 유지보수 & 정밀 최적화 이벤트 및 비동기 작업 (v7.1)
# ==============================================================================
$BtnMaintSelectAll.Add_Click({
    foreach ($cb in $maintCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $true } }
    Set-UiProgress 0 "유지보수 탭: 전체 항목 선택됨"
})

$BtnMaintDeselectAll.Add_Click({
    foreach ($cb in $maintCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $false } }
    Set-UiProgress 0 "유지보수 탭: 전체 항목 해제됨"
})

$BtnMaintASelectAll.Add_Click({
    foreach ($cb in $maintCardACheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $true } }
    Set-UiProgress 0 "카드 [A] 정밀 디스크 · 캐시 클리너: 전체 선택됨"
})

$BtnMaintADeselectAll.Add_Click({
    foreach ($cb in $maintCardACheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $false } }
    Set-UiProgress 0 "카드 [A] 정밀 디스크 · 캐시 클리너: 전체 해제됨"
})

$BtnMaintBSelectAll.Add_Click({
    foreach ($cb in $maintCardBCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $true } }
    Set-UiProgress 0 "카드 [B] 시스템 자가 복구 & 업데이트: 전체 선택됨"
})

$BtnMaintBDeselectAll.Add_Click({
    foreach ($cb in $maintCardBCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $false } }
    Set-UiProgress 0 "카드 [B] 시스템 자가 복구 & 업데이트: 전체 해제됨"
})

$BtnMaintCSelectAll.Add_Click({
    foreach ($cb in $maintCardCCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $true } }
    Set-UiProgress 0 "카드 [C] 부팅 · 백그라운드 · 반응속도 튜닝: 전체 선택됨"
})

$BtnMaintCDeselectAll.Add_Click({
    foreach ($cb in $maintCardCCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $false } }
    Set-UiProgress 0 "카드 [C] 부팅 · 백그라운드 · 반응속도 튜닝: 전체 해제됨"
})

$BtnMaintPresetSafe.Add_Click({
    $ChkCleanWuCache.IsChecked      = $true
    $ChkCleanShaderDo.IsChecked     = $true
    $ChkCleanBrowserCache.IsChecked = $true
    $ChkCleanDumpRecycle.IsChecked  = $true
    $ChkRepairSfcDism.IsChecked     = $false
    $ChkWingetUpgrade.IsChecked     = $false
    $ChkNetStackReset.IsChecked     = $false
    $ChkUltimatePower.IsChecked     = $false
    $ChkMouseNoAccel.IsChecked      = $false
    $ChkDisableMpo.IsChecked        = $false
    $ChkEnableHags.IsChecked        = $false
    $ChkLimitBgApps.IsChecked       = $false
    Set-UiProgress 0 "프리셋 적용: 일상 유지보수 권장 (정밀 캐시·덤프·휴지통 안전 정리)"
    Write-UiLog "[프리셋] '일상 유지보수 권장' 항목이 선택되었습니다."
})

# 비동기 작업 6: 정리 가능 캐시 용량 미리보기 스캔
$SyncHash.BtnScanCleanupSize.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 10 "정리 가능한 디스크 캐시 용량 스캔 중..."
        Bg-Log "=== 정밀 디스크 · 캐시 정리 가능 용량 스캔 시작 ==="
        try {
            $map = Bg-GetCleanupTargetMap
            Bg-Progress 25 "Windows Update 다운로드 캐시 측정 중..."
            [long]$szWu = Bg-GetPathSize $map.WuCache
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 스캔이 중지되었습니다." }

            Bg-Progress 50 "전송 최적화 및 GPU 셰이더 캐시 측정 중..."
            [long]$szShader = Bg-GetPathSize $map.ShaderDo
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 스캔이 중지되었습니다." }

            Bg-Progress 75 "브라우저 캐시(Chrome/Edge/Whale) 측정 중..."
            [long]$szBrowser = Bg-GetPathSize $map.BrowserCache
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 스캔이 중지되었습니다." }

            Bg-Progress 90 "오류 덤프(WER/Minidump) 측정 중..."
            [long]$szDump = Bg-GetPathSize $map.DumpRecycle

            [long]$total = $szWu + $szShader + $szBrowser + $szDump
            $totalStr = Bg-FormatSize $total

            Bg-Log ("  1. Windows Update 캐시   : " + (Bg-FormatSize $szWu))
            Bg-Log ("  2. 전송 최적화·GPU 셰이더 : " + (Bg-FormatSize $szShader))
            Bg-Log ("  3. 브라우저 캐시          : " + (Bg-FormatSize $szBrowser))
            Bg-Log ("  4. 오류 덤프(WER/Dump)   : " + (Bg-FormatSize $szDump))
            Bg-Log "=== 총 예상 확보 가능 용량: $totalStr (휴지통 제외) ==="

            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $SyncHash.TxtCleanupEstimate.Text = "예상 확보 용량: 약 $totalStr (+ 휴지통)"
            })
            Bg-Progress 100 "완료: 예상 확보 용량 약 $totalStr"
        } catch {
            Bg-Log "[중단/오류] $($_.Exception.Message)"
            Bg-Progress 0 "스캔 중단됨"
        }
    }
})

# 비동기 작업 7: winget 업데이트 가능 앱 스캔
$SyncHash.BtnScanWingetUpgrades.Add_Click({
    if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) {
        [System.Windows.MessageBox]::Show("시스템에 winget이 설치되어 있지 않습니다.", "안내", "OK", "Warning")
        return
    }
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 20 "winget 업데이트 가능 앱 조회 중..."
        Bg-Log "=== winget 업데이트 가능 앱 목록 스캔 시작 ==="
        try {
            if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) {
                Bg-Log "  [오류] 시스템에 winget이 설치되어 있지 않습니다."
                Bg-Progress 0 "winget 미설치"
                return
            }
            $res = Bg-RunExternalCapture -filePath "winget" -arguments "upgrade --accept-source-agreements"
            $lines = ($res.Output -split "`r?`n") | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
            $shown = 0
            foreach ($ln in $lines) {
                if ($SyncHash.CancelRequested) {
                    Bg-Log "[중지됨] 사용자 요청으로 winget 스캔이 중단되었습니다."
                    Bg-Progress 0 "스캔 중지됨"
                    return
                }
                if ($ln -match "^[-\s\\|/]+$") { continue }
                Bg-Log "  $ln"
                $shown++
            }
            if ($shown -eq 0) {
                Bg-Log "  업데이트 가능한 항목을 찾지 못했습니다."
            }
            Bg-Progress 100 "완료: winget 업데이트 가능 목록 조회 종료"
            Bg-Log "=== 스캔 완료: 일괄 업데이트하려면 6번 항목을 체크 후 실행하세요. ==="
        } catch {
            Bg-Log "[오류] winget 스캔 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# 시작 프로그램 관리자 팝업 (안전 백업 기반 ON/OFF)
$SyncHash.BtnManageStartup.Add_Click({
    if ($SyncHash.IsRunning) {
        [System.Windows.MessageBox]::Show("다른 백그라운드 작업이 실행 중입니다. 완료 후 이용해 주세요.", "안내", "OK", "Warning")
        return
    }

    $hkcuRun     = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
    $hklmRun     = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run"
    $backupHkcu  = "HKCU:\Software\Win11_Optimizer_Pro\DisabledStartup\HKCU_Run"
    $backupHklm  = "HKCU:\Software\Win11_Optimizer_Pro\DisabledStartup\HKLM_Run"

    $items = New-Object System.Collections.ObjectModel.ObservableCollection[PSObject]

    $sources = @(
        @{ Path = $hkcuRun;    Scope = "HKCU"; Enabled = $true  },
        @{ Path = $hklmRun;    Scope = "HKLM"; Enabled = $true  },
        @{ Path = $backupHkcu; Scope = "HKCU"; Enabled = $false },
        @{ Path = $backupHklm; Scope = "HKLM"; Enabled = $false }
    )

    foreach ($src in $sources) {
        if (Test-Path $src.Path) {
            $regItem = Get-Item -Path $src.Path -ErrorAction SilentlyContinue
            if ($null -ne $regItem) {
                foreach ($propName in $regItem.GetValueNames()) {
                    if ([string]::IsNullOrWhiteSpace($propName)) { continue }
                    $val = $regItem.GetValue($propName)
                    $items.Add([PSCustomObject]@{
                        IsEnabled = [bool]$src.Enabled
                        OrigState = [bool]$src.Enabled
                        Name      = $propName
                        Scope     = $src.Scope
                        Command   = [string]$val
                    })
                }
            }
        }
    }

    [xml]$dlgXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="시작 프로그램 관리자 (HKCU / HKLM Run 안전 백업 방식)"
        Height="470" Width="700" WindowStartupLocation="CenterOwner"
        Background="{DynamicResource BrushWindowBg}" Foreground="{DynamicResource BrushTextPrimary}" FontFamily="Malgun Gothic">
    <Grid Margin="14">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="부팅 시 자동 실행되는 시작 프로그램 목록" FontSize="14" FontWeight="Bold" Foreground="{DynamicResource BrushTextPrimary}"/>
            <TextBlock Text="체크를 해제하면 레지스트리에서 삭제하지 않고 안전 백업 키로 이동하므로 언제든 다시 체크해 복원할 수 있습니다." FontSize="11.5" Foreground="{DynamicResource BrushTextSecondary}" Margin="0,3,0,0"/>
        </StackPanel>
        <ListView x:Name="LstStartup" Grid.Row="1" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" Background="{DynamicResource BrushTabActiveBg}">
            <ListView.View>
                <GridView>
                    <GridViewColumn Header="활성" Width="52">
                        <GridViewColumn.CellTemplate>
                            <DataTemplate>
                                <CheckBox IsChecked="{Binding IsEnabled, Mode=TwoWay}" HorizontalAlignment="Center"/>
                            </DataTemplate>
                        </GridViewColumn.CellTemplate>
                    </GridViewColumn>
                    <GridViewColumn Header="범위" Width="62" DisplayMemberBinding="{Binding Scope}"/>
                    <GridViewColumn Header="이름" Width="170" DisplayMemberBinding="{Binding Name}"/>
                    <GridViewColumn Header="실행 명령" Width="360" DisplayMemberBinding="{Binding Command}"/>
                </GridView>
            </ListView.View>
        </ListView>
        <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
            <Button x:Name="BtnStartupApply" Content="변경 사항 적용" Width="115" Height="32" Margin="0,0,8,0"
                    Background="#7C3AED" Foreground="{DynamicResource BrushAccentForeground}" FontWeight="Bold" BorderThickness="0"/>
            <Button x:Name="BtnStartupClose" Content="닫기" Width="76" Height="32"
                    Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontWeight="SemiBold" BorderThickness="0"/>
        </StackPanel>
    </Grid>
</Window>
"@

    $dlgReader = New-Object System.Xml.XmlNodeReader $dlgXaml
    $dlg = [Windows.Markup.XamlReader]::Load($dlgReader)
    $dlg.Owner = $window
    Apply-WindowTheme $dlg $script:CurrentAppTheme
    $lstStartup = $dlg.FindName("LstStartup")
    $btnApplySt = $dlg.FindName("BtnStartupApply")
    $btnCloseSt = $dlg.FindName("BtnStartupClose")
    $lstStartup.ItemsSource = $items

    $btnApplySt.Add_Click({
        $changed = 0
        foreach ($it in $items) {
            if ($it.IsEnabled -eq $it.OrigState) { continue }
            $activePath = if ($it.Scope -eq "HKCU") { $hkcuRun } else { $hklmRun }
            $bakPath    = if ($it.Scope -eq "HKCU") { $backupHkcu } else { $backupHklm }
            try {
                if ($it.IsEnabled) {
                    if (-not (Test-Path $activePath)) { New-Item -Path $activePath -Force | Out-Null }
                    Set-ItemProperty -Path $activePath -Name $it.Name -Value $it.Command -Force
                    Remove-ItemProperty -Path $bakPath -Name $it.Name -ErrorAction SilentlyContinue
                    Write-UiLog "[시작 프로그램] 활성화 복원: [$($it.Scope)] $($it.Name)"
                } else {
                    if (-not (Test-Path $bakPath)) { New-Item -Path $bakPath -Force | Out-Null }
                    Set-ItemProperty -Path $bakPath -Name $it.Name -Value $it.Command -Force
                    Remove-ItemProperty -Path $activePath -Name $it.Name -ErrorAction SilentlyContinue
                    Write-UiLog "[시작 프로그램] 비활성화(백업 이동): [$($it.Scope)] $($it.Name)"
                }
                $it.OrigState = $it.IsEnabled
                $changed++
            } catch {
                Write-UiLog "[오류] 시작 프로그램 변경 실패 ($($it.Name)): $($_.Exception.Message)"
            }
        }
        if ($changed -gt 0) {
            [System.Windows.MessageBox]::Show("총 ${changed}개의 시작 프로그램 상태를 변경했습니다.", "적용 완료", "OK", "Information")
        } else {
            [System.Windows.MessageBox]::Show("변경된 항목이 없습니다.", "안내", "OK", "Information")
        }
        $dlg.Close()
    })

    $btnCloseSt.Add_Click({ $dlg.Close() })
    $dlg.ShowDialog() | Out-Null
})

# ==============================================================================
# Windows 서비스 경량화 매니저 (카탈로그 · 상태 스냅샷 · 안전 적용 · 팝업)
# ==============================================================================
function Get-ManagedServiceCatalog {
    return @(
        [PSCustomObject]@{ Name = "DiagTrack";        DisplayName = "연결된 사용자 환경 및 원격 분석";     Category = "원격측정/프라이버시"; RecommendedStartType = "Disabled"; DefaultWin11StartType = "Automatic"; SafetyNote = "Windows 진단 원격 분석 수집 비활성화 (안전)" },
        [PSCustomObject]@{ Name = "dmwappushservice"; DisplayName = "WAP 푸시 메시지 라우팅 서비스";      Category = "원격측정/프라이버시"; RecommendedStartType = "Disabled"; DefaultWin11StartType = "Manual";    SafetyNote = "원격측정/MDM 푸시 라우팅 비활성화 (안전)" },
        [PSCustomObject]@{ Name = "MapsBroker";       DisplayName = "다운로드한 지도 관리자";             Category = "백그라운드 앱";      RecommendedStartType = "Disabled"; DefaultWin11StartType = "Automatic"; SafetyNote = "오프라인 지도 백그라운드 갱신 중지" },
        [PSCustomObject]@{ Name = "RetailDemo";       DisplayName = "소매 데모 서비스";                   Category = "백그라운드 앱";      RecommendedStartType = "Disabled"; DefaultWin11StartType = "Manual";    SafetyNote = "매장 데모 전용 기능 비활성화 (안전)" },
        [PSCustomObject]@{ Name = "Fax";              DisplayName = "Windows 팩스 서비스";                Category = "레거시 기능";        RecommendedStartType = "Disabled"; DefaultWin11StartType = "Manual";    SafetyNote = "팩스 모뎀 미사용 시 안전하게 중지" },
        [PSCustomObject]@{ Name = "RemoteRegistry";   DisplayName = "원격 레지스트리";                    Category = "보안 강화";          RecommendedStartType = "Disabled"; DefaultWin11StartType = "Disabled";  SafetyNote = "원격 레지스트리 접근 차단 (보안 권장)" },
        [PSCustomObject]@{ Name = "WpcMonSvc";        DisplayName = "자녀 보호 기능 서비스";              Category = "백그라운드 앱";      RecommendedStartType = "Disabled"; DefaultWin11StartType = "Manual";    SafetyNote = "Microsoft 가족 보호 미사용 시 중지 가능" },
        [PSCustomObject]@{ Name = "WSearch";          DisplayName = "Windows Search 인덱서";              Category = "인덱싱/디스크";      RecommendedStartType = "Manual";   DefaultWin11StartType = "Automatic"; SafetyNote = "수동 전환 시 백그라운드 디스크 I/O 감소" },
        [PSCustomObject]@{ Name = "SysMain";          DisplayName = "SysMain (Superfetch)";               Category = "메모리/디스크";      RecommendedStartType = "Manual";   DefaultWin11StartType = "Automatic"; SafetyNote = "NVMe SSD 환경에서 불필요한 프리패치 완화" },
        [PSCustomObject]@{ Name = "WerSvc";           DisplayName = "Windows 오류 보고 서비스";           Category = "진단/리포트";        RecommendedStartType = "Manual";   DefaultWin11StartType = "Manual";    SafetyNote = "오류 발생 시에만 수동 실행되도록 유지" },
        [PSCustomObject]@{ Name = "wisvc";            DisplayName = "Windows 참가자 프로그램 서비스";     Category = "진단/리포트";        RecommendedStartType = "Manual";   DefaultWin11StartType = "Manual";    SafetyNote = "Insider 미사용 시 수동 유지" },
        [PSCustomObject]@{ Name = "XblAuthManager";   DisplayName = "Xbox Live 인증 관리자";              Category = "Xbox/게이밍";        RecommendedStartType = "Manual";   DefaultWin11StartType = "Manual";    SafetyNote = "Xbox 게임 실행 시 필요, 수동 권장" },
        [PSCustomObject]@{ Name = "XblGameSave";      DisplayName = "Xbox Live 게임 저장";                Category = "Xbox/게이밍";        RecommendedStartType = "Manual";   DefaultWin11StartType = "Manual";    SafetyNote = "Xbox 클라우드 세이브 필요 시 자동 실행" },
        [PSCustomObject]@{ Name = "XboxNetApiSvc";    DisplayName = "Xbox Live 네트워킹 서비스";          Category = "Xbox/게이밍";        RecommendedStartType = "Manual";   DefaultWin11StartType = "Manual";    SafetyNote = "Xbox 멀티플레이 미사용 시 수동 유지" }
    )
}

function Get-ManagedServiceSnapshot {
    $catalog = @(Get-ManagedServiceCatalog)
    $cimMap = @{}
    try {
        $cimSvcs = Get-CimInstance Win32_Service -ErrorAction SilentlyContinue
        foreach ($cs in $cimSvcs) {
            if ($null -ne $cs -and (-not [string]::IsNullOrWhiteSpace($cs.Name))) {
                $sm = [string]$cs.StartMode
                if ($sm -eq "Auto") { $sm = "Automatic" }
                $cimMap[$cs.Name.ToLowerInvariant()] = @{
                    State     = [string]$cs.State
                    StartMode = $sm
                }
            }
        }
    } catch {}

    $rows = @()
    foreach ($item in $catalog) {
        $isPresent = $false
        $statusText = "미설치"
        $curStart = "-"

        try {
            $svc = Get-Service -Name $item.Name -ErrorAction SilentlyContinue
            if ($null -ne $svc) {
                $isPresent = $true
                $statusText = [string]$svc.Status
                try {
                    $st = [string]$svc.StartType
                    if ($st -eq "Auto") { $st = "Automatic" }
                    if (-not [string]::IsNullOrWhiteSpace($st)) { $curStart = $st }
                } catch {}
            }
        } catch {}

        $key = $item.Name.ToLowerInvariant()
        if ($cimMap.ContainsKey($key)) {
            $isPresent = $true
            if ($statusText -eq "미설치" -and (-not [string]::IsNullOrWhiteSpace($cimMap[$key].State))) {
                $statusText = $cimMap[$key].State
            }
            if ($curStart -eq "-" -and (-not [string]::IsNullOrWhiteSpace($cimMap[$key].StartMode))) {
                $curStart = $cimMap[$key].StartMode
            }
        }

        if ($isPresent -and $curStart -eq "-") {
            try {
                $regSvc = "HKLM:\SYSTEM\CurrentControlSet\Services\$($item.Name)"
                if (Test-Path $regSvc) {
                    $startProp = Get-ItemProperty -Path $regSvc -Name "Start" -ErrorAction SilentlyContinue
                    if ($null -ne $startProp) {
                        switch ([int]$startProp.Start) {
                            2 { $curStart = "Automatic" }
                            3 { $curStart = "Manual" }
                            4 { $curStart = "Disabled" }
                        }
                    }
                }
            } catch {}
        }

        $targetDefault = if ($isPresent -and $curStart -ne "-") { $curStart } else { $item.RecommendedStartType }
        $rows += [PSCustomObject]@{
            IsSelected           = $false
            IsPresent            = $isPresent
            Name                 = $item.Name
            DisplayName          = $item.DisplayName
            Category             = $item.Category
            StatusText           = $statusText
            CurrentStartType     = $curStart
            TargetStartType      = $targetDefault
            RecommendedStartType = $item.RecommendedStartType
            DefaultWin11StartType = $item.DefaultWin11StartType
            SafetyNote           = $item.SafetyNote
        }
    }
    return $rows
}

function Invoke-ServiceLightweightApply {
    param(
        [Parameter(Mandatory = $false)][Alias("Services")][object[]]$Targets = @(),
        [string]$BackupRegistryPath = "HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup",
        [hashtable]$BackupStore = $null,
        [switch]$DryRun,
        [scriptblock]$GetServiceCallback = $null,
        [scriptblock]$ServiceAction = $null,
        [scriptblock]$Logger = $null,
        [scriptblock]$CancelCheck = $null
    )

    $writeLog = {
        param([string]$msg)
        if ($null -ne $Logger) { & $Logger $msg }
        elseif (Get-Command "Write-UiLog" -ErrorAction SilentlyContinue) { Write-UiLog $msg }
    }

    $protectedNames = @(
        "rpcss","dcomlaunch","windefend","securityhealthservice","sense","wdnissvc",
        "bfe","mpssvc","eventlog","plugplay","brokerinfrastructure","power",
        "profsvc","dhcp","dnscache","nlasvc","lanmanworkstation","lanmanserver",
        "cryptsvc","trustedinstaller","wuauserv","bits","schedule","audiosrv",
        "lsass","samss","lsm","wininit","csrss"
    )
    $validTypes = @("Automatic", "Manual", "Disabled")

    $applied = @()
    $skipped = @()
    $backedUp = @()
    $errors = @()
    $cancelled = $false

    if ($null -eq $Targets -or @($Targets).Count -eq 0) {
        return [PSCustomObject]@{
            Success       = $true
            Cancelled     = $false
            DryRun        = [bool]$DryRun
            AppliedCount  = 0
            Applied       = 0
            Skipped       = 0
            BackedUp      = 0
            AppliedItems  = @()
            SkippedItems  = @()
            BackedUpItems = @()
            Errors        = @()
        }
    }

    foreach ($t in @($Targets)) {
        $isCancelled = ($null -ne $CancelCheck -and (& $CancelCheck)) -or ($null -ne $SyncHash -and [bool]$SyncHash.CancelRequested)
        if ($isCancelled) {
            $cancelled = $true
            & $writeLog "[중지됨] 사용자 요청으로 서비스 경량화 작업이 중단되었습니다."
            break
        }
        if ($null -eq $t) { continue }

        $svcName = [string]$t.Name
        $targetType = ""
        if ($null -ne $t.PSObject.Properties["TargetStartType"] -and -not [string]::IsNullOrWhiteSpace([string]$t.TargetStartType)) {
            $targetType = [string]$t.TargetStartType
        } elseif ($null -ne $t.PSObject.Properties["RecommendedStartType"] -and -not [string]::IsNullOrWhiteSpace([string]$t.RecommendedStartType)) {
            $targetType = [string]$t.RecommendedStartType
        }
        if ($targetType -eq "Auto") { $targetType = "Automatic" }

        if ([string]::IsNullOrWhiteSpace($svcName)) { continue }
        if ($protectedNames -contains $svcName.ToLowerInvariant()) {
            $msg = "보호된 핵심 시스템 서비스('$svcName')는 변경할 수 없습니다."
            $errors += $msg
            & $writeLog "[차단] $msg"
            continue
        }
        if ($validTypes -notcontains $targetType) {
            $msg = "서비스 '$svcName'의 시작 유형('$targetType')이 유효하지 않습니다."
            $errors += $msg
            & $writeLog "[오류] $msg"
            continue
        }

        $origStartType = $null
        $isRunning = $false
        $exists = $false

        if ($null -ne $GetServiceCallback) {
            $mockSvc = & $GetServiceCallback $svcName
            if ($null -ne $mockSvc) {
                $exists = $true
                $origStartType = [string]$mockSvc.StartType
                if ($origStartType -eq "Auto") { $origStartType = "Automatic" }
                $isRunning = ([string]$mockSvc.Status -eq "Running")
            }
        } else {
            try {
                $liveSvc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
                if ($null -ne $liveSvc) {
                    $exists = $true
                    $isRunning = ($liveSvc.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running)
                    try {
                        $origStartType = [string]$liveSvc.StartType
                        if ($origStartType -eq "Auto") { $origStartType = "Automatic" }
                    } catch {}
                    if ($validTypes -notcontains $origStartType) {
                        $regSvc = "HKLM:\SYSTEM\CurrentControlSet\Services\$svcName"
                        if (Test-Path $regSvc) {
                            $sp = Get-ItemProperty -Path $regSvc -Name "Start" -ErrorAction SilentlyContinue
                            if ($null -ne $sp) {
                                switch ([int]$sp.Start) {
                                    2 { $origStartType = "Automatic" }
                                    3 { $origStartType = "Manual" }
                                    4 { $origStartType = "Disabled" }
                                }
                            }
                        }
                    }
                }
            } catch {}
        }

        if (-not $exists) {
            $skipped += $svcName
            & $writeLog "[건너뜀] 서비스 '$svcName'을(를) 찾을 수 없습니다."
            continue
        }

        if ($validTypes -notcontains $origStartType) {
            $curProp = $t.PSObject.Properties["CurrentStartType"]
            if ($null -ne $curProp -and ($validTypes -contains [string]$curProp.Value)) {
                $origStartType = [string]$curProp.Value
            } else {
                $origStartType = "Manual"
            }
        }

        if ($DryRun) {
            & $writeLog "[DryRun][서비스 예정] '$svcName': $origStartType -> $targetType"
            $applied += [PSCustomObject]@{ Name = $svcName; OriginalStartType = $origStartType; TargetStartType = $targetType }
            continue
        }

        try {
            if ($null -ne $BackupStore) {
                if (-not $BackupStore.ContainsKey($svcName)) {
                    $BackupStore[$svcName] = $origStartType
                    $backedUp += $svcName
                }
            } elseif (-not [string]::IsNullOrWhiteSpace($BackupRegistryPath)) {
                if (-not (Test-Path $BackupRegistryPath)) {
                    New-Item -Path $BackupRegistryPath -Force | Out-Null
                }
                $existingBak = Get-ItemProperty -Path $BackupRegistryPath -Name $svcName -ErrorAction SilentlyContinue
                if ($null -eq $existingBak -or $null -eq $existingBak.PSObject.Properties[$svcName]) {
                    Set-ItemProperty -Path $BackupRegistryPath -Name $svcName -Type String -Value $origStartType -Force
                    $backedUp += $svcName
                }
            }

            if ($null -ne $ServiceAction) {
                & $ServiceAction $svcName $targetType $origStartType
            } else {
                Set-Service -Name $svcName -StartupType $targetType -ErrorAction Stop
                if ($targetType -eq "Disabled" -and $isRunning) {
                    Stop-Service -Name $svcName -Force -ErrorAction SilentlyContinue
                }
            }

            $applied += [PSCustomObject]@{ Name = $svcName; OriginalStartType = $origStartType; TargetStartType = $targetType }
            & $writeLog "[서비스] '$svcName' 시작 유형 변경 완료: $origStartType -> $targetType"
        } catch {
            $errors += "$svcName`: $($_.Exception.Message)"
            & $writeLog "[오류] 서비스 '$svcName' 변경 실패: $($_.Exception.Message)"
        }
    }

    return [PSCustomObject]@{
        Success       = ($errors.Count -eq 0)
        Cancelled     = $cancelled
        DryRun        = [bool]$DryRun
        AppliedCount  = $applied.Count
        Applied       = $applied.Count
        Skipped       = $skipped.Count
        BackedUp      = $backedUp.Count
        AppliedItems  = @($applied)
        SkippedItems  = @($skipped)
        BackedUpItems = @($backedUp)
        Errors        = @($errors)
    }
}

$SyncHash.BtnServiceManager.Add_Click({
    if ($SyncHash.IsRunning) {
        [System.Windows.MessageBox]::Show("다른 백그라운드 작업이 실행 중입니다. 완료 후 이용해 주세요.", "안내", "OK", "Warning")
        return
    }

    [xml]$svcXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Windows 서비스 경량화 매니저 (안전 백업 및 대칭 복원 지원)"
        Height="560" Width="880" MinHeight="480" MinWidth="760" WindowStartupLocation="CenterOwner"
        Background="{DynamicResource BrushWindowBg}" Foreground="{DynamicResource BrushTextPrimary}" FontFamily="Malgun Gothic">
    <Grid Margin="14">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="Windows 11 선택 서비스 경량화 · 시작 유형 관리" FontSize="14.5" FontWeight="Bold" Foreground="{DynamicResource BrushTextPrimary}"/>
            <TextBlock Text="핵심 부팅·보안·네트워크 서비스는 보호 목록으로 제외됩니다. 변경 전 원래 시작 유형은 HKCU 백업에 안전 보관되어 3번 탭에서 언제든 복원할 수 있습니다."
                       FontSize="11.5" Foreground="{DynamicResource BrushTextSecondary}" Margin="0,3,0,0" TextWrapping="Wrap"/>
        </StackPanel>

        <Grid Grid.Row="1" Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0" Orientation="Horizontal">
                <Button x:Name="BtnSvcPresetSafe" Content="안전 경량화 프리셋" Height="28" Padding="10,0" Margin="0,0,6,0"
                        Background="{DynamicResource BrushTintBlueBg}" Foreground="{DynamicResource BrushTintBlueFg}" FontWeight="Bold" FontSize="11.5"/>
                <Button x:Name="BtnSvcPresetTelemetry" Content="원격측정·유휴 정리" Height="28" Padding="10,0" Margin="0,0,6,0"
                        Background="{DynamicResource BrushTintPurpleBg}" Foreground="{DynamicResource BrushTintPurpleFg}" FontWeight="Bold" FontSize="11.5"/>
                <Button x:Name="BtnSvcPresetDefault" Content="순정 기본값 선택" Height="28" Padding="10,0"
                        Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontWeight="SemiBold" FontSize="11.5"/>
            </StackPanel>
            <Button x:Name="BtnSvcRefresh" Grid.Column="1" Content="상태 새로고침" Width="96" Height="28"
                    Background="{DynamicResource BrushTintTealBg}" Foreground="{DynamicResource BrushTintTealFg}" FontWeight="Bold" FontSize="11.5"/>
        </Grid>

        <ListView x:Name="LstServices" Grid.Row="2" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" Background="{DynamicResource BrushTabActiveBg}">
            <ListView.View>
                <GridView>
                    <GridViewColumn Header="선택" Width="44">
                        <GridViewColumn.CellTemplate>
                            <DataTemplate>
                                <CheckBox IsChecked="{Binding IsSelected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" IsEnabled="{Binding IsPresent}" HorizontalAlignment="Center"/>
                            </DataTemplate>
                        </GridViewColumn.CellTemplate>
                    </GridViewColumn>
                    <GridViewColumn Header="서비스명" Width="118" DisplayMemberBinding="{Binding Name}"/>
                    <GridViewColumn Header="표시 이름" Width="180" DisplayMemberBinding="{Binding DisplayName}"/>
                    <GridViewColumn Header="분류" Width="105" DisplayMemberBinding="{Binding Category}"/>
                    <GridViewColumn Header="상태" Width="68" DisplayMemberBinding="{Binding StatusText}"/>
                    <GridViewColumn Header="현재 시작" Width="78" DisplayMemberBinding="{Binding CurrentStartType}"/>
                    <GridViewColumn Header="목표 시작 유형" Width="112">
                        <GridViewColumn.CellTemplate>
                            <DataTemplate>
                                <ComboBox Width="98" Height="24" SelectedValuePath="Content"
                                          SelectedValue="{Binding TargetStartType, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}"
                                          IsEnabled="{Binding IsPresent}">
                                    <ComboBoxItem Content="Automatic"/>
                                    <ComboBoxItem Content="Manual"/>
                                    <ComboBoxItem Content="Disabled"/>
                                </ComboBox>
                            </DataTemplate>
                        </GridViewColumn.CellTemplate>
                    </GridViewColumn>
                    <GridViewColumn Header="안전 참고" Width="210" DisplayMemberBinding="{Binding SafetyNote}"/>
                </GridView>
            </ListView.View>
        </ListView>

        <Grid Grid.Row="3" Margin="0,10,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBlock x:Name="TxtSvcStatus" Grid.Column="0" Text="항목을 선택하거나 프리셋을 누른 뒤 [선택 항목 적용]을 클릭하세요."
                       VerticalAlignment="Center" Foreground="{DynamicResource BrushTextSecondary}" FontSize="11.5"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal">
                <Button x:Name="BtnSvcCancel" Content="작업 중지" Width="82" Height="32" Margin="0,0,8,0" IsEnabled="False"
                        Background="{DynamicResource BrushTintDangerBg}" Foreground="{DynamicResource BrushTintDangerFg}" FontWeight="Bold"/>
                <Button x:Name="BtnSvcApply" Content="선택 항목 적용" Width="118" Height="32" Margin="0,0,8,0"
                        Background="{DynamicResource BrushAccentPrimary}" Foreground="{DynamicResource BrushAccentForeground}" FontWeight="Bold"/>
                <Button x:Name="BtnSvcClose" Content="닫기" Width="74" Height="32"
                        Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontWeight="SemiBold"/>
            </StackPanel>
        </Grid>
    </Grid>
</Window>
"@

    $svcReader = New-Object System.Xml.XmlNodeReader $svcXaml
    $svcDlg = [Windows.Markup.XamlReader]::Load($svcReader)
    $svcDlg.Owner = $window
    Apply-WindowTheme $svcDlg $script:CurrentAppTheme

    $lstServices   = $svcDlg.FindName("LstServices")
    $btnPresetSafe = $svcDlg.FindName("BtnSvcPresetSafe")
    $btnPresetTel  = $svcDlg.FindName("BtnSvcPresetTelemetry")
    $btnPresetDef  = $svcDlg.FindName("BtnSvcPresetDefault")
    $btnRefresh    = $svcDlg.FindName("BtnSvcRefresh")
    $txtSvcStatus  = $svcDlg.FindName("TxtSvcStatus")
    $btnCancel     = $svcDlg.FindName("BtnSvcCancel")
    $btnApply      = $svcDlg.FindName("BtnSvcApply")
    $btnClose      = $svcDlg.FindName("BtnSvcClose")

    $svcItems = New-Object System.Collections.ObjectModel.ObservableCollection[PSObject]
    $loadSvcRows = {
        $svcItems.Clear()
        $snap = @(Get-ManagedServiceSnapshot)
        foreach ($row in $snap) { $svcItems.Add($row) }
        $lstServices.ItemsSource = $svcItems
        $presentCnt = @($snap | Where-Object { $_.IsPresent }).Count
        $txtSvcStatus.Text = "관리 대상 서비스 $($snap.Count)개 중 ${presentCnt}개 감지됨."
    }
    & $loadSvcRows

    $btnRefresh.Add_Click({ & $loadSvcRows })

    $btnPresetSafe.Add_Click({
        $safeCount = 0
        foreach ($row in $svcItems) {
            if (-not $row.IsPresent) { $row.IsSelected = $false; continue }
            if ($row.RecommendedStartType -ne $row.CurrentStartType) {
                $row.TargetStartType = $row.RecommendedStartType
                $row.IsSelected = $true
                $safeCount++
            } else {
                $row.TargetStartType = $row.RecommendedStartType
                $row.IsSelected = $false
            }
        }
        $lstServices.Items.Refresh()
        $txtSvcStatus.Text = "안전 경량화 프리셋 선택됨: 변경 필요 ${safeCount}개 항목"
    })

    $btnPresetTel.Add_Click({
        $telTargets = @("DiagTrack", "dmwappushservice", "MapsBroker", "RetailDemo", "Fax", "RemoteRegistry", "WpcMonSvc")
        $cnt = 0
        foreach ($row in $svcItems) {
            if (-not $row.IsPresent) { $row.IsSelected = $false; continue }
            if ($telTargets -contains $row.Name) {
                $row.TargetStartType = "Disabled"
                $row.IsSelected = $true
                $cnt++
            } else {
                $row.IsSelected = $false
            }
        }
        $lstServices.Items.Refresh()
        $txtSvcStatus.Text = "원격측정·유휴 서비스 정리 프리셋 선택됨: ${cnt}개 항목"
    })

    $btnPresetDef.Add_Click({
        $cnt = 0
        foreach ($row in $svcItems) {
            if (-not $row.IsPresent) { $row.IsSelected = $false; continue }
            $row.TargetStartType = $row.DefaultWin11StartType
            if ($row.CurrentStartType -ne $row.DefaultWin11StartType) {
                $row.IsSelected = $true
                $cnt++
            } else {
                $row.IsSelected = $false
            }
        }
        $lstServices.Items.Refresh()
        $txtSvcStatus.Text = "Windows 11 순정 기본값 선택됨: 복원 대상 ${cnt}개 항목"
    })

    $btnCancel.Add_Click({
        $SyncHash.CancelRequested = $true
        $btnCancel.IsEnabled = $false
        $txtSvcStatus.Text = "작업 중지 요청됨..."
        Write-UiLog "[서비스] 사용자가 서비스 경량화 작업 중지를 요청했습니다."
    })

    $btnApply.Add_Click({
        if ($SyncHash.IsRunning) {
            [System.Windows.MessageBox]::Show("이미 다른 작업이 실행 중입니다.", "안내", "OK", "Warning")
            return
        }
        $selectedTargets = @()
        foreach ($row in $svcItems) {
            if ($row.IsPresent -and $row.IsSelected) {
                $selectedTargets += [PSCustomObject]@{
                    Name             = $row.Name
                    CurrentStartType = $row.CurrentStartType
                    TargetStartType  = $row.TargetStartType
                }
            }
        }
        if ($selectedTargets.Count -eq 0) {
            [System.Windows.MessageBox]::Show("적용할 서비스를 1개 이상 체크해 주세요.", "안내", "OK", "Warning")
            return
        }

        $btnApply.IsEnabled = $false
        $btnRefresh.IsEnabled = $false
        $btnClose.IsEnabled = $false
        $btnCancel.IsEnabled = $true
        $txtSvcStatus.Text = "선택한 $($selectedTargets.Count)개 서비스 시작 유형 변경 중..."

        $svcParams = @{
            Targets   = $selectedTargets
            FnApply   = ${function:Invoke-ServiceLightweightApply}.ToString()
            FnSnap    = ${function:Get-ManagedServiceSnapshot}.ToString()
            FnCatalog = ${function:Get-ManagedServiceCatalog}.ToString()
            Modal     = $svcDlg
            Items     = $svcItems
            ListView  = $lstServices
            TxtStatus = $txtSvcStatus
            BtnApply  = $btnApply
            BtnRefresh = $btnRefresh
            BtnCancel = $btnCancel
            BtnClose  = $btnClose
        }

        Start-BackgroundTask -Parameters $svcParams -ScriptBlock {
            Bg-Progress 15 "Windows 서비스 경량화 적용 중 ($($Params.Targets.Count)개)..."
            Bg-Log "=== [서비스 경량화] 선택한 $($Params.Targets.Count)개 서비스 시작 유형 변경 시작 ==="
            $res = $null
            $newSnap = $null
            try {
                New-Item -Path Function:\Get-ManagedServiceCatalog -Value ([scriptblock]::Create($Params.FnCatalog)) -Force | Out-Null
                New-Item -Path Function:\Get-ManagedServiceSnapshot -Value ([scriptblock]::Create($Params.FnSnap)) -Force | Out-Null
                New-Item -Path Function:\Invoke-ServiceLightweightApply -Value ([scriptblock]::Create($Params.FnApply)) -Force | Out-Null

                $res = Invoke-ServiceLightweightApply -Targets $Params.Targets `
                    -CancelCheck { return [bool]$SyncHash.CancelRequested } `
                    -Logger { param($m) Bg-Log $m }

                if ($res.Cancelled) {
                    Bg-Progress 0 "작업 중지됨"
                } else {
                    Bg-Progress 100 "완료: 서비스 $($res.AppliedCount)개 변경됨"
                }
                Bg-Log "=== 서비스 경량화 완료 (변경: $($res.AppliedCount)개, 오류: $($res.Errors.Count)건) ==="
                $newSnap = @(Get-ManagedServiceSnapshot)
            } catch {
                Bg-Log "[오류] 서비스 경량화 처리 중 예외: $($_.Exception.Message)"
                Bg-Progress 0 "오류 발생"
            } finally {
                $SyncHash.SvcModalResult = @{ Res = $res; NewSnap = $newSnap }
            }
        } -OnCompleted {
            $svcResult = $SyncHash.SvcModalResult
            $SyncHash.SvcModalResult = $null
            if ($null -ne $svcDlg -and $svcDlg.IsVisible) {
                $newSnap = if ($null -ne $svcResult) { $svcResult.NewSnap } else { $null }
                $res = if ($null -ne $svcResult) { $svcResult.Res } else { $null }
                if ($null -ne $newSnap) {
                    $obsSvc.Clear()
                    foreach ($nr in $newSnap) { $obsSvc.Add($nr) }
                    $lstSvc.Items.Refresh()
                }
                $btnApply.IsEnabled = $true
                $btnRefresh.IsEnabled = $true
                $btnClose.IsEnabled = $true
                $btnCancel.IsEnabled = $false
                if ($null -ne $res) {
                    if ($res.Cancelled) {
                        $txtSvcStatus.Text = "작업이 중지되었습니다. (적용: $($res.AppliedCount)개)"
                    } elseif ($res.Errors.Count -gt 0) {
                        $txtSvcStatus.Text = "적용 완료: $($res.AppliedCount)개 성공, $($res.Errors.Count)개 실패 (로그 확인)"
                    } else {
                        $txtSvcStatus.Text = "적용 완료: $($res.AppliedCount)개 서비스 변경됨 (3번 탭에서 복원 가능)"
                    }
                } else {
                    $txtSvcStatus.Text = "서비스 변경 중 오류가 발생했습니다. 로그를 확인하세요."
                }
            }
        }
    })

    $svcDlg.Add_Closing({
        param($sender, $e)
        if ($SyncHash.IsRunning) {
            [System.Windows.MessageBox]::Show("서비스 변경 작업이 진행 중입니다. 먼저 '작업 중지'를 누르거나 완료될 때까지 기다려 주세요.", "작업 진행 중", "OK", "Information")
            $e.Cancel = $true
        }
    })
    $btnClose.Add_Click({
        if ($SyncHash.IsRunning) {
            [System.Windows.MessageBox]::Show("서비스 변경 작업이 진행 중입니다. 완료 후 닫아 주세요.", "작업 진행 중", "OK", "Information")
            return
        }
        $svcDlg.Close()
    })
    $svcDlg.ShowDialog() | Out-Null
})

# 비동기 작업 8: SSD/NVMe 건강·온도 점검
$SyncHash.BtnDiagSsdHealth.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 20 "SSD / 물리 디스크 건강도 및 온도 점검 중..."
        Bg-Log "=== [진단] SSD / NVMe 물리 디스크 건강도 및 온도 점검 ==="
        try {
            $disks = Get-PhysicalDisk -ErrorAction SilentlyContinue
            if (-not $disks) {
                Bg-Log "  물리 디스크 정보를 조회할 수 없습니다."
                Bg-Progress 100 "완료: 디스크 정보 없음"
                return
            }
            $summaryParts = @()
            foreach ($d in $disks) {
                $sizeGb = [math]::Round($d.Size / 1GB, 1)
                $rel = $null
                try { $rel = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue } catch {}
                $tempStr = if ($rel -and $null -ne $rel.Temperature -and $rel.Temperature -gt 0) { "$($rel.Temperature)°C" } else { "미지원" }
                $wearStr = if ($rel -and $null -ne $rel.Wear) { "$($rel.Wear)%" } else { "미지원" }
                $pohStr  = if ($rel -and $null -ne $rel.PowerOnHours) { "$($rel.PowerOnHours)시간" } else { "미지원" }
                $errR    = if ($rel -and $null -ne $rel.ReadErrorsTotal) { $rel.ReadErrorsTotal } else { 0 }
                $errW    = if ($rel -and $null -ne $rel.WriteErrorsTotal) { $rel.WriteErrorsTotal } else { 0 }

                Bg-Log ("  [$($d.MediaType)] $($d.FriendlyName) ($($sizeGb)GB) | 상태: $($d.HealthStatus) ($($d.OperationalStatus))")
                Bg-Log ("     -> 온도: $tempStr | 마모도(Wear): $wearStr | 사용시간: $pohStr | 읽기/쓰기 오류: $errR / $errW")
                $summaryParts += "$($d.MediaType):$($d.HealthStatus)($tempStr)"
            }
            $sumText = "디스크 점검 완료 - " + ($summaryParts -join ", ")
            $SyncHash.Window.Dispatcher.Invoke([Action]{ $SyncHash.TxtDiagSummary.Text = $sumText })
            Bg-Progress 100 "완료: 디스크 건강도 점검 종료"
        } catch {
            Bg-Log "[오류] 디스크 건강 점검 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# 비동기 작업 9: 드라이브 · 주요 폴더 용량 분석
$SyncHash.BtnDiagStorage.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 15 "드라이브별 잔여 용량 및 대용량 폴더 분석 중..."
        Bg-Log "=== [진단] 드라이브별 잔여 용량 및 주요 폴더 분석 ==="
        try {
            $drives = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction SilentlyContinue
            $cSummary = ""
            foreach ($dr in $drives) {
                if ($dr.Size -le 0) { continue }
                $totGb  = [math]::Round($dr.Size / 1GB, 1)
                $freeGb = [math]::Round($dr.FreeSpace / 1GB, 1)
                $usedGb = [math]::Round(($dr.Size - $dr.FreeSpace) / 1GB, 1)
                $freePct = [math]::Round(($dr.FreeSpace / $dr.Size) * 100, 1)
                Bg-Log ("  드라이브 $($dr.DeviceID) [$($dr.VolumeName)] - 전체 ${totGb}GB | 사용 ${usedGb}GB | 여유 ${freeGb}GB (${freePct}%)")
                if ($dr.DeviceID -eq $env:SystemDrive) {
                    $cSummary = "$($dr.DeviceID) 여유 ${freeGb}GB (${freePct}%)"
                }
            }

            Bg-Progress 55 "주요 사용자 및 시스템 캐시 폴더 크기 측정 중..."
            $folders = @(
                @{ Label = "다운로드(Downloads)";       Path = (Join-Path $env:USERPROFILE "Downloads") },
                @{ Label = "바탕 화면(Desktop)";        Path = [Environment]::GetFolderPath("Desktop") },
                @{ Label = "문서(Documents)";           Path = [Environment]::GetFolderPath("MyDocuments") },
                @{ Label = "사용자 임시(%TEMP%)";        Path = $env:TEMP },
                @{ Label = "Windows Update 캐시";       Path = "$env:SystemRoot\SoftwareDistribution\Download" }
            )
            foreach ($f in $folders) {
                if ($SyncHash.CancelRequested) { break }
                [long]$sz = Bg-GetPathSize @($f.Path)
                Bg-Log ("  [폴더] $($f.Label): " + (Bg-FormatSize $sz) + " ($($f.Path))")
            }

            if ($cSummary) {
                $SyncHash.Window.Dispatcher.Invoke([Action]{ $SyncHash.TxtDiagSummary.Text = "스토리지 분석 완료 - $cSummary" })
            }
            Bg-Progress 100 "완료: 드라이브 및 주요 폴더 용량 분석 종료"
        } catch {
            Bg-Log "[오류] 스토리지 분석 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# 비동기 작업 10: 최근 충돌(BSOD / 비정상 종료) 로그 조회
$SyncHash.BtnDiagCrashLog.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 25 "최근 시스템 비정상 종료 및 블루스크린 로그 조회 중..."
        Bg-Log "=== [진단] 최근 시스템 충돌(EventID 41 / 1001 / 6008) & Minidump 조회 ==="
        try {
            $events = @()
            try {
                $events = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = @(41, 1001, 6008) } -MaxEvents 15 -ErrorAction Stop
            } catch {
                $events = @()
            }

            $dumpCount = 0
            if (Test-Path "$env:SystemRoot\Minidump") {
                $dumpCount = (Get-ChildItem -Path "$env:SystemRoot\Minidump" -Filter "*.dmp" -ErrorAction SilentlyContinue | Measure-Object).Count
            }

            Bg-Log "  Minidump(.dmp) 파일 수: ${dumpCount}개 | 최근 충돌 이벤트: $($events.Count)건"
            if ($events.Count -eq 0) {
                Bg-Log "  -> 최근 기록된 비정상 종료/블루스크린 이벤트가 없습니다. (양호)"
            } else {
                foreach ($ev in $events) {
                    $t = $ev.TimeCreated.ToString("yyyy-MM-dd HH:mm:ss")
                    $firstLine = if ($ev.Message) { ($ev.Message -split "`r?`n")[0] } else { "" }
                    if ($firstLine.Length -gt 90) { $firstLine = $firstLine.Substring(0, 90) + "..." }
                    Bg-Log "  [$t] ID $($ev.Id) ($($ev.ProviderName)) - $firstLine"
                }
            }

            $sumText = "충돌 진단 완료 - 최근 이벤트 $($events.Count)건 / Minidump ${dumpCount}개"
            $SyncHash.Window.Dispatcher.Invoke([Action]{ $SyncHash.TxtDiagSummary.Text = $sumText })
            Bg-Progress 100 "완료: 최근 충돌 로그 조회 종료"
        } catch {
            Bg-Log "[오류] 충돌 로그 조회 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# 비동기 작업 11: 노트북 배터리 수명 리포트 생성
$SyncHash.BtnDiagBattery.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 25 "배터리 장치 감지 및 리포트 생성 확인 중..."
        Bg-Log "=== [진단] 노트북 배터리 수명 리포트 생성 ==="
        try {
            $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
            if (-not $bat) {
                Bg-Log "  배터리 장치가 감지되지 않았습니다. (데스크톱 PC 환경)"
                $SyncHash.Window.Dispatcher.Invoke([Action]{
                    $SyncHash.TxtDiagSummary.Text = "배터리 진단: 배터리 미감지 (데스크톱 PC)"
                    [System.Windows.MessageBox]::Show("배터리 장치가 감지되지 않았습니다.`n데스크톱 PC에서는 배터리 리포트를 생성할 수 없습니다.", "안내", "OK", "Information")
                })
                Bg-Progress 100 "완료: 데스크톱 환경 (배터리 없음)"
                return
            }

            $outHtml = Join-Path $SyncHash.ScriptDir "battery-report.html"
            Bg-Progress 60 "powercfg /batteryreport 생성 중..."
            $res = Bg-RunExternalCapture -filePath "powercfg.exe" -arguments "/batteryreport /output `"$outHtml`""
            if (Test-Path $outHtml) {
                Bg-Log "  [완료] 배터리 리포트 생성됨: $outHtml"
                Start-Process $outHtml
                $SyncHash.Window.Dispatcher.Invoke([Action]{
                    $SyncHash.TxtDiagSummary.Text = "배터리 리포트 생성 완료 (battery-report.html 열림)"
                })
                Bg-Progress 100 "완료: 배터리 리포트 생성 및 열기"
            } else {
                Bg-Log "  [오류] 배터리 리포트 생성 실패 (코드: $($res.ExitCode)) $($res.Output)"
                Bg-Progress 0 "배터리 리포트 생성 실패"
            }
        } catch {
            Bg-Log "[오류] 배터리 리포트 처리 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# 비동기 작업 12: PC 종합 건강 진단 (디스크 + 스토리지 + 충돌 로그 + 배터리 상태)
$SyncHash.BtnRunFullDiag.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 10 "PC 종합 건강 진단 시작..."
        Bg-Log "=== [종합 진단] PC 하드웨어 · 스토리지 · 안정성 종합 점검 ==="
        try {
            # 1. OS & 가동 시간
            $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
            $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
            if ($os -and $cs) {
                $uptime = (Get-Date) - $os.LastBootUpTime
                $totalRamGb = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
                $freeRamGb  = [math]::Round(($os.FreePhysicalMemory * 1KB) / 1GB, 1)
                Bg-Log ("[1/4] 시스템: $($os.Caption) (Build $($os.BuildNumber)) | RAM 여유 ${freeRamGb}GB / ${totalRamGb}GB | 가동시간 $([int]$uptime.TotalHours)시간 $($uptime.Minutes)분")
            }

            if ($SyncHash.CancelRequested) { throw "사용자에 의해 진단이 중지되었습니다." }
            Bg-Progress 35 "[2/4] SSD/디스크 건강도 및 온도 점검 중..."
            $disks = Get-PhysicalDisk -ErrorAction SilentlyContinue
            $diskHealthSummary = "양호"
            foreach ($d in $disks) {
                $rel = $null
                try { $rel = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue } catch {}
                $tempStr = if ($rel -and $null -ne $rel.Temperature -and $rel.Temperature -gt 0) { "$($rel.Temperature)°C" } else { "-" }
                $wearStr = if ($rel -and $null -ne $rel.Wear) { "$($rel.Wear)%" } else { "-" }
                Bg-Log ("  [디스크] $($d.FriendlyName) ($($d.MediaType)) | 상태: $($d.HealthStatus) | 온도: $tempStr | 마모도: $wearStr")
                if ($d.HealthStatus -ne "Healthy") { $diskHealthSummary = "주의($($d.HealthStatus))" }
            }

            if ($SyncHash.CancelRequested) { throw "사용자에 의해 진단이 중지되었습니다." }
            Bg-Progress 65 "[3/4] 드라이브 잔여 공간 점검 중..."
            $drives = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction SilentlyContinue
            $sysFreeStr = ""
            foreach ($dr in $drives) {
                if ($dr.Size -le 0) { continue }
                $freeGb = [math]::Round($dr.FreeSpace / 1GB, 1)
                $freePct = [math]::Round(($dr.FreeSpace / $dr.Size) * 100, 1)
                Bg-Log ("  [볼륨] $($dr.DeviceID) 여유 ${freeGb}GB (${freePct}%)")
                if ($dr.DeviceID -eq $env:SystemDrive) { $sysFreeStr = "$($dr.DeviceID) 여유 ${freeGb}GB" }
            }

            if ($SyncHash.CancelRequested) { throw "사용자에 의해 진단이 중지되었습니다." }
            Bg-Progress 85 "[4/4] 최근 비정상 종료(BSOD) 및 배터리 확인 중..."
            $events = @()
            try {
                $events = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = @(41, 1001, 6008) } -MaxEvents 10 -ErrorAction Stop
            } catch { $events = @() }
            Bg-Log ("  [안정성] 최근 비정상 종료/BSOD 이벤트: $($events.Count)건")

            $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
            if ($bat) {
                Bg-Log ("  [배터리] 노트북 배터리 감지됨 (충전율: $($bat.EstimatedChargeRemaining)%) - 상세 리포트는 [배터리 수명 리포트] 버튼으로 확인 가능")
            } else {
                Bg-Log "  [배터리] 데스크톱 PC 환경 (배터리 없음)"
            }

            $sumLine = "종합 진단 완료 | 디스크: $diskHealthSummary | $sysFreeStr | 최근 충돌: $($events.Count)건"
            $SyncHash.Window.Dispatcher.Invoke([Action]{ $SyncHash.TxtDiagSummary.Text = $sumLine })
            Bg-Progress 100 "완료: PC 종합 건강 진단 종료"
            Bg-Log "=== $sumLine ==="
        } catch {
            Bg-Log "[중단/오류] $($_.Exception.Message)"
            Bg-Progress 0 "진단 중단됨"
        }
    }
})

# 비동기 작업 13: 4번 탭 선택한 PC 유지보수 · 정밀 최적화 일괄 실행
$SyncHash.BtnRunMaintenance.Add_Click({
    $checkedCnt = ($maintCheckboxes | Where-Object { $null -ne $_ -and $_.IsChecked -eq $true }).Count
    if ($checkedCnt -eq 0) {
        [System.Windows.MessageBox]::Show("실행할 유지보수/최적화 항목을 1개 이상 선택해 주세요.", "안내", "OK", "Warning")
        return
    }

    Clear-UiLog
    $mParams = @{
        CleanWuCache      = [bool]$ChkCleanWuCache.IsChecked
        CleanShaderDo     = [bool]$ChkCleanShaderDo.IsChecked
        CleanBrowserCache = [bool]$ChkCleanBrowserCache.IsChecked
        CleanDumpRecycle  = [bool]$ChkCleanDumpRecycle.IsChecked
        RepairSfcDism     = [bool]$ChkRepairSfcDism.IsChecked
        WingetUpgrade     = [bool]$ChkWingetUpgrade.IsChecked
        NetStackReset     = [bool]$ChkNetStackReset.IsChecked
        UltimatePower     = [bool]$ChkUltimatePower.IsChecked
        MouseNoAccel      = [bool]$ChkMouseNoAccel.IsChecked
        DisableMpo        = [bool]$ChkDisableMpo.IsChecked
        EnableHags        = [bool]$ChkEnableHags.IsChecked
        LimitBgApps       = [bool]$ChkLimitBgApps.IsChecked
    }

    Start-BackgroundTask -Parameters $mParams -ScriptBlock {
        Bg-Progress 5 "PC 유지보수 및 정밀 최적화 작업 준비 중..."
        Bg-Log "=== PC 유지보수 & 정밀 최적화 일괄 실행을 시작합니다 ==="
        [long]$totalFreedBytes = 0
        $rebootRecommended = $false
        $map = Bg-GetCleanupTargetMap

        try {
            # [카드 A] 정밀 디스크 · 캐시 클리너
            if ($Params.CleanWuCache -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 12 "[1/12] Windows Update 다운로드 캐시 정리 중..."
                Bg-Log "[클리너] Windows Update 서비스(wuauserv/bits) 일시 중지 후 캐시 정리 중..."
                try {
                    Stop-Service -Name "wuauserv" -Force -ErrorAction SilentlyContinue
                    Stop-Service -Name "bits" -Force -ErrorAction SilentlyContinue
                    Start-Sleep -Milliseconds 500
                    [long]$freed = Bg-ClearPathContents $map.WuCache
                    $totalFreedBytes += $freed
                    Bg-Log ("  [완료] Windows Update 캐시 정리 완료 (확보: " + (Bg-FormatSize $freed) + ")")
                } finally {
                    Start-Service -Name "bits" -ErrorAction SilentlyContinue
                    Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
                }
            }

            if ($Params.CleanShaderDo -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 20 "[2/12] 전송 최적화(DO) · GPU 셰이더 캐시 정리 중..."
                [long]$freed = Bg-ClearPathContents $map.ShaderDo
                $totalFreedBytes += $freed
                Bg-Log ("  [완료] 전송 최적화 및 GPU 셰이더 캐시 정리 완료 (확보: " + (Bg-FormatSize $freed) + ")")
            }

            if ($Params.CleanBrowserCache -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 28 "[3/12] 브라우저 캐시(Chrome/Edge/Whale) 정리 중..."
                $runningBrowsers = Get-Process -Name "chrome","msedge","whale" -ErrorAction SilentlyContinue
                if ($runningBrowsers) {
                    Bg-Log "  [참고] 실행 중인 브라우저가 감지되었습니다. 사용 중인 일부 캐시 파일은 건너뜁니다."
                }
                [long]$freed = Bg-ClearPathContents $map.BrowserCache
                $totalFreedBytes += $freed
                Bg-Log ("  [완료] 브라우저 캐시 정리 완료 - 로그인/북마크 유지 (확보: " + (Bg-FormatSize $freed) + ")")
            }

            if ($Params.CleanDumpRecycle -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 36 "[4/12] 오류 덤프(WER/Minidump) 및 휴지통 비우기 중..."
                [long]$freed = Bg-ClearPathContents $map.DumpRecycle
                $totalFreedBytes += $freed
                if (Get-Command "Clear-RecycleBin" -ErrorAction SilentlyContinue) {
                    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
                    Bg-Log ("  [완료] 오류 덤프 정리 (확보: " + (Bg-FormatSize $freed) + ") 및 휴지통 비우기 완료.")
                } else {
                    Bg-Log ("  [완료] 오류 덤프 정리 완료 (확보: " + (Bg-FormatSize $freed) + ")")
                }
            }

            # [카드 B] 시스템 자가 복구 & 업데이트
            if ($Params.RepairSfcDism -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 46 "[5/12] DISM 이미지 복구(/RestoreHealth) 실행 중 (수 분 소요)..."
                Bg-Log "[시스템 복구] DISM /Online /Cleanup-Image /RestoreHealth 실행 시작..."
                $dismRes = Bg-RunExternalCapture -filePath "dism.exe" -arguments "/Online /Cleanup-Image /RestoreHealth"
                Bg-Log "  -> DISM 종료 코드: $($dismRes.ExitCode)"

                if (-not $SyncHash.CancelRequested) {
                    Bg-Progress 58 "[5/12] SFC 시스템 파일 무결성 검사(/scannow) 실행 중 (수 분 소요)..."
                    Bg-Log "[시스템 복구] SFC /scannow 실행 시작..."
                    $sfcRes = Bg-RunExternalCapture -filePath "sfc.exe" -arguments "/scannow"
                    $sfcLines = ($sfcRes.Output -split "`r?`n") | Where-Object { $_ -and ($_ -notmatch "^\s*$") -and ($_ -notmatch "%") }
                    $tailLine = $sfcLines | Select-Object -Last 2
                    foreach ($tl in $tailLine) { Bg-Log "  -> $tl" }
                    Bg-Log "  [완료] DISM + SFC 시스템 파일 무결성 복구 종료 (SFC 코드: $($sfcRes.ExitCode))"
                    $rebootRecommended = $true
                }
            }

            if ($Params.WingetUpgrade -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 68 "[6/12] winget 설치 앱 일괄 최신 업데이트 진행 중..."
                if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                    Bg-Log "[앱 업데이트] winget upgrade --all 무인 업데이트 실행 중..."
                    $wgRes = Bg-RunExternalCapture -filePath "winget" -arguments "upgrade --all --silent --accept-package-agreements --accept-source-agreements"
                    Bg-Log "  [완료] winget 일괄 업데이트 종료 (종료 코드: $($wgRes.ExitCode))"
                } else {
                    Bg-Log "  [건너뜀] 시스템에 winget이 설치되어 있지 않습니다."
                }
            }

            if ($Params.NetStackReset -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 75 "[7/12] 네트워크 스택 초기화(DNS · Winsock · TCP/IP) 중..."
                ipconfig /flushdns | Out-Null
                netsh winsock reset | Out-Null
                netsh int ip reset | Out-Null
                ipconfig /registerdns | Out-Null
                $rebootRecommended = $true
                Bg-Log "[네트워크 복구] DNS 플러시, Winsock 및 TCP/IP 스택 초기화 완료. (재부팅 후 최종 적용)"
            }

            # [카드 C] 부팅 · 백그라운드 · 반응속도 튜닝
            if ($Params.UltimatePower -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 81 "[8/12] 최고 성능(Ultimate Performance) 전원 계획 활성화 중..."
                $ultTemplate = "e9a42b02-d5df-448d-aa00-03f14749eb61"
                $listRes = Bg-RunExternalCapture -filePath "powercfg.exe" -arguments "/list"
                $targetGuid = $null
                $mExist = [regex]::Match($listRes.Output, '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s*\([^)]*(Ultimate Performance|최고 성능)[^)]*\)')
                if ($mExist.Success) {
                    $targetGuid = $mExist.Groups[1].Value
                } else {
                    $dupRes = Bg-RunExternalCapture -filePath "powercfg.exe" -arguments "-duplicatescheme $ultTemplate"
                    $mDup = [regex]::Match($dupRes.Output, '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})')
                    if ($mDup.Success) { $targetGuid = $mDup.Groups[1].Value }
                }

                if ($targetGuid) {
                    $actRes = Bg-RunExternalCapture -filePath "powercfg.exe" -arguments "/setactive $targetGuid"
                    if ($actRes.ExitCode -eq 0) {
                        Bg-Log "[전원] 최고 성능(Ultimate Performance) 전원 계획 활성화 완료 ($targetGuid)."
                    } else {
                        Bg-Log "[전원] 최고 성능 활성화 제한됨 (Modern Standby 환경일 수 있음, 코드: $($actRes.ExitCode))."
                    }
                } else {
                    Bg-Log "[전원] 최고 성능 전원 계획 생성을 지원하지 않는 환경입니다. (Modern Standby 등)"
                }
            }

            if ($Params.MouseNoAccel -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 85 "[9/12] 마우스 가속(포인터 정확도 향상) 완전 해제 중..."
                $mousePath = "HKCU:\Control Panel\Mouse"
                if (-not (Test-Path $mousePath)) { New-Item -Path $mousePath -Force | Out-Null }
                Set-ItemProperty -Path $mousePath -Name "MouseSpeed" -Type String -Value "0" -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $mousePath -Name "MouseThreshold1" -Type String -Value "0" -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $mousePath -Name "MouseThreshold2" -Type String -Value "0" -ErrorAction SilentlyContinue
                $rebootRecommended = $true
                Bg-Log "[입력 튜닝] 마우스 포인터 정확도 향상(가속) 완전 해제 완료. (로그아웃/재부팅 후 반영)"
            }

            if ($Params.DisableMpo -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 89 "[10/12] MPO(Multi-Plane Overlay) 비활성화 적용 중..."
                $dwmPath = "HKLM:\SOFTWARE\Microsoft\Windows\Dwm"
                if (-not (Test-Path $dwmPath)) { New-Item -Path $dwmPath -Force | Out-Null }
                Set-ItemProperty -Path $dwmPath -Name "OverlayTestMode" -Type DWord -Value 5 -ErrorAction SilentlyContinue
                $rebootRecommended = $true
                Bg-Log "[그래픽 튜닝] DWM MPO 비활성화(OverlayTestMode=5) 적용 완료. (재부팅 후 반영)"
            }

            if ($Params.EnableHags -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 93 "[11/12] HAGS(하드웨어 가속 GPU 예약) 활성화 중..."
                $gfxPath = "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers"
                if (-not (Test-Path $gfxPath)) { New-Item -Path $gfxPath -Force | Out-Null }
                Set-ItemProperty -Path $gfxPath -Name "HwSchMode" -Type DWord -Value 2 -ErrorAction SilentlyContinue
                $rebootRecommended = $true
                Bg-Log "[그래픽 튜닝] HAGS(하드웨어 가속 GPU 예약, HwSchMode=2) 활성화 완료. (재부팅 후 반영)"
            }

            if ($Params.LimitBgApps -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 97 "[12/12] 백그라운드 UWP 앱 실행 제한 적용 중..."
                $bgPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications"
                if (-not (Test-Path $bgPath)) { New-Item -Path $bgPath -Force | Out-Null }
                Set-ItemProperty -Path $bgPath -Name "GlobalUserDisabled" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                $appPriv = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy"
                if (-not (Test-Path $appPriv)) { New-Item -Path $appPriv -Force | Out-Null }
                Set-ItemProperty -Path $appPriv -Name "LetAppsRunInBackground" -Type DWord -Value 2 -ErrorAction SilentlyContinue
                Bg-Log "[백그라운드] 불필요한 UWP 앱의 백그라운드 상시 실행을 제한했습니다."
            }

            if ($totalFreedBytes -gt 0) {
                $freedLabel = Bg-FormatSize $totalFreedBytes
                $SyncHash.Window.Dispatcher.Invoke([Action]{
                    $SyncHash.TxtCleanupEstimate.Text = "최근 정리로 확보된 용량: 약 $freedLabel"
                })
            }

            if ($SyncHash.CancelRequested) {
                Bg-Progress 0 "작업 중지됨"
                Bg-Log "=== 사용자 요청으로 PC 유지보수 작업이 중간에 중지되었습니다 ==="
            } else {
                $freedMsg = if ($totalFreedBytes -gt 0) { " (확보 용량: 약 " + (Bg-FormatSize $totalFreedBytes) + ")" } else { "" }
                $rebootNote = if ($rebootRecommended) { "`n`n* 일부 시스템/네트워크/그래픽 튜닝 항목은 PC 재부팅 후 최종 적용됩니다." } else { "" }
                Bg-Progress 100 "완료: PC 유지보수 및 정밀 최적화 종료$freedMsg"
                Bg-Log "=== PC 유지보수 및 정밀 최적화 작업이 완료되었습니다!$freedMsg ==="
                $SyncHash.Window.Dispatcher.Invoke([Action]{
                    [System.Windows.MessageBox]::Show("선택한 PC 유지보수 및 정밀 최적화 작업이 완료되었습니다!$freedMsg$rebootNote", "유지보수 완료", "OK", "Information")
                })
            }
        } catch {
            Bg-Log "[오류] 유지보수 작업 중 예외 발생: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생: 로그를 확인하세요."
        }
    }
})
