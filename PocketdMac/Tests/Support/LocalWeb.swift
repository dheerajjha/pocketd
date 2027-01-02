import Foundation
import Network

/// A web server on this Mac for the downloads and the hub search to talk to, so that no test needs the internet.
final class LocalWeb: @unchecked Sendable {
    struct Response {
        var status = 200
        var body = Data()
        /// Sent a piece at a time with a wait between, for a download that has to be caught in the middle.
        var isSlow = false

        static func json(_ text: String, status: Int = 200) -> Response { Response(status: status, body: Data(text.utf8)) }
    }

    /// What was asked for, in order: the path with its query, and where a resumed download began.
    struct Request: Equatable {
        var path: String
        var from: Int?
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "local-web")
    private let answer: @Sendable (String) -> Response
    private let lock = NSLock()
    private var seen: [Request] = []

    var requests: [Request] { lock.withLock { seen } }
    var url: URL { URL(string: "http://127.0.0.1:\(listener.port?.rawValue ?? 0)")! }

    init(_ answer: @escaping @Sendable (String) -> Response) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        self.answer = answer
        listener.newConnectionHandler = { [weak self] in self?.serve($0) }
        let listener = listener
        let queue = queue
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready, .failed, .cancelled:
                    listener.stateUpdateHandler = nil
                    ready.resume()
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, _ in
            guard let self, let data else { return connection.cancel() }
            let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n")
            let path = lines[0].split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let from = lines.first { $0.lowercased().hasPrefix("range: bytes=") }
                .flatMap { $0.split(separator: "=").last?.split(separator: "-").first }
                .flatMap { Int($0) }
            lock.withLock { seen.append(Request(path: path, from: from)) }

            let response = answer(path)
            let body = response.body.dropFirst(from ?? 0)
            var head = from == nil ? "HTTP/1.1 \(response.status) OK\r\n" : "HTTP/1.1 206 Partial Content\r\n"
            head += "Content-Length: \(body.count)\r\nAccept-Ranges: bytes\r\nETag: \"one\"\r\nConnection: close\r\n"
            if let from { head += "Content-Range: bytes \(from)-\(response.body.count - 1)/\(response.body.count)\r\n" }
            connection.send(content: Data((head + "\r\n").utf8), completion: .contentProcessed { _ in
                self.send(Data(body), over: connection, slowly: response.isSlow)
            })
        }
    }

    private func send(_ rest: Data, over connection: NWConnection, slowly: Bool) {
        guard !rest.isEmpty else {
            return connection.send(content: nil, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
        }
        let piece = slowly ? rest.prefix(64 * 1024) : rest
        connection.send(content: piece, completion: .contentProcessed { [queue] error in
            guard error == nil else { return connection.cancel() }
            queue.asyncAfter(deadline: .now() + (slowly ? 0.02 : 0)) {
                self.send(Data(rest.dropFirst(piece.count)), over: connection, slowly: slowly)
            }
        })
    }
}
