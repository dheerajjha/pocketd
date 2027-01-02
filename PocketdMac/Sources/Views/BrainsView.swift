import PocketdKit
import SwiftUI

/// The brains on this Mac, the ones worth getting, and what this Mac has room for.
struct BrainsView: View {
    @Environment(AppState.self) private var app
    @State private var search = ""
    @State private var hub = HubModel()
    @State private var removing: ModelRecord?
    @State private var removalFailed = false
    @State private var choosingCloud = false
    private var brains: BrainLibrary { app.brains }

    init(hub: HubModel = HubModel(), search: String = "") {
        _hub = State(initialValue: hub)
        _search = State(initialValue: search)
    }

    var body: some View {
        Page(title: mac("Brains")) {
            VStack(alignment: .trailing, spacing: 3) {
                Text(String(localized: "Estimated model memory")).font(.caption).foregroundStyle(Color.pd.inkSecondary)
                Text(verbatim: "\(memoryText(brains.residentBytes ?? 0)) / \(memoryText(brains.budget.usableBytes))")
                    .font(.system(size: 15, weight: .medium, design: .rounded)).monospacedDigit()
            }.help(memoryText(brains.budget.physicalMemoryBytes) + " · " + String(localized: "Memory"))
        } content: {
            if search.trimmingCharacters(in: .whitespaces).isEmpty {
                library
            } else {
                HubResults(hub: hub, search: search) { search = "" }
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search Hugging Face")
        .task(id: app.isPro ? search : "") {
            // Searching is "Any brain", so it asks for Pro before anything is sent.
            guard app.isPro, !search.isEmpty else { return }
            await hub.search(search, budget: brains.budget)
        }
        .confirmationDialog(
            removing.map { String(localized: "Remove \($0.displayName)?") } ?? "",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { record in
            Button(String(localized: "Remove"), role: .destructive) { Task { removalFailed = !(await brains.delete(record.id)) } }
        } message: { record in
            Text(mac("Frees \(byteText(record.totalDownloadBytes)) on this Mac. You can download it again."))
        }
        .alert(String(localized: "That didn't work."), isPresented: $removalFailed) { Button(String(localized: "Close")) {} }
        .confirmationDialog(AppleCloudStatus.title, isPresented: $choosingCloud, titleVisibility: .visible) {
            Button(String(localized: "Use")) { brains.use(.privateCloudCompute) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { Text(AppleCloudStatus.detail) }
    }

    private var featured: ModelRecord? {
        brains.toDownload.first(where: { brains.transfers[$0.id]?.isActive == true }) ?? brains.preferredDownload ?? brains.recommended
    }

    @ViewBuilder
    private var library: some View {
        if let featured {
            BrainSpotlight(record: featured)
        }
        if !brains.hasLoaded {
            Card {
                HStack(spacing: PDSpacing.s) {
                    ProgressView().controlSize(.small)
                    Text(mac("Checking the files…")).font(Font.pd.body).foregroundStyle(Color.pd.inkSecondary)
                }
            }
        }
        if brains.cloud.isListed || brains.choice == .privateCloudCompute {
            Card {
                HStack(spacing: 16) {
                    Image(systemName: "cloud").font(.title).foregroundStyle(Color.pd.accent)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(AppleCloudStatus.title).font(.headline)
                        Text(AppleCloudStatus.detail).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Text(brains.cloud.statusLine).foregroundStyle(Color.pd.inkSecondary)
                    }
                    Spacer()
                    if brains.effective == .privateCloudCompute { Tag(String(localized: "In use"), .good) }
                    else { Button(String(localized: "Use")) { choosingCloud = true }.disabled(!brains.cloud.canChoose) }
                }
            }
        }
        if BuiltInWords.isListed(brains.builtInAvailability) || !brains.onThisMac.isEmpty {
            section(mac("On this Mac")) {
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        if BuiltInWords.isListed(brains.builtInAvailability) {
                            BuiltInRow()
                            if !brains.onThisMac.isEmpty { Hairline().padding(.leading, MacMetric.cardPadding) }
                        }
                        ForEach(brains.onThisMac) { record in
                            if record.id != brains.onThisMac.first?.id { Hairline().padding(.leading, MacMetric.cardPadding) }
                            BrainRow(record: record) { removing = record }
                        }
                    }
                }
            }
        }
        let other = brains.toDownload.filter { $0.id != featured?.id || (brains.transfers[$0.id] != nil && brains.transfers[$0.id]?.isActive == false) }
        if !other.isEmpty {
            section(String(localized: "To download")) {
                RowCard(data: other) { BrainRow(record: $0) }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: PDSpacing.xs) {
            SectionLabel(title).padding(.horizontal, PDSpacing.xxs)
            content()
        }
    }
}

// MARK: - Current brain or transfer

/// How much of this Mac a brain may have, and how much the one in memory has now.
private struct BrainSpotlight: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    let record: ModelRecord
    private var brains: BrainLibrary { app.brains }
    private var transfer: ModelTransfer? { brains.transfers[record.id] }

    var body: some View {
        HStack(spacing: 24) {
            BrainPortrait(id: record.id, size: 101, progress: transfer?.fraction)
                .shadow(color: .current.opacity(0.3), radius: 20).id(record.id)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            VStack(alignment: .leading, spacing: 6) {
                Text(transfer != nil ? String(localized: "Download") : brains.isInstalled(record.id) ? mac("Server model") : Intro.Copy.recommended)
                    .foregroundStyle(Color.current).font(.callout.weight(.medium))
                Text(record.displayName).font(.system(size: 23, weight: .semibold)).lineLimit(2).truncationMode(.middle)
                Text(record.specialty).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                if let transfer, transfer.isActive {
                    ProgressStripe(fraction: transfer.fraction, height: 5, isIndeterminate: transfer.state == .waiting).padding(.vertical, 3)
                    if let now = transfer.progress {
                        Text(TransferLine.words(now)).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.8))
                    }
                } else {
                    Text([record.dayAccess().label, brains.fit(record).words, byteText(record.totalDownloadBytes)].joined(separator: "  ·  "))
                        .font(.callout.monospacedDigit()).foregroundStyle(Color.current).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 9) {
                if let transfer, transfer.isActive {
                    Text(transfer.fraction.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 28, weight: .medium, design: .rounded)).monospacedDigit()
                        .contentTransition(reduced ? .identity : .numericText())
                    Button(mac("Pause")) { Task { await brains.pause(record.id) } }.buttonStyle(LampButtonStyle())
                } else if brains.residentID != nil {
                    Button(mac("Free Memory")) { Task { await brains.freeMemory() } }.buttonStyle(LampButtonStyle())
                        .disabled(app.chat.isReplying || app.server.isAnswering)
                } else if brains.isInstalled(record.id) {
                    Button(String(localized: "Ask Pocketd")) { brains.use(.downloaded(id: record.id)); app.place = .chat }
                        .buttonStyle(LampButtonStyle())
                } else if brains.fit(record).isDownloadable {
                    Button(String(localized: "Download")) { app.get(record) }.buttonStyle(LampButtonStyle())
                        .accessibilityIdentifier("brain.get")
                }
            }.frame(maxWidth: 145)
        }.padding(.horizontal, 26).padding(.vertical, 22).foregroundStyle(.white)
            .background { NightSurface() }.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .environment(\.colorScheme, .dark)
            .animation(reduced ? nil : .spring(duration: 0.4), value: record.id)
    }
}

// MARK: - Rows

private struct BuiltInRow: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let availability = app.brains.builtInAvailability
        HStack(alignment: .center, spacing: PDSpacing.m) {
            BrainPortrait(id: ModelRecord.builtInID, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(BuiltInWords.title).font(Font.pd.rowTitle).foregroundStyle(Color.pd.ink)
                Text(BuiltInWords.detail(for: availability))
                    .font(Font.pd.secondary)
                    .foregroundStyle(Color.pd.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if app.brains.effective == .builtIn, availability == .available {
                Tag(mac("Used in chats"), .good, symbol: "checkmark")
            } else if availability == .available {
                Button(String(localized: "Use")) { app.brains.use(.builtIn) }
            } else if availability == .turnedOff {
                Button(mac("System Settings")) { SystemSettings.open(.appleIntelligence) }
            }
        }
        .padding(.horizontal, MacMetric.cardPadding)
        .padding(.vertical, PDSpacing.s)
        .accessibilityElement(children: .contain)
    }
}

/// One brain: what it is, whether it fits, and the one thing to do with it.
struct BrainRow: View {
    @Environment(AppState.self) private var app
    @State private var hovering = false
    let record: ModelRecord
    var remove: (() -> Void)?

    private var brains: BrainLibrary { app.brains }
    private var transfer: ModelTransfer? { brains.transfers[record.id] }
    private var isInstalled: Bool { brains.isInstalled(record.id) }
    private var isUnavailable: Bool { brains.unavailable.contains { $0.id == record.id } }
    private var fit: DeviceBudget.Fit { brains.fit(record) }

    var body: some View {
        VStack(alignment: .leading, spacing: PDSpacing.xs) {
            HStack(alignment: .center, spacing: PDSpacing.s) {
                BrainPortrait(id: record.id, size: 42, progress: transfer?.isActive == true ? transfer?.fraction : nil)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: PDSpacing.xs) {
                        Text(record.displayName)
                            .font(Font.pd.rowTitle)
                            .foregroundStyle(Color.pd.ink)
                            .lineLimit(2)
                            .truncationMode(.middle)
                        if !isInstalled, record.id == brains.recommended?.id { Image(systemName: "star.fill").foregroundStyle(Color.pd.accent).help(Intro.Copy.recommended) }
                        if record.declaredCapabilities.vision.isYes { Image(systemName: "photo").help(mac("Sees pictures")) }
                    }
                    Text(record.specialty)
                        .font(Font.pd.secondary)
                        .foregroundStyle(Color.pd.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(facts)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(fit.words).foregroundStyle(fit == .comfortable ? Color.pd.positive : fit == .tight ? Color.pd.caution : Color.pd.inkSecondary)
                        .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    Text(byteText(record.totalDownloadBytes)).foregroundStyle(Color.pd.inkSecondary)
                }.font(Font.pd.secondary.monospacedDigit()).frame(minWidth: 74, maxWidth: 108, alignment: .trailing)
                    .help(String(localized: "Estimated model memory") + ": " + memoryText(brains.memoryNeeded(record)))
                // One width for every row's control, so the words beside them line up down the list.
                control.frame(minWidth: 112, alignment: .trailing)
            }
            TransferLine(record: record)
        }
        .padding(.horizontal, MacMetric.cardPadding)
        .padding(.vertical, PDSpacing.s)
        .background(hovering ? Color.pd.accentSoft.opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .onHover { hovering = $0 }
        .contentShape(Rectangle())
        .contextMenu { menu }
        .accessibilityElement(children: .contain)
    }

    private var facts: String {
        var parts = [String]()
        if record.parameters != "—" { parts.append(record.parameters) }
        if record.quantization != "unknown" { parts.append(record.quantization) }
        parts.append(byteText(record.totalDownloadBytes))
        if isInstalled { parts.append(record.id) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var control: some View {
        if isUnavailable {
            Tag(String(localized: "Needs attention"), .caution)
        } else if brains.loadingID == record.id {
            HStack(spacing: PDSpacing.xs) {
                ProgressView().controlSize(.small)
                Text(mac("Loading")).font(Font.pd.secondary).foregroundStyle(Color.pd.inkSecondary)
            }
        } else if isInstalled {
            HStack(spacing: PDSpacing.xs) {
                if brains.effective == .downloaded(id: record.id) {
                    Tag(String(localized: "In use"), .good, symbol: "checkmark")
                } else {
                    Button(String(localized: "Use")) { brains.use(.downloaded(id: record.id)) }
                        .help(mac("Answers chats, and requests that don't name a brain"))
                }
                Menu { menu } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .menuIndicator(.hidden)
                    .tint(Color.pd.inkSecondary)
                    .fixedSize()
                    .accessibilityLabel(String(localized: "More options"))
            }
        } else {
            switch transfer?.state {
            case .waiting?, .running?:
                Button(mac("Pause")) { Task { await brains.pause(record.id) } }
            case .stopping?:
                ProgressView().controlSize(.small)
            case .paused?:
                Button(String(localized: "Resume")) { app.get(record) }
            case .failed?:
                Button(String(localized: "Try again")) { app.get(record) }
            case .finished?, nil:
                if fit.isDownloadable {
                    HStack(spacing: PDSpacing.xs) {
                        if brains.needsPro(record), !app.isPro { ProTag() }
                        Button(String(localized: "Get")) { app.get(record) }
                            .accessibilityLabel(String(localized: "Download \(record.displayName), \(byteText(record.totalDownloadBytes))"))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var menu: some View {
        if isInstalled || isUnavailable {
            if isInstalled { Button(String(localized: "Use this")) { brains.use(.downloaded(id: record.id)) } }
            Button(mac("Copy Identifier")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(record.id, forType: .string)
            }
            Button(mac("Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([brains.store.fileURL(for: record)])
            }
            Divider()
        }
        if let page = URL(string: "https://huggingface.co/\(record.repoID)") {
            Link(String(localized: "See it on Hugging Face"), destination: page)
        }
        if case .paused? = transfer?.state { Button(mac("Discard Download"), role: .destructive) { Task { await brains.discard(record.id) } } }
        if case .failed? = transfer?.state { Button(mac("Discard Download"), role: .destructive) { Task { await brains.discard(record.id) } } }
        if let remove { Button(mac("Remove…"), role: .destructive, action: remove) }
    }
}

/// What a download is doing, or what is wrong with a file, under the row it belongs to.
private struct TransferLine: View {
    @Environment(AppState.self) private var app
    let record: ModelRecord

    var body: some View {
        if let transfer = app.brains.transfers[record.id] {
            switch transfer.state {
            case .waiting: progress(transfer, words: String(localized: "Starting…"), indeterminate: true)
            case let .running(now): progress(transfer, words: Self.words(now), indeterminate: false)
            case .stopping: sentence(mac("Pausing…"))
            case let .paused(reason), let .failed(reason): sentence(reason)
            case .finished: EmptyView()
            }
        } else if app.brains.unavailable.contains(where: { $0.id == record.id }) {
            HStack(alignment: .firstTextBaseline, spacing: PDSpacing.s) {
                sentence(mac("Its file is missing or has changed since it was downloaded."))
                Button(String(localized: "Check again")) { Task { await app.brains.checkFiles() } }
                Button(String(localized: "Download again")) { app.brains.downloadAgain(record) }
            }
            .controlSize(.small)
        } else if let failure = app.brains.loadFailure, failure.id == record.id {
            sentence(failure.sentence, tint: .pd.caution)
        }
    }

    private func progress(_ transfer: ModelTransfer, words: String, indeterminate: Bool) -> some View {
        VStack(alignment: .leading, spacing: PDSpacing.xxs) {
            ProgressStripe(fraction: transfer.fraction, height: 4, isIndeterminate: indeterminate)
            sentence(words)
        }
        .padding(.top, 2)
    }

    private func sentence(_ text: String, tint: Color = .pd.inkSecondary) -> some View {
        Text(text)
            .font(Font.pd.secondary.monospacedDigit())
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "386 MB of 1.11 GB · 42 MB a second · about a minute left"
    static func words(_ now: DownloadProgress) -> String {
        var parts = ["\(byteText(now.receivedBytes)) / \(byteText(now.totalBytes))"]
        if let rate = now.bytesPerSecond, rate > 0 { parts.append("\(byteText(Int64(rate)))/s") }
        if let left = now.secondsRemaining, left > 0, left < 24 * 60 * 60 {
            parts.append(Duration.seconds(left).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)))
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Hugging Face

private struct HubResults: View {
    @Environment(AppState.self) private var app
    let hub: HubModel
    let search: String
    let clear: () -> Void

    var body: some View {
        if !app.isPro {
            panel(title: mac("Searching for more brains is part of Pocketd Pro."),
                  detail: mac("Your existing models and the recommended model are free.")) {
                Button(ProCopy.name) { app.withPro(.brains) {} }.buttonStyle(CommitStyle()).frame(maxWidth: 175)
            }
        } else {
            switch hub.results {
            case .idle:
                message("magnifyingglass", String(localized: "Type a family name."))
            case .searching:
                HStack(spacing: PDSpacing.s) {
                    ProgressView().controlSize(.small)
                    Text(mac("Searching Hugging Face…")).font(Font.pd.body).foregroundStyle(Color.pd.inkSecondary)
                }
                .padding(.vertical, PDSpacing.s)
            case let .nothing(term):
                message("questionmark.circle", String(localized: "Nothing for “\(term)”."))
            case let .failed(reason):
                panel(title: String(localized: "Search Hugging Face"), detail: reason) {
                    Button(String(localized: "Try again")) { Task { await hub.search(search, budget: app.brains.budget) } }
                        .buttonStyle(CommitStyle()).frame(maxWidth: 175)
                }
            case let .found(repositories):
                VStack(alignment: .leading, spacing: PDSpacing.xs) {
                    SectionLabel(mac("Best for this Mac first")).padding(.horizontal, PDSpacing.xxs)
                    RowCard(data: repositories) { RepositoryRow(hub: hub, repository: $0) }
                    Text(mac("Published by other people. Pocketd hasn't checked these."))
                        .font(Font.pd.secondary)
                        .foregroundStyle(Color.pd.inkSecondary)
                        .padding(.horizontal, PDSpacing.xxs)
                }
            }
        }
    }

    private func panel(title: String, detail: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 18) {
            ZStack {
                BrainPortrait(id: "smolvlm-500m", size: 68).offset(x: -62, y: 18)
                BrainPortrait(id: "gemma-4-e2b", size: 68).offset(x: 62, y: 18)
                BrainPortrait(id: "qwen3-1.7b", size: 100).shadow(color: .current.opacity(0.3), radius: 18)
            }
            Text(title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            Text(detail).foregroundStyle(.white.opacity(0.78)).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
            action()
            Button(String(localized: "Clear the search"), action: clear).buttonStyle(.plain).foregroundStyle(Color.current)
        }.multilineTextAlignment(.center).foregroundStyle(.white)
            .padding(36).frame(maxWidth: .infinity).background { NightSurface() }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func message(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .font(Font.pd.body)
            .foregroundStyle(Color.pd.inkSecondary)
            .padding(.vertical, PDSpacing.s)
    }
}

/// One repository, opening onto the sizes it comes in.
private struct RepositoryRow: View {
    @Environment(AppState.self) private var app
    let hub: HubModel
    let repository: HuggingFaceSearch.Repository
    @State private var isOpen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    private static let chevron: CGFloat = 12

    init(hub: HubModel, repository: HuggingFaceSearch.Repository) {
        self.hub = hub
        self.repository = repository
        // Already read means already opened, once.
        _isOpen = State(initialValue: hub.files[repository.id] != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduced ? nil : .spring(duration: 0.3)) { isOpen.toggle() }
                if isOpen { Task { await hub.read(repository.id) } }
            } label: {
                HStack(spacing: PDSpacing.s) {
                    Image(systemName: repository.gated ? "lock" : isOpen ? "chevron.down" : "chevron.forward")
                        .font(Font.pd.chevron)
                        .foregroundStyle(Color.pd.inkTertiary)
                        .frame(width: Self.chevron)
                    BrainPortrait(id: repository.id, size: 35)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(repository.name).font(Font.pd.rowTitle).foregroundStyle(Color.pd.ink).lineLimit(1).truncationMode(.middle)
                        Text(repository.gated
                             ? mac("\(repository.owner) · Needs an account Pocketd doesn't have")
                             : String(localized: "\(repository.owner) · \(repository.downloadsText) downloads"))
                            .font(Font.pd.secondary).foregroundStyle(Color.pd.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, MacMetric.cardPadding)
                .padding(.vertical, PDSpacing.s)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(repository.gated)
            .contextMenu {
                if let page = URL(string: "https://huggingface.co/\(repository.id)") {
                    Link(String(localized: "See it on Hugging Face"), destination: page)
                }
            }
            if isOpen {
                sizes.padding(.leading, MacMetric.cardPadding + Self.chevron + PDSpacing.s).padding(.bottom, PDSpacing.xs)
            }
        }
    }

    @ViewBuilder
    private var sizes: some View {
        switch hub.files[repository.id] {
        case .reading?, nil:
            line(String(localized: "Listing the sizes it comes in."))
        case .empty?:
            line(mac("Nothing here Pocketd can run. Look for the same name ending in GGUF."))
        case let .failed(reason)?:
            HStack {
                line(reason)
                Button(String(localized: "Try again")) { Task { await hub.read(repository.id) } }.controlSize(.small)
            }
            .padding(.trailing, MacMetric.cardPadding)
        case let .sizes(weights, projector)?:
            let offers = HubModel.offers(in: repository.id, weights: weights, projector: projector, budget: app.brains.budget)
            VStack(spacing: 0) {
                ForEach(offers) { offer in
                    Hairline()
                    size(offer)
                }
            }
        }
    }

    private func size(_ offer: HubModel.Offer) -> some View {
        HStack(spacing: PDSpacing.s) {
            Text(offer.title)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color.pd.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            if offer.isUsualChoice { Tag(mac("Usual choice")) }
            Spacer(minLength: 0)
            Text(byteText(offer.record.totalDownloadBytes))
                .font(Font.pd.secondary.monospacedDigit())
                .foregroundStyle(Color.pd.inkSecondary)
            Group {
                if app.brains.isInstalled(offer.id) {
                    Text(mac("On this Mac")).foregroundStyle(Color.pd.inkSecondary)
                } else if let transfer = app.brains.transfers[offer.id], transfer.isActive {
                    Text(transfer.fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().foregroundStyle(Color.pd.accent)
                } else if offer.isOffered {
                    Button(String(localized: "Get")) { app.get(offer.record) }
                        .accessibilityLabel(String(localized: "Download \(offer.title), \(byteText(offer.record.totalDownloadBytes))"))
                } else {
                    Text(mac("Too big for this Mac")).foregroundStyle(Color.pd.inkSecondary)
                }
            }
            .font(Font.pd.secondary)
            .frame(minWidth: 118, alignment: .trailing)
        }
        .padding(.vertical, 6)
        .padding(.trailing, MacMetric.cardPadding)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(Font.pd.secondary)
            .foregroundStyle(Color.pd.inkSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, PDSpacing.xs)
    }
}

/// The panes this app sends people to.
enum SystemSettings {
    case appleIntelligence, loginItems, calendar, reminders, privacy, notifications

    static func open(_ pane: SystemSettings) {
        let address = switch pane {
        case .calendar: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
        case .reminders: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders"
        case .privacy: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .notifications: "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        case .appleIntelligence: "x-apple.systempreferences:com.apple.Siri-Settings.extension"
        case .loginItems: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        }
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}
