#!/bin/bash
# Inserisce la chiave del codice di attivazione (solo se ATTIVAZIONE=si e c'è il segreto FPM_ACTIVATION_SECRET).
set -e
cd "$(dirname "$0")/../.."
if [ "${ATTIVAZIONE:-no}" = "si" ] && [ -n "$FPM_ACTIVATION_SECRET" ]; then
  python3 - <<'PY'
import os
key = os.environ["FPM_ACTIVATION_SECRET"].strip().replace(" ", "").upper().encode()
mask = b"FPM-Studio-Live-2026"
masked = ", ".join(str(b ^ mask[i % len(mask)]) for i, b in enumerate(key))
p = "FPMStudioLive/Core/LicenseSecret.swift"
src = open(p).read().replace("static let masked: [UInt8] = []", "static let masked: [UInt8] = [" + masked + "]")
open(p, "w").write(src)
print("Attivazione richiesta in questa versione")
PY
else
  echo "Attivazione disattivata (ATTIVAZIONE=${ATTIVAZIONE:-no}) o segreto assente: versione senza codice"
fi
