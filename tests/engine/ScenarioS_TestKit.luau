--!nocheck
-- (s) Studio-only test kit (owner pre-release test): F6 cash for the next goal and
-- F7 forced storm cycling work in Studio mode. (ScenarioQ proves live refusal.)
local Harness = require("./Harness")
local check = Harness.check
-- Virtual clock 5 minutes past a scheduled storm, so only forced storms are active.
local h = Harness.boot({baseTime = 1793750400 + 300}) -- Studio mode
local e = h.engine
local p = h:join(9501)
e.advance(1)
h:send(p, "TestKit", {op = "cash"}); e.advance(0.3)
check(h:state(p).tycoon.cash >= 500000, "F6 grants the next zone's cost")
h:send(p, "Tycoon", {op = "zone"}); e.advance(0.3)
check(h:state(p).tycoon.zone == 2, "zone bought with test cash")
h:send(p, "TestKit", {op = "storm"}); e.advance(1.5)
check(h:state(p).tycoon.storm == "storm", "F7 forces a storm")
h:send(p, "TestKit", {op = "storm"}); e.advance(1.5)
check(h:state(p).tycoon.storm == "mega", "F7 again forces a mega storm")
h:send(p, "TestKit", {op = "storm"}); e.advance(1.5)
check(h:state(p).tycoon.storm == nil, "F7 a third time ends it")
h:send(p, "TestKit", {op = "storm"}); e.advance(62)
check(h:state(p).tycoon.storm == nil, "forced storm expires after 60 s")
h:send(p, "TestKit", "junk"); h:send(p, "TestKit", {op = 5}); e.advance(0.3)
h:assertClean("test kit")
print("PASS ScenarioS_TestKit: " .. Harness.count() .. " checks")
