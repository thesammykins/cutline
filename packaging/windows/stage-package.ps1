#requires -Version 5.1
<#
.SYNOPSIS
    Stage the Windows release folder and zip from the built executable.

.DESCRIPTION
    Rebuilds dist\Cutline from scratch (executable, README, LICENSE, docs and the
    signed driver package) and writes dist\cutline-windows-x86_64.zip. Running
    this in CI keeps stale files from a previous run out of the release archive.

.PARAMETER Exe
    Path to the stamped Cutline executable.
.PARAMETER DistDir
    Output directory; defaults to <repo>\dist.
.PARAMETER DriverDir
    Directory holding the signed driver files; defaults to <DistDir>\driver.
#>
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [string]$DistDir = '',
    [string]$DriverDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not (Test-Path -LiteralPath $Exe)) { throw "Executable not found: $Exe" }
$exePath = (Resolve-Path -LiteralPath $Exe).Path
if (-not $DistDir) { $DistDir = Join-Path $repoRoot 'dist' }
if (-not (Test-Path -LiteralPath $DistDir)) { New-Item -ItemType Directory -Path $DistDir -Force | Out-Null }
$DistDir = (Resolve-Path -LiteralPath $DistDir).Path
if (-not $DriverDir) { $DriverDir = Join-Path $DistDir 'driver' }
if (-not (Test-Path -LiteralPath $DriverDir)) { throw "Driver folder not found: $DriverDir" }
$driverFiles = @(Get-ChildItem -LiteralPath $DriverDir -File)
if ($driverFiles.Count -eq 0) { throw "No signed driver files found in $DriverDir" }

$stageRoot = Join-Path $DistDir 'Cutline'
if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force }
$stageDriver = Join-Path $stageRoot 'drivers\windows'
$stageDocs = Join-Path $stageRoot 'docs'
New-Item -ItemType Directory -Path $stageDriver -Force | Out-Null
New-Item -ItemType Directory -Path $stageDocs -Force | Out-Null

Copy-Item -LiteralPath $exePath -Destination (Join-Path $stageRoot 'Cutline.exe') -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'README.md') -Destination (Join-Path $stageRoot 'README.md') -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'LICENSE') -Destination (Join-Path $stageRoot 'LICENSE') -Force
Copy-Item -Path (Join-Path $repoRoot 'docs\*') -Destination $stageDocs -Recurse -Force
Copy-Item -Path (Join-Path $DriverDir '*') -Destination $stageDriver -Force

$zipPath = Join-Path $DistDir 'cutline-windows-x86_64.zip'
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
Compress-Archive -Path $stageRoot -DestinationPath $zipPath -Force
Write-Host "Staged $zipPath from $stageRoot"
