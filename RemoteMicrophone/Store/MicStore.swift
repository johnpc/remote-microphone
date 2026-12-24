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
    private var server: ControlServer?
    private var pipeline: StreamPipeline?
    private var addressTimer: Timer?

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        refreshAddress()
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
            startServer()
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
            startPipeline(host: host, mediaPort: mediaPort)
        case .streamingStopped, .clientDisconnected, .failed:
            pipeline?.stop()
            pipeline = nil
            level = 0
        default:
            break
        }
    }

    private func startPipeline(host: String, mediaPort: UInt16) {
        pipeline?.stop()
        do {
            let pipeline = try StreamPipeline(host: host, mediaPort: mediaPort, settings: settings) { [weak self] level, stats in
                Task { @MainActor in
                    self?.level = level
                    self?.stats = stats
                }
            }
            pipeline.muted = isMuted
            try pipeline.start()
            self.pipeline = pipeline
        } catch {
            phase = .error("Could not start microphone: \(error.localizedDescription)")
        }
    }
}
