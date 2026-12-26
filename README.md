<div align="center">
  <img src="docs/assets/hero-banner.svg" width="100%" alt="LookCraft — macOS 20-20-20 screen break & wellness companion" />

  <br /><br />

  <p>
    <a href="https://github.com/PATHAPHON/Lookcraft/releases/latest/download/LookCraft-0.1.0.dmg">
      <img src="https://img.shields.io/badge/Download-macOS%20.dmg%20(v0.1.0)-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download macOS DMG" />
    </a>
    <a href="#getting-started">
      <img src="https://img.shields.io/badge/Core-Rust%20FFI-18181B?style=for-the-badge&logo=rust&logoColor=white" alt="Rust Core" />
    </a>
    <a href="#build--install-on-macos">
      <img src="https://img.shields.io/badge/macOS-SwiftUI%20%2B%20AppKit-27272A?style=for-the-badge&logo=apple&logoColor=white" alt="macOS SwiftUI" />
    </a>
    <a href="#features">
      <img src="https://img.shields.io/badge/Rule-20--20--20%20Eye%20Care-27272A?style=for-the-badge" alt="20-20-20 Rule" />
    </a>
  </p>

  <p>
    <strong>LookCraft</strong> is a macOS screen break &amp; eye-care reminder app built around the <strong>20-20-20 rule</strong>, combining a Rust core engine (<code>lookcraft_core</code>) with a native <strong>macOS</strong> host (SwiftUI + AppKit).
  </p>
</div>

---

## Download

- **macOS (Prebuilt `.dmg`)**: [**Download LookCraft-0.1.0.dmg**](https://github.com/PATHAPHON/Lookcraft/releases/latest/download/LookCraft-0.1.0.dmg) — Open the `.dmg` and drag `LookCraft.app` to `Applications`.
  - **First launch on macOS (ad-hoc signed)**: If macOS Gatekeeper blocks the app on first launch, either **Right-click → Open** (or allow via **System Settings → Privacy & Security → Open Anyway**), or run:
    ```bash
    xattr -cr /Applications/LookCraft.app
    ```
- All releases: [GitHub Releases](https://github.com/PATHAPHON/Lookcraft/releases)

## Break Lifecycle

<div align="center">
  <img src="docs/assets/cycle-showcase.svg" width="100%" alt="LookCraft Break Cycle: Pre-Break Nudge, Frosted Break Overlay, Wellness & Ripple" />
</div>

## Features

- **Work / Break Cycle & Long Breaks**: Configurable work intervals, short break durations, and automatic long breaks after a configurable number of cycles.
- **Pre-Break Nudge**: Optional countdown HUD before a break begins so you can wrap up or postpone in advance.
- **Customizable Break Screen**:
  - **Modes**: `Frosted` blur overlay or `Screen` backdrop.
  - **Layouts**: `Fullscreen` or `SplitScreen`.
  - Custom headline, subtext, progress bar, and custom image/video backdrops.
- **Enforcement Levels**:
  - `Casual`: Skip breaks immediately whenever needed.
  - `Balanced`: Wait a configurable delay (default 5s) before skipping.
  - `Hardcore`: Breaks cannot be skipped until finished.
  - Daily snooze limits and configurable double-`Escape` action (`Snooze for 5 minutes` or `Skip break`).
- **Smart Pause**: Automatically pauses timers when the system is idle or during active meetings/calls.
- **Office Hours**: Restrict break scheduling to active working hours and selected days of the week.
- **Wellness Reminders**: Built-in Blink and Posture reminders, plus up to 5 custom reminders with configurable intervals, HUD sizes, sounds, and optional screen ripple alerts.
- **Menu Bar / System Tray**: Live countdown timer in the menu bar/tray with quick actions to start a break, pause temporarily, or open settings.

## Architecture

| Component | Path | Description |
| --- | --- | --- |
| **Shared Core** | [`app/core`](app/core) | Rust static library (`lookcraft_core`) exposing a C FFI (`include/lookcraft_core.h`) for the break timer state machine, config persistence, and usage stats. |
| **macOS Host** | [`app/macos-swift`](app/macos-swift) | Native SwiftUI + AppKit menu bar app with frosted vibrancy overlays, `ScreenCaptureKit` / `UserNotifications`, and LaunchAgent login support. |
| **Legacy Rust/egui Prototype** | [`app/src`](app/src) | Earlier Rust + `eframe`/`egui` desktop implementation (`app/Cargo.toml`). |

## Repository Structure

```text
Lookcraft/
├── app/
│   ├── assets/          # App icon and menu bar icon
│   ├── core/            # Rust core engine + C FFI header
│   ├── macos-swift/     # SwiftUI macOS host
│   ├── src/             # Rust/egui prototype
│   ├── Cargo.toml       # Prototype Cargo manifest
│   ├── MECHANICS.md     # Extracted break/wellness timing notes
│   └── mechanics.json   # Timing parameters
├── docs/
│   └── assets/          # README squircle logo and animated SVG visuals
└── scripts/
    └── bundle_macos.sh  # Build core + compile SwiftUI host into LookCraft.app
```

## Getting Started

### Prerequisites

- **Rust & Cargo** (`rustup`)
- **macOS build**: macOS 12+ (Swift compiler `swiftc`, Xcode Command Line Tools, Python 3 with Pillow for icon generation in `bundle_macos.sh`)

### Build & Install on macOS

Build `lookcraft_core`, compile the SwiftUI macOS host, package `dist/LookCraft.app`, ad-hoc codesign it, and install to `/Applications/LookCraft.app`:

```bash
./scripts/bundle_macos.sh
```

## Configuration

Application configuration is persisted as JSON (`config.json`) at `~/Library/Application Support/LookCraft/config.json`.

---

<div align="center">
  <img src="docs/assets/logo-squircle.png" width="48" alt="LookCraft Logo" />
  <br />
  <sub>Built with Rust &amp; Swift for healthier eyes.</sub>
</div>
