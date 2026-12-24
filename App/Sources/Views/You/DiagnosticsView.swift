import PocketdKit
import SwiftUI
import UIKit

/// The copyable log, and a plain statement of what is in it.
///
/// The sentence at the top is doing real work rather than reassuring: this
/// screen exists to be copied into a conversation with somebody else, and a
/// person deciding whether to paste it is entitled to know what they are
/// pasting without reading two hundred lines first. The claim it makes is
/// enforced by `DiagnosticEvent` being a closed enum with nowhere to put a
/// title, a prompt or an answer — not by this view filtering anything.
struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model
    @Environment(ToastCenter.self) private var toasts

    @State private var text = ""
    @State private var copied = false

    var body: some View {
        YouDetailScreen(
            title: String(localized: "Diagnostics", comment: "Screen title · DiagnosticsView"),
            subtitle: String(localized: "What Pocketd has been doing, in order. Copy it if something goes wrong and you want to show someone.", comment: "Screen subtitle · DiagnosticsView")
        ) {
            YouSection(
                String(localized: "What is in it", comment: "Section heading in settings · DiagnosticsView"),
                footnote: String(localized: "Brain loads, permission answers, what Pocketd looked up and what failed. Never your calendar, reminders or health, or what you or Pocketd said.", comment: "Footnote under a settings section · DiagnosticsView")
            ) {
                HStack(spacing: PDSpacing.xs) {
                    PillButton(
                        title: copied ? String(localized: "Copied", comment: "Small button · DiagnosticsView") : String(localized: "Copy the log", comment: "Small button · DiagnosticsView"),
                        symbol: copied ? "checkmark" : "doc.on.doc"
                    ) {
                        copy()
                    }
                    .disabled(text.isEmpty)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, PDSpacing.xs)

                RowDivider(inset: 0)

                ActionRow(
                    symbol: "trash",
                    title: String(localized: "Clear the log", comment: "Button label · DiagnosticsView"),
                    detail: String(localized: "Starts it again, empty", comment: "Row description · DiagnosticsView"),
                    isDestructive: true
                ) {
                    DiagnosticLog.clear()
                    refresh()
                    toasts.show(String(localized: "Log cleared", comment: "Short toast message · DiagnosticsView"))
                }
            }

            YouSection(
                String(localized: "Log", comment: "Section heading in settings · DiagnosticsView"),
                footnote: String(localized: "Keeps the last \(Format.count(DiagnosticLog.capacity)) entries, so whatever just happened is always here.", comment: "Footnote under a settings section · DiagnosticsView")
            ) {
                if text.isEmpty {
                    Text("Nothing has been recorded yet.")
                        .font(Font.pd.secondary)
                        .foregroundStyle(Color.pd.inkSecondary)
                        .padding(.vertical, PDSpacing.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // Monospaced because the log is columns — a clock, an
                    // event, then numbers — and a proportional font turns
                    // scanning it into reading it.
                    MonoBlock(text: text)
                        .padding(.vertical, PDSpacing.xs)
                }
            }
        }
        // Rebuilt on appearance rather than observed. The log is written from
        // actors, tool bodies and background wakes, and making it observable
        // would put a SwiftUI invalidation on paths whose whole job is to not
        // cost anything. A screen someone opened to copy a log does not need to
        // update while they look at it.
        .onAppear(perform: refresh)
    }

    private func copy() {
        UIPasteboard.general.string = text
        model.record(.shareUsed(kind: .diagnostics))
        Haptics.success()
        copied = true
        toasts.show(String(localized: "Log copied", comment: "Short toast message · DiagnosticsView"))
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
    }

    private func refresh() {
        text = DiagnosticLog.export(
            environment: DiagnosticEnvironment.current(
                modelID: model.loadedModelID,
                contextTokens: model.configuration.maxContextTokens
            )
        )
    }
}

// MARK: - Previews

#Preview("Diagnostics light") {
    NavigationStack { DiagnosticsView() }
        .environment(AppModel())
        .environment(Navigator())
        .environment(ToastCenter())
}

#Preview("Diagnostics dark") {
    NavigationStack { DiagnosticsView() }
        .environment(AppModel())
        .environment(Navigator())
        .environment(ToastCenter())
        .preferredColorScheme(.dark)
}
