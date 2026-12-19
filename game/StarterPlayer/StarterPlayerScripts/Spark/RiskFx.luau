-- RiskFx (2026-12-18): the client side of the risk elements (Shared/Risk.luau).
-- Cosmetic only: the server decides every fall, spill, hit and trample.
--   * Moving obstacles (hay bale, boulder, swinging lantern) are posed every frame
--     from the shared arena clock with the same pure Risk.pose the server hit-tests
--     (no per-frame replication). They keep moving with reduced motion: they are
--     gameplay, not decoration.
--   * Chasm mist stops with reduced motion.
--   * Crumbling crossings: a slab whose Crumble attribute is "shake" (set by the
--     server) jitters and warms in colour until it drops; with reduced motion it
--     only changes colour.
--   * Feedback: "Fell" (a short fade, instant with reduced motion; toast; rings on
--     the spilled Sparks), "Zap" (obstacle / static / sweep hits: callout and toast;
--     no client code handled it before) and "Trampled" (daze, callout, toast).
local RiskFx = {}
local Risk = if game then require(game:GetService("ReplicatedStorage"):WaitForChild("Spark"):WaitForChild("Risk")) else nil
local GroundMap = if game then require(game:GetService("ReplicatedStorage"):WaitForChild("Spark"):WaitForChild("GroundMap")) else nil
function RiskFx.use(risk, groundMap) Risk = risk; GroundMap = groundMap or GroundMap end

RiskFx.FADE_IN, RiskFx.FADE_HOLD, RiskFx.FADE_OUT = 0.12, 0.1, 0.45
RiskFx.FADE_DEPTH = 0.35 -- darkest transparency of the fall fade (never a full blackout)
RiskFx.SHAKE = 0.09 -- studs of slab jitter while it shakes
RiskFx.WARN = Color3.fromRGB(255, 120, 70) -- a shaking slab warms toward this

-- Pure: a shaking slab's local jitter at time t (reduced motion: none).
function RiskFx.jitter(t, reduced)
	if reduced or type(t) ~= "number" or t ~= t then return 0, 0, 0 end
	local a = RiskFx.SHAKE
	return math.sin(t * 61) * a, math.sin(t * 43 + 1) * a * 0.5, math.cos(t * 53) * a
end

-- Pure: fall-fade transparency at `t` seconds after the fall (1 = clear).
function RiskFx.fade(t, reduced)
	if reduced or type(t) ~= "number" or t ~= t or t < 0 then return 1 end
	if t < RiskFx.FADE_IN then return 1 - (1 - RiskFx.FADE_DEPTH) * t / RiskFx.FADE_IN end
	t -= RiskFx.FADE_IN
	if t < RiskFx.FADE_HOLD then return RiskFx.FADE_DEPTH end
	t -= RiskFx.FADE_HOLD
	if t < RiskFx.FADE_OUT then return RiskFx.FADE_DEPTH + (1 - RiskFx.FADE_DEPTH) * t / RiskFx.FADE_OUT end
	return 1
end

-- Body frame shared with WorldKit.obstacleFrame: X along the track, Y up.
function RiskFx.frame(o, pose, origin)
	local u = Vector3.new(o.ux, 0, o.uz)
	if o.kind == "swing" then
		local cx, cz = (o.ax + o.bx) / 2, (o.az + o.bz) / 2
		return CFrame.fromMatrix(origin + Vector3.new(cx, o.g + o.pivot, cz), u, Vector3.yAxis) * CFrame.Angles(0, 0, pose.swing)
	end
	return CFrame.fromMatrix(origin + Vector3.new(pose.x, pose.y, pose.z), u, Vector3.yAxis) * CFrame.Angles(0, 0, -pose.roll)
end

-- Animate one arena model's risk pieces. opts: {clock() -> arena clock, reduced(),
-- origin (Vector3)}. -> {step(dt, now), stop()}. Pieces that are not there yet
-- (instance streaming) are looked up again once a second.
function RiskFx.animate(model, def, opts)
	local bodies, mists = {}, {}
	for _, o in ipairs(Risk.obstacles(def)) do table.insert(bodies, {o = o}) end
	local chasms = {}
	for _, f in ipairs(def.features or {}) do
		if f.type == "chasm" then table.insert(chasms, {id = f.id}) end
	end
	local slabs = {}
	for _, d in ipairs(GroundMap and GroundMap.crossings(def) or {}) do
		for i = 1, d.tiles do table.insert(slabs, {id = d.id, name = "Slab" .. i}) end
	end
	local self = {bodies = bodies, slabs = slabs}
	local calm, nextScan = nil, -math.huge
	local function scan()
		for _, entry in ipairs(slabs) do
			if not (entry.part and entry.part.Parent) then
				local m = model:FindFirstChild(entry.id)
				local slab = m and m:FindFirstChild(entry.name)
				if slab then entry.part, entry.base, entry.color, entry.moved = slab, slab.CFrame, slab.Color, false end
			end
		end
		for _, entry in ipairs(bodies) do
			if not (entry.body and entry.body.Parent) then
				local m = model:FindFirstChild(entry.o.id)
				entry.body = m and m:FindFirstChild("Body")
			end
		end
		for _, entry in ipairs(chasms) do
			if not entry.found then
				local m = model:FindFirstChild(entry.id)
				for _, item in ipairs(m and m:GetDescendants() or {}) do
					if item:IsA("ParticleEmitter") and item.Name == "Mist" then
						table.insert(mists, item); entry.found = true
						if calm ~= nil then item.Enabled = not calm end
					end
				end
			end
		end
	end
	function self.step(_dt, now)
		if type(now) ~= "number" or now >= nextScan then nextScan = (tonumber(now) or 0) + 1; scan() end
		local t = opts.clock()
		for _, entry in ipairs(bodies) do
			if entry.body and entry.body.Parent then entry.body:PivotTo(RiskFx.frame(entry.o, Risk.pose(entry.o, t), opts.origin)) end
		end
		local reduced = opts.reduced and opts.reduced() or false
		for _, entry in ipairs(slabs) do
			local slab = entry.part
			if slab and slab.Parent then
				if slab:GetAttribute("Crumble") == "shake" then
					local x, y, z = RiskFx.jitter(os.clock(), reduced)
					slab.CFrame = entry.base * CFrame.new(x, y, z)
					slab.Color = entry.color:Lerp(RiskFx.WARN, 0.55)
					entry.moved = true
				elseif entry.moved then
					slab.CFrame, slab.Color, entry.moved = entry.base, entry.color, false
				end
			end
		end
		if reduced ~= calm then
			calm = reduced
			for _, e in ipairs(mists) do e.Enabled = not reduced end
		end
	end
	function self.stop()
		for _, e in ipairs(mists) do e.Enabled = true end
		for _, entry in ipairs(slabs) do
			if entry.moved and entry.part then entry.part.CFrame, entry.part.Color, entry.moved = entry.base, entry.color, false end
		end
		table.clear(bodies)
	end
	return self
end

-- ctx: {gui, hud, sfx, loopFx, movement, reduced(), clock(), arena() -> (model, def, origin)}
function RiskFx.new(ctx)
	local self = {}
	local TweenService = game:GetService("TweenService")
	local shade = Instance.new("Frame")
	shade.Name = "FallFade"
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Color3.fromRGB(16, 12, 30)
	shade.BackgroundTransparency = 1
	shade.BorderSizePixel = 0
	shade.ZIndex = 50
	shade.Active = false
	shade.Parent = ctx.gui
	local current, animator = nil, nil
	function self.step(now)
		local model, def, origin = ctx.arena()
		if model ~= current then
			if animator then animator.stop() end
			animator = if model and def then RiskFx.animate(model, def, {clock = ctx.clock, reduced = ctx.reduced, origin = origin}) else nil
			current = model
		end
		if animator then animator.step(0, now) end
	end
	local function fade()
		if ctx.reduced() then return end
		shade.BackgroundTransparency = 1
		local inn = TweenService:Create(shade, TweenInfo.new(RiskFx.FADE_IN), {BackgroundTransparency = RiskFx.FADE_DEPTH})
		inn.Completed:Connect(function()
			task.delay(RiskFx.FADE_HOLD, function()
				TweenService:Create(shade, TweenInfo.new(RiskFx.FADE_OUT), {BackgroundTransparency = 1}):Play()
			end)
		end)
		inn:Play()
	end
	-- -> true when the feedback kind was handled here.
	function self.feedback(data, extra, now)
		if data.kind == "Fell" then
			fade()
			ctx.hud.callout(if (extra.spilled or 0) > 0 then "FELL! Sparks spilled" else "FELL!", now)
			ctx.hud.toast(data.text, now)
			ctx.sfx.play("loop_whiff", 0.6)
			ctx.sfx.play("dash_empty", 0.8)
			for _, at in ipairs(type(extra.spots) == "table" and extra.spots or {}) do
				if typeof(at) == "Vector3" then ctx.loopFx.hopRing(at) end
			end
			return true
		elseif data.kind == "Zap" then
			-- Obstacle bonks, static zaps and sweeps (server hit()).
			local tag = type(extra.tags) == "table" and extra.tags[1] or "ZAP"
			ctx.hud.callout(tostring(tag) .. "!", now)
			if data.text and data.text ~= "" then ctx.hud.toast(data.text, now) end
			ctx.sfx.play("bounce_cap", 0.8)
			if typeof(data.position) == "Vector3" then ctx.loopFx.hopRing(data.position) end
			return true
		elseif data.kind == "Trampled" then
			if ctx.movement and ctx.movement.daze then ctx.movement.daze(tonumber(extra.seconds) or 1) end
			ctx.hud.callout("TRAMPLED!", now)
			ctx.hud.toast(data.text, now)
			ctx.sfx.play("boop", 0.6)
			return true
		end
		return false
	end
	return self
end

return RiskFx
