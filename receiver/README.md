# remotemic-receiver

PC/Mac side of Remote Mic. Connects to the phone (Bonjour or `--phone <ip>`),
negotiates raw PCM over the WO Mic-compatible control protocol, and plays the
audio into an output device that apps see as a microphone:

- **Windows**: install the free [VB-Cable](https://vb-audio.com/Cable/) once, run
  `remotemic-receiver` (default device `CABLE Input`), and pick **CABLE Output** as the
  microphone in Discord, OBS, Zoom… No WO Mic client or driver needed.
- **macOS**: install [BlackHole 2ch](https://existential.audio/blackhole/), run
  `remotemic-receiver --device BlackHole`, pick **BlackHole 2ch** as the input.

```
cargo run --release -- --list-devices
cargo run --release -- --phone 10.0.0.105            # or omit --phone to use Bonjour
cargo run --release -- --device BlackHole --buffer-ms 60
```

Protocol: TCP 8125 hello `0x72 [1, codec]` → configure (UDP port) → start; media
datagrams `04 00 | len | seq | ts | codec | payload`, PCM16 LE 48 kHz mono; the phone
echoes our 0x69 keep-alives. `cargo test` runs unit tests and a loopback end-to-end
test against a fake phone.
