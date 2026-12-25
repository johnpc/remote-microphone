//! Remote Mic receiver: the PC side of the WO Mic-compatible protocol.
//!
//! * `protocol` — control-channel framing and media datagram parsing (pure).
//! * `jitter`   — a small PCM ring buffer between the network and the sound card (pure).
//! * `session`  — TCP handshake + UDP receive loop feeding a `Sink`.
//! * `output`   — cpal playback into the chosen output device (e.g. VB-Cable's "CABLE Input").
//! * `discovery`— Bonjour browse for `_remotemic._tcp`.
pub mod crypto;
pub mod discovery;
pub mod jitter;
pub mod output;
pub mod protocol;
pub mod session;
pub mod tray;
