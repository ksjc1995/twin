import Foundation

/// How a copy of a terminal tool gets its own account. Tools without an entry in `known` get their own home folder.
struct TerminalTool {
    let title: String
    /// Shell lines that give the tool its own account below "$DATA".
    let setup: String
    /// Copies of this desktop app keep their login in a folder that the tool can use too.
    var desktopAccount: DesktopAccount?

    struct DesktopAccount {
        let bundleID: String
        /// Shell lines that use the account in "$ACCOUNT", the copy's data folder.
        let setup: String
        /// Where the login is, below the copy's data folder.
        let folder: String
    }

    /// Commands that the form offers when they are installed. The user can type any other.
    static let suggestions = ["claude", "codex", "gemini", "opencode", "gh", "aws"]

    static func named(_ command: String) -> TerminalTool {
        known[command] ?? TerminalTool(title: command, setup: ownHome)
    }

    // A key in the user's shell would win over the copy's own login, so the copy does not get it.
    private static let known: [String: TerminalTool] = [
        "claude": TerminalTool(title: "Claude Code",
                               setup: "unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN\n" + AccountFolders.claudeCode),
        "codex": TerminalTool(title: "Codex", setup: codexKeys + AccountFolders.codex,
                              desktopAccount: DesktopAccount(bundleID: "com.openai.codex",
                                                             setup: codexKeys + #"export CODEX_HOME="$ACCOUNT/home""#, folder: "home")),
    ]
    private static let codexKeys = "unset OPENAI_API_KEY CODEX_API_KEY\n"

    /// A home folder that shares only the shell, git, SSH and language setup. It has no Keychain, so a tool that
    /// saves its login there makes macOS show a window. The normal Keychain is worse: a login in the copy could
    /// replace the normal one. A separate Keychain needs an unlock at each start, and macOS then tries that
    /// password on the user's Mac account.
    private static let ownHome = #"""
        NORMAL="$HOME"
        export HOME="$DATA/home"
        unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
        mkdir -p "$HOME/.config" "$HOME/.local"
        for ITEM in .ssh .gitconfig .config/git .zshenv .zprofile .zshrc .bash_profile .bashrc .profile \
                    .local/bin .nvm .volta .bun .pyenv .rbenv .asdf .cargo .rustup; do
          [ -e "$NORMAL/$ITEM" ] && [ ! -e "$HOME/$ITEM" ] && ln -s "$NORMAL/$ITEM" "$HOME/$ITEM"
        done
        """#
}
