import PocketdKit
import SwiftUI

/// What the server has been asked since Pocketd opened, by this Mac's apps and by other devices.
struct RequestsView: View {
    @Environment(AppState.self) private var app
    @State private var filter = Filter.all
    @State private var order = [KeyPathComparator(\RequestLogEntry.date, order: .reverse)]
    @State private var columns = TableColumnCustomization<RequestLogEntry>()
    private static let speed = "speed"

    enum Filter: String, CaseIterable, Identifiable {
        case all, questions, problems
        var id: String { rawValue }
        var label: String {
            switch self { case .all: mac("All"); case .questions: mac("Questions"); case .problems: mac("Problems") }
        }

        func includes(_ entry: RequestLogEntry) -> Bool {
            switch self {
            case .all: true
            case .questions: entry.isQuestion
            case .problems: entry.outcomeIsTrouble
            }
        }
    }

    private var rows: [RequestLogEntry] {
        app.server.requests.filter(filter.includes).sorted(using: order)
    }

    var body: some View {
        VStack(spacing: 0) {
            if app.server.requests.isEmpty {
                empty
            } else {
                TrafficHeader().padding(16)
                table
            }
            if app.server.canUndoClear {
                Notice(kind: .info, symbol: "checkmark.circle", text: String(localized: "Log cleared")) {
                    Button(String(localized: "Undo")) { app.server.undoClear() }.keyboardShortcut("z")
                        .accessibilityIdentifier("requests.undo")
                }.padding(14)
            }
        }
        .background(Color.pd.canvas)
        .navigationTitle(mac("Requests"))
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker(String(localized: "Show"), selection: $filter) { ForEach(Filter.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented)
                    .disabled(app.server.requests.isEmpty)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(String(localized: "Clear"), systemImage: "trash") { Task { await app.server.clearRequests(allowUndo: true) } }
                    .help(String(localized: "Clear the list"))
                    .accessibilityIdentifier("requests.clear")
                    .disabled(app.server.requests.isEmpty || app.server.isAnswering)
            }
        }
    }

    private var table: some View {
        @Bindable var server = app.server
        return VStack(spacing: 0) {
            Table(rows, selection: $server.selectedRequest, sortOrder: $order, columnCustomization: $columns) {
                TableColumn(String(localized: "Time"), value: \.date) { entry in
                    Text(entry.date, format: .dateTime.hour().minute().second()).monospacedDigit()
                }
                .width(min: 60, ideal: 82, max: 120)
                TableColumn(mac("Request"), value: \.requestLabel) { Text($0.requestLabel).help($0.path) }
                    .width(min: 54, ideal: 60)
                TableColumn(mac("Result"), value: \.outcomeText) { entry in
                    HStack(spacing: 5) {
                        Circle().fill(tint(entry)).frame(width: 7, height: 7).accessibilityHidden(true)
                        Text(entry.outcomeText)
                    }
                }
                .width(min: 80, ideal: 114)
                TableColumn(mac("From"), value: \.source) { Text($0.source).monospacedDigit() }
                    .width(min: 60, ideal: 88)
                TableColumn(String(localized: "Brain")) { entry in
                    let name = server.modelID(for: entry).map(app.brains.name)
                    Text(name ?? "—").lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(name == nil ? .secondary : .primary).help(name ?? "")
                }
                    .width(min: 60, ideal: 106)
                TableColumn(mac("Tokens a second")) { entry in Text(entry.speedText ?? "—").monospacedDigit().foregroundStyle(entry.speedText == nil ? .secondary : .primary) }
                    .width(min: 60, ideal: 104)
                    .customizationID(Self.speed)
                TableColumn(mac("Took")) { entry in Text(entry.durationText ?? "—").monospacedDigit().foregroundStyle(entry.durationText == nil ? .secondary : .primary) }
                    .width(min: 36, ideal: 42)
            }
            .scrollContentBackground(.hidden)
            .onChange(of: filter) { _, filter in
                if !rows.contains(where: { $0.id == server.selectedRequest }) { server.selectedRequest = nil }
            }
            .alternatingRowBackgrounds(.disabled)
            .environment(\.defaultMinListRowHeight, 32)
            // The one column a narrow window can do without. The header's own menu still shows and hides it.
            .onGeometryChange(for: Bool.self) { $0.size.width >= 740 } action: { columns[visibility: Self.speed] = $0 ? .visible : .hidden }
            .overlay {
                if rows.isEmpty {
                    Text(filter == .problems ? mac("No problems.") : mac("No questions yet.")).foregroundStyle(Color.pd.inkSecondary)
                }
            }
            Hairline()
            detail
        }
    }

    /// The wire's account of the row that is selected. The table says the same thing in words.
    private var detail: some View {
        HStack(spacing: PDSpacing.m) {
            if let entry = app.server.requests.first(where: { $0.id == app.server.selectedRequest }) {
                Text(verbatim: "\(entry.method) \(entry.path)")
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                if entry.statusCode != 0 { Text(verbatim: "\(entry.statusCode)").monospacedDigit() }
                if let tokens = entry.tokenText { Text(mac("\(tokens), estimated")) }
                if entry.streamed { Text(mac("Streamed")) }
                Spacer(minLength: 0)
            } else {
                Text(mac("Kept in memory only, and gone when Pocketd closes. What was asked and answered is never listed."))
                Spacer(minLength: 0)
            }
        }
        .font(Font.pd.secondary)
        .foregroundStyle(Color.pd.inkSecondary)
        .lineLimit(3)
        .padding(.horizontal, PDSpacing.m)
        .padding(.vertical, 9)
        .frame(minHeight: 33)
    }

    private func tint(_ entry: RequestLogEntry) -> Color {
        if entry.outcome == nil { return .pd.accent }
        if entry.outcomeIsTrouble { return .pd.caution }
        return entry.statusCode < 300 ? .pd.positive : .pd.inkTertiary
    }

    private var empty: some View {
        CentredPage {
            ContentUnavailableView {
                ArcLight(level: app.server.isRunning ? 1 : 0).frame(width: 344, height: 122)
                    .background { NightSurface(lit: app.server.isRunning) }.clipShape(RoundedRectangle(cornerRadius: 22))
                Text(String(localized: "Nothing has asked yet.")).font(.title2.bold())
            } description: {
                Text(app.server.isRunning
                     ? mac("Requests from your apps and devices show up here as they arrive.")
                     : mac("Turn on the server, and requests from your apps and devices show up here."))
            } actions: {
                if app.server.isRunning { ExamplesButton().buttonStyle(FilledButtonStyle()).controlSize(.large) }
                else { Button(mac("Go to Server")) { app.place = .server }.buttonStyle(FilledButtonStyle()).controlSize(.large) }
            }
        }
    }
}

private struct TrafficHeader: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let questions = app.server.requests.filter(\.isQuestion)
        let latest = questions.first(where: { $0.id == app.server.traffic.request && $0.statusCode == 0 }) ?? questions.first
        HStack(spacing: 18) {
            ArcLight(level: app.server.isRunning ? 1 : 0, flight: app.server.traffic.flight)
                .frame(width: 148, height: 68)
            VStack(alignment: .leading, spacing: 5) {
                Text(latest?.outcomeText ?? app.server.summary).font(.title2.weight(.semibold))
                if let latest {
                    Text(latest.source + "  ·  " + latest.wire).foregroundStyle(Color.current).monospacedDigit()
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Format.count(questions.count)).font(.system(size: 26, weight: .medium, design: .rounded)).monospacedDigit()
                Text(mac("Questions")).font(.callout).foregroundStyle(.white.opacity(0.75))
            }
        }.foregroundStyle(.white).padding(.horizontal, 22).padding(.vertical, 12)
            .background { NightSurface(lit: app.server.isRunning) }.clipShape(RoundedRectangle(cornerRadius: 17))
    }
}
