import PocketdKit
import SwiftUI

/// Each model has a family of curves, like the reflection on a piece of blown glass.
/// Keep the seed stable over launches, including for an unfamiliar Hugging Face model.
struct BrainPortrait: View {
    let id: String
    var size: CGFloat = 48
    var progress: Double?
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var style: Int {
        switch id {
        case ModelRecord.builtInID: 0
        case "qwen3-1.7b": 1
        case "smollm2-360m": 2
        case "smolvlm-500m": 3
        case "gemma-4-e2b": 4
        case "llama-3.2-3b": 5
        case "qwen3-4b": 6
        case "llama-3.2-1b": 7
        case "gemma-3-4b-vision": 8
        default: id.utf8.reduce(0) { ($0 * 31 + Int($1)) % 9 }
        }
    }

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color.current.opacity(0.2), .obsidian], center: .topLeading,
                                         startRadius: 0, endRadius: size * 0.86)).background(Color.obsidian, in: Circle())
            Canvas { ctx, bounds in
                let center = CGPoint(x: bounds.width / 2, y: bounds.height / 2)
                let n = size > 68 ? 34 : 17
                let radius = size * 0.353
                let order = CGFloat(style % 5 + 2)
                let phase = CGFloat(style) * 1.36
                let ink = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [.white, .current, Color.current.opacity(0.26), .white]),
                    startPoint: CGPoint(x: size * 0.22, y: size * 0.16), endPoint: CGPoint(x: size * 0.72, y: size * 0.89))
                for i in 0..<n {
                    let f = CGFloat(i) / CGFloat(n)
                    let angle = phase + f * 1.22
                    var curve = Path()
                    for j in 0...100 {
                        let t = CGFloat(j) / 100 * .pi * 2
                        let r = radius * (0.85 + 0.22 * cos(order * t + angle * 2.5))
                        let x = r * cos(t)
                        let y = r * sin(t) * (0.37 + 0.62 * sin(f * .pi))
                        let point = CGPoint(x: center.x + x * cos(angle) - y * sin(angle),
                                            y: center.y + x * sin(angle) + y * cos(angle))
                        if j == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
                    }
                    ctx.opacity = 0.48 + 0.42 * abs(f - 0.5)
                    ctx.stroke(curve, with: ink, lineWidth: max(0.48, size / 170))
                }
            }
            .clipShape(Circle())
            if let progress {
                Circle().stroke(Color.pd.progressTrack, lineWidth: 3).padding(-5)
                Circle().trim(from: 0, to: min(1, max(0, progress)))
                    .stroke(Color.current, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(-5)
                    .animation(reduced ? nil : .spring(duration: 0.4), value: progress)
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension ModelRecord {
    var specialty: String {
        switch id {
        case "smollm2-360m": mac("Quick replies with very little memory.")
        case "smolvlm-500m": mac("Ask short questions about a picture.")
        case "gemma-3-4b-vision": mac("Explore photos and describe details.")
        case "gemma-4-e2b": mac("Plan your day and work through longer questions.")
        case "llama-3.2-1b": mac("Short summaries and simple rewrites.")
        case "llama-3.2-3b": mac("Draft messages and organize notes.")
        case "qwen3-1.7b": mac("Everyday writing, calendar and reminders.")
        case "qwen3-4b": mac("Coding, reasoning and planning your day.")
        default: dayAccess().label
        }
    }
}
