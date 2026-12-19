#!/usr/bin/env bash
# Builds an app (default GlobeMeter): sandboxed, hardened runtime, signed.
#
# Signing: with SIGN_IDENTITY (and SIGN_KEYCHAIN) set, or a local keychain at
# ~/.fnfix-signing, the app is signed with the project's self-signed
# certificate. Its identity stays the same across versions, so macOS keeps the
# Input Monitoring and Accessibility permissions after an update. Without it,
# the app is ad-hoc signed (fine for development).
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="${1:-GlobeMeter}"
# One app for both Apple silicon and Intel Macs: build each, then join them.
BINS=()
for ARCH in arm64 x86_64; do
    swift build -c release --product "$NAME" --arch "$ARCH"
    BINS+=("$(swift build -c release --product "$NAME" --arch "$ARCH" --show-bin-path)/$NAME")
done

APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/$NAME"
cp "Resources/$NAME/Info.plist" "$APP/Contents/"
for LPROJ in "Resources/$NAME"/*.lproj; do
    [ -d "$LPROJ" ] || continue
    mkdir -p "$APP/Contents/Resources"
    cp -R "$LPROJ" "$APP/Contents/Resources/"
done
if [ -f "build/art/$NAME.icns" ]; then
    mkdir -p "$APP/Contents/Resources"
    cp "build/art/$NAME.icns" "$APP/Contents/Resources/"
fi

LOCAL="$HOME/.fnfix-signing"
if [ -z "${SIGN_IDENTITY:-}" ] && [ -f "$LOCAL/fnfix.keychain-db" ]; then
    SIGN_KEYCHAIN="$LOCAL/fnfix.keychain-db"
    security unlock-keychain -p "$(cat "$LOCAL/keychain-password")" "$SIGN_KEYCHAIN"
    SIGN_IDENTITY="FnFix Self-Signed"
fi
SIGN_ARGS=(--sign -)
if [ -n "${SIGN_IDENTITY:-}" ]; then
    SIGN_ARGS=(--sign "$SIGN_IDENTITY" --keychain "$SIGN_KEYCHAIN")
fi
codesign --force --options runtime \
    --entitlements "Resources/$NAME/$NAME.entitlements" \
    "${SIGN_ARGS[@]}" "$APP"

echo "Built $APP"
