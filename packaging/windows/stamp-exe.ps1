#requires -Version 5.1
<#
.SYNOPSIS
    Stamp the Cutline Windows executable with its icon and version resources.

.DESCRIPTION
    Uses rcedit (downloaded into RUNNER_TEMP, SHA-256 verified) to embed the
    application icon and VERSIONINFO strings into cutline.exe after Blood builds
    it. Blood 0.0.21 links the executable with the GUI subsystem configured in
    package.blood; this script supplies the Explorer-visible metadata that the
    linker cannot take from a .res file.

.PARAMETER Exe
    Path to the built executable.
.PARAMETER Icon
    Optional .ico path; defaults to packaging/windows/cutline.ico.
.PARAMETER Version
    Optional product/file version; defaults to package.blood's version.
.PARAMETER Rcedit
    Optional path to rcedit.exe; when absent it is downloaded to RUNNER_TEMP.
#>
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [string]$Icon = '',
    [string]$Version = '',
    [string]$Rcedit = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not (Test-Path -LiteralPath $Exe)) { throw "Executable not found: $Exe" }
$exePath = (Resolve-Path -LiteralPath $Exe).Path
if (-not $Icon) { $Icon = Join-Path $repoRoot 'packaging\windows\cutline.ico' }
if (-not (Test-Path -LiteralPath $Icon)) { throw "Icon not found: $Icon" }
$iconPath = (Resolve-Path -LiteralPath $Icon).Path

if (-not $Version) {
    $pkg = Get-Content -Raw -LiteralPath (Join-Path $repoRoot 'package.blood')
    if ($pkg -match 'version:\s*"([^"]+)"') { $Version = $Matches[1] }
}
if (-not $Version) { throw 'Could not determine version from package.blood' }

if (-not $Rcedit) {
    $tmp = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [IO.Path]::GetTempPath() }
    $Rcedit = Join-Path $tmp 'rcedit-x64.exe'
}
if (-not (Test-Path -LiteralPath $Rcedit)) {
    $url = 'https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe'
    Write-Host "Downloading rcedit from $url"
    Invoke-WebRequest -Uri $url -OutFile $Rcedit -UseBasicParsing
}
$expectedHash = '3e7801db1a5edbec91b49a24a094aad776cb4515488ea5a4ca2289c400eade2a'
$actualHash = (Get-FileHash -LiteralPath $Rcedit -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualHash -ne $expectedHash) {
    throw "rcedit checksum mismatch: expected $expectedHash, got $actualHash"
}

$rceditArgs = @(
    $exePath,
    '--set-icon', $iconPath,
    '--set-file-version', $Version,
    '--set-product-version', $Version,
    '--set-version-string', 'CompanyName', 'Cutline contributors',
    '--set-version-string', 'FileDescription', 'Cutline',
    '--set-version-string', 'FileVersion', $Version,
    '--set-version-string', 'InternalName', 'Cutline',
    '--set-version-string', 'LegalCopyright', 'Copyright (c) 2026 Cutline contributors',
    '--set-version-string', 'OriginalFilename', 'Cutline.exe',
    '--set-version-string', 'ProductName', 'Cutline',
    '--set-version-string', 'ProductVersion', $Version
)
& $Rcedit @rceditArgs
if ($LASTEXITCODE -ne 0) { throw "rcedit failed with exit code $LASTEXITCODE" }

# Blood links a console-subsystem executable. Flip IMAGE_OPTIONAL_HEADER.Subsystem to
# IMAGE_SUBSYSTEM_WINDOWS_GUI (2) so double-clicking Cutline.exe does not open a console.
$pe = [IO.File]::ReadAllBytes($exePath)
if ($pe.Length -lt 0x100 -or $pe[0] -ne 0x4D -or $pe[1] -ne 0x5A) { throw 'Not a PE executable' }
$peOffset = [BitConverter]::ToInt32($pe, 0x3C)
if ($pe[$peOffset] -ne 0x50 -or $pe[$peOffset + 1] -ne 0x45) { throw 'Missing PE signature' }
$optOffset = $peOffset + 24
$magic = [BitConverter]::ToUInt16($pe, $optOffset)
$subsystemOffset = if ($magic -eq 0x20B) { $optOffset + 68 } elseif ($magic -eq 0x10B) { $optOffset + 64 } else { throw ('Unsupported PE optional-header magic: 0x{0:X}' -f $magic) }
$oldSubsystem = [BitConverter]::ToUInt16($pe, $subsystemOffset)
if ($oldSubsystem -ne 2) {
    $pe[$subsystemOffset] = 2
    $pe[$subsystemOffset + 1] = 0
    [IO.File]::WriteAllBytes($exePath, $pe)
}
Write-Host "Stamped $exePath with icon, version $Version, and Windows GUI subsystem (was $oldSubsystem)"
