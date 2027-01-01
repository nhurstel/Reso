#!/usr/bin/env bash
# Signs Reso.app and limits the libraries it can load to the exact copy of Sparkle.
# Usage: scripts/sign-app.sh path/to/Reso.app
#
# The service without a password recognizes the app by the hash of its signature. This hash does
# not cover libraries: without a limit, replacing Sparkle in a copy of the app would be enough
# to control the service.
#
# Apple silicon only: the limit prevents the Intel version from starting under Rosetta.
# Reso therefore does not offer the service there (AppIdentity).
set -euo pipefail

APP="$1"
NAME="Reso"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
MAIN="$APP/Contents/MacOS/$NAME"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

codesign -d --entitlements - --xml "$APP" > "$WORK/entitlements.plist" 2>/dev/null
grep -q "cs.disable-library-validation" "$WORK/entitlements.plist" \
    || { echo "Error: entitlement to load Sparkle missing. The app would not start with SIP enabled." >&2; exit 1; }
HASH=$(codesign -dvvv -a arm64 "$SPARKLE" 2>&1 | sed -n 's/^CDHash=//p')
[ ${#HASH} -eq 40 ] || { echo "Error: hash of Sparkle not found." >&2; exit 1; }
cat > "$WORK/libraries.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>cdhash</key><data>$(xxd -r -p <<< "$HASH" | base64)</data></dict></plist>
PLIST

sign() {
    codesign --force --sign - --options runtime --entitlements "$WORK/entitlements.plist" "$@" "$APP" \
        2> "$WORK/log" || { cat "$WORK/log" >&2; exit 1; }
}

# One signature per architecture: Intel without the limit, Apple silicon with it.
sign
lipo "$MAIN" -thin x86_64 -output "$WORK/x86_64"
sign --library-constraint "$WORK/libraries.plist" --enforce-constraint-validity
lipo "$MAIN" -thin arm64 -output "$WORK/arm64"
lipo -create "$WORK/x86_64" "$WORK/arm64" -output "$WORK/$NAME"
cat "$WORK/$NAME" > "$MAIN"

codesign --verify --deep --strict --all-architectures "$APP"
