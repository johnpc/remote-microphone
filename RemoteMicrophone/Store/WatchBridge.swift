import Foundation
import WatchConnectivity

/// iPhone side of the Watch companion: pushes state, applies commands.
@MainActor
final class WatchBridge: NSObject, WCSessionDelegate {
    private let session: WCSession?
    private var lastSent: WatchMessage.State?
    private var lastLevelSend = Date.distantPast
    var onCommand: ((WatchMessage.Command) -> Void)?

    override init() {
        session = WCSession.isSupported() ? WCSession.default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    /// Sends state; level-only changes are rate-limited to ~4/s and skipped when the watch is unreachable.
    func send(_ state: WatchMessage.State) {
        guard let session, session.activationState == .activated else { return }
        let onlyLevelChanged = lastSent.map { Self.sameExceptLevel($0, state) } ?? false
        if onlyLevelChanged {
            guard session.isReachable, Date().timeIntervalSince(lastLevelSend) >= 0.25 else { return }
            lastLevelSend = Date()
            session.sendMessage(WatchMessage.encode(state), replyHandler: nil, errorHandler: nil)
        } else {
            try? session.updateApplicationContext(WatchMessage.encode(state))
            if session.isReachable { session.sendMessage(WatchMessage.encode(state), replyHandler: nil, errorHandler: nil) }
        }
        lastSent = state
    }

    nonisolated static func sameExceptLevel(_ a: WatchMessage.State, _ b: WatchMessage.State) -> Bool {
        var copy = a
        copy.level = b.level
        return copy == b
    }

    // MARK: WCSessionDelegate
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let command = WatchMessage.decodeCommand(message) else { return }
        Task { @MainActor in self.onCommand?(command) }
    }
}
