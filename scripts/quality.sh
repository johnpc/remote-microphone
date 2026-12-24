#!/usr/bin/env bash
# Full local quality gate: line limit, unit tests + coverage, release build.
set -euo pipefail
cd "$(dirname "$0")/.."
SCHEME="RemoteMicrophone"
DESTINATION="${RM_DESTINATION:-platform=iOS Simulator,name=iPhone 17 Pro}"
RESULT="TestResults.xcresult"

echo "▶ [1/3] Source file line limit (≤300)"
bash scripts/check_file_lines.sh

echo "▶ [2/3] Unit tests + coverage"
rm -rf "$RESULT"
xcodebuild test -project RemoteMicrophone.xcodeproj -scheme "$SCHEME" -destination "$DESTINATION" \
  -derivedDataPath DerivedData -enableCodeCoverage YES -resultBundlePath "$RESULT" -quiet
xcrun xccov view --report --json "$RESULT" > coverage.json
python3 scripts/coverage_check.py coverage.json

echo "▶ [3/3] Release build"
xcodebuild build -project RemoteMicrophone.xcodeproj -scheme "$SCHEME" -configuration Release \
  -destination "$DESTINATION" -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO -quiet
echo "✅ Quality gate passed"
