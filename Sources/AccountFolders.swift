import Foundation

/// Shell lines for launchers: they give Claude Code or Codex its own account folder below "$DATA". The first
/// start fills that folder with the user's setup, without the login. Later changes do not sync.
enum AccountFolders {
    /// Claude Code, in a terminal copy and in a copy of Claude desktop. Claude desktop lists every session in
    /// ~/.claude, whatever its account. With its own folder a copy lists only its own: the first start also takes
    /// this copy's earlier sessions (a terminal copy has none).
    static let claudeCode = #"""
        export CLAUDE_CONFIG_DIR="$DATA/claude-code"
        if [ ! -d "$CLAUDE_CONFIG_DIR" ]; then
          SHARED="$HOME/.claude"
          NEW="$CLAUDE_CONFIG_DIR.new"  # renamed when complete: a stopped first start runs again
          rm -rf "$NEW"
          mkdir -p "$NEW/projects"
          for ITEM in CLAUDE.md settings.json skills commands agents output-styles rules plugins; do
            [ -e "$SHARED/$ITEM" ] && cp -RLpc "$SHARED/$ITEM" "$NEW/"
          done
          for FILE in "$NEW"/plugins/*.json; do  # the plugin lists hold full paths
            [ -f "$FILE" ] && sed -i '' "s|$SHARED/plugins|$CLAUDE_CONFIG_DIR/plugins|g" "$FILE"
          done
          SERVERS="$(plutil -extract mcpServers json -o - "$HOME/.claude.json" 2>/dev/null)" &&
            (umask 077; printf '{"mcpServers":%s}\n' "$SERVERS" > "$NEW/.claude.json")
          cat "$DATA"/app/claude-code-sessions/*/*/local_*.json 2>/dev/null |
            grep -oE '"cliSessionId": ?"[0-9a-f-]{36}"' | cut -d'"' -f4 | sort -u | while read -r ID; do
              for ITEM in "$SHARED"/projects/*/"$ID" "$SHARED"/projects/*/"$ID.jsonl"; do
                [ -e "$ITEM" ] || continue
                PROJECT="$NEW/projects/$(basename "$(dirname "$ITEM")")"
                mkdir -p "$PROJECT" && cp -Rpc "$ITEM" "$PROJECT/"
              done
            done
          mv "$NEW" "$CLAUDE_CONFIG_DIR"
        fi
        """#

    /// Codex in a terminal copy. A gateway in the user's settings would win over the copy's own account.
    static let codex = #"""
        export CODEX_HOME="$DATA/codex"
        if [ ! -d "$CODEX_HOME" ]; then
          SHARED="$HOME/.codex"
          NEW="$CODEX_HOME.new"  # renamed when complete: a stopped first start runs again
          rm -rf "$NEW"
          mkdir -p "$NEW"
          for ITEM in AGENTS.md skills rules prompts plugins; do
            [ -e "$SHARED/$ITEM" ] && cp -RLpc "$SHARED/$ITEM" "$NEW/"
          done
          if grep -q '^model_provider *=' "$SHARED/config.toml" 2>/dev/null; then
            awk '/^\[/ { table = 1 } !table && /^(model|model_provider|model_catalog_json) *=/ { next } { print }' "$SHARED/config.toml" > "$NEW/config.toml"
          elif [ -f "$SHARED/config.toml" ]; then
            cp "$SHARED/config.toml" "$NEW/"
          fi
          mv "$NEW" "$CODEX_HOME"
        fi
        """#
}
