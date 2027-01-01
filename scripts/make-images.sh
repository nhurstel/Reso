#!/bin/bash
# Rebuilds all the images of the README and the website, with sample data.
# Usage, from the root of the project: ./scripts/make-images.sh
# Requirement: ffmpeg, for the animated demo (brew install ffmpeg).
set -euo pipefail
cd "$(dirname "$0")/.."

command -v ffmpeg >/dev/null || { echo "ffmpeg not found. Install it with: brew install ffmpeg"; exit 1; }
frames=$(mktemp -d)
trap 'rm -rf "$frames"' EXIT

swift scripts/make-icon.swift Reso/Assets.xcassets docs/favicon.svg .github/images/banner.svg

derived="${DERIVED_DATA:-build/DerivedData}"
options=(-project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS'
  -derivedDataPath "$derived" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO)
capture() {
  TEST_RUNNER_RESO_CAPTURES="$frames" xcodebuild test-without-building -quiet "${options[@]}" \
    -resultBundlePath "$frames/$1.xcresult" "${@:2}"
}

# Monitoring takes a minute, at the real pace. The other screens are produced in the meantime.
xcodebuild build-for-testing -quiet "${options[@]}"
capture monitoring -only-testing:ResoTests/ScreenshotTests/testMonitoring &
monitoring=$!
capture screens -only-testing:ResoTests/ScreenshotTests -skip-testing:ResoTests/ScreenshotTests/testMonitoring
wait "$monitoring"

for theme in light dark; do
  # One palette for the whole animation, without dithering: solid colors stay sharp and the file small.
  ffmpeg -v error -y -f concat -i "$frames/$theme.txt" -fps_mode vfr \
    -vf "split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
    "docs/images/demo-$theme.gif"
done
ls -lh docs/images
