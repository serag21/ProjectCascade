-- Layered ground height per arena (WP-05). Pure and shared: the server carves
-- Terrain from GroundMap.terrainSurface, and both server and client build the
-- same 4-stud lookup grid, so creature heights, ribbon ground levels (g) and the
-- Terrain agree by construction. In Studio the server additionally samples real
-- raycasts against the map once at start (World.verifyGround) and logs the deviation.
--
-- Elevation (arenas/<id>.json "elevation"):
--   hill     smooth bump (Meadow).
--   plateau  flat top at y over a polygon `poly` or a circle x/z/r, with straight
--            `ramps` {from, to, width} rising linearly from the ground at `from` to
--            the top where the ramp axis meets the outline. Plateaus higher than
--            CLIFF_MIN end in vertical cliffs (WorldKit builds the faces and the
--            colliders, GroundMap.cliffRuns lists them); lower ones get a walkable
--            BEVEL. Outline stretches within PLATEAU_SNAP of the bounds move onto the
--            bounds (no trench behind a terrace), and the top continues outside.
--   bridge   a deck at y over the segment from -> to (width): a second layer.
-- Chasms (features of type "chasm", 2026-12-18 risk pass): a sinkhole / rift / ice
-- hole whose ground drops `depth` studs below its rim. The footprint is a circle
-- x/z/r or a band (points + width). surface and height report the floor at points
-- inside it, exactly, so server, client and camera agree; terrainSurface (the 4-stud
-- cells) ignores chasms and WorldKit.carveTerrain cuts each hole to its true shape
-- afterwards (cylinders and boxes, not square cells). Risk.luau owns the
-- fall/respawn/spill rules.
-- height(map, x, z, nearY) returns the ground of the layer under nearY: the deck
-- only for callers at its level (players on the Arch); creatures pass nearY nil and
-- stay on the ground below it (10_PLAY_PATTERNS 5.6). Plateau tops and ramps are
-- part of the ground layer and are evaluated exactly (sharp cliff edges); the grid
-- holds the smooth base surface. Coordinates are arena-relative studs.
local GroundMap = {}

GroundMap.CELL = 4
GroundMap.WATER_DEPTH = 1.5 -- basin floor below the surrounding ground
GroundMap.WATER_LEVEL = -0.35 -- water surface (ankle deep)
-- Roblox smooth Terrain showed its surface about half a voxel (2 studs) above the top
-- of each FillBlock in a Studio play test on 2026-12-14: Sparks rooted on this map
-- stood 1.5-2.0 studs under the visible ground, and World.verifyGround found every
-- meadow ray more than 0.5 stud off. WorldKit carves every fill this much lower so the
-- visible ground matches the map. verifyGround prints the signed mean offset on each
-- Studio play: if it is not near 0, adjust this value by it.
GroundMap.TERRAIN_LIFT = 2
GroundMap.RIM_SLOPE = 0.35 -- ground rise per stud outside the bounds ring
GroundMap.RIM_MAX = 9
GroundMap.CLIFF_MIN = 3 -- plateaus at most this high get a walkable bevel, not cliffs
GroundMap.BEVEL = 2.5 -- width of that bevel
GroundMap.PLATEAU_SNAP = 10 -- outline points this close to the bounds move onto them
-- Cliff faces reach this far into the plateau. Terrain under a cliff top is carved
-- only where a whole 4-stud cell is covered (terrainSurface), so the voxel edge sits
-- up to one cell diagonal (5.7 studs) inside the outline; the faces cover that.
GroundMap.CLIFF_DEPTH = 6
GroundMap.CHASM_DEPTH = 12 -- default; WorldKit's Terrain reaches 12 studs down

local TAU = math.pi * 2

local function smooth(t) -- 1 at the centre, 0 at the edge, zero slope at both ends
	t = math.clamp(t, 0, 1)
	return 0.5 * (1 + math.cos(math.pi * t))
end

local function segDist(px, pz, ax, az, bx, bz)
	local dx, dz = bx - ax, bz - az
	local l2 = dx * dx + dz * dz
	local u = if l2 == 0 then 0 else math.clamp(((px - ax) * dx + (pz - az) * dz) / l2, 0, 1)
	local qx, qz = ax + dx * u - px, az + dz * u - pz
	return math.sqrt(qx * qx + qz * qz)
end
GroundMap.segDist = segDist

-- Distance to a polyline of {x, z} pairs (open) or the bounds ring (closed).
function GroundMap.polylineDistance(points, x, z, closed)
	local best = math.huge
	local n = #points
	local last = if closed then n else n - 1
	for i = 1, last do
		local a, b = points[i], points[i % n + 1]
		local d = segDist(x, z, a[1], a[2], b[1], b[2])
		if d < best then best = d end
	end
	return best
end

local function inPolygon(poly, x, z)
	local inside = false
	local n = #poly
	for i = 1, n do
		local a, b = poly[i], poly[i % n + 1]
		if (a[2] > z) ~= (b[2] > z) and x < (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2]) + a[1] then
			inside = not inside
		end
	end
	return inside
end
GroundMap.inPolygon = inPolygon

-- Nearest point on a closed ring: x, z, distance, segment index.
local function nearestOnRing(ring, x, z)
	local best, bx, bz, bi = math.huge, x, z, 0
	local n = #ring
	for i = 1, n do
		local a, b = ring[i], ring[i % n + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local l2 = dx * dx + dz * dz
		local u = if l2 == 0 then 0 else math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / l2, 0, 1)
		local qx, qz = a[1] + dx * u, a[2] + dz * u
		local d2 = (qx - x) ^ 2 + (qz - z) ^ 2
		if d2 < best then best, bx, bz, bi = d2, qx, qz, i end
	end
	return bx, bz, math.sqrt(best), bi
end
GroundMap.nearestOnRing = nearestOnRing

-- Water depth factor 0..1 at (x, z): 1 inside a pond/creek, easing over a 3.5-stud bank
-- (gentle enough for 4-stud Terrain voxels and for wading out).
function GroundMap.waterFactor(arena, x, z)
	local best = 0
	for _, f in ipairs(arena.features or {}) do
		if f.type == "water" and f.rx then
			local k = math.sqrt(((x - f.x) / f.rx) ^ 2 + ((z - f.z) / f.rz) ^ 2)
			local edge = (k - 1) * math.min(f.rx, f.rz) -- studs outside the ellipse (negative inside)
			best = math.max(best, math.clamp(1 - (edge + 1.5) / 3.5, 0, 1))
		elseif f.type == "water_band" and f.points then
			local d = GroundMap.polylineDistance(f.points, x, z, false) - (f.width or 6) / 2
			best = math.max(best, math.clamp(1 - (d + 1) / 3.5, 0, 1))
		end
	end
	return best
end

-- The analytic ground surface (top of the playable ground) at arena-relative x, z.
-- Visual-only sand trail from the spawn gate to the north bank ring (render reference).
GroundMap.TRAILS = {
	meadow = {{0, 70}, {0, 58}, {8, 49}, {2, 34}, {0, 16}, {0, 1}, {-3, -14}, {-6, -40}, {-2, -64}},
}

-- Painted lanes (Terrain path material, kept clear of dressing): THE RUN, the
-- Canyon's Zip Tail circuit, and the Aurora's two one-way wind lanes.
GroundMap.LANES = {
	canyon = {{route = "the_run", width = 9}},
	aurora = {{route = "wind_west", width = 7}, {route = "wind_east", width = 7}},
}

-- Gentle rolling noise (amplitude < 0.8 studs) so open ground is not a table top.
function GroundMap.roll(x, z)
	return 0.45 * math.sin(x * 0.06) * math.cos(z * 0.05) + 0.3 * math.sin((x + z) * 0.11)
end

-- Ground rise outside the bounds ring (0 inside).
function GroundMap.rimRise(arena, x, z)
	if arena.bounds and not inPolygon(arena.bounds, x, z) then
		local d = GroundMap.polylineDistance(arena.bounds, x, z, true)
		return math.min(GroundMap.RIM_MAX, math.max(0, d - 3) * GroundMap.RIM_SLOPE)
	end
	return 0
end

-- Roll, hills, water basins and the rim: the surface without plateaus or ramps.
function GroundMap.baseSurface(arena, x, z)
	local y = if arena.id == "meadow" then GroundMap.roll(x, z) else 0
	for _, e in ipairs(arena.elevation or {}) do
		if e.type == "hill" then
			local d = math.sqrt((x - e.x) ^ 2 + (z - e.z) ^ 2)
			if d < e.r then y += e.y * smooth(d / e.r) end
		end
	end
	local water = GroundMap.waterFactor(arena, x, z)
	if water > 0 then y -= GroundMap.WATER_DEPTH * water end
	if arena.bounds and not inPolygon(arena.bounds, x, z) then
		local d = GroundMap.polylineDistance(arena.bounds, x, z, true)
		y = math.max(y, y + math.min(GroundMap.RIM_MAX, math.max(0, d - 3) * GroundMap.RIM_SLOPE))
	end
	return y
end

---------------------------------------------------------------- elevation
-- Compiled once per arena table (pure data, never mutated at runtime).
local compiled = setmetatable({}, {__mode = "k"})

local function pushPoint(list, x, z, snapped)
	local last = list[#list]
	if last and math.abs(last[1] - x) < 1e-4 and math.abs(last[2] - z) < 1e-4 then
		if snapped == false then last[3] = false end
		return
	end
	table.insert(list, {x, z, snapped})
end

-- Drops points that lie on the line between their neighbours (same snap flag).
local function simplify(points, tolerance)
	if #points < 3 then return points end
	local out = {points[1]}
	for i = 2, #points - 1 do
		local prev, cur, nxt = out[#out], points[i], points[i + 1]
		local same = prev[3] == cur[3] and cur[3] == nxt[3]
		local dx, dz = nxt[1] - prev[1], nxt[2] - prev[2]
		local forward = (cur[1] - prev[1]) * dx + (cur[2] - prev[2]) * dz > 0 and (nxt[1] - cur[1]) * dx + (nxt[2] - cur[2]) * dz > 0
		if not (same and forward and segDist(cur[1], cur[2], prev[1], prev[2], nxt[1], nxt[2]) < tolerance) then
			table.insert(out, cur)
		end
	end
	table.insert(out, points[#points])
	return out
end

-- The plateau outline with stretches near the bounds moved onto the bounds.
-- Returns a closed ring of {x, z, snapped}.
local function extendOutline(poly, bounds)
	local out = {}
	local m = if bounds then #bounds else 0
	local prevSeg, firstSeg = nil, nil
	local function corner(seg)
		if prevSeg and seg ~= prevSeg then
			if seg == prevSeg % m + 1 then pushPoint(out, bounds[seg][1], bounds[seg][2], true)
			elseif prevSeg == seg % m + 1 then pushPoint(out, bounds[prevSeg][1], bounds[prevSeg][2], true) end
		end
	end
	local n = #poly
	for i = 1, n do
		local a, b = poly[i], poly[i % n + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local steps = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz)))
		for k = 0, steps - 1 do
			local x, z = a[1] + dx * k / steps, a[2] + dz * k / steps
			local qx, qz, d, seg = x, z, math.huge, 0
			if m >= 3 then qx, qz, d, seg = nearestOnRing(bounds, x, z) end
			if d <= GroundMap.PLATEAU_SNAP then
				if i == 1 and k == 0 then firstSeg = seg end
				corner(seg)
				pushPoint(out, qx, qz, true)
				prevSeg = seg
			else
				pushPoint(out, x, z, false)
				prevSeg = nil
			end
		end
	end
	if firstSeg and prevSeg then corner(firstSeg) end
	local first, last = out[1], out[#out]
	if #out > 1 and math.abs(first[1] - last[1]) < 1e-4 and math.abs(first[2] - last[2]) < 1e-4 then table.remove(out) end
	return simplify(out, 0.05)
end

-- Is (x, z) on the plateau? Outside the bounds the top continues where the nearest
-- bounds point is on it (so the rim beyond a terrace rises from the terrace).
local function covered(p, arena, x, z)
	if p.circle then
		local q = p.circle
		return (x - q.x) ^ 2 + (z - q.z) ^ 2 <= q.r * q.r
	end
	if x >= p.minX and x <= p.maxX and z >= p.minZ and z <= p.maxZ and inPolygon(p.ext, x, z) then return true end
	local bounds = arena.bounds
	if bounds == nil then return false end
	if x < p.minX - 50 or x > p.maxX + 50 or z < p.minZ - 50 or z > p.maxZ + 50 then return false end
	if inPolygon(bounds, x, z) then return false end
	local qx, qz, d = nearestOnRing(bounds, x, z)
	if d > 1e-6 then x, z = qx + (qx - x) / d * 0.25, qz + (qz - z) / d * 0.25 end
	if x < p.minX or x > p.maxX or z < p.minZ or z > p.maxZ then return false end
	return inPolygon(p.ext, x, z)
end

local function plateauHeight(p, arena, x, z)
	if not covered(p, arena, x, z) then return nil end
	if p.cliff then return p.y end
	local edge
	if p.circle then
		edge = p.circle.r - math.sqrt((x - p.circle.x) ^ 2 + (z - p.circle.z) ^ 2)
	else
		edge = GroundMap.polylineDistance(p.ext, x, z, true)
	end
	return p.y * smooth(1 - edge / GroundMap.BEVEL)
end

local function rampHeight(r, x, z)
	local rx, rz = x - r.ax, z - r.az
	local along = rx * r.ux + rz * r.uz
	if along < 0 or along > r.reach then return nil end
	if math.abs(rz * r.ux - rx * r.uz) > r.half then return nil end
	return r.y0 + (r.y1 - r.y0) * math.min(1, along / r.len)
end

local function onDeck(d, x, z)
	local rx, rz = x - d.ax, z - d.az
	local along = rx * d.ux + rz * d.uz
	return along >= 0 and along <= d.len and math.abs(rz * d.ux - rx * d.uz) <= d.half
end

local function compile(arena)
	local c = compiled[arena]
	if c then return c end
	c = {plateaus = {}, ramps = {}, decks = {}, none = true, chasms = {}}
	for _, f in ipairs(arena.features or {}) do
		if f.type == "chasm" then
			local h = {id = f.id, theme = f.theme, def = f, checkpoints = {}}
			if f.points and #f.points >= 2 then
				h.points, h.half = f.points, (f.width or 6) / 2
				h.minX, h.maxX, h.minZ, h.maxZ = math.huge, -math.huge, math.huge, -math.huge
				for _, q in ipairs(f.points) do
					h.minX, h.maxX = math.min(h.minX, q[1] - h.half), math.max(h.maxX, q[1] + h.half)
					h.minZ, h.maxZ = math.min(h.minZ, q[2] - h.half), math.max(h.maxZ, q[2] + h.half)
				end
				h.cx, h.cz = (h.minX + h.maxX) / 2, (h.minZ + h.maxZ) / 2
			elseif type(f.x) == "number" and type(f.z) == "number" and type(f.r) == "number" then
				h.x, h.z, h.r = f.x, f.z, f.r
				h.minX, h.maxX, h.minZ, h.maxZ = f.x - f.r, f.x + f.r, f.z - f.r, f.z + f.r
				h.cx, h.cz = f.x, f.z
			end
			if h.minX then
				-- Chasms sit on open lower ground: the rim is the base surface at the centre.
				h.rim = if type(f.rim) == "number" then f.rim else GroundMap.baseSurface(arena, h.cx, h.cz)
				h.depth = math.clamp(f.depth or GroundMap.CHASM_DEPTH, 2, GroundMap.CHASM_DEPTH)
				h.floor = h.rim - h.depth
				local list = f.checkpoints or (f.checkpoint and {f.checkpoint}) or {}
				for _, q in ipairs(list) do table.insert(h.checkpoints, {x = q[1], z = q[2]}) end
				table.insert(c.chasms, h)
			end
		end
	end
	-- Crumbling crossings (features of type "crumble"): slabs at the host chasm's rim
	-- over a band chasm. height() puts a player at slab level on them (a second layer,
	-- like a bridge deck); surface() and creatures keep the floor below. The server
	-- drops single slabs (Risk.crumbleStep); the map keeps the crossing.
	for _, f in ipairs(arena.features or {}) do
		if f.type == "crumble" and f.points and #f.points == 2 then
			for _, h in ipairs(c.chasms) do
				if h.id == f.chasm then
					local ax, az, bx, bz = f.points[1][1], f.points[1][2], f.points[2][1], f.points[2][2]
					local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
					if len > 0 then
						h.crossings = h.crossings or {}
						table.insert(h.crossings, {id = f.id, ax = ax, az = az, bx = bx, bz = bz, ux = (bx - ax) / len, uz = (bz - az) / len,
							len = len, half = (f.width or 4) / 2, y = h.rim, tiles = math.clamp(math.floor(f.tiles or 4), 1, 8), chasm = h, def = f})
					end
				end
			end
		end
	end
	for _, e in ipairs(arena.elevation or {}) do
		if e.type == "plateau" and type(e.y) == "number" then
			local p = {id = e.id, y = e.y, cliff = e.y > GroundMap.CLIFF_MIN, ramps = {}, def = e}
			if e.poly then
				p.ext = extendOutline(e.poly, arena.bounds)
				p.minX, p.maxX, p.minZ, p.maxZ = math.huge, -math.huge, math.huge, -math.huge
				for _, q in ipairs(p.ext) do
					p.minX, p.maxX = math.min(p.minX, q[1]), math.max(p.maxX, q[1])
					p.minZ, p.maxZ = math.min(p.minZ, q[2]), math.max(p.maxZ, q[2])
				end
			elseif e.x and e.z and e.r then
				p.circle = {x = e.x, z = e.z, r = e.r}
				p.minX, p.maxX, p.minZ, p.maxZ = e.x - e.r, e.x + e.r, e.z - e.r, e.z + e.r
			end
			if p.ext or p.circle then
				table.insert(c.plateaus, p)
				c.none = false
			end
		elseif e.type == "bridge" and e.from and e.to and type(e.y) == "number" then
			local ax, az, bx, bz = e.from[1], e.from[2], e.to[1], e.to[2]
			local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			if len > 0 then
				table.insert(c.decks, {id = e.id, ax = ax, az = az, bx = bx, bz = bz, ux = (bx - ax) / len, uz = (bz - az) / len,
					len = len, half = (e.width or 8) / 2, width = e.width or 8, y = e.y, clearance = e.clearance or 10, def = e})
				c.none = false
			end
		end
	end
	-- Ramps climb to where their axis meets the plateau outline.
	for _, p in ipairs(c.plateaus) do
		for _, r in ipairs(p.def.ramps or {}) do
			local ax, az = r.from[1], r.from[2]
			local dx, dz = r.to[1] - ax, r.to[2] - az
			local full = math.sqrt(dx * dx + dz * dz)
			if full > 0.5 then
				local ux, uz = dx / full, dz / full
				local len, s = full, 0
				while s <= full + 4 do
					if covered(p, arena, ax + ux * s, az + uz * s) then
						local lo, hi = math.max(0, s - 0.25), s
						for _ = 1, 12 do
							local mid = (lo + hi) / 2
							if covered(p, arena, ax + ux * mid, az + uz * mid) then hi = mid else lo = mid end
						end
						len = hi
						break
					end
					s += 0.25
				end
				len = math.max(len, 0.5)
				local ramp = {id = r.id, plateau = p.id, ax = ax, az = az, ux = ux, uz = uz, len = len, reach = math.max(len, full),
					half = (r.width or 8) / 2, width = r.width or 8, y0 = GroundMap.baseSurface(arena, ax, az), y1 = p.y,
					stairs = string.find(r.id or "", "stair", 1, true) ~= nil}
				table.insert(p.ramps, ramp)
				table.insert(c.ramps, ramp)
			end
		end
	end
	compiled[arena] = c
	return c
end

-- Plateau or ramp height at (x, z) (no rim), or nil where neither is.
local function elevatedTop(c, arena, x, z)
	local best
	for _, p in ipairs(c.plateaus) do
		local h = plateauHeight(p, arena, x, z)
		if h and (best == nil or h > best) then best = h end
		for _, r in ipairs(p.ramps) do
			local rh = rampHeight(r, x, z)
			if rh and (best == nil or rh > best) then best = rh end
		end
	end
	return best
end

-- Compiled elevation: {plateaus, ramps, decks, none, chasms}. Read-only for callers.
function GroundMap.elevation(arena)
	return compile(arena)
end

-- Signed distance from (x, z) to a compiled chasm's footprint edge (negative inside).
function GroundMap.chasmDistance(h, x, z)
	if h.points then return GroundMap.polylineDistance(h.points, x, z, false) - h.half end
	return math.sqrt((x - h.x) ^ 2 + (z - h.z) ^ 2) - h.r
end
local function chasmIn(list, x, z, margin)
	for _, h in ipairs(list) do
		if x >= h.minX - margin and x <= h.maxX + margin and z >= h.minZ - margin and z <= h.maxZ + margin
			and GroundMap.chasmDistance(h, x, z) < margin then
			return h
		end
	end
	return nil
end
-- Compiled chasms of an arena: {id, theme, x/z/r | points/half, rim, floor, depth,
-- checkpoints = {{x, z}}, minX..maxZ, cx, cz, def}.
function GroundMap.chasms(arena)
	return compile(arena).chasms
end
-- Every crumbling crossing of an arena: {id, ax, az, bx, bz, ux, uz, len, half, y
-- (slab top = the host's rim), tiles, chasm, def}.
function GroundMap.crossings(arena)
	local out = {}
	for _, h in ipairs(compile(arena).chasms) do
		for _, d in ipairs(h.crossings or {}) do table.insert(out, d) end
	end
	return out
end
-- The chasm whose footprint (grown by margin, default 0) holds (x, z), or nil.
function GroundMap.chasmAt(arena, x, z, margin)
	if type(x) ~= "number" or type(z) ~= "number" or x ~= x or z ~= z then return nil end
	return chasmIn(compile(arena).chasms, x, z, margin or 0)
end

function GroundMap.surface(arena, x, z)
	local y = GroundMap.baseSurface(arena, x, z)
	local c = compile(arena)
	local pit = #c.chasms > 0 and chasmIn(c.chasms, x, z, 0)
	if pit then return pit.floor end
	if c.none then return y end
	local top = elevatedTop(c, arena, x, z)
	if top then
		top += GroundMap.rimRise(arena, x, z)
		if top > y then y = top end
	end
	return y
end

local CORNERS = {{-1, -1}, {1, -1}, {-1, 1}, {1, 1}}

-- The ground the Terrain is carved to around (x, z). Cliff plateaus are raised only
-- where the whole cell (centre +- half) is on them, so cliff faces (parts) cover the
-- voxel edge; circle cliff plateaus (buttes) and ramps are parts only. Equal to
-- surface() wherever an arena has no plateaus, outside chasms.
function GroundMap.terrainSurface(arena, x, z, half)
	local y = GroundMap.baseSurface(arena, x, z)
	local c = compile(arena)
	if c.none then return y end
	local best
	for _, p in ipairs(c.plateaus) do
		local h
		if p.cliff then
			if p.ext and covered(p, arena, x, z) then
				h = p.y
				if half then
					for _, o in ipairs(CORNERS) do
						if not covered(p, arena, x + o[1] * half, z + o[2] * half) then h = nil; break end
					end
				end
			end
		else
			h = plateauHeight(p, arena, x, z)
		end
		if h and (best == nil or h > best) then best = h end
	end
	if best then
		best += GroundMap.rimRise(arena, x, z)
		if best > y then y = best end
	end
	return y
end

-- The plateau whose top is at (x, z), or nil.
function GroundMap.plateauAt(arena, x, z)
	for _, p in ipairs(compile(arena).plateaus) do
		if covered(p, arena, x, z) then return p end
	end
	return nil
end

-- The deck over (x, z), or nil.
function GroundMap.deckAt(arena, x, z)
	for _, d in ipairs(compile(arena).decks) do
		if onDeck(d, x, z) then return d end
	end
	return nil
end

---------------------------------------------------------------- cliff runs
local function rampStrip(p, x, z)
	for _, r in ipairs(p.ramps) do
		local rx, rz = x - r.ax, z - r.az
		local along = rx * r.ux + rz * r.uz
		if along >= -1 and along <= r.reach + 1 and math.abs(rz * r.ux - rx * r.uz) <= r.half then return true end
	end
	return false
end

-- Inward (plateau-side) unit normal of each segment of a run.
local function runNormals(p, arena, points)
	local normals = {}
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local len = math.max(1e-6, math.sqrt(dx * dx + dz * dz))
		local nx, nz = -dz / len, dx / len
		local mx, mz = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2
		if not covered(p, arena, mx + nx * 1.5, mz + nz * 1.5) and covered(p, arena, mx - nx * 1.5, mz - nz * 1.5) then
			nx, nz = -nx, -nz
		end
		normals[i] = {nx, nz}
	end
	return normals
end

-- Exposed edges of one polygon plateau, split at its ramps.
local function outlineRuns(p, arena)
	local ext = p.ext
	local n = #ext
	local runs, cur = {}, nil
	local function flush()
		if cur and #cur.points >= 2 then table.insert(runs, cur) end
		cur = nil
	end
	local function add(x, z, onBounds)
		if not cur then cur = {plateau = p.id, top = p.y, points = {}, startOnBounds = onBounds} end
		pushPoint(cur.points, x, z, nil)
		cur.endOnBounds = onBounds
	end
	local function boundary(x0, z0, x1, z1) -- (x0, z0) outside a ramp strip, (x1, z1) inside
		for _ = 1, 14 do
			local mx, mz = (x0 + x1) / 2, (z0 + z1) / 2
			if rampStrip(p, mx, mz) then x1, z1 = mx, mz else x0, z0 = mx, mz end
		end
		return x0, z0
	end
	local start, alongBounds = 1, false
	for i = 1, n do
		if ext[i][3] and ext[i % n + 1][3] then start, alongBounds = i % n + 1, true; break end
	end
	for step = 0, n - 1 do
		local i = (start - 1 + step) % n + 1
		local a, b = ext[i], ext[i % n + 1]
		if a[3] and b[3] then
			flush()
		else
			local dx, dz = b[1] - a[1], b[2] - a[2]
			local steps = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / 0.5))
			local px, pz, pGap = nil, nil, nil
			for k = 0, steps do
				local x, z = a[1] + dx * k / steps, a[2] + dz * k / steps
				local gap = rampStrip(p, x, z)
				if gap then
					if pGap == false then
						local ex, ez = boundary(px, pz, x, z)
						add(ex, ez, false)
					end
					flush()
				else
					if pGap == true then
						local ex, ez = boundary(x, z, px, pz)
						add(ex, ez, false)
					end
					add(x, z, (k == 0 and a[3]) or (k == steps and b[3]) or false)
				end
				px, pz, pGap = x, z, gap
			end
		end
	end
	flush()
	-- A fully exposed outline starts at vertex 1: join the run that wraps past it.
	if not alongBounds and #runs >= 2 then
		local first, last = runs[1], runs[#runs]
		local f1, l1 = first.points[1], last.points[#last.points]
		if math.abs(f1[1] - l1[1]) < 1e-4 and math.abs(f1[2] - l1[2]) < 1e-4 then
			for k = 2, #first.points do table.insert(last.points, first.points[k]) end
			last.endOnBounds = first.endOnBounds
			table.remove(runs, 1)
		end
	end
	for _, run in ipairs(runs) do
		run.points = simplify(run.points, 0.05)
		run.normals = runNormals(p, arena, run.points)
	end
	-- Where a run meets the bounds, the top continues outside: a short outer face
	-- along the bounds normal hides that step behind the boundary art.
	local outer = {}
	if arena.bounds then
		for _, run in ipairs(runs) do
			for _, at in ipairs({{run.startOnBounds, run.points[1]}, {run.endOnBounds, run.points[#run.points]}}) do
				if at[1] then
					local q = at[2]
					local _, _, _, seg = nearestOnRing(arena.bounds, q[1], q[2])
					local a, b = arena.bounds[seg], arena.bounds[seg % #arena.bounds + 1]
					local dx, dz = b[1] - a[1], b[2] - a[2]
					local len = math.max(1e-6, math.sqrt(dx * dx + dz * dz))
					local nx, nz = -dz / len, dx / len
					if inPolygon(arena.bounds, q[1] + nx * 0.5, q[2] + nz * 0.5) then nx, nz = -nx, -nz end
					local points = {{q[1], q[2]}, {q[1] + nx * 14, q[2] + nz * 14}}
					table.insert(outer, {plateau = p.id, top = p.y, points = points, outside = true, normals = runNormals(p, arena, points)})
				end
			end
		end
	end
	for _, run in ipairs(outer) do table.insert(runs, run) end
	return runs
end

-- Every cliff face of the arena: {plateau, top, points = {{x, z}...}, normals (inward,
-- per segment), closed?, circle?, outside?}. `outside` runs stand beyond the bounds
-- (visual only). Ramp mouths are gaps between runs.
function GroundMap.cliffRuns(arena)
	local c = compile(arena)
	if c.runs then return c.runs end
	local runs = {}
	for _, p in ipairs(c.plateaus) do
		if p.cliff and p.ext then
			for _, run in ipairs(outlineRuns(p, arena)) do table.insert(runs, run) end
		elseif p.cliff and p.circle then
			local q, points = p.circle, {}
			for k = 0, 24 do
				local a = k * TAU / 24
				points[k + 1] = {q.x + math.cos(a) * q.r, q.z + math.sin(a) * q.r}
			end
			table.insert(runs, {plateau = p.id, top = p.y, points = points, closed = true, circle = q})
		end
	end
	c.runs = runs
	return runs
end

-- True within `margin` of a cliff face (inside the bounds) or a ramp footprint.
function GroundMap.nearCliff(arena, x, z, margin)
	local c = compile(arena)
	if c.none then return false end
	for _, run in ipairs(GroundMap.cliffRuns(arena)) do
		if not run.outside then
			local pts = run.points
			for i = 1, #pts - 1 do
				local a, b = pts[i], pts[i + 1]
				if segDist(x, z, a[1], a[2], b[1], b[2]) <= margin then return true end
			end
		end
	end
	for _, r in ipairs(c.ramps) do
		local rx, rz = x - r.ax, z - r.az
		local along = rx * r.ux + rz * r.uz
		if along >= -margin and along <= r.reach + margin and math.abs(rz * r.ux - rx * r.uz) <= r.half + margin then return true end
	end
	return false
end

-- Studs outside the nearest painted lane (negative inside); math.huge with none.
function GroundMap.laneDistance(arena, x, z)
	local lanes = GroundMap.LANES[arena.id]
	if not lanes then return math.huge end
	local best = math.huge
	for _, lane in ipairs(lanes) do
		for _, r in ipairs(arena.routes or {}) do
			if r.id == lane.route and r.points then
				local d = GroundMap.polylineDistance(r.points, x, z, r.closed == true) - lane.width / 2
				if d < best then best = d end
			end
		end
	end
	return best
end

-- Painted ground zone at (x, z): "lane" | "flats" (sand features) | "ice" | nil.
function GroundMap.paintZone(arena, x, z)
	if GroundMap.LANES[arena.id] and GroundMap.laneDistance(arena, x, z) <= 0 then return "lane" end
	for _, f in ipairs(arena.features or {}) do
		if f.type == "sand" and f.r and (x - f.x) ^ 2 + (z - f.z) ^ 2 <= f.r * f.r then return "flats" end
		if f.type == "ice" and f.rx and ((x - f.x) / f.rx) ^ 2 + ((z - f.z) / f.rz) ^ 2 <= 1 then return "ice" end
	end
	return nil
end

---------------------------------------------------------------- lookup grid
-- Build the lookup grid. `sampler(x, z)` defaults to the base surface; plateau tops
-- and ramps are added exactly at lookup (no blurred cliff edges).
function GroundMap.build(arena, sampler)
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(arena.bounds or {{-80, -80}, {80, -80}, {80, 80}, {-80, 80}}) do
		minX, maxX = math.min(minX, p[1]), math.max(maxX, p[1])
		minZ, maxZ = math.min(minZ, p[2]), math.max(maxZ, p[2])
	end
	local cell = GroundMap.CELL
	minX, minZ = math.floor((minX - 16) / cell) * cell, math.floor((minZ - 16) / cell) * cell
	maxX, maxZ = math.ceil((maxX + 16) / cell) * cell, math.ceil((maxZ + 16) / cell) * cell
	local nx, nz = (maxX - minX) / cell + 1, (maxZ - minZ) / cell + 1
	local heights = table.create(nx * nz)
	sampler = sampler or function(x, z) return GroundMap.baseSurface(arena, x, z) end
	for j = 0, nz - 1 do
		for i = 0, nx - 1 do
			heights[j * nx + i + 1] = sampler(minX + i * cell, minZ + j * cell)
		end
	end
	local elevation = compile(arena)
	return {id = arena.id, minX = minX, minZ = minZ, nx = nx, nz = nz, cell = cell, layers = {heights}, flat = false,
		elevation = if elevation.none then nil else elevation, arena = arena,
		chasms = if #elevation.chasms > 0 then elevation.chasms else nil}
end

-- A flat map for legacy arenas (disc floors at y = 0).
function GroundMap.flat(id)
	return {id = id, flat = true, layers = {}}
end

local function layerHeight(map, heights, x, z)
	local cell = map.cell
	local fx = math.clamp((x - map.minX) / cell, 0, map.nx - 1)
	local fz = math.clamp((z - map.minZ) / cell, 0, map.nz - 1)
	local i0, j0 = math.floor(fx), math.floor(fz)
	local i1, j1 = math.min(i0 + 1, map.nx - 1), math.min(j0 + 1, map.nz - 1)
	local u, v = fx - i0, fz - j0
	local h00 = heights[j0 * map.nx + i0 + 1]
	local h10 = heights[j0 * map.nx + i1 + 1]
	local h01 = heights[j1 * map.nx + i0 + 1]
	local h11 = heights[j1 * map.nx + i1 + 1]
	return (h00 * (1 - u) + h10 * u) * (1 - v) + (h01 * (1 - u) + h11 * u) * v
end

-- Ground of the layer under nearY (the highest layer at or below nearY + 1.5);
-- with nearY nil, the lowest layer (the ground: creatures never use a deck).
function GroundMap.height(map, x, z, nearY)
	if map == nil or map.flat then return 0 end
	local ground = layerHeight(map, map.layers[1], x, z)
	-- Chasms are exact (never blurred by the grid): the floor inside the footprint.
	local pits = map.chasms
	if pits then
		local pit = chasmIn(pits, x, z, 0)
		if pit then
			-- On a crumbling crossing at slab level (a caller near it, like a deck).
			if nearY ~= nil and pit.crossings then
				for _, d in ipairs(pit.crossings) do
					if d.y <= nearY + 1.5 and onDeck(d, x, z) then return d.y end
				end
			end
			return pit.floor
		end
	end
	local elevation = map.elevation
	if elevation == nil then return ground end
	local arena = map.arena
	local top = elevatedTop(elevation, arena, x, z)
	if top then
		top += GroundMap.rimRise(arena, x, z)
		if top > ground then ground = top end
	end
	if nearY == nil then return ground end
	local best = ground
	for _, d in ipairs(elevation.decks) do
		if d.y > best and d.y <= nearY + 1.5 and onDeck(d, x, z) then best = d.y end
	end
	return best
end

-- Every layer at (x, z), lowest first (ground, then any deck above it).
function GroundMap.layersAt(map, x, z)
	local ground = GroundMap.height(map, x, z)
	local list = {ground}
	if map and not map.flat and map.elevation then
		for _, d in ipairs(map.elevation.decks) do
			if d.y > ground + 0.5 and onDeck(d, x, z) then table.insert(list, d.y) end
		end
		table.sort(list)
	end
	return list
end

-- Registry: one map per arena index, built lazily from the design data.
local registry = {}
function GroundMap.set(index, map) registry[index] = map end
function GroundMap.get(index) return registry[index] end

return GroundMap
