# Twin, for coding agents

Twin is a macOS menu bar app in Swift that opens several signed-in copies of apps. `README.md` says what it does. To only use Twin, read "Commands for scripts and agents" there.

## Build and test

- `./build.sh` makes `build/Twin.app` with `swiftc`. There is no Xcode project and there are no packages.
- Run these after a change. They use throwaway homes: `./test-terminal.sh`, `./test-claude-code.sh`, `./test-open.sh`, `./test-rename.sh`, `./test-separate.sh`.
- `./test-tray.sh` and `./test-clones.sh` take over the screen and the keyboard. Ask the user first.
- Run the tests from a normal folder. In `/private/tmp` the path checks fail.
- The website has its own steps in `website/README.md`.

## Rules

- **Never touch the user's copies.** They hold real logins: `~/Applications/<App> 2.app`, `~/Library/Application Support/Twin Clones/` and `Twin Terminal Copies/`. For a try, set `CFFIXED_USER_HOME` to an empty folder.
- **Decide by what an app is, not by its name.** `InstalledApp.copyMethod` looks at the bundle. Only `DesktopCopies.accountSetup` names apps, one entry for each app that keeps its login in an unusual place.
- **A copy gets no link to the normal Keychain** if it could use or replace the normal login there. See `Sources/CopyHome.swift` and `Sources/TerminalTool.swift`.
- **The support tables in `README.md` are the only list.** The website is made from them. Write ✅ only after `./test-separate.sh /Applications/<App>.app` passes.

## Where things are

| Part | File |
| --- | --- |
| Desktop copies: method, launcher, open | `Sources/DesktopCopies.swift` |
| Home folder of a copy | `Sources/CopyHome.swift` |
| Terminal copies | `Sources/TerminalCopies.swift`, `Sources/TerminalTool.swift` |
| Settings of a Claude or Codex copy | `Sources/AccountFolders.swift` |
| Web profiles | `Sources/Profiles.swift`, `Sources/WebSession.swift` |
| Icon and list | `Sources/TrayIcon.swift`, `Sources/TrayList.swift` |
