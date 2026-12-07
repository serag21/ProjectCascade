--!nocheck
-- (q) Hype release H2: passes and developer products through the real server
-- code on the production (non-Studio) path, with test-only IDs patched in.
-- Fake MarketplaceService: ownership table + direct ProcessReceipt invocation.
-- NOT the real Roblox purchase flow, prices, or receipt retry timing.
local Harness = require("./Harness")
local check = Harness.check
local IDS = "return {passes = {double = 111, vip = 222, mega = 333, swift = 444}, "
	.. "products = {cash_s = 901, cash_m = 902, cash_l = 903, skip_zone = 904}}"
local h = Harness.boot({studio = false, patch = {["ReplicatedStorage/Spark/MonetizationIds.luau"] = IDS}})
local e = h.engine
e.ownedPasses[7001] = {[222] = true, [444] = true} -- VIP + Swift Boots
local vip = h:join(7001)
local plain = h:join(7002)
e.advance(2)
h:assertClean("join with passes")
local function tycoon(p) return h:state(p).tycoon end
local function humanoid(p) return p.Character and p.Character:FindFirstChildOfClass("Humanoid") end
local tv, tp = tycoon(vip), tycoon(plain)
check(tv.shop == true and tp.shop == true, "Shop enabled once IDs exist")
check(tv.passes.vip == true and tv.passes.swift == true and not tv.passes.double, "Owned passes loaded on join")
check(not tp.passes.vip and not tp.passes.mega, "No passes for the plain player")
check(tv.bonusSlots == 6 and tp.bonusSlots == 0, "VIP +6 pen slots")
check(vip:GetAttribute("SparkVip") == true and vip:GetAttribute("SparkLasso") == "rainbow", "VIP tag and rainbow lasso")
check(humanoid(vip).WalkSpeed == humanoid(plain).WalkSpeed + 4, "Swift Boots +4 walk speed")
local vs, ps = h:state(vip), h:state(plain)
check(math.abs((ps.stats.dashRecharge - vs.stats.dashRecharge) - 0.4) < 1e-6, "Swift Boots dash recharge -0.4 s")
-- VIP multiplier: same pen, 1.25x income.
check(math.abs(tv.mult / tp.mult - 1.25) < 1e-6, "VIP x1.25 income (" .. tv.mult .. " vs " .. tp.mult .. ")")

-- Pass purchase: the event alone is not proof; ownership is re-checked.
local capacityBefore = h:state(plain).capacity
e.passPromptFinished(plain, 333, true)
e.advance(0.5)
check(not tycoon(plain).passes.mega, "Prompt-finished without ownership grants nothing")
e.passPromptFinished(plain, 999, true)
e.passPromptFinished(plain, 333, false)
e.advance(0.5)
check(not tycoon(plain).passes.mega, "Unknown pass / cancelled prompt ignored")
e.ownedPasses[7002] = {[333] = true}
e.passPromptFinished(plain, 333, true)
e.advance(1)
check(tycoon(plain).passes.mega == true, "Mega Lasso granted after verified purchase")
check(h:state(plain).capacity == capacityBefore + 2, "Mega Lasso +2 carry")
check(plain:GetAttribute("SparkLasso") == "gold", "Golden lasso")
check(#h:feedbackOf(plain, "Tycoon") >= 1, "Thank-you feedback")

-- Developer products.
local cash0 = tycoon(plain).cash
check(e.processReceipt({PurchaseId = "r-1", PlayerId = 7002, ProductId = 901, CurrencySpent = 49}) == "PurchaseGranted", "Cash Pouch granted")
e.advance(0.5)
local cash1 = tycoon(plain).cash
check(cash1 - cash0 >= 5000, "Cash Pouch credited (" .. (cash1 - cash0) .. ")")
check(e.processReceipt({PurchaseId = "r-1", PlayerId = 7002, ProductId = 901}) == "PurchaseGranted", "Duplicate receipt acknowledged")
e.advance(0.5)
check(tycoon(plain).cash - cash1 < 5000, "Duplicate receipt pays nothing")
check(e.processReceipt({PurchaseId = "r-2", PlayerId = 7002, ProductId = 55555}) == "NotProcessedYet", "Unknown product not acknowledged")
check(e.processReceipt({PurchaseId = "r-3", PlayerId = 424242, ProductId = 901}) == "NotProcessedYet", "Absent player not acknowledged")
-- Store-tab purchase: ProcessReceipt fires on join, before the profile loads
-- (two injected DataStore failures keep the load retrying). The callback must
-- wait for the profile rather than return NotProcessedYet, which the platform
-- would not retry until the next purchase or rejoin.
e.storeFailures = 2
local late = e.addPlayer(7009, "LateBuyer")
check(h:state(late) == nil or not h:state(late).ready, "Buyer still loading when the receipt arrives")
check(e.processReceipt({PurchaseId = "r-join", PlayerId = 7009, ProductId = 901}) == "PurchaseGranted", "Receipt on join waits for the profile, then grants")
check(tycoon(late).cash >= 5000, "Join receipt paid the Cash Pouch")
e.storeFailures = 0
check(e.processReceipt({PurchaseId = 7, PlayerId = 7002, ProductId = 901}) == "NotProcessedYet", "Malformed receipt not acknowledged")
check(e.processReceipt({PurchaseId = "r-4", PlayerId = 7002, ProductId = 904}) == "PurchaseGranted" and tycoon(plain).zone == 2, "Unlock Next Zone")

-- Save failure: not acknowledged; the platform's retry grants exactly once.
e.storeFailures = 1000
local cash2 = tycoon(plain).cash
check(e.processReceipt({PurchaseId = "r-5", PlayerId = 7002, ProductId = 902}) == "NotProcessedYet", "Failed save -> NotProcessedYet")
e.storeFailures = 0
e.advance(1)
local cash3 = tycoon(plain).cash
check(e.processReceipt({PurchaseId = "r-5", PlayerId = 7002, ProductId = 902}) == "PurchaseGranted", "Retry acknowledged after save")
e.advance(0.5)
local sackOnce = cash3 - cash2
check(sackOnce >= 20000 and tycoon(plain).cash - cash3 < 20000, "Cash Sack paid exactly once across the retry")

-- The Studio-only test kit is refused on a live (non-Studio) server.
local cashTk = tycoon(plain).cash
h:send(plain, "TestKit", {op = "cash"}); h:send(plain, "TestKit", {op = "storm"}); e.advance(0.5)
local studioMsg = false
for _, f in ipairs(h:feedbackOf(plain)) do if string.find(f.text or "", "STUDIO TEST", 1, true) then studioMsg = true end end
check(tycoon(plain).cash - cashTk < 100000 and not studioMsg, "TestKit refused outside Studio")
-- The receipt ids are in the saved profile.
local profiles = e.stores["global:SparkStampedeProfiles_v1:global"]
local record = e.recOf(profiles).internal.values["player:7002"]
local receipts = record and record.data and record.data.tycoon and record.data.tycoon.receipts or {}
check(table.find(receipts, "r-1") and table.find(receipts, "r-4") and table.find(receipts, "r-5"), "Receipts persisted")
-- Ownership lookups are bounded: one call per enabled pass per join, three joins (+ verifications).
check(e.ownsCalls <= 4 * 3 + 3, "Bounded ownership calls (" .. e.ownsCalls .. ")")
-- Client: the SHOP button appears once IDs exist; the panel builds every row
-- and its buttons prompt purchases without script errors.
local c = e.addPlayer(7003)
e.ownedPasses[7003] = {[111] = true}
e.spawnCharacter(c)
e.startClient(c)
e.advance(4)
h:assertClean("client boot with shop")
local function find(name, class)
	for _, d in ipairs(c.PlayerGui:GetDescendants()) do
		if d.Name == name and d:IsA(class) then return d end
	end
end
local shopButton = find("SHOP", "TextButton")
check(shopButton ~= nil and shopButton.Visible == true, "SHOP button visible")
e.asClient(c, function() e.fire(e.eventSignal(shopButton, "Activated")) end)
e.advance(1)
local rows, owned, prices = 0, 0, 0
for _, d in ipairs(c.PlayerGui:GetDescendants()) do
	if d:IsA("TextButton") and d.Text == "OWNED ✓" then owned += 1 end
	if d:IsA("TextButton") and string.sub(d.Text, 1, 3) == "R$ " then
		prices += 1
		e.asClient(c, function() e.fire(e.eventSignal(d, "Activated")) end)
	end
	if d:IsA("TextLabel") and (string.find(d.Text, "cash right now", 1, true) or string.find(d.Text, "Unlock ", 1, true)) then rows += 1 end
end
e.advance(0.5)
check(owned == 1 and prices == 7, "3 passes for sale + 1 owned + 4 products (" .. owned .. "/" .. prices .. ")")
check(rows >= 4, "Products show their exact reward (" .. rows .. ")")
check((e.calls["MarketplaceService.GetProductInfoAsync"] or 0) >= 7, "Live prices requested")
-- PEN -> SEE ODDS and ZONES panels build without errors and show the tables.
local function click(name)
	for _, d in ipairs(c.PlayerGui:GetDescendants()) do
		if d:IsA("TextButton") and (d.Name == name or d.Text == name) and d.Visible then
			e.asClient(c, function() e.fire(e.eventSignal(d, "Activated")) end)
			e.advance(0.3)
			return true
		end
	end
	return false
end
check(click("PEN") and click("SEE ODDS"), "PEN -> SEE ODDS")
local oddsRows = 0
for _, d in ipairs(c.PlayerGui:GetDescendants()) do
	if d:IsA("TextLabel") and (string.find(d.Text, "Mythic", 1, true) or string.find(d.Text, "Secret", 1, true)) and string.find(d.Text, "%", 1, true) then oddsRows += 1 end
end
check(oddsRows >= 2, "odds table lists Mythic and Secret with percentages (" .. oddsRows .. ")")
check(click("ZONES"), "ZONES panel opens")
local zoneRows = 0
for _, d in ipairs(c.PlayerGui:GetDescendants()) do
	if d:IsA("TextLabel") and string.find(d.Text, "Sparks here earn", 1, true) then zoneRows += 1 end
end
check(zoneRows == 3, "three zones listed (" .. zoneRows .. ")")
h:assertClean("shop scenario")
print("PASS ScenarioQ_Shop: " .. Harness.count() .. " checks")
