import SwiftUI

struct SetupView: View {
    @Environment(GameModel.self) private var model
    /// What's typed in each "Add name" field: 0 and 1 are the team boxes, 2 is the solo box.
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
                FieldLabel(text: "Turn length").padding(.top, 18).padding(.bottom, 10)
                timePicker

                FieldLabel(text: "Skips per turn").padding(.top, 20).padding(.bottom, 10)
                skipPicker

                if let e = model.setupError { ErrorBox(text: e).padding(.top, 18) }

                // At the end of the page, not pinned to the screen.
                Button("Start game") {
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
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.resumeGame == nil)
        .animation(.snappy, value: nameField == nil)
        .alert("Edit name", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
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

    /// Solo: everyone's chips and the "Add name" field in one box.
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
                      placeholder: "Add name", placeholderColor: light(tint),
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

    /// The team color, lightened, for the "Add name" text.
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

/// The + button's panel: a floating glass card just above the keyboard. Describe a category, pay,
/// and Claude writes 100 cards for it.
struct CategorySheet: View {
    @Environment(GameModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model
        let prompt = model.categoryPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let paid = model.purchases.unused != nil
        ZStack(alignment: .bottom) {
            // Tap outside to close.
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(alignment: .leading, spacing: 0) {
                // Same type and spacing as the Game in progress panel.
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Make your own category!").font(AppFont.serif(24))
                        Text("A word, or describe exactly what you want. You'll get \(DeckService.cardCount) cards.")
                            .font(AppFont.inter(14)).foregroundStyle(Palette.sub)
                    }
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

                TextField("", text: $model.categoryPrompt, axis: .vertical)
                    .focused($focused)
                    .lineLimit(2...5)
                    // Our own hint: the built-in one gets cut to a single line and sits below the cursor.
                    .overlay(alignment: .topLeading) {
                        if model.categoryPrompt.isEmpty {
                            Text("90s movies, or “Pixar characters, easy enough for kids”")
                                .foregroundStyle(Color(.placeholderText))
                                .fixedSize(horizontal: false, vertical: true)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityLabel("Describe your category")
                    .font(AppFont.inter(16))
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.controlBorder))
                    .onChange(of: model.categoryPrompt) { _, v in
                        if v.count > DeckService.maxPrompt { model.categoryPrompt = String(v.prefix(DeckService.maxPrompt)) }
                    }

                if let e = model.categoryError { ErrorBox(text: e).padding(.top, 10) }

                Button {
                    focused = false
                    model.createCategory()
                } label: {
                    if model.categoryBusy {
                        ProgressView().tint(Palette.onAccent)
                    } else {
                        Text(paid ? "Generate (already paid)" : "Generate for \(model.purchases.priceText)")
                    }
                }
                .appButton()
                .disabled(prompt.isEmpty || model.categoryBusy)
                .padding(.top, 12)

                Text(paid ? "Your last one didn't finish, so this one's free."
                          : "One-time purchase per category, through your Apple account.")
                    .font(AppFont.inter(12)).foregroundStyle(Palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
            // Game in progress: 12 for the panel + 8 inside = 20 around the text.
            .padding(20)
            .glassPanel()
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .frame(maxWidth: 520)
        }
        .foregroundStyle(.white)
        .onAppear { focused = true }
    }

    private func close() {
        focused = false
        model.showCategorySheet = false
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
                    Text("Edit team").font(AppFont.serif(24))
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
