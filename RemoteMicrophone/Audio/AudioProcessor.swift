import Foundation

/// What the processing chain does to each frame; derived from `MicSettings`.
struct ProcessingSettings: Equatable {
    var gainDecibels: Float = 0
    var gateEnabled = true
    var gateThresholdDecibels: Float = -45
    var autoGainEnabled = false
    var muted = false

    init() {}

    init(_ settings: MicSettings, muted: Bool = false) {
        gainDecibels = settings.gainDecibels
        gateEnabled = settings.mode == .voice && settings.noiseGate
        gateThresholdDecibels = settings.gateThresholdDecibels
        autoGainEnabled = settings.mode == .voice && settings.autoGain
        self.muted = muted
    }
}

/// Per-frame result for the meter.
struct FrameReport: Equatable {
    var level: Float
    var clipped: Bool
    var gateOpen: Bool
}

/// Gain → noise gate → AGC → clip detection, in that order.
struct AudioProcessor {
    static let clipThreshold: Int16 = 32_000

    var settings: ProcessingSettings {
        didSet {
            gate.thresholdDecibels = settings.gateThresholdDecibels
            if !settings.autoGainEnabled { agc.reset() }
        }
    }
    private var gate: NoiseGate
    private var agc = AutoGain()

    init(settings: ProcessingSettings = ProcessingSettings()) {
        self.settings = settings
        gate = NoiseGate(thresholdDecibels: settings.gateThresholdDecibels)
    }

    mutating func process(_ samples: [Int16]) -> (samples: [Int16], report: FrameReport) {
        if settings.muted {
            return ([Int16](repeating: 0, count: samples.count), FrameReport(level: 0, clipped: false, gateOpen: false))
        }
        var out = Gain.apply(samples, multiplier: Gain.multiplier(decibels: settings.gainDecibels), muted: false)
        let inputClipped = Self.isClipped(samples)
        if settings.gateEnabled { out = gate.process(out) }
        if settings.autoGainEnabled { out = agc.process(out) }
        let report = FrameReport(level: LevelMeter.level(out), clipped: inputClipped || Self.isClipped(out),
                                 gateOpen: settings.gateEnabled ? gate.isOpen : true)
        return (out, report)
    }

    static func isClipped(_ samples: [Int16]) -> Bool {
        samples.contains { $0 >= clipThreshold || $0 <= -clipThreshold }
    }
}
