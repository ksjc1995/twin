#!/bin/bash
# Builds Twin for Apple silicon and Intel and packs it into build/Twin.dmg (drag Twin into Applications).
set -euo pipefail
cd "$(dirname "$0")"
TWIN_ARCHS="arm64 x86_64" ./build.sh
STAGE=build/dmg
rm -rf "$STAGE" build/Twin.dmg
mkdir -p "$STAGE"
cp -R build/Twin.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname Twin -srcfolder "$STAGE" -ov -format UDZO build/Twin.dmg >/dev/null
rm -rf "$STAGE"
echo "Packed build/Twin.dmg"
