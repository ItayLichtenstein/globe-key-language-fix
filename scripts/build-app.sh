#!/usr/bin/env bash
# Builds an app (default GlobeMeter): sandboxed, hardened runtime, ad-hoc signed.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="${1:-GlobeMeter}"
swift build -c release --product "$NAME"

APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/"$NAME" "$APP/Contents/MacOS/"
cp "Resources/$NAME/Info.plist" "$APP/Contents/"
if [ -f "build/art/$NAME.icns" ]; then
    mkdir -p "$APP/Contents/Resources"
    cp "build/art/$NAME.icns" "$APP/Contents/Resources/"
fi

codesign --force --options runtime \
    --entitlements "Resources/$NAME/$NAME.entitlements" \
    --sign - "$APP"

echo "Built $APP"
