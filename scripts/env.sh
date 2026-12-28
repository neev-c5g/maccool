# Shared build settings; source this file.
# Without Xcode, the macOS 27 SDK can't build SwiftUI (its @State macro plugin ships only with
# Xcode), so use the newest older SDK from the Command Line Tools.
if [ -z "${SDKROOT:-}" ] && ! xcodebuild -version >/dev/null 2>&1; then
    SDKROOT=$(ls -d "$(xcode-select -p)"/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1)
    [ -n "$SDKROOT" ] && export SDKROOT || unset SDKROOT
fi
JOBS=${JOBS:-4}
