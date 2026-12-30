#!/usr/bin/env bash
# Signe Reso.app en limitant les bibliothèques qu'elle peut charger à la copie exacte de Sparkle.
# Usage : scripts/sign-app.sh chemin/vers/Reso.app
#
# Le service sans mot de passe reconnaît l'app à l'empreinte de sa signature. Cette empreinte ne
# couvre pas les bibliothèques : sans limite, il suffirait de remplacer Sparkle dans une copie
# de l'app pour commander le service.
#
# Limite réservée à Apple Silicon : elle empêche la version Intel de démarrer sous Rosetta.
# Reso n'y propose donc pas le service (AppIdentity).
set -euo pipefail

APP="$1"
NAME="Reso"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
MAIN="$APP/Contents/MacOS/$NAME"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

codesign -d --entitlements - --xml "$APP" > "$WORK/entitlements.plist" 2>/dev/null
grep -q "cs.disable-library-validation" "$WORK/entitlements.plist" \
    || { echo "Erreur : permission de charger Sparkle absente. L’app ne démarrerait pas avec SIP activé." >&2; exit 1; }
HASH=$(codesign -dvvv -a arm64 "$SPARKLE" 2>&1 | sed -n 's/^CDHash=//p')
[ ${#HASH} -eq 40 ] || { echo "Erreur : empreinte de Sparkle introuvable." >&2; exit 1; }
cat > "$WORK/libraries.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>cdhash</key><data>$(xxd -r -p <<< "$HASH" | base64)</data></dict></plist>
PLIST

sign() {
    codesign --force --sign - --options runtime --entitlements "$WORK/entitlements.plist" "$@" "$APP" \
        2> "$WORK/log" || { cat "$WORK/log" >&2; exit 1; }
}

# Une signature par architecture : Intel sans limite, Apple Silicon avec.
sign
lipo "$MAIN" -thin x86_64 -output "$WORK/x86_64"
sign --library-constraint "$WORK/libraries.plist" --enforce-constraint-validity
lipo "$MAIN" -thin arm64 -output "$WORK/arm64"
lipo -create "$WORK/x86_64" "$WORK/arm64" -output "$WORK/$NAME"
cat "$WORK/$NAME" > "$MAIN"

codesign --verify --deep --strict --all-architectures "$APP"
