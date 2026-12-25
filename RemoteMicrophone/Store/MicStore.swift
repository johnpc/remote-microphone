import Combine
import Foundation
import UIKit

/// Owns the whole pipeline: control server → mic capture → Opus → UDP.
@MainActor
final class MicStore: ObservableObject {
    @Published private(set) var phase: MicPhase = .idle
    @Published private(set) var level: Float = 0
    @Published private(set) var stats = StreamStats()
    @Published private(set) var localAddress: String?
    @Published var isMuted = false {
        didSet { pipeline?.muted = isMuted }
    }

    let settingsStore: SettingsStore
    private let makeSource: SampleSourceFactory
    private var server: ControlServer?
    private var pipeline: StreamPipeline?
    private var subscriptions = Set<AnyCancellable>()

    init(settingsStore: SettingsStore, makeSource: @escaping SampleSourceFactory = { MicrophoneCapture(handler: $0) }) {
        self.settingsStore = settingsStore
        self.makeSource = makeSource
        refreshAddress()
        settingsStore.$settings
            .map(\.gainDecibels)
            .removeDuplicates()
            .sink { [weak self] gain in self?.pipeline?.gainDecibels = gain }
            .store(in: &subscriptions)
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
        pipeline?.stop()
        pipeline = nil
        server?.stop()
        server = nil
        AudioSessionConfig.deactivate()
        UIApplication.shared.isIdleTimerDisabled = false
        phase = .idle
        level = 0
    }

    func refreshAddress() {
        localAddress = NetworkAddress.wifiIPv4()
    }

    private func startPipeline() {
        do {
            let pipeline = try StreamPipeline(settings: settings, makeSource: makeSource) { [weak self] level, stats in
                Task { @MainActor in
                    self?.level = level
                    self?.stats = stats
                }
            }
            pipeline.muted = isMuted
            pipeline.onPathState = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    self.phase = MicPhaseLogic.next(self.phase, path: state)
                }
            }
            try pipeline.start()
            self.pipeline = pipeline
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
        case .streamingStarted(let host, let mediaPort):
            do { try pipeline?.attach(host: host, mediaPort: mediaPort) } catch {
                phase = .error("Bad media port \(mediaPort)")
            }
        case .streamingStopped, .clientDisconnected:
            pipeline?.detach()
        case .failed:
            stop()
            phase = MicPhaseLogic.next(.idle, event: event, controlPort: settings.controlPort)
        default:
            break
        }
    }
}
