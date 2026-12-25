import Foundation
import Network
import Testing
@testable import RemoteMicrophone

struct StoreLogicTests {
    @Test func phaseFollowsServerEvents() {
        var phase = MicPhase.idle
        phase = MicPhaseLogic.next(phase, event: .listening(port: 1488), controlPort: 1488)
        #expect(phase == .listening(port: 1488))
        phase = MicPhaseLogic.next(phase, event: .clientConnected("10.0.0.5"), controlPort: 1488)
        #expect(phase == .clientConnected(host: "10.0.0.5"))
        phase = MicPhaseLogic.next(phase, event: .streamingStarted(host: "10.0.0.5", mediaPort: 49152, codec: .opus, cipher: nil, overTCP: false), controlPort: 1488)
        #expect(phase == .streaming(host: "10.0.0.5", mediaPort: 49152))
        #expect(phase.isStreaming)
        phase = MicPhaseLogic.next(phase, event: .streamingStopped, controlPort: 1488)
        #expect(phase == .clientConnected(host: "10.0.0.5"))
        phase = MicPhaseLogic.next(phase, event: .clientDisconnected, controlPort: 1488)
        #expect(phase == .listening(port: 1488))
        phase = MicPhaseLogic.next(phase, event: .clientDisconnected, controlPort: 1488)
        #expect(phase == .listening(port: 1488))
        phase = MicPhaseLogic.next(phase, event: .failed("boom"), controlPort: 1488)
        #expect(phase == .error("boom"))
        #expect(!phase.isActive)
        #expect(MicPhaseLogic.next(.idle, event: .streamingStopped, controlPort: 1) == .idle)
    }

    @Test func phaseTitles() {
        #expect(MicPhase.idle.title == "Off")
        #expect(MicPhase.listening(port: 1488).title.contains("1488"))
        #expect(MicPhase.clientConnected(host: "pc").title.contains("pc"))
        #expect(MicPhase.streaming(host: "pc", mediaPort: 1).title == "Streaming to pc")
        #expect(MicPhase.error("x").title == "x")
        #expect(MicPhase.listening(port: 1).isActive)
    }

    @Test func pauseAndResume() {
        let streaming = MicPhase.streaming(host: "pc", mediaPort: 60000)
        let paused = MicPhaseLogic.paused(streaming)
        #expect(paused == .paused(host: "pc", reason: MicPhaseLogic.callPause))
        #expect(paused.isActive && !paused.isStreaming && paused.title == "Paused for call")
        #expect(MicPhaseLogic.paused(paused) == paused)
        #expect(MicPhaseLogic.paused(.idle) == .idle)
        #expect(MicPhaseLogic.resumed(paused, controlPort: 8125, attached: true) == .streaming(host: "pc", mediaPort: 0))
        #expect(MicPhaseLogic.resumed(paused, controlPort: 8125, attached: false) == .clientConnected(host: "pc"))
        #expect(MicPhaseLogic.resumed(.paused(host: nil, reason: "x"), controlPort: 8125, attached: false) == .listening(port: 8125))
        #expect(MicPhaseLogic.resumed(streaming, controlPort: 8125, attached: true) == streaming)
        // Server events while paused keep the pause but track the host.
        #expect(MicPhaseLogic.next(paused, event: .clientDisconnected, controlPort: 8125) == .paused(host: nil, reason: MicPhaseLogic.callPause))
        #expect(MicPhaseLogic.next(.paused(host: nil, reason: "x"), event: .clientConnected("pc2"), controlPort: 8125) == .paused(host: "pc2", reason: MicPhaseLogic.callPause))
        #expect(MicPhaseLogic.next(.paused(host: nil, reason: "x"), event: .streamingStarted(host: "pc2", mediaPort: 1, codec: .opus, cipher: nil, overTCP: false), controlPort: 8125) == .paused(host: "pc2", reason: MicPhaseLogic.callPause))
        #expect(MicPhaseLogic.next(paused, event: .streamingStopped, controlPort: 8125) == paused)
        #expect(MicPhase.listening(port: 1).host == nil && streaming.host == "pc")
    }

    @Test func statsDuration() {
        var stats = StreamStats()
        stats.packetsSent = 150
        #expect(stats.seconds == 3)
        #expect(StatsRow.duration(65) == "01:05")
        #expect(StatsRow.kilobytes(2048) == "2 KB")
    }

    @Test func settingsPersistRoundTrip() {
        let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
        let store = SettingsStore(defaults: defaults)
        #expect(store.settings == MicSettings())
        #expect(MicSettings().controlPort == 8125 && MicSettings().mediaPort == 60000)
        store.settings.controlPort = 2000
        store.settings.gainDecibels = 6
        #expect(SettingsStore.load(from: defaults).controlPort == 2000)
        #expect(SettingsStore(defaults: defaults).settings.gainDecibels == 6)
    }

    @Test func settingsLogic() {
        #expect(SettingsLogic.port(from: " 1488 ") == 1488)
        #expect(SettingsLogic.port(from: "80") == nil)
        #expect(SettingsLogic.port(from: "70000") == nil)
        #expect(SettingsLogic.port(from: "abc") == nil)
        #expect(SettingsLogic.gainLabel(0) == "0 dB")
        #expect(SettingsLogic.gainLabel(6) == "+6 dB")
        #expect(SettingsLogic.gainLabel(-3) == "-3 dB")
    }

    @Test func addressPickingPrefersWifi() {
        let candidates = [("lo0", "127.0.0.1"), ("en2", "192.168.1.9"), ("en0", "10.0.0.50"), ("awdl0", "169.254.3.3")]
        #expect(NetworkAddress.pick(from: candidates) == "10.0.0.50")
        #expect(NetworkAddress.pick(from: [("lo0", "127.0.0.1"), ("en2", "192.168.1.9")]) == "192.168.1.9")
        #expect(NetworkAddress.pick(from: [("lo0", "127.0.0.1")]) == nil)
        #expect(NetworkAddress.wifiIPv4() != "127.0.0.1")
    }

    @Test func autostartDecision() {
        var settings = MicSettings()
        #expect(!LaunchOptions.shouldAutostart(settings: settings, arguments: ["app"]))
        #expect(LaunchOptions.shouldAutostart(settings: settings, arguments: ["app", "--autostart"]))
        settings.startOnLaunch = true
        #expect(LaunchOptions.shouldAutostart(settings: settings, arguments: ["app"]))
    }

    @Test func syntheticAudioFlag() {
        #expect(!LaunchOptions.useSyntheticAudio(arguments: ["app"]))
        #expect(LaunchOptions.showSettingsOnLaunch(arguments: ["app", "--show-settings"]))
        #expect(!LaunchOptions.showSettingsOnLaunch(arguments: ["app"]))
        #expect(LaunchOptions.useSyntheticAudio(arguments: ["app", "--synthetic-audio"]))
        let synthetic = LaunchOptions.sampleSourceFactory(arguments: ["app", "--synthetic-audio"])
        let real = LaunchOptions.sampleSourceFactory(arguments: ["app"])
        #expect(synthetic({ _ in }) is SyntheticToneSource)
        #expect(real({ _ in }) is MicrophoneCapture)
    }

    @Test func localNetworkDenialBlocksAndRecovers() {
        let streaming = MicPhase.streaming(host: "pc", mediaPort: 49152)
        let blocked = MicPhaseLogic.next(streaming, path: .localNetworkDenied)
        #expect(blocked == .blocked(host: "pc", reason: MicPhaseLogic.localNetworkHint))
        #expect(blocked.isActive && !blocked.isStreaming)
        #expect(blocked.title.contains("Local Network"))
        #expect(MicPhaseLogic.next(blocked, path: .ready) == .streaming(host: "pc", mediaPort: 0))
        #expect(MicPhaseLogic.next(streaming, path: .connecting) == streaming)
        #expect(MicPhaseLogic.next(.listening(port: 1), path: .localNetworkDenied) == .listening(port: 1))
        #expect(MicPhaseLogic.next(streaming, path: .failed("boom")) == .blocked(host: "pc", reason: "boom"))
        #expect(MicPhaseLogic.next(blocked, event: .clientDisconnected, controlPort: 1488) == .listening(port: 1488))
        #expect(MicPhaseLogic.next(blocked, event: .streamingStopped, controlPort: 1488) == .clientConnected(host: "pc"))
    }

    @Test func pathStateMapping() {
        #expect(MediaSender.pathState(for: .ready) == .ready)
        #expect(MediaSender.pathState(for: .setup) == .connecting)
        #expect(MediaSender.pathState(for: .waiting(.posix(.EPERM))) == .localNetworkDenied)
        #expect(MediaSender.pathState(for: .waiting(.posix(.ENETDOWN))) == .connecting)
        #expect(MediaSender.pathState(for: .failed(.posix(.ECONNREFUSED))) == .failed(NWError.posix(.ECONNREFUSED).localizedDescription))
    }
}
