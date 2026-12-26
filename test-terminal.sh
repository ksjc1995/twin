#!/bin/bash
# E2E check for copies of terminal tools (Claude Code, Codex, any other command), made through Twin's own code.
#   ./test-terminal.sh        # stand-in tools in a throwaway home. No windows.
#   ./test-terminal.sh real   # the installed claude, codex, gh, aws and others, in copies that are removed at the end. Signs in nowhere.
# The list and its dialogs: ./test-tray.sh terminal
#
# Ways this can fail, each with a check below:
#   1. Twin does not find a tool that only the user's shell knows, or accepts a command that does not exist.
#   2. The copy reads or changes the normal account folder, or the folder of another copy.
#   3. A key in the shell wins over the copy's own login.
#   4. The first start misses the user's settings, takes the login along, or keeps Codex on a gateway.
#   5. A later start overwrites changes made in the copy.
#   6. An unknown tool shares its files or the Keychain with the normal tool, or loses git and SSH.
#   7. Arguments, the current folder or the exit code do not pass through.
#   8. The new command replaces a command that the user has.
#   9. A Codex copy with the account of a ChatGPT copy uses another folder, or gives no reason when that copy is gone.
#  10. A copy made by an older Twin keeps the old script.
# Artifact: build/terminal-test/report-<part>.json (exit code 0 = pass).
set -uo pipefail
cd "$(dirname "$0")" || exit 1
PART="${1:-tools}"
[ -n "${SKIP_BUILD:-}" ] || ./build.sh >/dev/null 2>&1 || { echo "build failed"; exit 1; }
TWIN="$PWD/build/Twin.app/Contents/MacOS/Twin"
OUT="$PWD/build/terminal-test/$PART"; T="$OUT/home"
rm -rf "${OUT:?}"; mkdir -p "$T"
trap 'rm -rf "${OUT:?}"' EXIT
ROOT="$T/Library/Application Support/Twin Terminal Copies"
BIN="$T/.local/bin"

ALL_PASS=true; CHECKS=""
check() {  # name, expected, found
  local PASS=true; [ "$2" = "$3" ] || { PASS=false; ALL_PASS=false; }
  echo "$($PASS && echo PASS || echo FAIL)  $1$($PASS || printf ': expected [%s], found [%s]' "$2" "$3")"
  CHECKS+="${CHECKS:+,}
    {\"check\": \"$1\", \"pass\": $PASS}"
}
finish() {
  printf '{\n  "pass": %s,\n  "date": "%s",\n  "checks": [%s\n  ]\n}\n' "$ALL_PASS" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CHECKS" > "$OUT/../report-$PART.json"
  $ALL_PASS && { echo "TERMINAL TEST ($PART) PASS"; exit 0; }
  echo "TERMINAL TEST ($PART) FAIL"; exit 1
}

if [ "$PART" = real ]; then
  # Twin writes to the throwaway home; the tools see the real one, as in a terminal.
  # Prints the name of the new copy. The user can have copies already, so the number is not always 2.
  make() { CFFIXED_USER_HOME="$T" "$TWIN" --make-terminal-copy "$@" 2>&1 | sed -n 's/^Command:  //p'; }
  limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
  unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT
  before="$(cat ~/.claude/settings.json ~/.codex/config.toml ~/.codex/auth.json 2>/dev/null | shasum)"
  if command -v claude >/dev/null; then
    normal="$(limit 20 claude auth status 2>&1 | grep -c '"loggedIn": true')"
    copy="$(make claude)"
    check "Claude Code copy starts signed out" 1 "$(limit 20 "$BIN/$copy" auth status 2>&1 | grep -c '"loggedIn": false')"
    check "Claude Code copy has the user's settings" "$([ -f ~/.claude/settings.json ] && echo yes)" "$([ -f "$ROOT/$copy/data/claude-code/settings.json" ] && echo yes)"
    check "normal Claude Code keeps its login" "$normal" "$(limit 20 claude auth status 2>&1 | grep -c '"loggedIn": true')"
  fi
  if command -v codex >/dev/null; then
    normal="$(limit 20 codex login status 2>&1 | grep -c '^Logged in')"
    copy="$(make codex)"
    check "Codex copy starts signed out" 1 "$(limit 20 "$BIN/$copy" login status 2>&1 | grep -c 'Not logged in')"
    check "Codex accepts the copied settings" 1 "$(limit 20 "$BIN/$copy" features list 2>/dev/null | grep -c '^unified_exec ')"
    check "normal Codex keeps its login" "$normal" "$(limit 20 codex login status 2>&1 | grep -c '^Logged in')"
  fi
  if command -v gh >/dev/null; then
    normal="$(limit 20 gh auth status 2>&1 | grep -c 'Logged in')"
    copy="$(make gh)"
    check "gh copy starts signed out" 1 "$(limit 20 "$BIN/$copy" auth status 2>&1 | grep -c 'not logged into any')"
    check "normal gh keeps its login" "$normal" "$(limit 20 gh auth status 2>&1 | grep -c 'Logged in')"
  fi
  # Tools in a home folder of their own. Each status command works without a network and shows no secret.
  signed_out() {  # tool, text that only a signed-out tool prints, arguments…
    command -v "$1" >/dev/null || return 0
    local copy said; copy="$(make "$1")"; said="$(limit 20 "$BIN/$copy" "${@:3}" 2>&1 </dev/null)"
    check "$1 copy starts signed out" yes "$(grep -qE "$2" <<<"$said" && echo yes || echo no)"
    check "normal $1 is not signed out by it" "$(cat "$OUT/normal-$1")" "$(limit 20 "$1" "${@:3}" 2>&1 </dev/null | shasum)"
  }
  normal_of() { command -v "$1" >/dev/null && limit 20 "$@" 2>&1 </dev/null | shasum > "$OUT/normal-$1"; }
  unset AWS_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY KUBECONFIG DOCKER_CONFIG
  normal_of aws configure list; normal_of kubectl config get-contexts -o name; normal_of docker context ls -q
  normal_of npm config get userconfig; normal_of opencode auth list
  signed_out aws 'access_key .*<not set>' configure list
  signed_out kubectl '^$' config get-contexts -o name
  signed_out docker '^default$' context ls -q
  signed_out npm '/npm-[0-9]+/data/home/' config get userconfig
  signed_out opencode '(^|[^0-9])0 credentials' auth list
  check "normal settings and logins did not change" "$before" "$(cat ~/.claude/settings.json ~/.codex/config.toml ~/.codex/auth.json 2>/dev/null | shasum)"
  finish
fi

# Stand-in tools in a folder that only the stand-in shell knows. Each prints what it sees.
TOOLS="$OUT/tools"; mkdir -p "$TOOLS" "$BIN" "$T/.ssh" "$T/work" "$T/Applications"
cat > "$TOOLS/probe" <<'SH'
#!/bin/bash
case "${1:-}" in
  exit) exit "$2" ;;
  keychain) security default-keychain 2>&1; exit ;;
esac
echo "args=$*|cwd=$PWD|home=$HOME|claude=${CLAUDE_CONFIG_DIR:-}|codex=${CODEX_HOME:-}|anthropic=${ANTHROPIC_API_KEY:-}|openai=${OPENAI_API_KEY:-}"
SH
chmod +x "$TOOLS/probe"; cp "$TOOLS/probe" "$TOOLS/claude"; cp "$TOOLS/probe" "$TOOLS/codex"; cp "$TOOLS/probe" "$TOOLS/taken"
printf '#!/bin/bash\nexport PATH="%s:%s:/usr/bin:/bin"\necho "a greeting from the shell settings"\nexec /bin/bash -c "${@: -1}"\n' "$TOOLS" "$BIN" > "$OUT/shell"; chmod +x "$OUT/shell"
twin() { CFFIXED_USER_HOME="$T" HOME="$T" SHELL="$OUT/shell" PATH=/usr/bin:/bin "$TWIN" "$@" 2>&1; }
in_copy() { (cd "$T/work" && HOME="$T" PATH=/usr/bin:/bin ANTHROPIC_API_KEY=shellkey OPENAI_API_KEY=shellkey "$BIN/$1" "${@:2}" 2>&1); }
field() { tr '|' '\n' | sed -n "s/^$1=//p"; }

mkdir -p "$T/.claude/skills/one" "$T/.codex/skills/two"
echo '{"theme":"dark"}' > "$T/.claude/settings.json"; echo rules > "$T/.claude/CLAUDE.md"; echo secret > "$T/.claude/.credentials.json"
printf 'personality = "pragmatic"\nmodel = "gateway/model"\nmodel_provider = "gateway"\nmodel_catalog_json = "/x.json"\n\n[mcp_servers.docs]\nurl = "x"\nmodel = "kept"\n' > "$T/.codex/config.toml"
echo secret > "$T/.codex/auth.json"; echo agents > "$T/.codex/AGENTS.md"; echo '[user]' > "$T/.gitconfig"; echo key > "$T/.ssh/id"
normal() { (cd "$T" && find .claude .codex .gitconfig .ssh -type f -exec shasum {} + | sort | shasum); }
NORMAL="$(normal)"

# 1, 8
check "a command that does not exist is refused" "1 no" "$(twin --make-terminal-copy nosuchtool >/dev/null; echo "$?") $([ -e "$ROOT/nosuchtool-2" ] && echo yes || echo no)"
twin --make-terminal-copy claude > "$OUT/made"; check "Twin finds a tool that only the shell knows" 0 "$?"
check "the command is claude-2" "Command:  claude-2" "$(grep ^Command "$OUT/made")"
echo "mine" > "$BIN/taken-2"; twin --make-terminal-copy taken > "$OUT/made"
check "a command of the user is not replaced" "mine Command:  taken-3" "$(cat "$BIN/taken-2") $(grep ^Command "$OUT/made")"

# 2, 3, 4, 7
SEEN="$(in_copy claude-2 -p "two words")"; DATA="$ROOT/claude-2/data"
check "arguments pass through" "-p two words" "$(echo "$SEEN" | field args)"
check "the current folder stays" "$T/work" "$(echo "$SEEN" | field cwd)"
in_copy claude-2 exit 7; check "the exit code passes through" 7 "$?"
check "Claude Code gets its own folder" "$DATA/claude-code" "$(echo "$SEEN" | field claude)"
check "Claude Code keeps the normal home" "$T" "$(echo "$SEEN" | field home)"
check "a key in the shell does not reach Claude Code" "" "$(echo "$SEEN" | field anthropic)"
check "the copy has the settings and skills" "yes" "$([ -f "$DATA/claude-code/settings.json" ] && [ -f "$DATA/claude-code/CLAUDE.md" ] && [ -d "$DATA/claude-code/skills/one" ] && echo yes)"
check "the copy does not have the login" "no" "$([ -e "$DATA/claude-code/.credentials.json" ] && echo yes || echo no)"
check "only the user can read the copy's data" "drwx------" "$(stat -f %Sp "$DATA")"

# 5
echo changed > "$DATA/claude-code/CLAUDE.md"; in_copy claude-2 > /dev/null
check "a later start keeps the copy's changes" changed "$(cat "$DATA/claude-code/CLAUDE.md")"
twin --make-terminal-copy claude > /dev/null
check "a second copy has another folder" "$ROOT/claude-3/data/claude-code" "$(in_copy claude-3 | field claude)"

# 4, 9: Codex
twin --make-terminal-copy codex > /dev/null
check "Codex gets its own folder" "$ROOT/codex-2/data/codex" "$(in_copy codex-2 | field codex)"
check "a key in the shell does not reach Codex" "" "$(in_copy codex-2 | field openai)"
check "Codex leaves the gateway and keeps the rest" 'personality = "pragmatic"||[mcp_servers.docs]|url = "x"|model = "kept"|' "$(tr '\n' '|' < "$ROOT/codex-2/data/codex/config.toml")"
check "Codex has AGENTS.md and skills, not the login" "yes" "$(cd "$ROOT/codex-2/data/codex" && [ -f AGENTS.md ] && [ -d skills/two ] && [ ! -e auth.json ] && echo yes)"
APP="$OUT/ChatGPT.app"; mkdir -p "$APP/Contents/MacOS"; cp /usr/bin/true "$APP/Contents/MacOS/ChatGPT"
printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.openai.codex</string><key>CFBundleExecutable</key><string>ChatGPT</string></dict></plist>' > "$APP/Contents/Info.plist"
twin --make-copy "$APP" 2 > /dev/null
twin --make-terminal-copy codex "ChatGPT 2" > "$OUT/made"; check "a copy with the account of ChatGPT 2 is made" 0 "$?"
ACCOUNT="$T/Library/Application Support/Twin Clones/ChatGPT 2"
check "without that account it says why" "1 yes" "$(in_copy codex-3 > "$OUT/said"; echo "$?") $(grep -q "ChatGPT 2" "$OUT/said" && echo yes)"
mkdir -p "$ACCOUNT/home"
check "it uses the folder of ChatGPT 2" "$ACCOUNT/home" "$(in_copy codex-3 | field codex)"
check "an account that does not exist is refused" 1 "$(twin --make-terminal-copy codex "ChatGPT 9" > /dev/null; echo "$?")"

# 6
twin --make-terminal-copy probe > /dev/null; HOME_2="$ROOT/probe-2/data/home"
check "an unknown tool gets its own home" "$HOME_2" "$(in_copy probe-2 | field home)"
check "git and SSH settings are there" "[user] key" "$(cat "$HOME_2/.gitconfig") $(cat "$HOME_2/.ssh/id")"
check "the normal account files are not there" "no" "$([ -e "$HOME_2/.claude" ] || [ -e "$HOME_2/.codex" ] && echo yes || echo no)"
check "an unknown tool does not get the normal Keychain" 1 "$(in_copy probe-2 keychain | grep -c "could not be found")"
check "Claude Code keeps the normal Keychain" 1 "$(cd "$T/work" && PATH=/usr/bin:/bin "$BIN/claude-2" keychain | grep -c "login.keychain")"
twin --make-terminal-copy probe > /dev/null
check "another copy has another home" "$ROOT/probe-3/data/home" "$(in_copy probe-3 | field home)"

# 10
SCRIPT="$ROOT/claude-2/claude-2.command"; cp "$SCRIPT" "$OUT/current"; echo "# old" > "$SCRIPT"
twin --update-launchers > "$OUT/updated"
check "Twin updates an older script, and only that one" "claude-2.command" "$(sed 's|.*/||' "$OUT/updated" | tr '\n' ' ' | sed 's/ $//')"
check "the updated script is current and can run" "yes" "$(cmp -s "$SCRIPT" "$OUT/current" && [ -x "$SCRIPT" ] && echo yes)"
check "the normal account files did not change" "$NORMAL" "$(normal)"
finish
