# Win11_Optimizer_Pro 프로젝트 규칙

이 파일은 `window_optimizer` 워크스페이스에서 코드 작성, 수정, 에이전트 분업, 빌드 및 검증 시 반드시 준수해야 하는 프로젝트 규칙을 정의합니다.

---

## 1. 기술 스택 및 호환성
- **대상 프로젝트:** Windows 11 초기 환경 최적화 · 드라이버 & 필수 앱 · PC 유지보수 · 백업 GUI 툴 (`Win11_Optimizer_Pro`)
- **언어 및 프레임워크:** PowerShell 5.1+, WPF (XAML UI), 인라인 C# (`Add-Type` P/Invoke Win32 API)
- **PowerShell 5.1 호환성 필수:** PowerShell 7+ 전용 문법(삼항 연산자 `? :`, null 병합 `??`/`??=`, 파이프라인 체인 `&&`/`||`, `ConvertFrom-Json -AsHashtable` 등)은 절대 사용하지 않는다.

---

## 2. 모듈화 구조 및 단일 수정 원칙 (Source of Truth)
- **모든 코드 수정은 반드시 `src/` 모듈에서 수행한다.**
- 루트의 `Win11_Optimizer_GUI.ps1`은 `build.ps1`이 `src/`에서 자동 병합해 생성하는 **번들 산출물**이므로 직접 편집하지 않는다.

| 모듈 경로 | 담당 역할 | 전담 에이전트 (`.agents/agents/`) |
|---|---|---|
| `src/00_Init_And_Win32.ps1` | 관리자 승격, `$ScriptDir`, 인라인 C# (`DisplayHelper`, `SystemToolsHelper`) | `maint-utils-engineer` |
| `src/01_MainWindow.xaml` | 메인 창 5개 탭 순수 WPF XAML 레이아웃 | `ui-xaml-specialist` |
| `src/02_Core_Engine.ps1` | 컨트롤 바인딩, `$SyncHash`, 로그/필터, 비동기 Runspace, 설정 저장/로드, 실시간 모니터 | `ui-xaml-specialist` |
| `src/03_Tab1_SystemOpt.ps1` | 탭 1 — 초기 환경 시스템·네트워크·WSL2 최적화 | `system-opt-engineer` |
| `src/04_Tab2_DriversApps.ps1` | 탭 2 — 하드웨어 감지, 드라이버, AMD 60fps, `apps.json` & 비동기 설치 스캔 | `maint-utils-engineer` |
| `src/05_Tab3_SecurityRestore.ps1` | 탭 3 — Windows Defender 제어 및 전체 대칭 원상복구 | `system-opt-engineer` |
| `src/06_Tab4_Maintenance.ps1` | 탭 4 — 정밀 캐시 클리너, DISM/SFC/winget, 시작프로그램, PC 건강 진단 | `maint-utils-engineer` |
| `src/07_Tab5_BackupUtils.ps1` | 탭 5 — 백업/마이그레이션, 시스템 이미지, 라이선스/HTML 리포트, RAM/프로세스/대용량/DNS, 고급 편의/예약 | `maint-utils-engineer` |
| `src/08_Desktop_Widgets.ps1` | 데스크톱 위젯 — 실시간 HUD 모니터(시계·스파크라인), macOS 앱 독(다중 창 스위처·자동 숨김) | `ui-xaml-specialist` |
| `src/99_Launch.ps1` | GUI 창 실행 (`Show()` + `Dispatcher.Run()`, `-HudOnly`/`-DockOnly` 단독 실행) | `ui-xaml-specialist` |
| `build.ps1` | 모듈 번들링 + UTF-8 BOM/구문/XAML/C# 검증 + `ps2exe` 빌드 | `build-qa-verifier` |

- 복합 작업(여러 탭/UI+백엔드 동시 수정) 시 각 영역에 맞는 `.agents/agents/` 전담 에이전트에게 역할을 분담하고, 마지막에 `build-qa-verifier`(또는 `build-and-verify` 스킬)로 통합 검증 및 빌드를 수행한다.

---

## 3. 파일 인코딩 규칙 (최우선)
- `src/*.ps1`, `build.ps1`, 생성된 `Win11_Optimizer_GUI.ps1`은 **반드시 UTF-8 with BOM (`EF BB BF`) 인코딩을 유지**해야 한다.
  - PowerShell 5.1은 BOM이 없는 UTF-8 스크립트의 한글 문자열을 CP949/ANSI로 오인하여 파싱 오류 또는 문자 깨짐을 유발한다.
- `src/01_MainWindow.xaml`, `apps.json`, `optimizer_config.json`은 유효한 UTF-8 XML/JSON 형식을 유지한다.

---

## 4. 빌드 및 배포 규칙 (`build.ps1` + `ps2exe`)
- **번들링 및 검증 (개발 중 수시 실행):**
  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -SkipExe
  ```
- **단일 실행 파일 빌드 (`Win11_Optimizer_Pro.exe`):**
  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -Version "8.3.0.0"
  ```
- 내부 `ps2exe` 필수 옵션(`-noConsole -STA -requireAdmin -x64 -iconFile ".\optimizer.ico"`)을 임의로 제거하지 않는다.
- 버전 번호 변경 시 `SPEC.md`, `GEMINI.md`, `src/00_Init_And_Win32.ps1`, `src/01_MainWindow.xaml`, `src/02_Core_Engine.ps1`, `build.ps1`의 기본 버전을 일관되게 맞춘다.

---

## 5. 아키텍처 및 코딩 가이드라인
- **실행 경로 호환성:** `.ps1` 직접 실행(`.bat` 포함)과 `ps2exe` 컴파일 `.exe` 실행 모두에서 `$ScriptDir`가 프로젝트/실행 파일 폴더를 정확히 가리키도록 유지한다.
- **비동기 실행 및 UI 응답성:** 시간이 걸리는 작업은 UI 스레드를 차단하지 말고 `Start-BackgroundTask` (STA `Runspace`)로 실행하며, 백그라운드에서 UI 접근 시 반드시 `$SyncHash.Window.Dispatcher.Invoke([Action]{ ... })`를 사용한다.
- **취소 및 버튼 복구 보장:** 모든 비동기 작업은 주요 단계마다 `$SyncHash.CancelRequested`를 확인하고, 새 실행 버튼은 `$SyncHash.ActionButtons`에 등록해 이중 복구(`finally { Bg-RestoreButtons }` + `DispatcherTimer`)가 자동 적용되게 한다.
- **최적화 ↔ 원상복구 대칭성:** 시스템 설정을 변경하는 최적화 항목 추가 시 3번 탭(`src/05_Tab3_SecurityRestore.ps1`)에 대응 복원 로직을 대칭으로 유지한다.
- **오프라인 패키지 우선 정책:** 드라이버·유틸리티 설치 시 `offline_packages/` 로컬 패키지를 온라인 다운로드보다 우선 탐색한다.
- **로깅:** 모든 주요 동작·오류·건너뜀 사유는 `Write-UiLog` / `Bg-Log`를 통해 기록한다.

---

## 6. 수정 후 검증 체크리스트
`src/` 수정 후에는 반드시 `.\build.ps1 -SkipExe` (또는 빌드 요청 시 `.\build.ps1`)를 실행하여 다음 항목을 확인한다.
1. `src/*.ps1` 및 번들 `Win11_Optimizer_GUI.ps1` **UTF-8 with BOM** 유지 확인.
2. **PowerShell 5.1 AST 구문 오류 0건** 확인.
3. **인라인 C# 컴파일** 및 **모든 WPF XAML 창 로드 / `Get-Ctrl` 전량 일치** 확인.
4. `apps.json` · `optimizer_config.json` 유효성 및 (요청 시) `Win11_Optimizer_Pro.exe` 빌드 완료 확인.

---

## 7. 토큰 · 컨텍스트 최적화 규칙 (필수 준수)
멀티 에이전트 및 일반 작업 모두 불필요한 토큰 소모와 할당량 초과를 방지하기 위해 아래 규칙을 엄격히 따른다.

1. **대용량 번들·로그 전체 읽기 금지:**
   - 자동 생성 번들인 `Win11_Optimizer_GUI.ps1`(440KB+), `tests/Verify-Win11Optimizer.ps1`(160KB+) 전체, 과거 `Win11_Optimizer_*.log`는 **절대 통째로 읽지 않는다**.
   - 항상 `src/`의 해당 담당 모듈만 열며, 300줄 이상 파일은 `Select-String`으로 대상 함수·컨트롤 줄 번호를 먼저 찾은 뒤 `read_file`의 `StartLine`/`EndLine`으로 필요한 구간만 읽는다.
2. **적정 규모 에이전트 운용 (서브에이전트 남발 금지):**
   - 1~2개 모듈의 단순·중간 수정은 서브에이전트를 띄우지 않고 **단일 에이전트가 직접 처리**한다.
   - 복합 작업에서 `.agents/agents/` 전담 에이전트를 병렬 활용할 때도 **동시 위임은 최대 2~3개 이내**로 제한하고, 동일 파일을 여러 에이전트가 중복 탐색·재검증하지 않는다.
   - 단순 검색·정적 검증 등 경량 작업 위임 시 `flash` / `flash_lite` 모델을 우선 활용한다.
3. **도구 호출 배치 · 명령 출력 축약:**
   - 독립적인 파일 읽기·편집·검색은 한 턴에 병렬로 묶어 실행하고, 변경되지 않은 파일을 재읽기하지 않는다.
   - 테스트·검증 실행 시 전체 로그를 출력하지 말고 `Select-String '^\[FAIL\]|TOTAL|오류|완료'` 등으로 실패·요약 줄만 필터링한다.
   - 검증(`.\build.ps1 -SkipExe`, 단위 테스트)은 모든 편집을 마친 뒤 마지막에 통합 1회 실행하며, 새 수정 없이 통과한 검증을 반복하지 않는다.
4. **간결한 보고 및 컨텍스트 유지:**
   - 서브에이전트 결과 보고와 핸드오프는 **15줄 이내**(수정 파일·핵심 변경·검증 결과만 기재, 장문 코드 재인용 금지)로 유지한다.
   - 대화가 길어지면 `/compact`로 컨텍스트를 압축해 누적 토큰 증가를 막는다.

