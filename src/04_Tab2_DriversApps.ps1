# ==============================================================================
# 모듈 04: 탭 2 — 하드웨어 감지 · 드라이버 · 필수 앱(apps.json) · AMD 60fps
# ==============================================================================
# 하드웨어 사양 감지 (비동기 백그라운드 조회 — 초기 실행 500~900ms 블로킹 제거)
$script:cpuName   = "감지 중..."
$script:boardName = "감지 중..."
$script:gpuNames  = "감지 중..."
$TxtHardwareInfo.Text = "CPU: 감지 중...`nGPU: 감지 중..."

function Start-AsyncHardwareDetect {
    try {
        $hwBox = [hashtable]::Synchronized(@{ Done = $false; Cpu = "알 수 없음"; Board = "알 수 없음"; Gpu = "기본 디스플레이 어댑터" })
        $psHw = [PowerShell]::Create()
        $null = $psHw.AddScript({
            param($box)
            try {
                $cpuObj   = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
                $boardObj = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue | Select-Object -First 1
                $gpuObjs  = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch "Microsoft Basic Display" }
                if ($cpuObj -and $cpuObj.Name) { $box.Cpu = $cpuObj.Name.Trim() }
                if ($boardObj) {
                    $bn = "$($boardObj.Manufacturer) $($boardObj.Product)".Trim()
                    if (-not [string]::IsNullOrWhiteSpace($bn)) { $box.Board = $bn }
                }
                if ($gpuObjs) { $box.Gpu = ($gpuObjs.Name -join " / ") }
            } catch {} finally {
                $box.Done = $true
            }
        }).AddArgument($hwBox)
        $hAsync = $psHw.BeginInvoke()

        $tmHw = New-Object System.Windows.Threading.DispatcherTimer
        $tmHw.Interval = [TimeSpan]::FromMilliseconds(150)
        $tmHw.Tag = @{ Box = $hwBox; Ps = $psHw; Handle = $hAsync; Txt = $TxtHardwareInfo }
        $tmHw.Add_Tick({
            param($s, $e)
            $t = $s.Tag
            if ($t.Box.Done -or $t.Handle.IsCompleted) {
                $s.Stop()
                try { $t.Ps.EndInvoke($t.Handle) | Out-Null } catch {}
                try { $t.Ps.Dispose() } catch {}
                $script:cpuName   = $t.Box.Cpu
                $script:boardName = $t.Box.Board
                $script:gpuNames  = $t.Box.Gpu
                if ($null -ne $t.Txt) { $t.Txt.Text = "CPU: $($script:cpuName)`nGPU: $($script:gpuNames)" }
                Write-UiLog "하드웨어 감지 -> CPU: $($script:cpuName) | 보드: $($script:boardName) | GPU: $($script:gpuNames)"
            }
        })
        $tmHw.Start()
    } catch {}
}


# 6. 필수 앱 동적 목록 로딩 & 설치 상태 스캔
$script:AppCheckboxes = @()
$script:DefaultAppList = @(
    @{ Id = "Google.Chrome"; Name = "Google Chrome (구글 크롬 브라우저)"; Checked = $true; CheckPath = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe" },
    @{ Id = "Naver.Whale"; Name = "Naver Whale (네이버 웨일 브라우저)"; Checked = $false; CheckPath = "$env:ProgramFiles\Naver\Naver Whale\Application\whale.exe" },
    @{ Id = "Bandisoft.Bandizip"; Name = "Bandizip (반디집 - 공식 무인 설치)"; Checked = $true; CheckPath = "$env:ProgramFiles\Bandizip\Bandizip.exe" },
    @{ Id = "7zip.7zip"; Name = "7-Zip (오픈소스 압축 유틸리티)"; Checked = $true; CheckPath = "$env:ProgramFiles\7-Zip\7zFM.exe" },
    @{ Id = "Daum.PotPlayer"; Name = "PotPlayer (카카오 팟플레이어)"; Checked = $true; CheckPath = "$env:ProgramFiles\DAUM\PotPlayer\PotPlayerMini64.exe" },
    @{ Id = "VideoLAN.VLC"; Name = "VLC Media Player (멀티미디어)"; Checked = $false; CheckPath = "$env:ProgramFiles\VideoLAN\VLC\vlc.exe" },
    @{ Id = "Adobe.Acrobat.Reader.64-bit"; Name = "Adobe Acrobat Reader (64비트 PDF)"; Checked = $false; CheckPath = "$env:ProgramFiles\Adobe\Acrobat DC\Acrobat\Acrobat.exe" },
    @{ Id = "voidtools.Everything"; Name = "Everything (초고속 로컬 파일 검색)"; Checked = $true; CheckPath = "$env:ProgramFiles\Everything\Everything.exe" },
    @{ Id = "Microsoft.DirectX"; Name = "DirectX End-User Runtime (게임 필수)"; Checked = $true; CheckPath = "" },
    @{ Id = "Microsoft.DotNet.DesktopRuntime.8"; Name = ".NET 8 Desktop Runtime (앱 런타임)"; Checked = $true; CheckPath = "" },
    @{ Id = "Notepad++.Notepad++"; Name = "Notepad++ (텍스트/코드 에디터)"; Checked = $false; CheckPath = "$env:ProgramFiles\Notepad++\notepad++.exe" },
    @{ Id = "Kakao.KakaoTalk"; Name = "KakaoTalk (PC 카카오톡)"; Checked = $false; CheckPath = "${env:ProgramFiles(x86)}\Kakao\KakaoTalk\KakaoTalk.exe" }
)

function Initialize-AppCheckboxes {
    $AppGridContainer.Children.Clear()
    $script:AppCheckboxes = @()
    $appItems = $script:DefaultAppList
    $TxtAppSourceInfo.Foreground = (Get-ThemeBrush "BrushTextMuted" "#64748B")
    $TxtAppSourceInfo.Tag = "Default"

    if (Test-Path $AppsJsonPath) {
        try {
            $parsedJson = Get-Content -Path $AppsJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $jsonRaw = if ($parsedJson -is [System.Array]) { $parsedJson } elseif ($null -ne $parsedJson) { @($parsedJson) } else { @() }
            if ($jsonRaw.Count -gt 0) {
                $appItems = @()
                foreach ($item in $jsonRaw) {
                    $appItems += @{
                        Id        = $item.Id
                        Name      = $item.Name
                        Checked   = [bool]$item.Checked
                        CheckPath = if ($item.CheckPath) { [Environment]::ExpandEnvironmentVariables($item.CheckPath) } else { "" }
                    }
                }
                $TxtAppSourceInfo.Text = "외부 apps.json 로드됨 ($($appItems.Count)개)"
                $TxtAppSourceInfo.Foreground = (Get-ThemeBrush "BrushSuccessText" "#047857")
                $TxtAppSourceInfo.Tag = "Loaded"
            } else {
                $TxtAppSourceInfo.Text = "기본 내장 목록 ($($appItems.Count)개)"
                $TxtAppSourceInfo.Foreground = (Get-ThemeBrush "BrushTextMuted" "#64748B")
                $TxtAppSourceInfo.Tag = "Default"
            }
        } catch {
            $TxtAppSourceInfo.Text = "apps.json 파싱 오류 (기본 목록 사용)"
            $TxtAppSourceInfo.Foreground = (Get-ThemeBrush "BrushDangerText" "#B91C1C")
            $TxtAppSourceInfo.Tag = "Error"
        }
    } else {
        $TxtAppSourceInfo.Text = "기본 내장 목록 ($($appItems.Count)개)"
        $TxtAppSourceInfo.Foreground = (Get-ThemeBrush "BrushTextMuted" "#64748B")
        $TxtAppSourceInfo.Tag = "Default"
    }

    $defaultAppFg = Get-ThemeBrush "BrushTextPrimary" "#0F172A"
    foreach ($app in $appItems) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content = $app.Name
        $cb.IsChecked = $app.Checked
        $cb.Margin = "4,4"
        $cb.FontSize = 12
        $cb.Foreground = $defaultAppFg
        $cb.Tag = @{
            Id        = $app.Id
            BaseName  = $app.Name
            CheckPath = $app.CheckPath
        }
        $AppGridContainer.Children.Add($cb) | Out-Null
        $script:AppCheckboxes += $cb
    }
}

function Scan-InstalledAppsStatus {
    param([bool]$SilentIfBusy = $false)
    if ($SyncHash.IsRunning) {
        if (-not $SilentIfBusy) {
            [System.Windows.MessageBox]::Show("이미 다른 작업이 실행 중입니다. 완료 후 다시 시도하세요.", "안내", "OK", "Warning")
        }
        return
    }

    $cbSnapshot = @()
    for ($i = 0; $i -lt $script:AppCheckboxes.Count; $i++) {
        $cb = $script:AppCheckboxes[$i]
        if ($null -ne $cb -and $null -ne $cb.Tag) {
            $cbSnapshot += @{
                Index     = $i
                Id        = $cb.Tag.Id
                BaseName  = $cb.Tag.BaseName
                CheckPath = $cb.Tag.CheckPath
            }
        }
    }
    $SyncHash.AppCheckboxesRef = $script:AppCheckboxes

    Start-BackgroundTask -Parameters @{ Items = $cbSnapshot } -ScriptBlock {
        Bg-Progress 15 "[스캔] 설치된 필수 앱 상태를 비동기로 확인 중..."
        Bg-Log "[스캔] PC에 이미 설치된 필수 앱 여부를 비동기로 확인합니다..."
        $installedIds = ""
        if (Get-Command "winget" -ErrorAction SilentlyContinue) {
            $res = Bg-RunExternalCapture -filePath "winget" -arguments "list --accept-source-agreements"
            $installedIds = $res.Output
        }

        Bg-Progress 75 "[스캔] 앱 설치 상태 UI 반영 중..."
        $results = @()
        foreach ($meta in $Params.Items) {
            if ($SyncHash.CancelRequested) { break }
            $isInstalled = $false
            if (-not [string]::IsNullOrWhiteSpace($meta.CheckPath) -and (Test-Path $meta.CheckPath)) {
                $isInstalled = $true
            } elseif (-not [string]::IsNullOrWhiteSpace($installedIds) -and ($installedIds -match [regex]::Escape($meta.Id))) {
                $isInstalled = $true
            }
            $results += @{ Index = $meta.Index; BaseName = $meta.BaseName; Installed = $isInstalled }
        }

        $foundCount = 0
        $SyncHash.Window.Dispatcher.Invoke([Action]{
            $cbs = $SyncHash.AppCheckboxesRef
            $installedBrush = Bg-GetThemeBrush "BrushSuccessText" "#047857"
            $defaultBrush   = Bg-GetThemeBrush "BrushTextPrimary" "#0F172A"
            foreach ($r in $results) {
                $cb = $cbs[$r.Index]
                if ($null -eq $cb) { continue }
                if ($r.Installed) {
                    $cb.Content = "$($r.BaseName) [설치됨]"
                    $cb.Foreground = $installedBrush
                    $cb.IsChecked = $false
                } else {
                    $cb.Content = $r.BaseName
                    $cb.Foreground = $defaultBrush
                }
            }
        })
        $foundCount = ($results | Where-Object { $_.Installed }).Count
        Bg-Progress 100 "완료: 이미 설치된 앱 ${foundCount}개 감지됨"
        Bg-Log "[스캔] 이미 설치된 앱 ${foundCount}개를 감지하여 체크 해제했습니다."
    }
}

Initialize-AppCheckboxes

$SyncHash.BtnScanInstalledApps.Add_Click({
    Scan-InstalledAppsStatus
})

$BtnExportAppsJson.Add_Click({
    $exportData = $script:DefaultAppList | ForEach-Object {
        [PSCustomObject]@{
            Id        = $_.Id
            Name      = $_.Name
            Checked   = $_.Checked
            CheckPath = $_.CheckPath
        }
    }
    $exportData | ConvertTo-Json -Depth 3 | Set-Content -Path $AppsJsonPath -Encoding UTF8
    Write-UiLog "[내보내기] 외부 앱 설정 파일이 생성되었습니다: $AppsJsonPath"
    [System.Windows.MessageBox]::Show("실행 폴더에 'apps.json' 샘플 파일이 생성되었습니다.`n메모장으로 이 파일을 수정하면 재빌드 없이 2번 탭의 앱 목록을 자유롭게 변경할 수 있습니다.", "apps.json 생성 완료", "OK", "Information")
})


# 탭 2 필수 앱 전체 선택 / 해제
$BtnAppSelectAll.Add_Click({ foreach ($cb in $script:AppCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $true } } })
$BtnAppDeselectAll.Add_Click({ foreach ($cb in $script:AppCheckboxes) { if ($null -ne $cb) { $cb.IsChecked = $false } } })

# ==============================================================================
# 비동기 실행 작업 1: 칩셋 및 그래픽 드라이버 자동 감지 · 설치
# ==============================================================================
$SyncHash.BtnInstallDrivers.Add_Click({
    if (-not $ChkChipsetDriver.IsChecked -and -not $ChkGpuDriver.IsChecked) {
        [System.Windows.MessageBox]::Show("설치할 드라이버 항목(칩셋 또는 그래픽)을 1개 이상 선택해 주세요.", "안내", "OK", "Warning")
        return
    }

    Clear-UiLog
    $taskParams = @{
        DoChipset = [bool]$ChkChipsetDriver.IsChecked
        DoGpu     = [bool]$ChkGpuDriver.IsChecked
        CpuName   = $script:cpuName
        BoardName = $script:boardName
        GpuNames  = $script:gpuNames
    }

    Start-BackgroundTask -Parameters $taskParams -ScriptBlock {
        Bg-Progress 15 "드라이버 감지 및 설치 준비 중..."
        Bg-Log "=== 하드웨어 드라이버(칩셋 / 그래픽) 설치 및 공식 연동 시작 ==="

        $localSearchDirs = @($SyncHash.ScriptDir, (Join-Path $SyncHash.ScriptDir "offline_packages")) | Where-Object { Test-Path $_ }
        $openedUrls = @()

        try {
            if ($Params.DoChipset -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 40 "메인보드 칩셋 드라이버 확인 중..."
                Bg-Log "[1/2] 메인보드 칩셋 플랫폼 판별 중 ($($Params.CpuName) / $($Params.BoardName))..."
                $localChipsetExe = $localSearchDirs | ForEach-Object {
                    Get-ChildItem -Path $_ -Filter "*Chipset*.exe" -ErrorAction SilentlyContinue
                } | Select-Object -First 1

                if ($localChipsetExe) {
                    Bg-Log "  -> 로컬 동봉 칩셋 설치 파일 발견: $($localChipsetExe.FullName)"
                    Start-Process -FilePath $localChipsetExe.FullName -Wait
                    Bg-Log "  [완료] 로컬 칩셋 드라이버 설치 프로세스 종료."
                } elseif ($Params.CpuName -match "AMD|Ryzen|EPYC") {
                    Bg-Log "  -> AMD 플랫폼 감지됨: AMD 공식 드라이버 및 칩셋 지원 페이지를 엽니다."
                    $openedUrls += "https://www.amd.com/ko/support/download/drivers.html"
                } elseif ($Params.CpuName -match "Intel|Core") {
                    Bg-Log "  -> Intel 플랫폼 감지됨: Intel Driver & Support Assistant 설치 시도 중..."
                    if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                        Bg-InstallPkg -pkgId "Intel.IntelDriverAndSupportAssistant" -displayName "Intel Driver & Support Assistant" | Out-Null
                    }
                    $openedUrls += "https://www.intel.co.kr/content/www/kr/ko/support/detect.html"
                }
            }

            if ($Params.DoGpu -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 75 "그래픽카드(GPU) 드라이버 확인 중..."
                Bg-Log "[2/2] 그래픽카드(GPU) 제조사 판별 중 ($($Params.GpuNames))..."
                $localGpuExe = $localSearchDirs | ForEach-Object {
                    Get-ChildItem -Path $_ -Include "*Adrenalin*.exe","*Radeon*.exe","*GeForce*.exe","*NVIDIA*.exe","*Arc*.exe","*VGA*.exe" -Recurse -ErrorAction SilentlyContinue
                } | Select-Object -First 1

                if ($localGpuExe) {
                    Bg-Log "  -> 로컬 동봉 그래픽 드라이버 설치 파일 발견: $($localGpuExe.FullName)"
                    Start-Process -FilePath $localGpuExe.FullName -Wait
                    Bg-Log "  [완료] 로컬 그래픽 드라이버 설치 프로세스 종료."
                } else {
                    if ($Params.GpuNames -match "AMD|Radeon") {
                        Bg-Log "  -> AMD Radeon GPU 감지됨: AMD Adrenalin 공식 다운로드 페이지를 엽니다."
                        $openedUrls += "https://www.amd.com/ko/support/download/drivers.html"
                    }
                    if ($Params.GpuNames -match "NVIDIA|GeForce|RTX|GTX") {
                        Bg-Log "  -> NVIDIA GeForce GPU 감지됨: NVIDIA App 공식 설치 진행 중..."
                        if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                            Bg-InstallPkg -pkgId "NVIDIA.NVIDIAApp" -displayName "NVIDIA App (드라이버 관리)" | Out-Null
                        }
                        $openedUrls += "https://www.nvidia.com/ko-kr/geforce/drivers/"
                    }
                    if ($Params.GpuNames -match "Intel|Arc|Iris|UHD") {
                        Bg-Log "  -> Intel GPU 감지됨: Intel 그래픽 드라이버 다운로드 페이지를 엽니다."
                        $openedUrls += "https://www.intel.co.kr/content/www/kr/ko/download/785597/intel-arc-iris-xe-graphics-windows.html"
                    }
                }
            }

            $uniqueUrls = $openedUrls | Select-Object -Unique
            foreach ($url in $uniqueUrls) {
                Start-Process $url
            }

            Bg-Progress 100 "완료: 드라이버 설치 및 공식 페이지 연동 종료"
            Bg-Log "=== 드라이버 감지 및 설치/다운로드 연동이 완료되었습니다! ==="
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                if ($uniqueUrls.Count -gt 0) {
                    [System.Windows.MessageBox]::Show("감지된 하드웨어에 맞는 공식 드라이버 다운로드 페이지를 브라우저로 열었습니다.", "드라이버 설치 안내", "OK", "Information")
                } else {
                    [System.Windows.MessageBox]::Show("선택한 드라이버 설치 작업이 완료되었습니다.", "완료", "OK", "Information")
                }
            })
        } catch {
            Bg-Log "[오류] 드라이버 처리 중 오류 발생: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생: 로그를 확인하세요."
        }
    }
})

# ==============================================================================
# 비동기 실행 작업 2: 팟플레이어 + AMD 60프레임 원클릭 세팅
# ==============================================================================
$SyncHash.BtnSetupAmd60fps.Add_Click({
    if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) {
        [System.Windows.MessageBox]::Show("시스템에 winget이 활성화되어 있지 않습니다.", "오류", "OK", "Error")
        return
    }

    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 10 "[1/4] 팟플레이어 및 VC++ 런타임 설치 중..."
        Bg-Log "=== [AMD 60프레임] 팟플레이어 + BlueskyFRC 원클릭 세팅 시작 ==="

        try {
            Bg-InstallPkg -pkgId "Daum.PotPlayer" -displayName "Daum PotPlayer (64비트)" | Out-Null
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
            Bg-InstallPkg -pkgId "Microsoft.VCRedist.2015+.x64" -displayName "Visual C++ 2015-2022 Runtime (x64)" | Out-Null
            Bg-InstallPkg -pkgId "Microsoft.VCRedist.2015+.x86" -displayName "Visual C++ 2015-2022 Runtime (x86)" | Out-Null
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }

            $installDir = "C:\Tools\BlueskyFRC"
            if (-not (Test-Path $installDir)) { New-Item -Path $installDir -ItemType Directory -Force | Out-Null }

            Bg-Progress 45 "[2/4] Bluesky Frame Rate Converter 확보 중..."
            Bg-Log "[2/4] Bluesky Frame Rate Converter 확보 중..."
            $bfrcReady = $false

            $localSearchDirs = @($SyncHash.ScriptDir, (Join-Path $SyncHash.ScriptDir "offline_packages")) | Where-Object { Test-Path $_ }
            $localExe = $localSearchDirs | ForEach-Object {
                Get-ChildItem -Path $_ -Filter "BlueskyFRC*.exe" -ErrorAction SilentlyContinue
            } | Select-Object -First 1
            $localZip = $localSearchDirs | ForEach-Object {
                Get-ChildItem -Path $_ -Filter "BlueskyFRC*.zip" -ErrorAction SilentlyContinue
            } | Select-Object -First 1

            if ($localExe) {
                Bg-Log "  -> 로컬 동봉 설치 파일 발견: $($localExe.FullName)"
                $procBfrc = Start-Process -FilePath $localExe.FullName -ArgumentList "/VERYSILENT /NORESTART /SUPPRESSMSGBOXES" -PassThru -Wait
                if ($procBfrc.ExitCode -eq 0) {
                    Bg-Log "  [완료] 로컬 BlueskyFRC 무인 설치 완료."
                    $bfrcReady = $true
                } else {
                    Bg-Log "  [주의] 로컬 설치 파일 종료 코드($($procBfrc.ExitCode)) -> 일반 설치 모드로 재시도합니다."
                    Start-Process -FilePath $localExe.FullName -Wait
                    $bfrcReady = $true
                }
            } elseif ($localZip) {
                Bg-Log "  -> 로컬 동봉 ZIP 패키지 발견: $($localZip.FullName)"
                Expand-Archive -Path $localZip.FullName -DestinationPath $installDir -Force
                $bfrcReady = $true
            }

            if (-not $bfrcReady) {
                if (Bg-InstallPkg -pkgId "Bluesky.BlueskyFRC" -displayName "Bluesky Frame Rate Converter") {
                    $bfrcReady = $true
                }
            }

            if (-not $bfrcReady) {
                try {
                    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                    $pageUrl = "https://bluesky-soft.com/en/BlueskyFRC.html"
                    $resp = Invoke-WebRequest -Uri $pageUrl -UseBasicParsing -TimeoutSec 15
                    $match = [regex]::Match($resp.Content, 'href=["'']([^"'']*BlueskyFRC[^"'']*\.(zip|exe|msi))["'']', 'IgnoreCase')
                    if ($match.Success) {
                        $dlLink = $match.Groups[1].Value
                        if ($dlLink -notmatch "^http") { $dlLink = "https://bluesky-soft.com/en/" + $dlLink.TrimStart("./", "/") }
                        $tempFile = "$env:TEMP\BlueskyFRC_dl" + [System.IO.Path]::GetExtension($dlLink)
                        Bg-Log "  -> 공식 링크 발견: $dlLink"
                        Invoke-WebRequest -Uri $dlLink -OutFile $tempFile -UseBasicParsing -TimeoutSec 30

                        if ($tempFile -match "\.zip$") { Expand-Archive -Path $tempFile -DestinationPath $installDir -Force }
                        else { Start-Process -FilePath $tempFile -ArgumentList "/S" -Wait }
                        Remove-Item -Path $tempFile -Force -ErrorAction SilentlyContinue
                        $bfrcReady = $true
                    }
                } catch {
                    Bg-Log "  -> 공식 페이지 자동 다운로드 실패: $($_.Exception.Message)"
                }
            }

            if (-not $bfrcReady) {
                Bg-Log "  -> 수동 파일 선택 모드로 전환합니다."
                Start-Process "https://bluesky-soft.com/en/BlueskyFRC.html"
                $zipBox = @{ Path = $null }
                $SyncHash.Window.Dispatcher.Invoke([Action]{
                    [System.Windows.MessageBox]::Show("방금 열린 브라우저에서 'BlueskyFRC_x.x.x.zip' 파일을 다운로드한 뒤, 다음 창에서 선택해 주세요.", "BlueskyFRC ZIP 선택", "OK", "Information")
                    $ofd = New-Object System.Windows.Forms.OpenFileDialog
                    try {
                        $ofd.Title = "다운로드한 BlueskyFRC ZIP 파일을 선택하세요"
                        $ofd.Filter = "ZIP 압축 파일 (*.zip)|*.zip|모든 파일 (*.*)|*.*"
                        $ofd.InitialDirectory = [Environment]::GetFolderPath("UserProfile") + "\Downloads"
                        if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                            $zipBox.Path = $ofd.FileName
                        }
                    } finally {
                        $ofd.Dispose()
                    }
                })
                if ($zipBox.Path) {
                    Expand-Archive -Path $zipBox.Path -DestinationPath $installDir -Force
                    $bfrcReady = $true
                } else {
                    throw "사용자가 BlueskyFRC 파일 선택을 취소했습니다."
                }
            }

            Bg-Progress 75 "[3/4] DirectShow 시스템 필터 등록 중..."
            Bg-Log "[3/4] DirectShow 시스템 코덱(BlueskyFRC64.dll / 32.dll) 등록 중..."
            $searchPaths = @($installDir, "${env:ProgramFiles}\BlueskyFRC", "${env:ProgramFiles(x86)}\BlueskyFRC", "$env:LOCALAPPDATA\Programs\BlueskyFRC") | Where-Object { Test-Path $_ }
            $dll64 = $searchPaths | ForEach-Object { Get-ChildItem -Path $_ -Filter "BlueskyFRC64.dll" -Recurse -ErrorAction SilentlyContinue } | Select-Object -First 1
            $dll32 = $searchPaths | ForEach-Object { Get-ChildItem -Path $_ -Filter "BlueskyFRC32.dll" -Recurse -ErrorAction SilentlyContinue } | Select-Object -First 1
            $utilExe = $searchPaths | ForEach-Object { Get-ChildItem -Path $_ -Filter "BlueskyFRCUtility.exe" -Recurse -ErrorAction SilentlyContinue } | Select-Object -First 1

            if ($dll64) {
                Start-Process -FilePath "regsvr32.exe" -ArgumentList "/s `"$($dll64.FullName)`"" -Wait
                Bg-Log "  [완료] 64비트 시스템 필터 등록 성공: $($dll64.FullName)"
            }
            if ($dll32) {
                Start-Process -FilePath "$env:SystemRoot\SysWOW64\regsvr32.exe" -ArgumentList "/s `"$($dll32.FullName)`"" -Wait
                Bg-Log "  [완료] 32비트 시스템 필터 등록 성공: $($dll32.FullName)"
            }

            Bg-Progress 92 "[4/4] 팟플레이어 및 BlueskyFRC 레지스트리 구성 중..."
            $bfrcReg = "HKCU:\Software\Bluesky\Bluesky Frame Rate Converter"
            if (-not (Test-Path $bfrcReg)) { New-Item -Path $bfrcReg -Force | Out-Null }
            Set-ItemProperty -Path $bfrcReg -Name "EnableAFM" -Type DWord -Value 1 -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $bfrcReg -Name "AFMMode" -Type DWord -Value 2 -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $bfrcReg -Name "RateConv24p" -Type DWord -Value 1 -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $bfrcReg -Name "RateConv30p" -Type DWord -Value 1 -ErrorAction SilentlyContinue

            $potReg = "HKCU:\Software\DAUM\PotPlayer64\Settings"
            if (-not (Test-Path $potReg)) { New-Item -Path $potReg -Force | Out-Null }
            Set-ItemProperty -Path $potReg -Name "VideoRenderer" -Type DWord -Value 13 -ErrorAction SilentlyContinue

            Bg-Progress 100 "완료: AMD 60프레임 팟플레이어 세팅 종료"
            Bg-Log "=== 설치 및 기본 레지스트리 구성이 완료되었습니다! ==="

            if ($utilExe) { Start-Process -FilePath $utilExe.FullName }
            $potExe = "C:\Program Files\DAUM\PotPlayer\PotPlayerMini64.exe"
            if (Test-Path $potExe) { Start-Process -FilePath $potExe }

            $SyncHash.Window.Dispatcher.Invoke([Action]{
                [System.Windows.MessageBox]::Show(
                    "팟플레이어 및 Bluesky Frame Rate Converter 설치·시스템 필터 등록이 완료되었습니다!`n`n[마지막 10초 마무리 방법]`n1. 열린 BlueskyFRC Utility 창에서 'Enable AMD Fluid Motion' 체크 및 24p/30p 확인`n2. 팟플레이어 실행 후 [F5] > [코덱/필터] > [전역 필터 우선 순위] > [시스템 코덱 추가] > 'Bluesky Frame Rate Converter' 선택 후 [최우선 사용] 지정",
                    "AMD 60프레임 세팅 완료", "OK", "Information"
                )
            })
        } catch {
            Bg-Log "[중단/오류] $($_.Exception.Message)"
            Bg-Progress 0 "작업 중단됨"
        }
    }
})

# ==============================================================================
# 비동기 실행 작업 3: 필수 유틸리티 및 런타임 일괄 자동 설치
# ==============================================================================
$SyncHash.BtnInstallApps.Add_Click({
    $selectedList = @()
    foreach ($cb in $script:AppCheckboxes) {
        if ($null -ne $cb -and $cb.IsChecked -eq $true -and $null -ne $cb.Tag) {
            $selectedList += @{ Id = $cb.Tag.Id; Name = $cb.Tag.BaseName }
        }
    }

    if ($selectedList.Count -eq 0) {
        [System.Windows.MessageBox]::Show("설치할 앱을 1개 이상 선택해 주세요.", "안내", "OK", "Warning")
        return
    }

    Clear-UiLog
    Start-BackgroundTask -Parameters @{ Apps = $selectedList } -ScriptBlock {
        $apps = $Params.Apps
        $total = $apps.Count
        Bg-Progress 5 "필수 앱 일괄 설치 준비 중 (총 ${total}개)..."
        Bg-Log "=== 총 ${total}개 필수 앱 자동 설치를 시작합니다 ==="

        $successCount = 0
        $failCount = 0
        $idx = 0

        foreach ($app in $apps) {
            if ($SyncHash.CancelRequested) {
                Bg-Log "[중지됨] 사용자 요청으로 남은 앱 설치를 중단했습니다."
                Bg-Progress 0 "작업 중지됨 ($idx/$total 완료)"
                return
            }
            $idx++
            $pct = [int](($idx - 1) / $total * 95) + 5
            Bg-Progress $pct "[$idx/$total] $($app.Name) 설치 중..."

            if (Bg-InstallPkg -pkgId $app.Id -displayName $app.Name) { $successCount++ }
            else { $failCount++ }
        }

        Bg-Progress 100 "완료: 필수 앱 설치 종료 (성공 ${successCount}개 / 실패 ${failCount}개)"
        Bg-Log "=== 앱 설치 작업 종료 (성공/기설치: ${successCount}개, 실패: ${failCount}개) ==="
        $SyncHash.Window.Dispatcher.Invoke([Action]{
            [System.Windows.MessageBox]::Show("필수 앱 설치 작업이 완료되었습니다.`n(성공/기설치: ${successCount}개, 실패: ${failCount}개)", "설치 완료", "OK", "Information")
        })
    }
})
