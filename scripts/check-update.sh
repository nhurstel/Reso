#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# Reso — Contrôle de la mise à jour en ligne
# Usage : ./scripts/check-update.sh, quelques minutes après l'envoi de docs/appcast.xml
# Lit les mêmes adresses que Sparkle, sans compte GitHub : dépôt privé, GitHub Pages
# désactivé ou majuscule différente dans le nom du dépôt donnent une erreur 404.
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPCAST="$ROOT/docs/appcast.xml"

fail() { echo "Erreur : $1" >&2; exit 1; }
attribute() { sed -n "s/^ *$1=\"\([^\"]*\)\".*/\1/p" "$APPCAST" | head -1; }

FEED=$(sed -n 's/^ *SUFeedURL: *"\(.*\)" *$/\1/p' "$ROOT/project.yml")
URL=$(attribute url)
LENGTH=$(attribute length)
[ -n "$FEED" ] && [ -n "$URL" ] && [ -n "$LENGTH" ] || fail "adresse ou taille introuvable dans project.yml et docs/appcast.xml."

ONLINE=$(curl -q -fsSL "$FEED") || fail "flux inaccessible : $FEED"
[ "$ONLINE" = "$(cat "$APPCAST")" ] || fail "le flux en ligne diffère de docs/appcast.xml. Attendre la publication de GitHub Pages, puis relancer."
echo "Flux en ligne : $FEED"

SIZE=$(curl -q -fsSL -o /dev/null -w '%{size_download}' "$URL") || fail "fichier .dmg inaccessible : $URL"
[ "$SIZE" = "$LENGTH" ] || fail "le fichier .dmg en ligne fait $SIZE octets au lieu de $LENGTH."
echo "Fichier .dmg en ligne : $URL"
