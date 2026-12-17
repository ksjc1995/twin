import AppKit
import Security

// MARK: - How a copy gets its own data

/// The way a copy of an app keeps its data apart from the normal app.
enum CopyMethod: String {
    /// Electron apps and Chromium browsers: `--user-data-dir`.
    case chromiumProfile
    /// Firefox and other Gecko apps: `-profile <folder> -no-remote`.
    case firefoxProfile
    /// Other apps outside the sandbox: their own home folder for app data.
    case separateHome

    /// One line for the user about how separate the copy is.
    var summary: String {
        switch self {
        case .chromiumProfile:
            return "Own data folder, so the copy starts signed out. If it opens signed in as your normal account, this app keeps its login somewhere else."
        case .firefoxProfile:
            return "Own Firefox profile: separate login and data."
        case .separateHome:
            return "Own app data folder. Settings and Keychain logins stay shared with the normal app, so some apps stay signed in."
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
        let (method, reason) = Self.copyMethod(url: url, bundleID: bundleID)
        self.method = method
        self.unsupportedReason = reason
    }

    /// Apps in /Applications, /Applications/Utilities and ~/Applications, by name.
    static func all() -> [InstalledApp] {
        let folders = ["/Applications", "/Applications/Utilities", DesktopCopies.launcherFolder.path]
        return folders.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
                .filter { $0.hasSuffix(".app") }
                .compactMap { InstalledApp(url: URL(fileURLWithPath: folder).appendingPathComponent($0)) }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func copyMethod(url: URL, bundleID: String) -> (CopyMethod?, String) {
        if bundleID == Bundle.main.bundleIdentifier { return (nil, "This is Twin.") }
        if bundleID.hasPrefix("com.apple.") { return (nil, "Apple apps keep their data in system services.") }
        if isSandboxed(url) { return (nil, "App Store sandbox: macOS ties its data to the app itself.") }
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
}

/// A launcher app in ~/Applications that runs an installed app with its own data.
struct DesktopCopy: Equatable {
    let launcher: URL
    let name: String
    let original: URL
    let originalExecutable: URL
    let dataFolder: URL
    let method: CopyMethod

    var id: String { launcher.path }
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

    var errorDescription: String? {
        switch self {
        case .unsupported(let app, let reason): return "\(app) cannot be copied. \(reason)"
        case .notListed(let path): return "The launcher was written but Twin cannot read it: \(path)"
        }
    }
}

/// Makes, lists, opens, quits and deletes desktop copies, and opens and quits their normal apps.
/// Launchers in ~/Applications are the record.
@MainActor
final class DesktopCopies: NSObject {
    static let shared = DesktopCopies()
    static let bundlePrefix = "local.twin.clone."
    static let launcherFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    static let dataRoot = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Twin Clones")
    /// The launcher reads this to skip starting the normal app first.
    static let openAloneVariable = "TWIN_OPEN_ALONE"
    private static let lsregister =
        "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    /// Apps that keep their login outside their Chromium data folder. One entry per bundle id.
    private static let extraEnvironment: [String: String] = [
        // ChatGPT desktop: honours --user-data-dir only with this override; its login lives in CODEX_HOME.
        "com.openai.codex": #"export CODEX_ELECTRON_USER_DATA_PATH="$DATA/app" CODEX_HOME="$DATA/home""#,
    ]

    private(set) var copies: [DesktopCopy] = []
    /// The normal apps of the copies, one each, by name.
    private(set) var originals: [OriginalApp] = []
    private var runningPIDs: [String: pid_t] = [:]  // DesktopCopy.id → its main process
    private var originalPIDs: [String: pid_t] = [:]  // OriginalApp.id → its normal process
    private var timer: Timer?

    private override init() {
        super.init()
        refresh(notify: false)
    }

    func copy(_ id: String) -> DesktopCopy? { copies.first { $0.id == id } }
    func original(_ id: String) -> OriginalApp? { originals.first { $0.id == id } }
    func copies(of app: OriginalApp) -> [DesktopCopy] { copies.filter { $0.originalApp == app } }
    func isRunning(_ copy: DesktopCopy) -> Bool { runningPIDs[copy.id] != nil }
    func isRunning(_ app: OriginalApp) -> Bool { originalPIDs[app.id] != nil }
    func isOriginalRunning(_ copy: DesktopCopy) -> Bool { isRunning(copy.originalApp) }

    /// Rescans launchers and running processes every few seconds while Twin runs.
    func startWatching() {
        timer = Timer.scheduledTimer(timeInterval: 3, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
    }

    @objc private func tick() { refresh() }

    func refresh(notify: Bool = true) {
        let found = Self.scanLaunchers()
        let processes = ProcessList.snapshot()
        var pids: [String: pid_t] = [:]
        for copy in found {
            // The main process: the original executable with this copy's folder in its arguments or
            // environment ("ChatGPT 2/" must not match "ChatGPT 20/").
            let main = processes.first {
                $0.command.hasPrefix(copy.originalExecutable.path + " ") && $0.command.contains(copy.dataFolder.path + "/")
            }
            if let main { pids[copy.id] = main.pid }
        }
        let apps = Self.originals(of: found)
        var originalPIDs: [String: pid_t] = [:]
        for app in apps {
            // A normal app: the original executable with nothing from a Twin copy folder.
            let normal = processes.first {
                ($0.command == app.executable.path || $0.command.hasPrefix(app.executable.path + " "))
                    && !$0.command.contains(Self.dataRoot.path)
            }
            if let normal { originalPIDs[app.id] = normal.pid }
        }
        guard found != copies || pids != runningPIDs || originalPIDs != self.originalPIDs else { return }
        copies = found
        originals = apps
        runningPIDs = pids
        self.originalPIDs = originalPIDs
        if notify { NotificationCenter.default.post(name: .desktopCopiesDidChange, object: nil) }
    }

    /// Writes ~/Applications/<App> <n>.app. Making the same copy again keeps its data and login.
    @discardableResult
    func make(from app: InstalledApp, number: Int? = nil) throws -> DesktopCopy {
        guard let method = app.method else { throw CopyError.unsupported(app.name, app.unsupportedReason) }
        let number = number ?? nextNumber(for: app)
        let name = "\(app.name) \(number)"
        let launcher = Self.launcherFolder.appendingPathComponent("\(name).app")
        let data = Self.dataRoot.appendingPathComponent(name)
        let contents = launcher.appendingPathComponent("Contents")
        let fileManager = FileManager.default

        if fileManager.fileExists(atPath: launcher.path) { try fileManager.removeItem(at: launcher) }
        try fileManager.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        let script = contents.appendingPathComponent("MacOS/launch")
        try Self.launchScript(app: app, method: method, dataFolder: data).write(to: script, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let info: [String: Any] = [
            "CFBundleName": name,
            "CFBundleDisplayName": name,
            "CFBundleIdentifier": "\(Self.bundlePrefix)\(app.bundleID).\(number)",
            "CFBundleExecutable": "launch",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            DesktopCopy.InfoKey.original: app.url.path,
            DesktopCopy.InfoKey.executable: app.executable.path,
            DesktopCopy.InfoKey.dataFolder: data.path,
            DesktopCopy.InfoKey.method: method.rawValue,
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        NSWorkspace.shared.setIcon(app.icon, forFile: launcher.path, options: [])
        Self.run(Self.lsregister, "-f", launcher.path)

        refresh()
        guard let copy = copy(launcher.path) else { throw CopyError.notListed(launcher.path) }
        return copy
    }

    /// Opens the copy, or brings it to the front when it runs. `alone` skips starting the normal app first.
    func open(_ copy: DesktopCopy, alone: Bool) async throws {
        if let pid = runningPIDs[copy.id] { return Self.activate(pid) }
        let configuration = NSWorkspace.OpenConfiguration()
        if alone {
            configuration.environment = ProcessInfo.processInfo.environment.merging([Self.openAloneVariable: "1"]) { $1 }
        }
        try await launch(copy.launcher, configuration)
    }

    /// Opens the normal app, or brings it to the front when it runs. A copy runs the same app, so macOS
    /// would bring the copy forward on a plain open: Twin always starts a new instance of the normal app.
    func open(_ app: OriginalApp) async throws {
        refresh()  // the last scan can be 3 seconds old; a second normal instance must not start
        if let pid = originalPIDs[app.id] { return Self.activate(pid) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        try await launch(app.url, configuration)
    }

    func quit(_ copy: DesktopCopy) {
        guard let pid = runningPIDs[copy.id] else { return }
        Self.terminate(pid)
        refreshSoon()
    }

    /// Quits only the normal app. Its copies keep running.
    func quit(_ app: OriginalApp) {
        guard let pid = originalPIDs[app.id] else { return }
        Self.terminate(pid)
        refreshSoon()
    }

    private func launch(_ url: URL, _ configuration: NSWorkspace.OpenConfiguration) async throws {
        defer { refreshSoon() }
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func activate(_ pid: pid_t) {
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateIgnoringOtherApps])
    }

    private static func terminate(_ pid: pid_t) {
        if NSRunningApplication(processIdentifier: pid)?.terminate() != true { kill(pid, SIGTERM) }
    }

    /// Quits the copy, then moves its launcher and its data (with its login) to the Trash.
    func delete(_ copy: DesktopCopy) throws {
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
            return !fileManager.fileExists(atPath: Self.launcherFolder.appendingPathComponent("\(name).app").path)
                && !fileManager.fileExists(atPath: Self.dataRoot.appendingPathComponent(name).path)
        }!
    }

    private static func originals(of copies: [DesktopCopy]) -> [OriginalApp] {
        var seen: Set<String> = []
        return copies.map(\.originalApp)
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func scanLaunchers() -> [DesktopCopy] {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: launcherFolder.path)) ?? []
        return items.filter { $0.hasSuffix(".app") }
            .compactMap { DesktopCopy(launcher: launcherFolder.appendingPathComponent($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Launcher script

    private static func launchScript(app: InstalledApp, method: CopyMethod, dataFolder: URL) -> String {
        let start: String
        switch method {
        case .chromiumProfile:
            start = (extraEnvironment[app.bundleID].map { $0 + "\n" } ?? "") + #"exec "$EXECUTABLE" --user-data-dir="$DATA/app""#
        case .firefoxProfile:
            start = #"exec "$EXECUTABLE" -no-remote -profile "$DATA/app""#
        case .separateHome:
            // CFFIXED_USER_HOME moves Cocoa's home folder; Twin also finds the copy by this variable.
            start = """
            mkdir -p "$DATA/home/Library/Application Support" "$DATA/home/Library/Caches" "$DATA/home/Library/Preferences"
            export CFFIXED_USER_HOME="$DATA/home" HOME="$DATA/home"
            exec "$EXECUTABLE"
            """
        }
        return """
        #!/bin/sh
        # Made by Twin: runs \(app.name) as a separate copy with its own data.
        ORIGINAL=\(shellQuoted(app.url.path))
        EXECUTABLE=\(shellQuoted(app.executable.path))
        DATA=\(shellQuoted(dataFolder.path))
        COPIES=\(shellQuoted(dataRoot.path))
        mkdir -p "$DATA/app"

        # Both copies register as the same app. Start the normal app first, or its Dock icon brings
        # this copy to the front. Twin's "Open Alone" (\(openAloneVariable)) or holding Option skips this.
        # Normal app: the executable, with no Twin copy folder in its arguments or environment.
        original_running() {
          ps -axwwE -o command= | awk -v exe="$EXECUTABLE" -v copies="$COPIES" '
            index($0, exe) == 1 && (length($0) == length(exe) || substr($0, length(exe) + 1, 1) == " ") && !index($0, copies) { found = 1 }
            END { exit !found }'
        }
        option_down() {
          [ "$(osascript -l JavaScript -e 'ObjC.import("AppKit"); ($.NSEvent.modifierFlags & 524288) ? 1 : 0' 2>/dev/null)" = 1 ]
        }
        if [ -z "${\(openAloneVariable):-}" ] && ! original_running && ! option_down; then
          open -g -a "$ORIGINAL"
          for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do original_running && break; sleep 0.5; done
        fi

        \(start)

        """
    }

    private static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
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
    static func snapshot() -> [(pid: pid_t, command: String)] {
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
