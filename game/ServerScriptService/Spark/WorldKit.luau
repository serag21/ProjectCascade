-- Data-driven arena builders (WP-05). One builder per feature type in
-- design/fable/data/asset_manifest.json (featureBuilders), driven by
-- Design.Arenas. Positions are arena-relative; ground comes from the same
-- GroundMap.surface the Terrain is carved from. Solid features get collision
-- parts named "<featureId>_Col" that match their visible footprint; collision you
-- can stand on (cliff tops, ramps, the Arch deck, butte tops) carries the
-- attribute Walkable. Elevation (plateau cliffs, ramps, stairs, the Arch) is built
-- from GroundMap's compiled elevation, so faces, colliders, creature blockers and
-- heights share one geometry. Client-only dressing and animation (grass, scrub,
-- snow, geysers, glows, lantern flame, lighting) live in C/Decor.luau.
-- Attribute contract for the client: model "Geyser" = nil | "telegraph" | "erupt"
-- (geysers); "Glow" = true | false (perch flowers, mounds, rest stones, lake
-- markers); "Bloom" (bloom buds).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Spark")
local GroundMap = require(Shared:WaitForChild("GroundMap"))
local Risk = require(Shared:WaitForChild("Risk"))

local WorldKit = {}

local WHITE = Color3.fromRGB(255, 249, 231)
local INK = Color3.fromRGB(27, 36, 64)
local GOLD = Color3.fromRGB(255, 217, 90)
local BRASS = Color3.fromRGB(222, 176, 96)
local TAU = math.pi * 2

local function rgb(v) return Color3.fromRGB(v[1], v[2], v[3]) end

-- A deterministic generator so every server builds the identical arena.
local function rng(seed)
	local state = seed
	return function()
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end
end

local function part(parent, name, size, cf, color, material, collide)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanTouch = false
	p.CanQuery = collide == true
	p.CastShadow = material ~= Enum.Material.Neon
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
WorldKit.part = part

-- Ellipsoids are a Part with a SpecialMesh of type Sphere sized to the part.
local function ellipsoid(parent, name, size, cf, color, material)
	local p = part(parent, name, size, cf, color, material, false)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end
WorldKit.ellipsoid = ellipsoid

-- Upright cylinder (Roblox cylinders run along X; rotate onto Y).
local function column(parent, name, diameter, height, base, color, material, collide)
	local p = part(parent, name, Vector3.new(height, diameter, diameter),
		CFrame.new(base + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2), color, material, collide)
	p.Shape = Enum.PartType.Cylinder
	return p
end
WorldKit.column = column

-- Invisible collision that matches a visible solid (never an unexplained wall).
local function collider(parent, featureId, size, cf, cylinder)
	local p = part(parent, featureId .. "_Col", size, cf, WHITE, nil, true)
	p.Transparency = 1
	p.CastShadow = false
	if cylinder then p.Shape = Enum.PartType.Cylinder end
	return p
end

local function walkable(p)
	p:SetAttribute("Walkable", true)
	return p
end

local function ground(def, origin, x, z)
	return origin + Vector3.new(x, GroundMap.surface(def, x, z), z)
end

-- Horizontal frame at `position`: X along (dx, dz), Y up, Z the horizontal normal.
local function along(position, dx, dz)
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 1e-6 then return CFrame.new(position) end
	return CFrame.fromMatrix(position, Vector3.new(dx / len, 0, dz / len), Vector3.new(0, 1, 0))
end

-- Banded stone colours per arena (sandstone and terracotta / ice and periwinkle)
-- and the seam strip colour (teal fizz / aurora pink).
local function stoneBands(def)
	local pal = def.palette
	local wall, soil, dark = rgb(pal.wall), rgb(pal.ground), rgb(pal.groundDark)
	if def.id == "aurora" then
		return {soil:Lerp(WHITE, 0.4), wall:Lerp(WHITE, 0.15), wall, soil:Lerp(dark, 0.25)}
	end
	return {soil, wall, soil:Lerp(WHITE, 0.3), wall:Lerp(dark, 0.45)}
end

local function seamColor(def)
	return rgb(def.palette.accent)
end

local function featureModel(arenaModel, f)
	local model = Instance.new("Model")
	model.Name = f.id
	model:SetAttribute("FeatureType", f.type)
	model:SetAttribute("Solid", f.solid == true)
	model:SetAttribute("CreatureBlock", f.creatureBlock == true or f.solid == true)
	model:SetAttribute("Pinch", f.pinch == true)
	model.Parent = arenaModel
	return model
end

---------------------------------------------------------------- builders
local B = {}

B.landmark_tree = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local trunk = Color3.fromRGB(156, 108, 92)
	local r = f.r or 5
	column(m, "Trunk", r * 1.1, 14, base, trunk, Enum.Material.Wood)
	column(m, "TrunkMid", r * 0.78, 12, base + Vector3.new(0.3, 14, 0), trunk, Enum.Material.Wood)
	column(m, "TrunkTop", r * 0.55, 6, base + Vector3.new(0.6, 26, 0), trunk, Enum.Material.Wood)
	collider(m, f.id, Vector3.new(30, r * 1.6, r * 1.6),
		CFrame.new(base + Vector3.new(0, 15, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	local leafLow, leafHigh = rgb(pal.ground):Lerp(Color3.fromRGB(104, 214, 138), 0.5), Color3.fromRGB(150, 240, 160)
	for tier = 0, 1 do
		for k = 0, 3 do
			local a = k * math.pi / 2 + tier * math.pi / 4
			local reach = if tier == 1 then 6.5 else 10.5
			local y = if tier == 1 then 37 else 30
			local size = if tier == 1 then Vector3.new(8, 4.2, 8) else Vector3.new(12.5, 5.6, 12.5)
			local side = if tier == 1 then 2.2 else 3.4
			for _, s in ipairs({-1, 1}) do
				local p = base + Vector3.new(math.cos(a) * reach + math.cos(a + math.pi / 2) * s * side, y,
					math.sin(a) * reach + math.sin(a + math.pi / 2) * s * side)
				ellipsoid(m, "Leaf", size, CFrame.new(p), if tier == 1 then leafHigh else leafLow)
			end
			-- Heart point: a wedge under each lobe pair.
			local tip = base + Vector3.new(math.cos(a) * (reach + 4), y - 1, math.sin(a) * (reach + 4))
			local w = part(m, "LeafTip", Vector3.new(if tier == 1 then 6 else 9, 2, 4),
				CFrame.lookAt(tip, base + Vector3.new(0, y - 1, 0)), if tier == 1 then leafHigh else leafLow)
			w.Shape = Enum.PartType.Wedge
		end
	end
	ellipsoid(m, "CanopyHeart", Vector3.new(13, 6, 13), CFrame.new(base + Vector3.new(0, 31, 0)), Color3.fromRGB(120, 226, 150))
	for k = 0, 4 do
		local a = k * 1.26
		local reach = 6 + (k % 3) * 3.5
		ellipsoid(m, "GlowBud", Vector3.new(1.1, 1.3, 1.1),
			CFrame.new(base + Vector3.new(math.cos(a) * reach, 25.5 - (k % 2), math.sin(a) * reach)), GOLD, Enum.Material.Neon)
	end
	m:SetAttribute("Occluder", true)
end

B.landmark_windmill = function(m, f, def, origin, _pal)
	local base = ground(def, origin, f.x, f.z)
	local cream = Color3.fromRGB(255, 244, 222)
	column(m, "Tower1", 10, 7, base, cream, Enum.Material.SmoothPlastic)
	column(m, "Tower2", 8.8, 7, base + Vector3.new(0, 7, 0), cream)
	column(m, "Tower3", 7.6, 7, base + Vector3.new(0, 14, 0), cream)
	column(m, "Tower4", 6.4, 5, base + Vector3.new(0, 21, 0), cream)
	ellipsoid(m, "Cap", Vector3.new(8.4, 7, 8.4), CFrame.new(base + Vector3.new(0, 27.5, 0)), Color3.fromRGB(255, 150, 186))
	part(m, "Door", Vector3.new(2.6, 5, 0.6), CFrame.new(base + Vector3.new(0, 2.5, 4.9)), Color3.fromRGB(150, 104, 84))
	collider(m, f.id, Vector3.new(28, 10, 10), CFrame.new(base + Vector3.new(0, 14, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	-- Sails: a client-animated sub-model (Decor spins it; 6 rpm, faster in STAMPEDE).
	local sails = Instance.new("Model")
	sails.Name = "Sails"
	sails.Parent = m
	local hubPos = base + Vector3.new(-2.2, 24, 3.4)
	local facing = CFrame.lookAt(hubPos, hubPos + Vector3.new(-math.sin(0.55), 0, math.cos(0.55)))
	local hub = ellipsoid(sails, "Hub", Vector3.new(2, 2, 2), facing, GOLD)
	sails.PrimaryPart = hub
	local cloths = {{255, 214, 72}, {150, 232, 220}, {255, 150, 186}, {255, 249, 231}}
	for k = 0, 3 do
		local spin = facing * CFrame.Angles(0, 0, k * math.pi / 2 + 0.5)
		part(sails, "SailFrame", Vector3.new(0.6, 15, 0.5), spin * CFrame.new(0, 7.5, 0), Color3.fromRGB(150, 104, 84))
		part(sails, "SailCloth", Vector3.new(3.4, 10, 0.25), spin * CFrame.new(1.9, 9, 0), rgb(cloths[k + 1]))
	end
	m:SetAttribute("Occluder", true)
end

B.water = function(m, f, def, origin, _pal)
	-- Terrain water (carved by WorldKit.carveTerrain); 12 pebbles ring the bank.
	local r = rng(31)
	for k = 1, 12 do
		local a = k * TAU / 12 + r() * 0.2
		local x, z = f.x + math.cos(a) * (f.rx + 1.6), f.z + math.sin(a) * (f.rz + 1.6)
		local p = ground(def, origin, x, z)
		ellipsoid(m, "Pebble", Vector3.new(1.4 + r(), 0.7, 1.2 + r()), CFrame.new(p + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, r() * TAU, 0),
			Color3.fromRGB(214, 206, 196))
	end
	m:SetAttribute("WaterLevel", GroundMap.WATER_LEVEL)
end

B.water_band = function(m, _f, _def, _origin, _pal)
	m:SetAttribute("WaterLevel", GroundMap.WATER_LEVEL)
end

B.prop_bridge = function(m, f, def, origin, _pal)
	local y = math.max(GroundMap.surface(def, f.x, f.z - 5), GroundMap.surface(def, f.x, f.z + 5))
	local center = origin + Vector3.new(f.x, y + 0.3, f.z)
	local log = part(m, "Log", Vector3.new(12, 2.4, 2.4), CFrame.new(center) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(0.1, 0, 0),
		Color3.fromRGB(150, 104, 84), Enum.Material.Wood, true)
	log.Shape = Enum.PartType.Cylinder
	for _, s in ipairs({-1, 1}) do
		local cap = part(m, "LogEnd", Vector3.new(0.3, 2.2, 2.2), CFrame.new(center + Vector3.new(0, 0, s * 6)) * CFrame.Angles(0, math.pi / 2, 0),
			Color3.fromRGB(214, 176, 130))
		cap.Shape = Enum.PartType.Cylinder
		ellipsoid(m, "Moss", Vector3.new(1.8, 0.6, 2.4), CFrame.new(center + Vector3.new(0.4 * s, 1.1, s * 2.5)), Color3.fromRGB(112, 196, 126))
	end
end

B.prop_stones = function(m, f, def, origin, _pal)
	for k = -2, 2 do
		local x, z = f.x + k * 0.4, f.z + k * 1.7
		local base = origin + Vector3.new(x, math.max(GroundMap.WATER_LEVEL, GroundMap.surface(def, x, z)), z)
		column(m, "Stone", 2.4, 0.6, base - Vector3.new(0, 0.1, 0), Color3.fromRGB(214, 206, 196), Enum.Material.Slate, true)
	end
end

B.bounce_ring = function(m, f, def, origin, pal)
	for k = 0, 4 do
		local a = k * TAU / 5
		local x, z = f.x + math.cos(a) * 6.5, f.z + math.sin(a) * 6.5
		local base = ground(def, origin, x, z)
		column(m, "Stem", 2.2, 3, base, WHITE, nil, true)
		local cap = ellipsoid(m, "BounceCap", Vector3.new(5, 2.4, 5), CFrame.new(base + Vector3.new(0, 3.6, 0)),
			if k % 2 == 1 then rgb(pal.accent2) else Color3.fromRGB(255, 120, 110))
		cap.CanCollide = true; cap.CanQuery = true
		cap:SetAttribute("BounceHeight", 22)
		for d = 0, 1 do
			local da = a + d * 2.2
			ellipsoid(m, "Dot", Vector3.new(0.9, 0.3, 0.9),
				CFrame.new(base + Vector3.new(math.cos(da) * 1.4, 4.65, math.sin(da) * 1.4)), WHITE)
		end
	end
end

B.wall_u = function(m, f, def, origin, pal)
	local r = rng(#f.id * 97)
	local stone = rgb(pal.wall)
	local pts = f.points
	for i = 1, #pts - 1 do
		local a, b = Vector3.new(pts[i][1], 0, pts[i][2]), Vector3.new(pts[i + 1][1], 0, pts[i + 1][2])
		local length = (b - a).Magnitude
		local dir = (b - a).Unit
		local n = 6
		for k = 0, n - 1 do
			local t = (k + 0.5) / n
			local p = a + (b - a) * t
			local y = GroundMap.surface(def, p.X, p.Z)
			part(m, "Stone", Vector3.new(length / n + 0.25, 4.6 + r() * 0.5, 2.1 + r() * 0.3),
				CFrame.lookAt(origin + Vector3.new(p.X, y + 2.3, p.Z), origin + Vector3.new(p.X, y + 2.3, p.Z) + Vector3.new(-dir.Z, 0, dir.X))
					* CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(0, (r() - 0.5) * 0.08, 0),
				stone:Lerp(Color3.fromRGB(186, 172, 160), r() * 0.8), Enum.Material.Slate)
		end
		local mid = (a + b) / 2
		local y = GroundMap.surface(def, mid.X, mid.Z)
		local cf = CFrame.lookAt(origin + Vector3.new(mid.X, y + (f.h or 5) / 2, mid.Z), origin + Vector3.new(b.X, y + (f.h or 5) / 2, b.Z))
		part(m, "MossCap", Vector3.new(2.5, 0.5, length + 0.6), cf * CFrame.new(0, (f.h or 5) / 2, 0), Color3.fromRGB(112, 196, 126))
		collider(m, f.id, Vector3.new(2.4, f.h or 5, length + 1.2), cf)
	end
end

B.cover = function(m, f, _def, _origin, _pal)
	-- Client decor (C/Decor.luau) draws the tall grass; the server only names the area.
	m:SetAttribute("Radius", f.r)
end

B.bloom_bud = function(m, f, def, origin, _pal)
	local base = ground(def, origin, f.x, f.z)
	column(m, "Stem", 1.6, 3, base, Color3.fromRGB(86, 176, 120))
	collider(m, f.id, Vector3.new(f.h or 9, (f.r or 3) * 2, (f.r or 3) * 2),
		CFrame.new(base + Vector3.new(0, (f.h or 9) / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	local core = ellipsoid(m, "Core", Vector3.new(2.4, 3, 2.4), CFrame.new(base + Vector3.new(0, 6, 0)), GOLD, Enum.Material.Neon)
	core:SetAttribute("BaseY", 6)
	for k = 0, 5 do
		local a = k * TAU / 6
		local petal = ellipsoid(m, "Petal", Vector3.new(2.8, 7, 2.6),
			CFrame.new(base + Vector3.new(math.cos(a) * 2.1, 5.6, math.sin(a) * 2.1)) * CFrame.Angles(0, -a, 0) * CFrame.Angles(0, 0, 0.12),
			Color3.fromRGB(255, 160, 196))
		petal:SetAttribute("Angle", a)
	end
	m:SetAttribute("Base", base)
	m:SetAttribute("Occluder", false)
end

B.perch_flower = function(m, f, def, origin, _pal)
	local base = ground(def, origin, f.x, f.z)
	local h = f.h or 6
	column(m, "Stem", 0.5, h, base, Color3.fromRGB(86, 176, 120))
	for k = 0, 3 do
		local a = k * TAU / 4 + 0.4
		ellipsoid(m, "Petal", Vector3.new(1.9, 0.5, 1.9), CFrame.new(base + Vector3.new(math.cos(a) * 1.3, h + 0.1, math.sin(a) * 1.3)),
			if k % 2 == 1 then WHITE else Color3.fromRGB(255, 200, 222))
	end
	local glow = ellipsoid(m, "PerchGlow", Vector3.new(1.3, 0.7, 1.3), CFrame.new(base + Vector3.new(0, h + 0.3, 0)), GOLD, Enum.Material.Neon)
	glow.Transparency = 0.15
end

B.records_board = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local at = base + Vector3.new(0, 6, 0)
	local board = part(m, "RecordsBoard", Vector3.new(12, 8, 0.6), CFrame.lookAt(at, at + Vector3.new(0.35, 0, -1)), INK)
	part(m, "RecordsBoardTrim", Vector3.new(12.6, 0.4, 0.7), board.CFrame * CFrame.new(0, 4.1, 0), rgb(pal.accent), Enum.Material.Neon)
	part(m, "RecordsBoardPost", Vector3.new(0.8, 2.2, 0.8), CFrame.new(base + Vector3.new(0, 1.1, 0)), WHITE)
	local surface = Instance.new("SurfaceGui")
	surface.Name = "Records"; surface.Face = Enum.NormalId.Front; surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = 40; surface.LightInfluence = 0; surface.MaxDistance = 140; surface.Parent = board
	for row = 0, 7 do
		local label = Instance.new("TextLabel")
		label.Name = if row == 0 then "Heading" else "Row" .. row
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromScale(0.05, 0.04 + row * 0.115)
		label.Size = UDim2.fromScale(0.9, if row == 0 then 0.14 else 0.1)
		label.Font = if row == 0 then Enum.Font.BuilderSansExtraBold else Enum.Font.BuilderSansMedium
		label.TextScaled = true
		label.TextColor3 = if row == 0 then rgb(pal.accent):Lerp(WHITE, 0.4) else WHITE
		label.TextXAlignment = if row == 0 then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
		label.Text = if row == 0 then string.upper(def.name or "Pop Meadow") .. " RECORDS" elseif row == 1 then "Finish a round to set the first record!" else ""
		label.Parent = surface
	end
	-- The text faces into the arena, but the board stands beside the spawn, where new
	-- players first saw its blank back. A mirrored back face reads from both sides;
	-- World.setRecords updates it together with the front.
	local back = surface:Clone()
	back.Name = "RecordsBack"; back.Face = Enum.NormalId.Back; back.Parent = board
	return surface
end

---------------------------------------------------------------- cliffs (Canyon, Aurora)
local segmentCache = setmetatable({}, {__mode = "k"})

-- Cliff faces as straight segments with an owner: the cliff_line feature that traces
-- them (within 1.5 studs), else their plateau. Ramp mouths are gaps between runs.
function WorldKit.cliffSegments(def)
	local cached = segmentCache[def]
	if cached then return cached end
	local lines = {}
	for _, f in ipairs(def.features) do
		if f.type == "cliff_line" and f.points then table.insert(lines, f) end
	end
	local out = {}
	for _, run in ipairs(GroundMap.cliffRuns(def)) do
		if not run.circle then
			local pts = run.points
			for i = 1, #pts - 1 do
				local a, b = pts[i], pts[i + 1]
				local owner = run.plateau
				if not run.outside then
					for _, f in ipairs(lines) do
						if GroundMap.polylineDistance(f.points, a[1], a[2], false) <= 1.5 and GroundMap.polylineDistance(f.points, b[1], b[2], false) <= 1.5
							and GroundMap.polylineDistance(f.points, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, false) <= 1.5 then
							owner = f.id
							break
						end
					end
				end
				table.insert(out, {owner = owner, plateau = run.plateau, top = run.top, a = a, b = b, normal = run.normals[i],
					outside = run.outside == true, run = run, index = i})
			end
		end
	end
	segmentCache[def] = out
	return out
end

-- One straight cliff face: banded blocks (<= 8 studs, up to 0.45 stud depth jitter)
-- whose outer face is the outline, reaching CLIFF_DEPTH into the plateau over the
-- Terrain's eroded edge, a seam strip at mid height, and one walkable collider over
-- the same footprint (flush with the plateau top). Faces outside the bounds are
-- visual only.
local function cliffSegment(m, ownerId, seg, def, origin, bands, seam, rand)
	local depth = GroundMap.CLIFF_DEPTH
	local a, b, n = seg.a, seg.b, seg.normal
	local dx, dz = b[1] - a[1], b[2] - a[2]
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 0.05 then return end
	local ux, uz = dx / len, dz / len
	local count = math.max(1, math.ceil(len / 8))
	local piece = len / count
	local lowest = math.huge
	for k = 0, count - 1 do
		local t = (k + 0.5) * piece
		local px, pz = a[1] + ux * t, a[2] + uz * t
		local jitter = (rand() - 0.5) * 0.9
		local fx, fz = px - n[1] * jitter, pz - n[2] * jitter
		local low = GroundMap.baseSurface(def, px - n[1] * 1.5, pz - n[2] * 1.5) - 1.2
		lowest = math.min(lowest, low)
		local top = seg.top + GroundMap.rimRise(def, px + n[1] * depth * 0.5, pz + n[2] * depth * 0.5)
		local h = top - low
		part(m, "Cliff", Vector3.new(piece + 0.35, h, depth),
			along(origin + Vector3.new(fx + n[1] * depth / 2, low + h / 2, fz + n[2] * depth / 2), ux, uz),
			bands[(k + seg.index) % #bands + 1]:Lerp(WHITE, rand() * 0.08))
		part(m, "Seam", Vector3.new(piece + 0.35, 0.7, 0.3),
			along(origin + Vector3.new(fx - n[1] * 0.1, low + 1.2 + (top - low - 1.2) * 0.45, fz - n[2] * 0.1), ux, uz), seam)
	end
	if not seg.outside then
		local low = math.min(lowest, GroundMap.baseSurface(def, a[1] - n[1] * 1.5, a[2] - n[2] * 1.5) - 1.2,
			GroundMap.baseSurface(def, b[1] - n[1] * 1.5, b[2] - n[2] * 1.5) - 1.2)
		local top = seg.top
		local mx, mz = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2
		walkable(collider(m, ownerId, Vector3.new(len + 0.1, top - low, depth),
			along(origin + Vector3.new(mx + n[1] * depth / 2, (top + low) / 2, mz + n[2] * depth / 2), ux, uz)))
	end
end

-- Fills the open wedge behind a reflex corner between two faces of one run.
local function cliffKnuckle(m, ownerId, seg, def, origin, bands)
	local run, i = seg.run, seg.index
	if i < 2 then return end
	local depth = GroundMap.CLIFF_DEPTH
	local pts, normals = run.points, run.normals
	local v, n1, n2 = pts[i], normals[i - 1], normals[i]
	local bx, bz = n1[1] + n2[1], n1[2] + n2[2]
	local bl = math.sqrt(bx * bx + bz * bz)
	if bl < 1e-3 then return end
	bx, bz = bx / bl, bz / bl
	local qx, qz = v[1] + bx * depth * 0.6, v[2] + bz * depth * 0.6
	local function inside(a, b, n)
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local len = math.sqrt(dx * dx + dz * dz)
		if len < 1e-6 then return false end
		local s = ((qx - a[1]) * dx + (qz - a[2]) * dz) / len
		local d = (qx - a[1]) * n[1] + (qz - a[2]) * n[2]
		return s >= -0.2 and s <= len + 0.2 and d >= 0 and d <= depth
	end
	if inside(pts[i - 1], v, n1) or inside(v, pts[i + 1], n2) then return end
	local low = GroundMap.baseSurface(def, v[1] - bx * 1.5, v[2] - bz * 1.5) - 1.2
	local top = run.top + GroundMap.rimRise(def, qx, qz)
	local cf = along(origin + Vector3.new(v[1] + bx * depth / 2, (top + low) / 2, v[2] + bz * depth / 2), -bz, bx)
	part(m, "Cliff", Vector3.new(depth, top - low, depth), cf, bands[1])
	if not seg.outside then walkable(collider(m, ownerId, Vector3.new(depth, top - low, depth), cf)) end
end

-- Builds every cliff segment owned by `ownerId`; returns how many.
local function buildCliffs(m, ownerId, def, origin)
	local bands, seam = stoneBands(def), seamColor(def)
	local rand = rng(#ownerId * 7919 + 17)
	local count = 0
	for _, seg in ipairs(WorldKit.cliffSegments(def)) do
		if seg.owner == ownerId then
			count += 1
			cliffSegment(m, ownerId, seg, def, origin, bands, seam, rand)
			cliffKnuckle(m, ownerId, seg, def, origin, bands)
		end
	end
	return count
end

local function ownsCliff(def, id)
	for _, seg in ipairs(WorldKit.cliffSegments(def)) do
		if seg.owner == id then return true end
	end
	return false
end

B.cliff_line = function(m, f, def, origin, _pal)
	if buildCliffs(m, f.id, def, origin) > 0 then return end
	-- No plateau edge traces it: a free-standing banded wall along its points.
	local bands, seam = stoneBands(def), seamColor(def)
	local h = f.h or 8
	for i = 1, #f.points - 1 do
		local a, b = f.points[i], f.points[i + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local len = math.sqrt(dx * dx + dz * dz)
		if len > 0.05 then
			local mx, mz = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2
			local y = GroundMap.surface(def, mx, mz)
			local cf = along(origin + Vector3.new(mx, y + (h - 1.2) / 2, mz), dx, dz)
			part(m, "Cliff", Vector3.new(len + 0.4, h + 1.2, 3), cf, bands[i % #bands + 1])
			part(m, "Seam", Vector3.new(len + 0.4, 0.7, 3.3), cf, seam)
			collider(m, f.id, Vector3.new(len + 0.4, h + 1.2, 3), cf)
		end
	end
end

-- Butte: a 12-gon of banded blocks with a flat top disc, hollow inside (built from
-- parts, not Terrain, so the whole butte fades when it hides the player). The
-- collision is the walkable cylinder of the central plateau.
B.cliff_circle = function(m, f, def, origin, _pal)
	local r, h = f.r or 10, f.h or 10
	local bands, seam = stoneBands(def), seamColor(def)
	local apothem = r - 0.2
	local width = 2 * apothem * math.tan(math.pi / 12) + 0.35
	local depth = 3
	for k = 0, 11 do
		local a = (k + 0.5) * TAU / 12
		local cx, cz = math.cos(a), math.sin(a)
		local low = GroundMap.baseSurface(def, f.x + cx * (r + 1.5), f.z + cz * (r + 1.5)) - 1.2
		local centre = Vector3.new(f.x + cx * (apothem - depth / 2), (low + h) / 2, f.z + cz * (apothem - depth / 2))
		part(m, "Cliff", Vector3.new(width, h - low, depth), along(origin + centre, -cz, cx), bands[k % #bands + 1])
		part(m, "Seam", Vector3.new(width, 0.7, 0.3),
			along(origin + Vector3.new(f.x + cx * (apothem + 0.05), low + 1.2 + (h - low - 1.2) * 0.45, f.z + cz * (apothem + 0.05)), -cz, cx), seam)
	end
	local top = part(m, "Top", Vector3.new(1, (apothem + 0.1) * 2, (apothem + 0.1) * 2),
		CFrame.new(origin + Vector3.new(f.x, h - 0.5, f.z)) * CFrame.Angles(0, 0, math.pi / 2), bands[1]:Lerp(WHITE, 0.12))
	top.Shape = Enum.PartType.Cylinder
	walkable(collider(m, f.id, Vector3.new(h + 1.2, r * 2, r * 2),
		CFrame.new(origin + Vector3.new(f.x, (h - 1.2) / 2, f.z)) * CFrame.Angles(0, 0, math.pi / 2), true))
	m:SetAttribute("Occluder", true)
	m:SetAttribute("Top", h)
end

---------------------------------------------------------------- Fizz Canyon
-- Rock: stacked rounded (cylinder) bands with a teal seam; flat-ish top. A rock
-- under a deck (the Arch pier) stops at the deck's underside.
B.rock = function(m, f, def, origin, _pal)
	local base = ground(def, origin, f.x, f.z)
	local r, h = f.r or 3, f.h or 8
	local deck = GroundMap.deckAt(def, f.x, f.z)
	if deck then h = math.min(h, deck.y - 2 - (base.Y - origin.Y)) end
	local bands, seam = stoneBands(def), seamColor(def)
	local rand = rng(#f.id * 131 + math.floor(math.abs(f.x) * 7 + math.abs(f.z) * 3) + 11)
	local spin = rand() * TAU
	column(m, "RockBase", r * 2, h * 0.55 + 0.6, base - Vector3.new(0, 0.6, 0), bands[2])
	column(m, "RockMid", r * 1.7, h * 0.3, base + Vector3.new((rand() - 0.5) * r * 0.2, h * 0.55, (rand() - 0.5) * r * 0.2), bands[1])
	part(m, "RockTop", Vector3.new(r * 1.15, h * 0.15, r * 1.05),
		CFrame.new(base + Vector3.new(0, h * 0.925, 0)) * CFrame.Angles(0, spin, 0), bands[3])
	column(m, "RockSeam", r * 2 + 0.2, 0.5, base + Vector3.new(0, h * 0.3, 0), seam)
	part(m, "RockChip", Vector3.new(r * 0.7, h * 0.12, r * 0.6),
		CFrame.new(base + Vector3.new(math.cos(spin) * r * 0.45, h * 0.94 + 0.1, math.sin(spin) * r * 0.45)) * CFrame.Angles(0, spin + 0.7, 0.12), bands[4])
	collider(m, f.id, Vector3.new(h + 0.6, r * 2, r * 2), CFrame.new(base + Vector3.new(0, h / 2 - 0.3, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	m:SetAttribute("Height", h)
	m:SetAttribute("Occluder", true)
end

-- Soda falls: a cliff notch at the bounds with two banded towers, three stacked
-- translucent Neon sheets, foam, a splash pool and mist (the client adds the splash
-- emitter on Foam and a slow shimmer on the sheets).
B.landmark_falls = function(m, f, def, origin, pal)
	local r, h = f.r or 6, f.h or 30
	local base = ground(def, origin, f.x, f.z)
	local fx, fz = -f.x, -f.z
	if def.bounds then
		local _, _, _, seg = GroundMap.nearestOnRing(def.bounds, f.x, f.z)
		local a, b = def.bounds[seg], def.bounds[seg % #def.bounds + 1]
		local nx, nz = -(b[2] - a[2]), b[1] - a[1]
		if not GroundMap.inPolygon(def.bounds, (a[1] + b[1]) / 2 + nx * 0.01, (a[2] + b[2]) / 2 + nz * 0.01) then nx, nz = -nx, -nz end
		fx, fz = nx, nz
	end
	local fl = math.max(1e-6, math.sqrt(fx * fx + fz * fz))
	fx, fz = fx / fl, fz / fl
	local lx, lz = -fz, fx
	local function at(fwd, lat, y) return base + Vector3.new(fx * fwd + lx * lat, y, fz * fwd + lz * lat) end
	local function frame(position) return along(position, lx, lz) end -- X lateral, Z backward
	local bands = stoneBands(def)
	local teal = rgb(pal.accent)
	for _, side in ipairs({-1, 1}) do
		local lat = side * (r - 2.1)
		part(m, "Tower", Vector3.new(3.4, 15.6, 3.6), frame(at(0, lat, 7.2)), bands[2])
		part(m, "Tower", Vector3.new(3.1, 14, 3.3), frame(at(0, lat, 22)), bands[1])
		part(m, "Tower", Vector3.new(2.7, h - 28.5, 3), frame(at(0, lat, 29 + (h - 29) / 2 - 0.25)), bands[3])
	end
	local back = 2 * (r - 2.1) - 2.8
	part(m, "Notch", Vector3.new(back, h / 2 + 0.6, 3), frame(at(-1.5, 0, h / 4 - 0.3)), bands[4])
	part(m, "Notch", Vector3.new(back, h / 2, 3), frame(at(-1.5, 0, h * 0.75)), bands[2])
	part(m, "Cap", Vector3.new(r * 2 - 1.6, 2.4, 4), frame(at(-1.5, 0, h - 1.2)), bands[1])
	part(m, "Lip", Vector3.new(back, 0.6, 1.2), frame(at(0.8, 0, h - 2.6)), teal)
	local sheetH = (h - 2.6) / 3
	for k = 0, 2 do
		local sheet = part(m, "FallSheet", Vector3.new(back - 0.6, sheetH + 0.3, 0.35),
			frame(at(0.5 + k * 0.35, 0, h - 2.6 - sheetH * (k + 0.5))), teal:Lerp(WHITE, 0.12 * k), Enum.Material.Neon)
		sheet.Transparency = 0.35
	end
	ellipsoid(m, "Foam", Vector3.new(back + 0.6, 1.4, 2.6), frame(at(1.2, 0, 0.4)), WHITE)
	local stream = part(m, "Stream", Vector3.new(2.6, 0.12, r - 1), frame(at((r + 1.5) / 2, 0, 0.06)), teal, Enum.Material.Glass)
	stream.Transparency = 0.25
	local pool = ellipsoid(m, "Pool", Vector3.new(6.5, 0.2, 5.5), frame(at(r + 2.9, 0, 0.05)), teal, Enum.Material.Glass)
	pool.Transparency = 0.2
	for k, s in ipairs({{0.4, 2.2}, {0.3, 1.8}, {0.5, 2.6}}) do
		local mist = ellipsoid(m, "Mist", Vector3.new(s[2] * 2.6, s[2] * 1.2, s[2] * 1.2), frame(at(1.6 + k * 0.4, (k - 2) * 1.6, 1 + k * 0.9)), WHITE)
		mist.Transparency = 0.55 + s[1] * 0.3
		mist.CastShadow = false
	end
	for k = 0, 2 do
		local a = k * 1.9 + 0.6
		ellipsoid(m, "Pebble", Vector3.new(1.3, 0.6, 1.1), frame(at(r + 2.9 + math.cos(a) * 3.6, math.sin(a) * 3.9, 0.15)), bands[3])
	end
	collider(m, f.id, Vector3.new(h + 0.6, r * 2, r * 2), CFrame.new(base + Vector3.new(0, h / 2 - 0.3, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	m:SetAttribute("Occluder", true)
end

-- Geyser: a bottle cap (crimped ring, lip, dark vent, Neon glow disc) and a hidden
-- fizz column. The server sets "Geyser" = "telegraph" (bubbling, rising glow) then
-- "erupt" (column for ~1.2 s) then nil; the client animates both.
B.geyser = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local r = f.r or 3
	local teal = rgb(pal.accent)
	column(m, "Cap", r * 2, 0.5, base - Vector3.new(0, 0.2, 0), WHITE:Lerp(teal, 0.18))
	column(m, "Crimp", r * 2 + 0.35, 0.22, base - Vector3.new(0, 0.05, 0), rgb(pal.accent2))
	column(m, "Lip", r * 1.45, 0.14, base + Vector3.new(0, 0.3, 0), WHITE)
	column(m, "Vent", r * 1.05, 0.2, base + Vector3.new(0, 0.34, 0), INK:Lerp(teal, 0.2))
	local glow = column(m, "Glow", r * 0.7, 0.08, base + Vector3.new(0, 0.48, 0), teal, Enum.Material.Neon)
	glow.Transparency = 0.7
	local spout = column(m, "Column", r * 0.85, 30, base + Vector3.new(0, 0.3, 0), teal:Lerp(WHITE, 0.25), Enum.Material.Neon)
	spout.Transparency = 1
	spout.CastShadow = false
	m:SetAttribute("Radius", r)
end

B.sand = function(m, f, _def, _origin, _pal)
	-- Terrain (pale flats material, WorldKit.carveTerrain) plus client ripples.
	m:SetAttribute("Radius", f.r)
end

-- Mound: a low sand dome on a rim with a burrow hole; "Glow" = true bulges it.
B.mound = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local r = f.r or 2.5
	local sand = rgb(pal.ground):Lerp(WHITE, 0.4)
	ellipsoid(m, "Rim", Vector3.new(r * 2 + 1.6, 0.6, r * 2 + 1.6), CFrame.new(base + Vector3.new(0, 0.05, 0)), sand:Lerp(rgb(pal.groundDark), 0.12))
	ellipsoid(m, "Dome", Vector3.new(r * 2, 1.6, r * 2), CFrame.new(base + Vector3.new(0, 0.2, 0)), sand)
	ellipsoid(m, "Hole", Vector3.new(0.9, 0.3, 0.9), CFrame.new(base + Vector3.new(0, 0.95, 0)), INK:Lerp(sand, 0.35))
	m:SetAttribute("Radius", r)
end

-- Candy cactus: striped mint column, two arms within the collision radius, gumdrop.
B.candy_cactus = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local h = f.h or 10
	local mint, pink = Color3.fromRGB(122, 226, 172), Color3.fromRGB(255, 150, 186)
	local d = 2.4
	local rand = rng(#f.id * 61 + math.floor(math.abs(f.x) + math.abs(f.z)) + 5)
	column(m, "Trunk", d, h - d / 2, base - Vector3.new(0, 0.3, 0), mint)
	ellipsoid(m, "TrunkTop", Vector3.new(d, d, d), CFrame.new(base + Vector3.new(0, h - d / 2 - 0.3, 0)), mint)
	column(m, "Stripe", d + 0.14, 0.55, base + Vector3.new(0, h * 0.3, 0), WHITE)
	column(m, "Stripe", d + 0.14, 0.55, base + Vector3.new(0, h * 0.62, 0), pink)
	local spin = rand() * TAU
	for k, side in ipairs({1, -1}) do
		local a = spin + (if side == 1 then 0 else math.pi)
		local ax, az = math.cos(a), math.sin(a)
		local armY = h * (if k == 1 then 0.4 else 0.52)
		part(m, "ArmStub", Vector3.new(1.4, 0.9, 0.9), along(base + Vector3.new(ax * 1.55, armY, az * 1.55), ax, az), mint)
		column(m, "Arm", 0.95, h * 0.24, base + Vector3.new(ax * 1.95, armY - 0.45, az * 1.95), mint:Lerp(WHITE, 0.08))
	end
	ellipsoid(m, "Gumdrop", Vector3.new(1.6, 1.2, 1.6), CFrame.new(base + Vector3.new(0, h - 0.1, 0)), if rand() < 0.5 then pink else rgb(pal.accent2))
	local reach = WorldKit.solidRadius(f)
	collider(m, f.id, Vector3.new(h + 0.6, reach * 2, reach * 2), CFrame.new(base + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	m:SetAttribute("Occluder", true)
end

-- Rest stone: a flat round stone with an inlay and a Neon ring; "Glow" lights it.
B.rest_stone = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local r = f.r or 2
	local stone = rgb(pal.wall):Lerp(WHITE, 0.45)
	local ring = column(m, "GlowRing", r * 2 + 0.7, 0.25, base - Vector3.new(0, 0.02, 0), rgb(pal.accent), Enum.Material.Neon)
	ring.Transparency = 0.6
	column(m, "Stone", r * 2, 0.7, base - Vector3.new(0, 0.2, 0), stone)
	column(m, "Inlay", r * 2 - 1.1, 0.75, base - Vector3.new(0, 0.2, 0), stone:Lerp(WHITE, 0.4))
end

---------------------------------------------------------------- Aurora Arcade
-- Frost lake: Terrain Ice (carveTerrain) under one faint reflective sheen.
B.ice = function(m, f, def, origin, pal)
	local sheen = ellipsoid(m, "Sheen", Vector3.new(f.rx * 2, 0.1, f.rz * 2), CFrame.new(origin + Vector3.new(f.x, 0.16, f.z)),
		rgb(pal.water):Lerp(WHITE, 0.3), Enum.Material.Glass)
	sheen.Transparency = 0.72
	sheen.Reflectance = 0.25
	sheen.CastShadow = false
	m:SetAttribute("Radius", math.max(f.rx, f.rz))
end

-- Lantern: brass plinth, six Glass panes, brass cap and roof; the flame is three
-- Neon orbs (sub-model "Flame" with a PointLight) that the client twists and tints
-- with the round phase (GRAZE teal, GATHER violet, STAMPEDE pink, FINALE gold).
B.landmark_lantern = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local r, h = f.r or 2.5, f.h or 30
	column(m, "Plinth", r * 2 + 1.2, 1.4, base - Vector3.new(0, 0.2, 0), BRASS:Lerp(INK, 0.15))
	column(m, "Base", r * 2 + 0.4, 1.4, base + Vector3.new(0, 1.2, 0), BRASS)
	local paneH = h - 9
	local apothem = r - 0.2
	local paneW = 2 * apothem * math.tan(math.pi / 6) + 0.1
	for k = 0, 5 do
		local a = k * TAU / 6
		local pane = part(m, "Pane", Vector3.new(paneW, paneH, 0.2),
			along(base + Vector3.new(math.cos(a) * apothem, 2.6 + paneH / 2, math.sin(a) * apothem), -math.sin(a), math.cos(a)),
			Color3.fromRGB(200, 236, 255), Enum.Material.Glass)
		pane.Transparency = 0.45
		if k % 2 == 0 then
			local ca, cr = a + math.pi / 6, apothem / math.cos(math.pi / 6)
			column(m, "Frame", 0.45, paneH, base + Vector3.new(math.cos(ca) * cr, 2.6, math.sin(ca) * cr), BRASS)
		end
	end
	local topY = 2.6 + paneH
	column(m, "Cap", r * 2 + 0.6, 1.2, base + Vector3.new(0, topY, 0), BRASS)
	ellipsoid(m, "Roof", Vector3.new(r * 2 + 0.2, 4.2, r * 2 + 0.2), CFrame.new(base + Vector3.new(0, topY + 1.2, 0)), BRASS:Lerp(WHITE, 0.15))
	ellipsoid(m, "Finial", Vector3.new(1.1, 2.2, 1.1), CFrame.new(base + Vector3.new(0, topY + 4.2, 0)), GOLD)
	local flame = Instance.new("Model")
	flame.Name = "Flame"
	flame.Parent = m
	local tint = rgb(pal.accent2)
	local heights, sizes = {topY * 0.32, topY * 0.5, topY * 0.66}, {2.1, 1.7, 1.2}
	local middle
	for k = 1, 3 do
		local orb = ellipsoid(flame, "FlameOrb", Vector3.new(sizes[k], sizes[k] * 1.35, sizes[k]),
			CFrame.new(base + Vector3.new(math.cos(k * 2.1) * 0.35, heights[k], math.sin(k * 2.1) * 0.35)), tint, Enum.Material.Neon)
		orb:SetAttribute("Orbit", k * 2.1)
		if k == 2 then middle = orb end
	end
	local light = Instance.new("PointLight")
	light.Name = "FlameLight"
	light.Range = 40
	light.Brightness = 2.2
	light.Color = tint
	light.Shadows = false
	light.Parent = middle
	local reach = WorldKit.solidRadius(f)
	collider(m, f.id, Vector3.new(topY + 1.2, reach * 2, reach * 2), CFrame.new(base + Vector3.new(0, (topY + 1.2) / 2 - 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	m:SetAttribute("Occluder", true)
end

-- Observatory: plinth, drum with brass rings, hemisphere dome, door and round windows
-- facing the arena; the roof slit (Neon) and telescope form a "Turret" sub-model the
-- client turns toward the model's optional "SlitTarget" (arena-relative Vector3).
B.landmark_dome = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local r, h = f.r or 8, f.h or 30
	local shell = rgb(pal.wall):Lerp(WHITE, 0.55)
	local drumH = math.max(6, h - r)
	local fx, fz = -f.x, -f.z
	local fl = math.sqrt(fx * fx + fz * fz)
	if fl < 1e-6 then fx, fz, fl = 0, 1, 1 end
	fx, fz = fx / fl, fz / fl
	local lx, lz = -fz, fx
	column(m, "Plinth", r * 2 + 1, 0.8, base - Vector3.new(0, 0.3, 0), rgb(pal.wall):Lerp(INK, 0.1))
	column(m, "Drum", r * 2, drumH, base, shell)
	column(m, "BrassRing", r * 2 + 0.35, 0.7, base + Vector3.new(0, 0.6, 0), BRASS)
	column(m, "BrassRing", r * 2 + 0.35, 0.7, base + Vector3.new(0, drumH - 0.7, 0), BRASS)
	ellipsoid(m, "Dome", Vector3.new(r * 2 - 0.2, r * 2 - 0.2, r * 2 - 0.2), CFrame.new(base + Vector3.new(0, drumH, 0)), shell:Lerp(Color3.fromRGB(190, 200, 255), 0.25))
	ellipsoid(m, "Finial", Vector3.new(1.2, 2.6, 1.2), CFrame.new(base + Vector3.new(0, drumH + r + 0.6, 0)), GOLD)
	local door = base + Vector3.new(fx * (r + 0.05), 2.7, fz * (r + 0.05))
	part(m, "DoorFrame", Vector3.new(3.8, 6, 0.3), along(door, lx, lz), BRASS)
	part(m, "Door", Vector3.new(3, 5.2, 0.5), along(door + Vector3.new(fx * 0.1, -0.3, fz * 0.1), lx, lz), INK:Lerp(shell, 0.25))
	for _, a in ipairs({-1.4, -0.6, 0.6, 1.4}) do
		local wx, wz = fx * math.cos(a) - lx * math.sin(a), fz * math.cos(a) - lz * math.sin(a)
		local window = ellipsoid(m, "Window", Vector3.new(1.5, 1.5, 0.4), along(base + Vector3.new(wx * (r + 0.05), drumH * 0.62, wz * (r + 0.05)), -wz, wx),
			Color3.fromRGB(255, 226, 150), Enum.Material.Glass)
		window.Transparency = 0.1
	end
	local turret = Instance.new("Model")
	turret.Name = "Turret"
	turret.Parent = m
	local centre = base + Vector3.new(0, drumH, 0)
	local hub = part(turret, "Hub", Vector3.new(1, 1, 1), CFrame.new(centre), shell)
	hub.Transparency = 1
	turret.PrimaryPart = hub
	local F, Y, L = Vector3.new(fx, 0, fz), Vector3.new(0, 1, 0), Vector3.new(lx, 0, lz)
	local e = math.rad(55)
	local normal = F * math.cos(e) + Y * math.sin(e)
	part(turret, "Slit", Vector3.new(1.6, 0.35, r * 1.3), CFrame.fromMatrix(centre + normal * (r - 0.05), L, normal), rgb(pal.accent2), Enum.Material.Neon)
	local t = math.rad(40)
	local axis = F * math.cos(t) + Y * math.sin(t)
	local up = Y * math.cos(t) - F * math.sin(t)
	local tube = part(turret, "Telescope", Vector3.new(9, 1.5, 1.5), CFrame.fromMatrix(centre + axis * (r - 1), axis, up), WHITE)
	tube.Shape = Enum.PartType.Cylinder
	local lens = part(turret, "Lens", Vector3.new(0.5, 1.9, 1.9), CFrame.fromMatrix(centre + axis * (r + 3.6), axis, up), BRASS)
	lens.Shape = Enum.PartType.Cylinder
	local reach = WorldKit.solidRadius(f)
	collider(m, f.id, Vector3.new(drumH + r, reach * 2, reach * 2), CFrame.new(base + Vector3.new(0, (drumH + r) / 2 - 0.3, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	m:SetAttribute("Occluder", true)
end

-- Crystal spire: three leaning Glass prisms (square shafts turned 45 degrees with
-- gabled tips) around a Neon core, on a snow mound. Leans stay inside the collision
-- radius up to head height.
B.crystal_spire = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local r, h = f.r or 3, f.h or 18
	local rand = rng(#f.id * 271 + math.floor(math.abs(f.x) * 3 + math.abs(f.z) * 5) + 7)
	local glass = rgb(pal.wall):Lerp(Color3.fromRGB(190, 240, 255), 0.5)
	ellipsoid(m, "SnowMound", Vector3.new(r * 2 + 1.4, 1.6, r * 2 + 1.4), CFrame.new(base + Vector3.new(0, 0.1, 0)), rgb(pal.ground):Lerp(WHITE, 0.55))
	local function prism(width, height, offset, lean, yaw)
		local turn = CFrame.Angles(0, yaw, 0)
		local tilt = CFrame.new(base + turn.RightVector * offset) * turn * CFrame.Angles(0, 0, -lean)
		local shaft = part(m, "Crystal", Vector3.new(width, height, width), tilt * CFrame.new(0, height / 2 - 0.4, 0) * CFrame.Angles(0, math.pi / 4, 0),
			glass, Enum.Material.Glass)
		shaft.Transparency = 0.2
		local s = width / math.sqrt(2)
		local tip = part(m, "CrystalTip", Vector3.new(width, s, s),
			tilt * CFrame.new(0, height - 0.4, 0) * CFrame.Angles(0, math.pi / 4, 0) * CFrame.Angles(math.pi / 4, 0, 0), glass:Lerp(WHITE, 0.3), Enum.Material.Glass)
		tip.Transparency = 0.15
	end
	local yaw = rand() * TAU
	prism(2.4, h - 1.2, 0, 0.04, yaw)
	prism(1.7, h * 0.55, 1.25, 0.1, yaw + 0.3)
	prism(1.4, h * 0.38, 1.3, 0.14, yaw + 2.6)
	part(m, "Core", Vector3.new(0.8, h * 0.6, 0.8), CFrame.new(base + Vector3.new(0, h * 0.35, 0)) * CFrame.Angles(0, yaw, 0),
		rgb(pal.accent2), Enum.Material.Neon)
	collider(m, f.id, Vector3.new(h, r * 2, r * 2), CFrame.new(base + Vector3.new(0, h / 2 - 0.4, 0)) * CFrame.Angles(0, 0, math.pi / 2), true)
	m:SetAttribute("Occluder", true)
end

-- Lake marker: an inlaid Neon star tile on a frost disc; "Glow" lights it.
B.lake_marker = function(m, f, def, origin, pal)
	local base = ground(def, origin, f.x, f.z)
	local r = f.r or 2
	column(m, "Frost", r * 2 + 0.6, 0.12, base + Vector3.new(0, 0.12, 0), rgb(pal.water):Lerp(WHITE, 0.55))
	local star = part(m, "Star", Vector3.new(r * 1.25, 0.12, r * 1.25), CFrame.new(base + Vector3.new(0, 0.26, 0)) * CFrame.Angles(0, math.pi / 4, 0),
		rgb(pal.accent2), Enum.Material.Neon)
	star.Transparency = 0.55
	m:SetAttribute("Radius", r)
end

---------------------------------------------------------------- risk (2026-12-18)
-- Themes: bright rim stripe, dark stripe, void and mist colours per chasm theme.
local RISK_THEMES = {
	sinkhole = {bright = Color3.fromRGB(255, 214, 72), dark = Color3.fromRGB(92, 60, 48), void = Color3.fromRGB(26, 20, 30),
		mist = Color3.fromRGB(196, 176, 255), neon = true},
	rift = {bright = Color3.fromRGB(84, 236, 214), dark = Color3.fromRGB(120, 62, 52), void = Color3.fromRGB(28, 18, 24),
		mist = Color3.fromRGB(255, 150, 120), neon = true},
	ice = {bright = Color3.fromRGB(210, 246, 255), dark = Color3.fromRGB(96, 110, 196), void = Color3.fromRGB(10, 16, 44),
		mist = Color3.fromRGB(170, 220, 255), neon = false}, -- Aurora's Neon budget is spent: bright ice, no Neon
}
WorldKit.RISK_THEMES = RISK_THEMES

local function chasmOf(def, id)
	for _, h in ipairs(GroundMap.chasms(def)) do if h.id == id then return h end end
	return nil
end

-- One rim stripe tile lying on the ground at arena (x, z), long side along (tx, tz).
local function stripe(m, def, origin, x, z, tx, tz, length, bright, theme, index)
	local y = GroundMap.baseSurface(def, x, z)
	local color = if bright then theme.bright else theme.dark
	local material = if bright and theme.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	local p = part(m, if bright then "RimGlow" else "RimDark", Vector3.new(length, 0.5, 1.3),
		along(origin + Vector3.new(x, y + 0.12, z), tx, tz), color, material)
	p.CastShadow = false
	p:SetAttribute("Stripe", index)
	return p
end

-- Warning post: a short striped pole with a bright cap (seen from 60 studs).
local function warnPost(m, def, origin, x, z, theme)
	local base = ground(def, origin, x, z)
	column(m, "WarnPost", 0.6, 3.4, base - Vector3.new(0, 0.2, 0), WHITE)
	column(m, "WarnBand", 0.7, 0.8, base + Vector3.new(0, 1.6, 0), theme.dark)
	ellipsoid(m, "WarnCap", Vector3.new(1.2, 1.2, 1.2), CFrame.new(base + Vector3.new(0, 3.4, 0)), theme.bright)
end

-- Chasm: GroundMap carves the Terrain hole (WorldKit.carveTerrain); here the readable
-- dressing: alternating bright/dark rim stripes on the edge, four warning posts, a
-- dark walkable void floor (a safety net; the server catches the fall above it), a
-- low-rate mist emitter, and the glowing checkpoint pad on the safe side. Nothing
-- collides at the rim: no invisible walls, no lips to snag on.
B.chasm = function(m, f, def, origin, _pal)
	local h = chasmOf(def, f.id)
	if not h then return end
	local theme = RISK_THEMES[f.theme or ""] or RISK_THEMES.sinkhole
	local index = 0
	local floorY = h.floor
	local floor
	if h.points then
		-- Band: stripes down both long sides and round each rounded end.
		local pts = h.points
		for i = 1, #pts - 1 do
			local a, b = pts[i], pts[i + 1]
			local dx, dz = b[1] - a[1], b[2] - a[2]
			local len = math.sqrt(dx * dx + dz * dz)
			local tx, tz = dx / len, dz / len
			local n = math.max(2, math.floor(len / 2.3 + 0.5))
			for _, side in ipairs({1, -1}) do
				local nx, nz = -tz * side, tx * side
				for k = 0, n - 1 do
					local s = (k + 0.5) / n * len
					index += 1
					stripe(m, def, origin, a[1] + tx * s + nx * (h.half + 0.55), a[2] + tz * s + nz * (h.half + 0.55), tx, tz, len / n - 0.1,
						index % 2 == 0, theme, index)
				end
			end
			local mid = Vector3.new((a[1] + b[1]) / 2, floorY - 0.2, (a[2] + b[2]) / 2)
			floor = walkable(part(m, "VoidFloor", Vector3.new(len + h.half * 2, 1, h.half * 2), along(origin + mid, tx, tz), theme.void, nil, true))
		end
		for e, q in ipairs({pts[1], pts[#pts]}) do
			local o = if e == 1 then pts[2] else pts[#pts - 1]
			local ax = math.atan2(q[2] - o[2], q[1] - o[1])
			for k = -2, 2 do
				local ang = ax + k * math.pi / 5
				local rr = h.half + 0.55
				index += 1
				stripe(m, def, origin, q[1] + math.cos(ang) * rr, q[2] + math.sin(ang) * rr, -math.sin(ang), math.cos(ang),
					rr * math.pi / 5 - 0.1, index % 2 == 0, theme, index)
			end
		end
		local a, b = pts[1], pts[#pts]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local len = math.sqrt(dx * dx + dz * dz)
		local nx, nz = -dz / len, dx / len
		for _, at in ipairs({{a[1], a[2], 1}, {b[1], b[2], -1}}) do
			for _, side in ipairs({1, -1}) do
				warnPost(m, def, origin, at[1] - dx / len * 2 * at[3] + nx * side * (h.half + 2.2),
					at[2] - dz / len * 2 * at[3] + nz * side * (h.half + 2.2), theme)
			end
		end
	else
		local n = math.max(12, math.floor(TAU * (h.r + 0.55) / 2.3 / 2 + 0.5) * 2)
		for k = 0, n - 1 do
			local ang = (k + 0.5) / n * TAU
			index += 1
			stripe(m, def, origin, h.x + math.cos(ang) * (h.r + 0.55), h.z + math.sin(ang) * (h.r + 0.55), -math.sin(ang), math.cos(ang),
				TAU * (h.r + 0.55) / n - 0.08, k % 2 == 0, theme, index)
		end
		for k = 0, 3 do
			local ang = k * TAU / 4 + math.pi / 4
			warnPost(m, def, origin, h.x + math.cos(ang) * (h.r + 2.4), h.z + math.sin(ang) * (h.r + 2.4), theme)
		end
		floor = column(m, "VoidFloor", h.r * 2, 1, origin + Vector3.new(h.x, floorY - 0.7, h.z), theme.void, nil, true)
		walkable(floor)
	end
	if floor then
		local mist = Instance.new("ParticleEmitter")
		mist.Name = "Mist"
		mist.Color = ColorSequence.new(theme.mist)
		mist.LightEmission = 0.3
		mist.Rate = 3 -- bounded: ~9 puffs alive
		mist.Lifetime = NumberRange.new(2.5, 3.5)
		mist.Speed = NumberRange.new(2, 3.5)
		mist.SpreadAngle = Vector2.new(12, 12)
		mist.Size = NumberSequence.new({NumberSequenceKeypoint.new(0, 3), NumberSequenceKeypoint.new(1, 6)})
		mist.Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.4, 0.75), NumberSequenceKeypoint.new(1, 1)})
		mist.EmissionDirection = Enum.NormalId.Top
		mist.Parent = floor
	end
	-- Checkpoint pad(s): where a faller pops back up.
	for i, cp in ipairs(h.checkpoints) do
		local base = ground(def, origin, cp.x, cp.z)
		local ring = column(m, "PadRing", 5.6, 0.18, base - Vector3.new(0, 0.02, 0), theme.bright,
			if theme.neon or i == 1 then Enum.Material.Neon else nil)
		ring.Transparency = 0.25
		column(m, "PadStone", 4.4, 0.24, base - Vector3.new(0, 0.02, 0), WHITE:Lerp(theme.bright, 0.25))
		local towards = Vector3.new(h.cx - cp.x, 0, h.cz - cp.z)
		local away = if towards.Magnitude > 0.1 then -towards.Unit else Vector3.new(0, 0, 1)
		part(m, "PadArrow", Vector3.new(1.6, 0.12, 0.7), along(base + Vector3.new(0, 0.24, 0) + away * 0.6, away.X, away.Z), INK:Lerp(theme.dark, 0.4))
		m:SetAttribute("Checkpoint" .. i, base)
	end
	m:SetAttribute("Rim", h.rim)
	m:SetAttribute("Floor", h.floor)
	m:SetAttribute("Theme", f.theme or "sinkhole")
	m:SetAttribute("Occluder", false)
end

-- Obstacle body frame: X along the track, Y up (rolling about the track normal).
function WorldKit.obstacleFrame(o, pose, origin)
	local u = Vector3.new(o.ux, 0, o.uz)
	if o.kind == "swing" then
		local cx, cz = (o.ax + o.bx) / 2, (o.az + o.bz) / 2
		return CFrame.fromMatrix(origin + Vector3.new(cx, o.g + o.pivot, cz), u, Vector3.yAxis) * CFrame.Angles(0, 0, pose.swing)
	end
	return CFrame.fromMatrix(origin + Vector3.new(pose.x, pose.y, pose.z), u, Vector3.yAxis) * CFrame.Angles(0, 0, -pose.roll)
end

local function obstacleOf(def, id)
	for _, o in ipairs(Risk.obstacles(def)) do if o.id == id then return o end end
	return nil
end

-- A visible track: a worn strip, two edge rails and an end post at each end.
-- Crumbling crossing: cracked stone slabs bridging a band chasm at rim height (the
-- walkable parts Slab1..n, each with a darker Crack inlay as a child), flush stone
-- landings on both rims and a warning post at each corner. Main drops a slab 0.6 s
-- after a player steps on it (Risk.crumbleStep: CanCollide off, hidden) and
-- restores it 4 s later; RiskFx shakes it while its Crumble attribute is "shake".
local CRUMBLE_STONE = Color3.fromRGB(184, 136, 104)
B.crumble = function(m, f, def, origin, _pal)
	local d
	for _, c in ipairs(GroundMap.crossings(def)) do
		if c.id == f.id then d = c end
	end
	if not d then return end
	local theme = RISK_THEMES[f.theme or ""] or RISK_THEMES.rift
	local u = Vector3.new(d.ux, 0, d.uz)
	local side = Vector3.new(-d.uz, 0, d.ux)
	local start = Vector3.new(d.ax, 0, d.az)
	local seg = d.len / d.tiles
	for i = 1, d.tiles do
		local mid = start + u * (seg * (i - 0.5))
		local cf = along(origin + mid + Vector3.new(0, d.y - 0.6, 0), u.X, u.Z)
		local slab = part(m, "Slab" .. i, Vector3.new(seg - 0.18, 1.2, d.half * 2), cf,
			if i % 2 == 0 then CRUMBLE_STONE else CRUMBLE_STONE:Lerp(theme.dark, 0.2), Enum.Material.Slate, true)
		slab:SetAttribute("Walkable", true)
		slab:SetAttribute("Slab", i)
		slab:SetAttribute("Crumble", "solid")
		local crack = part(slab, "Crack", Vector3.new(seg * 0.75, 0.06, 0.3),
			cf * CFrame.new(0, 0.62, 0) * CFrame.Angles(0, if i % 2 == 0 then 0.5 else -0.5, 0), theme.dark, Enum.Material.SmoothPlastic)
		crack.CastShadow = false
	end
	for _, e in ipairs({0, 1}) do
		local endAt = start + u * (d.len * e)
		local land = endAt + u * (if e == 0 then -1.1 else 1.1)
		local landing = part(m, "Landing", Vector3.new(2.2, 0.3, d.half * 2 + 0.8),
			along(origin + land + Vector3.new(0, GroundMap.baseSurface(def, land.X, land.Z) + 0.08, 0), u.X, u.Z), CRUMBLE_STONE, Enum.Material.Slate)
		landing.CastShadow = false
		for _, sign in ipairs({1, -1}) do
			local post = land + side * sign * (d.half + 0.9)
			warnPost(m, def, origin, post.X, post.Z, theme)
		end
	end
	m:SetAttribute("Tiles", d.tiles)
	m:SetAttribute("Occluder", false)
end

local function obstacleTrack(m, def, origin, o, strip, rail, post)
	local u = Vector3.new(o.ux, 0, o.uz)
	local n = Vector3.new(-o.uz, 0, o.ux)
	local mid = Vector3.new((o.ax + o.bx) / 2, 0, (o.az + o.bz) / 2)
	local y = GroundMap.baseSurface(def, mid.X, mid.Z)
	local width = o.r * 2 + 1.4
	local track = part(m, "Track", Vector3.new(o.len + o.r * 2, 0.16, width), along(origin + mid + Vector3.new(0, y + 0.06, 0), u.X, u.Z), strip)
	track.CastShadow = false
	for _, side in ipairs({1, -1}) do
		local r = part(m, "Rail", Vector3.new(o.len + o.r * 2, 0.32, 0.4),
			along(origin + mid + n * side * (width / 2 + 0.2) + Vector3.new(0, y + 0.14, 0), u.X, u.Z), rail)
		r.CastShadow = false
	end
	for _, e in ipairs({-1, 1}) do
		local at = mid + u * e * (o.len / 2 + o.r + 0.9)
		column(m, "EndPost", 1, 2.6, ground(def, origin, at.X, at.Z) - Vector3.new(0, 0.2, 0), post)
		ellipsoid(m, "EndCap", Vector3.new(1.3, 0.8, 1.3), CFrame.new(ground(def, origin, at.X, at.Z) + Vector3.new(0, 2.5, 0)), rail)
	end
end

-- Roller: a hay bale (Meadow) or boulder (Canyon) rolling to and fro along a visible
-- track. The body never collides (the server hit-tests Risk.pose); the client poses
-- it every frame from the shared arena clock.
B.roller = function(m, f, def, origin, pal)
	local o = obstacleOf(def, f.id)
	if not o then return end
	local hay = f.theme == "hay"
	obstacleTrack(m, def, origin, o,
		if hay then Color3.fromRGB(214, 186, 120) else rgb(pal.groundDark):Lerp(INK, 0.25),
		if hay then Color3.fromRGB(255, 150, 90) else rgb(pal.accent),
		if hay then Color3.fromRGB(150, 104, 84) else rgb(pal.wall))
	local body = Instance.new("Model")
	body.Name = "Body"
	local pivot = part(body, "Pivot", Vector3.new(0.2, 0.2, 0.2), CFrame.new(), WHITE)
	pivot.Transparency = 1
	if hay then
		local core = part(body, "Bale", Vector3.new(o.r * 1.7, o.r * 2, o.r * 2), CFrame.Angles(0, math.pi / 2, 0), Color3.fromRGB(238, 204, 112), Enum.Material.Fabric)
		core.Shape = Enum.PartType.Cylinder
		for _, s in ipairs({-0.45, 0.45}) do
			local strap = part(body, "Strap", Vector3.new(0.3, o.r * 2 + 0.12, o.r * 2 + 0.12), CFrame.new(0, 0, s * o.r) * CFrame.Angles(0, math.pi / 2, 0),
				Color3.fromRGB(255, 120, 110))
			strap.Shape = Enum.PartType.Cylinder
		end
		local face = part(body, "Swirl", Vector3.new(0.2, o.r * 1.2, o.r * 1.2), CFrame.new(0, 0, o.r * 0.86) * CFrame.Angles(0, math.pi / 2, 0),
			Color3.fromRGB(214, 170, 84), Enum.Material.Fabric)
		face.Shape = Enum.PartType.Cylinder
	else
		ellipsoid(body, "Boulder", Vector3.new(o.r * 2, o.r * 2, o.r * 2), CFrame.new(), rgb(pal.wall):Lerp(INK, 0.15), Enum.Material.Slate)
		ellipsoid(body, "Lump", Vector3.new(o.r * 1.1, o.r * 0.9, o.r * 1.2), CFrame.new(o.r * 0.55, o.r * 0.4, 0.2), rgb(pal.wall))
		ellipsoid(body, "Band", Vector3.new(o.r * 2.05, o.r * 0.5, o.r * 2.05), CFrame.Angles(0.4, 0, 0.3), rgb(pal.accent))
	end
	body.PrimaryPart = pivot
	body:PivotTo(WorldKit.obstacleFrame(o, Risk.pose(o, 0), origin))
	body.Parent = m
	m:SetAttribute("Radius", o.r)
	m:SetAttribute("Period", o.period)
	m:SetAttribute("Occluder", false)
end

-- Swing: a lantern on a rod swinging from a gantry; a painted arc mark on the ice
-- shows its path. Low only mid-arc (Risk.pose); client-posed, server hit-tested.
B.swing = function(m, f, def, origin, pal)
	local o = obstacleOf(def, f.id)
	if not o then return end
	local u = Vector3.new(o.ux, 0, o.uz)
	local n = Vector3.new(-o.uz, 0, o.ux)
	local mid = Vector3.new((o.ax + o.bx) / 2, 0, (o.az + o.bz) / 2)
	local y = GroundMap.baseSurface(def, mid.X, mid.Z)
	local mark = part(m, "ArcMark", Vector3.new(o.len, 0.14, o.r * 2 + 1.2), along(origin + mid + Vector3.new(0, y + 0.06, 0), u.X, u.Z),
		rgb(pal.accent2):Lerp(WHITE, 0.35))
	mark.Transparency = 0.35
	mark.CastShadow = false
	for _, side in ipairs({1, -1}) do
		local at = mid + n * side * 3.4
		column(m, "GantryPost", 0.9, o.pivot + 0.8, ground(def, origin, at.X, at.Z) - Vector3.new(0, 0.2, 0), BRASS:Lerp(INK, 0.2))
	end
	part(m, "GantryBar", Vector3.new(0.8, 0.8, 7.6), along(origin + mid + Vector3.new(0, o.g + o.pivot + 0.3, 0), u.X, u.Z), BRASS)
	local body = Instance.new("Model")
	body.Name = "Body"
	local hinge = part(body, "Hinge", Vector3.new(0.6, 0.6, 0.6), CFrame.new(), BRASS)
	part(body, "Rod", Vector3.new(0.25, o.length - o.r, 0.25), CFrame.new(0, -(o.length - o.r) / 2, 0), BRASS:Lerp(INK, 0.3))
	local glass = part(body, "Lantern", Vector3.new(o.r * 1.6, o.r * 2, o.r * 1.6), CFrame.new(0, -o.length, 0), rgb(pal.water):Lerp(WHITE, 0.5), Enum.Material.Glass)
	glass.Transparency = 0.35
	ellipsoid(body, "Flame", Vector3.new(o.r, o.r * 1.2, o.r), CFrame.new(0, -o.length, 0), rgb(pal.accent2), Enum.Material.Neon)
	part(body, "Cap", Vector3.new(o.r * 1.9, 0.4, o.r * 1.9), CFrame.new(0, -o.length + o.r + 0.2, 0), BRASS)
	local light = Instance.new("PointLight")
	light.Range = 14
	light.Brightness = 1.2
	light.Color = rgb(pal.accent2)
	light.Parent = glass
	body.PrimaryPart = hinge
	body:PivotTo(WorldKit.obstacleFrame(o, Risk.pose(o, 0), origin))
	body.Parent = m
	m:SetAttribute("Radius", o.r)
	m:SetAttribute("Period", o.period)
	m:SetAttribute("Occluder", false)
end

---------------------------------------------------------------- elevation pieces
-- Ramp or stairs up to a plateau: an exact walkable slope collider (GroundMap's
-- linear ramp), a visible slab on stepped footings (or ~1-stud steps), and a flat
-- landing over the Terrain's eroded edge inside the plateau mouth.
function WorldKit.ramp(parent, r, def, origin, _pal)
	local m = Instance.new("Model")
	m.Name = r.id
	m:SetAttribute("FeatureType", if r.stairs then "stairs" else "ramp")
	m:SetAttribute("Plateau", r.plateau)
	m:SetAttribute("Walkable", true)
	m.Parent = parent
	local bands = stoneBands(def)
	local rise = r.y1 - r.y0
	local slope = rise / r.len
	local function at(s, y) return origin + Vector3.new(r.ax + r.ux * s, y, r.az + r.uz * s) end
	local s0, s1 = -1.2, r.len + 0.15
	local p0, p1 = at(s0, r.y0 + slope * s0), at(s1, r.y0 + slope * s1)
	local xAxis = (p1 - p0).Unit
	local zAxis = Vector3.new(-r.uz, 0, r.ux)
	local yAxis = zAxis:Cross(xAxis)
	local thickness = 1.6
	local slabCF = CFrame.fromMatrix((p0 + p1) / 2 - yAxis * (thickness / 2), xAxis, yAxis)
	local slabSize = Vector3.new((p1 - p0).Magnitude, thickness, r.width)
	walkable(collider(m, r.id, slabSize, slabCF))
	if r.stairs then
		local steps = math.max(2, math.ceil(rise))
		local run = r.len / steps
		for k = 1, steps do
			local top = r.y0 + rise * (k - 0.5) / steps
			local bottom = r.y0 - 1
			part(m, "Step", Vector3.new(run + 0.05, top - bottom, r.width), along(at((k - 0.5) * run, (top + bottom) / 2), r.ux, r.uz),
				if k % 2 == 0 then bands[1] else bands[3])
		end
	else
		part(m, "Ramp", slabSize, slabCF, bands[3])
		local n = math.max(2, math.ceil(rise / 2))
		for k = 1, n - 1 do
			local sa, sb = r.len * k / n, r.len * (k + 1) / n
			local top = r.y0 + slope * sa - 0.1
			local bottom = r.y0 - 1.2
			part(m, "Footing", Vector3.new(sb - sa + 0.05, top - bottom, r.width - 0.4), along(at((sa + sb) / 2, (top + bottom) / 2), r.ux, r.uz),
				if k % 2 == 0 then bands[2] else bands[4])
		end
	end
	local depth = GroundMap.CLIFF_DEPTH + 0.5
	local top, bottom = r.y1, r.y0 - 1.2
	local landCF = along(at(r.len + depth / 2, (top + bottom) / 2), r.ux, r.uz)
	part(m, "Landing", Vector3.new(depth, top - bottom, r.width + 1), landCF, bands[1])
	walkable(collider(m, r.id, Vector3.new(depth, top - bottom, r.width + 1), landCF))
	return m
end

-- The Arch (a bridge): a stone deck at y with teal seams and thick haunches where it
-- springs from its ends; the middle stays clear `clearance` studs above the lane.
-- Occluder: the deck fades while it hides the local player (Decor).
function WorldKit.bridge(parent, d, def, origin, _pal)
	local m = Instance.new("Model")
	m.Name = d.id
	m:SetAttribute("FeatureType", "bridge")
	m:SetAttribute("Occluder", true)
	m:SetAttribute("Walkable", true)
	m:SetAttribute("Top", d.y)
	m:SetAttribute("Clearance", d.clearance)
	m.Parent = parent
	local bands, seam = stoneBands(def), seamColor(def)
	local extend, thickness = 1.5, 2
	local length = d.len + extend * 2
	local mid = origin + Vector3.new((d.ax + d.bx) / 2, d.y - thickness / 2, (d.az + d.bz) / 2)
	local deckCF = along(mid, d.ux, d.uz)
	part(m, "Deck", Vector3.new(length, thickness - 0.4, d.width), deckCF * CFrame.new(0, -0.2, 0), bands[2])
	part(m, "DeckTop", Vector3.new(length, 0.4, d.width), deckCF * CFrame.new(0, thickness / 2 - 0.2, 0), bands[3])
	for _, side in ipairs({-1, 1}) do
		part(m, "Seam", Vector3.new(length, 0.5, 0.3), deckCF * CFrame.new(0, -0.3, side * (d.width / 2 + 0.1)), seam)
	end
	walkable(collider(m, d.id, Vector3.new(length, thickness, d.width), deckCF))
	local underside = d.y - thickness
	local function haunch(s0, s1, bottom)
		local s = (s0 + s1) / 2
		local cf = along(origin + Vector3.new(d.ax + d.ux * s, (underside + bottom) / 2, d.az + d.uz * s), d.ux, d.uz)
		local size = Vector3.new(s1 - s0, underside - bottom, d.width - 0.4)
		part(m, "Haunch", size, cf, bands[1])
		collider(m, d.id, size, cf)
	end
	local a, b = math.min(4, d.len * 0.2), math.min(5.5, d.len * 0.3)
	haunch(-extend, a, underside - 3.5)
	haunch(a, b, underside - 1.2)
	haunch(d.len - b, d.len - a, underside - 1.2)
	haunch(d.len - a, d.len + extend, underside - 3.5)
	return m
end

-- Plateaus (cliff faces not traced by a cliff_line feature, generic buttes), their
-- ramps and stairs, and bridges.
function WorldKit.elevation(arena, def, origin, pal)
	local elevation = GroundMap.elevation(def)
	if elevation.none then return end
	for _, p in ipairs(elevation.plateaus) do
		local m = Instance.new("Model")
		m.Name = p.id
		m:SetAttribute("FeatureType", "plateau")
		m:SetAttribute("Top", p.y)
		m:SetAttribute("Cliff", p.cliff)
		m:SetAttribute("Walkable", true)
		m.Parent = arena
		if p.cliff and p.ext then
			buildCliffs(m, p.id, def, origin)
		elseif p.cliff and p.circle then
			local traced = false
			for _, f in ipairs(def.features) do
				if f.type == "cliff_circle" and math.abs(f.x - p.circle.x) < 1.5 and math.abs(f.z - p.circle.z) < 1.5 then traced = true end
			end
			if not traced then B.cliff_circle(m, {id = p.id, x = p.circle.x, z = p.circle.z, r = p.circle.r, h = p.y}, def, origin, pal) end
		end
		for _, r in ipairs(p.ramps) do WorldKit.ramp(arena, r, def, origin, pal) end
		task.wait()
	end
	for _, d in ipairs(elevation.decks) do WorldKit.bridge(arena, d, def, origin, pal) end
end

-- Upright bank ring: 12 segments (inner diameter 10) on two posts, facing +z.
function WorldKit.bankRing(parent, ring, def, origin, pal)
	local m = Instance.new("Model")
	m.Name = ring.id
	m:SetAttribute("FeatureType", "bank_ring")
	m:SetAttribute("Radius", ring.r)
	m.Parent = parent
	local base = ground(def, origin, ring.x, ring.z)
	local center = base + Vector3.new(0, 6.2, 0)
	local radius = (ring.r or 5) + 0.55
	local segment = 2 * radius * math.sin(math.pi / 12) + 0.3
	for k = 0, 11 do
		local a = k * TAU / 12
		local cf = CFrame.new(center + Vector3.new(math.cos(a) * radius, math.sin(a) * radius, 0)) * CFrame.Angles(0, 0, a + math.pi / 2)
		part(m, "RingSegment", Vector3.new(segment, 1.1, 1.1), cf, if k % 2 == 0 then GOLD else rgb(pal.accent):Lerp(WHITE, 0.3),
			if k % 2 == 0 then Enum.Material.Neon else Enum.Material.SmoothPlastic)
	end
	for _, s in ipairs({-1, 1}) do
		column(m, "Post", 1.4, 2.4, base + Vector3.new(s * 3.4, 0, 0), WHITE)
	end
	local label = Instance.new("BillboardGui")
	label.Name = "BankLabel"; label.Size = UDim2.fromOffset(120, 30); label.StudsOffsetWorldSpace = Vector3.new(0, radius + 2.4, 0)
	label.MaxDistance = 120; label.LightInfluence = 0
	label.Parent = m:FindFirstChild("RingSegment")
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1); text.BackgroundTransparency = 1; text.Font = Enum.Font.BuilderSansExtraBold
	text.TextScaled = true; text.Text = "BANK"; text.TextColor3 = GOLD; text.TextStrokeColor3 = INK; text.TextStrokeTransparency = 0.2
	text.Parent = label
	return m, center
end

-- 3.5-stud flowering hedge along the bounds ring, with one collision slab per edge.
-- The slab is taller than the hedge so a jump can't leave the arena; the hedge
-- itself is the visible boundary (no unexplained invisible wall in open ground).
function WorldKit.hedge(parent, def, origin, pal)
	local m = Instance.new("Model")
	m.Name = "boundary_hedge"
	m:SetAttribute("FeatureType", "boundary")
	m:SetAttribute("Occluder", true)
	m:SetAttribute("Pinch", true)
	m.Parent = parent
	local r = rng(5)
	local poly = def.bounds
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		local pa, pb = Vector3.new(a[1], 0, a[2]), Vector3.new(b[1], 0, b[2])
		local length = (pb - pa).Magnitude
		local n = math.ceil(length / 7)
		for k = 0, n - 1 do
			local p = pa + (pb - pa) * ((k + 0.5) / n)
			local y = GroundMap.surface(def, p.X, p.Z)
			local h = 3.5 + r() * 0.6
			ellipsoid(m, "Hedge", Vector3.new(length / n + 2.2, h, 5.2),
				CFrame.lookAt(origin + Vector3.new(p.X, y + h / 2 - 0.3, p.Z), origin + Vector3.new(pb.X, y + h / 2 - 0.3, pb.Z)) * CFrame.Angles(0, math.pi / 2, 0),
				Color3.fromRGB(52, 150, 100):Lerp(Color3.fromRGB(80, 184, 116), r()))
			if k % 2 == 0 then
				ellipsoid(m, "Blossom", Vector3.new(0.9, 0.9, 0.9), CFrame.new(origin + Vector3.new(p.X + (r() - 0.5) * 3, y + h, p.Z + (r() - 0.5) * 2)),
					if r() < 0.5 then rgb(pal.accent2) else WHITE)
			end
		end
		local mid = (pa + pb) / 2
		local y = GroundMap.surface(def, mid.X, mid.Z)
		collider(m, "boundary", Vector3.new(2, 14, length + 2),
			CFrame.lookAt(origin + Vector3.new(mid.X, y + 6, mid.Z), origin + Vector3.new(pb.X, y + 6, pb.Z)))
	end
	return m
end

-- One collision slab per bounds edge, from below the lowest ground along the edge to
-- 13 studs above the highest (edges that run past a plateau span both levels).
local function boundaryCollider(m, def, origin, a, b)
	local pa, pb = Vector3.new(a[1], 0, a[2]), Vector3.new(b[1], 0, b[2])
	local length = (pb - pa).Magnitude
	local lo, hi = math.huge, -math.huge
	local steps = math.max(2, math.ceil(length / 2))
	for k = 0, steps do
		local p = pa + (pb - pa) * (k / steps)
		local y = GroundMap.surface(def, p.X, p.Z)
		lo, hi = math.min(lo, y), math.max(hi, y)
	end
	local mid = (pa + pb) / 2
	local bottom, top = lo - 1, hi + 13
	collider(m, "boundary", Vector3.new(2, top - bottom, length + 2),
		CFrame.lookAt(origin + Vector3.new(mid.X, (top + bottom) / 2, mid.Z), origin + Vector3.new(pb.X, (top + bottom) / 2, pb.Z)))
end

local function boundaryModel(parent, name)
	local m = Instance.new("Model")
	m.Name = name
	m:SetAttribute("FeatureType", "boundary")
	m:SetAttribute("Occluder", true)
	m:SetAttribute("Pinch", true)
	m.Parent = parent
	return m
end

-- Fizz Canyon: banded sandstone cliffs with teal seams standing just outside the
-- bounds: 14-20 studs on the far (north, east, west) sides, low rim rocks on the
-- south-facing edges where the default chase camera sits outside the wall, and
-- hedge-low within 30 studs of the spawn. Tall blocks fade as occluders.
function WorldKit.boundaryCliffs(parent, def, origin, _pal)
	local m = boundaryModel(parent, "boundary_cliffs")
	local r = rng(7)
	local bands, seam = stoneBands(def), seamColor(def)
	local poly = def.bounds
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local length = math.sqrt(dx * dx + dz * dz)
		local ux, uz = dx / length, dz / length
		local nx, nz = -uz, ux
		if GroundMap.inPolygon(poly, (a[1] + b[1]) / 2 + nx * 0.5, (a[2] + b[2]) / 2 + nz * 0.5) then nx, nz = -nx, -nz end
		local n = math.max(1, math.ceil(length / 8))
		local depth = 4.5
		for k = 0, n - 1 do
			local t = (k + 0.5) / n
			local px, pz = a[1] + dx * t, a[2] + dz * t
			local y = GroundMap.surface(def, px - nx, pz - nz)
			local nearSpawn = (px - def.spawn.x) ^ 2 + (pz - def.spawn.z) ^ 2 < 30 * 30
			local cameraSide = nz > 0.35 -- the spawn faces north: the camera sits south
			local h = if nearSpawn then 3.2 + r() * 0.5 elseif cameraSide then 4.2 + r() * 1.3
				elseif k % 4 == 1 then 17 + r() * 3 else 14 + r() * 2.5
			part(m, "Cliff", Vector3.new(length / n + 0.4, h + 1.2, depth),
				along(origin + Vector3.new(px + nx * (depth / 2 - 0.75), y + (h - 1.2) / 2, pz + nz * (depth / 2 - 0.75)), ux, uz),
				bands[(k + i) % #bands + 1]:Lerp(WHITE, r() * 0.08))
			if not nearSpawn and k % 2 == 0 then
				part(m, "Seam", Vector3.new(length / n + 0.4, 0.6, 0.3), along(origin + Vector3.new(px - nx * 0.85, y + h * 0.45, pz - nz * 0.85), ux, uz), seam)
			end
		end
		boundaryCollider(m, def, origin, a, b)
	end
	return m
end

-- Aurora Arcade: a snowbank berm (hedge height) along the bounds and a ring of 24
-- arcade-marquee lanterns at equal spacing. Even bulbs are Neon, odd ones plain;
-- the client swaps the halves for a slow marquee chase (static in reduced motion).
function WorldKit.boundaryBerm(parent, def, origin, pal)
	local m = boundaryModel(parent, "boundary_berm")
	local r = rng(9)
	local snow, shade = rgb(pal.ground):Lerp(WHITE, 0.55), rgb(pal.ground):Lerp(rgb(pal.groundDark), 0.12)
	local poly = def.bounds
	local perimeter = 0
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		local pa, pb = Vector3.new(a[1], 0, a[2]), Vector3.new(b[1], 0, b[2])
		local length = (pb - pa).Magnitude
		perimeter += length
		local n = math.ceil(length / 7)
		for k = 0, n - 1 do
			local p = pa + (pb - pa) * ((k + 0.5) / n)
			local y = GroundMap.surface(def, p.X, p.Z)
			local h = 3.3 + r() * 0.6
			ellipsoid(m, "Berm", Vector3.new(length / n + 2.4, h, 5.6),
				CFrame.lookAt(origin + Vector3.new(p.X, y + h / 2 - 0.4, p.Z), origin + Vector3.new(pb.X, y + h / 2 - 0.4, pb.Z)) * CFrame.Angles(0, math.pi / 2, 0),
				snow:Lerp(shade, r() * 0.6))
			if k % 2 == 0 then
				ellipsoid(m, "Drift", Vector3.new(2.2, 1.1, 2), CFrame.new(origin + Vector3.new(p.X + (r() - 0.5) * 3, y + h - 0.5, p.Z + (r() - 0.5) * 2)), WHITE)
			end
		end
		boundaryCollider(m, def, origin, a, b)
	end
	local count = 24
	local spacing = perimeter / count
	local walked, nextAt, index = 0, spacing / 2, 0
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local length = math.sqrt(dx * dx + dz * dz)
		while index < count and nextAt <= walked + length do
			local t = (nextAt - walked) / length
			local px, pz = a[1] + dx * t, a[2] + dz * t
			local y = GroundMap.surface(def, px, pz)
			local lamp = Instance.new("Model")
			lamp.Name = "Marquee"
			lamp:SetAttribute("Index", index)
			lamp.Parent = m
			column(lamp, "Post", 0.7, 4.6, origin + Vector3.new(px, y, pz), BRASS)
			local bulb = ellipsoid(lamp, "Bulb", Vector3.new(1.7, 2.1, 1.7), CFrame.new(origin + Vector3.new(px, y + 5.4, pz)),
				if index % 2 == 0 then rgb(pal.accent) else rgb(pal.accent2), if index % 2 == 0 then Enum.Material.Neon else Enum.Material.SmoothPlastic)
			bulb.CastShadow = false
			column(lamp, "Hood", 1.3, 0.5, origin + Vector3.new(px, y + 6.4, pz), BRASS)
			index += 1
			nextAt += spacing
		end
		walked += length
	end
	return m
end

-- Boundary art per arena (the Meadow keeps its hedge).
WorldKit.BOUNDARY = {canyon = WorldKit.boundaryCliffs, aurora = WorldKit.boundaryBerm}

---------------------------------------------------------------- terrain
-- Terrain material colours are global to the whole Terrain, so each arena carves
-- with its own materials. Shared materials let the last arena carved recolour
-- the others: the 2026-12-14 Studio play test showed the meadow in aurora's pale
-- lavender. Water colour is global too; it follows WATER_ARENA's palette.
-- Roles: ground, rim (outside the bounds), path (trail / painted lanes: THE RUN, the
-- wind lanes), bed (pond floor; arenas without water have none), flats (Canyon sand
-- flats, pale sand) and ice (Aurora frost lake).
local TERRAIN_MATERIALS = {
	meadow = {ground = Enum.Material.Grass, rim = Enum.Material.LeafyGrass, path = Enum.Material.Sand, bed = Enum.Material.Mud},
	canyon = {ground = Enum.Material.Sandstone, rim = Enum.Material.Rock, path = Enum.Material.Ground, flats = Enum.Material.Salt},
	aurora = {ground = Enum.Material.Snow, rim = Enum.Material.Slate, path = Enum.Material.Limestone, ice = Enum.Material.Ice},
}
WorldKit.TERRAIN_MATERIALS = TERRAIN_MATERIALS
WorldKit.WATER_ARENA = "meadow"

-- Colour of the extra roles (the three base roles use palette ground/groundDark/path).
function WorldKit.roleColor(def, role)
	local pal = def.palette
	if role == "flats" then return rgb(pal.ground):Lerp(WHITE, 0.5) end
	if role == "ice" then return rgb(pal.water) end
	return nil
end

-- Carves the arena's ground, hills, water basins, plateaus, trail, painted lanes and
-- rim into Terrain from GroundMap.terrainSurface. Clears only the arena's own region
-- first. Yields every `yieldEvery` operations so server start stays responsive.
-- Every fill sits GroundMap.TERRAIN_LIFT lower than the surface it stands for (see
-- GroundMap). The base slab tops out at the map's zero level, which the dip carving
-- assumes. Cliff plateau tops are carved only where a whole cell is on them; the
-- cliff face parts cover that edge (and buttes and ramps are parts only).
function WorldKit.carveTerrain(terrain, def, origin, palette, yieldEvery)
	yieldEvery = yieldEvery or 250
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(def.bounds) do
		minX, maxX = math.min(minX, p[1]), math.max(maxX, p[1])
		minZ, maxZ = math.min(minZ, p[2]), math.max(maxZ, p[2])
	end
	local cell = GroundMap.CELL
	minX, maxX = math.floor((minX - 24) / cell) * cell, math.ceil((maxX + 24) / cell) * cell
	minZ, maxZ = math.floor((minZ - 24) / cell) * cell, math.ceil((maxZ + 24) / cell) * cell
	local width, depth = maxX - minX, maxZ - minZ
	local center = origin + Vector3.new((minX + maxX) / 2, 0, (minZ + maxZ) / 2)
	local lift = GroundMap.TERRAIN_LIFT
	local ops = 0
	local function tick()
		ops += 1
		if ops % yieldEvery == 0 then task.wait() end
	end
	terrain:FillBlock(CFrame.new(center + Vector3.new(0, 8 - lift / 2, 0)), Vector3.new(width, 44 + lift, depth), Enum.Material.Air); tick()
	local mats = TERRAIN_MATERIALS[def.id] or TERRAIN_MATERIALS.meadow
	local MAT_GRASS, MAT_RIM, MAT_SAND, MAT_WATERBED = mats.ground, mats.rim, mats.path, mats.bed or mats.path
	terrain:FillBlock(CFrame.new(center + Vector3.new(0, -6 - lift, 0)), Vector3.new(width, 12, depth), MAT_GRASS); tick()
	pcall(function()
		terrain:SetMaterialColor(MAT_GRASS, rgb(palette.ground))
		terrain:SetMaterialColor(MAT_RIM, rgb(palette.groundDark))
		terrain:SetMaterialColor(MAT_SAND, rgb(palette.path))
		for _, role in ipairs({"flats", "ice"}) do
			if mats[role] then terrain:SetMaterialColor(mats[role], WorldKit.roleColor(def, role)) end
		end
		if def.id == WorldKit.WATER_ARENA then
			terrain.WaterColor = rgb(palette.water)
			terrain.WaterTransparency = 0.35
			terrain.WaterWaveSize = 0.05
		end
	end)
	local trail = GroundMap.TRAILS[def.id]
	local painted = GroundMap.LANES[def.id] ~= nil or mats.flats ~= nil or mats.ice ~= nil
	for x = minX, maxX - cell, cell do
		for z = minZ, maxZ - cell, cell do
			local cx, cz = x + cell / 2, z + cell / 2
			local h = GroundMap.terrainSurface(def, cx, cz, cell / 2)
			local water = GroundMap.waterFactor(def, cx, cz)
			local inside = GroundMap.inPolygon(def.bounds, cx, cz)
			local material = MAT_GRASS
			if not inside then material = MAT_RIM
			elseif water > 0 and water < 1 then material = MAT_SAND
			elseif water >= 1 then material = MAT_WATERBED
			elseif trail and GroundMap.polylineDistance(trail, cx, cz, false) < 3 then material = MAT_SAND
			elseif painted and math.abs(h) < 0.05 then
				-- Lower ground only: painted lanes, the sand flats, the frost lake.
				local zone = GroundMap.paintZone(def, cx, cz)
				if zone == "lane" then material = MAT_SAND
				elseif zone == "flats" and mats.flats then material = mats.flats
				elseif zone == "ice" and mats.ice then material = mats.ice end
			end
			if math.abs(h) > 0.05 or material ~= MAT_GRASS then
				local bottom = -13
				local top = math.max(h, bottom + 1)
				if h < 0 then
					terrain:FillBlock(CFrame.new(origin + Vector3.new(cx, h / 2 - lift, cz)), Vector3.new(cell, -h + 0.02, cell), Enum.Material.Air); tick()
				end
				terrain:FillBlock(CFrame.new(origin + Vector3.new(cx, (bottom + top) / 2 - lift, cz)), Vector3.new(cell, top - bottom, cell), material); tick()
				if h < GroundMap.WATER_LEVEL then
					local wTop = GroundMap.WATER_LEVEL
					terrain:FillBlock(CFrame.new(origin + Vector3.new(cx, (h + wTop) / 2 - lift, cz)), Vector3.new(cell, wTop - h, cell), Enum.Material.Water); tick()
				end
			end
		end
	end
	-- Chasms (risk): cut each hole to its true shape (a cylinder, or boxes along a band
	-- with round ends) from the floor up through the rim, then lay a dark floor. Smooth
	-- Terrain keeps the edge round; the rim stripes (B.chasm) sit just outside it.
	for _, pit in ipairs(GroundMap.chasms(def)) do
		local bottom, top = pit.floor - lift, pit.rim - lift + 3
		local function cut(cf, length, width, round)
			if round then
				terrain:FillCylinder(cf * CFrame.new(0, (top - bottom) / 2, 0), top - bottom, width / 2, Enum.Material.Air); tick()
				terrain:FillCylinder(cf * CFrame.new(0, -1, 0), 2, width / 2, MAT_RIM); tick()
			else
				terrain:FillBlock(cf * CFrame.new(0, (top - bottom) / 2, 0), Vector3.new(length, top - bottom, width), Enum.Material.Air); tick()
				terrain:FillBlock(cf * CFrame.new(0, -1, 0), Vector3.new(length, 2, width), MAT_RIM); tick()
			end
		end
		if pit.points then
			for i = 1, #pit.points - 1 do
				local a, b = pit.points[i], pit.points[i + 1]
				local mid = origin + Vector3.new((a[1] + b[1]) / 2, bottom, (a[2] + b[2]) / 2)
				local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
				cut(along(mid, b[1] - a[1], b[2] - a[2]), len, pit.half * 2, false)
			end
			for _, q in ipairs(pit.points) do cut(CFrame.new(origin + Vector3.new(q[1], bottom, q[2])), 0, pit.half * 2, true) end
		else
			cut(CFrame.new(origin + Vector3.new(pit.x, bottom, pit.z)), 0, pit.r * 2, true)
		end
	end
	return ops
end

-- Parts-only fallback (tuning.features.worldPartsOnly): one ground slab, stacked
-- hill tiers and translucent water sheets. Same layout; coarser silhouettes.
function WorldKit.partsGround(parent, def, origin, palette)
	local m = Instance.new("Model")
	m.Name = "GroundParts"
	m.Parent = parent
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(def.bounds) do
		minX, maxX = math.min(minX, p[1]), math.max(maxX, p[1])
		minZ, maxZ = math.min(minZ, p[2]), math.max(maxZ, p[2])
	end
	part(m, "GroundSlab", Vector3.new(maxX - minX + 40, 4, maxZ - minZ + 40),
		CFrame.new(origin + Vector3.new((minX + maxX) / 2, -2, (minZ + maxZ) / 2)), rgb(palette.ground), Enum.Material.Grass, true)
	for _, e in ipairs(def.elevation or {}) do
		for tier = 1, 3 do
			local frac = tier / 3
			local diameter = e.r * 2 * (1 - frac * 0.62)
			column(m, "HillTier", diameter, e.y * frac, origin + Vector3.new(e.x, 0, e.z), rgb(palette.ground):Lerp(INK, 0.04 * tier),
				Enum.Material.Grass, true)
		end
	end
	for _, f in ipairs(def.features) do
		if f.type == "water" then
			local sheet = column(m, "WaterSheet", 2, 0.2, origin + Vector3.new(f.x, -0.15, f.z), rgb(palette.water), Enum.Material.Glass)
			sheet.Size = Vector3.new(0.2, f.rz * 2, f.rx * 2)
			sheet.Transparency = 0.25
		elseif f.type == "water_band" then
			for i = 1, #f.points - 1 do
				local a, b = Vector3.new(f.points[i][1], 0, f.points[i][2]), Vector3.new(f.points[i + 1][1], 0, f.points[i + 1][2])
				local sheet = part(m, "WaterSheet", Vector3.new(f.width or 6, 0.2, (b - a).Magnitude + 1),
					CFrame.lookAt(origin + (a + b) / 2 + Vector3.new(0, 0.05, 0), origin + b + Vector3.new(0, 0.05, 0)), rgb(palette.water), Enum.Material.Glass)
				sheet.Transparency = 0.25
			end
		end
	end
	return m
end

---------------------------------------------------------------- arena
-- Circles of `r` every <= `spacing` studs along a polyline, skipping `trimStart` /
-- `trimEnd` studs at its ends.
local function circlesAlong(out, points, id, r, spacing, trimStart, trimEnd)
	local lengths, total = {}, 0
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		lengths[i] = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
		total += lengths[i]
	end
	local s0, s1 = trimStart, total - trimEnd
	if s1 < s0 then return end
	local n = math.max(1, math.ceil((s1 - s0) / spacing))
	for k = 0, n do
		local s = s0 + (s1 - s0) * k / n
		local i = 1
		while i < #points - 1 and s > lengths[i] do
			s -= lengths[i]
			i += 1
		end
		local a, b = points[i], points[i + 1]
		local t = if lengths[i] > 0 then math.clamp(s / lengths[i], 0, 1) else 0
		table.insert(out, {x = a[1] + (b[1] - a[1]) * t, z = a[2] + (b[2] - a[2]) * t, r = r, id = id})
	end
end

-- Radius a solid's collision and creature circle share (arms and plinths included).
local SOLID_PAD = {candy_cactus = 0.5, landmark_lantern = 0.6, landmark_dome = 0.5, chasm = 1}
function WorldKit.solidRadius(f)
	return (f.r or 2) + (SOLID_PAD[f.type] or 0)
end

-- Circle approximations of creature blockers (Herd steering and hard constraint).
-- Cliffs are rings of small circles on their faces, so Sparks keep clear on both
-- levels (a butte's top stays reachable for its habitat); ramp mouths stay open and
-- the high sides of each ramp are lined.
local function blockerCircles(def)
	local out = {}
	local rings = {}
	for _, f in ipairs(def.features) do
		if f.solid or f.creatureBlock then
			if f.type == "cliff_circle" then
				table.insert(rings, f)
			elseif f.type == "cliff_line" and ownsCliff(def, f.id) then
				-- traced by the cliff runs below
			elseif f.points then
				for i = 1, #f.points - 1 do
					local a, b = f.points[i], f.points[i + 1]
					local length = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
					local n = math.max(1, math.ceil(length / 4))
					for k = 0, n do
						local t = k / n
						table.insert(out, {x = a[1] + (b[1] - a[1]) * t, z = a[2] + (b[2] - a[2]) * t, r = (f.width or 2) / 2, id = f.id})
					end
				end
			elseif f.rx then
				table.insert(out, {x = f.x, z = f.z, r = math.max(f.rx, f.rz), id = f.id})
			else
				table.insert(out, {x = f.x, z = f.z, r = WorldKit.solidRadius(f), id = f.id})
			end
		end
	end
	local elevation = GroundMap.elevation(def)
	if elevation.none and #rings == 0 then return out end
	for _, f in ipairs(rings) do
		local points = {}
		for k = 0, 24 do
			local a = k * TAU / 24
			points[k + 1] = {f.x + math.cos(a) * f.r, f.z + math.sin(a) * f.r}
		end
		circlesAlong(out, points, f.id, 1, 3, 0, 0)
	end
	for _, run in ipairs(GroundMap.cliffRuns(def)) do
		local traced = false
		if run.circle then
			for _, f in ipairs(rings) do
				if math.abs(f.x - run.circle.x) < 1.5 and math.abs(f.z - run.circle.z) < 1.5 then traced = true end
			end
		end
		if not run.outside and not traced then
			circlesAlong(out, run.points, run.plateau, 1, 3, if run.startOnBounds == false then 1.5 else 0, if run.endOnBounds == false then 1.5 else 0)
		end
	end
	for _, r in ipairs(elevation.ramps) do
		local sx, sz = -r.uz, r.ux
		for _, side in ipairs({-1, 1}) do
			local off = (r.half + 0.5) * side
			circlesAlong(out, {{r.ax + r.ux * r.len * 0.3 + sx * off, r.az + r.uz * r.len * 0.3 + sz * off},
				{r.ax + r.ux * r.len + sx * off, r.az + r.uz * r.len + sz * off}}, r.id, 0.5, 3, 0, 0)
		end
	end
	return out
end
WorldKit.blockerCircles = blockerCircles

-- Builds one data-driven arena. Returns the World arena entry.
function WorldKit.buildArena(parent, def, index, origin, options)
	options = options or {}
	local arena = Instance.new("Model")
	arena.Name = def.id
	arena:SetAttribute("BiomeIndex", index)
	arena:SetAttribute("DataDriven", true)
	arena:SetAttribute("Origin", origin)
	arena.Parent = parent
	local pal = def.palette
	local terrainOps = 0
	if options.partsOnly or not options.terrain then
		WorldKit.partsGround(arena, def, origin, pal)
		arena:SetAttribute("Ground", "parts")
	else
		terrainOps = WorldKit.carveTerrain(options.terrain, def, origin, pal)
		arena:SetAttribute("Ground", "terrain")
	end
	local records
	for n, f in ipairs(def.features) do
		local builder = B[f.type]
		local m = featureModel(arena, f)
		if builder then
			local result = builder(m, f, def, origin, pal)
			if f.type == "records_board" then records = result end
		else
			m:SetAttribute("Unbuilt", true)
		end
		if n % 4 == 0 then task.wait() end
	end
	WorldKit.elevation(arena, def, origin, pal)
	local bankRings = {}
	for _, ring in ipairs(def.bankRings) do
		local _, center = WorldKit.bankRing(arena, ring, def, origin, pal)
		table.insert(bankRings, {id = ring.id, x = ring.x, z = ring.z, r = ring.r, position = center})
	end
	local boundaryArt = WorldKit.BOUNDARY[def.id] or WorldKit.hedge
	local boundary = boundaryArt(arena, def, origin, pal)
	-- Performance pass: only landmarks cast shadows. The ~150-part boundary and small
	-- props (volume < 40 cubic studs) do not; they read fine without.
	for _, item in ipairs(arena:GetDescendants()) do
		if item:IsA("BasePart") and item.CastShadow then
			local inBoundary = item:IsDescendantOf(boundary)
			if inBoundary or item.Size.X * item.Size.Y * item.Size.Z < 40 then item.CastShadow = false end
		end
	end
	local spawnGround = GroundMap.surface(def, def.spawn.x, def.spawn.z)
	local pad = column(arena, "SpawnPad", 6, 0.3, origin + Vector3.new(def.spawn.x, spawnGround - 0.05, def.spawn.z), WHITE)
	pad.CastShadow = false
	local facing = if def.spawn.facing == "north" then Vector3.new(0, 0, -1) else Vector3.new(0, 0, 1)
	local spawn = origin + Vector3.new(def.spawn.x, spawnGround + 3, def.spawn.z)
	return {
		origin = origin, spawn = spawn, spawnLook = spawn + facing * 10,
		bank = bankRings[1] and (origin + Vector3.new(bankRings[1].x, 0, bankRings[1].z)) or spawn,
		bankRings = bankRings, radius = 120, records = records, obstacles = blockerCircles(def),
		layout = 0, def = def, bounds = def.bounds, dataDriven = true, maxYOffset = 48, model = arena,
		terrainOps = terrainOps,
	}
end

return WorldKit
