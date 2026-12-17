#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MACOS_DIR="$ROOT_DIR/macos-app"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/PhoneLinkMac.app"
DMG_STAGING="$DIST_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/PhoneLinkMac.dmg"

mkdir -p "$DIST_DIR"

echo "Building PhoneLinkMac (release)..."
env CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache HOME=/tmp/swift-home \
  swift build -c release --disable-sandbox --package-path "$MACOS_DIR"

BIN_PATH="$(env CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache HOME=/tmp/swift-home \
  swift build -c release --disable-sandbox --package-path "$MACOS_DIR" --show-bin-path)/PhoneLinkMac"

rm -rf "$APP_DIR" "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/PhoneLinkMac"
cp "$ROOT_DIR/assets/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"

cat > "$APP_DIR/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>PhoneLinkMac</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.phonelink.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Phone Link for Mac</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>3.1.0</string>
    <key>CFBundleVersion</key>
    <string>6</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Phone Link for Mac uses your local Wi-Fi network to receive notifications and calls from your Android phone.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Phone Link for Mac uses your microphone so you can talk on phone calls from your Mac.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>Phone Link for Mac checks Bluetooth connection status for your paired Android phone.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_phonelink._tcp</string>
    </array>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR"

mkdir -p "$DMG_STAGING"
cp -R "$APP_DIR" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create -volname "Phone Link for Mac" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_PATH"
rm -rf "$DMG_STAGING"

echo "Created $DMG_PATH"
