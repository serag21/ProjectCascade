--!nonstrict
-- SparkAnimator: drives the animation beats from creature_spec.json on a model built by SparkBuilder.
-- States: idle (default), flee, dart, pose, caught. All motion is slow and spatial: nothing faster than 3 Hz.
-- The root part is anchored and every other part is welded to it, so animation just rewrites root.CFrame and Weld.C0.

local RunService = game:GetService("RunService")

local SparkAnimator = {}
SparkAnimator.__index = SparkAnimator

-- Vertical travel (studs) and pitch, yaw and roll (degrees) at the crest of
-- each board's named pose. A second harmonic makes rocks and sways return smoothly.
local POSES = {
	["Ta-da bounce"] = {0.72, 10, 10, 0},
	["Crouch, ready"] = {-0.12, -15, 0, 0},
	["Happy sway"] = {0.12, 0, 10, 18},
	["Wings wide"] = {0.32, -5, 0, 10},
	["Shell rock"] = {0.04, 8, 0, 21},
	["Sprint skid"] = {0.22, -21, 32, -7},
	["Spine flare"] = {0.24, 9, 18, 0},
	["Arching breach"] = {1.15, 34, 0, 12},
	["Royal strut"] = {0.15, 4, 16, 10},
	["Ribbon twirl"] = {0.48, 8, 360, 14, true},
	["Spin pose"] = {0.28, 0, 360, 20, true},
	["Rear up"] = {0.57, 32, 0, -5},
}

local function smooth(x)
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end
local function easeOutQuad(x)
	x = math.clamp(x, 0, 1)
	return 1 - (1 - x) * (1 - x)
end

function SparkAnimator.new(info)
	local anim = info.species.animation
	local self = setmetatable({}, SparkAnimator)
	self.info = info
	self.anim = anim
	self.pose = POSES[anim.pose.name] or POSES["Ta-da bounce"]
	self.origin = info.origin
	self.t = math.random() * 10 -- desynchronise a crowd
	self.mode = "idle"
	self.modeT = 0
	self.lean = 0
	self.Finished = Instance.new("BindableEvent")
	self.haloBeads, self.orbs, self.wings = {}, {}, {}
	for name in pairs(info.welds) do
		if string.match(name, "^Halo%d+$") then
			table.insert(self.haloBeads, name)
		elseif string.match(name, "^Orb%d+$") then
			table.insert(self.orbs, name)
		elseif string.match(name, "^Wing[UL]?[LR]$") then
			table.insert(self.wings, name)
		end
	end
	local hc = info.attachments.HaloCentre
	self.haloCentre = hc and hc.CFrame.Position or Vector3.new(0, 4, 0)
	self.bodyCentre = Vector3.new(0, 0, 0)
	self.squash = { y = 1, xz = 1 }
	self.alive = true
	return self
end

function SparkAnimator:Start()
	if self.conn then
		return
	end
	self.conn = RunService.Heartbeat:Connect(function(dt)
		self:_step(dt)
	end)
end

function SparkAnimator:Stop()
	if self.conn then
		self.conn:Disconnect()
		self.conn = nil
	end
end

function SparkAnimator:Play(mode)
	if self.mode == "caught" and mode ~= "caught" then
		self:_applySquash(1, 1)
		self.alive = true
	end
	if mode == "dart" then
		self.dartP = nil
	end
	self.mode = mode
	self.modeT = 0
end

function SparkAnimator:SetOrigin(cf)
	self.origin = cf
end

function SparkAnimator:Step(dt)
	self:_step(dt)
end

function SparkAnimator:_applySquash(y, xz)
	if self.squash.y == y and self.squash.xz == xz then
		return
	end
	self.squash.y, self.squash.xz = y, xz
	local info = self.info
	local rootSize = info.baseSize[info.root.Name]
	info.root.Size = Vector3.new(math.max(rootSize.X * xz, 0.01), math.max(rootSize.Y * y, 0.01), math.max(rootSize.Z * xz, 0.01))
	for name, w in pairs(info.welds) do
		local c0 = info.baseC0[name]
		local p = c0.Position
		w.C0 = CFrame.new(p.X * xz, p.Y * y, p.Z * xz) * (c0 - p)
		local part = info.parts[name]
		local bs = info.baseSize[name]
		part.Size = Vector3.new(math.max(bs.X * xz, 0.01), math.max(bs.Y * y, 0.01), math.max(bs.Z * xz, 0.01))
	end
	-- Pieces of composite shapes (plates, bent tubes) squash with the body too.
	for _, subs in pairs(info.subs or {}) do
		for _, s in ipairs(subs) do
			local sp = s.c0.Position
			s.weld.C0 = CFrame.new(sp.X * xz, sp.Y * y, sp.Z * xz) * (s.c0 - sp)
			s.part.Size = Vector3.new(math.max(s.size.X * xz, 0.01), math.max(s.size.Y * y, 0.01), math.max(s.size.Z * xz, 0.01))
		end
	end
end

function SparkAnimator:_effects(t)
	local info = self.info
	-- Halo: whole ring turns once every 12 s.
	if #self.haloBeads > 0 then
		local th = (t / 12) * math.pi * 2
		local c, s = math.cos(th), math.sin(th)
		for _, name in ipairs(self.haloBeads) do
			local base = info.baseC0[name]
			local rel = base.Position - self.haloCentre
			local p = self.haloCentre + Vector3.new(rel.X * c - rel.Z * s, rel.Y, rel.X * s + rel.Z * c)
			info.welds[name].C0 = CFrame.new(p.X * self.squash.xz, p.Y * self.squash.y, p.Z * self.squash.xz) * (base - base.Position)
		end
	end
	-- Orbs: one slow orbit every 6 s around the body, each at its own phase.
	if #self.orbs > 0 then
		local th = (t / 6) * math.pi * 2
		local c, s = math.cos(th), math.sin(th)
		for _, name in ipairs(self.orbs) do
			local base = info.baseC0[name]
			local centre = Vector3.new(0, base.Position.Y, 0)
			local r = base.Position - centre
			local p = centre + Vector3.new(r.X * c - r.Z * s, r.Y + math.sin(th * 0.5) * 0.1, r.X * s + r.Z * c)
			info.welds[name].C0 = CFrame.new(p.X * self.squash.xz, p.Y * self.squash.y, p.Z * self.squash.xz) * (base - base.Position)
		end
	end
	-- Wings: gentle flap, 0.7 Hz, plus or minus 10 degrees about the shoulder.
	if #self.wings > 0 then
		local flap = math.sin((t / 1.4) * math.pi * 2) * math.rad(10)
		if self.mode == "pose" and self.anim.pose.name == "Wings wide" then
			flap = flap + math.rad(14) * math.sin(math.pi * self.modeT / self.anim.pose.holdSeconds)
		end
		for _, name in ipairs(self.wings) do
			local base = info.baseC0[name]
			local side = string.sub(name, -1)
			local att = info.attachments["Wing" .. side]
			local pivot = att and att.CFrame.Position or base.Position
			local sign = (pivot.X >= 0) and 1 or -1
			local rot = CFrame.new(pivot) * CFrame.Angles(0, 0, sign * flap) * CFrame.new(-pivot)
			local pose = rot * base
			local p = pose.Position
			info.welds[name].C0 = CFrame.new(p.X * self.squash.xz, p.Y * self.squash.y, p.Z * self.squash.xz) * (pose - p)
		end
	end
end

function SparkAnimator:_step(dt)
	if not self.info.root.Parent then
		self:Stop()
		return
	end
	self.t = self.t + dt
	self.modeT = self.modeT + dt
	local a = self.anim
	local bobPeriod = math.max(a.idleBob.periodSeconds, 0.9) -- keep well under 3 Hz
	local bob = a.idleBob.amplitudeStuds * self.info.scale * math.sin((self.t / bobPeriod) * math.pi * 2)
	local hover = self.info.hover
	local up, pitch, yaw, roll = 0, 0, 0, 0
	local mode = self.mode

	if mode == "idle" then
		up = bob
		self.lean = self.lean * (1 - math.min(dt * 5, 1))
		pitch = self.lean
	elseif mode == "flee" then
		local target = -math.rad(a.fleeLean.degrees) -- negative pitch leans the head toward -Z (forward)
		local p = smooth(self.modeT / a.fleeLean.easeSeconds)
		self.lean = target * p
		pitch = self.lean
		up = bob * 0.5
	elseif mode == "dart" then
		local d = a.dart
		local p = easeOutQuad(self.modeT / d.seconds)
		local lastP = self.dartP or 0
		self.origin = self.origin * CFrame.new(0, 0, -d.studs * self.info.scale * (p - lastP))
		self.dartP = p
		pitch = -math.rad(a.fleeLean.degrees) * (1 - p)
		if self.modeT >= d.seconds then
			self.dartP = nil
			self:Play("idle")
		end
	elseif mode == "pose" then
		local hold = a.pose.holdSeconds
		local p = math.clamp(self.modeT / hold, 0, 1)
		local crest = math.sin(math.pi * p)
		local sway = math.sin(math.pi * 2 * p)
		up = self.pose[1] * self.info.scale * crest
		pitch = math.rad(self.pose[2]) * crest
		yaw = math.rad(self.pose[3]) * (self.pose[5] and smooth(p) or sway)
		roll = math.rad(self.pose[4]) * crest
		if self.modeT >= hold then
			self:Play("idle")
		end
	elseif mode == "caught" then
		local c = a.caught
		local p = math.clamp(self.modeT / c.seconds, 0, 1)
		local sq = 1 - (1 - c.squashY) * math.sin(math.pi * math.min(p * 2, 1))
		local st = 1 + (c.stretchXZ - 1) * math.sin(math.pi * math.min(p * 2, 1))
		up = c.hopStuds * self.info.scale * math.sin(math.pi * p)
		local shrink = 1
		if self.modeT > c.seconds then
			shrink = 1 - smooth((self.modeT - c.seconds) / 0.25)
		end
		self:_applySquash(math.max(sq * shrink, 0.01), math.max(st * shrink, 0.01))
		if self.modeT >= c.seconds + 0.25 and self.alive then
			self.alive = false
			self.Finished:Fire()
		end
	end

	self:_effects(self.t)
	local offset = CFrame.new(0, up + hover, 0) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, roll)
	local info = self.info
	local rootPose = offset * info.rootLocal
	-- The aura marks the ground at the creature's origin throughout a pose.
	-- Cancel both bob and body rotation while preserving the dart translation.
	if info.welds.Aura then
		info.welds.Aura.C0 = rootPose:Inverse() * info.locals.Aura
	end
	info.root.CFrame = self.origin * rootPose
end

function SparkAnimator:Destroy()
	self:Stop()
	self.Finished:Destroy()
end

return SparkAnimator
