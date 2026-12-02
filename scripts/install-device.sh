#!/usr/bin/env bash
# Debug build on the iPhone: regenerate the project, build, install, and optionally launch with env variables.
# Usage: scripts/install-device.sh [ENV=VALUE ...]     e.g. scripts/install-device.sh HOVIR_TOUR=1
# The device: $HOVIR_DEVICE, else the first connected iPhone devicectl lists.
set -euo pipefail
cd "$(dirname "$0")/.."
device=${HOVIR_DEVICE:-$(xcrun devicectl list devices 2>/dev/null \
  | grep -E 'physical *$' | grep -E 'available|connected' | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}' | head -1)}
[[ -n $device ]] || { echo "no iPhone connected (set HOVIR_DEVICE)"; exit 1; }
xcodegen -q
xcodebuild -project Hovir.xcodeproj -scheme Hovir -configuration Debug -destination "id=$device" \
  -derivedDataPath build/dd -allowProvisioningUpdates build 2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)"
xcrun devicectl device install app --device "$device" build/dd/Build/Products/Debug-iphoneos/Hovir.app 2>&1 \
  | grep -E "App installed|rror" | head -3
if [[ $# -gt 0 ]]; then
  env=$(printf '"%s":"%s",' $(for kv in "$@"; do echo "${kv%%=*}" "${kv#*=}"; done)); env="{${env%,}}"
  xcrun devicectl device process launch --device "$device" --terminate-existing --environment-variables "$env" \
    com.mju5bgnrys.hovir 2>&1 | tail -1
fi
