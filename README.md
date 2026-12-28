# 📖 워드바로 (WordBaro)

> **"광고와 로그인 없이 기기에서 바로 여는 모바일·Windows 문서 뷰어"**

Android·iOS(Flutter)와 Windows(C# / WPF)에서 PDF, 한글(HWP/HWPX), Word(DOC/DOCX), Excel(XLS/XLSX), PowerPoint(PPT/PPTX) 문서를 오프라인으로 읽는 크로스 플랫폼 문서 뷰어입니다.  
외부 오피스 프로그램이나 서버 전송 없이 기기 내부에서 문서 구조를 직접 해석해 안전하고 빠르게 미리 볼 수 있습니다.

![Flutter](https://img.shields.io/badge/Flutter-3.38.9-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.10.8-0175C2?logo=dart&logoColor=white)
![C#](https://img.shields.io/badge/C%23-.NET_Framework_4.8-512BD4?logo=dotnet&logoColor=white)
![WPF](https://img.shields.io/badge/WPF-Windows_x64-0078D4?logo=windows&logoColor=white)
![Android](https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white)
![iOS](https://img.shields.io/badge/iOS-13%2B-000000?logo=apple&logoColor=white)

<p align="center">
  <img src="./screenshot/wb-windows-home.png" width="60%" alt="워드바로 Windows 첫 화면" />
  <img src="./screenshot/wb-mobile-home.png" width="30%" alt="워드바로 모바일 문서 목록 화면" />
</p>

---

## 💡 프로젝트 소개

**워드바로 1.1.0**은 별도의 로그인·광고·클라우드 업로드 없이 기기 안에서 주요 오피스 문서와 PDF를 바로 확인할 수 있도록 만든 모바일(Flutter) 및 데스크톱(Windows WPF) 문서 뷰어입니다.

### 핵심 컨셉

- **완전 오프라인 기기 내 처리**: 문서 파일을 인터넷이나 외부 서버로 전송하지 않으며 원본 파일을 수정하지 않음
- **자체 문서 구조 파서**: 한컴오피스나 Microsoft Office 없이 ZIP/XML(`DOCX`, `HWPX`, `XLSX`, `PPTX`)과 OLE2 복합 문서(`HWP 5.x`, `DOC`, `XLS BIFF8`, `PPT`)를 직접 해석
- **받은 파일 바로 열기**: Android의 열기·공유 요청(카카오톡 등)과 Windows 탐색기의 연결 프로그램·드래그 앤 드롭 지원
- **스마트 문서 사본 관리**: 모바일에서 파일 **이름과 SHA-256 내용 해시**를 함께 비교해 즐겨찾기를 유지하면서도 수정본을 안전하게 분리 보관

---

## 🎯 프로젝트 특징

### 기술적 특징

| 특징 | 설명 |
| --- | --- |
| **자체 바이너리·XML 문서 파서** | Dart(`archive`, `xml`)와 C#(`.NET Framework 4.8`)으로 9개 문서 형식의 본문·표·시트·슬라이드·그림을 직접 해석 |
| **SHA-256 기반 사본 식별 (Isolate)** | 파일 내용 해시와 파일명을 조합해 사본 키를 생성하며, Dart 별도 `Isolate`에서 해시를 계산해 UI 끊김 방지 |
| **네이티브 PDF 렌더링 & 프로세스 격리** | Android `PdfRenderer`, iOS `PDFKit`, Windows `Windows.Data.Pdf` 사용. Windows는 별도 워커 프로세스(`--pdf-reader`)와 표준 입출력 파이프로 격리 |
| **리소스·보안 방어 설계** | 파일 크기 상한(PDF 100MB, 기타 40MB), 압축 해제 예산, XML XXE 차단, 재귀 깊이·셀 수·이미지 픽셀 수 제한 적용 |
| **비침습 Windows 설치기** | 관리자 권한 없이 현재 계정(`HKCU`)에 설치하며 기존 기본 앱(`UserChoice`)을 변경하지 않고 `OpenWithProgids`만 등록, 실패 시 자동 롤백 |

### 사용자 경험 특징

- **즉시 체험 가능한 예시 문서**: 모바일과 Windows 첫 화면 모두에서 내장 예시 PDF(`guide.pdf`)를 열어 페이지 이동과 확대를 바로 시험 가능
- **최근 문서 & 즐겨찾기**: 파일 형식별 필터(전체/PDF/한글/Word/Excel/PPT), 파일명 검색, 즐겨찾기 관리 지원
- **원본 보호**: 모바일 사본 삭제나 Windows 최근 기록 삭제 시에도 원본 파일은 그대로 유지
- **직관적인 조작**: Windows 단축키(`Ctrl+O`, `Ctrl+F`, `F3`, `Ctrl+휠`, `Page Up/Down`, `Esc`, `F1`) 및 모바일 글자 크기 조절(`A-`/`A+`)

---

## ⏱️ 개발 기간

**2026.12.21 ~ 2026.12.24 (4일 · 주요 커밋 2일)**

---

## 🛠 사용 기술

### Mobile (Flutter · Android / iOS)

| 기술명 | 설명 |
| --- | --- |
| ![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white) | Flutter 3.38.9 (Material 3) - Android/iOS 크로스 플랫폼 UI |
| ![Dart](https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white) | Dart 3.10.8 (SDK `>=3.10.0 <4.0.0`) - 문서 파서, 사본 라이브러리, Isolate 처리 |
| ![Kotlin](https://img.shields.io/badge/Kotlin-7F52FF?logo=kotlin&logoColor=white) | Android 네이티브 브리지 (`MainActivity.kt`, `PdfRenderer`, `FileProvider`, `ACTION_VIEW`/`ACTION_SEND`) |
| ![Swift](https://img.shields.io/badge/Swift-F05138?logo=swift&logoColor=white) | iOS 네이티브 브리지 (`AppDelegate.swift`, `PDFKit`, `QuickLook`, `UIDocumentPickerViewController`) |
| ![archive](https://img.shields.io/badge/archive-^3.6.1-0175C2?logo=dart&logoColor=white) | ZIP 아카이브 및 Deflate 압축 해제 (`DOCX`, `HWPX`, `XLSX`, `PPTX`, `HWP`) |
| ![xml](https://img.shields.io/badge/xml-^6.5.0-0175C2?logo=dart&logoColor=white) | OOXML 및 HWPX 문서 XML 파싱 |
| ![crypto](https://img.shields.io/badge/crypto-^3.0.6-0175C2?logo=dart&logoColor=white) | 파일 내용 SHA-256 해시 계산 |
| ![intl](https://img.shields.io/badge/intl-^0.20.2-0175C2?logo=dart&logoColor=white) | 날짜·숫자 포맷 및 한국어 로캘 지원 |

### Desktop (Windows x64)

| 기술명 | 설명 |
| --- | --- |
| ![C#](https://img.shields.io/badge/C%23-512BD4?logo=dotnet&logoColor=white) | C# (.NET Framework 4.8, `csc.exe` 직접 빌드, 외부 패키지 의존성 없음) |
| ![WPF](https://img.shields.io/badge/WPF-0078D4?logo=windows&logoColor=white) | Windows Presentation Foundation 데스크톱 UI (`Main.xaml`, `Main.cs`) |
| ![WinRT](https://img.shields.io/badge/Windows.Data.Pdf-0078D4?logo=windows&logoColor=white) | Windows 내장 WinRT PDF 렌더링 엔진 (별도 워커 프로세스 격리) |
| ![PowerShell](https://img.shields.io/badge/PowerShell-5391FE?logo=powershell&logoColor=white) | 앱 빌드(`build.ps1`) 및 설치기 빌드·자동 검증(`build-installer.ps1 -Check`) |

---

## 📄 주요 기능

### 📂 9개 문서 형식 오프라인 읽기

| 문서 | 읽을 수 있는 내용 |
| --- | --- |
| **PDF** | 페이지 보기, 확대/축소 및 페이지 이동 (Android `PdfRenderer`, iOS `PDFKit`, Windows `Windows.Data.Pdf`) |
| **한글 HWP 5.x, HWPX** | 본문과 표 안의 글 추출 |
| **Word DOC, DOCX** | Word 97–2003 및 일반 Word 문서의 문단과 제목 |
| **Excel XLS, XLSX** | Excel 97–2003 BIFF8 및 일반 Excel의 시트별 저장된 셀 값 |
| **PowerPoint PPT, PPTX** | 슬라이드 순서별 제목·본문, PPTX 표 내용 및 일부 PNG·JPEG 그림 |

> PDF는 100MB, 나머지 형식은 40MB까지 미리 볼 수 있습니다. 원본 슬라이드 배치와 애니메이션, 편집, 인쇄, 수식 재계산, OCR, 암호·보호 문서는 지원하지 않습니다.

<details>
<summary>📸 스크린샷 보기</summary>

#### 모바일 PPTX 슬라이드 뷰어

<p align="center">
  <img src="./screenshot/wb-mobile-pptx.png" width="320" alt="휴대폰에서 표와 그림이 포함된 PPTX의 첫 슬라이드를 읽는 화면" />
</p>

</details>

### 📥 받은 파일 바로 열기 & Windows 설치

- **Android**: 카카오톡 등에서 첨부파일을 내려받고 열기(`ACTION_VIEW`) 또는 공유(`ACTION_SEND`) 메뉴에서 워드바로를 선택하면 홈 화면을 거치지 않고 문서 화면으로 즉시 이동
- **iOS**: 파일 앱의 문서 열기 연결 및 `UIDocumentPickerViewController`, `QuickLook` 원본 미리보기 지원
- **Windows**: `WordBaroSetup.exe` 설치 시 시작 메뉴와 탐색기 **연결 프로그램**에 9개 확장자가 등록되며 기존 기본 앱은 유지. 탐색기 드래그 앤 드롭 및 `Ctrl+O` 열기 지원

<details>
<summary>📸 스크린샷 보기</summary>

#### Windows 첫 화면 & 모바일 문서 목록

<p align="center">
  <img src="./screenshot/wb-windows-home.png" width="60%" alt="워드바로 Windows 첫 화면의 파일 열기 버튼, 끌어놓기 영역, 최근 문서와 즐겨찾기 탭" />
  <img src="./screenshot/wb-mobile-home.png" width="30%" alt="휴대폰 문서 목록과 파일 형식별 필터" />
</p>

</details>

### 🗂️ SHA-256 기반 문서 사본 관리 (모바일)

모바일에서 같은 이름의 문서를 다시 열 때 즐겨찾기를 유지하면서도 수정본을 놓치지 않도록 **파일 이름과 내용(SHA-256 해시)** 을 함께 비교해 사본 저장 위치를 결정합니다.

| 가져온 파일 | 최근 문서에 남는 기록 |
| --- | --- |
| **이름과 내용이 모두 같음** | 기존 사본을 열고 즐겨찾기를 유지합니다. 마지막으로 연 시각만 갱신됩니다. |
| **이름은 같고 내용이 바뀜** | 수정본을 새 사본으로 저장합니다. 이전 문서도 계속 열 수 있습니다. |
| **내용은 같고 이름이 바뀜** | 두 이름을 구분할 수 있도록 파일을 따로 보관합니다. |

- 최근 문서 메뉴에서 사본을 삭제해도 기기의 원본 파일은 남습니다.
- Windows는 별도 사본을 만들지 않고 최근 50개 파일 경로와 즐겨찾기만 `%LOCALAPPDATA%\WordBaro\recent.txt`에 저장합니다.

---

## 🎨 UI/UX 특징

- **깨끗한 문서 중심 디자인**: 파란색 계열(`#3954DB`) 포인트와 밝은 배경(`#F5F7FC`), Material 3 컴포넌트로 가독성을 높인 UI
- **기기별 맞춤 인터페이스**: 모바일은 필터 칩·스와이프 슬라이드·글자 크기 조절(`A-`/`A+`), Windows는 드래그 앤 드롭 영역·키보드 단축키·시트 셀 상단 미리보기 제공
- **안심 안내**: 홈 하단에 "문서는 이 기기에서만 처리해요 / 파일을 기기에서만 읽어요" 표시로 오프라인 동작을 명확히 전달

---

## 🚀 시작하기

### 필수 요구사항

- **모바일 (Flutter)**: Flutter 3.38.9+, Dart 3.10.8+, Android 빌드 시 JDK 21 / Android SDK 36 / NDK 27.0.12077973 (Android 7.0+ 대상), iOS 빌드 시 macOS Xcode (iOS 13+ 대상)
- **Windows (WPF)**: Windows 10/11 x64, .NET Framework 4.8 (추가 NuGet 패키지 불필요)

### 설치 및 실행

#### 모바일 (Flutter)

```bash
# 저장소 클론
git clone https://github.com/ykim453/wordbaro.git
cd wordbaro/barodoc

# 의존성 설치 및 정적 분석·테스트
flutter pub get
flutter analyze
flutter test --concurrency=1

# Android 릴리스 APK 빌드
flutter build apk --release

# iOS 프로젝트 준비 (macOS)
flutter build ios --config-only --no-codesign
open ios/Runner.xcworkspace
```

#### Windows (C# / WPF)

```powershell
cd wordbaro\Windows

# 실행 파일 빌드 (WordBaro.exe 생성)
.\build.ps1

# 설치 파일 빌드 (WordBaroSetup.exe 생성)
.\build-installer.ps1

# 격리된 환경에서 설치·재설치·제거·충돌 복구 자동 검증
.\build-installer.ps1 -Check
```

### 환경 변수

서버나 외부 API를 사용하지 않는 완전 오프라인 앱이므로 별도의 환경 변수(`.env`) 설정이 필요하지 않습니다.

> 자세한 플랫폼별 빌드·서명 및 사용 안내는 [모바일 개발 안내](./barodoc/README.md), [Windows 빌드 안내](./Windows/README.md), [Windows 사용 안내](./Windows/안내.txt)를 참고하세요.

---

## 📁 프로젝트 구조

```
wordbaro/
├── barodoc/                      # 모바일 앱 (Flutter · Dart)
│   ├── lib/
│   │   ├── main.dart             # 홈, 최근 문서·즐겨찾기 목록, 외부 열기 수신
│   │   ├── library.dart          # SHA-256 기반 사본 저장소 및 즐겨찾기 관리
│   │   ├── reader.dart           # ZIP/XML 문서 파서 (DOCX, HWPX, XLSX) 및 진입점
│   │   ├── legacy.dart           # OLE2 바이너리 파서 (HWP 5.x, DOC, XLS BIFF8)
│   │   ├── slides.dart           # PowerPoint 파서 (PPT, PPTX)
│   │   ├── viewer.dart           # PDF·본문·스프레드시트 뷰어 화면
│   │   └── slide_view.dart       # PowerPoint 슬라이드 뷰어 화면
│   ├── android/                  # Android 네이티브 (MainActivity.kt, FileProvider, PdfRenderer)
│   ├── ios/                      # iOS 네이티브 (AppDelegate.swift, PDFKit, QuickLook)
│   ├── test/                     # 문서 파서·슬라이드·외부 열기·위젯 테스트
│   ├── tool/                     # CLI 확인 도구(check.dart) 및 아이콘 생성기(icons.dart)
│   ├── README.md                 # 모바일 개발·빌드 안내
│   └── THIRD_PARTY_NOTICES.md    # Flutter 라이선스 고지
├── Windows/                      # Windows 데스크톱 앱 (C# · WPF)
│   ├── Main.xaml / Main.cs       # UI 레이아웃, 드래그 앤 드롭, 단축키, 뷰어
│   ├── Models.cs                 # 문서 모델, 파일 크기 검증, 최근 기록 관리
│   ├── PdfHost.cs / Pdf.cs       # 별도 프로세스 PDF IPC 호스트 및 WinRT PDF 렌더러
│   ├── Office.cs                 # DOCX, HWPX, XLSX 파서
│   ├── Legacy.cs                 # HWP 5.x, DOC, XLS BIFF8 파서
│   ├── Slides.cs                 # PPT, PPTX 파서
│   ├── Installer.cs              # HKCU 설치·제거·롤백 및 자동 검증기
│   ├── build.ps1                 # WordBaro.exe 빌드 스크립트
│   ├── build-installer.ps1       # WordBaroSetup.exe 빌드 및 -Check 테스트 스크립트
│   ├── README.md                 # Windows 빌드·구조 안내
│   └── 안내.txt                  # Windows 사용 안내 및 단축키
├── assets/                       # 원본 소개 이미지
├── screenshot/                   # 포트폴리오 문서용 스크린샷
└── docs/                         # 아키텍처·개발일지·트러블슈팅 문서
```

---

## ✨ 주요 기능 요약

| 기능 | 기술적 특징 |
| --- | --- |
| PDF 뷰어 | Android `PdfRenderer`, iOS `PDFKit`, Windows 별도 프로세스 `Windows.Data.Pdf` |
| 한글·Word·Excel 파서 | ZIP/XML(`DOCX`/`HWPX`/`XLSX`) 및 OLE2(`HWP 5.x`/`DOC`/`XLS`) 자체 구현 |
| PowerPoint 뷰어 | `PPT` 현재 편집본(`PersistDirectory`) 추적, `PPTX` 슬라이드·표·PNG/JPEG 그림 표시 |
| 문서 사본 관리 | Dart `Isolate` 기반 SHA-256 해시 + 파일명 조합 키, `info.json` 원자적 저장 |
| 외부 파일 바로 열기 | Android `ACTION_VIEW`/`ACTION_SEND` 및 MIME 추론, Windows 연결 프로그램·드래그 앤 드롭 |
| Windows 설치·제거 | `HKCU` 전용 `OpenWithProgids` 등록, 기본 앱 보존, 실패 시 롤백, `-Check` 자동 검증 |

---

## 📚 상세 문서

- [모듈 및 플랫폼 연동 문서 (API.md)](./docs/API.md) - MethodChannel, Windows PDF IPC 프로토콜, 핵심 모듈 구조
- [개발일지 요약](./docs/개발일지%20요약.md) - 전체 개발 일정 및 릴리스 요약
- [DAY 1 개발일지](./docs/DAY1_개발일지.md) - 프로젝트 소개, 모바일·Windows 앱 초기 구현 및 테스트
- [DAY 2 개발일지](./docs/DAY2_개발일지.md) - 워드바로 1.1.0 (PowerPoint, 외부 파일 바로 열기, Windows 설치기)
- [트러블슈팅](./docs/트러블슈팅.md) - 주요 기술 이슈 및 해결 과정
- [모바일 개발 안내](./barodoc/README.md) · [Windows 빌드 안내](./Windows/README.md) · [Windows 사용 안내](./Windows/안내.txt) · [서드파티 고지](./barodoc/THIRD_PARTY_NOTICES.md)

---

## 🎯 프로젝트 성과

- ✅ Android·iOS(Flutter)와 Windows(WPF) 양 플랫폼에서 9개 문서 형식 오프라인 뷰어 구현
- ✅ 외부 오피스 앱·서버 의존성 없이 바이너리/XML 파서 및 PDF 렌더링 파이프라인 자체 구축
- ✅ 모바일 단위·위젯 테스트(`reader_test`, `slides_test`, `external_open_test`, `widget_test`) 및 Windows 설치기 자동 검증(`-Check`) 구축
- ✅ 워드바로 1.1.0 릴리스(PowerPoint 지원, 외부 첨부파일 바로 열기, Windows 비침습 설치기) 완료

---

## 💡 배운 점

- **문서 포맷 내부 구조 이해**: OOXML(ZIP/XML)과 구형 OLE2 복합 문서(HWP 5.x, DOC, XLS BIFF8, PPT)의 스트림·레코드 구조를 직접 파싱하며 스펙 준수와 예외 처리의 중요성을 체득
- **플랫폼 네이티브 연동**: Flutter `MethodChannel`을 통한 Android/iOS 파일 접근 권한(`content://`, security-scoped URL)과 네이티브 PDF 엔진 연동 경험
- **프로세스 격리와 리소스 방어**: Windows WinRT PDF 렌더러를 별도 프로세스로 분리하고, 압축 폭탄·XXE·초대형 이미지 등 악성·손상 문서에 대한 방어 한도를 설계
- **안전한 설치기 설계**: 사용자 기존 기본 앱 설정을 건드리지 않는 레지스트리 등록과 롤백·격리 테스트 패턴 구현

---

## 📜 출처 및 저작권 고지

본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.  
Flutter 기본 템플릿 파일의 라이선스는 [THIRD_PARTY_NOTICES.md](./barodoc/THIRD_PARTY_NOTICES.md)를 참고하세요.

[김예솔의 프로젝트 모음으로 돌아가기](https://github.com/ykim453)

---

**개발 기간**: 2026년 12월 21일 ~ 12월 24일  
**버전**: 1.1.0
