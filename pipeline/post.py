"""Post-production in one command (SKILL.md "Saving credits" point 9, 21.11.2026).

Usage:  python post.py <work> <take> [stages]
  stages: comma list, default "cut,join,shake,subs,final,checks,review"
          cut    = cut_codes.py <take> -> render_plan.py <take>   (clips in cut/<take>T)
          splice = (corrections, 24.11.2026) put the clips of this retake take (cut/<take>T/sNN.mp4) into the
                   base clip list BASELIST (default cut/all.txt; backup cut/all.txt.bak) in place of the same shot
                   numbers; fails if a retake clip has no slot. join then uses the spliced list automatically.
                   Typical correction run: python post.py <work> <retake> cut,splice,join,shake,final,checks,review
                   (review then shows ONLY the retaken shots; set ONLY="" to force all)
          check  = (retakes, 25.11.2026) only this take's clips: preview.mp4, review sheets review_<take>/, spikes2, colorcheck;
                   no film encode. After each retake: cut,check; the full chain (splice,join,shake,subs,final,checks,review) once at the end
          join   = concat list -> film_cut.mp4  (list = env JOINLIST, default cut/<take>T/list.txt;
                   for retake builds point JOINLIST at cut/all.txt)
          shake / subs / final = final.py <step>  (final.py must be in <work>); final reuses vid_subs.mp4 when
                   film_cut.mp4, head.mp4 and subs.ass are older (sound-only change = remux; REENCODE=1 forces)
          audio  = final.py audio + cue_report.py: the sound alone, no video encode (tune SFX levels here)
          checks = finalcheck.py, colorcheck.py, facecheck.py (needs heads.json), cue_report.py, voice_check.py
                   after 'splice' (ONLY set) finalcheck/facecheck/review check only the retaken shots (+ neighbours for
                   finalcheck) and colorcheck only the retake clips; run once without ONLY (ONLY="") before the first delivery
          review = review_sheet.py film.mp4 shots_d.json review/
Env vars of the scripts (CROP, CODEX, CODEYS, TICKX, OFFY, CODEADAPT, CLUSTER, VFULL...) are passed through.
Each stage's full output goes to <work>/post_logs/<stage>.log; only a short summary is printed.
Stops at the first stage that exits non-zero. Exit code = number of the failed stage (0 = all OK).
"""
import os, sys, subprocess, time, re
import ctypes as _ct
if sys.platform == 'win32':  # 24.11.2026: Normal priority; Idle only while a capture holds a fresh rec.lock
    _lk = os.path.join(os.environ.get('TEMP', ''), 'rec.lock')
    _ct.windll.kernel32.SetPriorityClass(_ct.windll.kernel32.GetCurrentProcess(),
                                         0x40 if os.path.exists(_lk) and time.time() - os.path.getmtime(_lk) < 900 else 0x20)

HERE = os.path.dirname(os.path.abspath(__file__))
work = os.path.abspath(sys.argv[1]); take = sys.argv[2]
# 25.11.2026: cut settings of this film (window state, CROP, OFFY, CODEADAPT...) live in <work>/cut_env.txt (KEY=VALUE lines),
# so a retake is never cut with the wrong window layout; values given on the command line win. film_guard.py blocks take.sh without it.
_ce = os.path.join(work, 'cut_env.txt')
if os.path.exists(_ce):
    for _l in open(_ce, encoding='utf-8'):
        _l = _l.split('#')[0].strip()
        if '=' in _l:
            _k, _v = _l.split('=', 1); os.environ.setdefault(_k.strip(), _v.strip())
stages = (sys.argv[3] if len(sys.argv) > 3 else "cut,join,shake,subs,final,checks,review").split(",")
logs = os.path.join(work, "post_logs"); os.makedirs(logs, exist_ok=True)
env = dict(os.environ, KSZ=work, PYTHONIOENCODING="utf-8")
KEY = re.compile(r"FAIL|WEAK|MISSING|MASK|ERROR|Error|error|flagged|OK|poza|odd|!=|bad|freeze|uq", re.I)


def script(name):
    p = os.path.join(work, name)
    return p if os.path.exists(p) else os.path.join(HERE, name)


def run(stage, label, cmd):
    t0 = time.time()
    with open(os.path.join(logs, f"{stage}.log"), "a", encoding="utf-8") as lg:
        lg.write(f"\n### {label}: {' '.join(cmd)}\n")
        r = subprocess.run(cmd, cwd=work, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           text=True, encoding="utf-8", errors="replace")
        lg.write(r.stdout)
    lines = [l for l in r.stdout.splitlines() if l.strip()]
    keep = [l for l in lines if KEY.search(l)][-8:]
    for l in lines[-2:]:
        if l not in keep: keep.append(l)
    print(f"[{stage}/{label}] exit {r.returncode}, {time.time()-t0:.0f}s")
    for l in keep: print("   " + l[:220])
    return r.returncode


def py(n, *a): return [sys.executable, script(n), *a]


plan = {
    "cut": [("cut_codes", py("cut_codes.py", take)), ("render_plan", py("render_plan.py", take))],
    "join": None,
    "splice": None,
    "shake": [("shake", py("final.py", "shake"))],
    "subs": [("subs", py("final.py", "subs"))],
    "final": [("final", py("final.py", "final"))],
    # 24.11.2026 (speed): sound only, no picture: sfx_mix + mix_full.wav + MASK + cue_report (seconds). Tune effect levels
    # here first; 'final' afterwards reuses vid_subs.mp4 when the picture did not change (remux only).
    "audio": [("audio", py("final.py", "audio")), ("cue_report", py("cue_report.py"))],
    "checks": [("finalcheck", py("finalcheck.py", work, "film.mp4")),
               ("colorcheck", py("colorcheck.py", os.path.join("cut", f"{take}T"))),
               ("facecheck", py("facecheck.py", "film.mp4", "shots_d.json", "heads.json")),  # 0bx.2; skipped without heads.json
               ("cue_report", py("cue_report.py")),
               ("voice_check", py("voice_check.py"))],
    "review": [("review_sheet", py("review_sheet.py", "film.mp4", "shots_d.json", "review"))],
}

for i, st in enumerate(stages, 1):
    open(os.path.join(logs, f"{st}.log"), "w").close()
    if st == "splice":
        t0 = time.time()
        base = os.path.join(work, os.environ.get("BASELIST", os.path.join("cut", "all.txt")))
        new = {os.path.basename(f): os.path.join(work, "cut", f"{take}T", f)
               for f in os.listdir(os.path.join(work, "cut", f"{take}T")) if re.fullmatch(r"s\d+\.mp4", f)}
        lines = open(base, encoding="utf-8").read().splitlines()
        out, done = [], set()
        for l in lines:
            m = re.match(r"file '(.*)'", l.strip())
            b = os.path.basename(m.group(1)) if m else None
            if b in new: out.append(f"file '{os.path.abspath(new[b])}'"); done.add(b)
            else: out.append(l)
        miss = sorted(set(new) - done)
        print(f"[splice] {len(done)} of {len(new)} retake clips put into {os.path.basename(base)} "
              f"({len(lines)} clips), {time.time()-t0:.0f}s")
        if miss: print("   FAIL no slot for:", " ".join(miss)); sys.exit(i)
        if not os.path.exists(base + ".bak"): open(base + ".bak", "w", encoding="utf-8").write("\n".join(lines) + "\n")
        open(base, "w", encoding="utf-8").write("\n".join(out) + "\n")
        os.environ["JOINLIST"] = base; env["JOINLIST"] = base
        if "ONLY" not in os.environ:
            env["ONLY"] = ",".join(str(int(b[1:-4])) for b in sorted(done))
        continue
    if st == "check":
        # 25.11.2026 (speed, "Dlaczego": after each retake join+shake+final ran on the whole film, 4 x ~3 min, only to look at a few
        # shots): checks ONLY this take's clips, no film encode. preview.mp4 = concat (copy) of cut/<take>T/sNN.mp4 in shot order,
        # review sheets of those shots from it (review_<take>/), foreign-frame scan (spikes2) and colorcheck on the clips.
        # Freezes are already flagged by 'cut' (LOWUQ). Use: cut,check after every retake; join,shake,subs,final,checks,review ONCE
        # at the end (with splice before it). Shots with problems go into the next retake, not into a full-film rebuild.
        t0 = time.time(); td = os.path.join(work, "cut", f"{take}T")
        cl = sorted((int(f[1:-4]), f) for f in os.listdir(td) if re.fullmatch(r"s\d+\.mp4", f))
        lst = os.path.join(td, "check_list.txt")
        open(lst, "w", encoding="utf-8").write("".join(f"file '{os.path.join(td, f)}'\n" for _, f in cl))
        import json as _js
        sd = {s[0]: s for s in _js.load(open(os.path.join(work, "shots_d.json")))}
        sub = os.path.join(td, "shots_sub.json"); _js.dump([sd[n] for n, _ in cl if n in sd], open(sub, "w"))
        pv = os.path.join(td, "preview.mp4")
        rc = run(st, "preview", ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", lst, "-c", "copy", pv])
        if rc: sys.exit(i)
        env.pop("ONLY", None)
        for label, cmd in [("spikes2", py("spikes2.py", lst)), ("colorcheck", py("colorcheck.py", td)),
                           ("review_sheet", py("review_sheet.py", pv, sub, os.path.join(work, f"review_{take}")))]:
            run(st, label, cmd)
        print(f"[check] {len(cl)} clips of {take} checked in {time.time()-t0:.0f}s -> sheets {os.path.join(work, 'review_' + take)}")
        continue
    if st == "join":
        lst = os.environ.get("JOINLIST", os.path.join("cut", f"{take}T", "list.txt"))
        rc = run(st, "concat", ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0",
                                "-i", lst, "-c", "copy", "film_cut.mp4"])
        if rc: sys.exit(i)
        fc = os.path.join(work, "film_cut.mp4")
        open(os.path.join(logs, "join.stamp"), "w").write(f"{os.path.getsize(fc)} {int(os.path.getmtime(fc))}")
        continue
    if st in ("shake", "final"):
        # 24.11.2026 "Zamki": film_cut.mp4 was re-encoded 6x with eq= (brightness -0.09, gamma 0.9...) on top of itself to chase the
        # colorcheck target -> the delivered film was dark, flat and softer. film_cut.mp4 must be EXACTLY what 'join' wrote.
        # Colour/brightness changes go into render_plan.py (env GRADE, one pass from the raw capture) or into the Studio light presets.
        fc = os.path.join(work, "film_cut.mp4"); sp = os.path.join(logs, "join.stamp")
        cur = f"{os.path.getsize(fc)} {int(os.path.getmtime(fc))}" if os.path.exists(fc) else "none"
        if not os.path.exists(sp) or open(sp).read().strip() != cur:
            print(f"FAIL [{st}] film_cut.mp4 changed after 'join' (or join not run): no grading/re-encoding on film_cut.mp4; "
                  "use GRADE in render_plan.py or fix the light preset, then run cut,join again"); sys.exit(i)
    if st not in plan: print("unknown stage", st); sys.exit(i)
    for label, cmd in plan[st]:
        if label == "facecheck" and not os.path.exists(os.path.join(work, "heads.json")):
            print("[checks/facecheck] SKIPPED: no heads.json (Gates.heads -> heads.json)"); continue
        if label == "voice_check" and not os.environ.get("VFULL"):
            print("[checks/voice_check] SKIPPED: set VFULL (counts as not done)"); continue
        if run(st, label, cmd):
            print(f"STOP at stage {st} ({label}); full log: {os.path.join(logs, st + '.log')}")
            sys.exit(i)
print("POST DONE:", ",".join(stages), "| review sheets:", os.path.join(work, "review"))
