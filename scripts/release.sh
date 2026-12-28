#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# Reso — Script de release
# Usage    : ./scripts/release.sh
# Prérequis:
#   1. brew install create-dmg
#   2. Extraire Sparkle depuis https://github.com/sparkle-project/Sparkle/releases
#      → dossier sparkle-tools/ à la racine du projet (gitignored)
#   3. Avoir lancé ./sparkle-tools/bin/generate_keys au moins une fois
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD="$ROOT/build"
DERIVED="$BUILD/DerivedData"
TOOLS="$ROOT/sparkle-tools/bin"
DOCS="$ROOT/docs"

# ── Vérifications ────────────────────────────────────────────────────────────

fail() { echo "❌  $1"; exit 1; }

command -v create-dmg &>/dev/null || fail "create-dmg introuvable. Lancez : brew install create-dmg"
[ -f "$TOOLS/sign_update" ]       || fail "sparkle-tools/bin/sign_update introuvable.\nTéléchargez Sparkle sur https://github.com/sparkle-project/Sparkle/releases\net extrayez dans sparkle-tools/"

# ── Version ──────────────────────────────────────────────────────────────────

setting() { sed -n "s/^ *$1: *\"\(.*\)\" *$/\1/p" "$ROOT/project.yml" | head -1; }

VERSION=$(setting MARKETING_VERSION)
BUILD_NUMBER=$(setting CURRENT_PROJECT_VERSION)
[ -n "$VERSION" ] && [ -n "$BUILD_NUMBER" ] || fail "Version introuvable dans project.yml."
DMG="Reso-${VERSION// /-}.dmg"

# Sparkle ne propose une mise à jour que si ce numéro augmente.
# Comparer avec l'appcast committé : relancer le script après un essai doit rester possible.
PUBLISHED=$(git -C "$ROOT" show HEAD:docs/appcast.xml 2>/dev/null \
    | sed -n 's/.*<sparkle:version>\([0-9]*\)<.*/\1/p' | sort -n | tail -1)
[ "$BUILD_NUMBER" -gt "${PUBLISHED:-0}" ] \
    || fail "CURRENT_PROJECT_VERSION ($BUILD_NUMBER) doit dépasser la version publiée (${PUBLISHED})."

echo ""
echo "┌─────────────────────────────────────────┐"
echo "│  Reso · Release $VERSION"
echo "└─────────────────────────────────────────┘"
echo ""

# ── Build Release ─────────────────────────────────────────────────────────────

echo "⚙️  Build Release…"
APP="$DERIVED/Build/Products/Release/Reso.app"
LOG="$BUILD/release.log"
mkdir -p "$BUILD"
# Retirer l'app précédente : un build raté ne doit jamais empaqueter une ancienne version.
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
    fail "Build échoué. Journal complet : $LOG"
fi

[ -d "$APP" ] || fail "Reso.app introuvable après le build."
BUILT=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
[ "$BUILT" = "$BUILD_NUMBER" ] || fail "L'app porte le build $BUILT au lieu de $BUILD_NUMBER. Lancez : xcodegen generate"
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q "get-task-allow"; then
    fail "L'app contient get-task-allow : elle ne doit pas être distribuée."
fi
echo "✓ App : $APP"
echo ""

# ── DMG ───────────────────────────────────────────────────────────────────────

mkdir -p "$BUILD"
DMG_PATH="$BUILD/$DMG"
rm -f "$DMG_PATH"

echo "📦 Création du DMG…"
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
echo "✓ DMG : $DMG_PATH"
echo ""

# ── Signature EdDSA Sparkle ───────────────────────────────────────────────────

echo "🔏 Signature EdDSA…"
SIG_OUTPUT=$("$TOOLS/sign_update" "$DMG_PATH" 2>&1)
SIGNATURE=$(echo "$SIG_OUTPUT" | grep -o 'edSignature="[^"]*"' | cut -d'"' -f2)
FILESIZE=$(stat -f%z "$DMG_PATH")

[ -n "$SIGNATURE" ] || fail "Signature échouée. Clé privée dans le Keychain ?\nRelancez ./sparkle-tools/bin/generate_keys si nécessaire."
echo "✓ Signature : ${SIGNATURE:0:24}…"
echo ""

# ── appcast.xml ───────────────────────────────────────────────────────────────

# Format RFC 822 : noms de jours et de mois en anglais, quelle que soit la langue du Mac.
PUBDATE=$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")
FEED_URL=$(grep 'SUFeedURL' "$ROOT/project.yml" | awk -F'"' '{print $2}')

mkdir -p "$DOCS"
cat > "$DOCS/appcast.xml" <<APPCAST
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Reso</title>
        <link>${FEED_URL}</link>
        <item>
            <title>${VERSION}</title>
            <pubDate>${PUBDATE}</pubDate>
            <sparkle:version>${BUILD_NUMBER}</sparkle:version>
            <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
            <description><![CDATA[
                <h3>${VERSION}</h3>
                <p>Consultez les notes de version sur GitHub.</p>
            ]]></description>
            <enclosure
                url="REMPLACER_PAR_URL_GITHUB_RELEASES/${DMG}"
                sparkle:edSignature="${SIGNATURE}"
                length="${FILESIZE}"
                type="application/octet-stream"/>
        </item>
    </channel>
</rss>
APPCAST

echo "✓ appcast.xml : $DOCS/appcast.xml"
echo ""
echo "┌─────────────────────────────────────────────────────────────┐"
echo "│  ✅  Release ${VERSION} prête !                              "
echo "├─────────────────────────────────────────────────────────────┤"
echo "│  Étapes suivantes :                                         │"
echo "│  1. Uploader build/${DMG} sur GitHub Releases               │"
echo "│  2. Remplacer REMPLACER_PAR_URL_GITHUB_RELEASES             │"
echo "│     dans docs/appcast.xml avec l'URL réelle du DMG          │"
echo "│  3. git add docs/appcast.xml                                │"
echo "│     git commit -m 'Release ${VERSION}'                      │"
echo "│     git push                                                │"
echo "└─────────────────────────────────────────────────────────────┘"
