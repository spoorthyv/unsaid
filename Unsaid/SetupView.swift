import SwiftUI

struct SetupView: View {
    @Environment(GameModel.self) private var model
    /// What's typed in each box's new pill: 0 and 1 are the team boxes, 2 is the solo box.
    @State private var drafts = ["", "", ""]
    /// How many times each box's new pill has turned into a player (see `NewPill`).
    @State private var added = [0, 0, 0]
    /// Which name field has the cursor: a box's new pill (0 to 2), or a player's (see `pillField`).
    @State private var nameField: Int?
    /// The player whose name is being edited in their pill, and the text so far.
    @State private var editing: String?
    @State private var editText = ""
    @State private var confirmReset = false
    /// A past name being renamed from its long-press menu, and the text being typed.
    @State private var renaming: String?
    @State private var renameText = ""
    /// The team someone was just moved to. Its box is drawn on top, so the name slides over the other one.
    @State private var movedTo = 0
    /// Who was just moved or renamed. They show up solid instead of fading in like a new name.
    @State private var movedName: String?
    /// How much of the page is visible at once, above the home bar and any saved game.
    @State private var pageHeight: CGFloat = 0
    @Namespace private var namePills
    /// The gap between the Teams/Individuals picker's edge and its white part.
    private static let pickerInset: CGFloat = 6

    private var teams: Bool { model.setup.mode == .teams }
    /// Reset shows once there's anything to reset; Shuffle teams needs at least 2 players.
    private var showsTeamActions: Bool { teams && model.teamsChanged }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                modePicker.padding(.top, 18)

                // The Teams/Individuals picker above says what this is, so no header.
                Group { if teams { teamsGrid } else { soloBox } }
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
                            Text("Removes every player and resets the team names.")
                        }
                        Spacer()
                        if model.setup.players.count > 1 {
                            LinkButton(title: "Shuffle", systemImage: "shuffle", iconEdge: .trailing, color: Palette.quiet) {
                                saveEdit()
                                leaveField()
                                model.shuffleTeams()
                            }
                        }
                    }
                    // In line with the white part of the Teams/Individuals picker.
                    .padding(.horizontal, Self.pickerInset)
                    // 6 + the buttons' own 6 = 12 under the team boxes.
                    .padding(.top, 6)
                }

                // Every section is 22 apart, counting Reset / Shuffle as part of the teams.
                fieldHead("Category") { EmptyView() }
                themePills

                // 20 + the category row's own 2 = 22.
                FieldLabel(text: "Turn Length").padding(.top, 20).padding(.bottom, 10)
                timePicker

                FieldLabel(text: "Skips per Turn").padding(.top, 22).padding(.bottom, 10)
                skipPicker

                if let e = model.setupError { ErrorBox(text: e).padding(.top, 18) }

                // At the end of the page, not pinned to the screen.
                Button("Start Game") {
                    saveEdit()
                    commitAllDrafts()
                    nameField = nil
                    model.start()
                }
                .appButton()
                .disabled(!model.startReady && !hasDraft)
                .padding(.top, 32)
            }
            // One smooth spring for names coming and going. On the whole page, so everything under the
            // boxes moves along with them.
            .animation(.spring(duration: 0.35, bounce: 0.12), value: model.setup.players)
            .animation(.spring(duration: 0.35, bounce: 0.12), value: model.setup.team)
            .animation(.spring(duration: 0.35, bounce: 0.12), value: newPill)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
            // At least a full screen, so tapping the empty part under the button counts too.
            .frame(minHeight: pageHeight, alignment: .top)
            // Tap anywhere that isn't a control to put the keyboard away.
            .contentShape(Rectangle())
            .onTapGesture { if nameField != nil { leaveField() } }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageHeight = $0 }
        .scrollDismissesKeyboard(.immediately)
        .modifier(DismissNameFieldOnDrag(field: $nameField))
        // A saved game floats at the bottom of the screen in a glass panel (hidden while typing names).
        // While typing a name, people you've played with sit just above the keyboard instead.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let f = nameField {
                // Not while editing a pill: past names are only for adding someone.
                if drafts.indices.contains(f) {
                    let names = model.nameSuggestions(typed: drafts[f])
                    if !names.isEmpty {
                        suggestionRow(names, field: f)
                            .transition(.opacity)
                    }
                }
            } else if let g = model.resumeGame {
                Dock(bordered: true) { resumeRow(g) }
                    // Fades the page out behind the panel's bottom edge, so nothing peeks out in the
                    // thin strip below it.
                    .background(alignment: .bottom) {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [Palette.bg.opacity(0), Palette.bg], startPoint: .top, endPoint: .bottom)
                                .frame(height: 24)
                            Palette.bg.frame(height: 60)
                        }
                        .offset(y: 60)
                        .allowsHitTesting(false)
                    }
                    // Its edge would show under a floating panel.
                    .opacity(model.showCategorySheet || model.editingTeam != nil || renaming != nil ? 0 : 1)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.resumeGame == nil)
        .animation(.snappy, value: nameField == nil)
        // Leaving a pill any way at all (check, tapping away, scrolling, another field) saves it.
        .onChange(of: nameField) { old, now in
            if let p = editing, now != pillField(p) { saveEdit() }
            if let old, old != now, drafts.indices.contains(old) { commitDraft(old) }
        }
        .alert("Edit Name", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
            Button("Save") {
                if let old = renaming {
                    withAnimation(.snappy) { model.renameKnownName(old, to: renameText) }
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    /// Past players, most-played first. Tapping one adds them, the same as typing it and pressing return.
    private func suggestionRow(_ names: [String], field: Int) -> some View {
        let tint = field < 2 ? model.teamColor(field) : model.soloColor
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { n in
                    // Long-press: fix the spelling or take them off the list. A Menu rather than a
                    // contextMenu, which would put the keyboard away while it's open.
                    Menu {
                        // The open menu covers the pill, so it says whose it is.
                        Section(n) {
                            Button("Edit", systemImage: "pencil") {
                                renameText = n
                                renaming = n
                            }
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                withAnimation(.snappy) { model.forgetName(n) }
                            }
                            // The app's white tint would leave the icon white next to the red text.
                            .tint(.red)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(tint)
                            Text(n).lineLimit(1)
                        }
                        .font(AppFont.inter(15, medium: true))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Palette.surface2, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.controlBorder))
                    } primaryAction: {
                        withAnimation(.spring(duration: 0.35, bounce: 0.12)) { commit(field, adding: n) }
                    }
                    .menuOrder(.fixed)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add \(n)")
                }
            }
            // Lines up with the keyboard's keys rather than the page.
            .padding(.horizontal, 7).padding(.top, 10)
        }
        // This gap has to be outside the scroll view: menus in one that touches the keyboard are
        // missing from what VoiceOver sees.
        .padding(.bottom, 10)
        // The page fades out behind the pills. It starts a little above them, is solid by their top edge, and
        // runs on below so it also fills in around the keyboard's rounded corners.
        .background {
            LinearGradient(stops: [.init(color: Palette.bg.opacity(0), location: 0),
                                   .init(color: Palette.bg.opacity(0.6), location: 0.14),
                                   .init(color: Palette.bg, location: 0.26)],
                           startPoint: .top, endPoint: .bottom)
                .padding(.top, -14)
                .padding(.bottom, -30)
                .allowsHitTesting(false)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            CardsMark().frame(width: 34, height: 36)
            Text("Unsaid").font(AppFont.serifItalic(40))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .padding(.top, 16)
        // Up past the page's own 12, so the dots sit right under the status bar.
        .overlay(alignment: .topTrailing) { moreMenu.offset(y: -12) }
    }

    /// Things you rarely need, out of the way in the top corner.
    private var moreMenu: some View {
        Menu {
            Link(destination: AppLinks.support) { Label("Report a Problem", systemImage: "exclamationmark.bubble") }
            Link(destination: AppLinks.privacy) { Label("Privacy Policy", systemImage: "hand.raised") }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.quiet)
                .padding(.top, 8)
                .frame(width: 44, height: 44, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("More")
        .padding(.trailing, Self.pickerInset)
    }

    private func resumeRow(_ g: Game) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Game In Progress").font(AppFont.inter(17, medium: true))
                // A long category name is cut short before the round and turn are.
                HStack(spacing: 0) {
                    Text(g.theme)
                    Text(" · \(g.shortProgress)").monospacedDigit().fixedSize()
                }
                .font(AppFont.inter(14)).foregroundStyle(Palette.sub)
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(g.theme), \(g.spokenProgress)")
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
        .padding(Self.pickerInset)
        .colorGlass(cornerRadius: 16, colors: model.glowColors)
    }

    private func modeButton(_ m: Mode, _ title: String, _ icon: String) -> some View {
        let on = model.setup.mode == m
        return Button {
            nameField = nil   // puts away the keyboard and the row of past names
            withAnimation(.snappy(duration: 0.2)) { model.setMode(m) }
        } label: {
            Label(title, systemImage: on ? icon + ".fill" : icon)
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

                Button {
                    nameField = nil   // the panel takes over the keyboard
                    model.openCategorySheet()
                } label: {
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

    /// The box whose new pill is open, if one is.
    private var newPill: Int? { nameField.flatMap { drafts.indices.contains($0) ? $0 : nil } }

    /// Solo: everyone's pills, with "Add Player" along the bottom.
    private var soloBox: some View {
        playerBox(2, tint: model.soloColor, showsNames: !model.setup.players.isEmpty || newPill == 2) {
            FlowLayout(spacing: 8) {
                ForEach(model.setup.players, id: \.self) { p in
                    HStack(spacing: 4) {
                        nameButton(p, tint: model.soloColor)
                        removeButton(p, tint: model.soloColor)
                    }
                    .padding(.leading, 12).padding(.trailing, 7)
                    .modifier(NamePill(tint: model.soloColor, editing: editing == p))
                    .transition(.asymmetric(insertion: movedName == p ? .identity : pillTransition,
                                            removal: pillTransition))
                }
                if newPill == 2 {
                    HStack(spacing: 4) {
                        newNameField(2, tint: model.soloColor)
                        discardButton(2, tint: model.soloColor)
                    }
                    .padding(.leading, 12).padding(.trailing, 7)
                    .modifier(NamePill(tint: model.soloColor, editing: true))
                    .modifier(NewPill(added: added[2], wait: 0.17))   // until it has slid past the name
                    .transition(pillTransition)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var teamsGrid: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(0..<2, id: \.self) { t in teamBox(t).zIndex(movedTo == t ? 1 : 0) }
        }
    }

    private func teamBox(_ t: Int) -> some View {
        let color = model.teamColor(t)
        return playerBox(t, tint: color) {
            VStack(spacing: 0) {   // each pill brings its own gap, so the hidden new one can have none
                // Tap the name to rename the team or change its color in a panel.
                Button {
                    leaveField()
                    model.editingTeam = t
                } label: {
                    Text(teamName(t))
                        .font(AppFont.serifItalic(28))
                        .foregroundStyle(color)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .padding(.horizontal, 2).padding(.top, 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Changes the team's name and color")
                ForEach(model.teamMembers(t), id: \.self) { p in
                    teamPill(p, team: t, tint: color)
                        .matchedGeometryEffect(id: p, in: namePills)
                        .padding(.top, 6)
                        .transition(.asymmetric(insertion: movedName == p ? .identity : pillTransition,
                                                removal: pillTransition))
                }
                newTeamPill(t, tint: color)
            }
            .padding(.horizontal, 8).padding(.bottom, 8)
        }
    }

    /// Three buttons in one: X removes them, the name edits it, and the arrow on the side facing the
    /// other team moves them there.
    private func teamPill(_ p: String, team t: Int, tint: Color) -> some View {
        let swap = pillIcon(t == 0 ? "arrow.right" : "arrow.left", tint: tint,
                            label: "Move \(p) to \(teamName(1 - t))") { move(p, to: 1 - t) }
        return HStack(spacing: 5) {
            if t == 0 { removeButton(p, tint: tint) } else { swap }
            nameButton(p, tint: tint, fills: true)
            if t == 0 { swap } else { removeButton(p, tint: tint) }
        }
        .padding(.horizontal, 6)
        .modifier(NamePill(tint: tint, editing: editing == p))
    }

    /// The blank pill "Add Player" opens, laid out like the others. It's always there, folded away when it
    /// isn't in use, so the keyboard can pass straight from one team's to the other's.
    private func newTeamPill(_ t: Int, tint: Color) -> some View {
        let on = nameField == t
        return HStack(spacing: 5) {
            if t == 0 { discardButton(t, tint: tint) } else { Color.clear.frame(width: 24, height: 24) }
            newNameField(t, tint: tint).frame(maxWidth: .infinity)
            if t == 0 { Color.clear.frame(width: 24, height: 24) } else { discardButton(t, tint: tint) }
        }
        .padding(.horizontal, 6)
        .modifier(NamePill(tint: tint, editing: true))
        // The bar slides down off it, at full size.
        .padding(.top, 6)
        .frame(height: on ? 44 : 0, alignment: .top)
        .mask { Rectangle().padding(.bottom, -8) }   // shows down to the bar, past the 8 above it
        .opacity(on ? 1 : 0)
        .modifier(NewPill(added: added[t]))
        .allowsHitTesting(on)
        .accessibilityHidden(!on)
    }

    /// Where a new name is typed. Return adds it and opens another; return on an empty one closes the keyboard.
    private func newNameField(_ i: Int, tint: Color) -> some View {
        NameField(text: $drafts[i], focused: $nameField, index: i,
                  placeholder: "Name", placeholderColor: light(tint).opacity(0.5),
                  accessibilityLabel: draftTaken(i) ? "Name, already taken" : "New player's name",
                  textColor: draftTaken(i) ? Palette.bad : .white,
                  yields: renaming != nil) { typed in
            drafts[i] = typed
            if draftTaken(i) { Haptics.taboo() } else { commit(i, adding: typed) }
        }
        .frame(height: 38)
    }

    /// Closes a new pill without adding anyone.
    private func discardButton(_ i: Int, tint: Color) -> some View {
        pillIcon("xmark", tint: tint, label: "Cancel") {
            drafts[i] = ""
            nameField = nil
        }
    }

    /// The name in a pill. Tapping it turns it into a text field right there.
    @ViewBuilder private func nameButton(_ p: String, tint: Color, fills: Bool = false) -> some View {
        if editing == p {
            NameField(text: $editText, focused: $nameField, index: pillField(p),
                      placeholder: p, placeholderColor: light(tint).opacity(0.5),
                      accessibilityLabel: nameTaken ? "Name, already taken" : "Name",
                      textColor: nameTaken ? Palette.bad : .white) { typed in
                editText = typed
                if nameTaken { Haptics.taboo() } else { nameField = nil }   // the check: done
            }
            .frame(maxWidth: fills ? .infinity : nil)
            .frame(height: 38)
        } else {
            Button { edit(p) } label: {
                Text(p).lineLimit(1).minimumScaleFactor(0.75).truncationMode(.tail)
                    .frame(maxWidth: fills ? .infinity : nil)
                    .frame(height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edits the name")
        }
    }

    /// A pill's number for `nameField`. The new pills have the low ones.
    private func pillField(_ p: String) -> Int { 10 + (model.setup.players.firstIndex(of: p) ?? 0) }

    /// Two players can't share a name, so one that's in use turns red and isn't saved.
    private var nameTaken: Bool {
        guard let editing, let other = model.player(named: editText) else { return false }
        return other != editing
    }

    private func edit(_ p: String) {
        saveEdit()   // going straight from one pill to another
        editText = p
        editing = p
        nameField = pillField(p)
    }

    /// Keeps the new name. An empty or taken one goes back to what it was.
    private func saveEdit() {
        guard let old = editing else { return }
        if !nameTaken, !editText.collapsedWhitespace.isEmpty {
            movedName = editText.collapsedWhitespace   // swap the name in place
            model.renamePlayer(old, to: editText)
        }
        editing = nil
    }

    /// Ends any pill edit before someone is moved or removed. Returns the name `p` goes by afterward.
    private func finishEditing(_ p: String) -> String {
        guard let old = editing else { return p }
        let i = model.setup.players.firstIndex(of: old)
        saveEdit()
        nameField = nil
        return old == p ? i.map { model.setup.players[$0] } ?? p : p
    }

    private func move(_ p: String, to t: Int) {
        let p = finishEditing(p)
        movedTo = t
        movedName = p
        model.moveToOtherTeam(p)
    }

    /// The glass box around a team's names (or everyone's), with "Add Player" as its bottom edge.
    private func playerBox<Names: View>(_ i: Int, tint: Color, showsNames: Bool = true,
                                        @ViewBuilder names: () -> Names) -> some View {
        VStack(spacing: 0) {
            if showsNames {
                names()
                Rectangle().fill(tint.opacity(0.22)).frame(height: 1)
            }
            addButton(i, tint: tint, roundsTop: !showsNames)
        }
        .padding(1)   // the border
        .colorGlass(cornerRadius: 22, colors: [tint], wash: 0.03)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(tint.opacity(0.5)))
    }

    private func removeButton(_ p: String, tint: Color) -> some View {
        pillIcon("xmark", tint: tint, label: "Remove \(p)") { model.removePlayer(finishEditing(p)) }
    }

    /// An icon at the end of a name pill, in a softer version of the "Add Player" color.
    private func pillIcon(_ icon: String, tint: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold))
                .foregroundStyle(light(tint).opacity(0.8)).frame(width: 24, height: 24)
                .contentShape(Rectangle().inset(by: -6))   // easier to hit than it looks
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Adding names

    /// The "+ Add Player" bar along the bottom of a box. It opens a blank pill to type a name in.
    private func addButton(_ i: Int, tint: Color, roundsTop: Bool) -> some View {
        let top: CGFloat = roundsTop ? 21 : 0
        return Button {
            // Already typing someone: keep them, and open another here.
            commitAllDrafts()
            nameField = i
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                Text("Add Player").font(AppFont.inter(15, medium: true)).lineLimit(1)
            }
            .foregroundStyle(light(tint).opacity(0.95))
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(tint.opacity(0.2),
                        in: UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: 21, bottomTrailingRadius: 21,
                                                   topTrailingRadius: top, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Moves as one piece with the box. Without this, the button's own let-go fade also sets the pace of its
        // move, and it trails behind the border.
        .geometryGroup()
        .accessibilityLabel(i < 2 ? "Add a player to \(teamName(i))" : "Add a player")
    }

    /// The team color, lightened, for the "Add Player" text and the icons in the pills.
    private func light(_ c: Color) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        let k: CGFloat = 0.45   // how far toward white
        return Color(red: r + (1 - r) * k, green: g + (1 - g) * k, blue: b + (1 - b) * k)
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

    /// Someone already playing can't be added again, so their name turns red.
    private func draftTaken(_ i: Int) -> Bool { model.player(named: drafts[i]) != nil }

    /// Adds what was typed in a new pill, or a past name that was tapped above the keyboard, then opens the next.
    private func commit(_ i: Int, adding text: String) {
        drafts[i] = ""
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            nameField = nil            // return on an empty field: done
            return
        }
        add(text, to: i)
        // Next name goes to the smaller team (the other one on a tie). Solo stays put.
        var next = i
        if i < 2 {
            let a = model.teamMembers(0).count, b = model.teamMembers(1).count
            next = a == b ? 1 - i : (a < b ? 0 : 1)
        }
        nameField = next
        NameField.handOver(from: i, to: next)
    }

    private func add(_ text: String, to i: Int) {
        movedName = text.collapsedWhitespace   // the typed pill turns into theirs, in place
        added[i] += 1
        model.addPlayers(text, team: i < 2 ? i : nil)
    }

    /// Leaving a new pill keeps the name in it. A blank or taken one just goes away.
    private func commitDraft(_ i: Int) {
        let text = drafts[i]
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        drafts[i] = ""
        add(text, to: i)
        NameField.handOver(from: i, to: i)
    }

    private func commitAllDrafts() { drafts.indices.forEach(commitDraft) }

    /// Puts the keyboard away, keeping any name being typed.
    private func leaveField() {
        commitAllDrafts()
        nameField = nil
    }
}

/// When the pill being typed in turns into a player, theirs takes its exact place. So the blank one skips to
/// its next spot (or away) instead of sliding there over the name, and fades back in.
private struct NewPill: ViewModifier {
    var added: Int
    var wait = 0.08
    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 1.0, trigger: added) { view, opacity in
                view.opacity(opacity)
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(0, duration: wait)
                CubicKeyframe(1, duration: 0.25)
            }
            .transaction(value: added) { $0.animation = nil }
    }
}

/// A name's background in the player boxes: gray, leaning slightly toward the team's color.
private struct NamePill: ViewModifier {
    var tint: Color
    var editing = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .font(AppFont.inter(15, medium: true))
            .frame(height: 38)
            .background(tint.opacity(editing ? 0.22 : 0.07), in: shape)
            .background(.white.opacity(0.06), in: shape)
            .overlay(shape.strokeBorder(tint.opacity(editing ? 0.8 : 0)))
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
        .init(text: "Reality TV", color: 1), .init(text: "Dinosaurs", color: 8),
        .init(text: "Summer camp", color: 2), .init(text: "Superheroes", color: 6),
        .init(text: "Board games", color: 0), .init(text: "Pizza toppings", color: 3),
        .init(text: "Breakup songs", color: 5), .init(text: "Yoga poses", color: 4),
        .init(text: "Halloween", color: 7),
    ]
    static let long: [CategoryIdea] = [
        .init(text: "Cartoon characters, easy enough for kids", color: 1),
        .init(text: "Things you’d find at Grandma’s house", color: 8),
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
        @Bindable var model = model
        let prompt = model.categoryPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let paid = model.purchases.unused != nil
        // From restoring back to a new category. Not mid-check, when there's an answer on its way.
        let canGoBack = model.restore != nil && model.restore != .checking
        // Restoring is roomier, since its text sits between two buttons.
        ColorCard(color: color, titleTop: model.restore == nil ? 52 : 64, titleBottom: model.restore == nil ? 34 : 42,
                  onBack: canGoBack ? { model.restore = nil; focused = true } : nil, onClose: close) {
            if let step = model.restore {
                RestoreTitle(step: step, color: color)
            } else {
                CardText(text: $model.categoryPrompt, focused: $focused, hint: "Write your own!", size: textSize,
                         color: color, limit: DeckService.maxPrompt, label: "Describe your category")
            }
        } content: {
            if let step = model.restore {
                RestoreControls(step: step, color: color, onDone: close)
            } else {
                newCategory(prompt: prompt, paid: paid)
            }
        }
        .animation(.easeOut(duration: 0.2), value: colorIndex)
        .animation(.snappy, value: model.restore)
        .onAppear {
            // Reopened with an idea still filled in: match its color.
            if let i = (CategoryIdea.short + CategoryIdea.long).first(where: { $0.text == model.categoryPrompt }) { colorIndex = i.color }
            focused = model.restore == nil
        }
    }

    @ViewBuilder private func newCategory(prompt: String, paid: Bool) -> some View {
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

            // All on one line, so keep it short.
            HStack(spacing: 3) {
                Text(paid ? "Your last one didn’t finish" : "1-time purchase · Replay anytime")
                    .foregroundStyle(Palette.quiet)
                if Purchases.canRestore {
                    Text("·").foregroundStyle(Palette.quiet).accessibilityHidden(true)
                    Button {
                        focused = false
                        model.restorePurchases()
                    } label: {
                        Text("Restore Purchases").font(AppFont.inter(12, medium: true)).foregroundStyle(color)
                            .contentShape(Rectangle().inset(by: -10))   // easier to hit than it looks
                    }
                    .buttonStyle(.plain)
                    .disabled(model.categoryBusy)
                }
            }
            .font(AppFont.inter(12))
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.top, 2)
        }
        .padding(.horizontal, 20).padding(.bottom, 18)
    }

    // MARK: Text

    /// The largest the text gets: big for a word or two, smaller as a description grows.
    /// `PromptField` shrinks it further if it still doesn't fit.
    private var textSize: CGFloat {
        switch model.categoryPrompt.count {
        case ...16: 46
        case ...60: 36
        case ...120: 28
        default: 20
        }
    }

    // MARK: Pieces

    private func ideaRow(_ ideas: [CategoryIdea]) -> some View {
        HStack(spacing: 8) {
            ForEach(ideas) { idea in
                let c = Palette.teamColors[idea.color]
                let on = model.categoryPrompt == idea.text
                Button {
                    // Tapping the picked idea again clears the text but keeps its color.
                    model.categoryPrompt = on ? "" : idea.text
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

    private func close() {
        focused = false
        model.showCategorySheet = false
    }
}

/// Restore Purchases, in the category panel: what's happening, in the same big text as a category.
private struct RestoreTitle: View {
    var step: RestoreStep
    var color: Color

    var body: some View {
        Text(title)
            .font(AppFont.serif(40))
            .foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 56)
            .accessibilityAddTraits(.isHeader)
    }

    private var title: String {
        switch step {
        case .checking: "One moment…"
        case .restored: "Welcome back!"
        case .allHere: "You’re all set!"
        case .notFound(let signedIn): signedIn ? "Nothing to restore" : "Bought one before?"
        case .lost: "Cards not found"
        case .failed: "That didn’t work"
        }
    }
}

/// The lower half of the panel while restoring: a line about what happened, then what to do next.
private struct RestoreControls: View {
    @Environment(GameModel.self) private var model
    @Environment(\.openURL) private var openURL
    var step: RestoreStep
    var color: Color
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            if case .restored(let names) = step { pills(names) }
            Text(detail)
                .font(AppFont.inter(15)).foregroundStyle(Palette.sub)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)

            Button(action: act) {
                if step == .checking { ProgressView().tint(Palette.onTeam) } else { Text(actionTitle) }
            }
            .appButton(tint: color)
            .disabled(step == .checking)
            .accessibilityLabel(step == .checking ? "Checking" : actionTitle)
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 20)
    }

    private var detail: String {
        switch step {
        case .checking: "Looking for categories you’ve bought."
        case .restored(let names): names.count == 1 ? "It’s back on your home page." : "They’re back on your home page."
        case .allHere(let n): n == 1 ? "Your category is already on this iPhone." : "Your \(n) categories are already on this iPhone."
        case .notFound(false): "We don’t see any purchases yet. Sign in with the Apple Account you bought with."
        case .notFound(true): "This Apple Account hasn’t bought any categories. If you used a different one, switch to it in the App Store, then try again."
        case .lost: "You did buy a category, but its cards are missing. Let us know and we’ll sort it out."
        case .failed(let why, _): why
        }
    }

    private var actionTitle: String {
        switch step {
        case .checking, .restored, .allHere: "Done"
        case .notFound(let signedIn): signedIn ? "Try Again" : "Sign In to Apple"
        case .lost: "Report a Problem"
        case .failed: "Try Again"
        }
    }

    private func act() {
        switch step {
        case .checking: break
        case .restored, .allHere: onDone()
        case .notFound: model.restorePurchases(signIn: true)
        case .lost: openURL(AppLinks.support)
        case .failed(_, let signIn): model.restorePurchases(signIn: signIn)
        }
    }

    /// The categories that came back, in the panel's color. Lots of them scroll sideways.
    private func pills(_ names: [String]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { n in
                    Text(n).font(AppFont.inter(15, medium: true)).lineLimit(1)
                        .foregroundStyle(color)
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .background(color.opacity(0.15), in: Capsule())
                        .overlay(Capsule().strokeBorder(color.opacity(0.38)))
                }
            }
            .frame(minWidth: 0)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .defaultScrollAnchor(names.count < 3 ? .center : .leading)
        .padding(.horizontal, -20)
    }
}

/// The floating glass card behind both pop-ups: big text on a glow of its color, a line, then the
/// controls. Sits just above the keyboard; pulling it down or tapping outside closes it.
private struct ColorCard<Title: View, Content: View>: View {
    var color: Color
    /// The space above and below the big text.
    var titleTop: CGFloat = 50
    var titleBottom: CGFloat = 36
    /// Adds a back button in the top left.
    var onBack: (() -> Void)?
    var onClose: () -> Void
    @ViewBuilder var title: Title
    @ViewBuilder var content: Content

    /// How far down the card has been pulled.
    @State private var offset: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            // Tap outside to close.
            Color.black.opacity(0.45 * (1 - min(offset / 500, 0.7)))
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(spacing: 0) {
                title
                    // Wide sides keep long text clear of the close button.
                    .padding(.horizontal, 48)
                    .padding(.top, titleTop).padding(.bottom, titleBottom)
                    .frame(maxWidth: .infinity)
                    .background {
                        EllipticalGradient(colors: [color.opacity(0.38), color.opacity(0)],
                                           center: .init(x: 0.5, y: 0.1), endRadiusFraction: 0.9)
                    }
                Rectangle().fill(Palette.controlBorder).frame(height: 1)
                content
            }
            .overlay(alignment: .topTrailing) { cornerButton("xmark", label: "Close", action: onClose) }
            .overlay(alignment: .topLeading) {
                if let onBack { cornerButton("chevron.left", label: "Back", action: onBack).transition(.opacity) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .glassPanel(border: color.opacity(0.6))
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .frame(maxWidth: 520)
            .background { PullDown(onPull: { offset = $0 }, onRelease: release) }
            .offset(y: offset)
        }
        .foregroundStyle(.white)
    }

    /// A long pull or a quick flick closes the card, which leaves from where it was let go. Otherwise it springs back.
    private func release(_ distance: CGFloat, _ speed: CGFloat) {
        if (distance > 100 && speed > -200) || (distance > 20 && speed > 900) {
            onClose()
        } else {
            withAnimation(.snappy) { offset = 0 }
        }
    }

    private func cornerButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(color.opacity(0.2), in: Circle())
                // A bigger tap area than the circle.
                .padding(.horizontal, 14).padding(.top, 16).padding(.bottom, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The big centered text on a `ColorCard`, with a faded hint while it's empty.
private struct CardText: View {
    @Binding var text: String
    @Binding var focused: Bool
    var hint: String
    /// The largest the text gets; it shrinks from there to fit.
    var size: CGFloat = 46
    var color: Color
    var limit: Int
    var label: String
    /// A name: italic, on one line, never autocorrected.
    var isName = false
    /// Return closes the keyboard, then calls this.
    var onReturn: () -> Void = {}

    private static let hintSize: CGFloat = 46
    private var fontName: String { isName ? "InstrumentSerif-Italic" : "InstrumentSerif-Regular" }
    private var hintWidth: CGFloat {
        let font = UIFont(name: fontName, size: Self.hintSize) ?? .systemFont(ofSize: Self.hintSize)
        return ceil((hint as NSString).size(withAttributes: [.font: font]).width) + 4
    }

    var body: some View {
        let empty = text.isEmpty
        ZStack {
            if empty {
                Text(hint)
                    .font(isName ? AppFont.serifItalic(Self.hintSize) : AppFont.serif(Self.hintSize))
                    .foregroundStyle(color.opacity(0.35))
                    .fixedSize()
                    .accessibilityHidden(true)
            }
            PromptField(text: $text, focused: $focused, fontName: fontName, size: size, color: UIColor(color),
                        centered: !empty, maxHeight: isName ? 62 : 150, limit: limit, autocorrects: !isName, capitalizesWords: isName,
                        label: label, onReturn: onReturn)
                // While empty, the field is as wide as the hint so the cursor sits at its start.
                .frame(width: empty ? hintWidth : nil)
        }
        // A name that shrinks doesn't change the card's height.
        .frame(minHeight: isName ? 62 : nil)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }
}

/// The big text on the card. A `UITextView`, because SwiftUI's `TextField` keeps its old color and
/// size while someone is typing. Return closes the keyboard. It never scrolls: long text shrinks to fit.
private struct PromptField: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    var fontName: String
    var size: CGFloat
    var color: UIColor
    var centered: Bool
    var maxHeight: CGFloat
    var limit: Int
    var autocorrects: Bool
    /// Starts every word with a capital, for names.
    var capitalizesWords: Bool
    var label: String
    var onReturn: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> FittingTextView {
        let v = FittingTextView(fontName: fontName)
        v.delegate = context.coordinator
        v.backgroundColor = .clear
        v.returnKeyType = .done
        v.keyboardAppearance = .dark
        v.autocorrectionType = autocorrects ? .default : .no
        v.autocapitalizationType = capitalizesWords ? .words : .sentences
        v.accessibilityLabel = label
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
        let room = min(max(proposal.height ?? maxHeight, 56), maxHeight)
        return CGSize(width: width, height: v.fit(width: width, height: room).height)
    }

    /// Uses the largest font, up to `maxSize`, that shows all of its text at once.
    final class FittingTextView: UITextView {
        var maxSize: CGFloat = 46
        private let fontName: String
        /// Measures without disturbing the view someone is typing in.
        private let ruler = UITextView()

        init(fontName: String) {
            self.fontName = fontName
            super.init(frame: .zero, textContainer: nil)
            for v in [self, ruler] {
                v.isScrollEnabled = false
                v.textContainerInset = .zero
                v.textContainer.lineFragmentPadding = 0
            }
        }
        required init?(coder: NSCoder) { fatalError() }

        private func sized(_ size: CGFloat) -> UIFont {
            UIFont(name: fontName, size: size) ?? .systemFont(ofSize: size)
        }

        func fit(width: CGFloat, height: CGFloat) -> (size: CGFloat, height: CGFloat) {
            ruler.text = text.isEmpty ? " " : text
            func measure(_ size: CGFloat) -> CGFloat {
                ruler.font = sized(size)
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
                let f = sized(fit(width: bounds.width, height: bounds.height).size)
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
            if new == "\n" { v.resignFirstResponder(); parent.onReturn(); return false }
            return true
        }

        func textViewDidChange(_ v: UITextView) {
            guard v.markedTextRange == nil else { return }
            // Pasted text: one line, within the limit.
            let clean = String(v.text.replacingOccurrences(of: "\n", with: " ").prefix(parent.limit))
            if clean != v.text { v.text = clean }
            parent.text = clean
        }
    }
}

/// Tap a team's name: the same card as a new category, to rename the team and pick its color.
struct TeamSheet: View {
    @Environment(GameModel.self) private var model
    let team: Int
    @State private var focused = false

    var body: some View {
        let color = model.teamColor(team)
        let other = model.teamColorIndex(1 - team)
        ColorCard(color: color, onClose: close) {
            CardText(text: Binding(get: { model.setup.teamNames[team] }, set: { model.setup.teamNames[team] = $0 }),
                     focused: $focused, hint: "Team \(team + 1)", color: color, limit: 20,
                     label: "Team name", isName: true, onReturn: close)
        } content: {
            VStack(spacing: 16) {
                HStack(spacing: 0) {
                    ForEach(Palette.teamColorOrder, id: \.self) { i in
                        swatch(i, on: i == model.teamColorIndex(team), taken: i == other)
                            .frame(maxWidth: .infinity)
                    }
                }
                // A little wider than the button, so the first and last circles line up with its edges.
                .padding(.horizontal, -5)
                Button("Done") { close() }
                    .appButton(tint: color)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 20)
        }
        .onAppear { focused = true }
    }

    private func swatch(_ i: Int, on: Bool, taken: Bool) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { model.setTeamColor(team, i) }
        } label: {
            Circle().fill(Palette.teamColors[i])
                .frame(width: 29, height: 29)
                .overlay {
                    if on {
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.onTeam)
                    } else if taken {
                        // The other team has this one: tapping it trades colors with them.
                        Image(systemName: "arrow.left.arrow.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.onTeam)
                    }
                }
                .clipShape(Circle())
                // A white ring around the chosen color, a thin colored one around the other team's.
                .padding(3)
                .overlay(Circle().strokeBorder(on ? Color.white : taken ? Palette.teamColors[i] : .clear, lineWidth: on ? 2 : 1.5))
                .contentShape(Rectangle().inset(by: -5))   // easier to hit than it looks
        }
        .buttonStyle(.plain)
        .accessibilityLabel(taken ? "\(Palette.teamColorNames[i]), swap colors with the other team" : Palette.teamColorNames[i])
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
