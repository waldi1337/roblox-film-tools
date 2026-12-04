# film_status.py - ONE call that replaces every "is it done yet / read the log" call (OBOWIAZKOWE 9, 25.11.2026).
#   python film_status.py [--film <folder in %TEMP%>]                 -> status (<= ~1500 chars)
#   python film_status.py --film <f> --wait <take> [--timeout 900]     -> blocks until rec/<take>.take.txt has "exit",
#                                                                         then prints the status (run it with run_in_background)
# Shows: newest captures (last log lines, exit), rec.lock, running ffmpeg, GatesLast / GatesSelfTest / RecEnd from the
# plugin settings, newest post_logs (last line each). Never write a separate tail/Get-Content/sleep call instead of this.
import sys, os, json, time, glob, subprocess
def arg(n, d=None):
    return sys.argv[sys.argv.index(n) + 1] if n in sys.argv and sys.argv.index(n) + 1 < len(sys.argv) else d
T = os.environ.get('TEMP', '')
PLUG = os.path.expandvars(r'%LOCALAPPDATA%\Roblox\321033049\InstalledPlugins\0\settings.json')
film = arg('--film') or os.environ.get('FILM')
if not film:
    c = [d for d in glob.glob(os.path.join(T, '*')) if os.path.isdir(os.path.join(d, 'rec'))]
    film = max(c, key=os.path.getmtime) if c else ''
W = film if os.path.isabs(film) else os.path.join(T, film)
def age(p):
    try: return '%ds' % (time.time() - os.path.getmtime(p))
    except Exception: return '?'
def tail(p, n=2):
    try:
        L = [l.strip() for l in open(p, encoding='utf-8', errors='replace').read().splitlines() if l.strip()]
        return ' / '.join(x[:110] for x in L[-n:])
    except Exception: return ''
wt = arg('--wait')
if wt:
    p = os.path.join(W, 'rec', wt + '.take.txt'); to = float(arg('--timeout', '900')); t0 = time.time()
    while time.time() - t0 < to:
        try:
            if 'exit' in open(p, encoding='utf-8', errors='replace').read(): break
        except Exception: pass
        time.sleep(2)
    print('WAIT %s: %s after %ds' % (wt, 'exit' if time.time() - t0 < to else 'TIMEOUT', time.time() - t0))
out = ['film %s' % W]
tk = sorted(glob.glob(os.path.join(W, 'rec', '*.take.txt')), key=os.path.getmtime)[-2:]
for p in tk:
    txt = open(p, encoding='utf-8', errors='replace').read()
    out.append('take %s (%s ago)%s: %s' % (os.path.basename(p)[:-9], age(p), ' EXIT' if 'exit' in txt else ' running?', tail(p)))
lk = os.path.join(T, 'rec.lock')
out.append('rec.lock: ' + (('%s ago: %s' % (age(lk), tail(lk, 1)[:80])) if os.path.exists(lk) else 'free'))
try:
    r = subprocess.run(['powershell', '-NoProfile', '-Command', "Get-CimInstance Win32_Process -Filter \"Name='ffmpeg.exe'\" | % { [string]$_.ProcessId + ' ' + ([string]$_.CommandLine).Substring(0,[Math]::Min(90,([string]$_.CommandLine).Length)) }"],
                       capture_output=True, text=True, timeout=20)
    ff = [l for l in r.stdout.splitlines() if l.strip()]
    out.append('ffmpeg: %d%s' % (len(ff), (' | ' + ' | '.join(ff[:3])) if ff else ''))
except Exception as e: out.append('ffmpeg: ? (%s)' % e)
try:
    P = json.load(open(PLUG, encoding='utf-8'))
    g = P.get('GatesLast') or {}
    if g: out.append('GatesLast: %s ok=%s nfail=%s %s ago%s%s' % (g.get('play'), g.get('ok'), g.get('nfail'), int(time.time() - g.get('time', 0)),
                     ' PARTIAL(%s)' % g.get('shots') if g.get('partial') else '', (' skips: ' + str(g.get('skips'))[:120]) if g.get('skips') else ''))
    s = P.get('GatesSelfTest') or {}
    if s: out.append('SelfTest: %s (%ds ago)' % (s.get('text', '')[:100], time.time() - s.get('time', 0)))
    if P.get('RecEnd'): out.append('RecEnd: ' + str(P.get('RecEnd'))[:60])
except Exception as e: out.append('plugin settings: ? (%s)' % e)
logs = sorted(glob.glob(os.path.join(W, 'post_logs', '*.log')), key=os.path.getmtime)[-5:]
for p in logs:
    if time.time() - os.path.getmtime(p) < 6 * 3600: out.append('post %s (%s ago): %s' % (os.path.basename(p), age(p), tail(p, 1)))
print('\n'.join(out)[:1500])
