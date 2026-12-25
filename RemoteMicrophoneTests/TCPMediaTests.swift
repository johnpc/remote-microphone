import Foundation
import Testing
@testable import RemoteMicrophone

/// USB / TCP-tunnel mode: media datagrams travel inside the control stream.
struct TCPMediaTests {
    final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [Data] = []
        func append(_ d: Data) { lock.lock(); items.append(d); lock.unlock() }
        var all: [Data] { lock.lock(); defer { lock.unlock() }; return items }
    }

    @Test func helloFlagSelectsTCPMedia() {
        let reducer = HandshakeReducer(defaultMediaPort: 60000)
        var (phase, effects) = reducer.reduce(.awaitingConnect, ControlMessage(.connectV2, payload: [2, 1, HandshakeReducer.tcpMediaFlag]))
        guard case .connected(let session) = phase, case .reply(let reply) = effects[0] else { Issue.record("no session"); return }
        #expect(session.mediaOverTCP && session.cipher == nil)
        #expect(Array(reply.payload) == [0, 4, 1, HandshakeReducer.tcpMediaFlag])
        (phase, _) = reducer.reduce(phase, ControlMessage(.configure, payload: [2, 2, 0, 0, 0xEA, 0x60]))
        (_, effects) = reducer.reduce(phase, ControlMessage(.start))
        #expect(effects.contains(.startStreaming(mediaPort: 60000, codec: .pcm16, cipher: nil, overTCP: true)))
        #expect(HandshakeReducer.flags(in: Data([2, 1])) == 0)
    }

    @Test func pipelineWrapsDatagramsInMediaMessages() throws {
        let collected = Collector()
        let transport = TCPMediaTransport { collected.append($0) }
        var settings = MicSettings()
        settings.noiseGate = false
        let pipeline = try StreamPipeline(settings: settings) { _, _ in }
        pipeline.attach(transport: transport, codec: .pcm16, cipher: nil)
        pipeline.ingest([Int16](repeating: 1000, count: 960 * 2))
        let messages = collected.all
        #expect(messages.count == 2 && transport.sentCount == 2)
        var decoder = ControlMessageDecoder()
        let decoded = try decoder.feed(messages[0] + messages[1])
        #expect(decoded.count == 2 && decoded.allSatisfy { $0.knownTag == .media })
        let datagram = decoded[1].payload
        #expect(datagram.count == MediaFrameBuilder.headerLength + 1920)
        #expect(datagram[4] == 0 && datagram[5] == 1)  // second frame, seq 1
        pipeline.stop()
    }

    @Test func serverExposesTCPTransportForTheActiveClient() async throws {
        let port = UInt16.random(in: 20000 ... 60000)
        let events = EventLog()
        let server = ControlServer(defaultMediaPort: 60000) { event in Task { await events.append(event) } }
        server.start(port: port)
        try await events.wait(for: .listening(port: port))
        #expect(server.tcpMediaTransport == nil)
        let client = FakePCClient(port: port)
        try await client.connect()
        _ = try await client.exchange(ControlMessage(.connectV2, payload: [2, 1, HandshakeReducer.tcpMediaFlag]))
        _ = try await client.exchange(ControlMessage(.configure, payload: [2, 2, 0, 0, 0xEA, 0x60]))
        _ = try await client.exchange(ControlMessage(.start))
        try await events.wait(for: .streamingStarted(host: "127.0.0.1", mediaPort: 60000, codec: .pcm16, cipher: nil, overTCP: true))
        let transport = try #require(server.tcpMediaTransport)
        transport.send(Data([0x04, 0x00, 0, 8, 0, 0, 0, 0, 0, 0, 1, 0xAB]))
        let media = try await client.receiveMessage()
        #expect(media.knownTag == .media && media.payload.last == 0xAB && media.payload.count == 12)
        client.cancel()
        server.stop()
    }
}
