#!/usr/bin/env python3
"""Fail unless app-target line coverage from `xccov --json` is >= THRESHOLD."""
import json
import sys

THRESHOLD = 80.0
# Thin wrappers over AVFoundation / Network / UIKit that need real hardware or
# a window to exercise; everything that can be pure is, and is covered.
EXCLUDED_SUFFIXES = (
    "App.swift", "View.swift", "Views.swift", "MicStore.swift", "StreamPipeline.swift",
    "MicrophoneCapture.swift", "AudioSessionConfig.swift", "MediaSender.swift",
)


def main(path: str) -> int:
    report = json.load(open(path))
    target = next((t for t in report["targets"] if t["name"].startswith("RemoteMicrophone.app")), None)
    if target is None:
        print("::error::RemoteMicrophone.app target not found in coverage report")
        return 1
    covered = executable = 0
    for file in target["files"]:
        if file["name"].endswith(EXCLUDED_SUFFIXES):
            continue
        covered += file["coveredLines"]
        executable += file["executableLines"]
        pct = 100 * file["coveredLines"] / max(1, file["executableLines"])
        print(f"{pct:6.1f}%  {file['name']}")
    total = 100 * covered / max(1, executable)
    print(f"\nTotal (logic files): {total:.1f}%  (threshold {THRESHOLD}%)")
    if total < THRESHOLD:
        print(f"::error::coverage {total:.1f}% is below {THRESHOLD}%")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
