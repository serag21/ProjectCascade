--!nocheck
-- (p) Hype release H1-H3: Pen Plaza, traits on the wire, pen deposit at bank,
-- server-side income, Daily Gift, codes, pen slots, hostile Tycoon payloads, and
-- offline income on rejoin. Scripted bots, virtual time: proves rules, not feel.
local Harness = require("./Harness")
local check = Harness.check
local h = Harness.boot()
local e = h.engine
local Tycoon = e.requireSource("ReplicatedStorage/Spark/Tycoon.luau")
local Traits = e.requireSource("ReplicatedStorage/Spark/Traits.luau")

local p = h:join(8801)
check(h:awaitPlaying({p}, 130), "round starts")
local plot = p:GetAttribute("SparkPlot")
check(type(plot) == "number" and plot >= 1 and plot <= 6, "player owns a pen plot (" .. tostring(plot) .. ")")
local plaza = e.workspace:FindFirstChild("SparkWorld", true) and e.workspace:FindFirstChild("PenPlaza", true)
check(plaza ~= nil, "Pen Plaza built")
check(plaza and plaza:FindFirstChild("Plot6") ~= nil, "six plots")

-- Wild Sparks carry a traits byte; across the herd at least a few are not plain.
local s0 = h:state(p)
check(s0.tycoon and s0.tycoon.cash == 0 and s0.tycoon.slots == Tycoon.SLOT_BASE, "new tycoon state")

h:playRounds({p}, {timeout = 125, bankAt = 4})
e.advance(1)
local s1 = h:state(p)
check(s1.tycoon.count > 0, "banked Sparks are in the pen (" .. tostring(s1.tycoon.count) .. ")")
check(s1.tycoon.count <= s1.tycoon.slots, "pen within slots")
check(s1.tycoon.rate > 0, "pen earns per second (" .. tostring(s1.tycoon.rate) .. ")")
local pen = p:GetAttribute("SparkPen")
check(type(pen) == "string" and #pen > 0, "pen published as an attribute")
local first = string.split(pen, ",")[1]
check(Traits.decode(first) ~= nil, "pen entries decode (" .. tostring(first) .. ")")
check((p:GetAttribute("SparkIncome") or 0) > 0, "income attribute")
local banks = h:feedbackOf(p, "Bank")
check(#banks > 0 and type(banks[#banks].extra.pen) == "table", "bank feedback reports the pen deposit")

-- Income accrues on the server while idle.
local cashA = h:state(p).tycoon.cash
local rate = h:state(p).tycoon.rate
e.advance(12)
local cashB = h:state(p).tycoon.cash
check(cashB > cashA, "cash grows while idle (" .. cashA .. " -> " .. cashB .. ")")
check(cashB - cashA <= rate * 14, "growth bounded by rate x time")

-- Daily Gift once; codes once; junk refused.
h:send(p, "Tycoon", {op = "gift"}); e.step(0.3)
local g1 = h:state(p)
check(not g1.tycoon.giftReady, "gift claimed")
local before = g1.tycoon.cash
h:send(p, "Tycoon", {op = "gift"}); e.step(0.3)
check(h:state(p).tycoon.cash <= before + rate * 1, "second gift refused")
h:send(p, "Tycoon", {op = "code", code = "lasso"}); e.step(0.3)
local afterCode = h:state(p).tycoon.cash
check(afterCode >= before + 500, "code LASSO pays at least $500")
h:send(p, "Tycoon", {op = "code", code = "LASSO"}); e.step(0.3)
check(h:state(p).tycoon.cash < afterCode + 500, "code is single use")
for _, junk in ipairs({{op = "slots", n = 99}, {op = 5}, {op = "code", code = string.rep("x", 200)}, "slots", {op = "zone", zone = 3}}) do
	h:send(p, "Tycoon", junk); e.step(0.15)
end
check(h:state(p).tycoon.zone <= 2, "zone payload ignored; zones only advance one step and cost cash")

-- Slots purchase with earned cash.
local t = h:state(p).tycoon
if t.cash >= (t.slotCost or math.huge) then
	h:send(p, "Tycoon", {op = "slots"}); e.step(0.3)
	check(h:state(p).tycoon.slots == t.slots + Tycoon.SLOT_STEP, "bought pen slots")
end
print("INFO before rebirth: cash=" .. h:state(p).tycoon.cash .. " rate=" .. h:state(p).tycoon.rate .. " cost=" .. tostring(h:state(p).tycoon.rebirthCost) .. " pen=" .. tostring(p:GetAttribute("SparkPen")))
local rebirthBefore = h:state(p).tycoon.rebirths
h:send(p, "Tycoon", {op = "rebirth"}); e.step(0.3)
check(h:state(p).tycoon.rebirths == rebirthBefore, "rebirth refused without the cash")

-- Offline income: leave, 10 virtual minutes pass, rejoin.
local rateAtLeave = h:state(p).tycoon.rate
local cashAtLeave = h:state(p).tycoon.cash
e.removePlayer(p)
e.advance(600)
local q = h:join(8801)
e.advance(1)
local s2 = h:state(q)
check(s2 and s2.tycoon, "rejoined")
check(s2.tycoon.count == s1.tycoon.count or s2.tycoon.count >= 1, "pen saved across sessions")
local gained = s2.tycoon.cash - cashAtLeave
check(gained >= rateAtLeave * 500, string.format("offline income credited (%.0f for rate %.1f)", gained, rateAtLeave))
check(gained <= rateAtLeave * 700 + 100, "offline income bounded by time away")
print(string.format("INFO tycoon: pen=%d slots=%d rate=%.1f/s cashAfterRound=%.0f offline=%.0f", s1.tycoon.count, s1.tycoon.slots, rate, cashA, gained))
h:assertClean("tycoon")
h:report("tycoon")
print("PASS ScenarioP_Tycoon: " .. Harness.count() .. " checks")
