-- Offline checks for RarityFx.layout (creature desirability C3): every tier's
-- animated parts are placed, finite, inside a sane envelope around the Spark,
-- within the part budget, and the show-off pose visibly opens the effects up.
local RarityFx = require("../game/StarterPlayer/StarterPlayerScripts/Spark/RarityFx")
local Collection = require("../game/ReplicatedStorage/Spark/Collection")
local n = 0
local function check(ok, message) n += 1; if not ok then error(message, 2) end end
local function finite(v) return type(v) == "number" and v == v and math.abs(v) < math.huge end

for r, tier in ipairs(Collection.TIERS) do
	local count = RarityFx.partCount(tier)
	check(count <= Collection.FX_PART_BUDGET, "budget " .. r)
	for _, reduced in ipairs({false, true}) do
		for _, posing in ipairs({false, true}) do
			for step = 0, 40 do
				local t = step * 0.37
				local list, k = RarityFx.layout(tier, t, 2, 2.4, reduced, posing)
				check(k == count and #list == count, "one offset per part " .. r)
				for _, o in ipairs(list) do
					for j = 1, 7 do check(finite(o[j]), "finite " .. r .. ":" .. j) end
					check(math.abs(o[1]) <= 7 and math.abs(o[3]) <= 6 and o[2] >= -1.5 and o[2] <= 4, "envelope (feet-rooted; aura may sit below a hovering Spark) " .. r)
				end
			end
		end
	end
end
-- Common gets nothing; Legendary gets a halo above the head; Mythic orbs orbit.
check(RarityFx.partCount(Collection.tier(1)) == 0, "common has no fx parts")
local leg = Collection.tier(5)
local list = RarityFx.layout(leg, 1, 2, 2, false, false)
local haloStart = if leg.aura then 2 else 1
check(list[haloStart][2] > 2, "halo floats above the head (h = 2)")
check(RarityFx.layout(Collection.tier(6), 0, 2, 2, false, false)[1][2] < 0, "Mythic aura stays on the ground below its hover")
-- Pose: halo radius grows and the aura swells.
local calm = RarityFx.layout(leg, 1, 2, 2, false, false)
local pose = RarityFx.layout(leg, 1, 2, 2, false, true)
local function radius(o) return math.sqrt(o[1] * o[1] + o[3] * o[3]) end
check(radius(pose[haloStart]) > radius(calm[haloStart]), "pose widens the halo")
check(pose[1][7] > calm[1][7], "pose swells the aura")
-- Reduced motion: wings barely beat (spread varies far less over time).
local function spreadRange(reduced)
	local lo, hi = math.huge, -math.huge
	for step = 0, 60 do
		local l = RarityFx.layout(leg, step * 0.05, 2, 2, reduced, false)
		local wing = l[haloStart + leg.halo]
		lo, hi = math.min(lo, wing[5]), math.max(hi, wing[5])
	end
	return hi - lo
end
check(spreadRange(true) < spreadRange(false) * 0.5, "reduced motion calms the wings")
-- Reuses the output table (no per-frame garbage beyond the first call).
local out = {}
local a = RarityFx.layout(Collection.tier(6), 0, 2, 2, false, false, out)
local b = RarityFx.layout(Collection.tier(6), 1, 2, 2, false, false, out)
check(a == b and a[1] == b[1], "output reused")
print(string.format("PASS SparkRarityFx: %d assertions", n))
