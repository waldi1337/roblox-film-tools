-- ZGrow (Nocowanka, 06.11.2026): z-fight fixer that converges where ZFight.fixAll oscillates.
-- Put as ModuleScript ServerStorage.ZGrow (needs ServerStorage.ZFight for Z.scan).
-- G.fix({roots}, passes, d, skipFn): for every visible coplanar pair (normal.Y > -0.9) the smaller part
-- (tie: the one further along the normal) GROWS by d through the shared face only (face moves +d outward).
-- Never shrinks, so it cannot oscillate. Skip store-model views (Widok) and hand-layered templates via skipFn.
-- Back up the set first (ServerStorage.SLBackup) and restore if the visible-pair count goes up.
local Z=require(game.ServerStorage.ZFight)
local G={}
local function axisOf(x,n) local cf=x.CFrame local bi,bd=1,-1 for i,v in ipairs({cf.RightVector,cf.UpVector,cf.LookVector}) do local d=math.abs(v:Dot(n)) if d>bd then bd=d bi=i end end return bi end
local function vol(p) return p.Size.X*p.Size.Y*p.Size.Z end
function G.fix(roots,passes,d,skip)
 d=d or 0.07 passes=passes or 10
 local log={}
 for pass=1,passes do local tot=0
  for _,root in ipairs(roots) do
   local res=Z.scan(root,0.055,false) local done={}
   for _,r in ipairs(res) do local p,q,n=r[1],r[2],r[5]
    if n.Y>-0.9 and not done[p] and not done[q] and not (skip and (skip(p) or skip(q))) then
     local small=p
     local vp,vq=vol(p),vol(q)
     if vq<vp-1e-6 then small=q elseif math.abs(vq-vp)<=1e-6 then if q.Position:Dot(n)>p.Position:Dot(n) then small=q end end
     local i=axisOf(small,n) local sz=small.Size
     local add=Vector3.new(i==1 and d or 0,i==2 and d or 0,i==3 and d or 0)
     local cf=small.CFrame small.Size=sz+add small.CFrame=cf+n*(d/2)
     local h=small:GetAttribute("Home") if typeof(h)=="CFrame" then small:SetAttribute("Home",h+n*(d/2)) end
     done[small]=true tot+=1 end end
   task.wait() end
  table.insert(log,"p"..pass..":"..tot) if tot==0 then break end end
 return table.concat(log," ") end
return G
