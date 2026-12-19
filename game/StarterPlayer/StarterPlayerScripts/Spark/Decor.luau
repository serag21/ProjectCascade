-- Client-only arena dressing (WP-05) for the arena the local player is in, built
-- into workspace.SparkDecor/<arenaId> on arena entry and destroyed on exit:
--   Meadow: grass tufts, tall grass, flowers, reeds, lily pads, drifting clover
--     leaves, windmill sails, bloom buds and perch glows.
--   Fizz Canyon: scrub, pebbles, soda-crystal clusters, sand ripples on the flats;
--     geyser fizz (server "Geyser" = nil | "telegraph" | "erupt"), soda-falls
--     shimmer and splash, mound and rest-stone glows (server "Glow").
--   Aurora Arcade: snow tufts and drifts, ice shards, frost flowers, eight aurora
--     curtains (Beams), the lantern flame coloured by the round phase, the
--     observatory turret, the marquee chase, lake-marker glows, aurora tint on the
--     frost lake.
-- Plus each arena's lighting profile (1.5 s tween) and the occluder fade (features
-- flagged Occluder drop to 70 % transparency while they stand between the camera
-- and the player). Reduced motion keeps every animation static or minimal.
-- Nothing here affects gameplay or replicates, and nothing collides. Budget per
-- arena: server parts + its decor <= Tuning.performance.arenaPartsVisibleMax.
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local Decor = {}

-- Part counts per kind (sum 1,300; the server Meadow is ~450 parts).
Decor.COUNTS = {tuft = 760, tallGrass = 220, flower = 240, reed = 64, lily = 8}
-- Fizz Canyon: scrub (1 part), pebbles (1), soda-crystal clusters (3 each), ripples (1).
Decor.CANYON = {scrub = 520, pebble = 300, crystal = 70, ripple = 90}
-- Aurora Arcade: snow tufts (1), drifts (1), ice-shard clusters (3), frost flowers (2).
Decor.AURORA = {snow = 480, drift = 40, shard = 70, flower = 160, curtains = 8}

local TAU = math.pi * 2
local WHITE = Color3.fromRGB(255, 249, 231)

local function rgb(v) return Color3.fromRGB(v[1], v[2], v[3]) end
local function rng(seed)
	local state = seed
	return function()
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end
end

local function decorPart(parent, size, cf, color, shape)
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then p.Shape = shape end
	p.Parent = parent
	return p
end

local function sphereMesh(p)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-- Ground dressing may not cover water, the trail, solids, bank rings or the spawn pad.
-- Risk pieces (2026-12-18): no dressing in a chasm or on its striped rim, on a
-- checkpoint pad, or on a moving obstacle's track (the hazards stay readable).
local function riskClear(def, GroundMap, x, z)
	if GroundMap.chasmAt and GroundMap.chasmAt(def, x, z, 2.5) then return false end
	for _, f in ipairs(def.features) do
		if (f.type == "roller" or f.type == "swing") and f.points then
			if GroundMap.polylineDistance(f.points, x, z, false) < (f.r or 2) + 1.5 then return false end
		elseif f.type == "crumble" and f.points then
			-- the slabs, their landings and corner posts
			if GroundMap.polylineDistance(f.points, x, z, false) < (f.width or 4) / 2 + 3.5 then return false end
		elseif f.type == "chasm" then
			for _, q in ipairs(f.checkpoints or (f.checkpoint and {f.checkpoint}) or {}) do
				if (x - q[1]) ^ 2 + (z - q[2]) ^ 2 < 3.6 ^ 2 then return false end
			end
		end
	end
	return true
end
Decor.riskClear = riskClear

local function clearSpot(def, GroundMap, blockers, x, z, margin)
	if not GroundMap.inPolygon(def.bounds, x, z) then return false end
	if not riskClear(def, GroundMap, x, z) then return false end
	if GroundMap.polylineDistance(def.bounds, x, z, true) < 3.5 then return false end
	if GroundMap.waterFactor(def, x, z) > 0 then return false end
	local trail = GroundMap.TRAILS[def.id]
	if trail and GroundMap.polylineDistance(trail, x, z, false) < 2.5 then return false end
	for _, b in ipairs(blockers) do
		if (x - b.x) ^ 2 + (z - b.z) ^ 2 < (b.r + margin) ^ 2 then return false end
	end
	for _, ring in ipairs(def.bankRings) do
		if (x - ring.x) ^ 2 + (z - ring.z) ^ 2 < 36 then return false end
	end
	if (x - def.spawn.x) ^ 2 + (z - def.spawn.z) ^ 2 < 16 then return false end
	return true
end

local function blockerCircles(def)
	local out = {}
	for _, f in ipairs(def.features) do
		if f.points and (f.solid or f.creatureBlock) then
			for i = 1, #f.points - 1 do
				local a, b = f.points[i], f.points[i + 1]
				for k = 0, 6 do
					local t = k / 6
					table.insert(out, {x = a[1] + (b[1] - a[1]) * t, z = a[2] + (b[2] - a[2]) * t, r = 1.5})
				end
			end
		elseif f.x and f.solid then
			table.insert(out, {x = f.x, z = f.z, r = f.r or 2})
		elseif f.type == "bounce_ring" or f.type == "prop_bridge" or f.type == "prop_stones" or f.type == "records_board" then
			table.insert(out, {x = f.x, z = f.z, r = (f.r or 3) * 0.9})
		end
	end
	return out
end

-- The Meadow (unchanged since Build 2).
local function buildMeadow(folder, def, origin, GroundMap, noYield)
	local r = rng(20261121)
	local blockers = blockerCircles(def)
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(def.bounds) do
		minX, maxX = math.min(minX, p[1]), math.max(maxX, p[1])
		minZ, maxZ = math.min(minZ, p[2]), math.max(maxZ, p[2])
	end
	local function at(x, z, lift) return origin + Vector3.new(x, GroundMap.surface(def, x, z) + lift, z) end
	local function scatter(count, margin, make)
		local made, tries = 0, 0
		while made < count and tries < count * 30 do
			tries += 1
			local x, z = minX + r() * (maxX - minX), minZ + r() * (maxZ - minZ)
			if clearSpot(def, GroundMap, blockers, x, z, margin) then
				make(x, z); made += 1
				if made % 150 == 0 and not noYield then task.wait() end
			end
		end
		return made
	end
	local counts = {}
	local green1, green2 = Color3.fromRGB(84, 190, 126), Color3.fromRGB(150, 232, 150)
	counts.tuft = scatter(Decor.COUNTS.tuft, 0.8, function(x, z)
		local h = 0.8 + r() * 0.9
		decorPart(folder, Vector3.new(0.5, h, 0.7), CFrame.new(at(x, z, h / 2 - 0.1)) * CFrame.Angles(0, r() * math.pi * 2, 0),
			green1:Lerp(green2, r()), Enum.PartType.Wedge)
	end)
	-- Tall grass: waist-high blades (creatures inside show only ears and sprouts).
	for _, f in ipairs(def.features) do
		if f.type == "cover" then
			for _ = 1, Decor.COUNTS.tallGrass do
				local a, d = r() * math.pi * 2, math.sqrt(r()) * f.r
				local x, z = f.x + math.cos(a) * d, f.z + math.sin(a) * d
				local h = 2.8 + r() * 1.4
				decorPart(folder, Vector3.new(0.6, h, 0.9),
					CFrame.new(at(x, z, h / 2 - 0.2)) * CFrame.Angles((r() - 0.5) * 0.3, r() * math.pi * 2, (r() - 0.5) * 0.3),
					Color3.fromRGB(70, 176, 118):Lerp(Color3.fromRGB(140, 226, 140), r()), Enum.PartType.Wedge)
			end
			counts.tallGrass = Decor.COUNTS.tallGrass
		end
	end
	local flowerColors = {Color3.fromRGB(255, 249, 231), rgb(def.palette.accent), rgb(def.palette.accent2), Color3.fromRGB(200, 170, 255)}
	local made = 0
	counts.flower = scatter(Decor.COUNTS.flower, 1, function(x, z)
		made += 1
		sphereMesh(decorPart(folder, Vector3.new(0.75, 0.45, 0.75), CFrame.new(at(x, z, 0.35)), flowerColors[made % 4 + 1]))
	end)
	-- Reeds along the creek banks and lily pads on the pond.
	counts.reed, counts.lily = 0, 0
	for _, f in ipairs(def.features) do
		if f.type == "water_band" then
			local pts = f.points
			local per = math.ceil(Decor.COUNTS.reed / (#pts - 1))
			for i = 1, #pts - 1 do
				local a, b = pts[i], pts[i + 1]
				local dx, dz = b[1] - a[1], b[2] - a[2]
				local len = math.sqrt(dx * dx + dz * dz)
				for k = 1, per do
					if counts.reed >= Decor.COUNTS.reed then break end
					local t = (k - 0.5) / per
					local side = if k % 2 == 0 then 1 else -1
					local off = (f.width or 6) / 2 + 0.8 + r() * 0.8
					local x = a[1] + dx * t - dz / len * off * side
					local z = a[2] + dz * t + dx / len * off * side
					local h = 2.2 + r() * 1.2
					decorPart(folder, Vector3.new(0.3, h, 0.3), CFrame.new(at(x, z, h / 2 - 0.2)) * CFrame.Angles((r() - 0.5) * 0.25, 0, (r() - 0.5) * 0.25),
						Color3.fromRGB(96, 170, 110))
					counts.reed += 1
				end
			end
		elseif f.type == "water" and f.rx then
			for _ = 1, Decor.COUNTS.lily do
				local a, d = r() * math.pi * 2, 0.2 + r() * 0.6
				local x, z = f.x + math.cos(a) * f.rx * d, f.z + math.sin(a) * f.rz * d
				local pad = decorPart(folder, Vector3.new(0.12, 2.6, 2.6),
					CFrame.new(origin + Vector3.new(x, GroundMap.WATER_LEVEL + 0.06, z)) * CFrame.Angles(0, r() * 3, math.pi / 2),
					Color3.fromRGB(120, 214, 130), Enum.PartType.Cylinder)
				pad.Name = "LilyPad"
				counts.lily += 1
			end
		end
	end
	return counts
end

---------------------------------------------------------------- Canyon / Aurora dressing
-- Clearance around arena features (added to their radius). Cliffs, ramps and stairs
-- are kept clear through GroundMap.nearCliff; buttes keep their tops dressed.
local CLEAR_PAD = {rock = 1, candy_cactus = 1.4, landmark_falls = 7, geyser = 1.5, mound = 1, rest_stone = 1.2,
	records_board = 3, landmark_lantern = 1.5, landmark_dome = 2, crystal_spire = 1.6, lake_marker = 1}

local function featureDiscs(def)
	local out = {}
	for _, f in ipairs(def.features) do
		local pad = CLEAR_PAD[f.type]
		if pad and f.x and f.z then table.insert(out, {x = f.x, z = f.z, r = (f.r or 2) + pad}) end
	end
	return out
end

-- Open ground: inside the bounds (4.5 studs in), off the painted lanes, clear of cliff
-- faces, ramps and stairs, features, bank rings and the spawn pad.
local function openGround(def, GroundMap, discs, x, z, margin)
	if not GroundMap.inPolygon(def.bounds, x, z) then return false end
	if not riskClear(def, GroundMap, x, z) then return false end
	for _, b in ipairs(discs) do
		if (x - b.x) ^ 2 + (z - b.z) ^ 2 < (b.r + margin) ^ 2 then return false end
	end
	for _, ring in ipairs(def.bankRings) do
		if (x - ring.x) ^ 2 + (z - ring.z) ^ 2 < 36 then return false end
	end
	if (x - def.spawn.x) ^ 2 + (z - def.spawn.z) ^ 2 < 25 then return false end
	if GroundMap.polylineDistance(def.bounds, x, z, true) < 4.5 then return false end
	if GroundMap.laneDistance(def, x, z) < 1 then return false end
	if GroundMap.nearCliff(def, x, z, 2) then return false end
	return true
end
Decor.openGround = openGround
Decor.featureDiscs = featureDiscs

local function scatterer(def, GroundMap, r, noYield, alive)
	local discs = featureDiscs(def)
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(def.bounds) do
		minX, maxX = math.min(minX, p[1]), math.max(maxX, p[1])
		minZ, maxZ = math.min(minZ, p[2]), math.max(maxZ, p[2])
	end
	return function(count, margin, accept, make)
		local made, tries = 0, 0
		while made < count and tries < count * 40 do
			tries += 1
			local x, z = minX + r() * (maxX - minX), minZ + r() * (maxZ - minZ)
			if openGround(def, GroundMap, discs, x, z, margin) and (accept == nil or accept(x, z)) then
				make(x, z); made += 1
				if made % 150 == 0 and not noYield then
					task.wait()
					if alive and not alive() then return made end
				end
			end
		end
		return made
	end, discs
end

-- A cluster of three square prisms turned 45 degrees, leaning outward from (x, z).
local function crystalCluster(folder, base, r, tallest, color)
	local spin = r() * TAU
	for k = 0, 2 do
		local a = spin + k * TAU / 3 + (r() - 0.5) * 0.6
		local h = (if k == 0 then tallest else tallest * 0.6) + r() * 0.9
		local w = 0.35 + r() * 0.25
		local lean = 0.18 + r() * 0.3
		local cf = CFrame.new(base + Vector3.new(math.cos(a) * 0.3, 0, math.sin(a) * 0.3)) * CFrame.Angles(0, -a, 0)
			* CFrame.Angles(0, 0, -lean) * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, math.pi / 4, 0)
		decorPart(folder, Vector3.new(w, h, w), cf, color:Lerp(WHITE, 0.15 + r() * 0.45))
	end
end

local function buildCanyon(folder, def, origin, GroundMap, noYield, alive)
	local C = Decor.CANYON
	local pal = def.palette
	local r = rng(20261214)
	local scatter, discs = scatterer(def, GroundMap, r, noYield, alive)
	local function at(x, z, lift) return origin + Vector3.new(x, GroundMap.surface(def, x, z) + lift, z) end
	local flats = {}
	for _, f in ipairs(def.features) do
		if f.type == "sand" and f.r then table.insert(flats, f) end
	end
	local function offFlats(x, z)
		for _, f in ipairs(flats) do
			if (x - f.x) ^ 2 + (z - f.z) ^ 2 < (f.r + 1) ^ 2 then return false end
		end
		return true
	end
	local counts = {}
	-- Scrub: low rounded sage bushes and straw-to-rust grass blades.
	local sage, straw, rust = Color3.fromRGB(150, 172, 104), Color3.fromRGB(214, 196, 128), Color3.fromRGB(198, 124, 84)
	counts.scrub = scatter(C.scrub, 0.6, offFlats, function(x, z)
		if r() < 0.45 then
			local w, h = 0.9 + r() * 0.8, 0.6 + r() * 0.5
			sphereMesh(decorPart(folder, Vector3.new(w, h, w * (0.8 + r() * 0.3)), CFrame.new(at(x, z, h * 0.3)) * CFrame.Angles(0, r() * TAU, 0),
				sage:Lerp(straw, r() * 0.5)))
		else
			local h = 0.7 + r() * 0.8
			decorPart(folder, Vector3.new(0.5, h, 0.7), CFrame.new(at(x, z, h / 2 - 0.1)) * CFrame.Angles(0, r() * TAU, 0),
				straw:Lerp(rust, r() * 0.35), Enum.PartType.Wedge)
		end
	end)
	-- Pebbles in terracotta and sandstone.
	local stone1, stone2 = rgb(pal.wall):Lerp(WHITE, 0.25), rgb(pal.groundDark):Lerp(WHITE, 0.15)
	counts.pebble = scatter(C.pebble, 0.4, nil, function(x, z)
		local w, h = 0.4 + r() * 0.8, 0.25 + r() * 0.35
		sphereMesh(decorPart(folder, Vector3.new(w, h, w * (0.7 + r() * 0.4)), CFrame.new(at(x, z, h * 0.2)) * CFrame.Angles(0, r() * TAU, 0),
			stone1:Lerp(stone2, r())))
	end)
	-- Soda crystals: teal prisms poking out of the sand where rock meets it (cliff
	-- feet, rocks, the rim), not sprinkled evenly over the open ground.
	local fizz = rgb(pal.accent)
	local rocks = {}
	for _, f in ipairs(def.features) do
		if (f.type == "rock" or f.type == "cliff_circle") and f.x then table.insert(rocks, f) end
	end
	local function rocky(x, z)
		if not offFlats(x, z) then return false end
		if GroundMap.polylineDistance(def.bounds, x, z, true) < 14 or GroundMap.nearCliff(def, x, z, 12) then return true end
		for _, f in ipairs(rocks) do
			if (x - f.x) ^ 2 + (z - f.z) ^ 2 < ((f.r or 3) + 7) ^ 2 then return true end
		end
		return false
	end
	counts.crystal = scatter(C.crystal, 1, rocky, function(x, z)
		crystalCluster(folder, at(x, z, -0.2), r, 2, fizz)
	end)
	-- Wind ripples across the sand flats (north-south rows, a little wavy).
	local ripple = rgb(pal.ground):Lerp(WHITE, 0.5):Lerp(rgb(pal.groundDark), 0.25)
	counts.ripple = 0
	for _, f in ipairs(flats) do
		local rows = math.floor((f.r * 2 - 1.8) / 1.8)
		for i = 0, rows do
			local dx = -f.r + 0.9 + i * 1.8
			local half = math.sqrt(math.max(0, (f.r - 1.2) ^ 2 - dx * dx))
			local z = -half + r() * 1.2
			while z < half - 2 and counts.ripple < C.ripple do
				local len = 2.5 + r() * 2.5
				local cz = z + len / 2
				local x, zz = f.x + dx + math.sin(cz * 0.35) * 0.6, f.z + cz
				if openGround(def, GroundMap, discs, x, zz, 0.3) then
					sphereMesh(decorPart(folder, Vector3.new(0.55, 0.45, len), CFrame.new(at(x, zz, 0)) * CFrame.Angles(0, (r() - 0.5) * 0.3, 0), ripple))
					counts.ripple += 1
				end
				z += len + 0.6 + r() * 0.8
			end
		end
	end
	return counts
end

-- Eight translucent teal-to-pink curtains high over the arena (Beams on one invisible
-- anchor part; the client sways their curves unless motion is reduced).
function Decor.curtains(folder, def, origin, r, count)
	local pal = def.palette
	local anchor = decorPart(folder, Vector3.new(1, 1, 1), CFrame.new(origin + Vector3.new(0, 110, -10)), WHITE)
	anchor.Name = "AuroraCurtains"
	anchor.Transparency = 1
	local teal, pink = rgb(pal.accent2), rgb(pal.accent)
	for k = 1, count do
		local z = -70 + (k - 1) * 18 + (r() - 0.5) * 8
		local y = -15 + r() * 30
		local span = 120 + r() * 60
		local a0 = Instance.new("Attachment")
		a0.Name = "CurtainStart"
		a0.Position = Vector3.new(-span / 2, y, z + 10)
		a0.Parent = anchor
		local a1 = Instance.new("Attachment")
		a1.Name = "CurtainEnd"
		a1.Position = Vector3.new(span / 2, y + (r() - 0.5) * 20, z + 10 + (r() - 0.5) * 30)
		a1.Parent = anchor
		local beam = Instance.new("Beam")
		beam.Name = "Curtain"
		beam.Attachment0, beam.Attachment1 = a0, a1
		beam.Width0, beam.Width1 = 40, 32 + r() * 12
		beam.CurveSize0, beam.CurveSize1 = 20 + r() * 20, -(20 + r() * 20)
		beam.FaceCamera = true
		beam.Segments = 24
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Brightness = 1.5
		beam.TextureSpeed = 0.05
		beam.Color = if k % 2 == 0 then ColorSequence.new(teal, pink) else ColorSequence.new(pink, teal)
		beam.Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.55),
			NumberSequenceKeypoint.new(0.8, 0.55), NumberSequenceKeypoint.new(1, 1)})
		beam:SetAttribute("Curve0", beam.CurveSize0)
		beam:SetAttribute("Curve1", beam.CurveSize1)
		beam:SetAttribute("Phase", r() * TAU)
		beam.Parent = anchor
	end
	return count
end

local function buildAurora(folder, def, origin, GroundMap, noYield, alive)
	local A = Decor.AURORA
	local pal = def.palette
	local r = rng(20261215)
	local scatter, discs = scatterer(def, GroundMap, r, noYield, alive)
	local function at(x, z, lift) return origin + Vector3.new(x, GroundMap.surface(def, x, z) + lift, z) end
	local lakes = {}
	for _, f in ipairs(def.features) do
		if f.type == "ice" and f.rx then table.insert(lakes, f) end
	end
	local function offIce(pad)
		return function(x, z)
			for _, f in ipairs(lakes) do
				if ((x - f.x) / (f.rx + pad)) ^ 2 + ((z - f.z) / (f.rz + pad)) ^ 2 < 1 then return false end
			end
			return true
		end
	end
	local counts = {}
	local snowWhite, snowBlue = Color3.fromRGB(246, 248, 255), rgb(pal.ground)
	counts.snow = scatter(A.snow, 0.5, offIce(1.5), function(x, z)
		local w, h = 0.8 + r() * 0.9, 0.4 + r() * 0.45
		sphereMesh(decorPart(folder, Vector3.new(w, h, w * (0.75 + r() * 0.4)), CFrame.new(at(x, z, h * 0.15)) * CFrame.Angles(0, r() * TAU, 0),
			snowWhite:Lerp(snowBlue, r() * 0.6)))
	end)
	counts.drift = scatter(A.drift, 1.5, offIce(2.5), function(x, z)
		local w, h = 2.6 + r() * 2.2, 0.8 + r() * 0.6
		sphereMesh(decorPart(folder, Vector3.new(w, h, w * (0.5 + r() * 0.3)), CFrame.new(at(x, z, h * 0.1)) * CFrame.Angles(0, r() * TAU, 0),
			snowWhite:Lerp(snowBlue, 0.2 + r() * 0.3)))
	end)
	-- Ice shards: most along the frost-lake shore, the rest scattered.
	local ice = rgb(pal.water)
	local function shard(x, z) crystalCluster(folder, at(x, z, -0.2), r, 1.8, ice) end
	counts.shard = 0
	local shore = math.floor(A.shard * 0.6)
	for _, f in ipairs(lakes) do
		local tries = 0
		while counts.shard < shore and tries < shore * 20 do
			tries += 1
			local a, s = r() * TAU, 1.06 + r() * 0.16
			local x, z = f.x + math.cos(a) * f.rx * s, f.z + math.sin(a) * f.rz * s
			if openGround(def, GroundMap, discs, x, z, 1) and offIce(1.2)(x, z) then
				shard(x, z)
				counts.shard += 1
			end
		end
	end
	counts.shard += scatter(A.shard - counts.shard, 1, offIce(1.5), shard)
	-- Frost flowers: two crossed petals lying on the snow.
	local flowerColors = {rgb(pal.accent), rgb(pal.accent2), snowWhite, Color3.fromRGB(190, 170, 255)}
	local made = 0
	counts.flower = scatter(A.flower, 0.8, offIce(1.5), function(x, z)
		made += 1
		local color, spin = flowerColors[made % 4 + 1], r() * TAU
		local base = CFrame.new(at(x, z, 0.12)) * CFrame.Angles(0, spin, 0)
		decorPart(folder, Vector3.new(1.1, 0.14, 0.3), base, color)
		decorPart(folder, Vector3.new(1.1, 0.14, 0.3), base * CFrame.Angles(0, math.pi / 2, 0), color:Lerp(WHITE, 0.3))
	end)
	if not alive or alive() then counts.curtains = Decor.curtains(folder, def, origin, r, A.curtains) end
	return counts
end

-- Builds the decor for one data-driven arena under `folder`. Deterministic.
-- `alive()` (optional) stops a yielding build that was superseded.
function Decor.build(folder, def, origin, GroundMap, noYield, alive)
	if def.id == "canyon" then return buildCanyon(folder, def, origin, GroundMap, noYield, alive) end
	if def.id == "aurora" then return buildAurora(folder, def, origin, GroundMap, noYield, alive) end
	return buildMeadow(folder, def, origin, GroundMap, noYield)
end

-- Falling clover leaves from the landmark tree canopy (an emitter, not parts).
function Decor.leaves(arenaModel, reducedMotion)
	local tree = arenaModel:FindFirstChild("clover_tree")
	local heart = tree and tree:FindFirstChild("CanopyHeart")
	if not heart then return nil end
	local attachment = Instance.new("Attachment")
	attachment.Name = "SparkLeaves"
	attachment.Parent = heart
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Leaves"
	emitter.Rate = if reducedMotion then 0.7 else 2
	emitter.Lifetime = NumberRange.new(7, 10)
	emitter.Speed = NumberRange.new(1, 2.5)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0.6, -1.4, 0)
	emitter.RotSpeed = NumberRange.new(-60, 60)
	emitter.Size = NumberSequence.new(0.9)
	emitter.Color = ColorSequence.new(Color3.fromRGB(150, 240, 160))
	emitter.LightEmission = 0.1
	emitter.Parent = attachment
	return emitter
end

-- Lighting profile from arenas/<id>.json, tweened over 1.5 s.
function Decor.applyLighting(def, seconds)
	local look = def.lighting
	if not look then return end
	local info = TweenInfo.new(seconds or 1.5, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	TweenService:Create(Lighting, info, {
		ClockTime = look.clockTime, Brightness = look.brightness,
		Ambient = rgb(look.ambient), OutdoorAmbient = rgb(look.outdoorAmbient),
		ColorShift_Top = rgb(look.colorShiftTop or {0, 0, 0}),
	}):Play()
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atmosphere then
		atmosphere = Instance.new("Atmosphere")
		atmosphere.Name = "SparkAtmosphere"
		atmosphere.Parent = Lighting
	end
	if look.atmosphere then
		TweenService:Create(atmosphere, info, {Density = look.atmosphere.density, Color = rgb(look.atmosphere.color),
			Decay = rgb(look.atmosphere.decay), Haze = look.atmosphere.haze, Glare = look.atmosphere.glare}):Play()
	end
	local bloom = Lighting:FindFirstChild("SparkBloom")
	if not bloom then
		bloom = Instance.new("BloomEffect")
		bloom.Name = "SparkBloom"
		bloom.Parent = Lighting
	end
	if look.bloom then
		TweenService:Create(bloom, info, {Intensity = look.bloom.intensity, Size = look.bloom.size, Threshold = look.bloom.threshold}):Play()
	end
end

-- Segment vs oriented box (slab test in the part's local space).
local function segmentHitsPart(p, a, b)
	local cf = p.CFrame
	local la, lb = cf:PointToObjectSpace(a), cf:PointToObjectSpace(b)
	local half = p.Size / 2 + Vector3.new(0.4, 0.4, 0.4)
	local t0, t1 = 0, 1
	local d = lb - la
	for _, axis in ipairs({"X", "Y", "Z"}) do
		local s, e, h = la[axis], d[axis], half[axis]
		if math.abs(e) < 1e-6 then
			if s < -h or s > h then return false end
		else
			local u1, u2 = (-h - s) / e, (h - s) / e
			if u1 > u2 then u1, u2 = u2, u1 end
			t0, t1 = math.max(t0, u1), math.min(t1, u2)
			if t0 > t1 then return false end
		end
	end
	return true
end
Decor.segmentHitsPart = segmentHitsPart

-- Occluder fade: visible parts of features flagged Occluder fade to 70 %
-- transparency while they cut the camera-to-player line.
function Decor.occluders(arenaModel)
	local list = {}
	for _, feature in ipairs(arenaModel:GetChildren()) do
		if feature:GetAttribute("Occluder") then
			for _, item in ipairs(feature:GetDescendants()) do
				if item:IsA("BasePart") and item.Transparency < 1 then table.insert(list, item) end
			end
		end
	end
	return list
end

function Decor.fadeStep(list, faded, cameraPos, targetPos)
	for _, p in ipairs(list) do
		local hit = segmentHitsPart(p, cameraPos, targetPos)
		if hit and not faded[p] then
			faded[p] = true; p.LocalTransparencyModifier = 0.7
		elseif not hit and faded[p] then
			faded[p] = nil; p.LocalTransparencyModifier = 0
		end
	end
end

---------------------------------------------------------------- animation
-- Each arena's animator: {step(dt, now), stop()}. `ctx` = {reduced(), getPhase(),
-- origin, folder}. Animators only touch client-local copies of server parts
-- (transparency, colour, size, pivots) and their own emitters.
local function glowList(arenaModel, featureType, partName, on, off)
	local list = {}
	for _, feature in ipairs(arenaModel:GetChildren()) do
		if feature:GetAttribute("FeatureType") == featureType then
			local p = feature:FindFirstChild(partName)
			if p then table.insert(list, {model = feature, part = p, on = on, off = off}) end
		end
	end
	return list
end

local function stepGlows(list)
	for _, item in ipairs(list) do
		item.part.Transparency = if item.model:GetAttribute("Glow") == true then item.on else item.off
	end
end

-- An attachment at the top of an upright cylinder (Roblox cylinders run along X)
-- whose +Y is world up, so emitters fire upward.
local function topAttachment(p, name)
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.CFrame = CFrame.new(p.Size.X / 2, 0, 0) * CFrame.Angles(0, 0, -math.pi / 2)
	attachment.Parent = p
	return attachment
end

local function emitter(parent, props)
	local e = Instance.new("ParticleEmitter")
	for key, value in pairs(props) do e[key] = value end
	e.Parent = parent
	return e
end

local function meadowAnimator(arenaModel, _def, ctx)
	local connections, extras = {}, {}
	local leaves = Decor.leaves(arenaModel, ctx.reduced())
	if leaves then table.insert(extras, leaves.Parent) end
	local windmill = arenaModel:FindFirstChild("windmill")
	local sails = windmill and windmill:FindFirstChild("Sails")
	local sailPivot = sails and sails:GetPivot()
	-- Bloom buds (WP-08): the server sets Bloom = "swell" | "open" | "closed";
	-- open rotates the six petals 70 degrees outward; swell pulses the core.
	local buds = {}
	for _, feature in ipairs(arenaModel:GetChildren()) do
		if feature:GetAttribute("FeatureType") == "bloom_bud" then
			local petals = {}
			for _, item in ipairs(feature:GetChildren()) do
				if item.Name == "Petal" then table.insert(petals, {part = item, rest = item.CFrame}) end
			end
			local core = feature:FindFirstChild("Core")
			table.insert(buds, {model = feature, petals = petals, core = core})
			local function apply()
				local bloom = feature:GetAttribute("Bloom")
				local base = feature:GetAttribute("Base")
				for _, petal in ipairs(petals) do
					if bloom == "open" and typeof(base) == "Vector3" then
						local a = petal.part:GetAttribute("Angle") or 0
						local hinge = base + Vector3.new(math.cos(a) * 1.2, 2.5, math.sin(a) * 1.2)
						-- Tilt outward about the tangent axis at the petal's hinge.
						local tangent = Vector3.new(-math.sin(a), 0, math.cos(a))
						petal.part.CFrame = CFrame.new(hinge) * CFrame.fromAxisAngle(tangent, -math.rad(70)) * CFrame.new(-hinge) * petal.rest
					else
						petal.part.CFrame = petal.rest
					end
				end
			end
			table.insert(connections, feature:GetAttributeChangedSignal("Bloom"):Connect(apply))
			apply()
		end
	end
	-- Flutterwink landing telegraph: the target perch glows (server attribute).
	local perches = glowList(arenaModel, "perch_flower", "PerchGlow", 0, 0.6)
	local angle = 0
	return {
		step = function(dt, _now)
			if sails and sailPivot then
				local fast = ctx.getPhase and ctx.getPhase() == "STAMPEDE"
				angle += dt * (if fast then 1.6 else 0.63) -- 6 rpm, faster during STAMPEDE
				sails:PivotTo(sailPivot * CFrame.Angles(0, 0, angle))
			end
			for _, bud in ipairs(buds) do
				if bud.core then
					local swelling = bud.model:GetAttribute("Bloom") == "swell"
					bud.core.Transparency = if swelling and not ctx.reduced() then 0.25 + 0.25 * math.sin(os.clock() * 8) else 0
				end
			end
			stepGlows(perches)
		end,
		stop = function()
			for _, c in ipairs(connections) do c:Disconnect() end
			for _, item in ipairs(extras) do item:Destroy() end
			-- Rest poses, so the next entry captures them again.
			for _, bud in ipairs(buds) do
				for _, petal in ipairs(bud.petals) do petal.part.CFrame = petal.rest end
				if bud.core then bud.core.Transparency = 0 end
			end
		end,
	}
end

-- Fizz Canyon: geysers (idle fizz, telegraph bubbling with a rising glow, erupt
-- column ~1.2 s), soda-falls shimmer and splash, mound bulge and rest-stone glow.
local function canyonAnimator(arenaModel, def, ctx)
	local pal = def.palette
	local teal = rgb(pal.accent)
	local connections, extras = {}, {}
	local geysers, sheets, moundList = {}, {}, {}
	local function rates(g)
		local reduced = ctx.reduced()
		if g.fizz then
			g.fizz.Rate = if g.state == "telegraph" then (if reduced then 3 else 10) elseif g.state == "erupt" then 0 else (if reduced then 0 else 0.6)
			if g.state == "erupt" then g.fizz:Emit(if reduced then 4 else 12) end
		end
	end
	for _, feature in ipairs(arenaModel:GetChildren()) do
		local kind = feature:GetAttribute("FeatureType")
		if kind == "geyser" then
			local vent, glow, column = feature:FindFirstChild("Vent"), feature:FindFirstChild("Glow"), feature:FindFirstChild("Column")
			local g = {model = feature, glow = glow, column = column, glowSize = glow and glow.Size, glowRest = glow and glow.Transparency,
				columnSize = column and column.Size, state = feature:GetAttribute("Geyser"), since = os.clock()}
			if column then g.columnBottom = column.Position - Vector3.new(0, column.Size.X / 2, 0) end
			if vent then
				local attachment = topAttachment(vent, "SparkFizz")
				table.insert(extras, attachment)
				g.fizz = emitter(attachment, {Name = "Fizz", Lifetime = NumberRange.new(0.6, 1.1), Speed = NumberRange.new(3, 6),
					SpreadAngle = Vector2.new(18, 18), Acceleration = Vector3.new(0, 2, 0), LightEmission = 0.6,
					Size = NumberSequence.new({NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0.7)}),
					Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1)}),
					Color = ColorSequence.new(teal:Lerp(WHITE, 0.4), WHITE), Rate = 0})
			end
			rates(g)
			table.insert(geysers, g)
			table.insert(connections, feature:GetAttributeChangedSignal("Geyser"):Connect(function()
				g.state, g.since = feature:GetAttribute("Geyser"), os.clock()
				rates(g)
			end))
		elseif kind == "landmark_falls" then
			local k = 0
			for _, item in ipairs(feature:GetChildren()) do
				if item.Name == "FallSheet" then
					k += 1
					table.insert(sheets, {part = item, rest = item.Transparency, phase = k * 1.3})
				end
			end
			local foam = feature:FindFirstChild("Foam")
			if foam then
				local attachment = Instance.new("Attachment")
				attachment.Name = "SparkSplash"
				attachment.Position = Vector3.new(0, 0.5, 0)
				attachment.Parent = foam
				table.insert(extras, attachment)
				emitter(attachment, {Name = "Splash", Rate = if ctx.reduced() then 2 else 6, Lifetime = NumberRange.new(0.6, 1),
					Speed = NumberRange.new(4, 7), SpreadAngle = Vector2.new(35, 35), Acceleration = Vector3.new(0, -12, 0),
					Size = NumberSequence.new({NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1)}),
					Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1)}),
					Color = ColorSequence.new(WHITE, teal:Lerp(WHITE, 0.5)), LightEmission = 0.4})
			end
		elseif kind == "mound" then
			local dome = feature:FindFirstChild("Dome")
			if dome then table.insert(moundList, {model = feature, part = dome, size = dome.Size, color = dome.Color, glowing = false}) end
		end
	end
	local rests = glowList(arenaModel, "rest_stone", "GlowRing", 0, 0.6)
	-- Hidden columns return to their built size, so the next entry captures it again.
	local function showColumn(g, height, transparency)
		local column = g.column
		if not column or not g.columnBottom then return end
		column.Transparency = transparency
		local h = if transparency < 1 then math.max(0.5, height) else g.columnSize.X
		column.Size = Vector3.new(h, g.columnSize.Y, g.columnSize.Z)
		column.CFrame = CFrame.new(g.columnBottom + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	end
	return {
		step = function(_dt, now)
			local reduced = ctx.reduced()
			local clock = os.clock()
			for _, g in ipairs(geysers) do
				local t = clock - g.since
				if g.glow and g.glowSize then
					if g.state == "telegraph" then
						local k = math.min(1, t / 1.5)
						local pulse = if reduced then 0 else 0.08 * math.sin(now * 10)
						g.glow.Transparency = math.clamp(g.glowRest - 0.55 * k + pulse, 0, 1)
						g.glow.Size = Vector3.new(g.glowSize.X, g.glowSize.Y * (1 + 0.4 * k), g.glowSize.Z * (1 + 0.4 * k))
					elseif g.state == "erupt" then
						g.glow.Transparency = 0.05
					elseif g.glow.Transparency ~= g.glowRest then
						g.glow.Transparency, g.glow.Size = g.glowRest, g.glowSize
					end
				end
				if g.state == "erupt" and t < 1.5 then
					local height = if reduced then g.columnSize.X else g.columnSize.X * math.min(1, t / 0.25)
					showColumn(g, height, if t < 1.2 then 0.2 else 0.2 + 0.8 * (t - 1.2) / 0.3)
				elseif g.column and g.column.Transparency < 1 then
					showColumn(g, 0, 1)
				end
			end
			if not reduced then
				for _, s in ipairs(sheets) do s.part.Transparency = s.rest + 0.06 * math.sin(now * 2.2 + s.phase) end
			end
			for _, m in ipairs(moundList) do
				local glowing = m.model:GetAttribute("Glow") == true
				if glowing or m.glowing then
					local scale = if glowing then 1.5 + (if reduced then 0 else 0.06 * math.sin(now * 6)) else 1
					m.part.Size = Vector3.new(m.size.X, m.size.Y * scale, m.size.Z)
					m.part.Color = if glowing then m.color:Lerp(teal, 0.35) else m.color
					m.glowing = glowing
				end
			end
			stepGlows(rests)
		end,
		stop = function()
			for _, c in ipairs(connections) do c:Disconnect() end
			for _, item in ipairs(extras) do item:Destroy() end
			for _, g in ipairs(geysers) do
				if g.glow and g.glowSize then g.glow.Transparency, g.glow.Size = g.glowRest, g.glowSize end
				showColumn(g, 0, 1)
			end
			for _, s in ipairs(sheets) do s.part.Transparency = s.rest end
			for _, m in ipairs(moundList) do m.part.Size, m.part.Color, m.glowing = m.size, m.color, false end
		end,
	}
end

-- Lantern flame colour per round phase (latest.phaseName).
Decor.PHASE_COLORS = {
	GRAZE = Color3.fromRGB(120, 255, 220), GATHER = Color3.fromRGB(178, 140, 255),
	STAMPEDE = Color3.fromRGB(244, 146, 226), ["GOLDEN FINALE"] = Color3.fromRGB(255, 217, 90),
}

-- Aurora Arcade: lantern flame (phase colour, slow twist), observatory turret
-- (tracks the model's "SlitTarget", else a slow idle sweep), marquee chase,
-- lake-marker glow, aurora tint drifting across the frost-lake sheen, curtain sway.
local function auroraAnimator(arenaModel, def, ctx)
	local pal = def.palette
	local orbs, light, axis = {}, nil, nil
	local lantern = arenaModel:FindFirstChild("aurora_lantern")
	local flame = lantern and lantern:FindFirstChild("Flame")
	if flame then
		for _, f in ipairs(def.features) do
			if f.id == "aurora_lantern" then axis = ctx.origin + Vector3.new(f.x, 0, f.z) end
		end
		for _, item in ipairs(flame:GetChildren()) do
			if item:IsA("BasePart") then
				table.insert(orbs, {part = item, rest = item.CFrame, y = item.Position.Y, a = item:GetAttribute("Orbit") or 0,
					radius = if axis then Vector2.new(item.Position.X - axis.X, item.Position.Z - axis.Z).Magnitude else 0})
				light = light or item:FindFirstChildOfClass("PointLight")
			end
		end
	end
	local flameColor = orbs[1] and orbs[1].part.Color
	local observatory = arenaModel:FindFirstChild("observatory")
	local turret = observatory and observatory:FindFirstChild("Turret")
	local restPivot = turret and turret.PrimaryPart and turret:GetPivot()
	local restYaw, yaw = 0, 0
	if observatory and restPivot then
		for _, f in ipairs(def.features) do
			if f.id == "observatory" and (f.x ~= 0 or f.z ~= 0) then restYaw = math.atan2(-f.x, -f.z) end
		end
	end
	local bulbs = {}
	local berm = arenaModel:FindFirstChild("boundary_berm")
	if berm then
		for _, lamp in ipairs(berm:GetChildren()) do
			local bulb = lamp:FindFirstChild("Bulb")
			if bulb then table.insert(bulbs, {part = bulb, index = lamp:GetAttribute("Index") or 0}) end
		end
	end
	local markers = glowList(arenaModel, "lake_marker", "Star", 0, 0.55)
	local lake = arenaModel:FindFirstChild("frost_lake")
	local sheen = lake and lake:FindFirstChild("Sheen")
	local sheenColor = sheen and sheen.Color
	local teal, pink = rgb(pal.accent2), rgb(pal.accent)
	local chase, chaseAt, curtains = 0, 0, nil
	local function marquee(phase)
		for _, b in ipairs(bulbs) do
			b.part.Material = if (b.index + phase) % 2 == 0 then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
	return {
		step = function(dt, now)
			local reduced = ctx.reduced()
			-- Lantern flame: tint toward the phase colour, slow twist about the axis.
			if flameColor then
				local want = Decor.PHASE_COLORS[ctx.getPhase and ctx.getPhase() or ""] or Decor.PHASE_COLORS.GRAZE
				flameColor = flameColor:Lerp(want, 1 - math.exp(-dt * 2))
				for _, o in ipairs(orbs) do
					o.part.Color = flameColor
					if axis and not reduced then
						local a = o.a + now * 0.6
						o.part.CFrame = CFrame.new(axis.X + math.cos(a) * o.radius, o.y + 0.15 * math.sin(now * 1.7 + o.a), axis.Z + math.sin(a) * o.radius)
					end
				end
				if light then light.Color = flameColor end
			end
			-- Observatory turret.
			if turret and restPivot then
				local target = observatory:GetAttribute("SlitTarget")
				local want = 0
				if typeof(target) == "Vector3" then
					local hub = restPivot.Position
					local world = ctx.origin + target
					want = math.atan2(world.X - hub.X, world.Z - hub.Z) - restYaw
					want = (want + math.pi) % TAU - math.pi
				elseif not reduced then
					want = 0.6 * math.sin(now * 0.25)
				end
				local step = (want - yaw) * (1 - math.exp(-dt * (if reduced then 4 else 1.5)))
				if math.abs(step) > 1e-4 then
					yaw += step
					turret:PivotTo(restPivot * CFrame.Angles(0, yaw, 0))
				end
			end
			-- Marquee chase (static when motion is reduced).
			if not reduced then
				chaseAt += dt
				if chaseAt >= 0.8 then
					chaseAt = 0
					chase = 1 - chase
					marquee(chase)
				end
			end
			stepGlows(markers)
			if not reduced then
				if sheen and sheenColor then
					sheen.Color = sheenColor:Lerp(teal:Lerp(pink, 0.5 + 0.5 * math.sin(now * 0.3)), 0.35)
				end
				curtains = curtains or (ctx.folder and ctx.folder:FindFirstChild("AuroraCurtains"))
				if curtains then
					for _, beam in ipairs(curtains:GetChildren()) do
						if beam:IsA("Beam") then
							local phase = beam:GetAttribute("Phase") or 0
							beam.CurveSize0 = (beam:GetAttribute("Curve0") or 0) + 6 * math.sin(now * 0.15 + phase)
							beam.CurveSize1 = (beam:GetAttribute("Curve1") or 0) + 6 * math.cos(now * 0.12 + phase * 1.3)
						end
					end
				end
			end
		end,
		stop = function()
			marquee(0)
			if sheen and sheenColor then sheen.Color = sheenColor end
			for _, o in ipairs(orbs) do o.part.CFrame = o.rest end
			if turret and restPivot then turret:PivotTo(restPivot) end
		end,
	}
end

local ANIMATORS = {meadow = meadowAnimator, canyon = canyonAnimator, aurora = auroraAnimator}

-- The animator for `arenaModel` (a no-op for arenas without one).
function Decor.animate(arenaModel, def, ctx)
	local make = ANIMATORS[def.id]
	if not make then return {step = function() end, stop = function() end} end
	return make(arenaModel, def, ctx)
end

---------------------------------------------------------------- lifecycle
-- Start everything for the local player. Follows the arena the player stands in
-- (arena origins are 300 studs apart along X): on entry it builds that arena's
-- SparkDecor/<id>, applies its lighting and animations; on exit it destroys them.
-- `options`: def, origin, GroundMap, arenaModel (the first arena, the Meadow),
-- reducedMotion (boolean or function), getPhase() (HUD phase name), getTarget()
-- (the local player's focus point).
function Decor.start(options)
	local GroundMap = options.GroundMap
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Perf = require(ReplicatedStorage:WaitForChild("Spark"):WaitForChild("Perf"))
	local root = workspace:FindFirstChild("SparkDecor") or Instance.new("Folder")
	root.Name = "SparkDecor"
	root.Parent = workspace
	local function reduced()
		local value = options.reducedMotion
		if type(value) == "function" then return value() == true end
		return value == true
	end
	local state = {folder = root, generation = 0}
	local current, faded = nil, {}
	local designArenas = nil
	local function defFor(model)
		if model == options.arenaModel and options.def then return options.def end
		if designArenas == nil then
			local spark = ReplicatedStorage:FindFirstChild("Spark")
			local design = spark and spark:FindFirstChild("Design")
			local module = design and design:FindFirstChild("Arenas")
			local ok, result = pcall(function() return module and require(module) end)
			designArenas = if ok and type(result) == "table" then result else {}
		end
		return designArenas[model.Name]
	end
	local function arenaAt(index)
		local world = workspace:FindFirstChild("SparkWorld")
		if not world then return nil end
		for _, child in ipairs(world:GetChildren()) do
			if child:GetAttribute("BiomeIndex") == index and child:GetAttribute("DataDriven") == true then return child end
		end
		return nil
	end
	local function originOf(model, index)
		if model == options.arenaModel and typeof(options.origin) == "Vector3" then return options.origin end
		local origin = model:GetAttribute("Origin")
		if typeof(origin) == "Vector3" then return origin end
		return Vector3.new((index - 1) * 300, 0, 0)
	end
	local function leave()
		if not current then return end
		if current.animator then current.animator.stop() end
		if current.folder then current.folder:Destroy() end
		for p in pairs(faded) do p.LocalTransparencyModifier = 0 end
		table.clear(faded)
		current = nil
	end
	-- Yields while the decor builds; a newer enter() supersedes it.
	local function enter(index)
		state.generation += 1
		local generation = state.generation
		leave()
		local model = arenaAt(index)
		local def = model and defFor(model)
		current = {index = index, model = model, def = def}
		state.current = current
		if not model or not def then return end
		local origin = originOf(model, index)
		local folder = Instance.new("Folder")
		folder.Name = def.id
		folder.Parent = root
		current.folder, current.origin = folder, origin
		Decor.applyLighting(def, 1.5)
		current.occluders = Decor.occluders(model)
		current.animator = Decor.animate(model, def, {reduced = reduced, getPhase = options.getPhase, origin = origin, folder = folder})
		local counts = Decor.build(folder, def, origin, GroundMap, false, function() return state.generation == generation end)
		if state.generation == generation then
			current.counts = counts
			state.counts = counts
		end
	end
	state.enter, state.leave = enter, leave
	local fadeAt, checkAt = 0, 0
	state.connection = RunService.RenderStepped:Connect(function(dt)
		Perf.begin("Decor")
		local target = options.getTarget and options.getTarget()
		checkAt -= dt
		if checkAt <= 0 and target then
			checkAt = 0.5
			local index = math.floor(target.X / 300 + 0.5) + 1
			if not current or current.index ~= index then task.spawn(enter, index) end
		end
		local live = current
		if live and live.animator then live.animator.step(dt, os.clock()) end
		fadeAt += dt
		if fadeAt >= 0.1 and live and live.occluders then
			fadeAt = 0
			local camera = workspace.CurrentCamera
			if camera and target then Decor.fadeStep(live.occluders, faded, camera.CFrame.Position, target) end
		end
		Perf.finish("Decor")
	end)
	local first = (options.arenaModel and options.arenaModel:GetAttribute("BiomeIndex")) or 1
	enter(first)
	return state
end

-- Visible arena parts for the F8 overlay: the arena model + its SparkDecor folder.
function Decor.countParts(arenaModel)
	local count = 0
	local decor = workspace:FindFirstChild("SparkDecor")
	for _, root in ipairs({arenaModel, decor and (decor:FindFirstChild(arenaModel.Name) or decor)}) do
		if root then
			for _, item in ipairs(root:GetDescendants()) do
				if item:IsA("BasePart") and item.Transparency < 1 then count += 1 end
			end
		end
	end
	return count
end

return Decor
