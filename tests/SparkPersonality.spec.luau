-- Offline checks for the creature personality layer (immersion idea 4,
-- docs/GAME1_RISK_AND_IMMERSION.md section 3): the pure maths in Personality.luau, the
-- chirp gate in Sfx.luau, CreatureView's awareness / idle emotes / caught reaction against
-- plain-table doubles, and PenView's pen life. Nothing is rendered or heard here: this
-- proves the rules (caps, gates, determinism, bounds, continuity), not how it looks.
local Personality = require("../game/StarterPlayer/StarterPlayerScripts/Spark/Personality")
local CreatureView = require("../game/StarterPlayer/StarterPlayerScripts/Spark/CreatureView")
local PenView = require("../game/StarterPlayer/StarterPlayerScripts/Spark/PenView")
local Sfx = require("../game/StarterPlayer/StarterPlayerScripts/Spark/Sfx")
local SparkArt = require("../game/StarterPlayer/StarterPlayerScripts/Spark/SparkArt")
local Art = require("../game/ReplicatedStorage/Spark/Design/CreatureArt")
local Creatures = require("../game/ReplicatedStorage/Spark/Design/Creatures")
local Traits = require("../game/ReplicatedStorage/Spark/Traits")
local Catalog = require("../game/ReplicatedStorage/Spark/AudioCatalog")

local n = 0
local function check(ok, message) n += 1; assert(ok, message) end
local TAU = math.pi * 2
local T = Personality.tuning
local function finite(v) return type(v) == "number" and v == v and math.abs(v) < math.huge end
local function wrap(a) return (a + math.pi) % TAU - math.pi end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-9) end
local SILHOUETTE = {pip = "orb", bunvolt = "ears", cubloom = "cube", flutter = "moth", sunshell = "shell",
	ziptail = "comet", prickle = "prism", dunefin = "fin", crownlet = "crown", ribbubble = "ribbon",
	starwhirl = "star", antlume = "antler"}

-- Species data --------------------------------------------------------------------
local counts = {curious = 0, shy = 0, bold = 0}
local voices = {}
check(#Creatures.species == 12, "twelve species")
for _, def in ipairs(Creatures.species) do
	local data = def.personality
	check(type(data) == "table", "personality block for " .. def.id)
	check(Personality.temperaments[data.temperament] ~= nil, "valid temperament for " .. def.id)
	counts[data.temperament] += 1
	check(#data.emotes >= 2 and #data.emotes <= 4, "two to four emotes for " .. def.id)
	for _, kind in ipairs(data.emotes) do check(Personality.emoteKinds[kind] ~= nil, "known emote " .. kind) end
	local entry = Catalog[data.chirp.cue]
	check(string.sub(data.chirp.cue, 1, 6) == "voice_" and type(entry) == "table", "chirp cue is a catalog voice: " .. def.id)
	check(entry.id ~= "" or type(entry.fallback) == "string", "chirp resolves (uploaded id or built-in fallback): " .. def.id)
	check(data.chirp.speed >= 0.5 and data.chirp.speed <= 2, "chirp pitch in range: " .. def.id)
	local voice = data.chirp.cue .. "@" .. tostring(data.chirp.speed)
	check(voices[voice] == nil, "every species sounds different: " .. def.id)
	voices[voice] = true
	local p = Personality.profile(def.id)
	check(p.temperament == data.temperament and p.emoteCount == #data.emotes and p.chirpCue == data.chirp.cue
		and p.chirpSpeed == data.chirp.speed, "profile mirrors the data: " .. def.id)
	check(Personality.profile(def.id) == p, "profiles are built once and cached")
	check(type(p.accent) == "table" and #p.accent == 3, "puff colour from the palette accent")
end
check(counts.curious >= 3 and counts.shy >= 3 and counts.bold >= 3, "a real mix of temperaments")
for _, def in ipairs(Creatures.legends) do check(Personality.profile(def.id).emoteCount == 0, "Legends never emote: " .. def.id) end
check(Personality.profile("nope").emoteCount == 0 and Personality.profile(nil).emoteCount == 0, "unknown ids never emote")

-- Awareness -----------------------------------------------------------------------
local R = T.awareRadius
check(R >= 12 and R <= 16, "awareness radius about 14 studs")
check(Personality.awareWeight(R, R) == 0 and Personality.awareWeight(R + 5, R) == 0, "nothing at or past the radius")
check(Personality.awareWeight(R * 0.5, R) == 1 and Personality.awareWeight(0, R) == 1, "full attention inside half of it")
local last = 1
for d = 0, R + 2, 0.05 do
	local w = Personality.awareWeight(d, R)
	check(w >= 0 and w <= 1 and w <= last + 1e-12, "weight falls off smoothly with distance")
	last = w
end
check(Personality.awareWeight(0 / 0, R) == 0 and Personality.awareWeight(3, 0) == 0 and Personality.awareWeight(nil, R) == 0,
	"bad input is harmless")
for name, t in pairs(Personality.temperaments) do
	for i = -40, 40 do
		local rel = i * 0.1
		for _, w in ipairs({0, 0.3, 1}) do
			for _, moving in ipairs({false, true}) do
				local y = Personality.glance(name, rel, w, moving, 0)
				local limit = if moving then t.moveTurn else t.turn
				check(finite(y) and math.abs(y) <= limit * w + 1e-9, "glance clamped by temperament and attention")
				local wr = wrap(rel)
				if w > 0 and math.abs(wr) > 1e-6 then check((y > 0) == (wr > 0), "glance turns toward the player") end
			end
		end
	end
	check(t.moveTurn < t.turn, "a walking Spark only glances")
end
check(Personality.glance("curious", 3.0, 1, false, -0.5) < 0 and Personality.glance("curious", -3.0, 1, false, 0.5) > 0,
	"right behind it, a Spark keeps turning the way it already turns (no flicking)")
check(Personality.glance("curious", 0 / 0, 1, false, 0) == 0, "NaN bearing is harmless")

check(Personality.reaction("curious", true, false, 10) == "perk", "curious: perks up when you arrive")
check(Personality.reaction("curious", false, true, 10) == "perk", "curious: perks up at a dash")
check(Personality.reaction("shy", true, false, 10) == nil, "shy: no bounce when you walk up")
check(Personality.reaction("shy", false, true, 10) == "flinch", "shy: flinches when you dash close")
check(Personality.reaction("bold", false, true, 10) == "puff", "bold: stands tall when you dash close")
check(Personality.reaction("bold", true, false, 10) == nil, "bold: unimpressed by walking")
check(Personality.reaction("shy", true, true, 10) == "flinch", "a dash wins over arriving")
check(Personality.reaction("shy", false, true, 0.5) == nil and Personality.reaction("curious", true, false, 1) == nil,
	"reactions have cooldowns")
check(Personality.reaction("mystery", false, true, 10) == "puff", "unknown temperament acts bold")

local out = {}
local function zeroPose(r) return r.bob == 0 and r.squash == 0 and r.pitch == 0 and r.lean == 0 and r.spin == 0 end
local function sweep(fn, kind, tolerance)
	local stats = {minSquash = 0, maxSquash = 0, maxBob = 0, minBob = 0, minPitch = 0, maxPitch = 0, maxSpin = 0}
	local prev = nil
	for i = 1, 239 do
		local r = fn(kind, i / 240, out)
		check(finite(r.bob) and finite(r.squash) and finite(r.pitch) and finite(r.lean) and finite(r.spin), "finite " .. kind)
		check(math.abs(r.squash) <= 0.2 + 1e-9 and math.abs(r.pitch) <= 0.35 + 1e-9 and math.abs(r.lean) <= 0.1 + 1e-9
			and r.bob >= -1e-9 and r.bob <= 1.4 + 1e-9 and r.spin >= 0 and r.spin <= TAU + 1e-9, "bounded " .. kind)
		if prev then
			check(math.abs(r.bob - prev.bob) <= tolerance and math.abs(r.squash - prev.squash) <= tolerance
				and math.abs(r.pitch - prev.pitch) <= tolerance and math.abs(r.lean - prev.lean) <= tolerance
				and math.abs(r.spin - prev.spin) <= tolerance * 1.5, "continuous " .. kind .. " at k=" .. i / 240)
		end
		prev = {bob = r.bob, squash = r.squash, pitch = r.pitch, lean = r.lean, spin = r.spin}
		stats.minSquash = math.min(stats.minSquash, r.squash); stats.maxSquash = math.max(stats.maxSquash, r.squash)
		stats.maxBob = math.max(stats.maxBob, r.bob)
		stats.minPitch = math.min(stats.minPitch, r.pitch); stats.maxPitch = math.max(stats.maxPitch, r.pitch)
		stats.maxSpin = math.max(stats.maxSpin, r.spin)
	end
	for _, k in ipairs({-1, 0, 1, 2, 0 / 0}) do check(zeroPose(fn(kind, k, out)), "zero outside 0..1: " .. kind) end
	return stats
end
for kind in pairs(Personality.reactions) do sweep(Personality.reactionPose, kind, 0.05) end
local perk, flinch, puffS, eep = sweep(Personality.reactionPose, "perk", 0.05), sweep(Personality.reactionPose, "flinch", 0.05),
	sweep(Personality.reactionPose, "puff", 0.05), sweep(Personality.reactionPose, "eep", 0.05)
check(perk.maxBob >= 0.5 and perk.minPitch < -0.1, "perk: a hop, looking up")
check(flinch.minSquash <= -0.18 and flinch.minPitch < -0.1 and flinch.maxBob == 0, "flinch: a crouch leaning back, no hop")
check(puffS.maxSquash >= 0.12 and puffS.minPitch <= -0.2, "puff: stands tall, chest out")
check(near(eep.minSquash, -0.2, 0.01) and near(eep.maxBob, 1.4, 0.01) and near(eep.maxSquash, 0.12, 0.01),
	"caught: squash 0.8, a 1.4-stud hop, stretch 1.12 (creature_spec animation.caught)")
check(near(Personality.reactions.eep.seconds, 0.45, 1e-9) and T.catchSeconds == Personality.reactions.eep.seconds,
	"caught reaction lasts 0.45 s")

-- Idle emotes -----------------------------------------------------------------------
local emoteStats = {}
for kind, def in pairs(Personality.emoteKinds) do
	emoteStats[kind] = sweep(Personality.emotePose, kind, 0.05)
	check(def.seconds >= 0.8 and def.seconds <= 2.5 and type(def.icon) == "string" and #def.icon <= 7, "short emote with a short icon: " .. kind)
	check(def.puffAt == nil or (def.puffAt > 0 and def.puffAt < 1 and def.puff <= 12), "small bounded puff: " .. kind)
end
check(emoteStats.stretch.maxSquash >= 0.12 and emoteStats.stretch.minPitch <= -0.2, "stretch: tall, head back (a yawn)")
check(emoteStats.sneeze.maxPitch >= 0.2 and emoteStats.sneeze.minPitch < -0.1, "sneeze: wind-up back, snap forward")
check(emoteStats.spin.maxSpin > TAU - 0.05 and emoteStats.spin.maxBob >= 0.9, "spin: a whole hop-turn")
check(emoteStats.sleepy.maxPitch >= 0.2 and emoteStats.sleepy.minSquash < -0.05 and emoteStats.sleepy.maxBob == 0, "sleepy: settles and nods")
check(Personality.emoteKinds.sleepy.still and not Personality.emoteKinds.spin.still, "only the nap needs standing still")

for _, seed in ipairs({0, 1, 7.5, 123, 99991, 54321.25}) do
	local t, starts, lastStart = 0, 0, -math.huge
	local kinds = {0, 0, 0}
	while t < 6000 do
		local s, index = Personality.nextEmote(seed, t, 3)
		check(finite(s) and s >= t - 1e-9 and s - t <= 4 * 14 + 1e-6, "next emote is ahead, within four cells")
		local s2, index2 = Personality.nextEmote(seed, t, 3)
		check(s2 == s and index2 == index, "same seed and clock, same schedule")
		if index > 0 then
			check(index >= 1 and index <= 3, "emote index in range")
			check(s - lastStart >= 4.5 - 1e-6, "emotes of one Spark never overlap (>= 4.5 s apart)")
			starts += 1; kinds[index] += 1
			lastStart = s
			t = s + 0.001
		else
			t = s
		end
	end
	local mean = 6000 / starts
	check(mean >= 14 and mean <= 32, "about one emote per 20 s per Spark (seed " .. seed .. ": " .. string.format("%.1f", mean) .. " s)")
	check(kinds[1] > kinds[2] and kinds[1] > kinds[3], "earlier-listed emotes are the species' favourites")
end
check(Personality.nextEmote(5, 10, 0) == math.huge and select(2, Personality.nextEmote(5, 10, 0)) == 0, "no emotes, never due")
check(finite((Personality.nextEmote(0 / 0, 0 / 0, 3))), "NaN seed and clock are harmless")

local gate = {"spin", false, false, 0, true, false, 100, 40, false}
local function allowed(changes)
	local args = table.clone(gate)
	for i, v in pairs(changes) do args[i] = v end
	return Personality.emoteAllowed(table.unpack(args, 1, 9))
end
check(allowed({}) == true, "a calm idle Spark near the camera may emote")
check(allowed({[2] = true}) == false, "never in reduced motion")
check(allowed({[3] = true}) == false, "never while a catch preview is showing")
check(allowed({[4] = 2}) == false, "never while fleeing / startled / running")
check(allowed({[5] = false}) == false, "never during a gameplay telegraph")
check(allowed({[6] = true}) == false, "never while it is watching the player")
check(allowed({[7] = 40.01 ^ 2}) == false and allowed({[7] = 39.9 ^ 2}) == true, "only within about 40 studs of the camera")
check(allowed({[9] = true}) == false, "never on Legends / golden / trial Sparks or show-off poses")
check(allowed({[1] = "sleepy", [4] = 1}) == false and allowed({[1] = "spin", [4] = 1}) == true, "naps only standing still")
check(allowed({[1] = "dance"}) == false and allowed({[7] = 0 / 0}) == false, "unknown kind or bad distance: no")
check(T.maxEmotes == 6 and T.emoteRadius == 40, "at most 6 emotes, within 40 studs")

local budget = Personality.newBudget(6)
local owners = {}
for i = 1, 6 do owners[i] = {}; check(Personality.acquire(budget, owners[i]) == i, "budget slot " .. i) end
check(Personality.acquire(budget, {}) == nil and budget.used == 6, "a seventh emote is refused")
Personality.release(budget, 3, owners[4])
check(budget.used == 6, "release by the wrong owner is ignored")
Personality.release(budget, 3, owners[3])
check(budget.used == 5 and Personality.acquire(budget, owners[3]) == 3, "a freed slot is reused")
Personality.release(budget, nil, owners[1]); Personality.release(budget, 2, false)
check(budget.used == 6, "nil / false releases are ignored")

-- Emote pill vs rarity tag: CreatureKit puts the tag's bottom edge at art height + 1.
-- Worst case for the 24-px pill: a 360-px-tall screen (70 degree view) at the 40-stud radius.
local halfPill = 12 * (2 * T.emoteRadius * math.tan(math.rad(35)) / 360)
local variants = 0
for _, def in ipairs(Creatures.species) do
	for r = 1, 7 do
		for s = 1, #Traits.SIZES do
			local plan = SparkArt.plan(Art, def.id, {r = r, sizeId = Traits.SIZES[s].id, sizeScale = Traits.SIZES[s].scale,
				m = 1, scale = 1.3})
			local x, y = Personality.iconOffset(plan.h, plan.w)
			check(y + halfPill <= plan.h + 1 + 1e-9, "emote pill stays under the rarity tag: " .. def.id)
			check(x >= plan.w * 0.5 + 1 - 1e-9 and y > 0 and y <= 3, "emote pill sits beside the body, below the startle mark")
			variants += 1
		end
	end
end
check(variants == 12 * 7 * #Traits.SIZES, "every species x rarity x size checked (" .. variants .. ")")

-- Chirp gate (Sfx) ---------------------------------------------------------------------
check(Sfx.CHIRP.max == 2 and Sfx.CHIRP.window == 1, "at most 2 chirps per second, globally")
local g = Sfx.newGate(Sfx.CHIRP.max, Sfx.CHIRP.window)
local times, t, seedState = {}, 100, 12345
for _ = 1, 6000 do
	seedState = (seedState * 1103515245 + 12345) % 2147483648
	t += (seedState / 2147483648) * 0.3
	if Sfx.gate(g, t) then table.insert(times, t) end
end
for i = 3, #times do check(times[i] - times[i - 2] >= 1 - 1e-9, "no three chirps inside one second") end
local rate = #times / (t - 100)
check(rate >= 1.7 and rate <= 2.0, "the gate still lets ~2 per second through (" .. string.format("%.2f", rate) .. ")")
check(not Sfx.gate(g, 0 / 0) and not Sfx.gate(g, nil), "bad clock refused")
check(Sfx.chirpFalloff(0, 45) == 1 and Sfx.chirpFalloff(45, 45) == 0 and Sfx.chirpFalloff(300, 45) == 0, "silent beyond 45 studs")
check(Sfx.chirpFalloff(nil, 45) == 0 and Sfx.chirpFalloff(0 / 0, 45) == 0 and Sfx.chirpFalloff(-1, 45) == 0, "bad distance is silent")
local lastFall = 1
for d = 0, 50, 0.5 do
	local f = Sfx.chirpFalloff(d, 45)
	check(f <= lastFall + 1e-12 and f >= 0 and f <= 1, "falloff never rises with distance")
	lastFall = f
end

-- Parade --------------------------------------------------------------------------------
for index = 1, 12 do
	local prev, lo, hi = nil, math.huge, -math.huge
	for i = 0, 60 * 30 do
		local p = Personality.paradePose(1000 + i / 60, index, false, out)
		check(p.hop >= 0 and p.hop <= 1.3 and math.abs(p.yaw) <= 0.55 + 1e-9 and math.abs(p.roll) <= 0.08 + 1e-9, "parade pose bounded")
		if prev then
			check(math.abs(p.yaw - prev.yaw) <= 0.02 and math.abs(p.hop - prev.hop) <= 0.16, "parade pose is continuous")
		end
		prev = {yaw = p.yaw, hop = p.hop}
		lo, hi = math.min(lo, p.yaw), math.max(hi, p.yaw)
	end
	check(lo < -0.3 and hi > 0.3, "followers look around both ways (" .. index .. ")")
	local still = Personality.paradePose(1234.5, index, true, out)
	check(still.hop == 0 and still.yaw == 0 and still.roll == 0, "reduced motion: a still parade")
end
local a1, a2 = Personality.paradePose(50, 1, false, {}), Personality.paradePose(50, 2, false, {})
check(a1.hop ~= a2.hop or a1.yaw ~= a2.yaw, "followers are not in lockstep")

-- Pen life (pure) -------------------------------------------------------------------------
local P = Personality.pen
local step = 15 / 4.6
local kinds = {play = 0, wander = 0, nap = 0, idle = 0}
for plot = 1, 6 do
	for row = 0, 2 do
		for pair = 0, 1 do
			local key = plot * 37.1 + row * 5.3 + pair * 1.7
			local seedA, seedB = plot * 13.7 + (row * 4 + pair * 2 + 1) * 2.9, plot * 13.7 + (row * 4 + pair * 2 + 2) * 2.9
			for tt = 0, 2000, 0.5 do
				local ka = Personality.penChoice(seedA, key, true, tt)
				local kb = Personality.penChoice(seedB, key, true, tt)
				check((ka == "play") == (kb == "play"), "play partners always agree")
				kinds[ka] += 1
				check(Personality.penChoice(seedA, key, false, tt) ~= "play", "no partner, no play")
			end
		end
	end
end
local total = kinds.play + kinds.wander + kinds.nap + kinds.idle
check(kinds.play / total > 0.12 and kinds.play / total < 0.32, "pairs play now and then")
check(kinds.wander / total > 0.2 and kinds.nap / total > 0.1 and kinds.idle / total > 0.15, "a varied pen day")

local function penPos(seed, key, side, wave, tt, celebrateFor, ownerYaw)
	return Personality.penPose(seed, key, side, wave, tt, step, celebrateFor, ownerYaw, {})
end
for slot = 1, 12 do
	local col, row = (slot - 1) % 4, math.floor((slot - 1) / 4)
	local side = if col % 2 == 0 then 1 else -1
	local seed, key = 13.7 + slot * 2.9, 37.1 + row * 5.3 + math.floor(col / 2) * 1.7
	local prev = nil
	local celebrateAt = 37
	for i = 0, 30 * 400 do
		local tt = 500 + i / 30
		local since = tt - celebrateAt
		if since > P.celebrateSeconds + P.celebrateBlend then celebrateAt += 41; since = tt - celebrateAt end
		local p = penPos(seed, key, side, col * 0.12 + row * 0.08, tt, if since >= 0 then since else nil, 0.7)
		check(math.sqrt(p.dx * p.dx + p.dz * p.dz) <= step * 1.0, "a pen Spark stays near its own spot")
		check(p.lift >= -0.35 and p.lift <= 1.3 and math.abs(p.roll) <= 0.5 + 1e-9 and math.abs(p.pitch) <= 0.15, "pen pose bounded")
		if prev then
			local moved = math.sqrt((p.dx - prev.dx) ^ 2 + (p.dz - prev.dz) ^ 2)
			check(moved <= 0.3, "pen Sparks never teleport (" .. string.format("%.3f", moved) .. " studs in 1/30 s)")
		end
		prev = p
	end
end
-- Play: partners circle the shared midpoint, opposite each other.
do
	local found = 0
	local seedA, seedB, key = 1.5, 4.4, 77.7
	for tt = 0, 3000, 0.25 do
		local kind, _, k = Personality.penChoice(seedA, key, true, tt)
		if kind == "play" and k > 0.5 and k < 0.8 then
			local a, b = penPos(seedA, key, 1, 0, tt, nil, 0), penPos(seedB, key, -1, 0, tt, nil, 0)
			local ax, bx = a.dx, step + b.dx -- B's slot is one step along +X
			local gap = math.sqrt((ax - bx) ^ 2 + (a.dz - b.dz) ^ 2)
			check(near(gap, 2 * step * P.playRadius, 1e-6), "playmates are a circle's width apart")
			check(near((ax + bx) / 2, step / 2, 1e-6) and near((a.dz + b.dz) / 2, 0, 1e-6), "they circle their shared midpoint")
			check(a.kind == "play" and b.kind == "play", "both report play")
			found += 1
		end
	end
	check(found > 20, "play windows found (" .. found .. ")")
end
-- Nap and wander shapes.
do
	local naps, wanders = 0, 0
	for tt = 0, 2000, 0.5 do
		local kind, _, k = Personality.penChoice(9.1, 3.3, true, tt)
		local p = penPos(9.1, 3.3, 1, 0, tt, nil, 0)
		if kind == "nap" and k > 0.5 and k < 0.8 then
			check(p.lift < -0.15 and p.roll > 0.4, "napping: lying down on its side")
			naps += 1
		elseif kind == "wander" and k > 0.4 then
			check(math.sqrt(p.dx ^ 2 + p.dz ^ 2) <= step * P.wanderRadius + 1e-9, "a wander stays inside its spot")
			wanders += 1
		end
	end
	check(naps > 10 and wanders > 10, "naps and wanders happen")
end
-- Celebration: back to its spot, facing the owner, hop wave by column.
do
	local ownerYaw = 1.1
	local mid = penPos(2.2, 5.5, 1, 0, 812.3, P.homeBlend + 0.1, ownerYaw)
	check(mid.kind == "celebrate" and near(mid.dx, 0, 1e-9) and near(mid.dz, 0, 1e-9), "celebrating: back on its spot")
	check(near(wrap(mid.yaw - ownerYaw), 0, 1e-6), "celebrating: facing the owner")
	local peak = P.hopDelay + 0.5 * P.hopSeconds
	local first = penPos(2.2, 5.5, 1, 0, 812.3, peak, ownerYaw)
	local lastCol = penPos(2.2, 5.5, 1, 0.36, 812.3, peak, ownerYaw)
	check(near(first.lift, 1.25, 1e-6) and lastCol.lift < 0.3, "the hop wave starts at the first column")
	local later = penPos(2.2, 5.5, 1, 0.36, 812.3, 0.36 + peak, ownerYaw)
	check(near(later.lift, 1.25, 1e-6), "and reaches the last column")
	local after = penPos(2.2, 5.5, 1, 0, 812.3, P.celebrateSeconds + P.celebrateBlend + 0.01, ownerYaw)
	check(after.kind ~= "celebrate", "then back to normal pen life")
	local det1, det2 = penPos(2.2, 5.5, 1, 0, 99.9, nil, 0), penPos(2.2, 5.5, 1, 0, 99.9, nil, 0)
	check(det1.dx == det2.dx and det1.yaw == det2.yaw and det1.kind == det2.kind, "pen life is deterministic")
end
check(PenView.partnerSide(1, 12) == 1 and PenView.partnerSide(2, 12) == -1 and PenView.partnerSide(3, 12) == 1
	and PenView.partnerSide(4, 12) == -1 and PenView.partnerSide(5, 5) == 0 and PenView.partnerSide(3, 3) == 0,
	"slots pair up 1-2 and 3-4 per row; the odd one out has no partner")

-------------------------------------------------------------------------------- CreatureView
local created, objects = {}, {}
local cfMeta = {}
cfMeta.__mul = function(l, r)
	return setmetatable({x = l.x, y = l.y, z = l.z, lx = l.lx, lz = l.lz, rx = l.rx + (r.rx or 0), rz = l.rz + (r.rz or 0)}, cfMeta)
end
local env = {
	Vector3 = {new = function(x, y, z) return {X = x, Y = y, Z = z} end},
	Vector2 = {new = function(x, y) return {X = x, Y = y} end},
	CFrame = {
		lookAt = function(p, q)
			local lx, lz = q.X - p.X, q.Z - p.Z
			local len = math.sqrt(lx * lx + lz * lz)
			if len > 0 then lx, lz = lx / len, lz / len end
			return setmetatable({x = p.X, y = p.Y, z = p.Z, lx = lx, lz = lz, rx = 0, rz = 0}, cfMeta)
		end,
		Angles = function(rx, _, rz) return setmetatable({rx = rx, rz = rz}, cfMeta) end,
		new = function(x, y, z) return setmetatable({x = x, y = y, z = z, lx = 1, lz = 0, rx = 0, rz = 0}, cfMeta) end,
	},
	Instance = {new = function(class)
		created[class] = (created[class] or 0) + 1
		local object = {ClassName = class}
		function object:Destroy() self.Parent = nil; self.destroyed = true end
		function object:Emit(count) self.emitted = (self.emitted or 0) + count end
		table.insert(objects, object)
		return object
	end},
	UDim2 = {fromOffset = function(x, y) return {x, y} end, fromScale = function(x, y) return {x, y} end},
	UDim = {new = function(s, o) return {s, o} end},
	Color3 = {fromRGB = function(r, g2, b) return {r, g2, b} end},
	NumberRange = {new = function(a, b) return {a, b} end},
	NumberSequence = {new = function(a, b) return {a, b} end},
	ColorSequence = {new = function(c) return {c} end},
	Enum = {Font = {GothamBlack = "GothamBlack"}, Material = {SmoothPlastic = "SmoothPlastic", Neon = "Neon"},
		PartType = {Cylinder = "Cylinder"}},
}
local folder = {Name = "SparkCreatures"}
local fxFolder = {Name = "SparkFx"}
local guiParent = {Name = "PlayerGui"}
local models, released = {}, {}
local function isBasePart(_, class) return class == "BasePart" end
local function fakeModel(id, species)
	local model = {Name = "Spark_" .. species, Parent = nil, pivots = 0}
	local attributes = {Silhouette = SILHOUETTE[species], Species = species}
	local children = {}
	local function part(name)
		local p = {Name = name, Parent = model, LocalTransparencyModifier = 0, IsA = isBasePart}
		table.insert(children, p)
		return p
	end
	model.PrimaryPart = part("Root")
	part("Body"); part("Pupil"); part("Pupil")
	function model:GetAttribute(k) return attributes[k] end
	function model:SetAttribute(k, v) attributes[k] = v end
	function model:FindFirstChild(name)
		for _, c in ipairs(children) do if c.Name == name then return c end end
		return nil
	end
	function model:GetChildren() return table.clone(children) end
	function model:IsA(class) return class == "Model" end
	function model:PivotTo(cf) self.pivots += 1; self.cf = cf end
	models[id] = model
	return model
end

local camera = {CFrame = {Position = {X = 0, Y = 12, Z = 0}}}
local reducedFlag, busyFlag = false, false
local playerAt = {X = 500, Y = 3, Z = 500}
local chirps = {}
local ids = {}
local layout = {} -- id -> {x, z, species, heading}
local speciesList = {}
for _, def in ipairs(Creatures.species) do table.insert(speciesList, def.id) end
local idCounter = 0
for gx = -15, 15, 6 do
	for gz = -15, 15, 6 do
		idCounter += 1
		layout[idCounter] = {x = gx, z = gz, species = speciesList[(idCounter - 1) % 12 + 1], heading = 0, near = true}
		table.insert(ids, idCounter)
	end
end
for i = 1, 12 do -- a far ring: full pose (inside 90 studs) but beyond the 40-stud emote radius
	idCounter += 1
	local a = i / 12 * TAU
	layout[idCounter] = {x = 60 * math.cos(a), z = 60 * math.sin(a), species = speciesList[i], heading = 0, near = false}
	table.insert(ids, idCounter)
end
local hidden = {} -- ids the "server" stopped sending (caught)

local view = CreatureView.new({folder = folder, camera = function() return camera end,
	reducedMotion = function() return reducedFlag end, quality = function() return 10 end, localUserId = 1,
	guiParent = guiParent, env = env, fxFolder = fxFolder,
	playerPosition = function() return playerAt end,
	busy = function() return busyFlag end,
	chirp = function(cue, distance, speed) table.insert(chirps, {cue = cue, distance = distance, speed = speed}) end,
	build = function(entry) return fakeModel(entry.id, entry.species) end,
	release = function(model) table.insert(released, model); model.Parent = nil end})

local now, clock = 10, 500
local nextFeed = now
local function feed()
	local entries = {}
	for _, id in ipairs(ids) do
		local l = layout[id]
		if not hidden[id] then
			table.insert(entries, {id = id, x = l.x, z = l.z, heading = l.heading, flags = 0, state = 0, species = l.species})
		end
	end
	view.ingest({arena = 1, origin = {X = 0, Y = 0, Z = 0}, clock = clock, receivedAt = now, entries = entries})
	clock += 0.1
end
local function frame(dt)
	now += dt or 1 / 30
	while nextFeed <= now + 1e-9 do feed(); nextFeed += 0.1 end
	view.render(now)
end
local function run(seconds, each)
	for _ = 1, math.floor(seconds * 30 + 0.5) do
		frame()
		if each then each() end
	end
end
local function distanceToCamera(model)
	local cf = model.cf
	local dx, dy, dz = cf.x - camera.CFrame.Position.X, cf.y - camera.CFrame.Position.Y, cf.z - camera.CFrame.Position.Z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end
local function shownIcons()
	local list = {}
	for _, o in ipairs(objects) do
		if o.ClassName == "BillboardGui" and o.Name == "CreatureEmote" and o.Enabled and o.Parent ~= nil then table.insert(list, o) end
	end
	return list
end

-- Idle emotes: capped, near the camera only, with puffs and chirps.
local maxConcurrent, farEmotes, iconMismatch = 0, 0, 0
run(90, function()
	local s = view.stats()
	maxConcurrent = math.max(maxConcurrent, s.emotes)
	check(s.budgetUsed <= 6 and s.emotes <= 6 and s.iconsShown <= 6, "never more than 6 emotes at once")
	for _, icon in ipairs(shownIcons()) do
		local model = icon.Adornee and icon.Adornee.Parent
		if not model or distanceToCamera(model) > T.emoteRadius + 1e-6 then iconMismatch += 1 end
		check(icon.AlwaysOnTop == false and icon.MaxDistance == T.emoteRadius, "pills never draw over the world, never far")
		check(icon.StudsOffset.X >= 1 and icon.StudsOffset.Y <= 3, "pills sit beside the body")
	end
	for id = #ids - 11, #ids do
		local info = view.inspect(id)
		if info and info.emote then farEmotes += 1 end
	end
end)
local s = view.stats()
check(s.records == #ids and s.tracked == #ids, "every Spark built and tracked")
check(s.emotesStarted >= 30, "idle emotes happen (" .. s.emotesStarted .. " in 90 s across 36 near Sparks)")
check(maxConcurrent >= 3 and maxConcurrent <= 6, "several at once, never more than 6 (max " .. maxConcurrent .. ")")
check(farEmotes == 0, "no emote beyond 40 studs of the camera")
check(iconMismatch == 0, "every pill belongs to a Spark within 40 studs")
check(s.puffs > 0, "sneezes and spins puff particles (" .. s.puffs .. ")")
check(s.icons <= 6 and (created.BillboardGui or 0) <= 6 and (created.TextLabel or 0) <= 6 and (created.UICorner or 0) <= 6,
	"pill pool bounded at six")
check((created.Part or 0) == 1 and (created.ParticleEmitter or 0) == 1, "one pooled puff emitter")
local emitted = 0
for _, o in ipairs(objects) do if o.ClassName == "ParticleEmitter" then emitted += o.emitted or 0 end end
check(emitted > 0 and emitted <= s.puffs * 12, "puffs are small bursts (" .. emitted .. " particles)")
check(#chirps > 0, "emotes chirp (" .. #chirps .. ")")
print(string.format("EMOTES 90 s, 36 near + 12 far Sparks: %d started, max %d at once, %d puffs (%d particles), %d chirps, %d pills built",
	s.emotesStarted, maxConcurrent, s.puffs, emitted, #chirps, s.icons))
for _, c in ipairs(chirps) do
	check(Catalog[c.cue] ~= nil and c.distance <= T.emoteRadius + 1e-6 and c.speed > 0.3 and c.speed < 3,
		"chirps use catalog voices, only from Sparks near the camera")
end
-- Exactly one PivotTo per frame per near Spark, with emotes on.
do
	local model = models[ids[8]]
	for _ = 1, 60 do
		local before = model.pivots
		frame()
		check(model.pivots == before + 1, "one PivotTo per frame per near Spark")
	end
end

-- Reduced motion: every emote stops at once, none start, poses go still, no glances.
reducedFlag = true
frame()
check(view.stats().emotes == 0 and view.stats().iconsShown == 0, "reduced motion stops every emote in the next frame")
local startedBefore = view.stats().emotesStarted
run(20)
check(view.stats().emotesStarted == startedBefore and #shownIcons() == 0, "no emote in 20 s of reduced motion")
for _, id in ipairs(ids) do
	local m = models[id]
	check(m.cf.rx == 0 and m.cf.rz == 0 and near(m.cf.lx, 1, 1e-9), "reduced motion: still pose, no glance")
end
reducedFlag = false

-- A catch preview (ctx.busy) keeps every target clean.
run(15)
busyFlag = true
frame()
check(view.stats().emotes == 0 and #shownIcons() == 0, "a catch preview stops emotes at once")
startedBefore = view.stats().emotesStarted
run(15)
check(view.stats().emotesStarted == startedBefore, "and none start while it shows")
busyFlag = false

-- Awareness: a curious Pip turns toward you and perks up.
local function find(species, nearOnly)
	for _, id in ipairs(ids) do
		local l = layout[id]
		if l.species == species and l.near == nearOnly then return id, l end
	end
	error("no " .. species)
end
local pipId, pip = find("pip", true)
check(view.inspect(pipId).temperament == "curious", "Pip Pop is curious")
playerAt = {X = pip.x, Y = 3, Z = pip.z + 8}
frame()
check(view.inspect(pipId).aware and view.inspect(pipId).reaction == "perk", "the curious Pip perks up as you arrive")
local maxY = 0
run(0.5, function() maxY = math.max(maxY, models[pipId].cf.y) end)
check(maxY - CreatureView.GroundY >= 0.4, "the perk is a visible hop (" .. string.format("%.2f", maxY - CreatureView.GroundY) .. ")")
run(1.5)
local cf = models[pipId].cf
local facing = math.atan2(cf.lz, cf.lx)
check(facing > 0.75 and view.inspect(pipId).lookYaw > 0.9, "it turned toward you (facing " .. string.format("%.2f", facing) .. " rad)")
check(view.inspect(pipId).emote == nil, "a Spark watching you does not emote")
-- The awareness hard cap: with 24 Sparks within reach, at most 16 are processed per frame.
playerAt = {X = 0, Y = 3, Z = 0}
run(2, function() check(view.stats().aware <= T.maxAwarePerFrame, "awareness capped per frame") end)
check(view.stats().aware >= 8, "and the nearest ones notice you (" .. view.stats().aware .. ")")

-- Shy Bunvolt flinches at a dash; bold Prism Prickle puffs up.
local function dashPast(id, l)
	playerAt = {X = l.x - 40, Y = 3, Z = l.z + 5}
	run(7) -- away, cooldowns over
	local reactions, minY = {}, math.huge
	for i = 0, 30 do -- 60 studs/s along a line 5 studs from it
		playerAt = {X = l.x - 15 + i * 2, Y = 3, Z = l.z + 5}
		frame()
		local info = view.inspect(id)
		if info.reaction then reactions[info.reaction] = true end
		minY = math.min(minY, models[id].cf.y)
	end
	return reactions, minY
end
local bunId, bun = find("bunvolt", true)
check(view.inspect(bunId).temperament == "shy", "Bunvolt is shy")
local reactions, minY = dashPast(bunId, bun)
check(reactions.flinch and not reactions.perk, "the shy Bunvolt flinches when you dash close")
check(minY < CreatureView.GroundY - 0.1, "it crouches (" .. string.format("%.2f", minY - CreatureView.GroundY) .. ")")
local prickleId, prickle = find("prickle", true)
check(view.inspect(prickleId).temperament == "bold", "Prism Prickle is bold")
reactions = dashPast(prickleId, prickle)
check(reactions.puff, "the bold Prickle stands tall when you dash close")
-- Walking (not dashing) past a shy Spark: a glance, no flinch.
playerAt = {X = bun.x - 40, Y = 3, Z = bun.z + 5}
run(7)
local flinched = false
for i = 0, 90 do
	playerAt = {X = bun.x - 15 + i / 3, Y = 3, Z = bun.z + 5} -- 10 studs/s
	frame()
	if view.inspect(bunId).reaction == "flinch" then flinched = true end
end
check(not flinched and view.inspect(bunId).aware, "a walking player gets a look, not a flinch")

-- Caught: a squash, an "eep!" pill and a hop turning to look at you, then gone.
local cubId, cub = find("cubloom", true)
playerAt = {X = cub.x, Y = 3, Z = cub.z - 20} -- 20 studs away along -Z
run(3)
local cubModel = models[cubId]
view.caught(cubId, now)
hidden[cubId] = true
check(view.inspect(cubId).caught and view.position(cubId) == nil, "a caught Spark is out of ring prediction at once")
check(table.find(view.ids(), cubId) == nil, "and out of the id list")
local eepShown = false
for _, icon in ipairs(shownIcons()) do
	if icon.Adornee and icon.Adornee.Parent == cubModel then eepShown = true end
end
local eepLabel = false
for _, o in ipairs(objects) do if o.ClassName == "TextLabel" and o.Text == "eep!" then eepLabel = true end end
check(eepShown and eepLabel, "the caught Spark says eep!")
local lowY, highY, pivots = math.huge, -math.huge, cubModel.pivots
local lastCf = nil
for _ = 1, 13 do -- 0.43 s
	frame()
	lowY, highY = math.min(lowY, cubModel.cf.y), math.max(highY, cubModel.cf.y)
	lastCf = cubModel.cf
end
check(cubModel.pivots - pivots == 13, "one PivotTo per frame during the reaction")
check(lowY < CreatureView.GroundY - 0.1 and highY > CreatureView.GroundY + 1.0, "squash, then a big hop")
local look = math.atan2(lastCf.lz, lastCf.lx)
check(math.abs(wrap(look - (-math.pi / 2))) < 0.25, "it ends looking at the player (" .. string.format("%.2f", look) .. ")")
run(0.2)
check(view.inspect(cubId) == nil and table.find(released, cubModel) ~= nil, "then it is released (joins the parade)")
check(view.stats().caught == 0, "no caught Spark lingers")
-- Under reduced motion a catch removes the Spark immediately, as before.
local zipId = find("ziptail", true)
reducedFlag = true
view.caught(zipId, now)
hidden[zipId] = true
check(view.inspect(zipId) == nil and table.find(released, models[zipId]) ~= nil, "reduced motion: caught Sparks leave at once")
reducedFlag = false

-- Steady state: no growth after all of that.
playerAt = {X = 500, Y = 3, Z = 500}
run(30)
local before = {records = view.stats().records, objects = #objects}
run(30)
check(view.stats().records == before.records and #objects == before.objects, "no record or instance growth in steady state")
check((created.BillboardGui or 0) <= 6 + CreatureView.BangPool, "pills (and any startle marks) stay pooled")
view.destroy()
check(view.stats().records == 0, "destroy clears the view")

-- personality = false restores the previous behaviour exactly (no pills, no puffs, no chirps).
do
	local before2 = #objects
	local quiet = CreatureView.new({folder = folder, camera = function() return camera end,
		reducedMotion = function() return false end, quality = function() return 10 end, localUserId = 1,
		guiParent = guiParent, env = env, fxFolder = fxFolder, personality = false,
		playerPosition = function() return {X = 0, Y = 3, Z = 0} end,
		chirp = function() error("no chirps with the layer off") end,
		build = function(entry) return fakeModel(entry.id + 1000, entry.species) end})
	local q = 0
	for _ = 1, 600 do
		now += 1 / 30
		if q % 3 == 0 then
			local entries = {}
			for _, id in ipairs(ids) do
				local l = layout[id]
				table.insert(entries, {id = id, x = l.x, z = l.z, heading = 0, flags = 0, state = 0, species = l.species})
			end
			quiet.ingest({arena = 1, origin = {X = 0, Y = 0, Z = 0}, clock = clock, receivedAt = now, entries = entries})
			clock += 0.1
		end
		q += 1
		quiet.render(now)
	end
	check(#objects == before2 and quiet.stats().emotesStarted == 0 and quiet.stats().aware == 0, "layer off: nothing new")
	quiet.destroy()
end

-- Cost: the same 60-Spark idle herd with the layer on and off (Luau CLI with table
-- doubles, so engine work such as PivotTo is not included; printed, not asserted).
local function bench(personalityOn)
	local herd = CreatureView.new({folder = folder, camera = function() return camera end,
		reducedMotion = function() return false end, quality = function() return 10 end, localUserId = 1,
		guiParent = guiParent, env = env, fxFolder = fxFolder, personality = personalityOn,
		playerPosition = function() return {X = 0, Y = 3, Z = 0} end, chirp = function() end,
		build = function(entry) return fakeModel(entry.id + 5000, entry.species) end})
	local entries = {}
	for i = 1, 60 do
		local a = i * 2.39996
		local r = 3 + (i % 10) * 3.4
		entries[i] = {id = i, x = r * math.cos(a), z = r * math.sin(a), heading = a, flags = 0, state = 0,
			species = speciesList[(i - 1) % 12 + 1]}
	end
	local t0, c0 = 0, 900
	local function step(i)
		t0 += 1 / 60
		if i % 6 == 0 then
			herd.ingest({arena = 1, origin = {X = 0, Y = 0, Z = 0}, clock = c0, receivedAt = t0, entries = entries})
			c0 += 0.1
		end
		herd.render(t0)
	end
	for i = 1, 240 do step(i) end
	local started = os.clock()
	for i = 1, 1800 do step(i) end
	local per = (os.clock() - started) / 1800
	herd.destroy()
	return per
end
local offA, onA = bench(false), bench(true)
local offB, onB = bench(false), bench(true)
local off, on = math.min(offA, offB), math.min(onA, onB)
print(string.format("PERF personality layer: %.1f us/frame off, %.1f us/frame on, +%.1f us/frame (+%.2f us per Spark) "
	.. "for 60 idle Sparks near the camera and player (Luau CLI, table doubles, best of 2)",
	off * 1e6, on * 1e6, (on - off) * 1e6, (on - off) * 1e6 / 60))

---------------------------------------------------------------------------------- PenView
do
	local function vec(x, y, z)
		return setmetatable({X = x, Y = y, Z = z}, {__add = function(a, b) return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end})
	end
	local penCf = {}
	penCf.__mul = function(l, r)
		return setmetatable({x = l.x, y = l.y, z = l.z, yaw = l.yaw + r.yaw, pitch = l.pitch + r.pitch, roll = l.roll + r.roll}, penCf)
	end
	local penEnv = {
		Vector3 = {new = vec},
		CFrame = {
			new = function(x, y, z) return setmetatable({x = x, y = y, z = z, yaw = 0, pitch = 0, roll = 0}, penCf) end,
			Angles = function(rx, ry, rz) return setmetatable({x = 0, y = 0, z = 0, yaw = ry, pitch = rx, roll = rz}, penCf) end,
		},
	}
	local function signal()
		local sig = {conns = {}}
		function sig:Connect(fn)
			local c = {fn = fn}
			function c:Disconnect() c.dead = true end
			table.insert(self.conns, c)
			return c
		end
		function sig:Fire(...)
			for _, c in ipairs(self.conns) do if not c.dead then c.fn(...) end end
		end
		return sig
	end
	local function fakePlayer(plot, pen)
		local attrs = {SparkPlot = plot, SparkPen = pen}
		local signals = {}
		local p = {Character = nil}
		function p:GetAttribute(k) return attrs[k] end
		function p:SetAttribute(k, v)
			attrs[k] = v
			if signals[k] then signals[k]:Fire() end
		end
		function p:GetAttributeChangedSignal(k)
			signals[k] = signals[k] or signal()
			return signals[k]
		end
		function p:stand(x, z)
			if x == nil then self.Character = nil; return end
			local root = {Position = vec(x, 3, z)}
			self.Character = {FindFirstChild = function(_, name) return if name == "HumanoidRootPart" then root else nil end}
		end
		return p
	end
	local players = {list = {}, PlayerAdded = signal(), PlayerRemoving = signal()}
	function players:GetPlayers() return self.list end
	local full = table.concat(speciesList, ",")
	local owner = fakePlayer(1, full)
	local other = fakePlayer(2, "pip,bunvolt,cubloom")
	players.list = {owner, other}
	local penModels, destroyed = {}, 0
	local penChirps = {}
	local penReduced = false
	local penCamera = {CFrame = {Position = vec(-45, 10, 100)}}
	local plaza = {plots = {{x = -45, z = 114}, {x = -27, z = 114}}, size = 15}
	local penView = PenView.new({plaza = plaza, origin = vec(0, 0, 0), ground = function() return 1 end,
		folder = {Name = "SparkPens"}, decode = function(entry) return {species = entry, r = 1} end,
		reducedMotion = function() return penReduced end, camera = function() return penCamera end,
		chirp = function(cue, distance, speed) table.insert(penChirps, {cue = cue, distance = distance, speed = speed}) end,
		players = players, env = penEnv,
		build = function(item)
			local m = {species = item.species, pivots = 0, attrs = {}}
			function m:PivotTo(c) self.pivots += 1; self.cf = c end
			function m:SetAttribute(k, v) self.attrs[k] = v end
			function m:Destroy() self.Parent = nil; destroyed += 1 end
			table.insert(penModels, m)
			return m
		end})
	check(penView.count() == 15, "both pens drawn (12 + 3)")
	local stepSize = plaza.size / 4.6
	local pnow = 100
	local function penRun(seconds, each)
		for _ = 1, math.floor(seconds * 60 + 0.5) do
			pnow += 1 / 60
			penView.step(1 / 60, pnow)
			if each then each() end
		end
	end
	local function live(m) return m.Parent ~= nil end
	local mine = {}
	for _, m in ipairs(penModels) do if m.attrs.PenBase and m.attrs.PenBase.Z == 114 + 0 or true then table.insert(mine, m) end end
	local p0 = {}
	for _, m in ipairs(penModels) do p0[m] = m.pivots end
	local maxLift, maxOff = -math.huge, 0
	penRun(120, function()
		for _, m in ipairs(penModels) do
			if live(m) and m.cf then
				local base = m.attrs.PenBase
				maxLift = math.max(maxLift, m.cf.y - base.Y)
				maxOff = math.max(maxOff, math.sqrt((m.cf.x - base.X) ^ 2 + (m.cf.z - base.Z) ^ 2))
			end
		end
	end)
	for _, m in ipairs(penModels) do
		local rate = (m.pivots - p0[m]) / 120
		check(rate >= 13 and rate <= 16, "pen Sparks move at ~15 Hz (" .. string.format("%.1f", rate) .. ")")
	end
	check(maxOff <= stepSize * 1.0 + 1e-9 and maxOff > 0.3, "pen Sparks wander, but stay on their spots (" .. string.format("%.2f", maxOff) .. ")")
	check(maxLift <= 1.3, "pen hops stay small")
	check(#penChirps == 0, "no celebration (and no chirp) without a reason")
	-- The owner walks up: a hop wave toward the owner, one chirp, then a cooldown.
	owner:stand(-45, 150)
	penRun(0.2)
	owner:stand(-45, 104)
	local hopped, facing = 0, 0
	penRun(1.2, function()
		for _, m in ipairs(penModels) do
			local base = m.attrs.PenBase
			if live(m) and base.X < -36 and m.cf.y - base.Y > 1.0 then hopped += 1 end
		end
	end)
	check(penView.debug(owner).ownerNear and hopped > 12, "the owner's pen celebrates with a hop wave (" .. hopped .. ")")
	for _, m in ipairs(penModels) do
		local base = m.attrs.PenBase
		if live(m) and base.X < -36 then
			local want = Personality.faceYaw(-45 - base.X, 104 - base.Z)
			if math.abs(wrap(m.cf.yaw - want)) < 0.05 then facing += 1 end
		end
	end
	check(facing == 12, "every Spark in it faces its owner (" .. facing .. ")")
	check(#penChirps == 1 and penChirps[1].cue == Personality.profile(speciesList[1]).chirpCue, "one happy chirp")
	local firstCelebration = penView.debug(owner).celebrateAt
	owner:stand(-45, 150); penRun(0.5); owner:stand(-45, 104); penRun(0.5)
	check(penView.debug(owner).celebrateAt == firstCelebration, "walking off and back within 10 s does not repeat it")
	-- Banking changes the pen: the new line-up celebrates.
	penRun(12)
	owner:stand(nil)
	local destroyedBefore = destroyed
	owner:SetAttribute("SparkPen", "antlume," .. full)
	check(destroyed - destroyedBefore == 12 and penView.count() == 15, "the pen is redrawn after a bank")
	check(penView.debug(owner).celebrateAt > firstCelebration, "and celebrates the bank")
	check(#penChirps == 1, "chirp waits for the next pen step")
	penRun(0.2)
	check(#penChirps == 2, "the bank celebration chirps once")
	-- Selling shrinks the pen: no party for that.
	penRun(3)
	local bankCelebration = penView.debug(owner).celebrateAt
	owner:SetAttribute("SparkPen", "pip,bunvolt,cubloom,flutter")
	check(penView.count() == 7 and penView.debug(owner).celebrateAt == bankCelebration, "a smaller pen (a sale) does not celebrate")
	owner:SetAttribute("SparkPen", "antlume," .. full)
	check(penView.count() == 15 and penView.debug(owner).celebrateAt > bankCelebration, "a bigger one does")
	penRun(3)
	-- Far pens rest: nothing beyond 90 studs of the camera moves.
	penCamera = {CFrame = {Position = vec(-45, 10, 300)}}
	local pivots = {}
	for _, m in ipairs(penModels) do if live(m) then pivots[m] = m.pivots end end
	penRun(2)
	for m, count in pairs(pivots) do check(m.pivots == count, "pens beyond 90 studs are left alone") end
	penCamera = {CFrame = {Position = vec(-45, 10, 100)}}
	-- Reduced motion: every Spark is set back on its spot once, then nothing moves.
	penReduced = true
	penRun(0.2)
	for _, m in ipairs(penModels) do
		if live(m) then
			local base = m.attrs.PenBase
			check(m.cf.x == base.X and m.cf.y == base.Y and m.cf.z == base.Z and near(m.cf.yaw, math.pi, 1e-9)
				and m.cf.pitch == 0 and m.cf.roll == 0, "reduced motion: back on its spot, facing the field")
			pivots[m] = m.pivots
		end
	end
	penRun(3)
	for _, m in ipairs(penModels) do if live(m) then check(m.pivots == pivots[m], "reduced motion: still pens") end end
	penReduced = false
	penView.destroy()
	check(penView.count() == 0, "destroy clears the pens")
end

print("PASS SparkPersonality: " .. n .. " assertions (awareness, emotes, caps, gates, caught, parade, pen life, chirp gate)")
