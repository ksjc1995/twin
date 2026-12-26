#!/bin/bash
# E2E check: a click opens only the app that was clicked. The throwaway app ("TwinOpenFixture") and the
# throwaway home folder are removed at the end. No real copy is visible to it.
#
# Ways an open can go wrong, each with a check below:
#   1. Opening a copy also starts the normal app, or another copy.
#   2. The copy does not start, or starts without its own data folder.
#   3. Opening a copy while other copies or the normal app run brings one of them forward and starts nothing.
#   4. Opening a copy stops or restarts an app that already runs.
#   5. The normal app's row in Twin brings a copy forward and does not start the normal app.
#   6. A copy made by an older Twin keeps the launcher that starts the normal app first.
#   7. An app runs a newer version of itself from a Library folder (Discord). Twin does not see that it runs,
#      and starts it again.
# Artifact: build/open-test/report.json (exit code 0 = pass).
set -uo pipefail
cd "$(dirname "$0")"
./build.sh >/dev/null 2>&1 || { echo "build failed"; exit 1; }
TWIN="$PWD/build/Twin.app/Contents/MacOS/Twin"
OUT="$PWD/build/open-test"
FIXTURE=TwinOpenFixture
APP="$OUT/$FIXTURE.app"
EXECUTABLE="$APP/Contents/MacOS/$FIXTURE"
TEST_HOME="$OUT/home"
APPS="$TEST_HOME/Applications"
STARTS="$OUT/starts.txt"  # the fixture adds one line for each start: "normal", or the copy's name
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

fixture_pids() { ps -axww -o pid=,command= | awk -v exe="$EXECUTABLE" '{pid=$1; $1=""; sub(/^ /,""); if (index($0, exe) == 1) print pid}'; }
quit_all() {
  for PID in $(fixture_pids); do kill "$PID" 2>/dev/null; done
  for _ in $(seq 1 20); do [ -z "$(fixture_pids)" ] && break; sleep 0.25; done
}
cleanup() {
  quit_all
  for LAUNCHER in "$APPS/$FIXTURE"*.app "$APP"; do [ -d "$LAUNCHER" ] && "$LSREGISTER" -u "$LAUNCHER" 2>/dev/null; done
  rm -rf "$TEST_HOME" "$APP"
}
cleanup
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS" "$APPS"
trap cleanup EXIT
twin() { CFFIXED_USER_HOME="$TEST_HOME" HOME="$TEST_HOME" "$TWIN" "$@"; }

cat > "$OUT/fixture.swift" <<'SWIFT'
import AppKit
let folder = Bundle.main.bundleURL.deletingLastPathComponent()
let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? ""
let copy = home.components(separatedBy: "/Twin Clones/").dropFirst().first?.components(separatedBy: "/").first
let log = FileHandle(forWritingAtPath: folder.appendingPathComponent("starts.txt").path)!
log.seekToEndOfFile()
log.write("\(copy ?? "normal")\n".data(using: .utf8)!)
NSApplication.shared.run()
SWIFT
swiftc "$OUT/fixture.swift" -o "$EXECUTABLE" || { echo "fixture build failed"; exit 1; }
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.twintest.open-fixture</string>
<key>CFBundleExecutable</key><string>$FIXTURE</string>
<key>CFBundleName</key><string>$FIXTURE</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST

ALL_PASS=true
CHECKS=""
record() {  # name pass detail
  [ "$2" = true ] || ALL_PASS=false
  CHECKS+="${CHECKS:+,}
    {\"check\": \"$1\", \"pass\": $2, \"detail\": \"$(echo "$3" | tr '\n"' " '")\"}"
}
# Runs an open. Passes when exactly the expected app starts and every app that ran before still runs.
opens_only() {  # check-name expected-start command...
  local NAME="$1" EXPECTED="$2" BEFORE STARTED KEPT=true; shift 2
  BEFORE="$(fixture_pids)"
  : > "$STARTS"
  "$@" >/dev/null 2>&1
  for _ in $(seq 1 60); do grep -qxF "$EXPECTED" "$STARTS" && break; sleep 0.25; done
  sleep 2  # time for an unwanted second app
  STARTED="$(tr '\n' '|' < "$STARTS")"
  for PID in $BEFORE; do fixture_pids | grep -qx "$PID" || KEPT=false; done
  record "$NAME" "$([ "$STARTED" = "$EXPECTED|" ] && $KEPT && echo true || echo false)" "started: ${STARTED:-nothing}, earlier apps still run: $KEPT"
}

for NUMBER in 2 3; do MADE="$(twin --make-copy "$APP" $NUMBER 2>&1)" || record "copy $NUMBER is made" false "$MADE"; done

opens_only "a copy opens alone" "$FIXTURE 2" open "$APPS/$FIXTURE 2.app"
opens_only "a second copy opens alone" "$FIXTURE 3" open "$APPS/$FIXTURE 3.app"
opens_only "the normal app opens while only copies run" normal twin --open-original "$APP"
COPY_2="$(ps -axwwE -o pid=,command= | grep -F "$EXECUTABLE" | grep -F "Twin Clones/$FIXTURE 2/" | awk '{print $1; exit}')"
kill "$COPY_2"; sleep 1
opens_only "a copy opens while the normal app runs" "$FIXTURE 2" open "$APPS/$FIXTURE 2.app"

# A launcher from an older Twin started the normal app first. The next start of Twin replaces it.
quit_all
LAUNCH="$APPS/$FIXTURE 3.app/Contents/MacOS/launch"
CURRENT="$(cat "$LAUNCH")"
{ echo '#!/bin/sh'; echo "open -g -a '$APP'; sleep 1"; tail -n +2 <<<"$CURRENT"; } > "$LAUNCH"
UPDATED="$(twin --update-launchers 2>&1)"
record "Twin updates an older launcher" "$([ "$(cat "$LAUNCH")" = "$CURRENT" ] && echo true || echo false)" "$UPDATED"
opens_only "an updated copy opens alone" "$FIXTURE 3" open "$APPS/$FIXTURE 3.app"

# Discord downloads itself into its Library folder and runs from there.
quit_all
own_version() {  # home folder of the running app → starts the version in its Library folder
  local VERSION="$1/Library/Application Support/$FIXTURE/app-2"
  mkdir -p "$VERSION"; cp -R "$APP" "$VERSION/"; : > "$VERSION/starts.txt"
  "$VERSION/$FIXTURE.app/Contents/MacOS/$FIXTURE" >/dev/null 2>&1 &
  OWN_PIDS+=" $!"; sleep 1
}
OWN_PIDS=""
CFFIXED_USER_HOME="$TEST_HOME/Library/Application Support/Twin Clones/$FIXTURE 2/home" \
  own_version "$TEST_HOME/Library/Application Support/Twin Clones/$FIXTURE 2/home"
SEEN="$(twin --rename-copy "$FIXTURE 2" "$FIXTURE Two" 2>&1)"
record "Twin sees a copy that runs its own newer version" "$(grep -q '^Running:  true' <<<"$SEEN" && echo true || echo false)" "$SEEN"
SEEN="$(twin --rename-copy "$FIXTURE 3" "$FIXTURE Three" 2>&1)"
record "another copy is not seen as running" "$(grep -q '^Running:  false' <<<"$SEEN" && echo true || echo false)" "$SEEN"
own_version "$TEST_HOME"
: > "$STARTS"
twin --open-original "$APP" >/dev/null 2>&1; sleep 2
record "Twin does not start a normal app that runs its own newer version" "$([ ! -s "$STARTS" ] && echo true || echo false)" "started: $(tr '\n' '|' < "$STARTS")"
kill $OWN_PIDS 2>/dev/null

printf '{\n  "pass": %s,\n  "date": "%s",\n  "checks": [%s\n  ]\n}\n' "$ALL_PASS" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CHECKS" > "$OUT/report.json"
cat "$OUT/report.json"
$ALL_PASS && echo "OPEN TEST PASS" || { echo "OPEN TEST FAIL"; exit 1; }
