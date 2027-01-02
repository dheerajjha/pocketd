import PocketdKit
import SwiftUI
import UniformTypeIdentifiers

/// A conversation with the brain on this Mac.
struct ChatView: View {
    @Environment(AppState.self) private var app
    @State private var exporting: TranscriptFile?
    @State private var isTargeted = false
    private var chat: ChatModel { app.chat }

    var body: some View {
        VStack(spacing: 0) {
            if chat.isBlank {
                ChatStart()
            } else {
                TranscriptView()
            }
            VStack(spacing: PDSpacing.xs) {
                ChatNotice()
                if app.brains.effective == .privateCloudCompute {
                    Label(app.brains.cloud.statusLine, systemImage: "cloud").font(.callout).foregroundStyle(Color.pd.accent)
                }
                Composer()
            }
            .frame(minWidth: 400, maxWidth: MacMetric.transcript)
            .padding(.horizontal, PDSpacing.xl)
            .padding(.top, PDSpacing.xs)
            .padding(.bottom, PDSpacing.m)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.pd.canvas)
        .overlay { if isTargeted { dropHint } }
        .dropDestination(for: PictureDrop.self) { drops, _ in
            guard app.brains.seesPictures else { return false }
            for drop in drops { Pictures.prepare(drop.data).map(chat.attach) }
            return !drops.isEmpty
        } isTargeted: { isTargeted = $0 && app.brains.seesPictures }
        .navigationTitle(title)
        .toolbar { toolbar }
        .fileExporter(
            isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
            document: exporting, contentType: .markdownText, defaultFilename: exporting?.name
        ) { _ in exporting = nil }
        .focusedSceneValue(\.exportChat, chat.isBlank ? nil : ExportChat { exporting = TranscriptFile(chat.current, brain: brainName) })
    }

    private var title: String {
        chat.summaries.first { $0.id == chat.currentID }?.title ?? mac("New Chat")
    }

    private var brainName: String? { chat.current.modelID.map(app.brains.name) }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) { BrainPicker() }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button(mac("Copy as Markdown")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(TranscriptText.markdown(chat.current, brain: brainName), forType: .string)
                }
                Button(mac("Export…")) { exporting = TranscriptFile(chat.current, brain: brainName) }
            } label: { Label(mac("Export"), systemImage: "square.and.arrow.up") }
                .disabled(chat.isBlank)
        }
        ToolbarItem(placement: .primaryAction) {
            Button(mac("New Chat"), systemImage: "square.and.pencil") { chat.startNew() }
                .accessibilityIdentifier("ask.new")
                .help(mac("New chat (⌘N)"))
        }
    }

    private var dropHint: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.pd.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            .background(Color.pd.accentSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(Label(String(localized: "Add a photo"), systemImage: "photo").font(Font.pd.headline).foregroundStyle(Color.pd.accent))
            .padding(PDSpacing.s)
            .allowsHitTesting(false)
    }
}

// MARK: - Which brain

/// The brain answering, and the others it could be.
struct BrainPicker: View {
    @Environment(AppState.self) private var app
    private var brains: BrainLibrary { app.brains }

    var body: some View {
        Menu {
            BrainChoices()
            Divider()
            Button(String(localized: "More brains")) { app.place = .brains }
        } label: {
            Text(brains.effective.map { brains.name(of: $0.modelID) } ?? String(localized: "No model"))
                .lineLimit(1).truncationMode(.middle)
        }
        .menuIndicator(.visible)
        .frame(maxWidth: 210)
        .help(brains.effective.map { brains.name(of: $0.modelID) } ?? String(localized: "Selected brain"))
        .accessibilityLabel(String(localized: "Brain"))
    }
}

/// The same list in the toolbar and the menu bar.
struct BrainChoices: View {
    @Environment(AppState.self) private var app
    private var brains: BrainLibrary { app.brains }

    var body: some View {
        if brains.builtInAvailability == .available { choice(.builtIn, name: BuiltInWords.title) }
        if brains.effective == .privateCloudCompute { Text(AppleCloudStatus.title) }
        if brains.installed.isEmpty && brains.builtInAvailability != .available {
            Button(String(localized: "Choose a local brain")) { app.place = .brains }
        }
        ForEach(brains.installed) { choice(.downloaded(id: $0.id), name: $0.displayName) }
    }

    private func choice(_ choice: BrainChoice, name: String) -> some View {
        Toggle(name, isOn: Binding(get: { brains.effective == choice }, set: { if $0 { brains.use(choice) } }))
    }
}

// MARK: - Before the first question

private struct ChatStart: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovered: String?

    private var transfer: ModelTransfer? {
        app.brains.transfers.values.first { $0.isActive && $0.id == app.brains.choice?.modelID }
            ?? app.brains.transfers.values.filter(\.isActive).min { $0.id < $1.id }
    }

    private var canSuggest: Bool { app.chat.draft.isEmpty && app.chat.pictures.isEmpty && !app.chat.isReplying }

    private static let starts: [(title: String, stem: String, symbol: String)] = [
        (mac("Make this shorter"), mac("Make this shorter and keep the meaning:") + "\n\n", "text.alignleft"),
        (mac("Explain this error"), mac("Explain this error and how to fix it:") + "\n\n", "ladybug"),
        (mac("Draft a reply"), mac("Draft a short, friendly reply to this:") + "\n\n", "envelope")
    ]

    var body: some View {
        CentredPage {
            VStack(spacing: PDSpacing.l) {
                let id = app.brains.effective?.modelID ?? transfer?.id ?? app.brains.recommended?.id
                Button { app.place = .brains } label: {
                    if let id {
                        let art = BrainDesign(id)
                        BrainPortrait(id: id, size: 110, progress: app.brains.effective == nil ? transfer?.fraction : nil)
                            .shadow(color: art.light.opacity(0.33), radius: 26)
                            .background {
                                OrbitLines(tint: art.light, progress: app.brains.effective == nil ? transfer?.fraction ?? 1 : 1)
                                    .frame(width: 372, height: 190).opacity(0.65)
                            }.id(id).transition(reduced ? .identity : .scale.combined(with: .opacity))
                    } else { BrandMark(size: 110) }
                }.buttonStyle(PressStyle()).help(mac("Brains")).accessibilityLabel(mac("Choose a Brain"))
                    .animation(reduced ? nil : .spring(duration: 0.48), value: id)
                    .padding(.vertical, 18)
                VStack(spacing: PDSpacing.xs) {
                    Text(canSuggest ? String(localized: "Ask Pocketd anything.") : id.map(app.brains.name) ?? mac("Chat"))
                        .font(.system(size: 29, weight: .semibold))
                        .contentTransition(.identity)
                        .foregroundStyle(Color.pd.ink)
                        .lineLimit(3).truncationMode(.middle).multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text(line)
                        .font(Font.pd.body)
                        .foregroundStyle(Color.pd.inkSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if app.brains.readiness == .none {
                    FirstBrain().frame(maxWidth: 460)
                } else if canSuggest {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 10)], spacing: 10) {
                        if app.brains.readsDay {
                            ForEach(OfferedQuestion.examples.filter { app.day.connected.contains($0.ability) }) { question in
                                suggestion(question.text, symbol: question.symbol) { app.chat.suggest(question) }
                            }
                        }
                        ForEach(Self.starts, id: \.title) { start in
                            suggestion(start.title, symbol: start.symbol) { app.chat.draft = start.stem }
                        }
                    }.frame(maxWidth: 570)
                        .transition(reduced ? .identity : .scale(scale: 0.95, anchor: .bottom).combined(with: .opacity))
                }
            }.animation(reduced ? nil : .spring(duration: 0.25, bounce: 0.03), value: canSuggest)
        }
    }

    private func suggestion(_ title: String, symbol: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 18))
                    Spacer()
                    Image(systemName: "arrow.up.forward").font(.callout).opacity(hovered == title ? 1 : 0.5)
                }.foregroundStyle(Color.pd.accent)
                Text(title).foregroundStyle(Color.pd.ink).font(.system(size: min(18, CGFloat(app.chat.textSize)), weight: .medium))
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }.padding(14).frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
                .background(Color.pd.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(hovered == title ? Color.pd.accent : Color.pd.cardStroke))
        }.buttonStyle(PressStyle()).onHover { hovered = $0 ? title : nil }
    }

    private var line: String {
        switch app.brains.readiness {
        case .ready where app.brains.effective == .privateCloudCompute: AppleCloudStatus.detail
        case .ready, .loading: mac("Local answers stay on this Mac.")
        case .checking: mac("Checking the files…")
        case let .arriving(name, _, _): mac("\(name) is on its way. You can type your question now.")
        case .none: String(localized: "Choose a local brain")
        case let .blocked(reason): reason
        }
    }
}

/// The ways to get a first brain, as the welcome offers them.
struct FirstBrain: View {
    @Environment(AppState.self) private var app
    private var brains: BrainLibrary { app.brains }
    /// What was asked for. While a download is on its way the built-in brain may be the one answering.
    private var chosen: BrainChoice? { brains.choice ?? brains.effective }

    var body: some View {
        VStack(spacing: PDSpacing.xs) {
            if BuiltInBrainOffer.make(for: brains.builtInAvailability).canChoose {
                option(
                    symbol: "sparkles", title: BuiltInWords.title, detail: BuiltInWords.detail(for: brains.builtInAvailability),
                    isChosen: chosen == .builtIn, isEnabled: brains.builtInAvailability == .available
                ) { brains.use(.builtIn) }
            }
            if let record = brains.recommended ?? brains.preferredDownload {
                let transfer = brains.transfers[record.id]
                option(
                    symbol: "arrow.down.circle", title: String(localized: "Private download"),
                    detail: detail(record, transfer),
                    isChosen: chosen == .downloaded(id: record.id), isEnabled: true
                ) {
                    brains.use(.downloaded(id: record.id))
                    if !brains.isInstalled(record.id) { app.get(record) }
                }
                if let transfer, transfer.isActive {
                    ProgressStripe(fraction: transfer.fraction, height: 4, isIndeterminate: transfer.state == .waiting)
                        .padding(.horizontal, PDSpacing.xxs)
                }
            }
        }
    }

    private func detail(_ record: ModelRecord, _ transfer: ModelTransfer?) -> String {
        if brains.isInstalled(record.id) { return mac("\(record.displayName). Already on this Mac.") }
        switch transfer?.state {
        case let .paused(reason)?, let .failed(reason)?: return "\(record.displayName). \(reason)"
        case let .running(now)?: return mac("\(record.displayName). \(byteText(now.receivedBytes)) of \(byteText(now.totalBytes)).")
        case .waiting?: return mac("\(record.displayName). Starting…")
        default: return mac("\(record.displayName), \(byteText(record.totalDownloadBytes)). Works without the internet once it's here.")
        }
    }

    private func option(symbol: String, title: String, detail: String, isChosen: Bool, isEnabled: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: PDSpacing.s) {
                IconTile.small(symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Font.pd.rowTitle).foregroundStyle(Color.pd.ink)
                    Text(detail)
                        .font(Font.pd.secondary)
                        .foregroundStyle(Color.pd.inkSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(isChosen ? Color.pd.accent : Color.pd.inkTertiary)
            }
            .padding(PDSpacing.s)
            .contentShape(Rectangle())
            .background(isChosen ? Color.pd.accentSoft : Color.pd.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isChosen ? Color.pd.accent.opacity(0.6) : Color.pd.cardStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

// MARK: - The transcript

struct TranscriptView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var following = true
    @State private var lastBounds: CGRect = .zero
    private var chat: ChatModel { app.chat }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Array(chat.messages.enumerated()), id: \.offset) { index, message in
                            if let reply = chat.reply, chat.isReplyingHere, reply.target.slot == index {
                                ReplyRow(reply: reply)
                            } else if message.role == .user {
                                QuestionRow(message: message, pointSize: CGFloat(chat.textSize))
                            } else {
                                AnswerRow(message: message, index: index, isLast: index == chat.messages.count - 1)
                            }
                        }
                    }
                    .frame(maxWidth: MacMetric.transcript)
                    .padding(.horizontal, PDSpacing.xl)
                    .padding(.vertical, 15)
                    .frame(maxWidth: .infinity, minHeight: max(0, height - 1), alignment: .top)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("conversation")) } action: { new in
                        let old = lastBounds
                        lastBounds = new
                        if new.maxY < height + 14 { following = true }
                        else if new.minY > old.minY + 0.5, new.height == old.height, new.maxY > height + 24 { following = false }
                        if following && new.height > height && old.height != new.height {
                            reader.scrollTo("latest", anchor: .bottom)
                        }
                    }
                    Color.clear.frame(height: 1).id("latest")
                }
                .coordinateSpace(name: "conversation").defaultScrollAnchor(.bottom)
                .onChange(of: chat.messages.count) { _, _ in
                    if chat.isReplyingHere { following = true; reader.scrollTo("latest", anchor: .bottom) }
                }
                .onChange(of: chat.currentID, initial: true) { _, _ in following = true; lastBounds = .zero }
                .onChange(of: height) { _, _ in if following { reader.scrollTo("latest", anchor: .bottom) } }
                .overlay(alignment: .bottom) {
                    if !following {
                        Button {
                            following = true
                            withAnimation(reduced ? nil : .spring(duration: 0.35)) { reader.scrollTo("latest", anchor: .bottom) }
                        } label: {
                            Label(String(localized: "Most recent"), systemImage: "arrow.down")
                                .padding(.horizontal, 14).padding(.vertical, 8).background(.regularMaterial, in: Capsule()).shadow(radius: 4)
                        }.buttonStyle(PressStyle()).keyboardShortcut(.downArrow, modifiers: [.option, .command]).padding(8)
                    }
                }
            }
        }
        .clipped()
        .id(chat.currentID)
    }
}

private struct QuestionRow: View {
    let message: ChatMessage
    let pointSize: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 90)
            VStack(alignment: .trailing, spacing: PDSpacing.xs) {
                if !message.images.isEmpty {
                    HStack(spacing: PDSpacing.xs) {
                        ForEach(Array(message.images.enumerated()), id: \.offset) { _, data in
                            PictureView(data: data, side: message.images.count > 2 ? 78 : 132)
                        }
                    }
                }
                if !message.content.isEmpty {
                    // As typed: people write literal asterisks and mean them.
                    Text(message.content)
                        .font(.system(size: pointSize))
                        .foregroundStyle(Color.pd.onPrimary)
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(Color.pd.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
        .contextMenu { CopyMenuItem(text: message.content) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You: \(message.content)")
    }
}

private struct AnswerRow: View {
    @Environment(AppState.self) private var app
    let message: ChatMessage
    let index: Int
    let isLast: Bool

    private var words: String { ReplyMarker.strippingStopped(message.content) }
    private var wasStopped: Bool { ReplyMarker.isMarkedStopped(message.content) }

    var body: some View {
        VStack(alignment: .leading, spacing: PDSpacing.xs) {
            HStack(spacing: 8) {
                if let id = app.chat.speed(index)?.modelID { BrainPortrait(id: id, size: 25) }
                else { BrandMark(size: 22) }
                Text(verbatim: "Pocketd").font(.system(size: 13, weight: .semibold))
                if let model = app.chat.speed(index)?.brain {
                    Text(model).font(.callout).foregroundStyle(Color.pd.inkSecondary).lineLimit(1).truncationMode(.middle)
                }
            }.padding(.horizontal, 5)
            if !words.isEmpty || !message.cards.isEmpty {
                VStack(alignment: .leading, spacing: 13) {
                    if !words.isEmpty { MessageBody(text: words, size: CGFloat(app.chat.textSize)) }
                    ForEach(Array(message.cards.enumerated()), id: \.offset) { _, card in
                        AnswerDetails(card: card, prose: words).font(.system(size: CGFloat(app.chat.textSize)))
                    }
                }
                    .padding(16).pdCardSurface(radius: 16, fill: .pd.card, stroke: .pd.cardStroke)
                    .contextMenu { CopyMenuItem(text: words) }
            }
            if wasStopped || isLast {
                HStack(spacing: PDSpacing.s) {
                    if wasStopped {
                        Label(ReplyMarker.label, systemImage: "stop.circle").foregroundStyle(Color.pd.inkSecondary)
                    }
                    if isLast { actions }
                    Spacer(minLength: 0)
                    if isLast, let speed = app.chat.speed(index) {
                        Text(String(localized: "\(speed.tokensPerSecond.formatted(.number.precision(.fractionLength(0)))) tokens/s"))
                            .foregroundStyle(Color.pd.inkSecondary)
                            .help(mac("\(speed.seconds.formatted(.number.precision(.fractionLength(1)))) seconds from asking to the last word"))
                    }
                }
                .font(Font.pd.secondary)
                .padding(.leading, PDSpacing.xxs)
            }
            if isLast, let follow = OfferedQuestion.followUp(after: message.cards, lastQuestion: app.chat.messages.last { $0.role == .user }) {
                Button(follow.text) { app.chat.suggest(follow) }.buttonStyle(.borderless).foregroundStyle(Color.pd.accent)
                    .disabled(!app.chat.draft.isEmpty || !app.chat.pictures.isEmpty || app.chat.isReplying)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pocketd")
    }

    private var actions: some View {
        HStack(spacing: PDSpacing.s) {
            if !words.isEmpty { CopyButton(help: String(localized: "Copy")) { words } }
            if app.chat.canRepeat {
                Button(mac("Ask Again"), systemImage: "arrow.clockwise") { app.chat.askAgain() }
                    .help(mac("Ask the same question again"))
                    .disabled(app.chat.isReplying || !app.brains.readiness.canAnswer)
            }
            if !words.isEmpty {
                rate(good: true, symbol: "hand.thumbsup", label: String(localized: "Good answer"))
                rate(good: false, symbol: "hand.thumbsdown", label: String(localized: "Poor answer"))
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(Color.pd.inkSecondary)
    }

    private func rate(good: Bool, symbol: String, label: String) -> some View {
        let given = app.chat.rating(index)
        return Button(label, systemImage: given == good ? "\(symbol).fill" : symbol) { app.chat.rate(index, good: good) }
            .foregroundStyle(given == good ? Color.pd.accent : Color.pd.inkSecondary)
            .help(label)
            .disabled(given != nil && given != good)
    }
}

/// The reply being written. Its own view on its own object, so a word arriving redraws this and nothing else.
private struct ReplyRow: View {
    @Environment(AppState.self) private var app
    let reply: ChatModel.Reply

    var body: some View {
        if reply.text.isEmpty {
            HStack(spacing: PDSpacing.xs) {
                if !reply.modelID.isEmpty { BrainPortrait(id: reply.modelID, size: 32) }
                ThinkingOrb(size: 24, dotCount: 6).geometryGroup().accessibilityHidden(true)
                Text(waiting).font(.system(size: CGFloat(app.chat.textSize))).foregroundStyle(Color.pd.inkSecondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 12).background(Color.pd.card, in: RoundedRectangle(cornerRadius: 17))
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: PDSpacing.xs) {
                HStack(spacing: 8) {
                    if reply.modelID.isEmpty { BrandMark(size: 22) } else { BrainPortrait(id: reply.modelID, size: 25) }
                    Text(verbatim: "Pocketd").font(.headline)
                    if !reply.modelID.isEmpty {
                        Text(app.brains.name(of: reply.modelID)).font(.callout).foregroundStyle(Color.pd.inkSecondary)
                    }
                }.padding(.horizontal, 5)
                MessageBody(text: reply.text, size: CGFloat(app.chat.textSize))
                    .padding(16).pdCardSurface(radius: 16, fill: .pd.card, stroke: .pd.cardStroke)
                    .accessibilityLabel(mac("Pocketd is answering"))
            }
        }
    }

    private var waiting: String {
        if case let .gettingReady(name) = reply.phase { return mac("Getting \(name) ready…") }
        return String(localized: "Thinking…")
    }
}

private struct CopyMenuItem: View {
    let text: String

    var body: some View {
        Button(String(localized: "Copy")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

// MARK: - What needs saying

/// At most one line above the box: the newest thing that stops the next question.
private struct ChatNotice: View {
    @Environment(AppState.self) private var app
    @Environment(\.openSettings) private var openSettings
    private var chat: ChatModel { app.chat }
    private var isWaiting: Bool { chat.waitingID == chat.currentID }

    var body: some View {
        if let question = chat.dayQuestion {
            Notice(kind: .info, symbol: question == .reminders ? "checklist" : "calendar", text: app.brains.readsDay || question == .health ? question.sentence : DayAccess.connectedAppsHint) {
                if question != .health {
                    Button(app.brains.readsDay ? String(localized: "Today") : mac("Brains")) { app.place = app.brains.readsDay ? .today : .brains }
                }
                Button(mac("Ask Anyway")) { chat.send(anyway: true) }
            }
        } else if let failure = app.day.failure {
            Notice(kind: .caution, symbol: "exclamationmark.circle", text: failure) {
                Button(String(localized: "Dismiss")) { app.day.failure = nil }
            }
        } else if let failure = chat.failure {
            Notice(kind: .caution, symbol: "exclamationmark.circle", text: failure.sentence) {
                switch failure.remedy {
                case .tryAgain?: Button(String(localized: "Try again")) { chat.askAgain() }
                case .newChat?: Button(mac("New Chat")) { chat.continueInNewChat() }
                case .openSystemSettings?: Button(mac("System Settings")) { SystemSettings.open(.appleIntelligence) }
                case .chooseBrain?: Button(mac("Choose a Brain")) { app.place = .brains }
                case nil: EmptyView()
                }
            }
        } else if chat.saveFailed {
            Notice(kind: .caution, symbol: "externaldrive.badge.exclamationmark",
                   text: ConversationChange.saveFailureMessage)
        } else {
            switch app.brains.readiness {
            case let .arriving(name, fraction, secondsLeft):
                Notice(kind: .info, symbol: "arrow.down.circle", text: arriving(name, fraction, secondsLeft)) {
                    if isWaiting { Button(mac("Don't Send")) { chat.stopWaiting() } }
                }
            case let .blocked(reason):
                Notice(kind: .caution, symbol: "exclamationmark.circle", text: reason) {
                    Button(mac("Choose a Brain")) { app.place = .brains }
                }
            case .none where !chat.isBlank || isWaiting:
                Notice(kind: .info, symbol: "brain", text: mac("Pocketd has no brain to answer with yet.")) {
                    Button(mac("Choose a Brain")) { app.place = .brains }
                }
            case .checking where isWaiting:
                Notice(kind: .info, symbol: "clock", text: mac("Sending as soon as the brains on this Mac have been checked.")) {
                    Button(mac("Don't Send")) { chat.stopWaiting() }
                }
            default:
                EmptyView()
            }
        }
    }

    private func arriving(_ name: String, _ fraction: Double?, _ secondsLeft: TimeInterval?) -> String {
        var parts = [name]
        if let fraction { parts.append(fraction.formatted(.percent.precision(.fractionLength(0)))) }
        if let secondsLeft, secondsLeft > 0, secondsLeft < 24 * 60 * 60 {
            parts.append(secondsLeft < 90 ? String(localized: "about a minute") : Format.duration(secondsLeft))
        }
        if isWaiting { parts.append(mac("Your question will be sent when the download finishes.")) }
        return parts.joined(separator: "  ·  ")
    }
}

// MARK: - Exporting

struct TranscriptFile: FileDocument {
    static let readableContentTypes: [UTType] = [.markdownText]
    var name: String
    var text: String

    init(_ conversation: Conversation, brain: String?) {
        name = TranscriptText.fileName(for: conversation)
        text = TranscriptText.markdown(conversation, brain: brain)
    }

    init(configuration: ReadConfiguration) throws {
        name = ""
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

extension UTType {
    static var markdownText: UTType { UTType("net.daringfireball.markdown") ?? .plainText }
}

/// The File menu's way to the conversation in the window.
struct ExportChat {
    let run: () -> Void
}

extension FocusedValues {
    @Entry var exportChat: ExportChat?
}
