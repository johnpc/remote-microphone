import Foundation

/// Mutes audio below a threshold, with smooth attack/release so words are not clipped.
///
/// Decision is per frame (frame RMS vs threshold); the gain ramps per sample
/// with one-pole smoothing so opening/closing is click-free.
struct NoiseGate {
    var thresholdDecibels: Float
    var attackMs: Float
    var releaseMs: Float
    /// Keeps the gate open this long after the signal drops, bridging pauses between words.
    var holdMs: Float
    private var gain: Float = 0
    private var holdRemaining: Float = 0
    let sampleRate: Float

    init(thresholdDecibels: Float = -45, attackMs: Float = 5, releaseMs: Float = 150, holdMs: Float = 120,
         sampleRate: Float = Float(OpusFormat.sampleRate)) {
        self.thresholdDecibels = thresholdDecibels
        self.attackMs = attackMs
        self.releaseMs = releaseMs
        self.holdMs = holdMs
        self.sampleRate = sampleRate
    }

    /// Current gain (0 closed … 1 open), for the UI.
    var isOpen: Bool { gain > 0.5 }

    mutating func process(_ samples: [Int16]) -> [Int16] {
        let level = LevelMeter.decibels(rms: LevelMeter.rms(samples))
        let frameMs = Float(samples.count) / sampleRate * 1000
        let target: Float
        if level >= thresholdDecibels {
            target = 1
            holdRemaining = holdMs
        } else if holdRemaining > 0 {
            target = 1
            holdRemaining -= frameMs
        } else {
            target = 0
        }
        let timeMs = target > gain ? attackMs : releaseMs
        let coefficient = Self.coefficient(timeMs: timeMs, sampleRate: sampleRate)
        var out = [Int16](repeating: 0, count: samples.count)
        for (index, sample) in samples.enumerated() {
            gain += coefficient * (target - gain)
            out[index] = Int16(Float(sample) * gain)
        }
        if abs(target - gain) < 0.001 { gain = target }
        return out
    }

    /// One-pole smoothing coefficient reaching ~95% of the target in `timeMs`.
    static func coefficient(timeMs: Float, sampleRate: Float) -> Float {
        guard timeMs > 0 else { return 1 }
        return min(1, 3 / (timeMs / 1000 * sampleRate))
    }
}
