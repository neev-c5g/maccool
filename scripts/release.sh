#!/bin/sh
# Makes the file people download: build/MacCool-<version>.dmg, from the version in Info.plist.
set -eu
cd "$(dirname "$0")/.."
VERSION=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
grep -q "^## $VERSION " CHANGELOG.md || { echo "CHANGELOG.md has no entry for $VERSION" >&2; exit 1; }

scripts/build-app.sh

DMG=build/MacCool-$VERSION.dmg
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto build/MacCool.app "$STAGE/MacCool.app"
ln -s /Applications "$STAGE/Applications"
cp Resources/install-guide.txt "$STAGE/설치 방법.txt"
hdiutil create -quiet -ov -volname "MacCool $VERSION" -srcfolder "$STAGE" -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
echo "$DMG"
