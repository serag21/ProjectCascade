-- Hype release (H1-H3): the money layer of the HUD. Presentation only; every
-- button fires a server action and the server decides.
--   * Cash counter (left-middle): predicted locally from the server's cash + $/s,
--     corrected on every state.
--   * Side buttons: PEN, SHOP, GIFT (badge when ready), CODES, REBIRTH.
--   * One modal panel at a time; Esc / the X closes it. Never opens by itself mid-round.
--   * Pop text for banked Sparks, gifts, codes and the welcome-back credit.
local TweenService = game:GetService("TweenService")
local MoneyLayout = require(script.Parent:WaitForChild("MoneyLayout"))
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
-- Border outline only: a UIStroke on a text object defaults to stroking the
-- letters (Contextual), which smeared every button label (owner screenshot).
local function stroke(o, color, t)
	make("UIStroke", o, {Color = color or INK, Thickness = t or 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border})
end
-- Labels: Builder Sans with a thin, soft outline only where they sit on the world
-- (outline = true); labels on solid panels are plain.
local function text(parent, props)
	local l = make("TextLabel", parent, {BackgroundTransparency = 1, Font = Enum.Font.BuilderSansExtraBold, TextColor3 = PAPER,
		TextScaled = true, TextStrokeTransparency = 1, Text = ""})
	local outline = props.outline
	props.outline = nil
	for k, v in pairs(props) do l[k] = v end
	if outline then
		make("UIStroke", l, {Color = INK, Thickness = 1.5, Transparency = 0.25, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual})
	end
	make("UITextSizeConstraint", l, {MaxTextSize = 40, MinTextSize = 9})
	return l
end
local function button(parent, label, color, props, onClick)
	local b = make("TextButton", parent, {AutoButtonColor = true, BackgroundColor3 = color or GOLD, Font = Enum.Font.BuilderSansExtraBold,
		TextColor3 = INK, TextScaled = true, Text = label})
	for k, v in pairs(props or {}) do b[k] = v end
	corner(b, 12); stroke(b, INK, 2)
	-- Padding keeps scaled text off the edges; a calmer max size reads cleaner.
	make("UIPadding", b, {PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6)})
	make("UITextSizeConstraint", b, {MaxTextSize = 22, MinTextSize = 10})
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
	local cashBox = make("Frame", root, {Name = "Cash", Position = UDim2.fromOffset(12, 68),
		Size = UDim2.fromOffset(210, 62), BackgroundColor3 = INK, BackgroundTransparency = 0.25})
	corner(cashBox, 14)
	local cashText = text(cashBox, {Name = "Amount", Size = UDim2.new(1, -16, 0.62, 0), Position = UDim2.fromOffset(8, 2),
		TextColor3 = MONEY, TextXAlignment = Enum.TextXAlignment.Left})
	local rateText = text(cashBox, {Name = "Rate", Size = UDim2.new(1, -16, 0.34, 0), Position = UDim2.new(0, 8, 0.62, 0),
		Font = Enum.Font.BuilderSansBold, TextXAlignment = Enum.TextXAlignment.Left})
	-- D3: the counter explains itself ("from N Sparks ›") and opens PEN when tapped.
	local cashTap = make("TextButton", cashBox, {Name = "OpenPen", BackgroundTransparency = 1, Text = "", Size = UDim2.fromScale(1, 1), ZIndex = 6})
	local gain = text(root, {Name = "RateGain", outline = true, TextColor3 = MONEY, Visible = false, ZIndex = 7,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.fromOffset(220, 26)})
	local explainer = make("Frame", root, {Name = "IncomeExplainer", BackgroundColor3 = PAPER, Visible = false, ZIndex = 8,
		Size = UDim2.fromOffset(250, 76)})
	corner(explainer, 12); stroke(explainer, MONEY, 3)
	text(explainer, {Text = "◀ Your caught Sparks earn this cash every second, even when you're away. Tap here or PEN to see each one.",
		TextColor3 = INK, Font = Enum.Font.BuilderSansBold, Size = UDim2.new(1, -16, 1, -12), Position = UDim2.fromOffset(8, 6),
		TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 9})
	local stormBanner = text(root, {Name = "Storm", outline = true, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 100),
		Size = UDim2.fromOffset(420, 34), TextColor3 = PINK, Visible = false})
	-- Next-storm countdown above the cash counter (storms are free and announced).
	local stormTimer = text(root, {Name = "StormTimer", outline = true, Position = UDim2.fromOffset(14, 46),
		Size = UDim2.fromOffset(210, 20), Font = Enum.Font.BuilderSansBold, TextColor3 = Color3.fromRGB(190, 220, 255),
		TextXAlignment = Enum.TextXAlignment.Left})

	-- Side buttons.
	local side = make("Frame", root, {Name = "Side", Position = UDim2.fromOffset(12, 138),
		Size = UDim2.fromOffset(120, 310), BackgroundTransparency = 1})
	local grid = make("UIGridLayout", side, {CellSize = UDim2.fromOffset(120, 44), CellPadding = UDim2.fromOffset(6, 6),
		FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder})
	-- Responsive placement (MoneyLayout, tested against every reference viewport).
	local function relayout()
		local camera = workspace.CurrentCamera
		local size = if camera then camera.ViewportSize else Vector2.new(1280, 684)
		local L = MoneyLayout.compute(size.X, size.Y)
		local function put(o, r) o.Position = UDim2.fromOffset(r[1], r[2]); o.Size = UDim2.fromOffset(r[3], r[4]) end
		put(stormTimer, L.stormTimer); put(cashBox, L.cash); put(side, L.side)
		local c = L.cash
		gain.Position = UDim2.fromOffset(c[1] + c[3] + 8, c[2] + math.floor(c[4] * 0.55))
		explainer.Position = UDim2.fromOffset(c[1] + c[3] + 10, c[2] - 4)
		explainer.Size = UDim2.fromOffset(if L.compact then 200 else 250, if L.compact then 64 else 76)
		grid.CellSize = UDim2.fromOffset(L.cell.w, L.cell.h)
		grid.CellPadding = UDim2.fromOffset(L.gap, L.gap)
	end
	if workspace.CurrentCamera then workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(relayout) end
	local panel, panelTitle, panelBody
	local penNew = false -- new Sparks banked since PEN was last opened
	local openName = nil
	local lastKey = nil -- content key of the open panel (rebuildKey)
	local builders = {}

	local function closePanel()
		openName = nil
		if panel then panel.Visible = false end
	end
	local function openPanel(name)
		if name == "PEN" then penNew = false end
		if openName == name then closePanel(); return end
		openName = name
		lastKey = nil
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
	cashTap.Activated:Connect(function() explainer.Visible = false; openPanel("PEN") end)
	relayout()
	cashBox.Visible = false; side.Visible = false; stormTimer.Visible = false -- until state() says otherwise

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
		local l = text(r, {Text = t, TextColor3 = INK, TextStrokeTransparency = 1, Font = Enum.Font.BuilderSansBold, ZIndex = 23,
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
		local dexRow = row(body, 0, 62)
		local c = t.collection
		rowText(dexRow, if c then string.format("SPARKDEX %d / %d  •  Buddies %d / %d\nCollect every rarity for permanent bonuses", c.cells or 0, c.total or 84, #(c.buddies or {}), c.slots or 1)
			else "SPARKDEX & BUDDIES")
		rowButton(dexRow, "OPEN DEX", Color3.fromRGB(255, 200, 120), function() openPanel("SPARKDEX") end)
		-- Your Sparks, best first, each with what it earns (D3).
		local order = 10
		for i, p in ipairs(c and c.pen or {}) do
			if i > 12 then break end
			local item = ctx.traits and ctx.traits.decode(p.entry)
			local def = item and ctx.creatures and ctx.creatures.byId[item.species]
			if item and def then
				local rarity, extraName = ctx.traits.label(item)
				local rgb = ctx.traits.RARITIES[item.r].color
				local r = row(body, order, 40); order += 1
				rowText(r, string.format("%s%s %s%s", if extraName ~= "" then extraName .. " " else "", rarity, def.name,
					if (p.count or 1) > 1 then "  x" .. p.count else ""),
					{Size = UDim2.new(0.66, -12, 1, -8), TextColor3 = if item.r == 1 then INK else Color3.fromRGB(rgb[1], rgb[2], rgb[3]),
						TextStrokeTransparency = if item.r >= 4 then 0.7 else 1})
				rowText(r, money(p.rate or 0) .. "/s" .. (if (p.count or 1) > 1 then " each" else ""),
					{Size = UDim2.new(0.34, -12, 1, -8), Position = UDim2.new(0.66, 0, 0, 4), TextXAlignment = Enum.TextXAlignment.Right})
			end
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
		rowText(head, "RARITY      normal • storm • mega storm", {Size = UDim2.new(1, -24, 1, -8), Font = Enum.Font.BuilderSansExtraBold})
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
	-- SPARKDEX (C3): Buddies first (the choice that changes play), then the pen
	-- to pick from, milestones with their stated rewards, and the 12 x 7 grid.
	builders["SPARKDEX"] = function(body, s)
		local c = s and s.tycoon and s.tycoon.collection
		local T, C, defs = ctx.traits, ctx.collection, ctx.creatures
		if not c or not T or not C or not defs then
			rowText(row(body, 1, 50), "Bank Sparks to start your Sparkdex!", {Size = UDim2.new(1, -24, 1, -12)})
			return
		end
		local order = 0
		local function nextOrder() order += 1; return order end
		local function nameOf(entry)
			local item = T.decode(entry)
			local def = item and defs.byId[item.species]
			if not item or not def then return nil end
			local rarity, extraName = T.label(item)
			return item, def, string.format("%s%s %s", if extraName ~= "" then extraName .. " " else "", rarity, def.name)
		end
		local function rarityColor(r)
			local rgb = T.RARITIES[r].color
			return if r == 1 then INK else Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		end
		local head = row(body, nextOrder(), 56)
		rowText(head, string.format("%d / %d caught  •  collection bonus +%d%% cash", c.cells or 0, c.total or 84,
			math.floor((c.income or 0) * 100 + 0.5)), {Size = UDim2.new(1, -24, 1, -12), Font = Enum.Font.BuilderSansExtraBold})
		-- Buddies.
		local equipped = {}
		local bh = row(body, nextOrder(), 54)
		rowText(bh, string.format("BUDDIES %d / %d  •  a Buddy follows you and lends its power", #(c.buddies or {}), c.slots or 1),
			{Size = UDim2.new(1, -24, 1, -12), TextScaled = true})
		for _, b in ipairs(c.buddies or {}) do
			equipped[b.entry] = true
			local item, _, label = nameOf(b.entry)
			if item then
				local r = row(body, nextOrder(), 64)
				rowText(r, string.format("%s\n%s: %s", label, b.name or "", b.text or ""), {TextColor3 = rarityColor(item.r), TextStrokeTransparency = if item.r >= 4 then 0.6 else 1})
				rowButton(r, "SEND BACK", Color3.fromRGB(230, 230, 240), function() ctx.fire("Tycoon", {op = "buddy", entry = b.entry}) end)
			end
		end
		-- Pen: pick a Buddy (best first; one per species counts).
		for _, p in ipairs(c.pen or {}) do
			if not equipped[p.entry] then
				local item, _, label = nameOf(p.entry)
				local power = item and C.POWERS[item.species]
				if item and power then
					local _, ptext = C.power(item.species, item)
					local r = row(body, nextOrder(), 64)
					rowText(r, string.format("%s%s  %s/s\n%s: %s", label, if (p.count or 1) > 1 then " x" .. p.count else "", money(p.rate or 0), power.name, ptext),
						{TextColor3 = rarityColor(item.r), TextStrokeTransparency = if item.r >= 4 then 0.6 else 1})
					rowButton(r, "MAKE BUDDY", Color3.fromRGB(255, 200, 120), function() ctx.fire("Tycoon", {op = "buddy", entry = p.entry}) end)
				end
			end
		end
		-- Milestones.
		for _, m in ipairs(c.milestones or {}) do
			local r = row(body, nextOrder(), 54)
			local reward = {}
			if (m.income or 0) > 0 then table.insert(reward, string.format("+%d%% cash", math.floor(m.income * 100 + 0.5))) end
			if m.buddySlot then table.insert(reward, "+1 Buddy slot") end
			if m.title then table.insert(reward, "title " .. m.title) end
			rowText(r, string.format("%s %s  (%d/%d)\n%s  •  %s", if m.done then "✓" else "○", m.name, m.have or 0, m.goal or 1, m.text, table.concat(reward, ", ")),
				{Size = UDim2.new(1, -24, 1, -12), TextScaled = true, TextColor3 = if m.done then Color3.fromRGB(30, 140, 70) else INK})
		end
		-- Grid: species x rarity.
		local legend = row(body, nextOrder(), 34)
		rowText(legend, "C   U   R   E   L   M   S", {Size = UDim2.new(0.5, -12, 1, -8), Position = UDim2.new(0.42, 0, 0, 4), TextXAlignment = Enum.TextXAlignment.Left})
		for _, def in ipairs(defs.species) do
			local r = row(body, nextOrder(), 34)
			local mask = (c.dex or {})[def.id] or 0
			rowText(r, def.name, {Size = UDim2.new(0.4, -12, 1, -8), Position = UDim2.fromOffset(12, 4), TextColor3 = if mask > 0 then INK else Color3.fromRGB(150, 150, 165)})
			for k = 1, #T.RARITIES do
				local have = C.hasRarity(mask, k)
				local cell = make("Frame", r, {Size = UDim2.fromOffset(20, 20), Position = UDim2.new(0.42, (k - 1) * 26, 0.5, -10), ZIndex = 23,
					BackgroundColor3 = if have then rarityColor(k) else Color3.fromRGB(205, 205, 218)})
				corner(cell, 6)
				if have and k >= 5 then stroke(cell, Color3.fromRGB(255, 255, 255), 2) end
			end
		end
	end
	-- Panels that only rebuild when their content changes (keyed on state).
	local rebuildKey = {
		SPARKDEX = function(s)
			local c = s.tycoon and s.tycoon.collection
			if not c then return "" end
			local parts = {tostring(c.cells), tostring(c.slots)}
			for _, b in ipairs(c.buddies or {}) do table.insert(parts, b.entry) end
			for _, p in ipairs(c.pen or {}) do table.insert(parts, p.entry .. "x" .. tostring(p.count)) end
			return table.concat(parts, ",")
		end,
	}
	builders["GIFT"] = function(body, s)
		local t = s and s.tycoon or {}
		local r = row(body, 1, 90)
		rowText(r, if t.giftReady then "Your Daily Gift is ready!\n" .. money(t.giftAmount or 0)
			else "Come back tomorrow for the next gift.\nMissing a day never resets your calendar.")
		if t.giftReady then rowButton(r, "CLAIM", MONEY, function() ctx.fire("Tycoon", {op = "gift"}); closePanel() end) end
	end
	builders["CODES"] = function(body)
		local r = row(body, 1, 70)
		local box = make("TextBox", r, {PlaceholderText = "Enter code", Text = "", ClearTextOnFocus = false, Font = Enum.Font.BuilderSansBold,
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
		local l = text(root, {Text = message, TextColor3 = color or MONEY, outline = true, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.fromOffset(520, 46), ZIndex = 30})
		if ctx.reducedMotion() then
			task.delay(2.2, function() l:Destroy() end)
		else
			TweenService:Create(l, TweenInfo.new(1.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{Position = UDim2.fromScale(0.5, 0.3), TextTransparency = 1, TextStrokeTransparency = 1}):Play()
			task.delay(1.9, function() l:Destroy() end)
		end
	end

	-- Rarity reveal (H4): banking a Rare-or-better Spark shows a short centre
	-- card. One at a time (a newer reveal replaces the old); no flashing; the
	-- reduced-motion setting skips the scale pop.
	local revealCard
	function self.reveal(info)
		if type(info) ~= "table" then return end
		if revealCard then revealCard:Destroy(); revealCard = nil end
		local color = info.color or GOLD
		local card = make("Frame", root, {Name = "Reveal", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.3),
			Size = UDim2.fromOffset(380, if info.power then 140 else 112), BackgroundColor3 = INK, BackgroundTransparency = 0.15, ZIndex = 25})
		corner(card, 18); stroke(card, color, 4)
		make("UISizeConstraint", card, {MaxSize = Vector2.new(380, 140), MinSize = Vector2.new(240, 84)})
		-- C3: a first-ever species x rarity says NEW!, and every reveal names the
		-- Buddy power this Spark would lend (the reason to want a better one).
		local lines = if info.power then 3 else 2
		text(card, {Name = "Rarity", Text = (if info.new then "NEW! " else "") .. string.upper(info.rarity or "") .. "!", TextColor3 = color,
			Size = UDim2.new(1, -16, 1 / lines, -4), Position = UDim2.fromOffset(8, 4), ZIndex = 26})
		text(card, {Name = "Detail", Text = (info.detail or "") .. "  •  " .. money(info.rate or 0) .. "/s", Font = Enum.Font.BuilderSansBold,
			Size = UDim2.new(1, -16, 1 / lines, -6), Position = UDim2.new(0, 8, 1 / lines, 2), ZIndex = 26})
		if info.power then
			text(card, {Name = "Power", Text = info.power, Font = Enum.Font.BuilderSansBold, TextColor3 = Color3.fromRGB(255, 220, 150),
				Size = UDim2.new(1, -16, 1 / lines, -8), Position = UDim2.new(0, 8, 2 / lines, 2), ZIndex = 26})
		end
		revealCard = card
		if not ctx.reducedMotion() then
			local scale = make("UIScale", card, {Scale = 0.6})
			TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {Scale = 1}):Play()
		end
		if ctx.sfx then ctx.sfx(if (info.tier or 3) >= 5 then "stampede_stinger" else "tech_stinger") end
		task.delay(if (info.tier or 3) >= 5 then 2.6 else 1.8, function()
			if revealCard == card then revealCard = nil end
			card:Destroy()
		end)
	end

	function self.state(s)
		if type(s) ~= "table" or type(s.tycoon) ~= "table" then return end
		latest, stateAt = s, os.clock()
		local t = s.tycoon
		-- The Sparkdex payload only arrives when it changes: keep the last one.
		if t.collection then self.collection = t.collection else t.collection = self.collection end
		-- First minute: nothing but the catch loop. The money HUD appears once the
		-- first Sparks are in the pen (or for any returning player).
		local started = (t.count or 0) > 0 or (t.cash or 0) > 0 or (t.rebirths or 0) > 0
		if started ~= self.started then
			if started and self.started == false then
				-- First Sparks banked: point at the counter and say what it is.
				explainer.Visible = true
				task.delay(10, function() explainer.Visible = false end)
			end
			self.started = started
			cashBox.Visible = started; side.Visible = started; stormTimer.Visible = started
		end
		-- Income went up after a bank: "+$X/s new Sparks" beside the counter.
		local rate = t.rate or 0
		if self.lastRate and rate > self.lastRate + 0.01 and (t.count or 0) > (self.lastCount or 0) then
			gain.Text = "+" .. money(rate - self.lastRate) .. "/s from new Sparks"
			gain.Visible = true
			penNew = true
			local shown = gain.Text
			task.delay(4, function() if gain.Text == shown then gain.Visible = false end end)
		end
		self.lastRate, self.lastCount = rate, t.count or 0
		sideButtons.GIFT.Badge.Visible = t.giftReady == true
		-- The SHOP only appears once the owner has created real products.
		sideButtons.SHOP.Visible = t.shop == true
		if openName == "SHOP" and t.shop ~= true then closePanel() end
		sideButtons.REBIRTH.Badge.Visible = (t.cash or 0) >= (t.rebirthCost or math.huge)
		sideButtons.PEN.Badge.Visible = penNew or (t.slotCost and (t.cash or 0) >= t.slotCost) or false
		sideButtons.ZONES.Badge.Visible = (t.zoneCost and (t.cash or 0) >= t.zoneCost) or false
		stormBanner.Visible = t.storm ~= nil
		stormBanner.Text = if t.storm == "mega" then "MEGA STORM! x3 INCOME + RARE SPARKS!" elseif t.storm == "storm" then "SPARK STORM! Rare Sparks everywhere!" else ""
		if t.welcome and (t.welcome.amount or 0) > 0 then
			self.pop(string.format("Welcome back! Your pen earned %s", money(t.welcome.amount)), MONEY)
		end
		if openName and openName ~= "CODES" then
			local keyFn = rebuildKey[openName]
			local key = if keyFn then openName .. keyFn(latest) else nil
			if key == nil or key ~= lastKey then
				lastKey = key
				for _, c in ipairs(panelBody:GetChildren()) do if not c:IsA("UIListLayout") then c:Destroy() end end
				if builders[openName] then builders[openName](panelBody, latest) end
			end
		end
	end

	function self.step()
		if not latest or not latest.tycoon then return end
		local t = latest.tycoon
		cashText.Text = money(TycoonUi.predict(t.cash, t.rate, os.clock() - stateAt))
		rateText.Text = "+" .. money(t.rate or 0) .. "/s from " .. tostring(t.count or 0) .. " Sparks  ›"
		stormTimer.Text = TycoonUi.stormText(t.stormInfo, os.clock() - stateAt)
	end

	function self.isOpen() return openName ~= nil end
	self.close = closePanel
	self.open = openPanel
	return self
end

return TycoonUi
