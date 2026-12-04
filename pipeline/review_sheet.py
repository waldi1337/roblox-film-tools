r"""Big per-shot review sheets (skill section "PRZEGLAD PRZED DOSTAWA", 21.11.2026).
usage: python review_sheet.py <film.mp4> [shots_d.json] [out_dir]
Writes <out_dir>\rev_NN.png: 6 shots per sheet (2x3, ~1650x1520 px so it is viewed 1:1, never shrunk), for every shot 3 frames side by side
(25%, 50%, 85% of the shot), each frame 270x480, label "shot n  t=mm:ss". Caption band is NOT hidden:
the review checks the finished film exactly as the viewer sees it.
Also prints per shot the % of blown-out pixels (luma > 245) and of crushed pixels (luma < 10)
in the 9:16 frame without the caption band; > 3 % blown or > 55 % crushed = 'LIGHT' flag."""
import ctypes as _ct, sys as _sy, os as _os, time as _tm
if _sy.platform=='win32':  # 24.11.2026: Normal priority; Idle only while a capture holds a fresh rec.lock (rec_bg.ps1 also demotes us during captures)
    _lk=_os.path.join(_os.environ.get('TEMP',''),'rec.lock'); _rec=_os.path.exists(_lk) and _tm.time()-_os.path.getmtime(_lk)<900
    _ct.windll.kernel32.SetPriorityClass(_ct.windll.kernel32.GetCurrentProcess(), 0x40 if _rec else 0x20)
import json, os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont

film = sys.argv[1]
W = os.path.dirname(os.path.abspath(film))
sd = sys.argv[2] if len(sys.argv) > 2 else os.path.join(W, "shots_d.json")
out = sys.argv[3] if len(sys.argv) > 3 else os.path.join(W, "review")
os.makedirs(out, exist_ok=True)
shots = json.load(open(sd))
t = 0.0; items = []
for s in shots:
    n, d = s[0], s[1]
    items.append((n, t, d)); t += d
# 24.11.2026: ONLY="12,15,40" -> sheets only for these shots (corrections: review only retaken shots, rule B)
_only = {int(x) for x in os.environ.get("ONLY", "").split(",") if x.strip()}
if _only: items = [it for it in items if it[0] in _only]; print("ONLY shots:", sorted(_only))

FW, FH = 270, 480
def grab(sec):
    r = subprocess.run(["ffmpeg", "-loglevel", "error", "-ss", f"{sec:.3f}", "-i", film, "-frames:v", "1",
                        "-vf", f"scale={FW}:{FH}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True).stdout
    if len(r) < FW * FH * 3: return np.zeros((FH, FW, 3), np.uint8)
    return np.frombuffer(r, np.uint8)[:FW * FH * 3].reshape(FH, FW, 3)

try: font = ImageFont.truetype("arial.ttf", 18)
except Exception: font = ImageFont.load_default()
per = 6; cols = 2
flags = []
for si in range(0, len(items), per):
    chunk = items[si:si + per]
    rows = (len(chunk) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (3 * FW + 12), rows * (FH + 28)), (30, 30, 30))
    dr = ImageDraw.Draw(sheet)
    for k, (n, t0, d) in enumerate(chunk):
        x0 = (k % cols) * (3 * FW + 12); y0 = (k // cols) * (FH + 28)
        blown = crushed = 0.0
        for j, f in enumerate((0.25, 0.5, 0.85)):
            a = grab(t0 + d * f)
            sheet.paste(Image.fromarray(a), (x0 + j * FW, y0 + 28))
            lum = (0.299 * a[..., 0] + 0.587 * a[..., 1] + 0.114 * a[..., 2])
            band = np.r_[0:int(FH * 0.6), int(FH * 0.77):FH]  # skip caption band (y 1180-1460 of 1920)
            blown = max(blown, float((lum[band] > 245).mean()) * 100)
            crushed = max(crushed, float((lum[band] < 10).mean()) * 100)
        fl = "LIGHT" if blown > 3 or crushed > 55 else ""
        if fl: flags.append(f"shot {n}: blown {blown:.1f}% crushed {crushed:.1f}%")
        dr.text((x0 + 6, y0 + 4), f"shot {n}  t={int(t0 // 60)}:{t0 % 60:05.2f}  {fl}", fill=(255, 220, 60) if not fl else (255, 80, 80), font=font)
    p = os.path.join(out, f"rev_{si // per + 1:02d}.png"); sheet.save(p); print("sheet", p)
print("LIGHT flags:", len(flags))
for f in flags: print(" ", f)
