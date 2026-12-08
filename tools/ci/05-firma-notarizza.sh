#!/bin/bash
# Firma "Developer ID Application" e notarizzazione Apple. Usa le variabili segrete:
# MACOS_CERT_P12 (base64 del .p12), MACOS_CERT_PASSWORD, ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (testo del .p8 o base64).
# Senza certificato non fa nulla (l'app resta firmata solo localmente).
cd "$(dirname "$0")/../.."
CERT_P12="${MACOS_CERT_P12:-$CERT_P12}"
CERT_PASSWORD="${MACOS_CERT_PASSWORD:-$CERT_PASSWORD}"
TMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
# Stessa chiave App Store Connect anche con i nomi usati da Codemagic.
ASC_KEY_ID="${ASC_KEY_ID:-$APP_STORE_CONNECT_KEY_IDENTIFIER}"
ASC_ISSUER_ID="${ASC_ISSUER_ID:-$APP_STORE_CONNECT_ISSUER_ID}"
ASC_KEY_P8="${ASC_KEY_P8:-$APP_STORE_CONNECT_PRIVATE_KEY}"
if [ -z "$CERT_P12" ]; then echo "Nessun certificato Developer ID: l'app resta firmata solo localmente"; exit 0; fi
set -e
KC="$TMP/fpm.keychain-db"; KP=$(uuidgen)
security create-keychain -p "$KP" "$KC"
security set-keychain-settings -lut 21600 "$KC"
security unlock-keychain -p "$KP" "$KC"
echo "$CERT_P12" | base64 --decode > "$TMP/cert.p12"
security import "$TMP/cert.p12" -P "$CERT_PASSWORD" -A -t cert -f pkcs12 -k "$KC"
rm -f "$TMP/cert.p12"
security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
security set-key-partition-list -S apple-tool:,apple: -s -k "$KP" "$KC" > /dev/null
ID=$(security find-identity -v -p codesigning "$KC" | grep "Developer ID Application" | head -1 | sed -E 's/.*"(.*)"/\1/')
if [ -z "$ID" ]; then echo "ERRORE: Nel .p12 non c'è un certificato 'Developer ID Application'"; exit 1; fi
echo "Firmo con: $ID"
APP="build/Build/Products/Release/FPM Studio Live.app"
if [ -d "$APP/Contents/Frameworks" ]; then
  find "$APP/Contents/Frameworks" -name "*.dylib" -exec codesign --force --timestamp --options runtime -s "$ID" {} \;
fi
codesign --force --timestamp --options runtime --entitlements tools/DeveloperID.entitlements -s "$ID" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
if [ -z "$ASC_KEY_P8" ]; then echo "ATTENZIONE: Manca la chiave App Store Connect: app firmata ma NON notarizzata"; exit 0; fi
case "$ASC_KEY_P8" in
  -----BEGIN*) printf '%s\n' "$ASC_KEY_P8" > "$TMP/key.p8" ;;
  *) echo "$ASC_KEY_P8" | base64 --decode > "$TMP/key.p8" ;;
esac
ditto -c -k --keepParent "$APP" "$TMP/notarize.zip"
xcrun notarytool submit "$TMP/notarize.zip" --key "$TMP/key.p8" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" --wait --timeout 30m --output-format json > "$TMP/notary.json" || true
cat "$TMP/notary.json"
if ! grep -q '"status" *: *"Accepted"' "$TMP/notary.json"; then
  SUB=$(sed -E 's/.*"id" *: *"([^"]+)".*/\1/' "$TMP/notary.json" | head -1)
  [ -n "$SUB" ] && xcrun notarytool log "$SUB" --key "$TMP/key.p8" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" || true
  rm -f "$TMP/key.p8"
  echo "ERRORE: Notarizzazione non accettata da Apple"; exit 1
fi
rm -f "$TMP/key.p8"
xcrun stapler staple "$APP"
spctl -a -vv "$APP"
echo "APP FIRMATA E NOTARIZZATA"
