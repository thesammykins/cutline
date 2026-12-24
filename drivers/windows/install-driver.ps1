#requires -Version 5.1
<#
.SYNOPSIS
    Add Cutline's WinUSB INF for the Brother ScanNCut to Windows.

.DESCRIPTION
    Runs pnputil /add-driver <inf> /install as administrator, then asks Windows to
    rescan USB and restarts a present USB\VID_04F9&PID_210F device if one exists.

    Release zips contain cutline-scanncut.cat signed by Cutline's release-specific
    certificate. The first run asks for consent to add the matching public
    certificate (cutline-signing.cer) to LocalMachine\Root and
    LocalMachine\TrustedPublisher so Windows accepts the catalog. The private key
    was discarded after signing. This script does not disable Secure Boot or driver
    signature enforcement. If you would rather not trust a self-signed release
    certificate, cancel and install Brother's official CanvasWorkspace driver once.

.PARAMETER FromElevated
    Internal switch used when the script relaunches itself through UAC.

.NOTES
    Do not redistribute Brother's brsc318.inf or Driver folder with this script.
#>
param(
    [switch]$FromElevated
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-Pnputil {
    param([string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = @(& $script:pnputil @Arguments 2>&1 | ForEach-Object { "$_" })
        $exitCode = $LASTEXITCODE
        if ($null -eq $exitCode) { $exitCode = 1 }
    } finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ ExitCode = [int]$exitCode; Lines = $lines }
}

if (-not (Test-IsAdministrator)) {
    Write-Host 'Administrator rights are required to add a driver package.'
    Write-Host 'Opening an elevated PowerShell window (approve the UAC prompt)...'
    $hostExe = $null
    try { $hostExe = (Get-Process -Id $PID).Path } catch { $hostExe = $null }
    if (-not $hostExe) { $hostExe = 'powershell.exe' }
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -FromElevated"
    try {
        Start-Process -FilePath $hostExe -Verb RunAs -ArgumentList $argLine -ErrorAction Stop | Out-Null
        exit 0
    } catch {
        Write-Host ''
        Write-Host 'Elevation was cancelled or unavailable. To run it yourself:'
        Write-Host '  Right-click Start, open Terminal (Admin) or PowerShell (Admin), then run:'
        Write-Host "  powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        exit 1
    }
}

$inf = Join-Path $PSScriptRoot 'cutline-scanncut.inf'
if (-not (Test-Path -LiteralPath $inf)) {
    Write-Host "Could not find cutline-scanncut.inf next to this script ($inf)."
    if ($FromElevated) { Read-Host 'Press Enter to close' }
    exit 1
}

$script:pnputil = Join-Path $env:SystemRoot 'System32\pnputil.exe'
if (-not (Test-Path -LiteralPath $script:pnputil)) {
    Write-Host 'pnputil.exe was not found in System32. This script needs Windows 10 or 11.'
    if ($FromElevated) { Read-Host 'Press Enter to close' }
    exit 1
}

$cat = Join-Path $PSScriptRoot 'cutline-scanncut.cat'
if (-not (Test-Path -LiteralPath $cat)) {
    Write-Host "Could not find the signed catalog cutline-scanncut.cat next to this script ($cat)."
    Write-Host 'Download the Windows zip from a Cutline release, or build the signed package on Windows with:'
    Write-Host '  powershell -ExecutionPolicy Bypass -File packaging\windows\sign-driver.ps1'
    if ($FromElevated) { Read-Host 'Press Enter to close' }
    exit 1
}

$cer = Join-Path $PSScriptRoot 'cutline-signing.cer'
if (Test-Path -LiteralPath $cer) {
    $publicCert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($cer)
    $thumbprint = $publicCert.Thumbprint
    $inRoot = Test-Path -LiteralPath ("Cert:\LocalMachine\Root\" + $thumbprint)
    $inPublisher = Test-Path -LiteralPath ("Cert:\LocalMachine\TrustedPublisher\" + $thumbprint)
    if (-not ($inRoot -and $inPublisher)) {
        Write-Host ''
        Write-Host 'This driver package is signed by a Cutline release certificate:'
        Write-Host "  Subject:    $($publicCert.Subject)"
        Write-Host "  Thumbprint: $thumbprint"
        Write-Host 'Windows does not trust this release-specific certificate yet.'
        Write-Host 'To install the driver, it must be added to LocalMachine\Root and LocalMachine\TrustedPublisher.'
        Write-Host 'The matching private key was discarded after signing and cannot be reused by anyone.'
        Write-Host 'If you do not want to trust a self-signed release certificate, answer N and install'
        Write-Host "Brother's official CanvasWorkspace driver once instead."
        $answer = Read-Host 'Trust this certificate and continue? [y/N]'
        if ($answer -notmatch '^(?i:y|yes)$') {
            Write-Host 'Cancelled; nothing was changed.'
            if ($FromElevated) { Read-Host 'Press Enter to close' }
            exit 1
        }
        Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\Root' | Out-Null
        Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\TrustedPublisher' | Out-Null
        Write-Host 'Certificate added to Root and TrustedPublisher.'
        Write-Host "To remove it later: certutil -delstore Root $thumbprint ; certutil -delstore TrustedPublisher $thumbprint"
    }
}

Write-Host "Adding driver package from: $inf"
$add = Invoke-Pnputil -Arguments @('/add-driver', $inf, '/install')
$add.Lines | ForEach-Object { Write-Host $_ }

if ($add.ExitCode -ne 0) {
    $code = $add.ExitCode
    $hex = '0x{0:X8}' -f ($code -band 0xFFFFFFFF)
    Write-Host ''
    Write-Host "pnputil failed with exit code $code ($hex)."
    if (($code -band 0xFFFFFFFF) -eq 0xE000022F) {
        Write-Host ''
        Write-Host 'Windows rejected this driver package as not digitally signed (0xE000022F).'
        Write-Host 'This package needs cutline-scanncut.cat signed by Cutline and its matching cutline-signing.cer.'
        Write-Host 'If you are using a release zip and the catalog exists, check that you consented to trust the certificate.'
        Write-Host "Alternatively install Brother's official CanvasWorkspace for Windows once; it installs Brother's signed WinUSB driver."
        Write-Host 'See drivers/windows/README.md for details.'
    } else {
        Write-Host 'Common causes:'
        Write-Host '  - 0xE000022F / 0x800B0100 / 0x800B0109: the INF or catalog is not digitally signed.'
        Write-Host '    Stock Windows 10/11 rejects unsigned driver packages. Options:'
        Write-Host "      1. Install official CanvasWorkspace once; it ships and installs Brother's signed WinUSB driver."
        Write-Host '      2. Sign this package with a test or attestation certificate (Inf2Cat + signtool).'
        Write-Host '      3. On a development machine only, use test signing or boot-time "Disable driver signature enforcement".'
        Write-Host '    Details and trade-offs are in drivers/windows/README.md.'
        Write-Host '  - Access denied: re-run this script as Administrator.'
        Write-Host '  - Close CanvasWorkspace, unplug and replug the cutter, then run again.'
    }
    if ($FromElevated) { Read-Host 'Press Enter to close' }
    exit $code
}

Write-Host 'Driver package added successfully.'
$scan = Invoke-Pnputil -Arguments @('/scan-devices')
$scan.Lines | ForEach-Object { Write-Host $_ }

$devices = @()
try {
    $devices = @(Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object { $_.InstanceId -like 'USB\VID_04F9&PID_210F*' })
} catch {
    $devices = @()
}

if ($devices.Count -eq 0) {
    Write-Host ''
    Write-Host 'No present USB\VID_04F9&PID_210F device was found.'
    Write-Host 'Connect the cutter, switch it on, unplug and replug the USB cable, then re-run this script.'
} else {
    foreach ($dev in $devices) {
        Write-Host ''
        Write-Host "Restarting $($dev.InstanceId)"
        $restart = Invoke-Pnputil -Arguments @('/restart-device', $dev.InstanceId)
        $restart.Lines | ForEach-Object { Write-Host $_ }
        $after = Get-PnpDevice -InstanceId $dev.InstanceId -ErrorAction SilentlyContinue
        if ($after) {
            Write-Host "Status: $($after.Status)  Class: $($after.Class)  Problem: $($after.Problem)"
        }
    }
    Write-Host ''
    Write-Host 'Return to Cutline and press Refresh. It should now report the ScanNCut as connected.'
}

if ($FromElevated) { Read-Host 'Press Enter to close' }
exit 0
