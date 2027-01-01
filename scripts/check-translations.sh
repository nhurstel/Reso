#!/usr/bin/env bash
# Adds the new texts of the code to the catalog, then lists those without a French translation.
# Usage, from the root of the project: ./scripts/check-translations.sh
# Xcode reads the texts from the compiler: none can be forgotten.
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# This export also updates Reso/Resources/Localizable.xcstrings.
xcodebuild -exportLocalizations -project Reso.xcodeproj -scheme Reso -localizationPath "$work" -exportLanguage fr \
  -derivedDataPath "${DERIVED_DATA:-build/DerivedData}" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  > "$work/log" 2>&1 || { grep "error:" "$work/log" || tail -20 "$work/log"; exit 1; }

python3 - Reso/Resources/Localizable.xcstrings <<'PYTHON'
import json, sys

texts = json.load(open(sys.argv[1], encoding="utf-8"))["strings"]
missing = [key for key, text in texts.items()
           if text.get("shouldTranslate", True) and "fr" not in text.get("localizations", {})]
unused = [key for key, text in texts.items() if text.get("extractionState") == "stale"]
for key in missing:
    print("Without translation:", repr(key))
for key in unused:
    print("No longer used:", repr(key))
print(f"Texts: {len(texts)}. Without translation: {len(missing)}. No longer used: {len(unused)}")
sys.exit(1 if missing or unused else 0)
PYTHON
