#!/usr/bin/env bash
# Builds FnFix.app and packs it into a disk image with a
# drag-to-Applications window: build/FnFix.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

swift scripts/render-art.swift build/art
iconutil -c icns build/art/FnFix.iconset -o build/art/FnFix.icns
scripts/build-app.sh FnFix

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/FnFix/Info.plist)
VOLUME="FnFix"
STAGE=build/dmg-stage
RW=build/FnFix-rw.dmg
DMG="build/FnFix.dmg"

rm -rf "$STAGE" "$RW" "$DMG"
mkdir -p "$STAGE/.background"
cp -R build/FnFix.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
# Step 2: opens the copy in Applications once step 1 is done.
ln -s /Applications/FnFix.app "$STAGE/Open FnFix"
# Step 3: opens System Settings → Privacy & Security, where "Open Anyway" is.
# A Finder alias (not a symlink) so it can carry the System Settings icon.
osascript -e "tell application \"Finder\" to make alias file to POSIX file \"/System/Library/PreferencePanes/Security.prefPane\" at POSIX file \"$PWD/$STAGE\" with properties {name:\"Privacy & Security\"}" >/dev/null
osascript -l JavaScript -e '
ObjC.import("AppKit");
const ws = $.NSWorkspace.sharedWorkspace;
ws.setIconForFileOptions(ws.iconForFile("/System/Applications/System Settings.app"),
    "'"$PWD/$STAGE"'/Privacy & Security", 0);' >/dev/null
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
        set bounds of container window to {200, 120, 840, 628}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 96
        set background picture of opts to file ".background:background.tiff"
        set position of item "FnFix.app" of container window to {170, 125}
        set position of item "Applications" of container window to {470, 125}
        set position of item "Open FnFix" of container window to {170, 385}
        set position of item "Privacy & Security" of container window to {470, 385}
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
