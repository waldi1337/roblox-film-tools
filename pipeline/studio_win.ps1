param([int]$spid, [ValidateSet("min","show","state")][string]$do = "state")
# Minimise / show OUR Studio window without moving the keyboard or activating anything (tested 11.11.2026).
# Minimised: execute_luau / XferKit / building work normally; MCP screen_capture returns an EMPTY frame and nothing renders.
# show = SW_SHOWNOACTIVATE (4): comes back maximised if it was maximised, foreground window unchanged.
# Never use this on the other session's Studio.
Add-Type 'using System; using System.Runtime.InteropServices; public class SWN { [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int c); [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h); [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h); }'
$h = (Get-Process -Id $spid).MainWindowHandle
if ($do -eq "min") { [void][SWN]::ShowWindowAsync($h, 7) }      # SW_SHOWMINNOACTIVE
if ($do -eq "show") { [void][SWN]::ShowWindowAsync($h, 4) }     # SW_SHOWNOACTIVATE
if ($do -ne "state") { Start-Sleep -Milliseconds 1500 }        # let Studio render again before a screenshot / capture
"minimised:{0} maximised:{1}" -f [SWN]::IsIconic($h), [SWN]::IsZoomed($h)
