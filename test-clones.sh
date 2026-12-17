#!/bin/bash
# E2E check for desktop copies, made through Twin's own code (`Twin --make-copy`).
#   ./test-clones.sh                      # ChatGPT, Claude, VLC, and Keynote (must be refused)
#   ./test-clones.sh /Applications/X.app '!/Applications/Y.app'   # '!' = Twin must refuse to copy it
# For each app: make copy 2, open it, check that it runs next to the normal app with its own data
# and environment, save a screenshot of its window, check that Twin opens the normal app while the
# copy runs (`Twin --open-original`), then quit only what the test started.
# Artifacts: build/clone-test/report.json and build/clone-test/<name>.png (exit code 0 = pass).
set -uo pipefail
cd "$(dirname "$0")"
./build.sh >/dev/null 2>&1 || { echo "build failed"; exit 1; }
TWIN=build/Twin.app/Contents/MacOS/Twin
OUT="$PWD/build/clone-test"
rm -rf "$OUT"; mkdir -p "$OUT"
[ $# -gt 0 ] || set -- /Applications/ChatGPT.app /Applications/Claude.app /Applications/VLC.app '!/Applications/Keynote.app'

WINDOW_TOOL="$OUT/window-of-pid.swift"
cat > "$WINDOW_TOOL" <<'EOF'
import CoreGraphics
// Prints the id of the largest normal window of a process (any Space).
let pid = Int(CommandLine.arguments[1])!
let windows = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
let area: ([String: Any]) -> Double = { w in
    let b = w["kCGWindowBounds"] as? [String: Double] ?? [:]
    return (b["Width"] ?? 0) * (b["Height"] ?? 0)
}
if let best = windows.filter({ ($0["kCGWindowOwnerPID"] as? Int) == pid && ($0["kCGWindowLayer"] as? Int) == 0 }).max(by: { area($0) < area($1) }) {
    print(best["kCGWindowNumber"]!)
}
EOF

# Same rules as Twin (DesktopCopies.refresh), on command lines followed by the environment:
# a copy is the original executable with its copy folder in its arguments or environment;
# the normal app is the original executable with no Twin copy folder at all.
COPIES="$HOME/Library/Application Support/Twin Clones"
copy_pid() { ps -axwwE -o pid=,command= | awk -v exe="$1" -v data="$2" '{pid=$1; $1=""; sub(/^ /,""); if (index($0, exe " ") == 1 && index($0, data "/")) { print pid; exit } }'; }
original_pid() { ps -axwwE -o pid=,command= | awk -v exe="$1" -v copies="$COPIES" '{pid=$1; $1=""; sub(/^ /,""); if (index($0, exe) == 1 && (length($0) == length(exe) || substr($0, length(exe) + 1, 1) == " ") && !index($0, copies)) { print pid; exit } }'; }

ALL_PASS=true
CHECKS=""
record() {  # name pass detail
  [ "$2" = true ] || ALL_PASS=false
  CHECKS+="${CHECKS:+,}
    {\"app\": \"$CURRENT\", \"check\": \"$1\", \"pass\": $2, \"detail\": \"$3\"}"
}

for ARG in "$@"; do
  APP="${ARG#!}"
  CURRENT="$(basename "$APP" .app)"
  [ -d "$APP" ] || { record "app installed" false "$APP"; continue; }
  if [ "$ARG" != "$APP" ]; then
    MESSAGE="$("$TWIN" --make-copy "$APP" 2 2>&1)"; CODE=$?
    record "Twin refuses to copy" "$([ $CODE -ne 0 ] && echo true || echo false)" "$(echo "$MESSAGE" | tr '"' "'")"
    continue
  fi

  MADE="$("$TWIN" --make-copy "$APP" 2 2>&1)"; CODE=$?
  record "Twin makes the copy" "$([ $CODE -eq 0 ] && echo true || echo false)" "$(echo "$MADE" | tr '\n' ' ' | tr '"' "'")"
  [ $CODE -eq 0 ] || continue
  LAUNCHER="$(echo "$MADE" | sed -n 's/^Launcher: //p')"
  SCRIPT="$LAUNCHER/Contents/MacOS/launch"
  eval "$(grep -E '^(ORIGINAL|EXECUTABLE|DATA)=' "$SCRIPT")"
  ORIGINAL_BEFORE="$(original_pid "$EXECUTABLE")"
  CLONE_BEFORE="$(copy_pid "$EXECUTABLE" "$DATA")"

  [ -n "$CLONE_BEFORE" ] || open "$LAUNCHER"   # never start a second process on the same data folder
  CLONE_PID=""
  for _ in $(seq 1 60); do CLONE_PID="$(copy_pid "$EXECUTABLE" "$DATA")"; [ -n "$CLONE_PID" ] && break; sleep 0.5; done
  record "copy runs with its own data folder" "$([ -n "$CLONE_PID" ] && echo true || echo false)" "pid ${CLONE_PID:-none}${CLONE_BEFORE:+ (already open)}"
  [ -n "$CLONE_PID" ] || continue
  [ -n "$CLONE_BEFORE" ] || sleep 10

  ORIGINAL_NOW="$(original_pid "$EXECUTABLE")"
  record "normal app runs as a separate process" "$([ -n "$ORIGINAL_NOW" ] && [ "$ORIGINAL_NOW" != "$CLONE_PID" ] && echo true || echo false)" "normal pid ${ORIGINAL_NOW:-none}, copy pid $CLONE_PID"
  # Anything the app made in the copy folder, beyond the folders the launcher makes itself.
  MADE_BY_APP="$(find "$DATA" -mindepth 1 2>/dev/null | grep -vxF -e "$DATA/app" -e "$DATA/home" -e "$DATA/home/Library" \
    -e "$DATA/home/Library/Application Support" -e "$DATA/home/Library/Caches" -e "$DATA/home/Library/Preferences" | wc -l | tr -d ' ')"
  record "copy writes to its own folder" "$([ "$MADE_BY_APP" -gt 0 ] && echo true || echo false)" "$MADE_BY_APP items under $DATA"

  # Every variable the launcher exports must reach the copy's process.
  ENV_LINE="$(ps eww -o command= -p "$CLONE_PID")"
  for VAR in $(grep -E '^export ' "$SCRIPT" | grep -oE '(^| )[A-Z_]+=' | tr -d ' ='); do
    EXPECTED="$(grep -E '^export ' "$SCRIPT" | grep -oE "(^| )$VAR=\"[^\"]*\"" | head -1 | sed -E "s/^ ?$VAR=\"(.*)\"$/\1/" | sed "s|\\\$DATA|$DATA|")"
    record "copy has $VAR" "$([[ "$ENV_LINE" == *" $VAR=$EXPECTED"* ]] && echo true || echo false)" "$VAR=$EXPECTED"
  done

  WINDOW="$(swift "$WINDOW_TOOL" "$CLONE_PID" 2>/dev/null)"
  if [ -n "$WINDOW" ] && screencapture -x -o -l "$WINDOW" "$OUT/$CURRENT 2.png" 2>/dev/null; then
    record "copy window screenshot" true "$OUT/$CURRENT 2.png"
  else
    record "copy window screenshot" false "no window"
  fi

  # The normal app's sidebar row (Twin --open-original). A plain open would bring the copy forward.
  if [ -n "$ORIGINAL_BEFORE" ]; then
    # The user's normal app runs: Twin brings it forward and starts no second one.
    OPENED="$("$TWIN" --open-original "$APP" 2>&1)"; CODE=$?
    AFTER="$(original_pid "$EXECUTABLE")"
    record "Twin shows the running normal app" "$([ $CODE -eq 0 ] && [ "$AFTER" = "$ORIGINAL_BEFORE" ] && echo true || echo false)" \
      "exit $CODE, normal pid $ORIGINAL_BEFORE then ${AFTER:-none}. $(echo "$OPENED" | tr '\n"' " '")"
  elif [ -n "$ORIGINAL_NOW" ]; then
    # The test started the normal app: quit it so that only the copy runs, then Twin opens it.
    kill "$ORIGINAL_NOW" 2>/dev/null
    for _ in $(seq 1 20); do [ -z "$(original_pid "$EXECUTABLE")" ] && break; sleep 0.5; done
    OPENED="$("$TWIN" --open-original "$APP" 2>&1)"; CODE=$?
    ORIGINAL_NOW="$(original_pid "$EXECUTABLE")"
    record "Twin opens the normal app while only the copy runs" \
      "$([ $CODE -eq 0 ] && [ -n "$ORIGINAL_NOW" ] && [ "$ORIGINAL_NOW" != "$CLONE_PID" ] && echo true || echo false)" \
      "exit $CODE, normal pid ${ORIGINAL_NOW:-none}, copy pid $CLONE_PID. $(echo "$OPENED" | tr '\n"' " '")"
  fi
  record "copy keeps running after Twin opens the normal app" \
    "$([ "$(copy_pid "$EXECUTABLE" "$DATA")" = "$CLONE_PID" ] && echo true || echo false)" "copy pid $CLONE_PID"

  [ -n "$CLONE_BEFORE" ] || kill "$CLONE_PID" 2>/dev/null
  [ -z "$ORIGINAL_BEFORE" ] && [ -n "$ORIGINAL_NOW" ] && kill "$ORIGINAL_NOW" 2>/dev/null
  sleep 2
done

printf '{\n  "pass": %s,\n  "date": "%s",\n  "checks": [%s\n  ]\n}\n' "$ALL_PASS" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CHECKS" > "$OUT/report.json"
cat "$OUT/report.json"
$ALL_PASS && echo "CLONE TEST PASS" || { echo "CLONE TEST FAIL"; exit 1; }
