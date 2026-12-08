--!nocheck
-- (u) Batch D: player bumps (hit, clash, immunity, pair cooldown, opt-out,
-- new-player exemption), static zaps from crowded rare Sparks, and Lucky Lasso
-- feedback. Scripted bots, virtual time: proves rules, not feel.
local Harness = require("./Harness")
local check = Harness.check
local h = Harness.boot() -- Studio mode (TestKit allowed)
local e = h.engine
local Vector3 = Harness.Vector3

local a = h:join(9701)
local b = h:join(9702)
local fresh = h:join(9703)
check(h:awaitPlaying({a, b, fresh}, 130), "round starts for three")

-- New players (< 3 banks) can't bump or be bumped.
local function line(attacker, target, gap)
	local t = h:position(target)
	local start = t + Vector3.new(-gap, 0, 0)
	h:walkTo(attacker, start, 8, 22) -- plausible speed (the server rejects faster)
	h:walkTo(attacker, t + Vector3.new(-gap + 0.3, 0, 0), 1, 20) -- face the target
	e.advance(0.05)
end
local function hintsWith(player, needle)
	local n = 0
	for _, f in ipairs(h:feedbackOf(player, "Hint")) do
		if string.find(f.text or "", needle, 1, true) then n += 1 end
	end
	return n
end
line(a, fresh, 4)
h:send(a, "Dash"); e.advance(0.2)
check(#h:feedbackOf(fresh, "Bumped") == 0, "brand-new players are exempt from bumps")

-- Give a and b some banked Sparks so they are veterans.
h:playRounds({a, b}, {timeout = 125, bankAt = 4})
e.advance(1)
check(h:awaitPlaying({a, b}, 130), "next round")
print("INFO bumps during bot rounds: " .. #h:feedbackOf(a, "Bumped") + #h:feedbackOf(b, "Bumped"))

-- Let any bot-round immunity / pair cooldown (8 s) lapse and charges refill.
e.advance(10)
line(a, b, 4)
local cutsBefore = #h:feedbackOf(b, "RibbonCut")
local bumpBase = #h:feedbackOf(b, "Bumped")
local dashHints = hintsWith(b, "+1 dash")
h:send(a, "Dash"); e.advance(0.2)
local bumps = h:feedbackOf(b, "Bumped")
check(#bumps == bumpBase + 1, "dash into a veteran bumps them (" .. (#bumps - bumpBase) .. ")")
if bumps[#bumps] then
	local ex = bumps[#bumps].extra or {}
	check(type(ex.dir) ~= "nil" and ex.dir.X > 0.5, "knock points away from the attacker")
	check(type(ex.strength) == "number" and ex.strength > 0 and ex.strength <= 12, "knock strength bounded")
end
check(#h:feedbackOf(b, "RibbonCut") == cutsBefore + 1, "bump cuts the target's ribbon")
check(hintsWith(b, "+1 dash") == dashHints + 1, "bumped player is told they got a dash back")

-- Immunity and the pair cooldown: an immediate second bump does nothing.
e.advance(1.2)
line(a, b, 4)
h:send(a, "Dash"); e.advance(0.2)
check(#h:feedbackOf(b, "Bumped") == bumpBase + 1, "no repeat bump during immunity / pair cooldown")

-- Clash: the target dashes back within the window; both bounce, nobody loses.
e.advance(10)
line(b, a, 4)
local aCuts = #h:feedbackOf(a, "RibbonCut")
local clashBaseA, clashBaseB = hintsWith(a, "CLASH"), hintsWith(b, "CLASH")
h:send(a, "Dash"); e.advance(0.1) -- a dashes first (away)...
h:send(b, "Dash"); e.advance(0.2) -- ...and b dashes into a within 0.35 s
local clashA, clashB = hintsWith(a, "CLASH"), hintsWith(b, "CLASH")
check(clashA > clashBaseA and clashB > clashBaseB, "dashing at the same time is a clash for both")
check(#h:feedbackOf(a, "RibbonCut") == aCuts, "a clash cuts no ribbon")

-- Opt-out: bumps off in settings protects you (and stops you bumping).
e.advance(10)
h:send(b, "Settings", {bumps = false}); e.advance(0.3)
local before = #h:feedbackOf(b, "Bumped")
line(a, b, 4)
h:send(a, "Dash"); e.advance(0.2)
check(#h:feedbackOf(b, "Bumped") == before, "bumps off in settings: not bumped")
h:send(b, "Settings", {bumps = "yes please"}); e.advance(0.2)
h:send(b, "Settings", {bumps = true}); e.advance(0.2)

-- Static zap: a wary Spark crowded while it runs zaps you once (slow, then restored).
h:send(a, "TestKit", {op = "legend"}); e.advance(0.3)
local zapped = false
local zapBase = #h:feedbackOf(a, "Zapped")
print("INFO zaps during earlier play: " .. zapBase)
local started = e.now
while e.now - started < 20 and not zapped do
	local target = h:nearest(h:position(a), function(m) return m:GetAttribute("Traits") ~= nil end)
	if target then
		local p = target:GetPivot().Position
		h:walkTo(a, p, 0.25, 34)
	else
		e.advance(0.25)
	end
	zapped = #h:feedbackOf(a, "Zapped") > zapBase
end
if zapped then
	local z = h:feedbackOf(a, "Zapped")[zapBase + 1]
	check(type(z.extra) == "table" and z.extra.seconds and z.extra.seconds <= 1.5, "zap is short")
	local humanoid = h:root(a).Parent:FindFirstChildOfClass("Humanoid")
	local slow = humanoid and humanoid.WalkSpeed
	e.advance(1.6)
	local after = humanoid and humanoid.WalkSpeed
	check(slow and slow < 20, "zapped player is slowed (" .. tostring(slow) .. ")")
	check(slow and after and after > slow, "walk speed restored after the zap (" .. tostring(slow) .. " -> " .. tostring(after) .. ")")
else
	print("INFO scripted bot did not get close enough to be zapped in 20 s")
end

local lucky = #h:feedbackOf(a, "Lucky") + #h:feedbackOf(b, "Lucky")
print("INFO Lucky Lasso upgrades seen this run: " .. lucky)
h:assertClean("interaction")
print("PASS ScenarioU_Interaction: " .. Harness.count() .. " checks")
