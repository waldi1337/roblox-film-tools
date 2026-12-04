"""Colour/brightness check against the niche targets (SKILL.md 0bh.2-3).
Usage:
  python colorcheck.py <clip folder with sNN.mp4 | video.mp4> [CROP=W:H:X:Y env for a raw capture]
Per clip (or per 5 s of a single video) prints median Y, contrast, p5, saturation, warmth (R-B)
and flags values outside the targets. Frames that are magenta/green cards or near-black are skipped.
Caption band (rows 47-87 % of the 9:16 frame) is masked so burned captions don't skew it.
"""
import sys, os, glob, subprocess, numpy as np, cv2

# film-level targets (medians of all day / all night frames) = medians of the niche channels, Nov 2026
DAY = dict(Y=(105, 120), C=(48, 57), p5=(15, 255), S=(0, 135), warm=(-5, 42))
NIGHT = dict(Y=(40, 60), C=(0, 50), p5=(0, 255), S=(0, 160), warm=(-25, -10))
# per-shot bands = p10-p90 of 5-second windows of the niche channels (single shots vary a lot there too)
DAYS = dict(Y=(61, 161), C=(39, 70), S=(61, 177), warm=(-42, 74))
NIGHTS = dict(Y=(24, 67), C=(0, 62), S=(0, 216), warm=(-65, -4))

def frames(f):
    vf = "fps=2,scale=180:320"
    crop = os.environ.get("CROP")
    if crop: vf = f"crop={crop}," + vf
    raw = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", f, "-vf", vf,
                          "-f", "rawvideo", "-pix_fmt", "bgr24", "-"], capture_output=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, 320, 180, 3)

def stat(im):
    m = np.ones((320, 180), bool); m[150:280] = False
    b, g, r = [im[..., i][m].astype(float).mean() for i in range(3)]
    if (r > 150 and b > 150 and g < 90) or (g > 140 and r < 90 and b < 90): return None   # cards
    y = cv2.cvtColor(im, cv2.COLOR_BGR2GRAY)[m].astype(float)
    if y.mean() < 8: return None
    s = cv2.cvtColor(im, cv2.COLOR_BGR2HSV)[..., 1][m].mean()
    return dict(Y=y.mean(), C=y.std(), p5=np.percentile(y, 5), S=s, warm=r - b, night=y.mean() < 75 and b > r)

def report(label, st, film=False):
    st = [s for s in st if s]
    if not st: return 0
    night = np.mean([s["night"] for s in st]) > 0.5
    tgt = (NIGHT if night else DAY) if film else (NIGHTS if night else DAYS)
    med = {k: float(np.median([s[k] for s in st])) for k in ("Y","C","p5","S","warm")}
    bad = [f"{k} {med[k]:.0f} (cel {lo}-{hi})" for k, (lo, hi) in tgt.items() if not lo <= med[k] <= hi]
    tag = "NOC " if night else "DZIEN"
    print(f"{label:>10} {tag} Y{med['Y']:4.0f} C{med['C']:3.0f} p5{med['p5']:4.0f} S{med['S']:4.0f} R-B{med['warm']:4.0f}  " + ("OK" if not bad else "FAIL: " + "; ".join(bad)))
    return len(bad) > 0

src = sys.argv[1]
fails = 0; allst = []
print("-- ujecia (pasmo p10-p90 kanalow niszy) --")
if os.path.isdir(src):
    for f in sorted(glob.glob(os.path.join(src, "s*.mp4"))):
        st = [stat(im) for im in frames(f)]; allst += st
        fails += report(os.path.basename(f)[:-4], st)
else:
    fr = frames(src)
    for i in range(0, len(fr), 10):
        st = [stat(im) for im in fr[i:i + 10]]; allst += st
        fails += report(f"{i/2:.0f}s", st)
allst = [s for s in allst if s]
print("-- caly film (mediany kanalow niszy) --")
ff = report("DZIEN", [s for s in allst if not s["night"]], True) + report("NOC", [s for s in allst if s["night"]], True)
print("COLORCHECK OK" if not (fails or ff) else f"COLORCHECK: {fails} ujec poza pasmem, {ff} grup filmu poza celem")
