"""Generowanie efektow dzwiekowych przez ai33.pro (ElevenLabs SFX) do biblioteki C:\\sfx\\ai33.

Klucz API: plik ~/.ai33_key (sam klucz, jedna linia) albo zmienna AI33_KEY.
Claude nigdy nie wpisuje ani nie wypisuje klucza - wklada go tam uzytkownik.

Uzycie:
  python sfx_ai33.py credits
  python sfx_ai33.py gen <nazwa> "<prompt po angielsku>" [sekundy|auto] [--loop] [--v2] [--infl 0.3]
  python sfx_ai33.py list            # katalog wygenerowanych efektow

Zapas: ElevenLabs bezposrednio. Gdy ai33 nie odpowiada (siec, timeout, 5xx/429, server_busy,
active_task_limit, brak kredytow, blad zadania), skrypt sam generuje ten sam efekt w ElevenLabs
(POST https://api.elevenlabs.io/v1/sound-generation). Klucz: plik ~/.elevenlabs_key albo
zmienna ELEVENLABS_API_KEY. --el = od razu ElevenLabs, --no-el = bez zapasu.
  python sfx_ai33.py elcredits       # stan subskrypcji ElevenLabs

Najpierw zawsze sprawdz katalog (list) i C:\\sfx - jesli pasujacy efekt juz jest, uzyj go zamiast generowac.
Koszt: 60 kredytow / sekunde (min 60), 'auto' = 300. Krotkie efekty -> podawaj dlugosc.
"""
import json, os, sys, time, urllib.request, urllib.error, datetime, re

API = "https://api.ai33.pro"
LIB = r"C:\sfx\ai33"
CAT = os.path.join(LIB, "catalog.json")
KEYFILE = os.path.join(os.path.expanduser("~"), ".ai33_key")
EL_API = "https://api.elevenlabs.io"
EL_KEYFILE = os.path.join(os.path.expanduser("~"), ".elevenlabs_key")
FALLBACK = True


class Ai33Down(Exception):
    """ai33 nie odpowiada / odrzuca zadanie -> mozna przejsc na ElevenLabs."""


def el_key():
    k = os.environ.get("ELEVENLABS_API_KEY")
    if not k and os.path.exists(EL_KEYFILE):
        k = open(EL_KEYFILE, encoding="utf-8").read().strip()
    return k


def el_gen(name, prompt, dur, loop, model, infl):
    """Generuje efekt bezposrednio w ElevenLabs (odpowiedz = gotowe MP3)."""
    k = el_key()
    if not k:
        sys.exit(f"ai33 nie dziala, a brak klucza ElevenLabs: utworz {EL_KEYFILE} (jedna linia z kluczem).")
    out = os.path.join(LIB, name + ".mp3")
    body = {"text": prompt[:450], "prompt_influence": infl, "loop": loop, "model_id": model}
    if dur is not None:
        body["duration_seconds"] = dur
    for m in ([model, "eleven_text_to_sound_v2"] if model != "eleven_text_to_sound_v2" else [model]):
        body["model_id"] = m
        req = urllib.request.Request(EL_API + "/v1/sound-generation?output_format=mp3_44100_192",
                                     data=json.dumps(body).encode(), method="POST", headers={
            "xi-api-key": k, "Content-Type": "application/json", "Accept": "audio/mpeg",
            "User-Agent": "sfx-el/1.0"})
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                data = r.read()
            break
        except urllib.error.HTTPError as e:
            msg = e.read().decode(errors="replace")[:400]
            if e.code in (400, 422) and "model" in msg.lower() and m != "eleven_text_to_sound_v2":
                print(f"ElevenLabs: model {m} odrzucony, probuje eleven_text_to_sound_v2")
                continue
            sys.exit(f"ElevenLabs HTTP {e.code}: {msg}")
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            sys.exit(f"ElevenLabs tez nie odpowiada: {e}")
    os.makedirs(LIB, exist_ok=True)
    open(out, "wb").write(data)
    cat = load_cat()
    cat.append({"file": name + ".mp3", "prompt": prompt, "duration": dur, "loop": loop,
                "model": m, "source": "elevenlabs", "date": datetime.date.today().isoformat()})
    save_cat(cat)
    print("OK (ElevenLabs)", out, f"{len(data)//1024} KB")


def key():
    k = os.environ.get("AI33_KEY")
    if not k and os.path.exists(KEYFILE):
        k = open(KEYFILE, encoding="utf-8").read().strip()
    if not k:
        sys.exit(f"Brak klucza API: utworz {KEYFILE} z kluczem z ai33.pro (API Document -> API Key).")
    return k


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(API + path, data=data, method=method, headers={
        "xi-api-key": key(), "Content-Type": "application/json", "User-Agent": "sfx-ai33/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        raise Ai33Down(f"HTTP {e.code}: {e.read().decode(errors='replace')[:400]}")
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as e:
        raise Ai33Down(f"brak odpowiedzi: {e}")


def load_cat():
    if os.path.exists(CAT):
        return json.load(open(CAT, encoding="utf-8"))
    return []


def save_cat(cat):
    os.makedirs(LIB, exist_ok=True)
    json.dump(cat, open(CAT, "w", encoding="utf-8"), ensure_ascii=False, indent=1)


def gen(name, prompt, dur, loop, model, infl):
    name = re.sub(r"[^a-z0-9_-]+", "-", name.lower()).strip("-")
    out = os.path.join(LIB, name + ".mp3")
    if os.path.exists(out):
        sys.exit(f"Juz istnieje: {out} (wybierz inna nazwe albo uzyj istniejacego)")
    if FALLBACK == "only":
        return el_gen(name, prompt, dur, loop, model, infl)
    try:
        body = {"text": prompt[:450], "duration_seconds": dur, "prompt_influence": infl,
                "loop": loop, "model_id": model}
        r = call("POST", "/v1/task/sound-effect", body)
        if not r.get("success"):
            raise Ai33Down(f"odrzucone: {r}")
        tid = r["task_id"]
        print("task", tid, "kredyty po:", r.get("ec_remain_credits"))
        finish(name, prompt, dur, loop, model, tid)
    except Ai33Down as e:
        if not FALLBACK:
            sys.exit(f"ai33: {e}")
        print(f"ai33 nie dziala ({str(e)[:160]}) -> ElevenLabs")
        el_gen(name, prompt, dur, loop, model, infl)


def download(url, out):
    req = urllib.request.Request(url, headers={
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)", "Accept": "*/*"})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            data = r.read()
    except urllib.error.HTTPError:
        req = urllib.request.Request(url, headers={"xi-api-key": key(), "User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=120) as r:
            data = r.read()
    open(out, "wb").write(data)


def finish(name, prompt, dur, loop, model, tid):
    """Czeka na zadanie i pobiera plik (tez do ponownego pobrania: fetch <nazwa> <task_id>)."""
    out = os.path.join(LIB, name + ".mp3")
    t0 = time.time()
    while True:
        time.sleep(2)
        t = call("GET", f"/v1/task/{tid}")
        st = t.get("status")
        if st == "done":
            break
        if st == "error":
            raise Ai33Down(f"zadanie nieudane: {t.get('error_message')}")
        if time.time() - t0 > 300:
            raise Ai33Down(f"timeout - task {tid} nadal '{st}' (mozna pozniej: fetch <nazwa> {tid})")
    md = t.get("metadata") or {}
    url = md.get("output_uri") or md.get("audio_url") or t.get("output_uri")
    os.makedirs(LIB, exist_ok=True)
    download(url, out)
    cat = load_cat()
    cat.append({"file": name + ".mp3", "prompt": prompt, "duration": dur, "loop": loop,
                "model": model, "credits": t.get("credit_cost"),
                "date": datetime.date.today().isoformat(), "task": tid})
    save_cat(cat)
    print("OK", out, "koszt:", t.get("credit_cost"))


def main():
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    global FALLBACK
    if "--no-el" in a:
        FALLBACK = False
    if "--el" in a:
        FALLBACK = "only"
    a = [x for x in a if x not in ("--el", "--no-el")]
    if a[0] == "credits":
        try:
            print(call("GET", "/v1/credits"))
        except Ai33Down as e:
            print("ai33:", e)
    elif a[0] == "elcredits":
        k = el_key()
        if not k:
            sys.exit(f"Brak klucza: {EL_KEYFILE}")
        req = urllib.request.Request(EL_API + "/v1/user/subscription", headers={"xi-api-key": k})
        try:
            d = json.loads(urllib.request.urlopen(req, timeout=30).read().decode())
            print({x: d.get(x) for x in ("tier", "character_count", "character_limit", "next_character_count_reset_unix")})
        except urllib.error.HTTPError as e:
            print(f"ElevenLabs HTTP {e.code}: {e.read().decode(errors='replace')[:300]}")
    elif a[0] == "list":
        for c in load_cat():
            print(f"{c['file']:32} {str(c['duration']):>5}s  {c['prompt'][:70]}")
    elif a[0] == "task":
        try:
            print(json.dumps(call("GET", f"/v1/task/{a[1]}"), indent=1)[:1500])
        except Ai33Down as e:
            sys.exit(f"ai33: {e}")
    elif a[0] == "fetch":  # fetch <nazwa> <task_id> "<prompt>" [sekundy] - pobierz gotowe zadanie bez nowej oplaty
        dur = float(a[4]) if len(a) > 4 else None
        try:
            finish(re.sub(r"[^a-z0-9_-]+", "-", a[1].lower()).strip("-"), a[3] if len(a) > 3 else "",
                   dur, False, "eleven_text_to_sound_v3", a[2])
        except Ai33Down as e:
            sys.exit(f"ai33: {e}")
    elif a[0] == "gen":
        name, prompt = a[1], a[2]
        dur = None
        if len(a) > 3 and not a[3].startswith("--") and a[3] != "auto":
            dur = max(0.5, min(30.0, float(a[3])))
        model = "eleven_text_to_sound_v2" if "--v2" in a else "eleven_text_to_sound_v3"
        infl = float(a[a.index("--infl") + 1]) if "--infl" in a else 0.7
        takes = int(a[a.index("--takes") + 1]) if "--takes" in a else 2
        if takes == 1:
            gen(name, prompt, dur, "--loop" in a, model, infl)
        else:  # kilka wersji: nazwa_t1, nazwa_t2... -> wybierz najlepsza, reszte usun (prune)
            for i in range(1, takes + 1):
                gen(f"{name}_t{i}", prompt, dur, "--loop" in a, model, infl)
    elif a[0] == "prune":  # prune <plik.mp3> ... - usun slabe wersje z dysku i katalogu
        cat = load_cat()
        for f in a[1:]:
            p = os.path.join(LIB, f)
            if os.path.exists(p):
                os.remove(p)
            cat = [c for c in cat if c["file"] != f]
        save_cat(cat)
        print("usunieto:", a[1:])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
