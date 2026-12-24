import Foundation

/// The one lifecycle the UI renders. Derived flags live here, not in views.
enum MicPhase: Equatable {
    case idle
    case listening(port: UInt16)
    case clientConnected(host: String)
    case streaming(host: String, mediaPort: UInt16)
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

    var title: String {
        switch self {
        case .idle: return "Off"
        case .listening(let port): return "Waiting for PC on port \(port)"
        case .clientConnected(let host): return "PC \(host) connected"
        case .streaming(let host, _): return "Streaming to \(host)"
        case .error(let message): return message
        }
    }
}

/// Pure transitions from server events; `MicStore` only performs effects.
enum MicPhaseLogic {
    static func next(_ phase: MicPhase, event: ControlServerEvent, controlPort: UInt16) -> MicPhase {
        switch event {
        case .listening(let port): return .listening(port: port)
        case .failed(let message): return .error(message)
        case .clientConnected(let host): return .clientConnected(host: host)
        case .streamingStarted(let host, let mediaPort): return .streaming(host: host, mediaPort: mediaPort)
        case .streamingStopped:
            if case .streaming(let host, _) = phase { return .clientConnected(host: host) }
            return phase
        case .clientDisconnected:
            switch phase {
            case .clientConnected, .streaming: return .listening(port: controlPort)
            default: return phase
            }
        }
    }
}

struct StreamStats: Equatable {
    var packetsSent = 0
    var bytesSent = 0
    var seconds: Double { Double(packetsSent) * 0.02 }
}
