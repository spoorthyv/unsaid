import SwiftUI

@main
struct UnsaidApp: App {
    @State private var model: GameModel

    init() {
        AppFont.registerAll()
        _model = State(initialValue: GameModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

struct RootView: View {
    @Environment(GameModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        ZStack {
            Palette.bg.ignoresSafeArea()
            GlowBackground(colors: model.glowColors, dim: model.screen == .turn)
            Group {
                switch model.screen {
                case .setup: SetupView()
                case .loading: LoadingView()
                case .ready: ReadyView()
                case .turn: TurnView()
                case .summary: SummaryView()
                case .over: GameOverView()
                }
            }
            .frame(maxWidth: 520)
            .transition(.opacity)

            // The + button's panel floats just above the keyboard.
            if model.showCategorySheet {
                CategorySheet()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
            }
            // Tapping a team's name opens its panel the same way.
            if let t = model.editingTeam {
                TeamSheet(team: t)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .animation(.snappy, value: model.showCategorySheet)
        .animation(.snappy, value: model.editingTeam)
        .animation(.easeOut(duration: 0.15), value: model.screen)
        .font(AppFont.inter(16))
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .tint(.white)
        .alert(model.confirm?.title ?? "",
               isPresented: Binding(get: { model.confirm != nil }, set: { if !$0 { model.confirm = nil } }),
               presenting: model.confirm) { c in
            Button(c.confirm, role: c.destructive ? .destructive : nil) { c.action() }
            Button("Cancel", role: .cancel) {}
        } message: { c in
            if let m = c.message { Text(m) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.clearIfStale()
            } else {
                model.autoPause()
                model.touch()
            }
        }
    }
}
