import ActivityKit
import Foundation
import WidgetKit

/// Starts, throttles updates to, and ends the streaming Live Activity.
@MainActor
final class LiveActivityController {
    private var activity: Activity<StreamActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var lastState: StreamActivityAttributes.ContentState?
    nonisolated static let minimumInterval: TimeInterval = 3

    func start(host: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        end()
        let state = StreamActivityAttributes.ContentState(host: host, startedAt: Date(), level: 0, muted: false, paused: false)
        activity = try? Activity.request(attributes: StreamActivityAttributes(), content: .init(state: state, staleDate: nil))
        lastState = state
        lastUpdate = Date()
    }

    /// Pure decision: should this state be pushed now?
    nonisolated static func shouldUpdate(previous: StreamActivityAttributes.ContentState?, next: StreamActivityAttributes.ContentState,
                             lastUpdate: Date, now: Date) -> Bool {
        guard let previous else { return true }
        if previous.muted != next.muted || previous.paused != next.paused || previous.host != next.host { return true }
        return previous.level != next.level && now.timeIntervalSince(lastUpdate) >= minimumInterval
    }

    func update(level: Float, muted: Bool, paused: Bool) {
        guard let activity, var state = lastState else { return }
        state.level = StreamActivityAttributes.ContentState.quantise(level)
        state.muted = muted
        state.paused = paused
        guard Self.shouldUpdate(previous: lastState, next: state, lastUpdate: lastUpdate, now: Date()) else { return }
        lastState = state
        lastUpdate = Date()
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    func end() {
        guard let activity else { return }
        let final = lastState
        self.activity = nil
        lastState = nil
        Task { await activity.end(final.map { .init(state: $0, staleDate: nil) }, dismissalPolicy: .immediate) }
    }
}
