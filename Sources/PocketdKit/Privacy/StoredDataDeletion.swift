import Foundation

/// A file in the models directory that no installed model claims.
public struct OrphanedModelFile: Sendable, Equatable, Identifiable {
    public var file: StoredFile
    public var explanation: String

    public var id: String { file.path }

    public init(file: StoredFile, explanation: String) {
        self.file = file
        self.explanation = explanation
    }
}

/// Which files in the models directory are genuinely abandoned.
///
/// The whole value of this type is what it refuses to call an orphan.
/// `ModelStore.performDownload` writes the manifest entry only after *both* the
/// weights and the projector have arrived and been verified, so for the entire
/// projector phase of a vision model `<id>.gguf` is a complete, multi-gigabyte
/// file that the manifest does not list. Deciding from the manifest alone —
/// which is what an inspector is tempted to do, since checking the manifest is
/// the whole point of finding orphans — labels a running download as garbage
/// and offers a Delete button for it on a screen about freeing space.
///
/// Two states have to be excluded, and they are not the same state:
///
/// - **In flight.** Known only to whatever is holding the transfer, which is
///   why the ids are a parameter and not something this file can work out.
///   The caller has to source them from `ModelStore`, the one place both doors
///   go through: the app's own download map never hears about a pull a paired
///   device started over `POST /api/pull`.
/// - **Paused, or interrupted by a force-quit.** The live map is gone, but a
///   resume blob is sitting in the directory naming the id. `ModelStore` keeps
///   that blob deliberately so the next attempt resumes; deleting the weights
///   beside it would silently turn a resumable download into a fresh one.
public enum ModelDirectoryAudit {
    public static func orphans(
        files: [StoredFile],
        installedIDs: Set<String>,
        downloadingIDs: Set<String>
    ) -> [OrphanedModelFile] {
        // Computed from the listing rather than passed in: after a force-quit
        // the blob on disk is the only surviving evidence that these bytes
        // belong to something.
        let pausedIDs = Set(files.compactMap { file in
            ModelFileRole.of(fileNamed: file.name).resumingModelID
        })
        func isAbandoned(_ id: String) -> Bool {
            !installedIDs.contains(id) && !downloadingIDs.contains(id) && !pausedIDs.contains(id)
        }

        return files.compactMap { file -> OrphanedModelFile? in
            switch ModelFileRole.of(fileNamed: file.name) {
            case .manifest:
                return nil
            case .resumeBlob:
                // A paused download, which is a category of its own and is
                // reported as one. Calling it an orphan would tell someone
                // their app is broken when they simply stopped a download.
                return nil
            case let .weights(id):
                guard isAbandoned(id) else { return nil }
                return OrphanedModelFile(
                    file: file,
                    explanation: String(localized: "Weights for a brain that is no longer installed and is not downloading. Nothing else in Pocketd can use or remove them.", bundle: .module, comment: "StoredDataDeletion")
                )
            case let .projector(id):
                guard isAbandoned(id) else { return nil }
                return OrphanedModelFile(
                    file: file,
                    explanation: String(localized: "The image part of a brain that is no longer installed and is not downloading. Nothing else in Pocketd can use or remove it.", bundle: .module, comment: "StoredDataDeletion")
                )
            case .unrecognised:
                return OrphanedModelFile(
                    file: file,
                    explanation: String(localized: "A file Pocketd doesn't recognise in its brains folder.", bundle: .module, comment: "StoredDataDeletion")
                )
            }
        }
    }
}

public extension ModelFileRole {
    /// The model a *resume blob* names, and nothing else.
    ///
    /// Separate from `modelID` because the question being asked is different:
    /// `modelID` is "whose bytes are these", this is "is there an unfinished
    /// transfer for this id", and answering the second with the first would
    /// make every weights file vouch for itself.
    var resumingModelID: String? {
        if case let .resumeBlob(id) = self { return id }
        return nil
    }
}

/// What "delete everything Pocketd can delete" will actually remove, right now.
///
/// The quote and the deed come from one value on purpose. They used to be
/// computed separately — the footer summed every area whose disposal was
/// `.here`, while the delete skipped unfinished downloads whenever one was
/// running — so with a 3 GB transfer in flight the confirmation dialog promised
/// to free 3 GB it then deliberately left on disk, and the "freed" line
/// afterwards reported a smaller number with no explanation. On a screen whose
/// entire argument is that its numbers are checkable, a total that includes
/// bytes the same button skips is the one bug that discredits everything else
/// on the page.
public struct DeletionPlan: Sendable, Equatable {
    public struct Entry: Sendable, Equatable, Identifiable {
        public var name: String
        public var byteCount: Int64
        /// Why these bytes stay, for the entries that are staying. `nil` means
        /// this entry is being deleted.
        public var skippedBecause: String?

        public var id: String { name }

        public init(name: String, byteCount: Int64, skippedBecause: String? = nil) {
            self.name = name
            self.byteCount = byteCount
            self.skippedBecause = skippedBecause
        }
    }

    /// The names entries carry, so a caller can pick one out without restating
    /// the literal. The footer needs to know whether the network cache is in
    /// the total — it carries a caveat of its own — and a string compare
    /// against a copy of the wording would stop matching, silently, the day
    /// the wording changed.
    public enum EntryName {
        public static let models = String(localized: "every downloaded brain", bundle: .module, comment: "Title · StoredDataDeletion · FRAGMENT: joined with other words at runtime")
        public static let orphans = String(localized: "brain files nothing can load", bundle: .module, comment: "Title · StoredDataDeletion · FRAGMENT: joined with other words at runtime")
        public static let conversations = String(localized: "every conversation", bundle: .module, comment: "Title · StoredDataDeletion · FRAGMENT: joined with other words at runtime")
        public static let scheduledTasks = String(localized: "every routine and its results", bundle: .module, comment: "Title · StoredDataDeletion · FRAGMENT: joined with other words at runtime")
        public static let dailyBrief = String(localized: "today's brief", bundle: .module, comment: "Title · StoredDataDeletion · FRAGMENT: joined with other words at runtime")
        public static let partialDownloads = String(localized: "every unfinished download", bundle: .module, comment: "Title · StoredDataDeletion · FRAGMENT: joined with other words at runtime")
        public static let networkCache = String(localized: "the network cache", bundle: .module, comment: "Title · StoredDataDeletion · FRAGMENT: joined with other words at runtime")
    }

    public var entries: [Entry]

    public init(entries: [Entry]) {
        self.entries = entries
    }

    /// Only what is actually going. This is the number the button is allowed
    /// to quote.
    public var byteCount: Int64 {
        entries.filter { $0.skippedBecause == nil }.reduce(0) { $0 + $1.byteCount }
    }

    /// Named in the footer so the sentence lists what the number is made of.
    /// Empty categories are dropped: "every conversation" reads as a promise
    /// about something when there is nothing.
    public var included: [Entry] {
        entries.filter { $0.skippedBecause == nil && $0.byteCount > 0 }
    }

    /// Deletable in principle, staying today, with the reason attached.
    public var skipped: [Entry] {
        entries.filter { $0.skippedBecause != nil && $0.byteCount > 0 }
    }

    public var isEmpty: Bool { byteCount == 0 }

    /// Builds the plan from measured bytes.
    ///
    /// Every figure here is what the corresponding delete step reaches, not
    /// what the containing area weighs. `installedModelBytes` is the sum of the
    /// model rows rather than the size of the models directory, because the
    /// directory also holds the manifest (rewritten, not removed) and any
    /// download in flight (excluded from `orphanBytes` by `ModelDirectoryAudit`
    /// and not deletable through a manifest entry that does not exist yet).
    public static func deleteEverything(
        installedModelBytes: Int64,
        orphanBytes: Int64,
        conversationBytes: Int64,
        scheduledTaskBytes: Int64,
        // Defaulted, unlike every other figure here, and only because it was
        // added after the call sites. It is the one number in this list that
        // counts bytes outside the app's own container — the widget's copy of
        // the brief lives in the App Group — so it cannot come from the
        // container survey and has to be measured by `DailyBriefStore`.
        dailyBriefBytes: Int64 = 0,
        partialDownloadBytes: Int64,
        networkCacheBytes: Int64,
        downloadInFlight: Bool
    ) -> DeletionPlan {
        DeletionPlan(entries: [
            Entry(name: EntryName.models, byteCount: installedModelBytes),
            Entry(name: EntryName.orphans, byteCount: orphanBytes),
            Entry(name: EntryName.conversations, byteCount: conversationBytes),
            // Beside conversations because it is the same kind of thing: text
            // the user wrote, and text written about their calendar, reminders
            // or health. A delete-everything that left these behind would be
            // leaving personal data at rest under a button that says otherwise.
            Entry(name: EntryName.scheduledTasks, byteCount: scheduledTaskBytes),
            // Beside the two above for the same reason they are beside each
            // other: it is a paragraph about the user's calendar, reminders and
            // sleep, written down. Deleting it removes both copies, including
            // the one on the home screen — see `DailyBriefStore.clear`.
            Entry(name: EntryName.dailyBrief, byteCount: dailyBriefBytes),
            Entry(
                name: EntryName.partialDownloads,
                byteCount: partialDownloadBytes,
                // Same refusal as the dedicated button, for the same reason: a
                // live transfer owns one of those files.
                skippedBecause: downloadInFlight
                    ? String(localized: "a download is running and one of those files belongs to it", bundle: .module, comment: "StoredDataDeletion · FRAGMENT: joined with other words at runtime")
                    : nil
            ),
            Entry(name: EntryName.networkCache, byteCount: networkCacheBytes),
        ])
    }
}


/// Empties a directory and reports what that actually freed.
///
/// Measured across the removals rather than after them. `deleteAllConversations`
/// used to delete every readable transcript and only then list the directory to
/// compute the figure, so the number it reported was whatever the first pass
/// missed — normally nothing. Deleting 1.2 MB of transcripts rendered "Zero KB
/// freed." on the one line whose stated job is to prove the button was not
/// decorative.
public enum DirectorySweep {
    @discardableResult
    public static func emptyOfFiles(at directory: URL, fileManager: FileManager = .default) -> Int64 {
        func size() -> Int64 {
            StoredFile.listing(of: directory, fileManager: fileManager).reduce(0) { $0 + $1.byteCount }
        }
        let before = size()
        for file in StoredFile.listing(of: directory, fileManager: fileManager) {
            try? fileManager.removeItem(at: directory.appendingPathComponent(file.name))
        }
        // The difference rather than the sum of what was attempted: a file the
        // app is refused permission to remove has not been freed, and saying it
        // was is the same lie in the other direction.
        return max(0, before - size())
    }
}

/// Every sentence the "delete everything" control says about itself.
///
/// Built here for the reason `DeletionPlan` is: the footer and the confirmation
/// dialog are the same string, that string is the promise, and a promise
/// assembled inline in a `body` is one nobody can test. The sentence that made
/// this worth extracting asserted "nothing inside this app can" remove the
/// preferences file — three lines under a button that rewrites it, and beside a
/// section listing every key `UserDefaults.removePersistentDomain` would clear.
/// Only `.systemManaged` kinds may be given that sentence, which is what
/// `Disposal.isSystemOwned` is for.
public enum DeletionNarrative {
    /// Deletion applies to the saved files, regardless of which brain answered.
    public static let localDeletionNotice = String(localized: "This removes the saved files from this iPhone. Pocketd can't undo it.", bundle: .module, comment: "StoredDataDeletion")

    public static func sentences(
        plan: DeletionPlan,
        measured: Bool,
        systemOwnedTitles: [String],
        preferencesBytes: Int64,
        unnamedTitles: [String],
        unnamedBytes: Int64
    ) -> [String] {
        var sentences: [String] = []

        if !measured {
            // "There is nothing here left to delete" is what an unmeasured
            // screen would otherwise assert, in a destructive footer, before it
            // has looked at the disk.
            sentences.append(String(localized: "Still counting what is here.", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        } else if plan.included.isEmpty {
            sentences.append(String(localized: "There is nothing here left for this screen to delete.", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        } else {
            sentences.append(String(localized: "Removes \(formattedByteCount(plan.byteCount)): \(joined(plan.included.map(\.name))).", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        }
        for entry in plan.skipped {
            guard let reason = entry.skippedBecause else { continue }
            sentences.append(String(localized: "It leaves \(entry.name) — \(formattedByteCount(entry.byteCount)) — because \(reason).", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        }
        if plan.included.contains(where: { $0.name == DeletionPlan.EntryName.networkCache }) {
            // The "freed" line afterwards is measured from the container, so it
            // will fall short of the number above by whatever iOS has not
            // released yet. Better said here than left as an unexplained gap.
            sentences.append(String(localized: "iOS frees the last of the cache in its own time.", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion · FRAGMENT: joined with other words at runtime"))
        }
        // The key is a setting, not something Pocketd holds about anyone, and
        // a laptop that loses it has to pair again from the phone.
        sentences.append(String(localized: "Your laptop stays connected; replacing the key in Server settings ends that.", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))

        if !systemOwnedTitles.isEmpty {
            sentences.append(String(localized: "It can't touch \(joined(systemOwnedTitles)) — nothing inside this app can; deleting the app removes them.", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        }
        if preferencesBytes > 0, let limitation = StoredDataKind.preferences.disposal.limitation {
            // Its own sentence, from its own disposal. Appending it to the one
            // above put a file this app writes on every launch into a claim
            // reserved for bytes iOS owns.
            sentences.append(String(localized: "It leaves \(StoredDataKind.preferences.title) — \(formattedByteCount(preferencesBytes)). \(limitation)", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        }
        if !unnamedTitles.isEmpty {
            // Deliberately not folded into the system-owned sentence. These
            // bytes are in this app's own folder and it could remove them; it
            // will not, because it cannot say what they are, and that is a
            // different claim from "nothing inside this app can".
            sentences.append(String(localized: "It also leaves \(joined(unnamedTitles)) — \(formattedByteCount(unnamedBytes)) this page has no name for and so will not delete.", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        }
        return sentences
    }

    /// What the confirmation dialog says: what goes, what stays and why. The
    /// footer on the details page says the rest — what iOS keeps, what this
    /// page cannot name. Both quote the same plan.
    public static func confirmation(plan: DeletionPlan) -> [String] {
        var sentences: [String] = []
        if plan.included.isEmpty {
            sentences.append(String(localized: "There is nothing here left for this screen to delete.", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        } else {
            sentences.append(String(localized: "Removes \(formattedByteCount(plan.byteCount)): \(joined(plan.included.map(\.name))).", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        }
        for entry in plan.skipped {
            guard let reason = entry.skippedBecause else { continue }
            sentences.append(String(localized: "It leaves \(entry.name) — \(formattedByteCount(entry.byteCount)) — because \(reason).", bundle: .module, comment: "Part of a sentence built at runtime · StoredDataDeletion"))
        }
        if !plan.isEmpty { sentences.append(localDeletionNotice) }
        return sentences
    }

    /// "a, b and c", because a footer reading "a, b, c" looks truncated on the
    /// one screen whose subject is completeness.
    static func joined(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        guard items.count > 1 else { return last }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }
}
