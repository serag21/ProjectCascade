-- Hype release (H2): store catalog, pass effects, product rewards and the
-- receipt decision. Pure; MarketplaceService itself is exercised in ScenarioQ.
local Ids=require("../game/ReplicatedStorage/Spark/MonetizationIds")
local Shop=require("../game/ReplicatedStorage/Spark/Shop")
local Tycoon=require("../game/ReplicatedStorage/Spark/Tycoon")
local n=0
local function check(ok,message) n+=1; if not ok then error(message,2) end end

-- Shipped state: nothing is for sale until the owner sets real IDs.
for key,id in pairs(Ids.passes) do check(id==0,"pass "..key.." ships disabled") end
for key,id in pairs(Ids.products) do check(id==0,"product "..key.." ships disabled") end
check(not Shop.anyEnabled(),"shop hidden with no IDs")
check(Shop.passId("double")==nil and Shop.productId("cash_s")==nil,"disabled ids are nil")
check(Shop.productKey(0)==nil and Shop.passKey(0)==nil,"id 0 never maps")
check(Shop.decide({PurchaseId="p1",PlayerId=5,ProductId=0},function() return false end)=="unknown","disabled product refused")

-- Catalog: every pass/product has a name, price and description; no random items.
local keys={}
for _,item in ipairs(Shop.PASSES) do
	check(type(item.name)=="string" and item.price>0 and #item.lines>0,"pass "..item.key.." described")
	check(Ids.passes[item.key]~=nil,"pass "..item.key.." has an id slot"); keys[item.key]=true
end
for _,item in ipairs(Shop.PRODUCTS) do
	check(type(item.name)=="string" and item.price>0,"product "..item.key.." described")
	check(Ids.products[item.key]~=nil,"product "..item.key.." has an id slot"); keys[item.key]=true
end
for key in pairs(Ids.passes) do check(keys[key],"id slot "..key.." is in the catalog") end
for key in pairs(Ids.products) do check(keys[key],"id slot "..key.." is in the catalog") end

-- Enable for the rest of the spec (same module table Shop reads).
Ids.passes.double=111; Ids.passes.vip=222; Ids.passes.mega=333; Ids.passes.swift=444
Ids.products.cash_s=901; Ids.products.cash_m=902; Ids.products.cash_l=903; Ids.products.skip_zone=904
check(Shop.anyEnabled(),"shop shows once an ID is set")
check(Shop.passKey(222)=="vip" and Shop.productKey(903)=="cash_l","reverse lookups")
check(Shop.passKey(999)==nil and Shop.productKey(1.5)==nil and Shop.productKey("901")==nil and Shop.productKey(0/0)==nil,"junk ids rejected")

-- Effects.
local none=Shop.effects(nil)
check(none.slots==0 and none.capacity==0 and none.snap==0 and none.walk==0 and none.recharge==0,"no passes, no effects")
local all=Shop.effects({vip=true,mega=true,swift=true,double=true})
check(all.slots==6 and all.capacity==2 and all.snap==1 and all.walk==4 and math.abs(all.recharge-0.4)<1e-9,"all effects")
check(Shop.effects({vip="yes",mega=1}).slots==0 and Shop.effects({vip="yes",mega=1}).capacity==0,"only boolean true counts")

-- Cash products: minutes of base income with a floor.
check(Shop.cashFor("cash_s",0)==5000,"pouch floor for a new player")
check(Shop.cashFor("cash_s",100)==60000,"pouch = 10 min of income")
check(Shop.cashFor("cash_m",100)==210000 and Shop.cashFor("cash_l",100)==600000,"sack 35 min, vault 100 min")
check(Shop.cashFor("cash_l",0/0)==60000 and Shop.cashFor("cash_l",-5)==60000 and Shop.cashFor("cash_l",math.huge)==60000,"bad rate -> floor")
check(Shop.cashFor("skip_zone",100)==0 and Shop.cashFor("nope",100)==0,"non-cash keys give 0")
-- Bigger packs are never worse value per Robux.
local function perRobux(key,rate) return Shop.cashFor(key,rate)/Shop.item(key).price end
for _,rate in ipairs({0,50,1000,1e6}) do
	check(perRobux("cash_m",rate)>=perRobux("cash_s",rate)*0.99 and perRobux("cash_l",rate)>=perRobux("cash_m",rate)*0.99,"value per Robux rises at rate "..rate)
end

-- Receipt decisions.
local seen={}
local function has(id) return seen[id]==true end
check(Shop.decide(nil,has)=="malformed" and Shop.decide({},has)=="malformed","nil/empty malformed")
check(Shop.decide({PurchaseId="",PlayerId=1,ProductId=901},has)=="malformed","empty purchase id")
check(Shop.decide({PurchaseId=string.rep("x",200),PlayerId=1,ProductId=901},has)=="malformed","huge purchase id")
check(Shop.decide({PurchaseId="a",PlayerId=-1,ProductId=901},has)=="malformed","bad player id")
local d,key=Shop.decide({PurchaseId="a",PlayerId=7,ProductId=901},has)
check(d=="grant" and key=="cash_s","grant")
seen.a=true
check(Shop.decide({PurchaseId="a",PlayerId=7,ProductId=901},has)=="duplicate","duplicate never re-grants")
check(Shop.decide({PurchaseId="b",PlayerId=7,ProductId=12345},has)=="unknown","unknown product")
check(Shop.decide({PurchaseId="c",PlayerId=7,ProductId=901,Status="Open"},has)=="grant","status Open grants")
check(Shop.decide({PurchaseId="c",PlayerId=7,ProductId=901,Status="Enum.ReceiptStatus.Open"},has)=="grant","enum-like Open grants")
-- ProcessReceipt receipts carry no documented status: an unrecognised field never
-- acknowledges a purchase without granting it.
check(Shop.decide({PurchaseId="d",PlayerId=7,ProductId=901,Status="Closed"},has)=="grant","undocumented status field is ignored")

-- Apply.
local t=Tycoon.new()
local msg,cash=Shop.apply(t,"cash_m",100,Tycoon.addCash,Tycoon.grantZone)
check(msg and cash==210000 and t.cash==210000,"cash product credited")
msg=Shop.apply(t,"skip_zone",100,Tycoon.addCash,Tycoon.grantZone)
check(msg=="Next zone unlocked!" and t.zone==2 and t.cash==210000,"skip zone unlocks without spending")
Shop.apply(t,"skip_zone",100,Tycoon.addCash,Tycoon.grantZone)
check(t.zone==3,"skip to zone 3")
local before=t.cash
msg,cash=Shop.apply(t,"skip_zone",100,Tycoon.addCash,Tycoon.grantZone)
check(t.zone==3 and cash==600000 and t.cash==before+600000,"all zones open: fallback cash, never nothing")
check(Shop.apply(t,"bogus",100,Tycoon.addCash,Tycoon.grantZone)==nil,"unknown key applies nothing")
-- Receipt bookkeeping round trip.
check(Tycoon.recordReceipt(t,"r1") and not Tycoon.recordReceipt(t,"r1") and Tycoon.hasReceipt(t,"r1"),"receipt recorded once")
local saved=Tycoon.sanitize(t)
check(Tycoon.hasReceipt(saved,"r1") and saved.zone==3,"receipts survive sanitize")
print(string.format("PASS SparkShop: %d assertions",n))
