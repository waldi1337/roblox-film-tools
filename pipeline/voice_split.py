"""Gęsi: jeden plik lektora -> podział na linie (VTT + pauzy) -> cut + tape per linia -> voice_full.wav + lines.json."""
import os, re, json, sys
import numpy as np, librosa, soundfile as sf
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from voice import cut, tape, SR, HOP

W = os.environ.get("KSZ", os.path.join(os.environ["TEMP"], "gesi"))  # work folder: voice\<film>_full.mp3/.vtt + lines.txt
V = os.path.join(W, "voice")
RAW = os.path.join(V, os.environ.get("VFULL", "gesi_full") + ".mp3")
VTT = os.path.join(V, os.environ.get("VFULL", "gesi_full") + ".vtt")

_LT = os.path.join(W, "lines_tts.txt")  # 19.11.2026 ("Jajko"): spoken form (numbers as words, "Pip!" as read) for matching the VTT; captions keep lines.txt
LINES = open(_LT if os.path.exists(_LT) else os.path.join(W, "lines.txt"), encoding="utf-8").read().strip().split("\n")

def norm(s):
    return re.sub(r"[^a-ząćęłńóśźż]", "", s.lower())

# 1. znaki VTT z czasem
cues = re.findall(r"(\d\d:\d\d:\d\d[,.]\d+) --> (\d\d:\d\d:\d\d[,.]\d+)\n(.*?)(?:\n\n|\Z)",
                  open(VTT, encoding="utf-8").read().replace("\r", ""), re.S)
def ts(x):
    h, m, s = x.replace(",", ".").split(":"); return int(h) * 3600 + int(m) * 60 + float(s)
stream, times = "", []
for a, b, txt in cues:
    n = norm(txt); a, b = ts(a), ts(b)
    for i, ch in enumerate(n):
        stream += ch; times.append(a + (b - a) * (i + 0.5) / max(1, len(n)))

# 2. start każdej linii w oryginale
y, _ = librosa.load(RAW, sr=SR, mono=True)
rms = librosa.feature.rms(y=y, frame_length=4 * HOP, hop_length=HOP)[0]
db = 20 * np.log10(rms / rms.max() + 1e-12)
pos, starts = 0, []
for k, L in enumerate(LINES):
    key = norm(L)[:14]
    j = stream.find(key, pos)
    assert j >= 0, (k, L)
    pos = j + len(key)
    starts.append(times[j])
# przyciągnij do środka najbliższej pauzy (cichy odcinek) przed słowem
cuts = [0]
FIX = {}  # e.g. {33: 146.80} = line 33 starts at 146.80 s of the raw file  # ręczne granice (s w oryginale)
for kk, t in enumerate(starts[1:], 2):
    if kk in FIX: cuts.append(int(FIX[kk] * SR)); continue
    c = int(t * SR / HOP)
    lo, hi = max(0, c - int(1.2 * SR / HOP)), min(len(db), c + int(0.4 * SR / HOP))
    seg = db[lo:hi]
    q = seg < -35
    best, bl, i = None, 0, 0
    while i < len(q):
        if q[i]:
            j = i
            while j < len(q) and q[j]: j += 1
            mid = (i + j) // 2
            score = min(j - i, 30) - abs(lo + mid - c) * 0.5
            if best is None or score > bl: best, bl = lo + mid, score
            i = j
        else: i += 1
    cuts.append((best if best is not None else c) * HOP)
cuts.append(len(y))

full, table, gap, t = [], [], np.zeros(int(0.06 * SR)), 0.0
for k in range(len(LINES)):
    r = os.path.join(V, f"r{k+1:02d}.wav"); c = os.path.join(V, f"c{k+1:02d}.wav"); o = os.path.join(V, f"L{k+1:02d}.wav")
    sf.write(r, y[cuts[k]:cuts[k + 1]], SR, subtype="PCM_24")
    cut(r, c); tape(c, o)
    z, _ = sf.read(o)
    if z.ndim > 1: z = z.mean(1)
    if full: full.append(gap); t += 0.06
    table.append({"start": round(t, 4), "end": round(t + len(z) / SR, 4), "text": LINES[k]})
    full.append(z); t += len(z) / SR
    os.remove(r); os.remove(c)
sf.write(os.path.join(V, "voice_full.wav"), np.concatenate(full), SR, subtype="PCM_24")
json.dump(table, open(os.path.join(V, "lines.json"), "w", encoding="utf-8"), indent=1, ensure_ascii=False)
for k, rr in enumerate(table, 1): print(k, rr["start"], round(rr["end"] - rr["start"], 2), rr["text"][:40].encode("ascii", "replace").decode())
print("total", round(t, 3))




