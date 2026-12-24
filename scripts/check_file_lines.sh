#!/usr/bin/env bash
# One file = one purpose: no Swift source may exceed 300 lines.
set -euo pipefail
cd "$(dirname "$0")/.."
limit=300
status=0
while IFS= read -r file; do
  lines=$(wc -l < "$file")
  if [ "$lines" -gt "$limit" ]; then
    echo "::error file=$file::$lines lines (limit $limit)"
    status=1
  fi
done < <(find RemoteMicrophone RemoteMicrophoneTests -name '*.swift')
exit $status
