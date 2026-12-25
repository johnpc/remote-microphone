import Foundation

/// Where one control connection is in the WO Mic handshake.
///
/// The PC client drives it: connect → configure → start. The phone (us) answers
/// each step and, once started, pushes Opus frames over UDP to the client's
/// address on the negotiated media port. Captured from the 2025 Windows client:
/// `65` payload `04 06 01 00 00 00`, `66` payload `02 02 00 00 ea 60` (UDP
/// 60000), `67` empty, then `69` every 500 ms (no reply expected; the client
/// drops the link after ~5 s without audio, not without replies).
/// Payload format of the media datagrams, announced by the flag byte.
enum MediaCodec: UInt8, Equatable {
    case opus = 0
    /// Raw 16-bit little-endian PCM, 48 kHz mono. Only Remote Mic receivers ask for it.
    case pcm16 = 1
}

/// Who is on the other end: the stock WO Mic client, or a Remote Mic receiver
/// (v2 hello) that negotiates a codec and expects keep-alive replies.
struct HandshakeSession: Equatable {
    var codec: MediaCodec = .opus
    var isRemoteMic = false
    /// Present when the receiver offered a public key and we agreed on a media key.
    var cipher: FrameCipher?
    /// Media rides inside the control TCP stream (USB tunnel) instead of UDP.
    var mediaOverTCP = false
}

/// Loss/underrun counters a Remote Mic receiver reports back every couple of seconds.
struct ReceiverStats: Equatable {
    var datagrams: UInt32
    var lost: UInt32
    var underruns: UInt32

    init?(payload: Data) {
        guard payload.count >= 12 else { return nil }
        let base = payload.startIndex
        datagrams = UInt32(bigEndianBytes: payload[base ..< base + 4])
        lost = UInt32(bigEndianBytes: payload[base + 4 ..< base + 8])
        underruns = UInt32(bigEndianBytes: payload[base + 8 ..< base + 12])
    }

    init(datagrams: UInt32, lost: UInt32, underruns: UInt32) {
        self.datagrams = datagrams; self.lost = lost; self.underruns = underruns
    }
}

enum HandshakePhase: Equatable {
    case awaitingConnect
    case connected(HandshakeSession)
    case configured(mediaPort: UInt16, session: HandshakeSession)
    case streaming(mediaPort: UInt16, session: HandshakeSession)
    case closed

    static let connected = HandshakePhase.connected(HandshakeSession())
    static func configured(mediaPort: UInt16) -> HandshakePhase { .configured(mediaPort: mediaPort, session: HandshakeSession()) }
    static func streaming(mediaPort: UInt16) -> HandshakePhase { .streaming(mediaPort: mediaPort, session: HandshakeSession()) }
}

/// Side effects the connection layer performs after a reduction.
enum HandshakeEffect: Equatable {
    case reply(ControlMessage)
    case startStreaming(mediaPort: UInt16, codec: MediaCodec, cipher: FrameCipher?, overTCP: Bool)
    case receiverStats(ReceiverStats)
    case stopStreaming
    case close
}

/// Pure WO Mic handshake state machine: message in → phase + effects out.
struct HandshakeReducer {
    /// Media framing id announced in the connect reply. 4 = Wi-Fi datagrams
    /// (`04 00 | len | seq | ts | flag | opus`).
    static let wifiFraming: UInt8 = 0x04
    static let ok: UInt8 = 0x00
    /// Hello flag bit: the sender offers (or confirms) media encryption.
    static let encryptFlag: UInt8 = 0x01
    /// Hello flag bit: send media inside the control stream (USB / TCP tunnel).
    static let tcpMediaFlag: UInt8 = 0x02

    /// Port the phone streams to when the client's configure payload does not
    /// carry one (older clients send a transport id there instead).
    let defaultMediaPort: UInt16
    var keyAgreement: KeyAgreement = .live

    init(defaultMediaPort: UInt16, keyAgreement: KeyAgreement = .live) {
        self.defaultMediaPort = defaultMediaPort
        self.keyAgreement = keyAgreement
    }

    func reduce(_ phase: HandshakePhase, _ message: ControlMessage) -> (HandshakePhase, [HandshakeEffect]) {
        switch (message.knownTag, phase) {
        case (.connect, .awaitingConnect):
            return (.connected, [.reply(ControlMessage(.connect, payload: [Self.ok, Self.wifiFraming]))])
        case (.connectV2, .awaitingConnect):
            let codec = Self.codec(in: message.payload)
            var session = HandshakeSession(codec: codec, isRemoteMic: true)
            session.mediaOverTCP = Self.flags(in: message.payload) & Self.tcpMediaFlag != 0
            var flags: UInt8 = session.mediaOverTCP ? Self.tcpMediaFlag : 0
            var key: [UInt8] = []
            if let peer = Self.publicKey(in: message.payload), let agreed = keyAgreement.respond(peer) {
                session.cipher = agreed.cipher
                flags |= Self.encryptFlag
                key = Array(agreed.ourPublicKey)
            }
            var reply: [UInt8] = [Self.ok, Self.wifiFraming, codec.rawValue]
            if flags != 0 { reply += [flags] + key }
            return (.connected(session), [.reply(ControlMessage(.connectV2, payload: reply))])
        case (.configure, .connected(let session)):
            let port = Self.mediaPort(in: message.payload) ?? defaultMediaPort
            return (.configured(mediaPort: port, session: session), [.reply(ControlMessage(.configure, payload: [Self.ok]))])
        case (.start, .configured(let port, let session)):
            return (.streaming(mediaPort: port, session: session),
                    [.reply(ControlMessage(.start, payload: [Self.ok])),
                     .startStreaming(mediaPort: port, codec: session.codec, cipher: session.cipher, overTCP: session.mediaOverTCP)])
        case (.receiverStats, .streaming):
            return (phase, ReceiverStats(payload: message.payload).map { [.receiverStats($0)] } ?? [])
        case (.keepAlive, .streaming(_, let session)) where session.isRemoteMic:
            // Remote Mic receivers get an echo so they can tell a dead phone from a quiet one.
            return (phase, [.reply(ControlMessage(.keepAlive))])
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

    /// v2 hello payload: `[version, codec]`; unknown codecs fall back to Opus.
    static func codec(in payload: Data) -> MediaCodec {
        guard payload.count >= 2, let codec = MediaCodec(rawValue: payload[payload.startIndex + 1]) else { return .opus }
        return codec
    }

    /// v2 hello flags byte (0 when the receiver sent only `[version, codec]`).
    static func flags(in payload: Data) -> UInt8 {
        payload.count >= 3 ? payload[payload.startIndex + 2] : 0
    }

    /// v2 hello: `[version, codec, flags, pubkey(32)]` → the receiver's X25519 public key, if offered.
    static func publicKey(in payload: Data) -> Data? {
        guard payload.count >= 35, flags(in: payload) & encryptFlag != 0 else { return nil }
        return Data(payload[payload.startIndex + 3 ..< payload.startIndex + 35])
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
