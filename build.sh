#!/bin/bash
# Build ElectronAnglePatch.app from the SwiftPM executable.
# Usage: ./build.sh                    # build .app, leave in project dir
#        ./build.sh --install          # also copy to /Applications and launch

set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/module-cache}"

echo "▸ swift build -c release -j 1 …"
swift build -c release -j 1

BIN=".build/release/ElectronAnglePatch"
APP="ElectronAnglePatch.app"

[[ -x "$BIN" ]] || { echo "✗ Build did not produce $BIN"; exit 1; }

echo "▸ Wrapping into $APP …"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ElectronAnglePatch"

echo "▸ Rendering app icon …"
swift scripts/render_app_icon.swift "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                <string>Electron Angle Patch</string>
    <key>CFBundleDisplayName</key>         <string>Electron Angle Patch</string>
    <key>CFBundleIdentifier</key>          <string>org.bluevisor.electron-angle-patch</string>
    <key>CFBundleExecutable</key>          <string>ElectronAnglePatch</string>
    <key>CFBundleIconFile</key>            <string>AppIcon</string>
    <key>CFBundleVersion</key>             <string>1</string>
    <key>CFBundleShortVersionString</key>  <string>0.1</string>
    <key>CFBundlePackageType</key>         <string>APPL</string>
    <key>LSMinimumSystemVersion</key>      <string>14.0</string>
    <key>LSUIElement</key>                 <true/>
    <key>NSHumanReadableCopyright</key>    <string>Copyright © 2026 bluevisor</string>
</dict>
</plist>
EOF

echo "▸ Ad-hoc signing …"
codesign --force --deep --sign - "$APP" >/dev/null

if [[ "${1:-}" == "--install" ]]; then
    echo "▸ Installing to /Applications …"
    pkill -x ElectronAnglePatch 2>/dev/null || true
    rm -rf "/Applications/$APP"
    cp -R "$APP" "/Applications/"
    open "/Applications/$APP"
    echo "✓ Installed and launched /Applications/$APP"
else
    echo "✓ Built $PWD/$APP"
    echo "  Launch:   open $PWD/$APP"
    echo "  Install:  ./build.sh --install"
fi
