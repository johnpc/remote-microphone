import Foundation
import UserNotifications

/// Dead-man's switch: while streaming, keep a local notification scheduled a
/// little into the future and push it back on every heartbeat. If iOS kills
/// the app, nothing pushes it back and the user learns the stream died.
final class StreamWatchdog {
    static let identifier = "remotemic.stream-died"
    /// Seconds of silence from the app before the notification fires.
    static let grace: TimeInterval = 45
    /// How often the app re-arms while alive.
    static let heartbeat: TimeInterval = 15

    private let center: UNUserNotificationCenter
    private var timer: Timer?

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func start(host: String) {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        arm(host: host)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Self.heartbeat, repeats: true) { [weak self] _ in self?.arm(host: host) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }

    private func arm(host: String) {
        center.add(Self.request(host: host, grace: Self.grace)) { _ in }
    }

    static func request(host: String, grace: TimeInterval) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Remote Mic stopped"
        content.body = "The stream to \(host) ended. Open Remote Mic to start again."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: grace, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }
}
