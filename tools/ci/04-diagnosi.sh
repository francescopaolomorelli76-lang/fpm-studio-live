#!/bin/bash
# Fa suonare le consolle karaoke con brani di prova e misura il suono in uscita.
cd "$(dirname "$0")/../.."
BIN="build/Build/Products/Release/FPM Studio Live.app/Contents/MacOS/FPM Studio Live"
FPM_DIAGNOSI_AUDIO=1 "$BIN" > diagnosi.txt 2>&1 &
PID=$!
for i in $(seq 1 120); do kill -0 $PID 2>/dev/null || break; sleep 1; done
kill $PID 2>/dev/null || true
grep "DIAGNOSI" diagnosi.txt || tail -40 diagnosi.txt
exit 0
