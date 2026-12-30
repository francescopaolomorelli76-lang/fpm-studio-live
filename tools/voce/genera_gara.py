# Genera le frasi della Sfida karaoke con la voce "Sara" (Kokoro-82M, Apache 2.0).
# Uso: python3 genera_gara.py <cartella_modello_kokoro> <cartella_uscita>
import sys, re, unicodedata, numpy as np, lameenc
K, OUT = sys.argv[1], sys.argv[2]
from kokoro_onnx import Kokoro
np.savez(f"{K}/voices.npz", if_sara=np.fromfile(f"{K}/if_sara.bin", dtype=np.float32).reshape(-1, 1, 256))
k = Kokoro(f"{K}/model.onnx", f"{K}/voices.npz")

def save(name, text, speed=0.95):
    s, sr = k.create(text, voice="if_sara", speed=speed, lang="it")
    s = np.asarray(s, dtype=np.float32); s = s / (float(np.max(np.abs(s))) or 1.0) * 0.89
    s = np.concatenate([s, np.zeros(int(sr * 0.12), dtype=np.float32)])
    enc = lameenc.Encoder(); enc.set_bit_rate(64); enc.set_in_sample_rate(sr); enc.set_channels(1); enc.set_quality(2)
    open(f"{OUT}/tmb_{name}.mp3", "wb").write(enc.encode((s * 32767).astype(np.int16).tobytes()) + enc.flush())

def key(n):
    n = unicodedata.normalize("NFD", n.lower()); n = "".join(c for c in n if unicodedata.category(c) != "Mn")
    return re.sub(r"[^a-z]", "", n)

U = ["zero","uno","due","tre","quattro","cinque","sei","sette","otto","nove","dieci","undici","dodici","tredici","quattordici",
     "quindici","sedici","diciassette","diciotto","diciannove"]
T = {2:"venti",3:"trenta",4:"quaranta",5:"cinquanta",6:"sessanta",7:"settanta",8:"ottanta",9:"novanta"}
def words(n):
    if n < 20: return U[n]
    if n == 100: return "cento"
    t, u = divmod(n, 10); b = T[t]
    if u in (1, 8): b = b[:-1]
    w = b + (U[u] if u else "")
    return w[:-3] + "tré" if u == 3 else w

frasi = {
    "gara_benvenuti": "Benvenuti alla sfida karaoke! Inquadrate il codice QR, scegliete la vostra canzone e iscrivetevi!",
    "gara_sulpalco": "Sul palco, signore e signori…",
    "gara_prossimo": "il prossimo concorrente!",
    "gara_applauso": "Un grande applauso!",
    "gara_applausometro": "E ora, l'applausometro! Fate sentire i vostri applausi!",
    "gara_stop": "Stop!",
    "gara_hapreso": "Ha conquistato",
    "gara_punti": "punti!",
    "gara_classifica": "Ed ecco la classifica finale della serata!",
    "gara_terzo": "Al terzo posto…",
    "gara_secondo": "Al secondo posto…",
    "gara_primo": "E il vincitore della sfida karaoke è…",
    "gara_con": "con",
    "gara_complimenti": "Complimenti a tutti i cantanti!",
}
for n, t in frasi.items(): save(n, t)
for i in range(101): save(f"n_{i}", words(i))
nomi = open(sys.argv[3] if len(sys.argv) > 3 else __file__.replace("genera_gara.py", "nomi.txt"), encoding="utf-8").read().split()
fatti = set()
for n in nomi:
    kk = key(n)
    if kk and kk not in fatti:
        fatti.add(kk); save(f"nome_{kk}", n + "!")
print("frasi", len(frasi), "numeri 101", "nomi", len(fatti))
