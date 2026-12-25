import Foundation
import Testing
@testable import RemoteMicrophone

struct ProcessingTests {
    func tone(amplitude: Float, count: Int = 960, hz: Double = 440) -> [Int16] {
        (0 ..< count).map { Int16(amplitude * Float(Int16.max) * Float(sin(Double($0) * 2 * .pi * hz / 48000))) }
    }

    @Test func gateClosesOnQuietAndOpensOnLoud() {
        var gate = NoiseGate(thresholdDecibels: -40, attackMs: 1, releaseMs: 20, holdMs: 0)
        let quiet = tone(amplitude: 0.001)   // about -60 dBFS
        let loud = tone(amplitude: 0.3)      // about -13 dBFS
        let closed = gate.process(quiet)
        #expect(LevelMeter.level(closed) < 0.01)
        #expect(!gate.isOpen)
        let opened = gate.process(loud)
        #expect(gate.isOpen)
        #expect(LevelMeter.rms(opened) > LevelMeter.rms(loud) * 0.8)
        // Release: one quiet 20 ms frame after a 20 ms release is nearly silent.
        _ = gate.process(quiet)
        let after = gate.process(quiet)
        #expect(LevelMeter.rms(after) < 0.0002)
    }

    @Test func gateHoldBridgesShortPauses() {
        var gate = NoiseGate(thresholdDecibels: -40, attackMs: 1, releaseMs: 10, holdMs: 100)
        _ = gate.process(tone(amplitude: 0.3))
        for _ in 0 ..< 4 { _ = gate.process(tone(amplitude: 0.001)) }  // 80 ms of quiet < 100 ms hold
        #expect(gate.isOpen)
        for _ in 0 ..< 3 { _ = gate.process(tone(amplitude: 0.001)) }
        #expect(!gate.isOpen)
    }

    @Test func gateCoefficient() {
        #expect(NoiseGate.coefficient(timeMs: 0, sampleRate: 48000) == 1)
        let c = NoiseGate.coefficient(timeMs: 100, sampleRate: 48000)
        #expect(c > 0 && c < 0.01)
    }

    @Test func autoGainConvergesTowardTarget() {
        var agc = AutoGain(targetDecibels: -18, maxGainDecibels: 24)
        let quiet = tone(amplitude: 0.01)  // -40 dBFS
        var out = quiet
        for _ in 0 ..< 100 { out = agc.process(quiet) }
        let level = LevelMeter.decibels(rms: LevelMeter.rms(out))
        #expect(level > -22 && level < -14)
        #expect(agc.gainDecibels > 15)
        // Too loud: pulled down quickly.
        var loudOut = [Int16]()
        for _ in 0 ..< 10 { loudOut = agc.process(tone(amplitude: 0.9)) }
        #expect(LevelMeter.decibels(rms: LevelMeter.rms(loudOut)) < -12)
        #expect(agc.gainDecibels < 0)
        agc.reset()
        #expect(agc.gainDecibels == 0)
    }

    @Test func autoGainIgnoresNoiseFloor() {
        var agc = AutoGain(targetDecibels: -18, noiseFloorDecibels: -55)
        for _ in 0 ..< 50 { _ = agc.process(tone(amplitude: 0.0005)) }  // about -66 dBFS
        #expect(agc.gainDecibels == 0)
    }

    @Test func processorChainAndClipDetection() {
        var settings = ProcessingSettings()
        settings.gateEnabled = false
        settings.autoGainEnabled = false
        var processor = AudioProcessor(settings: settings)
        let (out, report) = processor.process(tone(amplitude: 0.5))
        #expect(out.count == 960 && !report.clipped && report.gateOpen && report.level > 0.5)
        settings.gainDecibels = 12
        processor.settings = settings
        let (_, hot) = processor.process(tone(amplitude: 0.5))
        #expect(hot.clipped)
        settings.muted = true
        processor.settings = settings
        let (silent, mutedReport) = processor.process(tone(amplitude: 0.5))
        #expect(silent.allSatisfy { $0 == 0 } && mutedReport.level == 0)
        #expect(AudioProcessor.isClipped([Int16.max]) && !AudioProcessor.isClipped([1000]))
    }

    @Test func processingSettingsFollowMode() {
        var mic = MicSettings()
        #expect(ProcessingSettings(mic).gateEnabled && !ProcessingSettings(mic).autoGainEnabled)
        mic.autoGain = true
        #expect(ProcessingSettings(mic, muted: true).muted && ProcessingSettings(mic).autoGainEnabled)
        mic.select(mode: .music)
        #expect(mic.bitRate == 96_000 && !mic.voiceProcessing)
        #expect(!ProcessingSettings(mic).gateEnabled && !ProcessingSettings(mic).autoGainEnabled)
        mic.bitRate = 64_000
        mic.select(mode: .voice)
        #expect(mic.bitRate == 64_000)
    }

    @Test func frameLengthsAndStats() {
        #expect(OpusFormat.frameLength(forMilliseconds: 10) == 480)
        #expect(OpusFormat.frameLength(forMilliseconds: 20) == 960)
        var builder = MediaFrameBuilder(frameDurationMs: 10)
        _ = builder.next(payload: Data([1])); _ = builder.next(payload: Data([1]))
        #expect(builder.timestamp == 20)
        var stats = StreamStats(startedAt: Date())
        stats.packetsSent = 100; stats.bytesSent = 4000
        #expect(stats.seconds(frameMs: 10) == 1 && stats.seconds(frameMs: 20) == 2)
        #expect(abs(stats.kilobitsPerSecond(frameMs: 20) - 16) < 0.01)
    }

    @Test func tenMillisecondOpusFrames() throws {
        let encoder = try OpusEncoder(bitRate: 32_000, frameLength: 480)
        let packet = try encoder.encode(tone(amplitude: 0.2, count: 480))
        #expect(!packet.isEmpty && packet.count <= MediaFrameBuilder.maxPayloadLength)
    }

    @Test func inputResolution() {
        let a = AudioInput(id: "a", name: "iPhone Microphone", kind: "MicrophoneBuiltIn")
        let b = AudioInput(id: "b", name: "AirPods", kind: "BluetoothHFP")
        #expect(AudioInputs.resolve(preferred: "b", available: [a, b], current: a) == b)
        #expect(AudioInputs.resolve(preferred: "zzz", available: [a, b], current: a) == a)
        #expect(AudioInputs.resolve(preferred: nil, available: [a, b], current: nil) == a)
        #expect(a.kindLabel == "Built-in" && b.kindLabel == "Bluetooth")
        #expect(AudioInput.label(forPortType: "Weird") == "Weird")
    }
}
