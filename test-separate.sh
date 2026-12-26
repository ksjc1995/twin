#!/bin/bash
# E2E check that a desktop copy keeps its files apart from the normal app and from the user's home folder.
#   ./test-separate.sh                              # every app below that is installed
#   ./test-separate.sh /Applications/X.app '!/Applications/Y.app'   # '!' = Twin must refuse to copy it
# Each app gets a throwaway copy in ~/.twin-test, made by Twin's own code. All copies run at the same time.
#
# The ways a copy can fail to be separate, and the check that finds each one:
#   1. The app ignores its data folder switch, or restarts without it (Figma, Linear)  → "uses no app data of the user"
#   2. The app keeps its account in a hidden folder in the home (Antigravity)          → "uses no app data of the user"
#   3. The app finds the normal login in the Keychain (Antigravity)                    → "has no Keychain" (own home only)
#   4. A file that the user saves lands in Twin's hidden folder                         → "Documents and Downloads are the user's"
#   5. A shell in the copy loses the user's shell, git and SSH setup (iTerm)            → "keeps the shell, git and SSH setup"
#   6. The copy does not start, or closes                                               → "copy stays open"
#   7. The copy opens the normal app                                                    → "normal app does not start"
#   8. The app writes nothing of its own, so the other checks prove nothing             → "copy writes to its own folder"
#   9. Deleting the copy's folder deletes the user's files through a link               → "deleting the copy keeps the user's files"
# Artifacts: build/separate-test/report.json and build/separate-test/<app>.png (exit code 0 = pass).
set -uo pipefail
cd "$(dirname "$0")"
[ -n "${SKIP_BUILD:-}" ] || ./build.sh >/dev/null 2>&1 || { echo "build failed"; exit 1; }
OUT="$PWD/build/separate-test"; rm -rf "$OUT"; mkdir -p "$OUT"
if [ $# -eq 0 ]; then
  for NAME in ChatGPT Claude Figma "Google Chrome" Antigravity "Antigravity IDE" Blender LibreOffice VLC iTerm; do
    [ -d "/Applications/$NAME.app" ] && set -- "$@" "/Applications/$NAME.app"
  done
  for NAME in Keynote "Google Docs"; do [ -d "/Applications/$NAME.app" ] && set -- "$@" "!/Applications/$NAME.app"; done
fi
exec python3 -I test-separate.py "$PWD/build/Twin.app/Contents/MacOS/Twin" "$OUT" "$@"
