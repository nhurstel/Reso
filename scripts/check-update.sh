#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# Reso: check the online update
# Usage: ./scripts/check-update.sh, a few minutes after pushing docs/appcast.xml
# Reads the same addresses as Sparkle, without a GitHub account: a private repository, GitHub
# Pages turned off or a different case in the repository name give a 404 error.
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPCAST="$ROOT/docs/appcast.xml"
SIGN="$ROOT/sparkle-tools/bin/sign_update"

fail() { echo "Error: $1" >&2; exit 1; }
# The signing tool puts all the attributes on one line.
attribute() { grep -o " $1=\"[^\"]*\"" "$APPCAST" | head -1 | cut -d'"' -f2; }

FEED=$(sed -n 's/^ *SUFeedURL: *"\(.*\)" *$/\1/p' "$ROOT/project.yml")
URL=$(attribute url)
LENGTH=$(attribute length)
[ -n "$FEED" ] && [ -n "$URL" ] && [ -n "$LENGTH" ] || fail "address or size not found in project.yml and docs/appcast.xml."

ONLINE=$(curl -q -fsSL "$FEED") || fail "feed unreachable: $FEED"
[ "$ONLINE" = "$(cat "$APPCAST")" ] || fail "the online feed differs from docs/appcast.xml. Wait for GitHub Pages to publish it, then run again."
echo "Online feed: $FEED"

[ -x "$SIGN" ] || fail "sparkle-tools/bin/sign_update not found. See docs/development.md, “Releasing”."
"$SIGN" --verify "$APPCAST" || fail "the signature of the feed is wrong: Reso refuses it. Run ./scripts/release.sh again."
echo "Feed signature: correct"

SIZE=$(curl -q -fsSL -o /dev/null -w '%{size_download}' "$URL") || fail ".dmg file unreachable: $URL"
[ "$SIZE" = "$LENGTH" ] || fail "the online .dmg file is $SIZE bytes instead of $LENGTH."
echo "Online .dmg file: $URL"
