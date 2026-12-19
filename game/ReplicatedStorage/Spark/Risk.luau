-- Risk elements (2026-12-18; owner: "places for you to fall through and respawn
-- back somewhere and lose what you have ... make it more exciting"). Pure rules
-- shared by the server (authority) and the client (rendering); no engine objects,
-- arena-relative studs, NaN-safe. Design rules (docs/GAME1_RISK_AND_IMMERSION.md):
-- every risk is READABLE (glowing rim, visible track, telegraph), RECOVERABLE
-- (only carried Sparks are at stake and they land where anyone can recatch them;
-- banked score, pen, album and upgrades are never touched) and SOLO-SAFE (nothing
-- blocks the spawn -> herd -> bank path).
--
--   Chasms    sinkhole / rift / hole in the ice (GroundMap.chasms). A root that sinks
--             FALL_DROP below the rim inside the footprint is a fall: every carried
--             Spark spills on the rim near the fall point, the player respawns on the
--             chasm's checkpoint pad with a SHIELD.
--   Obstacles "roller" (hay bale, boulder: to and fro on a visible track) and
--             "swing" (a lantern on a gantry, low only mid-arc). The pose is a pure
--             function of the shared arena clock: clients animate it with no
--             replication and the server hit-tests the same function.
--   Trample   stampede runners knock aside a player in the column's path who is not
--             dashing (dash through it, or get clear).
--   Crumble   crossing tiles over a chasm: shake after a player steps on, drop, reform.
--   Ledge     the Daredevil Spark spot on a chasm's far rim (Risk.ledge).
local GroundMap = if script then require(script.Parent.GroundMap) else require("./GroundMap")

local Risk = {}

Risk.FALL_DROP = 2.5 -- root this far below the rim (the generic below-floor rescue is at 4)
Risk.FALL_SLACK = 3 -- horizontal slack: Terrain cells at the edge are carved by their centre
Risk.SHIELD = 2.5 -- seconds of protection after a respawn
Risk.QUARANTINE = 1 -- seconds of no catching after the respawn (a path discontinuity)
Risk.SPILL_GAP = 3.5 -- spilled Sparks land at least this far outside every chasm
Risk.SPILL_SPACING = 2.6
Risk.SPILL_MAX = 24
Risk.BODY = 1.2 -- player body radius for hit tests
Risk.LAG = 0.1 -- the server tests obstacles where clients drew them ~0.1 s ago
Risk.KNOCK = 8 -- studs (client Movement.knock clamps to 12)
Risk.OBSTACLE_IMMUNE = 2
Risk.SWING_LOW = 2.6 -- lantern centre height above the ground at the bottom of the arc
Risk.TRAMPLE_REACH = 2.6
Risk.TRAMPLE_SPILL = 3
Risk.TRAMPLE_KNOCK = 9
Risk.TRAMPLE_IMMUNE = 2.5
Risk.TRAMPLE_DAZE = 1.2
Risk.CRUMBLE = {shake = 0.6, down = 4, rest = 0.5}
-- Daredevil ledge: a Rare-or-better Spark appears this far outside a chasm's edge on
-- its far side; a ring round it has to hug the drop.
Risk.LEDGE_GAP = 3.2
Risk.DAREDEVIL = {every = 35, life = 25, tether = 1.5, rarity = 3}

local TAU = math.pi * 2

local function finite(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
Risk.finite = finite

---------------------------------------------------------------- chasms
-- The chasm a player at arena-relative root (x, y, z) has fallen into, or nil.
function Risk.fall(arena, x, y, z)
	if not finite(x) or not finite(y) or not finite(z) or type(arena) ~= "table" then return nil end
	local h = GroundMap.chasmAt(arena, x, z, Risk.FALL_SLACK)
	if h and y < h.rim - Risk.FALL_DROP then return h end
	return nil
end

-- The respawn pad for a fall at (x, z): the chasm's nearest checkpoint.
function Risk.checkpoint(h, x, z)
	local best, bestD = nil, math.huge
	for _, q in ipairs(h.checkpoints or {}) do
		local d = if finite(x) and finite(z) then (q.x - x) ^ 2 + (q.z - z) ^ 2 else 0
		if d < bestD then best, bestD = q, d end
	end
	return best or {x = h.cx, z = h.cz}
end

local function solidClear(arena, x, z, pad)
	for _, f in ipairs(arena.features or {}) do
		if (f.solid or f.creatureBlock) and f.type ~= "chasm" then
			local d
			if f.points then
				d = GroundMap.polylineDistance(f.points, x, z, false) - (f.width or 2) / 2
			elseif f.rx then
				local k = math.sqrt(((x - f.x) / f.rx) ^ 2 + ((z - f.z) / f.rz) ^ 2)
				d = (k - 1) * math.min(f.rx, f.rz)
			elseif f.x then
				d = math.sqrt((x - f.x) ^ 2 + (z - f.z) ^ 2) - (f.r or 2)
			end
			if d and d < pad then return false end
		end
	end
	return true
end

-- A legal resting spot for a spilled Spark: inside the bounds (3 studs in), clear of
-- every chasm by SPILL_GAP, of solids and creature blockers, and of bank rings.
function Risk.spotOk(arena, x, z)
	if not finite(x) or not finite(z) then return false end
	local bounds = arena.fieldBounds or arena.bounds
	if bounds and (not GroundMap.inPolygon(bounds, x, z) or GroundMap.polylineDistance(bounds, x, z, true) < 3) then return false end
	for _, h in ipairs(GroundMap.chasms(arena)) do
		if GroundMap.chasmDistance(h, x, z) < Risk.SPILL_GAP - 1e-6 then return false end
	end
	for _, ring in ipairs(arena.bankRings or {}) do
		if (x - ring.x) ^ 2 + (z - ring.z) ^ 2 < (ring.r + 2) ^ 2 then return false end
	end
	return solidClear(arena, x, z, 1)
end

-- Nearest point on a chasm's footprint axis, the outward normal on the SAFE side
-- (circle: toward the fall point; band: the checkpoint's side) and the tangent.
local function rimFrame(h, x, z)
	if h.points then
		local best, qx, qz, tx, tz = math.huge, h.points[1][1], h.points[1][2], 1, 0
		for i = 1, #h.points - 1 do
			local a, b = h.points[i], h.points[i + 1]
			local dx, dz = b[1] - a[1], b[2] - a[2]
			local l2 = dx * dx + dz * dz
			if l2 > 0 then
				local u = math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / l2, 0, 1)
				local px, pz = a[1] + dx * u, a[2] + dz * u
				local d = (px - x) ^ 2 + (pz - z) ^ 2
				if d < best then
					local l = math.sqrt(l2)
					best, qx, qz, tx, tz = d, px, pz, dx / l, dz / l
				end
			end
		end
		local nx, nz = -tz, tx
		local cp = Risk.checkpoint(h, x, z)
		if (cp.x - qx) * nx + (cp.z - qz) * nz < 0 then nx, nz = -nx, -nz end
		return qx, qz, nx, nz, tx, tz, h.half
	end
	local dx, dz = x - h.x, z - h.z
	local l = math.sqrt(dx * dx + dz * dz)
	if l < 0.5 then
		local cp = Risk.checkpoint(h, x, z)
		dx, dz = cp.x - h.x, cp.z - h.z
		l = math.sqrt(dx * dx + dz * dz)
		if l < 1e-6 then dx, dz, l = 0, 1, 1 end
	end
	local nx, nz = dx / l, dz / l
	return h.x, h.z, nx, nz, -nz, nx, h.r
end

-- Spill points for `count` Sparks after a fall at (x, z) into chasm h: rows along
-- the rim near the fall point, on the safe side, each a legal spot; the rest go
-- around the checkpoint pad (validated safe by design/fable/tools/validate.py).
function Risk.spill(arena, h, x, z, count)
	count = math.clamp(math.floor(tonumber(count) or 0), 0, Risk.SPILL_MAX)
	local out = {}
	if count == 0 then return out end
	if not finite(x) or not finite(z) then x, z = h.cx, h.cz end
	local qx, qz, nx, nz, tx, tz, reach = rimFrame(h, x, z)
	local order = {0, 1, -1, 2, -2, 3, -3}
	for row = 0, 3 do
		local out1 = reach + Risk.SPILL_GAP + 0.5 + row * 2.4
		for _, k in ipairs(order) do
			if #out >= count then return out end
			local px, pz
			if h.points then
				px, pz = qx + nx * out1 + tx * k * Risk.SPILL_SPACING, qz + nz * out1 + tz * k * Risk.SPILL_SPACING
			else
				local a = math.atan2(nz, nx) + k * Risk.SPILL_SPACING / out1
				px, pz = h.x + math.cos(a) * out1, h.z + math.sin(a) * out1
			end
			if Risk.spotOk(arena, px, pz) then table.insert(out, {x = px, z = pz}) end
		end
	end
	local cp = Risk.checkpoint(h, x, z)
	local k = 0
	while #out < count do
		k += 1
		local a, d = k * 2.4, 2.5 + (k % 3)
		local px, pz = cp.x + math.cos(a) * d, cp.z + math.sin(a) * d
		table.insert(out, if Risk.spotOk(arena, px, pz) then {x = px, z = pz} else {x = cp.x, z = cp.z})
	end
	return out
end

-- Any scatter point (zaps, obstacle hits, trample): moved out of a chasm onto its
-- safe rim, so a spilled Spark never rests over a hole.
function Risk.safeSpot(arena, x, z)
	if not finite(x) or not finite(z) or type(arena) ~= "table" then return x, z end
	local h = GroundMap.chasmAt(arena, x, z, Risk.SPILL_GAP)
	if not h then return x, z end
	local p = Risk.spill(arena, h, x, z, 1)[1]
	return p.x, p.z
end

---------------------------------------------------------------- obstacles
local compiled = setmetatable({}, {__mode = "k"})

-- Compiled obstacles of an arena: {id, kind, ax, az, bx, bz, ux, uz, len, r,
-- period, phase, g (ground), amp, length, pivot (swings)}.
function Risk.obstacles(arena)
	local list = compiled[arena]
	if list then return list end
	list = {}
	for _, f in ipairs(arena.features or {}) do
		if (f.type == "roller" or f.type == "swing") and f.points and #f.points >= 2 then
			local a, b = f.points[1], f.points[2]
			local dx, dz = b[1] - a[1], b[2] - a[2]
			local len = math.sqrt(dx * dx + dz * dz)
			if len > 1 then
				local o = {id = f.id, kind = f.type, theme = f.theme, ax = a[1], az = a[2], bx = b[1], bz = b[2],
					ux = dx / len, uz = dz / len, len = len, r = f.r or 2, period = math.max(2, f.period or 8),
					phase = f.phase or 0, def = f, arena = arena}
				o.g = GroundMap.surface(arena, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2)
				if o.kind == "swing" then
					o.amp = math.rad(math.clamp(f.swing or 60, 20, 80))
					o.length = (len / 2) / math.sin(o.amp)
					o.pivot = o.length + Risk.SWING_LOW
				end
				table.insert(list, o)
			end
		end
	end
	compiled[arena] = list
	return list
end

-- Pose at arena clock t -> {x, y, z, s (0..1 along the track), roll (rad),
-- swing (rad), vx, vz (horizontal velocity, studs/s)}. Deterministic and periodic.
function Risk.pose(o, t)
	if not finite(t) then t = 0 end
	local w = TAU / o.period
	local a = w * t + o.phase * TAU
	if o.kind == "swing" then
		local theta = o.amp * math.sin(a)
		local off = o.length * math.sin(theta)
		local cx, cz = (o.ax + o.bx) / 2, (o.az + o.bz) / 2
		local omega = o.amp * w * math.cos(a)
		local v = o.length * math.cos(theta) * omega
		return {x = cx + o.ux * off, z = cz + o.uz * off, y = o.g + o.pivot - o.length * math.cos(theta),
			s = 0.5 + off / o.len, swing = theta, roll = 0, vx = o.ux * v, vz = o.uz * v}
	end
	-- Roller: eased to and fro (it slows and pauses at each end: easy to read).
	local s = (1 - math.cos(a)) / 2
	local v = o.len * w * math.sin(a) / 2
	local x, z = o.ax + (o.bx - o.ax) * s, o.az + (o.bz - o.az) * s
	return {x = x, z = z, y = GroundMap.baseSurface(o.arena, x, z) + o.r, s = s,
		roll = s * o.len / o.r, swing = 0, vx = o.ux * v, vz = o.uz * v}
end

-- Hit test against a player's arena-relative root (x, y, z) at arena clock t.
-- -> hit (bool), knock direction (dx, dz: off the track, with the obstacle's motion).
function Risk.obstacleHit(o, t, x, y, z)
	if not finite(t) or not finite(x) or not finite(y) or not finite(z) then return false end
	local p = Risk.pose(o, t)
	local dx, dz = x - p.x, z - p.z
	local flat = math.sqrt(dx * dx + dz * dz)
	local hit
	if o.kind == "swing" then
		-- The body is a vertical segment from the feet (root - 3) to the head (root + 2).
		local cy = math.clamp(p.y, y - 3, y + 2)
		hit = math.sqrt(flat * flat + (p.y - cy) ^ 2) <= o.r + Risk.BODY
	else
		-- A clean jump clears the bale: feet above its top (less half a stud).
		hit = flat <= o.r + Risk.BODY and y - 3 < p.y + o.r - 0.5
	end
	if not hit then return false end
	-- Push off the track: the side the player stands on, plus the obstacle's motion.
	local nx, nz = -o.uz, o.ux
	local side = dx * nx + dz * nz
	if math.abs(side) < 1e-3 then side = 1 end
	local sign = if side >= 0 then 1 else -1
	local speed = math.sqrt(p.vx * p.vx + p.vz * p.vz)
	local kx, kz = nx * sign, nz * sign
	if speed > 0.5 then kx, kz = kx + p.vx / speed * 0.5, kz + p.vz / speed * 0.5 end
	local l = math.sqrt(kx * kx + kz * kz)
	return true, kx / l, kz / l
end

---------------------------------------------------------------- trample
-- A charging stampede runner's NOMINAL spot (route position + lane, before it
-- swerves round a body): (x, z) with heading (hx, hz). The player at (px, pz) is
-- trampled within TRAMPLE_REACH unless dashing or shielded.
-- -> hit, push direction (dx, dz) sideways away from the column.
function Risk.trample(px, pz, dashing, shielded, runners)
	if dashing or shielded or not finite(px) or not finite(pz) or type(runners) ~= "table" then return false end
	for _, r in ipairs(runners) do
		if finite(r.x) and finite(r.z) then
			local dx, dz = px - r.x, pz - r.z
			if dx * dx + dz * dz <= Risk.TRAMPLE_REACH * Risk.TRAMPLE_REACH then
				local hx, hz = r.hx or 1, r.hz or 0
				local nx, nz = -hz, hx
				local side = dx * nx + dz * nz
				if math.abs(side) < 1e-3 then side = 1 end
				local sign = if side >= 0 then 1 else -1
				local l = math.sqrt(nx * nx + nz * nz)
				if l < 1e-6 then return true, 1, 0 end
				return true, nx / l * sign, nz / l * sign
			end
		end
	end
	return false
end

---------------------------------------------------------------- daredevil ledge
-- Pure: the ledge spot of chasm h (from GroundMap.chasms), or nil. Far side from the
-- checkpoint; a band's spot keeps clear of its crumbling crossing; inside the bounds,
-- off bank rings and solids, and only LEDGE_GAP from this hole (SPILL_GAP from others).
function Risk.ledge(arena, h)
	if type(h) ~= "table" or not finite(h.cx) then return nil end
	local cp = h.checkpoints and h.checkpoints[1] or {x = h.cx, z = h.cz - 10}
	local function ok(x, z)
		if not finite(x) or not finite(z) then return false end
		local bounds = arena.fieldBounds or arena.bounds
		if bounds and (not GroundMap.inPolygon(bounds, x, z) or GroundMap.polylineDistance(bounds, x, z, true) < 5) then return false end
		for _, o in ipairs(GroundMap.chasms(arena)) do
			local d = GroundMap.chasmDistance(o, x, z)
			if (o == h and d < Risk.LEDGE_GAP - 0.05) or (o ~= h and d < Risk.SPILL_GAP) then return false end
		end
		for _, ring in ipairs(arena.bankRings or {}) do
			if (x - ring.x) ^ 2 + (z - ring.z) ^ 2 < (ring.r + 4) ^ 2 then return false end
		end
		for _, d in ipairs(h.crossings or {}) do
			if GroundMap.segDist(x, z, d.ax, d.az, d.bx, d.bz) < d.half + 4 then return false end
		end
		return solidClear(arena, x, z, 2)
	end
	if h.points then
		local a, b = h.points[1], h.points[#h.points]
		local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
		if len < 1e-6 then return nil end
		local nx, nz = -(b[2] - a[2]) / len, (b[1] - a[1]) / len
		if (cp.x - h.cx) * nx + (cp.z - h.cz) * nz > 0 then nx, nz = -nx, -nz end
		for _, t in ipairs({0.3, 0.7, 0.15, 0.85, 0.5}) do
			local x = a[1] + (b[1] - a[1]) * t + nx * (h.half + Risk.LEDGE_GAP)
			local z = a[2] + (b[2] - a[2]) * t + nz * (h.half + Risk.LEDGE_GAP)
			if ok(x, z) then return x, z end
		end
		return nil
	end
	local base = math.atan2(h.cz - cp.z, h.cx - cp.x)
	for _, off in ipairs({0, 0.5, -0.5, 1, -1, 1.5, -1.5}) do
		local x = h.cx + math.cos(base + off) * (h.r + Risk.LEDGE_GAP)
		local z = h.cz + math.sin(base + off) * (h.r + Risk.LEDGE_GAP)
		if ok(x, z) then return x, z end
	end
	return nil
end

---------------------------------------------------------------- crumble
-- Tile state machine: "solid" -> (stood on, after `rest`) "shake" -> (shake s)
-- "down" (no collision) -> (down s) "solid". -> state, changed.
function Risk.crumbleStep(tile, now, occupied)
	if not finite(now) then return tile.state, false end
	local C = Risk.CRUMBLE
	local since = if finite(tile.at) then now - tile.at else math.huge
	if tile.state == "shake" then
		if since >= C.shake - 1e-9 then tile.state, tile.at = "down", now; return "down", true end
	elseif tile.state == "down" then
		if since >= C.down - 1e-9 then tile.state, tile.at = "solid", now; return "solid", true end
	else
		tile.state = "solid"
		if occupied and since >= C.rest - 1e-9 then tile.state, tile.at = "shake", now; return "shake", true end
	end
	return tile.state, false
end

return Risk
