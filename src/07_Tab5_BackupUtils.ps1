# ==============================================================================
# 탭 5: 백업 · 마이그레이션 & 유틸리티 이벤트 및 비동기 작업 (v7.1)
# ==============================================================================
$BackupRootDir = Join-Path $ScriptDir "backup"

$BtnOpenBackupFolder.Add_Click({
    try {
        if (-not (Test-Path $BackupRootDir)) { New-Item -Path $BackupRootDir -ItemType Directory -Force | Out-Null }
        Start-Process "explorer.exe" -ArgumentList "`"$BackupRootDir`""
    } catch {
        Write-UiLog "[오류] 백업 폴더 열기 실패: $($_.Exception.Message)"
    }
})

# [카드 A-0] 포맷 전 원클릭 일괄 백업 (드라이버 + Wi-Fi + winget 앱 + 정품인증 + 프로파일 + NPKI)
$SyncHash.BtnPreFormatFullBackup.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $targetParent = $null
    try {
        $fbd.Description = "포맷 전 일괄 백업 번들(PreFormat_Bundle_*)을 저장할 드라이브 또는 USB 폴더를 선택하세요"
        if (-not (Test-Path $BackupRootDir)) { New-Item -Path $BackupRootDir -ItemType Directory -Force | Out-Null }
        $fbd.SelectedPath = $BackupRootDir
        if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $targetParent = $fbd.SelectedPath
    } finally {
        $fbd.Dispose()
    }

    # 최신 사용자 설정 프로파일 선저장
    try { Save-UserConfig } catch {}

    $ans = [System.Windows.MessageBox]::Show(
        "선택한 위치에 포맷 전 필수 항목을 일괄 백업하시겠습니까?`n`n저장 경로: $targetParent\PreFormat_Bundle_...`n`n[포함 항목]`n1. 서드파티 드라이버 전체 (.inf)`n2. Wi-Fi 프로필 및 비밀번호 (XML)`n3. 설치된 winget 앱 목록 (JSON)`n4. Windows 정품 인증 정보 · 키 · 로컬 토큰(spp\store\2.0)`n5. 현재 Win11_Optimizer 프로파일 설정`n6. 공동/금융 인증서 폴더 (NPKI, 존재 시)",
        "포맷 전 원클릭 일괄 백업 확인", "YesNo", "Question"
    )
    if ($ans -ne "Yes") { return }

    Clear-UiLog
    Start-BackgroundTask -Parameters @{
        TargetParent = $targetParent
        ConfigPath   = $ConfigFilePath
    } -ScriptBlock {
        $stamp = (Get-Date).ToString("yyyyMMdd_HHmmss")
        $bundleDir = Join-Path $Params.TargetParent ("PreFormat_Bundle_" + $stamp)
        $summary = New-Object System.Collections.ArrayList

        Bg-Progress 5 "포맷 전 일괄 백업 폴더 생성 중..."
        Bg-Log "=== [포맷 전 일괄 백업] 번들 생성 시작: $bundleDir ==="
        try {
            if (-not (Test-Path $bundleDir)) { New-Item -Path $bundleDir -ItemType Directory -Force | Out-Null }

            # [1/6] 서드파티 드라이버 백업
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
            Bg-Progress 15 "[1/6] 서드파티 드라이버 전체 백업 중 (수십 초~1분 소요)..."
            $drvDir = Join-Path $bundleDir "Drivers"
            New-Item -Path $drvDir -ItemType Directory -Force | Out-Null
            try {
                Export-WindowsDriver -Online -Destination $drvDir -ErrorAction Stop | Out-Null
                $drvCount = @(Get-ChildItem -LiteralPath $drvDir -Recurse -Filter "*.inf" -ErrorAction SilentlyContinue).Count
                Bg-Log "  [1/6 완료] 드라이버 백업 완료 (${drvCount}개 패키지)"
                [void]$summary.Add("• 드라이버: ${drvCount}개 패키지 백업 완료")
            } catch {
                Bg-Log "  [1/6 주의] 드라이버 백업 실패: $($_.Exception.Message)"
                [void]$summary.Add("• 드라이버: 실패 (로그 확인)")
            }

            # [2/6] Wi-Fi 프로필 백업
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
            Bg-Progress 40 "[2/6] Wi-Fi 프로필 및 비밀번호 백업 중..."
            $wifiDir = Join-Path $bundleDir "WiFi"
            New-Item -Path $wifiDir -ItemType Directory -Force | Out-Null
            try {
                $netOut = & netsh wlan export profile key=clear folder="$wifiDir" 2>&1 | Out-String
                $wifiCount = @(Get-ChildItem -LiteralPath $wifiDir -Filter "*.xml" -ErrorAction SilentlyContinue).Count
                Bg-Log "  [2/6 완료] Wi-Fi 프로필 ${wifiCount}개 백업 완료"
                [void]$summary.Add("• Wi-Fi 프로필: ${wifiCount}개 백업 완료")
            } catch {
                Bg-Log "  [2/6 주의] Wi-Fi 백업 건너뜀: $($_.Exception.Message)"
                [void]$summary.Add("• Wi-Fi 프로필: 건너뜀 (무선랜 없음/오류)")
            }

            # [3/6] winget 설치 앱 목록 + apps.json 백업
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
            Bg-Progress 55 "[3/6] 설치된 winget 앱 목록 내보내는 중..."
            $wingetFile = Join-Path $bundleDir "winget_apps.json"
            if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                try {
                    & winget export -o $wingetFile --accept-source-agreements 2>&1 | Out-Null
                    if (Test-Path -LiteralPath $wingetFile) {
                        Bg-Log "  [3/6 완료] winget 앱 스냅샷 저장됨: winget_apps.json"
                        [void]$summary.Add("• winget 앱 목록: winget_apps.json 저장 완료")
                    } else {
                        [void]$summary.Add("• winget 앱 목록: 생성되지 않음")
                    }
                } catch {
                    Bg-Log "  [3/6 주의] winget 내보내기 실패: $($_.Exception.Message)"
                    [void]$summary.Add("• winget 앱 목록: 실패")
                }
            } else {
                Bg-Log "  [3/6 건너뜀] 시스템에 winget이 설치되어 있지 않습니다."
                [void]$summary.Add("• winget 앱 목록: 건너뜀 (winget 미설치)")
            }
            $srcAppsJson = Join-Path $SyncHash.ScriptDir "apps.json"
            if (Test-Path -LiteralPath $srcAppsJson) {
                Copy-Item -LiteralPath $srcAppsJson -Destination (Join-Path $bundleDir "apps.json") -Force -ErrorAction SilentlyContinue
            }

            # [4/6] Windows 정품 인증 (키 + spp\store\2.0 토큰) 백업
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
            Bg-Progress 70 "[4/6] Windows 정품 인증 정보 · 키 · 토큰 백업 중..."
            $licDir = Join-Path $bundleDir "License_Backup"
            $tokDir = Join-Path $licDir "spp_tokens"
            New-Item -Path $tokDir -ItemType Directory -Force | Out-Null
            try {
                $os  = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
                $sls = Get-CimInstance SoftwareLicensingService -ErrorAction SilentlyContinue
                $slp = Get-CimInstance SoftwareLicensingProduct -ErrorAction SilentlyContinue | Where-Object { $_.ApplicationID -eq "55c92734-d682-4d71-983e-d6ec3f16059f" -and $_.PartialProductKey } | Select-Object -First 1
                $caption   = if ($os) { [string]$os.Caption } else { "알 수 없음" }
                $buildNum  = if ($os) { [string]$os.BuildNumber } else { "" }
                $editionId = ""
                try {
                    $cv = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
                    if ($cv -and $cv.EditionID) { $editionId = [string]$cv.EditionID }
                } catch {}
                $oemKeyRaw = if ($sls -and -not [string]::IsNullOrWhiteSpace($sls.OA3xOriginalProductKey)) { [string]$sls.OA3xOriginalProductKey.Trim() } else { "" }
                $regKeyRaw = ""
                try {
                    $sppReg = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SoftwareProtectionPlatform" -ErrorAction SilentlyContinue
                    if ($sppReg -and -not [string]::IsNullOrWhiteSpace($sppReg.BackupProductKeyDefault)) { $regKeyRaw = [string]$sppReg.BackupProductKeyDefault.Trim() }
                } catch {}
                $licStatus = if ($slp -and [int]$slp.LicenseStatus -eq 1) { "정품 인증됨 (Licensed)" } elseif ($slp) { "상태 코드: $($slp.LicenseStatus)" } else { "확인 불가" }
                $partial   = if ($slp) { "XXXXX-XXXXX-XXXXX-XXXXX-$($slp.PartialProductKey)" } else { "-" }
                $channel   = if ($slp -and $slp.Description) { [string]$slp.Description } else { "-" }

                $sppStore = Join-Path $env:SystemRoot "System32\spp\store\2.0"
                $copiedTokens = @()
                foreach ($relTok in @("tokens.dat", "data.dat", "cache\cache.dat")) {
                    $srcTok = Join-Path $sppStore $relTok
                    if (Test-Path -LiteralPath $srcTok) {
                        try {
                            $dstTok = Join-Path $tokDir $relTok
                            $dstPar = Split-Path -Path $dstTok -Parent
                            if (-not (Test-Path $dstPar)) { New-Item -Path $dstPar -ItemType Directory -Force | Out-Null }
                            Copy-Item -LiteralPath $srcTok -Destination $dstTok -Force -ErrorAction Stop
                            $copiedTokens += $relTok
                        } catch {}
                    }
                }
                $metaObj = [PSCustomObject]@{
                    SavedAt      = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                    ComputerName = $env:COMPUTERNAME
                    Caption      = $caption
                    EditionID    = $editionId
                    BuildNumber  = $buildNum
                    Status       = $licStatus
                    Channel      = $channel
                    PartialKey   = $partial
                    OemKey       = $oemKeyRaw
                    RegBackupKey = $regKeyRaw
                    TokenFiles   = @($copiedTokens)
                }
                [System.IO.File]::WriteAllText((Join-Path $licDir "license_info.json"), ($metaObj | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
                @(
                    "=== Windows 정품 인증 백업 ($($metaObj.SavedAt)) ===",
                    "OS 에디션      : $caption (EditionID: $editionId, Build $buildNum)",
                    "정품 인증 상태 : $licStatus",
                    "OEM 내장 키    : $(if ($oemKeyRaw) { $oemKeyRaw } else { '(없음 / 디지털 라이선스)' })",
                    "레지스트리 키  : $(if ($regKeyRaw) { $regKeyRaw } else { '(없음)' })",
                    "백업된 토큰    : $(if ($copiedTokens.Count -gt 0) { $copiedTokens -join ', ' } else { '(없음)' })"
                ) | Set-Content -Path (Join-Path $licDir "Windows_License_Info.txt") -Encoding UTF8
                Bg-Log "  [4/6 완료] Windows 정품 인증 백업 완료 ($licStatus, 토큰 $($copiedTokens.Count)개)"
                [void]$summary.Add("• 정품 인증: $licStatus (토큰 $($copiedTokens.Count)개)")
            } catch {
                Bg-Log "  [4/6 주의] 정품 인증 백업 실패: $($_.Exception.Message)"
                [void]$summary.Add("• 정품 인증: 실패")
            }

            # [5/6] 앱 프로파일 설정 + 공동/금융 인증서(NPKI) 백업
            if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
            Bg-Progress 85 "[5/6] 앱 프로파일 및 공동/금융 인증서(NPKI) 백업 중..."
            if ($Params.ConfigPath -and (Test-Path -LiteralPath $Params.ConfigPath)) {
                Copy-Item -LiteralPath $Params.ConfigPath -Destination (Join-Path $bundleDir "optimizer_profile.json") -Force -ErrorAction SilentlyContinue
                Bg-Log "  [5/6 완료] 앱 프로파일 백업: optimizer_profile.json"
                [void]$summary.Add("• 앱 프로파일: optimizer_profile.json 저장 완료")
            }
            $npkiSrc = Join-Path $env:USERPROFILE "AppData\LocalLow\NPKI"
            if (Test-Path -LiteralPath $npkiSrc) {
                try {
                    Copy-Item -LiteralPath $npkiSrc -Destination (Join-Path $bundleDir "NPKI") -Recurse -Force -ErrorAction Stop
                    Bg-Log "  [5/6 완료] 공동/금융 인증서(NPKI) 백업 완료"
                    [void]$summary.Add("• NPKI 인증서: NPKI 폴더 백업 완료")
                } catch {
                    Bg-Log "  [5/6 주의] NPKI 복사 일부 실패: $($_.Exception.Message)"
                    [void]$summary.Add("• NPKI 인증서: 일부 복사 오류")
                }
            } else {
                Bg-Log "  [5/6 참고] NPKI 폴더 없음 (건너뜀)"
                [void]$summary.Add("• NPKI 인증서: 없음 (건너뜀)")
            }

            # [6/6] 포맷 후 복구 가이드 텍스트 자동 생성
            Bg-Progress 95 "[6/6] 포맷 후 복구 가이드 문서 생성 중..."
            @(
                "======================================================================",
                " Win11_Optimizer_Pro 포맷 전 일괄 백업 복구 가이드",
                " 백업 일시: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | PC: $env:COMPUTERNAME",
                "======================================================================",
                "",
                "[포맷 후 권장 복구 순서]",
                "1. Windows 11 클린 설치 완료 후 Win11_Optimizer_Pro.exe를 관리자 권한으로 실행합니다.",
                "2. 5번 탭 > [드라이버 일괄 복원] 클릭 -> 이 폴더 안의 'Drivers' 폴더 선택",
                "3. 5번 탭 > [Wi-Fi 프로필 복원] 클릭 -> 이 폴더 안의 'WiFi' 폴더 선택",
                "4. 5번 탭 > [정품 인증 복구 (키·토큰)] 클릭 -> 이 폴더 안의 'License_Backup' 폴더 선택",
                "5. 5번 탭 > [winget 스냅샷 복원] 클릭 -> 이 폴더 안의 'winget_apps.json' 선택",
                "6. 상단 헤더 > [프로파일 가져오기] 클릭 -> 이 폴더 안의 'optimizer_profile.json' 선택",
                "7. NPKI 인증서가 있다면 'NPKI' 폴더를 %USERPROFILE%\AppData\LocalLow\NPKI 로 복사하세요.",
                "",
                "[이번 백업 요약]"
            ) + @($summary) | Set-Content -Path (Join-Path $bundleDir "README_포맷후_복구가이드.txt") -Encoding UTF8

            Bg-Progress 100 "완료: 포맷 전 원클릭 일괄 백업 종료"
            Bg-Log "=== [포맷 전 일괄 백업 완료] 저장 위치: $bundleDir ==="

            $summaryText = ($summary -join "`n")
            $SyncHash.PreFormatDoneDir = $bundleDir
            $SyncHash.PreFormatSummary = $summaryText
        } catch {
            $SyncHash.PreFormatDoneDir = $null
            Bg-Log "[중단/오류] 포맷 전 일괄 백업 중단: $($_.Exception.Message)"
            Bg-Progress 0 "일괄 백업 중단됨"
        }
    } -OnCompleted {
        $doneDir = $SyncHash.PreFormatDoneDir
        $sumTxt  = $SyncHash.PreFormatSummary
        $SyncHash.PreFormatDoneDir = $null
        $SyncHash.PreFormatSummary = $null
        if ($doneDir) {
            $openAns = [System.Windows.MessageBox]::Show(
                "포맷 전 원클릭 일괄 백업이 완료되었습니다!`n`n$sumTxt`n`n저장 경로: $doneDir`n`n지금 백업 폴더를 탐색기로 열어 확인하시겠습니까?",
                "포맷 전 일괄 백업 완료", "YesNo", "Information"
            )
            if ($openAns -eq "Yes") {
                try { Start-Process "explorer.exe" -ArgumentList "`"$doneDir`"" } catch {}
            }
        }
    }
})

# [카드 A-0b] 포맷 후 원클릭 일괄 복원 (PreFormat_Bundle_* 폴더에서 자동 감지 후 순차 복원)
$SyncHash.BtnPostFormatFullRestore.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $bundleDir = $null
    try {
        $fbd.Description = "포맷 전 생성한 'PreFormat_Bundle_YYYYMMDD_HHmmss' 폴더를 선택하세요"
        if (Test-Path $BackupRootDir) { $fbd.SelectedPath = $BackupRootDir }
        if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $bundleDir = $fbd.SelectedPath
    } finally {
        $fbd.Dispose()
    }

    $drvDir      = Join-Path $bundleDir "Drivers"
    $wifiDir     = Join-Path $bundleDir "WiFi"
    $licDir      = Join-Path $bundleDir "License_Backup"
    $wingetFile  = Join-Path $bundleDir "winget_apps.json"
    $profileFile = Join-Path $bundleDir "optimizer_profile.json"
    $npkiDir     = Join-Path $bundleDir "NPKI"

    $hasDrv     = (Test-Path -LiteralPath $drvDir) -and (@(Get-ChildItem -LiteralPath $drvDir -Recurse -Filter "*.inf" -ErrorAction SilentlyContinue).Count -gt 0)
    $hasWifi    = (Test-Path -LiteralPath $wifiDir) -and (@(Get-ChildItem -LiteralPath $wifiDir -Filter "*.xml" -ErrorAction SilentlyContinue).Count -gt 0)
    $hasLic     = Test-Path -LiteralPath (Join-Path $licDir "license_info.json")
    $hasWinget  = Test-Path -LiteralPath $wingetFile
    $hasProfile = Test-Path -LiteralPath $profileFile
    $hasNpki    = Test-Path -LiteralPath $npkiDir

    if (-not ($hasDrv -or $hasWifi -or $hasLic -or $hasWinget -or $hasProfile -or $hasNpki)) {
        [System.Windows.MessageBox]::Show("선택한 폴더에서 복원 가능한 백업 항목을 찾지 못했습니다.`n[포맷 전 일괄 백업]으로 생성된 PreFormat_Bundle 폴더를 선택해 주세요.", "백업 번들 없음", "OK", "Warning")
        return
    }

    $detectedLines = @()
    if ($hasDrv)     { $detectedLines += "• 드라이버 패키지 (Drivers\)" }
    if ($hasWifi)    { $detectedLines += "• Wi-Fi 프로필 및 비밀번호 (WiFi\)" }
    if ($hasLic)     { $detectedLines += "• Windows 정품 인증 (키 · 토큰, 사전 스냅샷 자동 보호)" }
    if ($hasWinget)  { $detectedLines += "• winget 설치 앱 목록 (winget_apps.json)" }
    if ($hasNpki)    { $detectedLines += "• 공동/금융 인증서 (NPKI\)" }
    if ($hasProfile) { $detectedLines += "• Win11_Optimizer 프로파일 설정 (optimizer_profile.json)" }

    $ans = [System.Windows.MessageBox]::Show(
        "다음 감지된 항목들을 포맷 후 일괄 복원하시겠습니까?`n`n번들 폴더: $bundleDir`n`n" + ($detectedLines -join "`n") + "`n`n※ 작업 중에도 하단 [작업 중지] 버튼으로 안전하게 중단할 수 있습니다.",
        "포맷 후 원클릭 일괄 복원 확인", "YesNo", "Question"
    )
    if ($ans -ne "Yes") { return }

    Clear-UiLog
    Start-BackgroundTask -Parameters @{
        BundleDir   = $bundleDir
        HasDrv      = $hasDrv
        HasWifi     = $hasWifi
        HasLic      = $hasLic
        HasWinget   = $hasWinget
        HasProfile  = $hasProfile
        HasNpki     = $hasNpki
        ProfileFile = $profileFile
    } -ScriptBlock {
        $bDir = $Params.BundleDir
        $summary = New-Object System.Collections.ArrayList
        Bg-Progress 5 "포맷 후 원클릭 일괄 복원 시작..."
        Bg-Log "=== [포맷 후 일괄 복원] 번들 복원 시작: $bDir ==="
        try {
            # [1/6] 드라이버 일괄 복원
            if ($Params.HasDrv) {
                if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
                Bg-Progress 15 "[1/6] 백업된 드라이버 일괄 설치 중 (pnputil)..."
                $drvPath = Join-Path $bDir "Drivers"
                try {
                    & pnputil.exe /add-driver "$drvPath\*.inf" /subdirs /install 2>&1 | Out-Null
                    Bg-Log "  [1/6 완료] 드라이버 일괄 설치 완료"
                    [void]$summary.Add("• 드라이버: 일괄 설치 완료")
                } catch {
                    Bg-Log "  [1/6 주의] 드라이버 복원 중 오류: $($_.Exception.Message)"
                    [void]$summary.Add("• 드라이버: 일부 오류 (로그 확인)")
                }
            }

            # [2/6] Wi-Fi 프로필 일괄 복원
            if ($Params.HasWifi) {
                if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
                Bg-Progress 32 "[2/6] Wi-Fi 프로필 일괄 등록 중..."
                $wifiPath = Join-Path $bDir "WiFi"
                $xmls = @(Get-ChildItem -LiteralPath $wifiPath -Filter "*.xml" -ErrorAction SilentlyContinue)
                $wOk = 0
                foreach ($xf in $xmls) {
                    if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
                    try {
                        & netsh wlan add profile filename="$($xf.FullName)" 2>&1 | Out-Null
                        if ($LASTEXITCODE -eq 0) { $wOk++ }
                    } catch {}
                }
                Bg-Log "  [2/6 완료] Wi-Fi 프로필 ${wOk}/$($xmls.Count)개 등록 완료"
                [void]$summary.Add("• Wi-Fi 프로필: ${wOk}/$($xmls.Count)개 복원 완료")
            }

            # [3/6] Windows 정품 인증 복구 (사전 스냅샷 + 자동 롤백 + 키/온라인 인증)
            if ($Params.HasLic) {
                if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
                Bg-Progress 48 "[3/6] Windows 정품 인증(키 · 토큰) 복구 중..."
                $licPath = Join-Path $bDir "License_Backup"
                try {
                    $meta = [System.IO.File]::ReadAllText((Join-Path $licPath "license_info.json"), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                    $curEd = ""
                    try {
                        $cv = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
                        if ($cv -and $cv.EditionID) { $curEd = [string]$cv.EditionID }
                    } catch {}
                    $edMatch = [string]::IsNullOrWhiteSpace($meta.EditionID) -or [string]::IsNullOrWhiteSpace($curEd) -or $curEd.Equals([string]$meta.EditionID, [System.StringComparison]::OrdinalIgnoreCase)

                    $sppStore = Join-Path $env:SystemRoot "System32\spp\store\2.0"
                    $tokSrc = Join-Path $licPath "spp_tokens"
                    $tokRelList = @("tokens.dat", "data.dat", "cache\cache.dat")
                    if ($edMatch -and (Test-Path -LiteralPath $tokSrc)) {
                        $preSnap = Join-Path (Join-Path $SyncHash.ScriptDir "backup") ("License_PreRestore_" + (Get-Date).ToString("yyyyMMdd_HHmmss"))
                        New-Item -Path $preSnap -ItemType Directory -Force | Out-Null
                        $snapped = @()
                        foreach ($rel in $tokRelList) {
                            $cf = Join-Path $sppStore $rel
                            if (Test-Path -LiteralPath $cf) {
                                $sd = Join-Path $preSnap $rel
                                $sp = Split-Path -Path $sd -Parent
                                if (-not (Test-Path $sp)) { New-Item -Path $sp -ItemType Directory -Force | Out-Null }
                                Copy-Item -LiteralPath $cf -Destination $sd -Force -ErrorAction SilentlyContinue
                                if (Test-Path -LiteralPath $sd) { $snapped += $rel }
                            }
                        }
                        try { Stop-Service -Name "sppsvc" -Force -ErrorAction SilentlyContinue } catch {}
                        Start-Sleep -Milliseconds 800
                        $copyFail = $false
                        foreach ($rel in $tokRelList) {
                            $sf = Join-Path $tokSrc $rel
                            $df = Join-Path $sppStore $rel
                            if (Test-Path -LiteralPath $sf) {
                                try {
                                    $dp = Split-Path -Path $df -Parent
                                    if (-not (Test-Path $dp)) { New-Item -Path $dp -ItemType Directory -Force | Out-Null }
                                    Copy-Item -LiteralPath $sf -Destination $df -Force -ErrorAction Stop
                                } catch { $copyFail = $true; break }
                            }
                        }
                        if ($copyFail -and $snapped.Count -gt 0) {
                            foreach ($rel in $snapped) {
                                try { Copy-Item -LiteralPath (Join-Path $preSnap $rel) -Destination (Join-Path $sppStore $rel) -Force -ErrorAction SilentlyContinue } catch {}
                            }
                            Bg-Log "  [3/6 주의] 토큰 파일 잠금으로 기존 토큰을 유지했습니다."
                        }
                        try { Start-Service -Name "sppsvc" -ErrorAction SilentlyContinue } catch {}
                    } elseif (-not $edMatch) {
                        Bg-Log "  [3/6 주의] 에디션 불일치(현재:$curEd / 백업:$($meta.EditionID)) -> 토큰 복원을 건너뜁니다."
                    }

                    $keyPat = '^[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}$'
                    $keyUse = ""
                    if ($meta.OemKey -and ([string]$meta.OemKey -match $keyPat)) { $keyUse = [string]$meta.OemKey }
                    elseif ($meta.RegBackupKey -and ([string]$meta.RegBackupKey -match $keyPat)) { $keyUse = [string]$meta.RegBackupKey }

                    $slmgr = Join-Path $env:SystemRoot "System32\slmgr.vbs"
                    if (Test-Path -LiteralPath $slmgr) {
                        if ($keyUse) { & cscript.exe //Nologo $slmgr /ipk $keyUse 2>&1 | Out-Null }
                        & cscript.exe //Nologo $slmgr /ato 2>&1 | Out-Null
                    }
                    Bg-Log "  [3/6 완료] Windows 정품 인증 복구 절차 완료"
                    [void]$summary.Add("• 정품 인증: 키/토큰 복구 및 온라인 인증 시도 완료")
                } catch {
                    Bg-Log "  [3/6 주의] 정품 인증 복구 오류: $($_.Exception.Message)"
                    [void]$summary.Add("• 정품 인증: 오류 (로그 확인)")
                }
            }

            # [4/6] winget 앱 일괄 복원
            if ($Params.HasWinget) {
                if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
                Bg-Progress 68 "[4/6] winget 스냅샷 앱 일괄 설치 중 (시간이 걸릴 수 있음)..."
                $wgFile = Join-Path $bDir "winget_apps.json"
                if (Get-Command "winget" -ErrorAction SilentlyContinue) {
                    try {
                        & winget import -i $wgFile --ignore-unavailable --ignore-versions --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null
                        Bg-Log "  [4/6 완료] winget 앱 일괄 복원 완료"
                        [void]$summary.Add("• winget 앱: 일괄 설치 완료")
                    } catch {
                        Bg-Log "  [4/6 주의] winget 앱 복원 오류: $($_.Exception.Message)"
                        [void]$summary.Add("• winget 앱: 일부 오류 (로그 확인)")
                    }
                } else {
                    Bg-Log "  [4/6 건너뜀] 시스템에 winget이 설치되어 있지 않습니다."
                    [void]$summary.Add("• winget 앱: 건너뜀 (winget 미설치)")
                }
            }

            # [5/6] 공동/금융 인증서(NPKI) 복원
            if ($Params.HasNpki) {
                if ($SyncHash.CancelRequested) { throw "사용자에 의해 작업이 중지되었습니다." }
                Bg-Progress 86 "[5/6] 공동/금융 인증서(NPKI) 복원 중..."
                $npkiSrc = Join-Path $bDir "NPKI"
                $npkiDst = Join-Path $env:USERPROFILE "AppData\LocalLow\NPKI"
                try {
                    if (-not (Test-Path -LiteralPath $npkiDst)) { New-Item -Path $npkiDst -ItemType Directory -Force | Out-Null }
                    Get-ChildItem -LiteralPath $npkiSrc -Force -ErrorAction SilentlyContinue | ForEach-Object {
                        Copy-Item -LiteralPath $_.FullName -Destination $npkiDst -Recurse -Force -ErrorAction Stop
                    }
                    Bg-Log "  [5/6 완료] NPKI 인증서 복원 완료 -> $npkiDst"
                    [void]$summary.Add("• NPKI 인증서: AppData\LocalLow\NPKI 복원 완료")
                } catch {
                    Bg-Log "  [5/6 주의] NPKI 복원 오류: $($_.Exception.Message)"
                    [void]$summary.Add("• NPKI 인증서: 일부 오류 (로그 확인)")
                }
            }

            Bg-Progress 100 "완료: 포맷 후 원클릭 일괄 복원 종료"
            Bg-Log "=== [포맷 후 일괄 복원 완료] ==="
            $SyncHash.PostFormatRestoreResult = @{
                Success     = $true
                Summary     = ($summary -join "`n")
                HasProfile  = $Params.HasProfile
                ProfileFile = $Params.ProfileFile
            }
        } catch {
            $SyncHash.PostFormatRestoreResult = $null
            Bg-Log "[중단/오류] 포맷 후 일괄 복원 중단: $($_.Exception.Message)"
            Bg-Progress 0 "일괄 복원 중단됨"
        }
    } -OnCompleted {
        $res = $SyncHash.PostFormatRestoreResult
        $SyncHash.PostFormatRestoreResult = $null
        if ($null -ne $res -and $res.Success) {
            $profLine = ""
            if ($res.HasProfile -and (Test-Path -LiteralPath $res.ProfileFile)) {
                try {
                    if (Get-Command "Import-UserProfile" -ErrorAction SilentlyContinue) {
                        Import-UserProfile -Path $res.ProfileFile | Out-Null
                        $profLine = "`n• 앱 프로파일: optimizer_profile.json 적용 완료"
                    }
                } catch {
                    Write-UiLog "[주의] 프로파일 자동 불러오기 실패: $($_.Exception.Message)"
                }
            }
            [System.Windows.MessageBox]::Show(
                "포맷 후 원클릭 일괄 복원이 완료되었습니다!`n`n$($res.Summary)$profLine`n`n※ 드라이버 및 정품 인증 변경 사항을 완전히 반영하려면 PC를 재부팅하는 것을 권장합니다.",
                "포맷 후 일괄 복원 완료", "OK", "Information"
            )
        }
    }
})

# [카드 A-1] 드라이버 전체 백업
$SyncHash.BtnBackupDrivers.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 15 "설치된 서드파티 드라이버 전체 백업 준비 중..."
        $ts = (Get-Date).ToString("yyyyMMdd_HHmmss")
        $dest = Join-Path $SyncHash.ScriptDir "backup\Drivers_$ts"
        if (-not (Test-Path $dest)) { New-Item -Path $dest -ItemType Directory -Force | Out-Null }
        Bg-Log "=== [백업] 드라이버 전체 백업 시작 -> $dest ==="
        try {
            Bg-Progress 45 "Export-WindowsDriver 실행 중 (수십 초 소요)..."
            $exported = Export-WindowsDriver -Online -Destination $dest -ErrorAction Stop
            $cnt = ($exported | Measure-Object).Count
            Bg-Progress 100 "완료: 드라이버 ${cnt}개 백업 종료"
            Bg-Log "=== 드라이버 ${cnt}개 백업 완료: $dest ==="
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                [System.Windows.MessageBox]::Show("현재 PC의 서드파티 드라이버 ${cnt}개를 백업했습니다.`n경로: $dest", "드라이버 백업 완료", "OK", "Information")
            })
        } catch {
            Bg-Log "[오류] 드라이버 백업 실패: $($_.Exception.Message)"
            Bg-Progress 0 "드라이버 백업 실패"
        }
    }
})

# [카드 A-2] 드라이버 일괄 복원
$SyncHash.BtnRestoreDrivers.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $fbd.Description = "복원할 드라이버 백업 폴더(Drivers_...)를 선택하세요"
    $fbd.SelectedPath = if (Test-Path $BackupRootDir) { $BackupRootDir } else { $ScriptDir }
    if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $srcDir = $fbd.SelectedPath

    Clear-UiLog
    Start-BackgroundTask -Parameters @{ SourceDir = $srcDir } -ScriptBlock {
        Bg-Progress 20 "백업 드라이버 일괄 설치(pnputil) 진행 중..."
        Bg-Log "=== [복원] 백업 폴더에서 드라이버 일괄 복원 시작: $($Params.SourceDir) ==="
        try {
            $infCount = (Get-ChildItem -Path $Params.SourceDir -Filter "*.inf" -Recurse -ErrorAction SilentlyContinue | Measure-Object).Count
            if ($infCount -eq 0) {
                throw "선택한 폴더에서 드라이버(.inf) 파일을 찾지 못했습니다."
            }
            Bg-Log "  -> 감지된 드라이버 패키지(.inf): ${infCount}개"
            $res = Bg-RunExternalCapture -filePath "pnputil.exe" -arguments "/add-driver `"$($Params.SourceDir)\*.inf`" /subdirs /install"
            Bg-Log "  -> pnputil 종료 코드: $($res.ExitCode)"
            Bg-Progress 100 "완료: 드라이버 일괄 복원 종료 (${infCount}개 패키지 처리)"
            Bg-Log "=== 드라이버 일괄 복원이 완료되었습니다. 필요 시 PC를 재부팅하세요. ==="
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                [System.Windows.MessageBox]::Show("드라이버 패키지 ${infCount}개에 대한 일괄 설치 처리를 완료했습니다.", "드라이버 복원 완료", "OK", "Information")
            })
        } catch {
            Bg-Log "[오류] 드라이버 복원 실패: $($_.Exception.Message)"
            Bg-Progress 0 "드라이버 복원 실패"
        }
    }
})

# [카드 A-3] Wi-Fi 프로필 백업
$SyncHash.BtnBackupWifi.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 25 "저장된 Wi-Fi 프로필(SSID·비밀번호) 추출 중..."
        $ts = (Get-Date).ToString("yyyyMMdd_HHmmss")
        $dest = Join-Path $SyncHash.ScriptDir "backup\WiFi_$ts"
        if (-not (Test-Path $dest)) { New-Item -Path $dest -ItemType Directory -Force | Out-Null }
        Bg-Log "=== [백업] Wi-Fi 프로필 백업 시작 -> $dest ==="
        try {
            $res = Bg-RunExternalCapture -filePath "netsh.exe" -arguments "wlan export profile folder=`"$dest`" key=clear"
            $xmls = @(Get-ChildItem -Path $dest -Filter "*.xml" -ErrorAction SilentlyContinue)
            if ($xmls.Count -eq 0) {
                Bg-Log "  [안내] 추출된 Wi-Fi 프로필이 없습니다. (무선 랜카드 미장착 또는 저장된 프로필 없음)"
                Bg-Progress 100 "완료: 저장된 Wi-Fi 프로필 없음"
            } else {
                foreach ($x in $xmls) { Bg-Log "  -> 백업됨: $($x.Name)" }
                Bg-Progress 100 "완료: Wi-Fi 프로필 $($xmls.Count)개 백업됨"
                Bg-Log "=== Wi-Fi 프로필 $($xmls.Count)개 백업 완료 (비밀번호 포함 XML 주의 보관) ==="
                $SyncHash.Window.Dispatcher.Invoke([Action]{
                    [System.Windows.MessageBox]::Show("Wi-Fi 프로필 $($xmls.Count)개를 백업했습니다.`n경로: $dest`n`n* 비밀번호가 포함되므로 USB 등 안전한 곳에 보관하세요.", "Wi-Fi 백업 완료", "OK", "Information")
                })
            }
        } catch {
            Bg-Log "[오류] Wi-Fi 백업 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# [카드 A-4] Wi-Fi 프로필 복원
$SyncHash.BtnRestoreWifi.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $fbd.Description = "복원할 Wi-Fi 백업 폴더(WiFi_...)를 선택하세요"
    $fbd.SelectedPath = if (Test-Path $BackupRootDir) { $BackupRootDir } else { $ScriptDir }
    if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $srcDir = $fbd.SelectedPath

    Clear-UiLog
    Start-BackgroundTask -Parameters @{ SourceDir = $srcDir } -ScriptBlock {
        Bg-Progress 20 "Wi-Fi 프로필 복원 중..."
        Bg-Log "=== [복원] Wi-Fi 프로필 일괄 등록 시작: $($Params.SourceDir) ==="
        try {
            $xmls = @(Get-ChildItem -Path $Params.SourceDir -Filter "*.xml" -ErrorAction SilentlyContinue)
            if ($xmls.Count -eq 0) { throw "선택한 폴더에 Wi-Fi 프로필(.xml) 파일이 없습니다." }
            $ok = 0
            foreach ($x in $xmls) {
                if ($SyncHash.CancelRequested) { break }
                $r = Bg-RunExternalCapture -filePath "netsh.exe" -arguments "wlan add profile filename=`"$($x.FullName)`""
                if ($r.ExitCode -eq 0) {
                    $ok++
                    Bg-Log "  [복원] $($x.Name) 등록 완료"
                } else {
                    Bg-Log "  [주의] $($x.Name) 등록 실패 (코드: $($r.ExitCode))"
                }
            }
            Bg-Progress 100 "완료: Wi-Fi 프로필 ${ok}/$($xmls.Count)개 복원됨"
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                [System.Windows.MessageBox]::Show("Wi-Fi 프로필 ${ok}개를 복원했습니다.", "Wi-Fi 복원 완료", "OK", "Information")
            })
        } catch {
            Bg-Log "[오류] Wi-Fi 복원 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# [카드 A-5] winget 앱 스냅샷 내보내기
$SyncHash.BtnExportWingetApps.Add_Click({
    if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) {
        [System.Windows.MessageBox]::Show("시스템에 winget이 설치되어 있지 않습니다.", "안내", "OK", "Warning")
        return
    }
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 25 "winget 설치 앱 스냅샷 JSON 생성 중..."
        $bakDir = Join-Path $SyncHash.ScriptDir "backup"
        if (-not (Test-Path $bakDir)) { New-Item -Path $bakDir -ItemType Directory -Force | Out-Null }
        $outFile = Join-Path $bakDir ("winget_apps_" + (Get-Date).ToString("yyyyMMdd_HHmmss") + ".json")
        Bg-Log "=== [백업] winget 앱 스냅샷 내보내기 -> $outFile ==="
        try {
            if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) { throw "시스템에 winget이 설치되어 있지 않습니다." }
            $res = Bg-RunExternalCapture -filePath "winget" -arguments "export -o `"$outFile`" --accept-source-agreements"
            if (Test-Path $outFile) {
                Bg-Progress 100 "완료: winget 스냅샷 저장 완료"
                Bg-Log "  [완료] 스냅샷 파일 생성됨: $outFile"
                $SyncHash.Window.Dispatcher.Invoke([Action]{
                    [System.Windows.MessageBox]::Show("설치된 앱 스냅샷을 저장했습니다.`n파일: $outFile", "스냅샷 저장 완료", "OK", "Information")
                })
            } else {
                Bg-Log "  [오류] winget export 실패 (코드: $($res.ExitCode))"
                Bg-Progress 0 "스냅샷 저장 실패"
            }
        } catch {
            Bg-Log "[오류] winget 스냅샷 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# [카드 A-6] winget 앱 스냅샷 일괄 복원
$SyncHash.BtnImportWingetApps.Add_Click({
    if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) {
        [System.Windows.MessageBox]::Show("시스템에 winget이 설치되어 있지 않습니다.", "안내", "OK", "Warning")
        return
    }
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Title = "복원할 winget 앱 스냅샷 JSON 파일을 선택하세요"
    $ofd.Filter = "JSON 파일 (*.json)|*.json|모든 파일 (*.*)|*.*"
    $ofd.InitialDirectory = if (Test-Path $BackupRootDir) { $BackupRootDir } else { $ScriptDir }
    if ($ofd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $inFile = $ofd.FileName

    Clear-UiLog
    Start-BackgroundTask -Parameters @{ ImportFile = $inFile } -ScriptBlock {
        Bg-Progress 20 "winget 스냅샷 기반 앱 일괄 복원 진행 중 (시간 소요)..."
        Bg-Log "=== [복원] winget 스냅샷 복원 시작: $($Params.ImportFile) ==="
        try {
            if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) { throw "시스템에 winget이 설치되어 있지 않습니다." }
            $res = Bg-RunExternalCapture -filePath "winget" -arguments "import -i `"$($Params.ImportFile)`" --accept-package-agreements --accept-source-agreements --ignore-unavailable"
            Bg-Log "  -> winget import 종료 코드: $($res.ExitCode)"
            Bg-Progress 100 "완료: winget 스냅샷 앱 복원 종료"
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                [System.Windows.MessageBox]::Show("winget 스냅샷 앱 일괄 복원 작업이 완료되었습니다.", "스냅샷 복원 완료", "OK", "Information")
            })
        } catch {
            Bg-Log "[오류] winget 스냅샷 복원 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# [카드 A-5] 시스템 전체 이미지 백업 생성 (wbadmin / VSS)
$SyncHash.BtnCreateSystemImage.Add_Click({
    $sysDrive = $env:SystemDrive.TrimEnd('\')
    $candidates = @([System.IO.DriveInfo]::GetDrives() | Where-Object {
        $_.IsReady -and ($_.DriveType -eq "Fixed" -or $_.DriveType -eq "Removable") -and
        $_.DriveFormat -eq "NTFS" -and
        (-not $_.Name.TrimEnd('\').Equals($sysDrive, [System.StringComparison]::OrdinalIgnoreCase))
    })
    if ($candidates.Count -eq 0) {
        [System.Windows.MessageBox]::Show(
            "시스템 전체 이미지를 저장할 대상 드라이브가 없습니다.`n`n• OS 드라이브($sysDrive)에는 자기 자신의 시스템 이미지를 저장할 수 없습니다.`n• NTFS 형식의 다른 드라이브(예: D: 또는 외장 SSD/HDD)를 연결한 뒤 다시 시도해 주세요.",
            "백업 대상 드라이브 없음", "OK", "Warning"
        )
        return
    }

    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $selectedRoot = $null
    try {
        $fbd.Description = "시스템 전체 이미지(WindowsImageBackup)를 저장할 드라이브(예: D:\ 또는 외장 SSD)를 선택하세요 (C: 제외, NTFS 필수)"
        $fbd.SelectedPath = $candidates[0].Name
        if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $selectedRoot = [System.IO.Path]::GetPathRoot($fbd.SelectedPath)
    } finally {
        $fbd.Dispose()
    }

    $targetDrive = $selectedRoot.TrimEnd('\')
    if ($targetDrive.Equals($sysDrive, [System.StringComparison]::OrdinalIgnoreCase)) {
        [System.Windows.MessageBox]::Show("OS 드라이브($sysDrive) 자체에는 시스템 이미지를 저장할 수 없습니다.`nD: 드라이브나 외장 SSD/HDD를 선택해 주세요.", "드라이브 선택 오류", "OK", "Warning")
        return
    }

    try {
        $tInfo = New-Object System.IO.DriveInfo($selectedRoot)
        $cInfo = New-Object System.IO.DriveInfo("$sysDrive\")
        if (-not $tInfo.IsReady -or $tInfo.DriveFormat -ne "NTFS") {
            [System.Windows.MessageBox]::Show("선택한 드라이브($targetDrive)는 NTFS 형식이 아닙니다. Windows 시스템 이미지는 NTFS 드라이브에만 저장할 수 있습니다.", "파일 시스템 오류", "OK", "Warning")
            return
        }
        $cUsedGb = [math]::Round(($cInfo.TotalSize - $cInfo.AvailableFreeSpace) / 1GB, 1)
        $tFreeGb = [math]::Round($tInfo.AvailableFreeSpace / 1GB, 1)
        if ($tFreeGb -lt ($cUsedGb + 2)) {
            $lowAns = [System.Windows.MessageBox]::Show(
                "여유 공간이 부족할 수 있습니다!`n`n• 현재 $sysDrive 사용 용량: 약 ${cUsedGb} GB`n• 대상 $targetDrive 여유 공간: 약 ${tFreeGb} GB`n`n그래도 시스템 이미지 백업을 시도하시겠습니까?",
                "용량 부족 주의", "YesNo", "Warning"
            )
            if ($lowAns -ne "Yes") { return }
        }
    } catch {
        [System.Windows.MessageBox]::Show("드라이브 정보를 확인하는 중 오류가 발생했습니다: $($_.Exception.Message)", "오류", "OK", "Error")
        return
    }

    $ans = [System.Windows.MessageBox]::Show(
        "현재 Windows 11 전체 시스템 이미지를 생성하시겠습니까?`n`n• 백업 대상: $sysDrive (OS + 부팅/복구 파티션 전체)`n• 저장 위치: $targetDrive\WindowsImageBackup\`n• 예상 크기: 최대 약 ${cUsedGb} GB (디스크 속도에 따라 10~40분 소요)`n`n※ 백업 중에도 PC를 계속 사용할 수 있으며, 하단 [작업 중지]로 안전하게 중단할 수 있습니다.",
        "시스템 전체 이미지 백업 확인", "YesNo", "Question"
    )
    if ($ans -ne "Yes") { return }

    Clear-UiLog
    Start-BackgroundTask -Parameters @{ TargetDrive = $targetDrive; SysDrive = $sysDrive } -ScriptBlock {
        $tDrv = $Params.TargetDrive
        $sDrv = $Params.SysDrive
        Bg-Progress 5 "Windows 시스템 이미지 백업(wbadmin) 초기화 중..."
        Bg-Log "=== [시스템 이미지 백업] $sDrv 전체 -> $tDrv\WindowsImageBackup 생성 시작 ==="
        try {
            $wbExe = Join-Path $env:SystemRoot "System32\wbadmin.exe"
            if (-not (Test-Path -LiteralPath $wbExe)) {
                throw "wbadmin.exe를 찾을 수 없습니다. (Windows 기본 백업 엔진 필요)"
            }

            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $wbExe
            $psi.Arguments = "start backup -backupTarget:$tDrv -include:$sDrv -allCritical -quiet"
            $psi.UseShellExecute = $false
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError  = $true
            $psi.CreateNoWindow = $true
            $proc = New-Object System.Diagnostics.Process
            $proc.StartInfo = $psi
            [void]$proc.Start()

            $lastPct = 5
            while (-not $proc.HasExited) {
                if ($SyncHash.CancelRequested) {
                    Bg-Log "[중지 요청] wbadmin 백업 작업을 안전하게 중단하는 중..."
                    try { & $wbExe stop job -quiet 2>&1 | Out-Null } catch {}
                    Start-Sleep -Milliseconds 1200
                    if (-not $proc.HasExited) { try { $proc.Kill() } catch {} }
                    throw "사용자에 의해 시스템 이미지 백업이 중단되었습니다."
                }
                while (-not $proc.StandardOutput.EndOfStream) {
                    $line = $proc.StandardOutput.ReadLine()
                    if (-not [string]::IsNullOrWhiteSpace($line)) {
                        Bg-Log ("  " + $line.Trim())
                        if ($line -match '(\d{1,3})%') {
                            $pVal = [int]$Matches[1]
                            if ($pVal -gt $lastPct -and $pVal -le 99) {
                                $lastPct = $pVal
                                Bg-Progress $lastPct "시스템 전체 이미지 생성 중 ($lastPct%)..."
                            }
                        }
                    }
                    if ($SyncHash.CancelRequested) { break }
                }
                Start-Sleep -Milliseconds 400
            }

            $errOut = $proc.StandardError.ReadToEnd()
            $exitCode = $proc.ExitCode
            $proc.Dispose()

            if ($exitCode -ne 0) {
                if (-not [string]::IsNullOrWhiteSpace($errOut)) { Bg-Log "  [상세 오류] $($errOut.Trim())" }
                throw "wbadmin 백업이 종료 코드 $exitCode(으)로 실패했습니다. (대상 드라이브 여유 공간 및 VSS 서비스를 확인하세요.)"
            }

            Bg-Progress 100 "완료: 시스템 전체 이미지 백업 생성됨 ($tDrv\WindowsImageBackup)"
            Bg-Log "=== [시스템 이미지 백업 완료] 저장 위치: $tDrv\WindowsImageBackup ==="
            $SyncHash.SysImgCreatedDrive = $tDrv
        } catch {
            $SyncHash.SysImgCreatedDrive = $null
            Bg-Log "[중단/오류] 시스템 이미지 백업 실패: $($_.Exception.Message)"
            Bg-Progress 0 "시스템 이미지 백업 중단됨"
        }
    } -OnCompleted {
        $drv = $SyncHash.SysImgCreatedDrive
        $SyncHash.SysImgCreatedDrive = $null
        if ($drv) {
            [System.Windows.MessageBox]::Show(
                "Windows 11 전체 시스템 이미지 백업이 완료되었습니다!`n`n• 저장 위치: $drv\WindowsImageBackup\`n• 전체 복원 시 [시스템 이미지 복원 · 탐색] 버튼을 눌러 Windows 복구 환경(WinRE)으로 바로 진입할 수 있습니다.",
                "시스템 이미지 백업 완료", "OK", "Information"
            )
        }
    }
})

# [카드 A-6] 시스템 이미지 복원 (WinRE 복구 환경 진입) 또는 VHDX 파일 탐색(읽기 전용 마운트)
$SyncHash.BtnRestoreSystemImage.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $selectedPath = $null
    try {
        $fbd.Description = "'WindowsImageBackup' 폴더가 저장된 드라이브(예: D:\) 또는 WindowsImageBackup 폴더를 선택하세요"
        if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $selectedPath = $fbd.SelectedPath
    } finally {
        $fbd.Dispose()
    }

    $rootDrive = ([System.IO.Path]::GetPathRoot($selectedPath)).TrimEnd('\')
    $imgFolder = Join-Path "$rootDrive\" "WindowsImageBackup"
    if (-not (Test-Path -LiteralPath $imgFolder)) {
        [System.Windows.MessageBox]::Show(
            "선택한 드라이브($rootDrive)에 'WindowsImageBackup' 폴더가 없습니다.`n[시스템 전체 이미지 백업]으로 생성된 백업 드라이브를 선택해 주세요.",
            "시스템 이미지 없음", "OK", "Warning"
        )
        return
    }

    $vhdxFiles = @(Get-ChildItem -LiteralPath $imgFolder -Recurse -Filter "*.vhdx" -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending)
    $vhdxCount = $vhdxFiles.Count
    $verSummary = ""
    try {
        $wbExe = Join-Path $env:SystemRoot "System32\wbadmin.exe"
        if (Test-Path -LiteralPath $wbExe) {
            $vOut = & $wbExe get versions -backupTarget:$rootDrive 2>&1 | Out-String
            $mTime = [regex]::Match($vOut, '(?:Backup time|백업 시간)\s*:\s*([^\r\n]+)')
            if ($mTime.Success) { $verSummary = "`n• 최근 백업 시점: $($mTime.Groups[1].Value.Trim())" }
        }
    } catch {}

    $choice = [System.Windows.MessageBox]::Show(
        "유효한 시스템 백업 이미지를 확인했습니다! ($imgFolder, VHDX ${vhdxCount}개)$verSummary`n`n원하시는 복원 방식을 선택하세요:`n`n• [예(Yes)] 전체 시스템 통째 복원 -> Windows 복구 환경(WinRE)으로 재부팅`n• [아니오(No)] 특정 파일만 꺼내기 -> 백업 이미지(.vhdx)를 읽기 전용 드라이브로 마운트`n• [취소(Cancel)] 닫기",
        "시스템 이미지 복원 방식 선택", "YesNoCancel", "Question"
    )

    if ($choice -eq "Yes") {
        $confirmWinRe = [System.Windows.MessageBox]::Show(
            "지금 PC를 Windows 복구 환경(WinRE)으로 즉시 재부팅하시겠습니까?`n`n[재부팅 후 복원 순서]`n1. [문제 해결] 선택`n2. [고급 옵션] > [시스템 이미지 복구] 선택`n3. $rootDrive 드라이브의 백업 이미지를 선택해 복원 시작`n`n※ 열려 있는 문서와 작업은 먼저 저장해 주세요.",
            "WinRE 복구 환경 재부팅 확인", "YesNo", "Warning"
        )
        if ($confirmWinRe -eq "Yes") {
            Write-UiLog "[시스템 이미지 복원] Windows 복구 환경(WinRE)으로 재부팅을 시작합니다..."
            try {
                Start-Process -FilePath "shutdown.exe" -ArgumentList "/r /o /f /t 0" -ErrorAction Stop
            } catch {
                Write-UiLog "[오류] WinRE 재부팅 실패: $($_.Exception.Message)"
                [System.Windows.MessageBox]::Show("WinRE 재부팅 실패: $($_.Exception.Message)", "오류", "OK", "Error")
            }
        }
    } elseif ($choice -eq "No") {
        if ($vhdxCount -eq 0) {
            [System.Windows.MessageBox]::Show("마운트할 .vhdx 가상 디스크 파일을 찾지 못했습니다.", "안내", "OK", "Warning")
            return
        }
        $mainVhdx = $vhdxFiles[0].FullName
        Clear-UiLog
        Write-UiLog "[시스템 이미지 탐색] 읽기 전용 마운트 시도: $mainVhdx"
        try {
            $img = Mount-DiskImage -ImagePath $mainVhdx -Access ReadOnly -PassThru -ErrorAction Stop
            $vols = @($img | Get-Disk | Get-Partition | Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })
            if ($vols.Count -gt 0) {
                $drvLetter = "$($vols[0].DriveLetter):\"
                Write-UiLog "[마운트 완료] 백업 이미지가 읽기 전용 드라이브($drvLetter)로 연결되었습니다."
                Start-Process "explorer.exe" -ArgumentList "`"$drvLetter`""
                [System.Windows.MessageBox]::Show(
                    "시스템 백업 이미지가 읽기 전용 드라이브($drvLetter)로 마운트되었습니다!`n`n• 필요한 파일을 복사해 꺼낸 뒤, 탐색기에서 해당 드라이브를 우클릭 > [꺼내기]로 안전하게 해제하세요.",
                    "VHDX 읽기 전용 마운트 완료", "OK", "Information"
                )
            } else {
                Write-UiLog "[안내] 이미지가 마운트되었으나 드라이브 문자가 자동 할당되지 않았습니다. 디스크 관리(diskmgmt.msc)에서 확인하세요."
                [System.Windows.MessageBox]::Show("이미지가 마운트되었지만 드라이브 문자가 할당되지 않았습니다. [디스크 관리]에서 확인해 주세요.", "안내", "OK", "Information")
            }
        } catch {
            Write-UiLog "[오류] VHDX 마운트 실패: $($_.Exception.Message)"
            [System.Windows.MessageBox]::Show("백업 이미지 마운트 실패: $($_.Exception.Message)", "오류", "OK", "Error")
        }
    }
})

# [카드 A-7] 현재 PC 앱 목록 -> apps.json 형식 자동 추출
$SyncHash.BtnExportAppsSnapshot.Add_Click({
    if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) {
        [System.Windows.MessageBox]::Show("시스템에 winget이 설치되어 있지 않습니다.", "안내", "OK", "Warning")
        return
    }
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 25 "현재 PC의 winget 앱 목록을 추출하는 중..."
        $bakDir = Join-Path $SyncHash.ScriptDir "backup"
        if (-not (Test-Path $bakDir)) { New-Item -Path $bakDir -ItemType Directory -Force | Out-Null }
        $tmpExp = Join-Path $env:TEMP ("w11opt_wgexp_" + [Guid]::NewGuid().ToString("N") + ".json")
        $outApps = Join-Path $bakDir ("apps_extracted_" + (Get-Date).ToString("yyyyMMdd_HHmmss") + ".json")
        try {
            if (-not (Get-Command "winget" -ErrorAction SilentlyContinue)) { throw "시스템에 winget이 설치되어 있지 않습니다." }
            $res = Bg-RunExternalCapture -filePath "winget" -arguments "export -o `"$tmpExp`" --accept-source-agreements"
            if (-not (Test-Path $tmpExp)) { throw "winget export 결과를 생성하지 못했습니다." }
            $raw = Get-Content -Path $tmpExp -Raw -Encoding UTF8 | ConvertFrom-Json
            $list = @()
            foreach ($src in $raw.Sources) {
                foreach ($pkg in $src.Packages) {
                    if ($pkg.PackageIdentifier) {
                        $list += [PSCustomObject]@{
                            Id        = $pkg.PackageIdentifier
                            Name      = $pkg.PackageIdentifier
                            Checked   = $true
                            CheckPath = ""
                        }
                    }
                }
            }
            $list | ConvertTo-Json -Depth 3 | Set-Content -Path $outApps -Encoding UTF8
            Bg-Log "[추출 완료] 총 $($list.Count)개 앱이 apps.json 호환 형식으로 저장되었습니다: $outApps"
            Bg-Progress 100 "완료: $($list.Count)개 앱 추출됨"
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                [System.Windows.MessageBox]::Show("현재 PC에서 감지된 앱 $($list.Count)개를 추출했습니다.`n파일: $outApps`n`n필요한 앱만 남기고 실행 폴더의 'apps.json'으로 복사하면 2번 탭에 즉시 반영됩니다.", "apps.json 추출 완료", "OK", "Information")
            })
        } catch {
            Bg-Log "[오류] apps.json 자동 추출 실패: $($_.Exception.Message)"
            Bg-Progress 0 "추출 실패"
        } finally {
            Remove-Item -Path $tmpExp -Force -ErrorAction SilentlyContinue
        }
    }
})

# [카드 B-1] Windows 정품 인증 · OEM/레지스트리 키 조회 및 토큰 전체 백업
$SyncHash.BtnCheckLicense.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 20 "Windows 라이선스 · 키 · 인증 토큰 조회 중..."
        Bg-Log "=== [라이선스] Windows 정품 인증 상태 조회 및 전체 백업 ==="
        try {
            $os  = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
            $sls = Get-CimInstance SoftwareLicensingService -ErrorAction SilentlyContinue
            $slp = Get-CimInstance SoftwareLicensingProduct -ErrorAction SilentlyContinue | Where-Object { $_.ApplicationID -eq "55c92734-d682-4d71-983e-d6ec3f16059f" -and $_.PartialProductKey } | Select-Object -First 1

            $caption   = if ($os) { [string]$os.Caption } else { "알 수 없음" }
            $buildNum  = if ($os) { [string]$os.BuildNumber } else { "" }
            $edition   = if ($os) { "$caption (Build $buildNum)" } else { "알 수 없음" }
            $editionId = ""
            try {
                $cv = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
                if ($cv -and $cv.EditionID) { $editionId = [string]$cv.EditionID }
            } catch {}

            $oemKeyRaw = if ($sls -and -not [string]::IsNullOrWhiteSpace($sls.OA3xOriginalProductKey)) { [string]$sls.OA3xOriginalProductKey.Trim() } else { "" }
            $oemKeyDisp = if ($oemKeyRaw) { $oemKeyRaw } else { "(메인보드 내장 OEM 키 없음 / 디지털 라이선스)" }

            $regBackupKey = ""
            try {
                $sppReg = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SoftwareProtectionPlatform" -ErrorAction SilentlyContinue
                if ($sppReg -and -not [string]::IsNullOrWhiteSpace($sppReg.BackupProductKeyDefault)) {
                    $regBackupKey = [string]$sppReg.BackupProductKeyDefault.Trim()
                }
            } catch {}

            $licStatus = "확인 불가"
            $partial   = "-"
            $channel   = "-"
            if ($slp) {
                $partial = "XXXXX-XXXXX-XXXXX-XXXXX-$($slp.PartialProductKey)"
                if ($slp.Description) { $channel = [string]$slp.Description }
                switch ([int]$slp.LicenseStatus) {
                    1 { $licStatus = "정품 인증됨 (Licensed)" }
                    2 { $licStatus = "유예 기간 (OOBGrace)" }
                    3 { $licStatus = "추가 유예 (OOTGrace)" }
                    5 { $licStatus = "알림 모드 (Notification)" }
                    default { $licStatus = "상태 코드: $($slp.LicenseStatus)" }
                }
            }

            Bg-Log "  OS 에디션      : $edition (EditionID: $editionId)"
            Bg-Log "  정품 인증 상태 : $licStatus"
            Bg-Log "  라이선스 채널  : $channel"
            Bg-Log "  현재 부분 키   : $partial"
            Bg-Log "  OEM 내장 키    : $oemKeyDisp"
            if ($regBackupKey) { Bg-Log "  레지스트리 키  : $regBackupKey" }

            $stamp = (Get-Date).ToString("yyyyMMdd_HHmmss")
            $bakRoot = Join-Path $SyncHash.ScriptDir "backup"
            $licBakDir = Join-Path $bakRoot ("License_Backup_" + $stamp)
            $tokBakDir = Join-Path $licBakDir "spp_tokens"
            if (-not (Test-Path $tokBakDir)) { New-Item -Path $tokBakDir -ItemType Directory -Force | Out-Null }

            # 로컬 정품 인증 토큰 파일(spp\store\2.0) 안전 백업
            Bg-Progress 60 "로컬 정품 인증 토큰 파일(spp\store\2.0) 백업 중..."
            $sppStore = Join-Path $env:SystemRoot "System32\spp\store\2.0"
            $copiedTokens = @()
            $tokenCandidates = @("tokens.dat", "data.dat", "cache\cache.dat")
            foreach ($relTok in $tokenCandidates) {
                $srcTok = Join-Path $sppStore $relTok
                if (Test-Path -LiteralPath $srcTok) {
                    try {
                        $dstTok = Join-Path $tokBakDir $relTok
                        $dstParent = Split-Path -Path $dstTok -Parent
                        if (-not (Test-Path $dstParent)) { New-Item -Path $dstParent -ItemType Directory -Force | Out-Null }
                        Copy-Item -LiteralPath $srcTok -Destination $dstTok -Force -ErrorAction Stop
                        $copiedTokens += $relTok
                        Bg-Log "  [토큰 백업] $relTok 복사 완료"
                    } catch {
                        Bg-Log "  [주의] $relTok 복사 실패 (건너뜀): $($_.Exception.Message)"
                    }
                }
            }

            $metaObj = [PSCustomObject]@{
                SavedAt      = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                ComputerName = $env:COMPUTERNAME
                Caption      = $caption
                EditionID    = $editionId
                BuildNumber  = $buildNum
                Status       = $licStatus
                Channel      = $channel
                PartialKey   = $partial
                OemKey       = $oemKeyRaw
                RegBackupKey = $regBackupKey
                TokenFiles   = @($copiedTokens)
            }
            $jsonPath = Join-Path $licBakDir "license_info.json"
            [System.IO.File]::WriteAllText($jsonPath, ($metaObj | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))

            $txtFile = Join-Path $licBakDir "Windows_License_Info.txt"
            @(
                "=== Windows 정품 인증 백업 ($($metaObj.SavedAt)) ===",
                "컴퓨터 이름    : $env:COMPUTERNAME",
                "OS 에디션      : $edition (EditionID: $editionId)",
                "정품 인증 상태 : $licStatus",
                "라이선스 채널  : $channel",
                "현재 부분 키   : $partial",
                "OEM 내장 키    : $oemKeyDisp",
                "레지스트리 키  : $(if ($regBackupKey) { $regBackupKey } else { '(없음)' })",
                "백업된 토큰    : $(if ($copiedTokens.Count -gt 0) { $copiedTokens -join ', ' } else { '(없음)' })",
                "",
                "※ 복구 방법: 5번 탭 [정품 인증 복구 (키·토큰)] 버튼에서 이 폴더를 선택하세요.",
                "※ 토큰 복원은 동일 PC(동일 메인보드) + 동일 Windows 11 에디션에서 가장 유효합니다."
            ) | Set-Content -Path $txtFile -Encoding UTF8

            Bg-Log "  [백업 완료] 저장 위치: $licBakDir (토큰 $($copiedTokens.Count)개 포함)"
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $SyncHash.TxtLicenseSummary.Text = "$licStatus | 토큰 $($copiedTokens.Count)개 백업됨"
            })
            Bg-Progress 100 "완료: 라이선스 조회 및 전체 백업 종료"
        } catch {
            Bg-Log "[오류] 라이선스 조회/백업 실패: $($_.Exception.Message)"
            Bg-Progress 0 "조회 실패"
        }
    }
})

# [카드 B-1b] Windows 정품 인증 복구 (백업된 토큰 + 제품 키 + slmgr /ato)
$SyncHash.BtnRestoreLicense.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $selectedDir = $null
    try {
        $fbd.Description = "복구할 'License_Backup_YYYYMMDD_HHmmss' 폴더를 선택하세요"
        $defaultBak = Join-Path $ScriptDir "backup"
        if (Test-Path $defaultBak) { $fbd.SelectedPath = $defaultBak }
        if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $selectedDir = $fbd.SelectedPath
    } finally {
        $fbd.Dispose()
    }

    $jsonPath = Join-Path $selectedDir "license_info.json"
    if (-not (Test-Path -LiteralPath $jsonPath)) {
        [System.Windows.MessageBox]::Show("선택한 폴더에 'license_info.json' 파일이 없습니다.`n[정품 인증 조회 · 백업]으로 생성된 License_Backup 폴더를 선택해 주세요.", "백업 파일 없음", "OK", "Warning")
        return
    }

    try {
        $meta = [System.IO.File]::ReadAllText($jsonPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    } catch {
        [System.Windows.MessageBox]::Show("백업 정보(license_info.json)를 읽는 중 오류가 발생했습니다: $($_.Exception.Message)", "파일 오류", "OK", "Error")
        return
    }

    # 현재 에디션 일치 여부 확인
    $curEditionId = ""
    try {
        $cv = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
        if ($cv -and $cv.EditionID) { $curEditionId = [string]$cv.EditionID }
    } catch {}

    $editionWarn = ""
    if (-not [string]::IsNullOrWhiteSpace($meta.EditionID) -and -not [string]::IsNullOrWhiteSpace($curEditionId) -and (-not $curEditionId.Equals([string]$meta.EditionID, [System.StringComparison]::OrdinalIgnoreCase))) {
        $editionWarn = "`n`n[주의] 현재 에디션($curEditionId)과 백업 에디션($($meta.EditionID))이 다릅니다! 에디션이 다르면 토큰/키 복구가 실패할 수 있습니다."
    }

    $tokDir = Join-Path $selectedDir "spp_tokens"
    $hasTokens = (Test-Path -LiteralPath $tokDir) -and (@(Get-ChildItem -LiteralPath $tokDir -Recurse -File -ErrorAction SilentlyContinue).Count -gt 0)
    $keyPattern = '^[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}$'
    $candidateKey = ""
    if ($meta.OemKey -and ([string]$meta.OemKey -match $keyPattern)) { $candidateKey = [string]$meta.OemKey }
    elseif ($meta.RegBackupKey -and ([string]$meta.RegBackupKey -match $keyPattern)) { $candidateKey = [string]$meta.RegBackupKey }

    $summaryMsg = "다음 백업에서 Windows 정품 인증을 복구하시겠습니까?`n" +
                  "• 백업 일시: $($meta.SavedAt)`n" +
                  "• 백업 에디션: $($meta.Caption) ($($meta.EditionID))`n" +
                  "• 제품 키 복원: $(if ($candidateKey) { '가능 (25자리 키 감지)' } else { '없음 (메인보드 OEM/디지털 인증 시도)' })`n" +
                  "• 인증 토큰 복원: $(if ($hasTokens) { '포함 (복구 전 현재 토큰 자동 스냅샷 저장)' } else { '없음' })" +
                  $editionWarn
    $ans = [System.Windows.MessageBox]::Show($summaryMsg, "Windows 정품 인증 복구 확인", "YesNo", "Question")
    if ($ans -ne "Yes") { return }

    Clear-UiLog
    Start-BackgroundTask -Parameters @{
        BackupDir    = $selectedDir
        CandidateKey = $candidateKey
        HasTokens    = $hasTokens
    } -ScriptBlock {
        Bg-Progress 10 "Windows 정품 인증 복구 준비 중..."
        Bg-Log "=== [라이선스 복구] 백업 폴더 '$($Params.BackupDir)'에서 복구 시작 ==="
        $sppStore = Join-Path $env:SystemRoot "System32\spp\store\2.0"
        $preSnapDir = Join-Path (Join-Path $SyncHash.ScriptDir "backup") ("License_PreRestore_" + (Get-Date).ToString("yyyyMMdd_HHmmss"))
        $tokenRestored = $false
        $keyInstalled  = $false

        try {
            # 1) 토큰 파일 복원 (사전 스냅샷 + 실패 시 자동 롤백)
            if ($Params.HasTokens -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 25 "현재 정품 인증 토큰 사전 스냅샷 생성 중..."
                if (-not (Test-Path $preSnapDir)) { New-Item -Path $preSnapDir -ItemType Directory -Force | Out-Null }
                $tokRelList = @("tokens.dat", "data.dat", "cache\cache.dat")
                $snapped = @()
                foreach ($rel in $tokRelList) {
                    $curFile = Join-Path $sppStore $rel
                    if (Test-Path -LiteralPath $curFile) {
                        $snapDst = Join-Path $preSnapDir $rel
                        $snapPar = Split-Path -Path $snapDst -Parent
                        if (-not (Test-Path $snapPar)) { New-Item -Path $snapPar -ItemType Directory -Force | Out-Null }
                        Copy-Item -LiteralPath $curFile -Destination $snapDst -Force -ErrorAction SilentlyContinue
                        if (Test-Path -LiteralPath $snapDst) { $snapped += $rel }
                    }
                }
                Bg-Log "  [안전 스냅샷] 복구 전 기존 토큰 $($snapped.Count)개 백업됨: $preSnapDir"

                Bg-Progress 40 "Software Protection 서비스(sppsvc) 일시 중지 및 토큰 복원 중..."
                try {
                    Stop-Service -Name "sppsvc" -Force -ErrorAction SilentlyContinue
                    $waitSec = 0
                    while ($waitSec -lt 8) {
                        $svcObj = Get-Service -Name "sppsvc" -ErrorAction SilentlyContinue
                        if ($null -eq $svcObj -or $svcObj.Status -eq "Stopped") { break }
                        Start-Sleep -Milliseconds 500
                        $waitSec++
                    }
                } catch {}

                $tokSrcRoot = Join-Path $Params.BackupDir "spp_tokens"
                $copyFailed = $false
                foreach ($rel in $tokRelList) {
                    $srcF = Join-Path $tokSrcRoot $rel
                    $dstF = Join-Path $sppStore $rel
                    if (Test-Path -LiteralPath $srcF) {
                        try {
                            $dstPar = Split-Path -Path $dstF -Parent
                            if (-not (Test-Path $dstPar)) { New-Item -Path $dstPar -ItemType Directory -Force | Out-Null }
                            Copy-Item -LiteralPath $srcF -Destination $dstF -Force -ErrorAction Stop
                            Bg-Log "  [토큰 복원] $rel 복원 완료"
                            $tokenRestored = $true
                        } catch {
                            $copyFailed = $true
                            Bg-Log "  [주의] $rel 복원 실패 (서비스 잠금/권한): $($_.Exception.Message)"
                            break
                        }
                    }
                }

                if ($copyFailed -and $snapped.Count -gt 0) {
                    Bg-Log "  [자동 롤백] 토큰 복원 중 오류가 발생해 사전 스냅샷으로 기존 토큰을 되돌립니다..."
                    foreach ($rel in $snapped) {
                        try {
                            Copy-Item -LiteralPath (Join-Path $preSnapDir $rel) -Destination (Join-Path $sppStore $rel) -Force -ErrorAction SilentlyContinue
                        } catch {}
                    }
                    $tokenRestored = $false
                }

                try { Start-Service -Name "sppsvc" -ErrorAction SilentlyContinue } catch {}
            }

            if ($SyncHash.CancelRequested) {
                Bg-Log "[중지됨] 사용자 요청으로 정품 인증 복구가 중단되었습니다."
                Bg-Progress 0 "작업 중지됨"
                return
            }

            # 2) 제품 키 적용 (백업 키 우선 -> 없으면 메인보드 OEM 키 시도)
            $keyToInstall = [string]$Params.CandidateKey
            if ([string]::IsNullOrWhiteSpace($keyToInstall)) {
                try {
                    $sls = Get-CimInstance SoftwareLicensingService -ErrorAction SilentlyContinue
                    if ($sls -and -not [string]::IsNullOrWhiteSpace($sls.OA3xOriginalProductKey)) {
                        $keyToInstall = [string]$sls.OA3xOriginalProductKey.Trim()
                        Bg-Log "  -> 백업 키 없음: 메인보드 내장 OEM 키를 사용합니다."
                    }
                } catch {}
            }

            $slmgrPath = Join-Path $env:SystemRoot "System32\slmgr.vbs"
            if (-not [string]::IsNullOrWhiteSpace($keyToInstall) -and (Test-Path -LiteralPath $slmgrPath)) {
                Bg-Progress 65 "제품 키 등록 중 (slmgr /ipk)..."
                $ipkOut = & cscript.exe //Nologo $slmgrPath /ipk $keyToInstall 2>&1 | Out-String
                if ($LASTEXITCODE -eq 0) {
                    $keyInstalled = $true
                    Bg-Log "  [키 등록 완료] $($ipkOut.Trim())"
                } else {
                    Bg-Log "  [주의] 제품 키 등록 결과 (코드 $LASTEXITCODE): $($ipkOut.Trim())"
                }
            }

            if ($SyncHash.CancelRequested) {
                Bg-Log "[중지됨] 사용자 요청으로 정품 인증 복구가 중단되었습니다."
                Bg-Progress 0 "작업 중지됨"
                return
            }

            # 3) 온라인 정품 인증 시도 (slmgr /ato)
            if (Test-Path -LiteralPath $slmgrPath) {
                Bg-Progress 82 "Windows 온라인 정품 인증 시도 중 (slmgr /ato)..."
                $atoOut = & cscript.exe //Nologo $slmgrPath /ato 2>&1 | Out-String
                Bg-Log "  [인증 응답] $($atoOut.Trim())"
            }

            # 4) 최종 인증 상태 재조회
            Bg-Progress 95 "최종 정품 인증 상태 확인 중..."
            $slp = Get-CimInstance SoftwareLicensingProduct -ErrorAction SilentlyContinue | Where-Object { $_.ApplicationID -eq "55c92734-d682-4d71-983e-d6ec3f16059f" -and $_.PartialProductKey } | Select-Object -First 1
            $finalStatus = "확인 불가"
            if ($slp) {
                switch ([int]$slp.LicenseStatus) {
                    1 { $finalStatus = "정품 인증됨 (Licensed)" }
                    2 { $finalStatus = "유예 기간 (OOBGrace)" }
                    3 { $finalStatus = "추가 유예 (OOTGrace)" }
                    5 { $finalStatus = "알림 모드 (Notification)" }
                    default { $finalStatus = "상태 코드: $($slp.LicenseStatus)" }
                }
            }
            Bg-Log "=== [라이선스 복구 완료] 최종 상태: $finalStatus (토큰복원=$tokenRestored, 키등록=$keyInstalled) ==="
            Bg-Progress 100 "완료: $finalStatus"

            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $SyncHash.TxtLicenseSummary.Text = "복구 후 상태: $finalStatus"
                [System.Windows.MessageBox]::Show(
                    "Windows 정품 인증 복구 절차가 완료되었습니다.`n`n• 최종 상태: $finalStatus`n• 인증 토큰 복원: $(if ($tokenRestored) { '성공' } else { '미적용/건너뜀' })`n• 제품 키 등록: $(if ($keyInstalled) { '성공' } else { '미적용/기존 유지' })`n`n※ 디지털 라이선스인 경우 [설정 > 시스템 > 정품 인증]에서 Microsoft 계정으로 로그인하면 자동 재인증됩니다.",
                    "정품 인증 복구 완료", "OK", "Information"
                )
            })
        } catch {
            Bg-Log "[오류] 정품 인증 복구 실패: $($_.Exception.Message)"
            Bg-Progress 0 "복구 실패"
        }
    }
})

# [카드 B-2] PC 종합 건강 진단 HTML 리포트 생성 및 열기
$SyncHash.BtnExportHtmlReport.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -Parameters @{ CpuName = $cpuName; BoardName = $boardName; GpuNames = $gpuNames } -ScriptBlock {
        Bg-Progress 15 "HTML 종합 진단 리포트 데이터 수집 중..."
        Bg-Log "=== [HTML 리포트] PC 종합 건강 진단 리포트 생성 시작 ==="
        try {
            $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
            $mem = [SystemToolsHelper]::GetMemorySnapshotGB()
            $disks = Get-PhysicalDisk -ErrorAction SilentlyContinue
            $drives = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction SilentlyContinue
            $events = @()
            try { $events = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = @(41, 1001, 6008) } -MaxEvents 10 -ErrorAction Stop } catch { $events = @() }
            $sls = Get-CimInstance SoftwareLicensingService -ErrorAction SilentlyContinue
            $oemKey = if ($sls -and $sls.OA3xOriginalProductKey) { $sls.OA3xOriginalProductKey } else { "디지털 라이선스 / 없음" }

            Bg-Progress 55 "HTML 문서 렌더링 중..."
            $diskRows = ""
            foreach ($d in $disks) {
                $rel = $null
                try { $rel = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue } catch {}
                $tStr = if ($rel -and $rel.Temperature -gt 0) { "$($rel.Temperature)°C" } else { "-" }
                $wStr = if ($rel -and $null -ne $rel.Wear) { "$($rel.Wear)%" } else { "-" }
                $szGb = [math]::Round($d.Size / 1GB, 1)
                $diskRows += "<tr><td>$([System.Net.WebUtility]::HtmlEncode($d.FriendlyName))</td><td>$($d.MediaType)</td><td>${szGb} GB</td><td>$($d.HealthStatus)</td><td>$tStr</td><td>$wStr</td></tr>"
            }

            $driveRows = ""
            foreach ($dr in $drives) {
                if ($dr.Size -le 0) { continue }
                $tot = [math]::Round($dr.Size / 1GB, 1)
                $free = [math]::Round($dr.FreeSpace / 1GB, 1)
                $pct = [math]::Round(($dr.FreeSpace / $dr.Size) * 100, 1)
                $driveRows += "<tr><td>$($dr.DeviceID)</td><td>$([System.Net.WebUtility]::HtmlEncode($dr.VolumeName))</td><td>${tot} GB</td><td>${free} GB (${pct}%)</td></tr>"
            }

            $evRows = ""
            if ($events.Count -eq 0) {
                $evRows = "<tr><td colspan='3'>최근 기록된 비정상 종료/블루스크린 이벤트가 없습니다. (양호)</td></tr>"
            } else {
                foreach ($ev in $events) {
                    $mLine = if ($ev.Message) { ($ev.Message -split "`r?`n")[0] } else { "" }
                    $evRows += "<tr><td>$($ev.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss'))</td><td>$($ev.Id)</td><td>$([System.Net.WebUtility]::HtmlEncode($mLine))</td></tr>"
                }
            }

            $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
            $html = @"
<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="UTF-8">
<title>Win11_Optimizer_Pro v7.1 PC 종합 진단 리포트</title>
<style>
  body { font-family: 'Malgun Gothic', sans-serif; background: #0f172a; color: #e2e8f0; margin: 0; padding: 28px; }
  .wrap { max-width: 960px; margin: 0 auto; }
  h1 { color: #38bdf8; margin-bottom: 4px; }
  .sub { color: #94a3b8; font-size: 13px; margin-bottom: 24px; }
  .card { background: #1e293b; border: 1px solid #334155; border-radius: 10px; padding: 18px; margin-bottom: 18px; }
  h2 { color: #6ee7b7; font-size: 16px; margin-top: 0; border-bottom: 1px solid #334155; padding-bottom: 8px; }
  table { width: 100%; border-collapse: collapse; font-size: 13px; }
  th, td { text-align: left; padding: 8px 10px; border-bottom: 1px solid #334155; }
  th { color: #94a3b8; font-weight: 600; }
</style>
</head>
<body>
<div class="wrap">
  <h1>Windows 11 PC 종합 건강 진단 리포트</h1>
  <div class="sub">생성 시각: $nowStr | PC 이름: $env:COMPUTERNAME | Win11_Optimizer_Pro v7.1</div>

  <div class="card">
    <h2>1. 시스템 및 하드웨어 사양</h2>
    <table>
      <tr><th>OS</th><td>$([System.Net.WebUtility]::HtmlEncode($os.Caption)) (Build $($os.BuildNumber))</td></tr>
      <tr><th>CPU</th><td>$([System.Net.WebUtility]::HtmlEncode($Params.CpuName))</td></tr>
      <tr><th>메인보드</th><td>$([System.Net.WebUtility]::HtmlEncode($Params.BoardName))</td></tr>
      <tr><th>GPU</th><td>$([System.Net.WebUtility]::HtmlEncode($Params.GpuNames))</td></tr>
      <tr><th>메모리(RAM)</th><td>사용 $('{0:N1}' -f $mem[1]) GB / 전체 $('{0:N1}' -f $mem[0]) GB ($([int]$mem[3])%)</td></tr>
      <tr><th>OEM 제품 키</th><td>$([System.Net.WebUtility]::HtmlEncode($oemKey))</td></tr>
    </table>
  </div>

  <div class="card">
    <h2>2. SSD / 물리 디스크 건강도</h2>
    <table>
      <tr><th>디스크 모델</th><th>유형</th><th>용량</th><th>상태</th><th>온도</th><th>마모도</th></tr>
      $diskRows
    </table>
  </div>

  <div class="card">
    <h2>3. 드라이브 여유 공간</h2>
    <table>
      <tr><th>드라이브</th><th>볼륨명</th><th>전체 용량</th><th>여유 공간</th></tr>
      $driveRows
    </table>
  </div>

  <div class="card">
    <h2>4. 최근 시스템 충돌 / 비정상 종료 (EventID 41 · 1001 · 6008)</h2>
    <table>
      <tr><th>발생 시각</th><th>이벤트 ID</th><th>요약</th></tr>
      $evRows
    </table>
  </div>
</div>
</body>
</html>
"@
            $bakDir = Join-Path $SyncHash.ScriptDir "backup"
            if (-not (Test-Path $bakDir)) { New-Item -Path $bakDir -ItemType Directory -Force | Out-Null }
            $htmlPath = Join-Path $bakDir ("Win11_Health_Report_" + (Get-Date).ToString("yyyyMMdd_HHmmss") + ".html")
            [System.IO.File]::WriteAllText($htmlPath, $html, (New-Object System.Text.UTF8Encoding($true)))
            Start-Process $htmlPath
            Bg-Log "  [완료] HTML 종합 진단 리포트 생성 및 브라우저 열기 완료: $htmlPath"
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $SyncHash.TxtLicenseSummary.Text = "HTML 진단 리포트 생성 완료 (브라우저 열림)"
            })
            Bg-Progress 100 "완료: HTML 종합 진단 리포트 생성됨"
        } catch {
            Bg-Log "[오류] HTML 리포트 생성 실패: $($_.Exception.Message)"
            Bg-Progress 0 "리포트 생성 실패"
        }
    }
})

# [카드 C-1] RAM 메모리 즉시 정리 (Win32 EmptyWorkingSet)
$SyncHash.BtnOptimizeRam.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 20 "유휴 프로세스 메모리 워킹셋 정리 중..."
        Bg-Log "=== [메모리] RAM 워킹셋 즉시 정리(EmptyWorkingSet) 시작 ==="
        try {
            $before = [SystemToolsHelper]::GetMemorySnapshotGB()
            $trimmed = [SystemToolsHelper]::TrimAllWorkingSets()
            Start-Sleep -Milliseconds 600
            $after = [SystemToolsHelper]::GetMemorySnapshotGB()

            $beforeUsedMb = [math]::Round($before[1] * 1024, 0)
            $afterUsedMb  = [math]::Round($after[1] * 1024, 0)
            $freedMb = $beforeUsedMb - $afterUsedMb
            if ($freedMb -lt 0) { $freedMb = 0 }

            Bg-Log ("  정리 대상 프로세스 : ${trimmed}개")
            Bg-Log ("  정리 전 RAM 사용량 : $('{0:N2}' -f $before[1]) GB ($([int]$before[3])%)")
            Bg-Log ("  정리 후 RAM 사용량 : $('{0:N2}' -f $after[1]) GB ($([int]$after[3])%)")
            Bg-Log ("  [완료] 확보된 RAM  : 약 ${freedMb} MB")

            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $SyncHash.TxtUtilStatus.Text = "RAM 정리 완료: 약 ${freedMb} MB 확보 (현재 사용률 $([int]$after[3])%)"
            })
            Bg-Progress 100 "완료: RAM 약 ${freedMb} MB 확보"
        } catch {
            Bg-Log "[오류] RAM 정리 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# [카드 C-2] RAM/CPU 상위 20 프로세스 관리 팝업
$SyncHash.BtnProcessManager.Add_Click({
    if ($SyncHash.IsRunning) {
        [System.Windows.MessageBox]::Show("다른 백그라운드 작업이 실행 중입니다. 완료 후 이용해 주세요.", "안내", "OK", "Warning")
        return
    }

    [xml]$procXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="메모리 점유 TOP 20 프로세스 관리자"
        Height="490" Width="680" WindowStartupLocation="CenterOwner"
        Background="{DynamicResource BrushWindowBg}" Foreground="{DynamicResource BrushTextPrimary}" FontFamily="Malgun Gothic">
    <Grid Margin="14">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="현재 메모리(RAM) 점유 상위 20개 프로세스" FontSize="14" FontWeight="Bold" Foreground="{DynamicResource BrushTextPrimary}"/>
            <TextBlock Text="불필요하게 메모리를 많이 점유하는 앱을 선택해 즉시 종료할 수 있습니다. (핵심 시스템 프로세스는 보호됩니다)" FontSize="11.5" Foreground="{DynamicResource BrushTextSecondary}" Margin="0,3,0,0"/>
        </StackPanel>
        <ListView x:Name="LstProcs" Grid.Row="1" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" Background="{DynamicResource BrushTabActiveBg}">
            <ListView.View>
                <GridView>
                    <GridViewColumn Header="PID" Width="75" DisplayMemberBinding="{Binding Id}"/>
                    <GridViewColumn Header="프로세스 이름" Width="210" DisplayMemberBinding="{Binding Name}"/>
                    <GridViewColumn Header="메모리 (MB)" Width="110" DisplayMemberBinding="{Binding MemMB}"/>
                    <GridViewColumn Header="누적 CPU (초)" Width="110" DisplayMemberBinding="{Binding CpuSec}"/>
                    <GridViewColumn Header="창 제목" Width="135" DisplayMemberBinding="{Binding Title}"/>
                </GridView>
            </ListView.View>
        </ListView>
        <Grid Grid.Row="2" Margin="0,10,0,0">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
                <Button x:Name="BtnProcRefresh" Content="새로고침" Width="82" Height="32"
                        Background="{DynamicResource BrushTintBlueBg}" Foreground="{DynamicResource BrushTintBlueFg}" FontWeight="Bold" BorderThickness="0"/>
            </StackPanel>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                <Button x:Name="BtnProcKill" Content="선택 프로세스 종료" Width="135" Height="32" Margin="0,0,8,0"
                        Background="#DC2626" Foreground="{DynamicResource BrushAccentForeground}" FontWeight="Bold" BorderThickness="0"/>
                <Button x:Name="BtnProcClose" Content="닫기" Width="72" Height="32"
                        Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontWeight="SemiBold" BorderThickness="0"/>
            </StackPanel>
        </Grid>
    </Grid>
</Window>
"@
    $pRdr = New-Object System.Xml.XmlNodeReader $procXaml
    $pDlg = [Windows.Markup.XamlReader]::Load($pRdr)
    $pDlg.Owner = $window
    Apply-WindowTheme $pDlg $script:CurrentAppTheme
    $lstProcs = $pDlg.FindName("LstProcs")
    $btnRef   = $pDlg.FindName("BtnProcRefresh")
    $btnKill  = $pDlg.FindName("BtnProcKill")
    $btnClose = $pDlg.FindName("BtnProcClose")

    $loadTopProcs = {
        $rows = Get-Process -ErrorAction SilentlyContinue | Sort-Object WorkingSet64 -Descending | Select-Object -First 20 | ForEach-Object {
            [PSCustomObject]@{
                Id     = $_.Id
                Name   = $_.ProcessName
                MemMB  = [math]::Round($_.WorkingSet64 / 1MB, 1)
                CpuSec = if ($null -ne $_.CPU) { [math]::Round($_.CPU, 1) } else { 0 }
                Title  = $_.MainWindowTitle
            }
        }
        $lstProcs.ItemsSource = @($rows)
    }

    & $loadTopProcs
    $btnRef.Add_Click({ & $loadTopProcs })
    $btnKill.Add_Click({
        $sel = $lstProcs.SelectedItem
        if ($null -eq $sel) {
            [System.Windows.MessageBox]::Show("종료할 프로세스를 먼저 선택해 주세요.", "안내", "OK", "Information")
            return
        }
        $protected = @("System", "Idle", "Registry", "smss", "csrss", "wininit", "services", "lsass", "winlogon", "dwm", "Memory Compression")
        if ($sel.Id -le 4 -or ($protected -contains $sel.Name)) {
            [System.Windows.MessageBox]::Show("Windows 핵심 시스템 프로세스($($sel.Name))는 안전을 위해 종료할 수 없습니다.", "보호됨", "OK", "Warning")
            return
        }
        $ans = [System.Windows.MessageBox]::Show("프로세스 '$($sel.Name)' (PID: $($sel.Id), $($sel.MemMB) MB)를 종료하시겠습니까?", "프로세스 종료 확인", "YesNo", "Question")
        if ($ans -eq "Yes") {
            try {
                Stop-Process -Id $sel.Id -Force -ErrorAction Stop
                Write-UiLog "[프로세스] '$($sel.Name)' (PID $($sel.Id)) 종료 완료."
                & $loadTopProcs
            } catch {
                Write-UiLog "[오류] 프로세스 종료 실패: $($_.Exception.Message)"
                [System.Windows.MessageBox]::Show("프로세스 종료 실패: $($_.Exception.Message)", "오류", "OK", "Error")
            }
        }
    })
    $btnClose.Add_Click({ $pDlg.Close() })
    $pDlg.ShowDialog() | Out-Null
})

# [카드 C-3] 대용량 파일 탐색기 (시스템 보호 필터 적용, 안전 삭제 가능 500MB 이상 Top 25)
$SyncHash.BtnLargeFileFinder.Add_Click({
    $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
    $fbd.Description = "안전하게 삭제 가능한 500MB 이상 대용량 파일을 스캔할 드라이브 또는 폴더를 선택하세요 (시스템·프로그램 폴더 자동 제외)"
    $fbd.SelectedPath = $env:USERPROFILE
    if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $scanRoot = $fbd.SelectedPath

    Clear-UiLog
    Start-BackgroundTask -Parameters @{ RootPath = $scanRoot } -ScriptBlock {
        Bg-Progress 15 "안전 삭제 가능 500MB+ 대용량 파일 스캔 중 ($($Params.RootPath))..."
        Bg-Log "=== [대용량 파일] '$($Params.RootPath)' 안전 스캔 시작 (시스템·프로그램·가상디스크 자동 제외) ==="
        try {
            $minBytes = 500MB

            # 1) 절대 진입 금지 보호 디렉터리 (드라이브 루트 시스템 폴더 및 민감 앱/VM/게임 경로)
            $protectedRootDirs = @(
                'Windows', 'Program Files', 'Program Files (x86)', 'ProgramData',
                'System Volume Information', '$Recycle.Bin', '$WinREAgent', 'Recovery',
                'PerfLogs', 'MSOCache', 'Config.Msi', 'Boot', 'EFI', 'Windows.old', 'OneDriveTemp'
            )
            $protectedPathMarkers = @(
                '\Windows\', '\Program Files\', '\Program Files (x86)\', '\ProgramData\',
                '\System Volume Information\', '\$Recycle.Bin\', '\$WinREAgent\', '\Recovery\',
                '\Windows.old\', '\Config.Msi\', '\MSOCache\',
                '\AppData\Local\Packages\', '\AppData\Local\Microsoft\', '\AppData\Local\Programs\',
                '\AppData\Roaming\Microsoft\', '\AppData\LocalLow\Microsoft\',
                '\VirtualBox VMs\', '\VMware\', '\Hyper-V\', '\.wsl\', '\Docker\',
                '\.git\', '\node_modules\', '\SteamLibrary\steamapps\common\',
                '\Epic Games\', '\Riot Games\'
            )
            $protectedFileNames = @(
                'pagefile.sys', 'hiberfil.sys', 'swapfile.sys', 'bootmgr', 'bootnxt',
                'ntuser.dat', 'usrclass.dat', 'dumpstack.log.tmp', 'desktop.ini', 'thumbs.db'
            )

            # 2) 삭제해도 OS 및 설치된 앱에 영향을 주지 않는 안전 허용 확장자(Whitelist)
            $safeExtCategory = @{
                # 임시 / 로그 / 크래시 덤프 / 미완료 다운로드
                '.tmp'        = '임시/로그'
                '.temp'       = '임시/로그'
                '.bak'        = '임시/로그'
                '.old'        = '임시/로그'
                '.dmp'        = '임시/로그'
                '.mdmp'       = '임시/로그'
                '.hdmp'       = '임시/로그'
                '.log'        = '임시/로그'
                '.etl'        = '임시/로그'
                '.chk'        = '임시/로그'
                '.cache'      = '임시/로그'
                '.crdownload' = '임시/로그'
                '.part'       = '임시/로그'
                '.!qb'        = '임시/로그'
                # 압축 아카이브 / 디스크 이미지
                '.zip'        = '압축/이미지'
                '.7z'         = '압축/이미지'
                '.rar'        = '압축/이미지'
                '.tar'        = '압축/이미지'
                '.gz'         = '압축/이미지'
                '.tgz'        = '압축/이미지'
                '.xz'         = '압축/이미지'
                '.bz2'        = '압축/이미지'
                '.iso'        = '압축/이미지'
                '.img'        = '압축/이미지'
                # 동영상 / 대용량 미디어
                '.mp4'        = '동영상/미디어'
                '.mkv'        = '동영상/미디어'
                '.avi'        = '동영상/미디어'
                '.mov'        = '동영상/미디어'
                '.wmv'        = '동영상/미디어'
                '.flv'        = '동영상/미디어'
                '.webm'       = '동영상/미디어'
                '.m4v'        = '동영상/미디어'
                '.ts'         = '동영상/미디어'
                '.m2ts'       = '동영상/미디어'
                '.mpg'        = '동영상/미디어'
                '.mpeg'       = '동영상/미디어'
                '.wav'        = '동영상/미디어'
                '.flac'       = '동영상/미디어'
            }

            $fnIsProtectedDir = {
                param([string]$DirPath)
                if ([string]::IsNullOrWhiteSpace($DirPath)) { return $true }
                $norm = $DirPath.TrimEnd('\') + '\'
                foreach ($marker in $protectedPathMarkers) {
                    if ($norm.IndexOf($marker, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        return $true
                    }
                }
                # 드라이브 루트 직하 보호 폴더 (예: C:\Windows, D:\Program Files)
                if ($norm -match '^[A-Za-z]:\\([^\\]+)\\$') {
                    $topName = $Matches[1]
                    foreach ($pr in $protectedRootDirs) {
                        if ($topName.Equals($pr, [System.StringComparison]::OrdinalIgnoreCase)) {
                            return $true
                        }
                    }
                }
                return $false
            }

            $fnGetSafeCategory = {
                param([string]$FilePath, [string]$FileName, [System.IO.FileAttributes]$Attrs)
                if (($Attrs -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return $null }
                if (($Attrs -band [System.IO.FileAttributes]::System) -ne 0) { return $null }
                foreach ($pf in $protectedFileNames) {
                    if ($FileName.Equals($pf, [System.StringComparison]::OrdinalIgnoreCase)) { return $null }
                }
                $parentDir = [System.IO.Path]::GetDirectoryName($FilePath)
                if (& $fnIsProtectedDir $parentDir) { return $null }
                $ext = [System.IO.Path]::GetExtension($FileName)
                if ([string]::IsNullOrWhiteSpace($ext)) { return $null }
                $extLower = $ext.ToLowerInvariant()
                if ($safeExtCategory.ContainsKey($extLower)) {
                    return $safeExtCategory[$extLower]
                }
                return $null
            }

            $found = New-Object System.Collections.ArrayList
            $skippedDirs = 0
            $skippedFiles = 0

            if (& $fnIsProtectedDir $Params.RootPath) {
                $skippedDirs++
                Bg-Log "  -> [보호] 선택한 경로 '$($Params.RootPath)'는 시스템/프로그램 보호 영역이므로 안전을 위해 스캔에서 제외되었습니다."
            } else {
                $dirStack = New-Object System.Collections.Stack
                $dirStack.Push($Params.RootPath)
                while ($dirStack.Count -gt 0 -and (-not $SyncHash.CancelRequested)) {
                    $curDir = [string]$dirStack.Pop()
                    $entries = Get-ChildItem -LiteralPath $curDir -Force -ErrorAction SilentlyContinue
                    foreach ($entry in $entries) {
                        if ($SyncHash.CancelRequested) { break }
                        if (($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                        if (($entry.Attributes -band [System.IO.FileAttributes]::System) -ne 0) {
                            if ($entry.PSIsContainer) { $skippedDirs++ } elseif ($entry.Length -ge $minBytes) { $skippedFiles++ }
                            continue
                        }
                        if ($entry.PSIsContainer) {
                            if (& $fnIsProtectedDir $entry.FullName) {
                                $skippedDirs++
                                continue
                            }
                            $dirStack.Push($entry.FullName)
                        } elseif ($entry.Length -ge $minBytes) {
                            $category = & $fnGetSafeCategory $entry.FullName $entry.Name $entry.Attributes
                            if ($null -eq $category) {
                                $skippedFiles++
                                continue
                            }
                            [void]$found.Add([PSCustomObject]@{
                                Category  = $category
                                SizeBytes = [long]$entry.Length
                                SizeLabel = (Bg-FormatSize $entry.Length)
                                Name      = $entry.Name
                                FullPath  = $entry.FullName
                            })
                        }
                    }
                }
            }

            if ($SyncHash.CancelRequested) {
                $SyncHash.LargeFileScanResult = @{ Cancelled = $true; FoundCount = 0; Top25 = @(); SkippedDirs = $skippedDirs; SkippedFiles = $skippedFiles }
                Bg-Log "[중지됨] 사용자 요청으로 대용량 파일 스캔이 중단되었습니다."
                Bg-Progress 0 "스캔 중지됨"
                return
            }

            $top25 = @($found | Sort-Object SizeBytes -Descending | Select-Object -First 25)
            Bg-Log "  -> 안전 삭제 가능 500MB+ 파일 총 $($found.Count)개 감지 (상위 $($top25.Count)개 표시)"
            Bg-Log "  -> [시스템 보호] 보호 폴더 ${skippedDirs}개 진입 차단, 시스템·프로그램·비허용 대용량 파일 ${skippedFiles}개 자동 제외됨"
            Bg-Progress 100 "완료: 안전 대용량 파일 $($found.Count)개 발견"

            $SyncHash.LargeFileScanResult = @{
                Cancelled    = $false
                FoundCount   = $found.Count
                Top25        = $top25
                SkippedDirs  = $skippedDirs
                SkippedFiles = $skippedFiles
            }

            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $SyncHash.TxtUtilStatus.Text = "대용량 파일 스캔 완료: 안전 삭제 가능 500MB+ 파일 $($found.Count)개 감지 (보호 제외: 폴더 ${skippedDirs} / 파일 ${skippedFiles})"
            })
        } catch {
            $SyncHash.LargeFileScanResult = $null
            Bg-Log "[오류] 대용량 파일 스캔 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    } -OnCompleted {
        $scanRes = $SyncHash.LargeFileScanResult
        $SyncHash.LargeFileScanResult = $null
        if ($null -eq $scanRes -or $scanRes.Cancelled) { return }

        $top25 = @($scanRes.Top25)
        if ($top25.Count -eq 0) {
            [System.Windows.MessageBox]::Show("선택한 경로에서 안전하게 삭제 가능한 500MB 이상 대용량 파일이 발견되지 않았습니다.`n(시스템·프로그램·가상디스크 파일은 자동 보호됩니다.)", "스캔 완료", "OK", "Information")
            return
        }

        [xml]$lfXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="안전 대용량 파일 탐색 결과 (500MB 이상 상위 25개)"
        Height="510" Width="860" WindowStartupLocation="CenterOwner"
        Background="{DynamicResource BrushWindowBg}" Foreground="{DynamicResource BrushTextPrimary}" FontFamily="Malgun Gothic">
    <Grid Margin="14">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="안전하게 삭제 가능한 대용량 파일 목록 (시스템·프로그램·가상디스크 자동 제외)" FontSize="13.5" FontWeight="Bold" Foreground="{DynamicResource BrushTextPrimary}"/>
            <TextBlock Text="※ 임시/로그·압축/이미지·동영상 등 OS 동작에 영향이 없는 파일만 표시됩니다. 삭제 시 휴지통으로 이동되어 복구 가능합니다." FontSize="11.5" Foreground="{DynamicResource BrushTextSecondary}" Margin="0,3,0,0"/>
        </StackPanel>
        <ListView x:Name="LstLargeFiles" Grid.Row="1" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" Background="{DynamicResource BrushTabActiveBg}">
            <ListView.View>
                <GridView>
                    <GridViewColumn Header="분류" Width="96" DisplayMemberBinding="{Binding Category}"/>
                    <GridViewColumn Header="크기" Width="90" DisplayMemberBinding="{Binding SizeLabel}"/>
                    <GridViewColumn Header="파일명" Width="210" DisplayMemberBinding="{Binding Name}"/>
                    <GridViewColumn Header="전체 경로" Width="410" DisplayMemberBinding="{Binding FullPath}"/>
                </GridView>
            </ListView.View>
        </ListView>
        <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
            <Button x:Name="BtnLfOpen" Content="파일 위치 열기" Width="110" Height="32" Margin="0,0,8,0"
                    Background="{DynamicResource BrushAccentPrimary}" Foreground="{DynamicResource BrushAccentForeground}" FontWeight="Bold" BorderThickness="0"/>
            <Button x:Name="BtnLfDelete" Content="휴지통으로 삭제" Width="124" Height="32" Margin="0,0,8,0"
                    Background="#DC2626" Foreground="{DynamicResource BrushAccentForeground}" FontWeight="Bold" BorderThickness="0"/>
            <Button x:Name="BtnLfClose" Content="닫기" Width="72" Height="32"
                    Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontWeight="SemiBold" BorderThickness="0"/>
        </StackPanel>
    </Grid>
</Window>
"@
        $lfRdr = New-Object System.Xml.XmlNodeReader $lfXaml
        $lfDlg = [Windows.Markup.XamlReader]::Load($lfRdr)
        $lfDlg.Owner = $SyncHash.Window
        Apply-WindowTheme $lfDlg
        $lstLf = $lfDlg.FindName("LstLargeFiles")
        $obsLf = New-Object System.Collections.ObjectModel.ObservableCollection[PSObject]
        foreach ($item in $top25) { $obsLf.Add($item) }
        $lstLf.ItemsSource = $obsLf

        # UI 스레드 전용 이중 안전 검증 헬퍼 (백그라운드 Runspace와 완전 독립)
        $uiProtectedMarkers = @(
            '\Windows\', '\Program Files\', '\Program Files (x86)\', '\ProgramData\',
            '\System Volume Information\', '\$Recycle.Bin\', '\$WinREAgent\', '\Recovery\',
            '\Windows.old\', '\Config.Msi\', '\MSOCache\',
            '\AppData\Local\Packages\', '\AppData\Local\Microsoft\', '\AppData\Local\Programs\',
            '\AppData\Roaming\Microsoft\', '\AppData\LocalLow\Microsoft\',
            '\VirtualBox VMs\', '\VMware\', '\Hyper-V\', '\.wsl\', '\Docker\',
            '\.git\', '\node_modules\', '\SteamLibrary\steamapps\common\',
            '\Epic Games\', '\Riot Games\'
        )
        $uiSafeExts = @(
            '.tmp', '.temp', '.bak', '.old', '.dmp', '.mdmp', '.hdmp', '.log', '.etl', '.chk', '.cache', '.crdownload', '.part', '.!qb',
            '.zip', '.7z', '.rar', '.tar', '.gz', '.tgz', '.xz', '.bz2', '.iso', '.img',
            '.mp4', '.mkv', '.avi', '.mov', '.wmv', '.flv', '.webm', '.m4v', '.ts', '.m2ts', '.mpg', '.mpeg', '.wav', '.flac'
        )

        $lfDlg.FindName("BtnLfOpen").Add_Click({
            $sel = $lstLf.SelectedItem
            if ($null -ne $sel -and (Test-Path -LiteralPath $sel.FullPath)) {
                try {
                    Start-Process "explorer.exe" -ArgumentList "/select,`"$($sel.FullPath)`""
                } catch {
                    [System.Windows.MessageBox]::Show("파일 위치 열기 실패: $($_.Exception.Message)", "오류", "OK", "Error")
                }
            }
        })
        $lfDlg.FindName("BtnLfDelete").Add_Click({
            $sel = $lstLf.SelectedItem
            if ($null -eq $sel) {
                [System.Windows.MessageBox]::Show("삭제할 파일을 목록에서 먼저 선택하세요.", "안내", "OK", "Information")
                return
            }
            if (-not (Test-Path -LiteralPath $sel.FullPath)) {
                [System.Windows.MessageBox]::Show("파일이 이미 존재하지 않습니다.", "안내", "OK", "Information")
                $obsLf.Remove($sel) | Out-Null
                return
            }
            # 삭제 직전 이중 안전 검증
            try {
                $fi = Get-Item -LiteralPath $sel.FullPath -Force -ErrorAction Stop
                $isUnsafe = $false
                if (($fi.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { $isUnsafe = $true }
                if (($fi.Attributes -band [System.IO.FileAttributes]::System) -ne 0) { $isUnsafe = $true }
                $normParent = ([System.IO.Path]::GetDirectoryName($fi.FullName)).TrimEnd('\') + '\'
                foreach ($mk in $uiProtectedMarkers) {
                    if ($normParent.IndexOf($mk, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $isUnsafe = $true; break }
                }
                $extLower = ([System.IO.Path]::GetExtension($fi.Name)).ToLowerInvariant()
                if ($uiSafeExts -notcontains $extLower) { $isUnsafe = $true }
                if ($isUnsafe) {
                    [System.Windows.MessageBox]::Show("안전 보호 정책에 의해 시스템 또는 보호 대상 파일은 삭제할 수 없습니다.`n`n$($sel.FullPath)", "삭제 차단", "OK", "Warning")
                    return
                }
            } catch {
                [System.Windows.MessageBox]::Show("파일 정보를 확인할 수 없어 삭제를 중단했습니다: $($_.Exception.Message)", "오류", "OK", "Error")
                return
            }

            $ans = [System.Windows.MessageBox]::Show("다음 파일을 휴지통으로 이동하시겠습니까?`n(삭제 후에도 휴지통에서 복구할 수 있습니다.)`n`n[$($sel.Category)] $($sel.FullPath)`n크기: $($sel.SizeLabel)", "휴지통 삭제 확인", "YesNo", "Warning")
            if ($ans -eq "Yes") {
                try {
                    Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction SilentlyContinue
                    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                        $sel.FullPath,
                        [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                        [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
                    )
                    $obsLf.Remove($sel) | Out-Null
                    Write-UiLog "[대용량 삭제(휴지통)] [$($sel.Category)] $($sel.FullPath) ($($sel.SizeLabel)) 이동 완료"
                } catch {
                    [System.Windows.MessageBox]::Show("휴지통 이동 실패: $($_.Exception.Message)`n(네트워크 드라이브이거나 다른 프로그램에서 사용 중인 파일일 수 있습니다.)", "오류", "OK", "Error")
                }
            }
        })
        $lfDlg.FindName("BtnLfClose").Add_Click({ $lfDlg.Close() })
        $lfDlg.ShowDialog() | Out-Null
    }
})

# [카드 C-4] DNS 속도 비교 벤치마크 & 최적 DNS 원클릭 적용
$SyncHash.BtnDnsBenchmark.Add_Click({
    Clear-UiLog
    Start-BackgroundTask -ScriptBlock {
        Bg-Progress 15 "주요 공용 DNS 응답 속도(ms) 측정 중..."
        Bg-Log "=== [네트워크] 공용 DNS 응답 속도 벤치마크 시작 (각 4회 Ping) ==="
        try {
            $targets = @(
                @{ Name = "Cloudflare"; Primary = "1.1.1.1";       Secondary = "1.0.0.1" },
                @{ Name = "Google";     Primary = "8.8.8.8";       Secondary = "8.8.4.4" },
                @{ Name = "Quad9";      Primary = "9.9.9.9";       Secondary = "149.112.112.112" },
                @{ Name = "KT DNS";     Primary = "168.126.63.1";  Secondary = "168.126.63.2" }
            )
            $pinger = New-Object System.Net.NetworkInformation.Ping
            $results = @()
            try {
                $step = 0
                foreach ($t in $targets) {
                    if ($SyncHash.CancelRequested) { break }
                    $step++
                    Bg-Progress (15 + $step * 18) "DNS 속도 측정 중: $($t.Name) ($($t.Primary))..."
                    $times = @()
                    for ($i = 0; $i -lt 4; $i++) {
                        try {
                            $rep = $pinger.Send($t.Primary, 1500)
                            if ($rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                                $times += [double]$rep.RoundtripTime
                            }
                        } catch {}
                    }
                    if ($times.Count -gt 0) {
                        $avg = [math]::Round(($times | Measure-Object -Average).Average, 1)
                        $loss = [int]((4 - $times.Count) * 25)
                        $results += [PSCustomObject]@{ Name = $t.Name; Primary = $t.Primary; Secondary = $t.Secondary; AvgMs = $avg; LossPct = $loss }
                        Bg-Log ("  [$($t.Name)] $($t.Primary) -> 평균 ${avg} ms (손실 ${loss}%)")
                    } else {
                        Bg-Log ("  [$($t.Name)] $($t.Primary) -> 응답 없음 (100% 손실)")
                    }
                }
            } finally {
                if ($null -ne $pinger) { $pinger.Dispose() }
            }

            $ranked = @($results | Sort-Object AvgMs)
            if ($ranked.Count -eq 0) {
                Bg-Log "  [주의] 측정 가능한 DNS 응답이 없습니다. 인터넷 연결을 확인하세요."
                Bg-Progress 100 "완료: DNS 응답 없음"
                return
            }

            $best = $ranked[0]
            Bg-Log "=== 추천 최고 속도 DNS: $($best.Name) ($($best.Primary) / $($best.Secondary), 평균 $($best.AvgMs) ms) ==="
            Bg-Progress 100 "완료: 최고 속도 DNS -> $($best.Name) ($($best.AvgMs)ms)"

            $applyBox = @{ Apply = $false }
            $SyncHash.Window.Dispatcher.Invoke([Action]{
                $SyncHash.TxtUtilStatus.Text = "DNS 측정 완료: 1위 $($best.Name) ($($best.Primary), 평균 $($best.AvgMs)ms)"
                $ans = [System.Windows.MessageBox]::Show(
                    "가장 빠른 DNS는 [$($best.Name) - $($best.Primary)] (평균 $($best.AvgMs) ms) 입니다.`n`n현재 활성 네트워크 어댑터에 즉시 적용하시겠습니까?",
                    "DNS 벤치마크 완료", "YesNo", "Question"
                )
                if ($ans -eq "Yes") { $applyBox.Apply = $true }
            })

            if ($applyBox.Apply) {
                $activeAdapters = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq "Up" }
                foreach ($nic in $activeAdapters) {
                    Set-DnsClientServerAddress -InterfaceIndex $nic.InterfaceIndex -ServerAddresses @($best.Primary, $best.Secondary) -ErrorAction SilentlyContinue
                    Bg-Log "  [적용 완료] '$($nic.Name)' DNS -> $($best.Primary), $($best.Secondary)"
                }
                ipconfig /flushdns | Out-Null
            }
        } catch {
            Bg-Log "[오류] DNS 벤치마크 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    }
})

# [카드 D] Windows Update 일시 중지/재개, 다크/라이트 테마, 주간 예약, 고급 편의 적용
$BtnPauseWu14.Add_Click({
    try {
        $wuUx = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
        if (-not (Test-Path $wuUx)) { New-Item -Path $wuUx -Force | Out-Null }
        $startIso = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        $endIso   = (Get-Date).AddDays(14).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        Set-ItemProperty -Path $wuUx -Name "PauseFeatureUpdatesStartTime" -Type String -Value $startIso
        Set-ItemProperty -Path $wuUx -Name "PauseFeatureUpdatesEndTime"   -Type String -Value $endIso
        Set-ItemProperty -Path $wuUx -Name "PauseQualityUpdatesStartTime" -Type String -Value $startIso
        Set-ItemProperty -Path $wuUx -Name "PauseQualityUpdatesEndTime"   -Type String -Value $endIso
        Set-ItemProperty -Path $wuUx -Name "PauseUpdatesStartTime"        -Type String -Value $startIso
        Set-ItemProperty -Path $wuUx -Name "PauseUpdatesExpiryTime"       -Type String -Value $endIso
        Write-UiLog "[Windows Update] 오늘부터 14일간($endIso UTC까지) 업데이트를 일시 중지했습니다."
        Set-UiProgress 100 "완료: Windows Update 14일 일시 중지"
    } catch {
        Write-UiLog "[오류] Windows Update 일시 중지 실패: $($_.Exception.Message)"
    }
})

$BtnResumeWu.Add_Click({
    try {
        $wuUx = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
        foreach ($pName in @("PauseFeatureUpdatesStartTime","PauseFeatureUpdatesEndTime","PauseQualityUpdatesStartTime","PauseQualityUpdatesEndTime","PauseUpdatesStartTime","PauseUpdatesExpiryTime")) {
            Remove-ItemProperty -Path $wuUx -Name $pName -ErrorAction SilentlyContinue
        }
        Write-UiLog "[Windows Update] 일시 중지를 해제하고 업데이트를 즉시 재개했습니다."
        Set-UiProgress 100 "완료: Windows Update 즉시 재개"
    } catch {
        Write-UiLog "[오류] Windows Update 재개 실패: $($_.Exception.Message)"
    }
})

$BtnThemeDark.Add_Click({
    try {
        $pers = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
        if (-not (Test-Path $pers)) { New-Item -Path $pers -Force | Out-Null }
        Set-ItemProperty -Path $pers -Name "AppsUseLightTheme"   -Type DWord -Value 0
        Set-ItemProperty -Path $pers -Name "SystemUsesLightTheme" -Type DWord -Value 0
        Write-UiLog "[테마] Windows 앱 및 시스템 테마를 '다크 모드'로 전환했습니다."
        Set-UiProgress 100 "완료: Windows 다크 모드 적용"
    } catch {
        Write-UiLog "[오류] 다크 모드 전환 실패: $($_.Exception.Message)"
    }
})

$BtnThemeLight.Add_Click({
    try {
        $pers = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
        if (-not (Test-Path $pers)) { New-Item -Path $pers -Force | Out-Null }
        Set-ItemProperty -Path $pers -Name "AppsUseLightTheme"   -Type DWord -Value 1
        Set-ItemProperty -Path $pers -Name "SystemUsesLightTheme" -Type DWord -Value 1
        Write-UiLog "[테마] Windows 앱 및 시스템 테마를 '라이트 모드'로 전환했습니다."
        Set-UiProgress 100 "완료: Windows 라이트 모드 적용"
    } catch {
        Write-UiLog "[오류] 라이트 모드 전환 실패: $($_.Exception.Message)"
    }
})

$BtnRegSchedTask.Add_Click({
    try {
        if (-not (Test-Path $BackupRootDir)) { New-Item -Path $BackupRootDir -ItemType Directory -Force | Out-Null }
        $maintScriptPath = Join-Path $BackupRootDir "WeeklyMaint.ps1"
        $maintCode = @'
$ErrorActionPreference = 'SilentlyContinue'
foreach ($dir in @($env:TEMP, "$env:SystemRoot\Temp")) {
    if (Test-Path $dir) { Get-ChildItem -Path $dir -Force | Remove-Item -Recurse -Force }
}
$ssdDisks = Get-PhysicalDisk | Where-Object { $_.MediaType -eq "SSD" }
foreach ($disk in $ssdDisks) {
    Get-Partition -DiskNumber $disk.DeviceId | Where-Object { $_.DriveLetter } | ForEach-Object {
        Optimize-Volume -DriveLetter $_.DriveLetter -ReTrim
    }
}
'@
        Set-Content -Path $maintScriptPath -Value $maintCode -Encoding UTF8
        $action   = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$maintScriptPath`""
        $trigger  = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 10:00AM
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
        Register-ScheduledTask -TaskName "Win11_Optimizer_WeeklyMaint" -Action $action -Trigger $trigger -Settings $settings -RunLevel Highest -Force | Out-Null
        Update-SchedulerStatus
        Write-UiLog "[정기 예약] 매주 일요일 10:00 자동 캐시 정리 + SSD TRIM 작업이 등록되었습니다."
        [System.Windows.MessageBox]::Show("Windows 작업 스케줄러에 주간 자동 정리(매주 일요일 10:00)를 등록했습니다.", "정기 예약 완료", "OK", "Information")
    } catch {
        Write-UiLog "[오류] 정기 예약 등록 실패: $($_.Exception.Message)"
    }
})

$BtnUnregSchedTask.Add_Click({
    try {
        Unregister-ScheduledTask -TaskName "Win11_Optimizer_WeeklyMaint" -Confirm:$false -ErrorAction Stop
        Update-SchedulerStatus
        Write-UiLog "[정기 예약] 주간 자동 정리 예약 작업(Win11_Optimizer_WeeklyMaint)을 해제했습니다."
    } catch {
        Update-SchedulerStatus
        Write-UiLog "[안내] 등록된 주간 예약 작업이 없거나 이미 해제되었습니다."
    }
})

$SyncHash.BtnApplyAdvTweaks.Add_Click({
    $doWu     = [bool]$ChkBlockWuReboot.IsChecked
    $doUsb    = [bool]$ChkUsbNoSuspend.IsChecked
    $doVis    = [bool]$ChkVisualPerf.IsChecked
    $doChrome = [bool]$ChkChromeMemTight.IsChecked
    if (-not $doWu -and -not $doUsb -and -not $doVis -and -not $doChrome) {
        [System.Windows.MessageBox]::Show("카드 [D]에서 적용할 고급 편의 항목을 1개 이상 선택해 주세요.", "안내", "OK", "Warning")
        return
    }

    Clear-UiLog
    Start-BackgroundTask -Parameters @{ BlockWuReboot = $doWu; UsbNoSuspend = $doUsb; VisualPerf = $doVis; ChromeMemTight = $doChrome } -ScriptBlock {
        Bg-Progress 15 "Windows 11 고급 편의 항목 적용 중..."
        Bg-Log "=== [고급 편의] 선택한 Windows 11 고급 편의 설정 적용 시작 ==="
        try {
            if ($Params.BlockWuReboot -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 30 "[1/4] Windows Update 강제 자동 재부팅 차단 중..."
                $auPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
                if (-not (Test-Path $auPath)) { New-Item -Path $auPath -Force | Out-Null }
                Set-ItemProperty -Path $auPath -Name "NoAutoRebootWithLoggedOnUsers" -Type DWord -Value 1
                Bg-Log "  [완료] 로그인 중 Windows Update 강제 자동 재부팅 차단 적용 완료."
            }

            if ($Params.UsbNoSuspend -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 52 "[2/4] USB 선택적 절전 해제 적용 중..."
                powercfg /SETACVALUEINDEX SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 | Out-Null
                powercfg /SETDCVALUEINDEX SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 | Out-Null
                powercfg /SETACTIVE SCHEME_CURRENT | Out-Null
                Bg-Log "  [완료] 현재 전원 계획의 USB 선택적 절전 해제 완료."
            }

            if ($Params.VisualPerf -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 72 "[3/4] 시각 효과 성능 우선 모드 적용 중..."
                $persPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
                if (-not (Test-Path $persPath)) { New-Item -Path $persPath -Force | Out-Null }
                Set-ItemProperty -Path $persPath -Name "EnableTransparency" -Type DWord -Value 0 -ErrorAction SilentlyContinue
                $wmPath = "HKCU:\Control Panel\Desktop\WindowMetrics"
                if (-not (Test-Path $wmPath)) { New-Item -Path $wmPath -Force | Out-Null }
                Set-ItemProperty -Path $wmPath -Name "MinAnimate" -Type String -Value "0" -ErrorAction SilentlyContinue
                $vePath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects"
                if (-not (Test-Path $vePath)) { New-Item -Path $vePath -Force | Out-Null }
                Set-ItemProperty -Path $vePath -Name "VisualFXSetting" -Type DWord -Value 2 -ErrorAction SilentlyContinue
                Bg-Log "  [완료] 투명도 효과 및 창 애니메이션 최소화(성능 우선) 적용 완료."
            }

            if ($Params.ChromeMemTight -and (-not $SyncHash.CancelRequested)) {
                Bg-Progress 90 "[4/4] Google Chrome 메모리 타이트 관리 정책 적용 중..."
                $chromePol = "HKLM:\SOFTWARE\Policies\Google\Chrome"
                if (-not (Test-Path $chromePol)) { New-Item -Path $chromePol -Force | Out-Null }
                Set-ItemProperty -Path $chromePol -Name "HighEfficiencyModeEnabled" -Type DWord -Value 1 -ErrorAction Stop
                Set-ItemProperty -Path $chromePol -Name "HighEfficiencyModeTimeBeforeDiscardInMinutes" -Type DWord -Value 5 -ErrorAction Stop
                Set-ItemProperty -Path $chromePol -Name "MemorySaverModeSavings" -Type DWord -Value 2 -ErrorAction Stop
                Set-ItemProperty -Path $chromePol -Name "BackgroundModeEnabled" -Type DWord -Value 0 -ErrorAction Stop
                Set-ItemProperty -Path $chromePol -Name "NetworkPredictionOptions" -Type DWord -Value 2 -ErrorAction Stop
                Set-ItemProperty -Path $chromePol -Name "TabDiscardingEnabled" -Type DWord -Value 1 -ErrorAction Stop
                Bg-Log "  [완료] Chrome 메모리 타이트 관리 적용: 메모리 세이버 최대(2), 5분 비활성 탭 절전, 백그라운드 앱 차단, 프리로드 비활성화."
            }

            Bg-Progress 100 "완료: Windows 11 고급 편의 항목 적용 종료"
            Bg-Log "=== 고급 편의 항목 적용이 완료되었습니다! (3번 탭에서 언제든 복원 가능) ==="
            $SyncHash.AdvTweaksDoneChrome = [bool]$Params.ChromeMemTight
            $SyncHash.AdvTweaksDone = $true
        } catch {
            $SyncHash.AdvTweaksDone = $false
            Bg-Log "[오류] 고급 편의 적용 실패: $($_.Exception.Message)"
            Bg-Progress 0 "오류 발생"
        }
    } -OnCompleted {
        Update-OptimizationStatusBadges
        if ($SyncHash.AdvTweaksDone) {
            $SyncHash.AdvTweaksDone = $false
            $chromeNote = if ($SyncHash.AdvTweaksDoneChrome) { "`n`n※ Chrome 메모리 타이트 정책은 실행 중인 Chrome을 완전히 종료 후 다시 열면 즉시 적용됩니다." } else { "" }
            $SyncHash.AdvTweaksDoneChrome = $false
            [System.Windows.MessageBox]::Show("선택한 Windows 11 고급 편의 항목 적용이 완료되었습니다!$chromeNote", "적용 완료", "OK", "Information")
        }
    }
})

# ==============================================================================
# [카드 C-5] 네트워크 포트 / 방화벽 규칙 관리자 (조회 · 프리셋 · 안전 추가/토글/제거)
# ==============================================================================
function Test-ValidPortSpec {
    param([string]$PortSpec)
    if ([string]::IsNullOrWhiteSpace($PortSpec)) { return $false }
    $s = $PortSpec.Trim()
    if ($s -match '^(\d{1,5})$') {
        [int]$p = 0
        if ([int]::TryParse($Matches[1], [ref]$p)) {
            return ($p -ge 1 -and $p -le 65535)
        }
        return $false
    }
    if ($s -match '^(\d{1,5})-(\d{1,5})$') {
        [int]$p1 = 0
        [int]$p2 = 0
        if ([int]::TryParse($Matches[1], [ref]$p1) -and [int]::TryParse($Matches[2], [ref]$p2)) {
            return ($p1 -ge 1 -and $p2 -le 65535 -and $p1 -le $p2)
        }
        return $false
    }
    return $false
}

function Get-FirewallPresetCatalog {
    return @(
        [PSCustomObject]@{
            Name        = "Win11Opt_Block_In_SMB_445"
            RuleName    = "Win11Opt_Block_In_SMB_445"
            DisplayName = "Win11Opt: 인바운드 SMB(445) 차단"
            Direction   = "Inbound"
            Action      = "Block"
            RuleAction  = "Block"
            Protocol    = "TCP"
            LocalPort   = "445"
            Group       = "Win11_Optimizer_Pro"
            Recommended = $true
            Description = "외부 SMB 랜섬웨어/파일 공유 악용 포트(TCP 445) 인바운드 차단"
        },
        [PSCustomObject]@{
            Name        = "Win11Opt_Block_In_NetBIOS_135_139"
            RuleName    = "Win11Opt_Block_In_NetBIOS_135_139"
            DisplayName = "Win11Opt: 인바운드 NetBIOS/RPC(135-139) 차단"
            Direction   = "Inbound"
            Action      = "Block"
            RuleAction  = "Block"
            Protocol    = "TCP"
            LocalPort   = "135-139"
            Group       = "Win11_Optimizer_Pro"
            Recommended = $true
            Description = "레거시 NetBIOS 및 RPC TCP 포트(135-139) 인바운드 차단"
        },
        [PSCustomObject]@{
            Name        = "Win11Opt_Block_In_NetBIOS_UDP_137_138"
            RuleName    = "Win11Opt_Block_In_NetBIOS_UDP_137_138"
            DisplayName = "Win11Opt: 인바운드 NetBIOS UDP(137-138) 차단"
            Direction   = "Inbound"
            Action      = "Block"
            RuleAction  = "Block"
            Protocol    = "UDP"
            LocalPort   = "137-138"
            Group       = "Win11_Optimizer_Pro"
            Recommended = $true
            Description = "레거시 NetBIOS UDP 브로드캐스트 포트(137-138) 인바운드 차단"
        },
        [PSCustomObject]@{
            Name        = "Win11Opt_Block_In_Telnet_23"
            RuleName    = "Win11Opt_Block_In_Telnet_23"
            DisplayName = "Win11Opt: 인바운드 Telnet(23) 차단"
            Direction   = "Inbound"
            Action      = "Block"
            RuleAction  = "Block"
            Protocol    = "TCP"
            LocalPort   = "23"
            Group       = "Win11_Optimizer_Pro"
            Recommended = $true
            Description = "비암호화 Telnet(TCP 23) 인바운드 접속 차단"
        },
        [PSCustomObject]@{
            Name        = "Win11Opt_Block_In_RDP_3389"
            RuleName    = "Win11Opt_Block_In_RDP_3389"
            DisplayName = "Win11Opt: 인바운드 원격 데스크톱(3389) 차단"
            Direction   = "Inbound"
            Action      = "Block"
            RuleAction  = "Block"
            Protocol    = "TCP"
            LocalPort   = "3389"
            Group       = "Win11_Optimizer_Pro"
            Recommended = $false
            Description = "원격 데스크톱(RDP 3389) 미사용 시 인바운드 차단 (선택)"
        }
    )
}

function Invoke-FirewallRuleOperation {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("Add","Enable","Disable","Remove")][string]$Action,
        [Alias("Name")][string]$RuleName = "",
        [string]$DisplayName = "",
        [ValidateSet("Inbound","Outbound")][string]$Direction = "Inbound",
        [ValidateSet("Block","Allow")][string]$RuleAction = "Block",
        [ValidateSet("TCP","UDP")][string]$Protocol = "TCP",
        [Alias("Port")][string]$LocalPort = "",
        [string]$Group = "Win11_Optimizer_Pro",
        [switch]$AllowUnmanaged,
        [switch]$DryRun,
        [scriptblock]$RuleCallback = $null,
        [scriptblock]$Logger = $null
    )

    $writeLog = {
        param([string]$msg)
        if ($null -ne $Logger) { & $Logger $msg }
        elseif (Get-Command "Write-UiLog" -ErrorAction SilentlyContinue) { Write-UiLog $msg }
    }

    $finalName = if ($null -ne $RuleName) { $RuleName.Trim() } else { "" }
    $portNorm = if ($null -ne $LocalPort) { $LocalPort.Trim() } else { "" }

    if ($Action -eq "Add") {
        if (-not (Test-ValidPortSpec $portNorm)) {
            $err = "유효하지 않은 포트 번호 또는 범위입니다: '$LocalPort' (1~65535 또는 시작-끝 형식)"
            & $writeLog "[오류] $err"
            return [PSCustomObject]@{
                Success = $false; DryRun = [bool]$DryRun; Action = $Action
                RuleName = $finalName; Group = $Group; Error = $err
            }
        }
        if ([string]::IsNullOrWhiteSpace($finalName)) {
            $finalName = "Win11Opt_${RuleAction}_${Direction}_${Protocol}_" + ($portNorm -replace '-', '_')
        } elseif ($finalName -notlike "Win11Opt_*") {
            $finalName = "Win11Opt_" + $finalName
        }
        if ([string]::IsNullOrWhiteSpace($DisplayName)) {
            $DisplayName = "Win11Opt: $Direction $RuleAction $Protocol $portNorm"
        }
    } else {
        if ([string]::IsNullOrWhiteSpace($finalName)) {
            $err = "방화벽 작업('$Action')에 필요한 규칙 이름이 비어 있습니다."
            & $writeLog "[오류] $err"
            return [PSCustomObject]@{
                Success = $false; DryRun = [bool]$DryRun; Action = $Action
                RuleName = $finalName; Group = $Group; Error = $err
            }
        }
        if ($Action -eq "Remove" -and (-not $AllowUnmanaged) -and ($finalName -notlike "Win11Opt_*")) {
            $err = "안전 정책상 'Win11Opt_' 접두사가 없는 규칙('$finalName')은 삭제할 수 없습니다."
            & $writeLog "[차단] $err"
            return [PSCustomObject]@{
                Success = $false; DryRun = [bool]$DryRun; Action = $Action
                RuleName = $finalName; Group = $Group; Error = $err
            }
        }
    }

    $opInfo = [PSCustomObject]@{
        Success     = $true
        DryRun      = [bool]$DryRun
        Action      = $Action
        RuleName    = $finalName
        DisplayName = $DisplayName
        Direction   = $Direction
        RuleAction  = $RuleAction
        Protocol    = $Protocol
        LocalPort   = $portNorm
        Group       = $Group
        Error       = $null
    }

    if ($DryRun) {
        & $writeLog "[DryRun][방화벽 $Action 예정] $finalName ($Direction $RuleAction $Protocol $portNorm, Group=$Group)"
        return $opInfo
    }

    try {
        if ($null -ne $RuleCallback) {
            & $RuleCallback $opInfo
        } else {
            switch ($Action) {
                "Add" {
                    $existing = Get-NetFirewallRule -Name $finalName -ErrorAction SilentlyContinue
                    if ($null -ne $existing) {
                        Remove-NetFirewallRule -Name $finalName -ErrorAction SilentlyContinue
                    }
                    New-NetFirewallRule -Name $finalName -DisplayName $DisplayName `
                        -Direction $Direction -Action $RuleAction -Protocol $Protocol `
                        -LocalPort $portNorm -Group $Group -Profile Any -Enabled True -ErrorAction Stop | Out-Null
                }
                "Enable" {
                    Enable-NetFirewallRule -Name $finalName -ErrorAction Stop
                }
                "Disable" {
                    Disable-NetFirewallRule -Name $finalName -ErrorAction Stop
                }
                "Remove" {
                    Remove-NetFirewallRule -Name $finalName -ErrorAction Stop
                }
            }
        }
        & $writeLog "[방화벽] $Action 완료: $finalName ($Direction $RuleAction $Protocol $portNorm)"
        return $opInfo
    } catch {
        $err = $_.Exception.Message
        & $writeLog "[오류] 방화벽 $Action 실패 ($finalName): $err"
        return [PSCustomObject]@{
            Success = $false; DryRun = $false; Action = $Action
            RuleName = $finalName; Group = $Group; Error = $err
        }
    }
}

function Get-ListeningPortSnapshot {
    $procMap = @{}
    try {
        foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
            $procMap[[int]$p.Id] = [string]$p.ProcessName
        }
    } catch {}

    $rows = @()
    if (Get-Command "Get-NetTCPConnection" -ErrorAction SilentlyContinue) {
        try {
            $tcps = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue
            foreach ($c in $tcps) {
                $pidInt = [int]$c.OwningProcess
                $pName = if ($procMap.ContainsKey($pidInt)) { $procMap[$pidInt] } else { "PID:$pidInt" }
                $rows += [PSCustomObject]@{
                    Protocol     = "TCP"
                    LocalAddress = [string]$c.LocalAddress
                    LocalPort    = [int]$c.LocalPort
                    State        = [string]$c.State
                    PID          = $pidInt
                    ProcessName  = $pName
                }
            }
        } catch {}
    }
    if (Get-Command "Get-NetUDPEndpoint" -ErrorAction SilentlyContinue) {
        try {
            $udps = Get-NetUDPEndpoint -ErrorAction SilentlyContinue
            foreach ($u in $udps) {
                $pidInt = [int]$u.OwningProcess
                $pName = if ($procMap.ContainsKey($pidInt)) { $procMap[$pidInt] } else { "PID:$pidInt" }
                $rows += [PSCustomObject]@{
                    Protocol     = "UDP"
                    LocalAddress = [string]$u.LocalAddress
                    LocalPort    = [int]$u.LocalPort
                    State        = "Bound"
                    PID          = $pidInt
                    ProcessName  = $pName
                }
            }
        } catch {}
    }

    return @($rows | Sort-Object LocalPort, Protocol, LocalAddress)
}

function Get-ManagedFirewallRulesSnapshot {
    param([bool]$OnlyManaged = $true)
    $rows = @()
    if (-not (Get-Command "Get-NetFirewallRule" -ErrorAction SilentlyContinue)) { return $rows }

    $pfMap = @{}
    if (Get-Command "Get-NetFirewallPortFilter" -ErrorAction SilentlyContinue) {
        try {
            foreach ($pf in (Get-NetFirewallPortFilter -ErrorAction SilentlyContinue)) {
                if ($null -ne $pf -and (-not [string]::IsNullOrWhiteSpace($pf.InstanceID))) {
                    $pfMap[$pf.InstanceID] = $pf
                }
            }
        } catch {}
    }

    try {
        $allRules = Get-NetFirewallRule -ErrorAction SilentlyContinue
        foreach ($r in $allRules) {
            if ($null -eq $r) { continue }
            $isManaged = (($r.Name -like "Win11Opt_*") -or ($r.Group -eq "Win11_Optimizer_Pro"))
            if ($OnlyManaged -and (-not $isManaged)) { continue }

            $proto = "Any"
            $port  = "Any"
            if ($pfMap.ContainsKey($r.Name)) {
                $pf = $pfMap[$r.Name]
                if (-not [string]::IsNullOrWhiteSpace($pf.Protocol)) { $proto = [string]$pf.Protocol }
                if (-not [string]::IsNullOrWhiteSpace($pf.LocalPort)) { $port = [string]$pf.LocalPort }
            }

            $rows += [PSCustomObject]@{
                Name        = [string]$r.Name
                DisplayName = [string]$r.DisplayName
                Direction   = [string]$r.Direction
                Action      = [string]$r.Action
                Enabled     = [string]$r.Enabled
                Protocol    = $proto
                LocalPort   = $port
                Group       = [string]$r.Group
                IsManaged   = $isManaged
            }
        }
    } catch {}

    return @($rows | Sort-Object Name)
}

$SyncHash.BtnFirewallManager.Add_Click({
    if ($SyncHash.IsRunning) {
        [System.Windows.MessageBox]::Show("다른 백그라운드 작업이 실행 중입니다. 완료 후 이용해 주세요.", "안내", "OK", "Warning")
        return
    }

    [xml]$fwXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="네트워크 포트 · 방화벽 규칙 관리자 (Win11_Optimizer_Pro)"
        Height="600" Width="920" MinHeight="500" MinWidth="780" WindowStartupLocation="CenterOwner"
        Background="{DynamicResource BrushWindowBg}" Foreground="{DynamicResource BrushTextPrimary}" FontFamily="Malgun Gothic">
    <Grid Margin="14">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="수신 대기 포트(TCP/UDP) 점검 및 방화벽 규칙 안전 관리" FontSize="14.5" FontWeight="Bold" Foreground="{DynamicResource BrushTextPrimary}"/>
            <TextBlock Text="추가되는 규칙은 'Win11Opt_' 접두사 및 'Win11_Optimizer_Pro' 그룹으로 격리 관리되며, 3번 탭에서 한 번에 모두 제거할 수 있습니다."
                       FontSize="11.5" Foreground="{DynamicResource BrushTextSecondary}" Margin="0,3,0,0" TextWrapping="Wrap"/>
        </StackPanel>

        <TabControl Grid.Row="1">
            <TabItem Header=" 1. 활성 수신 포트 (Listening TCP/UDP) ">
                <Grid Margin="10">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>
                    <Grid Grid.Row="0" Margin="0,0,0,8">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock x:Name="TxtPortSummary" Grid.Column="0" Text="수신 대기 중인 TCP/UDP 포트 목록을 확인합니다." VerticalAlignment="Center"
                                   Foreground="{DynamicResource BrushTextSecondary}" FontSize="11.5"/>
                        <Button x:Name="BtnFwRefreshPorts" Grid.Column="1" Content="포트 새로고침" Width="100" Height="28"
                                Background="{DynamicResource BrushTintTealBg}" Foreground="{DynamicResource BrushTintTealFg}" FontWeight="Bold" FontSize="11.5"/>
                    </Grid>
                    <ListView x:Name="LstListeningPorts" Grid.Row="1" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" Background="{DynamicResource BrushTabActiveBg}">
                        <ListView.View>
                            <GridView>
                                <GridViewColumn Header="프로토콜" Width="76" DisplayMemberBinding="{Binding Protocol}"/>
                                <GridViewColumn Header="로컬 주소" Width="190" DisplayMemberBinding="{Binding LocalAddress}"/>
                                <GridViewColumn Header="포트" Width="82" DisplayMemberBinding="{Binding LocalPort}"/>
                                <GridViewColumn Header="상태" Width="92" DisplayMemberBinding="{Binding State}"/>
                                <GridViewColumn Header="PID" Width="74" DisplayMemberBinding="{Binding PID}"/>
                                <GridViewColumn Header="프로세스 이름" Width="280" DisplayMemberBinding="{Binding ProcessName}"/>
                            </GridView>
                        </ListView.View>
                    </ListView>
                </Grid>
            </TabItem>

            <TabItem Header=" 2. 방화벽 규칙 관리 (Win11Opt_) ">
                <Grid Margin="10">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <Border Grid.Row="0" Background="{DynamicResource BrushCardBg}" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" CornerRadius="6" Padding="10" Margin="0,0,0,8">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <StackPanel Grid.Column="0" Orientation="Horizontal">
                                <Button x:Name="BtnFwPresetSafe" Content="위험 포트 일괄 차단 (SMB·NetBIOS·Telnet)" Height="28" Padding="10,0" Margin="0,0,8,0"
                                        Background="{DynamicResource BrushTintBlueBg}" Foreground="{DynamicResource BrushTintBlueFg}" FontWeight="Bold" FontSize="11.5"/>
                                <CheckBox x:Name="ChkFwOnlyManaged" Content="Win11Opt_ 관리 규칙만 보기" IsChecked="True" VerticalAlignment="Center" FontSize="11.5"/>
                            </StackPanel>
                            <Button x:Name="BtnFwRefreshRules" Grid.Column="1" Content="규칙 새로고침" Width="96" Height="28"
                                    Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontWeight="SemiBold" FontSize="11.5"/>
                        </Grid>
                    </Border>

                    <Border Grid.Row="1" Background="{DynamicResource BrushCardBg}" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" CornerRadius="6" Padding="10" Margin="0,0,0,8">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="180"/>
                                <ColumnDefinition Width="100"/>
                                <ColumnDefinition Width="88"/>
                                <ColumnDefinition Width="82"/>
                                <ColumnDefinition Width="110"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <StackPanel Grid.Column="0" Margin="0,0,6,0">
                                <TextBlock Text="규칙 이름 (자동 Win11Opt_)" FontSize="10.5" Foreground="{DynamicResource BrushTextMuted}" Margin="0,0,0,2"/>
                                <TextBox x:Name="TxtFwRuleName" Height="26" FontSize="11.5"/>
                            </StackPanel>
                            <StackPanel Grid.Column="1" Margin="0,0,6,0">
                                <TextBlock Text="방향" FontSize="10.5" Foreground="{DynamicResource BrushTextMuted}" Margin="0,0,0,2"/>
                                <ComboBox x:Name="CmbFwDirection" Height="26" SelectedIndex="0" FontSize="11.5">
                                    <ComboBoxItem Content="Inbound"/>
                                    <ComboBoxItem Content="Outbound"/>
                                </ComboBox>
                            </StackPanel>
                            <StackPanel Grid.Column="2" Margin="0,0,6,0">
                                <TextBlock Text="동작" FontSize="10.5" Foreground="{DynamicResource BrushTextMuted}" Margin="0,0,0,2"/>
                                <ComboBox x:Name="CmbFwAction" Height="26" SelectedIndex="0" FontSize="11.5">
                                    <ComboBoxItem Content="Block"/>
                                    <ComboBoxItem Content="Allow"/>
                                </ComboBox>
                            </StackPanel>
                            <StackPanel Grid.Column="3" Margin="0,0,6,0">
                                <TextBlock Text="프로토콜" FontSize="10.5" Foreground="{DynamicResource BrushTextMuted}" Margin="0,0,0,2"/>
                                <ComboBox x:Name="CmbFwProtocol" Height="26" SelectedIndex="0" FontSize="11.5">
                                    <ComboBoxItem Content="TCP"/>
                                    <ComboBoxItem Content="UDP"/>
                                </ComboBox>
                            </StackPanel>
                            <StackPanel Grid.Column="4" Margin="0,0,6,0">
                                <TextBlock Text="포트 (예: 8080, 135-139)" FontSize="10.5" Foreground="{DynamicResource BrushTextMuted}" Margin="0,0,0,2"/>
                                <TextBox x:Name="TxtFwPort" Height="26" FontSize="11.5"/>
                            </StackPanel>
                            <Button x:Name="BtnFwAddRule" Grid.Column="6" Content="규칙 추가" Width="92" Height="28" VerticalAlignment="Bottom"
                                    Background="{DynamicResource BrushAccentPrimary}" Foreground="{DynamicResource BrushAccentForeground}" FontWeight="Bold" FontSize="11.5"/>
                        </Grid>
                    </Border>

                    <ListView x:Name="LstFwRules" Grid.Row="2" BorderBrush="{DynamicResource BrushCardBorder}" BorderThickness="1" Background="{DynamicResource BrushTabActiveBg}">
                        <ListView.View>
                            <GridView>
                                <GridViewColumn Header="규칙 이름" Width="210" DisplayMemberBinding="{Binding Name}"/>
                                <GridViewColumn Header="방향" Width="76" DisplayMemberBinding="{Binding Direction}"/>
                                <GridViewColumn Header="동작" Width="68" DisplayMemberBinding="{Binding Action}"/>
                                <GridViewColumn Header="활성" Width="64" DisplayMemberBinding="{Binding Enabled}"/>
                                <GridViewColumn Header="프로토콜" Width="68" DisplayMemberBinding="{Binding Protocol}"/>
                                <GridViewColumn Header="포트" Width="90" DisplayMemberBinding="{Binding LocalPort}"/>
                                <GridViewColumn Header="표시 이름" Width="230" DisplayMemberBinding="{Binding DisplayName}"/>
                            </GridView>
                        </ListView.View>
                    </ListView>

                    <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,8,0,0">
                        <Button x:Name="BtnFwEnableRule" Content="선택 규칙 켜기" Width="105" Height="28" Margin="0,0,6,0"
                                Background="{DynamicResource BrushTintGreenBg}" Foreground="{DynamicResource BrushTintGreenFg}" FontWeight="Bold" FontSize="11.5"/>
                        <Button x:Name="BtnFwDisableRule" Content="선택 규칙 끄기" Width="105" Height="28" Margin="0,0,6,0"
                                Background="{DynamicResource BrushTintAmberBg}" Foreground="{DynamicResource BrushTintAmberFg}" FontWeight="Bold" FontSize="11.5"/>
                        <Button x:Name="BtnFwRemoveRule" Content="선택 규칙 삭제 (Win11Opt_)" Width="168" Height="28"
                                Background="{DynamicResource BrushTintDangerBg}" Foreground="{DynamicResource BrushTintDangerFg}" FontWeight="Bold" FontSize="11.5"/>
                    </StackPanel>
                </Grid>
            </TabItem>
        </TabControl>

        <Grid Grid.Row="2" Margin="0,10,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBlock x:Name="TxtFwStatus" Grid.Column="0" Text="준비 완료: 포트 조회 또는 방화벽 규칙 작업을 선택하세요."
                       VerticalAlignment="Center" Foreground="{DynamicResource BrushTextSecondary}" FontSize="11.5"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal">
                <Button x:Name="BtnFwCancel" Content="작업 중지" Width="82" Height="32" Margin="0,0,8,0" IsEnabled="False"
                        Background="{DynamicResource BrushTintDangerBg}" Foreground="{DynamicResource BrushTintDangerFg}" FontWeight="Bold"/>
                <Button x:Name="BtnFwClose" Content="닫기" Width="74" Height="32"
                        Background="{DynamicResource BrushControlBg}" Foreground="{DynamicResource BrushTextPrimary}" FontWeight="SemiBold"/>
            </StackPanel>
        </Grid>
    </Grid>
</Window>
"@

    $fwRdr = New-Object System.Xml.XmlNodeReader $fwXaml
    $fwDlg = [Windows.Markup.XamlReader]::Load($fwRdr)
    $fwDlg.Owner = $window
    Apply-WindowTheme $fwDlg $script:CurrentAppTheme

    $txtPortSummary   = $fwDlg.FindName("TxtPortSummary")
    $btnRefreshPorts  = $fwDlg.FindName("BtnFwRefreshPorts")
    $lstPorts         = $fwDlg.FindName("LstListeningPorts")
    $btnPresetSafe    = $fwDlg.FindName("BtnFwPresetSafe")
    $chkOnlyManaged   = $fwDlg.FindName("ChkFwOnlyManaged")
    $btnRefreshRules  = $fwDlg.FindName("BtnFwRefreshRules")
    $txtRuleName      = $fwDlg.FindName("TxtFwRuleName")
    $cmbDirection     = $fwDlg.FindName("CmbFwDirection")
    $cmbAction        = $fwDlg.FindName("CmbFwAction")
    $cmbProtocol      = $fwDlg.FindName("CmbFwProtocol")
    $txtPort          = $fwDlg.FindName("TxtFwPort")
    $btnAddRule       = $fwDlg.FindName("BtnFwAddRule")
    $lstRules         = $fwDlg.FindName("LstFwRules")
    $btnEnableRule    = $fwDlg.FindName("BtnFwEnableRule")
    $btnDisableRule   = $fwDlg.FindName("BtnFwDisableRule")
    $btnRemoveRule    = $fwDlg.FindName("BtnFwRemoveRule")
    $txtFwStatus      = $fwDlg.FindName("TxtFwStatus")
    $btnFwCancel      = $fwDlg.FindName("BtnFwCancel")
    $btnFwClose       = $fwDlg.FindName("BtnFwClose")

    $loadPorts = {
        $pRows = @(Get-ListeningPortSnapshot)
        $lstPorts.ItemsSource = $pRows
        $txtPortSummary.Text = "현재 수신 대기 중인 TCP/UDP 포트: $($pRows.Count)개"
    }
    $loadRules = {
        $onlyM = ($chkOnlyManaged.IsChecked -eq $true)
        $rRows = @(Get-ManagedFirewallRulesSnapshot -OnlyManaged $onlyM)
        $lstRules.ItemsSource = $rRows
    }

    & $loadPorts
    & $loadRules

    $btnRefreshPorts.Add_Click({ & $loadPorts })
    $btnRefreshRules.Add_Click({ & $loadRules })
    $chkOnlyManaged.Add_Checked({ & $loadRules })
    $chkOnlyManaged.Add_Unchecked({ & $loadRules })

    $setFwModalBusy = {
        param([bool]$busy)
        $btnPresetSafe.IsEnabled   = (-not $busy)
        $btnRefreshRules.IsEnabled = (-not $busy)
        $btnRefreshPorts.IsEnabled = (-not $busy)
        $btnAddRule.IsEnabled      = (-not $busy)
        $btnEnableRule.IsEnabled   = (-not $busy)
        $btnDisableRule.IsEnabled  = (-not $busy)
        $btnRemoveRule.IsEnabled   = (-not $busy)
        $btnFwClose.IsEnabled      = (-not $busy)
        $btnFwCancel.IsEnabled     = $busy
    }

    $runFwOpsAsync = {
        param([object[]]$Ops, [string]$BannerText)
        if ($SyncHash.IsRunning) {
            [System.Windows.MessageBox]::Show("이미 다른 작업이 실행 중입니다.", "안내", "OK", "Warning")
            return
        }
        & $setFwModalBusy $true
        $txtFwStatus.Text = $BannerText

        $fwParams = @{
            Ops              = $Ops
            Banner           = $BannerText
            OnlyManaged      = ($chkOnlyManaged.IsChecked -eq $true)
            FnPortValid      = ${function:Test-ValidPortSpec}.ToString()
            FnFwOp           = ${function:Invoke-FirewallRuleOperation}.ToString()
            FnRulesSnap      = ${function:Get-ManagedFirewallRulesSnapshot}.ToString()
            Modal            = $fwDlg
            LstRules         = $lstRules
            TxtStatus        = $txtFwStatus
            BtnPresetSafe    = $btnPresetSafe
            BtnRefreshRules  = $btnRefreshRules
            BtnRefreshPorts  = $btnRefreshPorts
            BtnAddRule       = $btnAddRule
            BtnEnableRule    = $btnEnableRule
            BtnDisableRule   = $btnDisableRule
            BtnRemoveRule    = $btnRemoveRule
            BtnFwCancel      = $btnFwCancel
            BtnFwClose       = $btnFwClose
            ChkOnlyManaged   = $chkOnlyManaged
        }

        Start-BackgroundTask -Parameters $fwParams -ScriptBlock {
            Bg-Progress 15 $Params.Banner
            Bg-Log "=== [방화벽] $($Params.Banner) ==="
            $okCnt = 0
            $failCnt = 0
            $cancelled = $false
            $newRules = $null
            try {
                New-Item -Path Function:\Test-ValidPortSpec -Value ([scriptblock]::Create($Params.FnPortValid)) -Force | Out-Null
                New-Item -Path Function:\Invoke-FirewallRuleOperation -Value ([scriptblock]::Create($Params.FnFwOp)) -Force | Out-Null
                New-Item -Path Function:\Get-ManagedFirewallRulesSnapshot -Value ([scriptblock]::Create($Params.FnRulesSnap)) -Force | Out-Null

                $idx = 0
                $tot = $Params.Ops.Count
                foreach ($op in $Params.Ops) {
                    if ($SyncHash.CancelRequested) {
                        $cancelled = $true
                        Bg-Log "[중지됨] 사용자 요청으로 방화벽 규칙 작업이 중단되었습니다."
                        break
                    }
                    $idx++
                    $pct = 15 + [int](($idx / [Math]::Max(1, $tot)) * 75)
                    Bg-Progress $pct "방화벽 작업 처리 중 ($idx/$tot)..."

                    $r = Invoke-FirewallRuleOperation -Action $op.Action -RuleName $op.RuleName -DisplayName $op.DisplayName `
                        -Direction $op.Direction -RuleAction $op.RuleAction -Protocol $op.Protocol `
                        -LocalPort $op.LocalPort -Group "Win11_Optimizer_Pro" -Logger { param($m) Bg-Log $m }
                    if ($r.Success) { $okCnt++ } else { $failCnt++ }
                }

                if ($cancelled) {
                    Bg-Progress 0 "작업 중지됨"
                } else {
                    Bg-Progress 100 "완료: 방화벽 작업 성공 ${okCnt}건 / 실패 ${failCnt}건"
                }
                $onlyM = $Params.OnlyManaged
                $newRules = @(Get-ManagedFirewallRulesSnapshot -OnlyManaged $onlyM)
            } catch {
                Bg-Log "[오류] 방화벽 작업 중 예외: $($_.Exception.Message)"
                Bg-Progress 0 "오류 발생"
            } finally {
                $SyncHash.FwModalResult = @{
                    NewRules  = $newRules
                    OkCnt     = $okCnt
                    FailCnt   = $failCnt
                    Cancelled = $cancelled
                }
            }
        } -OnCompleted {
            $fwRes = $SyncHash.FwModalResult
            $SyncHash.FwModalResult = $null
            if ($null -ne $fwDlg -and $fwDlg.IsVisible) {
                if ($null -ne $fwRes -and $null -ne $fwRes.NewRules) {
                    $lstRules.ItemsSource = $fwRes.NewRules
                }
                $btnPresetSafe.IsEnabled   = $true
                $btnRefreshRules.IsEnabled = $true
                $btnRefreshPorts.IsEnabled = $true
                $btnAddRule.IsEnabled      = $true
                $btnEnableRule.IsEnabled   = $true
                $btnDisableRule.IsEnabled  = $true
                $btnRemoveRule.IsEnabled   = $true
                $btnFwClose.IsEnabled      = $true
                $btnFwCancel.IsEnabled     = $false
                if ($null -ne $fwRes) {
                    if ($fwRes.Cancelled) {
                        $txtFwStatus.Text = "작업이 중지되었습니다. (완료: $($fwRes.OkCnt)건)"
                    } else {
                        $txtFwStatus.Text = "방화벽 작업 완료: 성공 $($fwRes.OkCnt)건 / 실패 $($fwRes.FailCnt)건"
                    }
                }
            }
        }
    }

    $btnFwCancel.Add_Click({
        $SyncHash.CancelRequested = $true
        $btnFwCancel.IsEnabled = $false
        $txtFwStatus.Text = "작업 중지 요청됨..."
        Write-UiLog "[방화벽] 사용자가 작업 중지를 요청했습니다."
    })

    $btnPresetSafe.Add_Click({
        $presets = @(Get-FirewallPresetCatalog | Where-Object { $_.Recommended })
        $ops = @()
        foreach ($p in $presets) {
            $ops += [PSCustomObject]@{
                Action      = "Add"
                RuleName    = $p.RuleName
                DisplayName = $p.DisplayName
                Direction   = $p.Direction
                RuleAction  = $p.RuleAction
                Protocol    = $p.Protocol
                LocalPort   = $p.LocalPort
            }
        }
        & $runFwOpsAsync $ops "위험 포트 안전 차단 프리셋 적용 중 ($($ops.Count)개 규칙)..."
    })

    $btnAddRule.Add_Click({
        $portVal = $txtPort.Text.Trim()
        if (-not (Test-ValidPortSpec $portVal)) {
            [System.Windows.MessageBox]::Show("포트 번호는 1~65535 또는 '시작-끝'(예: 135-139) 형식이어야 합니다.", "포트 입력 오류", "OK", "Warning")
            return
        }
        $dirVal   = if ($cmbDirection.SelectedItem) { [string]$cmbDirection.SelectedItem.Content } else { "Inbound" }
        $actVal   = if ($cmbAction.SelectedItem) { [string]$cmbAction.SelectedItem.Content } else { "Block" }
        $protoVal = if ($cmbProtocol.SelectedItem) { [string]$cmbProtocol.SelectedItem.Content } else { "TCP" }
        $nameVal  = $txtRuleName.Text.Trim()
        $op = [PSCustomObject]@{
            Action      = "Add"
            RuleName    = $nameVal
            DisplayName = ""
            Direction   = $dirVal
            RuleAction  = $actVal
            Protocol    = $protoVal
            LocalPort   = $portVal
        }
        & $runFwOpsAsync @($op) "방화벽 규칙 추가 중 ($dirVal $actVal $protoVal $portVal)..."
    })

    $btnEnableRule.Add_Click({
        $sel = $lstRules.SelectedItem
        if ($null -eq $sel) {
            [System.Windows.MessageBox]::Show("활성화할 방화벽 규칙을 목록에서 선택하세요.", "안내", "OK", "Information")
            return
        }
        $op = [PSCustomObject]@{ Action = "Enable"; RuleName = $sel.Name; DisplayName = $sel.DisplayName; Direction = "Inbound"; RuleAction = "Block"; Protocol = "TCP"; LocalPort = "" }
        & $runFwOpsAsync @($op) "방화벽 규칙 활성화 중: $($sel.Name)"
    })

    $btnDisableRule.Add_Click({
        $sel = $lstRules.SelectedItem
        if ($null -eq $sel) {
            [System.Windows.MessageBox]::Show("비활성화할 방화벽 규칙을 목록에서 선택하세요.", "안내", "OK", "Information")
            return
        }
        $op = [PSCustomObject]@{ Action = "Disable"; RuleName = $sel.Name; DisplayName = $sel.DisplayName; Direction = "Inbound"; RuleAction = "Block"; Protocol = "TCP"; LocalPort = "" }
        & $runFwOpsAsync @($op) "방화벽 규칙 비활성화 중: $($sel.Name)"
    })

    $btnRemoveRule.Add_Click({
        $sel = $lstRules.SelectedItem
        if ($null -eq $sel) {
            [System.Windows.MessageBox]::Show("삭제할 방화벽 규칙을 목록에서 선택하세요.", "안내", "OK", "Information")
            return
        }
        if ($sel.Name -notlike "Win11Opt_*") {
            [System.Windows.MessageBox]::Show("안전 정책상 'Win11Opt_'로 시작하는 관리 규칙만 삭제할 수 있습니다.", "보호됨", "OK", "Warning")
            return
        }
        $ans = [System.Windows.MessageBox]::Show("방화벽 규칙 '$($sel.Name)'을(를) 삭제하시겠습니까?", "규칙 삭제 확인", "YesNo", "Question")
        if ($ans -eq "Yes") {
            $op = [PSCustomObject]@{ Action = "Remove"; RuleName = $sel.Name; DisplayName = $sel.DisplayName; Direction = "Inbound"; RuleAction = "Block"; Protocol = "TCP"; LocalPort = "" }
            & $runFwOpsAsync @($op) "방화벽 규칙 삭제 중: $($sel.Name)"
        }
    })

    $fwDlg.Add_Closing({
        param($sender, $e)
        if ($SyncHash.IsRunning) {
            [System.Windows.MessageBox]::Show("방화벽 규칙 작업이 진행 중입니다. 먼저 '작업 중지'를 누르거나 완료될 때까지 기다려 주세요.", "작업 진행 중", "OK", "Information")
            $e.Cancel = $true
        }
    })
    $btnFwClose.Add_Click({
        if ($SyncHash.IsRunning) {
            [System.Windows.MessageBox]::Show("방화벽 규칙 작업이 진행 중입니다. 완료 후 닫아 주세요.", "작업 진행 중", "OK", "Information")
            return
        }
        $fwDlg.Close()
    })
    $fwDlg.ShowDialog() | Out-Null
})
