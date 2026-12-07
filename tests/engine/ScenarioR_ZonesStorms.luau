--!nocheck
-- (r) Hype release H3 through the real server: cash-unlocked zones and travel
-- (queued mid-round), Canyon herd behaviour fallbacks, the Spark Storm and Mega
-- Storm schedule (virtual clock), the guaranteed Mythic, storm income x3, and
-- player-list leaderstats. Fake engine; NOT rendering or real timing.
local Harness = require("./Harness")
local check = Harness.check
-- Saturday 2026-12-05 17:50:00 UTC: 10 minutes before the weekly Mega Storm,
-- 5 minutes after a regular storm.
local SAT_1750 = 1796428800 + 17 * 3600 + 50 * 60
local h = Harness.boot({studio = false, baseTime = SAT_1750})
local e = h.engine
local Storm = e.requireSource("ReplicatedStorage/Spark/Storm.luau")
local Traits = e.requireSource("ReplicatedStorage/Spark/Traits.luau")
check(Storm.at(e.os.time()) == nil, "boot outside any storm")
local p = h:join(9001)
e.advance(2)
h:assertClean("join")
-- Seed cash through the saved profile (leave, edit the stored record, rejoin).
e.removePlayer(p)
e.advance(3)
local profiles = e.stores["global:SparkStampedeProfiles_v1:global"]
local record = e.recOf(profiles).internal.values["player:9001"]
check(record and record.data and record.data.tycoon, "profile saved on leave")
record.data.tycoon.cash = 5e9
p = h:join(9001)
e.advance(2)
local s = h:state(p)
check(s.tycoon.cash >= 5e9 and s.tycoon.zone == 1, "rejoined with seeded cash")

-- Leaderstats.
local stats = p:FindFirstChild("leaderstats")
check(stats and stats:FindFirstChild("Rebirths") and stats:FindFirstChild("Cash"), "leaderstats folder")
check(stats.Cash.Value == Traits.money(h:state(p).tycoon.cash) or string.sub(stats.Cash.Value, 1, 1) == "$", "Cash shown abbreviated (" .. stats.Cash.Value .. ")")

-- Travel is refused before unlocking; unlock costs cash and opens the zone.
h:send(p, "Biome", 2); e.advance(0.3)
check(h:state(p).biome == 1 and h:state(p).tycoon.pendingBiome == nil, "Canyon refused while locked")
local before = h:state(p).tycoon.cash
h:send(p, "Tycoon", {op = "zone"}); e.advance(0.3)
s = h:state(p)
check(s.tycoon.zone == 2 and before - s.tycoon.cash >= 500000 - 1, "Canyon unlocked for $500K")
-- Mid-round travel is queued for the next round.
check(s.phase == "Playing", "in a round")
h:send(p, "Biome", 2); e.advance(0.3)
s = h:state(p)
check(s.biome == 1 and s.tycoon.pendingBiome == 2, "travel queued while playing")
local deadline = e.now + 150
while e.now < deadline and h:state(p).biome ~= 2 do e.advance(1) end
s = h:state(p)
check(s.biome == 2 and s.tycoon.pendingBiome == nil, "arrived in Canyon at the next round (biome " .. tostring(s.biome) .. ")")
local here = h:position(p)
check(here.X > 200 and here.X < 400, "teleported into the Canyon arena (x=" .. math.floor(here.X) .. ")")
-- Canyon herd lives (behaviour fallbacks) and holds Canyon species.
e.advance(5)
h:assertClean("canyon herd")
local canyon = 0
for _, m in ipairs(h:creatures()) do
	local pos = m:GetPivot().Position
	if pos.X > 200 and pos.X < 400 then canyon += 1 end
end
check(canyon >= 6, "Canyon herd present (" .. canyon .. ")")

-- Mega Storm at 18:00: x3 income for everyone, a Mythic in the occupied zone.
local rateBefore = h:state(p).tycoon.rate
while Storm.at(e.os.time()) ~= "mega" do e.advance(5) end
e.advance(2)
s = h:state(p)
check(s.tycoon.storm == "mega" and s.tycoon.stormInfo.mode == "mega", "Mega Storm active")
check(rateBefore <= 0 or math.abs(s.tycoon.rate / rateBefore - 3) < 0.05, "income x3 during the Mega Storm (" .. rateBefore .. " -> " .. s.tycoon.rate .. ")")
local stormFeedback = h:feedbackOf(p, "Storm")
check(#stormFeedback >= 1 and string.find(stormFeedback[#stormFeedback].text, "MEGA", 1, true), "Mega Storm announced")
local mythic = 0
for _, m in ipairs(h:creatures()) do if m:GetAttribute("Traits") and Traits.fromByte(m:GetAttribute("Traits")).r == 6 then mythic += 1 end end
check(mythic >= 1, "a Mythic Spark spawned in the occupied zone (" .. mythic .. ")")
-- After the window the storm ends and income returns.
while Storm.at(e.os.time()) == "mega" do e.advance(10) end
e.advance(2)
check(h:state(p).tycoon.storm ~= "mega", "Mega Storm ended")

-- Rebirth while in Canyon: zones reset and the player is sent home next round.
local cash = h:state(p).tycoon.cash
local cost = h:state(p).tycoon.rebirthCost
if cash >= cost then
	h:send(p, "Tycoon", {op = "rebirth"}); e.advance(0.3)
	s = h:state(p)
	check(s.tycoon.rebirths == 1 and s.tycoon.zone == 1, "rebirth resets zones")
	check(s.tycoon.pendingBiome == 1 or s.biome == 1, "heading home to the Meadow")
	check(stats.Rebirths.Value == 1 or (e.advance(1.2) or true) and stats.Rebirths.Value == 1, "leaderstats Rebirths updated")
else
	check(false, "seeded cash should cover rebirth (" .. cash .. " < " .. cost .. ")")
end
h:assertClean("zones and storms")
print("PASS ScenarioR_ZonesStorms: " .. Harness.count() .. " checks")
