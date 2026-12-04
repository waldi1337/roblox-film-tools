-- ServerStorage.<XX>FIT (ModuleScript) - automatic 9:16 framing ("Kamienie", 13.11.2026). Copy per film, set SETS to the film's set names.
-- Usage inside Play.apply, right after `local pos, look, fov = sh.cam(F, t, X, sh)` (see CropFit.lua for the full block):
--   bx = FIT.boxes(X, F, {"Waldzioo", "Dziadek", "fx:Kam5", "set:ZegarFace", "fx:Z*"})   -- characters / FX models / set parts
--   pos, look, fov = FIT.solve(pos, look, fov, bx, {pair=true, keepDir=false, fillW=0.82, noBoom=false, zoom=1}, sh.n)
-- What it does: keeps the authored camera direction (pitch clamped -32..-4 deg), moves the camera so the WHOLE bodies
-- (head top to feet) fill fillW of the 9:16 width with head top at 15 % and feet at 90 % of the crop height;
-- pair=true puts the camera on the perpendicular of the line between the first two characters (both faces visible);
-- if solid set geometry blocks the camera, tries yaw offsets (cached per shot in _G.KAYAW) and finally "booms" the camera
-- in front of the obstacle with a wider FOV (max 74); thin foreground clutter (< 22 studs) on the camera->subject line is hidden.
-- Set parts must have CanQuery=true (raycasts) - set it once on all sets at film start.
local FIT={}
local V=Vector3.new
local SETS={"Rynek","Miasto","Dom","Most","Szkola","Gabinet","Klasa","Zajezdnia","Park"}
local function charBox(m)
 local hrp=m:FindFirstChild("HumanoidRootPart") if not hrp or hrp.Position.Y<-500 then return nil end
 local s=m:GetScale() local hd=m:FindFirstChild("Head") if not hd then return nil end
 local top=hd.Position.Y+hd.Size.Y*0.5+0.5*s
 local bot=math.huge for _,n in ipairs({"LeftFoot","RightFoot","LeftLowerLeg","RightLowerLeg"}) do local f=m:FindFirstChild(n) if f then bot=math.min(bot,f.Position.Y-f.Size.Y*0.5) end end
 local c=(hrp.Position+hd.Position)/2 local w=1.45*s
 return V(c.X-w,bot-0.1,c.Z-w),V(c.X+w,top,c.Z+w),c
end
local function partBox(o)
 local cf,sz if o:IsA("Model") then cf,sz=o:GetBoundingBox() elseif o:IsA("BasePart") then cf,sz=o.CFrame,o.Size else return nil end
 if cf.Position.Y<-500 then return nil end
 local mn,mx=V(1e9,1e9,1e9),V(-1e9,-1e9,-1e9)
 for _,a in ipairs({-1,1}) do for _,b in ipairs({-1,1}) do for _,c in ipairs({-1,1}) do local p=cf*V(a*sz.X/2,b*sz.Y/2,c*sz.Z/2) mn=mn:Min(p) mx=mx:Max(p) end end end
 return mn,mx,cf.Position
end
function FIT.boxes(X,F,list)
 local out={} local fx=workspace.MyFilm:FindFirstChild("FX") local cast=workspace.MyFilm:FindFirstChild("Cast")
 for _,s in ipairs(list) do
  if s:sub(1,3)=="fx:" then local nm=s:sub(4)
   if fx then if nm:sub(-1)=="*" then local pre=nm:sub(1,-2) for _,o in ipairs(fx:GetChildren()) do if o.Name:sub(1,#pre)==pre then local a,b=partBox(o) if a then out[#out+1]={a,b,false} end end end
    else local o=fx:FindFirstChild(nm) if o then local a,b,c=partBox(o) if a then out[#out+1]={a,b,false,c} end end end end
  elseif s:sub(1,4)=="set:" then local p=workspace.MyFilm:FindFirstChild(s:sub(5),true) if p then local a,b,c=partBox(p) if a then out[#out+1]={a,b,false,c} end end
  else local m=cast and cast:FindFirstChild(s) if m then local a,b,c=charBox(m) if a then out[#out+1]={a,b,true,c} end end end
 end
 return out
end
local function corners(bx) local t={} for _,b in ipairs(bx) do local a,c=b[1],b[2] for _,x in ipairs({a.X,c.X}) do for _,y in ipairs({a.Y,c.Y}) do for _,z in ipairs({a.Z,c.Z}) do t[#t+1]=V(x,y,z) end end end end return t end
local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Include
local function blockDist(from,to)
 local inc={} for _,n in ipairs(SETS) do local m=workspace.MyFilm:FindFirstChild(n) if m then inc[#inc+1]=m end end
 rp.FilterDescendantsInstances=inc
 local d=to-from local L=d.Magnitude if L<0.01 then return nil end local u=d/L local o=from local done=0
 for i=1,8 do local r=workspace:Raycast(o,u*(L-done),rp) if not r then return nil end local p=r.Instance local sz=p.Size local mn=math.min(sz.X,sz.Y,sz.Z)
  local thin=(mn<0.5 and math.max(sz.X,sz.Y,sz.Z)<6) or p.Transparency>0.4 or p.Name:match("Leaves") or p.Name:match("Leaf") or p.Name=="Woda" or p.Name=="Szyba" or p.Name=="Glass"
  local dd=(r.Position-from).Magnitude if not thin then return dd end done=dd+0.05 o=from+u*done end
 return nil
end
FIT.blockDist=blockDist
function FIT.solve1(pos,look,fov,bx,opt)
 opt=opt or {}
 local dir=(look-pos) if dir.Magnitude<0.01 then dir=V(0,0,-1) end dir=dir.Unit
 local nchar=0 local chars={} for _,b in ipairs(bx) do if b[3] then nchar+=1 chars[#chars+1]=b end end
 if nchar>0 and not opt.keepDir then
  local h=V(dir.X,0,dir.Z) if h.Magnitude<0.05 then h=V(0,0,-1) end h=h.Unit
  if opt.pair and #chars>=2 then local a,b=chars[1][4],chars[2][4] local ln=V(b.X-a.X,0,b.Z-a.Z) if ln.Magnitude>0.5 then local pp=V(-ln.Z,0,ln.X).Unit local sg=(pp:Dot(-h)>0) and 1 or -1 h=(-(pp*sg)*0.8+h*0.2).Unit end end
  local pitch=math.asin(math.clamp(dir.Y,-1,1)) pitch=math.clamp(pitch,math.rad(opt.pmin or -32),math.rad(opt.pmax or -4))
  dir=(h*math.cos(pitch)+V(0,math.sin(pitch),0)).Unit
 end
 local cs=corners(bx) local mn,mx=V(1e9,1e9,1e9),V(-1e9,-1e9,-1e9) for _,p in ipairs(cs) do mn=mn:Min(p) mx=mx:Max(p) end
 local c=(mn+mx)/2
 local tanV=math.tan(math.rad(fov)/2) local tanH=tanV*9/16
 local fillW=opt.fillW or (nchar>0 and 0.82 or 0.62)
 local yT=1-2*(opt.top or (nchar>0 and 0.15 or 0.24)) local yB=1-2*(opt.bot or (nchar>0 and 0.9 or 0.66))
 local D=math.max(4,(mx-mn).Magnitude*1.2) local L=c
 for it=1,7 do
  local cam=L-dir*D local cf=CFrame.lookAt(cam,L,math.abs(dir.Y)>0.97 and V(0,0,-1) or V(0,1,0))
  local x0,x1,y0,y1=1e9,-1e9,1e9,-1e9
  for _,p in ipairs(cs) do local l=cf:PointToObjectSpace(p) local z=math.max(0.3,-l.Z) local x,y=l.X/z/tanH,l.Y/z/tanV x0=math.min(x0,x) x1=math.max(x1,x) y0=math.min(y0,y) y1=math.max(y1,y) end
  local s=math.max((x1-x0)/(2*fillW),(y1-y0)/(yT-yB),0.05)
  local zc=-cf:PointToObjectSpace(c).Z
  local xm=(x0+x1)/2 local ym=(y0+y1)/2 local ydes=(yT+yB)/2*s
  L=L+cf.RightVector*(xm*tanH*zc)+cf.UpVector*((ym-ydes)*tanV*zc)
  D=D*s
 end
 D=D*(opt.zoom or 1)
 local cam=L-dir*D
 local outFov=fov
 FIT.lastBlock=nil if not opt.noBoom then local from=c local bd=blockDist(from,cam) if bd then FIT.lastBlock=bd/(cam-from).Magnitude end if bd then local full=(cam-from).Magnitude local nd=math.max(2.2,bd-0.7) local k=nd/full cam=from+(cam-from)*k local nf=math.deg(2*math.atan(math.tan(math.rad(fov)/2)/math.max(k,0.35))) outFov=math.min(74,nf) L=L+(c-L)*(1-k) end end
 return cam,L,outFov
end
local HID={}
local function unhide() for p,tr in pairs(HID) do if p.Parent then p.Transparency=tr end end HID={} end
FIT.unhide=unhide
local OFFS={0,20,-20,40,-40,65,-65,90,-90,130,-130,180}
function FIT.solve(pos,look,fov,bx,opt,key)
 unhide()
 _G.KAYAW=_G.KAYAW or {}
 local d=(look-pos) local h=V(d.X,0,d.Z) if h.Magnitude<0.05 then h=V(0,0,-1) end h=h.Unit local y=d.Unit.Y
 local function rot(a) local r=math.rad(a) local hh=V(h.X*math.cos(r)-h.Z*math.sin(r),0,h.X*math.sin(r)+h.Z*math.cos(r)) return pos, pos+(hh*math.sqrt(math.max(0,1-y*y))+V(0,y,0))*10 end
 local off=key and _G.KAYAW[key]
 if off==nil then
  local best,bestv=0,-1
  if opt.noBoom or opt.keepDir then best=0 else
  for _,a in ipairs(OFFS) do local p0,l0=rot(a) FIT.solve1(p0,l0,fov,bx,opt) local v=FIT.lastBlock or 1 if v>=0.9 then best=a bestv=v break end if v>bestv then best,bestv=a,v end end end
  off=best if key then _G.KAYAW[key]=off end
 end
 local p0,l0=rot(off) if off==0 then p0,l0=pos,look end
 local cp,cl,cf=FIT.solve1(p0,l0,fov,bx,opt)
 local inc={} for _,n in ipairs(SETS) do local mm=workspace.MyFilm:FindFirstChild(n) if mm then inc[#inc+1]=mm end end rp.FilterDescendantsInstances=inc
 for _,b in ipairs(bx) do for _,tgt in ipairs({(b[1]+b[2])/2, V((b[1].X+b[2].X)/2,b[2].Y-0.6,(b[1].Z+b[2].Z)/2)}) do
   local o=cp for i=1,4 do local r=workspace:Raycast(o,(tgt-o),rp) if not r then break end local p=r.Instance local sz=p.Size if math.max(sz.X,sz.Y,sz.Z)<22 and (r.Position-tgt).Magnitude>1.2 then if HID[p]==nil then HID[p]=p.Transparency p.Transparency=1 end o=r.Position+(tgt-o).Unit*0.05 else break end end end end
 return cp,cl,cf
end
return FIT
