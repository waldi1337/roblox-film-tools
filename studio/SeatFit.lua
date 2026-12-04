-- ServerStorage.SeatFit (ModuleScript) - seats are placed and used from MEASURED geometry, never from a guessed yaw
-- ("Kamienie", 13.11.2026: chairs/benches/throne turned the wrong way again; SKILL 0v).
--   local S = require(SS.SeatFit:Clone())
--   S.measure(model)                      -> forward (world Vector3, the way a sitter looks), seatTop (world y), seatCentre (world)
--                                            stored as attributes SeatFwdL / SeatCL / SeatOK in the model's pivot space,
--                                            so library models are measured once ("S.prepLibrary(folder)").
--   S.place(model, floorPos, target)      -> turns the model about Y so its seat faces `target` (table, room centre, stage)
--                                            and puts the seat centre over floorPos (model bottom on floorPos.Y)
--   S.sit(F, X, name, model, face, back)  -> seats the character on the measured seat, yaw derived from the seat; logs it
--   S.audit(playName, a, b)               -> gate: every logged sitter must face the seat's forward (dot > 0.7) and sit
--                                            within 1.3 studs of its centre; every visible chair next to a table must face it
--   S.sit(F,X,name,m,face,back,along): along = offset along a bench (|along| <= SeatSpan/2); audit accepts any point within SeatSpan (Golebie, 21.11.2026)
--   S.backDir(model)                      -> backrest direction measured by rays (one-mesh deck chairs / armchairs / sofas)
--   S.sitLounger(F,X,name,model,toward,face,lean,legDeg) -> turns the furniture's front to `toward`, back to the backrest,
--                                            hips lowered onto the measured fabric (Bałwany 27.11.2026: never sitOn on a bounding box)
local S = {}
local V = Vector3.new
local SEATNAMES = {"Krzes", "Chair", "Lawk", "Bench", "Fotel", "Armchair", "Tron", "Throne", "Sofa", "Couch", "Kanap", "Seat", "Stolek", "Stool"}
local TABLENAMES = {"Stol", "Table", "Desk", "Biurk", "Lad", "Counter"}
local function has(n, list) for _, k in ipairs(list) do if n:find(k) then return true end end return false end
S.isSeat = function(m) return has(m.Name, SEATNAMES) end
local function parts(m) local t = {} for _, d in ipairs(m:GetDescendants()) do if d:IsA("BasePart") and d.Transparency < 0.95 then t[#t + 1] = d end end if m:IsA("BasePart") then t[#t + 1] = m end return t end
function S.measure(m, force)
	if (not force or m:GetAttribute("SeatPinned")) and m:GetAttribute("SeatOK") then
		local pv = m:GetPivot()
		return pv:VectorToWorldSpace(m:GetAttribute("SeatFwdL")), pv:PointToWorldSpace(m:GetAttribute("SeatCL")).Y, pv:PointToWorldSpace(m:GetAttribute("SeatCL"))
	end
	local ps = parts(m) if #ps == 0 then return nil end
	local saved = {} for _, p in ipairs(ps) do saved[p] = p.CanQuery p.CanQuery = true end
	local mn, mx = V(1e9, 1e9, 1e9), V(-1e9, -1e9, -1e9)
	for _, p in ipairs(ps) do local s = p.Size / 2 for _, a in ipairs({-1, 1}) do for _, b in ipairs({-1, 1}) do for _, c in ipairs({-1, 1}) do local q = p.CFrame * V(a * s.X, b * s.Y, c * s.Z) mn = mn:Min(q) mx = mx:Max(q) end end end end
	local rp = RaycastParams.new() rp.FilterType = Enum.RaycastFilterType.Include rp.FilterDescendantsInstances = {m}
	local step = math.max(0.15, math.min(mx.X - mn.X, mx.Z - mn.Z) / 18)
	local pts = {}
	for x = mn.X + step / 2, mx.X, step do for z = mn.Z + step / 2, mx.Z, step do
		local r = workspace:Raycast(V(x, mx.Y + 1, z), V(0, -(mx.Y - mn.Y) - 2, 0), rp)
		if r then pts[#pts + 1] = V(x, r.Position.Y, z) end
	end end
	for p, q in pairs(saved) do p.CanQuery = q end
	if #pts < 6 then return nil end
	local floor, H = mn.Y, mx.Y - mn.Y
	local bins = {} local bw = 0.15
	for _, p in ipairs(pts) do local h = p.Y - floor if h > 0.2 * H and h < 0.7 * H then local k = math.floor(h / bw) bins[k] = (bins[k] or 0) + 1 end end
	local bk, bn = nil, 0 for k, n in pairs(bins) do if n > bn then bk, bn = k, n end end
	if not bk then return nil end
	local seatY = floor + (bk + 0.5) * bw
	local sc, sn, bc, bn2 = V(0, 0, 0), 0, V(0, 0, 0), 0
	for _, p in ipairs(pts) do
		if math.abs(p.Y - seatY) < 0.3 then sc = sc + p sn = sn + 1 end
		if p.Y > seatY + 1.2 then bc = bc + p bn2 = bn2 + 1 end
	end
	if sn == 0 then return nil end
	sc = sc / sn
	local fwd
	if bn2 >= 3 then bc = bc / bn2 local d = V(sc.X - bc.X, 0, sc.Z - bc.Z) if d.Magnitude > 0.05 then fwd = d.Unit end end
	if not fwd then if m:GetAttribute("SeatFwdL") then fwd = m:GetPivot():VectorToWorldSpace(m:GetAttribute("SeatFwdL")) else return nil, "no backrest - set SeatFwdL by hand" end end
	local centre = V(sc.X, seatY, sc.Z)
	local pv = m:GetPivot()
	m:SetAttribute("SeatFwdL", pv:VectorToObjectSpace(fwd)) m:SetAttribute("SeatCL", pv:PointToObjectSpace(centre)) m:SetAttribute("SeatOK", true)
	return fwd, seatY, centre
end
function S.place(m, floorPos, target)
	local fwd, _, c = S.measure(m) if not fwd then error("SeatFit: cannot measure " .. m:GetFullName()) end
	local want = V(target.X - floorPos.X, 0, target.Z - floorPos.Z).Unit
	local a = math.atan2(fwd.X, fwd.Z) local b = math.atan2(want.X, want.Z)
	local pv = m:GetPivot()
	local rot = CFrame.new(c) * CFrame.Angles(0, b - a, 0) * CFrame.new(-c)
	m:PivotTo(rot * pv)
	local _, _, c2 = S.measure(m)
	local cf, sz = m:GetBoundingBox()
	local bottom = cf.Y - sz.Y / 2
	m:PivotTo(m:GetPivot() + V(floorPos.X - c2.X, floorPos.Y - bottom, floorPos.Z - c2.Z))
	return m
end
_G.SEATLOG = _G.SEATLOG or {}
function S.sit(F, X, name, m, face, back, along)
	local fwd, y, c = S.measure(m) if not fwd then error("SeatFit: cannot measure " .. m:GetFullName()) end
	local yaw = math.deg(math.atan2(-fwd.X, -fwd.Z))
	local pos = V(c.X, y, c.Z) + fwd * (back or 0.15) + V(fwd.Z, 0, -fwd.X) * (along or 0)
	if along and math.abs(along) > ((m:GetAttribute("SeatSpan") or 0) / 2) then error("SeatFit: offset along bench beyond SeatSpan") end
	local ch = X.sit(F, name, pos, yaw, face)
	_G.SEATLOG[name] = m
	return ch
end
-- 28.11.2026 ("Sedzia": 32 "sits without SeatFit.sit" for the judge's high chair, the crib and kids on the floor):
-- S.sitOn(F, X, name, part, pos, yaw, face) seats a character on the TOP of a named part that S.measure cannot read
-- (custom seat part such as "Siedzisko", a mattress, a floor/rug part). pos = world point (only X/Z used; Y = top of the part),
-- yaw = degrees. Logged in _G.SEATLOG like S.sit; the audit checks the root is above that part (within its X/Z extents + 0.8).
function S.sitOn(F, X, name, part, pos, yaw, face)
	assert(typeof(part) == "Instance" and part:IsA("BasePart"), "SeatFit.sitOn: part expected")
	local c = part.CFrame local top = part.Position.Y + (math.abs(c.RightVector.Y) * part.Size.X + math.abs(c.UpVector.Y) * part.Size.Y + math.abs(c.LookVector.Y) * part.Size.Z) / 2
	pos = pos or part.Position
	local ch = X.sit(F, name, V(pos.X, top, pos.Z), yaw or 0, face)
	_G.SEATLOG[name] = part
	return ch
end
-- 27.11.2026 ("Bałwany" v1+v2: Matematyczka 1.3 above the deck chair, then sideways / facing the backrest):
-- backDir(model) = horizontal world direction of the backrest, measured by rays from above at 4 edges of the bounding box
-- (highest surface = backrest). Works for one-mesh furniture (deck chair, armchair, sofa, bench with a back).
function S.backDir(m)
	local cf, sz = m:GetBoundingBox() local c = cf.Position
	local rq = RaycastParams.new() rq.FilterType = Enum.RaycastFilterType.Include rq.FilterDescendantsInstances = { m }
	local sv = {} for _, p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then sv[p] = p.CanQuery p.CanQuery = true end end
	local function hAt(p) local r = workspace:Raycast(p + V(0, sz.Y + 4, 0), V(0, -(2 * sz.Y + 8), 0), rq) return r and r.Position.Y or -1e9 end
	local best, bd = -1e9, nil
	for _, ax in ipairs({ { cf.RightVector, sz.X }, { -cf.RightVector, sz.X }, { cf.LookVector, sz.Z }, { -cf.LookVector, sz.Z } }) do
		local h = hAt(c + ax[1] * ax[2] * 0.4) if h > best then best, bd = h, ax end end
	local seatY = hAt(c)
	for p, q in pairs(sv) do p.CanQuery = q end
	return V(bd[1].X, 0, bd[1].Z).Unit, bd[2], seatY, best
end
-- sitLounger: deck chair / armchair / sofa without a Seat part. Turns the FURNITURE so its front faces `toward` (the camera or the
-- partner; nil = keep), seats the character with the back to the backrest, then lowers the hips onto the measured fabric
-- (ray from above at the seat point). lean = torso lean (deg, negative = back), legDeg = thigh angle.
function S.sitLounger(F, X, name, m, toward, face, lean, legDeg)
	local back, depth = S.backDir(m)
	local c = m:GetBoundingBox().Position
	if toward then local f = V(toward.X - c.X, 0, toward.Z - c.Z)
		if f.Magnitude > 0.1 then f = f.Unit local cur = -back
			local ang = math.atan2(cur.X * f.Z - cur.Z * f.X, cur.X * f.X + cur.Z * f.Z)
			m:PivotTo(CFrame.new(c) * CFrame.Angles(0, -ang, 0) * CFrame.new(-c) * m:GetPivot()) back = -f end end
	local seat = c + back * depth * 0.08
	local d = -back local yaw = math.deg(math.atan2(-d.X, -d.Z))
	local big = nil for _, p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") and (not big or p.Size.Magnitude > big.Size.Magnitude) then big = p end end
	local ch = S.sitOn(F, X, name, big, seat, yaw, face)
	if F.torso then F.torso(ch, lean or -28) end
	if F.leg then F.leg(ch, "L", legDeg or 70, -6) F.leg(ch, "R", legDeg or 70, 6) end
	if F.commit then F.commit(ch) end
	local rq = RaycastParams.new() rq.FilterType = Enum.RaycastFilterType.Include rq.FilterDescendantsInstances = { m }
	local sv = {} for _, p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then sv[p] = p.CanQuery p.CanQuery = true end end
	local hr = workspace:Raycast(seat + V(0, 8, 0), V(0, -16, 0), rq) for p, q in pairs(sv) do p.CanQuery = q end
	local lt = ch:FindFirstChild("LowerTorso")
	if hr and lt then ch:PivotTo(ch:GetPivot() + V(0, hr.Position.Y + 0.05 - (lt.Position.Y - lt.Size.Y / 2), 0)) if F.commit then F.commit(ch) end end
	return ch
end

function S.audit(playName, a, b)
	local P = require(game:GetService("ServerStorage")[playName]:Clone())
	local F, X, all = P.load()
	local bad = {}
	for n = a, b do local sh = all[n] if sh then
		_G.SEATLOG = {}
		local ok, err = pcall(function() P.frame(n, sh.d * 0.5) end)
		if not ok then bad[#bad + 1] = n .. ": error " .. tostring(err):sub(1, 80) end
		for name, m in pairs(_G.SEATLOG) do
			local ch = workspace.MyFilm.Cast:FindFirstChild(name)
			if ch and m.Parent and m:IsA("BasePart") then
				local hp = m.CFrame:PointToObjectSpace(ch.HumanoidRootPart.Position)
				if math.abs(hp.X) > m.Size.X / 2 + 0.8 or math.abs(hp.Z) > m.Size.Z / 2 + 0.8 then bad[#bad + 1] = string.format("%d: %s not above %s (sitOn)", n, name, m.Name) end
			elseif ch and m.Parent then
				local fwd, _, c = S.measure(m, true) if not fwd and m:GetAttribute("SeatFwdL") and m:GetAttribute("SeatCL") then fwd=m:GetPivot():VectorToWorldSpace(m:GetAttribute("SeatFwdL")) c=m:GetPivot():PointToWorldSpace(m:GetAttribute("SeatCL")) end if not fwd then bad[#bad+1]=string.format("%d: %s cannot measure %s",n,name,m.Name) else 
				local lv = ch.HumanoidRootPart.CFrame.LookVector lv = V(lv.X, 0, lv.Z).Unit
				local hp = ch.HumanoidRootPart.Position
				if fwd:Dot(lv) < 0.7 then bad[#bad + 1] = string.format("%d: %s faces away from %s (dot %.2f)", n, name, m.Name, fwd:Dot(lv)) end
				local dd = V(hp.X, 0, hp.Z) - V(c.X, 0, c.Z) local al = V(fwd.Z, 0, -fwd.X) local span = m:GetAttribute("SeatSpan") if span then local along = dd:Dot(al) if math.abs(along) <= span / 2 then dd = dd - al * along end end
				if dd.Magnitude > 1.3 then bad[#bad + 1] = string.format("%d: %s not on %s", n, name, m.Name) end end
			end
		end
		for _, ch in ipairs(workspace.MyFilm.Cast:GetChildren()) do
			local hrp = ch:FindFirstChild("HumanoidRootPart") local ll = ch:FindFirstChild("LeftUpperLeg")
			if hrp and ll and hrp.Position.Y > -500 and not _G.SEATLOG[ch.Name] then
				local legDir = ll.CFrame.UpVector local up = hrp.CFrame.UpVector
				if math.abs(legDir:Dot(up)) < 0.5 then bad[#bad + 1] = string.format("%d: %s sits without SeatFit.sit", n, ch.Name) end
			end
		end
	end end
	for _, m in ipairs(workspace.MyFilm:GetDescendants()) do
		if m:IsA("Model") and S.isSeat(m) and not m:IsDescendantOf(workspace.MyFilm.Cast) and not (m.Parent:IsA("Model") and S.isSeat(m.Parent)) then
			local fwd, _, c = S.measure(m)
			if fwd then
				local best, bd = nil, 6
				for _, t in ipairs(m.Parent:GetChildren()) do if t:IsA("Model") and has(t.Name, TABLENAMES) then local tc = t:GetBoundingBox().Position local d = (V(tc.X, 0, tc.Z) - V(c.X, 0, c.Z)).Magnitude if d < bd then best, bd = t, d end end end
				if best then local tc = best:GetBoundingBox().Position local to = V(tc.X - c.X, 0, tc.Z - c.Z).Unit
					if fwd:Dot(to) < 0.5 then bad[#bad + 1] = string.format("seat %s faces away from %s (dot %.2f)", m:GetFullName(), best.Name, fwd:Dot(to)) end end
			else bad[#bad + 1] = "seat not measurable: " .. m:GetFullName() end
		end
	end
	return #bad == 0 and "SEATS OK" or table.concat(bad, "\n")
end
function S.prepLibrary(folder)
	local n, fail = 0, {}
	for _, m in ipairs(folder:GetDescendants()) do
		if m:IsA("Model") and S.isSeat(m) and not (m.Parent and m.Parent:IsA("Model") and S.isSeat(m.Parent)) then
			local par = m.Parent m.Parent = workspace
			local f, err = S.measure(m, true)
			m.Parent = par
			if f then n = n + 1 else fail[#fail + 1] = m:GetFullName() .. " " .. tostring(err) end
		end
	end
	return n, fail
end
return S
