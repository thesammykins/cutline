# Mats, artboards and FCM sizing

CanvasWorkspace 2.7.1 dimensions for the SDX1200 generation, read from its decompiled
.NET assemblies and checked against the `svg2fcm` reference FCM files.

All values are millimetres. **Full size** is the canvas/mat extent (`AllWidth × AllHeight`);
**margins** are the strips CanvasWorkspace leaves outside the cut area, ordered left / top /
right / bottom; **cut area** is full size minus margins. FCM cut data stores the cut area in
0.01 mm units, not the full mat size (Tiling is the exception: it has no margins, so cut area
equals its canvas size).

## Presets

The first column is the current `mat_presets()` index in `model.blood`.

| # | Preset | Full size (mm) | Margins L/T/R/B (mm) | Cut area (mm) | FCM `mat_id` | Include now |
|---|---|---|---|---|---|---|
| 0 | 12 × 12 in mat | 304.8 × 304.8 | 3 / 3 / 5.13 / 3 | 296.67 × 298.8 | 0 | Yes |
| 1 | 12 × 24 in mat | 304.8 × 609.6 | 3 / 3 / 5.13 / 3 | 296.67 × 603.6 | 1 | Yes |
| 2 | A4 · portrait | 210 × 297 | 3 / 3 / 3 / 3 | 204 × 291 | 0 | Yes |
| 3 | US Letter · portrait | 215.9 × 279.4 | 3 / 3 / 3 / 3 | 209.9 × 273.4 | 0 | Yes |
| 4 | A3 · portrait | 297 × 420 | 3 / 3 / 3 / 3 | 291 × 414 | 1 | Yes |
| 5 | A4 · landscape | 297 × 210 | 3 / 3 / 3 / 3 | 291 × 204 | 0 | Yes |
| 6 | US Letter · landscape | 279.4 × 215.9 | 3 / 3 / 3 / 3 | 273.4 × 209.9 | 0 | Yes |
| 7 | A3 · landscape | 420 × 297 | 3 / 3 / 3 / 3 | 414 × 291 | 16 † | Yes |
| 8 | Postcard · portrait | 100 × 148 | 3 / 3 / 3 / 3 | 94 × 142 | 0 | Yes |
| 9 | Postcard · landscape | 148 × 100 | 3 / 3 / 3 / 3 | 142 × 94 | 0 | Yes |
| 10 | Ledger · portrait | 279.4 × 431.8 | 3 / 3 / 3 / 3 | 273.4 × 425.8 | 1 | Yes |
| 11 | Ledger · landscape | 431.8 × 279.4 | 3 / 3 / 3 / 3 | 425.8 × 273.4 | 18 † | Yes |
| 12 | Rolled material · 12 × 36 in | 304.8 × 914.4 | 25 / 10 / 28 / 33.5 | 251.8 × 870.9 | 13 | Yes |
| 13 | Rolled material · 36 × 12 in | 914.4 × 304.8 | 10 / 28 / 33.5 / 25 | 870.9 × 251.8 | 14 | Yes |
| — | Large Tiling (default canvas) | 635 × 635 | 0 / 0 / 0 / 0 | 635 × 635 | 11 direct; tiles use the tile mat | **No** |

† CanvasWorkspace's FCM export maps canvas types through `GetMatTypeForFCM` before
`GetCuttingMatID`: A4 and US Letter (both orientations) and Postcard (both orientations)
collapse to 12 × 12 (mat 0); A3 and Ledger **portrait** collapse to 12 × 24 (mat 1). A3 and
Ledger **landscape** are not listed in that mapping, so they fall through to their own mat ids
16 and 18. This is what the decompiled writer does; there is no exported A3/Ledger FCM in the
sample set to confirm it on real hardware.

## Large Tiling

Large Tiling is a canvas/workflow type, not a fixed mat.

- It is only offered when the vinyl-blade feature is activated (`CanvasAccessUtil.ActivatedVinylBlade`
  and `IsVinylBladeSupported()`); 12 × 12 and 12 × 24 are the only unconditional mats.
- The default canvas is **635 × 635 mm**. `EditAreaViewModel.updateCanvasSize` sets both
  area width and height from `ConvertUnitFromSC(63500.0)`.
  `CanvasAreaSizeManager.DEFAULT_LARGE_TILING_LENGTH_SC = 63500.0` is declared but not
  referenced anywhere else in the decompiled code; despite the name, the default is square.
- `CanvasSizeInfo.GetTilingInfo` gives Tiling zero header height and zero margins, with
  width/height equal to the canvas size. So its full size, cut area and FCM cut size are the
  same editable value. There is no separate large-tiling width constant (nothing like
  304.8 or 251.8 is used for Tiling); 304.8 is only the minimum editable width/height
  (`UnitManager.TilingAreaSizeMinValue`). Editable limits are 304.8–1498.6 mm wide and
  304.8–1778 mm high (`TilingAreaWidthMaxValue`, `TilingAreaHeightMaxValue`).
- Export is a multi-file workflow. The Tiling dialog (`TilingSettingDialogViewModel`) lets the
  user choose a tile mat — 12 × 12 (default `TileSetting.TilingSize`), 12 × 24, A4, US Letter,
  A3, Ledger, plus Roll Feeder when activated — and an overlap/optional weeding box. It writes
  one FCM per tile plus `setting.bin`. Each tile is re-canvased to the FCM-compatible base
  mat (`TileSetting.TypeForFCM`: 12 × 24 for A3/Ledger, Roll Feeder for roll material, 12 × 12
  otherwise), so tile FCM headers carry that base mat's cut area, not the A4/A3 cut area.
  A direct FCM built from a Tiling canvas outside the dialog would carry mat 11 and a cut area
  equal to the tiling canvas (635 × 635 default).
- **Do not add Large Tiling to Cutline's mat presets now.** It is a tiling canvas that exports
  multiple FCMs, not a single mat, and Cutline v0.3 exports one grouped FCM per design. If tiling is
  added later it belongs beside the preset list as its own canvas/workflow, with the
  635 × 635 default and per-tile mat selection.

## Roll feeder

- Roll material is 304.8 mm wide. The cut width is fixed at 251.8 mm (25 left + 28 right =
  53 mm of margins); the feed axis has 10 mm top and 33.5 mm bottom margins.
- Portrait (`RollFeederP`): margins 25 / 10 / 28 / 33.5, cut area 251.8 × (length − 43.5).
  Landscape (`RollFeederL`) rotates the same values: margins 10 / 28 / 33.5 / 25, cut area
  (length − 43.5) × 251.8.
- Roll length limits are 152.4 mm (6 in) minimum and 1828.8 mm (72 in) maximum
  (`UnitManager.RollFeederSizeMinValue` / `RollFeederSizeMaxValue`, exposed for the editable
  roll dimension in `EditAreaViewModel`). Those limits give cut lengths of 108.9 mm to
  1785.3 mm along the feed axis; the cross-roll width does not change.
- **914.4 mm (36 in) is the default canvas/artboard length, not the cut length.**
  `EditAreaViewModel` hardcodes `ConvertUnitFromSC(91440.0)`, matching
  `CanvasAreaSizeManager.DEFAULT_ROLLFEEDER_LENGTH_SC = 91440.0`, and passes it as the canvas
  height. The resulting cut length is 914.4 − 10 − 33.5 = **870.9 mm**, giving the default cut
  area 251.8 × 870.9 mm and FCM cut fields 25180 × 87090. Cutline currently exposes only this
  default length in its two roll presets.

## What CanvasWorkspace writes to FCM

`FcmManager.SaveFcmData` builds `new FcmxFile(manager).ToFcm(appVersion)`, which calls
`FcmxCutDataHeaderSection.ToFcm(manager.CanvasManager.TypeForFCM, manager.CanvasManager.CanvasBack.CurrentSizeInfo, AlignMarkActuallyVisible)`.

- `cut_width` / `cut_height` = `CutAreaWidth` / `CutAreaHeight` = `CurrentSizeInfo.Width × 100` and
  `CurrentSizeInfo.Height × 100`. `CanvasSizeInfo.Width/Height` is the **cut area** (full size
  minus margins), not `AllWidth/AllHeight`. `CurrentSizeInfo` is built from the actual canvas
  type (`CanvasBack.SetCurrentSizeInfo`), so artboards keep their own cut area even though
  `mat_id` comes from the re-mapped `TypeForFCM`. For 12 × 12 that is 29667 × 29880; for A4
  portrait 20400 × 29100; for the default rolled material 25180 × 87090.
- `mat_id` is the CutDataHeaderSection's `CuttingMatId`. The lookup table is: 0 Inch12P,
  1 Inch24P, 2 None, 3 Inch12L, 4 Inch24L, 5 A4P, 6 A4L, 7 LetterP, 8 LetterL, 9 PostCardP,
  10 PostCardL, 11 Tiling, 12 ImageTraceMat, 13 RollFeederP, 14 RollFeederL, 15 A3P, 16 A3L,
  17 LedgerP, 18 LedgerL, 19 Free. The values actually written per preset are in the table
  above (including the landscape A3/Ledger fall-through).
- `seam_allowance_width` = **2000**. `FcmxCutDataHeaderSection.SeamAllowanceWidth` is the constant
  `2000u`, `svg2fcm`'s builder uses the same default, and every reference FCM has 2000. The
  managed `SaveFcmData.CutDataHeaderSection` proto has no seam field; the native serializer in
  `libFCM` supplies it.
- `file_type` is `0x10` for a plain cut file (all reference FCMs). `0x38` is used only when
  alignment-mark data is present.

Evidence note: every FCM in `svg2fcm/samples` and `svg2fcm/tests/fixtures` is a 12 × 12
export (`file_type 0x10`, `mat_id 0`, `cut_width 29667`, `cut_height 29880`,
`seam_allowance_width 2000`). The A4/Letter/A3/Ledger/Roll Feeder values above come from the
decompiled writer logic, not from a checked-in artboard sample; if exact parity cannot be
tested against a CanvasWorkspace export, writing the cut area with `mat_id 0` and seam 2000
is the behaviour every official sample demonstrates.

A separate `.fcmx` project-load path, `FcmxManager.updateCutDataHeaderSectionIfNeed`, rewrites
unsupported artboard/tiling/roll headers to `CuttingMatID 0` and
`CuttingAreaWidth 29667 / Height 29880` when the matching feature is not activated. That runs
only when opening an `.fcmx`, not when exporting an `.fcm`.

## Cutline status

`model.blood` (`mat_presets`) matches rows 0–13: full size, margins, cut area and FCM `mat_id`.
Cutline stores the cut-area width/height in `fcm.blood`'s `from_shapes`, writes the preset
`mat_id` (0 for the 12 × 12 family, 1 for 12 × 24/A3 portrait/Ledger portrait, 16 for A3
landscape, 18 for Ledger landscape, 13/14 for rolled material), and writes
`seam_allowance_width = 2000`, matching CanvasWorkspace's writer and the reference samples.
Large Tiling is intentionally not a preset because it is a multi-FCM tiling workflow. Rolled
material uses CanvasWorkspace's default 914.4 mm canvas length in both orientations.

## Sources and evidence

- Brother CanvasWorkspace 2.7.1 decompiled `CraftNative.Core.dll`: `CanvasAreaSizeManager`
  (`DEFAULT_ROLLFEEDER_LENGTH_SC`, `DEFAULT_LARGE_TILING_LENGTH_SC`, available area types),
  `UnitManager` (roll and tiling limits), `EditAreaViewModel` (Tiling/Roll Feeder defaults
  and allowed ranges), `CanvasSettingManager`, `TilingSettingManager`,
  `TilingSettingDialogViewModel` (tile mat list and defaults), `FcmManager` (`SaveFcmData`),
  `FcmxManager` (`.fcmx` load header rewrite), `WebSvgToFcmConverter` (defaults to 12 × 12).
- `ScanCanvas.Core.dll`: `ScanCanvas.Canvas.CanvasSizeInfo` (all preset constants,
  `GetTilingInfo`, `GetRollFeederPInfo/L`, `GetMatTypeForFCM`), `ScanCanvas.Tiling.TileSetting`,
  `ScanCanvas.Fcmx.FcmxCutDataHeaderSection` (mat-id and cut-writer logic, seam constant),
  `FcmxCutDataSection`, `FcmxFile`.
- `ScanCanvas.Mac.dll`: `ScanCanvas.Canvas.CanvasBack.SetCurrentSizeInfo` (current size info
  is built from the actual canvas type).
- `FCM.Core.dll`: `Fcmcore.SaveFcmData`, `LoadFcmData`, `FCM.Core.FcmData` (native
  `FcmData_SaveFCM`).
- `svg2fcm/samples/*.fcm` and `svg2fcm/tests/fixtures/*.fcm`: parsed FCM headers, all six
  entries 12 × 12 with `file_type 0x10`, `mat_id 0`, `cut_width 29667`, `cut_height 29880`,
  `seam_allowance_width 2000`. `svg2fcm/src/svg2fcm/builder.py` sets
  `_DEFAULT_SEAM_ALLOWANCE = 2000`; `svg2fcm/docs/FCM_FORMAT.md` documents the field as
  0.01 mm units.
- `cutline/model.blood` (`mat_presets`) and `cutline/fcm.blood` (`from_shapes`) for current
  Cutline behaviour.
