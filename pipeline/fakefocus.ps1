param([int]$spid,[int]$secs=60,[int]$mode=1,[int]$iv=15)
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Collections.Generic;
public class FF {
 public delegate bool EnumProc(IntPtr h, IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc f, IntPtr l);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
 public static List<IntPtr> Wins(uint pid){ var L=new List<IntPtr>(); EnumWindows((h,l)=>{uint p; GetWindowThreadProcessId(h,out p); if(p==pid && IsWindowVisible(h)){ L.Add(h); EnumChildWindows(h,(c,x)=>{L.Add(c);return true;},IntPtr.Zero);} return true;},IntPtr.Zero); return L; }
}
'@
$ws=[FF]::Wins([uint32]$spid)
"windows: $($ws.Count)"
$end=(Get-Date).AddSeconds($secs)
while((Get-Date) -lt $end){
 foreach($h in $ws){
  $r=[IntPtr]::Zero
  [void][FF]::PostMessage($h,0x1C,[IntPtr]1,[IntPtr]0)   # WM_ACTIVATEAPP true
  [void][FF]::PostMessage($h,0x86,[IntPtr]1,[IntPtr]0)   # WM_NCACTIVATE true
  if($mode -ge 2){ [void][FF]::PostMessage($h,0x06,[IntPtr]1,[IntPtr]0) } # WM_ACTIVATE WA_ACTIVE
  if($mode -ge 3){ [void][FF]::PostMessage($h,0x07,[IntPtr]0,[IntPtr]0) } # WM_SETFOCUS
 }
 Start-Sleep -Milliseconds $iv
}
"done"
