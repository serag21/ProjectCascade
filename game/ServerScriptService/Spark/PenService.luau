-- Hype release (H1): the Pen Plaza. Six player plots south of the Meadow field
-- (meadow.json penPlaza). The server builds the static plot (floor, fence, sign) and
-- publishes each owner's pen as player attributes; clients draw the Sparks:
--   SparkPlot   = plot index (1..6) or 0
--   SparkPen    = the best 12 pen entries, comma-joined (Traits.encode strings)
--   SparkIncome = $ per second after multipliers (number)
--   SparkPenCount = total Sparks in the pen
-- Attributes replicate to every client, so everyone sees everyone's pen.
local PenService = {}
PenService.__index = PenService
PenService.DISPLAY = 12

local WHITE = Color3.fromRGB(255, 249, 231)
local PLOT_COLORS = {
	Color3.fromRGB(255, 132, 177), Color3.fromRGB(114, 232, 164), Color3.fromRGB(255, 210, 65),
	Color3.fromRGB(126, 172, 255), Color3.fromRGB(179, 146, 255), Color3.fromRGB(255, 160, 90),
}

local function part(parent, name, size, cf, color, material)
	local p = Instance.new("Part")
	p.Name = name; p.Size = size; p.CFrame = cf; p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true; p.CanCollide = true; p.CastShadow = false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Pure: plot centre and spawn in arena-relative coordinates.
function PenService.layout(plaza, index)
	local plot = plaza.plots[index]
	if not plot then return nil end
	return {x = plot.x, z = plot.z, size = plaza.size, spawn = {x = plot.x, z = plaza.spawnZ}}
end

-- ctx: {def = arena def (meadow), origin = Vector3, ground = function(x, z) -> y, parent = Instance}
function PenService.new(ctx)
	local self = setmetatable({ctx = ctx, owners = {}, plots = {}}, PenService)
	return self
end

function PenService:build()
	local plaza = self.ctx.def.penPlaza
	if not plaza then return end
	local folder = Instance.new("Model")
	folder.Name = "PenPlaza"
	folder.Parent = self.ctx.parent
	for index in ipairs(plaza.plots) do
		local l = PenService.layout(plaza, index)
		local y = self.ctx.ground(l.x, l.z)
		local base = self.ctx.origin + Vector3.new(l.x, y, l.z)
		local color = PLOT_COLORS[index] or WHITE
		local m = Instance.new("Model"); m.Name = "Plot" .. index; m:SetAttribute("PlotIndex", index); m.Parent = folder
		part(m, "Floor", Vector3.new(l.size, 0.6, l.size), CFrame.new(base + Vector3.new(0, 0.1, 0)), color:Lerp(WHITE, 0.55), Enum.Material.SmoothPlastic)
		-- Low fence on three sides; the north side (towards the field) stays open.
		local h, half = 1.6, l.size / 2
		part(m, "FenceS", Vector3.new(l.size, h, 0.5), CFrame.new(base + Vector3.new(0, h / 2 + 0.3, half)), WHITE)
		part(m, "FenceW", Vector3.new(0.5, h, l.size), CFrame.new(base + Vector3.new(-half, h / 2 + 0.3, 0)), WHITE)
		part(m, "FenceE", Vector3.new(0.5, h, l.size), CFrame.new(base + Vector3.new(half, h / 2 + 0.3, 0)), WHITE)
		for _, side in ipairs({-1, 1}) do
			part(m, "Post", Vector3.new(0.8, 3, 0.8), CFrame.new(base + Vector3.new(side * half, 1.8, -half)), color)
		end
		local spawnY = self.ctx.ground(l.spawn.x, l.spawn.z)
		local pad = part(m, "SpawnPad", Vector3.new(5, 0.3, 5), CFrame.new(self.ctx.origin + Vector3.new(l.spawn.x, spawnY + 0.05, l.spawn.z)), color, Enum.Material.Neon)
		pad.CanCollide = false
		-- Sign: owner name and income, readable from the field.
		local signPost = part(m, "SignPost", Vector3.new(0.6, 6, 0.6), CFrame.new(base + Vector3.new(0, 3.3, half + 0.6)), WHITE)
		local gui = Instance.new("BillboardGui")
		gui.Name = "Sign"; gui.Size = UDim2.fromOffset(220, 70); gui.StudsOffset = Vector3.new(0, 4.5, 0)
		gui.AlwaysOnTop = false; gui.MaxDistance = 140; gui.LightInfluence = 0; gui.Parent = signPost
		local title = Instance.new("TextLabel")
		title.Name = "Owner"; title.BackgroundTransparency = 1; title.Size = UDim2.fromScale(1, 0.5)
		title.Font = Enum.Font.BuilderSansExtraBold; title.TextScaled = true; title.TextColor3 = WHITE
		title.TextStrokeTransparency = 0.2; title.Text = "EMPTY PEN"; title.Parent = gui
		local income = Instance.new("TextLabel")
		income.Name = "Income"; income.BackgroundTransparency = 1; income.Size = UDim2.fromScale(1, 0.5); income.Position = UDim2.fromScale(0, 0.5)
		income.Font = Enum.Font.BuilderSansBold; income.TextScaled = true; income.TextColor3 = Color3.fromRGB(120, 255, 140)
		income.TextStrokeTransparency = 0.2; income.Text = ""; income.Parent = gui
		self.plots[index] = {model = m, owner = title, income = income, layout = l}
	end
	return folder
end

-- First free plot (lowest index). -> index or nil (more players than plots).
function PenService:assign(player)
	for index = 1, #self.plots do
		if self.owners[index] == nil then
			self.owners[index] = player
			player:SetAttribute("SparkPlot", index)
			self.plots[index].owner.Text = string.upper(player.DisplayName) .. "'S PEN"
			return index
		end
	end
	player:SetAttribute("SparkPlot", 0)
	return nil
end

function PenService:release(player)
	for index, owner in pairs(self.owners) do
		if owner == player then
			self.owners[index] = nil
			local plot = self.plots[index]
			if plot then plot.owner.Text = "EMPTY PEN"; plot.income.Text = "" end
		end
	end
end

function PenService:plotOf(player)
	for index, owner in pairs(self.owners) do if owner == player then return index end end
	return nil
end

-- World spawn (CFrame) for a player's plot, facing the field; nil without a plot.
function PenService:spawnFor(player)
	local index = self:plotOf(player)
	local plot = index and self.plots[index]
	if not plot then return nil end
	local l = plot.layout
	local y = self.ctx.ground(l.spawn.x, l.spawn.z)
	local at = self.ctx.origin + Vector3.new(l.spawn.x, y + 3, l.spawn.z)
	return CFrame.lookAt(at, at + Vector3.new(0, 0, -10))
end

-- sorted: pen entries best first; rate: $/s after multipliers; money: Traits.money.
function PenService:publish(player, sorted, rate, money)
	local top = {}
	for i = 1, math.min(#sorted, PenService.DISPLAY) do top[i] = sorted[i] end
	player:SetAttribute("SparkPen", table.concat(top, ","))
	player:SetAttribute("SparkPenCount", #sorted)
	player:SetAttribute("SparkIncome", rate)
	local index = self:plotOf(player)
	local plot = index and self.plots[index]
	if plot then plot.income.Text = money(rate) .. "/s" end
end

return PenService
