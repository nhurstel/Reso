#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# Reso: release script
# Usage: ./scripts/release.sh
# Requirements:
#   1. brew install create-dmg
#   2. Extract Sparkle from https://github.com/sparkle-project/Sparkle/releases
#      → sparkle-tools/ folder at the root of the project (gitignored)
#   3. Run ./sparkle-tools/bin/generate_keys at least once
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD="$ROOT/build"
DERIVED="$BUILD/DerivedData"
TOOLS="$ROOT/sparkle-tools/bin"
DOCS="$ROOT/docs"

# ── Checks ───────────────────────────────────────────────────────────────────

fail() { echo -e "Error: $1" >&2; exit 1; }

command -v create-dmg &>/dev/null || fail "create-dmg not found. Install it with: brew install create-dmg"
[ -f "$TOOLS/sign_update" ]       || fail "sparkle-tools/bin/sign_update not found.\nDownload Sparkle: https://github.com/sparkle-project/Sparkle/releases\nExtract the archive to sparkle-tools/"

# The tools and the library must understand the same feed.
TOOLS_VERSION=$(sed -n 's/^# \([0-9.]*\)$/\1/p' "$ROOT/sparkle-tools/CHANGELOG" | head -1)
LIBRARY_VERSION=$(sed -n 's/.*"version" : "\(.*\)".*/\1/p' \
    "$ROOT/Reso.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
[ "$TOOLS_VERSION" = "$LIBRARY_VERSION" ] \
    || fail "sparkle-tools/ is version $TOOLS_VERSION, and the app uses Sparkle $LIBRARY_VERSION.\nDownload this version: https://github.com/sparkle-project/Sparkle/releases/tag/$LIBRARY_VERSION"

# ── Version ──────────────────────────────────────────────────────────────────

setting() { sed -n "s/^ *$1: *\"\(.*\)\" *$/\1/p" "$ROOT/project.yml" | head -1; }

VERSION=$(setting MARKETING_VERSION)
BUILD_NUMBER=$(setting CURRENT_PROJECT_VERSION)
[ -n "$VERSION" ] && [ -n "$BUILD_NUMBER" ] || fail "Version not found in project.yml."
DMG="Reso-${VERSION// /-}.dmg"
TAG="v${VERSION##* }"   # "Beta 1.6.1" → v1.6.1

# Signed with another key, the update would be refused by every installed copy.
[ "$("$TOOLS/generate_keys" -p)" = "$(setting SUPublicEDKey)" ] \
    || fail "the key of the Keychain does not match SUPublicEDKey in project.yml."

# Sparkle only offers an update if this number increases.
# Compare with the committed appcast: running the script again after a trial must remain possible.
PUBLISHED=$(git -C "$ROOT" show HEAD:docs/appcast.xml 2>/dev/null \
    | sed -n 's/.*<sparkle:version>\([0-9]*\)<.*/\1/p' | sort -n | tail -1)
[ "$BUILD_NUMBER" -gt "${PUBLISHED:-0}" ] \
    || fail "CURRENT_PROJECT_VERSION ($BUILD_NUMBER) must be higher than the published version (${PUBLISHED})."

echo ""
echo "Reso, release of version $VERSION"
echo ""

# ── Build Release ─────────────────────────────────────────────────────────────

echo "Building"
APP="$DERIVED/Build/Products/Release/Reso.app"
LOG="$BUILD/release.log"
mkdir -p "$BUILD"
# Remove the previous app: a failed build must never package an old version.
rm -rf "$APP"
if ! xcodebuild build \
    -project "$ROOT/Reso.xcodeproj" \
    -scheme Reso \
    -configuration Release \
    -derivedDataPath "$DERIVED" \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_REQUIRED=NO \
    > "$LOG" 2>&1; then
    grep "error:" "$LOG" | sort -u || tail -20 "$LOG"
    fail "Build failed. Log: $LOG"
fi

[ -d "$APP" ] || fail "Reso.app not found after the build."
BUILT=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
[ "$BUILT" = "$BUILD_NUMBER" ] || fail "The app has number $BUILT instead of $BUILD_NUMBER. Run: xcodegen generate"
# Limits the loaded libraries: the service without a password depends on it.
"$ROOT/scripts/sign-app.sh" "$APP" || fail "Signing failed."
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q "get-task-allow"; then
    fail "The app contains get-task-allow. Do not distribute it."
fi
echo "App: $APP"
echo ""

# ── DMG ───────────────────────────────────────────────────────────────────────

mkdir -p "$BUILD"
DMG_PATH="$BUILD/$DMG"
rm -f "$DMG_PATH"

echo "Creating the .dmg file"
create-dmg \
    --volname "Reso" \
    --window-size 540 360 \
    --icon-size 128 \
    --icon "Reso.app" 160 165 \
    --hide-extension "Reso.app" \
    --app-drop-link 380 165 \
    --no-internet-enable \
    "$DMG_PATH" \
    "$APP"
echo ".dmg file: $DMG_PATH"
echo ""

# ── Sparkle EdDSA signature ───────────────────────────────────────────────────

echo "EdDSA signature"
SIG_OUTPUT=$("$TOOLS/sign_update" "$DMG_PATH" 2>&1)
SIGNATURE=$(echo "$SIG_OUTPUT" | grep -o 'edSignature="[^"]*"' | cut -d'"' -f2)
FILESIZE=$(stat -f%z "$DMG_PATH")

[ -n "$SIGNATURE" ] || fail "Signing failed. Check the private key in the Keychain.\nIf the key is missing: ./sparkle-tools/bin/generate_keys"
echo "Signature: ${SIGNATURE:0:24}…"
echo ""

# ── appcast.xml ───────────────────────────────────────────────────────────────

# RFC 822 format: day and month names in English, whatever the language of the Mac.
PUBDATE=$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")
FEED_URL=$(grep 'SUFeedURL' "$ROOT/project.yml" | awk -F'"' '{print $2}')

mkdir -p "$DOCS"
cat > "$DOCS/appcast.xml" <<APPCAST
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Reso</title>
        <link>${FEED_URL}</link>
        <sparkle:bundleIdentifier>com.reso.app</sparkle:bundleIdentifier>
        <item>
            <title>${VERSION}</title>
            <pubDate>${PUBDATE}</pubDate>
            <sparkle:version>${BUILD_NUMBER}</sparkle:version>
            <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
            <description><![CDATA[
                <h3>${VERSION}</h3>
                <p><a href="https://github.com/nhurstel/Reso/releases/tag/${TAG}">Release notes</a></p>
            ]]></description>
            <enclosure
                url="https://github.com/nhurstel/Reso/releases/download/${TAG}/${DMG}"
                sparkle:edSignature="${SIGNATURE}"
                length="${FILESIZE}"
                type="application/octet-stream"/>
        </item>
    </channel>
</rss>
APPCAST

# The signature is written at the end of the file. Any later change breaks it.
"$TOOLS/sign_update" "$DOCS/appcast.xml" || fail "Feed not signed."
"$TOOLS/sign_update" --verify "$DOCS/appcast.xml" || fail "The signature of the feed is wrong."

echo "appcast.xml: $DOCS/appcast.xml"
echo ""
echo "Version ${VERSION} ready. Next steps:"
echo "1. Create release ${TAG} on GitHub and upload build/${DMG} to it."
echo "2. Commit docs/appcast.xml as is, then push to main."
echo "3. A few minutes later, run ./scripts/check-update.sh"
