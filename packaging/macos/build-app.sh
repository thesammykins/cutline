#!/bin/sh
# Build Cutline.app from target/cutline plus packaging/macos/{Info.plist,Cutline.icns}.
# Output: dist/Cutline.app and dist/cutline-macos-arm64.zip
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
APP_NAME="Cutline"
VERSION="0.4.1"

BIN="${1:-$REPO_ROOT/target/cutline}"
PLIST="$SCRIPT_DIR/Info.plist"
ICNS="$SCRIPT_DIR/$APP_NAME.icns"
DIST="$REPO_ROOT/dist"
APP="$DIST/$APP_NAME.app"
ZIP="$DIST/cutline-macos-arm64.zip"

if [ ! -f "$BIN" ]; then
    echo "error: binary not found at $BIN (run 'mise run build' or pass a path as the first argument)" >&2
    exit 1
fi
if [ ! -f "$PLIST" ]; then
    echo "error: missing $PLIST" >&2
    exit 1
fi
if [ ! -f "$ICNS" ]; then
    echo "error: missing $ICNS (run packaging/icon/build-icons.sh after placing packaging/icon/source.png)" >&2
    exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
chmod 755 "$APP/Contents/MacOS/$APP_NAME"
cp "$PLIST" "$APP/Contents/Info.plist"
cp "$ICNS" "$APP/Contents/Resources/$APP_NAME.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if command -v plutil >/dev/null 2>&1; then
    plutil -lint "$APP/Contents/Info.plist"
fi

if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP"
    codesign --verify --deep --strict "$APP"
else
    echo "note: codesign not available; leaving bundle unsigned" >&2
fi

rm -f "$ZIP"
if command -v zip >/dev/null 2>&1; then
    # zip stores no AppleDouble/._ entries, unlike ditto -c -k.
    (cd "$DIST" && zip -qry "$(basename "$ZIP")" "$APP_NAME.app")
else
    ditto -c -k --keepParent "$APP" "$ZIP"
fi

echo "built $APP"
echo "zipped $ZIP"
