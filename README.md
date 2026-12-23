# GamepadBatteryBar

### macOS still doesn't show your PS5, Xbox, or Switch controller battery in the menu bar — until it dies mid-boss fight.

**GamepadBatteryBar puts every connected controller's battery level in your menu bar and warns you before one runs out.**

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-blue)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-5-orange?logo=swift)](#build-from-source)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/JackLiu27/GamepadBatteryBar)](https://github.com/JackLiu27/GamepadBatteryBar/releases)

![GamepadBatteryBar preview](docs/preview.png)

Your MacBook shows its own battery. Your AirPods show theirs. But plug in — or pair — a DualSense, an Xbox controller or a pair of Joy-Cons, and macOS leaves you guessing. On the couch, streaming to the TV, the first sign of a low battery is usually the controller going dead at the worst possible moment.

GamepadBatteryBar is a tiny, **native Swift** menu bar app. It shows the lowest battery level of your connected controllers, lists every controller in a clean popover, and alerts you when a controller drops below 20%.

## Why GamepadBatteryBar

- **Zero dependencies** — one small native app, no drivers, no Steam, no background helpers.
- **Native Swift** for Apple Silicon (AppKit + SwiftUI), menu bar only, negligible CPU.
- **Read-only** — it only *reads* battery information and never seizes or remaps the controller, so rumble, adaptive triggers, games, remappers and streaming apps (Nightjar, Moonlight, …) keep working normally.
- **Separate Left / Right Joy-Con levels** — a Joy-Con pair shows **L** and **R** individually, so you know which side is dying.
- **Low-battery alert (< 20%)** — on-screen banner (even over full-screen games), sound and a macOS notification, without nagging.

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

### One-line install (prebuilt app)

Paste this into Terminal:

```bash
cd "$(mktemp -d)" && curl -fsSL -o gbb.zip https://github.com/JackLiu27/GamepadBatteryBar/releases/download/v1.0.0/GamepadBatteryBar-v1.0.0-macos-arm64.zip && ditto -x -k gbb.zip . && bash GamepadBatteryBar-v1.0.0-macos-arm64/scripts/install.sh
```

This downloads the v1.0.0 release, installs `GamepadBatteryBar.app` to `~/Applications`, starts it at login and launches it. Look for the controller icon in the menu bar. Requires an Apple Silicon Mac.

### Option A — Download the prebuilt app manually

1. Download `GamepadBatteryBar-v1.0.0-macos-arm64.zip` from the [**Releases**](https://github.com/JackLiu27/GamepadBatteryBar/releases) page and unzip it.
2. In Terminal, `cd` into the unzipped folder and run:

   ```bash
   bash scripts/install.sh
   ```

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

## Part of the Mac Couch Gaming Kit

Two tiny native menu bar tools for playing PC games on your Mac from the couch:

| Tool | What it does |
| --- | --- |
| **GamepadBatteryBar** (this repo) | See your PS5 / Xbox / Switch controller battery in the menu bar, with a < 20% low-battery alert |
| [**GamepadMouseBar**](https://github.com/JackLiu27/GamepadMouseBar) | Use your controller as a mouse: 144 Hz cursor, scrolling, clicks, auto-pause while streaming |

If GamepadBatteryBar saves you from a dead controller mid-fight, a ⭐️ and sharing it with other couch gamers really helps.

## Contributing

Issues and pull requests are welcome.

## License

[MIT](LICENSE) © 2026 JackLiu27

## Support

If GamepadBatteryBar saved you from a controller dying mid-fight, you can [buy me a coffee](https://buymeacoffee.com/jackliu27).

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-jackliu27-FFDD00?style=flat&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/jackliu27)
