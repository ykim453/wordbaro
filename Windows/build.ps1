$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
$fx=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$meta=Join-Path $env:WINDIR 'System32\WinMetadata'
$compiler=Join-Path $fx 'csc.exe'
$refs=@('System.dll','System.Core.dll','System.Runtime.dll','System.Xml.dll','System.Xml.Linq.dll','System.Xaml.dll','System.IO.Compression.dll','System.IO.Compression.FileSystem.dll','System.Runtime.WindowsRuntime.dll','System.Runtime.InteropServices.WindowsRuntime.dll','WPF\WindowsBase.dll','WPF\PresentationCore.dll','WPF\PresentationFramework.dll')
$flags=@('/nologo','/platform:x64','/optimize+','/codepage:65001','/utf8output')
foreach($lib in $refs){$flags+="/r:$fx\$lib"}
foreach($lib in @('Foundation','Data','Storage','Graphics','UI')){$flags+="/r:$meta\Windows.$lib.winmd"}

$flags+='/resource:Main.xaml,Main.xaml','/resource:guide.pdf,guide.pdf','/win32icon:book.ico','/win32manifest:app.manifest'
$flags+='/target:winexe','/out:WordBaro.exe'
& $compiler @flags Main.cs Models.cs PdfHost.cs Office.cs Legacy.cs Slides.cs Pdf.cs
if($LASTEXITCODE -ne 0){throw "Build failed."}
