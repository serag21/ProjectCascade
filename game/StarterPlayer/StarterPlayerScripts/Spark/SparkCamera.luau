-- Chase camera (WP-03; reworked 2026-12-18 after the owner's play test: "so
-- zoomed out" and "I can only move it left and right").
-- Tuning.camera: default pitch 35 degrees, distance 26, FOV 68, 5-stud look-ahead,
-- +6 distance while the ribbon is longer than 55 studs.
-- The player TURNS and TILTS the camera (right-drag with the mouse, one-finger
-- drag on empty screen, right stick) anywhere in Tuning.Ranges.camera.pitchDegrees
-- (-25 looks up past the shoulder, 80 is nearly top-down), and ZOOMS with the
-- mouse wheel, pinch, I/O or R3 (presets) within Tuning.Ranges.camera.distance.
-- [ and ] jump to quick angles (top-down, chase, eye level). The last view the
-- player chose is saved in profile settings as fractions of those ranges
-- (camSaved, camZoom, camTilt); players who never touch it follow the default.
-- Position smoothing 0.12 s; never rolls, never shakes. CameraType is Scriptable
-- only while active; Classic restores the Roblox camera with zoom 8..60.
-- Pull-in (2026-12-14, Canyon/Aurora cliffs): Terrain can't fade and the cliff
-- faces don't (Decor fades parts of features flagged Occluder), so when terrain
-- or a cliff face hides the player, the camera slides in front of it along the
-- head-to-camera line: in fast (0.06 s), back out slowly (0.35 s), never closer
-- than PULL_MIN studs. Nothing else (trees, rocks, signs) moves it.
-- Floor (2026-12-18): a low or negative pitch would put the camera under the
-- ground, so it also slides along that line to stay FLOOR_LIFT studs above the
-- ground map, and a negative pitch aims a little above the player so looking
-- up shows the sky.
local SparkCamera = {}

SparkCamera.SMOOTH = 0.12
SparkCamera.CLASSIC_ZOOM = {8, 60}
SparkCamera.LONG_RIBBON = 55
SparkCamera.PULL_MIN = 2.5
SparkCamera.PULL_IN, SparkCamera.PULL_OUT = 0.06, 0.35
SparkCamera.CLIFF_TYPES = {cliff_line = true, plateau = true}
SparkCamera.FLOOR_LIFT = 1.2
SparkCamera.LOOK_UP_RAISE = 6 -- studs the aim point rises per unit of -sin(pitch)
SparkCamera.ZOOM_STEP = 0.85 -- distance factor per wheel notch or I/O press
SparkCamera.MOUSE_YAW, SparkCamera.MOUSE_PITCH = 0.006, 0.005 -- radians per pixel
SparkCamera.TOUCH_YAW, SparkCamera.TOUCH_PITCH = 0.008, 0.006
SparkCamera.STICK_YAW, SparkCamera.STICK_PITCH = 2.4, 1.6 -- radians per second at full tilt
SparkCamera.SAVE_IDLE = 1.5 -- seconds without camera input before the view is saved
SparkCamera.HINT_DELAY = 25 -- seconds after the camera first takes over

-- Pure: camera offset from the focus point for yaw/pitch (radians) and distance.
function SparkCamera.offset(yaw, pitch, distance)
	local flat = math.cos(pitch) * distance
	return math.sin(yaw) * flat, math.sin(pitch) * distance, math.cos(yaw) * flat
end

-- Pure: step through presets. index 1..#presets, delta -1/+1 (clamped).
function SparkCamera.step(index, delta, count)
	return math.clamp(index + delta, 1, count)
end

-- Pure exponential smoothing factor for a time constant.
function SparkCamera.alpha(dt, tau)
	if tau <= 0 then return 1 end
	return 1 - math.exp(-dt / tau)
end

-- Pure: the player's limits from the tuning: pitch min/max (radians) and
-- distance min/max (studs).
function SparkCamera.limits(tuning)
	local ranges = tuning.Ranges and tuning.Ranges.camera or {}
	local pitch = ranges.pitchDegrees or {-25, 80}
	local distance = ranges.distance or {10, 60}
	return math.rad(pitch[1]), math.rad(pitch[2]), distance[1], distance[2]
end

local function finite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Pure: tilt by `delta` radians, clamped to the range (non-finite input ignored).
function SparkCamera.tilt(pitch, delta, minPitch, maxPitch)
	if not finite(delta) then delta = 0 end
	return math.clamp(pitch + delta, minPitch, maxPitch)
end

-- Pure: zoom by wheel notches (+ = in), clamped to the range.
function SparkCamera.zoom(distance, notches, minDistance, maxDistance)
	if not finite(notches) then notches = 0 end
	return math.clamp(distance * SparkCamera.ZOOM_STEP ^ notches, minDistance, maxDistance)
end

-- Pure: pinch zoom from the distance when the pinch began (scale > 1 = fingers apart = in).
function SparkCamera.pinch(startDistance, scale, minDistance, maxDistance)
	if not finite(scale) or scale <= 0 then return math.clamp(startDistance, minDistance, maxDistance) end
	return math.clamp(startDistance / scale, minDistance, maxDistance)
end

-- Pure: the preset after the one nearest `value` (wraps): R3 cycles zoom presets.
function SparkCamera.cycle(presets, value)
	local nearest, best = 1, math.huge
	for index, preset in ipairs(presets) do
		local gap = math.abs(preset - value)
		if gap < best then nearest, best = index, gap end
	end
	return presets[nearest % #presets + 1]
end

-- Pure: value <-> 0..1 fraction of a range (profile settings store fractions).
function SparkCamera.toFraction(value, low, high)
	if high <= low or not finite(value) then return 0 end
	return math.clamp((value - low) / (high - low), 0, 1)
end
function SparkCamera.fromFraction(fraction, low, high)
	if not finite(fraction) then fraction = 0 end
	return low + math.clamp(fraction, 0, 1) * (high - low)
end

-- Pure: the saved view in profile settings -> pitch (radians), distance; nil when
-- the player never chose one (or the data is malformed).
function SparkCamera.savedView(settings, tuning)
	if type(settings) ~= "table" or settings.camSaved ~= true then return nil end
	if not finite(settings.camTilt) or not finite(settings.camZoom) then return nil end
	local minPitch, maxPitch, minDistance, maxDistance = SparkCamera.limits(tuning)
	return SparkCamera.fromFraction(settings.camTilt, minPitch, maxPitch),
		SparkCamera.fromFraction(settings.camZoom, minDistance, maxDistance)
end

-- Pure: the Settings payload that saves a view (fractions rounded to 0.01).
function SparkCamera.viewSettings(pitch, distance, tuning)
	local minPitch, maxPitch, minDistance, maxDistance = SparkCamera.limits(tuning)
	local function round(x) return math.floor(x * 100 + 0.5) / 100 end
	return {camSaved = true, camTilt = round(SparkCamera.toFraction(pitch, minPitch, maxPitch)),
		camZoom = round(SparkCamera.toFraction(distance, minDistance, maxDistance))}
end

-- Pure: fraction (0..1] of the head-to-camera line that keeps the camera at or
-- above floorY: 1 when it already is; 0 when the head itself is below the floor
-- (the caller then keeps PULL_MIN).
function SparkCamera.floorFraction(headY, cameraY, floorY)
	if cameraY >= floorY then return 1 end
	if headY <= floorY then return 0 end
	return (headY - floorY) / (headY - cameraY)
end

-- Does a raycast hit on `inst` hide the player in a way nothing else fixes?
-- Terrain, or a visible part of a cliff or plateau feature that is not flagged
-- Occluder (those fade instead).
function SparkCamera.blocksView(inst)
	if inst == nil then return false end
	if inst:IsA("Terrain") then return true end
	if not inst:IsA("BasePart") or inst.Transparency >= 0.5 then return false end
	local cliff = false
	local node = inst.Parent
	while node ~= nil and node ~= workspace do
		if node:GetAttribute("Occluder") == true then return false end
		if SparkCamera.CLIFF_TYPES[node:GetAttribute("FeatureType")] then cliff = true end
		node = node.Parent
	end
	return cliff
end

-- Pure: fraction (0..1] of the head-to-camera line that is clear. `cast(origin,
-- direction)` returns a hit {Position, Instance} or nil; hits that don't block
-- the view are stepped through (up to 4). Never shorter than minDistance.
function SparkCamera.clearance(head, camera, cast, blocks, minDistance)
	local line = camera - head
	local length = line.Magnitude
	if length < 1e-3 then return 1 end
	local unit = line / length
	local origin, travelled = head, 0
	for _ = 1, 4 do
		local hit = cast(origin, unit * (length - travelled))
		if not hit then return 1 end
		local at = (hit.Position - head):Dot(unit)
		if blocks(hit.Instance) then
			return math.clamp((at - 1) / length, math.min(1, minDistance / length), 1)
		end
		travelled = at + 0.05
		if travelled >= length then return 1 end
		origin = head + unit * travelled
	end
	return 1
end

-- Pure: ease the pull toward `want`: in fast, out slowly.
function SparkCamera.ease(current, want, dt)
	local tau = if want < current then SparkCamera.PULL_IN else SparkCamera.PULL_OUT
	return current + (want - current) * SparkCamera.alpha(dt, tau)
end

-- What the pull-in ray may hit: Terrain and the visible parts of cliff and
-- plateau features (not their invisible colliders, which sit inside the faces,
-- nor features that fade). Arena models are SparkWorld's children; features are
-- theirs.
function SparkCamera.blockers(world, terrain)
	local list = {terrain}
	for _, arena in ipairs(world:GetChildren()) do
		for _, feature in ipairs(arena:GetChildren()) do
			if SparkCamera.CLIFF_TYPES[feature:GetAttribute("FeatureType")] and feature:GetAttribute("Occluder") ~= true then
				for _, item in ipairs(feature:GetDescendants()) do
					if item:IsA("BasePart") and item.Transparency < 0.5 then table.insert(list, item) end
				end
			end
		end
	end
	return list
end

-- ctx: {tuning, reduced(), shouldRun(), onPreset(pitchDegrees), groundAt(x, z, nearY)
-- -> world Y or nil, onViewChanged(settingsPayload), onHint(touch: boolean)}.
function SparkCamera.new(ctx)
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local ContextActionService = game:GetService("ContextActionService")
	local Perf = require(game:GetService("ReplicatedStorage"):WaitForChild("Spark"):WaitForChild("Perf"))
	local player = Players.LocalPlayer
	local tuning = ctx.tuning.camera
	local presets = tuning.pitchPresets
	local zoomPresets = tuning.zoomPresets or {16, tuning.distance, 42}
	local minPitch, maxPitch, minDistance, maxDistance = SparkCamera.limits(ctx.tuning)
	local self = {
		classic = false, active = false,
		presetIndex = table.find(presets, tuning.pitchDegrees) or math.ceil(#presets / 2),
		pitch = math.rad(tuning.pitchDegrees), distance = tuning.distance, fov = tuning.fov,
		yaw = 0, ribbonLength = 0, kickUntil = 0, focus = nil, look = Vector3.zero,
		dirtyAt = nil, hinted = false, activeSince = nil, chosen = false,
	}
	local dragging = false
	local stickYaw, stickPitch = 0, 0
	local pinchStart = nil

	local function touched()
		self.dirtyAt = os.clock()
		self.chosen = true
	end
	function self.setPreset(index)
		self.presetIndex = math.clamp(index, 1, #presets)
		self.pitch = math.clamp(math.rad(presets[self.presetIndex]), minPitch, maxPitch)
		touched()
	end
	-- F9 overrides (Studio only): pitch degrees and distance within the player range.
	function self.retune(values)
		if values.pitch then self.pitch = math.clamp(math.rad(values.pitch), minPitch, maxPitch) end
		if values.distance then self.distance = math.clamp(values.distance, minDistance, maxDistance) end
	end
	-- The saved view from profile settings (once, when the profile first arrives).
	function self.applySaved(settings)
		local pitch, distance = SparkCamera.savedView(settings, ctx.tuning)
		if pitch == nil then return false end
		self.pitch, self.distance, self.chosen = pitch, distance, true
		return true
	end
	-- Settings > Camera view: RESET.
	function self.reset()
		self.pitch = math.rad(tuning.pitchDegrees); self.distance = tuning.distance
		self.presetIndex = table.find(presets, tuning.pitchDegrees) or math.ceil(#presets / 2)
		touched()
	end
	function self.kick()
		if ctx.reduced and ctx.reduced() then return end
		self.kickUntil = os.clock() + 0.08
	end
	function self.setClassic(on)
		self.classic = on == true
		if self.classic then self.release() end
	end

	function self.release()
		local camera = workspace.CurrentCamera
		if camera and camera.CameraType == Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Custom
			camera.FieldOfView = 70
		end
		player.CameraMinZoomDistance = SparkCamera.CLASSIC_ZOOM[1]
		player.CameraMaxZoomDistance = SparkCamera.CLASSIC_ZOOM[2]
		self.active = false
	end

	-- Turn + tilt: RMB drag (mouse locked while held), one-finger drag on empty
	-- screen, right stick. Zoom: wheel, pinch, I/O, R3. [ and ]: quick angles.
	UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseButton2 and not processed then
			dragging = true
			if self.active then UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition end
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			dragging = false
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
			stickYaw, stickPitch = 0, 0
		end
	end)
	UserInputService.InputChanged:Connect(function(input, processed)
		if not self.active then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement and dragging then
			self.yaw -= input.Delta.X * SparkCamera.MOUSE_YAW
			self.pitch = SparkCamera.tilt(self.pitch, input.Delta.Y * SparkCamera.MOUSE_PITCH, minPitch, maxPitch)
			touched()
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			self.distance = SparkCamera.zoom(self.distance, input.Position.Z, minDistance, maxDistance)
			touched()
		elseif input.UserInputType == Enum.UserInputType.Touch and not processed and pinchStart == nil then
			self.yaw -= input.Delta.X * SparkCamera.TOUCH_YAW
			self.pitch = SparkCamera.tilt(self.pitch, input.Delta.Y * SparkCamera.TOUCH_PITCH, minPitch, maxPitch)
			touched()
		elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
			stickYaw = if math.abs(input.Position.X) > 0.15 then input.Position.X else 0
			stickPitch = if math.abs(input.Position.Y) > 0.15 then input.Position.Y else 0
		end
	end)
	UserInputService.TouchPinch:Connect(function(_, scale, _, state, processed)
		if not self.active then pinchStart = nil; return end
		if state == Enum.UserInputState.Begin then
			pinchStart = if processed then nil else self.distance
		elseif pinchStart and state == Enum.UserInputState.Change then
			self.distance = SparkCamera.pinch(pinchStart, scale, minDistance, maxDistance)
			touched()
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			pinchStart = nil
		end
	end)
	ContextActionService:BindAction("SparkCameraPreset", function(_, state, input)
		if state ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() or not self.active then return Enum.ContextActionResult.Pass end
		local delta = if input.KeyCode == Enum.KeyCode.LeftBracket then -1 else 1
		-- Presets are ordered steepest first (70, 35, 10): [ = steeper, ] = flatter.
		self.setPreset(SparkCamera.step(self.presetIndex, delta, #presets))
		if ctx.onPreset then ctx.onPreset(presets[self.presetIndex]) end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.LeftBracket, Enum.KeyCode.RightBracket)
	ContextActionService:BindAction("SparkCameraZoom", function(_, state, input)
		if state ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() or not self.active then return Enum.ContextActionResult.Pass end
		if input.KeyCode == Enum.KeyCode.ButtonR3 then
			self.distance = SparkCamera.cycle(zoomPresets, self.distance)
		else
			self.distance = SparkCamera.zoom(self.distance, if input.KeyCode == Enum.KeyCode.I then 1 else -1, minDistance, maxDistance)
		end
		touched()
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.I, Enum.KeyCode.O, Enum.KeyCode.ButtonR3)

	RunService:BindToRenderStep("SparkCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
		Perf.begin("Camera")
		self.step(dt)
		Perf.finish("Camera")
	end)
	function self.step(dt)
		local camera = workspace.CurrentCamera
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local want = not self.classic and root ~= nil and (ctx.shouldRun == nil or ctx.shouldRun())
		local clock = os.clock()
		-- Save the chosen view once the player has stopped adjusting it.
		if self.dirtyAt and clock - self.dirtyAt >= SparkCamera.SAVE_IDLE then
			self.dirtyAt = nil
			if ctx.onViewChanged then ctx.onViewChanged(SparkCamera.viewSettings(self.pitch, self.distance, ctx.tuning)) end
		end
		if not camera then return end
		if not want then
			if self.active then self.release() end
			return
		end
		if not self.active then
			self.active = true
			self.activeSince = self.activeSince or clock
			camera.CameraType = Enum.CameraType.Scriptable
			-- Start behind the character's facing so the first frame is not a jump.
			local look = root.CFrame.LookVector
			self.yaw = math.atan2(-look.X, -look.Z)
			self.focus = root.Position
		end
		-- One hint per session, only for players who never chose a view.
		if not self.hinted and not self.chosen and self.activeSince and clock - self.activeSince >= SparkCamera.HINT_DELAY then
			self.hinted = true
			if ctx.onHint then ctx.onHint(UserInputService.TouchEnabled and not UserInputService.MouseEnabled) end
		end
		if stickYaw ~= 0 or stickPitch ~= 0 then
			self.yaw -= stickYaw * dt * SparkCamera.STICK_YAW
			self.pitch = SparkCamera.tilt(self.pitch, -stickPitch * dt * SparkCamera.STICK_PITCH, minPitch, maxPitch)
			touched()
		end
		-- Look-ahead along the movement direction, smoothed.
		local move = humanoid and humanoid.MoveDirection or Vector3.zero
		local wantLook = Vector3.new(move.X, 0, move.Z) * tuning.lookAhead
		self.look = self.look:Lerp(wantLook, SparkCamera.alpha(dt, 0.35))
		local target = root.Position + Vector3.new(0, 1.5, 0) + self.look
		self.focus = if self.focus then self.focus:Lerp(target, SparkCamera.alpha(dt, SparkCamera.SMOOTH)) else target
		local distance = self.distance + (if self.ribbonLength > SparkCamera.LONG_RIBBON then tuning.loopZoomOut else 0)
		self.currentDistance = if self.currentDistance then self.currentDistance + (distance - self.currentDistance) * SparkCamera.alpha(dt, 0.25) else distance
		local ox, oy, oz = SparkCamera.offset(self.yaw, self.pitch, self.currentDistance)
		local position = self.focus + Vector3.new(ox, oy, oz)
		-- Pull-in: cast from the head (never inside terrain, unlike the look-ahead
		-- focus) to the wanted position against Terrain and the arena models.
		local head = root.Position + Vector3.new(0, 2, 0)
		local world = workspace:FindFirstChild("SparkWorld")
		local clear = 1
		if world then
			-- The blocker list is rebuilt every 10 s (arenas build after the client starts).
			if self.rayWorld ~= world or clock >= (self.rayRefresh or 0) then
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Include
				params.FilterDescendantsInstances = SparkCamera.blockers(world, workspace.Terrain)
				params.IgnoreWater = true
				self.rayParams, self.rayWorld, self.rayRefresh = params, world, clock + 10
			end
			local params = self.rayParams
			clear = SparkCamera.clearance(head, position, function(origin, direction)
				return workspace:Raycast(origin, direction, params)
			end, SparkCamera.blocksView, SparkCamera.PULL_MIN)
		end
		-- Floor: never under the ground map (a low pitch slides along the ground).
		if ctx.groundAt then
			local floorY = ctx.groundAt(position.X, position.Z, head.Y)
			if floorY then
				local fraction = SparkCamera.floorFraction(head.Y, position.Y, floorY + SparkCamera.FLOOR_LIFT)
				if fraction < 1 then
					local length = (position - head).Magnitude
					clear = math.min(clear, math.max(fraction, math.min(1, SparkCamera.PULL_MIN / math.max(length, 1e-3))))
				end
			end
		end
		self.pull = SparkCamera.ease(self.pull or clear, clear, dt)
		if self.pull < 0.999 then position = head + (position - head) * self.pull end
		local aim = self.focus
		if self.pitch < 0 then aim += Vector3.new(0, -math.sin(self.pitch) * SparkCamera.LOOK_UP_RAISE, 0) end
		camera.CFrame = CFrame.lookAt(position, aim)
		local kick = if os.clock() < self.kickUntil and ctx.tuning.dash.fovKickDegrees then ctx.tuning.dash.fovKickDegrees else 0
		camera.FieldOfView = self.fov + kick
	end
	return self
end

return SparkCamera
