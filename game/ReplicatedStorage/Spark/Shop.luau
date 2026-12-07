-- Hype release (H2): the store catalog and every purchase rule, pure and
-- engine-independent. Main owns MarketplaceService, sessions and saving.
--
-- Policy (docs/GAME1_HYPE_PLAN.md section 3): guaranteed items only. No paid
-- randomness, no luck boosts, no countdown sales, no fake scarcity. Every item
-- states exactly what it does. Items without a real ID (0) are hidden and
-- refused, so nothing can be sold before the owner creates it.
local Ids = if script then require(script.Parent.MonetizationIds) else require("./MonetizationIds")
local Shop = {}

-- Passes: permanent, one-time. `price` is the intended Robux list price shown
-- until the live price is read from the platform.
Shop.PASSES = {
	{key = "double", name = "2x Cash", price = 399, icon = "💰",
		lines = {"Every Spark in your pen earns double cash, forever."}},
	{key = "vip", name = "VIP", price = 349, icon = "👑",
		lines = {"+6 pen slots", "+25% cash", "VIP tag and a rainbow lasso"}},
	{key = "mega", name = "Mega Lasso", price = 249, icon = "🪢",
		lines = {"Carry +2 Sparks per trip", "Snap reach +1 stud", "Golden lasso"}},
	{key = "swift", name = "Swift Boots", price = 199, icon = "👟",
		lines = {"Run speed +4", "Dash recharges 0.4 s faster"}},
}
-- Developer products: repeatable, each one a fixed, stated amount.
Shop.PRODUCTS = {
	{key = "cash_s", name = "Cash Pouch", price = 49, minutes = 10, min = 5000},
	{key = "cash_m", name = "Cash Sack", price = 149, minutes = 35, min = 20000},
	{key = "cash_l", name = "Cash Vault", price = 399, minutes = 100, min = 60000},
	{key = "skip_zone", name = "Unlock Next Zone", price = 99, fallbackMinutes = 100, fallbackMin = 60000},
}
Shop.EFFECTS = {
	vip = {slots = 6, income = 1.25},
	mega = {capacity = 2, snap = 1},
	swift = {walk = 4, recharge = 0.4},
}

local byKey = {}
for _, item in ipairs(Shop.PASSES) do byKey[item.key] = item end
for _, item in ipairs(Shop.PRODUCTS) do byKey[item.key] = item end

local function validId(v) return type(v) == "number" and v == v and v >= 1 and v < 2 ^ 53 and v % 1 == 0 end

function Shop.passId(key) local id = Ids.passes[key]; return if validId(id) then id else nil end
function Shop.productId(key) local id = Ids.products[key]; return if validId(id) then id else nil end
function Shop.item(key) return byKey[key] end

-- Reverse lookups for receipts and pass prompts. Unknown or disabled -> nil.
function Shop.productKey(productId)
	if not validId(productId) then return nil end
	for key, id in pairs(Ids.products) do if id == productId then return key end end
	return nil
end
function Shop.passKey(passId)
	if not validId(passId) then return nil end
	for key, id in pairs(Ids.passes) do if id == passId then return key end end
	return nil
end

-- Anything for sale at all? (The SHOP button hides while nothing is set up.)
function Shop.anyEnabled()
	for _, item in ipairs(Shop.PASSES) do if Shop.passId(item.key) then return true end end
	for _, item in ipairs(Shop.PRODUCTS) do if Shop.productId(item.key) then return true end end
	return false
end

-- Cash for a cash product: N minutes of the player's base income (no storm
-- boost), with a floor so a brand-new player still gets something real.
function Shop.cashFor(key, rate)
	local item = byKey[key]
	if not item or not item.minutes then return 0 end
	rate = if type(rate) == "number" and rate == rate and rate >= 0 and rate < 1e15 then rate else 0
	return math.floor(math.max(item.min, rate * item.minutes * 60))
end

-- Pass effects for a session's owned passes. All additive/bounded.
function Shop.effects(passes)
	passes = type(passes) == "table" and passes or {}
	local e = {slots = 0, capacity = 0, snap = 0, walk = 0, recharge = 0}
	if passes.vip == true then e.slots += Shop.EFFECTS.vip.slots end
	if passes.mega == true then e.capacity += Shop.EFFECTS.mega.capacity; e.snap += Shop.EFFECTS.mega.snap end
	if passes.swift == true then e.walk += Shop.EFFECTS.swift.walk; e.recharge += Shop.EFFECTS.swift.recharge end
	return e
end

-- Receipt decision (pure). info = ProcessReceipt receipt table. Returns one of:
--   "grant", key  -> apply the reward, record the PurchaseId, save, then Granted
--   "duplicate"   -> already granted in this profile: save again, then Granted
--   "closed"      -> the platform marks the receipt not Open: nothing owed
--   "unknown"     -> product not in this build's catalog: NotProcessedYet
--   "malformed"   -> bad receipt: NotProcessedYet
function Shop.decide(info, hasReceipt)
	if type(info) ~= "table" or type(info.PurchaseId) ~= "string" or #info.PurchaseId == 0 or #info.PurchaseId > 128 then
		return "malformed"
	end
	if not validId(info.PlayerId) then return "malformed" end
	if hasReceipt(info.PurchaseId) then return "duplicate" end
	-- Newer receipts may carry a status; only an Open receipt is owed a grant.
	if info.Status ~= nil then
		local status = tostring(info.Status)
		if not string.find(status, "Open", 1, true) then return "closed" end
	end
	local key = Shop.productKey(info.ProductId)
	if not key then return "unknown" end
	return "grant", key
end

-- Apply a product to the tycoon state (pure). zoneUnlock(t) unlocks the next
-- zone or returns false when there is none. Returns a player-facing message.
function Shop.apply(t, key, rate, addCash, zoneUnlock)
	local item = byKey[key]
	if not item then return nil end
	if key == "skip_zone" then
		if zoneUnlock(t) then return "Next zone unlocked!" end
		-- Every zone is already open: never sell nothing. Pay the fallback cash.
		local cash = math.floor(math.max(item.fallbackMin, (rate or 0) * item.fallbackMinutes * 60))
		addCash(t, cash)
		return "All zones are open, so here is cash instead!", cash
	end
	local cash = Shop.cashFor(key, rate)
	addCash(t, cash)
	return item.name .. "!", cash
end

return Shop
