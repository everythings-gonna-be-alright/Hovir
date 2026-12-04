#!/usr/bin/env bash
# Raw App Store screenshots of the five screens, in one language, from the simulator (Debug build installed):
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

shot() {  # name, wait, then env pairs
  local name=$1 wait=$2; shift 2
  xcrun simctl terminate "$sim" $app 2>/dev/null || true
  env_args=()
  for kv in "$@"; do env_args+=("SIMCTL_CHILD_$kv"); done
  env ${env_args[@]+"${env_args[@]}"} SIMCTL_CHILD_HOVIR_SHOTS="${SHOTS:-1}" SIMCTL_CHILD_HOVIR_DEMO_LANG="$lang" \
    xcrun simctl launch "$sim" $app -AppleLanguages "($apple)" -AppleLocale "$locale" >/dev/null
  sleep "$wait"
  xcrun simctl io "$sim" screenshot "$out/$name.png" >/dev/null 2>&1
  echo "$out/$name.png"
}

SHOTS=empty shot 01-privacy 10
shot 02-listen 9 HOVIR_LISTEN_ARTICLE=$lang
shot 05-translation 10 HOVIR_DEMO_FEED=$lang
# the keyboard types in the page's language (both Hovir keyboards set to it, whichever the simulator shows)
printf '%s' "$lang" > "$group/debug-lang"
printf '%s' "$lang" > "$group/keyboard-primary.txt"
printf '%s' "$lang" > "$group/keyboard-secondary.txt"
typing=$(python3 -I -c "
import re,sys
src=open('$(dirname "$0")/../../App/Debug/DemoContent.swift').read()
blk=src[src.index('\"$lang\": DemoContent('):]
print(re.search(r'\],\s*\"([^\"]*)\"\),\s*reminder', blk).group(1))")
shot 06-keyboard 9 "HOVIR_KB_PREVIEW=$typing"
rm -f "$group/debug-lang" "$group/keyboard-primary.txt" "$group/keyboard-secondary.txt"
shot 07-history 7 HOVIR_TAB=history HOVIR_DEMO_HISTORY=$lang
