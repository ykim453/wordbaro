# 워드바로

휴대폰에서 파일을 선택해 읽는 Flutter 문서 뷰어입니다. Android와 iOS용 소스를 포함합니다. 계정이나 서버 없이 기기에서 문서를 처리합니다.

## 사용법

- 홈에서 **파일 선택**을 누르거나, 파일 앱의 연결 프로그램에서 워드바로를 고릅니다. Android에서는 카카오톡에서 내려받은 문서를 열거나 공유할 때 워드바로를 고르면 홈을 거치지 않고 해당 문서가 열립니다. 다른 앱이 전달하는 파일 형식에 따라 목록에 표시되지 않을 때는 워드바로에서 직접 선택하세요.
- **예시 PDF 열어보기**로 페이지 넘기기와 확대를 확인할 수 있습니다.
- 최근 문서에서 별을 누르면 즐겨찾기에 모입니다. 돋보기로 파일 이름을 찾고, 더보기에서 앱에 보관한 사본을 공유하거나 지울 수 있습니다.
- 같은 이름과 내용을 다시 열면 기존 사본을 사용합니다. 원본을 수정하면 다시 가져오세요. 파일 내용이 달라지면 별도의 사본이 생깁니다. 앱 삭제 시 사본과 별표가 사라집니다.
- 원본 파일과 기기 밖의 백업은 변경하지 않습니다. 공유할 때는 원본과 동일한 파일이 전달되므로 숨긴 시트나 메모가 포함될 수 있습니다.

## 지원 범위

| 종류 | 제공하는 기능 |
| --- | --- |
| PDF | Android PdfRenderer와 iOS PDFKit으로 페이지를 표시합니다. 파일당 최대 100MB입니다. |
| 한글 HWP 5.x, HWPX | 본문과 표 안의 글을 읽습니다. 표의 격자와 원래 배치를 재현하지 않습니다. |
| Word DOC, DOCX | Word 97–2003 및 일반 Word 문서의 본문을 읽습니다. 일부 구형 문자 인코딩과 그림, 개체는 생략될 수 있습니다. |
| Excel XLS, XLSX | Excel 97–2003 BIFF8 및 일반 Excel의 시트와 저장된 셀 값을 읽습니다. 수식을 다시 계산하지 않습니다. 계산 결과가 없는 경우 수식 자체가 표시되거나 빈칸으로 보일 수 있습니다. |
| PowerPoint PPT, PPTX | 슬라이드 순서에 맞게 제목과 본문을 표시합니다. PPTX에서는 표 안의 글과 일부 PNG·JPEG 그림도 볼 수 있습니다. 옆으로 넘기거나 아래에서 글자 크기를 바꿉니다. 원래 배치와 애니메이션은 생략합니다. |

PDF 외 문서의 앱 내 미리보기는 40MB까지입니다. 압축 해제 크기, XML 복잡도, 셀 개수에도 제한을 둡니다. 잠금·암호·배포용 문서와 매우 큰 문서는 열리지 않을 수 있습니다. 중요한 서식과 값은 원본 작성 앱에서 확인하세요. 문서 편집과 OCR은 제공하지 않습니다.

본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.

[한컴 공개 문서](https://www.hancom.com/support/downloadCenter/hwpOwpml) · [Microsoft Office 파일 형식](https://learn.microsoft.com/openspecs/office_file_formats/) · [Flutter iOS 개발 환경](https://docs.flutter.dev/platform-integration/ios/setup)

## 개발 및 확인

Flutter 3.38.9와 Dart 3.10.8 기준입니다. Android 빌드는 JDK 21, Android SDK 36, NDK 27.0.12077973을 사용했습니다. Android 7.0 이상이 대상입니다.

```sh
flutter pub get
flutter analyze
flutter test --concurrency=1
flutter build apk --release
```

개인 테스트 APK는 로컬 테스트 키로 서명합니다. 스토어 등록 전에는 별도 배포용 키와 고유한 앱 식별자를 설정하세요. 기존 테스트 APK를 다른 키로 교체하려면 사본을 먼저 백업하세요. 소스에는 개인 키와 기기별 SDK 경로를 넣지 않았습니다.

iPhone용 앱은 macOS의 Xcode와 Apple 개발 서명이 필요합니다. iOS 13 이상을 대상으로 합니다. Mac에서 의존성을 받은 뒤 아래 순서로 준비합니다.

```sh
flutter build ios --config-only --no-codesign
open ios/Runner.xcworkspace
```

Xcode에서 Runner의 Signing & Capabilities에 개발 팀과 사용 가능한 Bundle Identifier를 지정하고 연결한 iPhone에서 실행합니다. 파일 앱과 문서 열기 연결, 사본 저장, 공유, PDF 표시를 실제 기기에서 확인하세요.

## 소스 위치

- lib/main.dart에 홈, 파일 가져오기와 최근 목록이 있습니다.
- lib/library.dart가 사본과 즐겨찾기를 관리합니다.
- lib/reader.dart와 lib/legacy.dart에서 문서 구조를 해석합니다.
- lib/slides.dart는 PPT와 PPTX에 저장된 슬라이드 순서와 내용을 읽습니다.
- lib/viewer.dart와 lib/slide_view.dart는 문서와 슬라이드를 표시합니다.
- android와 ios에 운영체제별 파일 선택, 공유 및 PDF 처리 코드가 있습니다.
- tool/check.dart는 테스트 파일 경로를 인수로 받아 일부 본문과 셀을 콘솔에 출력합니다. 공개 예제에서만 사용하세요.
