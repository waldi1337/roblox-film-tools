import ctypes as _ct, sys as _sy
if _sy.platform=='win32': _ct.windll.kernel32.SetPriorityClass(_ct.windll.kernel32.GetCurrentProcess(), 0x40)  # 12.11.2026: Idle priority (ffmpeg children inherit it) so encodes never slow a Studio take
import subprocess,numpy as np,sys,os
from PIL import Image,ImageDraw
f=sys.argv[1]; ins=[int(x) for x in sys.argv[2].split(",")] if len(sys.argv)>2 and sys.argv[2] else []
r=subprocess.run(["ffmpeg","-loglevel","error","-i",f,"-vf","scale=96:54:flags=area","-f","rawvideo","-pix_fmt","rgb24","-"],capture_output=True).stdout
a=np.frombuffer(r,np.uint8).reshape(-1,54,96,3).astype(int)
c=a[:,18:40,38:58]
mag=((c[...,0]>150)&(c[...,1]<90)&(c[...,2]>150)).mean(axis=(1,2))>0.5
runs=[];s=None
for i,m in enumerate(mag):
  if m and s is None: s=i
  if not m and s is not None: runs.append((s,i-1)); s=None
picks=[]
for i in range(1,len(runs)):
  picks.append(runs[i][0]-3)
  if i in ins: picks.append(runs[i][1]+26)
print(len(picks))
# extract crop frames
os.makedirs("sbx",exist_ok=True)
X0,Y0,CW,CH=696,108,526,937
ims=[]
for k,fr in enumerate(picks):
  out=f"sbx/{k:03d}.png"
  subprocess.run(["ffmpeg","-loglevel","error","-y","-ss",f"{fr/60:.4f}","-i",f,"-vf",f"crop={CW}:{CH}:{X0}:{Y0},scale=120:214","-frames:v","1",out])
  ims.append(out)
per=36*2
for sheet in range((len(ims)+per-1)//per):
  sub=ims[sheet*per:(sheet+1)*per]
  W=12*120; H=((len(sub)+11)//12)*214
  S=Image.new("RGB",(W,H),(30,30,30)); d=ImageDraw.Draw(S)
  for i,p in enumerate(sub):
    im=Image.open(p); x=(i%12)*120; y=(i//12)*214; S.paste(im,(x,y)); n=(sheet*per+i)//2+1
    d.rectangle([x,y,x+26,y+14],fill=(0,0,0)); d.text((x+2,y+1),str(n),fill=(255,255,0))
  S.save(f"sbx_sheet{sheet+1}.png")

