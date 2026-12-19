#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_NAME="LidKeep"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
ARCH="$(uname -m)"

bash "$SCRIPT_DIR/build_app.sh"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist")"
ZIP_PATH="$BUILD_DIR/${APP_NAME}-${VERSION}-macOS-${ARCH}.zip"
DMG_PATH="$BUILD_DIR/${APP_NAME}-${VERSION}-macOS-${ARCH}.dmg"
STAGING_DIR="$BUILD_DIR/dmg-staging"

echo "==> Packaging ${ZIP_PATH}..."
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "==> Packaging ${DMG_PATH}..."
rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"
ditto "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
rm -rf "$STAGING_DIR"

echo "==> Release artifacts:"
ls -lh "$ZIP_PATH" "$DMG_PATH"
echo "==> SHA-256:"
shasum -a 256 "$ZIP_PATH" "$DMG_PATH"
