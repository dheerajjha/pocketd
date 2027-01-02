import SwiftUI
import PocketdKit

/// Light caught by a stack of black glass rings. Each setup step rotates the
/// stack into a new shape. Everything comes to rest between actions.
struct Cover: View {
    var step: Int
    var pro = false
    var brain: String?
    var morning: Date = .now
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
                .opacity(pro ? 0.46 : step == 3 ? 0.16 : 1)
                if pro { DevicePair(ready: arrived || reduced) }
                else {
                    illustration.id(step)
                        .transition(reduced ? .identity : .scale(scale: 0.65).combined(with: .opacity))
                }
            }
            .frame(width: 260)
            .scaleEffect(arrived || reduced ? 1 : 0.78)
            .animation(reduced ? nil : .spring(duration: 0.68, bounce: 0.21), value: arrived)
            .animation(reduced ? nil : .spring(duration: 0.72, bounce: 0.12), value: step)
            .offset(y: -18)
            .accessibilityHidden(true)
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

    @ViewBuilder private var illustration: some View {
        switch Intro.Screen(rawValue: step) {
        case .brain:
            ZStack {
                BrainPortrait(id: "smolvlm-500m", size: 73).offset(x: -67, y: 42)
                BrainPortrait(id: "gemma-4-e2b", size: 77).offset(x: 66, y: 27)
                if let brain {
                    BrainPortrait(id: brain, size: 124).shadow(color: .black.opacity(0.4), radius: 8, y: 7).offset(y: -20)
                        .id(brain).transition(reduced ? .identity : .scale.combined(with: .opacity))
                }
            }.animation(reduced ? nil : .spring(duration: 0.4), value: brain)
        case .connect:
            ZStack {
                VStack(spacing: 8) {
                    HStack(spacing: 39) {
                        ForEach(0..<2, id: \.self) { _ in Capsule().fill(Color.current).frame(width: 7, height: 17) }
                    }
                    Text(Date.now, format: .dateTime.day()).font(.system(size: 43, weight: .semibold, design: .rounded))
                }
                .frame(width: 112, height: 120).background(Color.obsidian, in: RoundedRectangle(cornerRadius: 23))
                .overlay(RoundedRectangle(cornerRadius: 23).stroke(Color.current.opacity(0.8)))
                .rotationEffect(.degrees(-12)).offset(x: -32, y: -34)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(0..<3, id: \.self) { i in
                        HStack(spacing: 9) {
                            Image(systemName: i == 0 ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.obsidian)
                            Capsule().fill(Color.obsidian.opacity(i == 0 ? 0.46 : 0.84)).frame(width: [49, 63, 42][i], height: 5)
                        }
                    }
                }.padding(15).background(LinearGradient(colors: [.white, .current], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 20))
                    .rotationEffect(.degrees(10)).shadow(radius: 11).offset(x: 39, y: 49)
            }.foregroundStyle(.white)
        case .everyMorning:
            VStack(spacing: 12) {
                DayHorizon(date: morning).frame(width: 288, height: 160)
                Text(Format.time(morning)).font(.system(size: 32, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(.white)
            }
        case .allSet:
            medallion.overlay {
                Image(systemName: "checkmark").font(.system(size: 62, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.current).shadow(color: .current.opacity(0.52), radius: 16)
            }
        default:
            medallion.overlay { BrandMark(size: 85, ink: .white, dot: .current).shadow(color: .current.opacity(0.42), radius: 14) }
        }
    }

    private var medallion: some View {
        Circle().fill(RadialGradient(colors: [Color(red: 0, green: 0.27, blue: 0.34), .obsidian],
                                     center: .top, startRadius: 1, endRadius: 121))
            .frame(width: 143, height: 143)
            .overlay(Circle().strokeBorder(LinearGradient(colors: [.current, .white.opacity(0.2), .current.opacity(0.45)],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.4))
            .shadow(color: .obsidian, radius: 10, y: 10)
    }
}

/// The two platforms covered by one purchase. The light comes on once at
/// presentation; the illustration has no simulated requests or connection data.
private struct DevicePair: View {
    var ready: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ZStack {
            ArcLight(level: ready ? 1 : 0, reach: 0.32).frame(width: 215, height: 134).offset(y: -70)
                .animation(reduced ? nil : .spring(duration: 0.86, bounce: 0.06), value: ready)
            VStack(spacing: 2) {
                display(width: 157, height: 102, radius: 10)
                    .overlay { BrandMark(size: 62, ink: .white, dot: .current).shadow(color: .current, radius: 12) }
                Capsule().fill(LinearGradient(colors: [.gray, .white, .gray], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 180, height: 5)
            }.offset(x: -22, y: ready ? 37 : 56)
            display(width: 64, height: 116, radius: 13)
                .overlay {
                    VStack(spacing: 10) {
                        Capsule().frame(width: 18, height: 5)
                        Spacer(minLength: 0)
                        Capsule().fill(Color.current).frame(width: 27, height: 8).offset(x: 7)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(0..<3, id: \.self) { n in Capsule().fill(.white.opacity(0.85)).frame(width: n == 2 ? 24 : 37, height: 3) }
                        }
                        Spacer(minLength: 0)
                        Capsule().fill(.white.opacity(0.76)).frame(width: 21, height: 2)
                    }.padding(.vertical, 7)
                }.shadow(color: .black, radius: 7).rotationEffect(.degrees(ready ? 6 : 15))
                .offset(x: 70, y: ready ? 48 : 75)
        }.foregroundStyle(Color.black).environment(\.layoutDirection, .leftToRight)
            .animation(reduced ? nil : .spring(duration: 0.6, bounce: 0.17), value: ready)
    }

    private func display(width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(LinearGradient(colors: [Color(red: 0.045, green: 0.24, blue: 0.29), .obsidian], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(Color.black, lineWidth: 6))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.88), .current, .white.opacity(0.43)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.6))
            .frame(width: width, height: height)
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
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.76)
            .scaleEffect(!reduced && configuration.isPressed ? 0.97 : 1)
            .animation(reduced ? nil : .spring(duration: 0.22), value: configuration.isPressed)
    }
}
