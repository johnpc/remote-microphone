import Foundation

/// One message on the WO Mic control channel (TCP).
///
/// Wire layout, both directions: `[tag:1][length:u32 big-endian][payload]`.
struct ControlMessage: Equatable {
    enum Tag: UInt8 {
        case connect = 0x65      // "e": client hello, reply = [status, framing]
        case configure = 0x66    // "f": media/version check, reply = [status]
        case start = 0x67        // "g": start streaming, reply = [status]
        case keepAlive = 0x69    // "i": heartbeat / disconnect notice, no reply
        case connectV2 = 0x72    // "r": Remote Mic hello [version, codec, flags?, pubkey32?]; reply [status, framing, codec, flags?, pubkey32?]
        case receiverStats = 0x73 // "s": receiver → phone [datagrams u32, lost u32, underruns u32], no reply
        case media = 0x74         // "t": phone → receiver, one media datagram (USB / TCP-tunnel mode)
    }

    static let headerLength = 5
    /// Upper bound on a sane control payload; anything larger is a desync.
    static let maxPayloadLength = 4096

    let tag: UInt8
    let payload: Data

    init(tag: UInt8, payload: Data = Data()) {
        self.tag = tag
        self.payload = payload
    }

    init(_ tag: Tag, payload: [UInt8] = []) {
        self.init(tag: tag.rawValue, payload: Data(payload))
    }

    var knownTag: Tag? { Tag(rawValue: tag) }

    /// Serialises the message for the wire.
    var encoded: Data {
        var data = Data(capacity: Self.headerLength + payload.count)
        data.append(tag)
        data.append(contentsOf: UInt32(payload.count).bigEndianBytes)
        data.append(payload)
        return data
    }
}

enum ControlDecodeError: Error, Equatable {
    case payloadTooLarge(UInt32)
}

/// Incremental decoder for a TCP byte stream carrying control messages.
struct ControlMessageDecoder {
    private var buffer = Data()

    /// Appends bytes and returns every complete message now available.
    mutating func feed(_ bytes: Data) throws -> [ControlMessage] {
        buffer.append(bytes)
        var messages: [ControlMessage] = []
        while buffer.count >= ControlMessage.headerLength {
            let length = UInt32(bigEndianBytes: buffer[buffer.startIndex + 1 ..< buffer.startIndex + 5])
            guard length <= ControlMessage.maxPayloadLength else {
                throw ControlDecodeError.payloadTooLarge(length)
            }
            let total = ControlMessage.headerLength + Int(length)
            guard buffer.count >= total else { break }
            let tag = buffer[buffer.startIndex]
            let payload = Data(buffer[buffer.startIndex + 5 ..< buffer.startIndex + total])
            messages.append(ControlMessage(tag: tag, payload: payload))
            buffer.removeFirst(total)
        }
        return messages
    }
}

extension UInt32 {
    var bigEndianBytes: [UInt8] {
        [UInt8(self >> 24 & 0xff), UInt8(self >> 16 & 0xff), UInt8(self >> 8 & 0xff), UInt8(self & 0xff)]
    }

    init(bigEndianBytes slice: Data) {
        var value: UInt32 = 0
        for byte in slice.prefix(4) { value = value << 8 | UInt32(byte) }
        self = value
    }
}

extension UInt16 {
    var bigEndianBytes: [UInt8] { [UInt8(self >> 8 & 0xff), UInt8(self & 0xff)] }
}
