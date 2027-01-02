import Foundation
import Observation
import PocketdKit

/// The Share Usage Data switch, and the one door every event goes through.
///
/// The events, their properties and what they may never carry are the iPhone app's (`AnalyticsEvent`). On from the first
/// launch, as there; the welcome screen says so and says where the switch is.
@MainActor
@Observable
final class UsageData {
    private(set) var consent: AnalyticsConsent
    private(set) var reviewDue = false
    private static let reviewKey = "pocketd.reviewState"

    @ObservationIgnored let product: ProductAnalytics
    @ObservationIgnored private let sink: any AnalyticsSink
    @ObservationIgnored private let defaults: UserDefaults

    init(sink: any AnalyticsSink, defaults: UserDefaults) {
        self.sink = sink
        self.defaults = defaults
        // Nothing is stored until the switch is used, and nothing stored means on.
        consent = defaults.string(forKey: Keys.analyticsConsent).flatMap(AnalyticsConsent.init(rawValue:)) ?? .granted
        product = ProductAnalytics(sink: sink, defaults: defaults)
        // Text on a Mac has one size, set by the app.
        product.context.typeSize = .standard
    }

    private var review: ReviewMoment.State {
        get {
            guard let data = defaults.data(forKey: Self.reviewKey),
                  let state = try? JSONDecoder().decode(ReviewMoment.State.self, from: data) else { return .init() }
            return state
        }
        set { if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: Self.reviewKey) } }
    }

    /// Review eligibility is local, including when usage reporting is off.
    func usefulAnswer(now: Date = .now) {
        review.toolBackedAnswers += 1
        reviewDue = ReviewMoment.shouldAsk(review, version: PocketdKit.version, now: now)
    }

    func askedForReview(now: Date = .now) {
        reviewDue = false
        review.lastAsked = now
        review.lastVersion = PocketdKit.version
    }

    func share(_ on: Bool) {
        let new: AnalyticsConsent = on ? .granted : .refused
        guard new != consent else { return }
        consent = new
        product.consentChanged()
        defaults.set(new.rawValue, forKey: Keys.analyticsConsent)
        // Refusing discards what is queued and the identifier with it; it does not only stop adding to the queue.
        if on { sink.resume() } else { sink.stopAndForget() }
    }

    func record(_ event: AnalyticsEvent) {
        switch event {
        case .appOpened: if review.firstLaunch == nil { review.firstLaunch = Date() }
        case .paywallViewed, .errorShown, .purchaseFailed:
            reviewDue = false
            review.lastInterruption = Date()
        default: break
        }
        product.record(event, consent: consent)
    }

    /// For something that began earlier, such as a reply: dropped if sharing was off when it did.
    func record(_ event: AnalyticsEvent, since start: Date) {
        product.record(event, since: start, consent: consent)
    }

    func observe(_ requests: [RequestLogEntry]) {
        product.observeRequests(requests, consent: consent)
    }
}

/// What the Mac app puts on each event: the iPhone app's properties, and which app it was.
enum MacEventProperties {
    static let platform = "platform"

    static func values(
        for event: AnalyticsEvent,
        environment: AnalyticsInstallEnvironment,
        context: AnalyticsContext?
    ) -> [String: AnalyticsValue] {
        var values = event.properties(installEnvironment: environment, context: context)
        values[platform] = .string("mac")
        return values
    }
}
