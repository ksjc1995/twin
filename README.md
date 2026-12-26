<p align="center"><img src="media/menu-bar.webp" width="720" alt="Twin in the menu bar: make a copy of Claude, then use both side by side"></p>

# Twin

One Mac. All your accounts.

Twin is a small menu bar app for macOS. It opens a second (third, fourth…) copy of an app, and each copy has its own login and its own data. No more sign out, sign in.

- **Desktop apps:** "Claude" and "Claude 2" side by side, one for work and one for home.
- **Terminal tools:** `claude-2`, `codex-2`, or any command with `-2`.
- **Web apps:** one window for each account of ChatGPT, Gemini or any other site.
- **Shortcuts:** ⌃⌥1 to ⌃⌥9 open the desktop apps in the list, from anywhere.

Twin never changes the original app. It has no account and no tracking.

[Watch the film](media/film.mp4) (33 seconds, with sound)

## Install

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/ksjc1995/twin.git
cd twin
./build.sh
ditto build/Twin.app /Applications/Twin.app
open /Applications/Twin.app
```

Twin has no Dock icon. Look for the two squares in the menu bar.

**Update:** quit Twin, then run `git pull`, `./build.sh`, and the last two commands again. Your copies and logins stay.

## Use

| To do this | Do this |
| --- | --- |
| Copy an app | **+** → Desktop Copy… → pick the app |
| Copy a terminal tool | **+** → Terminal Copy… → pick or type a command. Then type `claude-2` in any terminal |
| Add a web account | **+** → Web Profile… |
| Open or show one | Click its row, or press ⌃⌥ and its number (desktop apps) |
| Rename, quit, delete | Point at the row, then **…** |
| Change the order | Drag a row |
| Start Twin with the Mac | Gear → Open at Login |

A copy starts signed out. Sign in once; it stays signed in.

## Support

✅ tested · 🟡 should work, not tested · ❌ not possible

### Desktop apps

| App | Status | What is separate |
| --- | :---: | --- |
| ChatGPT | ✅ | Login and data |
| Claude | ✅ | Login and data, and its own Claude Code sessions and settings |
| Other Electron apps and Chromium browsers (Figma, Google Chrome…) | 🟡 | Login and data |
| Firefox | 🟡 | Its own profile: login and data |
| VLC | ✅ | App data. Preferences are shared |
| Other apps outside the App Store sandbox (iTerm, Blender, LibreOffice…) | 🟡 | App data. Preferences and Keychain logins are shared, so some apps stay signed in |
| Sandboxed apps (most apps from the App Store) | ❌ | macOS ties their data to the app |
| Apple's own apps (Safari, Keynote, Pages…) | ❌ | They keep their data in system services |

Twin looks at each app and picks the method. Apps that it cannot copy are grey in the list, with the reason.

### Terminal tools

| Tool | Status | How it gets its own account |
| --- | :---: | --- |
| Claude Code (`claude`) | ✅ | `CLAUDE_CONFIG_DIR`. Your settings, skills and plugins come along once, without the login |
| Codex (`codex`) | ✅ | `CODEX_HOME`. It can also use the login of a ChatGPT copy |
| GitHub CLI (`gh`) | ✅ | Its own home folder. macOS can show a Keychain window when you sign in |
| `gemini`, `opencode`, `aws` and any other command | 🟡 | Its own home folder, with your shell, git and SSH setup |

For these tools, ✅ means: the copy starts signed out, and the normal login does not change. The tests do not sign in to an account.

### Web apps

| Site | Status | Note |
| --- | :---: | --- |
| Separate cookies and storage for each profile | ✅ | Tested with two profiles on one site |
| ChatGPT, Claude, Gemini, Perplexity, Grok | 🟡 | In the list of the form |
| Any other site | 🟡 | Type its address. Pages open in WebKit, as in Safari |

### Macs

| System | Status |
| --- | :---: |
| macOS 27 on Apple silicon | ✅ |
| macOS 14 to 26 | 🟡 |
| Intel | 🟡 |
| macOS 13 or earlier | ❌ |

## Limits

- **Sign-in links:** if the normal app is open, a link from the browser can go to it and not to the copy. Quit the normal app before you sign in to a copy.
- **Dock:** if only a copy is open, a Dock click on the normal app shows the copy. Open the normal app from Twin's list.
- **Name in the Dock:** a copy shows the name of the original app there.
- **Keychain:** a terminal tool that saves its login in the Keychain makes macOS show a window, because its copy has no Keychain. Without this rule, the copy could replace your normal login.
- **Setup of a Claude or Codex copy:** it comes along at the first start only. Later changes do not sync.

## Where your data is

Everything stays on your Mac.

| What | Where |
| --- | --- |
| Launchers of desktop copies | `~/Applications/<App> 2.app` |
| Data of desktop copies | `~/Library/Application Support/Twin Clones/` |
| Terminal copies | `~/Library/Application Support/Twin Terminal Copies/`, with links in `~/.local/bin/` |
| Web profiles | WebKit's own store, one for each profile |

"Delete Copy…" moves the data of a copy to the Trash. **To remove Twin:** delete your copies in the list, quit Twin, and put `Twin.app` in the Trash.

## Develop

Swift with Apple's frameworks only. There is no Xcode project and there are no packages: `./build.sh` calls `swiftc`. `./package.sh` makes `build/Twin.dmg`.

The tests work the real app and write a report to `build/`:

| Test | Checks | Uses your screen |
| --- | --- | :---: |
| `./test.sh` | Two web profiles do not see each other's data | No |
| `./test-terminal.sh` | Copies of terminal tools, in a throwaway home | No |
| `./test-terminal.sh real` | The installed `claude`, `codex` and `gh`, signed out | No |
| `./test-claude-code.sh` | Each Claude copy has its own Claude Code folder | No |
| `./test-open.sh` | A click opens only that app | Short |
| `./test-rename.sh` | A renamed copy keeps its login | Short |
| `./test-clones.sh [app…]` | Copies of ChatGPT, Claude and VLC, or the apps you name | Yes |
| `./test-tray.sh` | Icon, list, menus and shortcuts. Takes the keyboard for about 30 seconds | Yes |

`make-icon.swift` draws the icon. The film is code too: see [launch-video](launch-video/README.md).

---

Twin is not made by, or connected with, OpenAI, Anthropic, Google or the other companies named here. Their names and logos belong to them. Check that the terms of a service allow more than one account.
