#!/bin/bash
# Crea FPM-Studio-Live.zip nella cartella principale del progetto.
set -e
cd "$(dirname "$0")/../.."
ROOT="$(pwd)"
(cd "build/Build/Products/Release" && ditto -c -k --keepParent "FPM Studio Live.app" "$ROOT/FPM-Studio-Live.zip")
ls -la "$ROOT/FPM-Studio-Live.zip"
