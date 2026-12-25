import Foundation
import Testing
@testable import RemoteMicrophone

struct HandshakeReducerTests {
    let reducer = HandshakeReducer(defaultMediaPort: 49152)

    @Test func fullHandshakeStartsStreaming() {
        var phase = HandshakePhase.awaitingConnect
        var effects: [HandshakeEffect]

        (phase, effects) = reducer.reduce(phase, ControlMessage(.connect, payload: [4, 4, 6, 2, 0, 0]))
        #expect(phase == .connected)
        #expect(effects == [.reply(ControlMessage(.connect, payload: [0x00, 0x04]))])

        (phase, effects) = reducer.reduce(phase, ControlMessage(.configure, payload: [2, 2, 0, 0, 0xC3, 0x50]))
        #expect(phase == .configured(mediaPort: 50000))
        #expect(effects == [.reply(ControlMessage(.configure, payload: [0x00]))])

        (phase, effects) = reducer.reduce(phase, ControlMessage(.start))
        #expect(phase == .streaming(mediaPort: 50000))
        #expect(effects == [.reply(ControlMessage(.start, payload: [0x00])), .startStreaming(mediaPort: 50000, codec: .opus, cipher: nil, overTCP: false)])
    }

    @Test func remoteMicReceiverNegotiatesPCMAndGetsKeepAliveEchoes() {
        var phase = HandshakePhase.awaitingConnect
        var effects: [HandshakeEffect]
        (phase, effects) = reducer.reduce(phase, ControlMessage(.connectV2, payload: [1, MediaCodec.pcm16.rawValue]))
        let session = HandshakeSession(codec: .pcm16, isRemoteMic: true)
        #expect(phase == .connected(session))
        #expect(effects == [.reply(ControlMessage(.connectV2, payload: [0x00, 0x04, 0x01]))])
        (phase, _) = reducer.reduce(phase, ControlMessage(.configure, payload: [2, 2, 0, 0, 0xEA, 0x60]))
        (phase, effects) = reducer.reduce(phase, ControlMessage(.start))
        #expect(phase == .streaming(mediaPort: 60000, session: session))
        #expect(effects.contains(.startStreaming(mediaPort: 60000, codec: .pcm16, cipher: nil, overTCP: false)))
        (phase, effects) = reducer.reduce(phase, ControlMessage(.keepAlive))
        #expect(effects == [.reply(ControlMessage(.keepAlive))])
        #expect(HandshakeReducer.codec(in: Data([1, 9])) == .opus)
        #expect(HandshakeReducer.codec(in: Data()) == .opus)
        #expect(HandshakeReducer.codec(in: Data([1, 0])) == .opus)
    }

    @Test func realWindowsClientHandshake() {
        // Bytes captured from WOMicClient.exe (June 2025 build) on 2026-12-24.
        var phase = HandshakePhase.awaitingConnect
        var effects: [HandshakeEffect]
        (phase, effects) = reducer.reduce(phase, ControlMessage(.connect, payload: [0x04, 0x06, 0x01, 0, 0, 0]))
        #expect(effects == [.reply(ControlMessage(.connect, payload: [0x00, 0x04]))])
        (phase, _) = reducer.reduce(phase, ControlMessage(.configure, payload: [0x02, 0x02, 0, 0, 0xEA, 0x60]))
        #expect(phase == .configured(mediaPort: 60000))
        (phase, effects) = reducer.reduce(phase, ControlMessage(.start))
        #expect(phase == .streaming(mediaPort: 60000))
        #expect(effects.contains(.startStreaming(mediaPort: 60000, codec: .opus, cipher: nil, overTCP: false)))
        (phase, effects) = reducer.reduce(phase, ControlMessage(.keepAlive))
        #expect(phase == .streaming(mediaPort: 60000) && effects.isEmpty)
    }

    @Test func transportIdDialectFallsBackToDefaultPort() {
        let (phase, _) = reducer.reduce(.connected, ControlMessage(.configure, payload: [2, 2, 0, 0, 0, 3]))
        #expect(phase == .configured(mediaPort: 49152))
    }

    @Test func keepAliveIsIgnoredInEveryPhase() {
        for phase in [HandshakePhase.awaitingConnect, .connected, .configured(mediaPort: 1), .streaming(mediaPort: 1)] {
            let (next, effects) = reducer.reduce(phase, ControlMessage(.keepAlive))
            #expect(next == phase)
            #expect(effects.isEmpty)
        }
    }

    @Test func outOfOrderCommandRefusesAndCloses() {
        let (phase, effects) = reducer.reduce(.awaitingConnect, ControlMessage(.start))
        #expect(phase == .closed)
        #expect(effects == [.reply(ControlMessage(tag: 0x67, payload: Data([0x01]))), .close])
    }

    @Test func unknownCommandWhileStreamingStopsFirst() {
        let (phase, effects) = reducer.reduce(.streaming(mediaPort: 7), ControlMessage(tag: 0x42))
        #expect(phase == .closed)
        #expect(effects.first == .stopStreaming)
        #expect(effects.last == .close)
    }

    @Test func closedPhaseSwallowsEverything() {
        let (phase, effects) = reducer.reduce(.closed, ControlMessage(.connect))
        #expect(phase == .closed)
        #expect(effects.isEmpty)
    }

    @Test func disconnectStopsStreamingOnlyWhenStreaming() {
        #expect(reducer.disconnected(.streaming(mediaPort: 1)) == (.closed, [.stopStreaming]))
        #expect(reducer.disconnected(.connected) == (.closed, []))
    }

    @Test func mediaPortParsing() {
        #expect(HandshakeReducer.mediaPort(in: Data([2, 2, 0, 0, 0xC0, 0])) == 49152)
        #expect(HandshakeReducer.mediaPort(in: Data([2, 2, 0, 0, 0, 3])) == nil)
        #expect(HandshakeReducer.mediaPort(in: Data([2, 2])) == nil)
        #expect(HandshakeReducer.mediaPort(in: Data([2, 2, 0, 1, 0, 0])) == nil)
    }
}
