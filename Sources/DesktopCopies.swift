import AppKit
import Security

// MARK: - How a copy gets its own data

/// The way a copy of an app keeps its data apart from the normal app.
enum CopyMethod: String {
    /// Electron apps and Chromium browsers: `--user-data-dir`.
    case chromiumProfile
    /// Firefox and other Gecko apps: `-profile <folder> -no-remote`.
    case firefoxProfile
    /// Other apps outside the sandbox: their own home folder.
    case separateHome

    /// One line for the user about how separate the copy is.
    var summary: String {
        switch self {
        case .chromiumProfile:
            return "Own data folder, so the copy starts signed out. If it opens signed in as your normal account, this app keeps its login somewhere else."
        case .firefoxProfile:
            return "Own Firefox profile: separate login and data."
        case .separateHome:
            return "Own home folder, without your Keychain: macOS can show a Keychain window when you sign in. App settings stay shared."
        }
    }
}

// MARK: - Installed apps

/// An app in an Applications folder, with the method Twin uses to copy it (nil when it cannot).
struct InstalledApp {
    let url: URL
    let name: String
    let bundleID: String
    let executable: URL
    let method: CopyMethod?
    let unsupportedReason: String
    /// Electron apps can set their own data folder or restart without `--user-data-dir`. Browsers and code
    /// editors, which have no app.asar, keep to it.
    var isElectron: Bool { hasResource("app.asar") }
    /// VS Code and the editors made from it.
    var isCodeEditor: Bool { hasResource("app/product.json") }

    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    init?(url: URL) {
        guard let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any],
              let bundleID = info["CFBundleIdentifier"] as? String,
              let executableName = info["CFBundleExecutable"] as? String,
              !bundleID.hasPrefix(DesktopCopies.bundlePrefix) else { return nil }
        self.url = url
        self.name = url.deletingPathExtension().lastPathComponent
        self.bundleID = bundleID
        self.executable = url.appendingPathComponent("Contents/MacOS/\(executableName)")
        let (method, reason) = Self.copyMethod(url: url, bundleID: bundleID, executable: executable, info: info)
        self.method = method
        self.unsupportedReason = reason
    }

    /// Apps in /Applications, in its folders (Utilities, Adobe…) and in ~/Applications, by name.
    static func all() -> [InstalledApp] {
        let main = "/Applications"
        let folders = items(in: main).filter { !$0.hasSuffix(".app") }.map { "\(main)/\($0)" }
        return ([main] + folders + [DesktopCopies.launcherFolder.path]).flatMap { folder in
            items(in: folder)
                .filter { $0.hasSuffix(".app") }
                .compactMap { InstalledApp(url: URL(fileURLWithPath: folder).appendingPathComponent($0)) }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func hasResource(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Resources/\(path)").path)
    }

    private static func items(in folder: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    }

    private static func copyMethod(url: URL, bundleID: String, executable: URL, info: [String: Any]) -> (CopyMethod?, String) {
        if bundleID == Bundle.main.bundleIdentifier { return (nil, "This is Twin.") }
        if bundleID.hasPrefix("com.apple.") { return (nil, "Apple apps keep their data in system services.") }
        if isSandboxed(url) { return (nil, "App Store sandbox: macOS ties its data to the app itself.") }
        if info["CrAppModeShortcutID"] != nil { return (nil, "This is a web app of your browser. Copy the browser.") }
        if isScript(executable) { return (nil, "This is only a link to a web page or another app.") }
        if usesChromium(url) { return (.chromiumProfile, "") }
        if FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/MacOS/XUL").path) {
            return (.firefoxProfile, "")
        }
        return (.separateHome, "")
    }

    private static func isSandboxed(_ url: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let signing = info as? [String: Any],
              let entitlements = signing[kSecCodeInfoEntitlementsDict as String] as? [String: Any] else { return false }
        return entitlements["com.apple.security.app-sandbox"] as? Bool == true
    }

    private static func isScript(_ executable: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: executable) else { return false }
        defer { try? file.close() }
        return (try? file.read(upToCount: 2)) == Data("#!".utf8)
    }

    /// Electron apps and Chromium browsers ship a framework with Chromium's resource packs.
    /// Apps on the Chromium Embedded Framework ignore `--user-data-dir`, so they get a separate home.
    private static func usesChromium(_ url: URL) -> Bool {
        let frameworks = url.appendingPathComponent("Contents/Frameworks")
        let items = (try? FileManager.default.contentsOfDirectory(atPath: frameworks.path)) ?? []
        return items.contains { item in
            item.hasSuffix(".framework") && item != "Chromium Embedded Framework.framework" &&
                ["Resources", "Versions/Current/Resources"].contains { folder in
                    FileManager.default.fileExists(
                        atPath: frameworks.appendingPathComponent("\(item)/\(folder)/chrome_100_percent.pak").path)
                }
        }
    }
}

// MARK: - Copies

/// The installed app that one or more copies run: the normal app, with the user's usual login.
/// Twin opens and quits it, and never changes it.
struct OriginalApp: Equatable {
    let url: URL
    let executable: URL

    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    /// True for the command line of this app's main process, in the normal app or in a copy. Some apps (Discord)
    /// run a newer version of themselves from a Library folder.
    func isMainProcess(_ command: String) -> Bool {
        if command == executable.path || command.hasPrefix(executable.path + " ") { return true }
        guard command.hasPrefix(DesktopCopies.library.path + "/"),
              let programs = command.range(of: ".app/Contents/MacOS/") else { return false }
        let program = command[programs.upperBound...]
        return command[..<programs.lowerBound].hasSuffix("/" + name)
            && (program == executable.lastPathComponent || program.hasPrefix(executable.lastPathComponent + " "))
    }
}

/// A launcher app in ~/Applications that runs an installed app with its own data.
struct DesktopCopy: Equatable {
    let launcher: URL
    let name: String
    let original: URL
    let originalExecutable: URL
    let dataFolder: URL
    let method: CopyMethod

    /// The data folder, not the launcher: a rename moves the launcher.
    var id: String { dataFolder.path }
    var originalApp: OriginalApp { OriginalApp(url: original, executable: originalExecutable) }
    var originalName: String { originalApp.name }
    var icon: NSImage { originalApp.icon }

    /// Reads a launcher made by Twin; nil for any other app.
    init?(launcher: URL) {
        guard let info = NSDictionary(contentsOf: launcher.appendingPathComponent("Contents/Info.plist")) as? [String: Any],
              (info["CFBundleIdentifier"] as? String)?.hasPrefix(DesktopCopies.bundlePrefix) == true,
              let original = info[InfoKey.original] as? String,
              let executable = info[InfoKey.executable] as? String,
              let data = info[InfoKey.dataFolder] as? String,
              let method = (info[InfoKey.method] as? String).flatMap(CopyMethod.init(rawValue:)) else { return nil }
        self.launcher = launcher
        self.name = launcher.deletingPathExtension().lastPathComponent
        self.original = URL(fileURLWithPath: original)
        self.originalExecutable = URL(fileURLWithPath: executable)
        self.dataFolder = URL(fileURLWithPath: data)
        self.method = method
    }

    /// Launcher Info.plist keys that Twin reads back.
    enum InfoKey {
        static let original = "TwinOriginal"
        static let executable = "TwinExecutable"
        static let dataFolder = "TwinDataFolder"
        static let method = "TwinCopyMethod"
    }
}

extension Notification.Name {
    static let desktopCopiesDidChange = Notification.Name("TwinDesktopCopiesDidChange")
}

enum CopyError: LocalizedError {
    case unsupported(String, String)
    case notListed(String)
    case invalidName
    case nameTaken(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let app, let reason): return "\(app) cannot be copied. \(reason)"
        case .notListed(let path): return "The launcher was written but Twin cannot read it: \(path)"
        case .invalidName: return "Use 1 to 250 characters, with no “/” or “:” and no period at the start."
        case .nameTaken(let name): return "Your Applications folder already has an app named “\(name)”."
        }
    }
}

/// Makes, lists, renames, opens, quits and deletes desktop copies, and opens and quits their normal apps.
/// Launchers in ~/Applications are the record.
@MainActor
final class DesktopCopies: NSObject {
    static let shared = DesktopCopies()
    static let bundlePrefix = "local.twin.clone."
    static let launcherFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    static let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
    static let dataRoot = library.appendingPathComponent("Application Support/Twin Clones")
    private static let lsregister =
        "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    /// Launcher lines for apps that keep account data outside their Chromium data folder. One entry per bundle id.
    private static let accountSetup: [String: String] = [
        // ChatGPT desktop: honours --user-data-dir only with this override; its login lives in CODEX_HOME.
        "com.openai.codex": #"export CODEX_ELECTRON_USER_DATA_PATH="$DATA/app" CODEX_HOME="$DATA/home""#,
        "com.anthropic.claudefordesktop": AccountFolders.claudeCode,
        // Antigravity: ~/.gemini, and its login is in the Keychain.
        "com.google.antigravity": CopyHome.ownHome,
        "com.google.antigravity-ide": CopyHome.ownHome,
    ]

    private(set) var copies: [DesktopCopy] = []
    /// The normal apps of the copies, one each, in the user's order.
    private(set) var originals: [OriginalApp] = []
    private var runningPIDs: [String: pid_t] = [:]  // DesktopCopy.id → its main process
    private var originalPIDs: [String: pid_t] = [:]  // OriginalApp.id → its normal process

    private override init() {
        super.init()
        refresh(notify: false)
    }

    func copy(_ id: String) -> DesktopCopy? { copies.first { $0.id == id } }
    func original(_ id: String) -> OriginalApp? { originals.first { $0.id == id } }
    func copies(of app: OriginalApp) -> [DesktopCopy] { copies.filter { $0.originalApp == app } }
    func pid(of copy: DesktopCopy) -> pid_t? { runningPIDs[copy.id] }
    func pid(of app: OriginalApp) -> pid_t? { originalPIDs[app.id] }
    func isRunning(_ copy: DesktopCopy) -> Bool { pid(of: copy) != nil }
    func isRunning(_ app: OriginalApp) -> Bool { pid(of: app) != nil }

    func refresh(notify: Bool = true, processes: [ProcessList.Item] = ProcessList.snapshot()) {
        let found = Self.scanLaunchers()
        var pids: [String: pid_t] = [:]
        for copy in found {
            // The main process with this copy's folder in its path, arguments or environment
            // ("ChatGPT 2/" must not match "ChatGPT 20/").
            let main = processes.first {
                copy.originalApp.isMainProcess($0.command) && $0.command.contains(copy.dataFolder.path + "/")
            }
            if let main { pids[copy.id] = main.pid }
        }
        let apps = Self.originals(of: found)
        var originalPIDs: [String: pid_t] = [:]
        for app in apps {
            // The normal app has nothing from a Twin copy folder.
            let normal = processes.first { app.isMainProcess($0.command) && !$0.command.contains(Self.dataRoot.path) }
            if let normal { originalPIDs[app.id] = normal.pid }
        }
        guard found != copies || apps != originals || pids != runningPIDs || originalPIDs != self.originalPIDs else { return }
        copies = found
        originals = apps
        runningPIDs = pids
        self.originalPIDs = originalPIDs
        if notify { NotificationCenter.default.post(name: .desktopCopiesDidChange, object: nil) }
    }

    /// Writes ~/Applications/<App> <n>.app. Making the same copy again keeps its data, login and name.
    @discardableResult
    func make(from app: InstalledApp, number: Int? = nil) throws -> DesktopCopy {
        guard let method = app.method else { throw CopyError.unsupported(app.name, app.unsupportedReason) }
        let number = number ?? nextNumber(for: app)
        let firstName = "\(app.name) \(number)"
        let data = Self.dataRoot.appendingPathComponent(firstName)
        let existing = Self.scanLaunchers().first { $0.dataFolder.path == data.path }
        let name = existing?.name ?? firstName
        let launcher = Self.launcher(named: name)
        let contents = launcher.appendingPathComponent("Contents")
        let fileManager = FileManager.default

        if let existing {
            try fileManager.removeItem(at: existing.launcher)
        } else if fileManager.fileExists(atPath: launcher.path) {
            throw CopyError.nameTaken(name)
        }
        try fileManager.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try Self.writeScript(Self.launchScript(app: app, method: method, dataFolder: data), to: launcher)

        let info: [String: Any] = [
            "CFBundleIdentifier": "\(Self.bundlePrefix)\(app.bundleID).\(number)",
            "CFBundleExecutable": "launch",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            DesktopCopy.InfoKey.original: app.url.path,
            DesktopCopy.InfoKey.executable: app.executable.path,
            DesktopCopy.InfoKey.dataFolder: data.path,
            DesktopCopy.InfoKey.method: method.rawValue,
        ]
        try Self.writeInfo(info, name: name, to: launcher)
        NSWorkspace.shared.setIcon(app.icon, forFile: launcher.path, options: [])
        Self.run(Self.lsregister, "-f", launcher.path)
        return try listed(data.path, launcher: launcher)
    }

    /// Gives the launcher a new name. The data folder and the bundle id stay the same, so the copy keeps
    /// its login, can run during the rename, and other apps that point to it still find it.
    @discardableResult
    func rename(_ copy: DesktopCopy, to newName: String) throws -> DesktopCopy {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != copy.name else { return copy }
        guard Self.isValidName(name) else { throw CopyError.invalidName }
        let launcher = Self.launcher(named: name)
        let fileManager = FileManager.default
        // A change of case only finds the copy's own launcher on a disk that ignores case.
        let changesCaseOnly = name.caseInsensitiveCompare(copy.name) == .orderedSame
        guard changesCaseOnly || !fileManager.fileExists(atPath: launcher.path) else { throw CopyError.nameTaken(name) }

        let infoFile = copy.launcher.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: infoFile) as? [String: Any] else {
            throw CopyError.notListed(copy.launcher.path)
        }
        try fileManager.moveItem(at: copy.launcher, to: launcher)
        try Self.writeInfo(info, name: name, to: launcher)
        Self.run(Self.lsregister, "-u", copy.launcher.path)
        Self.run(Self.lsregister, "-f", launcher.path)
        return try listed(copy.id, launcher: launcher)
    }

    /// Gives copies made by an older Twin the current launcher script. A running copy uses it from its next start.
    /// Returns the copies whose script changed.
    @discardableResult
    func updateLaunchers() throws -> [DesktopCopy] {
        try copies.filter { copy in
            guard let app = InstalledApp(url: copy.original) else { return false }  // the app is not installed now
            let script = Self.launchScript(app: app, method: copy.method, dataFolder: copy.dataFolder)
            guard script != (try? String(contentsOf: Self.script(in: copy.launcher), encoding: .utf8)) else { return false }
            try Self.writeScript(script, to: copy.launcher)
            return true
        }
    }

    /// Rescans, then returns the copy whose launcher was just written.
    private func listed(_ id: String, launcher: URL) throws -> DesktopCopy {
        refresh()
        guard let copy = copy(id) else { throw CopyError.notListed(launcher.path) }
        return copy
    }

    /// Opens the copy, or brings it to the front when it runs. The normal app does not start.
    func open(_ copy: DesktopCopy) async throws {
        refresh()  // the last scan can be old; a second process must not start on the same data folder
        if let pid = runningPIDs[copy.id] { return Self.bringForward(pid) }
        try await launch(copy.launcher, NSWorkspace.OpenConfiguration())
    }

    /// Opens the normal app, or brings it to the front when it runs. A copy runs the same app, so macOS
    /// would bring the copy forward on a plain open: Twin always starts a new instance of the normal app.
    func open(_ app: OriginalApp) async throws {
        refresh()  // a second normal instance must not start
        if let pid = originalPIDs[app.id] { return Self.bringForward(pid) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        try await launch(app.url, configuration)
    }

    func quit(_ copy: DesktopCopy) {
        refresh()
        guard let pid = runningPIDs[copy.id] else { return }
        Self.terminate(pid)
        refreshSoon()
    }

    /// Quits only the normal app. Its copies keep running.
    func quit(_ app: OriginalApp) {
        refresh()
        guard let pid = originalPIDs[app.id] else { return }
        Self.terminate(pid)
        refreshSoon()
    }

    private func launch(_ url: URL, _ configuration: NSWorkspace.OpenConfiguration) async throws {
        defer { refreshSoon() }
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func bringForward(_ pid: pid_t) {
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateIgnoringOtherApps])
        // The user can close an app's last window while the app keeps running. A window on another desktop
        // (Space) needs a moment to come into view.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if !AppWindow.isOnScreen(pid: pid) { AppWindow.requestWindow(pid: pid) }
        }
    }

    private static func terminate(_ pid: pid_t) {
        if NSRunningApplication(processIdentifier: pid)?.terminate() != true { kill(pid, SIGTERM) }
    }

    /// Moves a copy before another copy of the same app, or to the end of them.
    func move(_ copy: DesktopCopy, before next: DesktopCopy?) {
        ListOrder.save(copies(of: copy.originalApp).map(\.id).moving(copy.id, before: next?.id))
        refresh()
    }

    /// Moves a normal app, with its copies, before another app, or to the end.
    func move(_ app: OriginalApp, before next: OriginalApp?) {
        ListOrder.save(originals.map(\.id).moving(app.id, before: next?.id))
        refresh()
    }

    /// Quits the copy, then moves its launcher and its data (with its login) to the Trash.
    func delete(_ copy: DesktopCopy) throws {
        refresh()
        if let pid = runningPIDs[copy.id] {
            kill(pid, SIGTERM)
            for _ in 0..<30 where kill(pid, 0) == 0 { Thread.sleep(forTimeInterval: 0.1) }
        }
        let fileManager = FileManager.default
        try fileManager.trashItem(at: copy.launcher, resultingItemURL: nil)
        if fileManager.fileExists(atPath: copy.dataFolder.path) {
            try fileManager.trashItem(at: copy.dataFolder, resultingItemURL: nil)
        }
        refresh()
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.refresh() }
    }

    /// First number from 2 whose launcher and data folder are both free.
    private func nextNumber(for app: InstalledApp) -> Int {
        let fileManager = FileManager.default
        return (2...).first { number in
            let name = "\(app.name) \(number)"
            return !fileManager.fileExists(atPath: Self.launcher(named: name).path)
                && !fileManager.fileExists(atPath: Self.dataRoot.appendingPathComponent(name).path)
        }!
    }

    private static func launcher(named name: String) -> URL {
        launcherFolder.appendingPathComponent("\(name).app")
    }

    /// True when the name can be a file name in Finder ("<name>.app", at most 255 bytes).
    private static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains(":")
            && "\(name).app".utf8.count <= 255
    }

    private static func writeInfo(_ info: [String: Any], name: String, to launcher: URL) throws {
        let named = info.merging(["CFBundleName": name, "CFBundleDisplayName": name]) { $1 }
        try PropertyListSerialization.data(fromPropertyList: named, format: .xml, options: 0)
            .write(to: launcher.appendingPathComponent("Contents/Info.plist"), options: .atomic)
    }

    private static func originals(of copies: [DesktopCopy]) -> [OriginalApp] {
        var seen: Set<String> = []
        let apps = copies.map(\.originalApp).filter { seen.insert($0.id).inserted }
        return ListOrder.sorted(apps, id: \.id, name: \.name)
    }

    private static func scanLaunchers() -> [DesktopCopy] {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: launcherFolder.path)) ?? []
        let copies = items.filter { $0.hasSuffix(".app") }
            .compactMap { DesktopCopy(launcher: launcherFolder.appendingPathComponent($0)) }
        return ListOrder.sorted(copies, id: \.id, name: \.name)
    }

    // MARK: Launcher script

    private static func script(in launcher: URL) -> URL {
        launcher.appendingPathComponent("Contents/MacOS/launch")
    }

    private static func writeScript(_ text: String, to launcher: URL) throws {
        let file = script(in: launcher)
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    private static func launchScript(app: InstalledApp, method: CopyMethod, dataFolder: URL) -> String {
        // Twin finds a running copy by its folder, in the arguments or in the environment.
        let start: String
        switch method {
        case .chromiumProfile:
            var setup = accountSetup[app.bundleID] ?? (app.isElectron ? CopyHome.ownLibrary : "")
            var switches = #"--user-data-dir="$DATA/app""#
            if app.isCodeEditor {
                // The editor's copies use the same extensions. Copilot and the state for all windows are the copy's own.
                setup += "\n" + #"export COPILOT_HOME="$DATA/copilot""#
                switches += #" --shared-data-dir="$DATA/shared""#
            }
            start = setup + "\n" + #"exec "$EXECUTABLE" "# + switches
        case .firefoxProfile:
            start = #"exec "$EXECUTABLE" -no-remote -profile "$DATA/app""#
        case .separateHome:
            start = CopyHome.ownHome + "\n" + #"exec "$EXECUTABLE""#
        }
        return """
        #!/bin/sh
        # Made by Twin: runs \(app.name) as a separate copy with its own data.
        EXECUTABLE=\(app.executable.path.shellQuoted)
        DATA=\(dataFolder.path.shellQuoted)
        mkdir -p "$DATA/app"

        \(start)

        """
    }

    private static func run(_ tool: String, _ arguments: String...) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {}
    }
}

/// Command lines of the user's running processes, each followed by its environment.
enum ProcessList {
    typealias Item = (pid: pid_t, command: String)

    static func snapshot() -> [Item] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axwwE", "-o", "pid=,command="]  // E: environment after the arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        do { try process.run() } catch { return [] }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: output, as: UTF8.self).split(separator: "\n").compactMap { line in
            let trimmed = line.drop { $0 == " " }
            guard let space = trimmed.firstIndex(of: " "), let pid = pid_t(trimmed[..<space]) else { return nil }
            return (pid, String(trimmed[trimmed.index(after: space)...]))
        }
    }
}
