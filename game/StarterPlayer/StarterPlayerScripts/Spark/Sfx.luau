-- The 22 Checkpoint 1 audio cues (WP-07), resolved from Design.Slice cues and
-- AudioCatalog. An uploaded catalog id always wins; until the owner uploads,
-- each cue uses exactly the fallback slice.json names: a built-in rbxasset
-- path, another catalog entry's fallback, or silence. Audio is NOT judged at
-- Checkpoint 1 (no uploads), so the fallbacks are unverified placeholders.
local Sfx = {}

-- Catalog ids are written by tools/set_audio_ids.py as "rbxassetid://N"; accept a bare N too.
function Sfx.assetUri(id)
	if string.sub(id, 1, 13) == "rbxassetid://" then return id end
	return "rbxassetid://" .. id
end

-- Pure: parse "existing: ui_click.wav @ speed 1.6" / "new: loop_close.wav" -> file, speed.
function Sfx.parseAsset(text)
	if type(text) ~= "string" then return nil, 1 end
	local file = string.match(text, "([%w_]+%.wav)")
	local speed = tonumber(string.match(text, "@ speed ([%d%.]+)")) or 1
	return file, speed
end

-- Pure: parse a fallback string -> {kind = "asset"|"catalog"|"silent", path|key, speed}.
function Sfx.parseFallback(text)
	if type(text) ~= "string" or string.find(text, "none", 1, true) == 1 then return {kind = "silent"} end
	local speed = tonumber(string.match(text, "@ speed ([%d%.]+)")) or 1
	local path = string.match(text, "(rbxasset://[%w_/%.]+)")
	if path then return {kind = "asset", path = path, speed = speed} end
	local key = string.match(text, "catalog fallback of '([%w_]+)'")
	if key then return {kind = "catalog", key = key, speed = speed} end
	return {kind = "silent"}
end

-- Pure: resolve every slice cue against the catalog.
-- -> map id -> {soundId = string?, speed, volume, source = "uploaded"|"fallback"|"silent"}
function Sfx.resolve(sliceCues, catalog)
	local byFile = {}
	for key, entry in pairs(catalog) do
		if type(entry) == "table" and entry.file and not byFile[entry.file] then byFile[entry.file] = key end
	end
	local out = {}
	for _, cue in ipairs(sliceCues.sfx) do
		local file, speed = Sfx.parseAsset(cue.asset)
		local key = file and byFile[file]
		local entry = key and catalog[key]
		local result
		if entry and type(entry.id) == "string" and entry.id ~= "" then
			result = {soundId = Sfx.assetUri(entry.id), speed = speed, volume = entry.volume or 0.3, source = "uploaded", key = key}
		else
			local fb = Sfx.parseFallback(cue.fallback)
			if fb.kind == "asset" then
				result = {soundId = fb.path, speed = fb.speed, volume = (entry and entry.fallbackVolume) or 0.22, source = "fallback", key = key}
			elseif fb.kind == "catalog" then
				local other = catalog[fb.key]
				if other and type(other.id) == "string" and other.id ~= "" then
					result = {soundId = Sfx.assetUri(other.id), speed = fb.speed, volume = other.volume or 0.3, source = "uploaded", key = fb.key}
				elseif other and other.fallback then
					result = {soundId = other.fallback, speed = fb.speed * (other.fallbackSpeed or 1),
						volume = other.fallbackVolume or 0.2, source = "fallback", key = fb.key}
				else
					result = {source = "silent", speed = 1, volume = 0}
				end
			else
				result = {source = "silent", speed = 1, volume = 0}
			end
		end
		out[cue.id] = result
	end
	return out
end

-- Pentatonic pop ladder: PlaybackSpeed = 2^(step/12) for step 0,2,4,7,9,12,14,16.
Sfx.PENTATONIC = {0, 2, 4, 7, 9, 12, 14, 16}
function Sfx.popSpeed(index)
	local step = Sfx.PENTATONIC[((index - 1) % #Sfx.PENTATONIC) + 1]
	return 2 ^ (step / 12)
end

-- Personality chirps (Personality.luau): a global budget of 2 per second across all
-- Sparks, silent beyond 45 studs, through the catalog voice cues (uploaded id, else the
-- built-in fallback), under the sfx on/off and volume settings.
Sfx.CHIRP = {max = 2, window = 1, maxDistance = 45}

-- Pure: a sliding-window rate gate. gate(g, now) is true (and records `now`) only when
-- fewer than g.max starts happened in the last g.window seconds. No allocation per call.
function Sfx.newGate(max, window)
	return {max = max, window = window, times = table.create(max, -math.huge), i = 1}
end
function Sfx.gate(g, now)
	if type(now) ~= "number" or now ~= now then return false end
	if now - g.times[g.i] < g.window then return false end
	g.times[g.i] = now
	g.i = g.i % g.max + 1
	return true
end
-- Pure: chirp loudness factor for a listener distance (1 close, 0 at maxDistance and beyond).
function Sfx.chirpFalloff(distance, maxDistance)
	if type(distance) ~= "number" or distance ~= distance or distance < 0 then return 0 end
	local k = 1 - distance / maxDistance
	if k <= 0 then return 0 end
	return math.min(1, k * 1.4)
end

---------------------------------------------------------------- Roblox side
-- ctx: {cues (Slice.cues), catalog, enabled() -> bool, volume() -> 0..1}
function Sfx.new(ctx)
	local SoundService = game:GetService("SoundService")
	local resolved = Sfx.resolve(ctx.cues, ctx.catalog)
	local self = {resolved = resolved, played = {}}
	local pool = {}
	local folder = Instance.new("Folder")
	folder.Name = "SparkSfx"
	folder.Parent = SoundService
	local function voice()
		for _, s in ipairs(pool) do if not s.IsPlaying then return s end end
		if #pool >= 12 then return pool[1] end
		local s = Instance.new("Sound")
		s.Name = "Cue"
		s.Parent = folder
		table.insert(pool, s)
		return s
	end
	-- play(id, speedMultiplier?)
	function self.play(id, speed)
		self.played[id] = (self.played[id] or 0) + 1
		local r = resolved[id]
		if not r or r.source == "silent" or not r.soundId then return nil end
		if ctx.enabled and not ctx.enabled() then return nil end
		local s = voice()
		s:Stop()
		s.SoundId = r.soundId
		s.PlaybackSpeed = r.speed * (speed or 1)
		s.Volume = r.volume * (if ctx.volume then ctx.volume() else 1)
		s:Play()
		return s
	end
	-- Creature voices (Build 2): catalog voice_<species>, uploaded id or built-in
	-- fallback; volume falls off with distance; at most 5 voices per second.
	local voiceTimes = {}
	function self.voice(speciesId, distance, speed)
		local now = os.clock()
		for i = #voiceTimes, 1, -1 do if now - voiceTimes[i] > 1 then table.remove(voiceTimes, i) end end
		if #voiceTimes >= 5 then return nil end
		local entry = ctx.catalog["voice_" .. tostring(speciesId)]
		if not entry then return nil end
		if ctx.enabled and not ctx.enabled() then return nil end
		local uploaded = type(entry.id) == "string" and entry.id ~= ""
		local soundId = if uploaded then Sfx.assetUri(entry.id) else entry.fallback
		if not soundId then return nil end
		local falloff = math.clamp(1 - (distance or 0) / 70, 0, 1)
		if falloff <= 0.05 then return nil end
		table.insert(voiceTimes, now)
		local s = voice()
		s:Stop()
		s.SoundId = soundId
		s.PlaybackSpeed = (if uploaded then 1 else (entry.fallbackSpeed or 1)) * (speed or 1)
		s.Volume = (if uploaded then entry.volume else (entry.fallbackVolume or 0.15)) * falloff * (if ctx.volume then ctx.volume() else 1)
		s:Play()
		return s
	end
	-- Personality chirp: cue = a catalog voice key (e.g. "voice_pip"), distance from the
	-- camera (studs), speed = pitch multiplier. Shares the 5-per-second creature-voice
	-- budget above and has its own global 2 per second (Sfx.CHIRP).
	local chirpGate = Sfx.newGate(Sfx.CHIRP.max, Sfx.CHIRP.window)
	function self.chirp(cue, distance, speed)
		local falloff = Sfx.chirpFalloff(distance, Sfx.CHIRP.maxDistance)
		if falloff <= 0 then return nil end
		local entry = type(cue) == "string" and ctx.catalog[cue]
		if type(entry) ~= "table" then return nil end
		if ctx.enabled and not ctx.enabled() then return nil end
		local uploaded = type(entry.id) == "string" and entry.id ~= ""
		local soundId = if uploaded then Sfx.assetUri(entry.id) else entry.fallback
		if not soundId then return nil end
		local now = os.clock()
		for i = #voiceTimes, 1, -1 do if now - voiceTimes[i] > 1 then table.remove(voiceTimes, i) end end
		if #voiceTimes >= 5 or not Sfx.gate(chirpGate, now) then return nil end
		table.insert(voiceTimes, now)
		local s = voice()
		s:Stop()
		s.SoundId = soundId
		s.PlaybackSpeed = (if uploaded then 1 else (entry.fallbackSpeed or 1)) * (speed or 1)
		s.Volume = (if uploaded then entry.volume else (entry.fallbackVolume or 0.15)) * falloff * (if ctx.volume then ctx.volume() else 1)
		s:Play()
		return s
	end
	-- The running client's Sfx, so CreatureView and PenView can chirp without extra wiring.
	Sfx.shared = self
	-- Looped cue (stampede rumble) with a stop handle.
	function self.loop(id)
		local r = resolved[id]
		if not r or r.source == "silent" or not r.soundId then return {stop = function() end} end
		local s = Instance.new("Sound")
		s.SoundId = r.soundId; s.Looped = true; s.PlaybackSpeed = r.speed
		s.Volume = r.volume * (if ctx.volume then ctx.volume() else 1)
		s.Parent = folder
		if not ctx.enabled or ctx.enabled() then s:Play() end
		return {stop = function() s:Stop(); s:Destroy() end}
	end
	return self
end

return Sfx
