import ctypes as _ct, sys as _sy
if _sy.platform=='win32': _ct.windll.kernel32.SetPriorityClass(_ct.windll.kernel32.GetCurrentProcess(), 0x40)  # 12.11.2026: Idle priority (ffmpeg children inherit it) so encodes never slow a Studio take
import subprocess,numpy as np,sys
f=sys.argv[1]
r=subprocess.run(["ffmpeg","-loglevel","error","-i",f,"-vf","scale=96:54:flags=area","-f","rawvideo","-pix_fmt","rgb24","-"],capture_output=True).stdout
a=np.frombuffer(r,np.uint8).reshape(-1,54,96,3).astype(int)
c=a[:,18:40,38:58]
mag=((c[...,0]>150)&(c[...,1]<90)&(c[...,2]>150)).mean(axis=(1,2))>0.5
runs=[];s=None
for i,m in enumerate(mag):
  if m and s is None: s=i
  if not m and s is not None: runs.append((s,i-1)); s=None
if s is not None: runs.append((s,len(mag)-1))
st=[x[0] for x in runs]; g=np.diff(st)
med=np.median(g)
print(len(runs),"median gap",med)
for i,x in enumerate(g):
  if x>1.6*med or x<0.5*med: print("odd gap at run",i,"->",i+1,runs[i],runs[i+1],x)
