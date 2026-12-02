#!/usr/bin/env bash
# Release build to App Store Connect (TestFlight): archive, then export with destination "upload".
# Bump MARKETING_VERSION / CURRENT_PROJECT_VERSION in project.yml first. Needs Xcode signed in (Settings › Accounts)
# and build/ExportOptions.plist (method app-store-connect, destination upload, teamID).
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen -q
rm -rf build/Hovir.xcarchive build/export
xcodebuild archive -project Hovir.xcodeproj -scheme Hovir -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/Hovir.xcarchive -allowProvisioningUpdates 2>&1 | grep -E "error:|ARCHIVE (SUCCEEDED|FAILED)"
xcodebuild -exportArchive -archivePath build/Hovir.xcarchive -exportOptionsPlist build/ExportOptions.plist \
  -exportPath build/export -allowProvisioningUpdates 2>&1 | grep -E "rror|EXPORT (SUCCEEDED|FAILED)|Upload"
