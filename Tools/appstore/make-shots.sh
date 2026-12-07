#!/usr/bin/env bash
# App Store screenshots for every language, one simulator at a time (no clones, nothing in parallel): the iPhone,
# the iPhone Duo and the iPad mini, the five screens on each (capture-shots.sh); then the iPhone's framed with
# their headlines (frame-shots.py).
#
#   Tools/appstore/make-shots.sh                          # all languages, all three simulators
#   Tools/appstore/make-shots.sh es fr                    # some languages
#   DEVICES="duo ipad-mini" Tools/appstore/make-shots.sh  # some simulators: iphone, duo, ipad-mini
#   NO_BUILD=1 ...                                        # the Debug build already in build/dd
#
# Out: Tools/appstore/shots/raw/<lang>/*.png (the iPhone), shots/raw/duo/<lang>/, shots/raw/ipad-mini/<lang>/
# (the app as it is there: iPhone-only, so in its iPhone window on the iPad), and shots/final/<lang>/*.png
# (1206 × 2622, the iPhone's framed for the store); then Tools/appstore/asc_screenshots.py uploads those.
#
# The simulators (HOVIR_SIM: iPhone 17 Pro, HOVIR_DUO_SIM: Hovir Duo, HOVIR_IPAD_SIM: iPad mini (A20 Pro)) are
# prepared once, by hand: the app opened once and the language groups the pages show downloaded
# (HOVIR_DOWNLOAD_MODEL=en-es-it-pt, then fr-de); for the keyboard shot, the Hovir keyboard added in Settings ›
# General › Keyboard with Allow Full Access on. A simulator without the keyboard gets no keyboard shot.
set -euo pipefail
cd "$(dirname "$0")/../.."
langs=("$@"); [[ ${#langs[@]} -gt 0 ]] || langs=(en uk es it pt fr de)
read -r -a devices <<< "${DEVICES:-iphone duo ipad-mini}"
app=build/dd/Build/Products/Debug-iphonesimulator/Hovir.app
shots=Tools/appstore/shots
log=$shots/logs; mkdir -p "$log"

sim_of() {
  case $1 in
    iphone) echo "${HOVIR_SIM:-7CFA23C4-7EBD-4442-BFD8-FA18FC682513}" ;;
    duo) echo "${HOVIR_DUO_SIM:-ECBC890A-094C-4A3B-80BD-DD23185FF2BD}" ;;
    ipad-mini) echo "${HOVIR_IPAD_SIM:-E35FB89B-E0A5-43F9-8C4A-B919CF469923}" ;;
    *) echo "unknown simulator '$1' (iphone, duo, ipad-mini)" >&2; exit 2 ;;
  esac
}
# the iPhone's where frame-shots.py reads them; the others in a folder of their own
raw_of() { if [[ $1 == iphone ]]; then echo "$shots/raw/$2"; else echo "$shots/raw/$1/$2"; fi; }
booted() { xcrun simctl list devices | grep -q "($1) (Booted)"; }
# the Hovir keyboard added in that simulator's Settings
has_keyboard() {
  plutil -p "$HOME/Library/Developer/CoreSimulator/Devices/$1/data/Library/Preferences/.GlobalPreferences.plist" \
    2>/dev/null | grep -q 'com.mju5bgnrys.hovir.keyboard'
}

for d in "${devices[@]}"; do sim_of "$d" >/dev/null; done   # a misspelt name stops it before the build

if [[ -z ${NO_BUILD:-} ]]; then
  echo "building (Debug, simulator)…"
  xcodegen -q
  xcodebuild -project Hovir.xcodeproj -scheme Hovir -destination "id=$(sim_of "${devices[0]}")" -derivedDataPath build/dd \
    CODE_SIGN_IDENTITY=- build -quiet 2>&1 | grep -E "error:" | grep -v "exit code 0" || true
fi

for d in "${devices[@]}"; do
  sim=$(sim_of "$d")
  # left as found: one booted here is shut down after its turn (one simulator running at a time)
  was_booted=""; booted "$sim" && was_booted=1
  if [[ -z $was_booted ]]; then
    xcrun simctl boot "$sim"
    xcrun simctl bootstatus "$sim" -b >/dev/null
    sleep 5   # SpringBoard settles a moment after "booted"
  fi
  xcrun simctl install "$sim" "$app"
  screens="01-privacy 02-listen 05-translation 06-keyboard 07-history"
  has_keyboard "$sim" || screens=${screens/06-keyboard /}
  echo "$d ($screens)…"
  for lang in "${langs[@]}"; do
    if ONLY=$screens HOVIR_SIM=$sim Tools/appstore/capture-shots.sh "$lang" "$(raw_of "$d" "$lang")" > "$log/$d-$lang.log" 2>&1
    then echo "  ✓ $lang"; else echo "  ✗ $lang (see $log/$d-$lang.log)"; fi
  done
  [[ -n $was_booted ]] || xcrun simctl shutdown "$sim" 2>/dev/null || true
done

# the store's images: the iPhone's
if [[ " ${devices[*]} " == *" iphone "* ]]; then
  echo "framing…"
  rm -rf "${langs[@]/#/$shots/final/}"
  python3 -I Tools/appstore/frame-shots.py "${langs[@]}" > "$log/frame.log"
  for lang in "${langs[@]}"; do
    n=$(ls "$shots/final/$lang"/*.png 2>/dev/null | wc -l | tr -d ' ')
    echo "  $lang: $n framed"
  done
  echo "upload: python3 -I Tools/appstore/asc_screenshots.py <version> [--apply]"
fi
