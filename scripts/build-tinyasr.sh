#!/usr/bin/env bash
# Builds tinyasr (../tinyasr) for iPhone + Apple-silicon simulator, packs TinyASR.xcframework,
# and unpacks the en-ru-uk model + Silero VAD into Resources/.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
src="$here/../tinyasr"
export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
export IPHONEOS_DEPLOYMENT_TARGET=18.0

cd "$src"
for t in aarch64-apple-ios aarch64-apple-ios-sim; do
  cargo build --release --features c-api --target "$t"
done

rm -rf "$here/TinyASR.xcframework"
xcodebuild -create-xcframework \
  -library target/aarch64-apple-ios/release/libtinyasr.a -headers include \
  -library target/aarch64-apple-ios-sim/release/libtinyasr.a -headers include \
  -output "$here/TinyASR.xcframework"

mkdir -p "$here/Resources"
gunzip -c models/en-ru-uk.tzf.gz > "$here/Resources/en-ru-uk.tzf"
gunzip -c models/silero_vad.onnx.gz > "$here/Resources/silero_vad.onnx"
echo "ok: TinyASR.xcframework + Resources/"
