-- Pod spawning and respawn from arena data (WP-06). Pure apart from the
-- injected `make(def, x, z, extras)` that turns a spawn into a creature record.
-- Rules (Design.Tuning.density): base live cap per arena, respawn after
-- podRespawnSeconds x 1/(0.6 + 0.4 x players), never within
-- podRespawnMinPlayerDistance of a player (a spare habitat is used instead), and
-- species pod sizes from the arena's pods list. Cubloom pods share one flock
-- record; Flutterwinks share the arena's perch flowers. A habitat standing on a
-- solid (habitat.on, the Canyon butte top) passes home.on so Herd keeps its
-- Sparks on top instead of pushing them off.
--
-- Fizz Canyon / Aurora Arcade species get their spawn-time data in extras.kit
-- (Herd reads it as c.kit; see the Herd.luau header for every shape):
--   Zip Tail (runner)    lap of its route habitat (closed route, rest stones
--                        projected on it); pod members lap in opposite directions
--   Dune Fin (burrower)  the mounds of the burrow route inside its habitat and a
--                        fixed surfacing order (seeded per spawn)
--   Crownlet (leader)    one court table shared by the pod (slot 1 leads)
--   Starwhirl (blinker)  the crystal spire its habitat is "around" (orbit r 10);
--                        spawns on the orbit
--   Antlume (charger)    two patrol posts (post features near the habitat, else
--                        either side of it along x)
--   Ribbubble (floater)  drift direction of the nearest wind lane (if any)
-- A pod of a multi-wrap species (def.wraps > 1: the Antlume) also passes
-- extras.wrapsNeed, so natives take shared wraps (event copies stay one-wrap).
local Habitat = {}

local function len(x, z) return math.sqrt(x * x + z * z) end

local function segPointDist(px, pz, ax, az, bx, bz)
	local dx, dz = bx - ax, bz - az
	local l2 = dx * dx + dz * dz
	local u = if l2 < 1e-12 then 0 else math.clamp(((px - ax) * dx + (pz - az) * dz) / l2, 0, 1)
	return len(px - (ax + dx * u), pz - (az + dz * u))
end

-- Closed lap for a runner route: points, cumulative lengths (cum[i] = distance
-- to point i, cum[n + 1] = length) and the rest stones projected onto it, sorted
-- by distance s. Shared read-only by every runner on that route.
function Habitat.lap(route, features)
	if type(route) ~= "table" or not route.closed or type(route.points) ~= "table" then return nil end
	local pts = {}
	for _, p in ipairs(route.points) do
		if type(p[1]) == "number" and type(p[2]) == "number" then table.insert(pts, {p[1], p[2]}) end
	end
	if #pts > 2 and len(pts[1][1] - pts[#pts][1], pts[1][2] - pts[#pts][2]) < 1e-6 then table.remove(pts) end
	local n = #pts
	if n < 2 then return nil end
	local cum = {0}
	for i = 1, n do
		local a, b = pts[i], pts[i % n + 1]
		cum[i + 1] = cum[i] + len(b[1] - a[1], b[2] - a[2])
	end
	local length = cum[n + 1]
	if length <= 0 then return nil end
	local stops = {}
	for _, id in ipairs(route.restStones or {}) do
		local f = features[id]
		if f and type(f.x) == "number" and type(f.z) == "number" then
			local bestD, bestS = math.huge, 0
			for i = 1, n do
				local a, b = pts[i], pts[i % n + 1]
				local dx, dz = b[1] - a[1], b[2] - a[2]
				local l2 = dx * dx + dz * dz
				local u = if l2 > 1e-12 then math.clamp(((f.x - a[1]) * dx + (f.z - a[2]) * dz) / l2, 0, 1) else 0
				local d = len(f.x - (a[1] + dx * u), f.z - (a[2] + dz * u))
				if d < bestD then bestD, bestS = d, cum[i] + (cum[i + 1] - cum[i]) * u end
			end
			table.insert(stops, {id = id, s = bestS % length, x = f.x, z = f.z})
		end
	end
	table.sort(stops, function(a, b) return a.s < b.s end)
	return {id = route.id, points = pts, cum = cum, length = length, stops = stops}
end

-- arena: Design.Arenas[id]; creatures: Design.Creatures; density: Tuning.density.
function Habitat.new(arena, creatures, density, seed)
	local habitats = {}
	local routes = {}
	for _, r in ipairs(arena.routes or {}) do routes[r.id] = r end
	local features = {}
	for _, f in ipairs(arena.features or {}) do if f.id then features[f.id] = f end end
	for _, h in ipairs(arena.habitats) do
		-- Route habitats (Canyon's "the_run") spawn at the route's first point.
		if h.x == nil and h.route and routes[h.route] and routes[h.route].points[1] then
			local p = routes[h.route].points[1]
			h = table.clone(h); h.x, h.z, h.r = p[1], p[2], h.r or 6
		end
		if type(h.x) == "number" and type(h.z) == "number" then habitats[h.id] = h end
	end
	local perches = {}
	for _, f in ipairs(arena.features) do
		if f.type == "perch_flower" then table.insert(perches, {id = f.id, x = f.x, z = f.z, h = f.h or 6}) end
	end
	local laps = {}
	for id, r in pairs(routes) do laps[id] = Habitat.lap(r, features) end
	local pods = {}
	for index, pod in ipairs(arena.pods) do
		if not habitats[pod.habitat] or not creatures.byId[pod.species] then continue end
		table.insert(pods, {id = arena.id .. ":" .. index, species = pod.species, habitat = pod.habitat, count = pod.count,
			members = {}, respawnAt = nil, def = creatures.byId[pod.species]})
	end
	local spares = {}
	for _, id in ipairs(arena.spareHabitats or {}) do if habitats[id] then table.insert(spares, habitats[id]) end end
	return {arena = arena, habitats = habitats, spares = spares, perches = perches, pods = pods, density = density,
		state = seed or 12345, podMembers = {}, routes = routes, features = features, laps = laps}
end

local function rand(h)
	h.state = (h.state * 16807) % 2147483647
	return h.state / 2147483647
end
Habitat.rand = rand

local function alive(pod)
	local n = 0
	for _, m in ipairs(pod.members) do if not m.gone then n += 1 end end
	return n
end
Habitat.alive = alive

function Habitat.liveCount(h)
	local n = 0
	for _, pod in ipairs(h.pods) do n += alive(pod) end
	return n
end

local function clearOfPlayers(habitat, players, distance)
	for _, p in ipairs(players) do
		if len(p.x - habitat.x, p.z - habitat.z) < distance then return false end
	end
	return true
end

-- Respawn delay for a pod given the number of players in the arena.
function Habitat.delay(h, pod, players)
	local own = pod.def and pod.def.pod and pod.def.pod.respawnSeconds
	local lo, hi = h.density.podRespawnSeconds[1], h.density.podRespawnSeconds[2]
	local base = own or (lo + (hi - lo) * rand(h))
	return base / (0.6 + 0.4 * math.max(1, players))
end

---------------------------------------------------------------- kits
-- Mounds of the burrow route that lies inside the habitat (route order), with
-- the mound feature ids; else the mound features around the habitat.
local function moundsFor(h, home)
	local reach = (home.r or 8) + 6
	local arena = h.arena
	for _, r in ipairs(arena.routes or {}) do
		if r.kind == "burrow" and type(r.points) == "table" and #r.points > 0 then
			local inside = true
			for _, p in ipairs(r.points) do
				if len(p[1] - home.x, p[2] - home.z) > reach then inside = false; break end
			end
			if inside then
				local mounds = {}
				for i, p in ipairs(r.points) do
					local id = nil
					for _, f in ipairs(arena.features or {}) do
						if f.type == "mound" and type(f.x) == "number" and len(f.x - p[1], f.z - p[2]) <= 2.5 then id = f.id; break end
					end
					table.insert(mounds, {id = id or (r.id .. ":" .. i), x = p[1], z = p[2]})
				end
				return mounds
			end
		end
	end
	local mounds = {}
	for _, f in ipairs(arena.features or {}) do
		if f.type == "mound" and type(f.x) == "number" and len(f.x - home.x, f.z - home.z) <= reach then
			table.insert(mounds, {id = f.id, x = f.x, z = f.z})
		end
	end
	return mounds
end

-- Patrol posts: post features near the habitat (west to east), else two posts
-- either side of the habitat centre along x (the terraces run east-west).
local function postsFor(h, home)
	local posts = {}
	local reach = (home.r or 9) * 3
	for _, f in ipairs(h.arena.features or {}) do
		if (f.type == "lantern_post" or f.type == "post") and type(f.x) == "number"
			and len(f.x - home.x, f.z - home.z) <= reach then
			table.insert(posts, {id = f.id, x = f.x, z = f.z})
		end
	end
	if #posts >= 2 then
		table.sort(posts, function(a, b) return a.x < b.x end)
		return posts
	end
	local span = (home.r or 9) * 1.4
	return {{x = home.x - span, z = home.z}, {x = home.x + span, z = home.z}}
end

-- Unit direction of the nearest one-way wind lane segment within 24 studs.
local function windFor(h, home)
	local best, bestD = nil, 24
	for _, r in ipairs(h.arena.routes or {}) do
		if r.kind == "wind" and type(r.points) == "table" then
			for i = 1, #r.points - 1 do
				local a, b = r.points[i], r.points[i + 1]
				local d = segPointDist(home.x, home.z, a[1], a[2], b[1], b[2])
				local l = len(b[1] - a[1], b[2] - a[2])
				if d < bestD and l > 0 then best, bestD = {x = (b[1] - a[1]) / l, z = (b[2] - a[2]) / l, route = r.id}, d end
			end
		end
	end
	return best
end

-- Forget cached kits (the Dune Fin mound order): the next spawn rolls a new one.
-- Live creatures keep the kit they spawned with.
function Habitat.reroll(h)
	h.kitCache = nil
end

-- Spawn-time kit for one pod member (nil for species that need none). shared is
-- per pod spawn ({court = ...}); burrower order/spin use the habitat RNG.
function Habitat.kitFor(h, pod, home, slot, shared)
	local behavior = pod.def.behavior
	if behavior == "runner" then
		local lap = home.route and h.laps and h.laps[home.route]
		if lap then return {lap = lap, dir = if slot % 2 == 1 then 1 else -1, rest = if slot == 1 then nil else 0} end
	elseif behavior == "burrower" then
		-- Fixed mound order: rolled once per pod and habitat (learnable all session;
		-- Habitat.reroll clears it, e.g. per round), round the mound circle from a
		-- seeded start in the swim direction (next mound = the next one ahead).
		h.kitCache = h.kitCache or {}
		local key = pod.id .. "@" .. tostring(home.id)
		local cached = h.kitCache[key]
		if cached then return cached end
		local mounds = moundsFor(h, home)
		local n = #mounds
		if n > 0 then
			-- Swim centre: the habitat's (the flats' middle, where it spawns) when every
			-- mound lies inside it, else the mounds' centroid.
			local cx, cz = home.x, home.z
			for _, m in ipairs(mounds) do
				if len(m.x - cx, m.z - cz) > (home.r or 8) + 2 then
					cx, cz = 0, 0
					for _, mm in ipairs(mounds) do cx += mm.x / n; cz += mm.z / n end
					break
				end
			end
			local byAngle = {}
			for i, m in ipairs(mounds) do table.insert(byAngle, {i = i, a = math.atan2(m.z - cz, m.x - cx)}) end
			table.sort(byAngle, function(a, b) return a.a < b.a end)
			local start = 1 + math.floor(rand(h) * n) % n
			local spin = if rand(h) < 0.5 then -1 else 1
			local order = {}
			for k = 0, n - 1 do table.insert(order, byAngle[(start - 1 + k * spin) % n + 1].i) end
			local kit = {mounds = mounds, order = order, cx = cx, cz = cz, spin = spin}
			h.kitCache[key] = kit
			return kit
		end
	elseif behavior == "blinker" then
		local id = home.around and home.around[1]
		local f = id and h.features and h.features[id]
		if f and type(f.x) == "number" and type(f.z) == "number" then return {spire = {id = f.id, x = f.x, z = f.z, r = 10}} end
	elseif behavior == "leader" then
		if shared and shared.court then return {court = shared.court, slot = slot} end
	elseif behavior == "charger" then
		return {posts = postsFor(h, home)}
	elseif behavior == "floater" then
		local wind = windFor(h, home)
		if wind then return {wind = wind} end
	end
	return nil
end

-- Spawn one pod's members at its habitat (or a spare when a player is too close).
-- -> true when spawned.
function Habitat.spawnPod(h, pod, now, players, make)
	local home = h.habitats[pod.habitat]
	local minDistance = h.density.podRespawnMinPlayerDistance
	if not clearOfPlayers(home, players, minDistance) then
		home = nil
		for _, spare in ipairs(h.spares) do
			if clearOfPlayers(spare, players, minDistance) then home = spare; break end
		end
	end
	if not home then return false end
	if Habitat.liveCount(h) + pod.count > h.density.baseLiveCapPerArena then return false end
	table.clear(pod.members)
	local flock
	if pod.def.behavior == "flock" then
		flock = {members = {}, x = home.x, z = home.z, heading = rand(h) * math.pi * 2, seed = rand(h) * 20,
			home = {x = home.x, z = home.z, r = home.r}}
	end
	local shared = {}
	if pod.def.behavior == "leader" then shared.court = {members = {}, leader = nil, trail = {}} end
	local spread = math.min(3, (home.r or 4) * 0.4)
	for slot = 1, pod.count do
		local a = slot * 2.4 + rand(h) * 0.6
		local r = if pod.count == 1 then 0 else spread * (0.6 + 0.4 * rand(h))
		local x, z = home.x + math.cos(a) * r, home.z + math.sin(a) * r
		local kit = Habitat.kitFor(h, pod, home, slot, shared)
		if kit and kit.lap then
			x, z = kit.lap.points[1][1], kit.lap.points[1][2] -- on the lane at its start
		elseif kit and kit.spire then
			x, z = kit.spire.x + math.cos(a) * kit.spire.r, kit.spire.z + math.sin(a) * kit.spire.r -- on the orbit
		end
		-- wrapsNeed: a native multi-wrap species (Antlume, wraps 2) takes shared wraps;
		-- event copies (Bloom Burst, Stampede) are not spawned here and stay one-wrap.
		local wraps = pod.def.wraps
		local c = make(pod.def, x, z, {podId = pod.id, home = {x = home.x, z = home.z, r = home.r, on = home.on},
			flock = flock, slot = slot, perches = if pod.def.behavior == "percher" then h.perches else nil, kit = kit,
			wrapsNeed = if type(wraps) == "number" and wraps > 1 then wraps else nil})
		table.insert(pod.members, c)
		if flock then table.insert(flock.members, c) end
		if shared.court then
			table.insert(shared.court.members, c)
			if slot == 1 then shared.court.leader = c end
		end
	end
	h.podMembers[pod.id] = pod.members
	pod.respawnAt = nil
	pod.spawnedAt = now
	return true
end

function Habitat.seed(h, now, make)
	for _, pod in ipairs(h.pods) do Habitat.spawnPod(h, pod, now, {}, make) end
end

-- players: {{x, z}} in this arena. Schedules and performs respawns.
function Habitat.step(h, now, players, make)
	local spawned = 0
	for _, pod in ipairs(h.pods) do
		if alive(pod) == 0 then
			if pod.respawnAt == nil then
				pod.respawnAt = now + Habitat.delay(h, pod, #players)
			elseif now >= pod.respawnAt then
				if Habitat.spawnPod(h, pod, now, players, make) then
					spawned += 1
				else
					pod.respawnAt = now + 1 -- blocked (player nearby or cap): retry shortly
				end
			end
		end
	end
	return spawned
end

return Habitat
