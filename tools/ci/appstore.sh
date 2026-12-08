#!/bin/bash
# Versione Mac App Store / TestFlight: compila con sandbox, firma "Apple Distribution" con il profilo
# Mac App Store, crea il pacchetto .pkg firmato con il certificato "Mac Installer Distribution".
# I certificati e il profilo li prepara Codemagic (app-store-connect fetch-signing-files) nel portachiavi.
# Variabili: BUNDLE_ID, BUILD_NUMBER (numero progressivo della build).
set -e
cd "$(dirname "$0")/../.."
BUNDLE_ID="${BUNDLE_ID:-it.fpm.studiolive}"
BUILD="${BUILD_NUMBER:-1}"
echo "== Compilo la versione App Store (build $BUILD)"
xcodebuild -project FPMStudioLive.xcodeproj -scheme FPMStudioLive -configuration Release \
  -derivedDataPath build ARCHS="x86_64 arm64" ONLY_ACTIVE_ARCH=NO \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" CURRENT_PROJECT_VERSION="$BUILD" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) APPSTORE' \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build
APP="build/Build/Products/Release/FPM Studio Live.app"

echo "== LAME nativo"
bash tools/ci/03-lame.sh || echo "LAME nativo non incluso: si userà il codificatore JavaScript"

echo "== Profilo Mac App Store"
PROFILE=""
for f in "$HOME/Library/MobileDevice/Provisioning Profiles/"*.provisionprofile; do
  [ -f "$f" ] || continue
  security cms -D -i "$f" > /tmp/prof.plist 2>/dev/null || continue
  APPID=$(/usr/libexec/PlistBuddy -c "Print :Entitlements:com.apple.application-identifier" /tmp/prof.plist 2>/dev/null || true)
  case "$APPID" in *".$BUNDLE_ID") PROFILE="$f"; break;; esac
done
[ -n "$PROFILE" ] || { echo "ERRORE: nessun profilo Mac App Store per $BUNDLE_ID"; exit 1; }
TEAM=$(/usr/libexec/PlistBuddy -c "Print :TeamIdentifier:0" /tmp/prof.plist)
echo "Profilo: $PROFILE · Team: $TEAM"
cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"

# Permessi: quelli della sandbox più identificativi di app e team richiesti dall'App Store.
ENT="$(mktemp -d)/app.entitlements"
cp tools/AppStore.entitlements "$ENT"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $TEAM.$BUNDLE_ID" "$ENT"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $TEAM" "$ENT"

APP_ID_NAME=$(security find-identity -v -p codesigning | grep -E '"(Apple Distribution|3rd Party Mac Developer Application)' | head -1 | sed -E 's/.*"(.*)"/\1/')
INST_ID_NAME=$(security find-identity -v | grep -E '"(3rd Party Mac Developer Installer|Mac Installer Distribution)' | head -1 | sed -E 's/.*"(.*)"/\1/')
[ -n "$APP_ID_NAME" ] || { echo "ERRORE: manca il certificato Apple Distribution nel portachiavi"; exit 1; }
[ -n "$INST_ID_NAME" ] || { echo "ERRORE: manca il certificato Mac Installer Distribution nel portachiavi"; exit 1; }
echo "Firma app: $APP_ID_NAME · firma pacchetto: $INST_ID_NAME"

echo "== Firma"
if [ -d "$APP/Contents/Frameworks" ]; then
  find "$APP/Contents/Frameworks" -name "*.dylib" -exec codesign --force --timestamp -s "$APP_ID_NAME" {} \;
fi
codesign --force --timestamp --entitlements "$ENT" -s "$APP_ID_NAME" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -d --entitlements :- "$APP" | grep -c "app-sandbox" > /dev/null && echo "Sandbox attiva"

echo "== Pacchetto .pkg"
mkdir -p dist
productbuild --component "$APP" /Applications --sign "$INST_ID_NAME" "dist/FPM-Studio-Live.pkg"
pkgutil --check-signature "dist/FPM-Studio-Live.pkg" | head -5
ls -la dist/
