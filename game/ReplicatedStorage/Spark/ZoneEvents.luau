-- Zone events (2026-12-14): pure schedules and rules for each zone's signature
-- event, the shared Legends and the hourly First Spark contest. Main owns
-- spawning, rewards and messages; this module only decides when, where and who,
-- identically on every server, so it is tested offline (tests/SparkZoneEvents.spec).
--   Fizz Geysers  Fizz Canyon     design/fable/04 section 2, events.json fizz_geysers
--   Starfall      Aurora Arcade   design/fable/04 section 2, events.json starfall
--   Legends       every zone      design/fable/04 section 3, events.json legend
--   First Spark   every zone      design/fable/12 section 1, data/first_spark.json
local ZoneEvents = {}

local function finite(n) return type(n) == "number" and n == n and math.abs(n) < math.huge end

-- Deterministic order (Park-Miller LCG seeded from the cycle index): no math.random,
-- so every server and platform agrees. 16807 * 2^31 stays exact in a double.
local function lcg(seed)
	-- Spread small consecutive seeds (cycle indices) and discard the first draws,
	-- which Park-Miller keeps proportional to the seed (found by the spec: one
	-- geyser never erupted over 31 cycles).
	local state = ((math.floor(math.abs(if finite(seed) then seed else 0)) * 7919 + 104729) % 2147483646) + 1
	local function nextValue()
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end
	for _ = 1, 4 do nextValue() end
	return nextValue
end
local function shuffled(n, seed)
	local order = {}
	for i = 1, n do order[i] = i end
	local r = lcg(seed)
	for i = n, 2, -1 do
		local j = math.floor(r() * i) + 1
		order[i], order[j] = order[j], order[i]
	end
	return order
end
ZoneEvents.shuffled = shuffled

-- FIZZ GEYSERS: three of the Canyon's five geysers (chosen by cycle) erupt 4 s apart
-- from t = 30. Each bubbles for 3 s first (telegraph). An eruption launches every
-- Spark within 9 studs; they land together 10 studs toward the bowl's centre,
-- dazed for 3 s. A player standing on it is launched ~34 studs up (no damage).
ZoneEvents.Geysers = {toastAt = 26, start = 30, count = 3, gap = 4, warn = 3, radius = 9, land = 10,
	cluster = 5, daze = 3, launch = 34, playerRadius = 4}
-- geysers: {{id, x, z}, ...} arena-relative. -> {{id, x, z, warnAt, eruptAt}} in order.
function ZoneEvents.geyserPlan(cycle, geysers)
	local G = ZoneEvents.Geysers
	local list = {}
	if type(geysers) ~= "table" or #geysers == 0 then return list end
	local order = shuffled(#geysers, (if finite(cycle) then cycle else 0) * 7 + 3)
	for i = 1, math.min(G.count, #geysers) do
		local g = geysers[order[i]]
		local at = G.start + (i - 1) * G.gap
		table.insert(list, {id = g.id, x = g.x, z = g.z, warnAt = at - G.warn, eruptAt = at})
	end
	return list
end
-- Landing spot for launched Spark `slot` of `count`: the cluster centre lies `land`
-- studs from the geyser toward the arena centre.
function ZoneEvents.landing(gx, gz, slot, count)
	local G = ZoneEvents.Geysers
	local d = math.sqrt(gx * gx + gz * gz)
	local ux, uz = 0, 1
	if d > 1e-3 then ux, uz = -gx / d, -gz / d end
	local cx, cz = gx + ux * G.land, gz + uz * G.land
	if not finite(count) or count <= 1 then return cx, cz end
	local a = ((slot or 1) - 1) / count * math.pi * 2
	local r = G.cluster * 0.5
	return cx + math.cos(a) * r, cz + math.sin(a) * r
end

-- AURORA STARFALL: six stars land one every 2.5 s from t = 30 at the arena's
-- starfall anchors in a seeded order. Each shows a 2 s shrinking ring first; an
-- impact dazes Sparks within 8 studs for 3 s. Players are never hit.
ZoneEvents.Starfall = {toastAt = 27, start = 30, count = 6, gap = 2.5, warn = 2, radius = 8, daze = 3}
-- anchors: {{id, x, z}, ...}. -> {{id, x, z, warnAt, impactAt}} in order.
function ZoneEvents.starfallPlan(cycle, anchors)
	local S = ZoneEvents.Starfall
	local list = {}
	if type(anchors) ~= "table" or #anchors == 0 then return list end
	local order = shuffled(#anchors, (if finite(cycle) then cycle else 0) * 13 + 5)
	for i = 1, S.count do
		local a = anchors[order[(i - 1) % #anchors + 1]]
		local at = S.start + (i - 1) * S.gap
		table.insert(list, {id = a.id, x = a.x, z = a.z, warnAt = at - S.warn, impactAt = at})
	end
	return list
end

-- LEGENDS: on every 4th arena cycle (index % 4 == 3) the zone's Legend walks its
-- route for 40 s from t = 68 (announced at t = 58). Wraps are shared: every player
-- who lands one is rewarded when the last wrap lands. A player's first meeting is
-- guaranteed in their third-ever round (Main checks the profile).
ZoneEvents.Legend = {toastAt = 58, start = 68, window = 40, every = 4, slot = 3, shareFloor = 0.5}
function ZoneEvents.legendDue(cycle)
	local L = ZoneEvents.Legend
	return finite(cycle) and cycle >= 0 and math.floor(cycle) % L.every == L.slot
end
-- Rounds until the next scheduled Legend (0 = this cycle has one).
function ZoneEvents.legendIn(cycle)
	local L = ZoneEvents.Legend
	if not finite(cycle) or cycle < 0 then cycle = 0 end
	return (L.slot - math.floor(cycle) % L.every) % L.every
end
-- Rounds from this cycle to the next scheduled Legend (1-4), for the message when
-- one leaves. An off-schedule visit (a player's first meeting, the Studio F3 test)
-- does not move the regular slot, so the next Legend can be one round away
-- (found live 2026-12-15: a forced Borealynx said "4 rounds", one came next round).
function ZoneEvents.legendAfter(cycle)
	if not finite(cycle) or cycle < 0 then cycle = 0 end
	return ZoneEvents.legendIn(math.floor(cycle) + 1) + 1
end
-- Wraps a Legend needs: its design count with company, one fewer (min 2) for a
-- player alone in the zone, so every Legend is solo-completable.
function ZoneEvents.legendWraps(designWraps, playersInZone)
	local n = if finite(designWraps) then math.max(1, math.floor(designWraps)) else 3
	if finite(playersInZone) and playersInZone <= 1 then n = math.max(2, n - 1) end
	return math.min(n, 8)
end
-- Round score for a contributor: value x their share of the wraps, at least half.
function ZoneEvents.legendShare(value, mine, total)
	if not finite(value) or not finite(mine) or not finite(total) or total <= 0 or mine <= 0 then return 0 end
	return math.floor(value * math.max(ZoneEvents.Legend.shareFloor, math.min(1, mine / total)) + 0.5)
end

-- THE FIRST SPARK: once an hour per zone (UTC marks :00 Meadow, :20 Canyon, :40
-- Aurora, the same on every server) a white-gold Spark rests on five glints for
-- 2.6 s each (catchable) and streaks 2 s between them (not catchable). The first
-- valid loop at a rest lands a ring and sends it on at once; three rings catch it.
-- Claims within 0.15 s of the first compete and the smallest loop wins (ping never
-- decides). Whoever landed the most rings wears the crown; everyone else who landed
-- a ring, or lost a photo finish, gets the assist. One crown per zone per UTC day.
ZoneEvents.FirstSpark = {marks = {0, 20, 40}, earliest = 5, latest = 80, lateLimit = 50, rest = 2.6, streak = 2,
	rings = 3, photo = 0.15, arc = 14, beamLead = 60, glintLead = 10,
	ringScore = 40, winScore = 150, assistScore = 90,
	-- Hype-economy adaptation (H-34): a modest income gift on top of the design's
	-- score/crown/ember rewards (never a gameplay stat).
	winCashSeconds = 300, winCashMin = 1000, assistCashSeconds = 120, assistCashMin = 400}
ZoneEvents.DaySeconds = 86400
function ZoneEvents.utcDay(unix) return if finite(unix) then math.floor(unix / ZoneEvents.DaySeconds) else 0 end

-- The most recent mark at or before `unix` for zone 1..3 (nil for others).
function ZoneEvents.firstSparkMark(unix, zone)
	local minute = ZoneEvents.FirstSpark.marks[zone]
	if not finite(unix) or minute == nil then return nil end
	local mark = math.floor(unix / 3600) * 3600 + minute * 60
	if mark > unix then mark -= 3600 end
	return mark
end
-- The next mark at or after `unix`.
function ZoneEvents.firstSparkNext(unix, zone)
	local mark = ZoneEvents.firstSparkMark(unix, zone)
	if mark == nil then return nil end
	return if mark >= unix then mark else mark + 3600
end
-- May the course for `mark` start now? Only while the zone's round is between 5 s
-- and 80 s, and at most `lateLimit` s after the mark (a server that boots later, or
-- a round that never reaches the window in time, skips that hour: no hopping).
function ZoneEvents.firstSparkCanStart(mark, unix, roundT, playing)
	local F = ZoneEvents.FirstSpark
	if not finite(mark) or not finite(unix) or not finite(roundT) or not playing then return false end
	return unix >= mark and unix - mark <= F.lateLimit and roundT >= F.earliest and roundT <= F.latest
end

-- Course state: points = {{x, z, y?}, ...} (five glints, arena-relative).
-- phase "rest" (catchable at points[glint]) | "streak" (to glint + 1) | "leaving"
-- (rises away after the last rest) | "caught" (third ring landed) | "gone".
function ZoneEvents.newCourse(points, now)
	local F = ZoneEvents.FirstSpark
	return {points = points, glint = 1, phase = "rest", phaseAt = now, phaseEnds = now + F.rest, startedAt = now,
		rings = {}, photoLosers = {}, contenders = nil, photoEnds = nil, caught = false}
end
local function leaveRest(course, at)
	local F = ZoneEvents.FirstSpark
	if #course.rings >= F.rings then
		course.phase, course.caught = "caught", true
		course.phaseAt, course.phaseEnds = at, at
		return
	end
	course.phase = if course.glint >= #course.points then "leaving" else "streak"
	course.phaseAt, course.phaseEnds = at, at + F.streak
end
-- A valid loop around the resting Spark opens (or joins) the photo finish.
-- -> true when the claim competes for this rest's ring.
function ZoneEvents.claimRing(course, userId, area, now)
	if type(course) ~= "table" or course.phase ~= "rest" or not finite(area) or area <= 0 or not finite(now) then return false end
	if not course.contenders then
		course.contenders = {}
		course.photoEnds = now + ZoneEvents.FirstSpark.photo
	end
	if now > course.photoEnds then return false end
	for _, c in ipairs(course.contenders) do
		if c.userId == userId then
			c.area = math.min(c.area, area)
			return true
		end
	end
	table.insert(course.contenders, {userId = userId, area = area, at = now})
	return true
end
-- Close a due photo finish: the smallest loop takes the ring (ties: earliest, then
-- lowest userId); the others become photo-finish losers. -> the ring or nil.
function ZoneEvents.resolvePhoto(course, now)
	if type(course) ~= "table" or not course.contenders or now < course.photoEnds then return nil end
	local list = course.contenders
	course.contenders, course.photoEnds = nil, nil
	table.sort(list, function(a, b)
		if a.area ~= b.area then return a.area < b.area end
		if a.at ~= b.at then return a.at < b.at end
		return a.userId < b.userId
	end)
	local ring = {userId = list[1].userId, area = list[1].area, at = list[1].at, glint = course.glint}
	table.insert(course.rings, ring)
	for i = 2, #list do course.photoLosers[list[i].userId] = true end
	leaveRest(course, now)
	return ring
end
-- Advance by time. A pending photo finish holds the rest open until it resolves.
-- -> list of events {kind = "ring" | "rest" | "caught" | "escaped", ...} this step.
function ZoneEvents.stepCourse(course, now)
	local F = ZoneEvents.FirstSpark
	local events = {}
	if type(course) ~= "table" or not finite(now) then return events end
	local ring = ZoneEvents.resolvePhoto(course, now)
	if ring then table.insert(events, {kind = "ring", ring = ring}) end
	local guard = 0
	while course.phase ~= "gone" and course.phase ~= "caught" and not course.contenders and now >= course.phaseEnds and guard < 16 do
		guard += 1
		if course.phase == "rest" then
			leaveRest(course, course.phaseEnds)
		elseif course.phase == "streak" then
			course.glint += 1
			course.phase, course.phaseAt, course.phaseEnds = "rest", course.phaseEnds, course.phaseEnds + F.rest
			table.insert(events, {kind = "rest", glint = course.glint})
		elseif course.phase == "leaving" then
			course.phase = "gone"
			table.insert(events, {kind = "escaped", rings = #course.rings})
		end
	end
	if course.phase == "caught" then
		course.phase = "gone"
		table.insert(events, {kind = "caught", rings = #course.rings})
	end
	return events
end
-- Position at `now`: x, z, height above the glint ground, catchable.
function ZoneEvents.coursePosition(course, now)
	local F = ZoneEvents.FirstSpark
	local p = course.points[math.clamp(course.glint, 1, #course.points)]
	local py = p[3] or 0
	if course.phase == "rest" then return p[1], p[2], py, true end
	local k = math.clamp((now - course.phaseAt) / F.streak, 0, 1)
	if course.phase == "streak" then
		local q = course.points[math.min(course.glint + 1, #course.points)]
		local qy = q[3] or 0
		return p[1] + (q[1] - p[1]) * k, p[2] + (q[2] - p[2]) * k, py + (qy - py) * k + F.arc * 4 * k * (1 - k), false
	end
	return p[1], p[2], py + 40 * k, false
end
-- The crown: most rings; ties: smallest total ring area, then earliest final ring,
-- then lowest userId. A player who already holds today's crown for this zone
-- (crownedToday[userId]) is passed over and takes the assist instead.
-- -> winnerId or nil, assists = {[userId] = true}.
function ZoneEvents.crown(course, crownedToday)
	local tally = {}
	for _, r in ipairs(course.rings) do
		local t = tally[r.userId] or {userId = r.userId, count = 0, area = 0, last = -math.huge}
		t.count += 1; t.area += r.area; t.last = math.max(t.last, r.at)
		tally[r.userId] = t
	end
	local list = {}
	for _, t in pairs(tally) do table.insert(list, t) end
	table.sort(list, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		if a.area ~= b.area then return a.area < b.area end
		if a.last ~= b.last then return a.last < b.last end
		return a.userId < b.userId
	end)
	local winner
	for _, t in ipairs(list) do
		if not (type(crownedToday) == "table" and crownedToday[t.userId]) then winner = t.userId; break end
	end
	local assists = {}
	for _, t in ipairs(list) do if t.userId ~= winner then assists[t.userId] = true end end
	for userId in pairs(course.photoLosers) do if userId ~= winner then assists[userId] = true end end
	return winner, assists
end

-- A caught Legend joins every contributor's pen as a Legendary of its zone
-- (H-34): value x zone multiplier x 40, just above the zone's best native species.
ZoneEvents.LegendPenRarity = 5
ZoneEvents.LegendPen = {grandbloom = {value = 8, zone = 1}, thunderhoof = {value = 13, zone = 2},
	borealynx = {value = 17, zone = 3}}

-- Earned cosmetics (never sold): Legend trails at 3 tokens, First Spark trails.
ZoneEvents.LegendTokensForTrail = 3
ZoneEvents.LegendTrail = {grandbloom = "petalparade", thunderhoof = "thunderrun", borealynx = "borealveil"}
ZoneEvents.CrownTrail = {count = 3, trail = "firstlight"}
ZoneEvents.EmberTrail = {count = 4, trail = "emberlight"}

return ZoneEvents
