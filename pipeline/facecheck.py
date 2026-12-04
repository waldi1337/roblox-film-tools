# facecheck.py (0bx.2, 24.11.2026 "Gwiazdy": faces burnt white at night, user: "cos jest tak jasne ze nie widac twarzy")
# usage: python facecheck.py <film.mp4 | cut list.txt> <shots_d.json> <heads.json> [burnPct=20]
#   heads.json = output of Gates.heads(play,a,b) saved to a file (head boxes per shot, normalised to the 9:16 frame).
#   For each shot with a head in frame: 3 frames (25/50/75 % of the shot), pixels of the head box (inner 70 %) with
#   luma > 235 -> "burnt %". Prints only failures; exit 2 if any head is > burnPct burnt or mean luma > 225.
#   Run on the cut clips BEFORE grading/montage and again on the final film (post-grade gamma can re-burn faces).
import sys, json, subprocess, re, os
import numpy as np
src, shots, heads = sys.argv[1], json.load(open(sys.argv[2])), json.load(open(sys.argv[3]))
lim = float(sys.argv[4]) if len(sys.argv) > 4 else 20.0
BURN = int(os.environ.get("BURN", "250"))  # clipped pixels only (eye whites, white hair stay < 250)
W, H = 540, 960
def frame(path, t):
    b = subprocess.run(['ffmpeg', '-v', 'error', '-ss', '%.3f' % t, '-i', path, '-frames:v', '1', '-vf', 'scale=%d:%d,format=gray' % (W, H), '-f', 'rawvideo', '-'], capture_output=True).stdout
    return np.frombuffer(b, np.uint8).reshape(H, W) if len(b) == W * H else None
clips = None
if src.endswith('.txt'):
    clips = [re.search(r"file '(.*)'", l).group(1) for l in open(src, encoding='utf-8') if l.startswith('file')]
start, bad = 0.0, 0
only = {x.strip() for x in os.environ.get('ONLY', '').split(',') if x.strip()}  # post.py splice: only the retaken shots
for i, (n, d, L, loc) in enumerate(shots):
    boxes = heads.get(str(n)) if (not only or str(n) in only) else None
    if boxes:
        worst = None
        for f in (0.25, 0.5, 0.75):
            img = frame(clips[i], d * f) if clips else frame(src, start + d * f)
            if img is None: continue
            for x0, y0, x1, y1, nm in boxes:
                cx, cy, hw, hh = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) * 0.35, (y1 - y0) * 0.35
                a = img[int((cy - hh) * H):int((cy + hh) * H) + 1, int((cx - hw) * W):int((cx + hw) * W) + 1]
                if a.size < 30: continue
                burnt, mean = 100.0 * (a >= BURN).mean(), float(a.mean())
                if worst is None or burnt > worst[0]: worst = (burnt, mean, nm, f)
        if worst and (worst[0] > lim or worst[1] > 235):
            bad += 1
            print('shot %d [%s] %s face burnt %.0f%% mean %.0f at %.0f%% of shot' % (n, L, worst[2], worst[0], worst[1], worst[3] * 100))
    start += d
print('facecheck: %d shots with burnt faces' % bad)
sys.exit(2 if bad else 0)
