# 앱 구조 및 모듈·플랫폼 연동 문서

워드바로(WordBaro)는 외부 서버 API 없이 기기 내부에서 문서를 처리하는 완전 오프라인 앱입니다.  
따라서 본 문서는 서버 REST API 대신 **모바일(Flutter ↔ Android/iOS) MethodChannel 인터페이스**, **Windows PDF 워커 프로세스 IPC 프로토콜**, 그리고 **핵심 문서 파서·저장소 모듈 구조**를 정리합니다.

---

## 🔌 1. Flutter ↔ 네이티브 MethodChannel (`kr.yesol.barodoc/files`)

모바일 앱(`barodoc/lib/library.dart`, `barodoc/lib/main.dart`, `barodoc/lib/viewer.dart`)은 단일 MethodChannel을 통해 Android(`MainActivity.kt`) 및 iOS(`AppDelegate.swift`) 네이티브 기능과 통신합니다.

### Flutter → Native 호출 메서드

| 메서드 | 인자 (Arguments) | 반환값 (Response) | 지원 플랫폼 | 설명 |
| --- | --- | --- | --- | --- |
| `start` | 없음 | `{ "directory": String, "opening": bool }` | Android, iOS | 앱 내부 라이브러리 디렉터리 경로를 초기화·반환하고, 외부 앱에서 전달된 대기 문서가 있는지(`opening`) 알림 |
| `pick` | 없음 | `{ "path": String, "name": String } \| null` | Android, iOS | 시스템 파일 선택기(`ACTION_OPEN_DOCUMENT` / `UIDocumentPickerViewController`)를 열어 임시 사본 경로와 파일명 반환 |
| `pdf` | `{ "path": String, "page"?: int, "width"?: int }` | `int` (페이지 수) 또는 `Uint8List` (JPEG 바이트) | Android, iOS | `page` 생략 시 전체 페이지 수 반환, 지정 시 해당 페이지를 지정 폭(기본 1400px, 픽셀 상한 5.5M)으로 렌더링해 JPEG(품질 94) 반환 |
| `share` | `{ "path": String }` | `null` | Android, iOS | 앱 내부 사본을 OS 공유 시트(`FileProvider` + `ACTION_SEND` / `UIActivityViewController`)로 전달 |
| `preview` | `{ "path": String }` | `null` | iOS | `QLPreviewController`(QuickLook)를 통해 OS 원본 미리보기 표시 |

### Native → Flutter 이벤트 콜백

| 메서드 | 인자 (Arguments) | 설명 |
| --- | --- | --- |
| `incoming` | `{ "path": String, "name": String }` | Android `ACTION_VIEW`/`ACTION_SEND` 또는 iOS `application(_:open:options:)`로 외부 파일이 전달되어 임시 파일로 복사 완료되었을 때 호출 |
| `failed` | `String` (오류 메시지) | 외부 파일 수신·복사 중 크기 초과(100MB), 미지원 형식, 권한 오류 등이 발생했을 때 호출 |

### 경로 보안 검증

- Android `MainActivity.kt`의 `localFile(path)`와 iOS `AppDelegate.swift`의 `handle(_:_:)`는 전달된 `path`의 정규화 경로(`canonicalFile` / `resolvingSymlinksInPath()`)가 앱 전용 `library` 디렉터리 내부인지 검증한 뒤에만 `pdf`, `share`, `preview`를 허용합니다.
- Android `copyIn(uri, declared)`은 `content://` 스킴만 허용하며, 자기 자신의 `FileProvider` authority(`$packageName.files`)로부터의 재유입을 차단합니다.
- iOS는 라이브러리 디렉터리에 `isExcludedFromBackup = true`를 설정해 iCloud 백업 대상에서 제외합니다.

---

## 🔄 2. Windows PDF 워커 프로세스 IPC 프로토콜 (`PdfHost.cs` ↔ `Pdf.cs`)

Windows WPF 앱은 WinRT `Windows.Data.Pdf` 렌더러의 종료 시점과 WPF UI 디스패처를 분리하기 위해 자기 자신(`WordBaro.exe`)을 `--pdf-reader` 인자로 숨김 자식 프로세스로 실행하고, 표준 입력(`stdin`)과 표준 출력(`stdout`) 바이너리 파이프로 통신합니다.

### 실행 방식

```text
WordBaro.exe --pdf-reader
  - UseShellExecute = false
  - CreateNoWindow = true
  - RedirectStandardInput = true, RedirectStandardOutput = true
```

### 바이너리 패킷 규격 (Little-Endian)

#### 1) 초기화 (문서 로드)

| 방향 | 필드 | 타입 | 설명 |
| --- | --- | --- | --- |
| Host → Worker | `Marker` | `Int32` | 고정 매직 넘버 `0x50444631` (`"PDF1"`) |
| Host → Worker | `Size` | `Int32` | PDF 바이트 길이 (`1 ~ 104,857,600` 바이트, 최대 100MB) |
| Host → Worker | `Bytes` | `byte[Size]` | PDF 원본 바이트 데이터 (임시 파일 미생성) |
| Worker → Host | `PageCount` | `Int32` | 전체 페이지 수 (`<= 0`이면 열기 실패 처리) |

#### 2) 페이지 렌더링 요청/응답 (반복)

| 방향 | 필드 | 타입 | 설명 |
| --- | --- | --- | --- |
| Host → Worker | `PageNumber` | `Int32` | 0-based 페이지 인덱스 |
| Host → Worker | `TargetWidth` | `Double` | 요청 렌더링 폭 (내부적으로 폭 ≤ 3600px, 높이 ≤ 4800px, 면적 ≤ 9.5M px로 제한) |
| Worker → Host | `ImageSize` | `Int32` | 렌더링된 이미지 바이트 길이 (`0`이면 렌더링 실패, 상한 64MB) |
| Worker → Host | `ImageBytes` | `byte[ImageSize]` | `BitmapImage`로 디코딩 가능한 이미지 스트림 |

#### 3) 종료

- 문서를 닫아 `Pdf.Dispose()`가 호출되면 파이프 스트림이 닫히고, 워커는 `EndOfStreamException` 또는 `IOException`을 수신해 `0`으로 정상 종료합니다.

---

## 📦 3. 핵심 모듈 인터페이스

### 모바일 (Flutter · `barodoc/lib/`)

| 파일 | 주요 클래스 / 함수 | 역할 |
| --- | --- | --- |
| `library.dart` | `Format`, `Entry`, `Library`, `messageFor()` | 9개 확장자 분류, `Isolate.run` 기반 SHA-256 + 파일명 해시 키 생성, 사본 추가/목록/삭제, `info.json` 원자적 저장 |
| `reader.dart` | `Contents`, `Paragraph`, `Sheet`, `ReadIssue`, `readDocument()`, `parseDocument()` | 40MB 파일 크기 검사, ZIP(`_Package`)·XML 파싱(`DOCX`, `HWPX`, `XLSX`), XXE 및 압축 폭탄 방어 |
| `legacy.dart` | `_Compound`, `_hwp()`, `_doc()`, `_xls()` | OLE2 복합 문서(CFB) 파싱, HWP 5.x 본문/표, Word 97–2003, Excel BIFF8 시트·셀 해석 |
| `slides.dart` | `Slide`, `_pptx()`, `_ppt()`, `_Pictures` | PPTX 슬라이드 순서(`sldIdLst`)·표·PNG/JPEG 그림 추출, 구형 PPT `PersistDirectory` 기반 현재 편집본 추출 |
| `main.dart` | `WordBaro`, `LibraryHome` | 홈 UI, 형식별 필터, 검색, 외부 열기 큐(`enqueue`) 및 직렬 처리 |
| `viewer.dart` | `Viewer` | PDF 페이지 탐색·확대, 본문 텍스트 검색, Excel 시트 전환 및 셀 보기 |
| `slide_view.dart` | `SlideView` | PowerPoint 슬라이드 좌우 탐색, 글자 크기 조절(`A-`/`A+`), 임베디드 그림 표시 |

### Windows (C# / WPF · `Windows/`)

| 파일 | 주요 클래스 / 메서드 | 역할 |
| --- | --- | --- |
| `Models.cs` | `Document.Open()`, `Sheet`, `History`, `HistoryItem` | 문서 진입점, 파일 크기/셀 수 제한 검증, `%LOCALAPPDATA%\WordBaro\recent.txt` 최근 50건 및 즐겨찾기 관리 |
| `Office.cs` | `Office.Read()` | `DOCX`, `HWPX`, `XLSX` 및 `PPTX` ZIP/XML 파싱 진입 |
| `Legacy.cs` | `Legacy.Read()` | `HWP 5.x`, `DOC`, `XLS`(BIFF8) 및 `PPT` OLE2 바이너리 파싱 |
| `Slides.cs` | `Slide`, PPT/PPTX 리더 | 슬라이드별 제목·본문·표·PNG/JPEG 그림 추출 |
| `PdfHost.cs` / `Pdf.cs` | `Pdf.Load()`, `Pdf.Render()`, `Pdf.Serve()`, `NativePdf` | PDF 워커 프로세스 관리 및 `Windows.Data.Pdf` WinRT 비동기 어댑터 |
| `Main.cs` / `Main.xaml` | `MainWindow` | 파일 선택, 드래그 앤 드롭, 단축키(`Ctrl+O`, `Ctrl+F`, `F3`, `Esc`, `F1`), 읽기 화면 |
| `Installer.cs` | `Installer` | `HKCU` 기반 설치/제거, 9개 확장자 `OpenWithProgids` 등록, 실패 시 `rollback`, `INSTALLER_TEST` 모드 지원 |

---

## 🛡️ 4. 공통 문서 파싱 안전 제한

| 항목 | 제한값 | 적용 대상 |
| --- | --- | --- |
| PDF 파일 크기 | 최대 100 MB | 모바일, Windows |
| 오피스·한글 파일 크기 | 최대 40 MB | 모바일, Windows |
| ZIP 엔트리 수 / XML 예산 | 엔트리 10,000개 / 총 24 MB (단일 XML 12 MB) | `reader.dart` (`_Package`) |
| XML 보안 | `<!DOCTYPE`, `<!ENTITY` 포함 시 즉시 거부 | `reader.dart`, `Office.cs` |
| 본문 / 슬라이드 텍스트 | 총 3,000,000자, 70,000문단(또는 줄), 슬라이드 2,048장 | 모바일, Windows |
| 스프레드시트 셀 수 | 시트당 120,000셀 (Windows 전체 합계 200,000셀) | 모바일, Windows |
| PPTX 그림 제한 | 총 12 MB(파일당 4 MB), 슬라이드당 16장 / 전체 512장, 8192×8192px 및 6,000,000px 이하 | `slides.dart` (`_Pictures`) |
