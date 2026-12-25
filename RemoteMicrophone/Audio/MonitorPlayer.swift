import AVFoundation

/// Plays processed frames back on the phone so you hear what the PC hears.
///
/// Only sensible on headphones; `RoutePolicy.monitoringAllowed` keeps the
/// speaker from feeding back into the mic.
final class MonitorPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = OpusFormat.pcm
    private(set) var isRunning = false

    func start() throws {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        player.play()
        isRunning = true
    }

    func stop() {
        player.stop()
        engine.stop()
        engine.detach(player)
        isRunning = false
    }

    /// Queues one frame; drops it when the engine is not running.
    func play(_ samples: [Int16]) {
        guard isRunning, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            buffer.int16ChannelData![0].update(from: source.baseAddress!, count: samples.count)
        }
        player.scheduleBuffer(buffer)
    }
}

/// Pure routing decisions.
enum RoutePolicy {
    static let headphonePorts: Set<String> = [
        AVAudioSession.Port.headphones.rawValue, AVAudioSession.Port.bluetoothA2DP.rawValue,
        AVAudioSession.Port.bluetoothHFP.rawValue, AVAudioSession.Port.bluetoothLE.rawValue,
        AVAudioSession.Port.usbAudio.rawValue, AVAudioSession.Port.lineOut.rawValue,
    ]

    /// Monitoring is allowed only when every output is a headphone-like port.
    static func monitoringAllowed(outputPortTypes: [String]) -> Bool {
        !outputPortTypes.isEmpty && outputPortTypes.allSatisfy { headphonePorts.contains($0) }
    }

    static func currentOutputPortTypes() -> [String] {
        AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }
    }
}
