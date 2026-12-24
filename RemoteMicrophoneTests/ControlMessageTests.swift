import Foundation
import Testing
@testable import RemoteMicrophone

struct ControlMessageTests {
    @Test func encodesTagLengthPayload() {
        let message = ControlMessage(.connect, payload: [0x04, 0x04, 0x00, 0x00, 0x00, 0x00])
        #expect(Array(message.encoded) == [0x65, 0, 0, 0, 6, 0x04, 0x04, 0, 0, 0, 0])
    }

    @Test func encodesEmptyPayload() {
        #expect(Array(ControlMessage(.start).encoded) == [0x67, 0, 0, 0, 0])
    }

    @Test func decodesOneMessage() throws {
        var decoder = ControlMessageDecoder()
        let messages = try decoder.feed(Data([0x65, 0, 0, 0, 2, 0xAA, 0xBB]))
        #expect(messages == [ControlMessage(tag: 0x65, payload: Data([0xAA, 0xBB]))])
    }

    @Test func decodesAcrossSplitReads() throws {
        var decoder = ControlMessageDecoder()
        #expect(try decoder.feed(Data([0x66, 0, 0])).isEmpty)
        #expect(try decoder.feed(Data([0, 1])).isEmpty)
        let messages = try decoder.feed(Data([0x00, 0x67, 0, 0, 0, 0]))
        #expect(messages.map(\.tag) == [0x66, 0x67])
        #expect(messages[0].payload == Data([0x00]))
    }

    @Test func rejectsAbsurdLength() {
        var decoder = ControlMessageDecoder()
        #expect(throws: ControlDecodeError.payloadTooLarge(0xFFFF_FFFF)) {
            try decoder.feed(Data([0x65, 0xFF, 0xFF, 0xFF, 0xFF]))
        }
    }

    @Test func unknownTagIsNil() {
        #expect(ControlMessage(tag: 0x42).knownTag == nil)
        #expect(ControlMessage(tag: 0x69).knownTag == .keepAlive)
    }

    @Test func bigEndianRoundTrip() {
        #expect(UInt32(0x0102_0304).bigEndianBytes == [1, 2, 3, 4])
        #expect(UInt32(bigEndianBytes: Data([0, 0, 0xC0, 0])) == 49152)
        #expect(UInt16(49152).bigEndianBytes == [0xC0, 0x00])
    }
}
