import AppKit

// MARK: - Dialogs

@MainActor
enum Dialog {
    static func confirm(_ message: String, info: String = "", action: String = "OK") -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func inform(_ message: String, _ info: String = "") {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.runModal()
    }
}
