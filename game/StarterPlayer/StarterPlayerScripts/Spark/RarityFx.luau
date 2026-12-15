-- RarityFx (creature desirability C3): rarity you can SEE from across the arena.
-- Collection.TIERS says what each rarity gets; this module turns it into parts:
--   aura   a pulsing neon disc under the Spark (Epic+)
--   halo   a ring of light beads above the head that turns (Legendary+)
--   wings  two translucent light wings that beat slowly (Legendary+)
--   orbs   motes orbiting the body (Mythic+)
--   beacon a light pillar into the sky so a wild Legendary+ is findable (wild only)
--   void   Secret only: an inky body with neon edges and a white outline
-- plus sparkle particles, a glow light and neon accents from Rare up.
--
-- Two levels: "full" (wild Sparks: anchored parts animated by step() after the
-- CreatureView PivotTo) and "lite" (pens, parades, Buddies: the same parts
-- welded still to the root, no per-frame cost, no beacon). Reduced motion keeps
-- everything but slows and shrinks the movement.
--
-- RarityFx.layout is pure (offline spec); everything else needs Roblox.
local RarityFx = {}

local Shared = if script then game:GetService("ReplicatedStorage"):WaitForChild("Spark") else nil
local Collection = if Shared then require(Shared:WaitForChild("Collection")) else require("../../../ReplicatedStorage/Spark/Collection")
local Traits = if Shared then require(Shared:WaitForChild("Traits")) else require("../../../ReplicatedStorage/Spark/Traits")

local voidBody = {34, 22, 58} -- Secret: inky body
local voidEdge = {120, 255, 246} -- Secret: neon edges

-- Wing size multiplier: tier.wings 1 = Legendary, 2 = Mythic/Secret (bigger, not huge).
function RarityFx.wingScale(tier) return 1 + 0.35 * ((tier.wings or 1) - 1) end

-- Number of animated parts a tier creates (matches the spec's budget count).
function RarityFx.partCount(tier, lite)
	return (if tier.aura then 1 else 0) + (tier.halo or 0) + (if tier.wings then 2 else 0) + (tier.orbs or 0)
end

-- Pure: offsets for every animated part at time t, relative to the creature
-- root, as {x, y, z, rx, ry, rz, scale}. Order: aura, halo beads, wing L, wing R,
-- orbs. The root sits at the Spark's feet (model parts span y = 0..h), h = body
-- height, w = body width (studs). posing = show-off pose. design (optional) = the
-- Claude Design dimensions from SparkArt.plan().fx (aura diameter, halo y/radius,
-- wing x/y/z, orb y/radius) at the model's scale; motion stays the same.
function RarityFx.layout(tier, t, h, w, reduced, posing, out, design)
	out = out or {}
	local n = 0
	local speed = if reduced then 0.35 else 1
	local pose = if posing then 1 else 0
	local function put(x, y, z, rx, ry, rz, s)
		n += 1
		local o = out[n] or {}
		o[1], o[2], o[3], o[4], o[5], o[6], o[7] = x, y, z, rx, ry, rz, s
		out[n] = o
	end
	if tier.aura then
		local pulse = 1 + (if reduced then 0 else 0.08 * math.sin(t * 3)) + 0.35 * pose
		-- Stays on the ground under a hovering Spark, so the gap shows it flies.
		put(0, 0.05 - (tier.hover or 0), 0, 0, 0, math.pi / 2, pulse)
	end
	local beads = tier.halo or 0
	local dh, dw, dorb = design and design.halo, design and design.wing, design and design.orb
	if beads > 0 then
		local radius = (if dh then dh.r else w * 0.42) + w * 0.15 * pose
		local turn = t * (0.9 + 2.2 * pose) * speed
		local y = (if dh then dh.y else h + 0.55) + 0.25 * pose + (if reduced then 0 else 0.08 * math.sin(t * 2))
		for i = 1, beads do
			local a = turn + (i - 1) / beads * math.pi * 2
			put(math.cos(a) * radius, y, math.sin(a) * radius, 0, 0, 0, 1)
		end
	end
	if tier.wings then
		-- Wings lie in the side plane (seen from front and back), lift up and
		-- out by `spread` and beat back and forth around the vertical axis.
		local size = RarityFx.wingScale(tier)
		local beat = (if reduced then 0.08 else 0.35) * math.sin(t * (2.4 + 3 * pose) * speed)
		local spread = 0.3 + 0.35 * pose
		local y = if dw then dw.y else h * 0.62
		local side = if dw then dw.x else w * (0.45 + 0.2 * size)
		local back = if dw then dw.z else w * 0.12
		-- Negative z-rotation lifts the left wing's outer tip; positive lifts the right.
		put(-side, y, back, 0, -beat, -spread, size)
		put(side, y, back, 0, beat, spread, size)
	end
	local orbs = tier.orbs or 0
	if orbs > 0 then
		local radius = (if dorb then dorb.r else w * 0.85) + w * 0.3 * pose
		local turn = -t * (1.6 + 2 * pose) * speed
		local orbY = if dorb then dorb.y else h * 0.5
		for i = 1, orbs do
			local a = turn + (i - 1) / orbs * math.pi * 2
			local bob = if reduced then 0 else math.sin(t * 2.2 + i * 1.3) * h * 0.18
			put(math.cos(a) * radius, orbY + bob, math.sin(a) * radius, 0, 0, 0, 1)
		end
	end
	for i = n + 1, #out do out[i] = nil end
	return out, n
end

-------------------------------------------------------------------- Roblox
local registry = setmetatable({}, {__mode = "k"}) -- Model -> fx state

local function rgb(c) return Color3.fromRGB(c[1], c[2], c[3]) end
local function light(c, k) return {c[1] + (255 - c[1]) * k, c[2] + (255 - c[2]) * k, c[3] + (255 - c[3]) * k} end

local function fxPart(name, shape, size, color, transparency)
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.Neon
	p.Transparency = transparency
	p.CanCollide, p.CanTouch, p.CanQuery = false, false, false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	return p
end

-- Decorate a CreatureKit model. opts = {r, lite=bool, reduced=bool, beacon=bool, design?, h?, w?}
-- (design/h/w from SparkArt.plan: the Claude Design effect dimensions and body size).
-- Returns the fx state (also kept for RarityFx.of(model)) or nil for Common.
function RarityFx.attach(model, opts)
	local r = math.clamp(math.floor(tonumber(opts.r) or 1), 1, #Traits.RARITIES)
	local tier = Collection.tier(r)
	local root = model.PrimaryPart
	if r <= 1 or not root then return nil end
	local design = opts.design
	local size = if opts.h and opts.w then Vector3.new(opts.w, opts.h, opts.w) else model:GetExtentsSize()
	-- Width for effect sizing is capped by height: antennae and star points would
	-- otherwise blow the wings and rings up on wide species (Antlume, Starwhirl).
	local h = math.max(0.8, size.Y)
	local w = math.clamp(math.max(size.X, size.Z), 0.8, h * 1.2)
	local color = Traits.RARITIES[r].color
	if tier.void then color = voidEdge end
	local bright = rgb(light(color, 0.35))
	-- Body treatment: neon accents from Epic, the Secret's void palette. Claude Design
	-- models already carry their rarity materials and void look in the art data.
	for _, part in ipairs(if model:GetAttribute("DesignArt") then {} else model:GetChildren()) do
		if part:IsA("BasePart") and part ~= root and part.Name ~= "Pupil" then
			local accent = part:GetAttribute("Accent") == true
			if tier.void then
				if accent then part.Color = rgb(voidEdge); part.Material = Enum.Material.Neon
				elseif part:GetAttribute("BodyColor") then part.Color = rgb(voidBody) end
			elseif accent and (tier.glow or 0) >= 0.6 then
				part.Material = Enum.Material.Neon
			end
		end
	end
	if tier.void then
		local hl = Instance.new("Highlight")
		hl.Name = "VoidEdge"; hl.FillTransparency = 1
		hl.OutlineColor = Color3.fromRGB(240, 255, 255); hl.OutlineTransparency = 0.1
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.Parent = model
	end
	-- Sparkles (half rate in pens/parades so a full pen stays calm).
	if (tier.sparkles or 0) > 0 then
		local e = Instance.new("ParticleEmitter")
		e.Name = "RaritySparkle"
		e.Rate = tier.sparkles * (if opts.lite then 0.5 else 1)
		e.Lifetime = NumberRange.new(0.6, 1.2)
		e.Speed = NumberRange.new(0.6, 1.8)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Size = NumberSequence.new({NumberSequenceKeypoint.new(0, 0.28), NumberSequenceKeypoint.new(1, 0)})
		e.Color = ColorSequence.new(bright)
		e.LightEmission = 1
		e.Transparency = NumberSequence.new(0.1, 0.8)
		e.Parent = root
	end
	local folder = Instance.new("Folder")
	folder.Name = "RarityFx"
	folder.Parent = model
	local parts = {}
	local anchored = not opts.lite
	local function add(p)
		p.Anchored = true -- lite parts are welded after placement (below)
		p.CFrame = root.CFrame
		p.Parent = folder
		table.insert(parts, p)
	end
	local auraD = if design and design.aura then design.aura else w * 1.5
	if tier.aura then
		add(fxPart("Aura", Enum.PartType.Cylinder, Vector3.new(0.08, auraD, auraD), rgb(color), 0.6))
	end
	local beadD = if design and design.halo then design.halo.d else math.clamp(w * 0.11, 0.18, 0.4)
	for i = 1, tier.halo or 0 do
		add(fxPart("Halo" .. i, Enum.PartType.Ball, Vector3.one * beadD, bright, 0.05))
	end
	if tier.wings then
		local dw = design and design.wing
		for _, side in ipairs({"L", "R"}) do
			local s = RarityFx.wingScale(tier)
			local wingSize = if dw then Vector3.new(dw.w, dw.h, 0.06) else Vector3.new(w * 0.4 * s, h * 0.4 * s, 0.06)
			local wing = fxPart("Wing" .. side, Enum.PartType.Block, wingSize, bright, if dw then dw.t else 0.4)
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = wing
			add(wing)
		end
	end
	local orbD = if design and design.orb then design.orb.d else math.clamp(w * 0.16, 0.25, 0.5)
	for i = 1, tier.orbs or 0 do
		add(fxPart("Orb" .. i, Enum.PartType.Ball, Vector3.one * orbD, bright, 0))
	end
	-- Beacon: a soft light pillar so players can find a wild Legendary+.
	if tier.beacon and opts.beacon ~= false and not opts.lite then
		local a0 = Instance.new("Attachment"); a0.Name = "BeaconBase"; a0.Position = Vector3.new(0, h, 0); a0.Parent = root
		local a1 = Instance.new("Attachment"); a1.Name = "BeaconTop"; a1.Position = Vector3.new(0, 70, 0); a1.Parent = root
		local beam = Instance.new("Beam")
		beam.Name = "RarityBeacon"
		beam.Attachment0, beam.Attachment1 = a0, a1
		beam.Width0, beam.Width1 = math.max(1, w * 0.8), 0.3
		beam.Color = ColorSequence.new(bright)
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.FaceCamera = true
		beam.Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1)})
		beam.Segments = 2
		beam.Parent = root
	end
	if (tier.glow or 0) > 0 and not root:FindFirstChild("RarityGlow") then
		local pl = Instance.new("PointLight")
		pl.Name = "RarityGlow"; pl.Range = 5 + r; pl.Brightness = tier.glow * 1.4; pl.Color = rgb(color)
		pl.Parent = root
	end
	model:SetAttribute("Hover", tier.hover or 0)
	model:SetAttribute("Flourish", tier.flourish)
	local state = {model = model, root = root, tier = tier, parts = parts, h = h, w = w, lite = opts.lite == true,
		layout = {}, cframes = {}, design = design, auraD = auraD}
	registry[model] = state
	-- Lite: place once, then weld still to the root (moves with PivotTo, no step).
	if not anchored then
		local list = RarityFx.layout(tier, 0, h, w, true, false, nil, design)
		for i, p in ipairs(parts) do
			local o = list[i]
			if o then p.CFrame = root.CFrame * CFrame.new(o[1], o[2], o[3]) * CFrame.Angles(o[4], o[5], o[6]) end
			local weld = Instance.new("WeldConstraint")
			weld.Part0, weld.Part1 = root, p
			weld.Parent = p
			p.Anchored = false
		end
	end
	return state
end

function RarityFx.of(model) return registry[model] end

-- Place animated parts around cf (the creature's rendered CFrame).
function RarityFx.place(state, cf, now, reduced, posing)
	local list, n = RarityFx.layout(state.tier, now, state.h, state.w, reduced, posing, state.layout, state.design)
	local cframes = state.cframes
	for i = 1, math.min(n, #state.parts) do
		local o = list[i]
		cframes[i] = cf * CFrame.new(o[1], o[2], o[3]) * CFrame.Angles(o[4], o[5], o[6])
	end
	for i = n + 1, #cframes do cframes[i] = nil end
	if #state.parts > 0 then workspace:BulkMoveTo(state.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged) end
	-- Aura pulse and pose stretch read through the layout's scale column.
	local aura = state.tier.aura and state.parts[1]
	if aura and list[1] then
		local k = list[1][7]
		aura.Size = Vector3.new(0.08, state.auraD * k, state.auraD * k)
	end
end

-- Called by CreatureView after each full-detail PivotTo of a wild Spark.
function RarityFx.step(state, cf, now, reduced, posing)
	if state.lite or state.model.Parent == nil then return end
	RarityFx.place(state, cf, now, reduced, posing)
end

return RarityFx
