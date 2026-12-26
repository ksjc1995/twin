import Foundation

extension String {
    /// The text as one word of a shell script.
    var shellQuoted: String { "'" + replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

/// The folders where the user's terminal finds commands. Twin does not start from a terminal, so it asks the
/// login shell once. A shell with many settings needs some seconds, so this runs in the background.
@MainActor
enum ShellPath {
    private static let fallback = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
    private static var lookup: Task<[String], Never>?

    static func folders() async -> [String] {
        let running = lookup ?? Task.detached { askShell() ?? fallback }
        lookup = running
        return await running.value
    }

    private nonisolated static func askShell() -> [String]? {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("twin-path-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
        defer { try? FileManager.default.removeItem(at: output) }
        guard let file = try? FileHandle(forWritingTo: output) else { return nil }
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        shell.arguments = ["-lic", "/usr/bin/env"]  // the same line in every shell
        shell.standardInput = FileHandle.nullDevice
        shell.standardOutput = file  // a file, not a pipe: a program that the shell leaves running keeps a pipe open
        shell.standardError = FileHandle.nullDevice
        guard (try? shell.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { if shell.isRunning { shell.terminate() } }
        shell.waitUntilExit()
        let lines = (try? String(contentsOf: output, encoding: .utf8))?.split(separator: "\n") ?? []
        return lines.last { $0.hasPrefix("PATH=") }?.dropFirst(5).split(separator: ":").map(String.init)
    }
}
