# GUI 창 실행 (-HudOnly 인자 전달 시 반투명 HUD 위젯만 단독 실행)
# 일반 실행 시 Show() + Dispatcher::Run()을 사용해 트레이 숨기기($window.Hide())에서도 프로세스가 유지되도록 함
$isHudOnlyMode = @([Environment]::GetCommandLineArgs() | Where-Object { $_ -match '^[-/]HudOnly$' }).Count -gt 0
if ($isHudOnlyMode) {
    Toggle-SystemHudOverlay -ModalMode | Out-Null
} else {
    $window.Show()
    [System.Windows.Threading.Dispatcher]::Run()
}
