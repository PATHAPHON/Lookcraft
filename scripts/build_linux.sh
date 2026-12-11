#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CORE_DIR="$ROOT_DIR/app/core"
LINUX_SWIFT_DIR="$ROOT_DIR/app/linux-swift"
OUT_DIR="$ROOT_DIR/dist/linux"

echo "==> Building lookcraft_core (release staticlib)..."
(cd "$CORE_DIR" && cargo build --release)

echo "==> Building LookCraftLinux (SwiftPM release)..."
(cd "$LINUX_SWIFT_DIR" && swift build -c release)

mkdir -p "$OUT_DIR"
BIN_PATH="$(cd "$LINUX_SWIFT_DIR" && swift build -c release --show-bin-path)/lookcraft"
cp "$BIN_PATH" "$OUT_DIR/lookcraft"
chmod +x "$OUT_DIR/lookcraft"

echo "==> Built Linux binary at $OUT_DIR/lookcraft"
