#!/bin/bash
# Builds Spin and packs it into build/Spin-<version>.dmg.
#
# Usage: scripts/make-dmg.sh
#
# Runs scripts/bundle.sh (release, ad-hoc signed unless SPIN_SIGN_IDENTITY is set),
# copies Spin.app and an /Applications shortcut into a staging folder, and
# creates a compressed (UDZO) disk image named "Spin". The version comes from
# CFBundleShortVersionString in the app's Info.plist.
set -euo pipefail

case "${1:-}" in
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    "") ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
esac

cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
ROOT="$PWD"
APP="build/Spin.app"

scripts/bundle.sh

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Spin-$VERSION.dmg"
STAGE="build/dmg-staging"

echo "==> Staging $STAGE"
# Only this one explicit folder inside build/ is ever removed.
if [ -d "$ROOT/$STAGE" ]; then
    rm -r "$ROOT/$STAGE"
fi
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Spin.app"
cp LICENSE "$STAGE/LICENSE.txt"
cp THIRD_PARTY_NOTICES.md "$STAGE/THIRD_PARTY_NOTICES.md"
ln -s /Applications "$STAGE/Applications"

echo "==> Creating $DMG"
if [ -f "$DMG" ]; then
    rm "$DMG"
fi
hdiutil create -volname "Spin" -srcfolder "$STAGE" -ov -format UDZO "$DMG"

echo "==> Verifying"
hdiutil verify "$DMG"

rm -r "$ROOT/$STAGE"
echo "Built: $ROOT/$DMG"
