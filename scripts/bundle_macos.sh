#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/app"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/LookCraft.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
BUILD_TMP="$(mktemp -d)"

cleanup() {
  rm -rf "$BUILD_TMP"
}
trap cleanup EXIT

CORE_DIR="$APP_DIR/core"
SWIFT_DIR="$APP_DIR/macos-swift"

echo "==> Building lookcraft_core (release staticlib)..."
(cd "$CORE_DIR" && cargo build --release)

CORE_LIB="$CORE_DIR/target/release/liblookcraft_core.a"
CORE_HEADER="$CORE_DIR/include/lookcraft_core.h"
if [[ ! -f "$CORE_LIB" ]]; then
  echo "Error: core staticlib not found at $CORE_LIB" >&2
  exit 1
fi

echo "==> Compiling SwiftUI macOS host..."
BINARY_PATH="$BUILD_TMP/lookcraft"
SDK_FLAGS=()
if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  SDK_FLAGS=(-sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk)
fi

swiftc -O \
  "${SDK_FLAGS[@]}" \
  -parse-as-library \
  -import-objc-header "$CORE_HEADER" \
  "$SWIFT_DIR/SystemServices.swift" \
  "$SWIFT_DIR/CoreBridge.swift" \
  "$SWIFT_DIR/GlassButton.swift" \
  "$SWIFT_DIR/ScreenRippleView.swift" \
  "$SWIFT_DIR/WellnessReminderHUDView.swift" \
  "$SWIFT_DIR/PreBreakNudgeView.swift" \
  "$SWIFT_DIR/BreakOverlayView.swift" \
  "$SWIFT_DIR/SettingsView.swift" \
  "$SWIFT_DIR/MenuBarPopoverView.swift" \
  "$SWIFT_DIR/LookCraftApp.swift" \
  -L "$CORE_DIR/target/release" \
  -llookcraft_core \
  -framework Cocoa \
  -framework SwiftUI \
  -framework UserNotifications \
  -framework ServiceManagement \
  -framework CoreGraphics \
  -framework CoreImage \
  -framework ImageIO \
  -framework AVFoundation \
  -framework ScreenCaptureKit \
  -framework ApplicationServices \
  -o "$BINARY_PATH"

echo "==> Generating 1024x1024 LookCraft icon from app_logo.jpg..."
LOGO_SRC="$APP_DIR/assets/app_logo.jpg"
MENUBAR_ICON_SRC="$APP_DIR/assets/menubar_icon.png"
ICON_1024="$BUILD_TMP/icon_1024.png"
ICONSET_DIR="$BUILD_TMP/AppIcon.iconset"
ICNS_PATH="$BUILD_TMP/AppIcon.icns"

python3 - "$LOGO_SRC" "$ICON_1024" <<'PYEOF'
import math
import sys
from PIL import Image, ImageChops

src_path, out_path = sys.argv[1], sys.argv[2]
size = 1024
half = size / 2.0
corner = 224.0
pad = 64.0
inner_half = half - pad

img = Image.open(src_path).convert("RGBA")
if img.size != (size, size):
    img = img.resize((size, size), Image.Resampling.LANCZOS)

# Build a smooth anti-aliased macOS squircle-like rounded rect alpha mask
mask = Image.new("L", (size, size), 0)
pixels = mask.load()

for y in range(size):
    ny = abs(y - half + 0.5)
    qy = ny - inner_half + corner
    for x in range(size):
        nx = abs(x - half + 0.5)
        qx = nx - inner_half + corner
        d = math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - corner
        if d <= -1.5:
            pixels[x, y] = 255
        elif d < 1.5:
            t = (d + 1.5) / 3.0
            alpha = 1.0 - (t * t * (3.0 - 2.0 * t))
            pixels[x, y] = int(round(alpha * 255.0))

r, g, b, a = img.split()
img.putalpha(ImageChops.multiply(a, mask))
img.save(out_path, format="PNG")
PYEOF

mkdir -p "$ICONSET_DIR"
sips -z 16 16     "$ICON_1024" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32     "$ICON_1024" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32     "$ICON_1024" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64     "$ICON_1024" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128   "$ICON_1024" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256   "$ICON_1024" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$ICON_1024" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512   "$ICON_1024" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$ICON_1024" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
cp "$ICON_1024" "$ICONSET_DIR/icon_512x512@2x.png"

iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BINARY_PATH" "$MACOS_DIR/lookcraft"
chmod +x "$MACOS_DIR/lookcraft"
cp "$ICNS_PATH" "$RESOURCES_DIR/AppIcon.icns"
cp "$MENUBAR_ICON_SRC" "$RESOURCES_DIR/menubar_icon.png"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>LookCraft</string>
    <key>CFBundleExecutable</key>
    <string>lookcraft</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lookcraft.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LookCraft</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Ad-hoc codesigning $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Installing to /Applications/LookCraft.app..."
rm -rf /Applications/LookCraft.app
cp -R "$APP_BUNDLE" /Applications/LookCraft.app
codesign --verify --deep --strict /Applications/LookCraft.app

echo "==> Done! Installed /Applications/LookCraft.app"
