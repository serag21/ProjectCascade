-- Hype release (H1-H3): Traits rolls/encoding/income and the Tycoon pen economy.
local Traits=require("../game/ReplicatedStorage/Spark/Traits")
local Tycoon=require("../game/ReplicatedStorage/Spark/Tycoon")
local assertions=0
local function check(c,m) assertions+=1; assert(c,m) end
local function equal(a,b,m) check(a==b,(m or "Mismatch")..": "..tostring(a).." ~= "..tostring(b)) end
local function near(a,b,m) check(math.abs(a-b)<1e-6*math.max(1,math.abs(b)),(m or "near")..": "..tostring(a).." ~= "..tostring(b)) end

-- Odds tables sum to 100 % in every mode and storms only boost Rare+.
for _,list in ipairs({Traits.RARITIES,Traits.SIZES,Traits.MUTATIONS}) do
	for _,mode in ipairs({"none","storm","mega"}) do
		local total=0
		for _,o in ipairs(Traits.odds(list,if mode=="none" then nil else mode)) do total+=o.percent end
		near(total,100,"odds sum "..mode)
	end
end
local base,storm=Traits.odds(Traits.RARITIES),Traits.odds(Traits.RARITIES,"storm")
check(storm[1].percent<base[1].percent,"storm lowers Common share")
check(storm[7].percent>base[7].percent*2,"storm raises Secret share")
near(base[1].percent,60,"common 60 %")

-- Roll distribution (seeded LCG) roughly matches the table.
local seed=12345
local function rnd() seed=(seed*1103515245+12345)%2147483648; return seed/2147483648 end
local counts={0,0,0,0,0,0,0}
for _=1,20000 do local t=Traits.roll(rnd); counts[t.r]+=1 end
check(math.abs(counts[1]/20000-0.6)<0.02,"common ~60 % ("..counts[1]..")")
check(counts[5]>100 and counts[5]<400,"legendary ~1.2 % ("..counts[5]..")")
local megaRare=0
for _=1,20000 do if Traits.roll(rnd,"mega").r>=3 then megaRare+=1 end end
check(megaRare>20000*0.4,"mega storm: Rare+ is common ("..megaRare..")")

-- Byte and string round trips; hostile input sanitized.
for r=1,7 do for s=1,5 do for m=1,3 do
	local t=Traits.fromByte(Traits.toByte({r=r,s=s,m=m}))
	check(t.r==r and t.s==s and t.m==m,"byte round trip")
	local d=Traits.decode(Traits.encode("pip",{r=r,s=s,m=m},r==7))
	check(d.species=="pip" and d.r==r and d.s==s and d.m==m and d.golden==(r==7),"string round trip")
end end end
equal(Traits.decode("pip").r,1); check(Traits.decode("*pip").golden,"legacy golden")
check(Traits.decode("pip.999")~=nil and Traits.decode("pip.999").r==1,"out-of-range digits clamp to plain")
check(Traits.decode("../x")==nil and Traits.decode(5)==nil and Traits.decode(string.rep("a",60))==nil,"junk refused")
local c=Traits.clean({r=0/0,s=-1,m=99}); check(c.r==1 and c.s==2 and c.m==1,"clean NaN/negatives")

-- Income: species value x zone x rarity x size x mutation (x golden).
near(Traits.income(3,{r=1,s=2,m=1},1),3)
near(Traits.income(3,{r=5,s=4,m=3},1),3*40*3*8)
near(Traits.income(4,{r=1,s=2,m=1,golden=true},2),4*25*5)
equal(Traits.money(950),"$950"); equal(Traits.money(12345),"$12.3K"); equal(Traits.money(4.2e9),"$4.2B")
equal(Traits.money(1000),"$1K"); equal(Traits.money(250e6),"$250M"); equal(Traits.money(0/0),"$0")
local rar,extra=Traits.label({r=6,s=5,m=3,golden=true}); equal(rar,"MYTHIC"); equal(extra,"Golden Rainbow Colossal")

-- Tycoon: deposit fills, then replaces weakest or sells; never exceeds slots.
local catalog={pip={value=3,zone=1},bunvolt={value=4,zone=1},cubloom={value=5,zone=1}}
local t=Tycoon.new()
local entries={}
for i=1,10 do entries[i]="pip.121" end
local out=Tycoon.deposit(t,catalog,entries)
equal(out.placed,10); equal(#t.pen,10); equal(t.cash,0)
out=Tycoon.deposit(t,catalog,{"cubloom.421","pip.121","nope.111","pip.111"})
equal(#t.pen,10,"pen never grows past slots"); equal(out.replaced,1); equal(out.sold,2,"weaker or equal are sold")
near(out.soldCash,(3+3+1.8)*Tycoon.SELL_SECONDS,"sold cash: the replaced pip, the equal pip and the tiny pip")
near(Tycoon.penRate(t,catalog),9*3+5*15,"pen rate")
equal(Tycoon.sorted(t,catalog)[1],"cubloom.421","best first")

-- Sanitize: hostile saves.
local s=Tycoon.sanitize({cash=-5,earned=0/0,slots=999,zone=9,rebirths=-1,pen={"pip.121",5,"x.y","bunvolt.732g"},
	gift={day="x"},codes={LASSO=true,[5]=true,BAD="yes"},receipts={"a",7,"b"},evil={1}})
equal(s.cash,0); equal(s.slots,Tycoon.SLOT_MAX+6); equal(s.zone,3); equal(s.rebirths,0); equal(#s.pen,2)
check(s.codes.LASSO and not s.codes.BAD,"codes whitelist"); equal(#s.receipts,2); check(s.evil==nil,"unknown keys dropped")
check(Tycoon.sanitize(nil).slots==Tycoon.SLOT_BASE,"nil -> new")

-- Multipliers.
t.rebirths=2
near(Tycoon.multiplier(t,{}),2); near(Tycoon.multiplier(t,{double=true,vip=true,friends=5,mega=true}),2*2*1.25*1.3*3)

-- Offline income: capped at 2 h, nothing for bad clocks.
local amount,secs=Tycoon.offline(1000,1000+10000,2); equal(secs,7200); equal(amount,14400)
equal((Tycoon.offline(0,5000,2)),0); equal((Tycoon.offline(5000,4000,2)),0)

-- Sinks: slots, zones in order, rebirth keeps the pen.
local u=Tycoon.new()
check(not Tycoon.buySlots(u),"no cash, no slots")
Tycoon.addCash(u,Tycoon.slotCost(u.slots)); check(Tycoon.buySlots(u),"buy slots"); equal(u.slots,12); equal(u.cash,0)
check(Tycoon.slotCost(10)<Tycoon.slotCost(20) and Tycoon.slotCost(Tycoon.SLOT_MAX)==nil,"slot costs grow, then stop")
Tycoon.addCash(u,1e10)
check(not Tycoon.unlockZone(u,3),"zones in order"); check(Tycoon.unlockZone(u,2)); equal(u.zone,2)
u.pen={"pip.121"}
local cash=u.cash
check(Tycoon.rebirth(u),"rebirth"); equal(u.cash,0); equal(u.zone,1); equal(u.rebirths,1); equal(#u.pen,1,"pen kept")
check(cash>=Tycoon.rebirthCost(0),"had enough")
check(not Tycoon.rebirth(u),"second rebirth costs more")

-- Daily gift: once per day, calendar never resets on a missed day.
local g=Tycoon.new()
local ok,_,added=Tycoon.claimGift(g,100,0); check(ok,"gift day 100"); equal(added,200)
check(not Tycoon.claimGift(g,100,0),"once a day")
ok,_,added=Tycoon.claimGift(g,105,10); check(ok,"after a gap"); equal(added,math.floor(10*1.5*60),"day 2 of the calendar after a gap")
equal(g.gift.count,2)

-- Codes: case/space-insensitive, once, expiry.
local codes={LASSO={min=500,minutes=5},OLD={min=1,expires=10}}
local r=Tycoon.new()
check(Tycoon.redeem(r," lasso ",codes,1,0),"code works"); equal(r.cash,500)
check(not Tycoon.redeem(r,"LASSO",codes,1,0),"once"); check(not Tycoon.redeem(r,"OLD",codes,1,100),"expired")
check(not Tycoon.redeem(r,"NOPE",codes,1,0),"unknown"); check(not Tycoon.redeem(r,{},codes,1,0),"type checked")

-- Receipts: idempotent, bounded.
local rc=Tycoon.new()
check(Tycoon.recordReceipt(rc,"p1")); check(not Tycoon.recordReceipt(rc,"p1"),"duplicate receipt refused")
for i=1,150 do Tycoon.recordReceipt(rc,"x"..i) end
equal(#rc.receipts,Tycoon.MAX_RECEIPTS); check(Tycoon.hasReceipt(rc,"x150") and not Tycoon.hasReceipt(rc,"p1"),"oldest evicted")
equal(Tycoon.addCash(rc,0/0),0)
print("SparkTycoon: "..assertions.." assertions passed")
