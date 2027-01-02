import Foundation
import Observation
import PocketdKit

extension RequestLogEntry {
    var isQuestion: Bool {
        ["/api/chat", "/api/generate", "/v1/chat/completions", "/v1/completions"].contains(path)
    }

    var wire: String { path.hasPrefix("/v1/") ? "OpenAI" : "Ollama" }
}

/// Positions along the arc, 0 at the Mac and 1 at its client. A request travels in;
/// each group of chunks that reached the wire in the same frame travels out together.
struct Flight: Equatable {
    var incoming: Double?
    var outgoing: [Double] = []
    var isStill: Bool { incoming == nil && outgoing.isEmpty }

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
    @ObservationIgnored private var total = 0
    @ObservationIgnored private var received: Date?
    @ObservationIgnored private var times: [Date] = []
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var menuSent: Date?
    @ObservationIgnored private var lastMenuFrame = Date.distantPast

    func begin(_ entry: RequestLogEntry) {
        guard entry.id != request else { return }
        reset(for: entry.id)
        received = entry.date
        play()
    }

    func sent(_ delivery: RequestLog.Delivery) {
        if request != delivery.request { reset(for: delivery.request) }
        if received == nil { received = delivery.date }
        model = delivery.model
        total += 1
        if delivery.date.timeIntervalSince(times.last ?? .distantPast) >= 1.0 / 30 {
            times.append(delivery.date)
            if times.count > 28 { times.removeFirst() }
        }
        // At menu bar scale individual pieces overlap. Follow one all the way across.
        if delivery.date.timeIntervalSince(menuSent ?? .distantPast) >= 0.72 { menuSent = delivery.date }
        play()
    }

    private func reset(for id: UUID?) {
        request = id
        total = 0
        count = 0
        received = nil
        model = nil
        times.removeAll(keepingCapacity: true)
        menuSent = nil
    }

    func clear() {
        clock?.cancel()
        clock = nil
        reset(for: nil)
        flight = Flight()
        menuPosition = nil
    }

    private func play() {
        guard clock == nil else { return }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let now = Date()
                let frame = Flight.positions(at: now, received: received, sent: times)
                flight = frame
                if frame.isStill || now.timeIntervalSince(lastMenuFrame) >= 1.0 / 15 {
                    lastMenuFrame = now
                    count = total
                    let t = now.timeIntervalSince(menuSent ?? .distantPast) / 0.72
                    menuPosition = frame.incoming ?? ((0..<1).contains(t) ? t : nil)
                }
                if frame.isStill { clock = nil; return }
                try? await Task.sleep(for: .milliseconds(22))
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
