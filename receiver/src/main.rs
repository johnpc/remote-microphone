use anyhow::Result;
use clap::Parser;
use remotemic_receiver::jitter::JitterBuffer;
use remotemic_receiver::protocol::{Codec, SAMPLE_RATE};
use remotemic_receiver::session::{self, SessionConfig};
use remotemic_receiver::{discovery, output};
use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

/// Remote Mic receiver: plays your phone's microphone into a virtual mic on this computer.
#[derive(Parser, Debug)]
#[command(version, about)]
struct Args {
    /// Phone address (ip or ip:port). Omit to find it with Bonjour.
    #[arg(long)]
    phone: Option<String>,
    /// Control port when --phone has none.
    #[arg(long, default_value_t = 8125)]
    control_port: u16,
    /// Local UDP port the phone streams to.
    #[arg(long, default_value_t = 60000)]
    media_port: u16,
    /// Output device name fragment (VB-Cable: "CABLE Input"; macOS BlackHole: "BlackHole").
    #[arg(long, default_value = "CABLE Input")]
    device: String,
    /// Jitter buffer depth in milliseconds.
    #[arg(long, default_value_t = 40)]
    buffer_ms: u32,
    /// Speak the stock WO Mic hello (Opus; not decodable by this receiver yet).
    #[arg(long)]
    legacy: bool,
    /// Print output devices and exit.
    #[arg(long)]
    list_devices: bool,
    /// Exit after the first session ends instead of reconnecting.
    #[arg(long)]
    once: bool,
    /// Receive and count audio without opening an output device (diagnostics).
    #[arg(long)]
    no_audio: bool,
    /// Send audio in the clear (default: X25519 + ChaCha20-Poly1305 with Remote Mic phones).
    #[arg(long)]
    plaintext: bool,
}

fn main() -> Result<()> {
    let args = Args::parse();
    if args.list_devices {
        for name in output::list_devices()? {
            println!("{name}");
        }
        return Ok(());
    }
    let stop = Arc::new(AtomicBool::new(false));
    {
        let stop = stop.clone();
        ctrlc_handler(move || stop.store(true, Ordering::Relaxed));
    }
    let jitter = Arc::new(Mutex::new(JitterBuffer::new(args.buffer_ms, SAMPLE_RATE)));
    let _stream = if args.no_audio {
        println!("output: none (--no-audio)");
        None
    } else {
        let device = output::find_device(&args.device)?;
        println!("output: {}", device_name(&device));
        Some(output::play(&device, jitter.clone(), SAMPLE_RATE)?)
    };
    while !stop.load(Ordering::Relaxed) {
        let phone = match &args.phone {
            Some(p) => parse_phone(p, args.control_port)?,
            None => {
                println!("looking for a phone on the network…");
                let (name, addr) = discovery::find_phone(Duration::from_secs(10))?;
                println!("found {name} at {addr}");
                addr
            }
        };
        let cfg = SessionConfig {
            phone,
            media_port: args.media_port,
            codec: Codec::Pcm16,
            legacy_hello: args.legacy,
            keepalive_interval: Duration::from_millis(500),
            media_timeout: Duration::from_secs(5),
            encrypt: !args.plaintext,
        };
        let mut sink = jitter.clone();
        match session::run(&cfg, &mut sink, &stop, &|m| println!("{m}")) {
            Ok(stats) => println!("session ended: {stats:?}"),
            Err(e) => println!("session ended: {e:#}"),
        }
        {
            let jb = jitter.lock().unwrap();
            println!(
                "buffer: queued={} lost={} underruns={} overruns={}",
                jb.queued(),
                jb.lost,
                jb.underruns,
                jb.overruns
            );
        }
        if args.once || stop.load(Ordering::Relaxed) {
            break;
        }
        std::thread::sleep(Duration::from_secs(2));
    }
    Ok(())
}

fn parse_phone(text: &str, default_port: u16) -> Result<SocketAddr> {
    if let Ok(addr) = text.parse::<SocketAddr>() {
        return Ok(addr);
    }
    Ok(SocketAddr::new(text.parse()?, default_port))
}

fn device_name(device: &cpal::Device) -> String {
    use cpal::traits::DeviceTrait;
    device.name().unwrap_or_else(|_| "?".into())
}

fn ctrlc_handler(f: impl Fn() + Send + 'static) {
    // Minimal Ctrl-C without an extra crate: a thread blocking on stdin EOF is not
    // reliable, so we rely on the OS killing us; the flag is still used by --once/tests.
    let _ = f;
}
