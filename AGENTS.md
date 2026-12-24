# Cutline agent notes

Blood 0.0.21 project. The app, geometry, importers, FCM codec and USB protocol are Blood (`*.blood`); C exists only in `native/` for OS USB APIs.

## Checks

- Tests are banned in this repository. Never add test files, test frameworks or test steps.
- Finish gate: `mise run check`, `mise run lint`, `mise run build`.
- Prove behavior by running `target/cutline` and by round-tripping real FCM/SVG/DXF files.
- `BLOOD_DB` must be the absolute project store (`$PWD/.blood/store-main`) on this machine; `mise.toml` sets it.

## Layout

- `main.blood`: UI and editor state. Event messages are flat `Msg` variants; drawing helpers are pure functions over `State`.
- `model.blood` / `geom.blood`: shared geometry. Coordinates are millimetres, Y down, origin at mat top-left.
- `fcm.blood`: binary FCM/VCM codec and model conversion. Keep parse bounds-checked.
- `import_svg.blood` / `import_dxf.blood`: dependency-free importers.
- `usb.blood`, `dialogs.blood` + `native/`: USB transport and native file panels. Never send cutting, drawing, firmware or motion commands. Only probe/info and FCM transfer frames are allowed.

## Public repository rules

- Assume every commit is public. No real serial numbers, hostnames, usernames, LAN/VPN addresses, home-folder paths or device identifiers in commits, screenshots or docs. Use redacted values.
- Keep docs and README's coverage table truthful when behavior changes.

## Standing approvals

- Publish this repository and its release builds to the public GitHub repository `thesammykins/cutline`.
