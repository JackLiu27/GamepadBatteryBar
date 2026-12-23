#!/bin/bash
# Stop GamepadBatteryBar, remove its LaunchAgent and delete the app from ~/Applications.
set -uo pipefail

APP_NAME="GamepadBatteryBar"
LABEL="io.github.jackliu27.GamepadBatteryBar"
APP="$HOME/Applications/$APP_NAME.app"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
UID_="$(id -u)"

echo "==> Stopping $APP_NAME"
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
pkill -x "$APP_NAME" 2>/dev/null || true
sleep 1

rm -f "$AGENT" "$AGENT.disabled"
launchctl enable "gui/$UID_/$LABEL" 2>/dev/null || true
rm -rf "$APP"
echo "==> $APP_NAME has been uninstalled."
echo "    Log file kept at $HOME/Library/Logs/$APP_NAME.log (delete it if you like)."
