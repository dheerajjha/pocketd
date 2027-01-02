import SwiftUI

/// Light caught by a stack of black glass rings. Each setup step rotates the
/// stack into a new shape. Everything comes to rest between actions.
struct Cover: View {
    var step: Int
    var pro = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var arrived = false

    var body: some View {
        ZStack {
            NightSurface()
            ZStack {
                Circle().fill(Color.current.opacity(0.17)).frame(width: 148, height: 148).blur(radius: 48)
                ForEach(0..<21, id: \.self) { index in
                    let f = CGFloat(index) / 20
                    Ellipse()
                        .stroke(AngularGradient(colors: [.current.opacity(0.12), .current.opacity(0.9),
                                                         .white.opacity(0.5), .current.opacity(0.04), .current.opacity(0.12)], center: .center),
                                lineWidth: index == 20 ? 1.1 : 0.65)
                        .frame(width: 300 + f * 80, height: 123 + f * 48)
                        .rotationEffect(.degrees(-26 + Double(step) * 8 + Double(index) * (pro ? 3.2 : 1.22)))
                }
                Circle().fill(RadialGradient(colors: [Color(red: 0, green: 0.27, blue: 0.34), .obsidian],
                                             center: .top, startRadius: 1, endRadius: 121))
                    .frame(width: 143, height: 143)
                    .overlay(Circle().strokeBorder(LinearGradient(colors: [.current, .white.opacity(0.2), .current.opacity(0.45)],
                                                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.4))
                    .shadow(color: .obsidian, radius: 10, y: 10)
                BrandMark(size: 85, ink: .white, dot: .current).shadow(color: .current.opacity(0.42), radius: 14)
            }
            .frame(width: 260)
            .scaleEffect(arrived || reduced ? 1 : 0.78)
            .animation(reduced ? nil : .spring(duration: 0.68, bounce: 0.21), value: arrived)
            .animation(reduced ? nil : .spring(duration: 0.72, bounce: 0.12), value: step)
            .offset(y: -18)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(verbatim: "Pocketd").font(.system(size: 20, weight: .semibold))
                    if pro {
                        Text(verbatim: "PRO").font(.system(size: 11, weight: .heavy)).tracking(1)
                            .foregroundStyle(Color.obsidian).padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.current, in: Capsule())
                    }
                }
                Spacer()
                if pro {
                    Text(verbatim: "macOS  +  iOS").font(.system(size: 16, weight: .semibold))
                    Text(mac("One purchase covers Pocketd on your Mac and your iPhone."))
                        .font(.callout).foregroundStyle(Color.current).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(verbatim: "Ollama  +  OpenAI").font(.system(size: 15, weight: .medium))
                    Text(mac("On your Mac")).font(.system(size: 13)).foregroundStyle(Color.current)
                }
            }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }
        .frame(width: 260).clipped().onAppear { arrived = true }
    }
}

struct CommitStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold))
            .padding(.vertical, 11).padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 42)
            .foregroundStyle(Color.obsidian)
            .background(Color.current, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.46)
            .scaleEffect(!reduced && configuration.isPressed ? 0.97 : 1)
            .animation(reduced ? nil : .spring(duration: 0.22), value: configuration.isPressed)
    }
}
