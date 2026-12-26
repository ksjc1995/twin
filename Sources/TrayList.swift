import AppKit

/// Works with the first click, also while another app is active.
private final class FirstClickTable: NSTableView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The list below the menu bar icon: each normal app with its copies, the terminal copies, then the web profiles.
/// A click opens a row. A drag changes the order. "+" makes a copy or a profile.
@MainActor
final class TrayList: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSMenuItemValidation {
    private enum Row {
        case header(String)
        case original(OriginalApp)
        case copy(DesktopCopy)
        case terminal(TerminalCopy)
        case web(Profile)
        case action(String, Selector)  // shown when a section is empty
    }

    private static let width: CGFloat = 228
    private static let margin: CGFloat = 6
    private static let footerHeight: CGFloat = 32
    private static let profileColors: [NSColor] = [.systemBlue, .systemPurple, .systemPink, .systemOrange, .systemGreen, .systemTeal]
    private static let rowType = NSPasteboard.PasteboardType("local.twin.list-row")

    private let store = ProfileStore.shared
    private let copies = DesktopCopies.shared
    private let terminalCopies = TerminalCopies.shared
    private var timer: Timer?
    private let table = FirstClickTable()
    private var rows: [Row] = []
    /// Called when the list needs another height.
    var onSize: () -> Void = {}
    /// Called when the user chose something, so the list must close.
    var onDone: () -> Void = {}

    override func loadView() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        table.registerForDraggedTypes([Self.rowType])

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let line = NSBox()
        line.boxType = .separator
        let add = Self.iconButton("plus", "New", #selector(showNewMenu(_:)), target: self)
        let settings = Self.iconButton("gearshape", "Settings", #selector(showSettingsMenu(_:)), target: self)

        view = NSView()
        for part in [scroll, line, add, settings] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.margin),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.margin),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.margin),
            scroll.bottomAnchor.constraint(equalTo: line.topAnchor, constant: -Self.margin),
            line.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.margin + 7),
            line.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.margin - 7),
            line.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.footerHeight),
            add.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.margin),
            settings.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.margin),
        ] + [add, settings].flatMap {
            [$0.topAnchor.constraint(equalTo: line.bottomAnchor), $0.bottomAnchor.constraint(equalTo: view.bottomAnchor),
             $0.widthAnchor.constraint(equalToConstant: 34)]
        })

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(rebuild), name: .profilesDidChange, object: nil)
        center.addObserver(self, selector: #selector(rebuild), name: .desktopCopiesDidChange, object: nil)
        center.addObserver(self, selector: #selector(rebuild), name: .terminalCopiesDidChange, object: nil)
        rebuild()
    }

    private static func iconButton(_ symbol: String, _ label: String, _ action: Selector, target: AnyObject) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!, target: target, action: action)
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.sendAction(on: .leftMouseDown)  // as a menu does
        return button
    }

    func willShow() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(timeInterval: 2, target: self, selector: #selector(refreshCopies), userInfo: nil, repeats: true)
        refreshCopies()
        table.scrollRowToVisible(0)
    }

    func didHide() {
        timer?.invalidate()
        timer = nil
    }

    /// Looks for new, changed, started and stopped copies, while the user looks at the list.
    @objc private func refreshCopies() {
        let processes = ProcessList.snapshot()
        copies.refresh(processes: processes)
        terminalCopies.refresh(processes: processes)
    }

    func size(limit: CGFloat) -> NSSize {
        let content = rows.indices.reduce(0) { $0 + tableView(table, heightOfRow: $1) }
        return NSSize(width: Self.width, height: min(content + Self.margin * 2 + 1 + Self.footerHeight, limit))
    }

    // MARK: Rows

    @objc private func rebuild() {
        let desktop = copies.originals.flatMap { app in [Row.original(app)] + copies.copies(of: app).map(Row.copy) }
        rows = [.header("Desktop Apps")]
            + (desktop.isEmpty ? [.action("Copy a desktop app…", #selector(newDesktopCopy))] : desktop)
            + (terminalCopies.copies.isEmpty ? [] : [.header("Terminal")] + terminalCopies.copies.map(Row.terminal))
            + [.header("Web Profiles")]
            + (store.profiles.isEmpty ? [.action("Add a web profile…", #selector(newProfile))] : store.profiles.map(Row.web))
        table.reloadData()
        onSize()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .header = rows[row] { return row == 0 ? 22 : 34 }
        return 28
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let open: () -> Void = { [weak self] in self?.open(row) }
        switch rows[row] {
        case .header(let title):
            return Self.header(title, hasLine: row > 0)
        case .action(let title, _):
            return TrayRow(icon: NSImageView(image: NSImage(systemSymbolName: "plus", accessibilityDescription: nil)!),
                           title: title, isRunning: nil, shortcut: nil, menu: NSMenu(), onOpen: open)
        case .original(let app):
            return TrayRow(icon: NSImageView(image: app.icon), title: app.name, isRunning: copies.isRunning(app),
                           shortcut: shortcut(ofRow: row), menu: menu(for: rows[row]), onOpen: open)
        case .copy(let copy):
            let view = TrayRow(icon: NSImageView(image: copy.icon), title: copy.name, isRunning: copies.isRunning(copy),
                               shortcut: shortcut(ofRow: row), menu: menu(for: rows[row]), onOpen: open)
            // macOS can give a sign-in link from the browser to the normal app.
            if copies.isRunning(copy.originalApp) { view.toolTip = "To sign in to this copy, quit the normal \(copy.originalName) first." }
            return view
        case .terminal(let copy):
            let icon = NSImageView(image: NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)!)
            icon.contentTintColor = .secondaryLabelColor
            let view = TrayRow(icon: icon, title: copy.name, isRunning: terminalCopies.isRunning(copy), shortcut: nil,
                               menu: menu(for: rows[row]), onOpen: open)
            view.toolTip = "Or type \(copy.command) in a terminal."
            return view
        case .web(let profile):
            let icon = NSImageView(image: NSImage(systemSymbolName: "person.crop.circle.fill", accessibilityDescription: nil)!)
            icon.contentTintColor = Self.profileColors[(store.profiles.firstIndex(of: profile) ?? 0) % Self.profileColors.count]
            let view = TrayRow(icon: icon, title: profile.name, isRunning: nil, shortcut: nil, menu: menu(for: rows[row]), onOpen: open)
            view.toolTip = profile.host
            return view
        }
    }

    private static func header(_ title: String, hasLine: Bool) -> NSView {
        let view = NSView()
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        let line = NSBox()
        line.boxType = .separator
        line.isHidden = !hasLine
        for part in [label, line] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 7),
            label.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
            line.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            line.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 7),
            line.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -7),
        ])
        return view
    }

    /// Rows of normal apps and copies, in list order: ⌃⌥1 is the first one.
    private var desktopRows: [Int] {
        rows.indices.filter {
            switch rows[$0] {
            case .original, .copy: return true
            case .header, .terminal, .web, .action: return false
            }
        }
    }

    private func shortcut(ofRow row: Int) -> String? {
        desktopRows.firstIndex(of: row).flatMap { $0 < GlobalShortcuts.count ? GlobalShortcuts.label($0) : nil }
    }

    // MARK: Open

    @objc private func rowClicked() {
        if rows.indices.contains(table.clickedRow) { open(table.clickedRow) }
    }

    /// Opens the desktop app at this place among the desktop rows, also while the list is closed.
    func openDesktopApp(at index: Int) {
        copies.refresh()  // the list can be old: a copy can be new or gone
        if desktopRows.indices.contains(index) { open(desktopRows[index]) }
    }

    /// Opens the row's app or web profile, or brings it to the front when it is open.
    private func open(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        switch rows[row] {
        case .header: return
        case .original(let app): open(app.name) { try await self.copies.open(app) }
        case .copy(let copy): open(copy.name) { try await self.copies.open(copy) }
        case .terminal(let copy): open(copy.name) { try await self.terminalCopies.open(copy) }
        case .web(let profile):
            onDone()
            WebWindows.show(profile)
        case .action(_, let action): NSApp.sendAction(action, to: self, from: nil)
        }
    }

    private func open(_ name: String, _ action: @escaping @MainActor () async throws -> Void) {
        onDone()
        Task {
            do { try await action() } catch { Dialog.inform("Could not open \(name)", error.localizedDescription) }
        }
    }

    // MARK: Menus. A row's menu items carry the app, copy or profile.

    private func menu(for row: Row) -> NSMenu {
        let entries: [(String, Selector)]
        let target: Any
        switch row {
        case .original(let app):
            target = app
            entries = copies.isRunning(app) ? [("Quit", #selector(quit(_:)))] : []
        case .copy(let copy):
            target = copy
            entries = (copies.isRunning(copy) ? [("Quit", #selector(quit(_:)))] : []) + Self.copyEntries
        case .terminal(let copy):
            target = copy
            entries = Self.copyEntries
        case .web(let profile):
            target = profile.id
            entries = [("Edit…", #selector(editProfile(_:))),
                       ("Sign Out…", #selector(signOutProfile(_:))),
                       ("Delete…", #selector(deleteProfile(_:)))]
        case .header, .action:
            return NSMenu()
        }
        return Self.menu(entries, target: self, object: target)
    }

    /// The same for each kind of copy.
    private static let copyEntries: [(String, Selector)] = [
        ("Rename Copy…", #selector(renameCopy(_:))),
        ("Show Data in Finder", #selector(revealCopyData(_:))),
        ("Delete Copy…", #selector(deleteCopy(_:))),
    ]

    private static func menu(_ entries: [(String, Selector)], target: AnyObject, object: Any? = nil) -> NSMenu {
        let menu = NSMenu()
        for (title, action) in entries {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = object
        }
        return menu
    }

    @objc private func showNewMenu(_ sender: NSButton) {
        Self.menu([("Desktop Copy…", #selector(newDesktopCopy)), ("Terminal Copy…", #selector(newTerminalCopy)),
                   ("Web Profile…", #selector(newProfile))], target: self)
            .popUp(positioning: nil, at: NSPoint(x: 0, y: sender.isFlipped ? sender.bounds.maxY + 4 : -4), in: sender)
    }

    @objc private func showSettingsMenu(_ sender: NSButton) {
        Self.menu([("Open at Login", #selector(toggleLoginItem)), ("Quit Twin", #selector(quitTwin))], target: self)
            .popUp(positioning: nil, at: NSPoint(x: 0, y: sender.isFlipped ? sender.bounds.maxY + 4 : -4), in: sender)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleLoginItem) { item.state = LoginItem.isOn ? .on : .off }
        return true
    }

    // MARK: Actions

    @objc private func quit(_ item: NSMenuItem) {
        if let app = item.representedObject as? OriginalApp { copies.quit(app) }
        if let copy = item.representedObject as? DesktopCopy { copies.quit(copy) }
    }

    @objc private func newDesktopCopy() {
        onDone()
        guard let app = NewCopyForm.ask() else { return }
        do { try copies.make(from: app) } catch { Dialog.inform("Could not make the copy", error.localizedDescription) }
    }

    @objc private func newTerminalCopy() {
        onDone()
        Task {
            let path = await ShellPath.folders()
            // Not inside this task: a dialog would stop all other tasks of the app.
            perform(#selector(askTerminalCopy(path:)), with: path, afterDelay: 0)
        }
    }

    @objc private func askTerminalCopy(path: [String]) {
        guard let input = NewTerminalCopyForm.ask(path: path) else { return }
        do { try terminalCopies.make(tool: input.tool, account: input.account, path: path) } catch {
            Dialog.inform("Could not make the copy", error.localizedDescription)
        }
    }

    @objc private func renameCopy(_ item: NSMenuItem) {
        let copy = item.representedObject
        guard let old = (copy as? DesktopCopy)?.name ?? (copy as? TerminalCopy)?.name else { return }
        onDone()
        let info = copy is DesktopCopy ? "Changes the name in Twin and in your Applications folder. The copy stays signed in."
            : "Changes the name in Twin. The command and the login stay."
        guard let name = Dialog.ask("Rename “\(old)”", info: info, value: old, action: "Rename") else { return }
        do {
            if let copy = copy as? DesktopCopy { try copies.rename(copy, to: name) }
            if let copy = copy as? TerminalCopy { try terminalCopies.rename(copy, to: name) }
        } catch { Dialog.inform("Could not rename \(old)", error.localizedDescription) }
    }

    @objc private func revealCopyData(_ item: NSMenuItem) {
        guard let folder = (item.representedObject as? DesktopCopy)?.dataFolder
                ?? (item.representedObject as? TerminalCopy)?.folder else { return }
        onDone()
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    @objc private func deleteCopy(_ item: NSMenuItem) {
        if let copy = item.representedObject as? DesktopCopy {
            delete(copy.name, info: "Moves the launcher and the copy's data, with its login, to the Trash. \(copy.originalName) itself does not change.") {
                try self.copies.delete(copy)
            }
        }
        if let copy = item.representedObject as? TerminalCopy {
            let login = copy.account.map { "The login stays in \(URL(fileURLWithPath: $0).lastPathComponent)." }
                ?? "Its data and login go to the Trash."
            delete(copy.name, info: "Removes the command \(copy.command). \(login) \(copy.tool) itself does not change.") {
                try self.terminalCopies.delete(copy)
            }
        }
    }

    private func delete(_ name: String, info: String, _ action: () throws -> Void) {
        onDone()
        guard Dialog.confirm("Delete “\(name)”?", info: info, action: "Delete") else { return }
        do { try action() } catch { Dialog.inform("Could not delete \(name)", error.localizedDescription) }
    }

    @objc private func newProfile() {
        onDone()
        guard let input = ProfileForm.ask(title: "New Web Profile", name: "Account \(store.profiles.count + 1)",
                                          url: ProfileStore.presetURLs[0]) else { return }
        WebWindows.show(store.add(name: input.name, homeURL: input.url))
    }

    private func profile(of item: NSMenuItem) -> Profile? { (item.representedObject as? UUID).flatMap(store.profile) }

    @objc private func editProfile(_ item: NSMenuItem) {
        guard var profile = profile(of: item) else { return }
        onDone()
        guard let input = ProfileForm.ask(title: "Edit Profile", name: profile.name, url: profile.homeURL) else { return }
        profile.name = input.name
        profile.homeURL = input.url
        store.update(profile)
    }

    @objc private func signOutProfile(_ item: NSMenuItem) {
        guard let profile = profile(of: item) else { return }
        onDone()
        guard Dialog.confirm("Sign out of “\(profile.name)”?",
                             info: "Deletes cookies and site data for this profile only. Other profiles stay signed in.",
                             action: "Sign Out") else { return }
        Task { await WebSession.signOut(profile.id) }
    }

    @objc private func deleteProfile(_ item: NSMenuItem) {
        guard let profile = profile(of: item) else { return }
        onDone()
        guard Dialog.confirm("Delete “\(profile.name)”?", info: "Its login and site data are deleted too.", action: "Delete") else { return }
        store.remove(profile.id)
    }

    @objc private func toggleLoginItem() {
        do { try LoginItem.toggle() } catch {
            onDone()
            Dialog.inform("Could not change Open at Login", error.localizedDescription)
        }
    }

    @objc private func quitTwin() { NSApp.terminate(nil) }

    // MARK: Drag to change the order

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard !siblings(of: row).isEmpty else { return nil }
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.rowType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard let dragged = draggedRow(info), let line = dropLine(for: dragged, at: row) else { return [] }
        tableView.setDropRow(line, dropOperation: .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard let dragged = draggedRow(info) else { return false }
        return moveRow(dragged, to: row)
    }

    private func draggedRow(_ info: NSDraggingInfo) -> Int? {
        guard info.draggingSource as? NSTableView === table else { return nil }
        return info.draggingPasteboard.string(forType: Self.rowType).flatMap { Int($0) }.flatMap { rows.indices.contains($0) ? $0 : nil }
    }

    /// Rows that a row can trade places with: other web profiles, other normal apps, or other copies of the same app.
    private func siblings(of row: Int) -> [Int] {
        rows.indices.filter { other in
            switch (rows[row], rows[other]) {
            case (.web, .web), (.terminal, .terminal), (.original, .original): return true
            case (.copy(let a), .copy(let b)): return a.originalApp == b.originalApp
            default: return false
            }
        }
    }

    /// Where the drop line goes for a drop near `row`; nil when the row cannot go there.
    /// A normal app moves with its copies, so its line is only between apps.
    private func dropLine(for dragged: Int, at row: Int) -> Int? {
        let group = siblings(of: dragged)
        guard let first = group.first, let last = group.last, row >= first else { return nil }
        if let next = group.first(where: { $0 >= row }) { return next }
        if case .original = rows[dragged], let lastCopy = desktopRows.last { return row <= lastCopy + 1 ? lastCopy + 1 : nil }
        return row == last + 1 ? row : nil
    }

    /// Moves a row to a drop line and saves the new order.
    private func moveRow(_ dragged: Int, to line: Int) -> Bool {
        guard dropLine(for: dragged, at: line) != nil else { return false }
        let next = siblings(of: dragged).first { $0 >= line }.map { rows[$0] }
        switch (rows[dragged], next) {
        case (.web(let profile), .web(let other)?): store.move(profile.id, before: other.id)
        case (.web(let profile), nil): store.move(profile.id, before: nil)
        case (.terminal(let copy), .terminal(let other)?): terminalCopies.move(copy, before: other)
        case (.terminal(let copy), nil): terminalCopies.move(copy, before: nil)
        case (.original(let app), .original(let other)?): copies.move(app, before: other)
        case (.original(let app), nil): copies.move(app, before: nil)
        case (.copy(let copy), .copy(let other)?): copies.move(copy, before: other)
        case (.copy(let copy), nil): copies.move(copy, before: nil)
        default: return false
        }
        return true
    }
}
