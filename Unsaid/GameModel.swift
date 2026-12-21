import SwiftUI
import UIKit

enum Screen { case setup, loading, ready, turn, summary, over }
enum ThemeSelection: Equatable { case none, draft, saved(String) }

struct ConfirmPrompt: Identifiable {
    let id = UUID()
    var title: String
    var message: String? = nil
    var confirm: String
    var destructive = false
    var action: () -> Void
}

struct FlashEvent: Equatable {
    let id = UUID()
    let outcome: Outcome
}

struct RankRow: Identifiable {
    var id: String { name }
    var rank: Int
    var name: String
    var score: Int
    var color: Color? = nil
    var members: String? = nil
    var isNext = false
    var isFirst = false
}

/// All of the game's state and rules, ported from the web version.
@Observable
final class GameModel {
    var screen: Screen = .setup

    // MARK: Setup state
    var setup: SetupState { didSet { Store.saveSetup(setup) } }
    var library: [ThemeSet]
    var draft: String? = nil
    var selection: ThemeSelection = .none
    var setupError: String?
    var hasKey: Bool
    var resumeGame: Game?
    var showKeySheet = false
    var confirm: ConfirmPrompt?
    private var afterKeySaved: (() -> Void)?

    // MARK: Game state
    var game: Game?
    var loadingTheme = ""
    var loadingCount = 0
    private var generateTask: Task<Void, Never>?

    // Turn
    var turnActive = false
    var results: [TurnResult] = []
    var card: Card?
    var cardID = UUID()
    var remaining: Double = 60
    var paused = false
    var flash: FlashEvent?
    private var endsAt = Date()
    private var tickTask: Task<Void, Never>?
    private var lastBeep: Int?
    var summaryTitle = ""

    // Results screen
    var resultsCanGo = false

    init() {
        setup = Store.loadSetup() ?? SetupState()
        library = Store.loadLibrary()
        hasKey = KeyStore.get() != nil
        clearThemeSelection()
        refreshResume()
    }

    // MARK: - Themes

    var currentTheme: String {
        switch selection {
        case .none: ""
        case .draft: draft ?? ""
        case .saved(let t): t
        }
    }

    var sortedLibrary: [ThemeSet] {
        library.sorted { a, b in
            let ga = a.theme.normalizedTheme == "general", gb = b.theme.normalizedTheme == "general"
            if ga != gb { return ga }
            return a.updatedAt > b.updatedAt
        }
    }

    func findSet(_ theme: String) -> ThemeSet? {
        let k = theme.normalizedTheme
        guard !k.isEmpty else { return nil }
        return library.first { $0.theme.normalizedTheme == k }
    }

    func isSelected(_ set: ThemeSet) -> Bool {
        if case .saved(let t) = selection { return t.normalizedTheme == set.id }
        return false
    }

    func clearThemeSelection() {
        draft = nil
        selection = .saved(Store.generalTheme)
    }

    func addDraft() {
        if draft == nil { draft = "" }
        selection = .draft
        setupError = nil
    }

    func setDraft(_ text: String) {
        draft = text
        selection = .draft
        setupError = nil
    }

    func select(_ set: ThemeSet) {
        selection = .saved(set.theme)
        // Drop an empty "new theme" pill once something else is picked.
        if let d = draft, d.trimmingCharacters(in: .whitespaces).isEmpty { draft = nil }
        setupError = nil
    }

    func askDelete(_ set: ThemeSet) {
        confirm = ConfirmPrompt(title: "Delete the saved words for “\(set.theme)”?", confirm: "Delete", destructive: true) { [self] in
            library.removeAll { $0.id == set.id }
            Store.saveLibrary(library)
            if isSelected(set) { selection = .none }
        }
    }

    var canRegenerate: Bool {
        guard let set = findSet(currentTheme) else { return false }
        return !set.builtin && set.theme.normalizedTheme != "general"
    }

    func regenerate() {
        guard let set = findSet(currentTheme) else { return }
        guard let key = KeyStore.get() else {
            setupError = "Add your Claude API key first (the key button, top right)."
            openKeySheet { [self] in regenerate() }
            return
        }
        confirm = ConfirmPrompt(title: "Replace the words for “\(set.theme)” with \(ClaudeService.cardCount) new ones?", confirm: "Replace") { [self] in
            setupError = nil
            generate(theme: set.theme, key: key, avoid: set.cards.map(\.word), rebuild: true)
        }
    }

    private func saveToLibrary(_ theme: String, _ cards: [Card], replace: Bool) {
        let k = theme.normalizedTheme
        var set = library.first { $0.theme.normalizedTheme == k } ?? ThemeSet(theme: theme, cards: [])
        if replace { set.cards = [] }
        var seen = Set(set.cards.map { $0.word.lowercased() })
        for c in cards where !seen.contains(c.word.lowercased()) {
            seen.insert(c.word.lowercased())
            set.cards.append(c)
        }
        set.updatedAt = .now
        library.removeAll { $0.theme.normalizedTheme == k }
        library.append(set)
        Store.saveLibrary(library)
    }

    // MARK: - Players and teams

    func teamOf(_ name: String) -> Int { setup.team[name] == 1 ? 1 : 0 }
    func teamMembers(_ t: Int) -> [String] { setup.players.filter { teamOf($0) == t } }

    func addPlayers(_ text: String) {
        // Allow "Ana, Ben, Cy" in one go.
        for part in text.split(separator: ",") { addPlayer(String(part)) }
    }

    private func addPlayer(_ raw: String) {
        let name = raw.collapsedWhitespace
        guard !name.isEmpty, !setup.players.contains(where: { $0.lowercased() == name.lowercased() }) else { return }
        setup.team[name] = teamMembers(1).count < teamMembers(0).count ? 1 : 0
        setup.players.append(name)
    }

    func removePlayer(_ name: String) {
        setup.players.removeAll { $0 == name }
        setup.team[name] = nil
    }

    func moveToOtherTeam(_ name: String) { setup.team[name] = 1 - teamOf(name) }

    func shuffleTeams() {
        for (i, p) in setup.players.shuffled().enumerated() { setup.team[p] = i % 2 }
    }

    func setMode(_ m: Mode) { setup.mode = m; setupError = nil }

    var startReady: Bool {
        let playersOK = setup.mode == .teams
            ? teamMembers(0).count >= 2 && teamMembers(1).count >= 2
            : setup.players.count >= 2
        return playersOK && !currentTheme.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: - API key

    func openKeySheet(then: (() -> Void)? = nil) {
        afterKeySaved = then
        showKeySheet = true
    }

    func saveKey(_ value: String) {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        KeyStore.set(v.isEmpty ? nil : v)
        hasKey = !v.isEmpty
        let then = afterKeySaved
        afterKeySaved = nil
        showKeySheet = false
        if hasKey {
            setupError = nil
            if let then { Task { @MainActor in try? await Task.sleep(for: .milliseconds(400)); then() } }
        }
    }

    func cancelKeySheet() { afterKeySaved = nil; showKeySheet = false }

    // MARK: - Saved game

    func refreshResume() {
        let g = Store.loadGame()
        resumeGame = (g?.deck.isEmpty == false) ? g : nil
    }

    func resume() {
        guard let g = Store.loadGame() else { return refreshResume() }
        game = g
        showReady()
    }

    /// Closes the saved game right where you are: no confirmation, no results screen.
    func endSaved() {
        Store.saveGame(nil)
        game = nil
        refreshResume()
    }

    // MARK: - Start

    func start() {
        let theme = currentTheme.trimmingCharacters(in: .whitespaces)
        if setup.mode == .teams {
            if teamMembers(0).count < 2 || teamMembers(1).count < 2 { setupError = "Each team needs at least 2 players."; return }
        } else if setup.players.count < 2 { setupError = "Add at least 2 players."; return }
        if theme.isEmpty { setupError = "Pick a theme."; return }
        setupError = nil

        if let set = findSet(theme) {
            return startGame(theme: set.theme, cards: set.cards)
        }
        guard let key = KeyStore.get() else {
            setupError = "Add your Claude API key first (the key button, top right)."
            openKeySheet { [self] in start() }
            return
        }
        generate(theme: theme, key: key, avoid: [], rebuild: false)
    }

    private func generate(theme: String, key: String, avoid: [String], rebuild: Bool) {
        loadingTheme = theme
        loadingCount = 0
        screen = .loading
        generateTask = Task { [self] in
            do {
                let cards = try await ClaudeService.generate(theme: theme, key: key, avoid: avoid) { [self] n in
                    loadingCount = n
                }
                try Task.checkCancellation()
                saveToLibrary(theme, cards, replace: rebuild)
                if rebuild {
                    // Back to setup with the rebuilt theme still picked.
                    draft = nil
                    selection = .saved(theme)
                    screen = .setup
                    return
                }
                draft = nil
                selection = .saved(theme)
                startGame(theme: theme, cards: cards)
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled {
                    screen = .setup
                    return
                }
                setupError = error is URLError
                    ? "Couldn't reach Claude. Check your connection and try again."
                    : error.localizedDescription
                screen = .setup
            }
        }
    }

    func cancelLoading() { generateTask?.cancel() }

    private func startGame(theme: String, cards: [Card]) {
        var g = Game(theme: theme, seconds: setup.seconds, mode: setup.mode,
                     players: setup.players.map { Player(name: $0, team: teamOf($0)) },
                     deck: cards.shuffled(), totalCards: cards.count)
        if g.mode == .teams {
            g.teams = (0...1).map { t in
                let n = setup.teamNames[t].trimmingCharacters(in: .whitespaces)
                return Team(name: n.isEmpty ? "Team \(t + 1)" : n, colorIndex: t, members: teamMembers(t))
            }
        }
        game = g
        save()
        showReady()
    }

    private func save() { Store.saveGame(game) }

    // MARK: - Turn order

    var isTeams: Bool { game?.mode == .teams }

    /// A round is everyone giving clues once. In team mode both teams get the same number of turns,
    /// so the smaller team's players may go twice.
    var roundLen: Int {
        guard let g = game else { return 0 }
        guard let teams = g.teams, g.mode == .teams else { return g.players.count }
        return 2 * max(teams[0].members.count, teams[1].members.count)
    }
    var roundTurn: Int { (game?.turn ?? 0) - (game?.roundStart ?? 0) }

    var currentTeamIndex: Int? {
        guard let g = game, g.mode == .teams else { return nil }
        if let sd = g.sd { return sd.order[sd.i] }
        return g.turn % 2
    }

    var currentTeam: Team? { currentTeamIndex.flatMap { game?.teams?[$0] } }

    var currentPlayerIndex: Int {
        guard let g = game else { return 0 }
        if g.mode == .solo {
            if let sd = g.sd { return sd.order[sd.i] }
            return g.turn % g.players.count
        }
        let t = currentTeam!
        let name = t.members[t.next % t.members.count]
        return g.players.firstIndex { $0.name == name } ?? 0
    }

    var currentPlayer: Player? { game?.players[currentPlayerIndex] }

    var currentColor: Color {
        currentTeam.map { Palette.teamColors[$0.colorIndex] } ?? .white
    }

    var progressText: String {
        guard let g = game else { return "" }
        if let sd = g.sd { return "Sudden death · turn \(sd.i + 1) of \(sd.order.count)" }
        return "Round \(g.round) · turn \(min(roundTurn + 1, roundLen)) of \(roundLen)"
    }

    func showReady() {
        if game?.roundOver == true { return showResults(final: false) }
        screen = .ready
    }

    // MARK: - Turn

    func startTurn() {
        guard let g = game else { return }
        results = []
        remaining = Double(g.seconds)
        paused = false
        endsAt = .now.addingTimeInterval(Double(g.seconds))
        turnActive = true
        lastBeep = nil
        drawCard()
        guard turnActive else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        tickTask?.cancel()
        tickTask = Task { [self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                tick()
            }
        }
        screen = .turn
    }

    private func drawCard() {
        guard game != nil else { return }
        if game!.deck.isEmpty {
            card = nil
            endTurn(deckEmpty: true)
            return
        }
        card = game!.deck.removeFirst()
        cardID = UUID()
    }

    var turnPoints: Int { results.reduce(0) { $0 + $1.result.points } }
    var secondsLeft: Int { max(0, Int(remaining.rounded(.up))) }

    private func tick() {
        guard turnActive, !paused else { return }
        remaining = endsAt.timeIntervalSinceNow
        let secs = Int(remaining.rounded(.up))
        if secs <= 5 && secs > 0 && lastBeep != secs { lastBeep = secs; Sound.shared.beep(880, 0.12) }
        if remaining <= 0 {
            Sound.shared.beep(520, 0.25)
            Sound.shared.beep(390, 0.5, after: 0.25)
            Haptics.timeUp()
            endTurn(deckEmpty: false)
        }
    }

    func mark(_ outcome: Outcome, swiped: Bool = false) {
        guard turnActive, let c = card, !paused else { return }
        results.append(TurnResult(card: c, result: outcome))
        if outcome == .skip { game?.deck.append(c) }   // skipped words go to the bottom of the pile
        if !swiped { flash = FlashEvent(outcome: outcome) }
        outcome == .taboo ? Haptics.taboo() : Haptics.tap()
        drawCard()
    }

    func undo() {
        guard turnActive, !paused, let last = results.popLast() else { return }
        if last.result == .skip, let i = game?.deck.lastIndex(of: last.card) { game?.deck.remove(at: i) }
        if let c = card { game?.deck.insert(c, at: 0) }
        game?.deck.insert(last.card, at: 0)
        drawCard()
    }

    func togglePause() {
        guard turnActive else { return }
        if paused {
            paused = false
            endsAt = .now.addingTimeInterval(remaining)
        } else {
            paused = true
            remaining = endsAt.timeIntervalSinceNow
        }
    }

    /// Pause automatically if the phone locks or the app goes to the background mid-turn.
    func autoPause() {
        if turnActive && !paused && card != nil { togglePause() }
    }

    func askEndTurn() {
        confirm = ConfirmPrompt(title: "End this turn now?", confirm: "End turn") { [self] in endTurn(deckEmpty: false) }
    }

    private func endTurn(deckEmpty: Bool) {
        guard turnActive else { return }
        tickTask?.cancel()
        tickTask = nil
        UIApplication.shared.isIdleTimerDisabled = false
        lastBeep = nil
        // The word on screen when time ran out goes back on top of the pile, unscored.
        if let c = card { game?.deck.insert(c, at: 0) }
        card = nil
        turnActive = false
        summaryTitle = deckEmpty ? "Out of words!" : "Time's up, \(currentPlayer?.name ?? "")!"
        screen = .summary
    }

    func cycleResult(_ id: UUID) {
        guard let i = results.firstIndex(where: { $0.id == id }) else { return }
        let prev = results[i].result
        results[i].result = prev.next
        // Keep the deck consistent: skipped words live at the bottom of the pile, others are used up.
        if prev == .skip, let j = game?.deck.lastIndex(of: results[i].card) { game?.deck.remove(at: j) }
        if results[i].result == .skip { game?.deck.append(results[i].card) }
    }

    func confirmScore() {
        guard game != nil else { return }
        let pts = turnPoints
        game!.players[currentPlayerIndex].score += pts
        if let t = currentTeamIndex {
            game!.teams![t].score += pts
            game!.teams![t].next += 1
        }
        results = []
        if var sd = game!.sd {
            sd.i += 1
            if sd.i >= sd.order.count {
                game!.sd = nil; game!.roundOver = true; game!.sdPlayed = true
            } else {
                game!.sd = sd
            }
        } else {
            game!.turn += 1
            if roundTurn >= roundLen { game!.roundOver = true }
        }
        save()
        if game!.deck.isEmpty { return showResults(final: true) }
        if game!.roundOver { return showResults(final: false) }
        // Straight to pass-the-phone, which shows the running scores.
        screen = .ready
    }

    // MARK: - Scores

    func rankedRows(highlightNext: Bool) -> [RankRow] {
        guard let g = game else { return [] }
        if let teams = g.teams, g.mode == .teams {
            let next = highlightNext ? currentTeamIndex : nil
            let sorted = teams.enumerated().sorted { $0.element.score > $1.element.score }
            return sorted.enumerated().map { rank, item in
                let (idx, t) = item
                let leader = t.score == sorted[0].element.score && t.score > 0 && sorted[0].element.score != sorted[1].element.score
                let members = t.members.map { n in "\(n) \(fmtPts(g.players.first { $0.name == n }?.score ?? 0))" }
                    .joined(separator: " · ")
                return RankRow(rank: rank + 1, name: t.name, score: t.score, color: Palette.teamColors[t.colorIndex],
                               members: members, isNext: idx == next, isFirst: leader)
            }
        }
        let next = highlightNext ? currentPlayerIndex : nil
        let sorted = g.players.enumerated().sorted { $0.element.score > $1.element.score }
        let top = sorted.first?.element.score ?? 0
        return sorted.enumerated().map { rank, item in
            RankRow(rank: rank + 1, name: item.element.name, score: item.element.score,
                    isNext: item.offset == next, isFirst: item.element.score == top && top > 0)
        }
    }

    func askEndGame() {
        confirm = ConfirmPrompt(title: "End the game and see final scores?", confirm: "End game", destructive: true) { [self] in
            showResults(final: true)
        }
    }

    /// The tied-for-first names and their score.
    var leaders: (names: [String], score: Int) {
        guard let g = game else { return ([], 0) }
        let list: [(String, Int)] = g.mode == .teams
            ? (g.teams ?? []).map { ($0.name, $0.score) }
            : g.players.map { ($0.name, $0.score) }
        let top = list.map(\.1).max() ?? 0
        return (list.filter { $0.1 == top }.map(\.0), top)
    }

    /// Shown at the end of every round (final = false) and when the game is over for good.
    func showResults(final: Bool) {
        guard game != nil else { return }
        resultsCanGo = !final && !game!.deck.isEmpty
        if resultsCanGo {
            game!.roundOver = true
            save()
        } else {
            Store.saveGame(nil)
        }
        screen = .over
    }

    func playAnotherRound() {
        guard game != nil else { return }
        game!.roundOver = false
        game!.sd = nil
        game!.sdPlayed = false
        game!.round += 1
        game!.roundStart = game!.turn
        save()
        showReady()
    }

    /// A tie: each tied player (or both teams) takes one more turn. Most points wins.
    func suddenDeath() {
        guard let g = game else { return }
        var order: [Int]
        if g.mode == .teams {
            let first = g.turn % 2
            order = [first, 1 - first]
        } else {
            // Tied players go in their usual turn order, starting from whoever is next.
            let tied = Set(leaders.names)
            let n = g.players.count, start = g.turn % n
            order = (0..<n).map { (start + $0) % n }.filter { tied.contains(g.players[$0].name) }
        }
        game!.roundOver = false
        game!.sd = SuddenDeath(order: order)
        save()
        showReady()
    }

    /// Ends the game for good and goes straight back to the home screen (players are kept).
    func finishGame() {
        Store.saveGame(nil)
        newGameSamePlayers()
    }

    func newGameSamePlayers() {
        game = nil
        clearThemeSelection()
        refreshResume()
        screen = .setup
    }

    func startOver() {
        Store.saveGame(nil)
        game = nil
        setup.players = []
        setup.team = [:]
        clearThemeSelection()
        refreshResume()
        screen = .setup
    }
}
