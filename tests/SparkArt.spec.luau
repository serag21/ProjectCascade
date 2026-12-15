-- Offline checks for the Claude Design creature art (SparkArt.plan over Design.CreatureArt):
-- all 12 species x 7 rarities x 5 sizes x 3 mutations build within the design budgets
-- (12 base parts incl. eyes; static ornaments + RarityFx parts <= 20), keep the CreatureView
-- contract (one Body, two Pupils, feet on the ground), carry finite orthonormal rotations,
-- and give RarityFx design dimensions exactly where the tier draws effects.
local SparkArt = require("../game/StarterPlayer/StarterPlayerScripts/Spark/SparkArt")
local RarityFx = require("../game/StarterPlayer/StarterPlayerScripts/Spark/RarityFx")
local Art = require("../game/ReplicatedStorage/Spark/Design/CreatureArt")
local Creatures = require("../game/ReplicatedStorage/Spark/Design/Creatures")
local Collection = require("../game/ReplicatedStorage/Spark/Collection")
local Traits = require("../game/ReplicatedStorage/Spark/Traits")
local n = 0
local function check(ok, message) n += 1; if not ok then error(message, 2) end end
local function finite(v) return type(v) == "number" and v == v and math.abs(v) < math.huge end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local FX_NAMES = {"^Aura$", "^Halo%d+$", "^Wing[LR]$", "^Orb%d+$"}
local ALLOWED = {SmoothPlastic = true, Neon = true, Glass = true, Metal = true}

-- Every species the game can spawn has design art (else CreatureKit falls back to legacy parts).
local ids = {}
for _, def in ipairs(Creatures.species) do
	check(Art.species[def.id] ~= nil, "design art for " .. def.id)
	table.insert(ids, def.id)
end
check(#ids == 12, "12 species")
check(#Art.rarities == #Traits.RARITIES, "rarity lists line up")
for i, rarity in ipairs(Traits.RARITIES) do check(Art.rarities[i] == rarity.id, "rarity order " .. rarity.id) end

local variants = 0
for _, id in ipairs(ids) do
	for r = 1, #Traits.RARITIES do
		local tier = Collection.tier(r)
		for s, size in ipairs(Traits.SIZES) do
			for m = 1, #Traits.MUTATIONS do
				local plan = SparkArt.plan(Art, id, {r = r, sizeId = size.id, sizeScale = size.scale, m = m, scale = 1.3})
				variants += 1
				local where = id .. "/" .. r .. "/" .. size.id .. "/" .. m
				check(plan ~= nil, "plan " .. where)
				local base, effect = SparkArt.counts(plan)
				check(base <= Art.budgets.base, "base budget " .. where .. ": " .. base)
				check(effect + RarityFx.partCount(tier) <= Art.budgets.effects, "effect budget " .. where .. ": " .. effect)
				local bodies, pupils, lowest, bodyY = 0, 0, math.huge, nil
				for _, p in ipairs(plan.parts) do
					if p.name == "Body" then bodies += 1; bodyY = p.pos[2] end
					if p.name == "Pupil" then pupils += 1 end
					for _, pattern in ipairs(FX_NAMES) do
						check(not string.match(p.name, pattern), "RarityFx owns " .. p.name .. " " .. where)
					end
					check(ALLOWED[p.material], "material " .. p.material)
					check(p.transparency >= 0 and p.transparency < 0.9, "visible " .. p.name)
					for j = 1, 3 do
						check(finite(p.pos[j]) and finite(p.size[j]) and p.size[j] > 0, "finite " .. p.name .. " " .. where)
						check(p.rgb[j] >= 0 and p.rgb[j] <= 255, "colour " .. p.name)
					end
					if p.x then
						check(math.abs(dot(p.x, p.x) - 1) < 1e-3 and math.abs(dot(p.y, p.y) - 1) < 1e-3
							and math.abs(dot(p.x, p.y)) < 1e-3, "orthonormal rotation " .. p.name .. " " .. where)
					end
					if p.group == "base" then
						local _, ey = SparkArt.halfExtents(p)
						lowest = math.min(lowest, p.pos[2] - ey)
					end
				end
				check(bodies == 1 and pupils == 2, "one Body, two Pupils " .. where)
				-- Hover lift removed (CreatureView lifts by the Hover attribute): every rarity's Body
				-- sits where the Common's does, and nothing sinks far into the ground.
				local common = SparkArt.plan(Art, id, {r = 1, sizeId = size.id, sizeScale = size.scale, m = m, scale = 1.3})
				local commonY = 0
				for _, p in ipairs(common.parts) do if p.name == "Body" then commonY = p.pos[2] end end
				check(math.abs(bodyY - commonY) < 0.35 * plan.scale, "no baked hover " .. where)
				check(lowest > -0.5 * plan.scale, "not sunk into the ground " .. where .. ": " .. lowest)
				check(plan.h > 0.5 and plan.w > 0.5, "extent " .. where)
				-- RarityFx gets design dimensions exactly for the effects the tier draws.
				check((plan.fx.aura ~= nil) == (tier.aura == true), "aura dims " .. where)
				check((plan.fx.halo ~= nil) == ((tier.halo or 0) > 0) and (not plan.fx.halo or plan.fx.halo.n == tier.halo), "halo dims " .. where)
				check((plan.fx.wing ~= nil) == (tier.wings ~= nil), "wing dims " .. where)
				check((plan.fx.orb ~= nil) == ((tier.orbs or 0) > 0) and (not plan.fx.orb or plan.fx.orb.n == tier.orbs), "orb dims " .. where)
				if plan.fx.halo then check(plan.fx.halo.y > plan.h * 0.8, "halo above the head " .. where) end
				local list, k = RarityFx.layout(tier, 1.3, plan.h, plan.w, false, true, nil, plan.fx)
				check(k == RarityFx.partCount(tier), "layout with design dims " .. where)
				for _, o in ipairs(list) do for j = 1, 7 do check(finite(o[j]), "finite fx " .. where) end end
			end
		end
	end
end
check(variants == 12 * 7 * 5 * 3, "variant count")

-- Traits change the look the way the design says.
local normal = SparkArt.plan(Art, "pip", {r = 1, sizeId = "normal", sizeScale = 1, m = 1, scale = 1})
local colossal = SparkArt.plan(Art, "pip", {r = 1, sizeId = "colossal", sizeScale = 2, m = 1, scale = 1})
local tiny = SparkArt.plan(Art, "pip", {r = 1, sizeId = "tiny", sizeScale = 0.75, m = 1, scale = 1})
local function find(plan, name) for _, p in ipairs(plan.parts) do if p.name == name then return p end end return nil end
check(find(colossal, "Pupil").size[2] < find(normal, "Pupil").size[2] * 2, "colossal: smaller eyes than a plain x2")
check(find(tiny, "Pupil").size[2] > find(normal, "Pupil").size[2] * 0.75, "tiny: bigger eyes than a plain x0.75")
check(find(colossal, "FootL").size[1] > find(normal, "FootL").size[1] * 2, "colossal: wider feet")
local gold = SparkArt.plan(Art, "pip", {r = 1, m = 2, scale = 1})
check(find(gold, "Body").material == "Metal" and find(gold, "Body").rgb[1] > 230, "gold body is metal")
local golden = SparkArt.plan(Art, "pip", {r = 1, m = 1, golden = true, scale = 1})
check(find(golden, "Body").material == "Metal", "Golden Runaway uses the gold look")
local rainbow = SparkArt.plan(Art, "pip", {r = 1, m = 3, scale = 1})
check(rainbow.parts[1].rgb[1] ~= rainbow.parts[2].rgb[1] or rainbow.parts[1].rgb[2] ~= rainbow.parts[2].rgb[2], "rainbow bands per part")
check(find(rainbow, "Pupil").rgb[1] == find(normal, "Pupil").rgb[1], "eyes keep their colour")
local secret = SparkArt.plan(Art, "pip", {r = 7, scale = 1})
check(find(secret, "Pupil").material == "Neon", "Secret: neon eyes")
check(SparkArt.plan(Art, "nobody", {r = 1}) == nil, "unknown species -> nil (legacy fallback)")
-- Rarity reads as more parts, not only colour (silhouettes differ by shape).
for _, id in ipairs(ids) do
	local c = #SparkArt.plan(Art, id, {r = 1, scale = 1}).parts
	local l = #SparkArt.plan(Art, id, {r = 5, scale = 1}).parts
	check(l > c, "legendary adds parts: " .. id)
end
print(string.format("PASS SparkArt: %d assertions over %d variants", n, variants))
