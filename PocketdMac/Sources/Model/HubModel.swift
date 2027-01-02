import Foundation
import Observation
import PocketdKit

/// Searching Hugging Face for brains other people have published.
///
/// What is listed and in what order is the iPhone app's rule (`HuggingFaceSearch.ranked`, `.offers`), asked with this Mac's
/// memory: chat models only, nothing that can't fit, the comfortable ones first.
@MainActor
@Observable
final class HubModel {
    enum Results: Equatable {
        /// Nothing worth searching for has been typed.
        case idle
        case searching
        case found([HuggingFaceSearch.Repository])
        case nothing(String)
        case failed(String)
    }

    enum Files: Equatable {
        case reading
        case sizes([HuggingFaceSearch.File], projector: HuggingFaceSearch.File?)
        case empty
        case failed(String)
    }

    private(set) var results: Results = .idle
    /// Read once for each repository opened, and kept while the search is on screen.
    private(set) var files: [String: Files] = [:]

    @ObservationIgnored private let hub: HuggingFaceSearch
    @ObservationIgnored private let pause: Duration

    /// A timeout short enough that a dead network says so, and a session that keeps nothing: what somebody searched for has
    /// no reason to outlive the search.
    static func standardSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }

    init(hub: HuggingFaceSearch = HuggingFaceSearch(session: HubModel.standardSession()), pause: Duration = .milliseconds(300)) {
        self.hub = hub
        self.pause = pause
    }

    /// Run from a task that is cancelled by the next keystroke.
    func search(_ text: String, budget: DeviceBudget) async {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // One character matches half the hub and none of it usefully.
        guard term.count >= 2 else {
            results = .idle
            return
        }
        guard (try? await Task.sleep(for: pause)) != nil else { return }
        results = .searching
        do {
            let found = HuggingFaceSearch.ranked(try await hub.repositories(matching: term, limit: 50), for: budget)
            guard !Task.isCancelled else { return }
            results = found.isEmpty ? .nothing(term) : .found(found)
        } catch {
            guard !Self.isCancellation(error) else { return }
            results = .failed(Self.sentence(for: error))
        }
    }

    func read(_ repository: String) async {
        switch files[repository] {
        case .sizes?, .empty?, .reading?: return
        case .failed?, nil: break
        }
        files[repository] = .reading
        do {
            let all = try await hub.files(in: repository)
            let weights = all.filter { !$0.isProjector }
            files[repository] = weights.isEmpty ? .empty : .sizes(weights, projector: all.first(where: \.isProjector))
        } catch {
            files[repository] = Self.isCancellation(error) ? nil : .failed(Self.sentence(for: error))
        }
    }

    /// One size of a brain, ready to download, with this Mac's verdict on it.
    struct Offer: Identifiable, Equatable {
        var record: ModelRecord
        var title: String
        var isOffered: Bool
        var isUsualChoice: Bool
        var id: String { record.id }
    }

    static func offers(in repository: String, weights: [HuggingFaceSearch.File], projector: HuggingFaceSearch.File?,
                       budget: DeviceBudget) -> [Offer] {
        let titles = HuggingFaceSearch.fileChoiceTitles(in: repository, files: weights)
        return HuggingFaceSearch.offers(weights, for: budget, includingTooBig: true).map { offer in
            // The hub doesn't report a window, and what is served is capped by the setting anyway.
            let record = HuggingFaceSearch.record(
                repository: repository, file: offer.file, projector: projector, contextLength: budget.servedContextTokens
            )
            let title = titles[offer.file.path] ?? offer.file.path
            return Offer(
                record: record, title: title,
                // Comfortable on its own and as the whole download, which counts the part for pictures.
                isOffered: offer.isOffered && budget.fit(for: record) == .comfortable,
                isUsualChoice: title == "Q4_K_M"
            )
        }
    }

    /// URLSession reports a request given up for the next keystroke as an error of its own.
    private static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled
    }

    /// Fixed sentences: a URL error's own carries the address and everything in it.
    static func sentence(for error: any Error) -> String {
        switch error {
        case HuggingFaceSearch.SearchError.httpStatus(429):
            String(localized: "Hugging Face is busy. Wait a minute and try again.")
        case HuggingFaceSearch.SearchError.httpStatus(401), HuggingFaceSearch.SearchError.httpStatus(403):
            String(localized: "That one needs an account Pocketd doesn't have.")
        case is HuggingFaceSearch.SearchError:
            String(localized: "Hugging Face didn't answer properly. Try again in a moment.")
        case let error as URLError where [.notConnectedToInternet, .networkConnectionLost].contains(error.code):
            mac("This Mac is offline. Searching needs the internet; your downloaded brains still work.")
        case let error as URLError where error.code == .timedOut:
            String(localized: "Hugging Face took too long to answer. Try again.")
        default:
            String(localized: "Hugging Face can't be reached from this network.")
        }
    }
}

#if DEBUG
extension HubModel {
    func stage(_ results: Results, files: [String: Files] = [:]) {
        self.results = results
        self.files = files
    }
}
#endif
