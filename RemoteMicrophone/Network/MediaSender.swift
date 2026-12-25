import Foundation
import Network

/// Fire-and-forget UDP sender for media datagrams.
///
/// Reports whether the path is usable: iOS blocks LAN traffic until the user
/// grants Local Network access, which shows up as a `.waiting` connection with
/// a "Local network prohibited" path, not as a send error.
final class MediaSender {
    enum PathState: Equatable { case connecting, ready, localNetworkDenied, failed(String) }

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "remotemic.media", qos: .userInteractive)
    private(set) var sentCount = 0

    init(host: NWEndpoint.Host, port: NWEndpoint.Port, onState: ((PathState) -> Void)? = nil) {
        connection = NWConnection(host: host, port: port, using: .udp)
        connection.stateUpdateHandler = { state in onState?(Self.pathState(for: state)) }
        connection.start(queue: queue)
    }

    func send(_ datagram: Data) {
        sentCount += 1
        connection.send(content: datagram, completion: .idempotent)
    }

    func cancel() {
        connection.cancel()
    }

    static func pathState(for state: NWConnection.State) -> PathState {
        switch state {
        case .ready: return .ready
        case .waiting(let error), .failed(let error):
            if isLocalNetworkDenied(error) { return .localNetworkDenied }
            if case .failed = state { return .failed(error.localizedDescription) }
            return .connecting
        default: return .connecting
        }
    }

    /// `kNWErrorLocalNetworkDenied` is the "Local network prohibited" path status.
    static func isLocalNetworkDenied(_ error: NWError) -> Bool {
        if case .posix(let code) = error, code == .EPERM || code == .ENOTCONN { return true }
        return "\(error)".localizedCaseInsensitiveContains("local network")
    }
}
