-- Hype release (H1): draws every player's pen in the Pen Plaza from the replicated
-- attributes PenService publishes (SparkPlot, SparkPen). Cosmetic only. Up to 12
-- Sparks per pen on a 4 x 3 grid, best first.
--
-- Pen life (immersion idea 4): the Sparks wander around their spot, nap, play chase
-- with their row neighbour and celebrate with a hop wave toward their owner when the
-- owner walks up to the pen or banks (the pen changes). The choices are pure
-- (Personality.penChoice / penPose, tests/SparkPersonality.spec.luau); this module only
-- pivots models: ~15 Hz, within 90 studs of the camera, one PivotTo per model, and
-- nothing at all in reduced motion (the Sparks stand still on their spots).
local PenView = {}
local Personality = if script then require(script.Parent:WaitForChild("Personality")) else require("./Personality")
local Sfx = if script then require(script.Parent:WaitForChild("Sfx")) else require("./Sfx")

-- Pure: grid offsets (arena-relative) for slot i (1..12) inside a plot of `size`.
function PenView.slotOffset(i, size)
	local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
	local step = size / 4.6
	return (col - 1.5) * step, (row - 1) * step * 1.05
end

-- Pure: who slot i plays with: +1 = the next slot (+X), -1 = the previous one, 0 =
-- nobody (an odd one out at the end of a short pen). Columns pair up 1-2 and 3-4.
function PenView.partnerSide(i, count)
	local col = (i - 1) % 4
	local partner = if col % 2 == 0 then i + 1 else i - 1
	if partner < 1 or partner > count then return 0 end
	return if col % 2 == 0 then 1 else -1
end

-- Pure: parse the SparkPen attribute into entries (bounded).
function PenView.parse(text, decode)
	local out = {}
	if type(text) ~= "string" or #text > 2000 then return out end
	for entry in string.gmatch(text, "[^,]+") do
		local item = decode(entry)
		if item then table.insert(out, item) end
		if #out >= 12 then break end
	end
	return out
end

-- ctx: {plaza = Design meadow.penPlaza, origin = Vector3, ground(x, z) -> y,
--   build(item) -> Model, folder = Instance, decode = Traits.decode, reducedMotion() -> bool,
--   camera() -> Camera, chirp(cue, distance, speed)? (default Sfx.shared.chirp),
--   players? and env? (offline test doubles for the Players service and Vector3/CFrame)}
function PenView.new(ctx)
	local api = ctx.env or {Vector3 = Vector3, CFrame = CFrame}
	local Players = ctx.players or game:GetService("Players")
	local newVector3, newCFrame, angles = api.Vector3.new, api.CFrame.new, api.CFrame.Angles
	local K = Personality.pen
	local self = {}
	local pens = {} -- [player] = {plot, text, models = {}, recs = {}, celebrateAt, ownerNear, cx, cz}
	local conns = {}
	local pose = {}
	local acc, lastNow, wasReduced = 0, 0, false
	local chirpFn = ctx.chirp or function(cue, distance, speed)
		local shared = Sfx.shared
		if shared and shared.chirp then shared.chirp(cue, distance, speed) end
	end

	local function clear(pen)
		for _, m in ipairs(pen.models) do m:Destroy() end
		pen.models = {}
		pen.recs = {}
	end

	local function draw(player)
		local pen = pens[player]
		if not pen then return end
		local plot = player:GetAttribute("SparkPlot")
		local text = player:GetAttribute("SparkPen")
		if plot == pen.plot and text == pen.text then return end
		-- A new line-up for the same plot that is no smaller (a bank adds or upgrades;
		-- a sale shrinks it): the Sparks celebrate.
		local changed = pen.drawn and plot == pen.plot and text ~= pen.text
		local before = #pen.recs
		pen.plot, pen.text = plot, text
		clear(pen)
		local p = type(plot) == "number" and ctx.plaza.plots[plot]
		if not p then pen.cx = nil; return end
		pen.drawn = true
		pen.cx, pen.cz = ctx.origin.X + p.x, ctx.origin.Z + p.z
		local items = PenView.parse(text, ctx.decode)
		local step = ctx.plaza.size / 4.6
		for i, item in ipairs(items) do
			local ox, oz = PenView.slotOffset(i, ctx.plaza.size)
			local x, z = p.x + ox, p.z + oz
			local model = ctx.build(item)
			if model then
				local base = ctx.origin + newVector3(x, ctx.ground(x, z) + 0.6, z)
				model:PivotTo(newCFrame(base.X, base.Y, base.Z) * angles(0, math.pi, 0)) -- face the field
				model:SetAttribute("PenBase", base)
				model:SetAttribute("PenPhase", i * 0.7)
				model.Parent = ctx.folder
				table.insert(pen.models, model)
				local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
				-- A play pair shares a key: (plot, row, column pair).
				local pairKey = plot * 37.1 + row * 5.3 + math.floor(col / 2) * 1.7
				table.insert(pen.recs, {model = model, x = base.X, y = base.Y, z = base.Z, seed = plot * 13.7 + i * 2.9,
					pairKey = pairKey, side = PenView.partnerSide(i, #items), wave = col * 0.12 + row * 0.08,
					step = step, species = item.species})
			end
		end
		if changed and #pen.recs > 0 and #pen.recs >= before then pen.celebrateAt = lastNow; pen.chirped = false end
	end

	local function track(player)
		if pens[player] then return end
		pens[player] = {models = {}, recs = {}, celebrateAt = -math.huge, ownerNear = false, chirped = true}
		table.insert(conns, player:GetAttributeChangedSignal("SparkPen"):Connect(function() draw(player) end))
		table.insert(conns, player:GetAttributeChangedSignal("SparkPlot"):Connect(function() draw(player) end))
		draw(player)
	end

	for _, player in ipairs(Players:GetPlayers()) do track(player) end
	table.insert(conns, Players.PlayerAdded:Connect(track))
	table.insert(conns, Players.PlayerRemoving:Connect(function(player)
		local pen = pens[player]
		if pen then clear(pen); pens[player] = nil end
	end))

	local function ownerPosition(player)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return root and root.Position
	end
	local function park(rec)
		rec.model:PivotTo(newCFrame(rec.x, rec.y, rec.z) * angles(0, math.pi, 0))
	end

	-- Pen life at ~15 Hz (one PivotTo per model; anchored welded roots).
	function self.step(dt, now)
		lastNow = now
		acc += dt
		if acc < 1 / 15 then return end
		acc = 0
		if ctx.reducedMotion() then
			-- Reduced motion: every Spark back on its spot once, then nothing moves.
			if not wasReduced then
				for _, pen in pairs(pens) do
					for _, rec in ipairs(pen.recs) do park(rec) end
				end
			end
			wasReduced = true
			return
		end
		wasReduced = false
		local cam = ctx.camera()
		local camPos = cam and cam.CFrame.Position
		for player, pen in pairs(pens) do
			if pen.cx ~= nil and #pen.recs > 0 then
				-- The owner walking up to their pen starts a celebration (with a cooldown).
				local at = ownerPosition(player)
				local near = false
				if at ~= nil then
					local dx, dz = at.X - pen.cx, at.Z - pen.cz
					near = dx * dx + dz * dz < K.ownerRadius * K.ownerRadius
				end
				if near and not pen.ownerNear and now - pen.celebrateAt > K.ownerCooldown then
					pen.celebrateAt, pen.chirped = now, false
				end
				pen.ownerNear = near
				local since = now - pen.celebrateAt
				local celebrating = since >= 0 and since < K.celebrateSeconds + K.celebrateBlend
				if celebrating and not pen.chirped and camPos then
					-- One happy chirp from the pen's best Spark, if the camera is close.
					pen.chirped = true
					local best = pen.recs[1]
					local persona = Personality.profile(best.species)
					local dx, dy, dz = best.x - camPos.X, best.y - camPos.Y, best.z - camPos.Z
					if persona.chirpCue then
						chirpFn(persona.chirpCue, math.sqrt(dx * dx + dy * dy + dz * dz), persona.chirpSpeed * 1.2)
					end
				end
				for _, rec in ipairs(pen.recs) do
					local dx, dy, dz = 0, 0, 0
					if camPos then dx, dy, dz = rec.x - camPos.X, rec.y - camPos.Y, rec.z - camPos.Z end
					if dx * dx + dy * dy + dz * dz < 90 * 90 then
						local ownerYaw = 0
						if celebrating and at ~= nil then ownerYaw = Personality.faceYaw(at.X - rec.x, at.Z - rec.z) end
						Personality.penPose(rec.seed, rec.pairKey, rec.side, rec.wave, now, rec.step,
							if celebrating then since else nil, if at ~= nil then ownerYaw else math.pi, pose)
						rec.model:PivotTo(newCFrame(rec.x + pose.dx, rec.y + pose.lift, rec.z + pose.dz)
							* angles(0, pose.yaw, 0) * angles(pose.pitch, 0, pose.roll))
					end
				end
			end
		end
	end

	-- Celebrate now (e.g. the Bank feedback for this player); same as an owner approach.
	function self.celebrate(player, now)
		local pen = pens[player]
		if pen and #pen.recs > 0 then
			pen.celebrateAt = if type(now) == "number" and now == now then now else lastNow
			pen.chirped = false
		end
	end

	function self.count()
		local n = 0
		for _, pen in pairs(pens) do n += #pen.models end
		return n
	end

	-- Diagnostics for tests (allocates; not per frame).
	function self.debug(player)
		local pen = pens[player]
		return pen and {celebrateAt = pen.celebrateAt, ownerNear = pen.ownerNear, recs = #pen.recs}
	end

	function self.destroy()
		for _, c in ipairs(conns) do c:Disconnect() end
		for _, pen in pairs(pens) do clear(pen) end
		pens = {}
	end
	return self
end

return PenView
