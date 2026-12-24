# Windows driver for Cutline

Cutline talks to the ScanNCut through WinUSB, using the same device interface GUID Brother's own Windows app uses:

- Device: `USB\VID_04F9&PID_210F` (Brother ScanNCut, vendor interface `FF/FF/FF`, bulk OUT `0x01`, bulk IN `0x82`)
- Interface GUID: `{10CCDC29-3219-4D95-820A-5C22B46B22E2}`
- Driver: Microsoft's in-box `winusb.sys` via `winusb.inf`; this folder contains **no Brother binaries**

On a stock Windows PC the cutter is present on USB but has no WinUSB driver bound, so Brother's GUID does not exist and no app can open it. Cutline reports that as **"driver needed"** (probe result `2`). Binding a driver that sets `DeviceInterfaceGUIDs` to the GUID above fixes it.

## Option 1: install official CanvasWorkspace once (easiest, signed)

Brother's Windows package ships a signed WinUSB driver (`Driver/brsc318.inf` + `brsc318.cat`, installed with its `dpinst` helper). Install CanvasWorkspace and let it install its driver, or point Device Manager at Brother's `Driver` folder. Once the cutter is detected, Cutline works without CanvasWorkspace running.

This uses Brother's signed package and is the most reliable path on Windows 11 with Secure Boot enabled. Do not copy Brother's INF/cat/Driver files into this repository or into a Cutline release.

## Option 2: Cutline's own INF

`cutline-scanncut.inf` is our own WinUSB INF for `USB\VID_04F9&PID_210F`. It includes `winusb.inf` / `Needs=WINUSB.NT` and sets the same interface GUID. It uses only the in-box `winusb.sys`.

Run from an Administrator PowerShell in this folder:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-driver.ps1
```

The script self-elevates through UAC, runs:

```powershell
pnputil /add-driver .\cutline-scanncut.inf /install
pnputil /scan-devices
pnputil /restart-device <instance id>   # only when a USB\VID_04F9&PID_210F device is present
```

Then press **Refresh** in Cutline.

Manual path if you prefer Device Manager: **Update driver → Browse my computer → Let me pick → Have Disk**, choose `cutline-scanncut.inf`. It installs under **Universal Serial Bus devices** as "Brother ScanNCut (Cutline WinUSB)".

### Driver signing: what actually happens

The INF in this folder is **unsigned** and has no signed catalog yet. Stock Windows 10/11 with driver signature enforcement rejects unsigned driver packages. Expect one of:

- `0xE000022F` — "The third-party INF does not contain digital signature information."
- `0x800B0100` / `0x800B0109` — signature missing, or the signing chain is not trusted.

A missing or invalid catalog can also make `pnputil` stop before installing. The script reports the exit code and does **not** disable Secure Boot or signature enforcement. Respond in one of these ways:

1. **Use Option 1** (Brother's signed driver once). This is the supported route for ordinary users and for Windows 11 with Secure Boot on.
2. **Sign the package for release.** With the WDK, uncomment `CatalogFile = cutline-scanncut.cat` in the INF, run `Inf2Cat /driver:<folder> /os:10_X64,11_X64,10_ARM64,11_ARM64`, then sign the `.cat` with `signtool` (attestation/WHQL for distribution, or a test certificate for internal use). A properly signed package installs with the normal UAC prompt.
3. **Development machine only.** Enable test signing (`bcdedit /set testsigning on`, reboot; Secure Boot may need to be off or a test certificate enrolled) or boot once with **Disable driver signature enforcement** from Advanced Startup. Remove test signing afterwards with `bcdedit /deletevalue testsigning` and a reboot. Do not ask end users to disable these protections.

If you only need a quick local test and have a Windows SDK, the test-sign route is: generate a self-signed code-signing cert, export/import it to `Trusted Root` and `Trusted Publishers`, run `Inf2Cat`, then `signtool sign /fd SHA256 /a cutline-scanncut.cat`.

## Option 3: Zadig fallback (with caveat)

[Zadig](https://zadig.akeo.ie/) can bind WinUSB to `USB\VID_04F9&PID_210F` when you cannot install CanvasWorkspace or sign our package. Pick the device by VID/PID, choose **WinUSB**, and install.

Caveat: Zadig's generated INF usually registers its own device interface GUID, not Brother's `{10CCDC29-3219-4D95-820A-5C22B46B22E2}`. Cutline looks for Brother's GUID first and then tries opening the raw `GUID_DEVINTERFACE_USB_DEVICE` path with WinUSB (untested with Zadig on real hardware); checking the path is not guaranteed to work because WinUSB's interface is normally opened through the GUID registered by its INF. If your Zadig version lets you set a custom device interface GUID, use `{10CCDC29-3219-4D95-820A-5C22B46B22E2}`. Otherwise prefer Option 1 or 2.

## Switching back or removing the driver

- To go back to Brother's driver, rerun CanvasWorkspace's driver install (or Device Manager → Update driver → Brother's `Driver` folder).
- To remove Cutline's package, list driver packages with `pnputil /enum-drivers`, find the `oemNN.inf` entry whose provider is Cutline and whose class is `USBDevice`, then run `pnputil /delete-driver oemNN.inf /uninstall /force` as Administrator and replug the cutter. Check the provider and original file name before deleting anything.

## Limits of this package

- The INF follows Microsoft's universal WinUSB INF template (x64 and ARM64, Windows 10/11) but has not been installed or verified on real Windows hardware here; it is unsigned, so stock Windows 11 will reject it until a signed catalog is produced.
- It binds only `USB\VID_04F9&PID_210F`; other ScanNCut models need their own PID entry.
- It does not modify firmware, flash anything or copy Brother software.
