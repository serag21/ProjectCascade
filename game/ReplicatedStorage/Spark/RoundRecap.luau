-- Build 2 (decision B2-12): the results sheet's recap and its single "next goal"
-- line. Pure: the server builds the recap from its own profile and round summary
-- (never client input), and the client only draws it.
--
-- Next-goal priority (one line, the most actionable first):
--   1. an upgrade you can afford now  -> "UPGRADE READY"
--   2. a slice species still undiscovered -> "FIND <name>"
--   3. the next provisional medal  -> "<MEDAL> at N (+gap)"
--   4. otherwise beat your personal best.
local RoundRecap = {}

local UPGRADE_ORDER = {"boots", "magnet", "basket"}

local function count(map, id)
	local v = type(map) == "table" and map[id] or nil
	return if type(v) == "number" then v else 0
end

-- upgrades: Config.Upgrades; profile: {coins, upgrades}. -> key, price or nil.
function RoundRecap.affordableUpgrade(upgrades, profile)
	local coins = if type(profile.coins) == "number" then profile.coins else 0
	local bestKey, bestPrice
	for _, key in ipairs(UPGRADE_ORDER) do
		local def = upgrades[key]
		local price = def and def.costs[count(profile.upgrades, key) + 1]
		if price and coins >= price and (bestPrice == nil or price < bestPrice) then bestKey, bestPrice = key, price end
	end
	return bestKey, bestPrice
end

-- medals: {Bronze=, Silver=, Gold=, Radiant=}. -> name, threshold of the next medal above score.
function RoundRecap.nextMedal(medals, score)
	for _, name in ipairs({"Bronze", "Silver", "Gold", "Radiant"}) do
		if medals[name] and score < medals[name] then return name, medals[name] end
	end
	return nil, nil
end

-- ctx = {upgrades = Config.Upgrades, medals, species = {{id, name}, ...} (slice order),
--        profile, score, best (personal best score before this round)}
-- -> {kind, text}
function RoundRecap.nextGoal(ctx)
	local profile = ctx.profile or {}
	local key, price = RoundRecap.affordableUpgrade(ctx.upgrades, profile)
	if key then
		return {kind = "upgrade", key = key, text = string.format("UPGRADE READY: %s (%d glow). Open the menu!", ctx.upgrades[key].name, price)}
	end
	for _, def in ipairs(ctx.species or {}) do
		if count(profile.album, def.id) <= 0 then
			return {kind = "discover", species = def.id, text = "FIND A " .. string.upper(def.name) .. " to fill your album"}
		end
	end
	local score = ctx.score or 0
	local medal, threshold = RoundRecap.nextMedal(ctx.medals or {}, score)
	if medal then
		return {kind = "medal", medal = medal, text = string.format("%s at %d (you need +%d)", string.upper(medal), threshold, threshold - score)}
	end
	return {kind = "best", text = string.format("Beat your best: %d", math.max(ctx.best or 0, score))}
end

-- The recap the results sheet draws. result: Progression.applyRound's table (or the
-- incomplete stand-in); rankProgress: Progression.rankProgress(xp) after the round.
function RoundRecap.build(ctx, result, rankProgress, extra)
	extra = extra or {}
	local found = 0
	for _, def in ipairs(ctx.species or {}) do if count((ctx.profile or {}).album, def.id) > 0 then found += 1 end end
	return {
		xp = result and result.xp or 0,
		rank = rankProgress.rank, rankFraction = rankProgress.fraction,
		rankUp = result ~= nil and (result.rankAfter or 0) > (result.rankBefore or 0),
		personalBest = extra.personalBest == true,
		previousBest = ctx.best or 0,
		newSpecies = extra.newSpecies or 0,
		speciesFound = found, speciesTotal = #(ctx.species or {}),
		glow = extra.glow or 0,
		goal = RoundRecap.nextGoal(ctx),
	}
end

return RoundRecap
