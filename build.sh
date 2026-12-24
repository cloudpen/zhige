#!/bin/zsh
set -e
ROOT="/Users/zz/WorkBuddy/2026-12-23-21-32-32/TrellisClone"
APP="$ROOT/build/枝格.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -O "$ROOT"/src/*.swift -o "$APP/Contents/MacOS/Zhige" \
    -framework AppKit -framework QuickLook -framework QuickLookUI -framework QuickLookThumbnailing
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp "$ROOT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
echo "BUILT: $APP"
