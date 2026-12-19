-- Risk elements (2026-12-18): chasm footprints in GroundMap, the fall threshold,
-- checkpoint choice, spill points (never in a chasm, on the safe side, near the
-- fall), obstacle path determinism and hit tests, the stampede trample rule, the
-- crumble state machine and NaN handling. Pure: no engine objects.
local Risk = require("../game/ReplicatedStorage/Spark/Risk")
local GroundMap = require("../game/ReplicatedStorage/Spark/GroundMap")
local Arenas = require("../game/ReplicatedStorage/Spark/Design/Arenas")
local assertions = 0
local function check(c, m) assertions += 1; assert(c, m) end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end
local NAN = 0 / 0

---------------------------------------------------------------- footprints
local all = {}
for _, id in ipairs({"meadow", "canyon", "aurora"}) do
	local def = Arenas[id]
	local list = GroundMap.chasms(def)
	check(#list >= 1, id .. " has at least one chasm")
	for _, h in ipairs(list) do
		table.insert(all, {def = def, h = h, arena = id})
		check(h.depth >= 2 and h.depth <= GroundMap.CHASM_DEPTH and near(h.floor, h.rim - h.depth), id .. " " .. h.id .. " floor = rim - depth")
		check(#h.checkpoints >= 1, id .. " " .. h.id .. " has a checkpoint pad")
		-- Inside: the floor, exactly (surface and the client/server lookup grid agree).
		local map = GroundMap.build(def)
		check(GroundMap.chasmAt(def, h.cx, h.cz) == h, id .. " chasmAt finds it at its centre")
		check(near(GroundMap.surface(def, h.cx, h.cz), h.floor), id .. " surface reports the floor inside")
		-- (Off any crumbling crossing: a band's crossing sits over its middle.)
		local px, pz = h.cx, h.cz
		if h.crossings then
			local a, b = h.points[1], h.points[#h.points]
			px, pz = a[1] + (b[1] - a[1]) * 0.15, a[2] + (b[2] - a[2]) * 0.15
		end
		check(near(GroundMap.height(map, px, pz), h.floor) and near(GroundMap.height(map, px, pz, 5), h.floor),
			id .. " height reports the floor inside (any nearY)")
		-- Crumbling crossings: slab level for a player on them; the floor below and for creatures.
		for _, d in ipairs(h.crossings or {}) do
			local mx, mz = (d.ax + d.bx) / 2, (d.az + d.bz) / 2
			check(near(d.y, h.rim) and near(GroundMap.height(map, mx, mz, h.rim + 0.5), h.rim), id .. " " .. d.id .. ": on the slabs at rim level")
			check(near(GroundMap.height(map, mx, mz), h.floor) and near(GroundMap.height(map, mx, mz, h.floor + 3), h.floor), id .. " " .. d.id .. ": floor below")
			check(Risk.fall(def, mx, h.rim + 3, mz) == nil, id .. " " .. d.id .. ": standing on the crossing is not a fall")
			check(Risk.fall(def, mx, h.rim - 4, mz) == h, id .. " " .. d.id .. ": dropping through it is")
		end
		-- terrainSurface ignores chasms (WorldKit cuts the true shape afterwards).
		check(GroundMap.terrainSurface(def, h.cx, h.cz, 2) > h.floor + 5, id .. " terrainSurface leaves the hole to the shape cut")
		-- The checkpoint is outside, on solid ground at the rim level.
		for _, cp in ipairs(h.checkpoints) do
			local d = GroundMap.chasmDistance(h, cp.x, cp.z)
			check(d >= 4 and d <= 12, id .. " checkpoint 4-12 studs from the rim (" .. d .. ")")
			check(math.abs(GroundMap.surface(def, cp.x, cp.z) - h.rim) < 1.5, id .. " checkpoint at rim level")
			check(GroundMap.chasmAt(def, cp.x, cp.z, Risk.SPILL_GAP) == nil, id .. " checkpoint clear of every chasm")
		end
		-- Just outside the edge: normal ground again.
		local qx, qz
		if h.points then
			local a, b = h.points[1], h.points[2]
			local dx, dz = b[1] - a[1], b[2] - a[2]
			local l = math.sqrt(dx * dx + dz * dz)
			qx, qz = (a[1] + b[1]) / 2 - dz / l * (h.half + 0.5), (a[2] + b[2]) / 2 + dx / l * (h.half + 0.5)
		else
			qx, qz = h.x + h.r + 0.5, h.z
		end
		check(GroundMap.chasmAt(def, qx, qz) == nil and GroundMap.surface(def, qx, qz) > h.rim - 1.5, id .. " ground resumes 0.5 outside the edge")
		check(GroundMap.chasmAt(def, qx, qz, 1) == h, id .. " margin grows the footprint")
	end
end
check(GroundMap.chasmAt(Arenas.meadow, NAN, 0) == nil and GroundMap.chasmAt(Arenas.meadow, 0, NAN) == nil, "chasmAt: NaN is never inside")
-- Band footprint: distance to the axis minus half the width.
local rift = GroundMap.chasms(Arenas.canyon)[1]
check(rift.points ~= nil and near(rift.half, 3.5), "the Canyon rift is a 7-wide band")
local a, b = rift.points[1], rift.points[2]
local mx, mz = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2
check(near(GroundMap.chasmDistance(rift, mx, mz), -3.5), "band: -half on the axis")

---------------------------------------------------------------- falls
for _, entry in ipairs(all) do
	local def, h = entry.def, entry.h
	local x, z = h.cx, h.cz
	check(Risk.fall(def, x, h.rim - Risk.FALL_DROP + 0.1, z) == nil, entry.arena .. ": not a fall just above the threshold")
	check(Risk.fall(def, x, h.rim - Risk.FALL_DROP - 0.1, z) == h, entry.arena .. ": a fall just below it")
	check(Risk.fall(def, x, h.rim + 3, z) == nil, entry.arena .. ": standing (or jumping) over the hole is not a fall")
	-- The threshold beats the generic below-floor rescue (root below origin - 4).
	check(h.rim - Risk.FALL_DROP > -4, entry.arena .. ": the fall is caught before the generic rescue")
	-- Horizontal slack covers partly carved Terrain at the edge, not beyond.
	local ex, ez
	if h.points then
		local p, q = h.points[1], h.points[2]
		local dx, dz = q[1] - p[1], q[2] - p[2]
		local l = math.sqrt(dx * dx + dz * dz)
		ex, ez = (p[1] + q[1]) / 2 - dz / l, (p[2] + q[2]) / 2 + dx / l
		local reach = h.half
		check(Risk.fall(def, ex - dz / l * (reach + Risk.FALL_SLACK - 1.2), h.rim - 5, ez + dx / l * (reach + Risk.FALL_SLACK - 1.2)) == h, "band slack")
		check(Risk.fall(def, ex - dz / l * (reach + Risk.FALL_SLACK + 0.5), h.rim - 5, ez + dx / l * (reach + Risk.FALL_SLACK + 0.5)) == nil, "beyond the band slack")
	else
		check(Risk.fall(def, h.x + h.r + Risk.FALL_SLACK - 0.2, h.rim - 5, h.z) == h, "circle slack")
		check(Risk.fall(def, h.x + h.r + Risk.FALL_SLACK + 0.2, h.rim - 5, h.z) == nil, "beyond the circle slack")
	end
	check(Risk.fall(def, NAN, -9, z) == nil and Risk.fall(def, x, NAN, z) == nil and Risk.fall(def, x, -9, math.huge) == nil, "fall: NaN/inf ignored")
end
check(Risk.fall(nil, 0, -9, 0) == nil, "fall: no arena")

---------------------------------------------------------------- checkpoints
local two = {checkpoints = {{x = -10, z = 0}, {x = 10, z = 0}}, cx = 0, cz = 0}
check(Risk.checkpoint(two, 8, 1).x == 10 and Risk.checkpoint(two, -3, 0).x == -10, "nearest checkpoint to the fall")
check(Risk.checkpoint(two, NAN, 0) ~= nil, "checkpoint: NaN still answers a pad")
check(Risk.checkpoint({checkpoints = {}, cx = 4, cz = 5}, 0, 0).x == 4, "no pad: the chasm centre (never nil)")

---------------------------------------------------------------- spills
local spilled = 0
for _, entry in ipairs(all) do
	local def, h = entry.def, entry.h
	local cp = Risk.checkpoint(h, h.cx, h.cz)
	for k = 0, 11 do
		local ang = k * math.pi / 6
		local fx, fz
		if h.points then
			local t = k / 11
			local p, q = h.points[1], h.points[#h.points]
			fx, fz = p[1] + (q[1] - p[1]) * t + math.cos(ang) * 2, p[2] + (q[2] - p[2]) * t + math.sin(ang) * 2
		else
			fx, fz = h.x + math.cos(ang) * (h.r - 1), h.z + math.sin(ang) * (h.r - 1)
		end
		for _, count in ipairs({1, 3, 8, 24}) do
			local list = Risk.spill(def, h, fx, fz, count)
			check(#list == count, "spill returns one spot per Spark")
			for i, p in ipairs(list) do
				spilled += 1
				for _, other in ipairs(GroundMap.chasms(def)) do
					check(GroundMap.chasmDistance(other, p.x, p.z) >= Risk.SPILL_GAP - 1e-6, entry.arena .. " spill never in (or at the lip of) a chasm")
				end
				check(GroundMap.inPolygon(def.fieldBounds or def.bounds, p.x, p.z), entry.arena .. " spill inside the bounds")
				if i <= 3 and h.points then
					-- Band: the checkpoint's side of the crack (the safe side).
					local _, _, _, _ = nil
					local p1, p2 = h.points[1], h.points[#h.points]
					local dx, dz = p2[1] - p1[1], p2[2] - p1[2]
					local sideP = (p.x - p1[1]) * -dz + (p.z - p1[2]) * dx
					local sideC = (cp.x - p1[1]) * -dz + (cp.z - p1[2]) * dx
					check(sideP * sideC > 0, entry.arena .. " band spill on the checkpoint side")
				end
				if i == 1 then
					-- The first Spark lands on the rim near the fall, not across the map.
					check(math.sqrt((p.x - fx) ^ 2 + (p.z - fz) ^ 2) <= (h.half or h.r) * 2 + Risk.SPILL_GAP + 4, entry.arena .. " spill near the fall point")
				end
			end
		end
	end
	check(#Risk.spill(def, h, h.cx, h.cz, 0) == 0 and #Risk.spill(def, h, h.cx, h.cz, -3) == 0, "spill: nothing for nothing")
	check(#Risk.spill(def, h, h.cx, h.cz, 999) == Risk.SPILL_MAX, "spill: bounded")
	check(#Risk.spill(def, h, NAN, NAN, 2) == 2, "spill: NaN fall point uses the centre")
	-- safeSpot: a scatter point over the hole moves onto the rim; others stay put.
	local sx, sz = Risk.safeSpot(def, h.cx, h.cz)
	check(GroundMap.chasmDistance(h, sx, sz) >= Risk.SPILL_GAP - 1e-6, entry.arena .. " safeSpot lifts a point out of the hole")
	local ox, oz = Risk.safeSpot(def, cp.x, cp.z)
	check(ox == cp.x and oz == cp.z, "safeSpot leaves safe ground alone")
end
check(spilled > 500, "spill sampled " .. spilled .. " spots")
local nx, nz = Risk.safeSpot(Arenas.meadow, NAN, 1)
check(nx ~= nx and nz == 1, "safeSpot passes NaN through (callers reject it)")

---------------------------------------------------------------- obstacles
local seen = {}
for _, id in ipairs({"meadow", "canyon", "aurora"}) do
	local list = Risk.obstacles(Arenas[id])
	check(#list == 1, id .. " has one moving obstacle")
	check(Risk.obstacles(Arenas[id]) == list, "obstacles compile once")
	for _, o in ipairs(list) do
		seen[o.kind] = true
		for _, t in ipairs({0, 0.37, 1.9, 3.3, 7.77, 12.5}) do
			local p, q = Risk.pose(o, t), Risk.pose(o, t + o.period)
			check(near(p.x, q.x, 1e-6) and near(p.z, q.z, 1e-6) and near(p.y, q.y, 1e-6), id .. " pose periodic (deterministic shared clock)")
			local p2 = Risk.pose(o, t)
			check(p.x == p2.x and p.z == p2.z, id .. " pose is a pure function")
			check(p.s >= -1e-9 and p.s <= 1 + 1e-9, id .. " pose stays on the track")
		end
		if o.kind == "roller" then
			local start, mid = Risk.pose(o, -o.phase * o.period), Risk.pose(o, (0.5 - o.phase) * o.period)
			check(near(start.x, o.ax, 1e-6) and near(start.z, o.az, 1e-6) and math.abs(start.vx) + math.abs(start.vz) < 1e-6,
				id .. " roller pauses at the first end post")
			check(near(mid.x, o.bx, 1e-6) and near(mid.z, o.bz, 1e-6), id .. " roller reaches the far end at half period")
			local quarter = Risk.pose(o, (0.25 - o.phase) * o.period)
			local speed = math.sqrt(quarter.vx ^ 2 + quarter.vz ^ 2)
			check(speed > 3 and speed < 12, id .. " roller peak speed readable (" .. speed .. " studs/s, walk 24)")
			-- Hits: standing in its path; not a step to the side; not when jumping it.
			local p = Risk.pose(o, 1.1)
			local ground = p.y - o.r
			local hit, kx, kz = Risk.obstacleHit(o, 1.1, p.x, ground + 3, p.z + 0.01)
			check(hit and near(kx * kx + kz * kz, 1, 1e-6), id .. " standing in its path is a hit (unit knock)")
			local side = -o.uz * kx + o.ux * kz
			check(side ~= 0, id .. " the knock pushes off the track")
			local nx2, nz2 = -o.uz, o.ux
			check(not Risk.obstacleHit(o, 1.1, p.x + nx2 * (o.r + Risk.BODY + 0.3), ground + 3, p.z + nz2 * (o.r + Risk.BODY + 0.3)), id .. " a step aside is safe")
			check(not Risk.obstacleHit(o, 1.1, p.x, ground + 3 + o.r * 2 + 0.2, p.z), id .. " jumping clean over it is safe")
			local hitL = Risk.obstacleHit(o, 1.1, p.x + nx2 * 0.5, ground + 3, p.z + nz2 * 0.5)
			local _, lx, lz = Risk.obstacleHit(o, 1.1, p.x - nx2 * 0.5, ground + 3, p.z - nz2 * 0.5)
			local _, rx, rz = Risk.obstacleHit(o, 1.1, p.x + nx2 * 0.5, ground + 3, p.z + nz2 * 0.5)
			check(hitL and (lx * nx2 + lz * nz2) < 0 and (rx * nx2 + rz * nz2) > 0, id .. " knocked toward the side you stand on")
		else
			local low = Risk.pose(o, -o.phase * o.period) -- theta 0: the bottom of the arc
			check(near(low.y - o.g, Risk.SWING_LOW, 1e-6) and near(low.s, 0.5, 1e-6), id .. " swing low mid-arc")
			local high = Risk.pose(o, (0.25 - o.phase) * o.period)
			check(high.y - o.g > 7, id .. " swing high at the end of its arc (" .. (high.y - o.g) .. ")")
			check(Risk.obstacleHit(o, -o.phase * o.period, low.x, o.g + 3, low.z), id .. " under the low lantern: a hit")
			check(not Risk.obstacleHit(o, (0.25 - o.phase) * o.period, high.x, o.g + 3, high.z), id .. " under the high lantern: safe")
			check(not Risk.obstacleHit(o, -o.phase * o.period, low.x - o.uz * 3.5, o.g + 3, low.z + o.ux * 3.5), id .. " beside the arc: safe")
		end
		check(not Risk.obstacleHit(o, NAN, 0, 0, 0) and not Risk.obstacleHit(o, 1, NAN, 3, 0) and not Risk.obstacleHit(o, 1, 0, math.huge, 0), "obstacleHit: NaN never hits")
		local p = Risk.pose(o, NAN)
		check(p.x == p.x and p.y == p.y, "pose: NaN clock falls back to t = 0")
	end
end
check(seen.roller and seen.swing, "both obstacle kinds are used")

---------------------------------------------------------------- trample
local runners = {{x = 0, z = 0, hx = 1, hz = 0}, {x = 10, z = 0, hx = 1, hz = 0}}
local hit, dx, dz = Risk.trample(0.5, 1, false, false, runners)
check(hit and near(dx, 0, 1e-9) and near(dz, 1, 1e-9), "trample: in the column's path, knocked sideways (to your side)")
hit, dx, dz = Risk.trample(0.5, -1, false, false, runners)
check(hit and near(dz, -1, 1e-9), "trample: the other side pushes the other way")
check(Risk.trample(0, 0, false, false, runners), "trample: dead centre still pushes (a side is chosen)")
check(not Risk.trample(0.5, 1, true, false, runners), "trample: dashing through is safe")
check(not Risk.trample(0.5, 1, false, true, runners), "trample: shielded (just trampled / respawned) is safe")
check(not Risk.trample(0, Risk.TRAMPLE_REACH + 0.1, false, false, runners), "trample: clear of the column is safe")
check(not Risk.trample(NAN, 0, false, false, runners) and not Risk.trample(0, 0, false, false, {{x = NAN, z = 0}}), "trample: NaN ignored")
check(not Risk.trample(0, 0, false, false, nil), "trample: no runners")

---------------------------------------------------------------- daredevil ledge
for _, entry in ipairs(all) do
	local x, z = Risk.ledge(entry.def, entry.h)
	check(x ~= nil, entry.arena .. " " .. entry.h.id .. " has a daredevil ledge")
	local d = GroundMap.chasmDistance(entry.h, x, z)
	check(d >= Risk.LEDGE_GAP - 0.05 and d <= Risk.LEDGE_GAP + 0.05, entry.arena .. " ledge hugs the drop (" .. d .. ")")
	check(GroundMap.inPolygon(entry.def.bounds, x, z), entry.arena .. " ledge inside the arena")
	local cp = entry.h.checkpoints[1]
	check((x - cp.x) ^ 2 + (z - cp.z) ^ 2 > (GroundMap.chasmDistance(entry.h, cp.x, cp.z) + 2) ^ 2, entry.arena .. " ledge on the far side from the pad")
	for _, cr in ipairs(entry.h.crossings or {}) do
		check(GroundMap.segDist(x, z, cr.ax, cr.az, cr.bx, cr.bz) >= cr.half + 4, entry.arena .. " ledge clear of the crossing")
	end
	check(not Risk.spotOk(entry.def, x, z), entry.arena .. " (no spill ever lands on the ledge: it is closer than SPILL_GAP)")
end
check(Risk.ledge(Arenas.meadow, {cx = 0 / 0}) == nil, "ledge: NaN chasm -> nil")

---------------------------------------------------------------- crumble
local tile = {state = "solid"}
check(Risk.crumbleStep(tile, 10, false) == "solid", "crumble: untouched stays solid")
local state, changed = Risk.crumbleStep(tile, 10, true)
check(state == "shake" and changed, "crumble: stepped on -> shake")
check(Risk.crumbleStep(tile, 10 + Risk.CRUMBLE.shake - 0.01, true) == "shake", "crumble: shakes for its warning time")
check(Risk.crumbleStep(tile, 10 + Risk.CRUMBLE.shake, false) == "down", "crumble: then drops")
local downAt = 10 + Risk.CRUMBLE.shake
check(Risk.crumbleStep(tile, downAt + Risk.CRUMBLE.down - 0.01, true) == "down", "crumble: stays down")
check(Risk.crumbleStep(tile, downAt + Risk.CRUMBLE.down, true) == "solid", "crumble: reforms")
check(Risk.crumbleStep(tile, downAt + Risk.CRUMBLE.down + 0.1, true) == "solid", "crumble: a short rest before it can shake again")
check(Risk.crumbleStep(tile, downAt + Risk.CRUMBLE.down + Risk.CRUMBLE.rest, true) == "shake", "crumble: then shakes again")
check(Risk.crumbleStep(tile, NAN, true) == "shake" and select(2, Risk.crumbleStep(tile, NAN, true)) == false, "crumble: NaN clock changes nothing")

print(string.format("SparkRisk: %d assertions passed", assertions))
