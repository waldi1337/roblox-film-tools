# studio_narrow.ps1 - make OUR Studio window narrow (portrait-ish) without activating it, or maximise it back.
# Idea (12.11.2026): the film only uses the centre 9:16 crop of the viewport (~28 % of a 1920-wide window),
# so a narrow window renders ~3x fewer pixels at the same height -> more fps. Vertical FOV is unchanged.
# Usage: studio_narrow.ps1 -spid <pid> -do narrow [-w 640]   |   -do max   |   -do state
param([int]$spid, [ValidateSet("narrow","max","state")][string]$do = "state", [int]$w = 640)
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class SN {
  [StructLayout(LayoutKind.Sequential)] public struct PT { public int x, y; }
  [StructLayout(LayoutKind.Sequential)] public struct RC { public int l, t, r, b; }
  [StructLayout(LayoutKind.Sequential)] public struct WP { public int len, flags, show; public PT min, max; public RC norm; }
  [DllImport("user32.dll")] public static extern bool GetWindowPlacement(IntPtr h, ref WP p);
  [DllImport("user32.dll")] public static extern bool SetWindowPlacement(IntPtr h, ref WP p);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RC r);
  [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
}
"@
Add-Type -AssemblyName System.Windows.Forms
$h = (Get-Process -Id $spid).MainWindowHandle
$wa = [System.Windows.Forms.Screen]::FromHandle($h).WorkingArea
$p = New-Object SN+WP; $p.len = [Runtime.InteropServices.Marshal]::SizeOf($p); [void][SN]::GetWindowPlacement($h, [ref]$p)
if ($do -eq "narrow") {
  $x = $wa.X + [int](($wa.Width - $w) / 2)
  $p.norm.l = $x; $p.norm.r = $x + $w; $p.norm.t = $wa.Y; $p.norm.b = $wa.Y + $wa.Height
  $p.show = 4; $p.flags = 0                      # SW_SHOWNOACTIVATE: leave the maximised state, no activation
  [void][SN]::SetWindowPlacement($h, [ref]$p); Start-Sleep -Milliseconds 500
  # then size/position in SCREEN coordinates, centred on the monitor (Studio's minimum width is ~656)
  [void][SN]::SetWindowPos($h, [IntPtr]::Zero, $x, $wa.Y, $w, $wa.Height, 0x0014); Start-Sleep -Milliseconds 1500
}
if ($do -eq "max") { $p.show = 3; [void][SN]::SetWindowPlacement($h, [ref]$p); Start-Sleep -Milliseconds 1500 }
$r = New-Object SN+RC; [void][SN]::GetWindowRect($h, [ref]$r)
"window {0}x{1} at ({2},{3})" -f ($r.r - $r.l), ($r.b - $r.t), $r.l, $r.t
