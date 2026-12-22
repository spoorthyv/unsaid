import Foundation

/// Keeps bought categories in the player's own iCloud, so they survive deleting the app and show up on
/// their other iPhones. Uses iCloud's small key-value store: 1 MB per player, and a category is about 3 KB.
///
/// Each category is stored under its purchase's ID. Deleting one leaves a marker behind, so another
/// phone that still has it doesn't bring it back. With iCloud off, all of this quietly does nothing.
final class CloudDecks {
    private let store = NSUbiquitousKeyValueStore.default
    private var watcher: Task<Void, Never>?

    /// Calls back whenever iCloud brings in a change from another phone, or the first download after a reinstall.
    func start(onChange: @escaping () -> Void) {
        watcher = Task {
            let changes = NotificationCenter.default
                .notifications(named: NSUbiquitousKeyValueStore.didChangeExternallyNotification).map { _ in }
            for await _ in changes { onChange() }
        }
        store.synchronize()
    }

    func all() -> [ThemeSet] {
        store.dictionaryRepresentation.compactMap { key, value in
            guard key.hasPrefix(Self.deck), let data = value as? Data else { return nil }
            return Self.unpack(data)
        }
        .sorted { $0.createdAt < $1.createdAt }
    }

    func has(_ purchase: String) -> Bool { store.object(forKey: Self.deck + purchase) != nil }
    func wasDeleted(_ purchase: String) -> Bool { store.bool(forKey: Self.deleted + purchase) }

    func save(_ set: ThemeSet) {
        guard let purchase = set.purchase, let data = Self.pack(set) else { return }
        store.set(data, forKey: Self.deck + purchase)
    }

    func delete(_ purchase: String) {
        store.removeObject(forKey: Self.deck + purchase)
        store.set(true, forKey: Self.deleted + purchase)
    }

    /// The player asked for a deleted category back.
    func undelete(_ purchase: String) { store.removeObject(forKey: Self.deleted + purchase) }

    private static let deck = "deck."
    private static let deleted = "deleted."

    private static func pack(_ set: ThemeSet) -> Data? {
        guard let json = try? JSONEncoder().encode(set) else { return nil }
        return try? (json as NSData).compressed(using: .zlib) as Data
    }
    private static func unpack(_ data: Data) -> ThemeSet? {
        guard let json = try? (data as NSData).decompressed(using: .zlib) as Data else { return nil }
        return try? JSONDecoder().decode(ThemeSet.self, from: json)
    }
}
