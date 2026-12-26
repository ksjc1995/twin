import AppKit

// MARK: - Dialogs

@MainActor
enum Dialog {
    /// Shows an alert in front of other apps, then gives the keyboard back.
    @discardableResult
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        defer { Focus.giveBack() }
        return alert.runModal()
    }

    static func confirm(_ message: String, info: String = "", action: String = "OK") -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        return run(alert) == .alertFirstButtonReturn
    }

    /// Asks for one line of text. Returns nil on Cancel.
    static func ask(_ message: String, info: String = "", value: String, action: String) -> String? {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = value
        alert.accessoryView = field
        alert.layout()
        alert.window.initialFirstResponder = field
        return run(alert) == .alertFirstButtonReturn ? field.stringValue : nil
    }

    static func inform(_ message: String, _ info: String = "") {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        run(alert)
    }
}

/// Twin has no Dock icon, so it must not stay the active app when it shows no window.
@MainActor
enum Focus {
    /// Gives the keyboard back to the app that had it before, unless a Twin window is open.
    static func giveBack() {
        DispatchQueue.main.async {  // a window that closes is still visible until then
            guard NSApp.modalWindow == nil, !NSApp.windows.contains(where: { $0.isVisible && $0.level == .normal }) else { return }
            NSApp.hide(nil)
        }
    }
}
