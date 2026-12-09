#!/bin/bash
# Crea FPM-Music-Live.zip nella cartella principale del progetto.
set -e
cd "$(dirname "$0")/../.."
ROOT="$(pwd)"
(cd "build/Build/Products/Release" && ditto -c -k --keepParent "FPM Music Live.app" "$ROOT/FPM-Music-Live.zip")
ls -la "$ROOT/FPM-Music-Live.zip"
