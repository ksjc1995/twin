// Twin — a menu bar app that runs several logged-in copies of web apps and desktop apps at the same time.
// Apple frameworks only. Build: ./build.sh   Tests: see README.md

import AppKit

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var tray: TrayIcon?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard WebSession.isSupported else {
            Dialog.inform("Twin needs macOS 14 or later.")
            NSApp.terminate(nil)
            return
        }
        NSApp.mainMenu = MainMenu.build()
        do {
            try DesktopCopies.shared.updateLaunchers()
            try TerminalCopies.shared.updateScripts()
        } catch { NSLog("Launchers not updated: %@", error.localizedDescription) }
        Task { _ = await ShellPath.folders() }  // ready before the user makes a terminal copy
        let tray = TrayIcon()
        self.tray = tray
        GlobalShortcuts.register { tray.openDesktopApp(at: $0) }
    }

    /// The user opened Twin again, for example from Spotlight: show where it is.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        tray?.show()
        return false
    }
}

// MARK: - Entry point

@main
struct TwinMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--make-copy") {
            exit(makeCopy(appPath: arguments.dropFirst(flag + 1).first, number: arguments.dropFirst(flag + 2).first))
        }
        if let flag = arguments.firstIndex(of: "--make-terminal-copy") {
            app.setActivationPolicy(.prohibited)
            Task { exit(await makeTerminalCopy(tool: arguments.dropFirst(flag + 1).first, account: arguments.dropFirst(flag + 2).first)) }
            app.run()
        }
        if let flag = arguments.firstIndex(of: "--rename-copy") {
            exit(renameCopy(name: arguments.dropFirst(flag + 1).first, newName: arguments.dropFirst(flag + 2).first))
        }
        if arguments.contains("--update-launchers") { exit(updateLaunchers()) }
        if let flag = arguments.firstIndex(of: "--open-original") {
            let appPath = arguments.dropFirst(flag + 1).first
            app.setActivationPolicy(.prohibited)
            Task { exit(await openOriginal(appPath: appPath)) }
            app.run()
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--selftest") {
            let output = CommandLine.arguments.dropFirst(flag + 1).first ?? "selftest-result.json"
            app.setActivationPolicy(.prohibited)
            Task { exit(await SelfTest.run(writingTo: output) ? 0 : 1) }
            app.run()
        } else {
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            withExtendedLifetime(delegate) { app.run() }
        }
    }

    /// `Twin --make-copy /Applications/<App>.app [number]`: makes a desktop copy without the menu bar icon (used by tests).
    @MainActor
    private static func makeCopy(appPath: String?, number: String?) -> Int32 {
        guard let appPath, let app = InstalledApp(url: URL(fileURLWithPath: appPath)) else {
            print("usage: Twin --make-copy /Applications/<App>.app [number]")
            return 2
        }
        do {
            let copy = try DesktopCopies.shared.make(from: app, number: number.flatMap { Int($0) })
            print("Launcher: \(copy.launcher.path)")
            print("Data:     \(copy.dataFolder.path)")
            print("Method:   \(copy.method.rawValue)")
            return 0
        } catch {
            print(error.localizedDescription)
            return 1
        }
    }

    /// `Twin --make-terminal-copy <command> ["<desktop copy>"]`: makes a copy of a terminal tool, with its own login or
    /// with the login of a desktop copy, without the menu bar icon (used by tests).
    @MainActor
    private static func makeTerminalCopy(tool: String?, account: String?) async -> Int32 {
        guard let tool else {
            print("usage: Twin --make-terminal-copy <command> [\"<desktop copy>\"]")
            return 2
        }
        let desktopCopy = NewTerminalCopyForm.accounts(for: tool).first { $0.name == account }
        if let account, desktopCopy == nil {
            print("\(tool) cannot use the login of “\(account)”.")
            return 1
        }
        do {
            let copy = try TerminalCopies.shared.make(tool: tool, account: desktopCopy, path: await ShellPath.folders())
            print("Command:  \(copy.command)")
            print("Folder:   \(copy.folder.path)")
            return 0
        } catch {
            print(error.localizedDescription)
            return 1
        }
    }

    /// `Twin --rename-copy "<App> 2" "<new name>"`: renames a desktop copy without the menu bar icon (used by tests).
    @MainActor
    private static func renameCopy(name: String?, newName: String?) -> Int32 {
        let copies = DesktopCopies.shared
        guard let newName, let copy = copies.copies.first(where: { $0.name == name }) else {
            print("usage: Twin --rename-copy \"<copy name>\" \"<new name>\"")
            return 2
        }
        do {
            let renamed = try copies.rename(copy, to: newName)
            print("Launcher: \(renamed.launcher.path)")
            print("Data:     \(renamed.dataFolder.path)")
            print("Running:  \(copies.isRunning(renamed))")
            return 0
        } catch {
            print(error.localizedDescription)
            return 1
        }
    }

    /// `Twin --update-launchers`: gives older copies the current launcher, as every start of Twin does (used by tests).
    @MainActor
    private static func updateLaunchers() -> Int32 {
        do {
            for copy in try DesktopCopies.shared.updateLaunchers() { print("Updated: \(copy.launcher.path)") }
            for copy in try TerminalCopies.shared.updateScripts() { print("Updated: \(copy.script.path)") }
            return 0
        } catch {
            print(error.localizedDescription)
            return 1
        }
    }

    /// `Twin --open-original /Applications/<App>.app`: opens the normal app of a copied app the way its
    /// row does, without the menu bar icon (used by tests). Exits 0 once the normal app runs.
    @MainActor
    private static func openOriginal(appPath: String?) async -> Int32 {
        let copies = DesktopCopies.shared
        guard let appPath, let app = copies.original(URL(fileURLWithPath: appPath).standardizedFileURL.path) else {
            print("usage: Twin --open-original /Applications/<App>.app (an app with a desktop copy)")
            return 2
        }
        do {
            try await copies.open(app)
        } catch {
            print(error.localizedDescription)
            return 1
        }
        for _ in 0..<40 {
            copies.refresh(notify: false)
            if copies.isRunning(app) { return 0 }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        print("\(app.name) did not start within 20 seconds")
        return 1
    }
}
