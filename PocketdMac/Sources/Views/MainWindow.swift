import PocketdKit
import StoreKit
import SwiftUI

/// The main window: the server's places and the conversations on the left, one of them on the right.
struct MainWindow: View {
    /// The shortest and narrowest it goes: the request log's columns all fit, and a page of cards is still a page.
    static let smallest = CGSize(width: 860, height: 540)

    @Environment(AppState.self) private var app
    @Environment(ProStore.self) private var pro: ProStore?
    @Environment(\.openWindow) private var openWindow
    @Environment(\.requestReview) private var requestReview
    @State private var offered: AppState.ProRequest?
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var previousColumns: NavigationSplitViewVisibility = .all
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        @Bindable var app = app
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 228, max: 320)
        } detail: {
            detail
                .navigationSplitViewColumnWidth(min: 520, ideal: 820)
        }
        .frame(minWidth: Self.smallest.width, minHeight: Self.smallest.height)
        .disabled(app.erasing)
        .onChange(of: app.desk, initial: true) { _, desk in
            if desk { previousColumns = columns }
            withAnimation(reduced ? nil : .spring(duration: 0.45)) { columns = desk ? .detailOnly : previousColumns }
        }
        .onChange(of: app.place) { _, place in if place != .server { app.desk = false } }
        .onAppear { app.openMain = { [openWindow] in openWindow(id: "main") } }
        .onChange(of: app.usage.reviewDue && !app.chat.isReplying) { _, ready in
            #if !DEBUG
            guard ready, !app.showWelcome, app.proRequest == nil, NSApp.isActive else { return }
            requestReview()
            app.usage.askedForReview()
            #endif
        }
        .tint(Color.pd.accent)
        .sheet(isPresented: Binding(get: { app.showWelcome }, set: { if !$0 && app.replaying { app.finishWelcome() } })) {
            WelcomeView().interactiveDismissDisabled(!app.replaying)
        }
        .sheet(item: $app.proRequest, onDismiss: afterPro) { request in
            if let pro { ProSheetHost(pro: pro, feature: request.feature).onAppear { offered = request } }
        }
    }

    /// The sheet has gone, so what it was asked for can happen without racing it.
    private func afterPro() {
        guard let offered else { return }
        self.offered = nil
        if let pro { app.isPro = pro.isPro }
        app.proSheetClosed(offered)
    }

    @ViewBuilder
    private var detail: some View {
        switch app.place {
        case .today: TodayView()
        case .routines: RoutinesView()
        case .server: ServerView()
        case .brains: BrainsView()
        case .requests: RequestsView()
        case .chat: ChatView()
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @Environment(AppState.self) private var app
    @State private var search = ""
    @State private var renaming: ChatModel.Summary?
    @State private var newTitle = ""
    @State private var deleting: ChatModel.Summary?

    enum Row: Hashable {
        case server, brains, requests, newChat, today, routines
        case chat(UUID)
    }

    private var selection: Binding<Row?> {
        Binding(
            get: {
                switch app.place {
                case .today: .today
                case .routines: .routines
                case .server: .server
                case .brains: .brains
                case .requests: .requests
                case .chat: app.chat.summaries.contains { $0.id == app.chat.currentID } ? .chat(app.chat.currentID) : .newChat
                }
            },
            set: { row in
                switch row {
                case .today?: app.place = .today
                case .routines?: app.place = .routines
                case .server?: app.place = .server
                case .brains?: app.place = .brains
                case .requests?: app.place = .requests
                case .newChat?: app.chat.startNew(); app.place = .chat
                case let .chat(id)?: app.chat.open(id); app.place = .chat
                case nil: break
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            history
            SidebarModel()
        }
    }

    private var history: some View {
        List(selection: selection) {
            Section {
                Label {
                    HStack {
                        Text(mac("Server"))
                        Spacer(minLength: 0)
                        StatusDot(kind: app.server.dot)
                    }
                } icon: { Image(systemName: "antenna.radiowaves.left.and.right") }
                .tag(Row.server)
                .accessibilityValue(app.server.summary)

                Label {
                    HStack {
                        Text(mac("Brains"))
                        Spacer(minLength: 0)
                        if let fraction = downloading {
                            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                                .font(Font.pd.secondary.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                } icon: { Image(systemName: "brain") }
                .tag(Row.brains)

                Label(mac("Requests"), systemImage: "list.bullet.rectangle")
                    .badge(app.server.requests.count)
                    .tag(Row.requests)
                Label(String(localized: "Today"), systemImage: "sun.max").tag(Row.today)
                Label(String(localized: "Routines"), systemImage: "alarm").tag(Row.routines)
            }

            Section(mac("Chats")) {
                if search.isEmpty {
                    Label(mac("New Chat"), systemImage: "square.and.pencil").tag(Row.newChat)
                }
            }
            ForEach(ChatDays.group(app.chat.matches(search))) { group in
                Section(group.title) {
                    ForEach(group.chats) { chat in row(chat) }
                }
            }
            if !search.isEmpty, app.chat.matches(search).isEmpty {
                Text(mac("No chats match."))
                    .font(Font.pd.secondary)
                    .foregroundStyle(.secondary)
                    .selectionDisabled()
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $search, placement: .sidebar, prompt: Text(mac("Search chats")))
        .onDeleteCommand {
            if case .chat(let id)? = selection.wrappedValue { deleting = app.chat.summaries.first { $0.id == id } }
        }
        .alert(mac("Rename Chat"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(String(localized: "Name"), text: $newTitle)
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Rename")) { if let renaming { app.chat.rename(renaming.id, to: newTitle) } }
        }
        .confirmationDialog(
            deleting.map { mac("Delete “\($0.title)”?") } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { chat in
            Button(String(localized: "Delete"), role: .destructive) { Task { await app.chat.delete(chat.id) } }
        } message: { _ in
            Text(mac("This can't be undone."))
        }
    }

    private func row(_ chat: ChatModel.Summary) -> some View {
        HStack(spacing: PDSpacing.xs) {
            Text(chat.title).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if app.chat.replyingID == chat.id {
                ProgressView().controlSize(.mini).accessibilityLabel(String(localized: "Answering…"))
            } else if chat.hasDraft {
                Image(systemName: "pencil").imageScale(.small).foregroundStyle(.secondary).accessibilityLabel(mac("Has a draft"))
            }
        }
        .tag(Row.chat(chat.id))
        .help(chat.title)
        .contextMenu {
            Button(mac("Rename…")) { newTitle = chat.title; renaming = chat }
            Button(mac("Copy as Markdown")) { copy(chat.id) }
            Divider()
            Button(mac("Delete…"), role: .destructive) { deleting = chat }
        }
    }

    private func copy(_ id: UUID) {
        guard let conversation = app.chat.conversation(id) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(TranscriptText.markdown(conversation, brain: conversation.modelID.map(app.brains.name)), forType: .string)
    }

    private var downloading: Double? {
        let active = app.brains.transfers.values.filter(\.isActive)
        guard !active.isEmpty else { return nil }
        return active.map(\.fraction).reduce(0, +) / Double(active.count)
    }
}

private struct SidebarModel: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovering = false

    var body: some View {
        let brains = app.brains
        let incoming = brains.transfers.values.filter(\.isActive).sorted { $0.id < $1.id }.first
        let id = incoming?.id ?? brains.effective?.modelID
        HStack(spacing: 8) {
            Button { app.place = .brains } label: {
                HStack(spacing: 10) {
                    if let id { BrainPortrait(id: id, size: 32, progress: incoming?.fraction) }
                    else { BrandMark(size: 31) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(id.map(brains.name) ?? String(localized: "Choose a local brain"))
                            .font(.system(size: 12, weight: .medium)).lineLimit(2).truncationMode(.middle)
                        if let incoming {
                            Text(incoming.fraction.formatted(.percent.precision(.fractionLength(0))))
                                .monospacedDigit().foregroundStyle(Color.pd.accent)
                        } else if let id {
                            Text(id == ModelRecord.builtInID ? BuiltInWords.provider :
                                 (brains.readsDay ? DayAccess.readsYourDay.label : DayAccess.chatOnly.label))
                                .font(.caption).foregroundStyle(Color.pd.inkSecondary).lineLimit(2)
                        }
                    }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(PressStyle()).help(mac("Brains"))
            SettingsLink { Label(mac("Settings…"), systemImage: "gearshape") }
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Color.pd.inkSecondary)
        }
        .padding(11)
        .background(Color.pd.card.opacity(hovering ? 0.86 : 0.46), in: RoundedRectangle(cornerRadius: 14))
        .onHover { hovering = $0 }.animation(reduced ? nil : .spring(duration: 0.21), value: hovering)
        .padding(10)
    }
}

// MARK: - The server in a word

extension ServerModel {
    var dot: StatusDot.Kind {
        if problem != nil || (isRunning && condition != .ok) { return .trouble }
        switch state {
        case .running: return .on
        case .starting: return .busy
        case .stopped, .failed: return .off
        }
    }

    /// One line, the same wherever the server is mentioned.
    var summary: String {
        if problem != nil { return String(localized: "Couldn't start") }
        if isRunning, let sentence = condition.macSentence { return sentence }
        switch state {
        case .running: return allowsOtherDevices ? mac("On for this Mac and your network") : mac("On for this Mac")
        case .starting: return String(localized: "Starting…")
        case .stopped, .failed: return String(localized: "Off")
        }
    }
}
