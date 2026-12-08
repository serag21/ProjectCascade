-- First-round coaching (WP-08, slice): a ghost ring around the starter pod in
-- round 1 and three hint lines, each shown at most once per session (the slice
-- keeps coaching flags in memory; Profile stays v3):
--   "Run a circle around the Sparks"   round 1 start, until the first catch
--   "Bigger ring, bigger score"        after the first catch
--   "Dash to snap a ring shut"         after the first Bunvolt escape
-- Never shown after round 3.
local Coach = {}

Coach.LINES = {
	circle = "Run a circle around the Sparks",
	bigger = "Bigger ring, bigger score",
	snap = "Dash to snap a ring shut",
}

-- Pure: may coaching still show for a profile's round count?
function Coach.allowed(rounds) return (rounds or 0) < 3 end

-- Pure state machine: event -> line id to show (or nil). shown = set of ids.
function Coach.next(shown, event, rounds)
	if not Coach.allowed(rounds) then return nil end
	local id
	if event == "roundStart" and (rounds or 0) == 0 then id = "circle"
	elseif event == "firstCatch" then id = "bigger"
	elseif event == "bunvoltEscape" then id = "snap" end
	if id and not shown[id] then shown[id] = true; return id end
	return nil
end

function Coach.new(ctx)
	local self = {shown = {}, ghost = nil, caught = false, phase = nil}
	local function show(id)
		if id then ctx.hud.hint(Coach.LINES[id], os.clock(), 7) end
	end
	local function rounds()
		local d = ctx.data()
		return d and d.profile and d.profile.rounds or 0
	end
	function self.state(data)
		if data.phase ~= self.phase then
			self.phase = data.phase
			if data.phase == "Playing" then show(Coach.next(self.shown, "roundStart", rounds())) end
		end
		-- Ghost ring: round 1 only, around the private starters while any remain.
		self.ghostWanted = rounds() == 0 and data.phase == "Playing" and (data.startersRemaining or 0) > 0 and not self.caught
		self.starterCenter = data.starterCenter
	end
	function self.loopClosed() end
	function self.loopResult(extra)
		local caught = extra.caught or {}
		if #caught > 0 and not self.caught then
			self.caught = true
			ctx.hud.clearHint()
			show(Coach.next(self.shown, "firstCatch", rounds()))
		end
		for _, id in ipairs(extra.escapedSpecies or {}) do
			if id == "bunvolt" then show(Coach.next(self.shown, "bunvoltEscape", rounds())) end
		end
	end
	function self.chain() end
	-- Guided first catch (Build 2): 16 glowing dots march around the starter pod on
	-- a 7-stud circle, with a sign over the pod. Walking the dots wraps the pod
	-- (they huddle) and closes the ring. Removed after the first catch.
	local GUIDE_R, DOTS = 7, 16
	local dots, sign = nil, nil
	local function buildGuide()
		dots = {}
		for i = 1, DOTS do
			local d = Instance.new("Part")
			d.Name = "GuideDot"; d.Shape = Enum.PartType.Ball; d.Size = Vector3.new(1.1, 1.1, 1.1)
			d.Material = Enum.Material.Neon; d.Color = Color3.fromRGB(255, 249, 231)
			d.Anchored = true; d.CanCollide, d.CanQuery, d.CanTouch = false, false, false; d.CastShadow = false
			d.Parent = ctx.fxFolder
			dots[i] = d
		end
		sign = Instance.new("BillboardGui")
		sign.Name = "GuideSign"; sign.Size = UDim2.fromOffset(220, 46); sign.AlwaysOnTop = true; sign.LightInfluence = 0
		sign.StudsOffsetWorldSpace = Vector3.new(0, 6, 0); sign.Adornee = dots[1]
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1); text.BackgroundColor3 = Color3.fromRGB(27, 36, 64); text.BackgroundTransparency = 0.2
		text.TextColor3 = Color3.fromRGB(255, 236, 96); text.Font = Enum.Font.BuilderSansExtraBold; text.TextSize = 20
		text.Text = "WALK AROUND US!"; text.Parent = sign
		local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 12); corner.Parent = text
		sign.Parent = ctx.fxFolder
	end
	local function hideGuide()
		if not dots then return end
		for _, d in ipairs(dots) do d.Transparency = 1 end
		sign.Enabled = false
	end
	function self.frame(now, _root)
		if self.ghostWanted and self.starterCenter then
			if not dots then buildGuide() end
			local c = self.starterCenter
			local origin = ctx.origin()
			local march = (now * 0.35) % 1
			for i, d in ipairs(dots) do
				local a = ((i - 1) / DOTS + march / DOTS) * math.pi * 2
				local x, z = c.x + math.cos(a) * GUIDE_R, c.z + math.sin(a) * GUIDE_R
				d.CFrame = CFrame.new(origin + Vector3.new(x, ctx.groundY(x, z) + 0.7, z))
				d.Transparency = if (i + math.floor(now * 6)) % 4 == 0 then 0.1 else 0.6 -- a chasing sparkle shows the direction
			end
			sign.Enabled = true
			-- Billboard anchored over the pod centre via the first dot's offset.
			sign.Adornee = dots[1]
			sign.StudsOffsetWorldSpace = Vector3.new(c.x - (dots[1].Position.X - origin.X), 6, c.z - (dots[1].Position.Z - origin.Z))
		else
			hideGuide()
		end
	end
	return self
end

return Coach
