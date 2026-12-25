import Foundation
import Network
import Testing
@testable import RemoteMicrophone

/// Feeds synthetic audio through the real pipeline and reads the datagrams
/// off a loopback UDP socket, the way the PC client would.
struct StreamPipelineTests {
    @Test func framesArriveAsWifiDatagrams() async throws {
        let receiver = try UDPCollector()
        let port = try await receiver.ready()
        let reports = ProgressLog()
        var settings = MicSettings()
        settings.noiseGate = false
        let pipeline = try StreamPipeline(settings: settings) { report, stats in
            Task { await reports.append(level: report.level, stats: stats) }
        }
        try pipeline.attach(host: "127.0.0.1", mediaPort: port)

        // 10 frames of a 440 Hz tone, delivered in uneven chunks like a mic tap.
        let tone = (0 ..< OpusFormat.frameLength * 10).map { Int16(8000 * sin(Double($0) * 2 * .pi * 440 / 48000)) }
        var offset = 0
        for chunk in [1000, 2500, 100, 4000, 2000] {
            pipeline.ingest(Array(tone[offset ..< offset + chunk]))
            offset += chunk
        }
        pipeline.ingest(Array(tone[offset...]))
        // Progress is reported every 5 frames; two silent frames round the count up to 12.
        pipeline.ingest([Int16](repeating: 0, count: OpusFormat.frameLength * 2))

        let datagrams = try await receiver.collect(count: 12)
        for (index, datagram) in datagrams.enumerated() {
            #expect(datagram[0] == 0x04 && datagram[1] == 0x00)
            let length = Int(datagram[2]) << 8 | Int(datagram[3])
            #expect(length == 7 + datagram.count - MediaFrameBuilder.headerLength)
            #expect(Int(datagram[4]) << 8 | Int(datagram[5]) == index)
            #expect(datagram.count > MediaFrameBuilder.headerLength)
        }
        let last = try await reports.waitForPackets(12)
        #expect(last.stats.packetsSent == 12)
        #expect(last.level > 0.2)
        pipeline.detach()
        pipeline.stop()
    }

    @Test func mutedAudioStillStreamsButMetersSilent() async throws {
        let receiver = try UDPCollector()
        let port = try await receiver.ready()
        let reports = ProgressLog()
        let pipeline = try StreamPipeline(settings: MicSettings()) { report, stats in
            Task { await reports.append(level: report.level, stats: stats) }
        }
        var processing = pipeline.processing
        processing.muted = true
        processing.gainDecibels = 6
        pipeline.processing = processing
        #expect(abs(pipeline.processing.gainDecibels - 6) < 0.01)
        #expect(pipeline.processing.muted)
        try pipeline.attach(host: "127.0.0.1", mediaPort: port)
        pipeline.ingest([Int16](repeating: 12000, count: OpusFormat.frameLength * 5))
        let datagrams = try await receiver.collect(count: 5)
        #expect(datagrams.count == 5)
        #expect(try await reports.waitForPackets(5).level == 0)
        pipeline.stop()
    }

    @Test func rejectsPortZero() throws {
        let pipeline = try StreamPipeline(settings: MicSettings()) { _, _ in }
        #expect(throws: StreamPipeline.PipelineError.self) { try pipeline.attach(host: "127.0.0.1", mediaPort: 0) }
        #expect(!pipeline.isCapturing)
    }
}

actor ProgressLog {
    struct Entry { let level: Float; let stats: StreamStats }
    private(set) var entries: [Entry] = []
    func append(level: Float, stats: StreamStats) { entries.append(Entry(level: level, stats: stats)) }

    /// Progress is reported asynchronously; wait for the report that saw `count` packets.
    func waitForPackets(_ count: Int, timeout: Duration = .seconds(5)) async throws -> Entry {
        let deadline = ContinuousClock.now + timeout
        while true {
            if let entry = entries.last(where: { $0.stats.packetsSent >= count }) { return entry }
            guard ContinuousClock.now < deadline else { throw UDPCollector.CollectTimeout(received: entries.last?.stats.packetsSent ?? 0) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// Loopback UDP listener that stores every datagram it receives.
final class UDPCollector: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "test.udp")
    private let lock = NSLock()
    private var datagrams: [Data] = []
    private var portContinuation: CheckedContinuation<UInt16, Error>?

    init() throws {
        listener = try NWListener(using: .udp, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: self!.queue)
            self?.receive(on: connection)
        }
    }

    func ready() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            portContinuation = continuation
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, let pending = self.portContinuation else { return }
                switch state {
                case .ready: self.portContinuation = nil; pending.resume(returning: self.listener.port!.rawValue)
                case .failed(let error): self.portContinuation = nil; pending.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func collect(count: Int, timeout: Duration = .seconds(5)) async throws -> [Data] {
        let deadline = ContinuousClock.now + timeout
        while true {
            let snapshot = received()
            if snapshot.count >= count { return Array(snapshot.prefix(count)) }
            guard ContinuousClock.now < deadline else { throw CollectTimeout(received: snapshot.count) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func received() -> [Data] {
        lock.lock(); defer { lock.unlock() }
        return datagrams
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil else { return }
            if let data { self.lock.lock(); self.datagrams.append(data); self.lock.unlock() }
            self.receive(on: connection)
        }
    }

    struct CollectTimeout: Error { let received: Int }

    @Test func syntheticSourceDrivesThePipeline() async throws {
        let receiver = try UDPCollector()
        let port = try await receiver.ready()
        let reports = ProgressLog()
        let pipeline = try StreamPipeline(settings: MicSettings(), makeSource: { SyntheticToneSource(handler: $0) }) { report, stats in
            Task { await reports.append(level: report.level, stats: stats) }
        }
        try pipeline.start()
        #expect(pipeline.isCapturing)
        try pipeline.resumeCapture()
        #expect(pipeline.isCapturing)
        try pipeline.attach(host: "127.0.0.1", mediaPort: port)
        let datagrams = try await receiver.collect(count: 5)
        #expect(datagrams.count == 5)
        #expect(try await reports.waitForPackets(5).level > 0.1)
        pipeline.stop()
    }

    @Test func pcmCodecSendsRawSamples() async throws {
        let receiver = try UDPCollector()
        let port = try await receiver.ready()
        var settings = MicSettings()
        settings.noiseGate = false
        let pipeline = try StreamPipeline(settings: settings) { _, _ in }
        try pipeline.attach(host: "127.0.0.1", mediaPort: port, codec: .pcm16)
        let frame = (0 ..< 960).map { Int16(truncatingIfNeeded: $0 * 7) }
        pipeline.ingest(frame)
        let datagram = try await receiver.collect(count: 1)[0]
        #expect(datagram.count == MediaFrameBuilder.headerLength + 1920)
        #expect(datagram[10] == MediaCodec.pcm16.rawValue)
        let sample5 = Int16(bitPattern: UInt16(datagram[11 + 10]) | UInt16(datagram[11 + 11]) << 8)
        #expect(sample5 == 35)
        let encoder = try OpusEncoder(bitRate: 32_000)
        #expect(StreamPipeline.encode([Int16](repeating: 0, count: 2000), codec: .pcm16, encoder: encoder) == nil)
        #expect(StreamPipeline.encode(frame, codec: .opus, encoder: encoder) != nil)
        pipeline.stop()
    }
}
