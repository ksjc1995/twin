import AppKit

/// A terminal tool with its own account: a command such as `claude-2`, which also opens from Twin's list.
struct TerminalCopy: Equatable, Codable {
    /// What the user types in a terminal. It never changes, so the copy keeps its folder and login.
    let command: String
    var name: String
    let tool: String
    /// Where the tool was when the copy was made: used when the terminal does not find it.
    let toolPath: String
    /// The data folder of the desktop copy whose login this copy uses.
    let account: String?

    var folder: URL { TerminalCopies.root.appendingPathComponent(command) }
    var id: String { folder.path }
    /// The extension opens it in the user's terminal app.
    var script: URL { folder.appendingPathComponent("\(command).command") }
    /// The command in the user's terminal: a link to the script.
    var link: URL { TerminalCopies.linkFolder.appendingPathComponent(command) }
    var record: URL { Self.record(in: folder) }

    static func record(in folder: URL) -> URL { folder.appendingPathComponent("copy.plist") }

    init(command: String, name: String, tool: String, toolPath: String, account: String?) {
        (self.command, self.name, self.tool, self.toolPath, self.account) = (command, name, tool, toolPath, account)
    }

    /// Reads a copy's folder; nil for any other folder.
    init?(folder: URL) {
        guard let data = try? Data(contentsOf: Self.record(in: folder)),
              let copy = try? PropertyListDecoder().decode(TerminalCopy.self, from: data),
              copy.command == folder.lastPathComponent else { return nil }
        self = copy
    }
}

extension Notification.Name {
    static let terminalCopiesDidChange = Notification.Name("TwinTerminalCopiesDidChange")
}

enum TerminalCopyError: LocalizedError {
    case commandNotFound(String)
    case emptyName
    case nameTaken(String)
    case inUse(String)
    case noTerminal

    var errorDescription: String? {
        switch self {
        case .commandNotFound(let command): return "Your terminal has no command “\(command)”."
        case .emptyName: return "The name is empty."
        case .nameTaken(let name): return "Another copy has the name “\(name)”."
        case .inUse(let name): return "Close \(name) in your terminal first."
        case .noTerminal: return "macOS has no app for terminal commands."
        }
    }
}

/// Makes, lists, renames, opens and deletes copies of terminal tools. Their folders are the record.
@MainActor
final class TerminalCopies {
    static let shared = TerminalCopies()
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Twin Terminal Copies")
    static let linkFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin")
    /// `defaults write local.twin.app terminalApp /Applications/iTerm.app`: another terminal than the default one.
    private static let terminalAppKey = "terminalApp"

    private(set) var copies: [TerminalCopy] = []
    private var running: Set<String> = []  // TerminalCopy.id

    private init() { refresh(notify: false) }

    func isRunning(_ copy: TerminalCopy) -> Bool { running.contains(copy.id) }

    func refresh(notify: Bool = true, processes: [ProcessList.Item] = ProcessList.snapshot()) {
        let found = Self.scan()
        let running = Set(found.filter { copy in
            // bash runs the script while the tool is open. Its path is the script or the link to it.
            let starts = [copy.script, copy.link].map { "/bin/bash \($0.path)" }
            return processes.contains { process in starts.contains { process.command == $0 || process.command.hasPrefix($0 + " ") } }
        }.map(\.id))
        guard found != copies || running != self.running else { return }
        copies = found
        self.running = running
        if notify { NotificationCenter.default.post(name: .terminalCopiesDidChange, object: nil) }
    }

    /// Makes the next copy of a command that the user's terminal knows. `account` is a desktop copy whose login it uses.
    @discardableResult
    func make(tool command: String, account: DesktopCopy? = nil, path: [String]) throws -> TerminalCopy {
        guard let tool = Self.find(command, in: path) else { throw TerminalCopyError.commandNotFound(command) }
        let number = nextNumber(for: command, path: path)
        let copy = TerminalCopy(command: "\(command)-\(number)", name: "\(TerminalTool.named(command).title) \(number)",
                                tool: command, toolPath: tool.path, account: account?.dataFolder.path)
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: copy.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Self.writeScript(of: copy)
        try fileManager.createDirectory(at: Self.linkFolder, withIntermediateDirectories: true)
        try fileManager.createSymbolicLink(at: copy.link, withDestinationURL: copy.script)
        try Self.writeRecord(of: copy)  // last: a copy is listed only when it is complete
        refresh()
        return copy
    }

    /// Changes the name in the list. The command and the login stay.
    func rename(_ copy: TerminalCopy, to newName: String) throws {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw TerminalCopyError.emptyName }
        guard !copies.contains(where: { $0.id != copy.id && $0.name == name }) else { throw TerminalCopyError.nameTaken(name) }
        var renamed = copy
        renamed.name = name
        try Self.writeRecord(of: renamed)
        refresh()
    }

    /// Opens a new terminal window or tab with the tool. A tool can run in more than one.
    func open(_ copy: TerminalCopy) async throws {
        let chosen = UserDefaults.standard.string(forKey: Self.terminalAppKey).map { URL(fileURLWithPath: $0) }
        guard let terminal = chosen ?? NSWorkspace.shared.urlForApplication(toOpen: copy.script) else { throw TerminalCopyError.noTerminal }
        _ = try await NSWorkspace.shared.open([copy.script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Removes the command and moves the copy's folder, with its login, to the Trash. The login of a desktop copy stays.
    func delete(_ copy: TerminalCopy) throws {
        refresh()
        guard !isRunning(copy) else { throw TerminalCopyError.inUse(copy.name) }
        let fileManager = FileManager.default
        try fileManager.trashItem(at: copy.folder, resultingItemURL: nil)
        if (try? fileManager.destinationOfSymbolicLink(atPath: copy.link.path)) == copy.script.path {
            try fileManager.removeItem(at: copy.link)
        }
        refresh()
    }

    /// Moves a copy before another copy, or to the end.
    func move(_ copy: TerminalCopy, before next: TerminalCopy?) {
        ListOrder.save(copies.map(\.id).moving(copy.id, before: next?.id))
        refresh()
    }

    /// Gives copies made by an older Twin the current script. A running copy uses it from its next start.
    /// Returns the copies whose script changed.
    @discardableResult
    func updateScripts() throws -> [TerminalCopy] {
        try copies.filter { copy in
            guard Self.scriptText(for: copy) != (try? String(contentsOf: copy.script, encoding: .utf8)) else { return false }
            try Self.writeScript(of: copy)
            return true
        }
    }

    /// The first program with this name in the folders of a search path.
    static func find(_ command: String, in path: [String]) -> URL? {
        guard !command.isEmpty, !command.contains("/"), !command.hasPrefix(".") else { return nil }
        return path.lazy.map { URL(fileURLWithPath: $0).appendingPathComponent(command) }.first { file in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder) && !isFolder.boolValue
                && FileManager.default.isExecutableFile(atPath: file.path)
                && !file.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/")  // a copy
        }
    }

    /// First number from 2 whose folder and command are free.
    private func nextNumber(for command: String, path: [String]) -> Int {
        let fileManager = FileManager.default
        return (2...).first { number in
            let name = "\(command)-\(number)"
            let places = [Self.root.path, Self.linkFolder.path] + path
            return !places.contains { (try? fileManager.attributesOfItem(atPath: "\($0)/\(name)")) != nil }  // also a broken link
        }!
    }

    private static func scan() -> [TerminalCopy] {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return ListOrder.sorted(folders.compactMap { TerminalCopy(folder: root.appendingPathComponent($0)) }, id: \.id, name: \.name)
    }

    private static func writeRecord(of copy: TerminalCopy) throws {
        try PropertyListEncoder().encode(copy).write(to: copy.record, options: .atomic)
    }

    // MARK: Script

    private static func writeScript(of copy: TerminalCopy) throws {
        try scriptText(for: copy).write(to: copy.script, atomically: true, encoding: .utf8)  // a running bash keeps the old file
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: copy.script.path)
    }

    private static func scriptText(for copy: TerminalCopy) -> String {
        let tool = TerminalTool.named(copy.tool)
        let account: String
        if let path = copy.account, let desktop = tool.desktopAccount {
            account = """
            ACCOUNT=\(path.shellQuoted)
            [ -d "$ACCOUNT/\(desktop.folder)" ] || { echo "\(copy.command) uses the login of a desktop copy that is not there: $ACCOUNT"; exit 1; }
            \(desktop.setup)
            """
        } else {
            account = "(umask 077; mkdir -p \"$DATA\")\n" + tool.setup
        }
        return """
        #!/bin/bash
        # Made by Twin: runs \(copy.tool) as a separate copy with its own account.
        TOOL=\(copy.tool.shellQuoted)
        TOOL_PATH=\(copy.toolPath.shellQuoted)
        DATA=\(copy.folder.appendingPathComponent("data").path.shellQuoted)
        PATH="$PATH:$(dirname "$TOOL_PATH")"  # the terminal can start without the user's shell settings
        PROGRAM="$(command -v "$TOOL")" || { echo "$TOOL is not installed."; exit 1; }
        if [ . -ef "$(dirname "$DATA")" ]; then  # opened from Twin, not typed in a folder
          cd "$HOME" || exit 1
          printf '\\033]0;%s\\007' \(copy.command.shellQuoted)
        fi

        \(account)

        "$PROGRAM" "$@"  # not exec: Twin sees by this script that the copy is open
        exit

        """
    }
}
