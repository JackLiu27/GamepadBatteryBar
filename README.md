<div align="center">

<img src="docs/logo.png" width="120" alt="GamepadBatteryBar logo">

# GamepadBatteryBar

### See every PS5, Xbox & Switch controller's battery right in the macOS menu bar — color-coded for multi-controller setups, one-click Identify to buzz & flash which pad is which, and a < 20% alert over full-screen games.

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple&logoColor=white)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-0a84ff?logo=apple&logoColor=white)](#requirements)
[![Native Swift](https://img.shields.io/badge/Native-Swift-F05138?logo=swift&logoColor=white)](#build-from-source)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-2ea44f)](#why-gamepadbatterybar)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![GitHub Stars](https://img.shields.io/github/stars/JackLiu27/GamepadBatteryBar?style=social)](https://github.com/JackLiu27/GamepadBatteryBar/stargazers)
[![Release](https://img.shields.io/github/v/release/JackLiu27/GamepadBatteryBar?color=blue)](https://github.com/JackLiu27/GamepadBatteryBar/releases)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-jackliu27-FFDD00?style=flat&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/jackliu27)

<img src="docs/preview.png" alt="GamepadBatteryBar: controller battery in the macOS menu bar, a dark-mode popover listing DualSense, Xbox and Joy-Con L/R levels, and a low-battery alert over a full-screen game" width="100%">

<sub>Menu bar battery at a glance · color tags, custom names &amp; one-click Identify for multi-controller play · separate <b>L / R</b> Joy-Con levels · floating <b>&lt; 20%</b> alert over full-screen games.</sub>

<br><br>

<a href="#quick-start"><b>⚡ Install in 30 seconds</b></a> ·
<a href="#highlights"><b>✨ All Highlights</b></a> ·
<a href="#comparison"><b>📊 Comparison</b></a> ·
<a href="https://github.com/JackLiu27/GamepadMouseBar"><b>🖱️ GamepadMouseBar</b></a> ·
<a href="https://buymeacoffee.com/jackliu27"><b>☕ Buy Me a Coffee</b></a>

</div>

---

## 😩 The problem

Your MacBook shows its own battery. Your AirPods show theirs. But connect a PS5 DualSense, an Xbox controller, or a pair of Joy-Cons, and **macOS leaves you guessing**. Connect **two or more controllers** for couch co-op or family play, and it gets even worse — you can't tell which percentage belongs to which physical controller in your hand, and the first sign of a dead battery is usually a controller shutting off mid-boss fight.

## ✨ Highlights

**GamepadBatteryBar** is a tiny, **native Swift** macOS menu bar app built for solo and couch co-op gaming. Everything you need in one zero-bloat utility:

- 🏷️ **Multi-Controller Identification (PS5, Xbox & Switch)**
  - **Shell Color Tags** — tag each controller with its real shell color (13 presets including *White*, *Midnight Black*, *Cosmic Red*, *Starlight Blue*, *Cobalt Blue*, *Galactic Purple*, *Chroma Teal*, *Velocity Green*, *Electric Volt*, and more). When 2+ controllers are connected, each gets a distinct color dot right in the **menu bar** (`● 82%  ● 45%`) and popover so you know which pad has which charge at a single glance.
  - **One-Click "Identify"** — not sure which controller is which? Click **Identify** on any controller in the popover to send a crisp double-pulse **vibration** (PS5, PS4, Xbox, Switch) and **flash the lightbar** (DualSense / DualShock) so the exact controller buzzes in your hand.
  - **Custom Nicknames Remembered Forever** — rename any controller (e.g. *White PS5*, *Living Room Xbox*, *Player 2*). Both your custom name and color tag are saved by the controller's hardware MAC / device ID, persisting across disconnects and reboots.
  - **Smart Auto-Disambiguation** — shows connection transport (`Bluetooth` / `USB`), short hardware ID (`49:9E`), and player index (`P1`–`P4`), and automatically numbers identical unnamed controllers (`#1`, `#2`) with distinct colors.
- 🎨 **Unified 3-Color Menu Bar Status**
  - 🟢 **Green** while charging — with **accurate full-charge handling** so once a controller reports *full*, it returns to the normal adaptive color instead of staying stuck on green.
  - 🔴 **Red** when low (< 20% and not charging).
  - ⚪️⚫️ **Adaptive white / dark** otherwise, matching your Light or Dark macOS menu bar.
  - Prefer a minimal menu bar? Switch to **Icon only** anytime.
- 🔋 **True Cross-Platform Controller Coverage**
  - **PS5 DualSense / DualSense Edge & PS4 DualShock** (GameController)
  - **Xbox Wireless Controllers over Bluetooth** (standard BLE Battery Service — supporting multiple Xbox controllers at once)
  - **Nintendo Switch Joy-Con & Switch Pro Controller** — reads passive HID input reports to show **separate Left (L) and Right (R) Joy-Con battery levels**, so you know which side is dying.
- 🚨 **Full-Screen Low-Battery Alert (< 20%)**
  - A frosted floating HUD capsule that appears **even over full-screen games and streaming apps**, paired with a subtle sound and macOS notification.
  - Smart hysteresis: names the exact controller that is low, re-arms only after charging or recovering to ≥ 25%, and never repeats within 30 minutes.
- 🪶 **Zero-Bloat, Non-Intrusive Native Swift**
  - Single-file native Swift (AppKit + SwiftUI) for Apple Silicon, **zero dependencies**, no Electron, no Dock icon, negligible CPU, and a one-click **Launch at login** toggle.
  - Never remaps buttons, never takes exclusive HID access, and never interferes with games, rumble, adaptive triggers, or game-streaming apps (Nightjar, Moonlight, Steam Remote Play).

## 📊 Comparison

| | **GamepadBatteryBar** | Checking Bluetooth settings | Steam / big launcher apps |
| --- | :---: | :---: | :---: |
| Battery always visible in the menu bar | ✅ | ❌ Open Settings every time | ⚠️ Only while the app runs |
| Multi-controller color tags, nicknames &amp; one-click Identify | ✅ | ❌ | ❌ |
| PS5 DualSense, Xbox (Bluetooth) &amp; Joy-Con / Switch Pro | ✅ | ⚠️ Limited | ⚠️ Depends |
| Separate Left / Right Joy-Con levels | ✅ | ❌ | ⚠️ Varies |
| Charging state visible at a glance (green) + full-charge handling | ✅ | ❌ | ⚠️ Varies |
| Low-battery alert over full-screen games | ✅ | ❌ | ⚠️ Varies |
| Non-intrusive — never remaps or seizes the controller | ✅ | ✅ | ⚠️ Varies |
| Zero dependencies, tiny native Swift app | ✅ | — | ❌ Large install |
| Free &amp; open source (MIT) | ✅ | — | ⚠️ Proprietary |

<sub>Comparison is a general overview of typical alternatives, not a feature audit of any specific app.</sub>

## 💡 Why GamepadBatteryBar

- **Built for real couch gaming** — works seamlessly alongside fullscreen games and local game streaming (Nightjar, Moonlight, Sunshine/Vibepollo) with `GCController.shouldMonitorBackgroundEvents = true`.
- **Zero friction with multiple controllers** — whether you have two DualSense pads in different colors, an Xbox controller for co-op, or Joy-Cons for family night, every pad has its own color dot, name, and Identify button.
- **Zero dependencies** — one small native app, no drivers, no Steam, no background helpers, no network access.

## 🔋 Detailed Features

### Menu bar at a glance
- **Single controller**: controller icon + percentage tinted together in 3 status colors (🟢 charging, 🔴 < 20% low, ⚪️⚫️ adaptive). If you assign a custom color tag, a subtle color dot appears alongside it.
- **Multiple controllers (2+)**: controller icon + each controller's **color dot and battery percentage** side-by-side (`● 82%  ● 45%`), with each percentage individually tinted green (charging) or red (low).
- **Icon only mode**: toggle in the popover if you want just the 3-color icon.
- **Rich tooltip**: hover over the menu bar icon to see every controller's name, color tag, short hardware ID, and exact battery/charging state.

### Popover & per-controller controls
- Click the menu bar icon to see every connected controller with a color-coded battery bar, connection transport (`Bluetooth` / `USB`), short hardware ID, and player index (`P1`–`P4`).
- **Identify**: sends a short double-pulse vibration via Apple CoreHaptics (works on PS5, PS4, Xbox, and Switch) and flashes the lightbar on DualSense / DualShock (restoring its previous color automatically).
- **Color**: 1-click inline picker with 13 real controller shell color presets + *Reset to Auto*.
- **Rename**: set any custom nickname, persisted by the controller's hardware ID.

### Supported controllers

| Controller | Battery reading | Multi-controller Identify |
| --- | --- | --- |
| PS5 DualSense / DualSense Edge, PS4 DualShock | GameController framework | Rumble + Lightbar flash + Color tag + Nickname |
| Xbox Wireless Controller (Bluetooth) | Standard Bluetooth LE Battery Service (read-only) | Rumble + Color tag + Nickname |
| Joy-Con (L/R), Switch Pro Controller | Passive HID input reports (separate L / R levels) | Rumble + Color tag + Nickname |
| Other GameController-compatible controllers | GameController framework | Rumble (if supported) + Color tag + Nickname |

## 📋 Requirements

- A Mac with **Apple Silicon** (M1 or later)
- **macOS 13 Ventura** or later
- To build from source: Xcode or the Xcode Command Line Tools (`xcode-select --install`)

## ⚡ Quick Start

### 30-second one-line install (prebuilt app)

Paste this into Terminal:

```bash
cd "$(mktemp -d)" && curl -fsSL -o gbb.zip https://github.com/JackLiu27/GamepadBatteryBar/releases/download/v1.2.0/GamepadBatteryBar-v1.2.0-macos-arm64.zip && ditto -x -k gbb.zip . && bash GamepadBatteryBar-v1.2.0-macos-arm64/scripts/install.sh
```

This downloads the v1.2.0 release, installs `GamepadBatteryBar.app` to `~/Applications`, starts it at login and launches it. Look for the controller icon in the menu bar. Requires an Apple Silicon Mac.

### Option A — Download the prebuilt app manually

1. Download `GamepadBatteryBar-v1.2.0-macos-arm64.zip` from the [**Releases**](https://github.com/JackLiu27/GamepadBatteryBar/releases) page and unzip it.
2. In Terminal, `cd` into the unzipped folder and run:

   ```bash
   bash scripts/install.sh
   ```

### Option B — Build from source

```bash
git clone https://github.com/JackLiu27/GamepadBatteryBar.git
cd GamepadBatteryBar
./scripts/build.sh      # builds build/GamepadBatteryBar.app and dist/GamepadBatteryBar-v1.2.0-macos-arm64.zip
./scripts/install.sh    # installs to ~/Applications and starts it at login
```

## Usage

| Action | How |
| --- | --- |
| See all controllers | Click the controller icon in the menu bar |
| Find which controller is which | Popover › click **Identify** on a controller (vibrates + flashes lightbar on PS5/PS4) |
| Assign a shell color tag | Popover › click **Color** on a controller › pick a preset |
| Rename a controller | Popover › click **Rename** on a controller (saved by hardware ID) |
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
| Menu bar is crowded and the icon is hidden | macOS hides menu bar items that don't fit (especially on MacBooks with a notch). Switch to **Icon only** or quit some other menu bar apps. |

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
| **GamepadBatteryBar** (this repo) | See every PS5 / Xbox / Switch controller's battery in the menu bar, with multi-controller color tags, nicknames, one-click Identify, and a < 20% alert |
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
