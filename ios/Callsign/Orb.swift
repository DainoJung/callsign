import SwiftUI

/// What the Voice screen is doing.
enum VoicePhase: Equatable {
    case ready, listening, working, speaking

    var color: Color {
        switch self {
        case .ready: Color(red: 0.45, green: 0.50, blue: 1.0)
        case .listening: Color(red: 0.25, green: 0.90, blue: 0.55)
        case .working: Theme.working
        case .speaking: Color(red: 0.70, green: 0.40, blue: 1.0)
        }
    }

    var title: String {
        switch self {
        case .ready: "Ready"
        case .listening: "Listening…"
        case .working: "Working…"
        case .speaking: "Speaking…"
        }
    }

    var subtitle: String {
        switch self {
        case .ready: "말하거나 버튼을 길게 누르세요"
        case .listening: "말씀을 받아 적고 있어요"
        case .working: "Mac mini에서 작업하고 있어요"
        case .speaking: "결과를 알려드리고 있어요"
        }
    }

    var symbol: String? {
        switch self {
        case .ready: nil
        case .listening: "waveform"
        case .working: "square.stack.3d.up"
        case .speaking: "waveform"
        }
    }
}

/// The glowing orb: a soft sphere when ready, a wobbling dotted ring while listening, turning rings while working,
/// pulsing rings while speaking. `level` (0…1) is the live mic or speech loudness.
struct Orb: View {
    let phase: VoicePhase
    var level: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [phase.color.opacity(0.55), .clear], center: .center, startRadius: 10, endRadius: 150))
                    .blur(radius: 30)
                Canvas { gc, size in
                    draw(in: &gc, size: size, t: t)
                }
                if let symbol = phase.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(phase.color)
                        .symbolEffect(.variableColor.iterative, isActive: phase != .working && !reduceMotion)
                        .shadow(color: phase.color, radius: 10)
                }
            }
        }
        .frame(width: 210, height: 210)
        .animation(.easeInOut(duration: 0.5), value: phase)
        .accessibilityHidden(true)
    }

    private func draw(in gc: inout GraphicsContext, size: CGSize, t: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = min(size.width, size.height) * 0.36
        let color = phase.color
        switch phase {
        case .ready:
            let sphere = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            gc.fill(sphere, with: .radialGradient(
                Gradient(colors: [Color(red: 0.75, green: 0.70, blue: 1.0), color, Color(red: 0.20, green: 0.15, blue: 0.55)]),
                center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.4), startRadius: 0, endRadius: r * 1.6))
            // A slow liquid wave across the lower half.
            var wave = Path()
            let y0 = c.y + r * 0.15
            wave.move(to: CGPoint(x: c.x - r, y: y0))
            for i in 0...60 {
                let x = c.x - r + 2 * r * Double(i) / 60
                let y = y0 + sin(Double(i) / 60 * .pi * 2 + t * 1.2) * r * 0.08
                wave.addLine(to: CGPoint(x: x, y: y))
            }
            wave.addLine(to: CGPoint(x: c.x + r, y: c.y + r))
            wave.addLine(to: CGPoint(x: c.x - r, y: c.y + r))
            wave.closeSubpath()
            gc.clip(to: sphere)
            gc.fill(wave, with: .color(Color(red: 0.55, green: 0.45, blue: 1.0).opacity(0.55)))
        case .listening:
            for ring in 0..<3 {
                let path = blob(c: c, r: r * (0.92 + 0.06 * Double(ring)), t: t * (1 + 0.3 * Double(ring)), amp: 0.06 + level * 0.18, lobes: 3 + ring)
                gc.stroke(path, with: .color(color.opacity(0.75 - 0.2 * Double(ring))),
                          style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [1.5, 4.5]))
            }
        case .working:
            for ring in 0..<5 {
                var g = gc
                g.translateBy(x: c.x, y: c.y)
                g.rotate(by: .radians(t * 0.5 + Double(ring) * .pi / 5))
                let e = Path(ellipseIn: CGRect(x: -r * 1.05, y: -r * 0.55, width: 2.1 * r, height: 1.1 * r))
                g.stroke(e, with: .color(color.opacity(0.55)), lineWidth: 1.4)
            }
        case .speaking:
            for ring in 0..<4 {
                let path = blob(c: c, r: r * (0.88 + 0.07 * Double(ring)), t: t * 0.9 + Double(ring), amp: 0.08 + level * 0.15, lobes: 4)
                gc.stroke(path, with: .color(color.opacity(0.7 - 0.13 * Double(ring))), lineWidth: 1.6)
            }
        }
    }

    /// A closed wobbly ring.
    private func blob(c: CGPoint, r: Double, t: Double, amp: Double, lobes: Int) -> Path {
        var p = Path()
        let n = 120
        for i in 0...n {
            let a = Double(i) / Double(n) * 2 * .pi
            let rr = r * (1 + amp * sin(Double(lobes) * a + t) * cos(2 * a - t * 0.7))
            let pt = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}
