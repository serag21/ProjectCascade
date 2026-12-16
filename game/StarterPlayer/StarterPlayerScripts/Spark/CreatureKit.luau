-- Client-built creatures (WP-06). The server sends only HerdNet entries; the
-- client builds each Spark from design/fable/data/models (Design.Models) at
-- tuning.creatures.globalScale: one invisible anchored Root (PrimaryPart) and
-- the listed parts, unanchored, massless, non-colliding and welded to Root.
-- Ellipsoids are a Part with a SpecialMesh of type Sphere sized to the part.
-- Cosmetic only: every catch is decided from server positions.
local CreatureKit = {}
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Spark")
local Traits = require(Shared:WaitForChild("Traits"))
local RarityFx = require(script.Parent:WaitForChild("RarityFx"))
local SparkArt = require(script.Parent:WaitForChild("SparkArt"))
-- Claude Design creature art (generated from design/sparkart/creature_spec.json). If a
-- species were ever missing there, the legacy Design.Models parts below still build it.
local CreatureArt = require(Shared:WaitForChild("Design"):WaitForChild("CreatureArt"))
-- The three Legends (zone events): hand-built stand-in art in the same format.
local LegendArt = require(script.Parent:WaitForChild("LegendArt"))

local INK = {27, 36, 64}
local WHITE = {255, 249, 231}
local GOLD = {255, 217, 90}
local BLUSH = {255, 150, 170}

-- Silhouette per species; CreatureView maps it to a gait (hopper / glider / roller / walker).
CreatureKit.FAMILY = {pip = "orb", bunvolt = "ears", cubloom = "cube", flutter = "moth",
	sunshell = "shell", ziptail = "comet", prickle = "prism", dunefin = "fin",
	crownlet = "crown", ribbubble = "ribbon", starwhirl = "star", antlume = "antler"}

local function lerpRgb(a, b, t)
	return {a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t}
end

-- Pure: resolve a part colour name to RGB for a species palette.
function CreatureKit.colorOf(name, palette, golden)
	if golden and (name == "body" or name == "bodyDark") then return if name == "body" then GOLD else lerpRgb(GOLD, INK, 0.3) end
	if name == "body" then return palette.body end
	if name == "accent" then return if golden then {255, 244, 190} else palette.accent end
	if name == "bodyDark" then return lerpRgb(palette.body, INK, 0.3) end
	if name == "ink" then return INK end
	if name == "white" then return WHITE end
	if name == "gold" then return GOLD end
	if name == "blush" then return BLUSH end
	if type(name) == "table" then return name end
	return palette.body
end

-- Pure: the part specs for a species at a scale (count is the silhouette budget).
function CreatureKit.specs(models, speciesId, scale)
	local model = models.meadow_creatures.species[speciesId]
	if not model then return nil end
	local out = {}
	for _, part in ipairs(model.parts) do
		table.insert(out, {name = part.name, shape = part.shape, color = part.color,
			size = {part.size[1] * scale, part.size[2] * scale, part.size[3] * scale},
			pos = {part.pos[1] * scale, part.pos[2] * scale, part.pos[3] * scale},
			rot = part.rot or {0, 0, 0}})
	end
	return out
end

-- Pure (hype release): colour for a part under a mutation. Gold reuses the golden
-- palette; Rainbow gives each part its own hue so the whole Spark shimmers.
function CreatureKit.mutationColor(rgb, mutation, partIndex)
	if mutation == 2 then return lerpRgb(rgb, GOLD, 0.75) end
	if mutation == 3 then
		local c = Color3.fromHSV(((partIndex or 1) * 0.13) % 1, 0.55, 1)
		return {c.R * 255, c.G * 255, c.B * 255}
	end
	return rgb
end

-- Roblox: build a model. ctx = {Models, Creatures (Design), scale, golden, traits?, tag?, Art?, art?}.
-- Parts come from the Claude Design art (SparkArt, primitive mode); art = false forces the
-- legacy Design.Models parts (also the fallback for a species missing from CreatureArt).
-- traits (hype release) scale the model by size, tint by mutation and add a rarity
-- tag ("EPIC • $45/s") for Rare and better; tag=false suppresses it (pens).
function CreatureKit.build(speciesId, ctx)
	local traits = if ctx.traits then Traits.clean(ctx.traits) else nil
	local sizeScale = if traits then Traits.SIZES[traits.s].scale else 1
	local def = ctx.Creatures.byId[speciesId]
	-- A Legend is boss-sized in the wild (fx "full"); pens, parades and the album
	-- shrink it to sit with the other Sparks.
	local legend = LegendArt.isLegend(speciesId)
	local scale = if legend and ctx.fx ~= "full" then ctx.scale * LegendArt.SMALL else ctx.scale
	local art = if def and ctx.art ~= false then SparkArt.plan(ctx.Art or (if legend then LegendArt else CreatureArt), speciesId, {
		r = if traits then traits.r else 1, sizeId = if traits then Traits.SIZES[traits.s].id else "normal",
		sizeScale = sizeScale, m = if traits then traits.m else 1, golden = ctx.golden, scale = scale}) else nil
	local specs = if art then {} else CreatureKit.specs(ctx.Models, speciesId, scale * sizeScale)
	if not specs or not def then return nil end
	local model = Instance.new("Model")
	model.Name = "Spark_" .. speciesId
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(0.2, 0.2, 0.2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide, root.CanTouch, root.CanQuery = false, false, false
	root.CastShadow = false
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root
	if art then SparkArt.build(art, model, root) end
	for partIndex, spec in ipairs(specs) do
		local p = Instance.new("Part")
		-- CreatureView blinks parts named Pupil and squashes the part named Body.
		p.Name = if spec.name == "body" then "Body" elseif string.sub(spec.name, 1, 4) == "eye_" then "Pupil" else spec.name
		local rgb = CreatureKit.colorOf(spec.color, def.palette, ctx.golden)
		if traits and traits.m > 1 and not ctx.golden and (spec.color == "body" or spec.color == "bodyDark" or spec.color == "accent") then
			rgb = CreatureKit.mutationColor(rgb, traits.m, partIndex)
		end
		p.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		-- RarityFx reads these: accents turn neon (Epic+), body parts go void (Secret).
		if spec.color == "accent" then p:SetAttribute("Accent", true) end
		if spec.color == "body" or spec.color == "bodyDark" then p:SetAttribute("BodyColor", true) end
		p.Material = if string.sub(spec.name, 1, 4) == "eye_" then Enum.Material.Glass else Enum.Material.SmoothPlastic
		p.Anchored = false
		p.Massless = true
		p.CanCollide, p.CanTouch, p.CanQuery = false, false, false
		p.CastShadow = spec.name == "body"
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		local size = Vector3.new(spec.size[1], spec.size[2], spec.size[3])
		local rot = CFrame.Angles(math.rad(spec.rot[1]), math.rad(spec.rot[2]), math.rad(spec.rot[3]))
		if spec.shape == "cylinder" then
			-- Data axis is local Y; Roblox cylinders run along X.
			p.Shape = Enum.PartType.Cylinder
			p.Size = Vector3.new(size.Y, size.X, size.Z)
			rot = rot * CFrame.Angles(0, 0, math.pi / 2)
		else
			p.Size = Vector3.new(math.max(0.05, size.X), math.max(0.05, size.Y), math.max(0.05, size.Z))
			if spec.shape == "ellipsoid" then
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = p
			end
		end
		p.CFrame = CFrame.new(spec.pos[1], spec.pos[2], spec.pos[3]) * rot
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = root, p
		weld.Parent = p
		p.Parent = model
	end
	model:SetAttribute("Species", speciesId)
	model:SetAttribute("Silhouette", CreatureKit.FAMILY[speciesId] or LegendArt.FAMILY[speciesId] or "orb")
	if legend and ctx.fx == "full" then
		-- A wild Legend: outlined through walls, lit, and named (ZoneFx writes the
		-- wrap count into the tag's second line).
		local rgb = LegendArt.GLOW[speciesId]
		local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		model:SetAttribute("Legend", speciesId)
		local hl = Instance.new("Highlight")
		hl.Name = "LegendGlow"; hl.FillTransparency = 1; hl.OutlineColor = color
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop; hl.Parent = model
		local light = Instance.new("PointLight")
		light.Name = "LegendLight"; light.Range = 16; light.Brightness = 1.4; light.Color = color; light.Parent = root
		local gui = Instance.new("BillboardGui")
		gui.Name = "LegendTag"; gui.Size = UDim2.fromOffset(220, 54); gui.AlwaysOnTop = true; gui.LightInfluence = 0
		gui.StudsOffset = Vector3.new(0, (if art then art.h else 8) + 2, 0); gui.MaxDistance = 220
		-- Anchor the tag by its bottom edge: a fixed-pixel tag centred on the point
		-- slides down over the body as the camera backs off (seen live 2026-12-15).
		gui.SizeOffset = Vector2.new(0, 0.5)
		local label = Instance.new("TextLabel")
		label.Name = "Label"; label.BackgroundTransparency = 1; label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.BuilderSansExtraBold; label.TextScaled = true; label.TextColor3 = color
		label.TextStrokeTransparency = 0; label.TextStrokeColor3 = Color3.fromRGB(20, 20, 40)
		label.Text = string.upper(def.name) .. "\nLOOP ITS WHOLE BODY"
		label.Parent = gui
		gui.Parent = root
	end
	if traits then
		model:SetAttribute("Rarity", traits.r); model:SetAttribute("Size", traits.s); model:SetAttribute("Mutation", traits.m)
		local rarity = Traits.RARITIES[traits.r]
		if traits.r >= 3 and ctx.tag ~= false then
			local gui = Instance.new("BillboardGui")
			gui.Name = "RarityTag"; gui.Size = UDim2.fromOffset(150, 40)
			gui.StudsOffset = Vector3.new(0, (if art then art.h else 2.6 * ctx.scale * sizeScale) + 1, 0)
			gui.MaxDistance = 90; gui.LightInfluence = 0; gui.AlwaysOnTop = traits.r >= 5
			gui.SizeOffset = Vector2.new(0, 0.5) -- bottom-anchored, never over the body at range
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1; label.Size = UDim2.fromScale(1, 1); label.Font = Enum.Font.BuilderSansExtraBold
			label.TextScaled = true; label.TextColor3 = Color3.fromRGB(rarity.color[1], rarity.color[2], rarity.color[3])
			label.TextStrokeTransparency = 0; label.TextStrokeColor3 = if traits.r == 7 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(20, 20, 40)
			local name, extra = Traits.label({r = traits.r, s = traits.s, m = traits.m, golden = ctx.golden})
			local rate = Traits.income(def.value, {r = traits.r, s = traits.s, m = traits.m, golden = ctx.golden}, def.biome)
			label.Text = (if extra ~= "" then extra .. " " else "") .. name .. "\n" .. Traits.money(rate) .. "/s"
			label.Parent = gui
			gui.Parent = model.PrimaryPart
		end
		-- Rarity effects (C3): ctx.fx = "full" (wild), "lite" (pen/parade/Buddy) or false.
		if ctx.fx ~= false and traits.r >= 2 then
			RarityFx.attach(model, {r = traits.r, lite = ctx.fx ~= "full", reduced = ctx.reduced == true, beacon = ctx.beacon,
				design = if art then art.fx else nil, h = if art then art.h else nil, w = if art then art.w else nil})
		end
		if traits.r >= 4 and not model.PrimaryPart:FindFirstChild("RarityGlow") then
			local light = Instance.new("PointLight")
			light.Name = "RarityGlow"; light.Range = 6 + traits.r; light.Brightness = 1.2
			light.Color = Color3.fromRGB(rarity.color[1], rarity.color[2], rarity.color[3])
			light.Parent = model.PrimaryPart
		end
	end
	if ctx.golden then
		model:SetAttribute("Golden", true)
		-- Golden Runaway: always findable (outline through walls) and sparkling.
		local hl = Instance.new("Highlight")
		hl.Name = "GoldenGlow"; hl.FillColor = Color3.fromRGB(255, 217, 90); hl.FillTransparency = 0.6
		hl.OutlineColor = Color3.fromRGB(255, 249, 231); hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.Parent = model
		local sparkle = Instance.new("ParticleEmitter")
		sparkle.Name = "GoldenSparkle"; sparkle.Rate = 8; sparkle.Lifetime = NumberRange.new(0.5, 0.9)
		sparkle.Speed = NumberRange.new(1, 3); sparkle.Size = NumberSequence.new(0.35, 0)
		sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120)); sparkle.LightEmission = 1
		sparkle.Parent = root
	end
	return model
end

return CreatureKit
