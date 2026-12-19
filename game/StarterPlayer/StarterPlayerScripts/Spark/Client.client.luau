-- Spark Stampede client (Checkpoint 1 slice, WP-07): wiring only. All rewards,
-- catches and scores originate on the server. Modules:
--   Movement (predicted dash, bounce caps), SparkCamera (raised chase camera),
--   Ribbon (local loop ribbon + claims), CreatureView + CreatureKit (herd from
--   HerdNet v2), LoopFx (cinch, pops, payout tags), Hud (HUD v2 from
--   ui_layout.json), Sfx (22 slice cues), Decor (arena dressing), Menu.
-- Studio only: F8 overlay v2 (with the build ID) and the F9 tuning panel.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")
local player = Players.LocalPlayer
-- The default player list covers the score HUD. Retry while CoreScripts initialize.
task.spawn(function()
	for _ = 1, 10 do
		local ok = pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false) end)
		if ok then return end
		task.wait(.5)
	end
end)
local Shared = ReplicatedStorage:WaitForChild("Spark")
local Design = Shared:WaitForChild("Design")
local Config = require(Shared:WaitForChild("Config"))
local HerdNet = require(Shared:WaitForChild("HerdNet"))
local Loop = require(Shared:WaitForChild("Loop"))
local GroundMap = require(Shared:WaitForChild("GroundMap"))
local DesignTuning = require(Design:WaitForChild("Tuning"))
local DesignArenas = require(Design:WaitForChild("Arenas"))
local DesignModels = require(Design:WaitForChild("Models"))
local DesignCreatures = require(Design:WaitForChild("Creatures"))
local DesignSlice = require(Design:WaitForChild("Slice"))
local DesignUi = require(Design:WaitForChild("UiLayout"))
local Menu = require(script.Parent:WaitForChild("Menu"))
local CreatureView = require(script.Parent:WaitForChild("CreatureView"))
local Personality = require(script.Parent:WaitForChild("Personality"))
local CreatureKit = require(script.Parent:WaitForChild("CreatureKit"))
local Movement = require(script.Parent:WaitForChild("Movement"))
local SparkCamera = require(script.Parent:WaitForChild("SparkCamera"))
local Ribbon = require(script.Parent:WaitForChild("Ribbon"))
local Decor = require(script.Parent:WaitForChild("Decor"))
local Hud = require(script.Parent:WaitForChild("Hud"))
local LoopFx = require(script.Parent:WaitForChild("LoopFx"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))
local Coach = require(script.Parent:WaitForChild("Coach"))
local AudioCatalog = require(Shared:WaitForChild("AudioCatalog"))
local Perf = require(Shared:WaitForChild("Perf"))
local Traits = require(Shared:WaitForChild("Traits"))
local Collection = require(Shared:WaitForChild("Collection"))
local RarityFx = require(script.Parent:WaitForChild("RarityFx"))
local PenView = require(script.Parent:WaitForChild("PenView"))
local TycoonUi = require(script.Parent:WaitForChild("TycoonUi"))
local ShopView = require(script.Parent:WaitForChild("ShopView"))
local ZoneFx = require(script.Parent:WaitForChild("ZoneFx"))
local RiskFx = require(script.Parent:WaitForChild("RiskFx"))
local Shop = require(Shared:WaitForChild("Shop"))
local buildInfoModule = Shared:FindFirstChild("BuildInfo")
local BuildInfo = if buildInfoModule then require(buildInfoModule) else {id = "dev (not installed from a build)"}
local remotes = Shared:WaitForChild("Remotes")
local Action = remotes:WaitForChild("Action")
local State = remotes:WaitForChild("State")
local Feedback = remotes:WaitForChild("Feedback")
local HerdFeed = remotes:WaitForChild("HerdNet")

local playerGui = player:WaitForChild("PlayerGui")
local gui = Instance.new("ScreenGui")
gui.Name = "SparkHUD"; gui.ResetOnSpawn = false; gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.IgnoreGuiInset = false
gui.Parent = playerGui
local fxFolder = workspace:FindFirstChild("SparkFx") or Instance.new("Folder")
fxFolder.Name = "SparkFx"; fxFolder.Parent = workspace
local creaturesFolder = workspace:FindFirstChild("SparkCreatures") or Instance.new("Folder")
creaturesFolder.Name = "SparkCreatures"; creaturesFolder.Parent = workspace
-- Parade followers are creatures, not effects: they stay out of the SparkFx part budget.
local paradeFolder = workspace:FindFirstChild("SparkParade") or Instance.new("Folder")
paradeFolder.Name = "SparkParade"; paradeFolder.Parent = workspace

local latest = nil -- last server state with the cached profile merged in
local cachedProfile = nil
local stateAt = 0
local overrides = {} -- F9 (Studio only, session only)
local chainTier, fever = 1, false -- chain multiplier tier; x4 = FEVER (music finale layer, rainbow ribbon)
local classicCamera = false

local function inRound() return latest ~= nil and (latest.phase == "Playing" or latest.phase == "Warmup") end
local tycoonUi, penView -- hype release; created after the HUD (see "pens and the money HUD")
local zoneFx -- zone events: geysers, starfall, Legends, the First Spark (ZoneFx.new below)
local function reduced() return cachedProfile ~= nil and cachedProfile.settings.reducedMotion == true end
local function setting(key, default)
	local v = cachedProfile and cachedProfile.settings and cachedProfile.settings[key]
	if v == nil then return default end
	return v
end
local function arenaIndex() return (latest and latest.biome) or 1 end
local clientMaps = {}
local function mapFor(index)
	if not clientMaps[index] then
		local biome = Config.Biomes[index]
		local def = biome and DesignArenas[biome.id]
		local legacy = false
		for _, id in ipairs(DesignTuning.features.worldLegacy or {}) do if biome and id == biome.id then legacy = true end end
		clientMaps[index] = if def and not legacy then GroundMap.build(def) else GroundMap.flat(biome and biome.id or "?")
	end
	return clientMaps[index]
end
local function arenaOrigin() return Vector3.new((arenaIndex() - 1) * 300, 0, 0) end
local function speciesColor(id)
	local def = DesignCreatures.byId[id]
	return if def then Color3.fromRGB(def.palette.body[1], def.palette.body[2], def.palette.body[3]) else Color3.new(1, 1, 1)
end
local function creatureScale() return overrides.creatureScale or DesignTuning.creatures.globalScale end

-- Audio -------------------------------------------------------------------------
local sfx = Sfx.new({cues = DesignSlice.cues, catalog = AudioCatalog,
	enabled = function() return setting("sfx", true) ~= false end,
	volume = function() return math.clamp(tonumber(setting("sfxVolume", 0.8)) or 0.8, 0, 1) end})
local music = Instance.new("Sound"); music.Name = "SparkMusic"; music.Looped = true; music.Parent = SoundService
local finaleLayer = Instance.new("Sound"); finaleLayer.Name = "SparkMusicFinale"; finaleLayer.Looped = true; finaleLayer.Parent = SoundService
local function catalogId(key)
	local e = AudioCatalog[key]
	return if e and type(e.id) == "string" and e.id ~= "" then Sfx.assetUri(e.id) else nil
end
-- Music: music_meadow, plus music_meadow_finale faded in from 85 s. Music has no
-- built-in fallback: silent until the owner uploads (audio not judged at Checkpoint 1).
local function updateMusic(now)
	local base, layer = catalogId("music_meadow"), catalogId("music_meadow_finale")
	local volume = if setting("music", true) == false then 0 else math.clamp(tonumber(setting("musicVolume", 0.6)) or 0.6, 0, 1)
	if base and not music.IsPlaying then music.SoundId = base; music:Play() end
	if layer and not finaleLayer.IsPlaying then finaleLayer.SoundId = layer; finaleLayer:Play(); finaleLayer.TimePosition = music.TimePosition end
	music.Volume = 0.28 * volume
	local finale = latest ~= nil and (latest.finale == true or fever)
	local want = if finale then 0.28 * volume else 0
	finaleLayer.Volume += (want - finaleLayer.Volume) * math.min(1, (now or 0) * 1.5) -- ~0.7 s fade
end

-- HUD and menu ------------------------------------------------------------------
local menu
local movement
local SparkCameraRef -- assigned once the camera exists (Settings: Camera Classic)
local hud = Hud.new({layout = DesignUi, gui = gui,
	onMenu = function() if menu then menu.open(if menu.isOpen() then nil else "Album") end end,
	onDash = function() if movement then movement.press() end end})
local function miniature(id, parent)
	local m = CreatureKit.build(id, {Models = DesignModels, Creatures = DesignCreatures, scale = 0.8})
	if not m then
		m = Instance.new("Model")
		local part = Instance.new("Part")
		part.Shape = Enum.PartType.Ball; part.Size = Vector3.new(2, 2, 2); part.Anchored = true
		part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
		local def = Config.Creatures[1]
		for _, d in ipairs(Config.Creatures) do if d.id == id then def = d end end
		part.Color = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
		part.Parent = m
		m.PrimaryPart = part
	end
	m.Parent = parent
	return m
end
menu = Menu.new({gui = gui, data = function() return latest end,
	fire = function(action, payload) Action:FireServer(action, payload) end,
	miniature = miniature,
	controllerActive = function() return string.match(UserInputService:GetLastInputType().Name, "^Gamepad") ~= nil end,
	toast = function(text) hud.toast(text, os.clock()) end,
	boards = function() return nil end,
	photoMode = function() gui.Enabled = false end,
	inviteFriends = function() pcall(function() game:GetService("SocialService"):PromptGameInvite(player) end) end,
	onBadgeChanged = function(on) hud.setBadge(on) end,
	cameraClassic = function() return classicCamera end,
	setCameraClassic = function(on) classicCamera = on; if SparkCameraRef then SparkCameraRef.setClassic(on) end end,
	resetCamera = function() if SparkCameraRef then SparkCameraRef.reset() end end,
	onChanged = function() end,
	zoneLines = function(p)
		local names, legends = {}, {}
		for i, biome in ipairs(Config.Biomes) do names[i] = biome.name end
		for _, def in ipairs(DesignCreatures.legends) do legends[def.biome] = {id = def.id, name = def.name} end
		return zoneFx and zoneFx.lines(p and p.events, names, legends, arenaIndex()) or {}
	end})

-- Camera, dash, ribbon -----------------------------------------------------------
local creatureView
local sparkCamera = SparkCamera.new({tuning = DesignTuning, reduced = reduced,
	shouldRun = function() return latest ~= nil and (latest.phase == "Playing" or latest.phase == "Warmup" or latest.phase == "Results") end,
	onPreset = function(pitch)
		hud.toast(if pitch >= 60 then "Camera: top-down view" elseif pitch <= 15 then "Camera: eye level" else "Camera: chase view", os.clock())
	end,
	-- World Y of the ground map under (x, z) in the current arena (decks near nearY count).
	groundAt = function(x, z, nearY)
		local origin = arenaOrigin()
		return origin.Y + GroundMap.height(mapFor(arenaIndex()), x - origin.X, z - origin.Z, nearY and nearY - origin.Y)
	end,
	onViewChanged = function(view) Action:FireServer("Settings", view) end,
	onHint = function(touch)
		hud.toast(if touch then "Drag to turn and tilt the camera • Pinch to zoom"
			else "Right-drag to turn and tilt the camera • Scroll to zoom", os.clock())
	end})
SparkCameraRef = sparkCamera
local cameraViewApplied = false -- the saved camera view is applied once, from the first profile
movement = Movement.new({player = player, tuning = DesignTuning, GroundMap = GroundMap,
	groundMap = function() return mapFor(arenaIndex()) end,
	arenaDef = function() local biome = Config.Biomes[arenaIndex()]; return biome and DesignArenas[biome.id] end,
	canDash = function() return inRound() and not menu.isOpen() end,
	sound = function(name) if name == "bounce_cap" then sfx.play("bounce_cap") end end,
	onDash = function(started, dash)
		if started then
			Action:FireServer("Dash")
			sparkCamera.kick()
			sfx.play("dash_go", if dash.charges == 0 then 1.19 else 1)
		else
			sfx.play("dash_empty")
		end
	end})
local loopT = Loop.tuning(DesignTuning)
local upgradeSnap = nil -- Herd Halo snap radius from the server (B2-11)
-- Best Loop card (B2-14): the round's largest server-confirmed ring, drawn on the
-- results sheet from the client's own polygon and the caught Sparks' positions.
local lastClosedPoly = nil
local bestCard = nil
local loopFx = LoopFx.new({fxFolder = fxFolder, cinch = DesignModels.cinch_effect, sfx = sfx, reduced = reduced,
	color = Color3.fromRGB(255, 236, 96), popStagger = DesignTuning.ribbon.popStagger, resultTimeout = DesignTuning.ribbon.resultTimeout,
	groundY = function(x, z) return GroundMap.height(mapFor(arenaIndex()), x, z) end,
	origin = arenaOrigin, speciesColor = speciesColor,
	onStampede = function(n) hud.toast(string.format("STAMPEDE! %d in one ring", n), os.clock()) end})
local coach -- first-round coaching (Coach.new below)
zoneFx = ZoneFx.new({gui = gui, fxFolder = fxFolder, creaturesFolder = creaturesFolder, hud = hud, loopFx = loopFx, sfx = sfx,
	player = player, reduced = reduced,
	pop = function(text, color) if tycoonUi then tycoonUi.pop(text, color) else hud.toast(text, os.clock()) end end,
	legendName = function(id) local def = DesignCreatures.byId[id or ""]; return def and def.name end})
-- Risk (2026-12-18): obstacles posed from the shared arena clock; fall / zap / trample feedback.
local riskFx = RiskFx.new({gui = gui, hud = hud, sfx = sfx, loopFx = loopFx, movement = movement, reduced = reduced,
	clock = function() return if creatureView then creatureView.renderClock() + CreatureView.Delay else 0 end,
	arena = function()
		local w = workspace:FindFirstChild("SparkWorld")
		local biome = Config.Biomes[arenaIndex()]
		local def = biome and DesignArenas[biome.id]
		local model = w and biome and w:FindFirstChild(biome.id)
		if not model or not def or not model:GetAttribute("DataDriven") then return nil end
		return model, def, arenaOrigin()
	end})
local previewCount = 0 -- Sparks inside the would-be ring (shown on the HUD hint line)
-- Client prediction: which rendered creatures are inside the closed ring.
local function predict(poly)
	local ids = {}
	if not creatureView then return ids end
	for _, id in ipairs(creatureView.ids()) do
		local x, z, state = creatureView.position(id)
		if x and Loop.contains(poly, x, z, loopT.inflate) and state ~= 4 and state ~= 6 then table.insert(ids, id) end
	end
	return ids
end
-- Catch preview: while the snap preview shows, the Sparks the ring would catch
-- glow (pooled Highlights). Teaches "everything inside the ring is caught".
local highlights = {}
for i = 1, 10 do
	local hl = Instance.new("Highlight")
	hl.Name = "CatchPreview"
	hl.FillColor = Color3.fromRGB(255, 236, 96); hl.FillTransparency = 0.45
	hl.OutlineColor = Color3.fromRGB(255, 255, 255); hl.OutlineTransparency = 0
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Enabled = false
	hl.Parent = fxFolder
	highlights[i] = hl
end
local function showPreview(poly)
	local ids = if poly then predict(poly) else {}
	for i, hl in ipairs(highlights) do
		local model = ids[i] and creatureView.modelOf(ids[i])
		hl.Adornee = model
		hl.Enabled = model ~= nil
	end
	previewCount = #ids
end
local ribbon = Ribbon.new({player = player, Loop = Loop, T = loopT, GroundMap = GroundMap, width = DesignTuning.ribbon.width,
	rate = DesignTuning.ribbon.claimRateLimitPerSecond, fxFolder = fxFolder, camera = sparkCamera,
	groundMap = function() return mapFor(arenaIndex()) end,
	origin = arenaOrigin,
	active = function() return inRound() end,
	viewClock = function() return if creatureView then creatureView.renderClock() else 0 end,
	send = function(payload) Action:FireServer("Loop", payload) end,
	onClose = function(poly) lastClosedPoly = poly; loopFx.close(poly, predict(poly), os.clock()); if coach then coach.loopClosed() end end,
	onSlip = function() end,
	onPreview = function(near) if near then sfx.play("ribbon_near_close") end end,
	onPreviewPolygon = showPreview, reduced = reduced})
-- Pass cosmetic (H2): Mega Lasso = gold, VIP = soft rainbow (server attribute).
ribbon.setStyle(player:GetAttribute("SparkLasso"))
player:GetAttributeChangedSignal("SparkLasso"):Connect(function() ribbon.setStyle(player:GetAttribute("SparkLasso")) end)

-- Herd: client-built creatures from HerdNet v2 ------------------------------------
local perf = {herdBytes = 0, frames = {}, herdWindow = {}}
local paradePose = {} -- reused by Personality.paradePose (no per-frame tables)
local leaderTag, leaderSet = nil, {}
creatureView = CreatureView.new({folder = creaturesFolder, camera = function() return workspace.CurrentCamera end,
	reducedMotion = reduced, localUserId = player.UserId, guiParent = playerGui, fxFolder = fxFolder,
	busy = function() return previewCount > 0 end, -- no idle emotes while a ring preview is up
	build = function(entry)
		return CreatureKit.build(entry.species, {Models = DesignModels, Creatures = DesignCreatures,
			scale = creatureScale(), golden = HerdNet.has(entry.flags, "golden"), traits = Traits.fromByte(entry.traits),
			fx = "full", reduced = reduced()})
	end,
	fxOf = RarityFx.of,
	fxStep = RarityFx.step,
	-- Crownlet court leaders: the server lists their ids on the arena model.
	isLeader = function(id)
		local w = workspace:FindFirstChild("SparkWorld")
		local biome = Config.Biomes[arenaIndex()]
		local model = w and biome and w:FindFirstChild(biome.id)
		local tag = model and model:GetAttribute("CrownletLeaders")
		if type(tag) ~= "string" then return false end
		if tag ~= leaderTag then
			leaderTag, leaderSet = tag, {}
			for item in string.gmatch(tag, "%d+") do leaderSet[tonumber(item)] = true end
		end
		return leaderSet[id] == true
	end,
	release = function(model) model:Destroy() end,
	groundAt = function(x, z) return GroundMap.height(mapFor(arenaIndex()), x, z) end,
	quality = function()
		local ok, level = pcall(function() return UserSettings().GameSettings.SavedQualityLevel.Value end)
		return if ok and type(level) == "number" and level > 0 then level else 10
	end})
local lastHop = {}
local lastFlags = {}
HerdFeed.OnClientEvent:Connect(function(packet)
	if type(packet) == "buffer" then perf.herdBytes += buffer.len(packet) end
	local decoded = HerdNet.unpack(packet)
	if not decoded then return end
	creatureView.ingest({arena = decoded.arena, origin = Vector3.new((decoded.arena - 1) * 300, 0, 0), clock = decoded.clock,
		receivedAt = os.clock(), entries = decoded.entries})
	-- Bunvolt crouch: shrinking ground ring + the hop wind-up voice (gameplay information).
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local originV = Vector3.new((decoded.arena - 1) * 300, 0, 0)
	for _, e in ipairs(decoded.entries) do
		-- Voices: a call when a Spark notices you (startled rising), a peep when it huddles.
		local startled = HerdNet.has(e.flags, "startled")
		local was = lastFlags[e.id]
		if root and e.species then
			local d = (root.Position - (originV + Vector3.new(e.x, root.Position.Y, e.z))).Magnitude
			if startled and was ~= nil and not HerdNet.has(was, "startled") then
				sfx.voice(e.species, d, 0.95 + (e.id % 7) * 0.025)
			elseif e.state == 13 and lastHop[e.id] ~= 13 then
				sfx.voice(e.species, d, 1.25)
			end
		end
		lastFlags[e.id] = e.flags
		if e.state == 3 and lastHop[e.id] ~= 3 then
			local origin = Vector3.new((decoded.arena - 1) * 300, 0, 0)
			local g = GroundMap.height(mapFor(decoded.arena), e.x, e.z)
			loopFx.hopRing(origin + Vector3.new(e.x, g, e.z))
			sfx.play("boop", 0.625) -- pop.wav @ 0.5 (boop cue is pop @ 0.8)
		end
		lastHop[e.id] = e.state
	end
end)

-- Parade: each player's carried Sparks follow them (client-built, bounded 12) ----
local followers = {}
local function speciesOf(entry)
	local item = Traits.decode(entry)
	return item and item.species
end
local function updateParade(other)
	local previous = followers[other]
	if previous then for _, m in ipairs(previous.models) do m:Destroy() end end
	local models = {}
	for _, entry in ipairs(string.split(other:GetAttribute("SparkParade") or "", ",")) do
		local item = Traits.decode(entry)
		if item and #models < 12 then
			-- Real rarity/size/colour (C3), light effects only, no tag.
			local m = CreatureKit.build(item.species, {Models = DesignModels, Creatures = DesignCreatures, scale = 0.62,
				golden = item.golden, traits = item, tag = false, fx = "lite", reduced = reduced()})
			if m then m.Parent = paradeFolder; table.insert(models, m) end
		end
	end
	followers[other] = {models = models}
end
local function watchParade(other)
	other:GetAttributeChangedSignal("SparkParade"):Connect(function() updateParade(other) end)
	updateParade(other)
end
for _, other in ipairs(Players:GetPlayers()) do watchParade(other) end
Players.PlayerAdded:Connect(watchParade)
Players.PlayerRemoving:Connect(function(other)
	local f = followers[other]
	if f then for _, m in ipairs(f.models) do m:Destroy() end end
	followers[other] = nil
end)

-- Buddies (C3): each player's equipped Buddies float beside them (everyone sees
-- them; bounded 4 per player, light effects).
local buddyModels = {}
local function updateBuddies(other)
	local previous = buddyModels[other]
	if previous then for _, m in ipairs(previous) do m:Destroy() end end
	local models = {}
	for _, entry in ipairs(string.split(other:GetAttribute("SparkBuddies") or "", ",")) do
		local item = Traits.decode(entry)
		if item and #models < 4 then
			local m = CreatureKit.build(item.species, {Models = DesignModels, Creatures = DesignCreatures, scale = 0.55,
				golden = item.golden, traits = item, tag = false, fx = "lite", reduced = reduced()})
			if m then m.Name = "Buddy_" .. item.species; m.Parent = paradeFolder; table.insert(models, m) end
		end
	end
	buddyModels[other] = models
end
local function watchBuddies(other)
	other:GetAttributeChangedSignal("SparkBuddies"):Connect(function() updateBuddies(other) end)
	updateBuddies(other)
end
for _, other in ipairs(Players:GetPlayers()) do watchBuddies(other) end
Players.PlayerAdded:Connect(watchBuddies)
Players.PlayerRemoving:Connect(function(other)
	for _, m in ipairs(buddyModels[other] or {}) do m:Destroy() end
	buddyModels[other] = nil
end)
-- Rare Radar (Flutterwink Buddy): an arrow at your feet points to the nearest
-- Rare+ Spark within the range the server set (SparkRadar).
local radar = {part = nil, label = nil, nextScan = 0, target = nil}
local function radarStep(now, root)
	local range = player:GetAttribute("SparkRadar")
	if type(range) ~= "number" or not root then
		if radar.part then radar.part.Parent = nil end
		return
	end
	if now >= radar.nextScan then
		radar.nextScan = now + 0.25
		local best, bestD, bestR = nil, range, 0
		for _, m in ipairs(creaturesFolder:GetChildren()) do
			local r = m:GetAttribute("Rarity")
			if type(r) == "number" and r >= 3 and m.PrimaryPart then
				local d = (m.PrimaryPart.Position - root.Position).Magnitude
				if d < bestD or (r > bestR and d < range) then best, bestD, bestR = m, d, r end
			end
		end
		radar.target = best
	end
	local target = radar.target
	if not target or not target.Parent or not target.PrimaryPart then
		if radar.part then radar.part.Parent = nil end
		return
	end
	if not radar.part then
		local part = Instance.new("Part")
		part.Name = "RareRadar"; part.Anchored = true; part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
		part.Material = Enum.Material.Neon; part.Size = Vector3.new(1.1, 0.2, 1.6); part.CastShadow = false
		local mesh = Instance.new("SpecialMesh"); mesh.MeshType = Enum.MeshType.Wedge; mesh.Parent = part
		local gui = Instance.new("BillboardGui")
		gui.Size = UDim2.fromOffset(120, 28); gui.StudsOffset = Vector3.new(0, 1.2, 0); gui.AlwaysOnTop = true; gui.LightInfluence = 0
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1; label.Size = UDim2.fromScale(1, 1); label.Font = Enum.Font.BuilderSansExtraBold
		label.TextScaled = true; label.TextStrokeTransparency = 0; label.Parent = gui
		gui.Parent = part
		radar.part, radar.label = part, label
	end
	local r = target:GetAttribute("Rarity") or 3
	local rgb = Traits.RARITIES[r].color
	local color = if r == 7 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	local flat = (target.PrimaryPart.Position - root.Position) * Vector3.new(1, 0, 1)
	if flat.Magnitude < 1 then flat = Vector3.new(0, 0, -1) end
	local base = root.Position + flat.Unit * 3.2 - Vector3.new(0, 2.4, 0)
	radar.part.Color = color
	radar.part.CFrame = CFrame.lookAt(base, base - flat.Unit) -- wedge slope points forward
	radar.label.TextColor3 = color
	radar.label.Text = string.format("%s %dm", string.upper(Traits.RARITIES[r].name), math.floor(flat.Magnitude))
	radar.part.Parent = fxFolder
end

-- First-round coaching (WP-08): ghost ring + three hints ---------------------------
coach = Coach.new({hud = hud, loopFx = loopFx, fxFolder = fxFolder, data = function() return latest end,
	origin = arenaOrigin, groundY = function(x, z) return GroundMap.height(mapFor(arenaIndex()), x, z) end})

-- Server state ----------------------------------------------------------------------
local lastBeat = nil
local rumble = nil -- stampede_rumble loop during the telegraph
State.OnClientEvent:Connect(function(data)
	if type(data) ~= "table" then return end
	if type(data.profile) == "table" then cachedProfile = data.profile end
	data.profile = cachedProfile
	if not data.profile then return end
	if not cameraViewApplied and type(data.profile.settings) == "table" then
		cameraViewApplied = true
		sparkCamera.applySaved(data.profile.settings)
	end
	local previous = latest
	latest = data
	stateAt = os.clock()
	if previous ~= nil and previous.phase ~= data.phase and data.phase == "Results" then sfx.play("round_time") end
	if previous ~= nil and previous.phase ~= data.phase and data.phase == "Playing" then bestCard = nil end
	-- Upgrades (B2-11): the server's per-player loop stats retune the dash and ribbon.
	-- F9 overrides (Studio) still win over upgrade values.
	if type(data.stats) == "table" then
		local st = data.stats
		if type(st.dashRecharge) == "number" and overrides.recharge == nil then movement.retune({recharge = st.dashRecharge}) end
		if type(st.snapRadius) == "number" and overrides.snapRadius == nil then
			upgradeSnap = st.snapRadius
			loopT = Loop.tuning(DesignTuning, {lifetime = overrides.lifetime, snapRadius = st.snapRadius})
			ribbon.retune(loopT)
		end
	end
	hud.setScore(data.mastery and data.mastery.score or 0, os.clock())
	if tycoonUi then tycoonUi.state(data) end
	if zoneFx then zoneFx.state(data, os.clock()) end
	-- Chain tier intensity: ribbon colour follows the multiplier; a tier-up chimes
	-- (rising pitch) and calls out; x4 is FEVER (rainbow ribbon, finale music layer).
	local mult = if inRound() and data.mastery then (data.mastery.multiplier or 1) else 1
	ribbon.setTier(mult)
	if mult > chainTier and inRound() then
		sfx.play("chain_up", 1 + 0.12 * (mult - 2))
		hud.callout(if mult >= 4 then "FEVER! x4" else string.format("CHAIN x%d!", mult), os.clock())
	end
	chainTier = mult
	fever = mult >= 4
	if data.phaseName then hud.setPhase(data.phaseName, os.clock()) end
	coach.state(data)
	menu.live(data)
	if menu.isOpen() then menu.render() end
	-- Slice results sheet: score, provisional medal, best loop size, next round countdown.
	if data.phase == "Results" then
		local r = data.lastResult or {}
		hud.results({score = r.score or (data.mastery and data.mastery.score) or 0, medal = r.medal or (data.mastery and data.mastery.medal),
			bestLoop = data.mastery and data.mastery.bestLoop or 0, nextIn = data.nextRoundIn, recap = data.recap, card = bestCard})
	else
		hud.results(nil)
	end
end)

-- Feedback ----------------------------------------------------------------------------
Feedback.OnClientEvent:Connect(function(data)
	if type(data) ~= "table" then return end
	local extra = if type(data.extra) == "table" then data.extra else {}
	local now = os.clock()
	if data.kind == "Loop" then
		ribbon.result(nil)
		loopFx.result(extra, now)
		local caughtList = extra.caught or {}
		if lastClosedPoly and #caughtList > 0 and (bestCard == nil or #caughtList > bestCard.count) then
			local dots = {}
			for _, c in ipairs(caughtList) do
				if type(c) == "table" and c.creatureId then
					local x, z = creatureView.position(c.creatureId)
					local def = DesignCreatures.byId[c.species]
					if x and def then table.insert(dots, {x = x, z = z, rgb = if c.golden then {255, 217, 90} else def.palette.body}) end
				end
			end
			bestCard = {count = #caughtList, poly = lastClosedPoly, dots = dots, techs = extra.techs or {}}
		end
		lastClosedPoly = nil
		for _, c in ipairs(caughtList) do
			if type(c) == "table" and c.creatureId then creatureView.caught(c.creatureId, now) end
		end
		if coach then coach.loopResult(extra) end
	elseif data.kind == "RibbonCut" then
		ribbon.cut()
	elseif data.kind == "Bumped" then
		-- Another player's dash hit you (or a clash): smooth slide + thump.
		if movement then movement.knock(extra.dir, extra.strength) end
		sfx.play("boop")
	elseif data.kind == "Lucky" then
		local rgb = Traits.RARITIES[math.clamp(tonumber(extra.r) or 3, 1, #Traits.RARITIES)].color
		if tycoonUi then tycoonUi.pop(data.text or "LUCKY!", Color3.fromRGB(rgb[1], rgb[2], rgb[3])) end
		sfx.play("tech_stinger")
	elseif data.kind == "Zapped" then
		-- Crowded a Spark: it zapped you (slowed). A crackle at the Spark and a callout.
		movement.daze(tonumber(extra.seconds) or 1)
		hud.callout("ZAP! Slowed", now)
		sfx.play("boop", 1.6)
		if typeof(data.position) == "Vector3" then loopFx.hopRing(data.position) end
	elseif data.kind == "Bank" then
		if typeof(extra.position) == "Vector3" and not extra.automatic then loopFx.bank(extra.position, extra.count or 1) end
		hud.toast(data.text, now)
		local pen = extra.pen
		if type(pen) == "table" and type(pen.best) == "string" then
			local item = Traits.decode(pen.best)
			local def = item and DesignCreatures.byId[item.species]
			if item and def then
				local rarity, extraName = Traits.label(item)
				local message = string.format(
					"+%d to your pen!  Best: %s%s %s  %s/s",
					(pen.placed or 0) + (pen.replaced or 0),
					if extraName ~= "" then extraName .. " " else "",
					rarity,
					def.name,
					Traits.money(pen.bestRate or 0)
				)
				local rgb = Traits.RARITIES[item.r].color
				if tycoonUi then
					if (pen.sold or 0) > 0 then
						message ..= string.format("   Sold %d for %s", pen.sold, Traits.money(pen.soldCash or 0))
					end
					tycoonUi.pop(message, Color3.fromRGB(rgb[1], rgb[2], rgb[3]))
					-- Rare or better: the reveal card (H4).
					local dex = type(extra.dex) == "table" and extra.dex or {}
					local isNew = false
					for _, cell in ipairs(dex.cells or {}) do
						if cell.species == item.species and cell.r == item.r then isNew = true end
					end
					local power = Collection.POWERS[item.species]
					local _, powerText = Collection.power(item.species, item)
					if item.r >= 3 or isNew then
						tycoonUi.reveal({rarity = rarity, tier = item.r, rate = pen.bestRate, new = isNew,
							power = if power then "Buddy power • " .. power.name .. ": " .. powerText else nil,
							detail = (if extraName ~= "" then extraName .. " " else "") .. def.name,
							color = if item.r == 7 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(rgb[1], rgb[2], rgb[3])})
					end
				end
			end
		end
		local dex = type(extra.dex) == "table" and extra.dex or nil
		if dex and tycoonUi then
			for _, name in ipairs(dex.milestones or {}) do
				tycoonUi.pop("SPARKDEX MILESTONE: " .. name .. "!", Color3.fromRGB(255, 214, 72))
				sfx.play("stampede_stinger")
			end
			if (dex.prism or 0) > 0 then tycoonUi.pop("Prism Payout +" .. Traits.money(dex.prism), Color3.fromRGB(150, 255, 230)) end
		end
	elseif data.kind == "RareSpawn" or data.kind == "Announce" then
		-- Legendary+ arrivals and catches (server rate-limited): a coloured line,
		-- a sting, and for an arrival in your arena a light pillar to chase.
		local r = tonumber(extra.r) or 5
		local rgb = Traits.RARITIES[math.clamp(r, 1, #Traits.RARITIES)].color
		local color = if r == 7 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		if tycoonUi then tycoonUi.pop(data.text or "", color) end
		sfx.play(if data.kind == "RareSpawn" then "bloom_open" else "tech_stinger")
		if data.kind == "RareSpawn" and extra.biome == arenaIndex() and type(extra.x) == "number" and type(extra.z) == "number" then
			local origin = Vector3.new((extra.biome - 1) * 300, 0, 0)
			loopFx.pillar(origin + Vector3.new(extra.x, GroundMap.height(mapFor(extra.biome), extra.x, extra.z), extra.z), 6)
		end
	elseif data.kind == "Storm" then
		local mode = type(data.extra) == "table" and data.extra.mode or nil
		if tycoonUi then tycoonUi.pop(data.text or "", if mode == "mega" then Color3.fromRGB(255, 140, 220) else Color3.fromRGB(150, 210, 255)) end
		if mode then sfx.play("stampede_horn") end
	elseif data.kind == "Tycoon" then
		if tycoonUi then tycoonUi.pop(data.text or "", Color3.fromRGB(120, 255, 140)) end
		sfx.play("chain_up")
	elseif data.kind == "BankBurst" then
		-- Another player's bank: a quieter fountain, no sound.
	elseif data.kind == "Round" then
		hud.toast(data.text, now)
		if extra.cycleStart then sfx.play("round_go") end
	elseif data.kind == "Event" then
		if data.text and data.text ~= "" then hud.toast(data.text, now) end
		if extra.event == "bloom_burst" then
			sfx.play(if extra.open then "bloom_open" else "bloom_chime")
			if not extra.open and typeof(extra.position) == "Vector3" then
				loopFx.telegraph(extra.position + Vector3.new(0, 0, 6), extra.radius or 7, extra.seconds or 5, Color3.fromRGB(255, 160, 196))
			end
		elseif extra.event == "daredevil" then
			-- Risk ledge: a Rare+ Spark on a chasm's far rim; a beam marks it.
			if typeof(extra.position) == "Vector3" then loopFx.pillar(extra.position, 8) end
			hud.callout("DAREDEVIL SPARK!", now)
			sfx.play("bloom_chime")
		elseif extra.event == "golden_runaway" then
			if extra.telegraph and typeof(extra.position) == "Vector3" then
				loopFx.pillar(extra.position, (extra.seconds or 3) + 4)
				loopFx.telegraph(extra.position, 8, (extra.seconds or 3) + 1, Color3.fromRGB(255, 217, 90))
				sfx.play("bloom_open")
			elseif extra.spawned then
				sfx.play("stampede_stinger")
				hud.callout("GOLDEN SPARK!", now)
			elseif extra.wrap then
				hud.callout(string.format("GOLDEN %d/%d", extra.wrap, extra.need or 2), now)
			elseif extra.caught then
				sfx.play("stampede_stinger")
			end
		elseif extra.event == "stampede" then
			if extra.telegraph and type(extra.route) == "table" then
				loopFx.route(extra.route, (extra.seconds or 6) + (extra.duration or 14))
				if rumble then rumble.stop() end
				rumble = sfx.loop("stampede_rumble")
				task.delay(extra.seconds or 6, function() if rumble then rumble.stop(); rumble = nil end end)
			end
			if extra.horn then sfx.play("stampede_horn") end
		elseif zoneFx then
			zoneFx.event(extra, now) -- Fizz Geysers, Aurora Starfall, Legends
		end
	elseif data.kind == "Legend" or data.kind == "FirstSpark" or data.kind == "Launch" or data.kind == "Starfall" then
		if zoneFx then zoneFx.feedback(data, extra, now) end
	elseif data.kind == "Fell" or data.kind == "Zap" or data.kind == "Trampled" then
		riskFx.feedback(data, extra, now)
	elseif data.kind == "Hint" then
		hud.hint(data.text, now)
	elseif data.kind == "Results" or data.kind == "Quest" or data.kind == "Assist" or data.kind == "Error" then
		hud.toast(data.text, now)
	end
	if data.kind == "Loop" and (extra.multiplier or 1) > 1 and coach then coach.chain(extra.multiplier) end
end)

-- Input -----------------------------------------------------------------------------
-- Dash on Shift or E (E keeps old muscle memory doing something), B / RT on gamepad.
-- Motion starts in this input frame (Movement.press); the server only budgets it.
ContextActionService:BindAction("SparkDash", function(_, state)
	if state ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() or menu.isOpen() then return Enum.ContextActionResult.Pass end
	movement.press()
	return Enum.ContextActionResult.Sink
end, false, Enum.KeyCode.LeftShift, Enum.KeyCode.E, Enum.KeyCode.ButtonB, Enum.KeyCode.ButtonR2)
ContextActionService:BindAction("SparkMenu", function(_, state)
	if UserInputService:GetFocusedTextBox() then return Enum.ContextActionResult.Pass end
	if state == Enum.UserInputState.Begin then menu.open(if menu.isOpen() then nil else "Album") end
	return Enum.ContextActionResult.Sink
end, false, Enum.KeyCode.M, Enum.KeyCode.Tab, Enum.KeyCode.ButtonStart)
ContextActionService:BindAction("SparkPhoto", function(_, state)
	if state ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() then return Enum.ContextActionResult.Pass end
	gui.Enabled = not gui.Enabled
	return Enum.ContextActionResult.Sink
end, false, Enum.KeyCode.H)

-- Studio-only debug: F8 overlay v2 and F9 tuning panel ------------------------------
local Overlay = require(script.Parent:WaitForChild("Overlay"))
if RunService:IsStudio() then
	Overlay.start({gui = gui, playerGui = playerGui, fxFolder = fxFolder, creaturesFolder = creaturesFolder,
		perf = perf, buildId = BuildInfo, data = function() return latest end, perfLines = Perf.lines,
		arenaModel = function()
			local w = workspace:FindFirstChild("SparkWorld")
			return w and w:FindFirstChild(Config.Biomes[arenaIndex()].id)
		end,
		tuning = DesignTuning,
		apply = function(key, value)
			overrides[key] = value
			if key == "lifetime" or key == "snapRadius" then
				loopT = Loop.tuning(DesignTuning, {lifetime = overrides.lifetime, snapRadius = overrides.snapRadius or upgradeSnap})
				ribbon.retune(loopT)
			elseif key == "dashDistance" then movement.retune({distance = value})
			elseif key == "walkSpeed" then movement.retune({walk = value})
			elseif key == "pitch" then sparkCamera.retune({pitch = value})
			elseif key == "distance" then sparkCamera.retune({distance = value})
			end
			Action:FireServer("Tune", {[key] = value})
		end})
end

-- Hype release: pens and the money HUD ------------------------------------------------
local pensFolder = workspace:FindFirstChild("SparkPens") or Instance.new("Folder")
pensFolder.Name = "SparkPens"; pensFolder.Parent = workspace
penView = PenView.new({plaza = DesignArenas.meadow.penPlaza, origin = Vector3.new(0, 0, 0),
	ground = function(x, z) return GroundMap.height(mapFor(1), x, z) end, folder = pensFolder, decode = Traits.decode,
	reducedMotion = reduced, camera = function() return workspace.CurrentCamera end,
	build = function(item)
		return CreatureKit.build(item.species, {Models = DesignModels, Creatures = DesignCreatures, scale = creatureScale(),
			golden = item.golden, traits = item, tag = item.r >= 4, fx = "lite", reduced = reduced()})
	end})
tycoonUi = TycoonUi.new({gui = gui, money = Traits.money, reducedMotion = reduced,
	fire = function(action, payload) Action:FireServer(action, payload) end,
	sfx = function(name) sfx.play(name) end,
	traits = Traits,
	collection = Collection,
	creatures = DesignCreatures,
	zones = (function()
		local list = {}
		for i, biome in ipairs(Config.Biomes) do
			table.insert(list, {name = biome.name, description = biome.description, mult = Traits.ZONE_MULT[i] or 1})
		end
		return list
	end)(),
	shop = ShopView.builder({Shop = Shop, marketplace = game:GetService("MarketplaceService"), player = player,
		money = Traits.money})})

-- Studio-only test kit for the pre-release test: F6 = cash for the next goal,
-- F7 = cycle storm / mega storm / off, F4 = spawn a Legendary/Mythic/Secret ahead,
-- F3 = this zone's Legend now, F2 = this zone's First Spark now.
-- The server refuses all of them outside Studio.
if RunService:IsStudio() then
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.F6 then Action:FireServer("TestKit", {op = "cash"})
		elseif input.KeyCode == Enum.KeyCode.F7 then Action:FireServer("TestKit", {op = "storm"})
		elseif input.KeyCode == Enum.KeyCode.F4 then Action:FireServer("TestKit", {op = "legend"})
		elseif input.KeyCode == Enum.KeyCode.F3 then Action:FireServer("TestKit", {op = "zoneLegend"})
		elseif input.KeyCode == Enum.KeyCode.F2 then Action:FireServer("TestKit", {op = "firstSpark"}) end
	end)
end

-- Frame loop --------------------------------------------------------------------------
RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	penView.step(dt, now)
	tycoonUi.step()
	table.insert(perf.frames, {at = now, dt = dt})
	while #perf.frames > 0 and now - perf.frames[1].at > 5 do table.remove(perf.frames, 1) end
	Perf.begin("Creatures")
	creatureView.render(now)
	Perf.finish("Creatures")
	Perf.begin("HudParade")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	-- Parade followers trail behind each player in a line.
	for other, f in pairs(followers) do
		local otherRoot = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
		for index, m in ipairs(f.models) do
			if otherRoot then
				local offset = otherRoot.CFrame * CFrame.new((index % 2 - 0.5) * 1.4, -2.6, 3 + index * 1.6)
				local pose = Personality.paradePose(now, index, reduced(), paradePose)
				m:PivotTo(CFrame.new(offset.Position + Vector3.new(0, pose.hop, 0)) * otherRoot.CFrame.Rotation
					* CFrame.Angles(0, pose.yaw, pose.roll))
			else
				m:PivotTo(CFrame.new(0, -1000, 0))
			end
		end
	end
	-- Buddies float at shoulder height, alternating sides, with a slow bob.
	for other, models in pairs(buddyModels) do
		local otherRoot = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
		for index, m in ipairs(models) do
			if otherRoot then
				local side = if index % 2 == 1 then 1 else -1
				local row = math.ceil(index / 2)
				local bob = if reduced() then 0 else math.sin(now * 2 + index * 1.7) * 0.35
				local offset = otherRoot.CFrame * CFrame.new(side * (2.6 + (row - 1) * 1.4), 1.2 + bob, 0.6 + (row - 1) * 1.2)
				m:PivotTo(CFrame.new(offset.Position) * otherRoot.CFrame.Rotation)
			else
				m:PivotTo(CFrame.new(0, -1000, 0))
			end
		end
	end
	radarStep(now, root)
	zoneFx.step(now)
	riskFx.step(now)
	if latest then
		local elapsed = now - stateAt
		local remaining = if latest.phase == "Results" then (latest.nextRoundIn or 0) - elapsed else (latest.remaining or 0) - elapsed
		local m = latest.mastery or {}
		local carry = {}
		for _, entry in ipairs(string.split(player:GetAttribute("SparkParade") or "", ",")) do
			local id = speciesOf(entry)
			if id and id ~= "" then table.insert(carry, id) end
		end
		local d = movement.dash
		Movement.refill(d, now)
		hud.update({remaining = remaining, carry = carry, capacity = latest.capacity or 12,
			chainMult = m.multiplier or 1, chainLeft = math.max(0, (m.chainSeconds or 0) - elapsed), chainSpan = m.chainWindow,
			charges = d.charges, maxCharges = d.maxCharges, nextCharge = Movement.nextChargeIn(d, now), recharge = d.recharge,
			rounds = cachedProfile and cachedProfile.rounds or 0, reduced = reduced(), palette = speciesColor,
			bankTiers = DesignTuning.parade.bankMultiplier}, now)
		-- 3-2-1 before a round, buzzer handled on the phase change.
		local beat = math.ceil(remaining)
		if latest.phase == "Results" and beat ~= lastBeat and beat >= 1 and beat <= 3 then
			sfx.play("round_count"); hud.toast(tostring(beat), now)
		end
		lastBeat = beat
		updateMusic(dt)
		coach.frame(now, root)
		if previewCount > 0 then hud.preview(previewCount, now) end
	end
	Perf.finish("HudParade")
end)

-- Client-only arena dressing, lighting profile and occluder fade (WP-05).
task.spawn(function()
	local worldRoot = workspace:WaitForChild("SparkWorld", 60)
	local arenaModel = worldRoot and worldRoot:WaitForChild("meadow", 60)
	local def = DesignArenas.meadow
	if not arenaModel or not def or not arenaModel:GetAttribute("DataDriven") then return end
	Decor.start({def = def, origin = Vector3.new(0, 0, 0), GroundMap = GroundMap, arenaModel = arenaModel,
		reducedMotion = reduced(),
		getPhase = function() return latest and latest.phaseName end,
		getTarget = function()
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			return root and root.Position + Vector3.new(0, 1.5, 0)
		end})
end)
Action:FireServer("Ready")
-- Ready is idempotent; retries cover a slow server-world build without a dead HUD.
task.spawn(function() for _ = 1, 10 do task.wait(2); if latest and latest.phase ~= "Loading" then return end; Action:FireServer("Ready") end end)
