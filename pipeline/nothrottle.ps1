# nothrottle.ps1 - switch off Windows 11 background power throttling (EcoQoS) for Roblox Studio
# without admin rights: SetProcessInformation(ProcessPowerThrottling) on our own processes.
# Also sets priority High and the GPU preference "high performance" (HKCU).
# Usage: nothrottle.ps1 [-spid <pid>]   (no -spid = all RobloxStudioBeta processes)
param([int]$spid = 0)
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class PT {
  [StructLayout(LayoutKind.Sequential)] public struct S { public uint Version; public uint ControlMask; public uint StateMask; }
  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint a, bool i, int pid);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetProcessInformation(IntPtr h, int cls, ref S info, int size);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  public static bool Off(int pid) {
    IntPtr h = OpenProcess(0x0200 | 0x1000, false, pid); // SET_INFORMATION | QUERY_LIMITED
    if (h == IntPtr.Zero) return false;
    S s = new S(); s.Version = 1; s.ControlMask = 1 | 4; s.StateMask = 0; // EXECUTION_SPEED + IGNORE_TIMER_RESOLUTION -> off
    bool ok = SetProcessInformation(h, 4, ref s, Marshal.SizeOf(typeof(S)));
    CloseHandle(h); return ok;
  }
}
"@
$procs = if ($spid) { Get-Process -Id $spid } else { Get-Process RobloxStudioBeta -ErrorAction SilentlyContinue }
$k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
if (-not (Test-Path $k)) { New-Item $k -Force | Out-Null }
foreach ($p in $procs) {
  $ok = [PT]::Off($p.Id)
  try { $p.PriorityClass = 'High' } catch {}
  if ($p.Path) { Set-ItemProperty $k -Name $p.Path -Value 'GpuPreference=2;' }
  "nothrottle pid $($p.Id): throttling-off=$ok priority=$($p.PriorityClass)"
}
