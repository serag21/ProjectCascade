-- Creature desirability (phase C): what makes a Spark worth chasing, keeping and
-- showing off, beyond its income. Pure and engine-independent; shared by the
-- server (powers, Sparkdex, pose windows, announcements) and the client (looks).
--
-- Design (docs/GAME1_CREATURE_DESIRE.md):
--   * Rarity is visible in how a Spark LOOKS and MOVES, not only in its label:
--     each tier adds light, then an aura, then a halo and light wings, then
--     orbiting motes and hovering. Legendary and better also "show off": they stop
--     to strike a pose every few seconds (a fair, telegraphed catch window).
--   * Buddies: pick Sparks from your pen to follow you. Every species has its own
--     Buddy Power (12 different ones), and rarity makes the power stronger, so a
--     Legendary Zip Tail is a real reason to go back to Fizz Canyon.
--   * Sparkdex: every species x rarity you have ever banked. Milestones give
--     permanent, stated bonuses and a second Buddy slot. Nothing here is sold.
local Traits = if script then require(script.Parent.Traits) else require("./Traits")
local Collection = {}

-- Presentation and behaviour per rarity index (Traits.RARITIES order).
--   glow      neon accent parts (0 none .. 1 full) and light brightness
--   sparkles  particles per second (0 = none)
--   aura      glowing ground ring under the Spark
--   halo      ring of light above the head (motes = number of light beads)
--   wings     light wings on the back (0 none, 1 small, 2 large)
--   orbs      motes orbiting the body
--   hover     studs the Spark floats above the ground
--   beacon    sky beam while wild, visible across the arena
--   pose      seconds between show-off poses (nil = never); poseFor = pose length
--   flourish  idle personality move (client animation name)
--   announce  "zone" = everyone in the zone hears about a spawn, "server" = everyone
Collection.TIERS = {
	{id = "common", glow = 0, sparkles = 0, flourish = "hop"},
	{id = "uncommon", glow = 0, sparkles = 2, flourish = "hop"},
	{id = "rare", glow = 0.3, sparkles = 5, flourish = "spin"},
	{id = "epic", glow = 0.6, sparkles = 8, aura = true, flourish = "spin2"},
	{id = "legendary", glow = 1, sparkles = 12, aura = true, halo = 8, wings = 1, beacon = true,
		pose = 7, poseFor = 1.4, flourish = "rear", announce = "zone"},
	{id = "mythic", glow = 1, sparkles = 16, aura = true, halo = 10, wings = 2, orbs = 3, hover = 1.2, beacon = true,
		pose = 6, poseFor = 1.6, flourish = "loop", announce = "server"},
	{id = "secret", glow = 1, sparkles = 14, aura = true, halo = 10, wings = 2, orbs = 5, hover = 0.8, beacon = true,
		void = true, pose = 6, poseFor = 1.6, flourish = "phase", announce = "server"},
}
-- Part budget for one Spark's rarity effects (checked by the spec): the worst
-- case (Secret, full detail) must stay small because many Sparks share a screen.
Collection.FX_PART_BUDGET = 20

function Collection.tier(r)
	return Collection.TIERS[Traits.clean({r = r}).r]
end

-- Buddy power strength by rarity, and a small bonus for Gold / Rainbow.
Collection.RARITY_SCALE = {1, 1.25, 1.5, 2, 2.5, 3, 4}
Collection.MUTATION_SCALE = {1, 1.1, 1.25}

-- Buddy Powers: one per species. `per` is the effect at scale 1 (Common, no
-- mutation); `max` caps it. Kinds are applied by the server (Main) except
-- "radar", which the client draws from the SparkRadar attribute the server sets.
Collection.POWERS = {
	pip = {name = "Snappy", kind = "snap", per = 0.2, max = 1.2, fmt = "+%.1f snap reach"},
	bunvolt = {name = "Zoom Dash", kind = "recharge", per = 0.06, max = 0.35, fmt = "dash recharges %.2f s faster"},
	cubloom = {name = "Bloom Boost", kind = "income", per = 0.02, max = 0.12, pct = true, fmt = "+%d%% pen cash"},
	flutter = {name = "Rare Radar", kind = "radar", per = 30, max = 160, fmt = "points to Rare+ Sparks within %d studs"},
	sunshell = {name = "Sunny Savings", kind = "offline", per = 10, max = 60, fmt = "+%d min of away cash"},
	ziptail = {name = "Turbo Paws", kind = "walk", per = 0.6, max = 3, fmt = "+%.1f run speed"},
	prickle = {name = "Prism Payout", kind = "bank", per = 4, max = 24, fmt = "each bank pays +%d s of pen cash"},
	dunefin = {name = "Deep Pockets", kind = "carry", per = 1, max = 2, step = true, fmt = "carry +%d Sparks"},
	crownlet = {name = "Royal Rally", kind = "rally", per = 0.02, max = 0.12, pct = true, fmt = "+%d%% cash per player here (max 3)"},
	ribbubble = {name = "Bubble Bounty", kind = "sell", per = 0.1, max = 0.6, pct = true, fmt = "sold Sparks pay +%d%%"},
	starwhirl = {name = "Wish Star", kind = "xp", per = 0.05, max = 0.3, pct = true, fmt = "+%d%% round XP"},
	antlume = {name = "Storm Crown", kind = "storm", per = 0.1, max = 0.6, pct = true, fmt = "+%d%% cash during storms"},
}

-- Strength of one Buddy's power. item = Traits-like {r, m}. Returns value, text.
function Collection.power(species, item)
	local p = Collection.POWERS[species]
	if not p then return 0, "" end
	local t = Traits.clean(item)
	local value
	if p.step then
		-- Discrete powers (carry): +1, and +2 from Legendary up.
		value = if t.r >= 5 then 2 else 1
	else
		value = math.min(p.max, p.per * Collection.RARITY_SCALE[t.r] * Collection.MUTATION_SCALE[t.m])
	end
	local shown = if p.pct then math.floor(value * 100 + 0.5) else value
	return value, string.format(p.fmt, shown)
end

-- Sum of every equipped Buddy's power by kind: {snap = n, recharge = n, ...}.
-- buddies = list of decoded pen items {species, r, s, m}. One Buddy per species
-- counts (a second Buddy of the same species adds nothing).
function Collection.powers(buddies)
	local out, seen = {}, {}
	for _, item in ipairs(buddies or {}) do
		local p = type(item) == "table" and Collection.POWERS[item.species]
		if p and not seen[item.species] then
			seen[item.species] = true
			local value = Collection.power(item.species, item)
			out[p.kind] = (out[p.kind] or 0) + value
		end
	end
	return out
end

---------------------------------------------------------------- Sparkdex
-- dex = {[species] = bitmask of rarity indices caught (bit r-1)}.
local function bit(r) return 2 ^ (r - 1) end
local function has(mask, r) return math.floor((mask or 0) / bit(r)) % 2 == 1 end
Collection.hasRarity = has

-- Record a banked Spark. Returns true when this species x rarity is new.
function Collection.record(dex, species, r)
	if type(dex) ~= "table" or type(species) ~= "string" then return false end
	r = Traits.clean({r = r}).r
	local mask = dex[species] or 0
	if has(mask, r) then return false end
	dex[species] = mask + bit(r)
	return true
end

-- Whitelist species ids and bound masks (never trusts saved shapes).
function Collection.sanitize(raw, speciesIds)
	local out = {}
	if type(raw) ~= "table" then return out end
	for _, id in ipairs(speciesIds) do
		local v = raw[id]
		if type(v) == "number" and v == v and v >= 1 then out[id] = math.clamp(math.floor(v), 0, 127) end
	end
	return out
end

-- Species with at least rarity r (any of r..7).
function Collection.countAtLeast(dex, speciesIds, r)
	local n = 0
	for _, id in ipairs(speciesIds) do
		local mask = dex[id] or 0
		for k = r, #Traits.RARITIES do
			if has(mask, k) then n += 1; break end
		end
	end
	return n
end

function Collection.cells(dex, speciesIds)
	local n = 0
	for _, id in ipairs(speciesIds) do
		for r = 1, #Traits.RARITIES do if has(dex[id] or 0, r) then n += 1 end end
	end
	return n
end

-- Milestones: permanent, stated rewards. need(dex, ids) -> current, goal.
Collection.MILESTONES = {
	{id = "first_four", name = "Spark Spotter", text = "Catch 4 species", income = 0.02,
		need = function(dex, ids) return Collection.countAtLeast(dex, ids, 1), 4 end},
	{id = "all_species", name = "Spark Herder", text = "Catch all 12 species", income = 0.05, title = "Spark Herder",
		need = function(dex, ids) return Collection.countAtLeast(dex, ids, 1), #ids end},
	{id = "rare_set", name = "Rare Collector", text = "All 12 species at Rare or better", income = 0.05, buddySlot = 1,
		need = function(dex, ids) return Collection.countAtLeast(dex, ids, 3), #ids end},
	{id = "legend_trio", name = "Legend Keeper", text = "3 species at Legendary or better", income = 0.1, title = "Legend Keeper",
		need = function(dex, ids) return Collection.countAtLeast(dex, ids, 5), 3 end},
	{id = "epic_set", name = "Epic Collector", text = "All 12 species at Epic or better", income = 0.1, buddySlot = 1,
		need = function(dex, ids) return Collection.countAtLeast(dex, ids, 4), #ids end},
	{id = "mythic", name = "Mythic Hunter", text = "Catch any Mythic", income = 0.05,
		need = function(dex, ids) return Collection.countAtLeast(dex, ids, 6), 1 end},
	{id = "secret", name = "Secret Finder", text = "Catch any Secret", income = 0.1, title = "Secret Finder",
		need = function(dex, ids) return Collection.countAtLeast(dex, ids, 7), 1 end},
	{id = "grand", name = "Grand Sparkdex", text = "Every species at every rarity (84)", income = 0.5, title = "Spark Sage",
		need = function(dex, ids) return Collection.cells(dex, ids), #ids * #Traits.RARITIES end},
}
Collection.BASE_BUDDY_SLOTS = 1

-- -> {income = additive bonus (0.12 = +12%), buddySlots, done = {[id]=true}, titles = {..}}
function Collection.rewards(dex, speciesIds)
	local out = {income = 0, buddySlots = Collection.BASE_BUDDY_SLOTS, done = {}, titles = {}}
	for _, m in ipairs(Collection.MILESTONES) do
		local have, goal = m.need(dex or {}, speciesIds)
		if have >= goal then
			out.done[m.id] = true
			out.income += m.income or 0
			out.buddySlots += m.buddySlot or 0
			if m.title then table.insert(out.titles, m.title) end
		end
	end
	return out
end

-- Milestones newly completed between two dex states (for celebration feedback).
function Collection.newlyDone(before, after)
	local list = {}
	for _, m in ipairs(Collection.MILESTONES) do
		if after.done[m.id] and not before.done[m.id] then table.insert(list, m) end
	end
	return list
end

---------------------------------------------------------------- Buddies
-- Buddies are stored as pen entry strings. Keep only entries that are still in
-- the pen (each pen Spark can be one Buddy), one per species, at most `slots`.
function Collection.validBuddies(buddies, pen, slots)
	local out, used, species = {}, {}, {}
	if type(buddies) ~= "table" or type(pen) ~= "table" then return out end
	for _, entry in ipairs(buddies) do
		if #out >= slots then break end
		local item = type(entry) == "string" and Traits.decode(entry)
		if item and not species[item.species] then
			for i, penEntry in ipairs(pen) do
				if not used[i] and penEntry == entry then
					used[i] = true; species[item.species] = true
					table.insert(out, entry)
					break
				end
			end
		end
	end
	return out
end

-- Toggle a Buddy. Returns ok, message, newList.
function Collection.toggleBuddy(buddies, pen, slots, entry)
	local current = Collection.validBuddies(buddies, pen, slots)
	local item = type(entry) == "string" and Traits.decode(entry)
	if not item then return false, "Pick a Spark from your pen", current end
	local index = table.find(current, entry)
	if index then
		table.remove(current, index)
		return true, "Buddy sent back to the pen", current
	end
	if not table.find(pen, entry) then return false, "That Spark is not in your pen", current end
	for i, other in ipairs(current) do
		local o = Traits.decode(other)
		if o and o.species == item.species then
			current[i] = entry -- swap within a species: the new one replaces the old
			return true, "Buddy swapped!", current
		end
	end
	if #current >= slots then
		return false, string.format("Buddy slots full (%d). Earn more in the Sparkdex", slots), current
	end
	table.insert(current, entry)
	local p = Collection.POWERS[item.species]
	local _, text = Collection.power(item.species, item)
	return true, (if p then p.name .. ": " .. text else "New Buddy!"), current
end

-- Pose schedule (server): seconds until the next show-off, from a per-creature seed.
function Collection.poseOffset(r, seed)
	local tier = Collection.tier(r)
	if not tier.pose then return nil end
	return tier.pose * (0.5 + ((seed or 0) % 1))
end

return Collection
