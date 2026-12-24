#!/usr/bin/env bash
# Capture App Store screenshots on simulators: iPhone 6.9" (1320x2868) and iPad 13" (2064x2752).
# Uses --synthetic-audio (no mic needed) and the fake PC client for the "Streaming" state.
# Usage: bash scripts/store_screenshots.sh <out-dir>   (needs a simulator Debug build in DerivedData)
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:?out dir}; BUNDLE=com.johncorser.remotemic
APP=$(find DerivedData/Build/Products/Debug-iphonesimulator -maxdepth 1 -name RemoteMicrophone.app | head -1)
[ -n "$APP" ] || { echo "no simulator build; run xcodebuild build -destination 'platform=iOS Simulator,...' first" >&2; exit 1; }
shoot() {  # shoot <sim-name> <subdir>
  local name="$1" sub="$2" udid
  udid=$(xcrun simctl list devices available | grep -F "$name (" | head -1 | grep -oE '[0-9A-F-]{36}')
  [ -n "$udid" ] || { echo "no simulator named $name" >&2; exit 1; }
  mkdir -p "$OUT/$sub"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl privacy "$udid" grant microphone "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 >/dev/null
  xcrun simctl ui "$udid" appearance light >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$APP"
  xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE" --synthetic-audio --autostart >/dev/null
  sleep 4
  xcrun simctl io "$udid" screenshot "$OUT/$sub/01-listening.png" >/dev/null
  python3 scripts/fake_pc_client.py "$(ipconfig getifaddr en0 2>/dev/null || echo 127.0.0.1)" --seconds 6 > "$OUT/$sub/fake-client.log" 2>&1 &
  sleep 3
  xcrun simctl io "$udid" screenshot "$OUT/$sub/02-streaming.png" >/dev/null
  wait
  xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE" --synthetic-audio --show-settings >/dev/null
  sleep 3
  xcrun simctl io "$udid" screenshot "$OUT/$sub/03-settings.png" >/dev/null
  xcrun simctl terminate "$udid" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  for f in "$OUT/$sub"/*.png; do sips -g pixelWidth -g pixelHeight "$f" | awk -v f="$(basename "$f")" '/pixel/{v[NR]=$2} END{print f, v[2]"x"v[3]}'; done
  tail -1 "$OUT/$sub/fake-client.log"
}
shoot "iPhone 17 Pro Max" iphone
shoot "iPad Pro 13-inch (M5)" ipad
