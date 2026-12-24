<div align="center">

<img src="docs/logo.png" width="120" alt="GamepadBatteryBar logo">

# GamepadBatteryBar

### See your PS5, Xbox & Switch controller battery right in the macOS menu bar — green while charging, red when low — and never die mid-boss fight again.

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple&logoColor=white)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-0a84ff?logo=apple&logoColor=white)](#requirements)
[![Native Swift](https://img.shields.io/badge/Native-Swift-F05138?logo=swift&logoColor=white)](#build-from-source)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-2ea44f)](#why-gamepadbatterybar)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![GitHub Stars](https://img.shields.io/github/stars/JackLiu27/GamepadBatteryBar?style=social)](https://github.com/JackLiu27/GamepadBatteryBar/stargazers)
[![Release](https://img.shields.io/github/v/release/JackLiu27/GamepadBatteryBar?color=blue)](https://github.com/JackLiu27/GamepadBatteryBar/releases)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-jackliu27-FFDD00?style=flat&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/jackliu27)

<img src="docs/preview.png" alt="GamepadBatteryBar: controller battery in the macOS menu bar, a dark-mode popover listing DualSense, Xbox and Joy-Con L/R levels, and a low-battery alert over a full-screen game" width="100%">

<sub>Menu bar percentage at a glance · every controller in one dark-mode popover, with separate <b>L / R</b> Joy-Con levels · a floating <b>&lt; 20%</b> warning, even over full-screen games.</sub>

<br><br>

<a href="#quick-start"><b>⚡ Install in 30 seconds</b></a> ·
<a href="#features"><b>✨ Features</b></a> ·
<a href="#comparison"><b>📊 Comparison</b></a> ·
<a href="https://github.com/JackLiu27/GamepadMouseBar"><b>🖱️ GamepadMouseBar</b></a> ·
<a href="https://buymeacoffee.com/jackliu27"><b>☕ Buy Me a Coffee</b></a>

</div>

---

## 😩 The problem

Your MacBook shows its own battery. Your AirPods show theirs. But plug in — or pair — a DualSense, an Xbox controller or a pair of Joy-Cons, and **macOS leaves you guessing**. On the couch, streaming to the TV, the first sign of a low battery is usually the controller going dead at the worst possible moment — mid-boss fight.

## ✨ The fix

GamepadBatteryBar is a tiny, **native Swift** menu bar app. It shows the lowest battery level of your connected controllers, lists every controller in a clean popover, and alerts you when a controller drops below 20%.

**Highlights**

- 🎨 **One clean, unified 3-color indicator** — the controller icon and the percentage are tinted **together** as a single unit. No extra lightning-bolt icon, no clutter:
  - 🟢 **Green** while a controller is charging
  - 🔴 **Red** when a controller is low (< 20% and not charging)
  - ⚪️⚫️ **Adaptive white / dark** the rest of the time, matching your light or dark menu bar
- 🔌 **Accurate full-charge handling** — once a controller reports *full*, it is no longer treated as charging, so the indicator returns to the normal adaptive color instead of staying green.
- 🔋 **Every controller at a glance** — DualSense, Xbox (Bluetooth) and Joy-Con / Switch Pro, with separate **L / R** Joy-Con levels and a low-battery alert that shows even over full-screen games.

## 📊 Comparison

| | **GamepadBatteryBar** | Checking Bluetooth settings | Steam / big launcher apps |
| --- | :---: | :---: | :---: |
| Battery always visible in the menu bar | ✅ | ❌ Open Settings every time | ⚠️ Only while the app runs |
| DualSense, Xbox (Bluetooth) & Joy-Con / Switch Pro | ✅ | ⚠️ Limited | ⚠️ Depends |
| Separate Left / Right Joy-Con levels | ✅ | ❌ | ⚠️ Varies |
| Charging state visible at a glance (green) | ✅ | ❌ | ⚠️ Varies |
| Low-battery alert over full-screen games | ✅ | ❌ | ⚠️ Varies |
| Read-only — never remaps or seizes the controller | ✅ | ✅ | ⚠️ Varies |
| Zero dependencies, tiny native app | ✅ | — | ❌ Large install |
| Free & open source (MIT) | ✅ | — | ⚠️ Proprietary |

<sub>Comparison is a general overview of typical alternatives, not a feature audit of any specific app.</sub>

## 💡 Why GamepadBatteryBar

- **Zero dependencies** — one small native app, no drivers, no Steam, no background helpers.
- **Native Swift** for Apple Silicon (AppKit + SwiftUI), menu bar only, negligible CPU.
- **Read-only** — it only *reads* battery information and never seizes or remaps the controller, so rumble, adaptive triggers, games, remappers and streaming apps (Nightjar, Moonlight, …) keep working normally.
- **Separate Left / Right Joy-Con levels** — a Joy-Con pair shows **L** and **R** individually, so you know which side is dying.
- **Low-battery alert (< 20%)** — on-screen banner (even over full-screen games), sound and a macOS notification, without nagging.
- **Color = status** — green while charging, red when low, adaptive otherwise, with the icon and percentage always colored together.

## 🔋 Features

- **Menu bar at a glance, in 3 colors** — a controller icon plus the lowest known battery percentage, colored together as one clean indicator (no extra charging icon):
  - 🟢 **Green** — at least one controller is charging.
  - 🔴 **Red** — no controller is charging and at least one is below 20%.
  - ⚪️⚫️ **Adaptive white / dark** — normal level; follows your light or dark menu bar.
  - A controller that reports **full** counts as *not charging*, so a fully charged controller shows the normal adaptive color instead of staying green.
  - Prefer a minimal look? Switch to **Icon only** — the icon follows the same three colors.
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

## 📋 Requirements

- A Mac with **Apple Silicon** (M1 or later)
- **macOS 13 Ventura** or later
- To build from source: Xcode or the Xcode Command Line Tools (`xcode-select --install`)

## ⚡ Quick Start

### 30-second one-line install (prebuilt app)

Paste this into Terminal:

```bash
cd "$(mktemp -d)" && curl -fsSL -o gbb.zip https://github.com/JackLiu27/GamepadBatteryBar/releases/download/v1.1.0/GamepadBatteryBar-v1.1.0-macos-arm64.zip && ditto -x -k gbb.zip . && bash GamepadBatteryBar-v1.1.0-macos-arm64/scripts/install.sh
```

This downloads the v1.1.0 release, installs `GamepadBatteryBar.app` to `~/Applications`, starts it at login and launches it. Look for the controller icon in the menu bar. Requires an Apple Silicon Mac.

### Option A — Download the prebuilt app manually

1. Download `GamepadBatteryBar-v1.1.0-macos-arm64.zip` from the [**Releases**](https://github.com/JackLiu27/GamepadBatteryBar/releases) page and unzip it.
2. In Terminal, `cd` into the unzipped folder and run:

   ```bash
   bash scripts/install.sh
   ```

### Option B — Build from source

```bash
git clone https://github.com/JackLiu27/GamepadBatteryBar.git
cd GamepadBatteryBar
./scripts/build.sh      # builds build/GamepadBatteryBar.app and dist/GamepadBatteryBar-v1.1.0-macos-arm64.zip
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

## 🛠️ Troubleshooting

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
docs/                  Logo and images used in this README
```

## 🛋️ Part of the Mac Couch Gaming Kit

Two tiny native menu bar tools for playing PC games on your Mac from the couch:

| Tool | What it does |
| --- | --- |
| **GamepadBatteryBar** (this repo) | See your PS5 / Xbox / Switch controller battery in the menu bar, with a < 20% low-battery alert |
| [**GamepadMouseBar**](https://github.com/JackLiu27/GamepadMouseBar) | Use your controller as a 144 Hz mouse + PS5-style on-screen keyboard, with auto-pause while streaming |

## Contributing

Issues and pull requests are welcome.

## License

[MIT](LICENSE) © 2026 JackLiu27

## ☕ Support the Project

<div align="center">

Built on a living-room Mac mini hooked up to a 144Hz TV. If these tools saved you from getting off the couch, a ⭐ **Star** or a ☕ **Buy Me a Coffee** keeps new features coming!

<br>

<a href="https://buymeacoffee.com/jackliu27"><img src="https://img.shields.io/badge/Buy%20Me%20a%20Coffee-jackliu27-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black" alt="Buy Me a Coffee" height="40"></a>
&nbsp;
<a href="https://github.com/JackLiu27/GamepadBatteryBar"><img src="https://img.shields.io/github/stars/JackLiu27/GamepadBatteryBar?style=for-the-badge&label=Star%20on%20GitHub&color=black" alt="Star on GitHub" height="40"></a>

</div>
