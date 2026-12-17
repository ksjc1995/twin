import AppKit
import WebKit

private extension NSToolbarItem.Identifier {
    static let goBack = NSToolbarItem.Identifier("goBack")
    static let goForward = NSToolbarItem.Identifier("goForward")
    static let reloadPage = NSToolbarItem.Identifier("reloadPage")
    static let goHome = NSToolbarItem.Identifier("goHome")
}

/// What the sidebar shows on the right: a web profile's page, or the desktop panel of a normal app or a copy.
enum SidebarKey: Equatable {
    case web(UUID)
    case original(String)  // OriginalApp.id
    case desktop(String)  // DesktopCopy.id
}

/// A window with a sidebar of web profiles and desktop apps.
/// Web profiles open inside the window and stay loaded while you switch.
/// Desktop apps show a panel: a normal app to open or quit, a copy to open, sign in, quit or delete.
@MainActor
final class BrowserWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource,
    NSTableViewDelegate, NSMenuDelegate, NSToolbarDelegate, NSMenuItemValidation, NSToolbarItemValidation {

    private enum Row {
        case header(String)
        case web(Profile)
        case original(OriginalApp)
        case desktop(DesktopCopy)
        case action(String, Selector)  // shown when a section is empty

        var key: SidebarKey? {
            switch self {
            case .web(let profile): return .web(profile.id)
            case .original(let app): return .original(app.id)
            case .desktop(let copy): return .desktop(copy.id)
            case .header, .action: return nil
            }
        }
    }

    private static let rowColors: [NSColor] = [.systemBlue, .systemPurple, .systemPink, .systemOrange, .systemGreen, .systemTeal]
    private let store = ProfileStore.shared
    private let copies = DesktopCopies.shared
    private let tableView = NSTableView()
    private let pageArea = NSView()
    private let desktopPanel = DesktopAppPanel()
    private let emptyLabel = NSTextField(labelWithString: "Select a web profile or a desktop copy.")
    private var rows: [Row] = []
    private var webViews: [UUID: WKWebView] = [:]
    private var observations: [UUID: [NSKeyValueObservation]] = [:]
    private var shownKey: SidebarKey?
    var onClose: ((BrowserWindowController) -> Void)?

    private var shownProfileID: UUID? {
        if case .web(let id) = shownKey { return id }
        return nil
    }

    private var shownCopy: DesktopCopy? {
        if case .desktop(let id) = shownKey { return copies.copy(id) }
        return nil
    }

    private var shownOriginal: OriginalApp? {
        if case .original(let id) = shownKey { return copies.original(id) }
        return nil
    }

    private var currentWebView: WKWebView? { shownProfileID.flatMap { webViews[$0] } }

    init(showing profileID: UUID?) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 820),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 680, height: 460)
        window.toolbarStyle = .unified
        super.init(window: window)
        window.delegate = self

        let split = NSSplitViewController()
        let sidebar = NSSplitViewItem(sidebarWithViewController: Self.hosting(makeSidebar()))
        sidebar.minimumThickness = 240
        sidebar.maximumThickness = 340
        split.addSplitViewItem(sidebar)
        split.addSplitViewItem(NSSplitViewItem(viewController: Self.hosting(pageArea)))
        window.contentViewController = split
        window.setContentSize(NSSize(width: 1200, height: 820))
        window.center()

        let toolbar = NSToolbar(identifier: "main")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar

        pin(desktopPanel)
        desktopPanel.isHidden = true
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        pageArea.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: pageArea.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: pageArea.centerYAnchor),
        ])

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sidebarDidChange), name: .profilesDidChange, object: nil)
        center.addObserver(self, selector: #selector(sidebarDidChange), name: .desktopCopiesDidChange, object: nil)
        center.addObserver(self, selector: #selector(sessionDidReset(_:)), name: .profileSessionDidReset, object: nil)

        rebuildRows()
        tableView.reloadData()
        if let id = profileID { select(.web(id)) } else { selectFirst() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static func hosting(_ view: NSView) -> NSViewController {
        let controller = NSViewController()
        controller.view = view
        return controller
    }

    private func pin(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        pageArea.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: pageArea.topAnchor),
            view.bottomAnchor.constraint(equalTo: pageArea.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: pageArea.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: pageArea.trailingAnchor),
        ])
    }

    // MARK: Sidebar

    private func makeSidebar() -> NSView {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.rowSizeStyle = .custom
        tableView.floatsGroupRows = false
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked(_:))
        let rowMenu = NSMenu()
        rowMenu.delegate = self
        tableView.menu = rowMenu

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let bar = NSStackView(views: [
            Self.barButton("plus", "New Web Profile or Desktop Copy", #selector(showAddMenu(_:)), target: self),
            Self.barButton("minus", "Delete Selected", #selector(deleteSelected(_:)), target: self),
        ])
        bar.spacing = 6
        bar.translatesAutoresizingMaskIntoConstraints = false

        let view = NSView()
        view.addSubview(scroll)
        view.addSubview(bar)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -6),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            bar.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
        ])
        return view
    }

    private static func barButton(_ symbol: String, _ label: String, _ action: Selector, target: AnyObject) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!,
                              target: target, action: action)
        button.isBordered = false
        button.toolTip = label
        return button
    }

    private func rebuildRows() {
        let profiles = store.profiles.map(Row.web)
        // Each normal app, then its copies.
        let desktop = copies.originals.flatMap { app in [Row.original(app)] + copies.copies(of: app).map(Row.desktop) }
        rows = [.header("Web Profiles")]
            + (profiles.isEmpty ? [.action("Add a web profile…", #selector(newProfile(_:)))] : profiles)
            + [.header("Desktop Apps")]
            + (desktop.isEmpty ? [.action("Copy a desktop app…", #selector(newDesktopCopy(_:)))] : desktop)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .header = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        !self.tableView(tableView, isGroupRow: row)
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .header: return 28
        case .action: return 30
        case .web, .original, .desktop: return 44
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .header(let title):
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            return Self.cell(with: label)
        case .action(let title, _):
            let label = NSTextField(labelWithString: title)
            label.textColor = .controlAccentColor
            return Self.cell(with: label)
        case .web(let profile):
            let index = store.profiles.firstIndex(of: profile) ?? 0
            let icon = NSImageView(image: NSImage(systemSymbolName: "person.crop.circle.fill", accessibilityDescription: nil)!)
            icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 22, weight: .regular)
            icon.contentTintColor = Self.rowColors[index % Self.rowColors.count]
            return Self.itemCell(icon: icon, title: profile.name,
                                 detail: profile.host + (index < 9 ? "  ·  ⌘\(index + 1)" : ""))
        case .original(let app):
            return Self.desktopCell(icon: app.icon, title: app.name, kind: "Normal app", running: copies.isRunning(app))
        case .desktop(let copy):
            return Self.desktopCell(icon: copy.icon, title: copy.name, kind: "Desktop copy", running: copies.isRunning(copy))
        }
    }

    private static func desktopCell(icon image: NSImage, title: String, kind: String, running: Bool) -> NSTableCellView {
        let icon = NSImageView(image: image)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 26).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return itemCell(icon: icon, title: title, detail: running ? "\(kind)  ·  Running" : kind)
    }

    private static func itemCell(icon: NSImageView, title: String, detail: String) -> NSTableCellView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        let detailLabel = NSTextField(labelWithString: detail)
        detailLabel.font = .systemFont(ofSize: 11)
        detailLabel.textColor = .secondaryLabelColor
        for label in [titleLabel, detailLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let text = NSStackView(views: [titleLabel, detailLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        let line = NSStackView(views: [icon, text])
        line.spacing = 8
        return cell(with: line)
    }

    private static func cell(with content: NSView) -> NSTableCellView {
        let cell = NSTableCellView()
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            content.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            content.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        guard rows.indices.contains(row) else { return }
        if case .action(_, let action) = rows[row] {
            if let key = shownKey { select(key) } else { tableView.deselectAll(nil) }
            DispatchQueue.main.async { NSApp.sendAction(action, to: self, from: nil) }
        } else if let key = rows[row].key {
            display(key)
        }
    }

    /// Right-click menu for a sidebar row. Items carry the row's id; nil targets reach this controller.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = tableView.clickedRow
        let entries: [(String, Selector)]
        let target: Any
        switch rows.indices.contains(row) ? rows[row] : .header("") {
        case .web(let profile):
            target = profile.id
            entries = [("Open in New Window", #selector(AppDelegate.openProfileWindow(_:))),
                       ("Edit…", #selector(editProfile(_:))),
                       ("Sign Out…", #selector(signOutProfile(_:))),
                       ("Delete…", #selector(deleteProfile(_:)))]
        case .original(let app):
            target = app.id
            entries = [("Open", #selector(openOriginal(_:))),
                       ("Quit", #selector(quitOriginal(_:)))]
        case .desktop(let copy):
            target = copy.id
            entries = [("Open", #selector(openCopy(_:))),
                       ("Open Alone to Sign In", #selector(openCopyAlone(_:))),
                       ("Quit", #selector(quitCopy(_:))),
                       ("Show Data in Finder", #selector(revealCopyData(_:))),
                       ("Delete Copy…", #selector(deleteCopy(_:)))]
        case .header, .action:
            addNewItems(to: menu)
            return
        }
        for (title, action) in entries {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").representedObject = target
        }
    }

    private func addNewItems(to menu: NSMenu) {
        menu.addItem(withTitle: "New Web Profile…", action: #selector(newProfile(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: "New Desktop Copy…", action: #selector(newDesktopCopy(_:)), keyEquivalent: "").target = self
    }

    @objc private func showAddMenu(_ sender: NSButton) {
        let menu = NSMenu()
        addNewItems(to: menu)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func rowDoubleClicked(_ sender: Any?) {
        switch clickedKey(sender) {
        case .web?: editProfile(sender)
        case .original?: openOriginal(sender)
        case .desktop?: openCopy(sender)
        case nil: break
        }
    }

    @objc private func sidebarDidChange() {
        let liveProfiles = Set(store.profiles.map(\.id))
        for id in webViews.keys where !liveProfiles.contains(id) {
            observations[id] = nil
            webViews.removeValue(forKey: id)?.removeFromSuperview()
        }
        rebuildRows()
        tableView.reloadData()
        if let key = shownKey, rows.contains(where: { $0.key == key }) {
            select(key)
        } else {
            shownKey = nil
            selectFirst()
        }
    }

    // MARK: Pages

    func select(_ key: SidebarKey) {
        guard let row = rows.firstIndex(where: { $0.key == key }) else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
        display(key)
    }

    /// Selects the web profile or desktop copy with this name.
    func select(named name: String) {
        let key = rows.first { row in
            switch row {
            case .web(let profile): return profile.name == name
            case .original(let app): return app.name == name
            case .desktop(let copy): return copy.name == name
            case .header, .action: return false
            }
        }?.key
        if let key { select(key) }
    }

    private func selectFirst() {
        if let key = rows.lazy.compactMap(\.key).first {
            select(key)
        } else {
            tableView.deselectAll(nil)
            show(nil)
            refreshChrome()
        }
    }

    private func display(_ key: SidebarKey) {
        switch key {
        case .web(let id):
            guard let profile = store.profile(id) else { return }
            let webView = webViews[id] ?? makeWebView(for: profile)
            if shownKey != key {
                shownKey = key
                show(webView)
                window?.makeFirstResponder(webView)
            }
        case .original(let id):
            guard let app = copies.original(id) else { return }
            shownKey = key
            desktopPanel.show(app, running: copies.isRunning(app))
            show(desktopPanel)
        case .desktop(let id):
            guard let copy = copies.copy(id) else { return }
            shownKey = key
            desktopPanel.show(copy, running: copies.isRunning(copy), originalRunning: copies.isOriginalRunning(copy))
            show(desktopPanel)
        }
        refreshChrome()
    }

    /// Shows one page and hides the others. Hidden web pages stay loaded.
    private func show(_ visible: NSView?) {
        for view in webViews.values { view.isHidden = view !== visible }
        desktopPanel.isHidden = desktopPanel !== visible
        emptyLabel.isHidden = visible != nil
    }

    private func makeWebView(for profile: Profile) -> WKWebView {
        let webView = WebSession.makeWebView(profileID: profile.id)
        pin(webView)
        observations[profile.id] = [
            webView.observe(\.title) { [weak self] _, _ in self?.refreshChrome() },
            webView.observe(\.canGoBack) { [weak self] _, _ in self?.window?.toolbar?.validateVisibleItems() },
        ]
        webViews[profile.id] = webView
        loadHome(profile, in: webView)
        return webView
    }

    private func loadHome(_ profile: Profile, in webView: WKWebView) {
        if let url = URL(string: profile.homeURL) { webView.load(URLRequest(url: url)) }
    }

    private func refreshChrome() {
        switch shownKey {
        case .web(let id)?:
            window?.title = store.profile(id)?.name ?? "Twin"
            window?.subtitle = webViews[id]?.title ?? ""
        case .original?:
            window?.title = shownOriginal?.name ?? "Twin"
            window?.subtitle = shownOriginal == nil ? "" : "Normal app"
        case .desktop?:
            window?.title = shownCopy?.name ?? "Twin"
            window?.subtitle = shownCopy.map { "Desktop copy of \($0.originalName)" } ?? ""
        case nil:
            window?.title = "Twin"
            window?.subtitle = ""
        }
    }

    @objc private func sessionDidReset(_ note: Notification) {
        guard let id = note.object as? UUID, let profile = store.profile(id), let webView = webViews[id] else { return }
        loadHome(profile, in: webView)
    }

    // MARK: Targets. Menu items carry an id; the sidebar's clicked row comes next; else the shown item.

    private func clickedKey(_ sender: Any?) -> SidebarKey? {
        guard let table = sender as? NSTableView, rows.indices.contains(table.clickedRow) else { return nil }
        return rows[table.clickedRow].key
    }

    private func targetProfileID(_ sender: Any?) -> UUID? {
        if let id = (sender as? NSMenuItem)?.representedObject as? UUID { return id }
        if sender is NSTableView {
            if case .web(let id)? = clickedKey(sender) { return id }
            return nil
        }
        return shownProfileID
    }

    private func targetOriginal(_ sender: Any?) -> OriginalApp? {
        if let id = (sender as? NSMenuItem)?.representedObject as? String { return copies.original(id) }
        if sender is NSTableView {
            if case .original(let id)? = clickedKey(sender) { return copies.original(id) }
            return nil
        }
        return shownOriginal
    }

    private func targetCopy(_ sender: Any?) -> DesktopCopy? {
        if let id = (sender as? NSMenuItem)?.representedObject as? String { return copies.copy(id) }
        if sender is NSTableView {
            if case .desktop(let id)? = clickedKey(sender) { return copies.copy(id) }
            return nil
        }
        return shownCopy
    }

    @objc func deleteSelected(_ sender: Any?) {
        switch shownKey {
        case .web?: deleteProfile(sender)
        case .desktop?: deleteCopy(sender)
        case .original?, nil: NSSound.beep()  // Twin never deletes the normal app
        }
    }

    // MARK: Web profile actions

    @objc func newProfile(_ sender: Any?) {
        let defaultURL = shownProfileID.flatMap(store.profile)?.homeURL ?? ProfileStore.presetURLs[0]
        guard let input = ProfileForm.ask(title: "New Web Profile", name: "Account \(store.profiles.count + 1)", url: defaultURL)
        else { return }
        select(.web(store.add(name: input.name, homeURL: input.url).id))
    }

    @objc func editProfile(_ sender: Any?) {
        guard let id = targetProfileID(sender), var profile = store.profile(id),
              let input = ProfileForm.ask(title: "Edit Profile", name: profile.name, url: profile.homeURL) else { return }
        let homeChanged = input.url != profile.homeURL
        profile.name = input.name
        profile.homeURL = input.url
        store.update(profile)
        if homeChanged, let webView = webViews[id] { loadHome(profile, in: webView) }
    }

    @objc func signOutProfile(_ sender: Any?) {
        guard let id = targetProfileID(sender), let profile = store.profile(id),
              Dialog.confirm("Sign out of “\(profile.name)”?",
                             info: "Deletes cookies and site data for this profile only. Other profiles stay signed in.",
                             action: "Sign Out") else { return }
        Task { await WebSession.signOut(id) }
    }

    @objc func deleteProfile(_ sender: Any?) {
        guard let id = targetProfileID(sender), let profile = store.profile(id),
              Dialog.confirm("Delete “\(profile.name)”?", info: "Its login and site data are deleted too.", action: "Delete")
        else { return }
        store.remove(id)
    }

    @objc func selectProfile(_ sender: Any?) {
        if let id = (sender as? NSMenuItem)?.representedObject as? UUID { select(.web(id)) }
    }

    // MARK: Desktop app actions

    @objc func newDesktopCopy(_ sender: Any?) {
        guard let app = NewCopyForm.ask() else { return }
        do {
            select(.desktop(try copies.make(from: app).id))
        } catch {
            Dialog.inform("Could not make the copy", error.localizedDescription)
        }
    }

    @objc func openOriginal(_ sender: Any?) {
        guard let app = targetOriginal(sender) else { return }
        open(app.name) { try await self.copies.open(app) }
    }

    @objc func quitOriginal(_ sender: Any?) {
        if let app = targetOriginal(sender) { copies.quit(app) }
    }

    @objc func openCopy(_ sender: Any?) {
        guard let copy = targetCopy(sender) else { return }
        open(copy.name) { try await self.copies.open(copy, alone: false) }
    }

    @objc func openCopyAlone(_ sender: Any?) {
        guard let copy = targetCopy(sender) else { return }
        guard !copies.isOriginalRunning(copy) else {
            Dialog.inform("Quit \(copy.originalName) first",
                          "“Open Alone” starts only \(copy.name), so a sign-in link from your browser reaches it.")
            return
        }
        open(copy.name) { try await self.copies.open(copy, alone: true) }
    }

    /// Runs an open and tells the user when it fails.
    private func open(_ name: String, _ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                Dialog.inform("Could not open \(name)", error.localizedDescription)
            }
        }
    }

    @objc func quitCopy(_ sender: Any?) {
        if let copy = targetCopy(sender) { copies.quit(copy) }
    }

    @objc func revealCopyData(_ sender: Any?) {
        if let copy = targetCopy(sender) { NSWorkspace.shared.activateFileViewerSelecting([copy.dataFolder]) }
    }

    @objc func deleteCopy(_ sender: Any?) {
        guard let copy = targetCopy(sender),
              Dialog.confirm("Delete “\(copy.name)”?",
                             info: "Moves the launcher and the copy's data, with its login, to the Trash. \(copy.originalName) itself does not change.",
                             action: "Delete") else { return }
        do {
            try copies.delete(copy)
        } catch {
            Dialog.inform("Could not delete \(copy.name)", error.localizedDescription)
        }
    }

    // MARK: Page actions. When the page has focus, WKWebView answers goBack:/goForward:/reload: itself.

    @objc func goBack(_ sender: Any?) { currentWebView?.goBack() }
    @objc func goForward(_ sender: Any?) { currentWebView?.goForward() }
    @objc func reload(_ sender: Any?) { currentWebView?.reload() }

    @objc func goHome(_ sender: Any?) {
        if let id = shownProfileID, let profile = store.profile(id), let webView = webViews[id] { loadHome(profile, in: webView) }
    }

    @objc func zoomInPage(_ sender: Any?) { currentWebView.map { $0.pageZoom = min($0.pageZoom + 0.1, 3) } }
    @objc func zoomOutPage(_ sender: Any?) { currentWebView.map { $0.pageZoom = max($0.pageZoom - 0.1, 0.5) } }
    @objc func actualSizePage(_ sender: Any?) { currentWebView?.pageZoom = 1 }

    // MARK: Validation

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(selectProfile(_:)) {
            item.state = item.representedObject as? UUID == shownProfileID ? .on : .off
        }
        return canPerform(item.action, sender: item)
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { canPerform(item.action, sender: item) }

    private func canPerform(_ action: Selector?, sender: Any?) -> Bool {
        switch action {
        case #selector(goBack(_:)): return currentWebView?.canGoBack ?? false
        case #selector(goForward(_:)): return currentWebView?.canGoForward ?? false
        case #selector(reload(_:)), #selector(goHome(_:)), #selector(zoomInPage(_:)),
             #selector(zoomOutPage(_:)), #selector(actualSizePage(_:)):
            return currentWebView != nil
        case #selector(editProfile(_:)), #selector(signOutProfile(_:)), #selector(deleteProfile(_:)):
            return targetProfileID(sender) != nil
        case #selector(openOriginal(_:)):
            return targetOriginal(sender) != nil
        case #selector(quitOriginal(_:)):
            return targetOriginal(sender).map(copies.isRunning) ?? false
        case #selector(openCopy(_:)), #selector(revealCopyData(_:)), #selector(deleteCopy(_:)):
            return targetCopy(sender) != nil
        case #selector(quitCopy(_:)):
            return targetCopy(sender).map(copies.isRunning) ?? false
        case #selector(openCopyAlone(_:)):
            return targetCopy(sender).map { !copies.isRunning($0) } ?? false
        default: return true
        }
    }

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .goBack, .goForward, .reloadPage, .goHome]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.flexibleSpace, .space]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let spec: (symbol: String, label: String, action: Selector)
        switch itemIdentifier {
        case .goBack: spec = ("chevron.backward", "Back", #selector(goBack(_:)))
        case .goForward: spec = ("chevron.forward", "Forward", #selector(goForward(_:)))
        case .reloadPage: spec = ("arrow.clockwise", "Reload", #selector(reload(_:)))
        case .goHome: spec = ("house", "Home", #selector(goHome(_:)))
        default: return nil
        }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.image = NSImage(systemSymbolName: spec.symbol, accessibilityDescription: spec.label)
        item.label = spec.label
        item.toolTip = spec.label
        item.action = spec.action
        item.target = self
        item.isBordered = true
        return item
    }

    func windowWillClose(_ notification: Notification) { onClose?(self) }
}
