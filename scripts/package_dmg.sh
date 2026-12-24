#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
cd "$ROOT_DIR"

export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-$ROOT_DIR/.build/module-cache}"
swift build -c release
BINARY_PATH="$(swift build --show-bin-path -c release)/PulseMonitor"

DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/Pulse.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR" "$DIST_DIR/Pulse.dmg"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BINARY_PATH" "$MACOS_DIR/Pulse"
cp "$ROOT_DIR/Resources/pulse-logo.svg" "$RESOURCES_DIR/pulse-logo.svg"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleDisplayName</key><string>Pulse</string>
    <key>CFBundleExecutable</key><string>Pulse</string>
    <key>CFBundleIdentifier</key><string>com.example.PulseMonitor</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Pulse</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSSupportsAutomaticTermination</key><true/>
</dict></plist>
PLIST

chmod +x "$MACOS_DIR/Pulse"
SIGNING_IDENTITY="${CODESIGN_IDENTITY:--}"
codesign --force --deep --sign "$SIGNING_IDENTITY" "$APP_DIR"
hdiutil create -volname Pulse -srcfolder "$APP_DIR" -ov -format UDZO "$DIST_DIR/Pulse.dmg"

echo "Created $DIST_DIR/Pulse.dmg"
