-- Gates (17.11.2026, "Niedzwiedz"): ONE call that runs every check that is already code, returns ONLY failures.
-- G.run(playName, a, b, opt) -> "GATES OK" or lines "shot | gate | what | number" + counts per gate.
-- opt: sets={...} (Preflight sets), models={...} (ZFight scan; empty = every child model of the sets, 26.11.2026), castOK={names}, skip={preflight=true,floor=true,...}
-- shot fields read: facing={{who, targetVector|otherName}}, need={function(F,X,sh)->Vector3 ...}, whip=true (allow big camera jumps)
-- Any gate that errors is reported as SKIPPED <gate> and counts as a failure.
-- prophead + insertbg (30.11.2026, "Bajki"): see the comments at the gates in the per-shot sample loop.
-- 0av (18.11.2026, "Lzejsza"): headin = shot with cast but no cast head inside the 9:16 crop (feet/hand-only framing; field insert=true for a planned prop insert);
--   fgblock = a cast member in front of the camera whose head is out of the crop or turned away (dot<-0.2) fills > 35% of the crop (back/hat/suit covering the frame; field fgOK={name=true}).
-- faceglass (25.11.2026 "Ziewanie"): head seen through a semi-transparent part (vehicle window, shelter glass) = blank face
--   (SurfaceGui not drawn behind transparency). Shot field glassOK=true to allow. Fix: LocalTransparencyModifier=1 on the glass in that shot.
-- 0bq.5 (25.11.2026 "Dlaczego"): textdir (FX text props: attr TextUp + Reader, shot field textFor={Part="viewer"|"reader"}, model attr Stack=true),
--   propblock (lone plain block FX prop big in crop / at a head or hand; attr PropOK or field blockOK={Name=true}),
--   needprop (line names a small prop -> field needObj={"Name"} must be mesh / >=8 parts / text; field propOK=true to waive).
-- Long runs: call inside task.spawn and poll a _G result (a whole film in one blocking call drops the MCP connection).
-- 0bk (21.11.2026, "Balagan" v1: rules existed only as text and were skipped -> now code):
--   quality  = Studio EditQualityLevel must be Level21 (Automatic = pixelated clothes in the capture); the gate sets it and reports.
--   heading  = every moving model that carries attribute Front (local unit vector of its front, set ONCE on the store/library source)
--              must move along its front: dot(front, moveDir) > 0.9 between samples. A model that moves > 2 studs in a shot
--              WITHOUT Front is a failure ("front missing"), so new vehicles/bikes/animals cannot slip through untagged.
--              Static models with Front + FaceTarget (world Vector3) must face it (dot > 0.9): goals, bus stops, stalls.
--              Part-built creatures: write attribute RootCF (CFrame) in their pose function; it is used instead of the pivot.
--   runwalk  = cast member playing Base_run/Base_walk (X.anim writes attributes Anim + AnimSpd) must really travel:
--              measured horizontal speed / (AnimSpd * 11 run | 6.1 walk * scale) within 0.7..1.4 ("running in place" otherwise).
--   creature = every BasePart of a model with attribute Creature=true is tested with GetPartsInPart against opt.sets at all 10 samples.
--   (effect models - eyes, labels, sparkles, notes - must carry NoFront=true, set by the helper that creates them;
--    shot field headOK={Name=true} for a deliberate spin, inPlace={Name=true} for deliberate running on the spot)
-- 0bm.2 (21.11.2026, "Ostatni kawalek"): float = cast feet more than 0.25 above the surface below (shot field airOK={Name=true} for jumps/falls).
-- 0bl (21.11.2026, "Golebie"): sun = outdoor day shot with sun elevation > 60 (highsun=true to allow) or sun > 140 deg from behind
--   the camera (backlit=true to allow); ambient = day preset with OutdoorAmbient > 125 / Ambient > 115 (opt.ambMax/ambInMax);
--   shadow = per light preset, character shadow tip inside the 9:16 crop in < 50% of wide shots (shadowOK=true per shot).
--   holdup   = model with attributes UpL (local axis) + UpMin (min dot with world up) must keep that axis up (guitar neck, bike, laptop).
local G={}
local SS=game:GetService("ServerStorage")
local V=Vector3.new
-- 0bl.1: G.quality() = set Level21 + MeshPartDetailLevel Level04 and report. Call it right before EVERY take/retake capture
-- (the setting falls back to Automatic after a Studio restart); the take's Lua start line must print "QUALITY OK".
function G.quality()
 local r=settings().Rendering local was={}
 if r.EditQualityLevel~=Enum.QualityLevel.Level21 then was[#was+1]="EditQualityLevel="..tostring(r.EditQualityLevel) r.EditQualityLevel=Enum.QualityLevel.Level21 end
 pcall(function() if r.QualityLevel~=Enum.QualityLevel.Level21 then r.QualityLevel=Enum.QualityLevel.Level21 end end)
 pcall(function() if r.MeshPartDetailLevel~=Enum.MeshPartDetailLevel.Level04 then was[#was+1]="MeshPartDetailLevel="..tostring(r.MeshPartDetailLevel) r.MeshPartDetailLevel=Enum.MeshPartDetailLevel.Level04 end end)
 local ok=r.EditQualityLevel==Enum.QualityLevel.Level21
 if #was>0 then return (ok and "QUALITY OK (WAS " or "QUALITY FAIL (WAS ")..table.concat(was,", ")..")" end
 return "QUALITY OK"
end
-- 0bv.1 (23.11.2026 "Pocztowka" 1:06: the store crocodile appeared ~0.25 s late in the take): G.preload(folders) = ContentProvider:PreloadAsync
-- of every store/library source the film clones (PCStore, Props.Packs subsets...), records their MeshIds/TextureIDs in _G.PRELOADED.
-- Call it in P.warm (before every take). Gate lateload fails for any visible FX MeshPart whose MeshId was not preloaded.
function G.preload(folders)
 local CP=game:GetService("ContentProvider") _G.PRELOADED=_G.PRELOADED or {} local list={}
 for _,f in ipairs(folders or {}) do for _,d in ipairs(f:GetDescendants()) do if d:IsA("MeshPart") then _G.PRELOADED[d.MeshId]=true list[#list+1]=d end end end
 pcall(function() CP:PreloadAsync(list) end) return #list
end
-- 0bx.2 (24.11.2026, "Gwiazdy" 2:00/2:11: faces burnt white by stacked face lights at night): G.heads(play,a,b,k)
-- -> JSON {"n":[[x0,y0,x1,y1],...]} = head boxes of sh.cast at the middle of each shot, normalised to the centred 9:16 crop
-- of the viewport (KACROP must be {0,0,1,1}). Save the string as <work>/heads.json and run scripts/facecheck.py on the clips.
function G.heads(play,a,b)
 local P=require(SS[play]:Clone()) local _,_,all=P.load() b=math.min(b,P.NSHOT) local cam=workspace.CurrentCamera local res={}
 for n=a,b do local sh=all[n] if sh and sh.cast and #sh.cast>0 then P.frame(n,sh.d*0.5) local vs=cam.ViewportSize local cw=vs.Y*9/16 local cx0=(vs.X-cw)/2 local boxes={}
  for _,nm in ipairs(sh.cast) do local m=workspace.MyFilm.Cast:FindFirstChild(nm) local h=m and m:FindFirstChild("Head")
   if h and h.Position.Y>-500 then local x0,y0,x1,y1=1e9,1e9,-1e9,-1e9 local vis=false
    for _,sx in ipairs({-0.5,0.5}) do for _,sy in ipairs({-0.5,0.5}) do for _,sz in ipairs({-0.5,0.5}) do local p,on=cam:WorldToViewportPoint((h.CFrame*CFrame.new(h.Size.X*sx,h.Size.Y*sy,h.Size.Z*sz)).Position)
     if p.Z>0 then vis=true x0=math.min(x0,p.X) x1=math.max(x1,p.X) y0=math.min(y0,p.Y) y1=math.max(y1,p.Y) end end end end
    if vis then local fx0,fx1=(x0-cx0)/cw,(x1-cx0)/cw local fy0,fy1=y0/vs.Y,y1/vs.Y
     if fx1>0 and fx0<1 and fy1>0 and fy0<1 and (fx1-fx0)>0.04 then boxes[#boxes+1]=string.format("[%.3f,%.3f,%.3f,%.3f,%q]",math.max(fx0,0),math.max(fy0,0),math.min(fx1,1),math.min(fy1,1),nm) end end end end
  if #boxes>0 then res[#res+1]=string.format("%q:[%s]",tostring(n),table.concat(boxes,",")) end end task.wait() end
 return "{"..table.concat(res,",").."}"
end
-- 24.11.2026 autostop (SKILL "SZYBKOŚĆ" 5a): end-of-playback marker for rec_bg.ps1 (plugin setting "RecEnd" in the shared
-- settings.json, value "<StudioName>|<os.time>|<os.clock>"). Call it once after the end card of P.take / Storyboard.run.
function G.recEnd() local sn=SS:GetAttribute("StudioName") or "?"
 local ok=pcall(function() PluginManager():CreatePlugin():SetSetting("RecEnd",sn.."|"..os.time().."|"..os.clock()) end) return ok end
-- 26.11.2026 take_auto.py: start marker + arm-and-play in ONE MCP call (send it in the same message as the background
-- `python take_auto.py`). RecStart = "<StudioName>|<os.time>|<os.clock>". Ticker flips during `hold` so -frameidx captures
-- get frames; then fn() runs (P.take / Storyboard.run, which end with recEnd()). Result later in _G.ArmedDone/_G.ArmedErr.
function G.recStart() local sn=SS:GetAttribute("StudioName") or "?"
 local ok=pcall(function() PluginManager():CreatePlugin():SetSetting("RecStart",sn.."|"..os.time().."|"..os.clock()) end) return ok end
-- 27.11.2026 (tempo): queue mode (default). Studio does NOT start at once: it waits for plugin setting RecGo_<StudioName>
-- (written by take_auto.py after it got the recorder: queue behind the other film, claim rec.lock), up to opt.qmax s
-- (default 2700). Then RecStart + hold + fn as before. opt.queue=false = old behaviour (start now).
-- _G.ArmedState = "queued" / "running" / "timeout"; _G.TickStop=true cancels a queued arm.
function G.armed(fn,hold,opt) opt=opt or {} _G.ArmedDone=false _G.ArmedErr=nil _G.TickStop=false
 local sn=SS:GetAttribute("StudioName") or "?" local tArm=os.time()
 if opt.queue==false then G.recStart() _G.ArmedState="running" else _G.ArmedState="queued" end
 task.spawn(function()
  if opt.queue~=false then local pl=PluginManager():CreatePlugin() local tq=os.clock() local go=false
   while os.clock()-tq<(opt.qmax or 2700) do if _G.TickStop then break end
    local ts=tonumber(pl:GetSetting("RecGo_"..sn)) if ts and ts>=tArm-5 then go=true break end task.wait(0.5) end
   if not go then _G.ArmedState="timeout" _G.ArmedErr="no RecGo_"..sn.." (take_auto.py with STUDIO="..sn.." not running, cancelled or queue too long)" _G.ArmedDone=true return end
   G.recStart() _G.ArmedState="running" end
  local mf=workspace:FindFirstChild("MyFilm") local tk=mf and mf:FindFirstChild("Ticker")
  local t0=os.clock() local i=0 while os.clock()-t0<(hold or 12) do i+=1
   if tk then tk.Color=(i%2==0) and Color3.new(0,0,0) or Color3.new(1,1,1) end task.wait() end
  local ok,e=pcall(fn) _G.ArmedErr=(not ok) and tostring(e) or nil _G.ArmedDone=true end)
 return opt.queue==false and ("armed hold "..tostring(hold or 12)) or ("armed (queue: waits for RecGo_"..sn.." from take_auto) hold "..tostring(hold or 12)) end
-- 27.11.2026 G.bg: a long Studio job (Gates.run/shots, P.warm, selftest, tests) without blind waiting. In ONE message send
--   execute_luau: return require(game.ServerStorage.Gates:Clone()).bg("<tag>", function() return <job> end)
--   Bash run_in_background: python <skill>/scripts/wait_flag.py <tag> [--timeout 600]
-- fn runs in task.spawn under pcall; its result (tostring, <= 6000 chars) or the error is written to plugin setting
-- Done_<tag> = "<os.time>|ok|<text>" or "<os.time>|err|<text>" (also on error, so the waiter never hangs) and _G.BgDone[tag].
-- wait_flag.py prints the text when it appears -> no polling of _G, no sleep. Use a new tag per job (e.g. gt1, gt2).
function G.bg(tag,fn) _G.BgDone=_G.BgDone or {} _G.BgDone[tag]=nil
 pcall(function() PluginManager():CreatePlugin():SetSetting("Done_"..tag,nil) end)
 task.spawn(function() local ok,r=pcall(fn) local txt=tostring(r) if #txt>6000 then txt=txt:sub(1,5900).."\n...(cut at 6000; full flag list: G.full())" end txt=G.u8(txt)
  _G.BgDone[tag]=(ok and "ok" or "err").."|"..txt
  pcall(function() PluginManager():CreatePlugin():SetSetting("Done_"..tag,os.time().."|"..(ok and "ok" or "err").."|"..txt) end) end)
 return "bg "..tag.." started" end
-- 27.11.2026 G.shotsrc(play, n): everything needed to find a shot's code in ONE read (instead of grep -> read -> grep helper):
-- shot fields (ln, d, L, loc, cast, slip...), the source lines of its add({...}) block (from debug.info of its functions)
-- and the first line of every helper it calls (put, A.prop, X.label, at, walk...) found in ServerStorage modules.
-- Read-only. opt.max = output limit in chars (default 3500).
function G.shotsrc(play,n,opt) opt=opt or {} local MAX=opt.max or 3500
 local P=require(SS[play]:Clone()) local F,X,all=P.load() local sh=all[n] if not sh then return "no shot "..n end
 local o={} local f={} for k,v in pairs(sh) do if type(v)~="function" and type(v)~="table" then f[#f+1]=k.."="..tostring(v) elseif type(v)=="table" and #v>0 and type(v[1])~="table" then local s={} for _,x in ipairs(v) do s[#s+1]=tostring(x) end f[#f+1]=k.."={"..table.concat(s,",").."}" elseif type(v)=="table" and next(v) and #v==0 then local s={} for a,b in pairs(v) do s[#s+1]=tostring(a).."="..tostring(b) end f[#f+1]=k.."{"..table.concat(s,",").."}" end end
 table.sort(f) o[#o+1]="shot "..n.." | "..table.concat(f," ")
 -- module = where pose/post/set/finish are written (cam is often a closure made by a helper such as A.lin in another module)
 local mod,lo,hi=nil,math.huge,0
 for _,k in ipairs({"pose","post","set","finish","shadows","place"}) do local v=sh[k] if type(v)=="function" and not mod then local src=debug.info(v,"s") if src then mod=src:match("([^%.]+)$") end end end
 for _,v in pairs(sh) do if type(v)=="function" then local src,ln=debug.info(v,"sl") if src and ln and ln>0 then mod=mod or src:match("([^%.]+)$") if src:match("([^%.]+)$")==mod then lo=math.min(lo,ln) hi=math.max(hi,ln) end end end end
 local lines={} local m=mod and SS:FindFirstChild(mod)
 if m and m:IsA("LuaSourceContainer") then local L={} for l in (m.Source.."\n"):gmatch("(.-)\n") do L[#L+1]=l end
  local a=lo while a>1 and lo-a<4 and not L[a]:find("add%(") do a-=1 end if a>1 and L[a-1]:find("^%s*%-%-") then a-=1 end
  for i=a,math.min(#L,hi+2) do if i>a and i>hi and (L[i]:find("^%s*add%(") or L[i]:find("^%s*%-%-")) then break end lines[#lines+1]=L[i] o[#o+1]=mod..":"..i..": "..L[i]:sub(1,320) end
 else o[#o+1]="(source module not found: "..tostring(mod)..")" end
 local SKIP={V=1,CF=1,C=1,R=1,ipairs=1,pairs=1,tostring=1,tonumber=1,type=1,print=1,require=1,add=1,["math.sin"]=1,["math.cos"]=1,["math.clamp"]=1,["math.rad"]=1,["math.max"]=1,["math.min"]=1,["math.abs"]=1,["math.floor"]=1,["math.random"]=1,["Vector3.new"]=1,["CFrame.new"]=1,["Color3.fromRGB"]=1,["CFrame.Angles"]=1,["CFrame.lookAt"]=1,["Instance.new"]=1,["table.insert"]=1,["string.format"]=1,["X.get"]=1,["F.arm"]=1,["F.head"]=1}
 local ids={} local seen={} for _,l in ipairs(lines) do for id in l:gmatch("([%a_][%w_%.]*)%(") do if not SKIP[id] and not seen[id] and not id:find("^function") then seen[id]=true ids[#ids+1]=id end end end
 -- search order: the shot's module, the modules it requires (SS.Name / SS:FindFirstChild("Name")), then the rest; old_*/ *_bak* last
 local mods={} local inl={} local function addm(c) if c and c:IsA("ModuleScript") and not inl[c] then inl[c]=true mods[#mods+1]=c end end
 if m then addm(m) for dn in m.Source:gmatch("SS%.([%w_]+)") do addm(SS:FindFirstChild(dn)) end for dn in m.Source:gmatch("ServerStorage%.([%w_]+)") do addm(SS:FindFirstChild(dn)) end end
 for _,nm in ipairs({"FilmHead","FilmShotA","FilmShotG","FilmScene","FilmPlay"}) do addm(SS:FindFirstChild(nm)) end -- shared film library before other films' modules
 for _,c in ipairs(SS:GetChildren()) do if not (c.Name:find("^old_") or c.Name:find("_bak")) then addm(c) end end
 for _,c in ipairs(SS:GetChildren()) do addm(c) end
 local srcs={} local nh=0 for _,id in ipairs(ids) do if nh>=25 then break end local esc=id:gsub("%.","%%.")
  local pats={"function%s+"..esc.."%s*%("} if not id:find("%.") then pats[2]="local%s+"..esc.."%s*=%s*function" end
  local found=nil
  for _,c in ipairs(mods) do local s=srcs[c] or c.Source srcs[c]=s
   for _,pt in ipairs(pats) do local p=s:find(pt) if p then local ls=p while ls>1 and s:sub(ls-1,ls-1)~="\n" do ls-=1 end local le=s:find("\n",p,true) or #s+1
     local _,nl=s:sub(1,ls):gsub("\n","") found=c.Name..":"..(nl+1)..": "..s:sub(ls,le-1):gsub("^%s+",""):sub(1,170) break end end
   if found then break end end
  if found then nh+=1 o[#o+1]="  "..id.." -> "..found end end
 local s=table.concat(o,"\n") if #s>MAX then s=s:sub(1,MAX).."\n...(cut, opt.max)" end return s end
local NOACCEPT={flat=true,bareboard=true,void=true,needprop=true,fidelity=true,seats=true,seatface=true,prophead=true,headin=true,fgblock=true,static=true,winframe=true}
function G.acceptClear(play) SS:SetAttribute("GatesOK_"..play,nil) return "cleared" end
-- 26.11.2026: czy ktoras z czesci wymienionych w linii flagi (sciezki Workspace.MyFilm...) wpada w kadr 9:16 jakiegos ujecia (3 probki)
function G.partsInFrame(P,F,X,all,a,b,line)
 -- paths: "Workspace.MyFilm.A.B.C" or relative "A.B.C" (zfight lines); repeated names (Part) -> every match is tested
 local parts={} local MF=workspace.MyFilm
 local function walk(objs,segs,i) if i>#segs then for _,o in ipairs(objs) do if o:IsA("BasePart") then parts[#parts+1]=o end end return end
  local nxt={} for _,o in ipairs(objs) do for _,c in ipairs(o:GetChildren()) do if c.Name==segs[i] then nxt[#nxt+1]=c end end end
  if #nxt>0 and #parts<400 then walk(nxt,segs,i+1) end end
 for tok in line:gmatch("[%w_%-]+%.[%w_%.%-]+") do local segs={} for seg in tok:gmatch("[^%.]+") do segs[#segs+1]=seg end
  if segs[1]=="Workspace" then table.remove(segs,1) end if segs[1]=="MyFilm" then table.remove(segs,1) end
  if #segs>=2 then walk({MF},segs,1) end end
 if #parts==0 then return nil end
 for n=a,b do local sh=all[n] if sh then pcall(P.prep,F,X,sh) for _,u in ipairs({0.05,0.5,0.95}) do pcall(P.apply,F,X,sh,sh.d*u)
   local cam=workspace.CurrentCamera local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
   for _,p in ipairs(parts) do if p:IsDescendantOf(workspace) then local v=cam:WorldToViewportPoint(p.Position) if v.Z>0 and v.X>=x0 and v.X<=x0+cw and v.Y>=0 and v.Y<=vs.Y then return n end end end end end end
 return nil end
function G._run(play,a,b,opt)
 opt=opt or {} local skip=opt.skip or {} local out={} local cnt={} local nfail=0
 -- MUST 2 (25.11.2026): blanket opt.accept=true is refused; accept only named flags, each with a reason:
 -- opt.accept={["<fragment of the flag line>"]="<reason, >= 8 chars>"}; reasons stored with the flag (GatesOK_<play>, key<TAB>reason)
 if opt.accept==true then return "ACCEPT REFUSED: opt.accept=true (hurtem) zakazane - podaj opt.accept={['fragment flagi']='powod'} (MUST 2)" end
 -- 24.11.2026 (speed): accepted-failure list. opt.accept=true stores every current failure as accepted for this play
 -- (ServerStorage attribute GatesOK_<play>); later runs print ONLY failures that are not on that list (+ "known N").
 -- Key = gate + message with decimals/times removed, so the same flag at another sample time still matches.
 -- SKIPPED gates are never accepted. opt.all=true prints everything (ignores the list). G.acceptClear(play) removes it.
 local base={} local known=0 local keys={} local allf={}
 -- 28.11.2026 (speed, "Sedzia": 684 flags, most systemic): pose of a character decides which contact gates apply.
 --   carried = attribute Carried=true or the root within 1.6 studs of another character's hand (baby in arms)
 --   lying   = UpperTorso up-axis Y < 0.5 (lying, crawling) | seated = attribute Seated, _G.SEATLOG entry or thighs bent vs the torso
 local SEATW={"krzes","chair","fotel","lawk","bench","sofa","couch","seat","siedzis","stolek","stool","kanap","lozk","lozecz","bed","crib","materac","mattress","hustaw","swing","tron","throne"}
 local function seatLike(x) x=string.lower(x or "") for _,w in ipairs(SEATW) do if x:find(w,1,true) then return true end end return false end
 local function legsBent(m) local ul=m:FindFirstChild("LeftUpperLeg") or m:FindFirstChild("RightUpperLeg") local ut=m:FindFirstChild("UpperTorso") or m:FindFirstChild("HumanoidRootPart") return ul and ut and math.abs(ul.CFrame.UpVector:Dot(ut.CFrame.UpVector))<0.6 end
 local function poseOf(m) if m:GetAttribute("Carried") then return "carried" end local hr=m:FindFirstChild("HumanoidRootPart") local cast=workspace.MyFilm:FindFirstChild("Cast")
  if hr and cast then for _,o in ipairs(cast:GetChildren()) do if o~=m and o:IsA("Model") then for _,hn in ipairs({"LeftHand","RightHand"}) do local h=o:FindFirstChild(hn) if h and h.Position.Y>-500 and (h.Position-hr.Position).Magnitude<1.6 then return "carried" end end end end end
  local ut=m:FindFirstChild("UpperTorso") if ut and ut.CFrame.UpVector.Y<0.5 then return "lying" end
  if m:GetAttribute("Seated") or (_G.SEATLOG and _G.SEATLOG[m.Name]) or legsBent(m) then return "seated" end return "stand" end
 local function bottomOf(p) local c=p.CFrame return p.Position.Y-(math.abs(c.RightVector.Y)*p.Size.X+math.abs(c.UpVector.Y)*p.Size.Y+math.abs(c.LookVector.Y)*p.Size.Z)/2 end
 local poseIn={} -- poseIn[n][name]=pose (non-stand poses seen in the shots pass)
 local pfLines={} -- preflight lines, emitted after the shots pass (furn on a seat by a seated character is dropped)
 local baseWhy={}
 if not opt.all and not opt.accept then local raw=SS:GetAttribute("GatesOK_"..play) if raw then for k in raw:gmatch("[^\n]+") do local kk=(k:match("^(.-)\t") or k) base[kk]=true baseWhy[kk]=k:match("\t(.*)$") end end end
 -- 26.11.2026 ("Banki"): an "out of frame" reason for a floor/zfight flag is re-checked on every run (G._ctx is set after P.load)
 local function outWhy(w) w=(w or ""):lower() return w:find("poza kadr") or w:find("out of frame") or w:find("offscreen") or w:find("nie widac") or w:find("niewidoczn") end
 local recheck={}
 local function key(g,msg) return (g.." | "..msg):gsub("t=%-?%d+%.?%d*",""):gsub("%-?%d+%.%d+","#"):gsub("%s+"," ") end
 local function fail(g,msg) local k=key(g,msg)
  if base[k] and (g=="floor" or g=="zfight") and outWhy(baseWhy[k]) and G._ctx then local c=G._ctx
   if recheck[k]==nil then recheck[k]=G.partsInFrame(c[1],c[2],c[3],c[4],c[5],c[6],g.." | "..msg) or false end
   if recheck[k] then base[k]=nil msg=msg.."  [akceptacja '"..tostring(baseWhy[k]).."' NIEWAZNA: czesc w kadrze ujecia "..recheck[k].."]" end end
  if base[k] and not g:find("SKIPPED") and not NOACCEPT[g] then -- 02.12.2026 ("Zyrafa"): lista rozszerzona o bramki jakosci (NOACCEPT) -- 28.11.2026 ("Sedzia"): bareboard i void tez nie do zaakceptowania
   known+=1 return end keys[#keys+1]=k
  nfail+=1 cnt[g]=(cnt[g] or 0)+1 allf[#allf+1]=g.." | "..msg if #out<(opt.max or 150) then out[#out+1]=g.." | "..msg end end
 -- 25.11.2026 (speed, "Dlaczego": 18 Gates runs, one waited 10 min, nobody knew which gate was slow): every try() is timed;
 -- the result ends with "TIMES: gate s, ..." (+ the 5 slowest shots). ZFight results are cached per model in _G.GatesZF by a geometry
 -- signature (part count + positions/sizes/rotation/transparency): an unchanged set is not rescanned (cached flags are replayed). opt.fresh=true rescans.
 local tms={} local t0run=os.clock() G._shT={} G._prevN=nil G._upOnce={}
 local function try(g,fn) local c0=os.clock() local ok,e=pcall(fn) tms[g]=(tms[g] or 0)+os.clock()-c0 if not ok then fail("SKIPPED "..g,tostring(e):sub(1,160)) end end
 -- MUST 1 (25.11.2026): opt.skip only with a reason in opt.skipWhy (>= 8 chars); a skip without a reason is a failure,
 -- every skip is written to GatesLast.skips (film_guard shows it, checklist must list it)
 local warns={} -- 0by: WARN-mode gates (do not block)
 local skips={} for g,v in pairs(skip) do if v then local why=(opt.skipWhy or {})[g] if type(why)=="string" and #why>=8 then skips[#skips+1]=g..": "..why
  else skips[#skips+1]=g..": BEZ POWODU" fail("SKIPPED opt.skip",g.." skipped without a reason (opt.skipWhy={"..g.."='powod'}) - MUST 1") end end end
 local P=require(SS[play]:Clone()) local F,X,all=P.load() b=math.min(b,P.NSHOT) G._ctx={P,F,X,all,a,b}
 local fp0=nil pcall(function() fp0={G.fpAll(play,all,a,b)} end) -- (d) fingerprints before any prep
 if not skip.quality then try("quality",function() local q=G.quality() if q:find("WAS") then fail("quality",q.." (recapture anything recorded before)") end end) end
 local setParts=nil
 local function overlapSets() if not setParts then setParts=OverlapParams.new() setParts.FilterType=Enum.RaycastFilterType.Include setParts.FilterDescendantsInstances=opt.sets or {} end return setParts end
 local function modelCF(m) local r=m:GetAttribute("RootCF") return r or m:GetPivot() end
 local function tracked() local list={} for _,m in ipairs(workspace.MyFilm:GetDescendants()) do if m:IsA("Model") and not m:IsDescendantOf(workspace.MyFilm.Cast) and (m:GetAttribute("Front") or m:GetAttribute("Creature") or m:GetAttribute("UpL") or m.Parent==workspace.MyFilm:FindFirstChild("FX")) then
   local inC=false local q=m.Parent while q and q~=workspace.MyFilm do if q:IsA("Model") and q:GetAttribute("Creature") then inC=true break end q=q.Parent end
   if not inC and modelCF(m).Position.Y>-500 then list[#list+1]=m end end end return list end
 -- static facing props (goals, stops, stalls): checked once
 if not skip.heading then try("facestatic",function() for _,m in ipairs(workspace.MyFilm:GetDescendants()) do if m:IsA("Model") and m:GetAttribute("Front") and m:GetAttribute("FaceTarget") then
   local f=modelCF(m):VectorToWorldSpace(m:GetAttribute("Front")) local d=m:GetAttribute("FaceTarget")-modelCF(m).Position f=V(f.X,0,f.Z).Unit d=V(d.X,0,d.Z).Unit
   if f:Dot(d)<0.9 then fail("heading",string.format("static | %s faces away from its FaceTarget (dot %.2f)",m:GetFullName():sub(17),f:Dot(d))) end end end end) end
 if not skip.preflight then try("preflight",function() local r=require(SS.Preflight:Clone()).run(play,a,b,{sets=opt.sets,sitOK=opt.sitOK})
  if not tostring(r):find("PREFLIGHT OK") then for l in tostring(r):gmatch("[^\n]+") do if not l:find("^PREFLIGHT") then pfLines[#pfLines+1]=l end end end end) end
 if not skip.floor then try("floor",function() local R=require(SS.FloorCheck:Clone()) if P.frame then P.frame(a,0) end
  for _,bt in ipairs({false,true}) do local r=R.run(0.06,4,nil,bt) if type(r)=="table" then for _,l in ipairs(r) do fail("floor",tostring(l)) end elseif type(r)=="string" and not r:find("^0") and r~="" then fail("floor",r) end end end) end
 _G.GatesZF=_G.GatesZF or {} local zfHit=0
 -- 26.11.2026 ("Banki" 0:00: dach stoiska migotal, bo opt.models bylo puste i ZFight nie ruszyl): bez opt.models bramka sama bierze
 -- kazdy model-dziecko zestawow (opt.sets, a bez nich workspace.MyFilm bez Cast/FX/Code/Card); 0 przeskanowanych modeli = SKIPPED zfight.
 local zmodels=opt.models
 if not zmodels or #zmodels==0 then zmodels={} local roots=opt.sets
  if not roots or #roots==0 then roots={} for _,c in ipairs(workspace.MyFilm:GetChildren()) do if c:IsA("Model") and not ({Cast=1,FX=1,Code=1,Card=1})[c.Name] then roots[#roots+1]=c end end end
  for _,r in ipairs(roots) do if typeof(r)=="Instance" and r:IsDescendantOf(workspace) then local any=false
   for _,c in ipairs(r:GetChildren()) do if c:IsA("Model") then zmodels[#zmodels+1]=c any=true end end
   if not any then zmodels[#zmodels+1]=r end end end end
 if not skip.zfight and #zmodels==0 then fail("SKIPPED zfight","no models scanned (opt.models empty and no set in workspace)") end
 for _,m in ipairs(skip.zfight and {} or zmodels) do try("zfight",function()
  local nP,s1,s2=0,0,0 for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then nP+=1 local q=p.Position local z=p.Size s1+=q.X*1.31+q.Y*1.73+q.Z*2.11+p.Transparency*7 s2+=z.X*3.1+z.Y*5.3+z.Z*7.7+p.CFrame.LookVector.X*0.37+p.CFrame.UpVector.Z*0.53 end end
  local sig=string.format("%d|%.3f|%.3f",nP,s1,s2) local ce=_G.GatesZF[m:GetFullName()]
  if ce and ce.sig==sig and not opt.fresh then zfHit+=1 for _,msg in ipairs(ce.res) do fail("zfight",msg) end return end
  local res={} local saved={} for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then saved[p]=p.CanQuery p.CanQuery=true end end
  local ok,r=pcall(require(SS.ZFight:Clone()).scan,m,0.045) for p,v in pairs(saved) do p.CanQuery=v end if not ok then error(r) end
  if type(r)=="table" then for _,l in ipairs(r) do local txt=tostring(l) if type(l)=="table" and typeof(l[1])=="Instance" and typeof(l[2])=="Instance" and G.zokOf(l[1]) and G.zokOf(l[1])==G.zokOf(l[2]) then continue end if type(l)=="table" and typeof(l[1])=="Instance" and typeof(l[2])=="Instance" then txt=l[1]:GetFullName():gsub("^Workspace%.MyFilm%.","").." | "..l[2]:GetFullName():gsub("^Workspace%.MyFilm%.","") end res[#res+1]=m.Name..": "..txt end elseif tonumber(r) and tonumber(r)>0 then res[#res+1]=m.Name.." count "..r elseif type(r)=="string" and not r:find("^0") then res[#res+1]=m.Name..": "..r:sub(1,200) end
  for _,msg in ipairs(res) do fail("zfight",msg) end _G.GatesZF[m:GetFullName()]={sig=sig,res=res} end) end
 -- 0bz.1-3 (26.11.2026 "Sny": 0:26 window frame flush with the wall end flickered; 198 meshes in Performance/Automatic fidelity looked
 -- low-poly; signs/maps showed a blank white back). Set-level gates over the scanned set models (zmodels, only sets in workspace - 0bq.3).
 -- winframe: a zfight pair with a window/door part (Rama*/Okno*/Szyb*/Parapet*/Jamb*/Drzwi*/Prog*) -> its own gate, NEVER accepted
 --   (fail bypasses the GatesOK list). Fix: G.fixFrames(model) grows only the window/door parts through the shared face (ZGrow, skipFn).
 -- fidelity: MeshPart in a set with RenderFidelity ~= Precise (one line per model). Fix: G.fixFidelity() sets every set MeshPart to Precise.
 -- textwall: an enabled SurfaceGui on a thin part (min size < 0.35) whose drawn face looks into a wall/board within 0.6 while the
 --   other face is free -> text faces the wall, the camera sees a blank back. Fix: flip Face, or clone the gui onto the other face
 --   for signs seen from both sides (attr TwoSided=true on the part = must have a gui on both faces).
 local FRAMEPAT={"^Rama","^Okno","^Szyb","^Parapet","^Jamb","^Drzwi","^Prog","^Firan"}
 local function isFrame(nm) for _,pt in ipairs(FRAMEPAT) do if nm:find(pt) then return true end end return false end
 if not skip.winframe then try("winframe",function() for _,m in ipairs(zmodels) do local ce=_G.GatesZF and _G.GatesZF[m:GetFullName()]
   for _,msg in ipairs(ce and ce.res or {}) do local a1,b1=msg:match("([^%s|%.]+)%s*|%s*[^|]-([^%s|%.]+)%s*$")
     local la=msg:match("%.([%w_%-]+)%s*|") local lb=msg:match("%.([%w_%-]+)%s*$")
     if (la and isFrame(la)) or (lb and isFrame(lb)) then fail("winframe",msg.."  -> G.fixFrames(workspace.MyFilm."..m.Name..")") end end end end) end
 if not skip.fidelity then try("fidelity",function() for _,m in ipairs(zmodels) do local nb=0 for _,p in ipairs(m:GetDescendants()) do
   if p:IsA("MeshPart") and p.RenderFidelity~=Enum.RenderFidelity.Precise and p.Transparency<1 then nb+=1 end end
   if nb>0 then fail("fidelity",m:GetFullName():gsub("^Workspace%.MyFilm%.","").." | "..nb.." MeshParts not Precise -> G.fixFidelity()") end end end) end
 if not skip.textwall then try("textwall",function() local opp={Front="Back",Back="Front",Left="Right",Right="Left",Top="Bottom",Bottom="Top"}
   for _,m in ipairs(zmodels) do local saved={} for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then saved[p]=p.CanQuery p.CanQuery=true end end
    for _,g in ipairs(m:GetDescendants()) do if g:IsA("SurfaceGui") and g.Enabled then local p=g.Adornee or g.Parent
     if p:IsA("BasePart") and p.Transparency<1 and math.min(p.Size.X,p.Size.Y,p.Size.Z)<0.35 then
      local n=p.CFrame:VectorToWorldSpace(Vector3.FromNormalId(g.Face)) local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Include rp.FilterDescendantsInstances={m}
      local function hitAt(dir) for _,off in ipairs({V(0,0,0)}) do local h=workspace:Raycast(p.Position+off,dir*0.6,rp) local q=h and h.Instance if q and q~=p and math.min(q.Size.X,q.Size.Y,q.Size.Z)>=0.35 and not q:FindFirstChildOfClass('SurfaceGui') then return q end end end -- only walls/boards count: stacked sheets/maps covering each other are not a blank back
      local front=hitAt(n) local back=hitAt(-n)
      local hasOther=false for _,g2 in ipairs(p:GetChildren()) do if g2:IsA("SurfaceGui") and g2.Enabled and g2.Face.Name==opp[g.Face.Name] then hasOther=true end end
      if front and not back and not hasOther then fail("textwall",p:GetFullName():gsub("^Workspace%.MyFilm%.","").." | gui on "..g.Face.Name.." faces "..front.Name.." (blank side visible) -> Face="..opp[g.Face.Name])
      elseif p:GetAttribute("TwoSided") and not hasOther then fail("textwall",p:GetFullName():gsub("^Workspace%.MyFilm%.","").." | TwoSided but no gui on "..opp[g.Face.Name]) end end end end
    for p,v in pairs(saved) do p.CanQuery=v end end end) end
 -- 0br.2b: every location set exists exactly once (workspace.MyFilm + <XX>ParkSets): a duplicated set kept a second copy of moved props under the actors
 if not skip.dupsets then try("dupsets",function() local cnt={} for _,c in ipairs(workspace.MyFilm:GetChildren()) do if c:IsA("Model") then cnt[c.Name]=(cnt[c.Name] or 0)+1 end end
  for _,f in ipairs(SS:GetChildren()) do if f:IsA("Folder") and f.Name:match("ParkSets$") then for _,c in ipairs(f:GetChildren()) do cnt[c.Name]=(cnt[c.Name] or 0)+1 end end end
  for k,v in pairs(cnt) do if v>1 then fail("dupsets",k.." exists "..v.." times (MyFilm + ParkSets)") end end end) end
 -- 0br.4 (22.11.2026 "Trzy sekundy" 0:49: sunglasses sank into the face): every Face accessory (glasses, mask, moustache) of every cast model:
 -- the front of its handle stands >= 0.08 in front of the head's front face
 if not skip.faceacc then try("faceacc",function() for _,m in ipairs(workspace.MyFilm.Cast:GetChildren()) do local hd=m:FindFirstChild("Head") if hd then for _,a in ipairs(m:GetChildren()) do
  if a:IsA("Accessory") and a.AccessoryType==Enum.AccessoryType.Face then local h=a:FindFirstChild("Handle") if h then local rel=hd.CFrame:PointToObjectSpace(h.Position) local front=rel.Z-h.Size.Z/2 local hf=-hd.Size.Z/2
   if front>hf-0.08 then fail("faceacc",string.format("%s.%s front %.2f is not in front of the face (%.2f)",m.Name,a.Name,front,hf-0.08)) end end end end end end end) end
 -- 0bq.2: no bare text plate as a story sign: a part named like a sign that carries text (CG gui) must sit inside a Board.board model
 if not skip.bareboard then try("bareboard",function() local KW={"tablic","szyld","tabliczk","baner","plakat","lista","kartka","napis"}
  for _,g in ipairs(workspace.MyFilm:GetDescendants()) do if g:IsA("SurfaceGui") and g.Name=="CG" and g.Parent and g.Parent:IsA("BasePart") then local nm=string.lower(g.Parent.Name..(g.Parent.Parent and g.Parent.Parent.Name or ""))
   local hit=false for _,k in ipairs(KW) do if nm:find(k,1,true) then hit=true end end
   local mdl=g.Parent:FindFirstAncestorWhichIsA("Model") local ok=false while mdl do if mdl:GetAttribute("Board") then ok=true break end mdl=mdl.Parent and mdl.Parent:FindFirstAncestorWhichIsA("Model") end
   if hit and not ok and not g.Parent:GetAttribute("BoardOK") then fail("bareboard",g.Parent:GetFullName():sub(17).." is a bare text plate (use Board.board)") end end end end) end
 -- 0bq.1: every story animal / generated creature model carries Creature=true so the creature gate sees it
 if not skip.creatureattr then try("creatureattr",function() for _,m in ipairs(workspace.MyFilm:GetDescendants()) do if m:IsA("Model") and (m:GetAttribute("Dog") or m:GetAttribute("Animal") or m:GetAttribute("Hero")) and not m:GetAttribute("Creature") then fail("creatureattr",m:GetFullName():sub(17).." has no Creature=true") end end end) end
 -- per shot: camera jump (0ag.2), facing (0af.2/0ak.2), need visibility (0ah.6a), headin + fgblock (0av)
 -- 0bb.1 (20.11.2026 "Berek"): a line with a look/lean/tap verb needs a `facing` field. Line texts from ServerStorage.<XX>LINES (return {"line1",...}).
 local LINES=nil do local nm=opt.linesMod or (play:gsub("^Play","").."LINES") local LM=SS:FindFirstChild(nm) if LM then LINES=require(LM:Clone()) elseif not skip.facingmissing then fail("SKIPPED facingmissing","no ServerStorage."..nm.." (return {lines})") end end
 local VERBS={"patrz","obejrza","spojrza","pochyl","kucn","poda","klepn","zagl","przytul"}
 if not skip.shots then try("shots",function()
  local axisPrev=nil -- 0bw.2
  for n=a,b do local sh=all[n] do local cS=os.clock() if G._prevN then G._shT[G._prevN]=cS-G._prevC end G._prevN,G._prevC=n,cS end if sh and sh.d>0 then
   if LINES and sh.ln and LINES[sh.ln] and not sh.facing and not sh.insert then local low=string.lower(LINES[sh.ln]) for _,v in ipairs(VERBS) do if low:find(v,1,true) then fail("facing",string.format("%d | facing missing (line %d: %s)",n,sh.ln,v)) break end end end
   -- 0bq.5 needprop: the line names a small prop (opt.propWords, default below) -> shot field needObj={"PartOrModelName",...} must exist and each
   -- object is a MeshPart / FileMesh, a model with >= 8 parts, or carries text/decal. Waive: sh.propOK=true.
   if not skip.needprop and LINES and sh.ln and LINES[sh.ln] and not sh.propOK then local low=string.lower(LINES[sh.ln]) local word=nil
    for _,w in ipairs(opt.propWords or {"gumk","książk","ksiazk","encyklop","kartk","zeszyt","telefon","długopis","dlugopis","kalkulator"}) do if low:find(w,1,true) then word=w break end end
    if word then if not sh.needObj then fail("needprop",string.format("%d | line %d names '%s' but the shot has no needObj",n,sh.ln,word)) else
     for _,on in ipairs(sh.needObj) do local o=workspace.MyFilm:FindFirstChild(on,true) local ok=false
      if o then local cnt=0 for _,q in ipairs(o:IsA("Model") and o:GetDescendants() or {o}) do if q:IsA("BasePart") then cnt+=1
        if q:IsA("MeshPart") or (q:FindFirstChildWhichIsA("SpecialMesh") and q:FindFirstChildWhichIsA("SpecialMesh").MeshType==Enum.MeshType.FileMesh) then ok=true end
        for _,c in ipairs(q:GetChildren()) do if c:IsA("SurfaceGui") or c:IsA("Decal") or c:IsA("Texture") then ok=true end end end end
       if cnt>=8 then ok=true end end
      if not o then fail("needprop",string.format("%d | needObj %s missing",n,on)) elseif not ok then fail("needprop",string.format("%d | %s ('%s' in the line) is a bare part - mesh / >=8 parts / text",n,on,word)) end end end end end
   local once={} local function fail1(g,key,msg) if not once[g..key] then once[g..key]=true fail(g,msg) end end
   _G.SEATLOG={} P.prep(F,X,sh) local cams={} local trk={} local hrp={} poseIn[n]=poseIn[n] or {}
   for i=0,9 do local t=sh.d*i/9 P.apply(F,X,sh,t) local c=P.LASTCAM cams[#cams+1]={c[1],(c[2]-c[1]).Unit,t}
    -- 0bx (24.11.2026 "Zamki"): authored look direction + FX snapshot for camwobble / fxjump
    do local ok2,ap,al=pcall(sh.cam,F,t,X,sh) if ok2 and ap and al and (al-ap).Magnitude>0.01 then cams[#cams][4]=(al-ap).Unit end
     local fxr=workspace.MyFilm:FindFirstChild("FX") local snap={} if fxr then for _,m in ipairs(fxr:GetChildren()) do if m:IsA("Model") then local pv=m:GetPivot() if pv.Position.Y>-500 then snap[m.Name]=pv end elseif m:IsA("BasePart") and m.Position.Y>-500 and m.Transparency<1 then snap[m.Name]=m.CFrame end end end cams[#cams][5]=snap end
    -- 0bk: record movers, runners, creatures, held props
    for _,m in ipairs(tracked()) do trk[m]=trk[m] or {} trk[m][#trk[m]+1]=modelCF(m)
     if not skip.creature and m:GetAttribute("Creature") and opt.sets then for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and p.Transparency<1 and p.Position.Y>-500 then local h=workspace:GetPartsInPart(p,overlapSets()) if #h>0 then fail("creature",string.format("%d | %s.%s inside %s t=%.2f",n,m.Name,p.Parent.Name,h[1]:GetFullName():sub(17,70),t)) break end end end end
     if not skip.holdup and m:GetAttribute("UpL") then local u=modelCF(m):VectorToWorldSpace(m:GetAttribute("UpL")).Unit local mn=m:GetAttribute("UpMin") or 0.9 if u.Y<mn then fail("holdup",string.format("%d | %s up-axis dot %.2f < %.2f t=%.2f",n,m.Name,u.Y,mn,t)) end end end
    for _,nm in ipairs(sh.cast or {}) do local m=X.get(F,nm) if m and m:GetPivot().Y>-800 then hrp[nm]=hrp[nm] or {} hrp[nm][#hrp[nm]+1]={m.HumanoidRootPart.Position,m:GetAttribute("Anim"),m:GetAttribute("AnimSpd") or 0,m:GetScale(),t} end end
    -- 0bq.4 (22.11.2026 "Okruszek": the hero dog lay sideways, face not visible, covering the house): a model with attribute Hero=true
    -- (story animal / creature) that is in the 9:16 crop must show its face: head part (attr HeadPart, default "head") inside the crop and
    -- the creature's front (RootCF LookVector, or pivot) turned to the camera (dot >= 0.3). Shot field animalOK=true or insert=true skips it.
    if not skip.animalface and (i==0 or i==5 or i==9) and not sh.animalOK and not sh.insert then local cam=workspace.CurrentCamera local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
     for _,m in ipairs(workspace.MyFilm:GetDescendants()) do if m:IsA("Model") and m:GetAttribute("Hero") then local hd=m:FindFirstChild(m:GetAttribute("HeadPart") or "head",true)
      if hd and hd:IsA("BasePart") and hd.Position.Y>-500 then local rc=m:GetAttribute("RootCF") or m:GetPivot() local v,on=cam:WorldToViewportPoint(hd.Position)
       local inCrop=on and v.X>x0 and v.X<x0+cw and v.Y>0 and v.Y<vs.Y
       local body=false for _,q in ipairs(m:GetDescendants()) do if q:IsA("BasePart") and q.Position.Y>-500 then local w,o2=cam:WorldToViewportPoint(q.Position) if o2 and w.X>x0 and w.X<x0+cw and w.Y>0 and w.Y<vs.Y then body=true break end end end
       if body then local d=rc.LookVector:Dot((cam.CFrame.Position-hd.Position).Unit)
        if not inCrop then fail("animalface",string.format("%d | %s in crop but its head is not t=%.2f",n,m.Name,t))
        elseif d<0.3 then fail("animalface",string.format("%d | %s face turned away (dot %.2f) t=%.2f",n,m.Name,d,t)) end end end end end end
    -- 0bm.2 (21.11.2026 "Ostatni kawalek": Aleks hovered above the table): the lowest foot of every cast member is 0..0.25 above the surface under it
    -- (shot field airOK={Name=true} for planned jumps, falls, flights)
    -- 28.11.2026: pose-aware. stand = lowest foot (as before, > 0.25); seated = hips/thighs on the surface under them (> 0.5);
    -- lying/crawling = lowest body part (> 0.5); carried (in arms) = not checked. Non-stand poses go to poseIn (preflight furn, crowdin).
    if (i==0 or i==5 or i==9) then local cf0=workspace.MyFilm:FindFirstChild("Cast") if cf0 then for _,cm in ipairs(cf0:GetChildren()) do if cm:IsA("Model") and cm:GetPivot().Y>-800 then local ps=poseOf(cm) if ps~="stand" then poseIn[n][cm.Name]=ps end end end end end
    if not skip.float and (i==0 or i==5 or i==9) then for _,nm in ipairs(sh.cast or {}) do if not (sh.airOK and sh.airOK[nm]) then local m=X.get(F,nm)
     if m and m:GetPivot().Y>-800 then local ps=poseOf(m)
      local names=ps=="seated" and {"LowerTorso","LeftUpperLeg","RightUpperLeg"} or ps=="lying" and {"UpperTorso","LowerTorso","Head","LeftUpperLeg","RightUpperLeg","LeftLowerLeg","RightLowerLeg","LeftFoot","RightFoot","LeftHand","RightHand","LeftLowerArm","RightLowerArm"} or ps=="stand" and {"LeftFoot","RightFoot"} or {}
      local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude local ex={workspace.MyFilm:FindFirstChild("Cast")} local fx=workspace.MyFilm:FindFirstChild("FX") if fx and ps=="stand" then ex[#ex+1]=fx end
      -- 27.11.2026 ("Bałwany" 1:09): the ray stood on the carried radiator (folder Rekw) and the lifted character passed. Held / pooled props
      -- (folders Rekw/Props/Pool, models with attribute Held or Carried) are never "the floor" for a standing character.
      if ps=="stand" then for _,fnm in ipairs({"Rekw","Props","Pool"}) do local f2=workspace.MyFilm:FindFirstChild(fnm) if f2 then ex[#ex+1]=f2 end end
       for _,d in ipairs(workspace.MyFilm:GetDescendants()) do if d:IsA("Model") and (d:GetAttribute("Held") or d:GetAttribute("Carried")) and d.Parent and d.Parent.Name~="Cast" then ex[#ex+1]=d end end end
      rp.FilterDescendantsInstances=ex
      local function gap(list) local lo,lp=math.huge,nil for _,fn in ipairs(list) do local p=m:FindFirstChild(fn) if p then local y=bottomOf(p) if y<lo then lo=y lp=p.Position end end end
       if not lp then return nil end local r=workspace:Raycast(V(lp.X,lo+0.6,lp.Z),V(0,-8,0),rp) if r then return lo-r.Position.Y,r.Instance.Name end return nil end
      local g1,on1=gap(names) local lim=ps=="stand" and 0.25 or 0.5
      if g1 and g1>lim and ps=="seated" then local gh=gap({"LowerTorso"}) if gh and gh<=lim then g1=nil end end -- 27.11.2026 (Bałwany plaża): hips on the deck chair, thighs past its front edge
      if g1 and g1>lim and ps~="stand" then local g2=gap({"LeftFoot","RightFoot","LeftLowerLeg","RightLowerLeg"}) if g2 and g2<=0.25 then g1=nil end end -- squat / kneel / legs on the floor
      local what=ps=="stand" and "feet" or (ps=="seated" and "seated hips+feet" or "lying body")
      if g1 and g1>lim then fail("float",string.format("%d | %s %s %.2f above %s t=%.2f",n,nm,what,g1,on1,t)) end
      -- seatface (27.11.2026, "Bałwany" v2 1:17: hips fixed, but she sat sideways / facing the backrest): a seated character on a piece of
      -- furniture with a backrest (edge > seat + 0.8, measured by rays) must face AWAY from the backrest (look . back < -0.5).
      if ps=="seated" and not skip.seatface and not (sh.seatOK and sh.seatOK[nm]) then local lt=m:FindFirstChild("LowerTorso") local hrp=m:FindFirstChild("HumanoidRootPart")
       if lt and hrp then local r=workspace:Raycast(lt.Position+V(0,0.3,0),V(0,-4,0),rp)
        local fm=r and r.Instance:FindFirstAncestorWhichIsA("Model") if fm and fm:FindFirstAncestorWhichIsA("Model") and fm:FindFirstAncestorWhichIsA("Model").Parent~=workspace.MyFilm then local up=fm:FindFirstAncestorWhichIsA("Model") local s2=select(2,up:GetBoundingBox()) if s2.Magnitude<14 then fm=up end end
        if fm then local bcf,bsz=fm:GetBoundingBox() if bsz.Magnitude<14 then
          local rq=RaycastParams.new() rq.FilterType=Enum.RaycastFilterType.Include rq.FilterDescendantsInstances={fm}
          local sv={} for _,p in ipairs(fm:GetDescendants()) do if p:IsA("BasePart") then sv[p]=p.CanQuery p.CanQuery=true end end
          local function hAt(p) local q=workspace:Raycast(p+V(0,bsz.Y+4,0),V(0,-(2*bsz.Y+8),0),rq) return q and q.Position.Y or -1e9 end
          local best,bd=-1e9,nil for _,ax in ipairs({{bcf.RightVector,bsz.X},{-bcf.RightVector,bsz.X},{bcf.LookVector,bsz.Z},{-bcf.LookVector,bsz.Z}}) do local h=hAt(bcf.Position+ax[1]*ax[2]*0.4) if h>best then best,bd=h,ax[1] end end
          local seatY=hAt(lt.Position) for p,q in pairs(sv) do p.CanQuery=q end
          if bd and best>seatY+0.8 then local back=V(bd.X,0,bd.Z).Unit local lk=V(hrp.CFrame.LookVector.X,0,hrp.CFrame.LookVector.Z).Unit local dt=lk:Dot(back)
           if dt>-0.5 then fail("seatface",string.format("%d | %s sits on %s %s (look.back %.2f; want < -0.5: SeatFit.sitLounger / S.sit) t=%.2f",n,nm,fm.Name,dt>0.5 and "FACING THE BACKREST" or "SIDEWAYS",dt,t)) end end end end end end end end end end
    -- 0br.1 (22.11.2026 "Trzy sekundy" 1:59: extras stood inside the lockers): EVERY visible character (cast + extras + crowd), not only sh.cast,
    -- torso must not be inside set parts (opt.sets) except seats. Shot field crowdOK={Name=true} for deliberate contact.
    if not skip.crowdin and opt.sets and (i==0 or i==5 or i==9) then local cf=workspace.MyFilm:FindFirstChild("Cast") if cf then local op=OverlapParams.new() op.FilterType=Enum.RaycastFilterType.Include op.FilterDescendantsInstances=opt.sets
     for _,m in ipairs(cf:GetChildren()) do if m:IsA("Model") and m:GetPivot().Y>-800 and not (sh.crowdOK and sh.crowdOK[m.Name]) and poseOf(m)~="carried" then
      for _,pn in ipairs({"UpperTorso","LowerTorso"}) do local p=m:FindFirstChild(pn) if p then local hit=nil
       for _,h in ipairs(workspace:GetPartsInPart(p,op)) do local mdl=h:FindFirstAncestorWhichIsA("Model") local key=string.lower(h.Name.." "..(mdl and mdl.Name or ""))
        local seat=seatLike(key) or h:GetAttribute("Seat") or (mdl and mdl:GetAttribute("Seat"))
        local floor=key:find("podlog") or key:find("floor") or key:find("plytk") or key:find("deski") or key:find("dywan") or key:find("rug")
        if not seat and not floor and h.Size.Y>0.3 then hit=h break end end
       if hit then fail("crowdin",string.format("%d | %s.%s inside %s t=%.2f",n,m.Name,pn,hit:GetFullName():sub(17,80),t)) break end end end end end end end
    -- 0br.2 (22.11.2026 "Trzy sekundy" 0:00: white zebra stripes under the hook couple): the surface under each cast foot must be the location floor,
    -- never a road marking / line. opt.groundBad = lower-case name patterns (default zebra, ^pas, linia, kolo); shot field groundOK=true to allow.
    if not skip.ground and not sh.groundOK and (i==0 or i==9) then local bad=opt.groundBad or {"zebra","^pas","linia","kolo"}
     for _,nm in ipairs(sh.cast or {}) do local m=X.get(F,nm) if m and m:GetPivot().Y>-800 then for _,fn in ipairs({"LeftFoot","RightFoot"}) do local p=m:FindFirstChild(fn) if p then
      local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude local ex={workspace.MyFilm:FindFirstChild("Cast")} local fx=workspace.MyFilm:FindFirstChild("FX") if fx then ex[#ex+1]=fx end rp.FilterDescendantsInstances=ex
      local saved={} for _,s2 in ipairs(opt.sets or {}) do for _,q in ipairs(s2:GetDescendants()) do if q:IsA("BasePart") and not q.CanQuery then saved[q]=true q.CanQuery=true end end end
      local r=workspace:Raycast(p.Position+V(0,0.4,0),V(0,-3,0),rp) for q in pairs(saved) do q.CanQuery=false end
      if r then local low=string.lower(r.Instance.Name) for _,b in ipairs(bad) do if low:find(b) then fail("ground",string.format("%d | %s stands on %s (road marking/line) t=%.2f",n,nm,r.Instance:GetFullName():sub(17,80),t)) break end end end end end end end end
    -- 0br.5 (22.11.2026 "Trzy sekundy" 0:54: drops did not reach the eyes): shot field aim={{tool="PartName", target=function(F,X,sh) return Vector3 end, max=1.0}}
    -- = the tool part must be within max studs of its target at 5 samples.
    if sh.aim and (i==0 or i==2 or i==5 or i==7 or i==9) then for _,a in ipairs(sh.aim) do local tp=workspace.MyFilm:FindFirstChild(a.tool,true) local tg=a.target(F,X,sh)
     if not tp or tp.Position.Y<-500 then fail("aim",string.format("%d | tool %s missing t=%.2f",n,a.tool,t))
     elseif (tp.Position-tg).Magnitude>(a.max or 1.0) then fail("aim",string.format("%d | %s is %.2f from its target (max %.2f) t=%.2f",n,a.tool,(tp.Position-tg).Magnitude,a.max or 1.0,t)) end end end
    -- 0br.6: shot field needSize={Name=0.15}: the named model/part covers at least that fraction of the 9:16 crop width (3 samples)
    if sh.needSize and (i==0 or i==5 or i==9) then local cam=workspace.CurrentCamera local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
     for nm,fr in pairs(sh.needSize) do local o=workspace.MyFilm:FindFirstChild(nm,true) if not o then fail("needsize",string.format("%d | %s missing",n,nm)) else
      local cf2,sz if o:IsA("Model") then cf2,sz=o:GetBoundingBox() else cf2,sz=o.CFrame,o.Size end
      local mn,mx=1e9,-1e9 for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz2 in ipairs({-1,1}) do local w=cam:WorldToViewportPoint((cf2*CFrame.new(sx*sz.X/2,sy*sz.Y/2,sz2*sz.Z/2)).Position) mn=math.min(mn,w.X) mx=math.max(mx,w.X) end end end
      local wfr=(math.min(mx,x0+cw)-math.max(mn,x0))/cw if wfr<fr then fail("needsize",string.format("%d | %s only %.0f%% of crop width (want %.0f%%) t=%.2f",n,nm,wfr*100,fr*100,t)) end end end end
    if sh.facing and (i==0 or i==5 or i==9) then for _,fz in ipairs(sh.facing) do local m=X.get(F,fz[1]) local tg=typeof(fz[2])=="Vector3" and fz[2] or X.get(F,fz[2]).HumanoidRootPart.Position
      local lv=m.HumanoidRootPart.CFrame.LookVector local d=(tg-m.HumanoidRootPart.Position) lv=V(lv.X,0,lv.Z).Unit d=V(d.X,0,d.Z).Unit local dot=lv:Dot(d)
      if dot<0.7 then fail("facing",string.format("%d | %s -> target | dot %.2f t=%.2f",n,fz[1],dot,t)) end end end
    if (i==0 or i==5 or i==9) and #(sh.cast or {})>0 then local cam=workspace.CurrentCamera local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2 local anyHead=false
     for _,nm in ipairs(sh.cast) do local m=X.get(F,nm) if m and m:GetPivot().Y>-800 and m:FindFirstChild("Head") then local hd=m.Head
      local v,on=cam:WorldToViewportPoint(hd.Position) local hin=on and v.X>=x0 and v.X<=x0+cw and v.Y>=0 and v.Y<=vs.Y if hin then anyHead=true end
      local face=hd.CFrame.LookVector:Dot((cam.CFrame.Position-hd.Position).Unit)
      local cf,sz=m:GetBoundingBox() local cc=cam:WorldToViewportPoint(cf.Position)
      if not (sh.fgOK and sh.fgOK[nm]) and (not hin or face<-0.2) and cc.Z>0 then local mnx,mny,mxx,mxy=1e9,1e9,-1e9,-1e9 local behind=false
       for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz2 in ipairs({-1,1}) do local q=cf*CFrame.new(sx*sz.X/2,sy*sz.Y/2,sz2*sz.Z/2) local w,o2=cam:WorldToViewportPoint(q.Position) if w.Z<0 then behind=true else mnx=math.min(mnx,w.X) mxx=math.max(mxx,w.X) mny=math.min(mny,w.Y) mxy=math.max(mxy,w.Y) end end end end
       local ax=math.max(0,math.min(mxx,x0+cw)-math.max(mnx,x0)) local ay=math.max(0,math.min(mxy,vs.Y)-math.max(mny,0)) local fr=ax*ay/(cw*vs.Y)
       if behind and (cf.Position-cam.CFrame.Position).Magnitude<4 then fr=1 end
       if fr>0.35 then fail("fgblock",string.format("%d | %s covers %.0f%% of crop (head %s, face dot %.2f) t=%.2f",n,nm,fr*100,hin and "in" or "OUT",face,t)) end end end end
     -- faceglass (25.11.2026 "Ziewanie"): a face (SurfaceGui) is NOT drawn behind a semi-transparent part (bus/car windows,
     -- shelter glass), so a head seen through one shows a blank face. Fail when the camera->head ray passes a visible part
     -- with 0.02<Transparency<0.98 (LocalTransparencyModifier<1). Exact test: box pre-filter, then raycast on that part only.
     if not sh.glassOK then local cp=cam.CFrame.Position local cand={}
      for _,root in ipairs({workspace.MyFilm}) do for _,q in ipairs(root:GetDescendants()) do if q:IsA("BasePart") and q.Transparency>0.02 and q.Transparency<0.98 and q.LocalTransparencyModifier<1 and q.Position.Y>-500 and not q:IsDescendantOf(workspace.MyFilm.Cast) then cand[#cand+1]=q end end end
      for _,nm in ipairs(sh.cast) do local m=X.get(F,nm) if m and m:GetPivot().Y>-800 and m:FindFirstChild("Head") then local hd=m.Head
       local v,on=cam:WorldToViewportPoint(hd.Position) local face=hd.CFrame.LookVector:Dot((cp-hd.Position).Unit)
       if on and v.X>=x0 and v.X<=x0+cw and face>0.3 then local dir=hd.Position-cp
        for _,q in ipairs(cand) do local o=q.CFrame:PointToObjectSpace(cp) local dl=q.CFrame:VectorToObjectSpace(dir) local h=q.Size/2+V(0.05,0.05,0.05) local t0,t1=0,1 local hit=true
         for _,ax in ipairs({"X","Y","Z"}) do local d1=dl[ax] if math.abs(d1)<1e-6 then if math.abs(o[ax])>h[ax] then hit=false break end else local ta=(-h[ax]-o[ax])/d1 local tb=(h[ax]-o[ax])/d1 if ta>tb then ta,tb=tb,ta end t0=math.max(t0,ta) t1=math.min(t1,tb) if t0>t1 then hit=false break end end end
         if hit then local cq=q.CanQuery q.CanQuery=true local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Include rp.FilterDescendantsInstances={q} local r=workspace:Raycast(cp,dir,rp) q.CanQuery=cq
          if r then fail("faceglass",string.format("%d | %s face behind %s (T %.2f) t=%.2f",n,nm,q.Name:sub(-30),q.Transparency,t)) break end end end end end end end
     if not anyHead and not sh.insert then fail("headin",string.format("%d | no cast head in the 9:16 crop t=%.2f",n,t)) end end
    -- 0bp.3 (22.11.2026 "Zdjecie"): body parts of two cast members inside each other (field touchOK={A=true} for a planned hug/grip)
    if (i==0 or i==5 or i==9) and #(sh.cast or {})>1 then local ms={} for _,nm in ipairs(sh.cast) do local m=X.get(F,nm) if m and m:GetPivot().Y>-800 and not (sh.touchOK and sh.touchOK[nm]) then ms[#ms+1]=m end end
     for a1=1,#ms do for b1=a1+1,#ms do local op=OverlapParams.new() op.FilterType=Enum.RaycastFilterType.Include local bp={} for _,p in ipairs(ms[b1]:GetChildren()) do if p:IsA("BasePart") and p.Name~="HumanoidRootPart" then p.CanQuery=true bp[#bp+1]=p end end op.FilterDescendantsInstances=bp
      local c=0 for _,p in ipairs(ms[a1]:GetChildren()) do if p:IsA("BasePart") and p.Name~="HumanoidRootPart" then c+=#workspace:GetPartsInPart(p,op) end end
      if c>2 then fail("bodies",string.format("%d | %s inside %s (%d part pairs) t=%.2f",n,ms[a1].Name,ms[b1].Name,c,t)) end end end end
    -- prophead (30.11.2026 "Bajki" 0:15, 2nd time after "Dynie" -> code, recurring_complaints #24): babcia's book was turned "upside down" with
    -- bk:PivotTo(bk:GetPivot()*...) about the model's stale WorldPivot, so it sat inside her head and was held sideways.
    -- (a) any prop (top-level child of FX/Rekw/Props with PropOK / Held / HeldBy / Carried) inside the CORE of a cast head (head box x0.6:
    --     a chin graze is not a hit; a MeshPart counts only with its centre inside the head,
    --     because its collision box is much bigger than the mesh - "Bajki" alarm clock next to the pillow) = fail;
    -- (b) a prop with attribute HeldBy=<cast name> (set by the held-prop helpers) must be at that character's hands (centre <= half size + 0.6
    --     from the nearest hand) and its top at most 0.25 above the bottom of the head, i.e. below the mouth (0bm.4.9). Waive: faceProp=true (drinking, phone, megaphone),
    --     propHeadOK={Name=true} per character.
    if not skip.prophead and (i==0 or i==5 or i==9) and #(sh.cast or {})>0 and not sh.faceProp then
     local roots={} for _,fn in ipairs({"FX","Rekw","Props"}) do local f2=workspace.MyFilm:FindFirstChild(fn) if f2 then roots[#roots+1]=f2 end end
     local cand={} for _,r0 in ipairs(roots) do for _,o in ipairs(r0:GetChildren()) do if o:GetAttribute("PropOK") or o:GetAttribute("Held") or o:GetAttribute("HeldBy") or o:GetAttribute("Carried") then
       local ps={} for _,q in ipairs(o:IsA("BasePart") and {o} or o:GetDescendants()) do if q:IsA("BasePart") and q.Transparency<0.95 and q.LocalTransparencyModifier<0.95 and q.Position.Y>-500 then ps[#ps+1]=q end end
       if #ps>0 then cand[#cand+1]={o,ps} end end end end
     if #cand>0 then local all,sv={},{} for _,c in ipairs(cand) do for _,q in ipairs(c[2]) do all[#all+1]=q sv[q]=q.CanQuery q.CanQuery=true end end
      local op=OverlapParams.new() op.FilterType=Enum.RaycastFilterType.Include op.FilterDescendantsInstances=all
      for _,nm in ipairs(sh.cast) do local m=X.get(F,nm) local hd=m and m:FindFirstChild("Head") if hd and m:GetPivot().Y>-800 and not (sh.propHeadOK and sh.propHeadOK[nm]) then
        local core=Instance.new("Part") core.Anchored=true core.CanCollide=false core.Transparency=1 core.Size=hd.Size*0.6 core.CFrame=hd.CFrame core.Parent=workspace local hits=workspace:GetPartsInPart(core,op) core:Destroy() local hits2={} for _,hq in ipairs(hits) do if not hq:IsA("MeshPart") or hd.CFrame:PointToObjectSpace(hq.Position).Magnitude<math.max(hd.Size.X,hd.Size.Y)*0.6 then hits2[#hits2+1]=hq end end hits=hits2 if #hits>0 then local top=hits[1] for _,c in ipairs(cand) do if hits[1]==c[1] or hits[1]:IsDescendantOf(c[1]) then top=c[1] break end end
         fail1("prophead","in"..nm..top.Name,string.format("%d | %s is inside %s's head t=%.2f (turn/flip a held prop about its own centre through a helper option, never PivotTo(GetPivot()*...); faceProp=true for drinking/phone)",n,top.Name,nm,t)) end end end
      for q,v in pairs(sv) do q.CanQuery=v end
      for _,c in ipairs(cand) do local o=c[1] local who=o:GetAttribute("HeldBy") local m=who and X.get(F,who)
       if m and m:GetPivot().Y>-800 and m:FindFirstChild("Head") and m:FindFirstChild("LeftHand") and m:FindFirstChild("RightHand") and not (sh.propHeadOK and sh.propHeadOK[who]) then
        local mn,mx=V(1e9,1e9,1e9),V(-1e9,-1e9,-1e9) for _,q in ipairs(c[2]) do for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz2 in ipairs({-1,1}) do local w=(q.CFrame*CFrame.new(sx*q.Size.X/2,sy*q.Size.Y/2,sz2*q.Size.Z/2)).Position mn=V(math.min(mn.X,w.X),math.min(mn.Y,w.Y),math.min(mn.Z,w.Z)) mx=V(math.max(mx.X,w.X),math.max(mx.Y,w.Y),math.max(mx.Z,w.Z)) end end end end
        local ctr=(mn+mx)/2 local half=(mx-mn).Magnitude/2 local dmin=math.min((ctr-m.LeftHand.Position).Magnitude,(ctr-m.RightHand.Position).Magnitude)
        if dmin>half+0.6 then fail1("prophead","far"..o.Name,string.format("%d | %s (HeldBy %s) is %.2f from the nearest hand (max %.2f): not in the hands t=%.2f",n,o.Name,who,dmin,half+0.6,t)) end
        local hb=m.Head.Position.Y-m.Head.Size.Y/2 if mx.Y>hb+0.25 then fail1("prophead","top"..o.Name,string.format("%d | %s (HeldBy %s) reaches %.2f above the bottom of the head: held at the face, hold it at the chest (0bm.4.9) t=%.2f",n,o.Name,who,mx.Y-hb,t)) end end end end end
    -- insertbg (30.11.2026 "Bajki" 0:54: "the torn last page" was a grey plate with lines on bare sky and grass - no book, no hands, no place):
    -- (a) a shot lit with a card preset (opt.cardLights, default {"plansza"}) must be a full-frame card: all 45 rays of a 5x9 grid over the
    --     9:16 crop hit the same part; (b) an insert=true shot may not be mostly empty: sky (no hit / Terrain air) > 50 % of the rays, or
    --     sky + plain ground (opt.groundNames) > 75 %. Show the object in its place (in hands, on a table, room behind). Waive: bgOK=true; flight=true skips (b).
    if not skip.insertbg and i==5 and not sh.bgOK then local cam=workspace.CurrentCamera local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
     local sv={} for _,fn in ipairs({"FX","Rekw","Props"}) do local f2=workspace.MyFilm:FindFirstChild(fn) if f2 then for _,q in ipairs(f2:GetDescendants()) do if q:IsA("BasePart") and not q.CanQuery and q.Transparency<0.95 and q.LocalTransparencyModifier<0.95 then sv[#sv+1]=q q.CanQuery=true end end end end
     local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude rp.FilterDescendantsInstances={}
     local gn=opt.groundNames or {"trawa","grass","ground","baseplate","teren","ziemia"}
     local sky,gnd,tot,first,same=0,0,0,nil,true
     for gx=1,5 do for gy=1,9 do local ray=cam:ViewportPointToRay(x0+cw*(gx-0.5)/5,vs.Y*(gy-0.5)/9) local r=workspace:Raycast(ray.Origin,ray.Direction*1500,rp) tot+=1
       if not r then sky+=1 elseif r.Instance:IsA("Terrain") then gnd+=1 else local low=string.lower(r.Instance.Name) for _,g in ipairs(gn) do if low:find(g,1,true) then gnd+=1 break end end end
       local hi=r and r.Instance or false if first==nil then first=hi elseif hi~=first then same=false end end end
     for _,q in ipairs(sv) do q.CanQuery=false end
     local cardL={} for _,l in ipairs(opt.cardLights or {"plansza"}) do cardL[l]=true end
     local isCard=same and first
     if cardL[sh.L] and not isCard then fail("insertbg",string.format("%d | card light '%s' on a shot that is not a full-frame card (sky %d%%, ground %d%%): show the object in its place - hands, table, room - not on bare sky",n,tostring(sh.L),math.floor(100*sky/tot),math.floor(100*gnd/tot))) end
     if sh.insert and not isCard and not sh.flight and (sky/tot>0.5 or (sky+gnd)/tot>0.75) then fail("insertbg",string.format("%d | insert shot is %d%% empty sky + %d%% bare ground: put the object in the scene (in hands, on a table) with the place behind it",n,math.floor(100*sky/tot),math.floor(100*gnd/tot))) end end
    -- 0bu heldflat (23.11.2026 "Aport": "rece w czeku - ktorys raz z rzedu"): a held flat prop (cheque/board/banner/poster/sign, or attribute Held=true)
    -- may touch only the HANDS of the cast, and a touching hand's centre must lie outside the plate's side edge (grip on the outer edge). Waive: sh.heldOK=true
    if (i==0 or i==3 or i==6 or i==9) and not sh.heldOK then local fxf=(F.fx and F.fx()) or workspace:FindFirstChild("FX",true)
     if fxf then for _,fm in ipairs(fxf:GetChildren()) do local nm=fm.Name:lower()
      if fm:GetAttribute("Held") or nm:find("czek") or nm:find("tablic") or nm:find("transparent") or nm:find("plakat") or nm:find("baner") or nm:find("szyld") then
       local plate,ps={},nil for _,p in ipairs(fm:GetDescendants()) do if p:IsA("BasePart") and p.Position.Y>-500 then plate[#plate+1]=p if (not ps) or p.Size.X*p.Size.Y>ps.Size.X*ps.Size.Y then ps=p end end end
       if ps then for _,p in ipairs(plate) do p.CanQuery=true end local op=OverlapParams.new() op.FilterType=Enum.RaycastFilterType.Include op.FilterDescendantsInstances=plate
        for _,cn in ipairs(sh.cast or {}) do local m=X.get(F,cn) if m and m:GetPivot().Y>-800 then
         for _,bn in ipairs({"LeftUpperArm","LeftLowerArm","RightUpperArm","RightLowerArm","UpperTorso","LowerTorso","Head"}) do local bp=m:FindFirstChild(bn) if bp and #workspace:GetPartsInPart(bp,op)>0 then fail("heldflat",string.format("%d | %s %s inside %s t=%.2f",n,cn,bn,fm.Name,t)) end end
         for _,hn in ipairs({"LeftHand","RightHand"}) do local hp=m:FindFirstChild(hn) if hp and #workspace:GetPartsInPart(hp,op)>0 and math.abs(ps.CFrame:PointToObjectSpace(hp.Position).X)<ps.Size.X/2+0.15 then fail("heldflat",string.format("%d | %s %s inside %s face (not on the outer edge) t=%.2f",n,cn,hn,fm.Name,t)) end end end end
        for _,p in ipairs(plate) do p.CanQuery=false end end end end end end
    -- 0bq.5 (25.11.2026 "Dlaczego" 0:48 book upside down for its reader, 1:11 sheet with vertical text, 0:50 eraser = bare pink block)
    -- textdir: FX part with attribute TextUp (local unit vector of the text's top; set by A.card/openBook/zeszyt) visible in the crop:
    --   mode "reader" (attr Reader=<cast name> in sh.cast, or sh.textFor[part]="reader"): horizontal TextUp points AWAY from the reader (dot >= 0.7);
    --   mode "viewer" (default / sh.textFor[part]="viewer"): text top within 30 deg of screen-up. A flat FX part with a SurfaceGui/TextLabel
    --   but no TextUp fails ("untagged"). Model with attr Stack=true: every child book's LookVector within 25 deg of the stack pivot (horizontal).
    -- propblock: lone FX block (plain Part, Block shape, Plastic/SmoothPlastic, no mesh/text/decal, parent has < 3 parts) covering > 2% of the
    --   crop or within 1.5 studs of a cast Head/hand. Waive per part: attr PropOK=true or sh.blockOK={Name=true}. 3 samples, FX only.
    if (i==0 or i==5 or i==9) and (not skip.textdir or not skip.propblock) then local fxr=workspace.MyFilm:FindFirstChild("FX") local cam=workspace.CurrentCamera
     if fxr then local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
      local function inCrop(p) local v,on=cam:WorldToViewportPoint(p) return on and v.X>=x0 and v.X<=x0+cw and v.Y>=0 and v.Y<=vs.Y,v end
      local function hasText(p) for _,c in ipairs(p:GetChildren()) do if c:IsA("SurfaceGui") or c:IsA("Decal") or c:IsA("Texture") then return true end end return false end
      for _,p in ipairs(fxr:GetDescendants()) do
       if p:IsA("Model") and p:GetAttribute("Stack") and not skip.textdir and i==0 and inCrop(p:GetPivot().Position) then local lv=p:GetPivot().LookVector lv=V(lv.X,0,lv.Z).Unit
        for _,b in ipairs(p:GetChildren()) do local bc=b:IsA("Model") and b:GetPivot() or (b:IsA("BasePart") and b.CFrame) if bc then local bl=V(bc.LookVector.X,0,bc.LookVector.Z)
         if bl.Magnitude>0.2 then local d=math.abs(bl.Unit:Dot(lv)) local rv=math.abs(bl.Unit:Dot(V(-lv.Z,0,lv.X))) local ang=math.deg(math.atan2(math.min(d,rv),math.max(d,rv)))
          if ang>25 then fail("textdir",string.format("%d | stack %s: %s spine %.0f deg off the stack axis",n,p.Name,b.Name,ang)) break end end end end end
       if p:IsA("BasePart") and p.Transparency<0.9 and p.Position.Y>-500 then local ic,v=inCrop(p.Position)
        if ic and not skip.textdir then local up=p:GetAttribute("TextUp")
         if up then local u=p.CFrame:VectorToWorldSpace(up) local rd=p:GetAttribute("Reader") local mode=(sh.textFor and sh.textFor[p.Name]) or nil
          local rm=rd and table.find(sh.cast or {},rd) and X.get(F,rd) if not mode then mode=(rm and "reader") or "viewer" end
          if mode=="reader" and rm and rm:FindFirstChild("HumanoidRootPart") then local away=p.Position-rm.HumanoidRootPart.Position away=V(away.X,0,away.Z) local uh=V(u.X,0,u.Z)
           if away.Magnitude>0.05 and uh.Magnitude>0.2 and uh.Unit:Dot(away.Unit)<0.7 then fail1("textdir",p.Name,string.format("%d | %s text top not away from reader %s (dot %.2f) t=%.2f",n,p.Name,rd,uh.Unit:Dot(away.Unit),t)) end
          elseif mode=="viewer" then local v2=cam:WorldToViewportPoint(p.Position+u*0.3) local sx,sy=v2.X-v.X,v2.Y-v.Y
           if sx*sx+sy*sy>16 then local ang=math.deg(math.atan2(math.abs(sx),-sy)) if ang>30 then fail1("textdir",p.Name,string.format("%d | %s text tilted %.0f deg on screen%s t=%.2f",n,p.Name,ang,ang>150 and " (upside down)" or "",t)) end end end
         elseif math.min(p.Size.X,p.Size.Y,p.Size.Z)<0.3 and hasText(p) and not p:GetAttribute("TextOK") and not (p:FindFirstAncestorWhichIsA("Model") and p:FindFirstAncestorWhichIsA("Model"):GetAttribute("Board")) then
          local gui=false for _,c in ipairs(p:GetChildren()) do if c:IsA("SurfaceGui") and c:FindFirstChildWhichIsA("TextLabel",true) then gui=true end end
          if gui then fail1("textdir",p.Name,string.format("%d | %s has text but no TextUp (make it with A.card/openBook/zeszyt)",n,p.Name)) end end end
        if ic and not skip.propblock and p.ClassName=="Part" and p.Shape==Enum.PartType.Block and (p.Material==Enum.Material.SmoothPlastic or p.Material==Enum.Material.Plastic)
         and not p:FindFirstChildWhichIsA("SpecialMesh") and not hasText(p) and not p:GetAttribute("PropOK") and not (sh.blockOK and sh.blockOK[p.Name]) then
         local sib=0 if p.Parent~=fxr then for _,q in ipairs(p.Parent:GetDescendants()) do if q:IsA("BasePart") then sib+=1 end end end
         if sib<3 then local mnx,mny,mxx,mxy=1e9,1e9,-1e9,-1e9 for _,a1 in ipairs({-1,1}) do for _,b1 in ipairs({-1,1}) do for _,c1 in ipairs({-1,1}) do local w=cam:WorldToViewportPoint((p.CFrame*CFrame.new(a1*p.Size.X/2,b1*p.Size.Y/2,c1*p.Size.Z/2)).Position) mnx=math.min(mnx,w.X) mxx=math.max(mxx,w.X) mny=math.min(mny,w.Y) mxy=math.max(mxy,w.Y) end end end
          local fr=math.max(0,math.min(mxx,x0+cw)-math.max(mnx,x0))*math.max(0,math.min(mxy,vs.Y)-math.max(mny,0))/(cw*vs.Y) local near=nil
          for _,cn in ipairs(sh.cast or {}) do local m=X.get(F,cn) if m and m:GetPivot().Y>-800 then for _,bn in ipairs({"Head","LeftHand","RightHand"}) do local bp=m:FindFirstChild(bn) if bp then local o=p.CFrame:PointToObjectSpace(bp.Position) local h=p.Size/2
            local d=V(math.max(0,math.abs(o.X)-h.X),math.max(0,math.abs(o.Y)-h.Y),math.max(0,math.abs(o.Z)-h.Z)).Magnitude if d<1.5 then near=cn.."."..bn end end end end end
          if fr>0.02 or near then fail1("propblock",p.Name,string.format("%d | %s is a bare block (%.1f%% of crop%s) - use a mesh / built prop t=%.2f",n,p.Name,fr*100,near and (", at "..near) or "",t)) end end end end end end end
    if sh.need and (i==0 or i==3 or i==5 or i==7 or i==9) then local cam=workspace.CurrentCamera for j,fn in ipairs(sh.need) do local p=fn(F,X,sh) local v,on=cam:WorldToViewportPoint(p) local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
      if not on or v.X<x0 or v.X>x0+cw or v.Y<0 or v.Y>vs.Y then fail("need",string.format("%d | need%d out of crop t=%.2f",n,j,t)) end end end end
   -- 0bj heading: movers must move along their Front
   -- effect helpers (eyes, labels, sparkles) set NoFront on their FX model; shot field headOK={Name=true} = deliberate spin/drift
   if not skip.heading then for m,l in pairs(trk) do if sh.headOK and sh.headOK[m.Name] then continue end local tot=(V(l[#l].X,0,l[#l].Z)-V(l[1].X,0,l[1].Z)).Magnitude
     if tot>2 and not m:GetAttribute("Front") and not m:GetAttribute("Creature") and (not m:GetAttribute("NoFront") or (m:GetAttribute("Pool") and not m:GetAttribute("Held"))) then fail("heading",string.format("%d | %s moves %.1f studs but has no Front attribute%s",n,m.Name,tot,m:GetAttribute("Pool") and " (pooled prop: set Front on the source in <film>Props, or Held=true when it rides in a hand)" or ""))
     elseif m:GetAttribute("Front") or m:GetAttribute("Creature") then local fl=m:GetAttribute("Front") or V(0,0,-1) local bad=0 local worst=1
      for i=2,#l do local mv=l[i].Position-l[i-1].Position mv=V(mv.X,0,mv.Z) if mv.Magnitude>0.3 then local f=l[i]:VectorToWorldSpace(fl) f=V(f.X,0,f.Z) if f.Magnitude>0.01 then local d=f.Unit:Dot(mv.Unit) if d<0.9 then bad+=1 worst=math.min(worst,d) end end end end
      if bad>0 then fail("heading",string.format("%d | %s moves sideways/backwards (worst dot %.2f, %d steps)",n,m.Name,worst,bad)) end end end end
   -- 0bj runwalk: animated legs must match travel
   if not skip.runwalk then for nm,l in pairs(hrp) do local an=l[#l][2] local spd=l[#l][3] if (an=="Base_run" or an=="Base_walk") and spd>0.05 and not (sh.inPlace and sh.inPlace[nm]) then
     local dist=(V(l[#l][1].X,0,l[#l][1].Z)-V(l[1][1].X,0,l[1][1].Z)).Magnitude local dt=l[#l][5]-l[1][5] local want=spd*((an=="Base_run") and 11 or 6.1)*l[#l][4]
     local r=(dt>0) and (dist/dt)/want or 0 if r<0.7 or r>1.4 then fail("runwalk",string.format("%d | %s %s speed ratio %.2f (moves %.1f studs/s, legs say %.1f)",n,nm,an,r,dist/math.max(dt,0.01),want)) end end end end
   local d0=(cams[#cams][1]-cams[1][1]).Magnitude
   for i=2,#cams do local st=(cams[i][1]-cams[i-1][1]).Magnitude local ang=math.deg(math.acos(math.clamp(cams[i][2]:Dot(cams[i-1][2]),-1,1)))
    if not sh.whip and not sh.fly and (st>math.max(4,1.5*d0/9+0.5) ) then fail("camjump",string.format("%d | step %d moves %.1f studs (planned %.1f)",n,i,st,d0/9)) end
    if not sh.whip and not sh.fly and ang>25 then fail("camturn",string.format("%d | step %d turns %.0f deg",n,i,ang)) end end
   -- 0bp.5 (22.11.2026 "Zdjecie" 1:53): camera that barely moves (< 2 studs and < 12 deg over the shot) = static shot
   -- 0bw.1: required move = 7% of the camera-subject distance (0.4..2 studs) or 12 deg (4 deg in shots < 1 s); 'Zguba': fixed 2 studs forced jerky pushes
   do local sp0,sl0=sh.cam(F,0,X,sh) local need=math.clamp(0.07*(sl0-sp0).Magnitude,0.4,2) local tot=(cams[#cams][1]-cams[1][1]).Magnitude local ang=math.deg(math.acos(math.clamp(cams[#cams][2]:Dot(cams[1][2]),-1,1)))
    if tot<need and ang<(sh.d<1 and 4 or 12) and not sh.staticOK then fail("static",string.format("%d | camera moves %.2f studs, turns %.0f deg over the shot",n,tot,ang)) end
    -- 0br.3 (22.11.2026 "Trzy sekundy": last shot looked still): measured on the AUTHORED sh.cam (Play auto-push does not count);
    -- the film's last shot needs an arc: >= 3 studs AND >= 8 deg
    if not sh.staticOK then local p0,l0=sh.cam(F,0,X,sh) local p1,l1=sh.cam(F,sh.d,X,sh) local raw=(p1-p0).Magnitude local rang=math.deg(math.acos(math.clamp((l0-p0).Unit:Dot((l1-p1).Unit),-1,1)))
     if raw<need and rang<(sh.d<1 and 4 or 12) then fail("static",string.format("%d | authored camera moves %.2f studs, turns %.0f deg (auto-push does not count)",n,raw,rang)) end
     if n==b and b==P.NSHOT and (raw<3 or rang<8) then fail("static",string.format("%d | LAST shot of the film needs an arc (>=3 studs and >=8 deg), has %.2f / %.0f",n,raw,rang)) end end end
   -- 0bw (23.11.2026 "Zguba": short shots flew into faces, camera jumped sides of the axis, umbrella held upside down, oars not in hands)
   if not skip.camspeed and sh.d<1 and not sh.whip and not sh.fly then local p0,l0=sh.cam(F,0,X,sh) local d0=math.max(0.5,(l0-p0).Magnitude)
    local tot=(cams[#cams][1]-cams[1][1]).Magnitude if tot/d0>0.15 or tot/sh.d>2.5 then fail("camspeed",string.format("%d | %.2fs shot: camera moves %.2f studs = %.0f%% of its %.1f-stud distance, %.1f studs/s (max 15%%, 2.5/s); use A.camS + noPush",n,sh.d,tot,100*tot/d0,d0,tot/sh.d)) end end
   -- 0bx.1 camwobble (24.11.2026 "Zamki" 0:38, the camera swung around the judge in 11 shots): the FINAL camera (after every Play-side
   -- correction: head guard, fit, auto-push, crop fit) must differ from the AUTHORED camera by a near-constant angle (spread <= 8 deg over
   -- 10 samples), and its yaw must not reverse direction twice (hunting). Any per-frame reactive correction in Play fails here.
   -- Shot field camfixOK=true only for a planned reactive follow; whip/fly shots are skipped.
   if not skip.camwobble and not sh.whip and not sh.fly and not sh.camfixOK then local mn,mx,cnt=math.huge,-math.huge,0
    for _,c in ipairs(cams) do if c[4] then local a2=math.deg(math.acos(math.clamp(c[2]:Dot(c[4]),-1,1))) mn=math.min(mn,a2) mx=math.max(mx,a2) cnt+=1 end end
    if cnt>=3 and mx-mn>8 and not (sh._cap and sh._cap[3] and sh._cap[3]<1) then fail("camwobble",string.format("%d | final camera drifts %.0f..%.0f deg from the authored one during the shot (reactive correction in Play)",n,mn,mx)) end
    local rev,last=0,0 for i2=2,#cams do local y1=math.deg(math.atan2(cams[i2-1][2].X,cams[i2-1][2].Z)) local y2=math.deg(math.atan2(cams[i2][2].X,cams[i2][2].Z)) local dd=(y2-y1+180)%360-180
     if math.abs(dd)>1.5 then local sg=dd>0 and 1 or -1 if last~=0 and sg~=last then rev+=1 end last=sg end end
    if rev>=2 then fail("camwobble",string.format("%d | final camera yaw reverses direction %d times (hunting)",n,rev)) end end
   -- 0bx.2 fxjump (24.11.2026 "Zamki" 1:17, the bus re-rotated by 90 deg every frame and blinked in/out): every FX model/part keeps its
   -- orientation between neighbouring samples (< 25 deg, shot field spinOK={Name=true} or spinOK=true for planned spins/tumbles/rolls) and never vanishes for a
   -- sample and comes back (blink).
   if not skip.fxjump then for i2=2,#cams do local s0,s1=cams[i2-1][5],cams[i2][5] if s0 and s1 then
    for nm,cf in pairs(s0) do local cf2=s1[nm] if cf2 and not (sh.spinOK==true or (type(sh.spinOK)=="table" and sh.spinOK[nm])) then local _,ang=(cf.Rotation:Inverse()*cf2.Rotation):ToAxisAngle()
     if math.deg(ang)>25 then -- re-check on two neighbouring frames: a smooth fast swing turns < 20 deg per frame, a jump/flip turns more
      local function rot1(t1) P.apply(F,X,sh,t1) local fxr=workspace.MyFilm:FindFirstChild("FX") local o=fxr and fxr:FindFirstChild(nm) if not o then return nil end return o:IsA("Model") and o:GetPivot() or o.CFrame end
      local tm=cams[i2][3] local ca,cb=rot1(tm),rot1(tm+1/60) local fa=0 if ca and cb then local _,a2=(ca.Rotation:Inverse()*cb.Rotation):ToAxisAngle() fa=math.deg(a2) end
      if fa>20 then fail("fxjump",string.format("%d | FX %s jumps %.0f deg in ONE frame at t=%.2f (flip/re-rotation every frame)",n,nm,fa,tm)) break end end end end
    if i2<#cams and cams[i2+1][5] then for nm in pairs(s0) do if not s1[nm] and cams[i2+1][5][nm] then fail("fxjump",string.format("%d | FX %s disappears at t=%.2f and comes back",n,nm,cams[i2][3])) break end end end end end end
   if not skip.axis then local c=sh.cast or {} local A,B=c[1] and hrp[c[1]],c[2] and hrp[c[2]]
    if A and B then local n1,n2=c[1],c[2] if n1>n2 then n1,n2=n2,n1 A,B=B,A end local pa,pb=A[#A][1],B[#B][1] local cp=cams[#cams][1]
     local side=((pb-pa):Cross(cp-pa)).Y>0 and 1 or -1 local key=n1.."|"..n2
     if axisPrev and axisPrev.loc==sh.loc and axisPrev.key==key and axisPrev.side~=side and not sh.axisOK then fail("axis",string.format("%d | camera crossed the line %s vs shot %d (same place); keep one side or set axisOK",n,key,axisPrev.n)) end
     axisPrev={loc=sh.loc,key=key,side=side,n=n} elseif axisPrev and axisPrev.loc~=sh.loc then axisPrev=nil end end
   -- 0bw.2b: every character named in facing={{who,target}} (a conversation / reaction pair) has its head inside the 9:16 crop
   -- (x 0.08..0.92, y 0.05..0.62 = above captions) at start, middle and end; 'Zguba' 86/88: Kazio slid out of the crop
   if not skip.pairin and sh.facing and not sh.insert then local cam=workspace.CurrentCamera local seenP={}
    for _,t in ipairs({0.05,sh.d*0.5,sh.d-0.05}) do P.apply(F,X,sh,t) local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
     for _,fp in ipairs(sh.facing) do for _,nm in ipairs({fp[1],type(fp[2])=="string" and fp[2] or nil}) do local m=X.get(F,nm) local hd=m and m:FindFirstChild("Head")
      if hd and hd.Position.Y>-500 then local v,on=cam:WorldToViewportPoint(hd.Position) local x,y=(v.X-x0)/cw,v.Y/vs.Y
       if (not on or x<0.08 or x>0.92 or y<0.05 or y>0.62) and not seenP[nm] then seenP[nm]=true fail("pairin",string.format("%d | %s head at x %.2f y %.2f of the 9:16 crop t=%.2f (want x .08-.92, y .05-.62)",n,nm,x,y,t)) end end end end end end
   if not (skip.oars and skip.upattr) then P.apply(F,X,sh,sh.d*0.5) local hands={}
    for _,nm in ipairs(sh.cast or {}) do local m=X.get(F,nm) if m and m:GetPivot().Y>-800 then for _,hn in ipairs({"LeftHand","RightHand"}) do local h=m:FindFirstChild(hn) if h then hands[#hands+1]=h.Position end end end end
    local function near(p) local bb=1e9 for _,h in ipairs(hands) do bb=math.min(bb,(h-p).Magnitude) end return bb end
    local fx=workspace.MyFilm:FindFirstChild("FX")
    if fx then for _,m in ipairs(fx:GetChildren()) do if m:IsA("Model") then
     if not skip.oars and m.Name:match("^Wiosl") then for _,q in ipairs(m:GetChildren()) do if q:IsA("BasePart") and q.Name:match("^Rek") and q.Position.Y>-500 and near(q.Position)>0.4 then fail("oars",string.format("%d | %s.%s handle %.2f studs from the nearest hand",n,m.Name,q.Name,near(q.Position))) end end end
     if not skip.upattr and not m:GetAttribute("UpL") and not m:GetAttribute("NoUp") and m:FindFirstChildWhichIsA("MeshPart",true) then local cf,sz=m:GetBoundingBox()
      if cf.Position.Y>-500 and #hands>0 and near(cf.Position)<=math.max(sz.X,sz.Y,sz.Z)/2+0.3 and not G._upOnce[m.Name] then G._upOnce[m.Name]=true fail("upattr",string.format("%d | held mesh %s has no UpL (local up axis): set UpL on its SOURCE in <film>Props (pool clones inherit it); reported once per prop",n,m.Name)) end end end end end end
  end end end) end
 -- 28.11.2026: preflight tokens one flag each; furn:<who>@<seat> dropped when <who> sat / lay / was carried in that shot (seen by the shots pass)
 for _,l in ipairs(pfLines) do local n,toks=l:match("^(%d+):%s*(.*)$")
  if not n then fail("preflight",l) else n=tonumber(n) for tok in toks:gmatch("[^,]+") do tok=tok:gsub("^%s+",""):gsub("%s+$","")
   local who,on=tok:match("^furn:([^@]+)@(.+)$") local ps=who and poseIn[n] and poseIn[n][who]
   if not (ps and (ps=="carried" or seatLike(on))) then fail("preflight",n..": "..tok) end end end end
 -- 0bv (23.11.2026 "Pocztowka": cake invisible, crocodile loaded late, text vanished, pen through the card, phone held wrong, hair skin showing)
 do local MF=workspace.MyFilm
  -- hidden: textured MeshPart in a set with Transparency 1 and no deliberate-hide marker (BZHide tag / HideOK attr)
  if not skip.hidden then try("hidden",function() local CS=game:GetService("CollectionService") local roots={} for _,c in ipairs(MF:GetChildren()) do if c.Name~="Cast" and c.Name~="FX" then roots[#roots+1]=c end end
   local pk=SS:FindFirstChildWhichIsA("Folder") for _,f in ipairs(SS:GetChildren()) do if f.Name:match("ParkSets$") then for _,c in ipairs(f:GetChildren()) do roots[#roots+1]=c end end end
   for _,r in ipairs(roots) do for _,p in ipairs(r:GetDescendants()) do if p:IsA("MeshPart") and p.Transparency>=0.99 and p.TextureID~="" and p.Position.Y>-500 and not p:GetAttribute("HideOK") then
    local x,ok=p,false while x and x~=MF do if CS:HasTag(x,"BZHide") or x:GetAttribute("HideOK") then ok=true break end x=x.Parent end
    if not ok then fail("hidden",p:GetFullName():sub(17).." textured MeshPart is invisible (Transparency 1)") end end end end end) end
  -- hairskull: rays from the upper hemisphere onto the head of every character with a Hat; first hit = Head skin > 20% = hair too small (skin shows)
  if not skip.hairskull then try("hairskull",function() for _,m in ipairs(MF.Cast:GetChildren()) do local hd=m:FindFirstChild("Head") local hat=false local parts={hd}
    for _,ac in ipairs(m:GetChildren()) do if ac:IsA("Accessory") and ac:FindFirstChild("Handle") then parts[#parts+1]=ac.Handle if ac.AccessoryType==Enum.AccessoryType.Hat then hat=true elseif ac.AccessoryType==Enum.AccessoryType.Hair then parts.hair=true end end end
    if hd and hat and parts.hair then parts.hair=nil local sv={} for _,p in ipairs(parts) do sv[p]=p.CanQuery p.CanQuery=true end local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Include rp.FilterDescendantsInstances=parts
     -- bands of elevation; measured on "Pocztowka" Leon: too-small hair = 6/16 skin hits at 10 and 25 deg (sides/back), fixed hair = 0
     local c=hd.Position local cf=hd.CFrame local worst,wel=0,0 for el=10,85,15 do local skin,tot=0,0 for az=0,345,15 do local e,z=math.rad(el),math.rad(az) local dir=cf:VectorToWorldSpace(V(math.cos(e)*math.sin(z),math.sin(e),math.cos(e)*math.cos(z)))
      -- skip the face (front, low elevation): the face is meant to be bare
      if not (el<55 and math.cos(z)<-0.5) then local r=workspace:Raycast(c+dir*3,-dir*3,rp) tot+=1 if r and r.Instance==hd then skin+=1 end end end
      if tot>0 and skin/tot>worst then worst=skin/tot wel=el end end
     for p,v in pairs(sv) do p.CanQuery=v end
     if worst>0.2 then fail("hairskull",string.format("%s | %d%% of rays at %d deg elevation hit bare head under hat+hair (scale hair up, 0bv.3)",m.Name,math.floor(100*worst),wel)) end end end end) end
  -- per shot: lateload, textstay, tooltip, phoneear
  if not skip.bushots then try("bushots",function()
   if not _G.PRELOADED and not skip.lateload then fail("lateload","no _G.PRELOADED: call Gates.preload({store folders}) in P.warm before takes (0bv.1)") end
   local function fxRoot() return MF:FindFirstChild("FX") end
   local function texts() local r={} local fx=fxRoot() if fx then for _,g in ipairs(fx:GetDescendants()) do if g:IsA("TextLabel") and g.Visible and g:FindFirstAncestorOfClass("SurfaceGui") then local s=g:FindFirstAncestorWhichIsA("BasePart") if s and s.Position.Y>-500 then r[g:GetFullName()]=utf8.len(g.Text) or #g.Text end end end end return r end
   -- 0bx2 onsurface (24.11.2026 "Prezent": kartka w stole, prezent w ladzie, cenowka nad lada): a STATIC FX prop that is not in a hand
   -- must rest on the surface under it: bottom - surface in -0.08..+0.12. Checked at the shot end. Shot field surfOK={Name=true} = planned (flying, hanging).
   local cq={} if not skip.onsurface then for _,p in ipairs(MF:GetDescendants()) do if p:IsA("BasePart") and not p.CanQuery then cq[p]=true p.CanQuery=true end end end
   local function bottomOf(m) local mn,sx,sz,cx,cz,np=1e9,0,0,0,0,0 for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and p.Transparency<0.95 then local s=p.Size/2 local c=p.CFrame
     local ey=math.abs(c.RightVector.Y)*s.X+math.abs(c.UpVector.Y)*s.Y+math.abs(c.LookVector.Y)*s.Z mn=math.min(mn,c.Y-ey) np+=1 cx+=c.X cz+=c.Z sx=math.max(sx,p.Size.Magnitude) end end
     if np==0 then return nil end return mn,cx/np,cz/np,sx,np end
   local function onsurf(n,sh,fx,st75) local ok=sh.surfOK or {} if ok==true then return end
    local hands={} for _,c in ipairs(MF.Cast:GetChildren()) do for _,hn in ipairs({"LeftHand","RightHand"}) do local h=c:FindFirstChild(hn) if h and h.Position.Y>-500 then hands[#hands+1]=h end end end
    local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude rp.FilterDescendantsInstances={fx,MF:FindFirstChild("Cast")}
    for _,m in ipairs(fx:GetChildren()) do if not ok[m.Name] and st75[m] and (m:GetPivot().Position-st75[m]).Magnitude<0.02 then
     local bot,cx,cz,sx,np=bottomOf(m) if bot and bot>-500 and sx>0.3 and sx<12 then local held=false
      -- held = a hand really touches the prop (hand box grown by 0.15), not just "a hand is near"
      local op=OverlapParams.new() op.FilterType=Enum.RaycastFilterType.Include op.FilterDescendantsInstances={m}
      local mq={} for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and not p.CanQuery then mq[p]=true p.CanQuery=true end end
      for _,hp in ipairs(hands) do if #workspace:GetPartBoundsInBox(hp.CFrame,hp.Size+Vector3.new(0.3,0.3,0.3),op)>0 then held=true break end end
      for p in pairs(mq) do p.CanQuery=false end
      -- a held prop may float (lifted in the hand), but nothing may sink into the furniture under it, held or not
      do local r=workspace:Raycast(Vector3.new(cx,bot+1.0,cz),Vector3.new(0,-2.6,0),rp)
       if r and r.Instance.Transparency<0.95 then local gap=bot-r.Position.Y
        if (gap>0.12 and not held) or gap<-0.08 then fail("onsurface",string.format("%d | %s bottom %.2f %s %s (want -0.08..+0.12; surfOK={%s=true} if planned)",n,m.Name,math.abs(gap),gap>0 and "above" or "inside",r.Instance.Name,m.Name)) end end end end end end end
   -- onsurface for MOVING ground models (01.12.2026 "Pionek": the taxi drove 1.13 studs inside the tiles in 5 shots; the static check
   -- above skipped it because it moves, and `heading` only tests its direction). Every FX model with attribute Front (vehicles,
   -- animals, carts - the same models `heading` tests) or Ground=true is tested at the middle and the end of the shot:
   -- lowest visible part (tyres, paws) inside the surface by > 0.08 = fail; hovering 0.12..3 above it = fail (higher = flying, not tested).
   -- Ray starts 3 studs above the bottom, so a model sunk deep still finds the surface. surfOK={Name=true} = planned.
   local function onmove(n,sh,fx,f) local ok=sh.surfOK or {} if ok==true then return end
    local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude rp.FilterDescendantsInstances={fx,MF:FindFirstChild("Cast")}
    -- rawget: FilmPlay gives every shot a default surfOK table whose __index waives all FX models without a child "P";
    -- for moving ground models only an explicitly written surfOK={Name=true} counts
    for _,m in ipairs(fx:GetChildren()) do if m:IsA("Model") and not rawget(ok,m.Name) and (m:GetAttribute("Front")~=nil or m:GetAttribute("Ground")) and not m:GetAttribute("Held") then
     local bot,cx,cz,sx,np=bottomOf(m) if bot and bot>-500 then
      local r=workspace:Raycast(Vector3.new(cx,bot+3,cz),Vector3.new(0,-9,0),rp)
      if r and r.Instance.Transparency<0.95 then local gap=bot-r.Position.Y
       if gap<-0.08 or (gap>0.12 and gap<3) then fail("onsurface",string.format("%d | moving %s bottom %.2f %s %s at %d%% of the shot (want -0.08..+0.12: place it by its measured lowest part, not by the bbox centre; surfOK={%s=true} if planned)",n,m.Name,math.abs(gap),gap>0 and "above" or "inside",r.Instance.Name,math.floor(f*100),m.Name)) end end end end end end
   for n=a,b do local sh=all[n] if sh and sh.d>0 then P.prep(F,X,sh) local tmid local st75={}
    for i,f in ipairs({0,0.25,0.5,0.75,1}) do P.apply(F,X,sh,sh.d*f) local fx=fxRoot()
     if f==0.5 then tmid=texts() end
     if (f==0.5 or f==1) and fx and not skip.onsurface then onmove(n,sh,fx,f) end
     if f==0.75 and fx then for _,m in ipairs(fx:GetChildren()) do st75[m]=m:GetPivot().Position end end
     if f==1 and fx and not skip.onsurface then onsurf(n,sh,fx,st75) end
     if f==1 and tmid and not sh.textOut then local te=texts() for k,v in pairs(tmid) do if v>0 and (te[k] or 0)<v then fail("textstay",string.format("%d | text %s shrinks %d -> %d chars at the end (textOut=true if planned)",n,k:match("[^%.]+%.[^%.]+%.[^%.]+$") or k,v,te[k] or 0)) end end end
     if fx then for _,m in ipairs(fx:GetChildren()) do
      if _G.PRELOADED and not skip.lateload and f==0 then for _,p in ipairs(m:GetDescendants()) do if p:IsA("MeshPart") and p.Transparency<1 and p.Position.Y>-500 and p.MeshId~="" and not _G.PRELOADED[p.MeshId] then fail("lateload",string.format("%d | %s mesh %s not preloaded",n,m.Name,p.MeshId)) break end end end
      -- tooltip: writing tools (model with TipL attribute, or named Dlugopis/Pen/Pedzel/Kreda/Olowek) must not pass through any other FX part or set part
      local nm=m.Name:lower() if m:GetAttribute("TipL") or nm:find("dlugopis") or nm:find("pen") or nm:find("pedzel") or nm:find("kreda") or nm:find("olowek") then
       local op=OverlapParams.new() op.FilterType=Enum.RaycastFilterType.Exclude op.FilterDescendantsInstances={m,MF:FindFirstChild("Cast")}
       for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and p.Transparency<1 then local h=workspace:GetPartsInPart(p,op) local bad=nil for _,q in ipairs(h) do if q.Transparency<1 and q.Size.Magnitude<40 then bad=q break end end
        if bad then fail("tooltip",string.format("%d | %s.%s passes through %s t=%.2f",n,m.Name,p.Name,bad:GetFullName():sub(17,70),sh.d*f)) break end end end end end end
     -- phoneear: parts with attribute Phone=true (set by the helper) must sit at an ear (<=0.45) with a hand on them (<=0.9)
     if (f==0 or f==1) then for _,ph in ipairs((fx and fx:GetDescendants()) or {}) do if ph:IsA("BasePart") and ph:GetAttribute("Phone") and ph.Position.Y>-500 then local best,hand=1e9,1e9
      for _,c in ipairs(MF.Cast:GetChildren()) do local hd=c:FindFirstChild("Head") if hd and hd.Position.Y>-500 then for s=-1,1,2 do best=math.min(best,(ph.Position-(hd.Position+hd.CFrame.RightVector*s*hd.Size.X/2)).Magnitude) end
       for _,hn in ipairs({"LeftHand","RightHand"}) do local h=c:FindFirstChild(hn) if h then hand=math.min(hand,(h.Position-ph.Position).Magnitude) end end end end
      if best>0.45 or hand>0.9 then fail("phoneear",string.format("%d | phone %.2f from nearest ear, %.2f from nearest hand t=%.2f",n,best,hand,sh.d*f)) end end end end
    end end end
   for p in pairs(cq) do p.CanQuery=false end end) end
 end
 -- 0bj (21.11.2026, "Golebie"): flat, react, soil, hair, offplan -- rules that existed only as text are now code
 -- shot fields: flatOK=true, reactOK={Name=true}, uses={"ModelName"} (off-plan model allowed in this shot), fly=true (planned camera flight)
 do
  local MF=workspace.MyFilm local saved={}
  local function qOn() for _,p in ipairs(MF:GetDescendants()) do if p:IsA("BasePart") and not p:IsDescendantOf(MF.Cast) and not p.CanQuery then saved[p]=true p.CanQuery=true end end end
  local function qOff() for p in pairs(saved) do if p.Parent then p.CanQuery=false end end saved={} end
  -- 02.12.2026: a part counts as textured only with a VISIBLE pattern: a Texture/SurfaceAppearance child or a MaterialVariant WITH a ColorMap
  -- (a normal-map-only variant is invisible in interior light - tested on COS walls, "Zyrafa")
  local function texOK(p) if p:FindFirstChildWhichIsA('Texture') or p:FindFirstChildWhichIsA('SurfaceAppearance') then return true end
   if p.MaterialVariant~='' then local v=game:GetService('MaterialService'):FindFirstChild(p.MaterialVariant,true) return v~=nil and v:IsA('MaterialVariant') and v.ColorMap~='' end return false end
  local FLATMAT={[Enum.Material.SmoothPlastic]=true,[Enum.Material.Plastic]=true,[Enum.Material.Concrete]=true,[Enum.Material.Plaster]=true} -- 28.11.2026 ("Sedzia"): gladki tynk korytarza tez liczy sie jako plaska sciana
  -- hair under hats (0bj.1)
  if not skip.hair then try("hair",function()
   local roots={MF.Cast} local AL=SS:FindFirstChild("AssetLibrary") if AL and AL:FindFirstChild("Characters") then roots[#roots+1]=AL.Characters end
   for _,r in ipairs(roots) do for _,m in ipairs(r:GetDescendants()) do if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then
    -- 01.12.2026 ("Setny raz" 0:36): an OPEN headwear (wreath, flower crown, headband, earmuffs, bow, tiara, halo, ears) does not cover
    -- the skull, so hair shrunk "for the hat" sits INSIDE the head. Open headwear = name keyword or attribute OpenHat=true (model or accessory):
    -- such a character must keep FULL-SIZE hair (no HairFixed); only a closed hat/cap/helmet needs the shrink.
    local OPENKW={"crown","wreath","wianek","headband","band","opaska","earmuff","nausznik","bow","kokard","tiara","halo","flower","daisy","clip","spink","ears","horn","antler","glasses","goggle"}
    local hat,hair,open=false,nil,m:GetAttribute("OpenHat")==true
    for _,ac in ipairs(m:GetChildren()) do if ac:IsA("Accessory") then
      if ac.AccessoryType==Enum.AccessoryType.Hat then local nm=ac.Name:lower() local op=ac:GetAttribute("OpenHat")==true for _,k in ipairs(OPENKW) do if nm:find(k,1,true) then op=true end end if op then open=true else hat=true end
      elseif ac.AccessoryType==Enum.AccessoryType.Hair then hair=ac end end end
    local hh=hair and hair:FindFirstChild("Handle") local hd=m:FindFirstChild("Head")
    local fixed=m:GetAttribute("HairFixed") or (hh and hh:GetAttribute("HairFixed"))
    if hat and hair and not fixed then fail("hair",m:GetFullName():sub(11).." has Hat+Hair without HairFixed (0bj.1)") end
    if open and not hat and hair and fixed then fail("hair",m:GetFullName():sub(11).." has OPEN headwear (wreath/band) but hair shrunk with HairFixed = hair inside the head; restore full hair size") end
    -- no closed hat: the top of the hair handle must reach the top of the skull (shrunk or sunk hair = bald crown / strands inside the face)
    if hh and hd and not hat then local top=hd.CFrame:PointToObjectSpace(hh.Position).Y+hh.Size.Y/2
      if top<hd.Size.Y*0.5-hd.Size.Y*0.08 then fail("hair",string.format("%s hair top %.2f below the skull top %.2f with no closed hat (hair inside the head) - full hair size / other hair",m:GetFullName():sub(11),top,hd.Size.Y*0.5)) end end
    end end end end) end
  -- hairshrunk (28.11.2026 "Skok" 2:05): hair shrunk for a hat/cap that was later removed sinks into the head. A character WITHOUT a hat:
  -- its hair handle must not be smaller than HairOrig (set when the hair is scaled for a hat) nor smaller, relative to the head, than the same
  -- hair accessory on another hatless cast model (MamaK vs Mama). Fix: restore h.Size=HairOrig when the hat goes (postacie 0ch.1).
  if not skip.hairshrunk then try("hairshrunk",function()
   local HAIR=Enum.AccessoryType.Hair local ref={}
   local function hatOf(m) for _,ac in ipairs(m:GetChildren()) do if ac:IsA("Accessory") and ac.AccessoryType~=HAIR and ac.AccessoryType~=Enum.AccessoryType.Face then local h=ac:FindFirstChild("Handle") if h and ac.AccessoryType==Enum.AccessoryType.Hat then return true end end end return false end
   for _,m in ipairs(MF.Cast:GetChildren()) do local hd=m:FindFirstChild("Head") if hd and not hatOf(m) then for _,ac in ipairs(m:GetChildren()) do if ac:IsA("Accessory") and ac.AccessoryType==HAIR then local h=ac:FindFirstChild("Handle") if h then
     local mid=(h:IsA("MeshPart") and h.MeshId) or ((h:FindFirstChildOfClass("SpecialMesh") or {}).MeshId) or ac.Name local r=h.Size.Magnitude/hd.Size.Magnitude
     ref[#ref+1]={mid,r,m.Name} end end end end end
   for _,m in ipairs(MF.Cast:GetChildren()) do local hd=m:FindFirstChild("Head") if hd and not hatOf(m) then for _,ac in ipairs(m:GetChildren()) do if ac:IsA("Accessory") and ac.AccessoryType==HAIR then local h=ac:FindFirstChild("Handle") if h then
     local orig=h:GetAttribute("HairOrig") or ac:GetAttribute("HairOrig") local r=h.Size.Magnitude/hd.Size.Magnitude
     if typeof(orig)=="Vector3" and h.Size.Magnitude<orig.Magnitude*0.97 then fail("hairshrunk",string.format("%s | %s is %.0f%% of HairOrig but the character has no hat (restore h.Size=HairOrig)",m.Name,ac.Name,100*h.Size.Magnitude/orig.Magnitude))
     else local mid=(h:IsA("MeshPart") and h.MeshId) or ((h:FindFirstChildOfClass("SpecialMesh") or {}).MeshId) or ac.Name
      -- only variants of the SAME character (Mama / MamaK / Mama2): one name is a prefix of the other, same hair mesh
      for _,q in ipairs(ref) do if q[1]==mid and q[3]~=m.Name and (m.Name:sub(1,#q[3])==q[3] or q[3]:sub(1,#m.Name)==m.Name) and r<q[2]*0.97 then
        fail("hairshrunk",string.format("%s | %s is %.0f%% of the same hair on %s (relative to head) and has no hat = hair sunk into the head",m.Name,ac.Name,100*r/q[2],q[3])) break end end end end end end end end end) end
  qOn()
  local ok0,e0=pcall(function()
   -- tree soil mounds above ground (0bj.2)
   if not skip.soil then try("soil",function() local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude
    for _,s in ipairs(MF:GetDescendants()) do if s:IsA("BasePart") and s.Name=="Soil" then local mdl=s:FindFirstAncestorOfClass("Model") or s
     rp.FilterDescendantsInstances={mdl,MF.Cast} local r=workspace:Raycast(s.Position+V(0,2,0),V(0,-400,0),rp)
     if r and s.Position.Y-r.Position.Y>0.2 then fail("soil",string.format("%s soil centre %.2f above ground (0bj.2)",mdl:GetFullName():sub(17),s.Position.Y-r.Position.Y)) end end end end) end
   -- 0bx (24.11.2026, "Gwiazdy"): terrain slab over the set ground + props sunk into / floating above the ground
   -- opt.groundOK={ModelName=true} for deliberate cases
   if not skip.groundlvl then try("groundlvl",function()
    local SKIPN={Cast=true,FX=true,Code=true,Ticker=true,Card=true,Niebo=true,NocneNiebo=true,Deszcz=true,Chmury=true}
    local grounds={workspace.Terrain} local gok=opt.groundOK or {}
    local rpT=RaycastParams.new() rpT.FilterType=Enum.RaycastFilterType.Include rpT.FilterDescendantsInstances={workspace.Terrain}
    for _,p in ipairs(MF:GetDescendants()) do if p:IsA("BasePart") and p.Size.X*p.Size.Z>400 and math.abs(p.CFrame.UpVector.Y)>0.99 and p.Size.Y<4 then local top=p.Position.Y+p.Size.Y/2
     if top>-2 and top<4 then grounds[#grounds+1]=p local worst=0
      for _,o in ipairs({V(0,0,0),V(0.3,0,0.3),V(-0.3,0,-0.3)}) do local q=p.CFrame:PointToWorldSpace(V(o.X*p.Size.X,0,o.Z*p.Size.Z)) local r=workspace:Raycast(V(q.X,top+60,q.Z),V(0,-120,0),rpT) if r and r.Position.Y-top>worst then worst=r.Position.Y-top end end
      if worst>0.05 then fail("groundlvl",string.format("terrain covers ground part %s by %.2f (top %.2f) -> lower/carve the terrain",p:GetFullName():sub(17),worst,top)) end end end end
    local rpG=RaycastParams.new() rpG.FilterType=Enum.RaycastFilterType.Include rpG.FilterDescendantsInstances=grounds
    local agg={}
    local function chk(m) if gok[m.Name] then return end local cf,sz if m:IsA("Model") then cf,sz=m:GetBoundingBox() else cf,sz=m.CFrame,m.Size end
     if sz.X>60 or sz.Z>60 or sz.Y<0.5 or (m:IsA("BasePart") and sz.X*sz.Z>400) then return end
     if m:FindFirstChild("Soil",true) or m:FindFirstChild("Trunk",true) or m:FindFirstChild("Roots",true) then return end -- trees: roots below ground by design, see soil gate
     local bot=cf.Position.Y-sz.Y/2 local o=V(cf.Position.X,cf.Position.Y+sz.Y/2+40,cf.Position.Z) local r
     for _=1,6 do r=workspace:Raycast(o,V(0,-200,0),rpG) if r and r.Instance:IsDescendantOf(m) then o=r.Position-V(0,0.02,0) else break end end -- own floors are not the ground
     if not r then return end
     local g=r.Position.Y local k
     if g-bot>0.3 and g<cf.Position.Y+sz.Y/2 then k=string.format("sunk %.2f",g-bot) elseif bot-g>0.3 and bot-g<3 then k=string.format("floats %.2f",bot-g) end
     if k then local key=(m.Parent and m.Parent.Name or "").."/"..m.Name agg[key]=agg[key] or {0,k} agg[key][1]+=1 end end
    -- recursive (24.11.2026: chairs at MyFilm.Ulica.Historia.Boisko.Krzeslo0 were 3 levels deep and were never checked):
    -- a small model (<= 60 studs wide) is one object -> check it, do not go inside; folders and big container models -> go inside
    local function walk(node,depth) if depth>6 then return end
     for _,c in ipairs(node:GetChildren()) do
      if c:IsA("Folder") then walk(c,depth+1)
      elseif c:IsA("Model") then local ok,_,sz=pcall(function() return c:GetBoundingBox() end)
       if ok and sz.X<=60 and sz.Z<=60 then chk(c) else walk(c,depth+1) end end end end -- loose parts (signs, trims) are not checked: too many deliberate floaters
    for _,set in ipairs(MF:GetChildren()) do if not SKIPN[set.Name] and (set:IsA("Model") or set:IsA("Folder")) then walk(set,1) end end
    for key,v in pairs(agg) do fail("groundlvl",string.format("%s x%d %s (bottom vs set ground/terrain; 0bx)",key,v[1],v[2])) end end) end
   -- per shot: flat surfaces (0bf.1), frontal reaction close-ups (0bi.4), off-plan models (0bj.4)
   if not (skip.flat and skip.react and skip.offplan) then try("look",function()
    local off={} for _,m in ipairs(MF:GetDescendants()) do if m:IsA("Model") and m:GetAttribute("OffPlan") then off[#off+1]=m end end
    local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude rp.FilterDescendantsInstances={MF.Cast,MF:FindFirstChild("FX") or MF.Cast}
    for n=a,b do local sh=all[n] if sh and sh.d>0 then P.prep(F,X,sh) local flatBad,reactBad,offBad=nil,nil,nil local farN,farP=nil,nil
     for _,u in ipairs({0.1,0.5,0.9}) do local t=sh.d*u P.apply(F,X,sh,t) local cam=workspace.CurrentCamera local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
      if not skip.flat and not sh.insert and not sh.flatOK and not flatBad then local hits={} local tot=0
       for i=0,8 do for j=0,15 do local ray=cam:ViewportPointToRay(x0+cw*(i+0.5)/9,vs.Y*(j+0.5)/16) local r=workspace:Raycast(ray.Origin,ray.Direction*2000,rp) tot+=1
        -- 01.12.2026 ("Setny raz": mountains = 900x1341 Grass blocks behind the town hall looked like green walls, FLATMAT missed them):
        -- a FAR HUGE primitive block (Part/WedgePart longer than 150 studs, not MeshPart/Terrain, > 120 studs away) counts whatever its material is
        -- (far houses of a wide crane shot are small parts and do not count).
        if r and not r.Instance:IsA('Terrain') and r.Instance.Transparency<0.9 and ((FLATMAT[r.Instance.Material] and not texOK(r.Instance)) or (r.Distance>120 and math.max(r.Instance.Size.X,r.Instance.Size.Y,r.Instance.Size.Z)>150 and not r.Instance:IsA('MeshPart') and not r.Instance:IsA('UnionOperation'))) then hits[r.Instance]=(hits[r.Instance] or 0)+1 if not FLATMAT[r.Instance.Material] then farN=(farN or 0)+1 farP=r.Instance end end end end
       for p,c in pairs(hits) do if c/tot>0.25 then flatBad=string.format("%d | %s (%s%s) fills %.0f%% of crop t=%.2f",n,p.Name,p.Material.Name,FLATMAT[p.Material] and "" or ", far backdrop block - use terrain / mesh hills / sky",c/tot*100,t) end end
       -- far backdrop blocks are summed (several mountain blocks, each under 25 %, filled 47 % of shot 9 in "Setny raz")
       if not flatBad and farN and farN/tot>0.25 then flatBad=string.format("%d | far backdrop blocks (%s ... %s) fill %.0f%% of crop t=%.2f - use terrain / mesh hills / sky",n,farP.Name,farP.Material.Name,farN/tot*100,t) end farN=nil end
      if not skip.react and not reactBad then for _,nm in ipairs(sh.cast or {}) do local m=MF.Cast:FindFirstChild(nm) local hd=m and m:FindFirstChild("Head")
       if hd and hd.Position.Y>-500 and not (sh.reactOK and sh.reactOK[nm]) then local c,on=cam:WorldToViewportPoint(hd.Position) local e=cam:WorldToViewportPoint(hd.Position+cam.CFrame.RightVector*hd.Size.X/2)
        local wfrac=math.abs(e.X-c.X)*2/cw if on and wfrac>0.45 then local dot=hd.CFrame.LookVector:Dot((cam.CFrame.Position-hd.Position).Unit) local cx=(c.X-x0)/cw
         if dot<0.9 or math.abs(cx-0.5)>0.15 then reactBad=string.format("%d | %s close-up (head %.0f%% of width) dot %.2f centre %.2f t=%.2f",n,nm,wfrac*100,dot,cx,t) end end end end end
      if not skip.offplan and not offBad then for _,m in ipairs(off) do local used=false for _,x in ipairs(sh.uses or {}) do if x==m.Name then used=true end end
       if not used then for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then local v,on=cam:WorldToViewportPoint(p.Position) if on and v.Z<3000 and v.X>x0 and v.X<x0+cw and v.Y>0 and v.Y<vs.Y then offBad=string.format("%d | off-plan model %s visible t=%.2f",n,m.Name,t) break end end end end end end
     end
     if flatBad then fail("flat",flatBad) end if reactBad then fail("react",reactBad) end if offBad then fail("offplan",offBad) end
    end end end) end
   -- 0bl (21.11.2026, "Golebie": "swiatlo i cienie sa slabe"): sun height/direction vs camera, day ambient, character shadow in frame
   -- shot fields: highsun=true (planned noon look), backlit=true (planned silhouette/backlight), shadowOK=true (no shadow needed)
   -- opt.ambMax (default 125 = OutdoorAmbient max channel 0..255 by day outdoors), opt.ambInMax (default 115 = Ambient)
   if not skip.sun then try("sun",function()
    local L=game:GetService("Lighting") local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude
    rp.FilterDescendantsInstances={MF.Cast,MF:FindFirstChild("FX") or MF.Cast}
    local per={} local ambSeen={} local hiSun={}
    for n=a,b do local sh=all[n] if sh and sh.d>0 and not sh.insert then P.prep(F,X,sh) P.apply(F,X,sh,sh.d*0.5)
     local sd=L:GetSunDirection() local ct=L.ClockTime
     if sd.Y>0.05 and ct>6 and ct<19 then
      local cam=workspace.CurrentCamera local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
      local who=nil for _,nm in ipairs(sh.cast or {}) do local m=MF.Cast:FindFirstChild(nm) if m and m:FindFirstChild("Head") and m.Head.Position.Y>-500 then local v,on=cam:WorldToViewportPoint(m.Head.Position) if on and v.X>x0 and v.X<x0+cw then who=m break end end end
      local probe=who and who.Head.Position or cam.CFrame.Position
      local sky=workspace:Raycast(probe+V(0,0.5,0),sd*600,rp)==nil and workspace:Raycast(probe+V(0,0.5,0),V(0,600,0),rp)==nil
      if sky then
       local elev=math.deg(math.asin(math.clamp(sd.Y,-1,1)))
       local lk=cam.CFrame.LookVector local lh=V(lk.X,0,lk.Z) local sh2=V(sd.X,0,sd.Z)
       local az=(lh.Magnitude>0.01 and sh2.Magnitude>0.01) and math.deg(math.acos(math.clamp((-lh.Unit):Dot(sh2.Unit),-1,1))) or 0
       if elev>60 and not sh.highsun then local k2=tostring(sh.L) hiSun[k2]=hiSun[k2] or {string.format("%s sun elevation %.0f deg > 60 (shadows hide under feet; ClockTime %.1f lat %.0f) in shots ",k2,elev,ct,L.GeographicLatitude),{}} table.insert(hiSun[k2][2],n) end
       if az>140 and not sh.backlit then fail("sun",string.format("%d | %s sun %.0f deg from behind camera = backlit faces (want 30..110)",n,tostring(sh.L),az)) end
       local key=tostring(sh.L) if not ambSeen[key] then ambSeen[key]=true local oa,am=L.OutdoorAmbient,L.Ambient
        local mo=math.max(oa.R,oa.G,oa.B)*255 local ma=math.max(am.R,am.G,am.B)*255
        if mo>(opt.ambMax or 125) then fail("ambient",string.format("%s OutdoorAmbient max %.0f > %d (washes shadows out)",key,mo,opt.ambMax or 125)) end
        if ma>(opt.ambInMax or 115) then fail("ambient",string.format("%s Ambient max %.0f > %d (washes shadows out)",key,ma,opt.ambInMax or 115)) end end
       -- shadow tip of the first visible cast member in wide shots (head < 15% of crop width)
       if who and not sh.shadowOK then local hd=who.Head local c=cam:WorldToViewportPoint(hd.Position) local e=cam:WorldToViewportPoint(hd.Position+cam.CFrame.RightVector*hd.Size.X/2)
        if math.abs(e.X-c.X)*2/cw<0.15 then local cf,sz=who:GetBoundingBox() local feet=cf.Position-V(0,sz.Y/2,0)
         local len=sz.Y/math.tan(math.rad(math.max(elev,5))) local tip=feet-sh2.Unit*len local v,on=cam:WorldToViewportPoint(tip)
         local inside=on and v.X>x0 and v.X<x0+cw and v.Y>0 and v.Y<vs.Y
         per[key]=per[key] or {0,0,{}} per[key][1]+=1 if inside then per[key][2]+=1 else local l=per[key][3] if #l<6 then l[#l+1]=n end end end end
      end
     end
    end end
    for _,h in pairs(hiSun) do local l=h[2] fail("sun",h[1]..(#l>12 and (l[1].."-"..l[#l].." ("..#l..")") or table.concat(l,","))) end
    for key,c in pairs(per) do if c[1]>=3 and c[2]/c[1]<0.5 then fail("shadow",string.format("%s character shadow in crop in %d/%d wide shots (< 50%%; e.g. shots %s) -> lower/turn the sun",key,c[2],c[1],table.concat(c[3],","))) end end
   end) end
  end)
  qOff() if not ok0 then fail("SKIPPED 0bj",tostring(e0):sub(1,160)) end
 end
 -- 0by (25.11.2026, przegląd bramek; użytkownik: „Tak, wszystkie 12”): bodyfurn, textsize, posejump, framing, offcast, void,
 -- crowdgap, vehpath, hairEyes, bodyprop (upright / mouthprop / headprop / leanover), hook (+ rytm zbliżeń). Gates listed in
 -- opt.warnGates (default textsize, framing, void, hairEyes until tuned on a real film) print WARN lines that do not block;
 -- opt.strict=true turns them into failures. Shot fields to accept a planned case: jumpOK / tpOK={Name=true} / fallOK,
 -- frameOK / lowOK, textOK, offOK, voidOK, crowdOK, pathOK, hairOK, uprightOK, furnOK={Name=true}, over={{who,target}}.
 if not skip.more then try("more",function()
  local WG=opt.warnGates or {textsize=true,framing=true,hairEyes=true,hairchest=true} -- 28.11.2026 ("Sedzia"): void blokuje
  local seen={}
  local function flag(g,msg,dk) if skip[g] then return end if dk then if seen[g..dk] then return end seen[g..dk]=true end
   if WG[g] and not opt.strict then if #warns<200 then warns[#warns+1]=g.." | "..msg end else fail(g,msg) end end
  local cam=workspace.CurrentCamera
  local castF=workspace.MyFilm:FindFirstChild("Cast") local tlum=workspace.MyFilm:FindFirstChild("Tlum") local fxr=workspace.MyFilm:FindFirstChild("FX")
  local function crop() local vs=cam.ViewportSize local cw=vs.Y*9/16 return (vs.X-cw)/2,cw,vs.Y end
  local function inCrop(p) local v,on=cam:WorldToViewportPoint(p) local x0,cw,H=crop() return on and v.X>=x0 and v.X<=x0+cw and v.Y>=0 and v.Y<=H, v end
  local exParams=RaycastParams.new() exParams.FilterType=Enum.RaycastFilterType.Exclude
  do local ex={} if castF then ex[#ex+1]=castF end if tlum then ex[#ex+1]=tlum end if fxr then ex[#ex+1]=fxr end exParams.FilterDescendantsInstances=ex end
  local function rootPos(m) local h=m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart return h and h.Position or m:GetPivot().Position end
  local function visCast(sh) local r={} for _,nm in ipairs(sh.cast or {}) do local m=X.get(F,nm) if m and m:GetPivot().Y>-800 and m:FindFirstChild("Head") then r[#r+1]={nm,m} end end return r end
  local function others(sh) local inc={} for _,nm in ipairs(sh.cast or {}) do inc[nm]=true end local r={}
   for _,fo in ipairs({castF,tlum}) do if fo then for _,m in ipairs(fo:GetChildren()) do if m:IsA("Model") and not inc[m.Name] and m:FindFirstChildWhichIsA("Humanoid") and m:GetPivot().Y>-800 then r[#r+1]=m end end end end return r end
  local function relRot(m) local h=m:FindFirstChild("HumanoidRootPart") if not h then return {},nil end local o={} for _,p in ipairs(m:GetChildren()) do if p:IsA("BasePart") and p~=h then o[p.Name]=h.CFrame:ToObjectSpace(p.CFrame) end end return o,h.Position end
  local function ang(c1,c2) local _,a1=(c1.Rotation:Inverse()*c2.Rotation):ToAxisAngle() return math.deg(math.abs(a1)) end
  local function seated(m) local ul=m:FindFirstChild("LeftUpperLeg") or m:FindFirstChild("RightUpperLeg") return m:GetAttribute("Seated") or (ul and ul.CFrame.UpVector.Y<0.6) end
  -- furniture for bodyfurn, containers / mouth props for bodyprop (collected once)
  local FURNK={"stol","desk","biurk","table","lada","counter","lozk","bed","komod","szafk","blat"}
  local CONTK={"garnek","pot","kubek","cup","mug","wiadr","bucket","sloik","jar","wazon","vase","doniczk","szklank","glass"}
  local MOUTHK={"megafon","mikrofon","gwizdek","megaphone","microphone","whistle"}
  -- 0bz (25.11.2026): screens / clocks upright, pillows, cloth props
  local SCREENK={"laptop","komputer","monitor","telewiz","budzik","zegar","clock","alarm"}
  local PILLK={"poduszk","pillow"}
  local CLP={"poszewk","^koc$","^koc[%W_%d]","koldr","kołdr","worek","recznik","ręcznik","szal","material","blanket","quilt","towel","sack"}
  local function kwp(nm,list) nm=string.lower(nm) for _,k in ipairs(list) do if nm:find(k) then return true end end return false end
  local function kw(nm,list) nm=string.lower(nm) for _,k in ipairs(list) do if nm:find(k,1,true) then return true end end return false end
  local furn,cont,mouth={},{},{}
  for _,m in ipairs(workspace.MyFilm:GetDescendants()) do if m:IsA("Model") and not (castF and m:IsDescendantOf(castF)) then
   if kw(m.Name,FURNK) and not m:FindFirstAncestorWhichIsA("Model") or (kw(m.Name,FURNK) and m.Parent and not kw(m.Parent.Name,FURNK)) then for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then furn[#furn+1]=p end end end
   if kw(m.Name,CONTK) or kw(m.Name,SCREENK) or string.lower(m.Name):match("^tv") then cont[#cont+1]=m end if kw(m.Name,MOUTHK) then mouth[#mouth+1]=m end end end
  local fq={} for _,p in ipairs(furn) do fq[p]=p.CanQuery p.CanQuery=true end
  local pillows={} for _,p in ipairs(workspace.MyFilm:GetDescendants()) do if p:IsA("BasePart") and not (castF and p:IsDescendantOf(castF)) and (kw(p.Name,PILLK) or (p.Parent and kw(p.Parent.Name,PILLK))) then pillows[#pillows+1]=p end end
  -- cloth (0bt.5, rekwizyty 6): a quilt / blanket / pillowcase / towel / sack built from a Block part
  for _,p in ipairs(workspace.MyFilm:GetDescendants()) do if p:IsA("Part") and p.Shape==Enum.PartType.Block and p.Transparency<1 and p.Position.Y>-500 and not (castF and p:IsDescendantOf(castF)) and not p:FindFirstChildWhichIsA("SpecialMesh") then
    if kwp(p.Name,CLP) or (p.Parent and p.Parent:IsA("Model") and kwp(p.Parent.Name,CLP)) then flag("cloth",p:GetFullName():sub(17).." is a Block part (cloth = mesh from Packs / generate_mesh fitted by code, 0bt.5)","c"..p:GetFullName()) end end end
  local furnP=RaycastParams.new() furnP.FilterType=Enum.RaycastFilterType.Include furnP.FilterDescendantsInstances=furn
  local function mainPart(m) local best,bv=nil,0 for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and p.Transparency<1 then local v=p.Size.X*p.Size.Y*p.Size.Z if v>bv then best,bv=p,v end end end return best end
  local starts={} do local acc=0 for n2=1,P.NSHOT do starts[n2]=acc local s2=all[n2] if s2 and s2.d then acc+=s2.d end end end
  local closePrev=false local nClose,nAll=0,0
  local ok3,e3=pcall(function()
  for n=a,b do local sh=all[n] if sh and sh.d>0 then seen={} P.prep(F,X,sh)
   -- posejump: consecutive frames at 6 times; a limb turning > 25 deg vs the root in 1/60 s, the root jumping > 3 studs in 1/60 s
   if not sh.jumpOK then for k=0,3 do local t=math.min(sh.d-1/60,sh.d*k/4+0.02)
     P.apply(F,X,sh,t) local A0={} for _,c in ipairs(visCast(sh)) do local r0,h0=relRot(c[2]) A0[c[1]]={r0,h0} end
     P.apply(F,X,sh,t+1/60)
     for _,c in ipairs(visCast(sh)) do local p0=A0[c[1]] if p0 then local r1,h1=relRot(c[2])
       if p0[2] and h1 and (h1-p0[2]).Magnitude>3 and not (sh.tpOK and sh.tpOK[c[1]]) then flag("posejump",string.format("%d | %s root jumps %.1f studs in one frame t=%.2f (tpOK={%s=true} if planned)",n,c[1],(h1-p0[2]).Magnitude,t,c[1]),"r"..c[1]) end
       for pn,cf in pairs(r1) do if p0[1][pn] then local d=ang(p0[1][pn],cf) if d>25 then flag("posejump",string.format("%d | %s %s turns %.0f deg in one frame t=%.2f (pose toggle / snap)",n,c[1],pn,d,t),"j"..c[1]) break end end end end end end
    if not sh.fallOK then local prevUp={} for i=0,8 do local t=sh.d*i/8 P.apply(F,X,sh,t) for _,c in ipairs(visCast(sh)) do local ut=c[2]:FindFirstChild("UpperTorso") if ut then local u=ut.CFrame.UpVector
       if prevUp[c[1]] then local d=math.deg(math.acos(math.clamp(u:Dot(prevUp[c[1]]),-1,1))) if d>30 then flag("posejump",string.format("%d | %s torso tilts %.0f deg between samples (1/8 of the shot) t=%.2f (lying down / standing up must blend >= 0.6 s, 0bt.1; fallOK=true for a planned fall)",n,c[1],d,t),"t"..c[1]) end end prevUp[c[1]]=u end end end end end
   -- vehpath: a moving model (Front attribute, not a creature) does not pass through the set (ground under it ignored)
   if not sh.pathOK and opt.sets then local list={} P.apply(F,X,sh,0) local p0={} for _,m in ipairs(tracked()) do if not m:GetAttribute("Creature") and not m:GetAttribute("Held") then p0[m]=m:GetPivot().Position end end
    P.apply(F,X,sh,sh.d) for m,q in pairs(p0) do if (m:GetPivot().Position-q).Magnitude>2 then list[#list+1]=m end end
    for k=0,7 do if #list==0 then break end P.apply(F,X,sh,sh.d*k/7) for _,m in ipairs(list) do local cf,sz=m:GetBoundingBox() local bot=cf.Position.Y-sz.Y/2
      for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and p.Transparency<1 then for _,h in ipairs(workspace:GetPartsInPart(p,overlapSets())) do
        local top=h.Position.Y+math.abs(h.CFrame.UpVector.Y)*h.Size.Y/2+math.abs(h.CFrame.RightVector.Y)*h.Size.X/2+math.abs(h.CFrame.LookVector.Y)*h.Size.Z/2
        if top>bot+0.35 then flag("vehpath",string.format("%d | %s drives through %s t=%.2f (pathOK=true if planned)",n,m.Name,h.Name,sh.d*k/7),"v"..m.Name) break end end end end end end end
   for _,fr in ipairs({0.1,0.5,0.9}) do local t=sh.d*fr P.apply(F,X,sh,t) local cp=cam.CFrame.Position local x0,cw,H=crop() local S=1920/H local vc=visCast(sh)
    -- framing (0u.1, 0r.1): wide shot of a standing person -> head top >= 15 %, feet <= 90 % of the crop; camera not below the chest
    if not sh.insert and not sh.frameOK then for _,c in ipairs(vc) do local m=c[2] local hd=m.Head local okc,vh=inCrop(hd.Position)
      if okc and not seated(m) then local e=cam:WorldToViewportPoint(hd.Position+cam.CFrame.RightVector*hd.Size.X/2) local hw=math.abs(e.X-vh.X)*2/cw
       local ut=m:FindFirstChild("UpperTorso")
       if hw<0.2 then local cf,sz=m:GetBoundingBox() local top=cam:WorldToViewportPoint(cf.Position+V(0,sz.Y/2,0)) local bo=cam:WorldToViewportPoint(cf.Position-V(0,sz.Y/2,0))
        if top.Y/H<0.15 or bo.Y/H>0.9 then flag("framing",string.format("%d | %s head top %.0f%% / feet %.0f%% of the crop (want >= 15 / <= 90) t=%.2f",n,c[1],100*top.Y/H,100*bo.Y/H,t),"f"..c[1]) end end
       if ut and cp.Y<ut.Position.Y-0.4 and not sh.lowOK then flag("framing",string.format("%d | camera below %s's chest (%.1f < %.1f) t=%.2f (lowOK=true if planned)",n,c[1],cp.Y,ut.Position.Y,t),"l"..c[1]) end end end end
    -- offcast (0bx Gwiazdy .6) + crowdgap (0ay Przezwisko .5)
    local oth=others(sh)
    if not sh.offOK and #vc>0 then local subj=vc[1][2].Head.Position local dS=(subj-cp).Magnitude
     for _,m in ipairs(oth) do local hp=rootPos(m) local inC=inCrop(hp) local seg=subj-cp local u=math.clamp((hp-cp):Dot(seg)/seg:Dot(seg),0,1) local dseg=((cp+seg*u)-hp).Magnitude
      if (inC and (hp-cp).Magnitude<dS-1) or (u>0.05 and u<0.95 and dseg<1.2) then flag("offcast",string.format("%d | %s (not in the shot's cast) in front of the subject / on the camera path t=%.2f (offOK=true if planned)",n,m.Name,t),"o"..m.Name) end end end
    if not sh.crowdOK then for _,m in ipairs(oth) do local hp=rootPos(m) for _,c in ipairs(vc) do local q=rootPos(c[2]) local d=V(hp.X-q.X,0,hp.Z-q.Z).Magnitude
       if d<2.5 and math.abs(hp.Y-q.Y)<3 then flag("crowdgap",string.format("%d | extra %s %.1f studs from %s (want >= 2.5) t=%.2f",n,m.Name,d,c[1],t),"g"..m.Name..c[1]) end end end
     for i1=1,#oth do for i2=i1+1,#oth do local q1,q2=rootPos(oth[i1]),rootPos(oth[i2]) local d=V(q1.X-q2.X,0,q1.Z-q2.Z).Magnitude
       if d<2.0 and math.abs(q1.Y-q2.Y)<3 then flag("crowdgap",string.format("%d | extras %s / %s %.1f apart (want >= 2.0) t=%.2f",n,oth[i1].Name,oth[i2].Name,d,t),"g"..oth[i1].Name..oth[i2].Name) end end end end
    -- bodyfurn (0bp.2): a ray from above into the furniture lands inside a thigh / hip / torso / upper arm = body through the top
    if #furn>0 then for _,c in ipairs(vc) do if not (sh.furnOK==true or (type(sh.furnOK)=="table" and sh.furnOK[c[1]])) then for _,pn in ipairs({"LeftUpperLeg","RightUpperLeg","LowerTorso","UpperTorso","LeftUpperArm","RightUpperArm"}) do local p=c[2]:FindFirstChild(pn)
       if p then local hy=math.abs(p.CFrame.UpVector.Y)*p.Size.Y/2+math.abs(p.CFrame.RightVector.Y)*p.Size.X/2+math.abs(p.CFrame.LookVector.Y)*p.Size.Z/2
        local r=workspace:Raycast(p.Position+V(0,hy+4,0),V(0,-(2*hy+4),0),furnP)
        if r and r.Position.Y>p.Position.Y-hy+0.08 and r.Position.Y<p.Position.Y+hy-0.08 then flag("bodyfurn",string.format("%d | %s %s goes through %s (top %.2f inside the part) t=%.2f",n,c[1],pn,r.Instance.Name,r.Position.Y,t),"b"..c[1]) break end end end end end end
    -- hairEyes (0bm.3): camera -> eye ray hits the character's own hair (box collision: coarse, WARN by default)
    if not sh.hairOK then for _,c in ipairs(vc) do local m=c[2] local hd=m.Head if hd.CFrame.LookVector:Dot((cp-hd.Position).Unit)>0.5 and inCrop(hd.Position) then
      local hs={} for _,ac in ipairs(m:GetChildren()) do if ac:IsA("Accessory") and ac.AccessoryType==Enum.AccessoryType.Hair then local h=ac:FindFirstChild("Handle") if h and h.Transparency<1 then hs[#hs+1]=h end end end
      if #hs>0 then local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Include rp.FilterDescendantsInstances=hs local sv={} for _,h in ipairs(hs) do sv[h]=h.CanQuery h.CanQuery=true end
       local blocked=0 for _,sx in ipairs({-0.2,0.2}) do local eye=(hd.CFrame*CFrame.new(sx*hd.Size.X,0.08*hd.Size.Y,-0.5*hd.Size.Z)).Position if workspace:Raycast(cp,(eye-cp)*0.98,rp) then blocked+=1 end end
       for h,v in pairs(sv) do h.CanQuery=v end
       if blocked>0 then flag("hairEyes",string.format("%d | %s hair in front of %d eye(s) t=%.2f",n,c[1],blocked,t),"h"..c[1]) end end end end end
    -- textsize (0ac.4, 0aw.9, 0bm.1): every prominent text (> 6 % of the crop) whole in the crop, glyphs >= 40 px, unblocked, no overlap
    if not sh.textOK then local rects={} local NF={Front=V(0,0,-1),Back=V(0,0,1),Top=V(0,1,0),Bottom=V(0,-1,0),Left=V(-1,0,0),Right=V(1,0,0)}
     for _,g in ipairs(workspace.MyFilm:GetDescendants()) do if g:IsA("SurfaceGui") and g.Enabled and g.Parent and g.Parent:IsA("BasePart") and g.Parent.Position.Y>-500 and not (castF and g:IsDescendantOf(castF)) then local pt=g.Parent
       local txt,nl="",0 for _,l in ipairs(g:GetDescendants()) do if l:IsA("TextLabel") and l.Visible and #l.Text>0 then txt=txt..l.Text.." " nl+=1+select(2,l.Text:gsub("\n","")) end end
       local ln=NF[g.Face.Name] if #txt>0 and ln then local nrm=pt.CFrame:VectorToWorldSpace(ln) local ctr=pt.CFrame:PointToWorldSpace(ln*pt.Size/2)
        if nrm:Dot((cp-ctr).Unit)>0.3 then local a1,a2 if ln.Z~=0 then a1,a2=V(pt.Size.X/2,0,0),V(0,pt.Size.Y/2,0) elseif ln.Y~=0 then a1,a2=V(pt.Size.X/2,0,0),V(0,0,pt.Size.Z/2) else a1,a2=V(0,pt.Size.Y/2,0),V(0,0,pt.Size.Z/2) end
         local xs,ys,inside={}, {},0 for _,s1 in ipairs({-1,1}) do for _,s2 in ipairs({-1,1}) do local w=pt.CFrame:PointToWorldSpace(ln*pt.Size/2+a1*s1+a2*s2) local v,on=cam:WorldToViewportPoint(w) xs[#xs+1]=v.X ys[#ys+1]=v.Y if on and v.X>=x0 and v.X<=x0+cw and v.Y>=0 and v.Y<=H then inside+=1 end end end
         local rx0,rx1,ry0,ry1=math.min(table.unpack(xs)),math.max(table.unpack(xs)),math.min(table.unpack(ys)),math.max(table.unpack(ys))
         local area=math.max(0,math.min(rx1,x0+cw)-math.max(rx0,x0))*math.max(0,math.min(ry1,H)-math.max(ry0,0))
         if area/(cw*H)>0.06 then local nm=txt:sub(1,22):gsub("%s+"," ")
          if inside<4 then flag("textsize",string.format("%d | text '%s' cut by the crop (%d/4 corners inside) t=%.2f",n,nm,inside,t),"c"..pt:GetFullName()) end
          local gpx=(ry1-ry0)*S/math.max(1,nl)*0.55 if gpx<40 then flag("textsize",string.format("%d | text '%s' glyphs ~%.0f px (want >= 40 at 1080x1920) t=%.2f",n,nm,gpx,t),"s"..pt:GetFullName()) end
          local own=pt:FindFirstAncestorWhichIsA("Model") or pt local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude rp.FilterDescendantsInstances={own}
          local r=workspace:Raycast(cp,(ctr-cp)*0.97,rp) if r then flag("textsize",string.format("%d | text '%s' hidden behind %s t=%.2f",n,nm,r.Instance.Name,t),"o"..pt:GetFullName()) end
          rects[#rects+1]={rx0,rx1,ry0,ry1,nm} end end end end end
     for i1=1,#rects do for i2=i1+1,#rects do local A1,B1=rects[i1],rects[i2] local ox=math.min(A1[2],B1[2])-math.max(A1[1],B1[1]) local oy=math.min(A1[4],B1[4])-math.max(A1[3],B1[3])
       if ox>0 and oy>0 and ox*oy>0.2*math.min((A1[2]-A1[1])*(A1[4]-A1[3]),(B1[2]-B1[1])*(B1[4]-B1[3])) then flag("textsize",string.format("%d | texts '%s' and '%s' overlap t=%.2f",n,A1[5],B1[5],t),"x"..A1[5]..B1[5]) end end end end
    -- hairchest (WARN; rekwizyty 3, dziennik w.2): the hair box covers points just in front of the chest (long hair on / through the chest)
    if fr==0.5 and not sh.hairOK then for _,c in ipairs(vc) do local ut=c[2]:FindFirstChild("UpperTorso") if ut and ut.CFrame.UpVector.Y>0.6 then
      local pts={} for _,x in ipairs({-0.3,0,0.3}) do for _,y in ipairs({0.05,0.3}) do pts[#pts+1]=ut.CFrame*V(x*ut.Size.X,y*ut.Size.Y,-ut.Size.Z/2-0.1) end end
      for _,ac in ipairs(c[2]:GetChildren()) do if ac:IsA("Accessory") and ac.AccessoryType==Enum.AccessoryType.Hair then local h=ac:FindFirstChild("Handle") if h and h.Transparency<1 then local inn=0
        for _,q in ipairs(pts) do local o=h.CFrame:PointToObjectSpace(q) if math.abs(o.X)<h.Size.X/2 and math.abs(o.Y)<h.Size.Y/2 and math.abs(o.Z)<h.Size.Z/2 then inn+=1 end end
        if inn>=2 then flag("hairchest",string.format("%d | %s hair covers %d/6 points in front of the chest t=%.2f (close-up; fix Handle.Size x(1,1,0.85), Attachment Z -0.22)",n,c[1],inn,t),"hc"..c[1]) end end end end end end end
    -- pillowhead (rekwizyty 8, w.21): lying head bottom on the pillow top -0.06..+0.15, face toward the camera
    if #pillows>0 then for _,c in ipairs(vc) do local ut=c[2]:FindFirstChild("UpperTorso") local hd=c[2].Head if ut and ut.CFrame.UpVector.Y<0.5 then
      local near={} for _,p in ipairs(pillows) do if (p.Position-hd.Position).Magnitude<3 then near[#near+1]=p end end
      if #near>0 then local hyy=math.abs(hd.CFrame.UpVector.Y)*hd.Size.Y/2+math.abs(hd.CFrame.RightVector.Y)*hd.Size.X/2+math.abs(hd.CFrame.LookVector.Y)*hd.Size.Z/2
       local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Include rp.FilterDescendantsInstances=near local sv={} for _,p in ipairs(near) do sv[p]=p.CanQuery p.CanQuery=true end
       local r=workspace:Raycast(hd.Position+V(0,3,0),V(0,-6,0),rp) for p,v in pairs(sv) do p.CanQuery=v end
       if r then local gap=hd.Position.Y-hyy-r.Position.Y if gap<-0.06 or gap>0.15 then flag("pillowhead",string.format("%d | %s head %.2f %s pillow %s (want -0.06..+0.15) t=%.2f",n,c[1],math.abs(gap),gap<0 and "inside" or "above",r.Instance.Name,t),"ph"..c[1]) end end
       if hd.CFrame.LookVector:Dot((cp-hd.Position).Unit)<0.3 then flag("pillowhead",string.format("%d | sleeping %s face turned away from the camera t=%.2f",n,c[1],t),"pf"..c[1]) end end end end end
    -- heldwall (rekwizyty 7): a wide prop (> 1.5) at a cast hand keeps >= 0.3 from walls / facades (ground under it ignored)
    if opt.sets and fxr and not sh.wallOK then local hands={} for _,c in ipairs(vc) do for _,hn in ipairs({"LeftHand","RightHand"}) do local h=c[2]:FindFirstChild(hn) if h then hands[#hands+1]=h end end end
     if #hands>0 then for _,m in ipairs(fxr:GetChildren()) do local cf,sz if m:IsA("Model") then cf,sz=m:GetBoundingBox() elseif m:IsA("BasePart") then cf,sz=m.CFrame,m.Size end
       if cf and cf.Position.Y>-500 and math.max(sz.X,sz.Z)>1.5 then local held=false for _,h in ipairs(hands) do local o=cf:PointToObjectSpace(h.Position) if math.abs(o.X)<sz.X/2+0.7 and math.abs(o.Y)<sz.Y/2+0.7 and math.abs(o.Z)<sz.Z/2+0.7 then held=true break end end
        if held then local bot=cf.Position.Y-sz.Y/2 for _,h in ipairs(workspace:GetPartBoundsInBox(cf,sz+V(0.6,0.6,0.6),overlapSets())) do
          local top=h.Position.Y+math.abs(h.CFrame.UpVector.Y)*h.Size.Y/2+math.abs(h.CFrame.RightVector.Y)*h.Size.X/2+math.abs(h.CFrame.LookVector.Y)*h.Size.Z/2
          if top>bot+0.35 then flag("heldwall",string.format("%d | held %s closer than 0.3 to %s t=%.2f (move the path away from the wall; wallOK=true if planned)",n,m.Name,h.Name,t),"hw"..m.Name) break end end end end end end end
    -- void (0bc.4): outdoor (sky above the camera): rays near the horizon must hit something; no hit / bare ground beyond 250
    local function _indoor(c) local hitN=0 for _,o in ipairs({V(0,0,0),V(4,0,0),V(-4,0,0),V(0,0,4),V(0,0,-4)}) do local r=workspace:Raycast(c+o,V(0,400,0),exParams) if r and not r.Instance.Name:lower():find("leaf") and not r.Instance.Name:lower():find("branch") then hitN+=1 end end return hitN>=4 end -- 28.11.2026 ("Sedzia" 1:07): one up-ray into tree leaves made a street count as indoors
    -- 27.11.2026 ("Bałwany" 0:09: open corridor end; the gate ran only outdoors): runs indoors too - an opening / window to bare ground or an empty horizon is the same end of the world
    if fr==0.5 and not sh.voidOK then local bad=0
     for ix=0,6 do for iy=0,8 do local ray=cam:ViewportPointToRay(x0+cw*(ix+0.5)/7,H*(iy+0.5)/9) local d=ray.Direction
       if d.Y<-0.005 and d.Y>-0.25 then local r=workspace:Raycast(ray.Origin,d*3000,exParams)
        if not r or ((r.Position-ray.Origin).Magnitude>250 and (r.Instance:IsA("Terrain") or (r.Instance:IsA("BasePart") and r.Instance.Size.X*r.Instance.Size.Z>10000))) then bad+=1 end
       elseif d.Y>=-0.005 and d.Y<0.12 then -- 28.11.2026 ("Sedzia" 1:07): rays AT/just above the horizon must hit buildings/hills within 2000 (empty sky at a street end = end of the world)
        if not workspace:Raycast(ray.Origin,d*2000,exParams) then bad+=1 end end end end
     if bad>0 then flag("void",string.format("%d | %d rays near the horizon see nothing / bare ground > 250 studs (end of the world%s) t=%.2f",n,bad,_indoor(cp) and ", indoors: open end / window" or "",t)) end end
    -- (void and voidin run on insert shots too since 27.11.2026: Bałwany shot 8 was insert=true and the gate skipped it)
    -- voidin (27.11.2026, "Bałwany" 0:09: the corridor had no end wall; rays through the hole hit far trees, so the outdoor test passed):
    -- indoors, a ray through the crop that flies > 60 studs (or hits nothing) WITHOUT crossing a window / glass / door part = a hole in
    -- the room (open end, missing wall). Windows count only if their glass/frame is CanQuery (Szyb*/Glass/Okno*/Window/Ram*).
    if fr==0.5 and not sh.voidOK and _indoor(cp) then local holes=0
     local WIN={"szyb","glass","okno","window","ram","drzwi","door","widok"}
     for ix=0,6 do for iy=0,8 do local ray=cam:ViewportPointToRay(x0+cw*(ix+0.5)/7,H*(iy+0.5)/9)
       local r=workspace:Raycast(ray.Origin,ray.Direction*400,exParams)
       if not r or (r.Position-ray.Origin).Magnitude>60 then
        local viaWin=false if r then local nm=(r.Instance.Name.." "..(r.Instance.Parent and r.Instance.Parent.Name or "")):lower() for _,k in ipairs(WIN) do if nm:find(k,1,true) then viaWin=true break end end end
        if not viaWin then -- did it pass a window? probe the glass with CanQuery on
         local wp=RaycastParams.new() wp.FilterType=Enum.RaycastFilterType.Exclude wp.FilterDescendantsInstances=exParams.FilterDescendantsInstances
         local seg=r and (r.Position-ray.Origin) or ray.Direction*400
         for _,q in ipairs(workspace:GetPartBoundsInRadius(ray.Origin+seg*0.5,seg.Magnitude*0.5+1)) do local nm=(q.Name.." "..(q.Parent and q.Parent.Name or "")):lower() local w=false for _,k in ipairs(WIN) do if nm:find(k,1,true) then w=true break end end
          if w and q.Transparency>0.2 and q.Transparency<0.95 then local o=q.CFrame:PointToObjectSpace(ray.Origin) local dd=q.CFrame:VectorToObjectSpace(seg) local tmin,tmax=0,1 local hit=true
           for _,ax in ipairs({"X","Y","Z"}) do local h=q.Size[ax]/2+0.05 if math.abs(dd[ax])<1e-6 then if math.abs(o[ax])>h then hit=false end else local t1,t2=(-h-o[ax])/dd[ax],(h-o[ax])/dd[ax] if t1>t2 then t1,t2=t2,t1 end tmin=math.max(tmin,t1) tmax=math.min(tmax,t2) if tmin>tmax then hit=false end end end
           if hit then viaWin=true break end end end end
        if not viaWin then holes+=1 end end end end
     if holes>0 then flag("void",string.format("%d | indoors: %d/63 rays leave the room > 60 studs without a window (open end / missing wall: close it with a detailed wall) t=%.2f",n,holes,t),"vi") end end
    -- fxzfight (27.11.2026, "Bałwany" 0:57: phone screen 0.02 in front of the body flickered; the ZFight gate scans only sets): parts of
    -- props made during the shot (FX / Rekw / Props / Pool, held models) that share a face plane (< 0.04 apart, parallel, overlapping)
    if fr==0.5 and not sh.zfOK then local roots={} for _,fnm in ipairs({"FX","Rekw","Props","Pool"}) do local f2=workspace.MyFilm:FindFirstChild(fnm) if f2 then roots[#roots+1]=f2 end end
     for _,rt in ipairs(roots) do for _,mdl in ipairs(rt:GetChildren()) do local ps2={} for _,p in ipairs(mdl:IsA("BasePart") and {mdl} or mdl:GetDescendants()) do if p:IsA("BasePart") and p.Transparency<0.95 and p.Position.Y>-500 then ps2[#ps2+1]=p end end
       if #ps2>=2 and #ps2<=80 and inCrop(ps2[1].Position) then local hit=nil
        for i1=1,#ps2 do if hit then break end for i2=i1+1,#ps2 do local A,B=ps2[i1],ps2[i2]
          for _,ax in ipairs({"RightVector","UpVector","LookVector"}) do local na=A.CFrame[ax] local nb
            for _,bx in ipairs({"RightVector","UpVector","LookVector"}) do if math.abs(B.CFrame[bx]:Dot(na))>0.999 then nb=bx end end
            if nb then local ha=(ax=="RightVector" and A.Size.X or ax=="UpVector" and A.Size.Y or A.Size.Z)/2 local hb=(nb=="RightVector" and B.Size.X or nb=="UpVector" and B.Size.Y or B.Size.Z)/2
             local ca,cb=A.Position:Dot(na),B.Position:Dot(na)
             for _,sa in ipairs({-1,1}) do for _,sb in ipairs({-1,1}) do if not hit and sa==sb and math.abs((ca+sa*ha)-(cb+sb*hb))<0.04 then
               -- faces on one plane: do they overlap in that plane? (both in-plane axes of A, extents of A and B projected)
               local ov2=true for _,ux in ipairs({"RightVector","UpVector","LookVector"}) do if ux~=ax then local u=A.CFrame[ux]
                 local ea=math.abs(A.CFrame.RightVector:Dot(u))*A.Size.X/2+math.abs(A.CFrame.UpVector:Dot(u))*A.Size.Y/2+math.abs(A.CFrame.LookVector:Dot(u))*A.Size.Z/2
                 local eb=math.abs(B.CFrame.RightVector:Dot(u))*B.Size.X/2+math.abs(B.CFrame.UpVector:Dot(u))*B.Size.Y/2+math.abs(B.CFrame.LookVector:Dot(u))*B.Size.Z/2
                 if math.abs((B.Position-A.Position):Dot(u))>=ea+eb-0.1 then ov2=false end end end -- overlap < 0.1 stud (radiator fin cap, Bałwany 55) = sub-pixel, not flagged
               if ov2 then hit=A.Name.."/"..B.Name end end end end
            if hit then break end end if hit then break end end end end
        if hit then flag("fxzfight",string.format("%d | prop %s: faces %s on one plane (< 0.04) = flicker; move the front part >= 0.05 out t=%.2f (zfOK=true if one is invisible)",n,mdl.Name,hit,t),"z"..mdl.Name) end end end end end
    -- floatdecor (27.11.2026, "Bałwany" 1:47: the door plaque stayed in the air when the door opened): a sign / plaque / poster / handle in
    -- the crop must touch some other set part (the wall or the door wing it hangs on). Decorations on doors = children of the wing (W.door).
    if fr==0.5 and not sh.decorOK then local DK={"tablic","plakat","napis","klamk","naklej","dyplom","obraz","ramk","sign","poster","plaque","handle","frame"}
     local ov=OverlapParams.new() ov.FilterType=Enum.RaycastFilterType.Exclude local exo={} for _,fnm in ipairs({"Cast","Tlum","FX","Code","Ticker","Card"}) do local f2=workspace.MyFilm:FindFirstChild(fnm) if f2 then exo[#exo+1]=f2 end end ov.FilterDescendantsInstances=exo
     local nd=0 for _,p in ipairs(workspace.MyFilm:GetDescendants()) do if nd>400 then break end if p:IsA("BasePart") and p.Transparency<0.95 and p.Position.Y>-500 and kw(p.Name,DK) and not (castF and p:IsDescendantOf(castF)) and not (fxr and p:IsDescendantOf(fxr)) then nd+=1
       if inCrop(p.Position) then local touch=false for _,q in ipairs(workspace:GetPartBoundsInBox(p.CFrame,p.Size+V(0.15,0.15,0.15),ov)) do if q~=p and not kw(q.Name,DK) then touch=true break end end
        if not touch then flag("floatdecor",string.format("%d | %s touches nothing (hangs in the air; door decor = child of the wing) t=%.2f",n,p:GetFullName():sub(17,80),t),"d"..p:GetFullName()) end end end end end
    -- bodyprop: containers upright (0ba.1), megaphone/mic at the mouth (0bt.3), lying head not in a prop (0bt.2), lean-over (0af.6)
    if fr==0.5 then
     if not sh.uprightOK then for _,m in ipairs(cont) do local mp=mainPart(m) if mp and mp.Position.Y>-500 and inCrop(mp.Position) then local u=m:GetAttribute("UpL") and mp.CFrame:VectorToWorldSpace(m:GetAttribute("UpL")) or mp.CFrame.UpVector
        if u.Y<0.95 then flag("bodyprop",string.format("%d | %s not upright (up.Y %.2f; fix the mesh rotation or set UpL) t=%.2f",n,m.Name,u.Y,t),"u"..m.Name) end end end end
     for _,m in ipairs(mouth) do local best=math.huge local who=nil for _,c in ipairs(vc) do local hd=c[2].Head local mo=(hd.CFrame*CFrame.new(0,-0.22*hd.Size.Y,-0.5*hd.Size.Z)).Position
        for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and p.Transparency<1 then local o=p.CFrame:PointToObjectSpace(mo) local h=p.Size/2 local cl=V(math.clamp(o.X,-h.X,h.X),math.clamp(o.Y,-h.Y,h.Y),math.clamp(o.Z,-h.Z,h.Z)) local dd=(o-cl).Magnitude if dd<best then best,who=dd,c[1] end end end end
       if who and best<2.5 and best>0.5 then flag("bodyprop",string.format("%d | %s %.2f studs from %s's mouth (want <= 0.5, A.mega) t=%.2f",n,m.Name,best,who,t),"m"..m.Name) end end
     if fxr then local op=OverlapParams.new() op.FilterType=Enum.RaycastFilterType.Include op.FilterDescendantsInstances={fxr}
      for _,c in ipairs(vc) do local ut=c[2]:FindFirstChild("UpperTorso") if ut and ut.CFrame.UpVector.Y<0.5 then local hs=workspace:GetPartsInPart(c[2].Head,op)
        for _,h in ipairs(hs) do if h.Transparency<1 then flag("bodyprop",string.format("%d | lying %s's head inside %s t=%.2f",n,c[1],h.Name,t),"hp"..c[1]) break end end end end end
     for _,ov in ipairs(sh.over or {}) do local w,tg=X.get(F,ov[1]),X.get(F,ov[2]) if w and tg and w:FindFirstChild("Head") and tg:FindFirstChild("Head") then local d=w.Head.Position-tg.Head.Position local hz=V(d.X,0,d.Z).Magnitude
        if hz>1.2 or d.Y<2.5 or d.Y>6 then flag("bodyprop",string.format("%d | %s leans over %s: head %.1f away horizontally / %.1f above (want <= 1.2 / 2.5-6, 0af.6) t=%.2f",n,ov[1],ov[2],hz,d.Y,t),"lo"..ov[1]) end end end
     -- reaction close-up rhythm (0am.7): at most 1 in 6 shots, never two in a row
     local isClose=false for _,c in ipairs(vc) do local hd=c[2].Head local okc,vh=inCrop(hd.Position) if okc then local e=cam:WorldToViewportPoint(hd.Position+cam.CFrame.RightVector*hd.Size.X/2) if math.abs(e.X-vh.X)*2/cw>0.45 then isClose=true end end end
     nAll+=1 if isClose then nClose+=1 if closePrev then flag("hook",string.format("%d | two reaction close-ups in a row (0am.7)",n)) end end closePrev=isClose
    end
   end
  end end
  end)
  for p,v in pairs(fq) do p.CanQuery=v end
  if not ok3 then error(e3) end
  if nAll>=12 and nClose/nAll>1/6+0.02 then flag("hook",string.format("reaction close-ups %d of %d shots (> 1 in 6, 0am.7)",nClose,nAll)) end
  -- hook (0ab.2, 0bh.1): 8-11 shots in the first 10 s, first cut <= 1.5 s, the first frame moves (whole-film runs only)
  if a==1 and b==P.NSHOT and all[1] then local c10=0 for n2=1,P.NSHOT do if starts[n2]<10 then c10+=1 end end
   if c10<8 or c10>11 then flag("hook",string.format("first 10 s have %d shots (want 8-11, 0bh.1)",c10)) end
   if all[1].d>1.5 then flag("hook",string.format("first cut at %.2f s (want <= 1.5, 0bh.1)",all[1].d)) end
   P.prep(F,X,all[1]) P.apply(F,X,all[1],0) local c0={P.LASTCAM[1],P.LASTCAM[2]} P.apply(F,X,all[1],1/30) local c1=P.LASTCAM
   if (c1[1]-c0[1]).Magnitude<0.005 and (c1[2]-c0[2]).Magnitude<0.005 then flag("hook","shot 1: the first frame of the film does not move (0ab.2)") end end
 end) end
 -- respawn (27.11.2026, "Lodowka": slippers shots 24-25 and the cake shot 49 appeared 0.25-0.5 s late): a mesh object
 -- (MeshPart / SpecialMesh / FileMesh / Union) created DURING playback is drawn late by Studio. P.prep clears FX every shot, so any
 -- Clone() of a mesh model into FX (put/A.prop/inHand/worn items) is re-created on frame 0 of every shot. Pre-pass a..b (warm),
 -- then a measured pass (P.prep + P.apply at 0 and d/2) listening to DescendantAdded on workspace.MyFilm outside Cast.
 -- Fix = pool / permanent place (rules/meble_rekwizyty.md, scripts/prop_pool.lua), not opt.skip.
 -- doorwall pass over ALL shots (also inserts and shots without cast: the door-opening shot usually has no cast)
 if not skip.doorwall then try("doorwall",function() for n=a,b do local sh=all[n] if sh and sh.d>0 and not sh.doorOK then P.prep(F,X,sh) for _,u in ipairs({0.55,0.95}) do local t=sh.d*u P.apply(F,X,sh,t)
    -- doorwall (28.11.2026 "Skok" 1:33: store door set on a corner wall, it opened onto bare wall and the kids "came out of the wall").
    -- An OPEN door wing in the crop (rotated > 25 deg from its home / first-seen CFrame) needs room behind it: ray from the door centre
    -- away from the camera, no set part within 4 studs. Fix: cut an opening in the wall + build a lit room/corridor behind (lokacje 0ch.2).
    do local cam=workspace.CurrentCamera local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
     G._doorHome=G._doorHome or {} local MF2=workspace.MyFilm
     local ex={} for _,fnm in ipairs({"Cast","Tlum","FX","Code","Ticker","Card"}) do local f2=MF2:FindFirstChild(fnm) if f2 then ex[#ex+1]=f2 end end
     local DKW={"door","drzwi","skrzyd"} local function isD(x) local l=string.lower(x) for _,k in ipairs(DKW) do if l:find(k,1,true) then return true end end return false end
     local groups={} for _,w in ipairs(MF2:GetDescendants()) do if w:IsA("BasePart") and w.Position.Y>-500 and (isD(w.Name) or (w.Parent and isD(w.Parent.Name))) then local fx=false for _,e in ipairs(ex) do if w:IsDescendantOf(e) then fx=true break end end
       local sz=w.Size local mn=math.min(sz.X,sz.Y,sz.Z) local big=0 for _,c in ipairs({sz.X,sz.Y,sz.Z}) do if c>=2.5 then big+=1 end end
       if not fx and mn<=0.6 and big>=2 then local home=G._doorHome[w] or w:GetAttribute("PH") if typeof(home)~="CFrame" then home=w.CFrame G._doorHome[w]=home end
        local ax=(sz.X==mn) and "RightVector" or ((sz.Y==mn) and "UpVector" or "LookVector") local g=w.Parent groups[g]=groups[g] or {wings={},open=false}
        if math.abs(w.CFrame[ax]:Dot(home[ax]))<0.9 then groups[g].open=true end table.insert(groups[g].wings,{w,home,ax}) end end end
     for dm,gr in pairs(groups) do if gr.open then local cs=V(0,0,0) for _,q in ipairs(gr.wings) do cs+=q[2].Position end local c=cs/#gr.wings local v,on=cam:WorldToViewportPoint(c) if on and v.X>=x0 and v.X<=x0+cw then
         local nH=gr.wings[1][2][gr.wings[1][3]] if (c-cam.CFrame.Position):Dot(nH)<0 then nH=-nH end local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Exclude local ex2={dm} if dm.Parent and isD(dm.Parent.Name) then ex2[#ex2+1]=dm.Parent end for _,e in ipairs(ex) do ex2[#ex2+1]=e end rp.FilterDescendantsInstances=ex2
         local worst=nil for _,dy in ipairs({-1.5,0,1.5}) do local r=workspace:Raycast(c+V(0,dy,0)-nH*0.8,nH*4.8,rp) if r and r.Instance.Transparency<0.9 then local d=math.max(0,(r.Position-c):Dot(nH)) if not worst or d<worst[1] then worst={d,r.Instance} end end end
         if worst then fail("doorwall",string.format("%d | open door %s: %s only %.1f studs behind the doorway (wall behind the door) - cut an opening + room behind (lokacje 0ch.2) t=%.2f",n,dm.Name,worst[2]:GetFullName():sub(17,70),worst[1],t)) end end end end end
    end end end end) end
 if not skip.respawn then try("respawn",function() local MF=workspace.MyFilm
  for n=a,b do local sh=all[n] if sh and sh.d>0 and not sh.insert then P.prep(F,X,sh) P.apply(F,X,sh,0) P.apply(F,X,sh,sh.d*0.5) end end
  local cur=nil local hits={}
  local function isMesh(d) return d:IsA("MeshPart") or d:IsA("SpecialMesh") or d:IsA("FileMesh") or d:IsA("UnionOperation") end
  -- 28.11.2026 ("Sedzia": 33 flags = Stolowka items re-parented by set parking): a mesh that existed before the measured pass
  -- (e.g. in a parked set) is only MOVED, not created -> not counted. Only new instances (Clone / Instance.new) count.
  local known=setmetatable({},{__mode="k"}) for _,root in ipairs({workspace,SS,game:GetService("ReplicatedStorage")}) do for _,d in ipairs(root:GetDescendants()) do if isMesh(d) then known[d]=true end end end
  local con=MF.DescendantAdded:Connect(function(d) if cur and isMesh(d) and not known[d] and not d:IsDescendantOf(MF.Cast) then
   local top=d:IsA("BasePart") and d or d.Parent local mdl=top and top:FindFirstAncestorWhichIsA("Model") if mdl and mdl~=MF and not mdl:IsDescendantOf(MF.Cast) then top=mdl end
   local k=top and top:GetFullName():gsub("^Workspace%.MyFilm%.","") or "?" hits[cur]=hits[cur] or {} hits[cur][k]=(hits[cur][k] or 0)+1 end end)
  local ok,e=pcall(function() for n=a,b do local sh=all[n] if sh and sh.d>0 and not sh.insert then cur=n P.prep(F,X,sh) P.apply(F,X,sh,0) P.apply(F,X,sh,sh.d*0.5) task.wait() cur=nil end end end) -- task.wait: DescendantAdded is deferred (SignalBehavior), it fires only at the next yield
  task.wait() con:Disconnect() if not ok then error(e) end
  for n=a,b do if hits[n] then local i=0 for k,c in pairs(hits[n]) do i+=1 if i>3 then break end
   fail("respawn",string.format("shot %d | %s (%d meshes) created during playback - drawn late; pool it / permanent place (scripts/prop_pool.lua)",n,k,c)) end end end
 end) end
 -- cast: only this film's characters, no stray Humanoids
 if not skip.cast then try("cast",function() local ok={} for _,n in ipairs(opt.castOK or {}) do ok[n]=true end
  for _,m in ipairs(workspace.MyFilm.Cast:GetChildren()) do if opt.castOK and not ok[m.Name] then fail("cast","foreign cast model "..m.Name) end end
  for _,h in ipairs(workspace:GetDescendants()) do if h:IsA("Humanoid") and not h:IsDescendantOf(workspace.MyFilm.Cast) and not (workspace.MyFilm:FindFirstChild("Tlum") and h:IsDescendantOf(workspace.MyFilm.Tlum)) then fail("cast","stray Humanoid "..h.Parent:GetFullName()) end end end) end
 if not skip.seats then try("seats",function() local r=require(SS.SeatFit:Clone()).audit(play,a,b) if not tostring(r):find("SEATS OK") then for l in tostring(r):gmatch("[^\n]+") do fail("seats",l) end end end) end
 if type(opt.accept)=="table" then local ks={} local seen={} local raw=SS:GetAttribute("GatesOK_"..play)
  if raw then for l in raw:gmatch("[^\n]+") do ks[#ks+1]=l seen[(l:match("^(.-)\t") or l)]=true end end
  local acc,bad,left=0,{},0 for frag,why in pairs(opt.accept) do if type(why)~="string" or #why<8 then bad[#bad+1]=tostring(frag) end end
  if #bad>0 then return "ACCEPT REFUSED: brak powodu (>= 8 znakow) dla: "..table.concat(bad,", ").." (MUST 2)" end
  for _,k in ipairs(keys) do if not k:find("SKIPPED") and not k:find("^accept |") then local why=nil for frag,w in pairs(opt.accept) do if k:find(frag,1,true) then why=w break end end
   if why and (k:find("^floor") or k:find("^zfight")) then local wl=why:lower()
    if wl:find("poza kadr") or wl:find("out of frame") or wl:find("offscreen") or wl:find("nie widac") or wl:find("niewidoczn") then
     local seenIn=G.partsInFrame(P,F,X,all,a,b,k) if seenIn then fail("accept","odrzucono powod '"..why.."' dla '"..k:sub(1,90).."': czesc jest w kadrze ujecia "..seenIn) why=nil end end end
   -- 02.12.2026 ("Zyrafa": 32 flat, 22 fgblock, 14 headin, 13 seats, 45 seatface przepuszczone z powodem): bramki jakosci
   -- (dziennik uwag nr 1, 4, 7, 9, 10, 12, 17, 24) tylko naprawa, pole ujecia (flatOK/insert...) albo ZOK na modelu sklepowym
   if why then local g=k:match("^(%a+)") if NOACCEPT[g] then fail("accept","bramka '"..g.."' nie do akceptacji (napraw albo pole ujecia): "..k:sub(1,90)) why=nil end end
   if why and not seen[k] then ks[#ks+1]=k.."\t"..why seen[k]=true acc+=1 elseif not why then left+=1 end end end
  SS:SetAttribute("GatesOK_"..play,table.concat(ks,"\n"))
  local refused={} for _,l in ipairs(keys) do if l:find("^accept |") then refused[#refused+1]=l end end
  return "ACCEPTED "..acc.." flags with reasons for "..play.." ("..left.." not matched, still failing) - run Gates.run again without accept to write GatesLast"..(#refused>0 and ("\nREFUSED "..#refused..":\n"..table.concat(refused,"\n")) or "") end
 local kn=known>0 and (" (+"..known.." known/accepted)") or ""
 if G._prevN then G._shT[G._prevN]=(G._shT[G._prevN] or 0) G._prevN=nil end
 local tl={} for g,v in pairs(tms) do if v>=0.5 then tl[#tl+1]={g,v} end end table.sort(tl,function(x,y) return x[2]>y[2] end)
 local ts={} for _,x in ipairs(tl) do ts[#ts+1]=string.format("%s %.1fs",x[1],x[2]) end
 local sl={} for nn,v in pairs(G._shT or {}) do sl[#sl+1]={nn,v} end table.sort(sl,function(x,y) return x[2]>y[2] end)
 local ss={} for i2=1,math.min(5,#sl) do ss[#ss+1]=string.format("%d:%.1fs",sl[i2][1],sl[i2][2]) end
 kn=kn..string.format("\nTIMES: total %.0fs | %s%s%s",os.clock()-t0run,table.concat(ts,", "),#ss>0 and (" | slowest shots "..table.concat(ss," ")) or "",zfHit>0 and (" | zfight cached "..zfHit.." sets") or "")
 -- 25.11.2026: last result for the film_guard.py hook (it blocks take.sh without a fresh GATES OK)
 if not opt.noLast then pcall(function() PluginManager():CreatePlugin():SetSetting("GatesLast",{play=play,a=a,b=b,time=os.time(),ok=(nfail==0),nfail=nfail,skips=table.concat(skips,"; "),studio=tostring(SS:GetAttribute("StudioName"))}) end) end
 local sk=#skips>0 and ("\nSKIPS: "..table.concat(skips,"; ")) or ""
 -- 28.11.2026 (speed, "Sedzia": bg output cut at 6000 chars, hand-written aggregators 3-4x): the FULL flag list goes to _G.GatesFull and the
 -- plugin setting GatesFull (read with G.full(pattern)); the returned text is GROUPED: "gate | subject | shots 1-5,9 (xN)", biggest groups first.
 if fp0 then pcall(function() G.fpStore(play,fp0[1],fp0[2]) end) end
 local full=table.concat(allf,"\n") _G.GatesFull=full _G.GatesWarn=table.concat(warns,"\n") pcall(function() PluginManager():CreatePlugin():SetSetting("GatesFull",{play=play,a=a,b=b,time=os.time(),text=G.u8(full),warn=G.u8(table.concat(warns,"\n"))}) end)
 local wg,wgn=G.group(warns) local wn=#warns>0 and ("\nWARN ("..#warns.." flags, "..wgn.." groups, nie blokuje - 0by; opt.strict=true = blokuje):\n"..G.fit(wg,opt.warnChars or 1200)) or ""
 if nfail==0 then return "GATES OK"..kn..sk..wn end
 local cs={} for g,c in pairs(cnt) do cs[#cs+1]=g.."="..c end table.sort(cs)
 local fg,fgn=G.group(allf)
 return "FAIL "..nfail.." new, "..fgn.." groups ("..table.concat(cs,", ")..")"..kn..sk.."\n"..G.fit(fg,opt.maxChars or 4200).."\n(full list: G.full('<gate or text>'))"..wn
end
-- 30.11.2026 ("Tablica": 63 of 63 walls of COS.room rooms had CanQuery=false, so the void/voidin/camIn rays went through the walls,
-- real "end of the world" flags drowned in false ones and the film was recorded with them). G.run now turns CanQuery ON for every part
-- of the sets (opt.sets, or every MyFilm / <pfx>ParkSets child except Cast/FX/Code/Card/Ticker) for the whole check and restores it after.
-- 0u.3 ("set CanQuery=true at film start") is no longer a manual step.
local QEX={Cast=true,FX=true,Code=true,Card=true,Ticker=true,Preload=true}
function G.run(play,a,b,opt)
 opt=opt or {} local roots={}
 if opt.sets and #opt.sets>0 then for _,s in ipairs(opt.sets) do roots[#roots+1]=s end
 else local mf=workspace:FindFirstChild("MyFilm") if mf then for _,c in ipairs(mf:GetChildren()) do if not QEX[c.Name] then roots[#roots+1]=c end end end
  for _,f in ipairs(SS:GetChildren()) do if f.Name:match("ParkSets$") then for _,c in ipairs(f:GetChildren()) do roots[#roots+1]=c end end end end
 local off={} for _,r in ipairs(roots) do if r and r.Parent then for _,p in ipairs(r:GetDescendants()) do if p:IsA("BasePart") and not p.CanQuery then p.CanQuery=true off[#off+1]=p end end end end
 local ok,res=pcall(G._run,play,a,b,opt)
 -- 01.12.2026 ("Setny raz": GATES OK covered only the market square; school/home/pond sat in <XX>ParkSets and their set gates
 -- - bareboard, cloth, fidelity, zfight, winframe, floor, seats - never ran): after the main run every OTHER location of the
 -- shots a..b is put on stage (first shot of that location) and gated with a one-shot run. New flags there = FAIL of the whole run.
 local extra=nil
 if ok and type(res)=="string" and b>a and not opt.noParkPass then
  local okp,er=pcall(function()
   local P=require(SS[play]:Clone()) local _,_,all=P.load() local first,order={},{}
   for n=a,b do local sh=all[n] if sh and sh.d and sh.d>0 then local k=tostring(sh.loc) if not first[k] then first[k]=n order[#order+1]=k end end end
   local out,locs,bad={},{},0
   for i=2,#order do local k=order[i] local o2={} for kk,v in pairs(opt) do o2[kk]=v end o2.noLast=true
    local r=G._run(play,first[k],first[k],o2) locs[#locs+1]=k
    if type(r)=="string" and (opt.accept or not r:find("^GATES OK")) then local cut=r:find("\nWARN",1,true) if not r:find("^GATES OK") and not opt.accept then bad+=1 end
     out[#out+1]="== location "..k.." (shot "..first[k]..") ==\n"..(cut and r:sub(1,cut-1) or r) end end
   return {out=out,locs=locs,bad=bad,cur=order[1]} end)
  extra=okp and er or {out={"parked-location pass error: "..tostring(er)},locs={},bad=1} end
 for _,p in ipairs(off) do if p.Parent then p.CanQuery=false end end
 if not ok then error(res,0) end
 if extra then
  if extra.bad>0 then res="FAIL parked locations: "..extra.bad.." location(s) outside the stage have new flags (their set gates run one by one)\n"..table.concat(extra.out,"\n").."\n== main run ==\n"..res
   pcall(function() PluginManager():CreatePlugin():SetSetting("GatesLast",{play=play,a=a,b=b,time=os.time(),ok=false,nfail=extra.bad,skips="",studio=tostring(SS:GetAttribute("StudioName"))}) end)
  else res=res..(#extra.out>0 and ("\n"..table.concat(extra.out,"\n")) or "").."\nLOCATIONS CHECKED: "..tostring(extra.cur)..(#extra.locs>0 and (","..table.concat(extra.locs,",")) or "") end end
 if #off>0 and type(res)=="string" then res=res.."\nCANQUERY: "..#off.." parts of the sets had CanQuery=false (turned on for this check and restored)" end
 return res end
-- MUST 3 (25.11.2026, user: "dodaj wszystkie do obowiazkowych i bardzo waznych"): regression self-test of the gates.
-- Builds small BROKEN scenes far away (x,z 20000) in a temporary workspace.MyFilm (the real one is renamed MyFilm_STBAK
-- and restored), runs G.run on a fake play and checks that every planted error is reported:
--   shot 1 static camera -> static | shot 2 two people in one spot -> bodies | shot 3 feet 2.5 above ground -> float
--   shot 4 box sunk 0.4 into a table -> onsurface | Hat+Hair without HairFixed -> hair
--   opt.skip without opt.skipWhy -> "SKIPPED opt.skip" (MUST 1) | opt.accept=true -> "ACCEPT REFUSED" (MUST 2)
-- Result "SELFTEST OK n/n" or "SELFTEST FAIL ..." goes to the plugin setting GatesSelfTest (film_guard blocks full takes
-- without a fresh OK). Run it at film start after ToolSync and after every edit of Gates.lua. Add one scene per new
-- recurring complaint (recurring_complaints.md row) when its gate is written.
-- OBOWIAZKOWE 8 (25.11.2026): gates of ONLY the changed shots, called at the end of the SAME execute_luau as the fix:
--   <fix code> ... return require(SS.Gates:Clone()).shots("PlayXX",{12,13,40},opt)
-- Contiguous shots are run as ranges; GatesLast gets partial=true (film_guard: a full take needs a full Gates.run,
-- a retake/storyboard of the changed shots may follow a partial run). opt.noLast=true does not write GatesLast.
-- 28.11.2026 (speed): grouping of flag lines. Subject = message without the shot number, times and decimals.
-- 28.11.2026: a :sub() that cuts a multi-byte char ("★") wrote invalid UTF-8 into settings.json and broke tool_disk.py / wait_flag.py.
function G.u8(x) x=tostring(x) if utf8.len(x) then return x end return (x:gsub("[\128-\255]+",function(q) return utf8.len(q) and q or "?" end)) end
function G.group(list) local grp={} local order={}
 for _,l in ipairs(list or {}) do local g,msg=l:match("^(.-) | (.*)$") g=g or "?" msg=msg or l
  local sn=msg:match("^shot (%d+) |") or msg:match("^(%d+) |") or msg:match("^(%d+):")
  local subj=msg:gsub("^shot %d+ | ",""):gsub("^%d+ | ",""):gsub("^%d+: ",""):gsub("t=%-?[%d%.]+",""):gsub("%-?%d+%.%d+","#"):gsub("%s+"," ")
  local k=g.." | "..subj local e=grp[k] if not e then e={g=g,s=subj,n=0,shots={}} grp[k]=e order[#order+1]=e end
  e.n+=1 if sn then e.shots[tonumber(sn)]=true end end
 table.sort(order,function(x,y) if x.n~=y.n then return x.n>y.n end return x.g<y.g end)
 local o={} for _,e in ipairs(order) do local sh=G.ranges(e.shots) o[#o+1]=string.format("%s | %s | %s%s",e.g,e.s:sub(1,140),sh~="" and ("shots "..sh) or "set",e.n>1 and (" (x"..e.n..")") or "") end
 return o,#order end
function G.ranges(t) local a={} for k in pairs(t) do a[#a+1]=k end table.sort(a) local o={} local i=1
 while i<=#a do local s0=a[i] local e=s0 while a[i+1]==e+1 do i+=1 e=a[i] end o[#o+1]=s0==e and tostring(s0) or (s0.."-"..e) i+=1 end
 local r=table.concat(o,",") if #r>90 then r=r:sub(1,90).."..." end return r end
function G.fit(lines,max) local o={} local len=0 for i,l in ipairs(lines) do if len+#l+1>max then o[#o+1]="... +"..(#lines-i+1).." groups (G.full)" break end o[#o+1]=l len+=#l+1 end return table.concat(o,"\n") end
-- G.full(pattern, max): lines of the last run's FULL flag list containing pattern (plain text; nil = all), <= max chars (default 3000).
function G.full(pat,max) local t=_G.GatesFull if not t then local ok,v=pcall(function() return PluginManager():CreatePlugin():GetSetting("GatesFull") end) t=ok and v and v.text or "" end
 local o={} local len=0 local n=0 for l in t:gmatch("[^\n]+") do if not pat or l:find(pat,1,true) then n+=1 if len+#l<(max or 3000) then o[#o+1]=l len+=#l+1 end end end
 return n.." lines"..(#o<n and (" (shown "..#o..")") or "").."\n"..table.concat(o,"\n") end
-- 28.11.2026 ZOK: z-fighting INSIDE one store model (chair, lockers) checked once with a close-up and accepted on the model itself,
-- so it never comes back in this or the next film (set it on the SOURCE in <film>Props / the library too: G.zok(src,why)).
function G.zok(model,why) assert(typeof(model)=="Instance" and model:IsA("Model"),"G.zok: model expected") assert(type(why)=="string" and #why>=8,"G.zok: reason >= 8 chars")
 model:SetAttribute("ZOK",why) if _G.GatesZF then local fn=model:GetFullName() for k in pairs(_G.GatesZF) do if fn:sub(1,#k)==k or k:sub(1,#fn)==fn then _G.GatesZF[k]=nil end end end return "ZOK "..model:GetFullName() end
function G.zokOf(p) local q=p.Parent while q and q~=workspace and q.Name~="MyFilm" do if q:IsA("Model") and q:GetAttribute("ZOK") then return q end q=q.Parent end return nil end
-- 28.11.2026 (d) shot fingerprints: hash of the shot's fields + its own source lines + the film's helper modules (not *FIX/*DUR/*LINES/*CAST/*Store,
-- whose effect is in the fields). Stored for every shot a G.run/G.shots checked (SS attribute GatesFP_<play>).
--   G.changed(play)            -> list of shots changed since they were last checked + note of changed helpers
--   G.shots(play,"changed",o)  -> gates of exactly those shots   |   G.module(play,"SD2",o) -> gates of every shot written in module SD2
local function djb(s0) local h=5381 for i=1,#s0 do h=bit32.band(h*33+string.byte(s0,i),0xFFFFFFFF) end return h end
local function ser(v,d) d=d or 0 local tv=type(v) if tv=="table" then if d>3 then return "{..}" end local ks={} for k in pairs(v) do ks[#ks+1]=k end table.sort(ks,function(x,y) return tostring(x)<tostring(y) end)
  local o={} for _,k in ipairs(ks) do if type(v[k])~="function" then o[#o+1]=tostring(k).."="..ser(v[k],d+1) end end return "{"..table.concat(o,",").."}"
 elseif typeof(v)=="Instance" then return v:GetFullName() elseif tv=="function" then return "f" else return tostring(v) end end
function G.shotMod(sh) local mod,lo,hi=nil,math.huge,0
 for _,k in ipairs({"pose","post","set","finish","shadows","place","cam"}) do local v=sh[k] if type(v)=="function" and not mod then local src=debug.info(v,"s") if src then mod=src:match("([^%.]+)$") end end end
 for _,v in pairs(sh) do if type(v)=="function" then local src,ln=debug.info(v,"sl") if src and ln and ln>0 and src:match("([^%.]+)$")==mod then lo=math.min(lo,ln) hi=math.max(hi,ln) end end end
 return mod,lo,hi end
-- 28.11.2026: shared film library (FilmPlay/FilmScene/FilmShotA/FilmShotG/FilmHead, rules/ujecia.md 0cj) counts as the film's helpers
G.LIB={FilmPlay=true,FilmScene=true,FilmShotA=true,FilmShotG=true,FilmHead=true}
function G.fpAll(play,all,a,b) local pre=play:gsub("^Play","") local shotMods={} local L={} local info={}
 for n,sh in pairs(all) do if type(n)=="number" and type(sh)=="table" then local m,lo,hi=G.shotMod(sh) info[n]={m,lo,hi} if m then shotMods[m]=true end end end -- shot modules from ALL shots (else other shot modules count as helpers)
 local hp={} for _,c in ipairs(SS:GetChildren()) do if c:IsA("ModuleScript") and (c.Name==play or (c.Name:sub(1,#pre)==pre and not shotMods[c.Name]) or G.LIB[c.Name]) and not (c.Name:find("FIX$") or c.Name:find("DUR$") or c.Name:find("LINES$") or c.Name:find("CAST$") or c.Name:find("Store$")) then hp[#hp+1]=c.Name..":"..djb(c.Source) end end
 table.sort(hp) local hh=djb(table.concat(hp,";")) local fp={}
 for n=a,b do local sh=all[n] if sh then local m,lo,hi=info[n][1],info[n][2],info[n][3] local txt=""
  if m and SS:FindFirstChild(m) and hi>0 then if not L[m] then L[m]={} for l in (SS[m].Source.."\n"):gmatch("(.-)\n") do L[m][#L[m]+1]=l end end
   local a0=lo while a0>1 and lo-a0<4 and not L[m][a0]:find("add%(") do a0-=1 end txt=table.concat(L[m],"\n",a0,math.min(#L[m],hi+2)) end
  fp[n]=string.format("%08x",bit32.bxor(djb(ser(sh).."|"..txt),hh)) end end
 return fp,hp end
function G.fpStore(play,fp,hp) local old={} local raw=SS:GetAttribute("GatesFP_"..play)
 if raw then for n,h in raw:gmatch("(%d+)=(%x+)") do old[tonumber(n)]=h end end for n,h in pairs(fp) do old[n]=h end
 local o={} for n,h in pairs(old) do o[#o+1]=n.."="..h end table.sort(o) SS:SetAttribute("GatesFP_"..play,table.concat(o,";"))
 SS:SetAttribute("GatesFPH_"..play,table.concat(hp,";")) end
function G.changed(play) local P=require(SS[play]:Clone()) local F,X,all=P.load() local fp,hp=G.fpAll(play,all,1,P.NSHOT)
 local old={} local raw=SS:GetAttribute("GatesFP_"..play) or "" for n,h in raw:gmatch("(%d+)=(%x+)") do old[tonumber(n)]=h end
 local ch={} for n=1,P.NSHOT do if fp[n] and fp[n]~=old[n] then ch[#ch+1]=n end end
 local oh={} for e in (SS:GetAttribute("GatesFPH_"..play) or ""):gmatch("[^;]+") do oh[e]=true end local hn={} for _,e in ipairs(hp) do if not oh[e] then hn[#hn+1]=e:match("^[^:]+") end end
 return ch,(#hn>0 and ("helpers changed: "..table.concat(hn,",").." (every shot counts as changed)") or "") end
function G.module(play,modName,opt) local P=require(SS[play]:Clone()) local F,X,all=P.load() local l={}
 for n=1,P.NSHOT do if all[n] and G.shotMod(all[n])==modName then l[#l+1]=n end end
 if #l==0 then return "no shots in module "..modName end return G.shots(play,l,opt) end
function G.shots(play,list,opt)
 if list=="changed" then local ch,note=G.changed(play) if #ch==0 then return "NO CHANGED SHOTS "..note end local r=G.shots(play,ch,opt) return (note~="" and (note.."\n") or "")..r end
 opt=opt or {} local l={} for _,n in ipairs(list) do l[#l+1]=n end table.sort(l) local outs={} local okAll=true local i=1 local fulls={}
 while i<=#l do local a=l[i] local b=a while l[i+1]==b+1 do i+=1 b=l[i] end
  local o={} for k,v in pairs(opt) do o[k]=v end o.noLast=true o.maxChars=o.maxChars or 1500 local r=tostring(G.run(play,a,b,o))
  if not r:find("^GATES OK") then okAll=false end if (_G.GatesFull or "")~="" then fulls[#fulls+1]=_G.GatesFull end outs[#outs+1]=(a==b and tostring(a) or (a.."-"..b))..": "..r i+=1 end
 _G.GatesFull=table.concat(fulls,"\n") pcall(function() PluginManager():CreatePlugin():SetSetting("GatesFull",{play=play,shots=table.concat(l,","),time=os.time(),text=G.u8(_G.GatesFull)}) end)
 if not opt.noLast then pcall(function() PluginManager():CreatePlugin():SetSetting("GatesLast",{play=play,shots=table.concat(l,","),partial=true,time=os.time(),ok=okAll,nfail=okAll and 0 or 1,studio=tostring(SS:GetAttribute("StudioName"))}) end) end
 return (okAll and "GATES OK shots " or "FAIL shots ")..table.concat(l,",").."\n"..table.concat(outs,"\n")
end
function G.selftest()
 local V3=Vector3.new local O=V3(20000,0,20000)
 local src=SS.AssetLibrary.Characters:FindFirstChild("Waldzioo") if not src then return "SELFTEST FAIL: no AssetLibrary.Characters.Waldzioo" end
 local old=workspace:FindFirstChild("MyFilm") if old then old.Name="MyFilm_STBAK" end
 local cam=workspace.CurrentCamera local camCF,fov=cam.CFrame,cam.FieldOfView
 local mf=Instance.new("Folder") mf.Name="MyFilm" local cast=Instance.new("Folder") cast.Name="Cast" cast.Parent=mf
 local fx=Instance.new("Folder") fx.Name="FX" fx.Parent=mf local set=Instance.new("Model") set.Name="STSet" set.Parent=mf
 local mod=nil local res={} local miss={}
 local ok,err=pcall(function()
  local function part(par,nm,size,cf) local p=Instance.new("Part") p.Name=nm p.Anchored=true p.Size=size p.CFrame=cf p.Material=Enum.Material.Wood p.Parent=par return p end
  part(set,"Ground",V3(120,1,120),CFrame.new(O-V3(0,0.5,0)))
  part(set,"Table",V3(4,3,3),CFrame.new(O+V3(12,1.5,0)))
  local bx=Instance.new("Model") bx.Name="STBox" part(bx,"Box",V3(1,1,1),CFrame.new(O+V3(12,3.1,0))) bx.Parent=fx
  part(set,"Wall",V3(4,3,0.5),CFrame.new(O+V3(20,1.5,0)))
  local car=Instance.new("Model") car.Name="STCar" local cp0=part(car,"Body",V3(2,1,3),CFrame.new(O.X,-1000,O.Z)) car.PrimaryPart=cp0 car:SetAttribute("Front",V3(0,0,1)) car.Parent=fx
  part(set,"Koc",V3(3,0.3,4),CFrame.new(O+V3(-20,0.15,10)))
  local lp=Instance.new("Model") lp.Name="STLaptop" part(lp,"Base",V3(1.4,0.1,1),CFrame.new(O+V3(13,3.6,-0.6))*CFrame.Angles(0,0,math.rad(90))) lp.Parent=fx
  local pl=Instance.new("Model") pl.Name="STPlansza" local plp=part(pl,"Board",V3(3,2,0.2),CFrame.new(O.X,-1000,O.Z)) pl.Parent=fx
  local pw=part(set,"Poduszka",V3(2,0.6,1.4),CFrame.new(O.X,-1000,O.Z))
  local gk=Instance.new("Model") gk.Name="STGarnek" part(gk,"Pot",V3(1,1.4,1),CFrame.new(O+V3(11,3.5,1))*CFrame.Angles(math.rad(90),0,0)) gk.Parent=fx
  mf.Parent=workspace
  -- every part anchored: fake accessories (anchored handles far away) get auto-welded and would pull unanchored limbs to them
  local function mk(nm) local m=src:Clone() m.Name=nm for _,p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then p.Anchored=true end end m.Parent=cast return m end
  local A,B=mk("ST_A"),mk("ST_B")
  for _,t in ipairs({"Hat","Hair"}) do local a=Instance.new("Accessory") a.Name="ST"..t a.AccessoryType=Enum.AccessoryType[t]
   local h=Instance.new("Part") h.Name="Handle" h.Size=V3(0.2,0.2,0.2) h.Transparency=1 h.Anchored=true h.CanCollide=false h.CanQuery=false h.CFrame=CFrame.new(O-V3(0,60,0)) h.Parent=a a.Parent=A end
  A:SetAttribute("HairFixed",nil)
  A:PivotTo(CFrame.new(O)) local lo=math.huge for _,fn in ipairs({"LeftFoot","RightFoot"}) do local p=A:FindFirstChild(fn) if p then lo=math.min(lo,p.Position.Y-p.Size.Y/2) end end
  local foff=O.Y-lo
  task.wait() for _,m in ipairs({A,B}) do local o=(m.RightHand.Position-m.HumanoidRootPart.Position).Magnitude if o>4 then error("scene broken: "..m.Name.." hand "..math.floor(o).." studs from the root") end end
  local function stand(m,p) m:PivotTo(CFrame.new(p+V3(0,foff,0))) end
  local function hide(m) m:PivotTo(CFrame.new(O.X,-1000,O.Z)) end
  local function mv(tg) return function(F,t,X,sh) local u=t/sh.d return tg+V3(-3+6*u,4,-12),tg+V3(0,3,0) end end
  local S={}
  S[1]={n=1,d=1.5,cast={"ST_A"},cam=function() return O+V3(0,4,-12),O+V3(0,3,0) end,pose=function() stand(A,O) hide(B) end}
  S[2]={n=2,d=1.5,cast={"ST_A","ST_B"},cam=mv(O),pose=function() stand(A,O) stand(B,O+V3(0.4,0,0)) end}
  S[3]={n=3,d=1.5,cast={"ST_A"},cam=mv(O),pose=function() stand(A,O+V3(0,2.5,0)) hide(B) end}
  S[4]={n=4,d=1.5,cast={"ST_A"},cam=mv(O+V3(10,0,0)),pose=function() stand(A,O+V3(8,0,-3)) hide(B) end}
  local function carAt(p) car:PivotTo(CFrame.new(p)) end
  S[5]={n=5,d=1.5,cast={"ST_A"},cam=mv(O),pose=function(t) stand(A,O+V3(6*(math.floor(t*60+0.5)%2),0,0)) hide(B) carAt(V3(O.X,-1000,O.Z)) end}
  S[6]={n=6,d=1.5,cast={"ST_A"},cam=mv(O),pose=function() stand(A,O) stand(B,O+V3(0,0,-6)) end}
  S[7]={n=7,d=1.5,cast={"ST_A"},cam=mv(O),pose=function() stand(A,O) stand(B,O+V3(2,0,0)) end}
  S[8]={n=8,d=1.5,cast={"ST_A"},cam=mv(O+V3(14,0,0)),pose=function(t) stand(A,O) hide(B) carAt(O+V3(20,0.5,-8+16*t/1.5)) end}
  local LB=Instance.new("Accessory") LB.Name="STLong" LB.AccessoryType=Enum.AccessoryType.Hair local lbh=Instance.new("Part") lbh.Name="Handle" lbh.Size=V3(1.6,3,1.6) lbh.Anchored=true lbh.CanCollide=false lbh.CFrame=CFrame.new(O.X,-1000,O.Z) lbh.Parent=LB LB.Parent=B
  local C=mk("ST_C") C:PivotTo(CFrame.new(O.X,-1000,O.Z))
  S[9]={n=9,d=1.5,cast={"ST_C"},cam=function(F,t,X,sh) local u=t/sh.d return O+V3(14+4*u,4,-12),O+V3(20,3,-1) end,pose=function() hide(B) hide(A) carAt(V3(O.X,-1000,O.Z)) stand(C,O+V3(20,0,-3)) local hh=C.RightHand.Position C:PivotTo(C:GetPivot()+V3(0,0,-0.6-hh.Z+O.Z)) plp.CFrame=CFrame.new(C.RightHand.Position) end}
  S[10]={n=10,d=1.5,cast={"ST_A"},cam=function(F,t,X,sh) local u=t/sh.d return O+V3(-16+3*u,4,-6),O+V3(-10,1,0) end,pose=function() hide(C) plp.CFrame=CFrame.new(O.X,-1000,O.Z) A:PivotTo(CFrame.new(O+V3(-10,1.2,0))*CFrame.Angles(math.rad(-90),0,0)) local hd=A.Head
   local hyy=math.abs(hd.CFrame.UpVector.Y)*hd.Size.Y/2+math.abs(hd.CFrame.RightVector.Y)*hd.Size.X/2+math.abs(hd.CFrame.LookVector.Y)*hd.Size.Z/2 pw.CFrame=CFrame.new(hd.Position.X,hd.Position.Y-hyy+0.3-0.3,hd.Position.Z) end}
  S[11]={n=11,d=1.5,cast={"ST_B"},cam=mv(O),pose=function() pw.CFrame=CFrame.new(O.X,-1000,O.Z) hide(A) hide(C) stand(B,O) lbh.CFrame=B.UpperTorso.CFrame*CFrame.new(0,0.2,-0.6) end}
  _G.GATES_ST=S
  mod=Instance.new("ModuleScript") mod.Name="PlaySelfTest"
  mod.Source=[[local P={} local S=_G.GATES_ST P.NSHOT=#S
local F={Cast=workspace.MyFilm.Cast,fx=function() return workspace.MyFilm.FX end}
local X={get=function(_,nm) return workspace.MyFilm.Cast:FindFirstChild(nm) end}
function P.load() return F,X,S end
function P.prep() end
function P.apply(F,X,sh,t) sh.pose(t) local p,l=sh.cam(F,t,X,sh) workspace.CurrentCamera.CFrame=CFrame.lookAt(p,l) workspace.CurrentCamera.FieldOfView=60 P.LASTCAM={p,l} end
function P.frame(n,t) P.apply(F,X,S[n],t) end
function P.warm() end
return P]]
  mod.Parent=SS
  local why="selftest: fake play / backup scene"
  local base={all=true,noLast=true,sets={set},skip={preflight=true,floor=true,cast=true,quality=true,seats=true},skipWhy={preflight=why,floor=why,cast=why,quality=why,seats=why}}
  local r=tostring(G.run("PlaySelfTest",1,#S,base)) r=r.."\n"..tostring(_G.GatesFull or "").."\n"..tostring(_G.GatesWarn or "") _G.GATES_STR=r -- 28.11.2026: output is grouped, the planted errors are looked up in the full list
  for _,e in ipairs({{"static | 1 |","static(1)"},{"bodies | 2 |","bodies(2)"},{"float | 3 |","float(3)"},{"onsurface | 4 |","onsurface(4)"},{"ST_A has Hat+Hair","hair"},{"posejump | 5 |","posejump(5)"},{"offcast | 6 |","offcast(6)"},{"crowdgap | 7 |","crowdgap(7)"},{"vehpath | 8 |","vehpath(8)"},{"STGarnek not upright","bodyprop"},{"STLaptop not upright","propupright"},{"cloth |","cloth"},{"heldwall | 9 |","heldwall(9)"},{"pillowhead | 10 |","pillowhead(10)"},{"hairchest | 11 |","hairchest(11)"},{"hook | first 10 s","hook"}}) do
   if r:find(e[1],1,true) then res[#res+1]=e[2] else miss[#miss+1]=e[2] end end
  local o2={all=true,noLast=true,sets={set},skip={static=true,preflight=true,floor=true,cast=true,quality=true,seats=true},skipWhy=base.skipWhy}
  local r2=tostring(G.run("PlaySelfTest",1,1,o2))
  if r2:find("SKIPPED opt.skip",1,true) then res[#res+1]="skipWhy" else miss[#miss+1]="skipWhy(MUST1)" end
  local r3=tostring(G.run("PlaySelfTest",1,1,{accept=true,noLast=true}))
  if r3:find("ACCEPT REFUSED",1,true) then res[#res+1]="acceptReason" else miss[#miss+1]="acceptReason(MUST2)" end
  local r4=tostring(G.shots("PlaySelfTest",{4,2},base)) r4=r4.."\n"..tostring(_G.GatesFull or "")
  if r4:find("bodies | 2 |",1,true) and r4:find("onsurface | 4 |",1,true) and not r4:find("float | 3 |",1,true) then res[#res+1]="shots" else miss[#miss+1]="shots(OBOW8)" end
  SS:SetAttribute("GatesOK_PlaySelfTest",nil)
 end)
 pcall(function() mf:Destroy() end) if mod then pcall(function() mod:Destroy() end) end _G.GATES_ST=nil
 if old then old.Name="MyFilm" end cam.CFrame=camCF cam.FieldOfView=fov
 local out
 if not ok then out="SELFTEST FAIL: error "..tostring(err):sub(1,200)
 elseif #miss>0 then out="SELFTEST FAIL: gates did not report "..table.concat(miss,", ").." (ok: "..table.concat(res,", ")..")"
 else out="SELFTEST OK "..#res.."/"..#res end
 pcall(function() PluginManager():CreatePlugin():SetSetting("GatesSelfTest",{ok=(out:find("^SELFTEST OK")~=nil),time=os.time(),text=out,studio=tostring(SS:GetAttribute("StudioName"))}) end)
 return out
end


-- 0bz fixers (26.11.2026 "Sny")
function G.fixFrames(model,d)
 local pats={"^Rama","^Okno","^Szyb","^Parapet","^Jamb","^Drzwi","^Prog"}
 local function isF(p) for _,pt in ipairs(pats) do if p.Name:find(pt) then return true end end return false end
 local saved={} for _,p in ipairs(model:GetDescendants()) do if p:IsA("BasePart") then saved[p]={p.CanQuery,p.Size} p.CanQuery=true end end
 local ok,r=pcall(require(SS.ZGrow:Clone()).fix,{model},5,d or 0.07,function(p) return not isF(p) end)
 local big=0 for p,v in pairs(saved) do p.CanQuery=v[1] if (p.Size-v[2]).Magnitude>0.4 then big+=1 end end
 if _G.GatesZF then _G.GatesZF[model:GetFullName()]=nil end
 return "fixFrames "..model.Name..": "..tostring(r)..(big>0 and (" | WARN "..big.." parts grew > 0.4 - check a screenshot") or "")
end
function G.fixFidelity(roots)
 local n=0 roots=roots or {workspace.MyFilm}
 for _,r in ipairs(roots) do for _,p in ipairs(r:GetDescendants()) do if p:IsA("MeshPart") and p.RenderFidelity~=Enum.RenderFidelity.Precise and not (workspace.MyFilm:FindFirstChild("Cast") and p:IsDescendantOf(workspace.MyFilm.Cast)) then
  local ok=pcall(function() p.RenderFidelity=Enum.RenderFidelity.Precise end) if ok then n+=1 end end end end
 return "fixFidelity: "..n.." MeshParts -> Precise"
end
-- 28.11.2026 ("Czapki": "jakość miejsc z zewnątrz i wewnątrz słabsza niż kiedyś"): G.detailShots(play,list,opt) = DETAIL GATE
-- measured in the frame (lokacje.md 0cg). For each shot at the middle of its duration: a 12x20 ray grid inside the 9:16 crop
-- (300 studs); cast and FX are see-through (the set BEHIND the characters is measured). Classes:
--   bare   = plain big block (largest face >= 48 studs^2, Plastic/SmoothPlastic, not MeshPart, no Texture/Decal/SurfaceGui/SA)
--   object = a MeshPart, a part with Decal/SurfaceGui (poster, sign), or a part of a Model with < 400 parts (furniture, store
--            models); characters (Humanoid) are not objects -> distinct objects counted
-- FAIL: bare > opt.maxBare (0.30) of the set rays, or < opt.minObj (6) distinct objects in frame. Shot field detailOK=true =
-- planned insert (calendar, phone screen, board close-up) is skipped. Calibrated on "Czapki": boisko 16-28 objects, the
-- weak rooms 1-5 (bedroom, living room, hall, canteen).
function G.detailShots(play,list,opt) opt=opt or {} local P=require(SS[play]:Clone()) local F,X,all=P.load()
 local out={} local fails={} local cam=workspace.CurrentCamera
 local function plainBig(p) if p:IsA("MeshPart") or p.Transparency>=0.5 then return false end local s=p.Size
  if math.max(s.X*s.Y,s.X*s.Z,s.Y*s.Z)<48 then return false end
  if p:FindFirstChildOfClass("Texture") or p:FindFirstChildOfClass("Decal") or p:FindFirstChildOfClass("SurfaceGui") or p:FindFirstChildOfClass("SurfaceAppearance") then return false end
  return p.Material==Enum.Material.SmoothPlastic or p.Material==Enum.Material.Plastic end
 local function obj(p) local m=p.Parent if m and m:FindFirstChildOfClass("Humanoid") then return nil end if m and m:IsA("Model") then local n=0 for _,q in ipairs(m:GetDescendants()) do if q:IsA("BasePart") then n+=1 if n>=400 then break end end end if n<400 then return m end end
  if p:IsA("MeshPart") or p:FindFirstChildOfClass("SpecialMesh") or p:FindFirstChildOfClass("Decal") or p:FindFirstChildOfClass("SurfaceGui") then return p end return nil end
 if list=="all" then list={} for i=1,P.NSHOT do list[i]=i end end
 for _,n in ipairs(list) do local sh=all[n] if sh and sh.d>0 and not sh.detailOK then
  P.frame(n,sh.d*0.5) local vs=cam.ViewportSize local cw=vs.Y*9/16 local x0=(vs.X-cw)/2
  local rp=RaycastParams.new() local ex={} local cast=workspace.MyFilm:FindFirstChild("Cast") if cast then table.insert(ex,cast) end local fx=workspace.MyFilm:FindFirstChild("FX") if fx then table.insert(ex,fx) end
  rp.FilterDescendantsInstances=ex rp.FilterType=Enum.RaycastFilterType.Exclude
  local setN,bareN=0,0 local objs={} local nobj=0 local bareNames={}
  for iy=0,19 do for ix=0,11 do local ray=cam:ViewportPointToRay(x0+(ix+0.5)*cw/12,(iy+0.5)*vs.Y/20)
   local h=workspace:Raycast(ray.Origin,ray.Direction*300,rp)
   if h and h.Instance then setN+=1 local p=h.Instance
    if plainBig(p) then bareN+=1 bareNames[p.Name]=(bareNames[p.Name] or 0)+1 else local o=obj(p) if o and not objs[o] then objs[o]=true nobj+=1 end end end end end
  local bare=setN>0 and bareN/setN or 0 local bad={}
  if bare>(opt.maxBare or 0.30) then table.insert(bad,string.format("bare %d%%",math.floor(bare*100))) end
  if nobj<(opt.minObj or 6) and setN>=96 then table.insert(bad,"objects "..nobj) end
  local top={} for k,v in pairs(bareNames) do table.insert(top,{k,v}) end table.sort(top,function(a,b) return a[2]>b[2] end)
  local tb="" for i=1,math.min(3,#top) do tb..=top[i][1].."x"..top[i][2].." " end
  if #bad>0 then table.insert(fails,n) end
  if #bad>0 or not opt.failsOnly then table.insert(out,string.format("%s %d %s | bare %d%% objects %d set %d%%%s",#bad>0 and "FAIL" or "ok",n,tostring(sh.L or ""),math.floor(bare*100),nobj,math.floor(setN/2.4),#bad>0 and (" <- "..table.concat(bad,", ").." | "..tb) or "")) end
 end end
 table.insert(out,#fails==0 and "DETAIL OK" or ("DETAIL FAIL shots "..G.ranges(setmetatable((function() local t={} for _,v in ipairs(fails) do t[v]=true end return t end)(),{})))) return table.concat(out,"\n")
end
return G
