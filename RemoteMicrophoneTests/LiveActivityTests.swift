import Foundation
import Testing
@testable import RemoteMicrophone

struct LiveActivityTests {
    typealias State = StreamActivityAttributes.ContentState

    @Test func contentStateTitles() {
        let base = State(host: "10.0.0.241", startedAt: Date(), level: 0.5, muted: false, paused: false)
        #expect(base.title == "Streaming to 10.0.0.241")
        var muted = base; muted.muted = true
        #expect(muted.title == "Muted · 10.0.0.241")
        var paused = muted; paused.paused = true
        #expect(paused.title == "Paused for call")
        #expect(State.quantise(0.49) == 0.5 && State.quantise(0.05) == 0 && State.quantise(1) == 1)
    }

    @Test func updateThrottling() {
        let t0 = Date()
        let a = State(host: "pc", startedAt: t0, level: 0.25, muted: false, paused: false)
        var b = a; b.level = 0.5
        #expect(LiveActivityController.shouldUpdate(previous: nil, next: a, lastUpdate: .distantPast, now: t0))
        #expect(!LiveActivityController.shouldUpdate(previous: a, next: b, lastUpdate: t0, now: t0.addingTimeInterval(1)))
        #expect(LiveActivityController.shouldUpdate(previous: a, next: b, lastUpdate: t0, now: t0.addingTimeInterval(4)))
        var m = a; m.muted = true
        #expect(LiveActivityController.shouldUpdate(previous: a, next: m, lastUpdate: t0, now: t0))
        #expect(!LiveActivityController.shouldUpdate(previous: a, next: a, lastUpdate: t0, now: t0.addingTimeInterval(10)))
    }
}
