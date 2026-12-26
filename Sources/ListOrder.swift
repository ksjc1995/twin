import Foundation

/// The user's own order of the desktop apps and copies in the list, kept by id.
/// Items that the user has not moved come last, by name.
enum ListOrder {
    private static let defaultsKey = "desktopOrder"
    private static var saved: [String] {
        get { UserDefaults.standard.stringArray(forKey: defaultsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    static func sorted<Item>(_ items: [Item], id: (Item) -> String, name: (Item) -> String) -> [Item] {
        let places = Dictionary(saved.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return items.sorted { a, b in
            let (placeA, placeB) = (places[id(a)] ?? .max, places[id(b)] ?? .max)
            return placeA == placeB ? name(a).localizedStandardCompare(name(b)) == .orderedAscending : placeA < placeB
        }
    }

    /// Saves a new order for one group of items, for example the copies of one app.
    static func save(_ group: [String]) { saved = saved.filter { !group.contains($0) } + group }
}

extension Array where Element: Equatable {
    /// The same items with `item` before `next`, or last when `next` is nil.
    func moving(_ item: Element, before next: Element?) -> [Element] {
        guard item != next else { return self }
        var result = filter { $0 != item }
        result.insert(item, at: next.flatMap(result.firstIndex(of:)) ?? result.endIndex)
        return result
    }
}
