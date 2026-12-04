import ctypes as _ct, sys as _sy, os as _os, time as _tm
if _sy.platform=='win32':  # 24.11.2026: Normal priority; Idle only while a capture holds a fresh rec.lock (rec_bg.ps1 also demotes us during captures)
    _lk=_os.path.join(_os.environ.get('TEMP',''),'rec.lock'); _rec=_os.path.exists(_lk) and _tm.time()-_os.path.getmtime(_lk)<900
    _ct.windll.kernel32.SetPriorityClass(_ct.windll.kernel32.GetCurrentProcess(), 0x40 if _rec else 0x20)
"""Szablon montazu (wzor: film "Zloty deszcz"). Przed uzyciem podmien LINES (tekst lektora, *slowo* = czerwony akcent) i SFX (efekty na akcjach); whooshe/transition na cieciach dodaje sfx_mix automatycznie (co ~3-4 ciecia, min. 3 s odstepu). Uzycie: python final.py subs|shake|final.
Montaz "Zloty deszcz": sklejenie ujec, wstrzas na starcie, napisy (Poppins Black 105), lektor + muzyka -15 dB + combo."""
import json, os, re, subprocess, sys
import numpy as np, soundfile as sf, cv2
from PIL import ImageFont

W = os.environ.get("KSZ", os.path.join(os.environ["TEMP"], "zd"))  # work folder of the current film
FA = os.path.join(os.path.expanduser("~"), "Documents", "GenAIPro", "FilmAssets")
os.chdir(W)

LINES = [
    "W moim świecie deszcz przypomina loterię.",
    "Podczas każdej burzy istnieje maleńka szansa, że jedna, jedyna kropla deszczu zamieni się w czyste *złoto*.",
    "A jeśli taka kropla cię dotknie, otrzymujesz jedno życzenie.",
    "Możesz poprosić o cokolwiek, a twoje życzenie natychmiast się spełni.",
    "Dlatego za każdym razem, gdy prognoza zapowiadała deszcz, całe miasteczko wpadało w szaleństwo.",
    "Ludzie odwoływali plany, wybiegali na ulice i wpatrywali się w chmury.",
    "Niektórzy budowali nawet ogromne sieci na dachach, licząc na to, że złapią złotą kroplę, zanim zrobi to ktoś inny.",
    "Od dzieciństwa marzyłem, żeby znaleźć taką kroplę.",
    "Miałem zeszyt pełen życzeń, które chciałem spełnić.",
    "Ogromny dom, prywatna wyspa i tyle pieniędzy, żebym już nigdy nie musiał się o nic martwić.",
    "Ale był jeden problem.",
    "Nigdy nawet nie widziałem złotej kropli deszczu.",
    "Pewnego popołudnia niebo zrobiło się całkowicie czarne.",
    "Nadciągała największa burza w roku i wszyscy wybiegli na zewnątrz.",
    "Chwyciłem kurtkę i wybiegłem na ulicę.",
    "Setki ludzi już przeszukiwały wzrokiem chmury.",
    "Jedni stali na dachach, inni wspinali się na drzewa, żeby mieć lepszy widok.",
    "Nagle ktoś krzyknął:",
    "— Złota kropla!",
    "Spojrzałem w górę i zobaczyłem, jak powoli opada przez powietrze.",
    "Świeciła jaśniej niż cokolwiek, co kiedykolwiek widziałem.",
    "Pobiegłem w jej stronę, wyciągając ręce.",
    "Ale kiedy byłem już blisko, jakiś nieznajomy stanął mi na drodze.",
    "Złota kropla spadła prosto na jego ramię.",
    "Wszyscy zaczęli wiwatować.",
    "Mężczyzna wyglądał na oszołomionego, gdy przed jego oczami pojawił się świecący napis:",
    "Jedno życzenie.",
    "Nawet się nie zastanawiał.",
    "— Chcę zostać *najbogatszym* człowiekiem na świecie!",
    "Ulica rozbłysła oślepiającym światłem.",
    "Nagle za jego plecami pojawiła się ogromna rezydencja.",
    "Na podjeździe stały luksusowe samochody, a jego ubranie zmieniło się w elegancki garnitur.",
    "Dostał wszystko, czego pragnął.",
    "Wróciłem do domu rozczarowany, ale obiecałem sobie, że nie przestanę próbować.",
    "Przez kolejne miesiące podczas każdej burzy szukałem złotej kropli.",
    "Zacząłem nawet nosić złoty parasol z ogromną dziurą pośrodku, licząc na to, że kropla wpadnie prosto przez nią.",
    "Ale nic się nie działo.",
    "Aż niemal rok później nadeszła kolejna potężna burza.",
    "Tym razem byłem przygotowany.",
    "Wspiąłem się na dach domu i uważnie obserwowałem chmury.",
    "Mijały godziny, a nic się nie wydarzyło.",
    "Już miałem się poddać, kiedy tuż nade mną pojawił się maleńki złoty błysk.",
    "Zamarłem.",
    "Kropla spadała prosto na moją głowę.",
    "Wyciągnąłem rękę i złota kropla idealnie wylądowała na mojej dłoni.",
    "Pojawił się świecący napis:",
    "Jedno życzenie.",
    "Nie mogłem w to uwierzyć.",
    "Po tylu miesiącach w końcu dostałem swoją szansę.",
    "Mogłem zażyczyć sobie nieograniczonej ilości pieniędzy, ogromnej rezydencji albo czegokolwiek, co tylko potrafiłem sobie wyobrazić.",
    "Ale wtedy spojrzałem na ulice.",
    "Setki ludzi wciąż szukały złotej kropli, tak jak ja przez cały ten czas.",
    "Niektórzy stali w deszczu razem ze swoimi dziećmi.",
    "Inni trzymali puste słoiki, licząc, że w końcu dopisze im szczęście.",
    "I nagle dokładnie wiedziałem, czego chcę.",
    "— Chcę, żeby *każdy* człowiek na świecie otrzymał jedno życzenie.",
    "Złota kropla rozbłysła tak mocno, że całe niebo rozświetliło się złotym blaskiem.",
    "A potem wydarzyło się coś niewiarygodnego.",
    "Każda pojedyncza kropla deszczu zamieniła się w *złoto*.",
    "Ludzie krzyczeli z radości, gdy złoty deszcz pokrywał ulice, dachy i ogrody.",
    "Miliony osób otrzymały własne świecące wiadomości.",
    "Po raz pierwszy w historii nikt nie musiał rywalizować o jedno życzenie.",
    "Patrząc, jak wszyscy świętują, zrozumiałem coś niezwykłego.",
    "Przez całe życie miałem nadzieję, że jedna złota kropla odmieni mój świat.",
    "A wystarczyło jedno życzenie, żebym odmienił świat wszystkich.",
]
# spoken syllables for numbers and words read differently than written (narrator gets a phonetic spelling, captions keep the real one)
NUMSYL = {"14:00": 4}
V = "aąeęioóuy"


def syl(w):
    w = re.sub(r"[^\wąćęłńóśźżĄĆĘŁŃÓŚŹŻ]", "", w).lower()
    if w in NUMSYL:
        return NUMSYL[w]
    n = 0
    for i, c in enumerate(w):
        if c in V:
            if c == "i" and i + 1 < len(w) and w[i + 1] in V:
                continue
            n += 1
    return max(1, n)


def clean(w):
    red = w.startswith("*") or w.endswith("*") or "*" in w
    w = w.replace("*", "")
    keep = re.findall(r"[?!]+$", w)
    w = re.sub(r"(?<!\d):|:(?!\d)", "", w)  # keep clock times like 22:00
    w = re.sub(r"[.,;…—–\-]+", "", w)
    w = re.sub(r"[?!]+", "", w)
    if keep:
        w += keep[0]
    return w, red


def captions():
    T = json.load(open(os.path.join(W, "voice", "lines.json"), encoding="utf-8"))
    y, sr = sf.read(os.path.join(W, "voice", "voice_full.wav"))
    if y.ndim > 1:
        y = y.mean(1)
    hop = sr // 100
    rms = np.array([np.sqrt(np.mean(y[i:i + hop] ** 2) + 1e-12) for i in range(0, len(y) - hop, hop)])
    db = 20 * np.log10(rms / rms.max())
    font = ImageFont.truetype(os.path.join(W, "font", "Poppins-Black.ttf"), 105)
    ev = []
    for li, line in enumerate(LINES):
        st, en = T[li]["start"], T[li]["end"]
        sents = [s for s in re.split(r"(?<=[.!?])\s+", line.strip()) if s]
        words_all = [(s_i, w) for s_i, s in enumerate(sents) for w in s.split()]
        tot = sum(syl(w) for _, w in words_all)
        t = st
        wt = []
        for s_i, w in words_all:
            d = (en - st) * syl(w) / tot
            # snap start to envelope minimum within +-70 ms
            k = int(t * 100)
            lo, hi = max(0, k - 7), min(len(db) - 1, k + 7)
            ts = (lo + int(np.argmin(db[lo:hi + 1]))) / 100 if (hi > lo and len(wt) > 0) else t
            wt.append([s_i, w, ts])
            t += d
        # chunks: 1-3 words, <= 980 px, nie przez zdania
        chunks = []
        cur = []
        for i, (s_i, w, ts) in enumerate(wt):
            cw, red = clean(w)
            if not cw:
                continue
            if cur:
                txt = " ".join(c[1] for c in cur + [(s_i, cw, ts, red)])
                if cur[0][0] != s_i or len(cur) >= 3 or font.getlength(txt) > 980:
                    chunks.append(cur)
                    cur = []
            cur.append((s_i, cw, ts, red))
        if cur:
            chunks.append(cur)
        starts = [c[0][2] for c in chunks] + [en]
        # min. dlugosc 0.2 s -> scal z nastepnym w tym samym zdaniu
        merged = []
        i = 0
        while i < len(chunks):
            c = chunks[i]
            if starts[i + 1] - starts[i] < 0.2 and i + 1 < len(chunks) and chunks[i + 1][0][0] == c[0][0] and len(c) + len(chunks[i + 1]) <= 4:
                chunks[i + 1] = c + chunks[i + 1]
                i += 1
                continue
            merged.append(c)
            i += 1
        chunks = merged
        starts = [c[0][2] for c in chunks] + [en]
        if len(chunks) > 1 and starts[-1] - starts[-2] < 0.25:
            starts[-2] = starts[-1] - 0.25
        for i, c in enumerate(chunks):
            a, b = starts[i], starts[i + 1] if i + 1 < len(chunks) else T[li + 1]["start"] if li + 1 < len(T) else en
            txt = " ".join(("{\\c&H1E1EE6&}" + w + "{\\c&HFFFFFF&}") if red else w for _, w, _, red in c)
            ev.append((a, b, txt))
    def ts(x):
        cs = int(round(x * 100))
        return f"{cs // 360000}:{cs // 6000 % 60:02d}:{cs // 100 % 60:02d}.{cs % 100:02d}"
    hdr = """[Script Info]
ScriptType: v4.00+
PlayResX: 1080
PlayResY: 1920
WrapStyle: 2
ScaledBorderAndShadow: yes

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Main,Poppins Black,105,&H00FFFFFF,&H00FFFFFF,&H00000000,&H64000000,0,0,0,0,100,100,0,0,1,7,5,5,40,40,0,1
Style: Lab,Poppins Black,95,&H002AD0FF,&H002AD0FF,&H00101828,&H64000000,0,0,0,0,100,100,0,0,1,7,4,5,40,40,0,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
    sh = json.load(open(os.path.join(W, "shots_d.json")))
    st, t0 = {}, 0.0
    for n, d, _, _ in sh:
        st[n] = (t0, t0 + d)
        t0 += d
    # time labels in the picture (shot, text, x, y, size, pop-in)
    LAB = []  # time labels are rendered in Roblox now
    with open(os.path.join(W, "subs.ass"), "w", encoding="utf-8") as f:
        f.write(hdr)
        for a, b, txt in ev:
            f.write(f"Dialogue: 0,{ts(a)},{ts(b)},Main,,0,0,0,,{{\\pos(540,1320)}}{txt}\n")
        for n, txt, x, y, fs, pop in LAB:
            a, b = st[n]
            anim = "\\fscx70\\fscy70\\t(0,140,\\fscx100\\fscy100)" if pop else ""
            f.write(f"Dialogue: 1,{ts(a)},{ts(b)},Lab,,0,0,0,,{{\\an5\\pos({x},{y})\\fs{fs}{anim}}}{txt}\n")
    print("captions", len(ev))


SHAKE_N = 26


def shake(src, out=None):
    N = SHAKE_N
    rng = np.random.default_rng(3)
    cap = cv2.VideoCapture(src)
    p = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", "1080x1920", "-r", "60", "-i", "-",
                          "-c:v", "libx264", "-crf", "10", "-preset", "veryfast", "-pix_fmt", "yuv420p", os.path.join(W, "head.mp4")], stdin=subprocess.PIPE)
    prev = np.zeros(2)
    for i in range(N):
        ok, fr = cap.read()
        k = (1 - i / N) ** 1.6
        off = rng.uniform(-1, 1, 2) * 30 * k
        z = 1 + 0.07 * k
        M = np.array([[z, 0, (1 - z) * 540 + off[0]], [0, z, (1 - z) * 960 + off[1]]])
        img = cv2.warpAffine(fr, M, (1080, 1920), borderMode=cv2.BORDER_REFLECT)
        d = off - prev
        L = int(min(25, np.hypot(*d)))
        if L > 1:
            ker = np.zeros((L, L))
            c = (L - 1) / 2
            ang = np.arctan2(d[1], d[0])
            for t in np.linspace(-c, c, L * 2):
                x, y = int(round(c + t * np.cos(ang))), int(round(c + t * np.sin(ang)))
                ker[y, x] = 1
            img = cv2.filter2D(img, -1, ker / ker.sum())
        prev = off
        p.stdin.write(img.tobytes())
    p.stdin.close()
    p.wait()
    # 24.11.2026: no tail re-encode here any more; final() joins head.mp4 + film_cut.mp4 (from frame N) in its one GPU encode


SFXD = r"C:\sfx"
# (shot, offset in shot, file, gain dB, max length)
SFX = [
    (7, 0.05, "fairy-dust-sfx", -12, 1.0), (10, 0.05, "pop-sound-effect_AsEdnw2", -8, 0.5), (12, 0.02, "pop-sound-effect_AsEdnw2", -8, 0.5),
    (18, 0.2, "shocked-roblox", -6, 0.8), 
    (29, 0.05, "fairy-dust-sfx", -12, 0.9), (31, 0.05, "money-soundfx", -10, 0.6), (34, 0.3, "awkward-moment", -10, 1.2),
    (36, 0.0, "cinematic-boom-hq", -9, 1.6), (43, 0.0, "running-footsteps-sound-effect-hd", -6, 0.7),
    (44, 0.0, "running-footsteps-sound-effect-hd", -6, 1.6), (51, 0.05, "fairy-dust-sfx", -10, 0.7), (54, 0.0, "heavenly-music-gaming-sound-effect-hd-mp3cut", -14, 1.5),
    (56, 0.0, "running-footsteps-sound-effect-hd", -6, 0.6), (61, 0.42, "gta-pick-up", -6, 0.6), (62, 0.05, "clapping-rapidly", -12, 1.0),
    (64, 0.2, "pop-sound-effect_AsEdnw2", -8, 0.5), (69, 0.1, "whoosh-wind", -9, 1.2), (71, 0.0, "cinematic-boom-hq", -9, 1.4),
    (74, 0.0, "money-soundfx", -9, 0.8), (84, 0.1, "awkward-moment", -10, 0.8),
    (94, 0.0, "shocked-roblox", -4, 0.6), (97, 0.55, "gta-pick-up", -6, 0.6),
    (98, 0.15, "pop-sound-effect_AsEdnw2", -8, 0.5), (103, 0.05, "money-soundfx", -10, 0.8), 
    (117, 0.1, "fairy-dust-sfx", -10, 1.0), (118, 0.0, "heavenly-music-gaming-sound-effect-hd-mp3cut", -12, 1.5),
    (121, 0.0, "theater-applause-128kbps", -14, 1.9), (122, 0.1, "confetti-pop-sound", -8, 0.8), (125, 0.15, "pop-sound-effect_AsEdnw2", -10, 0.5),
    (127, 0.0, "clapping-rapidly", -14, 1.6),
]


def sfx_mix(dur):
    import librosa
    sh = json.load(open(os.path.join(W, "shots_d.json")))
    st, t = {}, 0.0
    for n, d, _, _ in sh:
        st[n] = t
        t += d
    out = np.zeros(int(dur * 48000) + 48000)
    wh = np.zeros_like(out)  # whooshes/transitions: separate buffer, ducked less than the other effects
    # whoosh / transition on cuts (user: more whooshes, audible): peak lands on the cut
    # user 04.11.2026: never the same whoosh/transition twice in a row, and louder
    # (transition 0 dB, whooshes -2 dB; was -3 / -5). Rotate through all three files.
    # user 05.11.2026 ("NPC"): whooshes still too quiet -> +2/+3 dB and a lighter duck (own buffer, see below)
    POOL = [("whoosh-sfx", 2, 0.55, 0.15), ("transition", 3, 0.8, 0.18), ("whoosh-wind", 2, 0.55, 0.15)]
    lights = {n: l for n, _, l, _ in sh}
    order = [n for n, _, _, _ in sh]
    auto, last, prev, wi = [], -9.0, None, 0
    def pick(prefer=None):
        nonlocal wi, prev
        cands = [p for p in POOL if p[0] != prev]
        if prefer:
            pc = [p for p in cands if p[0] == prefer]
            if pc: cands = pc
        p = cands[wi % len(cands)]; wi += 1; prev = p[0]
        return p
    for i, n in enumerate(order[1:], 1):
        cut = st[n]
        change = lights[n] != lights[order[i - 1]]
        if (change and cut - last >= 3.0) or (not change and cut - last >= 3.4):
            f, g, ml, pre = pick("transition" if change else None)
            auto.append((cut - pre, f, g, ml)); last = cut
    for t, f, g, ml in auto:
        y, _ = librosa.load(os.path.join(SFXD, f + ".mp3"), sr=48000, mono=True)
        y = y[:int(ml * 48000)]
        fl = min(len(y), int(0.12 * 48000))
        y[-fl:] *= np.linspace(1, 0, fl)
        y *= 10 ** (g / 20)
        a = max(0, int(t * 48000))
        wh[a:a + len(y)] += y[:max(0, len(wh) - a)]
    print("auto whooshes", len(auto))
    PUNCH = {"vine-boom", "cinematic-boom-hq"}
    pb = np.zeros_like(out)
    for n, off, f, g, ml in SFX:
        y, _ = librosa.load(os.path.join(SFXD, f + ".mp3"), sr=48000, mono=True)
        y = y[:int(ml * 48000)]
        fl = min(len(y), int(0.12 * 48000))
        y[-fl:] *= np.linspace(1, 0, fl)
        # user 07.11.2026 ("Mama"): effects files differ a lot in level -> normalise each cue's loudest 50 ms to -15 dBFS + g
        e = np.sqrt(np.convolve(y ** 2, np.ones(2400) / 2400, "same")).max() + 1e-9
        y *= 10 ** ((-15 + g - 20 * np.log10(e)) / 20)
        a = int((st[n] + off) * 48000)
        tgt = pb if f in PUNCH else out
        tgt[a:a + len(y)] += y[:max(0, len(tgt) - a)]
    # no effect may cover a word -> duck effects under the voice wherever the narrator speaks.
    # user 05.11.2026 ("NPC"): -8 dB made effects and whooshes too quiet -> effects >= 5 dB under the voice,
    # whooshes/transitions >= 2 dB under it (they are short swells on cuts), dips widened less.
    VO, _ = sf.read(os.path.join(W, "voice", "voice_full.wav"))
    if VO.ndim > 1: VO = VO.mean(1)
    def duck(buf, under_db, widen):
        buf = buf[:int(dur * 48000)]
        HW = 960  # 20 ms
        nv = min(len(VO), len(buf))
        g = np.ones(len(buf) // HW + 1)
        for k in range(len(g)):
            a, b = k * HW, min((k + 1) * HW, nv)
            if b - a < 10: continue
            rv = np.sqrt(np.mean(VO[max(0, a - 4800):min(nv, b + 4800)] ** 2)) + 1e-9  # 200 ms voice envelope (Mama 07.11.2026: 20 ms dips crushed effects 10-20 dB)
            rs = np.sqrt(np.mean(buf[a:b] ** 2)) + 1e-9
            if 20 * np.log10(rv) > -42:
                g[k] = min(1.0, (rv * 10 ** (-under_db / 20)) / rs)
        g2 = g.copy()
        for k in range(len(g)): g2[k] = g[max(0, k - widen):k + widen + 1].min()
        g2 = np.convolve(g2, np.ones(5) / 5, mode="same")
        return buf * np.interp(np.arange(len(buf)), np.arange(len(g2)) * HW + HW / 2, g2)
    # user 07.11.2026 ("Mama"): effects (vine boom!) inaudible with a 5 dB duck -> 1 dB, punch hits not ducked below voice
    out = duck(out, 3.5, 0) + duck(wh, 2, 0) + duck(pb, -2, 0)
    sf.write(os.path.join(W, "sfx.wav"), out, 48000, subtype="PCM_24")


def mask_report(dur):
    """Pan Grymas 05.11.2026: after the mix, list every 50 ms window where something covers the narrator.
    SFX: effects louder than voice - 1.5 dB while the voice speaks (> -40 dB) -> must be empty except pause edges.
    ALL: music(-15 dB)+combo+effects louder than voice - 4 dB -> usually quiet word tails under the music; check the
    listed words by ear only if several windows in a row hit one word."""
    def ld(p):
        x, _ = sf.read(p); return x.mean(1) if x.ndim > 1 else x
    v = ld(os.path.join(W, "voice", "voice_full.wav")); n = len(v)
    s = ld(os.path.join(W, "sfx.wav"))[:n]; s = np.pad(s, (0, n - len(s)))
    tm = os.path.join(W, "_mask_m.wav"); tc = os.path.join(W, "_mask_c.wav")
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-stream_loop", "-1", "-i", os.path.join(FA, "TEMPOREX_Numbers_loop.mp3"), "-t", f"{dur:.3f}",
                    "-af", "volume=-15dB,aresample=48000", "-ac", "1", tm], check=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", os.path.join(FA, "combo-sound-1.mp3"), "-ac", "1", "-ar", "48000", tc], check=True)
    o = s.copy()
    for p in (tm, tc):
        x = ld(p)[:n]; o[:len(x)] += x; os.remove(p)
    lines = json.load(open(os.path.join(W, "voice", "lines.json"), encoding="utf-8"))
    def db(x): return 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-9)
    H = 2400; sfx_bad, all_bad = [], []
    for i in range(0, n - H, H):
        dv = db(v[i:i + H])
        if dv <= -40: continue
        t = i / 48000; ln = [k + 1 for k, r in enumerate(lines) if r["start"] <= t <= r["end"]]
        if db(s[i:i + H]) > dv - 1.5: sfx_bad.append(f"{t:.2f}s line {ln}")  # louder effects since "NPC": only near-equal/over the voice is a problem
        if db(o[i:i + H]) > dv - 4: all_bad.append(t)
    print("MASK sfx over voice:", len(sfx_bad), "; ".join(sfx_bad[:20]))
    print("MASK music+fx near voice (info):", len(all_bad), "windows")


def audio_only():
    """24.11.2026 (speed): sound without the picture: sfx.wav + mix_full.wav + mask report (a few seconds).
    Tune SFX levels with 'python final.py audio' + cue_report.py; the video is encoded once, at the end."""
    voice = os.path.join(W, "voice", "voice_full.wav")
    dur = sf.info(voice).duration
    sfx_mix(dur); mix = build_mix(dur); mask_report(dur); return mix


def build_mix(dur):
    voice = os.path.join(W, "voice", "voice_full.wav")
    fc = ("[1:a]volume=-15dB,aresample=48000[m];[2:a]aresample=48000[c];[3:a]aresample=48000[s];"
          "[0:a]aresample=48000[vo];[vo][m][c][s]amix=inputs=4:duration=first:normalize=0,alimiter=limit=0.97[a]")
    mix = os.path.join(W, "mix_full.wav")
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", voice, "-stream_loop", "-1", "-i", os.path.join(FA, "TEMPOREX_Numbers_loop.mp3"),
                    "-i", os.path.join(FA, "combo-sound-1.mp3"), "-i", os.path.join(W, "sfx.wav"), "-filter_complex", fc, "-map", "[a]", "-t", f"{dur:.3f}", mix], check=True)
    return mix


def final(src, out):
    voice = os.path.join(W, "voice", "voice_full.wav")
    dur = sf.info(voice).duration
    sfx_mix(dur)
    # audio i obraz osobno: wspolny graf przesuwal lektora o ~80 ms wzgledem miksu
    mix = build_mix(dur)
    vid = os.path.join(W, "vid_subs.mp4")
    # 24.11.2026 (speed): reuse vid_subs.mp4 when it is newer than everything the picture depends on
    # (film_cut.mp4, head.mp4, subs.ass) -> a sound-only change costs a remux of a few seconds, not a 30-40 s encode.
    deps = [p for p in (src, os.path.join(W, "head.mp4"), os.path.join(W, "subs.ass")) if os.path.exists(p)]
    if os.path.exists(vid) and all(os.path.getmtime(vid) > os.path.getmtime(p) for p in deps) and not os.environ.get("REENCODE"):
        print("video unchanged -> reusing vid_subs.mp4 (sound-only rebuild)")
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", vid, "-i", mix, "-map", "0:v", "-map", "1:a", "-c:v", "copy",
                        "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-t", f"{dur:.3f}", out], check=True)
        mask_report(dur); return
    # 24.11.2026: ONE video encode for shake + captions, on the GPU (h264_nvenc, same settings as render_plan.py);
    # head.mp4 = the 26 shaken frames from shake(); src = film_cut.mp4, used from frame SHAKE_N on
    head = os.path.join(W, "head.mp4")
    if os.path.exists(head) and os.path.getmtime(head) >= os.path.getmtime(src) - 1:
        ins = ["-i", head, "-i", src]
        fg = (f"[0:v]setpts=PTS-STARTPTS,fps=60[h];[1:v]trim=start_frame={SHAKE_N},setpts=PTS-STARTPTS,fps=60[t];"
              "[h][t]concat=n=2:v=1:a=0,ass=subs.ass:fontsdir=font[v]")
    else:
        print("WARNING: head.mp4 missing or older than film_cut.mp4 -> no opening shake (run the shake step first)")
        ins = ["-i", src]; fg = "[0:v]ass=subs.ass:fontsdir=font[v]"
    base = ["ffmpeg", "-loglevel", "error", "-y", *ins, "-filter_complex", fg, "-map", "[v]", "-t", f"{dur:.3f}", "-r", "60", "-an"]
    r = subprocess.run(base + ["-c:v", "h264_nvenc", "-preset", "p5", "-rc", "constqp", "-qp", "15", "-pix_fmt", "yuv420p", vid])
    if r.returncode:
        print("WARNING: h264_nvenc failed -> libx264 fallback")
        subprocess.run(base + ["-c:v", "libx264", "-crf", "15", "-preset", "fast", "-pix_fmt", "yuv420p", vid], check=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", vid, "-i", mix, "-map", "0:v", "-map", "1:a", "-c:v", "copy",
                    "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-t", f"{dur:.3f}", out], check=True)
    mask_report(dur)


if __name__ == "__main__":
    step = sys.argv[1]
    if step == "subs":
        captions()
    elif step == "shake":
        shake(os.path.join(W, "film_cut.mp4"))
    elif step == "audio":
        audio_only()
    elif step == "final":
        final(os.path.join(W, "film_cut.mp4"), os.path.join(W, "film.mp4"))

