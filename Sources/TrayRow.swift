import AppKit

/// One app, copy or web profile in the list: a click opens it. While the pointer is on the row, "…" takes the
/// place of the shortcut and opens the row's menu. A row with an empty menu has no "…".
@MainActor
final class TrayRow: NSTableCellView {
    private let highlight = NSView()
    private let shortcut = NSTextField(labelWithString: "")
    private let more = NSButton()
    private let onOpen: () -> Void
    private var isPointed = false { didSet { showPointed() } }

    /// `isRunning` is nil for a row with no running state.
    init(icon: NSImageView, title: String, isRunning: Bool?, shortcut shortcutText: String?, menu: NSMenu, onOpen: @escaping () -> Void) {
        self.onOpen = onOpen
        super.init(frame: .zero)
        self.menu = menu.items.isEmpty ? nil : menu  // also opens with a right click

        highlight.wantsLayer = true
        highlight.layer?.cornerRadius = 6
        let dot = Self.dot(isRunning)
        icon.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: title)
        name.font = .menuFont(ofSize: 13)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        shortcut.stringValue = shortcutText ?? ""
        shortcut.font = .systemFont(ofSize: 11)
        shortcut.textColor = .tertiaryLabelColor
        more.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "More")
        more.setAccessibilityLabel("More")
        more.isBordered = false
        more.target = self
        more.action = #selector(showMenu)

        for view in [highlight, dot, icon, name, shortcut] + (self.menu == nil ? [] : [more]) {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            highlight.topAnchor.constraint(equalTo: topAnchor),
            highlight.bottomAnchor.constraint(equalTo: bottomAnchor),
            highlight.leadingAnchor.constraint(equalTo: leadingAnchor),
            highlight.trailingAnchor.constraint(equalTo: trailingAnchor),
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            dot.widthAnchor.constraint(equalToConstant: 7),
            dot.heightAnchor.constraint(equalToConstant: 7),
            icon.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 7),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7),
            name.trailingAnchor.constraint(lessThanOrEqualTo: shortcutText == nil ? trailingAnchor : shortcut.leadingAnchor, constant: -6),
            shortcut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        ] + [dot, icon, name, shortcut].map { $0.centerYAnchor.constraint(equalTo: centerYAnchor) })
        if self.menu != nil {
            NSLayoutConstraint.activate([
                more.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
                more.centerYAnchor.constraint(equalTo: centerYAnchor),
                more.widthAnchor.constraint(equalToConstant: 26),
                more.heightAnchor.constraint(equalTo: heightAnchor),
                name.trailingAnchor.constraint(lessThanOrEqualTo: more.leadingAnchor, constant: 0),
            ])
        }
        showPointed()

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        if let isRunning { setAccessibilityValue(isRunning ? "Running" : "Not running") }
        if self.menu != nil { setAccessibilityChildren(NSAccessibility.unignoredChildren(from: [more])) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func accessibilityPerformPress() -> Bool {
        onOpen()
        return true
    }

    func open() { onOpen() }

    @objc private func showMenu() {
        menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: more.isFlipped ? more.bounds.maxY + 2 : -2), in: more)
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        // A new row can appear under a pointer that does not move.
        isPointed = window.map { $0.isVisible && bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false
    }

    override func mouseEntered(with event: NSEvent) { isPointed = true }
    override func mouseExited(with event: NSEvent) { isPointed = false }

    private func showPointed() {
        highlight.layer?.backgroundColor = isPointed ? NSColor.labelColor.withAlphaComponent(0.1).cgColor : nil
        more.alphaValue = isPointed ? 1 : 0  // not isHidden: Accessibility must find it
        shortcut.alphaValue = isPointed && menu != nil ? 0 : 1
    }

    /// Green when the app runs, a ring when it does not.
    private static func dot(_ isRunning: Bool?) -> NSView {
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        if isRunning == true {
            dot.layer?.backgroundColor = NSColor.systemGreen.cgColor
        } else if isRunning == false {
            dot.layer?.borderWidth = 1
            dot.layer?.borderColor = NSColor.tertiaryLabelColor.cgColor
        }
        return dot
    }
}
