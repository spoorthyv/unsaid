import Foundation
import Security

/// Setup and the in-progress game live in UserDefaults; saved word sets in a JSON file.
enum Store {
    private static let defaults = UserDefaults.standard
    private static let setupKey = "unsaid.setup"
    private static let gameKey = "unsaid.game"

    static func loadSetup() -> SetupState? { load(setupKey) }
    static func saveSetup(_ s: SetupState) { save(s, setupKey) }
    static func loadGame() -> Game? { load(gameKey) }
    static func saveGame(_ g: Game?) {
        if let g { save(g, gameKey) } else { defaults.removeObject(forKey: gameKey) }
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    private static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    // MARK: Word sets

    private static var libraryURL: URL {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "library.json")
    }

    static let generalTheme = "General"

    static func loadLibrary() -> [ThemeSet] {
        var lib = (try? JSONDecoder().decode([ThemeSet].self, from: Data(contentsOf: libraryURL))) ?? []
        if !lib.contains(where: { $0.theme.normalizedTheme == "general" }) {
            lib.append(ThemeSet(theme: generalTheme, cards: generalCards, builtin: true,
                                createdAt: .distantPast, updatedAt: .distantPast))
        }
        return lib
    }

    static func saveLibrary(_ lib: [ThemeSet]) {
        // The built-in set is rebuilt on load, so it isn't written out unless it was added to.
        if let data = try? JSONEncoder().encode(lib) { try? data.write(to: libraryURL, options: .atomic) }
    }

    static let generalCards: [Card] = {
        guard let url = Bundle.main.url(forResource: "general", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let cards = try? JSONDecoder().decode([Card].self, from: data) else { return [] }
        return cards
    }()
}

/// The Anthropic API key is kept in the Keychain, on this device only.
enum KeyStore {
    private static let service = "com.spoorthyv.unsaid.anthropic"
    private static let account = "api-key"

    static func get() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}
