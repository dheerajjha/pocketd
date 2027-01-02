import PocketdKit
import SwiftUI

/// A saved card can show its contents. Only the live items and write ledger
/// supplied by a native read/write can enable actions on those contents.
struct AnswerDetails: View {
    @Environment(AppState.self) private var app
    let card: AnswerCard
    let prose: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = card.title {
                Label(title, systemImage: card.symbol ?? "checkmark.circle").font(.headline).foregroundStyle(Color.pd.accent)
            }
            if let lede = card.lede, lede != prose { Text(lede).textSelection(.enabled) }
            ForEach(Array(card.sections.enumerated()), id: \.offset) { _, section in
                switch section {
                case let .list(list):
                    if let heading = list.eyebrow { SectionLabel(heading) }
                    ForEach(Array(list.items.enumerated()), id: \.offset) { _, item in
                        if let reminder = item.reminder { TickRow(row: reminder, card: item) }
                        else { row(item) }
                    }
                case let .facts(facts):
                    ForEach(Array(facts.rows.enumerated()), id: \.offset) { _, fact in
                        LabeledContent(fact.label, value: fact.value ?? fact.accent ?? "")
                    }
                case let .steps(steps):
                    ForEach(Array(steps.steps.enumerated()), id: \.offset) { i, step in
                        Text("\(i + 1). \(step.title)"); if let line = step.detail { Text(line) }
                    }
                case let .metrics(metrics):
                    ForEach(Array(metrics.tiles.enumerated()), id: \.offset) { _, tile in LabeledContent(tile.caption, value: tile.value) }
                case let .empty(empty): Text(empty.text)
                case let .note(note): Text(note.text).font(.callout).foregroundStyle(Color.pd.inkSecondary)
                }
            }
            TimelineView(.periodic(from: .now, by: 2)) { clock in
                if let write = WriteUndo.offer(for: card, from: app.day.writes, now: clock.date),
                   app.day.connected.contains(write.kind == .event ? .calendar : .reminders) {
                    Button { Task { await app.day.undo(write) } } label: {
                        Label(String(localized: "Undo"), systemImage: "arrow.uturn.backward")
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ item: AnswerCard.Item) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let when = item.when {
                VStack(alignment: .leading, spacing: 3) {
                    Text(when.day)
                    Text([when.starts, when.ends].compactMap { $0 }.joined(separator: " – "))
                }.font(.callout.monospacedDigit()).foregroundStyle(Color.pd.accent)
            } else if let symbol = item.symbol {
                Image(systemName: symbol).foregroundStyle(Color.pd.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.text).fontWeight(.medium)
                if item.when == nil, let detail = item.detail { Text(detail).font(.callout).foregroundStyle(Color.pd.inkSecondary) }
            }
            Spacer(minLength: 0)
            if let accent = item.accent { Text(accent).font(.callout).foregroundStyle(Color.pd.accent) }
        }.textSelection(.enabled)
    }
}
