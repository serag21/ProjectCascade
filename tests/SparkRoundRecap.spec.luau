-- Build 2 (B2-11, B2-12): loop-keyed upgrades and the results recap / next goal.
local RoundRecap=require("../game/ReplicatedStorage/Spark/RoundRecap")
local Config=require("../game/ReplicatedStorage/Spark/Config")
local Tuning=require("../game/ReplicatedStorage/Spark/Design/Tuning")
local Slice=require("../game/ReplicatedStorage/Spark/Design/Slice")
local assertions=0
local function check(c,m) assertions+=1; assert(c,m) end
local function equal(a,b,m) check(a==b,(m or "Mismatch")..": "..tostring(a).." ~= "..tostring(b)) end

-- Upgrades are in the Build 2 slice and keyed to the loop.
check(Slice.on("upgrades"),"upgrades are on in Build 2")
check(not Slice.on("heat_and_perks"),"perks and Heat stay off")
local U=Config.Upgrades
for _,key in ipairs({"boots","magnet","basket"}) do equal(#U[key].costs,3,"three levels "..key) end
local maxRecharge=Tuning.dash.rechargeSeconds-3*U.boots.rechargePerLevel
check(math.abs(maxRecharge-1.5)<1e-6,"Dash Boots 3 -> 1.5 s recharge ("..maxRecharge..")")
local maxSnap=Tuning.ribbon.snapRadius+3*U.magnet.snapPerLevel
equal(maxSnap,7,"Herd Halo 3 -> snap 7")
-- The server's perimeter check allows snapRadius + 6: the largest Herd Halo snap must fit.
check(maxSnap-Tuning.ribbon.snapRadius<6,"Herd Halo stays within the server perimeter slack")
equal(Tuning.parade.capacity+3*U.basket.carryPerLevel,21,"Parade Pack 3 -> carry 21")

local species={{id="pip",name="Pip"},{id="bunvolt",name="Bunvolt"},{id="cubloom",name="Cubloom"},{id="flutter",name="Flutterwink"}}
local medals=Tuning.scoring.medalsProvisional
local function ctx(profile,score,best) return {upgrades=U,medals=medals,species=species,profile=profile,score=score,best=best} end

-- 1. affordable upgrade first (cheapest affordable wins).
local g=RoundRecap.nextGoal(ctx({coins=45,upgrades={},album={pip=3}},100,0))
equal(g.kind,"upgrade"); equal(g.key,"boots","cheapest affordable (boots 40 vs basket 40 tie -> list order)")
check(string.find(g.text,"Dash Boots",1,true)~=nil,"names the upgrade")
g=RoundRecap.nextGoal(ctx({coins=55,upgrades={boots=1},album={pip=3}},100,0))
equal(g.key,"basket","boots level 2 costs 160; basket 40 is affordable")
g=RoundRecap.nextGoal(ctx({coins=10000,upgrades={boots=3,magnet=3,basket=3},album={}},100,0))
check(g.kind~="upgrade","fully upgraded never offers an upgrade")
-- 2. then an undiscovered slice species, in slice order.
equal(g.kind,"discover"); equal(g.species,"pip")
g=RoundRecap.nextGoal(ctx({coins=0,upgrades={},album={pip=1,bunvolt=2}},100,0))
equal(g.species,"cubloom","first missing species")
-- 3. then the next medal with the gap.
local full={pip=1,bunvolt=1,cubloom=1,flutter=1}
g=RoundRecap.nextGoal(ctx({coins=0,upgrades={},album=full},500,0))
equal(g.kind,"medal"); equal(g.medal,"Silver")
check(string.find(g.text,"+"..(medals.Silver-500),1,true)~=nil,"shows the gap")
-- 4. past Radiant: beat your best.
g=RoundRecap.nextGoal(ctx({coins=0,upgrades={},album=full},medals.Radiant+10,medals.Radiant+50))
equal(g.kind,"best"); check(string.find(g.text,tostring(medals.Radiant+50),1,true)~=nil,"quotes the best")

-- Recap fields.
local r=RoundRecap.build(ctx({coins=0,upgrades={},album={pip=2,flutter=1}},300,250),
	{xp=120,rankBefore=1,rankAfter=2},{rank=2,fraction=0.25},{personalBest=true,newSpecies=1,glow=64})
equal(r.xp,120); equal(r.rank,2); check(r.rankUp,"rank up"); check(r.personalBest,"PB")
equal(r.speciesFound,2); equal(r.speciesTotal,4); equal(r.newSpecies,1); equal(r.glow,64); equal(r.previousBest,250)
check(r.goal and r.goal.kind=="discover","goal attached")
r=RoundRecap.build(ctx({coins=0,upgrades={},album={}},0,0),nil,{rank=1,fraction=0},nil)
equal(r.xp,0); check(not r.rankUp,"no result, no rank up"); check(not r.personalBest,"no PB")
print("SparkRoundRecap: "..assertions.." assertions passed")
