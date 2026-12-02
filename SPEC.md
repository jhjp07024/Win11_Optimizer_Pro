# 프로젝트 개요: Windows 11 초기 환경 최적화 · 드라이버 & 필수 앱 · PC 유지보수 · 백업 GUI 툴 (Win11_Optimizer_Pro)

## 1. 기술 스택 · 모듈 구조 및 빌드 환경
- **언어 및 프레임워크:** PowerShell 5.1+, WPF (XAML UI), 인라인 C# (`Add-Type` P/Invoke Win32 API)
- **모듈형 소스 구조 (`src/`):**
  - `src/00_Init_And_Win32.ps1` (초기화 · Win32 `DisplayHelper`/`SystemToolsHelper` · 창 열거/전환 · 작업표시줄 자동숨김 · `GetPerformanceInfo`)
  - `src/01_MainWindow.xaml` (간편/전문가 모드 + 5개 탭 순수 WPF XAML)
  - `src/02_Core_Engine.ps1` (바인딩 · 비동기 Runspace · 로그 · 설정 · 실시간 모니터 · 상태 배지 · GitHub 자동 업데이터 · 공통 UI 헬퍼)
  - `src/03_Tab1_SystemOpt.ps1` ~ `src/07_Tab5_BackupUtils.ps1` (탭 1~5 기능별 구현)
  - `src/08_Desktop_Widgets.ps1` (반투명 실시간 HUD 모니터 + 초 단위 시계 + 네트워크 스파크라인 · macOS 스타일 앱 독 + 다중 창 스위처 + 자동 숨김)
  - `src/99_Launch.ps1` (GUI 실행 · `-HudOnly`/`-DockOnly` 단독 실행 · 시스템 트레이 및 무깜빡임 위젯 유지)
- **전담 에이전트 & 스킬 (`.agents/`):**
  - `ui-xaml-specialist`, `system-opt-engineer`, `maint-utils-engineer`, `build-qa-verifier`
  - `build-and-verify` 스킬
- **번들링 · 검증 · 배포 (`build.ps1` + `ps2exe`):**
  - `build.ps1`이 `src/`를 단일 **UTF-8 with BOM** `Win11_Optimizer_GUI.ps1`로 병합·검증 후 `ps2exe`로 단일 관리자 권한 `.exe` 컴파일 및 GitHub Release 자동 배포(`-PublishRelease`)
  ```powershell
  # 번들링 + 전체 검증만 수행
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -SkipExe

  # 번들링 + 검증 + 단일 실행 파일(Win11_Optimizer_Pro.exe) 빌드
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -Version "8.2.0.0"
  ```

## 2. v8.2 탭 구성 및 전체 기능 명세

### 공통 UX · 데스크톱 위젯 · 자동 업데이트
- **간편 모드(기본) ↔ 전문가 모드 전환 (`F2`):** 초보자를 위한 6종 원키 자동화 카드(초기 세팅·일상 정리·게이밍 부스트·포맷 전 올인원 백업·시스템 자가복구·전체 원상복구)와 5개 전문가 탭 즉시 전환
- **반투명 실시간 HUD 모니터 (`F3`, `-HudOnly`):** 날짜·초 단위 대형 디지털 시계, CPU·RAM·OS 드라이브 게이지, 네트워크 송수신 듀얼 스파크라인 그래프, Win32 `GetPerformanceInfo` 저부하 프로세스 카운트, RAM 즉시 정리, 투명도 조절, 위치 고정 잠금, 로그인 시 자동실행 지원
- **macOS 스타일 하단 앱 독 (`F4`, `-DockOnly`):** 파도 확대·클릭 바운스·드래그 앤 드롭 순서 변경/파일 등록, 실행 중 앱 다중 창 선택 전환 팝업, `1.5초` 무활동 자동 숨김 및 하단 마우스오버 복귀, 우클릭 전용 메뉴(작업표시줄 자동 숨기기 토글·시작 자동실행), 우측 시스템 버튼(메인 창·작업 관리자·재부팅·종료)
- **GitHub 자동 업데이터 & 시스템 트레이:** SHA256 무결성 검증 후 자체 교체 업데이트, 메인 창 종료 시 트레이 숨기기 또는 HUD/앱 독 무깜빡임 유지 선택
- **앱 자체 다크/라이트 UI 테마 전환 & 커스텀 WPF 스타일:** 25종 `DynamicResource` 팔레트 및 커스텀 컨트롤 스타일, `Frozen Brush` / 아이콘 캐시로 메모리 누수 방지
- **프로파일 가져오기/내보내기:** `BtnExportProfile` / `BtnImportProfile`로 테마·옵션·선택 앱 구성을 JSON 프로파일로 내보내고 검증 후 원복
- **상단 실시간 리소스 미니 바 & 상태 배지:** 무지연 CPU · RAM · 드라이브 여유 용량 표시 및 각 설정 `[적용됨]` / `[기본]` 배지 실시간 감지
- **실행 로그 도구 모음 & 탭별 `?` 도움말:** 로그 복사·필터·지우기·오래된 로그 파일 정리, 각 탭별 `?` 도움말 모달
- **비동기 실행 엔진 & 비파괴 단위 검증 스위트:** STA `Runspace` + `-OnCompleted` 콜백, `tests/Verify-Win11Optimizer.ps1` Zero-Mutation E2E/단위 검증

### 탭 1 — `1. 시스템 · 네트워크 최적화`
- 초기 환경 17개 항목(복원 지점, 주사율, 배율, 전원/게임모드, 블로트웨어/OneDrive, 탐색기, 확장자, 클래식 메뉴, SSD TRIM, 광고 차단, 작업표시줄, ExplorerPatcher, WU 드라이버 가드, 빠른 DNS, WSL2, 임시파일 정리)
- 빠른 프리셋(권장 기본 세팅 / 게이밍 최대 성능), `optimizer_config.json` 저장/자동 로드

### 탭 2 — `2. 드라이버 · 필수 앱 & 60fps`
- 하드웨어 감지, 로컬 동봉 패키지(`.exe`/`.zip`) 우선 설치, AMD 60fps(BlueskyFRC Inno Setup/ZIP), `apps.json` 동적 로딩, 비동기 앱 설치 상태 스캔

### 탭 3 — `3. 보안 제어 & 원상복구`
- Windows Defender 실시간 보호 제어 및 예외 폴더 등록
- 탭 1·4·5의 모든 시스템 변경 항목(21개, 서비스 경량화 복원 `RevServiceOpt` 및 방화벽 규칙 정리 `RevFirewallRules` 포함)에 대한 대칭 원상복구 및 작업 중지(`CancelRequested`) 지원

### 탭 4 — `4. PC 유지보수 & 정밀 최적화`
- **[A] 정밀 디스크 · 캐시 클리너** (카드별 전체 선택/해제, 확보 용량 사전 스캔 및 실제 확보 용량 표시)
- **[B] 시스템 자가 복구 & 업데이트** (`DISM + SFC`, `winget` 스캔/일괄 업데이트, 네트워크 스택 리셋)
- **[C] 부팅 · 백그라운드 · 반응속도 튜닝** (시작 프로그램 관리자 팝업, **Windows 서비스 경량화 매니저 팝업**, 최고 성능 전원, 마우스 가속 해제, MPO 비활성화, HAGS, 백그라운드 UWP 제한)
- **[D] PC 상태 · 하드웨어 건강 진단** (SSD/NVMe 건강·온도, 드라이브·폴더 용량, 충돌/BSOD 로그, 배터리 리포트, 종합 진단)

### 탭 5 — `5. 백업 · 마이그레이션 & 유틸리티` (v7.1 확장)
- **[A] 포맷 전/후 백업 & 마이그레이션**
  - 드라이버 전체 백업(`Export-WindowsDriver`) 및 일괄 복원(`pnputil`)
  - Wi-Fi 프로필(SSID·비밀번호) 백업 및 복원(`netsh wlan`)
  - `winget` 설치 앱 스냅샷 내보내기/가져오기 및 현재 PC 앱 기반 `apps.json` 자동 추출
- **[B] Windows 라이선스 · HTML 종합 진단 리포트**
  - Windows 에디션·빌드·정품 인증 상태 및 OEM 제품 키(`OA3xOriginalProductKey`) 조회·백업
  - PC 사양·SSD·스토리지·충돌 로그·라이선스 정보를 통합한 HTML 진단 리포트 생성 및 열기
- **[C] 메모리 · 대용량 파일 · DNS 속도 · 방화벽/포트 유틸리티**
  - RAM 즉시 정리(Win32 `EmptyWorkingSet`) 및 메모리 확보량 비교
  - RAM/CPU 상위 20 프로세스 관리 팝업 (조회·새로고침·선택 종료)
  - 대용량 파일 탐색기 팝업 (지정 폴더 500MB 이상 Top 25 스캔, 위치 열기/삭제, `ReparsePoint` 안전 제외)
  - DNS 응답 속도(ms) 벤치마크 (현재 DNS / Cloudflare / Google / KT 비교 및 최적 DNS 적용)
  - **네트워크 포트 / 방화벽 관리 팝업** (리스닝 TCP/UDP 포트 조회, `Win11Opt_*` 규칙 및 프리셋 관리)
- **[D] Windows 11 고급 편의 & 정기 유지보수 예약** *(3번 탭 원상복구 대칭)*
  - Windows Update 강제 재부팅 차단, 업데이트 14일 일시 중지/재개
  - USB 선택적 절전 해제, 시각 효과 성능 우선 모드, 다크/라이트 모드 원클릭 전환
  - 매주 자동 캐시 정리 + SSD TRIM 작업 스케줄러(`Win11_Optimizer_WeeklyMaint`) 등록/해제
