--!nocheck
-- (w) Canyon and Aurora species through the real server (2026-12-14): habitat kits
-- reach the herd (Zip Tails lap THE RUN and rest at glowing stones, Dune Fins
-- burrow and the next mound glows, Prism Prickles retract), a Sunshell tucks when
-- you come close and a dash slides it, a Prickle's spines cut your ribbon, a
-- Ribbubble puffs and floats at a dash, a Starwhirl spins up when ringed, and an
-- Antlume rears and charges after one wrap and is caught on the second, solo.
-- Fake engine, scripted bot; NOT rendering, physics or human timing.
local Harness = require("./Harness")
local check = Harness.check
local h = Harness.boot() -- Studio mode (TestKit test cash allowed)
local e = h.engine
local V3 = Harness.Vector3
local Herd = e.requireSource("ReplicatedStorage/Spark/Herd.luau")
local Arenas = e.requireSource("ReplicatedStorage/Spark/Design/Arenas.luau")
local CODES = Herd.CODES

local function waitFor(predicate, seconds, step)
	local deadline = e.now + seconds
	while e.now < deadline do
		if predicate() then return true end
		e.advance(step or 0.1)
	end
	return predicate()
end
local function flat(v) return V3.new(v.X, 0, v.Z) end
local function posOf(model) return model:GetPivot().Position end
local function bySpecies(id)
	return function(m) return m.attrs.Species == id and m.Parent ~= nil end
end
-- Every state code seen per species and per creature, recorded at 10 Hz.
local seen, seenById = {}, {}
local function observe()
	for _, m in ipairs(h:creatures()) do
		local sp, code = m.attrs.Species, m.attrs.State or 0
		if sp then
			seen[sp] = seen[sp] or {}
			seen[sp][code] = true
			local id = m.attrs.CreatureId
			seenById[id] = seenById[id] or {}
			seenById[id][code] = true
		end
	end
end
-- Record on every herd packet the bot receives, so short states seen during a
-- scripted ring (which steps the engine itself) are not overwritten unseen.
local baseIngest = h.ingestHerd
h.ingestHerd = function(self, userId, packet)
	baseIngest(self, userId, packet)
	for _, m in pairs(self.pseudo or {}) do
		local sp, code, id = m.attrs.Species, m.attrs.State or 0, m.attrs.CreatureId
		if sp and self.herdSeen and self.herdSeen[id] == e.now then
			seen[sp] = seen[sp] or {}
			seen[sp][code] = true
			seenById[id] = seenById[id] or {}
			seenById[id][code] = true
		end
	end
end
local function watch(seconds, each)
	local deadline = e.now + seconds
	while e.now < deadline do
		e.advance(0.1)
		observe()
		if each and each() then return true end
	end
	return false
end
local function saw(species, state) return seen[species] ~= nil and seen[species][CODES[state]] == true end
local function hints(player, from)
	local out = {}
	for i, f in ipairs(h:feedbackOf(player, "Hint")) do if i > (from or 0) then table.insert(out, f.text or "") end end
	return out
end
local function anyHint(player, from, pattern)
	for _, text in ipairs(hints(player, from)) do if string.find(text, pattern, 1, true) then return true end end
	return false
end

local a = h:join(9301)
e.advance(1)
h:assertClean("join")
for _ = 1, 2 do
	h:send(a, "TestKit", {op = "cash"}); e.advance(0.3)
	h:send(a, "Tycoon", {op = "zone"}); e.advance(0.3)
end
check(h:state(a).tycoon.zone == 3, "Canyon and Aurora unlocked")

---------------------------------------------------------------- Fizz Canyon
h:send(a, "Biome", 2); e.advance(0.3)
check(waitFor(function() return h:state(a).biome == 2 end, 130, 0.5), "A arrives in Fizz Canyon")
check(waitFor(function() return h:state(a).phase == "Playing" end, 15, 0.2), "the Canyon round is playing")
local canyon = Arenas.canyon
local canyonModel = h.world:FindFirstChild("canyon")
check(canyonModel ~= nil, "Canyon arena model exists")
local glowLit = {}
local function watchGlows()
	for _, f in ipairs(canyon.features) do
		if f.type == "mound" or f.type == "rest_stone" then
			local model = canyonModel and canyonModel:FindFirstChild(f.id)
			if model and model:GetAttribute("Glow") == true then glowLit[f.type] = true end
		end
	end
end
-- Twenty seconds from the spawn: the kits run their routines.
watch(20, function() watchGlows(); return false end)
check(saw("ziptail", "lapping"), "a Zip Tail laps THE RUN (lap kit reached the herd)")
check(saw("ziptail", "resting"), "a Zip Tail rests at a stone")
check(glowLit.rest_stone == true, "the next rest stone glows ahead of a Zip Tail")
check(saw("dunefin", "burrowed"), "a Dune Fin swims burrowed (mound kit reached the herd)")
check(saw("dunefin", "basking"), "a Dune Fin breaches and basks")
check(glowLit.mound == true, "the target mound glows ahead of a Dune Fin")
check(saw("prickle", "crouch"), "a Prism Prickle retracts its spines (state code 3)")
h:assertClean("canyon kits")

-- Sunshell: come close and it tucks; a dash at it slides it. A shelf shell (north
-- shelf, open ground) so the slide is not stopped by the butte rim at once.
local function shelfShell(m) return m.attrs.Species == "sunshell" and m.Parent ~= nil and posOf(m).Z < -30 end
local shell = h:nearest(h:position(a), shelfShell)
check(shell ~= nil, "a Sunshell on the north shelf")
if shell then
	local shellId = shell.attrs.CreatureId
	-- Stand 5 studs on its outer side (west of shelf_w, east of shelf_e).
	local side = if posOf(shell).X - 300 < 0 then -1 else 1
	local arrived = false
	local deadline = e.now + 10
	while e.now < deadline and not arrived do
		local stand = posOf(shell) + V3.new(side * 5, 0, 0)
		arrived = e.walkToward(a, V3.new(stand.X, 3, stand.Z), 22, 1 / 30)
		e.step(1 / 30)
		h:collect()
	end
	e.advance(0.3)
	h:collect()
	check(shell.attrs.State == CODES.tucked and (flat(h:position(a) - posOf(shell))).Magnitude <= 8,
		"the Sunshell tucks when A is within 8 studs")
	-- Face it and dash: the boop slides it along the dash, inward across the shelf.
	local before = posOf(shell)
	local here = h:position(a)
	e.walkToward(a, V3.new(here.X - side * 0.3, 3, here.Z), 22, 1 / 30)
	e.step(1 / 30)
	h:send(a, "Dash")
	local moved = 0
	watch(1.5, function()
		local m = h.pseudo and h.pseudo[shellId]
		if m then moved = math.max(moved, (flat(posOf(m) - before)).Magnitude) end
		return false
	end)
	check(moved >= 6, string.format("a dash slides the tucked Sunshell (%.1f studs)", moved))
end
h:assertClean("sunshell")

-- Prism Prickle: chase one with a live ribbon until its spines cut it.
local cutFrom = #h:feedbackOf(a, "RibbonCut")
local hintFrom = #h:feedbackOf(a, "Hint")
local cutReason = nil
do
	local deadline = e.now + 20
	while e.now < deadline and not cutReason do
		local prickle = h:nearest(h:position(a), bySpecies("prickle"))
		if not prickle then e.advance(0.2); continue end
		local target = posOf(prickle)
		for _ = 1, 3 do
			e.walkToward(a, V3.new(target.X, 3, target.Z), 22, 1 / 30)
			e.step(1 / 30)
		end
		for i, f in ipairs(h:feedbackOf(a, "RibbonCut")) do
			if i > cutFrom and type(f.extra) == "table" then cutReason = f.extra.reason end
		end
	end
end
check(cutReason == "spines", "a Prism Prickle's spines cut A's ribbon (" .. tostring(cutReason) .. ")")
check(anyHint(a, hintFrom, "SPINES!"), "A is told why (loop it while its spines are IN)")
h:assertClean("prickle cut")

---------------------------------------------------------------- Aurora Peaks
h:send(a, "Biome", 3); e.advance(0.3)
check(waitFor(function() return h:state(a).biome == 3 end, 130, 0.5), "A arrives in Aurora Peaks")
check(waitFor(function() return h:state(a).phase == "Playing" end, 15, 0.2), "the Aurora round is playing")
watch(3)
check(saw("starwhirl", "graze"), "Starwhirls orbit their spires")

-- Ribbubble: walk close, then dash: it puffs (catchable) and floats (not).
local bubble = h:nearest(h:position(a), bySpecies("ribbubble"))
check(bubble ~= nil, "a Ribbubble in Aurora")
if bubble then
	local bubbleId = bubble.attrs.CreatureId
	local close = false
	local deadline = e.now + 10
	while e.now < deadline and not close do
		local target = posOf(bubble)
		e.walkToward(a, V3.new(target.X, 3, target.Z), 22, 1 / 30)
		e.step(1 / 30)
		h:collect()
		close = (flat(h:position(a) - posOf(bubble))).Magnitude <= 9
	end
	check(close, "A gets within 9 studs of the Ribbubble")
	h:send(a, "Dash")
	local puffed, floated = false, false
	watch(2, function()
		local codes = seenById[bubbleId] or {}
		puffed = puffed or codes[CODES.puff] == true
		floated = floated or codes[CODES.floating] == true
		return puffed and floated
	end)
	check(puffed, "the dash makes the Ribbubble puff (state code 3)")
	check(floated, "then it floats out of reach (state code 6)")
end
h:assertClean("ribbubble")

-- Starwhirl: ring its spire; past 70 % of the way round it spins up.
local spire = nil
for _, f in ipairs(Arenas.aurora.features) do
	if f.type == "crystal_spire" then
		local whirl = h:nearest(V3.new(600 + f.x, 0, f.z), bySpecies("starwhirl"))
		if whirl and (flat(posOf(whirl) - V3.new(600 + f.x, 0, f.z))).Magnitude <= 14 then spire = f; break end
	end
end
check(spire ~= nil, "a Starwhirl orbits a crystal spire")
if spire then
	local centre = V3.new(600 + spire.x, 0, spire.z)
	h:ringAround(a, centre, 13, {arena = 3, turns = 1.2})
	watch(0.5)
	check(saw("starwhirl", "spinup"), "a ribbon round its orbit makes the Starwhirl spin up (state code 7)")
end
h:assertClean("starwhirl")

-- Antlume: one wrap -> it rears and charges; ring it again to catch it (solo).
local function caughtSpecies(from, species)
	for _, f in ipairs(h:loopResults(a, from)) do
		for _, c in ipairs((type(f.extra) == "table" and f.extra.caught) or {}) do
			if c.species == species then return true end
		end
	end
	return false
end
local function wrapOf(from)
	for _, f in ipairs(h:loopResults(a, from)) do
		local w = type(f.extra) == "table" and f.extra.wraps
		if type(w) == "table" and w[1] then return w[1] end
	end
	return nil
end
-- A ring a player could really walk: inside the arena bounds and every point on
-- the Spark's own ground layer. (The bot walks through cliffs and berms; a ring
-- outside the bounds or straddling a terrace cliff is not one a player can draw.)
-- -> centre (world), radius; nil when the Spark is pinned where no ring fits.
local function layerRing(arena, worldPos, radii)
	local ox = (arena - 1) * 300
	local def = h.arenaDefs and h.arenaDefs[arena]
	local x, z = worldPos.X - ox, worldPos.Z
	local layer = h:groundAt(arena, x, z)
	def = def or h.arenaDefs[arena]
	for _, radius in ipairs(radii or {5.5, 4.5, 3.8}) do
		for _, shift in ipairs({0, 1.5, 2.5}) do
			for k = 0, (if shift == 0 then 0 else 7) do
				local angle = k * math.pi / 4
				local cx, cz = x + math.cos(angle) * shift, z + math.sin(angle) * shift
				local ok = shift <= radius - 1.8
				for i = 0, 23 do
					if not ok then break end
					local t = i * math.pi / 12
					local px, pz = cx + math.cos(t) * (radius + 1), cz + math.sin(t) * (radius + 1)
					ok = Arenas.inBounds(def, px, pz)
						and math.abs(h:groundAt(arena, cx + math.cos(t) * radius, cz + math.sin(t) * radius) - layer) <= 0.5
				end
				if ok then return V3.new(ox + cx, 0, cz), radius end
			end
		end
	end
	return nil
end
local ant = h:nearest(h:position(a), bySpecies("antlume"))
check(ant ~= nil, "an Antlume in Aurora")
if ant then
	local antId = ant.attrs.CreatureId
	local from = #h:loopResults(a)
	local hintAt = #h:feedbackOf(a, "Hint")
	local wrap = nil
	for _ = 1, 6 do
		local m = h.pseudo and h.pseudo[antId]
		if not m then break end
		-- Wait for it to stand at a patrol post (it pauses 1.5 s), then ring it.
		local last = posOf(m)
		waitFor(function()
			local now = posOf(m)
			local still = (flat(now - last)).Magnitude < 0.05
			last = now
			return still
		end, 6, 0.1)
		local centre, radius = layerRing(3, posOf(m), {7, 6, 5.5, 4.5})
		if centre then h:ringAround(a, centre, radius, {arena = 3, turns = 1.3}) end
		e.advance(0.3)
		wrap = wrapOf(from)
		if wrap then break end
	end
	check(wrap ~= nil and wrap.count == 1 and wrap.need == 2, "the first wrap counts 1 of 2 (" .. (wrap and (wrap.count .. "/" .. wrap.need) or "none") .. ")")
	check(anyHint(a, hintAt, "ANTLUME REARS!"), "A is told to dodge the charge")
	local reared, charged, winded = false, false, false
	watch(4, function()
		local codes = seenById[antId] or {}
		reared = reared or codes[CODES.rear] == true
		charged = charged or codes[CODES.rampage] == true
		winded = winded or codes[CODES.winded] == true
		return winded
	end)
	check(reared, "the Antlume rears (state code 7)")
	check(charged, "then charges (state code 9)")
	check(winded, "then stands winded (state code 15)")
	-- Second wrap: while it is winded, or (if the charge pinned it against a wall or
	-- a cliff) as soon as it walks back to where a loop fits. Wraps count for 8 s
	-- after its winded stand ends.
	local deadline = e.now + 10
	while e.now < deadline and not caughtSpecies(from, "antlume") do
		local m = h.pseudo and h.pseudo[antId]
		if not m then break end
		local centre, radius = layerRing(3, posOf(m))
		if centre then
			h:ringAround(a, centre, radius, {arena = 3, turns = 1.3}); e.advance(0.4)
		else
			e.advance(0.3)
		end
	end
	check(caughtSpecies(from, "antlume"), "the second wrap catches the Antlume, solo")
end
h:assertClean("antlume")
check(saw("crownlet", "graze") or saw("crownlet", "flee"), "Crownlet courts are in Aurora")
do
	-- The arena lists each court's leader (the client makes its crown shine).
	local tag = h.world:FindFirstChild("aurora"):GetAttribute("CrownletLeaders")
	local ids, allCrownlets = {}, true
	for item in string.gmatch(tostring(tag or ""), "%d+") do
		local id = tonumber(item)
		table.insert(ids, id)
		local m = h.pseudo and h.pseudo[id]
		if not m or m.attrs.Species ~= "crownlet" then allCrownlets = false end
	end
	check(#ids >= 1 and allCrownlets, "Aurora lists its Crownlet court leaders (" .. tostring(tag) .. ")")
end
h:report("species")
print("PASS ScenarioW_Species: " .. Harness.count() .. " checks")
