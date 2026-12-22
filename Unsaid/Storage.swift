import Foundation

/// Setup and the in-progress game live in UserDefaults; saved word sets in a JSON file.
enum Store {
    private static let defaults = UserDefaults.standard
    private static let setupKey = "unsaid.setup"
    private static let gameKey = "unsaid.game"

    static func loadSetup() -> SetupState? { load(setupKey) }
    static func saveSetup(_ s: SetupState) { save(s, setupKey) }
    static func loadGame() -> Game? { load(gameKey) }

    /// Everyone you've finished a game with, most-played first (then most recent).
    static func loadNames() -> [KnownName] {
        let list: [KnownName] = load(namesKey) ?? []
        return list.sorted { $0.games != $1.games ? $0.games > $1.games : $0.last > $1.last }
    }

    /// Adds one game to each of these names (matched ignoring case; the latest spelling wins).
    static func recordNames(_ names: [String]) {
        var list = loadNames()
        for n in names {
            if let i = list.firstIndex(where: { $0.name.lowercased() == n.lowercased() }) {
                list[i].games += 1
                list[i].last = .now
                list[i].name = n
            } else {
                list.append(KnownName(name: n, games: 1, last: .now))
            }
        }
        save(list, namesKey)
    }

    /// Fixes a saved name's spelling. If the new name is already saved, the two are merged.
    static func renameName(_ old: String, to new: String) {
        var list = loadNames()
        guard let i = list.firstIndex(where: { $0.name.lowercased() == old.lowercased() }) else { return }
        var entry = list.remove(at: i)
        if let j = list.firstIndex(where: { $0.name.lowercased() == new.lowercased() }) {
            list[j].games += entry.games
            list[j].last = max(list[j].last, entry.last)
            list[j].name = new
        } else {
            entry.name = new
            list.append(entry)
        }
        save(list, namesKey)
    }

    /// Takes a name off the list of past players.
    static func removeName(_ name: String) {
        save(loadNames().filter { $0.name.lowercased() != name.lowercased() }, namesKey)
    }

    private static let namesKey = "unsaid.names"

    /// When the app was last used: a setup change, a game step, or leaving the app.
    static var lastActive: Date? {
        get { defaults.object(forKey: "unsaid.lastActive") as? Date }
        set { defaults.set(newValue, forKey: "unsaid.lastActive") }
    }
    /// Whether the player has agreed to send category descriptions to Claude. Asked once.
    static var allowsAI: Bool {
        get { defaults.bool(forKey: "unsaid.allowsAI") }
        set { defaults.set(newValue, forKey: "unsaid.allowsAI") }
    }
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
