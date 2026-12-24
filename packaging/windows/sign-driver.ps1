#requires -Version 5.1
<#
.SYNOPSIS
    Build and sign the Cutline ScanNCut WinUSB driver package.

.DESCRIPTION
    Uses Inf2Cat.exe and signtool.exe from the Windows SDK / WDK to create
    cutline-scanncut.cat and sign it.

    Without -PfxPath, this generates a release-specific self-signed
    code-signing certificate, signs the catalog, exports only the public
    certificate as cutline-signing.cer (for install-driver.ps1 to trust with
    the user's consent) and deletes the private key from the ephemeral store.
    The .cer is unique to this package and its private key is not kept.

    With -PfxPath and -PfxPassword, signs the catalog with a supplied PFX
    instead; the public release cert is not exported in that case.

    Output defaults to <repo>\dist\driver and contains the INF, catalog,
    certificate (when generated here), install-driver.ps1 and README.md.

.PARAMETER OutDir
    Output folder. Relative paths are resolved from the repository root.

.PARAMETER PfxPath
    Optional PFX containing a CA-issued code-signing certificate.

.PARAMETER PfxPassword
    Password for -PfxPath.

.PARAMETER VerifyInstall
    After generating the package, import its public certificate into the
    local machine Root and TrustedPublisher stores, verify the catalog with
    signtool /pa, stage the INF with pnputil /add-driver /install, then remove
    the staged driver package and certificate again. Requires Administrator.
    Used by CI to prove Windows accepts the signed package.
#>
param(
    [string]$OutDir = '',
    [string]$PfxPath = '',
    [string]$PfxPassword = '',
    [switch]$VerifyInstall
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not $OutDir) {
    $OutDir = Join-Path $repoRoot 'dist\driver'
} elseif (-not [IO.Path]::IsPathRooted($OutDir)) {
    $OutDir = Join-Path $repoRoot $OutDir
}
$srcDir = Join-Path $repoRoot 'drivers\windows'

$infName = 'cutline-scanncut.inf'
$catName = 'cutline-scanncut.cat'
$cerName = 'cutline-signing.cer'

if (-not (Test-Path -LiteralPath (Join-Path $srcDir $infName))) {
    throw "Missing driver INF: $srcDir\$infName"
}
if (-not (Test-Path -LiteralPath (Join-Path $srcDir 'install-driver.ps1'))) {
    throw "Missing installer: $srcDir\install-driver.ps1"
}

if (Test-Path -LiteralPath $OutDir) {
    Remove-Item -LiteralPath $OutDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

foreach ($name in @($infName, 'install-driver.ps1', 'README.md')) {
    $from = Join-Path $srcDir $name
    if (Test-Path -LiteralPath $from) {
        Copy-Item -LiteralPath $from -Destination (Join-Path $OutDir $name)
    }
}

function Find-KitTool {
    param(
        [string]$ToolName,
        [string]$Architecture
    )
    $roots = @()
    if (${env:ProgramFiles(x86)}) { $roots += (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin') }
    if ($env:ProgramFiles) { $roots += (Join-Path $env:ProgramFiles 'Windows Kits\10\bin') }
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        $dirs = @(Get-ChildItem -LiteralPath $root -Directory | Sort-Object Name -Descending)
        foreach ($dir in $dirs) {
            $candidate = Join-Path $dir.FullName "$Architecture\$ToolName"
            if (Test-Path -LiteralPath $candidate) { return $candidate }
        }
    }
    $cmd = Get-Command $ToolName -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

$inf2cat = Find-KitTool -ToolName 'Inf2Cat.exe' -Architecture 'x86'
if (-not $inf2cat) { $inf2cat = Find-KitTool -ToolName 'Inf2Cat.exe' -Architecture 'x64' }
$signtool = Find-KitTool -ToolName 'signtool.exe' -Architecture 'x64'
if (-not $inf2cat -or -not $signtool) {
    throw 'Inf2Cat.exe and signtool.exe from the Windows SDK/WDK are required. Install the Windows 11 SDK and WDK, then run this from an Administrator shell.'
}
Write-Host "Inf2Cat: $inf2cat"
Write-Host "SignTool: $signtool"

& $inf2cat "/driver:$OutDir" '/os:10_VB_X64,10_VB_ARM64' /verbose
if ($LASTEXITCODE -ne 0) {
    throw "Inf2Cat failed with exit code $LASTEXITCODE"
}

$cat = Join-Path $OutDir $catName
if (-not (Test-Path -LiteralPath $cat)) {
    throw "Inf2Cat did not create $cat"
}

$generatedCert = $false
if ($PfxPath) {
    if (-not (Test-Path -LiteralPath $PfxPath)) { throw "PFX not found: $PfxPath" }
    if ($PfxPassword) {
        & $signtool sign /v /fd SHA256 /f $PfxPath /p $PfxPassword /tr http://timestamp.digicert.com /td SHA256 $cat
    } else {
        & $signtool sign /v /fd SHA256 /f $PfxPath /tr http://timestamp.digicert.com /td SHA256 $cat
    }
    if ($LASTEXITCODE -ne 0) {
        throw "SignTool failed with exit code $LASTEXITCODE"
    }
} else {
    $runId = if ($env:GITHUB_RUN_ID) { $env:GITHUB_RUN_ID } else { [DateTime]::UtcNow.ToString('yyyyMMddHHmmss') }
    $subject = "CN=Cutline Driver Release $runId, O=Cutline contributors"
    $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $subject -CertStoreLocation 'Cert:\CurrentUser\My' -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 -NotAfter ([DateTime]::UtcNow.AddYears(2))
    if (-not $cert) { throw 'Could not generate a code-signing certificate' }
    $certPath = 'Cert:\CurrentUser\My\' + $cert.Thumbprint
    try {
        & $signtool sign /v /fd SHA256 /s My /sha1 $cert.Thumbprint $cat
        if ($LASTEXITCODE -ne 0) {
            throw "SignTool failed with exit code $LASTEXITCODE"
        }
        Export-Certificate -Cert $cert -FilePath (Join-Path $OutDir $cerName) -Type CERT | Out-Null
        $generatedCert = $true
    } finally {
        Remove-Item -LiteralPath $certPath -Force -ErrorAction SilentlyContinue
    }
}

if ($VerifyInstall) {
    if (-not $generatedCert) {
        throw '-VerifyInstall is only supported for the generated self-signed package'
    }
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw '-VerifyInstall requires an Administrator shell'
    }
    $cer = Join-Path $OutDir $cerName
    $publicCert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($cer)
    $thumbprint = $publicCert.Thumbprint
    $pnputil = Join-Path $env:SystemRoot 'System32\pnputil.exe'
    try {
        Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\Root' | Out-Null
        Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\TrustedPublisher' | Out-Null

        & $signtool verify /pa /v $cat
        if ($LASTEXITCODE -ne 0) {
            throw "signtool verify failed with exit code $LASTEXITCODE"
        }

        $previous = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $lines = @(& $pnputil /add-driver (Join-Path $OutDir $infName) /install 2>&1 | ForEach-Object { "$_" })
            $code = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previous
        }
        $lines | ForEach-Object { Write-Host $_ }
        if ($code -ne 0) {
            throw "pnputil rejected the signed driver package (exit code $code)"
        }

        $published = ($lines | Select-String -Pattern 'oem\d+\.inf' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -First 1)
        Write-Host 'Windows accepted the signed driver package.'
        if ($published) {
            $ErrorActionPreference = 'Continue'
            & $pnputil /delete-driver $published /uninstall /force | ForEach-Object { Write-Host $_ }
            $ErrorActionPreference = $previous
        }
    } finally {
        Remove-Item -LiteralPath ("Cert:\LocalMachine\Root\$thumbprint") -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath ("Cert:\LocalMachine\TrustedPublisher\$thumbprint") -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "Driver package ready at $OutDir"
Get-ChildItem -LiteralPath $OutDir | ForEach-Object {
    Write-Host ("  {0} ({1} bytes)" -f $_.Name, $_.Length)
}
