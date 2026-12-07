-- The ribbon (WP-03). Always on during a round, at foot level: a local Loop
-- ribbon fed every frame from the character root (ground level g from
-- GroundMap), drawn as ONE Trail on a ground-following host part, so jumps and
-- bounce caps never lift it. Closure is Loop.tryClose with the LIVE head every
-- frame. On closure the client starts the cinch (callback), sends the claim
-- (Loop.encode polygon, kind, viewClock) and waits up to resultTimeout for the
-- server result; no result = a harmless slip. The client never sends scores,
-- techniques, creature ids or ground levels.
local Ribbon = {}
local Perf = if script then require(game:GetService("ReplicatedStorage"):WaitForChild("Spark"):WaitForChild("Perf")) else nil

Ribbon.RGB = {255, 236, 96}
Ribbon.PREVIEW_FACTOR = 2 -- snap preview appears inside twice the snap radius

-- Pure bookkeeping (testable): pending claims, rate limit, slip timeout.
function Ribbon.newClaims(T, ratePerSecond)
	return {pending = {}, sent = {}, rate = ratePerSecond or 3, timeout = T.resultTimeout or 0.8, serial = 0}
end

-- -> claim id, or nil when the claim rate (per rolling second) is exceeded.
function Ribbon.openClaim(c, now, poly, kind)
	local recent = 0
	for i = #c.sent, 1, -1 do
		if now - c.sent[i] < 1 then recent += 1 else table.remove(c.sent, i) end
	end
	if recent >= c.rate then return nil end
	c.serial += 1
	table.insert(c.sent, now)
	c.pending[c.serial] = {id = c.serial, at = now, poly = poly, kind = kind}
	return c.serial
end

-- Result for the oldest pending claim (the server answers in order).
function Ribbon.resolveClaim(c, id)
	local claim
	if id and c.pending[id] then
		claim = c.pending[id]
	else
		for _, p in pairs(c.pending) do if claim == nil or p.id < claim.id then claim = p end end
	end
	if claim then c.pending[claim.id] = nil end
	return claim
end

-- Claims older than the timeout slip (no catch, no penalty). -> list of slipped claims.
function Ribbon.expireClaims(c, now)
	local slipped = {}
	for id, p in pairs(c.pending) do
		if now - p.at >= c.timeout then table.insert(slipped, p); c.pending[id] = nil end
	end
	table.sort(slipped, function(a, b) return a.id < b.id end)
	return slipped
end

---------------------------------------------------------------- Roblox side
-- The ribbon is drawn from the SAME samples the loop logic uses (what you see is
-- exactly what can close): a pool of Beams between attachments on one anchored
-- host. Heights come from a real downward raycast at each sample (Terrain and
-- arena geometry; GroundMap as the fallback), lifted 0.6 studs so grass and
-- decor never hide it. A bright camera-facing core + a wide soft glow; the
-- tail fades with age; colour follows the chain tier (set via self.setTier).
--
-- Pure: age-based segment transparency (0 = opaque head .. tail end).
function Ribbon.segmentAlpha(age, lifetime)
	local k = math.clamp(age / math.max(0.01, lifetime), 0, 1)
	return math.floor((0.05 + 0.75 * k * k) * 20 + 0.5) / 20 -- quantised so Beams update rarely
end

Ribbon.TIERS = {
	{255, 236, 96},   -- x1 gold
	{110, 236, 255},  -- x2 cyan
	{255, 120, 210},  -- x3 pink
	{170, 255, 120},  -- x4 (fever: cycles hue in the renderer)
}

-- ctx: {player, Loop, T (Loop tuning), GroundMap, groundMap() -> map, origin() -> Vector3,
--       active() -> bool, viewClock() -> number, send(payload), onClose(poly, kind, claimId),
--       onSlip(claim), onPreview(near: boolean), onPreviewPolygon(poly?), fxFolder, camera (SparkCamera),
--       reduced() -> bool}
function Ribbon.new(ctx)
	local RunService = game:GetService("RunService")
	local Players = game:GetService("Players")
	local Loop, T = ctx.Loop, ctx.T
	local self = {ribbon = Loop.new(), claims = Ribbon.newClaims(T, ctx.rate), closures = 0, tier = 1}
	local folder = ctx.fxFolder
	local POOL = 72
	local function tierColor()
		if self.tier >= 4 then return Color3.fromHSV((os.clock() * 0.35) % 1, 0.55, 1) end
		-- Lasso style (pass cosmetic) only replaces the base tier, so chain tiers
		-- 2-3 and FEVER keep their gameplay meaning. VIP pastel cycles slowly
		-- and softer than FEVER's rainbow.
		if self.tier <= 1 and self.style == "gold" then return Color3.fromRGB(255, 212, 70) end
		if self.tier <= 1 and self.style == "rainbow" then return Color3.fromHSV((os.clock() * 0.08) % 1, 0.32, 1) end
		local c = Ribbon.TIERS[math.clamp(self.tier, 1, 4)]
		return Color3.fromRGB(c[1], c[2], c[3])
	end

	local host = Instance.new("Part")
	host.Name = "RibbonHost"
	host.Size = Vector3.new(0.2, 0.2, 0.2)
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide, host.CanQuery, host.CanTouch = false, false, false
	host.CastShadow = false
	host.CFrame = CFrame.new()
	host.Parent = folder
	local points, cores, glows = {}, {}, {}
	for i = 1, POOL do
		local a = Instance.new("Attachment"); a.Name = "P" .. i; a.Parent = host
		points[i] = a
	end
	local coreWidth = ctx.width or 1.2
	for i = 1, POOL - 1 do
		local core = Instance.new("Beam")
		core.Name = "Core"; core.Attachment0, core.Attachment1 = points[i], points[i + 1]
		core.FaceCamera = true; core.Segments = 1; core.LightEmission = 1; core.LightInfluence = 0
		core.Width0, core.Width1 = coreWidth, coreWidth
		core.Enabled = false; core.Parent = host
		cores[i] = core
		local glow = Instance.new("Beam")
		glow.Name = "Glow"; glow.Attachment0, glow.Attachment1 = points[i], points[i + 1]
		glow.FaceCamera = true; glow.Segments = 1; glow.LightEmission = 1; glow.LightInfluence = 0
		glow.Width0, glow.Width1 = coreWidth * 2.6, coreWidth * 2.6
		glow.Enabled = false; glow.Parent = host
		glows[i] = glow
	end
	local alphaCache = {}

	-- Snap preview: a marker ring at the snap point, a dashed Beam to it, and the
	-- outline of the ring that would close (the would-be catch region).
	local marker = Instance.new("Part")
	marker.Name = "SnapMarker"
	marker.Shape = Enum.PartType.Cylinder
	marker.Size = Vector3.new(0.15, 3.2, 3.2)
	marker.Material = Enum.Material.Neon
	marker.Transparency = 1
	marker.Anchored = true
	marker.CanCollide, marker.CanQuery, marker.CanTouch = false, false, false
	marker.CastShadow = false
	marker.Parent = folder
	local markerAttachment = Instance.new("Attachment"); markerAttachment.Parent = marker
	local headAttachment = Instance.new("Attachment"); headAttachment.Parent = host
	local preview = Instance.new("Beam")
	preview.Name = "SnapPreview"
	preview.Attachment0, preview.Attachment1 = headAttachment, markerAttachment
	preview.Width0, preview.Width1 = 0.45, 0.45
	preview.FaceCamera = true
	preview.LightEmission = 1
	preview.Segments = 2
	preview.Transparency = NumberSequence.new(0.15)
	if ctx.previewTexture and ctx.previewTexture ~= "" then
		preview.Texture = ctx.previewTexture; preview.TextureLength = 3; preview.TextureSpeed = 3
	end
	preview.Enabled = false
	preview.Parent = host
	local previewing = false

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	rayParams.IgnoreWater = false
	local rayTargets = nil
	local function refreshTargets()
		local list = {}
		local terrain = workspace:FindFirstChildOfClass("Terrain")
		if terrain then table.insert(list, terrain) end
		local world = workspace:FindFirstChild("SparkWorld")
		if world then table.insert(list, world) end
		rayParams.FilterDescendantsInstances = list
		rayTargets = list
	end
	-- Real ground height (world Y) under arena-relative x, z near a reference height.
	local function groundY(origin, x, z, nearY, fallback)
		if not rayTargets or #rayTargets < 2 then refreshTargets() end
		local start = origin + Vector3.new(x, nearY + 3, z)
		local hit = workspace:Raycast(start, Vector3.new(0, -40, 0), rayParams)
		if hit then return hit.Position.Y end
		return origin.Y + fallback
	end
	Ribbon.groundY = groundY

	local wasActive = false
	local function hideAll()
		for i = 1, POOL - 1 do cores[i].Enabled = false; glows[i].Enabled = false end
		table.clear(alphaCache)
	end
	function self.reset()
		self.ribbon = Loop.new()
		hideAll()
	end
	-- Ribbon cut (server feedback): the ribbon behind the cut is lost; it regrows
	-- from the feet at once.
	function self.cut() self.reset() end
	function self.length()
		local r = self.ribbon
		return if #r > 1 then r[#r].d - r[1].d else 0
	end
	function self.result(id) return Ribbon.resolveClaim(self.claims, id) end
	function self.retune(newT) T = newT end
	function self.setTier(tier) self.tier = tier end
	function self.setStyle(style) self.style = if style == "gold" or style == "rainbow" then style else nil end

	-- Draw: samples oldest -> newest, then the live head.
	local function draw(now, headWorld)
		local r = self.ribbon
		local n = #r
		local count = math.min(n, POOL - 1)
		local first = n - count + 1
		local color = ColorSequence.new(tierColor())
		local glowColor = color
		local k = 0
		for i = first, n do
			k += 1
			local p = r[i]
			points[k].WorldPosition = p.world
		end
		k += 1
		points[k].WorldPosition = headWorld
		local reduced = ctx.reduced and ctx.reduced()
		for s = 1, POOL - 1 do
			local on = s < k
			local core, glow = cores[s], glows[s]
			if on then
				local p = r[first + s - 1]
				local alpha = Ribbon.segmentAlpha(now - p.t, T.lifetime)
				if alphaCache[s] ~= alpha then
					alphaCache[s] = alpha
					core.Transparency = NumberSequence.new(alpha)
					glow.Transparency = NumberSequence.new(math.min(1, 0.55 + alpha * 0.6))
				end
				core.Color = color
				glow.Color = glowColor
				if not core.Enabled then core.Enabled = true end
				if glow.Enabled == reduced then glow.Enabled = not reduced end
			elseif core.Enabled then
				core.Enabled = false; glow.Enabled = false
			end
		end
	end

	RunService.RenderStepped:Connect(function()
		Perf.begin("Ribbon")
		local now = os.clock()
		for _, claim in ipairs(Ribbon.expireClaims(self.claims, now)) do
			if ctx.onSlip then ctx.onSlip(claim) end
		end
		local character = ctx.player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local active = root ~= nil and ctx.active()
		if not active then
			if wasActive then
				self.reset(); preview.Enabled = false; marker.Transparency = 1
				if ctx.onPreviewPolygon then ctx.onPreviewPolygon(nil) end
			end
			wasActive = false
			Perf.finish("Ribbon")
			return
		end
		local origin = ctx.origin()
		local rel = root.Position - origin
		local map = ctx.groundMap()
		local g = ctx.GroundMap.height(map, rel.X, rel.Z, rel.Y - 2.5)
		if not wasActive then
			wasActive = true
			self.reset()
			refreshTargets()
		end
		-- Head height: the real ground under the feet (bounces never lift the ribbon).
		local headY = groundY(origin, rel.X, rel.Z, rel.Y - 2.5, g) + 0.6
		local headWorld = Vector3.new(origin.X + rel.X, headY, origin.Z + rel.Z)
		if Loop.push(self.ribbon, rel.X, rel.Z, now, T, g) then
			self.ribbon[#self.ribbon].world = headWorld
		end
		if ctx.camera then ctx.camera.ribbonLength = self.length() end
		local head = {x = rel.X, z = rel.Z, t = now, g = g}
		local poly, kind = Loop.tryClose(self.ribbon, T, head)
		if poly then
			self.closures += 1
			local claimId = Ribbon.openClaim(self.claims, now, poly, kind)
			if claimId then
				ctx.send({poly = Loop.encode(poly), kind = kind, viewClock = ctx.viewClock()})
			end
			if ctx.onClose then ctx.onClose(poly, kind, claimId) end
			-- The ribbon restarts from the feet at once, so loops chain without a gap.
			self.reset()
			if Loop.push(self.ribbon, rel.X, rel.Z, now, T, g) then self.ribbon[#self.ribbon].world = headWorld end
			preview.Enabled = false; marker.Transparency = 1; previewing = false
			if ctx.onPreviewPolygon then ctx.onPreviewPolygon(nil) end
			Perf.finish("Ribbon")
			return
		end
		draw(now, headWorld)
		headAttachment.WorldPosition = headWorld
		-- Snap preview inside twice the snap radius: marker, dashed line, and the
		-- would-be ring (its Sparks light up via onPreviewPolygon).
		local ppoly, sx, sz = Loop.previewClose(self.ribbon, T, head, T.snapRadius * Ribbon.PREVIEW_FACTOR)
		if ppoly then
			local color = tierColor()
			marker.Color = color
			marker.CFrame = CFrame.new(origin + Vector3.new(sx, groundY(origin, sx, sz, rel.Y - 2.5, g) - origin.Y + 0.35, sz))
				* CFrame.Angles(0, 0, math.pi / 2)
			marker.Transparency = 0.15 + 0.2 * math.sin(now * 12) ^ 2
			preview.Color = ColorSequence.new(color)
			preview.Enabled = true
			if ctx.onPreviewPolygon then ctx.onPreviewPolygon(ppoly) end
			if not previewing then
				previewing = true
				if ctx.onPreview then ctx.onPreview(true) end
			end
		elseif previewing then
			previewing = false
			preview.Enabled = false; marker.Transparency = 1
			if ctx.onPreviewPolygon then ctx.onPreviewPolygon(nil) end
			if ctx.onPreview then ctx.onPreview(false) end
		end
		Perf.finish("Ribbon")
	end)

	-- Other players' ribbons: display-only Trails at 50 %, lifted above the grass.
	local others = {}
	local function decorate(other)
		if other == ctx.player then return end
		local function attach(character)
			local root = character:WaitForChild("HumanoidRootPart", 10)
			if not root then return end
			local b0 = Instance.new("Attachment"); b0.Name = "SparkRibbonL"; b0.Position = Vector3.new(0, -2.2, 0); b0.Parent = root
			local b1 = Instance.new("Attachment"); b1.Name = "SparkRibbonR"; b1.Position = Vector3.new(0, -1.6, 0); b1.Parent = root
			local t = Instance.new("Trail")
			t.Name = "SparkRibbonOther"; t.Attachment0, t.Attachment1 = b0, b1
			t.FaceCamera = true; t.Lifetime = T.lifetime; t.MaxLength = T.maxLength
			t.Color = ColorSequence.new(Color3.fromRGB(150, 220, 255)); t.LightEmission = 0.8
			t.Transparency = NumberSequence.new(0.45, 0.9)
			t.Parent = root
			others[other] = t
		end
		other.CharacterAdded:Connect(attach)
		if other.Character then task.spawn(attach, other.Character) end
	end
	for _, other in ipairs(Players:GetPlayers()) do decorate(other) end
	Players.PlayerAdded:Connect(decorate)
	Players.PlayerRemoving:Connect(function(other) others[other] = nil end)
	return self
end

return Ribbon
