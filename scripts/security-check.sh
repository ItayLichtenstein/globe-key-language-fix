#!/usr/bin/env bash
# Checks the security claims in SECURITY.md against the source and the built
# apps. Runs in CI on every push; fails loudly on the first broken claim.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok:   $*"; }

# 1. No third-party dependencies.
if grep -q "\.package(" Package.swift; then fail "Package.swift declares a dependency"; fi
pass "no third-party dependencies"

# 2. No networking code anywhere.
if grep -rnE "URLSession|NSURLConnection|NWConnection|import Network|CFSocket|socket\(|getaddrinfo" Sources/; then
    fail "networking API found"
fi
pass "no networking APIs in Sources/"

# 3. FnFix writes no files.
if grep -rnE "FileManager|FileHandle|fopen|\.write\(to|createFile" Sources/FnFix/; then
    fail "file-writing API found in FnFix"
fi
pass "FnFix has no file-writing code"

if [ "${1:-}" = --source-only ]; then echo "All source checks passed."; exit 0; fi

# 4. Built apps: sandbox is the only entitlement, hardened runtime is on,
#    and they link only system libraries.
for app in GlobeMeter FnFix; do
    [ -d "build/$app.app" ] || scripts/build-app.sh "$app" >/dev/null
    bin="build/$app.app/Contents/MacOS/$app"

    ents=$(codesign -d --entitlements - --xml "build/$app.app" 2>/dev/null | plutil -convert json -o - -)
    [ "$ents" = '{"com.apple.security.app-sandbox":true}' ] || fail "$app entitlements: $ents"
    pass "$app: only entitlement is the App Sandbox"

    info=$(codesign -dv "build/$app.app" 2>&1)
    [[ "$info" == *"flags="*"runtime"* ]] || fail "$app: hardened runtime off"
    pass "$app: hardened runtime on"

    libs=$(otool -arch all -L "$bin" | awk '/^[[:space:]]/ {print $1}')
    if grep -vE "^(/System/Library/|/usr/lib/)" <<<"$libs"; then
        fail "$app links a non-system library"
    fi
    pass "$app: links only system libraries"

    [ "$app" != FnFix ] || lipo "$bin" -verify_arch arm64 x86_64 || fail "FnFix must run on Apple silicon and Intel"
done

echo "All security checks passed."
