import SwiftUI

struct SetupView: View {
    @Environment(GameModel.self) private var model
    @State private var newName = ""
    @FocusState private var nameFocused: Bool
    @FocusState private var draftFocused: Bool

    private var teams: Bool { model.setup.mode == .teams }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                modePicker.padding(.top, 22)

                fieldHead("Category") {
                    if model.canRegenerate {
                        LinkButton(title: "Regenerate", systemImage: "arrow.clockwise") { model.regenerate() }
                    }
                }
                themePills

                FieldLabel(text: "Turn length").padding(.top, 22).padding(.bottom, 10)
                timePicker

                fieldHead(teams ? "Teams" : "Players") {
                    if teams && !model.setup.players.isEmpty {
                        LinkButton(title: "Shuffle", systemImage: "shuffle") {
                            withAnimation(.snappy) { model.shuffleTeams() }
                        }
                    }
                }
                if teams {
                    teamsGrid
                } else if !model.setup.players.isEmpty {
                    soloChips
                }
                addTray.padding(.top, 12)

                if let e = model.setupError { ErrorBox(text: e).padding(.top, 18) }

                // At the end of the page, not pinned to the screen.
                Button("Start game") {
                    if !newName.trimmingCharacters(in: .whitespaces).isEmpty { model.addPlayers(newName); newName = "" }
                    nameFocused = false; draftFocused = false
                    model.start()
                }
                .appButton()
                .disabled(!model.startReady && newName.trimmingCharacters(in: .whitespaces).isEmpty)
                .padding(.top, 32)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        // A saved game floats at the bottom of the screen in a glass panel.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let g = model.resumeGame {
                Dock(bordered: true) { resumeRow(g) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.resumeGame == nil)
    }

    // MARK: Header

    private var header: some View {
        ZStack {
            Text("Unsaid").font(AppFont.serifItalic(40)).padding(.top, 8)
            HStack {
                Spacer()
                Button { model.openKeySheet() } label: {
                    Image(systemName: "key.horizontal")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(model.hasKey ? Palette.dim : Palette.bad)
                        .frame(width: 44, height: 44)
                        .overlay(alignment: .topTrailing) {
                            if !model.hasKey {
                                Circle().fill(Palette.bad).frame(width: 10, height: 10)
                                    .overlay(Circle().stroke(Palette.bg, lineWidth: 2)).offset(x: -3, y: 6)
                            }
                        }
                }
                .accessibilityLabel("Claude API key")
            }
        }
    }

    private func resumeRow(_ g: Game) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Game in progress").font(AppFont.serif(22))
                Text("“\(g.theme)” · round \(g.round)").font(AppFont.inter(14)).foregroundStyle(Palette.sub)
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
            modeButton(.solo, "Solo", "person")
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

    private func fieldHead<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .firstTextBaseline) {
            FieldLabel(text: title)
            Spacer()
            trailing()
        }
        .padding(.top, 22).padding(.bottom, 10)
    }

    // MARK: Themes

    private var themePills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // General first, then +, then the new-theme pill being typed, then saved themes.
                ForEach(model.sortedLibrary.filter { $0.id == "general" }) { set in
                    themePill(set)
                }

                Button {
                    model.addDraft()
                    draftFocused = true
                } label: {
                    Image(systemName: "plus").font(.system(size: 17, weight: .bold))
                        .frame(width: 41, height: 41)
                        .background(Palette.surface2, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.border))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New theme")

                if model.draft != nil {
                    let on = model.selection == .draft
                    TextField("New theme", text: Binding(get: { model.draft ?? "" }, set: { model.setDraft($0) }))
                        .focused($draftFocused)
                        .submitLabel(.done)
                        .onSubmit { draftFocused = false }
                        .font(AppFont.inter(16, medium: true))
                        .foregroundStyle(on ? Palette.onAccent : .white)
                        .fixedSize()
                        .frame(minWidth: 100)
                        .padding(.horizontal, 16).frame(height: 41)
                        .background(on ? Color.white : Palette.surface2, in: Capsule())
                        .onChange(of: draftFocused) { _, f in if f { model.setDraft(model.draft ?? "") } }
                }

                ForEach(model.sortedLibrary.filter { $0.id != "general" }) { set in
                    themePill(set)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 2)
        }
        .padding(.horizontal, -20)
    }

    private func themePill(_ set: ThemeSet) -> some View {
        let on = model.isSelected(set) && model.selection != .draft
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
        .onTapGesture {
            draftFocused = false
            model.select(set)
        }
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Time

    private var timePicker: some View {
        HStack(spacing: 8) {
            ForEach([30, 60, 90, 120], id: \.self) { s in
                let on = model.setup.seconds == s
                Button { model.setup.seconds = s } label: {
                    Text("\(s)s")
                        .font(AppFont.inter(16, medium: true)).monospacedDigit()
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .foregroundStyle(on ? Palette.onAccent : Palette.dim)
                        .background(on ? Color.white : Palette.surface2, in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? .clear : Palette.border))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Players

    private var soloChips: some View {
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
            }
        }
    }

    private var teamsGrid: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(0..<2, id: \.self) { t in teamBox(t) }
        }
    }

    private func teamBox(_ t: Int) -> some View {
        let color = Palette.teamColors[t]
        let members = model.teamMembers(t)
        return VStack(alignment: .leading, spacing: 6) {
            TextField("Team \(t + 1)", text: Binding(get: { model.setup.teamNames[t] }, set: { model.setup.teamNames[t] = String($0.prefix(20)) }))
                .font(AppFont.serifItalic(24))
                .foregroundStyle(color)
                .autocorrectionDisabled()
                .padding(.horizontal, 4).padding(.top, 4).padding(.bottom, 4)
            if members.isEmpty {
                Text("No one yet").font(AppFont.inter(14)).foregroundStyle(Palette.muted).padding(.horizontal, 4).padding(.vertical, 6)
            }
            ForEach(members, id: \.self) { p in
                HStack(spacing: 4) {
                    Text(p).lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.snappy) { model.moveToOtherTeam(p) } }
                        .accessibilityHint("Moves \(p) to the other team")
                    removeButton(p, color: Palette.onTeam.opacity(0.6))
                }
                .font(AppFont.inter(15, medium: true))
                .foregroundStyle(Palette.onTeam)
                .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 7)
                .background(color, in: Capsule())
            }
        }
        .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(color, lineWidth: 1.5))
    }

    private func removeButton(_ p: String, color: Color) -> some View {
        Button { withAnimation(.snappy) { model.removePlayer(p) } } label: {
            Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                .foregroundStyle(color).frame(width: 24, height: 24).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(p)")
    }

    private var addTray: some View {
        let empty = newName.trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(spacing: 6) {
            TextField("Add a player", text: $newName)
                .focused($nameFocused)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .textContentType(.none)
                .submitLabel(.done)
                .onSubmit(add)
                .padding(.horizontal, 10).padding(.vertical, 10)
                .onChange(of: newName) { _, v in if v.count > 24 && !v.contains(",") { newName = String(v.prefix(24)) } }
            Button("Add", action: add)
                .font(AppFont.inter(16, medium: true))
                .padding(.horizontal, 20).frame(maxHeight: .infinity)
                .foregroundStyle(empty ? Palette.muted : Palette.onAccent)
                .background(empty ? Palette.surface2 : .white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .buttonStyle(.plain)
                .disabled(empty)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(6)
        .background(.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(nameFocused ? Color.white.opacity(0.45) : Palette.controlBorder))
    }

    private func add() {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        withAnimation(.snappy) { model.addPlayers(newName) }
        newName = ""
        nameFocused = true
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

struct KeySheet: View {
    @Environment(GameModel.self) private var model
    @State private var key = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Claude API key").font(AppFont.serif(32))
            Text("New categories are written by Claude, so they need an Anthropic API key (from platform.claude.com). The built-in General category works without one. The key is kept in this phone's Keychain and sent only to api.anthropic.com.")
                .font(AppFont.inter(14)).foregroundStyle(Palette.sub).lineSpacing(4)
                .padding(.top, 6).padding(.bottom, 16)
            SecureField("sk-ant-...", text: $key)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { model.saveKey(key) }
                .padding(.horizontal, 16).padding(.vertical, 13)
                .background(.black, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.controlBorder))
                .padding(.bottom, 12)
            Button("Save") { model.saveKey(key) }.appButton()
            Button("Cancel") { model.cancelKeySheet() }.appButton(.ghost)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.top, 24)
        .foregroundStyle(.white)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.surface)
        .presentationCornerRadius(22)
        .onAppear {
            key = KeyStore.get() ?? ""
            focused = true
        }
    }
}
