--!nocheck
-- (t) Creature desirability C2: Sparkdex from banked Sparks, Buddies picked from
-- the pen (slots, swap, refusal, hostile payloads), Buddies replicate and
-- persist, Legendary+ show-off poses on the wire, and rare arrival / capture
-- announcements. Scripted bots, virtual time: proves rules, not feel.
local Harness = require("./Harness")
local check = Harness.check
local h = Harness.boot() -- Studio mode (TestKit allowed)
local e = h.engine
local Traits = e.requireSource("ReplicatedStorage/Spark/Traits.luau")
local Collection = e.requireSource("ReplicatedStorage/Spark/Collection.luau")

local p = h:join(9601)
check(h:awaitPlaying({p}, 130), "round starts")
h:playRounds({p}, {timeout = 125, bankAt = 4})
e.advance(1)
local s1 = h:state(p)
local c = s1.tycoon.collection
check(type(c) == "table", "collection payload arrives")
check((c.cells or 0) >= 1 and (c.total or 0) == 84, "banked Sparks fill the Sparkdex (" .. tostring(c.cells) .. "/84)")
check(type(c.pen) == "table" and #c.pen >= 1, "pen rows for Buddy picking (" .. tostring(#(c.pen or {})) .. ")")
check(c.slots == Collection.BASE_BUDDY_SLOTS, "one Buddy slot to start")
check(#c.milestones == #Collection.MILESTONES, "milestone progress listed")
-- Payload is sent on change only.
e.advance(0.6)
local quiet = h:state(p).tycoon.collection
check(quiet ~= nil, "harness keeps the last collection (client cache)")

-- Pick a Buddy.
local first = c.pen[1].entry
h:send(p, "Tycoon", {op = "buddy", entry = first}); e.advance(0.4)
local c2 = h:state(p).tycoon.collection
check(#c2.buddies == 1 and c2.buddies[1].entry == first, "Buddy equipped (" .. first .. ")")
check(type(c2.buddies[1].text) == "string" and #c2.buddies[1].text > 0, "Buddy power text")
check(p:GetAttribute("SparkBuddies") == first, "Buddies replicate as an attribute")
local item = Traits.decode(first)
if item.species == "flutter" then check(type(p:GetAttribute("SparkRadar")) == "number", "radar range set") end

-- A second species is refused (one slot); an entry not in the pen is refused.
local other = nil
for _, row in ipairs(c.pen) do
	local it = Traits.decode(row.entry)
	if it and it.species ~= item.species then other = row.entry; break end
end
if other then
	h:send(p, "Tycoon", {op = "buddy", entry = other}); e.advance(0.4)
	check(#h:state(p).tycoon.collection.buddies == 1, "second Buddy refused at 1 slot")
	local hints = h:feedbackOf(p, "Hint")
	check(#hints > 0 and string.find(hints[#hints].text or "", "Buddy slots full", 1, true) ~= nil, "slot refusal explains how to earn more")
end
for _, junk in ipairs({{op = "buddy"}, {op = "buddy", entry = 5}, {op = "buddy", entry = string.rep("p", 60)},
	{op = "buddy", entry = "pip.777g"}, {op = "buddy", entry = "zzz.111"}}) do
	h:send(p, "Tycoon", junk); e.advance(0.15)
end
check(p:GetAttribute("SparkBuddies") == first, "junk Buddy payloads change nothing")

-- Persist: leave and rejoin; dex and Buddy survive.
local cells = h:state(p).tycoon.collection.cells
e.removePlayer(p)
e.advance(20)
local q = h:join(9601)
e.advance(1)
local c3 = h:state(q).tycoon.collection
check(c3 and c3.cells == cells, "Sparkdex persists (" .. tostring(c3 and c3.cells) .. ")")
check(c3 and #c3.buddies == 1 and c3.buddies[1].entry == first, "Buddy persists")
check(q:GetAttribute("SparkBuddies") == first, "Buddy attribute restored on join")

-- Toggle off.
h:send(q, "Tycoon", {op = "buddy", entry = first}); e.advance(0.4)
check(#h:state(q).tycoon.collection.buddies == 0 and (q:GetAttribute("SparkBuddies") or "") == "", "Buddy sent back")

-- Legendary+: Studio F4 spawns one ahead; it poses on the wire and is announced.
check(h:awaitPlaying({q}, 130), "next round")
h:send(q, "TestKit", {op = "legend"}); e.advance(0.5)
local spawns = h:feedbackOf(q, "RareSpawn")
check(#spawns >= 1 and string.find(spawns[#spawns].text or "", "Legendary", 1, true) ~= nil, "Legendary arrival announced to its zone")
local sawPose = false
for _ = 1, 60 do
	e.advance(0.25)
	for _, m in ipairs(h:creatures()) do
		local t = m:GetAttribute("Traits") and Traits.fromByte(m:GetAttribute("Traits"))
		if t and t.r >= 5 and m:GetAttribute("Posing") then sawPose = true end
	end
	if sawPose then break end
end
check(sawPose, "Legendary strikes a show-off pose (posing flag on the wire)")
-- Catch it: the capture is announced (rate limit permits one).
local caught = h:chaseAndCatch(q, function(m)
	local t = m:GetAttribute("Traits") and Traits.fromByte(m:GetAttribute("Traits"))
	return t ~= nil and t.r >= 5
end, 20)
if caught then
	local ann = h:feedbackOf(q, "Announce")
	check(#ann >= 1 and string.find(ann[#ann].text or "", "lassoed", 1, true) ~= nil, "Legendary capture announced")
else
	print("INFO legendary not caught by the scripted bot in 20 s (capture announcement not exercised)")
end
-- Announcement spam guard: more spawns within 15 s do not add zone banners.
local before = #h:feedbackOf(q, "RareSpawn")
h:send(q, "TestKit", {op = "legend"}); e.advance(0.5) -- Mythic: server-wide scope
h:send(q, "TestKit", {op = "legend"}); e.advance(0.5) -- Secret: server scope, rate limited
check(#h:feedbackOf(q, "RareSpawn") <= before + 1, "announcements are rate limited")
h:assertClean("collection")
print("PASS ScenarioT_Collection: " .. Harness.count() .. " checks")
