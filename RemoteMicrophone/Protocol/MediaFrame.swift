import Foundation

/// Builds WO Mic Wi-Fi media datagrams.
///
/// Layout: `04 00 | length:u16 | sequence:u16 | timestamp:u32 | flags:u8 | opus`
/// where `length` counts everything after itself (7 header bytes + payload).
/// One datagram carries one 20 ms Opus frame.
struct MediaFrameBuilder {
    static let headerLength = 11
    static let defaultFrameDurationMs: UInt32 = 20
    /// Largest Opus packet the PC client accepts.
    static let maxPayloadLength = 1275

    let frameDurationMs: UInt32
    private(set) var sequence: UInt16 = 0
    private(set) var timestamp: UInt32 = 0

    init(frameDurationMs: UInt32 = MediaFrameBuilder.defaultFrameDurationMs) {
        self.frameDurationMs = frameDurationMs
    }

    /// Wraps one Opus packet and advances the sequence/timestamp counters.
    mutating func next(payload: Data) -> Data {
        var datagram = Data(capacity: Self.headerLength + payload.count)
        datagram.append(contentsOf: [0x04, 0x00])
        datagram.append(contentsOf: UInt16(7 + payload.count).bigEndianBytes)
        datagram.append(contentsOf: sequence.bigEndianBytes)
        datagram.append(contentsOf: timestamp.bigEndianBytes)
        datagram.append(0x00)
        datagram.append(payload)
        sequence &+= 1
        timestamp &+= frameDurationMs
        return datagram
    }

    mutating func reset() {
        sequence = 0
        timestamp = 0
    }
}
