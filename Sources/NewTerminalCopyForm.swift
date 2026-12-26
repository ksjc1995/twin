import AppKit

/// Asks which terminal tool to copy and, when desktop copies have a login that fits, which account it uses.
@MainActor
final class NewTerminalCopyForm: NSObject, NSComboBoxDelegate {
    struct Input {
        let tool: String
        let account: DesktopCopy?
    }

    private let command = NSComboBox(frame: NSRect(x: 0, y: 36, width: 300, height: 26))
    private let account = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26), pullsDown: false)

    /// `path`: the folders where the user's terminal finds commands.
    static func ask(path: [String]) -> Input? { NewTerminalCopyForm().run(path: path) }

    private func run(path: [String]) -> Input? {
        let installed = TerminalTool.suggestions.filter { TerminalCopies.find($0, in: path) != nil }
        command.addItems(withObjectValues: installed)
        command.stringValue = installed.first ?? ""
        command.placeholderString = "Command, e.g. claude"
        command.setAccessibilityLabel("Command")
        command.delegate = self
        account.setAccessibilityLabel("Account")
        showAccounts(for: command.stringValue)

        let form = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 64))
        form.addSubview(command)
        form.addSubview(account)
        let alert = NSAlert()
        alert.messageText = "New Terminal Copy"
        alert.informativeText = "Pick a terminal tool, or type any command. The copy has its own login."
        alert.addButton(withTitle: "Make Copy")
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = form
        alert.layout()
        alert.window.initialFirstResponder = command
        guard Dialog.run(alert) == .alertFirstButtonReturn else { return nil }
        let tool = command.stringValue.trimmingCharacters(in: .whitespaces)
        showAccounts(for: tool)
        return Input(tool: tool, account: account.selectedItem?.representedObject as? DesktopCopy)
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        if let picked = command.objectValueOfSelectedItem as? String { showAccounts(for: picked) }
    }

    func controlTextDidChange(_ notification: Notification) { showAccounts(for: command.stringValue) }

    private func showAccounts(for tool: String) {
        let copies = Self.accounts(for: tool)
        account.isHidden = copies.isEmpty
        let titles = ["New login"] + copies.map { "Login of \($0.name)" }
        guard titles != account.itemTitles else { return }  // keeps the user's choice
        account.removeAllItems()
        for (title, copy) in zip(titles, [nil] + copies.map(Optional.some)) {
            account.addItem(withTitle: title)
            account.lastItem?.representedObject = copy
        }
    }

    /// Desktop copies whose login the tool can use.
    static func accounts(for tool: String) -> [DesktopCopy] {
        guard let desktop = TerminalTool.named(tool).desktopAccount else { return [] }
        return DesktopCopies.shared.copies.filter { InstalledApp(url: $0.original)?.bundleID == desktop.bundleID }
    }
}
