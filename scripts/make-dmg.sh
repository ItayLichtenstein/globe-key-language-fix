#!/usr/bin/env bash
# Builds FnFix.app and packs it into a disk image with a
# drag-to-Applications window: build/FnFix-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

swift scripts/render-art.swift build/art
iconutil -c icns build/art/FnFix.iconset -o build/art/FnFix.icns
scripts/build-app.sh FnFix

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/FnFix/Info.plist)
VOLUME="FnFix"
STAGE=build/dmg-stage
RW=build/FnFix-rw.dmg
DMG="build/FnFix-$VERSION.dmg"

rm -rf "$STAGE" "$RW" "$DMG"
mkdir -p "$STAGE/.background"
cp -R build/FnFix.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "Resources/dmg/Open Privacy & Security.html" "$STAGE/"
# Give the helper page the System Settings icon so it reads as a settings shortcut.
osascript -l JavaScript -e '
ObjC.import("AppKit");
const ws = $.NSWorkspace.sharedWorkspace;
ws.setIconForFileOptions(ws.iconForFile("/System/Applications/System Settings.app"),
    "'"$STAGE"'/Open Privacy & Security.html", 0);' >/dev/null
tiffutil -cathidpicheck build/art/background.png build/art/background@2x.png \
    -out "$STAGE/.background/background.tiff"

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
        try
            set pathbar visible of container window to false
        end try
        set bounds of container window to {200, 120, 800, 548}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 96
        set background picture of opts to file ".background:background.tiff"
        set position of item "FnFix.app" of container window to {150, 130}
        set position of item "Applications" of container window to {450, 130}
        set position of item "Open Privacy & Security.html" of container window to {300, 290}
        set extension hidden of item "Open Privacy & Security.html" to true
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
