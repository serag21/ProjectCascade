-- Hype release (H1-H3): the pen-and-income economy. Pure and engine-independent;
-- Main owns time, sessions and saving. All amounts are server-computed from the
-- profile; nothing here ever accepts a client number.
--
-- profile.tycoon = {cash, earned, pen = {entry...}, slots, rebirths, zone (highest
--   unlocked, 1..3), gift = {day, count}, codes = {[code]=true}, receipts = {id...}}
-- Pen entries are Traits.encode strings ("pip.321g").
local Traits = if script then require(script.Parent.Traits) else require("./Traits")
local Tycoon = {}

Tycoon.MAX_CASH = 1e15
Tycoon.SLOT_BASE = 10
Tycoon.SLOT_STEP = 2
Tycoon.SLOT_MAX = 40
Tycoon.SELL_SECONDS = 20 -- a sold Spark pays 20 s of its income at once
Tycoon.OFFLINE_CAP = 7200 -- 2 h of offline income at full rate
-- Paced by tools/economy_sim.py (median: zone 2 ~10 min, zone 3 ~38 min,
-- rebirth 1 ~56 min, rebirth 2 ~1.7 h at 18 catches per 2-minute round).
Tycoon.ZONE_COST = {0, 500000, 150000000}
Tycoon.ZONE_NAMES = {"Pop Meadow", "Fizz Canyon", "Aurora Arcade"} -- = Config.Biomes names
Tycoon.REBIRTH_BASE = 3e9
Tycoon.REBIRTH_GROWTH = 12
Tycoon.REBIRTH_BONUS = 0.5 -- +50 % income per rebirth
Tycoon.MAX_RECEIPTS = 100
Tycoon.MAX_CODES = 64
Tycoon.FRIEND_BONUS = 0.1
Tycoon.FRIEND_MAX = 3
-- Daily Gift calendar: day index within a 7-day cycle -> minutes of income (min $).
-- Missing a day never resets anything: the calendar only advances on a claim.
Tycoon.GIFT = {
	{minutes = 1, min = 200}, {minutes = 1.5, min = 300}, {minutes = 2, min = 400}, {minutes = 2.5, min = 500},
	{minutes = 3, min = 700}, {minutes = 4, min = 900}, {minutes = 8, min = 2000},
}

local function num(v, lo, hi, default)
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return default end
	return math.clamp(v, lo, hi)
end
local function int(v, lo, hi, default)
	return math.floor(num(v, lo, hi, default))
end

function Tycoon.new()
	return {cash = 0, earned = 0, pen = {}, slots = Tycoon.SLOT_BASE, rebirths = 0, zone = 1,
		gift = {day = 0, count = 0}, codes = {}, receipts = {}, dex = {}, buddies = {}}
end
Tycoon.MAX_BUDDIES = 4
Tycoon.MAX_DEX_SPECIES = 32

-- Whitelist: unknown keys are dropped, every value is bounded.
function Tycoon.sanitize(raw)
	local t = Tycoon.new()
	if type(raw) ~= "table" then return t end
	t.cash = num(raw.cash, 0, Tycoon.MAX_CASH, 0)
	t.earned = num(raw.earned, 0, Tycoon.MAX_CASH * 1000, 0)
	t.slots = int(raw.slots, Tycoon.SLOT_BASE, Tycoon.SLOT_MAX + 6, Tycoon.SLOT_BASE)
	t.rebirths = int(raw.rebirths, 0, 1000, 0)
	t.zone = int(raw.zone, 1, #Tycoon.ZONE_COST, 1)
	if type(raw.pen) == "table" then
		for i = 1, math.min(#raw.pen, Tycoon.SLOT_MAX + 6) do
			local item = Traits.decode(raw.pen[i])
			if item then table.insert(t.pen, Traits.encode(item.species, item, item.golden)) end
		end
	end
	if type(raw.gift) == "table" then
		t.gift.day = int(raw.gift.day, 0, 1e7, 0)
		t.gift.count = int(raw.gift.count, 0, 1e6, 0)
	end
	if type(raw.codes) == "table" then
		local n = 0
		for code, v in pairs(raw.codes) do
			if v == true and type(code) == "string" and #code <= 24 and n < Tycoon.MAX_CODES then t.codes[code] = true; n += 1 end
		end
	end
	-- Phase C: Sparkdex bitmasks (species -> rarities banked) and Buddy entries.
	if type(raw.dex) == "table" then
		local n = 0
		for id, v in pairs(raw.dex) do
			if n >= Tycoon.MAX_DEX_SPECIES then break end
			if type(id) == "string" and #id <= 24 and string.match(id, "^[%a_]+$") and type(v) == "number" and v == v and v >= 1 then
				t.dex[id] = math.clamp(math.floor(v), 0, 127); n += 1
			end
		end
	end
	if type(raw.buddies) == "table" then
		for i = 1, math.min(#raw.buddies, Tycoon.MAX_BUDDIES) do
			local item = Traits.decode(raw.buddies[i])
			if item then table.insert(t.buddies, Traits.encode(item.species, item, item.golden)) end
		end
	end
	if type(raw.receipts) == "table" then
		for i = math.max(1, #raw.receipts - Tycoon.MAX_RECEIPTS + 1), #raw.receipts do
			local id = raw.receipts[i]
			if type(id) == "string" and #id <= 128 then table.insert(t.receipts, id) end -- same bound as Shop.decide
		end
	end
	return t
end

-- catalog: {[speciesId] = {value = n, zone = 1..3}}.
function Tycoon.rateOf(catalog, entry)
	local item = if type(entry) == "string" then Traits.decode(entry) else entry
	if not item then return 0 end
	local def = catalog[item.species]
	if not def then return 0 end
	return Traits.income(def.value, item, def.zone)
end

function Tycoon.penRate(t, catalog)
	local total = 0
	for _, entry in ipairs(t.pen) do total += Tycoon.rateOf(catalog, entry) end
	return total
end

-- ctx: {double = bool (2x Cash pass), vip = bool, friends = n, mega = bool,
--   bonus = additive collection bonus (Sparkdex milestones + Buddy powers, 0.1 = +10%)}
function Tycoon.multiplier(t, ctx)
	ctx = ctx or {}
	local m = 1 + Tycoon.REBIRTH_BONUS * t.rebirths
	if ctx.double then m *= 2 end
	if ctx.vip then m *= 1.25 end
	m *= 1 + Tycoon.FRIEND_BONUS * math.min(Tycoon.FRIEND_MAX, math.max(0, ctx.friends or 0))
	if ctx.mega then m *= 3 end
	m *= 1 + math.clamp(ctx.bonus or 0, 0, 5)
	return m
end

function Tycoon.addCash(t, amount)
	amount = num(amount, 0, Tycoon.MAX_CASH, 0)
	local before = t.cash
	t.cash = math.min(Tycoon.MAX_CASH, t.cash + amount)
	t.earned = math.min(Tycoon.MAX_CASH * 1000, t.earned + (t.cash - before))
	return t.cash - before
end

function Tycoon.spend(t, amount)
	if type(amount) ~= "number" or amount ~= amount or amount < 0 or t.cash < amount then return false end
	t.cash -= amount
	return true
end

-- Bank: new Sparks go into the pen. When it is full, a new Spark replaces the
-- weakest one if it earns more (the weaker one is sold), otherwise it is sold.
-- No inventory chores. -> {placed, replaced, sold, soldCash, best = entry|nil, bestRate}
-- opts.protect: pen entries never auto-sold (Buddies); opts.sellBonus: +fraction
-- on sold Sparks (Bubble Bounty).
function Tycoon.deposit(t, catalog, entries, slots, opts)
	slots = slots or t.slots
	opts = opts or {}
	local protect = {}
	for _, e in ipairs(opts.protect or {}) do protect[e] = (protect[e] or 0) + 1 end
	local out = {placed = 0, replaced = 0, sold = 0, soldCash = 0, best = nil, bestRate = 0}
	for _, raw in ipairs(entries) do
		local item = Traits.decode(raw)
		if not item or not catalog[item.species] then continue end
		local entry = Traits.encode(item.species, item, item.golden)
		local rate = Tycoon.rateOf(catalog, entry)
		if rate > out.bestRate then out.best, out.bestRate = entry, rate end
		if #t.pen < slots then
			table.insert(t.pen, entry); out.placed += 1
		else
			local weakest, weakestRate = nil, math.huge
			local skip = table.clone(protect)
			for i, e in ipairs(t.pen) do
				if (skip[e] or 0) > 0 then
					skip[e] -= 1
				else
					local r = Tycoon.rateOf(catalog, e)
					if r < weakestRate then weakest, weakestRate = i, r end
				end
			end
			if weakest and rate > weakestRate then
				t.pen[weakest] = entry
				out.replaced += 1
				out.soldCash += weakestRate * Tycoon.SELL_SECONDS
			else
				out.sold += 1
				out.soldCash += rate * Tycoon.SELL_SECONDS
			end
		end
	end
	if out.soldCash > 0 then out.soldCash = Tycoon.addCash(t, out.soldCash * (1 + math.clamp(opts.sellBonus or 0, 0, 1))) end
	return out
end

-- Pen sorted best first (display order); returns a new array.
function Tycoon.sorted(t, catalog)
	local list = table.clone(t.pen)
	table.sort(list, function(a, b)
		local ra, rb = Tycoon.rateOf(catalog, a), Tycoon.rateOf(catalog, b)
		if ra ~= rb then return ra > rb end
		return a < b
	end)
	return list
end

-- Offline income at full rate, capped. -> amount, seconds counted
function Tycoon.offline(lastSeen, now, rate, extraCap)
	if type(lastSeen) ~= "number" or lastSeen <= 0 or type(now) ~= "number" or now <= lastSeen then return 0, 0 end
	local seconds = math.min(now - lastSeen, Tycoon.OFFLINE_CAP + num(extraCap, 0, 3600, 0))
	return math.floor(num(rate, 0, Tycoon.MAX_CASH, 0) * seconds), seconds
end

---------------------------------------------------------------- sinks
function Tycoon.slotCost(slots)
	if slots >= Tycoon.SLOT_MAX then return nil end
	local step = (slots - Tycoon.SLOT_BASE) / Tycoon.SLOT_STEP
	return math.floor(150 * 1.6 ^ step / 10 + 0.5) * 10
end
function Tycoon.buySlots(t)
	local cost = Tycoon.slotCost(t.slots)
	if not cost then return false, "Pen is full size!" end
	if not Tycoon.spend(t, cost) then return false, "Need " .. Traits.money(cost) end
	t.slots += Tycoon.SLOT_STEP
	return true, string.format("Pen +%d slots (%d)", Tycoon.SLOT_STEP, t.slots)
end

function Tycoon.zoneCost(zone) return Tycoon.ZONE_COST[zone] end
function Tycoon.unlockZone(t, zone)
	local cost = Tycoon.ZONE_COST[zone]
	if not cost or zone ~= t.zone + 1 then return false, "Unlock the zones in order" end
	if not Tycoon.spend(t, cost) then return false, "Need " .. Traits.money(cost) end
	t.zone = zone
	return true, Tycoon.ZONE_NAMES[zone] .. " unlocked!"
end

-- Paid "Unlock Next Zone" (Shop.skip_zone): opens the next zone without spending.
function Tycoon.grantZone(t)
	if t.zone >= #Tycoon.ZONE_COST then return false end
	t.zone += 1
	return true
end

function Tycoon.rebirthCost(rebirths) return Tycoon.REBIRTH_BASE * Tycoon.REBIRTH_GROWTH ^ rebirths end
-- Rebirth: cash and zones reset; the pen and its Sparks are kept; +50 % income forever.
function Tycoon.rebirth(t)
	local cost = Tycoon.rebirthCost(t.rebirths)
	if t.cash < cost then return false, "Need " .. Traits.money(cost) .. " to rebirth" end
	t.cash = 0; t.zone = 1; t.rebirths += 1
	return true, string.format("REBIRTH %d! Income x%.1f forever", t.rebirths, 1 + Tycoon.REBIRTH_BONUS * t.rebirths)
end

---------------------------------------------------------------- free rewards
-- day: integer day number (os.time() // 86400). rate: current $/s (after multipliers).
function Tycoon.giftReady(t, day) return t.gift.day ~= day end
function Tycoon.giftAmount(t, rate)
	local g = Tycoon.GIFT[t.gift.count % #Tycoon.GIFT + 1]
	return math.max(g.min, math.floor(num(rate, 0, Tycoon.MAX_CASH, 0) * g.minutes * 60)), t.gift.count % #Tycoon.GIFT + 1
end
function Tycoon.claimGift(t, day, rate)
	if not Tycoon.giftReady(t, day) then return false, "Come back tomorrow!", 0 end
	local amount, index = Tycoon.giftAmount(t, rate)
	t.gift.day = day; t.gift.count += 1
	local added = Tycoon.addCash(t, amount)
	return true, string.format("Daily Gift day %d: +%s", index, Traits.money(added)), added
end

-- codes: {[CODE] = {minutes = n, min = n, expires = unix|nil}} (Config.Codes).
function Tycoon.redeem(t, input, codes, rate, now)
	if type(input) ~= "string" or #input < 2 or #input > 24 then return false, "Invalid code", 0 end
	local code = string.upper((string.gsub(input, "%s", "")))
	local def = codes[code]
	if not def or (def.expires and now and now > def.expires) then return false, "Invalid or expired code", 0 end
	if t.codes[code] then return false, "Code already used", 0 end
	local count = 0
	for _ in pairs(t.codes) do count += 1 end
	if count >= Tycoon.MAX_CODES then return false, "Code limit reached", 0 end
	t.codes[code] = true
	local added = Tycoon.addCash(t, math.max(def.min or 0, math.floor(num(rate, 0, Tycoon.MAX_CASH, 0) * (def.minutes or 0) * 60)))
	return true, "Code redeemed: +" .. Traits.money(added), added
end

-- Receipt idempotency for developer products (ProcessReceipt).
function Tycoon.hasReceipt(t, id)
	return table.find(t.receipts, id) ~= nil
end
function Tycoon.recordReceipt(t, id)
	if Tycoon.hasReceipt(t, id) then return false end
	table.insert(t.receipts, id)
	while #t.receipts > Tycoon.MAX_RECEIPTS do table.remove(t.receipts, 1) end
	return true
end

return Tycoon
