# Compile packaging/windows/cutline.rc into packaging/windows/cutline.res with llvm-rc.
# Usage (from anywhere): pwsh -File packaging/windows/make-resource.ps1
# The .res can then be linked into cutline.exe so Explorer shows the icon and version info.
$ErrorActionPreference = "Stop"

$here = Split-Path -Parent $MyInvocation.MyCommand.Path

function Find-LlvmRc {
    $cmd = Get-Command llvm-rc -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @()
    if ($env:LLVM_HOME) { $candidates += (Join-Path $env:LLVM_HOME "bin\llvm-rc.exe") }
    $vsDirs = @(
        "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\BuildTools\VC\Tools\Llvm\x64\bin",
        "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\Community\VC\Tools\Llvm\x64\bin",
        "${env:ProgramFiles}\LLVM\bin"
    )
    foreach ($d in $vsDirs) { $candidates += (Join-Path $d "llvm-rc.exe") }
    foreach ($c in $candidates) {
        if (Test-Path $c) { return $c }
    }
    throw "llvm-rc was not found. Install LLVM (or Visual Studio's C++ LLVM component) or add llvm-rc to PATH."
}

$rc = Find-LlvmRc
$res = Join-Path $here "cutline.res"
Push-Location $here
try {
    & $rc /fo $res cutline.rc
    if ($LASTEXITCODE -ne 0) { throw "llvm-rc failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
Write-Host "wrote $res"
