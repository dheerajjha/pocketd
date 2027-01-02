import Foundation
import Network

/// Says when this Mac joins, leaves or changes network, which is when the address other devices use may have changed.
@MainActor
final class NetworkWatch {
    var onChange: (() -> Void)?
    private var monitor: NWPathMonitor?

    func stop() {
        monitor?.cancel()
        monitor = nil
        onChange = nil
    }

    func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor in
                // The path is reported a moment before the router has given out an address.
                try? await Task.sleep(for: .seconds(2))
                self?.onChange?()
            }
        }
        monitor.start(queue: .global(qos: .utility))
        self.monitor = monitor
    }
}
