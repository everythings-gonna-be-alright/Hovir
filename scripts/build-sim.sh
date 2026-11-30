#!/usr/bin/env bash
# Full simulator build: tinyasr xcframework -> Xcode project -> Hovir.app (logs to build/build.log).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
{
  ./scripts/build-tinyasr.sh
  xcodegen generate
  xcodebuild -project Hovir.xcodeproj -scheme Hovir -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd \
    CODE_SIGN_IDENTITY=- build 2>&1 | grep -E "error:|warning: .*(Hovir|Keyboard)|BUILD (SUCCEEDED|FAILED)" || true
} > build/build.log 2>&1
tail -20 build/build.log
