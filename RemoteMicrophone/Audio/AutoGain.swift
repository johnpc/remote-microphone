import Foundation

/// Slow automatic gain control: nudges speech toward a target level.
///
/// Measures frame RMS, computes the gain that would hit the target, and
/// slides the applied gain toward it (fast when too loud, slow when too
/// quiet). Frames under the noise floor leave the gain alone so silence
/// is not pumped up.
struct AutoGain {
    var targetDecibels: Float
    var maxGainDecibels: Float
    var noiseFloorDecibels: Float
    private(set) var gainDecibels: Float = 0

    init(targetDecibels: Float = -18, maxGainDecibels: Float = 24, noiseFloorDecibels: Float = -55) {
        self.targetDecibels = targetDecibels
        self.maxGainDecibels = maxGainDecibels
        self.noiseFloorDecibels = noiseFloorDecibels
    }

    mutating func process(_ samples: [Int16]) -> [Int16] {
        let level = LevelMeter.decibels(rms: LevelMeter.rms(samples))
        if level > noiseFloorDecibels {
            let wanted = min(maxGainDecibels, max(-maxGainDecibels, targetDecibels - level))
            // Too loud: react within a few frames. Too quiet: ease in over ~1 s.
            let rate: Float = wanted < gainDecibels ? 0.5 : 0.05
            gainDecibels += rate * (wanted - gainDecibels)
        }
        return Gain.apply(samples, multiplier: Gain.multiplier(decibels: gainDecibels), muted: false)
    }

    mutating func reset() { gainDecibels = 0 }
}
