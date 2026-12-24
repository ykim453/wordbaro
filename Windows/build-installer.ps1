param([switch]$Check)
$ErrorActionPreference = 'Stop'
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$compiler = Join-Path $framework 'csc.exe'
Push-Location -LiteralPath $PSScriptRoot
try {
    if (-not (Test-Path -LiteralPath 'WordBaro.exe' -PathType Leaf)) {
        throw 'Build WordBaro.exe with build.ps1 first.'
    }
    $flags = @('/nologo','/platform:x64','/optimize+','/codepage:65001','/utf8output',
               '/resource:WordBaro.exe,WordBaro.exe','/win32icon:book.ico','/win32manifest:app.manifest')
    foreach ($lib in 'System.dll','System.Core.dll','System.Windows.Forms.dll','Microsoft.CSharp.dll') {
        $flags += "/r:$framework\$lib"
    }
    $file = 'WordBaroSetup.exe'
    if ($Check) {
        $testRoot = Join-Path $PSScriptRoot ('Setup Check ' + [Guid]::NewGuid().ToString('N'))
        [void][System.IO.Directory]::CreateDirectory($testRoot)
        $file = Join-Path $testRoot 'Check.exe'
        $flags += '/target:exe','/define:INSTALLER_TEST'
    } else {
        $flags += '/target:winexe'
    }
    & $compiler @flags "/out:$file" Installer.cs
    if ($LASTEXITCODE -ne 0) { throw 'Installer compilation failed.' }
    if ($Check) {
        & $file
        if ($LASTEXITCODE -ne 0) { throw 'Installer check failed.' }
        Remove-Item -LiteralPath $file
        [System.IO.Directory]::Delete($testRoot, $false)
    }
} finally {
    Pop-Location
}
