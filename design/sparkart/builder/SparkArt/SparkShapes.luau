--!nonstrict
-- SparkShapes: builds the two shapes the primitive builder cannot make with one Part:
--   * flat polygon plates (flower, crown, sails, spikes, fins, bolts, stars)  -> triangle fan of thin WedgeParts
--   * bent tubes (lightning ears, antlers, ribbons, flames, tails, legs)      -> chain of tapered cylinders + ball joints
-- Both return a tiny invisible "proxy" Part carrying the record's name, plus a list of child pieces
-- ({ part = Part, cf = CFrame relative to the proxy }). The caller welds each piece to the proxy.
-- They count as ONE spec part (the budget audit looks at spec records, not at these pieces).
-- This is a stand-in until real MeshParts exist; polygon2D and curvePoints stay in the spec for the mesh artist.

local SparkShapes = {}

local function v3(t)
	return Vector3.new(t[1], t[2], t[3])
end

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

-- ---------------------------------------------------------------- triangulation (ear clipping, concave safe)
local function cross2(o, a, b)
	return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1])
end

local function inTri(p, a, b, c)
	local d1, d2, d3 = cross2(a, b, p), cross2(b, c, p), cross2(c, a, p)
	return d1 >= -1e-9 and d2 >= -1e-9 and d3 >= -1e-9
end

function SparkShapes.triangulate(poly)
	local n = #poly
	local area = 0
	for i = 1, n do
		local a, b = poly[i], poly[i % n + 1]
		area = area + (a[1] * b[2] - b[1] * a[2])
	end
	local idx = {}
	for i = 1, n do
		idx[i] = (area >= 0) and i or (n - i + 1) -- make counter-clockwise
	end
	local tris = {}
	local guard = 0
	while #idx > 3 and guard < 500 do
		guard = guard + 1
		local clipped = false
		for i = 1, #idx do
			local ia, ib, ic = idx[(i - 2) % #idx + 1], idx[i], idx[i % #idx + 1]
			local a, b, c = poly[ia], poly[ib], poly[ic]
			if cross2(a, b, c) > 1e-9 then
				local ok = true
				for _, j in ipairs(idx) do
					if j ~= ia and j ~= ib and j ~= ic and inTri(poly[j], a, b, c) then
						ok = false
						break
					end
				end
				if ok then
					table.insert(tris, { ia, ib, ic })
					table.remove(idx, i)
					clipped = true
					break
				end
			end
		end
		if not clipped then
			break
		end
	end
	if #idx == 3 then
		table.insert(tris, { idx[1], idx[2], idx[3] })
	end
	return tris
end

-- ---------------------------------------------------------------- wedge triangle (a, b, c in proxy space)
local function wedgePair(a, b, c, thickness, make)
	local ab, ac, bc = b - a, c - a, c - b
	local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local cr = ac:Cross(ab)
	if cr.Magnitude < 1e-6 then
		return {}
	end
	local right = cr.Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local out = {}
	local h1, l1 = math.abs(ab:Dot(up)), math.abs(ab:Dot(back))
	if h1 > 1e-3 and l1 > 1e-3 then
		table.insert(out, { part = make(Vector3.new(thickness, h1, l1)), cf = CFrame.fromMatrix((a + b) * 0.5, right, up, back) })
	end
	local h2, l2 = math.abs(ac:Dot(up)), math.abs(ac:Dot(back))
	if h2 > 1e-3 and l2 > 1e-3 then
		table.insert(out, { part = make(Vector3.new(thickness, h2, l2)), cf = CFrame.fromMatrix((a + c) * 0.5, -right, up, -back) })
	end
	return out
end

-- ---------------------------------------------------------------- public builders
-- newPiece(className, name) -> Part/WedgePart configured like the builder's parts; colourise(piece) applies colour/material.
function SparkShapes.plate(rec, sc, thick, proxy, newPiece)
	local u, v = v3(rec.axesLocal.u), v3(rec.axesLocal.v)
	local thickness = math.max(rec.size[3] * sc * 1.0, 0.06)
	local poly = rec.polygon2D
	local pts = {}
	for i, p in ipairs(poly) do
		pts[i] = (u * p[1] + v * p[2]) * sc
	end
	local pieces = {}
	for _, t in ipairs(SparkShapes.triangulate(poly)) do
		local made = wedgePair(pts[t[1]], pts[t[2]], pts[t[3]], thickness, function(size)
			local w = newPiece("WedgePart", rec.name)
			w.Size = size
			return w
		end)
		for _, m in ipairs(made) do
			table.insert(pieces, m)
		end
	end
	return pieces
end

function SparkShapes.tube(rec, sc, thick, shorten, proxyPos, newPiece)
	local raw = rec.curvePoints
	local n = #raw
	local pts = {}
	local centre = Vector3.new(0, 0, 0)
	for i, p in ipairs(raw) do
		pts[i] = v3(p)
		centre = centre + pts[i]
	end
	centre = centre * (1 / n)
	for i = 1, n do
		pts[i] = (centre + (pts[i] - centre) * (shorten or 1)) * sc - proxyPos
	end
	local d0, d1 = rec.taperEndDiameters[1] * sc * thick, rec.taperEndDiameters[2] * sc * thick
	local total = 0
	local seg = {}
	for i = 1, n - 1 do
		seg[i] = (pts[i + 1] - pts[i]).Magnitude
		total = total + seg[i]
	end
	local pieces = {}
	local run = 0
	local function diaAt(s)
		return d0 + (d1 - d0) * (total > 0 and s / total or 0)
	end
	for i = 1, n - 1 do
		local a, b = pts[i], pts[i + 1]
		local dir = b - a
		if dir.Magnitude > 1e-3 then
			local da, db = diaAt(run), diaAt(run + seg[i])
			local d = (da + db) / 2
			local cyl = newPiece("Part", rec.name)
			cyl.Shape = Enum.PartType.Cylinder
			cyl.Size = Vector3.new(dir.Magnitude, d, d)
			table.insert(pieces, { part = cyl, cf = CFrame.new((a + b) * 0.5) * basis(dir, perpendicular(dir)) })
		end
		run = run + seg[i]
	end
	for i = 1, n do
		local s = 0
		for k = 1, i - 1 do
			s = s + seg[k]
		end
		local d = diaAt(s)
		local ball = newPiece("Part", rec.name)
		ball.Size = Vector3.new(d, d, d)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = ball
		table.insert(pieces, { part = ball, cf = CFrame.new(pts[i]) })
	end
	return pieces
end

return SparkShapes
