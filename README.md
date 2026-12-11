# LookCraft

LookCraft is a cross-platform screen break & eye-care reminder app built around the 20-20-20 rule, combining a shared Rust core engine (`lookcraft_core`) with native desktop hosts for **macOS** (SwiftUI + AppKit) and **Linux** (Swift + GTK4 / Wayland layer-shell / X11).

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
| **Linux Host** | [`app/linux-swift`](app/linux-swift) | SwiftPM GTK4 application supporting Wayland overlays (`gtk4-layer-shell`) and X11 idle detection (`libXss`). |
| **Legacy Rust/egui Prototype** | [`app/src`](app/src) | Earlier Rust + `eframe`/`egui` desktop implementation (`app/Cargo.toml`). |

## Repository Structure

```text
Lookcraft/
├── app/
│   ├── assets/          # App icon and menu bar icon
│   ├── core/            # Rust core engine + C FFI header
│   ├── linux-swift/     # SwiftPM GTK4 Linux host
│   ├── macos-swift/     # SwiftUI macOS host
│   ├── src/             # Rust/egui prototype
│   ├── Cargo.toml       # Prototype Cargo manifest
│   ├── MECHANICS.md     # Extracted break/wellness timing notes
│   └── mechanics.json   # Timing parameters
├── scripts/
│   ├── bundle_macos.sh  # Build core + compile SwiftUI host into LookCraft.app
│   └── build_linux.sh   # Build core + compile SwiftPM Linux binary
└── Dockerfile           # Ubuntu 24.04 (swift:6.0-noble) Linux build & smoke-test image
```

## Getting Started

### Prerequisites

- **Rust & Cargo** (`rustup`)
- **macOS build**: macOS 12+ (Swift compiler `swiftc`, Xcode Command Line Tools, Python 3 with Pillow for icon generation in `bundle_macos.sh`)
- **Linux build**: Swift 6.0+, `libgtk-4-dev`, `libwayland-dev`, `wayland-protocols`, `libx11-dev`, `libxss-dev`, `pkg-config`, and `gtk4-layer-shell`

### Build & Install on macOS

Build `lookcraft_core`, compile the SwiftUI macOS host, package `dist/LookCraft.app`, ad-hoc codesign it, and install to `/Applications/LookCraft.app`:

```bash
./scripts/bundle_macos.sh
```

### Build on Linux

```bash
./scripts/build_linux.sh
./dist/linux/lookcraft --smoke-test
```

### Build & Smoke-Test Linux via Docker

```bash
docker build -t lookcraft-linux .
```

## Configuration

Application configuration is persisted as JSON (`config.json`) in the platform's application support directory (e.g., `~/Library/Application Support/LookCraft/config.json` on macOS).
