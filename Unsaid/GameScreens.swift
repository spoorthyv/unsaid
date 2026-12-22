import SwiftUI

// MARK: - Loading

struct LoadingView: View {
    @Environment(GameModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            HoppingDots().padding(.bottom, 30)
            Text("Writing your cards")
                .font(AppFont.serif(40)).multilineTextAlignment(.center)
            Text("“\(model.loadingTheme)”").font(AppFont.inter(15)).foregroundStyle(Palette.sub).padding(.top, 6)
            ProgressView(value: max(0.03, min(1, Double(model.loadingCount) / Double(DeckService.cardCount))))
                .progressViewStyle(.linear)
                .tint(.white)
                .frame(maxWidth: 260)
                .padding(.top, 20).padding(.bottom, 10)
                .animation(.easeOut(duration: 0.3), value: model.loadingCount)
            Text(model.loadingCount == 0 ? "Getting started…" : "\(model.loadingCount) / \(DeckService.cardCount) words")
                .font(AppFont.inter(16)).monospacedDigit().foregroundStyle(Palette.muted)
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Dock { Button("Cancel") { model.cancelLoading() }.appButton(.ghost) }
        }
    }
}

struct HoppingDots: View {
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<4, id: \.self) { i in
                    let phase = ((t - Double(i) * 0.12).truncatingRemainder(dividingBy: 0.9)) / 0.9
                    let lift = phase < 0.4 ? sin(phase / 0.4 * .pi / 2) : cos((phase - 0.4) / 0.6 * .pi / 2)
                    Circle().fill(Color.white.opacity([1, 0.75, 0.5, 0.3][i]))
                        .frame(width: 14, height: 14)
                        .offset(y: -14 * max(0, lift))
                }
            }
            .frame(height: 28, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Pass the phone

struct ReadyView: View {
    @Environment(GameModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.progressText).font(AppFont.inter(15)).foregroundStyle(Palette.sub)
                Spacer()
                LinkButton(title: "End Game") { model.cancelCountdown(); model.askEndGame() }
            }
            .padding(.horizontal, 20).padding(.top, 12)
            MiniScores().padding(.top, 12)
            Spacer()
            if let n = model.countdown {
                // 3, 2, 1 before the clock starts.
                VStack(spacing: 0) {
                    Text("Get ready, \(model.currentPlayer?.name ?? "")")
                        .font(AppFont.inter(18)).foregroundStyle(Palette.sub)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(n)")
                        .font(AppFont.serif(160)).foregroundStyle(model.currentColor)
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .id(n)
                        .transition(.asymmetric(insertion: .scale(scale: 1.4).combined(with: .opacity),
                                                removal: .scale(scale: 0.7).combined(with: .opacity)))
                }
                .padding(.horizontal, 20)
                .animation(.spring(duration: 0.4, bounce: 0.2), value: n)
            } else {
            if model.needsPick, let team = model.currentTeam {
                // Sudden death: the team picks who goes before anyone is named.
                VStack(spacing: 0) {
                    if model.stillTied {
                        Text("Still tied! Go again.").font(AppFont.inter(18)).foregroundStyle(Palette.sub)
                            .padding(.bottom, 10)
                    }
                    Text("Who's going for \(team.name)?")
                        .font(AppFont.serif(44)).foregroundStyle(model.currentColor)
                        .multilineTextAlignment(.center).minimumScaleFactor(0.6).lineLimit(2)
                    PlayerPicker(team: team, color: model.currentColor, selected: nil,
                                 unavailable: model.alreadyWent) { model.pickPlayer($0) }
                        .padding(.top, 28)
                }
            } else {
            // The name's color shows whose team is up.
            VStack(spacing: 0) {
                Text("Pass the phone to").font(AppFont.inter(18)).foregroundStyle(Palette.sub)
                Text(model.currentPlayer?.name ?? "")
                    .font(AppFont.serif(72)).foregroundStyle(model.currentColor)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.5).lineLimit(2)
                    .padding(.top, 10)
                    .contentTransition(.opacity)
                    .animation(.snappy, value: model.currentPlayer?.name)
                if model.canPickPlayer, let team = model.currentTeam {
                    // Already picked: still tappable to switch.
                    PlayerPicker(team: team, color: model.currentColor,
                                 selected: model.currentPlayer?.name,
                                 unavailable: model.alreadyWent) { model.pickPlayer($0) }
                        .padding(.top, 28)
                }
            }
            .padding(.horizontal, 20)
            }
            }
            Spacer()
        }
        .animation(.snappy, value: model.countdown == nil)
        .animation(.snappy, value: model.needsPick)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Dock {
                if model.countdown != nil {
                    Button("Cancel") { model.cancelCountdown() }.appButton(.ghost)
                } else {
                    Button("Start Turn") { model.beginCountdown() }.appButton()
                        .disabled(model.needsPick)
                }
            }
        }
        .onDisappear { model.cancelCountdown() }
    }
}

/// Sudden death: the team taps who's going up.
struct PlayerPicker: View {
    var team: Team
    var color: Color
    var selected: String?
    /// Already went this sudden death; shown but can't be picked.
    var unavailable: Set<String> = []
    var pick: (String) -> Void

    var body: some View {
        VStack(spacing: 12) {
            if selected != nil {
                Text("Not them? Tap to switch").font(AppFont.inter(15)).foregroundStyle(Palette.sub)
            }
            FlowLayout(spacing: 8, centered: true) {
                ForEach(team.members, id: \.self) { name in
                    let on = name == selected
                    let off = unavailable.contains(name)
                    Button { pick(name) } label: {
                        Text(name).lineLimit(1)
                            .font(AppFont.inter(15, medium: true))
                            .strikethrough(off)
                            .foregroundStyle(on ? Palette.onTeam : color)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(on ? color : .clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(color.opacity(on ? 0 : 0.6)))
                            .opacity(off ? 0.35 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(off)
                    .accessibilityHint(off ? "Already went. Everyone on the team goes once first." : "")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .animation(.snappy, value: selected)
    }
}

/// Compact running scores: teams side by side (tap one to see each player's points), or players in a row.
struct MiniScores: View {
    @Environment(GameModel.self) private var model
    @State private var openTeam: Int?

    var body: some View {
        if let g = model.game {
            if let teams = g.teams, g.mode == .teams {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(teams.indices, id: \.self) { i in
                        teamPill(teams[i], index: i, players: g.players)
                    }
                }
                .padding(.horizontal, 20)
            } else {
                ScrollViewReader { row in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(g.players.indices, id: \.self) { i in
                                playerPill(g.players[i].name, g.players[i].score, isUp: i == model.currentPlayerIndex)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    // With a lot of players, whoever's up could be off the side of the screen.
                    .onAppear { row.scrollTo(model.currentPlayerIndex, anchor: .center) }
                }
            }
        }
    }

    private func teamPill(_ t: Team, index i: Int, players: [Player]) -> some View {
        let color = Palette.teamColors[t.colorIndex]
        let open = openTeam == i
        return Button {
            withAnimation(.snappy) { openTeam = open ? nil : i }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) {
                    Text(t.name).font(AppFont.serifItalic(20)).foregroundStyle(color).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(t.score)").font(AppFont.serif(26)).monospacedDigit()
                }
                if open {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(t.members, id: \.self) { name in
                            HStack {
                                Text(name).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(fmtPts(players.first { $0.name == name }?.score ?? 0)).monospacedDigit()
                            }
                        }
                    }
                    .font(AppFont.inter(14)).foregroundStyle(Palette.sub)
                    .padding(.bottom, 4)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(open ? "Hides each player's points" : "Shows each player's points")
    }

    /// The player whose turn it is gets a border in the game's color.
    private func playerPill(_ name: String, _ score: Int, isUp: Bool) -> some View {
        HStack(spacing: 14) {
            Text(name).font(AppFont.inter(15, medium: true)).foregroundStyle(Palette.dim).lineLimit(1)
            Text("\(score)").font(AppFont.serif(26)).monospacedDigit()
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(isUp ? model.soloColor : Palette.border))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isUp ? .isSelected : [])
    }
}

// MARK: - Turn

struct TurnView: View {
    @Environment(GameModel.self) private var model
    @State private var dragX: CGFloat = 0
    @State private var dragY: CGFloat = 0
    @State private var cardOpacity: Double = 1
    @State private var cardScale: CGFloat = 1
    @State private var ringOpacity: Double = 0
    @State private var ringColor = Palette.good
    @State private var shakeX: CGFloat = 0
    @State private var flying = false

    var body: some View {
        VStack(spacing: 0) {
            topRow
            // The card is only as tall as its words, centered in the space between the timer and the buttons.
            GeometryReader { geo in
                cardStack(width: geo.size.width)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .padding(.vertical, 16)
            actions
            footer
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .onChange(of: model.cardID) { _, _ in
            cardScale = 0.94; cardOpacity = 0
            withAnimation(.easeOut(duration: 0.16)) { cardScale = 1; cardOpacity = 1 }
        }
        .onChange(of: model.flash) { _, ev in
            guard let ev else { return }
            if ev.outcome == .skip {
                Task {
                    withAnimation(.easeOut(duration: 0.1)) { shakeX = -12 }
                    try? await Task.sleep(for: .milliseconds(100))
                    withAnimation(.easeOut(duration: 0.15)) { shakeX = 0 }
                }
            } else {
                ringColor = ev.outcome == .correct ? Palette.good : Palette.bad
                ringOpacity = 1
                withAnimation(.easeOut(duration: 0.3)) { ringOpacity = 0 }
            }
        }
    }

    // Equal side columns keep the timer centered however long the name is.
    private var topRow: some View {
        HStack(spacing: 10) {
            Text(model.currentPlayer?.name ?? "")
                .font(AppFont.inter(16, medium: true)).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            TimerButton()
            Text("\(fmtPts(model.turnPoints)) pts")
                .font(AppFont.inter(16, medium: true)).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func cardStack(width: CGFloat) -> some View {
        let canSwipe = model.turnActive && !model.paused && model.card != nil && !flying
        // Mostly upward is a skip; anything else is left or right.
        let up = -dragY > abs(dragX)
        let noSkips = model.skipsLeft == 0
        return ZStack(alignment: .top) {
            CardFace(card: model.card, color: model.currentColor, paused: model.paused)
                .offset(x: shakeX)
                // The flash ring hugs the card (as an overlay, so it doesn't stretch the stack).
                .overlay {
                    RoundedRectangle(cornerRadius: 31, style: .continuous)
                        .strokeBorder(ringColor, lineWidth: 3)
                        .padding(-5)
                        .opacity(ringOpacity)
                        .allowsHitTesting(false)
                }
            HStack {
                stamp("Got It +1", color: Palette.good, angle: -10)
                    .opacity(dragX > 0 && !up ? min(1, dragX / 90) : 0)
                Spacer()
                stamp("Busted −1", color: Palette.bad, angle: 10)
                    .opacity(dragX < 0 && !up ? min(1, -dragX / 90) : 0)
            }
            .padding(.horizontal, 18).padding(.top, 14)
            .allowsHitTesting(false)
        }
        // Just inside the top: clear of the word, the timer and the Dynamic Island.
        .overlay(alignment: .top) {
            stamp(noSkips ? "No Skips Left" : "Skip", color: .white, angle: 0)
                .opacity(up ? min(1, -dragY / (noSkips ? 14 : 90)) : 0)
                .padding(.top, 8)
                .allowsHitTesting(false)
        }
        .scaleEffect(cardScale)
        .opacity(cardOpacity)
        .offset(x: dragX, y: dragY)
        .rotationEffect(.degrees(dragX / 20))
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in 
                    guard canSwipe else { return }
                    dragX = v.translation.width
                    // Follows the finger up; barely moves down, or up when there are no skips left.
                    let y = v.translation.height
                    dragY = y < 0 && !noSkips ? y : max(-24, min(24, y * 0.15))
                }
                .onEnded { v in
                    guard canSwipe else { withAnimation(.easeOut(duration: 0.2)) { dragX = 0; dragY = 0 }; return }
                    let dx = v.translation.width, dy = v.translation.height
                    if -dy > abs(dx) {
                        guard !noSkips, -dy > 110 || (-dy > 40 && v.velocity.height < -500) else {
                            withAnimation(.easeOut(duration: 0.2)) { dragX = 0; dragY = 0 }
                            return
                        }
                        model.feedback(.skip)
                        flying = true
                        withAnimation(.easeIn(duration: 0.18)) {
                            dragY = -700
                            cardOpacity = 0
                        }
                        Task {
                            try? await Task.sleep(for: .milliseconds(180))
                            dragX = 0
                            dragY = 0
                            flying = false
                            model.mark(.skip, swiped: true)
                        }
                        return
                    }
                    let fast = abs(dx) > 40 && abs(v.velocity.width) > 500
                    if abs(dx) > width * 0.28 || fast {
                        let dir: CGFloat = dx > 0 ? 1 : -1
                        // Sound and buzz right as the card is let go, not after it flies off.
                        model.feedback(dir > 0 ? .correct : .taboo)
                        flying = true
                        withAnimation(.easeIn(duration: 0.18)) {
                            dragX = dir * (width + 80)
                            cardOpacity = 0
                        }
                        Task {
                            try? await Task.sleep(for: .milliseconds(180))
                            dragX = 0
                            dragY = 0
                            flying = false
                            model.mark(dir > 0 ? .correct : .taboo, swiped: true)
                        }
                    } else {
                        withAnimation(.easeOut(duration: 0.2)) { dragX = 0; dragY = 0 }
                    }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityHint("Swipe right if your team got it, left if you said a forbidden word, up to skip")
    }

    private func stamp(_ text: String, color: Color, angle: Double) -> some View {
        Text(text)
            .font(AppFont.inter(18, medium: true))
            .foregroundStyle(color)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(.black, in: Capsule())
            .overlay(Capsule().strokeBorder(color, lineWidth: 1.5))
            .rotationEffect(.degrees(angle))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            PressButton(title: "Busted", detail: "−1", kind: .red) { model.mark(.taboo) }
            PressButton(title: "Skip", detail: model.skipsLeft.map { "\($0) left" }, kind: .grey) { model.mark(.skip) }
                .opacity(model.skipsLeft == 0 ? 0.35 : 1)
                .disabled(model.skipsLeft == 0)
                .animation(.easeOut(duration: 0.15), value: model.skipsLeft)
            PressButton(title: "Got It", detail: "+1", kind: .green) { model.mark(.correct) }
        }
    }

    private var footer: some View {
        HStack {
            Button("Undo") { model.undo() }
                .opacity(model.results.isEmpty ? 0 : 1)
                .disabled(model.results.isEmpty)
            Spacer()
            Button("End Turn") { model.askEndTurn() }
        }
        .font(AppFont.inter(15, medium: true))
        .foregroundStyle(Palette.muted)
        .buttonStyle(.plain)
        .padding(.top, 28).padding(.bottom, 10)
    }
}

struct TimerButton: View {
    @Environment(GameModel.self) private var model

    var body: some View {
        let secs = model.secondsLeft
        let total = Double(model.game?.seconds ?? 60)
        let p = max(0, min(1, model.remaining / total))
        let low = secs <= 10 && !model.paused
        Button { model.togglePause() } label: {
            Text("\(secs)")
                .font(AppFont.inter(28, medium: true)).monospacedDigit()
                .frame(minWidth: 64)
                .padding(.horizontal, 16).padding(.vertical, 4)
                .background(low ? Palette.lowTime : .black, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(4)
                .overlay(ClockRoundedRect(radius: 16).stroke(Color.white.opacity(0.12), lineWidth: 4).padding(2))
                .overlay(ClockRoundedRect(radius: 16).trim(from: 1 - p, to: 1)
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .butt)).padding(2)
                    .animation(.linear(duration: 0.25), value: p))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.paused ? "Resume, \(secs) seconds left" : "Pause, \(secs) seconds left")
    }
}

struct CardFace: View {
    var card: Card?
    var color: Color
    var paused: Bool

    var body: some View {
        let word = card?.word ?? ""
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(spacing: 30) {
            // Shrinks to stay on one line; only very long ones wrap.
            Text(word)
                .font(AppFont.serif(word.count > 22 ? 48 : 67))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .lineLimit(word.count > 22 ? 2 : 1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                ForEach(Array((card?.taboo ?? []).enumerated()), id: \.offset) { i, t in
                    if i > 0 { Rectangle().fill(color.opacity(0.15)).frame(height: 1) }
                    Text(t)
                        .font(AppFont.inter(24))
                        .foregroundStyle(Palette.dim)
                        .minimumScaleFactor(0.6).lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
            }
            // When space is short, the word gives way first.
            .layoutPriority(1)
        }
        .padding(.horizontal, 23).padding(.top, 45).padding(.bottom, 15)
        .opacity(paused ? 0 : 1)
        .overlay {
            if paused {
                VStack(spacing: 6) {
                    Text("Paused").font(AppFont.serif(40))
                    Text("Tap the timer to resume").font(AppFont.inter(15)).foregroundStyle(Palette.muted)
                }
            }
        }
        .background { glow }
        .background(Palette.bg)
        .clipShape(shape)
        .overlay(shape.strokeBorder(color.opacity(0.72)))
    }

    /// A dusty version of the team color behind the word, fading into the card.
    private var glow: some View {
        let c = color.grayed(0.4)
        return Canvas { context, size in
            // A circle stretched to the card's shape.
            context.translateBy(x: size.width / 2, y: size.height * 0.015)
            context.scaleBy(x: size.width * 0.815, y: size.height * 0.545)
            context.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                         with: .radialGradient(Gradient(colors: [c.opacity(0.17), c.opacity(0)]),
                                               center: .zero, startRadius: 0, endRadius: 1))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Fires on touch-down so taps register instantly mid-game.
struct PressButton: View {
    var title: String
    var detail: String? = nil
    var kind: ButtonKind
    var action: () -> Void
    @State private var pressed = false

    var body: some View {
        VStack(spacing: 2) {
            Text(title).font(AppFont.inter(18, medium: true))
            if let detail { Text(detail).font(AppFont.inter(13, medium: true)).opacity(0.8) }
        }
        .frame(maxWidth: .infinity, minHeight: 84)
        .foregroundStyle(fg)
        .background(bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            if kind == .grey { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.controlBorder) }
        }
        .scaleEffect(pressed ? 0.96 : 1)
        .animation(.easeOut(duration: 0.08), value: pressed)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressed { pressed = true; action() }
                }
                .onEnded { _ in pressed = false }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private var fg: Color {
        switch kind {
        case .green: Color(hex: 0x06251a)
        case .red: Color(hex: 0x2e0a06)
        default: Palette.dim
        }
    }
    private var bg: Color {
        switch kind {
        case .green: Palette.good
        case .red: Palette.bad
        default: Palette.surface2
        }
    }
}

// MARK: - Turn summary

struct SummaryView: View {
    @Environment(GameModel.self) private var model

    var body: some View {
        let pts = model.turnPoints
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(model.summaryTitle).font(AppFont.inter(18)).foregroundStyle(Palette.sub)
                Text(fmtPts(pts) + (abs(pts) == 1 ? " point" : " points"))
                    .font(AppFont.serif(64)).padding(.top, 4).padding(.bottom, 16)
                if model.results.isEmpty {
                    Text("No words this turn").foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 20)
                }
                VStack(spacing: 8) {
                    ForEach(model.results) { r in resultRow(r) }
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 20)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Dock { Button("Save Score") { model.confirmScore() }.appButton() }
        }
    }

    private func resultRow(_ r: TurnResult) -> some View {
        let tint: Color? = r.result == .correct ? Palette.good : r.result == .taboo ? Palette.bad : nil
        let badge: Color = tint ?? Palette.muted
        return Button { model.cycleResult(r.id) } label: {
            HStack(spacing: 12) {
                Text(r.card.word).font(AppFont.inter(17, medium: true)).multilineTextAlignment(.leading)
                Spacer()
                // Got it / Busted: a filled pill. Skipped: an outline only.
                Text(r.result.label)
                    .font(AppFont.inter(12, medium: true))
                    .foregroundStyle(tint == nil ? badge : (r.result == .correct ? Color(hex: 0x06251a) : Color(hex: 0x2e0a06)))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(tint ?? .clear, in: Capsule())
                    .overlay(Capsule().strokeBorder(badge))
            }
            .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 13)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Changes the result")
    }
}

// MARK: - Scores

/// Final team scores side by side, in the same spots as during the game.
struct TeamResults: View {
    var teams: [Team]
    var players: [Player]

    var body: some View {
        let top = teams.map(\.score).max() ?? 0
        HStack(spacing: 10) {
            ForEach(teams.indices, id: \.self) { i in
                tile(teams[i], leading: teams[i].score == top)
            }
        }
        // Both tiles are as tall as the team with more players.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Only the leading team gets its color as the outline (both do in a tie).
    private func tile(_ t: Team, leading: Bool) -> some View {
        let color = Palette.teamColors[t.colorIndex]
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 0) {
            fitted(t.name, AppFont.serifItalic(24), minScale: 0.7).foregroundStyle(color)
            fitted("\(t.score)", AppFont.serif(72), minScale: 0.5).monospacedDigit()
            Rectangle().fill(Palette.controlBorder).frame(height: 1)
            VStack(spacing: 8) {
                ForEach(scores(t), id: \.name) { p in
                    HStack(spacing: 8) {
                        Text(p.name).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("\(p.score)").monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(AppFont.inter(15)).foregroundStyle(Palette.sub)
            .padding(.top, 14)
        }
        .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.surface, in: shape)
        .overlay(shape.strokeBorder(leading ? color : Palette.border, lineWidth: leading ? 1.5 : 1))
    }

    /// One line that shrinks to fit but keeps its full-size height, so both tiles stay level.
    private func fitted(_ text: String, _ font: Font, minScale: CGFloat) -> some View {
        Text(" ").font(font).frame(maxWidth: .infinity).accessibilityHidden(true)
            .overlay { Text(text).font(font).lineLimit(1).minimumScaleFactor(minScale) }
    }

    /// The team's players, most points first.
    private func scores(_ t: Team) -> [(name: String, score: Int)] {
        t.members
            .map { n in (name: n, score: players.first { $0.name == n }?.score ?? 0) }
            .sorted { $0.score > $1.score }
    }
}

/// Final scores in Individuals play, most points first.
struct RankedList: View {
    var rows: [RankRow]
    var color: Color

    var body: some View {
        VStack(spacing: 10) {
            ForEach(rows) { r in
                HStack(spacing: 12) {
                    Text("\(r.rank)").foregroundStyle(Palette.muted).frame(width: 22, alignment: .leading)
                    Text(r.name).foregroundStyle(color).lineLimit(1)
                    Spacer()
                    Text("\(r.score)").monospacedDigit()
                }
                .font(AppFont.inter(17, medium: true))
                .padding(.horizontal, 16).padding(.vertical, 15)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(r.isFirst
                              ? AnyShapeStyle(LinearGradient(colors: [color.opacity(0.12), Palette.surface], startPoint: .leading, endPoint: .trailing))
                              : AnyShapeStyle(Palette.surface))
                }
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.border))
            }
        }
    }
}

struct GameOverView: View {
    @Environment(GameModel.self) private var model

    var body: some View {
        let leaders = model.leaders
        let tie = leaders.names.count > 1
        let canGo = model.resultsCanGo
        let g = model.game
        let rounds = g?.round ?? 1
        // Content is centered vertically in the space above the bottom panel (and scrolls if it's taller).
        GeometryReader { geo in
        ScrollView {
            VStack(spacing: 0) {
                Text(tie ? "🤝" : "🏆").font(.system(size: 60)).padding(.bottom, 4)
                Text(tie ? (canGo ? "It's a tie!" : "Tie: \(joinNames(leaders.names))") : "\(leaders.names.first ?? "") wins!")
                    .font(AppFont.serif(40)).multilineTextAlignment(.center)
                Text(tie && canGo
                     ? "\(joinNames(leaders.names)) are tied at \(leaders.score)."
                     : "“\(g?.theme ?? "")” · \(rounds == 1 ? "1 Round" : "\(rounds) Rounds")"
                        + (g?.sdPlayed == true ? " + Sudden Death" : "")
                        + (g?.deck.isEmpty == true ? " · Out of Words" : ""))
                    .font(AppFont.inter(15)).foregroundStyle(Palette.sub).multilineTextAlignment(.center)
                    .padding(.top, 6)
                Group {
                    if let g, g.mode == .teams, let teams = g.teams {
                        TeamResults(teams: teams, players: g.players)
                    } else {
                        RankedList(rows: model.rankedRows, color: model.soloColor)
                    }
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, 20).padding(.vertical, 20)
            .frame(maxWidth: .infinity, minHeight: geo.size.height)
        }
        .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Dock {
                if tie && canGo {
                    Text(model.isTeams
                         ? "Sudden death: each team takes one more turn. Most points wins."
                         : "Sudden death: \(joinNames(leaders.names)) each take one more turn. Most points wins.")
                        .font(AppFont.inter(13)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                    Button("Sudden Death") { model.suddenDeath() }.appButton()
                }
                if canGo {
                    Button("Play Another Round") { model.playAnotherRound() }.appButton(tie ? .light : .primary)
                    Button("Finish Game") { model.finishGame() }.appButton(.light)
                } else {
                    Button("Finish Game") { model.finishGame() }.appButton()
                }
            }
        }
    }
}
