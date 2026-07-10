# 미사용 앱 아이콘 정리 도구

최근 3개월간 사용하지 않은 앱을 찾아 정리를 돕는 스크립트 모음입니다.

| 파일 | 대상 |
|---|---|
| `android_unused_apps.py` | **안드로이드** — ADB로 미사용 앱 목록 조회 (읽기 전용) |
| `Cleanup-DesktopShortcuts.ps1` | Windows — 바탕화면 바로가기 정리 |

---

## 안드로이드

### 먼저 알아둘 것

안드로이드 홈 화면 아이콘은 Windows의 `.lnk` 같은 **파일이 아니라
런처 앱(원UI 홈, Pixel 런처 등)의 내부 데이터베이스**에 저장됩니다.
이 영역은 런처 앱 전용이라 **외부 스크립트가 아이콘을 폴더로 자동 이동할 수 없습니다.**

그래서 이 도구는 두 단계로 나눕니다:

1. **탐지 (자동)** — `android_unused_apps.py`가 안드로이드의 앱 사용 기록(UsageStats)을
   조회해 최근 3개월간 사용하지 않은 앱 목록을 표로 출력합니다. 아무것도 변경하지 않습니다.
2. **정리 (수동 또는 내장 기능)** — 출력된 목록을 보면서:
   - 홈 화면에서 해당 아이콘을 길게 눌러 **"정리된 앱" 폴더로 직접 모으기**, 또는
   - 안드로이드 내장 기능 사용:
     - **Play 스토어 → 프로필 → 앱 및 기기 관리 → 앱 보관(아카이브)**: 데이터를 유지한 채 앱 용량만 회수
     - **설정 → 앱 → 사용하지 않는 앱**: 장기간 미사용 앱 권한 자동 회수/일시 중지
     - 삼성 원UI: **설정 → 디바이스 케어 → 저장공간 → 사용하지 않는 앱**

### 사전 준비

1. 폰: **설정 → 개발자 옵션 → USB 디버깅** 켜기
   (개발자 옵션이 안 보이면: 설정 → 휴대전화 정보 → 빌드번호 7회 연타)
2. PC: [Android SDK Platform-Tools](https://developer.android.com/tools/releases/platform-tools) 설치 (`adb` 명령)
3. USB로 연결 후 폰 화면의 "USB 디버깅 허용" 승인

### 사용법

```bash
python android_unused_apps.py               # 3개월 기준
python android_unused_apps.py --months 6    # 6개월 기준
python android_unused_apps.py --serial XXXX # 기기 여러 대 연결 시
```

출력 예시:

```
=== 기기 R3CX90ABCDE / 기준: 2026-04-11 이후 미사용 앱 ===

패키지명                          마지막 사용
------------------------------------------------
com.epicgames.portal              기록 없음
com.gomtv.gomplayer               2025-11-02 19:44
com.bandisoft.bandizip            2026-02-14 21:03

총 3개. 이 목록은 조회 결과일 뿐, 아무것도 변경하지 않았습니다.
```

- 사용자 설치 앱만 조회하며, 시스템 앱은 제외됩니다.
- `기록 없음`은 기기의 사용 기록 보존 기간(보통 수개월~2년) 안에 실행 흔적이 없다는 뜻입니다.
- 스크립트는 **읽기 전용**입니다 — 삭제·비활성화·이동을 일절 하지 않습니다.

---

## Windows (바탕화면 바로가기)

`Cleanup-DesktopShortcuts.ps1`: 바탕화면의 앱 바로가기(`.lnk`, `.url`) 중
최근 3개월간 실행 기록(Prefetch, UserAssist)이 없는 것을 표로 보여주고,
승인 시 바탕화면의 `정리된_아이콘` 폴더로 이동합니다(삭제하지 않음).
폴더·문서 바로가기와 실제 파일은 건드리지 않습니다.

```powershell
.\Cleanup-DesktopShortcuts.ps1 -ReportOnly   # 후보만 확인
.\Cleanup-DesktopShortcuts.ps1               # 표 확인 후 Y 입력 시 이동
```

이동 내역은 `정리된_아이콘\이동내역.csv`에 기록되어 되돌릴 수 있습니다.
