import Foundation

/// Pure helpers turning PCM frames into a 0...1 meter value.
enum LevelMeter {
    /// Quietest level the meter still shows; anything below reads as 0.
    static let floorDecibels: Float = -60

    static func rms(_ samples: [Int16]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(Float(0)) { acc, sample in
            let normalized = Float(sample) / Float(Int16.max)
            return acc + normalized * normalized
        }
        return (sum / Float(samples.count)).squareRoot()
    }

    static func decibels(rms: Float) -> Float {
        guard rms > 0 else { return floorDecibels }
        return max(floorDecibels, 20 * log10(rms))
    }

    /// Maps dBFS onto 0...1 for a bar meter.
    static func normalized(decibels: Float) -> Float {
        let clamped = min(0, max(floorDecibels, decibels))
        return (clamped - floorDecibels) / -floorDecibels
    }

    static func level(_ samples: [Int16]) -> Float {
        normalized(decibels: decibels(rms: rms(samples)))
    }
}
