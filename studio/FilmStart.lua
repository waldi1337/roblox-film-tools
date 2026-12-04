-- FilmStart (25.11.2026, speed: "Dlaczego" start took 62 calls / 16 min: slot reads, snap/diff, 8 script_reads of the previous
-- film's modules, function listings one by one). Two calls per film start, together with `python scripts/film_start.py` on disk:
--   FS.claim(film)        -> reads FilmSlot/FilmSlotTime/StudioName; claims the slot ONLY if it is "wolne"/"gotowy:*"/"" (never a
--                            "film:"/"poprawki:" slot of another session); returns slot line + instance counts (0t: <= ~600 000)
--                            + T.snap(<StudioName>). Run it in each Studio you consider; claim only in the one you will use.
--   FS.report(film, prev) -> (>= 10 s after claim, rule 0bc slot race) re-reads the slot and checks FilmSlotTime is ours;
--                            tool modules vs disk (ToolDisk_*, after `tool_disk.py push`) and vs the other Studio's last snap;
--                            API of the previous film's modules: every ServerStorage module whose name starts with <prev>
--                            (e.g. "DL") or is "Play"..prev: its first comment lines + `function X.name(args)` signatures (<= 6000 chars).
-- Nothing is installed automatically: modules that differ are listed; install with ToolSync T.recv as in 0e.2.
local FS={}
local SS=game:GetService("ServerStorage")
local function pl() FS._p=FS._p or PluginManager():CreatePlugin() return FS._p end

function FS.claim(film)
 local nm=tostring(SS:GetAttribute("StudioName")) local slot=tostring(SS:GetAttribute("FilmSlot") or "") local st=SS:GetAttribute("FilmSlotTime") or 0
 local free=(slot=="" or slot=="nil" or slot=="wolne" or slot:find("^gotowy:")~=nil)
 local line=string.format("Studio %s | slot %s | %.1f h ago",nm,slot,(os.time()-st)/3600)
 if free then local t=os.time() SS:SetAttribute("FilmSlot","film:"..film) SS:SetAttribute("FilmSlotTime",t) _G.FS_MYSLOT=t line=line.." -> CLAIMED film:"..film.." (run FS.report in >= 10 s)"
 elseif slot=="film:"..film or slot=="poprawki:"..film then _G.FS_MYSLOT=st line=line.." -> already ours"
 else line=line.." -> BUSY (other session) - do not use" end
 local n1,n2=#SS:GetDescendants(),#workspace:GetDescendants()
 local ok,T=pcall(function() return require(SS.ToolSync:Clone()) end) local sn=ok and T.snap(nm) or "no ToolSync"
 return string.format("%s\ninstances SS %d + WS %d = %d%s | snap %s",line,n1,n2,n1+n2,(n1+n2>600000) and " (> 600k: archive first, 0t)" or "",tostring(sn))
end

function FS.report(film,prev)
 local o={} local nm=tostring(SS:GetAttribute("StudioName")) local slot=tostring(SS:GetAttribute("FilmSlot"))
 local mine=(slot=="film:"..film or slot=="poprawki:"..film) and SS:GetAttribute("FilmSlotTime")==_G.FS_MYSLOT
 o[#o+1]=string.format("slot %s %s",slot,mine and "OK (ours)" or "!! NOT OURS - another session wrote the slot, pick the other Studio")
 local T=require(SS.ToolSync:Clone()) T.snap(nm)
 local other=(nm=="A") and "B" or "A" local snapO=pl():GetSetting("ToolSnap_"..other) or {}
 local d={}
 for _,n in ipairs(T.NAMES) do local m=SS:FindFirstChild(n) local disk=pl():GetSetting("ToolDisk_"..n)
  local mh=m and m:IsA("ModuleScript") and T.hash(m.Source) or nil local dh=disk and T.hash(disk) or nil local oh=snapO[n] and snapO[n][2] or nil
  if (dh and mh~=dh) or (oh and mh~=oh) then d[#d+1]=string.format("%s | %s %s | disk %s | %s %s",n,nm,mh and (#m.Source.."/"..mh) or "-",dh and (#disk.."/"..dh) or "-",other,oh and (snapO[n][1].."/"..oh) or "-") end end
 o[#o+1]=#d==0 and "TOOLS IDENTICAL (studio = disk"..(next(snapO) and (" = "..other..")") or ")") or ("TOOLS DIFFER (newest code wins, 0e.2):\n"..table.concat(d,"\n"))
 if prev and prev~="" then local api={} local mods={}
  for _,m in ipairs(SS:GetChildren()) do if m:IsA("ModuleScript") and (m.Name:sub(1,#prev)==prev or m.Name=="Play"..prev) then mods[#mods+1]=m end end
  table.sort(mods,function(a,b) return a.Name<b.Name end)
  for _,m in ipairs(mods) do local s=m.Source local head={} for l in s:gmatch("[^\n]+") do if l:match("^%-%-") and #head<3 then head[#head+1]=l:sub(1,160) elseif not l:match("^%-%-") then break end end
   local fn={} for name,args in s:gmatch("\nfunction ([%w_%.:]+)%(([^%)]*)%)") do fn[#fn+1]=name.."("..args..")" end
   for name,args in s:gmatch("\n%s*([%w_]+%.[%w_]+)%s*=%s*function%(([^%)]*)%)") do fn[#fn+1]=name.."("..args..")" end
   api[#api+1]=string.format("== %s (%d lines) %s\n%s",m.Name,select(2,s:gsub("\n","")),table.concat(head," / "),table.concat(fn,", ")) end
  local a=table.concat(api,"\n") o[#o+1]="API of "..prev.." modules ("..#mods.."):\n"..a:sub(1,6000)..(#a>6000 and "\n...(cut)" or "") end
 if mine and #d==0 then SS:SetAttribute("SyncDone",film.." "..os.date("%H:%M").." tools identical") o[#o+1]="SyncDone set" end
 return table.concat(o,"\n")
end
return FS
