import Foundation

/// Shell lines for launchers: they give a copy its own folders in "$DATA/home".
enum CopyHome {
    /// The app gets its own Library folder from macOS. The shells and tools that it starts keep the user's home.
    static let ownLibrary = userFolders + #"export CFFIXED_USER_HOME="$DATA/home""#

    /// The app and everything it starts get their own home, with no Keychain: some apps keep their login there,
    /// and the copy would be signed in as the normal app.
    static let ownHome = userFolders + #"""
        mkdir -p "$DATA/home/Library/Application Support" "$DATA/home/Library/Caches" "$DATA/home/Library/Preferences"
        NORMAL="$HOME"
        export CFFIXED_USER_HOME="$DATA/home" HOME="$DATA/home"

        """# + shellSetup

    /// Links the shell, git, SSH and language setup of the home "$NORMAL" into "$HOME".
    static let shellSetup = #"""
        mkdir -p "$HOME/.config" "$HOME/.local"
        for ITEM in .ssh .gitconfig .config/git .zshenv .zprofile .zshrc .bash_profile .bashrc .profile \
                    .local/bin .nvm .volta .bun .pyenv .rbenv .asdf .cargo .rustup; do
          [ -e "$NORMAL/$ITEM" ] && [ ! -e "$HOME/$ITEM" ] && ln -s "$NORMAL/$ITEM" "$HOME/$ITEM"
        done
        """#

    /// Files that the user saves go to the user's own folders. A folder that already holds files stays.
    private static let userFolders = #"""
        mkdir -p "$DATA/home/Library"
        for ITEM in Desktop Documents Downloads Movies Music Pictures; do
          rmdir "$DATA/home/$ITEM" 2>/dev/null
          [ -e "$DATA/home/$ITEM" ] || ln -s "$HOME/$ITEM" "$DATA/home/$ITEM"
        done

        """#
}
