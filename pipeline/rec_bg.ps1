param([string]$out, [int]$secs, [int]$spid, [string]$film = "film", [int]$waitlock = 600, [int]$refresh = 95, [switch]$noblip, [switch]$blip, [switch]$frameidx, [int]$autostop = 1, [string]$studio = "")
# -frameidx (12.11.2026, measured): Studio delivers ~58 new frames/s, but with jittery timing (p95 25 ms), so the normal
# 60 fps CFR capture turns that into only ~53 unique frames/s (two frames in one slot -> one dropped, next slot duplicated).
# -frameidx writes EVERY delivered frame as the next output frame (setpts=N/60): no dups/drops from the capture itself.
# Only use it with a FIXED-STEP playback (the Play module advances t by exactly 1/60 per rendered frame instead of
# os.clock()); with clock-driven playback the shots would come out shorter by the missed frames.
# 11.11.2026 (skill 0j): no focus blips by default (keepactive.ps1 keeps Studio at 60 fps); -blip turns the old blips back on.
if (-not $blip) { $noblip = [switch]$true }
# -noblip (11.11.2026 "Lustro"): use together with keepactive.ps1 (fake WM_ACTIVATE keeps Studio at 60 fps). No focus is
# taken at all (the start blip waited for the user to stop typing, so the capture started late), no periodic blips.
# When ffmpeg is running the file "$out.started" appears: start the playback only after it exists.
# BACKGROUND recording (10.11.2026): records ONLY our Studio window with Windows Graphics Capture (ffmpeg gfxcapture),
# so the user can keep using the PC (other windows may cover Studio, other apps may have focus).
# Facts measured on this PC (Studio version-67c8b1dedbb74fed):
#   - Studio renders 60 fps for exactly 120 s after it loses focus, then drops to ~15 fps
#     (engine flag StudioDelayRenderThrottleOnFocusLoss=true, FInt StudioRenderThrottleFocusLossDelaySeconds=120;
#     overriding it in ClientSettings\ClientAppSettings.json does NOT work).
#   - Therefore this script gives Studio focus for ~0.3 s at start and every $refresh s ("blip"), then hands focus
#     straight back to the window the user had. A blip waits until the user has not touched keyboard/mouse for 0.7 s;
#     after 112 s without a blip it is forced (logged).
#   - The capture is the window without title bar (1920x1057 when maximised); it is padded at the top to the
#     monitor size, so frames match the old ddagrab captures pixel for pixel (cut_takes / crops unchanged).
#   - Studio must NOT be minimised (WGC delivers no new frames) -> abort.
# Exit codes: 0 ok, 2 lock busy, 3 dialog open, 4 aborted.
Add-Type @'
using System; using System.Text; using System.Runtime.InteropServices; using System.Collections.Generic;
public class WB {
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
 [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
 [StructLayout(LayoutKind.Sequential)] public struct LII { public uint cb; public uint t; }
 [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LII p);
 public static uint IdleMs() { var l = new LII(); l.cb = 8; GetLastInputInfo(ref l); return (uint)Environment.TickCount - l.t; }
 public delegate bool EP(IntPtr h, IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EP f, IntPtr l);
 public static string Title(IntPtr h) { var s = new StringBuilder(256); GetWindowText(h, s, 256); return s.ToString(); }
 public static List<string> Dialogs(uint pid, IntPtr main) {
  var r = new List<string>();
  EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p);
   if (p == pid && h != main && IsWindowVisible(h)) { var t = Title(h); if (t.Length > 0) r.Add(t); } return true; }, IntPtr.Zero);
  return r; }
}
'@
$lock = Join-Path $env:TEMP "rec.lock"
$p = Get-Process -Id $spid
$hw = $p.MainWindowHandle
# user, 10.11.2026: a lone Alt tap put the user's app (browser, Discord) into menu mode -> keyboard dead until a click.
# Any synthetic key event allows SetForegroundWindow; F24 (0x87) does nothing in any app.
function Alt { [WB]::keybd_event(0x87, 0, 0, [UIntPtr]::Zero); [WB]::keybd_event(0x87, 0, 2, [UIntPtr]::Zero) }
Add-Type -AssemblyName System.Windows.Forms
function ClaudeWin {
  # the Claude window, only when it sits on the same monitor as our Studio
  $c = Get-Process claude -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $c) { return [IntPtr]::Zero }
  $sm = [System.Windows.Forms.Screen]::FromHandle($hw).DeviceName
  if ([System.Windows.Forms.Screen]::FromHandle($c.MainWindowHandle).DeviceName -eq $sm) { return $c.MainWindowHandle }
  return [IntPtr]::Zero
}
Add-Type 'using System; using System.Runtime.InteropServices; public class WZ { [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f); }'
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Linq;
public class WZ2 {
 public delegate bool EP(IntPtr h, IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(EP f, IntPtr l);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
 // true when a visible window of one of the Studio processes is above the Claude window in z-order (EnumWindows = top first)
 public static bool StudioAbove(IntPtr claude, uint[] pids) {
  bool found = false, above = false;
  EnumWindows((h, l) => { if (h == claude) { found = true; return false; }
   if (IsWindowVisible(h) && !IsIconic(h)) { uint p; GetWindowThreadProcessId(h, out p); if (pids.Contains(p)) above = true; }
   return true; }, IntPtr.Zero);
  return found && above; }
}
'@
function Back($prev) {
  # user, 10.11.2026: during a take Claude stays visible on the Studio monitor; Studio only gets focus for the blip.
  # user, 10.11.2026 (2): returning to Claude must NOT move the keyboard into the Claude chat. The keyboard goes back
  # to the window the user had. SetWindowPos(NOACTIVATE) from this background process is ignored by Windows (tested),
  # so Claude is activated for ~50 ms (that lifts it above Studio) and the keyboard is handed straight back to the
  # user's window. Callers only do this after >= 0.7 s without keyboard/mouse input, so no keystroke lands in Claude.
  $cw = ClaudeWin
  if ($prev -ne [IntPtr]::Zero -and $prev -ne $hw) {
    if ($cw -ne [IntPtr]::Zero -and $prev -ne $cw) { Alt; [void][WB]::SetForegroundWindow($cw); Start-Sleep -Milliseconds 50 }
    Alt; [void][WB]::SetForegroundWindow($prev)
  } elseif ($cw -ne [IntPtr]::Zero) {
    # nothing to give the keyboard back to (or the user was in Studio): Claude is safer than Studio holding the keyboard
    Alt; [void][WB]::SetForegroundWindow($cw)
  }
}
function Blip([bool]$force) {
  # give our Studio focus for ~0.3 s (restarts its 120 s full-fps window), then bring Claude back to the front
  $prev = [WB]::GetForegroundWindow()
  if ($prev -eq $hw) { Back ([IntPtr]::Zero); return "fg" }
  if (-not $force -and [WB]::IdleMs() -lt 700) { return $null }
  Alt; [void][WB]::SetForegroundWindow($hw); Start-Sleep -Milliseconds 300
  $ok = ([WB]::GetForegroundWindow() -eq $hw)
  Back $prev
  if ($ok) { if ($force) { return "forced" } else { return "ok" } } else { return "fail" }
}

$t0 = Get-Date
while (Test-Path $lock) {
  $c = Get-Content $lock -Raw -ErrorAction SilentlyContinue
  $age = ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes
  if ($c -match [regex]::Escape($film) -or $age -gt 15) { break }
  if (((Get-Date) - $t0).TotalSeconds -gt $waitlock) { "LOCK BUSY: $c"; exit 2 }
  Start-Sleep -Seconds 10
}
"$film rec $(Get-Date -Format s) pid $PID" | Set-Content $lock
try {
  $d = [WB]::Dialogs([uint32]$spid, $hw)
  if ($d.Count -gt 0) { "DIALOG OPEN in our Studio: " + ($d -join ' | ') + " -> close it (Esc / OK) and start again"; exit 3 }
  if ([WB]::IsIconic($hw)) {
    # user minimised Studio: restore it without activating (SW_SHOWNOACTIVATE), maximise, keep Claude in front (Back below)
    Add-Type 'using System; using System.Runtime.InteropServices; public class WR { [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int c); }'
    # 11.11.2026: only SW_SHOWNOACTIVATE (4) - it restores the maximised state; the old extra SW_MAXIMIZE (3) can activate Studio
    [void][WR]::ShowWindowAsync($hw, 4); Start-Sleep -Milliseconds 1500
    if ([WB]::IsIconic($hw)) { "STUDIO MINIMISED and could not be restored"; exit 4 }
  }
  # start blip (wait up to 10 s for an idle moment, then force)
  $b = $null; $w = [Diagnostics.Stopwatch]::StartNew()
  if ($noblip) { $b = "skip"; $refresh = 99999 }
  while (-not $b -and $w.Elapsed.TotalSeconds -lt 10) { $b = Blip $false; if (-not $b) { Start-Sleep -Milliseconds 100 } }
  if (-not $b) { $b = Blip $true }
  if ($b -eq "fail") { "START BLIP FAIL (Studio did not take focus)"; exit 4 }
  $log = @("start:$b")
  $vf = "gfxcapture=hwnd=$([int64]$hw):capture_cursor=0:max_framerate=60,hwdownload,format=bgra,pad=w='max(1920,ceil(iw/2)*2)':h='max(1080,ceil(ih/2)*2)':x='(ow-iw)/2':y='oh-ih':color=black"
  # 12.11.2026: no EcoQoS/background throttling for our Studio, priority High (nothrottle.ps1)
  & (Join-Path $PSScriptRoot "nothrottle.ps1") -spid $spid | Out-Null
  if ($frameidx) { $vf = $vf.Replace("max_framerate=60", "max_framerate=120") + ",setpts=N/(60*TB)" }
  # 24.11.2026 autostop (SKILL "SZYBKOŚĆ" 5a): Studio writes plugin setting RecEnd (Gates.recEnd(), called at the end of P.take /
  # Storyboard.run) into the shared settings.json; when its value changes we stop ffmpeg 1.5 s later with 'q' on stdin
  # (clean MP4). -secs stays as the upper safety limit. -autostop 0 = old behaviour; -studio A|B = only that Studio's marker.
  $setf = Join-Path $env:LOCALAPPDATA "Roblox\321033049\InstalledPlugins\0\settings.json"
  function RecEndVal { try { $t = [IO.File]::ReadAllText($setf); $m = [regex]::Match($t, '"RecEnd"\s*:\s*"([^"]*)"'); if ($m.Success) { return $m.Groups[1].Value } } catch {}; return "" }
  $recEnd0 = RecEndVal; $stopAt = $null
  $psi = New-Object Diagnostics.ProcessStartInfo "ffmpeg", "-v error -y -filter_complex $vf -t $secs -r 60 -c:v h264_nvenc -preset p4 -rc constqp -qp 16 $out"
  $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.CreateNoWindow = $true
  $ff = [Diagnostics.Process]::Start($psi)
  try { $ff.PriorityClass = 'High' } catch {}
  # 12.11.2026: every OTHER ffmpeg/python (e.g. the other session cutting clips) -> Idle priority + upper half of the
  # CPU cores while we record, so it cannot steal Studio's frame time. Re-checked every second (new processes).
  $ncpu = [Environment]::ProcessorCount; $half = [int64]0
  for ($i = [int]($ncpu / 2); $i -lt $ncpu; $i++) { $half = $half -bor ([int64]1 -shl $i) }
  function Demote { Get-Process ffmpeg, python -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $ff.Id } | ForEach-Object {
      try { if ($_.PriorityClass -ne 'Idle') { $_.PriorityClass = 'Idle'; $_.ProcessorAffinity = [IntPtr]$half; $script:demoted++ } } catch {} } }
  $demoted = 0; Demote
  Remove-Item "$out.started" -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 400; "x" | Set-Content "$out.started"
  $sw = [Diagnostics.Stopwatch]::StartNew(); $last = 0.0; $abort = $null; $lastTop = 0.0; $tops = 0
  while (-not $ff.HasExited) {
    $el = $sw.Elapsed.TotalSeconds
    if ([WB]::IsIconic($hw)) { $abort = "Studio was minimised at {0:N1}s" -f $el }
    $fg = [WB]::GetForegroundWindow(); $x = 0; [void][WB]::GetWindowThreadProcessId($fg, [ref]$x)
    if ($x -eq $spid -and $fg -ne $hw) { $abort = "dialog of our Studio: '$([WB]::Title($fg))'" }
    if ($fg -eq $hw) { $last = $el }   # Studio has focus itself -> its timer is fresh
    elseif ($el - $last -gt $refresh) {
      $r = Blip ($el - $last -gt 112 -and -not $noblip)
      if ($r) { $log += ("blip:{0}@{1:N1}s" -f $r, $el); if ($r -ne "fail") { $last = $el } }
    }
    # user, 10.11.2026: Claude stays on top on the Studio monitor for the whole take. If any Studio window
    # (ours or the other session's) got above Claude, lift Claude again without taking the keyboard.
    # Not while the user works in a Studio window themselves (foreground = Studio).
    if ($el - $lastTop -gt 1.0) { $lastTop = $el
      Demote
      $cw = ClaudeWin
      if ($cw -ne [IntPtr]::Zero) {
        $fgp = 0; [void][WB]::GetWindowThreadProcessId([WB]::GetForegroundWindow(), [ref]$fgp)
        $studioPids = @(Get-Process RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { [uint32]$_.Id })
        if ($studioPids -notcontains [uint32]$fgp -and [WB]::IdleMs() -ge 700 -and [WZ2]::StudioAbove($cw, [uint32[]]$studioPids)) {
          Back ([WB]::GetForegroundWindow()); $tops++
        }
      }
    }
    if ($autostop -and $el -gt 3) {
      if (-not $stopAt) { $v = RecEndVal; if ($v -and $v -ne $recEnd0 -and (-not $studio -or $v.StartsWith("$studio|"))) { $stopAt = $el + 1.5; $log += ("recend@{0:N1}s" -f $el) } }
      elseif ($el -ge $stopAt) { try { $ff.StandardInput.Write("q"); $ff.StandardInput.Flush() } catch {}; $log += ("autostop@{0:N1}s" -f $el); $stopAt = 1e9 }
    }
    if ($abort) { Stop-Process -Id $ff.Id -Force -ErrorAction SilentlyContinue; break }
    Start-Sleep -Milliseconds 250
  }
  # only switch windows when a Studio window really covers Claude (skill 0j)
  $cw = ClaudeWin
  $sp = @(Get-Process RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { [uint32]$_.Id })
  if ($cw -ne [IntPtr]::Zero -and ([WB]::GetForegroundWindow() -eq $hw -or [WZ2]::StudioAbove($cw, [uint32[]]$sp))) { Back ([WB]::GetForegroundWindow()); $tops++ }
  "done; events: " + ($log -join ' ') + " claudeLifts:$tops demotedProcs:$demoted"
  if ($abort) { "ABORTED: $abort -> take unusable, record again"; exit 4 }
  if ($log -match "fail") { "WARNING: a blip failed -> Studio may have dropped to 15 fps after it; run rep.py / bg_check on the clips" }
} finally {
  $c = Get-Content $lock -Raw -ErrorAction SilentlyContinue
  if ($c -match "pid $PID") { Remove-Item $lock -Force -ErrorAction SilentlyContinue }
}
