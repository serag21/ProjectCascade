--!nocheck
-- (v) Zone events through the real server (2026-12-14): the hourly First Spark
-- (two players: rings, crown, assist, Sparkbearer, daily stamp), a co-op Legend
-- (Studio F3; shared wraps, Pips, shared catch into both pens, tokens), Fizz
-- Geysers in Canyon (telegraph, erupt, launch) and the Aurora Starfall (six
-- stars 2.5 s apart), plus native Sparks in other zones' stampedes, and one player
-- ALONE catching the Thunderhoof and the Borealynx (Legends are solo-completable).
-- Fake engine, scripted bots; NOT rendering, physics or human timing.
local Harness = require("./Harness")
local check = Harness.check
-- 2026-12-05 00:59:30 UTC: the Meadow First Spark (UTC :00) is 30 s away, so it
-- starts at round t ~ 30 of the first cycle.
local T0 = 1796428800 + 3600 - 30
local h = Harness.boot({baseTime = T0}) -- Studio mode (TestKit F2/F3/F6 allowed)
local e = h.engine
local V3 = Harness.Vector3
local ZoneEvents = e.requireSource("ReplicatedStorage/Spark/ZoneEvents.luau")
local Arenas = e.requireSource("ReplicatedStorage/Spark/Design/Arenas.luau")
local GroundMap = e.requireSource("ReplicatedStorage/Spark/GroundMap.luau")
local Traits = e.requireSource("ReplicatedStorage/Spark/Traits.luau")
local F = ZoneEvents.FirstSpark

local function routeOf(def, id)
	for _, r in ipairs(def.routes) do if r.id == id then return r end end
	return nil
end
local function since(list, from)
	local out = {}
	for i, f in ipairs(list) do if i > (from or 0) then table.insert(out, f) end end
	return out
end
local function lastWith(list, key)
	for i = #list, 1, -1 do if type(list[i].extra) == "table" and list[i].extra[key] ~= nil then return list[i] end end
	return nil
end
local function waitFor(predicate, seconds, step)
	local deadline = e.now + seconds
	while e.now < deadline do
		if predicate() then return true end
		e.advance(step or 0.1)
	end
	return predicate()
end

local a = h:join(9201)
local b = h:join(9202)
e.advance(1)
h:assertClean("join")

---------------------------------------------------------------- the First Spark
local meadow = Arenas.meadow
local glints = routeOf(meadow, "first_spark_glints").points
local function glintWorld(i)
	local p = glints[i]
	return V3.new(p[1], 0, p[2])
end
-- Beam (lead <= 60 s) and glints (lead <= 10 s) arrive before the start.
check(waitFor(function() return lastWith(h:feedbackOf(a, "FirstSpark"), "beam") ~= nil end, 5), "First Spark beam telegraphed")
-- A waits beside glint 1, B beside glint 3.
h:walkTo(a, glintWorld(1) + V3.new(5, 3, 0), 8)
h:walkTo(b, glintWorld(3) + V3.new(5, 3, 0), 8)
check(waitFor(function() return lastWith(h:feedbackOf(a, "FirstSpark"), "glints") ~= nil end, 30), "glints shown 10 s ahead")
check(waitFor(function() return lastWith(h:feedbackOf(a, "FirstSpark"), "started") ~= nil end, 20), "the First Spark started")
local startedAt = e.now
local unixStart = e.os.time()
check(unixStart - (T0 + 30) >= 0 and unixStart - (T0 + 30) <= 2, "started at the UTC :00 mark (" .. (unixStart - T0) .. " s after boot)")
local z = nil
check(waitFor(function()
	z = h:state(a).zone
	return z ~= nil and z.firstSpark ~= nil and z.firstSpark.phase == "rest" and z.firstSpark.glint == 1
end, 1.5, 0.05), "State.zone carries the live course (late joiners)")
check(z and z.marks and z.marks[2] and z.marks[2] - e.os.time() > 0, "next Canyon mark listed")

-- Is the CURRENT course (since its "started" line) resting at glint i?
local function restAt(i)
	return function()
		local f = h:feedbackOf(a, "FirstSpark")
		for k = #f, 1, -1 do
			local extra = type(f[k].extra) == "table" and f[k].extra or {}
			local c = extra.course
			if c and c.glint == i and c.phase == "rest" then return true end
			if (c and c.glint ~= nil and c.glint > i) or extra.started then return false end
		end
		return false
	end
end
local function ringAt(player, i)
	local before = #h:feedbackOf(player, "FirstSpark")
	local loopsBefore = #h:loopResults(player)
	local poly = h:ringAround(player, glintWorld(i), 5)
	e.advance(0.4)
	for _, f in ipairs(since(h:feedbackOf(player, "FirstSpark"), before)) do
		if type(f.extra) == "table" and f.extra.ringMine then return true end
	end
	-- Diagnostics for a miss (printed only when a ring fails).
	print("MISS ringAt", player.UserId, i, "poly", poly ~= nil, "t", e.now)
	for _, r in ipairs(h:loopResults(player, loopsBefore)) do
		print("MISS loop", r.text, type(r.extra) == "table" and r.extra.ring, type(r.extra) == "table" and r.extra.reason)
	end
	for _, f in ipairs(since(h:feedbackOf(player, "FirstSpark"), before)) do
		local c = type(f.extra) == "table" and f.extra.course
		print("MISS course", f.text, c and c.phase, c and c.glint, c and c.rings)
	end
	local hints = h:feedbackOf(player, "Hint")
	for k = math.max(1, #hints - 2), #hints do print("MISS hint", hints[k].text) end
	return false
end
check(ringAt(a, 1), "A rings the First Spark at glint 1")
h:walkTo(a, glintWorld(2) + V3.new(5, 3, 0), 4)
check(waitFor(restAt(2), 6, 0.05), "it streaks to glint 2 and rests")
check(ringAt(a, 2), "A rings it again at glint 2")
check(waitFor(restAt(3), 6, 0.05), "it rests at glint 3")
check(ringAt(b, 3), "B lands the third ring")
e.advance(0.6)
local crowned = lastWith(h:feedbackOf(a, "FirstSpark"), "crowned")
check(crowned ~= nil, "A (2 rings) wins the crown")
local ember = lastWith(h:feedbackOf(b, "FirstSpark"), "ember")
check(ember ~= nil, "B (1 ring) earns the Ember assist")
local pa, pb = h:state(a).profile, h:state(b).profile
check(pa.events.crowns.meadow == 1 and pa.events.crownDays.meadow == ZoneEvents.utcDay(unixStart), "A's crown and day stamp saved")
check(pb.events.embers == 1 and (pb.events.crowns.meadow or 0) == 0, "B's ember saved")
check(a:GetAttribute("SparkBearer") == true and b:GetAttribute("SparkBearer") ~= true, "A wears the Sparkbearer aura")
check((crowned.extra.cash or 0) >= F.winCashMin and (ember.extra.cash or 0) >= F.assistCashMin, "cash gifts (" ..
	tostring(crowned.extra.cash) .. " / " .. tostring(ember.extra.cash) .. ")")
local announce = lastWith(h:feedbackOf(b, "Announce"), "firstSpark")
check(announce ~= nil, "everyone hears who caught the First Spark")
e.advance(1.5)
check(h:state(a).zone == nil or h:state(a).zone.firstSpark == nil, "course cleared after the catch")
print(string.format("INFO first-spark: started %.1fs after boot; caught %.1fs after start", startedAt, e.now - startedAt))
h:assertClean("first spark")

-- The daily cap: a second course today (Studio F2). A rings twice again, B once,
-- but A already holds today's Meadow crown, so B is crowned and A takes the assist.
-- (A landed ring makes the Spark leave its glint at once: bots wait in place.)
h:walkTo(a, glintWorld(1) + V3.new(5, 3, 0), 8)
h:walkTo(b, glintWorld(3) + V3.new(5, 3, 0), 8)
e.advance(1)
local startsBefore = 0
for _, f in ipairs(h:feedbackOf(a, "FirstSpark")) do if type(f.extra) == "table" and f.extra.started then startsBefore += 1 end end
h:send(a, "TestKit", {op = "firstSpark"})
check(waitFor(function()
	local n = 0
	for _, f in ipairs(h:feedbackOf(a, "FirstSpark")) do if type(f.extra) == "table" and f.extra.started then n += 1 end end
	return n > startsBefore
end, 2, 0.05), "Studio F2 starts a course now")
check(ringAt(a, 1), "A rings the second course at glint 1")
h:walkTo(a, glintWorld(2) + V3.new(5, 3, 0), 4)
check(waitFor(restAt(2), 6, 0.05), "second course rests at glint 2")
check(ringAt(a, 2), "A rings glint 2")
check(waitFor(restAt(3), 6, 0.05), "second course rests at glint 3")
check(ringAt(b, 3), "B lands the third ring")
e.advance(0.6)
pa, pb = h:state(a).profile, h:state(b).profile
check(pa.events.crowns.meadow == 1 and pa.events.embers == 1, "A already crowned today: passed over, takes the assist")
check(pb.events.crowns.meadow == 1 and pb.events.embers == 1, "B is crowned instead (and keeps the earlier ember)")
check(b:GetAttribute("SparkBearer") == true and a:GetAttribute("SparkBearer") ~= true, "the new course moved the aura to B")
h:assertClean("first spark cap")

---------------------------------------------------------------- a Legend (F3)
-- Move away from the Legend's route start, then call it in.
local walk = routeOf(meadow, "legend_walk").points
h:send(a, "TestKit", {op = "zoneLegend"})
local legendEvent = nil
check(waitFor(function()
	legendEvent = nil
	for _, f in ipairs(h:feedbackOf(a, "Event")) do
		if type(f.extra) == "table" and f.extra.event == "legend" and f.extra.spawned then legendEvent = f end
	end
	return legendEvent ~= nil
end, 130, 0.5), "Studio F3: the Grandbloom arrives")
check(legendEvent and legendEvent.extra.need == 4, "the Grandbloom needs 4 wraps")
local function legendModel()
	for _, m in ipairs(h:creatures(function(m) return m.attrs.Species == "grandbloom" end)) do return m end
	return nil
end
check(waitFor(function() return legendModel() ~= nil end, 2), "the Grandbloom is in the herd packets")
local first = legendModel():GetPivot().Position
check((V3.new(first.X, 0, first.Z) - V3.new(walk[1][1], 0, walk[1][2])).Magnitude < 12, "it starts on its route")
-- Bots wrap it by circling it as it walks (centre follows the herd packets; it
-- walks 4 studs/s, +2 per wrap). A loop round the whole body is one shared wrap.
local function followRing(player, radius)
	local Loop = h:loopKit()
	local m = legendModel()
	if not m then return nil end
	local centre = m:GetPivot().Position
	local here = h:position(player)
	local angle = math.atan2(here.Z - centre.Z, here.X - centre.X)
	h:walkTo(player, V3.new(centre.X + math.cos(angle) * radius, 3, centre.Z + math.sin(angle) * radius), 4, 21)
	h:ribbonFor(player).ribbon = Loop.new()
	local dt, swept = 1 / 30, 0
	while swept < 1.6 * math.pi * 2 do
		m = legendModel()
		if not m then return nil end
		centre = m:GetPivot().Position
		local step = 21 * dt / radius
		angle += step; swept += step
		e.walkToward(player, V3.new(centre.X + math.cos(angle) * radius, 3, centre.Z + math.sin(angle) * radius), 24, dt)
		e.step(dt)
		local poly = h:ribbonStep(player, 1)
		if poly then e.advance(0.35); return poly end
	end
	return nil
end
-- Predictive fixed ring: circle the point on its route where the Legend will be
-- when the ring closes (it walks its closed route at 4 + 2 per wrap studs/s).
local Legends = e.requireSource("ReplicatedStorage/Spark/Legends.luau")
local LK = Legends.K.grandbloom
local function progressOf(x, z)
	local best, bestS, acc = math.huge, 0, 0
	for i = 1, #walk do
		local p, q = walk[i], walk[i % #walk + 1]
		local dx, dz = q[1] - p[1], q[2] - p[2]
		local l = math.sqrt(dx * dx + dz * dz)
		local u = math.clamp(((x - p[1]) * dx + (z - p[2]) * dz) / (l * l), 0, 1)
		local d = (p[1] + dx * u - x) ^ 2 + (p[2] + dz * u - z) ^ 2
		if d < best then best, bestS = d, acc + u * l end
		acc += l
	end
	return bestS
end
local totalWraps = 0
local function wrapOnce(player)
	local m = legendModel()
	if not m then return false end
	local at = m:GetPivot().Position
	local speed = math.min(LK.maxSpeed, LK.speed + LK.speedPerWrap * totalWraps)
	local radius = 9
	local here = h:position(player)
	-- Iterate: walk time depends on where the ring is.
	local qx, qz = at.X, at.Z
	for _ = 1, 3 do
		local tWalk = math.max(0, V3.new(qx - here.X, 0, qz - here.Z).Magnitude - radius) / 21
		local lead = tWalk + 2 * math.pi * radius / 21 + 0.3
		qx, qz = Legends.along(walk, progressOf(at.X, at.Z) + speed * lead)
	end
	local before = #h:loopResults(player)
	local hintsBefore = #h:feedbackOf(player, "Hint")
	local poly = h:ringAround(player, V3.new(qx, 0, qz), radius)
	e.advance(0.3)
	for _, r in ipairs(h:loopResults(player, before)) do
		if type(r.extra) == "table" and type(r.extra.wraps) == "table" and #r.extra.wraps > 0 and r.extra.wraps[1].legend then
			totalWraps += 1
			return true
		end
	end
	local hints = {}
	for i, f in ipairs(h:feedbackOf(player, "Hint")) do if i > hintsBefore then table.insert(hints, f.text) end end
	local now = legendModel()
	local dist = if now then (V3.new(now:GetPivot().Position.X - qx, 0, now:GetPivot().Position.Z - qz)).Magnitude else -1
	print(string.format("INFO legend miss: player %d poly %s legend-to-centre %.1f hints %s", player.UserId,
		tostring(poly ~= nil), dist, table.concat(hints, " | ")))
	return false
end
local wrapsBy = {[a] = 0, [b] = 0}
local attempts = 0
local caught = false
-- Both close in first.
local at = legendModel():GetPivot().Position
h:walkTo(a, V3.new(at.X + 10, 3, at.Z), 6)
h:walkTo(b, V3.new(at.X - 10, 3, at.Z), 6)
while attempts < 16 and not caught do
	attempts += 1
	local player = if attempts % 2 == 1 then a else b
	if wrapOnce(player) then wrapsBy[player] += 1 end
	caught = lastWith(h:feedbackOf(a, "Legend"), "legend") ~= nil or lastWith(h:feedbackOf(b, "Legend"), "legend") ~= nil
	if legendModel() == nil and not caught then break end
end
print(string.format("INFO legend: wraps A=%d B=%d in %d attempts", wrapsBy[a], wrapsBy[b], attempts))
check(caught, "two players catch the Grandbloom together")
local pips = false
for _, f in ipairs(h:feedbackOf(a, "Event")) do
	if type(f.extra) == "table" and f.extra.event == "legend" and f.extra.reaction == "pips" then pips = true end
end
check(pips, "each wrap shakes Pips loose")
for _, player in ipairs({a, b}) do
	local got = lastWith(h:feedbackOf(player, "Legend"), "legend")
	local profile = h:state(player).profile
	if wrapsBy[player] > 0 then
		check(got ~= nil and got.extra.legend == "grandbloom", "wrapper " .. player.UserId .. " shares the catch")
		check(profile.events.legends.grandbloom == 1 and profile.events.tokens.grandbloom == 1 and profile.events.met, "Legend stamp and token saved")
		local inPen = false
		for _, entry in ipairs(profile.tycoon.pen) do
			local item = Traits.decode(entry)
			if item and item.species == "grandbloom" and item.r == ZoneEvents.LegendPenRarity then inPen = true end
		end
		check(inPen, "a Legendary Grandbloom joins the pen")
	end
end
e.advance(1.2) -- the harness keeps a creature 1 s after its last packet (like the client)
check(legendModel() == nil, "the Grandbloom leaves the herd when caught")
h:assertClean("legend")

---------------------------------------------------------------- Fizz Canyon
-- Unlock Canyon and Aurora with Studio test cash; A travels at the next round.
for _ = 1, 2 do
	h:send(a, "TestKit", {op = "cash"}); e.advance(0.3)
	h:send(a, "Tycoon", {op = "zone"}); e.advance(0.3)
end
check(h:state(a).tycoon.zone == 3, "Canyon and Aurora unlocked")
h:send(a, "Biome", 2); e.advance(0.3)
check(waitFor(function() return h:state(a).biome == 2 end, 130, 0.5), "A arrives in Fizz Canyon")
local canyon = Arenas.canyon
local geysers = {}
for _, f in ipairs(canyon.features) do
	if f.type == "geyser" then table.insert(geysers, {id = f.id, x = f.x, z = f.z}) end
end
local clockNow = h:viewClock(2) + 0.1
local cycle = math.floor(clockNow / 120)
local t = clockNow - cycle * 120
check(t < ZoneEvents.Geysers.toastAt - 2, "arrived before the geysers (t=" .. string.format("%.1f", t) .. ")")
local plan = ZoneEvents.geyserPlan(cycle, geysers)
local target = plan[1]
local origin2 = V3.new(300, 0, 0)
h:walkTo(a, origin2 + V3.new(target.x, 3, target.z), 10)
local fromEvent = #h:feedbackOf(a, "Event")
local fromLaunch = #h:feedbackOf(a, "Launch")
e.advance(math.max(0, ZoneEvents.Geysers.start + ZoneEvents.Geysers.gap * 2 + 1.5 - t))
local toast, telegraphs, erupts = 0, 0, 0
local warnTimes, eruptTimes = {}, {}
for _, f in ipairs(since(h:feedbackOf(a, "Event"), fromEvent)) do
	if type(f.extra) == "table" and f.extra.event == "fizz_geysers" then
		if f.extra.toast then toast += 1 end
		if f.extra.telegraph then telegraphs += 1; table.insert(warnTimes, f.extra.at) end
		if f.extra.erupt then erupts += 1; table.insert(eruptTimes, f.extra.at) end
	end
end
check(toast == 1 and telegraphs == 3 and erupts == 3, string.format("geysers: toast %d, telegraphs %d, erupts %d", toast, telegraphs, erupts))
check(#eruptTimes == 3 and eruptTimes[2] - eruptTimes[1] >= 3.8 and eruptTimes[1] - warnTimes[1] >= 2.8, "3 s telegraph, 4 s apart")
check(#since(h:feedbackOf(a, "Launch"), fromLaunch) >= 1, "standing on the erupting geyser launches the player")
-- Native stampede kinds (if this cycle's plan has a stampede it runs at t ~ 60-80).
e.advance(60)
local runners, foreign = 0, 0
for _, m in ipairs(h:creatures(function(m) return m.attrs.Runner end)) do
	local x = m:GetPivot().Position.X
	if x > 150 and x < 450 then
		runners += 1
		if m.attrs.Species == "pip" or m.attrs.Species == "bunvolt" or m.attrs.Species == "cubloom" then foreign += 1 end
	end
end
print(string.format("INFO canyon: runners seen %d (Meadow species %d)", runners, foreign))
check(foreign == 0, "Canyon stampedes and goldens use Canyon Sparks")
h:assertClean("canyon")

---------------------------------------------------------------- solo Legends
-- One player alone can always finish a Legend; a team only makes it easier.
local function flat(v) return V3.new(v.X, 0, v.Z) end
local function modelOf(species)
	for _, m in ipairs(h:creatures(function(m) return m.attrs.Species == species end)) do return m end
	return nil
end
local function caughtBy(player, species)
	for _, f in ipairs(h:feedbackOf(player, "Legend")) do
		if type(f.extra) == "table" and f.extra.legend == species then return true end
	end
	return false
end
local function wrapLanded(player, before)
	for _, r in ipairs(h:loopResults(player, before)) do
		if type(r.extra) == "table" and type(r.extra.wraps) == "table" and #r.extra.wraps > 0 and r.extra.wraps[1].legend then return true end
	end
	return false
end
local function awaitRoundStart(arena)
	return waitFor(function()
		local clock = h:viewClock(arena)
		local tt = clock - math.floor(clock / 120) * 120
		return tt >= 3 and tt < 10
	end, 130, 0.25)
end
local function worldRoute(def, id, origin)
	local pts = {}
	for i, p in ipairs(routeOf(def, id).points) do pts[i] = {p[1] + origin.X, p[2] + origin.Z} end
	return pts
end
-- Progress along a closed world route of the point nearest (x, z).
local function progressOn(pts, x, z)
	local best, bestS, acc = math.huge, 0, 0
	for i = 1, #pts do
		local p, q = pts[i], pts[i % #pts + 1]
		local dx, dz = q[1] - p[1], q[2] - p[2]
		local l = math.sqrt(dx * dx + dz * dz)
		local u = math.clamp(((x - p[1]) * dx + (z - p[2]) * dz) / (l * l), 0, 1)
		local d = (p[1] + dx * u - x) ^ 2 + (p[2] + dz * u - z) ^ 2
		if d < best then best, bestS = d, acc + u * l end
		acc += l
	end
	return bestS
end
-- Ambush a fast route Legend (it outruns a player): cut across to the first point
-- ahead on its route the bot can reach before it, and start the ring so it closes as
-- the Legend passes the centre. Its speed is known (Legends.K): the herd packets
-- come at 10 Hz, too coarse to measure it between two samples.
local lastWrapAt = -math.huge
local function ambushWrap(player, species, pts, radius, arena)
	local K = Legends.K[species]
	local total = Legends.length(pts, true)
	local tRing = 2 * math.pi * radius / 21
	local m = modelOf(species)
	if not m then return false end
	local sL = progressOn(pts, m:GetPivot().Position.X, m:GetPivot().Position.Z)
	local here = flat(h:position(player))
	local centre, sQ = nil, nil
	for d = 15, total, 5 do
		local x, z = Legends.along(pts, sL + d)
		local walk = math.max(0, (V3.new(x, 0, z) - here).Magnitude - radius) / 21
		if d / K.speed >= walk + tRing + 0.8 then centre, sQ = V3.new(x, 0, z), (sL + d) % total; break end
	end
	if not centre then return false end
	local away = here - centre
	local start = if away.Magnitude > 0.1 then centre + away.Unit * radius else centre + V3.new(radius, 0, 0)
	h:walkTo(player, V3.new(start.X, 3, start.Z), 6, 21)
	local deadline = e.now + 20
	while e.now < deadline do
		m = modelOf(species)
		if not m then return false end
		local pos = m:GetPivot().Position
		local speed = if e.now < lastWrapAt + (K.slowSeconds or 0) then (K.slowSpeed or K.speed) else K.speed
		local eta = ((sQ - progressOn(pts, pos.X, pos.Z)) % total) / speed
		if eta <= tRing + 0.1 then
			local before = #h:loopResults(player)
			local poly = h:ringAround(player, centre, radius, {arena = arena, settle = 0.3})
			if wrapLanded(player, before) then lastWrapAt = e.now; return true end
			local now = modelOf(species)
			local miss = if now then (flat(now:GetPivot().Position) - centre).Magnitude else -1
			local results = h:loopResults(player, before)
			local last = results[#results]
			print(string.format("INFO %s ambush miss: eta %.2f ring %.2f poly %s legend-to-centre %.1f result %s", species, eta, tRing,
				tostring(poly ~= nil), miss, tostring(last and last.text)))
			return false
		end
		e.advance(0.05)
	end
	return false
end
-- Wrap a perching Legend: go to the marker it is heading for, ring it while it rests.
local function perchWrap(player, species, markers, radius, arena)
	local m0 = modelOf(species)
	if not m0 then return false end
	local p0 = flat(m0:GetPivot().Position)
	e.advance(0.1)
	local m1 = modelOf(species)
	if not m1 then return false end
	local p1 = flat(m1:GetPivot().Position)
	local target = p1
	local dx, dz = p1.X - p0.X, p1.Z - p0.Z
	if dx * dx + dz * dz > 0.04 then
		local best = -math.huge
		for _, mk in ipairs(markers) do
			local tx, tz = mk.X - p1.X, mk.Z - p1.Z
			local l = math.sqrt(tx * tx + tz * tz)
			if l > 1 then
				local dot = (tx * dx + tz * dz) / (l * math.sqrt(dx * dx + dz * dz))
				if dot > best then best, target = dot, mk end
			end
		end
		h:walkTo(player, V3.new(target.X + radius, 3, target.Z), 4, 21)
		if not waitFor(function()
			local m = modelOf(species)
			return m ~= nil and (flat(m:GetPivot().Position) - target).Magnitude < 0.5
		end, 5, 0.05) then return false end
	end
	local before = #h:loopResults(player)
	h:ringAround(player, target, radius, {arena = arena, settle = 0.3})
	return wrapLanded(player, before)
end

-- The Thunderhoof (Canyon): A alone, Studio F3 at the start of a round. It runs THE
-- RUN at 28 studs/s (22 for 2 s after a wrap) with its Zip Tail stampede.
check(awaitRoundStart(2), "a new Canyon round starts")
local zipsBefore = #h:creatures(function(m) return m.attrs.Species == "ziptail" end)
h:send(a, "TestKit", {op = "zoneLegend"})
check(waitFor(function() return modelOf("thunderhoof") ~= nil end, 2), "the Thunderhoof arrives (F3)")
local spawnedEvent = nil
for _, f in ipairs(h:feedbackOf(a, "Event")) do
	if type(f.extra) == "table" and f.extra.legend == "thunderhoof" and f.extra.spawned then spawnedEvent = f end
end
check(spawnedEvent ~= nil and spawnedEvent.extra.need == 2, "alone in the zone, the Thunderhoof needs one wrap fewer (2)")
e.advance(1)
local zipsAfter = #h:creatures(function(m) return m.attrs.Species == "ziptail" end)
check(zipsAfter - zipsBefore >= 6, string.format("it leads a Zip Tail stampede (+%d)", zipsAfter - zipsBefore))
local run = worldRoute(Arenas.canyon, "the_run", V3.new(300, 0, 0))
local soloWraps, tries = 0, 0
while tries < 12 and not caughtBy(a, "thunderhoof") and modelOf("thunderhoof") ~= nil do
	tries += 1
	if ambushWrap(a, "thunderhoof", run, 9, 2) then soloWraps += 1 end
end
print(string.format("INFO thunderhoof solo: %d wraps in %d tries", soloWraps, tries))
check(caughtBy(a, "thunderhoof"), "one player alone catches the Thunderhoof")
local slowed = false
for _, f in ipairs(h:feedbackOf(a, "Event")) do
	if type(f.extra) == "table" and f.extra.legend == "thunderhoof" and f.extra.reaction == "slow" then slowed = true end
end
check(slowed, "each Thunderhoof wrap slows it")
local pa1 = h:state(a).profile
check(pa1.events.legends.thunderhoof == 1 and pa1.events.tokens.thunderhoof == 1, "Thunderhoof stamp and token saved")
h:assertClean("thunderhoof")

---------------------------------------------------------------- Aurora Starfall
h:send(a, "Biome", 3); e.advance(0.3)
check(waitFor(function() return h:state(a).biome == 3 end, 130, 0.5), "A arrives in Aurora Peaks")
clockNow = h:viewClock(3) + 0.1
t = clockNow - math.floor(clockNow / 120) * 120
fromEvent = #h:feedbackOf(a, "Event")
local fromStar = #h:feedbackOf(a, "Starfall")
e.advance(math.max(0, ZoneEvents.Starfall.start + ZoneEvents.Starfall.gap * 6 + 1 - t))
local starWarn = 0
for _, f in ipairs(since(h:feedbackOf(a, "Event"), fromEvent)) do
	if type(f.extra) == "table" and f.extra.event == "starfall" and f.extra.telegraph then starWarn += 1 end
end
local stars = since(h:feedbackOf(a, "Starfall"), fromStar)
check(starWarn == 6 and #stars == 6, string.format("six stars telegraphed (%d) and landed (%d)", starWarn, #stars))
h:assertClean("aurora")

-- The Borealynx (Aurora): A alone. It glides between three lake markers, rests 3 s
-- on each and blinks to the next marker when wrapped.
check(awaitRoundStart(3), "a new Aurora round starts")
h:send(a, "TestKit", {op = "zoneLegend"})
check(waitFor(function() return modelOf("borealynx") ~= nil end, 2), "the Borealynx arrives (F3)")
local borealynxEvent = nil
for _, f in ipairs(h:feedbackOf(a, "Event")) do
	if type(f.extra) == "table" and f.extra.legend == "borealynx" and f.extra.spawned then borealynxEvent = f end
end
check(borealynxEvent ~= nil and borealynxEvent.extra.need == 2, "alone, the Borealynx needs 2 wraps")
-- The lake marker it rests on (or glides to) glows; exactly one at a time.
do
	local auroraModel = h.world:FindFirstChild("aurora")
	local lit, most = 0, 0
	for _ = 1, 40 do
		e.advance(0.1)
		local count = 0
		for _, f in ipairs(Arenas.aurora.features) do
			local m = f.type == "lake_marker" and auroraModel and auroraModel:FindFirstChild(f.id)
			if m and m:GetAttribute("Glow") == true then count += 1 end
		end
		if count > 0 then lit += 1 end
		most = math.max(most, count)
	end
	check(lit >= 35 and most == 1, string.format("one lake marker glows ahead of the Borealynx (%d/40 ticks, max %d)", lit, most))
end
local markers = {}
for _, p in ipairs(worldRoute(Arenas.aurora, "legend_glide", V3.new(600, 0, 0))) do table.insert(markers, V3.new(p[1], 0, p[2])) end
soloWraps, tries = 0, 0
while tries < 14 and not caughtBy(a, "borealynx") and modelOf("borealynx") ~= nil do
	tries += 1
	if perchWrap(a, "borealynx", markers, 6, 3) then soloWraps += 1 end
end
print(string.format("INFO borealynx solo: %d wraps in %d tries", soloWraps, tries))
check(caughtBy(a, "borealynx"), "one player alone catches the Borealynx")
do
	e.advance(0.3)
	local auroraModel, lit = h.world:FindFirstChild("aurora"), 0
	for _, f in ipairs(Arenas.aurora.features) do
		local m = f.type == "lake_marker" and auroraModel and auroraModel:FindFirstChild(f.id)
		if m and m:GetAttribute("Glow") == true then lit += 1 end
	end
	check(lit == 0, "the lake markers go dark once the Borealynx is caught")
end
local blinked = false
for _, f in ipairs(h:feedbackOf(a, "Event")) do
	if type(f.extra) == "table" and f.extra.legend == "borealynx" and f.extra.reaction == "blink" then blinked = true end
end
check(blinked, "a wrapped Borealynx blinks to the next marker")
local pa2 = h:state(a).profile
check(pa2.events.legends.borealynx == 1 and pa2.events.tokens.borealynx == 1, "Borealynx stamp and token saved")
-- All three Legends met: the Legend Tamer title is earned (derived, never granted).
local Progression = e.requireSource("ReplicatedStorage/Spark/Progression.luau")
check(Progression.earned(pa2, {legends = "all"}), "Legend Tamer earned after all three Legends")
h:assertClean("borealynx")

h:report("zone-events")
print("PASS ScenarioV_ZoneEvents: " .. Harness.count() .. " checks")
