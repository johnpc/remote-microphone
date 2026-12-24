import Foundation
import Network

/// Fire-and-forget UDP sender for media datagrams.
final class MediaSender {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "remotemic.media", qos: .userInteractive)
    private(set) var sentCount = 0

    init(host: NWEndpoint.Host, port: NWEndpoint.Port) {
        connection = NWConnection(host: host, port: port, using: .udp)
        connection.start(queue: queue)
    }

    func send(_ datagram: Data) {
        sentCount += 1
        connection.send(content: datagram, completion: .idempotent)
    }

    func cancel() {
        connection.cancel()
    }
}
