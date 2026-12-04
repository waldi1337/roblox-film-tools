# tool_disk.py (21.11.2026) - disk side of ToolSync.lua
#   python tool_disk.py push          -> every scripts/*.lua into plugin setting ToolDisk_<name> (Studios then read it in T.diff / T.recv(names,"disk"))
#   python tool_disk.py pull NAME...  -> ToolSrc_<NAME> (sent by T.send from a Studio) back into scripts/NAME.lua (old file kept as .bak_MMDDHHMM)
# Close no Studio for this; both Studios read the settings file on GetSetting.
import json, os, sys, glob, time, shutil
S = os.path.expandvars(r"%LOCALAPPDATA%\Roblox\321033049\InstalledPlugins\0\settings.json")
HERE = os.path.dirname(os.path.abspath(__file__))
d = json.load(open(S, encoding='utf-8-sig'))
cmd = sys.argv[1] if len(sys.argv) > 1 else ''
if cmd == 'push':
    n = 0
    for f in sorted(glob.glob(os.path.join(HERE, '*.lua'))):
        name = os.path.splitext(os.path.basename(f))[0]
        d['ToolDisk_' + name] = open(f, encoding='utf-8').read(); n += 1
        print(name, len(d['ToolDisk_' + name]))
    json.dump(d, open(S, 'w', encoding='utf-8'))
    print('pushed', n)
elif cmd == 'pull':
    for name in sys.argv[2:]:
        src = d.get('ToolSrc_' + name)
        if not src:
            print(name, 'no ToolSrc_ setting (run T.send first)'); continue
        f = os.path.join(HERE, name + '.lua')
        if os.path.exists(f):
            shutil.copy(f, f + '.bak_' + time.strftime('%m%d%H%M'))
        open(f, 'w', encoding='utf-8', newline='\n').write(src)
        print(name, 'written', len(src))
else:
    print(__doc__ or 'usage: push | pull NAME...')
