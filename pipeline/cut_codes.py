"""Cut a -frameidx retake capture by the per-frame shot code marks (P.codeMarks) instead of card segments.
usage (in a work dir with rec/<take>.mp4 and runlog.txt): python ../cut_codes.py <take>  -> cut/<take>T/plan.json
env: OFFY/CODEX/CODEYS/TICKX positions (full-width Studio window: OFFY=30 only); CODEADAPT=1 per-frame bit threshold (sepia/night/bright backgrounds);
     CLUSTER=1 keep the largest contiguous block of each shot (full takes only) -- SKILL 0bn.10
     run selection (always, 0bt.6): splits a shot's frames into runs, keeps the run with most changing frames (NORUNS=1 disables)"""
import subprocess,numpy as np,json,os,sys
take=sys.argv[1]; f=f"rec/{take}.mp4"
OY=int(os.environ.get("OFFY","0")); YS=[y+OY for y in ([int(v) for v in os.environ["CODEYS"].split(",")] if os.environ.get("CODEYS") else [341,407,472,538,603,668,735])]
CX=int(os.environ.get("CODEX","28")); TX=int(os.environ.get("TICKX","6"))  # narrow 656 px window (18.11.2026): CODEX=668 CODEYS=354,417,481,544,607,671,734 TICKX=644
Y0=max(0,min(YS)-20); HH=(max(YS)-Y0+20)//2*2  # 22.11.2026: band follows CODEYS (2880x1598 captures)
# 24.11.2026 (speed): ONE decode of the capture (GPU when available) split into the 3 streams the cutter needs
# (code band, 96x54 thumbnail, ticker); it used to decode the whole capture 3 times. ONEPASS=0 = old way.
import tempfile
TY=int(os.environ.get('TICKY',574))+OY
def _onepass():
    td=tempfile.mkdtemp(prefix="cc_"); o=[os.path.join(td,x) for x in ("band","thumb","tick")]
    fc=f"[0:v]split=3[a][b][c];[a]crop=8:{HH}:{CX}:{Y0}[o1];[b]scale=96:54:flags=area[o2];[c]crop=4:4:{TX}:{TY},format=gray[o3]"
    for hw in (["-hwaccel","cuda"],[]):
        rr=subprocess.run(["ffmpeg","-v","error","-y",*hw,"-i",f,"-filter_complex",fc,"-map","[o1]","-f","rawvideo","-pix_fmt","rgb24",o[0],
                           "-map","[o2]","-f","rawvideo","-pix_fmt","rgb24",o[1],"-map","[o3]","-f","rawvideo","-pix_fmt","gray",o[2]])
        if rr.returncode==0: break
    d=[open(x,"rb").read() for x in o]
    for x in o: os.remove(x)
    os.rmdir(td); return d
if os.environ.get("ONEPASS","1")!="0": r,_raw1,_tk1=_onepass()
else: r=subprocess.run(["ffmpeg","-v","error","-i",f,"-vf",f"crop=8:{HH}:{CX}:{Y0}","-f","rawvideo","-pix_fmt","rgb24","-"],capture_output=True).stdout
a=np.frombuffer(r,np.uint8).reshape(-1,HH,8,3).astype(int)
s=a[:,[y-Y0 for y in YS]].mean(2).sum(2)
LO=int(os.environ.get("CODELO","150")); HI=int(os.environ.get("CODEHI","600")); codes=np.where(((s>LO)&(s<=HI)).any(1),-2,((s>HI)*(1<<np.arange(7))).sum(1))
if os.environ.get("CODEADAPT"):
    mx=s.max(1,keepdims=True); mn=s.min(1,keepdims=True); th=(mx+mn)/2
    codes=np.where((mx-mn)[:,0]<250,-2,((s>th)*(1<<np.arange(7))).sum(1))
raw=_raw1 if os.environ.get("ONEPASS","1")!="0" else subprocess.run(["ffmpeg","-loglevel","error","-i",f,"-vf","scale=96:54:flags=area","-f","rawvideo","-pix_fmt","rgb24","-"],capture_output=True).stdout
fr=np.frombuffer(raw,np.uint8).reshape(-1,54,96,3).astype(np.int16)
tk=_tk1 if os.environ.get("ONEPASS","1")!="0" else subprocess.run(["ffmpeg","-loglevel","error","-i",f,"-vf",f"crop=4:4:{TX}:{TY}","-f","rawvideo","-pix_fmt","gray","-"],capture_output=True).stdout
tk=np.frombuffer(tk,np.uint8).reshape(-1,16).mean(1)>128
df=np.r_[99,np.abs(np.diff(fr.reshape(len(fr),-1),axis=0)).mean(1)]
c=fr[:,18:40,38:58]; R_,G_,B_=[c[...,k].mean((1,2)) for k in range(3)]; sd=c.reshape(len(c),-1,3).std(1).mean(1)
# 0bx.3 (24.11.2026 "Gwiazdy"): the black-card test used only the centre (mean < 6), so a close-up of a black suit
# (Waldzio) was dropped as a "card" -> only the frozen ticker tail was left = last shot without motion (Poduszki, Gwiazdy).
# A real black card is black AND flat over a wide area: mean < 6 and std < 4 over rows 6:48, cols 24:72.
wb=fr[:,6:48,24:72].reshape(len(fr),-1)
UQTH=float(os.environ.get('UQTH','0.15'))
card=(((R_>150)&(B_>150)&(G_<90))&(sd<8))|((G_>80)&(R_<110)&(B_<110)&(sd<14))|((wb.mean(1)<3)&(wb.max(1)<12))  # dark night shots (ladder in a black sky: mean 1, max 19+) are NOT cards
sh={q[0]:q for q in json.load(open("shots_d.json"))}
RL={int(x):int(y) for x,y in (q.split(":") for q in open("runlog.txt").read().split())}
# 0bx.3 (24.11.2026 "Gwiazdy"): one code bit is misread on some frames (50->58, 84->92, 113->121 in night/room shots), so ~half
# of a shot's frames went to a shot that plays minutes later, and the cut repeated the rest = stutter (also in the delivered film).
# The take plays the shots in runlog order, so a code that is 1 bit away from the current or next shot is that shot (SEQ=0 disables).
if os.environ.get("SEQ","1")!="0":
    order=list(RL); pos={n:i for i,n in enumerate(order)}; cur=-1; fixed=0
    def near(c,k): return 0<=k<len(order) and bin(int(c)^order[k]).count("1")==1
    for i in range(len(codes)):
        c=int(codes[i])
        if c<0 or card[i]: continue
        if c in pos and cur-1<=pos[c]<=cur+3: cur=max(cur,pos[c]); continue
        k=next((k for k in (cur,cur+1) if near(c,k)),None)
        if k is not None: codes[i]=order[k]; cur=max(cur,k); fixed+=1
        else: codes[i]=-2  # out of sequence (e.g. the code left on screen by a P.frame preview before playback)
    print("SEQ: re-assigned",fixed,"frames with a 1-bit code misread")
plan={}
low=[]  # 0bw.5: shots with < 0.8*need unique frames (Studio stalled) -> exit 3 unless UQOK=1
for n in RL:
    idx=[i for i in range(len(codes)) if codes[i]==n and not card[i]]
    if idx and os.environ.get("CLUSTER"):
        cl=[[idx[0]]]
        for i in idx[1:]:
            (cl[-1].append(i) if i-cl[-1][-1]<=40 else cl.append([i]))
        # 0bx.3: the LONGEST block was the frozen ticker tail (last shot) or the hold before playback (first shots);
        # keep the block with the most CHANGING frames instead (ticker flip or image change)
        idx=max(cl,key=lambda r:(sum(1 for i in r if tk[i]!=tk[i-1] or df[i]>UQTH),len(r)))
    # 0bt.6 ("Poduszki" 23.11.2026): (a) drop isolated runs of <=3 frames (misread card / capture-start frames);
    # (b) the LAST shot of a run keeps its code on screen during the ticker tail (tickTail), so its frames continue
    # long after the shot ended -> keep only RL[n]+6 frames from the start of the first real run.
    # Without this the last shot of a retake got frames from the capture start / the frozen tail = "no camera move".
    if idx and not os.environ.get("NORUNS"):
        runs=[[idx[0]]]
        for i in idx[1:]:
            (runs[-1].append(i) if i-runs[-1][-1]<=6 else runs.append([i]))
        big=[r for r in runs if len(r)>3]
        if len(runs)>1 and big:
            # the real shot = the run whose length is closest to ~1.2x the logged ticks (capture-start hold and ticker tail are far longer or shorter)
            # = the run with the most changing frames among runs not much longer than the shot (the hold after a shot has
            #   no ticker flips; the ticker tail after the LAST shot flips but runs for 100+ s)
            okr=[r for r in big if len(r)<=2.2*RL[n]+10 and r[0]>int(os.environ.get('SKIPHEAD','240'))] or [r for r in big if len(r)<=2.2*RL[n]+10] or big  # 0bw.5 (Zguba 23.11): runs starting in the first ~4 s = hold before playback
            def nuq(r): return sum(1 for i in r if tk[i]!=tk[i-1] or df[i]>UQTH)
            best=max(okr,key=lambda r:(nuq(r),-abs(len(r)-1.2*RL[n])))
            if len(best)<len(idx): print(n,"kept run",best[0],"-",best[-1],"of",len(runs),"runs; dropped",len(idx)-len(best),"frames")
            idx=best
    uq=[i for i in idx if tk[i]!=tk[i-1] or (df[i]>UQTH and not os.environ.get("TICKONLY"))]
    need=round(sh[n][1]*60)
    if not uq: print(n,'MISSING'); continue
    if len(uq)>=need and len(uq)<RL[n]: plan[n]=[int(uq[int(round(j*(len(uq)-1)/(need-1)))]) for j in range(need)]
    else:
        span=min(len(uq)*need/RL[n], len(uq)) if len(uq)<RL[n] else need
        plan[n]=[int(uq[min(len(uq)-1,int(j*span/need))]) for j in range(need)]
    print(n,"need",need,"uq",len(uq),"log",RL[n])
    if len(uq)<0.8*need: low.append(n)
os.makedirs(f"cut/{take}T",exist_ok=True); json.dump(plan,open(f"cut/{take}T/plan.json","w"))
if low:
    print("LOWUQ shots (retake them, < 0.8*need unique frames):",low)
    # 0bx.3 (24.11.2026 "Gwiazdy"): UQOK=1 for ALL shots let a frozen last shot into the film twice (Poduszki, Gwiazdy).
    # UQOK is now a list of deliberately static shot numbers (plansze, still inserts); "1"/"all" is refused.
    u=os.environ.get("UQOK","").strip()
    if u.lower() in ("1","all","true","yes"): print("UQOK=%s refused: list the static shot numbers instead (UQOK=\"12,40\")"%u); allowed=set()
    else: allowed={int(x) for x in u.split(",") if x.strip().isdigit()}
    rest=[n for n in low if n not in allowed]
    if rest: print("LOWUQ not allowed:",rest); sys.exit(3)


