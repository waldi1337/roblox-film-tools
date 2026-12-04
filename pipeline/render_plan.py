import subprocess,json,sys,numpy as np,os
take=sys.argv[1]; src=f"rec/{take}.mp4"; out=f"cut/{take}T"
plan={int(k):v for k,v in json.load(open(f"{out}/plan.json")).items()}
W,H=504,896; fs=W*H*3
CROP=os.environ.get("CROP","504:896:708:148"); W,H=int(CROP.split(":")[0]),int(CROP.split(":")[1]); fs=W*H*3  # height must be EVEN (an odd crop rolled the picture)
# 24.11.2026 (speed): per-shot grading in THIS pass (no separate grade.py re-encoding of every clip after each retake).
# env GRADEMAP=<json file>: {"L:noc": "<ffmpeg filters>", "n:103": "...", "*": "..."} -> key by light preset of the shot
# (shots_d.json) or shot number; "n:" wins over "L:", then "*". Applied after scale/unsharp and the global GRADE.
GM=json.load(open(os.environ["GRADEMAP"],encoding="utf-8")) if os.environ.get("GRADEMAP") else {}
LP={q[0]:q[2] for q in json.load(open("shots_d.json"))} if GM and os.path.exists("shots_d.json") else {}
def gfor(n): return GM.get(f"n:{n}") or GM.get(f"L:{LP.get(n)}") or GM.get("*") or ""
need={}
for n,idx in plan.items():
    for i in idx: need.setdefault(i,[]).append(n)
dec=subprocess.Popen(["ffmpeg","-loglevel","error","-hwaccel","cuda","-i",src,"-vf",f"crop={CROP}","-f","rawvideo","-pix_fmt","rgb24","-"],stdout=subprocess.PIPE,bufsize=fs*4)
store={}; last=max(need)
order=sorted(plan)
for i in range(last+1):
    b=dec.stdout.read(fs)
    if len(b)<fs: break
    if i in need: store[i]=b
dec.kill()
# 26.11.2026 ("Sny", 0bz.5) AUTOLEVEL (default ON, AUTOLEVEL=0 = off -> GRADEMAP): per-shot gamma toward target mean Y (day 112, night 50 =
# light preset name contains "noc"), clamp day 0.7-1.4 / night 0.5-1.4, no lift that blows > 2 % of pixels, black lift when p5 < 10.
# UNSHARP (default 0.4, was 0.7: halos on the x2.14 upscale).
LPa={q[0]:q[2] for q in json.load(open("shots_d.json"))} if os.path.exists("shots_d.json") else {}
def autolev(n):
    idx=plan[n]; sm=[idx[int(k*(len(idx)-1)/4)] for k in range(5)]
    ys=np.concatenate([(np.frombuffer(store[i],np.uint8).reshape(H,W,3)[::4,::4].astype(np.float32)@np.array([.299,.587,.114],np.float32)).ravel() for i in sm])
    m=max(8.0,float(ys.mean())); p5=float(np.percentile(ys,5))
    tgt=50.0 if "noc" in str(LPa.get(n,"")) else 112.0
    g=float(np.clip(np.log(m/255)/np.log(tgt/255),0.5 if tgt<60 else 0.7,1.4))
    while g>1.0 and float(((255*(ys/255)**(1/g))>240).mean())>0.02: g-=0.03  # no blown highlights from the lift
    f=f"eq=gamma={g:.3f}"
    if p5<10: f+=",curves=all='0/0.035 0.5/0.5 1/1'"
    print("AL",n,LPa.get(n),int(m),int(p5),f"g={g:.2f}")
    return f
AL=os.environ.get("AUTOLEVEL","1")=="1"
UA=os.environ.get("UNSHARP","0.4")
lst=open(f"{out}/list.txt","w")
for n in order:
    f=os.path.join(out,f"s{n:02d}.mp4")
    enc=subprocess.Popen(["ffmpeg","-loglevel","error","-y","-f","rawvideo","-pix_fmt","rgb24","-s",f"{W}x{H}","-r","60","-i","-","-vf",("scale=1080:1920:flags=lanczos"+(f",unsharp=5:5:{UA}:5:5:0.0" if H<1200 else "")+((","+os.environ["GRADE"]) if os.environ.get("GRADE") else "")+((","+(autolev(n) if AL else gfor(n))) if (AL or gfor(n)) else "")),"-c:v","h264_nvenc","-preset","p5","-rc","constqp","-qp","15","-pix_fmt","yuv420p",f],stdin=subprocess.PIPE)
    for i in plan[n]: enc.stdin.write(store[i])
    enc.stdin.close(); enc.wait()
    lst.write(f"file '{os.path.abspath(f)}'\n")
lst.close(); print("clips",len(order))
