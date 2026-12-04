-- Paste into the film's Play.apply ("Kamienie", 13.11.2026). Two blocks:
-- (A) right after `local pos, look, fov = sh.cam(F, t, X, sh)` - automatic framing from the shot-subject table
--     ServerStorage.<XX>SUBJ returns { [n] = {subj={"Waldzioo","Dziadek","fx:Kam5"}, pair=true, keepDir=true, fillW=0.8,
--     noBoom=true, zoom=1, fitIn=0.5, obj=true} } ; {fit=false} = authored camera only (still crop-corrected).
	fov = fov or 58
	P.SUBJ = P.SUBJ or require(SS.XXSUBJ:Clone()) P.FIT = P.FIT or require(SS.XXFIT:Clone())
	local sj = P.SUBJ[sh.n]
	if P.FIT and P.FIT.unhide then P.FIT.unhide() end
	if sj and sj.fit ~= false and sj.subj then
		local bx = P.FIT.boxes(X, F, sj.subj)
		if #bx > 0 then
			local u = math.clamp(t / sh.d, 0, 1)
			local opt = {pair = sj.pair, keepDir = sj.keepDir, fillW = sj.fillW, noBoom = sj.noBoom, zoom = (sj.zoom or 1) * (sj.obj and 1 or (1.05 - 0.07 * u))}
			local cp, cl, cf = P.FIT.solve(pos, look, fov, bx, opt, sh.n)
			local k = 1 if sj.fitIn then k = math.clamp((u - sj.fitIn * 0.6) / (1 - sj.fitIn * 0.6), 0, 1) k = k * k * (3 - 2 * k) end
			pos = pos:Lerp(cp, k) look = look:Lerp(cl, k) fov = fov + (cf - fov) * k
			local st = _G.KAFS
			if st and st.n == sh.n and math.abs(t - st.t - 1 / 60) < 0.02 then local a2 = 0.3 pos = st.p:Lerp(pos, a2) look = st.l:Lerp(look, a2) fov = st.f + (fov - st.f) * a2 end
			_G.KAFS = {n = sh.n, t = t, p = pos, l = look, f = fov}
		end
	end
-- (B) right before `F.cam(pos, look, fov)` (after shake) - crop correction. _G.KACROP comes from the calibration (SKILL 0u):
--     cx, cy = centre of the RECORDED 9:16 crop in render NDC (x right, y up, -1..1), vf = crop height / render height.
	do
		local K = _G.KACROP or {cx = -0.134, cy = 0.25, vf = 0.75, A = 1919 / 1079}
		local t0 = math.tan(math.rad(fov or 58) / 2) local tV = t0 / K.vf
		fov = math.deg(2 * math.atan(tV))
		local ax, by = K.cx * tV * K.A, K.cy * tV
		local th = -math.atan(ax) local ph = math.atan(by * math.cos(th))
		local base = CFrame.lookAt(pos, look)
		local Q = CFrame.Angles(0, th, 0) * CFrame.Angles(ph, 0, 0)
		local cf = base * Q:Inverse()
		look = pos + cf.LookVector * math.max(5, (look - pos).Magnitude)
	end
