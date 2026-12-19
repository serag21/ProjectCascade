--!nocheck
-- WP-05 (SparkWorldData): the Meadow is built from design/fable/data/arenas/meadow.json.
-- Every feature exists under its id, solids have collision named <id>_Col, both
-- bank rings stand at their coordinates, Terrain is carved (no ArenaFloor disc),
-- and arena parts + client decor stay within Tuning.performance.arenaPartsVisibleMax.
-- GroundMap is checked against the analytic surface here; real raycasts are a
-- Studio-only check (World.verifyGround) because the fake engine has no geometry.
local Harness = require("./Harness")
local Sources = require("./Sources")
local check = Harness.check
local h = Harness.boot()
local e = h.engine
h:assertClean("boot")
local function load(path) return e.requireSource(path) end
local Arenas = load("ReplicatedStorage/Spark/Design/Arenas.luau")
local Tuning = load("ReplicatedStorage/Spark/Design/Tuning.luau")
local GroundMap = load("ReplicatedStorage/Spark/GroundMap.luau")
local def = Arenas.meadow
local meadow = h.world:FindFirstChild("meadow")
check(meadow ~= nil and meadow:GetAttribute("DataDriven") == true, "Meadow is data-driven")
check(meadow:GetAttribute("Ground") == "terrain", "Meadow ground is Terrain by default")
check(e.terrainOps.count > 200, "Terrain carved (" .. e.terrainOps.count .. " fills)")
check((e.terrainOps.materials["Enum.Material.Water"] or 0) > 10, "Terrain water for pond and creek")
for _, name in ipairs({"ArenaFloor", "IslandUnderside", "ChaseInfield"}) do
	check(meadow:FindFirstChild(name) == nil, "No legacy floor disc: " .. name)
end
local function parts(root)
	local n = 0
	for _, item in ipairs(root:GetDescendants()) do if item:IsA("BasePart") and item.Transparency < 1 then n += 1 end end
	return n
end
for _, f in ipairs(def.features) do
	local m = meadow:FindFirstChild(f.id)
	check(m ~= nil, "feature present: " .. f.id)
	check(m:GetAttribute("FeatureType") == f.type, "feature type " .. f.id)
	check(m:GetAttribute("Unbuilt") == nil, "feature has a builder: " .. f.id)
	if f.solid then
		local col = m:FindFirstChild(f.id .. "_Col")
		check(col ~= nil and col.CanCollide == true, "solid feature has collision: " .. f.id)
	end
end
for _, ring in ipairs(def.bankRings) do
	local m = meadow:FindFirstChild(ring.id)
	check(m ~= nil and m:GetAttribute("FeatureType") == "bank_ring", "bank ring " .. ring.id)
	local pivot = m:GetPivot().Position
	check(math.abs(pivot.X - ring.x) < 1.5 and math.abs(pivot.Z - ring.z) < 1.5, "bank ring at its coordinates " .. ring.id)
end
local hedge = meadow:FindFirstChild("boundary_hedge")
check(hedge ~= nil and #hedge:GetChildren() > 50, "boundary hedge built")
local boundaryCols = 0
for _, item in ipairs(hedge:GetChildren()) do if item.Name == "boundary_Col" then boundaryCols += 1 end end
check(boundaryCols == #def.bounds, "one boundary collision slab per bounds edge")
-- Records board wiring survives (World.setRecords writes to its SurfaceGui).
local board = meadow:FindFirstChild("records_board")
check(board and board:FindFirstChild("RecordsBoard", true) and board:FindFirstChild("Records", true), "records board surface")
-- Double-sided: the back face (seen from the spawn) mirrors the front and updates with it.
local front, back = board:FindFirstChild("Records", true), board:FindFirstChild("RecordsBack", true)
check(back ~= nil and tostring(back.Face) == "Enum.NormalId.Back" and tostring(front.Face) == "Enum.NormalId.Front", "records board readable from both sides")
local World = load("ServerScriptService/Spark/World.luau")
World.setRecords(front, {{name = "Tester", score = 4321}}, nil, "TEST HEADING")
check(back and back:FindFirstChild("Row1").Text == front:FindFirstChild("Row1").Text and string.find(back:FindFirstChild("Row1").Text, "4321") ~= nil
	and back:FindFirstChild("Heading").Text == "TEST HEADING", "setRecords updates both faces")
local serverParts = parts(meadow)
-- Client decor: build it exactly as the client does, into a scratch folder.
local Decor = load("StarterPlayer/StarterPlayerScripts/Spark/Decor.luau")
local folder = e.makeInstance("Folder")
folder.Parent = e.workspace
local counts = Decor.build(folder, def, Harness.Vector3.new(0, 0, 0), GroundMap, true)
local decorParts = parts(folder)
local budget = Tuning.performance.arenaPartsVisibleMax
check(serverParts + decorParts <= budget, string.format("Meadow parts %d + decor %d <= %d", serverParts, decorParts, budget))
check(decorParts >= 1000, "decor is substantial (" .. decorParts .. ")")
-- GroundMap: grid lookup within 0.5 stud of the analytic surface everywhere inside the bounds.
local map = GroundMap.build(def)
local worst = 0
for x = -86, 86, 2 do
	for z = -76, 74, 2 do
		if GroundMap.inPolygon(def.bounds, x, z) then
			worst = math.max(worst, math.abs(GroundMap.height(map, x, z, 50) - GroundMap.surface(def, x, z)))
		end
	end
end
check(worst <= 0.5, string.format("GroundMap within 0.5 of the surface (worst %.3f)", worst))
check(GroundMap.height(map, 4, -30, 50) > 5, "clover knoll is raised")
-- Terrain lift (GroundMap.TERRAIN_LIFT): Roblox shows the terrain surface about half a
-- voxel above a FillBlock top, so every meadow fill is carved that much lower.
local lift = GroundMap.TERRAIN_LIFT
check(type(lift) == "number" and lift > 0, "TERRAIN_LIFT is set")
local slabOk, cellFills, cellWorst = false, 0, 0
for _, op in ipairs(e.terrainOps.tops or {}) do
	if math.abs(op.x) < 150 and op.material ~= "Enum.Material.Air" and op.material ~= "Enum.Material.Water" then
		if op.sx > GroundMap.CELL then
			if math.abs(op.top + lift) < 1e-6 then slabOk = true end
		else
			cellFills += 1
			-- terrainSurface = surface outside chasms (each hole is cut to its true shape below).
			local want = math.max(GroundMap.terrainSurface(def, op.x, op.z, GroundMap.CELL / 2), -12) - lift
			cellWorst = math.max(cellWorst, math.abs(op.top - want))
		end
	end
end
check(slabOk, "base slab tops out at -TERRAIN_LIFT (the map's zero level)")
check(cellFills > 200 and cellWorst < 1e-6, string.format("%d cell fills carved TERRAIN_LIFT below the surface (worst %.6f)", cellFills, cellWorst))
-- Terrain material colours are global: each data-driven arena carves with its own
-- materials, coloured once from its own palette, so no arena recolours another.
local WorldKit = load("ServerScriptService/Spark/WorldKit.luau")
local colors = e.terrainColors or {}
local seen, arenaIds = {}, {"meadow", "canyon", "aurora"}
for index, id in ipairs(arenaIds) do
	local mats, pal = WorldKit.TERRAIN_MATERIALS[id], Arenas[id].palette
	check(mats ~= nil, id .. " has its own terrain materials")
	for role, paletteKey in pairs({ground = "ground", rim = "groundDark", path = "path"}) do
		local key = tostring(mats[role])
		local entry = colors[key]
		local want = pal[paletteKey]
		check(entry ~= nil and entry.sets == 1, string.format("%s %s material %s coloured exactly once (%s)", id, role, key, tostring(entry and entry.sets)))
		check(entry ~= nil and math.abs(entry.color.R * 255 - want[1]) < 1 and math.abs(entry.color.G * 255 - want[2]) < 1
			and math.abs(entry.color.B * 255 - want[3]) < 1, id .. " " .. role .. " colour is its palette " .. paletteKey)
	end
	for _, mat in pairs(mats) do
		check(not seen[tostring(mat)], id .. " material " .. tostring(mat) .. " is not shared with another arena")
		seen[tostring(mat)] = true
	end
	-- Every solid fill inside this arena's slot uses this arena's materials.
	local own = {["Enum.Material.Air"] = true, ["Enum.Material.Water"] = true}
	for _, mat in pairs(mats) do own[tostring(mat)] = true end
	local x0, foreign = (index - 1) * 300, 0
	for _, op in ipairs(e.terrainOps.tops or {}) do
		if math.abs(op.x - x0) < 150 and not own[op.material] then foreign += 1 end
	end
	check(foreign == 0, id .. " carves only its own materials (" .. foreign .. " foreign fills)")
end
check(GroundMap.height(map, -50, -10, 50) < -1, "pond basin is lowered")
-- Spawn is inside the bounds, on the ground, facing north.
check(Arenas.inBounds(def, def.spawn.x, def.spawn.z), "spawn inside bounds")
print(string.format("INFO meadow: serverParts=%d decorParts=%d (tufts %d, tall %d, flowers %d, reeds %d, lily %d) terrainFills=%d groundWorst=%.3f",
	serverParts, decorParts, counts.tuft, counts.tallGrass or 0, counts.flower, counts.reed, counts.lily, e.terrainOps.count, worst))
-------------------------------------------------------------------- Fizz Canyon, Aurora Arcade
-- Every feature built (none Unbuilt), solids collide, elevation (plateaus, ramps,
-- stairs, the Arch) is walkable and matches GroundMap, Terrain is carved from
-- GroundMap.terrainSurface, avoidance circles and visible solids match both ways,
-- painted lanes stay clear, Neon and part budgets hold, and the client dressing and
-- animations honour the attribute contract.
local V3 = Harness.Vector3
local TAU = math.pi * 2
local function isCylinder(p) return tostring(p.Shape) == "Enum.PartType.Cylinder" end
local function upright(p) return isCylinder(p) and math.abs(p.CFrame.RightVector.Y) > 0.9 end
-- Horizontal distance from world (x, z) to a part's footprint (upright boxes and
-- cylinders exactly; tilted parts approximately).
local function footprint(p, x, z)
	if upright(p) then
		local c = p.Position
		return math.max(0, math.sqrt((x - c.X) ^ 2 + (z - c.Z) ^ 2) - p.Size.Y / 2)
	end
	local lp = p.CFrame:PointToObjectSpace(V3.new(x, p.Position.Y, z))
	local dx, dz = math.max(0, math.abs(lp.X) - p.Size.X / 2), math.max(0, math.abs(lp.Z) - p.Size.Z / 2)
	return math.sqrt(dx * dx + dz * dz)
end
local function bottomOf(p)
	if upright(p) then return p.Position.Y - p.Size.X / 2 end
	return p.Position.Y - p.Size.Y / 2
end
-- Footprint outline samples of an upright collider (world x, z).
local function outline(p)
	local out = {}
	if upright(p) then
		local c, r = p.Position, p.Size.Y / 2
		for k = 0, 23 do
			local a = k * TAU / 24
			table.insert(out, {c.X + math.cos(a) * r, c.Z + math.sin(a) * r})
		end
	else
		local hx, hz = p.Size.X / 2, p.Size.Z / 2
		for k = 0, 7 do
			local t = -1 + k / 4
			for _, q in ipairs({{t * hx, -hz}, {t * hx, hz}, {-hx, t * hz}, {hx, t * hz}}) do
				local w = p.CFrame:PointToWorldSpace(V3.new(q[1], 0, q[2]))
				table.insert(out, {w.X, w.Z})
			end
		end
	end
	return out
end
local function fenced(blockers, x, z, slack)
	for _, b in ipairs(blockers) do
		if (x - b.x) ^ 2 + (z - b.z) ^ 2 <= (b.r + slack) ^ 2 then return true end
	end
	return false
end
local SOLID_VISUALS = {rock = true, cliff_line = true, cliff_circle = true, plateau = true, ramp = true, stairs = true,
	bridge = true, landmark_falls = true, candy_cactus = true, landmark_lantern = true, landmark_dome = true, crystal_spire = true,
	chasm = true} -- a chasm's avoidance circles stand at its striped rim
local Lighting = e.service("Lighting")
local decorBuilt = {}
for index, id in ipairs({"canyon", "aurora"}) do
	local d = Arenas[id]
	local model = h.world:FindFirstChild(id)
	check(model ~= nil and model:GetAttribute("DataDriven") == true and model:GetAttribute("Ground") == "terrain", id .. " is data-driven on Terrain")
	local origin = model:GetAttribute("Origin")
	check(origin ~= nil and math.abs(origin.X - index * 300) < 1e-6, id .. " records its origin")
	local ox = index * 300
	for _, f in ipairs(d.features) do
		local m = model:FindFirstChild(f.id)
		check(m ~= nil and m:GetAttribute("FeatureType") == f.type, id .. " feature present: " .. f.id)
		check(m ~= nil and m:GetAttribute("Unbuilt") == nil, id .. " feature has a builder: " .. f.id)
		if f.solid then
			local col = m and m:FindFirstChild(f.id .. "_Col")
			check(col ~= nil and col.CanCollide == true, id .. " solid feature has collision: " .. f.id)
		end
	end
	-- Boundary art: one collision slab per bounds edge, spanning every ground level.
	local boundary = model:FindFirstChild(if id == "canyon" then "boundary_cliffs" else "boundary_berm")
	local slabs = 0
	for _, item in ipairs(boundary and boundary:GetChildren() or {}) do if item.Name == "boundary_Col" then slabs += 1 end end
	check(boundary ~= nil and boundary:GetAttribute("FeatureType") == "boundary" and parts(boundary) > 60, id .. " boundary art built")
	check(slabs == #d.bounds, id .. " one boundary collision slab per bounds edge")
	if id == "aurora" then
		local lamps = 0
		for _, item in ipairs(boundary:GetChildren()) do if item.Name == "Marquee" and item:FindFirstChild("Bulb") then lamps += 1 end end
		check(lamps == 24, "aurora: 24 marquee lanterns on the berm (" .. lamps .. ")")
	end
	-- Elevation: plateaus, ramps and stairs, bridges.
	local elevation = GroundMap.elevation(d)
	local map = GroundMap.build(d)
	for _, p in ipairs(elevation.plateaus) do
		local pm = model:FindFirstChild(p.id)
		check(pm ~= nil and pm:GetAttribute("FeatureType") == "plateau" and pm:GetAttribute("Top") == p.y, id .. " plateau " .. p.id)
		for _, r in ipairs(p.ramps) do
			local rm = model:FindFirstChild(r.id)
			local slope
			for _, item in ipairs(rm and rm:GetChildren() or {}) do
				if item.Name == r.id .. "_Col" and item.CanCollide and item:GetAttribute("Walkable") == true and math.abs(item.CFrame.UpVector.Y) < 0.999 then slope = item end
			end
			check(rm ~= nil and rm:GetAttribute("FeatureType") == (if r.stairs then "stairs" else "ramp") and slope ~= nil, id .. " walkable " .. (if r.stairs then "stairs " else "ramp ") .. r.id)
			-- The slope collider's top plane is GroundMap's ramp (within 0.05 stud).
			local worstRamp = 0
			if slope then
				local n, top = slope.CFrame.UpVector, slope.CFrame:PointToWorldSpace(V3.new(0, slope.Size.Y / 2, 0))
				for k = 1, 9 do
					local s = r.len * k / 10
					local lx, lz = r.ax + r.ux * s, r.az + r.uz * s
					local plane = top.Y - (n.X * (ox + lx - top.X) + n.Z * (lz - top.Z)) / n.Y
					worstRamp = math.max(worstRamp, math.abs(plane - GroundMap.height(map, lx, lz)))
				end
			end
			check(slope ~= nil and worstRamp < 0.05, string.format("%s %s collider follows GroundMap (worst %.3f)", id, r.id, worstRamp))
		end
	end
	for _, dk in ipairs(elevation.decks) do
		local bm = model:FindFirstChild(dk.id)
		local deckTop
		for _, item in ipairs(bm and bm:GetChildren() or {}) do
			if item.Name == dk.id .. "_Col" and item:GetAttribute("Walkable") == true then deckTop = item.Position.Y + item.Size.Y / 2 end
		end
		check(bm ~= nil and bm:GetAttribute("FeatureType") == "bridge" and bm:GetAttribute("Occluder") == true, id .. " bridge " .. dk.id .. " built (fades as an occluder)")
		check(deckTop ~= nil and math.abs(deckTop - dk.y) < 1e-3, id .. " walkable deck at y " .. dk.y)
	end
	-- GroundMap: lookup within 0.5 of the surface inside the bounds; layers.
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(d.bounds) do
		minX, maxX = math.min(minX, p[1]), math.max(maxX, p[1])
		minZ, maxZ = math.min(minZ, p[2]), math.max(maxZ, p[2])
	end
	local worstG = 0
	for x = math.floor(minX), maxX, 2 do
		for z = math.floor(minZ), maxZ, 2 do
			if GroundMap.inPolygon(d.bounds, x, z) then
				worstG = math.max(worstG, math.abs(GroundMap.height(map, x, z) - GroundMap.surface(d, x, z)))
			end
		end
	end
	check(worstG <= 0.5, string.format("%s GroundMap within 0.5 of the surface (worst %.3f)", id, worstG))
	if id == "canyon" then
		check(math.abs(GroundMap.height(map, 0, -40) - 12) < 1e-6, "canyon: north shelf top at 12")
		check(math.abs(GroundMap.height(map, 0, 16) - 12) < 1e-6, "canyon: butte top at 12")
		local ramp = GroundMap.height(map, -62, -20)
		check(ramp > 1 and ramp < 11, string.format("canyon: ramp_w climbs (%.2f at mid-ramp)", ramp))
		check(math.abs(GroundMap.height(map, 0, -10)) < 1e-6 and math.abs(GroundMap.height(map, 0, -10, 3)) < 1e-6,
			"canyon: under the Arch, creatures (nearY nil) and low players stay on the ground")
		check(math.abs(GroundMap.height(map, 0, -10, 12) - 12) < 1e-6, "canyon: a player at deck height stands on the Arch")
		local layers = GroundMap.layersAt(map, 0, -10)
		check(#layers == 2 and math.abs(layers[1]) < 1e-6 and math.abs(layers[2] - 12) < 1e-6, "canyon: two layers under the Arch (0, 12)")
		check(math.abs(GroundMap.height(map, 40, 30)) < 1e-6, "canyon: open ground at 0")
	else
		check(math.abs(GroundMap.height(map, 0, -55) - 8) < 1e-6, "aurora: north terrace top at 8")
		local stair = GroundMap.height(map, -46, -37)
		check(stair > 0.5 and stair < 7.5, string.format("aurora: stair_w climbs (%.2f mid-flight)", stair))
		check(math.abs(GroundMap.height(map, 0, 2) - 1.5) < 1e-6, "aurora: lantern islet at 1.5")
		check(math.abs(GroundMap.height(map, 20, 10)) < 1e-6, "aurora: frost lake at 0")
	end
	-- Terrain: every cell fill is GroundMap.terrainSurface minus the lift; the plateau
	-- is carved; buttes are parts (not Terrain).
	local fills, fillWorst, raised = 0, 0, 0
	local mats = WorldKit.TERRAIN_MATERIALS[id]
	local byMaterial = {}
	for _, op in ipairs(e.terrainOps.tops or {}) do
		if math.abs(op.x - ox) < 150 and op.material ~= "Enum.Material.Air" and op.material ~= "Enum.Material.Water" and op.sx <= GroundMap.CELL then
			fills += 1
			local want = math.max(GroundMap.terrainSurface(d, op.x - ox, op.z, GroundMap.CELL / 2), -12) - lift
			fillWorst = math.max(fillWorst, math.abs(op.top - want))
			if op.top > 5 then raised += 1 end
			byMaterial[op.material] = (byMaterial[op.material] or 0) + 1
		end
	end
	check(fills > 200 and fillWorst < 1e-6, string.format("%s: %d cell fills carved from terrainSurface - lift (worst %.6f)", id, fills, fillWorst))
	check(raised > 50, id .. ": plateau Terrain carved (" .. raised .. " raised cells)")
	check((byMaterial[tostring(mats.path)] or 0) > 20, id .. ": painted lanes use the path material (" .. tostring(byMaterial[tostring(mats.path)]) .. ")")
	for _, role in ipairs({"flats", "ice"}) do
		if mats[role] then
			local key = tostring(mats[role])
			local entry, want = colors[key], WorldKit.roleColor(d, role)
			check(entry ~= nil and entry.sets == 1 and math.abs(entry.color.R - want.R) < 0.005 and math.abs(entry.color.G - want.G) < 0.005
				and math.abs(entry.color.B - want.B) < 0.005, id .. " " .. role .. " material " .. key .. " coloured once from the palette")
			check((byMaterial[key] or 0) > 10, id .. ": " .. role .. " painted (" .. tostring(byMaterial[key]) .. " cells)")
		end
	end
	-- Creature avoidance <-> visible solids, both ways.
	local blockers = WorldKit.blockerCircles(d)
	local unfenced, checked = {}, 0
	for _, item in ipairs(model:GetDescendants()) do
		if item:IsA("BasePart") and item.CanCollide and item.Name ~= "boundary_Col" then
			local kind = item.Parent:GetAttribute("FeatureType")
			local groundY = GroundMap.surface(d, item.Position.X - ox, item.Position.Z)
			local obstacle = (not item:GetAttribute("Walkable") or kind == "cliff_circle") and bottomOf(item) <= groundY + 3
			if obstacle then
				for _, q in ipairs(outline(item)) do
					checked += 1
					if not fenced(blockers, q[1] - ox, q[2], 1.2) then unfenced[item.Parent.Name] = true end
				end
			end
		end
	end
	for _, run in ipairs(GroundMap.cliffRuns(d)) do
		if not run.outside then
			local pts = run.points
			for i = 1, #pts - 1 do
				local a, b = pts[i], pts[i + 1]
				local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
				for k = 0, math.ceil(len) do
					local t = k / math.max(1, math.ceil(len))
					checked += 1
					if not fenced(blockers, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, 1.2) then unfenced["cliff " .. run.plateau] = true end
				end
			end
		end
	end
	local missing = {}
	for name in pairs(unfenced) do table.insert(missing, name) end
	table.sort(missing)
	check(#missing == 0 and checked > 100, id .. ": every solid footprint and cliff face is fenced by avoidance circles (" .. checked .. " samples; unfenced: " .. table.concat(missing, ", ") .. ")")
	local visuals = {}
	for _, child in ipairs(model:GetChildren()) do
		if SOLID_VISUALS[child:GetAttribute("FeatureType") or ""] then
			for _, item in ipairs(child:GetDescendants()) do
				if item:IsA("BasePart") and item.Transparency < 1 then table.insert(visuals, item) end
			end
		end
	end
	local phantom = 0
	for _, b in ipairs(blockers) do
		local near = false
		for _, p in ipairs(visuals) do
			if footprint(p, ox + b.x, b.z) <= b.r + 1.5 then near = true; break end
		end
		if not near then phantom += 1 end
	end
	check(#blockers > 40 and phantom == 0, id .. ": every avoidance circle stands at a visible solid (" .. #blockers .. " circles, " .. phantom .. " without)")
	-- Painted lanes (Zip Tail laps THE RUN with the hard constraint): no avoidance
	-- circle's keep-out (r + 2.5) reaches a lane's centreline.
	local laneClear = math.huge
	for _, lane in ipairs(GroundMap.LANES[id] or {}) do
		for _, route in ipairs(d.routes) do
			if route.id == lane.route then
				for _, b in ipairs(blockers) do
					laneClear = math.min(laneClear, GroundMap.polylineDistance(route.points, b.x, b.z, route.closed == true) - b.r - 2.5)
				end
			end
		end
	end
	check(laneClear >= 0, string.format("%s: avoidance keeps off the painted lanes (min clearance %.2f)", id, laneClear))
	if id == "canyon" then
		-- The Arch: nothing solid below 10 studs over THE RUN where the deck spans it.
		local low, samples = 0, 0
		for _, route in ipairs(d.routes) do
			if route.id == "the_run" then
				local pts = route.points
				for i = 1, #pts - (if route.closed then 0 else 1) do
					local a, b = pts[i], pts[i % #pts + 1]
					for k = 0, 19 do
						local x, z = a[1] + (b[1] - a[1]) * k / 20, a[2] + (b[2] - a[2]) * k / 20
						if GroundMap.deckAt(d, x, z) then
							samples += 1
							for _, item in ipairs(model:GetDescendants()) do
								if item:IsA("BasePart") and item.CanCollide and footprint(item, ox + x, z) < 1e-6
									and bottomOf(item) < GroundMap.height(map, x, z) + 10 - 1e-3 and item.Position.Y + 0.5 > 0.5 then
									low += 1
								end
							end
						end
					end
				end
			end
		end
		check(samples > 3 and low == 0, string.format("canyon: THE RUN passes under the Arch with 10 studs clear (%d samples, %d low)", samples, low))
		local pier = model:FindFirstChild("arch_pier")
		check(pier and (pier:GetAttribute("Height") or 99) <= 10 + 1e-6, "canyon: the Arch pier stops under the deck")
	end
	-- Neon budget (visual direction: <= 40 lit parts per arena; hidden geyser columns excluded).
	local neon = 0
	for _, item in ipairs(model:GetDescendants()) do
		if item:IsA("BasePart") and item.Transparency < 1 and tostring(item.Material) == "Enum.Material.Neon" then neon += 1 end
	end
	check(neon <= 40, id .. " Neon parts <= 40 (" .. neon .. ")")
	-- Client decor: budget, placement, no collision.
	local scratch = e.makeInstance("Folder")
	scratch.Parent = e.workspace
	local decorCounts = Decor.build(scratch, d, V3.new(ox, 0, 0), GroundMap, true)
	local server, decor = parts(model), parts(scratch)
	decorBuilt[id] = decor
	check(server + decor <= budget, string.format("%s parts %d + decor %d <= %d", id, server, decor, budget))
	check(decor >= 700, id .. " decor is substantial (" .. decor .. ")")
	local misplaced, colliding, riskMisplaced = 0, 0, 0
	for _, item in ipairs(scratch:GetDescendants()) do
		if item:IsA("BasePart") and item.Transparency < 1 then
			if item.CanCollide or item.CanQuery or item.CanTouch then colliding += 1 end
			local x, z = item.Position.X - ox, item.Position.Z
			local bad = GroundMap.laneDistance(d, x, z) <= 0 or GroundMap.nearCliff(d, x, z, 1) or (x - d.spawn.x) ^ 2 + (z - d.spawn.z) ^ 2 < 16
			for _, ring in ipairs(d.bankRings) do
				if (x - ring.x) ^ 2 + (z - ring.z) ^ 2 < 25 then bad = true end
			end
			for _, f in ipairs(d.features) do
				if f.type == "ice" and ((x - f.x) / f.rx) ^ 2 + ((z - f.z) / f.rz) ^ 2 < 1 then bad = true end
			end
			if GroundMap.chasmAt(d, x, z, 1.5) then bad = true; riskMisplaced += 1 end
			if bad then misplaced += 1 end
		end
	end
	check(colliding == 0, id .. " decor never collides, queries or touches")
	check(misplaced == 0, id .. " decor stays off lanes, cliffs, ramps, stairs, bank rings, the spawn, the ice and chasms (" .. misplaced .. " misplaced, "
		.. riskMisplaced .. " in a chasm)")
	local parts1 = {}
	for k, v in pairs(decorCounts) do table.insert(parts1, k .. " " .. tostring(v)) end
	table.sort(parts1)
	local byType = {}
	for _, child in ipairs(model:GetChildren()) do
		local t = child:GetAttribute("FeatureType") or child.Name
		byType[t] = (byType[t] or 0) + parts(child)
	end
	local list = {}
	for t, n in pairs(byType) do table.insert(list, t .. "=" .. n) end
	table.sort(list)
	print(string.format("INFO %s: serverParts=%d decorParts=%d (%s) neon=%d blockers=%d cellFills=%d groundWorst=%.3f laneClear=%.2f | %s",
		id, server, decor, table.concat(parts1, ", "), neon, #blockers, fills, worstG, laneClear, table.concat(list, " ")))
	scratch:Destroy()
end
-------------------------------------------------------------------- Risk pieces (2026-12-18)
-- Chasms: Terrain cut to the true shape (Air from the floor up through the rim, a
-- dark floor below), striped rim just outside the edge, warning posts, a walkable
-- void floor, a bounded mist emitter and a checkpoint pad on rim-level ground;
-- nothing at the rim collides (no invisible walls). Obstacles: a visible track and a
-- body that never collides, posed by RiskFx from the same Risk.pose the server tests.
local Risk = load("ReplicatedStorage/Spark/Risk.luau")
local RiskFx = load("StarterPlayer/StarterPlayerScripts/Spark/RiskFx.luau")
RiskFx.use(Risk, GroundMap)
local cylinders = e.terrainOps.cylinders or {}
local riskInfo = {}
for index, id in ipairs({"meadow", "canyon", "aurora"}) do
	local d = Arenas[id]
	local model = h.world:FindFirstChild(id)
	local ox = (index - 1) * 300
	local pits = GroundMap.chasms(d)
	check(#pits >= 1, id .. ": at least one chasm")
	for _, pit in ipairs(pits) do
		local m = model:FindFirstChild(pit.id)
		check(m ~= nil and m:GetAttribute("FeatureType") == "chasm", id .. " chasm model " .. pit.id)
		local glow, dark, posts, stripeWorst, rimCollide = 0, 0, 0, 0, 0
		local floorOk, mistOk, pad = false, false, false
		for _, item in ipairs(m:GetDescendants()) do
			if item:IsA("BasePart") then
				local x, z = item.Position.X - ox, item.Position.Z
				if item.Name == "RimGlow" or item.Name == "RimDark" then
					if item.Name == "RimGlow" then glow += 1 else dark += 1 end
					local dist = GroundMap.chasmDistance(pit, x, z)
					stripeWorst = math.max(stripeWorst, math.abs(dist - 0.55))
				elseif item.Name == "WarnPost" then
					posts += 1
				elseif item.Name == "VoidFloor" then
					local top = item.Position.Y + (if tostring(item.Shape) == "Enum.PartType.Cylinder" then item.Size.X else item.Size.Y) / 2
					floorOk = item.CanCollide and item:GetAttribute("Walkable") == true and math.abs(top - pit.floor) < 0.5
				elseif item.Name == "PadRing" then
					pad = true
				end
				if item.CanCollide and item.Name ~= "VoidFloor" then rimCollide += 1 end
			elseif item:IsA("ParticleEmitter") and item.Name == "Mist" then
				mistOk = item.Rate <= 5 and item.Lifetime.Max <= 4
			end
		end
		check(glow >= 6 and math.abs(glow - dark) <= 2, string.format("%s %s: striped rim (%d bright, %d dark)", id, pit.id, glow, dark))
		check(stripeWorst < 0.2, string.format("%s %s: every stripe sits just outside the edge (worst %.3f)", id, pit.id, stripeWorst))
		check(posts == 4, id .. " " .. pit.id .. ": four warning posts")
		check(rimCollide == 0, id .. " " .. pit.id .. ": nothing at the rim collides (no invisible walls)")
		check(floorOk, id .. " " .. pit.id .. ": walkable void floor at the GroundMap floor")
		check(mistOk, id .. " " .. pit.id .. ": bounded mist emitter")
		local cp = pit.checkpoints[1]
		check(pad and m:GetAttribute("Checkpoint1") ~= nil and math.abs(m:GetAttribute("Checkpoint1").X - (ox + cp.x)) < 1e-6,
			id .. " " .. pit.id .. ": checkpoint pad built where Risk respawns")
		-- Terrain: Air from the floor (minus the lift) up past the rim, then a floor fill.
		local lift = GroundMap.TERRAIN_LIFT
		local cutAir, cutFloor = false, false
		local function spans(op, r)
			return math.abs(op.radius - r) < 1e-6 and op.bottom <= pit.floor - lift + 1e-6 and op.top >= pit.rim - lift + 1
		end
		if pit.points then
			for _, q in ipairs({pit.points[1], pit.points[#pit.points]}) do
				local found = false
				for _, op in ipairs(cylinders) do
					if op.material == "Enum.Material.Air" and math.abs(op.x - ox - q[1]) < 1e-6 and math.abs(op.z - q[2]) < 1e-6 and spans(op, pit.half) then found = true end
				end
				check(found, id .. " " .. pit.id .. ": round end cut at " .. q[1] .. "," .. q[2])
			end
			local a, b = pit.points[1], pit.points[2]
			for _, op in ipairs(e.terrainOps.tops or {}) do
				if math.abs(op.x - ox - (a[1] + b[1]) / 2) < 1e-6 and math.abs(op.z - (a[2] + b[2]) / 2) < 1e-6 then
					if op.material == "Enum.Material.Air" and math.abs(op.sz - pit.half * 2) < 1e-6 and op.bottom <= pit.floor - lift + 1e-6 then cutAir = true end
					if op.material ~= "Enum.Material.Air" and math.abs(op.top - (pit.floor - lift)) < 1e-6 then cutFloor = true end
				end
			end
		else
			for _, op in ipairs(cylinders) do
				if math.abs(op.x - ox - pit.x) < 1e-6 and math.abs(op.z - pit.z) < 1e-6 then
					if op.material == "Enum.Material.Air" and spans(op, pit.r) then cutAir = true end
					if op.material ~= "Enum.Material.Air" and math.abs(op.top - (pit.floor - lift)) < 1e-6 then cutFloor = true end
				end
			end
		end
		check(cutAir and cutFloor, id .. " " .. pit.id .. ": Terrain cut to the true shape with a floor")
		-- The client lookup grid reports the floor inside and rim-level ground just outside.
		local map = GroundMap.build(d)
		check(math.abs(GroundMap.height(map, pit.cx, pit.cz) - pit.floor) < 1e-6, id .. " " .. pit.id .. ": client map knows the hole")
	end
	-- Crumbling crossings: walkable slabs flush with the rim, a deck layer in the map.
	for _, cr in ipairs(GroundMap.crossings(d)) do
		local m = model:FindFirstChild(cr.id)
		check(m ~= nil and m:GetAttribute("FeatureType") == "crumble" and m:GetAttribute("Tiles") == cr.tiles, id .. " crossing " .. cr.id .. " built")
		local slabs, worstTop = 0, 0
		for i = 1, cr.tiles do
			local slab = m:FindFirstChild("Slab" .. i)
			if slab and slab.CanCollide and slab:GetAttribute("Walkable") == true and slab:GetAttribute("Crumble") == "solid" then
				slabs += 1
				worstTop = math.max(worstTop, math.abs(slab.Position.Y + slab.Size.Y / 2 - cr.y))
				local along = (slab.Position.X - ox - cr.ax) * cr.ux + (slab.Position.Z - cr.az) * cr.uz
				check(along > 0 and along < cr.len, id .. " " .. cr.id .. " slab " .. i .. " over the crossing")
			end
		end
		check(slabs == cr.tiles and worstTop < 1e-3, string.format("%s %s: %d walkable slabs flush with the rim (worst %.4f)", id, cr.id, slabs, worstTop))
		local mx, mz = (cr.ax + cr.bx) / 2, (cr.az + cr.bz) / 2
		local map = GroundMap.build(d)
		check(GroundMap.chasmAt(d, mx, mz) ~= nil, id .. " " .. cr.id .. " crosses its chasm")
		check(math.abs(GroundMap.height(map, mx, mz, cr.y + 0.5) - cr.y) < 1e-6, id .. " " .. cr.id .. ": a player at slab level stands on it")
		check(math.abs(GroundMap.height(map, mx, mz) - cr.chasm.floor) < 1e-6, id .. " " .. cr.id .. ": creatures and fallers see the floor")
		check(math.abs(GroundMap.height(map, mx, mz, cr.chasm.floor + 2) - cr.chasm.floor) < 1e-6, id .. " " .. cr.id .. ": under the slabs is the floor")
		-- The client shakes a slab the server marks "shake" and puts it back after.
		local anim = RiskFx.animate(model, d, {clock = function() return 0 end, reduced = function() return false end, origin = V3.new(ox, 0, 0)})
		anim.step(0, 0)
		local slab = m:FindFirstChild("Slab1")
		local base, color = slab.CFrame, slab.Color
		slab:SetAttribute("Crumble", "shake")
		anim.step(0, 0.5)
		check((slab.Position - base.Position).Magnitude > 1e-4 and (slab.Position - base.Position).Magnitude <= RiskFx.SHAKE * 2 and slab.Color ~= color,
			id .. " " .. cr.id .. ": a shaking slab jitters and warms")
		slab:SetAttribute("Crumble", "solid")
		anim.step(0, 0.6)
		check((slab.Position - base.Position).Magnitude < 1e-6 and slab.Color == color, id .. " " .. cr.id .. ": restored after the shake")
		anim.stop()
		riskInfo[#riskInfo + 1] = string.format("%s %s %d slabs", id, cr.id, cr.tiles)
	end
	-- Obstacles.
	for _, o in ipairs(Risk.obstacles(d)) do
		local m = model:FindFirstChild(o.id)
		local body = m and m:FindFirstChild("Body")
		check(m ~= nil and m:GetAttribute("FeatureType") == o.kind and body ~= nil, id .. " obstacle " .. o.id .. " built with a body")
		local colliding, visible = 0, 0
		for _, item in ipairs(m:GetDescendants()) do
			if item:IsA("BasePart") then
				if item.CanCollide or item.CanTouch then colliding += 1 end
				if item.Transparency < 1 then visible += 1 end
			end
		end
		check(colliding == 0, id .. " " .. o.id .. ": nothing collides (the server hit-tests Risk.pose)")
		check((m:FindFirstChild("Track") or m:FindFirstChild("ArcMark")) ~= nil and visible >= 8, id .. " " .. o.id .. ": a visible track (" .. visible .. " parts)")
		local t = 3.3
		local anim = RiskFx.animate(model, d, {clock = function() return t end, reduced = function() return true end, origin = V3.new(ox, 0, 0)})
		anim.step(0, 0)
		local pose = Risk.pose(o, t)
		local probe = body:FindFirstChild(if o.kind == "swing" then "Lantern" else "Pivot")
		local want = V3.new(ox + pose.x, pose.y, pose.z)
		check(probe ~= nil and (probe.Position - want).Magnitude < 1e-3, string.format("%s %s: RiskFx poses the body where Risk.pose says (off %.4f)", id, o.id,
			probe and (probe.Position - want).Magnitude or -1))
		-- Over one period the body sweeps most of its track (sampled at quarter periods).
		local seen, spread = {}, 0
		for k = 0, 3 do
			t = k * o.period / 4
			anim.step(0, 0)
			for _, q in ipairs(seen) do spread = math.max(spread, (probe.Position - q).Magnitude) end
			table.insert(seen, probe.Position)
		end
		check(spread > o.len * 0.6, string.format("%s %s: it moves with the clock (sweeps %.1f of %.1f)", id, o.id, spread, o.len))
		anim.stop()
		riskInfo[#riskInfo + 1] = string.format("%s %s period %.0fs track %.0f", id, o.id, o.period, o.len)
	end
end
-- Meadow decor (built above) stays out of the sinkhole and off the hay track.
local meadowRisk = 0
for _, item in ipairs(folder:GetDescendants()) do
	if item:IsA("BasePart") and item.Transparency < 1 then
		local x, z = item.Position.X, item.Position.Z
		if GroundMap.chasmAt(def, x, z, 1.5) then meadowRisk += 1 end
		for _, o in ipairs(Risk.obstacles(def)) do
			if GroundMap.segDist(x, z, o.ax, o.az, o.bx, o.bz) < o.r + 0.5 then meadowRisk += 1 end
		end
	end
end
check(meadowRisk == 0, "meadow decor stays out of the sinkhole and off the hay track (" .. meadowRisk .. ")")
-- Reduced motion stops the chasm mist; obstacles keep moving (they are gameplay).
do
	local mist = h.world:FindFirstChild("meadow"):FindFirstChild("sinkhole"):FindFirstChild("Mist", true)
	local calm = RiskFx.animate(h.world:FindFirstChild("meadow"), def, {clock = function() return 1 end, reduced = function() return true end, origin = V3.new(0, 0, 0)})
	calm.step(0, 0)
	check(mist ~= nil and mist.Enabled == false, "reduced motion: chasm mist off")
	calm.stop()
	check(mist.Enabled == true, "mist back on when the animator stops")
end
print("INFO risk: " .. table.concat(riskInfo, "; "))
-- Client lifecycle: SparkDecor/<arena> follows the local player between arenas;
-- lighting follows; the animations follow the server attribute contract.
local target = V3.new(0, 3, 40)
local started
e.spawn(function()
	started = Decor.start({def = def, origin = V3.new(0, 0, 0), GroundMap = GroundMap, arenaModel = meadow, reducedMotion = false,
		getPhase = function() return "GATHER" end, getTarget = function() return target end})
end)
e.advance(2)
local decorRoot = e.workspace:FindFirstChild("SparkDecor")
check(decorRoot ~= nil and decorRoot:FindFirstChild("meadow") ~= nil and parts(decorRoot:FindFirstChild("meadow")) == decorParts,
	"Meadow decor builds under SparkDecor/meadow, identical to Decor.build")
local canyon, aurora = h.world:FindFirstChild("canyon"), h.world:FindFirstChild("aurora")
target = V3.new(300, 15, -40)
e.advance(3)
check(decorRoot:FindFirstChild("meadow") == nil and decorRoot:FindFirstChild("canyon") ~= nil
	and parts(decorRoot:FindFirstChild("canyon")) == decorBuilt.canyon, "entering the Canyon swaps the Meadow decor for the Canyon's")
check(math.abs(Lighting.ClockTime - Arenas.canyon.lighting.clockTime) < 1e-6, "Canyon lighting applied on entry")
local geyser = canyon:FindFirstChild("geyser_w")
local glow, spout = geyser:FindFirstChild("Glow"), geyser:FindFirstChild("Column")
local glowRest = glow.Transparency
check(spout.Transparency == 1, "geyser column hidden at rest")
geyser:SetAttribute("Geyser", "telegraph")
e.advance(1.6)
check(glow.Transparency < glowRest - 0.3, "Geyser = telegraph: the glow rises")
geyser:SetAttribute("Geyser", "erupt")
e.advance(0.4)
check(spout.Transparency < 0.5 and spout.Size.X > 20, "Geyser = erupt: the fizz column stands")
e.advance(1.3)
check(spout.Transparency == 1, "the column is gone after ~1.2 s (plus fade)")
geyser:SetAttribute("Geyser", nil)
e.advance(0.2)
check(glow.Transparency == glowRest, "Geyser = nil: back to idle")
-- "Glow" on mounds and rest stones is the server's (Main writes it every herd tick),
-- so these checks step a client animator directly between ticks.
local probe = Decor.animate(canyon, Arenas.canyon, {reduced = function() return false end, getPhase = function() return "GRAZE" end,
	origin = V3.new(300, 0, 0)})
local mound = canyon:FindFirstChild("mound_1")
local dome = mound:FindFirstChild("Dome")
local domeY = dome.Size.Y
local moundGlow = mound:GetAttribute("Glow")
mound:SetAttribute("Glow", true)
probe.step(0.1, 50)
check(dome.Size.Y > domeY * 1.3, "mound Glow = true bulges the dome")
mound:SetAttribute("Glow", false)
probe.step(0.1, 50.1)
check(math.abs(dome.Size.Y - domeY) < 1e-6, "mound Glow = false settles it")
mound:SetAttribute("Glow", moundGlow)
local rest = canyon:FindFirstChild("rest_w")
local restGlow = rest:GetAttribute("Glow")
rest:SetAttribute("Glow", true)
probe.step(0.1, 50.2)
check(rest:FindFirstChild("GlowRing").Transparency == 0, "rest stone Glow = true lights its ring")
rest:SetAttribute("Glow", false)
probe.step(0.1, 50.3)
check(rest:FindFirstChild("GlowRing").Transparency == 0.6, "rest stone Glow = false dims it")
rest:SetAttribute("Glow", restGlow)
probe.stop()
target = V3.new(600, 3, 40)
e.advance(3)
check(decorRoot:FindFirstChild("canyon") == nil and decorRoot:FindFirstChild("aurora") ~= nil
	and parts(decorRoot:FindFirstChild("aurora")) == decorBuilt.aurora, "entering the Aurora swaps the decor again")
check(#decorRoot:GetChildren() == 1, "only the current arena's decor exists")
check(math.abs(Lighting.ClockTime - Arenas.aurora.lighting.clockTime) < 1e-6, "Aurora lighting applied on entry")
local curtains = decorRoot:FindFirstChild("aurora"):FindFirstChild("AuroraCurtains")
local beams = 0
for _, item in ipairs(curtains and curtains:GetChildren() or {}) do if item:IsA("Beam") then beams += 1 end end
check(beams == 8, "eight aurora curtains")
local flame = aurora:FindFirstChild("aurora_lantern"):FindFirstChild("Flame")
local orb = flame:FindFirstChildWhichIsA("BasePart")
local violet = Harness.Color3.fromRGB(178, 140, 255)
check(math.abs(orb.Color.R - violet.R) < 0.03 and math.abs(orb.Color.G - violet.G) < 0.03 and math.abs(orb.Color.B - violet.B) < 0.03,
	"lantern flame shows the GATHER colour")
local berm = aurora:FindFirstChild("boundary_berm")
local bulb = berm:FindFirstChild("Marquee"):FindFirstChild("Bulb")
local before = tostring(bulb.Material)
e.advance(0.9)
check(tostring(bulb.Material) ~= before, "marquee lanterns chase")
local observatory = aurora:FindFirstChild("observatory")
local slit = observatory:FindFirstChild("Turret"):FindFirstChild("Slit")
observatory:SetAttribute("SlitTarget", V3.new(60, 0, -20))
e.advance(8)
check(slit.Position.X > 600 + 2, "observatory slit turns toward its SlitTarget")
local marker = aurora:FindFirstChild("lake_mark_w")
marker:SetAttribute("Glow", true)
e.advance(0.1)
check(marker:FindFirstChild("Star").Transparency == 0, "lake marker Glow = true lights its star")
marker:SetAttribute("Glow", nil)
e.advance(0.1)
check(marker:FindFirstChild("Star").Transparency == 0.55, "lake marker without Glow is dim")
target = V3.new(0, 3, 40)
e.advance(3)
check(decorRoot:FindFirstChild("aurora") == nil and decorRoot:FindFirstChild("meadow") ~= nil
	and parts(decorRoot:FindFirstChild("meadow")) == decorParts, "back in the Meadow: same decor rebuilt")
check(math.abs(Lighting.ClockTime - Arenas.meadow.lighting.clockTime) < 1e-6, "Meadow lighting restored")
started.connection:Disconnect()
started.leave()
check(#decorRoot:GetChildren() == 0, "leaving destroys the decor")
-- Reduced motion: no marquee chase and no flame twist.
local calm = Decor.animate(aurora, Arenas.aurora, {reduced = function() return true end, getPhase = function() return "GRAZE" end,
	origin = V3.new(600, 0, 0)})
local orbAt, bulbBefore = orb.Position, tostring(bulb.Material)
for k = 1, 10 do calm.step(0.5, 100 + k * 0.5) end
check((orb.Position - orbAt).Magnitude < 1e-6 and tostring(bulb.Material) == bulbBefore, "reduced motion: flame and marquee hold still")
calm.stop()
observatory:SetAttribute("SlitTarget", nil)
h:assertClean("decor lifecycle")
h:report("worlddata")
print("PASS ScenarioM_WorldData: " .. Harness.count() .. " checks")
