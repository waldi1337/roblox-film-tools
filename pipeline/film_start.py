r"""film_start.py (25.11.2026, speed: the "Dlaczego" start took 62 calls / 16 min, e.g. `du` over %TEMP% alone = 2 min).
Disk side of the film start (0e) in ONE command; the Studio side is ServerStorage.FilmStart (FS.claim + FS.report).

usage: python film_start.py <Film> <work> [archive keywords ...]
  1. free space on C: + film work folders in %TEMP% (folders with rec\ or cut\), size and age; candidates for clean-up
     = older than 2 h. NOTHING is deleted: delete only folders of delivered films that are not the other Studio's film (0e / 1232).
  2. creates %TEMP%\<work>\{rec,voice,cut,sb} (warns if it already exists).
  3. tool_disk.py push (every scripts\*.lua -> ToolDisk_<name>, read by FS.report / T.recv).
  4. xfer_load.py find <keywords> in the disk archive (first 40 lines).
  5. prints the two Studio calls to make next.
"""
import os, sys, time, shutil, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
film, work = sys.argv[1], sys.argv[2]
kw = sys.argv[3:]
TEMP = os.environ.get("TEMP", "")
t0 = time.time()

tot, used, free = shutil.disk_usage("C:\\")
print(f"C: free {free/1e9:.0f} GB of {tot/1e9:.0f} GB")


def size_mb(p):
    s = 0
    for root, _d, files in os.walk(p):
        for f in files:
            try: s += os.path.getsize(os.path.join(root, f))
            except OSError: pass
    return s // 1_000_000


rows = []
for e in os.scandir(TEMP):
    if e.is_dir() and (os.path.isdir(os.path.join(e.path, "rec")) or os.path.isdir(os.path.join(e.path, "cut"))):
        age = (time.time() - e.stat().st_mtime) / 3600
        rows.append((e.name, size_mb(e.path), age))
rows.sort(key=lambda r: -r[1])
print("film folders in %TEMP%:", ", ".join(f"{n} {mb} MB {a:.1f} h" for n, mb, a in rows) or "none")
old = [r for r in rows if r[2] > 2 and r[0] != work]
if old:
    print(f"  clean-up candidates (> 2 h, {sum(r[1] for r in old)} MB): " + " ".join(r[0] for r in old) +
          "  -> delete only delivered films that are not the other Studio's slot")

wd = os.path.join(TEMP, work)
if os.path.exists(wd): print(f"WORK {wd} already exists (corrections? another film with the same name?)")
for sub in ("rec", "voice", "cut", "sb"): os.makedirs(os.path.join(wd, sub), exist_ok=True)
print("work", wd)

r = subprocess.run([sys.executable, os.path.join(HERE, "tool_disk.py"), "push"], capture_output=True, text=True)
print("tool_disk push:", (r.stdout.strip().splitlines() or ["?"])[-1], r.stderr.strip()[-200:])

if kw:
    arch = os.path.expanduser(r"~\Documents\RobloxFilmArchive")
    r = subprocess.run([sys.executable, os.path.join(HERE, "xfer_load.py"), "find", *kw], capture_output=True, text=True,
                       cwd=arch, encoding="utf-8", errors="replace")
    ls = r.stdout.strip().splitlines()
    print(f"archive find {' '.join(kw)}: {len(ls)} lines")
    for l in ls[:40]: print("  " + l[:200])
    if len(ls) > 40: print("  ...")

print(f"done in {time.time()-t0:.0f}s. Studio next (one execute_luau each):")
print(f'  require(game.ServerStorage.FilmStart:Clone()).claim("{film}")      -- in the Studio you take')
print(f'  require(game.ServerStorage.FilmStart:Clone()).report("{film}","<prefix of the previous film in this Studio>")  -- >= 10 s later')
print("  (no FilmStart in ServerStorage yet: require(game.ServerStorage.ToolSync:Clone()).recv({'FilmStart','ToolSync'},'disk'))")
