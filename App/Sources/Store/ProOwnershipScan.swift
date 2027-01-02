import PocketdKit
#if canImport(StoreKit)
import StoreKit

/// Keeps the access verdict separate from certainty about ownership. An
/// unverified row grants nothing, but cannot prove that the account is free.
struct ProOwnershipScan {
    private(set) var ownsPurchase = false
    private(set) var hasUnverified = false
    private(set) var isComplete = false

    /// Only the end of currentEntitlements proves absence. A listener update,
    /// including a verified revocation, is not an enumeration of ownership.
    mutating func complete(cancelled: Bool = false) { isComplete = !cancelled }

    mutating func observe<Value>(_ result: VerificationResult<Value>, isCurrentPro: (Value) -> Bool) {
        switch result {
        case let .verified(value):
            if isCurrentPro(value) { ownsPurchase = true }
        case .unverified:
            hasUnverified = true
        }
    }

    /// A missing app transaction could belong to an early supporter. Skip
    /// the unsolicited offer without changing access or blocking setup.
    func allowsIntroOffer(environment: ProAccess.StoreEnvironment?, originalAppVersion: String?) -> Bool {
        guard isComplete, !hasUnverified, !ownsPurchase else { return false }
        switch environment {
        case .production:
            guard let build = ProAccess.originalBuild(originalAppVersion) else { return false }
            return build >= ProAccess.firstBuildAfterEarlySupporters
        case .sandbox, .xcode: return true
        case .other, nil: return false
        }
    }

    func analyticsPlan(environment: ProAccess.StoreEnvironment?, originalAppVersion: String?,
                       cancelled: Bool = false) -> AnalyticsPlan {
        guard !cancelled else { return .unknown }
        if ownsPurchase { return .lifetime }
        if ProAccess.isEarlySupporter(environment: environment, originalAppVersion: originalAppVersion) {
            return .earlySupporter
        }
        return !isComplete || hasUnverified || environment == nil ? .unknown : .free
    }
}
#endif
