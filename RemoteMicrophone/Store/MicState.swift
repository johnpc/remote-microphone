import Foundation

/// The one lifecycle the UI renders. Derived flags live here, not in views.
enum MicPhase: Equatable {
    case idle
    case listening(port: UInt16)
    case clientConnected(host: String)
    case streaming(host: String, mediaPort: UInt16)
    case blocked(host: String, reason: String)
    /// Capture is paused (phone call); the PC link, if any, is kept.
    case paused(host: String?, reason: String)
    case error(String)

    var isActive: Bool {
        switch self {
        case .idle, .error: return false
        default: return true
        }
    }

    var isStreaming: Bool {
        if case .streaming = self { return true }
        return false
    }

    /// The PC we are attached to, if any.
    var host: String? {
        switch self {
        case .clientConnected(let host), .streaming(let host, _), .blocked(let host, _): return host
        case .paused(let host, _): return host
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .idle: return "Off"
        case .listening(let port): return "Waiting for PC on port \(port)"
        case .clientConnected(let host): return "PC \(host) connected"
        case .streaming(let host, _): return "Streaming to \(host)"
        case .blocked(let host, let reason): return "Connected to \(host) but \(reason)"
        case .paused(_, let reason): return reason
        case .error(let message): return message
        }
    }
}

/// Pure transitions from server, path and audio-session events; `MicStore` only performs effects.
enum MicPhaseLogic {
    static let localNetworkHint = "iOS is blocking local network access. Allow Remote Mic under Settings → Privacy & Security → Local Network."
    static let callPause = "Paused for call"

    /// Folds the UDP path state into the phase while a client is attached.
    static func next(_ phase: MicPhase, path: MediaSender.PathState) -> MicPhase {
        switch (phase, path) {
        case (.streaming(let host, _), .localNetworkDenied), (.blocked(let host, _), .localNetworkDenied):
            return .blocked(host: host, reason: localNetworkHint)
        case (.streaming(let host, _), .failed(let message)), (.blocked(let host, _), .failed(let message)):
            return .blocked(host: host, reason: message)
        case (.blocked(let host, _), .ready):
            return .streaming(host: host, mediaPort: 0)
        default:
            return phase
        }
    }

    /// Audio-session interruption began (incoming call, Siri): remember where we were.
    static func paused(_ phase: MicPhase) -> MicPhase {
        guard phase.isActive else { return phase }
        if case .paused = phase { return phase }
        return .paused(host: phase.host, reason: callPause)
    }

    /// Interruption ended: back to streaming if a PC is still attached, else listening.
    static func resumed(_ phase: MicPhase, controlPort: UInt16, attached: Bool) -> MicPhase {
        guard case .paused(let host, _) = phase else { return phase }
        if let host, attached { return .streaming(host: host, mediaPort: 0) }
        if let host { return .clientConnected(host: host) }
        return .listening(port: controlPort)
    }

    static func next(_ phase: MicPhase, event: ControlServerEvent, controlPort: UInt16) -> MicPhase {
        switch event {
        case .listening(let port): return .listening(port: port)
        case .failed(let message): return .error(message)
        case .clientConnected(let host):
            if case .paused = phase { return .paused(host: host, reason: callPause) }
            return .clientConnected(host: host)
        case .receiverStats: return phase
        case .streamingStarted(let host, let mediaPort, _, _, _):
            if case .paused = phase { return .paused(host: host, reason: callPause) }
            return .streaming(host: host, mediaPort: mediaPort)
        case .streamingStopped:
            if let host = phase.host, !isPaused(phase) { return .clientConnected(host: host) }
            return phase
        case .clientDisconnected:
            switch phase {
            case .clientConnected, .streaming, .blocked: return .listening(port: controlPort)
            case .paused: return .paused(host: nil, reason: callPause)
            default: return phase
            }
        }
    }

    private static func isPaused(_ phase: MicPhase) -> Bool {
        if case .paused = phase { return true }
        return false
    }
}

struct StreamStats: Equatable {
    var startedAt: Date?
    var packetsSent = 0
    var bytesSent = 0
    var clips = 0

    /// Seconds of audio sent, derived from the packet count and frame size.
    func seconds(frameMs: Int = 20) -> Double { Double(packetsSent) * Double(frameMs) / 1000 }

    /// Average payload bit rate over the session, in kbps.
    func kilobitsPerSecond(frameMs: Int = 20) -> Double {
        let secs = seconds(frameMs: frameMs)
        return secs > 0 ? Double(bytesSent) * 8 / secs / 1000 : 0
    }

    var seconds: Double { seconds() }
}
