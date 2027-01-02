import SwiftUI

/// A brain's words, drawn: prose, lists, headings, quotes, and code with a button to copy it.
///
/// `MessageMarkdown`, the iPhone app's splitter, does the reading. It is written for text that is still arriving, so nothing
/// already on screen changes shape when the next word lands.
struct MessageBody: View, Equatable {
    let text: String
    var size: CGFloat = 15

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(MessageMarkdown.blocks(of: text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(for block: MessageBlock) -> some View {
        switch block {
        case let .paragraph(text):
            prose(text)
        case let .heading(level, text):
            Text(Self.inline(text, size: headingSize(level)))
                .font(.system(size: headingSize(level), weight: .semibold))
                .foregroundStyle(Color.pd.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
                .accessibilityAddTraits(.isHeader)
        case let .quote(text):
            prose(text, tint: .pd.inkSecondary)
                .padding(.leading, PDSpacing.s)
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(Color.pd.divider).frame(width: 3) }
        case let .list(_, items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: PDSpacing.xs) {
                        Text(item.marker)
                            .font(.system(size: size).monospacedDigit())
                            .foregroundStyle(Color.pd.inkTertiary)
                            .frame(minWidth: 16, alignment: .trailing)
                            .fixedSize()
                        prose(item.text)
                    }
                    .padding(.leading, CGFloat(item.depth) * 18)
                }
            }
        case let .code(language, code):
            CodeView(language: language, code: code, size: size)
        case .rule:
            Hairline()
        }
    }

    private func prose(_ text: String, tint: Color = .pd.ink) -> some View {
        Text(Self.inline(text, size: size))
            .font(.system(size: size))
            .foregroundStyle(tint)
            .lineSpacing(3.5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: size + 5
        case 2: size + 3
        default: size + 1
        }
    }

    private static func inline(_ markdown: String, size: CGFloat) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            // Full syntax turns line breaks into intents that Text drops.
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let source = MessageMarkdown.closingUnfinishedCode(markdown)
        var words = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(markdown)
        for run in words.runs where run.inlinePresentationIntent?.contains(.code) == true {
            words[run.range].font = .system(size: size - 1, design: .monospaced)
            words[run.range].backgroundColor = .pd.chip
        }
        return words
    }
}

private struct CodeView: View {
    let language: String?
    let code: String
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                MiniLabel(language ?? mac("Code"))
                Spacer(minLength: 0)
                CopyButton(help: String(localized: "Copy code")) { code }.buttonStyle(.borderless)
            }
            .padding(.leading, PDSpacing.s)
            .padding(.trailing, PDSpacing.xs)
            .padding(.vertical, 6)
            Hairline()
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code.isEmpty ? " " : code)
                    .font(.system(size: max(12, size - 1.5), design: .monospaced))
                    .foregroundStyle(Color.pd.ink)
                    .lineSpacing(3)
                    .fixedSize()
                    .padding(PDSpacing.s)
            }.environment(\.layoutDirection, .leftToRight)
        }
        .background(Color.pd.chip, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.pd.cardStroke, lineWidth: 1))
    }
}
