import CryptoKit
import Foundation

/// Per-session media encryption for Remote Mic receivers.
///
/// Key: X25519 agreement during the v2 hello, then HKDF-SHA256 with salt
/// `remotemic` and info `media-v2` → 32-byte ChaCha20-Poly1305 key. Nonce: the
/// datagram's own sequence number and timestamp (`00 00 00 00 00 00 | seq:u16 | ts:u32`),
/// so the receiver needs nothing beyond the header to decrypt.
struct FrameCipher: Equatable {
    static let salt = Data("remotemic".utf8)
    static let info = Data("media-v2".utf8)
    static let tagLength = 16
    /// Flag-byte bit announcing an encrypted payload.
    static let encryptedFlag: UInt8 = 0x80

    let keyBytes: Data

    init(keyBytes: Data) { self.keyBytes = keyBytes }

    /// Derives the session key from our private key and the peer's public key.
    init?(privateKey: Curve25519.KeyAgreement.PrivateKey, peerPublicKey: Data) {
        guard let peer = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerPublicKey),
              let shared = try? privateKey.sharedSecretFromKeyAgreement(with: peer) else { return nil }
        let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Self.salt, sharedInfo: Self.info, outputByteCount: 32)
        keyBytes = key.withUnsafeBytes { Data($0) }
    }

    static func nonce(sequence: UInt16, timestamp: UInt32) -> Data {
        Data([0, 0, 0, 0, 0, 0] + sequence.bigEndianBytes + timestamp.bigEndianBytes)
    }

    func seal(_ payload: Data, sequence: UInt16, timestamp: UInt32) -> Data? {
        guard let nonce = try? ChaChaPoly.Nonce(data: Self.nonce(sequence: sequence, timestamp: timestamp)),
              let box = try? ChaChaPoly.seal(payload, using: SymmetricKey(data: keyBytes), nonce: nonce) else { return nil }
        return box.ciphertext + box.tag
    }

    func open(_ sealed: Data, sequence: UInt16, timestamp: UInt32) -> Data? {
        guard sealed.count >= Self.tagLength,
              let nonce = try? ChaChaPoly.Nonce(data: Self.nonce(sequence: sequence, timestamp: timestamp)),
              let box = try? ChaChaPoly.SealedBox(nonce: nonce, ciphertext: sealed.dropLast(Self.tagLength), tag: sealed.suffix(Self.tagLength))
        else { return nil }
        return try? ChaChaPoly.open(box, using: SymmetricKey(data: keyBytes))
    }
}

/// Key agreement the reducer calls when a receiver offers a public key.
/// Injected so the pure handshake tests can use a fixed key pair.
struct KeyAgreement {
    var respond: (_ peerPublicKey: Data) -> (ourPublicKey: Data, cipher: FrameCipher)?

    static let live = KeyAgreement { peer in
        let ours = Curve25519.KeyAgreement.PrivateKey()
        guard let cipher = FrameCipher(privateKey: ours, peerPublicKey: peer) else { return nil }
        return (ours.publicKey.rawRepresentation, cipher)
    }

    static func fixed(_ privateKey: Curve25519.KeyAgreement.PrivateKey) -> KeyAgreement {
        KeyAgreement { peer in
            FrameCipher(privateKey: privateKey, peerPublicKey: peer).map { (privateKey.publicKey.rawRepresentation, $0) }
        }
    }
}
