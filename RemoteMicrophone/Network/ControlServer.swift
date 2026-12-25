import Foundation
import Network
import UIKit

/// Events the server reports to its owner (delivered on `queue`).
enum ControlServerEvent: Equatable {
    case listening(port: UInt16)
    case failed(String)
    case clientConnected(String)
    case streamingStarted(host: String, mediaPort: UInt16, codec: MediaCodec, cipher: FrameCipher?, overTCP: Bool)
    case receiverStats(ReceiverStats)
    case streamingStopped
    case clientDisconnected
}

/// Accepts WO Mic PC clients on the control port and runs the handshake.
///
/// One client at a time: a second connection while one is active is refused,
/// matching the stock phone app's behaviour.
final class ControlServer {
    static let serviceType = "_remotemic._tcp"
    static let serviceName = UIDevice.current.name
    private let queue = DispatchQueue(label: "remotemic.control")
    private let reducer: HandshakeReducer
    private let onEvent: (ControlServerEvent) -> Void
    private var listener: NWListener?
    private var session: ControlSession?

    init(defaultMediaPort: UInt16, onEvent: @escaping (ControlServerEvent) -> Void) {
        reducer = HandshakeReducer(defaultMediaPort: defaultMediaPort)
        self.onEvent = onEvent
    }

    func start(port: UInt16) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            onEvent(.failed("Invalid port \(port)")); return
        }
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let listener = try NWListener(using: parameters, on: nwPort)
            // Bonjour: lets our own receivers find the phone without typing an IP.
            listener.service = NWListener.Service(name: Self.serviceName, type: Self.serviceType)
            listener.stateUpdateHandler = { [weak self] state in self?.listenerChanged(state, port: port) }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            onEvent(.failed("Could not listen on port \(port): \(error.localizedDescription)"))
        }
    }

    /// Transport that writes media into the active client's control stream (TCP-media sessions).
    var tcpMediaTransport: MediaTransport? {
        session.map { session in TCPMediaTransport { data in session.sendRaw(data) } }
    }

    func stop() {
        queue.async { [self] in
            session?.close()
            session = nil
            listener?.cancel()
            listener = nil
        }
    }

    private func listenerChanged(_ state: NWListener.State, port: UInt16) {
        switch state {
        case .ready: onEvent(.listening(port: port))
        case .failed(let error): onEvent(.failed(error.localizedDescription))
        default: break
        }
    }

    private func accept(_ connection: NWConnection) {
        guard session == nil else { connection.cancel(); return }
        let session = ControlSession(connection: connection, reducer: reducer, queue: queue) { [weak self] event in
            self?.onEvent(event)
            if event == .clientDisconnected { self?.session = nil }
        }
        self.session = session
        session.start()
    }
}
