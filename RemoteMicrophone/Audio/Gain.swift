import Foundation

/// Pure sample math: input gain and mute.
enum Gain {
    /// Scales samples by `multiplier` with clipping, or silences them when muted.
    static func apply(_ samples: [Int16], multiplier: Float, muted: Bool) -> [Int16] {
        if muted { return [Int16](repeating: 0, count: samples.count) }
        if multiplier == 1 { return samples }
        return samples.map { sample in
            let scaled = Float(sample) * multiplier
            return Int16(max(Float(Int16.min), min(Float(Int16.max), scaled)))
        }
    }

    /// Converts a decibel offset (e.g. +6 dB) to a linear multiplier.
    static func multiplier(decibels: Float) -> Float {
        powf(10, decibels / 20)
    }
}
