#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

echo "Running safety tests..."
swift test

echo "Building Banish..."
swift build -c release

BIN="$(swift build -c release --show-bin-path)"
APP="dist/Banish.app"

mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
mkdir -p ".build/Banish.iconset"

cp "$BIN/Banish" "$APP/Contents/MacOS/Banish"
cp Resources/Info.plist "$APP/Contents/Info.plist"

echo "Generating app icon..."
swift Scripts/icon.swift ".build/Banish.iconset"

iconutil -c icns \
    ".build/Banish.iconset" \
    -o "$APP/Contents/Resources/AppIcon.icns"

echo "Ad-hoc signing local development build..."

codesign \
    --force \
    --sign - \
    "$APP"

codesign --verify --strict --verbose=2 "$APP"

echo ""
echo "Banish development bundle:"
echo "$(pwd)/$APP"
echo ""
echo "Open it with:"
echo "open dist/Banish.app"
