# Windows driver for Cutline

Cutline talks to the ScanNCut through WinUSB, using the same device interface GUID Brother's own Windows app uses:

- Device: `USB\VID_04F9&PID_210F` (Brother ScanNCut, vendor interface `FF/FF/FF`, bulk OUT `0x01`, bulk IN `0x82`)
- Interface GUID: `{10CCDC29-3219-4D95-820A-5C22B46B22E2}`
- Driver: Microsoft's in-box `winusb.sys` via `winusb.inf`; this folder contains **no Brother binaries**

On a stock Windows PC the cutter is present on USB but has no WinUSB driver bound, so Brother's GUID does not exist and no app can open it. Cutline reports that as **"driver needed"** (probe result `2`). Binding a driver that sets `DeviceInterfaceGUIDs` to the GUID above fixes it.

## Option 1: install official CanvasWorkspace once (recommended, signed by Brother)

Brother's Windows package ships a signed WinUSB driver (`Driver/brsc318.inf` + `brsc318.cat`). Install CanvasWorkspace and let it install its driver, or point Device Manager at Brother's `Driver` folder. Once the cutter is detected, Cutline works without CanvasWorkspace running.

This uses Brother's signed package and is the most reliable path on Windows 11 with Secure Boot enabled. Do not copy Brother's INF/cat/Driver files into this repository or into a Cutline release.

## Option 2: Cutline's signed release driver package

The Windows zip published on the Cutline releases page contains a `Cutline\` folder:

```text
Cutline\
  Cutline.exe          (GUI executable with embedded icon and version info)
  README.md
  LICENSE
  drivers\
    windows\
      cutline-scanncut.inf
      cutline-scanncut.cat
      cutline-signing.cer
      install-driver.ps1
      README.md
```

Run from an Administrator PowerShell in `Cutline\drivers\windows\`:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-driver.ps1
```

The script:

1. Shows the release certificate's subject and thumbprint and asks for consent before adding `cutline-signing.cer` to `LocalMachine\Root` and `LocalMachine\TrustedPublisher`. Answer `N` to cancel without changing anything.
2. Runs `pnputil /add-driver .\cutline-scanncut.inf /install` (the INF names `cutline-scanncut.cat`), then `pnputil /scan-devices`.
3. Restarts a present `USB\VID_04F9&PID_210F` device if one is found.

Then press **Refresh** in Cutline.

### How the release signing works

- `.github/workflows/build.yml` runs `packaging/windows/sign-driver.ps1` on the Windows runner.
- Inf2Cat creates `cutline-scanncut.cat` for `10_VB_X64` and `10_VB_ARM64`. SignTool signs it with a certificate generated for that build.
- Only the public certificate is exported as `cutline-signing.cer`. The private key is deleted from the runner and is not saved in the repository or release.
- Keeping the trusted certificate in the Windows stores lets Windows validate the catalog when `winusb.sys` (already Microsoft-signed) is bound. The certificate is unique to that package; the installer does not disable Secure Boot or driver signature enforcement.
- To remove the certificate later, run the `certutil -delstore` commands printed by the installer, or delete it from `certlm.msc` under Trusted Root Certification Authorities and Trusted Publishers.

This is a self-signed, release-specific publisher certificate, not a CA-verified or Microsoft-signed driver submission. If you are not comfortable trusting it, use Option 1.

### Building the signed package from source

An unsigned source checkout will be rejected by Windows with `0xE000022F` (`-536870353`). To create and sign a package locally on Windows you need the Windows 11 SDK and WDK (for `Inf2Cat.exe` and `signtool.exe`) and an Administrator PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\packaging\windows\sign-driver.ps1
```

The output appears in `dist\driver\` and contains the catalog plus the public certificate for `install-driver.ps1`. Add `-VerifyInstall` to import the certificate into the local machine stores, run `signtool verify /pa`, stage the package with `pnputil`, then remove the package and certificate again (CI uses this as its proof on Windows Server 2025).

To sign with a CA-issued PFX instead of the generated certificate, pass `-PfxPath <file.pfx> -PfxPassword <password>`; no `.cer` is exported in that case, and Windows must already trust the certificate or show its normal publisher prompt.

### Manual path

If you prefer Device Manager: first consent to the certificate (run `install-driver.ps1` once and cancel after the certificate step, or import `cutline-signing.cer` with `certlm.msc` into both stores), then **Update driver → Browse my computer → Let me pick → Have Disk** and choose `cutline-scanncut.inf`. It installs under **Universal Serial Bus devices** as "Brother ScanNCut (Cutline WinUSB)".

## Option 3: Zadig fallback (with caveat)

[Zadig](https://zadig.akeo.ie/) can bind WinUSB to `USB\VID_04F9&PID_210F` when you cannot install CanvasWorkspace or do not want to trust Cutline's release certificate. Pick the device by VID/PID, choose **WinUSB**, and install.

Caveat: Zadig's generated INF usually registers its own device interface GUID, not Brother's `{10CCDC29-3219-4D95-820A-5C22B46B22E2}`. Cutline looks for Brother's GUID first and then tries opening the raw `GUID_DEVINTERFACE_USB_DEVICE` path with WinUSB (unverified with Zadig on real hardware). If your Zadig version lets you set a custom device interface GUID, use `{10CCDC29-3219-4D95-820A-5C22B46B22E2}`. Otherwise prefer Option 1 or 2.

## Switching back or removing the driver

- To go back to Brother's driver, rerun CanvasWorkspace's driver install (or Device Manager → Update driver → Brother's `Driver` folder).
- To remove Cutline's package, list driver packages with `pnputil /enum-drivers`, find the `oemNN.inf` entry whose provider is Cutline and whose class is `USBDevice`, then run `pnputil /delete-driver oemNN.inf /uninstall /force` as Administrator and replug the cutter. Check the provider and original file name before deleting anything.
- Remove the release certificate from Trusted Root and Trusted Publishers if you no longer want to trust it (the installer prints the exact thumbprint and commands).

## Limits of this package

- The INF follows Microsoft's universal WinUSB INF template (x64 and ARM64, Windows 10/11). CI verifies on Windows Server 2025 that Inf2Cat + signtool produce a catalog that `signtool verify /pa` accepts and `pnputil /add-driver /install` stages after the certificate is trusted. It has not been tested with a physical ScanNCut on Windows here.
- It binds only `USB\VID_04F9&PID_210F`; other ScanNCut models need their own PID entry.
- It does not modify firmware, flash anything or copy Brother software.
- The release certificate is self-signed and unique per build; it is not a publicly trusted publisher identity and does not give `Cutline.exe` a CA signature.
