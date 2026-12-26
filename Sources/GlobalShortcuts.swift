import AppKit
import Carbon.HIToolbox

/// ⌃⌥1 to ⌃⌥9, which work while any app has the keyboard. macOS needs no permission for them.
@MainActor
enum GlobalShortcuts {
    static let count = digitKeys.count
    static func label(_ index: Int) -> String { "⌃⌥\(index + 1)" }

    private static let digitKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    private static let signature: OSType = 0x5457_494E  // "TWIN"
    private static var onPress: ((Int) -> Void)?

    /// Calls `onPress` with 0 for ⌃⌥1, 1 for ⌃⌥2, and so on.
    static func register(_ onPress: @escaping (Int) -> Void) {
        self.onPress = onPress
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let index = Int(id.id)
            DispatchQueue.main.async { GlobalShortcuts.onPress?(index) }
            return noErr
        }, 1, &pressed, nil, nil)
        for (index, key) in digitKeys.enumerated() {
            var reference: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), EventHotKeyID(signature: signature, id: UInt32(index)),
                                GetApplicationEventTarget(), 0, &reference)
        }
    }
}
