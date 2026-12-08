#!/bin/bash
# Compila l'app universale (Intel + Apple Silicon), firmata solo localmente.
set -e
cd "$(dirname "$0")/../.."
xcodebuild -project FPMStudioLive.xcodeproj -scheme FPMStudioLive -configuration Release \
  -derivedDataPath build ARCHS="x86_64 arm64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build
