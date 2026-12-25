import Foundation

/// Where media datagrams go: UDP to the PC (Wi-Fi), or wrapped into the control
/// TCP stream (USB tunnels such as iproxy/usbmuxd, where UDP cannot follow).
protocol MediaTransport: AnyObject {
    func send(_ datagram: Data)
    func cancel()
}

extension MediaSender: MediaTransport {}

/// Sends each datagram as a `0x74` control message on an existing connection.
final class TCPMediaTransport: MediaTransport {
    private let write: (Data) -> Void
    private(set) var sentCount = 0

    init(write: @escaping (Data) -> Void) {
        self.write = write
    }

    func send(_ datagram: Data) {
        sentCount += 1
        write(ControlMessage(.media, payload: Array(datagram)).encoded)
    }

    func cancel() {}
}
