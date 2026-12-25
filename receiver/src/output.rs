//! cpal playback of the jitter buffer into an output device (VB-Cable's
//! "CABLE Input" on Windows, BlackHole on macOS, or any speaker for testing).

use crate::jitter::JitterBuffer;
use anyhow::{anyhow, Context, Result};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{SampleFormat, SampleRate, StreamConfig};
use std::sync::{Arc, Mutex};

pub fn list_devices() -> Result<Vec<String>> {
    let host = cpal::default_host();
    Ok(host
        .output_devices()?
        .filter_map(|d| d.name().ok())
        .collect())
}

/// Picks the first output device whose name contains `needle` (case-insensitive),
/// or the default device when `needle` is empty.
pub fn find_device(needle: &str) -> Result<cpal::Device> {
    let host = cpal::default_host();
    if needle.is_empty() {
        return host
            .default_output_device()
            .ok_or_else(|| anyhow!("no default output device"));
    }
    let wanted = needle.to_lowercase();
    host.output_devices()?
        .find(|d| {
            d.name()
                .map(|n| n.to_lowercase().contains(&wanted))
                .unwrap_or(false)
        })
        .ok_or_else(|| anyhow!("no output device matching '{needle}'; use --list-devices"))
}

/// Starts playback; the returned stream must be kept alive.
pub fn play(
    device: &cpal::Device,
    jitter: Arc<Mutex<JitterBuffer>>,
    sample_rate: u32,
) -> Result<cpal::Stream> {
    let supported = device
        .supported_output_configs()
        .context("query output configs")?
        .filter(|c| c.min_sample_rate().0 <= sample_rate && c.max_sample_rate().0 >= sample_rate)
        .max_by_key(|c| {
            (
                c.sample_format() == SampleFormat::F32,
                c.channels() <= 2,
                u16::MAX - c.channels(),
            )
        })
        .ok_or_else(|| anyhow!("device does not support {sample_rate} Hz"))?;
    let channels = supported.channels() as usize;
    let config = StreamConfig {
        channels: supported.channels(),
        sample_rate: SampleRate(sample_rate),
        buffer_size: cpal::BufferSize::Default,
    };
    let err = |e| eprintln!("output stream error: {e}");
    let stream = match supported.sample_format() {
        SampleFormat::F32 => device.build_output_stream(
            &config,
            move |out: &mut [f32], _| {
                let frames = out.len() / channels;
                let mut mono = vec![0i16; frames];
                jitter.lock().unwrap().pop(&mut mono);
                for (frame, s) in out.chunks_mut(channels).zip(mono) {
                    frame.fill(s as f32 / 32768.0);
                }
            },
            err,
            None,
        )?,
        SampleFormat::I16 => device.build_output_stream(
            &config,
            move |out: &mut [i16], _| {
                let frames = out.len() / channels;
                let mut mono = vec![0i16; frames];
                jitter.lock().unwrap().pop(&mut mono);
                for (frame, s) in out.chunks_mut(channels).zip(mono) {
                    frame.fill(s);
                }
            },
            err,
            None,
        )?,
        other => return Err(anyhow!("unsupported sample format {other:?}")),
    };
    stream.play()?;
    Ok(stream)
}
