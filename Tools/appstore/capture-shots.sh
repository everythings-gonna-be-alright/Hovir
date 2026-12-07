#!/usr/bin/env bash
# Raw App Store screenshots of the five screens, in one language, from the simulator (Debug build installed).
# ONLY="01-privacy 07-history": just those (make-shots.sh leaves out the keyboard where it isn't added).
#   Tools/appstore/capture-shots.sh es [out-dir]      (en, uk, es, it, pt, fr, de)
# 01 main screen, 02 the player, 05 a conversation, 06 the keyboard in a chat, 07 History. Light mode, 9:41.
# The keyboard shot needs the Hovir keyboard added in the simulator's Settings and Full Access on.
set -euo pipefail
lang=$1
out=${2:-$(dirname "$0")/shots/raw/$lang}
sim=${HOVIR_SIM:-7CFA23C4-7EBD-4442-BFD8-FA18FC682513}
app=com.mju5bgnrys.hovir
case $lang in pt) apple="pt-BR"; locale=pt_BR;; uk) apple=uk; locale=uk_UA;; *) apple=$lang; locale=${lang}_$(echo "$lang" | tr a-z A-Z);; esac
mkdir -p "$out"
xcrun simctl ui "$sim" appearance light
xcrun simctl status_bar "$sim" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 >/dev/null
group=$(xcrun simctl get_app_container "$sim" $app groups | awk '/group.com.mju5bgnrys.hovir/ {print $2}')

want() { [[ -z ${ONLY:-} || " $ONLY " == *" $1 "* ]]; }

# a simulator with two screens (iPhone Duo: the large inner one and the outer one) has simctl ask which: each is
# taken, and the one the app is on (not blank) is the shot (folded: the outer; open: the inner); if both show it,
# the smaller is kept as <name>-outer
displays=$(xcrun simctl io "$sim" screenshot /dev/null 2>&1 | awk '/--display=/ { split($1, a, "="); split($NF, s, "x"); print s[1] * s[2], a[2] }' | sort -rn | awk '{ print $2 }' | tr '\n' ' ' || true)
[[ -n $displays ]] || displays=main   # one screen: no --display

shot() {  # name, wait, then env pairs
  local name=$1 wait=$2; shift 2
  [[ $name == warmup ]] || want "$name" || return 0
  xcrun simctl terminate "$sim" $app 2>/dev/null || true
  env_args=()
  for kv in "$@"; do env_args+=("SIMCTL_CHILD_$kv"); done
  # a freshly booted (cloned) simulator can refuse the first launches: a few tries
  # (several booting at once: up to a minute)
  local err=""
  for try in $(seq 1 15); do
    if err=$(env ${env_args[@]+"${env_args[@]}"} SIMCTL_CHILD_HOVIR_SHOTS="${SHOTS:-1}" SIMCTL_CHILD_HOVIR_DEMO_LANG="$lang" SIMCTL_CHILD_HOVIR_SKIP_TOUR=1 \
       xcrun simctl launch "$sim" $app -AppleLanguages "($apple)" -AppleLocale "$locale" 2>&1 >/dev/null); then break; fi
    [[ $try == 15 ]] && { echo "couldn't launch the app for $name: $err" >&2; exit 1; }
    # a clone sometimes won't start the app at all ("No such process"): restarted once, halfway
    if [[ $try == 7 ]]; then
      echo "  $name: restarting the simulator ($err)" >&2
      xcrun simctl shutdown "$sim" 2>/dev/null || true
      xcrun simctl boot "$sim"; xcrun simctl bootstatus "$sim" -b >/dev/null; sleep 5
      xcrun simctl status_bar "$sim" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 >/dev/null
    fi
    sleep 4
  done
  # WAIT_SCALE: longer waits on a busy Mac
  sleep "$(awk "BEGIN { print $wait * ${WAIT_SCALE:-1} }")"
  [[ $name == warmup ]] && return
  # a blank screen (the app still drawing, on a busy Mac) is a small file (~70 KB, a real screen 270 KB and
  # up): taken again a little later
  local shown=() d f
  for try in 1 2 3 4; do
    shown=()
    for d in $displays; do   # largest first
      f="$out/$name.screen-$d.png"
      if [[ $d == main ]]; then arg=(); else arg=(--display="$d"); fi
      xcrun simctl io "$sim" screenshot ${arg[@]+"${arg[@]}"} "$f" >/dev/null 2>&1 || true
      if [[ -f $f ]] && (( $(stat -f%z "$f") > 150000 )); then shown+=("$f"); else rm -f "$f"; fi
    done
    (( ${#shown[@]} > 0 )) && break
    echo "  $name: blank, again" >&2
    sleep 4
  done
  (( ${#shown[@]} > 0 )) || { echo "  $name: blank on every screen" >&2; return 0; }
  mv "${shown[0]}" "$out/$name.png"; echo "$out/$name.png"
  if (( ${#shown[@]} > 1 )); then mv "${shown[1]}" "$out/$name-outer.png"; echo "$out/$name-outer.png"; fi
  rm -f "$out/$name".screen-*.png
}

# the keyboard types in the page's language (both Hovir keyboards set to it, whichever the simulator shows):
# set before anything opens it, the warm-up included
printf '%s' "$lang" > "$group/debug-lang"
printf '%s' "$lang" > "$group/keyboard-primary.txt"
printf '%s' "$lang" > "$group/keyboard-secondary.txt"
trap 'rm -f "$group/debug-lang" "$group/keyboard-primary.txt" "$group/keyboard-secondary.txt"' EXIT

# warm-up: the first launches of a fresh (cloned) simulator are slow, and the keyboard loads slowly the first
# time; one launch with the keyboard up, not kept
if want 06-keyboard; then shot warmup 15 HOVIR_KB_PREVIEW=1; else shot warmup 12; fi

SHOTS=empty shot 01-privacy 10
shot 02-listen 12 HOVIR_LISTEN_ARTICLE=$lang
shot 05-translation 10 HOVIR_DEMO_FEED=$lang
typing=""
want 06-keyboard && typing=$(python3 -I -c "
import re,sys
src=open('$(dirname "$0")/../../App/Debug/DemoContent.swift').read()
blk=src[src.index('\"$lang\": DemoContent('):]
print(re.search(r'\],\s*\"([^\"]*)\"\),\s*reminder', blk).group(1))")
shot 06-keyboard 9 "HOVIR_KB_PREVIEW=$typing"
shot 07-history 7 HOVIR_TAB=history HOVIR_DEMO_HISTORY=$lang
