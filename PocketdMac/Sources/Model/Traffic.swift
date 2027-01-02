import Foundation
import Observation
import PocketdKit

extension RequestLogEntry {
    var isQuestion: Bool {
        ["/api/chat", "/api/generate", "/v1/chat/completions", "/v1/completions"].contains(path)
    }

    var wire: String { path.hasPrefix("/v1/") ? "OpenAI" : "Ollama" }
    var requestLabel: String { isQuestion ? wire : requestKind }

    var isLocal: Bool { !AnalyticsMapping.isExternal(clientAddress: clientAddress) }
}

/// Short-lived, distinct endpoints for the lamp. A client is an address we just
/// answered, not a claim that a browser is still open or a device is paired.
struct RecentClients: Equatable {
    let entries: [RequestLogEntry]
    var primary: RequestLogEntry? { entries.first }

    init(_ log: [RequestLogEntry], since start: Date?, now: Date, sending: UUID? = nil) {
        let threshold = max(start ?? .distantPast, now.addingTimeInterval(-300))
        let questions = log.filter { entry in
            guard entry.isQuestion, entry.clientAddress != nil else { return false }
            if entry.statusCode == 0 { return true }
            return entry.statusCode == 200 && entry.date.addingTimeInterval(entry.duration ?? 0) >= threshold
        }
        let live = questions.filter { $0.statusCode == 0 }
        let first = live.first { $0.id == sending } ?? live.first
        var seen = Set<String>()
        var clients = [RequestLogEntry]()
        for entry in [first].compactMap({ $0 }) + live + questions {
            guard let address = entry.clientAddress, seen.insert(entry.isLocal ? "loopback" : address).inserted else { continue }
            clients.append(entry)
            if clients.count == 4 { break }
        }
        entries = clients
    }
}

/// Positions along the arc, 0 at the Mac and 1 at its client. A request travels in;
/// each group of chunks that reached the wire in the same frame travels out together.
struct Flight: Equatable {
    var incoming: Double?
    var outgoing: [Double] = []
    var isStill: Bool { incoming == nil && outgoing.isEmpty }

    /// The jewel and both feet catch light immediately around a passing pulse.
    func energy(at point: Double) -> Double {
        func strength(_ distance: Double) -> Double { pow(max(0, 1 - abs(distance) / 0.15), 2) }
        let entering = incoming.map { strength($0 - point) } ?? 0
        return min(1, entering + outgoing.reduce(0) { $0 + strength($1 - point) * 0.74 })
    }

    static func positions(at now: Date, received: Date?, sent: [Date]) -> Flight {
        let inbound = received.flatMap { time -> Double? in
            let t = now.timeIntervalSince(time) / 0.46
            return (0..<1).contains(t) ? 1 - t : nil
        }
        let dots = sent.compactMap { time -> Double? in
            let t = now.timeIntervalSince(time) / 0.72
            return (0..<1).contains(t) ? t : nil
        }
        return Flight(incoming: inbound, outgoing: dots)
    }
}

/// The animation clock sleeps between bursts, including while waiting for the first word.
@Observable @MainActor
final class Traffic {
    private(set) var flight = Flight()
    private(set) var menuPosition: Double?
    private(set) var model: String?
    private(set) var request: UUID?
    private(set) var count = 0
    private struct Stream {
        let received: Date
        var model: String?
        var total = 0
        var times: [Date] = []
        var menuSent: Date?

        mutating func add(at date: Date, model: String) {
            self.model = model
            total += 1
            if date.timeIntervalSince(times.last ?? .distantPast) >= 1.0 / 30 {
                times.append(date)
                if times.count > 28 { times.removeFirst() }
            }
            // At menu bar scale individual pieces overlap. Follow one all the way across.
            if date.timeIntervalSince(menuSent ?? .distantPast) >= 0.72 { menuSent = date }
        }
    }

    @ObservationIgnored private var streams: [UUID: Stream] = [:]
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var lastMenuFrame = Date.distantPast

    /// Keep one lead client while it is speaking. Interleaved deliveries must
    /// neither reset its count nor produce a phantom incoming question.
    func observe(_ log: [RequestLogEntry]) {
        let live = log.filter { $0.isQuestion && $0.statusCode == 0 }
        let ids = Set(live.map(\.id))
        for entry in live where streams[entry.id] == nil { streams[entry.id] = Stream(received: entry.date) }
        if let next = live.first, !live.contains(where: { $0.id == request }) { follow(next.id) }
        // Keep the tail of the last reply in flight after the log closes it.
        streams = streams.filter { ids.contains($0.key) || $0.key == request }
    }

    func sent(_ delivery: RequestLog.Delivery) {
        sent(delivery.request, at: delivery.date, model: delivery.model)
    }

    func sent(_ id: UUID, at date: Date, model: String) {
        streams[id, default: Stream(received: date)].add(at: date, model: model)
        if id == request {
            if self.model != model { self.model = model }
            play()
        } else if let last = request.flatMap({ streams[$0]?.times.last }), date.timeIntervalSince(last) < 0.2 {
            return
        } else {
            follow(id)
        }
    }

    private func follow(_ id: UUID) {
        request = id
        count = streams[id]?.total ?? 0
        model = streams[id]?.model
        lastMenuFrame = .distantPast
        play()
    }

    func clear() {
        clock?.cancel()
        clock = nil
        streams.removeAll()
        request = nil
        count = 0
        model = nil
        flight = Flight()
        menuPosition = nil
    }

    private func play() {
        guard clock == nil else { return }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                guard let request, let stream = streams[request] else { clock = nil; return }
                let now = Date()
                let frame = Flight.positions(at: now, received: stream.received, sent: stream.times)
                flight = frame
                if frame.isStill || now.timeIntervalSince(lastMenuFrame) >= 1.0 / 15 {
                    lastMenuFrame = now
                    if count != stream.total { count = stream.total }
                    let t = now.timeIntervalSince(stream.menuSent ?? .distantPast) / 0.72
                    menuPosition = frame.incoming ?? ((0..<1).contains(t) ? t : nil)
                }
                if frame.isStill { clock = nil; return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    #if DEBUG
    func stage(progress: Double, chunks: Int) {
        let now = Date()
        let stamps = (0..<chunks).map { now.addingTimeInterval(-progress + 0.32 + Double($0) / 29) }
        flight = .positions(at: now, received: now.addingTimeInterval(-progress), sent: stamps)
        count = stamps.filter { $0 <= now }.count
        menuPosition = flight.incoming ?? flight.outgoing.first
    }
    #endif
}
