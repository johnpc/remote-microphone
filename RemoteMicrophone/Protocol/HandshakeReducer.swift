import Foundation

/// Where one control connection is in the WO Mic handshake.
///
/// The PC client drives it: connect → configure → start. The phone (us) answers
/// each step and, once started, pushes Opus frames over UDP to the client's
/// address on the negotiated media port. Captured from the 2025 Windows client:
/// `65` payload `04 06 01 00 00 00`, `66` payload `02 02 00 00 ea 60` (UDP
/// 60000), `67` empty, then `69` every 500 ms (no reply expected; the client
/// drops the link after ~5 s without audio, not without replies).
enum HandshakePhase: Equatable {
    case awaitingConnect
    case connected
    case configured(mediaPort: UInt16)
    case streaming(mediaPort: UInt16)
    case closed
}

/// Side effects the connection layer performs after a reduction.
enum HandshakeEffect: Equatable {
    case reply(ControlMessage)
    case startStreaming(mediaPort: UInt16)
    case stopStreaming
    case close
}

/// Pure WO Mic handshake state machine: message in → phase + effects out.
struct HandshakeReducer {
    /// Media framing id announced in the connect reply. 4 = Wi-Fi datagrams
    /// (`04 00 | len | seq | ts | flag | opus`).
    static let wifiFraming: UInt8 = 0x04
    static let ok: UInt8 = 0x00

    /// Port the phone streams to when the client's configure payload does not
    /// carry one (older clients send a transport id there instead).
    let defaultMediaPort: UInt16

    func reduce(_ phase: HandshakePhase, _ message: ControlMessage) -> (HandshakePhase, [HandshakeEffect]) {
        switch (message.knownTag, phase) {
        case (.connect, .awaitingConnect):
            return (.connected, [.reply(ControlMessage(.connect, payload: [Self.ok, Self.wifiFraming]))])
        case (.configure, .connected):
            let port = Self.mediaPort(in: message.payload) ?? defaultMediaPort
            return (.configured(mediaPort: port), [.reply(ControlMessage(.configure, payload: [Self.ok]))])
        case (.start, .configured(let port)):
            return (.streaming(mediaPort: port), [.reply(ControlMessage(.start, payload: [Self.ok])), .startStreaming(mediaPort: port)])
        case (.keepAlive, .streaming):
            return (phase, [])
        case (.keepAlive, _):
            return (phase, [])
        case (_, .closed):
            return (.closed, [])
        default:
            // Out-of-order or unknown command: the stock client treats any
            // non-zero status as a version mismatch and disconnects, so do the same.
            let wasStreaming: [HandshakeEffect] = { if case .streaming = phase { return [.stopStreaming] } else { return [] } }()
            return (.closed, wasStreaming + [.reply(ControlMessage(tag: message.tag, payload: Data([0x01]))), .close])
        }
    }

    /// The connection dropped; release the media stream if it was running.
    func disconnected(_ phase: HandshakePhase) -> (HandshakePhase, [HandshakeEffect]) {
        if case .streaming = phase { return (.closed, [.stopStreaming]) }
        return (.closed, [])
    }

    /// Reads the UDP port from a configure payload.
    ///
    /// Two client dialects exist for `02 02 XX XX XX XX`: the trailing four
    /// bytes are either the media port (`00 00 hi lo`) or a transport id
    /// (`00 00 00 03` for Wi-Fi). A value that is not a usable port means the
    /// client did not tell us and expects our configured default.
    static func mediaPort(in payload: Data) -> UInt16? {
        guard payload.count >= 6 else { return nil }
        let value = UInt32(bigEndianBytes: payload[payload.startIndex + 2 ..< payload.startIndex + 6])
        guard value > 1024, value <= UInt32(UInt16.max) else { return nil }
        return UInt16(value)
    }
}
