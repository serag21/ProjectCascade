-- Hype release (H1): every wild Spark rolls a rarity, a size and a mutation when it
-- spawns. Earned randomness only: the server rolls, nothing is sold that changes the
-- odds (GAME1_HYPE_PLAN.md §3), and the full odds table is shown to every player in
-- the album ("Odds") because kids should be able to see what they are chasing.
-- Pure and engine-independent.
local Traits = {}

-- weight: relative spawn weight; mult: income multiplier; flee: flee-speed bonus
-- (rarer Sparks are harder to ring, so the ladder is also a skill ladder).
Traits.RARITIES = {
	{id = "common", name = "Common", weight = 600, mult = 1, flee = 0, color = {235, 235, 235}},
	{id = "uncommon", name = "Uncommon", weight = 250, mult = 2.5, flee = 0, color = {120, 230, 120}},
	{id = "rare", name = "Rare", weight = 100, mult = 6, flee = 0, color = {90, 170, 255}},
	{id = "epic", name = "Epic", weight = 35, mult = 15, flee = 0.04, color = {190, 110, 255}},
	{id = "legendary", name = "Legendary", weight = 12, mult = 40, flee = 0.07, color = {255, 190, 40}},
	{id = "mythic", name = "Mythic", weight = 2.7, mult = 120, flee = 0.1, color = {255, 70, 120}},
	{id = "secret", name = "Secret", weight = 0.3, mult = 500, flee = 0.12, color = {20, 20, 30}},
}
Traits.SIZES = {
	{id = "tiny", name = "Tiny", weight = 15, mult = 0.6, scale = 0.75},
	{id = "normal", name = "", weight = 60, mult = 1, scale = 1},
	{id = "big", name = "Big", weight = 18, mult = 1.6, scale = 1.3},
	{id = "huge", name = "Huge", weight = 6, mult = 3, scale = 1.6},
	{id = "colossal", name = "Colossal", weight = 1, mult = 8, scale = 2},
}
Traits.MUTATIONS = {
	{id = "none", name = "", weight = 92, mult = 1},
	{id = "gold", name = "Gold", weight = 6, mult = 3, color = {255, 210, 60}},
	{id = "rainbow", name = "Rainbow", weight = 2, mult = 8, color = {255, 120, 200}},
}
Traits.GOLDEN_MULT = 5 -- Golden Runaway Sparks
-- Zone income scale (Meadow, Canyon, Aurora): each zone is a step up the ladder.
Traits.ZONE_MULT = {1, 25, 600}
-- Storm weights: rare and better are boosted for everyone in the server (free event).
Traits.STORM_BOOST = {storm = 2.5, mega = 5}

local function pick(list, roll, boostFrom, boost)
	local total = 0
	for i, item in ipairs(list) do total += item.weight * (if boostFrom and i >= boostFrom then boost else 1) end
	local target = roll * total
	for i, item in ipairs(list) do
		target -= item.weight * (if boostFrom and i >= boostFrom then boost else 1)
		if target < 0 then return i end
	end
	return #list
end

-- Pure: odds as percentages (for the in-game odds panel). mode: nil | "storm" | "mega".
function Traits.odds(list, mode)
	local boost = mode and Traits.STORM_BOOST[mode] or 1
	local boostFrom = if list == Traits.RARITIES and boost ~= 1 then 3 else nil
	local total = 0
	for i, item in ipairs(list) do total += item.weight * (if boostFrom and i >= boostFrom then boost else 1) end
	local out = {}
	for i, item in ipairs(list) do
		out[i] = {id = item.id, name = item.name, percent = 100 * item.weight * (if boostFrom and i >= boostFrom then boost else 1) / total}
	end
	return out
end

-- next(): a function returning uniform [0,1). mode: nil | "storm" | "mega".
-- -> {r, s, m} 1-based indices.
function Traits.roll(next, mode)
	local boost = mode and Traits.STORM_BOOST[mode] or 1
	return {
		r = pick(Traits.RARITIES, next(), if boost ~= 1 then 3 else nil, boost),
		s = pick(Traits.SIZES, next()),
		m = pick(Traits.MUTATIONS, next()),
	}
end

Traits.PLAIN = {r = 1, s = 2, m = 1}

-- Sanitize any traits-like table to valid indices (never trusts input shape).
function Traits.clean(t)
	if type(t) ~= "table" then return {r = 1, s = 2, m = 1} end
	local function idx(v, n, default)
		if type(v) ~= "number" or v ~= v or v % 1 ~= 0 or v < 1 or v > n then return default end
		return v
	end
	return {r = idx(t.r, #Traits.RARITIES, 1), s = idx(t.s, #Traits.SIZES, 2), m = idx(t.m, #Traits.MUTATIONS, 1)}
end

-- One wire byte (HerdNet v3): rarity 3 bits | size 3 bits | mutation 2 bits.
function Traits.toByte(t)
	t = Traits.clean(t)
	return (t.r - 1) * 32 + (t.s - 1) * 4 + (t.m - 1)
end
function Traits.fromByte(b)
	if type(b) ~= "number" or b ~= b then return Traits.clean(nil) end
	b = math.clamp(math.floor(b), 0, 255)
	return Traits.clean({r = math.floor(b / 32) + 1, s = math.floor(b / 4) % 8 + 1, m = b % 4 + 1})
end

-- Carry / pen entry string: "<species>.<r><s><m>[g]" e.g. "pip.321g".
-- Legacy carry entries ("pip", "*pip") decode as plain (golden for "*").
function Traits.encode(species, t, golden)
	t = Traits.clean(t)
	return species .. "." .. t.r .. t.s .. t.m .. (if golden then "g" else "")
end
function Traits.decode(entry)
	if type(entry) ~= "string" or #entry > 40 then return nil end
	if string.sub(entry, 1, 1) == "*" then
		local id = string.sub(entry, 2)
		if string.match(id, "^[%a_]+$") then return {species = id, r = 1, s = 2, m = 1, golden = true} end
		return nil
	end
	if string.match(entry, "^[%a_]+$") then return {species = entry, r = 1, s = 2, m = 1, golden = false} end
	local id, r, s, m, g = string.match(entry, "^([%a_]+)%.(%d)(%d)(%d)(g?)$")
	if not id then return nil end
	local t = Traits.clean({r = tonumber(r), s = tonumber(s), m = tonumber(m)})
	return {species = id, r = t.r, s = t.s, m = t.m, golden = g == "g"}
end

-- $ per second for one Spark. value: species base value; zone: 1..3.
function Traits.income(value, item, zone)
	local t = Traits.clean(item)
	local base = (if type(value) == "number" and value > 0 then value else 1) * (Traits.ZONE_MULT[zone or 1] or 1)
	local rate = base * Traits.RARITIES[t.r].mult * Traits.SIZES[t.s].mult * Traits.MUTATIONS[t.m].mult
	if type(item) == "table" and item.golden then rate *= Traits.GOLDEN_MULT end
	return rate
end

-- "LEGENDARY Huge Gold" style label pieces.
function Traits.label(item)
	local t = Traits.clean(item)
	local parts = {}
	if type(item) == "table" and item.golden then table.insert(parts, "Golden") end
	if Traits.MUTATIONS[t.m].name ~= "" then table.insert(parts, Traits.MUTATIONS[t.m].name) end
	if Traits.SIZES[t.s].name ~= "" then table.insert(parts, Traits.SIZES[t.s].name) end
	return string.upper(Traits.RARITIES[t.r].name), table.concat(parts, " ")
end

-- Short money text: 950 -> "$950", 12345 -> "$12.3K", 4.2e9 -> "$4.2B".
local SUFFIX = {{1e15, "Qa"}, {1e12, "T"}, {1e9, "B"}, {1e6, "M"}, {1e3, "K"}}
function Traits.money(n)
	if type(n) ~= "number" or n ~= n then return "$0" end
	local sign = if n < 0 then "-" else ""
	n = math.abs(n)
	for _, s in ipairs(SUFFIX) do
		if n >= s[1] then
			local v = n / s[1]
			local text = if v >= 100 then string.format("%d", math.floor(v)) else string.format("%.1f", math.floor(v * 10) / 10)
			text = string.gsub(text, "%.0$", "")
			return sign .. "$" .. text .. s[2]
		end
	end
	return sign .. "$" .. (if n < 10 and n % 1 ~= 0 then string.format("%.1f", math.floor(n * 10) / 10) else tostring(math.floor(n)))
end

return Traits
