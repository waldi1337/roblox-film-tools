# Stutter check of the FINAL film per shot: frozen runs (>=3 identical consecutive frames) inside each shot.
# 0bx.3 (24.11.2026 "Gwiazdy"): a shot that is MOSTLY frozen (> 40 % identical frames) is reported as FROZEN whatever its
# median motion (the old test needed median > 0.15, so a 100 % frozen last shot passed twice: Poduszki, Gwiazdy).
# env STATICOK="n,m" = planned still inserts (staticOK=true shots). Exit 2 when anything is flagged.
import cv2,json,sys,os,numpy as np
W=sys.argv[1] if len(sys.argv)>1 else '.'
film=sys.argv[2] if len(sys.argv)>2 else 'film.mp4'
sh=json.load(open(W+'/shots_d.json'))
ok_static=set(x.strip() for x in os.environ.get('STATICOK','').split(',') if x.strip())
# 24.11.2026 (speed): env ONLY="n,m" (set by post.py splice) -> check only these shots and their neighbours (the cuts around
# a spliced clip), decoding just those time ranges; ONLY="" or unset = whole film as before.
only={int(x) for x in os.environ.get('ONLY','').split(',') if x.strip()}
if only: only|={n+1 for n in only}|{n-1 for n in only}
import subprocess
def seg_diffs(t0,d):  # same decoder + resize as the full pass, so the numbers are identical
    c=cv2.VideoCapture(W+'/'+film); a0=int(round(t0*60)); n=int(round((t0+d)*60))-a0
    c.set(cv2.CAP_PROP_POS_FRAMES,max(0,a0-1)); prev=None; out=[]
    for i in range(n+1):
        ok,f=c.read()
        if not ok: break
        g=cv2.cvtColor(cv2.resize(f,(270,480)),cv2.COLOR_BGR2GRAY).astype(np.float32)
        out.append(0 if prev is None else float(np.abs(g-prev).mean())); prev=g
    return out[1:] if a0>0 else out
fr=[]
if not only:
    cap=cv2.VideoCapture(W+'/'+film);prev=None
    while True:
        ok,f=cap.read()
        if not ok: break
        g=cv2.cvtColor(cv2.resize(f,(270,480)),cv2.COLOR_BGR2GRAY).astype(np.float32)
        fr.append(0 if prev is None else float(np.abs(g-prev).mean())); prev=g
t=0;bad=[];frozen=[]
for n,d,_,_ in sh:
    if only:
        if n not in only: t+=d; continue
        seg=seg_diffs(t,d)[2:-1]; t+=d
    else:
        a,b=int(round(t*60))+2,int(round((t+d)*60))-1; seg=fr[a:b]; t+=d
    run=mx=0;dups=0
    for v in seg:
        if v<0.02: run+=1;dups+=1;mx=max(mx,run)
        else: run=0
    mov=float(np.median(seg)) if seg else 0
    if mx>=3 and mov>0.15: bad.append((n,len(seg),dups,mx,round(mov,2)))
    elif seg and dups/len(seg)>0.4 and str(n) not in ok_static: frozen.append((n,len(seg),dups,mx))
print('frames',len(fr) if not only else 'ONLY %d shots'%len(only),'shots flagged (n,frames,dups,longest_freeze,median_motion):',bad)
print('FROZEN shots (n,frames,dups,longest_run):',frozen)
if bad or frozen: sys.exit(2)
