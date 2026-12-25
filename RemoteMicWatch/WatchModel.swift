import Foundation
import WatchConnectivity

/// Watch side: mirrors the phone's state and sends commands.
@MainActor
final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var state = WatchMessage.State.off
    @Published private(set) var reachable = false
    private let session = WCSession.default

    override init() {
        super.init()
        session.delegate = self
        session.activate()
        if let cached = WatchMessage.decodeState(session.receivedApplicationContext) { state = cached }
    }

    func send(_ command: WatchMessage.Command) {
        guard session.activationState == .activated else { return }
        session.sendMessage(WatchMessage.encode(command), replyHandler: nil, errorHandler: nil)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.reachable = session.isReachable }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.reachable = session.isReachable }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let state = WatchMessage.decodeState(message) else { return }
        Task { @MainActor in self.state = state }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let state = WatchMessage.decodeState(applicationContext) else { return }
        Task { @MainActor in self.state = state }
    }
}
