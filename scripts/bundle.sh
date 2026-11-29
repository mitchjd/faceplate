#!/bin/sh
# Builds NeonDeck.app into build/ from the SwiftPM release binary.
# macOS asks for system audio permission per signed app bundle, so the app must be a signed bundle.
# Usage: scripts/bundle.sh [--open]
set -eu

cd "$(dirname "$0")/.."
swift build -c release --product NeonDeck

APP=build/NeonDeck.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/NeonDeck "$APP/Contents/MacOS/NeonDeck"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.neondeck.NeonDeck</string>
    <key>CFBundleName</key><string>NeonDeck</string>
    <key>CFBundleExecutable</key><string>NeonDeck</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAudioCaptureUsageDescription</key>
    <string>NeonDeck listens to the audio your Mac plays so it can draw the spectrum display. Nothing is recorded or saved.</string>
</dict>
</plist>
EOF

codesign --force --sign - "$APP"
echo "Built $APP"

if [ "${1:-}" = "--open" ]; then
    pkill -x NeonDeck 2>/dev/null && while pgrep -x NeonDeck >/dev/null; do sleep 0.1; done || true
    open "$APP"
fi
