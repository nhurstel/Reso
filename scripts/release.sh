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

VERSION=$(grep 'CFBundleShortVersionString' "$ROOT/project.yml" \
    | head -1 | awk '{print $2}' | tr -d '"')
BUILD_NUMBER=$(grep 'CFBundleVersion' "$ROOT/project.yml" \
    | head -1 | awk '{print $2}' | tr -d '"')
DMG="Reso-${VERSION}.dmg"

echo ""
echo "┌─────────────────────────────────────────┐"
echo "│  Reso · Release $VERSION"
echo "└─────────────────────────────────────────┘"
echo ""

# ── Build Release ─────────────────────────────────────────────────────────────

echo "⚙️  Build Release…"
xcodebuild build \
    -project "$ROOT/Reso.xcodeproj" \
    -scheme Reso \
    -configuration Release \
    -derivedDataPath "$DERIVED" \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_REQUIRED=NO \
    2>&1 | grep -E "^.*(error:|Build complete)" || true

APP=$(find "$DERIVED" -name "Reso.app" -not -path "*/Tests*" | head -1)
[ -n "$APP" ] || fail "Reso.app introuvable après le build."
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

PUBDATE=$(date -u "+%a, %d %b %Y %H:%M:%S +0000")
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
