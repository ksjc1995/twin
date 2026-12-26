#!/bin/bash
# E2E check for the menu bar icon and its list. A driver (test-tray.swift) works the real controls.
#   ./test-tray.sh        # through Accessibility: does not move the mouse. Takes the keyboard for about 30 seconds.
#   ./test-tray.sh terminal  # copies of terminal tools, with a stand-in tool and terminal app. Also takes the keyboard.
#                              It leaves one small folder, twintraytool-2, in the Trash: it deletes that copy as a user does.
#   ./test-tray.sh mouse  # with the real mouse: waits until nobody uses the Mac, then takes it for about 15 seconds.
# It uses throwaway apps and a throwaway home folder: Twin's real copies, profiles and settings are not visible to it.
#
# Ways it can fail, each with a check in the driver:
#   1. The icon is not in the menu bar, or Twin still has a Dock icon or opens a window when it starts.
#   2. A click on the icon does not open the list below it; a second click or the Esc key does not close it.
#   3. The list takes the keyboard from the app in front, or does not give it back.
#   4. A click on a row opens another app, more than one app, or a second process of a copy that runs.
#   5. A click on a row of a running app does not bring it forward from behind another app.
#   6. An app that runs with no window stays without one.
#   7. A menu has the wrong actions: Quit for an app that does not run, or Delete for the normal app.
#   8. A shortcut does nothing, or starts a copy again because the closed list has old information.
#   9. A web profile opens no window, or two clicks open two windows, or a new name does not reach its window.
#  10. The list does not show a new, renamed, deleted, started or stopped copy.
#  11. The list is too wide, or names are cut off.
#  12. Twin quits and takes the copies with it.
#  13. A dialog opens behind the app in front, does nothing, or Twin keeps the keyboard after it.
# With the mouse:
#  14. A label or an icon takes the click, so the row does not open; or the first click only wakes the list.
#  15. "..." does not open the menu, or its click also opens the app.
#  16. A click outside does not close the list, or a click on the icon closes it and opens it again.
#  17. A drag does not change the order, does not save it, or opens the app.
# Terminal copies:
#  18. The dialog makes no copy, or gives no reason for a command that does not exist.
#  19. A click opens no terminal, or starts the tool in Twin's folder. The row does not show that it runs.
#  20. Delete works while the tool is open, leaves the command behind, or a rename breaks the copy.
# Artifacts: build/tray-test/report.json and *.png there, or build/tray-test-<part>/ (exit code 0 = pass).
set -uo pipefail
cd "$(dirname "$0")" || exit 1
PART="${1:-controls}"
OUT="$PWD/build/tray-test$([ "$PART" = controls ] || echo "-$PART")"
FIXTURE=TwinTray
TOOL=twintraytool
COPIES=8  # with the normal app: 9 rows, so that ⌃⌥9 works here and does nothing in an installed Twin with fewer rows
TEST_ID=local.twin.app.traytest
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
TEST_HOME="$OUT/home"
TWIN="$OUT/Twin.app/Contents/MacOS/Twin"

test_pids() { ps -axww -o pid=,command= | awk -v out="${OUT:?}/" '{pid=$1; $1=""; sub(/^ /,""); if (index($0, out) == 1) print pid}'; }
cleanup() {
  for PID in $(test_pids); do kill "$PID" 2>/dev/null; done
  for APP in "${OUT:?}"/*.app "${OUT:?}"/home/Applications/*.app; do [ -d "$APP" ] && "$LSREGISTER" -u "$APP" 2>/dev/null; done
  sleep 0.5
  rm -rf "${OUT:?}/Twin.app" "${OUT:?}/${FIXTURE:?}.app" "${OUT:?}/Terminal.app" "${OUT:?}/home" "${OUT:?}/driver"
  defaults delete "${TEST_ID:?}" >/dev/null 2>&1
  rm -rf "${HOME:?}/Library/WebKit/${TEST_ID:?}" "${HOME:?}/Library/Caches/${TEST_ID:?}"
}
cleanup
rm -rf "$OUT"; mkdir -p "$OUT/$FIXTURE.app/Contents/MacOS" "$TEST_HOME/Applications"
trap cleanup EXIT

# The throwaway app: one small window that a "reopen" event shows again, as a normal Mac app does.
cat > "$OUT/fixture.swift" <<'SWIFT'
import AppKit
final class Delegate: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 420, height: 260), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    func applicationDidFinishLaunching(_ note: Notification) {
        window.isReleasedWhenClosed = false; window.title = "Fixture"; window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { window.makeKeyAndOrderFront(nil); return true }
}
let delegate = Delegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
SWIFT
printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.twintest.tray-fixture</string><key>CFBundleExecutable</key><string>%s</string><key>CFBundleName</key><string>%s</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>' "$FIXTURE" "$FIXTURE" > "$OUT/$FIXTURE.app/Contents/Info.plist"

./build.sh > "$OUT/build.log" 2>&1 & BUILD=$!
swiftc "$OUT/fixture.swift" -o "$OUT/$FIXTURE.app/Contents/MacOS/$FIXTURE" > "$OUT/fixture.log" 2>&1 & FIXTURE_BUILD=$!
swiftc test-tray.swift -o "$OUT/driver" > "$OUT/driver.log" 2>&1 & DRIVER_BUILD=$!
for JOB in $BUILD $FIXTURE_BUILD $DRIVER_BUILD; do wait "$JOB" || { echo "build failed"; grep error: "$OUT"/*.log; exit 1; }; done
cp -R build/Twin.app "$OUT/Twin.app"
plutil -replace CFBundleIdentifier -string "$TEST_ID" "$OUT/Twin.app/Contents/Info.plist"
codesign --force --sign - "$OUT/Twin.app" 2>/dev/null

twin_at_home() { CFFIXED_USER_HOME="$TEST_HOME" "$TWIN" "$@"; }
for NUMBER in $(seq 2 $((COPIES + 1))); do twin_at_home --make-copy "$OUT/$FIXTURE.app" "$NUMBER" > /dev/null; done
[ -d "$TEST_HOME/Applications/$FIXTURE 2.app" ] || { echo "Twin did not use the throwaway home folder: stopped"; exit 1; }
PROFILES='[{"id":"11111111-1111-4111-8111-111111111111","name":"ChatGPT · Account 1","homeURL":"about:blank"},{"id":"22222222-2222-4222-8222-222222222222","name":"Web B","homeURL":"https://example.com"}]'
defaults write "$TEST_ID" profiles -data "$(printf '%s' "$PROFILES" | xxd -p | tr -d '\n')"
if [ "$PART" = terminal ]; then
  # A tool that only the stand-in shell knows, and a terminal app that runs the file it opens.
  mkdir -p "$OUT/tools" "$OUT/Terminal.app/Contents/MacOS"
  printf '#!/bin/bash\necho "$$|$PWD|$HOME" > "%s/tool.log"\nexec sleep 60\n' "$OUT" > "$OUT/tools/$TOOL"; chmod +x "$OUT/tools/$TOOL"
  printf '#!/bin/bash\nexport PATH="%s:/usr/bin:/bin"\nexec /bin/bash -c "${@: -1}"\n' "$OUT/tools" > "$OUT/shell"; chmod +x "$OUT/shell"
  cat > "$OUT/terminal.swift" <<'SWIFT'
import AppKit
final class Delegate: NSObject, NSApplicationDelegate {
    func application(_ app: NSApplication, open urls: [URL]) {
        for file in urls {
            let run = Process(); run.executableURL = file; run.currentDirectoryURL = file.deletingLastPathComponent()
            run.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]; try? run.run()
        }
    }
}
let delegate = Delegate(); NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run()
SWIFT
  swiftc "$OUT/terminal.swift" -o "$OUT/Terminal.app/Contents/MacOS/Terminal" || { echo "build failed"; exit 1; }
  printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.twintest.terminal</string><key>CFBundleExecutable</key><string>Terminal</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>' > "$OUT/Terminal.app/Contents/Info.plist"
  defaults write "$TEST_ID" terminalApp "$OUT/Terminal.app"
  export SHELL="$OUT/shell"
fi
CFFIXED_USER_HOME="$TEST_HOME" "$TWIN" > "$OUT/twin.log" 2>&1 &
"$OUT/driver" "$!" "$OUT" "$TEST_HOME" "$FIXTURE" "$PART"; CODE=$?
[ $CODE -eq 0 ] && echo "TRAY TEST PASS" || { echo "TRAY TEST FAIL"; exit 1; }
