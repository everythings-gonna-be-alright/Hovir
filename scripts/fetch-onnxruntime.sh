#!/usr/bin/env bash
# Fetches ONNX Runtime 1.31.1 for iOS (Microsoft's build, from the signed Microsoft.ML.OnnxRuntime NuGet package)
# into Vendor/onnxruntime.xcframework. Not committed: one binary is close to GitHub's 100 MB file limit.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
version=1.31.1
sha256=6871ccbc97f3d5bdb4095a1dcec33aa78d56f6ed8de5980ef5fa1d9f2e7c679a
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

curl -fsSL -o "$tmp/ort.nupkg" \
  "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/$version/microsoft.ml.onnxruntime.$version.nupkg"
echo "$sha256  $tmp/ort.nupkg" | shasum -a 256 -c -
unzip -q "$tmp/ort.nupkg" runtimes/ios/native/onnxruntime.xcframework.zip -d "$tmp"
mkdir -p "$here/Vendor" && rm -rf "$here/Vendor/onnxruntime.xcframework"
unzip -q "$tmp/runtimes/ios/native/onnxruntime.xcframework.zip" -d "$here/Vendor"
rm -rf "$here/Vendor/onnxruntime.xcframework/ios-arm64_x86_64-maccatalyst"
echo "ONNX Runtime $version -> Vendor/onnxruntime.xcframework"
