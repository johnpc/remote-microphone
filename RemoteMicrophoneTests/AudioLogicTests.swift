import Foundation
import Testing
@testable import RemoteMicrophone

struct AudioLogicTests {
    @Test func chunkerEmitsExactFrames() {
        var chunker = FrameChunker(frameLength: 4)
        #expect(chunker.append([1, 2, 3]).isEmpty)
        #expect(chunker.pendingCount == 3)
        let frames = chunker.append([4, 5, 6, 7, 8, 9])
        #expect(frames == [[1, 2, 3, 4], [5, 6, 7, 8]])
        #expect(chunker.pendingCount == 1)
        chunker.reset()
        #expect(chunker.pendingCount == 0)
    }

    @Test func defaultFrameIs20msAt48k() {
        #expect(FrameChunker().frameLength == 960)
    }

    @Test func levelMeterRange() {
        #expect(LevelMeter.level([]) == 0)
        #expect(LevelMeter.level([Int16](repeating: 0, count: 10)) == 0)
        let fullScale = [Int16](repeating: Int16.max, count: 10)
        #expect(abs(LevelMeter.level(fullScale) - 1) < 0.001)
        let quiet = [Int16](repeating: 33, count: 10) // about -60 dBFS
        #expect(LevelMeter.level(quiet) < 0.02)
        #expect(LevelMeter.normalized(decibels: -30) == 0.5)
        #expect(LevelMeter.decibels(rms: 0) == LevelMeter.floorDecibels)
    }

    @Test func gainScalesClipsAndMutes() {
        #expect(Gain.apply([100, -100], multiplier: 2, muted: false) == [200, -200])
        #expect(Gain.apply([30000], multiplier: 2, muted: false) == [Int16.max])
        #expect(Gain.apply([-30000], multiplier: 2, muted: false) == [Int16.min])
        #expect(Gain.apply([100, -100], multiplier: 1, muted: false) == [100, -100])
        #expect(Gain.apply([100, -100], multiplier: 2, muted: true) == [0, 0])
        #expect(abs(Gain.multiplier(decibels: 6) - 1.995) < 0.01)
        #expect(Gain.multiplier(decibels: 0) == 1)
    }

    @Test func opusEncoderProducesPackets() throws {
        let encoder = try OpusEncoder(bitRate: 32_000)
        #expect(encoder.bitRate == 32_000)
        let tone = (0 ..< OpusFormat.frameLength).map { Int16(8000 * sin(Double($0) * 2 * .pi * 440 / 48000)) }
        let packet = try encoder.encode(tone)
        #expect(!packet.isEmpty)
        #expect(packet.count <= MediaFrameBuilder.maxPayloadLength)
        let second = try encoder.encode([Int16](repeating: 0, count: OpusFormat.frameLength))
        #expect(!second.isEmpty)
    }

    @Test func voiceChatModeRequiresPlayAndRecord() {
        let processed = AudioSessionConfig.categoryAndMode(voiceProcessing: true)
        #expect(processed.0 == .playAndRecord && processed.1 == .voiceChat)
        let raw = AudioSessionConfig.categoryAndMode(voiceProcessing: false)
        #expect(raw.0 == .record && raw.1 == .measurement)
    }
}
