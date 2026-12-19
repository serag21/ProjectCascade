-- Client-side creature presentation from server herd snapshots (~10 Hz).
-- The server owns every position, flag and catch. This module only renders:
-- it interpolates snapshot entries ~0.1 s behind the estimated server clock and
-- layers a family gait (hop / glide / roll / walk), turn banking, blinks and a
-- pooled startle "!" on top. Nothing here is authoritative.
--
-- The pure helpers (family, pose, interpolate, blinkAt, lodRadius, seedOf) never
-- touch Roblox globals, so tests/SparkCreatureView.spec.luau runs them in the
-- Luau CLI. Roblox globals are only read inside CreatureView.new (ctx.env can
-- substitute them for offline tests).
--
-- Personality layer (immersion idea 4; pure maths in Personality.luau, specs in
-- tests/SparkPersonality.spec.luau), on unless ctx.personality == false:
--   awareness  Sparks within 14 studs of the local player glance and turn toward
--              you; curious ones perk up (a small hop), shy ones flinch when you dash
--              close, bold ones stand tall. At most 16 Sparks run this per frame.
--   emotes     seeded idle emotes (stretch, sparkle sneeze, happy spin, sleepy nod)
--              with a side pill icon and a particle puff: at most 6 at once, only
--              within 40 studs of the camera, only while calm and unaware of you,
--              never in reduced motion, never on Legends, golden or trial Sparks,
--              never while ctx.busy() (a catch preview is showing) or cinched.
--   caught     self.caught(id): a 0.45 s squash, "eep!" and hop facing you, then gone.
--   chirps     ctx.chirp(cue, distance, speed), default Sfx.shared.chirp (global 2/s).
local CreatureView = {}
local Personality = if script then require(script.Parent:WaitForChild("Personality")) else require("./Personality")
local Sfx = if script then require(script.Parent:WaitForChild("Sfx")) else require("./Sfx")
local PT = Personality.tuning

local PI = math.pi
local TAU = math.pi * 2

CreatureView.Delay = 0.1 -- render this far behind the estimated server clock (s)
CreatureView.MaxExtrapolate = 0.15 -- never run ahead of the newest snapshot by more (s)
CreatureView.MaxGap = 0.6 -- snapshots further apart than this snap instead of sliding (s)
CreatureView.GroundY = 2.2 -- server creature root height above the arena origin
CreatureView.FullRadius = 90 -- full pose within this camera distance (studs)
CreatureView.BlinkRadius = 40
CreatureView.FarInterval = 0.1 -- far / masked models: at most 10 PivotTo per second
-- Ground telegraphs, drawn into ctx.fxFolder (off without one), never colliding:
--   Antlume charge (Herd: rear 0.8 s, then a 40-stud charge that cuts ribbons):
--     while it rears (code 7) a red strip shows the charge path, cut short where
--     the ground changes layer (a cliff stops the charge). length = K.chargeDistance.
--   Starwhirl blink (0.5 s spin-up, code 7, heading = blink direction): a violet
--     strip shows the 9-stud blink (K.blinkDistance).
--   Ribbubble float (code 6, 10 studs up, drifting): a shadow disc on the ground
--     under it shows where it will come down.
CreatureView.ChargeLine = {species = "antlume", code = 7, length = 40, step = 2, maxRise = 1.5, width = 1.6,
	color = {255, 104, 84}, name = "ChargeLine"}
CreatureView.BlinkLine = {species = "starwhirl", code = 7, length = 9, step = 1, maxRise = 1.5, width = 1.1,
	color = {178, 140, 255}, name = "BlinkLine"}
CreatureView.FloatShadow = {species = "ribbubble", code = 6, radius = 2.4, color = {40, 52, 96}, name = "FloatShadow"}
CreatureView.Telegraphs = {antlume = CreatureView.ChargeLine, starwhirl = CreatureView.BlinkLine,
	ribbubble = CreatureView.FloatShadow}
-- Crownlet court leader (design: the leader's crown stands out): its crown plates
-- shine (Neon, brighter gold) while ctx.isLeader(id) says it leads. Checked with
-- the 0.25 s mask refresh; the plain look comes back if it stops leading.
CreatureView.LeaderCrown = {species = "crownlet", parts = {"CrownA", "CrownB"}, color = {255, 214, 92}}
CreatureView.DistantRadius = 250 -- beyond this (other arenas, fogged out) only 2 per second
CreatureView.DistantInterval = 0.5
CreatureView.BlendSeconds = 0.18 -- state changes cross-fade instead of popping
CreatureView.BangPool = 4
CreatureView.BangSeconds = 0.6
CreatureView.StaleSeconds = 3 -- forget model-less ids / last poses after this (s)
CreatureView.BuiltStaleSeconds = 1.0 -- client-built models leave 1 s after their id stops arriving
CreatureView.Flags = {fleeing = 1, dazed = 2, golden = 4, runner = 8, startled = 16, trial = 32}

local FLAG_FLEE, FLAG_DAZED, FLAG_RUNNER, FLAG_STARTLED, FLAG_POSING = 1, 2, 8, 16, 128
local FLAG_GOLDEN, FLAG_TRIAL = 4, 32

local FAMILY = {
	orb = "hopper", ears = "hopper", cube = "hopper",
	moth = "glider", fin = "glider", ribbon = "glider",
	shell = "roller", comet = "roller", star = "roller",
	prism = "walker", crown = "walker", antler = "walker",
}
local KNOWN_FAMILY = {hopper = true, glider = true, roller = true, walker = true}
local STARTLE_HEIGHT = {hopper = 1.2, glider = 0.9, roller = 0.7, walker = 0.8}
local BANK = {hopper = 0.05, glider = 0.14, roller = 0.08, walker = 0.06} -- lean per rad/s of turn

local function finite(n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
local function clamp(v, lo, hi)
	if v < lo then return lo elseif v > hi then return hi end
	return v
end
local function num(v, default)
	return if finite(v) then v else default
end
-- Deterministic [0,1) hash; purely visual, so platform-exact sin is not required.
local function hash01(a, b)
	local s = math.sin(a * 12.9898 + b * 78.233) * 43758.5453
	return s - math.floor(s)
end
local function wrapAngle(a) -- into [-pi, pi)
	return (a + PI) % TAU - PI
end
local function sinT(x)
	return math.sin(TAU * x)
end
local function hasFlag(flags, bit)
	return bit32.band(flags, bit) ~= 0
end

-- shape (Silhouette attribute) -> "hopper" | "glider" | "roller" | "walker".
-- Unknown shapes walk: the calmest gait never looks broken.
function CreatureView.family(shape)
	return FAMILY[shape] or "walker"
end

-- Stable numeric seed from a CreatureId (number or string).
function CreatureView.seedOf(id)
	if finite(id) then return id % 100003 end
	if type(id) == "string" then
		local h = 0
		for i = 1, math.min(#id, 32) do h = (h * 31 + string.byte(id, i)) % 100003 end
		return h
	end
	return 0
end

-- Full-pose camera radius for a quality level 1..10 (low quality trims it).
function CreatureView.lodRadius(quality)
	local q = clamp(math.floor(num(quality, 10)), 1, 10)
	return clamp(54 + q * 9, 63, CreatureView.FullRadius)
end

-- Pose for one frame. family: a family name (or a shape); t: gait clock in seconds
-- (for "startled", seconds since the startle began); speed: studs/s; state:
-- "idle" | "move" | "flee" | "dazed" | "startled"; reduced: reduced motion.
-- Returns {bob (studs, 0..1.4), squash (0.8..1.2, render as y offset / tilt
-- only), lean (side roll, + = right side down, |.|<=0.35), spin (yaw added to
-- heading; dazed 0..2pi, otherwise |.|<=0.5), pitch (+ = nose down, |.|<=0.35)}.
-- Deterministic for equal inputs. `out` (optional) is filled to avoid allocation.
function CreatureView.pose(family, t, speed, state, reduced, seed, out)
	out = out or {}
	family = FAMILY[family] or (if KNOWN_FAMILY[family] then family else "walker")
	t = num(t, 0)
	speed = math.max(0, num(speed, 0))
	local ph = hash01(num(seed, 0), 0.5)
	if reduced then
		out.bob, out.squash, out.lean, out.pitch = 0, 1, 0, 0
		out.spin = if state == "dazed" then ((t * 0.12 + ph) % 1) * TAU else 0
		return out
	end
	local m = clamp(speed / 16, 0, 1)
	local bob, squash, lean, pitch, spin = 0, 1, 0, 0, 0
	if state == "dazed" then
		-- Precessing dizzy wobble plus a slow in-place twirl.
		local w = t * 0.9 + ph
		bob = 0.06 + 0.05 * (0.5 + 0.5 * sinT(w * 2))
		squash = 0.95 + 0.03 * sinT(w * 2)
		lean = 0.18 * sinT(w)
		pitch = 0.12 * sinT(w + 0.25)
		spin = ((t * 0.35 + ph) % 1) * TAU
	elseif state == "startled" then
		-- Quick alarmed hops (first hop starts on the ground at t=0), reared back.
		local u = (t / 0.55) % 1
		local s = math.sin(PI * u)
		bob = STARTLE_HEIGHT[family] * s
		squash = 0.86 + 0.3 * s
		lean = 0.05 * sinT(t * 7)
		pitch = -0.12 - 0.06 * s
	else
		local flee = state == "flee"
		local e = if flee then math.min(1, m + 0.3) else m
		local amp = if flee then 1.2 else 1
		local surge = if flee then 0.06 else 0
		if family == "hopper" then
			-- Bouncy hops: squash on landing, stretch in the air, waddle per hop.
			local u = (t * 2.2 + ph) % 1
			local s = math.sin(PI * u)
			bob = (0.07 + 0.5 * e) * amp * s
			local k = 0.04 + 0.1 * e
			squash = 1 - k * (1 - s) ^ 3 + 0.6 * k * s
			lean = (0.03 + 0.05 * e) * sinT(t * 1.1 + ph)
			pitch = e * (0.1 + 0.07 * (1 - 2 * s)) + surge
		elseif family == "glider" then
			-- Floaty hover with a wingbeat pulse and lazy banking sway.
			local w = t * 0.9 + ph
			bob = 0.22 + (0.18 + 0.14 * e) * (0.5 + 0.5 * sinT(w))
			squash = 1 + (0.03 + 0.02 * e) * sinT(w * 2.5)
			lean = (0.08 + 0.1 * e) * amp * sinT(w * 0.5)
			pitch = 0.14 * e + 0.03 * sinT(w + 0.3) + surge
		elseif family == "roller" then
			-- Low skating bumps, forward rock with speed and a little yaw wiggle.
			local w = t * 3 + ph
			bob = 0.03 + (0.03 + 0.13 * e) * amp * math.abs(math.sin(PI * w))
			squash = 1 - (0.02 + 0.06 * e) * math.abs(math.cos(PI * w))
			lean = (0.03 + 0.05 * e) * sinT(t * 0.7 + ph)
			pitch = 0.2 * e + 0.04 * sinT(t * 0.8 + ph) + surge
			spin = (0.05 + 0.1 * e) * sinT(t * 0.9 + ph)
		else
			-- Stately two-step stride: bob per step, sway toward the planted foot.
			local u = (t * 1.8 + ph) % 1
			local s = math.abs(math.sin(TAU * u))
			bob = (0.03 + 0.17 * e) * amp * s
			squash = 1 - (0.01 + 0.05 * e) * (1 - s) + 0.015 * (1 - e) * sinT(t * 0.35 + ph)
			lean = (0.04 + 0.08 * e) * math.sin(TAU * u)
			pitch = 0.09 * e + surge
		end
		if state == "idle" then
			-- Idle creatures glance around: dwell forward, quick-ish looks aside.
			local g = sinT(t * 0.13 + ph)
			spin += 0.3 * (1 - m) * g * g * g
		end
	end
	out.bob = clamp(bob, 0, 1.4)
	out.squash = clamp(squash, 0.8, 1.2)
	out.lean = clamp(lean, -0.35, 0.35)
	out.pitch = clamp(pitch, -0.35, 0.35)
	out.spin = if state == "dazed" then clamp(spin, 0, TAU) else clamp(spin, -0.5, 0.5)
	return out
end

-- Snapshot entries {id, x, z, heading, flags}. alpha 0 = a, 1 = b; alpha is
-- clamped to [0, 4]; above 1 positions extrapolate linearly while heading may
-- turn at most 0.5 rad past b. Heading takes the shortest arc. id/flags from b.
function CreatureView.interpolate(a, b, alpha, out)
	out = out or {}
	alpha = if finite(alpha) then clamp(alpha, 0, 4) else 1
	local ax, az = num(a.x, 0), num(a.z, 0)
	local bx, bz = num(b.x, ax), num(b.z, az)
	local ah = num(a.heading, 0)
	local bh = num(b.heading, ah)
	local d = wrapAngle(bh - ah)
	out.id = b.id
	out.x = ax + (bx - ax) * alpha
	out.z = az + (bz - az) * alpha
	out.heading = wrapAngle(if alpha <= 1 then ah + d * alpha else bh + clamp(d * (alpha - 1), -0.5, 0.5))
	out.flags = b.flags
	out.height = num(a.height, 0) + (num(b.height, 0) - num(a.height, 0)) * clamp(alpha, 0, 1)
	out.state = b.state
	return out
end

-- ~0.12 s blinks. Time is cut into 4-5 s cells (by seed); each cell holds one
-- blink starting 1-2 s in, so gaps land between ~3 and ~6 s; 15% of cells add a
-- quick double blink. Duty cycle is about 3%.
function CreatureView.blinkAt(seed, t)
	if not finite(t) then return false end
	seed = num(seed, 0)
	local cell = 4 + hash01(seed, 1.7)
	local shifted = t + hash01(seed, 3.1) * cell
	local k = math.floor(shifted / cell)
	local u = shifted - k * cell
	local key = seed + k * 0.618
	local start = 1 + hash01(key, 5.3)
	if u >= start and u < start + 0.12 then return true end
	if hash01(key, 9.7) > 0.85 then
		local second = start + 0.26
		return u >= second and u < second + 0.1
	end
	return false
end

-- ctx = {folder=Folder of creature Models, camera=fn()->Camera?, reducedMotion=fn()->bool,
--   quality=fn()->1..10, localUserId=number, guiParent=Instance? (PlayerGui recommended;
--   defaults to the camera), env=table? (offline test doubles for Roblox globals)}
-- Personality options: personality=false turns the layer off; playerPosition=fn()->Vector3?
--   (default: the local character's HumanoidRootPart; none under ctx.env); dashing=fn()->bool
--   (default: the local player moves faster than PT.dashSpeed); busy=fn()->bool (a catch
--   preview is showing: no emotes); chirp=fn(cue, distance, speed) (default Sfx.shared.chirp).
function CreatureView.new(ctx)
	-- Calls stay spelled api.Instance.new / api.Enum.<Type>.<Item> so the API
	-- name checkers still validate them; ctx.env swaps in offline doubles.
	local api = ctx.env or {Vector3 = Vector3, CFrame = CFrame, Instance = Instance, UDim2 = UDim2, UDim = UDim,
		Color3 = Color3, Enum = Enum, Vector2 = Vector2, NumberRange = NumberRange, NumberSequence = NumberSequence,
		ColorSequence = ColorSequence}
	local newVector3, lookAt, angles = api.Vector3.new, api.CFrame.lookAt, api.CFrame.Angles

	local self = {}
	local creatures = {} -- CreatureId -> record (snapshot slots + render state)
	local byModel = {} -- Model -> record
	local pending = {} -- Model without a CreatureId yet -> next retry time
	local ghostCf, ghostAt = {}, {} -- last rendered CFrame of recently removed ids
	local slots = {} -- startle "!" pool, at most BangPool entries
	local scratch, poseOut, deltaOut = {}, {}, {}
	local offset = nil -- smoothed (local receive time - server clock)
	local lastNow = nil
	local destroyed = false
	local bangsCreated = 0

	-- Personality layer state: a fixed emote budget, its lazily built pill icons (one per
	-- budget slot) and one pooled particle puff. Nothing here grows with the herd.
	local personality = ctx.personality ~= false
	local budget = Personality.newBudget(PT.maxEmotes)
	local icons = {} -- [budget slot] = {gui, label}
	local iconsCreated, puffHost, puffEmitter, puffs, emotesStarted = 0, nil, nil, 0, 0
	local puffColors = {} -- species -> ColorSequence (built once per species)
	local playerPosition = ctx.playerPosition
	if playerPosition == nil and personality and ctx.env == nil then
		local Players = game:GetService("Players")
		local rootPart = nil
		playerPosition = function()
			if rootPart == nil or rootPart.Parent == nil then
				local character = Players.LocalPlayer and Players.LocalPlayer.Character
				rootPart = character and character:FindFirstChild("HumanoidRootPart")
			end
			return rootPart and rootPart.Position
		end
	end
	local chirpFn = ctx.chirp
	if chirpFn == nil and ctx.env == nil then
		chirpFn = function(cue, distance, speed)
			local shared = Sfx.shared
			if shared and shared.chirp then shared.chirp(cue, distance, speed) end
		end
	end

	local function slot(x, z, heading, flags, clock, at)
		return {x = x, z = z, heading = heading, flags = flags, clock = clock, at = at, height = 0, state = 0}
	end
	local function newRecord(id, now)
		return {
			id = id, seed = CreatureView.seedOf(id), ready = false,
			a = slot(0, 0, 0, 0, 0, 0), b = slot(0, 0, 0, 0, 0, 0),
			origin = nil, lastSeen = now, rawSpeed = 0, rawTurn = 0,
			model = nil, root = nil, body = nil, eyes = nil, family = "walker",
			speed = 0, turn = 0, gait = 0, state = nil, wasFull = false, reducedWas = false,
			pb = 0, ps = 1, pl = 0, psp = 0, pp = 0, fb = 0, fs = 1, fl = 0, fsp = 0, fp = 0,
			blendAt = -math.huge, nextFar = 0, maskAt = 0, masked = false, blinking = false,
			lastFlags = 0, startleAt = 0, cf = nil,
			-- personality: glance, one-shot reaction, idle emote, catch reaction, chirp
			persona = nil, legend = false, lookYaw = 0, aware = false, reactKind = nil, reactAt = -math.huge,
			emoteNext = nil, emoteIndex = 0, emoteSlot = nil, emoteName = nil, emoteAt = 0, emotePuffed = false,
			caughtAt = nil, caughtHeading = 0, chirpAt = -math.huge, iconModel = nil, iconX = 0, iconY = 0,
		}
	end

	local function maskPart(rec)
		return rec.body or rec.root
	end
	-- Masked = another player's private starter (Client.watchStarter sets LTM=1).
	local function isMasked(rec)
		local owner = rec.model:GetAttribute("StarterOwnerId")
		if owner ~= nil and owner ~= ctx.localUserId then return true end
		local part = maskPart(rec)
		return part ~= nil and part.LocalTransparencyModifier >= 0.99
	end
	local function setEyes(rec, on)
		-- Never write over the starter mask: re-check right before every write.
		local part = maskPart(rec)
		if part ~= nil and part.LocalTransparencyModifier >= 0.99 then
			rec.masked = true
			return
		end
		local value = if on then 1 else 0
		for _, eye in ipairs(rec.eyes) do
			if eye.Parent ~= nil then eye.LocalTransparencyModifier = value end
		end
		rec.blinking = on
	end

	local function hideSlot(entry)
		entry.rec = nil
		entry.gui.Enabled = false
		entry.gui.Adornee = nil
	end
	local function makeSlot(parent)
		local gui = api.Instance.new("BillboardGui")
		gui.Name = "CreatureStartle"
		gui.Size = api.UDim2.fromOffset(30, 30)
		gui.StudsOffset = newVector3(0, 3.4, 0)
		gui.AlwaysOnTop = true
		gui.LightInfluence = 0
		gui.MaxDistance = CreatureView.FullRadius
		gui.ResetOnSpawn = false
		gui.Enabled = false
		local label = api.Instance.new("TextLabel")
		label.Name = "Bang"
		label.Size = api.UDim2.fromScale(1, 1)
		label.BackgroundColor3 = api.Color3.fromRGB(255, 219, 90)
		label.BackgroundTransparency = 0
		label.BorderSizePixel = 0
		label.Text = "!"
		label.TextScaled = true
		label.Font = api.Enum.Font.GothamBlack
		label.TextColor3 = api.Color3.fromRGB(28, 35, 66)
		label.Parent = gui
		local corner = api.Instance.new("UICorner")
		corner.CornerRadius = api.UDim.new(0.5, 0)
		corner.Parent = label
		gui.Parent = parent
		bangsCreated += 1
		return {gui = gui, rec = nil, start = 0}
	end
	local function showBang(rec, now)
		if rec.root == nil then return end
		local pick = nil
		for _, entry in ipairs(slots) do
			if entry.rec == rec then pick = entry; break end
		end
		if not pick then
			for _, entry in ipairs(slots) do
				if entry.rec == nil then pick = entry; break end
			end
		end
		local parent = ctx.guiParent or (ctx.camera and ctx.camera())
		if not pick and #slots < CreatureView.BangPool then
			if parent == nil then return end
			pick = makeSlot(parent)
			table.insert(slots, pick)
		end
		if not pick then
			pick = slots[1]
			for _, entry in ipairs(slots) do
				if entry.start < pick.start then pick = entry end
			end
		end
		-- A replaced camera destroys its children; rebuild that slot in place.
		if pick.gui.Parent == nil then
			if parent == nil then return end
			pcall(pick.gui.Destroy, pick.gui)
			local index = table.find(slots, pick)
			pick = makeSlot(parent)
			if index then slots[index] = pick end
		end
		pick.rec = rec
		pick.start = now
		pick.gui.Adornee = rec.root
		pick.gui.Size = api.UDim2.fromOffset(18, 18)
		pick.gui.StudsOffset = newVector3(0, 3.4, 0)
		pick.gui.Enabled = true
	end

	-- Emote pill: a small rounded label beside the Spark (Personality.iconOffset), not
	-- always-on-top (a nearer Spark or the catch-preview glow draws over it), hidden
	-- beyond the emote radius. One per budget slot, built on first use.
	local function makeIcon(parent)
		local gui = api.Instance.new("BillboardGui")
		gui.Name = "CreatureEmote"
		gui.Size = api.UDim2.fromOffset(58, 24)
		gui.SizeOffset = api.Vector2.new(0.5, 0) -- grows rightward from its anchor
		gui.AlwaysOnTop = false
		gui.LightInfluence = 0
		gui.MaxDistance = PT.emoteRadius
		gui.ResetOnSpawn = false
		gui.Enabled = false
		local label = api.Instance.new("TextLabel")
		label.Name = "Emote"
		label.Size = api.UDim2.fromScale(1, 1)
		label.BackgroundColor3 = api.Color3.fromRGB(255, 249, 231)
		label.BackgroundTransparency = 0.1
		label.BorderSizePixel = 0
		label.Text = ""
		label.TextScaled = true
		label.Font = api.Enum.Font.GothamBlack
		label.TextColor3 = api.Color3.fromRGB(28, 35, 66)
		label.Parent = gui
		local corner = api.Instance.new("UICorner")
		corner.CornerRadius = api.UDim.new(0.5, 0)
		corner.Parent = label
		gui.Parent = parent
		iconsCreated += 1
		return {gui = gui, label = label, rec = nil}
	end
	-- Body size for the pill position, once per model: the rarity tag's own offset when
	-- there is one (it sits at art height + 1), else the model extents.
	local function placeIcon(rec)
		if rec.iconModel == rec.model then return end
		rec.iconModel = rec.model
		local h, w = 3, 3
		local ok, size = pcall(function() return rec.model:GetExtentsSize() end)
		if ok and typeof(size) == "Vector3" then h, w = size.Y, math.max(size.X, size.Z) end
		local okTag, tag = pcall(function() return rec.model:FindFirstChild("RarityTag", true) end)
		if okTag and tag ~= nil and typeof(tag.StudsOffset) == "Vector3" then h = math.min(h, tag.StudsOffset.Y - 1) end
		rec.iconX, rec.iconY = Personality.iconOffset(h, w)
	end
	local function hideIcon(index)
		local icon = icons[index]
		if icon then
			icon.rec = nil
			icon.gui.Enabled = false
			icon.gui.Adornee = nil
		end
	end
	local function showIcon(index, rec, text, now)
		local parent = ctx.guiParent or (ctx.camera and ctx.camera())
		local icon = icons[index]
		if icon and icon.gui.Parent == nil then
			pcall(icon.gui.Destroy, icon.gui) -- a replaced camera destroyed it
			icon = nil
		end
		if not icon then
			if parent == nil or rec.root == nil then return end
			icon = makeIcon(parent)
			icons[index] = icon
		end
		placeIcon(rec)
		icon.rec = rec
		icon.start, icon.full = now, false
		icon.label.Text = text
		icon.gui.Adornee = rec.root
		icon.gui.StudsOffset = newVector3(rec.iconX, rec.iconY, 0)
		icon.gui.Size = api.UDim2.fromOffset(40, 17)
		icon.gui.Enabled = true
	end
	local function stopEmote(rec)
		local index = rec.emoteSlot
		if index == nil then return end
		rec.emoteSlot, rec.emoteName = nil, nil
		if icons[index] and icons[index].rec == rec then hideIcon(index) end
		Personality.release(budget, index, rec)
	end
	local function chirp(rec, speed, d2, now)
		local persona = rec.persona
		if chirpFn == nil or speed == nil or persona == nil or persona.chirpCue == nil then return end
		if now - rec.chirpAt < PT.chirpCooldown then return end
		rec.chirpAt = now
		chirpFn(persona.chirpCue, math.sqrt(d2), persona.chirpSpeed * speed)
	end
	-- One pooled particle burst in the species accent colour (needs ctx.fxFolder).
	local function puff(rec, cf, count)
		if ctx.fxFolder == nil or count <= 0 then return end
		if puffHost == nil then
			puffHost = api.Instance.new("Part")
			puffHost.Name = "EmotePuff"
			puffHost.Anchored, puffHost.CanCollide, puffHost.CanTouch, puffHost.CanQuery = true, false, false, false
			puffHost.CastShadow = false
			puffHost.Transparency = 1
			puffHost.Size = newVector3(0.2, 0.2, 0.2)
			puffEmitter = api.Instance.new("ParticleEmitter")
			puffEmitter.Name = "Puff"
			puffEmitter.Enabled = false
			puffEmitter.Rate = 0
			puffEmitter.Lifetime = api.NumberRange.new(0.35, 0.6)
			puffEmitter.Speed = api.NumberRange.new(2.5, 5)
			puffEmitter.SpreadAngle = api.Vector2.new(70, 70)
			puffEmitter.Size = api.NumberSequence.new(0.45, 0)
			puffEmitter.LightEmission = 0.7
			puffEmitter.Parent = puffHost
			puffHost.Parent = ctx.fxFolder
		end
		local species = rec.species or ""
		local colors = puffColors[species]
		if colors == nil then
			local rgb = rec.persona.accent
			colors = api.ColorSequence.new(api.Color3.fromRGB(rgb[1], rgb[2], rgb[3]))
			puffColors[species] = colors
		end
		puffEmitter.Color = colors
		puffHost.CFrame = cf * api.CFrame.new(0, 1.2, -0.8) -- at the face
		puffEmitter:Emit(math.min(count, 12))
		puffs += 1
	end
	local function startEmote(rec, kindName, now, d2)
		local kind = Personality.emoteKinds[kindName]
		local index = kind and Personality.acquire(budget, rec)
		if index == nil then return false end
		rec.emoteSlot, rec.emoteName, rec.emoteAt, rec.emotePuffed = index, kindName, now, false
		emotesStarted += 1
		showIcon(index, rec, kind.icon, now)
		chirp(rec, kind.chirp, d2, now)
		return true
	end

	local function unbind(rec, now)
		local model = rec.model
		if model == nil then return end
		stopEmote(rec)
		if rec.blinking and not rec.masked then setEyes(rec, false) end
		for _, entry in ipairs(slots) do
			if entry.rec == rec then hideSlot(entry) end
		end
		if rec.cf ~= nil then ghostCf[rec.id] = rec.cf; ghostAt[rec.id] = now end
		byModel[model] = nil
		if rec.chargeLine then rec.chargeLine:Destroy(); rec.chargeLine = nil end
		rec.leader, rec.crownWas = nil, nil
		rec.model, rec.root, rec.body, rec.eyes = nil, nil, nil, nil
		rec.blinking, rec.wasFull, rec.masked = false, false, false
		rec.lastSeen = math.max(rec.lastSeen, now)
	end
	local function bind(rec, model)
		local eyes = {}
		for _, item in ipairs(model:GetChildren()) do
			local name = item.Name
			if (name == "EyeWhite" or name == "Pupil" or name == "EyeGlint") and item:IsA("BasePart") then
				table.insert(eyes, item)
			end
		end
		rec.model = model
		rec.root = model.PrimaryPart or model:FindFirstChild("Root")
		rec.body = model:FindFirstChild("Body")
		rec.eyes = eyes
		rec.family = CreatureView.family(model:GetAttribute("Silhouette"))
		rec.species = model:GetAttribute("Species") or string.match(tostring(model.Name), "^Spark_(.+)$")
		-- Rarity (C3): Mythic/Secret hover; Legendary+ have a show-off flourish;
		-- ctx.fxOf returns the RarityFx state animated after each full PivotTo.
		rec.hover = tonumber(model:GetAttribute("Hover")) or 0
		rec.flourish = model:GetAttribute("Flourish")
		rec.fx = if ctx.fxOf then ctx.fxOf(model) else nil
		rec.wasFull, rec.blinking, rec.masked = false, false, false
		rec.nextFar, rec.maskAt = 0, 0
		rec.persona = Personality.profile(rec.species)
		rec.legend = model:GetAttribute("Legend") ~= nil
		rec.emoteNext, rec.lookYaw, rec.aware, rec.reactKind = nil, 0, false, nil
		byModel[model] = rec
	end

	-- snapshot = {arena, origin=Vector3, clock=server seconds, receivedAt=os.clock(),
	--   entries={{id, x, z, heading, flags}, ...}} (x/z arena-relative studs).
	function self.ingest(snapshot)
		if destroyed or type(snapshot) ~= "table" or type(snapshot.entries) ~= "table" then return end
		local origin = snapshot.origin
		if typeof(origin) ~= "Vector3" and type(origin) ~= "table" then return end
		local received = num(snapshot.receivedAt, lastNow or os.clock())
		local clock = snapshot.clock
		if finite(clock) then
			-- Lowest-latency samples win quickly; latency increases are adopted slowly.
			local sample = received - clock
			if offset == nil or math.abs(sample - offset) > 1 then
				offset = sample
			elseif sample < offset then
				offset += (sample - offset) * 0.5
			else
				offset += (sample - offset) * 0.05
			end
		else
			offset = offset or 0
			clock = received - offset
		end
		local entries = snapshot.entries
		for index = 1, math.min(#entries, 512) do
			local entry = entries[index]
			local id = if type(entry) == "table" then entry.id else nil
			if (finite(id) or type(id) == "string") and finite(entry.x) and finite(entry.z) then
				local rec = creatures[id]
				if not rec then
					rec = newRecord(id, received)
					creatures[id] = rec
				end
				local b = rec.b
				-- Ignore duplicates / out-of-order packets; a big backwards jump is a reset.
				if not rec.ready or clock > b.clock or clock < b.clock - 1 then
					local backwards = rec.ready and clock < b.clock
					rec.a, rec.b = b, rec.a
					local a = rec.a
					b = rec.b
					b.x, b.z = entry.x, entry.z
					b.heading = num(entry.heading, a.heading)
					b.flags = if finite(entry.flags) then clamp(math.floor(entry.flags), 0, 2 ^ 30) else 0
					b.height = num(entry.height, 0)
					b.state = if finite(entry.state) then entry.state else 0
					b.clock, b.at = clock, received
					local span = clock - a.clock
					local dx, dz = b.x - a.x, b.z - a.z
					local distance = math.sqrt(dx * dx + dz * dz)
					if not rec.ready or backwards or rec.origin ~= origin or span > CreatureView.MaxGap
						or span <= 0 or distance > math.max(8, 60 * span) then
						-- First sighting, long gap, arena change or teleport: snap, don't slide.
						a.x, a.z, a.heading, a.flags, a.clock, a.at = b.x, b.z, b.heading, b.flags, b.clock, b.at
						a.height, a.state = b.height, b.state
						rec.rawSpeed, rec.rawTurn = 0, 0
					else
						rec.rawSpeed = distance / span
						rec.rawTurn = wrapAngle(b.heading - a.heading) / span
					end
					rec.origin = origin
					rec.ready = true
				end
				rec.lastSeen = math.max(rec.lastSeen, received)
				-- HerdNet v2: the client builds the model the first time it sees an id.
				if rec.model == nil and ctx.build and not rec.removed then
					local model = ctx.build(entry)
					if model then
						model:SetAttribute("CreatureId", id)
						model.Parent = ctx.folder
						bind(rec, model)
						rec.built = true
					end
				end
			end
		end
	end

	-- Remove a client-built creature now (e.g. listed in a Loop result).
	function self.remove(id)
		local rec = creatures[id]
		if not rec then return end
		rec.removed = true
		local model = rec.model
		if model then
			unbind(rec, lastNow or 0)
			if rec.built and ctx.release then ctx.release(model) end
		end
		creatures[id] = nil
	end
	-- Caught by the local player's ring (server-confirmed): a 0.45 s squash, "eep!" and
	-- hop that turns to look at you, then the model goes (as remove). Reduced motion, the
	-- layer off, a masked starter or a never-drawn model: removed at once, as before.
	function self.caught(id, now)
		local rec = creatures[id]
		if not rec then return end
		now = num(now, lastNow or 0)
		if not personality or rec.model == nil or rec.drawn == nil or rec.masked or rec.origin == nil
			or (ctx.reducedMotion ~= nil and ctx.reducedMotion() == true) then
			self.remove(id)
			return
		end
		if rec.caughtAt then return end
		stopEmote(rec)
		rec.caughtAt, rec.caughtHeading = now, rec.drawn.heading or 0
		rec.removed, rec.cinchedUntil, rec.reactKind = true, nil, nil
		local index = Personality.acquire(budget, rec)
		if index then
			rec.emoteSlot, rec.emoteName = index, nil
			showIcon(index, rec, Personality.reactions.eep.icon, now)
		end
	end
	-- "Nope" hop (0.35 s) for a creature that escaped a ring: makes the miss legible.
	function self.nope(id, now)
		local rec = creatures[id]
		if rec then rec.nopeAt = now; rec.cinchedUntil = nil; stopEmote(rec) end
	end
	-- Freeze a creature in its cinched pose until the server result (or 0.8 s).
	function self.cinch(id, untilT)
		local rec = creatures[id]
		if rec then rec.cinchedUntil = untilT end
	end
	-- Rendered arena-relative position of an id (for client-side prediction). A Spark
	-- playing its caught reaction is already gone as far as rings are concerned.
	function self.position(id)
		local rec = creatures[id]
		if not rec or not rec.ready or not rec.drawn or rec.caughtAt then return nil end
		return rec.drawn.x, rec.drawn.z, rec.drawn.state
	end
	function self.modelOf(id)
		local rec = creatures[id]
		return rec and rec.model
	end
	function self.ids()
		local out = {}
		for id, rec in pairs(creatures) do if rec.ready and rec.model and not rec.caughtAt then table.insert(out, id) end end
		return out
	end

	function self.track(model)
		if destroyed or model == nil or byModel[model] or pending[model] or not model:IsA("Model") then return end
		local id = model:GetAttribute("CreatureId")
		if id == nil then
			pending[model] = 0 -- retried from render until the attribute replicates
			return
		end
		local rec = creatures[id]
		if not rec then
			rec = newRecord(id, lastNow or 0) -- caller time base only (render/ingest)
			creatures[id] = rec
		end
		if rec.model ~= nil and rec.model ~= model then unbind(rec, lastNow or 0) end
		bind(rec, model)
	end

	function self.untrack(model)
		if model == nil then return end
		pending[model] = nil
		local rec = byModel[model]
		if rec then unbind(rec, lastNow or 0) end
	end

	-- CFrame last rendered for a CreatureId (or tracked Model); also briefly
	-- after the model is removed, so catch effects can start from what was seen.
	function self.lastPose(key)
		local rec = creatures[key] or byModel[key]
		if rec and rec.cf ~= nil then return rec.cf end
		return ghostCf[key]
	end

	-- How far a burrowed (code 14) creature sinks: from the model's height, once
	-- per model (the fin is about the top half).
	local function sinkDepth(rec)
		if rec.sinkModel ~= rec.model then
			rec.sinkModel = rec.model
			local ok, size = pcall(function() return rec.model:GetExtentsSize() end)
			rec.sinkDepth = if ok and typeof(size) == "Vector3" then clamp(size.Y * 0.47, 1.2, 4) else 2.4
		end
		return rec.sinkDepth or 2.4
	end

	local function setLeader(rec, on)
		if rec.leader == on or rec.model == nil then return end
		rec.leader = on
		local K = CreatureView.LeaderCrown
		rec.crownWas = rec.crownWas or {}
		for _, name in ipairs(K.parts) do
			local p = rec.model:FindFirstChild(name, true)
			if p ~= nil and p:IsA("BasePart") then
				if on then
					rec.crownWas[name] = rec.crownWas[name] or {material = p.Material, color = p.Color}
					p.Material = api.Enum.Material.Neon
					p.Color = api.Color3.fromRGB(K.color[1], K.color[2], K.color[3])
				elseif rec.crownWas[name] then
					p.Material, p.Color = rec.crownWas[name].material, rec.crownWas[name].color
				end
			end
		end
	end

	local function telegraph(rec, e, origin, K)
		local part = rec.chargeLine
		if e.state ~= K.code or ctx.fxFolder == nil then
			if part and part.Transparency < 1 then part.Transparency = 1 end
			return
		end
		local g0 = if ctx.groundAt then ctx.groundAt(e.x, e.z) else CreatureView.GroundY
		if not part then
			part = api.Instance.new("Part")
			part.Name = K.name
			part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery, part.CastShadow = true, false, false, false, false
			part.Material = api.Enum.Material.SmoothPlastic
			part.Color = api.Color3.fromRGB(K.color[1], K.color[2], K.color[3])
			if K.radius then part.Shape = api.Enum.PartType.Cylinder end
			part.Parent = ctx.fxFolder
			rec.chargeLine = part
		end
		if K.radius then
			-- A flat disc: Roblox cylinders run along X, so stand X up.
			part.Size = newVector3(0.1, K.radius * 2, K.radius * 2)
			part.CFrame = api.CFrame.new(origin.X + e.x, origin.Y + g0 + 0.06, origin.Z + e.z) * angles(0, 0, math.pi / 2)
			part.Transparency = 0.45
			return
		end
		local hx, hz = math.cos(e.heading), math.sin(e.heading)
		local length = K.length
		if ctx.groundAt then
			for d = K.step, K.length, K.step do
				if math.abs(ctx.groundAt(e.x + hx * d, e.z + hz * d) - g0) > K.maxRise then length = d - K.step; break end
			end
		end
		length = math.max(length, K.step)
		part.Size = newVector3(K.width, 0.12, length)
		local mid = newVector3(origin.X + e.x + hx * length / 2, origin.Y + g0 + 0.08, origin.Z + e.z + hz * length / 2)
		part.CFrame = lookAt(mid, newVector3(mid.X + hx, mid.Y, mid.Z + hz))
		part.Transparency = 0.3
	end

	-- Caught reaction (self.caught): frozen where it was last drawn, it squashes, says
	-- "eep!" and hops while turning to look at the local player. One PivotTo per frame.
	local function renderCaught(rec, now, frame)
		local d, origin = rec.drawn, rec.origin
		local k = (now - rec.caughtAt) / PT.catchSeconds
		if k >= 1 then return end -- the render loop removes it
		local px, pz = origin.X + d.x, origin.Z + d.z
		local baseY = origin.Y + (if ctx.groundAt then ctx.groundAt(d.x, d.z) else CreatureView.GroundY) + (d.height or 0)
			+ (rec.hover or 0)
		local heading = rec.caughtHeading
		if frame.havePlayer then
			local ax, az = frame.playerX - px, frame.playerZ - pz
			if ax * ax + az * az > 0.25 then
				local turn = clamp(k / 0.3, 0, 1)
				heading += wrapAngle(math.atan2(az, ax) - heading) * turn * turn * (3 - 2 * turn)
			end
		end
		local r = Personality.reactionPose("eep", k, deltaOut)
		local squash = 1 + r.squash
		local y = baseY + r.bob + (squash - 1) * 0.9
		local tilt = clamp(r.pitch + (1 - squash) * 0.6, -0.4, 0.4)
		local pos = newVector3(px, y, pz)
		local cf = lookAt(pos, newVector3(px + math.cos(heading), y, pz + math.sin(heading))) * angles(-tilt, 0, 0)
		rec.model:PivotTo(cf)
		rec.cf = cf
		if rec.fx and ctx.fxStep then ctx.fxStep(rec.fx, cf, now, false, false) end
	end

	local function renderOne(rec, now, dt, frame)
		if rec.caughtAt then renderCaught(rec, now, frame); return end
		local model = rec.model
		local a, b = rec.a, rec.b
		local span = b.clock - a.clock
		local renderClock = frame.renderClock
		local alpha, held = 1, false
		if span <= 1e-4 then
			held = true
		elseif renderClock >= b.clock then
			local over = renderClock - b.clock
			held = over > CreatureView.MaxExtrapolate or span < 0.05
			alpha = if span >= 0.05 then 1 + math.min(over, CreatureView.MaxExtrapolate) / span else 1
		else
			alpha = math.max(0, (renderClock - a.clock) / span)
		end
		if rec.cinchedUntil and now < rec.cinchedUntil and rec.cf then
			if rec.emoteSlot then stopEmote(rec) end -- a ring target stays clean
			return
		end
		local e = CreatureView.interpolate(a, b, alpha, scratch)
		rec.drawn = rec.drawn or {}
		local drawn = rec.drawn
		drawn.x, drawn.z, drawn.state, drawn.heading, drawn.height = e.x, e.z, e.state, e.heading, e.height
		local origin = rec.origin
		local tele = CreatureView.Telegraphs[rec.species]
		if tele then telegraph(rec, e, origin, tele) end
		local px, pz = origin.X + e.x, origin.Z + e.z
		-- Client-built creatures stand on GroundMap ground (+ hop / flight height).
		local baseY = origin.Y + (if ctx.groundAt then ctx.groundAt(e.x, e.z) else CreatureView.GroundY) + (e.height or 0)
			+ (rec.hover or 0)
		if rec.nopeAt and now - rec.nopeAt < 0.35 then
			local k = (now - rec.nopeAt) / 0.35
			baseY += 10 * k * (1 - k) -- 2.5-stud peak
		end
		local flags = e.flags
		local posing = hasFlag(flags, FLAG_POSING)
		if posing and not rec.poseAt then rec.poseAt = now elseif not posing then rec.poseAt = nil end
		local startled = hasFlag(flags, FLAG_STARTLED)
		local rising = startled and not hasFlag(rec.lastFlags, FLAG_STARTLED)
		rec.lastFlags = flags
		if rising then rec.startleAt = now end
		if now >= rec.maskAt then
			rec.maskAt = now + 0.25
			rec.masked = isMasked(rec)
			if rec.species == CreatureView.LeaderCrown.species and ctx.isLeader then setLeader(rec, ctx.isLeader(rec.id) == true) end
		end
		local dx, dy, dz = px - frame.camX, baseY - frame.camY, pz - frame.camZ
		local d2 = dx * dx + dy * dy + dz * dz
		local reduced = frame.reduced

		if not frame.haveCamera or rec.masked or d2 > frame.fullR2 then
			-- Position-only, throttled. Masked starters still move, with no effects.
			if rec.blinking then setEyes(rec, false) end
			if rec.emoteSlot then stopEmote(rec) end
			rec.lookYaw, rec.reactKind, rec.aware = 0, nil, false
			rec.wasFull = false
			if now < rec.nextFar then return end
			rec.nextFar = now + (if d2 > frame.distantR2 then CreatureView.DistantInterval else frame.farInterval)
			-- A burrowed Dune Fin stays under the sand at any distance (only the fin shows).
			local y = if e.state == 14 then baseY - sinkDepth(rec) - (rec.hover or 0) else baseY
			local pos = newVector3(px, y, pz)
			local cf = lookAt(pos, newVector3(px + math.cos(e.heading), baseY, pz + math.sin(e.heading)))
			model:PivotTo(cf)
			rec.cf = cf
			return
		end

		local targetSpeed = if held then 0 else rec.rawSpeed
		local targetTurn = if held then 0 else rec.rawTurn
		if not rec.wasFull then
			rec.speed, rec.turn = targetSpeed, targetTurn
		else
			local k = 1 - math.exp(-dt * 8)
			rec.speed += (targetSpeed - rec.speed) * k
			rec.turn += (targetTurn - rec.turn) * k
		end
		local state
		if hasFlag(flags, FLAG_DAZED) then
			state = "dazed"
		elseif startled then
			state = "startled"
		elseif hasFlag(flags, FLAG_FLEE) or hasFlag(flags, FLAG_RUNNER) then
			state = "flee"
		elseif rec.speed > 1 or (rec.state == "move" and rec.speed > 0.6) then
			state = "move" -- hysteresis keeps slow creatures from flickering
		else
			state = "idle"
		end
		if state ~= rec.state or not rec.wasFull or reduced ~= rec.reducedWas then
			if rec.wasFull then
				rec.fb, rec.fs, rec.fl, rec.fsp, rec.fp = rec.pb, rec.ps, rec.pl, rec.psp, rec.pp
			else
				rec.fb, rec.fs, rec.fl, rec.fsp, rec.fp = 0, 1, 0, 0, 0
			end
			rec.blendAt = now
			rec.state = state
			rec.reducedWas = reduced
		end
		rec.wasFull = true
		local m = clamp(rec.speed / 16, 0, 1)
		rec.gait += dt * (0.75 + 0.75 * m) * (if state == "flee" then 1.25 else 1)
		local p = CreatureView.pose(rec.family, if state == "startled" then now - rec.startleAt else rec.gait,
			rec.speed, state, reduced, rec.seed, poseOut)
		local bob, squash, lean, spin, pitch = p.bob, p.squash, p.lean, p.spin, p.pitch
		-- Species telegraphs from the HerdNet state code (Herd.CODES), by gait family:
		--  3 Bunvolt crouch squashes; a tucked/sliding Sunshell or set Zip Tail (roller)
		--    hunkers down (a sliding shell spins); a retracted Prism Prickle (walker)
		--    curls up; a puffing Ribbubble (glider) swells.
		--  7 a Cubloom lean tilts; Starwhirl spin-up / Zip Tail skid (roller) whirl; an
		--    Antlume rear (walker) throws its head up; a diving Dune Fin (glider) tips in.
		--  5 perched / resting / basking holds still;  9 lapping / rampage leans in.
		-- 14 burrowed Dune Fin: sunk so only the fin cuts the sand (uncatchable).
		-- 15 winded Antlume / confused Crownlet: head droops, body sways (catchable).
		local code, fam = e.state, rec.family
		if code == 3 then
			if fam == "roller" then
				squash, bob = 0.78, 0
				if rec.speed > 4 and not reduced then spin += (now * 2.5 % 1) * TAU end
			elseif fam == "walker" then squash, bob = 0.86, 0
			elseif fam == "glider" then squash = 1.18; bob += 0.3
			else squash, bob = 0.72, 0 end
		elseif code == 7 then
			if fam == "roller" then
				lean = 0.12
				if not reduced then spin += (now * 3 % 1) * TAU end
			elseif fam == "walker" then pitch = -0.35; bob += 0.9
			elseif fam == "glider" then pitch = 0.32; bob -= 0.5
			else lean = 0.18 end
		elseif code == 5 then bob, spin = 0, 0
		elseif code == 9 and fam ~= "hopper" then pitch = 0.3
		elseif code == 14 then
			bob, squash, pitch, spin = -sinkDepth(rec) - (rec.hover or 0), 1, 0, 0
			if not reduced then lean = math.sin(now * 2.2 + rec.seed) * 0.06 end
		elseif code == 15 then
			pitch, squash, bob = 0.3, 0.92, 0
			if not reduced then lean = math.sin(now * 2.6 + rec.seed) * 0.12 end
		elseif e.state == 0 and not reduced and state == "idle" and not personality then
			-- Idle hop-spin (personality layer off only; with it on, the capped
			-- "spin" emote replaces this uncapped one).
			local cycle = 4.5 + (rec.seed % 3)
			local tt = (now + rec.seed * 1.7) % cycle
			if tt < 0.55 then
				local k = tt / 0.55
				bob += 1.3 * math.sin(math.pi * k)
				spin += k * math.pi * 2
				squash = 1 + 0.12 * math.sin(math.pi * k)
			end
		elseif e.state == 13 then
			-- Huddle: crouched and shivering in place (encircled by a ribbon).
			squash, bob = 0.86, 0
			if not reduced then lean = math.sin(now * 38 + rec.seed) * 0.07 end
		end
		if (rec.hover or 0) > 0 and not reduced then bob += math.sin(now * 1.8 + rec.seed) * 0.25 end
		if posing and rec.poseAt then
			-- Show-off pose (server flag): the tier's flourish over ~1.5 s.
			local k = clamp((now - rec.poseAt) / 1.5, 0, 1)
			local arc = math.sin(math.pi * k)
			if reduced then
				bob += 0.4 * arc
			elseif rec.flourish == "rear" then
				bob += 1.1 * arc; pitch = -0.4 * arc; squash = 1 + 0.1 * arc
			elseif rec.flourish == "loop" then
				bob += 2.2 * arc; spin += k * math.pi * 2; pitch = -0.35 * math.sin(math.pi * 2 * k)
			elseif rec.flourish == "phase" then
				bob += 1.4 * arc; spin += k * math.pi * 4
			else
				bob += 1.3 * arc; spin += k * math.pi * 2
			end
		end
		if not reduced then
			lean = clamp(lean + clamp(rec.turn * BANK[rec.family], -0.25, 0.25), -0.35, 0.35)
		end
		local since = now - rec.blendAt
		if since < CreatureView.BlendSeconds then
			local w = since / CreatureView.BlendSeconds
			w = w * w * (3 - 2 * w)
			bob = rec.fb + (bob - rec.fb) * w
			squash = rec.fs + (squash - rec.fs) * w
			lean = rec.fl + (lean - rec.fl) * w
			pitch = rec.fp + (pitch - rec.fp) * w
			spin = rec.fsp + wrapAngle(spin - rec.fsp) * w
		end
		rec.pb, rec.ps, rec.pl, rec.psp, rec.pp = bob, squash, lean, spin, pitch
		local puffCount = 0
		if personality then
			-- Personality layer: deltas on top of the blended gait (each starts and ends at
			-- zero, so nothing pops). Calm = grazing / alert / resting / feeding while idle or
			-- walking: every gameplay telegraph (crouch, rear, float, flee, startle, daze)
			-- keeps its own pose untouched.
			local persona = rec.persona or Personality.profile(nil)
			local calm = (code == 0 or code == 1 or code == 5 or code == 8) and (state == "idle" or state == "move")
			local wantYaw, aware = 0, false
			if frame.havePlayer and calm and not reduced and not rec.legend then
				local ax, az = frame.playerX - px, frame.playerZ - pz
				local pd2 = ax * ax + az * az
				if pd2 < frame.releaseR2 then
					if frame.awareLeft > 0 then
						frame.awareLeft -= 1
						local dist = math.sqrt(pd2)
						local w = Personality.awareWeight(dist, PT.awareRadius)
						aware = w > 0 or rec.aware -- just outside the radius: stays aware (hysteresis)
						if w > 0 then
							wantYaw = Personality.glance(persona.temperament, math.atan2(az, ax) - e.heading, w,
								state == "move", rec.lookYaw)
							local entered = not rec.aware
							local dashClose = frame.dashing and dist < PT.dashRadius
							if (entered or dashClose) and rec.reactKind == nil then
								local kind = Personality.reaction(persona.temperament, entered, dashClose, now - rec.reactAt)
								if kind then
									rec.reactKind, rec.reactAt = kind, now
									stopEmote(rec)
									chirp(rec, if kind == "flinch" then 1.3 elseif kind == "perk" then 1.1 else 0.9, d2, now)
								end
							end
						end
					else
						aware = rec.aware -- over the per-frame cap: keep last frame's answer
					end
				end
			end
			rec.aware = aware
			if rec.reactKind then
				local k = (now - rec.reactAt) / Personality.reactions[rec.reactKind].seconds
				if k >= 1 or reduced or not calm then
					rec.reactKind = nil
				else
					local r = Personality.reactionPose(rec.reactKind, k, deltaOut)
					bob += r.bob; squash += r.squash; pitch += r.pitch; lean += r.lean
				end
			end
			if reduced then
				rec.lookYaw = 0
			else
				rec.lookYaw += (wantYaw - rec.lookYaw) * (if calm then frame.lookK else frame.releaseK)
			end
			-- Idle emotes: seeded schedule, global budget, strict gates (Personality.emoteAllowed).
			local motion = if state == "idle" then 0 elseif state == "move" and rec.speed < PT.ambleSpeed then 1 else 2
			local special = rec.legend or posing or hasFlag(flags, FLAG_GOLDEN) or hasFlag(flags, FLAG_TRIAL)
				or persona.emoteCount == 0 or rec.reactKind ~= nil
			local calmEmote = code == 0 or code == 5
			if rec.emoteSlot then
				local name = rec.emoteName
				local kind = name and Personality.emoteKinds[name]
				local k = if kind then (now - rec.emoteAt) / kind.seconds else 1
				if k >= 1 or not Personality.emoteAllowed(name, reduced, frame.busy, motion, calmEmote, rec.aware, d2,
					PT.emoteRadius, special) then
					stopEmote(rec)
				else
					local r = Personality.emotePose(name, k, deltaOut)
					bob += r.bob; squash += r.squash; pitch += r.pitch; lean += r.lean; spin += r.spin
					if kind.puffAt and not rec.emotePuffed and k >= kind.puffAt then
						rec.emotePuffed = true
						puffCount = kind.puff or 0
					end
				end
			elseif rec.emoteNext == nil then
				rec.emoteNext, rec.emoteIndex = Personality.nextEmote(rec.seed, now, persona.emoteCount)
			elseif now >= rec.emoteNext then
				local name = persona.emotes[rec.emoteIndex]
				local started = false
				-- A stale slot (the Spark was far away or busy) is skipped, never replayed late.
				if name and now - rec.emoteNext < 0.5 and frame.emoteStartsLeft > 0
					and Personality.emoteAllowed(name, reduced, frame.busy, motion, calmEmote, rec.aware, d2, PT.emoteRadius, special) then
					frame.emoteStartsLeft -= 1
					started = startEmote(rec, name, now, d2)
				end
				rec.emoteNext, rec.emoteIndex = Personality.nextEmote(rec.seed,
					now + (if started then Personality.emoteKinds[name].seconds + 0.5 else 0.001), persona.emoteCount)
			end
			spin += rec.lookYaw
			squash = clamp(squash, 0.72, 1.28)
			lean = clamp(lean, -0.35, 0.35)
		end
		-- Squash never resizes parts: it sinks/lifts the body and dips the nose.
		local y = baseY + bob + (squash - 1) * 0.9
		local tilt = clamp(pitch + (1 - squash) * 0.6, -0.4, 0.4)
		local heading = e.heading + spin
		local pos = newVector3(px, y, pz)
		local cf = lookAt(pos, newVector3(px + math.cos(heading), y, pz + math.sin(heading)))
			* angles(-tilt, 0, -lean)
		model:PivotTo(cf)
		rec.cf = cf
		if rec.fx and ctx.fxStep then ctx.fxStep(rec.fx, cf, now, reduced, posing) end
		if puffCount > 0 then puff(rec, cf, puffCount) end
		if d2 <= frame.blinkR2 then
			local want = CreatureView.blinkAt(rec.seed, now)
			if want ~= rec.blinking then setEyes(rec, want) end
		elseif rec.blinking then
			setEyes(rec, false)
		end
		if rising and not reduced then showBang(rec, now) end
	end

	local frame = {renderClock = 0, camX = 0, camY = 0, camZ = 0, haveCamera = false, reduced = false,
		fullR2 = 0, blinkR2 = 0, distantR2 = 0, farInterval = CreatureView.FarInterval,
		-- personality (set once per frame in render)
		havePlayer = false, playerX = 0, playerZ = 0, dashing = false, busy = false,
		releaseR2 = (PT.awareRadius + PT.awareRelease) ^ 2, lookK = 0, releaseK = 0,
		awareLeft = 0, emoteStartsLeft = 0}

	-- The herd clock currently being rendered (server arena-clock seconds). Loop
	-- claims send it as viewClock so the server resolves against what was seen.
	function self.renderClock()
		return frame.renderClock
	end
	-- Call once per RenderStepped with now = os.clock(). One PivotTo per visible
	-- model per frame at most; no allocations beyond CFrame/Vector3 values.
	function self.render(now)
		if destroyed then return end
		now = num(now, os.clock())
		local dt = if lastNow then clamp(now - lastNow, 0, 0.25) else 0
		lastNow = now
		local quality = clamp(num(ctx.quality and ctx.quality(), 10), 1, 10)
		local fullR = CreatureView.lodRadius(quality)
		local blinkR = if quality >= 4 then CreatureView.BlinkRadius else CreatureView.BlinkRadius * 0.7
		local camera = ctx.camera and ctx.camera()
		frame.haveCamera = camera ~= nil
		if camera ~= nil then
			local position = camera.CFrame.Position
			frame.camX, frame.camY, frame.camZ = position.X, position.Y, position.Z
		end
		frame.reduced = ctx.reducedMotion ~= nil and ctx.reducedMotion() == true
		frame.renderClock = now - (offset or 0) - CreatureView.Delay
		frame.fullR2 = fullR * fullR
		frame.blinkR2 = blinkR * blinkR
		frame.distantR2 = CreatureView.DistantRadius * CreatureView.DistantRadius
		frame.farInterval = if quality >= 4 then CreatureView.FarInterval else 0.15
		if personality then
			-- The local player (awareness) and whether it is dashing: from ctx.dashing, else
			-- from its planar speed between frames (a respawn jump is not a dash).
			local position = playerPosition and playerPosition()
			if position ~= nil then
				local x, z = position.X, position.Z
				local dashing = false
				if frame.havePlayer and dt > 0 then
					local vx, vz = x - frame.playerX, z - frame.playerZ
					local speed = math.sqrt(vx * vx + vz * vz) / dt
					dashing = speed > PT.dashSpeed and speed < PT.teleportSpeed
				end
				frame.havePlayer, frame.playerX, frame.playerZ, frame.dashing = true, x, z, dashing
			else
				frame.havePlayer, frame.dashing = false, false
			end
			if ctx.dashing then frame.dashing = ctx.dashing() == true end
			frame.busy = ctx.busy ~= nil and ctx.busy() == true
			frame.lookK = 1 - math.exp(-dt * PT.lookRate)
			frame.releaseK = 1 - math.exp(-dt * PT.lookRate * 2.5)
			frame.awareLeft = PT.maxAwarePerFrame
			frame.emoteStartsLeft = PT.maxEmoteStartsPerFrame
		end

		for model, retryAt in pairs(pending) do
			if model.Parent == nil then
				pending[model] = nil
			elseif now >= retryAt then
				if model:GetAttribute("CreatureId") ~= nil then
					pending[model] = nil
					self.track(model)
				else
					pending[model] = now + 0.2
				end
			end
		end

		for id, rec in pairs(creatures) do
			local model = rec.model
			if rec.built and model ~= nil and now - rec.lastSeen > CreatureView.BuiltStaleSeconds then
				-- The id stopped appearing: remove the client-built model after 1.0 s.
				unbind(rec, now)
				if ctx.release then ctx.release(model) end
				creatures[id] = nil
			elseif model == nil then
				if now - rec.lastSeen > CreatureView.StaleSeconds then creatures[id] = nil end
			elseif model.Parent == nil or rec.root == nil or rec.root.Parent == nil then
				unbind(rec, now) -- destroyed mid-frame; ChildRemoved may not have run yet
			elseif rec.caughtAt and (now - rec.caughtAt >= PT.catchSeconds or frame.reduced) then
				self.remove(id) -- the caught reaction is over: it has joined the parade
			elseif rec.ready then
				renderOne(rec, now, dt, frame)
			end
		end

		-- Emote / "eep!" pills: a quick pop-in, then hidden with their Spark.
		for index = 1, PT.maxEmotes do
			local icon = icons[index]
			local rec = icon and icon.rec
			if rec ~= nil then
				if rec.emoteSlot ~= index or rec.model == nil or rec.masked or rec.root == nil or rec.root.Parent == nil then
					hideIcon(index)
				elseif not icon.full then
					local pop = math.min(1, (now - icon.start) / 0.1)
					icon.gui.Size = api.UDim2.fromOffset(40 + 18 * pop, 17 + 7 * pop)
					icon.full = pop >= 1
				end
			end
		end

		for _, entry in ipairs(slots) do
			local rec = entry.rec
			if rec ~= nil then
				local age = now - entry.start
				if age >= CreatureView.BangSeconds or frame.reduced or rec.model == nil or rec.masked
					or rec.root == nil or rec.root.Parent == nil then
					hideSlot(entry)
				else
					local pop = math.min(1, age / 0.08)
					entry.gui.Size = api.UDim2.fromOffset(18 + 12 * pop, 18 + 12 * pop)
					entry.gui.StudsOffset = newVector3(0, 3.4 + 0.8 * age / CreatureView.BangSeconds, 0)
				end
			end
		end

		for id, at in pairs(ghostAt) do
			if now - at > CreatureView.StaleSeconds then ghostAt[id] = nil; ghostCf[id] = nil end
		end
	end

	-- Diagnostics for tests and perf checks (allocates; do not call per frame).
	function self.stats()
		local records, tracked, waiting, ghosts, active = 0, 0, 0, 0, 0
		for _, rec in pairs(creatures) do
			records += 1
			if rec.model ~= nil then tracked += 1 end
		end
		for _ in pairs(pending) do waiting += 1 end
		for _ in pairs(ghostAt) do ghosts += 1 end
		for _, entry in ipairs(slots) do
			if entry.rec ~= nil then active += 1 end
		end
		local emotes, iconsShown, aware, reacting, caught = 0, 0, 0, 0, 0
		for _, rec in pairs(creatures) do
			if rec.emoteSlot ~= nil and rec.emoteName ~= nil then emotes += 1 end
			if rec.aware then aware += 1 end
			if rec.reactKind ~= nil then reacting += 1 end
			if rec.caughtAt ~= nil then caught += 1 end
		end
		for index = 1, PT.maxEmotes do
			if icons[index] and icons[index].rec ~= nil then iconsShown += 1 end
		end
		return {records = records, tracked = tracked, pending = waiting, ghosts = ghosts,
			bangs = #slots, bangsActive = active, bangsCreated = bangsCreated, offset = offset,
			emotes = emotes, emotesStarted = emotesStarted, budgetUsed = budget.used, icons = iconsCreated,
			iconsShown = iconsShown, aware = aware, reacting = reacting, caught = caught, puffs = puffs}
	end
	-- Personality state of one id, for tests (allocates; not per frame).
	function self.inspect(id)
		local rec = creatures[id]
		if not rec then return nil end
		return {aware = rec.aware, reaction = rec.reactKind, emote = rec.emoteName, lookYaw = rec.lookYaw,
			caught = rec.caughtAt ~= nil, temperament = rec.persona and rec.persona.temperament}
	end

	function self.destroy()
		if destroyed then return end
		local now = lastNow or 0
		for _, rec in pairs(creatures) do unbind(rec, now) end
		for _, entry in ipairs(slots) do pcall(entry.gui.Destroy, entry.gui) end
		for index = 1, PT.maxEmotes do
			if icons[index] then pcall(icons[index].gui.Destroy, icons[index].gui); icons[index] = nil end
		end
		if puffHost then pcall(puffHost.Destroy, puffHost); puffHost, puffEmitter = nil, nil end
		destroyed = true
		table.clear(slots)
		table.clear(creatures)
		table.clear(byModel)
		table.clear(pending)
		table.clear(ghostCf)
		table.clear(ghostAt)
	end

	return self
end

return CreatureView
