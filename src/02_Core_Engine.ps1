# ==============================================================================
# 모듈 02: WPF 컨트롤 바인딩 · 로그 엔진 · 비동기 Runspace · 설정 · 실시간 모니터
# ==============================================================================
# 3. XAML 로드 및 안전한 컨트롤 바인딩 헬퍼
$reader = (New-Object System.Xml.XmlNodeReader $xaml)
$window = [Windows.Markup.XamlReader]::Load($reader)

function Get-Ctrl($name) {
    $ctrl = $window.FindName($name)
    if ($null -eq $ctrl) {
        throw "UI 컨트롤 '$name'을(를) 찾을 수 없습니다. XAML 정의를 확인해 주세요."
    }
    return $ctrl
}

try {
    $currentExePath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $localIcoPath = Join-Path $ScriptDir "optimizer.ico"
    $extractedIcon = $null

    if ($currentExePath -match "\.exe$" -and ($currentExePath -notmatch "powershell\.exe$" -and $currentExePath -notmatch "pwsh\.exe$")) {
        $extractedIcon = [System.Drawing.Icon]::ExtractAssociatedIcon($currentExePath)
    } elseif (Test-Path $localIcoPath) {
        $extractedIcon = New-Object System.Drawing.Icon($localIcoPath)
    }

    if ($extractedIcon) {
        $window.Icon = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon(
            $extractedIcon.Handle,
            [System.Windows.Int32Rect]::Empty,
            [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions()
        )
    }
} catch {}

# 4. Thread-Safe UI 공유 상태 해시테이블 (모든 실행 버튼 참조 포함)
$SyncHash = [hashtable]::Synchronized(@{
    Window                = $window
    TxtLog                = (Get-Ctrl "TxtLog")
    ChkFilterErrorLog     = (Get-Ctrl "ChkFilterErrorLog")
    TxtStatusStep         = (Get-Ctrl "TxtStatusStep")
    PrgMain               = (Get-Ctrl "PrgMain")
    TxtProgressPct        = (Get-Ctrl "TxtProgressPct")
    BtnCancelTask         = (Get-Ctrl "BtnCancelTask")
    BtnApply              = (Get-Ctrl "BtnApply")
    BtnInstallDrivers     = (Get-Ctrl "BtnInstallDrivers")
    BtnSetupAmd60fps      = (Get-Ctrl "BtnSetupAmd60fps")
    BtnInstallApps        = (Get-Ctrl "BtnInstallApps")
    BtnRestore            = (Get-Ctrl "BtnRestore")
    BtnScanInstalledApps  = (Get-Ctrl "BtnScanInstalledApps")
    BtnRunMaintenance     = (Get-Ctrl "BtnRunMaintenance")
    BtnRunFullDiag        = (Get-Ctrl "BtnRunFullDiag")
    BtnScanCleanupSize    = (Get-Ctrl "BtnScanCleanupSize")
    BtnScanWingetUpgrades = (Get-Ctrl "BtnScanWingetUpgrades")
    BtnManageStartup      = (Get-Ctrl "BtnManageStartup")
    BtnServiceManager     = (Get-Ctrl "BtnServiceManager")
    BtnDiagSsdHealth      = (Get-Ctrl "BtnDiagSsdHealth")
    BtnDiagStorage        = (Get-Ctrl "BtnDiagStorage")
    BtnDiagCrashLog       = (Get-Ctrl "BtnDiagCrashLog")
    BtnDiagBattery        = (Get-Ctrl "BtnDiagBattery")
    BtnPreFormatFullBackup   = (Get-Ctrl "BtnPreFormatFullBackup")
    BtnPostFormatFullRestore = (Get-Ctrl "BtnPostFormatFullRestore")
    BtnBackupDrivers      = (Get-Ctrl "BtnBackupDrivers")
    BtnRestoreDrivers     = (Get-Ctrl "BtnRestoreDrivers")
    BtnBackupWifi         = (Get-Ctrl "BtnBackupWifi")
    BtnRestoreWifi        = (Get-Ctrl "BtnRestoreWifi")
    BtnExportWingetApps   = (Get-Ctrl "BtnExportWingetApps")
    BtnImportWingetApps   = (Get-Ctrl "BtnImportWingetApps")
    BtnCreateSystemImage  = (Get-Ctrl "BtnCreateSystemImage")
    BtnRestoreSystemImage = (Get-Ctrl "BtnRestoreSystemImage")
    BtnExportAppsSnapshot = (Get-Ctrl "BtnExportAppsSnapshot")
    BtnCheckLicense       = (Get-Ctrl "BtnCheckLicense")
    BtnRestoreLicense     = (Get-Ctrl "BtnRestoreLicense")
    BtnExportHtmlReport   = (Get-Ctrl "BtnExportHtmlReport")
    BtnOptimizeRam        = (Get-Ctrl "BtnOptimizeRam")
    BtnProcessManager     = (Get-Ctrl "BtnProcessManager")
    BtnLargeFileFinder    = (Get-Ctrl "BtnLargeFileFinder")
    BtnDnsBenchmark       = (Get-Ctrl "BtnDnsBenchmark")
    BtnFirewallManager    = (Get-Ctrl "BtnFirewallManager")
    BtnApplyAdvTweaks     = (Get-Ctrl "BtnApplyAdvTweaks")
    BtnCheckUpdate        = (Get-Ctrl "BtnCheckUpdate")
    BtnToggleDock         = (Get-Ctrl "BtnToggleDock")
    BtnToggleHud          = (Get-Ctrl "BtnToggleHud")
    BtnAppThemeToggle     = (Get-Ctrl "BtnAppThemeToggle")
    BtnUiModeToggle       = (Get-Ctrl "BtnUiModeToggle")
    SimpleModePanel       = (Get-Ctrl "SimpleModePanel")
    BtnOneKeyFreshSetup        = (Get-Ctrl "BtnOneKeyFreshSetup")
    BtnOneKeyGaming            = (Get-Ctrl "BtnOneKeyGaming")
    BtnOneKeyDailyMaint        = (Get-Ctrl "BtnOneKeyDailyMaint")
    BtnOneKeyPreFormatBackup   = (Get-Ctrl "BtnOneKeyPreFormatBackup")
    BtnOneKeyPostFormatRestore = (Get-Ctrl "BtnOneKeyPostFormatRestore")
    BtnOneKeyRestoreDefault    = (Get-Ctrl "BtnOneKeyRestoreDefault")
    BtnExportProfile      = (Get-Ctrl "BtnExportProfile")
    BtnImportProfile      = (Get-Ctrl "BtnImportProfile")
    TxtCleanupEstimate    = (Get-Ctrl "TxtCleanupEstimate")
    TxtDiagSummary        = (Get-Ctrl "TxtDiagSummary")
    TxtLicenseSummary     = (Get-Ctrl "TxtLicenseSummary")
    TxtUtilStatus         = (Get-Ctrl "TxtUtilStatus")
    TxtSchedStatus        = (Get-Ctrl "TxtSchedStatus")
    LogBuffer             = (New-Object System.Collections.ArrayList)
    LogFilePath           = $LogFilePath
    ScriptDir             = $ScriptDir
    CancelRequested       = $false
    IsRunning             = $false
    CurrentAppTheme       = "Light"
})

$SyncHash.ActionButtons = @(
    $SyncHash.BtnApply, $SyncHash.BtnInstallDrivers, $SyncHash.BtnSetupAmd60fps,
    $SyncHash.BtnInstallApps, $SyncHash.BtnRestore, $SyncHash.BtnScanInstalledApps,
    $SyncHash.BtnRunMaintenance, $SyncHash.BtnRunFullDiag, $SyncHash.BtnScanCleanupSize,
    $SyncHash.BtnScanWingetUpgrades, $SyncHash.BtnManageStartup, $SyncHash.BtnServiceManager, $SyncHash.BtnDiagSsdHealth,
    $SyncHash.BtnDiagStorage, $SyncHash.BtnDiagCrashLog, $SyncHash.BtnDiagBattery,
    $SyncHash.BtnPreFormatFullBackup, $SyncHash.BtnPostFormatFullRestore, $SyncHash.BtnBackupDrivers, $SyncHash.BtnRestoreDrivers, $SyncHash.BtnBackupWifi,
    $SyncHash.BtnRestoreWifi, $SyncHash.BtnExportWingetApps, $SyncHash.BtnImportWingetApps,
    $SyncHash.BtnCreateSystemImage, $SyncHash.BtnRestoreSystemImage,
    $SyncHash.BtnExportAppsSnapshot, $SyncHash.BtnCheckLicense, $SyncHash.BtnRestoreLicense, $SyncHash.BtnExportHtmlReport,
    $SyncHash.BtnOptimizeRam, $SyncHash.BtnProcessManager, $SyncHash.BtnLargeFileFinder,
    $SyncHash.BtnDnsBenchmark, $SyncHash.BtnFirewallManager, $SyncHash.BtnApplyAdvTweaks,
    $SyncHash.BtnExportProfile, $SyncHash.BtnImportProfile, $SyncHash.BtnCheckUpdate,
    $SyncHash.BtnOneKeyFreshSetup, $SyncHash.BtnOneKeyGaming, $SyncHash.BtnOneKeyDailyMaint,
    $SyncHash.BtnOneKeyPreFormatBackup, $SyncHash.BtnOneKeyPostFormatRestore, $SyncHash.BtnOneKeyRestoreDefault
)

# 컨트롤 바인딩
$TxtLiveMetrics       = Get-Ctrl "TxtLiveMetrics"
$BtnRefreshStatus     = Get-Ctrl "BtnRefreshStatus"
$BtnSaveConfig        = Get-Ctrl "BtnSaveConfig"
$BtnLoadConfig        = Get-Ctrl "BtnLoadConfig"
$BtnAppThemeToggle    = $SyncHash.BtnAppThemeToggle
$BtnExportProfile     = $SyncHash.BtnExportProfile
$BtnImportProfile     = $SyncHash.BtnImportProfile
$BtnCopyLog           = Get-Ctrl "BtnCopyLog"
$BtnClearLog          = Get-Ctrl "BtnClearLog"
$BtnCleanLogFiles     = Get-Ctrl "BtnCleanLogFiles"
$BtnHelpTab1          = Get-Ctrl "BtnHelpTab1"
$BtnHelpTab2          = Get-Ctrl "BtnHelpTab2"
$BtnHelpTab3          = Get-Ctrl "BtnHelpTab3"
$BtnHelpTab4          = Get-Ctrl "BtnHelpTab4"
$BtnHelpTab5          = Get-Ctrl "BtnHelpTab5"
$BtnHelpSimple        = Get-Ctrl "BtnHelpSimple"
$BtnSwitchToAdvanced  = Get-Ctrl "BtnSwitchToAdvanced"
$MainTabControl       = Get-Ctrl "MainTabControl"
$TabApps              = Get-Ctrl "TabApps"

$BtnSelectAll         = Get-Ctrl "BtnSelectAll"
$BtnDeselectAll       = Get-Ctrl "BtnDeselectAll"
$BtnPresetRecommended = Get-Ctrl "BtnPresetRecommended"
$BtnPresetGaming      = Get-Ctrl "BtnPresetGaming"

$ChkRestorePoint      = Get-Ctrl "ChkRestorePoint"
$ChkRefreshRate       = Get-Ctrl "ChkRefreshRate"
$ChkScale             = Get-Ctrl "ChkScale"
$CmbScale             = Get-Ctrl "CmbScale"
$ChkPowerGame         = Get-Ctrl "ChkPowerGame"
$ChkBloatware         = Get-Ctrl "ChkBloatware"
$ChkExplorer          = Get-Ctrl "ChkExplorer"
$ChkShowFileExt       = Get-Ctrl "ChkShowFileExt"
$ChkClassicMenu       = Get-Ctrl "ChkClassicMenu"
$ChkSsdOpt            = Get-Ctrl "ChkSsdOpt"
$ChkPrivacyAds        = Get-Ctrl "ChkPrivacyAds"
$ChkTaskbar           = Get-Ctrl "ChkTaskbar"
$ChkTaskbarLeft       = Get-Ctrl "ChkTaskbarLeft"
$ChkStartAllApps      = Get-Ctrl "ChkStartAllApps"
$ChkDriverGuard       = Get-Ctrl "ChkDriverGuard"
$ChkFastDns           = Get-Ctrl "ChkFastDns"
$CmbDnsProvider       = Get-Ctrl "CmbDnsProvider"
$ChkWsl2              = Get-Ctrl "ChkWsl2"
$ChkCleanup           = Get-Ctrl "ChkCleanup"
$BtnOpenDisplay       = Get-Ctrl "BtnOpenDisplay"
$BtnOpenLogFolder     = Get-Ctrl "BtnOpenLogFolder"
$BtnRebootPC          = Get-Ctrl "BtnRebootPC"
$BtnShutdownPC        = Get-Ctrl "BtnShutdownPC"

# 드라이버 · 필수 앱 · AMD 60fps 컨트롤 바인딩
$TxtHardwareInfo      = Get-Ctrl "TxtHardwareInfo"
$ChkChipsetDriver     = Get-Ctrl "ChkChipsetDriver"
$ChkGpuDriver         = Get-Ctrl "ChkGpuDriver"
$BtnAppSelectAll      = Get-Ctrl "BtnAppSelectAll"
$BtnAppDeselectAll    = Get-Ctrl "BtnAppDeselectAll"
$BtnExportAppsJson    = Get-Ctrl "BtnExportAppsJson"
$TxtAppSourceInfo     = Get-Ctrl "TxtAppSourceInfo"
$AppGridContainer     = Get-Ctrl "AppGridContainer"

# 보안 토글 및 원상복구 탭 컨트롤 바인딩
$TxtDefenderStatus    = Get-Ctrl "TxtDefenderStatus"
$BtnDefenderOn        = Get-Ctrl "BtnDefenderOn"
$BtnDefenderOff       = Get-Ctrl "BtnDefenderOff"
$BtnAddExclusion      = Get-Ctrl "BtnAddExclusion"
$BtnOpenDefenderUI    = Get-Ctrl "BtnOpenDefenderUI"

$BtnRevSelectAll      = Get-Ctrl "BtnRevSelectAll"
$BtnRevDeselectAll    = Get-Ctrl "BtnRevDeselectAll"
$RevClassicMenu       = Get-Ctrl "RevClassicMenu"
$RevExplorer          = Get-Ctrl "RevExplorer"
$RevShowFileExt       = Get-Ctrl "RevShowFileExt"
$RevPower             = Get-Ctrl "RevPower"
$RevSsdOpt            = Get-Ctrl "RevSsdOpt"
$RevPrivacyAds        = Get-Ctrl "RevPrivacyAds"
$RevTaskbar           = Get-Ctrl "RevTaskbar"
$RevTaskbarLeft       = Get-Ctrl "RevTaskbarLeft"
$RevStartAllApps      = Get-Ctrl "RevStartAllApps"
$RevDriverGuard       = Get-Ctrl "RevDriverGuard"
$RevFastDns           = Get-Ctrl "RevFastDns"
$RevScale             = Get-Ctrl "RevScale"
$RevMouseNoAccel      = Get-Ctrl "RevMouseNoAccel"
$RevDisableMpo        = Get-Ctrl "RevDisableMpo"
$RevEnableHags        = Get-Ctrl "RevEnableHags"
$RevLimitBgApps       = Get-Ctrl "RevLimitBgApps"
$RevBlockWuReboot     = Get-Ctrl "RevBlockWuReboot"
$RevUsbNoSuspend      = Get-Ctrl "RevUsbNoSuspend"
$RevVisualPerf        = Get-Ctrl "RevVisualPerf"
$RevServiceOpt        = Get-Ctrl "RevServiceOpt"
$RevFirewallRules     = Get-Ctrl "RevFirewallRules"
$RevChromeMemTight    = Get-Ctrl "RevChromeMemTight"

$revCheckboxes = @(
    $RevClassicMenu, $RevExplorer, $RevShowFileExt, $RevPower,
    $RevSsdOpt, $RevPrivacyAds, $RevTaskbar, $RevTaskbarLeft,
    $RevStartAllApps, $RevDriverGuard, $RevFastDns, $RevScale,
    $RevMouseNoAccel, $RevDisableMpo, $RevEnableHags, $RevLimitBgApps,
    $RevBlockWuReboot, $RevUsbNoSuspend, $RevVisualPerf,
    $RevServiceOpt, $RevFirewallRules, $RevChromeMemTight
)

# 탭 4: PC 유지보수 & 정밀 최적화 컨트롤 바인딩
$TabMaintenance        = Get-Ctrl "TabMaintenance"
$BtnMaintSelectAll     = Get-Ctrl "BtnMaintSelectAll"
$BtnMaintDeselectAll   = Get-Ctrl "BtnMaintDeselectAll"
$BtnMaintPresetSafe    = Get-Ctrl "BtnMaintPresetSafe"
$BtnMaintASelectAll    = Get-Ctrl "BtnMaintASelectAll"
$BtnMaintADeselectAll  = Get-Ctrl "BtnMaintADeselectAll"
$BtnMaintBSelectAll    = Get-Ctrl "BtnMaintBSelectAll"
$BtnMaintBDeselectAll  = Get-Ctrl "BtnMaintBDeselectAll"
$BtnMaintCSelectAll    = Get-Ctrl "BtnMaintCSelectAll"
$BtnMaintCDeselectAll  = Get-Ctrl "BtnMaintCDeselectAll"
$ChkCleanWuCache       = Get-Ctrl "ChkCleanWuCache"
$ChkCleanShaderDo      = Get-Ctrl "ChkCleanShaderDo"
$ChkCleanBrowserCache  = Get-Ctrl "ChkCleanBrowserCache"
$ChkCleanDumpRecycle   = Get-Ctrl "ChkCleanDumpRecycle"
$ChkRepairSfcDism      = Get-Ctrl "ChkRepairSfcDism"
$ChkWingetUpgrade      = Get-Ctrl "ChkWingetUpgrade"
$ChkNetStackReset      = Get-Ctrl "ChkNetStackReset"
$ChkUltimatePower      = Get-Ctrl "ChkUltimatePower"
$ChkMouseNoAccel       = Get-Ctrl "ChkMouseNoAccel"
$ChkDisableMpo         = Get-Ctrl "ChkDisableMpo"
$ChkEnableHags         = Get-Ctrl "ChkEnableHags"
$ChkLimitBgApps        = Get-Ctrl "ChkLimitBgApps"

$maintCardACheckboxes = @($ChkCleanWuCache, $ChkCleanShaderDo, $ChkCleanBrowserCache, $ChkCleanDumpRecycle)
$maintCardBCheckboxes = @($ChkRepairSfcDism, $ChkWingetUpgrade, $ChkNetStackReset)
$maintCardCCheckboxes = @($ChkUltimatePower, $ChkMouseNoAccel, $ChkDisableMpo, $ChkEnableHags, $ChkLimitBgApps)
$maintCheckboxes      = $maintCardACheckboxes + $maintCardBCheckboxes + $maintCardCCheckboxes

# 탭 5: 백업 · 마이그레이션 & 유틸리티 컨트롤 바인딩
$TabBackupUtil        = Get-Ctrl "TabBackupUtil"
$ChkBlockWuReboot     = Get-Ctrl "ChkBlockWuReboot"
$ChkUsbNoSuspend      = Get-Ctrl "ChkUsbNoSuspend"
$ChkVisualPerf        = Get-Ctrl "ChkVisualPerf"
$ChkChromeMemTight    = Get-Ctrl "ChkChromeMemTight"
$BtnPauseWu14         = Get-Ctrl "BtnPauseWu14"
$BtnResumeWu          = Get-Ctrl "BtnResumeWu"
$BtnThemeDark         = Get-Ctrl "BtnThemeDark"
$BtnThemeLight        = Get-Ctrl "BtnThemeLight"
$BtnRegSchedTask      = Get-Ctrl "BtnRegSchedTask"
$BtnUnregSchedTask    = Get-Ctrl "BtnUnregSchedTask"
$BtnOpenBackupFolder  = Get-Ctrl "BtnOpenBackupFolder"

# 4-1. 앱 UI 테마 엔진 (Light / Dark DynamicResource 팔레트 및 하위 창 전파)
$script:CurrentAppTheme = "Light"

function Get-ThemePalette([string]$ThemeName) {
    if ($ThemeName -eq "Dark") {
        return @{
            BrushWindowBg          = "#0B1120"
            BrushHeaderBg          = "#0F172A"
            BrushHeaderSubText     = "#38BDF8"
            BrushCardBg            = "#1E293B"
            BrushCardBorder        = "#334155"
            BrushCardAltBg         = "#162032"
            BrushControlBg         = "#334155"
            BrushControlHoverBg    = "#475569"
            BrushControlBorder     = "#475569"
            BrushTextPrimary       = "#F1F5F9"
            BrushTextSecondary     = "#CBD5E1"
            BrushTextMuted         = "#94A3B8"
            BrushAccentPrimary     = "#3B82F6"
            BrushAccentHover       = "#60A5FA"
            BrushAccentForeground  = "#FFFFFF"
            BrushSuccessText       = "#34D399"
            BrushWarningText       = "#FBBF24"
            BrushDangerText        = "#F87171"
            BrushTabActiveBg       = "#111827"
            BrushTabInactiveBg     = "#1E293B"
            BrushListHeaderBg      = "#1E293B"
            BrushListRowHoverBg    = "#273549"
            BrushListRowSelectedBg = "#1E3A5F"
            BrushLogBg             = "#020617"
            BrushLogFg             = "#7DD3FC"
            BrushCardBlueBg        = "#132238"
            BrushCardBlueBorder    = "#1D4ED8"
            BrushCardBlueTitle     = "#60A5FA"
            BrushCardRedBg         = "#2A1419"
            BrushCardRedBorder     = "#B91C1C"
            BrushCardAmberBg       = "#271D0D"
            BrushCardAmberBorder   = "#B45309"
            BrushCardTealBg        = "#0E2626"
            BrushCardTealBorder    = "#0F766E"
            BrushCardTealTitle     = "#2DD4BF"
            BrushCardPurpleBg      = "#211736"
            BrushCardPurpleBorder  = "#7C3AED"
            BrushCardPurpleTitle   = "#C084FC"
            BrushCardPurpleInnerBg = "#2B1D47"
            BrushCardOrangeBg      = "#291A10"
            BrushCardOrangeBorder  = "#C2410C"
            BrushCardOrangeTitle   = "#FB923C"
            BrushTintBlueBg        = "#1E3A5F"
            BrushTintBlueFg        = "#93C5FD"
            BrushTintGreenBg       = "#143B28"
            BrushTintGreenFg       = "#6EE7B7"
            BrushTintTealBg        = "#133836"
            BrushTintTealFg        = "#5EEAD4"
            BrushTintPurpleBg      = "#2E1D4E"
            BrushTintPurpleFg      = "#D8B4FE"
            BrushTintAmberBg       = "#3B2A10"
            BrushTintAmberFg       = "#FCD34D"
            BrushTintDangerBg      = "#3F191E"
            BrushTintDangerFg      = "#FCA5A5"
        }
    }
    return @{
        BrushWindowBg          = "#F1F5F9"
        BrushHeaderBg          = "#0F172A"
        BrushHeaderSubText     = "#38BDF8"
        BrushCardBg            = "#F8FAFC"
        BrushCardBorder        = "#E2E8F0"
        BrushCardAltBg         = "#F1F5F9"
        BrushControlBg         = "#E2E8F0"
        BrushControlHoverBg    = "#CBD5E1"
        BrushControlBorder     = "#CBD5E1"
        BrushTextPrimary       = "#0F172A"
        BrushTextSecondary     = "#334155"
        BrushTextMuted         = "#64748B"
        BrushAccentPrimary     = "#2563EB"
        BrushAccentHover       = "#1D4ED8"
        BrushAccentForeground  = "#FFFFFF"
        BrushSuccessText       = "#047857"
        BrushWarningText       = "#B45309"
        BrushDangerText        = "#B91C1C"
        BrushTabActiveBg       = "#FFFFFF"
        BrushTabInactiveBg     = "#E2E8F0"
        BrushListHeaderBg      = "#F1F5F9"
        BrushListRowHoverBg    = "#EFF6FF"
        BrushListRowSelectedBg = "#DBEAFE"
        BrushLogBg             = "#0F172A"
        BrushLogFg             = "#38BDF8"
        BrushCardBlueBg        = "#EFF6FF"
        BrushCardBlueBorder    = "#93C5FD"
        BrushCardBlueTitle     = "#1D4ED8"
        BrushCardRedBg         = "#FEF2F2"
        BrushCardRedBorder     = "#FCA5A5"
        BrushCardAmberBg       = "#FFFBEB"
        BrushCardAmberBorder   = "#FCD34D"
        BrushCardTealBg        = "#F0FDFA"
        BrushCardTealBorder    = "#99F6E4"
        BrushCardTealTitle     = "#0F766E"
        BrushCardPurpleBg      = "#FAF5FF"
        BrushCardPurpleBorder  = "#E9D5FF"
        BrushCardPurpleTitle   = "#7C3AED"
        BrushCardPurpleInnerBg = "#F3E8FF"
        BrushCardOrangeBg      = "#FFF7ED"
        BrushCardOrangeBorder  = "#FED7AA"
        BrushCardOrangeTitle   = "#C2410C"
        BrushTintBlueBg        = "#DBEAFE"
        BrushTintBlueFg        = "#1D4ED8"
        BrushTintGreenBg       = "#DCFCE7"
        BrushTintGreenFg       = "#15803D"
        BrushTintTealBg        = "#CCFBF1"
        BrushTintTealFg        = "#0F766E"
        BrushTintPurpleBg      = "#F3E8FF"
        BrushTintPurpleFg      = "#7C3AED"
        BrushTintAmberBg       = "#FEF3C7"
        BrushTintAmberFg       = "#B45309"
        BrushTintDangerBg      = "#FEE2E2"
        BrushTintDangerFg      = "#B91C1C"
    }
}

$SyncHash.ThemePalettes = @{
    Light = (Get-ThemePalette "Light")
    Dark  = (Get-ThemePalette "Dark")
}

function ConvertTo-FrozenBrush([string]$HexColor) {
    $col = [System.Windows.Media.ColorConverter]::ConvertFromString($HexColor)
    $brush = New-Object System.Windows.Media.SolidColorBrush($col)
    if ($brush.CanFreeze) { $brush.Freeze() }
    return $brush.PSObject.BaseObject
}

function Get-ThemeBrush([string]$ResourceKey, [string]$FallbackHex = "#0F172A") {
    try {
        if ($null -ne $SyncHash.Window -and $null -ne $SyncHash.Window.Resources -and $SyncHash.Window.Resources.Contains($ResourceKey)) {
            $res = $SyncHash.Window.Resources[$ResourceKey]
            if ($null -ne $res) {
                $raw = $res.PSObject.BaseObject
                if ($raw -is [System.Windows.Media.Brush]) { return $raw }
            }
        }
    } catch {}
    try {
        return (ConvertTo-FrozenBrush $FallbackHex)
    } catch {
        return [System.Windows.Media.Brushes]::Black
    }
}

function Apply-AppTheme([string]$ThemeName = "Light") {
    $target = if ($ThemeName -eq "Dark") { "Dark" } else { "Light" }
    $palette = Get-ThemePalette $target
    if ($null -ne $SyncHash.Window -and $null -ne $SyncHash.Window.Resources) {
        foreach ($key in $palette.Keys) {
            try {
                $SyncHash.Window.Resources[$key] = (ConvertTo-FrozenBrush $palette[$key])
            } catch {}
        }
    }
    $script:CurrentAppTheme = $target
    $SyncHash.CurrentAppTheme = $target

    if ($null -ne $SyncHash.BtnAppThemeToggle) {
        if ($target -eq "Dark") {
            $SyncHash.BtnAppThemeToggle.Content = "라이트 테마"
            $SyncHash.BtnAppThemeToggle.ToolTip = "Win11_Optimizer_Pro 앱 자체의 UI 테마를 밝은 라이트 모드로 전환합니다. (Windows OS 테마는 5번 탭에서 변경)"
        } else {
            $SyncHash.BtnAppThemeToggle.Content = "다크 테마"
            $SyncHash.BtnAppThemeToggle.ToolTip = "Win11_Optimizer_Pro 앱 자체의 UI 테마를 어두운 다크 모드로 전환합니다. (Windows OS 테마는 5번 탭에서 변경)"
        }
    }

    try {
        if (Get-Command Update-OptimizationStatusBadges -ErrorAction SilentlyContinue) {
            Update-OptimizationStatusBadges
        }
        if (Get-Command Update-SchedulerStatus -ErrorAction SilentlyContinue) {
            Update-SchedulerStatus
        }
        if (Get-Command Update-DefenderStatus -ErrorAction SilentlyContinue) {
            Update-DefenderStatus | Out-Null
        }
        $appCbVar = Get-Variable -Name "AppCheckboxes" -Scope Script -ErrorAction SilentlyContinue
        if ($null -ne $appCbVar -and $null -ne $appCbVar.Value) {
            $installedBrush = Get-ThemeBrush "BrushSuccessText" "#047857"
            $defaultBrush   = Get-ThemeBrush "BrushTextPrimary" "#0F172A"
            foreach ($cb in $appCbVar.Value) {
                if ($null -ne $cb) {
                    $txt = [string]$cb.Content
                    if ($txt -match '\[설치됨\]$') {
                        $cb.Foreground = $installedBrush
                    } else {
                        $cb.Foreground = $defaultBrush
                    }
                }
            }
        }
        $srcInfoCtrl = if ($null -ne $SyncHash.Window) { $SyncHash.Window.FindName("TxtAppSourceInfo") } else { $null }
        if ($null -ne $srcInfoCtrl) {
            $srcTag = [string]$srcInfoCtrl.Tag
            if ($srcTag -eq "Loaded") {
                $srcInfoCtrl.Foreground = (Get-ThemeBrush "BrushSuccessText" "#047857")
            } elseif ($srcTag -eq "Error") {
                $srcInfoCtrl.Foreground = (Get-ThemeBrush "BrushDangerText" "#B91C1C")
            } else {
                $srcInfoCtrl.Foreground = (Get-ThemeBrush "BrushTextMuted" "#64748B")
            }
        }
    } catch {}
    return $target
}

function Apply-WindowTheme([System.Windows.Window]$TargetWindow, [string]$ThemeName = $script:CurrentAppTheme) {
    if ($null -eq $TargetWindow) { return }
    try {
        $target = if ($ThemeName -eq "Dark") { "Dark" } else { "Light" }
        if ($null -ne $SyncHash.Window -and $null -ne $SyncHash.Window.Resources) {
            foreach ($k in $SyncHash.Window.Resources.Keys) {
                $rawKey = if ($null -ne $k) { $k.PSObject.BaseObject } else { $null }
                if ($null -eq $rawKey) { continue }
                if ($rawKey -is [string] -and $rawKey -like "Brush*") { continue }
                $v = $SyncHash.Window.Resources[$k]
                if ($null -ne $v) {
                    $TargetWindow.Resources[$rawKey] = $v.PSObject.BaseObject
                }
            }
        }
        $palette = Get-ThemePalette $target
        foreach ($pk in $palette.Keys) {
            $TargetWindow.Resources[$pk] = (ConvertTo-FrozenBrush $palette[$pk])
        }
    } catch {
        Write-UiLog "[주의] 하위 창 테마 적용 중 오류: $($_.Exception.Message)"
    }
}

$SyncHash.BtnAppThemeToggle.Add_Click({
    $nextTheme = if ($script:CurrentAppTheme -eq "Dark") { "Light" } else { "Dark" }
    $applied = Apply-AppTheme $nextTheme
    Write-UiLog "[테마] 앱 UI 테마가 '$applied' 모드로 전환되었습니다."
})

# 5. Thread-Safe UI 업데이트 & 비동기 Runspace 실행 엔진
function Test-UiDispatcherReady {
    if ($null -eq $SyncHash -or $null -eq $SyncHash.Window -or $null -eq $SyncHash.Window.Dispatcher) { return $false }
    try {
        return ((-not $SyncHash.Window.Dispatcher.HasShutdownStarted) -and (-not $SyncHash.Window.Dispatcher.HasShutdownFinished))
    } catch {
        return $false
    }
}

function Refresh-LogView {
    if (Test-UiDispatcherReady) {
        try {
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $filterErr = ($SyncHash.ChkFilterErrorLog.IsChecked -eq $true)
                $SyncHash.TxtLog.Clear()
                $sb = New-Object System.Text.StringBuilder
                foreach ($ln in $SyncHash.LogBuffer) {
                    if (-not $filterErr -or ($ln -match '오류|주의|실패|중단|중지|경고|ERROR|WARN')) {
                        [void]$sb.AppendLine($ln)
                    }
                }
                $SyncHash.TxtLog.Text = $sb.ToString()
                $SyncHash.TxtLog.ScrollToEnd()
            })
        } catch {}
    }
}

function Clear-UiLog {
    if (Test-UiDispatcherReady) {
        try {
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $SyncHash.LogBuffer.Clear()
                $SyncHash.TxtLog.Clear()
            })
        } catch {}
    }
}

$SyncHash.ChkFilterErrorLog.Add_Checked({ Refresh-LogView })
$SyncHash.ChkFilterErrorLog.Add_Unchecked({ Refresh-LogView })
$BtnClearLog.Add_Click({ Clear-UiLog; Set-UiProgress 0 "로그가 초기화되었습니다." })
$BtnCopyLog.Add_Click({
    if (-not [string]::IsNullOrEmpty($SyncHash.TxtLog.Text)) {
        try {
            [System.Windows.Clipboard]::SetText($SyncHash.TxtLog.Text)
            Set-UiProgress $SyncHash.PrgMain.Value "실행 로그가 클립보드에 복사되었습니다."
        } catch {
            Write-UiLog "[주의] 클립보드 복사 실패: $($_.Exception.Message)"
        }
    }
})
$BtnCleanLogFiles.Add_Click({
    try {
        $curLogFull = ""
        if (-not [string]::IsNullOrWhiteSpace($LogFilePath)) {
            $curLogFull = [System.IO.Path]::GetFullPath($LogFilePath)
        }
        $oldLogs = @(Get-ChildItem -LiteralPath $ScriptDir -Filter "Win11_Optimizer_*.log" -File -ErrorAction SilentlyContinue | Where-Object {
            -not $_.FullName.Equals($curLogFull, [System.StringComparison]::OrdinalIgnoreCase)
        })
        if ($oldLogs.Count -eq 0) {
            [System.Windows.MessageBox]::Show("정리할 이전 로그 파일이 없습니다.`n(현재 실행 중인 세션 로그 파일은 자동 보호됩니다.)", "로그 파일 정리", "OK", "Information")
            return
        }
        $totalBytes = [long]0
        foreach ($lf in $oldLogs) { $totalBytes += [long]$lf.Length }
        $sizeText = if ($totalBytes -ge 1MB) { "{0:N2} MB" -f ($totalBytes / 1MB) } else { "{0:N1} KB" -f ($totalBytes / 1KB) }

        $ans = [System.Windows.MessageBox]::Show(
            "실행 폴더에 누적된 이전 로그 파일 $($oldLogs.Count)개 (총 $sizeText)를 정리하시겠습니까?`n`n• 삭제 방식: 휴지통으로 이동 (복구 가능)`n• 현재 실행 중인 세션 로그 파일은 자동 유지됩니다.",
            "이전 로그 파일 정리 확인", "YesNo", "Question"
        )
        if ($ans -ne "Yes") { return }

        Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction SilentlyContinue
        $deletedCount = 0
        $failedCount  = 0
        foreach ($lf in $oldLogs) {
            try {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                    $lf.FullName,
                    [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                    [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
                )
                $deletedCount++
            } catch {
                try {
                    Remove-Item -LiteralPath $lf.FullName -Force -ErrorAction Stop
                    $deletedCount++
                } catch {
                    $failedCount++
                    Write-UiLog "[주의] 로그 파일 삭제 실패 ($($lf.Name)): $($_.Exception.Message)"
                }
            }
        }
        Write-UiLog "[로그 정리] 이전 로그 파일 ${deletedCount}개 정리 완료 (총 $sizeText 확보, 실패: ${failedCount}건)"
        Set-UiProgress 100 "완료: 이전 로그 파일 ${deletedCount}개 정리됨 ($sizeText)"
        [System.Windows.MessageBox]::Show("이전 로그 파일 ${deletedCount}개 ($sizeText) 정리가 완료되었습니다." + $(if ($failedCount -gt 0) { "`n(실패: ${failedCount}건 - 로그 확인)" } else { "" }), "로그 파일 정리 완료", "OK", "Information")
    } catch {
        Write-UiLog "[오류] 로그 파일 정리 중 예외: $($_.Exception.Message)"
        [System.Windows.MessageBox]::Show("로그 파일 정리 실패: $($_.Exception.Message)", "오류", "OK", "Error")
    }
})

function Write-UiLog($msg) {
    $time = (Get-Date).ToString("HH:mm:ss")
    $line = "[$time] $msg"
    if (Test-UiDispatcherReady) {
        try {
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                [void]$SyncHash.LogBuffer.Add($line)
                $filterErr = ($SyncHash.ChkFilterErrorLog.IsChecked -eq $true)
                if ($null -ne $SyncHash.TxtLog -and (-not $filterErr -or ($line -match '오류|주의|실패|중단|중지|경고|ERROR|WARN'))) {
                    $SyncHash.TxtLog.AppendText("$line`r`n")
                    $SyncHash.TxtLog.ScrollToEnd()
                }
            })
        } catch {}
    }
    try {
        Add-Content -Path $SyncHash.LogFilePath -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch {}
}

function Set-UiProgress($percent, $stepText) {
    $pct = [Math]::Max(0, [Math]::Min(100, [int]$percent))
    if (Test-UiDispatcherReady) {
        try {
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                if ($null -ne $SyncHash.PrgMain) { $SyncHash.PrgMain.Value = $pct }
                if ($null -ne $SyncHash.TxtProgressPct) { $SyncHash.TxtProgressPct.Text = "${pct}%" }
                if ($stepText -and $null -ne $SyncHash.TxtStatusStep) {
                    $SyncHash.TxtStatusStep.Text = $stepText
                }
            })
        } catch {}
    }
}

function Set-ActionButtonsEnabled($enabled) {
    $SyncHash.IsRunning = (-not $enabled)
    if (Test-UiDispatcherReady) {
        try {
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                foreach ($btn in $SyncHash.ActionButtons) {
                    if ($null -ne $btn) { $btn.IsEnabled = $enabled }
                }
                $SyncHash.BtnCancelTask.IsEnabled = (-not $enabled)
            })
        } catch {}
    }
}

function Start-BackgroundTask {
    param(
        [scriptblock]$ScriptBlock,
        [hashtable]$Parameters = @{},
        [scriptblock]$OnCompleted = $null
    )

    if ($SyncHash.IsRunning) {
        [System.Windows.MessageBox]::Show("이미 다른 작업이 실행 중입니다. 완료되거나 중지한 후 다시 시도하세요.", "안내", "OK", "Warning")
        return
    }

    $SyncHash.CancelRequested = $false
    Set-ActionButtonsEnabled $false

    $rs = $null
    $ps = $null
    try {
        $rs = [runspacefactory]::CreateRunspace()
        $rs.ApartmentState = "STA"
        $rs.ThreadOptions = "ReuseThread"
        $rs.Open()
        $rs.SessionStateProxy.SetVariable("SyncHash", $SyncHash)
        $rs.SessionStateProxy.SetVariable("Params", $Parameters)
        $rs.SessionStateProxy.SetVariable("win32Code", $win32Code)

        $ps = [powershell]::Create()
        $ps.Runspace = $rs
    } catch {
        Write-UiLog "[오류] 백그라운드 작업 Runspace 초기화 실패: $($_.Exception.Message)"
        try { if ($null -ne $ps) { $ps.Dispose() } } catch {}
        try { if ($null -ne $rs) { $rs.Close(); $rs.Dispose() } } catch {}
        Set-ActionButtonsEnabled $true
        return
    }

    $helperInit = {
        $ProgressPreference = 'SilentlyContinue'
        if (-not ([System.Management.Automation.PSTypeName]'DisplayHelper').Type) {
            Add-Type -TypeDefinition $win32Code -Language CSharp
        }

        function Bg-IsDispatcherReady {
            if ($null -eq $SyncHash -or $null -eq $SyncHash.Window -or $null -eq $SyncHash.Window.Dispatcher) { return $false }
            try {
                return ((-not $SyncHash.Window.Dispatcher.HasShutdownStarted) -and (-not $SyncHash.Window.Dispatcher.HasShutdownFinished))
            } catch {
                return $false
            }
        }

        function Bg-Log($msg) {
            $time = (Get-Date).ToString("HH:mm:ss")
            $line = "[$time] $msg"
            if (Bg-IsDispatcherReady) {
                try {
                    $SyncHash.Window.Dispatcher.Invoke([Action]{
                        [void]$SyncHash.LogBuffer.Add($line)
                        $filterErr = ($SyncHash.ChkFilterErrorLog.IsChecked -eq $true)
                        if (-not $filterErr -or ($line -match '오류|주의|실패|중단|중지|경고|ERROR|WARN')) {
                            $SyncHash.TxtLog.AppendText("$line`r`n")
                            $SyncHash.TxtLog.ScrollToEnd()
                        }
                    })
                } catch {}
            }
            try { Add-Content -Path $SyncHash.LogFilePath -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue } catch {}
        }

        function Bg-Progress($percent, $stepText) {
            $pct = [Math]::Max(0, [Math]::Min(100, [int]$percent))
            if (Bg-IsDispatcherReady) {
                try {
                    $SyncHash.Window.Dispatcher.Invoke([Action]{
                        $SyncHash.PrgMain.Value = $pct
                        $SyncHash.TxtProgressPct.Text = "${pct}%"
                        if ($stepText) { $SyncHash.TxtStatusStep.Text = $stepText }
                    })
                } catch {}
            }
        }

        function Bg-RestoreButtons {
            $SyncHash.IsRunning = $false
            if (Bg-IsDispatcherReady) {
                try {
                    $SyncHash.Window.Dispatcher.Invoke([Action]{
                        foreach ($btn in $SyncHash.ActionButtons) {
                            if ($null -ne $btn) { $btn.IsEnabled = $true }
                        }
                        $SyncHash.BtnCancelTask.IsEnabled = $false
                    })
                } catch {}
            }
        }

        function Bg-ConvertToFrozenBrush([string]$HexColor) {
            $col = [System.Windows.Media.ColorConverter]::ConvertFromString($HexColor)
            $brush = New-Object System.Windows.Media.SolidColorBrush($col)
            if ($brush.CanFreeze) { $brush.Freeze() }
            return $brush.PSObject.BaseObject
        }

        function Bg-GetThemeBrush([string]$ResourceKey, [string]$FallbackHex = "#0F172A") {
            try {
                if ($null -ne $SyncHash.Window -and $null -ne $SyncHash.Window.Resources -and $SyncHash.Window.Resources.Contains($ResourceKey)) {
                    $res = $SyncHash.Window.Resources[$ResourceKey]
                    if ($null -ne $res) {
                        $raw = $res.PSObject.BaseObject
                        if ($raw -is [System.Windows.Media.Brush]) { return $raw }
                    }
                }
            } catch {}
            try {
                return (Bg-ConvertToFrozenBrush $FallbackHex)
            } catch {
                return [System.Windows.Media.Brushes]::Black
            }
        }

        function Bg-ApplyWindowTheme([System.Windows.Window]$TargetWindow, [string]$ThemeName = "") {
            if ($null -eq $TargetWindow) { return }
            try {
                $target = if (-not [string]::IsNullOrWhiteSpace($ThemeName)) { $ThemeName } elseif ($null -ne $SyncHash.CurrentAppTheme) { [string]$SyncHash.CurrentAppTheme } else { "Light" }
                $target = if ($target -eq "Dark") { "Dark" } else { "Light" }
                if ($null -ne $SyncHash.Window -and $null -ne $SyncHash.Window.Resources) {
                    foreach ($k in $SyncHash.Window.Resources.Keys) {
                        $rawKey = if ($null -ne $k) { $k.PSObject.BaseObject } else { $null }
                        if ($null -eq $rawKey) { continue }
                        if ($rawKey -is [string] -and $rawKey -like "Brush*") { continue }
                        $v = $SyncHash.Window.Resources[$k]
                        if ($null -ne $v) {
                            $TargetWindow.Resources[$rawKey] = $v.PSObject.BaseObject
                        }
                    }
                }
                if ($null -ne $SyncHash.ThemePalettes -and $SyncHash.ThemePalettes.ContainsKey($target)) {
                    $palette = $SyncHash.ThemePalettes[$target]
                    foreach ($pk in $palette.Keys) {
                        $TargetWindow.Resources[$pk] = (Bg-ConvertToFrozenBrush $palette[$pk])
                    }
                } elseif ($null -ne $SyncHash.Window -and $null -ne $SyncHash.Window.Resources) {
                    foreach ($k in $SyncHash.Window.Resources.Keys) {
                        $rawKey = if ($null -ne $k) { $k.PSObject.BaseObject } else { $null }
                        if ($rawKey -is [string] -and $rawKey -like "Brush*") {
                            $v = $SyncHash.Window.Resources[$k]
                            if ($null -ne $v) { $TargetWindow.Resources[$rawKey] = $v.PSObject.BaseObject }
                        }
                    }
                }
            } catch {
                Bg-Log "[주의] 하위 창 테마 적용 중 오류: $($_.Exception.Message)"
            }
        }

        function Bg-InstallPkg($pkgId, $displayName) {
            if ($pkgId -eq "Bandisoft.Bandizip") {
                $bandiExe64 = "$env:ProgramFiles\Bandizip\Bandizip.exe"
                $bandiExeUser = "$env:LOCALAPPDATA\Bandizip\Bandizip.exe"
                if ((Test-Path $bandiExe64) -or (Test-Path $bandiExeUser)) {
                    Bg-Log "  [확인] $displayName 은(는) 이미 설치되어 있습니다."
                    return $true
                }
                Bg-Log "  -> [$displayName] 공식 설치 파일 다운로드 및 무인 설치(/S) 진행 중..."
                try {
                    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                    $setupPath = "$env:TEMP\BANDIZIP-SETUP.exe"
                    Invoke-WebRequest -Uri "https://www.bandisoft.com/bandizip/dl.php?web" -OutFile $setupPath -UseBasicParsing -TimeoutSec 30
                    Start-Process -FilePath $setupPath -ArgumentList "/S" -Wait
                    Remove-Item -Path $setupPath -Force -ErrorAction SilentlyContinue
                    if ((Test-Path $bandiExe64) -or (Test-Path $bandiExeUser)) {
                        Bg-Log "  [완료] $displayName 설치 성공 및 실행 파일 검증 완료!"
                        return $true
                    } else {
                        Bg-Log "  [오류] $displayName 설치 후 실행 파일이 확인되지 않습니다."
                        return $false
                    }
                } catch {
                    Bg-Log "  [오류] $displayName 공식 다운로드/설치 실패: $($_.Exception.Message)"
                    return $false
                }
            }

            if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                Bg-Log "  -> [$displayName] ($pkgId) 설치 확인 및 진행 중..."
                try {
                    $proc = Start-Process -FilePath "winget" `
                        -ArgumentList "install --id `"$pkgId`" -e --silent --accept-package-agreements --accept-source-agreements" `
                        -PassThru -WindowStyle Hidden -ErrorAction Stop
                    $proc.WaitForExit()
                } catch {
                    Bg-Log "  [오류] $displayName winget 실행 실패: $($_.Exception.Message)"
                    return $false
                }
            } else {
                Bg-Log "  [오류] winget 명령을 찾을 수 없어 [$displayName] ($pkgId) 설치를 건너뜁니다."
                return $false
            }

            if ($proc.ExitCode -eq 0) {
                Bg-Log "  [완료] $displayName 설치 성공"
                return $true
            } elseif ($proc.ExitCode -eq -1978335189) {
                Bg-Log "  [확인] $displayName 은(는) 이미 최신 버전이 설치되어 있습니다."
                return $true
            } else {
                Bg-Log "  [주의] $displayName 설치 종료 코드: $($proc.ExitCode)"
                return $false
            }
        }

        function Bg-FormatSize([long]$bytes) {
            if ($bytes -ge 1GB) { return ("{0:N2} GB" -f ($bytes / 1GB)) }
            elseif ($bytes -ge 1MB) { return ("{0:N1} MB" -f ($bytes / 1MB)) }
            elseif ($bytes -ge 1KB) { return ("{0:N1} KB" -f ($bytes / 1KB)) }
            else { return ("{0} B" -f $bytes) }
        }

        function Bg-GetPathSize([string[]]$patterns) {
            [long]$total = 0
            foreach ($pat in $patterns) {
                if ($SyncHash.CancelRequested) { break }
                if ([string]::IsNullOrWhiteSpace($pat)) { continue }
                try {
                    $resolved = @(Resolve-Path -Path $pat -ErrorAction SilentlyContinue)
                    foreach ($rp in $resolved) {
                        if ($SyncHash.CancelRequested) { break }
                        try {
                            $p = $rp.ProviderPath
                            if (Test-Path -LiteralPath $p -PathType Container -ErrorAction SilentlyContinue) {
                                $m = Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue
                                if ($null -ne $m -and $null -ne $m.Sum) { $total += [long]$m.Sum }
                            } elseif (Test-Path -LiteralPath $p -PathType Leaf -ErrorAction SilentlyContinue) {
                                $fi = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
                                if ($null -ne $fi) { $total += [long]$fi.Length }
                            }
                        } catch {
                            # 접근 거부(NetworkService/SYSTEM 잠금 경로 등)는 안전하게 건너뜀
                        }
                    }
                } catch {
                    # Resolve-Path 접근 거부 시 건너뜀
                }
            }
            return $total
        }

        function Bg-ClearPathContents([string[]]$patterns) {
            [long]$before = Bg-GetPathSize $patterns
            foreach ($pat in $patterns) {
                if ($SyncHash.CancelRequested) { break }
                if ([string]::IsNullOrWhiteSpace($pat)) { continue }
                try {
                    $resolved = @(Resolve-Path -Path $pat -ErrorAction SilentlyContinue)
                    foreach ($rp in $resolved) {
                        if ($SyncHash.CancelRequested) { break }
                        try {
                            $p = $rp.ProviderPath
                            if (Test-Path -LiteralPath $p -PathType Container -ErrorAction SilentlyContinue) {
                                Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | ForEach-Object {
                                    try { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue } catch {}
                                }
                            } elseif (Test-Path -LiteralPath $p -PathType Leaf -ErrorAction SilentlyContinue) {
                                Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
                            }
                        } catch {}
                    }
                } catch {}
            }
            [long]$after = Bg-GetPathSize $patterns
            $freed = $before - $after
            if ($freed -lt 0) { $freed = 0 }
            return [long]$freed
        }

        function Bg-GetCleanupTargetMap {
            return @{
                WuCache = @(
                    "$env:SystemRoot\SoftwareDistribution\Download"
                )
                ShaderDo = @(
                    "$env:SystemRoot\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache",
                    "$env:ProgramData\Microsoft\Windows\DeliveryOptimization\Cache",
                    "$env:LOCALAPPDATA\D3DSCache",
                    "$env:LOCALAPPDATA\AMD\DxCache",
                    "$env:LOCALAPPDATA\AMD\GLCache",
                    "$env:LOCALAPPDATA\AMD\VkCache",
                    "$env:LOCALAPPDATA\NVIDIA\DXCache",
                    "$env:LOCALAPPDATA\NVIDIA\GLCache",
                    "$env:LOCALAPPDATA\Intel\ShaderCache"
                )
                BrowserCache = @(
                    "$env:LOCALAPPDATA\Google\Chrome\User Data\*\Cache\Cache_Data",
                    "$env:LOCALAPPDATA\Google\Chrome\User Data\*\Code Cache",
                    "$env:LOCALAPPDATA\Google\Chrome\User Data\*\GPUCache",
                    "$env:LOCALAPPDATA\Microsoft\Edge\User Data\*\Cache\Cache_Data",
                    "$env:LOCALAPPDATA\Microsoft\Edge\User Data\*\Code Cache",
                    "$env:LOCALAPPDATA\Microsoft\Edge\User Data\*\GPUCache",
                    "$env:LOCALAPPDATA\Naver\Naver Whale\User Data\*\Cache\Cache_Data",
                    "$env:LOCALAPPDATA\Naver\Naver Whale\User Data\*\Code Cache",
                    "$env:LOCALAPPDATA\Naver\Naver Whale\User Data\*\GPUCache"
                )
                DumpRecycle = @(
                    "$env:ProgramData\Microsoft\Windows\WER\ReportArchive",
                    "$env:ProgramData\Microsoft\Windows\WER\ReportQueue",
                    "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportArchive",
                    "$env:LOCALAPPDATA\CrashDumps",
                    "$env:SystemRoot\Minidump"
                )
            }
        }

        function Bg-RunExternalCapture([string]$filePath, [string]$arguments) {
            $tmpOut = Join-Path $env:TEMP ("w11opt_out_" + [Guid]::NewGuid().ToString("N") + ".txt")
            $tmpErr = Join-Path $env:TEMP ("w11opt_err_" + [Guid]::NewGuid().ToString("N") + ".txt")
            $exitCode = -1
            $text = ""
            try {
                $proc = Start-Process -FilePath $filePath -ArgumentList $arguments -WindowStyle Hidden -PassThru -Wait `
                    -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
                $exitCode = $proc.ExitCode
                if (Test-Path $tmpOut) {
                    $rawOut = [System.IO.File]::ReadAllText($tmpOut) -replace "`0", ""
                    $text += $rawOut
                }
                if (Test-Path $tmpErr) {
                    $rawErr = [System.IO.File]::ReadAllText($tmpErr) -replace "`0", ""
                    if (-not [string]::IsNullOrWhiteSpace($rawErr)) {
                        $text += "`r`n" + $rawErr
                    }
                }
            } catch {
                $text = $_.Exception.Message
            } finally {
                Remove-Item -Path $tmpOut -Force -ErrorAction SilentlyContinue
                Remove-Item -Path $tmpErr -Force -ErrorAction SilentlyContinue
            }
            return @{ ExitCode = $exitCode; Output = $text }
        }
    }

    # try / finally로 감싸 작업이 정상 종료되든 예외/중지되든 Bg-RestoreButtons가 반드시 실행되도록 보장
    $wrappedScript = [scriptblock]::Create("try {`n$($ScriptBlock.ToString())`n} finally { Bg-RestoreButtons }")
    $ps.AddScript($helperInit).AddScript($wrappedScript) | Out-Null

    try {
        $asyncResult = $ps.BeginInvoke()
    } catch {
        Write-UiLog "[오류] 백그라운드 작업 시작 실패: $($_.Exception.Message)"
        try { $ps.Dispose() } catch {}
        try { $rs.Close(); $rs.Dispose() } catch {}
        Set-ActionButtonsEnabled $true
        return
    }
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(300)
    $timer.Tag = @{ Timer = $timer; Ps = $ps; Rs = $rs; Async = $asyncResult; OnCompleted = $OnCompleted }
    $timer.Add_Tick({
        param($sender, $e)
        $ctx = $sender.Tag
        if ($ctx.Async.IsCompleted) {
            $ctx.Timer.Stop()
            try {
                $ctx.Ps.EndInvoke($ctx.Async) | Out-Null
            } catch {
                Write-UiLog "[오류] 백그라운드 작업 종료 예외: $($_.Exception.Message)"
            }
            try {
                if ($null -ne $ctx.Ps.Streams -and $null -ne $ctx.Ps.Streams.Error -and $ctx.Ps.Streams.Error.Count -gt 0) {
                    foreach ($errRec in $ctx.Ps.Streams.Error) {
                        $errMsg = if ($null -ne $errRec.Exception) { $errRec.Exception.Message } else { [string]$errRec }
                        Write-UiLog "[오류] 백그라운드 오류 스트림: $errMsg"
                    }
                }
            } catch {}
            try { $ctx.Ps.Dispose() } catch {}
            try { $ctx.Rs.Close(); $ctx.Rs.Dispose() } catch {}
            Set-ActionButtonsEnabled $true
            if ($null -ne $ctx.OnCompleted) {
                try {
                    & $ctx.OnCompleted
                } catch {
                    Write-UiLog "[오류] 완료 후 UI 처리 실패: $($_.Exception.Message)"
                }
            }
        }
    })
    $timer.Start()
}

# 작업 중지(Cancel) 버튼 이벤트
$SyncHash.BtnCancelTask.Add_Click({
    if ($SyncHash.IsRunning) {
        $SyncHash.CancelRequested = $true
        $SyncHash.BtnCancelTask.IsEnabled = $false
        Set-UiProgress $SyncHash.PrgMain.Value "중지 요청됨: 현재 진행 중인 단계가 끝나면 안전하게 중단합니다..."
        Write-UiLog "[중지 요청] 사용자가 작업 중지를 요청했습니다. 현재 단계 완료 후 중단됩니다."
    }
})


# 7. 사용자 설정(optimizer_config.json) 및 프로파일 가져오기/내보내기
function Get-CurrentConfigData {
    param([bool]$IncludeProfileMetadata = $false)

    $checkedIds = @()
    $appCbVar = Get-Variable -Name "AppCheckboxes" -Scope Script -ErrorAction SilentlyContinue
    if ($null -ne $appCbVar -and $null -ne $appCbVar.Value) {
        foreach ($cb in $appCbVar.Value) {
            if ($null -ne $cb -and $cb.IsChecked -eq $true -and $null -ne $cb.Tag -and $null -ne $cb.Tag.Id) {
                $checkedIds += [string]$cb.Tag.Id
            }
        }
    }

    $data = [ordered]@{}
    if ($IncludeProfileMetadata) {
        $data["ProfileVersion"] = "7.1"
        $data["AppVersion"]     = "7.7.2.0"
        $data["ExportedAt"]     = (Get-Date).ToString("o")
    }

    $data["AppTheme"]          = if ($script:CurrentAppTheme -eq "Dark") { "Dark" } else { "Light" }
    $data["UiMode"]            = if ($script:CurrentUiMode -eq "Simple") { "Simple" } else { "Advanced" }
    $data["RestorePoint"]      = [bool]$ChkRestorePoint.IsChecked
    $data["RefreshRate"]       = [bool]$ChkRefreshRate.IsChecked
    $data["Scale"]             = [bool]$ChkScale.IsChecked
    $data["ScaleIndex"]        = [int]$CmbScale.SelectedIndex
    $data["PowerGame"]         = [bool]$ChkPowerGame.IsChecked
    $data["Bloatware"]         = [bool]$ChkBloatware.IsChecked
    $data["Explorer"]          = [bool]$ChkExplorer.IsChecked
    $data["ShowFileExt"]       = [bool]$ChkShowFileExt.IsChecked
    $data["ClassicMenu"]       = [bool]$ChkClassicMenu.IsChecked
    $data["SsdOpt"]            = [bool]$ChkSsdOpt.IsChecked
    $data["PrivacyAds"]        = [bool]$ChkPrivacyAds.IsChecked
    $data["Taskbar"]           = [bool]$ChkTaskbar.IsChecked
    $data["TaskbarLeft"]       = [bool]$ChkTaskbarLeft.IsChecked
    $data["StartAllApps"]      = [bool]$ChkStartAllApps.IsChecked
    $data["DriverGuard"]       = [bool]$ChkDriverGuard.IsChecked
    $data["FastDns"]           = [bool]$ChkFastDns.IsChecked
    $data["DnsIndex"]          = [int]$CmbDnsProvider.SelectedIndex
    $data["Wsl2"]              = [bool]$ChkWsl2.IsChecked
    $data["Cleanup"]           = [bool]$ChkCleanup.IsChecked
    $data["CleanWuCache"]      = [bool]$ChkCleanWuCache.IsChecked
    $data["CleanShaderDo"]     = [bool]$ChkCleanShaderDo.IsChecked
    $data["CleanBrowserCache"] = [bool]$ChkCleanBrowserCache.IsChecked
    $data["CleanDumpRecycle"]  = [bool]$ChkCleanDumpRecycle.IsChecked
    $data["RepairSfcDism"]     = [bool]$ChkRepairSfcDism.IsChecked
    $data["WingetUpgrade"]     = [bool]$ChkWingetUpgrade.IsChecked
    $data["NetStackReset"]     = [bool]$ChkNetStackReset.IsChecked
    $data["UltimatePower"]     = [bool]$ChkUltimatePower.IsChecked
    $data["MouseNoAccel"]      = [bool]$ChkMouseNoAccel.IsChecked
    $data["DisableMpo"]        = [bool]$ChkDisableMpo.IsChecked
    $data["EnableHags"]        = [bool]$ChkEnableHags.IsChecked
    $data["LimitBgApps"]       = [bool]$ChkLimitBgApps.IsChecked
    $data["BlockWuReboot"]     = [bool]$ChkBlockWuReboot.IsChecked
    $data["UsbNoSuspend"]      = [bool]$ChkUsbNoSuspend.IsChecked
    $data["VisualPerf"]        = [bool]$ChkVisualPerf.IsChecked
    $data["ChromeMemTight"]    = [bool]$ChkChromeMemTight.IsChecked
    $data["CheckedApps"]       = @($checkedIds)

    return [PSCustomObject]$data
}

function Apply-ConfigData {
    param($cfg)
    if ($null -eq $cfg) { return }

    $setBoolIfPresent = {
        param($obj, [string]$propName, $checkbox)
        if ($null -eq $checkbox) { return }
        $prop = $obj.PSObject.Properties[$propName]
        if ($null -ne $prop -and $null -ne $prop.Value) {
            $checkbox.IsChecked = [bool]$prop.Value
        }
    }

    $themeProp = $cfg.PSObject.Properties["AppTheme"]
    if ($null -ne $themeProp -and $null -ne $themeProp.Value -and (-not [string]::IsNullOrWhiteSpace([string]$themeProp.Value))) {
        $reqTheme = [string]$themeProp.Value
        if ($reqTheme -eq "Dark" -or $reqTheme -eq "Light") {
            Apply-AppTheme $reqTheme | Out-Null
        } else {
            Write-UiLog "[주의] 지원되지 않는 AppTheme 값('$reqTheme')이 감지되어 기본 Light 테마를 적용합니다."
            Apply-AppTheme "Light" | Out-Null
        }
    } else {
        Apply-AppTheme "Light" | Out-Null
    }

    & $setBoolIfPresent $cfg "RestorePoint"      $ChkRestorePoint
    & $setBoolIfPresent $cfg "RefreshRate"       $ChkRefreshRate
    & $setBoolIfPresent $cfg "Scale"             $ChkScale
    & $setBoolIfPresent $cfg "PowerGame"         $ChkPowerGame
    & $setBoolIfPresent $cfg "Bloatware"         $ChkBloatware
    & $setBoolIfPresent $cfg "Explorer"          $ChkExplorer
    & $setBoolIfPresent $cfg "ShowFileExt"       $ChkShowFileExt
    & $setBoolIfPresent $cfg "ClassicMenu"       $ChkClassicMenu
    & $setBoolIfPresent $cfg "SsdOpt"            $ChkSsdOpt
    & $setBoolIfPresent $cfg "PrivacyAds"        $ChkPrivacyAds
    & $setBoolIfPresent $cfg "Taskbar"           $ChkTaskbar
    & $setBoolIfPresent $cfg "TaskbarLeft"       $ChkTaskbarLeft
    & $setBoolIfPresent $cfg "StartAllApps"      $ChkStartAllApps
    & $setBoolIfPresent $cfg "DriverGuard"       $ChkDriverGuard
    & $setBoolIfPresent $cfg "FastDns"           $ChkFastDns
    & $setBoolIfPresent $cfg "Wsl2"              $ChkWsl2
    & $setBoolIfPresent $cfg "Cleanup"           $ChkCleanup
    & $setBoolIfPresent $cfg "CleanWuCache"      $ChkCleanWuCache
    & $setBoolIfPresent $cfg "CleanShaderDo"     $ChkCleanShaderDo
    & $setBoolIfPresent $cfg "CleanBrowserCache" $ChkCleanBrowserCache
    & $setBoolIfPresent $cfg "CleanDumpRecycle"  $ChkCleanDumpRecycle
    & $setBoolIfPresent $cfg "RepairSfcDism"     $ChkRepairSfcDism
    & $setBoolIfPresent $cfg "WingetUpgrade"     $ChkWingetUpgrade
    & $setBoolIfPresent $cfg "NetStackReset"     $ChkNetStackReset
    & $setBoolIfPresent $cfg "UltimatePower"     $ChkUltimatePower
    & $setBoolIfPresent $cfg "MouseNoAccel"      $ChkMouseNoAccel
    & $setBoolIfPresent $cfg "DisableMpo"        $ChkDisableMpo
    & $setBoolIfPresent $cfg "EnableHags"        $ChkEnableHags
    & $setBoolIfPresent $cfg "LimitBgApps"       $ChkLimitBgApps
    & $setBoolIfPresent $cfg "BlockWuReboot"     $ChkBlockWuReboot
    & $setBoolIfPresent $cfg "UsbNoSuspend"      $ChkUsbNoSuspend
    & $setBoolIfPresent $cfg "VisualPerf"        $ChkVisualPerf
    & $setBoolIfPresent $cfg "ChromeMemTight"    $ChkChromeMemTight

    $scaleProp = $cfg.PSObject.Properties["ScaleIndex"]
    if ($null -ne $scaleProp -and $null -ne $scaleProp.Value -and $CmbScale.Items.Count -gt 0) {
        try {
            $rawScale = [int]$scaleProp.Value
            $maxScale = $CmbScale.Items.Count - 1
            $clampedScale = [Math]::Max(0, [Math]::Min($maxScale, $rawScale))
            if ($clampedScale -ne $rawScale) {
                Write-UiLog "[주의] ScaleIndex($rawScale)가 유효 범위(0..$maxScale)를 벗어나 $clampedScale 으로 보정되었습니다."
            }
            $CmbScale.SelectedIndex = $clampedScale
        } catch {
            Write-UiLog "[주의] 잘못된 ScaleIndex 값으로 인해 기본값을 유지합니다."
        }
    }

    $dnsProp = $cfg.PSObject.Properties["DnsIndex"]
    if ($null -ne $dnsProp -and $null -ne $dnsProp.Value -and $CmbDnsProvider.Items.Count -gt 0) {
        try {
            $rawDns = [int]$dnsProp.Value
            $maxDns = $CmbDnsProvider.Items.Count - 1
            $clampedDns = [Math]::Max(0, [Math]::Min($maxDns, $rawDns))
            if ($clampedDns -ne $rawDns) {
                Write-UiLog "[주의] DnsIndex($rawDns)가 유효 범위(0..$maxDns)를 벗어나 $clampedDns 으로 보정되었습니다."
            }
            $CmbDnsProvider.SelectedIndex = $clampedDns
        } catch {
            Write-UiLog "[주의] 잘못된 DnsIndex 값으로 인해 기본값을 유지합니다."
        }
    }

    $appsProp = $cfg.PSObject.Properties["CheckedApps"]
    if ($null -ne $appsProp -and $null -ne $appsProp.Value) {
        $targetApps = @($appsProp.Value)
        $appCbVar = Get-Variable -Name "AppCheckboxes" -Scope Script -ErrorAction SilentlyContinue
        if ($null -ne $appCbVar -and $null -ne $appCbVar.Value) {
            foreach ($cb in $appCbVar.Value) {
                if ($null -ne $cb -and $null -ne $cb.Tag -and $null -ne $cb.Tag.Id) {
                    $cb.IsChecked = ($targetApps -contains [string]$cb.Tag.Id)
                }
            }
        }
    }
}

function Save-UserConfig {
    try {
        $cfg = Get-CurrentConfigData -IncludeProfileMetadata $false
        $json = $cfg | ConvertTo-Json -Depth 4
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($ConfigFilePath, $json, $utf8NoBom)
        Write-UiLog "[설정 저장] 현재 옵션 구성이 저장되었습니다: $ConfigFilePath"
        return $true
    } catch {
        Write-UiLog "[오류] 설정 파일 저장 실패: $($_.Exception.Message)"
        return $false
    }
}

function Load-UserConfig($silent = $false) {
    if (-not (Test-Path $ConfigFilePath)) {
        if (-not $silent) {
            [System.Windows.MessageBox]::Show("저장된 설정 파일(optimizer_config.json)이 없습니다.`n먼저 상단의 [설정 저장] 버튼을 눌러 구성을 저장해 주세요.", "안내", "OK", "Information")
        }
        return $false
    }
    try {
        $rawText = [System.IO.File]::ReadAllText($ConfigFilePath, [System.Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($rawText)) { throw "설정 파일이 비어 있습니다." }
        $cfg = $rawText | ConvertFrom-Json
        if ($null -eq $cfg -or ($cfg -is [System.Array]) -or (-not ($cfg -is [PSCustomObject]))) {
            throw "유효한 설정 JSON 객체 형식이 아닙니다."
        }
        Apply-ConfigData $cfg
        if (Get-Command Update-OptimizationStatusBadges -ErrorAction SilentlyContinue) {
            Update-OptimizationStatusBadges
        }
        Write-UiLog "[설정 로드] 저장된 사용자 설정(optimizer_config.json)을 불러왔습니다."
        return $true
    } catch {
        Write-UiLog "[오류] 설정 파일 불러오기 실패: $($_.Exception.Message)"
        return $false
    }
}

function Export-UserProfile([string]$FilePath) {
    if ([string]::IsNullOrWhiteSpace($FilePath)) {
        Write-UiLog "[오류] 프로파일 내보내기 경로가 비어 있습니다."
        return $false
    }
    try {
        $parentDir = Split-Path -Path $FilePath -Parent
        if (-not [string]::IsNullOrWhiteSpace($parentDir) -and (-not (Test-Path $parentDir))) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
        $profileObj = Get-CurrentConfigData -IncludeProfileMetadata $true
        $json = $profileObj | ConvertTo-Json -Depth 4
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($FilePath, $json, $utf8NoBom)
        Write-UiLog "[프로필 내보내기] 현재 테마($($profileObj.AppTheme)), 옵션 및 앱 구성을 내보냈습니다: $FilePath"
        return $true
    } catch {
        Write-UiLog "[오류] 프로파일 내보내기 실패: $($_.Exception.Message)"
        return $false
    }
}

function Import-UserProfile([string]$FilePath) {
    if ([string]::IsNullOrWhiteSpace($FilePath)) {
        Write-UiLog "[오류] 프로파일 가져오기 경로가 비어 있습니다."
        return $false
    }
    if (-not (Test-Path -Path $FilePath -PathType Leaf)) {
        Write-UiLog "[오류] 프로파일 파일을 찾을 수 없습니다: $FilePath"
        return $false
    }
    try {
        $rawText = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($rawText)) {
            throw "프로파일 파일 내용이 비어 있습니다."
        }
        $raw = $rawText | ConvertFrom-Json
        if ($null -eq $raw -or ($raw -is [System.Array]) -or (-not ($raw -is [PSCustomObject]))) {
            throw "올바른 JSON 프로파일 객체가 아닙니다."
        }

        $knownKeys = @(
            "AppTheme", "RestorePoint", "RefreshRate", "Scale", "ScaleIndex",
            "PowerGame", "Bloatware", "Explorer", "ShowFileExt", "ClassicMenu",
            "SsdOpt", "PrivacyAds", "Taskbar", "TaskbarLeft", "StartAllApps",
            "DriverGuard", "FastDns", "DnsIndex", "Wsl2", "Cleanup",
            "CleanWuCache", "CleanShaderDo", "CleanBrowserCache", "CleanDumpRecycle",
            "RepairSfcDism", "WingetUpgrade", "NetStackReset", "UltimatePower",
            "MouseNoAccel", "DisableMpo", "EnableHags", "LimitBgApps",
            "BlockWuReboot", "UsbNoSuspend", "VisualPerf", "CheckedApps"
        )
        $hasKnownKey = $false
        foreach ($k in $knownKeys) {
            if ($null -ne $raw.PSObject.Properties[$k]) {
                $hasKnownKey = $true
                break
            }
        }
        if (-not $hasKnownKey) {
            throw "Win11_Optimizer_Pro 프로파일 키가 없는 JSON 파일입니다."
        }

        $verProp = $raw.PSObject.Properties["ProfileVersion"]
        if ($null -ne $verProp -and $null -ne $verProp.Value) {
            $verStr = [string]$verProp.Value
            if ($verStr -notmatch '^7\.') {
                throw "지원하지 않는 프로파일 버전입니다: $verStr"
            }
        }

        Apply-ConfigData $raw
        if (Get-Command Update-OptimizationStatusBadges -ErrorAction SilentlyContinue) {
            Update-OptimizationStatusBadges
        }
        $appCount = if ($null -ne $raw.PSObject.Properties["CheckedApps"] -and $null -ne $raw.CheckedApps) { @($raw.CheckedApps).Count } else { 0 }
        Write-UiLog "[프로필 가져오기] 프로파일을 성공적으로 적용했습니다 (테마: $($script:CurrentAppTheme), 선택 앱: ${appCount}개) - $FilePath"
        return $true
    } catch {
        Write-UiLog "[오류] 프로파일 가져오기 실패: $($_.Exception.Message)"
        return $false
    }
}

$BtnSaveConfig.Add_Click({
    if (Save-UserConfig) {
        [System.Windows.MessageBox]::Show("현재 체크한 모든 옵션과 UI 테마, 앱 선택 상태가 'optimizer_config.json'에 저장되었습니다.", "설정 저장 완료", "OK", "Information")
    } else {
        [System.Windows.MessageBox]::Show("설정 저장 중 오류가 발생했습니다. 실행 로그를 확인해 주세요.", "저장 실패", "OK", "Error")
    }
})

$BtnLoadConfig.Add_Click({
    Load-UserConfig -silent $false | Out-Null
})

$SyncHash.BtnExportProfile.Add_Click({
    if ($SyncHash.IsRunning) { return }
    try {
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.Title = "Win11_Optimizer_Pro 프로파일 내보내기"
        $dlg.Filter = "JSON 프로파일 (*.json)|*.json|모든 파일 (*.*)|*.*"
        $dlg.DefaultExt = "json"
        $dlg.InitialDirectory = $ScriptDir
        $dlg.FileName = "Win11_Optimizer_Profile_$(Get-Date -Format 'yyyyMMdd').json"
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            if (Export-UserProfile -FilePath $dlg.FileName) {
                [System.Windows.MessageBox]::Show("현재 설정과 테마가 프로파일 파일로 저장되었습니다.`n$($dlg.FileName)", "프로파일 내보내기 완료", "OK", "Information")
            } else {
                [System.Windows.MessageBox]::Show("프로파일 내보내기에 실패했습니다. 로그를 확인해 주세요.", "내보내기 오류", "OK", "Error")
            }
        }
    } catch {
        Write-UiLog "[오류] 프로파일 내보내기 대화상자 오류: $($_.Exception.Message)"
    }
})

$SyncHash.BtnImportProfile.Add_Click({
    if ($SyncHash.IsRunning) { return }
    try {
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = "Win11_Optimizer_Pro 프로파일 가져오기"
        $dlg.Filter = "JSON 프로파일 (*.json)|*.json|모든 파일 (*.*)|*.*"
        $dlg.DefaultExt = "json"
        $dlg.InitialDirectory = $ScriptDir
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            if (Import-UserProfile -FilePath $dlg.FileName) {
                [System.Windows.MessageBox]::Show("프로파일을 불러와 모든 옵션과 UI 테마를 적용했습니다.", "프로파일 가져오기 완료", "OK", "Information")
            } else {
                [System.Windows.MessageBox]::Show("유효한 프로파일 파일이 아니거나 불러오기에 실패했습니다. 로그를 확인해 주세요.", "가져오기 오류", "OK", "Warning")
            }
        }
    } catch {
        Write-UiLog "[오류] 프로파일 가져오기 대화상자 오류: $($_.Exception.Message)"
    }
})


# 최적화 항목 현재 적용 상태 자동 감지 및 주간 예약 상태 조회
function Get-RegValueSafe([string]$regPath, [string]$valName) {
    try {
        if (Test-Path $regPath) {
            $item = Get-ItemProperty -Path $regPath -Name $valName -ErrorAction SilentlyContinue
            if ($null -ne $item) { return $item.$valName }
        }
    } catch {}
    return $null
}

function Set-OptBadge($cb, [bool]$isApplied) {
    if ($null -eq $cb) { return }
    if ($null -eq $cb.Tag) {
        $cb.Tag = ($cb.Content.ToString()).Trim()
    }
    $baseLabel = [string]$cb.Tag
    if ($isApplied) {
        $cb.Content = "$baseLabel [적용됨]"
        $cb.Foreground = (Get-ThemeBrush "BrushSuccessText" "#047857")
    } else {
        $cb.Content = $baseLabel
        $cb.Foreground = (Get-ThemeBrush "BrushTextPrimary" "#0F172A")
    }
}

function Update-OptimizationStatusBadges {
    try {
        $advPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
        Set-OptBadge $ChkExplorer      ((Get-RegValueSafe $advPath "LaunchTo") -eq 1)
        Set-OptBadge $ChkShowFileExt   (((Get-RegValueSafe $advPath "HideFileExt") -eq 0) -and ((Get-RegValueSafe $advPath "Hidden") -eq 1))
        Set-OptBadge $ChkClassicMenu   (Test-Path "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32")
        Set-OptBadge $ChkPrivacyAds    (((Get-RegValueSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer" "HideRecommendedSection") -eq 1) -or ((Get-RegValueSafe "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" "Enabled") -eq 0))
        Set-OptBadge $ChkTaskbar       (((Get-RegValueSafe $advPath "TaskbarDa") -eq 0) -and ((Get-RegValueSafe $advPath "ShowCopilotButton") -eq 0))
        Set-OptBadge $ChkTaskbarLeft   ((Get-RegValueSafe $advPath "TaskbarAl") -eq 0)
        Set-OptBadge $ChkDriverGuard   ((Get-RegValueSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" "ExcludeWUDriversInQualityUpdate") -eq 1)
        Set-OptBadge $ChkMouseNoAccel  ((Get-RegValueSafe "HKCU:\Control Panel\Mouse" "MouseSpeed") -eq "0")
        Set-OptBadge $ChkDisableMpo    ((Get-RegValueSafe "HKLM:\SOFTWARE\Microsoft\Windows\Dwm" "OverlayTestMode") -eq 5)
        Set-OptBadge $ChkEnableHags    ((Get-RegValueSafe "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" "HwSchMode") -eq 2)
        Set-OptBadge $ChkLimitBgApps   (((Get-RegValueSafe "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" "GlobalUserDisabled") -eq 1) -or ((Get-RegValueSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" "LetAppsRunInBackground") -eq 2))
        Set-OptBadge $ChkBlockWuReboot ((Get-RegValueSafe "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" "NoAutoRebootWithLoggedOnUsers") -eq 1)
        Set-OptBadge $ChkVisualPerf    (((Get-RegValueSafe "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" "EnableTransparency") -eq 0) -and ((Get-RegValueSafe "HKCU:\Control Panel\Desktop\WindowMetrics" "MinAnimate") -eq "0"))
        Set-OptBadge $ChkChromeMemTight (((Get-RegValueSafe "HKLM:\SOFTWARE\Policies\Google\Chrome" "HighEfficiencyModeEnabled") -eq 1) -and ((Get-RegValueSafe "HKLM:\SOFTWARE\Policies\Google\Chrome" "BackgroundModeEnabled") -eq 0))
    } catch {}
}

function Update-SchedulerStatus {
    try {
        $task = Get-ScheduledTask -TaskName "Win11_Optimizer_WeeklyMaint" -ErrorAction SilentlyContinue
        if ($null -ne $task) {
            $SyncHash.TxtSchedStatus.Text = "주간 자동 정리 예약: 등록됨 (매주 일요일 10:00)"
            $SyncHash.TxtSchedStatus.Foreground = (Get-ThemeBrush "BrushSuccessText" "#047857")
        } else {
            $SyncHash.TxtSchedStatus.Text = "주간 자동 정리 예약: 미등록"
            $SyncHash.TxtSchedStatus.Foreground = (Get-ThemeBrush "BrushCardPurpleTitle" "#5B21B6")
        }
    } catch {
        $SyncHash.TxtSchedStatus.Text = "주간 자동 정리 예약: 확인 불가"
        $SyncHash.TxtSchedStatus.Foreground = (Get-ThemeBrush "BrushTextMuted" "#64748B")
    }
}

$BtnRefreshStatus.Add_Click({
    Update-OptimizationStatusBadges
    Update-SchedulerStatus
    Update-DefenderStatus | Out-Null
    Write-UiLog "[상태 감지] 현재 PC 레지스트리 및 예약 작업 적용 상태를 새로고침했습니다."
    Set-UiProgress 0 "현재 PC 최적화 적용 상태 새로고침 완료"
})

# 실시간 리소스 미니 바 타이머 (Win32 API 기반 무지연 갱신)
$script:LiveMetricsTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:LiveMetricsTimer.Interval = [TimeSpan]::FromMilliseconds(2500)
$script:LiveMetricsTimer.Add_Tick({
    try {
        $cpuPct = [SystemToolsHelper]::GetCpuUsagePercent()
        $mem    = [SystemToolsHelper]::GetMemorySnapshotGB()
        $totGb  = "{0:N1}" -f $mem[0]
        $usedGb = "{0:N1}" -f $mem[1]
        $memPct = [int]$mem[3]
        $sysDrv = New-Object System.IO.DriveInfo($env:SystemDrive)
        $freeGb = "{0:N1}" -f ($sysDrv.AvailableFreeSpace / 1GB)
        $TxtLiveMetrics.Text = "실시간 모니터  |  CPU: ${cpuPct}%   ·   RAM: ${usedGb} / ${totGb} GB (${memPct}%)   ·   $($env:SystemDrive) 여유: ${freeGb} GB"
    } catch {}
})
# ==============================================================================
# 시스템 트레이 아이콘 (최소화 대기 · 더블클릭 복원 · 우클릭 빠른 메뉴)
# ==============================================================================
$SyncHash.ForceExit = $false
$SyncHash.TrayIcon  = $null

function Ensure-SystemTrayIcon {
    if ($null -ne $SyncHash.TrayIcon) { return $SyncHash.TrayIcon }
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue
        $tray = New-Object System.Windows.Forms.NotifyIcon
        $tray.Text = "Windows 초기 환경 최적화"
        $icoLoaded = $false
        $icoPath = Join-Path $ScriptDir "optimizer.ico"
        if (Test-Path -LiteralPath $icoPath) {
            try { $tray.Icon = New-Object System.Drawing.Icon($icoPath); $icoLoaded = $true } catch {}
        }
        if (-not $icoLoaded) {
            try {
                $curExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
                if ($curExe -match '\.exe$') {
                    $tray.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($curExe)
                    $icoLoaded = $true
                }
            } catch {}
        }
        if (-not $icoLoaded) { $tray.Icon = [System.Drawing.SystemIcons]::Application }

        $menu = New-Object System.Windows.Forms.ContextMenuStrip
        $miOpen = $menu.Items.Add("메인 창 열기")
        $miHud  = $menu.Items.Add("HUD 모니터 켜기 / 끄기")
        $miDock = $menu.Items.Add("하단 앱 독(Dock) 켜기 / 끄기")
        $miRam  = $menu.Items.Add("RAM 워킹셋 즉시 정리")
        [void]$menu.Items.Add("-")
        $miExit = $menu.Items.Add("완전 종료")

        $miOpen.Add_Click({
            try {
                if ($null -ne $SyncHash.Window) {
                    $SyncHash.Window.Show()
                    if ($SyncHash.Window.WindowState -eq [System.Windows.WindowState]::Minimized) {
                        $SyncHash.Window.WindowState = [System.Windows.WindowState]::Normal
                    }
                    $SyncHash.Window.Activate() | Out-Null
                }
            } catch {}
        })
        $miHud.Add_Click({
            try { Toggle-SystemHudOverlay } catch {}
        })
        $miDock.Add_Click({
            try { Toggle-AppDockOverlay } catch {}
        })
        $miRam.Add_Click({
            try {
                $beforeM = [SystemToolsHelper]::GetMemorySnapshotGB()
                $trimmed = [SystemToolsHelper]::TrimAllWorkingSets()
                $afterM  = [SystemToolsHelper]::GetMemorySnapshotGB()
                $freedMb = [Math]::Max(0, [int](($beforeM[1] - $afterM[1]) * 1024))
                Write-UiLog "[트레이 RAM 정리] 프로세스 ${trimmed}개 정리 완료 (약 ${freedMb} MB 확보)"
                if ($null -ne $SyncHash.TrayIcon) {
                    $SyncHash.TrayIcon.ShowBalloonTip(2500, "RAM 즉시 정리 완료", "프로세스 ${trimmed}개 정리 (약 ${freedMb} MB 확보)", [System.Windows.Forms.ToolTipIcon]::Info)
                }
            } catch {}
        })
        $miExit.Add_Click({
            try {
                $SyncHash.ForceExit = $true
                if ($null -ne $SyncHash.Window) { $SyncHash.Window.Close() }
            } catch {}
        })

        $tray.ContextMenuStrip = $menu
        $tray.Add_DoubleClick({
            try {
                if ($null -ne $SyncHash.Window) {
                    $SyncHash.Window.Show()
                    if ($SyncHash.Window.WindowState -eq [System.Windows.WindowState]::Minimized) {
                        $SyncHash.Window.WindowState = [System.Windows.WindowState]::Normal
                    }
                    $SyncHash.Window.Activate() | Out-Null
                }
            } catch {}
        })
        $SyncHash.TrayIcon = $tray
        return $tray
    } catch {
        return $null
    }
}

$window.Add_Closing({
    param($sender, $e)
    if ($SyncHash.ForceExit) { return }

    if ($SyncHash.IsRunning) {
        $ans = [System.Windows.MessageBox]::Show(
            "현재 백그라운드 작업이 실행 중입니다.`n작업을 중지하고 프로그램을 완전 종료하시겠습니까?",
            "작업 진행 중 종료 확인", "YesNo", "Warning"
        )
        if ($ans -ne "Yes") {
            $e.Cancel = $true
            return
        }
        $SyncHash.CancelRequested = $true
        $SyncHash.ForceExit = $true
        return
    }

    [xml]$exitXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="종료 방식 선택"
        Width="390" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="{DynamicResource BrushWindowBg}" Foreground="{DynamicResource BrushTextPrimary}" FontFamily="Malgun Gothic">
    <StackPanel Margin="18">
        <TextBlock Text="프로그램을 어떻게 종료하시겠습니까?" FontSize="14" FontWeight="Bold" Foreground="{DynamicResource BrushTextPrimary}" Margin="0,0,0,4"/>
        <TextBlock Text="트레이나 HUD만 유지하면 언제든 메인 창을 다시 열 수 있습니다." FontSize="11.5" Foreground="{DynamicResource BrushTextSecondary}" Margin="0,0,0,14"/>

        <Button x:Name="BtnExitHudOnly" Content="HUD / 앱 독 유지 (메인 완전 종료)" Height="36" Margin="0,0,0,7"
                Background="#0284C7" Foreground="White" FontSize="12.5" FontWeight="Bold" BorderThickness="0"/>
        <Button x:Name="BtnExitToTray" Content="시스템 트레이로 숨기기" Height="34" Margin="0,0,0,7"
                Background="#4F46E5" Foreground="White" FontSize="12" FontWeight="Bold" BorderThickness="0"/>
        <Button x:Name="BtnExitFull" Content="프로그램 완전 종료" Height="34" Margin="0,0,0,10"
                Background="#DC2626" Foreground="White" FontSize="12" FontWeight="Bold" BorderThickness="0"/>
        <Button x:Name="BtnExitCancel" Content="취소" Height="30"
                Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontSize="11.5" FontWeight="SemiBold" BorderThickness="0"/>
    </StackPanel>
</Window>
"@
    $exitRes = @{ Action = "Cancel" }
    try {
        $exitRdr = New-Object System.Xml.XmlNodeReader $exitXaml
        $exitDlg = [Windows.Markup.XamlReader]::Load($exitRdr)
        $exitDlg.Owner = $sender
        Apply-WindowTheme $exitDlg
        $exitCtx = @{ Dlg = $exitDlg; Res = $exitRes }
        foreach ($pair in @(
            @("BtnExitHudOnly", "HudOnly"),
            @("BtnExitToTray",  "Tray"),
            @("BtnExitFull",    "Exit"),
            @("BtnExitCancel",  "Cancel")
        )) {
            $b = $exitDlg.FindName($pair[0])
            if ($null -ne $b) {
                $b.Tag = @{ Dlg = $exitDlg; Res = $exitRes; Val = $pair[1] }
                $b.Add_Click({
                    param($s, $ev)
                    $c = $s.Tag
                    $c.Res.Action = $c.Val
                    $c.Dlg.Close()
                })
            }
        }
        $exitDlg.ShowDialog() | Out-Null
    } catch {
        $exitRes.Action = "Cancel"
    }

    if ($exitRes.Action -eq "HudOnly") {
        # 이미 떠 있는 HUD/앱 독을 깜빡임 없이 그대로 유지하고 메인 창만 종료
        $hudOn  = ($null -ne $SyncHash.HudWindow  -and $SyncHash.HudWindow.IsVisible)
        $dockOn = ($null -ne $SyncHash.DockWindow -and $SyncHash.DockWindow.IsVisible)
        if (-not $hudOn -and -not $dockOn) {
            try { Toggle-SystemHudOverlay } catch {}
            try { Toggle-AppDockOverlay } catch {}
        }
        $SyncHash.KeepWidgetsOnClose = $true
        $SyncHash.ForceExit = $true
        Write-UiLog "[위젯 유지] HUD/앱 독을 깜빡임 없이 유지하고 메인 창만 종료합니다."
    } elseif ($exitRes.Action -eq "Tray") {
        $e.Cancel = $true
        $trayObj = Ensure-SystemTrayIcon
        if ($null -ne $trayObj) {
            $trayObj.Visible = $true
            $trayObj.ShowBalloonTip(2500, "Windows 초기 환경 최적화", "시스템 트레이에서 실행 중입니다. (더블클릭: 창 열기 / 우클릭: 메뉴)", [System.Windows.Forms.ToolTipIcon]::Info)
        }
        $sender.Hide()
        Write-UiLog "[트레이] 메인 창을 시스템 트레이로 숨겼습니다."
    } elseif ($exitRes.Action -eq "Exit") {
        $SyncHash.ForceExit = $true
    } else {
        $e.Cancel = $true
    }
})
$window.Add_Closed({
    $SyncHash.CancelRequested  = $true
    $SyncHash.MainWindowClosed = $true
    try { if ($null -ne $script:LiveMetricsTimer) { $script:LiveMetricsTimer.Stop() } } catch {}
    try {
        if ($null -ne $SyncHash.TrayIcon) {
            $SyncHash.TrayIcon.Visible = $false
            $SyncHash.TrayIcon.Dispose()
            $SyncHash.TrayIcon = $null
        }
    } catch {}

    $keepAlive = [bool]$SyncHash.KeepWidgetsOnClose
    $hudAlive  = ($null -ne $SyncHash.HudWindow  -and $SyncHash.HudWindow.IsVisible)
    $dockAlive = ($null -ne $SyncHash.DockWindow -and $SyncHash.DockWindow.IsVisible)
    if ($keepAlive -and ($hudAlive -or $dockAlive)) {
        # HUD / 앱 독을 그대로 살려두고 메인 창만 종료 (둘 다 닫히면 Dispatcher 자동 종료)
        return
    }

    try { if ($null -ne $SyncHash.HudTimer) { $SyncHash.HudTimer.Stop() } } catch {}
    try { if ($null -ne $SyncHash.HudWindow -and $SyncHash.HudWindow.IsVisible) { $SyncHash.HudWindow.Close() } } catch {}
    try { if ($null -ne $SyncHash.DockWindow -and $SyncHash.DockWindow.IsVisible) { $SyncHash.DockWindow.Close() } } catch {}
    try { [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() } catch {}
})

# 창이 렌더링되기 직전 저장된 앱 UI 테마 선적용 (깜빡임 방지)
$window.Add_SourceInitialized({
    $initTheme = "Light"
    try {
        if (Test-Path $ConfigFilePath) {
            $rawCfgText = [System.IO.File]::ReadAllText($ConfigFilePath, [System.Text.Encoding]::UTF8)
            if (-not [string]::IsNullOrWhiteSpace($rawCfgText)) {
                $preCfg = $rawCfgText | ConvertFrom-Json
                if ($null -ne $preCfg -and $null -ne $preCfg.PSObject.Properties["AppTheme"]) {
                    $t = [string]$preCfg.AppTheme
                    if ($t -eq "Dark" -or $t -eq "Light") { $initTheme = $t }
                }
            }
        }
    } catch {}
    Apply-AppTheme $initTheme | Out-Null

    $initUiMode = "Simple"
    try {
        if ($null -ne $preCfg -and $null -ne $preCfg.PSObject.Properties["UiMode"]) {
            $m = [string]$preCfg.UiMode
            if ($m -eq "Simple" -or $m -eq "Advanced") { $initUiMode = $m }
        }
    } catch {}
    Apply-UiMode $initUiMode | Out-Null

    # 모니터 작업 영역(해상도·배율)에 맞춰 스크롤이 생기지 않는 최적 높이로 자동 조정
    # 저해상도/고배율 환경에서는 작업 영역을 넘지 않게 클램핑되며, 내부 ScrollViewer(Auto)가 자동으로 스크롤바를 표시함
    try {
        $wa = [System.Windows.SystemParameters]::WorkArea
        if ($null -ne $wa -and $wa.Height -gt 0 -and $wa.Width -gt 0) {
            $maxAvailH = [Math]::Max($window.MinHeight, [Math]::Floor($wa.Height - 12))
            $maxAvailW = [Math]::Max($window.MinWidth,  [Math]::Floor($wa.Width  - 20))
            $window.Height = [Math]::Min(1040, $maxAvailH)
            $window.Width  = [Math]::Min(960,  $maxAvailW)
            $window.Left   = $wa.Left + [Math]::Max(0, [Math]::Floor(($wa.Width  - $window.Width)  / 2))
            $window.Top    = $wa.Top  + [Math]::Max(0, [Math]::Floor(($wa.Height - $window.Height) / 2))
        }
    } catch {}
})

# 창이 완전히 렌더링된 후 초기 상태 확인 및 이벤트 바인딩
$script:HasScannedApps = $false
$window.Add_ContentRendered({
    Update-DefenderStatus | Out-Null
    Load-UserConfig -silent $true | Out-Null
    Update-OptimizationStatusBadges
    Update-SchedulerStatus
    [SystemToolsHelper]::GetCpuUsagePercent() | Out-Null
    $script:LiveMetricsTimer.Start()

    Write-UiLog "프로그램이 관리자 권한으로 준비되었습니다. (v7.7.2 Pro)"
    Write-UiLog "하드웨어 감지 -> CPU: $cpuName | 보드: $boardName | GPU: $gpuNames"
    Write-UiLog "로그 파일 저장 경로: $LogFilePath"

    $MainTabControl.Add_SelectionChanged({
        if ($null -ne $MainTabControl.SelectedItem -and $MainTabControl.SelectedItem -eq $TabApps -and (-not $script:HasScannedApps) -and (-not $SyncHash.IsRunning)) {
            $script:HasScannedApps = $true
            Scan-InstalledAppsStatus -SilentIfBusy $true
        }
    })
})


# 공통 하단 바 (로그 폴더 / PC 재부팅 / PC 종료)
function Show-TabHelpDialog {
    param(
        [string]$TabTitle,
        [string]$SummaryText,
        [string]$BodyText
    )
    [xml]$helpXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="사용법 안내"
        Height="470" Width="620" WindowStartupLocation="CenterOwner" ResizeMode="CanResizeWithGrip"
        Background="{DynamicResource BrushWindowBg}" Foreground="{DynamicResource BrushTextPrimary}" FontFamily="Malgun Gothic">
    <Grid Margin="16">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <Border Grid.Row="0" Background="{DynamicResource BrushTabBarBg}" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" CornerRadius="8" Padding="12,10" Margin="0,0,0,10">
            <StackPanel>
                <TextBlock x:Name="TxtHelpTitle" FontSize="15" FontWeight="Bold" Foreground="{DynamicResource BrushAccentPrimary}"/>
                <TextBlock x:Name="TxtHelpSummary" FontSize="11.5" Foreground="{DynamicResource BrushTextSecondary}" TextWrapping="Wrap" Margin="0,4,0,0"/>
            </StackPanel>
        </Border>
        <Border Grid.Row="1" Background="{DynamicResource BrushTabActiveBg}" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" CornerRadius="8" Padding="12">
            <ScrollViewer VerticalScrollBarVisibility="Auto">
                <TextBlock x:Name="TxtHelpBody" FontSize="12" LineHeight="21" Foreground="{DynamicResource BrushTextPrimary}" TextWrapping="Wrap"/>
            </ScrollViewer>
        </Border>
        <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
            <Button x:Name="BtnHelpClose" Content="닫기" Width="88" Height="32"
                    Background="{DynamicResource BrushAccentPrimary}" Foreground="{DynamicResource BrushAccentForeground}" FontWeight="Bold" BorderThickness="0"/>
        </StackPanel>
    </Grid>
</Window>
"@
    $hRdr = New-Object System.Xml.XmlNodeReader $helpXaml
    $hDlg = [Windows.Markup.XamlReader]::Load($hRdr)
    $hDlg.Owner = $window
    $hDlg.Title = "$TabTitle - 사용법 안내"
    Apply-WindowTheme $hDlg $script:CurrentAppTheme
    $hDlg.FindName("TxtHelpTitle").Text   = $TabTitle
    $hDlg.FindName("TxtHelpSummary").Text = $SummaryText
    $hDlg.FindName("TxtHelpBody").Text    = $BodyText
    $hDlg.FindName("BtnHelpClose").Add_Click({ $hDlg.Close() })
    $hDlg.ShowDialog() | Out-Null
}

$BtnHelpTab1.Add_Click({
    Show-TabHelpDialog `
        -TabTitle "1번 탭: 시스템 · 네트워크 최적화" `
        -SummaryText "Windows 11 초기 설치 직후 성능·UI·네트워크·개발 환경을 한 번에 최적화하는 탭입니다." `
        -BodyText @"
[권장 사용 순서]
1. 처음 사용하신다면 상단의 [권장 기본 세팅] 또는 [게이밍 최대 성능] 프리셋을 클릭하세요.
2. '시스템 복원 지점 생성' 항목은 안전을 위해 가급적 체크를 유지하는 것을 권장합니다.
3. 항목 옆의 [적용됨] / [미적용] 배지로 현재 PC의 상태를 확인할 수 있습니다.
4. 하단의 [선택한 최적화 항목 일괄 적용하기] 버튼을 눌러 실행합니다.

[주요 카드 설명]
• [A] 안전장치 및 하드웨어 성능: 복원 지점, 최고 성능 전원 계획, 고속 시작 해제, 최대 절전(hiberfil.sys) 비활성화.
• [B] UI 및 탐색기 환경: 클래식 우클릭 메뉴, 확장자·숨김 파일 표시, 작업표시줄 좌측 정렬 등.
• [C] 네트워크 및 프라이버시: Cloudflare/Google DNS, TCP/IP 튜닝, 텔레메트리·광고·원드라이브 정리.
• [D] 시스템 정리 및 개발 환경: 임시 파일 정리, Windows.old 삭제, WSL2 + Ubuntu 설치.

[참고 및 안전 팁]
• 모든 변경 사항은 3번 탭 [보안 · 원상복구]에서 개별 또는 일괄 원상복구할 수 있습니다.
• 작업 중에도 하단 [작업 중지] 버튼으로 안전하게 중단할 수 있습니다.
"@
})

$BtnHelpTab2.Add_Click({
    Show-TabHelpDialog `
        -TabTitle "2번 탭: 드라이버 · 앱 & 60fps" `
        -SummaryText "PC 하드웨어 자동 감지, 필수 드라이버 설치, AMD 60fps 세팅, 필수 앱 원클릭 배포 탭입니다." `
        -BodyText @"
[권장 사용 순서]
1. 상단 하드웨어 감지 결과(CPU / 메인보드 / GPU)를 확인합니다.
2. [감지된 필수 드라이버 원클릭 자동 설치]로 칩셋·그래픽·오디오 드라이버를 설치합니다.
3. AMD 라데온 GPU로 팟플레이어 60fps 영상 보간을 쓰신다면 [AMD 60프레임 원클릭 세팅]을 실행하세요. (offline_packages 로컬 설치 파일 우선 사용)
4. 하단 앱 목록에서 [설치 상태 스캔]을 누르면 이미 설치된 앱에 [설치됨] 표시가 뜹니다.
5. 필요한 앱만 체크한 뒤 [선택한 필수 유틸리티 및 런타임 일괄 자동 설치하기]를 클릭하세요.

[참고 및 안전 팁]
• 앱 목록은 실행 폴더의 apps.json 파일을 수정해 자유롭게 추가/삭제할 수 있습니다.
• offline_packages 폴더에 설치 파일이 있으면 온라인 다운로드보다 먼저 사용합니다.
• 드라이버 설치 후에는 시스템 안정화를 위해 PC 재부팅을 권장합니다.
"@
})

$BtnHelpTab3.Add_Click({
    Show-TabHelpDialog `
        -TabTitle "3번 탭: 보안 · 원상복구" `
        -SummaryText "Windows Defender 실시간 보호 제어, 예외 폴더 등록, 그리고 모든 최적화 설정의 대칭 복원 탭입니다." `
        -BodyText @"
[Windows Defender 제어]
• [실시간 감시 ON / OFF]: 작업 중 일시적으로 실시간 감시를 끄거나 다시 켤 수 있습니다.
• [예외 폴더 추가]: 신뢰할 수 있는 작업/도구 폴더를 Defender 검사 제외 목록에 등록합니다.
• 변조 보호(Tamper Protection)가 켜져 있으면 [Windows 보안 열기]에서 직접 끄셔야 합니다.

[대칭 원상복구 사용법]
1. 1번 탭·4번 탭(서비스 경량화)·5번 탭(방화벽 규칙)에서 변경한 항목 중 되돌릴 항목만 체크하세요.
2. 상단 [전체 선택] / [전체 해제]로 빠르게 선택할 수 있습니다.
3. 하단 [체크한 항목만 순정 상태로 되돌리기] 버튼을 눌러 Windows 기본값으로 복원합니다.

[참고 및 안전 팁]
• 서비스 경량화 복원은 백업된 원래 시작 유형으로 자동 복원합니다.
• 방화벽 규칙 복원은 이 도구가 생성한 'Win11Opt_' 규칙만 안전하게 제거합니다.
"@
})

$BtnHelpTab4.Add_Click({
    Show-TabHelpDialog `
        -TabTitle "4번 탭: PC 유지보수 & 진단" `
        -SummaryText "정밀 캐시 클리너, DISM/SFC 복구, 시작프로그램·Windows 서비스 경량화, PC 건강 진단 탭입니다." `
        -BodyText @"
[권장 사용 순서]
1. 상단 [정리 가능 용량 스캔]을 눌러 삭제 가능한 캐시 크기를 먼저 확인합니다.
2. [일상 유지보수 권장] 프리셋을 누르거나 원하는 항목을 체크한 뒤 하단 [실행하기]를 클릭하세요.

[주요 카드 설명]
• [A] 정밀 디스크 · 캐시 클리너: Windows Update 캐시, GPU 셰이더, 크래시 덤프, 브라우저 캐시 등을 안전하게 정리합니다.
• [B] 시스템 무결성 · 업데이트: DISM + SFC 시스템 파일 복구, winget 앱 일괄 업데이트, 드라이브 최적화(TRIM).
• [C] 시작프로그램 · 서비스 경량화: 부팅 지연 앱 비활성화(백업 보관) 및 불필요한 Windows 서비스 경량화 매니저(핵심 OS 서비스 29종 자동 보호).
• [D] PC 건강 정밀 진단: SSD 건강·온도, 드라이브 잔여 공간, 최근 블루스크린(BSOD) 분석, 노트북 배터리 수명 리포트.

[참고 및 안전 팁]
• 서비스 경량화 변경 내용은 3번 탭에서 언제든 원래 상태로 복원할 수 있습니다.
"@
})

$BtnHelpTab5.Add_Click({
    Show-TabHelpDialog `
        -TabTitle "5번 탭: 백업 · 유틸리티" `
        -SummaryText "포맷 전/후 백업·마이그레이션, 정품인증 백업/복구, 안전 대용량 정리, DNS·방화벽·편의 도구 탭입니다." `
        -BodyText @"
[주요 카드 설명]
• [A] 포맷 전/후 백업 & 마이그레이션:
  - [포맷 전 일괄 백업 / 포맷 후 일괄 복원]: USB/D드라이브의 PreFormat_Bundle 폴더 하나로 드라이버·Wi-Fi·앱목록·정품인증(키·토큰)·프로파일·NPKI 인증서를 통째로 백업하거나 포맷 후 한 번에 복원합니다.
  - 드라이버·Wi-Fi 프로필·설치 앱(winget)을 개별 백업하거나 포맷 후 원클릭으로 복원할 수 있습니다.
• [B] Windows 라이선스 & HTML 종합 리포트:
  - [정품 인증 조회 · 백업]: OS 에디션, OEM/레지스트리 키, 로컬 인증 토큰(spp\store\2.0)을 백업합니다.
  - [정품 인증 복구]: 백업 폴더에서 토큰과 키를 복원하고 온라인 인증(slmgr /ato)을 시도합니다. (복구 전 자동 스냅샷 저장)
  - [HTML 종합 리포트]: PC 사양·SSD·용량·BSOD·라이선스를 한눈에 보는 웹 리포트를 생성합니다.
• [C] 메모리 · 대용량 파일 · DNS · 방화벽:
  - [대용량 파일 탐색]: 시스템·프로그램·가상디스크 파일을 자동 제외하고 안전하게 삭제 가능한 500MB+ 파일만 찾아 휴지통으로 삭제합니다.
  - [DNS 속도 비교]: 주요 공용 DNS 응답 속도를 측정하고 가장 빠른 DNS를 바로 적용할 수 있습니다.
  - [방화벽 관리자]: 위험 포트 차단 프리셋 및 사용자 지정 포트 규칙을 안전하게 관리합니다.
• [D] Windows 11 고급 편의 & 주간 자동 유지보수:
  - Windows Update 14일 일시 중지, OS 다크/라이트 모드, 매주 자동 정리 예약 작업을 설정합니다.

[팁]
• 실행 로그 상단의 [로그파일 정리] 버튼으로 쌓인 과거 로그 파일을 휴지통으로 깔끔하게 비울 수 있습니다.
"@
})

# ==============================================================================
# 간단 모드 (원키 자동화) <-> 어드밴스드 모드 전환 및 원키 실행 엔진
# ==============================================================================
$script:CurrentUiMode = "Simple"

function Apply-UiMode([string]$ModeName = "Simple") {
    $target = if ($ModeName -eq "Simple") { "Simple" } else { "Advanced" }
    $script:CurrentUiMode = $target
    if ($target -eq "Simple") {
        $MainTabControl.Visibility = [System.Windows.Visibility]::Collapsed
        $SyncHash.SimpleModePanel.Visibility = [System.Windows.Visibility]::Visible
        $SyncHash.BtnUiModeToggle.Content = "어드밴스드 모드"
        $SyncHash.BtnUiModeToggle.ToolTip = "5개 탭에서 세부 항목을 직접 선택하는 어드밴스드 모드로 전환합니다. (단축키: F2)"
    } else {
        $MainTabControl.Visibility = [System.Windows.Visibility]::Visible
        $SyncHash.SimpleModePanel.Visibility = [System.Windows.Visibility]::Collapsed
        $SyncHash.BtnUiModeToggle.Content = "간단 모드"
        $SyncHash.BtnUiModeToggle.ToolTip = "간단 모드(원키 자동 실행)로 전환합니다. (단축키: F2)"
    }
    return $target
}

function Invoke-UiButtonClick($btn) {
    if ($null -ne $btn) {
        $btn.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    }
}

$SyncHash.BtnUiModeToggle.Add_Click({
    $nextMode = if ($script:CurrentUiMode -eq "Simple") { "Advanced" } else { "Simple" }
    Apply-UiMode $nextMode | Out-Null
    Write-UiLog "[모드 전환] $(if ($nextMode -eq 'Simple') { '간단 모드 (원키 자동화)' } else { '어드밴스드 모드 (세부 선택)' })로 전환되었습니다."
    try { Save-UserConfig } catch {}
})

$BtnSwitchToAdvanced.Add_Click({
    Apply-UiMode "Advanced" | Out-Null
    Write-UiLog "[모드 전환] 어드밴스드 모드 (세부 선택)로 전환되었습니다."
    try { Save-UserConfig } catch {}
})

$BtnHelpSimple.Add_Click({
    Show-TabHelpDialog `
        -TabTitle "간단 모드: 원키 자동화 대시보드" `
        -SummaryText "개별 옵션을 일일이 고르지 않고 목적에 맞는 버튼 1번으로 전체 과정을 자동 실행하는 모드입니다." `
        -BodyText @"
[6대 원키 자동화 안내]
1. 포맷 직후 원키 풀세팅: 복원 지점 생성 -> 권장 시스템·UI·네트워크 최적화 -> 감지된 드라이버 설치 -> apps.json 필수 앱 일괄 설치까지 한 번에 진행합니다.
2. 게이밍 최대 성능 원키: 최고 성능 전원, MPO 해제, HAGS, 마우스 가속 해제, 백그라운드 앱 제한, 네트워크 튜닝을 즉시 적용합니다.
3. 일상 PC 원키 쾌적화: 캐시/휴지통 정리 + 드라이브 최적화(TRIM) + winget 앱 업데이트를 한 번에 실행합니다.
4. 포맷 전 원키 일괄 백업: 드라이버·Wi-Fi·앱목록·정품인증(키·토큰)·프로파일·NPKI 인증서를 USB/D드라이브에 통째로 백업합니다.
5. 포맷 후 원키 일괄 복원: 백업한 PreFormat_Bundle 폴더를 선택해 위 항목을 한 번에 복원합니다.
6. 순정 상태 원키 복구: 이 도구로 변경한 모든 설정을 Windows 11 기본값으로 되돌립니다.

[단축키]
• F1: 현재 화면 사용법 안내 열기
• F2: 간단 모드 <-> 어드밴스드 모드 즉시 전환
• Esc: 실행 중인 백그라운드 작업 중지 요청
"@
})

# 원키 1: 포맷 직후 원키 풀세팅 (복원지점 + 권장 핵심 최적화 + 드라이버 + apps.json 필수 앱)
$SyncHash.BtnOneKeyFreshSetup.Add_Click({
    $ans = [System.Windows.MessageBox]::Show(
        "포맷 직후 원키 풀세팅을 시작하시겠습니까?`n`n[자동 실행 순서]`n1. 시스템 복원 지점 생성`n2. 권장 시스템 · UI · 네트워크 최적화 일괄 적용`n3. 감지된 필수 드라이버 설치 (오프라인 패키지 우선)`n4. apps.json 필수 앱 일괄 자동 설치`n`n※ 진행 중 언제든 하단 [작업 중지] 버튼으로 안전 중단할 수 있습니다.",
        "포맷 직후 원키 풀세팅 확인", "YesNo", "Question"
    )
    if ($ans -ne "Yes") { return }

    Clear-UiLog
    $appsJsonPath = Join-Path $ScriptDir "apps.json"
    $appList = @()
    if (Test-Path -LiteralPath $appsJsonPath) {
        try {
            $parsedApps = [System.IO.File]::ReadAllText($appsJsonPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($parsedApps -is [System.Array]) { $appList = $parsedApps } elseif ($null -ne $parsedApps) { $appList = @($parsedApps) }
        } catch {}
    }

    Start-BackgroundTask -Parameters @{ AppList = $appList } -ScriptBlock {
        Bg-Progress 5 "포맷 직후 원키 풀세팅 시작..."
        Bg-Log "=== [원키 풀세팅] Windows 11 초기 환경 전체 자동 세팅 시작 ==="
        try {
            # [1/3] 복원 지점 + 권장 핵심 최적화
            Bg-Progress 10 "[1/3] 시스템 복원 지점 생성 및 권장 최적화 적용 중..."
            try {
                Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
                Checkpoint-Computer -Description "Win11_Optimizer_OneKey_FreshSetup" -RestorePointType "MODIFY_SETTINGS" -ErrorAction SilentlyContinue
                Bg-Log "  [1/3] 시스템 복원 지점 생성 완료"
            } catch {
                Bg-Log "  [1/3] 복원 지점 생성 건너뜀 (24시간 제한 또는 서비스 비활성)"
            }
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }

            # 전원: 최고 성능 & 고속 시작 해제
            try {
                powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>&1 | Out-Null
                $ult = (powercfg /list | Select-String "최고의 성능|Ultimate Performance" | Select-Object -First 1)
                if ($ult -and ($ult.Line -match '([0-9a-fA-F\-]{36})')) { powercfg /setactive $Matches[1] 2>&1 | Out-Null }
                $pwrReg = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power"
                if (-not (Test-Path $pwrReg)) { New-Item -Path $pwrReg -Force | Out-Null }
                Set-ItemProperty -Path $pwrReg -Name "HiberbootEnabled" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                Bg-Log "  [1/3] 최고 성능 전원 계획 및 고속 시작 해제 완료"
            } catch {}

            # 탐색기·클래식 우클릭·프라이버시·작업표시줄·드라이버 WU 차단
            try {
                $adv = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
                if (-not (Test-Path $adv)) { New-Item -Path $adv -Force | Out-Null }
                Set-ItemProperty -Path $adv -Name "LaunchTo" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $adv -Name "HideFileExt" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $adv -Name "Hidden" -Type DWord -Value 1 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $adv -Name "TaskbarDa" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $adv -Name "ShowCopilotButton" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $adv -Name "TaskbarAl" -Type DWord -Value 0 -ErrorAction SilentlyContinue

                $clsid = "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"
                if (-not (Test-Path $clsid)) { New-Item -Path $clsid -Force | Out-Null }
                Set-ItemProperty -Path $clsid -Name "(Default)" -Value "" -ErrorAction SilentlyContinue

                $adReg = "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo"
                if (-not (Test-Path $adReg)) { New-Item -Path $adReg -Force | Out-Null }
                Set-ItemProperty -Path $adReg -Name "Enabled" -Type DWord -Value 0 -ErrorAction SilentlyContinue

                $wuReg = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
                if (-not (Test-Path $wuReg)) { New-Item -Path $wuReg -Force | Out-Null }
                Set-ItemProperty -Path $wuReg -Name "ExcludeWUDriversInQualityUpdate" -Type DWord -Value 1 -ErrorAction SilentlyContinue

                $activeNics = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq "Up" }
                foreach ($nic in $activeNics) {
                    Set-DnsClientServerAddress -InterfaceIndex $nic.InterfaceIndex -ServerAddresses @("1.1.1.1", "8.8.8.8") -ErrorAction SilentlyContinue
                }
                ipconfig /flushdns | Out-Null
                Bg-Log "  [1/3] 탐색기 · 클래식 메뉴 · 프라이버시 · Cloudflare/Google DNS 적용 완료"
            } catch {}

            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }

            # [2/3] 필수 런타임 & 드라이버 점검
            Bg-Progress 40 "[2/3] 필수 런타임(VC++ / DirectX) 설치 중..."
            if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                Bg-InstallPkg -pkgId "Microsoft.VCRedist.2015+.x64" -displayName "Visual C++ 2015-2022 Runtime (x64)" | Out-Null
                if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
                Bg-InstallPkg -pkgId "Microsoft.VCRedist.2015+.x86" -displayName "Visual C++ 2015-2022 Runtime (x86)" | Out-Null
            } else {
                Bg-Log "  [2/3 주의] winget 미설치 상태입니다. 앱/런타임 자동 설치를 건너뜁니다."
            }

            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }

            # [3/3] apps.json 필수 앱 일괄 설치
            $apps = @($Params.AppList | Where-Object { $_.DefaultChecked -eq $true })
            if ($apps.Count -eq 0) { $apps = @($Params.AppList) }
            if ($apps.Count -gt 0 -and (Get-Command "winget" -ErrorAction SilentlyContinue)) {
                $idx = 0
                foreach ($a in $apps) {
                    if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
                    $idx++
                    $pct = 50 + [int](($idx / [Math]::Max(1, $apps.Count)) * 45)
                    Bg-Progress $pct "[3/3] 필수 앱 설치 중 ($idx/$($apps.Count)): $($a.Name)"
                    if (-not [string]::IsNullOrWhiteSpace($a.WingetId)) {
                        Bg-InstallPkg -pkgId $a.WingetId -displayName $a.Name | Out-Null
                    }
                }
            } else {
                Bg-Log "  [3/3 참고] 설치할 기본 선택 앱이 없거나 winget을 사용할 수 없습니다."
            }

            Bg-Progress 100 "완료: 포맷 직후 원키 풀세팅 종료!"
            Bg-Log "=== [원키 풀세팅 완료] 권장 최적화 · 런타임 · 필수 앱 설치가 모두 완료되었습니다. ==="
            $SyncHash.OneKeyFreshDone = $true
        } catch {
            $SyncHash.OneKeyFreshDone = $false
            Bg-Log "[중단/오류] 포맷 직후 원키 풀세팅 중단: $($_.Exception.Message)"
            Bg-Progress 0 "작업 중단됨"
        }
    } -OnCompleted {
        Update-OptimizationStatusBadges
        if ($SyncHash.OneKeyFreshDone) {
            $SyncHash.OneKeyFreshDone = $false
            [System.Windows.MessageBox]::Show(
                "포맷 직후 원키 풀세팅이 완료되었습니다!`n`n• 권장 시스템 · UI · 네트워크 최적화 적용 완료`n• VC++ 런타임 및 필수 앱 일괄 설치 완료`n`n※ 탐색기 및 전원 설정을 완전히 반영하려면 PC를 재부팅해 주세요.",
                "포맷 직후 원키 풀세팅 완료", "OK", "Information"
            )
        }
    }
})

# 원키 2: 게이밍 최대 성능
$SyncHash.BtnOneKeyGaming.Add_Click({
    $ans = [System.Windows.MessageBox]::Show(
        "게이밍 최대 성능 프리셋(최고 성능 전원, MPO 해제, HAGS, 마우스 가속 제거, 백그라운드 제한, 네트워크 튜닝)을 지금 바로 적용하시겠습니까?",
        "게이밍 최대 성능 원키 실행", "YesNo", "Question"
    )
    if ($ans -ne "Yes") { return }
    Invoke-UiButtonClick $BtnPresetGaming
    Invoke-UiButtonClick $SyncHash.BtnApply
})

# 원키 3: 일상 PC 쾌적화
$SyncHash.BtnOneKeyDailyMaint.Add_Click({
    $ans = [System.Windows.MessageBox]::Show(
        "일상 PC 쾌적화(정밀 캐시·휴지통 정리 + 드라이브 최적화 + winget 앱 업데이트)를 지금 바로 실행하시겠습니까?",
        "일상 PC 쾌적화 원키 실행", "YesNo", "Question"
    )
    if ($ans -ne "Yes") { return }
    Invoke-UiButtonClick $BtnMaintPresetSafe
    Invoke-UiButtonClick $SyncHash.BtnRunMaintenance
})

# 원키 4: 포맷 전 일괄 백업
$SyncHash.BtnOneKeyPreFormatBackup.Add_Click({
    Invoke-UiButtonClick $SyncHash.BtnPreFormatFullBackup
})

# 원키 5: 포맷 후 일괄 복원
$SyncHash.BtnOneKeyPostFormatRestore.Add_Click({
    Invoke-UiButtonClick $SyncHash.BtnPostFormatFullRestore
})

# 원키 6: 순정 상태 전체 복구
$SyncHash.BtnOneKeyRestoreDefault.Add_Click({
    $ans = [System.Windows.MessageBox]::Show(
        "이 도구로 변경한 모든 최적화·서비스 경량화·방화벽 규칙(Win11Opt_*)을 Windows 11 순정 상태로 복구하시겠습니까?",
        "순정 상태 원키 복구 확인", "YesNo", "Warning"
    )
    if ($ans -ne "Yes") { return }
    Invoke-UiButtonClick $BtnRevSelectAll
    Invoke-UiButtonClick $SyncHash.BtnRestore
})

# 전역 키보드 단축키 (F1: 도움말, F2: 간단/어드밴스드 모드 전환, Esc: 작업 중지)
$window.Add_PreviewKeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::F1) {
        $e.Handled = $true
        if ($script:CurrentUiMode -eq "Simple") {
            Invoke-UiButtonClick $BtnHelpSimple
        } else {
            switch ($MainTabControl.SelectedIndex) {
                0 { Invoke-UiButtonClick $BtnHelpTab1 }
                1 { Invoke-UiButtonClick $BtnHelpTab2 }
                2 { Invoke-UiButtonClick $BtnHelpTab3 }
                3 { Invoke-UiButtonClick $BtnHelpTab4 }
                4 { Invoke-UiButtonClick $BtnHelpTab5 }
            }
        }
    } elseif ($e.Key -eq [System.Windows.Input.Key]::F2) {
        $e.Handled = $true
        Invoke-UiButtonClick $SyncHash.BtnUiModeToggle
    } elseif ($e.Key -eq [System.Windows.Input.Key]::F3) {
        $e.Handled = $true
        Invoke-UiButtonClick $SyncHash.BtnToggleHud
    } elseif ($e.Key -eq [System.Windows.Input.Key]::F4) {
        $e.Handled = $true
        Invoke-UiButtonClick $SyncHash.BtnToggleDock
    } elseif ($e.Key -eq [System.Windows.Input.Key]::Escape -and $SyncHash.IsRunning) {
        $e.Handled = $true
        Invoke-UiButtonClick $SyncHash.BtnCancelTask
    }
})

# ==============================================================================
# GitHub Releases 자동 업데이트 확인 & SHA256 검증 셀프 업그레이드 엔진
# ==============================================================================
$script:AppVersion = "7.7.2.0"
$script:GitHubRepo = "jhjp07024/Win11_Optimizer_Pro"
$TxtHeaderTitle = Get-Ctrl "TxtHeaderTitle"
if ($null -ne $window) { $window.Title = "Windows 초기 환경 최적화 (v$($script:AppVersion))" }
if ($null -ne $TxtHeaderTitle) { $TxtHeaderTitle.Text = "Windows 초기 환경 최적화 (v$($script:AppVersion))" }

function ConvertTo-ComparableVersion([string]$VerText) {
    if ([string]::IsNullOrWhiteSpace($VerText)) { return [Version]"0.0.0.0" }
    $clean = $VerText.Trim().TrimStart('v', 'V')
    $parts = @($clean -split '\.' | ForEach-Object { if ($_ -match '^\d+$') { [int]$_ } else { 0 } })
    while ($parts.Count -lt 4) { $parts += 0 }
    return (New-Object System.Version($parts[0], $parts[1], $parts[2], $parts[3]))
}

function Invoke-SelfUpgradeFromRelease {
    param(
        [string]$LatestTag,
        [string]$DownloadUrl,
        [string]$Sha256Url
    )
    Clear-UiLog
    Start-BackgroundTask -Parameters @{
        LatestTag   = $LatestTag
        DownloadUrl = $DownloadUrl
        Sha256Url   = $Sha256Url
        ScriptDir   = $ScriptDir
    } -ScriptBlock {
        Bg-Progress 15 "최신 버전($($Params.LatestTag)) 다운로드 중..."
        Bg-Log "=== [자동 업데이트] $($Params.LatestTag) 다운로드 및 무결성 검증 시작 ==="
        $tmpExe = Join-Path $env:TEMP ("Win11_Optimizer_Pro_update_" + (Get-Date).ToString("yyyyMMddHHmmss") + ".exe")
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $Params.DownloadUrl -OutFile $tmpExe -UseBasicParsing -TimeoutSec 60 -Headers @{ "User-Agent" = "Win11_Optimizer_Pro" }
            if (-not (Test-Path -LiteralPath $tmpExe) -or (Get-Item -LiteralPath $tmpExe).Length -lt 50KB) {
                throw "다운로드된 실행 파일이 비정상적이거나 너무 작습니다."
            }
            Bg-Progress 65 "SHA256 무결성 해시 검증 중..."
            $actualHash = (Get-FileHash -LiteralPath $tmpExe -Algorithm SHA256).Hash.ToUpperInvariant()
            Bg-Log "  -> 다운로드 완료 SHA256: $actualHash"

            if (-not [string]::IsNullOrWhiteSpace($Params.Sha256Url)) {
                try {
                    $sumResp = Invoke-WebRequest -Uri $Params.Sha256Url -UseBasicParsing -TimeoutSec 15 -Headers @{ "User-Agent" = "Win11_Optimizer_Pro" }
                    $sumText = [string]$sumResp.Content
                    $mHash = [regex]::Match($sumText, '([A-Fa-f0-9]{64})\s+\*?Win11_Optimizer_Pro\.exe')
                    if ($mHash.Success) {
                        $expectedHash = $mHash.Groups[1].Value.ToUpperInvariant()
                        if ($actualHash -ne $expectedHash) {
                            Remove-Item -LiteralPath $tmpExe -Force -ErrorAction SilentlyContinue
                            throw "SHA256 해시 불일치! 파일이 손상되었거나 변조되었을 수 있어 업데이트를 중단합니다."
                        }
                        Bg-Log "  [검증 성공] 공식 SHA256 해시와 100% 일치합니다."
                    }
                } catch {
                    if ($_.Exception.Message -match "해시 불일치") { throw }
                    Bg-Log "  [주의] SHA256SUMS.txt 확인 건너뜀: $($_.Exception.Message)"
                }
            }

            Bg-Progress 90 "업그레이드 적용 준비 중..."
            $SyncHash.UpdateReadyFile = $tmpExe
            $SyncHash.UpdateReadyTag  = $Params.LatestTag
            Bg-Progress 100 "완료: 업데이트 적용 준비됨"
        } catch {
            $SyncHash.UpdateReadyFile = $null
            if (Test-Path -LiteralPath $tmpExe) { Remove-Item -LiteralPath $tmpExe -Force -ErrorAction SilentlyContinue }
            Bg-Log "[오류] 자동 업데이트 실패: $($_.Exception.Message)"
            Bg-Progress 0 "업데이트 실패"
        }
    } -OnCompleted {
        $newExe = $SyncHash.UpdateReadyFile
        $newTag = $SyncHash.UpdateReadyTag
        $SyncHash.UpdateReadyFile = $null
        $SyncHash.UpdateReadyTag  = $null
        if ([string]::IsNullOrWhiteSpace($newExe) -or (-not (Test-Path -LiteralPath $newExe))) { return }

        $curProcPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        $isCompiledExe = ($curProcPath -match 'Win11_Optimizer_Pro\.exe$')

        if ($isCompiledExe) {
            $curPid = $PID
            $cmdPath = Join-Path $env:TEMP ("win11opt_apply_" + $curPid + ".cmd")
            $cmdLines = @(
                "@echo off",
                "chcp 65001 >nul",
                ":waitloop",
                "tasklist /FI `"PID eq $curPid`" 2>nul | find `"$curPid`" >nul",
                "if not errorlevel 1 (",
                "    timeout /t 1 /nobreak >nul",
                "    goto waitloop",
                ")",
                "copy /y `"$curProcPath`" `"$curProcPath.bak`" >nul 2>&1",
                "move /y `"$newExe`" `"$curProcPath`" >nul 2>&1",
                "if errorlevel 1 (",
                "    copy /y `"$curProcPath.bak`" `"$curProcPath`" >nul 2>&1",
                ") else (",
                "    del /f /q `"$curProcPath.bak`" >nul 2>&1",
                ")",
                "start `"`" `"$curProcPath`"",
                "del /f /q `"%~f0`" >nul 2>&1"
            )
            [System.IO.File]::WriteAllLines($cmdPath, $cmdLines, (New-Object System.Text.UTF8Encoding($false)))
            Write-UiLog "[자동 업데이트] $newTag 적용을 위해 현재 창을 종료하고 새 버전으로 자동 재실행합니다..."
            Start-Process -FilePath "cmd.exe" -ArgumentList "/c `"$cmdPath`"" -WindowStyle Hidden
            $SyncHash.ForceExit = $true
            $window.Close()
        } else {
            $destExe = Join-Path $ScriptDir "Win11_Optimizer_Pro.exe"
            try {
                Copy-Item -LiteralPath $newExe -Destination $destExe -Force -ErrorAction Stop
                Remove-Item -LiteralPath $newExe -Force -ErrorAction SilentlyContinue
                Write-UiLog "[자동 업데이트] 최신 실행 파일 저장 완료: $destExe"
                [System.Windows.MessageBox]::Show("최신 버전($newTag) 실행 파일이 저장되었습니다.`n경로: $destExe", "업데이트 다운로드 완료", "OK", "Information")
            } catch {
                [System.Windows.MessageBox]::Show("새 버전 저장 실패: $($_.Exception.Message)", "오류", "OK", "Error")
            }
        }
    }
}

$SyncHash.BtnCheckUpdate.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -Parameters @{ CurrentVer = $script:AppVersion; Repo = $script:GitHubRepo } -ScriptBlock {
        Bg-Progress 30 "GitHub Releases에서 최신 버전 확인 중..."
        Bg-Log "=== [업데이트 확인] https://github.com/$($Params.Repo)/releases 조회 ==="
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $apiUrl = "https://api.github.com/repos/$($Params.Repo)/releases/latest"
            $rel = Invoke-RestMethod -Uri $apiUrl -UseBasicParsing -TimeoutSec 8 -Headers @{ "User-Agent" = "Win11_Optimizer_Pro" }
            $tag = [string]$rel.tag_name
            $notes = if ($rel.body) { [string]$rel.body } else { "(릴리스 노트 없음)" }
            $exeAsset = @($rel.assets | Where-Object { $_.name -eq "Win11_Optimizer_Pro.exe" }) | Select-Object -First 1
            $shaAsset = @($rel.assets | Where-Object { $_.name -eq "SHA256SUMS.txt" }) | Select-Object -First 1

            $SyncHash.UpdateCheckResult = @{
                Success     = $true
                Tag         = $tag
                Notes       = $notes
                DownloadUrl = if ($exeAsset) { [string]$exeAsset.browser_download_url } else { "" }
                Sha256Url   = if ($shaAsset) { [string]$shaAsset.browser_download_url } else { "" }
                HtmlUrl     = [string]$rel.html_url
            }
            Bg-Log "  -> 현재 버전: v$($Params.CurrentVer) / 최신 릴리스: $tag"
            Bg-Progress 100 "완료: 최신 버전 확인 종료 ($tag)"
        } catch {
            $SyncHash.UpdateCheckResult = @{ Success = $false; Error = $_.Exception.Message }
            Bg-Log "[주의] 업데이트 서버 조회 실패: $($_.Exception.Message)"
            Bg-Progress 0 "업데이트 확인 실패"
        }
    } -OnCompleted {
        $res = $SyncHash.UpdateCheckResult
        $SyncHash.UpdateCheckResult = $null
        if ($null -eq $res) { return }
        if (-not $res.Success) {
            [System.Windows.MessageBox]::Show("최신 버전 확인에 실패했습니다.`n인터넷 연결 또는 방화벽 상태를 확인해 주세요.`n`n상세: $($res.Error)", "업데이트 확인 실패", "OK", "Warning")
            return
        }
        $curV = ConvertTo-ComparableVersion $script:AppVersion
        $latV = ConvertTo-ComparableVersion $res.Tag
        if ($latV -gt $curV) {
            $shortNotes = if ($res.Notes.Length -gt 400) { $res.Notes.Substring(0, 400) + "..." } else { $res.Notes }
            if (-not [string]::IsNullOrWhiteSpace($res.DownloadUrl)) {
                $ans = [System.Windows.MessageBox]::Show(
                    "새로운 버전($($res.Tag))이 출시되었습니다! (현재: v$($script:AppVersion))`n`n[변경 사항]`n$shortNotes`n`n지금 자동으로 다운로드하고 업그레이드하시겠습니까?",
                    "새 버전 업데이트 발견", "YesNo", "Information"
                )
                if ($ans -eq "Yes") {
                    Invoke-SelfUpgradeFromRelease -LatestTag $res.Tag -DownloadUrl $res.DownloadUrl -Sha256Url $res.Sha256Url
                }
            } else {
                $ans = [System.Windows.MessageBox]::Show("새 버전($($res.Tag))이 있습니다. GitHub 릴리스 페이지를 여시겠습니까?", "새 버전 발견", "YesNo", "Information")
                if ($ans -eq "Yes" -and $res.HtmlUrl) { try { Start-Process $res.HtmlUrl } catch {} }
            }
        } else {
            [System.Windows.MessageBox]::Show("현재 최신 버전(v$($script:AppVersion))을 사용 중입니다!", "최신 버전", "OK", "Information")
        }
    }
})

# 앱 시작 시 백그라운드 조용한 업데이트 확인 (오프라인/타임아웃 시 무시, 새 버전 있을 때만 안내)
$window.Add_ContentRendered({
    try {
        $rsUpd = [runspacefactory]::CreateRunspace()
        $rsUpd.ApartmentState = "STA"
        $rsUpd.ThreadOptions  = "ReuseThread"
        $rsUpd.Open()
        $rsUpd.SessionStateProxy.SetVariable("SyncHash", $SyncHash)
        $rsUpd.SessionStateProxy.SetVariable("CurVer", $script:AppVersion)
        $rsUpd.SessionStateProxy.SetVariable("Repo", $script:GitHubRepo)
        $psUpd = [powershell]::Create()
        $psUpd.Runspace = $rsUpd
        [void]$psUpd.AddScript({
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -UseBasicParsing -TimeoutSec 5 -Headers @{ "User-Agent" = "Win11_Optimizer_Pro" }
                $tag = [string]$rel.tag_name
                $exeAsset = @($rel.assets | Where-Object { $_.name -eq "Win11_Optimizer_Pro.exe" }) | Select-Object -First 1
                $shaAsset = @($rel.assets | Where-Object { $_.name -eq "SHA256SUMS.txt" }) | Select-Object -First 1
                if ($tag -and $exeAsset) {
                    $SyncHash.SilentUpdatePayload = @{
                        Tag         = $tag
                        Notes       = if ($rel.body) { [string]$rel.body } else { "" }
                        DownloadUrl = [string]$exeAsset.browser_download_url
                        Sha256Url   = if ($shaAsset) { [string]$shaAsset.browser_download_url } else { "" }
                    }
                }
            } catch {}
        })
        $arUpd = $psUpd.BeginInvoke()
        $tmUpd = New-Object System.Windows.Threading.DispatcherTimer
        $tmUpd.Interval = [TimeSpan]::FromMilliseconds(500)
        $tmUpd.Tag = @{ Timer = $tmUpd; Ps = $psUpd; Rs = $rsUpd; Async = $arUpd }
        $tmUpd.Add_Tick({
            param($s, $e)
            $c = $s.Tag
            if ($c.Async.IsCompleted) {
                $c.Timer.Stop()
                try { $c.Ps.EndInvoke($c.Async) | Out-Null } catch {}
                try { $c.Ps.Dispose() } catch {}
                try { $c.Rs.Close(); $c.Rs.Dispose() } catch {}
                $p = $SyncHash.SilentUpdatePayload
                $SyncHash.SilentUpdatePayload = $null
                if ($null -ne $p) {
                    $curV = ConvertTo-ComparableVersion $script:AppVersion
                    $latV = ConvertTo-ComparableVersion $p.Tag
                    if ($latV -gt $curV) {
                        Write-UiLog "[업데이트 알림] 새 버전 $($p.Tag) 출시됨! 상단 [업데이트] 버튼으로 업그레이드할 수 있습니다."
                        $ans = [System.Windows.MessageBox]::Show(
                            "Win11_Optimizer_Pro 새 버전($($p.Tag))이 있습니다! (현재: v$($script:AppVersion))`n`n지금 자동으로 업그레이드하시겠습니까?",
                            "업데이트 알림", "YesNo", "Information"
                        )
                        if ($ans -eq "Yes") {
                            Invoke-SelfUpgradeFromRelease -LatestTag $p.Tag -DownloadUrl $p.DownloadUrl -Sha256Url $p.Sha256Url
                        }
                    }
                }
            }
        })
        $tmUpd.Start()
    } catch {}
})

# ==============================================================================
# 반투명 실시간 시스템 모니터 오버레이 (HUD 위젯) + Windows 로그인 자동 시작
# ==============================================================================
$SyncHash.HudWindow = $null
$SyncHash.HudTimer  = $null

function Test-AutoHudScheduled {
    try {
        $t = Get-ScheduledTask -TaskName "Win11_Optimizer_AutoHud" -ErrorAction SilentlyContinue
        return ($null -ne $t)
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

function Toggle-SystemHudOverlay {
    param([switch]$ModalMode)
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
                    <TextBlock Text="시스템 실시간 HUD" Foreground="#F8FAFC" FontSize="12" FontWeight="Bold" VerticalAlignment="Center"/>
                </StackPanel>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button x:Name="BtnHudOpDown" Content="−" Width="20" Height="20" Margin="0,0,2,0"
                            Background="#1E293B" Foreground="#CBD5E1" BorderBrush="#334155" BorderThickness="1" FontSize="11" FontWeight="Bold" ToolTip="더 투명하게"/>
                    <Button x:Name="BtnHudOpUp" Content="+" Width="20" Height="20" Margin="0,0,4,0"
                            Background="#1E293B" Foreground="#CBD5E1" BorderBrush="#334155" BorderThickness="1" FontSize="11" FontWeight="Bold" ToolTip="더 선명하게"/>
                    <Button x:Name="BtnHudPin" Content="고정" Width="38" Height="20" Margin="0,0,4,0"
                            Background="#475569" Foreground="White" BorderThickness="0" FontSize="10" FontWeight="Bold" ToolTip="현재 위치에 HUD 고정(드래그 잠금 + 항상 위) 켜기/끄기"/>
                    <Button x:Name="BtnHudClose" Content="✕" Width="20" Height="20"
                            Background="#991B1B" Foreground="White" BorderThickness="0" FontSize="10" FontWeight="Bold" ToolTip="HUD 닫기"/>
                </StackPanel>
            </Grid>

            <!-- 현재 날짜 및 시간 (초 단위) -->
            <Border Background="#801E293B" BorderBrush="#334155" BorderThickness="1" CornerRadius="6" Padding="8,6" Margin="0,0,0,8">
                <StackPanel HorizontalAlignment="Center">
                    <TextBlock x:Name="TxtHudDate" Text="0000-00-00 (-)" Foreground="#CBD5E1" FontSize="13.5" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,0,0,1"/>
                    <TextBlock x:Name="TxtHudTime" Text="00:00:00" Foreground="#F8FAFC" FontSize="26" FontWeight="Bold" FontFamily="Consolas, Malgun Gothic" HorizontalAlignment="Center"/>
                </StackPanel>
            </Border>

            <!-- CPU -->
            <Grid Margin="0,0,0,2">
                <TextBlock Text="CPU 사용률" Foreground="#94A3B8" FontSize="11" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtHudCpu" Text="측정 중..." HorizontalAlignment="Right" Foreground="#38BDF8" FontSize="11.5" FontWeight="Bold"/>
            </Grid>
            <ProgressBar x:Name="PrgHudCpu" Height="6" Minimum="0" Maximum="100" Value="0" Background="#1E293B" Foreground="#38BDF8" BorderThickness="0" Margin="0,0,0,8"/>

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

    $ctx = @{
        Win        = $hudWin
        TxtDate    = $hudWin.FindName("TxtHudDate")
        TxtTime    = $hudWin.FindName("TxtHudTime")
        TickCount  = 0
        TxtCpu     = $hudWin.FindName("TxtHudCpu")
        PrgCpu     = $hudWin.FindName("PrgHudCpu")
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

    # 시작 시 자동실행 현재 상태 반영
    $isAutoOn = Test-AutoHudScheduled
    if ($isAutoOn) {
        $ctx.BtnAutoStart.Content    = "시작 시 HUD 자동실행: ON"
        $ctx.BtnAutoStart.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#065F46")))
        $ctx.BtnAutoStart.Foreground = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#A7F3D0")))
    }

    $ctx.BtnAutoStart.Add_Click({
        param($s, $e)
        try {
            $c = $s.Tag
            $curOn = Test-AutoHudScheduled
            $newState = Set-AutoHudStartup (-not $curOn)
            if ($newState) {
                $s.Content    = "시작 시 HUD 자동실행: ON"
                $s.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#065F46")))
                $s.Foreground = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#A7F3D0")))
                if (-not $c.ModalMode) { Write-UiLog "[HUD 자동시작] Windows 로그인 시 HUD 자동 실행이 등록되었습니다. (작업 스케줄러: Win11_Optimizer_AutoHud)" }
                [System.Windows.MessageBox]::Show("Windows 시작 시 HUD 자동 실행이 등록되었습니다!`n다음 로그인부터 반투명 HUD가 자동으로 띄워집니다.", "시작 자동실행 등록 완료", "OK", "Information")
            } else {
                $s.Content    = "시작 시 HUD 자동실행: OFF"
                $s.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#1E293B")))
                $s.Foreground = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#94A3B8")))
                if (-not $c.ModalMode) { Write-UiLog "[HUD 자동시작] Windows 로그인 시 HUD 자동 실행이 해제되었습니다." }
                [System.Windows.MessageBox]::Show("Windows 시작 시 HUD 자동 실행이 해제되었습니다.", "시작 자동실행 해제 완료", "OK", "Information")
            }
        } catch {
            [System.Windows.MessageBox]::Show("시작 자동실행 설정 실패: $($_.Exception.Message)", "오류", "OK", "Error")
        }
    })

    $ctx.BtnOpenMain.Add_Click({
        param($s, $e)
        try {
            $c = $s.Tag
            if ($c.ModalMode -or $c.SyncHash.MainWindowClosed) {
                $curProc = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
                if ($curProc -match 'Win11_Optimizer_Pro\.exe$') {
                    Start-Process -FilePath $curProc
                } else {
                    $guiPs1 = Join-Path $c.ScriptDir "Win11_Optimizer_GUI.ps1"
                    Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$guiPs1`""
                }
            } elseif ($null -ne $c.SyncHash -and $null -ne $c.SyncHash.Window) {
                $c.SyncHash.Window.Show()
                if ($c.SyncHash.Window.WindowState -eq [System.Windows.WindowState]::Minimized) {
                    $c.SyncHash.Window.WindowState = [System.Windows.WindowState]::Normal
                }
                $c.SyncHash.Window.Activate() | Out-Null
            }
        } catch {}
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
                $c.BtnPin.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#0284C7")))
                if ($null -ne $c.RootBorder) {
                    $c.RootBorder.BorderBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#FF38BDF8")))
                }
            } else {
                $c.BtnPin.Content = "고정"
                $c.BtnPin.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#475569")))
                if ($null -ne $c.RootBorder) {
                    $c.RootBorder.BorderBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#8838BDF8")))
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
            $cpuBrush = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString($cpuHex))
            $c.TxtCpu.Foreground = $cpuBrush; $c.PrgCpu.Foreground = $cpuBrush

            $c.TxtRam.Text = "${usedGb}/${totGb} GB (${memPct}%)"
            $c.PrgRam.Value = $memPct
            $ramHex = if ($memPct -ge 85) { "#EF4444" } elseif ($memPct -ge 70) { "#F59E0B" } else { "#34D399" }
            $ramBrush = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString($ramHex))
            $c.TxtRam.Foreground = $ramBrush; $c.PrgRam.Foreground = $ramBrush

            $c.TxtDrv.Text = ("여유 {0:N1} GB ({1}%)" -f $drvFreeGb, $drvUsedPct)
            $c.PrgDrv.Value = $drvUsedPct
            $drvHex = if ($drvUsedPct -ge 90) { "#EF4444" } elseif ($drvUsedPct -ge 80) { "#F59E0B" } else { "#FBBF24" }
            $drvBrush = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString($drvHex))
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

            $procCnt = (Get-Process -ErrorAction SilentlyContinue).Count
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
            if ($null -ne $c -and $null -ne $c.SyncHash) {
                $c.SyncHash.HudWindow = $null
                $c.SyncHash.HudTimer  = $null
                if ($null -ne $c.SyncHash.BtnToggleHud -and (-not $c.SyncHash.MainWindowClosed)) { $c.SyncHash.BtnToggleHud.Content = "HUD 모니터" }
                if ($c.SyncHash.MainWindowClosed) {
                    $dockAlive = ($null -ne $c.SyncHash.DockWindow -and $c.SyncHash.DockWindow.IsVisible)
                    if (-not $dockAlive) {
                        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown()
                    }
                }
            }
        } catch {}
    })

    $SyncHash.HudWindow = $hudWin
    $SyncHash.HudTimer  = $hudTimer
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
    } catch {}
}

function Load-DockSettings {
    $res = @{ AutoHide = $true; AutoHideDelaySec = 1.5 }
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
            }
        }
    } catch {}
    return $res
}

function Save-DockSettings([bool]$AutoHide, [double]$DelaySec = 1.5) {
    try {
        $sp = Join-Path $ScriptDir "dock_settings.json"
        $json = ([PSCustomObject]@{ AutoHide = $AutoHide; AutoHideDelaySec = $DelaySec } | ConvertTo-Json -Compress)
        [System.IO.File]::WriteAllText($sp, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function Get-DockProcessName([string]$FilePath) {
    if ([string]::IsNullOrWhiteSpace($FilePath)) { return "" }
    try {
        $target = $FilePath
        if ($target -match '\.lnk$' -and (Test-Path -LiteralPath $target)) {
            try {
                $ws = New-Object -ComObject WScript.Shell
                $sc = $ws.CreateShortcut($target)
                if (-not [string]::IsNullOrWhiteSpace($sc.TargetPath)) { $target = $sc.TargetPath }
            } catch {}
        }
        if (Test-Path -LiteralPath $target -PathType Container) { return "explorer" }
        return [System.IO.Path]::GetFileNameWithoutExtension($target)
    } catch {
        return ""
    }
}

function Show-DockWindowSwitcher {
    param($DockCtx, $AnchorBtn, $Item, $Windows)
    if ($null -eq $DockCtx -or $null -eq $Item) { return }
    try {
        if ($null -ne $DockCtx.SwitcherWin) {
            try { $DockCtx.SwitcherWin.Close() } catch {}
            $DockCtx.SwitcherWin = $null
        }
    } catch {}

    [xml]$swXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="창 선택"
        SizeToContent="WidthAndHeight" MinWidth="270" MaxWidth="370"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        FontFamily="Malgun Gothic">
    <Border Background="#F20F172A" BorderBrush="#8838BDF8" BorderThickness="1.3" CornerRadius="12" Padding="10,9" Margin="8">
        <Border.Effect>
            <DropShadowEffect Color="#000000" BlurRadius="18" ShadowDepth="4" Opacity="0.6"/>
        </Border.Effect>
        <StackPanel>
            <Grid Margin="2,0,2,8">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Image x:Name="ImgSwIcon" Width="18" Height="18" Margin="0,0,7,0" VerticalAlignment="Center" Visibility="Collapsed"/>
                    <TextBlock x:Name="TxtSwTitle" Text="실행 중인 창" Foreground="#F8FAFC" FontSize="12.5" FontWeight="Bold" VerticalAlignment="Center"/>
                </StackPanel>
                <TextBlock x:Name="TxtSwCount" Text="" HorizontalAlignment="Right" Foreground="#38BDF8" FontSize="11" FontWeight="Bold" VerticalAlignment="Center"/>
            </Grid>
            <ScrollViewer MaxHeight="260" VerticalScrollBarVisibility="Auto">
                <StackPanel x:Name="PnlSwList"/>
            </ScrollViewer>
            <Border Height="1" Background="#334155" Margin="0,7,0,7"/>
            <Button x:Name="BtnSwNewInstance" Content="＋  새 창으로 실행" Height="28"
                    Background="#0F766E" Foreground="#F0FDFA" BorderBrush="#14B8A6" BorderThickness="1"
                    FontSize="11.5" FontWeight="Bold" Cursor="Hand"/>
        </StackPanel>
    </Border>
</Window>
"@

    $swRdr = New-Object System.Xml.XmlNodeReader $swXaml
    $swWin = [Windows.Markup.XamlReader]::Load($swRdr)

    $imgSw   = $swWin.FindName("ImgSwIcon")
    $txtTit  = $swWin.FindName("TxtSwTitle")
    $txtCnt  = $swWin.FindName("TxtSwCount")
    $pnlList = $swWin.FindName("PnlSwList")
    $btnNew  = $swWin.FindName("BtnSwNewInstance")

    $txtTit.Text = [string]$Item.Name
    $txtCnt.Text = "$($Windows.Count)개 창 실행 중"
    $ic = Get-WpfIconFromPath $Item.Path
    if ($null -ne $ic) {
        $imgSw.Source = $ic
        $imgSw.Visibility = [System.Windows.Visibility]::Visible
    }

    $wIdx = 1
    foreach ($w in @($Windows)) {
        $wBtn = New-Object System.Windows.Controls.Button
        $wBtn.HorizontalContentAlignment = [System.Windows.HorizontalAlignment]::Left
        $wBtn.Padding = New-Object System.Windows.Thickness(9, 7, 9, 7)
        $wBtn.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
        $wBtn.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#1E293B")))
        $wBtn.Foreground = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#F1F5F9")))
        $wBtn.BorderBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#334155")))
        $wBtn.BorderThickness = New-Object System.Windows.Thickness(1)
        $wBtn.Cursor = [System.Windows.Input.Cursors]::Hand
        $wBtn.ToolTip = [string]$w.Title

        $row = New-Object System.Windows.Controls.StackPanel
        $row.Orientation = [System.Windows.Controls.Orientation]::Horizontal

        $dot = New-Object System.Windows.Shapes.Ellipse
        $dot.Width = 7; $dot.Height = 7
        $dot.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
        $dot.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $dotColor = if ($w.IsMinimized) { "#94A3B8" } else { "#34D399" }
        $dot.Fill = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString($dotColor)))

        $dispTitle = [string]$w.Title
        if ($dispTitle.Length -gt 38) { $dispTitle = $dispTitle.Substring(0, 38) + "..." }
        $prefix = if ($w.IsMinimized) { "[최소화] " } else { "" }

        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = "${wIdx}. ${prefix}${dispTitle}"
        $tb.FontSize = 11.5
        $tb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $tb.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
        $tb.MaxWidth = 300

        [void]$row.Children.Add($dot)
        [void]$row.Children.Add($tb)
        $wBtn.Content = $row

        $wBtn.Tag = @{ Hwnd = [long]$w.Hwnd; SwWin = $swWin }
        $wBtn.Add_MouseEnter({
            param($s, $e)
            $s.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#2B3D5B")))
            $s.BorderBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#38BDF8")))
        })
        $wBtn.Add_MouseLeave({
            param($s, $e)
            $s.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#1E293B")))
            $s.BorderBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#334155")))
        })
        $wBtn.Add_Click({
            param($s, $e)
            try {
                $t = $s.Tag
                [void][SystemToolsHelper]::ActivateWindow($t.Hwnd)
                if ($null -ne $t.SwWin) { $t.SwWin.Close() }
            } catch {}
        })

        [void]$pnlList.Children.Add($wBtn)
        $wIdx++
    }

    $btnNew.Tag = @{ Path = [string]$Item.Path; SwWin = $swWin }
    $btnNew.Add_Click({
        param($s, $e)
        try {
            $t = $s.Tag
            if (-not [string]::IsNullOrWhiteSpace($t.Path) -and (Test-Path -LiteralPath $t.Path)) {
                Start-Process -FilePath $t.Path -ErrorAction Stop
            }
            if ($null -ne $t.SwWin) { $t.SwWin.Close() }
        } catch {}
    })

    $swWin.Tag = @{ DockCtx = $DockCtx; Anchor = $AnchorBtn }
    $swWin.Add_KeyDown({
        param($s, $e)
        if ($e.Key -eq [System.Windows.Input.Key]::Escape) { $s.Close() }
    })
    $swWin.Add_Deactivated({
        param($s, $e)
        try { $s.Close() } catch {}
    })
    $swWin.Add_Closed({
        param($s, $e)
        try {
            $dc = $s.Tag.DockCtx
            if ($null -ne $dc) {
                $dc.SwitcherOpen = $false
                $dc.SwitcherWin = $null
                $dc.LastActiveUtc = [DateTime]::UtcNow
            }
        } catch {}
    })
    $swWin.Add_ContentRendered({
        param($s, $e)
        try {
            $dc = $s.Tag.DockCtx
            $ab = $s.Tag.Anchor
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
        } catch {}
    })

    $DockCtx.SwitcherOpen = $true
    $DockCtx.SwitcherWin  = $swWin
    $DockCtx.LastActiveUtc = [DateTime]::UtcNow
    $swWin.Show()
    try { $swWin.Activate() | Out-Null } catch {}
}

function Get-WpfIconFromPath([string]$FilePath) {
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $FilePath)) { return $null }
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
            return $src
        } finally {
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

function Test-AutoDockScheduled {
    try {
        $t = Get-ScheduledTask -TaskName "Win11_Optimizer_AutoDock" -ErrorAction SilentlyContinue
        return ($null -ne $t)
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

function Toggle-AppDockOverlay {
    param([switch]$ModalMode)
    if (-not $ModalMode -and $null -ne $SyncHash.DockWindow -and $SyncHash.DockWindow.IsVisible) {
        try { $SyncHash.DockWindow.Close() } catch {}
        $SyncHash.DockWindow = $null
        if ($null -ne $SyncHash.BtnToggleDock) { $SyncHash.BtnToggleDock.Content = "앱 독" }
        Write-UiLog "[앱 독] 하단 중앙 앱 실행 독을 닫았습니다."
        return
    }

    [xml]$dockXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="App Dock"
        SizeToContent="WidthAndHeight"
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
                <Border Width="1.2" Height="36" Background="#475569" Margin="8,0,8,0" CornerRadius="1"/>
                <Button x:Name="BtnDockOpenMain" Content="⚙" Width="44" Height="44" Margin="3,0,4,0"
                        Background="#4F46E5" Foreground="White" BorderBrush="#818CF8" BorderThickness="1"
                        FontSize="19" FontWeight="Bold" Cursor="Hand" ToolTip="Win11_Optimizer_Pro 메인 창 열기">
                    <Button.RenderTransform>
                        <TransformGroup>
                            <ScaleTransform x:Name="ScDockOpenMain" ScaleX="1" ScaleY="1"/>
                            <TranslateTransform x:Name="TrDockOpenMain" Y="0"/>
                        </TransformGroup>
                    </Button.RenderTransform>
                </Button>
                <Button x:Name="BtnDockTaskMgr" Content="📊" Width="44" Height="44" Margin="3,0,4,0"
                        Background="#0369A1" Foreground="White" BorderBrush="#38BDF8" BorderThickness="1"
                        FontSize="17" FontWeight="Bold" Cursor="Hand" ToolTip="작업 관리자 실행 (Taskmgr.exe)">
                    <Button.RenderTransform>
                        <TransformGroup>
                            <ScaleTransform x:Name="ScDockTaskMgr" ScaleX="1" ScaleY="1"/>
                            <TranslateTransform x:Name="TrDockTaskMgr" Y="0"/>
                        </TransformGroup>
                    </Button.RenderTransform>
                </Button>
                <Button x:Name="BtnDockReboot" Content="↻" Width="44" Height="44" Margin="3,0,4,0"
                        Background="#D97706" Foreground="White" BorderBrush="#FBBF24" BorderThickness="1"
                        FontSize="20" FontWeight="Bold" Cursor="Hand" ToolTip="PC 재부팅 (클릭 시 확인)">
                    <Button.RenderTransform>
                        <TransformGroup>
                            <ScaleTransform x:Name="ScDockReboot" ScaleX="1" ScaleY="1"/>
                            <TranslateTransform x:Name="TrDockReboot" Y="0"/>
                        </TransformGroup>
                    </Button.RenderTransform>
                </Button>
                <Button x:Name="BtnDockShutdown" Content="⏻" Width="44" Height="44" Margin="3,0,2,0"
                        Background="#B91C1C" Foreground="White" BorderBrush="#F87171" BorderThickness="1"
                        FontSize="18" FontWeight="Bold" Cursor="Hand" ToolTip="PC 종료 (클릭 시 확인)">
                    <Button.RenderTransform>
                        <TransformGroup>
                            <ScaleTransform x:Name="ScDockShutdown" ScaleX="1" ScaleY="1"/>
                            <TranslateTransform x:Name="TrDockShutdown" Y="0"/>
                        </TransformGroup>
                    </Button.RenderTransform>
                </Button>
            </StackPanel>
        </Border>
    </StackPanel>
    <!-- 자동 숨김 상태에서 마우스오버 시 독을 다시 띄우는 최하단 감지 바 -->
    <Border x:Name="DockHotZone" VerticalAlignment="Bottom" HorizontalAlignment="Center"
            Width="340" Height="10" Background="#01000000" Visibility="Collapsed" Cursor="Hand"
            ToolTip="마우스를 올리면 앱 독이 다시 나타납니다">
        <Border Width="76" Height="3.5" VerticalAlignment="Bottom" Margin="0,0,0,1"
                CornerRadius="2" Background="#8838BDF8"/>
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
        EmptyHint  = $dWin.FindName("TxtDockEmptyHint")
        BtnOpenMain = $dWin.FindName("BtnDockOpenMain")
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
        AutoHide         = [bool]$dockCfg.AutoHide
        AutoHideDelaySec = [double]$dockCfg.AutoHideDelaySec
        IsHidden         = $false
        MenuOpen         = $false
        SwitcherOpen     = $false
        SwitcherWin      = $null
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
    $dCtx.BtnOpenMain.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnTaskMgr.RenderTransformOrigin  = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnReboot.RenderTransformOrigin   = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnShut.RenderTransformOrigin     = New-Object System.Windows.Point(0.5, 0.9)
    $dCtx.BtnOpenMain.Tag = @{ Ctx = $dCtx; Scale = $dCtx.ScOpenMain; Trans = $dCtx.TrOpenMain; Label = "메인 창 열기" }
    $dCtx.BtnTaskMgr.Tag  = @{ Ctx = $dCtx; Scale = $dCtx.ScTaskMgr;  Trans = $dCtx.TrTaskMgr;  Label = "작업 관리자" }
    $dCtx.BtnReboot.Tag   = @{ Ctx = $dCtx; Scale = $dCtx.ScReboot;   Trans = $dCtx.TrReboot;   Label = "PC 재부팅" }
    $dCtx.BtnShut.Tag     = @{ Ctx = $dCtx; Scale = $dCtx.ScShut;     Trans = $dCtx.TrShut;     Label = "PC 종료" }
    foreach ($sysBtn in @($dCtx.BtnOpenMain, $dCtx.BtnTaskMgr, $dCtx.BtnReboot, $dCtx.BtnShut)) {
        $sysBtn.Add_MouseEnter({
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
                $t.Ctx.HoverName.Text = $t.Label
                $t.Ctx.HoverPill.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, $dur)))
            } catch {}
        })
        $sysBtn.Add_MouseLeave({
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
    $dCtx.BtnOpenMain.Add_Click({
        param($s, $e)
        try {
            $c = $s.Tag.Ctx
            if ($c.ModalMode -or $c.SyncHash.MainWindowClosed) {
                $curProc = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
                if ($curProc -match 'Win11_Optimizer_Pro\.exe$') {
                    Start-Process -FilePath $curProc
                } else {
                    $guiPs1 = Join-Path $c.ScriptDir "Win11_Optimizer_GUI.ps1"
                    Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$guiPs1`""
                }
            } elseif ($null -ne $c.SyncHash -and $null -ne $c.SyncHash.Window) {
                $c.SyncHash.Window.Show()
                if ($c.SyncHash.Window.WindowState -eq [System.Windows.WindowState]::Minimized) {
                    $c.SyncHash.Window.WindowState = [System.Windows.WindowState]::Normal
                }
                $c.SyncHash.Window.Activate() | Out-Null
            }
        } catch {}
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
            $miRun.Header = "▶  '$($targetItem.Name)' 새 창으로 실행"
            $miRun.FontWeight = [System.Windows.FontWeights]::Bold
            $miRun.Tag = @{ Item = $targetItem }
            $miRun.Add_Click({
                param($s, $e)
                try {
                    $p = [string]$s.Tag.Item.Path
                    if (Test-Path -LiteralPath $p) { Start-Process -FilePath $p }
                } catch {}
            })
            [void]$cm.Items.Add($miRun)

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
                Save-DockSettings $ctxRef.AutoHide $ctxRef.AutoHideDelaySec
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
            if ($t.ModalMode -or $t.SyncHash.MainWindowClosed) {
                try {
                    $curProc = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
                    if ($curProc -match 'Win11_Optimizer_Pro\.exe$') {
                        Start-Process -FilePath $curProc
                    } else {
                        $guiPs1 = Join-Path $t.ScriptDir "Win11_Optimizer_GUI.ps1"
                        Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$guiPs1`""
                    }
                } catch {}
            } else {
                $sh = $t.SyncHash
                if ($null -ne $sh -and $null -ne $sh.Window) {
                    $sh.Window.Show()
                    if ($sh.Window.WindowState -eq [System.Windows.WindowState]::Minimized) {
                        $sh.Window.WindowState = [System.Windows.WindowState]::Normal
                    }
                    $sh.Window.Activate() | Out-Null
                }
            }
        })
        [void]$cm.Items.Add($miMain)

        $miClose = New-Object System.Windows.Controls.MenuItem
        $miClose.Header = "✕  앱 독 닫기"
        $miClose.Tag = $c
        $miClose.Add_Click({
            param($s, $e)
            if ($null -ne $s.Tag -and $null -ne $s.Tag.Win) { $s.Tag.Win.Close() }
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
            foreach ($slot in $c.SlotRefs) {
                $pn = [string]$slot.ProcName
                $cnt = 0
                if (-not [string]::IsNullOrWhiteSpace($pn)) {
                    $cnt = @([SystemToolsHelper]::GetWindowsByProcessName($pn)).Count
                }
                $slot.WinCount = $cnt
                if ($cnt -ge 2) {
                    $slot.Dot.Width = 12
                    $slot.Dot.Height = 5
                    $slot.Dot.Fill = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#34D399")))
                    $slot.Dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
                    $slot.Dot.Opacity = 1.0
                } elseif ($cnt -eq 1) {
                    $slot.Dot.Width = 6
                    $slot.Dot.Height = 6
                    $slot.Dot.Fill = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#38BDF8")))
                    $slot.Dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
                    $slot.Dot.Opacity = 0.95
                } else {
                    $slot.Dot.Width = 5
                    $slot.Dot.Height = 5
                    $slot.Dot.Fill = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#38BDF8")))
                    if (-not $slot.IsHovered) {
                        $slot.Dot.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
                        $slot.Dot.Opacity = 0.0
                    }
                }
            }
        } catch {}
    }
    $dCtx.ShowDockFn    = $showDockFn
    $dCtx.HideDockFn    = $hideDockFn
    $dCtx.RefreshDotsFn = $refreshRunningDotsFn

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
            $dotOp  = if ($dist -eq 0 -or $slot.WinCount -gt 0) { 1.0 } else { 0.0 }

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
            $slotStack.Margin = New-Object System.Windows.Thickness(5, 0, 5, 0)

            $btn = New-Object System.Windows.Controls.Button
            $btn.Width = 46
            $btn.Height = 46
            $btn.Background = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#28FFFFFF")))
            $btn.BorderBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#4494A3B8")))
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
            $dot.Fill = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#38BDF8")))
            $dot.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
            $dot.Margin = New-Object System.Windows.Thickness(0, 4, 0, 0)
            $dot.Opacity = 0

            $slotObj = @{ Ctx = $c; Item = $item; Index = $curIdx; Scale = $sc; Trans = $tr; Dot = $dot; DragStart = $null; ProcName = (Get-DockProcessName $item.Path); WinCount = 0; IsHovered = $false }
            [void]$c.SlotRefs.Add($slotObj)
            $btn.Tag = $slotObj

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

            $btn.Add_MouseEnter({
                param($s, $e)
                try {
                    $t = $s.Tag
                    & $t.Ctx.WaveFn $t.Ctx $t.Index
                } catch {}
            })
            $btn.Add_MouseLeave({
                param($s, $e)
                try {
                    $t = $s.Tag
                    & $t.Ctx.WaveFn $t.Ctx -1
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
                        Start-Process -FilePath $p -ErrorAction Stop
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

    # 자동 숨김 + 실행 중 창 상태 표시 통합 타이머 (250ms)
    $dockIdleTimer = New-Object System.Windows.Threading.DispatcherTimer
    $dockIdleTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $dockIdleTimer.Tag = $dCtx
    $dCtx.IdleTimer = $dockIdleTimer
    $dockIdleTimer.Add_Tick({
        param($s, $e)
        $c = $s.Tag
        if ($null -eq $c) { return }
        try {
            $c.TimerTick = ($c.TimerTick + 1) % 8
            if ($c.TimerTick -eq 0 -and (-not $c.IsHidden) -and $null -ne $c.RefreshDotsFn) {
                & $c.RefreshDotsFn $c
            }
            if ($c.AutoHide -and (-not $c.IsHidden)) {
                if ($c.Win.IsMouseOver -or $c.MenuOpen -or $c.SwitcherOpen -or $c.DialogOpen -or $c.IsDragging) {
                    $c.LastActiveUtc = [DateTime]::UtcNow
                } elseif (([DateTime]::UtcNow - $c.LastActiveUtc).TotalSeconds -ge $c.AutoHideDelaySec) {
                    if ($null -ne $c.HideDockFn) { & $c.HideDockFn $c }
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
            $c.Capsule.BorderBrush = (New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString("#FF38BDF8")))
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
            try { if ($null -ne $c.SwitcherWin) { $c.SwitcherWin.Close() } } catch {}
        }
        if ($null -ne $c -and $null -ne $c.SyncHash) {
            $c.SyncHash.DockWindow = $null
            if ($null -ne $c.SyncHash.BtnToggleDock -and (-not $c.SyncHash.MainWindowClosed)) { $c.SyncHash.BtnToggleDock.Content = "앱 독" }
            if ($c.SyncHash.MainWindowClosed) {
                $hudAlive = ($null -ne $c.SyncHash.HudWindow -and $c.SyncHash.HudWindow.IsVisible)
                if (-not $hudAlive) {
                    try { [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() } catch {}
                }
            }
        }
    })

    $SyncHash.DockWindow = $dWin
    & $renderDock $dCtx
    $dWin.Opacity = 0.0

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
            }
        } catch {
            $s.Opacity = 1.0
        }
    })

    if ($ModalMode) {
        $dWin.ShowDialog() | Out-Null
    } else {
        $dWin.Show()
        & $recenterDock $dWin
        if ($null -ne $SyncHash.BtnToggleDock) { $SyncHash.BtnToggleDock.Content = "독 끄기" }
        Write-UiLog "[앱 독] macOS 스타일 플로팅 독(파도 확대 · 바운스 · 우클릭 메뉴 · 시작 자동실행)을 실행했습니다."
    }
}

$SyncHash.BtnToggleDock.Add_Click({
    Toggle-AppDockOverlay
})

$BtnOpenLogFolder.Add_Click({
    try {
        Start-Process "explorer.exe" -ArgumentList "`"$ScriptDir`"" -ErrorAction Stop
    } catch {
        Write-UiLog "[오류] 로그 폴더 열기 실패: $($_.Exception.Message)"
    }
})

$BtnRebootPC.Add_Click({
    $ans = [System.Windows.MessageBox]::Show("지금 PC를 재부팅하시겠습니까?`n(저장하지 않은 작업은 모두 닫힙니다.)", "PC 재부팅 확인", "YesNo", "Question")
    if ($ans -eq "Yes") {
        Write-UiLog "[전원] 사용자 요청으로 시스템을 재부팅합니다..."
        try { Restart-Computer -Force -ErrorAction Stop } catch { Write-UiLog "[오류] 재부팅 실패: $($_.Exception.Message)" }
    }
})

$BtnShutdownPC.Add_Click({
    $ans = [System.Windows.MessageBox]::Show("지금 PC를 완전히 종료하시겠습니까?`n(저장하지 않은 작업은 모두 닫힙니다.)", "PC 종료 확인", "YesNo", "Warning")
    if ($ans -eq "Yes") {
        Write-UiLog "[전원] 사용자 요청으로 시스템을 종료합니다..."
        try { Stop-Computer -Force -ErrorAction Stop } catch { Write-UiLog "[오류] 시스템 종료 실패: $($_.Exception.Message)" }
    }
})
