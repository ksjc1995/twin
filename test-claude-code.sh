#!/bin/bash
# E2E check: each copy of Claude desktop keeps its own Claude Code folder, made through Twin's own code.
#   ./test-claude-code.sh         # part 1: launchers in a throwaway home, with a stand-in for the app. No windows.
#   ./test-claude-code.sh real    # part 2: the real Claude app as copy 99, signed out. Opens a window for some seconds.
#   ./test-claude-code.sh running # part 3: only looks at the Claude copies that run now, signed in. Changes nothing.
# Parts 1 and 2 touch no real copy, and part 2 removes copy 99 at the end.
#
# Ways this can fail, each with a check below:
#   1. The variable does not reach the app (part 2), or the app still reads ~/.claude (part 3: the app opens
#      the sessions folder only when it is signed in).
#   2. The copy starts without the user's settings, skills, CLAUDE.md, plugins or MCP servers.
#   3. A later start overwrites changes made in the copy.
#   4. The copy loses its own earlier sessions, or gets sessions or the login of the other account.
#   5. A first start that was stopped leaves a half-filled folder.
#   6. Copies made by an older Twin keep the old launcher, or an update changes one that is current.
#   7. The launcher changes ~/.claude, or does not start the app when ~/.claude is missing.
#   8. Launchers of other apps get the Claude lines.
# Artifact: build/claude-code-test/report-<part>.json (exit code 0 = pass).
set -uo pipefail
cd "$(dirname "$0")"
PART="${1:-launcher}"
CLAUDE=/Applications/Claude.app
[ -d "$CLAUDE" ] || { echo "Claude.app is not installed"; exit 2; }
[ "$PART" = running ] || ./build.sh >/dev/null 2>&1 || { echo "build failed"; exit 1; }
TWIN="$PWD/build/Twin.app/Contents/MacOS/Twin"
OUT="$PWD/build/claude-code-test"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
mkdir -p "$OUT"

ALL_PASS=true
CHECKS=""
check() {  # name command...: passes when the command succeeds
  local NAME="$1" PASS=true; shift
  "$@" || PASS=false
  $PASS || ALL_PASS=false
  echo "$($PASS && echo PASS || echo FAIL)  $NAME"
  CHECKS+="${CHECKS:+,}
    {\"check\": \"$NAME\", \"pass\": $PASS}"
}
finish() {
  printf '{\n  "pass": %s,\n  "date": "%s",\n  "checks": [%s\n  ]\n}\n' "$ALL_PASS" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CHECKS" > "$OUT/report-$PART.json"
  $ALL_PASS && { echo "CLAUDE CODE TEST ($PART) PASS"; exit 0; }
  echo "CLAUDE CODE TEST ($PART) FAIL"; exit 1
}
missing() { [ ! -e "$1" ]; }
same() { [ "$1" = "$2" ] || { echo "      expected: $2"; echo "      found:    $1"; return 1; }; }
has() { grep -qF -- "$2" "$1"; }
has_not() { ! grep -rqF -- "$2" "$1"; }

if [ "$PART" = launcher ]; then
  TEST_HOME="$OUT/home"
  APPS="$TEST_HOME/Applications"
  CLONES="$TEST_HOME/Library/Application Support/Twin Clones"
  DATA="$CLONES/Claude 2"
  OWN="$DATA/claude-code"
  SHARED="$TEST_HOME/.claude"
  LAUNCH="$APPS/Claude 2.app/Contents/MacOS/launch"
  SEEN="$OUT/seen.txt"
  cleanup() {
    for LAUNCHER in "$APPS"/*.app; do [ -d "$LAUNCHER" ] && "$LSREGISTER" -u "$LAUNCHER" 2>/dev/null; done
    rm -rf "$TEST_HOME" "$OUT/app-stand-in" "$SEEN"
  }
  cleanup
  trap cleanup EXIT
  twin() { CFFIXED_USER_HOME="$TEST_HOME" HOME="$TEST_HOME" "$TWIN" "$@"; }

  # The other account's Claude Code folder.
  mkdir -p "$APPS" "$SHARED/skills/my-skill" "$SHARED/plugins/cache" "$SHARED/projects/-work" "$SHARED/projects/-own"
  echo "my rules" > "$SHARED/CLAUDE.md"
  echo '{"model":"mine"}' > "$SHARED/settings.json"
  echo "skill text" > "$SHARED/skills/my-skill/SKILL.md"
  echo "linked skill" > "$TEST_HOME/linked.md"; ln -s ../../linked.md "$SHARED/skills/linked.md"
  echo "{\"installPath\":\"$SHARED/plugins/cache/p\"}" > "$SHARED/plugins/installed_plugins.json"
  echo '{"claudeAiOauth":"OTHER-LOGIN"}' > "$SHARED/.credentials.json"
  echo "OTHER-CHAT" > "$SHARED/history.jsonl"
  OTHER_ID=11111111-1111-4111-8111-111111111111
  OWN_ID=22222222-2222-4222-8222-222222222222
  echo "OTHER-CHAT" > "$SHARED/projects/-work/$OTHER_ID.jsonl"
  echo "own chat" > "$SHARED/projects/-own/$OWN_ID.jsonl"
  mkdir "$SHARED/projects/-own/$OWN_ID"; echo "own subagent" > "$SHARED/projects/-own/$OWN_ID/agent.jsonl"
  echo '{"oauthAccount":"OTHER-LOGIN","mcpServers":{"my-server":{"command":"x"}}}' > "$TEST_HOME/.claude.json"
  mkdir -p "$DATA/app/claude-code-sessions/account/org"
  echo "{\"cliSessionId\":\"$OWN_ID\"}" > "$DATA/app/claude-code-sessions/account/org/local_1.json"

  # Stands in for the app: writes down what the launcher gave it.
  printf '#!/bin/sh\n{ echo "folder=$CLAUDE_CONFIG_DIR"; echo "arguments=$*"; } > "%s"\n' "$SEEN" > "$OUT/app-stand-in"
  chmod +x "$OUT/app-stand-in"
  start_copy() {  # runs the launcher with the stand-in as the app
    rm -f "$SEEN"
    sed "s|^EXECUTABLE=.*|EXECUTABLE='$OUT/app-stand-in'|" "$LAUNCH" > "$OUT/launch-for-test"
    HOME="$TEST_HOME" sh "$OUT/launch-for-test" 2> "$OUT/launch-errors.txt"
    rm -f "$OUT/launch-for-test"
  }
  tree() { (cd "$1" && find . -type f -o -type l | sort | while read -r F; do echo "$F $(shasum < "$F")"; done); }

  twin --make-copy "$CLAUDE" 2 > "$OUT/made.txt" 2>&1
  check "Twin makes the copy in the throwaway home" has "$OUT/made.txt" "Launcher: $APPS/Claude 2.app"
  check "the launcher is in the throwaway home" test -x "$LAUNCH"
  [ -x "$LAUNCH" ] || finish
  BEFORE="$(tree "$SHARED")"

  start_copy
  check "the app gets the copy's own Claude Code folder" has "$SEEN" "folder=$OWN"
  check "the app keeps its own data folder" has "$SEEN" "arguments=--user-data-dir=$DATA/app"
  check "the launcher prints no error" same "$(cat "$OUT/launch-errors.txt")" ""
  check "CLAUDE.md is there" has "$OWN/CLAUDE.md" "my rules"
  check "settings are there" has "$OWN/settings.json" '"model":"mine"'
  check "skills are there" has "$OWN/skills/my-skill/SKILL.md" "skill text"
  check "a linked skill is a real file" test -f "$OWN/skills/linked.md" -a ! -L "$OWN/skills/linked.md"
  check "plugins point to the copy's folder" has "$OWN/plugins/installed_plugins.json" "\"$OWN/plugins/cache/p\""
  check "MCP servers are there" same "$(plutil -extract mcpServers json -o - "$OWN/.claude.json")" '{"my-server":{"command":"x"}}'
  check "the copy's earlier session is there" has "$OWN/projects/-own/$OWN_ID.jsonl" "own chat"
  check "the session's subagent files are there" has "$OWN/projects/-own/$OWN_ID/agent.jsonl" "own subagent"
  check "no chat of the other account" has_not "$OWN" "OTHER-CHAT"
  check "no login of the other account" has_not "$OWN" "OTHER-LOGIN"
  check "~/.claude did not change" same "$(tree "$SHARED")" "$BEFORE"

  echo "changed in the copy" > "$OWN/CLAUDE.md"; echo "changed in ~/.claude" > "$SHARED/settings.json"
  start_copy
  check "a second start keeps the copy's changes" has "$OWN/CLAUDE.md" "changed in the copy"
  check "a second start copies nothing again" has "$OWN/settings.json" '"model":"mine"'

  rm -rf "$OWN"; mkdir -p "$OWN.new"; echo "half" > "$OWN.new/half-file"
  start_copy
  check "after a stopped first start the folder is complete" has "$OWN/skills/my-skill/SKILL.md" "skill text"
  check "nothing of the stopped start is left" missing "$OWN/half-file"

  rm -rf "$OWN"; mv "$SHARED" "$SHARED.away"; mv "$TEST_HOME/.claude.json" "$TEST_HOME/.claude.json.away"
  start_copy
  check "without ~/.claude the app still starts with its own folder" has "$SEEN" "folder=$OWN"
  check "without ~/.claude the folder is made" test -d "$OWN/projects"
  mv "$SHARED.away" "$SHARED"; mv "$TEST_HOME/.claude.json.away" "$TEST_HOME/.claude.json"

  twin --make-copy "$CLAUDE" 3 > /dev/null
  twin --rename-copy "Claude 2" "Claude private" > /dev/null
  RENAMED="$APPS/Claude private.app/Contents/MacOS/launch"
  grep -v CLAUDE_CONFIG_DIR "$RENAMED" > "$OUT/old-launch" && cat "$OUT/old-launch" > "$RENAMED"; rm -f "$OUT/old-launch"
  UPDATED="$(twin --update-launchers)"
  check "an older, renamed copy gets the new launcher; a current one does not change" same "$UPDATED" "Updated: $APPS/Claude private.app"
  check "the updated launcher sets the folder" has "$RENAMED" 'export CLAUDE_CONFIG_DIR="$DATA/claude-code"'
  check "the updated launcher can run" test -x "$RENAMED"
  check "every other Claude copy has its own folder" has "$APPS/Claude 3.app/Contents/MacOS/launch" "DATA='$CLONES/Claude 3'"
  check "a second update changes nothing" same "$(twin --update-launchers)" ""
  if [ -d /Applications/ChatGPT.app ]; then
    twin --make-copy /Applications/ChatGPT.app 2 > /dev/null
    check "a ChatGPT launcher has no Claude lines" has_not "$APPS/ChatGPT 2.app/Contents/MacOS" CLAUDE_CONFIG_DIR
  fi
  finish
fi

if [ "$PART" = running ]; then
  FOUND=false
  while IFS=$'\t' read -r MAIN DATA; do
    FOUND=true
    lsof -p "$MAIN" 2>/dev/null | grep -E '/projects$' > "$OUT/open-folders.txt"
    check "$(basename "$DATA") reads its own Claude Code sessions" has "$OUT/open-folders.txt" "$DATA/claude-code/projects"
    check "$(basename "$DATA") does not read ~/.claude" has_not "$OUT/open-folders.txt" "$HOME/.claude/projects"
  done < <(ps -axww -o pid=,command= | sed -nE "s|^ *([0-9]+) $CLAUDE/Contents/MacOS/Claude --user-data-dir=(.*)/app\$|\1\t\2|p" | sed $'s/\\\\t/\t/')
  check "a Claude copy runs" $FOUND
  finish
fi

# Part 2: the real app. Copy 99 is new and signed out.
NUMBER=99
LAUNCHER="$HOME/Applications/Claude $NUMBER.app"
DATA="$HOME/Library/Application Support/Twin Clones/Claude $NUMBER"
if [ -e "$LAUNCHER" ] || [ -e "$DATA" ]; then echo "copy $NUMBER exists already: $LAUNCHER, $DATA"; exit 2; fi
copy_pids() { ps -axww -o pid=,command= | grep -F "$DATA/" | grep -v grep | awk '{print $1}'; }
cleanup() {
  for PID in $(copy_pids); do kill "$PID" 2>/dev/null; done
  for _ in $(seq 1 20); do [ -z "$(copy_pids)" ] && break; sleep 0.5; done
  "$LSREGISTER" -u "$LAUNCHER" 2>/dev/null
  rm -rf "$LAUNCHER" "$DATA"
}
trap cleanup EXIT
"$TWIN" --make-copy "$CLAUDE" "$NUMBER" > "$OUT/made.txt" 2>&1
check "Twin makes copy $NUMBER" has "$OUT/made.txt" "Launcher: $LAUNCHER"
SETTINGS_BEFORE="$(shasum "$HOME/.claude/settings.json" "$HOME/.claude/CLAUDE.md")"
open -g "$LAUNCHER"
MAIN=""
for _ in $(seq 1 40); do
  MAIN="$(ps -axww -o pid=,command= | awk -v exe="$CLAUDE/Contents/MacOS/Claude" -v data="--user-data-dir=$DATA/app" '{pid=$1; $1=""; sub(/^ /,""); if ($0 == exe " " data) { print pid; exit } }')"
  [ -n "$MAIN" ] && break; sleep 0.5
done
check "the copy runs" test -n "$MAIN"
[ -n "$MAIN" ] || finish
sleep 12  # the app starts its window and its Claude Code parts
check "the app has the copy's own Claude Code folder" has <(ps eww -o command= -p "$MAIN") "CLAUDE_CONFIG_DIR=$DATA/claude-code"
CLI="$(command -v claude)"
if [ -n "$CLI" ]; then
  # Only the installed plugins: the built-in ones depend on the login, and copy 99 is signed out.
  installed_plugins() { "$CLI" plugin list 2>&1 | sed '/^Built-in plugins:/,$d'; }
  CLAUDE_CONFIG_DIR="$DATA/claude-code" installed_plugins > "$OUT/plugins-copy.txt"
  installed_plugins > "$OUT/plugins-shared.txt"
  check "Claude Code finds the same plugins in the copy's folder" same "$(cat "$OUT/plugins-copy.txt")" "$(cat "$OUT/plugins-shared.txt")"
fi
check "only the copy's own sessions are there" same "$(find "$DATA/claude-code/projects" -name '*.jsonl' | wc -l | tr -d ' ')" 0
check "settings and CLAUDE.md in ~/.claude did not change" same "$(shasum "$HOME/.claude/settings.json" "$HOME/.claude/CLAUDE.md")" "$SETTINGS_BEFORE"
finish
