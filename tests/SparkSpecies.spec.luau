-- Fizz Canyon / Aurora Arcade species (Herd) and their spawn kits (Habitat).
-- T-H1: telegraph and uncatchable windows honoured within one server step (0.1 s).
-- T-H2: speeds: nothing outruns walk (24) except the Zip Tail lap (32) and the
-- Antlume charge (34). Counterplay works; kit-less fallbacks (Bloom Burst, storms,
-- goldens, stampedes) never error; no NaN; everything stays in bounds in a soak.
local Herd=require("../game/ReplicatedStorage/Spark/Herd")
local Creatures=require("../game/ReplicatedStorage/Spark/Design/Creatures")
local Tuning=require("../game/ReplicatedStorage/Spark/Design/Tuning")
local Arenas=require("../game/ReplicatedStorage/Spark/Design/Arenas")
local Habitat=require("../game/ServerScriptService/Spark/Habitat")
local Loop=require("../game/ReplicatedStorage/Spark/Loop")
local HerdNet=require("../game/ReplicatedStorage/Spark/HerdNet")
local assertions=0
local function check(c,m) assertions+=1; assert(c,m) end
local function equal(a,b,m) check(a==b,(m or "Mismatch")..": "..tostring(a).." ~= "..tostring(b)) end
local function near(a,b,eps,m) check(type(a)=="number" and math.abs(a-b)<=eps,(m or "Not near")..": "..tostring(a).." vs "..tostring(b)) end
local DT=0.1
local TAU=2*math.pi
local WALK=Tuning.movement.walkSpeed
local K=Herd.K
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function dist(ax,az,bx,bz) return math.sqrt((ax-bx)^2+(az-bz)^2) end

-- Creature blockers exactly as WorldKit.blockerCircles builds them for the server.
local function blockerCircles(def)
	local out={}
	for _,f in ipairs(def.features) do
		if f.solid or f.creatureBlock then
			if f.points then
				for i=1,#f.points-1 do
					local a,b=f.points[i],f.points[i+1]
					local n=math.max(1,math.ceil(math.sqrt((b[1]-a[1])^2+(b[2]-a[2])^2)/4))
					for k=0,n do
						local t=k/n
						table.insert(out,{x=a[1]+(b[1]-a[1])*t,z=a[2]+(b[2]-a[2])*t,r=(f.width or 2)/2,id=f.id})
					end
				end
			elseif f.rx then
				table.insert(out,{x=f.x,z=f.z,r=math.max(f.rx,f.rz),id=f.id})
			else
				table.insert(out,{x=f.x,z=f.z,r=f.r or 2,id=f.id})
			end
		end
	end
	return out
end
local ARENA={}
for _,id in ipairs(Arenas.order) do
	local def=Arenas[id]
	local boundary,clampInside,inside=Herd.boundsTools(def.bounds)
	ARENA[id]={def=def,boundary=boundary,clampInside=clampInside,inside=inside,blockers=blockerCircles(def)}
end
local function ctxIn(arenaId,players,extra)
	local a=ARENA[arenaId]
	local ctx={players=players or {},blockers=a.blockers,boundary=a.boundary,clampInside=a.clampInside,pods={},speedScale=1}
	for k,v in pairs(extra or {}) do ctx[k]=v end
	return ctx
end
local openBoundary,openClamp=Herd.boundsTools({{-200,-200},{200,-200},{200,200},{-200,200}})
local function openCtx(players,extra)
	local ctx={players=players or {},blockers={},boundary=openBoundary,clampInside=openClamp,pods={},speedScale=1}
	for k,v in pairs(extra or {}) do ctx[k]=v end
	return ctx
end
local nextId=0
local function creature(id,x,z,extras)
	nextId+=1
	local c={id=nextId,def=Creatures.byId[id],x=x,z=z,heading=0,state="graze",stateAt=0,height=0,catchable=true,
		home={x=x,z=z,r=8},seed=3+nextId*0.37,podId="p"..nextId}
	for k,v in pairs(extras or {}) do c[k]=v end
	return c
end
-- Habitat spawn with a Main-like makeCreature (extras copied onto the record).
local function spawnAll(arenaId,seed)
	local list={}
	local h=Habitat.new(Arenas[arenaId],Creatures,Tuning.density,seed)
	Habitat.seed(h,0,function(def,x,z,extras)
		nextId+=1
		local c={id=nextId,def=def,x=x,z=z,heading=0,state="graze",stateAt=0,height=0,catchable=true,seed=nextId*1.618}
		for k,v in pairs(extras) do c[k]=v end
		table.insert(list,c)
		return c
	end)
	return h,list
end
local function pick(list,species,slot)
	for _,c in ipairs(list) do if c.def.id==species and (slot==nil or c.slot==slot) then return c end end
	return nil
end
local function run(c,ctx,t0,seconds,observe)
	local t=t0
	for i=1,math.floor(seconds/DT+0.5) do
		t=t0+i*DT
		local x0,z0=c.x,c.z
		Herd.step(c,ctx,DT,t)
		if observe then observe(c,t,x0,z0) end
	end
	return t
end
local function arc(cx,cz,r,from,to,n)
	local path={}
	for k=0,n do
		local a=from+(to-from)*k/n
		table.insert(path,{x=cx+math.cos(a)*r,z=cz+math.sin(a)*r,t=k*0.05})
	end
	return path
end

---------------------------------------------------------------- codes
local NEW_STATES={"orbit","regroup","tucked","sliding","set","retracted","puff","blinking","resting","basking",
	"floating","skid","spinup","rear","diving","lapping","rampage","burrowed","winded","confused"}
for _,name in ipairs(NEW_STATES) do
	local code=Herd.CODES[name]
	check(type(code)=="number" and code%1==0 and code>=0 and code<=15,"state "..name.." has a 4-bit HerdNet code")
end
local OLD_CODES={graze=0,alert=1,flee=2,crouch=3,airborne=4,perched=5,flying=6,lean=7,feeding=8,charging=9,dazed=10,
	cinched=11,scatter=12,huddle=13}
for name,code in pairs(OLD_CODES) do equal(Herd.CODES[name],code,"Meadow/stampede code "..name.." unchanged") end
equal(Herd.CODES.burrowed,14,"burrowed is code 14"); equal(Herd.CODES.winded,15,"winded is code 15")
equal(Herd.CODES.confused,15,"confused shares 15")
for _,name in ipairs({"airborne","flying","burrowed","floating","blinking","rampage"}) do check(Herd.UNCATCHABLE[name],name.." is uncatchable") end
for _,name in ipairs({"charging","lapping","rear","winded","confused","tucked","sliding","set","resting","basking","diving",
	"puff","spinup","retracted","skid","orbit","regroup","graze","flee","alert","huddle"}) do
	check(not Herd.UNCATCHABLE[name],name.." is catchable")
end
do -- the two new codes survive the wire
	local packets=HerdNet.pack(2,1,{{id=7,x=1,z=2,heading=0,flags=0,species="dunefin",state=Herd.CODES.burrowed},
		{id=8,x=3,z=4,heading=0,flags=0,species="antlume",state=Herd.CODES.winded}})
	local decoded=HerdNet.unpack(packets[1]); assert(decoded)
	equal(decoded.entries[1].state,14,"burrowed over HerdNet"); equal(decoded.entries[2].state,15,"winded over HerdNet")
end

---------------------------------------------------------------- behaviorOf
local canyonH=Habitat.new(Arenas.canyon,Creatures,Tuning.density,7)
local THE_RUN=canyonH.laps.the_run
do
	local function b(id,extras)
		local c={def=Creatures.byId[id]}
		for k,v in pairs(extras or {}) do c[k]=v end
		return Herd.behaviorOf(c)
	end
	equal(b("sunshell"),"anchor","Sunshell needs no kit"); equal(b("prickle"),"cutter","Prickle needs no kit")
	equal(b("ribbubble"),"floater","Ribbubble needs no kit")
	equal(b("ziptail"),"hopper","Zip Tail without a lap hops"); equal(b("dunefin"),"clump","Dune Fin without mounds clumps")
	equal(b("crownlet"),"clump","Crownlet without a court clumps"); equal(b("starwhirl"),"clump","Starwhirl without a spire clumps")
	equal(b("antlume"),"clump","Antlume without posts clumps")
	equal(b("ziptail",{kit={lap=THE_RUN}}),"lapper","Zip Tail laps with a lap kit")
	equal(b("ziptail",{kit={lap=THE_RUN},route={{0,0},{10,0}}}),"runner","a stampede route wins")
	equal(b("ziptail",{kit={lap={points={},length=0}}}),"hopper","empty lap -> hopper")
	equal(b("ziptail",{kit={}}),"hopper","kit without lap -> hopper")
	equal(b("dunefin",{kit={mounds={{id="m",x=0,z=0}},order={1}}}),"burrower")
	equal(b("dunefin",{kit={mounds={}}}),"clump","no mounds -> clump")
	equal(b("crownlet",{kit={court={members={}}}}),"leader")
	equal(b("starwhirl",{kit={spire={id="s",x=0,z=0,r=10}}}),"blinker")
	equal(b("antlume",{kit={posts={{x=0,z=0}}}}),"charger"); equal(b("antlume",{kit={posts={}}}),"clump")
	equal(b("crownlet",{behavior="hopper",kit={court={members={}}}}),"hopper","an explicit behaviour (golden) wins")
	-- Meadow and event behaviours unchanged.
	equal(b("pip"),"clump"); equal(b("bunvolt"),"hopper"); equal(b("cubloom"),"clump"); equal(b("cubloom",{flock={}}),"flock")
	equal(b("flutter"),"hopper"); equal(b("flutter",{perches={}}),"percher")
	equal(b("pip",{behavior="feeder"}),"feeder"); equal(b("pip",{behavior="runner",route={{0,0},{1,0}}}),"runner")
	-- Bloom Burst resolves behaviorAfter with no kit: a function for every def.
	for id,def in pairs(Creatures.byId) do
		check(Herd.species[Herd.behaviorOf({def=def})]~=nil,"Bloom Burst behaviour for "..id)
	end
	equal(Herd.wrapsFor(Creatures.byId.antlume),2,"Antlume needs 2 wraps")
	equal(Herd.wrapsFor(Creatures.byId.sunshell),nil,"single-wrap species -> nil")
	equal(Herd.wrapsFor(Creatures.byId.grandbloom),4,"legend wraps"); equal(Herd.wrapsFor(nil),nil,"nil def")
end

---------------------------------------------------------------- Habitat kits
local function routeLength(points,closed)
	local total=Herd.routeLength(points)
	if closed then total+=dist(points[#points][1],points[#points][2],points[1][1],points[1][2]) end
	return total
end
do -- Fizz Canyon
	local h,list=spawnAll("canyon",7)
	local count={}
	for _,c in ipairs(list) do count[c.def.id]=(count[c.def.id] or 0)+1 end
	equal(count.sunshell,6,"3 Sunshell pairs"); equal(count.ziptail,2,"2 Zip Tails"); equal(count.prickle,4,"2 Prickle pairs")
	equal(count.dunefin,1,"1 Dune Fin")
	for _,c in ipairs(list) do equal(c.wrapsNeed,nil,c.def.id.." is a one-wrap species") end
	local runDef
	for _,r in ipairs(Arenas.canyon.routes) do if r.id=="the_run" then runDef=r end end
	local lap=h.laps.the_run
	check(lap~=nil,"THE RUN lap built")
	near(lap.length,routeLength(runDef.points,true),1e-6,"lap length = closed route length")
	equal(#lap.stops,3,"three rest stones on the lap")
	for i=2,#lap.stops do check(lap.stops[i].s>lap.stops[i-1].s,"stops sorted by distance") end
	for _,stop in ipairs(lap.stops) do
		local f=Arenas.feature("canyon",stop.id)
		check(f~=nil and f.type=="rest_stone","stop "..stop.id.." is a rest stone")
		local x,z=Herd.lapAt(lap,stop.s)
		check(dist(x,z,f.x,f.z)<1e-6,"rest stone "..stop.id.." lies on the lap")
	end
	local z1,z2=pick(list,"ziptail",1),pick(list,"ziptail",2)
	check(z1.kit.lap==lap and z2.kit.lap==lap,"both Zip Tails share THE RUN")
	equal(z1.kit.dir,1,"slot 1 laps forward"); equal(z2.kit.dir,-1,"slot 2 laps backward")
	equal(z1.kit.rest,nil,"slot 1 rests first"); equal(z2.kit.rest,0,"slot 2 departs at once")
	check(dist(z1.x,z1.z,-82,0)<1e-9,"Zip Tail spawns on the lane at rest_w")
	for _,c in ipairs(list) do
		if c.def.id=="sunshell" or c.def.id=="prickle" then equal(c.kit,nil,c.def.id.." needs no kit") end
	end
	local fin=pick(list,"dunefin")
	local kit=fin.kit
	equal(#kit.mounds,4,"four mounds")
	local ids={}
	for _,m in ipairs(kit.mounds) do
		ids[m.id]=true
		local f=Arenas.feature("canyon",m.id)
		check(f~=nil and f.type=="mound" and dist(f.x,f.z,m.x,m.z)<1e-9,"mound "..tostring(m.id))
	end
	check(ids.mound_1 and ids.mound_2 and ids.mound_3 and ids.mound_4,"all four mound ids")
	near(kit.cx,-66,1e-9,"mound circle centre x"); near(kit.cz,28,1e-9,"mound circle centre z")
	check(kit.spin==1 or kit.spin==-1,"swim direction")
	local seen={}
	for _,i in ipairs(kit.order) do seen[i]=true end
	check(#kit.order==4 and seen[1] and seen[2] and seen[3] and seen[4],"order is a permutation of the mounds")
	for k=1,4 do -- each next mound is the next one ahead round the circle in the swim direction
		local a=kit.mounds[kit.order[k]]
		local aa=math.atan2(a.z-kit.cz,a.x-kit.cx)
		local best,bestD=nil,math.huge
		for i,m in ipairs(kit.mounds) do
			if m~=a then
				local d=((math.atan2(m.z-kit.cz,m.x-kit.cx)-aa)*kit.spin)%TAU
				if d<bestD then best,bestD=i,d end
			end
		end
		equal(kit.order[k%4+1],best,"mound order walks round the circle")
	end
	check(dist(fin.x,fin.z,-66,28)<1e-9,"Dune Fin spawns in the middle of the flats")
	-- Fixed order: a respawn reuses it; Habitat.reroll forgets it.
	fin.gone=true
	local pod
	for _,p in ipairs(h.pods) do if p.species=="dunefin" then pod=p end end
	local function plain(def,x,z,extras) return {def=def,x=x,z=z,kit=extras.kit} end
	check(Habitat.spawnPod(h,pod,40,{},plain),"Dune Fin respawns")
	check(pod.members[1].kit==kit,"a respawned Dune Fin keeps the mound order")
	pod.members[1].gone=true
	Habitat.reroll(h)
	check(Habitat.spawnPod(h,pod,80,{},plain),"respawns after a reroll")
	check(pod.members[1].kit~=kit and #pod.members[1].kit.order==4,"a reroll rolls a fresh order")
end
do -- Aurora Arcade
	local h,list=spawnAll("aurora",11)
	local count={}
	for _,c in ipairs(list) do count[c.def.id]=(count[c.def.id] or 0)+1 end
	equal(count.crownlet,6,"two courts of three"); equal(count.ribbubble,4,"4 Ribbubbles")
	equal(count.starwhirl,1,"1 Starwhirl"); equal(count.antlume,1,"1 Antlume")
	-- Native pod spawns carry wrapsNeed for a multi-wrap species only.
	for _,c in ipairs(list) do
		equal(c.wrapsNeed,if c.def.id=="antlume" then 2 else nil,c.def.id.." wrapsNeed from its pod spawn")
	end
	local courts,n={},0
	for _,c in ipairs(list) do
		if c.def.id=="crownlet" then
			local court=c.kit and c.kit.court
			check(court~=nil,"Crownlet has a court")
			if not courts[court] then courts[court]=0; n+=1 end
			courts[court]+=1
			check(court.members[c.kit.slot]==c,"court member at its slot")
		end
	end
	equal(n,2,"one court per pod")
	for court,members in pairs(courts) do
		equal(members,3,"court of three"); check(court.leader==court.members[1],"slot 1 leads")
	end
	for _,c in ipairs(list) do
		if c.def.id=="ribbubble" then
			local w=c.kit and c.kit.wind
			check(w~=nil and math.abs(math.sqrt(w.x*w.x+w.z*w.z)-1)<1e-9,"Ribbubble drifts along a wind lane")
			if c.home.x>0 then check(w.z>0.9,"east shore drifts south (wind_east)")
			else check(w.z<-0.9,"west shore drifts north (wind_west)") end
		end
	end
	local s=pick(list,"starwhirl")
	equal(s.kit.spire.id,"spire_ne","Starwhirl orbits spire_ne")
	near(s.kit.spire.x,58,1e-9,"spire x"); near(s.kit.spire.z,-14,1e-9,"spire z"); equal(s.kit.spire.r,10,"orbit radius 10")
	near(dist(s.x,s.z,58,-14),10,1e-9,"Starwhirl spawns on its orbit")
	local a=pick(list,"antlume")
	equal(#a.kit.posts,2,"two patrol posts")
	for _,p in ipairs(a.kit.posts) do check(Arenas.inBounds("aurora",p.x,p.z),"post in bounds") end
	check(dist(a.kit.posts[1].x,a.kit.posts[1].z,a.kit.posts[2].x,a.kit.posts[2].z)>=20,"posts far enough apart to patrol")
end
do -- Meadow: no kits, and the spawn RNG sequence is exactly as before.
	local h,list=spawnAll("meadow",12345)
	local state=12345
	local function rnd() state=(state*16807)%2147483647; return state/2147483647 end
	local i=0
	for _,pod in ipairs(h.pods) do
		local home=h.habitats[pod.habitat]
		if pod.def.behavior=="flock" then rnd(); rnd() end
		local spread=math.min(3,(home.r or 4)*0.4)
		for slot=1,pod.count do
			local a=slot*2.4+rnd()*0.6
			local r=if pod.count==1 then 0 else spread*(0.6+0.4*rnd())
			i+=1
			local c=list[i]
			equal(c.kit,nil,"Meadow Sparks get no kit")
			near(c.x,home.x+math.cos(a)*r,1e-9,"Meadow spawn x unchanged"); near(c.z,home.z+math.sin(a)*r,1e-9,"Meadow spawn z unchanged")
		end
	end
	equal(i,#list,"every Meadow spawn re-derived")
end

---------------------------------------------------------------- Sunshell (anchor)
do
	local c=creature("sunshell",-44,-40)
	local player={x=-44+7.5,z=-40,id=1}
	local ctx=ctxIn("canyon",{player})
	Herd.step(c,ctx,DT,0.1)
	equal(c.state,"tucked","T-H1: a player inside 8 -> tucked within one step"); check(c.catchable,"a tucked shell is catchable")
	local x0,z0=c.x,c.z
	run(c,ctx,0.1,2)
	check(c.x==x0 and c.z==z0 and c.state=="tucked","immovable while tucked")
	player.x=-44+30
	local untuckAt
	run(c,ctx,2.1,2,function(cc,t) if cc.state~="tucked" and not untuckAt then untuckAt=t end end)
	check(untuckAt~=nil and untuckAt-2.1>=K.untuckSeconds-1e-9 and untuckAt-2.1<=K.untuckSeconds+DT+1e-9,
		"untucks 1.0 s after the player leaves: "..tostring(untuckAt))
	-- Between 8 and its awareness it ambles off (alert 0.3 s, then flee at 5).
	local d=creature("sunshell",0,0)
	local ctx2=openCtx({{x=-9,z=0,id=1}})
	local states,maxStep={},0
	run(d,ctx2,0,1.5,function(cc,t,px,pz) table.insert(states,cc.state); maxStep=math.max(maxStep,dist(px,pz,cc.x,cc.z)) end)
	equal(states[1],"alert","alerts first"); equal(states[4],"flee","then flees after 0.3 s")
	check(maxStep<=Creatures.byId.sunshell.speed.flee*DT+1e-6,"T-H2: Sunshell flees at <= 5: "..maxStep)
	check(d.x>0,"ambles away")
end
do -- A dash boop slides a tucked shell 14 studs along the dash, at <= 20.
	local c=creature("sunshell",0,0)
	local ctx=openCtx({{x=-5,z=0,id=1}})
	Herd.step(c,ctx,DT,0.1)
	equal(c.state,"tucked")
	Herd.boop(c,0.15,0,1,1,0) -- sideways shove (0, 1); dash direction +x
	local maxStep,states=0,{}
	run(c,ctx,0.1,1.2,function(cc,t,px,pz) maxStep=math.max(maxStep,dist(px,pz,cc.x,cc.z)); table.insert(states,cc.state); check(cc.catchable,"catchable while sliding") end)
	near(c.x,K.slideDistance,1e-6,"slides 14 studs along the dash"); near(c.z,0,1e-9,"straight along the dash, not the shove")
	check(maxStep<=K.slideSpeed*DT+1e-6,"T-H2: slide speed <= 20: "..maxStep)
	equal(states[1],"sliding","sliding at once"); equal(c.state,"tucked","stops tucked")
	-- No dash direction in the call: the nearest dashing player's direction.
	local e=creature("sunshell",0,0)
	local dasher={x=-5,z=-5,id=1,dashing=true,dashX=0.6,dashZ=0.8}
	local ctx2=openCtx({dasher})
	Herd.step(e,ctx2,DT,0.1)
	Herd.boop(e,0.15,1,0)
	run(e,ctx2,0.1,1.2)
	near(e.x,K.slideDistance*0.6,1e-6,"slides along the dashing player's direction (x)")
	near(e.z,K.slideDistance*0.8,1e-6,"slides along the dashing player's direction (z)")
	-- Neither: along the shove.
	local f=creature("sunshell",0,0)
	local ctx3=openCtx({{x=-5,z=0,id=1}})
	Herd.step(f,ctx3,DT,0.1)
	Herd.boop(f,0.15,0,-1)
	run(f,ctx3,0.1,1.2)
	near(f.z,-K.slideDistance,1e-6,"slides along the shove without a dash direction")
	-- An untucked shell takes the ordinary boop.
	local g=creature("sunshell",0,0)
	Herd.boop(g,0,0,1,1,0)
	equal(g.boopLeft,K.boopShove,"untucked shell: normal 6-stud shove"); equal(g.slideLeft,nil,"no slide")
end
do -- Bowling: the sliding shell carries a Pip along and chain-slides a second shell.
	local shell=creature("sunshell",0,0)
	local pip=creature("pip",7,0.5)
	local shell2=creature("sunshell",10,-0.5)
	local herd={shell,pip,shell2}
	local ctx=openCtx({{x=-6,z=0,id=1}},{herd=herd})
	for _,c in ipairs(herd) do Herd.step(c,ctx,DT,0.1) end
	equal(shell.state,"tucked")
	local pip0,shell20=pip.x,shell2.x
	Herd.boop(shell,0.15,0,1,1,0)
	for i=1,15 do for _,c in ipairs(herd) do Herd.step(c,ctx,DT,0.1+i*DT) end end
	check(pip.x-pip0>=K.bowlMin-1e-6,"the Pip is bowled along the slide: "..(pip.x-pip0))
	check(shell2.x-shell20>=K.bowlMin-1e-6,"the second shell chain-slides: "..(shell2.x-shell20))
	equal(shell2.state,"tucked","the bowled shell ends tucked")
	-- Other arenas and private Sparks are never bowled.
	local s3=creature("sunshell",0,0,{biome=2})
	local other=creature("pip",4,0,{biome=3})
	local private=creature("pip",6,0,{biome=2,starterOwner=1})
	local ctx2=openCtx({{x=-6,z=0,id=1}},{herd={s3,other,private}})
	Herd.step(s3,ctx2,DT,0.1)
	Herd.boop(s3,0.15,0,1,1,0)
	run(s3,ctx2,0.1,1)
	equal(other.boopLeft,nil,"a creature in another arena is not bowled"); equal(private.boopLeft,nil,"a private starter is not bowled")
end
do -- Blockers: a slide stops against a rock and never tunnels a cliff line.
	local c=creature("sunshell",-66,2)
	local ctx=ctxIn("canyon",{{x=-72,z=2,id=1}})
	Herd.step(c,ctx,DT,0.1)
	equal(c.state,"tucked")
	Herd.boop(c,0.15,0,1,1,0)
	run(c,ctx,0.1,1.2)
	check(c.x<=-52-4-K.margin+0.01,"stops against west_tooth: "..c.x)
	equal(c.state,"tucked","stopped shells stay tucked")
	local d=creature("sunshell",-60,-21)
	local ctx2=ctxIn("canyon",{{x=-60,z=-15,id=1}})
	Herd.step(d,ctx2,DT,0.1)
	equal(d.state,"tucked")
	Herd.boop(d,0.15,1,0,0,-1) -- dash north into shelf_cliff
	run(d,ctx2,0.1,1.2)
	check(d.z>=-27.2+1+K.margin-0.4,"never slides through shelf_cliff: "..d.z)
end

do -- Sunshells on the butte top (habitat.on = butte_wall) stay up there, even chased or slid.
	local h,list=spawnAll("canyon",7)
	local onTop={}
	for _,c in ipairs(list) do if c.def.id=="sunshell" and c.home.on=="butte_wall" then table.insert(onTop,c) end end
	equal(#onTop,2,"two Sunshells live on the butte")
	local player={x=0,z=4,id=1,dashing=true,dashX=0,dashZ=1}
	local ctx=ctxIn("canyon",{player},{herd=onTop})
	for i=1,300 do
		local t=i*DT
		player.x,player.z=math.cos(t*0.7)*15,16+math.sin(t*0.7)*15
		if i%40==0 then for _,c in ipairs(onTop) do Herd.boop(c,t-0.05,0,1,-math.sin(t*0.7),math.cos(t*0.7)) end end
		for _,c in ipairs(onTop) do
			Herd.step(c,ctx,DT,t)
			check(dist(c.x,c.z,0,16)<=12-K.margin+1e-6,"stays on the butte top: "..dist(c.x,c.z,0,16))
		end
	end
	-- Everyone else still treats the butte as solid.
	local d=creature("sunshell",0,16+12+2)
	Herd.step(d,ctxIn("canyon",{}),DT,0.1)
	check(dist(d.x,d.z,0,16)>=12+K.margin-1e-6,"the butte is solid from below")
end

---------------------------------------------------------------- Zip Tail (lapper)
local function lapDistance(lap,x,z)
	local best=math.huge
	local n=#lap.points
	for i=1,n do
		local a,b=lap.points[i],lap.points[i%n+1]
		local dx,dz=b[1]-a[1],b[2]-a[2]
		local l2=dx*dx+dz*dz
		local u=if l2>0 then math.clamp(((x-a[1])*dx+(z-a[2])*dz)/l2,0,1) else 0
		best=math.min(best,dist(x,z,a[1]+dx*u,a[2]+dz*u))
	end
	return best
end
do
	local h,list=spawnAll("canyon",7)
	local z1,z2=pick(list,"ziptail",1),pick(list,"ziptail",2)
	local lap=z1.kit.lap
	local stopById={}
	for _,stop in ipairs(lap.stops) do stopById[stop.id]=stop end
	local ctx=ctxIn("canyon",{})
	local states={}
	for i=1,16 do Herd.step(z1,ctx,DT,i*DT); states[i]=z1.state; if i<=15 then equal(z1.glowFeature,"rest_w","its stone glows while occupied") end end
	for i=1,12 do equal(states[i],"resting","slot 1 rests at rest_w first ("..i..")") end
	for i=13,15 do equal(states[i],"set","T-H1: the last 0.3 s of a rest is the set crouch ("..i..")") end
	equal(states[16],"lapping","then it launches"); check(z1.catchable,"a lapping Zip Tail is catchable")
	local arrivals,departures,glowSteps={},{},0
	local prevState,maxStep=z1.state,0
	for i=17,420 do
		local t=i*DT
		local x0,z0=z1.x,z1.z
		local prevGlow=z1.glowFeature
		Herd.step(z1,ctx,DT,t)
		maxStep=math.max(maxStep,dist(x0,z0,z1.x,z1.z))
		check(lapDistance(lap,z1.x,z1.z)<1e-6,"stays on THE RUN")
		check(z1.catchable,"never uncatchable")
		if z1.state=="lapping" and z1.glowFeature then
			glowSteps+=1
			local stop=stopById[z1.glowFeature]
			local ahead=((stop.s-z1.lapS)*z1.lapDir)%lap.length
			check(ahead<=K.lapSpeed*K.stoneGlowLead+1e-6,"a stone glows only within 1 s of arrival: "..ahead)
		end
		if z1.state=="resting" and prevState=="lapping" then
			table.insert(arrivals,z1.glowFeature)
			equal(prevGlow,z1.glowFeature,"the stone glowed before arrival")
			check(glowSteps>=9 and glowSteps<=11,"stone glows ~1 s ahead: "..glowSteps.." steps")
			local f=Arenas.feature("canyon",z1.glowFeature)
			check(dist(z1.x,z1.z,f.x,f.z)<1e-6,"rests on the stone")
		end
		if z1.state~="lapping" then glowSteps=0 end
		if z1.state=="lapping" and prevState=="set" and z1.lapStop==nil then table.insert(departures,{t=t,x=x0,z=z0}) end
		prevState=z1.state
	end
	check(maxStep<=K.lapSpeed*DT+1e-6,"T-H2: lap speed <= 32: "..maxStep)
	check(maxStep>=K.lapSpeed*DT-1e-6,"it really runs at 32")
	check(#arrivals>=6,"two full laps observed")
	local expect={"rest_e","rest_s","rest_w"}
	for i,id in ipairs(arrivals) do equal(id,expect[(i-1)%3+1],"forward lap visits rest_e, rest_s, rest_w") end
	local fromW={}
	for _,d in ipairs(departures) do if dist(d.x,d.z,-82,0)<1e-6 then table.insert(fromW,d.t) end end
	check(#fromW>=2,"departs rest_w at least twice")
	-- At each stone it shows 15 snapshots (1.5 s); the arrival and departure steps
	-- also carry part of the run, so a lap is L/32 + 3 x 1.4 s plus <= 1 step per leg.
	local lapTime=fromW[2]-fromW[1]
	local ideal=lap.length/K.lapSpeed+3*(K.restSeconds-DT)
	check(lapTime>=ideal-1e-6 and lapTime<=ideal+3*DT+1e-6,"lap + three 1.5 s rests: "..lapTime.." vs "..ideal)
	-- Slot 2 laps the other way at once.
	local arrivals2={}
	local prev2=z2.state
	for i=1,200 do
		Herd.step(z2,ctx,DT,i*DT)
		if i==1 then equal(z2.state,"lapping","slot 2 departs at once") end
		if z2.state=="resting" and prev2=="lapping" then table.insert(arrivals2,z2.glowFeature) end
		prev2=z2.state
	end
	local expect2={"rest_s","rest_e","rest_w"}
	for i,id in ipairs(arrivals2) do equal(id,expect2[(i-1)%3+1],"backward lap visits rest_s, rest_e, rest_w") end
	check(#arrivals2>=3,"slot 2 rests at every stone")
end
do -- It ignores players entirely (no flee, no swerve).
	local a=creature("ziptail",-82,0,{kit={lap=THE_RUN,dir=1}})
	local b=creature("ziptail",-82,0,{kit={lap=THE_RUN,dir=1}})
	local crowd={{x=-52,z=-10,id=1},{x=-20,z=-8,id=2},{x=0,z=-8,id=3},{x=-60,z=-6,id=4}}
	local ctxA,ctxB=ctxIn("canyon",{}),ctxIn("canyon",crowd)
	for i=1,200 do
		Herd.step(a,ctxA,DT,i*DT); Herd.step(b,ctxB,DT,i*DT)
		check(a.x==b.x and a.z==b.z and a.state==b.state,"players never change its path")
	end
end
do -- A frontal boop skids it (0.4 s) and reverses it; any other boop is ignored.
	local c=creature("ziptail",-82,0,{kit={lap=THE_RUN,dir=1,rest=0}})
	local ctx=ctxIn("canyon",{})
	local t=run(c,ctx,0,0.5)
	local fx,fz=math.cos(c.heading),math.sin(c.heading)
	Herd.boop(c,t+0.01,-fz,fx,fx,fz) -- dash from behind, same direction
	t=run(c,ctx,t,0.1)
	equal(c.state,"lapping","a boop from behind is ignored"); equal(c.lapDir,1,"direction kept")
	fx,fz=math.cos(c.heading),math.sin(c.heading)
	Herd.boop(c,t+0.01,fx,fz,-fz,fx) -- side-on dash
	t=run(c,ctx,t,0.1)
	equal(c.lapDir,1,"a side-on boop is ignored")
	fx,fz=math.cos(c.heading),math.sin(c.heading)
	local s0=c.lapS
	Herd.boop(c,t+0.01,-fz,fx,-fx,-fz) -- head-on dash
	local x0,z0=c.x,c.z
	local skids=0
	t=run(c,ctx,t,1,function(cc) if cc.state=="skid" then skids+=1; check(cc.x==x0 and cc.z==z0,"holds still while skidding"); check(cc.catchable,"skid is catchable") end end)
	equal(skids,4,"T-H1: a 0.4 s skid")
	equal(c.lapDir,-1,"then laps the other way")
	check(((s0-c.lapS)%THE_RUN.length)>0 and ((s0-c.lapS)%THE_RUN.length)<THE_RUN.length/2,"moving back along the lap")
	check(math.cos(c.heading)*fx+math.sin(c.heading)*fz<-0.9,"faces the other way")
	-- No dash direction: decided next step from where the nearest player stands.
	local d=creature("ziptail",-82,0,{kit={lap=THE_RUN,dir=1,rest=0}})
	local ahead={x=0,z=0,id=1}
	local ctx2=ctxIn("canyon",{ahead})
	local t2=run(d,ctx2,0,0.3)
	ahead.x,ahead.z=d.x+math.cos(d.heading)*4,d.z+math.sin(d.heading)*4
	Herd.boop(d,t2+0.01,0,1)
	run(d,ctx2,t2,0.1)
	equal(d.state,"skid","booped by a player ahead of it -> skid"); equal(d.lapDir,-1,"reversed")
	local e=creature("ziptail",-82,0,{kit={lap=THE_RUN,dir=1,rest=0}})
	local behind={x=0,z=0,id=1}
	local ctx3=ctxIn("canyon",{behind})
	local t3=run(e,ctx3,0,0.3)
	behind.x,behind.z=e.x-math.cos(e.heading)*4,e.z-math.sin(e.heading)*4
	Herd.boop(e,t3+0.01,0,1)
	run(e,ctx3,t3,0.1)
	equal(e.state,"lapping","booped from behind -> ignored")
end
do -- Event uses: a stampede route wins; without a lap it hops (no error).
	local c=creature("ziptail",0,0,{behavior="runner",route={{0,0},{40,0}},routeSpeed=20,lane=0,lag=0})
	run(c,openCtx({}),0,1)
	equal(c.state,"charging","stampede runner"); check(c.catchable,"stampede runners are catchable")
	local d=creature("ziptail",0,0)
	local ctx=openCtx({{x=-8,z=0,id=1}})
	local maxStep=0
	run(d,ctx,0,6,function(cc,t,px,pz) maxStep=math.max(maxStep,dist(px,pz,cc.x,cc.z)) end)
	check(finite(d.x) and finite(d.z),"kit-less Zip Tail is finite")
	check(maxStep<=WALK*DT+1e-6,"kit-less Zip Tail never outruns walk: "..maxStep)
	check(d.x>0,"and it runs from players (fallback awareness)")
end

---------------------------------------------------------------- Prism Prickle (cutter)
do
	local c=creature("prickle",0,0,{seed=5})
	local ctx=openCtx({})
	local lastTurns,lastLegX,lastLegZ=0,nil,nil
	local retractRun,retractRuns=0,{}
	local maxRetracted,maxGraze=0,0
	for i=1,400 do
		local t=i*DT
		local x0,z0=c.x,c.z
		Herd.step(c,ctx,DT,t)
		local dx,dz=c.x-x0,c.z-z0
		if dx*dx+dz*dz>1e-12 then check(math.abs(dx)<1e-9 or math.abs(dz)<1e-9,"axis-aligned skitter") end
		local step=math.sqrt(dx*dx+dz*dz)
		if c.state=="retracted" then
			maxRetracted=math.max(maxRetracted,step); retractRun+=1
			check(c.spinesOut==false,"spines in while retracted"); check(c.catchable,"retracted is catchable")
		else
			if retractRun>0 then table.insert(retractRuns,retractRun) end
			retractRun=0
			maxGraze=math.max(maxGraze,step)
		end
		if c.turns~=lastTurns then
			if lastLegX then check(math.abs(lastLegX*c.legX+lastLegZ*c.legZ)<1e-9,"every turn is 90 degrees") end
			if c.turns%K.turnsPerRetract==0 then equal(c.state,"retracted","T-H1: spines retract on every third turn") end
			lastTurns=c.turns
		end
		lastLegX,lastLegZ=c.legX,c.legZ
	end
	check(#retractRuns>=3,"retracts repeatedly")
	for _,n in ipairs(retractRuns) do equal(n,20,"T-H1: retracted for 2.0 s") end
	check(maxRetracted<=Creatures.byId.prickle.speed.idle*DT+1e-6,"rolls slowly while retracted")
	check(maxGraze<=Creatures.byId.prickle.speed.idle*DT+1e-6,"grazes at idle speed")
	check(dist(c.x,c.z,0,0)<=c.home.r+8,"skitters round its home")
end
do -- Flee: alert 0.3 s, then skitters off at <= 10 (x rarity bonus).
	local c=creature("prickle",0,0,{seed=9})
	local ctx=openCtx({{x=-10,z=0,id=1}})
	local states,maxStep={},0
	run(c,ctx,0,3,function(cc,t,px,pz) table.insert(states,cc.state); if cc.state=="flee" then maxStep=math.max(maxStep,dist(px,pz,cc.x,cc.z)) end end)
	equal(states[1],"alert"); equal(states[3],"alert"); check(states[4]=="flee" or states[4]=="retracted","T-H1: flees after 0.3 s")
	check(maxStep<=Creatures.byId.prickle.speed.flee*DT+1e-6 and maxStep>0,"T-H2: Prickle flees at <= 10: "..maxStep)
	check(c.x>0,"flees away from the player")
end
do -- Spines cut ribbons within 2.5 studs (samples or segments), never while retracted.
	local c=creature("prickle",0,0)
	Herd.step(c,openCtx({}),DT,0.1)
	check(c.spinesOut==true,"spines out")
	local function line(off,id) return {userId=id or 42,path={{x=c.x+off,z=c.z-10,t=0},{x=c.x+off,z=c.z+10,t=0.1}}} end
	local cuts=Herd.cuts(c,{line(2.4)},0.1)
	equal(#cuts,1,"a segment 2.4 studs away is cut"); equal(cuts[1].userId,42); equal(cuts[1].reason,"spines")
	equal(#Herd.cuts(c,{line(2.6)},0.1),0,"2.6 studs away is safe")
	equal(#Herd.cuts(c,{line(-1,1),line(2,2),line(30,3)},0.1),2,"every ribbon within reach is cut, once each")
	equal(#Herd.cuts(c,{{userId=1,path={{x=c.x+1,z=c.z,t=0}}}},0.1),1,"a lone sample within reach is cut")
	equal(#Herd.cuts(c,{},0.1),0,"no ribbons"); equal(#Herd.cuts(c,nil,0.1),0,"nil ribbons")
	equal(#Herd.cuts(c,{{userId=1},{userId=2,path={}}},0.1),0,"malformed ribbons")
	c.retractUntil=5
	equal(#Herd.cuts(c,{line(1)},0.1),0,"no cuts while retracted")
	c.retractUntil=nil; c.state="dazed"
	equal(#Herd.cuts(c,{line(1)},0.1),0,"no cuts while dazed")
	local pip=creature("pip",0,0)
	Herd.step(pip,openCtx({}),DT,0.1)
	equal(#Herd.cuts(pip,{line(0.5)},0.1),0,"other species never cut")
	-- During a real retraction window the spines are in.
	local d=creature("prickle",0,0,{seed=5})
	local ctx=openCtx({})
	local sawRetract=false
	for i=1,200 do
		Herd.step(d,ctx,DT,i*DT)
		local cut=#Herd.cuts(d,{{userId=1,path={{x=d.x+1,z=d.z-5,t=0},{x=d.x+1,z=d.z+5,t=0}}}},i*DT)
		if d.state=="retracted" then sawRetract=true; equal(cut,0,"retracted: the TIGHT window") else equal(cut,1,"spines out cut") end
	end
	check(sawRetract,"retraction observed")
end

---------------------------------------------------------------- Dune Fin (burrower)
do
	local h,list=spawnAll("canyon",7)
	local fin=pick(list,"dunefin")
	local kit=fin.kit
	local ctx=ctxIn("canyon",{{x=-66,z=28,id=1},{x=-60,z=22,id=2,dashing=true,dashX=1,dashZ=0}})
	local breaches,glowAt,catchRun,catchRuns={},nil,0,{}
	local prevState=nil
	local maxSwim=0
	for i=1,700 do
		local t=i*DT
		local x0,z0=fin.x,fin.z
		local prevGlow=fin.glowFeature
		if i%17==0 then Herd.boop(fin,t-0.05,0,1,1,0) end
		Herd.step(fin,ctx,DT,t)
		check(finite(fin.x) and finite(fin.z) and finite(fin.height),"finite")
		check(dist(fin.x,fin.z,kit.cx,kit.cz)<=10+1e-6,"stays on the Sand Flats")
		equal(fin.boopLeft,nil,"boops are ignored")
		if fin.state=="burrowed" then
			check(not fin.catchable,"burrowed is uncatchable")
			check(fin.height==0,"under the sand")
			maxSwim=math.max(maxSwim,dist(x0,z0,fin.x,fin.z))
			if fin.glowFeature and not prevGlow then glowAt=t end
			if prevGlow then equal(fin.glowFeature,prevGlow,"the glow stays on the target until the breach") end
		end
		if fin.catchable then catchRun+=1 elseif catchRun>0 then table.insert(catchRuns,catchRun); catchRun=0 end
		if fin.state=="basking" and prevState=="burrowed" then
			table.insert(breaches,{t=t,glow=prevGlow})
			check(glowAt~=nil and math.abs((t-glowAt)-K.moundGlowLead)<=DT+1e-6,"T-H1: the mound glows 1.5 s ahead: "..tostring(glowAt and t-glowAt))
			local m=nil
			for _,mm in ipairs(kit.mounds) do if mm.id==prevGlow then m=mm end end
			check(m~=nil and dist(fin.x,fin.z,m.x,m.z)<1e-6,"breaches on the glowing mound")
			check(fin.glowFeature==nil,"no glow while basking")
			glowAt=nil
		end
		prevState=fin.state
	end
	check(maxSwim<=Creatures.byId.dunefin.speed.burrowed*DT+1e-6,"T-H2: swims at <= 18: "..maxSwim)
	check(#breaches>=6,"breaches every 8-9 s: "..#breaches)
	for k,b in ipairs(breaches) do
		local m=kit.mounds[kit.order[(k-1)%#kit.order+1]]
		equal(b.glow,m.id,"fixed mound order ("..k..")")
	end
	check(#catchRuns>=5,"catch windows observed")
	for _,n in ipairs(catchRuns) do equal(n,30,"T-H1: catchable for exactly 3.0 s at a mound") end
	for k=2,#breaches do
		local gap=breaches[k].t-breaches[k-1].t
		check(gap>=K.baskSeconds+K.swimMin-1e-6 and gap<=K.baskSeconds+K.swimMax+DT+1e-6,"5-6 s burrowed between mounds: "..gap)
	end
end
do -- Breach arc and dive telegraph.
	local fin=creature("dunefin",-66,28,{kit={mounds={{id="m1",x=-56,z=28},{id="m2",x=-76,z=28}},order={1,2},cx=-66,cz=28,spin=1}})
	local ctx=ctxIn("canyon",{})
	local states,heights={},{}
	local t=0
	while fin.state~="basking" and t<10 do t+=DT; Herd.step(fin,ctx,DT,t) end
	equal(fin.state,"basking","breached")
	for i=1,30 do t+=DT; Herd.step(fin,ctx,DT,t); states[i]=fin.state; heights[i]=fin.height end
	local maxH=0
	for i=1,4 do maxH=math.max(maxH,heights[i]) end
	check(maxH>0.5 and maxH<=K.breachHeight+1e-9,"arching breach: "..maxH)
	for i=1,24 do check(states[i]=="basking","basking "..i) end
	for i=25,29 do equal(states[i],"diving","T-H1: 0.5 s dive telegraph ("..i..")") end
	equal(states[30],"burrowed","then it dives")
	-- Kit-less: a clump that flees (fallback awareness), no error.
	local d=creature("dunefin",0,0)
	local maxStep=0
	run(d,openCtx({{x=-8,z=0,id=1}}),0,5,function(cc,_,px,pz) maxStep=math.max(maxStep,dist(px,pz,cc.x,cc.z)) end)
	check(d.x>0 and maxStep<=WALK*DT,"kit-less Dune Fin flees: "..d.x)
end

---------------------------------------------------------------- Crownlet (leader)
local function courtOf(list,homeX)
	for _,c in ipairs(list) do
		if c.def.id=="crownlet" and c.home.x==homeX and c.kit.court.leader==c then return c.kit.court end
	end
	return nil
end
do
	local h,list=spawnAll("aurora",11)
	local court=courtOf(list,-10)
	local leader,f1,f2=court.members[1],court.members[2],court.members[3]
	local herd={leader,f1,f2}
	local player={x=-10,z=62,id=1}
	local ctx=ctxIn("aurora",{player},{pods={[leader.podId]=herd},herd=herd})
	local leaderPath={}
	local t=0
	local maxFollow,minGap1,trailErr=0,math.huge,0
	for i=1,60 do
		t=i*DT
		for _,c in ipairs(herd) do
			local x0,z0=c.x,c.z
			Herd.step(c,ctx,DT,t)
			if c~=leader then maxFollow=math.max(maxFollow,dist(x0,z0,c.x,c.z)) end
			check(finite(c.x) and finite(c.z),"finite court")
		end
		leaderPath[i]={x=leader.x,z=leader.z}
		if i>25 then
			minGap1=math.min(minGap1,dist(f1.x,f1.z,leader.x,leader.z))
			local back=leaderPath[i-5]
			trailErr=math.max(trailErr,math.min(dist(f1.x,f1.z,back.x,back.z),math.abs(dist(f1.x,f1.z,leader.x,leader.z)-K.courtGap)))
		end
		-- the player walks after the leader
		local dx,dz=leader.x-player.x,leader.z-player.z
		local d=math.sqrt(dx*dx+dz*dz)
		if d>8 then player.x+=dx/d*2.0; player.z+=dz/d*2.0 end
	end
	check(maxFollow<=K.courtCatchup*DT+1e-6,"T-H2: followers never exceed 20: "..maxFollow)
	check(minGap1>=K.courtGap-0.6,"follower 1 keeps its place behind the leader: "..minGap1)
	check(trailErr<=2.5,"follower 1 walks the leader's path 0.5 s behind: "..trailErr)
	check(leader.state=="flee" or leader.state=="alert","the leader flees the player")
	check(f1.state==leader.state or f1.state=="graze","followers mirror the leader")
	-- Only a follower taken: the leader bolts at 18 for 4 s.
	f2.gone=true; f2.claimed=true
	local reactions=Herd.onCaptured({f2},ctx,t)
	equal(#reactions,1,"one reaction"); equal(reactions[1].kind,"bolt"); check(reactions[1].creature==leader,"the leader bolts")
	local boltSteps,fast=0,0
	for i=1,50 do
		t+=DT
		local x0,z0=leader.x,leader.z
		for _,c in ipairs(herd) do Herd.step(c,ctx,DT,t) end
		local step=dist(x0,z0,leader.x,leader.z)
		-- (+0.1: sliding along the rim wall, the boundary push adds a few hundredths)
		check(step<=K.boltSpeed*DT+0.1,"T-H2: bolt <= 18: "..step)
		if i<=40 then boltSteps+=1; equal(leader.state,"flee","bolting"); if step>K.boltSpeed*DT*0.8 then fast+=1 end
		else check(step<=Creatures.byId.crownlet.speed.flee*1.12*DT+0.1,"back to its flee speed after 4 s: "..step) end
	end
	check(fast>=20,"really bolts at ~18: "..fast)
end
do -- Leader taken alone: followers freeze (confused, catchable) 3 s, then the front one leads.
	local h,list=spawnAll("aurora",11)
	local court=courtOf(list,-30)
	local leader,f1,f2=court.members[1],court.members[2],court.members[3]
	local herd={leader,f1,f2}
	local player={x=-30,z=-40,id=1}
	local ctx=ctxIn("aurora",{player},{pods={[leader.podId]=herd}})
	local t=0
	for i=1,20 do t=i*DT; for _,c in ipairs(herd) do Herd.step(c,ctx,DT,t) end end
	leader.gone=true; leader.claimed=true
	local reactions=Herd.onCaptured({{creature=leader}},ctx,t)
	equal(#reactions,2,"both followers react"); equal(reactions[1].kind,"freeze"); equal(reactions[2].kind,"freeze")
	equal(f1.state,"confused","frozen at once"); equal(Herd.CODES[f1.state],15,"confused = code 15")
	local x1,z1,x2,z2=f1.x,f1.z,f2.x,f2.z
	local frozen=0
	for i=1,40 do
		t+=DT
		for _,c in ipairs(herd) do Herd.step(c,ctx,DT,t) end
		if f1.state=="confused" then
			frozen+=1
			check(f1.catchable and f2.catchable,"confused followers are catchable")
			check(f1.x==x1 and f1.z==z1 and f2.x==x2 and f2.z==z2,"frozen in place")
		end
	end
	equal(frozen,29,"T-H1: frozen 3.0 s (30 steps including the capture step)")
	check(court.leader==f1,"the front follower leads after the freeze")
	check(dist(f1.x,f1.z,x1,z1)>0.5,"the new leader moves again")
	-- Both followers taken too: nothing left, no error.
	f1.gone=true; f2.gone=true
	equal(#Herd.onCaptured({f1,f2},ctx,t),0,"an empty court never errors")
	equal(#Herd.onCaptured(nil,ctx,t),0,"nil list"); equal(#Herd.onCaptured({creature("pip",0,0)},ctx,t),0,"no courts")
end
do -- The whole court huddles when wrapped (one ring catches all three).
	local h,list=spawnAll("aurora",11)
	local court=courtOf(list,-10)
	local leader=court.members[1]
	local ring=arc(leader.x,leader.z,8,0,TAU,36)
	check(Herd.encircle(leader,ring,1,Loop.enclosedFraction),"a wrapped Crownlet huddles")
	Herd.step(leader,ctxIn("aurora",{}),DT,1.05)
	equal(leader.state,"huddle")
end

---------------------------------------------------------------- Ribbubble (floater)
do -- A walking player never startles it: it walks away (catchable).
	local c=creature("ribbubble",0,0,{kit={wind={x=0,z=1}}})
	local walker={x=-10,z=0,id=1,speed=20}
	run(c,openCtx({walker}),0,1.5,function(cc) check(cc.state~="puff" and cc.state~="floating","walkers never startle it"); check(cc.catchable) end)
	check(c.state=="flee" or c.state=="alert","it ambles away instead")
end
do -- A dash inside 14: puff 0.35 s (catchable), float 2.5 s up to 10 (uncatchable), drift downwind at 6.
	local c=creature("ribbubble",0,0,{kit={wind={x=0,z=1}}})
	local dasher={x=-12,z=0,id=1,dashing=true,dashX=1,dashZ=0,speed=40}
	local ctx=openCtx({dasher})
	Herd.step(c,ctx,DT,0.1)
	equal(c.state,"puff","T-H1: startled within one step"); check(c.catchable,"the puff is catchable")
	dasher.dashing=false; dasher.speed=0; dasher.x=-40
	local puff,float,maxH,maxDrift=1,0,0,0
	local landX,landZ=c.landX,c.landZ
	run(c,ctx,0.1,3.4,function(cc,t,px,pz)
		if cc.state=="puff" then puff+=1; equal(cc.x,0); check(cc.catchable) end
		if cc.state=="floating" then
			float+=1; check(not cc.catchable,"floating is uncatchable")
			maxH=math.max(maxH,cc.height); maxDrift=math.max(maxDrift,dist(px,pz,cc.x,cc.z))
			if landX==nil then landX,landZ=cc.landX,cc.landZ end
		end
	end)
	equal(puff,4,"T-H1: cheeks puff 0.35 s (4 steps at 10 Hz)")
	equal(float,25,"T-H1: floats 2.5 s")
	near(maxH,K.floatHeight,1e-6,"floats 10 studs up")
	check(maxDrift<=Creatures.byId.ribbubble.speed.drift*DT+1e-6,"T-H2: drifts at <= 6: "..maxDrift)
	check(c.z>12,"drifts downwind (+z): "..c.z)
	check(landX~=nil and dist(c.x,c.z,landX,landZ)<=1.5,"lands on the predicted shadow")
	equal(c.height,0,"back on the ground"); check(c.catchable,"catchable after landing")
	-- Grace 1.0 s after landing, then a dash startles it again.
	local landedAt=3.5
	dasher.x,dasher.z,dasher.dashing=c.x-6,c.z,true
	local again
	run(c,ctx,landedAt,1.5,function(cc,t) if cc.state=="puff" and not again then again=t end end)
	check(again~=nil and again>=3.0+K.floatGrace-1e-6,"no re-startle inside the 1 s grace: "..tostring(again))
end
do -- Faster than 26 without dashing (ice / wind lane) startles it; a boop puffs it, no shove.
	local c=creature("ribbubble",0,0)
	Herd.step(c,openCtx({{x=-10,z=0,id=1,speed=27}}),DT,0.1)
	equal(c.state,"puff","speed > 26 startles")
	local d=creature("ribbubble",0,0)
	Herd.step(d,openCtx({{x=-10,z=0,id=1,speed=26}}),DT,0.1)
	check(d.state~="puff","exactly 26 does not")
	local e=creature("ribbubble",0,0)
	Herd.step(e,openCtx({{x=-30,z=0,id=1,dashing=true}}),DT,0.1)
	check(e.state~="puff","a dash outside 14 does not")
	local f=creature("ribbubble",0,0)
	Herd.boop(f,0.05,0,1,1,0)
	equal(f.boopLeft,nil,"no shove")
	Herd.step(f,openCtx({}),DT,0.1)
	equal(f.state,"puff","a boop startles it upward")
	run(f,openCtx({}),0.1,1)
	check(f.z>0,"no wind kit: drifts away from the boop")
end

---------------------------------------------------------------- Starwhirl (blinker)
do
	local h,list=spawnAll("aurora",11)
	local s=pick(list,"starwhirl")
	local spire=s.kit.spire
	local ctx=ctxIn("aurora",{},{ribbons={},enclosedFraction=Loop.enclosedFraction})
	local t=run(s,ctx,0,5,function(cc,_,px,pz)
		near(dist(cc.x,cc.z,spire.x,spire.z),10,1e-6,"orbits at radius 10")
		check(dist(px,pz,cc.x,cc.z)<=Creatures.byId.starwhirl.speed.orbit*DT+1e-6,"T-H2: orbit <= 20")
		equal(cc.state,"orbit"); check(cc.catchable,"orbiting is catchable")
	end)
	-- 60 % of the angle: nothing happens.
	ctx.ribbons={{userId=1,path=arc(s.x,s.z,6,0,0.6*TAU,21)}}
	t=run(s,ctx,t,0.1)
	equal(s.state,"orbit","a 60 % ring does not spook it")
	-- 80 %: spin-up (still, catchable) 0.5 s, blink 9 studs to the widest gap (uncatchable 0.2 s).
	local cx,cz=s.x,s.z
	ctx.ribbons={{userId=1,path=arc(cx,cz,6,0,0.8*TAU,28)}}
	t=run(s,ctx,t,0.1)
	equal(s.state,"spinup","T-H1: > 70 % enclosed -> spin-up within one step"); check(s.catchable,"spin-up is catchable")
	local gx,gz=math.cos(0.9*TAU),math.sin(0.9*TAU)
	check(math.cos(s.heading)*gx+math.sin(s.heading)*gz>0.99,"the blink line points at the widest gap")
	local sx,sz=s.x,s.z
	local spin,blink=1,0
	local blinkFromX,blinkFromZ
	t=run(s,ctx,t,1,function(cc)
		if cc.state=="spinup" then spin+=1; check(cc.x==sx and cc.z==sz,"holds still while winding up") end
		if cc.state=="blinking" then blink+=1; check(not cc.catchable,"blinking is uncatchable") end
	end)
	equal(spin,5,"T-H1: 0.5 s spin-up"); equal(blink,2,"T-H1: 0.2 s blink")
	local bx,bz=s.blinkToX-sx,s.blinkToZ-sz
	near(math.sqrt(bx*bx+bz*bz),K.blinkDistance,1e-6,"blinks 9 studs")
	check((bx*gx+bz*gz)/K.blinkDistance>0.99,"toward the widest gap")
	-- Cooldown 4 s from the blink: the same ring does not trigger again until then.
	local again
	ctx.ribbons={{userId=1,path=arc(s.x,s.z,6,0,0.8*TAU,28)}}
	local blinkAt=s.blinkReadyAt-K.blinkCooldown
	local probe=t
	for i=1,60 do
		probe=t+i*DT
		ctx.ribbons[1].path=arc(s.x,s.z,6,0,0.8*TAU,28)
		Herd.step(s,ctx,DT,probe)
		if s.state=="spinup" and not again then again=probe end
		check(dist(s.x,s.z,spire.x,spire.z)<40,"never far from its spire")
	end
	check(again~=nil and again-blinkAt>=K.blinkCooldown-1e-6 and again-blinkAt<=K.blinkCooldown+DT+1e-6,
		"4 s blink cooldown: "..tostring(again and again-blinkAt))
	-- Back to its orbit after a blink (regroup at <= 8).
	ctx.ribbons={}
	local maxRegroup=0
	run(s,ctx,probe,8,function(cc,_,px,pz) if cc.state=="regroup" then maxRegroup=math.max(maxRegroup,dist(px,pz,cc.x,cc.z)) end end)
	check(maxRegroup<=K.regroupSpeed*DT+1e-6,"T-H2: regroups at <= 8")
	equal(s.state,"orbit","back on its orbit"); near(dist(s.x,s.z,spire.x,spire.z),10,1e-6,"radius 10 again")
end
do -- Default winding when ctx has no enclosedFraction; far ribbons are culled; boops ignored.
	local s=creature("starwhirl",0,0,{kit={spire={id="x",x=10,z=0,r=10}}})
	local ctx=openCtx({},{ribbons={{userId=1,path=arc(0,0,5,0,0.85*TAU,30)}}})
	Herd.step(s,ctx,DT,0.1)
	equal(s.state,"spinup","default winding counts the ring")
	local s2=creature("starwhirl",0,0,{kit={spire={id="x",x=10,z=0,r=10}}})
	local ctx2=openCtx({},{ribbons={{userId=1,path=arc(120,0,5,0,TAU,30)}}})
	Herd.step(s2,ctx2,DT,0.1)
	equal(s2.state,"orbit","a ribbon far away is ignored")
	local s3=creature("starwhirl",0,0,{kit={spire={id="x",x=10,z=0,r=10}}})
	Herd.boop(s3,0,0,1,1,0)
	equal(s3.boopLeft,nil,"boops are ignored")
	local s4=creature("starwhirl",0,0)
	run(s4,openCtx({{x=-8,z=0,id=1}}),0,3)
	check(s4.x>0,"kit-less Starwhirl flees like a clump")
end

---------------------------------------------------------------- Antlume (charger)
do -- Patrol: ignores players, idle speed, pauses at each post.
	local h,list=spawnAll("aurora",11)
	local a=pick(list,"antlume")
	local posts=a.kit.posts
	local ctx=ctxIn("aurora",{{x=a.x+3,z=a.z,id=1}})
	local visits,maxStep,lastPost={},0,nil
	run(a,ctx,0,40,function(cc,_,px,pz)
		maxStep=math.max(maxStep,dist(px,pz,cc.x,cc.z))
		equal(cc.state,"graze","patrolling (ignores players)"); check(cc.catchable)
		for i,p in ipairs(posts) do if dist(cc.x,cc.z,p.x,p.z)<1 and lastPost~=i then lastPost=i; table.insert(visits,i) end end
	end)
	check(maxStep<=Creatures.byId.antlume.speed.idle*DT+1e-6,"T-H2: patrols at <= 5: "..maxStep)
	check(#visits>=3,"walks post to post: "..#visits)
	for i=2,#visits do check(visits[i]~=visits[i-1],"alternates posts") end
end
do -- Wrap: rear 0.8 s (catchable) -> charge 40 studs at <= 34 (uncatchable, cuts) -> winded 3 s (catchable).
	local a=creature("antlume",0,0,{kit={posts={{x=-30,z=0},{x=30,z=0}}}})
	local player={x=20,z=0.001,id=1}
	local ctx=openCtx({player})
	local t=run(a,ctx,0,0.2)
	check(Herd.onWrap(a,t+0.05,a.x-5,a.z),"the first wrap makes it rear")
	equal(a.state,"rear","T-H1: rears at once"); check(a.catchable,"rearing is catchable")
	check(not Herd.onWrap(a,t+0.06,0,0),"a second wrap during the rear does not restart it")
	local x0,z0=a.x,a.z
	local ux,uz=math.cos(a.heading),math.sin(a.heading)
	local px0,pz0=player.x-x0,player.z-z0
	check((ux*px0+uz*pz0)/math.sqrt(px0*px0+pz0*pz0)>0.9999,"the charge line points at the nearest player")
	player.x,player.z=-50,50 -- the player sidesteps; the charge line is already set
	local rear,ramp,winded=0,0,0
	local maxStep=0
	local cutsSeen=0
	local endX,endZ
	local ribbon={userId=9,path={{x=x0+25*ux+6*uz,z=z0+25*uz-6*ux,t=0},{x=x0+25*ux-6*uz,z=z0+25*uz+6*ux,t=0}}}
	local side={userId=10,path={{x=x0-3*uz,z=z0+3*ux,t=0},{x=x0+40*ux-3*uz,z=z0+40*uz+3*ux,t=0}}}
	t=run(a,ctx,t,6,function(cc,tt,px,pz)
		local step=dist(px,pz,cc.x,cc.z)
		if cc.state=="rear" then rear+=1; check(step==0,"rears in place") end
		if cc.state=="rampage" then
			ramp+=1; maxStep=math.max(maxStep,step); check(not cc.catchable,"charging Antlume is uncatchable")
			check(math.abs((cc.x-x0)*uz-(cc.z-z0)*ux)<1e-9,"a straight charge line")
			for _,cut in ipairs(Herd.cuts(cc,{ribbon,side},tt)) do
				cutsSeen+=1; equal(cut.userId,9,"only the crossed ribbon is cut"); equal(cut.reason,"charge")
			end
		end
		if cc.state=="winded" then
			winded+=1; check(cc.catchable,"winded is catchable"); check(step==0,"stands still")
			if not endX then endX,endZ=cc.x,cc.z end
		end
	end)
	equal(rear,8,"T-H1: rears 0.8 s"); equal(ramp,12,"charges ~1.2 s"); equal(winded,30,"T-H1: winded 3.0 s")
	check(maxStep<=Creatures.byId.antlume.speed.charge*DT+1e-6,"T-H2: charge <= 34: "..maxStep)
	near((endX-x0)*ux+(endZ-z0)*uz,K.chargeDistance,1e-6,"charges 40 studs toward where the player stood")
	check(cutsSeen>=1 and cutsSeen<=3,"cuts the ribbon it crosses (each step its sweep passes within 2.5): "..cutsSeen)
	equal(a.state,"graze","back to patrolling")
	check(Herd.onWrap(a,t,0,0),"a later wrap makes it charge again")
	-- Boops are ignored while rearing / charging / winded.
	Herd.boop(a,t+0.01,0,1,1,0)
	equal(a.boopLeft,nil,"no shove while rearing")
end
do -- The charge stops at the terrace cliff (never tunnels off the terrace).
	local a=creature("antlume",10,-50,{kit={posts={{x=0,z=-52},{x=20,z=-52}}}})
	local ctx=ctxIn("aurora",{{x=10,z=-20,id=1}})
	local t=run(a,ctx,0,0.1)
	Herd.onWrap(a,t,10,-50)
	local sawWinded=false
	run(a,ctx,t,3,function(cc) check(cc.z<=-42.5,"stays on the terrace: "..cc.z); if cc.state=="winded" then sawWinded=true end end)
	check(sawWinded,"winded after hitting the cliff")
end
do -- Who charges: only Antlumes running their own behaviour; kit-less ones too.
	check(not Herd.onWrap(creature("sunshell",0,0),0,0,0),"other species never charge")
	check(not Herd.onWrap(creature("antlume",0,0,{behavior="hopper"}),0,0,0),"a golden (hopper) Antlume does not charge")
	check(not Herd.onWrap(creature("antlume",0,0,{gone=true}),0,0,0),"a caught one does not charge")
	local a=creature("antlume",0,0)
	check(Herd.onWrap(a,0,-5,0),"a kit-less Antlume still charges")
	run(a,openCtx({}),0,4.5)
	equal(a.state,"winded","winded after the charge")
	near(a.x,K.chargeDistance,1e-6,"no threat recorded: charges away from the loop centre")
	run(a,openCtx({}),4.5,1)
	equal(a.state,"graze","calm again")
	equal(Herd.behaviorOf(a),"clump","then clumps again")
end

---------------------------------------------------------------- encircle / fallbacks
do -- Species with their own ribbon counterplay never huddle; kit-less fallbacks do.
	local h,list=spawnAll("canyon",7)
	local _,list2=spawnAll("aurora",11)
	for _,c in ipairs(list2) do table.insert(list,c) end
	for _,c in ipairs(list) do
		local ring=arc(c.x,c.z,6,0,TAU,36)
		local key=Herd.behaviorOf(c)
		if key=="leader" then check(Herd.encircle(c,ring,1,Loop.enclosedFraction),"courts huddle")
		else check(not Herd.encircle(c,ring,1,Loop.enclosedFraction),c.def.id.." ("..key..") keeps its own counterplay") end
	end
	for _,id in ipairs({"dunefin","starwhirl","antlume","crownlet"}) do
		local c=creature(id,0,0)
		check(Herd.encircle(c,arc(0,0,6,0,TAU,36),1,Loop.enclosedFraction),"kit-less "..id.." huddles like a clump")
	end
end
local CANYON={"sunshell","ziptail","prickle","dunefin"}
local AURORA={"crownlet","ribbubble","starwhirl","antlume"}
do -- Bloom Burst feeders, goldens (hopper, speeds x1.35) and stampede natives: no errors, no NaN.
	for arenaId,ids in pairs({canyon=CANYON,aurora=AURORA}) do
		for _,id in ipairs(ids) do
			local def=Creatures.byId[id]
			local after=Herd.species[if id=="cubloom" then "clump" else Herd.behaviorOf({def=def})] or Herd.species.clump
			local hx,hz=if arenaId=="canyon" then -20 else 0,if arenaId=="canyon" then 40 else 30
			local feeder=creature(id,hx,hz,{behavior="feeder",feedUntil=2,behaviorAfter=after})
			local gdef=table.clone(def); gdef.speed=table.clone(def.speed)
			for k,v in pairs(gdef.speed) do gdef.speed[k]=v*1.35 end
			local golden=creature(id,hx+4,hz,{def=gdef,behavior="hopper",golden=true,wary=3})
			local runner=creature(id,hx,hz,{behavior="runner",route={{hx,hz},{hx+30,hz}},routeSpeed=24,lane=1,lag=0.2})
			local player={x=hx-10,z=hz,id=1,dashing=false,speed=0}
			local ctx=ctxIn(arenaId,{player},{ribbons={},herd={feeder,golden,runner}})
			for i=1,120 do
				local t=i*DT
				player.x=hx-10+math.sin(t)*8; player.dashing=i%20<3; player.dashX,player.dashZ=1,0; player.speed=if player.dashing then 60 else 20
				if i%25==0 then
					Herd.boop(feeder,t-0.05,0,1,1,0); Herd.boop(golden,t-0.05,0,1,1,0)
					Herd.onWrap(feeder,t-0.05,hx,hz); Herd.onWrap(golden,t-0.05,hx,hz)
				end
				for _,c in ipairs({feeder,golden,runner}) do
					if not c.finished then
						Herd.step(c,ctx,DT,t)
						check(finite(c.x) and finite(c.z) and finite(c.heading),id.." event creature finite")
						check(c.state~=nil and Herd.CODES[c.state]~=nil,id.." event state has a code: "..tostring(c.state))
					end
					Herd.cuts(c,ctx.ribbons,t)
				end
			end
			equal(runner.state,"charging",id.." stampede runner charges")
		end
	end
	-- Records with odd kits and legends never error.
	local odd={{"ziptail",{}},{"ziptail",{lap={length=0,points={}}}},{"dunefin",{mounds={}}},{"crownlet",{}},
		{"starwhirl",{spire={}}},{"antlume",{posts={}}},{"ribbubble",{wind={}}},{"grandbloom",nil},{"static_puff",nil}}
	for _,entry in ipairs(odd) do
		local c=creature(entry[1],0,0,{kit=entry[2]})
		local ctx=openCtx({{x=-5,z=0,id=1,dashing=true,speed=40}})
		run(c,ctx,0,3)
		Herd.boop(c,3.01,0,1,1,0); Herd.onWrap(c,3.01,0,0)
		run(c,ctx,3,3)
		check(finite(c.x) and finite(c.z),entry[1].." with an odd kit stays finite")
		check(#Herd.cuts(c,{{userId=1,path={{x=c.x,z=c.z,t=0}}}},6)>=0,"cuts never errors")
	end
end

---------------------------------------------------------------- soak
-- Every Canyon / Aurora Spark (kits from Habitat, plus kit-less and Bloom Burst
-- copies) for 300 s against two players who walk, dash, boop, lay ribbons and
-- wrap Antlumes. Every step: finite, in bounds, never inside a solid, state has a
-- code, catchable matches the state, speed within its cap.
local function soak(arenaId,seed,seconds)
	local a=ARENA[arenaId]
	local h,list=spawnAll(arenaId,seed)
	local ids=if arenaId=="canyon" then CANYON else AURORA
	for _,id in ipairs(ids) do
		-- kit-less (storm burst / wild Rare+) and Bloom Burst copies at the species' own habitat
		local hab
		for _,pod in ipairs(Arenas[arenaId].pods) do if pod.species==id then hab=h.habitats[pod.habitat] end end
		local home={x=hab.x,z=hab.z,r=hab.r or 8,on=hab.on}
		local off=if hab.around then 10 else 1 -- an orbit habitat's centre is its spire
		table.insert(list,creature(id,hab.x+off,hab.z+1,{home=home,wary=4,rarityFlee=0.12}))
		table.insert(list,creature(id,hab.x-off,hab.z-1,{home=home,behavior="feeder",feedUntil=5,
			behaviorAfter=Herd.species[Herd.behaviorOf({def=Creatures.byId[id]})]}))
	end
	local pods={}
	for _,c in ipairs(list) do
		if c.podId then pods[c.podId]=pods[c.podId] or {}; table.insert(pods[c.podId],c) end
	end
	local cx,cz=0,0
	for _,p in ipairs(a.def.bounds) do cx+=p[1]/#a.def.bounds; cz+=p[2]/#a.def.bounds end
	local players={{x=cx,z=cz,id=1},{x=cx+10,z=cz,id=2}}
	local tour={}
	for _,hab in pairs(h.habitats) do table.insert(tour,{x=hab.x,z=hab.z,ring=(hab.r or 8)+4}) end
	table.sort(tour,function(p,q) return p.x<q.x end)
	local trails={{},{}}
	local ribbons={}
	local ctx=ctxIn(arenaId,players,{pods=pods,herd=list,ribbons=ribbons,enclosedFraction=Loop.enclosedFraction})
	local states={}
	local stats={steps=0,cuts=0,blinks=0,charges=0,slides=0,floats=0,breaches=0,captures=0}
	local captured=false
	for i=1,math.floor(seconds/DT) do
		local t=i*DT
		-- players at <= 24, dashing every 3 s: player 1 tours the habitats, circling
		-- each one for 8 s just outside its radius (rings, cuts, blinks, wraps);
		-- player 2 wanders the whole arena on a Lissajous curve.
		for k,p in ipairs(players) do
			local nx,nz
			if k==1 then
				local stop=tour[math.floor(t/8)%#tour+1]
				local ang=t*22/stop.ring
				nx,nz=stop.x+math.cos(ang)*stop.ring,stop.z+math.sin(ang)*stop.ring
			else
				nx,nz=cx+55*math.sin(0.21*t+k),cz+35*math.sin(0.36*t+k*2)
			end
			nx,nz=a.clampInside(nx,nz,3)
			local dx,dz=nx-p.x,nz-p.z
			local m=math.sqrt(dx*dx+dz*dz)
			if m>2.4 then nx,nz=p.x+dx/m*2.4,p.z+dz/m*2.4 end
			p.speed=math.min(m,2.4)/DT
			local dashStart=(i+k*7)%30==0
			p.dashing=(i+k*7)%30<4
			if m>1e-6 then p.dashX,p.dashZ=dx/m,dz/m end
			p.x,p.z=nx,nz
			if dashStart and p.dashX then
				for _,c in ipairs(list) do
					if not c.gone then
						local rx,rz=c.x-p.x,c.z-p.z
						local along=rx*p.dashX+rz*p.dashZ
						local sideD=rx*(-p.dashZ)+rz*p.dashX
						if along>-2 and along<17 and math.abs(sideD)<=5 then
							local sign=if sideD>=0 then 1 else -1
							Herd.boop(c,t-0.05,-p.dashZ*sign,p.dashX*sign,p.dashX,p.dashZ)
						end
					end
				end
			end
			table.insert(trails[k],{x=p.x,z=p.z,t=t})
			while #trails[k]>46 do table.remove(trails[k],1) end
		end
		table.clear(ribbons)
		for k,p in ipairs(players) do if #trails[k]>=4 then table.insert(ribbons,{userId=p.id,path=trails[k]}) end end
		-- an Antlume within 12 of a player is wrapped every 10 s; a court member is taken at 60 s
		if i%100==0 then
			for _,c in ipairs(list) do
				if c.def.id=="antlume" and not c.gone then
					for _,p in ipairs(players) do if dist(c.x,c.z,p.x,p.z)<20 then if Herd.onWrap(c,t-0.05,p.x,p.z) then stats.charges+=1 end end end
				end
			end
		end
		if t>=60 and not captured then
			for _,c in ipairs(list) do
				if c.kit and c.kit.court and c.kit.court.leader~=c and not c.gone then
					c.gone=true; c.claimed=true; captured=true
					Herd.onCaptured({c},ctx,t); stats.captures+=1
					break
				end
			end
			captured=true
		end
		for _,c in ipairs(list) do
			if c.gone then continue end
			for _,r in ipairs(ribbons) do
				if #r.path>=4 and (c.x-r.path[#r.path].x)^2+(c.z-r.path[#r.path].z)^2<=24*24 then
					if Herd.encircle(c,r.path,t,Loop.enclosedFraction) then break end
				end
			end
			local x0,z0,s0=c.x,c.z,c.state
			Herd.step(c,ctx,DT,t)
			stats.steps+=1
			for _,cut in ipairs(Herd.cuts(c,ribbons,t)) do
				stats.cuts+=1
				for k,p in ipairs(players) do if p.id==cut.userId then table.clear(trails[k]) end end
			end
			local label=c.def.id.." "..tostring(c.state).." @"..t
			check(finite(c.x) and finite(c.z) and finite(c.heading) and finite(c.height or 0),"finite: "..label)
			check(a.inside(c.x,c.z),"in bounds: "..label.." ("..c.x..", "..c.z..")")
			local on=c.home and c.home.on
			for _,b in ipairs(a.blockers) do
				if b.id==on then
					if (c.x-b.x)^2+(c.z-b.z)^2>(b.r-K.margin)^2+1e-6 then check(false,"walked off "..b.id..": "..label) end
				elseif (c.x-b.x)^2+(c.z-b.z)^2<b.r*b.r-1e-6 then check(false,"inside blocker "..b.id..": "..label) end
			end
			check((c.height or 0)>=0 and (c.height or 0)<=K.floatHeight+1e-6,"height: "..label)
			local code=Herd.CODES[c.state]
			check(code~=nil and code>=0 and code<=15,"state has a HerdNet code: "..label)
			equal(c.catchable,not Herd.UNCATCHABLE[c.state],"catchable matches the state: "..label)
			states[c.state]=true
			local step=dist(x0,z0,c.x,c.z)
			-- the cap of the state it was in or entered this step (a lap arrival or the
			-- blink's landing step still carries that motion)
			local function capOf(state)
				return if state=="blinking" then math.huge elseif state=="lapping" then K.lapSpeed
					elseif state=="rampage" then K.chargeSpeed else WALK
			end
			local cap=math.max(capOf(c.state),capOf(s0))
			check(step<=cap*DT+0.6,"speed cap: "..label.." moved "..step)
			if c.state=="blinking" and s0~="blinking" then stats.blinks+=1 end
			if c.state=="sliding" and s0~="sliding" then stats.slides+=1 end
			if c.state=="floating" and s0~="floating" then stats.floats+=1 end
			if c.state=="basking" and s0~="basking" then stats.breaches+=1 end
		end
	end
	return states,stats
end
local soakStart=os.clock()
local canyonStates,canyonStats=soak("canyon",7,300)
local auroraStates,auroraStats=soak("aurora",11,300)
for _,name in ipairs({"lapping","resting","set","burrowed","basking","diving","tucked","graze"}) do
	check(canyonStates[name],"Canyon soak reached "..name)
end
for _,name in ipairs({"orbit","graze","flee","puff","floating"}) do check(auroraStates[name],"Aurora soak reached "..name) end
check(canyonStats.breaches>=20,"Dune Fin kept breaching: "..canyonStats.breaches)
check(auroraStats.floats>=1,"Ribbubbles floated: "..auroraStats.floats)
print(string.format("SparkSpecies soak: canyon %d steps (%d cuts, %d slides, %d breaches); aurora %d steps (%d cuts, %d blinks, %d charges, %d floats); %.2f s",
	canyonStats.steps,canyonStats.cuts,canyonStats.slides,canyonStats.breaches,auroraStats.steps,auroraStats.cuts,auroraStats.blinks,
	auroraStats.charges,auroraStats.floats,os.clock()-soakStart))

print("SparkSpecies: "..assertions.." assertions passed")
