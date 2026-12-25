import Foundation
import Network

/// Mic samples → processing → frames → Opus → WO Mic datagrams → UDP.
///
/// Capture runs for as long as the app is "on" (that keeps iOS from suspending
/// us in the background and drives the level meter); datagrams only flow while
/// a PC client is attached. Runs off the main thread; reports ~10×/s.
final class StreamPipeline {
    typealias Progress = (FrameReport, StreamStats) -> Void
    typealias PathHandler = (MediaSender.PathState) -> Void

    /// Called with the media path's state (main-thread delivery is the caller's job).
    var onPathState: PathHandler?

    private let encoder: OpusEncoder
    private let voiceProcessing: Bool
    private let wantsPlayback: Bool
    private let progress: Progress
    private var capture: SampleSource?
    private let makeSource: SampleSourceFactory
    private var chunker: FrameChunker
    private var framer: MediaFrameBuilder
    private var stats = StreamStats()
    private var report = FrameReport(level: 0, clipped: false, gateOpen: false)
    private var framesSinceReport = 0
    private let lock = NSLock()
    private var sender: MediaTransport?
    private var codec: MediaCodec = .opus
    private var cipher: FrameCipher?
    private var processor: AudioProcessor
    private var monitor: MonitorPlayer?
    private var recorder: BackupRecorder?

    init(settings: MicSettings, makeSource: @escaping SampleSourceFactory = { MicrophoneCapture(handler: $0) },
         progress: @escaping Progress) throws {
        self.makeSource = makeSource
        let frameLength = OpusFormat.frameLength(forMilliseconds: settings.frameMs)
        encoder = try OpusEncoder(bitRate: settings.bitRate, frameLength: frameLength)
        chunker = FrameChunker(frameLength: frameLength)
        framer = MediaFrameBuilder(frameDurationMs: UInt32(settings.frameMs))
        voiceProcessing = settings.voiceProcessing
        wantsPlayback = settings.monitoring
        processor = AudioProcessor(settings: ProcessingSettings(settings))
        self.progress = progress
    }

    /// Live-tunable processing (gain, gate, AGC, mute); applies from the next frame.
    var processing: ProcessingSettings {
        get { lock.lock(); defer { lock.unlock() }; return processor.settings }
        set { lock.lock(); processor.settings = newValue; lock.unlock() }
    }

    func start() throws {
        let capture = makeSource { [weak self] samples in self?.ingest(samples) }
        if capture is MicrophoneCapture { try AudioSessionConfig.activate(voiceProcessing: voiceProcessing, playback: wantsPlayback) }
        try capture.start()
        self.capture = capture
    }

    func stop() {
        pauseCapture()
        detach()
        setMonitoring(false)
    }

    /// Headphone monitoring of the processed signal (caller checks the route).
    func setMonitoring(_ on: Bool) {
        lock.lock(); defer { lock.unlock() }
        if on, monitor == nil {
            let player = MonitorPlayer()
            if (try? player.start()) != nil { monitor = player }
        } else if !on {
            monitor?.stop()
            monitor = nil
        }
    }

    var isMonitoring: Bool { lock.lock(); defer { lock.unlock() }; return monitor != nil }

    /// Local WAV copy of what is sent while a PC is attached.
    func setBackupRecording(_ on: Bool, host: String?) {
        lock.lock(); defer { lock.unlock() }
        if on, recorder == nil, let host {
            let rec = BackupRecorder()
            if (try? rec.start(host: host)) != nil { recorder = rec }
        } else if !on {
            recorder?.stop()
            recorder = nil
        }
    }

    var backupURL: URL? { lock.lock(); defer { lock.unlock() }; return recorder?.url }

    /// Stops the microphone but keeps the PC link (phone call, route change).
    func pauseCapture() {
        capture?.stop()
        capture = nil
    }

    /// Restarts the microphone on the current route after a pause or route change.
    func resumeCapture() throws {
        pauseCapture()
        lock.lock(); chunker.reset(); lock.unlock()
        try start()
    }

    var isCapturing: Bool { capture != nil }

    /// Starts sending datagrams to a PC client, encoded as the client negotiated.
    func attach(host: String, mediaPort: UInt16, codec: MediaCodec = .opus, cipher: FrameCipher? = nil) throws {
        guard mediaPort > 0, let port = NWEndpoint.Port(rawValue: mediaPort) else { throw PipelineError.badPort }
        let udp = MediaSender(host: NWEndpoint.Host(host), port: port) { [weak self] state in self?.onPathState?(state) }
        attach(transport: udp, codec: codec, cipher: cipher)
    }

    /// Streams through any transport (UDP sender, or the control TCP stream for USB tunnels).
    func attach(transport: MediaTransport, codec: MediaCodec, cipher: FrameCipher?) {
        lock.lock(); defer { lock.unlock() }
        self.codec = codec
        self.cipher = cipher
        sender?.cancel()
        sender = transport
        framer.reset()
        stats = StreamStats(startedAt: Date())
        if transport is TCPMediaTransport { onPathState?(.ready) }
    }

    func detach() {
        lock.lock(); defer { lock.unlock() }
        sender?.cancel()
        sender = nil
        recorder?.stop()
        recorder = nil
    }

    /// Entry point for captured samples (internal so tests can feed synthetic audio).
    func ingest(_ samples: [Int16]) {
        lock.lock(); defer { lock.unlock() }
        for raw in chunker.append(samples) {
            let (frame, frameReport) = processor.process(raw)
            report.level = max(report.level, frameReport.level)
            report.clipped = report.clipped || frameReport.clipped
            report.gateOpen = frameReport.gateOpen
            if frameReport.clipped { stats.clips += 1 }
            framesSinceReport += 1
            monitor?.play(frame)
            guard let sender, let packet = Self.encode(frame, codec: codec, encoder: encoder) else { continue }
            if let cipher {
                guard let sealed = cipher.seal(packet, sequence: framer.sequence, timestamp: framer.timestamp) else { continue }
                sender.send(framer.next(payload: sealed, codec: codec, encrypted: true))
            } else {
                sender.send(framer.next(payload: packet, codec: codec))
            }
            recorder?.write(frame)
            stats.packetsSent += 1
            stats.bytesSent += packet.count
        }
        if framesSinceReport >= 100 / Int(framer.frameDurationMs) {
            progress(report, stats)
            report = FrameReport(level: 0, clipped: false, gateOpen: report.gateOpen)
            framesSinceReport = 0
        }
    }

    /// One frame → payload bytes for the negotiated codec, or nil if it cannot be sent.
    static func encode(_ frame: [Int16], codec: MediaCodec, encoder: OpusEncoder) -> Data? {
        switch codec {
        case .opus:
            guard let packet = try? encoder.encode(frame), !packet.isEmpty,
                  packet.count <= MediaFrameBuilder.maxPayloadLength else { return nil }
            return packet
        case .pcm16:
            guard frame.count * 2 <= MediaFrameBuilder.maxPCMPayloadLength else { return nil }
            return frame.withUnsafeBufferPointer { Data(buffer: $0) }  // little-endian on every Apple device
        }
    }

    enum PipelineError: Error { case badPort }
}
