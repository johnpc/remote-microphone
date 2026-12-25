import AVFoundation
import Combine
import Foundation
import UIKit

/// Owns the whole pipeline: control server → mic capture → processing → Opus → UDP.
@MainActor
final class MicStore: ObservableObject {
    /// The live store, for Siri/Shortcuts intents.
    static weak var shared: MicStore?
    @Published private(set) var phase: MicPhase = .idle
    @Published private(set) var meter = FrameReport(level: 0, clipped: false, gateOpen: true)
    @Published private(set) var stats = StreamStats()
    @Published private(set) var receiverStats: ReceiverStats?
    @Published private(set) var isEncrypted = false
    @Published private(set) var localAddress: String?
    @Published private(set) var inputs: [AudioInput] = []
    @Published private(set) var liveInput: AudioInput?
    /// Monitoring was requested but the output is a speaker (would feed back).
    @Published private(set) var monitoringBlocked = false
    @Published var isMuted = false {
        didSet { pushProcessing() }
    }
    /// Push-to-talk button state; only matters when `settings.pushToTalk` is on.
    @Published var isHolding = false {
        didSet { pushProcessing() }
    }
    @Published private(set) var session = SessionLog()

    let settingsStore: SettingsStore
    private let makeSource: SampleSourceFactory
    private var server: ControlServer?
    private var pipeline: StreamPipeline?
    private var subscriptions = Set<AnyCancellable>()
    private let watchdog = StreamWatchdog()
    private let liveActivity = LiveActivityController()
    private let watch = WatchBridge()

    init(settingsStore: SettingsStore, makeSource: @escaping SampleSourceFactory = { MicrophoneCapture(handler: $0) }) {
        self.settingsStore = settingsStore
        self.makeSource = makeSource
        Self.shared = self
        watch.onCommand = { [weak self] command in self?.apply(command) }
        $phase.combineLatest($meter, $isMuted, $isHolding)
            .sink { [weak self] _ in self?.pushWatchState() }
            .store(in: &subscriptions)
        refreshAddress()
        refreshInputs()
        settingsStore.$settings
            .dropFirst()
            .sink { [weak self] settings in
                self?.pushProcessing(settings)
                AudioInputs.select(uid: settings.preferredInputUID)
                self?.applyMonitoring(settings)
                self?.pipeline?.setBackupRecording(settings.backupRecording, host: self?.phase.host)
            }
            .store(in: &subscriptions)
        observeAudioSession()
    }

    var settings: MicSettings { settingsStore.settings }

    func toggle() {
        phase.isActive ? stop() : start()
    }

    func start() {
        Task {
            guard await AudioSessionConfig.requestPermission() else {
                phase = .error("Microphone access denied. Enable it in Settings."); return
            }
            startPipeline()
            if pipeline != nil { startServer() }
        }
    }

    func stop() {
        watchdog.stop()
        liveActivity.end()
        session.disconnected()
        pipeline?.stop()
        pipeline = nil
        server?.stop()
        server = nil
        AudioSessionConfig.deactivate()
        UIApplication.shared.isIdleTimerDisabled = false
        phase = .idle
        meter = FrameReport(level: 0, clipped: false, gateOpen: true)
    }

    func refreshAddress() {
        localAddress = NetworkAddress.wifiIPv4()
    }

    func refreshInputs() {
        inputs = AudioInputs.available()
        liveInput = AudioInputs.resolve(preferred: settings.preferredInputUID, available: inputs, current: AudioInputs.current())
        applyMonitoring(settings)
    }

    /// Turns headphone monitoring on only when the current output cannot feed back.
    private func applyMonitoring(_ settings: MicSettings) {
        let allowed = RoutePolicy.monitoringAllowed(outputPortTypes: RoutePolicy.currentOutputPortTypes())
        monitoringBlocked = settings.monitoring && !allowed
        pipeline?.setMonitoring(settings.monitoring && allowed)
    }

    /// Watch commands map onto the same actions the phone UI uses.
    func apply(_ command: WatchMessage.Command) {
        switch command {
        case .start: start()
        case .stop: stop()
        case .toggleMute: isMuted.toggle()
        case .holdStart: isHolding = true
        case .holdEnd: isHolding = false
        }
    }

    private func pushWatchState() {
        watch.send(WatchMessage.State(active: phase.isActive, connected: phase.host != nil, title: phase.title,
                                      level: meter.level, muted: effectiveMute, pushToTalk: settings.pushToTalk))
    }

    private var isPausedPhase: Bool { if case .paused = phase { return true } else { return false } }

    /// Effective mute: push-to-talk (hold to speak) or the manual button.
    var effectiveMute: Bool {
        PushToTalkLogic.muted(pushToTalk: settings.pushToTalk, holding: isHolding, manualMute: isMuted)
    }

    private func pushProcessing(_ settings: MicSettings? = nil) {
        let settings = settings ?? self.settings
        let muted = PushToTalkLogic.muted(pushToTalk: settings.pushToTalk, holding: isHolding, manualMute: isMuted)
        pipeline?.processing = ProcessingSettings(settings, muted: muted)
    }

    private func startPipeline() {
        do {
            let pipeline = try StreamPipeline(settings: settings, makeSource: makeSource) { [weak self] report, stats in
                Task { @MainActor in
                    guard let self else { return }
                    self.meter = report
                    self.stats = stats
                    self.liveActivity.update(level: report.level, muted: self.effectiveMute, paused: self.isPausedPhase)
                }
            }
            pipeline.processing = ProcessingSettings(settings, muted: effectiveMute)
            pipeline.onPathState = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    self.phase = MicPhaseLogic.next(self.phase, path: state)
                }
            }
            AudioInputs.select(uid: settings.preferredInputUID)
            try pipeline.start()
            self.pipeline = pipeline
            refreshInputs()
            applyMonitoring(settings)
        } catch {
            phase = .error("Could not start microphone: \(error.localizedDescription)")
        }
    }

    private func startServer() {
        let settings = settings
        let server = ControlServer(defaultMediaPort: settings.mediaPort) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        self.server = server
        server.start(port: settings.controlPort)
        UIApplication.shared.isIdleTimerDisabled = settings.keepAwake
        stats = StreamStats()
    }

    private func handle(_ event: ControlServerEvent) {
        phase = MicPhaseLogic.next(phase, event: event, controlPort: settings.controlPort)
        switch event {
        case .receiverStats(let stats):
            receiverStats = stats
        case .streamingStarted(let host, let mediaPort, let codec, let cipher, let overTCP):
            receiverStats = nil
            isEncrypted = cipher != nil
            if overTCP, let transport = server?.tcpMediaTransport {
                pipeline?.attach(transport: transport, codec: codec, cipher: cipher)
            } else {
                do { try pipeline?.attach(host: host, mediaPort: mediaPort, codec: codec, cipher: cipher) } catch {
                    phase = .error("Bad media port \(mediaPort)")
                }
            }
            session.connected(host: host)
            watchdog.start(host: host)
            pipeline?.setBackupRecording(settings.backupRecording, host: host)
            liveActivity.start(host: host)
        case .streamingStopped, .clientDisconnected:
            pipeline?.detach()
            session.disconnected()
            watchdog.stop()
            liveActivity.end()
        case .failed:
            stop()
            phase = MicPhaseLogic.next(.idle, event: event, controlPort: settings.controlPort)
        default:
            break
        }
    }

    // MARK: - Interruptions and route changes

    private func observeAudioSession() {
        let center = NotificationCenter.default
        center.publisher(for: AVAudioSession.interruptionNotification)
            .sink { [weak self] note in self?.interruption(note) }
            .store(in: &subscriptions)
        center.publisher(for: AVAudioSession.routeChangeNotification)
            .sink { [weak self] note in self?.routeChanged(note) }
            .store(in: &subscriptions)
    }

    private func interruption(_ note: Notification) {
        guard let pipeline, let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            pipeline.pauseCapture()
            phase = MicPhaseLogic.paused(phase)
        case .ended:
            try? pipeline.resumeCapture()
            phase = MicPhaseLogic.resumed(phase, controlPort: settings.controlPort, attached: true)
            refreshInputs()
        @unknown default:
            break
        }
    }

    private func routeChanged(_ note: Notification) {
        refreshInputs()
        guard let pipeline, pipeline.isCapturing,
              let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
              [.newDeviceAvailable, .oldDeviceUnavailable, .override].contains(reason) else { return }
        // The input format may have changed (e.g. AirPods HFP at 16 kHz); restart the tap, keep the PC link.
        try? pipeline.resumeCapture()
        refreshInputs()
    }
}
