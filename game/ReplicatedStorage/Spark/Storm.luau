-- Hype release (H3): the Spark Storm schedule. Pure and clock-deterministic, so
-- every server (and every client) agrees on when storms happen without any
-- cross-server messaging. All times are Unix seconds (os.time / server time).
--   * Spark Storm: the first STORM_LENGTH seconds of every STORM_PERIOD.
--     Rare-and-up odds x2.5 for every Spark that spawns, plus a storm burst.
--   * Mega Storm: weekly, Saturday 18:00-18:15 UTC (10:00 Pacific standard time).
--     Rare-and-up odds x5, income x3, one guaranteed Mythic per occupied zone.
-- Storms are free and announced ahead (the HUD shows the next start). There is
-- no paid way to trigger or extend one (GAME1_HYPE_PLAN.md section 3).
local Storm = {}

Storm.PERIOD = 900
Storm.LENGTH = 60
Storm.MEGA_WEEKDAY = 6 -- 0 = Sunday
Storm.MEGA_START = 18 * 3600 -- seconds into the UTC day
Storm.MEGA_LENGTH = 900
Storm.WARNING = 30 -- seconds of "storm incoming" before a regular storm

local DAY, WEEK = 86400, 7 * 86400

local function valid(now) return type(now) == "number" and now == now and now > 0 and now < 2 ^ 40 end

-- Weekday of a Unix time: 1970-01-01 was a Thursday (4).
function Storm.weekday(now) return (math.floor(now / DAY) + 4) % 7 end

-- Start of the Mega Storm window of the week containing `now` (may be past or future).
local function megaStartOfWeek(now)
	local dayStart = math.floor(now / DAY) * DAY
	local offset = (Storm.MEGA_WEEKDAY - Storm.weekday(now)) % 7
	return dayStart + offset * DAY + Storm.MEGA_START
end

-- -> mode ("mega" | "storm" | nil), endsAt (when the current mode ends, or nil)
function Storm.at(now)
	if not valid(now) then return nil, nil end
	local mega = megaStartOfWeek(now)
	if mega > now then mega -= WEEK end
	if now >= mega and now < mega + Storm.MEGA_LENGTH then return "mega", mega + Storm.MEGA_LENGTH end
	local phase = now % Storm.PERIOD
	if phase < Storm.LENGTH then return "storm", now - phase + Storm.LENGTH end
	return nil, nil
end

-- Next start strictly after `now`: -> startsAt, mode
function Storm.nextStart(now)
	if not valid(now) then return nil, nil end
	local regular = now - now % Storm.PERIOD + Storm.PERIOD
	local mega = megaStartOfWeek(now)
	if mega <= now then mega += WEEK end
	-- A regular storm that would start inside the mega window is skipped.
	while regular >= mega and regular < mega + Storm.MEGA_LENGTH do regular += Storm.PERIOD end
	if mega <= regular then return mega, "mega" end
	return regular, "storm"
end

-- HUD summary: {mode, endsIn, nextIn, nextMode, warning}
function Storm.summary(now)
	local mode, endsAt = Storm.at(now)
	local nextAt, nextMode = Storm.nextStart(now)
	if not nextAt then return {} end
	return {mode = mode, endsIn = if endsAt then math.max(0, endsAt - now) else nil,
		nextIn = math.max(0, nextAt - now), nextMode = nextMode, warning = mode == nil and nextAt - now <= Storm.WARNING}
end

return Storm
