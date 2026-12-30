#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="${MARKETING_VERSION:-0.1.0}"
IDENTITY="${XCOMBINER_SIGN_IDENTITY:--}"
NOTARY_PROFILE="${XCOMBINER_NOTARY_PROFILE:-}"
OUT="$ROOT/build/release"
APP="$OUT/XCombiner.app"
DMG="$OUT/XCombiner-${VERSION}-arm64.dmg"
NODE_ENTITLEMENTS="$ROOT/Scripts/node.entitlements"
APP_ENTITLEMENTS="$ROOT/XCombiner/XCombiner.entitlements"

sign_args=(--force --options runtime)
if [ "$IDENTITY" = "-" ]; then
  sign_args+=(--timestamp=none)
else
  sign_args+=(--timestamp)
fi

mkdir -p "$OUT"
"$ROOT/Scripts/fetch_node.sh"

if [ ! -d "$ROOT/Helper/node_modules/@anthropic-ai/claude-agent-sdk" ]; then
  (cd "$ROOT/Helper" && npm ci --omit=optional)
fi

python3 "$ROOT/Scripts/generate_xcodeproj.py"
xcodebuild -project "$ROOT/XCombiner.xcodeproj" -scheme XCombiner -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath "$OUT/DerivedData" -skipPackagePluginValidation build

BUILT="$OUT/DerivedData/Build/Products/Release/XCombiner.app"
rm -rf "$APP"
cp -R "$BUILT" "$APP"

if [ ! -x "$APP/Contents/MacOS/node" ]; then
  echo "Bundled Node is missing from the app." >&2
  exit 1
fi
if [ ! -f "$APP/Contents/Resources/Helper/src/main.mjs" ]; then
  echo "Helper sources are missing from the app." >&2
  exit 1
fi

while IFS= read -r binary; do
  [ "$binary" = "$APP/Contents/MacOS/XCombiner" ] && continue
  [ "$binary" = "$APP/Contents/MacOS/node" ] && continue
  codesign "${sign_args[@]}" --sign "$IDENTITY" "$binary"
done < <(find "$APP/Contents" -type f \( -name '*.dylib' -o -name '*.node' -o -perm -111 \) | while IFS= read -r path; do
  file "$path" | grep -q 'Mach-O' && printf '%s\n' "$path"
done)

codesign "${sign_args[@]}" --entitlements "$NODE_ENTITLEMENTS" --sign "$IDENTITY" "$APP/Contents/MacOS/node"
codesign "${sign_args[@]}" --entitlements "$APP_ENTITLEMENTS" --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

STAGING="$OUT/dmg"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/XCombiner.app"
ln -s /Applications "$STAGING/Applications"
cp "$ROOT/LICENSE" "$ROOT/THIRD_PARTY_NOTICES" "$STAGING/"
rm -f "$DMG"
hdiutil create -volname XCombiner -srcfolder "$STAGING" -ov -format UDZO "$DMG"
codesign "${sign_args[@]}" --sign "$IDENTITY" "$DMG"

if [ -n "$NOTARY_PROFILE" ] && [ "$IDENTITY" != "-" ]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  xcrun stapler staple "$DMG"
  spctl --assess --type execute --verbose=4 "$APP"
  echo "Notarized $DMG"
else
  echo "Wrote $DMG"
  if [ "$IDENTITY" = "-" ]; then
    echo "Ad-hoc signature only. Set XCOMBINER_SIGN_IDENTITY to a Developer ID Application certificate and XCOMBINER_NOTARY_PROFILE to notarize."
  else
    echo "Signed with $IDENTITY. Set XCOMBINER_NOTARY_PROFILE to notarize."
  fi
fi
