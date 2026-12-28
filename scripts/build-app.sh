#!/bin/sh
# Builds build/MacCool.app. With --install, also copies it to /Applications.
set -eu
cd "$(dirname "$0")/.."
. scripts/env.sh

swift build -c release --jobs "$JOBS"
PRODUCTS=$(swift build -c release --show-bin-path)

APP=build/MacCool.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns Resources/install-helper.sh Resources/uninstall-helper.sh "$APP/Contents/Resources/"
cp "$PRODUCTS/MacCool" "$APP/Contents/MacOS/"
cp "$PRODUCTS/MacCoolHelper" "$APP/Contents/Resources/"
codesign --force --sign - --identifier com.maccool.helper "$APP/Contents/Resources/MacCoolHelper"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "$APP"

if [ "${1:-}" = "--install" ]; then
    ditto "$APP" /Applications/MacCool.app
    echo "/Applications/MacCool.app"
fi
