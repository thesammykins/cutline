# FCM compatibility notes

Checked against a CanvasWorkspace-produced sample (`bninja logo.fcm`, 12,247 bytes) and
the reference files in `svg2fcm/samples/` and `svg2fcm/tests/fixtures/`.

## Layout facts confirmed in the sample

- Header: `#FCM` / `0100`, `content_id = 0x17D78402` (400000002), dynamic length 1149,
  `short_name` zero-padded 8 bytes, `long_name` / `author_name` / `copyright` each a
  one-space UTF-16 placeholder, thumbnail block `3 × 3` with a 1118-byte 88×88 1-bit BMP,
  generator `1APP` version 207 (206 in the reference samples), no `print_to_cut` field.
- Cut data: `file_type = 0x10`, `mat_id = 0`, `cut_width = 29667` (296.67 mm),
  `cut_height = 29880` (298.80 mm), `seam_allowance_width = 2000`.
- Piece: one piece, width `10888`, height `12361`, transform
  `[1, 0, 0, 1, 6536.4785, 6554.0020]`, expansion/reduction `0`, restrictions `0x4`,
  label slot `00 00 00 00`, 26 paths.
- Each path is a closed cut path (`tool = 0x2`) with one cubic Bézier outline;
  414 curves total, no line outlines or rhinestones. The last endpoint of every path
  equals its start point.
- **Transform units:** points and `transform.tx/ty` are both in 0.01 mm. The transform
  translation maps the piece origin on the mat; it is not in millimetres. The sample
  bounds in mat coordinates are about `(10.58, 3.47)` to `(119.81, 127.88)` mm.
- Piece width/height are the tight curve bounds (108.88 × 123.61 mm), slightly smaller
  than the control-point bounding box (109.23 × 124.41 mm).

## Cutline handling

`fcm.blood` now:

- reads and writes `transform.tx/ty` in 0.01 mm units;
- uses tight flattened-curve bounds for exported piece width/height and centre;
- writes CanvasWorkspace header defaults (`content_id`, space placeholders, `1APP`
  version 206, thumbnail block 3×3) and `restrictions = 0x4`;
- maps Draw to `0x1004` closed / `0x1005` open, matching CanvasWorkspace, and Cut to
  `0x2` / `0x3`;
- groups all visible shapes into one piece with one path per shape, relative to the
  group's bounding-box centre, instead of emitting one piece per shape;
- names imported paths `FCM path N` (or `FCM <label> N`) so the layers list is readable;
- auto-places an import inside the cuttable area when it would otherwise fall outside or
  be too large.

Score currently maps to the Cut flags because no Score sample was available to confirm a
separate flag combination; emboss uses `0x2000` and remains unverified on hardware.
Round-trip parsing preserves the sample's geometry, header and thumbnail bytes.
