--!nonstrict
-- SparkBuilder: builds a Spark Stampede creature Model from creature_spec.json data (primitive parts).
-- Usage:  local model, info = SparkBuilder.build(Spec, "pip", "legendary", { origin = CFrame.new(0, 0, 0) })
-- Notes: positions in the spec are already in Roblox model-local space (X and Z negated from authoring space).
-- Forward is -Z (LookVector). The model origin is the ground point under the creature.

local SparkShapes = require(script.Parent.SparkShapes)
local SparkBuilder = {}

local RAINBOW = { "#FF6B6B", "#FFB347", "#FFE66B", "#6BE39A", "#6BB7FF", "#B38BFF" }
local GOLD = Color3.fromHex("#FFD23C")

local function v3(t)
	return Vector3.new(t[1], t[2], t[3])
end

-- Rotation-only CFrame whose X axis is `x` and whose Y axis is as close to `y` as possible.
local function basis(x, y)
	x = x.Unit
	local yy = y - x * y:Dot(x)
	if yy.Magnitude < 1e-4 then
		yy = (math.abs(x.Y) < 0.9) and Vector3.new(0, 1, 0) or Vector3.new(1, 0, 0)
		yy = yy - x * yy:Dot(x)
	end
	yy = yy.Unit
	return CFrame.fromMatrix(Vector3.new(0, 0, 0), x, yy, x:Cross(yy))
end

local function perpendicular(a)
	local t = (math.abs(a.Y) < 0.9) and Vector3.new(0, 1, 0) or Vector3.new(1, 0, 0)
	return (t - a * t:Dot(a)).Unit
end

local function newPart(name, group, color, material, transparency, className)
	local p = Instance.new(className or "Part")
	p.Name = name
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	p.Anchored = false
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.CastShadow = (group == "base")
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p:SetAttribute("Group", group)
	return p
end

local function mark(parent, name, color, x, y, width, height, transparency)
	local dot = Instance.new("Frame")
	dot.Name = name
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(x, y)
	dot.Size = UDim2.fromScale(width, height)
	dot.BorderSizePixel = 0
	dot.BackgroundColor3 = color
	dot.BackgroundTransparency = transparency or 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = dot
	dot.Parent = parent
end

local function surfaceMark(part, name, color, localPosition, diameter, transparency)
	local anchor = Instance.new("Attachment")
	anchor.Name = name
	anchor.Position = localPosition
	anchor.Parent = part
	local gui = Instance.new("BillboardGui")
	gui.Name = "Mark"
	gui.Size = UDim2.fromScale(diameter, diameter)
	gui.MaxDistance = 78
	gui.LightInfluence = 0.12
	mark(gui, name, color, 0.5, 0.5, 1, 1, transparency)
	gui.Parent = anchor
end

local function eyeDetails(eye, secret, color)
	local size = eye.Size
	local white = Color3.fromHex("#FFFEFC")
	if secret then
		surfaceMark(eye, "VoidPupil", color, Vector3.new(0, 0, -size.Z * 0.53), size.X * 0.58)
	end
	surfaceMark(eye, "Glint", white, Vector3.new(-size.X * 0.16, size.Y * 0.19, -size.Z * 0.63), size.X * 0.24)
	surfaceMark(eye, "ReflectedGlint", white, Vector3.new(size.X * 0.15, -size.Y * 0.15, -size.Z * 0.62),
		size.X * 0.11, 0.15)
end

-- Returns the named part, its model-local frame, and optional composite pieces.
local function makeFromRecord(rec, sc, opts, state)
	local accent = rec.countsAsPart == false or rec.asDecal
	local detailed = opts.geometry ~= "primitive"
	if rec.kind == "Decal" or (accent and (not detailed or opts.details == false)) then
		return nil
	end
	local colorV = Color3.fromHex(rec.color)
	local matName = rec.material or "SmoothPlastic"
	if rec.materialUpgrade == "Metal" and opts.metalGold ~= false then
		matName = "Metal"
	end
	local transparency = rec.transparency
	-- ForceField needs mesh UVs for a reliable effect. Thin translucent plastic
	-- keeps the wing silhouettes visible on Studio graphics presets.
	if matName == "ForceField" then
		matName = "SmoothPlastic"
		if rec.name == "WingL" or rec.name == "WingR" then
			transparency = math.min(transparency or 0.22, 0.22)
		end
	end
	local group = accent and "accent" or rec.group
	local material = Enum.Material[matName]
	local part = newPart(rec.name, group, colorV, material, transparency)
	local pos = v3(rec.position) * sc
	local size = v3(rec.size) * sc
	if rec.name == "WingL" or rec.name == "WingR" then
		pos = Vector3.new(pos.X * 0.77, pos.Y - 0.17 * sc, pos.Z)
	end
	if rec.name == "Scarf" then
		size = Vector3.new(size.X * 2.1, size.Y * 1.13, size.Z * 1.16)
	end
	if rec.group == "base" and (rec.name == "Body" or rec.name == "Torso") then
		size = Vector3.new(size.X * state.bodyWidth, size.Y, size.Z * state.bodyDepth)
	end
	if detailed then
		local function newPiece(className, name)
			return newPart(name, "piece", colorV, material, transparency, className)
		end
		local pieces
		if rec.polygon2D and rec.axesLocal and rec.shape == "Block" and #rec.polygon2D >= 3 then
			if rec.asDecal then
				local normal = v3(rec.axesLocal.u):Cross(v3(rec.axesLocal.v)).Unit
				pos = pos + normal * (0.04 * sc)
			end
			pieces = SparkShapes.plate(rec, sc, state.thick, part, newPiece)
		elseif rec.curvePoints and #rec.curvePoints >= 3 and rec.taperEndDiameters then
			pieces = SparkShapes.tube(rec, sc, state.thick, state.shortenTubes, pos, newPiece)
		end
		if pieces and #pieces > 0 then
			part.Size = Vector3.new(0.2, 0.2, 0.2)
			part.Transparency = 1
			part.CastShadow = false
			return part, CFrame.new(pos), pieces
		end
	end
	local cf

	if rec.shape == "Ball" then
		part.Size = size
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Scale = Vector3.new(1, 1, 1)
		mesh.Parent = part
		cf = CFrame.new(pos)
	elseif rec.shape == "Cylinder" and rec.axisLocal then
		-- Tube: Cylinder length runs along X; point X down the path direction.
		local ax = v3(rec.axisLocal)
		local thick = state.thick
		if state.shortenTubes and state.shortenTubes ~= 1 then
			size = Vector3.new(size.X * state.shortenTubes, size.Y, size.Z)
		end
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(size.X, size.Y * thick, size.Z * thick)
		cf = CFrame.new(pos) * basis(ax, perpendicular(ax))
	elseif rec.shape == "Cylinder" then
		-- Flat elliptical disc (aura, wing, ring). Thickness along X, so X points along the plate normal.
		local u, v = v3(rec.axesLocal.u), v3(rec.axesLocal.v)
		local n = u:Cross(v)
		part.Shape = Enum.PartType.Cylinder
		part.Size = size
		cf = CFrame.new(pos) * basis(n, u)
	elseif rec.shape == "Block" and rec.axesLocal then
		-- Thin polygon plate: bounding box of the polygon, centred on the polygon.
		local u, v = v3(rec.axesLocal.u), v3(rec.axesLocal.v)
		local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
		for _, pt in ipairs(rec.polygon2D) do
			minX, maxX = math.min(minX, pt[1]), math.max(maxX, pt[1])
			minY, maxY = math.min(minY, pt[2]), math.max(maxY, pt[2])
		end
		local centre = u * ((minX + maxX) / 2) * sc + v * ((minY + maxY) / 2) * sc
		part.Size = size
		cf = CFrame.new(pos + centre) * basis(u, v)
	elseif rec.shape == "Block" and rec.axisLocal then
		-- Gem (bipyramid stand-in): block with Y along the gem axis, turned 45 degrees about it.
		local ax = v3(rec.axisLocal)
		part.Size = size
		cf = CFrame.new(pos) * basis(perpendicular(ax), ax) * CFrame.Angles(0, math.rad(45), 0)
	else
		part.Size = size
		local rot = CFrame.new()
		if rec.rotationDeg then
			rot = CFrame.Angles(math.rad(rec.rotationDeg[1]), math.rad(rec.rotationDeg[2]), math.rad(rec.rotationDeg[3]))
		end
		cf = CFrame.new(pos) * rot
	end
	return part, cf
end

local function applyMutation(part, rec, index, mutation, opts)
	if mutation == "gold" then
		part.Color = part.Color:Lerp(GOLD, 0.8)
		if rec.shape == "Ball" and rec.group == "base" then
			part.Material = Enum.Material.Metal
		end
	elseif mutation == "rainbow" then
		part.Color = Color3.fromHex(RAINBOW[((index - 1) % #RAINBOW) + 1])
	end
end

local function sizeRules(spec, sizeName)
	local meta = spec.Meta
	local s = meta.sizes[sizeName or "normal"]
	assert(s, "unknown size " .. tostring(sizeName))
	local rules = { scale = s.scale, eye = 1, thick = 1, footWide = 1, shortenTubes = 1, bodyWidth = 1, bodyDepth = 1 }
	if sizeName == "tiny" then
		rules.eye = 1.28
		rules.shortenTubes = 0.78
		rules.bodyWidth = 1.07
		rules.bodyDepth = 1.04
	elseif sizeName == "colossal" then
		rules.eye = 0.82
		rules.thick = 1.4
		rules.footWide = 1.35
		rules.bodyWidth = 1.12
		rules.bodyDepth = 1.07
	end
	return rules
end

function SparkBuilder.build(spec, speciesId, rarityId, opts)
	opts = opts or {}
	local species, r = spec.get(speciesId, rarityId)
	local rules = sizeRules(spec, opts.size)
	local sc = rules.scale
	local origin = opts.origin or CFrame.new()

	local model = Instance.new("Model")
	model.Name = species.name .. " (" .. r.rarity .. ")"
	model:SetAttribute("SpeciesId", speciesId)
	model:SetAttribute("Rarity", rarityId)
	model:SetAttribute("Size", opts.size or "normal")
	model:SetAttribute("Mutation", opts.mutation or "")

	local info = {
		model = model, species = species, rarity = r, rules = rules, scale = sc, origin = origin,
		parts = {}, locals = {}, welds = {}, baseC0 = {}, baseSize = {}, attachments = {},
		counts = { base = 0, effect = 0 },
		physicalParts = 0, subs = {},
	}
	local state = rules

	local root
	local rootLocal
	local list = {}
	for i, rec in ipairs(r.parts) do
		local part, cf, pieces = makeFromRecord(rec, sc, opts, state)
		if part then
			if rec.group == "base" and rules.footWide ~= 1 and string.find(rec.name, "Foot") then
				part.Size = Vector3.new(part.Size.X * rules.footWide, part.Size.Y, part.Size.Z * rules.footWide)
			end
			if opts.mutation then
				applyMutation(part, rec, i, opts.mutation, opts)
				for _, piece in ipairs(pieces or {}) do
					applyMutation(piece.part, rec, i, opts.mutation, opts)
				end
			end
			table.insert(list, { part = part, cf = cf, rec = rec, pieces = pieces })
			if rec.group == "base" and (rec.name == "Body" or rec.name == "Torso") and not root then
				root = part
				rootLocal = cf
			end
		end
	end

	-- Eyes from the face record: two dark ellipsoids on the front of the head (front is -Z).
	local face = r.face
	local hc, hr = v3(face.headCentre) * sc, v3(face.headRadii) * sc
	local flatFront
	for _, entry in ipairs(list) do
		if entry.rec.shape == "Block" and (entry.part == root or entry.part.Name == "Head") then
			flatFront = entry.cf.Position.Z - entry.part.Size.Z * 0.5
		end
	end
	local eyeColor = Color3.fromHex(face.pupilColor)
	local eyeMat = Enum.Material.SmoothPlastic
	if rarityId == "secret" then
		eyeColor = Color3.fromHex("#78FFF6")
		eyeMat = Enum.Material.Neon
	end
	local ed = math.min(hr.X, hr.Y) * 0.66 * rules.eye
	for _, side in ipairs({ -1, 1 }) do
		local eye = newPart(side < 0 and "EyeL" or "EyeR", "base", eyeColor, eyeMat, 0)
		eye.Size = Vector3.new(ed * 0.85, ed, ed * 0.55)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Scale = Vector3.new(1, 1, 1)
		mesh.Parent = eye
		if opts.details ~= false then
			eyeDetails(eye, rarityId == "secret", Color3.fromHex(face.pupilColor))
		end
		local eyeZ = flatFront and flatFront - eye.Size.Z * 0.08 or hc.Z - hr.Z * 0.88
		local ecf = CFrame.new(hc.X + side * hr.X * 0.42, hc.Y + hr.Y * 0.04, eyeZ)
		table.insert(list, { part = eye, cf = ecf, rec = { name = eye.Name, group = "base" } })
	end

	if not root then
		root = list[1].part
		rootLocal = list[1].cf
	end
	root.Anchored = opts.anchored ~= false
	rootLocal = rootLocal or CFrame.new()
	local rootInv = rootLocal:Inverse()
	root.CFrame = origin * rootLocal

	for _, e in ipairs(list) do
		local p = e.part
		info.parts[p.Name] = p
		info.locals[p.Name] = e.cf
		info.baseSize[p.Name] = p.Size
		local accent = e.rec.countsAsPart == false or e.rec.asDecal
		local group = accent and "accent" or e.rec.group
		if not accent then
			info.counts[group] = (info.counts[group] or 0) + 1
		end
		info.physicalParts = info.physicalParts + 1
		p:SetAttribute("Group", group)
		if p ~= root then
			local weld = Instance.new("Weld")
			weld.Name = "W_" .. p.Name
			weld.Part0 = root
			weld.Part1 = p
			weld.C0 = rootInv * e.cf
			weld.C1 = CFrame.new()
			weld.Parent = p
			info.welds[p.Name] = weld
			info.baseC0[p.Name] = weld.C0
			p.CFrame = origin * e.cf
		end
		p.Parent = model
		if e.pieces then
			local subs = {}
			for _, piece in ipairs(e.pieces) do
				piece.part.CFrame = origin * e.cf * piece.cf
				piece.part.Parent = p
				local weld = Instance.new("Weld")
				weld.Name = "PieceWeld"
				weld.Part0 = p
				weld.Part1 = piece.part
				weld.C0 = piece.cf
				weld.Parent = piece.part
				table.insert(subs, { part = piece.part, weld = weld, c0 = piece.cf, size = piece.part.Size })
			end
			info.subs[p.Name] = subs
			info.physicalParts = info.physicalParts + #subs
		end
	end

	if opts.details ~= false then
		local head = info.parts.Head or root
		local headInv = info.locals[head.Name]:Inverse()
		local blush = Color3.fromHex(rarityId == "secret" and "#FF5CE0" or "#F88CA9")
		for _, side in ipairs({-1, 1}) do
			local cheekZ = flatFront and flatFront - 0.035 * sc or hc.Z - hr.Z * 0.77
			local cheek = Vector3.new(hc.X + side * hr.X * 0.64, hc.Y - hr.Y * 0.22, cheekZ)
			surfaceMark(head, "Cheek", blush, headInv * cheek, math.min(hr.X, hr.Y) * 0.24, 0.12)
		end
		for _, rec in ipairs(r.parts) do
			if rec.kind == "Decal" and rec.normalLocal and rec.radius then
				local position = v3(rec.position) * sc
				local target, distance = head.Name, math.huge
				for _, entry in ipairs(list) do
					if entry.rec.group == "base" and not string.match(entry.part.Name, "^Eye[LR]$") then
						local delta = entry.cf:Inverse() * position
						local half = entry.part.Size * 0.5
						local outside = Vector3.new(math.max(0, math.abs(delta.X) - half.X),
							math.max(0, math.abs(delta.Y) - half.Y), math.max(0, math.abs(delta.Z) - half.Z))
						local score = outside.Magnitude + delta.Magnitude * 0.04
						if score < distance then target, distance = entry.part.Name, score end
					end
				end
				local spot = position + v3(rec.normalLocal) * (0.025 * sc)
				surfaceMark(info.parts[target], rec.name, Color3.fromHex(rec.color),
					info.locals[target]:Inverse() * spot, math.max(rec.radius * 2 * 1.7, 0.32) * sc, 0)
			end
		end
	end

	if rarityId == "secret" and opts.outline ~= false then
		local outline = Instance.new("Highlight")
		outline.Name = "VoidOutline"
		outline.Adornee = model
		outline.DepthMode = Enum.HighlightDepthMode.Occluded
		outline.FillTransparency = 1
		outline.OutlineColor = Color3.fromHex("#C3FFF8")
		outline.OutlineTransparency = 0.28
		outline.Parent = model
	end

	-- Attachments live on the root part, expressed in root space.
	for name, pos in pairs(r.attachments) do
		local a = Instance.new("Attachment")
		a.Name = name
		a.CFrame = rootInv * CFrame.new(v3(pos) * sc)
		a.Parent = root
		info.attachments[name] = a
	end

	model.PrimaryPart = root
	model.WorldPivot = origin
	info.root = root
	info.rootLocal = rootLocal
	-- The exported part positions already include the rarity's static lift.
	info.hover = 0
	if opts.parent then
		model.Parent = opts.parent
	end
	return model, info
end

-- Budget audit over the whole spec. Returns (ok, problems, table of counts).
function SparkBuilder.audit(spec)
	local meta = spec.Meta
	local problems, counts = {}, {}
	for _, sid in ipairs(spec.SpeciesIds) do
		for _, rid in ipairs(spec.RarityIds) do
			local _, r = spec.get(sid, rid)
			local base, effect = 2, 0 -- two eye parts are always added
			for _, rec in ipairs(r.parts) do
				if rec.countsAsPart ~= false and rec.kind ~= "Decal" and not rec.asDecal then
					if rec.group == "base" then
						base = base + 1
					else
						effect = effect + 1
					end
				end
			end
			counts[sid .. "/" .. rid] = { base = base, effect = effect }
			if base > meta.budgets.basePartsMax then
				table.insert(problems, string.format("%s/%s: %d base parts (max %d)", sid, rid, base, meta.budgets.basePartsMax))
			end
			if effect > meta.budgets.effectPartsMax then
				table.insert(problems, string.format("%s/%s: %d effect parts (max %d)", sid, rid, effect, meta.budgets.effectPartsMax))
			end
			if base ~= r.basePartCount or effect ~= r.effectPartCount then
				table.insert(problems, string.format("%s/%s: spec says %d+%d but records give %d+%d", sid, rid, r.basePartCount, r.effectPartCount, base, effect))
			end
		end
	end
	return #problems == 0, problems, counts
end

return SparkBuilder
