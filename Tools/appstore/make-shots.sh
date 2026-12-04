#!/usr/bin/env bash
# App Store screenshots for every language, in parallel: one simulator per language (clones of a prepared one),
# the five raw screens each (capture-shots.sh), then the framed images with headlines (frame-shots.py).
#
#   Tools/appstore/make-shots.sh                      # all: en uk es it pt fr de
#   Tools/appstore/make-shots.sh es fr                # some
#   JOBS=4 Tools/appstore/make-shots.sh               # simulators at once (default 3: each takes ~1.5 GB)
#   KEEP=1 ...                                        # keep the clones for next time (faster)
#   NO_BUILD=1 ...                                    # the Debug build already in build/dd
#
# Out: Tools/appstore/shots/raw/<lang>/*.png (the app) and shots/final/<lang>/*.png (1206 × 2622, for the store);
# then Tools/appstore/asc_screenshots.py uploads them.
#
# The base simulator (HOVIR_SIM, an iPhone 17 Pro) must be prepared once, by hand: the Hovir keyboard added in
# Settings › General › Keyboard with Allow Full Access on, the app opened once, and the language groups the pages
# show downloaded (HOVIR_DOWNLOAD_MODEL=en-es-it-pt, then fr-de). Clones copy all of that.
set -euo pipefail
cd "$(dirname "$0")/../.."
base=${HOVIR_SIM:-7CFA23C4-7EBD-4442-BFD8-FA18FC682513}
jobs=${JOBS:-3}
langs=("$@"); [[ ${#langs[@]} -gt 0 ]] || langs=(en uk es it pt fr de)
[[ ${1:-} == --one ]] && langs=("$2")
app=build/dd/Build/Products/Debug-iphonesimulator/Hovir.app
log=Tools/appstore/shots/logs; mkdir -p "$log"
one=""; if [[ ${1:-} == --one ]]; then one=$2; fi

if [[ -z $one && -z ${NO_BUILD:-} ]]; then
  echo "building (Debug, simulator)…"
  xcodegen -q
  xcodebuild -project Hovir.xcodeproj -scheme Hovir -destination "id=$base" -derivedDataPath build/dd \
    CODE_SIGN_IDENTITY=- build -quiet 2>&1 | grep -E "error:" | grep -v "exit code 0" || true
fi
if [[ -z $one ]]; then
  xcrun simctl boot "$base" 2>/dev/null || true
  xcrun simctl install "$base" "$app"
  xcrun simctl shutdown "$base" 2>/dev/null || true   # a clone needs its source shut down
fi

# one clone per language ("Hovir shots <lang>"), made fresh from the base unless KEEP left one
clone() {
  local lang=$1 name="Hovir shots $1" id
  id=$(xcrun simctl list devices | awk -v n="$name" -F'[()]' 'index($0, n" (") {print $2; exit}')
  if [[ -n $id && -z ${KEEP:-} ]]; then xcrun simctl delete "$id"; id=""; fi
  if [[ -z $id ]]; then id=$(xcrun simctl clone "$base" "$name"); else xcrun simctl install "$id" "$app" 2>/dev/null || true; fi
  echo "$id"
}

run() {
  local lang=$1 id
  id=$(clone "$lang")
  xcrun simctl boot "$id" 2>/dev/null || true
  xcrun simctl bootstatus "$id" -b >/dev/null
  sleep 5   # SpringBoard settles a moment after "booted"
  [[ -n ${KEEP:-} ]] && xcrun simctl install "$id" "$app"
  # waits grow with the simulators running at once
  if ONLY="01-privacy 02-listen 05-translation 07-history" HOVIR_SIM=$id WAIT_SCALE=$(awk "BEGIN { print 1 + 0.35 * ($jobs - 1) }") Tools/appstore/capture-shots.sh "$lang" > "$log/$lang.log" 2>&1; then echo "  ✓ $lang"; else echo "  ✗ $lang (see $log/$lang.log)"; fi
  xcrun simctl shutdown "$id" 2>/dev/null || true
  [[ -n ${KEEP:-} ]] || xcrun simctl delete "$id"
}

# a single language (run by xargs below): capture it and stop
if [[ -n $one ]]; then run "$one"; exit 0; fi

echo "capturing ${langs[*]} ($jobs at a time)…"
# xargs -P runs this script once per language (--one), a few at a time (macOS's bash 3.2 has no `wait -n`)
printf '%s\n' "${langs[@]}" | NO_BUILD=1 xargs -P "$jobs" -I{} "$0" --one {}

# the keyboard: on the base simulator, one language after another. A clone loses the keyboard's Full Access (as
# a reinstall does on a phone), and without it the keyboard can't read which language to type in.
echo "keyboards (on the base simulator)…"
xcrun simctl boot "$base" 2>/dev/null || true
xcrun simctl bootstatus "$base" -b >/dev/null
for lang in "${langs[@]}"; do
  if ONLY=06-keyboard HOVIR_SIM=$base Tools/appstore/capture-shots.sh "$lang" > "$log/$lang-keyboard.log" 2>&1
  then echo "  ✓ $lang"; else echo "  ✗ $lang (see $log/$lang-keyboard.log)"; fi
done

echo "framing…"
rm -rf "${langs[@]/#/Tools/appstore/shots/final/}"
python3 -I Tools/appstore/frame-shots.py "${langs[@]}" > "$log/frame.log"
for lang in "${langs[@]}"; do
  n=$(ls Tools/appstore/shots/final/"$lang"/*.png 2>/dev/null | wc -l | tr -d ' ')
  echo "  $lang: $n framed"
done
echo "upload: python3 -I Tools/appstore/asc_screenshots.py <version> [--apply]"
