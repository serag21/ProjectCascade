-- Legends (design/fable/04 section 3; creatures.json legends): pure movement and
-- wrap reactions for the three shared co-op Legends. Main spawns one per zone on
-- every 4th cycle (ZoneEvents.legendDue), steps it here instead of Herd, counts
-- shared wraps and rewards every contributor. Nothing here touches Roblox.
--   Grandbloom  (Pop Meadow)    hill-sized grazer on the legend walk; each wrap
--                               shakes loose 3 Pips and speeds it up by 2
--   Thunderhoof (Fizz Canyon)   leads 8 Zip Tails around THE RUN at 28; slows to 22
--                               for 2 s after each wrap
--   Borealynx   (Aurora Arcade) glides between the three lake markers, pausing 3 s on
--                               each; blinks to the next marker when wrapped
-- Creature fields used: x, z, heading, speed, state, stateAt, catchable, height,
-- legend (id), lg = {points, closed, s, leg, dir, pauseUntil, slowUntil, speed,
-- blinkFrom, blinkTo, blinkAt}.
local Legends = {}

Legends.K = {
	grandbloom = {route = "legend_walk", speed = 4, speedPerWrap = 2, maxSpeed = 12, shakeSeconds = 0.6,
		releasePips = 3, minArea = 64},
	thunderhoof = {route = "the_run", speed = 28, slowSpeed = 22, slowSeconds = 2, escort = 8, minArea = 13},
	borealynx = {route = "legend_glide", speed = 16, pause = 3, blinkSeconds = 0.3, minArea = 28},
}

local function len(x, z) return math.sqrt(x * x + z * z) end

-- Total length of a polyline (closed adds the last -> first leg).
function Legends.length(points, closed)
	local total = 0
	for i = 1, #points - 1 do total += len(points[i + 1][1] - points[i][1], points[i + 1][2] - points[i][2]) end
	if closed and #points > 1 then total += len(points[1][1] - points[#points][1], points[1][2] - points[#points][2]) end
	return total
end
-- Point and unit direction at distance s along a closed loop (wraps around).
function Legends.along(points, s)
	local total = Legends.length(points, true)
	if total <= 0 then return points[1][1], points[1][2], 1, 0 end
	s = s % total
	local n = #points
	for i = 1, n do
		local a, b = points[i], points[i % n + 1]
		local l = len(b[1] - a[1], b[2] - a[2])
		if s <= l and l > 0 then
			local dx, dz = (b[1] - a[1]) / l, (b[2] - a[2]) / l
			return a[1] + dx * s, a[2] + dz * s, dx, dz
		end
		s -= l
	end
	local a, b = points[n], points[1]
	local l = math.max(1e-6, len(b[1] - a[1], b[2] - a[2]))
	return b[1], b[2], (b[1] - a[1]) / l, (b[2] - a[2]) / l
end

-- Spawn data for a Legend on its route (points from the arena's route by id).
-- -> table to merge into the creature record, or nil when the route is missing.
function Legends.new(id, points, now)
	local K = Legends.K[id]
	if not K or type(points) ~= "table" or #points < 2 then return nil end
	local lg = {points = points, closed = id ~= "borealynx", s = 0, leg = 1, dir = 1, speed = K.speed,
		pauseUntil = if id == "borealynx" then now + K.pause else nil}
	return {legend = id, lg = lg, x = points[1][1], z = points[1][2], heading = 0, speed = 0,
		state = if id == "borealynx" then "perched" else "graze", stateAt = now, catchable = true, height = 0}
end

local function setState(c, state, now)
	if c.state ~= state then c.state, c.stateAt = state, now end
end

-- One server step for a Legend (dt seconds, now = shared arena clock).
function Legends.step(c, dt, now)
	local K = Legends.K[c.legend]
	local lg = c.lg
	if not K or not lg then return end
	c.catchable = true
	if c.legend == "borealynx" then
		local points = lg.points
		if lg.blinkAt then
			-- Blink (after a wrap): a quick uncatchable hop to the next marker.
			local k = math.clamp((now - lg.blinkAt) / K.blinkSeconds, 0, 1)
			c.x = lg.blinkFrom[1] + (lg.blinkTo[1] - lg.blinkFrom[1]) * k
			c.z = lg.blinkFrom[2] + (lg.blinkTo[2] - lg.blinkFrom[2]) * k
			c.height = 3 * math.sin(math.pi * k)
			c.catchable = k >= 1
			setState(c, "airborne", now)
			if k >= 1 then
				lg.blinkAt = nil; c.height = 0
				lg.pauseUntil = now + K.pause
				setState(c, "perched", now)
			end
			return
		end
		if lg.pauseUntil and now < lg.pauseUntil then
			c.speed = 0
			setState(c, "perched", now)
			return
		end
		lg.pauseUntil = nil
		-- Ping-pong between the markers: 1 -> 2 -> 3 -> 2 -> 1 ...
		local nextLeg = lg.leg + lg.dir
		if nextLeg < 1 or nextLeg > #points then lg.dir = -lg.dir; nextLeg = lg.leg + lg.dir end
		local target = points[nextLeg]
		local dx, dz = target[1] - c.x, target[2] - c.z
		local d = len(dx, dz)
		local step = K.speed * dt
		if d <= step then
			c.x, c.z = target[1], target[2]
			lg.leg = nextLeg
			lg.pauseUntil = now + K.pause
			c.speed = 0
			setState(c, "perched", now)
		else
			c.x += dx / d * step; c.z += dz / d * step
			c.heading = math.atan2(dz, dx)
			c.speed = K.speed
			setState(c, "graze", now)
		end
		return
	end
	if lg.shakeUntil and now < lg.shakeUntil then
		c.speed = 0
		setState(c, "alert", now)
		return
	end
	local speed = lg.speed
	if lg.slowUntil and now < lg.slowUntil then speed = math.min(speed, K.slowSpeed or speed) end
	lg.s += speed * dt
	local x, z, dx, dz = Legends.along(lg.points, lg.s)
	c.x, c.z = x, z
	c.heading = math.atan2(dz, dx)
	c.speed = speed
	setState(c, if c.legend == "thunderhoof" then "charging" else "graze", now)
end

-- A shared wrap landed (the Legend is not caught yet). -> reaction tag for Main:
-- "pips" (Grandbloom shakes loose Pips), "slow" (Thunderhoof) or "blink" (Borealynx).
function Legends.onWrap(c, now)
	local K = Legends.K[c.legend]
	local lg = c.lg
	if not K or not lg then return nil end
	if c.legend == "grandbloom" then
		lg.speed = math.min(K.maxSpeed, lg.speed + K.speedPerWrap)
		lg.shakeUntil = now + K.shakeSeconds
		return "pips"
	elseif c.legend == "thunderhoof" then
		lg.slowUntil = now + K.slowSeconds
		return "slow"
	elseif c.legend == "borealynx" then
		local points = lg.points
		local nextLeg = lg.leg + lg.dir
		if nextLeg < 1 or nextLeg > #points then lg.dir = -lg.dir; nextLeg = lg.leg + lg.dir end
		lg.blinkFrom = {c.x, c.z}
		lg.blinkTo = {points[nextLeg][1], points[nextLeg][2]}
		lg.blinkAt = now
		lg.leg = nextLeg
		lg.pauseUntil = nil
		return "blink"
	end
	return nil
end

-- A wrap must go around the whole body: the server-measured loop area must be at
-- least the Legend's footprint (Grandbloom is 9 studs wide).
function Legends.wrapLargeEnough(id, area)
	local K = Legends.K[id]
	return K ~= nil and type(area) == "number" and area == area and area >= K.minArea
end

return Legends
