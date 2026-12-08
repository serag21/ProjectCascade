-- HUD v2 (WP-07) from design/fable/data/ui_layout.json (Design.UiLayout).
-- Rects are authored at three reference viewports and placed by anchor
-- (top-left / top-center / top-right / bottom-center / bottom-right), so the
-- same offsets hold at any screen size. World-first: loop payouts and technique
-- tags appear in the 3D world (LoopFx), never as HUD panels. One toast line at
-- a time (queue <= 3, 1.6 s each). Panels: ink at 35 % transparency, 10 px
-- corners, no strokes; paper text.
local Hud = {}

Hud.INK = {27, 36, 64}
Hud.PAPER = {255, 249, 231}
Hud.GOLD = {255, 217, 90}

-- Pure: which reference viewport to use for a screen size and input mode.
function Hud.viewportFor(width, height, touch)
	if touch then
		return if height < 500 then "phone_756x354" else "tablet_1024x732"
	end
	return "desktop_1280x684"
end

local function anchorOf(layout, id)
	for _, e in ipairs(layout.elements) do if e.id == id then return e.anchor, e end end
	return "top-left", nil
end
Hud.anchorOf = anchorOf

-- Pure: UDim2 components for an element at a reference viewport.
-- -> {xs, xo, ys, yo, w, h} or nil when the element is absent at that viewport.
function Hud.place(layout, viewport, id)
	local vp = layout.viewports[viewport]
	local r = vp and vp.rects[id]
	if not r then return nil end
	local W, H = vp.size[1], vp.size[2]
	local anchor = anchorOf(layout, id)
	local x, y, w, h = r[1], r[2], r[3], r[4]
	local xs, xo, ys, yo = 0, x, 0, y
	if string.find(anchor, "center", 1, true) then xs, xo = 0.5, x - W / 2 end
	if string.find(anchor, "right", 1, true) then xs, xo = 1, x - W end
	if string.find(anchor, "bottom", 1, true) then ys, yo = 1, y - H end
	return {xs = xs, xo = xo, ys = ys, yo = yo, w = w, h = h}
end

-- Pure: absolute rect of a placement on a screen of size (width, height).
function Hud.absolute(placement, width, height)
	return {placement.xs * width + placement.xo, placement.ys * height + placement.yo, placement.w, placement.h}
end

-- Pure: m:ss
function Hud.clock(seconds)
	seconds = math.max(0, math.ceil(seconds or 0))
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Pure: bank multiplier for a parade size from the tuning tiers.
function Hud.bankTier(tiers, carried)
	local m = 1
	for _, tier in ipairs(tiers) do if carried >= tier[1] then m = tier[2] end end
	return m
end

-- Pure: toast queue (max 3 waiting, 1.6 s each, one visible).
function Hud.newToasts() return {queue = {}, current = nil, untilT = 0} end
function Hud.pushToast(q, text, now)
	if #q.queue >= 3 then table.remove(q.queue, 1) end
	table.insert(q.queue, text)
	return Hud.stepToast(q, now)
end
function Hud.stepToast(q, now)
	if q.current and now < q.untilT then return q.current end
	q.current = table.remove(q.queue, 1)
	q.untilT = if q.current then now + 1.6 else 0
	return q.current
end

---------------------------------------------------------------- Roblox side
local function rgb(v) return Color3.fromRGB(v[1], v[2], v[3]) end

-- Pure: fit world points into a box of w x h pixels (pad px), keeping aspect.
function Hud.fitPoints(poly, extraPoints, w, h, pad)
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	local function grow(p) minX, maxX = math.min(minX, p.x), math.max(maxX, p.x); minZ, maxZ = math.min(minZ, p.z), math.max(maxZ, p.z) end
	for _, p in ipairs(poly) do grow(p) end
	for _, p in ipairs(extraPoints or {}) do grow(p) end
	local span = math.max(maxX - minX, maxZ - minZ, 1)
	local scale = math.min(w - 2 * pad, h - 2 * pad) / span
	local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
	return function(p) return w / 2 + (p.x - cx) * scale, h / 2 + (p.z - cz) * scale end
end

function Hud.new(ctx)
	local UserInputService = game:GetService("UserInputService")
	local TweenService = game:GetService("TweenService")
	local layout, gui = ctx.layout, ctx.gui
	local self = {elements = {}, toasts = Hud.newToasts(), viewport = nil}
	local INK, PAPER, GOLD = rgb(Hud.INK), rgb(Hud.PAPER), rgb(Hud.GOLD)
	-- Per-frame writes go through set(): a GUI property is only assigned when its
	-- value changes, so an idle HUD costs no layout invalidation (performance pass).
	local written = setmetatable({}, {__mode = "k"})
	local function set(object, property, value)
		local cache = written[object]
		if not cache then cache = {}; written[object] = cache end
		if cache[property] ~= value then
			cache[property] = value
			object[property] = value
		end
	end

	local function panel(id, transparency)
		local f = Instance.new("Frame")
		f.Name = "Hud_" .. id
		f.BackgroundColor3 = INK
		f.BackgroundTransparency = transparency or 0.35
		f.BorderSizePixel = 0
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 10); c.Parent = f
		f.Parent = gui
		self.elements[id] = f
		return f
	end
	local function text(parent, size, font, color)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(1, 1)
		l.Font = font or Enum.Font.BuilderSansBold
		l.TextSize = size
		l.TextColor3 = color or PAPER
		l.Text = ""
		l.Parent = parent
		return l
	end

	-- timer, phase, score, chain, toast, hint
	local timer = panel("timer"); local timerText = text(timer, 24, Enum.Font.BuilderSansBold)
	local phase = panel("phase", 1); local phaseText = text(phase, 13, Enum.Font.BuilderSansBold, GOLD)
	local score = panel("score"); local scoreText = text(score, 20, Enum.Font.BuilderSansBold)
	local chain = panel("chain"); local chainText = text(chain, 13, Enum.Font.BuilderSansBold, GOLD)
	chainText.Size = UDim2.new(0, 44, 1, 0); chainText.TextXAlignment = Enum.TextXAlignment.Left
	chainText.Position = UDim2.fromOffset(6, 0)
	local chainBar = Instance.new("Frame"); chainBar.Name = "Bar"; chainBar.BorderSizePixel = 0
	chainBar.BackgroundColor3 = GOLD; chainBar.Position = UDim2.new(0, 50, 0.5, -3); chainBar.Size = UDim2.new(1, -58, 0, 6)
	chainBar.Parent = chain
	local toast = panel("toast"); local toastText = text(toast, 14, Enum.Font.BuilderSansMedium)
	local hint = panel("hint"); local hintText = text(hint, 15, Enum.Font.BuilderSansBold)
	-- parade: 12 capacity pips + bank multiplier chip
	local parade = panel("parade")
	local pips = {}
	for i = 1, 21 do
		local pip = Instance.new("Frame")
		pip.Name = "Pip" .. i; pip.BorderSizePixel = 0; pip.Size = UDim2.fromOffset(11, 11)
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.5, 0); c.Parent = pip
		pip.Parent = parade
		pips[i] = pip
	end
	local tierChip = text(parade, 13, Enum.Font.BuilderSansBold, GOLD)
	tierChip.Name = "BankTier"; tierChip.Size = UDim2.new(0, 46, 1, 0); tierChip.Position = UDim2.new(1, -48, 0, 0)
	-- menu button
	local menu = Instance.new("TextButton")
	menu.Name = "Hud_menu"; menu.Text = "≡"; menu.TextSize = 24; menu.Font = Enum.Font.BuilderSansBold
	menu.TextColor3 = PAPER; menu.BackgroundColor3 = INK; menu.BackgroundTransparency = 0.35; menu.BorderSizePixel = 0
	local mc = Instance.new("UICorner"); mc.CornerRadius = UDim.new(0, 10); mc.Parent = menu
	menu.Parent = gui
	self.elements.menu = menu
	local badge = Instance.new("Frame"); badge.Name = "Badge"; badge.Size = UDim2.fromOffset(10, 10)
	badge.Position = UDim2.new(1, -8, 0, -2); badge.BackgroundColor3 = GOLD; badge.BorderSizePixel = 0; badge.Visible = false
	local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0.5, 0); bc.Parent = badge
	badge.Parent = menu
	menu.Activated:Connect(function() if ctx.onMenu then ctx.onMenu() end end)
	-- dash charges (keyboard/gamepad) and the touch dash button
	local dash = panel("dash", 1)
	local diamonds = {}
	for i = 1, 3 do
		local d = Instance.new("Frame")
		d.Name = "Charge" .. i; d.Size = UDim2.fromOffset(22, 22); d.Rotation = 45; d.BorderSizePixel = 0
		d.BackgroundColor3 = INK; d.BackgroundTransparency = 0.35; d.ClipsDescendants = true
		local fill = Instance.new("Frame"); fill.Name = "Fill"; fill.BorderSizePixel = 0; fill.BackgroundColor3 = GOLD
		fill.AnchorPoint = Vector2.new(0, 1); fill.Position = UDim2.fromScale(0, 1); fill.Size = UDim2.fromScale(1, 1)
		fill.Parent = d
		d.Parent = dash
		diamonds[i] = d
	end
	local dashKey = text(dash, 11, Enum.Font.BuilderSansMedium); dashKey.Name = "Key"
	dashKey.Size = UDim2.new(1, 0, 0, 12); dashKey.Position = UDim2.new(0, 0, 1, -10); dashKey.Text = "SHIFT / E"
	local dashButton = Instance.new("TextButton")
	dashButton.Name = "Hud_dashButton"; dashButton.Text = "DASH"; dashButton.Font = Enum.Font.BuilderSansBold; dashButton.TextSize = 18
	dashButton.TextColor3 = rgb(Hud.INK); dashButton.BackgroundColor3 = GOLD; dashButton.BorderSizePixel = 0
	local dbc = Instance.new("UICorner"); dbc.CornerRadius = UDim.new(0.5, 0); dbc.Parent = dashButton
	dashButton.Parent = gui
	dashButton.Activated:Connect(function() if ctx.onDash then ctx.onDash() end end)
	self.elements.dashButton = dashButton

	-- Place everything at the current viewport.
	function self.layout()
		local camera = workspace.CurrentCamera
		local size = camera and camera.ViewportSize or Vector2.new(1280, 684)
		local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		local vp = Hud.viewportFor(size.X, size.Y, touch)
		self.viewport = vp
		for id, element in pairs(self.elements) do
			local p = Hud.place(layout, vp, id)
			element.Visible = p ~= nil
			if p then
				element.Position = UDim2.new(p.xs, p.xo, p.ys, p.yo)
				element.Size = UDim2.fromOffset(p.w, p.h)
			end
		end
		-- Input-specific: diamonds for keyboard/gamepad, the round button for touch.
		dash.Visible = Hud.place(layout, vp, "dash") ~= nil
		dashButton.Visible = Hud.place(layout, vp, "dashButton") ~= nil
		local pipSize = math.max(6, math.min(11, math.floor(((Hud.place(layout, vp, "parade") or {w = 236}).w - 60) / 12) - 2))
		for i, pip in ipairs(pips) do
			pip.Size = UDim2.fromOffset(pipSize, pipSize)
			pip.Position = UDim2.new(0, 8 + (i - 1) * (pipSize + 2), 0.5, -pipSize / 2)
		end
		table.clear(written) -- layout wrote properties directly; re-sync the write cache
	end
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(self.layout)
	end
	self.layout()
	phase.Visible = false; toast.Visible = false; hint.Visible = false

	local shownScore, scoreTarget, scoreFrom, scoreAt = 0, 0, 0, 0
	local phaseUntil, lastPhase = 0, nil
	local hintUntil = 0
	function self.setScore(value, now)
		if value ~= scoreTarget then scoreFrom, scoreTarget, scoreAt = shownScore, value, now end
	end
	function self.setPhase(name, now)
		if name and name ~= lastPhase then
			lastPhase = name
			phaseText.Text = name
			phaseUntil = now + 3
		end
	end
	function self.toast(message, now) Hud.pushToast(self.toasts, message, now) end
	-- Callout: a punchy line in the phase slot (chain tiers, FEVER, ROUNDUP), with a
	-- scale punch on the chain chip. Never centre-screen (ui_layout rules).
	local calloutUntil = 0
	function self.callout(message, now)
		phaseText.Text = message
		phaseUntil = now + 1.6
		lastPhase = nil
		calloutUntil = now + 0.25
	end
	self.calloutActive = function(now) return now < calloutUntil end
	function self.hint(message, now, seconds)
		hintText.Text = message
		hintUntil = now + (seconds or 6)
	end
	function self.clearHint() hintUntil = 0 end
	-- Ring about to close around n Sparks: a short-lived "CLOSE IT! xn" line on the
	-- hint slot (refreshed every frame while the snap preview shows).
	local previewUntil = 0
	function self.preview(n, now)
		if n > 0 and now >= hintUntil - 6 then
			hintText.Text = if n == 1 then "CLOSE IT! 1 Spark inside" else string.format("CLOSE IT! %d Sparks inside", n)
			previewUntil = now + 0.15
		end
	end
	function self.setBadge(on) badge.Visible = on == true end

	-- Per-frame update. s = {remaining, phaseName, carry = {species...}, capacity,
	--   score, chainMult, chainLeft, chainSpan, charges, maxCharges, nextCharge, recharge,
	--   rounds, reduced, palette(species) -> Color3, bankTiers}
	function self.update(s, now)
		set(timerText, "Text", Hud.clock(s.remaining))
		local gold = (s.remaining or 0) <= 25
		set(timerText, "TextColor3", if gold then GOLD else PAPER)
		local pulse = gold and (s.remaining or 0) <= 10 and not s.reduced
		set(timerText, "TextSize", if pulse then 24 + 3 * math.max(0, math.sin(now * math.pi * 2)) else 24)
		set(phase, "Visible", now < phaseUntil)
		set(phaseText, "TextTransparency", math.clamp(1 - (phaseUntil - now) / 0.6, 0, 1))
		local a = math.clamp((now - scoreAt) / 0.3, 0, 1)
		shownScore = math.floor(scoreFrom + (scoreTarget - scoreFrom) * a + 0.5)
		set(scoreText, "Text", tostring(shownScore))
		local active = (s.chainMult or 1) > 1 or (s.chainLeft or 0) > 0
		set(chain, "Visible", active and (s.chainMult or 1) > 1)
		set(chainText, "Text", "x" .. tostring(s.chainMult or 1))
		set(chainText, "TextSize", if now < calloutUntil and not s.reduced then 19 else 13)
		set(chainBar, "Size", UDim2.new(math.clamp((s.chainLeft or 0) / math.max(1, s.chainSpan or 7), 0, 1), -58, 0, 6))
		local carry, capacity = s.carry or {}, s.capacity or 12
		for i, pip in ipairs(pips) do
			set(pip, "Visible", i <= capacity)
			local species = carry[i]
			set(pip, "BackgroundColor3", if species and s.palette then s.palette(species) else INK)
			set(pip, "BackgroundTransparency", if species then 0 else 0.2)
		end
		local tier = Hud.bankTier(s.bankTiers or {}, #carry)
		set(tierChip, "Text", if #carry > 0 then "x" .. tostring(tier) else "")
		local current = Hud.stepToast(self.toasts, now)
		set(toast, "Visible", current ~= nil)
		set(toastText, "Text", current or "")
		set(hint, "Visible", now < hintUntil or now < previewUntil)
		-- Dash charges: filled diamonds, the recharging one fills radially (bottom-up).
		local maxCharges = s.maxCharges or 2
		for i, d in ipairs(diamonds) do
			set(d, "Visible", i <= maxCharges)
			set(d, "Position", UDim2.new(0.5, (i - (maxCharges + 1) / 2) * 32 - 11, 0, 4))
			local fill = d:FindFirstChild("Fill")
			local amount = if i <= (s.charges or 0) then 1 elseif i == (s.charges or 0) + 1 and s.recharge
				then 1 - math.clamp((s.nextCharge or 0) / s.recharge, 0, 1) else 0
			set(fill, "Size", UDim2.fromScale(1, amount))
			set(fill, "BackgroundTransparency", if amount >= 1 then 0 else 0.45)
		end
		set(dashKey, "Visible", (s.rounds or 0) < 3)
		set(dashButton, "BackgroundTransparency", if (s.charges or 0) > 0 then 0 else 0.45)
	end

	-- Slice results sheet (WP-08): score, provisional medal, best loop size, next-round countdown.
	local sheet = Instance.new("Frame")
	sheet.Name = "ResultsSheet"; sheet.BackgroundColor3 = INK; sheet.BackgroundTransparency = 0.2; sheet.BorderSizePixel = 0
	local sc = Instance.new("UICorner"); sc.CornerRadius = UDim.new(0, 14); sc.Parent = sheet
	sheet.Visible = false
	sheet.Parent = gui
	-- Build 2 (B2-12): three columns. Left: score, medal, personal best. Middle: best
	-- loop, XP and rank bar, new species and glow. Right: one next goal + countdown.
	local function cell(size, font, color, x, y, w, hgt, name)
		local l = text(sheet, size, font, color); l.Name = name
		l.Position = UDim2.fromScale(x, y); l.Size = UDim2.fromScale(w, hgt)
		l.TextWrapped = true
		return l
	end
	local sheetScore = cell(40, Enum.Font.BuilderSansExtraBold, nil, 0.02, 0.06, 0.32, 0.42, "Score")
	local sheetMedal = cell(20, Enum.Font.BuilderSansBold, GOLD, 0.02, 0.5, 0.32, 0.2, "Medal")
	local sheetBest = cell(14, Enum.Font.BuilderSansBold, nil, 0.02, 0.72, 0.32, 0.2, "Best")
	-- Best Loop card (B2-14): a top-down drawing of the round's biggest ring.
	local card = Instance.new("Frame")
	card.Name = "BestLoopCard"; card.BackgroundColor3 = PAPER; card.BackgroundTransparency = 0.9; card.BorderSizePixel = 0
	card.Position = UDim2.fromScale(0.36, 0.04); card.Size = UDim2.fromScale(0.3, 0.44); card.ClipsDescendants = true; card.Parent = sheet
	local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0, 10); cc.Parent = card
	local cardLines, cardDots = {}, {}
	for i = 1, 56 do
		local l = Instance.new("Frame"); l.Name = "Edge"; l.AnchorPoint = Vector2.new(0.5, 0.5); l.BorderSizePixel = 0
		l.BackgroundColor3 = GOLD; l.Visible = false; l.Parent = card; cardLines[i] = l
	end
	for i = 1, 24 do
		local d = Instance.new("Frame"); d.Name = "Spark"; d.AnchorPoint = Vector2.new(0.5, 0.5); d.BorderSizePixel = 0
		d.Size = UDim2.fromOffset(9, 9); d.Visible = false; d.Parent = card
		local dc = Instance.new("UICorner"); dc.CornerRadius = UDim.new(1, 0); dc.Parent = d
		cardDots[i] = d
	end
	local sheetLoop = text(card, 14, Enum.Font.BuilderSansBold); sheetLoop.Name = "BestLoop"
	sheetLoop.Position = UDim2.fromScale(0, 0.74); sheetLoop.Size = UDim2.fromScale(1, 0.26); sheetLoop.ZIndex = 3
	local drawnCard = nil
	local function drawCard(c)
		if c == drawnCard then return end
		drawnCard = c
		for _, l in ipairs(cardLines) do l.Visible = false end
		for _, d in ipairs(cardDots) do d.Visible = false end
		if not c or not c.poly or #c.poly < 3 then return end
		local w, h = card.AbsoluteSize.X, card.AbsoluteSize.Y
		if w < 10 or h < 10 then w, h = 240, 118 end
		local map = Hud.fitPoints(c.poly, c.dots, w, h * 0.74, 10)
		local n = math.min(#c.poly, #cardLines)
		for i = 1, n do
			local a, b = c.poly[i], c.poly[i % n + 1]
			local ax, ay = map(a); local bx, by = map(b)
			local l = cardLines[i]
			local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
			l.Position = UDim2.fromOffset((ax + bx) / 2, (ay + by) / 2)
			l.Size = UDim2.fromOffset(len + 2, 3)
			l.Rotation = math.deg(math.atan2(by - ay, bx - ax))
			l.Visible = true
		end
		for i, dot in ipairs(c.dots or {}) do
			if i > #cardDots then break end
			local x, y = map(dot)
			local d = cardDots[i]
			d.Position = UDim2.fromOffset(x, y); d.BackgroundColor3 = Color3.fromRGB(dot.rgb[1], dot.rgb[2], dot.rgb[3]); d.Visible = true
		end
	end
	local sheetXp = cell(14, Enum.Font.BuilderSansBold, GOLD, 0.36, 0.5, 0.3, 0.14, "Xp")
	local rankBar = Instance.new("Frame")
	rankBar.Name = "RankBar"; rankBar.BackgroundColor3 = PAPER; rankBar.BackgroundTransparency = 0.75; rankBar.BorderSizePixel = 0
	rankBar.Position = UDim2.fromScale(0.39, 0.65); rankBar.Size = UDim2.fromScale(0.24, 0.04); rankBar.Parent = sheet
	local rbc = Instance.new("UICorner"); rbc.CornerRadius = UDim.new(1, 0); rbc.Parent = rankBar
	local rankFill = Instance.new("Frame")
	rankFill.Name = "Fill"; rankFill.BackgroundColor3 = GOLD; rankFill.BorderSizePixel = 0; rankFill.Size = UDim2.fromScale(0, 1); rankFill.Parent = rankBar
	local rfc = Instance.new("UICorner"); rfc.CornerRadius = UDim.new(1, 0); rfc.Parent = rankFill
	local sheetAlbum = cell(14, Enum.Font.BuilderSansBold, nil, 0.36, 0.71, 0.3, 0.26, "Album")
	local sheetGoal = cell(16, Enum.Font.BuilderSansExtraBold, GOLD, 0.68, 0.06, 0.3, 0.56, "Goal")
	local sheetNext = cell(14, Enum.Font.BuilderSansMedium, nil, 0.68, 0.66, 0.3, 0.28, "Next")
	self.sheet = sheet
	function self.results(r)
		local small = self.viewport == "phone_756x354"
		local rect = if small then layout.results.phone.rect else layout.results.desktop.rect
		local vp = layout.viewports[self.viewport]
		sheet.Position = UDim2.new(0.5, rect[1] - vp.size[1] / 2, 1, rect[2] - vp.size[2])
		sheet.Size = UDim2.fromOffset(rect[3], rect[4])
		if not r then sheet.Visible = false; drawCard(nil); return end
		sheet.Visible = true
		local recap = r.recap or {}
		set(sheetScore, "Text", tostring(r.score or 0))
		set(sheetMedal, "Text", if r.medal and r.medal ~= "Unranked" then string.upper(r.medal) else "KEEP GOING")
		set(sheetBest, "Text", if recap.personalBest then "NEW PERSONAL BEST!"
			elseif (recap.previousBest or 0) > 0 then "Best " .. tostring(recap.previousBest) else "")
		set(sheetBest, "TextColor3", if recap.personalBest then GOLD else PAPER)
		local techs = if r.card and #r.card.techs > 0 then "  " .. table.concat(r.card.techs, " ") else ""
		set(sheetLoop, "Text", string.format("BEST LOOP  %d Spark%s%s", r.bestLoop or 0, if (r.bestLoop or 0) == 1 then "" else "s", techs))
		drawCard(r.card)
		set(sheetXp, "Text", if recap.rank then string.format("+%d XP  •  RANK %d%s", recap.xp or 0, recap.rank, if recap.rankUp then "  UP!" else "") else "")
		rankBar.Visible = recap.rank ~= nil
		set(rankFill, "Size", UDim2.fromScale(math.clamp(recap.rankFraction or 0, 0, 1), 1))
		local album = if recap.speciesTotal then string.format("Album %d/%d", recap.speciesFound or 0, recap.speciesTotal) else ""
		if (recap.newSpecies or 0) > 0 then album = "NEW SPARK!  " .. album end
		if (recap.glow or 0) > 0 then album = album .. string.format("\n+%d glow", recap.glow) end
		set(sheetAlbum, "Text", album)
		set(sheetGoal, "Text", if recap.goal then "NEXT\n" .. recap.goal.text else "")
		set(sheetNext, "Text", if r.nextIn then string.format("NEXT ROUND in %ds", math.max(0, math.ceil(r.nextIn))) else "NEXT ROUND soon")
	end
	self.tween = TweenService
	return self
end

return Hud
