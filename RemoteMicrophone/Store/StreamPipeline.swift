import Foundation
import Network

/// Mic samples → gain → 20 ms frames → Opus → WO Mic datagrams → UDP.
///
/// Runs entirely off the main thread; reports level + stats about 10×/s.
final class StreamPipeline {
    typealias Progress = (Float, StreamStats) -> Void

    private let encoder: OpusEncoder
    private let sender: MediaSender
    private let settings: MicSettings
    private let progress: Progress
    private var capture: MicrophoneCapture?
    private var chunker = FrameChunker()
    private var framer = MediaFrameBuilder()
    private var stats = StreamStats()
    private var levelAccumulator: Float = 0
    private var framesSinceReport = 0
    private let lock = NSLock()
    private var _muted = false

    /// Silences outgoing audio without tearing down the connection.
    var muted: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _muted }
        set { lock.lock(); _muted = newValue; lock.unlock() }
    }

    init(host: String, mediaPort: UInt16, settings: MicSettings, progress: @escaping Progress) throws {
        guard let port = NWEndpoint.Port(rawValue: mediaPort) else { throw PipelineError.badPort }
        encoder = try OpusEncoder(bitRate: settings.bitRate)
        sender = MediaSender(host: NWEndpoint.Host(host), port: port)
        self.settings = settings
        self.progress = progress
    }

    func start() throws {
        try AudioSessionConfig.activate(voiceProcessing: settings.voiceProcessing)
        let capture = MicrophoneCapture { [weak self] samples in self?.consume(samples) }
        try capture.start()
        self.capture = capture
    }

    func stop() {
        capture?.stop()
        capture = nil
        sender.cancel()
    }

    private func consume(_ samples: [Int16]) {
        lock.lock(); defer { lock.unlock() }
        let multiplier = Gain.multiplier(decibels: settings.gainDecibels)
        let shaped = Gain.apply(samples, multiplier: multiplier, muted: _muted)
        for frame in chunker.append(shaped) {
            guard let packet = try? encoder.encode(frame), !packet.isEmpty,
                  packet.count <= MediaFrameBuilder.maxPayloadLength else { continue }
            sender.send(framer.next(payload: packet))
            stats.packetsSent += 1
            stats.bytesSent += packet.count
            levelAccumulator = max(levelAccumulator, LevelMeter.level(frame))
            framesSinceReport += 1
        }
        if framesSinceReport >= 5 {
            progress(levelAccumulator, stats)
            levelAccumulator = 0
            framesSinceReport = 0
        }
    }

    enum PipelineError: Error { case badPort }
}
