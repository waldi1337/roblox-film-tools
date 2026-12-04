"""Zapisuje transfery XferKit z settings.json Studio do plikow .rbxm.
python xfer_dump.py dump <tag> [<tag> ...]   -> <tag>.rbxm w tym folderze
python xfer_dump.py list
"""
import base64, json, os, sys

SET = os.path.expandvars(r"%LOCALAPPDATA%\Roblox\321033049\InstalledPlugins\0\settings.json")
OUT = os.path.dirname(os.path.abspath(__file__))


def load():
    with open(SET, "r", encoding="utf-8-sig") as f:
        return json.load(f)


def main():
    d = load()
    if sys.argv[1] == "list":
        for k, v in d.items():
            if k.startswith("Xfer_") and k.endswith("_meta"):
                print(k[5:-5], v)
        return
    tags = sys.argv[2:]
    if sys.argv[1] == "dumpall":
        tags = [k[5:-5] for k in d if k.startswith("Xfer_") and k.endswith("_meta")]
        ip = os.path.join(OUT, "index.json")
        idx = json.load(open(ip, encoding="utf-8")) if os.path.exists(ip) else {}
        for t in tags:
            if f"ArchIdx_{t}" in d:
                idx[t] = d[f"ArchIdx_{t}"]
        json.dump(idx, open(ip, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    for tag in tags:
        m = d.get(f"Xfer_{tag}_meta")
        if not m:
            print("BRAK", tag); continue
        s = "".join(d.get(f"Xfer_{tag}_{i}", "") for i in range(1, int(m["n"]) + 1))
        if len(s) != int(m["len"]):
            print("ZLA DLUGOSC", tag, len(s), m["len"]); continue
        b = base64.b64decode(s)
        p = os.path.join(OUT, tag + ".rbxm")
        with open(p, "wb") as f:
            f.write(b)
        print("OK", tag, f"{len(b)/1e6:.2f} MB", "naglowek", b[:8], "desc", m["desc"])


main()
