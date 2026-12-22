#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

echo "Running safety tests..."
swift test

echo "Building Banish..."
# ARCHS="arm64 x86_64" makes a universal binary (needs full Xcode).
ARCH_FLAGS=()
for arch in ${ARCHS:-}; do ARCH_FLAGS+=(--arch "$arch"); done

swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}

BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"
APP="dist/Banish.app"
if [ -n "${ARCHS:-}" ]; then lipo "$BIN/Banish" -verify_arch $ARCHS; fi

mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
mkdir -p ".build/Banish.iconset"

cp "$BIN/Banish" "$APP/Contents/MacOS/Banish"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# VERSION=0.2.0 overrides the number in Info.plist (the release workflow sets it from the tag).
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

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
echo "Built $(pwd)/$APP (ad-hoc signed, not notarized)."
