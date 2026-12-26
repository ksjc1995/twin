import AppKit

/// Asks which installed app to copy. Apps that cannot be copied are listed but disabled, with the reason.
@MainActor
final class NewCopyForm: NSObject {
    private let apps = InstalledApp.all()
    private let popup = NSPopUpButton(frame: NSRect(x: 0, y: 36, width: 360, height: 26), pullsDown: false)
    private let note = NSTextField(wrappingLabelWithString: "")

    static func ask() -> InstalledApp? { NewCopyForm().run() }

    private func run() -> InstalledApp? {
        guard apps.contains(where: { $0.method != nil }) else {
            Dialog.inform("No app can be copied", "Twin found no app in your Applications folders that it can copy.")
            return nil
        }
        popup.autoenablesItems = false
        for app in apps {
            let item = NSMenuItem(title: app.method == nil ? "\(app.name) (cannot copy)" : app.name, action: nil, keyEquivalent: "")
            let image = app.icon
            image.size = NSSize(width: 16, height: 16)
            item.image = image
            item.isEnabled = app.method != nil
            item.toolTip = app.method?.summary ?? app.unsupportedReason
            popup.menu?.addItem(item)
        }
        popup.target = self
        popup.action = #selector(selectionChanged)
        if let first = apps.firstIndex(where: { $0.method != nil }) { popup.selectItem(at: first) }
        note.frame = NSRect(x: 0, y: 0, width: 360, height: 30)
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        selectionChanged()

        let form = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 64))
        form.addSubview(popup)
        form.addSubview(note)
        let alert = NSAlert()
        alert.messageText = "New Desktop Copy"
        alert.informativeText = "Makes a second copy of an app with its own login. It appears in your Applications folder as “<App> 2”."
        alert.addButton(withTitle: "Make Copy")
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = form
        guard Dialog.run(alert) == .alertFirstButtonReturn, apps.indices.contains(popup.indexOfSelectedItem) else { return nil }
        let app = apps[popup.indexOfSelectedItem]
        return app.method == nil ? nil : app
    }

    @objc private func selectionChanged() {
        let index = popup.indexOfSelectedItem
        guard apps.indices.contains(index) else { return }
        note.stringValue = apps[index].method?.summary ?? apps[index].unsupportedReason
    }
}
