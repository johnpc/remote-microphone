import Foundation
import Network

/// Mic samples → gain → 20 ms frames → Opus → WO Mic datagrams → UDP.
///
/// Capture runs for as long as the app is "on" (that keeps iOS from suspending
/// us in the background and drives the level meter); datagrams only flow while
/// a PC client is attached. Runs off the main thread; reports ~10×/s.
final class StreamPipeline {
    typealias Progress = (Float, StreamStats) -> Void
    typealias PathHandler = (MediaSender.PathState) -> Void

    /// Called with the media path's state (main-thread delivery is the caller's job).
    var onPathState: PathHandler?

    private let encoder: OpusEncoder
    private let voiceProcessing: Bool
    private let progress: Progress
    private var capture: SampleSource?
    private let makeSource: SampleSourceFactory
    private var chunker = FrameChunker()
    private var framer = MediaFrameBuilder()
    private var stats = StreamStats()
    private var levelAccumulator: Float = 0
    private var framesSinceReport = 0
    private let lock = NSLock()
    private var sender: MediaSender?
    private var _muted = false
    private var _gainMultiplier: Float = 1

    init(settings: MicSettings, makeSource: @escaping SampleSourceFactory = { MicrophoneCapture(handler: $0) },
         progress: @escaping Progress) throws {
        self.makeSource = makeSource
        encoder = try OpusEncoder(bitRate: settings.bitRate)
        voiceProcessing = settings.voiceProcessing
        _gainMultiplier = Gain.multiplier(decibels: settings.gainDecibels)
        self.progress = progress
    }

    /// Silences outgoing audio without tearing down the connection.
    var muted: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _muted }
        set { lock.lock(); _muted = newValue; lock.unlock() }
    }

    var gainDecibels: Float {
        get { lock.lock(); defer { lock.unlock() }; return 20 * log10(_gainMultiplier) }
        set { lock.lock(); _gainMultiplier = Gain.multiplier(decibels: newValue); lock.unlock() }
    }

    func start() throws {
        let capture = makeSource { [weak self] samples in self?.ingest(samples) }
        if capture is MicrophoneCapture { try AudioSessionConfig.activate(voiceProcessing: voiceProcessing) }
        try capture.start()
        self.capture = capture
    }

    func stop() {
        capture?.stop()
        capture = nil
        detach()
    }

    /// Starts sending datagrams to a PC client.
    func attach(host: String, mediaPort: UInt16) throws {
        guard mediaPort > 0, let port = NWEndpoint.Port(rawValue: mediaPort) else { throw PipelineError.badPort }
        lock.lock(); defer { lock.unlock() }
        sender?.cancel()
        sender = MediaSender(host: NWEndpoint.Host(host), port: port) { [weak self] state in self?.onPathState?(state) }
        framer.reset()
        stats = StreamStats()
    }

    func detach() {
        lock.lock(); defer { lock.unlock() }
        sender?.cancel()
        sender = nil
    }

    /// Entry point for captured samples (internal so tests can feed synthetic audio).
    func ingest(_ samples: [Int16]) {
        lock.lock(); defer { lock.unlock() }
        let shaped = Gain.apply(samples, multiplier: _gainMultiplier, muted: _muted)
        for frame in chunker.append(shaped) {
            levelAccumulator = max(levelAccumulator, LevelMeter.level(frame))
            framesSinceReport += 1
            guard let sender, let packet = try? encoder.encode(frame), !packet.isEmpty,
                  packet.count <= MediaFrameBuilder.maxPayloadLength else { continue }
            sender.send(framer.next(payload: packet))
            stats.packetsSent += 1
            stats.bytesSent += packet.count
        }
        if framesSinceReport >= 5 {
            progress(levelAccumulator, stats)
            levelAccumulator = 0
            framesSinceReport = 0
        }
    }

    enum PipelineError: Error { case badPort }
}
