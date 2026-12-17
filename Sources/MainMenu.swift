import AppKit

// MARK: - Menu bar

@MainActor
enum MainMenu {
    static func item(_ title: String, _ action: Selector?, _ key: String = "",
                     _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    static func build(profileMenu: NSMenu) -> NSMenu {
        let windowMenu = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
        ])
        NSApp.windowsMenu = windowMenu
        let menus = [
            menu("Twin", [
                item("About Twin", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
                .separator(),
                item("Hide Twin", #selector(NSApplication.hide(_:)), "h"),
                item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
                .separator(),
                item("Quit Twin", #selector(NSApplication.terminate(_:)), "q"),
            ]),
            menu("File", [
                item("New Window", #selector(AppDelegate.newWindow(_:)), "n"),
                item("New Desktop Copy…", #selector(BrowserWindowController.newDesktopCopy(_:)), "n", [.command, .option]),
                item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
            ]),
            menu("Edit", [
                item("Undo", Selector(("undo:")), "z"),
                item("Redo", Selector(("redo:")), "z", [.command, .shift]),
                .separator(),
                item("Cut", #selector(NSText.cut(_:)), "x"),
                item("Copy", #selector(NSText.copy(_:)), "c"),
                item("Paste", #selector(NSText.paste(_:)), "v"),
                item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
                item("Delete", #selector(NSText.delete(_:))),
                item("Select All", #selector(NSText.selectAll(_:)), "a"),
            ]),
            menu("View", [
                item("Back", #selector(BrowserWindowController.goBack(_:)), "["),
                item("Forward", #selector(BrowserWindowController.goForward(_:)), "]"),
                item("Reload Page", #selector(BrowserWindowController.reload(_:)), "r"),
                item("Home", #selector(BrowserWindowController.goHome(_:)), "h", [.command, .shift]),
                .separator(),
                item("Actual Size", #selector(BrowserWindowController.actualSizePage(_:)), "0"),
                item("Zoom In", #selector(BrowserWindowController.zoomInPage(_:)), "="),
                item("Zoom Out", #selector(BrowserWindowController.zoomOutPage(_:)), "-"),
                .separator(),
                item("Toggle Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]),
                item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
            ]),
            profileMenu,
            windowMenu,
        ]
        let bar = NSMenu()
        for submenu in menus {
            let holder = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            holder.submenu = submenu
            bar.addItem(holder)
        }
        return bar
    }

    /// Profile menu: actions, then one item per profile (⌘1…⌘9).
    static func fill(profileMenu: NSMenu, with profiles: [Profile]) {
        profileMenu.removeAllItems()
        profileMenu.addItem(item("New Web Profile…", #selector(BrowserWindowController.newProfile(_:)), "n", [.command, .shift]))
        profileMenu.addItem(item("Edit Profile…", #selector(BrowserWindowController.editProfile(_:))))
        profileMenu.addItem(item("Sign Out of Profile…", #selector(BrowserWindowController.signOutProfile(_:))))
        profileMenu.addItem(item("Delete Profile…", #selector(BrowserWindowController.deleteProfile(_:))))
        profileMenu.addItem(.separator())
        for (index, profile) in profiles.enumerated() {
            let entry = item(profile.name, #selector(BrowserWindowController.selectProfile(_:)), index < 9 ? "\(index + 1)" : "")
            entry.representedObject = profile.id
            profileMenu.addItem(entry)
        }
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        for item in items { menu.addItem(item) }
        return menu
    }
}
