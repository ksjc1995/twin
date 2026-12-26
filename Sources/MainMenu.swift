import AppKit

// MARK: - Menu bar

/// Twin has no Dock icon, so macOS does not show this menu. Its shortcuts work in web profile windows and dialogs.
@MainActor
enum MainMenu {
    static func build() -> NSMenu {
        let bar = NSMenu()
        let menus = [
            menu("Twin", []),
            menu("File", [item("Close Window", #selector(NSWindow.performClose(_:)), "w")]),
            menu("Edit", [
                item("Undo", Selector(("undo:")), "z"),
                item("Redo", Selector(("redo:")), "z", [.command, .shift]),
                item("Cut", #selector(NSText.cut(_:)), "x"),
                item("Copy", #selector(NSText.copy(_:)), "c"),
                item("Paste", #selector(NSText.paste(_:)), "v"),
                item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
                item("Select All", #selector(NSText.selectAll(_:)), "a"),
            ]),
            menu("View", [
                item("Back", #selector(WebWindowController.goBack(_:)), "["),
                item("Forward", #selector(WebWindowController.goForward(_:)), "]"),
                item("Reload Page", #selector(WebWindowController.reload(_:)), "r"),
                item("Home", #selector(WebWindowController.goHome(_:)), "h", [.command, .shift]),
                item("Actual Size", #selector(WebWindowController.actualSizePage(_:)), "0"),
                item("Zoom In", #selector(WebWindowController.zoomInPage(_:)), "="),
                item("Zoom Out", #selector(WebWindowController.zoomOutPage(_:)), "-"),
                item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
            ]),
            menu("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")]),
        ]
        for submenu in menus {
            let holder = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            holder.submenu = submenu
            bar.addItem(holder)
        }
        return bar
    }

    private static func item(_ title: String, _ action: Selector, _ key: String,
                             _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        for item in items { menu.addItem(item) }
        return menu
    }
}
