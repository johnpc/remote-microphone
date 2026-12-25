import Foundation
import Network
import Testing
@testable import RemoteMicrophone

/// Drives the real TCP server with a fake PC client over loopback.
struct ControlServerTests {
    @Test func handshakeOverLoopbackReportsStreaming() async throws {
        let port = UInt16.random(in: 20000 ... 40000)
        let events = EventLog()
        let server = ControlServer(defaultMediaPort: 49152) { event in Task { await events.append(event) } }
        server.start(port: port)
        try await events.wait(for: .listening(port: port))

        let client = FakePCClient(port: port)
        try await client.connect()
        let hello = try await client.exchange(ControlMessage(.connect, payload: [4, 4, 6, 2, 0, 0]))
        #expect(hello == ControlMessage(.connect, payload: [0x00, 0x04]))
        let configured = try await client.exchange(ControlMessage(.configure, payload: [2, 2, 0, 0, 0xC0, 0x00]))
        #expect(configured == ControlMessage(.configure, payload: [0x00]))
        let started = try await client.exchange(ControlMessage(.start))
        #expect(started == ControlMessage(.start, payload: [0x00]))
        try await events.wait(for: .streamingStarted(host: "127.0.0.1", mediaPort: 49152, codec: .opus, cipher: nil, overTCP: false))

        client.cancel()
        try await events.wait(for: .clientDisconnected)
        let log = await events.all
        #expect(log.contains(.streamingStopped))
        server.stop()
    }

    @Test func badFirstCommandIsRefused() async throws {
        let port = UInt16.random(in: 40001 ... 60000)
        let events = EventLog()
        let server = ControlServer(defaultMediaPort: 49152) { event in Task { await events.append(event) } }
        server.start(port: port)
        try await events.wait(for: .listening(port: port))
        let client = FakePCClient(port: port)
        try await client.connect()
        let reply = try await client.exchange(ControlMessage(.start))
        #expect(reply == ControlMessage(tag: 0x67, payload: Data([0x01])))
        try await events.wait(for: .clientDisconnected)
        server.stop()
    }
}

actor EventLog {
    private(set) var all: [ControlServerEvent] = []
    func append(_ event: ControlServerEvent) { all.append(event) }

    func wait(for event: ControlServerEvent, timeout: Duration = .seconds(5)) async throws {
        let deadline = ContinuousClock.now + timeout
        while !all.contains(event) {
            guard ContinuousClock.now < deadline else { throw TestTimeout(event: event, seen: all) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

struct TestTimeout: Error { let event: ControlServerEvent; let seen: [ControlServerEvent] }

/// Minimal stand-in for the WO Mic Windows client.
final class FakePCClient {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "test.fakepc")

    init(port: UInt16) {
        connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    }

    func connect() async throws {
        let gate = ResumeOnce()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: gate.run { continuation.resume() }
                case .failed(let error): gate.run { continuation.resume(throwing: error) }
                default: break
                }
            }
            connection.start(queue: queue)
        }
    }

    func exchange(_ message: ControlMessage) async throws -> ControlMessage {
        try await send(message.encoded)
        return try await receiveMessage()
    }

    /// Reads one control message the phone pushes without a request (media, stats).
    func receiveMessage() async throws -> ControlMessage {
        let header = try await receive(exactly: ControlMessage.headerLength)
        let length = Int(UInt32(bigEndianBytes: header[1 ..< 5]))
        let payload = length > 0 ? try await receive(exactly: length) : Data()
        return ControlMessage(tag: header[0], payload: payload)
    }

    func cancel() { connection.cancel() }

    private func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    private func receive(exactly count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: data ?? Data()) }
            }
        }
    }
}

/// Runs its body at most once; NWConnection may report several states.
final class ResumeOnce: @unchecked Sendable {
    private var done = false
    private let lock = NSLock()
    func run(_ body: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard !done else { return }
        done = true
        body()
    }
}
