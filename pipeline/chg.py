import ctypes as _ct, sys as _sy
if _sy.platform=='win32': _ct.windll.kernel32.SetPriorityClass(_ct.windll.kernel32.GetCurrentProcess(), 0x40)  # 12.11.2026: Idle priority (ffmpeg children inherit it) so encodes never slow a Studio take
import subprocess,numpy as np,sys
p=sys.argv[1]
raw=subprocess.run(["ffmpeg","-loglevel","error","-i",p,"-vf","scale=160:90","-f","rawvideo","-pix_fmt","gray","-"],capture_output=True).stdout
n=len(raw)//(160*90); f=np.frombuffer(raw[:n*160*90],np.uint8).reshape(n,-1).astype(np.int16)
d=np.abs(np.diff(f,axis=0)).max(1)>3
# per second unique frames
print(p,n,[int(d[i*60:(i+1)*60].sum()) for i in range(n//60)])
