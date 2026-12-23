import SwiftUI
import StoreKit
import UIKit

enum Screen { case setup, loading, ready, turn, summary, over }
enum ThemeSelection: Equatable { case none, saved(String) }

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
    var isFirst = false
}

/// All of the game's state and rules, ported from the web version.
@Observable
final class GameModel {
    var screen: Screen = .setup

    // MARK: Setup state
    var setup: SetupState { didSet { Store.saveSetup(setup); touch() } }
    var library: [ThemeSet]
    var selection: ThemeSelection = .none
    var setupError: String?
    var resumeGame: Game?
    var confirm: ConfirmPrompt?

    // New category (the + button)
    let purchases = Purchases()
    private let cloud = CloudDecks()
    var showCategorySheet = false
    /// The team whose name and color are being edited in the team panel.
    var editingTeam: Int?
    /// People you've finished games with, offered above the keyboard.
    var knownNames: [KnownName] = Store.loadNames()
    var categoryPrompt = ""
    var categoryError: String?
    var categoryBusy = false
    /// The step Restore Purchases is on. nil while the panel is showing a new category instead.
    var restore: RestoreStep?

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
    /// 3, 2, 1 shown after Start turn, before the clock starts. nil when not counting down.
    var countdown: Int?
    private var countdownTask: Task<Void, Never>?
    private var lastBeep: Int?
    var summaryTitle = ""

    // Results screen
    var resultsCanGo = false

    init() {
        setup = Store.loadSetup() ?? SetupState()
        library = Store.loadLibrary()
        clearThemeSelection()
        refreshResume()
        clearIfStale()
        startFresh()
        syncCloud()
        cloud.start { [weak self] in self?.syncCloud() }
    }

    // MARK: - Fresh start

    /// Opening the app starts from scratch: no players, the usual team names and the default settings.
    /// A game in progress keeps its own players, teams and colors, and waits at the bottom of the page.
    /// Saved categories and the names of past players aren't part of this either.
    private func startFresh() {
        var fresh = SetupState()
        // Only so the new random colors differ from the last ones.
        fresh.teamColors = setup.teamColors
        fresh.soloColor = setup.soloColor
        setup = fresh
        randomizeColors()
    }

    /// How long the app can go unused before this group's details are cleared.
    static let staleAfter: TimeInterval = 6 * 60 * 60
    /// How long away counts as opening the app again, so a quick trip to another app doesn't change the colors.
    static let reopenAfter: TimeInterval = 10 * 60

    /// Marks the app as in use right now.
    func touch() { Store.lastActive = .now }

    /// Called on launch and whenever the app comes back, even if it was never closed. After 6 hours away,
    /// the players, teams, team names and colors and any unfinished game belong to a past get-together,
    /// so they're cleared. Turn length, skips, Teams or Individuals, and the category all stay.
    func clearIfStale() {
        defer { touch() }
        guard let last = Store.lastActive else { return }
        let away = Date.now.timeIntervalSince(last)
        if away > Self.reopenAfter, screen == .setup, editingTeam == nil { randomizeColors() }
        guard away > Self.staleAfter else { return }

        // Stop anything mid-turn.
        countdownTask?.cancel(); countdownTask = nil
        tickTask?.cancel(); tickTask = nil
        UIApplication.shared.isIdleTimerDisabled = false
        turnActive = false
        paused = false
        card = nil
        confirm = nil
        editingTeam = nil

        Store.saveGame(nil)
        game = nil
        refreshResume()

        var fresh = SetupState()
        fresh.seconds = setup.seconds
        fresh.skips = setup.skips
        fresh.mode = setup.mode
        setup = fresh
        randomizeColors()
        // A paid category still being written keeps its loading screen; it lands on the home page itself.
        if screen != .loading { screen = .setup }
    }

    // MARK: - Themes

    var currentTheme: String {
        switch selection {
        case .none: ""
        case .saved(let t): t
        }
    }

    var sortedLibrary: [ThemeSet] {
        library.sorted { a, b in
            let ga = a.theme.normalizedTheme == "general", gb = b.theme.normalizedTheme == "general"
            if ga != gb { return ga }
            // Oldest first, so a new category lands at the end of the row (just before +).
            return a.updatedAt < b.updatedAt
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
        selection = .saved(Store.generalTheme)
    }

    func select(_ set: ThemeSet) {
        selection = .saved(set.theme)
        setupError = nil
    }

    func askDelete(_ set: ThemeSet) {
        confirm = ConfirmPrompt(title: "Delete the saved words for “\(set.theme)”?",
                                message: set.purchase != nil && Purchases.canRestore ? "You can get them back with Restore Purchases." : nil,
                                confirm: "Delete", destructive: true) { [self] in
            library.removeAll { $0.id == set.id }
            if let p = set.purchase { cloud.delete(p) }
            Store.saveLibrary(library)
            if isSelected(set) { selection = .none }
        }
    }

    private func saveToLibrary(_ theme: String, _ cards: [Card], replace: Bool, purchase: String? = nil) {
        let k = theme.normalizedTheme
        var set = library.first { $0.theme.normalizedTheme == k } ?? ThemeSet(theme: theme, cards: [])
        if replace { set.cards = [] }
        var seen = Set(set.cards.map { $0.word.lowercased() })
        for c in cards where !seen.contains(c.word.lowercased()) {
            seen.insert(c.word.lowercased())
            set.cards.append(c)
        }
        set.updatedAt = .now
        set.purchase = purchase ?? set.purchase
        library.removeAll { $0.theme.normalizedTheme == k }
        library.append(set)
        Store.saveLibrary(library)
        if let purchase { cloud.undelete(purchase) }
        cloud.save(set)
    }

    /// Makes this phone and iCloud match: brings in categories from other phones (or from before a reinstall),
    /// drops ones deleted elsewhere, and backs up any that iCloud is missing.
    private func syncCloud() {
        var lib = library
        lib.removeAll { set in set.purchase.map(cloud.wasDeleted) ?? false }
        for var set in cloud.all() {
            guard let p = set.purchase, !cloud.wasDeleted(p), !lib.contains(where: { $0.purchase == p }) else { continue }
            set.theme = uniqueTitle(set.theme, in: lib)
            lib.append(set)
        }
        for set in lib { if let p = set.purchase, !cloud.has(p) { cloud.save(set) } }
        guard lib.map(\.id) != library.map(\.id) else { return }
        library = lib
        Store.saveLibrary(lib)
        if case .saved(let t) = selection, findSet(t) == nil { clearThemeSelection() }
    }

    // MARK: - Players and teams

    func teamOf(_ name: String) -> Int { setup.team[name] == 1 ? 1 : 0 }
    func teamMembers(_ t: Int) -> [String] { setup.players.filter { teamOf($0) == t } }

    /// Adds one or more names ("Ana, Ben, Cy" works too). With a team, they join that team;
    /// otherwise they go to whichever team is smaller.
    func addPlayers(_ text: String, team: Int? = nil) {
        for part in text.split(separator: ",") { addPlayer(String(part), team: team) }
    }

    private func addPlayer(_ raw: String, team: Int?) {
        let name = raw.collapsedWhitespace
        guard !name.isEmpty, !setup.players.contains(where: { $0.lowercased() == name.lowercased() }) else { return }
        setup.team[name] = team ?? (teamMembers(1).count < teamMembers(0).count ? 1 : 0)
        setup.players.append(name)
    }

    func removePlayer(_ name: String) {
        setup.players.removeAll { $0 == name }
        setup.team[name] = nil
    }

    /// The player with this name, ignoring capitals and extra spaces.
    func player(named raw: String) -> String? {
        let name = raw.collapsedWhitespace.lowercased()
        return setup.players.first { $0.lowercased() == name }
    }

    /// Changes a player's name. They're still the same person, so they keep their team and their place
    /// in the list, and the new name replaces the old one everywhere.
    func renamePlayer(_ old: String, to raw: String) {
        let new = String(raw.collapsedWhitespace.prefix(24))
        guard !new.isEmpty, new != old, [nil, old].contains(player(named: new)), let i = setup.players.firstIndex(of: old) else { return }
        let team = teamOf(old)
        setup.team[old] = nil
        setup.team[new] = team
        setup.players[i] = new
        renameKnownName(old, to: new)
    }

    func moveToOtherTeam(_ name: String) { setup.team[name] = 1 - teamOf(name) }

    /// Clears every name from both teams and the team names. The colors stay as they are.
    func resetTeams() {
        setup.players = []
        setup.team = [:]
        setup.teamNames = SetupState().teamNames
    }

    /// New colors for Team 1, Team 2 and Individuals, all three different.
    func randomizeColors() {
        randomizeTeamColors()
        randomizeSoloColor()
    }

    /// Gives Individuals a new color that neither team has.
    private func randomizeSoloColor() {
        let taken = [teamColorIndex(0), teamColorIndex(1), setup.soloColor]
        setup.soloColor = Palette.teamColors.indices.filter { !taken.contains($0) }.randomElement()
    }

    /// Gives the teams a new pair of colors, different from the last pair. Leaves them alone if someone
    /// picked a color by hand.
    private func randomizeTeamColors(avoiding other: Int? = nil) {
        guard setup.colorsPicked != true else { return }
        let order = Palette.teamColorOrder
        let now = Set([teamColorIndex(0), teamColorIndex(1)])
        var pairs: [[Int]] = []
        for a in order.indices {
            for b in order.indices {
                // Neighbors around the rainbow, like red and orange, are too alike to tell teams apart.
                let gap = abs(a - b)
                if min(gap, order.count - gap) >= 2, Set([order[a], order[b]]) != now,
                   order[a] != other, order[b] != other { pairs.append([order[a], order[b]]) }
            }
        }
        setup.teamColors = pairs.randomElement()
    }

    /// True once there's anything for Reset to undo: a player or a renamed team.
    var teamsChanged: Bool {
        !setup.players.isEmpty || setup.teamNames != SetupState().teamNames
    }

    /// Team t's color, as an index into Palette.teamColors (pink and blue if none are saved).
    func teamColorIndex(_ t: Int) -> Int {
        let i = setup.teamColors?[safe: t] ?? t
        return Palette.teamColors.indices.contains(i) ? i : t
    }

    func teamColor(_ t: Int) -> Color { Palette.teamColors[teamColorIndex(t)] }

    /// The color for everyone in Individuals play. A game keeps the one it started with.
    var soloColor: Color {
        Palette.teamColors[safe: game?.soloColor ?? setup.soloColor ?? 4] ?? Palette.teamColors[4]
    }

    /// Gives team t a color. If the other team has it, the two teams trade.
    func setTeamColor(_ t: Int, _ i: Int) {
        var c = [teamColorIndex(0), teamColorIndex(1)]
        if c[1 - t] == i { c[1 - t] = c[t] }
        c[t] = i
        setup.teamColors = c
        setup.colorsPicked = true
        if setup.soloColor == i { randomizeSoloColor() }
    }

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

    // MARK: - Saved game

    func refreshResume() {
        let g = Store.loadGame()
        resumeGame = (g?.deck.isEmpty == false) ? g : nil
    }

    func resume() {
        guard let g = Store.loadGame() else { return refreshResume() }
        game = g
        if setup.players.isEmpty { fillSetup(from: g) }
        showReady()
    }

    /// Puts a resumed game's players and settings on the home page, so they're there for another game after
    /// this one, as they would be if the app had never been closed.
    private func fillSetup(from g: Game) {
        var s = setup
        s.players = g.players.map(\.name)
        s.team = Dictionary(g.players.map { ($0.name, $0.team) }, uniquingKeysWith: { a, _ in a })
        s.seconds = g.seconds
        s.skips = g.skips
        s.mode = g.mode
        if let teams = g.teams, teams.count == 2 {
            s.teamNames = teams.map(\.name)
            s.teamColors = teams.map(\.colorIndex)
        }
        if let c = g.soloColor { s.soloColor = c }
        setup = s
        if [teamColorIndex(0), teamColorIndex(1)].contains(setup.soloColor) {
            // All three stay different: whichever the game isn't using changes.
            if g.mode == .solo { randomizeTeamColors(avoiding: g.soloColor) } else { randomizeSoloColor() }
        }
    }

    /// Closes the saved game right where you are: no confirmation, no results screen.
    func endSaved() {
        saveNames(Store.loadGame())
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
        guard let set = findSet(theme) else { setupError = "Pick a category."; return }
        setupError = nil
        guard resumeGame != nil else { return startGame(theme: set.theme, cards: set.cards) }
        confirm = ConfirmPrompt(title: "Start a new game?", message: "Your game in progress will be erased.",
                                confirm: "Start New Game", destructive: true) { [self] in
            endSaved()
            startGame(theme: set.theme, cards: set.cards)
        }
    }

    // MARK: - New category ($0.95)

    func openCategorySheet() {
        categoryError = nil
        if restore != .checking { restore = nil }
        showCategorySheet = true
        Task { await purchases.refresh() }
    }

    /// Pays (or reuses an unused purchase), then has the server write the cards.
    func createCategory() {
        let prompt = categoryPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !categoryBusy else { return }
        // Apple requires a clear yes before anything the player types goes to an outside AI.
        guard Store.allowsAI else {
            confirm = ConfirmPrompt(title: "Send your description to Claude?",
                                    message: "Your cards are written by Claude, an AI made by Anthropic. What you type is sent to our server and to Anthropic, so leave out anything private.",
                                    confirm: "Allow") { [self] in
                Store.allowsAI = true
                createCategory()
            }
            return
        }
        categoryError = nil
        categoryBusy = true
        Task { [self] in
            do {
                guard let purchase = try await purchases.purchaseForDeck() else { categoryBusy = false; return }
                categoryBusy = false
                showCategorySheet = false
                generate(prompt: prompt, purchase: purchase)
            } catch {
                categoryBusy = false
                categoryError = error.localizedDescription
            }
        }
    }

    private func generate(prompt: String, purchase: (transaction: StoreKit.Transaction, jws: String)) {
        loadingTheme = prompt
        loadingCount = 0
        screen = .loading
        generateTask = Task { [self] in
            do {
                let deck = try await DeckService.generate(prompt: prompt, transactionJWS: purchase.jws) { [self] n in
                    loadingCount = n
                }
                try Task.checkCancellation()
                let title = uniqueTitle(deck.title)
                saveToLibrary(title, deck.cards, replace: true, purchase: String(purchase.transaction.id))
                selection = .saved(title)
                // Only now is the purchase used up.
                await purchases.finish(purchase.transaction)
                categoryPrompt = ""
                setupError = nil
                screen = .setup
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled {
                    setupError = "Stopped. You've already paid for this one — tap + to get your words without paying again."
                } else if error is URLError {
                    setupError = "Couldn't reach the word generator. Check your connection and try again — you won't be charged again."
                } else {
                    setupError = error.localizedDescription
                }
                screen = .setup
            }
        }
    }

    /// "90s Movies", or "90s Movies 2" if that name is already taken.
    private func uniqueTitle(_ title: String, in sets: [ThemeSet]? = nil) -> String {
        let taken = Set((sets ?? library).map(\.id))
        guard taken.contains(title.normalizedTheme) else { return title }
        var n = 2
        while taken.contains("\(title) \(n)".normalizedTheme) { n += 1 }
        return "\(title) \(n)"
    }

    // MARK: Restore

    /// Brings back every category this Apple account has bought, for anyone iCloud didn't cover.
    /// Looks at what this phone already knows first. `signIn` asks Apple again, which brings up Apple's own
    /// sign-in: only Apple may ask for that password.
    func restorePurchases(signIn: Bool = false) {
        guard restore != .checking else { return }
        let before = restore
        restore = .checking
        categoryError = nil
        Task { [self] in
            do {
                if signIn { try await AppStore.sync() }
                let r = try await restoreMissing()
                restore = if !r.restored.isEmpty { .restored(r.restored) }
                    else if r.lost > 0 { .lost }
                    else if r.here > 0 { .allHere(r.here) }
                    else { .notFound(signedIn: signIn) }
            } catch StoreKitError.userCancelled {
                restore = before
            } catch {
                restore = .failed(error is URLError ? "Check your connection and try again." : error.localizedDescription,
                                  signIn: signIn)
            }
        }
    }

    /// `restored` has the names that came back. `lost` counts purchases that were delivered once but that the
    /// server no longer has.
    private func restoreMissing() async throws -> (restored: [String], lost: Int, here: Int) {
        var restored: [String] = [], lost = 0, here = 0
        let unused = await purchases.unfinishedIDs()
        for p in await purchases.history() {
            let id = String(p.transaction.id)
            if library.contains(where: { $0.purchase == id }) { here += 1; continue }
            guard let deck = try await DeckService.restore(transactionJWS: p.jws) else {
                // Never delivered: it's still waiting to be used, and the button already says "Already Paid".
                if !unused.contains(p.transaction.id) { lost += 1 }
                continue
            }
            // iCloud may have brought it in while we waited.
            if library.contains(where: { $0.purchase == id }) { here += 1; continue }
            let title = uniqueTitle(deck.title)
            saveToLibrary(title, deck.cards, replace: true, purchase: id)
            await purchases.finish(p.transaction)
            restored.append(title)
        }
        return (restored, lost, here)
    }

    func cancelLoading() { generateTask?.cancel() }

    private func startGame(theme: String, cards: [Card]) {
        var g = Game(theme: theme, seconds: setup.seconds, skips: setup.skips, mode: setup.mode,
                     players: setup.players.map { Player(name: $0, team: teamOf($0)) },
                     deck: cards.shuffled(), totalCards: cards.count)
        if g.mode == .teams {
            g.teams = (0...1).map { t in
                let n = setup.teamNames[t].trimmingCharacters(in: .whitespaces)
                return Team(name: n.isEmpty ? "Team \(t + 1)" : n, colorIndex: teamColorIndex(t), members: teamMembers(t))
            }
        }
        if g.mode == .solo { g.soloColor = setup.soloColor }
        game = g
        save()
        showReady()
    }

    private func save() { Store.saveGame(game); touch() }

    // MARK: - Turn order

    var isTeams: Bool { game?.mode == .teams }

    var roundLen: Int { game?.roundLen ?? 0 }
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
        var name = t.members[t.next % t.members.count]
        // In sudden death the team picks who goes.
        if let sd = g.sd, let pick = sd.picks?[sd.order[sd.i]], t.members.contains(pick) { name = pick }
        return g.players.firstIndex { $0.name == name } ?? 0
    }

    /// Sudden death (teams): the team up now picks who gives the clues.
    var canPickPlayer: Bool { isTeams && game?.sd != nil }

    /// Sudden death (teams): players who can't be picked yet because they've already gone
    /// (until everyone on their team has had a turn).
    var alreadyWent: Set<String> {
        guard canPickPlayer, let sd = game?.sd else { return [] }
        return Set(sd.used?[sd.order[sd.i]] ?? [])
    }

    /// Sudden death went another round because it was still tied.
    var stillTied: Bool { (game?.sd?.round ?? 1) > 1 }

    /// Sudden death (teams): the team up now hasn't picked yet, so no one can start.
    var needsPick: Bool {
        guard canPickPlayer, let sd = game?.sd else { return false }
        return sd.picks?[sd.order[sd.i]] == nil
    }

    func pickPlayer(_ name: String) {
        guard var sd = game?.sd, isTeams, !alreadyWent.contains(name) else { return }
        var picks = sd.picks ?? [:]
        picks[sd.order[sd.i]] = name
        sd.picks = picks
        game!.sd = sd
        save()
    }

    var currentPlayer: Player? { game?.players[currentPlayerIndex] }

    var currentColor: Color {
        currentTeam.map { Palette.teamColor($0.colorIndex) } ?? soloColor
    }

    /// The glow at the top: both teams' colors, or one color when the screen is about one team's turn.
    /// Individuals have one color of their own.
    var glowColors: [Color] {
        switch screen {
        case .setup, .loading:
            return setup.mode == .teams ? [teamColor(0), teamColor(1)] : [soloColor]
        case .ready, .turn, .summary:
            return [currentColor]
        case .over:
            guard isTeams, let teams = game?.teams else { return [soloColor] }
            return teams.map { Palette.teamColor($0.colorIndex) }
        }
    }

    var progressText: String {
        guard let g = game else { return "" }
        if let sd = g.sd {
            let r = sd.round ?? 1
            return "Sudden Death\(r > 1 ? " \(r)" : "") · Turn \(sd.i + 1) of \(sd.order.count)"
        }
        return "Round \(g.round) · Turn \(min(roundTurn + 1, roundLen)) of \(roundLen)"
    }

    func showReady() {
        if game?.roundOver == true { return showResults(final: false) }
        screen = .ready
    }

    // MARK: - Turn

    /// Start turn: count down 3, 2, 1 so everyone can settle in, then start the clock.
    func beginCountdown() {
        guard countdown == nil, game != nil, !needsPick else { return }
        countdownTask?.cancel()
        Sound.shared.preload()
        countdownTask = Task { [self] in
            for n in stride(from: 3, through: 1, by: -1) {
                countdown = n
                Sound.shared.beep(660, 0.12)
                Haptics.tap()
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled || screen != .ready { countdown = nil; return }
            }
            countdown = nil
            Sound.shared.beep(990, 0.2)
            startTurn()
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    func startTurn() {
        guard let g = game else { return }
        Sound.shared.preload()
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

    /// Skips left this turn; nil when unlimited.
    var skipsLeft: Int? {
        guard let limit = game?.skips else { return nil }
        return max(0, limit - results.filter { $0.result == .skip }.count)
    }

    func mark(_ outcome: Outcome, swiped: Bool = false) {
        guard turnActive, let c = card, !paused else { return }
        if outcome == .skip, skipsLeft == 0 { return }
        record(c, outcome)
        if !swiped { flash = FlashEvent(outcome: outcome) }
        // A swipe already played these the moment the card was let go.
        if !swiped { feedback(outcome) }
        drawCard()
    }

    private func record(_ c: Card, _ outcome: Outcome) {
        results.append(TurnResult(card: c, result: outcome))
        if outcome == .skip { game?.deck.append(c) }   // skipped words go to the bottom of the pile
    }

    /// The sound and buzz for a result.
    func feedback(_ outcome: Outcome) {
        switch outcome {
        case .correct: Sound.shared.correct(); Haptics.tap()
        case .taboo: Sound.shared.wrong(); Haptics.taboo()
        case .skip: Haptics.tap()
        }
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
        confirm = ConfirmPrompt(title: "End this turn now?", confirm: "End Turn") { [self] in endTurn(deckEmpty: false) }
    }

    private func endTurn(deckEmpty: Bool) {
        guard turnActive else { return }
        tickTask?.cancel()
        tickTask = nil
        UIApplication.shared.isIdleTimerDisabled = false
        lastBeep = nil
        // The word on screen when time ran out counts as skipped: it's in the summary, where it can still be
        // changed to Got it, and it goes to the bottom of the pile.
        if let c = card { record(c, .skip) }
        card = nil
        turnActive = false
        summaryTitle = deckEmpty ? "Out of words!" : "Time's up, \(currentPlayer?.name ?? "")!"
        screen = .summary
    }

    func cycleResult(_ id: UUID) {
        guard let i = results.firstIndex(where: { $0.id == id }) else { return }
        let prev = results[i].result
        results[i].result = prev.next   // the skip limit is only for during the turn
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
            // A sudden-death pick doesn't move the team's usual order along.
            if game!.sd?.picks?[t] == nil { game!.teams![t].next += 1 }
        }
        results = []
        if var sd = game!.sd {
            // Teams: remember who went, so they can't be picked again until the whole team has.
            if let t = currentTeamIndex, let members = game!.teams?[t].members {
                var used = sd.used ?? [:]
                var list = used[t] ?? []
                list.append(game!.players[currentPlayerIndex].name)
                if Set(list).isSuperset(of: members) { list = [] }
                used[t] = list
                sd.used = used
            }
            sd.i += 1
            if sd.i >= sd.order.count {
                if let order = stillTiedOrder(sd.order) {
                    // Still tied: go again with whoever's still tied, picking fresh.
                    sd.order = order
                    sd.i = 0
                    sd.picks = nil
                    sd.round = (sd.round ?? 1) + 1
                    game!.sd = sd
                } else {
                    game!.sd = nil; game!.roundOver = true; game!.sdPlayed = true
                }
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

    /// Individuals play: everyone's final place.
    var rankedRows: [RankRow] {
        let sorted = (game?.players ?? []).sorted { $0.score > $1.score }
        let top = sorted.first?.score ?? 0
        return sorted.enumerated().map { rank, p in
            RankRow(rank: rank + 1, name: p.name, score: p.score, isFirst: p.score == top && top > 0)
        }
    }

    func askEndGame() {
        confirm = ConfirmPrompt(title: "End the game and see final scores?", confirm: "End Game", destructive: true) { [self] in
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

    // MARK: - Name history

    /// Once a game is over, everyone in it goes into the name history (once per game,
    /// and only if at least one turn was played).
    private func saveNames(_ g: Game?) {
        guard let g, g.turn > 0, g.namesSaved != true else { return }
        Store.recordNames(g.players.map(\.name))
        knownNames = Store.loadNames()
        if game != nil { game!.namesSaved = true }
    }

    /// Renames someone in the list of past players, and in the saved game so the old name doesn't come
    /// back when that game ends.
    func renameKnownName(_ old: String, to raw: String) {
        let new = raw.collapsedWhitespace
        guard !new.isEmpty, new != old else { return }
        Store.renameName(old, to: new)
        knownNames = Store.loadNames()
        if var g = Store.loadGame(), g.rename(old, to: new) {
            Store.saveGame(g)
            refreshResume()
        }
    }

    func forgetName(_ name: String) {
        Store.removeName(name)
        knownNames = Store.loadNames()
    }

    /// Past names to offer above the keyboard: not already playing, and matching what's typed so far.
    func nameSuggestions(typed: String) -> [String] {
        let taken = Set(setup.players.map { $0.lowercased() })
        let q = typed.trimmingCharacters(in: .whitespaces).lowercased()
        return knownNames.map(\.name).filter { n in
            !taken.contains(n.lowercased()) && (q.isEmpty || n.lowercased().hasPrefix(q))
        }
    }

    /// Shown at the end of every round (final = false) and when the game is over for good.
    func showResults(final: Bool) {
        guard game != nil else { return }
        resultsCanGo = !final && !game!.deck.isEmpty
        if !resultsCanGo { saveNames(game) }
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

    /// After a sudden-death round: the order for another round if the top is still tied, else nil.
    private func stillTiedOrder(_ order: [Int]) -> [Int]? {
        guard let g = game else { return nil }
        if g.mode == .teams {
            guard let teams = g.teams, teams.count == 2, teams[0].score == teams[1].score else { return nil }
            return order
        }
        let top = order.map { g.players[$0].score }.max() ?? 0
        let tied = order.filter { g.players[$0].score == top }
        return tied.count > 1 ? tied : nil
    }

    /// Ends the game for good and goes straight back to the home screen (players are kept).
    func finishGame() {
        saveNames(game)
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

/// Where Restore Purchases has got to.
enum RestoreStep: Equatable {
    case checking
    case restored([String])
    /// Nothing to bring back: this many are already on the phone.
    case allHere(Int)
    /// `signedIn` once they've already signed in to Apple to look again.
    case notFound(signedIn: Bool)
    case lost
    /// `signIn` is whether trying again should ask Apple too.
    case failed(String, signIn: Bool)
}
