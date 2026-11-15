import SwiftUI

/// The look: near-black background, glass cards, one glow color per voice state.
enum Theme {
    static let background = Color(red: 0.035, green: 0.035, blue: 0.06)
    static let card = Color.white.opacity(0.06)
    static let cardBorder = Color.white.opacity(0.09)
    static let secondary = Color.white.opacity(0.62)
    static let tertiary = Color.white.opacity(0.42)
    static let accent = Color(red: 0.67, green: 0.45, blue: 1.0)
    static let attention = Color(red: 1.0, green: 0.78, blue: 0.25)
    static let ok = Color(red: 0.30, green: 0.85, blue: 0.50)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.42)
    static let working = Color(red: 0.38, green: 0.55, blue: 1.0)
}

extension View {
    /// A rounded glass card.
    func card(padding: CGFloat = 16, border: Color = Theme.cardBorder, radius: CGFloat = 18) -> some View {
        self.padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(border, lineWidth: 1))
    }
}

/// A small rounded-square icon for a project or event kind.
struct IconTile: View {
    let systemName: String
    var tint: Color = Theme.accent
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

/// "2m ago", short and live.
struct Ago: View {
    let ms: Double

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            Text(Self.text(ms: ms, now: ctx.date)).monospacedDigit()
        }
    }

    static func text(ms: Double, now: Date = .now) -> String {
        let s = max(0, now.timeIntervalSince1970 - ms / 1000)
        switch s {
        case ..<60: return "just now"
        case ..<3600: return "\(Int(s / 60))m ago"
        case ..<86400: return "\(Int(s / 3600))h ago"
        default: return "\(Int(s / 86400))d ago"
        }
    }
}

/// An icon per project name (a stable pick, so a project keeps its icon).
enum ProjectIcon {
    static func name(for project: String?) -> String {
        guard let project, !project.isEmpty else { return "chevron.left.forwardslash.chevron.right" }
        let icons = ["chevron.left.forwardslash.chevron.right", "sparkles", "square.stack.3d.up", "chart.bar.fill",
                     "magnifyingglass", "film", "paintbrush.pointed", "shippingbox"]
        let sum = project.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return icons[sum % icons.count]
    }
}

/// A bar with a light sweeping across: "busy", with no made-up percentage.
struct BusyBar: View {
    var tint: Color = Theme.ok
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = geo.size.width
                let x = (t.truncatingRemainder(dividingBy: 1.6) / 1.6) * (w * 1.4) - w * 0.4
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [tint.opacity(0), tint, tint.opacity(0)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: w * 0.4)
                        .offset(x: reduceMotion ? w * 0.3 : x)
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 6)
        .accessibilityLabel("Working")
    }
}
