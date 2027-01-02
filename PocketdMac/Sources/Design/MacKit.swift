import SwiftUI
import PocketdKit

// The Mac's own pieces, on the shared palette and type scale (`Theme.swift`). The iPhone's are drawn for a thumb: 44-point
// rows, capsule buttons, a switch in every card. These are sized for a pointer, and leave buttons, pickers and switches to
// the system.

enum MacMetric {
    /// How wide a page of cards gets before the lines are too long to read.
    static let page: CGFloat = 960
    /// The same for a conversation.
    static let transcript: CGFloat = 886
    static let cardRadius: CGFloat = 14
    static let cardPadding: CGFloat = 18
    /// One height for the labels of buttons side by side, whose symbols are of different heights.
    static let buttonLabel: CGFloat = 16
}

/// A page of cards: a title, one grey sentence, whatever belongs beside them, and the cards.
struct Page<Accessory: View, Content: View>: View {
    let title: String
    var subtitle: String?
    var maxWidth: CGFloat = MacMetric.page
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PDSpacing.l) {
                HStack(alignment: .top, spacing: PDSpacing.m) {
                    VStack(alignment: .leading, spacing: PDSpacing.xxs) {
                        Text(title)
                            .font(Font.pd.title)
                            .foregroundStyle(Color.pd.ink)
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle {
                            Text(subtitle)
                                .font(Font.pd.body)
                                .foregroundStyle(Color.pd.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: PDSpacing.m)
                    accessory
                }
                .padding(.bottom, PDSpacing.xxs)
                content
            }
            .frame(maxWidth: maxWidth, alignment: .leading)
            .padding(.horizontal, PDSpacing.xl)
            .padding(.vertical, PDSpacing.xl)
            .frame(maxWidth: .infinity)
        }
        .background(Color.pd.canvas)
        // The page says its own name, so the toolbar above it says the app's.
        .navigationTitle("Pocketd")
    }
}

extension Page where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, accessory: { EmptyView() }, content: content)
    }
}

/// Something short in the middle of the window, for a place with nothing in it yet. It scrolls when the window is shorter
/// than it is, so it never decides how small the window can go.
struct CentredPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .padding(.horizontal, PDSpacing.xl)
                    .padding(.vertical, PDSpacing.m)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// The app's one container, at the Mac's size.
struct Card<Content: View>: View {
    var padding: CGFloat = MacMetric.cardPadding
    @ViewBuilder var content: Content

    var body: some View {
        PDCard(padding: padding, radius: MacMetric.cardRadius) { content }
    }
}

/// A list of rows in one card, hairlines between them.
struct RowCard<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    let data: Data
    @ViewBuilder var row: (Data.Element) -> Row

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(data) { element in
                    if element.id != data.first?.id { Hairline().padding(.leading, MacMetric.cardPadding) }
                    row(element)
                }
            }
        }
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Color.pd.divider).frame(height: 1).accessibilityHidden(true)
    }
}

/// A word in a tint: "In use", "Fits well", "Pro".
struct Tag: View {
    enum Kind { case plain, good, caution, accent }

    let text: String
    var kind: Kind = .plain
    var symbol: String?

    init(_ text: String, _ kind: Kind = .plain, symbol: String? = nil) {
        self.text = text
        self.kind = kind
        self.symbol = symbol
    }

    private var ink: Color {
        switch kind {
        case .plain: .pd.inkSecondary
        case .good: .pd.positive
        case .caution: .pd.caution
        case .accent: .pd.accent
        }
    }

    private var fill: Color {
        switch kind {
        case .plain: .pd.chip
        case .good: .pd.positiveSoft
        case .caution: .pd.cautionSoft
        case .accent: .pd.accentSoft
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text)
        }
        .font(Font.pd.secondary.weight(.medium))
        .foregroundStyle(ink)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(fill, in: Capsule(style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "Pro", beside something that needs Pocketd Pro, so it is known before the click.
struct ProTag: View {
    var body: some View {
        Tag(ProCopy.badge, .accent).accessibilityLabel(ProCopy.badgeSpoken)
    }
}

/// A state, as a dot and a word.
struct StatusDot: View {
    enum Kind { case on, off, busy, trouble }
    let kind: Kind

    var body: some View {
        Circle()
            .fill(fill)
            .overlay { if kind == .off { Circle().strokeBorder(Color.pd.inkTertiary, lineWidth: 1.5) } }
            .frame(width: 9, height: 9)
            .accessibilityHidden(true)
    }

    private var fill: Color {
        switch kind {
        case .on: .pd.positive
        case .off: .clear
        case .busy: .pd.accent
        case .trouble: .pd.caution
        }
    }
}

/// Copies, and says it did where the pointer already is.
struct CopyButton: View {
    var title: String?
    var help = String(localized: "Copy")
    var symbol = "doc.on.doc"
    let text: () -> String
    var copied: () -> Void = {}

    @State private var didCopy = false
    @State private var reset: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(text(), forType: .string) else { return }
            copied()
            didCopy = true
            reset?.cancel()
            reset = Task {
                guard (try? await Task.sleep(for: .seconds(1.4))) != nil else { return }
                didCopy = false
            }
        } label: {
            if let title {
                ZStack {
                    Label(title, systemImage: symbol).opacity(didCopy ? 0 : 1)
                    Label(String(localized: "Copied"), systemImage: "checkmark").opacity(didCopy ? 1 : 0)
                }.frame(minHeight: MacMetric.buttonLabel)
            } else {
                Image(systemName: didCopy ? "checkmark" : symbol)
                    .foregroundStyle(didCopy ? Color.pd.positive : Color.pd.inkSecondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
        }
        .animation(reduced ? nil : .spring(duration: 0.27), value: didCopy)
        .onDisappear { reset?.cancel(); didCopy = false }
        .help(help)
        .accessibilityLabel(didCopy ? String(localized: "Copied") : title ?? help)
    }
}

/// The one filled button on a sheet. The system's own puts white words on any tint, and on the palette's pale accent in
/// dark mode they can't be read.
struct FilledButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        let isLarge = controlSize == .large
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.pd.onPrimary)
            .padding(.horizontal, isLarge ? 26 : 12)
            .frame(minHeight: isLarge ? 32 : 24)
            .background(Color.pd.accent, in: RoundedRectangle(cornerRadius: isLarge ? 16 : 6, style: .continuous))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.8 : 1)
    }
}

/// Code, set to be read and copied. It wraps nowhere; long lines scroll.
struct CodeBlock: View {
    let text: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color.pd.ink)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize()
                .padding(PDSpacing.s)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pd.chip, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.pd.cardStroke, lineWidth: 1))
    }
}

/// One plain sentence that needs doing something about, and what to do.
struct Notice<Actions: View>: View {
    enum Kind { case info, caution }

    let kind: Kind
    let symbol: String
    let text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: PDSpacing.s) {
            Image(systemName: symbol)
                .foregroundStyle(kind == .caution ? Color.pd.caution : Color.pd.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(Font.pd.body)
                .foregroundStyle(Color.pd.ink)
                .fixedSize(horizontal: false, vertical: true)
                // A window asks how short it may get by offering no width at all. Without a least width the answer is
                // one letter a line, and the window grows to hold it.
                .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
            HStack(spacing: PDSpacing.xs) { actions }
                .fixedSize()
        }
        .padding(.horizontal, PDSpacing.m)
        .padding(.vertical, PDSpacing.s)
        .background(kind == .caution ? Color.pd.cautionSoft : Color.pd.accentSoft,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

extension Notice where Actions == EmptyView {
    init(kind: Kind, symbol: String, text: String) {
        self.init(kind: kind, symbol: symbol, text: text) { EmptyView() }
    }
}

/// The arc from the app's icon: a span between two points, with the live one at the top.
struct BrandMark: View {
    var size: CGFloat
    var ink: Color = .pd.ink
    var dot: Color = Color(red: 0, green: 0.76, blue: 0.86)

    var body: some View {
        Canvas { context, canvas in
            // Measured on the 1,024-point icon.
            let k = canvas.width / 804
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 110) * k, y: (y - 200) * k) }
            func circle(_ centre: CGPoint, _ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: centre.x - radius * k, y: centre.y - radius * k, width: radius * 2 * k, height: radius * 2 * k))
            }
            var arc = Path()
            arc.addArc(center: .zero, radius: 1, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            let span = arc.applying(CGAffineTransform(scaleX: 336 * k, y: 394 * k))
                .applying(CGAffineTransform(translationX: point(512, 700).x, y: point(512, 700).y))
            context.stroke(span, with: .color(ink), style: StrokeStyle(lineWidth: 70 * k))
            context.fill(circle(point(177, 700), 60), with: .color(ink))
            context.fill(circle(point(847, 700), 60), with: .color(ink))
            context.fill(circle(point(512, 300), 82), with: .color(dot))
        }
        .frame(width: size, height: size * 0.72)
        .accessibilityHidden(true)
    }
}
