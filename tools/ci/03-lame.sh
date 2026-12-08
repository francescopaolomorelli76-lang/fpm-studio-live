#!/bin/bash
# LAME nativo per MP3 velocissimi: libreria LGPL separata, universale, in Contents/Frameworks.
set -e
cd "$(dirname "$0")/../.."
APP="build/Build/Products/Release/FPM Studio Live.app"
W="$(mktemp -d)"
curl -fsSL -o "$W/lame.tar.gz" https://downloads.sourceforge.net/project/lame/lame/3.100/lame-3.100.tar.gz
for a in arm64 x86_64; do
  rm -rf "$W/src" && mkdir "$W/src" && tar xzf "$W/lame.tar.gz" -C "$W/src" --strip-components 1
  sed -i '' '/lame_init_old/d' "$W/src/include/libmp3lame.sym"
  host=$([ $a = arm64 ] && echo aarch64-apple-darwin || echo x86_64-apple-darwin)
  (cd "$W/src" && ./configure --host=$host --disable-frontend --disable-static --enable-shared \
     CC="clang -arch $a" CFLAGS="-O3 -mmacosx-version-min=12.0" LDFLAGS="-mmacosx-version-min=12.0" > /dev/null \
     && make -j4 > /dev/null)
  cp "$W/src/libmp3lame/.libs/libmp3lame.0.dylib" "$W/libmp3lame-$a.dylib"
done
lipo -create "$W/libmp3lame-arm64.dylib" "$W/libmp3lame-x86_64.dylib" -output "$W/libmp3lame.dylib"
install_name_tool -id @rpath/libmp3lame.dylib "$W/libmp3lame.dylib"
mkdir -p "$APP/Contents/Frameworks"
cp "$W/libmp3lame.dylib" "$APP/Contents/Frameworks/"
codesign --force -s - "$APP/Contents/Frameworks/libmp3lame.dylib"
codesign --force -s - --entitlements FPMStudioLive/Resources/FPMStudioLive.entitlements "$APP"
lipo -info "$APP/Contents/Frameworks/libmp3lame.dylib"
echo "LAME nativo incluso"
