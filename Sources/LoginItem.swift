import ServiceManagement

/// "Open at Login". macOS keeps the setting, and lists it in System Settings under Login Items.
@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func toggle() throws {
        if isOn { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
    }
}
