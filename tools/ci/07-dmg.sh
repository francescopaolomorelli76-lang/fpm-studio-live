#!/bin/bash
# Crea dist/FPM-Studio-Live.dmg (app + collegamento ad Applicazioni).
# Se nel portachiavi c'è il certificato "Developer ID Application" e ci sono le chiavi App Store Connect,
# firma e notarizza anche il .dmg (si apre con doppio clic, senza avvisi di Gatekeeper).
set -e
cd "$(dirname "$0")/../.."
APP="build/Build/Products/Release/FPM Studio Live.app"
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist" 2>/dev/null || echo "1.0")
TMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
STAGE="$TMP/dmg-stage"
rm -rf "$STAGE" && mkdir -p "$STAGE" dist
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applicazioni"
DMG="dist/FPM-Studio-Live-$VER.dmg"
rm -f "$DMG"
hdiutil create -volname "FPM Studio Live $VER" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG"

ID=$(security find-identity -v -p codesigning | grep "Developer ID Application" | head -1 | sed -E 's/.*"(.*)"/\1/')
if [ -z "$ID" ]; then echo "DMG creato senza firma Developer ID: $DMG"; ls -la dist; exit 0; fi
codesign --force --timestamp -s "$ID" "$DMG"
KEY_P8="${ASC_KEY_P8:-$APP_STORE_CONNECT_PRIVATE_KEY}"
KEY_ID="${ASC_KEY_ID:-$APP_STORE_CONNECT_KEY_IDENTIFIER}"
ISSUER="${ASC_ISSUER_ID:-$APP_STORE_CONNECT_ISSUER_ID}"
if [ -z "$KEY_P8" ]; then echo "ATTENZIONE: DMG firmato ma non notarizzato (manca la chiave App Store Connect)"; exit 0; fi
case "$KEY_P8" in
  -----BEGIN*) printf '%s\n' "$KEY_P8" > "$TMP/key.p8" ;;
  *) echo "$KEY_P8" | base64 --decode > "$TMP/key.p8" ;;
esac
xcrun notarytool submit "$DMG" --key "$TMP/key.p8" --key-id "$KEY_ID" --issuer "$ISSUER" --wait --timeout 30m --output-format json > "$TMP/notary-dmg.json" || true
cat "$TMP/notary-dmg.json"
if ! grep -q '"status" *: *"Accepted"' "$TMP/notary-dmg.json"; then
  SUB=$(sed -E 's/.*"id" *: *"([^"]+)".*/\1/' "$TMP/notary-dmg.json" | head -1)
  [ -n "$SUB" ] && xcrun notarytool log "$SUB" --key "$TMP/key.p8" --key-id "$KEY_ID" --issuer "$ISSUER" || true
  rm -f "$TMP/key.p8"
  echo "ERRORE: notarizzazione del DMG non accettata da Apple"; exit 1
fi
rm -f "$TMP/key.p8"
xcrun stapler staple "$DMG"
spctl -a -t open --context context:primary-signature -vv "$DMG"
echo "DMG FIRMATO E NOTARIZZATO: $DMG"
ls -la dist
