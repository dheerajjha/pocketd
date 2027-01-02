import Darwin
import Foundation

/// Whether something else already has a port.
///
/// Asked before the server starts, for two reasons. A taken port shows up from the server as a five-second silence and
/// then a timeout. And macOS lets a server on every address share a port with one on 127.0.0.1 alone, so with Ollama
/// running, starting would seem to work while this Mac's own apps went on talking to Ollama.
enum PortProbe {
    static func isTaken(_ port: UInt16) -> Bool {
        answers(on: port) || !canBind(port)
    }

    /// The first free port after this one, to offer in its place.
    static func firstFree(after port: UInt16, tries: Int = 20) -> UInt16? {
        let start = Int(port)
        return (1...tries).lazy
            .compactMap { UInt16(exactly: start + $0) }
            .first { !isTaken($0) }
    }

    private static func address(_ port: UInt16, _ host: in_addr_t) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = host.bigEndian
        return address
    }

    private static func withSocketAddress<T>(_ value: sockaddr_in, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafePointer(to: value) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }

    /// Over loopback an answer or a refusal is immediate; the wait is for a listener too busy to accept.
    private static func answers(on port: UInt16) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        let result = withSocketAddress(address(port, INADDR_LOOPBACK)) { connect(descriptor, $0, $1) }
        if result == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var poller = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        guard poll(&poller, 1, 500) == 1 else { return true }
        var failure: Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &failure, &size)
        return failure == 0
    }

    private static func canBind(_ port: UInt16) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return true }
        defer { close(descriptor) }
        // As the server binds: without this, a connection the last run left closing would count as a server.
        var reuse: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        return withSocketAddress(address(port, INADDR_ANY)) { bind(descriptor, $0, $1) } == 0 || errno != EADDRINUSE
    }
}
