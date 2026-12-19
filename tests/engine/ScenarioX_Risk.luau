--!nocheck
-- (x) Risk elements through the real server (2026-12-18): a chasm fall while
-- carrying (carry spilled on the rim, outside the hole; banked glow untouched;
-- respawn on the checkpoint pad, not the arena spawn; shield), an empty-handed
-- fall, the hay bale (new players knocked only; veterans lose 2 carried), the
-- stampede trample (standing in the path vs dashing through vs standing clear),
-- the Daredevil Spark on the sinkhole ledge and the Canyon crumbling crossing.
-- Fake engine, scripted bots, virtual time: proves rules, not feel or physics
-- (the fake engine has no gravity: a fall is the bot's root placed in the hole).
local Harness = require("./Harness")
local check = Harness.check
local h = Harness.boot()
local e = h.engine
local V3 = Harness.Vector3
local Risk = e.requireSource("ReplicatedStorage/Spark/Risk.luau")
local GroundMap = e.requireSource("ReplicatedStorage/Spark/GroundMap.luau")
local Arenas = e.requireSource("ReplicatedStorage/Spark/Design/Arenas.luau")
local Traits = e.requireSource("ReplicatedStorage/Spark/Traits.luau")
local meadow = Arenas.meadow
local pit = GroundMap.chasms(meadow)[1]
check(pit ~= nil and pit.id == "sinkhole", "meadow has the sinkhole")

local function waitFor(predicate, seconds, step)
	local deadline = e.now + seconds
	while e.now < deadline do
		if predicate() then return true end
		e.advance(step or 0.1)
	end
	return predicate()
end
local function ground(x, z) return GroundMap.surface(meadow, x, z) + 3 end
local function catchStarters(p)
	local mine = function(m) return m:GetAttribute("StarterOwnerId") == p.UserId end
	local list = h:creatures(mine)
	local centre = V3.new(0, 0, 0)
	for _, m in ipairs(list) do centre += m:GetPivot().Position / #list end
	h:ringAround(p, centre, 6)
	return h:state(p).carry
end
-- Hover over the hole at rim height, then "fall" (root below the rim).
local function fall(p)
	h:walkTo(p, V3.new(pit.checkpoints[1].x, ground(pit.checkpoints[1].x, pit.checkpoints[1].z), pit.checkpoints[1].z), 12, 20)
	h:walkTo(p, V3.new(pit.cx + 1, pit.rim + 3, pit.cz), 4, 20)
	local before = #h:feedbackOf(p, "Fell")
	-- One frame of the drop (walkTo would keep "walking" below the rim after the
	-- respawn, which a real body on the pad does not do).
	e.walkToward(p, V3.new(pit.cx, pit.rim - 5, pit.cz), 20, 1 / 30)
	e.advance(0.3)
	local list = h:feedbackOf(p, "Fell")
	return list[#list], #list - before
end

local a = h:join(9801)
local b = h:join(9802)
check(h:awaitPlaying({a, b}, 130), "round playing for two")

------------------------------------------------------------ fall while carrying
check(catchStarters(a) == 3, "a carries the three starters")
local s = h:state(a)
local coins, banked = s.profile.coins, s.profile.totalBanked
local idsBefore = {}
for _, m in ipairs(h:creatures()) do idsBefore[m:GetAttribute("CreatureId")] = true end
local cuts = #h:feedbackOf(a, "RibbonCut")
local fell, n = fall(a)
check(n == 1 and fell ~= nil, "one Fell feedback")
check(fell.extra.spilled == 3 and #fell.extra.spots == 3 and fell.extra.chasm == "sinkhole", "three carried Sparks spilled (" .. tostring(fell.extra.spilled) .. ")")
check(string.find(fell.text, "fell", 1, true) ~= nil and string.find(fell.text, "grab them back", 1, true) ~= nil, "plain message: " .. fell.text)
check(fell.extra.shield == Risk.SHIELD, "respawn shield announced")
s = h:state(a)
check(s.carry == 0, "carry emptied")
check(s.profile.coins == coins and s.profile.totalBanked == banked, "banked glow and banked count untouched")
check(#h:feedbackOf(a, "RibbonCut") > cuts, "ribbon cut on the fall")
local here = h:position(a)
local cp = pit.checkpoints[1]
check(math.abs(here.X - cp.x) < 0.01 and math.abs(here.Z - cp.z) < 0.01, string.format("respawned on the checkpoint pad (%.1f, %.1f)", here.X, here.Z))
check(math.abs(here.Y - (GroundMap.surface(meadow, cp.x, cp.z) + 3.2)) < 0.01, "standing on the pad, not in the hole")
for i, spot in ipairs(fell.extra.spots) do
	local d = GroundMap.chasmDistance(pit, spot.X, spot.Z)
	check(d >= Risk.SPILL_GAP - 1e-6, string.format("spill %d is %.2f outside the edge", i, d))
	check(GroundMap.inPolygon(meadow.bounds, spot.X, spot.Z), "spill " .. i .. " inside the arena")
	check((V3.new(spot.X, 0, spot.Z) - V3.new(pit.cx, 0, pit.cz)).Magnitude < pit.r + 9, "spill " .. i .. " on the rim, not across the map")
end
-- They are live, public Sparks at the rim (anyone can recatch them).
e.advance(0.4)
local fresh = 0
for _, m in ipairs(h:creatures()) do
	local id = m:GetAttribute("CreatureId")
	local p = m:GetPivot().Position
	if not idsBefore[id] and m:GetAttribute("StarterOwnerId") == nil and (V3.new(p.X, 0, p.Z) - V3.new(pit.cx, 0, pit.cz)).Magnitude < pit.r + 12 then
		fresh += 1
		check(GroundMap.chasmDistance(pit, p.X, p.Z) > 0, "spilled Spark " .. id .. " is not in the hole")
	end
end
check(fresh >= 3, "the spilled Sparks are in the herd by the rim (" .. fresh .. ")")
-- Quarantine: no claims for a second, then normal.
local afterFall = e.now
check(waitFor(function() return h:state(a).phase == "Playing" end, 2), "still in the round")
print(string.format("INFO fall: spilled %d at %.1f-%.1f studs from the edge; respawn at the pad (%.0f,%.0f)", fell.extra.spilled,
	GroundMap.chasmDistance(pit, fell.extra.spots[1].X, fell.extra.spots[1].Z), GroundMap.chasmDistance(pit, fell.extra.spots[3].X, fell.extra.spots[3].Z), cp.x, cp.z))

------------------------------------------------------------ fall with nothing carried
e.advance(math.max(0, afterFall + 1.2 - e.now))
local empty, n2 = fall(a)
check(n2 == 1 and empty.extra.spilled == 0 and #empty.extra.spots == 0, "an empty-handed fall spills nothing")
check(string.find(empty.text, "nothing lost", 1, true) ~= nil, "message says nothing was lost: " .. empty.text)
check(h:state(a).profile.coins == coins, "glow still untouched")
here = h:position(a)
check(math.abs(here.X - cp.x) < 0.01 and math.abs(here.Z - cp.z) < 0.01, string.format("back on the pad again (%.2f, %.2f, %.2f)", here.X, here.Y, here.Z))
-- Hovering at rim height (a bridge or jump over the hole) is not a fall.
e.advance(1.2)
h:walkTo(a, V3.new(pit.cx + 1, pit.rim + 3, pit.cz), 4, 20)
e.advance(0.5)
check(#h:feedbackOf(a, "Fell") == 2, "no fall while above the rim")
h:walkTo(a, V3.new(cp.x, ground(cp.x, cp.z), cp.z), 4, 20)

------------------------------------------------------------ hay bale: new player
local hay
for _, o in ipairs(Risk.obstacles(meadow)) do if o.id == "hay_roller" then hay = o end end
check(hay ~= nil, "meadow hay bale")
local mid = V3.new((hay.ax + hay.bx) / 2, 0, (hay.az + hay.bz) / 2)
local function zapsFrom(p, label, from)
	local out = {}
	for i, f in ipairs(h:feedbackOf(p, "Zap")) do
		if i > from and type(f.extra.tags) == "table" and f.extra.tags[1] == label then table.insert(out, f) end
	end
	return out
end
check(catchStarters(b) == 3, "b carries the three starters")
local zapsB = #h:feedbackOf(b, "Zap")
local bumpsB = #h:feedbackOf(b, "Bumped")
-- Stand in the middle of the track: the bale passes twice a period.
h:walkTo(b, V3.new(mid.X, ground(mid.X, mid.Z), mid.Z), 10, 20)
check(waitFor(function() return #zapsFrom(b, "HAY BALE", zapsB) > 0 end, hay.period + 1), "the hay bale reaches b")
local z1 = zapsFrom(b, "HAY BALE", zapsB)[1]
check(z1.extra.lost == 0 and z1.extra.scattered == 0, "a new player (< 3 banks) is only knocked")
check(h:state(b).carry == 3, "new player keeps the carry")
local bumps = h:feedbackOf(b, "Bumped")
check(#bumps > bumpsB and bumps[#bumps].extra.strength == Risk.KNOCK, "knockback sent to b's client")
-- Off the track; bank the starters (now a veteran).
h:walkTo(b, V3.new(mid.X - 12, ground(mid.X - 12, mid.Z + 12), mid.Z + 12), 6, 20)
local ring = h:state(b).bankPosition
h:runThroughRing(b, ring)
e.advance(0.5)
check(h:state(b).profile.totalBanked >= 3 and h:state(b).carry == 0, "b banked the starters")

------------------------------------------------------------ hay bale: veteran loses 2
-- Catchable Sparks away from the risk pieces (the bot's ring must not cross them).
local function catchable(m)
	local p = m:GetPivot().Position
	return m:GetAttribute("StarterOwnerId") == nil and not m:GetAttribute("Runner") and p.X > -90 and p.X < 90
		and GroundMap.chasmDistance(pit, p.X, p.Z) > 8 and GroundMap.segDist(p.X, p.Z, hay.ax, hay.az, hay.bx, hay.bz) > 10
end
local deadline = e.now + 60
while h:state(b).carry < 2 and e.now < deadline do h:chaseAndCatch(b, catchable, 8) end
local carry = h:state(b).carry
check(carry >= 2, "b caught two or more (" .. carry .. ")")
e.advance(2.1) -- past any obstacle immunity
zapsB = #h:feedbackOf(b, "Zap")
h:walkTo(b, V3.new(mid.X, ground(mid.X, mid.Z), mid.Z), 10, 20)
check(waitFor(function() return #zapsFrom(b, "HAY BALE", zapsB) > 0 end, hay.period + 1), "the bale hits the veteran")
local z2 = zapsFrom(b, "HAY BALE", zapsB)[1]
check(z2.extra.scattered == math.min(2, carry), "two carried Sparks scattered (" .. tostring(z2.extra.scattered) .. ")")
check(h:state(b).carry == carry - z2.extra.scattered, "carry reduced by the scatter")
check(string.find(z2.text, "HAY BALE", 1, true) ~= nil, "callout names the bale: " .. z2.text)
-- Immunity: no second hit for OBSTACLE_IMMUNE seconds even standing still.
local count = #zapsFrom(b, "HAY BALE", zapsB)
e.advance(Risk.OBSTACLE_IMMUNE - 0.3)
check(#zapsFrom(b, "HAY BALE", zapsB) == count, "no double hit inside the immunity")
h:walkTo(b, V3.new(mid.X - 12, ground(mid.X - 12, mid.Z + 12), mid.Z + 12), 6, 20)
print(string.format("INFO hay bale: new player knocked (carry kept 3); veteran carry %d -> %d", carry, h:state(b).carry))

------------------------------------------------------------ stampede trample
-- b stands in the path; a dashes ACROSS the column; c (control) walks across the
-- same way without dashing. Then a stays clear beside the route.
local c = h:join(9803)
-- Give b something to lose: at the start of the next round, catch two or more
-- (the buzzer banks what b carried before).
check(waitFor(function() return h:state(b).phase ~= "Playing" end, 200, 0.25), "the round ends")
check(h:awaitPlaying({a, b, c}, 60), "next round for three")
deadline = e.now + 30
while h:state(b).carry < 2 and e.now < deadline do h:chaseAndCatch(b, catchable, 8) end
-- Wait in mid-field (both meadow stampede routes pass within ~45 studs).
local park = {[a] = V3.new(-4, 0, -6), [b] = V3.new(4, 0, -6), [c] = V3.new(0, 0, -2)}
for bot, at in pairs(park) do h:walkTo(bot, V3.new(at.X, ground(at.X, at.Z), at.Z), 10, 20) end
local tele
local eventsBefore = #h:feedbackOf(a, "Event")
check(waitFor(function()
	for i, f in ipairs(h:feedbackOf(a, "Event")) do
		if i > eventsBefore and type(f.extra) == "table" and f.extra.event == "stampede" and f.extra.telegraph then tele = f end
	end
	return tele ~= nil
end, 260, 0.25), "stampede telegraphed")
check(string.find(string.lower(tele.text), "dash through", 1, true) ~= nil, "telegraph says how to survive: " .. tele.text)
local route = tele.extra.route
local function along(dist)
	local hx, hz = 1, 0
	local left = dist
	for i = 1, #route - 1 do
		local p, q = route[i], route[i + 1]
		local l = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
		hx, hz = (q[1] - p[1]) / l, (q[2] - p[2]) / l
		if left <= l then return p[1] + hx * left, p[2] + hz * left, hx, hz end
		left -= l
	end
	return route[#route][1], route[#route][2], hx, hz
end
local total, nearL, nearD = 0, 0, math.huge
for i = 1, #route - 1 do
	local p, q = route[i], route[i + 1]
	local l = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
	for k = 0, 20 do
		local x, z = p[1] + (q[1] - p[1]) * k / 20, p[2] + (q[2] - p[2]) * k / 20
		local d = math.sqrt(x * x + (z + 6) ^ 2)
		if d < nearD then nearD, nearL = d, total + l * k / 20 end
	end
	total += l
end
local lb = math.clamp(nearL - 30, 20, total - 75)
-- Spots: centre line (b); 7 studs aside (a, c: outside the 3-lane column's reach).
local function spot(dist, aside)
	local x, z, hx, hz = along(dist)
	return {centre = V3.new(x, 0, z), side = V3.new(-hz, 0, hx), x = x + -hz * aside, z = z + hx * aside}
end
local SB, SA, SC = spot(lb, 0), spot(lb + 30, 7), spot(lb + 60, 7)
local trampled = {[a] = #h:feedbackOf(a, "Trampled"), [b] = #h:feedbackOf(b, "Trampled"), [c] = #h:feedbackOf(c, "Trampled")}
local bumpsBefore = #h:feedbackOf(b, "Bumped")
local goals = {[b] = SB, [a] = SA, [c] = SC}
local placed = false
for _ = 1, 150 do
	local all = true
	for bot, g in pairs(goals) do
		if not e.walkToward(bot, V3.new(g.x, ground(g.x, g.z), g.z), 22, 1 / 30) then all = false end
	end
	e.step(1 / 30)
	if all then placed = true; break end
end
check(placed, "all three reached the route during the telegraph")
for bot, n in pairs(trampled) do check(#h:feedbackOf(bot, "Trampled") == n, "no trample before the column arrives") end
local carryB = h:state(b).carry
-- Lead runner's distance (as the client sees the herd) to a point on the route.
local function leadTo(point)
	local best = math.huge
	for _, m in ipairs(h:creatures(function(m) return m:GetAttribute("Runner") == true end)) do
		local p = m:GetPivot().Position
		best = math.min(best, (V3.new(p.X, 0, p.Z) - point).Magnitude)
	end
	return best
end
-- Cross from +7 to -7 when the lead is 3 studs out: a with a dash (dash speed),
-- c at walking speed without one.
local cross = {[a] = {s = SA, speed = 54, dash = true}, [c] = {s = SC, speed = 22}}
local started = e.now
while e.now - started < 20 do
	local busy = false
	for bot, k in pairs(cross) do
		if not k.go and leadTo(k.s.centre) < 3 then
			k.go = true
			if k.dash then h:send(bot, "Dash") end
		end
		if k.go and not k.done then
			local far = k.s.centre - k.s.side * 7
			k.done = e.walkToward(bot, V3.new(far.X, ground(far.X, far.Z), far.Z), k.speed, 1 / 30)
		end
		if not k.done then busy = true end
	end
	e.step(1 / 30)
	if not busy then break end
end
check(cross[a].done and cross[c].done, "both crossed the route")
e.advance(2)
local farA = SA.centre - SA.side * 7
check((V3.new(h:position(a).X, 0, h:position(a).Z) - farA).Magnitude < 1.5, "the server accepted a's dash across (no rubber-band)")
check(#h:feedbackOf(a, "Trampled") == trampled[a], "dashing through the herd is safe")
check(#h:feedbackOf(c, "Trampled") == trampled[c] + 1, "control: walking across the column gets trampled")
local tb = h:feedbackOf(b, "Trampled")
check(#tb == trampled[b] + 1, "standing in the path gets trampled once (" .. (#tb - trampled[b]) .. ")")
local t = tb[#tb]
check(t.extra.scattered == math.min(Risk.TRAMPLE_SPILL, carryB), string.format("trample scatters up to %d carried (%d of %d)", Risk.TRAMPLE_SPILL, t.extra.scattered, carryB))
check(t.extra.seconds == Risk.TRAMPLE_DAZE and string.find(string.lower(t.text), "dash through", 1, true) ~= nil, "daze and advice: " .. t.text)
local bb = h:feedbackOf(b, "Bumped")
check(#bb > bumpsBefore and bb[#bb].extra.strength == Risk.TRAMPLE_KNOCK, "trample knock sent")
check(h:state(b).profile.totalBanked >= 3, "banked Sparks never trampled away")
local tc = h:feedbackOf(c, "Trampled")
check(tc[#tc].extra.scattered == 0, "a new player (c) is knocked and dazed, never robbed")
-- a stays 7 studs beside the route for the rest of the run: safe.
check(waitFor(function() return leadTo(SA.centre) == math.huge end, 20, 0.25), "the column leaves")
check(#h:feedbackOf(a, "Trampled") == trampled[a], "standing clear is safe")
print(string.format("INFO trample: b (standing) scattered %d of %d; a dashed across untouched; c walked across and was trampled", t.extra.scattered, carryB))

------------------------------------------------------------ daredevil ledge (Meadow)
-- During a round a Rare-or-better Spark appears on the sinkhole's far rim.
-- b waits by the sinkhole pad (the herd feed is interest-managed) for the next one.
h:walkTo(b, V3.new(cp.x, ground(cp.x, cp.z), cp.z), 12, 20)
local dd
local ddBefore = #h:feedbackOf(b, "Event")
check(waitFor(function()
	for i, f in ipairs(h:feedbackOf(b, "Event")) do
		if i > ddBefore and type(f.extra) == "table" and f.extra.event == "daredevil" then dd = f end
	end
	return dd ~= nil
end, 200, 0.25), "a Daredevil Spark appeared")
check(string.find(dd.text, "mind the drop", 1, true) ~= nil and dd.extra.chasm == "sinkhole", "announced at the sinkhole: " .. dd.text)
local lx, lz = Risk.ledge(meadow, pit)
check(math.abs(dd.extra.position.X - lx) < 1e-6 and math.abs(dd.extra.position.Z - lz) < 1e-6, "on the ledge Risk.ledge chose")
e.advance(0.3)
local ddModel
for _, m in ipairs(h:creatures()) do
	local p = m:GetPivot().Position
	if (V3.new(p.X, 0, p.Z) - V3.new(lx, 0, lz)).Magnitude < 3 and type(m:GetAttribute("Traits")) == "number" then ddModel = m end
end
check(ddModel ~= nil, "the Daredevil Spark is in the herd at the ledge")
local ddTraits = Traits.fromByte(ddModel:GetAttribute("Traits"))
check(ddTraits.r >= Risk.DAREDEVIL.rarity, "it is Rare or better (r=" .. ddTraits.r .. ")")
local edge = GroundMap.chasmDistance(pit, ddModel:GetPivot().Position.X, ddModel:GetPivot().Position.Z)
check(edge > 0 and edge < Risk.LEDGE_GAP + 2.5, string.format("it stays on the ledge (%.1f from the edge)", edge))
print(string.format("INFO daredevil: r=%d at %.1f studs from the sinkhole edge", ddTraits.r, edge))

------------------------------------------------------------ crumbling crossing (Canyon)
for _ = 1, 2 do
	h:send(a, "TestKit", {op = "cash"}); e.advance(0.3)
	h:send(a, "Tycoon", {op = "zone"}); e.advance(0.3)
end
h:send(a, "Biome", 2); e.advance(0.3)
check(waitFor(function() return h:state(a).biome == 2 and h:state(a).phase == "Playing" end, 140, 0.5), "a plays in Fizz Canyon")
local canyon = Arenas.canyon
local cr = GroundMap.crossings(canyon)[1]
check(cr ~= nil and cr.id == "rift_crossing", "canyon has the rift crossing")
local CO = V3.new(300, 0, 0)
local crossing = h.world:FindFirstChild("canyon"):FindFirstChild(cr.id)
local function slab(i) return crossing:FindFirstChild("Slab" .. i) end
local function at(along, aside, y)
	return CO + V3.new(cr.ax + cr.ux * along - cr.uz * (aside or 0), y or (cr.y + 3), cr.az + cr.uz * along + cr.ux * (aside or 0))
end
local function canyonGround(x, z) return GroundMap.surface(canyon, x, z) + 3 end
local start = at(-2.5)
h:walkTo(a, V3.new(start.X, canyonGround(start.X - 300, start.Z), start.Z), 15, 20)
e.advance(1.6) -- out of any spawn quarantine
-- Sprint across: every slab shakes as a passes, then drops behind a.
local fellBefore = #h:feedbackOf(a, "Fell")
h:walkTo(a, at(cr.len + 2.5), 2, 22)
local finish = at(cr.len + 2.5)
h:walkTo(a, V3.new(finish.X, canyonGround(finish.X - 300, finish.Z), finish.Z), 1, 22)
check(#h:feedbackOf(a, "Fell") == fellBefore, "sprinting across the crossing is safe")
check(waitFor(function()
	for i = 1, cr.tiles do if slab(i):GetAttribute("Crumble") ~= "down" then return false end end
	return true
end, 1.2, 0.05), "every slab dropped behind the sprinter")
check(not slab(1).CanCollide and slab(1).Transparency == 1, "a dropped slab has no collision and is hidden")
check(waitFor(function()
	for i = 1, cr.tiles do if slab(i):GetAttribute("Crumble") ~= "solid" or not slab(i).CanCollide then return false end end
	return true
end, Risk.CRUMBLE.down + 1, 0.1), "the slabs reform about 4 s later")
check(slab(1).Transparency == 0, "a reformed slab is visible again")
-- Stop in the middle: the slab shakes, drops, and a falls into the rift.
local middle = math.ceil(cr.tiles / 2)
local onSlab = at(cr.len * (middle - 0.5) / cr.tiles)
h:walkTo(a, onSlab, 2, 20)
check(waitFor(function() return slab(middle):GetAttribute("Crumble") == "shake" end, 0.5, 0.05), "the slab under a stopped player shakes")
check(#h:feedbackOf(a, "Fell") == fellBefore, "standing on a shaking slab is not a fall yet")
check(waitFor(function() return slab(middle):GetAttribute("Crumble") == "down" end, 1, 0.05), "then it drops")
-- No gravity in the fake engine: one frame of the drop through the gap.
e.walkToward(a, V3.new(onSlab.X + 0.3, cr.y - 5, onSlab.Z), 20, 1 / 30)
e.advance(0.3)
local fl = h:feedbackOf(a, "Fell")
check(#fl == fellBefore + 1 and fl[#fl].extra.chasm == "rift", string.format("fell into the rift (%d -> %d, %s, at %s, biome %s)", fellBefore, #fl,
	tostring(fl[#fl] and fl[#fl].extra.chasm), tostring(h:position(a)), tostring(h:state(a).biome)))
local cpc = GroundMap.chasms(canyon)[1].checkpoints[1]
local now = h:position(a)
check(math.abs(now.X - (300 + cpc.x)) < 0.01 and math.abs(now.Z - cpc.z) < 0.01, "respawned on the rift pad beside the crossing")
print(string.format("INFO crumble: %d slabs of %.1f studs; a sprint across left them falling; stopping on slab %d dropped a into the rift",
	cr.tiles, cr.len / cr.tiles, middle))

h:assertClean("risk")
h:report("risk")
print("PASS ScenarioX_Risk: " .. Harness.count() .. " checks")
