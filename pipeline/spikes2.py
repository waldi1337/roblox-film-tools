import cv2,numpy as np
import sys  # 25.11.2026: optional list file (post.py check passes the retake's own list)
files=[l.split("'")[1] for l in open(sys.argv[1] if len(sys.argv)>1 else "cut/all.txt") if "'" in l]
for f in files:
    c=cv2.VideoCapture(f); fr=[]
    while True:
        ok,x=c.read()
        if not ok: break
        fr.append(cv2.resize(x,(54,96)).astype(np.float32))
    if len(fr)<3: continue
    med=np.median(np.stack(fr),axis=0)
    bad=[i for i,x in enumerate(fr) if np.abs(x-med).mean()>45]
    if bad: print(f.split("cut")[-1], len(fr), bad[:12])
print("done")
