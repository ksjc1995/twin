#!/bin/bash
# Builds build/Twin.app with swiftc only (no Xcode project, no packages).
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Twin.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos13.3" \
  -framework AppKit -framework WebKit \
  Sources/*.swift -o "$APP/Contents/MacOS/Twin"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/"  # drawn by make-icon.swift
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
