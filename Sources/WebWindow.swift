import AppKit
import WebKit

private extension NSToolbarItem.Identifier {
    static let goBack = NSToolbarItem.Identifier("goBack")
    static let goForward = NSToolbarItem.Identifier("goForward")
    static let reloadPage = NSToolbarItem.Identifier("reloadPage")
    static let goHome = NSToolbarItem.Identifier("goHome")
}

/// The open web profile windows, one per profile.
@MainActor
enum WebWindows {
    private static var open: [UUID: WebWindowController] = [:]

    /// Opens the profile's window, or brings it to the front when it is open.
    static func show(_ profile: Profile) {
        let controller = open[profile.id] ?? WebWindowController(profile: profile) { open[$0] = nil }
        open[profile.id] = controller
        NSApp.activate(ignoringOtherApps: true)
        controller.window?.makeKeyAndOrderFront(nil)  // also brings it back from the Dock
    }
}

/// A web profile's own window. Closing it unloads the page; the login stays in the profile.
@MainActor
final class WebWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate,
    NSMenuItemValidation, NSToolbarItemValidation {

    private var profile: Profile
    private let webView: WKWebView
    private let onClose: (UUID) -> Void
    private var observations: [NSKeyValueObservation] = []

    init(profile: Profile, onClose: @escaping (UUID) -> Void) {
        self.profile = profile
        self.onClose = onClose
        webView = WebSession.makeWebView(profileID: profile.id)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 360)
        window.toolbarStyle = .unified
        window.contentView = webView
        window.center()
        super.init(window: window)
        window.delegate = self
        window.setFrameAutosaveName("web-\(profile.id.uuidString)")

        let toolbar = NSToolbar(identifier: "web")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar

        observations = [
            webView.observe(\.title) { [weak self] _, _ in Task { @MainActor [weak self] in self?.showTitle() } },
            webView.observe(\.canGoBack) { [weak self] _, _ in Task { @MainActor [weak self] in self?.window?.toolbar?.validateVisibleItems() } },
        ]
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(profilesDidChange), name: .profilesDidChange, object: nil)
        center.addObserver(self, selector: #selector(sessionDidReset(_:)), name: .profileSessionDidReset, object: nil)
        showTitle()
        loadHome()
        window.makeFirstResponder(webView)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func showTitle() {
        window?.title = profile.name
        window?.subtitle = webView.title ?? ""
    }

    private func loadHome() {
        if let url = URL(string: profile.homeURL) { webView.load(URLRequest(url: url)) }
    }

    /// Follows a new name or website. A deleted profile's window closes, so that its data can go.
    @objc private func profilesDidChange() {
        guard let current = ProfileStore.shared.profile(profile.id) else {
            close()
            window?.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: "web-\(profile.id.uuidString)")
            return
        }
        let homeChanged = current.homeURL != profile.homeURL
        profile = current
        showTitle()
        if homeChanged { loadHome() }
    }

    @objc private func sessionDidReset(_ note: Notification) {
        if note.object as? UUID == profile.id { loadHome() }
    }

    func windowWillClose(_ notification: Notification) {
        onClose(profile.id)
        Focus.giveBack()
    }

    // MARK: Page actions. When the page has focus, WKWebView answers goBack:/goForward:/reload: itself.

    @objc func goBack(_ sender: Any?) { webView.goBack() }
    @objc func goForward(_ sender: Any?) { webView.goForward() }
    @objc func reload(_ sender: Any?) { webView.reload() }
    @objc func goHome(_ sender: Any?) { loadHome() }
    @objc func zoomInPage(_ sender: Any?) { webView.pageZoom = min(webView.pageZoom + 0.1, 3) }
    @objc func zoomOutPage(_ sender: Any?) { webView.pageZoom = max(webView.pageZoom - 0.1, 0.5) }
    @objc func actualSizePage(_ sender: Any?) { webView.pageZoom = 1 }

    func validateMenuItem(_ item: NSMenuItem) -> Bool { canPerform(item.action) }
    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { canPerform(item.action) }

    private func canPerform(_ action: Selector?) -> Bool {
        switch action {
        case #selector(goBack(_:)): return webView.canGoBack
        case #selector(goForward(_:)): return webView.canGoForward
        default: return true
        }
    }

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.goBack, .goForward, .reloadPage, .goHome]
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
}
