"""Shot-to-shot transitions in post (Złote dotknięcie, 12.11.2026).
Usage: python transitions.py <in.mp4> <out.mp4> <plan.json>
plan.json = [[cut_frame, "type"], ...]  cut_frame = first frame of the incoming shot.
Types:
  zoom   - zoom-through: outgoing shot pushes in 1 -> 1.45 with radial blur, incoming starts at 1.35 and settles to 1.
  whipR  - whip pan to the right: outgoing slides left with growing horizontal motion blur, incoming slides in from the right.
  whipL  - mirrored.
  whipU  - vertical whip (camera tilts up): outgoing slides down, incoming from the top.
  flash  - warm gold flash peaking on the cut (+ slight zoom bump).
  white  - white flash (memory / flashback).
  cut    - nothing.
Only frames inside each window are touched; everything else is copied through unchanged (re-encoded once).
Pair it with in-engine camera momentum: the outgoing shot must END moving (accelerating) and the incoming shot must START
moving in the same screen direction, then the post effect only hides the seam.
"""
import sys, json, subprocess, numpy as np, cv2

src, dst, plan = sys.argv[1], sys.argv[2], json.load(open(sys.argv[3]))
cap = cv2.VideoCapture(src)
W, H = int(cap.get(3)), int(cap.get(4)); N = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
fx = {}
WIN = {"zoom": (9, 9), "whipR": (7, 7), "whipL": (7, 7), "whipU": (7, 7), "flash": (5, 8), "white": (6, 10)}
for c, t in plan:
    if t in WIN:
        a, b = WIN[t]
        for i in range(c - a, c + b):
            if 0 <= i < N: fx[i] = (c, t)

def ease(x): x = min(max(x, 0.0), 1.0); return x * x * (3 - 2 * x)

def scale(img, s, cx=None, cy=None):
    cx = W / 2 if cx is None else cx; cy = H / 2 if cy is None else cy
    M = np.float32([[s, 0, cx * (1 - s)], [0, s, cy * (1 - s)]])
    return cv2.warpAffine(img, M, (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)

def zoomblur(img, s, amt, n=6):
    acc = np.zeros_like(img, dtype=np.float32)
    for k in range(n):
        acc += scale(img, s * (1 + amt * k / n)).astype(np.float32)
    return (acc / n).astype(np.uint8)

def shift(img, dx, dy=0):
    M = np.float32([[1, 0, dx], [0, 1, dy]])
    return cv2.warpAffine(img, M, (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)

def mblur(img, L, vertical=False):
    L = int(max(1, L))
    if L < 2: return img
    k = np.zeros((L, L), np.float32)
    if vertical: k[:, L // 2] = 1.0 / L
    else: k[L // 2, :] = 1.0 / L
    return cv2.filter2D(img, -1, k)

def apply(img, i, c, t):
    if t == "zoom":
        if i < c:  # outgoing, last 9 frames
            u = ease((i - (c - 9) + 1) / 9.0)
            return zoomblur(img, 1 + 0.45 * u, 0.10 * u)
        u = 1 - ease((i - c) / 9.0)
        return zoomblur(img, 1 + 0.35 * u, 0.08 * u)
    if t in ("whipR", "whipL", "whipU"):
        sgn = -1 if t == "whipR" else 1
        if i < c:
            u = ease((i - (c - 7) + 1) / 7.0)
            d, L = sgn * 0.55 * W * u * u, 4 + 180 * u
        else:
            u = 1 - ease((i - c + 1) / 7.0)
            d, L = -sgn * 0.55 * W * u * u, 4 + 180 * u
        if t == "whipU":
            return mblur(shift(img, 0, -d * H / W), L * 1.4, True)
        return mblur(shift(img, d), L)
    if t in ("flash", "white"):
        a, b = WIN[t]
        x = (i - (c - a)) / float(a + b)
        k = np.exp(-((x - a / float(a + b)) / 0.18) ** 2)
        col = np.array([120, 214, 255], np.float32) if t == "flash" else np.array([255, 255, 255], np.float32)
        out = img.astype(np.float32)
        out = out + (255 - out) * 0.0 + (col - out) * (0.92 * k)
        if t == "flash": out = scale(out.astype(np.uint8), 1 + 0.06 * k).astype(np.float32)
        return np.clip(out, 0, 255).astype(np.uint8)
    return img

ff = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", f"{W}x{H}", "-r", "60",
                       "-i", "-", "-c:v", "libx264", "-preset", "medium", "-crf", "16", "-pix_fmt", "yuv420p", dst], stdin=subprocess.PIPE)
i = 0
while True:
    ok, f = cap.read()
    if not ok: break
    if i in fx: f = apply(f, i, *fx[i])
    ff.stdin.write(f.tobytes()); i += 1
ff.stdin.close(); ff.wait()
print("frames", i, "touched", len(fx))
