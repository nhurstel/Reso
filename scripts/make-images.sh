#!/bin/bash
# Refait toutes les images du README et du site, avec des données d'exemple.
# Utilisation, depuis la racine du projet : ./scripts/make-images.sh
# Prérequis : ffmpeg, pour la démonstration animée (brew install ffmpeg).
set -euo pipefail
cd "$(dirname "$0")/.."

command -v ffmpeg >/dev/null || { echo "ffmpeg absent. Installer avec : brew install ffmpeg"; exit 1; }
frames=$(mktemp -d)
trap 'rm -rf "$frames"' EXIT

swift scripts/make-icon.swift Reso/Assets.xcassets docs/favicon.svg .github/images/banniere.svg

derived="${DERIVED_DATA:-build/DerivedData}"
options=(-project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS'
  -derivedDataPath "$derived" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO)
capture() {
  TEST_RUNNER_RESO_CAPTURES="$frames" xcodebuild test-without-building -quiet "${options[@]}" \
    -resultBundlePath "$frames/$1.xcresult" "${@:2}"
}

# La supervision prend une minute, à la cadence réelle. Les autres écrans sont produits pendant ce temps.
xcodebuild build-for-testing -quiet "${options[@]}"
capture supervision -only-testing:ResoTests/ScreenshotTests/testMonitoring &
monitoring=$!
capture ecrans -only-testing:ResoTests/ScreenshotTests -skip-testing:ResoTests/ScreenshotTests/testMonitoring
wait "$monitoring"

for theme in clair sombre; do
  # Une palette commune à toute l'animation, sans tramage : les aplats restent nets et le fichier léger.
  ffmpeg -v error -y -f concat -i "$frames/$theme.txt" -fps_mode vfr \
    -vf "split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
    "docs/images/demo-$theme.gif"
done
ls -lh docs/images
