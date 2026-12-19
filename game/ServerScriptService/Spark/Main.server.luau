-- Spark Stampede authoritative session orchestrator. Activate only after G0.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Shared = ReplicatedStorage:WaitForChild("Spark")
local Config = require(Shared.Config)
local Profile = require(Shared.Profile)
local Rules = require(Shared.Rules)
local Challenge = require(Shared.Challenge)
local Loop = require(Shared.Loop)
local GroundMap = require(Shared.GroundMap)
local ArenaRally = require(Shared.ArenaRally)
local ArenaEvents = require(Shared.ArenaEvents)
local Loadout = require(Shared.Loadout)
local Encounters = require(Shared.Encounters)
local Progression = require(Shared.Progression)
local Cycle = require(Shared.Cycle)
local HerdNet = require(Shared.HerdNet)
local Herd = require(Shared.Herd)
local DesignEvents = require(Shared.Design.Events)
local Cosmetics = require(Shared.Cosmetics)
local Trial = require(Shared.Trial)
local Remix = require(Shared.Remix)
local RoundRecap = require(Shared.RoundRecap)
local Traits = require(Shared.Traits)
local Tycoon = require(Shared.Tycoon)
local Shop = require(Shared.Shop)
local Storm = require(Shared.Storm)
local Collection = require(Shared.Collection)
local ZoneEvents = require(Shared.ZoneEvents)
local Legends = require(Shared.Legends)
local Design = Shared:WaitForChild("Design")
local DesignTuning = require(Design.Tuning)
local Slice = require(Design.Slice)
local DesignCreatures = require(Design.Creatures)
local DesignArenas = require(Design.Arenas)
local LoopService = require(script.Parent.LoopService)
local Habitat = require(script.Parent.Habitat)
local PenService = require(script.Parent.PenService)
local LOOP_T = Loop.tuning(DesignTuning)
local loops = LoopService.new(Loop, LOOP_T, {rate = DesignTuning.ribbon.claimRateLimitPerSecond})
local World = require(script.Parent.World)
local Persistence = require(script.Parent.Persistence)
local Services = require(script.Parent.Services)

-- Players never collide with each other: nobody can body-block the bank or gate.
local PhysicsService = game:GetService("PhysicsService")
local PLAYER_GROUP = "SparkPlayers"
pcall(function()
	if not PhysicsService:IsCollisionGroupRegistered(PLAYER_GROUP) then PhysicsService:RegisterCollisionGroup(PLAYER_GROUP) end
	PhysicsService:CollisionGroupSetCollidable(PLAYER_GROUP,PLAYER_GROUP,false)
end)
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
remotes.Parent = Shared
local function remote(name)
	local value = Instance.new("RemoteEvent")
	value.Name = name; value.Parent = remotes
	return value
end
local Action, State, Feedback = remote("Action"), remote("State"), remote("Feedback")
-- Living herd (D13): compact creature snapshots at 10 Hz; clients interpolate and
-- animate. Unreliable delivery is fine: every packet is a full arena snapshot.
local HerdFeed = Instance.new("UnreliableRemoteEvent")
HerdFeed.Name = "HerdNet"; HerdFeed.Parent = remotes
local world = World.build(Config)
-- Hype release (H1): the Pen Plaza on the Meadow (arena 1).
local pens=nil
do
	local meadow=world.arenas[1]
	if meadow and meadow.dataDriven and meadow.def and meadow.def.penPlaza then
		pens=PenService.new({def=meadow.def,origin=meadow.origin,parent=meadow.model,
			ground=function(x,z) return GroundMap.height(meadow.ground,x,z) end})
		pens:build()
	end
end
if RunService:IsStudio() then
	-- WP-05 evidence: compare GroundMap with real raycasts once, after Terrain settles.
	task.delay(3,function()
		for _,entry in ipairs(world.arenas) do
			if entry.dataDriven then pcall(World.verifyGround,entry,workspace:FindFirstChildOfClass("Terrain")) end
		end
	end)
end
-- Daily Stampede (D16, plan §6.4): a private Trial Grounds arena beyond the shared
-- ones. Its look follows the boot day's biome; the course itself always follows
-- the current UTC day (Trial.plan), so gameplay never goes stale on long servers.
local SHARED_ARENAS = #Config.Biomes
World.buildTrials(world, Config, Trial.plan(Trial.day(os.time())).biome)
local TRIAL_ARENA = world.trialIndex
local creaturesFolder = world.root:FindFirstChild("Creatures") or Instance.new("Folder")
creaturesFolder.Name = "Creatures"; creaturesFolder.Parent = world.root
local staticsFolder = Instance.new("Folder")
staticsFolder.Name = "Statics"; staticsFolder.Parent = world.root
local memory = {}
local store
if RunService:IsStudio() then
	-- Isolated test data: never writes a production profile from Studio.
	store = {
		GetAsync = function(_,key) return memory[key] end,
		UpdateAsync = function(_,key,callback)
			local value = callback(memory[key]); if value ~= nil then memory[key] = value end
			return value
		end,
	}
	print("[Spark] Studio memory persistence; real cross-server durability NOT being tested")
else
	store = DataStoreService:GetDataStore("SparkStampedeProfiles_v1")
end
-- Optional platform services. Studio uses memory doubles: no production writes.
local analytics = Services.analytics(game:GetService("AnalyticsService"), Enum, not RunService:IsStudio())
local orderedProvider = if RunService:IsStudio() then Services.memoryOrderedStore()
	else function(name) return DataStoreService:GetOrderedDataStore(name) end
local biomeIds = {}
for _, biome in ipairs(Config.Biomes) do table.insert(biomeIds, biome.id) end
local leaderboard = Services.leaderboard(orderedProvider, biomeIds, function(now) return Progression.week(now) end)
local persistence = Persistence.new(store, os.time, {
	sessionId = game.JobId..":"..HttpService:GenerateGUID(false), wait = task.wait,
})
local sessions, herd = {}, {}
-- Server heartbeat cost, averaged per second (F8 overlay; Studio only).
local heartbeatCost={sum=0,count=0,max=0,avg=0,peak=0,windowAt=os.clock()}
-- BEGIN PURE LIFECYCLE
-- This exact block is exercised by tests/test_spark_lifecycle.py using the Luau runtime.
local Lifecycle={}
function Lifecycle.new() return {closing=false,loads={},finalizers={}} end
function Lifecycle.beginLoad(work,s)
	if work.closing then return false end
	work.loads[s]=true
	return true
end
function Lifecycle.finishLoad(work,s,hasProfile)
	-- Transfer ownership without a gap in the work tracked by BindToClose.
	local detached=work.closing or s.detached
	if detached and hasProfile then work.finalizers[s]=true end
	work.loads[s]=nil
	return if detached then (if hasProfile then "finalize" else "discard") else "active"
end
function Lifecycle.beginFinalize(work,s)
	if s.finalizing then return false end
	s.finalizing=true; work.finalizers[s]=true
	return true
end
function Lifecycle.finishFinalize(work,s)
	s.finalized=true; work.finalizers[s]=nil
end
function Lifecycle.pending(work)
	local count=0
	for _ in pairs(work.loads) do count+=1 end
	for _ in pairs(work.finalizers) do count+=1 end
	return count
end
function Lifecycle.markDirty(s)
	s.revision=(s.revision or 0)+1; s.dirty=true
	s.saveStatus=if s.saving then "Saving earlier progress" else "Save pending"
end
function Lifecycle.saveResult(s,ok,snapshotRevision,studio)
	if ok then
		s.persistedRevision=math.max(s.persistedRevision or 0,snapshotRevision)
		s.dirty=(s.revision or 0)>s.persistedRevision
		s.saveStatus=if s.dirty then "Save pending" elseif studio then "Studio test save" else "Saved"
	else
		s.saveStatus="Save retry pending"
	end
end
function Lifecycle.leaseValid(deadline, now)
	return type(deadline)=="number" and deadline<math.huge and deadline>now
end
-- END PURE LIFECYCLE
-- BEGIN DASH BUCKET (server charge accounting for the client-predicted dash; WP-03)
local DashBucket={}
function DashBucket.new(charges,recharge) return {charges=charges,max=charges,recharge=recharge,nextAt=nil} end
function DashBucket.refill(b,now)
	while b.charges<b.max and b.nextAt and now>=b.nextAt do
		b.charges+=1; b.nextAt=if b.charges<b.max then b.nextAt+b.recharge else nil
	end
end
-- Small slack (0.15 s) so latency jitter never refuses an honest client's charge.
function DashBucket.take(b,now)
	DashBucket.refill(b,now+0.15)
	if b.charges<=0 then return false end
	b.charges-=1
	if not b.nextAt then b.nextAt=now+b.recharge end
	return true
end
-- END DASH BUCKET
local lifecycle=Lifecycle.new()
local podiums={} -- [biome]={cycle=index,awards={...}} computed at each shared buzzer
local arenaEpoch=os.clock()
local rallies={}
for index in ipairs(Config.Biomes) do rallies[index]=ArenaRally.new(arenaEpoch) end
local random = Random.new(90210)
local nextCreatureId = 0
local species = {}
for _,def in ipairs(Config.Creatures) do species[def.id] = def end

local function xyz(v) return {x=v.X,y=v.Y,z=v.Z} end
-- Stampede Run species: the arena's own bolting ("flee") Spark, so a Remix run in
-- Meadow or Aurora never hands out another arena's species early (canyon: Zip Tail).
local runnerSpecies={}
for index,biome in ipairs(Config.Biomes) do
	for _,def in ipairs(Config.Creatures) do
		if (def.biome==index or def.biome==biome.id) and def.behavior=="flee" and not runnerSpecies[index] then runnerSpecies[index]=def end
	end
end
local function feedback(player,kind,text,def,position,extra)
	if player.Parent~=Players then return end
	Feedback:FireClient(player,{kind=kind,text=text,creature=def and def.id,position=position,extra=extra})
end
local function metric(player,s,name)
	if s.metrics[name] then return end
	s.metrics[name] = os.clock()-s.joined
	-- Deliberately no invented retention analytics or private profile content.
	print(string.format("[SparkMetric] user=%d event=%s elapsed=%.3f",player.UserId,name,s.metrics[name]))
	analytics.funnel(player,name)
end
local function economy(player,s,flow,amount,sku)
	if s.profile then analytics.economy(player,flow,amount,s.profile.coins,sku) end
end
-- Hype release: the pen economy's "Cash" currency (IAP for developer products).
local function cashFlow(player,s,flow,amount,sku,transaction)
	if s.profile then analytics.economy(player,flow,amount,s.profile.tycoon.cash,sku,"Cash",transaction) end
end
-- Trail designs (D4): shape, glow, dashes, twin streams and a bounded sparkle
-- accent, all from Progression.TrailDesigns. No textures, nothing timed-flashing.
local function trailColors(def)
	local stops=def.palette or def.colors
	local keys={}
	for i,c in ipairs(stops) do
		table.insert(keys,ColorSequenceKeypoint.new((i-1)/math.max(1,#stops-1),Color3.fromRGB(c[1],c[2],c[3])))
	end
	return ColorSequence.new(keys)
end
local function buildTrail(root,def)
	local d=Progression.TrailDesigns[def.design or "ribbon"] or Progression.TrailDesigns.ribbon
	local color=trailColors(def)
	local fade
	if (d.segments or 0)>0 then
		-- Dashed: alternate solid/clear bands along the trail (spatial, not a flash).
		local keys,n={},d.segments*2
		for i=0,n do
			local t=i/n
			local base=d.fade[1]+(d.fade[2]-d.fade[1])*t
			table.insert(keys,NumberSequenceKeypoint.new(t,if i%2==0 then base else math.min(1,base+0.55)))
		end
		fade=NumberSequence.new(keys)
	else
		fade=NumberSequence.new(d.fade[1],d.fade[2])
	end
	local function stream(name,offset,width)
		local half=width/2
		local a=Instance.new("Attachment"); a.Name="SparkTrail"..(if name=="SparkTrail" then "A" else "C"); a.Position=Vector3.new(offset,half,0); a.Parent=root
		local b=Instance.new("Attachment"); b.Name="SparkTrail"..(if name=="SparkTrail" then "B" else "D"); b.Position=Vector3.new(offset,-half,0); b.Parent=root
		local trail=Instance.new("Trail"); trail.Name=name; trail.Attachment0=a; trail.Attachment1=b
		trail.Color=color; trail.Transparency=fade; trail.Lifetime=d.life; trail.LightEmission=d.glow
		trail.WidthScale=NumberSequence.new(1,math.max(0,d.taper)); trail.MinLength=0.05
		trail.FaceCamera=true; trail.Parent=root
	end
	if d.twin then
		stream("SparkTrail",-0.7,d.width); stream("SparkTrail2",0.7,d.width)
	else
		stream("SparkTrail",0,d.width)
	end
	local fx=d.particles
	if fx then
		local e=Instance.new("ParticleEmitter"); e.Name="SparkTrailFx"
		e.Color=color; e.LightEmission=d.glow; e.Rate=math.min(14,fx.rate)
		e.Lifetime=NumberRange.new(fx.life*0.7,fx.life); e.Speed=NumberRange.new(fx.speed*0.5,fx.speed)
		e.SpreadAngle=Vector2.new(fx.spread,fx.spread); e.Squash=NumberSequence.new(fx.squash or 0)
		e.Size=NumberSequence.new(fx.size,0); e.Transparency=NumberSequence.new(0.2,1)
		e.Drag=2; e.LockedToPart=false; e.Parent=root
	end
end
-- Earned cosmetics replicate to everyone: a trail behind the root and a title tag.
local function applyStyle(player,s)
	local character=player.Character
	local root=character and character:FindFirstChild("HumanoidRootPart")
	if not root or not s.profile then return end
	for _,name in ipairs({"SparkTrail","SparkTrailA","SparkTrailB","SparkTrail2","SparkTrailC","SparkTrailD","SparkTrailFx","SparkAura"}) do
		local old=root:FindFirstChild(name); if old then old:Destroy() end
	end
	local head=character:FindFirstChild("Head")
	local oldTitle=head and head:FindFirstChild("SparkTitle"); if oldTitle then oldTitle:Destroy() end
	local trailDef=Progression.TrailById[s.profile.style.trail]
	if trailDef and trailDef.id~="none" then buildTrail(root,trailDef) end
	-- Visible social flex (D20): formation and burst replicate as attributes;
	-- the name tag style frames the equipped title (rank title or achievement title).
	local cos=s.profile.cosmetics
	player:SetAttribute("SparkFormation",Cosmetics.resolve("formation",cos.formation).id)
	player:SetAttribute("SparkBurst",Cosmetics.resolve("burst",cos.burst).id)
	local title=Progression.titleText(s.profile)
	if title=="" then title=Cosmetics.titleText(s.profile) end
	local tag=Cosmetics.resolve("tag",cos.tag)
	-- VIP pass (H2): a crown prefix on the name tag, visible to everyone.
	local vipTag=s.passes and s.passes.vip==true
	if vipTag then title="👑 VIP "..(if title~="" then title else player.DisplayName) end
	-- First Spark winner (12_CONTEST): the Sparkbearer aura, seen by everyone, until
	-- the next First Spark in that zone (an hour): a framed tag and a white-gold glow.
	local bearer=s.sparkbearerUntil~=nil and os.time()<s.sparkbearerUntil
	player:SetAttribute("SparkBearer",if bearer then true else nil)
	if bearer then
		title="✦ "..(if title~="" then title else player.DisplayName).." ✦"
		local aura=Instance.new("ParticleEmitter"); aura.Name="SparkAura"
		aura.Color=ColorSequence.new(Color3.fromRGB(255,250,225),Color3.fromRGB(255,214,90)); aura.LightEmission=0.8
		aura.Rate=6; aura.Lifetime=NumberRange.new(0.8,1.2); aura.Speed=NumberRange.new(0.5,1.2)
		aura.SpreadAngle=Vector2.new(180,180); aura.Size=NumberSequence.new(0.35,0); aura.Transparency=NumberSequence.new(0.2,1)
		aura.Drag=1; aura.LockedToPart=false; aura.Parent=root
	end
	if head and (title~="" or tag.id~="default") then
		local function rgb(c,fallback) return if type(c)=="table" then Color3.fromRGB(c[1],c[2],c[3]) else fallback end
		local gui=Instance.new("BillboardGui"); gui.Name="SparkTitle"; gui.Size=UDim2.fromOffset(170,24)
		gui.StudsOffset=Vector3.new(0,2.4,0); gui.MaxDistance=55; gui.LightInfluence=0; gui.Parent=head
		local text=Instance.new("TextLabel"); text.Size=UDim2.fromScale(1,1)
		text.BackgroundTransparency=if tag.frame then (tag.frameTransparency or 0.3) else 1
		text.BackgroundColor3=rgb(tag.frame,Color3.new(0,0,0))
		text.Font=Enum.Font.BuilderSansBold; text.TextSize=14; text.TextColor3=rgb(tag.text,Color3.fromRGB(255,219,90))
		text.TextStrokeColor3=rgb(tag.stroke,Color3.new(0,0,0)); text.TextStrokeTransparency=0.3
		text.Text=if title~="" then title else player.DisplayName; text.Parent=gui
		local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,8); corner.Parent=text
	end
end
-- Every gameplay stat derives from the saved upgrades, perk loadout and heat.
-- Loadout/heat change only between rounds, so a round's Challenge rules are fixed.
-- Weekly Remix (plan §6.9.3): looked up once per Stampede Cycle so one round never
-- mixes two remixes; it never applies to the normalized Daily Stampede.
local currentRemix=Remix.current(os.time())
local remixCycle=-1
-- Checkpoint 1 slice (Design.Slice): upgrades, perks, Heat and the weekly remix are
-- off, so the feel under test is identical for everyone: fixed tuning values.
-- Build 2 (B2-11): upgrades are back on, re-keyed to the loop (dash recharge, snap
-- reach, parade carry) on top of Design.Tuning; perks, Heat and the remix stay off.
-- BEGIN COLLECTION STATE (creature desirability C2): Sparkdex rewards and Buddy
-- powers, cached per session until the pen, Buddies or dex change.
local DEX_IDS={}
for _,def in ipairs(DesignCreatures.species) do table.insert(DEX_IDS,def.id) end
-- Species income catalog (tycoon): design value and home zone (biome).
local TYCOON_CATALOG={}
for _,def in ipairs(DesignCreatures.species) do TYCOON_CATALOG[def.id]={value=def.value,zone=def.biome or 1} end
-- A caught Legend joins every contributor's pen (ZoneEvents.LegendPen).
for id,pen in pairs(ZoneEvents.LegendPen) do TYCOON_CATALOG[id]={value=pen.value,zone=pen.zone} end
local Desire={}
function Desire.refresh(s)
	local t=s.profile.tycoon
	t.dex=Collection.sanitize(t.dex,DEX_IDS)
	s.dexRewards=Collection.rewards(t.dex,DEX_IDS)
	s.buddySlots=math.min(Tycoon.MAX_BUDDIES,s.dexRewards.buddySlots)
	t.buddies=Collection.validBuddies(t.buddies,t.pen,s.buddySlots)
	local items={}
	for _,entry in ipairs(t.buddies) do local item=Traits.decode(entry); if item then table.insert(items,item) end end
	s.buddyItems=items; s.buddyPowers=Collection.powers(items); s.collectionDirty=false
	-- Sparkdex milestone trails (D4): granted for good once the goal is done.
	for _,trail in ipairs(Progression.Trails) do
		if trail.milestone and s.dexRewards.done[trail.milestone] and not s.profile.style.owned[trail.id] then
			s.profile.style.owned[trail.id]=true; Lifecycle.markDirty(s)
		end
	end
	-- Client payload (Sparkdex panel, Buddy list), rebuilt only when dirty.
	local milestones={}
	for _,m in ipairs(Collection.MILESTONES) do
		local have,goal=m.need(t.dex,DEX_IDS)
		table.insert(milestones,{id=m.id,name=m.name,text=m.text,have=math.min(have,goal),goal=goal,done=have>=goal,
			income=m.income,buddySlot=m.buddySlot,title=m.title})
	end
	local buddies={}
	for i,item in ipairs(items) do
		local p=Collection.POWERS[item.species]
		local _,text=Collection.power(item.species,item)
		table.insert(buddies,{entry=t.buddies[i],name=p and p.name or "",text=text})
	end
	-- Pen summary for Buddy picking: one row per distinct Spark, best first.
	local counts,order={},{}
	for _,entry in ipairs(t.pen) do
		if not counts[entry] then counts[entry]=0; table.insert(order,entry) end
		counts[entry]+=1
	end
	local rows={}
	for _,entry in ipairs(order) do
		local item=Traits.decode(entry)
		local cat=item and TYCOON_CATALOG[item.species]
		if cat then table.insert(rows,{entry=entry,count=counts[entry],rate=Traits.income(cat.value,item,cat.zone)}) end
	end
	table.sort(rows,function(a,b) if a.rate~=b.rate then return a.rate>b.rate end return a.entry<b.entry end)
	for i=#rows,41,-1 do rows[i]=nil end
	s.dexVersion=(s.dexVersion or 0)+1
	s.dexPayload={pen=rows,dex=table.clone(t.dex),cells=Collection.cells(t.dex,DEX_IDS),total=#DEX_IDS*#Traits.RARITIES,
		income=s.dexRewards.income,slots=s.buddySlots,buddies=buddies,milestones=milestones}
end
function Desire.powers(s)
	if s.collectionDirty~=false or not s.buddyPowers then Desire.refresh(s) end
	return s.buddyPowers
end
function Desire.rewards(s) Desire.powers(s); return s.dexRewards end
-- Pen/Buddy/dex changed: recompute powers, stats and income on next read.
function Desire.dirty(s) s.collectionDirty=true; s.incomeDirty=true; if s.mode~="trial" then s.stats=nil end end
local SLICE_FIXED=not Slice.on("heat_and_perks")
local UPGRADES_ON=Slice.on("upgrades")
local function upgradeLevel(s,id)
	if not UPGRADES_ON then return 0 end
	local v=tonumber(s.profile and s.profile.upgrades and s.profile.upgrades[id]) or 0
	return math.clamp(math.floor(v),0,#Config.Upgrades[id].costs)
end
local function loopStats(s,st)
	local U=Config.Upgrades
	-- Hype release (H2): owned passes add fixed, stated bonuses (Shop.EFFECTS).
	local pass=Shop.effects(s.passes)
	-- Buddy powers (Collection.POWERS) add small, stated bonuses on top.
	local buddy=if s.profile and s.profile.tycoon then Desire.powers(s) else {}
	st.capacity=DesignTuning.parade.capacity+upgradeLevel(s,"basket")*U.basket.carryPerLevel+pass.capacity+(buddy.carry or 0)
	st.dashRecharge=math.max(0.6,DesignTuning.dash.rechargeSeconds-upgradeLevel(s,"boots")*U.boots.rechargePerLevel-pass.recharge-(buddy.recharge or 0))
	st.snapRadius=DesignTuning.ribbon.snapRadius+upgradeLevel(s,"magnet")*U.magnet.snapPerLevel+pass.snap+(buddy.snap or 0)
	st.medals=DesignTuning.scoring.medalsProvisional
	return st
end
local function statsFor(s)
	if SLICE_FIXED then return loopStats(s,Loadout.stats({},{},0)) end
	return loopStats(s,Remix.apply(Loadout.stats(s.profile.upgrades,s.profile.loadout,s.profile.heat),currentRemix))
end
local function stats(s)
	if not s.stats then s.stats=statsFor(s) end
	return s.stats
end
local function capacity(s) return stats(s).capacity end
local function speed(s)
	if s.walkOverride then return s.walkOverride end
	local buddy=if s.profile and s.profile.tycoon then Desire.powers(s) else {}
	local walk=DesignTuning.movement.walkSpeed+Shop.effects(s.passes).walk+(buddy.walk or 0)
	-- Static zap (D1): every WalkSpeed refresh keeps the slow until it ends.
	if os.clock()<(s.slowUntil or 0) then walk*=0.55 end
	return walk
end
local function dashCooldown(s) return stats(s).dashCooldown end
-- Parade followers show each carried Spark's real rarity/size/mutation.
local function parade(player,s)
	local list=if s.carryTraits and #s.carryTraits==#s.carry then s.carryTraits else s.carry
	player:SetAttribute("SparkParade",table.concat(list,","))
end
local function arenaClock() return os.clock()-arenaEpoch end
local function arenaEvent(biome) return ArenaEvents.herd(arenaClock(),biome) end
local function creatureBase(entry)
	local id=if string.sub(entry,1,1)=="*" then string.sub(entry,2) else entry
	local def=species[id]
	return 10+(if def then def.value else 0)*2
end
local function rootOf(player)
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart"), char and char:FindFirstChildOfClass("Humanoid")
end
-- Replicate equipped Buddies (followers everyone sees) and the owner's Rare
-- Radar range; refresh walk speed (Turbo Paws).
local function applyBuddies(player,s)
	if not s.profile then return end
	local buddy=Desire.powers(s)
	player:SetAttribute("SparkBuddies",table.concat(s.profile.tycoon.buddies,","))
	player:SetAttribute("SparkRadar",if (buddy.radar or 0)>0 then math.floor(buddy.radar) else nil)
	if s.mode~="trial" then
		local _,humanoid=rootOf(player); if humanoid then humanoid.WalkSpeed=speed(s) end
	end
end
local function clearStarters(userId)
	for id,c in pairs(herd) do
		if c.starterOwner==userId then c.gone=true; c.claimed=true; herd[id]=nil end
	end
	for owner,s in pairs(sessions) do if owner.UserId==userId then s.starterRemaining=0 end end
end
local function clearTrial(userId)
	for id,c in pairs(herd) do
		if c.trialOwner==userId then c.claimed=true; c.gone=true; herd[id]=nil end
	end
end
local issueStarters,spawnCreature,stepHerd,broadcastHerd,stepEvents,tryBump
local bloomSets={} -- [biome] = set of Bloom Burst creature ids this cycle (FULL BLOOM +40)
local clearPersonal,onRoundRecorded
local settleTrial,startTrial,leaveTrial
-- The trial arena has one constant rhythm: no shared phase shifts, no intermission.
local TRIAL_EVENT={name="DAILY STAMPEDE",speedScale=1,turnScale=1,remaining=0,phase=0}
local TRIAL_REJECTION_LIMIT=6 -- movement corrections above this keep a run off the public board
local trialPlans={day=-1}
local function trialPlanFor(day)
	if trialPlans.day~=day then trialPlans={day=day,plan=Trial.plan(day)} end
	return trialPlans.plan
end
local dailyDirty=false
-- Synchronized cycles (Cycle.luau): "Playing" is a scored round ending at the
-- shared buzzer; "Warmup" is free catching until the next cycle starts.
local function roundPlaying(s,now)
	return (s.phase=="Playing" or s.phase=="Warmup") and s.endsAt~=nil and now<s.endsAt
end
local function scoredRound(s,now)
	return s.phase=="Playing" and s.endsAt~=nil and now<s.endsAt
end
-- Staged threats (D18): sweeps from a player's 2nd round, statics from the 3rd.
local function sweepsAllowed(s) return (s.roundsAtStart or 0)>=1 end
local function staticsAllowed(s) return (s.roundsAtStart or 0)>=2 end
local function hazardFor(s,now)
	-- Sweeps are cut (events.json "cut"); the slice never shows them.
	if not Slice.on("sweeps") then return {visible=false,active=false} end
	return if s.mode~="trial" and scoredRound(s,now) and sweepsAllowed(s) and s.hazardStarted and s.challenge
		then ArenaEvents.hazard(now-s.hazardStarted,s.challenge.difficulty,s.biome,stats(s).sweepWarning) else {visible=false,active=false}
end
local function trialElapsed(s,now) return math.clamp(now-(s.started or now),0,Trial.RunSeconds) end
local NO_ENCOUNTER={visible=false,active=false}
-- Meadow/Aurora trial: the shared gate path, shifted so it opens 25 s into the run.
local function trialGate(s,now)
	local tr=s.trial
	if s.mode~="trial" or not tr or tr.plan.encounter~="gate" or not scoredRound(s,now) then return NO_ENCOUNTER end
	local gate=Encounters.gate(trialElapsed(s,now)+30,1)
	if gate.visible then gate.position=world.arenas[TRIAL_ARENA].origin+Vector3.new(gate.x,0.3,gate.z) end
	return gate
end
-- Canyon trial: exactly one telegraphed Stampede Run at plan.runAt.
local function trialRun(s,now)
	local tr=s.trial
	if s.mode~="trial" or not tr or tr.plan.encounter~="stampede" or not scoredRound(s,now) then return NO_ENCOUNTER end
	local sch=Trial.schedule(trialElapsed(s,now),tr.plan)
	if not sch.runWarning and not sch.runActive then return NO_ENCOUNTER end
	local lane=Encounters.Runs[1]
	local origin=world.arenas[TRIAL_ARENA].origin
	return {visible=true,active=sch.runActive,warning=sch.runWarning,run=1,
		from={x=lane.from.x,z=lane.from.z},to={x=lane.to.x,z=lane.to.z},
		fromPosition=origin+Vector3.new(lane.from.x,0.3,lane.from.z),toPosition=origin+Vector3.new(lane.to.x,0.3,lane.to.z),
		progress=sch.runProgress,seconds=if sch.runActive then tr.plan.runAt+Trial.RunLength-sch.elapsed else tr.plan.runAt-sch.elapsed,
		name="STAMPEDE RUN",cue="DASH THROUGH THE LANE"}
end
local function trialDescribe(s,now)
	local tr=s.trial
	if not tr then return {phase="DAILY STAMPEDE",next=nil,nextIn=0} end
	local e=trialElapsed(s,now)
	local stampede=tr.plan.encounter=="stampede"
	local starfall=tr.plan.encounter=="starfall"
	local name=if stampede then "STAMPEDE RUN" elseif starfall then "AURORA STARFALL" else "SPARK GATE"
	local from=if stampede then tr.plan.runAt-Trial.RunWarning elseif starfall then 23 else 22
	local to=if stampede then tr.plan.runAt+Trial.RunLength elseif starfall then 53 else 55
	if e<from then return {phase="DAILY STAMPEDE",next=name,nextIn=from-e} end
	if e<to then return {phase=name,next="GOLDEN SPARK",nextIn=math.max(0,tr.plan.goldenAt-e)} end
	if e<tr.plan.goldenAt then return {phase="DAILY STAMPEDE",next="GOLDEN SPARK",nextIn=tr.plan.goldenAt-e} end
	return {phase="GOLDEN FINALE",next=nil,nextIn=0}
end
-- AURORA STARFALL (shared arena 3, and the Daily Stampede on aurora days). The
-- schedule is pure (Encounters.starfall); the server picks each landing spot from
-- live Spark clusters at telegraph time and dazes Sparks inside at impact.
local starfalls={} -- [arena]={key,x,z,impactAt,resolved} (shared arenas)
-- The First Spark (ZoneEvents): [arena] = {route, startedMark, beamMark, glintMark,
-- day, course, creature}. Outlives round cycles (the course may span a buzzer).
local Zone={} -- zone-event state and helpers: one local (Main sits at Luau's 200-local limit)
Zone.firstSparks={}
Zone.forceLegend={} -- [biome]=true: Studio TestKit F3
Zone.forceFirstSpark={} -- [biome]=true: Studio TestKit F2
local eventState={} -- [biome] = per-cycle event flags (stepEvents)
Zone.FS=ZoneEvents.FirstSpark
function Zone.groundAt(arena,x,z,y)
	return arena.origin+Vector3.new(x,GroundMap.height(arena.ground,x,z,y),z)
end
-- The live course in world space for clients (they fly the orb locally with
-- ZoneEvents.coursePosition and resync on every phase change).
function Zone.fsSnapshot(biome,fs,now)
	local course=fs and fs.course
	if not course then return nil end
	local arena=world.arenas[biome]
	local points={}
	for i,p in ipairs(course.points) do points[i]=Zone.groundAt(arena,p[1],p[2],(p[3] or 0)+0.5) end
	return {phase=course.phase,glint=course.glint,age=math.max(0,now-course.phaseAt),points=points,rings=#course.rings,
		need=Zone.FS.rings,rest=Zone.FS.rest,streak=Zone.FS.streak,key=fs.serial}
end
local function starfallCandidates(arenaIndex,ownerId)
	local origin=world.arenas[arenaIndex].origin
	local list={}
	for _,c in pairs(herd) do
		if c.biome==arenaIndex and not c.claimed and not c.starterOwner and not c.runner and c.trialOwner==ownerId and #list<64 then
			table.insert(list,{x=c.position.X-origin.X,z=c.position.Z-origin.Z})
		end
	end
	return list
end
-- Returns the descriptor for State (telegraph) and resolves due impacts.
local function stepStarfall(state,fall,arenaIndex,ownerId,draw,now,notify)
	if fall.warning then
		local key=tostring(fall.cycle)..":"..tostring(fall.impact)
		if not state.current or state.current.key~=key then
			local spot=Encounters.starfallSpot(starfallCandidates(arenaIndex,ownerId),draw:NextNumber(),draw:NextNumber(),
				if ownerId then 1 else arenaIndex)
			state.current={key=key,x=spot.x,z=spot.z,impactAt=now+fall.seconds,resolved=false}
		end
	end
	local cur=state.current
	if cur and not cur.resolved and now>=cur.impactAt then
		cur.resolved=true
		local origin=world.arenas[arenaIndex].origin
		local center=origin+Vector3.new(cur.x,0,cur.z)
		local dazed=0
		for _,c in pairs(herd) do
			if c.biome==arenaIndex and not c.claimed and not c.starterOwner and not c.runner and c.trialOwner==ownerId
				and Vector3.new(c.position.X-center.X,0,c.position.Z-center.Z).Magnitude<=Encounters.StarfallRadius then
				-- Herd clock (Herd.step compares herdNow): an os.clock deadline here kept
				-- dazed Sparks frozen for the rest of a Daily Stampede run (fixed 2026-12-14).
				c.dazedUntil=arenaClock()+Encounters.DazeSeconds; dazed+=1
			end
		end
		notify(center+Vector3.new(0,1,0),dazed)
	end
end
local function starfallDescriptor(state,now,arenaIndex)
	local cur=state and state.current
	if not cur or cur.resolved or now>=cur.impactAt then return {visible=false} end
	return {visible=true,warning=true,position=world.arenas[arenaIndex].origin+Vector3.new(cur.x,0.2,cur.z),
		radius=Encounters.StarfallRadius,seconds=math.max(0,cur.impactAt-now)}
end
local function trialAvailable(s)
	if not s.ready or not s.profile then return false,"Loading your collection" end
	if s.profile.rounds<2 then return false,string.format("Finish %d more round%s to unlock",2-s.profile.rounds,if s.profile.rounds==1 then "" else "s") end
	return true,nil
end
local function trialInfo(s,includeBoard)
	local day=Trial.day(os.time())
	local plan=trialPlanFor(day)
	local t=s.profile.trial
	local runsToday=if t.runsDay==day then t.runsToday else 0
	local available,reason=trialAvailable(s)
	local board=nil
	if includeBoard then
		board={}
		if leaderboard.daily.day==day then
			for index,row in ipairs(leaderboard.daily.rows) do board[index]={rank=row.rank,name=row.name,score=row.score,userId=row.userId} end
		end
	end
	return {available=available,reason=reason,day=day,biome=plan.biome,biomeId=plan.biomeId,encounter=plan.encounter,
		best=if t.day==day then t.best else 0,runsToday=runsToday,xpRunsLeft=math.max(0,Trial.XpRunsPerDay-runsToday),
		rewardedToday=t.rewardedDay==day,medals=Trial.Medals,board=board,active=s.mode=="trial" and s.phase=="Playing",
		seconds=Trial.RunSeconds,firstGlow=Trial.FirstRunGlow,firstXp=Trial.FirstRunXp}
end
local function objective(s)
	if not s.ready then return "Connecting your collection…" end
	local now=os.clock()
	if s.phase=="Results" and s.mode=="trial" then
		return "DAILY STAMPEDE done • RETRY to beat your best • LEAVE to rejoin the stampede"
	end
	if s.phase=="Results" then
		return string.format("Next stampede in %ds • check Goals and Upgrades • %s",math.max(0,math.ceil((s.resultsUntil or now)-now)),s.saveStatus)
	end
	if s.phase=="SitOut" then return "Taking a break • press PLAY to join the stampede" end
	if #s.carry > 0 then return "Bring your parade to the glowing BANK gate" end
	if (s.starterRemaining or 0)>0 then return "CATCH your first Sparks • then chase into the arena" end
	if s.mode=="trial" then return "DAILY STAMPEDE • same course for everyone today • chain, dash, bank!" end
	if s.phase=="Warmup" then
		return string.format("WARM-UP • catch freely • the stampede starts in %ds",math.max(0,math.ceil((s.endsAt or now)-now)))
	end
	if s.endsAt and s.endsAt-now<=15 and s.challenge and s.challenge.pendingBonus>0 then
		return "BUZZER SOON! Bank now to keep your style bonus"
	end
	return "Dash THROUGH Sparks • Chain catches • Bank big hauls"
end
-- Rarely-changing blocks travel only when they change (or every 10 s to self-heal).
local function changed(s,key,fingerprint,now)
	s.sentKeys=s.sentKeys or {}
	local entry=s.sentKeys[key]
	if entry and entry.print==fingerprint and now-entry.at<10 then return false end
	s.sentKeys[key]={print=fingerprint,at=now}
	return true
end
-- State budget (plan §6.14: <= 2 KB per tick). While a round runs, the client needs
-- only the live mastery fields every tick. The round counters change only on catches
-- and nothing reads them mid-round, so they travel when they change (or every 10 s);
-- the full snapshot (splits, counters) goes at results.
local LIVE_MASTERY={"score","pending","chain","multiplier","chainSeconds","chainWindow","medal"}
local COUNTER_MASTERY={"precision","dashCatches","bestLoop","loops","links",
	"multiCatches","herded","assists","pops","golden","bestChain","bestHaul","buzzerLost"}
local function leanMastery(s,m,now)
	local out={}
	for _,key in ipairs(LIVE_MASTERY) do out[key]=m[key] end
	local counters={}
	for index,key in ipairs(COUNTER_MASTERY) do counters[index]=tostring(m[key]) end
	if changed(s,"masteryCounters",table.concat(counters,"|"),now) then
		for _,key in ipairs(COUNTER_MASTERY) do out[key]=m[key] end
	end
	local goal=m.challenge
	if goal then out.challenge={id=goal.id,name=goal.name,target=goal.target,progress=goal.progress,complete=goal.complete} end
	if m.personalBest and m.personalBest.delta then out.personalBest={delta=m.personalBest.delta,checkpoint=m.personalBest.checkpoint} end
	return out
end
-- Round beat speed scale (events.json roundBeats) at a shared-cycle time.
local function beatAt(clock)
	local c=Cycle.at(clock)
	local beat=DesignEvents.roundBeats[1]
	if c.phase=="Play" then
		for _,b in ipairs(DesignEvents.roundBeats) do if c.t>=b.start then beat=b end end
	end
	return beat,c
end
local STARTER_HOME={x=-12,z=48} -- private starter trio home (south lawn)
-- BEGIN TYCOON (hype release H1: pen, income, traits)
local traitRandom=Random.new(4242)
local function traitNext() return traitRandom:NextNumber() end
local stormModes={} -- [biome]=nil|"storm"|"mega" (H3)
-- forced/forcedUntil: Studio-only test override (TestKit), never set live.
local stormState={mode=nil,checkedAt=-math.huge,forced=nil,forcedUntil=0}
local loadPasses=nil -- assigned by the Marketplace block (H2)
local SHOP_ENABLED=Shop.anyEnabled() -- false until the owner sets real IDs
local updateLeaderstats
local function incomeContext(player,s)
	-- Sparkdex milestones + Buddy powers: an additive bonus (Tycoon.multiplier).
	local buddy=Desire.powers(s)
	local others=0
	for other,session in pairs(sessions) do if other~=player and session.ready then others+=1 end end
	local bonus=s.dexRewards.income+(buddy.income or 0)+(buddy.rally or 0)*math.min(3,others)
		+(if stormModes[s.biome] then buddy.storm or 0 else 0)
	return {double=s.passes and s.passes.double==true,vip=s.passes and s.passes.vip==true,friends=s.friendCount or 0,mega=stormModes[s.biome]=="mega",bonus=bonus}
end
-- Friends in the server (+10 % income each, max +30 %). IsFriendsWith yields, so
-- this runs in its own thread on join/leave and only marks income dirty.
local function refreshFriends()
	task.spawn(function()
		for player,s in pairs(sessions) do
			local friends=0
			for other in pairs(sessions) do
				if other~=player and other.Parent==Players then
					local ok,isFriend=pcall(function() return player:IsFriendsWith(other.UserId) end)
					if ok and isFriend then friends+=1 end
				end
			end
			s.friendCount=friends; s.incomeDirty=true -- also re-counts Royal Rally players
		end
	end)
end
-- Base pen rate (no multipliers) and the full rate; cached until the pen changes.
local function incomeRate(player,s)
	local t=s.profile.tycoon
	if s.incomeDirty~=false or not s.incomeBase then
		s.incomeBase=Tycoon.penRate(t,TYCOON_CATALOG); s.incomeDirty=false
		s.incomeCtx=incomeContext(player,s)
	end
	return s.incomeBase*Tycoon.multiplier(t,s.incomeCtx)
end
-- Rare arrivals and captures (C2): Legendary tells its zone, Mythic/Secret the
-- whole server. Rate limited so a lucky streak never spams banners.
Desire.spawnQueue={}
-- One limiter per kind (arrivals, catches): an arrival banner never swallows the
-- catch of the same Spark a few seconds later (found 2026-12-14, ScenarioT).
Desire.lastAnnounce={spawn={zone={},server=-math.huge},catch={zone={},server=-math.huge}}
function Desire.queueSpawn(c,scope)
	if #Desire.spawnQueue<8 then table.insert(Desire.spawnQueue,{c=c,scope=scope,at=os.clock()}) end
end
local function announceAllowed(scope,biome,now,kind)
	local last=Desire.lastAnnounce[kind]
	if scope=="server" then
		if now-last.server<20 then return false end
		last.server=now
	else
		if now-(last.zone[biome] or -math.huge)<15 then return false end
		last.zone[biome]=now
	end
	return true
end
local function announce(scope,biome,kind,text,extra)
	for other,session in pairs(sessions) do
		if session.ready and other.Parent==Players and session.mode~="trial" and (scope=="server" or session.biome==biome) then
			Feedback:FireClient(other,{kind=kind,text=text,extra=extra})
		end
	end
end
function Desire.flushSpawns()
	local now=os.clock()
	local queue=Desire.spawnQueue; Desire.spawnQueue={}
	for _,q in ipairs(queue) do
		local c=q.c
		if now-q.at<=5 and not c.claimed and not c.gone and announceAllowed(q.scope,c.biome,now,"spawn") then
			local rarity=Traits.RARITIES[c.traits.r]
			local where=Config.Biomes[c.biome] and Config.Biomes[c.biome].name or "the arena"
			announce(q.scope,c.biome,"RareSpawn",string.format("A %s %s appeared in %s!",rarity.name,c.def.name or c.def.id,where),
				{species=c.def.id,r=c.traits.r,biome=c.biome,id=c.id,x=c.x,z=c.z})
		end
	end
end
function Desire.onKeep(player,s,creature)
	local tier=Collection.tier(creature.traits and creature.traits.r or 1)
	if not tier.announce then return end
	local now=os.clock()
	if not announceAllowed(tier.announce,creature.biome,now,"catch") then return end
	local rarity=Traits.RARITIES[creature.traits.r]
	announce(tier.announce,creature.biome,"Announce",string.format("%s lassoed a %s %s!",player.DisplayName,rarity.name,creature.def.name or creature.def.id),
		{species=creature.def.id,r=creature.traits.r,userId=player.UserId})
	analytics.custom(player,"rare_catch_"..rarity.name,1)
end
-- Lucky Lasso (D2 catch-up luck): every kept catch may upgrade one rarity step
-- (never past Legendary). The chance is 2 % plus 1.5 % per catch since your last
-- Rare-or-better (max 25 %), +10 % while you are last in a shared arena. So
-- everyone gets rare moments, and players who are struggling get them sooner.
local luckRandom=Random.new(7177)
function Desire.luckChance(s,trailing)
	return math.min(0.25,0.02+0.015*(s.luckStreak or 0)+(if trailing then 0.1 else 0))
end
function Desire.luck(player,s,creature)
	if s.mode=="trial" or creature.starterOwner or not creature.traits then return end
	local r=creature.traits.r
	if r>=3 then s.luckStreak=0 end
	local trailing=false
	-- Trailing: everyone else in this arena's round is strictly ahead of you.
	local others,ahead=0,0
	for other,o in pairs(sessions) do
		if other~=player and o.ready and o.biome==s.biome and o.phase==s.phase then
			others+=1; if (o.score or 0)>(s.score or 0) then ahead+=1 end
		end
	end
	trailing=others>0 and ahead==others
	if r<5 and luckRandom:NextNumber()<Desire.luckChance(s,trailing) then
		creature.traits=Traits.clean({r=r+1,s=creature.traits.s,m=creature.traits.m})
		s.luckStreak=0
		feedback(player,"Lucky",string.format("LUCKY LASSO! Upgraded to %s",Traits.RARITIES[r+1].name),nil,creature.position,{r=r+1})
		analytics.custom(player,"lucky_lasso",1)
	elseif r<3 then
		s.luckStreak=(s.luckStreak or 0)+1
	end
end
-- Bank hooks (C2). Buddies are never auto-sold; Bubble Bounty raises sell value.
function Desire.depositOpts(s)
	local buddy=Desire.powers(s)
	return {protect=s.profile.tycoon.buddies,sellBonus=buddy.sell or 0}
end
-- After a deposit: record the Sparkdex, pay Prism Payout. Returns
-- {cells = {{species, r}...} newly filled, milestones = {names}, prism = cash}.
function Desire.onBank(player,s,entries)
	local t=s.profile.tycoon
	local before=Desire.rewards(s)
	local out={cells={},milestones={},prism=0}
	for _,entry in ipairs(entries) do
		local item=Traits.decode(entry)
		if item and TYCOON_CATALOG[item.species] and Collection.record(t.dex,item.species,item.r) then
			table.insert(out.cells,{species=item.species,r=item.r})
		end
	end
	Desire.dirty(s)
	local after=Desire.rewards(s)
	for _,m in ipairs(Collection.newlyDone(before,after)) do
		local reward=""
		for _,trail in ipairs(Progression.Trails) do if trail.milestone==m.id then reward="  +  Trail: "..trail.name end end
		table.insert(out.milestones,m.name..reward)
	end
	local seconds=Desire.powers(s).bank or 0
	if seconds>0 then
		out.prism=Tycoon.addCash(t,math.floor(incomeRate(player,s)*seconds))
		if out.prism>0 then cashFlow(player,s,"source",out.prism,"prism_payout") end
	end
	return out
end
-- Exact cash each cash product would pay right now (base income x passes, no
-- storm or friend boost), so the shop shows the real amount before purchase.
local function shopOffers(player,s)
	if not SHOP_ENABLED then return nil end
	local t=s.profile.tycoon
	incomeRate(player,s)
	local base=(s.incomeBase or 0)*Tycoon.multiplier(t,{double=s.passes and s.passes.double==true,vip=s.passes and s.passes.vip==true})
	local offers={}
	for _,item in ipairs(Shop.PRODUCTS) do
		if item.minutes and Shop.productId(item.key) then offers[item.key]=Shop.cashFor(item.key,base) end
	end
	offers.skip_zone=if Shop.productId("skip_zone") and t.zone<#Tycoon.ZONE_COST then Tycoon.ZONE_NAMES[t.zone+1] else nil
	return offers
end
-- Player-list stats (genre standard): Rebirths sorts the list, Cash is shown
-- abbreviated. Public and display-only; the profile stays the source of truth.
updateLeaderstats=function(player,s)
	local folder=player:FindFirstChild("leaderstats")
	if not folder then
		folder=Instance.new("Folder"); folder.Name="leaderstats"
		local rebirths=Instance.new("IntValue"); rebirths.Name="Rebirths"; rebirths.Parent=folder
		local cash=Instance.new("StringValue"); cash.Name="Cash"; cash.Parent=folder
		folder.Parent=player
	end
	local t=s.profile.tycoon
	local rebirths,cash=folder:FindFirstChild("Rebirths"),folder:FindFirstChild("Cash")
	if rebirths and rebirths.Value~=t.rebirths then rebirths.Value=t.rebirths end
	local text=Traits.money(t.cash)
	if cash and cash.Value~=text then cash.Value=text end
end
-- END TYCOON
local function send(player,s)
	if not s.profile or player.Parent~=Players then return end
	local now=os.clock()
	-- Public, nonsensitive server summaries make live assertions reproducible.
	player:SetAttribute("SparkPhase",s.phase)
	player:SetAttribute("SparkGlow",s.profile.coins)
	player:SetAttribute("SparkTotalBanked",s.profile.totalBanked)
	player:SetAttribute("SparkSpecies",Profile.speciesCount(s.profile))
	player:SetAttribute("SparkRounds",s.profile.rounds)
	player:SetAttribute("SparkSaveStatus",s.saveStatus)
	player:SetAttribute("SparkStartersRemaining",s.starterRemaining or 0)
	local mastery=s.challenge and Challenge.snapshot(s.challenge,now)
	local trialMode=s.mode=="trial"
	local event=if trialMode then TRIAL_EVENT else arenaEvent(s.biome)
	local hazard=hazardFor(s,now)
	if hazard.visible then hazard.position=world.arenas[s.biome].origin+Vector3.new(hazard.x,0.25,hazard.z) end
	player:SetAttribute("SparkSkillScore",mastery and mastery.score or 0)
	local ranking={}
	if s.profile.settings.competition then
		for other,session in pairs(sessions) do
			if session.ready and session.challenge and session.profile.settings.competition and (session.mode=="trial")==trialMode then
				table.insert(ranking,{name=other.DisplayName,score=Challenge.snapshot(session.challenge,now).score,userId=other.UserId})
			end
		end
		table.sort(ranking,function(a,b) return a.score>b.score or (a.score==b.score and a.userId<b.userId) end)
		while #ranking>4 do table.remove(ranking) end
	end
	-- Encounter descriptors in world space for this player's arena (drawing only).
	local clockNow=arenaClock()
	local gate,run
	if trialMode then
		gate=trialGate(s,now); run=trialRun(s,now)
	else
		-- Spark Gate and the legacy Stampede Run lane are cut (WP-08 adds Bloom Burst and
		-- the route Stampede); nothing legacy is drawn in the slice.
		gate={visible=false}; run={visible=false}
	end
	local goldens={}
	for _,c in pairs(herd) do
		if c.golden and c.biome==s.biome and (not c.trialOwner or c.trialOwner==player.UserId) and #goldens<4 then table.insert(goldens,c.position) end
	end
	-- The daily board travels only when it changed (the client keeps the last copy).
	local dailyChanged=s.dailySent~=leaderboard.version
	local st=stats(s)
	-- The full profile is large; resend only after a change (or every 10s as a
	-- self-healing fallback). The client keeps the last copy it received.
	local includeProfile=s.profileSent~=s.revision or now-(s.profileSentAt or -math.huge)>10
	if includeProfile then s.profileSent=s.revision; s.profileSentAt=now end
	local trialState=trialInfo(s,dailyChanged)
	local trialPrint=table.concat({tostring(trialState.available),tostring(trialState.reason),trialState.day,trialState.best,
		trialState.runsToday,tostring(trialState.rewardedToday),tostring(trialState.active),tostring(dailyChanged)},"|")
	local remixPrint=currentRemix.id..":"..math.floor(Remix.endsIn(os.time())/3600)
	local statsPrint=tostring(st)
	local boardsChanged=s.boardsSent~=leaderboard.version
	State:FireClient(player,{
		phase=s.phase,remaining=if s.endsAt and roundPlaying(s,now) then math.max(0,math.ceil(s.endsAt-now)) else 0,
		cycle=if trialMode then nil else (function() local c=Cycle.at(clockNow); return {index=c.index,t=c.t,phase=c.phase} end)(),
		fullRound=s.fullRound==true,sitOut=s.sitOut==true,
		mode=if trialMode then "trial" else "cycle",
		trial=if changed(s,"trial",trialPrint,now) or trialState.board then trialState else nil,
		nextRoundIn=if s.phase=="Results" and s.resultsUntil then math.max(0,math.ceil(s.resultsUntil-now)) else nil,
		podium=if (s.phase=="Results" or s.phase=="SitOut") and podiums[s.biome] and podiums[s.biome].cycle==s.settledCycle then podiums[s.biome].awards else nil,
		biome=s.biome,carry=#s.carry,capacity=capacity(s),score=s.score,
		profile=if includeProfile then s.profile else nil,profileRevision=s.revision,
		saveStatus=s.saveStatus,event=event.name,objective=objective(s),
		encounter=if trialMode then trialDescribe(s,now) else Encounters.describe(clockNow,s.biome),gate=gate,stampede=run,goldens=goldens,
		zone=if trialMode then nil else (function()
			-- Zone events for this arena: the live First Spark course (late joiners
			-- draw it), the live Legend, and what's next everywhere (menu Play tab).
			local fs=Zone.firstSparks[s.biome]
			local snap=Zone.fsSnapshot(s.biome,fs,now)
			local unix=os.time()
			local marks={}
			for b=1,SHARED_ARENAS do marks[b]=ZoneEvents.firstSparkNext(unix,b) or 0 end
			local legendIn=ZoneEvents.legendIn(Cycle.at(clockNow).index)
			local st=eventState[s.biome]
			local lg=st and st.legend
			local legend=if lg and not lg.gone then {id=lg.def.id,wraps=lg.wrapCount or 0,need=lg.wrapsNeed,
				endsIn=math.max(0,(lg.expiresAt or 0)-clockNow)} else nil
			local fingerprint=table.concat({if snap then snap.phase else "-",if snap then snap.glint else 0,if snap then snap.rings else 0,
				if snap then snap.key else 0,marks[1],marks[2] or 0,marks[3] or 0,legendIn,if legend then legend.id..legend.wraps else "-"},"|")
			if not changed(s,"zone",fingerprint,now) then return nil end
			return {firstSpark=snap,marks=marks,serverTime=unix,legendIn=legendIn,legend=legend,
				bearer=s.sparkbearerUntil~=nil and unix<s.sparkbearerUntil}
		end)(),
		starfall=if not scoredRound(s,now) and s.phase~="Warmup" then nil
			elseif trialMode then starfallDescriptor(s.trial and s.trial.starfall,now,TRIAL_ARENA)
			else starfallDescriptor(starfalls[s.biome],now,s.biome),
		stats=if changed(s,"stats",statsPrint,now) then {captureRadius=st.captureRadius,capacity=st.capacity,chainSeconds=st.chainSeconds,heat=st.heat,
			dashRecharge=st.dashRecharge,snapRadius=st.snapRadius,
			scoreMultiplier=st.scoreMultiplier,perks=st.perks,goldenCompass=st.goldenCompass,maxMultiplier=st.maxMultiplier,
			staticCap=st.staticCap} else nil,
		rank=Progression.rankProgress(s.profile.xp),heatUnlocked=Loadout.heatUnlocked(s.profile.records),
		perkSlots=Loadout.slots(Progression.rank(s.profile.xp)),lastResult=s.lastResult,recap=if s.phase=="Results" then s.recap else nil,
		finale=scoredRound(s,now) and s.endsAt-now<=Cycle.FinaleSeconds,
		statics=s.statics and s.staticCount or 0,
		boards=if boardsChanged then leaderboard.boards else nil,boardsVersion=leaderboard.version,
		mastery=if mastery and roundPlaying(s,now) then leanMastery(s,mastery,now) else mastery,personalBest=s.newPersonalBest or false,arenaBest=s.newArenaBest or false,ranking=ranking,
		startersRemaining=s.starterRemaining or 0,
		tycoon=(function()
			local t=s.profile.tycoon
			return {cash=t.cash,rate=incomeRate(player,s),slots=t.slots,bonusSlots=Shop.effects(s.passes).slots,count=#t.pen,shop=SHOP_ENABLED,rebirths=t.rebirths,zone=t.zone,
				slotCost=Tycoon.slotCost(t.slots),zoneCost=Tycoon.zoneCost(t.zone+1),rebirthCost=Tycoon.rebirthCost(t.rebirths),
				giftReady=Tycoon.giftReady(t,math.floor(os.time()/86400)),giftAmount=(Tycoon.giftAmount(t,incomeRate(player,s))),
				friends=s.friendCount or 0,mult=Tycoon.multiplier(t,s.incomeCtx),storm=stormModes[s.biome],
				passes=s.passes,offers=shopOffers(player,s),stormInfo=Storm.summary(os.time()),biome=s.biome,pendingBiome=s.pendingBiome,plot=player:GetAttribute("SparkPlot") or 0,
				-- Sent only when it changed (the client keeps the last one).
				collection=(function()
					Desire.powers(s)
					if s.dexSent==s.dexVersion then return nil end
					s.dexSent=s.dexVersion; return s.dexPayload
				end)(),welcome=(function() local w=s.welcomeBack; s.welcomeBack=nil; return w end)()}
		end)(),
		hazard=hazard,
		rally=if trialMode then nil else ArenaRally.snapshot(rallies[s.biome],now,player.UserId),
		remix=if changed(s,"remix",remixPrint,now) then Remix.describe(currentRemix,os.time()) else nil,
		bankPosition=world.arenas[s.biome].bank,ready=s.ready,
		dashCharges=(function() DashBucket.refill(s.dash,now); return s.dash.charges end)(),
		-- Slice HUD: round beat name (events.json), claim deviation p99 (F8), starter ghost ring.
		phaseName=if roundPlaying(s,now) then (beatAt(clockNow)).name else nil,
		claimP99=if s.loop then LoopService.p99(s.loop.deviations) else 0,
		serverMs=if RunService:IsStudio() then heartbeatCost.avg else nil,serverMsMax=if RunService:IsStudio() then heartbeatCost.peak else nil,
		starterCenter=if (s.starterRemaining or 0)>0 then STARTER_HOME else nil,
		dashNextIn=if s.dash.nextAt then math.max(0,s.dash.nextAt-now) else 0,
		captureCooldown=st.captureCooldown,dashCooldown=dashCooldown(s),
		cooldowns={capture=math.max(0,st.captureCooldown-(now-(s.buckets.capture or -math.huge))),
			dash=math.max(0,dashCooldown(s)-(now-(s.buckets.dash or -math.huge)))},
	})
	s.boardsSent=leaderboard.version
	s.dailySent=leaderboard.version
end
onRoundRecorded=function(player,s,summary,result)
	analytics.custom(player,"round_heat_"..(result.heat or 0),summary.score)
	analytics.custom(player,"remix_"..currentRemix.id,1)
	if (summary.signatures or 0)>0 then analytics.custom(player,"signature_catch",summary.signatures) end
	if result.rankAfter>result.rankBefore then analytics.progression(player,"Rank",result.rankAfter,"Rank "..result.rankAfter) end
	if summary.golden and summary.golden>0 then analytics.custom(player,"golden_catch",summary.golden) end
	for _,perk in ipairs(stats(s).perks) do analytics.custom(player,"perk_"..perk,1) end
	-- D16: normal-round scores stay personal (records + podium); only the
	-- normalized Daily Stampede writes a public board.
	if result.rankAfter>result.rankBefore then
		feedback(player,"Quest","RANK UP! Rank "..result.rankAfter..(if #result.unlocks>0 then " • "..result.unlocks[1] else ""))
	end
	for _,name in ipairs(result.titles) do feedback(player,"Quest","ACHIEVEMENT • "..name) end
end
-- Coaching hints persist in the profile (flags.seenHints): never repeated across sessions.
local function hintOnce(player,s,id,text)
	local seen=s.profile.flags.seenHints
	if seen[id] then return false end
	seen[id]=true; Lifecycle.markDirty(s)
	feedback(player,"Hint",text,nil,nil,{coach=id})
	return true
end
local function teleport(player,s)
	local root,humanoid = rootOf(player)
	if root then
		local arena=world.arenas[s.biome]
		-- New players (nothing banked) start beside their starter trio for the
		-- fastest first catch; anyone with a pen starts at home in the plaza.
		local hasPen=s.profile and (s.profile.totalBanked or 0)>0
		local penSpawn=s.biome==1 and hasPen and pens and pens:spawnFor(player)
		-- s.respawnAt (one use): a chasm fall respawns on that chasm's checkpoint pad.
		local destination=s.respawnAt; s.respawnAt=nil
		root.CFrame=destination or penSpawn or CFrame.lookAt(arena.spawn,arena.spawnLook or arena.origin+Vector3.new(0,3,0))
		root.AssemblyLinearVelocity=Vector3.zero
		s.motion={position=xyz(root.Position),at=os.clock(),credit=10,blockedUntil=0}
		-- A server-authorised teleport is a path discontinuity: nothing before it can be claimed.
		if s.loop then LoopService.reset(loops,s.loop,os.clock()) end
		s.startPos=root.Position
		s.suspiciousUntil=0
	end
	if humanoid then humanoid.WalkSpeed=speed(s); humanoid.JumpPower=42 end
end
local function validApproach(player,s)
	local root,humanoid=rootOf(player)
	if not root or not humanoid or humanoid.Health<=0 or not s.motion then return false end
	local arena=world.arenas[s.biome]
	local now=os.clock()
	-- Data-driven arenas validate against their bounds ring (bounce caps reach ~22
	-- studs above a 7-stud hill); legacy arenas keep the 78-stud circle.
	local valid,reason=Rules.movement(s.motion,xyz(root.Position),now,{origin=xyz(arena.origin),radius=78,
		bounds=arena.bounds,boundsMargin=4,
		minY=arena.origin.Y-4,maxY=arena.origin.Y+(arena.maxYOffset or 24)+(if now<(s.launchUntil or 0) then ZoneEvents.Geysers.launch+10 else 0),
		speed=speed(s)+2,burst=10,
		dashPeak=DesignTuning.dash.serverBudgetPeakSpeed*math.max(1,s.dashScale or 1)})
	s.suspiciousUntil=s.motion.blockedUntil or 0
	if not valid and s.mode=="trial" and s.trial then s.trial.rejections+=1 end
	if not valid and s.exploit then s.exploit.movement+=1 end
	if not valid then
		if s.challenge then Challenge.miss(s.challenge,now,"recovery") end
		if reason=="Arena bounds" or (reason=="Height bounds" and root.Position.Y<arena.origin.Y-4) then
			-- A last valid point below the floor would trap a fallen player forever.
			-- Rescue to the authored spawn, retaining the action quarantine.
			teleport(player,s)
			s.motion.blockedUntil=now+1.5; s.suspiciousUntil=now+1.5
		else
			local safe=s.motion.position
			root.CFrame=CFrame.new(safe.x,safe.y,safe.z)
			root.AssemblyLinearVelocity=Vector3.zero
		end
	end
	return valid and now>=s.suspiciousUntil
end
-- Banking (WP-04): run through a bank ring (LoopService.crossesRing on the server
-- path) or the buzzer auto-bank. Bank points = carried base values x the bank
-- tier (x1.0 at the buzzer), added to the round score; glow and album still
-- accrue through Profile.bank (profile stays v3 in the slice).
local function bank(player,s,automatic)
	if not s.ready or #s.carry==0 then return end
	local now=os.clock()
	if not automatic and not roundPlaying(s,now) then return end
	-- Clear ownership before any callback; no yields in reward transaction.
	local catches=s.carry; s.carry={}
	local caughtTraits=s.carryTraits or {}; s.carryTraits={}
	parade(player,s)
	local values={}
	for _,entry in ipairs(catches) do
		local id=if string.sub(entry,1,1)=="*" then string.sub(entry,2) else entry
		local def=species[id]
		table.insert(values,if def then def.value else 0)
	end
	local warm=s.phase=="Warmup"
	local finale=not automatic and not warm and s.endsAt~=nil and s.endsAt-now<=Cycle.FinaleSeconds
	local points,mult=0,1
	if s.challenge and not warm then
		points,mult=Challenge.bank(s.challenge,now,{values=values,automatic=automatic,finale=finale})
	end
	local ring=s.bankRing; s.bankRing=nil
	local ringPosition=world.arenas[s.biome].bank
	for _,r in ipairs(world.arenas[s.biome].bankRings or {}) do if r.id==ring then ringPosition=r.position end end
	if s.mode=="trial" then
		if not automatic then s.active=true end
		feedback(player,"Bank",string.format("+%d banked",points),nil,nil,
			{count=#catches,skill=points,glow=0,newSpecies=0,trial=true,position=ringPosition,ring=ring,multiplier=mult})
		send(player,s)
		return
	end
	local reward,newSpecies=Profile.bank(s.profile,catches)
	s.roundNewSpecies=(s.roundNewSpecies or 0)+newSpecies
	-- Hype release: the parade moves into the pen (auto-keep-best, overflow sold).
	local penEntries=if #caughtTraits==#catches then caughtTraits else catches
	local deposit=Tycoon.deposit(s.profile.tycoon,TYCOON_CATALOG,penEntries,s.profile.tycoon.slots+Shop.effects(s.passes).slots,Desire.depositOpts(s))
	s.incomeDirty=true; s.penDirty=true
	if deposit.soldCash>0 then cashFlow(player,s,"source",deposit.soldCash,"sell") end
	local dex=Desire.onBank(player,s,penEntries)
	if s.profile.totalBanked>=3 then clearStarters(player.UserId) end
	s.score+=reward
	if not automatic then s.active=true end
	metric(player,s,"first_bank")
	economy(player,s,"source",reward,"bank")
	feedback(player,"Bank",if warm then string.format("+%d glow banked%s • warm-up",reward,if newSpecies>0 then " • NEW SPARK!" else "")
		else string.format("+%d • x%s bank%s",points,tostring(mult),if newSpecies>0 then " • NEW SPARK!" else ""),nil,ringPosition,
		{count=#catches,skill=points,points=points,glow=reward,newSpecies=newSpecies,position=ringPosition,ring=ring,multiplier=mult,
			automatic=automatic==true,pen={placed=deposit.placed,replaced=deposit.replaced,sold=deposit.sold,soldCash=deposit.soldCash,
				best=deposit.best,bestRate=deposit.bestRate},dex=dex})
	Lifecycle.markDirty(s)
	if not automatic and #catches>0 then
		-- Everyone in the arena sees this player's Bank Burst celebration.
		local burst=Cosmetics.resolve("burst",s.profile.cosmetics.burst).id
		for other,session in pairs(sessions) do
			if session.ready and session.biome==s.biome and other.Parent==Players then
				Feedback:FireClient(other,{kind="BankBurst",position=ringPosition,extra={burst=burst,userId=player.UserId,count=#catches}})
			end
		end
	end
	send(player,s)
end
local beginRound
-- Shared buzzer for this session's round. Warm-ups end into the next full round;
-- scored rounds bank, record and move to Results until the next cycle starts.
local function settleRound(player,s,now)
	if s.mode=="trial" then return settleTrial(player,s,now) end
	if (s.phase~="Playing" and s.phase~="Warmup") or roundPlaying(s,now) then return false end
	if s.phase=="Warmup" then
		-- Glow and album from warm-up catches are kept; no score, rounds or records.
		clearPersonal(player,s)
		if #s.carry>0 then bank(player,s,true) end
		beginRound(player,s,Cycle.fullRound(arenaClock()))
		return true
	end
	clearStarters(player.UserId)
	clearPersonal(player,s)
	-- Buzzer: carried style bonus is forfeited; carried Sparks and base points still bank.
	local forfeited=Challenge.buzzer(s.challenge,os.clock())
	bank(player,s,true); s.phase="Results"
	Challenge.finish(s.challenge,os.clock())
	if s.fullRound then Challenge.checkpoint(s.challenge,math.max(Cycle.Play,os.clock()-s.started)) end
	local summary=Challenge.snapshot(s.challenge,os.clock())
	local biomeId=Config.Biomes[s.challengeBiome].id
	local catches=s.roundCatches or 0
	local completed=Cycle.completed(catches)
	local partial=not s.fullRound
	s.settledCycle=s.cycleIndex
	s.resultsUntil=arenaEpoch+(s.cycleIndex+1)*Cycle.Length
	s.lastSummary={userId=player.UserId,name=player.DisplayName,score=summary.score,bestChain=summary.bestChain,
		golden=summary.golden,assists=summary.assists,herded=summary.herded,pops=summary.pops,
		showOnPodium=s.profile.settings.showOnPodium~=false,cycle=s.cycleIndex,biome=s.challengeBiome}
	-- AFK (D17): two idle rounds in a row switch the player to Sit out.
	if s.active then s.idleRounds=0 else s.idleRounds=(s.idleRounds or 0)+1 end
	if (s.idleRounds or 0)>=2 and not s.sitOut then
		s.sitOut=true
		feedback(player,"Hint","Taking a break? You're sitting out • press PLAY to rejoin")
	end
	if completed then
		s.profile.rounds=math.min(1000000,s.profile.rounds+1)
		s.newArenaBest=not partial and summary.score>(s.profile.mastery.bestByBiome[biomeId] or 0)
		s.newPersonalBest=Profile.recordMastery(s.profile,biomeId,summary,s.profile.rounds,partial)
		local result=Progression.applyRound(s.profile,summary,s.challengeBiome,s.roundHeat or 0,s.profile.rounds,os.time(),partial)
		if result then
			-- Wish Star Buddy: a stated % of round XP on top (C2).
			local wish=Desire.powers(s).xp or 0
			if wish>0 and (result.xp or 0)>0 then
				local extra=math.floor(result.xp*wish)
				if extra>0 then
					Progression.awardXp(s.profile,extra)
					result.xp+=extra; result.buddyXp=extra; result.rankAfter=Progression.rank(s.profile.xp)
				end
			end
			result.score=summary.score; result.medal=summary.medal; result.heat=s.roundHeat or 0; result.buzzer=forfeited
			result.full=not partial
			result.titles={}
			for _,id in ipairs(result.achievements) do
				local a=Progression.AchievementById[id]; if a then table.insert(result.titles,a.name) end
			end
			s.lastResult=result
			onRoundRecorded(player,s,summary,result)
		end
		metric(player,s,"first_round_complete")
	else
		s.newArenaBest=false; s.newPersonalBest=false
		s.lastResult={incomplete=true,score=summary.score,medal=summary.medal,heat=s.roundHeat or 0,buzzer=forfeited,
			xp=0,rankBefore=Progression.rank(s.profile.xp),rankAfter=Progression.rank(s.profile.xp),unlocks={},achievements={},titles={},
			full=not partial,catches=catches}
	end
	-- Build 2 recap (B2-12): XP, rank, PB, new species, glow and one next goal.
	local recapSpecies={}
	-- "FIND <species>" only names species in zones this player has unlocked (H3).
	for _,def in ipairs(DesignCreatures.species) do
		if (def.biome or 1)<=s.profile.tycoon.zone then table.insert(recapSpecies,{id=def.id,name=def.name}) end
	end
	local previousBest=if s.lastResult and type(s.lastResult.previousRecord)=="number" then s.lastResult.previousRecord
		else (s.profile.mastery.bestByBiome[biomeId] or 0)
	s.recap=RoundRecap.build({upgrades=Config.Upgrades,medals=DesignTuning.scoring.medalsProvisional,species=recapSpecies,
		profile=s.profile,score=summary.score,best=previousBest},s.lastResult,Progression.rankProgress(s.profile.xp),
		{personalBest=s.newPersonalBest,newSpecies=s.roundNewSpecies or 0,glow=s.score})
	Lifecycle.markDirty(s)
	feedback(player,"Results",if not completed then string.format("Catch %d+ Sparks in a round to earn round credit",Cycle.CompletionCatches)
		elseif forfeited>0 then string.format("BUZZER! %d style bonus unbanked • Round complete",forfeited)
		else "Round complete! Your parade earned "..s.score.." glow")
	send(player,s)
	return true
end
-- plan: Cycle.joinPlan(...) or Cycle.fullRound(...); times are arena-clock seconds.
beginRound=function(player,s,plan)
	if not s.ready then return end
	local now=os.clock()
	-- Queued zone travel (H3) happens between rounds, never mid-score.
	if s.pendingBiome and s.mode~="trial" and s.pendingBiome<=s.profile.tycoon.zone and s.pendingBiome~=s.biome then
		clearPersonal(player,s)
		s.biome=s.pendingBiome; s.challengeBiome=s.pendingBiome; s.placed=false
	end
	s.pendingBiome=nil
	local warm=plan.mode=="warmup"
	-- Frozen funnel step 6: the player's second scored round begins.
	if not warm and s.profile.rounds>=1 then metric(player,s,"second_round_start") end
	s.phase=if warm then "Warmup" else "Playing"
	s.started=now; s.endsAt=arenaEpoch+plan.endsAt; s.fullRound=plan.full==true; s.cycleIndex=plan.cycle
	s.carry={}; s.carryTraits={}; s.score=0; s.buckets={}; s.roundCatches=0; s.active=false; s.roundNewSpecies=0
	s.roundsAtStart=s.profile.rounds
	s.loop=s.loop or LoopService.session(); LoopService.reset(loops,s.loop,now)
	s.lastDashAt=nil; s.bestLoopSize=0; s.lastLoopSize=0; s.bloomIds=nil
	local biomeId=Config.Biomes[s.biome].id
	local previous=s.profile.mastery.bestRuns[biomeId] or {score=s.profile.mastery.bestByBiome[biomeId] or 0}
	-- Heat and loadout lock for the whole round; records are filed under this heat.
	s.profile.heat=math.min(s.profile.heat,Loadout.heatUnlocked(s.profile.records))
	s.profile.loadout=Loadout.sanitize(s.profile.loadout,Progression.rank(s.profile.xp))
	s.stats=statsFor(s); s.roundHeat=s.profile.heat
	if Progression.ensureGoals(s.profile,os.time()) then Lifecycle.markDirty(s) end
	s.lastResult=nil
	clearPersonal(player,s)
	s.challenge=Challenge.new(s.profile.rounds+1,if s.fullRound then previous else nil,s.stats)
	s.newPersonalBest=false; s.newArenaBest=false; s.challengeBiome=s.biome
	s.eventPhase=nil
	s.hazardUntil=0; s.hazardNext=0
	s.hazardStarted=if not warm and s.profile.totalBanked>=3 then now else nil
	parade(player,s)
	-- Hype release: rounds flow continuously; only the first round (or a travel)
	-- places the player at their pen. Later rounds start where they stand.
	if not s.placed or s.placedBiome~=s.biome then teleport(player,s); s.placed=true; s.placedBiome=s.biome end
	issueStarters(player,s)
	local left=math.max(0,math.ceil(s.endsAt-now))
	feedback(player,"Round",if warm then string.format("WARM-UP • catch freely • stampede starts in %ds",left)
		elseif s.fullRound then "3-2-1 STAMPEDE! • CHASE • CATCH • BANK"
		else string.format("JOIN THE STAMPEDE! • %ds left",left),nil,nil,{cycleStart=s.fullRound,warmup=warm})
	send(player,s)
end
local function startNow(player,s)
	s.sitOut=false; s.idleRounds=0
	beginRound(player,s,Cycle.joinPlan(arenaClock()))
end
-- BEGIN DAILY STAMPEDE
-- Seeded solo run (plan §6.4): same spawns, respawn order, encounter, golden moment
-- and normalized rules for every player on a UTC day. Outside the shared cycle.
local function spawnTrialSpark(player,s,def,spot,options)
	options=options or {}
	return spawnCreature(TRIAL_ARENA,nil,nil,{def=def,extra=true,trialOwner=player.UserId,trialPlan=options.trialPlan,
		golden=options.golden,runner=options.runner,expiresAt=options.expiresAt,
		seed=options.seed,heading=options.heading,
		position=options.position or world.arenas[TRIAL_ARENA].origin+Vector3.new(spot.x,2.2,spot.z)})
end
startTrial=function(player,s)
	local ok,reason=trialAvailable(s)
	if not ok then feedback(player,"Hint","Daily Stampede: "..tostring(reason)); send(player,s); return end
	local now=os.clock()
	if s.mode~="trial" and s.phase=="Playing" then
		feedback(player,"Hint","Finish this round first • the Daily Stampede opens between rounds"); send(player,s); return
	end
	if s.trial and now-s.trial.startedAt<1.5 then return end -- retry spam guard
	if s.mode~="trial" then
		-- Leaving the shared cycle keeps any warm-up glow: bank the parade first.
		clearPersonal(player,s)
		if #s.carry>0 then bank(player,s,true) end
		s.trialReturnBiome=s.biome
	end
	clearTrial(player.UserId); clearStarters(player.UserId); clearPersonal(player,s)
	local day=Trial.day(os.time())
	local plan=trialPlanFor(day)
	local t=s.profile.trial
	s.mode="trial"; s.biome=TRIAL_ARENA; s.challengeBiome=plan.biome
	s.trial={day=day,plan=plan,rng=Random.new(plan.seed),serial=0,rejections=0,startedAt=now,
		goldenSpawned=false,runSpawned=false,runWarned=false,gateWarned=false}
	s.phase="Playing"; s.started=now; s.endsAt=now+Trial.RunSeconds; s.fullRound=false; s.cycleIndex=nil
	s.carry={}; s.carryTraits={}; s.score=0; s.buckets={}; s.roundCatches=0; s.active=true; s.lastSummary=nil; s.sitOut=false
	s.stats=Trial.stats(); s.roundHeat=0; s.lastResult=nil; s.newPersonalBest=false; s.newArenaBest=false
	-- Fixed difficulty for everyone; the round goal rotates by day. Ghost splits vs today's best.
	s.challenge=Challenge.new(7+day%12,if t.day==day then t.bestRun else nil,s.stats)
	s.hazardStarted=nil; s.hazardUntil=0; s.hazardNext=0; s.eventPhase=nil; s.starterRemaining=0
	parade(player,s); teleport(player,s)
	for k,spot in ipairs(plan.spawns) do
		if species[spot.species] then
			local spark=spawnTrialSpark(player,s,species[spot.species],spot,{trialPlan=true,seed=(k*3.7)%20,heading=(k*1.31)%(math.pi*2)})
			if spark then spark.trialSlot=k end
		end
	end
	feedback(player,"Round",string.format("DAILY STAMPEDE! Same course for everyone today • %ds",Trial.RunSeconds),nil,nil,{trial=true,cycleStart=true})
	hintOnce(player,s,"trial","DAILY STAMPEDE: one fair course for everyone today • upgrades and perks don't count • RETRY anytime")
	analytics.custom(player,"daily_stampede_start",1)
	send(player,s)
end
leaveTrial=function(player,s)
	if s.mode~="trial" then send(player,s); return end
	clearTrial(player.UserId); clearPersonal(player,s)
	-- Trial catches never pay glow, so dropping an unbanked trial parade loses nothing saved.
	s.carry={}; s.carryTraits={}; parade(player,s)
	s.mode=nil; s.trial=nil
	s.biome=s.trialReturnBiome or 1; s.challengeBiome=s.biome; s.trialReturnBiome=nil
	s.stats=statsFor(s)
	feedback(player,"Hint","Back to the stampede!")
	startNow(player,s)
end
settleTrial=function(player,s,now)
	if s.phase~="Playing" or roundPlaying(s,now) then return false end
	local tr=s.trial
	if not tr then return false end
	clearTrial(player.UserId); clearPersonal(player,s)
	local forfeited=Challenge.buzzer(s.challenge,now)
	bank(player,s,true)
	Challenge.finish(s.challenge,now)
	local summary=Challenge.snapshot(s.challenge,now)
	local score=math.floor(summary.score)
	local profile=s.profile
	local day=tr.day
	local catches=s.roundCatches or 0
	local rankBefore=Progression.rank(profile.xp)
	-- Shared pure settlement (Trial.settle): once-per-day reward, capped XP, today's best.
	local settled=Trial.settle(profile,day,score,catches,summary.checkpoints,os.time())
	local completed,improved,glow,xp=settled.completed,settled.improved,settled.glow,settled.xp
	if glow>0 then economy(player,s,"source",glow,"daily_stampede") end
	local rankAfter=Progression.rank(profile.xp)
	local eligible=settled.valid and completed and score>0 and tr.rejections<=TRIAL_REJECTION_LIMIT
	if eligible and improved then
		dailyDirty=true
		task.spawn(function() leaderboard.submitDaily(player.UserId,day,score) end)
	end
	s.lastResult={trial=true,score=score,medal=Trial.medal(score),best=settled.best,improved=improved,xp=xp,glow=glow,
		runsToday=settled.runsToday,xpRunsLeft=settled.xpRunsLeft,day=day,catches=catches,
		buzzer=forfeited,rankBefore=rankBefore,rankAfter=rankAfter,unlocks=Progression.unlocksBetween(rankBefore,rankAfter),
		achievements={},titles={},full=true,incomplete=not completed,boardEligible=eligible,bestChain=summary.bestChain,
		reason=if not completed then string.format("Catch %d+ Sparks to finish a run",Cycle.CompletionCatches)
			elseif not eligible then "This run can't go on the board (movement corrections)" else nil}
	s.phase="Results"; s.resultsUntil=nil; s.settledCycle=nil
	s.newPersonalBest=improved; s.newArenaBest=false
	Lifecycle.markDirty(s)
	metric(player,s,"first_daily_stampede")
	-- Score bucket (500s) keeps the event cheap and comparable across days.
	analytics.custom(player,"trial_run",math.floor(score/500)*500)
	if rankAfter>rankBefore then analytics.progression(player,"Rank",rankAfter,"Rank "..rankAfter) end
	if rankAfter>rankBefore then feedback(player,"Quest","RANK UP! Rank "..rankAfter) end
	feedback(player,"Results",if not completed then s.lastResult.reason
		else string.format("DAILY STAMPEDE • %d • %s%s",score,Trial.medal(score),if improved then " • NEW BEST TODAY!" else ""),
		nil,nil,{trial=true})
	send(player,s)
	return true
end
-- Personal encounter schedule from trial elapsed time (golden, run, gate warning).
local function updateTrial(player,s,now)
	local tr=s.trial
	if s.mode~="trial" or not tr or not scoredRound(s,now) then return end
	local sch=Trial.schedule(now-s.started,tr.plan)
	if sch.golden and not tr.goldenSpawned then
		tr.goldenSpawned=true
		local spot=Trial.respawn(tr.plan,999)
		if spot and species[spot.species] then
			spawnTrialSpark(player,s,species[spot.species],spot,{golden=true,expiresAt=s.endsAt,seed=7,heading=0})
			feedback(player,"Event","GOLDEN SPARK! Catch it for +250 style")
		end
	end
	if tr.plan.encounter=="stampede" then
		if sch.runWarning and not tr.runWarned then
			tr.runWarned=true; feedback(player,"Event","STAMPEDE RUN in 3s • get beside the lane")
		end
		if sch.runActive and not tr.runSpawned then
			tr.runSpawned=true
			local lane=Encounters.Runs[1]
			local origin=world.arenas[TRIAL_ARENA].origin
			local from=origin+Vector3.new(lane.from.x,2.2,lane.from.z)
			local to=origin+Vector3.new(lane.to.x,2.2,lane.to.z)
			local direction=(to-from).Unit
			local side=Vector3.new(-direction.Z,0,direction.X)
			local speedRun=Encounters.runSpeed()
			for n=1,Encounters.RunCount do
				local lag=(n-1)*2.2
				spawnTrialSpark(player,s,runnerSpecies[tr.plan.biome] or species.ziptail,nil,{position=from-direction*lag+side*((n%3)-1)*2.4,seed=n,
					runner={direction=direction,speed=speedRun,untilT=now+(to-from).Magnitude/speedRun+lag/speedRun+0.2}})
			end
			feedback(player,"Event","STAMPEDE RUN! Dash through the lane")
		end
	elseif tr.plan.encounter=="starfall" then
		-- Personal Starfall: the shared choreography shifted 30 s earlier, own Sparks only.
		local fall=Encounters.starfall(now-s.started+30,3)
		tr.starfall=tr.starfall or {}
		if fall.warning and not tr.starfallWarned then
			tr.starfallWarned=true; feedback(player,"Event","AURORA STARFALL! Stars daze nearby Sparks • catch them for STARSTRUCK")
		end
		stepStarfall(tr.starfall,fall,TRIAL_ARENA,player.UserId,tr.rng,now,function(position,dazed)
			feedback(player,"Starfall",if dazed>0 then string.format("STARFALL! %d Spark%s dazed",dazed,if dazed==1 then "" else "s") else "STARFALL!",nil,position,{dazed=dazed})
		end)
	elseif not tr.gateWarned and trialGate(s,now).visible then
		tr.gateWarned=true; feedback(player,"Event","SPARK GATE! Chase Sparks so they flee THROUGH the ring")
	end
end
-- END DAILY STAMPEDE
-- Creatures are server DATA only (WP-06): no Instances. Clients build models
-- from HerdNet v2 packets (CreatureKit). Data-driven arenas spawn pods through
-- Habitat; Herd steps each species' state machine at the 10 Hz heartbeat.
local herdCtx={} -- [biome]={habitat,blockers,boundary,clampInside,def}
local function makeCreature(biome,def,x,z,extras)
	extras=extras or {}
	nextCreatureId+=1
	local arena=world.arenas[biome]
	local c={id=nextCreatureId,def=def,biome=biome,x=x,z=z,heading=extras.heading or random:NextNumber(0,math.pi*2),
		state=if def.behavior=="percher" then "perched" else "graze",stateAt=arenaClock(),height=0,catchable=true,speed=0,
		home=extras.home or {x=x,z=z,r=6},podId=extras.podId,flock=extras.flock,slot=extras.slot,perches=extras.perches,
		seed=random:NextNumber(0,20),claimed=false,history={},golden=extras.golden==true,extra=extras.extra==true,
		starter=extras.starterOwner~=nil,starterOwner=extras.starterOwner,expiresAt=extras.expiresAt,
		behavior=extras.behavior,feedUntil=extras.feedUntil,behaviorAfter=extras.behaviorAfter,
		route=extras.route,routeSpeed=extras.routeSpeed,lane=extras.lane,lag=extras.lag,event=extras.event,
		kit=extras.kit,wrapsNeed=extras.wrapsNeed}
	-- Hype release: earned rarity/size/mutation, rolled by the server (starters are plain).
	c.traits=if extras.starterOwner or extras.plain then Traits.PLAIN else Traits.roll(traitNext,extras.traitMode or stormModes[biome])
	if extras.traits then c.traits=Traits.clean(extras.traits) end
	c.rarityFlee=Traits.RARITIES[c.traits.r].flee
	-- Wariness (D1): wild Sparks notice, edge away and (Rare+) dart; starters stay easy.
	if not extras.starterOwner then c.wary=c.traits.r end
	c.position=arena.origin+Vector3.new(x,GroundMap.height(arena.ground,x,z),z)
	-- Legendary+ (C2): periodic show-off poses and an arrival announcement.
	local tier=Collection.tier(c.traits.r)
	if tier.pose then c.poseFor=tier.poseFor or 1.4; c.poseNext=arenaClock()+Collection.poseOffset(c.traits.r,c.seed) end
	if tier.announce and not c.starterOwner and not c.trialOwner then Desire.queueSpawn(c,tier.announce) end
	herd[c.id]=c
	return c
end
-- Legacy entry point (trial, scatter) kept for compatibility: data-only creature.
spawnCreature=function(biome,_index,starterPlayer,options)
	options=options or {}
	local arena=world.arenas[biome]
	local def=DesignCreatures.byId[(options.def and options.def.id) or "pip"] or DesignCreatures.byId.pip
	local position=options.position or arena.origin
	local c=makeCreature(biome,def,position.X-arena.origin.X,position.Z-arena.origin.Z,{
		golden=options.golden,extra=true,expiresAt=options.expiresAt,starterOwner=starterPlayer and starterPlayer.UserId})
	c.trialOwner=options.trialOwner; c.trialPlan=options.trialPlan==true
	if c.trialOwner then c.wary=nil end -- Daily Stampede stays a fixed, fair course
	return c
end
-- Starter Pips (existing finite allowance): a private trio on the south lawn,
-- owner-only (other clients never receive them), tethered near home.
issueStarters=function(player,s)
	local allowance=Rules.issueStarters(s,s.profile.totalBanked)
	s.starterRemaining=allowance
	local def=DesignCreatures.byId.pip
	for index=1,allowance do
		local a=index*2.1
		makeCreature(s.biome,def,STARTER_HOME.x+math.cos(a)*2.2,STARTER_HOME.z+math.sin(a)*2.2,{starterOwner=player.UserId,
			home={x=STARTER_HOME.x,z=STARTER_HOME.z,r=3},podId="starter:"..player.UserId})
	end
end
for biome,arena in ipairs(world.arenas) do
	if arena.dataDriven and biome<=SHARED_ARENAS then
		local boundary,clampInside=Herd.boundsTools(arena.def.fieldBounds or arena.bounds)
		local ctx={def=arena.def,blockers=arena.obstacles,boundary=boundary,clampInside=clampInside,
			habitat=Habitat.new(arena.def,DesignCreatures,DesignTuning.density,biome*7919)}
		herdCtx[biome]=ctx
		Habitat.seed(ctx.habitat,arenaClock(),function(def,x,z,extras) return makeCreature(biome,def,x,z,extras) end)
	end
end

-- Bump (D2): dashing into another player knocks them back and cuts their open
-- ribbon. Clean, not spammy: it rides on the dash (charges + cooldown), a player
-- who also dashed in the last 0.35 s BLOCKS it (a clash, both bounce, nothing
-- cut), a bumped player is immune for 3 s, and each pair has an 8 s cooldown.
-- Bumps off (setting), new players (< 3 banks) and Daily Stampede are exempt.
-- The bumped player gets a dash charge back (a fair chance to answer).
local BUMP={reach=7,width=3.2,push=9,immune=3,pair=8,clash=0.35}
local function bumpable(s)
	return s.ready and s.mode~="trial" and s.profile and s.profile.settings.bumps~=false and (s.profile.totalBanked or 0)>=3
end
tryBump=function(player,s,root,dir,now)
	if not bumpable(s) then return end
	local best,bestAlong=nil,math.huge
	for other,o in pairs(sessions) do
		if other~=player and o.biome==s.biome and bumpable(o) and other.Parent==Players and now>=(o.bumpImmuneUntil or 0)
			and now>=((s.bumpPairs or {})[other.UserId] or 0) and roundPlaying(o,now) then
			local oroot=rootOf(other)
			if oroot then
				local rel=oroot.Position-root.Position
				local along=rel.X*dir.X+rel.Z*dir.Z
				local side=math.abs(rel.X*(-dir.Z)+rel.Z*dir.X)
				if along>0 and along<BUMP.reach and side<BUMP.width and math.abs(rel.Y)<5 and along<bestAlong then best,bestAlong=other,along end
			end
		end
	end
	if not best then return end
	local o=sessions[best]
	s.bumpPairs=s.bumpPairs or {}; s.bumpPairs[best.UserId]=now+BUMP.pair
	local function knock(target,ts,d,strength)
		-- The target's own client applies the impulse (it owns its character);
		-- the server grants the matching movement budget like a dash.
		if ts.motion then ts.motion.dashStarted=now; ts.motion.dashUntil=now+0.6 end
		Feedback:FireClient(target,{kind="Bumped",text="",extra={dir=Vector3.new(d.X,0,d.Z),strength=strength}})
	end
	if o.lastDashAt and now-o.lastDashAt<=BUMP.clash then
		knock(best,o,dir,BUMP.push*0.5); knock(player,s,-dir,BUMP.push*0.5)
		feedback(player,"Hint","CLASH! Blocked"); feedback(best,"Hint","CLASH! You blocked "..player.DisplayName)
		analytics.custom(player,"bump_clash",1)
		return
	end
	o.bumpImmuneUntil=now+BUMP.immune
	knock(best,o,dir,BUMP.push)
	if o.loop then LoopService.reset(loops,o.loop,now); Feedback:FireClient(best,{kind="RibbonCut",text="",extra={}}) end
	if o.dash then o.dash.charges=math.min(o.dash.max or o.dash.charges+1,o.dash.charges+1) end
	feedback(best,"Hint","BUMPED by "..player.DisplayName.."! +1 dash to get back at it")
	feedback(player,"Hint","BUMP! You knocked "..best.DisplayName)
	analytics.custom(player,"bump",1)
	send(best,o)
end
-- BEGIN CATCH TRANSACTIONS (extracted by tests/test_spark_gameplay_integration.py)
local function sessionFor(userId)
	for other,session in pairs(sessions) do if other.UserId==userId then return other,session end end
	return nil,nil
end
-- Atomic take for one creature inside a validated loop (WP-04). Ownership moves
-- before any effect or callback. Kept creatures join the parade; overflow ones
-- score at half value (Loop.scoreLoop) and are released (respawn as normal).
local function take(player,s,creature,kept)
	creature.claimed=true
	s.roundCatches=(s.roundCatches or 0)+1; s.active=true
	if creature.starterOwner then s.starterRemaining=math.max(0,(s.starterRemaining or 0)-1) end
	if kept then
		Desire.luck(player,s,creature)
		table.insert(s.carry,if creature.golden then "*"..creature.def.id else creature.def.id)
		s.carryTraits=s.carryTraits or {}
		table.insert(s.carryTraits,Traits.encode(creature.def.id,creature.traits,creature.golden))
		Desire.onKeep(player,s,creature)
	end
	creature.gone=true
	herd[creature.id]=nil
	metric(player,s,"first_catch")
	-- Pod creatures respawn through Habitat once their whole pod is gone.
end
-- Recently caught creatures stay resolvable for 1 s so a second, simultaneous loop
-- over the same creature earns its owner an ASSIST instead of nothing.
local recentCatches={}
local function creditContest(otherPlayer,session,now,position)
	if not session.ready or not session.challenge or not scoredRound(session,now) then return end
	local ok,points=Challenge.award(session.challenge,now,"contest")
	if ok then feedback(otherPlayer,"Assist",string.format("ASSIST! +%d style • teamwork",points),nil,position,{tags={"ASSIST"},points=points}) end
end
-- BEGIN ZONE EVENT REWARDS (2026-12-14). Legends: every player whose loop went round
-- the whole body is a contributor; on the last wrap each gets an album stamp, a
-- Legend Token, round points for their wrap share (min 50 %) and the Legend in
-- their pen. Golden Runaway: every contributor receives the catch (events.json).
Zone.LEGEND_BY_BIOME={}
for _,def in ipairs(DesignCreatures.legends) do Zone.LEGEND_BY_BIOME[def.biome]=def end
function Zone.arenaSessions(biome)
	local list={}
	for other,session in pairs(sessions) do
		if session.ready and session.biome==biome and session.mode~="trial" and other.Parent==Players then
			table.insert(list,{player=other,s=session})
		end
	end
	return list
end
function Zone.tellArena(biome,kind,text,extra)
	for _,entry in ipairs(Zone.arenaSessions(biome)) do feedback(entry.player,kind,text,nil,extra and extra.position,extra) end
end
-- An income gift: seconds of the player's current rate, with a floor (codes use
-- the same shape). Server-computed; logged as a Cash source.
function Zone.incomeGift(player,s,seconds,floor,sku)
	local amount=Tycoon.addCash(s.profile.tycoon,math.max(floor,math.floor(incomeRate(player,s)*seconds)))
	if amount>0 then cashFlow(player,s,"source",amount,sku) end
	return amount
end
function Zone.legendWrapped(c,player,herdNow)
	local def=c.def
	local reaction=Legends.onWrap(c,herdNow)
	if reaction=="pips" then
		-- The Grandbloom shakes loose three Pips (extra Sparks, under the event cap).
		local live=0
		for _,o in pairs(herd) do if o.biome==c.biome and not o.claimed and not o.starterOwner then live+=1 end end
		local room=math.max(0,DesignTuning.density.eventLiveCapPerArena-live)
		for i=1,math.min(Legends.K.grandbloom.releasePips,room) do
			local a=i*math.pi*2/3+herdNow
			local x,z=c.x+math.cos(a)*6,c.z+math.sin(a)*6
			makeCreature(c.biome,DesignCreatures.byId.pip,x,z,{extra=true,event="legend",home={x=x,z=z,r=5},expiresAt=herdNow+30})
		end
	end
	Zone.tellArena(c.biome,"Event",string.format("%s WRAP %d/%d! %s",string.upper(def.name),c.wrapCount,c.wrapsNeed,
		if reaction=="slow" then "It's slowing - wrap it again!" elseif reaction=="blink" then "It blinked to the next marker!"
		elseif reaction=="pips" then "Pips tumbled out!" else "Keep wrapping!"),
		{event="legend",legend=def.id,wrap=c.wrapCount,need=c.wrapsNeed,by=player.DisplayName,reaction=reaction})
end
function Zone.legendCaught(c,now)
	c.claimed=true; c.gone=true; c.legendCaught=true; herd[c.id]=nil
	local def=c.def
	local total=0
	for _,n in pairs(c.legendWraps) do total+=n end
	local entry=Traits.encode(def.id,{r=ZoneEvents.LegendPenRarity,s=2,m=1},false)
	local names={}
	for userId,mine in pairs(c.legendWraps) do
		local other,session=sessionFor(userId)
		if other and session.ready and session.profile and session.mode~="trial" then
			table.insert(names,other.DisplayName)
			local ev=session.profile.events
			ev.legends[def.id]=(ev.legends[def.id] or 0)+1
			ev.tokens[def.id]=(ev.tokens[def.id] or 0)+1
			ev.met=true
			local applied=0
			if session.challenge and scoredRound(session,now) then
				local _,points=Challenge.bonus(session.challenge,now,ZoneEvents.legendShare(def.value,mine,total),"legend")
				applied=points
			end
			local t=session.profile.tycoon
			local deposit=Tycoon.deposit(t,TYCOON_CATALOG,{entry},t.slots+Shop.effects(session.passes).slots,Desire.depositOpts(session))
			session.incomeDirty=true; session.penDirty=true
			if deposit.soldCash>0 then cashFlow(other,session,"source",deposit.soldCash,"sell") end
			Lifecycle.markDirty(session)
			analytics.custom(other,"legend_catch",1)
			local tokens=ev.tokens[def.id]
			local need=ZoneEvents.LegendTokensForTrail
			local trail=Progression.TrailById[ZoneEvents.LegendTrail[def.id] or ""]
			feedback(other,"Legend",string.format("%s CAUGHT! +%d • it joins your pen • Token %d/%d",string.upper(def.name),applied,
				math.min(tokens,need),need),def,c.position,
				{legend=def.id,name=def.name,points=applied,wraps=mine,total=total,tokens=tokens,need=need,stamps=ev.legends[def.id],
					placed=deposit.placed+deposit.replaced>0,rate=Tycoon.rateOf(TYCOON_CATALOG,entry),
					trail=if trail and tokens==need then trail.name else nil})
			send(other,session)
		end
	end
	table.sort(names)
	Zone.tellArena(c.biome,"Event",string.format("%s CAUGHT by %s!",string.upper(def.name),table.concat(names,", ")),
		{event="legend",legend=def.id,caught=true,position=c.position})
end
-- END ZONE EVENT REWARDS
-- Candidate creatures for a player's loop: same arena, unclaimed, owner rules.
local function loopCandidates(player,s)
	local list,byId={},{}
	for _,c in pairs(herd) do
		if c.history and #c.history>0 and not c.claimed then
			local allowed=Rules.canCapture({phase="Playing",ready=s.ready,carry=0,biome=s.biome,userId=player.UserId,
				totalBanked=s.profile.totalBanked,position={x=0,y=0,z=0},suspiciousUntil=0,mode=s.mode},
				{claimed=c.claimed,biome=c.biome,starterOwner=c.starterOwner,trialOwner=c.trialOwner,position={x=0,y=0,z=0}},
				os.clock(),1,1,"loop")
			if allowed then table.insert(list,{id=c.id,history=c.history}); byId[c.id]=c end
		end
	end
	return list,byId
end
-- A validated loop: resolve, claim atomically in pop order, score once.
local function handleLoop(player,s,claim,now,serverArea)
	local herdNow=arenaClock()
	local candidates,byId=loopCandidates(player,s)
	local caught,escaped=LoopService.resolve(loops,claim,candidates,herdNow)
	local origin=world.arenas[s.biome].origin
	local cx,cz=Loop.centroid(claim.poly)
	local centroid=origin+Vector3.new(cx,GroundMap.height(world.arenas[s.biome].ground,cx,cz)+3,cz)
	-- Contest: a creature another player caught in the last second, inside this ring.
	local contested=LoopService.contested(loops,recentCatches,claim,player.UserId,s.biome,now,herdNow)
	local room=math.max(0,capacity(s)-#s.carry)
	local catches,result,species,info={},{},{},{}
	local wraps={}
	local ringClaim=false
	for _,id in ipairs(caught) do
		local c=byId[id]
		-- The First Spark: a valid loop round it at a rest claims a ring; claims within
		-- 0.15 s compete in the photo finish (resolved in stepEvents). Never carried.
		if c and c.firstSpark then
			local fs=Zone.firstSparks[c.biome]
			if fs and fs.course and ZoneEvents.claimRing(fs.course,player.UserId,serverArea,now) then ringClaim=true end
			continue
		end
		-- Legends: one shared wrap per loop that goes round the whole body (server
		-- area >= its footprint); no lapse inside the window; never carried.
		if c and not c.claimed and c.legend then
			if Legends.wrapLargeEnough(c.legend,serverArea) then
				c.wrapCount=(c.wrapCount or 0)+1
				c.legendWraps[player.UserId]=(c.legendWraps[player.UserId] or 0)+1
				table.insert(wraps,{creatureId=c.id,count=c.wrapCount,need=c.wrapsNeed,legend=c.legend})
				if c.wrapCount>=c.wrapsNeed then Zone.legendCaught(c,now) else Zone.legendWrapped(c,player,herdNow) end
			else
				feedback(player,"Hint","Too small! Loop around the WHOLE "..c.def.name)
			end
			continue
		end
		-- Golden Runaway (Build 2): a multi-wrap creature gains a shared wrap instead of
		-- being caught until the last wrap; wraps lapse after 8 s without another.
		if c and not c.claimed and c.wrapsNeed then
			if now>(c.wrapUntil or 0) then c.wrapCount=0; c.contributors={} end
			c.wrapCount=(c.wrapCount or 0)+1; c.wrapUntil=now+8
			c.contributors=c.contributors or {}; c.contributors[player.UserId]=true
			table.insert(wraps,{creatureId=c.id,count=c.wrapCount,need=c.wrapsNeed})
			if c.wrapCount<c.wrapsNeed then
				if Herd.onWrap(c,herdNow,cx,cz) then
					-- The rear, charge and winded stand (~5 s) don't eat into the 8 s window:
					-- a charge that ends against a wall leaves no room to loop it until it
					-- walks back out, and a solo player must still get the next wrap in.
					local K=Herd.K
					c.wrapUntil=now+8+K.rearSeconds+K.chargeDistance/K.chargeSpeed+K.windedSeconds
					hintOnce(player,s,"antlume_charge","ANTLUME REARS! Dodge the charge, then loop it again while it's WINDED")
				end
				continue
			end
		end
		if c and not c.claimed then
			table.insert(info,{creature=c,kept=#info<room})
			table.insert(catches,{captureId=c.id,value=c.def.value*(if c.golden then 3 else 1),signature=c.def.signature,species=c.def.id,
				golden=c.golden==true,dazed=c.dazedUntil~=nil and herdNow<c.dazedUntil,starter=c.starterOwner~=nil})
			species[c.def.id]=true
		end
	end
	local speciesCount=0; for _ in pairs(species) do speciesCount+=1 end
	local soloTight=if #info==1 then (DesignCreatures.byId[info[1].creature.def.id] or {}).soloTightArea else nil
	local tight=#info>0 and Loop.isTight(#info,serverArea,LOOP_T,soloTight)
	local snap=LoopService.snap(loops,s.lastDashAt,claim)
	local finale=scoredRound(s,now) and s.endsAt-now<=Cycle.FinaleSeconds
	local bloomIds=bloomSets[s.biome]
	local style=if #info==8 and bloomIds and (function()
		for _,entry in ipairs(info) do if not bloomIds[entry.creature.id] then return false end end
		return true end)() then 40 else 0
	local ok
	ok,result=Challenge.loop(s.challenge,now,{catches=catches,snap=snap,tight=tight,pinch=false,
		speciesCount=speciesCount,finale=finale,carried=#s.carry,style=style})
	if not ok then
		s.exploit.loopRejected=(s.exploit.loopRejected or 0)+1
		feedback(player,"Loop","",nil,centroid,{id=claim.id,caught={},escaped={},points=0,techs={},overflow=0,rejected=true})
		return
	end
	local caughtOut={}
	for index,entry in ipairs(info) do
		local c=entry.creature
		recentCatches[c.id]={by=player.UserId,at=now,biome=c.biome,history=c.history}
		table.insert(caughtOut,{creatureId=c.id,species=c.def.id,golden=c.golden==true,kept=entry.kept})
		take(player,s,c,entry.kept)
		local hit=result.perCatch[index] and result.perCatch[index].signatureHit
		if hit and s.mode~="trial" then
			local star=Progression.recordSignature(s.profile,c.def.id)
			Lifecycle.markDirty(s)
			if star then
				feedback(player,"Quest",string.format("★ %s SIGNATURE STAR %d!",string.upper(c.def.name),star),c.def,centroid,{signatureStar=star})
			end
		end
	end
	if #info>0 then
		metric(player,s,"first_loop_catch")
		s.lastLoopSize=#info
		s.bestLoopSize=math.max(s.bestLoopSize or 0,#info)
	end
	if #info>0 then
		local frozen,bolted=0,false
		for _,reaction in ipairs(Herd.onCaptured(info,herdCtx[s.biome],herdNow)) do
			if reaction.kind=="freeze" then frozen+=1 else bolted=true end
		end
		if frozen>0 then feedback(player,"Hint","You caught the leader! The court is CONFUSED - loop the rest")
		elseif bolted then feedback(player,"Hint","The CROWNLET LEADER bolts! Its court is scattering") end
	end
	-- Two loops over one creature: the first validated claim caught it; this
	-- (second) claimant ringed it too and earns an ASSIST instead of nothing.
	if contested then creditContest(player,s,now,centroid) end
	parade(player,s)
	if #info>0 and #info>=8 then
		for other,session in pairs(sessions) do
			if other~=player and session.ready and session.biome==s.biome then
				feedback(other,"Event",player.DisplayName.." netted a STAMPEDE! ("..#info..")")
			end
		end
	end
	local escapedSpecies={}
	for _,id in ipairs(escaped) do local c=byId[id]; if c then table.insert(escapedSpecies,c.def.id) end end
	-- Golden: every other contributor receives the catch (events.json golden_runaway):
	-- the same golden Spark joins their parade (room permitting) plus the assist.
	for _,entry in ipairs(info) do
		local c=entry.creature
		if c.golden and c.contributors then
			for userId in pairs(c.contributors) do
				if userId~=player.UserId then
					local other,session=sessionFor(userId)
					if other and session.ready and session.biome==s.biome and session.challenge and scoredRound(session,now) then
						local copied=#session.carry<capacity(session)
						if copied then
							table.insert(session.carry,"*"..c.def.id)
							session.carryTraits=session.carryTraits or {}
							table.insert(session.carryTraits,Traits.encode(c.def.id,c.traits,true))
							parade(other,session)
						end
						local _,points=Challenge.award(session.challenge,now,"assist")
						feedback(other,"Assist",if copied then string.format("GOLDEN SHARED! It's in your parade - bank it! +%d",points)
							else string.format("GOLDEN SHARED! +%d (parade full)",points),nil,centroid,{tags={"GOLDEN"},points=points,golden=copied})
						send(other,session)
					end
				end
			end
			for other,session in pairs(sessions) do
				if session.ready and session.biome==s.biome then
					feedback(other,"Event",player.DisplayName.." caught the GOLDEN SPARK!",nil,nil,{event="golden_runaway",caught=true})
				end
			end
		end
	end
	local goldenWrap=nil
	for _,w in ipairs(wraps) do if not w.legend then goldenWrap=w; break end end
	if goldenWrap and #info==0 then
		for other,session in pairs(sessions) do
			if session.ready and session.biome==s.biome then
				feedback(other,"Event",string.format("GOLDEN WRAP %d/%d! Ring it again!",goldenWrap.count,goldenWrap.need),nil,nil,
					{event="golden_runaway",wrap=goldenWrap.count,need=goldenWrap.need})
			end
		end
	end
	feedback(player,"Loop","",nil,centroid,{id=claim.id,caught=caughtOut,escaped=escaped,escapedSpecies=escapedSpecies,wraps=wraps,ring=ringClaim,points=result.points,
		techs=result.techs,chain=result.links,multiplier=result.multiplier,overflow=result.overflow,size=#info,style=result.style})
	send(player,s)
end
-- A zap or sweep hit: chain and carried bonus end, catching pauses briefly and
-- up to N carried Sparks scatter back into the arena (recatchable by anyone).
-- Saved glow, album and banked score are never touched.
local function scatter(player,s,count,at,spots)
	if #s.carry==0 or count<=0 then return 0 end
	local removed={}
	for _=1,math.min(count,#s.carry) do table.insert(removed,table.remove(s.carry)); if s.carryTraits then table.remove(s.carryTraits) end end
	local bases={}
	for _,entry in ipairs(removed) do table.insert(bases,creatureBase(entry)) end
	Challenge.scatter(s.challenge,os.clock(),bases)
	parade(player,s)
	local arena=world.arenas[s.biome]
	for index,entry in ipairs(removed) do
		local golden=string.sub(entry,1,1)=="*"
		local def=species[if golden then string.sub(entry,2) else entry]
		if def then
			local safe
			if spots and spots[index] then
				-- Risk (chasm fall): explicit spill spots on the rim, chosen by Risk.spill.
				safe={x=spots[index].x,z=spots[index].z}
			else
				local angle=random:NextNumber(0,math.pi*2)
				local distance=random:NextNumber(6,10)
				local rel=(at-arena.origin)+Vector3.new(math.cos(angle)*distance,0,math.sin(angle)*distance)
				local flat=Vector3.new(rel.X,0,rel.Z)
				if flat.Magnitude>44 then flat=flat.Unit*44 end
				safe=Rules.outsideBank({x=flat.X,y=0,z=flat.Z},{x=0,y=0,z=44})
				-- A scattered Spark never rests over a chasm: lifted onto its safe rim.
				if arena.def and Zone.Risk then safe.x,safe.z=Zone.Risk.safeSpot(arena.def,safe.x,safe.z) end
			end
			-- Scattered extras always expire so unattended arenas never accumulate them.
			local spark=spawnCreature(s.biome,nil,nil,{def=def,golden=golden,extra=true,
				trialOwner=if s.mode=="trial" then player.UserId else nil,
				position=arena.origin+Vector3.new(safe.x,2.2,safe.z),expiresAt=os.clock()+(if golden then 20 else 30)})
			if spark then spark.scattered=true end
		end
	end
	return #removed
end
local function hit(player,s,now,position,label)
	local _,lost=Challenge.miss(s.challenge,now,"zap")
	s.hazardUntil=now+.8; s.zapImmuneUntil=now+1.5
	local scattered=scatter(player,s,stats(s).zapScatter,position)
	feedback(player,"Zap",string.format("%s! %d bonus lost%s • Recatch them!",label,lost,
		if scattered>0 then " • "..scattered.." Sparks scattered" else ""),nil,position,{lost=lost,scattered=scattered,tags={label}})
	send(player,s)
end
clearPersonal=function(_player,s)
	if s.statics then for _,static in pairs(s.statics) do if static.model then static.model:Destroy() end end end
	s.statics={}; s.staticCount=0; s.staticNext=0; s.staticSerial=s.staticSerial or 0
end
-- Personal statics: only the owner can be zapped by, or pop, their statics.
local function updateStatics(player,s,root,now,step)
	if not s.statics then clearPersonal(player,s) end
	local origin=world.arenas[s.biome].origin
	local st=stats(s)
	local eligible
	if s.mode=="trial" then
		eligible=scoredRound(s,now) and s.trial~=nil and Trial.schedule(now-s.started,s.trial.plan).staticsActive
	else
		eligible=scoredRound(s,now) and staticsAllowed(s) and s.hazardStarted~=nil and s.profile.totalBanked>=3
			and now-s.hazardStarted>=Encounters.staticStart(s.biome)
			-- Weekly Remix "Fizz Festival": statics only for Heat 1+ (and pops pay x2).
			and (currentRemix.staticsMinHeat==nil or (s.roundHeat or 0)>=currentRemix.staticsMinHeat)
	end
	local draw=if s.mode=="trial" and s.trial then s.trial.rng else random
	local rel={x=root.Position.X-origin.X,z=root.Position.Z-origin.Z}
	if eligible and s.staticCount<st.staticCap and now>=s.staticNext then
		for _=1,6 do
			local spot=Encounters.staticSpawn(draw:NextNumber(0,math.pi*2),draw:NextNumber(18,44),rel)
			if spot then
				s.staticSerial+=1
				local model=World.static(staticsFolder,player.UserId)
				model:PivotTo(CFrame.new(origin+Vector3.new(spot.x,3,spot.z)))
				s.statics[s.staticSerial]={id=s.staticSerial,pos=spot,born=now,model=model}
				s.staticCount+=1
				hintOnce(player,s,"static","STATIC PUFF! DASH through it to POP it • touching it zaps your parade")
				break
			end
		end
		s.staticNext=now+st.staticInterval
	end
	local dashing=s.motion~=nil and s.motion.dashUntil~=nil and now<=s.motion.dashUntil+0.05
	for id,static in pairs(s.statics) do
		local remove=not eligible or now-static.born>12
		if not remove then
			static.pos=Encounters.staticStep(static.pos,rel,st.staticSpeed,step)
			local bob=if s.profile.settings.reducedMotion then 0 else math.sin((now-static.born)*3)*0.3
			static.model:PivotTo(CFrame.new(origin+Vector3.new(static.pos.x,3+bob,static.pos.z)))
			local dx,dz=rel.x-static.pos.x,rel.z-static.pos.z
			if dx*dx+dz*dz<=9 and math.abs(root.Position.Y-(origin.Y+3))<6 then
				remove=true
				local position=origin+Vector3.new(static.pos.x,3,static.pos.z)
				if dashing then
					local ok,points=Challenge.award(s.challenge,now,"pop")
					if ok then feedback(player,"Pop",string.format("POP! +%d style • chain refreshed",points),nil,position,{tags={"POP"},points=points}) end
				elseif now>=(s.zapImmuneUntil or 0) then
					hit(player,s,now,position,"ZAP")
				end
			end
		end
		if remove then static.model:Destroy(); s.statics[id]=nil; s.staticCount-=1 end
	end
end
-- END CATCH TRANSACTIONS

local function haltForLease(player,s,status)
	s.ready=false; s.leaseLost=true; s.saveStatus="Reconnect to protect your collection"
	warn("[Spark] progression halted: "..tostring(status))
	feedback(player,"Error","Collection connection lost. Rejoin to continue safely.")
	if player.Parent==Players then player:Kick("Your collection connection expired. Please rejoin; this server will not overwrite another session.") end
end

Action.OnServerEvent:Connect(function(player,action,payload)
	if lifecycle.closing then return end
	local s=sessions[player]
	if not s or type(action)~="string" or #action>24 then return end
	-- Ready/Replay are idempotent phase transitions with their own bucket, so a
	-- catch press in the same instant can never swallow a Replay click.
	local phaseAction=action=="Ready" or action=="Replay" or action=="Play" or action=="SitOut" or action=="Trial"
	local bucket=if phaseAction then action else "request"
	if not Rules.allow(s.transport,bucket,os.clock(),if bucket=="request" then 0.08 else 0.25) then
		s.exploit.rateLimited+=1; return
	end
	if action=="Ready" then
		s.clientReady=true
		if s.ready and s.phase=="Loading" then startNow(player,s) else send(player,s) end
		return
	end
	if not s.ready then return end
	if not Lifecycle.leaseValid(persistence:leaseDeadline(player.UserId),os.time()) then
		haltForLease(player,s,"acknowledged lease expired"); return
	end
	if action=="Replay" or action=="Play" then
		-- Rounds start automatically each cycle; Play clears Sit out.
		s.sitOut=false; s.idleRounds=0
		if s.phase=="SitOut" then startNow(player,s) else send(player,s) end
	elseif action=="Trial" and not DesignTuning.features.trialEnabled then
		-- Daily Stampede is off until WP-15 (its course and board assume capture scoring).
		feedback(player,"Hint","The Daily Stampede returns in a later build"); send(player,s)
	elseif (action=="Upgrade" and not Slice.on("upgrades")) or ((action=="Loadout" or action=="Heat") and not Slice.on("heat_and_perks"))
		or (action=="Biome" and not Slice.on("arena_travel") and payload~=1) then
		-- Checkpoint 1 slice: fixed tuning for everyone; Meadow only.
		feedback(player,"Hint","Not available in this test build"); send(player,s)
	elseif action=="Trial" and type(payload)=="string" and #payload<=8 then
		if payload=="start" or payload=="retry" then startTrial(player,s)
		elseif payload=="leave" then leaveTrial(player,s) end
	elseif action=="SitOut" and s.mode=="trial" then
		send(player,s)
	elseif action=="SitOut" then
		if not s.sitOut then analytics.custom(player,"sit_out",1) end
		s.sitOut=true
		if s.phase=="Warmup" then
			clearPersonal(player,s); if #s.carry>0 then bank(player,s,true) end
			s.phase="SitOut"
		end
		send(player,s)
	elseif action=="Tycoon" and type(payload)=="table" and type(payload.op)=="string" then
		local t=s.profile.tycoon
		local ok,message=false,"Unknown action"
		local op=payload.op
		local before=t.cash
		if op=="slots" then ok,message=Tycoon.buySlots(t)
			if ok then cashFlow(player,s,"sink",before-t.cash,"pen_slots") end
		elseif op=="zone" then
			ok,message=Tycoon.unlockZone(t,t.zone+1)
			if ok then cashFlow(player,s,"sink",before-t.cash,"zone_"..t.zone) end
		elseif op=="rebirth" then
			ok,message=Tycoon.rebirth(t)
			if ok then
				cashFlow(player,s,"sink",before,"rebirth")
				-- Zones reset with a rebirth: head home to the Meadow at the round's end.
				if s.biome>t.zone then s.pendingBiome=1 end
			end
			if ok then analytics.progression(player,"Rebirth",t.rebirths,"Rebirth "..t.rebirths) end
		elseif op=="gift" then
			local added
			ok,message,added=Tycoon.claimGift(t,math.floor(os.time()/86400),incomeRate(player,s))
			if ok then cashFlow(player,s,"source",added,"daily_gift") end
		elseif op=="code" and type(payload.code)=="string" and #payload.code<=24 then
			local added
			ok,message,added=Tycoon.redeem(t,payload.code,Config.Codes or {},incomeRate(player,s),os.time())
			if ok then cashFlow(player,s,"source",added,"code") end
		elseif op=="buddy" and type(payload.entry)=="string" and #payload.entry<=40 then
			-- Buddies (C2): pick from your own pen; slots come from Sparkdex milestones.
			local list
			ok,message,list=Collection.toggleBuddy(t.buddies,t.pen,Desire.rewards(s).buddySlots,payload.entry)
			if ok then t.buddies=list; analytics.custom(player,"buddy_set",#list) end
		end
		if ok then Lifecycle.markDirty(s); s.incomeDirty=true; s.penDirty=true; Desire.dirty(s); applyBuddies(player,s) end
		feedback(player,if ok then "Tycoon" else "Hint",message,nil,nil,{op=op,ok=ok})
		send(player,s)
	elseif action=="Capture" or action=="Bank" then
		-- Removed actions (WP-04): there is no catch button and banking is a
		-- run-through ring. Ignored, not counted as malformed (old clients).
	elseif action=="Loop" then
		local now=os.clock()
		if not roundPlaying(s,now) or now<(s.suspiciousUntil or 0) or not s.loop then
			s.exploit.loopRejected=(s.exploit.loopRejected or 0)+1; return
		end
		local claim,reason=LoopService.receive(loops,s.loop,payload,now,arenaClock())
		if not claim then
			if reason=="malformed" then s.exploit.malformed+=1 else s.exploit.loopRejected=(s.exploit.loopRejected or 0)+1 end
			return
		end
		s.active=true
		metric(player,s,"first_action")
	elseif action=="TestKit" then
		-- Studio-only shortcuts for the owner's pre-release test (F6 cash, F7 storm).
		-- Refused (and counted as malformed) on live servers.
		if not RunService:IsStudio() or type(payload)~="table" then s.exploit.malformed+=1; return end
		local t=s.profile.tycoon
		if payload.op=="cash" then
			local goal=if t.zone<#Tycoon.ZONE_COST then Tycoon.zoneCost(t.zone+1) else Tycoon.rebirthCost(t.rebirths)
			local added=Tycoon.addCash(t,goal)
			s.incomeDirty=true; Lifecycle.markDirty(s)
			feedback(player,"Tycoon","STUDIO TEST: +"..Traits.money(added))
		elseif payload.op=="storm" then
			-- Cycles none -> storm -> mega -> none for this Studio server.
			local nextMode=if stormState.forced==nil then "storm" elseif stormState.forced=="storm" then "mega" else nil
			stormState.forced=nextMode; stormState.forcedUntil=if nextMode then os.time()+(if nextMode=="mega" then 120 else 60) else 0
			stormState.checkedAt=-math.huge
			if nextMode==nil then stormState.mode="ended" end
			feedback(player,"Hint","STUDIO TEST: storm "..tostring(nextMode or "off"))
		elseif payload.op=="zoneLegend" and herdCtx[s.biome] then
			-- F3: this zone's Legend arrives now (40 s), whatever the round count.
			Zone.forceLegend[s.biome]=true
			feedback(player,"Hint","STUDIO TEST: Legend incoming")
		elseif payload.op=="firstSpark" and herdCtx[s.biome] then
			-- F2: this zone's First Spark course starts now (real rewards and daily cap).
			Zone.forceFirstSpark[s.biome]=true
			feedback(player,"Hint","STUDIO TEST: the First Spark starts now")
		elseif payload.op=="legend" and herdCtx[s.biome] then
			-- F4: a Legendary -> Mythic -> Secret Spark 14 studs ahead (expires in 90 s).
			local root=rootOf(player)
			local arena=world.arenas[s.biome]
			if root then
				s.testLegend=((s.testLegend or 4)%7)+1; if s.testLegend<5 then s.testLegend=5 end
				local pool={}
				for _,d in ipairs(DesignCreatures.species) do if (d.biome or 1)==s.biome then table.insert(pool,d) end end
				local def=pool[(s.testLegend-5)%#pool+1]
				local at=root.Position+root.CFrame.LookVector*14-arena.origin
				local c=makeCreature(s.biome,def,at.X,at.Z,{extra=true,expiresAt=arenaClock()+90,traits={r=s.testLegend,s=2,m=1}})
				c.poseNext=arenaClock()+2
				feedback(player,"Hint","STUDIO TEST: "..Traits.RARITIES[s.testLegend].name.." "..(def.name or def.id))
			end
		end
		send(player,s)
	elseif action=="Tune" then
		-- F9 tuning panel: Studio only, session only, clamped to Tuning.Ranges.
		if not RunService:IsStudio() or type(payload)~="table" then s.exploit.malformed+=1; return end
		local R=DesignTuning.Ranges
		local function clamp(v,range) return if type(v)=="number" and v==v then math.clamp(v,range[1],range[2]) else nil end
		local lifetime,snap=clamp(payload.lifetime,R.ribbon.lifetime),clamp(payload.snapRadius,R.ribbon.snapRadius)
		if lifetime then LOOP_T.lifetime=lifetime end
		if snap then LOOP_T.snapRadius=snap end
		local walk=clamp(payload.walkSpeed,R.movement.walkSpeed)
		if walk then
			s.walkOverride=walk
			local _,humanoid=rootOf(player); if humanoid then humanoid.WalkSpeed=walk end
		end
		local dashDistance=clamp(payload.dashDistance,R.dash.distance)
		if dashDistance then s.dashScale=dashDistance/DesignTuning.dash.distance end
	elseif action=="Dash" and roundPlaying(s,os.clock()) then
		-- Client-predicted dash (WP-03): the client already moved its own character
		-- on the input frame. The server never moves it; it grants a movement budget
		-- window if its own charge bucket allows, and records the arrival time for
		-- SNAP. A refused dash simply gets no extra budget (Rules.movement rejects
		-- the surplus distance), and the true charge state goes back with send().
		s.active=true
		local root,humanoid=rootOf(player)
		local now=os.clock()
		if root and humanoid and humanoid.Health>0 and s.motion and (function() s.dash.recharge=stats(s).dashRecharge or s.dash.recharge; return DashBucket.take(s.dash,now) end)() then
			s.motion.dashStarted=now; s.motion.dashUntil=now+DesignTuning.dash.duration+0.12
			s.lastDashAt=now
			-- Boop (01 section 3): creatures within boopRadius of the dash line are shoved
			-- sideways and startled (a Cubloom flock scatters for 3 s).
			local look=humanoid.MoveDirection
			if look.Magnitude<0.1 then look=root.CFrame.LookVector end
			local dir=Vector3.new(look.X,0,look.Z)
			if dir.Magnitude>0.01 and herdCtx[s.biome] then
				dir=dir.Unit
				s.dashDir={x=dir.X,z=dir.Z}
				local origin=world.arenas[s.biome].origin
				local ox,oz=root.Position.X-origin.X,root.Position.Z-origin.Z
				local reach,radius=DesignTuning.dash.distance+2,DesignTuning.dash.boopRadius
				for _,c in pairs(herd) do
					if c.biome==s.biome and not c.claimed and not c.legend and not c.firstSpark and (not c.starterOwner or c.starterOwner==player.UserId) then
						local rx,rz=c.x-ox,c.z-oz
						local along=rx*dir.X+rz*dir.Z
						local side=rx*(-dir.Z)+rz*dir.X
						if along>-2 and along<reach and math.abs(side)<=radius then
							local sign=if side>=0 then 1 else -1
							Herd.boop(c,arenaClock(),-dir.Z*sign,dir.X*sign,dir.X,dir.Z)
						end
					end
				end
			end
			if dir.Magnitude>0.01 then tryBump(player,s,root,dir.Unit,now) end
			metric(player,s,"first_action"); feedback(player,"Dash","WHOOSH!")
		else
			s.exploit.dashRefused=(s.exploit.dashRefused or 0)+1
			send(player,s)
		end
	elseif action=="Upgrade" and type(payload)=="string" and #payload<=20 then
		local ok,message=Profile.buy(s.profile,payload)
		if ok then
			Lifecycle.markDirty(s); if s.mode~="trial" then s.stats=statsFor(s) end; metric(player,s,"first_upgrade")
			local _,h=rootOf(player); if h then h.WalkSpeed=speed(s) end
			economy(player,s,"sink",Config.Upgrades[payload].costs[s.profile.upgrades[payload]],"upgrade_"..payload)
		end
		feedback(player,if ok then "Upgrade" else "Hint",message); send(player,s)
	elseif action=="Quest" and type(payload)=="string" and #payload<=40 then
		local before=s.profile.coins
		local ok,message=Profile.claim(s.profile,payload)
		if ok then Lifecycle.markDirty(s); economy(player,s,"source",s.profile.coins-before,"quest_"..payload) end
		feedback(player,if ok then "Quest" else "Hint",message); send(player,s)
	elseif action=="Settings" and type(payload)=="table" then
		local changed=false
		for _,key in ipairs({"reducedMotion","music","sfx","competition","showOnPodium","holdCatch","highContrast","bumps","camSaved"}) do
			if type(payload[key])=="boolean" and payload[key]~=s.profile.settings[key] then
				s.profile.settings[key]=payload[key]; changed=true
				if payload[key] and (key=="reducedMotion" or key=="holdCatch") then
					analytics.custom(player,if key=="reducedMotion" then "reduced_motion_on" else "hold_catch_on",1)
				end
			end
		end
		for _,key in ipairs({"musicVolume","sfxVolume"}) do
			local value=payload[key]
			if type(value)=="number" and value==value then
				value=math.clamp(math.floor(value*20+0.5)/20,0,1)
				if value~=s.profile.settings[key] then s.profile.settings[key]=value; changed=true end
			end
		end
		-- Saved camera view (2026-12-18): fractions of the player's tilt and zoom ranges.
		for _,key in ipairs({"camTilt","camZoom"}) do
			local value=payload[key]
			if type(value)=="number" and value==value then
				value=math.clamp(math.floor(value*100+0.5)/100,0,1)
				if value~=s.profile.settings[key] then s.profile.settings[key]=value; changed=true end
			end
		end
		if type(payload.uiScale)=="number" then
			for _,allowed in ipairs(Profile.UiScales) do
				if math.abs(payload.uiScale-allowed)<1e-6 and s.profile.settings.uiScale~=allowed then s.profile.settings.uiScale=allowed; changed=true end
			end
		end
		if changed then Lifecycle.markDirty(s) end
		send(player,s)
	elseif action=="ClaimAll" then
		-- Claim-on-results: every completed quest and goal in one validated request.
		local count,total=0,0
		for _,quest in ipairs(Config.Quests) do
			if not s.profile.quests[quest.id] and Profile.questProgress(s.profile,quest)>=quest.target then
				local before=s.profile.coins
				if Profile.claim(s.profile,quest.id) then
					count+=1; total+=s.profile.coins-before
					economy(player,s,"source",s.profile.coins-before,"quest_"..quest.id)
				end
			end
		end
		for _,id in ipairs(Progression.claimable(s.profile)) do
			local ok,_,glow=Progression.claimGoal(s.profile,id)
			if ok then count+=1; total+=glow; economy(player,s,"source",glow,"goal_"..id) end
		end
		if count>0 then
			Lifecycle.markDirty(s)
			feedback(player,"Quest",string.format("CLAIMED %d reward%s • +%d glow",count,if count==1 then "" else "s",total))
		end
		send(player,s)
	elseif action=="Goal" and type(payload)=="string" and #payload<=24 then
		local ok,message,glow=Progression.claimGoal(s.profile,payload)
		if ok then Lifecycle.markDirty(s); economy(player,s,"source",glow,"goal_"..payload) end
		feedback(player,if ok then "Quest" else "Hint",message); send(player,s)
	elseif action=="Style" and type(payload)=="table" and type(payload.category)=="string" and type(payload.id)=="string"
		and #payload.category<=12 and #payload.id<=24 then
		local ok,message,price=Cosmetics.equip(s.profile,payload.category,payload.id)
		if ok then
			-- Rank titles and achievement titles are exclusive: one tag text at a time.
			-- (equipping a rank title, or "No title", clears an achievement title too)
			if payload.category=="title" then s.profile.style.title="" end
			Lifecycle.markDirty(s); applyStyle(player,s)
			if price and price>0 then economy(player,s,"sink",price,"cosmetic_"..payload.id) end
		end
		feedback(player,if ok then "Upgrade" else "Hint",message); send(player,s)
	elseif action=="Reroll" and type(payload)=="string" and #payload<=24 then
		local ok,message=Progression.rerollGoal(s.profile,payload)
		if ok then Lifecycle.markDirty(s) end
		feedback(player,if ok then "Quest" else "Hint",message); send(player,s)
	elseif action=="Style" and type(payload)=="string" and #payload<=24 then
		local ok,message,price=Progression.style(s.profile,payload)
		if ok then
			Lifecycle.markDirty(s); applyStyle(player,s)
			if price and price>0 then economy(player,s,"sink",price,"style_"..payload) end
		end
		feedback(player,if ok then "Upgrade" else "Hint",message); send(player,s)
	elseif action=="Title" and type(payload)=="string" and #payload<=24 then
		local ok,message=Progression.setTitle(s.profile,payload)
		if ok then
			if payload~="" then s.profile.cosmetics.title="" end
			Lifecycle.markDirty(s); applyStyle(player,s)
		end
		feedback(player,if ok then "Quest" else "Hint",message); send(player,s)
	elseif action=="Loadout" and type(payload)=="table" then
		-- Between rounds only: a round's rules never change mid-round.
		if s.phase=="Playing" then feedback(player,"Hint","Change perks after this round"); return end
		local requested={}
		for index=1,math.min(#payload,3) do if type(payload[index])=="string" and #payload[index]<=16 then table.insert(requested,payload[index]) end end
		s.profile.loadout=Loadout.sanitize(requested,Progression.rank(s.profile.xp))
		if s.mode~="trial" then s.stats=statsFor(s) end; Lifecycle.markDirty(s)
		if #s.profile.loadout>0 then metric(player,s,"first_perk_equipped") end
		feedback(player,"Upgrade",#s.profile.loadout>0 and ("Perks set: "..#s.profile.loadout) or "Perks cleared"); send(player,s)
	elseif action=="Heat" and type(payload)=="number" and payload==payload and payload%1==0 and payload>=0 and payload<=Loadout.MaxHeat then
		if s.phase=="Playing" then feedback(player,"Hint","Change Heat after this round"); return end
		if payload>Loadout.heatUnlocked(s.profile.records) then feedback(player,"Hint","Earn Silver at the previous Heat first"); return end
		s.profile.heat=payload; if s.mode~="trial" then s.stats=statsFor(s) end; Lifecycle.markDirty(s)
		feedback(player,"Upgrade","Heat "..payload.." • "..Loadout.Heat[payload].name); send(player,s)
	elseif action=="Biome" and type(payload)=="number" and payload%1==0 and Config.Biomes[payload] then
		if s.mode=="trial" then feedback(player,"Hint","Leave the Daily Stampede first"); return end
		-- Hype release (H3): zones are unlocked with cash (PEN panel), not banked count.
		if payload>s.profile.tycoon.zone then feedback(player,"Hint","Unlock "..Tycoon.ZONE_NAMES[payload].." in the PEN panel first"); return end
		if payload==s.biome then s.pendingBiome=nil; send(player,s); return end
		if s.phase=="Playing" or s.phase=="Warmup" then
			-- Mid-round: travel when this round ends (the round's score stays fair).
			s.pendingBiome=payload
			feedback(player,"Tycoon","Off to "..Tycoon.ZONE_NAMES[payload].." when this round ends!")
			send(player,s); return
		end
		if #s.carry>0 then feedback(player,"Hint","Bank your parade before travelling"); return end
		s.pendingBiome=nil
		clearPersonal(player,s)
		s.biome=payload; s.challengeBiome=payload; teleport(player,s); send(player,s)
	elseif action~="Dash" then
		-- Unknown action or a known action with an invalid payload shape.
		s.exploit.malformed+=1
	end
end)

-- BEGIN MARKETPLACE (hype release H2). Guaranteed items only (Shop.luau policy).
-- Items whose ID is still 0 are hidden on the client and refused here.
local MarketplaceService=game:GetService("MarketplaceService")
local function applyPasses(player,s)
	if s.mode~="trial" then s.stats=statsFor(s) end
	-- Neon Trail Pack (guaranteed, listed up front): its trails become owned.
	if s.passes and s.profile then
		for _,trail in ipairs(Progression.Trails) do
			if trail.pass and s.passes[trail.pass]==true and not s.profile.style.owned[trail.id] then
				s.profile.style.owned[trail.id]=true; Lifecycle.markDirty(s)
			end
		end
	end
	s.incomeDirty=true; s.penDirty=true
	player:SetAttribute("SparkVip",s.passes.vip==true)
	player:SetAttribute("SparkLasso",if s.passes.vip then "rainbow" elseif s.passes.mega then "gold" else nil)
	local _,humanoid=rootOf(player); if humanoid then humanoid.WalkSpeed=speed(s) end
	applyStyle(player,s)
	applyBuddies(player,s)
end
local function ownsPass(player,id)
	local ok,owns=pcall(function() return MarketplaceService:UserOwnsGamePassAsync(player.UserId,id) end)
	return ok and owns==true
end
loadPasses=function(player,s)
	task.spawn(function()
		for _,item in ipairs(Shop.PASSES) do
			local id=Shop.passId(item.key)
			if id and not s.passes[item.key] and ownsPass(player,id) then s.passes[item.key]=true end
		end
		if sessions[player]==s then applyPasses(player,s); send(player,s) end
	end)
end
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player,passId,purchased)
	local s=sessions[player]
	local key=Shop.passKey(passId)
	if not s or not s.ready or not key or purchased~=true then return end
	-- Confirm with the platform; the event alone is not proof of ownership.
	task.spawn(function()
		if not ownsPass(player,passId) or sessions[player]~=s then return end
		s.passes[key]=true; applyPasses(player,s)
		analytics.custom(player,"pass_"..key,1)
		feedback(player,"Tycoon",Shop.item(key).name.." unlocked! Thank you!")
		send(player,s)
	end)
end)
local function sessionOf(userId)
	for player,s in pairs(sessions) do if player.UserId==userId then return player,s end end
	return nil,nil
end
-- Developer products. Idempotent by PurchaseId (kept in the profile), and the
-- profile is saved BEFORE PurchaseGranted is returned. Any failure returns
-- NotProcessedYet so the platform retries; a retry finds the recorded id and
-- only re-saves, so a reward is never applied twice.
local function processReceipt(info)
	local NotYet,Granted=Enum.ProductPurchaseDecision.NotProcessedYet,Enum.ProductPurchaseDecision.PurchaseGranted
	local userId=type(info)=="table" and info.PlayerId or nil
	-- Roblox calls this as soon as the buyer joins (store-tab purchases), usually
	-- before the profile has loaded, and does NOT retry NotProcessedYet until the
	-- next purchase or rejoin. Callbacks may yield without a timeout, so wait for
	-- the session while the buyer is still in this server.
	local player,s=sessionOf(userId)
	local waitedLoad=0
	while (not s or not s.ready) and waitedLoad<120 and type(userId)=="number" and Players:GetPlayerByUserId(userId) do
		if s and (s.leaseLost or s.detached) then break end
		waitedLoad+=task.wait(0.25)
		player,s=sessionOf(userId)
	end
	if not player or not s.ready or not s.profile or s.leaseLost then return NotYet end
	local t=s.profile.tycoon
	local decision,key=Shop.decide(info,function(id) return Tycoon.hasReceipt(t,id) end)
	if decision~="grant" and decision~="duplicate" then
		warn("[Spark] receipt not processed: "..decision); return NotYet
	end
	local message,cash
	if decision=="grant" then
		incomeRate(player,s)
		local baseRate=(s.incomeBase or 0)*Tycoon.multiplier(t,{double=s.passes.double==true,vip=s.passes.vip==true})
		message,cash=Shop.apply(t,key,baseRate,Tycoon.addCash,Tycoon.grantZone)
		Tycoon.recordReceipt(t,info.PurchaseId)
		s.incomeDirty=true; s.penDirty=true; Lifecycle.markDirty(s)
	end
	local waited=0
	while s.saving and waited<10 do waited+=task.wait(0.1) end
	s.saving=true
	local snapshotRevision=s.revision
	local ran,ok=pcall(function() return persistence:save(player.UserId,s.profile) end)
	s.saving=false
	ok=ran and ok==true
	Lifecycle.saveResult(s,ok,snapshotRevision,RunService:IsStudio())
	if not ok then return NotYet end
	if message then
		analytics.custom(player,"product_"..key,1)
		if cash then cashFlow(player,s,"source",cash,"product_"..key,"IAP") end
		feedback(player,"Tycoon",message..(if cash then "  +"..Traits.money(cash) else ""))
		if sessions[player]==s then send(player,s) end
	end
	return Granted
end
if SHOP_ENABLED then MarketplaceService.ProcessReceipt=processReceipt end
-- END MARKETPLACE

local finalize
local function join(player)
	local s={profile=nil,ready=false,clientReady=false,phase="Loading",carry={},biome=1,score=0,
		buckets={},transport={},metrics={},joined=os.clock(),saveStatus="Loading",suspiciousUntil=0,dirty=false,revision=0,persistedRevision=0,
		-- Exploit telemetry (plan §6.12): counted per session, reported once at leave.
		exploit={movement=0,rateLimited=0,malformed=0,dashRefused=0},
		dash=DashBucket.new(DesignTuning.dash.charges,DesignTuning.dash.rechargeSeconds),
		loop=LoopService.session()}
	if not Lifecycle.beginLoad(lifecycle,s) then
		player:Kick("This server is closing. Please rejoin.")
		return
	end
	sessions[player]=s
	-- SparkCamera drives the chase camera in rounds; Classic mode keeps 8..60.
	player.CameraMinZoomDistance=8; player.CameraMaxZoomDistance=60
	player.CharacterAdded:Connect(function(character)
		local function group(item) if item:IsA("BasePart") then item.CollisionGroup=PLAYER_GROUP end end
		for _,item in ipairs(character:GetDescendants()) do group(item) end
		character.DescendantAdded:Connect(group)
		task.wait(0.25)
		if sessions[player]==s and s.ready then
			if s.challenge then Challenge.miss(s.challenge,os.clock(),"respawn") end
			teleport(player,s)
		end
		if sessions[player]==s and s.profile then applyStyle(player,s) end
	end)
	local ran,profile,status=pcall(function() return persistence:load(player.UserId) end)
	if not ran then warn("[Spark] unexpected load error: "..tostring(profile)); profile=nil; status="unavailable" end
	s.profile=profile
	s.detached=s.detached or sessions[player]~=s
	local disposition=Lifecycle.finishLoad(lifecycle,s,profile~=nil)
	if disposition=="finalize" then
		finalize(player,s)
		return
	elseif disposition=="discard" then
		return
	end
	if not profile then
		feedback(player,"Error","Collection unavailable. Rejoin to protect your save.")
		player:Kick("Your collection could not load safely ("..tostring(status).."). Please rejoin. No progress was overwritten.")
		return
	end
	s.profile=profile; s.ready=true; s.saveStatus=if RunService:IsStudio() then "Studio test save" else "Saved"
	-- Hype release: a plot in the Pen Plaza, passes, friends and offline income.
	if pens then pens:assign(player) end
	s.passes=s.passes or {}
	if loadPasses then loadPasses(player,s) end
	refreshFriends()
	-- Sparkdex backfill (C2): Sparks already in the pen count as caught.
	for _,entry in ipairs(profile.tycoon.pen) do
		local item=Traits.decode(entry)
		if item and TYCOON_CATALOG[item.species] then Collection.record(profile.tycoon.dex,item.species,item.r) end
	end
	Desire.dirty(s)
	-- Sunny Savings Buddy: a few more minutes of away cash.
	local away,seconds=Tycoon.offline(profile.lastSeen,os.time(),incomeRate(player,s),(Desire.powers(s).offline or 0)*60)
	if away>0 then
		local added=Tycoon.addCash(profile.tycoon,away)
		s.welcomeBack={amount=added,seconds=seconds}
		cashFlow(player,s,"source",added,"offline")
	end
	s.penDirty=true
	metric(player,s,"join")
	if profile.lastSeen and profile.lastSeen>0 then metric(player,s,"return") end
	applyStyle(player,s)
	applyBuddies(player,s)
	if s.clientReady then startNow(player,s) end
end


finalize=function(player,s)
	clearStarters(player.UserId); clearTrial(player.UserId)
	local deadline=math.min(os.clock()+22,lifecycle.deadline or math.huge)
	if not s.profile or s.leaseLost then return end
	if not Lifecycle.beginFinalize(lifecycle,s) then
		while not s.finalized and os.clock()<deadline do task.wait(.05) end
		return
	end
	local ran,failure=pcall(function()
		-- Freeze the final snapshot only after banking legitimate carry once.
		if s.ready then bank(player,s,true) end
		s.ready=false; s.phase="Closing"; s.profile.lastSeen=os.time()
		while s.saving and os.clock()<deadline do task.wait(.05) end
		local ok,status=false,"busy"
		while os.clock()<deadline and not s.leaseLost do
			ok,status=persistence:release(player.UserId,s.profile)
			if ok or (status~="busy" and status~="unavailable") then break end
			task.wait(.2)
		end
		if ok then Lifecycle.saveResult(s,true,s.revision,RunService:IsStudio())
		else warn("[Spark] final save unconfirmed: "..tostring(status)) end
	end)
	s.ready=false
	Lifecycle.finishFinalize(lifecycle,s)
	if not ran then warn("[Spark] final save errored: "..tostring(failure)) end
end
Players.PlayerRemoving:Connect(function(player)
	for _,rally in ipairs(rallies) do ArenaRally.leave(rally,player.UserId) end
	-- Forget herding credit from this session so a quick rejoin cannot inherit it.
	for _,c in pairs(herd) do
		if c.spookedBy==player.UserId then c.spookedBy=nil; c.spookedAt=nil end
		if c.assistBy==player.UserId then c.assistBy=nil; c.assistAt=nil end
	end
	local s=sessions[player]; sessions[player]=nil
	if pens then pens:release(player) end
	refreshFriends()
	if s and s.exploit then
		-- One aggregated event per counter per session; never per violation.
		for name,count in pairs(s.exploit) do
			if count>0 then analytics.custom(player,"exploit_"..name,math.min(count,100000)) end
		end
	end
	if s then s.detached=true; clearPersonal(player,s); finalize(player,s) end
end)
Players.PlayerAdded:Connect(join)
for _,player in ipairs(Players:GetPlayers()) do task.spawn(join,player) end

local accumulator,networkAt=0,0
local herdTick=0
local CODES=Herd.CODES
local function playersIn(biome)
	local list={}
	for player,s in pairs(sessions) do
		if s.ready and s.biome==biome and (s.phase=="Playing" or s.phase=="Warmup") then
			local root=rootOf(player)
			if root and Rules.validPosition(xyz(root.Position)) then
				local origin=world.arenas[biome].origin
				-- Speed from the server's own path samples; dashing from the granted
				-- dash window (a Ribbubble puffs at a dash or a launch, 02 species kit).
				local now,speed=os.clock(),0
				local path=s.loop and s.loop.path
				if path and #path>=2 then
					local a,b=path[#path-1],path[#path]
					if b.t>a.t and now-b.t<0.5 then speed=math.sqrt((b.x-a.x)^2+(b.z-a.z)^2)/(b.t-a.t) end
				end
				local dashing=s.motion~=nil and s.motion.dashUntil~=nil and now<=s.motion.dashUntil
				table.insert(list,{x=root.Position.X-origin.X,z=root.Position.Z-origin.Z,id=player.UserId,speed=speed,
					dashing=dashing,dashX=if dashing and s.dashDir then s.dashDir.x else nil,dashZ=if dashing and s.dashDir then s.dashDir.z else nil})
			end
		end
	end
	return list
end
-- Static zap (D1): crowd an Uncommon-or-better Spark that is running from you and
-- it zaps you: 1.2 s at 55 % speed. Each Spark zaps once per 5 s, a zapped player
-- is immune for 2.5 s, and starters/Daily Stampede Sparks never zap.
local ZAP={radius=2.3,perRarity=0.25,seconds=1.2,spark=5,immune=2.5}
local function staticZap(c,players,herdNow)
	if not c.wary or c.wary<2 or c.claimed or (c.state~="flee" and c.state~="alert" and c.state~="crouch") then return end
	if (c.zapReadyAt or 0)>herdNow then return end
	local r=ZAP.radius+ZAP.perRarity*(c.wary-2)
	for _,p in ipairs(players) do
		if (p.x-c.x)^2+(p.z-c.z)^2<=r*r then
			local player,s=sessionFor(p.id)
			local now=os.clock()
			if player and s and s.mode~="trial" and now>=(s.zapImmuneUntil or 0) then
				c.zapReadyAt=herdNow+ZAP.spark
				s.zapImmuneUntil=now+ZAP.immune; s.slowUntil=now+ZAP.seconds
				local _,humanoid=rootOf(player)
				if humanoid then humanoid.WalkSpeed=speed(s) end -- speed() applies the 55 % slow
				task.delay(ZAP.seconds,function()
					if sessions[player]==s and os.clock()>=(s.slowUntil or 0)-0.01 then
						local _,h=rootOf(player); if h then h.WalkSpeed=speed(s) end
					end
				end)
				feedback(player,"Zapped","ZAP! Slowed",nil,c.position,{seconds=ZAP.seconds,r=c.wary})
				return
			end
		end
	end
end
local function removeCreature(c)
	c.claimed=true; c.gone=true
	herd[c.id]=nil
end
-- EVENTS (WP-08): Bloom Burst at 30 s and the route Stampede at 55 s on the
-- shared arena clock (events.json), for data-driven arenas with someone playing.
-- eventState (declared with Zone.firstSparks): [biome] = {cycle, warned, opened, closed, stampedeWarned, horned, ran, ...}
local EV_BLOOM=DesignEvents.byId.bloom_burst
local EV_STAMPEDE=DesignEvents.byId.stampede
local function arenaPlayers(biome)
	local list={}
	for player,s in pairs(sessions) do
		if s.ready and s.biome==biome and s.phase=="Playing" and player.Parent==Players then table.insert(list,player) end
	end
	return list
end
local function liveCount(biome)
	local n=0
	for _,c in pairs(herd) do if c.biome==biome and not c.claimed and not c.starterOwner then n+=1 end end
	return n
end
-- Pure-ish schedule for a cycle: which bud and which route (rotating per cycle).
local function eventPlan(biome,cycle)
	local def=world.arenas[biome].def
	local anchors,routes={},{}
	for _,a in ipairs(def.eventAnchors or {}) do if a.event=="bloom_burst" then table.insert(anchors,a) end end
	for _,r in ipairs(def.routes or {}) do if r.kind=="stampede" then table.insert(routes,r) end end
	local anchor=anchors[(cycle%math.max(1,#anchors))+1]
	return {bud=anchor and DesignArenas.feature(def,anchor.feature),
		route=routes[(cycle%math.max(1,#routes))+1]}
end
-- BEGIN ZONE EVENTS (2026-12-14): each zone's own Sparks in its events, Fizz
-- Geysers (Canyon), the shared Aurora Starfall, the Legends and the First Spark.
-- Schedules are pure (ZoneEvents, Legends; tests/SparkZoneEvents.spec).
Zone.STAMPEDE_KINDS={{"pip","bunvolt","cubloom"},{"ziptail","sunshell","prickle"},{"crownlet","ribbubble","starwhirl"}}
Zone.GOLDEN_KINDS={{"pip","cubloom","bunvolt"},{"sunshell","ziptail","prickle","dunefin"},{"crownlet","ribbubble","starwhirl","antlume"}}
Zone.GEY=ZoneEvents.Geysers
Zone.SF=ZoneEvents.Starfall
Zone.LG=ZoneEvents.Legend
Zone.FIRST_SPARK_DEF={id="first_spark",name="The First Spark",value=0,behavior="clump",biome=0}
function Zone.eventTarget(cr)
	return not cr.claimed and not cr.starterOwner and not cr.trialOwner and not cr.legend and not cr.firstSpark and not cr.route
end
function Zone.featurePoints(def,kind)
	local list={}
	for _,f in ipairs(def.features or {}) do
		if f.type==kind and type(f.x)=="number" and type(f.z)=="number" then table.insert(list,{id=f.id,x=f.x,z=f.z}) end
	end
	return list
end
function Zone.routePoints(def,id)
	for _,r in ipairs(def.routes or {}) do if r.id==id then return r.points,r end end
	return nil
end
-- FIZZ GEYSERS: 3 of the 5 geysers erupt 4 s apart from t=30, each bubbling 3 s
-- first. Sparks within 9 studs land together 10 studs toward the bowl, DAZED 3 s;
-- a player standing on it is launched ~34 studs up (their client applies it).
function Zone.stepGeysers(biome,c,st,players,arena,herdNow,tell)
	local ctx=herdCtx[biome]
	ctx.geysers=ctx.geysers or Zone.featurePoints(arena.def,"geyser")
	if #ctx.geysers==0 then return end
	st.geyserPlan=st.geyserPlan or ZoneEvents.geyserPlan(c.index,ctx.geysers)
	if c.t>=Zone.GEY.toastAt and not st.geyserToast then
		st.geyserToast=true
		tell("FIZZ GEYSERS! Sparks near a bubbling geyser get launched and DAZED - ring them!",{event="fizz_geysers",toast=true})
	end
	for _,g in ipairs(st.geyserPlan) do
		local model=arena.model and arena.model:FindFirstChild(g.id)
		local at=Zone.groundAt(arena,g.x,g.z)
		if c.t>=g.warnAt and not g.warned then
			g.warned=true
			if model then model:SetAttribute("Geyser","telegraph") end
			tell("",{event="fizz_geysers",telegraph=true,position=at,radius=Zone.GEY.radius,seconds=g.eruptAt-g.warnAt})
		end
		if c.t>=g.eruptAt and not g.erupted then
			g.erupted=true
			if model then
				model:SetAttribute("Geyser","erupt")
				task.delay(1.6,function() if model.Parent and model:GetAttribute("Geyser")=="erupt" then model:SetAttribute("Geyser",nil) end end)
			end
			local hits={}
			for _,cr in pairs(herd) do
				if cr.biome==biome and Zone.eventTarget(cr) and (cr.x-g.x)^2+(cr.z-g.z)^2<=Zone.GEY.radius*Zone.GEY.radius then table.insert(hits,cr) end
			end
			table.sort(hits,function(a,b) return a.id<b.id end)
			for i,cr in ipairs(hits) do
				local x,z=ZoneEvents.landing(g.x,g.z,i,#hits)
				if ctx.clampInside then x,z=ctx.clampInside(x,z,2) end
				cr.x,cr.z=x,z
				cr.dazedUntil=herdNow+Zone.GEY.daze
				cr.history={} -- a launch is a jump: no lag-compensated catch at the old spot
			end
			for _,player in ipairs(players) do
				local root=rootOf(player)
				local ps=sessions[player]
				if root and ps then
					local rel=root.Position-arena.origin
					if (rel.X-g.x)^2+(rel.Z-g.z)^2<=Zone.GEY.playerRadius*Zone.GEY.playerRadius then
						local now=os.clock()
						ps.launchUntil=now+4
						if ps.motion then ps.motion.dashStarted=now; ps.motion.dashUntil=now+1.2 end
						Feedback:FireClient(player,{kind="Launch",text="",extra={height=Zone.GEY.launch}})
					end
				end
			end
			tell("",{event="fizz_geysers",erupt=true,position=at,radius=Zone.GEY.radius,dazed=#hits})
		end
	end
end
-- AURORA STARFALL (shared arena): six stars, one every 2.5 s from t=30, at the
-- arena's starfall anchors; a 2 s ring first (State.starfall + an Event cue).
-- Sparks within 8 studs are DAZED 3 s; players are only nudged 6 studs outward.
function Zone.stepZoneStarfall(biome,c,st,players,arena,herdNow,tell)
	local ctx=herdCtx[biome]
	if not ctx.starAnchors then
		ctx.starAnchors={}
		for _,a in ipairs(arena.def.eventAnchors or {}) do
			if a.event=="starfall" and type(a.x)=="number" and type(a.z)=="number" then table.insert(ctx.starAnchors,{id=a.id,x=a.x,z=a.z}) end
		end
	end
	if #ctx.starAnchors==0 then return end
	st.starPlan=st.starPlan or ZoneEvents.starfallPlan(c.index,ctx.starAnchors)
	if c.t>=Zone.SF.toastAt and not st.starToast then
		st.starToast=true
		tell("AURORA STARFALL! Stars DAZE the Sparks they land near - ring them while they spin",{event="starfall",toast=true})
	end
	local now=os.clock()
	starfalls[biome]=starfalls[biome] or {}
	for i,star in ipairs(st.starPlan) do
		local at=Zone.groundAt(arena,star.x,star.z)
		local key=c.index..":"..i
		if c.t>=star.warnAt and not star.warned then
			star.warned=true
			starfalls[biome].current={key=key,x=star.x,z=star.z,impactAt=now+(star.impactAt-c.t),resolved=false}
			tell("",{event="starfall",telegraph=true,position=at,radius=Zone.SF.radius,seconds=star.impactAt-c.t})
		end
		if c.t>=star.impactAt and not star.landed then
			star.landed=true
			local cur=starfalls[biome].current
			if cur and cur.key==key then cur.resolved=true end
			local dazed=0
			for _,cr in pairs(herd) do
				if cr.biome==biome and Zone.eventTarget(cr) and (cr.x-star.x)^2+(cr.z-star.z)^2<=Zone.SF.radius*Zone.SF.radius then
					cr.dazedUntil=herdNow+Zone.SF.daze; dazed+=1
				end
			end
			for _,player in ipairs(players) do
				local root=rootOf(player)
				local ps=sessions[player]
				if root and ps then
					local flat=Vector3.new(root.Position.X-at.X,0,root.Position.Z-at.Z)
					if flat.Magnitude<6 then
						if ps.motion then ps.motion.dashStarted=now; ps.motion.dashUntil=now+0.6 end
						Feedback:FireClient(player,{kind="Bumped",text="",extra={dir=if flat.Magnitude>0.1 then flat.Unit else Vector3.new(0,0,1),strength=6}})
					end
				end
				feedback(player,"Starfall",if dazed>0 then string.format("STARFALL! %d Spark%s dazed",dazed,if dazed==1 then "" else "s") else "",
					nil,at+Vector3.new(0,1,0),{dazed=dazed})
			end
		end
	end
end
-- LEGENDS: on every 4th cycle (and a player's third-ever round if they have never
-- met one) the zone's Legend walks its route for 40 s from t=68. Shared wraps.
function Zone.stepLegend(biome,c,st,players,arena,herdNow,tell)
	local def=Zone.LEGEND_BY_BIOME[biome]
	if not def or not Config.ZoneEvents.legends then return end
	if Zone.forceLegend[biome] then
		-- Studio test (F3): arrive now for a full window, skipping the countdown.
		Zone.forceLegend[biome]=nil
		if not st.legendSpawned then st.legendDue=true; st.legendToast=true; st.legendForced=true end
	end
	if st.legendDue==nil then
		st.legendDue=ZoneEvents.legendDue(c.index)
		if not st.legendDue then
			for _,player in ipairs(players) do
				local ps=sessions[player]
				if ps and ps.profile and ps.fullRound and not ps.profile.events.met and ps.profile.rounds==2 then st.legendDue=true end
			end
		end
	end
	if not st.legendDue then return end
	local K=Legends.K[def.id]
	local points=K and Zone.routePoints(arena.def,K.route)
	if not points then return end
	-- Solo-completable: alone in the zone, a Legend needs one wrap fewer (min 2),
	-- fixed when it is announced so the number never changes under the players.
	local function need() st.legendNeed=st.legendNeed or ZoneEvents.legendWraps(def.wraps,#players); return st.legendNeed end
	if c.t>=Zone.LG.toastAt and not st.legendToast and c.t<Zone.LG.start then
		st.legendToast=true
		tell(string.format("A LEGEND APPROACHES! %s arrives in %ds - wrap it %d times%s",string.upper(def.name),
			math.ceil(Zone.LG.start-c.t),need(),if #players>1 then " together" else ""),
			{event="legend",legend=def.id,telegraph=true,position=Zone.groundAt(arena,points[1][1],points[1][2]),seconds=Zone.LG.start-c.t,need=need()})
	end
	if (st.legendForced or c.t>=Zone.LG.start and c.t<Zone.LG.start+Zone.LG.window-5) and not st.legendSpawned then
		st.legendSpawned=true
		local data=Legends.new(def.id,points,herdNow)
		if not data then return end
		local window=if st.legendForced then Zone.LG.window else Zone.LG.start+Zone.LG.window-c.t
		local lg=makeCreature(biome,def,data.x,data.z,{extra=true,plain=true,event="legend",expiresAt=herdNow+window})
		for k,v in pairs(data) do lg[k]=v end
		lg.wary=nil; lg.poseNext=nil; lg.wrapsNeed=need(); lg.wrapCount=0; lg.legendWraps={}
		st.legend=lg
		for _,player in ipairs(players) do
			local ps=sessions[player]
			if ps and ps.profile and not ps.profile.events.met then ps.profile.events.met=true; Lifecycle.markDirty(ps) end
		end
		if def.id=="thunderhoof" then
			-- Thunderhoof leads its own stampede of 8 Zip Tails round THE RUN (3 laps).
			local laps={}
			for _=1,3 do for _,p in ipairs(points) do table.insert(laps,p) end end
			table.insert(laps,points[1])
			for i=1,K.escort do
				makeCreature(biome,DesignCreatures.byId.ziptail,points[1][1],points[1][2],{extra=true,event="legend",behavior="runner",
					route=laps,routeSpeed=K.speed,lane=((i-1)%2-0.5)*3,lag=5+math.floor((i-1)/2)*3,expiresAt=lg.expiresAt+2})
			end
		end
		tell(string.format("%s IS HERE! Loop round its whole body - %d wraps, everyone who wraps shares the catch",string.upper(def.name),lg.wrapsNeed),
			{event="legend",legend=def.id,spawned=true,need=lg.wrapsNeed,seconds=lg.expiresAt-herdNow})
	end
	local lg=st.legend
	if lg and lg.gone and not st.legendDone then
		st.legendDone=true
		if not lg.legendCaught then
			local after=ZoneEvents.legendAfter(c.index)
			tell(string.format("%s wandered off (%d/%d wraps). The next Legend comes %s",def.name,lg.wrapCount or 0,lg.wrapsNeed,
				if after==1 then "next round" else string.format("in %d rounds",after)),
				{event="legend",legend=def.id,escaped=true})
		end
	end
end
-- THE FIRST SPARK: the hourly contest (UTC :00 Meadow, :20 Canyon, :40 Aurora).
function Zone.fsTell(biome,fs,now,text,extra)
	extra=extra or {}
	extra.course=Zone.fsSnapshot(biome,fs,now)
	Zone.tellArena(biome,"FirstSpark",text,extra)
end
function Zone.finishFirstSpark(biome,fs,now,caught)
	local course=fs.course
	local biomeInfo=Config.Biomes[biome]
	if caught then
		local participants={}
		for _,r in ipairs(course.rings) do participants[r.userId]=true end
		for userId in pairs(course.photoLosers) do participants[userId]=true end
		local capped={}
		for userId in pairs(participants) do
			local _,session=sessionFor(userId)
			if session and session.profile and session.profile.events.crownDays[biomeInfo.id]==fs.day then capped[userId]=true end
		end
		local winner,assists=ZoneEvents.crown(course,capped)
		local winnerName=nil
		if winner then
			local player,session=sessionFor(winner)
			if player and session.ready and session.profile then
				winnerName=player.DisplayName
				local ev=session.profile.events
				ev.crowns[biomeInfo.id]=(ev.crowns[biomeInfo.id] or 0)+1
				ev.crownDays[biomeInfo.id]=fs.day
				local applied=0
				if session.challenge and scoredRound(session,now) then local _,points=Challenge.bonus(session.challenge,now,Zone.FS.winScore,"crown"); applied=points end
				local cash=Zone.incomeGift(player,session,Zone.FS.winCashSeconds,Zone.FS.winCashMin,"first_spark_crown")
				-- The Sparkbearer aura lasts until the next First Spark in this zone.
				session.sparkbearerUntil=os.time()+3600; session.sparkbearerBiome=biome
				applyStyle(player,session)
				Lifecycle.markDirty(session)
				analytics.custom(player,"first_spark_crown",1)
				local total=0
				for _,n in pairs(ev.crowns) do total+=n end
				feedback(player,"FirstSpark","YOU CAUGHT THE FIRST SPARK! Sparkbearer",nil,nil,
					{crowned=true,points=applied,cash=cash,crowns=total,course=Zone.fsSnapshot(biome,fs,now)})
				send(player,session)
			end
		end
		for userId in pairs(assists) do
			local player,session=sessionFor(userId)
			if player and session.ready and session.profile then
				local ev=session.profile.events
				ev.embers+=1
				local applied=0
				if session.challenge and scoredRound(session,now) then local _,points=Challenge.bonus(session.challenge,now,Zone.FS.assistScore,"ember"); applied=points end
				local cash=Zone.incomeGift(player,session,Zone.FS.assistCashSeconds,Zone.FS.assistCashMin,"first_spark_ember")
				Lifecycle.markDirty(session)
				analytics.custom(player,"first_spark_ember",1)
				feedback(player,"FirstSpark",string.format("FIRST SPARK ASSIST! +%d • +1 Ember (%d)",applied,ev.embers),nil,nil,
					{ember=true,points=applied,cash=cash,embers=ev.embers,winner=winnerName})
				send(player,session)
			end
		end
		local text=if winnerName then winnerName.." caught THE FIRST SPARK in "..biomeInfo.name.."!" else "THE FIRST SPARK was caught in "..biomeInfo.name.."!"
		for other,session in pairs(sessions) do
			if session.ready and other.UserId~=winner then feedback(other,"Announce",text,nil,nil,{r=6,firstSpark=true}) end
		end
		Zone.fsTell(biome,fs,now,"",{caught=true,winner=winnerName})
	else
		Zone.fsTell(biome,fs,now,string.format("The First Spark got away (%d/%d rings). It returns in an hour",#course.rings,Zone.FS.rings),{escaped=true})
	end
	if fs.creature then fs.creature.claimed=true; fs.creature.gone=true; herd[fs.creature.id]=nil end
	fs.course=nil; fs.creature=nil
end
function Zone.stepFirstSpark(biome,c,players,arena,herdNow,now)
	if not Config.ZoneEvents.firstSpark then return end
	local fs=Zone.firstSparks[biome] or {}
	Zone.firstSparks[biome]=fs
	if fs.route==nil then
		local raw,route=Zone.routePoints(arena.def,"first_spark_glints")
		if not raw or #raw<2 then fs.route=false; return end
		fs.route={}
		for i,p in ipairs(raw) do fs.route[i]={p[1],p[2],(route.ys and route.ys[i]) or 0} end
	end
	if fs.route==false then return end
	local unix=os.time()
	-- Sparkbearer auras end an hour after the crown (checked every few seconds).
	if now>=(fs.bearerCheck or 0) then
		fs.bearerCheck=now+5
		for other,session in pairs(sessions) do
			if session.sparkbearerBiome==biome and session.sparkbearerUntil and unix>=session.sparkbearerUntil then
				session.sparkbearerUntil=nil; session.sparkbearerBiome=nil; applyStyle(other,session)
			end
		end
	end
	local nextMark=ZoneEvents.firstSparkNext(unix,biome)
	if #players>0 and nextMark then
		local lead=nextMark-unix
		if lead<=Zone.FS.beamLead and fs.beamMark~=nextMark then
			fs.beamMark=nextMark
			Zone.tellArena(biome,"FirstSpark","THE FIRST SPARK is coming! Most rings wins the crown",
				{beam=true,position=Zone.groundAt(arena,fs.route[1][1],fs.route[1][2],fs.route[1][3]+0.5),seconds=lead})
		end
		if lead<=Zone.FS.glintLead and fs.glintMark~=nextMark then
			fs.glintMark=nextMark
			local glints={}
			for i,p in ipairs(fs.route) do glints[i]=Zone.groundAt(arena,p[1],p[2],p[3]+0.5) end
			Zone.tellArena(biome,"FirstSpark","",{glints=glints,seconds=lead})
		end
	end
	local mark=ZoneEvents.firstSparkMark(unix,biome)
	local forced=Zone.forceFirstSpark[biome]
	Zone.forceFirstSpark[biome]=nil
	if forced and not fs.course and #players>0 then
		-- Studio test (F2): start now; the glints show for the course only. The hour's
		-- real mark counts as used, so it never runs again straight after.
		local glints={}
		for i,p in ipairs(fs.route) do glints[i]=Zone.groundAt(arena,p[1],p[2],p[3]+0.5) end
		Zone.tellArena(biome,"FirstSpark","",{glints=glints,seconds=0})
	end
	if not fs.course and #players>0 and mark and (forced or fs.startedMark~=mark and ZoneEvents.firstSparkCanStart(mark,unix,c.t,c.phase=="Play")) then
		fs.startedMark=mark
		fs.serial=(fs.serial or 0)+1
		fs.day=ZoneEvents.utcDay(unix)
		fs.course=ZoneEvents.newCourse(fs.route,now)
		local first=fs.route[1]
		fs.creature=makeCreature(biome,Zone.FIRST_SPARK_DEF,first[1],first[2],{extra=true,plain=true,event="first_spark",
			expiresAt=herdNow+Zone.FS.rest*5+Zone.FS.streak*5+10})
		fs.creature.firstSpark=true; fs.creature.wary=nil; fs.creature.poseNext=nil
		-- A new First Spark here ends the last Sparkbearer's aura in this zone.
		for other,session in pairs(sessions) do
			if session.sparkbearerBiome==biome then session.sparkbearerUntil=nil; session.sparkbearerBiome=nil; applyStyle(other,session) end
		end
		Zone.fsTell(biome,fs,now,"THE FIRST SPARK! Ring it while it rests on a glint",{started=true})
	end
	local course=fs.course
	if not course then return end
	for _,e in ipairs(ZoneEvents.stepCourse(course,now)) do
		if e.kind=="ring" then
			local player=sessionFor(e.ring.userId)
			local name=if player then player.DisplayName else "Someone"
			if player then
				local session=sessions[player]
				if session and session.challenge and scoredRound(session,now) then
					local _,points=Challenge.bonus(session.challenge,now,Zone.FS.ringScore,"ring")
					feedback(player,"FirstSpark",string.format("RING %d/%d! +%d",#course.rings,Zone.FS.rings,points),nil,nil,{ringMine=true,points=points})
				end
			end
			for userId in pairs(course.photoLosers) do
				if not course.toldLosers then course.toldLosers={} end
				if not course.toldLosers[userId] then
					course.toldLosers[userId]=true
					local loser=sessionFor(userId)
					if loser then feedback(loser,"FirstSpark","PHOTO FINISH! "..name.."'s ring was tighter - you still earn the assist",nil,nil,{photo=true}) end
				end
			end
			Zone.fsTell(biome,fs,now,string.format("%s landed ring %d/%d!",name,#course.rings,Zone.FS.rings),{ring=#course.rings,by=name})
		elseif e.kind=="rest" then
			Zone.fsTell(biome,fs,now,"",{rest=e.glint})
		elseif e.kind=="caught" then
			Zone.finishFirstSpark(biome,fs,now,true)
			return
		elseif e.kind=="escaped" then
			Zone.finishFirstSpark(biome,fs,now,false)
			return
		end
	end
end
-- END ZONE EVENTS
function stepEvents(herdNow)
	local c=Cycle.at(herdNow)
	for biome,ctx in pairs(herdCtx) do
		local players=arenaPlayers(biome)
		local st=eventState[biome]
		if not st or st.cycle~=c.index then
			st={cycle=c.index}; eventState[biome]=st
			bloomSets[biome]=nil
			starfalls[biome]=nil
		end
		local arena=world.arenas[biome]
		Zone.stepFirstSpark(biome,c,players,arena,herdNow,os.clock())
		if #players==0 or c.phase~="Play" then continue end
		local plan=eventPlan(biome,c.index)
		local model=arena.model and plan.bud and arena.model:FindFirstChild(plan.bud.id)
		local function tell(text,extra)
			extra.at=c.t -- shared-cycle time the event fired (evidence for T-E1)
			for _,player in ipairs(players) do feedback(player,"Event",text,nil,nil,extra) end
		end
		-- Bloom Burst: telegraph (swell + chime) from telegraphAt, opens at start.
		if plan.bud and Slice.on("bloom_burst") then
			local budAt=arena.origin+Vector3.new(plan.bud.x,GroundMap.height(arena.ground,plan.bud.x,plan.bud.z),plan.bud.z)
			if c.t>=EV_BLOOM.telegraphAt and not st.warned then
				st.warned=true
				if model then model:SetAttribute("Bloom","swell") end
				tell("BLOOM BURST! Get to the glowing bud",{event="bloom_burst",position=budAt,radius=7,
					seconds=EV_BLOOM.start-EV_BLOOM.telegraphAt})
			end
			if c.t>=EV_BLOOM.start and not st.opened then
				st.opened=true
				if model then model:SetAttribute("Bloom","open") end
				local room=math.max(0,DesignTuning.density.eventLiveCapPerArena-liveCount(biome))
				local cx,cz=plan.bud.x,plan.bud.z+6 -- the 7-stud feeding cluster at the bud's base
				local ids={}
				local spawnList={"pip","pip","pip","pip","pip","cubloom","cubloom","cubloom"}
				if biome~=1 then
					-- H3: other zones bloom with their own species.
					local pool={}
					for _,d in ipairs(DesignCreatures.species) do if (d.biome or 1)==biome then table.insert(pool,d.id) end end
					if #pool>0 then for i=1,#spawnList do spawnList[i]=pool[(i-1)%#pool+1] end end
				end
				for i,id in ipairs(spawnList) do
					if i>room then break end
					local a=i*math.pi*2/#spawnList
					local def=DesignCreatures.byId[id]
					local cr=makeCreature(biome,def,cx+math.cos(a)*2.8,cz+math.sin(a)*2.8,{extra=true,event="bloom_burst",
						home={x=cx,z=cz,r=3.5},behavior="feeder",feedUntil=herdNow+6,
						behaviorAfter=Herd.species[if id=="cubloom" then "clump" else Herd.behaviorOf({def=def})] or Herd.species.clump,
						expiresAt=herdNow+EV_BLOOM.duration+8})
					ids[cr.id]=true
				end
				bloomSets[biome]=ids
				tell("The bud bursts open! Ring the whole cluster",{event="bloom_burst",open=true,position=budAt})
			end
			if c.t>=EV_BLOOM.start+EV_BLOOM.duration and not st.closed then
				st.closed=true
				if model then model:SetAttribute("Bloom","closed") end
			end
		end
		-- Zone signature events (ZoneEvents): Canyon geysers, Aurora starfall; Legends.
		if Config.ZoneEvents.geysers and arena.def and arena.def.id=="canyon" then Zone.stepGeysers(biome,c,st,players,arena,herdNow,tell) end
		if Config.ZoneEvents.starfall and arena.def and arena.def.id=="aurora" then Zone.stepZoneStarfall(biome,c,st,players,arena,herdNow,tell) end
		Zone.stepLegend(biome,c,st,players,arena,herdNow,tell)
		-- Golden Runaway (Build 2): telegraph beam at telegraphAt over the habitat farthest
		-- from every player; at start a golden variant of a NATIVE species (x1.35 speed,
		-- wraps = species wraps + 1, min 2). Skipped while the First Spark is out.
		if Slice.on("golden_runaway") then
			local ev=DesignEvents.byId.golden_runaway
			if c.t>=ev.telegraphAt and not st.goldenWarned and Zone.firstSparks[biome] and Zone.firstSparks[biome].course then
				st.goldenWarned=true; st.goldenHome=nil
			end
			if c.t>=ev.telegraphAt and not st.goldenWarned then
				st.goldenWarned=true
				local def=arena.def
				local best,bestD=nil,-1
				for _,h in ipairs(def.habitats) do
					if type(h.x)~="number" or type(h.z)~="number" then continue end -- route habitats
					local nearest=math.huge
					for _,pl in ipairs(players) do
						local r=rootOf(pl)
						if r then nearest=math.min(nearest,((r.Position.X-arena.origin.X-h.x)^2+(r.Position.Z-arena.origin.Z-h.z)^2)^0.5) end
					end
					if nearest>bestD then best,bestD=h,nearest end
				end
				st.goldenHome=best
				if best then
					local at=arena.origin+Vector3.new(best.x,GroundMap.height(arena.ground,best.x,best.z),best.z)
					tell("GOLDEN SPARK incoming! Follow the golden light",{event="golden_runaway",telegraph=true,position=at,
						seconds=ev.start-ev.telegraphAt})
				end
			end
			if c.t>=ev.start and not st.goldenSpawned and st.goldenHome then
				st.goldenSpawned=true
				local kinds=Zone.GOLDEN_KINDS[biome] or Zone.GOLDEN_KINDS[1]
				local base=DesignCreatures.byId[kinds[c.index%#kinds+1]]
				local def=table.clone(base)
				def.speed=table.clone(base.speed)
				for k,v in pairs(def.speed) do def.speed[k]=v*1.35 end
				local h=st.goldenHome
				-- Meadow keeps its tuned behaviours; other zones' goldens dart (hopper), a
				-- fair chase whatever their species' special ability.
				local golden=makeCreature(biome,def,h.x,h.z,{golden=true,extra=true,event="golden_runaway",
					home={x=h.x,z=h.z,r=h.r or 9},behavior=if biome~=1 then "hopper" elseif base.behavior=="flock" then "clump" else base.behavior,
					expiresAt=herdNow+ev.duration})
				golden.wrapsNeed=math.max(2,(base.wraps or 1)+1)
				tell("GOLDEN SPARK! Ring it twice - everyone who helps shares it",{event="golden_runaway",spawned=true})
			end
		end
		-- Stampede: route telegraph at telegraphAt, horn 2 s before, the herd charges at start.
		if plan.route and Slice.on("stampede") then
			if c.t>=EV_STAMPEDE.telegraphAt and not st.stampedeWarned then
				st.stampedeWarned=true
				tell("STAMPEDE incoming! Ring the glowing route - dash through the herd or get clear",{event="stampede",route=plan.route.points,
					telegraph=true,seconds=EV_STAMPEDE.start-EV_STAMPEDE.telegraphAt,duration=EV_STAMPEDE.duration})
			end
			if c.t>=EV_STAMPEDE.start-2 and not st.horned then
				st.horned=true
				tell("",{event="stampede",horn=true})
			end
			if c.t>=EV_STAMPEDE.start and not st.ran then
				st.ran=true
				local want=math.min(18,12+2*#players)
				local n=math.min(want,math.max(0,DesignTuning.density.eventLiveCapPerArena-liveCount(biome)))
				local kinds=Zone.STAMPEDE_KINDS[biome] or Zone.STAMPEDE_KINDS[1]
				for i=1,n do
					local def=DesignCreatures.byId[kinds[(i-1)%#kinds+1]]
					local first=plan.route.points[1]
					makeCreature(biome,def,first[1],first[2],{extra=true,event="stampede",behavior="runner",
						route=plan.route.points,routeSpeed=26,lane=((i-1)%3-1)*2.5,lag=math.floor((i-1)/3)*2.5,
						expiresAt=herdNow+EV_STAMPEDE.duration+6})
				end
				tell("STAMPEDE!",{event="stampede",run=true})
			end
		end
	end
end
function stepHerd(step,herdNow,_now)
	herdTick+=1
	local beat=beatAt(herdNow)
	for biome,ctx in pairs(herdCtx) do
		local arena=world.arenas[biome]
		local players=playersIn(biome)
		Habitat.step(ctx.habitat,herdNow,players,function(def,x,z,extras) return makeCreature(biome,def,x,z,extras) end)
		local pods=table.clone(ctx.habitat.podMembers)
		local starterPods={}
		for _,c in pairs(herd) do
			if c.biome==biome and c.starterOwner then
				starterPods[c.podId]=starterPods[c.podId] or {}
				table.insert(starterPods[c.podId],c)
			end
		end
		for id,members in pairs(starterPods) do pods[id]=members end
		local shared={players=players,blockers=ctx.blockers,boundary=ctx.boundary,clampInside=ctx.clampInside,
			pods=pods,speedScale=beat.speedScale,enclosedFraction=Loop.enclosedFraction,herd=herd}
		local owners={}
		for _,p in ipairs(players) do
			owners[p.id]={players={p},blockers=ctx.blockers,boundary=ctx.boundary,clampInside=ctx.clampInside,pods=pods,speedScale=1}
		end
		-- Huddle: each player's live server path (since their ribbon start, within the
		-- ribbon lifetime) is tested against nearby creatures; wrapped Pips and
		-- Cublooms huddle instead of fleeing (Herd.encircle). Server data only.
		local wraps={}
		for player,s in pairs(sessions) do
			if s.ready and s.biome==biome and s.loop and roundPlaying(s,_now) then
				local since=math.max(s.loop.ribbonStart,_now-LOOP_T.lifetime)
				local path={}
				for _,sample in ipairs(s.loop.path) do if sample.t>=since then table.insert(path,sample) end end
				if #path>=4 then
					local last=path[#path]
					table.insert(wraps,{userId=player.UserId,path=path,x=last.x,z=last.z})
				end
			end
		end
		shared.ribbons=wraps
		local cut={} -- [userId]=true once a ribbon was cut this tick
		local glow={}
		local leaders={} -- Crownlet court leaders (their crowns shine on the client)
		for _,c in pairs(herd) do
			if c.biome~=biome or c.claimed then continue end
			if c.kit and c.kit.court and c.kit.court.leader==c then table.insert(leaders,c.id) end
			if not c.legend and not c.firstSpark then
				for _,w in ipairs(wraps) do
					if (not c.starterOwner or c.starterOwner==w.userId) and (c.x-w.x)^2+(c.z-w.z)^2<=24*24 then
						if Herd.encircle(c,w.path,herdNow,Loop.enclosedFraction) then break end
					end
				end
			end
			if (c.expiresAt and herdNow>c.expiresAt) or c.finished then removeCreature(c); continue end
			local cctx=shared
			if c.starterOwner then cctx=owners[c.starterOwner] or {players={},blockers=ctx.blockers,boundary=ctx.boundary,
				clampInside=ctx.clampInside,pods=pods,speedScale=1} end
			if c.poseNext and herdNow>=c.poseNext then
				-- Only calm Sparks pose; a chased one tries again shortly.
				if c.state=="graze" or c.state=="perched" or c.state=="idle" then
					c.poseUntil=herdNow+c.poseFor
					c.poseNext=c.poseUntil+Collection.poseOffset(c.traits.r,c.seed+herdNow*0.37)
				else
					c.poseNext=herdNow+1.5
				end
			end
			local absY=nil
			if c.legend then
				-- Legends follow their own route script (Legends.luau), not a herd behaviour.
				Legends.step(c,step,herdNow)
				-- Borealynx: the lake marker it rests on, or glides or blinks to, glows.
				local lg=c.lg
				if c.legend=="borealynx" and lg and lg.points then
					local p=lg.points[lg.leg]
					if not lg.blinkAt and not (lg.pauseUntil and herdNow<lg.pauseUntil) then
						local n=lg.leg+lg.dir
						if n<1 or n>#lg.points then n=lg.leg-lg.dir end
						p=lg.points[n] or p
					end
					for id,f in pairs(ctx.habitat.features or {}) do
						if p and f.type=="lake_marker" and (f.x-p[1])^2+(f.z-p[2])^2<=9 then glow[id]=true end
					end
					glow.lakeOwned=true
				end
			elseif c.firstSpark then
				-- The First Spark flies its course (ZoneEvents); catchable only at rest.
				local fs=Zone.firstSparks[biome]
				if fs and fs.course then
					local x,z,y,catchable=ZoneEvents.coursePosition(fs.course,_now)
					c.x,c.z,c.catchable,absY=x,z,catchable,y
				else
					c.catchable=false
				end
			else
				Herd.step(c,cctx,step,herdNow)
				staticZap(c,players,herdNow)
				-- Prism Prickle spines / a rampaging Antlume cut ribbons they touch.
				for _,hit in ipairs(Herd.cuts(c,wraps,herdNow)) do
					if not cut[hit.userId] then
						local other,os2=sessionFor(hit.userId)
						if other and os2 and os2.loop then
							cut[hit.userId]=true
							LoopService.reset(loops,os2.loop,_now)
							Feedback:FireClient(other,{kind="RibbonCut",text="",extra={reason=hit.reason}})
							if hit.reason=="spines" then hintOnce(other,os2,"prickle_cut","SPINES! A Prism Prickle cut your ribbon - loop it while its spines are IN")
							else hintOnce(other,os2,"antlume_cut","CHARGE! The Antlume cut your ribbon - loop it while it's WINDED") end
						end
					end
				end
			end
			local g=GroundMap.height(arena.ground,c.x,c.z,absY and absY+0.5 or nil)
			c.g=g
			if absY then c.height=math.max(0,absY-g)+0.5 end
			c.position=arena.origin+Vector3.new(c.x,g+(c.height or 0),c.z)
			-- 0.5 s history at the snapshot ticks for lag-compensated loop resolution.
			LoopService.pushHistory(c.history,herdNow,c.x,c.z,g,c.catchable~=false)
			if c.glowPerch and c.perches then glow[c.perches[c.glowPerch].id]=true end
			if c.glowFeature then glow[c.glowFeature]=true end
		end
		-- Landing telegraphs: a Flutterwink's target perch, a Zip Tail's next rest
		-- stone, a Dune Fin's next mound and the Borealynx's lake marker glow
		-- ahead of time (Glow attribute; Decor animates them on the client). Lake
		-- markers are only written while a Borealynx is out, then reset once.
		if arena.model then
			if not ctx.glowModels then
				ctx.glowModels,ctx.lakeIds={},{}
				local ids={}
				for _,perch in ipairs(ctx.habitat.perches) do table.insert(ids,perch.id) end
				for id,f in pairs(ctx.habitat.features or {}) do
					if f.type=="rest_stone" or f.type=="mound" or f.type=="lake_marker" then table.insert(ids,id) end
					if f.type=="lake_marker" then ctx.lakeIds[id]=true end
				end
				for _,id in ipairs(ids) do
					local model=arena.model:FindFirstChild(id) or arena.model:FindFirstChild(id,true)
					if model then ctx.glowModels[id]=model end
				end
			end
			local lakes=glow.lakeOwned==true or ctx.lakeLit==true
			for id,model in pairs(ctx.glowModels) do
				if (lakes or not ctx.lakeIds[id]) and (model:GetAttribute("Glow")==true)~=(glow[id]==true) then
					model:SetAttribute("Glow",glow[id]==true)
				end
			end
			ctx.lakeLit=glow.lakeOwned==true
			table.sort(leaders)
			local tag=table.concat(leaders,",")
			if ctx.leaderTag~=tag then ctx.leaderTag=tag; arena.model:SetAttribute("CrownletLeaders",tag) end
		end
	end
end
-- HerdNet v2 broadcast: one packet list per player (shared creatures plus that
-- player's own private starters). Grazing creatures with nobody within 40 studs
-- go in every third packet.
function broadcastHerd(herdNow)
	for player,s in pairs(sessions) do
		local ctx=s.ready and herdCtx[s.biome]
		if not ctx or player.Parent~=Players then continue end
		local arena=world.arenas[s.biome]
		local players=playersIn(s.biome)
		local entries={}
		for _,c in pairs(herd) do
			if c.biome~=s.biome or c.claimed or c.firstSpark then continue end -- the client draws the First Spark from its course
			if c.starterOwner and c.starterOwner~=player.UserId then continue end
			if c.trialOwner and c.trialOwner~=player.UserId then continue end
			if c.state=="graze" and not c.starterOwner then
				local near=false
				for _,p in ipairs(players) do if (p.x-c.x)^2+(p.z-c.z)^2<1600 then near=true; break end end
				if not near and (herdTick+c.id)%3~=0 then continue end
			end
			local flags=0
			if c.state=="flee" or c.state=="scatter" or c.state=="charging" or c.state=="lapping" or c.state=="rampage" then flags+=HerdNet.Flags.fleeing end
			if c.state=="dazed" then flags+=HerdNet.Flags.dazed end
			if c.golden then flags+=HerdNet.Flags.golden end
			if c.state=="charging" then flags+=HerdNet.Flags.runner end
			if c.state=="alert" or c.state=="crouch" or c.state=="lean" or c.state=="tucked" or c.state=="puff" or c.state=="spinup"
				or c.state=="rear" or c.state=="skid" or c.state=="set" or c.state=="diving" then flags+=HerdNet.Flags.startled end
			if c.trialOwner then flags+=HerdNet.Flags.trial end
			if c.starterOwner then flags+=HerdNet.Flags.private end
			if c.poseUntil and herdNow<c.poseUntil then flags+=HerdNet.Flags.posing end
			table.insert(entries,{id=c.id,x=c.x,z=c.z,heading=c.heading or 0,flags=flags,species=c.def.id,
				state=CODES[c.state] or 0,height=c.height or 0,traits=Traits.toByte(c.traits)})
		end
		for _,packet in ipairs(HerdNet.pack(s.biome,herdNow,entries)) do HerdFeed:FireClient(player,packet) end
		if arena then s.herdArena=s.biome end
	end
end
local podiumCycle={}
-- Server heartbeat cost (Build 2 performance pass): averaged per second and sent
-- to clients for the Studio-only F8 overlay.
local heartbeatTick
-- BEGIN STORMS (hype release H3). Schedule from Storm.luau (same on every server).
local function stormBurst(biome,ctx,mode,duration)
	local pool={}
	for _,def in ipairs(DesignCreatures.species) do if (def.biome or 1)==biome then table.insert(pool,def) end end
	if #pool==0 then pool={DesignCreatures.byId.pip} end
	local spots={}
	for _,h in pairs(ctx.habitat.habitats) do table.insert(spots,h) end
	if #spots==0 then return 0 end
	table.sort(spots,function(a,b) return a.id<b.id end)
	local herdNow=arenaClock()
	local count=if mode=="mega" then Config.Storm.megaBurst else Config.Storm.burst
	for i=1,count do
		local def=pool[random:NextInteger(1,#pool)]
		local spot=spots[random:NextInteger(1,#spots)]
		local a=random:NextNumber(0,math.pi*2)
		local r=(spot.r or 4)*0.5
		-- Mega Storm: the first Spark of each burst is a guaranteed Mythic.
		local traits=if mode=="mega" and i==1 then {r=6,s=3,m=1} else nil
		makeCreature(biome,def,spot.x+math.cos(a)*r,spot.z+math.sin(a)*r,{extra=true,traitMode=mode,traits=traits,
			home={x=spot.x,z=spot.z,r=spot.r or 6},perches=if def.behavior=="percher" then ctx.habitat.perches else nil,
			expiresAt=herdNow+duration+10,event="storm"})
	end
	return count
end
local function updateStorm()
	if not Config.Storm.enabled then return end
	local mode,endsAt=Storm.at(os.time())
	if stormState.forced~=nil and os.time()<stormState.forcedUntil then
		mode,endsAt=stormState.forced,stormState.forcedUntil
	elseif stormState.forced~=nil then
		stormState.forced=nil
	end
	if mode==stormState.mode then return end
	stormState.mode=mode
	for biome=1,#world.arenas do stormModes[biome]=mode end
	for _,s in pairs(sessions) do s.incomeDirty=true end
	local text
	if mode then
		local duration=math.max(10,(endsAt or os.time())-os.time())
		-- Burst in every zone with a player present (any phase: a storm can start
		-- during the results intermission).
		local occupied={}
		for _,s in pairs(sessions) do if s.ready and s.mode~="trial" then occupied[s.biome]=true end end
		for biome,ctx in pairs(herdCtx) do
			if occupied[biome] then stormBurst(biome,ctx,mode,duration) end
		end
		text=if mode=="mega" then "MEGA STORM! Income x3 and a MYTHIC Spark in every zone!" else "SPARK STORM! Rare Sparks for 60 seconds!"
	else
		local nextAt=Storm.nextStart(os.time())
		text="The storm passes. Next one in "..math.ceil(((nextAt or os.time())-os.time())/60).." min"
	end
	for player,s in pairs(sessions) do
		if s.ready then feedback(player,"Storm",text,nil,nil,{mode=mode}); send(player,s) end
	end
end
-- END STORMS
-- RISK (2026-12-18; owner: "places to fall through and respawn ... lose what you
-- have"). Rules in Shared/Risk.luau; Zone functions keep Main under 200 locals.
-- Only CARRIED Sparks are ever at stake, and they land where anyone can recatch
-- them; banked score, pen, album, cash and upgrades are never touched.
-- (Required here, outside the blocks tests/test_spark_gameplay_integration.py
-- extracts; scatter() checks Zone.Risk before using it.)
Zone.Risk=require(Shared.Risk)
Zone.riskLabels={hay="HAY BALE",boulder="BOULDER",lantern="LANTERN"}
-- A fall into a chasm, checked each tick BEFORE validApproach (whose below-floor
-- rescue would otherwise respawn the player at the spawn with nothing spilled).
-- -> true when the player fell (and has been respawned on the checkpoint pad).
function Zone.fallCheck(player,s,root,now)
	local arena=world.arenas[s.biome]
	if not arena or not arena.def or not s.motion then return false end
	local rel=root.Position-arena.origin
	local h=Zone.Risk.fall(arena.def,rel.X,rel.Y,rel.Z)
	if not h then return false end
	local carried=#s.carry
	if s.challenge then Challenge.miss(s.challenge,now,"fall") end
	local spilled,marks=0,{}
	if carried>0 then
		local spots=Zone.Risk.spill(arena.def,h,rel.X,rel.Z,carried)
		spilled=scatter(player,s,carried,root.Position,spots)
		for i=1,math.min(spilled,#spots) do
			table.insert(marks,arena.origin+Vector3.new(spots[i].x,GroundMap.surface(arena.def,spots[i].x,spots[i].z)+0.3,spots[i].z))
		end
	end
	local cp=Zone.Risk.checkpoint(h,rel.X,rel.Z)
	local y=GroundMap.surface(arena.def,cp.x,cp.z)+3.2
	local at=arena.origin+Vector3.new(cp.x,y,cp.z)
	-- Respawn facing the hole, so the spilled Sparks on its rim are in view.
	local look=arena.origin+Vector3.new(h.cx,y,h.cz)
	s.respawnAt=if (look-at).Magnitude>0.5 then CFrame.lookAt(at,look) else CFrame.new(at)
	teleport(player,s)
	s.motion.blockedUntil=now+Zone.Risk.QUARANTINE; s.suspiciousUntil=now+Zone.Risk.QUARANTINE
	s.riskShieldUntil=now+Zone.Risk.SHIELD
	s.zapImmuneUntil=math.max(s.zapImmuneUntil or 0,now+Zone.Risk.SHIELD)
	s.falls=(s.falls or 0)+1
	Feedback:FireClient(player,{kind="RibbonCut",text="",extra={}})
	feedback(player,"Fell",if spilled>0 then string.format("You fell! %d Spark%s spilled at the edge - grab them back!",spilled,if spilled==1 then "" else "s")
		else "You fell! Back on the pad - nothing lost",nil,at,{spilled=spilled,spots=marks,chasm=h.id,theme=h.theme,shield=Zone.Risk.SHIELD,falls=s.falls})
	analytics.custom(player,"chasm_fall",1)
	send(player,s)
	return true
end
-- Charging stampede runners in a biome at their NOMINAL spots (route + lane, before
-- the swerve round a body), cached per herd tick.
Zone.runnerCache={}
function Zone.runners(biome,herdNow)
	local cache=Zone.runnerCache[biome]
	if cache and cache.at==herdNow then return cache.list end
	local list={}
	for _,c in pairs(herd) do
		if c.biome==biome and c.event=="stampede" and c.state=="charging" and not c.claimed and c.route then
			local x,z,hx,hz,done=Herd.alongRoute(c.route,(c.routeT or 0)-(c.lag or 0))
			if not done and x then table.insert(list,{x=x-hz*(c.lane or 0),z=z+hx*(c.lane or 0),hx=hx,hz=hz}) end
		end
	end
	Zone.runnerCache[biome]={at=herdNow,list=list}
	return list
end
-- The server grants the knockback's movement budget like a dash (the player's own
-- client applies the slide: it owns its character).
function Zone.knock(player,s,now,dx,dz,strength)
	if s.motion then s.motion.dashStarted=now; s.motion.dashUntil=now+0.6 end
	Feedback:FireClient(player,{kind="Bumped",text="",extra={dir=Vector3.new(dx,0,dz),strength=strength}})
end
-- Moving obstacles and the stampede trample, for an accepted player in a round.
function Zone.riskTick(player,s,root,now)
	local arena=world.arenas[s.biome]
	if not arena or not arena.def or s.mode=="trial" then return end
	if now<(s.riskShieldUntil or 0) then return end
	local rel=root.Position-arena.origin
	local fresh=(s.profile.totalBanked or 0)<3 -- new players: knocked, never robbed
	if now>=(s.obstacleImmuneUntil or 0) and now>=(s.zapImmuneUntil or 0) then
		local clock=arenaClock()-Zone.Risk.LAG
		for _,o in ipairs(Zone.Risk.obstacles(arena.def)) do
			local hitNow,kx,kz=Zone.Risk.obstacleHit(o,clock,rel.X,rel.Y,rel.Z)
			if hitNow then
				s.obstacleImmuneUntil=now+Zone.Risk.OBSTACLE_IMMUNE
				Zone.knock(player,s,now,kx,kz,Zone.Risk.KNOCK)
				local label=Zone.riskLabels[o.theme or ""] or "BONK"
				if fresh or #s.carry==0 then
					s.zapImmuneUntil=now+1.5
					feedback(player,"Zap",label.."! Watch its track",nil,root.Position,{lost=0,scattered=0,tags={label},obstacle=o.id})
				else
					hit(player,s,now,root.Position,label)
				end
				analytics.custom(player,"obstacle_hit",1)
				return
			end
		end
	end
	-- Trample: in the column's path, feet on the ground, not dashing.
	if now>=(s.trampleImmuneUntil or 0) and EV_STAMPEDE then
		local dashing=s.motion~=nil and s.motion.dashUntil~=nil and now<=s.motion.dashUntil+0.05
		local g=GroundMap.height(arena.ground,rel.X,rel.Z,rel.Y-2.5)
		if rel.Y-3-g<2.5 then
			local trampled,dx,dz=Zone.Risk.trample(rel.X,rel.Z,dashing,false,Zone.runners(s.biome,now))
			if trampled then
				s.trampleImmuneUntil=now+Zone.Risk.TRAMPLE_IMMUNE
				Zone.knock(player,s,now,dx,dz,Zone.Risk.TRAMPLE_KNOCK)
				s.slowUntil=now+Zone.Risk.TRAMPLE_DAZE
				local _,humanoid=rootOf(player)
				if humanoid then
					humanoid.WalkSpeed=speed(s)
					task.delay(Zone.Risk.TRAMPLE_DAZE+0.05,function()
						if sessions[player]==s and humanoid.Parent and os.clock()>=(s.slowUntil or 0)-0.01 then humanoid.WalkSpeed=speed(s) end
					end)
				end
				if s.challenge then Challenge.miss(s.challenge,now,"trample") end
				local scattered=if fresh then 0 else scatter(player,s,math.min(Zone.Risk.TRAMPLE_SPILL,#s.carry),root.Position)
				feedback(player,"Trampled",if scattered>0 then string.format("TRAMPLED! %d Spark%s scattered - dash through or get clear",scattered,if scattered==1 then "" else "s")
					else "TRAMPLED! Dash through the herd or get clear",nil,root.Position,
					{scattered=scattered,seconds=Zone.Risk.TRAMPLE_DAZE,dir=Vector3.new(dx,0,dz)})
				if scattered>0 then send(player,s) end
				analytics.custom(player,"trampled",1)
			end
		end
	end
end
-- Crumbling crossings: each slab is a Risk.crumbleStep tile. Stepped on -> "shake"
-- (attribute; the client shakes it) -> 0.6 s later "down" (no collision, hidden:
-- whoever still stands there falls into the chasm and fallCheck spills and
-- respawns them) -> 4 s later "solid" again. Built lazily from the world.
function Zone.crumbleTick(now)
	if not Zone.slabs then
		Zone.slabs={}
		for biome,arena in ipairs(world.arenas) do
			if arena.def and arena.model then
				for _,d in ipairs(GroundMap.crossings(arena.def)) do
					local m=arena.model:FindFirstChild(d.id)
					local seg=d.len/d.tiles
					for i=1,d.tiles do
						local slab=m and m:FindFirstChild("Slab"..i)
						if slab then
							table.insert(Zone.slabs,{biome=biome,origin=arena.origin,d=d,a0=seg*(i-1),a1=seg*i,part=slab,
								crack=slab:FindFirstChild("Crack"),state="solid"})
						end
					end
				end
			end
		end
	end
	if #Zone.slabs==0 then return end
	local bodies={}
	for player,s in pairs(sessions) do
		if s.ready and s.mode~="trial" then
			local root=rootOf(player)
			if root then
				bodies[s.biome]=bodies[s.biome] or {}
				table.insert(bodies[s.biome],root.Position)
			end
		end
	end
	for _,t in ipairs(Zone.slabs) do
		local occupied=false
		for _,p in ipairs(bodies[t.biome] or {}) do
			local rx,rz=p.X-t.origin.X-t.d.ax,p.Z-t.origin.Z-t.d.az
			local along=rx*t.d.ux+rz*t.d.uz
			local up=p.Y-t.origin.Y-t.d.y
			if along>=t.a0-0.6 and along<=t.a1+0.6 and math.abs(rz*t.d.ux-rx*t.d.uz)<=t.d.half+0.6 and up>0.5 and up<5.5 then occupied=true end
		end
		local state,changed=Zone.Risk.crumbleStep(t,now,occupied)
		if changed then
			t.part:SetAttribute("Crumble",state)
			if state~="shake" then
				local solid=state=="solid"
				t.part.CanCollide=solid; t.part.CanQuery=solid
				t.part.Transparency=if solid then 0 else 1
				if t.crack then t.crack.Transparency=t.part.Transparency end
			end
		end
	end
end
-- Daredevil ledge: while someone plays a round in an arena, a Rare-or-better native
-- Spark appears on a chasm's far rim every Risk.DAREDEVIL.every seconds (one at a
-- time, tethered to the ledge, gone after `life`). Ringing it means hugging the drop.
function Zone.daredevilTick(now)
	if now<(Zone.ddNext or 0) then return end
	Zone.ddNext=now+1
	Zone.dd=Zone.dd or {}
	local D=Zone.Risk.DAREDEVIL
	for biome,arena in ipairs(world.arenas) do
		local pits=arena.def and herdCtx[biome] and GroundMap.chasms(arena.def)
		if pits and #pits>0 then
			local st=Zone.dd[biome]
			if not st then st={next=now+D.every/2,turn=0}; Zone.dd[biome]=st end
			if st.c and (st.c.claimed or herd[st.c.id]~=st.c) then st.c=nil; st.next=now+D.every end
			local present=false
			for _,entry in ipairs(Zone.arenaSessions(biome)) do if scoredRound(entry.s,now) then present=true end end
			if not present then st.next=math.max(st.next,now+D.every/2) end
			if present and not st.c and now>=st.next then
				st.turn+=1
				local h=pits[(st.turn-1)%#pits+1]
				local x,z=Zone.Risk.ledge(arena.def,h)
				local kinds=Zone.STAMPEDE_KINDS[biome] or Zone.STAMPEDE_KINDS[1]
				local def=DesignCreatures.byId[kinds[(st.turn-1)%#kinds+1]]
				st.next=now+D.every
				if x and def then
					local c=makeCreature(biome,def,x,z,{extra=true,event="daredevil",home={x=x,z=z,r=D.tether},expiresAt=arenaClock()+D.life})
					if c.traits.r<D.rarity then
						c.traits=Traits.clean({r=D.rarity,s=c.traits.s,m=c.traits.m})
						c.rarityFlee=Traits.RARITIES[D.rarity].flee; c.wary=D.rarity
					end
					st.c=c
					Zone.tellArena(biome,"Event",string.format("DAREDEVIL SPARK on the edge of the %s! Ring it - mind the drop",
						if h.theme=="rift" then "rift" elseif h.theme=="ice" then "ice hole" else "sinkhole"),
						{event="daredevil",chasm=h.id,position=arena.origin+Vector3.new(x,GroundMap.surface(arena.def,x,z),z),creature=c.id})
				end
			end
		end
	end
end
RunService.Heartbeat:Connect(function(dt)
	local t0=os.clock()
	heartbeatTick(dt)
	local cost=(os.clock()-t0)*1000
	heartbeatCost.sum+=cost; heartbeatCost.count+=1; heartbeatCost.max=math.max(heartbeatCost.max,cost)
	if t0-heartbeatCost.windowAt>=1 then
		heartbeatCost.avg=heartbeatCost.sum/math.max(1,heartbeatCost.count); heartbeatCost.peak=heartbeatCost.max
		heartbeatCost.sum,heartbeatCost.count,heartbeatCost.max,heartbeatCost.windowAt=0,0,0,t0
	end
end)
heartbeatTick=function(dt)
	if lifecycle.closing then return end
	accumulator+=dt
	if accumulator<0.1 then return end
	local step=math.min(accumulator,0.25); accumulator=0
	local now=os.clock()
	if now-stormState.checkedAt>=1 then stormState.checkedAt=now; updateStorm() end
	Zone.crumbleTick(now); Zone.daredevilTick(now)
	for player,s in pairs(sessions) do
		if not s.ready then continue end
		if not Lifecycle.leaseValid(persistence:leaseDeadline(player.UserId),os.time()) then haltForLease(player,s,"acknowledged lease expired"); continue end
		-- Hype release: pen income accrues every tick (server time, never client input).
		do
			local t=s.profile.tycoon
			local rate=incomeRate(player,s)
			if rate>0 then Tycoon.addCash(t,rate*step); s.cashTick=(s.cashTick or 0)+step end
			s.profile.lastSeen=os.time()
			s.statsTick=(s.statsTick or 0)+step
			if s.statsTick>=1 then s.statsTick=0; updateLeaderstats(player,s) end
			if s.penDirty and pens then
				s.penDirty=false
				pens:publish(player,Tycoon.sorted(t,TYCOON_CATALOG),rate,Traits.money)
				send(player,s)
			elseif (s.cashTick or 0)>=10 then
				-- Periodic resync; clients predict cash from rate between states.
				s.cashTick=0; Lifecycle.markDirty(s); send(player,s)
			end
		end
		-- Observe secured score before this tick's banking; missed historical splits stay absent.
		if scoredRound(s,now) and (s.fullRound or s.mode=="trial") then Challenge.checkpoint(s.challenge,now-s.started) end
		-- Settle expired rounds before movement/hazards: no post-deadline captures or penalties.
		settleRound(player,s,now)
		-- Intermission over: everyone in Results starts the next shared round together.
		if s.phase=="Results" and s.resultsUntil and now>=s.resultsUntil then
			if s.sitOut then s.phase="SitOut"; send(player,s)
			else beginRound(player,s,Cycle.fullRound(arenaClock())) end
		end
		if scoredRound(s,now) and s.mode~="trial" then
			-- Round beats (events.json): GRAZE / GATHER / STAMPEDE / GOLDEN FINALE.
			local beat=beatAt(arenaClock())
			if s.eventPhase~=nil and s.eventPhase~=beat.name then feedback(player,"Round",beat.name) end
			s.eventPhase=beat.name
		end
		local root,humanoid=rootOf(player)
		if root and humanoid then
			local arena=world.arenas[s.biome]
			-- Risk: a chasm fall is caught first (spill + checkpoint), never the generic rescue.
			local fell=humanoid.Health>0 and Zone.fallCheck(player,s,root,now)
			local accepted=not fell and validApproach(player,s)
			if accepted and not s.active and s.startPos and roundPlaying(s,now) and (root.Position-s.startPos).Magnitude>10 then s.active=true end
			if s.loop and accepted and roundPlaying(s,now) then
				-- Server path (WP-04): accepted positions only, arena-relative, with the
				-- ground level of the layer under the player (jumps/bounces keep g).
				local rel=root.Position-arena.origin
				local g=GroundMap.height(arena.ground,rel.X,rel.Z,rel.Y-2.5)
				local previous=LoopService.record(loops,s.loop,rel.X,rel.Z,now,g)
				-- Run-through bank rings: the path segment crossed a ring (radius 5).
				if previous and #s.carry>0 then
					for _,ring in ipairs(arena.bankRings or {}) do
						if LoopService.crossesRing(previous.x,previous.z,rel.X,rel.Z,ring) then
							s.bankRing=ring.id; bank(player,s,false); break
						end
					end
				end
				for _,claim in ipairs(LoopService.due(loops,s.loop,now)) do
					local head={x=rel.X,z=rel.Z,t=now,g=g}
					local ok,reason,serverArea=LoopService.validate(loops,s.loop,claim,now,arena.bounds,head)
					if ok then
						handleLoop(player,s,claim,now,serverArea)
					else
						s.exploit.loopRejected=(s.exploit.loopRejected or 0)+1
						feedback(player,"Loop","",nil,nil,{caught={},escaped={},points=0,techs={},overflow=0,rejected=true,reason=reason})
					end
				end
			end
			if accepted and roundPlaying(s,now) then
				if Slice.on("static_puff") then updateStatics(player,s,root,now,step) end
				updateTrial(player,s,now)
			elseif s.staticCount and s.staticCount>0 and not roundPlaying(s,now) then
				clearPersonal(player,s)
			end
			-- Shared 1.5s immunity: a static zap and a sweep can never stack in one moment.
			if accepted and roundPlaying(s,now) and now>=(s.hazardNext or 0) and now>=(s.zapImmuneUntil or 0) then
				local hazard=hazardFor(s,now)
				if hazard.active then
					local center=arena.origin+Vector3.new(hazard.x,0,hazard.z)
					local delta=root.Position-center
					if Vector3.new(delta.X,0,delta.Z).Magnitude<hazard.radius and math.abs(delta.Y)<5 then
						s.hazardNext=now+2.5
						hit(player,s,now,root.Position,"BUMP")
					end
				end
			end
			if accepted and roundPlaying(s,now) then Zone.riskTick(player,s,root,now) end
			if not arena.bankRings and accepted and roundPlaying(s,now) and (root.Position-arena.bank).Magnitude<10 then bank(player,s,false) end
		end
	end
	local clockNow=arenaClock()
	local herdNow=clockNow
	-- Herd (WP-06): Habitat respawns, then each creature's species state machine.
	stepEvents(herdNow)
	stepHerd(step,herdNow,now)
	-- Shared buzzer passed: build each arena's positive podium from this cycle's rounds.
	local cycleNow=Cycle.at(clockNow)
	if cycleNow.index~=remixCycle and cycleNow.phase=="Intermission" or remixCycle<0 then
		-- The remix may change only in an intermission (Monday 00:00 UTC rollover).
		remixCycle=cycleNow.index; currentRemix=Remix.current(os.time())
	end
	if cycleNow.phase=="Intermission" then
		for biome=1,SHARED_ARENAS do
			if podiumCycle[biome]~=cycleNow.index then
				local entries={}
				for _,s in pairs(sessions) do
					if s.lastSummary and s.lastSummary.cycle==cycleNow.index and s.lastSummary.biome==biome then table.insert(entries,s.lastSummary) end
				end
				if #entries>0 then
					podiumCycle[biome]=cycleNow.index
					podiums[biome]={cycle=cycleNow.index,awards=Cycle.awards(entries)}
					for _,award in ipairs(podiums[biome].awards) do
						local winner=sessionFor(award.userId)
						if winner then analytics.custom(winner,"podium_award",1) end
					end
					for player,s in pairs(sessions) do
						if s.ready and s.biome==biome and (s.phase=="Results" or s.phase=="SitOut") then send(player,s) end
					end
				end
			end
		end
	end
	Desire.flushSpawns()
	broadcastHerd(herdNow)
	if now-networkAt>=0.5 then
		networkAt=now
		for player,s in pairs(sessions) do send(player,s) end
	end
end

task.spawn(function()
	while task.wait(30) and not lifecycle.closing do
		for player,s in pairs(sessions) do
			if not s.ready or s.saving then continue end
			s.saving=true; s.saveStatus="Saving"
			task.spawn(function()
				-- Save even clean profiles to renew the cross-server lease.
				local snapshotRevision=s.revision
				local ran,ok,status=pcall(function() return persistence:save(player.UserId,s.profile) end)
				if not ran then warn("[Spark] unexpected save error: "..tostring(ok)); ok=false; status="unavailable" end
				s.saving=false
				Lifecycle.saveResult(s,ok,snapshotRevision,RunService:IsStudio())
				if not ok then
					if status=="lease-lost" or status=="not-loaded" then haltForLease(player,s,status)
					else warn("[Spark] save failed "..tostring(status)) end
				end
				if sessions[player]==s then send(player,s) end
			end)
		end
	end
end)
-- Leaderboard refresh: bounded to one read per board every 120s, names cached.
local nameCache={}
local function nameOf(userId)
	if nameCache[userId] then return nameCache[userId] end
	local ok,name=pcall(function() return Players:GetNameFromUserIdAsync(userId) end)
	nameCache[userId]=if ok and type(name)=="string" then name else "Player"
	return nameCache[userId]
end
-- Daily Stampede board (D16): every arena's records board shows today's top 5.
-- One sorted read per refresh: every 120 s, or 15 s after an improved submit.
task.spawn(function()
	task.wait(5)
	local lastRefresh=-math.huge
	while not lifecycle.closing do
		local day=Trial.day(os.time())
		if dailyDirty or os.clock()-lastRefresh>=120 or leaderboard.daily.day~=day then
			dailyDirty=false; lastRefresh=os.clock()
			local rows=leaderboard.refreshDaily(day,nameOf)
			for index=1,#world.arenas do
				World.setRecords(world.arenas[index].records,rows,nil,"DAILY STAMPEDE • TODAY'S TOP 5")
			end
		end
		task.wait(15)
	end
end)
game:BindToClose(function()
	lifecycle.closing=true
	lifecycle.deadline=os.clock()+25
	for player,s in pairs(sessions) do
		if not s.profile or s.leaseLost then continue end
		task.spawn(finalize,player,s)
	end
	-- Includes detached PlayerRemoving saves and loads that may acquire a lease late.
	while Lifecycle.pending(lifecycle)>0 and os.clock()<lifecycle.deadline do task.wait(0.1) end
	local pending=Lifecycle.pending(lifecycle)
	if pending>0 then warn("[Spark] shutdown deadline: "..pending.." load/final-save operations remain unconfirmed") end
end)
print("[Spark] Staged build booted; 3 arenas + Trial Grounds, 54 moving Sparks; publishing remains unauthorized")
