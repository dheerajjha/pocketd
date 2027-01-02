import PocketdKit
import SwiftUI

/// The brains on this Mac, the ones worth getting, and what this Mac has room for.
struct BrainsView: View {
    @Environment(AppState.self) private var app
    @State private var search = ""
    @State private var localSearch = ""
    @State private var lookingOnline = false
    @State private var showLarge = false
    @State private var compact = false
    @FocusState private var finding: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hub = HubModel()
    @State private var removing: ModelRecord?
    @State private var removalFailed = false
    @State private var choosingCloud = false
    private var brains: BrainLibrary { app.brains }

    init(hub: HubModel = HubModel(), search: String = "", localSearch: String = "") {
        _hub = State(initialValue: hub)
        _search = State(initialValue: search)
        _lookingOnline = State(initialValue: !search.isEmpty)
        _localSearch = State(initialValue: localSearch)
    }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(maxWidth: 1480).padding(.horizontal, PDSpacing.xl).padding(.vertical, 17)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: PDSpacing.l) {
                        if !lookingOnline {
                            library
                        } else {
                            HubResults(hub: hub, search: search) { search = ""; lookingOnline = false }
                        }
                    }
                    .frame(maxWidth: 1480, alignment: .leading)
                    .padding(.horizontal, PDSpacing.xl).padding(.bottom, PDSpacing.xl)
                    .frame(maxWidth: .infinity).id("catalogue")
                }.scrollBounceBehavior(.basedOnSize)
                    .onChange(of: lookingOnline ? search : localSearch) { _, _ in reader.scrollTo("catalogue", anchor: .top) }
                    .onChange(of: lookingOnline) { _, _ in reader.scrollTo("catalogue", anchor: .top); finding = true }
            }
        }
        .navigationTitle("Pocketd").background(Color.pd.canvas)
        .onGeometryChange(for: Bool.self) { $0.size.width < 864 } action: { compact = $0 }
        .task(id: lookingOnline && app.isPro ? search : nil) {
            // The two fields deliberately keep separate text. The local filter
            // never becomes a network search, even when the scope changes.
            guard lookingOnline, app.isPro else { return }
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

    private var header: some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 24))
        let current = MemoryFill(bytes: brains.residentBytes ?? 0, capacity: brains.budget.usableBytes)
        return layout {
            HStack(spacing: 12) {
                Text(mac("Brains")).font(Font.pd.title).foregroundStyle(Color.pd.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                MemoryGauge(fill: current).frame(width: 74)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(String(localized: "Estimated model memory")).font(.callout).foregroundStyle(Color.pd.inkSecondary)
                    Text(verbatim: "\(memoryText(current.bytes)) / \(memoryText(current.capacity))")
                        .font(.system(size: 15, weight: .medium, design: .rounded)).monospacedDigit()
                }.help(memoryText(brains.budget.physicalMemoryBytes) + " · " + String(localized: "Memory"))
            }
            HStack(spacing: 12) {
                Picker(mac("Brains"), selection: $lookingOnline) {
                    Text(mac("Brains")).tag(false)
                    Text(verbatim: "Hugging Face").tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                if compact { Spacer(minLength: 0) }
                filter
            }
        }
    }

    private var filter: some View {
        let query = lookingOnline ? $search : $localSearch
        let title = lookingOnline ? String(localized: "Search Hugging Face") : mac("Search brains")
        return HStack(spacing: 6) {
            Button(title, systemImage: "magnifyingglass") { finding = true }
                .keyboardShortcut("f").help(title + "  ⌘F")
            TextField(title, text: query).textFieldStyle(.plain).focused($finding)
                .onExitCommand {
                    if query.wrappedValue.isEmpty { finding = false; lookingOnline = false }
                    else { query.wrappedValue = "" }
                }
            if !query.wrappedValue.isEmpty {
                Button(String(localized: "Clear the search"), systemImage: "xmark.circle.fill") { query.wrappedValue = "" }
            }
        }
        .labelStyle(.iconOnly).buttonStyle(.plain).padding(.horizontal, 9).padding(.vertical, 6)
        .background(.primary.opacity(0.055), in: Capsule())
        .overlay(Capsule().strokeBorder(finding ? Color.pd.accent : .clear))
        .frame(minWidth: 128, idealWidth: 218, maxWidth: 240)
    }

    private var featured: ModelRecord? {
        if let active = brains.toDownload.first(where: { brains.transfers[$0.id]?.isActive == true || brains.transfers[$0.id]?.state == .stopping }) { return active }
        if let current = brains.preferredDownload { return current }
        guard let pick = brains.recommended, brains.transfers[pick.id] == nil,
              !brains.unavailable.contains(where: { $0.id == pick.id }) else { return nil }
        return pick
    }

    @ViewBuilder
    private var library: some View {
        let filtering = !localSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let installed = brains.onThisMac.filter { $0.matchesLibrary(localSearch) }
        let builtIn = BuiltInWords.isListed(brains.builtInAvailability) && (!filtering || BuiltInWords.title.localizedStandardContains(localSearch)
            || BuiltInWords.provider.localizedStandardContains(localSearch))
        let showCloud = (brains.cloud.isListed || brains.choice == .privateCloudCompute)
            && (!filtering || AppleCloudStatus.title.localizedStandardContains(localSearch))
        let pick = filtering ? nil : featured
        if let featured = pick {
            BrainSpotlight(record: featured)
                .animation(reduced ? nil : .spring(duration: 0.42), value: featured.id)
        }
        if !brains.hasLoaded {
            Card {
                HStack(spacing: PDSpacing.s) {
                    ProgressView().controlSize(.small)
                    Text(mac("Checking the files…")).font(Font.pd.body).foregroundStyle(Color.pd.inkSecondary)
                }
            }
        }
        if showCloud {
            Card {
                HStack(spacing: 16) {
                    BrainPortrait(id: ModelRecord.privateCloudComputeID, size: 52)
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
        if builtIn || !installed.isEmpty {
            section(mac("On this Mac")) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(installed) { record in
                        BrainRow(record: record) { removing = record }
                    }
                    if builtIn { BuiltInRow() }
                }
            }
        }
        let other = brains.toDownload.filter { $0.id != pick?.id && $0.matchesLibrary(localSearch) }
        let suitable = other.filter { brains.fit($0).isDownloadable || brains.transfers[$0.id] != nil }
        let oversized = other.filter { !brains.fit($0).isDownloadable && brains.transfers[$0.id] == nil }
        if !suitable.isEmpty {
            section(String(localized: "To download")) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(suitable) { BrainRow(record: $0) }
                }
            }
        }
        if !oversized.isEmpty {
            DisclosureGroup(isExpanded: $showLarge) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(oversized) { BrainRow(record: $0) }
                }.padding(.top, 8)
            } label: {
                Text(mac("Too big for this Mac") + "  ·  " + Format.count(oversized.count))
                    .font(.headline).foregroundStyle(Color.pd.inkSecondary)
            }
        }
        if filtering, installed.isEmpty, !builtIn, !showCloud, other.isEmpty {
            ContentUnavailableView {
                BrainPortrait(id: "smolvlm-500m", size: 78)
                Text(String(localized: "Nothing for “\(localSearch)”.")).lineLimit(3).truncationMode(.middle)
            } actions: {
                Button(String(localized: "Clear the search")) { localSearch = "" }
            }
        }
    }

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 338), spacing: 14, alignment: .top)] }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: PDSpacing.xs) {
            SectionLabel(title).padding(.horizontal, PDSpacing.xxs)
            content()
        }
    }
}

// MARK: - Current brain or transfer

/// Volume, not an assessment of quality: more colour means more memory in use.
private struct MemoryGauge: View {
    let fill: MemoryFill
    var caution = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = caution ? Color.pd.caution : Color.pd.accent
        let tube = RoundedRectangle(cornerRadius: 4, style: .continuous)
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                tube.fill(ink.opacity(scheme == .dark ? 0.14 : 0.09))
                if fill.bytes > 0 {
                    LinearGradient(colors: [ink.opacity(0.66), ink], startPoint: .leading, endPoint: .trailing)
                        .frame(width: max(1, proxy.size.width * fill.fraction))
                        .overlay(alignment: .trailing) { Rectangle().fill(ink).frame(width: 1) }
                }
                HStack(spacing: 0) {
                    ForEach(1...9, id: \.self) { number in
                        Spacer(minLength: 0)
                        Rectangle().fill(Color.primary.opacity(0.24)).frame(width: 0.7, height: number == 5 ? 7 : 3)
                    }
                    Spacer(minLength: 0)
                }.frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: proxy.size.width).clipShape(tube)
            .overlay(tube.strokeBorder(ink.opacity(0.53)))
            .animation(reduced ? nil : .spring(duration: 0.48, bounce: 0.06), value: fill.fraction)
        }
        .frame(height: 13)
        .accessibilityHidden(true)
    }
}

/// How much of this Mac a brain may have, and how much the one in memory has now.
private struct BrainSpotlight: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    let record: ModelRecord
    private var brains: BrainLibrary { app.brains }
    private var transfer: ModelTransfer? { brains.transfers[record.id] }

    private var art: BrainDesign { BrainDesign(record.id) }
    private var memoryFacts: String {
        var facts = [MemoryFill(record, budget: brains.budget).display, brains.fit(record).words]
        if art.motif != .prism { facts.append(record.dayAccess().label) }
        return facts.joined(separator: "  ·  ")
    }
    @State private var wide = false

    var body: some View {
        HStack(spacing: wide ? 42 : 23) {
            BrainPortrait(id: record.id, size: wide ? 136 : 102, progress: transfer?.fraction)
                .shadow(color: art.light.opacity(0.32), radius: 23).id(record.id)
                .transition(reduced ? .identity : .scale(scale: 0.72).combined(with: .opacity))
            VStack(alignment: .leading, spacing: 7) {
                Text(transfer != nil ? mac("Downloading") : brains.isInstalled(record.id) ? mac("Server model") : Intro.Copy.recommended)
                    .foregroundStyle(Color.current).font(.system(size: 13, weight: .semibold))
                Text(record.displayName).font(.system(size: wide ? 31 : 25, weight: .semibold)).lineLimit(2).truncationMode(.middle)
                    .help(record.displayName)
                Text(record.specialty).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                if let transfer, transfer.isActive || transfer.state == .stopping {
                    if transfer.state == .stopping { Text(mac("Pausing…")) }
                    else if transfer.state == .waiting { Text(String(localized: "Starting…")) }
                    else { ProgressStripe(fraction: transfer.fraction, height: 5, isIndeterminate: false).padding(.vertical, 3) }
                    if let now = transfer.progress {
                        Text(TransferLine.words(now)).font(.callout.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    HStack(spacing: 9) {
                        MemoryGauge(fill: MemoryFill(record, budget: brains.budget), caution: brains.fit(record) != .comfortable)
                            .frame(width: 66)
                        Text(memoryFacts)
                            .font(.callout.monospacedDigit()).foregroundStyle(Color.current).fixedSize(horizontal: false, vertical: true)
                    }.padding(.top, 3)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 9) {
                if let transfer, transfer.isActive || transfer.state == .stopping {
                    Text(transfer.fraction.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: wide ? 42 : 32, weight: .medium, design: .rounded)).monospacedDigit()
                        .contentTransition(reduced ? .identity : .numericText())
                        .animation(reduced ? nil : .spring(duration: 0.28), value: Int(transfer.fraction * 100))
                    Button { Task { await brains.pause(record.id) } } label: { Label(mac("Pause"), systemImage: "pause.fill") }
                        .buttonStyle(LampButtonStyle()).disabled(transfer.state == .stopping)
                } else if brains.isInstalled(record.id) {
                    Button(String(localized: "Ask Pocketd")) { brains.use(.downloaded(id: record.id)); app.ask() }
                        .buttonStyle(LampButtonStyle(large: true))
                    if brains.residentID == record.id {
                        Button(mac("Free Memory")) { Task { await brains.freeMemory() } }.buttonStyle(.plain).foregroundStyle(Color.current)
                            .disabled(app.chat.isReplying || app.server.isAnswering)
                    } else {
                        CopyButton(title: mac("Copy Identifier")) { record.id }.buttonStyle(.plain).foregroundStyle(Color.current)
                    }
                } else if brains.fit(record).isDownloadable {
                    Button(String(localized: "Download")) { app.get(record) }.buttonStyle(CommitStyle()).accessibilityIdentifier("brain.get")
                    Text(byteText(record.totalDownloadBytes)).font(.callout.monospacedDigit()).foregroundStyle(.white.opacity(0.82))
                }
            }.multilineTextAlignment(.center).frame(maxWidth: wide ? 176 : 132)
        }.padding(.horizontal, wide ? 39 : 27).padding(.vertical, wide ? 30 : 24).foregroundStyle(.white)
            .background {
                NightSurface()
                RadialGradient(colors: [art.light.opacity(0.17), .clear], center: .leading, startRadius: 0, endRadius: 300)
                OrbitLines(tint: art.light, progress: transfer?.fraction ?? 1)
                    .frame(width: wide ? 460 : 360, height: 290)
                    .mask(LinearGradient(colors: [.black, .black, .clear, .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .offset(x: wide ? -122 : -102)
            }.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .environment(\.colorScheme, .dark)
            .onGeometryChange(for: Bool.self) { $0.size.width > 975 } action: { wide = $0 }
    }
}

/// Fine interference lines turn with the actual download, then come to rest.
struct OrbitLines: View {
    var tint: Color
    var progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Canvas { ctx, size in
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            for i in 0...24 {
                var layer = ctx
                let t = CGFloat(i) / 24
                layer.rotate(by: .degrees(42 * t + 15))
                let r = size.width * (0.24 + t * 0.22)
                let y = size.height * (0.28 + t * 0.11)
                layer.stroke(Path(ellipseIn: CGRect(x: -r, y: -y, width: 2*r, height: 2*y)),
                             with: .color(tint.opacity(0.35 - 0.32 * t)), lineWidth: 0.8)
            }
        }
        .rotationEffect(.degrees(reduced ? 0 : -60 + progress * 60))
        .animation(reduced ? nil : .spring(duration: 0.45), value: progress)
        .mask(RadialGradient(colors: [.black, .black, .clear], center: .center, startRadius: 18, endRadius: 172))
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

// MARK: - Rows

private struct BuiltInRow: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let availability = app.brains.builtInAvailability
        BrainTile(id: ModelRecord.builtInID, selected: app.brains.effective == .builtIn) {
            HStack(spacing: 14) {
                BrainPortrait(id: ModelRecord.builtInID, size: 55)
                VStack(alignment: .leading, spacing: 4) {
                    Text(BuiltInWords.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.pd.ink)
                    Text(BuiltInWords.detail(for: availability))
                        .font(.body).foregroundStyle(Color.pd.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Label(mac("Chat"), systemImage: "bubble.left").font(.callout).foregroundStyle(Color.pd.inkSecondary)
                Spacer(minLength: 0)
                if app.brains.effective == .builtIn, availability == .available {
                    Tag(mac("Used in chats"), .good, symbol: "checkmark")
                } else if availability == .available {
                    Button(String(localized: "Use")) { app.brains.use(.builtIn) }
                } else if availability == .turnedOff {
                    Button(mac("System Settings")) { SystemSettings.open(.appleIntelligence) }
                }
            }.frame(minHeight: 30)
        }
    }
}

private struct BrainTile<Content: View>: View {
    let id: String
    let selected: Bool
    @ViewBuilder var content: Content
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        VStack(alignment: .leading, spacing: 15) { content }
            .padding(17).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pd.card, in: shape)
            .background { shape.fill(Color.black.opacity(0.055)).blur(radius: 9).offset(y: 4) }
            .overlay {
                shape.strokeBorder(selected ? Color.pd.accent : hovering ? BrainDesign(id).light.opacity(0.86) : Color.pd.cardStroke,
                                   lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(shape)
            .onHover { hovering = $0 }
            .animation(reduced ? nil : .spring(duration: 0.23), value: hovering)
            .accessibilityElement(children: .contain)
    }
}

/// One brain: what it is, whether it fits, and the one thing to do with it.
struct BrainRow: View {
    @Environment(AppState.self) private var app
    @State private var discarding = false
    let record: ModelRecord
    var remove: (() -> Void)?

    private var brains: BrainLibrary { app.brains }
    private var transfer: ModelTransfer? { brains.transfers[record.id] }
    private var isInstalled: Bool { brains.isInstalled(record.id) }
    private var isUnavailable: Bool { brains.unavailable.contains { $0.id == record.id } }
    private var fit: DeviceBudget.Fit { brains.fit(record) }

    var body: some View {
        BrainTile(id: record.id, selected: brains.effective == .downloaded(id: record.id)) {
            HStack(alignment: .center, spacing: 14) {
                BrainPortrait(id: record.id, size: 55, progress: transfer?.fraction)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: PDSpacing.xs) {
                        Text(record.displayName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.pd.ink)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .help(record.displayName)
                        if !isInstalled, record.id == brains.recommended?.id { Image(systemName: "star.fill").foregroundStyle(Color.pd.accent).help(Intro.Copy.recommended) }
                        if record.declaredCapabilities.vision.isYes { Image(systemName: "photo").help(mac("Sees pictures")) }
                    }
                    Text(record.specialty)
                        .font(.body)
                        .foregroundStyle(Color.pd.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(facts)
                }
                Spacer(minLength: 0)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { memory; Spacer(minLength: 0); control.fixedSize() }
                VStack(alignment: .leading, spacing: 10) { memory; control }
            }
            .frame(minHeight: 30)
            TransferLine(record: record)
        }
        .contextMenu { menu }
        .confirmationDialog(mac("Discard Download"), isPresented: $discarding, titleVisibility: .visible) {
            Button(mac("Discard Download"), role: .destructive) { Task { await brains.discard(record.id) } }
        } message: { Text(record.displayName) }
    }

    private var memory: some View {
        let fill = MemoryFill(record, budget: brains.budget)
        let detail = String(localized: "Estimated model memory") + ": " + memoryText(fill.bytes) + " / " + memoryText(fill.capacity)
        return HStack(spacing: 8) {
            MemoryGauge(fill: fill, caution: fit != .comfortable).frame(width: 57)
            VStack(alignment: .leading, spacing: 2) {
                Text(fit.words).fontWeight(.medium).foregroundStyle(fit == .comfortable ? Color.pd.accent : Color.pd.caution)
                    .fixedSize(horizontal: false, vertical: true)
                Text(fill.display).monospacedDigit().foregroundStyle(Color.pd.inkSecondary)
            }.font(.callout)
        }.help(detail).accessibilityElement(children: .ignore).accessibilityLabel(detail + " · " + fit.words)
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
            HStack { Tag(String(localized: "Needs attention"), .caution); more }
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
                more
            }
        } else {
            switch transfer?.state {
            case .waiting?, .running?:
                Button(mac("Pause")) { Task { await brains.pause(record.id) } }
            case .stopping?:
                ProgressView().controlSize(.small)
            case .paused?:
                HStack { Button(String(localized: "Resume")) { app.get(record) }; more }
            case .failed?:
                HStack { Button(String(localized: "Try again")) { app.get(record) }; more }
            case .finished?, nil:
                if fit.isDownloadable {
                    HStack(spacing: PDSpacing.xs) {
                        if brains.needsPro(record), !app.isPro { ProTag() }
                        Button { app.get(record) } label: {
                            Label(byteText(record.totalDownloadBytes), systemImage: "arrow.down.circle").monospacedDigit()
                        }
                            .help(String(localized: "Download \(record.displayName), \(byteText(record.totalDownloadBytes))"))
                            .accessibilityLabel(String(localized: "Download \(record.displayName), \(byteText(record.totalDownloadBytes))"))
                    }
                }
            }
        }
    }

    private var more: some View {
        Menu { menu } label: { Image(systemName: "ellipsis").frame(width: 20, height: 20) }
            .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden)
            .tint(Color.pd.inkSecondary).fixedSize().accessibilityLabel(String(localized: "More options"))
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
        if case .paused? = transfer?.state { Button(mac("Discard Download"), role: .destructive) { discarding = true } }
        if case .failed? = transfer?.state { Button(mac("Discard Download"), role: .destructive) { discarding = true } }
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
            VStack(alignment: .leading, spacing: PDSpacing.xs) {
                sentence(mac("Its file is missing or has changed since it was downloaded."))
                HStack {
                    Button(String(localized: "Check again")) { Task { await app.brains.checkFiles() } }
                    Button(String(localized: "Download again")) { app.brains.downloadAgain(record) }
                }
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
                panel(title: String(localized: "Type a family name."), detail: mac("Published by other people. Pocketd hasn't checked these.")) {
                    Text(verbatim: "Qwen   ·   Gemma   ·   Llama").foregroundStyle(Color.current)
                }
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
    @State private var showLarge = false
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
            let large = offers.filter { app.brains.fit($0.record) == .willNotFit && !app.brains.isInstalled($0.id) && app.brains.transfers[$0.id] == nil }
            let folded = Set(large.map(\.id))
            VStack(spacing: 0) {
                ForEach(offers.filter { !folded.contains($0.id) }) { offer in
                    Hairline()
                    size(offer)
                }
                if !large.isEmpty {
                    Hairline()
                    DisclosureGroup(isExpanded: $showLarge) {
                        ForEach(large) { offer in size(offer) }
                    } label: {
                        Text(mac("Too big for this Mac") + "  ·  " + Format.count(large.count)).foregroundStyle(Color.pd.inkSecondary)
                    }.padding(.vertical, 8)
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
            MemoryGauge(fill: MemoryFill(offer.record, budget: app.brains.budget), caution: !offer.isOffered)
                .frame(width: 54).help(String(localized: "Estimated model memory") + ": " + memoryText(app.brains.memoryNeeded(offer.record)))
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
                    Text(app.brains.fit(offer.record) == .tight ? String(localized: "Tight fit") : mac("Too big for this Mac")).foregroundStyle(Color.pd.inkSecondary)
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
