import Foundation

/// Everything the user can tune. Persisted as JSON in `UserDefaults`.
struct MicSettings: Codable, Equatable {
    /// Ports the current WO Mic Windows client (2025) uses. Older/third-party
    /// clients used 1488 and 49152; both are editable in Settings.
    var controlPort: UInt16 = 8125
    var mediaPort: UInt16 = 60000
    var bitRate: Int = 32_000
    var gainDecibels: Float = 0
    var voiceProcessing = true
    var keepAwake = true
    var startOnLaunch = false

    static let bitRates = [16_000, 24_000, 32_000, 48_000, 64_000, 96_000, 128_000]
    static let gainRange: ClosedRange<Float> = -12 ... 24
}

/// Loads and saves `MicSettings`; injectable defaults for tests.
final class SettingsStore: ObservableObject {
    static let key = "remotemic.settings.v2"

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
