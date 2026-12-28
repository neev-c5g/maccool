#!/bin/sh
# Runs the unit tests. They use a simulated SMC and never touch the real fans.
set -eu
cd "$(dirname "$0")/.."
. scripts/env.sh

# The Command Line Tools keep the Swift Testing macros where SwiftPM doesn't reliably look.
PLUGINS="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$PLUGINS" ]; then set -- -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"; fi
exec swift test --jobs "$JOBS" "$@"
