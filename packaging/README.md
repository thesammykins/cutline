# Cutline packaging

Everything needed to ship Cutline as a real macOS app bundle and a Windows
executable with an icon. The generated icons and `Info.plist` are checked in, so
a normal build needs no ImageMagick, Python or icon tooling. ImageMagick 7
(`magick`) and Apple's `iconutil` are only required to regenerate icons from
`packaging/icon/source.png`.

| Path | Purpose |
|---|---|
| `icon/source.png` | 1024×1024 RGBA master app icon (rendered from `icon/source.svg`) |
| `icon/source.svg` | Editable vector master of the app icon |
| `icon/build-icons.sh` | Regenerates `macos/Cutline.icns` and `windows/cutline.ico` from `source.png` |
| `macos/Info.plist` | macOS bundle metadata (Cutline 0.6.0, `com.cutline.app`, macOS 15+) |
| `macos/Cutline.icns` | Ready-to-use macOS icon (iconset + `iconutil`) |
| `macos/build-app.sh` | Builds `dist/Cutline.app` and `dist/cutline-macos-arm64.zip` |
| `windows/cutline.ico` | Multi-resolution Windows icon |
| `windows/cutline.rc` | Reference Windows resource script: icon plus version info |
| `windows/make-resource.ps1` | Locates `llvm-rc` and compiles `cutline.rc` to `cutline.res` |
| `windows/stamp-exe.ps1` | Embeds the icon/version via rcedit and sets the Windows GUI subsystem on `Cutline.exe` |
| `windows/stage-package.ps1` | Rebuilds `dist\Cutline` with the exe, README, LICENSE, docs and driver files, then zips it |
| `windows/sign-driver.ps1` | Runs Inf2Cat/SignTool to create the signed WinUSB driver package in `dist\driver` |
| `verify_windows_zip.py` | CI check for the Windows zip layout, PE subsystem/resources, version consistency, local doc links and absence of log4cplus |

## Regenerating the icons

```sh
sh packaging/icon/build-icons.sh            # uses packaging/icon/source.png
sh packaging/icon/build-icons.sh path.png   # or another 1024×1024 PNG
```

The script flattens the source to a 1024×1024 RGBA square, then:

- macOS: writes a full `.iconset` (16, 32, 128, 256, 512 plus `@2x` = 32, 64,
  256, 512, 1024) using Lanczos resampling and runs `iconutil -c icns`. If
  `iconutil` is missing it falls back to `magick` writing the `.icns`.
- Windows: writes frames at 16, 20, 24, 32, 40, 48, 64, 128 and 256 px as PNGs
  and lets `magick` combine them into one ICO with the 256 px frame stored
  PNG-compressed.

Measured on the checked-in assets:

| File | Size |
|---|---|
| `packaging/macos/Cutline.icns` | 1,356,180 bytes |
| `packaging/windows/cutline.ico` | 381,294 bytes |

## macOS

`Info.plist` keys: `CFBundleName`/`CFBundleDisplayName` `Cutline`,
`CFBundleIdentifier` `com.cutline.app`, `CFBundleExecutable` `Cutline`,
`CFBundleIconFile` `Cutline`, `CFBundlePackageType` `APPL`,
`CFBundleShortVersionString`/`CFBundleVersion` `0.6.0`,
`LSMinimumSystemVersion` `15.0`, `NSHighResolutionCapable` `true`,
`CFBundleInfoDictionaryVersion` `6.0`, `NSHumanReadableCopyright`.

Build the bundle:

```sh
sh packaging/macos/build-app.sh              # uses target/cutline (mise run build)
sh packaging/macos/build-app.sh dist/cutline # or an explicit binary path
```

The script creates `dist/Cutline.app` with:

```text
dist/Cutline.app/Contents/Info.plist
dist/Cutline.app/Contents/PkgInfo
dist/Cutline.app/Contents/MacOS/Cutline
dist/Cutline.app/Contents/Resources/Cutline.icns
dist/Cutline.app/Contents/_CodeSignature/CodeResources
```

It then ad-hoc signs with `codesign --force --deep --sign -` and verifies with
`codesign --verify --deep --strict` when `codesign` is available, and writes
`dist/cutline-macos-arm64.zip` using `zip -qry` (no `__MACOSX`/`._` entries; the
executable bit and code signature survive a zip/unzip round trip).

The bundle is ad-hoc signed, not Developer ID signed or notarized. A copy
downloaded from a release carries a quarantine flag, so the first launch needs
Finder's Open Anyway or `xattr -dr com.apple.quarantine Cutline.app`.

### CI steps (`build.yml`, macOS job)

The workflow already builds `dist/cutline`. Replace the upload of
`dist/cutline` with the bundle script and upload the zip:

```yaml
      - name: Package Cutline.app
        run: sh packaging/macos/build-app.sh dist/cutline
      - uses: actions/upload-artifact@v4
        with:
          name: cutline-macos-arm64
          path: dist/cutline-macos-arm64.zip
          if-no-files-found: error
```

Any release job that attaches assets should upload
`dist/cutline-macos-arm64.zip` instead of the bare binary.

## Windows

`cutline.ico` contains nine frames: 16, 20, 24, 32, 40, 48, 64, 128 and 256 px.
`cutline.rc` binds it as `IDI_ICON1 ICON "cutline.ico"` and adds a `VERSIONINFO`
block (Cutline 0.6.0, product name, original filename `Cutline.exe`).
`packaging/windows/cutline.res` is a build artifact and is gitignored.

Compile the resource with LLVM's resource compiler:

```powershell
pwsh -File packaging/windows/make-resource.ps1
```

which looks for `llvm-rc` on `PATH`, then `$env:LLVM_HOME\bin`, Visual Studio's
`VC\Tools\Llvm\x64\bin` (BuildTools/Community), and `C:\Program Files\LLVM\bin`,
runs `llvm-rc /fo cutline.res cutline.rc` inside `packaging\windows`, and fails
if `llvm-rc` is unavailable or returns non-zero. If `llvm-rc` is already on
`PATH`, the equivalent direct command from `packaging/windows` is:

```sh
llvm-rc /fo cutline.res cutline.rc
```

### How the icon reaches Windows Explorer

Blood 0.0.21 links a console-subsystem executable and its manifest does not include an
icon. `packaging/windows/stamp-exe.ps1` post-processes the built `dist\cutline.exe`:

1. Runs the pinned rcedit 2.0.0 release (`rcedit-x64.exe`, SHA-256
   `3e7801db1a5edbec91b49a24a094aad776cb4515488ea5a4ca2289c400eade2a`) to embed
   `packaging\windows\cutline.ico` and the version strings from `package.blood`.
2. Flips the PE optional-header `Subsystem` field to `IMAGE_SUBSYSTEM_WINDOWS_GUI` (2)
   so double-clicking `Cutline.exe` opens the app directly with no console window.

`packaging\windows\stage-package.ps1` then rebuilds `dist\Cutline` from scratch with
`Cutline.exe`, `README.md`, `LICENSE`, `docs\` and `drivers\windows\` (INF, signed CAT,
certificate, installer, driver README), and writes `dist\cutline-windows-x86_64.zip`.
Bundling `docs\` keeps the relative links inside the extracted README and
`docs\WINDOWS_TROUBLESHOOTING.md` working offline. `verify_windows_zip.py` checks the
archive layout, every local Markdown link, the GUI subsystem, icon/version/manifest
resources, matching versions across `package.blood`/`Info.plist`/`cutline.rc`, and that
`Cutline.exe` contains no log4cplus strings. macOS uses `Cutline.app` with its `.icns`.
`cutline.rc` and `make-resource.ps1` remain available for manual `llvm-rc` experiments
but are not needed by the release workflow.

### CI steps (`build.yml`, Windows job)

```yaml
      - name: Stamp executable resources
        shell: pwsh
        run: pwsh -NoProfile -ExecutionPolicy Bypass -File packaging\windows\stamp-exe.ps1 -Exe dist\cutline.exe
      - name: Build and sign driver package
        shell: powershell
        run: powershell -NoProfile -ExecutionPolicy Bypass -File packaging\windows\sign-driver.ps1 -VerifyInstall
      - name: Stage Windows package
        shell: pwsh
        run: pwsh -NoProfile -ExecutionPolicy Bypass -File packaging\windows\stage-package.ps1 -Exe dist\cutline.exe
      - uses: actions/setup-python@v5
        with:
          python-version: '3.x'
      - name: Verify Windows package
        shell: pwsh
        run: python packaging\verify_windows_zip.py dist\cutline-windows-x86_64.zip
```

## Validation performed on macOS

| Check | Result |
|---|---|
| `magick identify packaging/windows/cutline.ico` | 9 frames: 16, 20, 24, 32, 40, 48, 64, 128, 256 px |
| `file packaging/windows/cutline.ico packaging/macos/Cutline.icns` | ICO with 9 icons; Mac OS X icon, 1,356,180 bytes |
| `iconutil -c iconset packaging/macos/Cutline.icns -o <tmp>.iconset` | extracts all 10 PNGs (16–512 plus `@2x`) |
| `sh packaging/icon/build-icons.sh` | wrote both icons from `source.png` |
| `sh packaging/macos/build-app.sh` | built `dist/Cutline.app`, zip of 10 entries, 2.0 MB |
| `plutil -lint dist/Cutline.app/Contents/Info.plist` | OK |
| `codesign --verify --deep --strict dist/Cutline.app` | valid on disk; satisfies its Designated Requirement (adhoc, `com.cutline.app`) |
| `unzip dist/cutline-macos-arm64.zip` then `codesign --verify` | passes; `Contents/MacOS/Cutline` keeps mode `755` |

Windows resource stamping, icon embedding, GUI subsystem, version metadata, local doc
links, and the zip layout are verified by the Windows CI job through
`packaging\verify_windows_zip.py`. `cutline.rc` compilation still needs `llvm-rc` on
Windows and is not part of the release path.
