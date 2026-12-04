# trim_cards.py (26.11.2026 "Sny", 0bz.6): cut ONE run out of a retake capture before cut_codes.
# A single-shot retake leaves 1000+ still frames with the same shot code after the end card, and cut_codes then takes the
# still tail (shot 15: 11 unique frames, then a frozen clip). Usage (work folder = cwd):
#   python trim_cards.py <take> <out_take> [run]      run = 0-based index of the P.run inside the capture (default 0)
# Finds the magenta card runs in rec/<take>.mp4 (env CROP like render_plan), writes rec/<out_take>.mp4 = from the start of card run
# 2*run to the end of card run 2*run+1 (start card, shots, end card), lossless. Then: runlog.txt = only that run, post.py <out_take> cut.
import sys,os,subprocess,numpy as np
take,outt=sys.argv[1],sys.argv[2]; run=int(sys.argv[3]) if len(sys.argv)>3 else 0
CROP=os.environ.get("CROP","504:896:708:148")
a=subprocess.run(["ffmpeg","-v","error","-i",f"rec/{take}.mp4","-vf",f"crop={CROP},scale=63:112","-f","rawvideo","-pix_fmt","rgb24","-"],capture_output=True).stdout
a=np.frombuffer(a,np.uint8).reshape(-1,112,63,3).astype(int)
mag=((a[...,0]>150)&(a[...,2]>150)&(a[...,1]<90)).mean((1,2))>0.5
idx=np.where(mag)[0]; runs=[]
if len(idx):
    s=p=idx[0]
    for i in idx[1:]:
        if i-p>1: runs.append((int(s),int(p))); s=i
        p=i
    runs.append((int(s),int(p)))
print("card runs:",runs)
if len(runs)<2*run+2: sys.exit("not enough card runs for run %d"%run)
st,en=runs[2*run][0],runs[2*run+1][1]+1
subprocess.run(["ffmpeg","-v","error","-y","-i",f"rec/{take}.mp4","-vf",f"trim=start_frame={st}:end_frame={en},setpts=N/(60*TB)","-r","60","-c:v","libx264","-qp","0","-preset","ultrafast",f"rec/{outt}.mp4"],check=True)
print(f"rec/{outt}.mp4 frames {st}-{en} ({en-st})")
