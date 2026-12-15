-- SparkArt: builds the Claude Design creatures (docs/design/CLAUDE_DESIGN_HANDOFF.md) from the
-- generated Design.CreatureArt data, in the spec's primitive mode (the handoff's production
-- choice for crowds until real meshes and mobile benchmarks exist).
--
-- plan() is pure (tests/SparkArt.spec.luau runs it for all 84 variants x sizes x mutations);
-- build() turns a plan into one invisible anchored Root at the feet plus welded parts, the
-- same contract CreatureKit models always had (CreatureView pivots the Root, blinks parts
-- named Pupil, masks the part named Body). The animated rarity effects stay in RarityFx,
-- which receives plan.fx (design dimensions at the model's scale).
local SparkArt = {}

-- Design studs -> game studs: keeps the herd at its previous on-screen size
-- (median height ratio of the old models to the design's Commons).
SparkArt.ART_SCALE = 0.75

local GOLD = {255, 210, 60} -- #FFD23C
local RAINBOW = {"#FF6B6B", "#FFB347", "#FFE66B", "#6BE39A", "#6BB7FF", "#B38BFF"}
local SECRET_EYE = "#78FFF6"
local MATERIALS = {SmoothPlastic = true, Neon = true, Glass = true, Metal = true}

-- SparkBuilder.sizeRules: tiny and colossal change proportions, not only scale.
SparkArt.SIZE_RULES = {
	tiny = {eye = 1.28, shortenTubes = 0.78, bodyWidth = 1.07, bodyDepth = 1.04},
	colossal = {eye = 0.82, thick = 1.4, footWide = 1.35, bodyWidth = 1.12, bodyDepth = 1.07},
}

function SparkArt.hexToRgb(hex)
	local r, g, b = string.match(hex, "^#?(%x%x)(%x%x)(%x%x)$")
	if not r then return {255, 255, 255} end
	return {tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)}
end

local function lerp(a, b, t)
	return {a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t}
end

local function rule(sizeId, key)
	local r = SparkArt.SIZE_RULES[sizeId]
	return if r and r[key] then r[key] else 1
end

-- Half-extents along the model's X, Y, Z axes of a (possibly rotated) plan part.
function SparkArt.halfExtents(p)
	local sx, sy, sz = p.size[1] * 0.5, p.size[2] * 0.5, p.size[3] * 0.5
	local x, y = p.x, p.y
	if not x then return sx, sy, sz end
	local z = {x[2] * y[3] - x[3] * y[2], x[3] * y[1] - x[1] * y[3], x[1] * y[2] - x[2] * y[1]}
	return math.abs(x[1]) * sx + math.abs(y[1]) * sy + math.abs(z[1]) * sz,
		math.abs(x[2]) * sx + math.abs(y[2]) * sy + math.abs(z[2]) * sz,
		math.abs(x[3]) * sx + math.abs(y[3]) * sy + math.abs(z[3]) * sz
end

-- opts = {r = rarity index 1..7, sizeId = "tiny".."colossal", sizeScale = Traits scale,
--         m = mutation index (1 none, 2 gold, 3 rainbow), golden = bool, scale = game scale}
-- Returns nil for an unknown species. Plan parts: {name, group, shape, size, pos, x?, y?,
-- rgb, material, transparency, sphere, shadow}. Units: game studs, ground at y = 0.
function SparkArt.plan(art, speciesId, opts)
	local species = art and art.species[speciesId]
	if not species then return nil end
	local rarityId = art.rarities[math.clamp(math.floor(tonumber(opts.r) or 1), 1, #art.rarities)]
	local rec = species.rarities[rarityId]
	local sizeId = opts.sizeId or "normal"
	local sc = SparkArt.ART_SCALE * (opts.scale or 1) * (opts.sizeScale or 1)
	local gold = opts.golden == true or opts.m == 2
	local rainbow = not gold and opts.m == 3
	local parts = {}
	local bodyNamed = false
	local top, halfW = 0, 0
	for i, p in ipairs(rec.parts) do
		local size = {p.z[1], p.z[2], p.z[3]}
		local base = p.g == "b"
		if base and not bodyNamed and (p.n == "Body" or p.n == "Torso") then
			size[1] *= rule(sizeId, "bodyWidth"); size[3] *= rule(sizeId, "bodyDepth")
		end
		if base and string.find(p.n, "Foot", 1, true) then
			size[1] *= rule(sizeId, "footWide"); size[3] *= rule(sizeId, "footWide")
		end
		if p.tube then
			size[1] *= rule(sizeId, "shortenTubes")
			size[2] *= rule(sizeId, "thick"); size[3] *= rule(sizeId, "thick")
		end
		local rgb = SparkArt.hexToRgb(p.c)
		local material = p.m or "SmoothPlastic"
		if gold then
			rgb = lerp(rgb, GOLD, 0.8)
			if p.s == "Ball" and base then material = "Metal" end
		elseif rainbow then
			rgb = SparkArt.hexToRgb(RAINBOW[((i - 1) % #RAINBOW) + 1])
		end
		local name = p.n
		local isBody = base and not bodyNamed and (name == "Body" or name == "Torso")
		if isBody then name = "Body"; bodyNamed = true end
		local entry = {name = name, group = if base then "base" else "effect", shape = p.s,
			size = {size[1] * sc, size[2] * sc, size[3] * sc}, pos = {p.p[1] * sc, p.p[2] * sc, p.p[3] * sc},
			x = p.x, y = p.y, rgb = rgb, material = if MATERIALS[material] then material else "SmoothPlastic",
			transparency = p.t or 0, sphere = p.s == "Ball", shadow = isBody}
		table.insert(parts, entry)
		if base then
			local ex, ey = SparkArt.halfExtents(entry)
			top = math.max(top, entry.pos[2] + ey)
			halfW = math.max(halfW, math.abs(entry.pos[1]) + ex)
		end
	end
	if not bodyNamed and parts[1] then parts[1].name = "Body"; parts[1].shadow = true end
	local eyeSize = rec.eye.d
	local eyeRule = rule(sizeId, "eye")
	for _, at in ipairs(rec.eyes) do
		table.insert(parts, {name = "Pupil", group = "base", shape = "Ball",
			size = {eyeSize[1] * eyeRule * sc, eyeSize[2] * eyeRule * sc, eyeSize[3] * eyeRule * sc},
			pos = {at[1] * sc, at[2] * sc, at[3] * sc}, rgb = SparkArt.hexToRgb(if rec.secret then SECRET_EYE else rec.eye.c),
			material = if rec.secret then "Neon" else "SmoothPlastic", transparency = 0, sphere = true, shadow = false})
	end
	local fx = {}
	local f = rec.fx
	if f.aura then fx.aura = f.aura * sc end
	if f.halo then fx.halo = {n = f.halo.n, y = f.halo.y * sc, r = f.halo.r * sc, d = f.halo.d * sc} end
	if f.wing then
		fx.wing = {x = f.wing.x * sc, y = f.wing.y * sc, z = f.wing.z * sc, w = f.wing.w * sc, h = f.wing.h * sc, t = f.wing.t}
	end
	if f.orb then fx.orb = {n = f.orb.n, y = f.orb.y * sc, r = f.orb.r * sc, d = f.orb.d * sc} end
	return {species = speciesId, rarity = rarityId, parts = parts, fx = fx, h = top, w = halfW * 2, scale = sc}
end

-- Counts in the spec's budget terms (base includes the two eyes; Root is not a part).
function SparkArt.counts(plan)
	local base, effect = 0, 0
	for _, p in ipairs(plan.parts) do
		if p.group == "base" then base += 1 else effect += 1 end
	end
	return base, effect
end

-------------------------------------------------------------------- Roblox
-- Build the parts of a plan under model, welded to root (root at the model's feet).
function SparkArt.build(plan, model, root)
	for _, spec in ipairs(plan.parts) do
		local p = Instance.new("Part")
		p.Name = spec.name
		p.Color = Color3.fromRGB(spec.rgb[1], spec.rgb[2], spec.rgb[3])
		p.Material = Enum.Material[spec.material]
		p.Transparency = spec.transparency
		p.Anchored = false
		p.Massless = true
		p.CanCollide, p.CanTouch, p.CanQuery = false, false, false
		p.CastShadow = spec.shadow
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		if spec.shape == "Cylinder" then p.Shape = Enum.PartType.Cylinder end
		p.Size = Vector3.new(math.max(0.05, spec.size[1]), math.max(0.05, spec.size[2]), math.max(0.05, spec.size[3]))
		if spec.sphere then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
		end
		local pos = Vector3.new(spec.pos[1], spec.pos[2], spec.pos[3])
		local local_
		if spec.x then
			local right = Vector3.new(spec.x[1], spec.x[2], spec.x[3])
			local up = Vector3.new(spec.y[1], spec.y[2], spec.y[3])
			local_ = CFrame.fromMatrix(pos, right, up, right:Cross(up))
		else
			local_ = CFrame.new(pos)
		end
		p.CFrame = root.CFrame * local_
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = root, p
		weld.Parent = p
		p.Parent = model
	end
	model:SetAttribute("DesignArt", true)
end

return SparkArt
