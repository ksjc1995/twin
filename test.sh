#!/bin/bash
# E2E: builds the app, then runs its self-test in the real app binary.
# Two throwaway profiles load https://example.com and must not see each other's cookie or storage.
# Artifact: build/selftest-result.json (exit code 0 = pass).
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
RESULT="$PWD/build/selftest-result.json"
set +e
build/Twin.app/Contents/MacOS/Twin --selftest "$RESULT"
CODE=$?
set -e
cat "$RESULT"
echo
[ "$CODE" -eq 0 ] && echo "SELFTEST PASS" || echo "SELFTEST FAIL (exit $CODE)"
exit "$CODE"
