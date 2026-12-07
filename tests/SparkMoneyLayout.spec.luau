-- Hype release (H4): the money HUD fits every reference viewport without
-- overlapping the HUD v2 elements or the reserved touch controls.
local MoneyLayout=require("../game/StarterPlayer/StarterPlayerScripts/Spark/MoneyLayout")
local UiLayout=require("../game/ReplicatedStorage/Spark/Design/UiLayout")
local n=0
local function check(ok,message) n+=1; if not ok then error(message,2) end end
local function overlap(a,b) return a[1]<b[1]+b[3] and b[1]<a[1]+a[3] and a[2]<b[2]+b[4] and b[2]<a[2]+a[4] end
local seen=0
for name,vp in pairs(UiLayout.viewports) do
	seen+=1
	local W,H=vp.size[1],vp.size[2]
	local L=MoneyLayout.compute(W,H)
	local mine={stormTimer=L.stormTimer,cash=L.cash,side=L.side}
	for id,r in pairs(mine) do
		check(r[1]>=0 and r[2]>=0 and r[1]+r[3]<=W and r[2]+r[4]<=H,name..": "..id.." on screen")
		for other,o in pairs(vp.rects) do check(not overlap(r,o),name..": "..id.." overlaps "..other) end
		for other,o in pairs(vp.reserved or {}) do check(not overlap(r,o),name..": "..id.." overlaps reserved "..other) end
	end
	check(not overlap(L.cash,L.side) and not overlap(L.stormTimer,L.cash),name..": money parts do not overlap each other")
	-- Every button cell fits inside the side frame.
	local rows=math.ceil(MoneyLayout.BUTTONS/L.columns)
	check(rows*L.cell.h+(rows-1)*L.gap<=L.side[4] and L.columns*L.cell.w+(L.columns-1)*L.gap<=L.side[3],name..": grid fits")
	-- Touch targets: at least 30 px tall on phones, 44 on larger screens.
	check(L.cell.h>=(if L.compact then 30 else 44),name..": touch target height")
	check(L.compact==(H<MoneyLayout.COMPACT_BELOW),name..": compact only on short screens")
end
check(seen==3,"three reference viewports")
-- Junk input falls back to desktop.
check(MoneyLayout.compute(nil,0/0).compact==false,"junk viewport -> desktop layout")
print(string.format("PASS SparkMoneyLayout: %d assertions",n))
