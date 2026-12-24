# 워드바로 Windows

Windows x64용 WPF 읽기 전용 뷰어입니다. 모바일판과 별도로 빌드합니다.

Windows 10/11과 .NET Framework 4.8을 사용합니다. 소스 폴더에서 PowerShell로 `./build.ps1`을 실행하면 `WordBaro.exe`가 생성됩니다. 추가 의존성을 내려받지 않습니다. Main.xaml, guide.pdf, book.ico는 빌드할 때 포함합니다.

## 설치 파일 만들기

앱을 빌드한 뒤 `./build-installer.ps1`로 `WordBaroSetup.exe`를 만들고 실행합니다. 현재 사용자 계정에 설치하며 시작 메뉴와 탐색기에서 9개 확장자를 연결 프로그램으로 선택할 수 있습니다. 파일별 기본 앱은 바꾸지 않습니다. Windows 설정의 설치된 앱 목록에서 제거할 수 있습니다.

`./build-installer.ps1 -Check`로 격리된 임시 폴더와 메모리 내 설정을 사용해 설치, 재설치, 제거, 충돌 시 복구를 검사합니다.

## 소스 구성

- Main.cs와 Main.xaml은 파일 선택, 끌어놓기, 최근 문서, 읽기 화면을 담당합니다.
- Models.cs는 문서 내용과 최근 경로를 관리합니다.
- Pdf.cs와 PdfHost.cs는 Windows.Data.Pdf로 페이지를 그립니다. 같은 실행 파일을 작업 프로세스로 사용해 WinRT 렌더러와 WPF 화면의 종료 시점을 분리합니다. 파이프는 파일 데이터와 페이지 이미지만 전달하고, 문서를 닫으면 종료됩니다.
- Office.cs는 DOCX, HWPX, XLSX를 읽습니다.
- Legacy.cs는 HWP 5.x, DOC, XLS를 읽습니다.
- Slides.cs는 PPT와 PPTX의 슬라이드별 텍스트와 일부 그림을 읽습니다.
- Installer.cs는 현재 계정에서 설치와 제거를 처리합니다.

지원 범위와 단축키는 안내.txt를 참고하세요.

본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.
