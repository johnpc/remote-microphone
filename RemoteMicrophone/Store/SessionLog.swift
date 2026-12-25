import Foundation

/// Remembers the PC that last connected and how long the current/last session ran.
struct SessionLog: Codable, Equatable {
    var lastHost: String?
    var connectedAt: Date?
    var lastDuration: TimeInterval = 0

    mutating func connected(host: String, at now: Date = Date()) {
        lastHost = host
        connectedAt = now
    }

    mutating func disconnected(at now: Date = Date()) {
        if let connectedAt { lastDuration = now.timeIntervalSince(connectedAt) }
        connectedAt = nil
    }

    /// Live duration while connected, otherwise the last session's length.
    func duration(now: Date = Date()) -> TimeInterval {
        connectedAt.map { now.timeIntervalSince($0) } ?? lastDuration
    }

    var isConnected: Bool { connectedAt != nil }

    /// One-line summary for the main screen; nil when nothing ever connected.
    func summary(now: Date = Date()) -> String? {
        guard let lastHost else { return nil }
        let clock = Self.clock(duration(now: now))
        return isConnected ? "\(lastHost) · \(clock)" : "Last PC \(lastHost) · \(clock)"
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// Push-to-talk: when enabled, audio only flows while the button is held.
enum PushToTalkLogic {
    static func muted(pushToTalk: Bool, holding: Bool, manualMute: Bool) -> Bool {
        if pushToTalk { return !holding }
        return manualMute
    }
}
