#!/bin/sh
# Builds Faceplate.app into build/ from the SwiftPM release binary.
# macOS asks for system audio permission per signed app bundle, so the app must be a signed bundle.
# Usage: scripts/bundle.sh [--open]. VERSION=v0.2.0 stamps that version; CI passes the release tag.
# SIGN_IDENTITY names a certificate to sign with (CI uses scripts/mac-signing.sh's). Without one the signature is ad hoc,
# which macOS ties to this exact build, so it asks for audio permission again after each rebuild.
set -eu
VERSION=${VERSION:-0.0.0}
VERSION=${VERSION#v}
SIGN_IDENTITY=${SIGN_IDENTITY:--}

cd "$(dirname "$0")/.."
swift build -c release --product Faceplate

APP=build/Faceplate.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Faceplate "$APP/Contents/MacOS/Faceplate"
cp docs/brand/Faceplate.icns "$APP/Contents/Resources/Faceplate.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.faceplate.Faceplate</string>
    <key>CFBundleName</key><string>Faceplate</string>
    <key>CFBundleExecutable</key><string>Faceplate</string>
    <key>CFBundleIconFile</key><string>Faceplate</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAudioCaptureUsageDescription</key>
    <string>Faceplate listens to the audio your Mac plays so it can draw the spectrum display. Nothing is recorded or saved.</string>
</dict>
</plist>
EOF

codesign --force --sign "$SIGN_IDENTITY" "$APP"
echo "Built $APP"

if [ "${1:-}" = "--open" ]; then
    pkill -x Faceplate 2>/dev/null && while pgrep -x Faceplate >/dev/null; do sleep 0.1; done || true
    open "$APP"
fi
