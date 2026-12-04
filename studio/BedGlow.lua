-- BedGlow (Latarnie, 13.11.2026): two permanent helpers. Paste into the film's world/helper module (W = module table,
-- V/C/CF = Vector3.new/Color3.fromRGB/CFrame.new). Call W.unglowAll() in P.place so hidden face-GUI eyes come back in other shots.
--   W.lieBed(F, model, bedModel[, headGap])  -> lies the character IN the bed: head at the headboard, back on the mattress top
--   W.glow(F, model, k)                      -> glowing eyes that REPLACE the Faces3 GUI eyes (no double eyes), k 0..1
local V,C,CF=Vector3.new,Color3.fromRGB,CFrame.new
local W={}
-- glowing eyes that REPLACE the face-GUI eyes (no double eyes): hides the GUI eye whites + lids and puts neon ellipsoids exactly on them
function W.glow(F,m,k,name)
 name=name or ("Glow_"..m.Name) local hd=m.Head local fx=F.fx()
 local gui for _,g in ipairs(hd:GetChildren()) do if g:IsA("SurfaceGui") and g.Enabled and g.Name:sub(1,3)=="DF_" then gui=g end end
 local eyes={}
 for _,g in ipairs(hd:GetChildren()) do if g:IsA("SurfaceGui") and g.Name:sub(1,3)=="DF_" then
  for _,fr in ipairs(g:GetChildren()) do if fr:IsA("Frame") then local px,py=fr.Position.X.Scale,fr.Position.Y.Scale
   local isEye=math.abs(fr.Size.X.Scale-0.2)<0.03 and math.abs(fr.Size.Y.Scale-0.235)<0.03
   local nearEye=(math.abs(px-0.335)<0.02 or math.abs(px-0.665)<0.02) and py>0.33 and py<0.47
   if isEye or nearEye then fr.Visible=(k<=0.01) fr:SetAttribute("HidEye",k>0.01 or nil) end
   if isEye and g==gui then eyes[#eyes+1]=fr end end end end end
 local sx,sy,sz=hd.Size.X,hd.Size.Y,hd.Size.Z
 for i=1,2 do local e=fx:FindFirstChild(name..i)
  if not e then e=Instance.new("Part") e.Name=name..i e.Anchored=true e.CanCollide=false e.CanQuery=false e.CastShadow=false e.Material=Enum.Material.Neon e.Color=C(255,214,70) e.Size=V(1,1,1)
   local sm=Instance.new("SpecialMesh",e) sm.MeshType=Enum.MeshType.Sphere local pl=Instance.new("PointLight",e) pl.Color=C(255,210,80) pl.Range=3 pl.Shadows=false e.Parent=fx end
  local fr=eyes[i]
  if fr and k>0.01 then local u=fr.Position.X.Scale local v=fr.Position.Y.Scale
   e.Mesh.Scale=V(fr.Size.X.Scale*sx*1.05,fr.Size.Y.Scale*sy*0.8,0.06)
   e.CFrame=hd.CFrame*CF(-(u-0.5)*sx,(0.5-v)*sy,-sz/2-0.03) e.Transparency=1-k e.PointLight.Brightness=1.4*k
  else e.CFrame=CF(0,-900,0) end end
end
function W.unglowAll()
 for _,m in ipairs(workspace.MyFilm.Cast:GetChildren()) do local hd=m:FindFirstChild("Head") if hd then for _,g in ipairs(hd:GetChildren()) do if g:IsA("SurfaceGui") then for _,fr in ipairs(g:GetChildren()) do if fr:GetAttribute("HidEye") then fr.Visible=true fr:SetAttribute("HidEye",nil) end end end end end end
end
-- bed geometry from WORLD-axis raycasts (never from the bounding box): long axis, headboard = higher end, mattress/quilt top
function W.bedInfo(bed)
 if bed:GetAttribute("BedTop2") then return bed:GetAttribute("BedDir"),bed:GetAttribute("BedHead"),bed:GetAttribute("BedTop2") end
 local cf,sz=bed:GetBoundingBox() local c=cf.Position local R=math.max(sz.X,sz.Z)*0.75
 local rp=RaycastParams.new() rp.FilterType=Enum.RaycastFilterType.Include rp.FilterDescendantsInstances={bed}
 local function top(p) local h=workspace:Raycast(V(p.X,c.Y+20,p.Z),V(0,-40,0),rp) return h and h.Position.Y or nil end
 local function extent(ax) local lo,hi=nil,nil for d=-R,R,0.1 do if top(c+ax*d) then lo=lo or d hi=d end end return lo or 0,hi or 0 end
 local xl,xh=extent(V(1,0,0)) local zl,zh=extent(V(0,0,1))
 local L,lo,hi if (xh-xl)>=(zh-zl) then L,lo,hi=V(1,0,0),xl,xh else L,lo,hi=V(0,0,1),zl,zh end
 local mid=c+L*((lo+hi)/2) local len=hi-lo
 local hp,hm=-1e9,-1e9 for f=0.38,0.5,0.02 do hp=math.max(hp,top(mid+L*len*f) or -1e9) hm=math.max(hm,top(mid-L*len*f) or -1e9) end
 local dir=(hp>=hm) and L or -L
 local t=-1e9 for f=-0.25,0.25,0.05 do t=math.max(t,top(mid+L*len*f) or -1e9) end
 local headEnd=mid+dir*(len*0.5)
 bed:SetAttribute("BedDir",dir) bed:SetAttribute("BedHead",headEnd) bed:SetAttribute("BedTop2",t)
 return dir,headEnd,t
end
function W.lieBed(F,m,bed,headGap)
 local dir,headEnd,t=W.bedInfo(bed) local s=m:GetScale()
 local target=headEnd-dir*((headGap or 1.45)*s)
 local hips=target-dir*2.05*s
 local best,bp
 for _,yw in ipairs({0,90,180,-90}) do F.lieAt(m,V(hips.X,t,hips.Z),yw,0.55) local an=m.Humanoid:FindFirstChildOfClass("Animator") if an then an:StepAnimations(0) end
  local d=(m.Head.Position-target) d=V(d.X,0,d.Z).Magnitude if not best or d<best then best,bp=d,yw end end
 F.lieAt(m,V(hips.X,t,hips.Z),bp,0.55)
 local lo=1e9 for _,n in ipairs({"UpperTorso","LowerTorso","Head"}) do local p=m[n] local c,h=p.CFrame,p.Size/2
  for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do lo=math.min(lo,(c*CF(h.X*sx,h.Y*sy,h.Z*sz)).Y) end end end end
 m:PivotTo(m:GetPivot()+V(0,t+0.03-lo,0))
 return m,bp
end
return W
