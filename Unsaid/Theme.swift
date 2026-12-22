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
    /// 55% saturation), so no two look alike.
    static let teamColors = [
        Color(hex: 0xff8ef6), Color(hex: 0x6fd3ff), Color(hex: 0xff738a), Color(hex: 0xffad73),
        Color(hex: 0xffec73), Color(hex: 0xb9ff73), Color(hex: 0x73ffad), Color(hex: 0xb38bff),
    ]
    static let teamColorNames = ["Pink", "Blue", "Red", "Orange", "Yellow", "Lime", "Green", "Violet"]
    /// The order the team panel shows them in: around the rainbow.
    static let teamColorOrder = [2, 3, 4, 5, 6, 1, 7, 0]
    /// Individuals play: a gold as light and soft as the two team colors.
    static let gold = Color(hex: 0xffd166)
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
    var color: Color = .white
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
            }
                .font(AppFont.inter(15, medium: true))
                .foregroundStyle(color)
                .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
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

/// Soft glow at the top of every screen.
struct GlowBackground: View {
    var dim: Bool
    var body: some View {
        RadialGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.04), .clear],
                       center: .init(x: 0.5, y: -0.05), startRadius: 0, endRadius: 320)
            .opacity(dim ? 0.45 : 1)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.4), value: dim)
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
