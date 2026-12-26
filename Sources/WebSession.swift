import AppKit
import WebKit

// MARK: - Web sessions

/// One isolated, persistent WebKit data store per profile.
@MainActor
enum WebSession {
    /// Makes the web view report as Safari; some sign-in pages (e.g. Google) block unknown embedded browsers.
    static let safariUserAgentSuffix = "Version/26.0 Safari/605.1.15"

    /// `+[WKWebsiteDataStore dataStoreForIdentifier:]` and its remove call exist on macOS 14+,
    /// but the installed SDK (13.3) does not declare them, so they are called through the runtime.
    private static let storeSelector = NSSelectorFromString("dataStoreForIdentifier:")
    private static let removeSelector = NSSelectorFromString("removeDataStoreForIdentifier:completionHandler:")

    static var isSupported: Bool { class_getClassMethod(WKWebsiteDataStore.self, storeSelector) != nil }

    static func dataStore(for id: UUID) -> WKWebsiteDataStore {
        let store = (WKWebsiteDataStore.self as AnyObject).perform(storeSelector, with: id as NSUUID)
        return store!.takeUnretainedValue() as! WKWebsiteDataStore
    }

    static func makeWebView(profileID: UUID) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore(for: profileID)
        config.applicationNameForUserAgent = safariUserAgentSuffix
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true
        webView.navigationDelegate = WebBehavior.shared
        webView.uiDelegate = WebBehavior.shared
        return webView
    }

    /// Signs the profile out of every site: deletes its cookies and site data only.
    static func signOut(_ id: UUID) async {
        await wipe(id)
        NotificationCenter.default.post(name: .profileSessionDidReset, object: id)
    }

    /// Deletes all of a profile's data, then its store folder. Call after its web views are gone.
    static func destroy(_ id: UUID) async {
        await wipe(id)
        // WebKit refuses while a web content process still holds the store; retry for a few seconds.
        for _ in 0..<5 {
            if await removeStore(id) { return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    private static func wipe(_ id: UUID) async {
        await dataStore(for: id).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    private static func removeStore(_ id: UUID) async -> Bool {
        typealias Remove = @convention(c) (AnyObject, Selector, NSUUID, @escaping @convention(block) (NSError?) -> Void) -> Void
        guard let method = class_getClassMethod(WKWebsiteDataStore.self, removeSelector) else { return false }
        let remove = unsafeBitCast(method_getImplementation(method), to: Remove.self)
        return await withCheckedContinuation { continuation in
            remove(WKWebsiteDataStore.self, removeSelector, id as NSUUID) { error in
                continuation.resume(returning: error == nil)
            }
        }
    }
}

// MARK: - Shared web view behaviour

/// Popups, file pickers, downloads and page dialogs for every web view.
@MainActor
final class WebBehavior: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    static let shared = WebBehavior()
    private static let inAppSchemes: Set<String> = ["http", "https", "about", "blob", "data", "file"]
    private var popups: [PopupWindowController] = []
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]

    // Navigation

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url, let scheme = url.scheme?.lowercased(),
           !Self.inAppSchemes.contains(scheme) {
            if navigationAction.targetFrame?.isMainFrame ?? true { NSWorkspace.shared.open(url) }  // mailto:, app links
            return decisionHandler(.cancel)
        }
        decisionHandler(navigationAction.shouldPerformDownload ? .download : .allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    // Windows

    /// Clicked target=_blank links open in the default browser.
    /// Script popups (sign-in windows) stay in the app and share the profile's session.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
            NSWorkspace.shared.open(url)
            return nil
        }
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.navigationDelegate = self
        popup.uiDelegate = self
        let size = NSSize(width: windowFeatures.width?.doubleValue ?? 520, height: windowFeatures.height?.doubleValue ?? 700)
        let controller = PopupWindowController(webView: popup, size: size) { [weak self] closed in
            DispatchQueue.main.async { self?.popups.removeAll { $0 === closed } }
        }
        popups.append(controller)
        controller.showWindow(nil)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        popups.first { $0.webView === webView }?.close()
    }

    // Page dialogs

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        completionHandler(panel.runModal() == .OK ? panel.urls : nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        Dialog.run(alert)
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(Dialog.confirm(message))
    }

    // Downloads go to ~/Downloads without overwriting.

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let destination = Self.freeDownloadURL(for: suggestedFilename)
        downloadDestinations[ObjectIdentifier(download)] = destination
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        // Bounces the Downloads stack in the Dock, like Safari.
        DistributedNotificationCenter.default().post(name: Notification.Name("com.apple.DownloadFileFinished"), object: file.path)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations[ObjectIdentifier(download)] = nil
    }

    private static func freeDownloadURL(for filename: String) -> URL {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var candidate = folder.appendingPathComponent(filename)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
            number += 1
        }
        return candidate
    }
}

/// A sign-in or other script-opened window. It shares the opener's profile session.
@MainActor
final class PopupWindowController: NSWindowController, NSWindowDelegate {
    let webView: WKWebView
    private let onClose: (PopupWindowController) -> Void
    private var titleObservation: NSKeyValueObservation?

    init(webView: WKWebView, size: NSSize, onClose: @escaping (PopupWindowController) -> Void) {
        self.webView = webView
        self.onClose = onClose
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.center()
        super.init(window: window)
        window.delegate = self
        titleObservation = webView.observe(\.title, options: [.initial]) { [weak window] view, _ in
            window?.title = view.title ?? ""
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func windowWillClose(_ notification: Notification) { onClose(self) }
}
