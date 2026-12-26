import AppKit

/// The windows of another app, seen from outside. It needs no permission to look.
enum AppWindow {
    /// True when the app shows a normal window on the desktop (Space) that the user looks at.
    static func isOnScreen(pid: pid_t) -> Bool {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.contains { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 }
    }

    /// Asks a running app to show a window again, as a click on its Dock icon does.
    /// macOS asks the user once per app before it lets Twin send this.
    static func requestWindow(pid: pid_t) {
        DispatchQueue.global().async {  // waits while macOS asks the user
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
                                               targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
                                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            _ = try? event.sendEvent(options: .noReply, timeout: 5)
        }
    }
}
