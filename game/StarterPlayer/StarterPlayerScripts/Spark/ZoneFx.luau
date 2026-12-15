-- ZoneFx (2026-12-14): the client side of the zone events: Fizz Geysers (Canyon),
-- the Aurora Starfall, the Legends and the hourly First Spark. Cosmetic only: the
-- server decides every daze, launch, wrap, ring and reward (Main + ZoneEvents).
-- The First Spark is not in the herd packets: the client flies its own copy of the
-- server's course with the same pure ZoneEvents code and resyncs on every update.
-- Pure helpers (courseFrom, lines, banner) are tested in tests/SparkZoneEvents.spec.
local ZoneFx = {}
-- In Roblox the shared module; offline specs (no `game`) inject it with ZoneFx.use.
local ZoneEvents = if game then require(game:GetService("ReplicatedStorage"):WaitForChild("Spark"):WaitForChild("ZoneEvents")) else nil
function ZoneFx.use(zoneEvents) ZoneEvents = zoneEvents end

local GOLD = {255, 217, 90}
local AQUA = {110, 235, 255}
local VIOLET = {190, 150, 255}
local ORB = {255, 246, 214}
ZoneFx.LegendGlow = {grandbloom = {255, 160, 200}, thunderhoof = {255, 225, 77}, borealynx = {120, 255, 224}}
ZoneFx.OrbHover = 2.2 -- studs above the glint ground

local function finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
local function vec(v)
	if typeof(v) == "Vector3" or (type(v) == "table" and finite(v.X) and finite(v.Y) and finite(v.Z)) then
		return v.X, v.Y, v.Z
	end
	return nil
end
local function clock(seconds)
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then return string.format("%d:%02d:%02d", seconds // 3600, (seconds // 60) % 60, seconds % 60) end
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end
ZoneFx.clock = clock

-- Pure: a client copy of the server course from a snapshot {phase, glint, age,
-- points = world positions, rings, key}. Points become {x, z, groundY}.
function ZoneFx.courseFrom(snap, now)
	if type(snap) ~= "table" or type(snap.points) ~= "table" or #snap.points < 2 or not finite(now) then return nil end
	local points = {}
	for i, v in ipairs(snap.points) do
		local x, y, z = vec(v)
		if not x then return nil end
		points[i] = {x, z, y}
	end
	local F = ZoneEvents.FirstSpark
	local course = ZoneEvents.newCourse(points, now)
	local phase = snap.phase
	if phase ~= "rest" and phase ~= "streak" and phase ~= "leaving" then phase = "gone" end
	course.glint = math.clamp(math.floor(tonumber(snap.glint) or 1), 1, #points)
	course.phase = phase
	course.phaseAt = now - math.clamp(tonumber(snap.age) or 0, 0, 30)
	course.phaseEnds = course.phaseAt + (if phase == "rest" then F.rest elseif phase == "gone" then 0 else F.streak)
	local rings = math.clamp(math.floor(tonumber(snap.rings) or 0), 0, F.rings)
	for i = 1, rings do course.rings[i] = {userId = 0, area = 0, at = now} end
	course.key = snap.key
	return course
end

-- Pure: the event lines for the Goals tab. zone = latest State.zone (or nil);
-- elapsed = seconds since it arrived; events = profile.events; names = zone names;
-- legends = {[zone] = {id, name}}; here = current zone index.
-- -> {{name, title, detail}, ...}
function ZoneFx.lines(zone, elapsed, events, names, legends, here)
	local out = {}
	elapsed = if finite(elapsed) then math.max(0, elapsed) else 0
	local F = ZoneEvents.FirstSpark
	local marks = {}
	for i, minute in ipairs(F.marks) do
		table.insert(marks, string.format("%s :%02d", names[i] or ("Zone " .. i), minute))
	end
	local nextHere = nil
	if type(zone) == "table" and type(zone.marks) == "table" and finite(zone.serverTime) and finite(zone.marks[here]) then
		nextHere = zone.marks[here] - zone.serverTime - elapsed
	end
	local live = type(zone) == "table" and type(zone.firstSpark) == "table"
	table.insert(out, {name = "FirstSpark", title = "THE FIRST SPARK • hourly contest, most rings wins",
		detail = table.concat(marks, " • ") .. " each hour"
			.. (if live then " • FLYING HERE NOW!" elseif nextHere and nextHere >= 0 then " • here in " .. clock(nextHere) else "")})
	local legend = legends[here]
	if legend then
		local detail
		if type(zone) == "table" and type(zone.legend) == "table" then
			detail = string.format("HERE NOW • wraps %d/%d • loop its whole body together", tonumber(zone.legend.wraps) or 0,
				tonumber(zone.legend.need) or 0)
		elseif type(zone) == "table" and finite(zone.legendIn) then
			local n = math.max(0, math.floor(zone.legendIn))
			detail = if n == 0 then "arrives later this round" elseif n == 1 then "arrives next round" else "arrives in " .. n .. " rounds"
		else
			detail = "visits every 4th round"
		end
		table.insert(out, {name = "Legend", title = "LEGEND • " .. string.upper(legend.name), detail = detail})
	end
	events = if type(events) == "table" then events else {}
	local crowns = 0
	for _, n in pairs(type(events.crowns) == "table" and events.crowns or {}) do crowns += tonumber(n) or 0 end
	local tokens = {}
	for zoneIndex = 1, #names do
		local l = legends[zoneIndex]
		if l then
			local have = math.min(tonumber(type(events.tokens) == "table" and events.tokens[l.id]) or 0, ZoneEvents.LegendTokensForTrail)
			table.insert(tokens, string.format("%s %d/%d", l.name, have, ZoneEvents.LegendTokensForTrail))
		end
	end
	table.insert(out, {name = "EventRewards", title = "YOUR EVENT REWARDS",
		detail = string.format("Crowns %d/%d • Embers %d/%d • Tokens: %s", math.min(crowns, ZoneEvents.CrownTrail.count),
			ZoneEvents.CrownTrail.count, math.min(tonumber(events.embers) or 0, ZoneEvents.EmberTrail.count),
			ZoneEvents.EmberTrail.count, table.concat(tokens, ", "))})
	return out
end

-- Pure: the top banner text, or nil. course = client course; legend = {name, wraps, need, endsAt}.
function ZoneFx.banner(course, legend, now)
	if course and course.phase ~= "gone" and course.phase ~= "caught" then
		local F = ZoneEvents.FirstSpark
		local text = string.format("THE FIRST SPARK • RINGS %d/%d", #course.rings, F.rings)
		if course.phase == "rest" then text ..= " • RING IT NOW!" end
		return text
	end
	if legend and finite(legend.endsAt) and legend.endsAt > now then
		return string.format("%s • WRAPS %d/%d • %ds", string.upper(legend.name), legend.wraps or 0, legend.need or 0,
			math.ceil(legend.endsAt - now))
	end
	return nil
end

-------------------------------------------------------------------- Roblox
-- ctx = {gui, fxFolder, creaturesFolder, hud, loopFx, sfx, pop(text, Color3), player,
--        reduced(), legendName(id)}
function ZoneFx.new(ctx)
	local self = {}
	local function rgb(t) return Color3.fromRGB(t[1], t[2], t[3]) end
	local course, orb, orbLabel, restShown = nil, nil, nil, nil
	local glints, glintUntil = {}, 0
	local zone, zoneAt = nil, 0
	local legend = nil

	local banner = Instance.new("TextLabel")
	banner.Name = "ZoneEventBanner"; banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.new(0.5, 0, 0, 96); banner.Size = UDim2.fromOffset(460, 34)
	banner.BackgroundColor3 = Color3.fromRGB(27, 36, 64); banner.BackgroundTransparency = 0.25
	banner.TextColor3 = rgb(GOLD); banner.Font = Enum.Font.BuilderSansExtraBold; banner.TextScaled = true
	banner.Visible = false; banner.Parent = ctx.gui
	local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 12); corner.Parent = banner
	local pad = Instance.new("UIPadding"); pad.PaddingLeft = UDim.new(0, 10); pad.PaddingRight = UDim.new(0, 10); pad.Parent = banner

	local function clearGlints()
		for _, p in ipairs(glints) do p:Destroy() end
		table.clear(glints)
		glintUntil = 0
	end
	local function showGlints(list, seconds)
		clearGlints()
		for _, v in ipairs(list) do
			local x, y, z = vec(v)
			if x then
				local p = Instance.new("Part")
				p.Name = "FirstSparkGlint"; p.Shape = Enum.PartType.Ball; p.Size = Vector3.new(0.9, 0.9, 0.9)
				p.Material = Enum.Material.Neon; p.Color = rgb(GOLD); p.Anchored = true
				p.CanCollide, p.CanQuery, p.CanTouch = false, false, false; p.CastShadow = false
				p.Position = Vector3.new(x, y + 0.6, z)
				if not ctx.reduced() then
					local sparkle = Instance.new("ParticleEmitter")
					sparkle.Rate = 4; sparkle.Lifetime = NumberRange.new(0.5, 0.9); sparkle.Speed = NumberRange.new(0.5, 1.5)
					sparkle.Size = NumberSequence.new(0.3, 0); sparkle.Color = ColorSequence.new(rgb(GOLD)); sparkle.LightEmission = 1
					sparkle.Parent = p
				end
				p.Parent = ctx.fxFolder
				table.insert(glints, p)
			end
		end
		glintUntil = os.clock() + seconds
	end
	local function ensureOrb()
		if orb and orb.Parent then return end
		local p = Instance.new("Part")
		p.Name = "FirstSparkOrb"; p.Shape = Enum.PartType.Ball; p.Size = Vector3.new(2.4, 2.4, 2.4)
		p.Material = Enum.Material.Neon; p.Color = rgb(ORB); p.Anchored = true
		p.CanCollide, p.CanQuery, p.CanTouch = false, false, false; p.CastShadow = false
		local light = Instance.new("PointLight")
		light.Range = 18; light.Brightness = 2.2; light.Color = rgb(GOLD); light.Parent = p
		local sparkle = Instance.new("ParticleEmitter")
		sparkle.Rate = if ctx.reduced() then 4 else 16; sparkle.Lifetime = NumberRange.new(0.5, 1)
		sparkle.Speed = NumberRange.new(1, 3); sparkle.Size = NumberSequence.new(0.5, 0)
		sparkle.Color = ColorSequence.new(rgb(GOLD)); sparkle.LightEmission = 1; sparkle.Parent = p
		local hl = Instance.new("Highlight")
		hl.FillTransparency = 1; hl.OutlineColor = rgb(GOLD); hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop; hl.Parent = p
		local gui = Instance.new("BillboardGui")
		gui.Size = UDim2.fromOffset(240, 46); gui.StudsOffset = Vector3.new(0, 2.6, 0); gui.AlwaysOnTop = true
		gui.LightInfluence = 0; gui.MaxDistance = 400
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1; label.Size = UDim2.fromScale(1, 1); label.Font = Enum.Font.BuilderSansExtraBold
		label.TextScaled = true; label.TextColor3 = rgb(GOLD); label.TextStrokeTransparency = 0
		label.Text = "THE FIRST SPARK"; label.Parent = gui
		gui.Parent = p
		p.Parent = ctx.fxFolder
		orb, orbLabel = p, label
	end
	local function dropOrb()
		if orb then orb:Destroy() end
		orb, orbLabel, course, restShown = nil, nil, nil, nil
	end
	local function setCourse(snap, now)
		local next = ZoneFx.courseFrom(snap, now)
		if not next then return end
		if next.phase == "gone" then dropOrb(); clearGlints(); return end
		course = next
		ensureOrb()
	end
	local function legendTag(id, text)
		if not ctx.creaturesFolder then return end
		for _, m in ipairs(ctx.creaturesFolder:GetChildren()) do
			if m:GetAttribute("Legend") == id then
				local tag = m.PrimaryPart and m.PrimaryPart:FindFirstChild("LegendTag")
				local label = tag and tag:FindFirstChild("Label")
				if label then label.Text = text end
			end
		end
	end
	local function legendColor(id)
		return rgb(ZoneFx.LegendGlow[id] or GOLD)
	end

	-- Event feedback for the zone events -> true when handled.
	function self.event(extra, now)
		local at = extra.position
		if extra.event == "fizz_geysers" then
			if extra.telegraph and typeof(at) == "Vector3" then
				ctx.loopFx.telegraph(at, extra.radius or 9, extra.seconds or 3, rgb(AQUA))
				ctx.sfx.play("bloom_chime", 1.3)
			elseif extra.erupt and typeof(at) == "Vector3" then
				ctx.loopFx.hopRing(at)
				ctx.sfx.play("bounce_cap")
				if (extra.dazed or 0) > 0 then ctx.hud.callout(string.format("GEYSER! %d DAZED", extra.dazed), now) end
			elseif extra.toast then
				ctx.sfx.play("bloom_chime")
			end
			return true
		elseif extra.event == "starfall" then
			if extra.telegraph and typeof(at) == "Vector3" then
				ctx.loopFx.telegraph(at, extra.radius or 8, extra.seconds or 2, rgb(VIOLET))
				ctx.sfx.play("bloom_chime", 0.8)
			elseif extra.toast then
				ctx.sfx.play("bloom_open")
			end
			return true
		elseif extra.event == "legend" then
			local name = (ctx.legendName and ctx.legendName(extra.legend)) or "LEGEND"
			if extra.telegraph then
				if typeof(at) == "Vector3" then
					ctx.loopFx.pillar(at, (extra.seconds or 10) + 4)
					ctx.loopFx.telegraph(at, 9, extra.seconds or 10, legendColor(extra.legend))
				end
				ctx.sfx.play("bloom_open")
			elseif extra.spawned then
				legend = {id = extra.legend, name = name, wraps = 0, need = extra.need or 3, endsAt = now + (extra.seconds or 40)}
				ctx.hud.callout(string.upper(name) .. "!", now)
				ctx.sfx.play("stampede_horn")
			elseif extra.wrap then
				if legend and legend.id == extra.legend then legend.wraps = extra.wrap end
				ctx.hud.callout(string.format("%s %d/%d", string.upper(name), extra.wrap, extra.need or 0), now)
				ctx.sfx.play("chain_up", 1 + 0.1 * extra.wrap)
				legendTag(extra.legend, string.format("%s\nWRAPS %d/%d", string.upper(name), extra.wrap, extra.need or 0))
			elseif extra.caught then
				legend = nil
				ctx.sfx.play("stampede_stinger")
				if typeof(at) == "Vector3" then ctx.loopFx.bank(at, 12) end
			elseif extra.escaped then
				legend = nil
			end
			return true
		end
		return false
	end

	-- Feedback kinds owned here -> true when handled.
	function self.feedback(data, extra, now)
		local kind = data.kind
		if kind == "Launch" then
			local character = ctx.player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root then
				local height = math.clamp(tonumber(extra.height) or 30, 4, 40)
				local v = root.AssemblyLinearVelocity
				root.AssemblyLinearVelocity = Vector3.new(v.X, math.sqrt(2 * workspace.Gravity * height), v.Z)
			end
			ctx.hud.callout("WHOOSH!", now)
			ctx.sfx.play("bounce_cap", 0.8)
			return true
		elseif kind == "Starfall" then
			if typeof(data.position) == "Vector3" then ctx.loopFx.hopRing(data.position) end
			ctx.sfx.play("tech_stinger")
			if data.text and data.text ~= "" then ctx.hud.callout(data.text, now) end
			return true
		elseif kind == "Legend" then
			local color = legendColor(extra.legend)
			ctx.pop(data.text or "LEGEND CAUGHT!", color)
			ctx.hud.callout("LEGEND CAUGHT!", now)
			ctx.sfx.play("stampede_stinger")
			if type(extra.trail) == "string" then ctx.pop("NEW TRAIL UNLOCKED: " .. string.upper(extra.trail) .. "!", rgb(GOLD)) end
			return true
		elseif kind == "FirstSpark" then
			if type(extra.course) == "table" then setCourse(extra.course, now) end
			if extra.beam then
				if typeof(extra.position) == "Vector3" then ctx.loopFx.pillar(extra.position, (extra.seconds or 60) + 2) end
				ctx.sfx.play("bloom_open")
			end
			if type(extra.glints) == "table" then showGlints(extra.glints, (extra.seconds or 10) + 40) end
			if extra.started then
				ctx.hud.callout("THE FIRST SPARK!", now)
				ctx.sfx.play("stampede_horn")
			end
			if extra.ringMine then
				ctx.hud.callout(data.text or "RING!", now)
				ctx.sfx.play("chain_up", 1.3)
			elseif extra.ring then
				ctx.sfx.play("chain_up")
			end
			if extra.photo then ctx.hud.hint(data.text, now, 3) end
			if extra.crowned then
				ctx.pop(data.text or "SPARKBEARER!", rgb(GOLD))
				ctx.hud.callout("SPARKBEARER!", now)
				ctx.sfx.play("stampede_stinger")
				if orb then ctx.loopFx.bank(orb.Position, 16) end
			elseif extra.ember then
				ctx.pop(data.text or "FIRST SPARK ASSIST!", rgb({255, 160, 90}))
			end
			if extra.caught or extra.escaped then
				if extra.caught and orb then ctx.loopFx.bank(orb.Position, 10) end
				dropOrb(); clearGlints()
			end
			-- Plain arena lines (ring landed by someone, escaped...) go to the toast.
			if data.text and data.text ~= "" and not extra.ringMine and not extra.photo and not extra.crowned and not extra.ember then
				ctx.hud.toast(data.text, now)
			end
			return true
		end
		return false
	end

	-- State.zone (sent when it changes): late joiners pick up a live course.
	function self.state(data, now)
		local z = data.zone
		if type(z) ~= "table" then return end
		zone, zoneAt = z, now
		if type(z.firstSpark) == "table" then
			if not course or course.key ~= z.firstSpark.key or course.phase ~= z.firstSpark.phase
				or course.glint ~= z.firstSpark.glint or #course.rings ~= (tonumber(z.firstSpark.rings) or 0) then
				setCourse(z.firstSpark, now)
			end
		elseif course then
			dropOrb(); clearGlints()
		end
		if type(z.legend) == "table" then
			local name = (ctx.legendName and ctx.legendName(z.legend.id)) or "LEGEND"
			legend = {id = z.legend.id, name = name, wraps = tonumber(z.legend.wraps) or 0, need = tonumber(z.legend.need) or 0,
				endsAt = now + (tonumber(z.legend.endsIn) or 0)}
		elseif legend and z.legend == nil then
			legend = nil
		end
	end

	function self.step(now)
		if course then
			ZoneEvents.stepCourse(course, now)
			if course.phase == "gone" or course.phase == "caught" then
				dropOrb()
			else
				local x, z, y = ZoneEvents.coursePosition(course, now)
				local bob = if ctx.reduced() then 0 else 0.25 * math.sin(now * 4)
				ensureOrb()
				orb.Position = Vector3.new(x, y + ZoneFx.OrbHover + bob, z)
				local key = course.glint .. ":" .. course.phase
				if course.phase == "rest" and restShown ~= key then
					restShown = key
					ctx.loopFx.telegraph(Vector3.new(x, y, z), 5, math.max(0.5, course.phaseEnds - now), rgb(GOLD))
					ctx.sfx.play("bloom_chime", 1.5)
				elseif course.phase ~= "rest" then
					restShown = nil
				end
				if orbLabel then
					orbLabel.Text = if course.phase == "rest" then "RING IT NOW!" else "THE FIRST SPARK"
				end
			end
		end
		if glintUntil > 0 and now >= glintUntil then clearGlints() end
		local text = ZoneFx.banner(course, legend, now)
		banner.Visible = text ~= nil
		if text then banner.Text = text end
	end

	function self.lines(events, names, legends, here)
		return ZoneFx.lines(zone, os.clock() - zoneAt, events, names, legends, here)
	end

	return self
end

return ZoneFx
