#!/bin/bash
# Stampa il thread che si è bloccato nell'ultimo rapporto di crash di FPM Music Live (se c'è).
F=$(ls -t ~/Library/Logs/DiagnosticReports/*FPM* 2>/dev/null | head -1)
[ -z "$F" ] && { echo "Nessun rapporto di crash"; exit 0; }
echo "Rapporto: $F"
python3 - "$F" <<'PY'
import json, sys
t = open(sys.argv[1]).read()
parts = t.split("\n", 1)
try:
    d = json.loads(parts[1])
except Exception:
    print(t[:6000]); sys.exit()
print("Eccezione:", d.get("exception"), "| termination:", d.get("termination", {}).get("indicator"))
for k in ("asi", "lastExceptionBacktrace"):
    if k in d: print(k, str(d[k])[:1500])
ft = d.get("faultingThread", 0)
imgs = d.get("usedImages", [])
for fr in d["threads"][ft]["frames"][:40]:
    img = imgs[fr["imageIndex"]]["name"] if fr.get("imageIndex", -1) < len(imgs) else "?"
    print(f'{img:28s} {fr.get("symbol", "?")}  +{fr.get("symbolLocation", "")}  {fr.get("sourceFile", "")}:{fr.get("sourceLine", "")}')
PY
