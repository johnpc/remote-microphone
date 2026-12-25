//! One connection to a phone: handshake over TCP, media over UDP, keep-alives.

use crate::crypto::{FrameCipher, KeyPair};
use crate::jitter::JitterBuffer;
use crate::protocol::{self, Codec, ReplyDecoder};
use anyhow::{anyhow, bail, Context, Result};
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream, UdpSocket};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

#[derive(Debug, Clone)]
pub struct SessionConfig {
    pub phone: SocketAddr,
    pub media_port: u16,
    pub codec: Codec,
    /// Use the stock WO Mic hello instead of the Remote Mic v2 hello.
    pub legacy_hello: bool,
    pub keepalive_interval: Duration,
    /// Give up when no datagram arrives for this long.
    pub media_timeout: Duration,
    /// Offer X25519 + ChaCha20-Poly1305 media encryption (Remote Mic phones only).
    pub encrypt: bool,
    /// Ask the phone to send media inside the control TCP stream (USB tunnels; no UDP).
    pub tcp_media: bool,
}

/// Where decoded PCM goes (the jitter buffer in production, a Vec in tests).
pub trait Sink: Send {
    fn push(&mut self, seq: u16, samples: &[i16]);
    /// Loss/underrun counters to report back to the phone.
    fn counters(&self) -> (u64, u64) {
        (0, 0)
    }
}

impl Sink for Arc<Mutex<JitterBuffer>> {
    fn push(&mut self, seq: u16, samples: &[i16]) {
        self.lock().unwrap().push(seq, samples);
    }
    fn counters(&self) -> (u64, u64) {
        let jb = self.lock().unwrap();
        (jb.lost, jb.underruns)
    }
}

/// Outcome of the handshake.
pub struct Negotiated {
    pub codec: Codec,
    pub cipher: Option<FrameCipher>,
}

#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
pub struct SessionStats {
    pub datagrams: u64,
    pub bytes: u64,
    pub bad: u64,
    pub keepalive_echoes: u64,
}

/// Performs the three-step handshake on an open control stream.
pub fn handshake(stream: &mut TcpStream, cfg: &SessionConfig) -> Result<Negotiated> {
    let keys = if cfg.encrypt && !cfg.legacy_hello {
        Some(KeyPair::new())
    } else {
        None
    };
    let hello = if cfg.legacy_hello {
        protocol::hello_legacy()
    } else {
        protocol::hello_v2_with(cfg.codec, keys.as_ref().map(|k| &k.public), cfg.tcp_media)
    };
    stream.write_all(&hello)?;
    let first = read_reply(stream)?;
    let expected_tag = if cfg.legacy_hello {
        protocol::TAG_CONNECT
    } else {
        protocol::TAG_CONNECT_V2
    };
    if first.tag != expected_tag || first.payload.first() != Some(&0) {
        bail!(
            "phone refused hello: tag {:02x} payload {:?}",
            first.tag,
            first.payload
        );
    }
    let (codec, cipher) = if cfg.legacy_hello {
        (Codec::Opus, None)
    } else {
        let (codec, phone_key) = protocol::parse_hello_reply(&first.payload)
            .ok_or_else(|| anyhow!("bad hello reply"))?;
        let cipher = match (keys.as_ref(), phone_key) {
            (Some(k), Some(pk)) => Some(
                k.agree(&pk)
                    .ok_or_else(|| anyhow!("key agreement failed"))?,
            ),
            _ => None,
        };
        (codec, cipher)
    };
    stream.write_all(&protocol::configure(cfg.media_port))?;
    let configured = read_reply(stream)?;
    if configured.tag != protocol::TAG_CONFIGURE || configured.payload.first() != Some(&0) {
        bail!("phone refused configure");
    }
    stream.write_all(&protocol::start())?;
    let started = read_reply(stream)?;
    if started.tag != protocol::TAG_START || started.payload.first() != Some(&0) {
        bail!("phone refused start");
    }
    Ok(Negotiated { codec, cipher })
}

fn read_reply(stream: &mut TcpStream) -> Result<protocol::Reply> {
    let mut decoder = ReplyDecoder::default();
    let mut byte = [0u8; 1];
    loop {
        stream
            .read_exact(&mut byte)
            .context("control stream closed")?;
        if let Some(reply) = decoder
            .feed(&byte)
            .map_err(|e| anyhow!(e))?
            .into_iter()
            .next()
        {
            return Ok(reply);
        }
    }
}

/// Runs one session until the phone goes away, `stop` is set, or media times out.
/// Returns the stats so far.
pub fn run(
    cfg: &SessionConfig,
    sink: &mut dyn Sink,
    stop: &AtomicBool,
    log: &dyn Fn(&str),
) -> Result<SessionStats> {
    let udp = if cfg.tcp_media {
        None
    } else {
        let socket = UdpSocket::bind(("0.0.0.0", cfg.media_port))
            .with_context(|| format!("bind UDP {}", cfg.media_port))?;
        socket.set_read_timeout(Some(Duration::from_millis(200)))?;
        Some(socket)
    };
    let mut tcp = TcpStream::connect_timeout(&cfg.phone, Duration::from_secs(5))
        .with_context(|| format!("connect {}", cfg.phone))?;
    tcp.set_read_timeout(Some(Duration::from_secs(5)))?;
    let negotiated = handshake(&mut tcp, cfg)?;
    let codec = negotiated.codec;
    let cipher = negotiated.cipher;
    log(&format!(
        "connected to {} ({:?}{}{})",
        cfg.phone,
        codec,
        if cipher.is_some() { ", encrypted" } else { "" },
        if cfg.tcp_media {
            ", media over TCP"
        } else {
            ""
        }
    ));
    tcp.set_nonblocking(true)?;
    let mut stats = SessionStats::default();
    let mut decoder = ReplyDecoder::default();
    let mut buf = [0u8; 4096];
    let mut last_keepalive = Instant::now();
    let mut last_media = Instant::now();
    let mut last_report = Instant::now();
    let mut tcp_buf = [0u8; 4096];
    while !stop.load(Ordering::Relaxed) {
        if let Some(udp) = &udp {
            match udp.recv_from(&mut buf) {
                Ok((n, _)) => {
                    if handle_datagram(&buf[..n], codec, cipher.as_ref(), sink, &mut stats) {
                        last_media = Instant::now();
                    }
                }
                Err(e)
                    if e.kind() == std::io::ErrorKind::WouldBlock
                        || e.kind() == std::io::ErrorKind::TimedOut => {}
                Err(e) => return Err(e.into()),
            }
        } else {
            std::thread::sleep(Duration::from_millis(2));
        }
        if last_keepalive.elapsed() >= cfg.keepalive_interval {
            if tcp.write_all(&protocol::keepalive()).is_err() {
                bail!("phone closed the control connection");
            }
            last_keepalive = Instant::now();
        }
        match tcp.read(&mut tcp_buf) {
            Ok(0) => bail!("phone closed the control connection"),
            Ok(n) => {
                for reply in decoder.feed(&tcp_buf[..n]).map_err(|e| anyhow!(e))? {
                    match reply.tag {
                        protocol::TAG_KEEPALIVE => stats.keepalive_echoes += 1,
                        protocol::TAG_MEDIA => {
                            let counted = handle_datagram(
                                &reply.payload,
                                codec,
                                cipher.as_ref(),
                                sink,
                                &mut stats,
                            );
                            if counted {
                                last_media = Instant::now();
                            }
                        }
                        _ => {}
                    }
                }
            }
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
            Err(e) => return Err(e.into()),
        }
        if last_report.elapsed() >= Duration::from_secs(2) {
            let (lost, underruns) = sink.counters();
            log(&format!(
                "{} datagrams, {} KB, {} bad, {} lost, {} underruns, {} keep-alive echoes",
                stats.datagrams,
                stats.bytes / 1024,
                stats.bad,
                lost,
                underruns,
                stats.keepalive_echoes
            ));
            if !cfg.legacy_hello {
                let report =
                    protocol::receiver_stats(stats.datagrams as u32, lost as u32, underruns as u32);
                let _ = tcp.write_all(&report);
            }
            last_report = Instant::now();
        }
        if last_media.elapsed() > cfg.media_timeout {
            bail!("no audio from the phone for {:?}", cfg.media_timeout);
        }
    }
    Ok(stats)
}

/// Parses one media datagram (from UDP or a `TAG_MEDIA` message) into the sink.
/// Returns true when it counted as media (keeps the session alive).
fn handle_datagram(
    datagram: &[u8],
    codec: Codec,
    cipher: Option<&FrameCipher>,
    sink: &mut dyn Sink,
    stats: &mut SessionStats,
) -> bool {
    match protocol::parse_media(datagram) {
        Some(frame)
            if frame.codec == Some(Codec::Pcm16)
                || (frame.codec.is_none() && codec == Codec::Pcm16) =>
        {
            stats.datagrams += 1;
            stats.bytes += frame.payload.len() as u64;
            if frame.encrypted {
                match cipher.and_then(|c| c.open(frame.seq, frame.timestamp_ms, frame.payload)) {
                    Some(plain) => sink.push(frame.seq, &protocol::pcm16_samples(&plain)),
                    None => stats.bad += 1,
                }
            } else {
                sink.push(frame.seq, &protocol::pcm16_samples(frame.payload));
            }
            true
        }
        Some(frame) => {
            // Opus payload: not decodable here yet; count it so the link stays up.
            stats.datagrams += 1;
            stats.bytes += frame.payload.len() as u64;
            true
        }
        None => {
            stats.bad += 1;
            false
        }
    }
}
