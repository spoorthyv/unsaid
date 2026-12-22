import SwiftUI

struct SetupView: View {
    @Environment(GameModel.self) private var model
    /// What's typed in each "Add Name" field: 0 and 1 are the team boxes, 2 is the solo box.
    @State private var drafts = ["", "", ""]
    @State private var nameField: Int?
    @State private var confirmReset = false
    /// A past name being renamed from its long-press menu, the text being typed, and the field to go back to.
    @State private var renaming: String?
    @State private var renameText = ""
    @State private var renameReturnField: Int?

    private var teams: Bool { model.setup.mode == .teams }
    /// Reset shows once there's anything to reset; Shuffle teams needs at least 2 players.
    private var showsTeamActions: Bool { teams && model.teamsChanged }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                modePicker.padding(.top, 16)

                // The Teams/Individuals picker above says what this is, so no header.
                Group { if teams { teamsGrid } else { soloBox } }
                    // One smooth spring for names coming and going, instead of per-call animations.
                    .animation(.spring(duration: 0.35, bounce: 0.12), value: model.setup.players)
                    .animation(.spring(duration: 0.35, bounce: 0.12), value: model.setup.team)
                    .padding(.top, 16)
                if showsTeamActions {
                    HStack {
                        LinkButton(title: "Reset", systemImage: "arrow.counterclockwise", color: Palette.quiet) { confirmReset = true }
                        // On the button itself, so the pop-up's arrow points at Reset.
                        .confirmationDialog("Reset teams?", isPresented: $confirmReset, titleVisibility: .visible) {
                            Button("Reset", role: .destructive) {
                                nameField = nil
                                drafts = ["", "", ""]
                                withAnimation(.spring(duration: 0.35, bounce: 0.12)) { model.resetTeams() }
                            }
                        } message: {
                            Text("Removes every player and sets the team names and colors back to the start.")
                        }
                        Spacer()
                        if model.setup.players.count > 1 {
                            LinkButton(title: "Shuffle", systemImage: "shuffle", color: Palette.quiet) { model.shuffleTeams() }
                        }
                    }
                    // 10 + the buttons' own 6 = 16 under the team boxes.
                    .padding(.top, 10)
                }

                // Every section is 20 apart. Under Reset / Shuffle teams that's 14 + their own 6.
                fieldHead("Category", top: showsTeamActions ? 14 : 20) { EmptyView() }
                themePills

                // 18 + the category row's own 2 = 20.
                FieldLabel(text: "Turn Length").padding(.top, 18).padding(.bottom, 10)
                timePicker

                FieldLabel(text: "Skips per Turn").padding(.top, 20).padding(.bottom, 10)
                skipPicker

                if let e = model.setupError { ErrorBox(text: e).padding(.top, 18) }

                // At the end of the page, not pinned to the screen.
                Button("Start Game") {
                    commitAllDrafts()
                    nameField = nil
                    model.start()
                }
                .appButton()
                .disabled(!model.startReady && !hasDraft)
                .padding(.top, 32)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
            // Tap anywhere that isn't a control to put the keyboard away.
            .contentShape(Rectangle())
            .onTapGesture { if nameField != nil { nameField = nil } }
        }
        .scrollDismissesKeyboard(.immediately)
        .modifier(DismissNameFieldOnDrag(field: $nameField))
        // A saved game floats at the bottom of the screen in a glass panel (hidden while typing names).
        // While typing a name, people you've played with sit just above the keyboard instead.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let f = nameField {
                let names = model.nameSuggestions(typed: drafts[f])
                if !names.isEmpty {
                    suggestionRow(names, field: f)
                        .transition(.opacity)
                }
            } else if let g = model.resumeGame {
                Dock(bordered: true) { resumeRow(g) }
                    // Its edge would show under a floating panel.
                    .opacity(model.showCategorySheet || model.editingTeam != nil ? 0 : 1)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.resumeGame == nil)
        .animation(.snappy, value: nameField == nil)
        .alert("Edit Name", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
                .autocorrectionDisabled()
            Button("Save") {
                if let old = renaming { withAnimation(.snappy) { model.renameKnownName(old, to: renameText) } }
                finishRename()
            }
            Button("Cancel", role: .cancel) { finishRename() }
        }
    }

    /// After the edit prompt closes, put the cursor back in the name field it came from.
    private func finishRename() {
        renaming = nil
        let f = renameReturnField
        renameReturnField = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { nameField = f }
    }

    /// Past players, most-played first. Tapping one adds them, the same as typing it and pressing return.
    private func suggestionRow(_ names: [String], field: Int) -> some View {
        let tint = field < 2 ? model.teamColor(field) : Palette.gold
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { n in
                    Button {
                        drafts[field] = n
                        withAnimation(.spring(duration: 0.35, bounce: 0.12)) { commit(field) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(tint)
                            Text(n).lineLimit(1)
                        }
                        .font(AppFont.inter(15, medium: true))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Palette.surface2, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.controlBorder))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add \(n)")
                    // Long-press: fix the spelling or take them off the list.
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") {
                            renameReturnField = field
                            renameText = n
                            renaming = n
                        }
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            withAnimation(.snappy) { model.forgetName(n) }
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
        }
        .background(Palette.bg.opacity(0.94))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            CardsMark().frame(width: 34, height: 36)
            Text("Unsaid").font(AppFont.serifItalic(40))
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func resumeRow(_ g: Game) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Game In Progress").font(AppFont.serif(22))
                Text("“\(g.theme)” · Round \(g.round)").font(AppFont.inter(14)).foregroundStyle(Palette.sub)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("End") { model.endSaved() }.appButton(.light, small: true)
            Button("Resume") { model.resume() }.appButton(small: true)
        }
        .padding(.leading, 8)
        .padding(.vertical, 8)
    }

    // MARK: Mode

    private var modePicker: some View {
        HStack(spacing: 6) {
            modeButton(.teams, "Teams", "person.2")
            modeButton(.solo, "Individuals", "person")
        }
        .padding(6)
        .background(.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.controlBorder))
    }

    private func modeButton(_ m: Mode, _ title: String, _ icon: String) -> some View {
        let on = model.setup.mode == m
        return Button { withAnimation(.snappy(duration: 0.2)) { model.setMode(m) } } label: {
            Label(title, systemImage: icon)
                .font(AppFont.inter(16, medium: true))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .foregroundStyle(on ? Palette.onAccent : Palette.dim)
                .background(on ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func fieldHead<Trailing: View>(_ title: String, top: CGFloat = 22,
                                           @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .firstTextBaseline) {
            FieldLabel(text: title)
            Spacer()
            trailing()
        }
        // 8 + the category row's own 2 = the 10 under every other label.
        .padding(.top, top).padding(.bottom, 8)
    }

    // MARK: Themes

    private var themePills: some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // General, then the categories you've made (oldest to newest), then + at the end.
                ForEach(model.sortedLibrary) { set in
                    themePill(set).id(set.id)
                }

                Button { model.openCategorySheet() } label: {
                    Image(systemName: "plus").font(.system(size: 17, weight: .bold))
                        .frame(width: 41, height: 41)
                        .background(Palette.surface2, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.border))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New category")
                .id("plus")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 2)
        }
        .padding(.horizontal, -20)
        // When a new category arrives, scroll so it (and + after it) are in view.
        .onChange(of: model.library.count) { old, new in
            if new > old { withAnimation(.snappy) { proxy.scrollTo("plus", anchor: .trailing) } }
        }
        }
    }

    private func themePill(_ set: ThemeSet) -> some View {
        let on = model.isSelected(set)
        let deletable = on && set.theme.normalizedTheme != "general"
        return HStack(spacing: 6) {
            Text(set.theme).lineLimit(1)
            if deletable {
                Button { model.askDelete(set) } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(Color.black.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete saved words for \(set.theme)")
            }
        }
        .font(AppFont.inter(15, medium: true))
        .foregroundStyle(on ? Palette.onAccent : Palette.dim)
        .padding(.leading, 16).padding(.trailing, deletable ? 10 : 16)
        .frame(height: 41)
        .background(on ? Color.white : Palette.surface2, in: Capsule())
        .overlay(Capsule().strokeBorder(on ? .clear : Palette.border))
        .contentShape(Capsule())
        .onTapGesture { model.select(set) }
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Time

    private var timePicker: some View {
        HStack(spacing: 8) {
            ForEach([30, 60, 90, 120], id: \.self) { s in
                optionPill("\(s)s", on: model.setup.seconds == s) { model.setup.seconds = s }
            }
        }
    }

    private var skipPicker: some View {
        HStack(spacing: 8) {
            ForEach([3, 5, 0], id: \.self) { n in
                let value: Int? = n == 0 ? nil : n
                optionPill(n == 0 ? nil : "\(n)", icon: n == 0 ? "infinity" : nil,
                           on: model.setup.skips == value) { model.setup.skips = value }
                    .accessibilityLabel(n == 0 ? "Unlimited skips" : "\(n) skips")
            }
        }
    }

    private func optionPill(_ title: String?, icon: String? = nil, on: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let icon { Image(systemName: icon).font(.system(size: 17, weight: .semibold)) }
                else { Text(title ?? "") }
            }
                .font(AppFont.inter(16, medium: true)).monospacedDigit()
                .frame(minHeight: 20)
                .frame(maxWidth: .infinity).padding(.vertical, 13)
                .foregroundStyle(on ? Palette.onAccent : Palette.dim)
                .background(on ? Color.white : Palette.surface2, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? .clear : Palette.border))
        }
        .buttonStyle(.plain)
    }

    // MARK: Players

    /// Solo: everyone's chips and the "Add Name" field in one box.
    private var soloBox: some View {
        FlowLayout(spacing: 8) {
            ForEach(model.setup.players, id: \.self) { p in
                HStack(spacing: 4) {
                    Text(p).lineLimit(1)
                    removeButton(p, color: Palette.muted)
                }
                .font(AppFont.inter(15, medium: true))
                .padding(.leading, 14).padding(.trailing, 7).padding(.vertical, 7)
                .background(Palette.surface2, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.border))
                .transition(pillTransition)
            }
            addField(2, tint: Palette.gold)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.gold, lineWidth: 1.5))
    }

    private var teamsGrid: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(0..<2, id: \.self) { t in teamBox(t) }
        }
    }

    private func teamBox(_ t: Int) -> some View {
        let color = model.teamColor(t)
        let members = model.teamMembers(t)
        return VStack(alignment: .leading, spacing: 6) {
            // Tap the name to rename the team or change its color in a panel.
            Button {
                nameField = nil
                model.editingTeam = t
            } label: {
                Text(teamName(t))
                    .font(AppFont.serifItalic(24))
                    .foregroundStyle(color)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4).padding(.top, 4).padding(.bottom, 4)
            .accessibilityHint("Changes the team's name and color")
            ForEach(members, id: \.self) { p in
                HStack(spacing: 4) {
                    Text(p).lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { model.moveToOtherTeam(p) }
                        .accessibilityHint("Moves \(p) to the other team")
                    removeButton(p, color: Palette.muted)
                }
                .font(AppFont.inter(15, medium: true))
                .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 7)
                // Same gray pill as Individuals; the box's border carries the team color.
                .background(Palette.surface2, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.border))
                .transition(pillTransition)
            }
            addField(t, tint: color)
        }
        .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(color, lineWidth: 1.5))
    }

    private func removeButton(_ p: String, color: Color) -> some View {
        Button { model.removePlayer(p) } label: {
            Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                .foregroundStyle(color).frame(width: 24, height: 24).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(p)")
    }

    // MARK: - Adding names

    /// The "+ Add name" pill at the end of a box. Return adds the name and stays here for the next one;
    /// return on an empty field closes the keyboard.
    private func addField(_ i: Int, tint: Color) -> some View {
        let on = nameField == i
        return HStack(spacing: 6) {
            Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                .foregroundStyle(light(tint))
            NameField(text: $drafts[i], focused: $nameField, index: i,
                      placeholder: "Add Name", placeholderColor: light(tint),
                      accessibilityLabel: i < 2 ? "Add a player to \(teamName(i))" : "Add a player") {
                commit(i)
            }
            .fixedSize(horizontal: false, vertical: true)   // one line tall, never stretched
        }
        .font(AppFont.inter(15, medium: true))
        .foregroundStyle(.white)
        .padding(.leading, 12).padding(.trailing, 10)
        .frame(minHeight: 38)
        .frame(minWidth: i == 2 ? 130 : nil)
        .background(tint.opacity(on ? 0.14 : 0.06), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(on ? 0.9 : 0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .contentShape(Capsule())
        .onTapGesture { nameField = i }
    }

    /// The team color, lightened, for the "Add Name" text.
    private func light(_ c: Color) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        let k: CGFloat = 0.45   // how far toward white
        return Color(red: r + (1 - r) * k, green: g + (1 - g) * k, blue: b + (1 - b) * k).opacity(0.85)
    }

    private var pillTransition: AnyTransition {
        .asymmetric(insertion: .scale(scale: 0.6, anchor: .leading).combined(with: .opacity),
                    removal: .scale(scale: 0.8).combined(with: .opacity))
    }

    private func teamName(_ t: Int) -> String {
        let n = model.setup.teamNames[t].trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "Team \(t + 1)" : n
    }

    private var hasDraft: Bool { drafts.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }

    private func commit(_ i: Int) {
        let text = drafts[i]
        drafts[i] = ""
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            nameField = nil            // return on an empty field: done
            return
        }
        model.addPlayers(text, team: i < 2 ? i : nil)
        // Next name goes to the smaller team (the other one on a tie). Solo stays put.
        if i < 2 {
            let a = model.teamMembers(0).count, b = model.teamMembers(1).count
            let next = a == b ? 1 - i : (a < b ? 0 : 1)
            nameField = next
        }
    }

    private func commitAllDrafts() {
        for i in drafts.indices where !drafts[i].trimmingCharacters(in: .whitespaces).isEmpty {
            model.addPlayers(drafts[i], team: i < 2 ? i : nil)
            drafts[i] = ""
        }
    }
}

struct ErrorBox: View {
    var text: String
    var body: some View {
        Text(text)
            .font(AppFont.inter(15))
            .foregroundStyle(Color(hex: 0xffb3a9))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Palette.bad.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.bad.opacity(0.28)))
    }
}

/// A ready-made category to try. Picking it fills in the text and turns the panel its color.
struct CategoryIdea: Identifiable {
    var text: String
    /// Index into `Palette.teamColors`.
    var color: Int
    var id: String { text }

    /// Only things Claude can write without knowing the group (so no inside jokes).
    /// The two rows scroll together, so keep them about the same total width.
    static let short: [CategoryIdea] = [
        .init(text: "90s movies", color: 0), .init(text: "Famous dogs", color: 4),
        .init(text: "Karaoke songs", color: 7), .init(text: "Snacks", color: 3),
        .init(text: "Reality TV", color: 1), .init(text: "Dinosaurs", color: 5),
        .init(text: "Summer camp", color: 2), .init(text: "Superheroes", color: 6),
        .init(text: "Board games", color: 0), .init(text: "Pizza toppings", color: 3),
        .init(text: "Breakup songs", color: 1), .init(text: "Yoga poses", color: 4),
        .init(text: "Halloween", color: 7),
    ]
    static let long: [CategoryIdea] = [
        .init(text: "Pixar characters, easy enough for kids", color: 1),
        .init(text: "Things you’d find at Grandma’s house", color: 5),
        .init(text: "Foods you eat with your hands", color: 3),
        .init(text: "Things people say in meetings", color: 7),
        .init(text: "Cartoons from the 2000s", color: 4),
        .init(text: "Famous couples, real and fictional", color: 0),
    ]
}

/// The + button's panel: a floating glass card just above the keyboard. Write a category or tap an
/// idea, pay, and Claude writes 100 cards for it.
struct CategorySheet: View {
    @Environment(GameModel.self) private var model
    @State private var focused = false
    @State private var colorIndex = 0

    private var color: Color { Palette.teamColors[colorIndex] }

    var body: some View {
        let prompt = model.categoryPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let paid = model.purchases.unused != nil
        ZStack(alignment: .bottom) {
            // Tap outside to close.
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                promptField
                    // Wide sides keep long text clear of the close button.
                    .padding(.horizontal, 48)
                    .padding(.top, 50).padding(.bottom, 36)
                    .frame(maxWidth: .infinity)
                    .background {
                        EllipticalGradient(colors: [color.opacity(0.38), color.opacity(0)],
                                           center: .init(x: 0.5, y: 0.1), endRadiusFraction: 0.9)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { focused = true }

                Rectangle().fill(Palette.controlBorder).frame(height: 1)

                // Both rows scroll as one.
                ScrollView(.horizontal) {
                    VStack(alignment: .leading, spacing: 8) {
                        ideaRow(CategoryIdea.short)
                        ideaRow(CategoryIdea.long)
                    }
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .disabled(model.categoryBusy)
                .padding(.vertical, 16)

                VStack(spacing: 8) {
                    if let e = model.categoryError { ErrorBox(text: e) }
                    Button {
                        focused = false
                        model.createCategory()
                    } label: {
                        if model.categoryBusy {
                            ProgressView().tint(Palette.onTeam)
                        } else {
                            Text("Make \(DeckService.cardCount) Cards · \(paid ? "Already Paid" : model.purchases.priceText)")
                        }
                    }
                    .appButton(tint: color)
                    .disabled(prompt.isEmpty || model.categoryBusy)

                    Text(paid ? "Your last one didn't finish, so this one's free."
                              : "One-time purchase. No subscription. Replay it anytime.")
                        .font(AppFont.inter(12)).foregroundStyle(Palette.quiet)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 20).padding(.bottom, 18)
            }
            .overlay(alignment: .topTrailing) { closeButton }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .glassPanel(border: color.opacity(0.6))
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .frame(maxWidth: 520)
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: colorIndex)
        .onAppear {
            // Reopened with an idea still filled in: match its color.
            if let i = (CategoryIdea.short + CategoryIdea.long).first(where: { $0.text == model.categoryPrompt }) { colorIndex = i.color }
            focused = true
        }
    }

    // MARK: Text

    private static let hint = "Write your own!"
    private static let hintSize: CGFloat = 46
    private static let hintWidth: CGFloat = {
        let font = UIFont(name: "InstrumentSerif-Regular", size: hintSize) ?? .systemFont(ofSize: hintSize)
        return ceil((hint as NSString).size(withAttributes: [.font: font]).width) + 4
    }()

    /// The largest the text gets: big for a word or two, smaller as a description grows.
    /// `PromptField` shrinks it further if it still doesn't fit.
    private var textSize: CGFloat {
        switch model.categoryPrompt.count {
        case ...16: Self.hintSize
        case ...60: 36
        case ...120: 28
        default: 20
        }
    }

    private var promptField: some View {
        @Bindable var model = model
        let empty = model.categoryPrompt.isEmpty
        return ZStack {
            if empty {
                Text(Self.hint).font(AppFont.serif(Self.hintSize)).foregroundStyle(color.opacity(0.35))
                    .fixedSize()
                    .accessibilityHidden(true)
            }
            PromptField(text: $model.categoryPrompt, focused: $focused, size: textSize,
                        color: UIColor(color), centered: !empty)
                // While empty, the field is as wide as the hint so the cursor sits at its start.
                .frame(width: empty ? Self.hintWidth : nil)
        }
    }

    // MARK: Pieces

    private func ideaRow(_ ideas: [CategoryIdea]) -> some View {
        HStack(spacing: 8) {
            ForEach(ideas) { idea in
                let c = Palette.teamColors[idea.color]
                let on = model.categoryPrompt == idea.text
                Button {
                    model.categoryPrompt = idea.text
                    colorIndex = idea.color
                } label: {
                    Text(idea.text).font(AppFont.inter(15, medium: true))
                        .foregroundStyle(on ? Palette.onTeam : c)
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .background(on ? c : c.opacity(0.15), in: Capsule())
                        .overlay(Capsule().strokeBorder(c.opacity(on ? 1 : 0.38)))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var closeButton: some View {
        Button { close() } label: {
            Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(color.opacity(0.2), in: Circle())
                // A bigger tap area than the circle.
                .padding(.horizontal, 14).padding(.top, 16).padding(.bottom, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }

    private func close() {
        focused = false
        model.showCategorySheet = false
    }
}

/// The big text on the card. A `UITextView`, because SwiftUI's `TextField` keeps its old color and
/// size while someone is typing. Return closes the keyboard. It never scrolls: long text shrinks to fit.
private struct PromptField: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    var size: CGFloat
    var color: UIColor
    var centered: Bool

    private static let maxHeight: CGFloat = 150

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> FittingTextView {
        let v = FittingTextView()
        v.delegate = context.coordinator
        v.backgroundColor = .clear
        v.returnKeyType = .done
        v.keyboardAppearance = .dark
        v.accessibilityLabel = "Describe your category"
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    func updateUIView(_ v: FittingTextView, context: Context) {
        context.coordinator.parent = self
        // Leave text alone while a keyboard (Japanese, Chinese…) is still composing it.
        if v.markedTextRange == nil {
            if v.text != text { v.text = text }
            let align: NSTextAlignment = centered ? .center : .left
            v.maxSize = size
            v.setNeedsLayout()
            if v.textColor != color { v.textColor = color; v.tintColor = color }
            if v.textAlignment != align { v.textAlignment = align }
        }
        if focused != v.isFirstResponder {
            // Not during the update itself: it changes `focused` through the delegate.
            DispatchQueue.main.async {
                if context.coordinator.parent.focused { v.becomeFirstResponder() } else { v.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: FittingTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        // On a short screen there may be less room than `maxHeight`.
        let room = min(max(proposal.height ?? Self.maxHeight, 56), Self.maxHeight)
        return CGSize(width: width, height: v.fit(width: width, height: room).height)
    }

    /// Uses the largest font, up to `maxSize`, that shows all of its text at once.
    final class FittingTextView: UITextView {
        var maxSize: CGFloat = 46
        /// Measures without disturbing the view someone is typing in.
        private let ruler = UITextView()

        init() {
            super.init(frame: .zero, textContainer: nil)
            for v in [self, ruler] {
                v.isScrollEnabled = false
                v.textContainerInset = .zero
                v.textContainer.lineFragmentPadding = 0
            }
        }
        required init?(coder: NSCoder) { fatalError() }

        private static func font(_ size: CGFloat) -> UIFont {
            UIFont(name: "InstrumentSerif-Regular", size: size) ?? .systemFont(ofSize: size)
        }

        func fit(width: CGFloat, height: CGFloat) -> (size: CGFloat, height: CGFloat) {
            ruler.text = text.isEmpty ? " " : text
            func measure(_ size: CGFloat) -> CGFloat {
                ruler.font = Self.font(size)
                return ceil(ruler.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
            }
            let full = measure(maxSize)
            if full <= height + 0.5 { return (maxSize, full) }
            // Half-point steps between 6 and the largest size.
            var low = 12, high = Int(maxSize * 2)
            while high - low > 1 {
                let mid = (low + high) / 2
                if measure(CGFloat(mid) / 2) <= height + 0.5 { low = mid } else { high = mid }
            }
            let size = CGFloat(low) / 2
            return (size, min(measure(size), height))
        }

        override func layoutSubviews() {
            if bounds.width > 0, markedTextRange == nil {
                let f = Self.font(fit(width: bounds.width, height: bounds.height).size)
                if font != f { font = f }
            }
            super.layoutSubviews()
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: PromptField
        init(_ parent: PromptField) { self.parent = parent }

        func textViewDidBeginEditing(_ v: UITextView) { parent.focused = true }
        func textViewDidEndEditing(_ v: UITextView) { parent.focused = false }

        func textView(_ v: UITextView, shouldChangeTextIn range: NSRange, replacementText new: String) -> Bool {
            if new == "\n" { v.resignFirstResponder(); return false }
            return true
        }

        func textViewDidChange(_ v: UITextView) {
            guard v.markedTextRange == nil else { return }
            // Pasted text: one line, within the limit.
            let clean = String(v.text.replacingOccurrences(of: "\n", with: " ").prefix(DeckService.maxPrompt))
            if clean != v.text { v.text = clean }
            parent.text = clean
        }
    }
}

/// Tap a team's name: a floating glass panel above the keyboard to rename it and pick its color.
struct TeamSheet: View {
    @Environment(GameModel.self) private var model
    let team: Int
    @FocusState private var focused: Bool

    var body: some View {
        let color = model.teamColor(team)
        let other = model.teamColorIndex(1 - team)
        ZStack(alignment: .bottom) {
            // Tap outside to close.
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(alignment: .leading, spacing: 0) {
                // Same type and spacing as the category panel.
                HStack(alignment: .center) {
                    Text("Edit Team").font(AppFont.serif(24))
                    Spacer(minLength: 10)
                    Button { close() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Palette.dim)
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                .padding(.bottom, 14)

                TextField("Team \(team + 1)", text: Binding(
                    get: { model.setup.teamNames[team] },
                    set: { model.setup.teamNames[team] = String($0.prefix(20)) }))
                    .focused($focused)
                    .font(AppFont.serifItalic(26))
                    .foregroundStyle(color)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { close() }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color.opacity(0.6), lineWidth: 1.5))

                FieldLabel(text: "Color").padding(.top, 18).padding(.bottom, 10)
                HStack(spacing: 0) {
                    ForEach(Palette.teamColorOrder, id: \.self) { i in
                        swatch(i, on: i == model.teamColorIndex(team), taken: i == other)
                        if i != Palette.teamColorOrder.last { Spacer(minLength: 4) }
                    }
                }

                Button("Done") { close() }
                    .appButton()
                    .padding(.top, 18)
            }
            .padding(20)
            .glassPanel()
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .frame(maxWidth: 520)
        }
        .foregroundStyle(.white)
        .onAppear { focused = true }
    }

    private func swatch(_ i: Int, on: Bool, taken: Bool) -> some View {
        Button {
            // Not .disabled: that would dim the other team's color, which should show in full.
            guard !taken else { return }
            withAnimation(.snappy(duration: 0.2)) { model.setTeamColor(team, i) }
        } label: {
            Circle().fill(Palette.teamColors[i])
                .frame(width: 32, height: 32)
                .overlay {
                    if on {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.onTeam)
                    } else if taken {
                        // The other team's color: still shown in full, crossed out.
                        Rectangle().fill(Palette.onTeam)
                            .frame(width: 2.5, height: 40)
                            .rotationEffect(.degrees(45))
                    }
                }
                .clipShape(Circle())
                // A white ring around the chosen color.
                .padding(3)
                .overlay(Circle().strokeBorder(on ? Color.white : .clear, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(taken ? "\(Palette.teamColorNames[i]), taken by the other team" : Palette.teamColorNames[i])
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func close() {
        focused = false
        model.editingTeam = nil
    }
}

/// Closes the name keyboard the moment the page is dragged.
private struct DismissNameFieldOnDrag: ViewModifier {
    @Binding var field: Int?
    func body(content: Content) -> some View {
        // A pull down at the very top only bounces the page, which doesn't count as a scroll,
        // so also watch the finger itself.
        let pulled = content.simultaneousGesture(
            DragGesture(minimumDistance: 12).onChanged { v in
                if v.translation.height > 12, abs(v.translation.width) < v.translation.height, field != nil {
                    field = nil
                }
            }
        )
        if #available(iOS 18, *) {
            pulled.onScrollPhaseChange { _, phase in
                if phase == .interacting, field != nil { field = nil }
            }
        } else {
            pulled
        }
    }
}

/// The app icon's two overlapping cards, as a simple outline.
private struct CardsMark: View {
    var body: some View {
        let card = RoundedRectangle(cornerRadius: 5, style: .continuous)
        ZStack {
            // Back card, tilted right; the front card cuts it away where they overlap.
            ZStack {
                card.strokeBorder(.white.opacity(0.5), lineWidth: 1.9)
                    .frame(width: 21.5, height: 28.5).rotationEffect(.degrees(10)).offset(x: 5.5, y: 2)
                card.fill(.black).frame(width: 21.5, height: 28.5).rotationEffect(.degrees(-6)).offset(x: -3.5, y: -1)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            card.strokeBorder(.white, lineWidth: 1.9)
                .frame(width: 21.5, height: 28.5).rotationEffect(.degrees(-6)).offset(x: -3.5, y: -1)
        }
        .accessibilityHidden(true)
    }
}
