param([int]$spid = 0)
# After a recording, retake capture or library sync: bring the Claude desktop window back to the front,
# but only when it sits on the same monitor as Roblox Studio (user, 10.11.2026).
# The keyboard stays where the user is typing (user, 10.11.2026: "po przełączeniu na claude nie ma mi pisać w czacie"):
# when another app (not Studio) has focus, Claude is only raised in z-order without activation.
Add-Type -AssemblyName System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public class FC { [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
[DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int c);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e); }
'@
$studios = if ($spid) { Get-Process -Id $spid -ErrorAction SilentlyContinue } else { Get-Process RobloxStudioBeta -ErrorAction SilentlyContinue }
$studios = @($studios | Where-Object { $_.MainWindowHandle -ne 0 })
$claude = Get-Process claude -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $claude) { "no claude window"; exit 0 }
$ch = $claude.MainWindowHandle
$cm = [System.Windows.Forms.Screen]::FromHandle($ch).DeviceName
$same = $false
foreach ($s in $studios) { if ([System.Windows.Forms.Screen]::FromHandle($s.MainWindowHandle).DeviceName -eq $cm) { $same = $true } }
if (-not $same) { "claude on $cm, studio elsewhere - nothing to do"; exit 0 }
if ([FC]::IsIconic($ch)) { [void][FC]::ShowWindowAsync($ch, 4) }
$fg = [FC]::GetForegroundWindow(); $fp = 0; [void][FC]::GetWindowThreadProcessId($fg, [ref]$fp)
$fname = if ($fp) { (Get-Process -Id $fp -ErrorAction SilentlyContinue).ProcessName } else { "" }
if ($fg -eq $ch) { "claude already in front"; exit 0 }
# 11.11.2026 (skill 0j): no window switch at all unless a Studio window really covers Claude
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Linq;
public class FZ { public delegate bool EP(IntPtr h, IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(EP f, IntPtr l);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
 public static bool StudioAbove(IntPtr claude, uint[] pids) { bool found = false, above = false;
  EnumWindows((h, l) => { if (h == claude) { found = true; return false; }
   if (IsWindowVisible(h) && !IsIconic(h)) { uint p; GetWindowThreadProcessId(h, out p); if (pids.Contains(p)) above = true; }
   return true; }, IntPtr.Zero); return found && above; } }
'@
$allStudio = @(Get-Process RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { [uint32]$_.Id })
if ($fname -ne "RobloxStudioBeta" -and -not [FZ]::StudioAbove($ch, [uint32[]]$allStudio)) { "studio not above claude - nothing to do"; exit 0 }
if ($fg -eq [IntPtr]::Zero -or $fname -eq "RobloxStudioBeta") {
  [FC]::keybd_event(0x87,0,0,[UIntPtr]::Zero); [FC]::keybd_event(0x87,0,2,[UIntPtr]::Zero)
  [void][FC]::SetForegroundWindow($ch); "claude raised (focus) on $cm"
} else {
  # SetWindowPos(NOACTIVATE) is ignored for a background process -> activate Claude for ~50 ms, then hand the keyboard back
  $w = [Diagnostics.Stopwatch]::StartNew()
  Add-Type 'using System; using System.Runtime.InteropServices; public class FI { [StructLayout(LayoutKind.Sequential)] public struct L { public uint cb; public uint t; } [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref L p); public static uint Idle() { var l = new L(); l.cb = 8; GetLastInputInfo(ref l); return (uint)Environment.TickCount - l.t; } }'
  while ([FI]::Idle() -lt 700 -and $w.Elapsed.TotalSeconds -lt 15) { Start-Sleep -Milliseconds 100 }
  [FC]::keybd_event(0x87,0,0,[UIntPtr]::Zero); [FC]::keybd_event(0x87,0,2,[UIntPtr]::Zero)
  [void][FC]::SetForegroundWindow($ch); Start-Sleep -Milliseconds 50
  [FC]::keybd_event(0x87,0,0,[UIntPtr]::Zero); [FC]::keybd_event(0x87,0,2,[UIntPtr]::Zero)
  [void][FC]::SetForegroundWindow($fg); "claude raised, keyboard back to $fname on $cm"
}
