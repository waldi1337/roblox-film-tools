import cv2,sys,glob,os,numpy as np
d=sys.argv[1]; bad=[]
for f in sorted(glob.glob(os.path.join(d,"s*.mp4"))):
    c=cv2.VideoCapture(f); prev=None; n=0; rep=0
    while True:
        ok,fr=c.read()
        if not ok: break
        g=cv2.resize(cv2.cvtColor(fr,cv2.COLOR_BGR2GRAY),(270,480)).astype(np.float32)/255
        if prev is not None and np.mean(np.abs(g-prev))<0.0002: rep+=1
        prev=g; n+=1
    if rep>2: bad.append((os.path.basename(f),n,rep))
print("bad:",bad)
