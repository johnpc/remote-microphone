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
    /// Show a system-tray icon with status, Pause/Resume and Quit.
    #[arg(long)]
    tray: bool,
    /// USB / tunnel mode: media rides inside the TCP control connection (no UDP).
    /// Pair with `iproxy 8125 8125` (libimobiledevice) and `--phone 127.0.0.1`.
    #[arg(long)]
    tcp_media: bool,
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
    let paused = Arc::new(AtomicBool::new(false));
    #[cfg(feature = "tray")]
    if args.tray {
        use remotemic_receiver::tray::ui::{run as run_tray, TrayState};
        let state = Arc::new(TrayState::default());
        let worker_state = state.clone();
        let (worker_stop, worker_paused) = (stop.clone(), paused.clone());
        std::thread::spawn(move || {
            let status = move |s: String| {
                println!("{s}");
                *worker_state.status.lock().unwrap() = s;
            };
            if let Err(e) = run_loop(&args, &status, &worker_stop, &worker_paused) {
                status(format!("error: {e:#}"));
            }
        });
        let watcher = state.clone();
        let stop_on_quit = stop.clone();
        std::thread::spawn(move || loop {
            if watcher.quit.load(Ordering::Relaxed) {
                stop_on_quit.store(true, Ordering::Relaxed);
                break;
            }
            paused.store(watcher.paused.load(Ordering::Relaxed), Ordering::Relaxed);
            std::thread::sleep(Duration::from_millis(200));
        });
        run_tray(state);
        return Ok(());
    }
    run_loop(&args, &|s| println!("{s}"), &stop, &paused)
}

/// Discover (or dial) the phone and run sessions until `stop`; `paused` holds between sessions.
fn run_loop(
    args: &Args,
    status: &dyn Fn(String),
    stop: &AtomicBool,
    paused: &AtomicBool,
) -> Result<()> {
    let jitter = Arc::new(Mutex::new(JitterBuffer::new(args.buffer_ms, SAMPLE_RATE)));
    let _stream = if args.no_audio {
        status("output: none (--no-audio)".into());
        None
    } else {
        let device = output::find_device(&args.device)?;
        status(format!("output: {}", device_name(&device)));
        Some(output::play(&device, jitter.clone(), SAMPLE_RATE)?)
    };
    while !stop.load(Ordering::Relaxed) {
        if paused.load(Ordering::Relaxed) {
            status("paused".into());
            std::thread::sleep(Duration::from_millis(500));
            continue;
        }
        let phone = match &args.phone {
            Some(p) => parse_phone(p, args.control_port)?,
            None => {
                status("looking for a phone on the network…".into());
                match discovery::find_phone(Duration::from_secs(10)) {
                    Ok((name, addr)) => {
                        status(format!("found {name} at {addr}"));
                        addr
                    }
                    Err(e) => {
                        status(format!("{e:#}"));
                        continue;
                    }
                }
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
            tcp_media: args.tcp_media,
        };
        let mut sink = jitter.clone();
        match session::run(&cfg, &mut sink, stop, &|m| status(m.to_string())) {
            Ok(stats) => status(format!("session ended: {stats:?}")),
            Err(e) => status(format!("session ended: {e:#}")),
        }
        {
            let jb = jitter.lock().unwrap();
            status(format!(
                "buffer: queued={} lost={} underruns={} overruns={}",
                jb.queued(),
                jb.lost,
                jb.underruns,
                jb.overruns
            ));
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
