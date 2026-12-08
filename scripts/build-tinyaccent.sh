#!/usr/bin/env bash
# Builds tinyAccent (../tinyaccent: Ukrainian word stress in context, Apache-2.0) behind its C interface
# (scripts/tinyaccent-ffi) for iPhone + Apple-silicon simulator into TinyAccent.xcframework, and copies its
# open-data model (standard-v2: Wiktionary + Wikipedia, CC BY-SA 4.0, and Apache/MIT datasets) into Resources/.
# Not the extended model: its lexicon's redistribution terms are unclear (tinyAccent's THIRD_PARTY_NOTICES.md).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
src="$here/../tinyaccent"
export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
export IPHONEOS_DEPLOYMENT_TARGET=18.0

# pinned: the commit Hovir was measured and tested with (v0.3.0; Tools/tts-bench/stress_bench.py) and the model's
# SHA-256. tinyAccent has no crate dependencies. Bump together, deliberately, and measure again.
commit=fb205b6b27d07c2c9ef7069a9d08b8fd57d23e2f
model_sha256=4fb128b1fc64302bad24d38e273d5429e0c1a18e4ccc96f00f7ca7e7efc8bda0

[[ -d "$src" ]] || { echo "git clone https://github.com/314rock/TinyAccentor $src && git -C $src checkout $commit"; exit 1; }
cd "$src"
[[ "$(git rev-parse HEAD)" == "$commit" ]] || { echo "tinyaccent is at $(git rev-parse --short HEAD), Hovir pins ${commit:0:7}: git -C $src checkout $commit"; exit 1; }
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || { echo "tinyaccent has uncommitted changes"; exit 1; }
echo "$model_sha256  models/tinyaccent-standard-v2.tacc" | shasum -a 256 -c -

cd "$here/scripts/tinyaccent-ffi"
for t in aarch64-apple-ios aarch64-apple-ios-sim; do
  cargo build --release --locked --target "$t"
done
rm -rf "$here/TinyAccent.xcframework"
xcodebuild -create-xcframework \
  -library target/aarch64-apple-ios/release/libtinyaccent_ffi.a -headers include \
  -library target/aarch64-apple-ios-sim/release/libtinyaccent_ffi.a -headers include \
  -output "$here/TinyAccent.xcframework"
cp "$src/models/tinyaccent-standard-v2.tacc" "$here/Resources/tinyaccent-standard-v2.tacc"
echo "ok: TinyAccent.xcframework + Resources/tinyaccent-standard-v2.tacc"
