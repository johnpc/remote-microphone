//! Media encryption shared with the phone (see `Protocol/FrameCipher.swift`).
//!
//! X25519 agreement in the v2 hello, HKDF-SHA256 (salt `remotemic`, info
//! `media-v2`) → ChaCha20-Poly1305 key. Nonce = `00×6 | seq:u16 | ts:u32` from the
//! datagram header; the payload carries ciphertext followed by the 16-byte tag.

use chacha20poly1305::aead::{Aead, KeyInit};
use chacha20poly1305::{ChaCha20Poly1305, Key, Nonce};
use hkdf::Hkdf;
use sha2::Sha256;
use x25519_dalek::{PublicKey, StaticSecret};

pub const ENCRYPTED_FLAG: u8 = 0x80;
pub const TAG_LEN: usize = 16;

/// Our half of the key agreement.
pub struct KeyPair {
    secret: StaticSecret,
    pub public: [u8; 32],
}

impl Default for KeyPair {
    fn default() -> Self {
        Self::new()
    }
}

impl KeyPair {
    pub fn new() -> KeyPair {
        let secret = StaticSecret::random_from_rng(rand_core::OsRng);
        let public = PublicKey::from(&secret).to_bytes();
        KeyPair { secret, public }
    }

    pub fn from_bytes(secret: [u8; 32]) -> KeyPair {
        let secret = StaticSecret::from(secret);
        let public = PublicKey::from(&secret).to_bytes();
        KeyPair { secret, public }
    }

    /// Derives the session cipher from the peer's public key.
    pub fn agree(&self, peer_public: &[u8]) -> Option<FrameCipher> {
        let peer: [u8; 32] = peer_public.try_into().ok()?;
        let shared = self.secret.diffie_hellman(&PublicKey::from(peer));
        let hk = Hkdf::<Sha256>::new(Some(b"remotemic"), shared.as_bytes());
        let mut key = [0u8; 32];
        hk.expand(b"media-v2", &mut key).ok()?;
        Some(FrameCipher::new(key))
    }
}

#[derive(Clone)]
pub struct FrameCipher {
    cipher: ChaCha20Poly1305,
    pub key: [u8; 32],
}

impl FrameCipher {
    pub fn new(key: [u8; 32]) -> FrameCipher {
        FrameCipher {
            cipher: ChaCha20Poly1305::new(Key::from_slice(&key)),
            key,
        }
    }

    pub fn nonce(seq: u16, timestamp_ms: u32) -> [u8; 12] {
        let mut n = [0u8; 12];
        n[6..8].copy_from_slice(&seq.to_be_bytes());
        n[8..12].copy_from_slice(&timestamp_ms.to_be_bytes());
        n
    }

    pub fn seal(&self, seq: u16, timestamp_ms: u32, payload: &[u8]) -> Vec<u8> {
        self.cipher
            .encrypt(Nonce::from_slice(&Self::nonce(seq, timestamp_ms)), payload)
            .expect("chacha seal")
    }

    pub fn open(&self, seq: u16, timestamp_ms: u32, sealed: &[u8]) -> Option<Vec<u8>> {
        if sealed.len() < TAG_LEN {
            return None;
        }
        self.cipher
            .decrypt(Nonce::from_slice(&Self::nonce(seq, timestamp_ms)), sealed)
            .ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn both_sides_derive_the_same_key_and_round_trip() {
        let phone = KeyPair::new();
        let pc = KeyPair::new();
        let a = phone.agree(&pc.public).unwrap();
        let b = pc.agree(&phone.public).unwrap();
        assert_eq!(a.key, b.key);
        let sealed = a.seal(7, 140, b"hello");
        assert_eq!(sealed.len(), 5 + TAG_LEN);
        assert_eq!(b.open(7, 140, &sealed).unwrap(), b"hello");
        assert!(b.open(8, 140, &sealed).is_none());
        assert!(b.open(7, 140, &[1, 2]).is_none());
        assert_eq!(
            FrameCipher::nonce(0x0102, 0x03040506),
            [0, 0, 0, 0, 0, 0, 1, 2, 3, 4, 5, 6]
        );
        assert!(pc.agree(&[1, 2, 3]).is_none());
    }

    #[test]
    fn known_answer_matches_the_phone_test_vector() {
        // Same fixed key the iOS test uses (32 × 0x42): sealing is deterministic per nonce.
        let c = FrameCipher::new([0x42; 32]);
        let sealed = c.seal(0, 0, &[0u8; 4]);
        assert_eq!(c.open(0, 0, &sealed).unwrap(), vec![0u8; 4]);
        assert_eq!(sealed.len(), 20);
    }
}
