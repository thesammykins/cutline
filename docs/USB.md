# USB notes

See [USB_WINDOWS.md](USB_WINDOWS.md) for the Windows driver requirement and detection states discovered by reverse-engineering Brother's Windows app and WinUSB INF.

Cutline talks to the ScanNCut through the vendor-specific USB interface Brother uses for direct cable transfer:

- Vendor `0x04F9`, product `0x210F` ("ScanNCut Machine"), one interface `FF/FF/FF`
- Bulk OUT `0x01`, bulk IN `0x82`, 512-byte packets
- Identification uses vendor control IN requests (`0xC1`, requests `0xA1`–`0xA4`) that return ASCII machine number, firmware version, spec and grade. These work on macOS with IOKit and are read by `cutline_usb_info`.

## FCM transfer frame

From Brother's Windows `DataTransfer.dll`, the transfer is a `@BCCL` command with raw FCM bytes embedded in `DATA=`:

```text
@BCCL EXECUTE FUNCTION=FCMDOWNLOAD SIZE=<bytes> DATA=<fcm bytes>\r
```

There is no leading `PCSCAN ` and no `FORMAT=RGB` field; those were earlier guesses. Responses use the same family: `@BCCL` commands `EXECUTE`, `COMPLETE`, `ACK`, `NACK` and `GET`, with keys such as `FUNCTION`, `SIZE`, `DATA`, `REASON`, `KIND` and `STATUS`. See [USB_PROTOCOL.md](USB_PROTOCOL.md) for the exact disassembly-backed format and reply handling.

## What works here

- Device detection and identification work on macOS through `native/usb_mac.c` (IOKit) and are implemented for Windows through `native/usb_win.c` (WinUSB).
- On the SDX1200 used while building this preview, the bulk write was accepted by the USB stack, but earlier frames used the wrong `PCSCAN ... FORMAT=RGB` envelope and bulk IN reads returned zero-length packets. The frame now matches Brother's `@BCCL EXECUTE FUNCTION=FCMDOWNLOAD` command and the reply parser waits for `COMPLETE`.

## Windows

Brother's Windows app binds WinUSB through `brsc318.inf`, which registers the interface GUID Cutline uses. Without that driver (or an equivalent WinUSB INF) the device is on USB but has no interface to open. Cutline's Windows probe now reports that as state 2 ("driver needed") instead of pretending the cutter is absent. The easiest install path is running Brother's CanvasWorkspace installer once. Windows release zips also include a CI-signed driver package and installer; its first run asks for consent before adding the release-specific certificate to the Windows trust stores. Details: [USB_WINDOWS.md](USB_WINDOWS.md).

No cutting, drawing or motion command is ever sent by Cutline. The machine's own screen remains in control of starting a job.
