import AppKit

/// The page for a desktop app: a copy (open it, sign in, quit, find its data, delete it)
/// or a normal app (open it, quit it). Buttons send their actions up the responder chain to the window controller.
@MainActor
final class DesktopAppPanel: NSView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let summary = NSTextField(wrappingLabelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let openButton = NSButton(title: "Open", target: nil, action: #selector(BrowserWindowController.openCopy(_:)))
    private let quitButton = NSButton(title: "Quit", target: nil, action: #selector(BrowserWindowController.quitCopy(_:)))
    private let aloneButton = NSButton(title: "Open Alone to Sign In", target: nil,
                                       action: #selector(BrowserWindowController.openCopyAlone(_:)))
    private let aloneHint = NSTextField(wrappingLabelWithString: "")
    private let folder = NSTextField(labelWithString: "")
    private let revealButton = NSButton(title: "Show in Finder", target: nil,
                                        action: #selector(BrowserWindowController.revealCopyData(_:)))
    private lazy var folderRow = NSStackView(views: [folder, revealButton])
    private let deleteButton = NSButton(title: "Delete Copy…", target: nil,
                                        action: #selector(BrowserWindowController.deleteCopy(_:)))
    /// Shown for a copy only: Twin does not own the normal app's login or data.
    private var copyOnlyViews: [NSView] { [aloneButton, aloneHint, folderRow, deleteButton] }

    init() {
        super.init(frame: .zero)
        icon.imageScaling = .scaleProportionallyUpOrDown
        title.font = .systemFont(ofSize: 26, weight: .semibold)
        for label in [summary, aloneHint] {
            label.alignment = .center
            label.textColor = .secondaryLabelColor
            label.preferredMaxLayoutWidth = 440
        }
        aloneHint.font = .systemFont(ofSize: 11)
        status.font = .systemFont(ofSize: 13, weight: .medium)
        folder.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        folder.textColor = .secondaryLabelColor
        folder.lineBreakMode = .byTruncatingMiddle
        folder.isSelectable = true
        folder.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        openButton.bezelColor = .controlAccentColor
        deleteButton.contentTintColor = .systemRed

        let actions = NSStackView(views: [openButton, quitButton])
        let stack = NSStackView(views: [icon, title, summary, status, actions, aloneButton, aloneHint, folderRow, deleteButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.setCustomSpacing(6, after: title)
        stack.setCustomSpacing(18, after: status)
        stack.setCustomSpacing(24, after: aloneHint)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 96),
            icon.heightAnchor.constraint(equalToConstant: 96),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 480),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            folderRow.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ copy: DesktopCopy, running: Bool, originalRunning: Bool) {
        showCommon(icon: copy.icon, name: copy.name, running: running, copy: true)
        summary.stringValue = "Runs \(copy.originalName) with its own data. \(copy.method.summary)"
        openButton.action = #selector(BrowserWindowController.openCopy(_:))
        quitButton.action = #selector(BrowserWindowController.quitCopy(_:))
        aloneButton.isEnabled = !running
        aloneHint.stringValue = originalRunning
            ? "If a sign-in link from your browser opens the normal \(copy.originalName), quit \(copy.originalName), then use this button."
            : "Starts only this copy, so a sign-in link from your browser reaches it."
        folder.stringValue = (copy.dataFolder.path as NSString).abbreviatingWithTildeInPath
    }

    func show(_ app: OriginalApp, running: Bool) {
        showCommon(icon: app.icon, name: app.name, running: running, copy: false)
        summary.stringValue = "The normal app, with your usual login and data. Twin opens it on its own, even while a copy runs."
        openButton.action = #selector(BrowserWindowController.openOriginal(_:))
        quitButton.action = #selector(BrowserWindowController.quitOriginal(_:))
    }

    private func showCommon(icon image: NSImage, name: String, running: Bool, copy: Bool) {
        icon.image = image
        title.stringValue = name
        status.stringValue = running ? "● Running" : "○ Not running"
        status.textColor = running ? .systemGreen : .secondaryLabelColor
        openButton.title = running ? "Show" : "Open"
        quitButton.isEnabled = running
        for view in copyOnlyViews { view.isHidden = !copy }
    }
}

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
        guard alert.runModal() == .alertFirstButtonReturn, apps.indices.contains(popup.indexOfSelectedItem) else { return nil }
        let app = apps[popup.indexOfSelectedItem]
        return app.method == nil ? nil : app
    }

    @objc private func selectionChanged() {
        let index = popup.indexOfSelectedItem
        guard apps.indices.contains(index) else { return }
        note.stringValue = apps[index].method?.summary ?? apps[index].unsupportedReason
    }
}
