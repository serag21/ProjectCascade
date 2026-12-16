-- Zone events (2026-12-14): Fizz Geysers, Aurora Starfall, Legends schedule and
-- movement, and the First Spark contest rules (schedule, course, photo finish,
-- crown, daily cap). Pure modules only; Main's wiring is covered by ScenarioV.
local ZoneEvents=require("../game/ReplicatedStorage/Spark/ZoneEvents")
local Legends=require("../game/ReplicatedStorage/Spark/Legends")
local Arenas=require("../game/ReplicatedStorage/Spark/Design/Arenas")
local Creatures=require("../game/ReplicatedStorage/Spark/Design/Creatures")
local assertions=0
local function check(c,m) assertions+=1; assert(c,m) end
local function equal(a,b,m) check(a==b,(m or "Mismatch")..": "..tostring(a).." ~= "..tostring(b)) end
local function near(a,b,eps,m) check(math.abs(a-b)<=(eps or 1e-6),(m or "Not near")..": "..tostring(a).." vs "..tostring(b)) end

local function featuresOf(def,kind)
	local list={}
	for _,f in ipairs(def.features) do if f.type==kind then table.insert(list,{id=f.id,x=f.x,z=f.z}) end end
	return list
end
local function routeOf(def,id)
	for _,r in ipairs(def.routes) do if r.id==id then return r end end
	return nil
end

-- Deterministic shuffle: a permutation, same for the same seed, varies by seed.
do
	local seen={}
	for seed=0,40 do
		local order=ZoneEvents.shuffled(5,seed)
		local hit={}
		for _,i in ipairs(order) do check(i>=1 and i<=5 and not hit[i],"permutation "..seed); hit[i]=true end
		local again=ZoneEvents.shuffled(5,seed)
		for i=1,5 do equal(order[i],again[i],"same seed same order") end
		seen[table.concat(order,",")]=true
	end
	local distinct=0; for _ in pairs(seen) do distinct+=1 end
	check(distinct>=10,"seeds give varied orders ("..distinct..")")
end

-- Fizz Geysers: 3 distinct Canyon geysers, 4 s apart from t=30, 3 s telegraph each.
do
	local geysers=featuresOf(Arenas.canyon,"geyser")
	equal(#geysers,5,"canyon has five geysers")
	local picks={}
	for cycle=0,30 do
		local plan=ZoneEvents.geyserPlan(cycle,geysers)
		equal(#plan,3,"three eruptions")
		local ids={}
		for i,g in ipairs(plan) do
			check(not ids[g.id],"distinct geysers"); ids[g.id]=true
			near(g.eruptAt,30+(i-1)*4,1e-9,"eruption time")
			near(g.eruptAt-g.warnAt,3,1e-9,"3 s telegraph")
			check(g.eruptAt<55-6,"eruptions finish before the Stampede telegraph")
			picks[g.id]=(picks[g.id] or 0)+1
		end
	end
	for _,g in ipairs(geysers) do check((picks[g.id] or 0)>0,"every geyser erupts some cycle: "..g.id) end
	equal(#ZoneEvents.geyserPlan(1,{}),0,"no geysers, no plan")
	-- Landing: 10 studs from the geyser toward the centre, cluster within 5.
	for _,g in ipairs(geysers) do
		local cx,cz=ZoneEvents.landing(g.x,g.z,1,1)
		near(math.sqrt((cx-g.x)^2+(cz-g.z)^2),ZoneEvents.Geysers.land,1e-6,"landing distance")
		check(math.sqrt(cx*cx+cz*cz)<math.sqrt(g.x*g.x+g.z*g.z),"lands toward the bowl centre")
		for slot=1,4 do
			local x,z=ZoneEvents.landing(g.x,g.z,slot,4)
			check(math.sqrt((x-cx)^2+(z-cz)^2)<=ZoneEvents.Geysers.cluster/2+1e-6,"cluster radius")
		end
	end
	local x,z=ZoneEvents.landing(0,0,1,1)
	check(x==x and z==z,"landing at the centre is finite")
end

-- Starfall: six stars 2.5 s apart from t=30 at Aurora's anchors, 2 s rings, no overlap.
do
	local anchors={}
	for _,a in ipairs(Arenas.aurora.eventAnchors) do if a.event=="starfall" then table.insert(anchors,{id=a.id,x=a.x,z=a.z}) end end
	equal(#anchors,6,"six aurora starfall anchors")
	for cycle=0,12 do
		local plan=ZoneEvents.starfallPlan(cycle,anchors)
		equal(#plan,6,"six stars")
		local used={}
		for i,s in ipairs(plan) do
			near(s.impactAt,30+(i-1)*2.5,1e-9,"impact time")
			near(s.impactAt-s.warnAt,2,1e-9,"2 s ring")
			if i>1 then check(s.warnAt>=plan[i-1].impactAt,"one ring at a time") end
			used[s.id]=true
		end
		local n=0; for _ in pairs(used) do n+=1 end
		equal(n,6,"each anchor once per cycle")
	end
end

-- Legends: every 4th cycle, countdown, share floor.
do
	local due=0
	for cycle=0,39 do
		if ZoneEvents.legendDue(cycle) then due+=1; equal(cycle%4,3,"slot 3"); equal(ZoneEvents.legendIn(cycle),0,"due now") end
	end
	equal(due,10,"one Legend per 4 cycles")
	equal(ZoneEvents.legendIn(0),3,"three rounds away"); equal(ZoneEvents.legendIn(4),3,"wraps")
	equal(ZoneEvents.legendIn(2),1,"next round")
	-- When a Legend leaves: four rounds after a scheduled visit, fewer after an
	-- off-schedule one (first meeting / F3), and always landing on a real slot.
	equal(ZoneEvents.legendAfter(3),4,"scheduled visit: four rounds")
	equal(ZoneEvents.legendAfter(2),1,"off-schedule the round before a slot: next round")
	equal(ZoneEvents.legendAfter(0),3,"off-schedule just after a slot")
	equal(ZoneEvents.legendAfter(0/0),3,"NaN cycle is safe"); equal(ZoneEvents.legendAfter(-5),3,"negative cycle is safe")
	for cycle=0,23 do
		local n=ZoneEvents.legendAfter(cycle)
		check(n>=1 and n<=4 and ZoneEvents.legendDue(cycle+n),"next Legend after cycle "..cycle.." lands on a slot")
		for k=1,n-1 do check(not ZoneEvents.legendDue(cycle+k),"no slot skipped after cycle "..cycle) end
	end
	check(not ZoneEvents.legendDue(-1) and not ZoneEvents.legendDue(0/0),"bad cycles never due")
	-- Solo-completable: one wrap fewer alone (min 2); the design count with company.
	for _, legend in ipairs(Creatures.legends) do
		equal(ZoneEvents.legendWraps(legend.wraps,2),legend.wraps,legend.id.." with company")
		equal(ZoneEvents.legendWraps(legend.wraps,4),legend.wraps,legend.id.." with four")
		equal(ZoneEvents.legendWraps(legend.wraps,1),math.max(2,legend.wraps-1),legend.id.." alone")
	end
	equal(ZoneEvents.legendWraps(2,1),2,"never below 2")
	equal(ZoneEvents.legendWraps(0/0,1),2,"NaN design count is safe")
	equal(ZoneEvents.legendWraps(99,3),8,"capped")
	equal(ZoneEvents.legendShare(60,4,4),60,"solo gets full value")
	equal(ZoneEvents.legendShare(60,1,4),30,"one of four gets the 50% floor")
	equal(ZoneEvents.legendShare(60,3,4),45,"three of four")
	equal(ZoneEvents.legendShare(60,0,4),0,"no wrap, no share")
	equal(ZoneEvents.legendShare(60,1,0),0,"guarded")
	local L=ZoneEvents.Legend
	check(L.start+L.window<=110,"Legend window ends before the buzzer")
	check(L.toastAt<L.start,"announced first")
end

-- Legend movement: each Legend follows its route, reacts to wraps, never NaN.
do
	for _,legend in ipairs(Creatures.legends) do
		local def=({Arenas.meadow,Arenas.canyon,Arenas.aurora})[legend.biome]
		local K=Legends.K[legend.id]
		check(K~=nil,"tuning for "..legend.id)
		local route=routeOf(def,K.route)
		check(route~=nil and #route.points>=2,"route exists: "..K.route)
		local c=Legends.new(legend.id,route.points,0)
		check(c~=nil,"spawn "..legend.id)
		local t=0
		local moved=0
		local lastX,lastZ=c.x,c.z
		for i=1,400 do
			t=i*0.1
			Legends.step(c,0.1,t)
			check(c.x==c.x and c.z==c.z and c.speed==c.speed,"finite "..legend.id)
			moved+=math.sqrt((c.x-lastX)^2+(c.z-lastZ)^2); lastX,lastZ=c.x,c.z
			check(math.abs(c.x)<120 and math.abs(c.z)<120,"stays in the arena")
		end
		check(moved>20,legend.id.." travels ("..math.floor(moved)..")")
		local reaction=Legends.onWrap(c,t)
		check(reaction~=nil,"wrap reaction "..legend.id)
		if legend.id=="grandbloom" then
			equal(reaction,"pips","Grandbloom releases Pips")
			equal(c.lg.speed,K.speed+K.speedPerWrap,"speeds up by 2")
			Legends.step(c,0.1,t+0.1)
			equal(c.state,"alert","shakes")
			Legends.onWrap(c,t); Legends.onWrap(c,t); Legends.onWrap(c,t); Legends.onWrap(c,t)
			check(c.lg.speed<=K.maxSpeed,"speed capped")
		elseif legend.id=="thunderhoof" then
			equal(reaction,"slow","Thunderhoof slows")
			Legends.step(c,0.1,t+0.1)
			equal(c.speed,K.slowSpeed,"slowed to 22")
			Legends.step(c,0.1,t+K.slowSeconds+0.2)
			equal(c.speed,K.speed,"back to 28")
			check(K.speed>24,"Thunderhoof outruns a walker (intercept, not chase)")
		else
			equal(reaction,"blink","Borealynx blinks")
			Legends.step(c,0.1,t+0.1)
			check(not c.catchable,"uncatchable mid-blink")
			Legends.step(c,0.1,t+0.5)
			check(c.catchable and c.state=="perched","lands and pauses on a marker")
			local onMarker=false
			for _,p in ipairs(route.points) do if math.abs(p[1]-c.x)<1e-6 and math.abs(p[2]-c.z)<1e-6 then onMarker=true end end
			check(onMarker,"blinks onto a lake marker")
			check(K.speed<24,"Borealynx glides slower than a walker")
		end
		check(Legends.wrapLargeEnough(legend.id,K.minArea) and not Legends.wrapLargeEnough(legend.id,K.minArea-1),"wrap size rule")
		check(not Legends.wrapLargeEnough(legend.id,0/0),"NaN area refused")
	end
	check(Legends.new("nobody",{{0,0},{1,1}},0)==nil,"unknown legend")
	check(Legends.new("grandbloom",{{0,0}},0)==nil,"route too short")
	-- Grandbloom loops its closed walk.
	local route=routeOf(Arenas.meadow,"legend_walk")
	local total=Legends.length(route.points,true)
	local x0,z0=Legends.along(route.points,0)
	local x1,z1=Legends.along(route.points,total)
	near(x0,x1,1e-6,"closed loop x"); near(z0,z1,1e-6,"closed loop z")
end

-- First Spark schedule: UTC marks per zone, start window, late limit, day.
do
	local base=1765584000 -- 2025-12-13 00:00:00 UTC (an hour boundary)
	equal(ZoneEvents.firstSparkMark(base,1),base,"meadow at :00")
	equal(ZoneEvents.firstSparkMark(base+19*60,2),base-40*60,"canyon before :20 is the previous hour's")
	equal(ZoneEvents.firstSparkMark(base+20*60,2),base+20*60,"canyon at :20")
	equal(ZoneEvents.firstSparkMark(base+3599,3),base+40*60,"aurora :40")
	equal(ZoneEvents.firstSparkNext(base+1,1),base+3600,"next meadow")
	equal(ZoneEvents.firstSparkNext(base+40*60,3),base+40*60,"exactly at the mark")
	check(ZoneEvents.firstSparkMark(base,4)==nil and ZoneEvents.firstSparkMark(0/0,1)==nil,"guarded")
	local F=ZoneEvents.FirstSpark
	check(ZoneEvents.firstSparkCanStart(base,base,10,true),"starts at the mark mid-round")
	check(not ZoneEvents.firstSparkCanStart(base,base,4,true),"not before 5 s into a round")
	check(not ZoneEvents.firstSparkCanStart(base,base,81,true),"not after 80 s")
	check(not ZoneEvents.firstSparkCanStart(base,base-1,10,true),"not before the mark")
	check(not ZoneEvents.firstSparkCanStart(base,base+F.lateLimit+1,10,true),"too late: that hour is skipped")
	check(not ZoneEvents.firstSparkCanStart(base,base,10,false),"not in an intermission")
	check(F.latest+F.rest*5+F.streak*5<=110,"a course started at 80 s ends before the buzzer")
	-- Worst-case wait: round clock just past 80 s waits 45 s (to t=5 of the next round).
	check(120-80+F.earliest<=F.lateLimit,"worst-case delay fits the late limit")
	equal(ZoneEvents.utcDay(base+86399),ZoneEvents.utcDay(base),"same UTC day")
	equal(ZoneEvents.utcDay(base+86400),ZoneEvents.utcDay(base)+1,"next UTC day")
end

-- First Spark course: rests and streaks, rings, photo finish, crown.
local function glintPoints(def)
	local r=routeOf(def,"first_spark_glints")
	local pts={}
	for i,p in ipairs(r.points) do pts[i]={p[1],p[2],r.ys and r.ys[i] or 0} end
	return pts
end
do
	for _,def in ipairs({Arenas.meadow,Arenas.canyon,Arenas.aurora}) do
		local pts=glintPoints(def)
		equal(#pts,5,"five glints in "..def.id)
	end
	local F=ZoneEvents.FirstSpark
	-- Nobody rings it: five rests then it escapes after ~23 s.
	local course=ZoneEvents.newCourse(glintPoints(Arenas.meadow),100)
	local escapedAt
	local rests=1
	for i=1,600 do
		local t=100+i*0.05
		for _,e in ipairs(ZoneEvents.stepCourse(course,t)) do
			if e.kind=="rest" then rests+=1 end
			if e.kind=="escaped" then escapedAt=t end
		end
		if course.phase=="rest" then
			local x,z,_,catchable=ZoneEvents.coursePosition(course,t)
			check(catchable,"catchable at rest")
			local p=course.points[course.glint]
			near(x,p[1],1e-9,"rests on its glint"); near(z,p[2],1e-9,"rests on its glint z")
		elseif course.phase=="streak" then
			local _,_,y,catchable=ZoneEvents.coursePosition(course,t)
			check(not catchable,"not catchable while streaking")
			check(y>=0,"arcs above the ground")
		end
	end
	equal(rests,5,"five rests")
	check(escapedAt and math.abs(escapedAt-100-23)<0.11,"escapes after 23 s ("..tostring(escapedAt and escapedAt-100)..")")
	equal(course.phase,"gone","gone")
	check(not ZoneEvents.claimRing(course,1,20,200),"no ring once gone")

	-- Photo finish: claims within 0.15 s compete; the smallest loop wins.
	course=ZoneEvents.newCourse(glintPoints(Arenas.meadow),0)
	check(ZoneEvents.claimRing(course,11,50,1.0),"first claim opens the window")
	check(ZoneEvents.claimRing(course,22,30,1.1),"a second claim inside 0.15 s competes")
	check(not ZoneEvents.claimRing(course,33,10,1.2),"a claim after the window is too late")
	check(ZoneEvents.claimRing(course,11,45,1.12),"re-claim keeps the smaller loop")
	local events=ZoneEvents.stepCourse(course,1.14)
	equal(#events,0,"window still open")
	equal(course.phase,"rest","rest held open while the photo finish is pending")
	events=ZoneEvents.stepCourse(course,1.16)
	equal(events[1] and events[1].kind,"ring","ring awarded")
	equal(events[1].ring.userId,22,"smallest loop wins the ring")
	check(course.photoLosers[11],"photo-finish loser recorded")
	equal(course.phase,"streak","leaves the glint at once after a ring")
	-- A rest that times out while a photo finish is pending still awards the ring.
	local held=ZoneEvents.newCourse(glintPoints(Arenas.meadow),0)
	ZoneEvents.claimRing(held,5,20,F.rest-0.05)
	ZoneEvents.stepCourse(held,F.rest+0.01)
	equal(held.phase,"rest","rest held past its end while the photo finish is open")
	ZoneEvents.stepCourse(held,F.rest+0.2)
	equal(#held.rings,1,"late-in-rest claim resolves")

	-- Three rings catch it: A lands two, B one -> A crowned, B assist, loser assist.
	course=ZoneEvents.newCourse(glintPoints(Arenas.canyon),0)
	local t=0
	local function ringAt(userId,area)
		-- advance to the next rest
		local guard=0
		while course.phase~="rest" and guard<200 do t+=0.05; ZoneEvents.stepCourse(course,t); guard+=1 end
		t+=0.5
		ZoneEvents.stepCourse(course,t)
		check(ZoneEvents.claimRing(course,userId,area,t),"claim at rest")
		t+=0.2
		return ZoneEvents.stepCourse(course,t)
	end
	ringAt(1,40)
	ringAt(2,10)
	local final=ringAt(1,60)
	local caught=false
	for _,e in ipairs(final) do if e.kind=="caught" then caught=true end end
	check(caught and course.caught,"third ring catches it")
	equal(course.phase,"gone","caught Spark leaves the course")
	local winner,assists=ZoneEvents.crown(course,{})
	equal(winner,1,"most rings wins, not the last ring")
	check(assists[2] and not assists[1],"other ring-lander gets the assist")
	-- Daily cap: the top contributor already crowned today -> passes down.
	local w2,a2=ZoneEvents.crown(course,{[1]=true})
	equal(w2,2,"crown passes to the next contributor")
	check(a2[1],"capped player takes the assist")
	-- Three different players one ring each: smallest total area wins.
	local tri={rings={{userId=7,area=30,at=1},{userId=8,area=20,at=2},{userId=9,area=25,at=3}},photoLosers={}}
	equal((ZoneEvents.crown(tri,{})),8,"smallest ring area breaks a 1-1-1 tie")
	local tie={rings={{userId=7,area=20,at=5},{userId=8,area=20,at=2}},photoLosers={}}
	equal((ZoneEvents.crown(tie,{})),8,"earliest final ring breaks an area tie")
	-- Everyone capped: nobody is crowned, all assists.
	local w3,a3=ZoneEvents.crown(tri,{[7]=true,[8]=true,[9]=true})
	check(w3==nil and a3[7] and a3[8] and a3[9],"all capped: no crown, all assists")
	-- Invalid claims are refused.
	local c2=ZoneEvents.newCourse(glintPoints(Arenas.aurora),0)
	check(not ZoneEvents.claimRing(c2,1,0/0,0.5) and not ZoneEvents.claimRing(c2,1,-3,0.5),"bad areas refused")
	check(F.rings==3 and F.photo==0.15,"design constants")
end

-- Rewards: Profile v5 events block, earned trails/titles, Challenge.bonus, Legend pen.
do
	local Profile=require("../game/ReplicatedStorage/Spark/Profile")
	local Progression=require("../game/ReplicatedStorage/Spark/Progression")
	local Cosmetics=require("../game/ReplicatedStorage/Spark/Cosmetics")
	local Challenge=require("../game/ReplicatedStorage/Spark/Challenge")
	local Traits=require("../game/ReplicatedStorage/Spark/Traits")
	local Tycoon=require("../game/ReplicatedStorage/Spark/Tycoon")
	equal(Profile.Version,5,"profile v5")
	local fresh=Profile.new()
	check(type(fresh.events)=="table" and fresh.events.embers==0 and fresh.events.met==false,"v5 events defaults")
	-- v4 saves migrate with empty counters; hostile values are clamped/dropped.
	local v4=Profile.sanitize({version=4,coins=5})
	check(v4 and v4.events and next(v4.events.tokens)==nil and v4.events.embers==0,"v4 migrates")
	local hostile=Profile.sanitize({version=5,events={legends={grandbloom=2,hacker=9},tokens={grandbloom=0/0,borealynx=3},
		crowns={meadow=2,mars=5},crownDays={canyon=20500,meadow=-4},embers=1e12,met="yes"}})
	check(hostile.events.legends.grandbloom==2 and hostile.events.legends.hacker==nil,"legend whitelist")
	check(hostile.events.tokens.grandbloom==nil and hostile.events.tokens.borealynx==3,"NaN tokens dropped")
	check(hostile.events.crowns.meadow==2 and hostile.events.crowns.mars==nil,"crown zones whitelisted")
	check(hostile.events.crownDays.canyon==20500 and hostile.events.crownDays.meadow==nil,"crown days clamped")
	check(hostile.events.embers==1000000,"embers capped")
	check(hostile.events.met==true,"a stamp means met")
	-- Earned trails and titles: derived from the counters, so they survive reloads.
	local p=Profile.new()
	local petal=Progression.TrailById.petalparade
	check(petal and petal.earn and not Progression.styleUnlocked(p,petal),"Petal Parade locked")
	p.events.tokens.grandbloom=3
	check(Progression.styleUnlocked(p,petal),"3 Grandbloom tokens unlock Petal Parade")
	check(Progression.style(p,"petalparade") and p.style.trail=="petalparade","equip earned trail")
	local saved=Profile.sanitize(p)
	equal(saved.style.trail,"petalparade","earned trail survives a reload")
	local ok,reason=Progression.style(Profile.new(),"firstlight")
	check(not ok and type(reason)=="string" and reason:find("crown"),"locked trail explains how")
	p.events.crowns={meadow=1,canyon=1}
	check(not Progression.styleUnlocked(p,Progression.TrailById.firstlight),"2 crowns < 3")
	p.events.crowns.aurora=1
	check(Progression.styleUnlocked(p,Progression.TrailById.firstlight),"3 crowns across zones")
	check(Cosmetics.isUnlocked(p,"title_sparkbearer"),"Sparkbearer title")
	check(not Cosmetics.isUnlocked(p,"title_legendtamer"),"Legend Tamer needs all three")
	p.events.legends={grandbloom=1,thunderhoof=1,borealynx=1}
	check(Cosmetics.isUnlocked(p,"title_legendtamer"),"Legend Tamer")
	p.events.embers=4
	check(Progression.styleUnlocked(p,Progression.TrailById.emberlight),"Emberlight at 4 embers")
	for id,trail in pairs(ZoneEvents.LegendTrail) do check(Progression.TrailById[trail] and Progression.TrailById[trail].earn.legend==id,"legend trail "..id) end
	check(not Progression.earned(nil,{crowns=1}) and not Progression.earned(p,nil),"earned guards")
	-- Challenge: event points are secured; loop-mode assists now count.
	local st=Challenge.new(1)
	local okLoop=Challenge.loop(st,1,{catches={{captureId=1,value=3}},carried=0})
	check(okLoop,"loop mode on")
	local before=Challenge.snapshot(st,1).score
	local okA,pts=Challenge.award(st,1.5,"assist")
	check(okA and pts>0 and Challenge.snapshot(st,1.5).score==before+pts,"loop-mode assist reaches the score")
	local okB,b=Challenge.bonus(st,2,40,"ring")
	check(okB and b==40 and Challenge.snapshot(st,2).score==before+pts+40,"ring points secured")
	check(not Challenge.bonus(st,2,40,"cheat") and not Challenge.bonus(st,2,0/0,"ring") and not Challenge.bonus(st,2,-5,"ring"),"bonus guards")
	local _,capped=Challenge.bonus(st,2,99999,"legend")
	equal(capped,500,"one award is capped")
	Challenge.buzzer(st,3)
	check(Challenge.snapshot(st,3).score==before+pts+40+500,"buzzer cannot take event points")
	check(Challenge.snapshot(st,3).eventPoints==pts+40+500,"eventPoints tracked")
	-- Legend pen entries: Legendary, above the zone's best native species.
	local catalog={}
	for _,def in ipairs(Creatures.species) do catalog[def.id]={value=def.value,zone=def.biome} end
	for id,pen in pairs(ZoneEvents.LegendPen) do catalog[id]={value=pen.value,zone=pen.zone} end
	for _,legend in ipairs(Creatures.legends) do
		local entry=Traits.encode(legend.id,{r=ZoneEvents.LegendPenRarity,s=2,m=1},false)
		local item=Traits.decode(entry)
		check(item and item.species==legend.id and item.r==5,"legend entry round-trips "..entry)
		local rate=Tycoon.rateOf(catalog,entry)
		local best=0
		for _,def in ipairs(Creatures.species) do
			if def.biome==legend.biome then best=math.max(best,Tycoon.rateOf(catalog,Traits.encode(def.id,{r=5,s=2,m=1},false))) end
		end
		check(rate>best,legend.id.." out-earns a Legendary native ("..rate.." vs "..best..")")
		equal(ZoneEvents.LegendPen[legend.id].zone,legend.biome,"legend pays its own zone")
		local t=Tycoon.new()
		local out=Tycoon.deposit(t,catalog,{entry},10)
		equal(out.placed,1,"legend placed in a pen")
		local again=Tycoon.sanitize(t)
		equal(again.pen[1],entry,"legend pen entry survives save")
	end
end

-- Client pieces (pure parts): Legend art plans, the First Spark course copy, Goals lines.
do
	local SparkArt = require("../game/StarterPlayer/StarterPlayerScripts/Spark/SparkArt")
	local LegendArt = require("../game/StarterPlayer/StarterPlayerScripts/Spark/LegendArt")
	local ZoneFx = require("../game/StarterPlayer/StarterPlayerScripts/Spark/ZoneFx")
	ZoneFx.use(ZoneEvents)
	-- Every Legend plans at every rarity, at boss size in the wild (creature scale 1.3)
	-- and Spark size in pens (x SMALL), with two eyes and a named Body.
	for _, legend in ipairs(Creatures.legends) do
		check(LegendArt.isLegend(legend.id), "legend art exists: "..legend.id)
		for r = 1, 7 do
			local plan = SparkArt.plan(LegendArt, legend.id, {r = r, scale = 1.3})
			check(plan ~= nil, "plan "..legend.id.." r"..r)
			local eyes, body = 0, false
			for _, part in ipairs(plan.parts) do
				if part.name == "Pupil" then eyes += 1 end
				if part.name == "Body" then body = true end
				for k = 1, 3 do check(part.size[k] > 0 and part.size[k] < 20, "part size sane") end
			end
			equal(eyes, 2, "two eyes "..legend.id)
			check(body, "a Body part "..legend.id)
			check(#plan.parts <= 20, "part budget "..legend.id.." ("..#plan.parts..")")
		end
		local wild = SparkArt.plan(LegendArt, legend.id, {r = 1, scale = 1.3})
		local height = legend.silhouette.height
		check(wild.h >= height * 0.8 and wild.h <= height * 1.35,
			string.format("%s wild height %.1f vs design %.1f", legend.id, wild.h, height))
		local pen = SparkArt.plan(LegendArt, legend.id, {r = 5, scale = 1.3 * LegendArt.SMALL})
		check(pen.h < 4, string.format("%s pen height %.1f", legend.id, pen.h))
		check(LegendArt.FAMILY[legend.id] and LegendArt.GLOW[legend.id] and ZoneFx.LegendGlow[legend.id], "legend family and glow")
	end
	-- Client course copy from a server snapshot, then flown locally.
	local snap = {phase = "rest", glint = 2, age = 1.0, rings = 1, key = 7,
		points = {{X = 0, Y = 1, Z = 0}, {X = 10, Y = 2, Z = 0}, {X = 20, Y = 3, Z = 10}, {X = 30, Y = 1, Z = 0}, {X = 40, Y = 0, Z = 0}}}
	local course = ZoneFx.courseFrom(snap, 100)
	check(course and course.glint == 2 and course.phase == "rest" and #course.rings == 1 and course.key == 7, "course copy")
	local x, z, y, catchable = ZoneEvents.coursePosition(course, 100)
	check(x == 10 and z == 0 and y == 2 and catchable, "copy rests at glint 2 (world ground y)")
	ZoneEvents.stepCourse(course, 100 + ZoneEvents.FirstSpark.rest - 1.0 + 0.05)
	equal(course.phase, "streak", "copy leaves the rest on time")
	ZoneEvents.stepCourse(course, 100 + ZoneEvents.FirstSpark.rest - 1.0 + ZoneEvents.FirstSpark.streak + 0.05)
	check(course.phase == "rest" and course.glint == 3, "copy arrives at glint 3")
	check(ZoneFx.courseFrom({points = {}}, 1) == nil and ZoneFx.courseFrom(nil, 1) == nil, "bad snapshots ignored")
	local gone = ZoneFx.courseFrom({phase = "weird", points = snap.points}, 1)
	equal(gone.phase, "gone", "unknown phase reads as gone")
	-- Banner and Goals lines.
	check(ZoneFx.banner(nil, nil, 0) == nil, "no banner when quiet")
	local resting = ZoneFx.courseFrom(snap, 0)
	check(string.find(ZoneFx.banner(resting, nil, 0), "RING IT NOW", 1, true) ~= nil, "banner calls the ring")
	local lb = ZoneFx.banner(nil, {name = "Grandbloom", wraps = 2, need = 4, endsAt = 30}, 10)
	check(string.find(lb, "GRANDBLOOM", 1, true) and string.find(lb, "2/4", 1, true) and string.find(lb, "20s", 1, true), "legend banner: "..lb)
	local names = {"Pop Meadow", "Fizz Canyon", "Aurora Peaks"}
	local legends = {{id = "grandbloom", name = "Grandbloom"}, {id = "thunderhoof", name = "Thunderhoof"}, {id = "borealynx", name = "Borealynx"}}
	local zone = {serverTime = 1000, marks = {1000 + 754, 1000 + 1954, 1000 + 3154}, legendIn = 2}
	local lines = ZoneFx.lines(zone, 4, {crowns = {meadow = 1}, embers = 2, tokens = {grandbloom = 5}}, names, legends, 1)
	equal(#lines, 3, "three event lines")
	check(string.find(lines[1].detail, "here in 12:30", 1, true) ~= nil, "First Spark countdown: "..lines[1].detail)
	check(string.find(lines[2].detail, "2 rounds", 1, true) ~= nil, "Legend countdown: "..lines[2].detail)
	check(string.find(lines[3].detail, "Crowns 1/3", 1, true) and string.find(lines[3].detail, "Grandbloom 3/3", 1, true), "rewards line: "..lines[3].detail)
	local live = ZoneFx.lines({firstSpark = {}, legend = {wraps = 1, need = 3}}, 0, nil, names, legends, 2)
	check(string.find(live[1].detail, "NOW", 1, true) and string.find(live[2].detail, "HERE NOW", 1, true), "live lines")
	equal(#ZoneFx.lines(nil, 0, nil, names, legends, 1), 3, "lines without zone state")
	equal(ZoneFx.clock(3725), "1:02:05", "clock h:mm:ss")
end

print("SparkZoneEvents.spec: all "..assertions.." assertions passed")
