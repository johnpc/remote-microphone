//! End to end over loopback: a fake phone (the same bytes the iOS app sends)
//! and the real session code feeding a collecting sink.

use remotemic_receiver::protocol::{self, Codec};
use remotemic_receiver::session::{self, SessionConfig, Sink};
use std::io::{Read, Write};
use std::net::{TcpListener, UdpSocket};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

type Frames = Arc<Mutex<Vec<(u16, Vec<i16>)>>>;
struct Collect(Frames);
impl Sink for Collect {
    fn push(&mut self, seq: u16, samples: &[i16]) {
        self.0.lock().unwrap().push((seq, samples.to_vec()));
    }
}

fn answer(tag: u8, payload: &[u8]) -> Vec<u8> {
    protocol::message(tag, payload)
}

fn read_msg(s: &mut std::net::TcpStream) -> (u8, Vec<u8>) {
    let mut h = [0u8; 5];
    s.read_exact(&mut h).unwrap();
    let n = u32::from_be_bytes([h[1], h[2], h[3], h[4]]) as usize;
    let mut p = vec![0u8; n];
    s.read_exact(&mut p).unwrap();
    (h[0], p)
}

/// Fake phone: answers the v2 handshake like `HandshakeReducer`, then streams
/// `frames` PCM datagrams of a ramp and echoes keep-alives.
fn spawn_phone(listener: TcpListener, frames: u16) -> thread::JoinHandle<u32> {
    thread::spawn(move || {
        let (mut s, peer) = listener.accept().unwrap();
        let (tag, p) = read_msg(&mut s);
        assert_eq!(
            (tag, p.as_slice()),
            (protocol::TAG_CONNECT_V2, &[1u8, 1][..])
        );
        s.write_all(&answer(protocol::TAG_CONNECT_V2, &[0, 4, 1]))
            .unwrap();
        let (tag, p) = read_msg(&mut s);
        assert_eq!(tag, protocol::TAG_CONFIGURE);
        let media_port = u16::from_be_bytes([p[4], p[5]]);
        s.write_all(&answer(protocol::TAG_CONFIGURE, &[0])).unwrap();
        let (tag, _) = read_msg(&mut s);
        assert_eq!(tag, protocol::TAG_START);
        s.write_all(&answer(protocol::TAG_START, &[0])).unwrap();
        let udp = UdpSocket::bind("127.0.0.1:0").unwrap();
        for seq in 0..frames {
            let pcm: Vec<u8> = (0..960i16)
                .flat_map(|i| (i.wrapping_mul(seq as i16 + 1)).to_le_bytes())
                .collect();
            udp.send_to(
                &protocol::build_media(seq, seq as u32 * 20, Codec::Pcm16, &pcm),
                (peer.ip(), media_port),
            )
            .unwrap();
            thread::sleep(Duration::from_millis(5));
        }
        // Echo keep-alives for a moment, then hang up.
        s.set_read_timeout(Some(Duration::from_millis(1500)))
            .unwrap();
        let mut echoes = 0;
        while let Ok(h) = {
            let mut h = [0u8; 5];
            s.read_exact(&mut h).map(|_| h)
        } {
            if h[0] == protocol::TAG_KEEPALIVE {
                s.write_all(&answer(protocol::TAG_KEEPALIVE, &[])).unwrap();
                echoes += 1;
            }
            if echoes >= 2 {
                break;
            }
        }
        echoes
    })
}

#[test]
fn receives_pcm_from_a_fake_phone_and_sees_keepalive_echoes() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let phone_addr = listener.local_addr().unwrap();
    let media_port = UdpSocket::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port();
    let phone = spawn_phone(listener, 25);
    let collected = Arc::new(Mutex::new(Vec::new()));
    let mut sink = Collect(collected.clone());
    let stop = AtomicBool::new(false);
    let cfg = SessionConfig {
        phone: phone_addr,
        media_port,
        codec: Codec::Pcm16,
        legacy_hello: false,
        keepalive_interval: Duration::from_millis(100),
        media_timeout: Duration::from_secs(3),
    };
    let result = session::run(&cfg, &mut sink, &stop, &|_| {});
    let echoes = phone.join().unwrap();
    // The phone hangs up after echoing, so the session ends with an error — that is the expected path.
    assert!(
        result.is_err(),
        "session should end when the phone closes: {result:?}"
    );
    let got = collected.lock().unwrap();
    assert_eq!(got.len(), 25);
    assert_eq!(got[0].0, 0);
    assert_eq!(got[3].1[2], 2 * 4);
    assert!(echoes >= 1);
    stop.store(true, Ordering::Relaxed);
}
