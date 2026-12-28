#!/bin/sh
# Removes the fan helper. Stopping it makes it hand the fans back to macOS first.
set -eu
PATH=/usr/bin:/bin:/usr/sbin:/sbin
LABEL=com.maccool.helper
launchctl bootout "system/$LABEL" 2>/dev/null || true
rm -f "/Library/LaunchDaemons/$LABEL.plist" "/Library/PrivilegedHelperTools/$LABEL"
