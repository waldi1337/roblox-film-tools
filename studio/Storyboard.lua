-- ServerStorage.Storyboard (ModuleScript) - storyboard capture WITHOUT real-time playback (skill 0j, 11.11.2026).
-- Shows every shot as still frames (k samples, plus mk samples for motion shots), each followed by a short
-- magenta card. Record it in the background (keepactive.ps1 + rec_bg.ps1 -noblip) and cut with storyboard.py.
-- Usage (execute_luau):
--   require(game.ServerStorage.Storyboard:Clone()).run("PlayXX", 1, 120, {k=3, motion={[12]=true,[40]=true}, mk=8})
--   then poll _G.SBDone (true) / _G.SBErr; _G.SBN = number of samples (must equal storyboard.py's count).
-- Order per shot = k samples, then mk motion samples (storyboard.py uses the same order).
-- opt.dur = {[n]=d} overrides durations if P.load() does not return the shot table.
local S = {}
local SS = game:GetService("ServerStorage")
local L = game:GetService("Lighting")

local function card(on, st)
	local cam = workspace.CurrentCamera
	local c = workspace:FindFirstChild("SBCard")
	if on then
		if not c then
			c = Instance.new("Part"); c.Name = "SBCard"; c.Anchored = true; c.CanCollide = false
			c.CanQuery = false; c.CanTouch = false; c.CastShadow = false
			c.Material = Enum.Material.Neon; c.Color = Color3.fromRGB(255, 0, 255)
			c.Size = Vector3.new(8, 5, 0.05); c.Parent = workspace
		end
		c.CFrame = cam.CFrame * CFrame.new(0, 0, -0.6); c.Transparency = 0
		-- dim presets / sepia / fog washed out cards in earlier films: switch post effects + atmosphere off while it shows
		st.fx = {}
		for _, e in ipairs(L:GetDescendants()) do if e:IsA("PostEffect") and e.Enabled then e.Enabled = false; table.insert(st.fx, e) end end
		for _, e in ipairs(cam:GetChildren()) do if e:IsA("PostEffect") and e.Enabled then e.Enabled = false; table.insert(st.fx, e) end end
		local a = L:FindFirstChildOfClass("Atmosphere")
		if a then st.atm = {a, a.Density, a.Haze}; a.Density = 0; a.Haze = 0 end
	else
		if c then c.Transparency = 1; c.CFrame = CFrame.new(0, -5000, 0) end
		for _, e in ipairs(st.fx or {}) do e.Enabled = true end
		if st.atm then st.atm[1].Density = st.atm[2]; st.atm[1].Haze = st.atm[3]; st.atm = nil end
		st.fx = nil
	end
end

local function fracs(k)
	local r = {}
	if k == 1 then return {0.5} end
	for i = 1, k do r[i] = 0.03 + 0.94 * (i - 1) / (k - 1) end
	return r
end

-- 27.11.2026 (tempo, "Bałwany"/"Czapki": 6-8 storyboards per film, the control storyboard after fixes was the WHOLE film,
-- one ran over another): partial storyboards by default.
--   S.changed(play)        -> list of shots changed since THEIR last storyboard + note. A shot counts as changed when its own
--                             text changed OR a helper function it calls (Mod.fn in its text, + local functions that fn calls)
--                             changed. So editing W.lezak re-shoots only the deck-chair shots, not all 100.
--   S.run(play,0,0,{changed=true,...}) or {list={8,18,43}} -> only those shots; storyboard.py <take> "8,18,43" - <k>
--   A second FULL run (>= 80 % of the film) after the first one is refused unless opt.full=true (say why in the status).
--   A run while the previous one is still going is refused (_G.SBRunning).
local function djb(s) local h = 5381 for i = 1, #s do h = bit32.band(h * 33 + string.byte(s, i), 0xFFFFFFFF) end return string.format("%08x", h) end
local function fnTable(playName, shotMods)
	local pre = playName:gsub("^Play", "") local fns, locs = {}, {}
	for _, c in ipairs(SS:GetChildren()) do
		-- 28.11.2026: the shared film library (FilmPlay, FilmScene, FilmShotA, FilmShotG, FilmHead) holds most helper functions now
		local LIB = { FilmPlay = true, FilmScene = true, FilmShotA = true, FilmShotG = true, FilmHead = true }
		if c:IsA("ModuleScript") and c.Name ~= playName and (c.Name:sub(1, #pre) == pre or LIB[c.Name]) and not shotMods[c.Name] then
			local src = c.Source .. "\n" local starts = {}
			for pos, nm in src:gmatch("()\n%s*function%s+([%w_%.:]+)%s*%(") do starts[#starts + 1] = { pos, nm, false } end
			for pos, nm in src:gmatch("()\n%s*local%s+function%s+([%w_]+)%s*%(") do starts[#starts + 1] = { pos, nm, true } end
			table.sort(starts, function(x, y) return x[1] < y[1] end)
			for i, s in ipairs(starts) do local body = src:sub(s[1], (starts[i + 1] and starts[i + 1][1] or #src) - 1)
				if s[3] then locs[c.Name .. ":" .. s[2]] = { djb(body), body } else fns[s[2]:gsub(":", ".")] = { djb(body), body, c.Name } end end
			fns[c.Name .. ":top"] = { djb(starts[1] and src:sub(1, starts[1][1]) or src), "", c.Name }
		end
	end
	-- a public fn's hash includes the local functions of its module that it calls (one level)
	for nm, f in pairs(fns) do local extra = {}
		for key, l in pairs(locs) do local mod, ln = key:match("^(.-):(.+)$") if mod == f[3] and f[2]:find("[^%w_%.]" .. ln .. "%s*%(") then extra[#extra + 1] = l[1] end end
		table.sort(extra) f[1] = djb(f[1] .. table.concat(extra)) end
	return fns
end
local function shotDeps(playName)
	local G = require(SS.Gates:Clone()) local P = require(SS[playName]:Clone()) local _, _, all = P.load()
	local shotMods = {} for n, sh in pairs(all) do if type(n) == "number" and type(sh) == "table" then local m = G.shotMod(sh) if m then shotMods[m] = true end end end
	local fns = fnTable(playName, shotMods) local fp = G.fpAll(playName, all, 1, P.NSHOT) local dep = {} local L = {}
	local function shotText(sh) local m, lo, hi = G.shotMod(sh) if not (m and SS:FindFirstChild(m) and hi and hi > 0) then return "" end
		if not L[m] then L[m] = {} for l in (SS[m].Source .. "\n"):gmatch("(.-)\n") do L[m][#L[m] + 1] = l end end
		local a0 = lo while a0 > 1 and lo - a0 < 4 and not L[m][a0]:find("add%(") do a0 -= 1 end
		return table.concat(L[m], "\n", a0, math.min(#L[m], hi + 2)) end
	for n = 1, P.NSHOT do if fp[n] then local txt = shotText(all[n]) local used = {}
		for nm, f in pairs(fns) do if nm:find("%.") then local short = nm:match("%.([%w_]+)$") if txt:find(nm, 1, true) or (short and txt:find("%." .. short .. "%s*%(")) then used[#used + 1] = nm .. "=" .. f[1] end end end
		table.sort(used) dep[n] = djb(txt) .. ":" .. djb(table.concat(used, ";")) end end -- own text only (fp[n] contains the hash of ALL helper modules)
	return dep, P.NSHOT
end
function S.changed(playName)
	local dep, N = shotDeps(playName) local old = {}
	for n, h in (SS:GetAttribute("SBDep_" .. playName) or ""):gmatch("(%d+)=([%x:]+)") do old[tonumber(n)] = h end
	local ch = {} for n = 1, N do if dep[n] and dep[n] ~= old[n] then ch[#ch + 1] = n end end
	return ch, (next(old) == nil and "no storyboard stored yet (first run = full film)" or (#ch .. " of " .. N .. " shots changed since their last storyboard"))
end
local function storeDeps(playName, list)
	local ok = pcall(function() local dep = shotDeps(playName) local old = {}
		for n, h in (SS:GetAttribute("SBDep_" .. playName) or ""):gmatch("(%d+)=([%x:]+)") do old[tonumber(n)] = h end
		for _, n in ipairs(list) do old[n] = dep[n] end
		local o = {} for n, h in pairs(old) do o[#o + 1] = n .. "=" .. h end table.sort(o)
		SS:SetAttribute("SBDep_" .. playName, table.concat(o, ";")) end)
	return ok
end

-- S.mark(play, list): remember these shots as shown (e.g. checked by screen_capture instead of a storyboard)
function S.mark(playName, list) return storeDeps(playName, list) end

function S.run(playName, a, b, opt)
	opt = opt or {}
	if _G.SBRunning then error("Storyboard: the previous run is still going (_G.SBRunning) - wait for _G.SBDone, never start a second one over it", 0) end
	local k, mk = opt.k or 3, opt.mk or 8
	local hold, cardT = opt.hold or 0.4, opt.card or 0.15
	local motion = opt.motion or {}
	local list = opt.list
	if opt.changed then local ch, note = S.changed(playName)
		if #ch == 0 then _G.SBDone = true pcall(function() require(SS.Gates:Clone()).recEnd() end) return "NO CHANGED SHOTS (" .. note .. ")" end
		list = ch end
	do local P0 = require(SS[playName]:Clone()) P0.load() local N = P0.NSHOT or 0
		local cnt = list and #list or (b - a + 1)
		if N > 0 and cnt >= 0.8 * N and (SS:GetAttribute("SBFull_" .. playName) or 0) >= 1 and not opt.full then
			error("Storyboard: a FULL storyboard of " .. playName .. " was already made. Control storyboards are partial: {changed=true} (S.changed) or {list={...}}; opt.full=true only with a reason in the status message", 0) end
		_G.SBFullRun = cnt >= 0.8 * N end
	if list then table.sort(list) end
	_G.SBDone = false; _G.SBErr = nil; _G.SBN = 0; _G.SBList = {}; _G.SBRunning = true
	_G.SBShots = list and table.concat(list, ",") or (a .. "-" .. b)
	task.spawn(function()
		local ok, err = pcall(function()
			local P = require(SS[playName]:Clone())
			local _, _, T = P.load()
			T = (type(T) == "table" and T) or P.S or P.shots or P.SH or {}
			local function dur(n)
				if opt.dur then return opt.dur[n] end
				local s = T[n]; return s and s.d
			end
			local seq = {}
			local order = list or {} if not list then for n = a, b do order[#order + 1] = n end end
			for _, n in ipairs(order) do
				local d = dur(n)
				if d and d > 0 then
					for _, f in ipairs(fracs(k)) do table.insert(seq, {n, f * d}) end
					if motion[n] then for _, f in ipairs(fracs(mk)) do table.insert(seq, {n, f * d}) end end
				end
			end
			_G.SBN = #seq
			local st = {}
			P.frame(seq[1][1], seq[1][2]); task.wait(0.3)
			if opt.wait then while not _G[opt.wait] do task.wait(0.2) end end   -- opt.wait = _G flag name: hold the first frame until the recorder is ready
			card(true, st); task.wait(opt.pre or 3); card(false, st)   -- long start card (capture start / crop box)
			for i, s in ipairs(seq) do
				P.frame(s[1], s[2])
				task.wait(hold)                                         -- faces render a frame late, lights settle
				card(true, st)
				task.wait(i == #seq and 1.5 or cardT)                   -- last card = end card
				card(false, st)
				_G.SBList[i] = s[1] .. ":" .. string.format("%.2f", s[2])
			end
		end)
		if not ok then _G.SBErr = tostring(err) end
		if ok then -- remember what this storyboard showed (S.changed compares against it)
			local shown = {} for _, x in ipairs(_G.SBList) do shown[tonumber(x:match("^(%d+)"))] = true end
			local l = {} for n in pairs(shown) do l[#l + 1] = n end storeDeps(playName, l)
			if _G.SBFullRun then SS:SetAttribute("SBFull_" .. playName, (SS:GetAttribute("SBFull_" .. playName) or 0) + 1) end
		end
		_G.SBRunning = false
		local c = workspace:FindFirstChild("SBCard"); if c then c:Destroy() end
		pcall(function() require(game:GetService("ServerStorage").Gates:Clone()).recEnd() end) -- 24.11.2026: rec_bg.ps1 autostop
		_G.SBDone = true
	end)
	return "started"
end

return S
