import soundfile as sf,numpy as np,json,librosa,re
s,_=sf.read("sfx.wav"); v,_=sf.read("voice/voice_full.wav")
s=s.mean(1) if s.ndim>1 else s; v=v.mean(1) if v.ndim>1 else v
sh=json.load(open("shots_d.json")); st={};t=0
for n,d,_,_ in sh: st[n]=t; t+=d
src=open("final.py",encoding="utf-8").read(); a=src.find("SFX = [\n"); b=src.find("]\nSFX = [(n,o")
cues=re.findall(r"""\((\d+),\s*(-?[\d.]+),\s*['"]([^'"]+)['"],\s*(-?[\d.]+),\s*([\d.]+)\)""",src[a:b])
def db(x): return 20*np.log10(np.sqrt(np.mean(x**2))+1e-9)
weak=0
for n,o,f,g,ml in cues:
    import os; fp="C:/sfx/"+f+".mp3"; fp=fp if os.path.exists(fp) else "C:/sfx/ai33/"+(f[2:] if f.startswith("AI") else f)+".mp3"
    y,_=librosa.load(fp,sr=48000,mono=True); y=y[:int(float(ml)*48000)]
    e=np.convolve(y**2,np.ones(2400)/2400,"same"); pk=e.argmax()/48000
    c=st[int(n)]+float(o)+pk; A=int((c-0.12)*48000); B=int((c+0.12)*48000)
    sd,vd=db(s[A:B]),db(v[A:B]); w=sd<vd-8 and vd>-40; weak+=w
    if w: print(f"WEAK {n:>3} {f:28s} at {c:5.2f}s sfx {sd:6.1f} voice {vd:6.1f}")
print("cues",len(cues),"weak",weak)
