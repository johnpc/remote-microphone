import Foundation
import Network

/// One accepted control connection: reads messages, runs the reducer, writes replies.
final class ControlSession {
    private let connection: NWConnection
    private let reducer: HandshakeReducer
    private let queue: DispatchQueue
    private let onEvent: (ControlServerEvent) -> Void
    private var decoder = ControlMessageDecoder()
    private var phase: HandshakePhase = .awaitingConnect
    private var reportedDisconnect = false

    init(connection: NWConnection, reducer: HandshakeReducer, queue: DispatchQueue,
         onEvent: @escaping (ControlServerEvent) -> Void) {
        self.connection = connection
        self.reducer = reducer
        self.queue = queue
        self.onEvent = onEvent
    }

    var peerHost: String {
        guard case .hostPort(let host, _) = connection.endpoint else { return "?" }
        return Self.describe(host)
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in self?.stateChanged(state) }
        connection.start(queue: queue)
    }

    /// Writes already-encoded bytes (media messages) to the client.
    func sendRaw(_ data: Data) {
        connection.send(content: data, completion: .idempotent)
    }

    func close() {
        apply(reducer.disconnected(phase))
        connection.cancel()
        reportDisconnect()
    }

    private func stateChanged(_ state: NWConnection.State) {
        switch state {
        case .ready:
            onEvent(.clientConnected(peerHost))
            receive()
        case .failed, .cancelled:
            apply(reducer.disconnected(phase))
            reportDisconnect()
        default:
            break
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.handle(data) }
            if isComplete || error != nil {
                self.close()
            } else if case .closed = self.phase {
                return
            } else {
                self.receive()
            }
        }
    }

    private func handle(_ data: Data) {
        do {
            for message in try decoder.feed(data) {
                apply(reducer.reduce(phase, message))
            }
        } catch {
            close()
        }
    }

    private func apply(_ result: (HandshakePhase, [HandshakeEffect])) {
        phase = result.0
        for effect in result.1 {
            switch effect {
            case .reply(let message):
                connection.send(content: message.encoded, completion: .idempotent)
            case .startStreaming(let mediaPort, let codec, let cipher, let overTCP):
                onEvent(.streamingStarted(host: peerHost, mediaPort: mediaPort, codec: codec, cipher: cipher, overTCP: overTCP))
            case .receiverStats(let stats):
                onEvent(.receiverStats(stats))
            case .stopStreaming:
                onEvent(.streamingStopped)
            case .close:
                connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                    self?.connection.cancel()
                })
            }
        }
    }

    private func reportDisconnect() {
        guard !reportedDisconnect else { return }
        reportedDisconnect = true
        onEvent(.clientDisconnected)
    }

    /// Strips the interface scope (`fe80::1%en0` → `fe80::1`) for display and dialing.
    static func describe(_ host: NWEndpoint.Host) -> String {
        switch host {
        case .ipv4(let address): return "\(address)"
        case .ipv6(let address): return "\(address)".split(separator: "%").first.map(String.init) ?? "\(address)"
        case .name(let name, _): return name
        @unknown default: return "\(host)"
        }
    }
}
