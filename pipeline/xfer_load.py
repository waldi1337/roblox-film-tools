"""Odwrotnosc xfer_dump.py: wpisuje plik .rbxm z archiwum z powrotem do settings.json pluginu,
zeby Studio wczytalo go przez XferKit.recv (bez "Insert from File" i bez klikania).

python xfer_load.py put <plik.rbxm|tag> [<tag_w_studio>]   -> Xfer_<tag>_1..n + _meta w settings.json
python xfer_load.py find <slowo> [<slowo> ...]               -> szuka w index.json (nazwy/sciezki elementow)
python xfer_load.py size <tag> [...]                         -> rozmiar plikow

Potem w Studio (jedno wywolanie execute_luau na jeden tag, <= 20 000 descendants):
  require(game.ServerStorage.XferKit:Clone()).recv("<tag>", game.ServerStorage)
Env SET = inna sciezka settings.json (test), ARCH = inny folder archiwum.
UWAGA: Studio moze nadpisac settings.json swoja kopia w pamieci; jesli recv mowi "no transfer",
uruchom put jeszcze raz tuz przed recv. Pierwsze uzycie w filmie = test na malym pliku.
"""
import base64, json, os, sys, time

SET = os.environ.get("SET") or os.path.expandvars(
    r"%LOCALAPPDATA%\Roblox\321033049\InstalledPlugins\0\settings.json")
ARCH = os.environ.get("ARCH") or os.path.expanduser(r"~\Documents\RobloxFilmArchive")
CH = 900000  # jak w XferKit.lua


def path_of(a):
    if os.path.isfile(a):
        return a
    p = os.path.join(ARCH, a if a.endswith(".rbxm") else a + ".rbxm")
    if not os.path.isfile(p):
        sys.exit("BRAK " + p)
    return p


def put(src, tag=None):
    p = path_of(src)
    tag = tag or os.path.splitext(os.path.basename(p))[0]
    b = open(p, "rb").read()
    if not b.startswith(b"<roblox!"):
        sys.exit("To nie jest binarny .rbxm: " + p)
    s = base64.b64encode(b).decode("ascii")
    with open(SET, "r", encoding="utf-8-sig") as f:
        d = json.load(f)
    n = (len(s) + CH - 1) // CH
    for i in range(1, n + 1):
        d[f"Xfer_{tag}_{i}"] = s[(i - 1) * CH:i * CH]
    d[f"Xfer_{tag}_meta"] = {"n": n, "len": len(s), "items": 0, "desc": 0,
                             "from": "archiwum", "t": int(time.time())}
    idx = d.get("Xfer__index") or {}
    idx[tag] = int(time.time())
    d["Xfer__index"] = idx
    tmp = SET + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False)
    os.replace(tmp, SET)
    print("OK", tag, f"{len(b)/1e6:.2f} MB", n, "chunks")


def find(words):
    idx = json.load(open(os.path.join(ARCH, "index.json"), encoding="utf-8"))
    words = [w.lower() for w in words]
    for tag, names in idx.items():
        names = names if isinstance(names, list) else [str(names)]
        hit = [x for x in names if any(w in str(x).lower() for w in words)]
        if hit or any(w in tag.lower() for w in words):
            print(tag, "|", "; ".join(map(str, hit or names))[:300])


def main():
    c = sys.argv[1]
    if c == "put":
        put(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
    elif c == "find":
        find(sys.argv[2:])
    elif c == "size":
        for t in sys.argv[2:]:
            print(t, f"{os.path.getsize(path_of(t))/1e6:.2f} MB")


main()
