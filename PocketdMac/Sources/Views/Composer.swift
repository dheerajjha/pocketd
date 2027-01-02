import AppKit
import PocketdKit
import SwiftUI
import UniformTypeIdentifiers

/// Where a question is typed. Return sends it; Shift-Return or Option-Return starts a new line.
struct Composer: View {
    @Environment(AppState.self) private var app
    @State private var height: CGFloat = 20
    @State private var isPicking = false
    @State private var isFocused = false
    @State private var mic = MacDictation()
    private var chat: ChatModel { app.chat }

    var body: some View {
        @Bindable var chat = chat
        VStack(alignment: .leading, spacing: PDSpacing.xs) {
            if !chat.pictures.isEmpty { pictures }
            if let note = mic.note {
                HStack {
                    Text(note).font(.callout).foregroundStyle(Color.pd.inkSecondary)
                    Spacer()
                    if mic.input.authorization == .denied {
                        Button(mac("System Settings")) { SystemSettings.open(.privacy) }
                    } else {
                        Button(String(localized: "Continue dictating")) { mic.click(app) }
                    }
                    Button { mic.note = nil } label: { Image(systemName: "xmark") }.accessibilityLabel(String(localized: "Dismiss"))
                }.buttonStyle(.borderless)
            }
            HStack(alignment: .bottom, spacing: PDSpacing.xs) {
                Button(String(localized: "Add a photo"), systemImage: "photo") { isPicking = true }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.pd.inkSecondary)
                    .frame(width: 26, height: 26)
                    .opacity(canAddPicture ? 1 : 0.4)
                    .disabled(!canAddPicture)
                    .help(app.brains.seesPictures ? String(localized: "Add a photo") : mac("Choose a model that supports images."))
                MessageField(text: $chat.draft, height: $height, isFocused: $isFocused, pointSize: CGFloat(chat.textSize),
                             onSubmit: { mic.cancel(); chat.send() }, onPicture: add)
                    .id(chat.currentID)
                    .frame(height: min(max(height, CGFloat(chat.textSize) * 1.34), 168))
                    .overlay(alignment: .topLeading) {
                        if chat.draft.isEmpty {
                            Text(String(localized: "Ask anything"))
                                .font(.system(size: CGFloat(chat.textSize)))
                                .foregroundStyle(Color.pd.inkSecondary)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, 3)
                if !chat.isReplying, mic.input.isSupported { MicButton(mic: mic) }
                if chat.isReplying {
                    round(String(localized: "Stop"), "stop.fill") { chat.stop() }
                        .help(mac("Stop answering (⌘.)"))
                } else {
                    round(String(localized: "Send"), "arrow.up") { mic.cancel(); chat.send() }
                        .accessibilityIdentifier("ask.send")
                        .disabled(!chat.canSend || mic.active)
                        .help(mac("Send (Return)"))
                }
            }
        }
        .padding(.horizontal, PDSpacing.s)
        .padding(.vertical, 12)
        .background(Color.pd.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(isFocused ? Color.pd.accent.opacity(0.7) : Color.pd.cardStroke, lineWidth: 1)
        )
        .pdCardShadow()
        .onDisappear { mic.cancel() }
        .onChange(of: chat.currentID) { _, _ in mic.cancel(); mic.note = nil }
        .onChange(of: chat.draft) { _, _ in mic.checkDraft(app) }
        .onChange(of: chat.isReplying) { _, writing in if writing { mic.cancel(); mic.note = nil } }
        .onChange(of: app.brains.dictationTarget) { _, target in mic.handoff.observeDestination(target) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if mic.input.isListening { mic.cancel(); mic.note = String(localized: "The mic has stopped.") }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            for url in (try? result.get()) ?? [] {
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { add(data) }
            }
        }
    }

    private var canAddPicture: Bool { app.brains.seesPictures && chat.pictures.count < ChatModel.mostPictures }

    private func add(_ data: Data) {
        guard app.brains.seesPictures else { return }
        Pictures.prepare(data).map(chat.attach)
    }

    private var pictures: some View {
        HStack(spacing: PDSpacing.xs) {
            ForEach(Array(chat.pictures.enumerated()), id: \.offset) { index, data in
                PictureView(data: data, side: 58)
                    .overlay(alignment: .topTrailing) {
                        Button { chat.removePicture(at: index) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.6))
                        }
                        .buttonStyle(.plain)
                        .padding(3)
                        .accessibilityLabel(mac("Remove picture \(index + 1)"))
                    }
            }
        }
    }

    private func round(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.pd.onPrimary)
                .frame(width: 29, height: 29)
                .background(Color.pd.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .opacity(chat.isReplying || chat.canSend && !mic.active ? 1 : 0.5)
        .accessibilityLabel(title)
    }
}

struct PictureView: View {
    let data: Data
    let side: CGFloat

    var body: some View {
        if let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel(mac("Picture"))
        }
    }
}

/// A picture dragged in from Finder, Photos or a web page.
struct PictureDrop: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { PictureDrop(data: $0) }
    }
}

/// A text view that grows with what is typed, sends on Return, and takes a pasted picture.
///
/// AppKit's own, because SwiftUI's growing field gives no say over Shift-Return and drops a pasted picture.
struct MessageField: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var isFocused: Bool
    let pointSize: CGFloat
    let onSubmit: () -> Void
    let onPicture: (Data) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = Field(frame: .zero)
        view.delegate = context.coordinator
        view.font = NSFont.systemFont(ofSize: pointSize)
        view.textColor = NSColor(Color.pd.ink)
        view.insertionPointColor = NSColor(Color.pd.accent)
        view.drawsBackground = false
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel(mac("Message"))
        view.setAccessibilityIdentifier("ask.editor")
        view.onFocus = { [weak coordinator = context.coordinator] in coordinator?.focusChanged($0) }
        view.onPicture = { [weak coordinator = context.coordinator] in coordinator?.parent.onPicture($0) }

        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .none
        view.string = text
        // Typing should work the moment the window opens, or a new chat does.
        DispatchQueue.main.async { [weak view] in view?.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? Field else { return }
        if view.font?.pointSize != pointSize { view.font = NSFont.systemFont(ofSize: pointSize) }
        if view.string != text {
            view.string = text
            // A draft put here by the app is there to be finished, so the cursor goes after it.
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            view.scrollRangeToVisible(view.selectedRange())
            if !text.isEmpty { view.window?.makeFirstResponder(view) }
        }
        context.coordinator.measure(view)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MessageField

        init(_ parent: MessageField) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            measure(view)
        }

        func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            // Return also ends an input method's composition, and that one isn't a question being sent.
            guard !view.hasMarkedText() else { return false }
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                view.insertNewlineIgnoringFieldEditor(nil)
            } else {
                parent.onSubmit()
            }
            return true
        }

        func focusChanged(_ focused: Bool) {
            // Told while AppKit is changing focus, which can be in the middle of a SwiftUI update.
            DispatchQueue.main.async { [weak self] in self?.parent.isFocused = focused }
        }

        func measure(_ view: NSTextView) {
            guard let container = view.textContainer, let layout = view.layoutManager else { return }
            layout.ensureLayout(for: container)
            let line = layout.defaultLineHeight(for: view.font ?? .systemFont(ofSize: parent.pointSize))
            let new = max(line, layout.usedRect(for: container).height, layout.extraLineFragmentRect.maxY).rounded(.up)
            guard abs(new - parent.height) > 0.5 else { return }
            DispatchQueue.main.async { [weak self] in self?.parent.height = new }
        }
    }

    final class Field: NSTextView {
        var onFocus: ((Bool) -> Void)?
        var onPicture: ((Data) -> Void)?

        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            if became { onFocus?(true) }
            return became
        }

        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { onFocus?(false) }
            return resigned
        }

        override func paste(_ sender: Any?) {
            let board = NSPasteboard.general
            // Text wins when both are there: a paragraph copied from a web page brings its pictures along.
            if board.string(forType: .string) == nil {
                if let data = board.data(forType: .png) ?? board.data(forType: .tiff) {
                    onPicture?(data)
                    return
                }
                let files = board.readObjects(forClasses: [NSURL.self], options: [
                    .urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]
                ]) as? [URL] ?? []
                if !files.isEmpty {
                    for file in files { if let data = try? Data(contentsOf: file) { onPicture?(data) } }
                    return
                }
            }
            pasteAsPlainText(sender)
        }
    }
}
