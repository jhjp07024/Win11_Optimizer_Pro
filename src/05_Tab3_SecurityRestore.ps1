# ==============================================================================
# 모듈 05: 탭 3 — Windows Defender 보안 제어 & 순정 상태 대칭 원상복구
# ==============================================================================
# 8. Windows Defender 실시간 보호 상태 조회
function Update-DefenderStatus {
    try {
        $mpStatus = Get-MpComputerStatus -ErrorAction Stop
        if ($mpStatus.RealTimeProtectionEnabled) {
            $TxtDefenderStatus.Text = "  (켜짐 ON - 보호 활성)"
            $TxtDefenderStatus.Foreground = (Get-ThemeBrush "BrushSuccessText" "#047857")
            return $true
        } else {
            $TxtDefenderStatus.Text = "  (꺼짐 OFF - 감시 중지)"
            $TxtDefenderStatus.Foreground = (Get-ThemeBrush "BrushDangerText" "#B91C1C")
            return $false
        }
    } catch {
        $TxtDefenderStatus.Text = "  (확인 불가 / 타사 백신)"
        $TxtDefenderStatus.Foreground = (Get-ThemeBrush "BrushTextMuted" "#64748B")
        return $null
    }
}


# Windows Defender 제어 버튼 이벤트
$BtnDefenderOn.Add_Click({
    Set-UiProgress 30 "[보안] Windows Defender 실시간 보호 활성화 중..."
    Write-UiLog "[보안] Windows Defender 실시간 보호를 켜는 중..."
    try {
        $defPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender"
        $rtpPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection"
        Remove-ItemProperty -Path $defPolicy -Name "DisableAntiSpyware" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $rtpPolicy -Name "DisableRealtimeMonitoring" -ErrorAction SilentlyContinue
        Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 500
    } catch {}

    $isOn = Update-DefenderStatus
    if ($isOn -eq $true) {
        Write-UiLog "[보안] Windows Defender 실시간 보호가 활성화(ON) 되었습니다."
        Set-UiProgress 100 "완료: Windows Defender 실시간 보호 켜짐(ON)"
    } else {
        Write-UiLog "[보안] 변조 방지(Tamper Protection)가 켜져 있습니다. 열리는 보안 창에서 스위치를 직접 켜주세요."
        Set-UiProgress 100 "안내: Windows 보안 창에서 직접 켜기 필요"
        Start-Process "windowsdefender://threatsettings"
    }
})

$BtnDefenderOff.Add_Click({
    Set-UiProgress 30 "[보안] Windows Defender 실시간 보호 중지 시도 중..."
    Write-UiLog "[보안] Windows Defender 실시간 보호 끄기 시도 중..."
    try {
        $rtpPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection"
        if (-not (Test-Path $rtpPolicy)) { New-Item -Path $rtpPolicy -Force | Out-Null }
        Set-ItemProperty -Path $rtpPolicy -Name "DisableRealtimeMonitoring" -Type DWord -Value 1 -ErrorAction SilentlyContinue
        Set-MpPreference -DisableRealtimeMonitoring $true -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 600
    } catch {}

    $isOn = Update-DefenderStatus
    if ($isOn -eq $false) {
        Write-UiLog "[보안] Windows Defender 실시간 보호가 비활성화(OFF) 되었습니다."
        Set-UiProgress 100 "완료: Windows Defender 실시간 보호 꺼짐(OFF)"
    } else {
        Write-UiLog "[보안] Windows 11 '변조 방지(Tamper Protection)'가 활성화되어 자동 차단이 제한됩니다."
        Write-UiLog "[보안] 방금 열린 Windows 보안 창에서 '실시간 보호' 스위치를 끔으로 전환해 주세요."
        Set-UiProgress 100 "안내: Windows 보안 창에서 직접 끄기 필요"
        Start-Process "windowsdefender://threatsettings"
        [System.Windows.MessageBox]::Show(
            "Windows 11 기본 보안 정책(변조 방지)으로 인해 외부 스크립트의 강제 차단이 보호되고 있습니다.`n`n방금 열린 [바이러스 및 위협 방지 설정] 창에서 '실시간 보호' 스위치를 클릭해 끔으로 전환해 주세요.",
            "Windows 보안 창 안내", "OK", "Information"
        )
    }
})

$BtnAddExclusion.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $fbd.Description = "Windows Defender 실시간 감시 예외에 등록할 폴더를 선택하세요"
    $fbd.SelectedPath = $ScriptDir
    if ($fbd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        try {
            Add-MpPreference -ExclusionPath $fbd.SelectedPath -ErrorAction Stop
            Write-UiLog "[보안 예외] Defender 실시간 검사 제외 경로 등록 완료: $($fbd.SelectedPath)"
            [System.Windows.MessageBox]::Show("선택한 폴더가 Windows Defender 실시간 감시 예외에 등록되었습니다.`n경로: $($fbd.SelectedPath)", "예외 등록 완료", "OK", "Information")
        } catch {
            Write-UiLog "[보안 예외] 예외 등록 실패 (변조 방지 또는 타사 백신 영향): $($_.Exception.Message)"
        }
    }
})

$BtnOpenDefenderUI.Add_Click({
    Start-Process "windowsdefender://threatsettings"
    Start-Sleep -Milliseconds 500
    Update-DefenderStatus | Out-Null
    Write-UiLog "[보안] Windows Defender 바이러스 및 위협 방지 설정 창을 열었습니다."
})

# 탭 3 원상복구 전체 선택 / 해제
$BtnRevSelectAll.Add_Click({ foreach ($cb in $revCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $true } } })
$BtnRevDeselectAll.Add_Click({ foreach ($cb in $revCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $false } } })

# ==============================================================================
# 서비스 경량화 & Win11Opt 방화벽 규칙 대칭 복원 헬퍼 (DryRun/모킹 테스트 지원)
# ==============================================================================
function Invoke-ServiceRestore {
    param(
        [string]$BackupRegistryPath = "HKCU:\Software\Win11_Optimizer_Pro\ServiceBackup",
        [hashtable]$BackupStore = $null,
        [object[]]$CuratedDefaults = $null,
        [switch]$DryRun,
        [scriptblock]$ServiceAction = $null,
        [scriptblock]$CancelCheck = $null,
        [scriptblock]$LogCallback = $null
    )

    $writeLog = {
        param([string]$msg)
        if ($null -ne $LogCallback) { & $LogCallback $msg }
        elseif (Get-Command "Write-UiLog" -ErrorAction SilentlyContinue) { Write-UiLog $msg }
    }

    if ($null -eq $CuratedDefaults) {
        if (Get-Command "Get-ManagedServiceCatalog" -ErrorAction SilentlyContinue) {
            $CuratedDefaults = @(Get-ManagedServiceCatalog)
        } else {
            $CuratedDefaults = @(
                [PSCustomObject]@{ Name = "DiagTrack"; DefaultWin11StartType = "Automatic" },
                [PSCustomObject]@{ Name = "dmwappushservice"; DefaultWin11StartType = "Manual" },
                [PSCustomObject]@{ Name = "MapsBroker"; DefaultWin11StartType = "Automatic" },
                [PSCustomObject]@{ Name = "RetailDemo"; DefaultWin11StartType = "Manual" },
                [PSCustomObject]@{ Name = "Fax"; DefaultWin11StartType = "Manual" },
                [PSCustomObject]@{ Name = "RemoteRegistry"; DefaultWin11StartType = "Disabled" },
                [PSCustomObject]@{ Name = "WpcMonSvc"; DefaultWin11StartType = "Manual" },
                [PSCustomObject]@{ Name = "WSearch"; DefaultWin11StartType = "Automatic" },
                [PSCustomObject]@{ Name = "SysMain"; DefaultWin11StartType = "Automatic" },
                [PSCustomObject]@{ Name = "WerSvc"; DefaultWin11StartType = "Manual" },
                [PSCustomObject]@{ Name = "wisvc"; DefaultWin11StartType = "Manual" },
                [PSCustomObject]@{ Name = "XblAuthManager"; DefaultWin11StartType = "Manual" },
                [PSCustomObject]@{ Name = "XblGameSave"; DefaultWin11StartType = "Manual" },
                [PSCustomObject]@{ Name = "XboxNetApiSvc"; DefaultWin11StartType = "Manual" }
            )
        }
    }

    $validStartTypes = @("Automatic", "Manual", "Disabled")
    $plan = @()
    $plannedNames = @{}

    if ($null -ne $BackupStore) {
        foreach ($svcName in @($BackupStore.Keys)) {
            if ([string]::IsNullOrWhiteSpace([string]$svcName)) { continue }
            $origVal = [string]$BackupStore[$svcName]
            if ($origVal -eq "Auto") { $origVal = "Automatic" }
            if ($validStartTypes -contains $origVal) {
                $plan += [PSCustomObject]@{
                    Name            = [string]$svcName
                    TargetStartType = $origVal
                    Source          = "Backup"
                }
                $plannedNames[([string]$svcName).ToLowerInvariant()] = $true
            }
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($BackupRegistryPath) -and (Test-Path $BackupRegistryPath)) {
        try {
            $regKey = Get-Item -Path $BackupRegistryPath -ErrorAction SilentlyContinue
            if ($null -ne $regKey) {
                $propNames = @()
                try { $propNames = @($regKey.GetValueNames()) } catch { $propNames = @() }
                foreach ($svcName in $propNames) {
                    if ([string]::IsNullOrWhiteSpace($svcName)) { continue }
                    $origVal = [string]$regKey.GetValue($svcName)
                    if ($origVal -eq "Auto") { $origVal = "Automatic" }
                    if ($validStartTypes -contains $origVal) {
                        $plan += [PSCustomObject]@{
                            Name            = $svcName
                            TargetStartType = $origVal
                            Source          = "Backup"
                        }
                        $plannedNames[$svcName.ToLowerInvariant()] = $true
                    }
                }
            }
        } catch {
            & $writeLog "[주의] 서비스 백업 키 조회 실패: $($_.Exception.Message)"
        }
    }

    foreach ($item in $CuratedDefaults) {
        if ($null -eq $item -or [string]::IsNullOrWhiteSpace($item.Name)) { continue }
        $keyName = $item.Name.ToLowerInvariant()
        if ($plannedNames.ContainsKey($keyName)) { continue }
        $defType = [string]$item.DefaultWin11StartType
        if ($defType -eq "Auto") { $defType = "Automatic" }
        if ($validStartTypes -notcontains $defType) { continue }
        try {
            $liveSvc = Get-Service -Name $item.Name -ErrorAction SilentlyContinue
            if ($null -ne $liveSvc) {
                $curType = [string]$liveSvc.StartType
                if ($curType -eq "Auto") { $curType = "Automatic" }
                if ($curType -ne $defType) {
                    $plan += [PSCustomObject]@{
                        Name            = $item.Name
                        TargetStartType = $defType
                        Source          = "CuratedDefault"
                    }
                    $plannedNames[$keyName] = $true
                }
            }
        } catch {}
    }

    $restored = @()
    $errors = @()
    $cancelled = $false

    if ($plan.Count -eq 0) {
        & $writeLog "[복원] 복원할 서비스 경량화 백업 기록이 없거나 이미 기본 상태입니다."
        return [PSCustomObject]@{
            Success       = $true
            Cancelled     = $false
            DryRun        = [bool]$DryRun
            PlannedCount  = 0
            RestoredCount = 0
            Restored      = @()
            Errors        = @()
        }
    }

    foreach ($t in $plan) {
        if ($null -ne $CancelCheck -and (& $CancelCheck)) {
            $cancelled = $true
            & $writeLog "[중지됨] 사용자 요청으로 서비스 복원이 중단되었습니다."
            break
        }

        if ($DryRun) {
            & $writeLog "[DryRun][복원 예정] 서비스 '$($t.Name)' -> StartType=$($t.TargetStartType) (출처: $($t.Source))"
            $restored += [PSCustomObject]@{ Name = $t.Name; TargetStartType = $t.TargetStartType; Source = $t.Source }
            continue
        }

        try {
            if ($null -ne $ServiceAction) {
                & $ServiceAction $t.Name $t.TargetStartType
            } else {
                Set-Service -Name $t.Name -StartupType $t.TargetStartType -ErrorAction Stop
            }

            if ($t.Source -eq "Backup") {
                if ($null -ne $BackupStore) {
                    $BackupStore.Remove($t.Name)
                } elseif ((-not [string]::IsNullOrWhiteSpace($BackupRegistryPath)) -and (Test-Path $BackupRegistryPath)) {
                    Remove-ItemProperty -Path $BackupRegistryPath -Name $t.Name -ErrorAction SilentlyContinue
                }
            }

            $restored += [PSCustomObject]@{ Name = $t.Name; TargetStartType = $t.TargetStartType; Source = $t.Source }
            & $writeLog "[복원] 서비스 '$($t.Name)' 시작 유형을 '$($t.TargetStartType)'(으)로 복원했습니다. ($($t.Source))"
        } catch {
            $errMsg = "$($t.Name): $($_.Exception.Message)"
            $errors += $errMsg
            & $writeLog "[오류] 서비스 '$($t.Name)' 복원 실패: $($_.Exception.Message)"
        }
    }

    if ($null -eq $BackupStore -and (-not $DryRun) -and (-not [string]::IsNullOrWhiteSpace($BackupRegistryPath)) -and (Test-Path $BackupRegistryPath)) {
        try {
            $remKey = Get-Item -Path $BackupRegistryPath -ErrorAction SilentlyContinue
            if ($null -ne $remKey) {
                $remNames = @($remKey.GetValueNames() | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                if ($remNames.Count -eq 0) {
                    Remove-Item -Path $BackupRegistryPath -Force -ErrorAction SilentlyContinue
                }
            }
        } catch {}
    }

    return [PSCustomObject]@{
        Success       = ($errors.Count -eq 0)
        Cancelled     = $cancelled
        DryRun        = [bool]$DryRun
        PlannedCount  = $plan.Count
        RestoredCount = $restored.Count
        Restored      = @($restored)
        Errors        = @($errors)
    }
}

function Invoke-FirewallRestore {
    param(
        [string]$RulePrefix = "Win11Opt_",
        [string]$RuleGroup = "Win11_Optimizer_Pro",
        [switch]$DryRun,
        [scriptblock]$GetRulesCallback = $null,
        [scriptblock]$RemoveRuleCallback = $null,
        [scriptblock]$CancelCheck = $null,
        [scriptblock]$LogCallback = $null
    )

    $writeLog = {
        param([string]$msg)
        if ($null -ne $LogCallback) { & $LogCallback $msg }
        elseif (Get-Command "Write-UiLog" -ErrorAction SilentlyContinue) { Write-UiLog $msg }
    }

    $allRules = @()
    try {
        if ($null -ne $GetRulesCallback) {
            $allRules = @(& $GetRulesCallback)
        } elseif (Get-Command "Get-NetFirewallRule" -ErrorAction SilentlyContinue) {
            $allRules = @(Get-NetFirewallRule -ErrorAction SilentlyContinue)
        }
    } catch {
        & $writeLog "[오류] 방화벽 규칙 조회 실패: $($_.Exception.Message)"
        return [PSCustomObject]@{
            Success      = $false
            Cancelled    = $false
            DryRun       = [bool]$DryRun
            MatchedCount = 0
            RemovedCount = 0
            Removed      = @()
            Errors       = @($_.Exception.Message)
        }
    }

    $targets = @($allRules | Where-Object {
        $null -ne $_ -and (
            (-not [string]::IsNullOrWhiteSpace($_.Name) -and $_.Name -like "$RulePrefix*") -or
            (-not [string]::IsNullOrWhiteSpace($_.Group) -and $_.Group -eq $RuleGroup)
        )
    })

    $removed = @()
    $errors = @()
    $cancelled = $false

    if ($targets.Count -eq 0) {
        & $writeLog "[복원] 제거할 Win11_Optimizer_Pro 방화벽 규칙(${RulePrefix}*)이 없습니다."
        return [PSCustomObject]@{
            Success      = $true
            Cancelled    = $false
            DryRun       = [bool]$DryRun
            MatchedCount = 0
            RemovedCount = 0
            Removed      = @()
            Errors       = @()
        }
    }

    foreach ($rule in $targets) {
        if ($null -ne $CancelCheck -and (& $CancelCheck)) {
            $cancelled = $true
            & $writeLog "[중지됨] 사용자 요청으로 방화벽 규칙 정리가 중단되었습니다."
            break
        }

        if ($DryRun) {
            & $writeLog "[DryRun][제거 예정] 방화벽 규칙 '$($rule.Name)' (Group: $($rule.Group))"
            $removed += [string]$rule.Name
            continue
        }

        try {
            if ($null -ne $RemoveRuleCallback) {
                & $RemoveRuleCallback $rule
            } else {
                Remove-NetFirewallRule -Name $rule.Name -ErrorAction Stop
            }
            $removed += [string]$rule.Name
            & $writeLog "[복원] 방화벽 규칙 '$($rule.Name)'을(를) 제거했습니다."
        } catch {
            $errors += "$($rule.Name): $($_.Exception.Message)"
            & $writeLog "[오류] 방화벽 규칙 '$($rule.Name)' 제거 실패: $($_.Exception.Message)"
        }
    }

    return [PSCustomObject]@{
        Success      = ($errors.Count -eq 0)
        Cancelled    = $cancelled
        DryRun       = [bool]$DryRun
        MatchedCount = $targets.Count
        RemovedCount = $removed.Count
        Removed      = @($removed)
        Errors       = @($errors)
    }
}

# ==============================================================================
# 비동기 실행 작업 5: 원상복구 (체크된 항목만 선택 복구)
# ==============================================================================
$SyncHash.BtnRestore.Add_Click({
    $checkedRevCount = ($revCheckboxes | Where-Object { $null -ne $_ -and $_.IsChecked -eq $true }).Count
    if ($checkedRevCount -eq 0) {
        [System.Windows.MessageBox]::Show("복원할 항목을 1개 이상 선택해 주세요.", "안내", "OK", "Warning")
        return
    }

    Clear-UiLog
    $curatedSvc = @()
    if (Get-Command "Get-ManagedServiceCatalog" -ErrorAction SilentlyContinue) {
        $curatedSvc = @(Get-ManagedServiceCatalog)
    }

    $revParams = @{
        Count             = $checkedRevCount
        ClassicMenu       = [bool]$RevClassicMenu.IsChecked
        Explorer          = [bool]$RevExplorer.IsChecked
        ShowFileExt       = [bool]$RevShowFileExt.IsChecked
        Power             = [bool]$RevPower.IsChecked
        SsdOpt            = [bool]$RevSsdOpt.IsChecked
        PrivacyAds        = [bool]$RevPrivacyAds.IsChecked
        Taskbar           = [bool]$RevTaskbar.IsChecked
        TaskbarLeft       = [bool]$RevTaskbarLeft.IsChecked
        StartAllApps      = [bool]$RevStartAllApps.IsChecked
        DriverGuard       = [bool]$RevDriverGuard.IsChecked
        FastDns           = [bool]$RevFastDns.IsChecked
        Scale             = [bool]$RevScale.IsChecked
        MouseNoAccel      = [bool]$RevMouseNoAccel.IsChecked
        DisableMpo        = [bool]$RevDisableMpo.IsChecked
        EnableHags        = [bool]$RevEnableHags.IsChecked
        LimitBgApps       = [bool]$RevLimitBgApps.IsChecked
        BlockWuReboot     = [bool]$RevBlockWuReboot.IsChecked
        UsbNoSuspend      = [bool]$RevUsbNoSuspend.IsChecked
        VisualPerf        = [bool]$RevVisualPerf.IsChecked
        ServiceOpt        = [bool]$RevServiceOpt.IsChecked
        FirewallRules     = [bool]$RevFirewallRules.IsChecked
        ChromeMemTight    = [bool]$RevChromeMemTight.IsChecked
        CuratedServices   = $curatedSvc
        FnServiceRestore  = ${function:Invoke-ServiceRestore}.ToString()
        FnFirewallRestore = ${function:Invoke-FirewallRestore}.ToString()
    }

    Start-BackgroundTask -Parameters $revParams -ScriptBlock {
        $cnt = $Params.Count
        Bg-Progress 10 "선택한 ${cnt}개 항목 순정 복원 시작..."
        Bg-Log "=== 선택한 ${cnt}개 항목의 순정 상태 복원 작업을 시작합니다 ==="
        $restartExplorer = $false

        try {
            if ($Params.ClassicMenu -and (-not $SyncHash.CancelRequested)) {
                $classicBase = "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}"
                if (Test-Path $classicBase) { Remove-Item -Path $classicBase -Recurse -Force -ErrorAction SilentlyContinue }
                $restartExplorer = $true
                Bg-Log "[복원] 마우스 우클릭 메뉴를 Windows 11 기본값으로 복원했습니다."
            }

            if ($Params.Explorer -and (-not $SyncHash.CancelRequested)) {
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "LaunchTo" -Type DWord -Value 2
                Set-ItemProperty -Path $advPath -Name "ShowRecent" -Type DWord -Value 1
                Set-ItemProperty -Path $advPath -Name "ShowFrequent" -Type DWord -Value 1
                foreach ($clsid in @("{f874310e-b6b7-47dc-bc84-b9e6b38f5903}", "{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}")) {
                    $p = "HKCU:\Software\Classes\CLSID\$clsid"
                    if (Test-Path $p) { Remove-Item -Path $p -Recurse -Force -ErrorAction SilentlyContinue }
                }
                $restartExplorer = $true
                Bg-Log "[복원] 파일 탐색기 '홈', 즐겨찾기, '갤러리' 표시를 복원했습니다."
            }

            if ($Params.ShowFileExt -and (-not $SyncHash.CancelRequested)) {
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "HideFileExt" -Type DWord -Value 1
                Set-ItemProperty -Path $advPath -Name "Hidden" -Type DWord -Value 2
                $restartExplorer = $true
                Bg-Log "[복원] 확장명 숨기기 및 숨김 파일 표시 안 함을 Windows 기본값으로 복원했습니다."
            }

            Bg-Progress 40 "시스템 · 전원 · 개인정보 설정 복원 중..."

            if ($Params.Power -and (-not $SyncHash.CancelRequested)) {
                powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e | Out-Null
                powercfg -change -standby-timeout-ac 15 | Out-Null
                Bg-Log "[복원] 전원 관리 옵션을 '균형 조정'으로 복원했습니다."
            }

            if ($Params.SsdOpt -and (-not $SyncHash.CancelRequested)) {
                powercfg -h on | Out-Null
                fsutil behavior set disablelastaccess 0 | Out-Null
                Bg-Log "[복원] 최대 절전 모드(Hibernation) 및 기본 NTFS 액세스 기록 설정을 복원했습니다."
            }

            if ($Params.PrivacyAds -and (-not $SyncHash.CancelRequested)) {
                Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer" -Name "HideRecommendedSection" -ErrorAction SilentlyContinue
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "Start_IrisRecommendations" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $advPath -Name "Start_TrackProgs" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                $cdmPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
                if (-not (Test-Path $cdmPath)) { New-Item -Path $cdmPath -Force | Out-Null }
                foreach ($key in @("RotatingLockScreenOverlayEnabled","SubscribedContent-338387Enabled","SubscribedContent-338388Enabled","SubscribedContent-338389Enabled","SubscribedContent-338393Enabled","SubscribedContent-353694Enabled","SubscribedContent-353696Enabled","SubscribedContent-310093Enabled","SystemPaneSuggestionsEnabled","SoftLandingEnabled")) {
                    Set-ItemProperty -Path $cdmPath -Name $key -Type DWord -Value 1 -ErrorAction SilentlyContinue
                }
                $adInfoPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo"
                if (-not (Test-Path $adInfoPath)) { New-Item -Path $adInfoPath -Force | Out-Null }
                Set-ItemProperty -Path $adInfoPath -Name "Enabled" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" -Name "AllowTelemetry" -ErrorAction SilentlyContinue
                $restartExplorer = $true
                Bg-Log "[복원] 시작 메뉴 추천, 잠금 화면 팁/광고, 진단 데이터 설정을 기본값으로 복원했습니다."
            }

            Bg-Progress 65 "작업 표시줄 · 시작 메뉴 · 네트워크 복원 중..."

            if ($Params.Taskbar -and (-not $SyncHash.CancelRequested)) {
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                $searchPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search"
                if (-not (Test-Path $searchPath)) { New-Item -Path $searchPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "TaskbarDa" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $searchPath -Name "SearchboxTaskbarMode" -Type DWord -Value 2 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $advPath -Name "ShowCopilotButton" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path "HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot" -Name "TurnOffWindowsCopilot" -ErrorAction SilentlyContinue
                $restartExplorer = $true
                Bg-Log "[복원] 작업 표시줄 위젯, 기본 검색창, Copilot 버튼을 기본값으로 복원했습니다."
            }

            if ($Params.TaskbarLeft -and (-not $SyncHash.CancelRequested)) {
                $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $advPath)) { New-Item -Path $advPath -Force | Out-Null }
                Set-ItemProperty -Path $advPath -Name "TaskbarAl" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                $restartExplorer = $true
                Bg-Log "[복원] 작업 표시줄 아이콘 정렬을 기본 '가운데 정렬'로 복원했습니다."
            }

            if ($Params.StartAllApps -and (-not $SyncHash.CancelRequested)) {
                Bg-Log "[복원] ExplorerPatcher 제거 및 Windows 11 기본 시작 메뉴 복원 중..."
                if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                    Start-Process -FilePath "winget" -ArgumentList "uninstall --id valinet.ExplorerPatcher --silent" -WindowStyle Hidden -Wait
                }
                $epReg = "HKCU:\Software\ExplorerPatcher"
                if (Test-Path $epReg) { Remove-Item -Path $epReg -Recurse -Force -ErrorAction SilentlyContinue }
                $restartExplorer = $true
                Bg-Log "[복원] Windows 11 기본 시작 메뉴로 복원되었습니다."
            }

            if ($Params.DriverGuard -and (-not $SyncHash.CancelRequested)) {
                Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" -Name "ExcludeWUDriversInQualityUpdate" -ErrorAction SilentlyContinue
                $kbdPath = "HKCU:\Control Panel\Keyboard"
                if (-not (Test-Path $kbdPath)) { New-Item -Path $kbdPath -Force | Out-Null }
                Set-ItemProperty -Path $kbdPath -Name "KeyboardDelay" -Type String -Value "1" -ErrorAction SilentlyContinue
                Bg-Log "[복원] Windows Update 드라이버 자동 업데이트 및 키보드 기본값을 복원했습니다."
            }

            if ($Params.FastDns -and (-not $SyncHash.CancelRequested)) {
                $activeAdapters = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq "Up" }
                foreach ($nic in $activeAdapters) {
                    Set-DnsClientServerAddress -InterfaceIndex $nic.InterfaceIndex -ResetServerAddresses -ErrorAction SilentlyContinue
                    Enable-NetAdapterPowerManagement -Name $nic.Name -ErrorAction SilentlyContinue
                    Bg-Log "[복원] '$($nic.Name)' 어댑터 DNS(DHCP) 및 절전 관리 기본값을 복원했습니다."
                }
                ipconfig /flushdns | Out-Null
            }

            if ($Params.Scale -and (-not $SyncHash.CancelRequested)) {
                $desktopPath = "HKCU:\Control Panel\Desktop"
                if (-not (Test-Path $desktopPath)) { New-Item -Path $desktopPath -Force | Out-Null }
                Set-ItemProperty -Path $desktopPath -Name "LogPixels" -Type DWord -Value 96
                Set-ItemProperty -Path $desktopPath -Name "Win8DpiScaling" -Type DWord -Value 0
                Bg-Log "[복원] 디스플레이 배율을 100% 기본값으로 초기화했습니다. (로그아웃 후 반영)"
            }

            Bg-Progress 82 "유지보수 탭 고급 튜닝 항목 복원 중..."

            if ($Params.MouseNoAccel -and (-not $SyncHash.CancelRequested)) {
                $mousePath = "HKCU:\Control Panel\Mouse"
                if (Test-Path $mousePath) {
                    Set-ItemProperty -Path $mousePath -Name "MouseSpeed" -Type String -Value "1" -ErrorAction SilentlyContinue
                    Set-ItemProperty -Path $mousePath -Name "MouseThreshold1" -Type String -Value "6" -ErrorAction SilentlyContinue
                    Set-ItemProperty -Path $mousePath -Name "MouseThreshold2" -Type String -Value "10" -ErrorAction SilentlyContinue
                }
                Bg-Log "[복원] 마우스 포인터 정확도 향상(가속)을 Windows 기본값으로 복원했습니다. (로그아웃 후 반영)"
            }

            if ($Params.DisableMpo -and (-not $SyncHash.CancelRequested)) {
                $dwmPath = "HKLM:\SOFTWARE\Microsoft\Windows\Dwm"
                Remove-ItemProperty -Path $dwmPath -Name "OverlayTestMode" -ErrorAction SilentlyContinue
                Bg-Log "[복원] MPO 설정(OverlayTestMode)을 제거하여 Windows 기본값으로 복원했습니다. (재부팅 후 반영)"
            }

            if ($Params.EnableHags -and (-not $SyncHash.CancelRequested)) {
                $gfxPath = "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers"
                if (-not (Test-Path $gfxPath)) { New-Item -Path $gfxPath -Force | Out-Null }
                Set-ItemProperty -Path $gfxPath -Name "HwSchMode" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                Bg-Log "[복원] HAGS(하드웨어 가속 GPU 예약)를 기본값(비활성)으로 복원했습니다. (재부팅 후 반영)"
            }

            if ($Params.LimitBgApps -and (-not $SyncHash.CancelRequested)) {
                $bgPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications"
                if (-not (Test-Path $bgPath)) { New-Item -Path $bgPath -Force | Out-Null }
                Set-ItemProperty -Path $bgPath -Name "GlobalUserDisabled" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Name "LetAppsRunInBackground" -ErrorAction SilentlyContinue
                Bg-Log "[복원] 백그라운드 UWP 앱 실행 제한을 해제하고 기본 허용으로 복원했습니다."
            }

            if ($Params.BlockWuReboot -and (-not $SyncHash.CancelRequested)) {
                Remove-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" -Name "NoAutoRebootWithLoggedOnUsers" -ErrorAction SilentlyContinue
                Bg-Log "[복원] Windows Update 강제 재부팅 차단 정책을 제거해 기본값으로 복원했습니다."
            }

            if ($Params.UsbNoSuspend -and (-not $SyncHash.CancelRequested)) {
                powercfg /SETACVALUEINDEX SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 1 | Out-Null
                powercfg /SETDCVALUEINDEX SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 1 | Out-Null
                powercfg /SETACTIVE SCHEME_CURRENT | Out-Null
                Bg-Log "[복원] USB 선택적 절전 설정을 Windows 기본값(사용)으로 복원했습니다."
            }

            if ($Params.VisualPerf -and (-not $SyncHash.CancelRequested)) {
                $persPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
                if (-not (Test-Path $persPath)) { New-Item -Path $persPath -Force | Out-Null }
                Set-ItemProperty -Path $persPath -Name "EnableTransparency" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                $wmPath = "HKCU:\Control Panel\Desktop\WindowMetrics"
                if (-not (Test-Path $wmPath)) { New-Item -Path $wmPath -Force | Out-Null }
                Set-ItemProperty -Path $wmPath -Name "MinAnimate" -Type String -Value "1" -ErrorAction SilentlyContinue
                $vePath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects"
                if (-not (Test-Path $vePath)) { New-Item -Path $vePath -Force | Out-Null }
                Set-ItemProperty -Path $vePath -Name "VisualFXSetting" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                $restartExplorer = $true
                Bg-Log "[복원] 투명도 및 창 애니메이션 시각 효과를 Windows 기본값으로 복원했습니다."
            }

            if ($Params.ServiceOpt -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 88 "Windows 서비스 경량화 설정 복원 중..."
                if (-not (Get-Command "Invoke-ServiceRestore" -ErrorAction SilentlyContinue) -and (-not [string]::IsNullOrWhiteSpace($Params.FnServiceRestore))) {
                    Microsoft.PowerShell.Management\New-Item -Path Function:\Invoke-ServiceRestore -Value ([scriptblock]::Create($Params.FnServiceRestore)) -Force | Out-Null
                }
                Invoke-ServiceRestore -CuratedDefaults $Params.CuratedServices `
                    -CancelCheck { return [bool]$SyncHash.CancelRequested } `
                    -LogCallback { param($m) Bg-Log $m } | Out-Null
            }

            if ($Params.FirewallRules -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 92 "Win11_Optimizer_Pro 방화벽 규칙 제거 중..."
                if (-not (Get-Command "Invoke-FirewallRestore" -ErrorAction SilentlyContinue) -and (-not [string]::IsNullOrWhiteSpace($Params.FnFirewallRestore))) {
                    Microsoft.PowerShell.Management\New-Item -Path Function:\Invoke-FirewallRestore -Value ([scriptblock]::Create($Params.FnFirewallRestore)) -Force | Out-Null
                }
                Invoke-FirewallRestore `
                    -CancelCheck { return [bool]$SyncHash.CancelRequested } `
                    -LogCallback { param($m) Bg-Log $m } | Out-Null
            }

            if ($Params.ChromeMemTight -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 94 "Chrome 메모리 타이트 관리 정책 해제 중..."
                $chromePol = "HKLM:\SOFTWARE\Policies\Google\Chrome"
                if (Test-Path $chromePol) {
                    foreach ($prop in @(
                        "HighEfficiencyModeEnabled",
                        "HighEfficiencyModeTimeBeforeDiscardInMinutes",
                        "MemorySaverModeSavings",
                        "BackgroundModeEnabled",
                        "NetworkPredictionOptions",
                        "TabDiscardingEnabled"
                    )) {
                        Remove-ItemProperty -Path $chromePol -Name $prop -ErrorAction SilentlyContinue
                    }
                    Bg-Log "[복원] Chrome 메모리 타이트 관리 정책(6개 항목) 해제 완료 (Chrome 재시작 시 기본값 적용)."
                } else {
                    Bg-Log "[복원] Chrome 정책 키가 존재하지 않아 기본 상태입니다."
                }
            }

            if ($restartExplorer -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 95 "파일 탐색기 재시작 중..."
                Bg-Log "[시스템] 변경 사항 반영을 위해 파일 탐색기를 재시작합니다..."
                Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 1200
                if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
                    Start-Process "explorer.exe"
                    Start-Sleep -Milliseconds 800
                }
            }

            if ($SyncHash.CancelRequested) {
                Bg-Progress 0 "작업 중지됨"
                Bg-Log "=== 사용자 요청으로 순정 복원 작업이 중간에 중지되었습니다 ==="
            } else {
                Bg-Progress 100 "완료: 선택한 ${cnt}개 항목 순정 복원 종료"
                Bg-Log "=== 선택한 ${cnt}개 항목 순정 복원이 완료되었습니다! ==="
                $SyncHash.Window.Dispatcher.Invoke([Action]{
                    [System.Windows.MessageBox]::Show("선택한 ${cnt}개 항목이 Windows 11 기본값으로 복원되었습니다.", "복원 완료", "OK", "Information")
                })
            }
        } catch {
            Bg-Log "[오류] 순정 복원 중 예외 발생: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생: 로그를 확인하세요."
        }
    }
})
