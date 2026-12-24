import Foundation

/// The intro's decisions, as plain values the tests can walk through.
///
/// The first run used to be eight screens, and the screens decided things for
/// themselves: the brain screen offered a 386 MB download to a phone that had
/// finished downloading it a minute earlier, the morning-brief screen added a
/// second "Morning brief" on every replay, and the last screen promised "I'll
/// answer the moment the brain is ready" under a card that said it was ready.
/// Each of those was a rule written inside a `body`, where nothing could test
/// it. The rules now live here, and the five screens only draw what these
/// functions say.
public enum Intro {}

// MARK: - The five screens

public extension Intro {

    /// The screens, in the order they are shown.
    enum Screen: Int, Sendable, CaseIterable, Comparable {
        /// "Meet Pocketd." The promises and the usage-data sentence.
        case meet
        /// "Choose how Pocketd thinks." The processing choices this phone can offer.
        case brain
        /// "Connect your day." Calendar, Reminders and Health on one screen.
        case connect
        /// "Get your day every morning." The morning brief.
        case everyMorning
        /// "You're all set." What is connected, the name, whether Pocketd is ready.
        case allSet

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

        /// The funnel's name for this screen.
        ///
        /// `OnboardingStep` still lists the eight screens of the old intro and
        /// is the analytics schema's to change, not this file's. Each new screen
        /// reports the old one it took the place of — the three permission
        /// screens became one, and it reports the first of them — so the funnel
        /// keeps its order and a chart spanning both intros still reads.
        public var analyticsStep: OnboardingStep {
            switch self {
            case .meet: .welcome
            case .brain: .brain
            case .connect: .calendar
            case .everyMorning: .morningBrief
            case .allSet: .ready
            }
        }
    }
}

// MARK: - Choosing how Pocketd thinks

public extension Intro {

    /// What the brain screen offers, which row starts selected, and what
    /// Continue does.
    ///
    /// Recommendations and fresh defaults are local. Only a person's own
    /// choice can put a check beside the row that sends a request off the phone.
    ///
    /// The rule this type exists for is the walkthrough's re-download: going
    /// Back to this screen after the download had finished offered "Download
    /// and continue · 386 MB" again, and tapping it fetched the whole file a
    /// second time. A brain that is on the phone is described as on the phone
    /// — whatever was recommended — and Continue never fetches it.
    struct BrainPlan: Sendable, Equatable {
        public static let draftKey = "pd.intro.brainDraft"

        /// The raw value can remember a highlighted row across an interrupted
        /// intro. It is not the persisted `BrainChoice` used for inference.
        public enum Option: String, Sendable, Hashable {
            case builtIn
            case download
            case privateCloudCompute
        }

        /// The built-in row, when the phone can offer it.
        public enum BuiltIn: Sendable, Equatable {
            /// Apple Intelligence is on and its model is here.
            case ready
            /// Apple Intelligence is on and Apple is still fetching its model.
            /// Choosable: the choice is kept and Pocketd answers once it lands.
            case gettingReady
        }

        /// The download row: which brain, and where it stands.
        public enum Download: Sendable, Equatable {
            /// Not on this phone. Size and time on screen; Continue fetches it.
            case offer(ModelRecord)
            /// On its way now.
            case arriving(ModelRecord)
            /// On this phone already. Never fetched again.
            case onPhone(ModelRecord)

            public var record: ModelRecord {
                switch self {
                case let .offer(record), let .arriving(record), let .onPhone(record): record
                }
            }
        }

        /// How the screen is laid out.
        public enum Layout: Sendable, Equatable {
            /// A built-in or cloud option, with the download when one fits.
            case choice
            /// No built-in option on this phone: the one recommended download.
            case downloadOnly
            /// Nothing can be offered. Said once; the intro carries on.
            case nothingFits
        }

        /// What Continue does with the selected row.
        public enum Action: Sendable, Equatable {
            /// The selected brain is the one already set. Move on.
            case nothing
            case useBuiltIn
            case usePrivateCloudCompute
            /// Choose a download that is here or already arriving.
            case useDownloaded(id: String)
            /// Fetch it, and choose it.
            case download(ModelRecord)
        }

        public var builtIn: BuiltIn?
        public var download: Download?
        public var cloud: AppleCloudStatus
        /// The brain already set on this phone. Its row says "Ready" (or how
        /// far it has got), and choosing it again does nothing.
        public var inUse: Option?
        /// The "Recommended" mark. Only while nothing is set: on a replay the
        /// brain in use is the answer, and a badge on the other row would read
        /// as advice to switch.
        public var recommended: Option?
        /// An existing choice, otherwise the local default. Cloud is never a
        /// fresh default, even when it is the only brain that can answer.
        public var preselected: Option?

        public var layout: Layout {
            if builtIn != nil || cloud.isListed || inUse == .privateCloudCompute { return .choice }
            if download != nil { return .downloadOnly }
            return .nothingFits
        }

        /// The plan for a phone in this state.
        ///
        /// - Parameters:
        ///   - chosen: The brain the person chose, as `BrainChoice.load()`
        ///     reads it (a v1 install's loaded model counts).
        ///   - builtIn: Whether Apple's model can answer here.
        ///   - installed: Downloaded brains on this phone.
        ///   - arriving: Brains downloading right now.
        ///   - recommendation: `BrainRecommendation.recommended(for:)` — the one
        ///     download Pocketd recommends on this phone, already limited to
        ///     brains that read your day.
        public static func make(
            chosen: BrainChoice?,
            builtIn availability: BuiltInBrainAvailability,
            cloud: AppleCloudStatus = .unavailable,
            installed: [ModelRecord],
            arriving: [ModelRecord],
            recommendation: ModelRecord?
        ) -> BrainPlan {
            // The Brain page's rule, not a second copy of it: listed when
            // Apple Intelligence is on, whether or not its model has landed.
            let offer = BuiltInBrainOffer.make(for: availability)
            let builtIn: BuiltIn? = offer.isListed
                ? (offer.status == .ready ? .ready : .gettingReady)
                : nil

            let chosenID: String? = if case let .downloaded(id) = chosen { id } else { nil }
            let pickID = recommendation?.id

            // What is on the phone outranks what could be fetched. A brain that
            // reads the day is the answer, the chosen one first; the
            // recommendation itself counts as here even when it cannot — which
            // only a debug override produces, and which is still not a reason
            // to fetch a file twice. A chat-only brain somebody kept from v1 is
            // not offered: the recommendation is, as the upgrade it is.
            let download: Download?
            if let here = installed.first(where: { $0.id == chosenID && $0.dayAccess().readsYourDay })
                ?? installed.first(where: { $0.dayAccess().readsYourDay })
                ?? installed.first(where: { $0.id == pickID }) {
                download = .onPhone(here)
            } else if let coming = arriving.first(where: { $0.id == chosenID })
                ?? arriving.first(where: { $0.id == pickID })
                ?? arriving.first(where: { $0.dayAccess().readsYourDay }) {
                download = .arriving(coming)
            } else if let recommendation {
                download = .offer(recommendation)
            } else {
                download = nil
            }

            // In use only when it is really there or really coming. A chosen
            // download that stopped half-way is back to an offer, so Continue
            // picks it up again instead of moving on with nothing arriving.
            let inUse: Option?
            switch chosen {
            case .builtIn:
                inUse = builtIn == nil ? nil : .builtIn
            case .privateCloudCompute:
                // A daily limit or temporary outage doesn't revoke a choice.
                // An unsupported runtime still must not advertise this row.
                inUse = cloud.isListed || cloud == .notReady ? .privateCloudCompute : nil
            case let .downloaded(id):
                switch download {
                case let .onPhone(record)?, let .arriving(record)?:
                    inUse = record.id == id ? .download : nil
                case .offer?, nil:
                    inUse = nil
                }
            case nil:
                inUse = nil
            }

            let recommended: Option?
            if inUse != nil {
                recommended = nil
            } else {
                switch BrainChoice.recommended(builtIn: availability, download: recommendation) {
                case .builtIn?: recommended = builtIn == nil ? nil : .builtIn
                case .downloaded?: recommended = download == nil ? nil : .download
                case .privateCloudCompute?, nil: recommended = nil
                }
            }

            let chosenDownload = chosenID != nil && chosenID == download?.record.id
            let localFallback: Option? = download != nil ? .download : (builtIn != nil ? .builtIn : nil)
            return BrainPlan(
                builtIn: builtIn,
                download: download,
                cloud: cloud,
                inUse: inUse,
                recommended: recommended,
                preselected: inUse ?? (chosenDownload ? .download : nil) ?? recommended ?? localFallback
            )
        }

        public func canSelect(_ option: Option) -> Bool {
            switch option {
            case .builtIn: builtIn != nil
            case .download: download != nil
            case .privateCloudCompute: (cloud.isListed && cloud.canChoose) || inUse == .privateCloudCompute
            }
        }

        public func selection(forDraft draft: Option?) -> Option? {
            // If the tapped row vanishes, leave the choice open. In particular
            // never substitute a saved cloud choice for a tap on a local row.
            (draft ?? preselected).flatMap { canSelect($0) ? $0 : nil }
        }

        /// `nil` keeps the person on this screen; `.nothing` moves on without
        /// changing their brain. An unavailable choice and a saved one differ.
        public func action(for selection: Option?) -> Action? {
            guard let selection else {
                return builtIn == nil && download == nil && !canSelect(.privateCloudCompute) ? .nothing : nil
            }
            guard canSelect(selection) else { return nil }
            if selection == inUse { return .nothing }
            switch selection {
            case .builtIn:
                return .useBuiltIn
            case .privateCloudCompute:
                return .usePrivateCloudCompute
            case .download:
                switch download {
                case let .offer(record)?:
                    return .download(record)
                case let .arriving(record)?, let .onPhone(record)?:
                    return .useDownloaded(id: record.id)
                case nil:
                    return nil
                }
            }
        }

        public func primaryTitle(for selection: Option?) -> String {
            if case .download = action(for: selection) { return Intro.Copy.downloadAndContinue }
            if selection == nil, layout == .downloadOnly, case .offer? = download { return Intro.Copy.downloadAndContinue }
            return String(localized: "Continue", bundle: .module, comment: "Title · Intro")
        }
    }
}

// MARK: - Connecting your day

public extension Intro {

    /// Where one of Calendar, Reminders and Health stands on the connect
    /// screen.
    ///
    /// Read from the switch and from iOS each time the screen draws, never
    /// remembered by the screen: going Back and forward, or replaying the
    /// intro, has to show what is true now rather than what was tapped.
    enum SourceStatus: Sendable, Equatable {
        /// Nothing asked yet, or switched off in Pocketd. The Continue pill.
        case notConnected
        case connected
        /// iOS said no. A trip to the Settings app is the only fix, and the
        /// row's tap takes it.
        case offInSettings
        /// Screen Time or a profile. Nothing on Pocketd's Settings page helps.
        case blocked
        /// This iPhone has no such store.
        case unavailable
        /// The question could not be put. One plain sentence, and Try again.
        case couldNotAsk(reason: String)
        /// Being asked right now — the iOS sheet is up, or about to be.
        ///
        /// Its own state because the door turns the switch on *before* iOS
        /// answers, and Health never reports a grant: read from the switch
        /// alone, the row said "Connected" behind the sheet that was still
        /// asking — and, on a build whose Health sheet never comes, said it
        /// for as long as the screen was open.
        case asking

        /// From the switch and the standing grant.
        ///
        /// Health never reports a read grant, so a Health switch that is on
        /// and was not refused by an error is connected — "On", never "Needs
        /// attention" (ideal-ui §3.5).
        public static func of(_ ability: Ability, isOn: Bool, grant: AbilityGrant) -> SourceStatus {
            if grant == .unavailable { return .unavailable }
            if ability == .health {
                if case let .failed(reason) = grant {
                    return isOn ? .couldNotAsk(reason: reason) : .notConnected
                }
                return isOn ? .connected : .notConnected
            }
            switch grant {
            case .granted: return isOn ? .connected : .notConnected
            case .refused: return .offInSettings
            case .restricted: return .blocked
            // Add-only reads nothing, and a second request can still upgrade
            // it, so it is offered like a source never asked about.
            case .notAsked, .addOnly, .inProgress, .neverReported, .failed: return .notConnected
            case .unavailable: return .unavailable
            }
        }

        public var isConnected: Bool { self == .connected }

        /// The pill's verb, while the row still offers one.
        public var pillTitle: String? {
            switch self {
            case .notConnected: String(localized: "Continue", bundle: .module, comment: "Title · Intro")
            case .couldNotAsk: String(localized: "Try again", bundle: .module, comment: "Intro")
            case .connected, .offInSettings, .blocked, .unavailable, .asking: nil
            }
        }

        /// The word on the row's end when there is no pill.
        public var statusWord: String? {
            switch self {
            case .connected: String(localized: "Connected", bundle: .module, comment: "Status, keep short · Intro")
            case .offInSettings: String(localized: "Off in iOS Settings", bundle: .module, comment: "Intro")
            case .blocked: String(localized: "Blocked", bundle: .module, comment: "Intro")
            case .unavailable: String(localized: "Not on this iPhone", bundle: .module, comment: "Intro")
            case .asking: String(localized: "Asking…", bundle: .module, comment: "Intro")
            case .notConnected, .couldNotAsk: nil
            }
        }

        /// One plain sentence under the row, or nothing.
        ///
        /// Never an iOS error: Health's reasons are already one of
        /// `HealthRequestFailure`'s sentences by the time they get here, so an
        /// unsigned build's entitlement message cannot reach the screen.
        public func note(for ability: Ability) -> String? {
            switch self {
            case let .couldNotAsk(reason): reason
            case .blocked: ConnectOutcome.blocked.sentence(for: ability)
            case .notConnected, .connected, .offInSettings, .unavailable, .asking: nil
            }
        }
    }

    /// The line that says the iOS sheet comes next, and nothing about how to
    /// answer it.
    ///
    /// It used to name the sheet's own buttons ("Next, tap Allow Full
    /// Access."). App Review rejected 1.1.3 under guideline 5.1.1(iv) on
    /// 24 Nov 2026 for steering people to grant access: a primer may say what
    /// comes next and that any answer is fine, never which button to tap, and
    /// the button that raises the sheet says Continue. "May": the same row can
    /// be a granted source switched off, where no sheet follows.
    static func primer(for ability: Ability) -> String? {
        switch ability {
        case .calendar, .reminders: String(localized: "iOS may ask next. Pocketd works either way, and you can change this in Settings.", bundle: .module, comment: "Intro · FRAGMENT: joined with other words at runtime")
        case .health: String(localized: "iOS may ask next, listing each kind of health data. Pocketd works either way, and you can change this in Settings.", bundle: .module, comment: "Intro · FRAGMENT: joined with other words at runtime")
        case .localServer: nil
        }
    }

    /// The row the primer sits under: the one being connected, or else the
    /// first that still offers Continue.
    ///
    /// One primer at a time. Three primers stacked under three rows
    /// say nothing about which comes next; one, under the row about to raise a
    /// sheet, is read before the sheet appears and is still there behind it.
    static func primerRow(connecting: Ability?, statuses: [(Ability, SourceStatus)]) -> Ability? {
        if let connecting { return connecting }
        return statuses.first { $0.1 == .notConnected }?.0
    }
}

// MARK: - The last screen

public extension Intro {

    /// One line of "You're all set": ✓ Calendar, – Health, ✓ Morning brief.
    struct ChecklistItem: Sendable, Equatable, Identifiable {
        public var id: String { title }
        public var title: String
        /// "7:30 AM, weekdays" beside the morning brief. Nothing elsewhere.
        public var detail: String?
        public var isDone: Bool

        public init(title: String, detail: String? = nil, isDone: Bool) {
            self.title = title
            self.detail = detail
            self.isDone = isDone
        }
    }

    /// The tally, in the order the screens asked.
    ///
    /// A dash rather than a cross for anything skipped: it was a choice, and
    /// the Today tile's Off state offers it again in context.
    ///
    /// - Parameter morningBrief: The routine's time as the phone prints it,
    ///   and whether it skips weekends; `nil` when there is none.
    static func checklist(
        calendar: Bool,
        reminders: Bool,
        health: Bool,
        morningBrief: (time: String, weekdaysOnly: Bool)?
    ) -> [ChecklistItem] {
        [
            ChecklistItem(title: String(localized: "Calendar", bundle: .module, comment: "Onboarding checklist item · Intro"), isDone: calendar),
            ChecklistItem(title: String(localized: "Reminders", bundle: .module, comment: "Onboarding checklist item · Intro"), isDone: reminders),
            ChecklistItem(title: String(localized: "Health", bundle: .module, comment: "Onboarding checklist item · Intro"), isDone: health),
            ChecklistItem(
                title: String(localized: "Morning brief", bundle: .module, comment: "Onboarding checklist item · Intro"),
                detail: morningBrief.map { "\($0.time), \($0.weekdaysOnly ? "weekdays" : "every day")" },
                isDone: morningBrief != nil
            ),
        ]
    }

    /// Whether Pocketd can answer yet, as the one line the last screen has.
    ///
    /// The old last screen said "Ready" in a card and "I'll answer the moment
    /// the brain is ready" in the sentence under it. One state, one sentence.
    enum Readiness: Sendable, Equatable {
        case ready
        /// Apple's current allowance/readiness, not the state of a local download.
        case privateCloudCompute(AppleCloudStatus)
        /// Downloading, loading, or Apple still fetching its model. Minutes
        /// once the rate is known.
        case gettingReady(minutes: Int?)
        /// A download that was started has stopped. One action: Try again.
        case stopped
        /// The brain would not start. The reason is `BrainStatus`'s plain one.
        case failed(reason: String)
        /// Nothing chosen and nothing coming — a phone nothing fits.
        case noBrain

        /// From the one status every screen reads.
        ///
        /// - Parameter downloadStopped: A download for the phone's brain is
        ///   paused or failed. `BrainStatus` counts only downloads in flight,
        ///   and a stopped one needs saying here, because nothing else on this
        ///   screen would bring it back.
        public static func of(_ status: BrainStatus, downloadStopped: Bool) -> Readiness {
            switch status {
            case .ready, .cannotReadYourDay:
                return .ready
            // A brain on the phone that is not in memory loads itself when it
            // is needed. Nothing for anybody to wait for or do.
            case .none(hasDownloaded: true):
                return .ready
            case .loading:
                return .gettingReady(minutes: nil)
            case let .arriving(_, minutesLeft):
                return .gettingReady(minutes: minutesLeft)
            case let .failed(reason):
                return downloadStopped ? .stopped : .failed(reason: reason)
            case .none(hasDownloaded: false):
                return downloadStopped ? .stopped : .noBrain
            }
        }

        public var sentence: String {
            switch self {
            case .ready:
                return String(localized: "Ready.", bundle: .module, comment: "Explanatory text · Intro")
            case let .privateCloudCompute(status):
                return status == .notReady ? status.statusLine : "\(AppleCloudStatus.title) · \(status.statusLine)"
            case let .gettingReady(minutes?) where minutes > 1:
                return String(localized: "Pocketd is getting ready — about \(minutes) minutes.", bundle: .module, comment: "Intro")
            case .gettingReady(minutes: 1?):
                return String(localized: "Pocketd is getting ready — about a minute.", bundle: .module, comment: "Intro")
            case .gettingReady:
                return String(localized: "Pocketd is getting ready.", bundle: .module, comment: "Intro")
            case .stopped:
                return String(localized: "The download stopped before Pocketd was ready.", bundle: .module, comment: "Intro")
            case let .failed(reason):
                return String(localized: "The brain didn't start. \(reason)", bundle: .module, comment: "Intro")
            case .noBrain:
                return String(localized: "Choose how Pocketd thinks any time in You.", bundle: .module, comment: "Intro")
            }
        }

        /// The one action the line carries, if any.
        public var actionTitle: String? {
            self == .stopped ? String(localized: "Try again", bundle: .module, comment: "Button label · Intro") : nil
        }
    }
}

// MARK: - The words

public extension Intro {

    /// Every sentence the intro shows that is not built from somebody's data.
    ///
    /// In one place so the tests can hold all of it to the rules in
    /// ideal-ui §1: at most about 25 words a block, the assistant is
    /// "Pocketd" and never "it", verbs on buttons, and no machinery — model
    /// names appear only on the download option, where the size and the time
    /// are the point.
    enum Copy {
        // 1 · Meet Pocketd
        public static let meetTitle = String(localized: "Meet Pocketd.", bundle: .module, comment: "Button label · Intro")
        public static let meetLine = String(localized: "Your day, from your phone, in plain words.", bundle: .module, comment: "Title · Intro")
        public static let promises: [(symbol: String, text: String)] = [
            ("person.crop.circle.badge.xmark", String(localized: "No Pocketd account", bundle: .module, comment: "Intro")),
            ("lock", String(localized: "Local answers keep your questions on this iPhone", bundle: .module, comment: "Intro")),
            ("wifi.slash", String(localized: "Local brains work with no signal", bundle: .module, comment: "Intro")),
        ]
        public static let usageData =
            String(localized: "Pocketd shares usage data and crash reports — never what you ask or read. You can turn this off in You › Privacy.", bundle: .module, comment: "Intro")
        public static let getStarted = String(localized: "Get started", bundle: .module, comment: "Intro")

        // 2 · Choose how Pocketd thinks
        public static let brainTitle = String(localized: "Choose how Pocketd thinks.", bundle: .module, comment: "Title · Intro")
        public static let brainLine = String(localized: "With a local brain, what you ask stays on this iPhone.", bundle: .module, comment: "Title · Intro")
        public static let brainLineWithCloud = String(localized: "Local brains answer on this iPhone. Chats, briefs and routines in Apple’s private cloud share a daily allowance per person.", bundle: .module, comment: "Intro")
        public static let pausedCloudLine = String(localized: "You can keep your current choice for later or switch to a local brain.", bundle: .module, comment: "Intro")
        public static let localProcessing = String(localized: "Runs on this iPhone.", bundle: .module, comment: "Intro")
        public static let recommended = String(localized: "Recommended", bundle: .module, comment: "Intro")
        public static let downloadTitle = String(localized: "Private download", bundle: .module, comment: "Title · Intro")
        public static let downloadWorksAnywhere = String(localized: "Works even with Apple Intelligence off.", bundle: .module, comment: "Title · Intro")
        public static let gettingBrainTitle = String(localized: "Pocketd is getting its brain.", bundle: .module, comment: "Title · Intro")
        public static let getBrainTitle = String(localized: "Get Pocketd ready.", bundle: .module, comment: "Title · Intro")
        public static let downloadAndContinue = String(localized: "Download and continue", bundle: .module, comment: "Title · Intro")
        public static let gettingBrainLine =
            String(localized: "This brain runs on this iPhone. Download it once, and Pocketd works with no signal.", bundle: .module, comment: "Intro")
        public static let hasBrainTitle = String(localized: "Pocketd has its brain.", bundle: .module, comment: "Title · Intro")
        public static let hasBrainLine = String(localized: "The brain is already on this iPhone, so there is nothing to download.", bundle: .module, comment: "Title · Intro")
        public static let onPhoneDetail = String(localized: "On this iPhone, nothing to download", bundle: .module, comment: "Explanatory text · Intro")
        public static let downloadInBackground = String(localized: "Keeps downloading while you finish setting up.", bundle: .module, comment: "Explanatory text · Intro")
        /// Said before the meter starts, beside the size it is about.
        public static func mobileData(size: String) -> String {
            String(localized: "You're on mobile data. This uses about \(size) of your plan; Wi-Fi is quicker.", bundle: .module, comment: "Intro")
        }
        public static let nothingFitsTitle = String(localized: "Choose a brain later.", bundle: .module, comment: "Title · Intro")
        public static let nothingFitsLine =
            String(localized: "None of Pocketd's brains fit this iPhone yet. You can look again any time in You › Brain.", bundle: .module, comment: "Title · Intro")
        public static let builtInGettingReady = String(localized: "Getting ready", bundle: .module, comment: "Intro")
        public static let ready = String(localized: "Ready", bundle: .module, comment: "Intro")

        // 3 · Connect your day
        public static let connectTitle = String(localized: "Connect your day.", bundle: .module, comment: "Title · Intro")
        public static let connectLine =
            String(localized: "Pocketd reads these on this iPhone to write your brief and answer you. Each one is optional.", bundle: .module, comment: "Title · Intro")
        public static let connectCloudLine =
            String(localized: "With Apple Private Cloud Compute selected, Apple may process details from these sources for chats, briefs and routines. Each connection is optional.", bundle: .module, comment: "Intro")

        // 4 · Get your day every morning
        public static let morningTitle = String(localized: "Get your day every morning.", bundle: .module, comment: "Title · Intro")
        public static let morningLine = String(localized: "Pocketd lets you know when your brief is ready, at the time you choose.", bundle: .module, comment: "Title · Intro")
        public static let exampleLabel = String(localized: "Example notification", bundle: .module, comment: "Label · Intro")
        /// The banner's second line when nothing is connected to write it
        /// from. Says what the brief holds without inventing a figure.
        public static let exampleFallback = String(localized: "What's next, what's due and how you slept, in one short brief.", bundle: .module, comment: "Label · Intro")
        public static let morningPrimer = String(localized: "iOS may ask about notifications next. You can change this in Settings.", bundle: .module, comment: "Intro · FRAGMENT: joined with other words at runtime")
        /// Continue, not "Set it up": this button raises the notifications
        /// sheet, and guideline 5.1.1(iv) wants Continue or Next there.
        public static let morningContinue = String(localized: "Continue", bundle: .module, comment: "Intro")
        public static let notNow = String(localized: "Not now", bundle: .module, comment: "Intro")

        // 5 · You're all set
        public static let allSetTitle = String(localized: "You're all set.", bundle: .module, comment: "Title · Intro")
        public static let allSetLine = String(localized: "Anything you skipped is one tap away on Today.", bundle: .module, comment: "Title · Intro")
        public static let nameQuestion = String(localized: "What should Pocketd call you?", bundle: .module, comment: "Title · Intro")
        public static let nameUseWithCloud = String(localized: "If you enter a name, Apple may process it in its private cloud to write the greeting in your brief.", bundle: .module, comment: "Title · Intro")
        public static let namePlaceholder = String(localized: "Your first name", bundle: .module, comment: "Title · Intro")
        public static let openPocketd = String(localized: "Open Pocketd", bundle: .module, comment: "Title · Intro")

        /// The grey line under each source, as You › What Pocketd can see
        /// words it.
        public static func sourceDetail(for ability: Ability) -> String {
            switch ability {
            case .calendar: String(localized: "Reads and adds events", bundle: .module, comment: "Explanatory text · Intro")
            case .reminders: String(localized: "Reads, adds and ticks off reminders", bundle: .module, comment: "Intro")
            case .health: String(localized: "Reads sleep and steps", bundle: .module, comment: "Intro")
            case .localServer: ""
            }
        }
    }
}
