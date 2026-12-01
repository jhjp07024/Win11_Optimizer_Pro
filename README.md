# Win11_Optimizer_Pro

**Windows 11 올인원 초기 환경 최적화 · 드라이버 & 필수 앱 · PC 유지보수 · 백업 · 데스크톱 HUD & macOS 스타일 앱 독 GUI 툴**

[![CI & Auto Release](https://github.com/jhjp07024/Win11_Optimizer_Pro/actions/workflows/ci-release.yml/badge.svg)](https://github.com/jhjp07024/Win11_Optimizer_Pro/actions/workflows/ci-release.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

---

## 주요 기능 (v8.0)

- **간편 모드(기본) ↔ 전문가 모드 (`F2`):** 6종 원키 자동화 카드 + 5개 전문가 탭
- **시스템 · 네트워크 최적화 & 대칭 원상복구:** Windows 11 초기 세팅 20+ 항목 및 3번 탭 전체 대칭 복원
- **드라이버 · 필수 앱 & PC 유지보수:** `apps.json` 동적 관리, 정밀 캐시 클리너, DISM/SFC, 시작프로그램·서비스·방화벽 관리자
- **포맷 전/후 올인원 백업 · 복원:** 드라이버, Wi-Fi, `winget` 앱, Windows 라이선스, 시스템 이미지(`wbadmin`), HTML 진단 리포트
- **실시간 데스크톱 HUD (`F3`, `-HudOnly`):** 날짜·초 단위 시계·미니 달력, 현재 지역 날씨(`📍` 지역 지정), CPU/GPU(온도·사용률)/RAM/디스크, 네트워크 스파크라인, 클릭 통과 오버레이(`Ctrl+Alt+H`)
- **macOS 스타일 앱 독 (`F4`, `-DockOnly`):** 파도 확대, 실시간 DWM 창 썸네일 미리보기, 미등록 실행 앱 표시, 일반 사용자 권한 기본 실행(우클릭 관리자 실행), Spotlight 빠른 검색(`Alt+Space`), 볼륨 휠, 휴지통, 작업 표시줄 완전 숨김(독 종료 시 자동 복원)
- **순수 .NET C# 네이티브 빌드 (Win32 AOT 내장 · `ps2exe` 미사용)** 및 포터블 ZIP 패키지 병행 제공

## 다운로드 및 실행

[GitHub Releases](https://github.com/jhjp07024/Win11_Optimizer_Pro/releases/latest)에서 아래 두 가지 중 하나를 다운로드할 수 있습니다:
1. **`Win11_Optimizer_Pro.exe`** — 단일 네이티브 실행 파일 (Win32 C# AOT 내장)
2. **`Win11_Optimizer_Pro_Portable.zip`** — 압축 해제 후 `Run_Win11_Optimizer.bat` 실행

---

## Code Signing Policy (SignPath Foundation)

Free code signing provided by [SignPath.io](https://signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

### Team Roles
- **Committers and Reviewers:** Project maintainers (`@jhjp07024`)
- **Approvers:** Project maintainers (`@jhjp07024`)

### Build & Signing Process
- All official release binaries (`Win11_Optimizer_Pro.exe`) are built reproducibly from this public GitHub repository via GitHub Actions (`.github/workflows/ci-release.yml`) and verified by the automated 88-case zero-mutation test suite (`tests/Verify-Win11Optimizer.ps1`) prior to signing and publication.

## Privacy Policy

- **No telemetry or personal data collection:** `Win11_Optimizer_Pro` does not collect, store, or transmit personal user data, analytics, or telemetry to any developer server.
- **Optional external network calls (user-initiated or explicitly visible):**
  - **GitHub Releases API (`api.github.com` / `github.com`):** Checks for newer releases and downloads verified (`SHA256SUMS.txt`) updates.
  - **Weather lookup (`ip-api.com` / `api.open-meteo.com` / `geocoding-api.open-meteo.com` / `wttr.in`):** Used solely by the optional HUD Weather widget to display local weather and temperature. Users can set a manual city (`hud_weather.json`) to avoid IP-based lookup.
  - **Microsoft `winget` / official vendor URLs:** Used only when the user explicitly clicks driver/app installation or update buttons.

## License

This project is licensed under the [MIT License](LICENSE).
