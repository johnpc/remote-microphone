import CryptoKit
import Foundation
import Testing
@testable import RemoteMicrophone

struct EncryptionTests {
    @Test func sealAndOpenRoundTrip() {
        let phone = Curve25519.KeyAgreement.PrivateKey()
        let receiver = Curve25519.KeyAgreement.PrivateKey()
        let a = FrameCipher(privateKey: phone, peerPublicKey: receiver.publicKey.rawRepresentation)!
        let b = FrameCipher(privateKey: receiver, peerPublicKey: phone.publicKey.rawRepresentation)!
        #expect(a == b)
        let payload = Data((0 ..< 1920).map { UInt8($0 & 0xff) })
        let sealed = a.seal(payload, sequence: 7, timestamp: 140)!
        #expect(sealed.count == payload.count + FrameCipher.tagLength)
        #expect(b.open(sealed, sequence: 7, timestamp: 140) == payload)
        #expect(b.open(sealed, sequence: 8, timestamp: 140) == nil)
        #expect(b.open(Data([1, 2, 3]), sequence: 7, timestamp: 140) == nil)
        #expect(FrameCipher.nonce(sequence: 0x0102, timestamp: 0x03040506) == Data([0, 0, 0, 0, 0, 0, 1, 2, 3, 4, 5, 6]))
        #expect(FrameCipher(privateKey: phone, peerPublicKey: Data([1, 2, 3])) == nil)
    }

    @Test func handshakeAgreesOnAKey() {
        let phoneKey = Curve25519.KeyAgreement.PrivateKey()
        let receiverKey = Curve25519.KeyAgreement.PrivateKey()
        let reducer = HandshakeReducer(defaultMediaPort: 60000, keyAgreement: .fixed(phoneKey))
        let hello: [UInt8] = [2, MediaCodec.pcm16.rawValue, HandshakeReducer.encryptFlag] + Array(receiverKey.publicKey.rawRepresentation)
        let (phase, effects) = reducer.reduce(.awaitingConnect, ControlMessage(.connectV2, payload: hello))
        guard case .connected(let session) = phase, let cipher = session.cipher,
              case .reply(let reply) = effects[0] else { Issue.record("no session"); return }
        #expect(reply.payload.count == 36)
        #expect(Array(reply.payload.prefix(4)) == [0, 4, 1, HandshakeReducer.encryptFlag])
        let ourPublic = reply.payload.suffix(32)
        #expect(ourPublic == phoneKey.publicKey.rawRepresentation)
        let receiverSide = FrameCipher(privateKey: receiverKey, peerPublicKey: Data(ourPublic))!
        #expect(receiverSide == cipher)
        var next = phase
        (next, _) = reducer.reduce(next, ControlMessage(.configure, payload: [2, 2, 0, 0, 0xEA, 0x60]))
        let (_, startEffects) = reducer.reduce(next, ControlMessage(.start))
        #expect(startEffects.contains(.startStreaming(mediaPort: 60000, codec: .pcm16, cipher: cipher, overTCP: false)))
        // No key offered → plain session.
        let (plain, _) = reducer.reduce(.awaitingConnect, ControlMessage(.connectV2, payload: [1, 1]))
        if case .connected(let s) = plain { #expect(s.cipher == nil) } else { Issue.record("plain session missing") }
        #expect(HandshakeReducer.publicKey(in: Data([2, 1, 0] + [UInt8](repeating: 9, count: 32))) == nil)
    }

    @Test func receiverStatsAreParsedWhileStreaming() {
        let reducer = HandshakeReducer(defaultMediaPort: 60000)
        let streaming = HandshakePhase.streaming(mediaPort: 60000, session: HandshakeSession(codec: .pcm16, isRemoteMic: true))
        let payload: [UInt8] = [0, 0, 1, 0, 0, 0, 0, 5, 0, 0, 0, 2]
        let (phase, effects) = reducer.reduce(streaming, ControlMessage(.receiverStats, payload: payload))
        #expect(phase == streaming)
        #expect(effects == [.receiverStats(ReceiverStats(datagrams: 256, lost: 5, underruns: 2))])
        #expect(reducer.reduce(streaming, ControlMessage(.receiverStats, payload: [1, 2])).1.isEmpty)
        #expect(ReceiverStats(payload: Data([1])) == nil)
    }

    @Test func pipelineSendsEncryptedDatagrams() async throws {
        let receiver = try UDPCollector()
        let port = try await receiver.ready()
        var settings = MicSettings()
        settings.noiseGate = false
        let pipeline = try StreamPipeline(settings: settings) { _, _ in }
        let cipher = FrameCipher(keyBytes: Data(repeating: 0x42, count: 32))
        try pipeline.attach(host: "127.0.0.1", mediaPort: port, codec: .pcm16, cipher: cipher)
        let frame = (0 ..< 960).map { Int16(truncatingIfNeeded: $0 * 3) }
        pipeline.ingest(frame)
        let datagram = try await receiver.collect(count: 1)[0]
        #expect(datagram[10] == MediaCodec.pcm16.rawValue | FrameCipher.encryptedFlag)
        #expect(datagram.count == MediaFrameBuilder.headerLength + 1920 + FrameCipher.tagLength)
        let seq = UInt16(datagram[4]) << 8 | UInt16(datagram[5])
        let ts = UInt32(bigEndianBytes: datagram[6 ..< 10])
        let plain = try #require(cipher.open(Data(datagram[11...]), sequence: seq, timestamp: ts))
        let sample5 = Int16(bitPattern: UInt16(plain[10]) | UInt16(plain[11]) << 8)
        #expect(sample5 == 15)
        pipeline.stop()
    }
}
