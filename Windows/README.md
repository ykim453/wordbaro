# 워드바로 Windows

Windows x64용 설치 없는 WPF 읽기 전용 뷰어입니다. 모바일판과 별도로 빌드합니다.

Windows 10/11과 .NET Framework 4.8을 사용합니다. 소스 폴더에서 PowerShell로 `./build.ps1`을 실행하면 `WordBaro.exe`가 생성됩니다. 추가 의존성을 내려받지 않습니다. Main.xaml, guide.pdf, book.ico는 빌드할 때 포함합니다.

- Main.cs와 Main.xaml은 파일 선택, 끌어놓기, 최근 문서, 읽기 화면을 담당합니다.
- Models.cs는 문서 내용과 최근 경로를 관리합니다.
- Pdf.cs와 PdfHost.cs는 Windows.Data.Pdf로 페이지를 그립니다. 같은 실행 파일을 작업 프로세스로 사용해 WinRT 렌더러와 WPF 화면의 종료 시점을 분리합니다. 파이프는 파일 데이터와 페이지 이미지만 전달하고, 문서를 닫으면 종료됩니다.
- Office.cs는 DOCX, HWPX, XLSX를 읽습니다.
- Legacy.cs는 HWP 5.x, DOC, XLS를 읽습니다.

지원 범위와 단축키는 안내.txt를 참고하세요.

본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.
