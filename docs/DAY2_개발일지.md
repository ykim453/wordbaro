# DAY 2 개발일지 - 워드바로 1.1.0 (PowerPoint, 외부 파일 바로 열기, Windows 설치기)

**날짜**: 2026년 12월 24일  
**목표**: PowerPoint(PPT/PPTX) 읽기 지원, Android 첨부파일 바로 열기 연결, Windows 설치·제거 프로그램 및 자동 검증 추가 (`#3`)

---

## 📋 오늘의 목표

1. 모바일(Flutter)과 Windows(WPF)에 PowerPoint(`PPT`, `PPTX`) 파서 및 슬라이드 뷰어 추가
2. Android 열기(`ACTION_VIEW`) 및 공유(`ACTION_SEND`) 요청을 홈을 거치지 않고 문서 화면으로 바로 연결
3. Windows용 현재 계정 전용 설치·제거 프로그램(`Installer.cs`, `build-installer.ps1`) 및 `-Check` 자동 검증 구현
4. 슬라이드 파싱·외부 열기 테스트(`slides_test.dart`, `external_open_test.dart`) 추가 및 1.1.0 버전·스크린샷 갱신

---

## ✅ 완료 작업

### 1. PowerPoint (`PPT`, `PPTX`) 파서 및 슬라이드 뷰어 (`89af1ce` / PR `#3`)
- **모바일 (`barodoc/lib/slides.dart`, `barodoc/lib/slide_view.dart`)**:
  - `PPTX`: `ppt/presentation.xml`의 `sldIdLst` 순서대로 슬라이드를 읽고 제목(`title`/`ctrTitle`), 본문, 표(`tr`/`tc`), 로컬 PNG·JPEG 그림 추출
  - `PPT`(97–2003): 물리적 파일 순서 대신 현재 편집본과 `PersistDirectory`를 따라가 삭제된 슬라이드나 이전 리비전 제외
  - 이미지 크기·픽셀 수 제한(최대 4MB/파일, 전체 12MB, `8192×8192` 및 `6,000,000`px 이하) 적용
  - `SlideView`에서 좌우 페이지 이동 및 하단 글자 크기 조절(`A-`/`A+`) UI 제공
- **Windows (`Windows/Slides.cs`, `Windows/Main.cs`, `Windows/Main.xaml`)**:
  - `PPT`, `PPTX` 슬라이드별 제목·본문·표 및 일부 PNG·JPEG 그림 렌더링 추가
  - PDF와 동일하게 쪽 번호 입력 후 Enter, `Page Up`/`Page Down` 이동 지원

### 2. Android/iOS 외부 첨부파일 바로 열기 강화
- **Android (`MainActivity.kt`, `AndroidManifest.xml`)**:
  - `ACTION_VIEW`와 `ACTION_SEND` 인텐트 필터에 `ppt`/`pptx` 및 모든 지원 문서 형식 등록
  - 최근 앱 목록에서 재실행될 때(`FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY`) 이전 인텐트가 중복 실행되지 않도록 차단
  - 파일명에 확장자가 없거나 `content://` 제공자가 일반 MIME을 줄 때 `inferExtension()`으로 확장자 추론
- **Flutter 진입 흐름 (`barodoc/lib/main.dart`)**:
  - `start` 응답의 `opening: true` 플래그를 받아 외부 파일 로딩 중 홈 화면이 깜빡이지 않고 곧바로 뷰어로 전환되도록 개선
  - 이미 문서를 보는 중 새 외부 파일이 들어오면 새 문서로 자연스럽게 교체
- **iOS (`AppDelegate.swift`, `Info.plist`)**:
  - 허용 확장자 목록 및 `Info.plist` 문서 타입에 `ppt`, `pptx` 추가

### 3. Windows 설치 프로그램 및 자동 검증 (`Windows/Installer.cs`, `Windows/build-installer.ps1`)
- `WordBaro.exe`를 리소스로 내장한 `WordBaroSetup.exe` 빌드 스크립트 작성
- 관리자 권한 없이 현재 사용자 계정(`HKCU`)에 설치하고, 기존 기본 앱(`UserChoice`)은 유지한 채 9개 확장자의 `OpenWithProgids` 및 `RegisteredApplications`만 등록
- 설치·제거 중 충돌 또는 오류 발생 시 `rollback` 리스트로 이전 레지스트리·파일 상태 복원
- `build-installer.ps1 -Check` (`#if INSTALLER_TEST`)로 실제 레지스트리 쓰기 없이 메모리 내 딕셔너리로 설치·재설치·제거·충돌 복구 시나리오 자동 검증

### 4. 테스트 및 문서·스크린샷 업데이트
- `barodoc/test/slides_test.dart` (213라인): `PPTX` 슬라이드 순서·표·외부 URL 차단·로컬 그림, 구형 `PPT` 역순·순환 참조·암호화 예외 테스트 추가
- `barodoc/test/external_open_test.dart` (156라인): 외부 PDF 바로 열기, 새 PPTX 교체, 실패 시 홈 복구, Android/iOS 9개 확장자 등록 일관성 검증 테스트 추가
- 모바일 스크린샷(`assets/mobile.png`, `assets/presentation.png`) 추가 및 Windows 스크린샷(`assets/wordbaro.png`), 예시 PDF(`guide.pdf`), 버전(`1.1.0+2`) 업데이트

---

## 🐛 주요 이슈 및 해결

### 이슈 1: 구형 PPT(97–2003) 파일에서 삭제된 슬라이드·이전 리비전 노출 문제
- **원인**: 구형 PPT 바이너리는 증분 저장(incremental edit) 구조여서 파일의 물리적 순서대로 레코드를 읽으면 이미 삭제되었거나 덮어쓰인 과거 슬라이드가 섞여 나옴
- **해결**: `CurrentUserAtom`에서 현재 편집본 오프셋을 찾고 `PersistDirectory`를 따라가 활성 슬라이드만 순서대로 추출하도록 구현

### 이슈 2: Android 외부 앱 첨부파일 수신 시 확장자 누락 및 히스토리 재열기
- **원인**: 카카오톡 등 외부 앱이 `content://` URI를 넘길 때 파일명에 확장자가 빠지거나 `application/octet-stream` 등 일반 MIME으로 전달되는 경우가 있으며, 최근 앱 목록에서 앱을 다시 열 때 기존 인텐트가 재처리될 수 있음
- **해결**: `FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY` 플래그를 검사해 히스토리 재실행을 무시하고, `contentResolver.getType`·인텐트 선언 타입·URI 경로를 순차적으로 확인하는 `inferExtension()` 추가

### 이슈 3: Windows 설치 시 기존 사용자의 기본 문서 앱 설정 침해 방지
- **원인**: 확장자 기본값을 덮어쓰면 사용자가 기존에 쓰던 한컴오피스·MS Office·PDF 뷰어 연결이 깨짐
- **해결**: `HKCU\Software\Classes\<ext>\OpenWithProgids`와 `RegisteredApplications`만 등록하고, 충돌 시 즉시 중단 및 `rollback` 스택으로 복구하도록 설계

---

## 📝 코드 구조

```text
신규/주요 변경 파일 (워드바로 1.1.0):
├── barodoc/
│   ├── lib/slides.dart                # PPT/PPTX 파서 (+366)
│   ├── lib/slide_view.dart            # 슬라이드 뷰어 UI (+146)
│   ├── test/slides_test.dart          # PPT/PPTX 파서 테스트 (+213)
│   └── test/external_open_test.dart   # 외부 열기 위젯·설정 테스트 (+156)
├── Windows/
│   ├── Slides.cs                      # Windows PPT/PPTX 파서 (+298)
│   ├── Installer.cs                   # HKCU 설치·제거·롤백·검증 (+308)
│   └── build-installer.ps1            # 설치 파일 빌드 및 -Check 스크립트 (+34)
└── assets/
    ├── mobile.png                     # 모바일 홈 스크린샷
    └── presentation.png               # 모바일 PPTX 슬라이드 스크린샷
```

---

## 💡 배운 점

1. **증분 저장 바이너리 포맷 처리**: 구형 `PPT`의 `CurrentUserAtom`과 `PersistDirectory` 체인을 추적하며 순환 참조 방어까지 테스트로 검증
2. **외부 인텐트 생명주기 관리**: 콜드 스타트(`start` + `opening`)와 웜 스타트(`onNewIntent`) 모두에서 자연스럽게 문서 화면으로 전환되는 상태 흐름 설계
3. **테스트 가능한 설치기 아키텍처**: 전처리기(`INSTALLER_TEST`)로 OS 레지스트리 의존성을 메모리 딕셔너리로 치환해 설치기의 롤백·충돌 복구 로직을 안전하게 자동 검증

---

## 📊 작업 통계

- **관련 커밋**: `89af1ce` (PR `#3`: 워드바로 1.1.0 · PowerPoint 읽기, 첨부파일 바로 열기, Windows 설치)
- **변경 통계 (`git show --shortstat`)**: `32 files changed, 1872 insertions(+), 119 deletions(-)`
- **주요 추가 파일**: `slides.dart`, `slide_view.dart`, `Slides.cs`, `Installer.cs`, `build-installer.ps1`, `slides_test.dart`, `external_open_test.dart`, `mobile.png`, `presentation.png`

---

## 🎯 향후 계획

1. 포트폴리오 문서화 및 아키텍처·트러블슈팅 정리
2. iOS 실기기 테스트 및 스토어 배포용 서명 구성 검토
3. 대용량 문서 및 다양한 실전 오피스 파일 호환성 지속 보완
