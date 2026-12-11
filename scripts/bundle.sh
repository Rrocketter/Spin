#!/bin/bash
# Builds Spin and assembles a signed build/Spin.app (spec 4.3).
#
# Usage: scripts/bundle.sh [--run] [--install]
#   --run       open the app after building
#   --install   copy the app to ~/Applications with ditto
#
# Environment:
#   SPIN_SIGN_IDENTITY  codesign identity (default "-", an ad-hoc signature)
#
# The file set of the bundle is fixed, so files are overwritten in place and
# nothing is ever deleted recursively.
set -euo pipefail

RUN=0
INSTALL=0
for arg in "$@"; do
    case "$arg" in
        --run) RUN=1 ;;
        --install) INSTALL=1 ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
ROOT="$PWD"
APP="build/Spin.app"
ICON_SCRIPT="${SPIN_ICON_SCRIPT:-scripts/make-icon.swift}"

echo "==> Building release binary (arm64)"
swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

echo "==> Assembling $APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/LICENSE" "$ROOT/THIRD_PARTY_NOTICES.md" "$APP/Contents/Resources/"
cp "$BIN_DIR/Spin" "$APP/Contents/MacOS/Spin"
chmod 755 "$APP/Contents/MacOS/Spin"

echo "==> Building icon"
ICON_OK=0
ICON_DIR="build/icon"
build_icon() {
    mkdir -p "$ICON_DIR/AppIcon.iconset" &&
        swift "$ICON_SCRIPT" "$ICON_DIR/AppIcon.iconset" &&
        iconutil -c icns "$ICON_DIR/AppIcon.iconset" -o "$ICON_DIR/AppIcon.icns" &&
        cp "$ICON_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
}
if build_icon; then
    ICON_OK=1
else
    echo "warning: icon step failed, continuing without an icon" >&2
    rm -f "$APP/Contents/Resources/AppIcon.icns"
fi

ICON_KEYS=""
if [ "$ICON_OK" -eq 1 ]; then
    ICON_KEYS='    <key>CFBundleIconFile</key>
    <string>AppIcon</string>'
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.local.spin</string>
    <key>CFBundleName</key>
    <string>Spin</string>
    <key>CFBundleDisplayName</key>
    <string>Spin</string>
    <key>CFBundleExecutable</key>
    <string>Spin</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.music</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Spin reads the current track from Spotify or Apple Music and sends play, pause, next and previous to the one you are listening to.</string>
${ICON_KEYS}
</dict>
</plist>
PLIST

echo "==> Signing (${SPIN_SIGN_IDENTITY:--})"
codesign --force --sign "${SPIN_SIGN_IDENTITY:--}" "$APP"

echo "==> Verifying"
plutil -lint "$APP/Contents/Info.plist"
codesign --verify --strict "$APP"

echo "Built: $ROOT/$APP"

if [ "$INSTALL" -eq 1 ]; then
    mkdir -p "$HOME/Applications"
    ditto "$APP" "$HOME/Applications/Spin.app"
    echo "Installed: $HOME/Applications/Spin.app"
fi

if [ "$RUN" -eq 1 ]; then
    open "$APP"
fi
