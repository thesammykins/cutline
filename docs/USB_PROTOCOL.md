# ScanNCut USB transfer protocol

Reverse-engineered from the Windows CanvasWorkspace 2.7.1 install (`DataTransfer.dll`,
`Brother CanvasWorkspace.dll`). The SDX1200 uses WinUSB on interface GUID
`{10CCDC29-3219-4D95-820A-5C22B46B22E2}`, bulk OUT `0x01`, bulk IN `0x82`.

## File transfer frame

CanvasWorkspace calls `DataTransfer_Send(FcmBinary=0, rawFcmBytes, length, 10000)`.
The DLL's BCCL serializer writes one ASCII command with the raw FCM bytes inline after
`DATA=` and a single CR terminator:

```text
@BCCL EXECUTE FUNCTION=FCMDOWNLOAD SIZE=<raw byte count> DATA=<raw FCM bytes>\r
```

There is **no** leading `PCSCAN `, no `FORMAT=RGB` field, no NUL terminator, no checksum
and no chunk framing at the protocol level. The FCM payload is the exact `.fcm` file
bytes. The DLL writes the whole buffer in `WinUsb_WritePipe` calls of up to `0x100000`
bytes; a single WritePipe call for a normal FCM is functionally equivalent because WinUSB
splits large transfers at `MAXIMUM_TRANSFER_SIZE`.

`FUNCTION=FCMDOWNLOAD` corresponds to the internal function code 2. Other optional
fields (`RESOLUTION`, `OFFSET_X/Y`, `SIZE_X/Y`, `COLORPARAM`, `SKEWCORRECTION`,
`FORMAT`) are omitted when zero; CanvasWorkspace leaves all of them at zero for a normal
FCM download. `FUNCTION=FIRMUPDATE` is the mode-1 sibling and is never used by Cutline.

For a 12,288-byte FCM the bytes on bulk OUT are:

```text
@BCCL EXECUTE FUNCTION=FCMDOWNLOAD SIZE=12288 DATA=<12288 raw bytes>\r
```

## Replies

Responses use the same `@BCCL <command> key=value ...\r` syntax. Commands are
`EXECUTE` (2), `COMPLETE` (3), `ACK` (4), `NACK` (5), `GET` (1), with keys including
`FUNCTION`, `SIZE`, `DATA`, `REASON`, `KIND` and `STATUS`. `REASON` values include
`SUCCESS`, `ERROR` and `NOTACCEPT`.

Brother's `DataTransfer` reads replies in a loop (10 s timeout, retrying on status 3)
and then continues reading follow-up messages until a `COMPLETE` command arrives. Cutline
now reads with the same synchronous bulk-IN API in a bounded loop until it sees
`COMPLETE`, `NACK` or `NOTACCEPT`, and only reports success for a `COMPLETE` response
with `REASON=SUCCESS` (or no `REASON`).

## Implementation in Cutline

- `usb.blood` `build_fcm_frame()` builds the `@BCCL` frame above.
- `usb.blood` `send_fcm()` writes it, then reads up to 16 × 800 ms chunks and parses the
  reply text for `COMPLETE`/`REASON=SUCCESS`.
- The cutter accumulates transfers: sending again adds objects/layers on the cutter side.
  Cutline therefore marks a successful send, changes the top action to `Sent ✓`, blocks
  accidental repeat sends, and exposes an explicit **Send again** button. Any design edit
  re-enables normal sending.
- `native/usb_win.c` opens the interface with `FILE_FLAG_OVERLAPPED` (required by
  `WinUsb_Initialize`) and performs synchronous WinUSB pipe calls with `NULL` overlapped.
- `native/usb_mac.c` uses the same frame/response code through IOKit.

## Evidence and limits

The wire format comes from disassembling `DataTransfer_Send`/`dataTransfer_SendByBccl`
in `DataTransfer.dll` and decompiling `UsbTransferService.TransferFcmFile(byte[])` in
`Brother CanvasWorkspace.dll`; the later method passes the FCM `byte[]` directly with a
10 second timeout. The exact success-status mapping of the final read loop and the
cutter's literal reply bytes have not been observed on real Windows hardware in this
workspace. If the cutter still rejects a transfer, capture the raw reply plus
`cutline.exe` status text and compare it against the key names above.
