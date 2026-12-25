# Remote Mic

A small native iOS app that turns your iPhone into a Wi-Fi microphone for a
Windows PC, speaking the same wire protocol as the stock **WO Mic** Windows
client and virtual-microphone driver. Keep the PC side you already have; this
app replaces the phone side, and every setting is yours to change.

## Two ways to use it

1. **Remote Mic receiver (recommended, no WO Mic anywhere):** install VB-Cable (Windows) or
   BlackHole (macOS), run `receiver/` (`remotemic-receiver`, finds the phone over Bonjour), and
   pick "CABLE Output" / "BlackHole" as the microphone in your apps. Raw PCM, keep-alives both
   ways, loss/underrun stats. See `receiver/README.md`.
2. **Stock WO Mic Windows client:** keep using it; the phone speaks its protocol (below).

## How it works (WO Mic client)

1. Open Remote Mic, press **Start**. The screen shows the phone's Wi-Fi address.
2. In the WO Mic client on the PC choose **Wi-Fi**, enter that address, connect.
3. Talk. The PC's "Microphone (WO Mic Device)" now carries your phone's audio.

Protocol (all big-endian), verified against the June 2025 `WOMicClient.exe`: it sends
`65 04 06 01 00 00 00`, `66 02 02 00 00 ea 60`, `67`, then `69` every 500 ms, and
drops the connection after about 5 s without audio datagrams.

| Channel | Transport | Layout |
|---|---|---|
| Control | TCP, phone listens on `8125` (older clients: `1488`) | `[tag][len:u32][payload]`; PC sends `0x65` connect → `0x66` configure → `0x67` start, phone answers each with status `0x00` (`0x65` also returns framing `0x04`); `0x69` is a keep-alive |
| Media | UDP, phone → PC `60000` as announced in the configure payload (older clients: `49152`) | one 20 ms Opus frame per datagram: `04 00 | len:u16 | seq:u16 | ts:u32 | flags:u8 | opus`, 48 kHz mono |

## Settings

- **Mode**: Voice (Apple voice processing, noise gate, optional auto gain, 32 kbps) or
  Music (raw capture, 96 kbps) for instruments and singing.
- **Microphone**: automatic, or pick a built-in / wired / Bluetooth / USB input; the live
  input is shown on the main screen.
- **Gain**, **noise gate sensitivity** (cut below N dBFS with attack/hold/release),
  **auto gain**, **bit rate**, **frame size** (20 ms standard or 10 ms low latency).
- Control and media ports, keep screen awake, start on launch. Mute is a button on the
  main screen; the meter has a clip indicator and a stats line (duration, kbps, packets, clips).
- A phone call pauses capture ("Paused for call") and resumes afterwards; AirPods
  connecting or disconnecting switches the input without dropping the PC link.

## Layout

```
RemoteMicrophone/
  Protocol/   ControlMessage (framing), HandshakeReducer (state machine), MediaFrame
  Network/    ControlServer + ControlSession (NWListener/TCP), MediaSender (UDP)
  Audio/      MicrophoneCapture (AVAudioEngine → 48 kHz Int16), OpusEncoder, FrameChunker, Gain, LevelMeter
  Store/      MicStore (orchestration), StreamPipeline, MicSettings, MicState
  Views/      SwiftUI; views only render
RemoteMicrophoneTests/   Swift Testing; loopback test drives the real TCP server with a fake PC client
scripts/
  quality.sh            line limit + tests + coverage ≥ 80 % + release build (what CI runs)
  fake_pc_client.py     WO Mic client stand-in: handshake, count Opus datagrams
```

Project file is generated: edit `project.yml`, run `xcodegen generate`, commit both.

## Development

```
bash scripts/quality.sh                                  # full gate on a simulator
python3 scripts/fake_pc_client.py <phone-ip> --seconds 5  # end-to-end from any machine on the LAN
```
