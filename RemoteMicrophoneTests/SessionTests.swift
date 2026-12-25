import Foundation
import Testing
import UserNotifications
@testable import RemoteMicrophone

struct SessionTests {
    @Test func sessionLogTracksHostAndDuration() {
        var log = SessionLog()
        #expect(log.summary() == nil)
        let t0 = Date(timeIntervalSince1970: 1000)
        log.connected(host: "10.0.0.241", at: t0)
        #expect(log.isConnected)
        #expect(log.summary(now: t0.addingTimeInterval(65)) == "10.0.0.241 · 01:05")
        log.disconnected(at: t0.addingTimeInterval(3725))
        #expect(!log.isConnected)
        #expect(log.summary(now: t0.addingTimeInterval(9999)) == "Last PC 10.0.0.241 · 1:02:05")
        #expect(SessionLog.clock(59) == "00:59")
    }

    @Test func pushToTalkMuting() {
        #expect(PushToTalkLogic.muted(pushToTalk: true, holding: false, manualMute: false))
        #expect(!PushToTalkLogic.muted(pushToTalk: true, holding: true, manualMute: true))
        #expect(PushToTalkLogic.muted(pushToTalk: false, holding: true, manualMute: true))
        #expect(!PushToTalkLogic.muted(pushToTalk: false, holding: false, manualMute: false))
    }

    @Test func pairingCode() {
        let payload = PairingCode.payload(address: "10.0.0.105", controlPort: 8125, mediaPort: 60000)
        #expect(payload == "remotemic://10.0.0.105:8125?media=60000")
        let image = PairingCode.image(for: payload, scale: 4)
        #expect(image != nil && (image?.size.width ?? 0) > 50)
    }

    @Test func watchdogRequest() {
        let request = StreamWatchdog.request(host: "pc", grace: 45)
        #expect(request.identifier == StreamWatchdog.identifier)
        #expect(request.content.body.contains("pc"))
        #expect((request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval == 45)
        #expect(StreamWatchdog.grace > StreamWatchdog.heartbeat * 2)
    }

    @Test func bonjourServiceType() {
        #expect(ControlServer.serviceType == "_remotemic._tcp")
    }
}
