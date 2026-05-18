#!/bin/bash
# Compiles MouseSpotlight.swift and packages it as MouseSpotlight.app
# so macOS requests Accessibility permission for the app, not Terminal.

set -euo pipefail

BINARY="MouseSpotlight"
SOURCE="MouseSpotlight.swift"
APP="MouseSpotlight.app"
MACOS_DIR="$APP/Contents/MacOS"

echo "Compiling $SOURCE..."
swiftc -O -o "$BINARY" "$SOURCE" -framework Cocoa

echo "Assembling $APP..."
rm -rf "$APP"
mkdir -p "$MACOS_DIR"
cp "$BINARY" "$MACOS_DIR/"
cp Info.plist "$APP/Contents/"

echo ""
echo "✓ Built $APP"
echo ""
echo "Launch:  open $APP"
echo ""
echo "On first launch macOS will ask for Accessibility permission for"
echo "MouseSpotlight (not Terminal). Grant it in:"
echo "  System Settings → Privacy & Security → Accessibility"
echo "Then run  open $APP  again."
