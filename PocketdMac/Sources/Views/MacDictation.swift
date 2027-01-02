import PocketdKit
import SwiftUI

@MainActor @Observable final class MacDictation {
    let input = VoiceInput()
    var handoff = DictationHandoff()
    var active: Bool { handoff.id != nil }
    var note: String?
    var primer = false
    private var press = DictationHandoff.Press()
    private var authorizing: Task<Void, Never>?

    func cancel() {
        authorizing?.cancel()
        _ = press.cancel()
        input.cancel()
        handoff.cancel()
    }

    func checkDraft(_ app: AppState) {
        if active, !handoff.owns(draft: app.chat.draft, in: app.chat.currentID) { cancel() }
    }

    func down(_ app: AppState) {
        guard !press.isDown else { return }
        guard input.authorization != .unknown else { primer = true; return }
        let session = handoff.startOrJoin { begin(app) }
        press.begin(at: ProcessInfo.processInfo.systemUptime) { session }
    }

    func up(_ app: AppState) {
        if let id = press.end(at: ProcessInfo.processInfo.systemUptime) { receive(.release, id: id, app: app) }
    }

    func click(_ app: AppState) {
        if input.authorization == .unknown { primer = true; return }
        if let id = handoff.id { receive(.release, id: id, app: app) } else { _ = begin(app) }
    }

    @discardableResult
    func begin(_ app: AppState) -> UUID? {
        guard !active, !app.chat.isReplying else { return nil }
        guard input.authorization != .denied else { note = VoiceInput.refusedSentence; return nil }
        note = nil
        let chat = app.chat
        let id = handoff.begin(draft: chat.draft, in: chat.currentID, destination: app.brains.dictationTarget, hasAttachments: !chat.pictures.isEmpty)
        authorizing = Task { [weak self, weak app] in
            guard let self, let app else { return }
            let allowed = await input.requestAuthorization { [weak self] in
                self?.handoff.awaitsCapture(for: id, draft: chat.draft, in: chat.currentID) == true
            }
            guard !Task.isCancelled, handoff.id == id else { return }
            guard allowed, handoff.beginCapture(for: id, draft: chat.draft, in: chat.currentID) else {
                cancel(); note = VoiceInput.refusedSentence; return
            }
            input.start(for: id) { [weak self, weak app] event in
                guard let self, let app else { return }
                self.receive(event, id: id, app: app)
            }
        }
        return id
    }

    private func receive(_ event: DictationHandoff.Event, id: UUID, app: AppState) {
        let chat = app.chat
        let action = handoff.receive(event, for: id, draft: chat.draft, in: chat.currentID,
                                     destination: app.brains.dictationTarget, hasAttachments: !chat.pictures.isEmpty)
        switch action {
        case .preview(let text), .reviewFinal(let text): chat.draft = text
        case .submit(let text):
            chat.draft = text
            if app.brains.readiness.canAnswer, !chat.isReplying, chat.pictures.isEmpty { chat.send() }
        case .review(let reason): note = reason
        case .endAudio: input.stop(for: id)
        case .cancel: input.cancel()
        case nil: break
        }
    }
}

struct MicButton: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Bindable var mic: MacDictation

    var body: some View {
        let label = mic.active ? String(localized: "Finish dictation") : String(localized: "Ask by voice")
        HStack(spacing: 6) {
            if mic.active {
                Button { mic.cancel() } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless).accessibilityLabel(String(localized: "Cancel dictation"))
            }
            Image(systemName: mic.active ? "waveform" : "mic")
                .font(.system(size: 16, weight: .medium)).frame(width: 28, height: 28)
                .foregroundStyle(mic.active ? Color.obsidian : Color.pd.inkSecondary)
                .background(mic.active ? Color.current : .clear, in: Circle())
                .shadow(color: mic.active ? .current : .clear, radius: reduced ? 0 : 3 + CGFloat(mic.input.level) * 8)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { _ in mic.down(app) }.onEnded { _ in mic.up(app) })
                .help(label).accessibilityAddTraits(.isButton).accessibilityLabel(label)
                .accessibilityAction { mic.click(app) }
                .focusable().onKeyPress(.space) { mic.click(app); return .handled }
        }
        .confirmationDialog(String(localized: "Ask by voice"), isPresented: $mic.primer, titleVisibility: .visible) {
            Button(String(localized: "Continue")) { mic.begin(app) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(mac("Audio stays on this Mac. macOS may ask about the microphone and speech recognition. Either answer is fine."))
        }
    }
}
