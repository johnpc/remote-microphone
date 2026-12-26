#!/usr/bin/env bash
# Capture Apple Watch App Store screenshots (416x496, Series 10 46 mm) from a paired
# simulator pair: the iPhone sim runs the app with synthetic audio so the watch shows
# a live state via WatchConnectivity; the watch sim is screenshotted in two states.
# Usage: bash scripts/watch_screenshots.sh <out-dir>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=${1:?out dir}; mkdir -p "$OUT/watch"
BUNDLE=com.johncorser.remotemic; WATCH_BUNDLE=com.johncorser.remotemic.watchkitapp
PHONE_TYPE="iPhone 17 Pro"; WATCH_TYPE="Apple Watch Series 10 (46mm)"
PHONE=$(xcrun simctl list devices available | grep -F "$PHONE_TYPE (" | head -1 | grep -oE '[0-9A-F-]{36}')
WATCH=$(xcrun simctl list devices available | grep -F "$WATCH_TYPE (" | head -1 | grep -oE '[0-9A-F-]{36}' || true)
if [ -z "$WATCH" ]; then
  RUNTIME=$(xcrun simctl list runtimes | grep -i watchos | tail -1 | grep -oE 'com.apple.CoreSimulator.SimRuntime.watchOS-[0-9-]+')
  WATCH=$(xcrun simctl create "RM Watch" "$WATCH_TYPE" "$RUNTIME")
fi
xcrun simctl pair "$WATCH" "$PHONE" >/dev/null 2>&1 || true
xcrun simctl boot "$PHONE" 2>/dev/null || true; xcrun simctl boot "$WATCH" 2>/dev/null || true
xcrun simctl bootstatus "$PHONE" -b >/dev/null; xcrun simctl bootstatus "$WATCH" -b >/dev/null
xcrun simctl status_bar "$WATCH" override --time 9:41 >/dev/null 2>&1 || true
APP=$(find DerivedData/Build/Products/Debug-iphonesimulator -maxdepth 1 -name RemoteMicrophone.app | head -1)
WATCH_APP=$(find DerivedData/Build/Products -path "*Debug-watchsimulator/RemoteMicWatch.app" | head -1)
xcrun simctl privacy "$PHONE" grant microphone "$BUNDLE" >/dev/null 2>&1 || true
xcrun simctl install "$PHONE" "$APP"
[ -n "$WATCH_APP" ] && xcrun simctl install "$WATCH" "$WATCH_APP"
xcrun simctl launch --terminate-running-process "$PHONE" "$BUNDLE" --synthetic-audio --autostart >/dev/null
sleep 3
xcrun simctl launch --terminate-running-process "$WATCH" "$WATCH_BUNDLE" >/dev/null
sleep 5
xcrun simctl io "$WATCH" screenshot "$OUT/watch/01-listening.png" >/dev/null
python3 scripts/fake_pc_client.py "$(ipconfig getifaddr en0 2>/dev/null || echo 127.0.0.1)" --seconds 6 > "$OUT/watch/fake-client.log" 2>&1 &
sleep 3
xcrun simctl io "$WATCH" screenshot "$OUT/watch/02-streaming.png" >/dev/null
wait
for f in "$OUT/watch"/*.png; do sips -g pixelWidth -g pixelHeight "$f" | awk -v f="$(basename "$f")" '/pixel/{v[NR]=$2} END{print f, v[2]"x"v[3]}'; done
