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
cargo run --release -- --tray                       # system-tray icon: status, Pause/Resume, Quit
```

Audio between a Remote Mic phone and this receiver is encrypted (X25519 key agreement in the
hello, ChaCha20-Poly1305 per datagram); `--plaintext` turns that off. The receiver reports
datagrams/lost/underruns back to the phone every 2 s, which the app shows as "N lost".

Protocol: TCP 8125 hello `0x72 [1, codec]` → configure (UDP port) → start; media
datagrams `04 00 | len | seq | ts | codec | payload`, PCM16 LE 48 kHz mono; the phone
echoes our 0x69 keep-alives. `cargo test` runs unit tests and a loopback end-to-end
test against a fake phone.

## USB (zero-jitter) mode

UDP cannot cross a USB tunnel, so in tunnel mode the phone sends every datagram inside the
control TCP connection (`0x74` messages; ordered, no loss). With libimobiledevice (or Apple's
usbmuxd on macOS) forward the phone's control port, then point the receiver at it:

```
iproxy 8125 8125                                   # phone port 8125 → localhost:8125 over USB
remotemic-receiver --phone 127.0.0.1 --tcp-media   # Windows: add --device "CABLE Input"
```

## Windows notes

- Windows Firewall silently adds **Block** rules for a new program the first time it listens
  (they show up as `remotemic-receiver.exe | Block` in `Get-NetFirewallRule`). Symptom: the
  handshake and keep-alive echoes work but `0 datagrams` arrive. Fix once, as admin:
  `netsh advfirewall firewall delete rule name="remotemic-receiver.exe"` and
  `netsh advfirewall firewall add rule name="Remote Mic receiver" dir=in action=allow program="<path>\remotemic-receiver.exe"`.
- Run it at logon: a Scheduled Task (`schtasks /create /tn RemoteMicReceiver /tr <path>\run-receiver.cmd /sc onlogon /it`)
  where `run-receiver.cmd` loops `remotemic-receiver.exe --device "CABLE Input"` and appends to `receiver.log`.
- VB-Cable installs silently with `VBCABLE_Setup_x64.exe -i -h` and made "CABLE Output" the default microphone.
