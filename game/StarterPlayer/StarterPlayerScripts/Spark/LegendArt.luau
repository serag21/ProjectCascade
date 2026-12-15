-- LegendArt (2026-12-14): primitive-mode art for the three Legends, in the same
-- format as the generated Design.CreatureArt so SparkArt.plan/build make them.
-- Hand-authored from the design silhouettes (design/fable/data/creatures.json
-- legends: height, width, read). Not from the Claude Design handoff: a stand-in
-- until a Legend design pass exists. Design studs at size normal, ground y = 0,
-- facing -Z (eyes at negative z). Checked offline by tests/SparkZoneEvents.spec.
--
-- In the wild a Legend is boss-sized; in pens, parades and the album it is
-- scaled by SMALL so it sits with the other Sparks (CreatureKit applies it).
local LegendArt = {}

LegendArt.SMALL = 0.34

local function rec(parts, eye, eyes)
	return {parts = parts, eye = eye, eyes = eyes, fx = {}, hover = 0, secret = false}
end
-- One design for every rarity: a Legend only ever appears as itself.
local function all(record)
	return {common = record, uncommon = record, rare = record, epic = record, legendary = record,
		mythic = record, secret = record}
end
-- Rotation helpers in the CreatureArt convention (x = right, y = up vectors).
local function pitch(deg)
	local r = math.rad(deg)
	return {1, 0, 0}, {0, math.cos(r), math.sin(r)}
end
local function roll(deg)
	local r = math.rad(deg)
	return {math.cos(r), math.sin(r), 0}, {-math.sin(r), math.cos(r), 0}
end
local UPRIGHT_X, UPRIGHT_Y = {0, 1, 0}, {-1, 0, 0} -- a cylinder standing on end
local function part(n, c, s, z, p, extra)
	local out = {n = n, g = "b", c = c, s = s, z = z, p = p}
	if extra then for k, v in pairs(extra) do out[k] = v end end
	return out
end
local function leg(n, c, x, z, length, width)
	return part(n, c, "Cylinder", {length, width, width}, {x, length * 0.5, z}, {x = UPRIGHT_X, y = UPRIGHT_Y, tube = true})
end

-- Grandbloom (Meadow): a hill-sized mossy dome with a giant clover flower on its
-- back, tiny legs and sleepy eyes. ~9 studs tall and wide.
local GRANDBLOOM = (function()
	local tiltAx, tiltAy = pitch(-12)
	local tiltBx, tiltBy = pitch(12)
	local tiltCx, tiltCy = roll(12)
	local tiltDx, tiltDy = roll(-12)
	return rec({
		part("Body", "#6FBF5A", "Ball", {9, 6, 10}, {0, 3.6, 0}),
		part("Moss", "#4E9A47", "Ball", {7.4, 3.2, 8}, {0, 5.4, 0.4}),
		part("Snout", "#8FD67A", "Ball", {4, 2.6, 2}, {0, 2.8, -4.4}),
		part("Stem", "#3F7A3A", "Cylinder", {1.8, 0.55, 0.55}, {0, 7.4, 0.6}, {x = UPRIGHT_X, y = UPRIGHT_Y, tube = true}),
		part("PetalN", "#FF8FB8", "Ball", {3.2, 0.8, 3.0}, {0, 8.3, -0.9}, {x = tiltAx, y = tiltAy}),
		part("PetalS", "#FF8FB8", "Ball", {3.2, 0.8, 3.0}, {0, 8.3, 2.1}, {x = tiltBx, y = tiltBy}),
		part("PetalE", "#FFA6C7", "Ball", {3.0, 0.8, 3.2}, {1.5, 8.3, 0.6}, {x = tiltCx, y = tiltCy}),
		part("PetalW", "#FFA6C7", "Ball", {3.0, 0.8, 3.2}, {-1.5, 8.3, 0.6}, {x = tiltDx, y = tiltDy}),
		part("Center", "#FFE66B", "Ball", {1.8, 1.2, 1.8}, {0, 8.7, 0.6}, {m = "Neon"}),
		leg("FootFL", "#3F7A3A", 3.0, -3.0, 1.4, 1.6),
		leg("FootFR", "#3F7A3A", -3.0, -3.0, 1.4, 1.6),
		leg("FootBL", "#3F7A3A", 3.0, 3.0, 1.4, 1.6),
		leg("FootBR", "#3F7A3A", -3.0, 3.0, 1.4, 1.6),
	}, {d = {1.2, 0.35, 0.4}, c = "#2B2140"}, {{-1.3, 3.9, -4.65}, {1.3, 3.9, -4.65}})
end)()

-- Thunderhoof (Fizz Canyon): a barrel-chested runner with a storm-cloud mane and a
-- lightning tail. ~7 studs tall, 4 wide, long.
local THUNDERHOOF = (function()
	local boltAx, boltAy = pitch(32)
	local boltBx, boltBy = pitch(-32)
	return rec({
		part("Body", "#5B6CC9", "Ball", {4, 3.6, 6.4}, {0, 3.6, 0.4}),
		part("Chest", "#7A89E0", "Ball", {3.6, 3.4, 3}, {0, 3.8, -2.2}),
		part("Head", "#5B6CC9", "Ball", {2.4, 2.4, 3}, {0, 5.6, -3.6}),
		part("Muzzle", "#C9D2FF", "Ball", {1.8, 1.4, 1.6}, {0, 5.0, -4.9}),
		part("ManeA", "#E6EAF5", "Ball", {2.4, 1.9, 2.2}, {0, 6.8, -2.7}),
		part("ManeB", "#D3D9EC", "Ball", {2.6, 1.9, 2.3}, {0, 6.3, -1.0}),
		part("ManeC", "#E6EAF5", "Ball", {2.3, 1.7, 2.1}, {0, 5.7, 0.7}),
		leg("LegFL", "#3E4A99", 1.3, -1.8, 2.4, 0.8),
		leg("LegFR", "#3E4A99", -1.3, -1.8, 2.4, 0.8),
		leg("LegBL", "#3E4A99", 1.3, 2.4, 2.4, 0.8),
		leg("LegBR", "#3E4A99", -1.3, 2.4, 2.4, 0.8),
		part("BoltA", "#FFE14D", "Block", {0.5, 2.2, 0.5}, {0, 4.5, 3.9}, {x = boltAx, y = boltAy, m = "Neon"}),
		part("BoltB", "#FFE14D", "Block", {0.5, 2.0, 0.5}, {0, 3.4, 4.9}, {x = boltBx, y = boltBy, m = "Neon"}),
	}, {d = {0.6, 0.7, 0.4}, c = "#1E1A33"}, {{-0.8, 6.0, -4.95}, {0.8, 6.0, -4.95}})
end)()

-- Borealynx (Aurora Peaks): a long snowy cat with ear tufts and an aurora-curtain
-- tail. ~5.5 studs tall, long.
local BOREALYNX = (function()
	local earLx, earLy = roll(15)
	local earRx, earRy = roll(-15)
	local tailAx, tailAy = pitch(-8)
	local tailBx, tailBy = pitch(-16)
	return rec({
		part("Body", "#E8F4FF", "Ball", {3, 2.8, 6.5}, {0, 2.8, 0.4}),
		part("Head", "#E8F4FF", "Ball", {2.6, 2.4, 2.4}, {0, 3.9, -3.4}),
		part("Ruff", "#CFE6FF", "Ball", {3.2, 1.6, 1.6}, {0, 3.3, -3.0}),
		part("EarL", "#B8D8FF", "Block", {0.5, 1.4, 0.7}, {-0.8, 5.3, -3.4}, {x = earLx, y = earLy}),
		part("EarR", "#B8D8FF", "Block", {0.5, 1.4, 0.7}, {0.8, 5.3, -3.4}, {x = earRx, y = earRy}),
		part("TuftL", "#7FFFE0", "Ball", {0.4, 0.8, 0.4}, {-0.95, 6.2, -3.4}, {m = "Neon"}),
		part("TuftR", "#7FFFE0", "Ball", {0.4, 0.8, 0.4}, {0.95, 6.2, -3.4}, {m = "Neon"}),
		leg("LegFL", "#DCEBFA", 0.9, -1.8, 2.0, 0.7),
		leg("LegFR", "#DCEBFA", -0.9, -1.8, 2.0, 0.7),
		leg("LegBL", "#DCEBFA", 0.9, 2.4, 2.0, 0.7),
		leg("LegBR", "#DCEBFA", -0.9, 2.4, 2.0, 0.7),
		part("AuroraA", "#6BFFB8", "Block", {0.25, 2.8, 2.2}, {0, 3.6, 4.4}, {x = tailAx, y = tailAy, m = "Neon", t = 0.3}),
		part("AuroraB", "#6BB7FF", "Block", {0.25, 2.6, 2.2}, {0, 3.3, 5.7}, {x = tailBx, y = tailBy, m = "Neon", t = 0.35}),
		part("AuroraC", "#B38BFF", "Block", {0.25, 2.4, 2.2}, {0, 3.0, 7.0}, {x = tailBx, y = tailBy, m = "Neon", t = 0.4}),
	}, {d = {0.5, 0.6, 0.35}, c = "#1B3A5C"}, {{-0.7, 4.1, -4.55}, {0.7, 4.1, -4.55}})
end)()

LegendArt.rarities = {"common", "uncommon", "rare", "epic", "legendary", "mythic", "secret"}
LegendArt.species = {
	grandbloom = {name = "Grandbloom", rarities = all(GRANDBLOOM)},
	thunderhoof = {name = "Thunderhoof", rarities = all(THUNDERHOOF)},
	borealynx = {name = "Borealynx", rarities = all(BOREALYNX)},
}
-- Silhouette attribute (CreatureView maps unknown shapes to the calm walk gait).
LegendArt.FAMILY = {grandbloom = "dome", thunderhoof = "hoof", borealynx = "lynx"}
-- Outline/glow colour per Legend.
LegendArt.GLOW = {grandbloom = {255, 160, 200}, thunderhoof = {255, 225, 77}, borealynx = {120, 255, 224}}

function LegendArt.isLegend(speciesId)
	return LegendArt.species[speciesId] ~= nil
end

return LegendArt
