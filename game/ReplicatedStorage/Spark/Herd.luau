-- Per-species creature state machines (WP-06), pure and shared. The server steps
-- every creature at the 10 Hz heartbeat; nothing here touches Roblox. Numbers
-- come from Design.Creatures (species) and Design.Tuning; a few behaviour
-- constants that the design states in prose live in Herd.K below.
--
-- Creature record (arena-relative studs):
--   {id, species, def, x, z, heading, state, stateAt, until, height, catchable,
--    home = {x, z, r, on?}, podId, flock = flockRecord?, perches?, kit?, seed,
--    dazedUntil, boopUntil, boopX, boopZ, starter, extra}
--
-- kit: spawn-time data from Habitat.spawnPod for the Fizz Canyon and Aurora
-- Arcade species (read as c.kit; every field optional):
--   Zip Tail   {lap = {points = {{x, z}}, cum, length, stops = {{id, s, x, z}}}, dir = 1|-1, rest = s?}
--   Dune Fin   {mounds = {{id, x, z}}, order = {mound index, ...}, cx, cz, spin = 1|-1}
--   Crownlet   {court = {members, leader, trail, frozenUntil?, boltUntil?}, slot}
--   Starwhirl  {spire = {id, x, z, r = 10}}
--   Antlume    {posts = {{x, z}, {x, z}}}
--   Ribbubble  {wind = {x, z}?} (unit drift direction of the nearest wind lane)
-- Without its kit a species falls back (Herd.FALLBACK), so Bloom Burst, storms,
-- Golden Runaway and event Stampedes can spawn any species anywhere.
--
-- State name -> HerdNet state code (4 bits). Several names share a code; the
-- client poses by code and gait family (design/fable/03 section 2). * = uncatchable.
--    0 graze, orbit, regroup              8 feeding
--    1 alert                              9 charging, lapping, rampage*
--    2 flee                              10 dazed
--    3 crouch, tucked, sliding, set,     11 cinched
--      retracted, puff                   12 scatter
--    4 airborne*, blinking*              13 huddle
--    5 perched, resting, basking         14 burrowed*
--    6 flying*, floating*                15 winded, confused
--    7 lean, skid, spinup, rear, diving
--
-- Server hooks (Main): Herd.step(c, ctx, dt, now), Herd.boop(c, now, sx, sz, dx?, dz?),
-- Herd.cuts(c, ribbons, now), Herd.wrapsFor(def), Herd.onWrap(c, now, x, z),
-- Herd.onCaptured(list, ctx, now), Herd.encircle(c, path, now, enclosedFraction).
-- c.glowFeature names an arena feature (rest stone, mound) that should glow now.
local Herd = {}

Herd.CODES = {graze = 0, alert = 1, flee = 2, crouch = 3, airborne = 4, perched = 5, flying = 6, lean = 7,
	feeding = 8, charging = 9, dazed = 10, cinched = 11, scatter = 12, huddle = 13,
	-- Fizz Canyon / Aurora Arcade (see the table above).
	orbit = 0, regroup = 0,
	tucked = 3, sliding = 3, set = 3, retracted = 3, puff = 3,
	blinking = 4,
	resting = 5, basking = 5,
	floating = 6,
	skid = 7, spinup = 7, rear = 7, diving = 7,
	lapping = 9, rampage = 9,
	burrowed = 14,
	winded = 15, confused = 15}
Herd.UNCATCHABLE = {airborne = true, flying = true, burrowed = true, floating = true, blinking = true, rampage = true}

Herd.K = {
	alertSeconds = 0.3,          -- Pip: ears flatten, one squeak, then scoot
	podPull = 0.6,               -- toward-pod weight in flee steering (03 section 2)
	calmSeconds = 1.2,           -- no player inside awareness this long -> graze again
	margin = 2.5,                -- obstacle / water / boundary margin
	hopInterval = 2.6, crouchSeconds = 0.5, airSeconds = 0.7, hopDistance = 12, hopArc = 5,
	flockTurnDelay = 0.4, flockSpacing = 2.7, scatterSeconds = 3,
	perchSeconds = 4.0, takeoffDelay = 0.6, flightMin = 5, flightMax = 7, flightHeight = 9, perchGlowLead = 1.5,
	boopShove = 6, boopAlert = 0.8, boopSeconds = 0.25,
	feedIgnore = 5,              -- Bloom Burst feeders ignore players outside this
	starterTether = 3,           -- starter Pips never wander further than this from home
	-- Huddle (Build 2, owner playtest: circling did not visibly work): a ribbon that
	-- wraps >= huddleCoverage of the way round a Pip or Cubloom makes it stop
	-- fleeing and huddle toward the ring's middle, shivering, until released.
	huddleCoverage = 0.55, huddleGrace = 0.7, huddleSpeed = 2.5,
	-- Wariness (D1, owner playtest: "caught pretty much the entire map"). c.wary is
	-- the rarity index (1 Common .. 7 Secret) set by the server; starters have none.
	awareScale = 1.3,            -- wild Sparks notice you from further away
	awarePerRarity = 0.07,       -- +7 % awareness per rarity step
	nervousRange = 1.6,          -- calm Sparks edge away inside awareness x this
	nervousSpeed = 0.55,         -- ... at this fraction of their idle speed
	dartFrom = 3,                -- Rare and better dart while fleeing
	dartEvery = 1.6, dartEveryPerRarity = 0.15, dartSeconds = 0.35, dartBoost = 1.4,
	-- Huddle breakout: Rare+ only stay huddled this long, then burst out once
	-- and ignore rings for huddleCooldown (close the loop fast!).
	huddleHold = {[3] = 2.2, [4] = 1.6, [5] = 1.2, [6] = 1.0, [7] = 0.9},
	huddleCooldown = 3,
	-- Fallbacks for a species running a borrowed behaviour (no kit): Zip Tail and
	-- Dune Fin have awareness 0 and several species have no flee speed.
	fallbackAwareness = 12, fallbackFlee = 9,
	-- Sunshell (anchor): tucks inside 8 studs (immovable, catchable); a dash boop
	-- on a tucked shell slides it 14 studs in the dash direction, bowling others.
	tuckRange = 8, untuckSeconds = 1.0, slideDistance = 14, slideSpeed = 20, slideFind = 20,
	bowlRadius = 3.2, bowlMin = 4, chainSlide = 0.7,
	-- Zip Tail (runner on THE RUN): laps at speed.run, rests 1.5 s at each rest
	-- stone (the last 0.3 s a set crouch), a frontal boop skids and reverses it.
	lapSpeed = 32, restSeconds = 1.5, setSeconds = 0.3, restSnap = 3, skidSeconds = 0.4,
	stoneGlowLead = 1.0, frontalDot = -0.3,
	-- Prism Prickle (cutter): axis-aligned skitter legs, a 90-degree turn after
	-- every leg; spines cut ribbons within 2.5 studs and retract for 2.0 s after
	-- every third turn (tick-tick-TOCK).
	spineReach = 2.5, retractSeconds = 2.0, turnsPerRetract = 3, legFlee = 0.7, legGraze = 1.3, legMin = 0.2,
	-- Dune Fin (burrower): swims burrowed 5-6 s between mounds in a fixed order,
	-- the target mound glows 1.5 s early, basks 3.0 s (last 0.5 s = dive telegraph).
	swimMin = 5, swimMax = 6, finSpeed = 18, moundGlowLead = 1.5, baskSeconds = 3.0, diveSeconds = 0.5,
	breachSeconds = 0.4, breachHeight = 1.5, finDip = 3,
	-- Crownlet (leader): followers copy the leader's path 0.5 s / 1.0 s behind;
	-- only followers caught -> the leader bolts at 18 for 4 s; the leader caught
	-- alone -> the followers freeze, confused, for 3 s.
	courtLag = 0.5, courtGap = 2.4, courtTrail = 1.6, courtCatchup = 20, boltSpeed = 18, boltSeconds = 4,
	freezeSeconds = 3,
	-- Ribbubble (floater): a dashing player, or one faster than 26, within
	-- def.awareness (14) -> 0.35 s puff, then 2.5 s floating 10 studs up, drifting downwind.
	startleSpeed = 26, puffSeconds = 0.35, floatSeconds = 2.5, floatHeight = 10, floatRise = 0.4, floatFall = 0.5,
	floatGrace = 1.0, driftSpeed = 6,
	-- Starwhirl (blinker): orbits its spire at radius 10; a live ribbon enclosing
	-- > 70 % of the angle around it -> 0.5 s spin-up, 9-stud blink toward the
	-- widest gap (uncatchable 0.2 s), 4 s cooldown.
	orbitRadius = 10, orbitSpeed = 20, blinkCoverage = 0.7, spinupSeconds = 0.5, blinkDistance = 9,
	blinkSeconds = 0.2, blinkCooldown = 4, regroupSpeed = 8,
	-- Antlume (charger): patrols between posts; after a wrap it rears 0.8 s, charges
	-- 40 studs at speed.charge (uncatchable, cuts ribbons), then stands winded 3 s.
	rearSeconds = 0.8, chargeDistance = 40, chargeSpeed = 34, windedSeconds = 3, chargeCutReach = 2.5,
	postPause = 1.5,
}
local NONE = table.freeze({})

-- Awareness radius for one Spark (studs). Species without one (awareness 0, or
-- a legend) use fallbackAwareness when they run a borrowed behaviour.
function Herd.awareness(c)
	local base = c.def.awareness
	if base == nil or base <= 0 then base = Herd.K.fallbackAwareness end
	if c.starter or not c.wary then return base end
	return base * Herd.K.awareScale * (1 + Herd.K.awarePerRarity * (c.wary - 1))
end
-- Deterministic per-Spark pseudo-random in [0, 1) (no shared RNG state).
local function jitter(c, n)
	local v = math.sin((c.seed or 0) * 12.9898 + n * 78.233) * 43758.5453
	return v - math.floor(v)
end
Herd.jitter = jitter
-- Design speed (studs/s) for one key, or a default when the species has none.
local function speedOf(c, key, default)
	local speed = c.def and c.def.speed
	return (speed and speed[key]) or default
end
Herd.speedOf = speedOf
-- Species that huddle when encircled (hoppers and perchers keep their own counterplay).
-- A Crownlet court bunches the same way (the whole court is the target).
Herd.HUDDLERS = {clump = true, flock = true, feeder = true, leader = true}
-- Behaviours that ignore Herd.encircle entirely (their own ribbon counterplay).
Herd.NO_ENCIRCLE = {anchor = true, lapper = true, cutter = true, burrower = true, floater = true, blinker = true,
	charger = true}
-- Spawn-time kit each Canyon/Aurora behaviour needs; without it the species runs
-- the FALLBACK behaviour. "runner" is the route stampede behaviour (c.route) or,
-- with a lap kit, the Zip Tail "lapper"; a runner with neither hops.
Herd.KIT = {burrower = "mounds", leader = "court", blinker = "spire", charger = "posts"}
Herd.FALLBACK = {runner = "hopper", burrower = "clump", leader = "clump", blinker = "clump", charger = "clump"}
local function hasKit(c, field)
	local value = c.kit and c.kit[field]
	if type(value) ~= "table" then return false end
	if field == "mounds" or field == "posts" then return #value > 0 end
	return true
end
function Herd.behaviorOf(c)
	local key = c.behavior or (c.def and c.def.behavior) or "clump"
	if key == "runner" then
		if c.route then return "runner" end
		local lap = c.kit and c.kit.lap
		if type(lap) == "table" and (lap.length or 0) > 0 and lap.points and #lap.points >= 2 then return "lapper" end
		return Herd.FALLBACK.runner
	end
	if key == "flock" and not c.flock then return "clump" end
	if key == "percher" and not c.perches then return "hopper" end
	local need = Herd.KIT[key]
	if need and not hasKit(c, need) then return Herd.FALLBACK[key] end
	return key
end

local function len(x, z) return math.sqrt(x * x + z * z) end
local function norm(x, z)
	local m = len(x, z)
	if m < 1e-6 then return 0, 0 end
	return x / m, z / m
end

-- Nearest player (players = {{x, z, id}}); -> player, distance.
function Herd.nearest(c, players)
	local best, bestD = nil, math.huge
	for _, p in ipairs(players) do
		local d = len(p.x - c.x, p.z - c.z)
		if d < bestD then best, bestD = p, d end
	end
	return best, bestD
end

-- Steering away from blockers ({x, z, r, id?} circles), water/boundary handled by
-- ctx. A Spark whose habitat stands ON a solid (home.on = its feature id, the
-- Canyon butte top) treats that one the other way round: it stays on top.
local function avoid(c, ctx)
	local ax, az = 0, 0
	local on = c.home and c.home.on
	for _, b in ipairs(ctx.blockers or {}) do
		local dx, dz = c.x - b.x, c.z - b.z
		local d = len(dx, dz)
		if on ~= nil and b.id == on then
			local edge = b.r - Herd.K.margin - 3
			if d > edge and d > 1e-4 then
				local w = math.min(1, (d - edge) / 3)
				ax -= dx / d * w * 2; az -= dz / d * w * 2
			end
			continue
		end
		local reach = b.r + Herd.K.margin + 2
		if d < reach and d > 1e-4 then
			local w = (reach - d) / reach
			ax += dx / d * w * 2; az += dz / d * w * 2
		end
	end
	if ctx.boundary then
		local bx, bz, depth = ctx.boundary(c.x, c.z)
		if depth < Herd.K.margin + 3 then
			local w = (Herd.K.margin + 3 - depth) / (Herd.K.margin + 3)
			ax += bx * w * 3; az += bz * w * 3
		end
	end
	return ax, az
end

-- Hard constraint after a move: never inside a blocker or outside the bounds
-- (nor off the edge of the solid its habitat stands on).
local function constrain(c, ctx)
	local on = c.home and c.home.on
	for _, b in ipairs(ctx.blockers or {}) do
		local dx, dz = c.x - b.x, c.z - b.z
		local d = len(dx, dz)
		if on ~= nil and b.id == on then
			local max = math.max(0, b.r - Herd.K.margin)
			if d > max and d > 1e-4 then c.x, c.z = b.x + dx / d * max, b.z + dz / d * max end
			continue
		end
		local min = b.r + Herd.K.margin
		if d < min then
			if d < 1e-4 then dx, dz, d = 1, 0, 1 end
			c.x, c.z = b.x + dx / d * min, b.z + dz / d * min
		end
	end
	if ctx.clampInside then c.x, c.z = ctx.clampInside(c.x, c.z, Herd.K.margin) end
end

local function moveToward(c, dx, dz, speed, dt, ctx, turnRate)
	local ax, az = avoid(c, ctx)
	local nx, nz = norm(dx + ax, dz + az)
	if nx == 0 and nz == 0 then return end
	local want = math.atan2(nz, nx)
	if turnRate then
		local delta = (want - c.heading + math.pi) % (2 * math.pi) - math.pi
		local maxTurn = turnRate * dt
		c.heading += math.clamp(delta, -maxTurn, maxTurn)
		nx, nz = math.cos(c.heading), math.sin(c.heading)
	else
		c.heading = want
	end
	c.x += nx * speed * dt; c.z += nz * speed * dt
	c.speed = speed
	constrain(c, ctx)
end

local function setState(c, state, now)
	if c.state ~= state then c.state = state; c.stateAt = now end
	c.catchable = not Herd.UNCATCHABLE[state]
end
Herd.setState = setState

-- Graze: amble around the habitat at idle speed, drifting back if outside it.
local function graze(c, ctx, dt, now)
	local idle = speedOf(c, "idle", 3) * ctx.speedScale
	local hx, hz = c.home.x - c.x, c.home.z - c.z
	local fromHome = len(hx, hz)
	local wobble = math.sin((now + c.seed) * 0.55) * 0.9
	c.heading += wobble * dt
	local dx, dz = math.cos(c.heading), math.sin(c.heading)
	if fromHome > c.home.r then dx, dz = hx, hz end
	-- Nervous: a wild Spark edges away from a player who is close but not yet
	-- inside its awareness, so nothing just sits still waiting to be caught.
	if c.wary and not c.starter and ctx.players then
		local player, d = Herd.nearest(c, ctx.players)
		local aware = Herd.awareness(c)
		if player and d < aware * Herd.K.nervousRange then
			local ax, az = norm(c.x - player.x, c.z - player.z)
			moveToward(c, ax + dx * 0.3, az + dz * 0.3, idle * (1 + Herd.K.nervousSpeed), dt, ctx, 4)
			return
		end
	end
	moveToward(c, dx, dz, idle * (0.6 + 0.4 * math.abs(math.sin((now + c.seed) * 0.8))), dt, ctx, 2.5)
end

local function podCentroid(c, ctx)
	local members = ctx.pods and ctx.pods[c.podId]
	if not members then return c.x, c.z end
	local sx, sz, n = 0, 0, 0
	for _, m in ipairs(members) do
		if m ~= c and not m.gone then sx += m.x; sz += m.z; n += 1 end
	end
	if n == 0 then return c.x, c.z end
	return sx / n, sz / n
end

-- Flee: away from the nearest player x 1.0 + toward the pod x podPull + avoidance.
local function flee(c, ctx, dt, player, speed)
	-- Hype release: Epic+ Sparks flee a little faster (c.rarityFlee from Traits,
	-- <= +12 %). Kept small on purpose: a +25 % bonus made some rare Sparks
	-- uncatchable for a whole round in the soak bot (wariness, not a wall).
	speed *= 1 + math.clamp(c.rarityFlee or 0, 0, 0.12)
	local ax, az = norm(c.x - player.x, c.z - player.z)
	local px, pz = podCentroid(c, ctx)
	local tx, tz = norm(px - c.x, pz - c.z)
	-- Darting (Rare+): every ~1-1.6 s (seeded, unpredictable) a sharp sideways
	-- burst of 60-110 degrees off the escape line, faster at higher rarity.
	local now = ctx.now or 0
	if (c.wary or 0) >= Herd.K.dartFrom and not c.starter then
		c.darts = c.darts or 0
		if not c.nextDart then c.nextDart = now + 0.4 + jitter(c, 0) * 0.6 end
		if now >= c.nextDart then
			c.darts += 1
			local side = if jitter(c, c.darts) < 0.5 then -1 else 1
			local angle = math.rad(60 + 50 * jitter(c, c.darts + 50)) * side
			local ca, sa = math.cos(angle), math.sin(angle)
			c.dartX, c.dartZ = ax * ca - az * sa, ax * sa + az * ca
			c.dartUntil = now + Herd.K.dartSeconds
			local every = math.max(0.7, Herd.K.dartEvery - Herd.K.dartEveryPerRarity * (c.wary - Herd.K.dartFrom))
			c.nextDart = now + every * (0.6 + 0.8 * jitter(c, c.darts + 100))
		end
		if c.dartUntil and now < c.dartUntil then
			moveToward(c, c.dartX, c.dartZ, speed * Herd.K.dartBoost, dt, ctx, 14)
			return
		end
	end
	moveToward(c, ax + tx * Herd.K.podPull, az + tz * Herd.K.podPull, speed, dt, ctx, 6)
end

-- 2D point-to-segment distance.
local function segPointDist(px, pz, ax, az, bx, bz)
	local dx, dz = bx - ax, bz - az
	local l2 = dx * dx + dz * dz
	local u = if l2 < 1e-12 then 0 else math.clamp(((px - ax) * dx + (pz - az) * dz) / l2, 0, 1)
	return len(px - (ax + dx * u), pz - (az + dz * u))
end
local function orient(px, pz, qx, qz, rx, rz) return (qx - px) * (rz - pz) - (qz - pz) * (rx - px) end
-- 2D segment-to-segment distance (0 when they cross).
local function segSegDist(ax, az, bx, bz, cx, cz, dx, dz)
	local o1, o2 = orient(ax, az, bx, bz, cx, cz), orient(ax, az, bx, bz, dx, dz)
	local o3, o4 = orient(cx, cz, dx, dz, ax, az), orient(cx, cz, dx, dz, bx, bz)
	if ((o1 > 0 and o2 < 0) or (o1 < 0 and o2 > 0)) and ((o3 > 0 and o4 < 0) or (o3 < 0 and o4 > 0)) then return 0 end
	return math.min(segPointDist(ax, az, cx, cz, dx, dz), segPointDist(bx, bz, cx, cz, dx, dz),
		segPointDist(cx, cz, ax, az, bx, bz), segPointDist(dx, dz, ax, az, bx, bz))
end
Herd.segSegDist = segSegDist

---------------------------------------------------------------- lap (Zip Tail)
-- Closed lap {points = {{x, z}}, cum = {0, ...}, length}: position and unit
-- tangent at distance s (wrapped into [0, length)).
local function lapAt(lap, s)
	local length = lap.length
	s %= length
	local pts, cum = lap.points, lap.cum
	local n = #pts
	for i = 1, n do
		if s <= cum[i + 1] or i == n then
			local a, b = pts[i], pts[i % n + 1]
			local l = cum[i + 1] - cum[i]
			local u = if l > 1e-9 then math.clamp((s - cum[i]) / l, 0, 1) else 0
			local tx, tz = norm(b[1] - a[1], b[2] - a[2])
			if tx == 0 and tz == 0 then tx = 1 end
			return a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u, tx, tz
		end
	end
	return pts[1][1], pts[1][2], 1, 0
end
Herd.lapAt = lapAt
-- Distance along the lap of the point nearest (x, z).
local function lapNearestS(lap, x, z)
	local pts, cum = lap.points, lap.cum
	local n = #pts
	local bestD, bestS = math.huge, 0
	for i = 1, n do
		local a, b = pts[i], pts[i % n + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local l2 = dx * dx + dz * dz
		local u = if l2 > 1e-12 then math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / l2, 0, 1) else 0
		local d = len(x - (a[1] + dx * u), z - (a[2] + dz * u))
		if d < bestD then bestD, bestS = d, cum[i] + (cum[i + 1] - cum[i]) * u end
	end
	return bestS % lap.length
end
-- Next rest stone in the travel direction -> stop, distance along the lap.
local function lapNextStop(lap, s, dir)
	local best, bestD = nil, math.huge
	for _, stop in ipairs(lap.stops or NONE) do
		local d = ((stop.s - s) * dir) % lap.length
		if d < 1e-3 then d += lap.length end
		if d < bestD then best, bestD = stop, d end
	end
	return best, bestD
end
local function lapTravel(c)
	local _, _, tx, tz = lapAt(c.kit.lap, c.lapS or 0)
	local dir = c.lapDir or 1
	return tx * dir, tz * dir
end
local function lapReverse(c, now)
	c.lapDir = -(c.lapDir or 1)
	c.lapPhase = "skid"
	c.lapUntil = now + Herd.K.skidSeconds
	c.lapStop = nil
end

---------------------------------------------------------------- boop
-- Sunshell slide: dist studs along the dash direction (dx, dz); without it the
-- next step uses the nearest dashing player's direction, else the shove (sx, sz).
local function startSlide(c, now, dist, dx, dz, sx, sz)
	c.slideLeft = dist
	c.slideAt = now
	c.slideX, c.slideZ = norm(dx or 0, dz or 0)
	c.slidePending = nil
	if c.slideX == 0 and c.slideZ == 0 then
		c.slideX, c.slideZ = norm(sx or 0, sz or 0)
		c.slidePending = true
	end
	if c.slideX == 0 and c.slideZ == 0 then c.slideX, c.slideZ = math.cos(c.heading or 0), math.sin(c.heading or 0) end
end
-- States that shrug off a dash boop (underground, airborne, mid-blink, charging,
-- rearing, winded).
local BOOP_IMMUNE = {burrowed = true, floating = true, blinking = true, rampage = true, rear = true, winded = true}

-- Boop (dash shove): 6 studs sideways over 0.25 s, then alert 0.8 s. (sx, sz) is
-- the unit shove direction; (dx, dz), optional, the booping dash's direction.
-- Canyon/Aurora exceptions: a tucked Sunshell slides 14 studs along the dash;
-- a Zip Tail reverses when booped from the front and otherwise ignores it; a
-- Ribbubble puffs and floats instead; Dune Fin and Starwhirl ignore boops.
function Herd.boop(c, now, sx, sz, dx, dz)
	if BOOP_IMMUNE[c.state] then return end
	local key = Herd.behaviorOf(c)
	if key == "anchor" then
		if c.state == "tucked" or c.state == "sliding" then
			startSlide(c, now, Herd.K.slideDistance, dx, dz, sx, sz)
			return
		end
	elseif key == "lapper" then
		if not c.lapS or c.lapPhase == "skid" then return end
		if dx and dz and (dx ~= 0 or dz ~= 0) then
			local ux, uz = norm(dx, dz)
			local fx, fz = lapTravel(c)
			if ux * fx + uz * fz <= Herd.K.frontalDot then lapReverse(c, now) end
		else
			c.lapBoopAt = now -- decided next step: reversed when the booper is ahead
		end
		return
	elseif key == "burrower" or key == "blinker" then
		return
	elseif key == "floater" then
		if c.floatPhase or now < (c.floatGraceUntil or -math.huge) then return end
		local ux, uz = norm(sx or 0, sz or 0)
		c.boopStartleAt = now
		c.boopStartleX, c.boopStartleZ = c.x - ux * 3, c.z - uz * 3
		return
	end
	c.boopUntil = now + Herd.K.boopSeconds
	c.boopX, c.boopZ = sx, sz
	c.boopLeft = Herd.K.boopShove
	c.alertUntil = now + Herd.K.boopSeconds + Herd.K.boopAlert
	if c.flock then c.flock.scatterUntil = now + Herd.K.scatterSeconds end
end

local function applyBoop(c, ctx, dt, now)
	if c.boopLeft and c.boopLeft > 0 then
		-- Exactly boopShove studs over boopSeconds, whatever the step size.
		local move = math.min(c.boopLeft, Herd.K.boopShove / Herd.K.boopSeconds * dt)
		c.boopLeft -= move
		c.x += c.boopX * move; c.z += c.boopZ * move
		constrain(c, ctx)
		return true
	end
	return false
end

-- Bowling: everything ahead of the sliding shell that it touched this step (swept
-- from x0, z0) is carried along to just past where the shell will stop; a touched
-- shell slides on itself (billiards). Runners, burrowers and blinkers are never
-- bowled; something already being pushed is not hit again.
local BOWL_SKIP = {lapper = true, burrower = true, blinker = true, runner = true}
local function bowl(c, ctx, now, x0, z0)
	local herd = ctx.herd
	if type(herd) ~= "table" then return end
	local K = Herd.K
	for _, o in pairs(herd) do -- an array or an id-keyed table; other arenas and private Sparks are skipped
		if type(o) == "table" and o ~= c and not o.gone and not o.claimed and type(o.x) == "number" and type(o.z) == "number"
			and (o.biome == nil or c.biome == nil or o.biome == c.biome) and not o.starterOwner and not o.trialOwner
			and not o.legend and not o.firstSpark and not Herd.UNCATCHABLE[o.state] and o.state ~= "cinched"
			and not o.chargeSeq and (o.x - x0) * c.slideX + (o.z - z0) * c.slideZ > 0
			and segPointDist(o.x, o.z, x0, z0, c.x, c.z) <= K.bowlRadius then
			local key = Herd.behaviorOf(o)
			if key == "anchor" then
				if not o.slideLeft then
					startSlide(o, now, math.max(K.bowlMin, (c.slideLeft or 0) * K.chainSlide), c.slideX, c.slideZ)
					o.tuckSeenAt = now
					setState(o, "sliding", now)
				end
			elseif not BOWL_SKIP[key] and not (o.boopLeft and o.boopLeft > 0) then
				local push = math.max(K.bowlMin, (c.slideLeft or 0) + 1.5)
				o.boopX, o.boopZ = c.slideX, c.slideZ
				o.boopLeft = push
				o.boopUntil = now + push / (K.boopShove / K.boopSeconds)
				o.alertUntil = o.boopUntil + K.boopAlert
				o.bowledAt = now
			end
		end
	end
end

-- Straight move of up to dist studs along unit (ux, uz) in sub-steps of at most
-- 1.5 studs, so a fast mover (slide, charge) can never tunnel through a thin
-- blocker line. -> distance moved along the direction, blocked.
local function sweep(c, ctx, ux, uz, dist)
	local moved, left = 0, dist
	while left > 1e-6 do
		local step = math.min(left, 1.5)
		local x0, z0 = c.x, c.z
		c.x += ux * step; c.z += uz * step
		constrain(c, ctx)
		local got = (c.x - x0) * ux + (c.z - z0) * uz
		if got < step * 0.5 then return moved + math.max(0, got), true end
		moved += got
		left -= step
	end
	return moved, false
end

local function slideStep(c, ctx, dt, now)
	local K = Herd.K
	if c.slidePending then
		c.slidePending = nil
		local best, bestD = nil, K.slideFind
		for _, p in ipairs(ctx.players) do
			if p.dashing and type(p.dashX) == "number" and type(p.dashZ) == "number" then
				local d = len(p.x - c.x, p.z - c.z)
				if d <= bestD then best, bestD = p, d end
			end
		end
		if best then
			local ux, uz = norm(best.dashX, best.dashZ)
			if ux ~= 0 or uz ~= 0 then c.slideX, c.slideZ = ux, uz end
		end
	end
	local want = math.min(c.slideLeft, K.slideSpeed * dt)
	local x0, z0 = c.x, c.z
	local moved, blocked = sweep(c, ctx, c.slideX, c.slideZ, want)
	c.slideLeft -= want
	c.speed = moved / math.max(dt, 1e-3)
	c.heading = math.atan2(c.slideZ, c.slideX)
	bowl(c, ctx, now, x0, z0)
	if c.slideLeft <= 1e-6 or blocked then
		-- Done (or stopped against a wall): stays tucked, rocking gently.
		c.slideLeft, c.slidePending = nil, nil
		c.tuckSeenAt = now
		setState(c, "tucked", now)
	else
		setState(c, "sliding", now)
	end
end

---------------------------------------------------------------- charge (Antlume)
-- After a wrap (Herd.onWrap): rear 0.8 s (catchable, the charge line shows along
-- c.heading), rampage 40 studs straight at speed.charge (uncatchable, cuts the
-- ribbons it sweeps, stops early against a wall), then winded 3 s (catchable).
local function chargeStep(c, ctx, dt, now)
	local K = Herd.K
	if not c.chargeDirX or not c.chargeDirZ then
		c.chargeDirX, c.chargeDirZ = math.cos(c.heading or 0), math.sin(c.heading or 0)
	end
	if c.chargeSeq ~= "winded" and not c.chargeAt then c.chargeAt = now end
	if c.chargeSeq == "rear" then
		if c.chargeAim then
			c.chargeAim = nil
			local player = Herd.nearest(c, ctx.players)
			if player then
				local ax, az = norm(player.x - c.x, player.z - c.z)
				if ax ~= 0 or az ~= 0 then c.chargeDirX, c.chargeDirZ = ax, az end
			end
		end
		c.speed = 0
		c.heading = math.atan2(c.chargeDirZ, c.chargeDirX)
		if now - c.chargeAt < K.rearSeconds - 1e-9 then setState(c, "rear", now); return end
		c.chargeSeq, c.chargeAt, c.chargeLeft = "rampage", now, K.chargeDistance
	end
	if c.chargeSeq == "rampage" then
		local want = math.min(c.chargeLeft or 0, speedOf(c, "charge", K.chargeSpeed) * dt)
		c.sweepX, c.sweepZ = c.x, c.z
		local moved, blocked = sweep(c, ctx, c.chargeDirX, c.chargeDirZ, want)
		c.chargeLeft = (c.chargeLeft or 0) - want
		c.speed = moved / math.max(dt, 1e-3)
		setState(c, "rampage", now)
		if c.chargeLeft <= 1e-6 or blocked then c.chargeSeq, c.chargeAt = "winded", nil end
		return
	end
	-- winded: still and catchable; the clock starts at the first winded step
	c.chargeAt = c.chargeAt or now
	c.speed = 0
	if now - c.chargeAt >= K.windedSeconds - 1e-9 then
		c.chargeSeq, c.chargeAt, c.chargeLeft, c.chargeDirX, c.chargeDirZ = nil, nil, nil, nil, nil
		c.sweepX, c.sweepZ = nil, nil
		setState(c, "graze", now)
		return
	end
	setState(c, "winded", now)
end

---------------------------------------------------------------- species
local species = {}

-- Pip Pop: clump. Alert 0.3 s, then scoot away AND toward podmates.
species.clump = function(c, ctx, dt, now)
	local player, d = Herd.nearest(c, ctx.players)
	local aware = player ~= nil and d < Herd.awareness(c)
	if aware then c.lastThreat = now end
	if c.state == "graze" or c.state == nil then
		if aware then setState(c, "alert", now) else graze(c, ctx, dt, now) end
	elseif c.state == "alert" then
		if now - c.stateAt >= Herd.K.alertSeconds then setState(c, "flee", now) end
	elseif c.state == "flee" then
		if player and now - (c.lastThreat or 0) < Herd.K.calmSeconds then
			flee(c, ctx, dt, player, speedOf(c, "flee", Herd.K.fallbackFlee) * ctx.speedScale * (c.starter and 0.55 or 1))
		else
			setState(c, "graze", now)
		end
	end
	if c.starter then
		local hx, hz = c.x - c.home.x, c.z - c.home.z
		local d2 = len(hx, hz)
		if d2 > Herd.K.starterTether then c.x, c.z = c.home.x + hx / d2 * Herd.K.starterTether, c.home.z + hz / d2 * Herd.K.starterTether end
	end
end

-- Bunvolt: hopper. Under pressure it flees in bounds; every hopInterval it
-- crouches (0.5 s, catchable) then hops 12 studs directly away (0.7 s, uncatchable).
species.hopper = function(c, ctx, dt, now)
	local K = Herd.K
	local player, d = Herd.nearest(c, ctx.players)
	local aware = player ~= nil and d < Herd.awareness(c)
	if aware then c.lastThreat = now end
	local state = c.state or "graze"
	if state == "crouch" then
		c.speed = 0
		if now - c.stateAt >= K.crouchSeconds then
			local from = c.threat or player or {x = c.x + 1, z = c.z}
			local hx, hz = norm(c.x - from.x, c.z - from.z)
			if hx == 0 and hz == 0 then hx, hz = 1, 0 end
			c.hopFromX, c.hopFromZ, c.hopDX, c.hopDZ = c.x, c.z, hx, hz
			c.heading = math.atan2(hz, hx)
			setState(c, "airborne", now)
		end
	elseif state == "airborne" then
		local t = math.clamp((now - c.stateAt) / K.airSeconds, 0, 1)
		c.x, c.z = c.hopFromX + c.hopDX * K.hopDistance * t, c.hopFromZ + c.hopDZ * K.hopDistance * t
		c.height = 4 * K.hopArc * t * (1 - t)
		constrain(c, ctx)
		c.speed = K.hopDistance / K.airSeconds
		if t >= 1 then
			c.height = 0
			setState(c, if aware then "flee" else "graze", now)
		end
	elseif state == "flee" then
		if not player or now - (c.lastThreat or 0) >= K.calmSeconds then
			setState(c, "graze", now)
		else
			flee(c, ctx, dt, player, speedOf(c, "flee", K.fallbackFlee) * ctx.speedScale)
			if now >= (c.nextHop or 0) then
				-- Every hopInterval under pressure, measured crouch to crouch.
				c.threat = {x = player.x, z = player.z}
				c.nextHop = now + K.hopInterval
				setState(c, "crouch", now)
			end
		end
	else
		if aware then
			c.nextHop = math.max(c.nextHop or 0, now + 0.4)
			setState(c, "flee", now)
		else
			graze(c, ctx, dt, now)
		end
	end
end

-- Cubloom: flock. Four move as one block; turns follow the leader's heading after
-- a 0.4 s lean (all four lean first). A boop scatters the flock for 3 s.
species.flock = function(c, ctx, dt, now)
	local f = c.flock
	if not f then species.clump(c, ctx, dt, now); return end
	if f.steppedAt ~= now then
		f.steppedAt = now
		local alive = {}
		for _, m in ipairs(f.members) do if not m.gone then table.insert(alive, m) end end
		f.alive = alive
		if #alive > 0 then
			local cx, cz = 0, 0
			for _, m in ipairs(alive) do cx += m.x; cz += m.z end
			f.x, f.z = cx / #alive, cz / #alive
		end
		local probe = {x = f.x, z = f.z}
		local player, d = Herd.nearest(probe, ctx.players)
		local aware = player ~= nil and d < Herd.awareness(c)
		if aware then
			local want = math.atan2(f.z - player.z, f.x - player.x)
			local delta = math.abs((want - f.heading + math.pi) % (2 * math.pi) - math.pi)
			if delta > 0.6 and not f.turning then
				f.turning = true; f.turnAt = now; f.target = want
			elseif not f.turning then
				f.target = want
			end
			f.lastThreat = now
		end
		if f.turning and now - f.turnAt >= Herd.K.flockTurnDelay then
			f.turning = false; f.heading = f.target
		elseif not f.turning and f.target then
			f.heading = f.target
		end
		f.fleeing = f.lastThreat ~= nil and now - f.lastThreat < Herd.K.calmSeconds
		local speed = (if f.fleeing then speedOf(c, "flee", Herd.K.fallbackFlee) else speedOf(c, "idle", 3)) * ctx.speedScale
		if f.turning then speed *= 0.3 end
		if not f.fleeing then
			local hx, hz = f.home.x - f.x, f.home.z - f.z
			if len(hx, hz) > f.home.r then f.heading = math.atan2(hz, hx)
			else f.heading += math.sin((now + f.seed) * 0.4) * 0.5 * dt end
			f.target = nil
		end
		-- Move the block's centre with avoidance, then each member to its slot.
		local block = {x = f.x, z = f.z, heading = f.heading}
		moveToward(block, math.cos(f.heading), math.sin(f.heading), speed, dt, ctx, if f.turning then 0 else 3)
		f.heading = block.heading
		f.x, f.z, f.speed = block.x, block.z, speed
	end
	if f.scatterUntil and now < f.scatterUntil then
		-- Split: each member flees on its own for 3 s (usually a mistake).
		local player = Herd.nearest(c, ctx.players)
		if player then flee(c, ctx, dt, player, speedOf(c, "flee", Herd.K.fallbackFlee) * ctx.speedScale) end
		setState(c, "scatter", now)
		return
	end
	local slot = c.slot or 1
	local ox = ((slot - 1) % 2 - 0.5) * Herd.K.flockSpacing
	local oz = (math.floor((slot - 1) / 2) - 0.5) * Herd.K.flockSpacing
	local ch, sh = math.cos(f.heading), math.sin(f.heading)
	local tx = f.x + ox * sh + oz * ch
	local tz = f.z - ox * ch + oz * sh
	local k = math.min(1, dt * 6)
	c.x += (tx - c.x) * k; c.z += (tz - c.z) * k
	constrain(c, ctx)
	c.heading = if f.turning then f.target or f.heading else f.heading
	c.speed = f.speed or 0
	setState(c, if f.turning then "lean" elseif f.fleeing then "flee" else "graze", now)
end

-- Flutterwink: percher. Lands on a perch for 4 s (catchable); flies a lazy
-- figure-eight 9 studs up between perches for 5-7 s (uncatchable). A player
-- inside awareness while it is perched makes it take off after 0.6 s.
species.percher = function(c, ctx, dt, now)
	local K = Herd.K
	local perches = c.perches or ctx.perches or {}
	if #perches == 0 then species.clump(c, ctx, dt, now); return end
	c.perchIndex = c.perchIndex or 1
	local state = c.state or "perched"
	if state == "perched" or state == "graze" then
		if state ~= "perched" then setState(c, "perched", now) end
		local p = perches[c.perchIndex]
		c.x, c.z, c.height, c.speed = p.x, p.z, p.h or 6, 0
		local player, d = Herd.nearest(c, ctx.players)
		if player and d < Herd.awareness(c) and not c.takeoffAt then c.takeoffAt = now + K.takeoffDelay end
		if now - c.stateAt >= K.perchSeconds or (c.takeoffAt and now >= c.takeoffAt) then
			c.takeoffAt = nil
			c.fromX, c.fromZ, c.fromH = c.x, c.z, c.height
			c.perchIndex = c.perchIndex % #perches + 1
			c.flightSeconds = K.flightMin + (K.flightMax - K.flightMin) * ((c.seed * 7.31) % 1)
			c.seed += 1.7
			setState(c, "flying", now)
		end
	elseif state == "flying" then
		local p = perches[c.perchIndex]
		local t = math.clamp((now - c.stateAt) / c.flightSeconds, 0, 1)
		-- Lazy figure-eight around the straight line between perches.
		local lx, lz = c.fromX + (p.x - c.fromX) * t, c.fromZ + (p.z - c.fromZ) * t
		local dx, dz = norm(p.x - c.fromX, p.z - c.fromZ)
		local wide = math.sin(t * math.pi * 2) * 6 * math.sin(t * math.pi)
		local prevX, prevZ = c.x, c.z
		c.x, c.z = lx - dz * wide, lz + dx * wide
		local cruise = K.flightHeight
		c.height = if t < 0.15 then c.fromH + (cruise - c.fromH) * (t / 0.15)
			elseif t > 0.85 then (p.h or 6) + (cruise - (p.h or 6)) * ((1 - t) / 0.15) else cruise
		local mx, mz = c.x - prevX, c.z - prevZ
		if len(mx, mz) > 1e-4 then c.heading = math.atan2(mz, mx) end
		c.speed = len(mx, mz) / math.max(dt, 1e-3)
		c.glowPerch = if c.flightSeconds - (now - c.stateAt) <= K.perchGlowLead then c.perchIndex else nil
		if t >= 1 then c.glowPerch = nil; setState(c, "perched", now) end
	end
end

-- Event herds: feeding (ignore players outside feedIgnore until the scatter
-- time), then flee outward; stampede runners charge along a route.
species.feeder = function(c, ctx, dt, now)
	local player, d = Herd.nearest(c, ctx.players)
	if c.feedUntil and now < c.feedUntil and not (player and d < Herd.K.feedIgnore) then
		setState(c, "feeding", now)
		local hx, hz = c.home.x - c.x, c.home.z - c.z
		if len(hx, hz) > 1.5 then moveToward(c, hx, hz, 2, dt, ctx) else c.speed = 0 end
		return
	end
	c.feedUntil = nil
	-- Feeding is over: back to grazing, or a clump-based follow-up (Pip, Cubloom),
	-- which has no "feeding" branch, would stand frozen (pre-existing; found
	-- 2026-12-14 by the species pass).
	if c.state == "feeding" then setState(c, "graze", now) end
	c.behaviorAfter(c, ctx, dt, now)
end

species.runner = function(c, ctx, dt, now)
	local route = c.route
	local speed = c.routeSpeed
	c.routeT = (c.routeT or 0) + speed * dt
	local x, z, hx, hz, done = Herd.alongRoute(route, c.routeT - c.lag)
	if done then c.finished = true; return end
	-- Swerve up to 4 studs around a body in the path.
	local player, d = Herd.nearest({x = x, z = z}, ctx.players)
	local sx, sz = 0, 0
	if player and d < 4 then
		local ax, az = norm(x - player.x, z - player.z)
		sx, sz = ax * (4 - d), az * (4 - d)
	end
	c.x, c.z = x - hz * c.lane + sx, z + hx * c.lane + sz
	c.heading = math.atan2(hz, hx)
	c.speed = speed
	setState(c, if c.routeT - c.lag < 0 then "graze" else "charging", now)
end

---------------------------------------------------------------- Fizz Canyon
-- Sunshell: anchor. Ambles in pairs (clump at speed 5). Inside tuckRange it tucks
-- into its shell: still and catchable, untucking 1 s after you step away. A dash
-- boop on a tucked shell slides it (slideStep, run by Herd.step).
species.anchor = function(c, ctx, dt, now)
	local K = Herd.K
	local player, d = Herd.nearest(c, ctx.players)
	if player and d < K.tuckRange then
		c.tuckSeenAt = now
		c.lastThreat = now
		c.speed = 0
		setState(c, "tucked", now)
		return
	end
	if c.state == "tucked" then
		if player and d < K.tuckRange + 1 then c.tuckSeenAt = now end
		if now - (c.tuckSeenAt or c.stateAt or now) < K.untuckSeconds - 1e-9 then c.speed = 0; return end
		setState(c, "graze", now)
	end
	species.clump(c, ctx, dt, now)
end

-- Zip Tail: lapper (runner with a lap kit). Laps THE RUN at speed.run in its own
-- direction, ignoring players; rests restSeconds at each rest stone (the stone
-- glows from ~1 s out and while occupied). A frontal boop skids and reverses it.
species.lapper = function(c, ctx, dt, now)
	local K = Herd.K
	local kit = c.kit
	local lap = kit and kit.lap
	if not lap or (lap.length or 0) <= 0 then species.hopper(c, ctx, dt, now); return end
	local speed = speedOf(c, "run", K.lapSpeed)
	if c.lapS == nil then
		-- Snap onto the lap; a newly spawned runner rests at its stone first.
		c.lapS = lapNearestS(lap, c.x, c.z)
		c.lapDir = if (kit.dir or 1) < 0 then -1 else 1
		c.lapPhase = "run"
		local rest = if kit.rest ~= nil then kit.rest else K.restSeconds
		local near, nearD = nil, math.huge
		for _, stop in ipairs(lap.stops or NONE) do
			local dd = len(stop.x - c.x, stop.z - c.z)
			if dd < nearD then near, nearD = stop, dd end
		end
		if near and nearD <= K.restSnap and rest > 0 then
			c.lapS, c.lapPhase, c.lapStop, c.lapUntil = near.s, "rest", near, now + rest
		end
	end
	if c.lapBoopAt then
		c.lapBoopAt = nil
		local player = Herd.nearest(c, ctx.players)
		if player and c.lapPhase ~= "skid" then
			local fx, fz = lapTravel(c)
			local px, pz = norm(player.x - c.x, player.z - c.z)
			if px * fx + pz * fz >= -K.frontalDot then lapReverse(c, now) end
		end
	end
	if (c.lapPhase == "skid" or c.lapPhase == "rest") and now >= (c.lapUntil or 0) - 1e-9 then
		c.lapPhase, c.lapStop = "run", nil
	end
	local glow = nil
	if c.lapPhase == "run" then
		local stop, d = lapNextStop(lap, c.lapS, c.lapDir)
		local step = speed * dt
		if stop and step >= d then
			c.lapS, c.lapPhase, c.lapStop, c.lapUntil = stop.s, "rest", stop, now + K.restSeconds
		else
			c.lapS = (c.lapS + c.lapDir * step) % lap.length
			if stop and d - step <= speed * K.stoneGlowLead + 1e-9 then glow = stop.id end
		end
	end
	local x, z, tx, tz = lapAt(lap, c.lapS)
	c.x, c.z = x, z
	constrain(c, ctx)
	c.heading = math.atan2(tz * c.lapDir, tx * c.lapDir)
	if c.lapPhase == "run" then
		c.speed = speed
		setState(c, "lapping", now)
	elseif c.lapPhase == "rest" then
		glow = c.lapStop and c.lapStop.id
		c.speed = 0
		setState(c, if c.lapUntil - now <= K.setSeconds + 1e-9 then "set" else "resting", now)
	else
		c.speed = 0
		setState(c, "skid", now)
	end
	c.glowFeature = glow
end

-- Prism Prickle: cutter. Skitters in axis-aligned legs with a sharp 90-degree
-- turn after every leg (alert 0.3 s, flee legs 0.7 s, graze legs 1.3 s). Spines
-- out cut ribbons (Herd.cuts); after every third turn they retract for 2.0 s and
-- it rolls slowly ("retracted"): the TIGHT window.
local AXES = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}}
local function prickleLeg(c, mode)
	local K = Herd.K
	local base = if mode == "flee" then K.legFlee else K.legGraze
	return base * (0.85 + 0.3 * jitter(c, 250 + (c.turns or 0)))
end
species.cutter = function(c, ctx, dt, now)
	local K = Herd.K
	local player, d = Herd.nearest(c, ctx.players)
	local aware = player ~= nil and d < Herd.awareness(c)
	if aware then c.lastThreat = now end
	local mode = c.prickleMode or "graze"
	if mode == "graze" and aware then
		mode, c.prickleAt = "alert", now
	elseif mode == "alert" and now - (c.prickleAt or now) >= K.alertSeconds - 1e-9 then
		mode = "flee"
	elseif mode == "flee" and (not player or now - (c.lastThreat or 0) >= K.calmSeconds) then
		mode = "graze"
	end
	c.prickleMode = mode
	if not c.legX then
		local axis = AXES[1 + math.floor(jitter(c, 199) * 4) % 4]
		c.legX, c.legZ = axis[1], axis[2]
		c.turns = 0
		c.legAt = now
		c.legUntil = now + prickleLeg(c, mode)
	end
	local retracted = now < (c.retractUntil or -math.huge)
	if not retracted and mode ~= "alert" and now >= c.legUntil - 1e-9 then
		-- 90-degree turn toward the better side (escape + pod pull + walls, or home).
		local wx, wz
		if mode == "flee" and player then
			local ax, az = norm(c.x - player.x, c.z - player.z)
			local px, pz = podCentroid(c, ctx)
			local tx, tz = norm(px - c.x, pz - c.z)
			wx, wz = ax + tx * K.podPull, az + tz * K.podPull
		else
			local hx, hz = c.home.x - c.x, c.home.z - c.z
			if len(hx, hz) > (c.home.r or 6) * 0.8 then wx, wz = norm(hx, hz)
			else
				local side = if jitter(c, 200 + c.turns) < 0.5 then 1 else -1
				wx, wz = -c.legZ * side, c.legX * side
			end
		end
		local ox, oz = avoid(c, ctx)
		wx += ox; wz += oz
		local lx, lz = -c.legZ, c.legX -- left
		if lx * wx + lz * wz >= -lx * wx - lz * wz then c.legX, c.legZ = lx, lz else c.legX, c.legZ = -lx, -lz end
		c.turns += 1
		if c.turns % K.turnsPerRetract == 0 then
			c.retractUntil = now + K.retractSeconds
			retracted = true
		end
		c.legAt = now
		c.legUntil = now + prickleLeg(c, mode)
	end
	if retracted then c.legUntil = math.max(c.legUntil, c.retractUntil) end
	c.spinesOut = not retracted
	local speed
	if mode == "alert" then speed = 0
	elseif retracted then speed = speedOf(c, "idle", 3) * ctx.speedScale
	elseif mode == "flee" then speed = speedOf(c, "flee", K.fallbackFlee) * ctx.speedScale * (1 + math.clamp(c.rarityFlee or 0, 0, 0.12))
	else speed = speedOf(c, "idle", 3) * ctx.speedScale * 0.8 end
	if speed > 0 then
		local x0, z0 = c.x, c.z
		moveToward(c, c.legX, c.legZ, speed, dt, ctx)
		-- Pressed against a wall: end the leg (turn) once it has run legMin.
		if not retracted and len(c.x - x0, c.z - z0) < speed * dt * 0.3 then
			c.legUntil = math.min(c.legUntil, math.max(now, (c.legAt or now) + K.legMin))
		end
	else
		c.speed = 0
	end
	setState(c, if retracted then "retracted" elseif mode == "alert" then "alert" elseif mode == "flee" then "flee" else "graze", now)
end

-- Dune Fin: burrower. Swims burrowed (uncatchable, only the fin shows) for 5-6 s
-- on a looping path round the mound circle, to the next mound of its fixed
-- order (kit.order); the target mound glows 1.5 s before the breach. Basks 3.0 s
-- (catchable; the last 0.5 s it tips over to dive), then dives for the next leg.
local function finLeg(c, now)
	local K = Herd.K
	local kit = c.kit
	c.finLegs = (c.finLegs or 0) + 1
	local order = kit.order or NONE
	c.finIndex = ((c.finIndex or 0) % math.max(1, #order)) + 1
	local m = kit.mounds[order[c.finIndex] or 1] or kit.mounds[1]
	local cx, cz = kit.cx or m.x, kit.cz or m.z
	local spin = if (kit.spin or 1) < 0 then -1 else 1
	local r0, r1 = len(c.x - cx, c.z - cz), len(m.x - cx, m.z - cz)
	local a1 = math.atan2(m.z - cz, m.x - cx)
	local a0 = if r0 > 1 then math.atan2(c.z - cz, c.x - cx) else a1 - spin * math.pi / 2
	local T = K.swimMin + (K.swimMax - K.swimMin) * jitter(c, 300 + c.finLegs)
	local gap = ((a1 - a0) * spin) % (2 * math.pi)
	if gap < 0.3 then gap += 2 * math.pi end
	-- As many extra laps as fit under the burrowed speed (with room for the dip).
	local maxSweep = 0.9 * speedOf(c, "burrowed", K.finSpeed) * T / math.max(r0, r1, 1)
	local laps = math.max(0, math.floor((maxSweep - gap) / (2 * math.pi)))
	c.finA0, c.finSweep, c.finR0, c.finR1, c.finCX, c.finCZ = a0, spin * (gap + 2 * math.pi * laps), r0, r1, cx, cz
	c.finDip = math.min(K.finDip, 0.3 * math.min(r0, r1))
	c.finAt, c.finT, c.finTarget, c.finPhase = now, T, m, "swim"
end
species.burrower = function(c, ctx, dt, now)
	local K = Herd.K
	if not hasKit(c, "mounds") then species.clump(c, ctx, dt, now); return end
	if c.finPhase == nil then finLeg(c, now) end
	if c.finPhase == "swim" then
		local u = math.clamp((now - c.finAt) / c.finT, 0, 1)
		local a = c.finA0 + c.finSweep * u
		local r = math.max(0, c.finR0 + (c.finR1 - c.finR0) * u - c.finDip * math.sin(math.pi * u))
		local px, pz = c.x, c.z
		c.x, c.z = c.finCX + math.cos(a) * r, c.finCZ + math.sin(a) * r
		if u >= 1 then c.x, c.z = c.finTarget.x, c.finTarget.z end
		constrain(c, ctx)
		local mx, mz = c.x - px, c.z - pz
		if len(mx, mz) > 1e-4 then c.heading = math.atan2(mz, mx) end
		c.speed = len(mx, mz) / math.max(dt, 1e-3)
		c.height = 0
		if u >= 1 then
			c.finPhase, c.finAt, c.glowFeature = "bask", now, nil
			setState(c, "basking", now)
		else
			c.glowFeature = if c.finAt + c.finT - now <= K.moundGlowLead + 1e-9 then c.finTarget.id else nil
			setState(c, "burrowed", now)
		end
		return
	end
	local t = now - c.finAt
	c.speed, c.glowFeature = 0, nil
	if t >= K.baskSeconds - 1e-9 then
		c.height = 0
		finLeg(c, now)
		setState(c, "burrowed", now)
		return
	end
	c.height = if t < K.breachSeconds then 4 * K.breachHeight * (t / K.breachSeconds) * (1 - t / K.breachSeconds) else 0
	setState(c, if t >= K.baskSeconds - K.diveSeconds - 1e-9 then "diving" else "basking", now)
end

---------------------------------------------------------------- Aurora Arcade
-- Crownlet: leader. A court of three in single file: the leader runs the clump
-- behaviour (or bolts, after its followers were taken); followers copy its path
-- 0.5 s and 1.0 s behind, never closer than courtGap per place. With the leader
-- taken the followers stand confused (frozen, catchable) for 3 s, then the
-- front follower leads.
local function trailAt(trail, t)
	local n = #trail
	if n == 0 then return nil, nil end
	if t <= trail[1].t then return trail[1].x, trail[1].z end
	for i = n, 2, -1 do
		local a, b = trail[i - 1], trail[i]
		if t >= a.t then
			if t >= b.t then return b.x, b.z end
			local u = (t - a.t) / math.max(b.t - a.t, 1e-6)
			return a.x + (b.x - a.x) * u, a.z + (b.z - a.z) * u
		end
	end
	return trail[1].x, trail[1].z
end
local function alive(m) return m ~= nil and not m.gone and not m.claimed end
local function promote(court)
	court.leader = nil
	for _, m in ipairs(court.members or NONE) do
		if alive(m) then court.leader = m; break end
	end
	court.trail, court.frozenUntil, court.boltUntil = {}, nil, nil
	return court.leader
end
species.leader = function(c, ctx, dt, now)
	local K = Herd.K
	local court = c.kit and c.kit.court
	if not court then species.clump(c, ctx, dt, now); return end
	court.trail = court.trail or {}
	local leader = court.leader
	if not alive(leader) then
		if court.frozenUntil and now < court.frozenUntil - 1e-9 then
			c.speed = 0
			setState(c, "confused", now)
			return
		end
		leader = promote(court)
		if not leader then species.clump(c, ctx, dt, now); return end
		-- The new leader starts from a calm state (clump only runs graze/alert/flee).
		if leader.state ~= "alert" and leader.state ~= "flee" then setState(leader, "graze", now) end
	end
	if c == leader then
		if court.boltUntil and now < court.boltUntil - 1e-9 then
			-- Bolt: straight away from the nearest player at boltSpeed (no darts).
			local player = Herd.nearest(c, ctx.players)
			local ax, az = 0, 0
			if player then ax, az = norm(c.x - player.x, c.z - player.z) end
			if ax == 0 and az == 0 then ax, az = math.cos(c.heading or 0), math.sin(c.heading or 0) end
			moveToward(c, ax, az, K.boltSpeed, dt, ctx, 8)
			c.lastThreat = now
			setState(c, "flee", now)
		else
			court.boltUntil = nil
			species.clump(c, ctx, dt, now)
		end
		local trail = court.trail
		table.insert(trail, {t = now, x = c.x, z = c.z})
		while #trail > 2 and now - trail[2].t > K.courtTrail do table.remove(trail, 1) end
		return
	end
	local rank = 1
	for _, m in ipairs(court.members or NONE) do
		if m == c then break end
		if m ~= leader and alive(m) then rank += 1 end
	end
	local tx, tz = trailAt(court.trail, now - K.courtLag * rank)
	tx, tz = tx or c.x, tz or c.z
	local dx, dz = tx - c.x, tz - c.z
	local d = len(dx, dz)
	local moved = 0
	if d > 1e-3 then
		local step = math.min(d, K.courtCatchup * dt)
		local nx, nz = c.x + dx / d * step, c.z + dz / d * step
		local toLeader = len(leader.x - c.x, leader.z - c.z)
		local after = len(leader.x - nx, leader.z - nz)
		if after >= K.courtGap * rank or after >= toLeader then
			local x0, z0 = c.x, c.z
			c.x, c.z = nx, nz
			c.heading = math.atan2(dz, dx)
			constrain(c, ctx)
			moved = len(c.x - x0, c.z - z0)
		end
	end
	c.speed = moved / math.max(dt, 1e-3)
	local ls = leader.state
	setState(c, if ls == "flee" or ls == "alert" then ls else "graze", now)
end

-- Ribbubble: floater. Walking players are fled like a clump (speed 9). A player
-- within 14 studs who dashes or moves faster than 26 startles it: cheeks puff
-- 0.35 s (catchable), then it floats 10 studs up for 2.5 s (uncatchable),
-- drifting downwind (kit.wind, else away from the startler) at speed.drift. It
-- cannot be startled again for floatGrace after landing. c.landX/landZ = the
-- predicted landing spot (for a shadow disc).
local function startler(c, ctx)
	if c.boopStartleAt then
		c.boopStartleAt = nil
		return c.boopStartleX, c.boopStartleZ
	end
	-- The design's 14 studs (def.awareness, not the wariness-scaled flee radius).
	local aware = c.def and c.def.awareness
	if aware == nil or aware <= 0 then aware = Herd.K.fallbackAwareness end
	local best, bestD = nil, math.huge
	for _, p in ipairs(ctx.players) do
		if p.dashing or (tonumber(p.speed) or 0) > Herd.K.startleSpeed then
			local d = len(p.x - c.x, p.z - c.z)
			if d < aware and d < bestD then best, bestD = p, d end
		end
	end
	if best then return best.x, best.z end
	return nil, nil
end
species.floater = function(c, ctx, dt, now)
	local K = Herd.K
	if c.floatPhase == "puff" then
		c.speed = 0
		if now - c.floatAt < K.puffSeconds - 1e-9 then setState(c, "puff", now); return end
		c.floatPhase, c.floatAt = "float", now
		local wind = c.kit and c.kit.wind
		local dx, dz = 0, 0
		if wind and type(wind.x) == "number" and type(wind.z) == "number" then dx, dz = norm(wind.x, wind.z) end
		if dx == 0 and dz == 0 then dx, dz = norm(c.x - (c.startleX or c.x), c.z - (c.startleZ or c.z)) end
		if dx == 0 and dz == 0 then dx, dz = math.cos(c.heading or 0), math.sin(c.heading or 0) end
		c.driftX, c.driftZ = dx, dz
		local reach = speedOf(c, "drift", K.driftSpeed) * K.floatSeconds
		local lx, lz = c.x + dx * reach, c.z + dz * reach
		if ctx.clampInside then lx, lz = ctx.clampInside(lx, lz, K.margin) end
		c.landX, c.landZ = lx, lz
		setState(c, "floating", now)
		return
	elseif c.floatPhase == "float" then
		local t = now - c.floatAt
		if t >= K.floatSeconds - 1e-9 then
			c.height, c.speed, c.floatPhase = 0, 0, nil
			c.floatGraceUntil = now + K.floatGrace
			c.lastThreat = nil
			setState(c, "graze", now)
			return
		end
		local up = math.min(1, t / K.floatRise)
		local down = math.clamp((K.floatSeconds - t) / K.floatFall, 0, 1)
		c.height = K.floatHeight * math.min(up * up * (3 - 2 * up), down)
		moveToward(c, c.driftX, c.driftZ, speedOf(c, "drift", K.driftSpeed), dt, ctx)
		setState(c, "floating", now)
		return
	end
	if now >= (c.floatGraceUntil or -math.huge) then
		local sx, sz = startler(c, ctx)
		if sx then
			c.floatPhase, c.floatAt, c.startleX, c.startleZ = "puff", now, sx, sz
			c.speed = 0
			setState(c, "puff", now)
			return
		end
	else
		c.boopStartleAt = nil
	end
	species.clump(c, ctx, dt, now)
end

-- Starwhirl: blinker. Orbits its spire (kit.spire) at radius 10, speed.orbit.
-- When a live ribbon (ctx.ribbons) encloses > 70 % of the angle around it: 0.5 s
-- spin-up in place (catchable; c.heading and c.blinkX/Z point the blink line),
-- then a 9-stud blink toward the widest gap in the ribbon (uncatchable 0.2 s),
-- then it regroups to the orbit. Blink cooldown 4 s.
local function winding(path, x, z) -- = Loop.enclosedFraction (default when ctx has none)
	local total, prev = 0, nil
	for _, p in ipairs(path) do
		local dx, dz = p.x - x, p.z - z
		if dx * dx + dz * dz > 0.25 then
			local a = math.atan2(dz, dx)
			if prev then
				local d = a - prev
				if d > math.pi then d -= 2 * math.pi elseif d < -math.pi then d += 2 * math.pi end
				total += d
			end
			prev = a
		end
	end
	return math.abs(total) / (2 * math.pi)
end
local function enclosure(c, ctx)
	local ribbons = ctx.ribbons
	if not ribbons then return 0, nil end
	local fraction = ctx.enclosedFraction or winding
	local reach = Herd.awareness(c) + 20
	local best, bestPath = 0, nil
	for _, rib in ipairs(ribbons) do
		local path = rib.path
		if type(path) == "table" and #path >= 4 then
			local near = false
			for _, p in ipairs(path) do
				if math.abs(p.x - c.x) <= reach and math.abs(p.z - c.z) <= reach then near = true; break end
			end
			if near then
				local f = fraction(path, c.x, c.z)
				if f > best then best, bestPath = f, path end
			end
		end
	end
	return best, bestPath
end
-- Unit direction through the middle of the widest angular gap in the ribbon.
local function widestGap(c, path)
	local angles = {}
	local sx, sz = 0, 0
	for _, p in ipairs(path) do
		local dx, dz = p.x - c.x, p.z - c.z
		sx += dx; sz += dz
		if dx * dx + dz * dz > 0.25 then table.insert(angles, math.atan2(dz, dx)) end
	end
	if #angles < 2 then
		local ax, az = norm(-sx, -sz)
		if ax == 0 and az == 0 then return math.cos(c.heading or 0), math.sin(c.heading or 0) end
		return ax, az
	end
	table.sort(angles)
	local bestGap, bestMid = -1, 0
	for i = 1, #angles do
		local a = angles[i]
		local b = if i < #angles then angles[i + 1] else angles[1] + 2 * math.pi
		if b - a > bestGap then bestGap, bestMid = b - a, a + (b - a) / 2 end
	end
	return math.cos(bestMid), math.sin(bestMid)
end
species.blinker = function(c, ctx, dt, now)
	local K = Herd.K
	local spire = c.kit and c.kit.spire
	if type(spire) ~= "table" or type(spire.x) ~= "number" or type(spire.z) ~= "number" then
		species.clump(c, ctx, dt, now)
		return
	end
	local radius = spire.r or K.orbitRadius
	c.orbitDir = c.orbitDir or (if jitter(c, 400) < 0.5 then -1 else 1)
	if c.whirlPhase == "spinup" then
		c.speed = 0
		c.heading = math.atan2(c.blinkZ, c.blinkX)
		if now - c.whirlAt < K.spinupSeconds - 1e-9 then setState(c, "spinup", now); return end
		local probe = {x = c.x + c.blinkX * K.blinkDistance, z = c.z + c.blinkZ * K.blinkDistance}
		constrain(probe, ctx)
		c.blinkFromX, c.blinkFromZ, c.blinkToX, c.blinkToZ = c.x, c.z, probe.x, probe.z
		c.whirlPhase, c.whirlAt = "blink", now
		c.blinkReadyAt = now + K.blinkCooldown
		setState(c, "blinking", now)
		return
	elseif c.whirlPhase == "blink" then
		local t = math.clamp((now - c.whirlAt) / K.blinkSeconds, 0, 1)
		c.x = c.blinkFromX + (c.blinkToX - c.blinkFromX) * t
		c.z = c.blinkFromZ + (c.blinkToZ - c.blinkFromZ) * t
		constrain(c, ctx)
		c.speed = 0
		if t < 1 - 1e-9 then setState(c, "blinking", now); return end
		c.whirlPhase = "regroup"
		setState(c, "regroup", now)
		return
	end
	if now >= (c.blinkReadyAt or -math.huge) then
		local f, path = enclosure(c, ctx)
		if f > K.blinkCoverage and path then
			c.blinkX, c.blinkZ = widestGap(c, path)
			c.whirlPhase, c.whirlAt = "spinup", now
			c.heading = math.atan2(c.blinkZ, c.blinkX)
			c.speed = 0
			setState(c, "spinup", now)
			return
		end
	end
	local dx, dz = c.x - spire.x, c.z - spire.z
	local d = len(dx, dz)
	if math.abs(d - radius) > 1 then
		-- Regroup: glide back to the orbit ring (after a blink, a boop or a spawn).
		local ux, uz = norm(dx, dz)
		if ux == 0 and uz == 0 then ux, uz = 1, 0 end
		moveToward(c, spire.x + ux * radius - c.x, spire.z + uz * radius - c.z, K.regroupSpeed, dt, ctx)
		c.whirlPhase = "regroup"
		setState(c, "regroup", now)
		return
	end
	local speed = speedOf(c, "orbit", K.orbitSpeed)
	local a = math.atan2(dz, dx) + c.orbitDir * speed / radius * dt
	c.x, c.z = spire.x + math.cos(a) * radius, spire.z + math.sin(a) * radius
	constrain(c, ctx)
	c.heading = a + c.orbitDir * math.pi / 2
	c.speed = speed
	c.whirlPhase = "orbit"
	setState(c, "orbit", now)
end

-- Antlume: charger. Patrols between its posts (kit.posts) at idle speed,
-- pausing postPause at each; it ignores players until wrapped (Herd.onWrap ->
-- chargeStep). Needs Herd.wrapsFor(def) shared wraps.
species.charger = function(c, ctx, dt, now)
	local K = Herd.K
	if not hasKit(c, "posts") then species.clump(c, ctx, dt, now); return end
	local posts = c.kit.posts
	c.postIndex = c.postIndex or (1 + math.floor(jitter(c, 500) * #posts) % #posts)
	if c.postPauseUntil then
		c.speed = 0
		if now >= c.postPauseUntil - 1e-9 then
			c.postPauseUntil = nil
			c.postIndex = c.postIndex % #posts + 1
		end
		setState(c, "graze", now)
		return
	end
	local p = posts[c.postIndex]
	local dx, dz = p.x - c.x, p.z - c.z
	local d = len(dx, dz)
	if d < 1 then
		c.postPauseUntil = now + K.postPause
		c.speed = 0
	else
		moveToward(c, dx, dz, math.min(d / math.max(dt, 1e-3), speedOf(c, "idle", 5) * ctx.speedScale), dt, ctx, 3)
	end
	setState(c, "graze", now)
end

-- Route sampling: points {{x, z}, ...}, distance s -> x, z, unit direction, finished.
function Herd.routeLength(points)
	local total = 0
	for i = 1, #points - 1 do total += len(points[i + 1][1] - points[i][1], points[i + 1][2] - points[i][2]) end
	return total
end
function Herd.alongRoute(points, s)
	if s <= 0 then
		local dx, dz = norm(points[2][1] - points[1][1], points[2][2] - points[1][2])
		return points[1][1] + dx * s, points[1][2] + dz * s, dx, dz, false
	end
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local l = len(b[1] - a[1], b[2] - a[2])
		if s <= l then
			local dx, dz = norm(b[1] - a[1], b[2] - a[2])
			return a[1] + dx * s, a[2] + dz * s, dx, dz, false
		end
		s -= l
	end
	local a, b = points[#points - 1], points[#points]
	local dx, dz = norm(b[1] - a[1], b[2] - a[2])
	return b[1], b[2], dx, dz, true
end

-- One server step. ctx = {players = {{x, z, id, speed?, dashing?, dashX?, dashZ?}}, blockers,
--   boundary(x, z) -> nx, nz, depth, clampInside(x, z, margin), pods = {podId -> members},
--   speedScale, perches, ribbons? = {{userId, path = {{x, z, t}}}}, enclosedFraction?(path, x, z),
--   herd? = {live creature records in this arena}}.
function Herd.step(c, ctx, dt, now)
	if c.gone then return end
	ctx.now = now
	if ctx.players == nil then ctx.players = {} end
	if ctx.speedScale == nil then ctx.speedScale = 1 end
	if c.cinchedUntil and now < c.cinchedUntil then setState(c, "cinched", now); return end
	if c.dazedUntil and now < c.dazedUntil then setState(c, "dazed", now); c.speed = 0; return end
	if (c.behavior or (c.def and c.def.behavior)) == "charger" then
		-- Remember who is closest: an Antlume charges toward them after a wrap.
		local player = Herd.nearest(c, ctx.players)
		if player then c.threatX, c.threatZ = player.x, player.z end
	end
	if c.chargeSeq then chargeStep(c, ctx, dt, now); return end
	if c.slideLeft then slideStep(c, ctx, dt, now); return end
	if c.huddleUntil and now < c.huddleUntil and Herd.HUDDLERS[Herd.behaviorOf(c)] then
		-- Encircled: drift toward the ring's middle, never outward.
		local dx, dz = c.huddleX - c.x, c.huddleZ - c.z
		local d = len(dx, dz)
		if d > 1.5 then
			local step = math.min(d - 1.5, Herd.K.huddleSpeed * dt)
			c.x += dx / d * step; c.z += dz / d * step
			constrain(c, ctx)
		end
		c.speed = 0
		if c.flock then c.flock.x, c.flock.z = c.flock.x, c.flock.z end
		setState(c, "huddle", now)
		return
	end
	if applyBoop(c, ctx, dt, now) then
		if c.state ~= "airborne" and c.state ~= "flying" then setState(c, "alert", now) end
		return
	end
	if c.alertUntil and now < c.alertUntil and c.state ~= "airborne" and c.state ~= "flying" then
		setState(c, "alert", now); c.speed = 0; return
	end
	-- Show-off pose (Legendary+, scheduled by the server): the Spark stops and
	-- strikes its flourish. Still catchable, so spotting it is rewarded.
	if c.poseUntil and now < c.poseUntil then c.speed = 0; c.catchable = true; return end
	if c.state == "huddle" then setState(c, "graze", now) end -- released from a huddle
	local behavior = species[Herd.behaviorOf(c)] or species.clump
	behavior(c, ctx, dt, now)
	c.catchable = not Herd.UNCATCHABLE[c.state]
end

---------------------------------------------------------------- server hooks
-- Ribbons this creature cuts this step -> array of {userId, reason, x, z, t}
-- (the sample where the cut starts). A Prism Prickle with its spines out cuts any
-- ribbon sample or segment within spineReach; a rampaging Antlume cuts ribbon
-- segments within chargeCutReach of the path it swept this step. Cheap: most
-- creatures return at once, and each ribbon segment is box-culled first.
function Herd.cuts(c, ribbons, now)
	if c.gone or c.claimed or type(ribbons) ~= "table" or #ribbons == 0 then return NONE end
	local K = Herd.K
	local reach, ax, az, bx, bz, reason
	if c.state == "rampage" then
		reach, reason = K.chargeCutReach, "charge"
		ax, az, bx, bz = c.sweepX or c.x, c.sweepZ or c.z, c.x, c.z
	elseif c.spinesOut ~= nil and now >= (c.retractUntil or -math.huge) and c.state ~= "cinched"
		and c.state ~= "dazed" and c.state ~= "retracted" then
		reach, reason = K.spineReach, "spines"
		ax, az, bx, bz = c.x, c.z, c.x, c.z
	else
		return NONE
	end
	local minX, maxX = math.min(ax, bx) - reach, math.max(ax, bx) + reach
	local minZ, maxZ = math.min(az, bz) - reach, math.max(az, bz) + reach
	local out = nil
	for _, rib in ipairs(ribbons) do
		local path = rib.path
		if type(path) ~= "table" then continue end
		local n = #path
		for i = 1, n do
			local p = path[i]
			local q = path[i + 1] or p
			if not ((p.x < minX and q.x < minX) or (p.x > maxX and q.x > maxX)
				or (p.z < minZ and q.z < minZ) or (p.z > maxZ and q.z > maxZ))
				and segSegDist(ax, az, bx, bz, p.x, p.z, q.x, q.z) <= reach then
				out = out or {}
				table.insert(out, {userId = rib.userId, reason = reason, x = p.x, z = p.z, t = p.t})
				break
			end
		end
	end
	return out or NONE
end

-- Shared wraps a species needs before it is caught (Antlume 2; legends), or nil.
function Herd.wrapsFor(def)
	local wraps = def and def.wraps
	if type(wraps) == "number" and wraps > 1 then return wraps end
	return nil
end

-- A wrap landed on c without completing the catch. (x, z) = loop centroid. An
-- Antlume rears (0.8 s) and then charges toward the nearest player (from the
-- last step; else away from the loop, else ahead). Kit or not; a record whose
-- behaviour was overridden (golden hopper, feeder, stampede runner) does not
-- charge. -> true when it reacted.
function Herd.onWrap(c, now, x, z)
	if not c or c.gone or c.claimed then return false end
	if (c.behavior or (c.def and c.def.behavior)) ~= "charger" then return false end
	if c.chargeSeq == "rear" or c.chargeSeq == "rampage" then return false end
	local dx, dz = 0, 0
	if c.threatX and c.threatZ then dx, dz = norm(c.threatX - c.x, c.threatZ - c.z) end
	c.chargeAim = dx == 0 and dz == 0 -- aim at the nearest player next step instead
	if dx == 0 and dz == 0 and type(x) == "number" and type(z) == "number" then dx, dz = norm(c.x - x, c.z - z) end
	if dx == 0 and dz == 0 then dx, dz = math.cos(c.heading or 0), math.sin(c.heading or 0) end
	c.chargeDirX, c.chargeDirZ = dx, dz
	c.chargeSeq, c.chargeAt, c.chargeLeft = "rear", now, nil
	c.heading = math.atan2(dz, dx)
	c.speed = 0
	c.postPauseUntil = nil
	setState(c, "rear", now)
	return true
end

-- After creatures are claimed (each record in list has .gone/.claimed set; list
-- entries may be records or {creature = record}): Crownlet courts react. Leader
-- taken -> the remaining followers freeze 3 s; only followers taken -> the
-- leader bolts at 18 for 4 s. -> array of {kind = "freeze"|"bolt", creature}.
function Herd.onCaptured(list, _ctx, now)
	local reactions = {}
	if type(list) ~= "table" then return reactions end
	local courts, order = {}, {}
	for _, entry in ipairs(list) do
		local r = if type(entry) == "table" and type(entry.creature) == "table" then entry.creature else entry
		local court = type(r) == "table" and r.kit and r.kit.court
		if type(court) == "table" then
			local tally = courts[court]
			if not tally then tally = {leader = false, followers = 0}; courts[court] = tally; table.insert(order, court) end
			if r == court.leader then tally.leader = true else tally.followers += 1 end
		end
	end
	for _, court in ipairs(order) do
		local tally = courts[court]
		if tally.leader then
			court.frozenUntil = now + Herd.K.freezeSeconds
			court.boltUntil = nil
			for _, m in ipairs(court.members or NONE) do
				if alive(m) then
					m.speed = 0
					setState(m, "confused", now)
					table.insert(reactions, {kind = "freeze", creature = m})
				end
			end
		elseif tally.followers > 0 and alive(court.leader) then
			court.boltUntil = now + Herd.K.boltSeconds
			table.insert(reactions, {kind = "bolt", creature = court.leader})
		end
	end
	return reactions
end

-- Bounds helpers for a bounds ring {{x, z}, ...}: boundary(x, z) -> inward unit
-- normal and depth inside (negative outside); clampInside keeps a margin.
function Herd.boundsTools(bounds)
	local function nearest(x, z)
		local bestD, bx, bz = math.huge, x, z
		local n = #bounds
		for i = 1, n do
			local a, b = bounds[i], bounds[i % n + 1]
			local dx, dz = b[1] - a[1], b[2] - a[2]
			local l2 = dx * dx + dz * dz
			local u = if l2 == 0 then 0 else math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / l2, 0, 1)
			local px, pz = a[1] + dx * u, a[2] + dz * u
			local d = len(x - px, z - pz)
			if d < bestD then bestD, bx, bz = d, px, pz end
		end
		return bestD, bx, bz
	end
	local function inside(x, z)
		local result = false
		local n = #bounds
		for i = 1, n do
			local a, b = bounds[i], bounds[i % n + 1]
			if (a[2] > z) ~= (b[2] > z) and x < (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2]) + a[1] then result = not result end
		end
		return result
	end
	local cx, cz = 0, 0
	for _, p in ipairs(bounds) do cx += p[1] / #bounds; cz += p[2] / #bounds end
	local function boundary(x, z)
		local d, px, pz = nearest(x, z)
		local isIn = inside(x, z)
		local nx, nz
		if d < 1e-4 then nx, nz = norm(cx - x, cz - z)
		elseif isIn then nx, nz = norm(x - px, z - pz)
		else nx, nz = norm(px - x, pz - z) end
		return nx, nz, if isIn then d else -d
	end
	local function clampInside(x, z, margin)
		local nx, nz, depth = boundary(x, z)
		if depth >= margin then return x, z end
		return x + nx * (margin - depth), z + nz * (margin - depth)
	end
	return boundary, clampInside, inside
end

-- Encircling test for one creature against one player's live path (server
-- samples since the ribbon start): coverage >= huddleCoverage -> huddle toward
-- the path centroid for huddleGrace seconds. Returns true when it huddles.
-- Canyon/Aurora behaviours with their own ribbon counterplay (Herd.NO_ENCIRCLE)
-- are never flagged.
function Herd.encircle(c, path, now, enclosedFraction)
	if #path < 4 then return false end
	if Herd.NO_ENCIRCLE[Herd.behaviorOf(c)] then return false end
	if c.huddleRefuseUntil and now < c.huddleRefuseUntil then return false end
	local coverage = enclosedFraction(path, c.x, c.z)
	if coverage < Herd.K.huddleCoverage then c.huddleStart = nil; return false end
	-- Rare+ notice the ring: after a short hold they burst out of it once.
	local hold = Herd.K.huddleHold[c.wary or 0]
	if hold and not c.starter then
		c.huddleStart = c.huddleStart or now
		if now - c.huddleStart > hold then
			c.huddleStart = nil; c.huddleUntil = nil
			c.huddleRefuseUntil = now + Herd.K.huddleCooldown
			c.nextDart = now -- dart straight away
			c.lastThreat = now
			setState(c, "flee", now)
			return false
		end
	end
	local sx, sz = 0, 0
	for _, p in ipairs(path) do sx += p.x; sz += p.z end
	c.huddleX, c.huddleZ = sx / #path, sz / #path
	c.huddleUntil = now + Herd.K.huddleGrace
	return true
end

Herd.species = species
return Herd
