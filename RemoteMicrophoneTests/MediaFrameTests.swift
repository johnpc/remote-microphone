import Foundation
import Testing
@testable import RemoteMicrophone

struct MediaFrameTests {
    @Test func buildsWifiDatagram() {
        var builder = MediaFrameBuilder()
        let first = builder.next(payload: Data([0xAA, 0xBB, 0xCC]))
        #expect(Array(first) == [0x04, 0x00, 0x00, 0x0A, 0x00, 0x00, 0, 0, 0, 0, 0x00, 0xAA, 0xBB, 0xCC])
        let second = builder.next(payload: Data([0x01]))
        #expect(Array(second[4 ..< 6]) == [0x00, 0x01])
        #expect(Array(second[6 ..< 10]) == [0, 0, 0, 20])
        #expect(first.count == MediaFrameBuilder.headerLength + 3)
        let pcm = builder.next(payload: Data([9]), codec: .pcm16)
        #expect(pcm[10] == 0x01)
    }

    @Test func sequenceWrapsAndResets() {
        var builder = MediaFrameBuilder()
        for _ in 0 ..< 65536 { _ = builder.next(payload: Data()) }
        #expect(builder.sequence == 0)
        #expect(builder.timestamp == 65536 * 20)
        builder.reset()
        #expect(builder.timestamp == 0)
    }
}
