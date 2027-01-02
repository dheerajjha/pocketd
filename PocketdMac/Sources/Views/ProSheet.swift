import PocketdKit
import SwiftUI

/// The price is a storefront value. A missing product can be requested again without closing the sheet.
struct ProSheet: View {
    /// What the price button can say. The price is always the App Store's own string.
    enum Price: Equatable { case loading, ready(String), unavailable }

    let price: Price
    var isBusy = false
    var isRestoring = false
    /// The one sentence about how it is going, when there is one.
    var note: String?
    let buy: () -> Void
    let restore: () -> Void
    let close: () -> Void
    var retry: () -> Void = {}
    var pending = false
    var feature: ProFeature?
    @Environment(\.openURL) private var openURL

    private var benefits: [ProFeature] {
        let ordered: [ProFeature] = [.laptop, .brains, .routines]
        guard let feature else { return ordered }
        return [feature] + ordered.filter { $0 != feature }
    }

    var body: some View {
        HStack(spacing: 0) {
            Cover(step: 1, pro: true)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top) {
                    Text(ProCopy.tagline).font(.system(size: 26, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 5)
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                            .frame(width: 26, height: 26).background(Color.pd.fillTile, in: Circle()) }
                        .buttonStyle(PressStyle()).accessibilityLabel(String(localized: "Close"))
                        .keyboardShortcut(.cancelAction).accessibilityIdentifier("pro.close")
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 11) {
                        ForEach(benefits) { feature in
                            HStack(alignment: .center, spacing: 14) {
                                emblem(feature)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(feature == .laptop ? mac("Your own server") : feature.title).font(.system(size: 15, weight: .semibold))
                                    Text(feature == .laptop ? mac("Use your Mac's models from apps or a browser.") : feature.detail)
                                        .font(.system(size: 13)).foregroundStyle(Color.pd.inkSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }.accessibilityElement(children: .combine)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                }.scrollBounceBehavior(.basedOnSize)
                if price != .unavailable, !pending, note == nil {
                    Label(mac("Chat, Today and the morning brief are free."), systemImage: "checkmark.circle")
                        .font(.callout).foregroundStyle(Color.pd.accent).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.pd.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                }
                if let note = note ?? (price == .unavailable ? ProFailure.unavailable.macSentence : nil) {
                    Text(note).font(.callout).foregroundStyle(Color.pd.accent)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isStaticText)
                }
                VStack(spacing: 9) {
                    if price == .unavailable {
                        Button(String(localized: "Try again"), action: retry).buttonStyle(CommitStyle()).disabled(isRestoring)
                    } else {
                        Button(action: buy) {
                            HStack {
                                if isBusy || price == .loading { ProgressView().controlSize(.small) }
                                Text(pending ? ProCopy.waitingForApproval : title)
                            }
                        }.buttonStyle(CommitStyle()).disabled(!canBuy || pending)
                    }
                    Text(ProCopy.footer).font(.callout).foregroundStyle(Color.pd.inkSecondary)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        link(isRestoring ? ProCopy.restoring : ProCopy.restore, action: restore).disabled(isRestoring || isBusy)
                        Spacer()
                        link(ProCopy.notNow, action: close)
                    }.font(.system(size: 13, weight: .medium))
                }
                Hairline()
                HStack(spacing: 20) {
                    link(String(localized: "Terms")) { openURL(Links.terms) }
                    link(String(localized: "Privacy")) { openURL(Links.privacy) }
                }.font(.callout).frame(maxWidth: .infinity)
            }.padding(.horizontal, 26).padding(.vertical, 17)
        }
        .frame(width: 752, height: 482)
        .background(Color.pd.card)
        .tint(Color.pd.accent)
    }

    @ViewBuilder private func emblem(_ item: ProFeature) -> some View {
        ZStack {
            switch item {
            case .laptop:
                ArcLight(level: 1).frame(width: 60, height: 38).scaleEffect(1.1)
            case .brains:
                BrainPortrait(id: "smollm2-360m", size: 24).offset(x: -14, y: -4)
                BrainPortrait(id: "gemma-4-e2b", size: 24).offset(x: 14, y: -4)
                BrainPortrait(id: "qwen3-1.7b", size: 31).offset(y: 4)
            case .routines:
                DayHorizon(date: RoutineDraft.date(from: RoutineTemplate.morningBrief.defaultTime)).frame(width: 77, height: 40)
            }
        }
        .frame(width: 62, height: 46).background { NightSurface() }.clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.borderless).foregroundStyle(Color.pd.accent)
    }

    private var title: String {
        if case let .ready(price) = price { return ProCopy.unlockTitle(displayPrice: price) }
        return ProCopy.unlockTitle(displayPrice: nil)
    }

    private var canBuy: Bool {
        if case .ready = price { return !isBusy && !isRestoring }
        return false
    }
}

/// The sheet, joined to the App Store.
struct ProSheetHost: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let pro: ProStore
    let feature: ProFeature?
    var onboarding = false
    @State private var note: String?
    @State private var retried = false
    @State private var closed = false
    @State private var viewed = false
    @State private var exiting = false

    var body: some View {
        ProSheet(
            price: price, isBusy: pro.purchase == .purchasing, isRestoring: pro.isRestoring, note: note ?? status,
            buy: buy, restore: restore, close: { closed = true; finish() }, retry: {
                note = nil; retried = true; pro.clearFailure(); app.usage.record(.offer(.retry, trigger))
                Task { await pro.loadOffer() }
            }, pending: pro.purchase == .pending, feature: feature
        )
        .interactiveDismissDisabled(pro.purchase == .purchasing)
        .task {
            guard !viewed else { return }
            viewed = true
            app.usage.record(.paywallViewed(trigger: trigger))
            pro.clearFailure()
            await pro.refreshIfNeeded()
            guard !pro.isPro else { finish(); return }
            await pro.loadOffer()
        }
        .onChange(of: pro.offer, initial: true) { _, offer in
            switch offer {
            case .ready: app.usage.record(.offer(retried ? .recovered : .ready, trigger))
            case .unavailable: app.usage.record(.offer(.unavailable, trigger))
            case .loading: break
            }
        }
        .onDisappear { exiting = true; if !pro.isPro { app.usage.record(.offer(closed ? .closed : .swiped, trigger)) } }
        .onChange(of: pro.isPro) { _, isPro in if isPro { finish() } }
        .onChange(of: shownError, initial: true) { _, error in
            if let error { app.usage.record(.errorShown(area: error.area, code: error.code)) }
        }
    }

    private var price: ProSheet.Price {
        switch pro.offer {
        case .loading: .loading
        case let .ready(price): .ready(price)
        case .unavailable: .unavailable
        }
    }

    private var status: String? {
        switch pro.purchase {
        case .pending: nil
        case let .failed(failure): failure.macSentence
        case .idle, .purchasing: nil
        }
    }

    private var trigger: AnalyticsPaywallTrigger {
        switch feature {
        case .laptop?: .laptop
        case .routines?: .routines
        case .brains?: .brains
        case nil: onboarding ? .onboarding : .pro
        }
    }

    private struct ShownError: Equatable {
        var area: AnalyticsErrorArea
        var code: Int
    }

    /// Only what is on screen, in the order the sheet shows it: a restore's note hides a price that didn't load.
    private var shownError: ShownError? {
        if note != nil { return pro.restoreAnalyticsErrorCode.map { ShownError(area: .restore, code: $0) } }
        if case .failed = pro.purchase { return ShownError(area: .purchase, code: pro.purchaseAnalyticsErrorCode ?? -1) }
        return pro.offer == .unavailable && pro.purchase == .idle ? ShownError(area: .purchase, code: -1) : nil
    }

    private func finish() {
        guard !exiting else { return }
        exiting = true
        dismiss()
    }

    private func buy() {
        app.usage.record(.offer(.cta, trigger))
        note = nil
        Task { if await pro.buy() { finish() } }
    }

    private func restore() {
        note = nil
        Task {
            switch await pro.restore() {
            case .restored: finish()
            case .nothingToRestore: note = ProCopy.nothingToRestore
            case let .failed(failure): note = failure.macSentence
            case .cancelled: break
            }
        }
    }
}
