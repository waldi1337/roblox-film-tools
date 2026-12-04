import ctypes as _ct, sys as _sy, os as _os, time as _tm
if _sy.platform=='win32':  # 24.11.2026: Normal priority; Idle only while a capture holds a fresh rec.lock (rec_bg.ps1 also demotes us during captures)
    _lk=_os.path.join(_os.environ.get('TEMP',''),'rec.lock'); _rec=_os.path.exists(_lk) and _tm.time()-_os.path.getmtime(_lk)<900
    _ct.windll.kernel32.SetPriorityClass(_ct.windll.kernel32.GetCurrentProcess(), 0x40 if _rec else 0x20)
r"""Usage: python storyboard.py <take> <first> <last> [k=3] [motion=12,15-18] [mk=8]   (env KSZ = work dir)
Cuts a storyboard capture made with ServerStorage.Storyboard (Storyboard.lua) into 9:16 contact sheets:
  <work>\sb\<take>_NN.png   - every shot, k frames side by side (start / middle / end), 6 shots per row, 36 per sheet
  <work>\sb\<take>_mot.png  - motion shots, one row of mk frames per shot
The caption band (y 1180-1460 of 1920) is drawn as a thin yellow frame, labels = shot number.
Input: <work>\rec\<take>.mp4 + <work>\shots_d.json (same order as Storyboard.lua: per shot k samples, then mk motion samples).
Check on the sheets (skill 0j): framing / heads in the crop and out of the caption band, dark shots, hidden faces,
missing story props, cameras inside walls, back of heads, foreground clutter, hover outlines; on the motion sheet:
doors through frames, bodies through furniture/people, sliding walks."""
import subprocess, json, sys, os, numpy as np
from PIL import Image, ImageDraw

take, a, b = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
k = int(sys.argv[4]) if len(sys.argv) > 4 else 3
motion = set()
if len(sys.argv) > 5 and sys.argv[5] not in ("", "-"):
    for p in sys.argv[5].split(","):
        if "-" in p:
            x, y = map(int, p.split("-")); motion.update(range(x, y + 1))
        else:
            motion.add(int(p))
mk = int(sys.argv[6]) if len(sys.argv) > 6 else 8
D = os.environ.get("KSZ", os.path.join(os.environ.get("TEMP", "."), "ksz"))
src = os.path.join(D, "rec", take + ".mp4")
out = os.path.join(D, "sb"); os.makedirs(out, exist_ok=True)
dur = {s[0]: s[1] for s in json.load(open(os.path.join(D, "shots_d.json")))}

seq = []
for n in range(a, b + 1):
    if dur.get(n, 0) > 0:
        seq += [(n, "k", i) for i in range(k)]
        if n in motion:
            seq += [(n, "m", i) for i in range(mk)]

W, H = 96, 54
raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-hwaccel", "cuda", "-i", src, "-vf", f"scale={W}:{H}:flags=area",
                      "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
f = np.frombuffer(raw, np.uint8).reshape(-1, H, W, 3).astype(np.int16)
n = len(f)
c = f[:, 15:40, 38:58].reshape(n, -1, 3).mean(axis=1)
mag = (c[:, 0] > 95) & (c[:, 2] > 95) & (c[:, 0] - c[:, 1] > 55) & (c[:, 2] - c[:, 1] > 55)  # 19.11.2026 "Magnes": dim cards in dark presets
runs, i = [], 0
while i < n:
    if mag[i]:
        j = i
        while j < n and (mag[j] or mag[j + 1:j + 3].any()):
            j += 1
        if j - i >= 4:
            runs.append((i, j))
        i = j
    else:
        i += 1
# the capture can start late (start card cut) -> drop runs before the longest early run (= start card, 3 s)
first = max(range(min(len(runs), 3)), key=lambda q: runs[q][1] - runs[q][0]) if runs else 0
runs = runs[first:]
# INSAFTER=56,63 (19.11.2026 "Jajko"): a card lost under a heavy shot shows as a double gap in gaps.py ("odd gap at run a -> a+1");
# list those run indices here and a dummy card is inserted between them, so the sample labels stay aligned.
for ia in sorted([int(x) for x in os.environ.get("INSAFTER", "").split(",") if x], reverse=True):
    m = (runs[ia][1] + runs[ia + 1][0]) // 2; runs.insert(ia + 1, (m, m + 1))
for sp in [int(x) for x in os.environ.get("SPLIT", "").split(",") if x]:
    for q, (ra, rb) in enumerate(runs):
        if ra == sp:
            runs[q:q + 1] = [(ra, ra + 10), (rb - 10, rb)]
            break
if os.environ.get("TRUNC"): runs = runs[:len(seq) + 1]  # 19.11.2026 "Przezwisko": capture ended before the storyboard -> drop extra/partial runs, re-record the missing shots
print("frames", n, "magenta runs", len(runs), "samples", len(seq))
if len(runs) != len(seq) + 1:
    print("MISMATCH: expected", len(seq) + 1, "runs; first runs", runs[:6], "last", runs[-4:])
    print("-> capture lost/frozen part, or shots_d.json differs from the Play module (d, missing shots). Record again.")
    sys.exit(2)

# viewport box from a full-res frame in the middle of the start card
mid = (runs[0][0] + runs[0][1]) / 2
r0 = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", src, "-vf", f"select=eq(n\\,{int(mid)})", "-fps_mode", "passthrough",
                     "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
_wh = subprocess.run(["ffprobe","-v","error","-select_streams","v:0","-show_entries","stream=width,height","-of","csv=p=0",src],capture_output=True,text=True).stdout.strip().split(",")
img = np.frombuffer(r0, np.uint8).reshape(int(_wh[1]), int(_wh[0]), 3).astype(np.int16)  # 22.11.2026: capture size varies (DLDSR 2880x1598)
m = (img[:, :, 0] > 150) & (img[:, :, 1] < 90) & (img[:, :, 2] > 150)
ys, xs = np.where(m)
vx0, vx1, vy0, vy1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
vh = vy1 - vy0
cw = int(round(vh * 9 / 16)) // 2 * 2
cx = int(vx0 + (vx1 - vx0 - cw) / 2) // 2 * 2
TW, TH = 120, 213
picks = [runs[q][1] + int(0.75 * (runs[q + 1][0] - runs[q][1])) for q in range(len(seq))]
thumbs = {}
# 24.11.2026: ONE streaming pass (GPU decode) instead of one full decode per 80 picks; same crop/scale -> same thumbnails
_want = {}
for q, p in enumerate(picks): _want.setdefault(p, []).append(q)
_fs = TW * TH * 3
_pr = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-hwaccel", "cuda", "-i", src, "-vf",
                        f"crop={cw}:{vh // 2 * 2}:{cx}:{vy0},scale={TW}:{TH}:flags=area",
                        "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE, bufsize=_fs * 8)
_last = max(picks)
for fi in range(_last + 1):
    bb = _pr.stdout.read(_fs)
    if len(bb) < _fs: break
    for q in _want.get(fi, ()):
        thumbs[q] = Image.fromarray(np.frombuffer(bb, np.uint8).reshape(TH, TW, 3).copy())
_pr.kill()
if len(thumbs) != len(seq):
    print("WARNING: extracted", len(thumbs), "of", len(seq), "frames")

def mark(im, label):
    d = ImageDraw.Draw(im)
    y0, y1 = int(1180 / 1920 * TH), int(1460 / 1920 * TH)
    d.rectangle([0, y0, TW - 1, y1], outline=(255, 220, 0))
    d.rectangle([0, 0, 34, 12], fill=(0, 0, 0)); d.text((2, 0), label, fill=(255, 255, 255))
    return im

main = [(q, s) for q, s in enumerate(seq) if s[1] == "k"]
per_row, rows = 6, 6
G = 4
shotsK = []
for q, s in main:
    if s[2] == 0:
        shotsK.append([])
    shotsK[-1].append((q, s[0]))
sheets = 0
for p in range(0, len(shotsK), per_row * rows):
    chunk = shotsK[p:p + per_row * rows]
    nr = (len(chunk) + per_row - 1) // per_row
    sheet = Image.new("RGB", (per_row * (k * TW + G * 3), nr * (TH + G)), (40, 40, 40))
    for j, sh in enumerate(chunk):
        x0 = (j % per_row) * (k * TW + G * 3); y0 = (j // per_row) * (TH + G)
        for z, (q, num) in enumerate(sh):
            if q in thumbs:
                sheet.paste(mark(thumbs[q], str(num)), (x0 + z * TW, y0))
    sheets += 1
    sheet.save(os.path.join(out, f"{take}_{sheets:02d}.png"))
mot = {}
for q, s in enumerate(seq):
    if s[1] == "m":
        mot.setdefault(s[0], []).append(q)
if mot:
    sheet = Image.new("RGB", (mk * TW, len(mot) * (TH + G)), (40, 40, 40))
    for r, (num, qs) in enumerate(mot.items()):
        for z, q in enumerate(qs):
            if q in thumbs:
                sheet.paste(mark(thumbs[q], str(num)), (z * TW, r * (TH + G)))
    sheet.save(os.path.join(out, f"{take}_mot.png"))
print("sheets", sheets, "+ motion" if mot else "", "->", out, "crop", cw, vh, cx, vy0)

# 25.11.2026 (speed, "Dlaczego": the 2nd full take was recorded mostly because the class was too dark, Y 70, and grading fixed it
# afterwards anyway): brightness per light preset from the storyboard thumbnails (no extra decode), same mask as colorcheck.py
# (caption rows 47-87 % out). Histograms go to sb/<take>_grade.json; ALL sb/*_grade.json are merged into <work>\grademap_sb.json =
# proposed GRADEMAP ("L:<preset>": "eq=gamma=G") that brings each preset's mean Y to the niche target (day 112, night 50).
# Use it for the full take's post.py (GRADEMAP=...) instead of re-recording for colour; gamma outside 0.8-1.45 = fix the light in Studio.
# A re-recorded storyboard of the same take name overwrites its own histogram; delete old sb/*_grade.json after a light change.
try:
    LPm = {s[0]: (s[2] if len(s) > 2 else "?") for s in json.load(open(os.path.join(D, "shots_d.json")))}
    hist = {}
    for q, (num, kind, _i) in enumerate(seq):
        if kind != "k" or q not in thumbs: continue
        g = np.asarray(thumbs[q].convert("L"))
        hh = g.shape[0]; body = np.vstack([g[:int(hh * 0.47)], g[int(hh * 0.875):]])
        if body.mean() < 8: continue
        rgb = np.asarray(thumbs[q]).astype(float); nt = body.mean() < 75 and rgb[..., 2].mean() > rgb[..., 0].mean()  # colorcheck.py night rule
        h = hist.setdefault(str(LPm.get(num, "?")), [0] * 258); h[256 + int(nt)] += 1
        for v, cnt in zip(*np.unique(body, return_counts=True)): h[int(v)] += int(cnt)
    json.dump(hist, open(os.path.join(out, f"{take}_grade.json"), "w"))
    allh = {}
    for gf in sorted(os.listdir(out)):
        if gf.endswith("_grade.json"):
            for p, h in json.load(open(os.path.join(out, gf))).items():
                allh[p] = [x + y for x, y in zip(allh.get(p, [0] * 258), h)]
    lv = np.arange(256) / 255.0; gm = {}
    for p, h in sorted(allh.items()):
        h = np.array(h, float); nfr = h[256:]; h = h[:256]
        if h.sum() == 0: continue
        y0 = float((h * lv).sum() / h.sum() * 255)
        night = nfr[1] > nfr[0]  # same day/night split as colorcheck.py on the finished film
        tgt, band = (50, (40, 60)) if night else (112, (105, 120))
        lo, hi = 0.5, 2.5
        for _ in range(30):
            g_ = (lo + hi) / 2
            if (h * lv ** (1 / g_)).sum() / h.sum() * 255 < tgt: lo = g_
            else: hi = g_
        g_ = round((lo + hi) / 2, 2)
        ok = band[0] <= y0 <= band[1] or p in os.environ.get("GRADEKEEP", "").split(",")  # GRADEKEEP=szaro: planned darker/brighter mood
        note = "OK" if ok else (f"gamma {g_}" + ("  -> TOO FAR: change the light preset in Studio" if not 0.8 <= g_ <= 1.45 else ""))
        print(f"GRADE {p:>10}: Y {y0:5.1f} (target {band[0]}-{band[1]}) {note}")
        if not ok: gm[f"L:{p}"] = f"eq=gamma={min(1.45, max(0.8, g_))}"
    json.dump(gm, open(os.path.join(D, "grademap_sb.json"), "w"), indent=0)
    print(f"GRADEMAP proposal -> {os.path.join(D, 'grademap_sb.json')} ({len(gm)} presets; merged from every sb/*_grade.json)")
except Exception as e:
    print("GRADE proposal skipped:", e)

# 24.11.2026 (speed, "Gwiazdy": burnt faces and too-bright frames were found only after the full take): light check of the
# storyboard samples, same rules as review_sheet.py LIGHT (blown > 3 %, crushed > 55 % of the 9:16 frame without the caption
# band) and facecheck.py (clipped >= 250 pixels > 20 % of a head box from heads.json = Gates.heads). On by default when
# <work>\heads.json exists or LIGHTCHECK=1; one extra GPU decode pass. Fix the light preset BEFORE the full take.
if os.environ.get("LIGHTCHECK", "1" if os.path.exists(os.path.join(D, "heads.json")) else "0") != "0":
    hp = os.path.join(D, "heads.json"); heads = json.load(open(hp)) if os.path.exists(hp) else {}
    LW, LH = 270, 480; lfs = LW * LH
    pr = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-hwaccel", "cuda", "-i", src, "-vf",
                           f"crop={cw}:{vh // 2 * 2}:{cx}:{vy0},scale={LW}:{LH}:flags=area,format=gray",
                           "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "gray", "-"], stdout=subprocess.PIPE, bufsize=lfs * 8)
    worst = {}
    for fi in range(_last + 1):
        bb = pr.stdout.read(lfs)
        if len(bb) < lfs: break
        for q in _want.get(fi, ()):
            g = np.frombuffer(bb, np.uint8).reshape(LH, LW)
            body = np.vstack([g[:int(LH * 1180 / 1920)], g[int(LH * 1460 / 1920):]])
            blown, crushed = 100 * (body > 245).mean(), 100 * (body < 10).mean()
            fb = 0.0; who = ""
            for x0, y0, x1, y1, nm in heads.get(str(seq[q][0]), []):
                cxh, cyh, hw, hh = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) * 0.35, (y1 - y0) * 0.35
                aa = g[int((cyh - hh) * LH):int((cyh + hh) * LH) + 1, int((cxh - hw) * LW):int((cxh + hw) * LW) + 1]
                if aa.size >= 30 and 100 * (aa >= 250).mean() > fb: fb, who = 100 * (aa >= 250).mean(), nm
            n0 = seq[q][0]; w = worst.get(n0, (0, 0, 0, ""))
            worst[n0] = (max(w[0], blown), max(w[1], crushed), max(w[2], fb), who if fb >= w[2] else w[3])
    pr.kill()
    bad = [(n0, w) for n0, w in sorted(worst.items()) if w[0] > 3 or w[1] > 55 or w[2] > 20]
    for n0, w in bad: print(f"LIGHT shot {n0}: blown {w[0]:.1f}% crushed {w[1]:.1f}% face-burnt {w[2]:.0f}% {w[3]}")
    print(f"LIGHTCHECK: {len(bad)} shots flagged of {len(worst)}" + ("" if heads else " (no heads.json: face check off)"))
