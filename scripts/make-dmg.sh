#!/usr/bin/env bash
# Builds FnSwitcher.app and packs it into a disk image with a
# drag-to-Applications window: build/FnSwitcher-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

swift scripts/render-art.swift build/art
iconutil -c icns build/art/FnSwitcher.iconset -o build/art/FnSwitcher.icns
scripts/build-app.sh FnSwitcher

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/FnSwitcher/Info.plist)
VOLUME="FnSwitcher"
STAGE=build/dmg-stage
RW=build/FnSwitcher-rw.dmg
DMG="build/FnSwitcher-$VERSION.dmg"

rm -rf "$STAGE" "$RW" "$DMG"
mkdir -p "$STAGE/.background"
cp -R build/FnSwitcher.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp build/art/background.png "$STAGE/.background/background.png"

hdiutil create -quiet -volname "$VOLUME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -size 20m "$RW"
DEVICE=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | awk '/Apple_HFS/ {print $1}')
MOUNT="/Volumes/$VOLUME"

# Window layout: icon view, background picture, app on the left, Applications on the right.
osascript <<OSA
tell application "Finder"
    tell disk "$VOLUME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set bounds of container window to {200, 120, 800, 548}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 112
        set background picture of opts to file ".background:background.png"
        set position of item "FnSwitcher.app" of container window to {150, 180}
        set position of item "Applications" of container window to {450, 180}
        update without registering applications
        delay 1
        close
    end tell
end tell
OSA

sync
hdiutil detach -quiet "$DEVICE"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
rm -f "$RW"
echo "Built $DMG"
