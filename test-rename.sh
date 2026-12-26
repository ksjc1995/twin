#!/bin/bash
# E2E check for renaming a desktop copy, through Twin's own code (`Twin --rename-copy`).
# It uses a throwaway app ("TwinRenameFixture") and removes it at the end. It touches no real copy.
#
# Ways a rename can fail, each with a check below:
#   1. The copy loses its login: the data folder moves, changes or is not used after the rename.
#   2. The renamed launcher does not open, or Finder still shows the old name.
#   3. Twin loses track of a copy that runs during the rename.
#   4. The old launcher stays behind as a second copy.
#   5. The bundle id changes, so another app that opens the copy by its id cannot find it.
#   6. The new name overwrites another app or copy.
#   7. An empty or illegal name is accepted, or a refused rename still changes something.
#   8. A change of upper/lower case only is refused as "name taken".
#   9. A new copy reuses the renamed copy's data, or making the same copy again undoes the rename.
# Artifact: build/rename-test/report.json (exit code 0 = pass).
set -uo pipefail
cd "$(dirname "$0")"
./build.sh >/dev/null 2>&1 || { echo "build failed"; exit 1; }
TWIN=build/Twin.app/Contents/MacOS/Twin
OUT="$PWD/build/rename-test"
FIXTURE=TwinRenameFixture
APP="$OUT/$FIXTURE.app"
EXECUTABLE="$APP/Contents/MacOS/$FIXTURE"
APPS="$HOME/Applications"
CLONES="$HOME/Library/Application Support/Twin Clones"
DATA="$CLONES/$FIXTURE 2"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

fixture_pids() { ps -axww -o pid=,command= | awk -v exe="$EXECUTABLE" '{pid=$1; $1=""; sub(/^ /,""); if (index($0, exe) == 1) print pid}'; }
cleanup() {
  for PID in $(fixture_pids); do kill "$PID" 2>/dev/null; done
  for LAUNCHER in "$APPS/$FIXTURE"*.app; do
    [ -d "$LAUNCHER" ] && { "$LSREGISTER" -u "$LAUNCHER" 2>/dev/null; rm -rf "$LAUNCHER"; }
  done
  rm -rf "$CLONES/$FIXTURE"*
  "$LSREGISTER" -u "$APP" 2>/dev/null
  rm -rf "$APP"
}
cleanup
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS"
trap cleanup EXIT

# The fixture reports which login it found in the home folder that its launcher gave it.
cat > "$OUT/fixture.swift" <<'SWIFT'
import AppKit
if let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] {
    let login = (try? String(contentsOfFile: home + "/login.txt")) ?? "signed out"
    try? login.write(toFile: home + "/seen.txt", atomically: true, encoding: .utf8)
}
NSApplication.shared.run()
SWIFT
swiftc "$OUT/fixture.swift" -o "$EXECUTABLE" || { echo "fixture build failed"; exit 1; }
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.twintest.rename-fixture</string>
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
check() {  # name detail command...: passes when the command succeeds
  local NAME="$1" DETAIL="$2"; shift 2
  if "$@"; then record "$NAME" true "$DETAIL"; else record "$NAME" false "$DETAIL"; fi
}
launchers() { (cd "$APPS" && ls -d "$FIXTURE"*.app 2>/dev/null) | tr '\n' '|'; }
plist() { plutil -extract "$2" raw "$APPS/$1.app/Contents/Info.plist" 2>/dev/null; }
rename() { MESSAGE="$("$TWIN" --rename-copy "$1" "$2" 2>&1)"; CODE=$?; }
refused() {  # check-name new-name: the rename must fail and change nothing
  local BEFORE AFTER; BEFORE="$(launchers)"
  rename "$FIXTURE Work" "$2"; AFTER="$(launchers)"
  check "$1" "exit $CODE: $MESSAGE" test "$CODE" -eq 1 -a "$BEFORE" = "$AFTER"
}

MADE="$("$TWIN" --make-copy "$APP" 2 2>&1)"
check "fixture copy is made" "$MADE" test -d "$APPS/$FIXTURE 2.app"
BUNDLE_ID="$(plist "$FIXTURE 2" CFBundleIdentifier)"
mkdir -p "$DATA/home"; echo "token-$$" > "$DATA/home/login.txt"

# Rename while the copy runs.
open "$APPS/$FIXTURE 2.app"
for _ in $(seq 1 40); do [ -f "$DATA/home/seen.txt" ] && break; sleep 0.25; done
PID="$(fixture_pids)"
rename "$FIXTURE 2" "$FIXTURE Work"
check "rename succeeds while the copy runs" "$MESSAGE" test "$CODE" -eq 0
check "only the new launcher exists" "$(launchers)" test "$(launchers)" = "$FIXTURE Work.app|"
check "Finder name is the new name" "$(plist "$FIXTURE Work" CFBundleDisplayName)" test "$(plist "$FIXTURE Work" CFBundleDisplayName)" = "$FIXTURE Work" -a "$(plist "$FIXTURE Work" CFBundleName)" = "$FIXTURE Work"
check "bundle id is unchanged" "$BUNDLE_ID" test -n "$BUNDLE_ID" -a "$(plist "$FIXTURE Work" CFBundleIdentifier)" = "$BUNDLE_ID"
check "data folder is unchanged" "$DATA" test "$(plist "$FIXTURE Work" TwinDataFolder)" = "$DATA" -a -f "$DATA/home/login.txt"
check "the copy keeps running" "pid $PID" test -n "$PID" -a "$(fixture_pids)" = "$PID"
check "Twin still sees it as running" "$MESSAGE" grep -q "^Running:  true" <<<"$MESSAGE"

# Open the renamed launcher: it must find the same login.
[ -n "$PID" ] && kill $PID; for _ in $(seq 1 20); do [ -z "$(fixture_pids)" ] && break; sleep 0.25; done
rm -f "$DATA/home/seen.txt"
open "$APPS/$FIXTURE Work.app"
for _ in $(seq 1 40); do [ -f "$DATA/home/seen.txt" ] && break; sleep 0.25; done
check "the renamed copy opens with the same login" "$(cat "$DATA/home/seen.txt" 2>/dev/null)" test "$(cat "$DATA/home/seen.txt" 2>/dev/null)" = "token-$$"

# Names that Twin must refuse.
mkdir -p "$APPS/$FIXTURE Other.app/Contents"; echo keep > "$APPS/$FIXTURE Other.app/Contents/marker"
refused "a taken name is refused" "$FIXTURE Other"
check "the other app is untouched" "marker" test "$(cat "$APPS/$FIXTURE Other.app/Contents/marker" 2>/dev/null)" = keep
refused "an empty name is refused" "   "
refused "a name with / is refused" "$FIXTURE a/b"
refused "a name with : is refused" "$FIXTURE a:b"
refused "a hidden name is refused" ".$FIXTURE"
refused "a name that is too long is refused" "$FIXTURE $(printf 'x%.0s' $(seq 1 260))"

rename "$FIXTURE Work" "$FIXTURE WORK"
check "a case-only rename works" "exit $CODE: $(launchers)" test "$CODE" -eq 0 -a "$(launchers)" = "$FIXTURE Other.app|$FIXTURE WORK.app|"

# Copies made after the rename.
MADE="$("$TWIN" --make-copy "$APP" 2>&1)"
check "a new copy gets its own data" "$MADE" test "$(plist "$FIXTURE 3" TwinDataFolder)" = "$CLONES/$FIXTURE 3"
MADE="$("$TWIN" --make-copy "$APP" 2 2>&1)"
check "making the same copy again keeps its new name" "$(launchers)" test ! -e "$APPS/$FIXTURE 2.app" -a "$(plist "$FIXTURE WORK" TwinDataFolder)" = "$DATA"
rename "$FIXTURE 3" "$FIXTURE 4"
MADE="$("$TWIN" --make-copy "$APP" 4 2>&1)"; CODE=$?
check "making a copy never replaces another copy's launcher" "exit $CODE: $MADE" test "$CODE" -eq 1 -a "$(plist "$FIXTURE 4" TwinDataFolder)" = "$CLONES/$FIXTURE 3"

printf '{\n  "pass": %s,\n  "date": "%s",\n  "checks": [%s\n  ]\n}\n' "$ALL_PASS" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CHECKS" > "$OUT/report.json"
cat "$OUT/report.json"
$ALL_PASS && echo "RENAME TEST PASS" || { echo "RENAME TEST FAIL"; exit 1; }
