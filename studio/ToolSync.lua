-- ToolSync (21.11.2026): keeps the shared TOOL modules identical in both Studios and in scripts/ (sets/characters/props go via the disk archive, 0t).
-- Transport = plugin settings (same file for both Studios, like XferKit). No keyboard, no windows.
--   T.snap(tag)            -> writes {name={len,h}} of every tool module to setting ToolSnap_<tag> ("A" or "B"); returns the count
--   T.diff(myTag,otherTag) -> lines "name | mine len/h | other len/h | disk len/h" for every module that differs (disk = scripts/*.lua put by tool_disk.py push)
--   T.send(names)          -> Source of each module to setting ToolSrc_<name>
--   T.recv(names, from)    -> from="other" (ToolSrc_<name>) or "disk" (ToolDisk_<name>): backs the old one up into ServerStorage.ToolBackup, compiles, installs
--   T.clear()              -> removes all ToolSrc_/ToolSnap_ settings (ToolDisk_ stays until the next push)
local T={}
local SS=game:GetService("ServerStorage")
T.NAMES={"ContactPoses","ShotChecks","Film3","Faces3","Act","Wardrobe","ZArt","ZFight","ZGrow","DoorKit","EatKit","SignCheck","TxtFX","Preflight","FloorCheck","Storyboard",
 "XferKit","SyncKit","SeatKit","SeatFit","RigFix","Gates","CropFit","FitCam","BedGlow","ToolSync","FilmStart",
 -- 28.11.2026: checks after building (BuildCheck) + the shared film library (rules/ujecia.md 0cj); PZ* = old helper modules every film loads
 "BuildCheck","FilmPlay","FilmScene","FilmShotA","FilmShotG","FilmHead","FilmLib","PZX","PZH","PZHDR","PZL"}
local function pl() T._p=T._p or PluginManager():CreatePlugin() return T._p end
local function hash(s) local h=5381 for i=1,#s do h=bit32.band(h*33+string.byte(s,i),0xFFFFFFFF) end return string.format("%08x",h) end
T.hash=hash
local function names() local l={} local seen={} for _,n in ipairs(T.NAMES) do seen[n]=true l[#l+1]=n end
 for _,m in ipairs(SS:GetChildren()) do if m:IsA("ModuleScript") and m:GetAttribute("Tool") and not seen[m.Name] then l[#l+1]=m.Name end end return l end
function T.snap(tag) local o={} local c=0 for _,n in ipairs(names()) do local m=SS:FindFirstChild(n) if m and m:IsA("ModuleScript") then o[n]={#m.Source,hash(m.Source)} c+=1 end end
 pl():SetSetting("ToolSnap_"..tag,o) return c end
function T.diff(my,other) local a=pl():GetSetting("ToolSnap_"..my) or {} local b=pl():GetSetting("ToolSnap_"..other) or {} local out={}
 local all={} for n in pairs(a) do all[n]=true end for n in pairs(b) do all[n]=true end for _,n in ipairs(names()) do all[n]=true end
 local ks={} for n in pairs(all) do ks[#ks+1]=n end table.sort(ks)
 for _,n in ipairs(ks) do local x,y=a[n],b[n] local d=pl():GetSetting("ToolDisk_"..n) local dz=d and {#d,hash(d)} or nil
  local function f(v) return v and (v[1].."/"..v[2]) or "-" end
  local same=(x and y and x[2]==y[2]) and (not dz or dz[2]==x[2])
  if not same and (x or y) then out[#out+1]=string.format("%s | %s %s | %s %s | disk %s",n,my,f(x),other,f(y),f(dz)) end end
 return #out==0 and "TOOLS IDENTICAL" or table.concat(out,"\n") end
function T.send(list) for _,n in ipairs(list) do local m=SS:FindFirstChild(n) assert(m and m:IsA("ModuleScript"),"no module "..n) pl():SetSetting("ToolSrc_"..n,m.Source) end return #list end
function T.recv(list,from) local bk=SS:FindFirstChild("ToolBackup") if not bk then bk=Instance.new("Folder") bk.Name="ToolBackup" bk.Parent=SS end local o={}
 for _,n in ipairs(list) do local src=pl():GetSetting((from=="disk" and "ToolDisk_" or "ToolSrc_")..n)
  if not src then o[#o+1]=n..": no source" continue end
  local fn,err=loadstring(src) if not fn then o[#o+1]=n..": COMPILE "..tostring(err):sub(1,120) continue end
  local m=SS:FindFirstChild(n) if m then local c=m:Clone() c.Name=n.."_"..os.date("%m%d%H%M") c.Parent=bk else m=Instance.new("ModuleScript") m.Name=n m.Parent=SS end
  m.Source=src o[#o+1]=n..": ok "..#src.."/"..hash(src) end
 return table.concat(o,"\n") end
function T.clear() local s=pl() for _,n in ipairs(names()) do s:SetSetting("ToolSrc_"..n,nil) end s:SetSetting("ToolSnap_A",nil) s:SetSetting("ToolSnap_B",nil) return "cleared" end
return T
