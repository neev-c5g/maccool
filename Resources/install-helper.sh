#!/bin/sh
# Installs the fan helper as a root launch daemon. Runs as root; $1 is the user it serves.
set -eu
PATH=/usr/bin:/bin:/usr/sbin:/sbin
LABEL=com.maccool.helper
TOOL=/Library/PrivilegedHelperTools/$LABEL
PLIST=/Library/LaunchDaemons/$LABEL.plist
SOURCE=$(cd "$(dirname "$0")" && pwd)/MacCoolHelper

case "${1:-}" in '' | *[!0-9]*) echo "사용자 번호가 올바르지 않습니다." >&2; exit 64 ;; esac

launchctl bootout "system/$LABEL" 2>/dev/null || true
install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
install -o root -g wheel -m 755 "$SOURCE" "$TOOL"

cat > "$PLIST" <<PLIST_END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$LABEL</string>
	<key>ProgramArguments</key>
	<array><string>$TOOL</string><string>--uid</string><string>$1</string></array>
	<key>MachServices</key><dict><key>$LABEL</key><true/></dict>
	<key>RunAtLoad</key><true/>
	<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
</dict>
</plist>
PLIST_END
chown root:wheel "$PLIST"
chmod 644 "$PLIST"

# The old copy can take a moment to unload.
for attempt in 1 2 3 4 5 6 7 8 9 10; do
    if launchctl bootstrap system "$PLIST" 2>/dev/null; then exit 0; fi
    sleep 0.5
done
launchctl bootstrap system "$PLIST"
