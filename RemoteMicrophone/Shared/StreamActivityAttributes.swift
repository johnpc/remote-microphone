import ActivityKit
import Foundation

/// Live Activity payload: fixed attributes + the state that changes while streaming.
struct StreamActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var host: String
        var startedAt: Date
        /// 0…1 meter level, quantised so updates stay cheap.
        var level: Double
        var muted: Bool
        var paused: Bool

        var title: String {
            if paused { return "Paused for call" }
            return muted ? "Muted · \(host)" : "Streaming to \(host)"
        }

        /// Rounds the level to coarse steps so trivial changes do not trigger updates.
        static func quantise(_ level: Float) -> Double {
            (Double(level) * 8).rounded() / 8
        }
    }

    var appName: String = "Remote Mic"
}
