-- Hype release (H1): draws every player's pen in the Pen Plaza from the replicated
-- attributes PenService publishes (SparkPlot, SparkPen). Cosmetic only. Up to 12
-- Sparks per pen on a 4 x 3 grid, best first, with a gentle bob for nearby pens.
local Players = game:GetService("Players")
local PenView = {}

-- Pure: grid offsets (arena-relative) for slot i (1..12) inside a plot of `size`.
function PenView.slotOffset(i, size)
	local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
	local step = size / 4.6
	return (col - 1.5) * step, (row - 1) * step * 1.05
end

-- Pure: parse the SparkPen attribute into entries (bounded).
function PenView.parse(text, decode)
	local out = {}
	if type(text) ~= "string" or #text > 2000 then return out end
	for entry in string.gmatch(text, "[^,]+") do
		local item = decode(entry)
		if item then table.insert(out, item) end
		if #out >= 12 then break end
	end
	return out
end

-- ctx: {plaza = Design meadow.penPlaza, origin = Vector3, ground(x, z) -> y,
--   build(item) -> Model, folder = Instance, decode = Traits.decode, reducedMotion() -> bool,
--   camera() -> Camera}
function PenView.new(ctx)
	local self = {}
	local pens = {} -- [player] = {plot, text, models = {}}
	local conns = {}

	local function clear(pen)
		for _, m in ipairs(pen.models) do m:Destroy() end
		pen.models = {}
	end

	local function draw(player)
		local pen = pens[player]
		if not pen then return end
		local plot = player:GetAttribute("SparkPlot")
		local text = player:GetAttribute("SparkPen")
		if plot == pen.plot and text == pen.text then return end
		pen.plot, pen.text = plot, text
		clear(pen)
		local p = type(plot) == "number" and ctx.plaza.plots[plot]
		if not p then return end
		for i, item in ipairs(PenView.parse(text, ctx.decode)) do
			local ox, oz = PenView.slotOffset(i, ctx.plaza.size)
			local x, z = p.x + ox, p.z + oz
			local model = ctx.build(item)
			if model then
				local base = ctx.origin + Vector3.new(x, ctx.ground(x, z) + 0.6, z)
				model:PivotTo(CFrame.new(base) * CFrame.Angles(0, math.pi, 0)) -- face the field
				model:SetAttribute("PenBase", base)
				model:SetAttribute("PenPhase", i * 0.7)
				model.Parent = ctx.folder
				table.insert(pen.models, model)
			end
		end
	end

	local function track(player)
		if pens[player] then return end
		pens[player] = {models = {}}
		table.insert(conns, player:GetAttributeChangedSignal("SparkPen"):Connect(function() draw(player) end))
		table.insert(conns, player:GetAttributeChangedSignal("SparkPlot"):Connect(function() draw(player) end))
		draw(player)
	end

	for _, player in ipairs(Players:GetPlayers()) do track(player) end
	table.insert(conns, Players.PlayerAdded:Connect(track))
	table.insert(conns, Players.PlayerRemoving:Connect(function(player)
		local pen = pens[player]
		if pen then clear(pen); pens[player] = nil end
	end))

	-- Bob nearby pens at ~15 Hz (one PivotTo per model; anchored welded roots).
	local acc = 0
	function self.step(dt, now)
		acc += dt
		if acc < 1 / 15 then return end
		acc = 0
		if ctx.reducedMotion() then return end
		local cam = ctx.camera()
		local camPos = cam and cam.CFrame.Position
		for _, pen in pairs(pens) do
			for _, model in ipairs(pen.models) do
				local base = model:GetAttribute("PenBase")
				if typeof(base) == "Vector3" and (not camPos or (base - camPos).Magnitude < 90) then
					local phase = model:GetAttribute("PenPhase") or 0
					local hop = math.max(0, math.sin(now * 3 + phase)) * 0.6
					model:PivotTo(CFrame.new(base + Vector3.new(0, hop, 0)) * CFrame.Angles(0, math.pi + math.sin(now * 0.8 + phase) * 0.4, 0))
				end
			end
		end
	end

	function self.count()
		local n = 0
		for _, pen in pairs(pens) do n += #pen.models end
		return n
	end

	function self.destroy()
		for _, c in ipairs(conns) do c:Disconnect() end
		for _, pen in pairs(pens) do clear(pen) end
		pens = {}
	end
	return self
end

return PenView
