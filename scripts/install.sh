#!/bin/bash
# Install GamepadBatteryBar.app into ~/Applications and start it at login via a LaunchAgent.
# Builds from source first if no prebuilt app is found.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="GamepadBatteryBar"
LABEL="io.github.jackliu27.GamepadBatteryBar"
APP_DIR="$HOME/Applications"
APP="$APP_DIR/$APP_NAME.app"
AGENT_DIR="$HOME/Library/LaunchAgents"
AGENT="$AGENT_DIR/$LABEL.plist"
LOG="$HOME/Library/Logs/$APP_NAME.log"
UID_="$(id -u)"

SRC_APP=""
if [[ -d "build/$APP_NAME.app" ]]; then
  SRC_APP="build/$APP_NAME.app"
elif [[ -d "$APP_NAME.app" ]]; then
  SRC_APP="$APP_NAME.app"
else
  echo "==> No prebuilt app found; building from source"
  bash scripts/build.sh
  SRC_APP="build/$APP_NAME.app"
fi

echo "==> Stopping any running copy"
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
pkill -x "$APP_NAME" 2>/dev/null || true
sleep 1

echo "==> Installing to $APP"
mkdir -p "$APP_DIR" "$AGENT_DIR" "$HOME/Library/Logs"
rm -rf "$APP"
ditto "$SRC_APP" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

echo "==> Writing LaunchAgent $AGENT"
cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$APP/Contents/MacOS/$APP_NAME</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><false/>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLIST
rm -f "$AGENT.disabled"

launchctl enable "gui/$UID_/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$UID_" "$AGENT"
sleep 2
if pgrep -x "$APP_NAME" >/dev/null; then
  echo "==> $APP_NAME is running. Look for its icon in the menu bar."
else
  echo "==> Installed, but $APP_NAME is not running yet. Check $LOG"
fi
