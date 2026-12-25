import Foundation

/// Everything the user can tune. Persisted as JSON in `UserDefaults`.
struct MicSettings: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        /// Speech: Apple voice processing, noise gate, optional AGC, 32 kbps.
        case voice
        /// Instruments/singing: raw capture, no gate/AGC, 96 kbps.
        case music
        var id: String { rawValue }
        var title: String { self == .voice ? "Voice" : "Music" }
        var defaultBitRate: Int { self == .voice ? 32_000 : 96_000 }
    }

    /// Ports the current WO Mic Windows client (2025) uses. Older/third-party
    /// clients used 1488 and 49152; both are editable in Settings.
    var controlPort: UInt16 = 8125
    var mediaPort: UInt16 = 60000
    var mode: Mode = .voice
    var bitRate: Int = 32_000
    var gainDecibels: Float = 0
    var noiseGate = true
    var gateThresholdDecibels: Float = -45
    var autoGain = false
    /// 20 ms is the WO Mic default; 10 ms halves latency at a little more bandwidth.
    var frameMs: Int = 20
    var preferredInputUID: String?
    var pushToTalk = false
    var monitoring = false
    var backupRecording = false
    var keepAwake = true
    var startOnLaunch = false

    static let bitRates = [16_000, 24_000, 32_000, 48_000, 64_000, 96_000, 128_000]
    static let gainRange: ClosedRange<Float> = -12 ... 24
    static let gateRange: ClosedRange<Float> = -70 ... -20
    static let frameOptions = [10, 20]

    /// Voice processing (echo cancel/noise suppression) only makes sense for speech.
    var voiceProcessing: Bool { mode == .voice }

    /// Switching mode picks that mode's bit rate unless the user changed it already.
    mutating func select(mode newMode: Mode) {
        if bitRate == mode.defaultBitRate { bitRate = newMode.defaultBitRate }
        mode = newMode
    }
}

/// Loads and saves `MicSettings`; injectable defaults for tests.
final class SettingsStore: ObservableObject {
    static let key = "remotemic.settings.v3"

    @Published var settings: MicSettings {
        didSet { save() }
    }
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = Self.load(from: defaults)
    }

    static func load(from defaults: UserDefaults) -> MicSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(MicSettings.self, from: data) else { return MicSettings() }
        return decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
    }
}
