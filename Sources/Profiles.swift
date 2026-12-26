import AppKit
import WebKit

// MARK: - Profiles

struct Profile: Codable, Equatable {
    let id: UUID
    var name: String
    var homeURL: String

    var host: String { URL(string: homeURL)?.host ?? homeURL }

    /// Adds https:// when the user types a bare domain. Returns nil when there is no host.
    static func normalizedURL(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = trimmed.contains("://") ? trimmed : "https://" + trimmed
        return URL(string: full)?.host == nil ? nil : full
    }
}

extension Notification.Name {
    static let profilesDidChange = Notification.Name("TwinProfilesDidChange")
    static let profileSessionDidReset = Notification.Name("TwinProfileSessionDidReset")
}

@MainActor
final class ProfileStore {
    static let shared = ProfileStore()
    static let presetURLs = ["https://chatgpt.com", "https://claude.ai", "https://gemini.google.com",
                             "https://www.perplexity.ai", "https://grok.com"]
    private static let defaultsKey = "profiles"

    private(set) var profiles: [Profile]

    private init() {
        let saved = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
        profiles = saved
        if saved.isEmpty {
            profiles = [Profile(id: UUID(), name: "ChatGPT · Account 1", homeURL: "https://chatgpt.com"),
                        Profile(id: UUID(), name: "ChatGPT · Account 2", homeURL: "https://chatgpt.com")]
            persist()
        }
    }

    func profile(_ id: UUID) -> Profile? { profiles.first { $0.id == id } }

    func add(name: String, homeURL: String) -> Profile {
        let profile = Profile(id: UUID(), name: name, homeURL: homeURL)
        profiles.append(profile)
        commit()
        return profile
    }

    func update(_ profile: Profile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        commit()
    }

    /// Moves a profile before another one, or to the end.
    func move(_ id: UUID, before next: UUID?) {
        profiles = profiles.map(\.id).moving(id, before: next).compactMap(profile)
        commit()
    }

    /// Removes the profile, then deletes its login and site data.
    func remove(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        commit()  // windows drop this profile's web views before its store is deleted
        Task { await WebSession.destroy(id) }
    }

    private func commit() {
        persist()
        NotificationCenter.default.post(name: .profilesDidChange, object: nil)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}


@MainActor
enum ProfileForm {
    /// Asks for a profile name and website. Returns nil on Cancel or an invalid website.
    static func ask(title: String, name: String, url: String) -> (name: String, url: String)? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Each profile keeps its own login, separate from all other profiles."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let nameField = NSTextField(frame: NSRect(x: 0, y: 34, width: 300, height: 24))
        nameField.stringValue = name
        nameField.placeholderString = "Name, e.g. ChatGPT · Work"
        let urlBox = NSComboBox(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
        urlBox.addItems(withObjectValues: ProfileStore.presetURLs)
        urlBox.stringValue = url
        urlBox.placeholderString = "Website"
        nameField.nextKeyView = urlBox
        let form = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
        form.addSubview(nameField)
        form.addSubview(urlBox)
        alert.accessoryView = form
        alert.layout()
        alert.window.initialFirstResponder = nameField

        guard Dialog.run(alert) == .alertFirstButtonReturn else { return nil }
        guard let homeURL = Profile.normalizedURL(urlBox.stringValue) else { NSSound.beep(); return nil }
        let trimmedName = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        return (trimmedName.isEmpty ? (URL(string: homeURL)?.host ?? homeURL) : trimmedName, homeURL)
    }
}
