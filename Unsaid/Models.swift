import Foundation

struct Card: Codable, Hashable {
    var word: String
    var taboo: [String]
}

/// One saved word set per theme (matched case-insensitively).
struct ThemeSet: Codable, Identifiable {
    var theme: String
    var cards: [Card]
    var builtin: Bool = false
    var createdAt: Date = .now
    var updatedAt: Date = .now
    /// The App Store purchase that paid for it. nil for General.
    var purchase: String? = nil
    var id: String { theme.normalizedTheme }
}

enum Mode: String, Codable { case teams, solo }

struct SetupState: Codable {
    var players: [String] = []
    var seconds: Int = 60
    /// Skips allowed per turn; nil means unlimited.
    var skips: Int? = nil
    var mode: Mode = .teams
    var team: [String: Int] = [:]          // player name -> 0 or 1
    var teamNames: [String] = ["Team 1", "Team 2"]
    /// Each team's color, as an index into Palette.teamColors. Optional so older saves still load.
    var teamColors: [Int]? = nil
    /// The Individuals color, also an index into Palette.teamColors. A new one is picked each time the app is opened.
    var soloColor: Int? = nil
    /// True once someone picks a team color by hand. Until then the app picks a new pair each time it's opened.
    var colorsPicked: Bool? = nil
}

struct Player: Codable {
    var name: String
    var score: Int = 0
    var team: Int
}

struct Team: Codable {
    var name: String
    var colorIndex: Int
    var members: [String]
    var score: Int = 0
    var next: Int = 0
}

/// Sudden death: only the tied teams / players play, in `order` (indices into teams or players).
struct SuddenDeath: Codable {
    var order: [Int]
    var i: Int = 0
    /// Teams mode: who each team picked to go (team index → player name). Optional so older saves still load.
    var picks: [Int: String]? = nil
    /// Teams mode: who has already gone in sudden death, per team. Cleared once everyone on the team has gone.
    var used: [Int: [String]]? = nil
    /// Which sudden-death round this is (it repeats while still tied).
    var round: Int? = nil
}

struct Game: Codable {
    var theme: String
    var seconds: Int
    /// Skips allowed per turn; nil means unlimited.
    var skips: Int? = nil
    var mode: Mode
    var players: [Player]
    var deck: [Card]
    var totalCards: Int
    var turn: Int = 0
    var round: Int = 1
    var roundStart: Int = 0
    var teams: [Team]? = nil
    /// The Individuals color this game started with, as an index into Palette.teamColors. Optional so older saves still load.
    var soloColor: Int? = nil
    var sd: SuddenDeath? = nil
    var roundOver: Bool = false
    var sdPlayed: Bool = false
    /// Set once this game's players have gone into the name history, so they're counted once.
    var namesSaved: Bool? = nil

    /// Changes a player's name everywhere in the game. Does nothing (and returns false) if they aren't
    /// in it, or if someone else in it already has the new name.
    mutating func rename(_ old: String, to new: String) -> Bool {
        func isOld(_ n: String) -> Bool { n.lowercased() == old.lowercased() }
        guard let i = players.firstIndex(where: { isOld($0.name) }),
              !players.indices.contains(where: { $0 != i && players[$0].name.lowercased() == new.lowercased() })
        else { return false }
        func fix(_ n: String) -> String { isOld(n) ? new : n }
        players[i].name = new
        for t in (teams ?? []).indices { teams![t].members = teams![t].members.map(fix) }
        if var s = sd {
            s.picks = s.picks?.mapValues(fix)
            s.used = s.used?.mapValues { $0.map(fix) }
            sd = s
        }
        return true
    }
}

/// Someone you've finished a game with, offered above the keyboard next time.
struct KnownName: Codable {
    var name: String
    var games: Int
    var last: Date
}

enum Outcome: String, Codable {
    case correct, taboo, skip

    var next: Outcome {
        switch self { case .correct: .taboo; case .taboo: .skip; case .skip: .correct }
    }
    var label: String {
        switch self { case .correct: "+1 Got It"; case .taboo: "−1 Busted"; case .skip: "Skipped" }
    }
    var points: Int {
        switch self { case .correct: 1; case .taboo: -1; case .skip: 0 }
    }
}

struct TurnResult: Identifiable {
    let id = UUID()
    var card: Card
    var result: Outcome
}

extension String {
    var normalizedTheme: String {
        trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    /// "ice cream" → "Ice cream". Leaves a first word with its own capitals alone, like "iPhone".
    var capitalizingFirst: String {
        let first = prefix { !$0.isWhitespace }
        guard first == first.lowercased() else { return self }
        return prefix(1).uppercased() + dropFirst()
    }
    var collapsedWhitespace: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

func fmtPts(_ n: Int) -> String { (n > 0 ? "+" : "") + String(n) }

func joinNames(_ names: [String]) -> String {
    guard names.count > 1 else { return names.joined() }
    return names.dropLast().joined(separator: ", ") + " & " + names.last!
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

extension Game {
    /// A round is everyone giving clues once. In team mode both teams get the same number of turns,
    /// so the smaller team's players may go twice.
    var roundLen: Int {
        guard let teams, mode == .teams else { return players.count }
        return 2 * max(teams[0].members.count, teams[1].members.count)
    }

    /// Where the game is, kept short for the Game In Progress panel: "R1 · 1/4".
    var shortProgress: String {
        if let sd { return "Sudden Death · \(sd.i + 1)/\(sd.order.count)" }
        return "R\(round) · \(min(turn - roundStart + 1, roundLen))/\(roundLen)"
    }

    /// The same thing in full, for VoiceOver.
    var spokenProgress: String {
        if let sd { return "Sudden Death, turn \(sd.i + 1) of \(sd.order.count)" }
        return "Round \(round), turn \(min(turn - roundStart + 1, roundLen)) of \(roundLen)"
    }
}
