# GamepadBatteryBar

**See the battery level of every connected game controller right in your macOS menu bar — and get warned before one dies.**

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-blue)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-5-orange?logo=swift)](#build-from-source)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/JackLiu27/GamepadBatteryBar)](https://github.com/JackLiu27/GamepadBatteryBar/releases)

![GamepadBatteryBar preview](docs/preview.png)

GamepadBatteryBar is a tiny, native menu bar app. It shows the lowest battery level of your connected controllers, lists every controller in a clean popover, and alerts you when a controller drops below 20%. It only **reads** battery information — it never remaps buttons or takes control of your controller, so games and streaming apps (Nightjar, Moonlight, …) keep working normally.

## Features

- **Menu bar at a glance** — a controller icon plus the lowest known battery percentage. It turns red when any controller is below 20%. Prefer a minimal look? Switch to **Icon only** (the icon turns red when a controller is low).
- **Popover with every controller** — name, connection/charging state, percentage and a colored battery bar. Joy-Con pairs show separate **L** and **R** levels.
- **Low-battery alert (< 20%)** — an on-screen banner that appears even over full-screen apps, plus a sound and a macOS notification. The alert re-arms only after the controller recovers to 25% or starts charging, and never repeats for the same controller within 30 minutes.
- **Supported controllers**

  | Controller | How the battery is read |
  | --- | --- |
  | PS5 DualSense / DualSense Edge, PS4 DualShock | GameController framework |
  | Xbox Wireless Controller (Bluetooth) | Standard Bluetooth LE Battery Service (read-only) |
  | Joy-Con (L/R), Switch Pro Controller | Battery level inside the controller's HID input reports (passive listening) |
  | Other GameController-compatible controllers | GameController framework |

- **Lightweight** — checks every 15 seconds, uses negligible CPU, lives only in the menu bar (no Dock icon).
- **Launch at login** — toggle it right from the popover.
- **Read-only** — no button remapping, no exclusive HID access, no network access.

## Requirements

- A Mac with **Apple Silicon** (M1 or later)
- **macOS 13 Ventura** or later
- To build from source: Xcode or the Xcode Command Line Tools (`xcode-select --install`)

## Quick Start

### Option A — Download the prebuilt app (recommended)

1. Download `GamepadBatteryBar-v1.0.0-macos-arm64.zip` from the [**Releases**](https://github.com/JackLiu27/GamepadBatteryBar/releases) page and unzip it.
2. In Terminal, `cd` into the unzipped folder and run:

   ```bash
   bash scripts/install.sh
   ```

   This copies `GamepadBatteryBar.app` to `~/Applications`, creates a LaunchAgent so it starts at login, and launches it.

> The app is ad-hoc signed (not notarized). If macOS says it "cannot be opened because it is from an unidentified developer", right-click the app › **Open**, or run `xattr -dr com.apple.quarantine ~/Applications/GamepadBatteryBar.app`. `install.sh` removes the quarantine flag for you.

### Option B — Build from source

```bash
git clone https://github.com/JackLiu27/GamepadBatteryBar.git
cd GamepadBatteryBar
./scripts/build.sh      # builds build/GamepadBatteryBar.app and dist/GamepadBatteryBar-v1.0.0-macos-arm64.zip
./scripts/install.sh    # installs to ~/Applications and starts it at login
```

## Usage

| Action | How |
| --- | --- |
| See all controllers | Click the controller icon in the menu bar |
| Show percentage / icon only | Popover › **Menu bar** › *Battery %* / *Icon only* |
| Start at login | Popover › **Launch at login** switch |
| Preview the low-battery alert | Popover › **Test Alert** |
| Quit | Popover › **Quit** |

Logs are written to `~/Library/Logs/GamepadBatteryBar.log`.

## Permissions

- **Bluetooth** — macOS may ask once for Bluetooth permission. It is only used to read the battery level of Bluetooth Xbox controllers. If you deny it, other controllers still work.
- No Accessibility permission is required.

## Uninstall

```bash
bash scripts/uninstall.sh
```

or manually:

```bash
launchctl bootout gui/$(id -u)/io.github.jackliu27.GamepadBatteryBar
rm -f ~/Library/LaunchAgents/io.github.jackliu27.GamepadBatteryBar.plist
rm -rf ~/Applications/GamepadBatteryBar.app
```

## Troubleshooting

| Problem | Fix |
| --- | --- |
| No icon in the menu bar | Run `open ~/Applications/GamepadBatteryBar.app`, or check `~/Library/Logs/GamepadBatteryBar.log`. |
| Controller shows “Battery unknown” | Some controllers don't report a battery level over certain connections (e.g. USB). Try Bluetooth. A reported 0% without confirmation from another source is shown as unknown. |
| Xbox controller shows no battery | Allow Bluetooth permission in **System Settings › Privacy & Security › Bluetooth**, and make sure the controller is connected over Bluetooth (not USB or the Xbox Wireless Adapter). |
| Joy-Con shows no battery right after connecting | Joy-Con levels come from the controller's input reports; move a stick or press a button once. |
| Menu bar is crowded and the icon is hidden | macOS hides menu bar items that don't fit (especially on MacBooks with a notch). Quit some other menu bar apps. |

## Project layout

```
Sources/main.swift     App source (single file, AppKit + SwiftUI)
scripts/build.sh       Build the .app and the release .zip
scripts/install.sh     Install to ~/Applications + LaunchAgent
scripts/uninstall.sh   Remove the app and LaunchAgent
docs/                  Images used in this README
```

## Related

- [GamepadMouseBar](https://github.com/JackLiu27/GamepadMouseBar) — control the macOS cursor with a game controller.

## Contributing

Issues and pull requests are welcome.

## License

[MIT](LICENSE) © 2026 JackLiu27

<!-- Support
## Support

If you find GamepadBatteryBar useful, you can support its development:

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-support-yellow?logo=buy-me-a-coffee)](https://buymeacoffee.com/YOUR_BUYMEACOFFEE_USERNAME)
-->
