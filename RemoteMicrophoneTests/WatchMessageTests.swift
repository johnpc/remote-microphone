import Foundation
import Testing
@testable import RemoteMicrophone

struct WatchMessageTests {
    @Test func stateRoundTrip() {
        let state = WatchMessage.State(active: true, connected: true, title: "Streaming to pc", level: 0.42, muted: false, pushToTalk: true)
        let decoded = WatchMessage.decodeState(WatchMessage.encode(state))
        #expect(decoded == state)
        #expect(WatchMessage.decodeState([:]) == nil)
        #expect(WatchMessage.State.off.title == "Off" && !WatchMessage.State.off.active)
    }

    @Test func commandRoundTrip() {
        for command in WatchMessage.Command.allCases {
            #expect(WatchMessage.decodeCommand(WatchMessage.encode(command)) == command)
        }
        #expect(WatchMessage.decodeCommand(["command": "dance"]) == nil)
    }

    @Test func levelOnlyChangesAreDetected() {
        let a = WatchMessage.State(active: true, connected: true, title: "x", level: 0.1, muted: false, pushToTalk: false)
        var b = a; b.level = 0.9
        #expect(WatchBridge.sameExceptLevel(a, b))
        var c = b; c.muted = true
        #expect(!WatchBridge.sameExceptLevel(a, c))
    }
}
