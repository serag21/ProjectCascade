-- Phase C (creature desirability): rarity tiers, Buddy Powers, Sparkdex, milestones.
local Collection=require("../game/ReplicatedStorage/Spark/Collection")
local Traits=require("../game/ReplicatedStorage/Spark/Traits")
local Creatures=require("../game/ReplicatedStorage/Spark/Design/Creatures")
local n=0
local function check(ok,message) n+=1; if not ok then error(message,2) end end
local function near(a,b) return math.abs(a-b)<1e-9 end

local ids={}
for _,def in ipairs(Creatures.species) do table.insert(ids,def.id) end

-- Tiers: one per rarity, effects escalate, and the worst case fits the budget.
check(#Collection.TIERS==#Traits.RARITIES,"a tier per rarity")
local function fxParts(t) return (t.aura and 1 or 0)+(t.halo or 0)+(t.wings and 2 or 0)+(t.orbs or 0)+(t.beacon and 1 or 0) end
for i=2,#Collection.TIERS do
	check(fxParts(Collection.TIERS[i])>=fxParts(Collection.TIERS[i-1]),"effects never shrink with rarity "..i)
	check(Collection.TIERS[i].sparkles>=Collection.TIERS[i-1].sparkles or i==7,"sparkles escalate "..i)
	check(fxParts(Collection.TIERS[i])<=Collection.FX_PART_BUDGET,"fx part budget "..i)
end
check(Collection.TIERS[1].pose==nil and Collection.TIERS[4].pose==nil,"only Legendary+ show off")
check(Collection.TIERS[5].pose and Collection.TIERS[5].beacon and Collection.TIERS[5].halo,"Legendary looks extraordinary")
check(Collection.TIERS[6].orbs and Collection.TIERS[6].hover,"Mythic hovers with orbiting motes")
check(Collection.TIERS[7].void,"Secret has its own void look")
check(Collection.tier(99).id=="common" and Collection.tier(5).id=="legendary","tier lookup is sanitised")

-- Buddy Powers: every species has a distinct one.
local kinds={}
for _,id in ipairs(ids) do
	local p=Collection.POWERS[id]
	check(p~=nil,"power for "..id)
	check(not kinds[p.kind],"distinct power kind "..p.kind)
	kinds[p.kind]=true
	local v1,text=Collection.power(id,{r=1,s=2,m=1})
	local v7=Collection.power(id,{r=7,s=2,m=3})
	check(v1>0 and v7>=v1,"power grows with rarity "..id)
	check(v7<=p.max+1e-9,"power capped "..id)
	check(type(text)=="string" and #text>0,"power text "..id)
end
check(near(Collection.power("ziptail",{r=1,m=1}),0.6),"Common Zip Tail +0.6")
check(near(Collection.power("ziptail",{r=5,m=1}),1.5),"Legendary Zip Tail +1.5")
check(near(Collection.power("pip",{r=6,m=3}),math.min(1.2,0.2*3*1.25)),"Rainbow Mythic Pip capped")
check(Collection.power("dunefin",{r=4,m=1})==1 and Collection.power("dunefin",{r=5,m=1})==2,"carry steps at Legendary")
local _,pct=Collection.power("cubloom",{r=5,m=1})
check(pct=="+5% pen cash","percent text: "..pct)
check(Collection.power("nobody",{r=1})==0,"unknown species has no power")

-- One Buddy per species counts.
local sum=Collection.powers({{species="ziptail",r=1,m=1},{species="ziptail",r=7,m=1},{species="pip",r=1,m=1}})
check(near(sum.walk,0.6) and near(sum.snap,0.2),"duplicate species ignored")

-- Sparkdex.
local dex={}
check(Collection.record(dex,"pip",3)==true,"new cell")
check(Collection.record(dex,"pip",3)==false,"repeat is not new")
check(Collection.record(dex,"pip",5)==true and Collection.hasRarity(dex.pip,3) and Collection.hasRarity(dex.pip,5),"bits kept")
check(Collection.cells(dex,ids)==2,"cells")
check(Collection.countAtLeast(dex,ids,4)==1 and Collection.countAtLeast(dex,ids,6)==0,"count at least")
local clean=Collection.sanitize({pip=5,bogus=3,cubloom=-1,flutter=1e9,bunvolt=0/0},ids)
check(clean.pip==5 and clean.bogus==nil and clean.cubloom==nil and clean.flutter==127 and clean.bunvolt==nil,"sanitize")

-- Milestones.
local r0=Collection.rewards({},ids)
check(r0.income==0 and r0.buddySlots==1,"nothing done at start")
local full={}
for _,id in ipairs(ids) do full[id]=127 end
local rAll=Collection.rewards(full,ids)
local total=0
for _,m in ipairs(Collection.MILESTONES) do total+=m.income end
check(near(rAll.income,total) and rAll.buddySlots==3 and #rAll.titles>=4,"every milestone at full dex")
local some={}
for i=1,12 do some[ids[i]]=4 end -- all at Rare
local rRare=Collection.rewards(some,ids)
check(rRare.done.rare_set and rRare.done.all_species and not rRare.done.epic_set and rRare.buddySlots==2,"rare set -> second slot")
check(#Collection.newlyDone(r0,rRare)==3,"newly done list")

-- Buddies: validated against the pen, one per species, slot-limited.
local pen={"pip.321","pip.521","ziptail.121","cubloom.721g"}
check(#Collection.validBuddies({"pip.321","pip.521","ziptail.121"},pen,3)==2,"one per species")
check(#Collection.validBuddies({"gone.111","ziptail.121"},pen,1)==1,"missing entries dropped")
local ok,msg,list=Collection.toggleBuddy({},pen,1,"ziptail.121")
check(ok and #list==1 and string.find(msg,"Turbo Paws",1,true),"add buddy: "..msg)
ok,msg,list=Collection.toggleBuddy(list,pen,1,"pip.521")
check(not ok and string.find(msg,"full",1,true),"slots enforced")
ok,msg,list=Collection.toggleBuddy({"pip.321"},pen,1,"pip.521")
check(ok and list[1]=="pip.521","same species swaps")
ok,msg,list=Collection.toggleBuddy(list,pen,1,"pip.521")
check(ok and #list==0,"toggle off")
ok=Collection.toggleBuddy({},pen,1,"antlume.711")
check(not ok,"must be in the pen")

-- Pose schedule.
check(Collection.poseOffset(4,0.3)==nil and Collection.poseOffset(5,0.5)==7,"pose offsets")

print("PASS SparkCollection: "..n.." assertions")
