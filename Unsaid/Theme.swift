import SwiftUI
import CoreText

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: opacity)
    }

    /// The same color mixed toward a gray of equal brightness.
    func grayed(_ amount: CGFloat) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        let gray = 0.3 * r + 0.59 * g + 0.11 * b
        let mix = { (v: CGFloat) in Double(v + (gray - v) * amount) }
        return Color(.sRGB, red: mix(r), green: mix(g), blue: mix(b), opacity: Double(a))
    }
}

/// Colors from the web version: near-black surfaces, white accent, teams bring the color.
enum Palette {
    static let bg = Color(hex: 0x0c0c0d)
    static let surface = Color(hex: 0x131314)
    static let surface2 = Color(hex: 0x1e1e1e)
    static let border = Color.white.opacity(0.05)
    static let controlBorder = Color.white.opacity(0.14)
    static let dim = Color(hex: 0xe6e6e6)
    static let sub = Color.white.opacity(0.82)
    static let muted = Color.white.opacity(0.5)
    /// Light gray for quieter text buttons like Reset and Shuffle.
    static let quiet = Color.white.opacity(0.62)
    static let onAccent = Color(hex: 0x0c0c0d)
    static let good = Color(hex: 0x5be3a0)
    static let bad = Color(hex: 0xff7a6b)
    static let lowTime = Color(hex: 0x962620)
    /// Team colors to pick from, all as light and soft as each other. Pink and blue come first:
    /// they're the defaults, and older saves store a team's color as an index into this list.
    /// The rest are spread around the color wheel at the same strength (full brightness, about
    /// 50% saturation), spaced by how different they look rather than by hue, so no two look alike.
    /// Green is a leafy one, a little deeper than full brightness so it stays clear of aqua. Add new ones at the end.
    static let teamColors = [
        Color(hex: 0xff87da), Color(hex: 0x73d5ff), Color(hex: 0xff737d), Color(hex: 0xffaa73),
        Color(hex: 0xffe873), Color(hex: 0x8ba8ff), Color(hex: 0x73ffe1), Color(hex: 0xc38cff),
        Color(hex: 0x66d97c),
    ]
    /// The color at an index from a saved game. There used to be ten, and the last one was periwinkle.
    static func teamColor(_ i: Int) -> Color { teamColors.indices.contains(i) ? teamColors[i] : teamColors[5] }
    static let teamColorNames = ["Pink", "Blue", "Red", "Orange", "Yellow", "Periwinkle", "Aqua", "Violet",
                                 "Green"]
    /// The order the team panel shows them in: around the rainbow.
    static let teamColorOrder = [2, 3, 4, 8, 6, 1, 5, 7, 0]
    static let onTeam = Color(hex: 0x120d22)
}

enum AppFont {
    static func registerAll() {
        for name in ["InstrumentSerif-Regular", "InstrumentSerif-Italic", "Inter-Regular", "Inter-Medium"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
    static func serif(_ size: CGFloat) -> Font { .custom("InstrumentSerif-Regular", fixedSize: size) }
    static func serifItalic(_ size: CGFloat) -> Font { .custom("InstrumentSerif-Italic", fixedSize: size) }
    static func inter(_ size: CGFloat, medium: Bool = false) -> Font {
        .custom(medium ? "Inter-Medium" : "Inter-Regular", size: size)
    }
}

// MARK: - Buttons

enum ButtonKind { case primary, light, ghost, green, red, grey }

struct AppButtonStyle: ButtonStyle {
    var kind: ButtonKind = .primary
    var small = false
    /// Fills a primary button with this color instead of white; it fades while disabled.
    var tint: Color? = nil
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.inter(small ? 15 : 17, medium: kind != .ghost))
            .frame(maxWidth: small ? nil : .infinity)
            .padding(.vertical, small ? 12 : 16)
            .padding(.horizontal, small ? 16 : 20)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                if kind == .light || kind == .grey {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.controlBorder)
                }
            }
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }

    private var foreground: Color {
        if tint != nil { return Palette.onTeam }
        if !isEnabled && kind == .primary { return .white.opacity(0.38) }
        switch kind {
        case .primary: return Palette.onAccent
        case .light, .grey: return Palette.dim
        case .ghost: return Palette.muted
        case .green: return Color(hex: 0x06251a)
        case .red: return Color(hex: 0x2e0a06)
        }
    }
    private var background: Color {
        if let tint { return isEnabled ? tint : tint.opacity(0.55) }
        if !isEnabled && kind == .primary { return Color(hex: 0x262628, opacity: 0.92) }
        switch kind {
        case .primary: return .white
        case .light, .grey: return Palette.surface2
        case .ghost: return .clear
        case .green: return Palette.good
        case .red: return Palette.bad
        }
    }
}

extension View {
    func appButton(_ kind: ButtonKind = .primary, small: Bool = false, tint: Color? = nil) -> some View {
        buttonStyle(AppButtonStyle(kind: kind, small: small, tint: tint))
    }
}

struct LinkButton: View {
    var title: String
    var systemImage: String? = nil
    /// Which side of the text the icon goes on.
    var iconEdge: HorizontalEdge = .leading
    var color: Color = .white
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if iconEdge == .leading { icon }
                Text(title)
                if iconEdge == .trailing { icon }
            }
            .font(AppFont.inter(15, medium: true))
            .foregroundStyle(color)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    @ViewBuilder private var icon: some View {
        if let systemImage { Image(systemName: systemImage) }
    }
}

// MARK: - Layout pieces

/// Dock pinned to the bottom of a screen; content scrolls under it.
/// iOS 26 and later: a floating Liquid Glass panel. Earlier: a frosted bar.
extension View {
    /// A floating dark Liquid Glass panel with a thin light border (frosted material before iOS 26).
    @ViewBuilder func glassPanel(cornerRadius: CGFloat = 26, border: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.tint(.black.opacity(0.55)), in: shape)
                .overlay(shape.strokeBorder(border ?? Color.white.opacity(0.28), lineWidth: 1))
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(border ?? Color.white.opacity(0.18), lineWidth: 1))
        }
    }

    /// Nearly black glass with a little of the glow's color showing in it. Glass adds a gray haze that hides a glow this faint,
    /// so a dark layer cuts the haze and a little of the same color (`wash`) is laid back over it.
    @ViewBuilder func colorGlass(cornerRadius: CGFloat, colors: [Color], wash: Double = 0.08) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let tinted = self
            .background(LinearGradient(stops: GlowBackground.blend(colors, opacity: wash),
                                       startPoint: .leading, endPoint: .trailing), in: shape)
            .background(.black.opacity(0.82), in: shape)
        if #available(iOS 26.0, *) {
            tinted.glassEffect(.clear, in: shape)
        } else {
            tinted.overlay(shape.strokeBorder(Palette.controlBorder))
        }
    }
}

struct Dock<Content: View>: View {
    /// Draws a thin light outline around the glass panel.
    var bordered = false
    @ViewBuilder var content: Content
    var body: some View {
        if #available(iOS 26.0, *) {
            // Inner radius 14 (the buttons) + 12 padding = 26, so the corners stay concentric.
            VStack(spacing: 8) { content }
                .padding(12)
                // A dark tint is the native way to deepen glass; it still refracts what's behind it.
                .glassEffect(.regular.tint(.black.opacity(0.55)), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay {
                    if bordered {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
        } else {
            frosted
        }
    }

    private var frosted: some View {
        VStack(spacing: 8) { content }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background {
                Rectangle().fill(.ultraThinMaterial)
                    .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
                    .ignoresSafeArea(edges: .bottom)
            }
    }
}

struct FieldLabel: View {
    var text: String
    var body: some View {
        // Same face as the Teams / Individuals picker.
        Text(text).font(AppFont.inter(16, medium: true)).foregroundStyle(.white)
    }
}

/// Soft glow at the top of every screen, in the colors of whoever the screen is about: both teams'
/// colors side by side, blending in the middle, or a single color in the center. It leans
/// a little as the phone tilts, and is still otherwise.
struct GlowBackground: View {
    /// One color, or two from left to right.
    var colors: [Color]
    var dim: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var tilt = Tilt()

    var body: some View {
        let two = colors.count > 1
        let left = HSB(colors.first ?? .white), right = HSB(colors.last ?? .white)
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
                let lean = reduceMotion ? .zero : tilt.sample(at: timeline.date)
                // On top of the tilt, each color wanders on its own.
                let time = timeline.date.timeIntervalSinceReferenceDate
                let driftL = reduceMotion ? .zero : Drift.left.offset(at: time)
                let driftR = reduceMotion ? .zero : Drift.right.offset(at: time)
                // Always three glows, so going from two colors to one slides them together.
                ZStack {
                    glow(left.color(saturation: 1.25), x: two ? 0.03 : 0.3, strength: two ? 0.28 : 0.1, in: geo.size)
                        .modifier(Lean(lean: lean, reach: 1, drift: driftL))
                    glow(right.color(saturation: 1.25), x: two ? 0.97 : 0.7, strength: two ? 0.28 : 0.1, in: geo.size)
                        .modifier(Lean(lean: lean, reach: 1, drift: driftR))
                    // Two colors laid over each other average out to gray, so the middle gets
                    // a color of its own: the one halfway between them on the color wheel.
                    // It's small and faint, so most of the top is the teams' own colors.
                    glow(left.halfway(to: right).color(saturation: 1.5), x: 0.5, strength: 0.1,
                         radius: two ? 210 : 320, in: geo.size)
                        // Stays between the other two as they move.
                        .modifier(Lean(lean: lean, reach: 0.5, drift: CGSize(width: (driftL.width + driftR.width) / 2,
                                                                             height: (driftL.height + driftR.height) / 2)))
                }
            }
        }
        .opacity(dim ? 0.45 : 1)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(.easeInOut(duration: 0.4), value: dim)
        // The sensor only runs while the app is on screen.
        .onChange(of: scenePhase == .active && !reduceMotion, initial: true) { _, on in
            if on { tilt.start() } else { tilt.stop() }
        }
    }

    /// The glow's colors from left to right, blending only around the middle.
    static func blend(_ colors: [Color], opacity: Double) -> [Gradient.Stop] {
        let l = HSB(colors.first ?? .white), r = HSB(colors.last ?? .white)
        let left = l.color(saturation: 1.25).opacity(opacity), right = r.color(saturation: 1.25).opacity(opacity)
        return [.init(color: left, location: 0), .init(color: left, location: 0.3),
                .init(color: l.halfway(to: r).color(saturation: 1.5).opacity(opacity), location: 0.5),
                .init(color: right, location: 0.7), .init(color: right, location: 1)]
    }

    private func glow(_ color: Color, x: CGFloat, strength: Double, radius: CGFloat = 320, in size: CGSize) -> some View {
        RadialGradient(colors: [color.opacity(strength), color.opacity(strength * 0.35), color.opacity(0)],
                              center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
            .position(x: size.width * x, y: size.height * -0.05)
            .animation(.easeInOut(duration: 0.5), value: colors)
    }

    /// Slides a glow with the phone, plus its own slow drift.
    private struct Lean: ViewModifier {
        var lean: CGSize
        /// How much it follows the phone. Different amounts make the glows feel layered.
        var reach: Double
        /// Where it is along its own path, from -1 to 1 each way.
        var drift: CGSize

        func body(content: Content) -> some View {
            content
                .offset(x: lean.width * 80 * reach + drift.width * 46,
                        y: 14 + lean.height * 50 * reach + drift.height * 34)
                // Adds light instead of covering what's underneath.
                .blendMode(.plusLighter)
        }
    }

    private struct HSB {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 1

        init(_ color: Color) {
            var a: CGFloat = 1
            UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        }

        /// The color halfway around the shorter side of the color wheel.
        func halfway(to o: HSB) -> HSB {
            var d = o.h - h
            if d > 0.5 { d -= 1 } else if d < -0.5 { d += 1 }
            var m = self
            m.h = (h + d / 2 + 1).truncatingRemainder(dividingBy: 1)
            m.s = (s + o.s) / 2
            m.b = (b + o.b) / 2
            return m
        }

        func color(saturation k: CGFloat) -> Color {
            Color(hue: h, saturation: min(1, s * k), brightness: b)
        }
    }
}

/// Wraps chips onto new lines.
nonisolated struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    /// Center each row instead of lining rows up on the left.
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(ProposedViewSize(width: maxW, height: nil))
            if x > 0 && x + sz.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: proposal.width ?? width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // Break into rows first, so a row can be centered once its width is known.
        var rows: [[(LayoutSubview, CGSize)]] = [[]]
        var x: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > 0 && x + sz.width > bounds.width { rows.append([]); x = 0 }
            rows[rows.count - 1].append((s, sz))
            x += sz.width + spacing
        }
        var y: CGFloat = 0
        for row in rows {
            let rowW = row.reduce(0) { $0 + $1.1.width } + spacing * CGFloat(max(0, row.count - 1))
            var x = centered ? (bounds.width - rowW) / 2 : 0
            let rowH = row.map(\.1.height).max() ?? 0
            for (s, sz) in row {
                s.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(sz))
                x += sz.width + spacing
            }
            y += rowH + spacing
        }
    }
}

/// A rounded rectangle whose path starts at 12 o'clock and runs clockwise, so `trim` empties like a clock.
nonisolated struct ClockRoundedRect: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}
