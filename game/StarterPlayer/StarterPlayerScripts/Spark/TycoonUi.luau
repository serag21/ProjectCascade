-- Hype release (H1-H3): the money layer of the HUD. Presentation only; every
-- button fires a server action and the server decides.
--   * Cash counter (left-middle): predicted locally from the server's cash + $/s,
--     corrected on every state.
--   * Side buttons: PEN, SHOP, GIFT (badge when ready), CODES, REBIRTH.
--   * One modal panel at a time; Esc / the X closes it. Never opens by itself mid-round.
--   * Pop text for banked Sparks, gifts, codes and the welcome-back credit.
local TweenService = game:GetService("TweenService")
local TycoonUi = {}

local INK = Color3.fromRGB(28, 35, 66)
local PAPER = Color3.fromRGB(249, 249, 255)
local GOLD = Color3.fromRGB(255, 219, 90)
local MONEY = Color3.fromRGB(120, 255, 140)
local PINK = Color3.fromRGB(255, 140, 200)

-- Pure: predicted cash `elapsed` seconds after a state.
function TycoonUi.predict(cash, rate, elapsed)
	if type(cash) ~= "number" or type(rate) ~= "number" or cash ~= cash or rate ~= rate then return 0 end
	return cash + rate * math.clamp(elapsed or 0, 0, 15)
end

-- Pure: the storm countdown line from the server's Storm.summary + seconds since.
function TycoonUi.stormText(info, elapsed)
	if type(info) ~= "table" then return "" end
	elapsed = math.max(0, elapsed or 0)
	local function clock(seconds)
		seconds = math.max(0, math.floor(seconds))
		if seconds >= 3600 then return string.format("%dh %02dm", seconds // 3600, (seconds % 3600) // 60) end
		return string.format("%d:%02d", seconds // 60, seconds % 60)
	end
	if info.mode == "mega" and type(info.endsIn) == "number" then return "🌈 MEGA STORM " .. clock(info.endsIn - elapsed) end
	if info.mode == "storm" and type(info.endsIn) == "number" then return "⚡ STORM " .. clock(info.endsIn - elapsed) end
	if type(info.nextIn) ~= "number" then return "" end
	return (if info.nextMode == "mega" then "🌈 Mega Storm in " else "⚡ Storm in ") .. clock(info.nextIn - elapsed)
end

local function make(class, parent, props)
	local o = Instance.new(class)
	for k, v in pairs(props or {}) do o[k] = v end
	o.Parent = parent
	return o
end
local function corner(o, r) make("UICorner", o, {CornerRadius = UDim.new(0, r or 10)}) end
local function stroke(o, color, t) make("UIStroke", o, {Color = color or INK, Thickness = t or 2}) end
local function text(parent, props)
	local l = make("TextLabel", parent, {BackgroundTransparency = 1, Font = Enum.Font.GothamBlack, TextColor3 = PAPER,
		TextScaled = true, TextStrokeTransparency = 0.3, Text = ""})
	for k, v in pairs(props) do l[k] = v end
	return l
end
local function button(parent, label, color, props, onClick)
	local b = make("TextButton", parent, {AutoButtonColor = true, BackgroundColor3 = color or GOLD, Font = Enum.Font.GothamBlack,
		TextColor3 = INK, TextScaled = true, Text = label})
	for k, v in pairs(props or {}) do b[k] = v end
	corner(b, 10); stroke(b, INK, 2)
	make("UITextSizeConstraint", b, {MaxTextSize = 26, MinTextSize = 10})
	if onClick then b.Activated:Connect(onClick) end
	return b
end

-- ctx: {gui = ScreenGui, money = Traits.money, fire(action, payload), shop() -> opens the
--   shop panel content builder (H2) or nil, reducedMotion() -> bool, sfx(name)}
function TycoonUi.new(ctx)
	local self = {}
	local money = ctx.money
	local latest, stateAt = nil, os.clock()
	local root = make("Frame", ctx.gui, {Name = "Tycoon", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 5})

	-- Cash counter.
	local cashBox = make("Frame", root, {Name = "Cash", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 12, 0.36, 0),
		Size = UDim2.fromOffset(210, 62), BackgroundColor3 = INK, BackgroundTransparency = 0.25})
	corner(cashBox, 14)
	local cashText = text(cashBox, {Name = "Amount", Size = UDim2.new(1, -16, 0.62, 0), Position = UDim2.fromOffset(8, 2),
		TextColor3 = MONEY, TextXAlignment = Enum.TextXAlignment.Left})
	local rateText = text(cashBox, {Name = "Rate", Size = UDim2.new(1, -16, 0.34, 0), Position = UDim2.new(0, 8, 0.62, 0),
		Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Left})
	local stormBanner = text(root, {Name = "Storm", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 92),
		Size = UDim2.fromOffset(420, 34), TextColor3 = PINK, Visible = false})
	-- Next-storm countdown above the cash counter (storms are free and announced).
	local stormTimer = text(root, {Name = "StormTimer", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 14, 0.36, -34),
		Size = UDim2.fromOffset(210, 22), Font = Enum.Font.GothamBold, TextColor3 = Color3.fromRGB(190, 220, 255),
		TextXAlignment = Enum.TextXAlignment.Left})

	-- Side buttons.
	local side = make("Frame", root, {Name = "Side", AnchorPoint = Vector2.new(0, 0), Position = UDim2.new(0, 12, 0.36, 40),
		Size = UDim2.fromOffset(120, 310), BackgroundTransparency = 1})
	make("UIListLayout", side, {Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder})
	local panel, panelTitle, panelBody
	local openName = nil
	local builders = {}

	local function closePanel()
		openName = nil
		if panel then panel.Visible = false end
	end
	local function openPanel(name)
		if openName == name then closePanel(); return end
		openName = name
		panel.Visible = true
		panelTitle.Text = name
		for _, c in ipairs(panelBody:GetChildren()) do if not c:IsA("UIListLayout") then c:Destroy() end end
		if builders[name] then builders[name](panelBody, latest) end
		if ctx.sfx then ctx.sfx("ui") end
	end
	local sideButtons = {}
	for i, def in ipairs({{"PEN", GOLD}, {"ZONES", Color3.fromRGB(255, 170, 90)}, {"SHOP", PINK}, {"GIFT", MONEY}, {"CODES", Color3.fromRGB(120, 200, 255)}, {"REBIRTH", Color3.fromRGB(190, 140, 255)}}) do
		local b = button(side, def[1], def[2], {Name = def[1], LayoutOrder = i, Size = UDim2.fromOffset(120, 44)}, function() openPanel(def[1]) end)
		local badge = make("Frame", b, {Name = "Badge", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(16, 16), BackgroundColor3 = Color3.fromRGB(255, 70, 90), Visible = false})
		corner(badge, 8)
		sideButtons[def[1]] = b
	end
	sideButtons.SHOP.Visible = false -- shown by state() once real products exist

	-- Panel.
	panel = make("Frame", root, {Name = "Panel", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.new(0.5, 120, 0.62, 0), BackgroundColor3 = PAPER, Visible = false, ZIndex = 20})
	make("UISizeConstraint", panel, {MaxSize = Vector2.new(560, 460), MinSize = Vector2.new(300, 240)})
	corner(panel, 18); stroke(panel, INK, 3)
	panelTitle = text(panel, {Name = "Title", Size = UDim2.new(1, -70, 0, 40), Position = UDim2.fromOffset(16, 8), TextColor3 = INK,
		TextStrokeTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 21})
	button(panel, "X", Color3.fromRGB(255, 120, 120), {Name = "Close", Size = UDim2.fromOffset(40, 40), Position = UDim2.new(1, -52, 0, 8), ZIndex = 21}, closePanel)
	panelBody = make("ScrollingFrame", panel, {Name = "Body", BackgroundTransparency = 1, Position = UDim2.fromOffset(14, 56),
		Size = UDim2.new(1, -28, 1, -68), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6, ZIndex = 21})
	make("UIListLayout", panelBody, {Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder})

	local function row(body, order, height)
		local r = make("Frame", body, {LayoutOrder = order, Size = UDim2.new(1, -8, 0, height or 64), BackgroundColor3 = Color3.fromRGB(234, 234, 249), ZIndex = 22})
		corner(r, 12)
		return r
	end
	local function rowText(r, t, props)
		local l = text(r, {Text = t, TextColor3 = INK, TextStrokeTransparency = 1, Font = Enum.Font.GothamBold, ZIndex = 23,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(0.62, -12, 1, -12), Position = UDim2.fromOffset(12, 6)})
		for k, v in pairs(props or {}) do l[k] = v end
		return l
	end
	local function rowButton(r, label, color, onClick)
		return button(r, label, color, {Size = UDim2.new(0.38, -10, 1, -14), Position = UDim2.new(0.62, 0, 0, 7), ZIndex = 23}, onClick)
	end
	self.row, self.rowText, self.rowButton = row, rowText, rowButton

	builders["PEN"] = function(body, s)
		local t = s and s.tycoon or {}
		local r = row(body, 1, 70)
		rowText(r, string.format("Pen: %d / %d Sparks%s\nEarning %s/s", t.count or 0, (t.slots or 10) + (t.bonusSlots or 0),
			if (t.bonusSlots or 0) > 0 then " (VIP +" .. t.bonusSlots .. ")" else "", money(t.rate or 0)))
		if t.slotCost then
			rowButton(r, "+2 SLOTS " .. money(t.slotCost), GOLD, function() ctx.fire("Tycoon", {op = "slots"}) end)
		else
			rowButton(r, "PEN MAXED", Color3.fromRGB(200, 200, 210))
		end
		local z = row(body, 2, 70)
		local names = {}
		for i, zone in ipairs(ctx.zones or {}) do names[i] = zone.name end
		local nextZone = (t.zone or 1) + 1
		if t.zoneCost and names[nextZone] then
			rowText(z, "Next zone: " .. names[nextZone] .. "\nRicher Sparks, bigger income")
			rowButton(z, "UNLOCK " .. money(t.zoneCost), MONEY, function() ctx.fire("Tycoon", {op = "zone"}) end)
		else
			rowText(z, "All zones unlocked!")
		end
		local oddsRow = row(body, 4, 56)
		rowText(oddsRow, "Every Spark's rarity, size and colour is rolled when it appears.")
		rowButton(oddsRow, "SEE ODDS", Color3.fromRGB(190, 220, 255), function() openPanel("ODDS") end)
		local info = row(body, 3, 92)
		rowText(info, string.format("Income x%.2f  (rebirths %d, friends here %d%s)\nNew catches go into your pen. When it's full, the weakest Spark is sold for 20 s of its income.",
			t.mult or 1, t.rebirths or 0, t.friends or 0, if t.passes and t.passes.double then ", 2x Cash" else ""),
			{Size = UDim2.new(1, -24, 1, -12), TextScaled = true})
	end
	-- ZONES: every zone with what it pays, travel for unlocked ones, unlock for the next.
	builders["ZONES"] = function(body, s)
		local t = s and s.tycoon or {}
		local here = t.pendingBiome or t.biome or 1
		for i, zone in ipairs(ctx.zones or {}) do
			local r = row(body, i, 84)
			rowText(r, string.format("%s\nSparks here earn x%s • %s", zone.name, tostring(zone.mult), zone.description), {TextScaled = true})
			if i <= (t.zone or 1) then
				if t.pendingBiome == i then
					rowButton(r, "NEXT ROUND ✓", Color3.fromRGB(200, 230, 200))
				elseif here == i then
					rowButton(r, "YOU ARE HERE", Color3.fromRGB(200, 230, 200))
				else
					rowButton(r, "TRAVEL", Color3.fromRGB(120, 200, 255), function() ctx.fire("Biome", i) end)
				end
			elseif i == (t.zone or 1) + 1 and t.zoneCost then
				rowButton(r, "UNLOCK " .. money(t.zoneCost), MONEY, function() ctx.fire("Tycoon", {op = "zone"}) end)
			else
				rowButton(r, "LOCKED", Color3.fromRGB(200, 200, 210))
			end
		end
	end
	-- ODDS: the exact roll tables (Traits.odds), normal and during storms.
	builders["ODDS"] = function(body)
		local T = ctx.traits
		if not T then return end
		local normal, storm, mega = T.odds(T.RARITIES), T.odds(T.RARITIES, "storm"), T.odds(T.RARITIES, "mega")
		local function pct(v) return if v >= 1 then string.format("%.1f%%", v) elseif v >= 0.1 then string.format("%.2f%%", v) else string.format("%.3f%%", v) end
		local head = row(body, 1, 40)
		rowText(head, "RARITY      normal • storm • mega storm", {Size = UDim2.new(1, -24, 1, -8), Font = Enum.Font.GothamBlack})
		for i, item in ipairs(normal) do
			local r = row(body, 1 + i, 40)
			local c = T.RARITIES[i].color
			rowText(r, string.format("%s  x%s cash      %s • %s • %s", item.name, tostring(T.RARITIES[i].mult), pct(item.percent), pct(storm[i].percent), pct(mega[i].percent)),
				{Size = UDim2.new(1, -24, 1, -8), TextColor3 = if i == 1 then INK else Color3.fromRGB(c[1], c[2], c[3]), TextStrokeTransparency = if i >= 4 then 0.6 else 1})
		end
		local order = 2 + #normal
		for _, group in ipairs({{"SIZE", T.SIZES}, {"COLOUR", T.MUTATIONS}}) do
			local parts = {}
			for i, item in ipairs(T.odds(group[2])) do
				local name = if item.name ~= "" then item.name elseif item.id == "normal" then "Normal" else "Plain"
				table.insert(parts, string.format("%s %s (x%s)", name, pct(item.percent), tostring(group[2][i].mult)))
			end
			local r = row(body, order, 64); order += 1
			rowText(r, group[1] .. ": " .. table.concat(parts, " • "), {Size = UDim2.new(1, -24, 1, -8), TextScaled = true})
		end
		local note = row(body, order, 50)
		rowText(note, "Odds never change because of purchases. Storms are free and on a fixed schedule.", {Size = UDim2.new(1, -24, 1, -8), TextScaled = true})
	end
	builders["GIFT"] = function(body, s)
		local t = s and s.tycoon or {}
		local r = row(body, 1, 90)
		rowText(r, if t.giftReady then "Your Daily Gift is ready!\n" .. money(t.giftAmount or 0)
			else "Come back tomorrow for the next gift.\nMissing a day never resets your calendar.")
		if t.giftReady then rowButton(r, "CLAIM", MONEY, function() ctx.fire("Tycoon", {op = "gift"}); closePanel() end) end
	end
	builders["CODES"] = function(body)
		local r = row(body, 1, 70)
		local box = make("TextBox", r, {PlaceholderText = "Enter code", Text = "", ClearTextOnFocus = false, Font = Enum.Font.GothamBold,
			TextScaled = true, TextColor3 = INK, BackgroundColor3 = PAPER, Size = UDim2.new(0.62, -12, 1, -14), Position = UDim2.fromOffset(8, 7), ZIndex = 23})
		corner(box, 8)
		make("UITextSizeConstraint", box, {MaxTextSize = 24})
		rowButton(r, "REDEEM", Color3.fromRGB(120, 200, 255), function()
			if #box.Text > 0 and #box.Text <= 24 then ctx.fire("Tycoon", {op = "code", code = box.Text}) end
		end)
		local tip = row(body, 2, 50)
		rowText(tip, "New codes arrive with every update!", {Size = UDim2.new(1, -24, 1, -12)})
	end
	builders["REBIRTH"] = function(body, s)
		local t = s and s.tycoon or {}
		local r = row(body, 1, 110)
		local nextMult = 1 + 0.5 * ((t.rebirths or 0) + 1)
		rowText(r, string.format("Rebirth %d → income x%.1f forever\nKeeps your pen and Sparks. Resets cash and zones.\nCost: %s",
			(t.rebirths or 0) + 1, nextMult, money(t.rebirthCost or 0)))
		rowButton(r, "REBIRTH", Color3.fromRGB(190, 140, 255), function() ctx.fire("Tycoon", {op = "rebirth"}); closePanel() end)
	end
	builders["SHOP"] = function(body, s)
		if ctx.shop then ctx.shop(body, s, self) else
			local r = row(body, 1, 60)
			rowText(r, "Shop coming soon!", {Size = UDim2.new(1, -24, 1, -12)})
		end
	end
	function self.setBuilder(name, fn) builders[name] = fn end

	-- Floating pop text (bank, gift, code, welcome back).
	function self.pop(message, color)
		local l = text(root, {Text = message, TextColor3 = color or MONEY, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.fromOffset(520, 46), ZIndex = 30})
		if ctx.reducedMotion() then
			task.delay(2.2, function() l:Destroy() end)
		else
			TweenService:Create(l, TweenInfo.new(1.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{Position = UDim2.fromScale(0.5, 0.3), TextTransparency = 1, TextStrokeTransparency = 1}):Play()
			task.delay(1.9, function() l:Destroy() end)
		end
	end

	function self.state(s)
		if type(s) ~= "table" or type(s.tycoon) ~= "table" then return end
		latest, stateAt = s, os.clock()
		local t = s.tycoon
		sideButtons.GIFT.Badge.Visible = t.giftReady == true
		-- The SHOP only appears once the owner has created real products.
		sideButtons.SHOP.Visible = t.shop == true
		if openName == "SHOP" and t.shop ~= true then closePanel() end
		sideButtons.REBIRTH.Badge.Visible = (t.cash or 0) >= (t.rebirthCost or math.huge)
		sideButtons.PEN.Badge.Visible = (t.slotCost and (t.cash or 0) >= t.slotCost) or false
		sideButtons.ZONES.Badge.Visible = (t.zoneCost and (t.cash or 0) >= t.zoneCost) or false
		stormBanner.Visible = t.storm ~= nil
		stormBanner.Text = if t.storm == "mega" then "MEGA STORM! x3 INCOME + RARE SPARKS!" elseif t.storm == "storm" then "SPARK STORM! Rare Sparks everywhere!" else ""
		if t.welcome and (t.welcome.amount or 0) > 0 then
			self.pop(string.format("Welcome back! Your pen earned %s", money(t.welcome.amount)), MONEY)
		end
		if openName and openName ~= "CODES" then
			for _, c in ipairs(panelBody:GetChildren()) do if not c:IsA("UIListLayout") then c:Destroy() end end
			if builders[openName] then builders[openName](panelBody, latest) end
		end
	end

	function self.step()
		if not latest or not latest.tycoon then return end
		local t = latest.tycoon
		cashText.Text = money(TycoonUi.predict(t.cash, t.rate, os.clock() - stateAt))
		rateText.Text = "+" .. money(t.rate or 0) .. "/s"
		stormTimer.Text = TycoonUi.stormText(t.stormInfo, os.clock() - stateAt)
	end

	function self.isOpen() return openName ~= nil end
	self.close = closePanel
	self.open = openPanel
	return self
end

return TycoonUi
