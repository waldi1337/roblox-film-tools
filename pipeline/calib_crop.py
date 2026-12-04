"""Measure which part of the render the recorded Studio window really shows (SKILL 0u).
Before running: in Studio run the Lua from the docstring of SKILL 0u (4 neon dots at viewport 0.3/0.7 x 0.3/0.7, black wall),
record 4 s with take.sh cal 4, then: python calib_crop.py <work>\rec\cal.mp4
Prints _G.KACROP = {cx=..., cy=..., vf=..., A=...} to paste into execute_luau before the storyboard/takes."""
import subprocess, sys, numpy as np
f = sys.argv[1]
r = subprocess.run(['ffmpeg', '-loglevel', 'error', '-ss', '2.5', '-i', f, '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], capture_output=True).stdout
a = np.frombuffer(r, np.uint8).reshape(1080, 1920, 3).astype(int)
P = []
for c in [(1, 0, 0), (0, 1, 0), (0, 0, 1), (1, 1, 0)]:
    m = np.ones(a.shape[:2], bool)
    for k in range(3): m &= (a[..., k] > 150) if c[k] else (a[..., k] < 90)
    ys, xs = np.where(m); P.append((xs.mean(), ys.mean()))
sx = (P[1][0] - P[0][0]) / 0.4; x0 = P[0][0] - 0.3 * sx      # render px per unit, render origin in capture
sy = (P[2][1] - P[0][1]) / 0.4; y0 = P[0][1] - 0.3 * sy
# visible window viewport = the magenta card box used by the cutters; here: non-UI area (rows/cols that are not studio chrome)
g = a.sum(2); rows = np.where((g > 20).mean(1) > 0.9)[0]
vy0, vy1 = 122, 1046   # default viewport box of this PC (measured 13.11.2026); override with argv[2..3]
if len(sys.argv) > 3: vy0, vy1 = int(sys.argv[2]), int(sys.argv[3])
vx0, vx1 = 18, 1920
H = vy1 - vy0; Wc = H * 9 / 16; cxp = (vx0 + vx1) / 2
u0, u1 = (cxp - Wc / 2 - x0) / sx, (cxp + Wc / 2 - x0) / sx
v0, v1 = (vy0 - y0) / sy, (vy1 - y0) / sy
cx = ((u0 + u1) / 2) * 2 - 1; cy = 1 - ((v0 + v1) / 2) * 2; vf = v1 - v0
print(f"render px/unit {sx:.0f}x{sy:.0f} origin ({x0:.0f},{y0:.0f}); crop u {u0:.3f}-{u1:.3f} v {v0:.3f}-{v1:.3f}")
print(f"_G.KACROP = {{cx = {cx:.3f}, cy = {cy:.3f}, vf = {vf:.3f}, A = {sx/sy:.4f}}}")
