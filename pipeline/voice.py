import ctypes as _ct, sys as _sy
if _sy.platform=='win32': _ct.windll.kernel32.SetPriorityClass(_ct.windll.kernel32.GetCurrentProcess(), 0x40)  # 12.11.2026: Idle priority (ffmpeg children inherit it) so encodes never slow a Studio take
"""Obróbka głosu (Adam): cięcie pauz + taśma. Duch: L01..L16 w GenAIPro/duch_s."""
import subprocess, json, os, sys, numpy as np, librosa, soundfile as sf
SR = 48000
HOP = 240
W = os.path.join(os.environ["TEMP"], "duch")
SRC = os.path.join(os.environ["USERPROFILE"], "Documents", "GenAIPro", "duch_s")

def cut(inp, out, quiet_db=-30, floor_db=-50, min_pause=0.10, gap=0.06, max_tail=0.15, max_head=0.06):
    y, _ = librosa.load(inp, sr=SR, mono=True)
    rms = librosa.feature.rms(y=y, frame_length=4 * HOP, hop_length=HOP, center=True)[0]
    db = 20 * np.log10(rms / (rms.max() + 1e-12) + 1e-12)
    quiet = db < quiet_db
    n = len(db); cuts = []; i = 0
    while i < n:
        if not quiet[i]:
            i += 1; continue
        j = i
        while j < n and quiet[j]:
            j += 1
        if (j - i) * HOP / SR >= min_pause and i > 0 and j < n:
            breath = np.median(db[i:j]) > floor_db
            mt, mh = (0.04, 0.03) if breath else (max_tail, max_head)
            t = i
            while t < j and db[t] > floor_db and (t - i) * HOP / SR < mt:
                t += 1
            h = j
            while h > t and db[h - 1] > floor_db and (j - h) * HOP / SR < mh:
                h -= 1
            a = t * HOP + int(gap / 2 * SR); b = h * HOP - int(gap / 2 * SR)
            if b - a > int(0.02 * SR):
                cuts.append((a, b))
        i = j
    parts, pos, xf = [], 0, int(0.008 * SR)
    for a, b in cuts:
        parts.append(y[pos:a]); pos = b
    parts.append(y[pos:])
    outp = parts[0].copy()
    for p in parts[1:]:
        if len(outp) > xf and len(p) > xf:
            w = np.linspace(0, 1, xf)
            outp = np.concatenate([outp[:-xf], outp[-xf:] * (1 - w) + p[:xf] * w, p[xf:]])
        else:
            outp = np.concatenate([outp, p])
    _, (a, b) = librosa.effects.trim(outp, top_db=-floor_db, frame_length=4 * HOP, hop_length=HOP)
    outp = outp[max(0, a - int(0.03 * SR)):min(len(outp), b + int(0.03 * SR))]
    sf.write(out, outp, SR, subtype="PCM_24")
    return len(cuts)

def tape(inp, out, semis=4.25):
    pf = 2 ** (semis / 12)
    af = f"asetrate={SR * pf:.4f},aresample={SR}:filter_size=256:phase_shift=10:cutoff=0.97"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", inp, "-af", af, "-c:a", "pcm_s24le", out], check=True)

if __name__ == "__main__":
    V = os.path.join(W, "voice")
    full, table, gap = [], [], np.zeros(int(0.06 * SR))
    t = 0.0
    for k in range(1, 17):
        raw = os.path.join(SRC, f"L{k:02d}.mp3")
        c = os.path.join(V, f"c{k:02d}.wav"); o = os.path.join(V, f"L{k:02d}.wav")
        cut(raw, c); tape(c, o)
        y, _ = sf.read(o)
        if y.ndim > 1: y = y.mean(1)
        if full: full.append(gap); t += 0.06
        table.append({"start": round(t, 4), "end": round(t + len(y) / SR, 4)})
        full.append(y); t += len(y) / SR
        os.remove(c)
    sf.write(os.path.join(V, "voice_full.wav"), np.concatenate(full), SR, subtype="PCM_24")
    json.dump(table, open(os.path.join(V, "lines.json"), "w"), indent=1)
    for k, r in enumerate(table, 1): print(k, r["start"], r["end"], round(r["end"] - r["start"], 3))
    print("total", round(t, 3))
