//! Wire format shared with the phone app (see the iOS `Protocol/` sources).
//!
//! Control channel (TCP): `[tag:1][len:u32 BE][payload]`.
//! Media (UDP): `04 00 | len:u16 (7 + payload) | seq:u16 | ts:u32 | codec:u8 | payload`.

pub const TAG_CONNECT: u8 = 0x65;
pub const TAG_CONFIGURE: u8 = 0x66;
pub const TAG_START: u8 = 0x67;
pub const TAG_KEEPALIVE: u8 = 0x69;
/// Remote Mic hello: payload `[version, codec]`; reply `[status, framing, codec]`.
pub const TAG_CONNECT_V2: u8 = 0x72;
/// Receiver → phone stats: `[datagrams u32, lost u32, underruns u32]`.
pub const TAG_RECEIVER_STATS: u8 = 0x73;
pub const PROTOCOL_VERSION: u8 = 2;
/// Hello flag: we offer media encryption and append our X25519 public key.
pub const FLAG_ENCRYPT: u8 = 0x01;
/// Hello flag: send media inside the control stream (USB / TCP tunnel), as `TAG_MEDIA` messages.
pub const FLAG_TCP_MEDIA: u8 = 0x02;
/// Phone → receiver: one media datagram wrapped in a control message.
pub const TAG_MEDIA: u8 = 0x74;
pub const SAMPLE_RATE: u32 = 48_000;
pub const MEDIA_HEADER_LEN: usize = 11;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Codec {
    Opus = 0,
    Pcm16 = 1,
}

impl Codec {
    pub fn from_byte(b: u8) -> Option<Codec> {
        match b {
            0 => Some(Codec::Opus),
            1 => Some(Codec::Pcm16),
            _ => None,
        }
    }
}

/// Encodes one control message.
pub fn message(tag: u8, payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(5 + payload.len());
    out.push(tag);
    out.extend_from_slice(&(payload.len() as u32).to_be_bytes());
    out.extend_from_slice(payload);
    out
}

/// The three handshake messages a Remote Mic receiver sends, in order.
/// With a public key the hello is `[version, codec, FLAG_ENCRYPT, pubkey(32)]`.
pub fn hello_v2(codec: Codec, public_key: Option<&[u8; 32]>) -> Vec<u8> {
    hello_v2_with(codec, public_key, false)
}

/// Hello with explicit TCP-media request; flags byte = encrypt | tcp_media.
pub fn hello_v2_with(codec: Codec, public_key: Option<&[u8; 32]>, tcp_media: bool) -> Vec<u8> {
    let mut p = vec![PROTOCOL_VERSION, codec as u8];
    let mut flags = 0u8;
    if public_key.is_some() {
        flags |= FLAG_ENCRYPT;
    }
    if tcp_media {
        flags |= FLAG_TCP_MEDIA;
    }
    if flags != 0 {
        p.push(flags);
    }
    if let Some(pk) = public_key {
        p.extend_from_slice(pk);
    }
    message(TAG_CONNECT_V2, &p)
}

/// Receiver → phone loss report.
pub fn receiver_stats(datagrams: u32, lost: u32, underruns: u32) -> Vec<u8> {
    let mut p = Vec::with_capacity(12);
    p.extend_from_slice(&datagrams.to_be_bytes());
    p.extend_from_slice(&lost.to_be_bytes());
    p.extend_from_slice(&underruns.to_be_bytes());
    message(TAG_RECEIVER_STATS, &p)
}

/// Parses the hello reply: `(codec, phone_public_key)`.
pub fn parse_hello_reply(payload: &[u8]) -> Option<(Codec, Option<[u8; 32]>)> {
    if payload.first() != Some(&0) {
        return None;
    }
    let codec = Codec::from_byte(*payload.get(2)?)?;
    let key = if payload.len() >= 36 && payload[3] & FLAG_ENCRYPT != 0 {
        payload[4..36].try_into().ok()
    } else {
        None
    };
    Some((codec, key))
}
/// Stock-client-compatible hello, for phones running the WO Mic app.
pub fn hello_legacy() -> Vec<u8> {
    message(TAG_CONNECT, &[0x04, 0x06, 0x01, 0, 0, 0])
}
pub fn configure(media_port: u16) -> Vec<u8> {
    let mut p = vec![0x02, 0x02, 0, 0];
    p.extend_from_slice(&media_port.to_be_bytes());
    message(TAG_CONFIGURE, &p)
}
pub fn start() -> Vec<u8> {
    message(TAG_START, &[])
}
pub fn keepalive() -> Vec<u8> {
    message(TAG_KEEPALIVE, &[])
}

/// A decoded control reply.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Reply {
    pub tag: u8,
    pub payload: Vec<u8>,
}

/// Incremental decoder over a TCP byte stream.
#[derive(Default, Debug)]
pub struct ReplyDecoder {
    buf: Vec<u8>,
}

impl ReplyDecoder {
    pub fn feed(&mut self, bytes: &[u8]) -> Result<Vec<Reply>, String> {
        self.buf.extend_from_slice(bytes);
        let mut out = Vec::new();
        while self.buf.len() >= 5 {
            let len =
                u32::from_be_bytes([self.buf[1], self.buf[2], self.buf[3], self.buf[4]]) as usize;
            if len > 4096 {
                return Err(format!("control payload too large: {len}"));
            }
            if self.buf.len() < 5 + len {
                break;
            }
            let tag = self.buf[0];
            let payload = self.buf[5..5 + len].to_vec();
            self.buf.drain(..5 + len);
            out.push(Reply { tag, payload });
        }
        Ok(out)
    }
}

/// One parsed media datagram.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MediaFrame<'a> {
    pub seq: u16,
    pub timestamp_ms: u32,
    pub codec: Option<Codec>,
    pub encrypted: bool,
    pub payload: &'a [u8],
}

pub fn parse_media(datagram: &[u8]) -> Option<MediaFrame<'_>> {
    if datagram.len() < MEDIA_HEADER_LEN || datagram[0] != 0x04 || datagram[1] != 0x00 {
        return None;
    }
    let len = u16::from_be_bytes([datagram[2], datagram[3]]) as usize;
    if len != 7 + datagram.len() - MEDIA_HEADER_LEN {
        return None;
    }
    Some(MediaFrame {
        seq: u16::from_be_bytes([datagram[4], datagram[5]]),
        timestamp_ms: u32::from_be_bytes([datagram[6], datagram[7], datagram[8], datagram[9]]),
        codec: Codec::from_byte(datagram[10] & 0x7f),
        encrypted: datagram[10] & crate::crypto::ENCRYPTED_FLAG != 0,
        payload: &datagram[MEDIA_HEADER_LEN..],
    })
}

/// PCM16 little-endian payload → samples.
pub fn pcm16_samples(payload: &[u8]) -> Vec<i16> {
    payload
        .as_chunks::<2>()
        .0
        .iter()
        .map(|c| i16::from_le_bytes(*c))
        .collect()
}

/// Builds a media datagram (used by tests and the fake phone).
pub fn build_media(seq: u16, timestamp_ms: u32, codec: Codec, payload: &[u8]) -> Vec<u8> {
    let mut d = Vec::with_capacity(MEDIA_HEADER_LEN + payload.len());
    d.extend_from_slice(&[0x04, 0x00]);
    d.extend_from_slice(&((7 + payload.len()) as u16).to_be_bytes());
    d.extend_from_slice(&seq.to_be_bytes());
    d.extend_from_slice(&timestamp_ms.to_be_bytes());
    d.push(codec as u8);
    d.extend_from_slice(payload);
    d
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn control_messages_match_the_phone() {
        assert_eq!(hello_v2(Codec::Pcm16, None), vec![0x72, 0, 0, 0, 2, 2, 1]);
        let pk = [9u8; 32];
        let h = hello_v2(Codec::Pcm16, Some(&pk));
        assert_eq!(h.len(), 5 + 35);
        assert_eq!(&h[5..8], &[2, 1, FLAG_ENCRYPT]);
        assert_eq!(parse_hello_reply(&[0, 4, 1]), Some((Codec::Pcm16, None)));
        let mut reply = vec![0, 4, 1, FLAG_ENCRYPT];
        reply.extend_from_slice(&[7u8; 32]);
        assert_eq!(
            parse_hello_reply(&reply),
            Some((Codec::Pcm16, Some([7u8; 32])))
        );
        assert_eq!(parse_hello_reply(&[1, 4, 1]), None);
        assert_eq!(
            receiver_stats(1, 2, 3),
            vec![0x73, 0, 0, 0, 12, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 3]
        );
        assert_eq!(hello_legacy(), vec![0x65, 0, 0, 0, 6, 4, 6, 1, 0, 0, 0]);
        assert_eq!(
            configure(60000),
            vec![0x66, 0, 0, 0, 6, 2, 2, 0, 0, 0xEA, 0x60]
        );
        assert_eq!(start(), vec![0x67, 0, 0, 0, 0]);
        assert_eq!(keepalive(), vec![0x69, 0, 0, 0, 0]);
    }

    #[test]
    fn decoder_handles_split_replies() {
        let mut d = ReplyDecoder::default();
        assert!(d.feed(&[0x72, 0, 0]).unwrap().is_empty());
        let r = d.feed(&[0, 3, 0, 4, 1, 0x66, 0, 0, 0, 1, 0]).unwrap();
        assert_eq!(
            r,
            vec![
                Reply {
                    tag: 0x72,
                    payload: vec![0, 4, 1]
                },
                Reply {
                    tag: 0x66,
                    payload: vec![0]
                }
            ]
        );
        assert!(d.feed(&[0x65, 0xFF, 0xFF, 0xFF, 0xFF]).is_err());
    }

    #[test]
    fn media_round_trip() {
        let pcm: Vec<u8> = [1i16, -2, 300]
            .iter()
            .flat_map(|s| s.to_le_bytes())
            .collect();
        let d = build_media(7, 140, Codec::Pcm16, &pcm);
        let f = parse_media(&d).unwrap();
        assert_eq!(
            (f.seq, f.timestamp_ms, f.codec),
            (7, 140, Some(Codec::Pcm16))
        );
        assert_eq!(pcm16_samples(f.payload), vec![1, -2, 300]);
        assert!(parse_media(&d[..5]).is_none());
        let mut bad = d.clone();
        bad[3] ^= 1;
        assert!(parse_media(&bad).is_none());
    }
}
