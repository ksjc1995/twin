#!/bin/bash
# Builds build/Twin.app with swiftc only (no Xcode project, no packages), for this Mac's processor.
# TWIN_ARCHS="arm64 x86_64" ./build.sh builds it for Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Twin.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
PROGRAMS=()
for ARCH in ${TWIN_ARCHS:-$(uname -m)}; do
  swiftc -O -parse-as-library -target "$ARCH-apple-macos13.3" \
    -framework AppKit -framework WebKit \
    Sources/*.swift -o "build/Twin-$ARCH"
  PROGRAMS+=("build/Twin-$ARCH")
done
lipo -create "${PROGRAMS[@]}" -output "$APP/Contents/MacOS/Twin"
rm -f "${PROGRAMS[@]}"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/"  # drawn by make-icon.swift
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
