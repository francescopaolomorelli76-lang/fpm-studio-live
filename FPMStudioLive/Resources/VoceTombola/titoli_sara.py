# Registra con la voce "Sara" (Kokoro-82M, Apache 2.0) i titoli delle canzoni dell'archivio karaoke
# di FPM Music Live, per la Sfida karaoke. Registra solo i titoli nuovi: rilanciarlo dopo aver aggiunto canzoni.
# Uso sul Mac:  uv run --python 3.12 --with kokoro-onnx --with lameenc python3 titoli_sara.py
import json, os, re, sys, unicodedata, urllib.request
from pathlib import Path

HOME = Path.home()
SUPPORT = [HOME / "Library/Application Support/FPM Studio Live",
           HOME / "Library/Containers/it.fpm.studiolive/Data/Library/Application Support/FPM Studio Live"]
if len(sys.argv) > 1: SUPPORT = [Path(sys.argv[1])]
HF = "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/"

def key(t):
    t = unicodedata.normalize("NFD", t.lower())
    t = "".join(c for c in t if unicodedata.category(c) != "Mn")
    return re.sub(r"[^a-z0-9]", "", t)[:60]

def spoken(t):
    t = re.sub(r"\s*[\(\[].*?[\)\]]", "", t)          # (karaoke), [base], (live)…
    t = re.sub(r"(?i)\b(karaoke|base|midi|kar|instrumental|strumentale)\b", "", t)
    return re.sub(r"\s+", " ", t.replace("_", " ")).strip(" -")

todo = {}
for s in SUPPORT:
    a = s / "archivio.json"
    if not a.exists(): continue
    out = s / "Voce titoli"; out.mkdir(exist_ok=True)
    for it in json.load(open(a, encoding="utf-8")):
        t = spoken(it.get("title", "")); k = key(it.get("title", ""))
        if t and k and not (out / f"tmb_titolo_{k}.mp3").exists(): todo[(out, k)] = t
total = len(todo)
print(f"Titoli da registrare: {total}")
if not total: sys.exit(0)

model_dir = SUPPORT[0] / "Kokoro"; model_dir.mkdir(parents=True, exist_ok=True)
for f, url in [("model.onnx", HF + "onnx/model.onnx"), ("if_sara.bin", HF + "voices/if_sara.bin")]:
    if not (model_dir / f).exists():
        print("Scarico", f, "…"); urllib.request.urlretrieve(url, model_dir / (f + ".part")); os.rename(model_dir / (f + ".part"), model_dir / f)

import numpy as np, lameenc
from kokoro_onnx import Kokoro
np.savez(model_dir / "voices.npz", if_sara=np.fromfile(model_dir / "if_sara.bin", dtype=np.float32).reshape(-1, 1, 256))
k = Kokoro(str(model_dir / "model.onnx"), str(model_dir / "voices.npz"))
for i, ((out, kk), t) in enumerate(todo.items(), 1):
    try:
        s, sr = k.create(t + "!", voice="if_sara", speed=0.95, lang="it")
        s = np.asarray(s, dtype=np.float32); s = s / (float(np.max(np.abs(s))) or 1) * 0.89
        s = np.concatenate([s, np.zeros(int(sr * 0.12), dtype=np.float32)])
        e = lameenc.Encoder(); e.set_bit_rate(64); e.set_in_sample_rate(sr); e.set_channels(1); e.set_quality(2)
        (out / f"tmb_titolo_{kk}.mp3").write_bytes(e.encode((s * 32767).astype(np.int16).tobytes()) + e.flush())
        print(f"[{i}/{total}] {t}")
    except Exception as ex:
        print(f"[{i}/{total}] SALTATO {t}: {ex}")
print("FATTO")
