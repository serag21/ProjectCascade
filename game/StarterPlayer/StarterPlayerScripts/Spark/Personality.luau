-- Personality (immersion idea 4, docs/GAME1_RISK_AND_IMMERSION.md section 3): Sparks
-- notice you, show small idle emotes, react when caught, bounce in your parade and live
-- in your pen. Purely visual and client-side: the server never sees any of it, and no
-- catch, score or position depends on it.
--
-- Every function here is pure (no Roblox globals). Hot-path helpers return numbers or
-- fill a caller-owned `out` table, so per-frame callers allocate nothing.
-- CreatureView (awareness, emotes, catch), PenView (pen life) and the Client (parade)
-- call it; tests/SparkPersonality.spec.luau runs it in the Luau CLI.
--
-- Species data: design/fable/data/creatures.json `personality` blocks
--   temperament  curious (perks up, hops toward you) | shy (flinches / crouches when you
--                dash close) | bold (stands tall when rushed)
--   emotes       idle emote kinds, most likely first
--   chirp        {cue = an existing AudioCatalog voice key, speed = pitch multiplier}
local Personality = {}

local Creatures = if script
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Spark"):WaitForChild("Design"):WaitForChild("Creatures"))
	else require("../../../ReplicatedStorage/Spark/Design/Creatures")

local PI = math.pi
local TAU = math.pi * 2

Personality.tuning = {
	awareRadius = 14, -- studs from the local player: Sparks glance and turn toward you
	awareRelease = 2, -- hysteresis: "aware" ends this far past the radius
	dashRadius = 12, -- a dash this close makes shy Sparks flinch, bold ones stand tall
	dashSpeed = 36, -- planar studs/s that counts as dashing (walk 24, dash peaks 58-70)
	teleportSpeed = 160, -- faster than this between frames is a respawn, not a dash
	lookRate = 5, -- glance smoothing (1/s)
	maxAwarePerFrame = 16, -- hard cap on awareness maths per frame
	emoteRadius = 40, -- idle emotes only within this camera distance
	maxEmotes = 6, -- at most this many idle emotes (and their icons) at once
	maxEmoteStartsPerFrame = 2,
	ambleSpeed = 4.5, -- a Spark slower than this may emote while it ambles
	catchSeconds = 0.45, -- creature_spec.json animation.caught.seconds
	chirpCooldown = 2, -- per Spark (audio_events.json creatureVoices rule)
}

-- turn/moveTurn: largest glance (rad) when idle / moving. onNear: one-shot reaction when
-- you come inside the radius; onDash: when you dash close. Cooldowns in seconds.
Personality.temperaments = {
	curious = {turn = 1.25, moveTurn = 0.45, onNear = "perk", onDash = "perk", nearCooldown = 5, dashCooldown = 2.5},
	shy = {turn = 0.8, moveTurn = 0.3, onDash = "flinch", nearCooldown = 5, dashCooldown = 1.5},
	bold = {turn = 1.0, moveTurn = 0.35, onDash = "puff", nearCooldown = 5, dashCooldown = 2},
}
-- Fallback temperament from the Herd behaviour when a species has no personality block.
local BEHAVIOR_TEMPER = {clump = "curious", hopper = "shy", flock = "curious", percher = "shy", anchor = "shy",
	runner = "bold", cutter = "bold", burrower = "curious", leader = "bold", floater = "shy", blinker = "curious",
	charger = "bold"}

-- Idle emotes. icon: the short pill text beside the Spark; puffAt: progress at which a
-- small particle puff (species accent colour) bursts; chirp: voice pitch multiplier (nil =
-- silent); still: only while standing still (never while ambling).
Personality.emoteKinds = {
	stretch = {seconds = 1.6, icon = "ahh~", chirp = 0.85},
	sneeze = {seconds = 1.1, icon = "achoo!", puffAt = 0.5, puff = 10, chirp = 1.45},
	spin = {seconds = 0.9, icon = "yay!", puffAt = 0.45, puff = 6, chirp = 1.2},
	sleepy = {seconds = 2.4, icon = "zZz", still = true},
}
Personality.reactions = {
	perk = {seconds = 0.5},
	flinch = {seconds = 0.6},
	puff = {seconds = 0.6},
	eep = {seconds = 0.45, icon = "eep!"},
}

local function finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
local function num(v, default)
	return if finite(v) then v else default
end
local function clamp(v, lo, hi)
	if v < lo then return lo elseif v > hi then return hi end
	return v
end
local function smooth(u)
	u = clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end
-- Deterministic [0,1) hash (visual only; the same family CreatureView uses).
local function hash01(a, b)
	local s = math.sin(a * 12.9898 + b * 78.233) * 43758.5453
	return s - math.floor(s)
end
local function wrapAngle(a)
	return (a + PI) % TAU - PI
end
Personality.hash01 = hash01

-------------------------------------------------------------------- species data
local profiles = {}
local DEFAULT_PROFILE = {id = "", temperament = "bold", emotes = {}, emoteCount = 0, chirpSpeed = 1,
	accent = {255, 249, 231}}

-- Personality of a species (cached; built once per species, then shared and read-only).
-- Unknown ids, Legends and hazards get a calm profile with no emotes.
function Personality.profile(speciesId)
	if type(speciesId) ~= "string" then return DEFAULT_PROFILE end
	local cached = profiles[speciesId]
	if cached then return cached end
	local def = Creatures.byId[speciesId]
	local data = def and def.personality
	if type(data) ~= "table" and not (def and BEHAVIOR_TEMPER[def.behavior]) then
		profiles[speciesId] = DEFAULT_PROFILE
		return DEFAULT_PROFILE
	end
	data = if type(data) == "table" then data else {}
	local temper = data.temperament
	if not Personality.temperaments[temper] then temper = BEHAVIOR_TEMPER[def.behavior] or "bold" end
	local emotes = {}
	for _, kind in ipairs(if type(data.emotes) == "table" then data.emotes else {}) do
		if Personality.emoteKinds[kind] and #emotes < 4 then table.insert(emotes, kind) end
	end
	local chirp = if type(data.chirp) == "table" then data.chirp else {}
	local palette = def.palette or {}
	local profile = {id = speciesId, temperament = temper, emotes = emotes, emoteCount = #emotes,
		chirpCue = if type(chirp.cue) == "string" then chirp.cue else nil,
		chirpSpeed = clamp(num(chirp.speed, 1), 0.5, 2),
		accent = if type(palette.accent) == "table" then palette.accent else DEFAULT_PROFILE.accent}
	profiles[speciesId] = profile
	return profile
end

-------------------------------------------------------------------- awareness
-- 0 at/after the radius, 1 inside half of it, smooth in between.
function Personality.awareWeight(dist, radius)
	if not finite(dist) or not finite(radius) or radius <= 0 or dist >= radius then return 0 end
	return smooth((radius - dist) / (radius * 0.5))
end

-- Yaw (rad, added to the body heading) that turns a Spark toward the player.
-- rel: bearing to the player minus the body heading. A moving Spark only glances.
-- prev: the current glance; right behind the Spark it keeps turning the same way
-- instead of flicking side to side.
function Personality.glance(temperament, rel, weight, moving, prev)
	local t = Personality.temperaments[temperament] or Personality.temperaments.bold
	local limit = if moving then t.moveTurn else t.turn
	rel = wrapAngle(num(rel, 0))
	prev = num(prev, 0)
	if math.abs(rel) > 2.6 and prev ~= 0 and (rel > 0) ~= (prev > 0) then rel = -rel end
	return clamp(rel, -limit, limit) * clamp(num(weight, 0), 0, 1)
end

-- One-shot reaction to the local player, or nil. entered: you just came inside the
-- radius; dashClose: you are dashing within dashRadius; since: seconds since its last one.
function Personality.reaction(temperament, entered, dashClose, since)
	local t = Personality.temperaments[temperament] or Personality.temperaments.bold
	since = num(since, math.huge)
	if dashClose and t.onDash and since >= t.dashCooldown then return t.onDash end
	if entered and t.onNear and since >= t.nearCooldown then return t.onNear end
	return nil
end

local function zero(out)
	out.bob, out.squash, out.pitch, out.lean, out.spin = 0, 0, 0, 0, 0
	return out
end

-- Pose deltas for a reaction at progress k (0..1), added on top of the gait pose:
-- bob (studs), squash (added to 1), pitch (+ = nose down), lean, spin. All zero at
-- k <= 0 and k >= 1, so a reaction never pops.
--   perk   curious: a little hop, stretched tall, looking up at you
--   flinch shy: a quick crouch and a tremble, leaning back
--   puff   bold: rears up with its chest out
--   eep    caught: squash to 0.8, then one 1.4-stud hop stretched to 1.12
--          (design/sparkart/creature_spec.json animation.caught)
function Personality.reactionPose(kind, k, out)
	out = zero(out or {})
	k = num(k, 1)
	if k <= 0 or k >= 1 then return out end
	if kind == "perk" then
		local s = math.sin(PI * k)
		out.bob, out.squash, out.pitch = 0.55 * s, 0.1 * s, -0.14 * s
	elseif kind == "flinch" then
		local env = if k < 0.2 then smooth(k / 0.2) else smooth((1 - k) / 0.8)
		out.squash, out.pitch, out.lean = -0.2 * env, -0.12 * env, 0.08 * math.sin(k * PI * 6) * env
	elseif kind == "puff" then
		local env = if k < 0.25 then smooth(k / 0.25) else smooth((1 - k) / 0.75)
		out.bob, out.squash, out.pitch = 0.25 * env, 0.14 * env, -0.22 * env
	elseif kind == "eep" then
		if k < 0.3 then
			out.squash = -0.2 * math.sin(PI * k / 0.3)
		else
			local s = math.sin(PI * (k - 0.3) / 0.7)
			out.bob, out.squash, out.pitch = 1.4 * s, 0.12 * s, -0.15 * s
		end
	end
	return out
end

-------------------------------------------------------------------- idle emotes
-- Pose deltas for an idle emote at progress k (0..1); zero at both ends (a spin ends
-- on a whole turn, which draws the same as no turn).
--   stretch  a long stretch with the head back (a yawn)
--   sneeze   wind-up, then a forward snap with a little bounce (the puff bursts here)
--   spin     a happy hop-spin
--   sleepy   settles low and nods off twice
function Personality.emotePose(kind, k, out)
	out = zero(out or {})
	k = num(k, 1)
	if k <= 0 or k >= 1 then return out end
	if kind == "stretch" then
		local env = if k < 0.3 then smooth(k / 0.3) elseif k < 0.75 then 1 else smooth((1 - k) / 0.25)
		out.squash, out.pitch, out.bob = 0.13 * env, -0.24 * env, 0.08 * env
		out.lean = 0.05 * math.sin(TAU * k * 1.5) * env
	elseif kind == "sneeze" then
		if k < 0.45 then
			local w = smooth(k / 0.45)
			out.pitch, out.squash = -0.16 * w, 0.06 * w
		else
			local u = (k - 0.45) / 0.55
			local snap = math.sin(PI * 0.5 * math.min(1, u / 0.2))
			local fade = 1 - u
			out.pitch = (-0.16 + 0.46 * snap) * fade
			out.squash = (0.06 - 0.2 * snap) * fade
			out.bob = 0.3 * math.sin(PI * math.min(1, u / 0.5)) * fade
		end
	elseif kind == "spin" then
		local s = math.sin(PI * k)
		out.bob, out.squash, out.spin = 1.0 * s, 0.1 * s, TAU * smooth(k)
	elseif kind == "sleepy" then
		local env = if k < 0.2 then smooth(k / 0.2) elseif k > 0.85 then smooth((1 - k) / 0.15) else 1
		out.squash = -0.08 * env
		out.pitch = (0.16 + 0.1 * math.sin(TAU * k * 2.5)) * env
		out.lean = 0.05 * math.sin(TAU * k * 1.25) * env
	end
	return out
end

-- Deterministic idle-emote schedule (like CreatureView.blinkAt): time is cut into cells
-- of 9-14 s (by seed); a cell holds one emote with probability 0.55, starting at least
-- 1 s in. Returns the absolute start time (>= t) of the next emote and its index
-- 1..count (earlier kinds more likely), or (a later re-check time, 0) when none is due
-- in the next four cells. Same seed and clock, same answer.
function Personality.nextEmote(seed, t, count)
	seed, t = num(seed, 0), num(t, 0)
	if not finite(count) or count < 1 then return math.huge, 0 end
	count = math.floor(count)
	local cell = 9 + 5 * hash01(seed, 2.3)
	local shift = hash01(seed, 4.4) * cell
	local k0 = math.floor((t + shift) / cell)
	for k = k0, k0 + 3 do
		local key = seed * 0.37 + k * 1.618
		if hash01(key, 5.9) < 0.55 then
			local start = k * cell - shift + 1 + hash01(key, 7.3) * (cell - 4.5)
			if start >= t then
				local pick = hash01(key, 8.1)
				return start, math.min(count, 1 + math.floor(pick * pick * count))
			end
		end
	end
	return (k0 + 4) * cell - shift, 0
end

-- Gate for starting or keeping an idle emote. motion: 0 standing, 1 ambling slowly,
-- 2 anything else. calm: the server state is plain grazing or resting. special: a
-- Legend, golden or trial Spark, a show-off pose or a species with no emotes.
-- busy: the player is lining up a ring (catch preview): targets stay clean.
function Personality.emoteAllowed(kind, reduced, busy, motion, calm, aware, d2, radius, special)
	if reduced or busy or special or aware or not calm then return false end
	local def = Personality.emoteKinds[kind]
	if not def or motion > 1 or (def.still and motion ~= 0) then return false end
	return finite(d2) and finite(radius) and d2 <= radius * radius
end

-- Fixed-size emote budget: at most `max` owners at once; nothing allocates after new.
function Personality.newBudget(max)
	return {max = max, used = 0, owners = table.create(max, false)}
end
function Personality.acquire(budget, owner)
	for i = 1, budget.max do
		if budget.owners[i] == false then
			budget.owners[i] = owner
			budget.used += 1
			return i
		end
	end
	return nil
end
function Personality.release(budget, index, owner)
	if index ~= nil and budget.owners[index] == owner and owner ~= false then
		budget.owners[index] = false
		budget.used -= 1
	end
end

-- Where the emote pill sits relative to the Spark's feet, in camera-relative studs
-- (BillboardGui.StudsOffset): to the right of the body, below mid height, so it never
-- covers a rarity tag (bottom edge at h + 1) or the startle "!" (centred, 3.4 up).
-- Even on a 360-px-tall screen at the 40-stud emote radius, where the 24-px pill is
-- ~1.9 studs tall, its top stays under h + 1 (tests/SparkPersonality.spec.luau checks
-- every species x rarity x size). h, w: body height and width in studs.
function Personality.iconOffset(h, w)
	h, w = clamp(num(h, 3), 0.5, 40), clamp(num(w, 3), 0.5, 40)
	return w * 0.5 + 1.0, clamp(math.min(h * 0.45, h - 0.95), 0.3, 3)
end

-------------------------------------------------------------------- parade
-- A parade follower (index 1..12 behind its player): a happy bounce, a bigger hop every
-- few seconds, a waddle and an occasional look around. out.hop (studs >= 0), out.yaw
-- (rad, |.| <= 0.6, added to the player's facing), out.roll (rad, |.| <= 0.1).
-- Reduced motion: all zero.
function Personality.paradePose(now, index, reduced, out)
	out = out or {}
	now, index = num(now, 0), num(index, 1)
	if reduced then
		out.hop, out.yaw, out.roll = 0, 0, 0
		return out
	end
	local beat = math.sin(now * 6 + index)
	local hop = math.abs(beat) * 0.45
	local cycle = 4 + index % 3
	local tt = (now + index * 1.37) % cycle
	if tt < 0.4 then hop += 0.8 * math.sin(PI * tt / 0.4) end
	local g = math.sin(now * 0.55 + index * 7.31)
	out.hop = hop
	out.yaw = 0.55 * g * g * g
	out.roll = 0.08 * beat
	return out
end

-------------------------------------------------------------------- pen life
Personality.pen = {
	window = 7, -- seconds per behaviour choice
	transit = 0.3, -- first 30 % of a window: walk to this window's spot
	playChance = 0.22, -- a row pair plays together in this share of windows
	wanderRadius = 0.3, -- x slot spacing
	playRadius = 0.45, -- x slot spacing: partners circle each other at this radius
	celebrateSeconds = 2.4,
	celebrateBlend = 0.25, -- turn to the owner / hop envelope
	homeBlend = 0.8, -- trot back to the spot (no sliding faster than ~7 studs/s)
	hopDelay = 0.35, -- the hop wave starts once they are nearly home
	ownerRadius = 16, -- owner within this of the plot centre: celebrate
	ownerCooldown = 10,
	hopSeconds = 0.45, -- one hop of the celebration wave
}

-- What a pen Spark does in the window holding t: "play" (with its row partner), "nap",
-- "wander" or "idle"; plus the window index and progress k (0..1). Partners share
-- pairKey (and so the window phase), so both choose "play" together. hasPartner=false
-- never plays.
function Personality.penChoice(seed, pairKey, hasPartner, t)
	local P = Personality.pen
	seed, pairKey, t = num(seed, 0), num(pairKey, 0), num(t, 0)
	local shift = hash01(pairKey, 1.9) * P.window
	local w = math.floor((t + shift) / P.window)
	local k = (t + shift - w * P.window) / P.window
	if hasPartner and hash01(pairKey + w * 0.731, 2.7) < P.playChance then return "play", w, k end
	local r = hash01(seed + w * 0.577, 3.3)
	if r < 0.42 then return "wander", w, k elseif r < 0.64 then return "nap", w, k end
	return "idle", w, k
end

-- The spot a window ends on (offset from the slot centre): a wander target, else the
-- slot centre. Consecutive windows walk from one anchor to the next.
local function anchor(kind, seed, w, radius)
	if kind ~= "wander" then return 0, 0 end
	local key = seed + w * 0.91
	local a = TAU * hash01(key, 4.7)
	local r = radius * math.sqrt(hash01(key, 5.1))
	return r * math.cos(a), r * math.sin(a)
end
-- Model yaw (CFrame.Angles(0, yaw, 0)) that faces world direction (dx, dz): the art's
-- front is -Z.
local function faceYaw(dx, dz)
	return math.atan2(-dx, -dz)
end
Personality.faceYaw = faceYaw

-- Pose of one pen Spark at time t, relative to its slot centre. step: slot spacing
-- (studs). side: +1 when its play partner is the next slot along +X, -1 along -X, 0 none.
-- wave: its delay in the celebration hop wave (s). celebrateFor: seconds since its pen
-- started celebrating (nil = not celebrating). ownerYaw: yaw that faces the owner.
-- Base facing is yaw = pi (PenView's "face the field"). Fills out.dx, out.dz (studs),
-- out.lift (studs), out.yaw, out.pitch, out.roll (rad) and out.kind.
function Personality.penPose(seed, pairKey, side, wave, t, step, celebrateFor, ownerYaw, out)
	out = out or {}
	local P = Personality.pen
	t, step, side, wave = num(t, 0), clamp(num(step, 3), 0.5, 20), num(side, 0), num(wave, 0)
	local kind, w, k = Personality.penChoice(seed, pairKey, side ~= 0, t)
	local prevKind = Personality.penChoice(seed, pairKey, side ~= 0, t - P.window)
	local fromX, fromZ = anchor(prevKind, seed, w - 1, step * P.wanderRadius)
	local toX, toZ = anchor(kind, seed, w, step * P.wanderRadius)
	local m = smooth(k / P.transit)
	local x, z = fromX + (toX - fromX) * m, fromZ + (toZ - fromZ) * m
	local lift, pitch, roll = 0, 0, 0
	local g = math.sin(t * 0.8 + seed)
	local yaw = PI + 0.4 * g * g * g -- face the field, looking around
	local moving = k < P.transit and (math.abs(toX - fromX) + math.abs(toZ - fromZ)) > 0.05
	if moving then
		yaw = faceYaw(toX - fromX, toZ - fromZ)
		lift = 0.12 * math.abs(math.sin(t * 9))
	elseif kind == "nap" then
		local env = smooth((k - P.transit) / 0.12) * smooth((1 - k) / 0.1)
		lift = (-0.25 + 0.04 * math.sin(t * 1.7 + seed)) * env
		roll, pitch = 0.5 * env, 0.1 * env
		yaw = PI
	elseif kind == "play" then
		-- Partners circle the midpoint of their two slots, opposite each other, hopping.
		local inBlend = smooth((k - P.transit) / 0.15) * smooth((1 - k) / 0.15)
		local theta = t * 1.7 + (if side > 0 then 0 else PI)
		local cx = side * step * 0.5
		local r = step * P.playRadius
		local px, pz = cx + r * math.cos(theta), r * math.sin(theta)
		x, z = x + (px - x) * inBlend, z + (pz - z) * inBlend
		lift = 0.5 * math.abs(math.sin(t * 7 + (if side > 0 then 0 else 1.2))) * inBlend
		yaw = if inBlend > 0.01 then faceYaw(-math.sin(theta), math.cos(theta)) else yaw
	else
		-- idle (and a wander that has arrived): a little hop now and then.
		local cycle = 3.2 + hash01(seed, 6.1) * 1.5
		local tt = (t + seed) % cycle
		if tt < 0.35 then lift = 0.45 * math.sin(PI * tt / 0.35) end
	end
	if celebrateFor ~= nil and finite(celebrateFor) and celebrateFor >= 0 then
		local total = P.celebrateSeconds + P.celebrateBlend
		local hold = smooth(celebrateFor / P.celebrateBlend) * smooth((total - celebrateFor) / P.celebrateBlend)
		local home = smooth(celebrateFor / P.homeBlend) * smooth((total - celebrateFor) / P.homeBlend)
		x, z = x * (1 - home), z * (1 - home)
		pitch, roll = pitch * (1 - hold), roll * (1 - hold)
		local u = celebrateFor - P.hopDelay - wave
		local hop = 0
		if u > 0 and u < 2 * P.hopSeconds then hop = 1.25 * math.sin(PI * ((u / P.hopSeconds) % 1)) end
		lift = lift * (1 - hold) + hop * hold
		if hold > 0.01 and finite(ownerYaw) then yaw = yaw + wrapAngle(ownerYaw - yaw) * hold end
		if hold > 0.5 then kind = "celebrate" end
	end
	out.dx, out.dz, out.lift, out.yaw, out.pitch, out.roll, out.kind = x, z, lift, yaw, pitch, roll, kind
	return out
end

return Personality
