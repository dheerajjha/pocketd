import PocketdKit
import SwiftUI

/// Privacy, as promises: one line each, and every line opens its proof.
///
/// The current brain determines where a request is processed. Files are
/// measured separately: today's choice doesn't say where yesterday's questions
/// were answered.
struct PrivacyView: View {
    @Environment(AppModel.self) private var model
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var audit = StoredDataAudit()
    @State private var details: DetailsRequest?
    @State private var pending: Pending?

    /// Which part of the details page to open at. An item rather than a route
    /// because a promise opens the page *at its proof*, and `YouRoute` has no
    /// room for where to scroll.
    private struct DetailsRequest: Hashable {
        var focus: StoredDataAudit.Proof?
    }

    var body: some View {
        YouDetailScreen(title: String(localized: "Privacy", comment: "Screen title · PrivacyView")) {
            hero
            whoCanSeeIt
            whatLeaves
            whatYouCanDelete
            seeTheDetails
        }
        // Keyed on the history so the counts follow it: a page opened
        // straight from launch can measure before conversations load.
        .task(id: model.history.count) { await audit.refresh(model) }
        .navigationDestination(item: $details) { request in
            PrivacyDetailsView(focus: request.focus)
        }
        .confirmationDialog(
            pending?.title ?? "",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible,
            presenting: pending
        ) { action in
            Button(action.confirmTitle, role: .destructive) {
                let chosen = action
                pending = nil
                Task { await perform(chosen) }
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: { action in
            Text(message(for: action))
        }
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: PDSpacing.s) {
            IconTile(symbol: "lock.shield")
                .accessibilityHidden(true)
            Text(model.isUsingPrivateCloudCompute ? "Apple Private Cloud Compute is selected." : "On-device processing")
                .font(.system(.title2, weight: .semibold))
                .foregroundStyle(Color.pd.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(model.isUsingPrivateCloudCompute
                 ? "When this brain writes a reply, brief or routine result, iOS sends the prompt and relevant conversation or day details to Apple's private servers."
                 : "Built into iPhone and downloaded brains process your questions and day details here. They don't switch to the cloud.")
                .font(Font.pd.secondary)
                .foregroundStyle(Color.pd.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, PDSpacing.xs)
    }

    // MARK: - Who can see it

    private var whoCanSeeIt: some View {
        YouSection(String(localized: "Who can see it", comment: "Section heading in settings · PrivacyView")) {
            ForEach(Array(StoredDataAudit.whoCanSeeIt.enumerated()), id: \.element.id) { index, promise in
                if index > 0 { RowDivider() }
                promiseRow(promise)
            }
        }
    }

    private func promiseRow(_ promise: StoredDataAudit.Promise) -> some View {
        NavRow(symbol: promise.symbol, title: promise.title, detail: promise.detail) {
            details = DetailsRequest(focus: promise.proof)
        }
        .accessibilityHint("Shows the proof")
    }

    // MARK: - What leaves the phone

    private var whatLeaves: some View {
        YouSection(String(localized: "What leaves the phone", comment: "Section heading in settings · PrivacyView"), footnote: String(localized: "Pocketd Pro purchases and restores go through Apple's App Store.", comment: "Footnote under a settings section · PrivacyView")) {
            if model.isUsingPrivateCloudCompute || model.cloudStatus.isListed {
                promiseRow(StoredDataAudit.cloudRequests)
                RowDivider()
            }
            promiseRow(StoredDataAudit.brainDownloads)
            RowDivider()
            usageDataSwitch
            TextLink(String(localized: "What this shares", comment: "Link button · PrivacyView")) {
                details = DetailsRequest(focus: .usage)
            }
            .padding(.leading, PDMetric.iconTileSmall + PDSpacing.s)
            .padding(.bottom, PDSpacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The switch at the trailing edge, like every other switch row.
    ///
    /// `ToggleRow` lets a wide control drop under the words when the title
    /// would not fit beside it on one line — right for a menu or a value, and
    /// what put this switch under its three lines of text, alone on the left,
    /// at the default size. A switch is narrow enough to stay beside the words
    /// while they wrap; at the accessibility sizes it goes under them like
    /// every other row's does.
    private var usageDataSwitch: some View {
        let isOn = Binding(
            get: { model.analyticsConsent.permitsSending },
            set: { model.setAnalyticsConsent($0 ? .granted : .refused) }
        )
        return RowShell(
            symbol: "chart.bar",
            title: String(localized: "Share Usage Data", comment: "Settings row label · PrivacyView"),
            detail: StoredDataAudit.usageDataDetail,
            trailingPlacement: typeSize.isAccessibilitySize ? .adaptive : .pinned
        ) {
            Toggle("Share Usage Data", isOn: isOn)
                .labelsHidden()
                .tint(Color.pd.accent)
        }
        .accessibilityRepresentation {
            Toggle("Share Usage Data", isOn: isOn)
                .accessibilityHint(StoredDataAudit.usageDataDetail)
        }
    }

    // MARK: - What you can delete

    private var whatYouCanDelete: some View {
        let conversations = audit.conversations
        let plan = audit.deletionPlan(model)
        let measuring = audit.survey == nil

        return YouSection(String(localized: "What you can delete", comment: "Section heading in settings · PrivacyView")) {
            if measuring {
                RowShell(symbol: "trash", title: String(localized: "Conversations", comment: "Settings row label · PrivacyView"), detail: String(localized: "Counting…", comment: "Row description · PrivacyView")) { EmptyView() }
            } else if conversations.fileCount + conversations.remnantCount > 0 {
                ActionRow(
                    symbol: "trash",
                    title: String(localized: "Delete conversations", comment: "Button label · PrivacyView"),
                    // Files this build cannot open are still conversations
                    // somebody had, so they are counted by size rather than
                    // reported as "0 conversations" beside a non-zero size.
                    detail: conversations.readableCount > 0
                        ? "\(Format.counted(conversations.readableCount, "conversation")) · \(pdBytes(conversations.byteCount))"
                        : String(localized: "\(pdBytes(conversations.byteCount)) of conversation files", comment: "Row description · PrivacyView"),
                    isDestructive: true
                ) {
                    pending = .conversations
                }
            } else {
                RowShell(symbol: "trash", title: String(localized: "Conversations", comment: "Settings row label · PrivacyView"), detail: String(localized: "None on this iPhone", comment: "Row description · PrivacyView")) { EmptyView() }
            }
            RowDivider()
            if measuring {
                RowShell(symbol: "trash", title: String(localized: "Everything Pocketd stores", comment: "Settings row label · PrivacyView"), detail: String(localized: "Counting…", comment: "Row description · PrivacyView")) { EmptyView() }
            } else if !plan.isEmpty {
                ActionRow(
                    symbol: "trash",
                    title: String(localized: "Delete everything Pocketd stores", comment: "Button label · PrivacyView"),
                    detail: String(localized: "\(pdBytes(plan.byteCount)) on this iPhone", comment: "Row description · PrivacyView"),
                    isDestructive: true
                ) {
                    pending = .everything
                }
            } else {
                RowShell(symbol: "trash", title: String(localized: "Everything Pocketd stores", comment: "Settings row label · PrivacyView"), detail: String(localized: "Nothing left to delete", comment: "Row description · PrivacyView")) { EmptyView() }
            }
            if let freed = audit.lastFreed {
                Text("\(freed) freed.")
                    .font(Font.pd.footnote)
                    .foregroundStyle(Color.pd.positive)
                    .padding(.leading, PDMetric.iconTileSmall + PDSpacing.s)
                    .padding(.bottom, PDSpacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - The details

    private var seeTheDetails: some View {
        PDCard(padding: PDSpacing.m) {
            NavRow(
                symbol: "doc.text.magnifyingglass",
                title: String(localized: "See the details", comment: "Settings row label · PrivacyView"),
                detail: String(localized: "Files on this iPhone, permissions and the services Pocketd uses", comment: "Row description · PrivacyView")
            ) {
                details = DetailsRequest(focus: nil)
            }
        }
    }

    // MARK: - Confirmation

    private enum Pending: Identifiable, Equatable {
        case conversations
        case everything

        var id: Self { self }

        var title: String {
            switch self {
            case .conversations: String(localized: "Delete every conversation?", comment: "Title · PrivacyView")
            case .everything: String(localized: "Delete everything Pocketd stores?", comment: "PrivacyView")
            }
        }

        var confirmTitle: String { String(localized: "Delete", comment: "Title · PrivacyView") }
    }

    private func message(for action: Pending) -> String {
        switch action {
        case .conversations:
            audit.conversations.deletionMessage
        case .everything:
            audit.deletionConfirmation(model)
        }
    }

    private func perform(_ action: Pending) async {
        switch action {
        case .conversations: await audit.deleteAllConversations(model)
        case .everything: await audit.deleteEverythingDeletable(model)
        }
        if let freed = audit.lastFreed {
            toasts.show(String(localized: "\(freed) freed", comment: "Short toast message · PrivacyView"), symbol: "trash")
        }
    }
}

// MARK: - Previews

#Preview("Privacy light") {
    NavigationStack { PrivacyView() }
        .environment(AppModel())
        .environment(Navigator())
        .environment(ToastCenter())
}

#Preview("Privacy dark") {
    NavigationStack { PrivacyView() }
        .environment(AppModel())
        .environment(Navigator())
        .environment(ToastCenter())
        .preferredColorScheme(.dark)
}
