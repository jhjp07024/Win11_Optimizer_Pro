# GUI 창 실행 (-HudOnly / -DockOnly 인자 전달 시 해당 위젯만 독립 프로세스로 실행)
# 일반 실행 시 Show() + Dispatcher::Run()을 사용해 트레이 숨기기($window.Hide())에서도 프로세스가 유지되도록 함
$cliArgs       = @([Environment]::GetCommandLineArgs())
$isHudOnlyMode  = @($cliArgs | Where-Object { $_ -match '^[-/]HudOnly$' }).Count -gt 0
$isDockOnlyMode = @($cliArgs | Where-Object { $_ -match '^[-/]DockOnly$' }).Count -gt 0

if ($isHudOnlyMode -and $isDockOnlyMode) {
    Toggle-SystemHudOverlay | Out-Null
    Toggle-AppDockOverlay | Out-Null
    $checkBothClosed = {
        $hAlive = ($null -ne $SyncHash.HudWindow  -and $SyncHash.HudWindow.IsVisible)
        $dAlive = ($null -ne $SyncHash.DockWindow -and $SyncHash.DockWindow.IsVisible)
        if (-not $hAlive -and -not $dAlive) {
            try { [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() } catch {}
        }
    }
    if ($null -ne $SyncHash.HudWindow)  { $SyncHash.HudWindow.Add_Closed($checkBothClosed) }
    if ($null -ne $SyncHash.DockWindow) { $SyncHash.DockWindow.Add_Closed($checkBothClosed) }
    [System.Windows.Threading.Dispatcher]::Run()
} elseif ($isHudOnlyMode) {
    Toggle-SystemHudOverlay -ModalMode | Out-Null
} elseif ($isDockOnlyMode) {
    Toggle-AppDockOverlay -ModalMode | Out-Null
} else {
    $window.Show()
    [System.Windows.Threading.Dispatcher]::Run()
}
