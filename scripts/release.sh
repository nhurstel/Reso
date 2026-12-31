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

fail() { echo -e "Erreur : $1" >&2; exit 1; }

command -v create-dmg &>/dev/null || fail "create-dmg introuvable. Installer avec : brew install create-dmg"
[ -f "$TOOLS/sign_update" ]       || fail "sparkle-tools/bin/sign_update introuvable.\nTélécharger Sparkle : https://github.com/sparkle-project/Sparkle/releases\nExtraire l’archive dans sparkle-tools/"

# ── Version ──────────────────────────────────────────────────────────────────

setting() { sed -n "s/^ *$1: *\"\(.*\)\" *$/\1/p" "$ROOT/project.yml" | head -1; }

VERSION=$(setting MARKETING_VERSION)
BUILD_NUMBER=$(setting CURRENT_PROJECT_VERSION)
[ -n "$VERSION" ] && [ -n "$BUILD_NUMBER" ] || fail "Version introuvable dans project.yml."
DMG="Reso-${VERSION// /-}.dmg"
TAG="v${VERSION##* }"   # « Beta 1.6.1 » → v1.6.1

# Sparkle ne propose une mise à jour que si ce numéro augmente.
# Comparer avec l'appcast committé : relancer le script après un essai doit rester possible.
PUBLISHED=$(git -C "$ROOT" show HEAD:docs/appcast.xml 2>/dev/null \
    | sed -n 's/.*<sparkle:version>\([0-9]*\)<.*/\1/p' | sort -n | tail -1)
[ "$BUILD_NUMBER" -gt "${PUBLISHED:-0}" ] \
    || fail "CURRENT_PROJECT_VERSION ($BUILD_NUMBER) doit dépasser la version publiée (${PUBLISHED})."

echo ""
echo "Reso, publication de la version $VERSION"
echo ""

# ── Build Release ─────────────────────────────────────────────────────────────

echo "Compilation en cours"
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
    fail "Compilation impossible. Journal : $LOG"
fi

[ -d "$APP" ] || fail "Reso.app introuvable après la compilation."
BUILT=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
[ "$BUILT" = "$BUILD_NUMBER" ] || fail "L’application porte le numéro $BUILT au lieu de $BUILD_NUMBER. Lancer : xcodegen generate"
# Limite les bibliothèques chargées : le service sans mot de passe en dépend.
"$ROOT/scripts/sign-app.sh" "$APP" || fail "Signature impossible."
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q "get-task-allow"; then
    fail "L’application contient get-task-allow. Ne pas la distribuer."
fi
echo "Application : $APP"
echo ""

# ── DMG ───────────────────────────────────────────────────────────────────────

mkdir -p "$BUILD"
DMG_PATH="$BUILD/$DMG"
rm -f "$DMG_PATH"

echo "Création du fichier .dmg"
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
echo "Fichier .dmg : $DMG_PATH"
echo ""

# ── Signature EdDSA Sparkle ───────────────────────────────────────────────────

echo "Signature EdDSA"
SIG_OUTPUT=$("$TOOLS/sign_update" "$DMG_PATH" 2>&1)
SIGNATURE=$(echo "$SIG_OUTPUT" | grep -o 'edSignature="[^"]*"' | cut -d'"' -f2)
FILESIZE=$(stat -f%z "$DMG_PATH")

[ -n "$SIGNATURE" ] || fail "Signature impossible. Vérifier la clé privée dans le trousseau.\nSi la clé est absente : ./sparkle-tools/bin/generate_keys"
echo "Signature : ${SIGNATURE:0:24}…"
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
                <p><a href="https://github.com/nhurstel/Reso/releases/tag/${TAG}">Notes de version</a></p>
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

echo "appcast.xml : $DOCS/appcast.xml"
echo ""
echo "Version ${VERSION} prête. Étapes suivantes :"
echo "1. Créer la version ${TAG} sur GitHub et y déposer build/${DMG}."
echo "2. Enregistrer docs/appcast.xml dans git, puis envoyer le commit sur main."
echo "3. Quelques minutes plus tard, lancer ./scripts/check-update.sh"
