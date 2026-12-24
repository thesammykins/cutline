# Cutline

An open, local-first design studio for Brother ScanNCut cutters, written in [Blood](https://github.com/anomalyco/blood).

Cutline is a native macOS and Windows desktop app for drawing, importing and arranging cut paths, then exporting them as `.fcm` files for a ScanNCut SDX1200 (and compatible DX/CM machines). It is not affiliated with Brother Industries.

![Cutline editing a project on a ScanNCut mat](docs/assets/cutline.png)

## Status

Cutline is a **v0.6 preview**. It is usable today for vector design and FCM export, but it does not yet cover everything CanvasWorkspace does. The honest list:

| Area | v0.6 |
|---|---|
| Draw | Rectangle, ellipse, polygon, line and freehand paths on every CanvasWorkspace artboard: 12×12 and 12×24 mats, A4, Letter, Postcard, A3 and Ledger in both orientations, and rolled material (12×36 in default) in both orientations. The canvas shows the cuttable area inside the mat margins |
| Design | Draw rectangles, ellipses, polygons, lines and freehand paths from scratch; select/marquee/Shift-click, drag, uniform corner scaling, rotate 90°, flip, duplicate, delete, nudge, centre, layer visibility, undo/redo, pan/zoom |
| Import | SVG (paths, shapes, groups, transforms, smooth cubic arcs; hidden layers via `display:none` or `visibility:hidden` are skipped), ASCII DXF (lines, polylines, circles, arcs, full and partial ellipses; block definitions outside the ENTITIES section are skipped), PNG raster tracing (1/2/4/8/16-bit grayscale, indexed, RGB and alpha; colour-region tracing by default including interior logos and text, plus outline and line-art centerline modes; automatic or manual threshold, invert and detail grid), FCM/VCM including CanvasWorkspace grouped pieces with correct transform units, `.cutline` projects (including old v0.1 projects). Imports that fall outside the cut area are scaled and centred into it |
| Export | CanvasWorkspace-style single-piece FCM with grouped paths, correct cuttable-area page size, transform units, thumbnail and piece/outline data; `.cutline` project files |
| Layers | Flat object list with visibility and selection |
| Device | USB detection and identification of a connected ScanNCut on macOS and Windows. On Windows it distinguishes "no cutter" from "cutter found, driver needed"; see [Windows USB notes](docs/USB_WINDOWS.md) |
| Send to cutter | Experimental. The app builds and sends Brother's `@BCCL EXECUTE FUNCTION=FCMDOWNLOAD` frame with the raw FCM and reads until a `COMPLETE` reply. After a successful send the button becomes Sent and further sends are blocked until the design changes or Send again is chosen, since each send adds another pattern/layer on the cutter. See [USB protocol](docs/USB_PROTOCOL.md) |
| Not yet | Text, crop/DPI controls, SVG text, DXF bulges/splines, rhinestones, seam allowance, print-to-cut registration marks, pattern library, custom roll lengths/large tiling, Wi-Fi transfer, CWPRJ import, arbitrary line patterns |

The FCM reader/writer is checked against real files: parsing and re-encoding `line_cut_REFERENCE.fcm` from `svg2fcm` and the supplied CanvasWorkspace `bninja logo.fcm` are byte-identical, and newly built FCMs survive an encode → parse → shape round trip with exact millimetre coordinates. See [FCM compatibility notes](docs/FCM_COMPAT.md).

## Install and run

Prebuilt builds for macOS arm64 and Windows x86_64 are attached to [Releases](https://github.com/thesammykins/cutline/releases). The macOS download is a `Cutline.app` bundle with the app icon and ad-hoc signature. The Windows zip contains a `Cutline\` folder with `Cutline.exe` (embedded icon and version resources, GUI subsystem), README, `docs\`, LICENSE and `drivers\windows\` for the optional signed driver package.

Cutline builds with Blood **0.0.21** and its first-party `ui` package family. Follow Blood's [Get started](https://github.com/anomalyco/blood#get-started) instructions once (Xcode Command Line Tools on macOS 15+ Apple Silicon; Clang/LLVM, Visual Studio Build Tools and PowerShell 7 on Windows 10/11).

Requires the repository's `mise.toml` tasks; `mise` is optional if you call `blood` directly.

```sh
mise run check      # type-check the Cutline sources
mise run build      # -> target/cutline (target\cutline.exe on Windows)
./target/cutline    # opens the app
./target/cutline path/to/design.cutline
```

To call Blood directly, the package pins its toolchain in `package.blood`. On machines where Blood's package store sits beside a restricted home directory, point `BLOOD_DB` at the project store first (the `mise.toml` tasks do this):

```sh
export BLOOD_DB="$PWD/.blood/store-main"
blood check
blood build cutline.main -o target/cutline
```

### Windows and the WinUSB driver

The ScanNCut's vendor USB interface does not appear under Brother's WinUSB interface GUID until a WinUSB driver is bound to it. If CanvasWorkspace has never been installed on that Windows PC, Cutline now detects the physical cutter and shows **ScanNCut found — driver needed** instead of "No cutter".

`Cutline.exe` is a Windows GUI-subsystem executable with embedded icon and version resources. It has no log4cplus, Java, Python or console-window dependency; if a log4cplus message still appears on a PC, it comes from another installed application or shell hook rather than from Cutline. See [Windows troubleshooting](docs/WINDOWS_TROUBLESHOOTING.md) for how to identify the process and what the release contains.

There are two ways to bind the driver:

1. **Brother's official CanvasWorkspace (recommended, signed).** Install it once; it installs Brother's signed WinUSB driver, after which Cutline works without CanvasWorkspace running.
2. **Cutline's signed release driver package.** The Windows zip includes `Cutline\drivers\windows\` with `cutline-scanncut.inf`, a signed `cutline-scanncut.cat`, a release-specific `cutline-signing.cer` and `install-driver.ps1`. Run `install-driver.ps1` as Administrator; it asks for consent before adding the public certificate to `LocalMachine\Root` and `LocalMachine\TrustedPublisher`, then installs the driver with `pnputil`. The private key is discarded after signing. This is a self-signed per-release certificate, not a CA-verified publisher identity, so use CanvasWorkspace instead if you do not want to trust it.

Reconnect USB and press **Refresh** after the driver is installed. An unsigned copy from the source tree is rejected with **exit code -536870353 (`0xE000022F`)**; use the release zip, or build the signed package on Windows with `packaging/windows/sign-driver.ps1`. See [Windows USB notes](docs/USB_WINDOWS.md) and [the driver README](drivers/windows/README.md).

## Using Cutline

- Choose a tool on the left rail (`V` Select, `R` Rect, `O` Oval, `G` Poly, `L` Line, `P` Pen), then drag on the mat.
- **Select** tool: click a shape or its interior, drag empty canvas to marquee-select, Shift/Cmd-click to add or remove shapes, drag a selected shape to move the selection, and drag any of the eight handles on the blue box to resize it. Clicking empty canvas or pressing `Escape` clears the selection.
- Pan with Space-drag or a middle-mouse drag, pan with two-finger/wheel scroll, and zoom with Cmd/Ctrl-scroll, the status-bar `−`/`+`/`Fit` buttons, or `+`/`-`/`0`. Arrow keys nudge 1 mm (Shift = 10 mm); `Delete`/`Backspace` removes the selection; Cmd+Z / Shift+Cmd+Z undo and redo; Cmd+D duplicates; Cmd+A selects all.
- Pick a mat or artboard at the top of the right panel. The outer border is the full mat; the blue outline is the cuttable area after CanvasWorkspace's margins. Exact sizes and margins are in [docs/MATS.md](docs/MATS.md).
- New shapes default to **Cut**. Select one or more shapes and use the Selection card to mark them Cut, Draw or Score; the canvas colour follows the tool.
- `Import` accepts `.svg`, `.dxf`, `.png`, `.fcm`, `.vcm` and `.cutline`. Imported designs are kept in place when they fit inside the cut area; ones that are outside or too large are uniformly scaled and centred inside it.
- PNG imports decode 1/2/4/8/16-bit non-interlaced grayscale, indexed, RGB and alpha PNGs, fitted to the cut area. **Colour** (default) separates the image into up to 8 flat colour regions, traces region boundaries while de-duplicating shared edges (including logos, letters and details inside solid or transparent backgrounds), and smooths them with subpixel marching squares plus least-squares cubic fitting; images whose colour regions trace to nothing fall back to Outline. **Outline** traces luminance (or alpha for transparent art) around ink, using the same fitted curves; **Line art** thins strokes to single open or closed centerlines for line drawings. In Colour mode only **Detail** is shown (180–900 px working grid). Outline and Line art also expose **Threshold** (automatic Otsu at 0, or a manual ink cutoff 1–255) and **Invert** (swap ink and background). The trace card stays available while a PNG source is loaded; its controls re-trace in place from a cached decode and pooled grid, keep your placement, and are undoable (one undo step per slider drag). Interlaced PNGs and inputs above 16 megapixels are rejected with a message.
- `Export FCM` writes the file to save to a USB stick (machine: **Retrieve Data → USB**) or to the machine's memory.
- `Send to cutter` exports an FCM in memory and tries the USB cable transfer. The cutter only receives the design; it never starts cutting from the computer.

## How it is built

Everything app-facing is Blood. The only C / Objective-C is a small platform shim for the USB device interface and native file panels (`native/`).

| File | Role |
|---|---|
| `main.blood` | Window, editor state machine, canvas painting, panels, file dialogs |
| `model.blood` | `Point`, `Segment`, `Shape`, tool constants and mat presets |
| `geom.blood` | Bounds, curve flattening, hit testing, shape constructors and affine transforms |
| `fcm.blood` | FCM/VCM parser and encoder, thumbnail generator, model ↔ FCM conversion |
| `import_svg.blood` | Dependency-free SVG geometry importer |
| `import_dxf.blood` | ASCII DXF importer |
| `import_raster.blood` | PNG decoder, colour-region tracer, ink-field preparation and fitted outline tracer |
| `trace_centerline.blood` | Skeleton/centerline tracer for line-art PNGs |
| `project.blood` | `.cutline` plain-text project format |
| `usb.blood` | USB service, device states, frame builder and response handling |
| `dialogs.blood` | Native open/save dialog wrappers |
| `native/` | IOKit (macOS) and WinUSB (Windows) transport shims; AppKit and comdlg32 file panels |
| `drivers/windows/` | WinUSB INF, consent-based installer and driver notes |
| `packaging/` | App icon masters, `.icns`/`.ico`, macOS `Cutline.app` builder, Windows staging, resource and driver-signing scripts, package verifier |
| `docs/MATS.md`, `docs/USB_WINDOWS.md`, `docs/USB_PROTOCOL.md`, `docs/FCM_COMPAT.md`, `docs/WINDOWS_TROUBLESHOOTING.md` | Verified mat sizes/margins, Windows USB findings and wire protocol, FCM compatibility notes, third-party log4cplus guidance |

The FCM format implementation is ported from the MIT-licensed [open-fcm](https://github.com/markuryy/open-fcm) documentation and code by Markuryy, with credit also to justjanne's `fcmlib` and the [svg2fcm](https://github.com/Guernik/svg2fcm) samples used for verification.

## Development checks

```sh
mise run check
mise run lint
mise run build
```

This repository intentionally has no test suite. Verification is done by running the built app and by round-tripping real FCM/SVG/DXF files. If you add functionality, exercise the real code path and record the command output or screenshot in the PR.

## License

MIT. See [LICENSE](LICENSE).
