// Twin — run several logged-in copies of web apps and desktop apps at the same time.
// Apple frameworks only. Build: ./build.sh   Tests: ./test.sh, ./test-clones.sh

import AppKit

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windows: [BrowserWindowController] = []
    private var cascadePoint = NSPoint.zero
    private let profileMenu = NSMenu(title: "Profile")

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard WebSession.isSupported else {
            let alert = NSAlert()
            alert.messageText = "Twin needs macOS 14 or later."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        NSApp.mainMenu = MainMenu.build(profileMenu: profileMenu)
        rebuildProfileMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(rebuildProfileMenu), name: .profilesDidChange, object: nil)
        DesktopCopies.shared.startWatching()
        let window = openWindow(showing: nil)
        // `open Twin.app --args -show "ChatGPT 2"` starts with that sidebar item selected.
        if let name = UserDefaults.standard.string(forKey: "show") { window.select(named: name) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if windows.isEmpty { openWindow(showing: nil) }
        return true
    }

    @discardableResult
    func openWindow(showing id: UUID?) -> BrowserWindowController {
        let controller = BrowserWindowController(showing: id)
        controller.onClose = { [weak self] closed in
            DispatchQueue.main.async { self?.windows.removeAll { $0 === closed } }
        }
        if let window = controller.window { cascadePoint = window.cascadeTopLeft(from: cascadePoint) }
        windows.append(controller)
        controller.showWindow(nil)
        return controller
    }

    @objc func newWindow(_ sender: Any?) { openWindow(showing: nil) }

    @objc func openProfileWindow(_ sender: Any?) {
        openWindow(showing: (sender as? NSMenuItem)?.representedObject as? UUID)
    }

    // Reached only when no window is open; a key window answers these first.
    @objc func selectProfile(_ sender: Any?) { openProfileWindow(sender) }
    @objc func newProfile(_ sender: Any?) { openWindow(showing: nil).newProfile(sender) }
    @objc func newDesktopCopy(_ sender: Any?) { openWindow(showing: nil).newDesktopCopy(sender) }

    @objc private func rebuildProfileMenu() {
        MainMenu.fill(profileMenu: profileMenu, with: ProfileStore.shared.profiles)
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
            app.setActivationPolicy(.regular)
            withExtendedLifetime(delegate) { app.run() }
        }
    }

    /// `Twin --make-copy /Applications/<App>.app [number]`: makes a desktop copy without the window (used by tests).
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

    /// `Twin --open-original /Applications/<App>.app`: opens the normal app of a copied app the way its sidebar
    /// row does, without the window (used by tests). Exits 0 once the normal app runs.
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
