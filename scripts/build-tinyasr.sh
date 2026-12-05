#!/usr/bin/env bash
# Builds tinyasr (../tinyasr) for iPhone + Apple-silicon simulator, packs TinyASR.xcframework, unpacks the en-ru-uk
# model + Silero VAD into Resources/, and builds the keyboard's WebAssembly into Keyboard/Web/.
# Hovir's patches (scripts/tinyasr-patches/*.patch) are applied to a copy of the pinned checkout (which stays clean);
# the libraries and the WebAssembly are built from that copy. Needs the wasm32-unknown-unknown Rust target.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
src="$here/../tinyasr"
export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
export IPHONEOS_DEPLOYMENT_TARGET=18.0

# pinned: the tinyasr commit Hovir was built and tested with, its Cargo.lock (--locked: crate versions and their
# checksums as recorded), and the models' SHA-256. Bump these together, deliberately.
commit=5144cc9dc6251fc6f451d59f3431e1664ab07fc3   # tinyasr 7
model_sha256=5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53
vad_sha256=4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13   # Silero VAD v6
wasm_sha256=5cb3bdbcdb5bda57c7cce99320875cfc8c263ba59690bb2f5dc3d30327153b9c
wasm_relaxed_sha256=aa77e7546850d72b02d0b51b1595347cbac09bd838b143000e8d9d9910ecf18b
lid_wasm_sha256=84564da948277b663bacb118e96849f2eef4dbc1c35567324d31abde783550d1   # tinylid: spoken language ID (60 languages)
lid_model_sha256=bdbe2aa4284e50a3e925e9d691288dfc1a5e30ae17a4239683029a191ba773c5

cd "$src"
[[ "$(git rev-parse HEAD)" == "$commit" ]] || { echo "tinyasr is at $(git rev-parse --short HEAD), Hovir pins ${commit:0:7}: git -C $src checkout $commit"; exit 1; }
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || { echo "tinyasr has uncommitted changes"; exit 1; }
echo "$model_sha256  models/en-ru-uk.tzf.gz" | shasum -a 256 -c -
echo "$vad_sha256  models/silero_vad.onnx.gz" | shasum -a 256 -c -
echo "$wasm_sha256  web/tinyasr.wasm" | shasum -a 256 -c -
echo "$wasm_relaxed_sha256  web/tinyasr-relaxed.wasm" | shasum -a 256 -c -
echo "$lid_wasm_sha256  web/tinylid.wasm" | shasum -a 256 -c -
echo "$lid_model_sha256  models/tinylid.bin.gz" | shasum -a 256 -c -
# the pinned source checked; now a copy with Hovir's patches, built from there
build="$src/target/hovir-patched"
rm -rf "$build"; mkdir -p "$build"
git archive HEAD | tar -x -C "$build"
cp Cargo.lock "$build/"   # not in tinyasr's git; --locked holds the build to it
for p in "$here"/scripts/tinyasr-patches/*.patch; do
  patch -d "$build" -p1 --forward --quiet < "$p"
  echo "patched: $(basename "$p")"
done
cd "$build"
for t in aarch64-apple-ios aarch64-apple-ios-sim; do
  cargo build --release --locked --features c-api --target "$t"
done

rm -rf "$here/TinyASR.xcframework"
xcodebuild -create-xcframework \
  -library target/aarch64-apple-ios/release/libtinyasr.a -headers include \
  -library target/aarch64-apple-ios-sim/release/libtinyasr.a -headers include \
  -output "$here/TinyASR.xcframework"

mkdir -p "$here/Resources"
gunzip -c "$src/models/en-ru-uk.tzf.gz" > "$here/Resources/en-ru-uk.tzf"
gunzip -c "$src/models/silero_vad.onnx.gz" > "$here/Resources/silero_vad.onnx"
# language ID for translation pairs whose two languages are in different models (the app runs it in WebKit)
gunzip -c "$src/models/tinylid.bin.gz" > "$here/Resources/tinylid.bin"
cp "$src/web/tinylid.wasm" "$here/Resources/tinylid.wasm"
# the keyboard runs tinyasr as WebAssembly (single-threaded builds; "relaxed": relaxed SIMD where WebKit has it),
# built from the patched copy as tinyasr's web/build.sh builds them (its committed .wasm files lack the patches)
(cd web/wasm
 RUSTFLAGS="-C target-feature=+simd128" cargo build --release --target wasm32-unknown-unknown
 RUSTFLAGS="-C target-feature=+simd128,+relaxed-simd" cargo build --release --target wasm32-unknown-unknown \
   --target-dir target/relaxed
 cp target/wasm32-unknown-unknown/release/tinyasr_web.wasm "$here/Keyboard/Web/tinyasr.wasm"
 cp target/relaxed/wasm32-unknown-unknown/release/tinyasr_web.wasm "$here/Keyboard/Web/tinyasr-relaxed.wasm")
echo "ok: TinyASR.xcframework + Resources/ + Keyboard/Web/*.wasm"
