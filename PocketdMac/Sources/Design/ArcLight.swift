import SwiftUI

extension Color {
    static let current = Color(red: 0.02, green: 0.89, blue: 0.98)
    static let obsidian = Color(red: 0.026, green: 0.043, blue: 0.066)
}

/// A shallow version of the icon. Parameterised by angle so a
/// light starts gently, accelerates over the crown, then settles at its destination.
struct Span {
    let size: CGSize
    var reach: CGFloat = 0.345
    var radius: CGFloat { size.width * reach }
    var rise: CGFloat { size.height * 0.59 }
    var base: CGFloat { size.height * 0.825 }
    var unit: CGFloat { min(size.height / 170, 1.65) }

    static func reach(width: CGFloat, neighbours: Int) -> CGFloat {
        let edge = min(0.16, max(0.095, 0.065 + 56 / max(1, width)))
        return 0.5 - edge + CGFloat(neighbours) * 0.009
    }

    static func gap(width: CGFloat, index: Int) -> CGFloat {
        let step = min(54, max(35, width * 0.05))
        return index < 1 ? 0 : 12 + step * CGFloat(index)
    }

    func point(_ t: CGFloat, offset: CGFloat = 0) -> CGPoint {
        let theta = t * .pi
        let sinT = sin(theta), cosT = cos(theta)
        return CGPoint(x: size.width / 2 - (radius + offset * sinT) * cosT,
                       y: base - rise * sinT - offset * sinT * sinT)
    }

    func path(from a: CGFloat = 0, to b: CGFloat = 1, offset: CGFloat = 0) -> Path {
        var path = Path()
        let steps = max(4, Int(132 * (b - a)))
        path.move(to: point(a, offset: offset))
        for i in 1...steps {
            path.addLine(to: point(a + (b - a) * CGFloat(i) / CGFloat(steps), offset: offset))
        }
        return path
    }

    /// A separate, fainter strand for each recent address. All strands leave
    /// the lens on the same tangent and meet their own endpoint vertically.
    func branch(_ index: Int) -> Path {
        let gap = Span.gap(width: size.width, index: index)
        let start = point(0.5), end = CGPoint(x: size.width / 2 + radius - gap, y: base)
        let bend = CGFloat(0.54) - CGFloat(index) * 0.085
        var p = Path()
        p.move(to: start)
        p.addCurve(to: end, control1: CGPoint(x: start.x + (end.x - start.x) * bend, y: start.y),
                   control2: CGPoint(x: end.x, y: end.y - rise * bend))
        return p
    }
}

private extension GraphicsContext {
    func disc(_ at: CGPoint, _ radius: CGFloat, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
    }

    func radiance(_ at: CGPoint, _ radius: CGFloat, _ color: Color) {
        let gradient = Gradient(stops: [
            .init(color: color, location: 0), .init(color: color.opacity(0.38), location: 0.25),
            .init(color: color.opacity(0.09), location: 0.62), .init(color: color.opacity(0), location: 1)
        ])
        fill(Path(CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)),
             with: .radialGradient(gradient, center: at, startRadius: 0, endRadius: radius))
    }
}

/// One canvas gives the lens, path and deliveries a single coordinate space, even
/// during a spring or a live window resize. In an idle window the whole piece rests.
struct ArcLight: View, Animatable {
    nonisolated var level: CGFloat
    var flight = Flight()
    var endpoints = true
    nonisolated var reach: CGFloat = 0.345
    var neighbours = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(level, reach) }
        set { level = newValue.first; reach = newValue.second }
    }

    var body: some View {
        Canvas { context, size in
            let span = Span(size: size, reach: reach)
            let intensity = min(1, max(0, level))
            drawGlass(&context, along: span, level: intensity)
            if !reduceMotion && intensity > 0 {
                drawTraffic(&context, along: span)
            }
            drawLens(&context, along: span, level: intensity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawTraffic(_ context: inout GraphicsContext, along span: Span) {
            let k = span.unit
            if let t = flight.incoming {
                let pt = span.point(t)
                let tail = min(1, t + 0.16)
                context.radiance(pt, 65 * k, .current.opacity(0.95))
                if tail > t {
                    let wake = GraphicsContext.Shading.linearGradient(Gradient(colors: [.white, .current.opacity(0.82), .clear]),
                                                                     startPoint: pt, endPoint: span.point(tail))
                    context.stroke(span.path(from: t, to: tail), with: wake, style: StrokeStyle(lineWidth: 5 * k, lineCap: .round))
                }
                context.disc(pt, 8 * k, .current.opacity(0.7))
                context.disc(pt, 5.8 * k, .white)
            }
            for t in flight.outgoing {
                let pt = span.point(t)
                let end = max(0, t - 0.023)
                context.radiance(pt, 19 * k, .current.opacity(0.9))
                if end < t {
                    context.stroke(span.path(from: end, to: t),
                                   with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.85), .white]),
                                                         startPoint: span.point(end), endPoint: pt),
                                   style: StrokeStyle(lineWidth: 3.3 * k, lineCap: .round))
                }
                context.disc(pt, 2.3 * k, .white)
            }
    }

    private func drawGlass(_ context: inout GraphicsContext, along s: Span, level: CGFloat) {
        context.drawLayer { ctx in
                let k = s.unit
                let top = s.point(0.5)
                let cyan = Color.current
                let lit = Double(level)
                let core = s.path()
                ctx.radiance(top, 42 * k, cyan.opacity(lit * 0.25))
                for i in 0..<neighbours {
                    let branch = s.branch(i + 1)
                    ctx.stroke(branch, with: .color(cyan.opacity(lit * 0.06)), lineWidth: 8 * k)
                    ctx.stroke(branch, with: .color(cyan.opacity(lit * 0.42)), lineWidth: 1.1 * k)
                }
                // Fine parallel threads meet at the terminals. Each catches a different amount of light.
                for i in -15...15 where i != 0 {
                    let f = CGFloat(i) / 15
                    let offset = (f * (15 + abs(f) * 27)) * k
                    let opacity = (1 - abs(f)) * (0.08 + 0.33 * level)
                    ctx.stroke(s.path(offset: offset), with: .color(cyan.opacity(opacity)), lineWidth: 0.65)
                }
                for (width, alpha) in [(36.0, 0.024), (22, 0.055), (12, 0.09), (7.5, 0.16)] {
                    ctx.stroke(core, with: .color(cyan.opacity(alpha * lit)), lineWidth: width * k)
                }
                ctx.stroke(core, with: .color(.white.opacity(0.3)), lineWidth: max(1, 2.5 * k))
                if level > 0 {
                    ctx.stroke(s.path(from: 0.5 - level / 2, to: 0.5 + level / 2),
                               with: .linearGradient(Gradient(colors: [cyan, cyan.opacity(0.62), .white, cyan.opacity(0.62), cyan]),
                                                     startPoint: s.point(0), endPoint: s.point(1)),
                               style: StrokeStyle(lineWidth: max(1.4, 2.6 * k), lineCap: .round))
                }
                for i in 1..<92 where i % 2 == 0 {
                    let t = CGFloat(i) / 92
                    let p = s.point(t, offset: 20 * k)
                    ctx.disc(p, (i % 10 == 0 ? 1.3 : 0.72) * k, Color.white.opacity(0.12 + lit * 0.44))
                }
                if endpoints {
                    for foot in [s.point(0), s.point(1)] {
                        ctx.radiance(foot, 58 * k, cyan.opacity(lit * 0.38))
                        ctx.disc(foot, 9 * k, .white.opacity(0.24))
                        ctx.disc(foot, 8 * k, .obsidian)
                        ctx.disc(foot, 5 * k, .white.opacity(0.65 + lit * 0.35))
                    }
                }
        }
    }

    private func drawLens(_ ctx: inout GraphicsContext, along s: Span, level: CGFloat) {
        let top = s.point(0.5), k = s.unit
        let energy = reduceMotion ? 0 : flight.energy(at: 0.5) * level
        let light = Color.current
        ctx.radiance(top, (38 + 24 * energy) * k, light.opacity(0.16 + level * 0.72))
        ctx.disc(top, 17 * k, .white.opacity(0.12 + level * 0.24))
        ctx.disc(top, 16.2 * k, .obsidian)
        ctx.disc(top, (6 + 5 * level + 1.8 * energy) * k, light.opacity(0.38 + level * 0.62))
        ctx.radiance(CGPoint(x: top.x - 2 * k, y: top.y - 3 * k), (10 + energy * 6) * k, .white.opacity(level * 0.86))
        if level > 0 && level < 1 && !reduceMotion {
            for t in [0.5 - level / 2, 0.5 + level / 2] {
                ctx.radiance(s.point(t), 32 * k, .current.opacity(0.82))
                ctx.disc(s.point(t), 4 * k, .white.opacity(0.9))
            }
        }
    }
}

struct NightSurface: View {
    var lit = true
    var body: some View {
        ZStack {
            Color.obsidian
            RadialGradient(colors: [Color.current.opacity(lit ? 0.13 : 0.025), .clear],
                           center: UnitPoint(x: 0.5, y: -0.12), startRadius: 0, endRadius: 400)
            Canvas { ctx, size in
                var dots = Path()
                for x in stride(from: CGFloat(10), to: size.width, by: 14) {
                    for y in stride(from: CGFloat(10), to: size.height, by: 14) {
                        dots.addEllipse(in: CGRect(x: x, y: y, width: 1.25, height: 1.25))
                    }
                }
                ctx.fill(dots, with: .color(.white.opacity(0.105)))
            }
            .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
        }
        .accessibilityHidden(true)
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.95 : 1)
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
            .animation(reduced ? nil : .spring(duration: 0.22, bounce: 0.3), value: configuration.isPressed)
    }
}
