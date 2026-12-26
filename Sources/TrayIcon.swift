import AppKit

/// Twin's menu bar icon. A click opens the list below it; a click elsewhere, Esc or another click closes it.
@MainActor
final class TrayIcon: NSObject, NSWindowDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let list = TrayList()
    private let panel = ListPanel()
    private var outsideClicks: Any?
    private var clickedOutsideAt = Date.distantPast

    override init() {
        super.init()
        item.button?.image = Self.image()
        item.button?.toolTip = "Twin"
        item.button?.setAccessibilityLabel("Twin")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        panel.contentView = Self.background(around: list.view)
        list.onSize = { [weak self] in self?.place() }
        list.onDone = { [weak self] in self?.close() }
    }

    func openDesktopApp(at index: Int) { list.openDesktopApp(at: index) }

    @objc private func toggle() {
        // A click on the icon can count as a click outside the list, which closed the list a moment ago.
        if panel.isVisible { close() } else if Date().timeIntervalSince(clickedOutsideAt) > 0.2 { show() }
    }

    func show() {
        if let dialog = NSApp.modalWindow {  // it waits for an answer, and can be behind other windows
            NSApp.activate(ignoringOtherApps: true)
            dialog.makeKeyAndOrderFront(nil)
            return
        }
        NSApp.unhideWithoutActivation()
        list.willShow()
        place()
        panel.makeKeyAndOrderFront(nil)  // the app in front stays the active app
        item.button?.highlight(true)
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in self?.closeForClickOutside() }
        }
    }

    private func close() {
        guard panel.isVisible else { return }
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        panel.orderOut(nil)
        item.button?.highlight(false)
        list.didHide()
    }

    private func closeForClickOutside() {
        guard panel.isVisible else { return }
        clickedOutsideAt = Date()
        close()
    }

    func windowDidResignKey(_ notification: Notification) { closeForClickOutside() }

    /// Directly below the icon, and inside the screen.
    private func place() {
        guard let button = item.button, let window = button.window, let screen = window.screen ?? NSScreen.main else { return }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        let area = screen.visibleFrame
        let size = list.size(limit: area.height * 0.8)
        let left = min(max(icon.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        panel.setFrame(NSRect(x: left, y: icon.minY - 4 - size.height, width: size.width, height: size.height), display: true)
    }

    private static func background(around content: NSView) -> NSView {
        let view = NSVisualEffectView()
        view.material = .menu
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        view.layer?.masksToBounds = true
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: view.topAnchor),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        return view
    }

    /// The app icon in one colour: an outline behind a solid square.
    private static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let back = NSBezierPath(roundedRect: NSRect(x: 2.25, y: 6.75, width: 9, height: 9), xRadius: 2.5, yRadius: 2.5)
            back.lineWidth = 1.5
            back.stroke()
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(roundedRect: NSRect(x: 5, y: 1, width: 12.5, height: 12.5), xRadius: 4, yRadius: 4).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(roundedRect: NSRect(x: 6.5, y: 2.5, width: 9.5, height: 9.5), xRadius: 2.5, yRadius: 2.5).fill()
            return true
        }
        image.isTemplate = true  // macOS colours it for a light or dark menu bar
        return image
    }
}

/// Takes the keyboard for Esc without making Twin the active app.
private final class ListPanel: NSPanel {
    var onCancel: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        setAccessibilityTitle("Twin")
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}
