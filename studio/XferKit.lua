-- ServerStorage.XferKit (ModuleScript) - copy instances between the two Studios WITHOUT keyboard, mouse,
-- clipboard or window focus (tested 11.11.2026: Nasladowca_Ulica 14 224 desc in 1 s, Ekran_Pula 87 895 desc
-- + a ModuleScript with Source in 2 s, identical class counts / positions / meshes / attributes).
-- How: SerializationService -> base64 -> plugin settings (PluginManager():CreatePlugin() gives a plugin object
-- whose settings file is shared by every Studio on this PC) -> the other Studio reads and deserializes.
-- Source:  require(SS.XferKit:Clone()).send({inst1, inst2}, "TransferB01")
-- Target:  require(SS.XferKit:Clone()).recv("TransferB01", game.ServerStorage)   -- then SyncKit.unpack as before
-- recv deletes the stored data afterwards (keep=true to keep it). X.list() shows waiting transfers.
local X = {}
local Ser = game:GetService("SerializationService")
local Enc = game:GetService("EncodingService")
local CH = 900000
local function P() return PluginManager():CreatePlugin() end
local function count(t) local d = 0 for _, x in ipairs(t) do d += #x:GetDescendants() + 1 end return d end

function X.send(items, tag)
	tag = tag or "T"
	if typeof(items) == "Instance" then items = {items} end
	local b = Ser:SerializeInstancesAsync(items)
	local s = buffer.tostring(Enc:Base64Encode(b))
	local p = P()
	local n = math.ceil(#s / CH)
	for i = 1, n do p:SetSetting("Xfer_" .. tag .. "_" .. i, s:sub((i - 1) * CH + 1, i * CH)) end
	local desc = count(items)
	p:SetSetting("Xfer_" .. tag .. "_meta", {n = n, len = #s, items = #items, desc = desc,
		from = tostring(game:GetService("ServerStorage"):GetAttribute("StudioName")), t = os.time()})
	local idx = p:GetSetting("Xfer__index") or {}
	idx[tag] = os.time(); p:SetSetting("Xfer__index", idx)
	return string.format("sent %s: %d items, %d desc, %d chars, %d chunks", tag, #items, desc, #s, n)
end

function X.clear(tag)
	local p = P()
	local m = p:GetSetting("Xfer_" .. tag .. "_meta")
	for i = 1, (m and m.n or 0) do p:SetSetting("Xfer_" .. tag .. "_" .. i, nil) end
	p:SetSetting("Xfer_" .. tag .. "_meta", nil)
	local idx = p:GetSetting("Xfer__index") or {}
	idx[tag] = nil; p:SetSetting("Xfer__index", idx)
end

function X.recv(tag, parent, keep)
	local p = P()
	local m = p:GetSetting("Xfer_" .. tag .. "_meta")
	if not m then return nil, "no transfer " .. tostring(tag) end
	local parts = {}
	for i = 1, m.n do parts[i] = p:GetSetting("Xfer_" .. tag .. "_" .. i) or "" end
	local s = table.concat(parts)
	if #s ~= m.len then return nil, "length mismatch " .. #s .. " ~= " .. m.len end
	local t = Ser:DeserializeInstancesAsync(Enc:Base64Decode(buffer.fromstring(s)))
	if parent then for _, x in ipairs(t) do x.Parent = parent end end
	local desc = count(t)
	if not keep then X.clear(tag) end
	-- desc may be a little higher than sent: Roblox adds TouchTransmitters etc. when parenting
	return t, string.format("got %s from %s: %d items, %d desc (sent %d)", tag, m.from, #t, desc, m.desc)
end

function X.list()
	local p = P(); local idx = p:GetSetting("Xfer__index") or {}
	local o = {}
	for tag in pairs(idx) do local m = p:GetSetting("Xfer_" .. tag .. "_meta")
		if m then o[#o + 1] = string.format("%s (%s, %d desc, %d chunks)", tag, m.from, m.desc, m.n) end end
	return table.concat(o, "; ")
end

return X
