#!/bin/bash
# Build GamepadBatteryBar.app (Apple Silicon) and package dist/GamepadBatteryBar-v<version>-macos-arm64.zip
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="GamepadBatteryBar"
VERSION="${VERSION:-1.2.0}"
BUILD_NUMBER="${BUILD_NUMBER:-3}"
BUNDLE_ID="io.github.jackliu27.GamepadBatteryBar"
MIN_MACOS="13.0"
ARCH_TARGET="arm64-apple-macosx${MIN_MACOS}"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: GamepadBatteryBar must be built on macOS (needs Xcode or the Command Line Tools)." >&2
  exit 1
fi
if ! command -v swiftc >/dev/null 2>&1; then
  echo "error: swiftc not found. Install the Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
rm -rf "$BUILD_DIR" dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist

echo "==> Compiling $APP_NAME $VERSION (arm64)"
swiftc -O -swift-version 5 -target "$ARCH_TARGET" \
  -framework AppKit -framework SwiftUI -framework GameController -framework CoreHaptics -framework UserNotifications -framework IOKit -framework CoreBluetooth \
  Sources/main.swift -o "$APP/Contents/MacOS/$APP_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSBluetoothAlwaysUsageDescription</key><string>Reads the battery level of connected Xbox controllers (read-only).</string>
</dict>
</plist>
PLIST

echo "==> Ad-hoc signing"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

echo "==> Packaging"
ZIP="$APP_NAME-v$VERSION-macos-arm64.zip"
STAGE="$BUILD_DIR/stage/$APP_NAME-v$VERSION-macos-arm64"
mkdir -p "$STAGE/scripts"
ditto "$APP" "$STAGE/$APP_NAME.app"
cp scripts/install.sh scripts/uninstall.sh "$STAGE/scripts/"
cp README.md LICENSE "$STAGE/"
( cd "$BUILD_DIR/stage" && COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent "$APP_NAME-v$VERSION-macos-arm64" "../../dist/$ZIP" )
rm -rf "$BUILD_DIR/stage"
ZIP="dist/$ZIP"
echo "==> Done: $ZIP"
