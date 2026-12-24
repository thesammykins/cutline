#!/bin/sh
# Build the checked-in platform icons from packaging/icon/source.png.
#   packaging/macos/Cutline.icns  (iconset + iconutil, or magick fallback)
#   packaging/windows/cutline.ico (16,20,24,32,40,48,64,128,256 px)
# Usage: packaging/icon/build-icons.sh [source.png]
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
SOURCE="${1:-$SCRIPT_DIR/source.png}"
ICON_DIR="$REPO_ROOT/packaging/icon"
MAC_ICNS="$REPO_ROOT/packaging/macos/Cutline.icns"
WIN_ICO="$REPO_ROOT/packaging/windows/cutline.ico"

if [ ! -f "$SOURCE" ]; then
    echo "error: source icon not found at $SOURCE" >&2
    exit 1
fi
if ! command -v magick >/dev/null 2>&1; then
    echo "error: ImageMagick 7 (magick) is required" >&2
    exit 1
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/cutline-icons.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

# Flatten to a 1024x1024 square RGBA PNG so every derived asset has a stable input.
magick "$SOURCE" -resize 1024x1024 -background none -gravity center -extent 1024x1024 \
    -strip "$TMP/source-1024.png"

# --- macOS .icns -----------------------------------------------------------
if command -v iconutil >/dev/null 2>&1; then
    ICONSET="$TMP/Cutline.iconset"
    mkdir -p "$ICONSET"
    for spec in 16 32 128 256 512; do
        magick "$TMP/source-1024.png" -filter Lanczos -resize "${spec}x${spec}" -strip "$ICONSET/icon_${spec}x${spec}.png"
        dbl=$((spec * 2))
        magick "$TMP/source-1024.png" -filter Lanczos -resize "${dbl}x${dbl}" -strip "$ICONSET/icon_${spec}x${spec}@2x.png"
    done
    iconutil -c icns "$ICONSET" -o "$MAC_ICNS"
else
    echo "note: iconutil not available; writing .icns with magick" >&2
    # magick writes a multi-resolution ICNS from the resized frames.
    ARGS=""
    for spec in 16 32 64 128 256 512 1024; do
        magick "$TMP/source-1024.png" -filter Lanczos -resize "${spec}x${spec}" -strip "$TMP/icns_${spec}.png"
        ARGS="$ARGS $TMP/icns_${spec}.png"
    done
    # shellcheck disable=SC2086
    magick $ARGS -strip "$MAC_ICNS"
fi

# --- Windows .ico ----------------------------------------------------------
# Each frame is written as its own PNG; magick combines them into one ICO and
# stores the 256 px frame PNG-compressed.
FRAMES=""
for spec in 16 20 24 32 40 48 64 128 256; do
    magick "$TMP/source-1024.png" -filter Lanczos -resize "${spec}x${spec}" -strip "$TMP/ico_${spec}.png"
    FRAMES="$FRAMES $TMP/ico_${spec}.png"
done
# shellcheck disable=SC2086
magick $FRAMES -strip "$WIN_ICO"

echo "wrote $MAC_ICNS ($(wc -c < "$MAC_ICNS" | tr -d ' ') bytes)"
echo "wrote $WIN_ICO ($(wc -c < "$WIN_ICO" | tr -d ' ') bytes)"
