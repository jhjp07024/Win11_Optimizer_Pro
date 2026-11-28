# ==============================================================================
# 모듈 03: 탭 1 — 시스템 · 네트워크 · WSL2 최적화
# ==============================================================================
# 탭 1 일괄 선택 및 빠른 프리셋
$BtnSelectAll.Add_Click({
    $ChkRestorePoint.IsChecked = $true; $ChkRefreshRate.IsChecked = $true; $ChkScale.IsChecked = $true
    $ChkPowerGame.IsChecked = $true; $ChkBloatware.IsChecked = $true; $ChkExplorer.IsChecked = $true
    $ChkShowFileExt.IsChecked = $true; $ChkClassicMenu.IsChecked = $true; $ChkSsdOpt.IsChecked = $true
    $ChkPrivacyAds.IsChecked = $true; $ChkTaskbar.IsChecked = $true; $ChkTaskbarLeft.IsChecked = $true
    $ChkStartAllApps.IsChecked = $true; $ChkDriverGuard.IsChecked = $true; $ChkFastDns.IsChecked = $true
    $ChkWsl2.IsChecked = $true; $ChkCleanup.IsChecked = $true
    Set-UiProgress 0 "프리셋: 전체 항목 선택됨"
})

$BtnDeselectAll.Add_Click({
    $ChkRestorePoint.IsChecked = $false; $ChkRefreshRate.IsChecked = $false; $ChkScale.IsChecked = $false
    $ChkPowerGame.IsChecked = $false; $ChkBloatware.IsChecked = $false; $ChkExplorer.IsChecked = $false
    $ChkShowFileExt.IsChecked = $false; $ChkClassicMenu.IsChecked = $false; $ChkSsdOpt.IsChecked = $false
    $ChkPrivacyAds.IsChecked = $false; $ChkTaskbar.IsChecked = $false; $ChkTaskbarLeft.IsChecked = $false
    $ChkStartAllApps.IsChecked = $false; $ChkDriverGuard.IsChecked = $false; $ChkFastDns.IsChecked = $false
    $ChkWsl2.IsChecked = $false; $ChkCleanup.IsChecked = $false
    Set-UiProgress 0 "프리셋: 전체 항목 해제됨"
})

$BtnPresetRecommended.Add_Click({
    $ChkRestorePoint.IsChecked = $true; $ChkRefreshRate.IsChecked = $true; $ChkScale.IsChecked = $false
    $ChkPowerGame.IsChecked = $true; $ChkBloatware.IsChecked = $true; $ChkExplorer.IsChecked = $true
    $ChkShowFileExt.IsChecked = $true; $ChkClassicMenu.IsChecked = $true; $ChkSsdOpt.IsChecked = $true
    $ChkPrivacyAds.IsChecked = $true; $ChkTaskbar.IsChecked = $true; $ChkTaskbarLeft.IsChecked = $true
    $ChkStartAllApps.IsChecked = $false; $ChkDriverGuard.IsChecked = $true; $ChkFastDns.IsChecked = $true
    $ChkWsl2.IsChecked = $false; $ChkCleanup.IsChecked = $true
    Set-UiProgress 0 "프리셋 적용: 권장 기본 세팅 (외부 셸 패치 제외 안전 최적화)"
    Write-UiLog "[프리셋] '권장 기본 세팅' 항목이 선택되었습니다."
})

$BtnPresetGaming.Add_Click({
    $ChkRestorePoint.IsChecked = $true; $ChkRefreshRate.IsChecked = $true; $ChkScale.IsChecked = $false
    $ChkPowerGame.IsChecked = $true; $ChkBloatware.IsChecked = $true; $ChkExplorer.IsChecked = $false
    $ChkShowFileExt.IsChecked = $true; $ChkClassicMenu.IsChecked = $false; $ChkSsdOpt.IsChecked = $true
    $ChkPrivacyAds.IsChecked = $true; $ChkTaskbar.IsChecked = $true; $ChkTaskbarLeft.IsChecked = $false
    $ChkStartAllApps.IsChecked = $false; $ChkDriverGuard.IsChecked = $true; $ChkFastDns.IsChecked = $true
    $ChkWsl2.IsChecked = $false; $ChkCleanup.IsChecked = $true
    Set-UiProgress 0 "프리셋 적용: 게이밍 최대 성능 (주사율·고성능·SSD·빠른 DNS·드라이버 보호)"
    Write-UiLog "[프리셋] '게이밍 최대 성능' 항목이 선택되었습니다."
})

# 디스플레이 설정 창 / 로그 폴더 / 전원 제어
$BtnOpenDisplay.Add_Click({
    Start-Process "ms-settings:display"
    Write-UiLog "Windows 디스플레이 설정 창을 열었습니다."
})

# ==============================================================================
# 비동기 실행 작업 4: 시스템 · 네트워크 · WSL2 최적화 일괄 적용
# ==============================================================================
$SyncHash.BtnApply.Add_Click({
    Clear-UiLog
    $selectedText = if ($null -ne $CmbScale.SelectedItem) { $CmbScale.SelectedItem.Content.ToString() } else { "100%" }
    $scalePercent = [int]($selectedText -replace '[^0-9]', '')

    $optParams = @{
        RestorePoint = [bool]$ChkRestorePoint.IsChecked
        RefreshRate  = [bool]$ChkRefreshRate.IsChecked
        Scale        = [bool]$ChkScale.IsChecked
        ScalePercent = $scalePercent
        PowerGame    = [bool]$ChkPowerGame.IsChecked
        Bloatware    = [bool]$ChkBloatware.IsChecked
        Explorer     = [bool]$ChkExplorer.IsChecked
        ShowFileExt  = [bool]$ChkShowFileExt.IsChecked
        ClassicMenu  = [bool]$ChkClassicMenu.IsChecked
        SsdOpt       = [bool]$ChkSsdOpt.IsChecked
        PrivacyAds   = [bool]$ChkPrivacyAds.IsChecked
        Taskbar      = [bool]$ChkTaskbar.IsChecked
        TaskbarLeft  = [bool]$ChkTaskbarLeft.IsChecked
        StartAllApps = [bool]$ChkStartAllApps.IsChecked
        DriverGuard  = [bool]$ChkDriverGuard.IsChecked
        FastDns      = [bool]$ChkFastDns.IsChecked
        DnsIndex     = $CmbDnsProvider.SelectedIndex
        Wsl2         = [bool]$ChkWsl2.IsChecked
        Cleanup      = [bool]$ChkCleanup.IsChecked
    }

    Start-BackgroundTask -Parameters $optParams -ScriptBlock {
        Bg-Progress 5 "시스템 최적화 작업 초기화 중..."
        Bg-Log "=== 최적화 작업을 시작합니다 ==="
        $restartExplorer = $false

        try {
            if ($Params.RestorePoint -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 10 "[0/16] 시스템 복원 지점 백업 생성 중..."
                Bg-Log "[백업] 시스템 보호 활성화 및 복원 지점 생성 중..."
                try {
                    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
                    $srReg = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore"
                    if (-not (Test-Path $srReg)) { New-Item -Path $srReg -Force | Out-Null }
                    Set-ItemProperty -Path $srReg -Name "SystemRestorePointCreationFrequency" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                    Checkpoint-Computer -Description "Win11_Optimizer_Backup" -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
                    Bg-Log "[백업] 시스템 복원 지점('Win11_Optimizer_Backup') 생성 완료."
                } catch {
                    Bg-Log "[백업] 복원 지점 생성 건너뜀 (이미 최근 생성되었거나 환경 제한): $($_.Exception.Message)"
                }
            }

            if ($Params.RefreshRate -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 16 "[1/16] 모니터 최대 주사율(Hz) 적용 중..."
                $hzResults = [DisplayHelper]::SetAllMonitorsMaxRefreshRate()
                foreach ($line in $hzResults) { Bg-Log "[주사율] $line" }
            }

            if ($Params.Scale -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 22 "[2/16] 디스플레이 배율(DPI) 변경 중..."
                $dpiValue = [int]([math]::Round(96 * ($Params.ScalePercent / 100)))
                $desktopPath = "HKCU:\Control Panel\Desktop"
                if (-not (Test-Path $desktopPath)) { New-Item -Path $desktopPath -Force | Out-Null }
                Set-ItemProperty -Path $desktopPath -Name "LogPixels" -Type DWord -Value $dpiValue
                Set-ItemProperty -Path $desktopPath -Name "Win8DpiScaling" -Type DWord -Value 1
                Bg-Log "[배율] 디스플레이 배율을 $($Params.ScalePercent)% (DPI: $dpiValue)로 설정했습니다. (로그아웃 후 반영)"
            }

            if ($Params.PowerGame -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 28 "[3/16] 전원 고성능 및 게임 모드 설정 중..."
                powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c | Out-Null
                powercfg -change -standby-timeout-ac 0 | Out-Null
                $gameBarPath = "HKCU:\Software\Microsoft\GameBar"
                if (-not (Test-Path $gameBarPath)) { New-Item -Path $gameBarPath -Force | Out-Null }
                Set-ItemProperty -Path $gameBarPath -Name "AutoGameModeEnabled" -Type DWord -Value 1
                Bg-Log "[성능] 전원 '고성능', PC 절전 안 함 및 Windows '게임 모드' 활성화 완료."
            }

            if ($Params.Bloatware -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 35 "[4/16] OneDrive 및 불필요한 기본 앱 제거 중..."
                Bg-Log "[정리] OneDrive 프로세스 종료 및 완전 제거 중..."
                Stop-Process -Name "OneDrive" -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 400

                $oneDriveSetup64 = "$env:SystemRoot\SysWOW64\OneDriveSetup.exe"
                $oneDriveSetup32 = "$env:SystemRoot\System32\OneDriveSetup.exe"
                if (Test-Path $oneDriveSetup64) {
                    Start-Process -FilePath $oneDriveSetup64 -ArgumentList "/uninstall" -WindowStyle Hidden -Wait
                    Bg-Log "[정리] OneDrive 완전 제거(Uninstall) 완료."
                } elseif (Test-Path $oneDriveSetup32) {
                    Start-Process -FilePath $oneDriveSetup32 -ArgumentList "/uninstall" -WindowStyle Hidden -Wait
                    Bg-Log "[정리] OneDrive 완전 제거(Uninstall) 완료."
                }

                $odClsid = "HKCU:\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}"
                if (-not (Test-Path $odClsid)) { New-Item -Path $odClsid -Force | Out-Null }
                Set-ItemProperty -Path $odClsid -Name "System.IsPinnedToNameSpaceTree" -Type DWord -Value 0

                $bloatwareList = @(
                    "*Microsoft.BingNews*", "*Microsoft.BingWeather*", "*Microsoft.Getstarted*",
                    "*Microsoft.MicrosoftOfficeHub*", "*Microsoft.MicrosoftSolitaireCollection*",
                    "*Microsoft.People*", "*Microsoft.PowerAutomateDesktop*", "*Microsoft.Todos*",
                    "*Microsoft.WindowsFeedbackHub*", "*Microsoft.YourPhone*", "*Microsoft.ZuneMusic*",
                    "*Microsoft.ZuneVideo*", "*Clipchamp.Clipchamp*", "*Disney*", "*Spotify*"
                )
                $removedCount = 0
                foreach ($app in $bloatwareList) {
                    if ($SyncHash.CancelRequested) { break }
                    $pkgs = Get-AppxPackage -Name $app -ErrorAction SilentlyContinue
                    foreach ($p in $pkgs) {
                        Bg-Log "  - 제거 중: $($p.Name)"
                        $p | Remove-AppxPackage -ErrorAction SilentlyContinue
                        $removedCount++
                    }
                }

                $runPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
                foreach ($target in @("OneDrive", "MicrosoftEdgeAutoLaunch*", "com.squirrel.Teams.Teams")) {
                    $props = (Get-Item -Path $runPath -ErrorAction SilentlyContinue).Property | Where-Object { $_ -like $target }
                    foreach ($prop in $props) { Remove-ItemProperty -Path $runPath -Name $prop -ErrorAction SilentlyContinue }
                }
                $restartExplorer = $true
                Bg-Log "[정리] 기본 앱 ${removedCount}개 제거 및 시작 프로그램 정리 완료."
            }

            if ($Params.Explorer -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 44 "[5/16] 파일 탐색기 구성 최적화 중..."
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "LaunchTo" -Type DWord -Value 1
                Set-ItemProperty -Path $advPath -Name "ShowRecent" -Type DWord -Value 0
                Set-ItemProperty -Path $advPath -Name "ShowFrequent" -Type DWord -Value 0

                $homeClsid = "HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}"
                if (-not (Test-Path $homeClsid)) { New-Item -Path $homeClsid -Force | Out-Null }
                Set-ItemProperty -Path $homeClsid -Name "System.IsPinnedToNameSpaceTree" -Type DWord -Value 0

                $galleryClsid = "HKCU:\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}"
                if (-not (Test-Path $galleryClsid)) { New-Item -Path $galleryClsid -Force | Out-Null }
                Set-ItemProperty -Path $galleryClsid -Name "System.IsPinnedToNameSpaceTree" -Type DWord -Value 0

                $restartExplorer = $true
                Bg-Log "[탐색기] '내 PC' 시작 및 홈/즐겨찾기/갤러리 삭제 완료."
            }

            if ($Params.ShowFileExt -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 49 "[6/16] 파일 확장명 및 숨김 파일 표시 설정 중..."
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "HideFileExt" -Type DWord -Value 0
                Set-ItemProperty -Path $advPath -Name "Hidden" -Type DWord -Value 1
                $restartExplorer = $true
                Bg-Log "[확장자/숨김] 알려진 파일 확장명 숨기기 해제 및 숨긴 파일·폴더 표시 완료."
            }

            if ($Params.ClassicMenu -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 54 "[7/16] Win10 클래식 우클릭 메뉴 적용 중..."
                $classicPath = "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"
                if (-not (Test-Path $classicPath)) { New-Item -Path $classicPath -Force | Out-Null }
                Set-ItemProperty -Path $classicPath -Name "(Default)" -Value "" -Force
                $restartExplorer = $true
                Bg-Log "[우클릭] Windows 10 클래식 전체 우클릭 메뉴 적용 완료."
            }

            if ($Params.SsdOpt -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 60 "[8/16] SSD TRIM 및 최대 절전 해제 중..."
                powercfg -h off | Out-Null
                fsutil behavior set disablelastaccess 1 | Out-Null
                Set-Service -Name "defragsvc" -StartupType Automatic -ErrorAction SilentlyContinue
                Start-Service -Name "defragsvc" -ErrorAction SilentlyContinue
                $ssdDisks = Get-PhysicalDisk | Where-Object { $_.MediaType -eq "SSD" }
                foreach ($disk in $ssdDisks) {
                    $partitions = Get-Partition -DiskNumber $disk.DeviceId -ErrorAction SilentlyContinue
                    foreach ($part in $partitions) {
                        if ($part.DriveLetter) {
                            Optimize-Volume -DriveLetter $part.DriveLetter -ReTrim -ErrorAction SilentlyContinue
                            Bg-Log "[SSD] 드라이브 ($($part.DriveLetter):) TRIM 최적화 실행 완료 ($($disk.FriendlyName))."
                        }
                    }
                }
            }

            if ($Params.PrivacyAds -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 65 "[9/16] 광고 차단 및 개인정보 보호 설정 중..."
                $explorerPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer"
                if (-not (Test-Path $explorerPolicy)) { New-Item -Path $explorerPolicy -Force | Out-Null }
                Set-ItemProperty -Path $explorerPolicy -Name "HideRecommendedSection" -Type DWord -Value 1

                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "Start_IrisRecommendations" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $advPath -Name "Start_TrackProgs" -Type DWord -Value 0 -ErrorAction SilentlyContinue

                $cdmPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
                if (-not (Test-Path $cdmPath)) { New-Item -Path $cdmPath -Force | Out-Null }
                foreach ($key in @("RotatingLockScreenOverlayEnabled","SubscribedContent-338387Enabled","SubscribedContent-338388Enabled","SubscribedContent-338389Enabled","SubscribedContent-338393Enabled","SubscribedContent-353694Enabled","SubscribedContent-353696Enabled","SubscribedContent-310093Enabled","SystemPaneSuggestionsEnabled","SoftLandingEnabled")) {
                    Set-ItemProperty -Path $cdmPath -Name $key -Type DWord -Value 0 -ErrorAction SilentlyContinue
                }

                $adInfoPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo"
                if (-not (Test-Path $adInfoPath)) { New-Item -Path $adInfoPath -Force | Out-Null }
                Set-ItemProperty -Path $adInfoPath -Name "Enabled" -Type DWord -Value 0

                $dataCollectionPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"
                if (-not (Test-Path $dataCollectionPath)) { New-Item -Path $dataCollectionPath -Force | Out-Null }
                Set-ItemProperty -Path $dataCollectionPath -Name "AllowTelemetry" -Type DWord -Value 1

                $restartExplorer = $true
                Bg-Log "[개인정보/광고] 시작 추천 제거, 잠금 화면 팁/광고 차단 및 진단 데이터 최소화 완료."
            }

            if ($Params.Taskbar -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 70 "[10/16] 작업 표시줄 위젯/Copilot/검색창 정리 중..."
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                $searchPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search"
                if (-not (Test-Path $searchPath)) { New-Item -Path $searchPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "TaskbarDa" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $searchPath -Name "SearchboxTaskbarMode" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $advPath -Name "ShowCopilotButton" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                $copilotPolicy = "HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot"
                if (-not (Test-Path $copilotPolicy)) { New-Item -Path $copilotPolicy -Force | Out-Null }
                Set-ItemProperty -Path $copilotPolicy -Name "TurnOffWindowsCopilot" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                $restartExplorer = $true
                Bg-Log "[작업 표시줄] 위젯 숨기기, 검색 아이콘 축소 및 Copilot 버튼 비활성화 완료."
            }

            if ($Params.TaskbarLeft -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 73 "[11/16] 작업 표시줄 왼쪽 정렬 적용 중..."
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "TaskbarAl" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                $restartExplorer = $true
                Bg-Log "[작업 표시줄] 아이콘 정렬을 왼쪽(Windows 10 스타일)으로 변경 완료."
            }

            if ($Params.StartAllApps -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 77 "[12/16] Windows 10 클래식 시작 메뉴(ExplorerPatcher) 설정 중..."
                try { Add-MpPreference -ExclusionPath "$env:ProgramFiles\ExplorerPatcher" -ErrorAction SilentlyContinue } catch {}
                if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                    $epInstalled = Bg-InstallPkg -pkgId "valinet.ExplorerPatcher" -displayName "ExplorerPatcher (Win10 시작 메뉴)"
                    if ($epInstalled) {
                        $epReg = "HKCU:\Software\ExplorerPatcher"
                        if (-not (Test-Path $epReg)) { New-Item -Path $epReg -Force | Out-Null }
                        Set-ItemProperty -Path $epReg -Name "StartStyle" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                        Set-ItemProperty -Path $epReg -Name "StartShowMoreTiles" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                        Set-ItemProperty -Path $epReg -Name "StartMaximumFrequentApps" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                        $restartExplorer = $true
                        Bg-Log "[시작 메뉴] ExplorerPatcher 설치 및 Windows 10 클래식 시작 메뉴 설정 완료."
                    }
                }
            }

            if ($Params.DriverGuard -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 81 "[13/16] 드라이버 덮어쓰기 차단 및 키보드 가속 중..."
                $wuPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
                if (-not (Test-Path $wuPolicy)) { New-Item -Path $wuPolicy -Force | Out-Null }
                Set-ItemProperty -Path $wuPolicy -Name "ExcludeWUDriversInQualityUpdate" -Type DWord -Value 1
                $kbdPath = "HKCU:\Control Panel\Keyboard"
                if (-not (Test-Path $kbdPath)) { New-Item -Path $kbdPath -Force | Out-Null }
                Set-ItemProperty -Path $kbdPath -Name "KeyboardDelay" -Type String -Value "0" -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $kbdPath -Name "KeyboardSpeed" -Type String -Value "31" -ErrorAction SilentlyContinue
                Bg-Log "[드라이버/입력] Windows Update 드라이버 강제 업데이트 차단 및 키보드 반응속도 최적화 완료."
            }

            if ($Params.FastDns -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 85 "[15/16] 빠른 DNS 및 네트워크 어댑터 최적화 중..."
                $dnsServers = if ($Params.DnsIndex -eq 1) { @("8.8.8.8", "8.8.4.4") } else { @("1.1.1.1", "1.0.0.1") }
                $dnsLabel   = if ($Params.DnsIndex -eq 1) { "Google (8.8.8.8 / 8.8.4.4)" } else { "Cloudflare (1.1.1.1 / 1.0.0.1)" }

                $activeAdapters = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq "Up" }
                foreach ($nic in $activeAdapters) {
                    Set-DnsClientServerAddress -InterfaceIndex $nic.InterfaceIndex -ServerAddresses $dnsServers -ErrorAction SilentlyContinue
                    Disable-NetAdapterPowerManagement -Name $nic.Name -ErrorAction SilentlyContinue
                    Bg-Log "[네트워크] '$($nic.Name)' 어댑터 DNS -> $dnsLabel 적용 및 절전 해제 완료."
                }
                ipconfig /flushdns | Out-Null
            }

            if ($Params.Wsl2 -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 89 "[16/16] WSL2 및 가상 머신 플랫폼 기능 활성화 중..."
                Bg-Log "[가상화/WSL2] Microsoft-Windows-Subsystem-Linux 및 VirtualMachinePlatform 활성화 중..."
                dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart | Out-Null
                dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart | Out-Null
                Bg-Log "[가상화/WSL2] WSL2 및 가상 머신 플랫폼 활성화 완료. (재부팅 후 최종 적용)"
            }

            if ($Params.Cleanup -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 93 "[14/16] 임시 파일(%TEMP%) 및 Windows.old 정리 중..."
                Bg-Log "[디스크 정리] 임시 파일 및 이전 Windows 잔여물 정리 중..."
                foreach ($dir in (@($env:TEMP, "$env:SystemRoot\Temp") | Select-Object -Unique)) {
                    if (Test-Path $dir) { Get-ChildItem -Path $dir -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
                }
                Bg-Log "[디스크 정리] 사용자 및 시스템 임시 파일(%TEMP%) 정리 완료."

                $winOldPath = "$env:SystemDrive\Windows.old"
                if (Test-Path $winOldPath) {
                    Bg-Log "[디스크 정리] C:\Windows.old 폴더 감지됨 -> 소유권 확보 및 삭제 진행 중..."
                    Start-Process -FilePath "takeown.exe" -ArgumentList "/F `"$winOldPath`" /R /A /D Y" -WindowStyle Hidden -Wait
                    Start-Process -FilePath "icacls.exe" -ArgumentList "`"$winOldPath`" /grant Administrators:F /T /C /Q" -WindowStyle Hidden -Wait
                    Remove-Item -Path $winOldPath -Recurse -Force -ErrorAction SilentlyContinue
                    Bg-Log "[디스크 정리] C:\Windows.old 폴더 정리 완료."
                }

                Start-Process -FilePath "dism.exe" -ArgumentList "/Online /Cleanup-Image /StartComponentCleanup" -WindowStyle Hidden -Wait
                Bg-Log "[디스크 정리] DISM 컴포넌트 캐시 정리 완료."
            }

            if ($restartExplorer -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 98 "파일 탐색기 재시작 중..."
                Bg-Log "[시스템] 변경 사항 즉시 반영을 위해 파일 탐색기를 재시작합니다..."
                Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 1200
                if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
                    Start-Process "explorer.exe"
                    Start-Sleep -Milliseconds 800
                }
            }

            if ($SyncHash.CancelRequested) {
                Bg-Progress 0 "작업 중지됨"
                Bg-Log "=== 사용자 요청으로 작업이 중간에 중지되었습니다 ==="
            } else {
                Bg-Progress 100 "완료: 선택한 시스템 최적화 적용이 완료되었습니다!"
                Bg-Log "=== 모든 선택 항목 적용이 완료되었습니다! ==="
                if (Bg-IsDispatcherReady) {
                    try {
                        $SyncHash.Window.Dispatcher.Invoke([Action]{
                            [System.Windows.MessageBox]::Show("선택한 최적화 설정 적용이 완료되었습니다!", "완료", "OK", "Information")
                        })
                    } catch {}
                }
            }
        } catch {
            Bg-Log "[오류] 최적화 실행 중 예외 발생: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생: 로그를 확인하세요."
        }
    }
})
