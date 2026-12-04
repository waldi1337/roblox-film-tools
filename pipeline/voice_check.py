"""voice_check.py (Pan Grymas, 05.11.2026): proves the narrator track is complete before the final mix.
Usage: set KSZ (work folder) and VFULL (raw file name without .mp3), then: python voice_check.py
1. voice\voice_full.wav must equal L01..Lnn.wav joined with 0.06 s gaps (nobody muted/edited it afterwards).
2. For every line, speech frames (> -38 dB of the raw file's peak) in the raw split segment must survive cut()
   (a loss > 0.04 s = a word or word ending cut away -> fix FIX/cut settings, never ship it).
Prints OK or the problems; exit code 1 on any problem."""
import os, sys, glob, numpy as np, soundfile as sf, librosa
W = os.environ["KSZ"]; V = os.path.join(W, "voice")
sys.path.insert(0, W); sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from voice import SR, HOP
bad = []
# 1. integrity of voice_full.wav
Ls = sorted(glob.glob(os.path.join(V, "L[0-9][0-9].wav")))
parts = []
for i, p in enumerate(Ls):
    z, _ = sf.read(p); z = z.mean(1) if z.ndim > 1 else z
    if i: parts.append(np.zeros(int(0.06 * SR)))
    parts.append(z)
ref = np.concatenate(parts)
vf, _ = sf.read(os.path.join(V, "voice_full.wav")); vf = vf.mean(1) if vf.ndim > 1 else vf
if len(vf) != len(ref):
    bad.append(f"voice_full length {len(vf)} != joined lines {len(ref)}")
else:
    d = np.abs(vf - ref); idx = np.where(d > 1e-4)[0]
    if len(idx):
        runs, s0, p0 = [], idx[0], idx[0]
        for k in idx[1:]:
            if k - p0 > 4800: runs.append((s0 / SR, p0 / SR)); s0 = k
            p0 = k
        runs.append((s0 / SR, p0 / SR))
        bad.append("voice_full.wav was edited after the split at: " + ", ".join(f"{a:.2f}-{b:.2f}s" for a, b in runs))
# 2. speech lost by the pause cutter (re-creates the split boundaries)
src = open(os.path.join(W, "voice_split.py"), encoding="utf-8-sig").read().split("full, table")[0]
g = {"__file__": os.path.join(W, "voice_split.py")}
exec(src, g)
y, cuts, LINES, rms = g["y"], g["cuts"], g["LINES"], g["rms"]
gref = rms.max()
def speech(x):
    r = librosa.feature.rms(y=x, frame_length=4 * HOP, hop_length=HOP)[0]
    return ((20 * np.log10(r / gref + 1e-12)) > -38).sum() * HOP / SR
# pauses that cut() removes: a steady-level stretch (std < 4 dB, median between -50 and -30 dB of the line peak)
# is a breath (removed on purpose); anything else that holds frames > -38 dB of the global peak is a word part.
for k in range(len(LINES)):
    seg = y[cuts[k]:cuts[k + 1]]
    r = librosa.feature.rms(y=seg, frame_length=4 * HOP, hop_length=HOP)[0]
    db = 20 * np.log10(r / (r.max() + 1e-12) + 1e-12); gdb = 20 * np.log10(r / gref + 1e-12)
    q = db < -30; i = 0; lost = 0.0
    while i < len(q):
        if not q[i]: i += 1; continue
        j = i
        while j < len(q) and q[j]: j += 1
        if (j - i) * HOP / SR >= 0.10 and i > 0 and j < len(q):
            seg_db = db[i:j]; loud = seg_db[seg_db > -60]
            breath = len(loud) > 0.6 * (j - i) and -50 < np.median(seg_db) < -30 and np.std(loud) < 4
            # cut() keeps max 0.15 s of word tail and 0.06 s of onset; the rest of a non-breath pause is removed
            kept = int(0.21 * SR / HOP)
            sp = (gdb[i:j] > -38).sum() - kept
            if not breath and sp > 0: lost += sp * HOP / SR
        i = j
    if lost > 0.04: bad.append(f"line {k+1}: ~{lost:.2f}s of word sound inside cut pauses ({LINES[k][:40]})")
print("OK: voice complete" if not bad else "PROBLEMS:\n" + "\n".join(bad))
sys.exit(1 if bad else 0)
