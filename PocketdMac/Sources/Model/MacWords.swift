import Foundation
import PocketdKit

// The iPhone app's sentences about a phone, said about a Mac. The rules behind them stay in PocketdKit; only the words
// are here, because the package's own are written for a phone and its tests hold it to them.

extension DeviceBudget.Fit {
    var words: String {
        switch self {
        case .comfortable: String(localized: "Fits well")
        case .tight: String(localized: "Tight fit")
        case .willNotFit: mac("Too big for this Mac")
        }
    }
}

extension LoadFailureReason {
    var sentence: String {
        switch self {
        case .outOfMemory: mac("It needs more memory than this Mac has free.")
        case .missingProjector, .fileMissing: mac("Part of it is missing. Download it again.")
        case .unsupportedFormat: mac("This Mac can't run it.")
        case .other: mac("It couldn't start on this Mac.")
        }
    }
}

extension DownloadInterruption {
    var sentence: String {
        switch self {
        case .connectionLost: mac("Paused. The connection was interrupted.")
        case .offline: mac("Paused. This Mac is offline.")
        }
    }
}

extension ServeCondition {
    /// What the person at the Mac is told, or nothing when it is serving.
    var macSentence: String? {
        switch self {
        case .ok: nil
        case .thermal: mac("Paused while your Mac cools down.")
        case .battery: mac("Paused because the battery is low. Plugging in resumes it.")
        }
    }
}

extension ThermalTolerance {
    var macTitle: String {
        switch self {
        case .pausesWhenHot: mac("When the Mac is hot")
        case .pausesOnlyWhenCritical: mac("Only when it is very hot")
        case .never: String(localized: "Never")
        }
    }
}

extension ProFailure {
    var macSentence: String {
        switch self {
        case .notAllowed: mac("Purchases are turned off in Screen Time on this Mac.")
        case .offline, .unavailable, .unverified, .other: sentence
        }
    }
}

/// Apple's on-device model, as this app names it.
enum BuiltInWords {
    static let title = mac("Built into your Mac")
    static let provider = "Apple Intelligence"

    static func detail(for availability: BuiltInBrainAvailability) -> String {
        switch availability {
        case .available: mac("Apple Intelligence. Nothing to download.")
        case .gettingReady: mac("Apple Intelligence is still getting ready on this Mac.")
        case .turnedOff: mac("Turn on Apple Intelligence in System Settings to use it.")
        case .unsupportedLanguage: mac("Apple Intelligence doesn't speak this Mac's language yet.")
        case .notEligible: mac("Not available on this Mac.")
        }
    }

    /// A Mac that can never run it isn't shown a choice it can't take.
    static func isListed(_ availability: BuiltInBrainAvailability) -> Bool { availability != .notEligible }
}

/// What a reply that failed says, and the one thing to do about it.
struct ReplyFailure: Equatable {
    enum Remedy: Equatable { case tryAgain, newChat, openSystemSettings, chooseBrain }

    var sentence: String
    var remedy: Remedy?

    init(sentence: String, remedy: Remedy?) {
        self.sentence = sentence
        self.remedy = remedy
    }

    /// From the error's type and never from its text: an engine's own words can quote the question it failed on.
    init(_ error: any Error) {
        if let known = SystemModelFailure.failure(for: error) {
            sentence = known == .turnedOff ? BuiltInWords.detail(for: .turnedOff) : known.display
            remedy = switch known {
            case .turnedOff: .openSystemSettings
            case .guardrail, .unsupportedLanguage: nil
            case .pictures: .chooseBrain
            case .contextExceeded: .newChat
            default: .tryAgain
            }
            return
        }
        switch error as? InferenceError {
        case let .privateCloud(_, afterWrite):
            sentence = (error as? InferenceError)?.errorDescription ?? AppleCloudStatus.unavailable.statusLine
            remedy = afterWrite ? nil : .chooseBrain
        case .contextExhausted:
            sentence = mac("This conversation got too long. Start a new chat, or raise the context limit in Settings.")
            remedy = .newChat
        case .noModelLoaded:
            sentence = mac("Pocketd has no brain to answer with yet.")
            remedy = .chooseBrain
        case .modelNotFound:
            sentence = mac("That brain isn't on this Mac any more.")
            remedy = .chooseBrain
        case .modelMismatch:
            sentence = mac("Another device switched brains while you asked.")
            remedy = .tryAgain
        default:
            sentence = String(localized: "That one didn't work.")
            remedy = .tryAgain
        }
    }
}

/// "1.11 GB", as every screen says a size.
func byteText(_ count: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
}

/// Memory is counted the way the Mac counts its own: 16 GB is 16 × 1,024³. To one place, because it is an estimate.
func memoryText(_ count: Int64) -> String {
    if count == 0 { return "0 GB" }
    let gigabytes = Double(count) / 1_073_741_824
    guard gigabytes >= 1 else { return ByteCountFormatter.string(fromByteCount: count, countStyle: .memory) }
    return "\(gigabytes.formatted(.number.precision(.fractionLength(0...1)))) GB"
}
