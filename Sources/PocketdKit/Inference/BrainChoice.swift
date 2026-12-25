import Foundation

/// Which brain answers the phone's own questions: the conversation, the daily
/// brief and the routines.
///
/// The built-in model and GGUF downloads run locally. Apple's cloud model is
/// a separate, explicit choice for this phone. The LAN server always uses a
/// downloaded model and never inherits a phone's choice of either Apple model.
public enum BrainChoice: Sendable, Hashable {
    /// Apple Intelligence, through FoundationModels. iOS 26 and later.
    case builtIn
    /// A person explicitly chose to have Apple process requests in Private Cloud Compute.
    case privateCloudCompute
    /// A GGUF brain on disk, by its `ModelRecord.id`.
    case downloaded(id: String)

    /// The model id the rest of the app files this choice under — the
    /// conversation's analytics, a brief's `source`, the engine's residency.
    public var modelID: String {
        switch self {
        case .builtIn: ModelRecord.builtInID
        case .privateCloudCompute: ModelRecord.privateCloudComputeID
        case let .downloaded(id): id
        }
    }

    public var isBuiltIn: Bool { self == .builtIn }

    /// Only GGUF records can be served, downloaded or offloaded by Pocketd.
    public var isAppleManaged: Bool { self == .builtIn || self == .privateCloudCompute }

    public init(residentID: String) {
        switch residentID {
        case ModelRecord.builtInID: self = .builtIn
        case ModelRecord.privateCloudComputeID: self = .privateCloudCompute
        default: self = .downloaded(id: residentID)
        }
    }

    /// Revalidate at dispatch: a request queued against a local model (or a
    /// network client's "any model") must not cross a subsequent switch to PCC.
    public static func validateCloudRoute(_ request: GenerationRequest, selected: Self?) throws {
        if selected == .privateCloudCompute {
            guard request.modelID == ModelRecord.privateCloudComputeID else {
                throw InferenceError.modelMismatch(requested: request.modelID, loaded: ModelRecord.privateCloudComputeID)
            }
            if case .network = request.origin { throw InferenceError.modelNotFound(request.modelID) }
        } else if request.modelID == ModelRecord.privateCloudComputeID {
            throw InferenceError.noModelLoaded
        }
    }
}

// MARK: - Persistence

public extension BrainChoice {
    /// Where the choice lives. Its own key rather than `pocketd.loadedModel`,
    /// which keeps meaning "the downloaded brain the engine should hold": the
    /// server needs that answer whichever brain the phone is talking to, and
    /// one key answering two questions is how a user who picked Apple's model
    /// finds the server has stopped serving.
    static let defaultsKey = "pocketd.brainChoice"

    /// A stable provider identifier, independent of its translated display name.
    var storedValue: String {
        switch self {
        case .builtIn: "builtIn"
        case .privateCloudCompute: "privateCloudCompute"
        case let .downloaded(id): "downloaded:\(id)"
        }
    }

    /// `nil` for anything this build did not write, including an empty id.
    /// A choice that cannot be read is no choice, and "no choice" has a
    /// well-defined answer (see `effective`); a guess does not.
    init?(storedValue: String) {
        if storedValue == "privateCloudCompute" { self = .privateCloudCompute; return }
        if storedValue == "builtIn" {
            self = .builtIn
            return
        }
        let prefix = "downloaded:"
        guard storedValue.hasPrefix(prefix) else { return nil }
        let id = String(storedValue.dropFirst(prefix.count))
        guard !id.isEmpty, !BrainChoice(residentID: id).isAppleManaged else { return nil }
        self = .downloaded(id: id)
    }

    /// What this phone chose, or what it implicitly chose before the choice
    /// existed.
    ///
    /// Everyone who installed a version before this one picked a downloaded
    /// brain by downloading it, and `pocketd.loadedModel` is the record of
    /// that. Reading it as their choice keeps an upgrade from switching their
    /// brain under them — and does not write it, so nothing is decided on
    /// their behalf until they decide.
    static func load(
        from defaults: UserDefaults = .standard,
        legacyLoadedModelKey: String = "pocketd.loadedModel"
    ) -> BrainChoice? {
        if let raw = defaults.string(forKey: defaultsKey), let stored = BrainChoice(storedValue: raw) {
            return stored
        }
        guard let legacy = defaults.string(forKey: legacyLoadedModelKey), !legacy.isEmpty,
              !BrainChoice(residentID: legacy).isAppleManaged
        else { return nil }
        return .downloaded(id: legacy)
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(storedValue, forKey: Self.defaultsKey)
    }
}

// MARK: - Deciding

public extension BrainChoice {
    enum LocalUse: Sendable, Equatable { case other, selected, temporary }

    /// A restored cloud choice can temporarily resolve to a local brain. The
    /// picker must still offer a way to make that local choice permanent.
    static func localUse(of local: Self, saved: Self?, effective: Self?, residentID: String?) -> LocalUse {
        guard local != .privateCloudCompute, effective == local else { return .other }
        if saved == .privateCloudCompute { return residentID == local.modelID ? .temporary : .other }
        return .selected
    }

    /// Which brain the phone should actually use, given what was chosen and
    /// what is true now.
    ///
    /// The choice is kept as the user made it, and this answers a different
    /// question: what can answer *today*. They differ in three cases, all of
    /// them about something disappearing.
    ///
    /// - The built-in brain on a phone that can no longer run it at all — a
    ///   backup restored onto an older iPhone — or cannot run it in the
    ///   phone's language. Apple Intelligence being turned off or still
    ///   downloading is *not* this case: those are fixable by the user, the
    ///   Brain page says how, and quietly swapping in a 2 GB download because a
    ///   switch was off would be a surprise in the wrong direction.
    /// - A downloaded brain that has been removed. The next installed one
    ///   stands in, which is what the app did before this type existed.
    /// - Nothing chosen yet. A phone that can use the built-in brain uses it —
    ///   it needs nothing and reads the day — otherwise the first installed
    ///   download, otherwise nothing, and the caller shows the choice.
    ///
    /// - Parameter installed: Downloaded brain ids, in the order the caller
    ///   prefers them (the app passes its installed list as it shows it).
    static func effective(
        chosen: BrainChoice?,
        builtIn: BuiltInBrainAvailability,
        installed: [String],
        cloud: AppleCloudStatus = .unavailable
    ) -> BrainChoice? {
        let downloads = installed.filter { !BrainChoice(residentID: $0).isAppleManaged }
        let fallback: BrainChoice? = downloads.first.map { .downloaded(id: $0) }
        switch chosen {
        case .builtIn:
            return builtIn.canNeverAnswer ? fallback : .builtIn
        case .privateCloudCompute:
            // A restored preference cannot enable a server on an unsupported
            // device. A temporary readiness or quota change keeps the choice
            // visible, without replaying a request on some other provider.
            if cloud != .unavailable { return .privateCloudCompute }
            return builtIn == .available ? .builtIn : fallback
        case let .downloaded(id):
            if downloads.contains(id) { return .downloaded(id: id) }
            if let fallback { return fallback }
            return builtIn == .available ? .builtIn : nil
        case nil:
            if builtIn == .available { return .builtIn }
            return fallback
        }
    }

    /// The brain to put in front of someone choosing, or `nil` when there is
    /// nothing worth recommending.
    ///
    /// The built-in brain whenever it is ready: nothing to download, nothing to
    /// wait for, and it reads the day. Otherwise the download the caller picked
    /// for this phone (`StarterModels.recommended` today) — but only if it can
    /// read the day too. "Recommendations everywhere offer only brains that can
    /// read your day" is a product rule, and it is enforced here as well as in
    /// the catalogue because recommending a brain that answers "what's on
    /// today?" by inventing a day is the failure the rule was written after.
    ///
    /// Still downloading counts as not ready. Apple's model arrives on its own
    /// schedule — Wi-Fi, power, sometimes hours — and an intro that recommends
    /// a wait of unknown length over a four-minute download has picked the
    /// wrong first impression. The built-in option is still offered, marked
    /// "Getting ready", for anyone who would rather wait.
    static func recommended(
        builtIn: BuiltInBrainAvailability,
        download: ModelRecord?
    ) -> BrainChoice? {
        if builtIn == .available { return .builtIn }
        guard let download, download.toolSupport.isYes else { return nil }
        return .downloaded(id: download.id)
    }
}

// MARK: - The built-in brain's availability

/// Whether Apple's on-device model can answer on this phone right now.
///
/// The Kit's own copy of `SystemLanguageModel.Availability`, because the Kit
/// does not link FoundationModels and every screen that has to word this is
/// tested here. The app maps Apple's reasons onto these in one place
/// (`SystemModelEngine.availability`).
public enum BuiltInBrainAvailability: String, Sendable, Equatable, CaseIterable {
    /// Ready to answer.
    case available
    /// The phone can run it and Apple Intelligence is off in Settings.
    case turnedOff
    /// The phone can run it, it is on, and Apple's model is still arriving.
    case gettingReady
    /// Apple's model is there but does not support the phone's language.
    /// `SystemLanguageModel.availability` says `.available` here; only
    /// `supportsLocale()` knows, and a question in that language would fail
    /// with an error rather than an answer.
    case unsupportedLanguage
    /// This iPhone, its iOS version or its region cannot run it at all. Also
    /// what an unknown future reason maps to: when there is nothing true to
    /// say, the option is not shown.
    case notEligible

    /// Whether nothing the user can do in Settings will make it answer, so
    /// the phone should use a downloaded brain instead.
    public var canNeverAnswer: Bool {
        switch self {
        case .notEligible, .unsupportedLanguage: true
        case .available, .turnedOff, .gettingReady: false
        }
    }
}

public extension BuiltInBrainAvailability {
    /// The languages Pocketd is in that Apple's model answers in, as its
    /// framework listed them on iOS 27.2. Used for one thing only, telling
    /// "on its way" from "never"; `supportsLocale()` is asked first.
    static let spokenLanguages: Set<String> = [
        "en", "da", "de", "es", "fr", "it", "ja", "ko", "nb", "nl", "pt-BR", "pt-PT", "sv", "tr", "vi", "zh-Hans", "zh-Hant"
    ]

    /// What the framework's answer means to somebody reading Pocketd in
    /// `language`.
    ///
    /// iOS can say "not ready" for a language the model does not have, exactly
    /// as it does while the model downloads, and that wait has no end: Ask
    /// promised an Arabic question would go "as soon as it's ready", and setup
    /// would list the choice. Seen in the app, in Arabic and Hindi, on the iOS
    /// 27.2 simulator; a command-line tool there was told "available", so ask
    /// from the app. Turning Apple Intelligence on would not help in such a
    /// language either, so neither answer is passed on in one.
    ///
    /// - Parameter supported: `SystemLanguageModel.supportsLocale()`.
    func reading(in language: String = AppLanguage.current, supported: Bool) -> BuiltInBrainAvailability {
        switch self {
        case .available: supported ? .available : .unsupportedLanguage
        case .gettingReady, .turnedOff: supported || Self.spokenLanguages.contains(language) ? self : .unsupportedLanguage
        case .unsupportedLanguage, .notEligible: self
        }
    }
}

/// How the built-in brain is presented, in one place, so the Brain page,
/// onboarding and the You row cannot word it three ways.
///
/// Copy follows ideal-ui.md §3.5–§3.7: "Apple Intelligence" is the name for
/// the model, "Built into iPhone" is the name for the choice, and nothing here
/// mentions tokens, context, model names or iOS internals.
public struct BuiltInBrainOffer: Sendable, Equatable {
    public enum Status: Sendable, Equatable {
        case ready
        case gettingReady
        case turnedOff
        case unsupportedLanguage
    }

    /// Whether the option exists on this phone at all. A phone that can never
    /// run it is not shown a disabled row; it is shown the download alone.
    public var isListed: Bool
    /// Whether choosing it does something now or later. False only where the
    /// row is not listed and the quiet line below stands in for it.
    public var canChoose: Bool
    public var status: Status?
    /// The grey line under "Built into iPhone" on the Brain page card.
    public var detail: String?
    /// The one quiet line the Brain page shows instead of the card when the
    /// phone could run it but Apple Intelligence is off.
    public var footnote: String?
    /// The link under that footnote, which opens Settings.
    public var settingsAction: String?

    public static let title = String(localized: "Built into iPhone", bundle: .module, comment: "Button label · BrainChoice")
    public static let provider = String(localized: "Apple Intelligence", bundle: .module, comment: "Title · BrainChoice")
    /// Onboarding's option row, beside the download's.
    public static let onboardingDetail = String(localized: "Ready now, nothing to download", bundle: .module, comment: "Explanatory text · BrainChoice")
    public static let readyDetail = String(localized: "Apple Intelligence · Nothing to download · Ready", bundle: .module, comment: "Explanatory text · BrainChoice")
    public static let gettingReadyDetail = String(localized: "Apple Intelligence · Nothing to download · Getting ready", bundle: .module, comment: "Explanatory text · BrainChoice")
    public static let unavailableFootnote = String(localized: "Built-in AI isn't available on this iPhone.", bundle: .module, comment: "Explanatory text · BrainChoice")
    public static let languageFootnote = String(localized: "Built-in AI doesn't speak your iPhone's language yet.", bundle: .module, comment: "Explanatory text · BrainChoice")
    public static let turnOnAction = String(localized: "Turn on Apple Intelligence in Settings", bundle: .module, comment: "Button label · BrainChoice")

    public static func make(for availability: BuiltInBrainAvailability) -> BuiltInBrainOffer {
        switch availability {
        case .available:
            BuiltInBrainOffer(
                isListed: true, canChoose: true, status: .ready,
                detail: readyDetail, footnote: nil, settingsAction: nil
            )
        case .gettingReady:
            // Choosable: the choice is remembered and starts answering the
            // moment Apple's model lands, with the conversation saying
            // "getting ready" in between.
            BuiltInBrainOffer(
                isListed: true, canChoose: true, status: .gettingReady,
                detail: gettingReadyDetail, footnote: nil, settingsAction: nil
            )
        case .turnedOff:
            BuiltInBrainOffer(
                isListed: false, canChoose: false, status: .turnedOff,
                detail: nil, footnote: unavailableFootnote, settingsAction: turnOnAction
            )
        case .unsupportedLanguage:
            // One short line and no action: changing the iPhone's language to
            // suit an app is not a fix anybody should be offered.
            BuiltInBrainOffer(
                isListed: false, canChoose: false, status: .unsupportedLanguage,
                detail: nil, footnote: languageFootnote, settingsAction: nil
            )
        case .notEligible:
            BuiltInBrainOffer(
                isListed: false, canChoose: false, status: nil,
                detail: nil, footnote: nil, settingsAction: nil
            )
        }
    }

    /// The You › Brain row's grey line when the built-in brain is the one in
    /// use. One short phrase, per §3.5.
    public static func rowStatus(for availability: BuiltInBrainAvailability) -> String {
        switch availability {
        case .available: String(localized: "Ready", bundle: .module, comment: "Status, keep short · BrainChoice")
        case .gettingReady: String(localized: "Getting ready", bundle: .module, comment: "BrainChoice")
        case .turnedOff: String(localized: "Turn on Apple Intelligence", bundle: .module, comment: "BrainChoice")
        case .unsupportedLanguage: String(localized: "Not available in your language", bundle: .module, comment: "BrainChoice")
        case .notEligible: String(localized: "Not available on this iPhone", bundle: .module, comment: "BrainChoice")
        }
    }
}

// MARK: - The built-in brain as a residency record

public extension ModelRecord {
    /// The id the built-in brain is filed under wherever the app expects a
    /// model id.
    ///
    /// A colon on purpose: downloaded ids are built from letters, digits, `-`
    /// and `.` (`HuggingFaceSearch.identifier`), so this one can never collide
    /// with a file somebody downloads, and nothing that maps ids to files on
    /// disk can mistake it for one.
    static let builtInID = "system:apple-intelligence"

    /// What `SystemModelEngine.loadedModel()` reports, so code written against
    /// `InferenceEngine` — the routine runner reads `loadedModel()` before it
    /// generates — works unchanged with the built-in brain resident.
    ///
    /// Tool support is declared rather than inferred: the engine hands every
    /// request the calendar, reminders and health tools whenever the user has
    /// them on. Nothing about it is downloaded, so every size is zero.
    static let builtIn = ModelRecord(
        id: builtInID,
        displayName: BuiltInBrainOffer.title,
        repoID: "",
        filename: "",
        parameters: "",
        quantization: "",
        sizeBytes: 0,
        contextLength: 4096,
        license: "Apple",
        toolSupport: .yes
    )

    var isBuiltInBrain: Bool { id == Self.builtInID }
}
