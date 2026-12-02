#!/usr/bin/env bash
# Unit tests in the simulator: all of them, or only the suites named (the usual way: just the feature's suites).
# Usage: scripts/test.sh [Suite ...]     e.g. scripts/test.sh ListeningQueueTests ReadingSessionTests
set -euo pipefail
cd "$(dirname "$0")/.."
sim=${HOVIR_SIMULATOR:-$(xcrun simctl list devices available | awk -F'[()]' '/iPhone 1[6-9] Pro \(/ {print $2; exit}')}
only=(); for s in "$@"; do only+=("-only-testing:HovirTests/$s"); done
xcodegen -q
xcodebuild test -project Hovir.xcodeproj -scheme Hovir -destination "id=$sim" -derivedDataPath build/sim "${only[@]}" 2>&1 \
  | grep -E "✘|error:|Test run with|TEST (SUCCEEDED|FAILED)"
