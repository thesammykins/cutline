# Windows USB notes

Windows detection for the ScanNCut was failing because the cutter is visible on USB but has no WinUSB driver bound, and Cutline previously treated "no Brother interface" the same as "no cutter". Brother's own Windows app does the same GUID lookup: without Brother's driver package (or an equivalent WinUSB INF), the interface GUID does not exist at all.

## What Brother's Windows app and INF do

Inspected from the Windows CanvasWorkspace 2.7.1 install (`DataTransfer.dll`, `Driver/brsc318.inf`), not from guesses:

- `DataTransfer.dll` imports only `SetupDi*` (`SetupDiGetClassDevsA`, `SetupDiEnumDeviceInterfaces`, `SetupDiGetDeviceInterfaceDetailA`, `SetupDiDestroyDeviceInfoList`), `WINUSB.DLL` (`WinUsb_Initialize`, `WinUsb_QueryInterfaceSettings`, `WinUsb_QueryPipe`, `WinUsb_ControlTransfer`, `WinUsb_WritePipe`, `WinUsb_ReadPipe`, `WinUsb_AbortPipe`, `WinUsb_Free`) and `KERNEL32` (`CreateFileA`, `CloseHandle`, `LocalAlloc`, ...). There is no `DeviceIoControl`, SCSI/SPTI, libusb or registry probe path.
- It embeds one interface GUID only: `{10CCDC29-3219-4D95-820A-5C22B46B22E2}` (loaded at RVA `0x253a`). No alternate GUIDs exist in the DLL or the INF.
- Device discovery is `SetupDiGetClassDevsA(&guid, NULL, NULL, 0x12)` where `0x12` is `DIGCF_PRESENT | DIGCF_DEVICEINTERFACE`, then `SetupDiEnumDeviceInterfaces` (it checks that member index 1 is absent before using member index 0 — i.e. it expects a single interface), then `SetupDiGetDeviceInterfaceDetailA` with `cbSize = 8` on x64, then `CreateFileA` with:
  - access `0xC0000000` (`GENERIC_READ | GENERIC_WRITE`)
  - share `3` (`FILE_SHARE_READ | FILE_SHARE_WRITE`)
  - disposition `3` (`OPEN_EXISTING`)
  - flags `0x40000080` (`FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED`)
- It then calls `WinUsb_Initialize`, `WinUsb_QueryInterfaceSettings(handle, 0, &desc)`, and loops the endpoints calling `WinUsb_QueryPipe`. It accepts endpoints where `PipeType == UsbdPipeTypeBulk (2)` and classifies them by the `0x80` direction bit (high bit set → IN, clear → OUT); it does **not** hardcode `0x01`/`0x82`, though those are the cutter's actual endpoints. Control and bulk I/O use overlapping handles/events and timeouts.
- Vendor control reads build `bmRequestType = 0xC1`; request `0xA0` is a 1-byte read and `0xA1`–`0xA4` are 32-byte reads of the identification block. Cutline's `cutline_usb_info` reads `0xA1`–`0xA4` with 32 bytes, matching that.
- `brsc318.inf` uses `Class=Ports`, `Include=winusb.inf`, `Needs=WINUSB.NT`, installs the `WinUSB` service from `%12%\WinUSB.sys`, and adds the interface GUID in `[Dev_AddReg]`:
  `HKR,,DeviceInterfaceGUIDs,0x10000,"{10CCDC29-3219-4D95-820A-5C22B46B22E2}"`.
  It also copies Brother's signed co-installers (`WinUSBCoInstaller*.dll`, `WdfCoInstaller*.dll`) and ships `brsc318.cat` + `dpinst*.exe`. There are no extra registry/service settings that Cutline needs beyond the standard WinUSB `DeviceInterfaceGUIDs` value.

### Consequences for detection

1. The GUID `{10CCDC29-3219-4D95-820A-5C22B46B22E2}` is **created by the driver package at bind time**, not advertised by the bare USB device. Before Brother's driver (or an equivalent WinUSB INF) is bound, `SetupDiGetClassDevsA` on that GUID returns zero interfaces even though `USB\VID_04F9&PID_210F` is plugged in and powered. The old `cutline_usb_probe()` returned `0` in that case, so the UI said the cutter was not detected.
2. The physical device is still enumerable without a driver through `GUID_DEVINTERFACE_USB_DEVICE` `{A5DCBF10-6530-11D2-901F-00C04FB951ED}` (the USB hub/PDO registers it). That is what lets Cutline distinguish "not plugged in" from "plugged in, driver missing" without opening the device.
3. The old shim also had smaller issues: it hardcoded pipes `0x01`/`0x82` instead of querying bulk direction, capped device paths at `MAX_PATH`, returned `-1` for every `info` failure, and had no null/small-buffer guards.
4. **`WinUsb_Initialize` needs an overlapped handle.** Microsoft's `WinUsb_Initialize` documentation requires `FILE_FLAG_OVERLAPPED` in the `CreateFile` call; without it the call fails with `ERROR_INVALID_HANDLE`. The earlier shim (and v0.2.0/v0.2.1 builds before commit `df6e7d4`) opened with only `FILE_ATTRIBUTE_NORMAL`, so the probe found the Brother interface GUID, but opening it failed and the UI reported error `-4` even with a working driver and CanvasWorkspace closed. `open_path()` now opens with `FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED`; `WinUsb_ReadPipe`/`WinUsb_WritePipe`/`WinUsb_ControlTransfer` still pass `NULL` overlapped for synchronous transfers (supported by WinUSB on an overlapped handle).

## Detection state machine (`native/usb_win.c`)

`cutline_usb_probe()` now returns:

| Value | Meaning | How determined |
|---|---|---|
| `0` | No ScanNCut on USB | Neither interface list produced a `vid_04f9&pid_210f` path |
| `1` | WinUSB interface ready | A matching interface exists under Brother's GUID `{10CCDC29-...}`, **or** a raw USB device interface path for the cutter opened and `WinUsb_Initialize` + interface/pipe queries succeeded |
| `2` | ScanNCut present on USB, no usable WinUSB interface/driver | Matching `vid_04f9&pid_210f` path exists under `GUID_DEVINTERFACE_USB_DEVICE`, but no Brother-GUID interface exists and opening the raw path with WinUSB did not work |
| `-1` | SetupAPI enumeration failed | `SetupDiGetClassDevsA`/enumeration returned an unexpected error (Win32 code available through the diagnostic export) |
| `-2` | Allocation failed | Heap allocation for interface detail failed |

`cutline_usb_probe()` never opens the device when Brother's GUID interface is present. The open/WinUsb check is only used on the no-Brother-GUID fallback, and it closes the handle again immediately.

`cutline_usb_open()` tries Brother's GUID paths first, then matching raw `GUID_DEVINTERFACE_USB_DEVICE` paths, requiring the path to contain `vid_04f9&pid_210f` (case-insensitive, token bounded by `#`/`&`/`\`). Open return codes:

| Value | Meaning |
|---|---|
| `0` | Open, WinUSB initialized, bulk IN and OUT pipes found |
| `-1` | No matching device interface path found |
| `-2` | SetupAPI enumeration failed |
| `-3` | `CreateFileA` failed for every candidate (for example busy/access denied) |
| `-4` | `WinUsb_Initialize` failed for every candidate |
| `-5` | Interface settings or bulk pipe discovery failed |
| `-6` | Allocation failed |

Other ABI details:

- `cutline_usb_info()` now propagates the actual error code from open/control instead of collapsing it to `-1`; handles null or zero-sized output buffers safely.
- `cutline_usb_write()` returns `-1` for invalid state/arguments, `-2` on pipe write failure, `-3` if setting the pipe timeout fails; returns bytes written (capped to `INT_MAX`).
- `cutline_usb_read()` sets `*out_len` to 0 up front, returns `-3` on timeout (`ERROR_SEM_TIMEOUT`/`WAIT_TIMEOUT`) and `-2` on other pipe errors.
- Pipes are selected by `PipeType == UsbdPipeTypeBulk` and the `0x80` direction bit, preferring `0x01`/`0x82` when present and otherwise using the first bulk endpoint in each direction.
- Buffers are heap-allocated using the size SetupAPI reports; no `MAX_PATH` or fixed stack path buffers are used.
- `cutline_usb_last_error()` (new, optional, not wired into Blood) returns the last Win32 error seen by enumeration/open/I/O as an `int`.

## Interface/install options

See `drivers/windows/README.md` for full steps. Short version:

1. **Official CanvasWorkspace once (recommended):** installs Brother's signed WinUSB driver package (`brsc318.inf`); the cutter then appears under Brother's GUID and Cutline works without CanvasWorkspace running.
2. **Cutline's release driver package (`drivers/windows/` + CI signing):** uses only in-box `winusb.inf`/`winusb.sys`, class `USBDevice`, `Needs=WINUSB.NT`, and sets `DeviceInterfaceGUIDs` to `{10CCDC29-3219-4D95-820A-5C22B46B22E2}`. It contains no Brother binaries. `packaging/windows/sign-driver.ps1` runs Inf2Cat, creates `cutline-scanncut.cat`, signs it with a build-specific certificate, and exports `cutline-signing.cer`. The release zip includes both. `install-driver.ps1` verifies the catalog is present, asks for explicit consent to add the public certificate to `LocalMachine\Root` and `LocalMachine\TrustedPublisher`, then runs `pnputil /add-driver ... /install`, scans devices, and restarts a present `USB\VID_04F9&PID_210F`. The private key is deleted after signing. Because the package references Microsoft-signed inbox `winusb.sys` and the catalog's publisher certificate is trusted locally, stock Windows 10/11 accepts it without disabling Secure Boot or signature enforcement. This is a self-signed per-release certificate, not a CA/Microsoft-verified publisher; an unsigned source checkout (no `.cat`) still fails with `0xE000022F`. A supplied PFX can be used with `-PfxPath`/`-PfxPassword` instead.
3. **Zadig fallback:** can bind WinUSB, but its generated INF normally registers a different device interface GUID. Cutline's raw USB-device-interface fallback is an attempt to still open it, but that path is unverified with Zadig; use the custom GUID option in Zadig if available, or prefer option 1/2.

## Verified and unverified

- Verified on this machine: `native/usb_win.c` passes `clang -std=c23 -DWIN32_LEAN_AND_MEAN -DNOMINMAX -Wall -Wextra -Wshadow -Werror -fsyntax-only` against local scratch-only Windows API stub headers. The repo itself has no fake Windows headers. `blood check` covers the Blood side; C is compiled only on Windows.
- Verified by CI on `windows-latest` (Windows Server 2025): `packaging/windows/sign-driver.ps1 -VerifyInstall` runs Inf2Cat, signs the catalog, verifies it with `signtool verify /pa`, imports the release certificate into the runner stores, and stages the package with `pnputil /add-driver /install` without a signature error. The workflow uploads the signed zip containing the `.cat` and `.cer`.
- Not verified here: no physical Windows machine or cutter is attached. Still untested on real Windows hardware:
  - whether `GUID_DEVINTERFACE_USB_DEVICE` enumeration sees an unbound `VID_04F9&PID_210F` device on a given Windows build (expected from USB PDO behavior, not exercised on hardware here);
  - opening the raw `GUID_DEVINTERFACE_USB_DEVICE` path with `WinUsb_Initialize` (fallback; likely fails when WinUSB is bound via its own device interface GUID, succeeds only in unusual setups);
  - interactive console consent flow in `install-driver.ps1`, including importing the certificate into Root/TrustedPublisher on a consumer Windows 11 desktop and binding the driver to an actual SDX1200;
  - actual transfers/firmware readback through the new pipe discovery and error paths on Windows.
- The existing macOS finding in `docs/USB.md` (bulk transfer accepted, no reply observed on the test machine) is separate and unchanged.
