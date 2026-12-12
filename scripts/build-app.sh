#!/usr/bin/env bash
# Builds GlobeMeter.app: sandboxed, hardened runtime, ad-hoc signed.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product GlobeMeter

APP=build/GlobeMeter.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/GlobeMeter "$APP/Contents/MacOS/"
cp Resources/GlobeMeter/Info.plist "$APP/Contents/"

codesign --force --options runtime \
    --entitlements Resources/GlobeMeter/GlobeMeter.entitlements \
    --sign - "$APP"

echo "Built $APP"
