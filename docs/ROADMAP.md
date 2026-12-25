# Roadmap

Goal: replace WO Mic on both ends with our own code, keeping the phone UI simple.
Every slice ships through CI to TestFlight; main is always releasable.

## Done
- WO Mic-compatible phone server (TCP 8125 / UDP 60000, Opus 48 kHz mono 20 ms); verified against the June 2025 Windows client.
- Mic live from Start, level meter, mute, live gain, ports/bit rate/voice-processing settings, background audio.
- Local Network denial surfaced in the UI.

## Slice 1 — audio quality + robustness (in progress)
- [x] Noise gate with threshold/attack/release (pure math, tested)
- [x] Auto gain control to a target level (pure math, tested)
- [x] Clip indicator on the meter
- [x] Voice / Music modes (music = raw capture, no gate/AGC, 96 kbps)
- [x] Low-latency 10 ms frames option
- [x] Mic (input) selection + live input shown
- [x] Interruption handling ("Paused for call", auto-resume) and route changes without dropping the PC link
- [x] Stats line: duration, kbps, packets/s, clips

## Slice 2 — connection UX
- [x] Push-to-talk (hold to unmute); "last connected PC" + session duration
- [x] Bonjour advertising (`_remotemic._tcp`) for our own receivers
- [x] QR code of address:port (tap the address card)
- [x] Local notification when the stream dies in the background (dead-man's switch)
- [x] Shortcuts/App Intents (Start, Stop, Toggle Mute) with Siri phrases
- [x] Live Activity (lock screen + Dynamic Island: status, timer, level, mute button) and an iOS 18 Control Center start button
- [x] Home-screen Start widget (small)
- [x] Local monitoring into headphones (blocked on speaker routes to avoid feedback)

## Slice 3 — our own receivers (lets WO Mic be uninstalled on the PC)
- [x] Windows receiver (Rust CLI, `receiver/`): v2 hello negotiates PCM16, keep-alive echoes, Bonjour discovery,
      jitter buffer, plays into VB-Cable; verified end to end on John's PC (phone tone → CABLE Output at -15 dBFS)
- [x] Mac receiver: same binary with `--device BlackHole`; connects encrypted and plays on the mini (capture check blocked: macOS denies mic capture to SSH-launched processes)
- [x] Tray mode for the receiver (`--tray`: status, Pause/Resume, Quit); installer still = logon task + firewall rule
- [x] Encrypted transport (X25519 + HKDF + ChaCha20-Poly1305 per datagram) and keep-alive echoes; receiver reports loss/underruns back and the phone shows "N lost"
- [x] Local backup recording while streaming (WAV in Files → Remote Mic → Recordings)
- [x] Apple Watch companion (status, meter, Mute or Hold-to-talk, Start/Stop) over WatchConnectivity
- [x] USB / tunnel transport: media rides inside the control TCP stream (hello flag 0x02, tag 0x74). On the PC run `iproxy 8125 8125` (libimobiledevice / Apple Devices) then `remotemic-receiver --phone 127.0.0.1 --tcp-media`. Loopback-tested; cable test pending (phone not plugged into a computer)

## Not feasible
- Bluetooth RFCOMM/SPP transport: iOS does not expose RFCOMM to third-party apps without MFi hardware. Bluetooth headsets still work as the *input* (HFP) while audio goes to the PC over Wi-Fi.
