#!/bin/bash
# Crea dist/FPM-Music-Live.dmg (app + collegamento ad Applicazioni).
# Se nel portachiavi c'è il certificato "Developer ID Application" e ci sono le chiavi App Store Connect,
# firma e notarizza anche il .dmg (si apre con doppio clic, senza avvisi di Gatekeeper).
set -e
cd "$(dirname "$0")/../.."
APP="build/Build/Products/Release/FPM Music Live.app"
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist" 2>/dev/null || echo "1.0")
TMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
STAGE="$TMP/dmg-stage"
rm -rf "$STAGE" && mkdir -p "$STAGE/.background" dist
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applicazioni"
# Sfondo nitido anche sugli schermi Retina (1x + 2x in un unico TIFF).
tiffutil -cathidpicheck tools/dmg/sfondo.png tools/dmg/sfondo@2x.png -out "$STAGE/.background/sfondo.tiff" 2>/dev/null \
  || cp tools/dmg/sfondo.png "$STAGE/.background/sfondo.tiff"
DMG="dist/FPM-Music-Live-$VER.dmg"
VOL="FPM Music Live"
RW="$TMP/fpm-rw.dmg"
rm -f "$DMG" "$RW"
hdiutil create -volname "$VOL" -srcfolder "$STAGE" -ov -format UDRW -fs HFS+ "$RW"
DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | grep -E '^/dev/' | head -1 | awk '{print $1}')
sleep 2
# Finestra del disco: sfondo, icone grandi, app a sinistra e Applicazioni a destra.
osascript <<OSA || echo "ATTENZIONE: impaginazione della finestra non riuscita (il DMG resta valido)"
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 562}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 104
    set text size of opts to 13
    set background picture of opts to file ".background:sfondo.tiff"
    set position of item "FPM Music Live.app" of container window to {165, 285}
    set position of item "Applicazioni" of container window to {495, 285}
    update without registering applications
    delay 2
    close
  end tell
end tell
OSA
# Icona del disco = icona dell'app.
cp "$APP/Contents/Resources/AppIcon.icns" "/Volumes/$VOL/.VolumeIcon.icns" 2>/dev/null && SetFile -a C "/Volumes/$VOL" 2>/dev/null || true
sync
hdiutil detach "$DEV" -quiet || hdiutil detach "$DEV" -force -quiet
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
rm -f "$RW"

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
