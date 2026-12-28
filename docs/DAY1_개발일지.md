# DAY 1 개발일지 - 프로젝트 소개, 모바일·Windows 문서 뷰어 초기 구현

**날짜**: 2026년 12월 21일  
**목표**: 워드바로 저장소 초기화, 모바일(Flutter)·Windows(WPF) 문서 뷰어 핵심 소스 및 문서 파싱 테스트 구축

---

## 📋 오늘의 목표

1. 워드바로 프로젝트 개요·실행 화면·사본 관리 정책 문서화 (`#1`)
2. Flutter 모바일 앱(`barodoc/`) 구조 구축 및 Android/iOS 네이티브 브리지 구현 (`#2`)
3. PDF, 한글(HWP 5.x/HWPX), Word(DOC/DOCX), Excel(XLS/XLSX) 자체 문서 파서 및 뷰어 구현
4. Windows x64 WPF 앱(`Windows/`) 및 별도 프로세스 PDF 렌더러(`PdfHost.cs`, `Pdf.cs`) 구현
5. 문서 파싱 및 UI 위젯 자동 테스트(`reader_test.dart`, `widget_test.dart`) 작성

---

## ✅ 완료 작업

### 1. 저장소 초기화 및 프로젝트 소개 (`529d86d`, `13e372e` / PR `#1`)
- 초기 `README.md` 생성 후 워드바로의 실제 Windows 실행 화면(`assets/wordbaro.png`) 추가
- 같은 이름의 문서를 다시 열었을 때 **파일 이름과 SHA-256 내용 해시**를 함께 비교해 사본을 관리하는 정책 정리

### 2. 모바일 Flutter 앱 구현 (`922f56f` / PR `#2`)
- **문서 사본 라이브러리 (`barodoc/lib/library.dart`)**:
  - `Isolate.run`에서 SHA-256 해시 + 파일명 조합 키를 계산해 UI 끊김 없이 사본 저장
  - `info.json.new` → `renameSync` 방식의 원자적 메타데이터 저장 및 즐겨찾기 토글
- **자체 문서 파서 (`barodoc/lib/reader.dart`, `barodoc/lib/legacy.dart`)**:
  - ZIP/XML 기반 `DOCX`, `HWPX`, `XLSX` 파서 및 OLE2 복합 문서 기반 `HWP 5.x`, `DOC`, `XLS`(BIFF8) 파서 구현
  - 압축 해제 크기 제한(`_Limit`), XML `<!DOCTYPE`/`<!ENTITY` 차단, 재귀 깊이·셀 수·본문 길이 상한 적용
- **화면 및 뷰어 (`barodoc/lib/main.dart`, `barodoc/lib/viewer.dart`)**:
  - Material 3 기반 홈 화면, 최근 문서·즐겨찾기 탭, 파일 형식 필터, 파일명 검색, 예시 PDF(`assets/examples/guide.pdf`) 체험 기능 구현
  - PDF 페이지 이동·확대, 본문 텍스트 검색, Excel 시트 전환 뷰어 구현
- **네이티브 플랫폼 연동**:
  - Android(`MainActivity.kt`, `AndroidManifest.xml`, `paths.xml`): `kr.yesol.barodoc/files` MethodChannel, `PdfRenderer` 렌더링, `FileProvider` 공유
  - iOS(`AppDelegate.swift`, `Info.plist`): `UIDocumentPickerViewController`, `PDFKit` 렌더링, `QuickLook` 미리보기, `isExcludedFromBackup` 설정

### 3. Windows WPF 앱 구현 (`Windows/`)
- **UI 및 문서 모델 (`Main.xaml`, `Main.cs`, `Models.cs`)**:
  - 파일 선택, 탐색기 드래그 앤 드롭, 최근 문서 50건 및 즐겨찾기(`%LOCALAPPDATA%\WordBaro\recent.txt`) 관리
  - 단축키(`Ctrl+O`, `Ctrl+F`, `F3`, `Ctrl+휠`, `Esc`, `F1`) 지원
- **PDF 별도 프로세스 렌더링 (`PdfHost.cs`, `Pdf.cs`)**:
  - `Windows.Data.Pdf` WinRT 엔진을 별도 워커 프로세스(`WordBaro.exe --pdf-reader`)에서 실행해 WPF UI 디스패처와 분리
  - `IAsyncOperation`/`IAsyncAction`을 `TaskCompletionSource`로 어댑트해 전체 Windows SDK 없이 빌드 가능하도록 구성
- **오피스·한글 파서 (`Office.cs`, `Legacy.cs`) 및 빌드 스크립트 (`build.ps1`)**:
  - `DOCX`, `HWPX`, `XLSX`, `HWP 5.x`, `DOC`, `XLS` 파서 구현
  - `.NET Framework 4.8`의 `csc.exe`로 외부 패키지 없이 `WordBaro.exe` 단일 실행 파일 빌드

### 4. 테스트 및 도구 작성
- `barodoc/test/reader_test.dart`: 인메모리 ZIP/OLE2 픽스처를 활용한 `XLSX`, `HWP`, `DOCX`, 암호·손상 문서 예외 테스트 작성
- `barodoc/test/widget_test.dart`: 홈 화면 및 기본 위젯 동작 테스트 작성
- `barodoc/tool/check.dart`, `barodoc/tool/icons.dart`: CLI 파서 점검 도구 및 앱 아이콘 생성 스크립트 추가

---

## 🐛 주요 이슈 및 해결

### 이슈 1: 같은 이름의 문서 재열기 시 즐겨찾기 유실 및 수정본 덮어쓰기 우려
- **원인**: 파일 이름만으로 사본 경로를 정하면 같은 이름의 수정본이 기존 문서를 덮어쓰거나, 반대로 매번 새 사본을 만들면 즐겨찾기가 유지되지 않음
- **해결**: 파일 내용의 SHA-256 해시와 파일명을 조합(`sha256("$content/$name")`)해 사본 디렉터리 키를 생성하고, 해시 계산은 Dart `Isolate.run`으로 분리해 UI 블로킹 방지

### 이슈 2: Windows WPF UI와 WinRT PDF 렌더러의 수명·종료 시점 충돌
- **원인**: WPF 프로세스 내부에서 WinRT `Windows.Data.Pdf`를 직접 호출하면 UI 디스패처와 종료 시점이 얽힐 위험이 있음
- **해결**: 자기 자신(`WordBaro.exe --pdf-reader`)을 숨김 자식 프로세스로 실행하고 `stdin`/`stdout` 바이너리 파이프로 PDF 바이트와 페이지 이미지만 주고받도록 격리

---

## 📝 코드 구조

```text
wordbaro/
├── assets/wordbaro.png
├── barodoc/
│   ├── lib/ (main.dart, library.dart, reader.dart, legacy.dart, viewer.dart)
│   ├── android/ (MainActivity.kt, AndroidManifest.xml)
│   ├── ios/ (AppDelegate.swift, Info.plist)
│   ├── test/ (reader_test.dart, widget_test.dart)
│   └── tool/ (check.dart, icons.dart)
└── Windows/
    ├── Main.xaml, Main.cs, Models.cs
    ├── PdfHost.cs, Pdf.cs
    ├── Office.cs, Legacy.cs
    └── build.ps1, README.md, 안내.txt
```

---

## 💡 배운 점

1. **문서 포맷의 이중 구조**: 최신 OOXML/HWPX(ZIP+XML)와 구형 OLE2 복합 문서(HWP 5.x, DOC, XLS BIFF8)를 직접 파싱하면서 압축 해제 한도·XXE 차단 등 방어적 파싱의 중요성을 확인
2. **플랫폼별 네이티브 PDF 파이프라인**: Android `PdfRenderer`, iOS `PDFKit`, Windows `Windows.Data.Pdf`의 API 차이를 추상화해 일관된 페이지 렌더링 경험 구성
3. **무의존 빌드 구성**: Windows에서 `.NET Framework 4.8` 기본 컴파일러(`csc.exe`)와 `WinMetadata` 참조만으로 단일 실행 파일 빌드 가능

---

## 📊 작업 통계

- **관련 커밋**: `529d86d` (Initial commit), `13e372e` (PR `#1`), `922f56f` (PR `#2`)
- **변경 통계 (`git show --shortstat` 합계)**:
  - `529d86d`: 1 file changed, 2 insertions(+)
  - `13e372e`: 2 files changed, 32 insertions(+), 2 deletions(-)
  - `922f56f`: 92 files changed, 6,606 insertions(+)
- **누적 변경**: 95건 파일 작업, +6,640 / -2 라인

---

## 🎯 내일 계획

1. PowerPoint(`PPT`, `PPTX`) 슬라이드 파서 및 슬라이드 뷰어 구현 (모바일·Windows 공통)
2. Android 외부 앱(카카오톡 등) 첨부파일 열기·공유(`ACTION_VIEW`, `ACTION_SEND`) 바로 연결 강화
3. Windows 비침습 설치·제거 프로그램(`Installer.cs`, `build-installer.ps1`) 및 자동 검증 구현
