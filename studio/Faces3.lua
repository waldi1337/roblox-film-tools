-- ServerStorage.Faces3 (master copy from Studio B, 21.11.2026). Sync with ToolSync.
local Fc = {}
local function frame(parent, x, y, w, h, col, rot, round)
	local f = Instance.new("Frame"); f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(x, y); f.Size = UDim2.fromScale(w, h)
	f.BackgroundColor3 = typeof(col)=="Color3" and col or Color3.fromHex(col); f.BorderSizePixel = 0; f.Rotation = rot or 0; f.Parent = parent
	if round then local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(round, 0); c.Parent = f end
	return f
end
local function stroke(f, th, col) local s = Instance.new("UIStroke"); s.Thickness = th; s.Color = Color3.fromHex(col or "#000000"); s.ApplyStrokeMode=Enum.ApplyStrokeMode.Border; s.Parent = f; return s end
local function seg(sg, x1, y1, x2, y2, th, col)
	local dx, dy = x2 - x1, y2 - y1
	local len = math.sqrt(dx * dx + dy * dy)
	local f = frame(sg, (x1 + x2) / 2, (y1 + y2) / 2, len + th * 0.8, th, col or "#111111", math.deg(math.atan2(dy, dx)), 0.5)
	return f
end
local function arc(sg, cx, cy, w, h, th, col, n)
	n = n or 8
	local pts = {}
	for i = 0, n do local u = -1 + 2 * i / n; table.insert(pts, {cx + u * w, cy - h * (u * u - 1)}) end
	for i = 1, n do seg(sg, pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2], th, col) end
end
Fc.frame, Fc.seg, Fc.arc, Fc.stroke = frame, seg, arc, stroke
-- eye kits: fixed base eyes per character
local K = {}
K.klaun = {xs={0.37,0.63}, y=0.40, w=0.085, h=0.15, ink="#111111", mouth="#C8102E", brow="#111111"}
K.kid   = {xs={0.38,0.62}, y=0.44, w=0.075, h=0.13, ink="#111111", mouth="#111111", brow="#111111"}
K.kuba  = {xs={0.33,0.67}, y=0.46, w=0.22, h=0.26, ink="#111111", mouth="#111111", brow="#3A2414", iris="#2F7FE0"}
K.adult = {xs={0.35,0.65}, y=0.42, w=0.15, h=0.17, ink="#111111", mouth="#111111", brow="#1A1A1A", pupil=0.48}
K.mama  = {xs={0.35,0.65}, y=0.42, w=0.15, h=0.17, ink="#111111", mouth="#111111", brow="#8A6A20", pupil=0.48}
K.fake  = {xs={0.32,0.68}, y=0.36, w=0.25, h=0.25, ink="#111111", mouth="#111111", brow="#111111"}
K.waldzio = {xs={0.32,0.68}, y=0.36, w=0.24, h=0.16, ink="#F2F2F2", mouth="#EDEDED", brow="#EDEDED", tex=true, plate=true}
K.maja = {xs={0.35,0.65}, y=0.46, w=0.19, h=0.22, ink="#111111", mouth="#6A1424", brow="#B8902E", iris="#3A86E8"}
K.baby = {xs={0.40,0.60}, y=0.47, w=0.06, h=0.09, ink="#111111", mouth="#111111", brow="#111111"}
K.toon = {xs={0.335,0.665}, y=0.43, w=0.2, h=0.235, ink="#111111", mouth="#111111", brow="#2A1A10", iris="#4A3020"}
K.toonB = {xs={0.335,0.665}, y=0.43, w=0.2, h=0.235, ink="#111111", mouth="#111111", brow="#2A1A10", iris="#3D7FC8"}
Fc.K = K
local function drawEyes(sg, k, kit, e, skin)
	if k.tex then return end
	for i, x in ipairs(k.xs) do
		local y = k.y + (e.dy or 0)
		if e.closed or e.closedI == i then
			arc(sg, x, y + 0.02, k.w * 0.6, 0.03, 0.03, k.ink, 5)
		elseif e.squint then
			arc(sg, x, y, k.w * 0.6, -0.05, 0.035, k.ink, 5)
		else
			local ew = k.w * (e.big or 1); local eh = k.h * (e.big or 1)
			local px = (e.lx or 0); local py = (e.ly or 0)
			if kit == "klaun" or kit == "kid" or kit == "baby" then
				local p = frame(sg, x + px * 0.03, y + py * 0.03, ew, eh, k.ink, 0, 0.5)
				frame(p, 0.35, 0.28, 0.35, 0.25, "#FFFFFF", 0, 0.5)
			elseif kit == "kuba" or kit == "maja" or kit == "toon" or kit == "toonB" then
				local w = frame(sg, x, y, ew, eh, "#FFFFFF", 0, 0.5); stroke(w, 4)
				local ir = frame(w, 0.5 + px * 0.12, 0.55 + py * 0.1, 0.72, 0.72, (i == 1 and k.irisA) or (i ~= 1 and k.irisB) or k.iris, 0, 0.5)
				local p = frame(ir, 0.5, 0.5, 0.5, 0.5, "#0A0A0A", 0, 0.5)
				frame(ir, 0.32, 0.3, 0.3, 0.3, "#FFFFFF", 0, 0.5); frame(ir, 0.68, 0.7, 0.14, 0.14, "#FFFFFF", 0, 0.5)
			elseif kit == "waldzio" then
				local w = frame(sg, x + px * 0.02, y, ew, eh, "#F4F4F4", 0, 0.5)
				frame(sg, x, y - eh * 0.3, ew * 1.1, eh * 0.62, skin, 0, 0)
				frame(w, 0.5, 0.78, 0.7, 0.12, "#C8C8C8", 0, 0.5)
			elseif kit == "fake" then
				local col = (i == 1) and "#FFE21A" or "#FF2BD6"
				local w = frame(sg, x, y, ew, eh, col, 0, 0.5); stroke(w, 5)
				frame(w, 0.5 + px * 0.15, 0.5 + py * 0.15, 0.32, 0.32, "#0A0A0A", 0, 0.5)
				frame(w, 0.38, 0.36, 0.12, 0.12, "#FFFFFF", 0, 0.5)
			else
				local w = frame(sg, x, y, ew, eh, "#FFFFFF", 0, 0.5); stroke(w, 4)
				frame(w, 0.5 + px * 0.18, 0.55 + py * 0.15, k.pupil or 0.45, k.pupil or 0.45, "#0A0A0A", 0, 0.5)
			end
			if e.lid and e.lid > 0 then -- eyelid covering top part, same skin colour
				local lh = eh * e.lid
				local l = frame(sg, x, y - eh / 2 + lh / 2 - 0.005, ew * 1.15, lh + 0.01, skin, 0, 0)
				seg(sg, x - ew * 0.55, y - eh / 2 + lh, x + ew * 0.55, y - eh / 2 + lh, 0.025, k.ink)
			end
		end
	end
end
local function drawBrows(sg, k, b)
	if not b then return end
	local y = k.y - k.h / 2 - 0.07
	if k.tex then y = 0.235 end
	for i, x in ipairs(k.xs) do
		local s = (i == 1) and 1 or -1
		local hw = math.max(k.w * 0.6, 0.07)
		if b == "angry" then seg(sg, x - hw, y - 0.035 * s, x + hw, y + 0.035 * s, 0.035, k.brow)
		elseif b == "sad" then seg(sg, x - hw, y + 0.035 * s, x + hw, y - 0.035 * s, 0.03, k.brow)
		elseif b == "up" then arc(sg, x, y - 0.04, hw, 0.025, 0.03, k.brow, 4)
		elseif b == "flat" then seg(sg, x - hw, y, x + hw, y, 0.03, k.brow)
		elseif b == "skeptic" then if i == 1 then seg(sg, x - hw, y + 0.02, x + hw, y + 0.02, 0.03, k.brow) else seg(sg, x - hw, y - 0.01, x + hw, y - 0.06, 0.03, k.brow) end end
	end
end
local function drawMouth(sg, k, m, kit)
	local y = k.tex and 0.7 or 0.72
	local c = k.mouth
	if m == "smile" then arc(sg, 0.5, y - 0.02, 0.15, 0.06, 0.035, c)
	elseif m == "frown" then arc(sg, 0.5, y + 0.03, 0.12, -0.05, 0.035, c)
	elseif m == "flat" then seg(sg, 0.42, y, 0.58, y, 0.03, c)
	elseif m == "wobble" then seg(sg, 0.4, y, 0.46, y - 0.02, 0.028, c); seg(sg, 0.46, y - 0.02, 0.54, y + 0.01, 0.028, c); seg(sg, 0.54, y + 0.01, 0.6, y - 0.01, 0.028, c)
	elseif m == "o" then local f = frame(sg, 0.5, y + 0.01, 0.12, 0.14, "#2A0A0A", 0, 0.5); stroke(f, 3, k.tex and "#F2F2F2" or "#000000")
	elseif m == "grin" or m == "laugh" or m == "shout" then
		local w, h = 0.36, (m == "grin") and 0.13 or 0.19
		if kit == "fake" and m == "grin" then
			local wh = frame(sg, 0.5, y - 0.02, 0.66, 0.36, "#FFFFFF", 0, 0.5); stroke(wh, 5)
			for i = 1, 7 do frame(wh, i / 8, 0.65, 0.012, 0.7, "#111111", 0, 0) end
			frame(wh, 0.5, 0.62, 1, 0.025, "#111111", 0, 0)
			frame(sg, 0.5, y - 0.10, 0.74, 0.24, sg.Parent.Color, 0, 0.5)
			arc(sg, 0.5, y - 0.046, 0.33, 0.066, 0.03, "#111111", 8)
			return
		end
		if kit == "fake" then w, h = 0.5, 0.22 end
		local f = frame(sg, 0.5, y, w, h, (m == "grin") and "#FFFFFF" or "#2A0A0A", 0, (m == "grin") and 0.35 or 0.45); stroke(f, 4, k.tex and "#F2F2F2" or "#000000")
		if m == "grin" then
			local n = (kit == "fake") and 7 or 4
			for i = 1, n - 1 do frame(f, i / n, 0.5, 0.012, 1, "#111111", 0, 0) end
			frame(f, 0.5, 0.5, 1, 0.03, "#111111", 0, 0)
		else
			frame(f, 0.5, 0.12, 0.85, 0.2, "#FFFFFF", 0, 0.2)
			if m == "laugh" then frame(f, 0.5, 0.8, 0.6, 0.32, "#E05570", 0, 0.5) end
		end
	elseif m == "smirk" then seg(sg, 0.40, y, 0.54, y + 0.01, 0.032, c); seg(sg, 0.54, y + 0.01, 0.62, y - 0.045, 0.032, c)
	elseif m == "smallo" then local f = frame(sg, 0.5, y, 0.07, 0.08, "#2A0A0A", 0, 0.5); stroke(f, 2)
	elseif m == "drool" then arc(sg, 0.5, y, 0.08, 0.03, 0.03, c); frame(sg, 0.55, y + 0.06, 0.03, 0.08, "#9AD8FF", 0, 0.5)
	end
end
-- e = {eyes={...}, brows=..., mouth=..., tears=bool, blush=bool, sweat=bool}
Fc.EX = {
	oneEye = {eyes={closedI=2}, mouth="flat"},
	oneEyeSmirk = {eyes={closedI=2}, mouth="smirk"},
	grinOpen = {eyes={big=1.08}, brows="up", mouth="grin"},
	neutral = {eyes={}, mouth="flat"},
	happy = {eyes={}, mouth="smile"},
	grin = {eyes={}, mouth="grin"},
	laugh = {eyes={squint=true}, mouth="laugh"},
	laughOpen = {eyes={}, mouth="laugh"},
	sad = {eyes={lid=0.35}, brows="sad", mouth="frown"},
	cry = {eyes={lid=0.2}, brows="sad", mouth="frown", tears=true},
	shock = {eyes={big=1.15}, brows="up", mouth="o"},
	angry = {eyes={lid=0.3}, brows="angry", mouth="frown"},
	shout = {eyes={lid=0.2}, brows="angry", mouth="shout"},
	sleep = {eyes={closed=true}, mouth="drool"},
	sleepy = {eyes={closed=true}, mouth="flat"},
	yawn = {eyes={closed=true}, brows="sad", mouth="shout"},
	yawnO = {eyes={closed=true}, brows="up", mouth="o"},
	holdYawn = {eyes={lid=0.4}, brows="sad", mouth="flat", tears=true, sweat=true},
	worried = {eyes={}, brows="sad", mouth="wobble"},
	skeptic = {eyes={lid=0.35}, brows="skeptic", mouth="flat"},
	sneaky = {eyes={lid=0.45, lx=1}, brows="angry", mouth="flat"},
	lookL = {eyes={lx=-1}, mouth="flat"},
	lookR = {eyes={lx=1}, mouth="flat"},
	determined = {eyes={lid=0.25}, brows="angry", mouth="flat"},
	hurt = {eyes={closed=true}, brows="sad", mouth="wobble"},
	happyClosed = {eyes={squint=true}, mouth="smile"},
	creepy = {kit="fake", eyes={}, mouth="grin"},
	sadSmile = {eyes={lid=0.3}, brows="sad", mouth="smile"},
	dazed = {eyes={closed=true}, brows="sad", mouth="o"},
	smirk = {eyes={lid=0.3}, brows="skeptic", mouth="smirk"},
	blushSmile = {eyes={}, mouth="smile", blush=true},
	love = {eyes={big=1.1}, brows="up", mouth="smile", blush=true},
	loveTalk = {eyes={big=1.1}, brows="up", mouth="o", blush=true},
	panic = {eyes={big=1.2}, brows="up", mouth="shout", sweat=true},
	worriedSweat = {eyes={}, brows="sad", mouth="wobble", sweat=true},
	sadSweat = {eyes={lid=0.35}, brows="sad", mouth="frown", sweat=true},
	talk = {eyes={}, mouth="smallo"},
	talkO = {eyes={}, mouth="o"},
	angryTalk = {eyes={lid=0.3}, brows="angry", mouth="o"},
	smugGrin = {eyes={lid=0.35}, brows="angry", mouth="grin"},
	strain = {eyes={closed=true}, brows="angry", mouth="shout", sweat=true},
	shockSweat = {eyes={big=1.15}, brows="up", mouth="o", sweat=true},
	gasp = {eyes={big=1.1}, brows="sad", mouth="o"},
	determinedTalk = {eyes={lid=0.25}, brows="angry", mouth="shout"},
	bark = {eyes={big=1.15}, brows="angry", mouth="shout"},
	worriedCry = {eyes={}, brows="sad", mouth="wobble", tears=true},
	worriedTalk = {eyes={}, brows="sad", mouth="o"},
	lookLSad = {eyes={lx=-1}, brows="sad", mouth="flat"},
	lookRSad = {eyes={lx=1}, brows="sad", mouth="flat"},
	deadpan = {eyes={lid=0.5, lx=1}, brows="skeptic", mouth="flat"},
	deadpanTalk = {eyes={lid=0.5, lx=1}, brows="skeptic", mouth="o"},
	closedTalk = {eyes={closed=true}, brows="sad", mouth="smallo"},
	swear = {eyes={lid=0.3}, brows="angry", mouth="grin"},
	swearO = {eyes={lid=0.25}, brows="angry", mouth="shout"},
}
function Fc.set(m, ex)
	local head = m:FindFirstChild("Head"); if not head then return end
	local e0 = Fc.EX[ex] or Fc.EX.neutral
	local kit = e0.kit or m:GetAttribute("EyeKit") or "kid"
	if not K[kit] then kit = "toon" end -- 25.11.2026: removed kits fall back to toon
	local k = K[kit]
	-- 27.11.2026 (Czapki): per-character iris colour, attributes Iris / IrisA / IrisB ("#RRGGBB")
	local ia, ib, ii = m:GetAttribute("IrisA"), m:GetAttribute("IrisB"), m:GetAttribute("Iris")
	if ia or ib or ii then local k2 = {} for a2, b2 in pairs(k) do k2[a2] = b2 end if ii then k2.iris = ii end k2.irisA = ia or k2.iris k2.irisB = ib or k2.iris k = k2 end
	local host = head
	if k.plate then
		host = m:FindFirstChild("FacePlate")
		if not host then
			host = Instance.new("Part"); host.Name = "FacePlate"; host.Transparency = 1; host.CanCollide = false; host.Massless = true; host.Anchored = false
			host.Size = Vector3.new(head.Size.X * 0.95, head.Size.Y * 0.95, 0.05)
			host.CFrame = head.CFrame * CFrame.new(0, 0, -head.Size.Z / 2 - 0.03); host.Parent = m
			local w = Instance.new("Weld"); w.Part0 = head; w.Part1 = host; w.C0 = head.CFrame:ToObjectSpace(host.CFrame); w.Parent = host
		end
	elseif not head:GetAttribute("Blanked") then
		head:SetAttribute("Blanked", true)
		if head:IsA("MeshPart") then head.TextureID = "" end
		for _, d in ipairs(head:GetChildren()) do if d:IsA("Decal") then d.Transparency = 1 elseif d:IsA("SurfaceAppearance") then d:Destroy() end end
	end
	head:SetAttribute("FaceStyle", ex)
	local name = "DF_" .. ex
	local sg = host:FindFirstChild(name)
	if not sg then
		sg = Instance.new("SurfaceGui"); sg.Name = name; sg.Face = Enum.NormalId.Front
		sg.CanvasSize = Vector2.new(300, 300); sg.LightInfluence = 0.75; sg.MaxDistance = 100000; sg.ZOffset = 1
		local skin = head.Color
		local ee = e0.eyes or {}
		drawEyes(sg, k, kit, ee, skin)
		if m:GetAttribute("HeadDark") then -- 03.12 Bluza: hat-off Waldzio = his real fedora face (white half-moon eyes under a flat top)
			local cut = ee.closed and 0.9 or (ee.squint and 0.7 or (ee.lid or 0))
			for i, x in ipairs({0.295, 0.705}) do
				local bw, bh = 0.315 * (ee.big or 1), 0.175 * (ee.big or 1)
				local top = 0.28 + bh * cut
				local clip = Instance.new("Frame"); clip.BackgroundTransparency = 1; clip.ClipsDescendants = true; clip.ZIndex = 0
				clip.AnchorPoint = Vector2.new(0.5, 0); clip.Position = UDim2.fromScale(x, top); clip.Size = UDim2.fromScale(bw, math.max(0.02, bh * (1 - cut))); clip.Parent = sg
				local el = Instance.new("Frame"); el.BorderSizePixel = 0; el.ZIndex = 0; el.BackgroundColor3 = Color3.fromRGB(240, 240, 240)
				el.Size = UDim2.fromScale(1, 2 * bh / math.max(0.02, bh * (1 - cut))); el.AnchorPoint = Vector2.new(0.5, 1); el.Position = UDim2.fromScale(0.5, 1); el.Parent = clip
				local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = el
				local g = Instance.new("UIGradient"); g.Rotation = 90; g.Color = ColorSequence.new(Color3.fromRGB(246, 246, 246), Color3.fromRGB(176, 178, 182)); g.Parent = el
			end
		end
		drawBrows(sg, k, e0.brows)
		sg.Parent = host
		if not (m:GetAttribute("HeadDark") and (e0.mouth == "flat" or e0.mouth == nil)) then drawMouth(sg, k, e0.mouth, kit) end
		if e0.tears and not k.tex then for _, x in ipairs(k.xs) do frame(sg, x, k.y + k.h / 2 + 0.09, 0.045, 0.16, "#7FC8FF", 0, 0.5) end end
		if e0.blush then for _, x in ipairs(k.xs) do local b = frame(sg, x + (x < 0.5 and -0.04 or 0.04), k.y + k.h / 2 + 0.07, 0.16, 0.07, "#FF6F91", 0, 0.5); b.BackgroundTransparency = 0.25 end end
		if e0.sweat then local d = frame(sg, 0.86, 0.28, 0.07, 0.11, "#6EC6FF", 0, 0.5); stroke(d, 2, "#2A6FB0") end
		if e0.tears and k.tex then for _, x in ipairs(k.xs) do frame(sg, x, 0.5, 0.04, 0.14, "#7FC8FF", 0, 0.5) end end
	end
	for _, g in ipairs(host:GetChildren()) do if g:IsA("SurfaceGui") then g.Enabled = (g == sg) end end
	-- 03.12 Bluza: an expression with another kit lives on the other host (head vs FacePlate) -> switch those off too
	for _, h2 in ipairs({head, m:FindFirstChild("FacePlate")}) do if h2 and h2 ~= host then for _, g in ipairs(h2:GetChildren()) do if g:IsA("SurfaceGui") and g.Name:sub(1, 3) == "DF_" then g.Enabled = false end end end end
	return sg
end
return Fc
