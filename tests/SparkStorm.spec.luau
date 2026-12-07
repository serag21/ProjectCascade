-- Hype release (H3): Spark Storm / Mega Storm schedule (pure, clock-deterministic).
local Storm=require("../game/ReplicatedStorage/Spark/Storm")
local n=0
local function check(ok,message) n+=1; if not ok then error(message,2) end end
-- 2026-12-05 was a Saturday. 2026-12-05T00:00:00Z = 1796428800.
local SAT=1796428800
check(Storm.weekday(SAT)==6,"2026-12-05 is a Saturday")
check(Storm.weekday(0)==4,"epoch was a Thursday")
local megaAt=SAT+18*3600
check(Storm.at(megaAt)=="mega","mega starts Saturday 18:00 UTC")
local mode,ends=Storm.at(megaAt+899)
check(mode=="mega" and ends==megaAt+900,"mega lasts 15 min")
check(Storm.at(megaAt+900)~="mega","mega over after 15 min")
check(Storm.at(megaAt-1)~="mega","not before")
check(Storm.at(megaAt+7*86400+10)=="mega","weekly")
check(Storm.at(megaAt+86400+10)~="mega","not on Sunday")
-- Regular storms: the first 60 s of every 15 minutes, outside the mega window.
local base=SAT+3*3600 -- 03:00, a multiple of 900
check(base%900==0,"aligned")
local m,e=Storm.at(base)
check(m=="storm" and e==base+60,"storm at the quarter hour")
check(Storm.at(base+59)=="storm" and Storm.at(base+60)==nil and Storm.at(base+899)==nil,"60 s long")
check(Storm.at(base+900)=="storm","every 15 min")
-- Over a normal day: 96 storms, 60 s each.
local stormy,day=0,SAT-86400 -- Friday
for t=day,day+86399,10 do if Storm.at(t)=="storm" then stormy+=10 end end
check(stormy==96*60,"96 one-minute storms per day ("..stormy..")")
-- Next start.
local s,nm=Storm.nextStart(base+5)
check(s==base+900 and nm=="storm","next regular")
s,nm=Storm.nextStart(megaAt-100)
check(s==megaAt and nm=="mega","next is the mega")
s,nm=Storm.nextStart(megaAt+10)
check(s==megaAt+900 and nm=="storm","after mega start: the storm right after the window")
-- No regular storm inside the mega window.
for t=megaAt,megaAt+899,15 do check(Storm.at(t)=="mega","mega wins at "..(t-megaAt)) end
-- Summary.
local sum=Storm.summary(base+900-20)
check(sum.mode==nil and sum.nextIn==20 and sum.warning==true and sum.nextMode=="storm","30 s warning")
sum=Storm.summary(base+10)
check(sum.mode=="storm" and sum.endsIn==50,"ends in")
-- Junk.
check(Storm.at(0/0)==nil and Storm.at(-5)==nil and Storm.nextStart(math.huge)==nil and next(Storm.summary("x"))==nil,"junk time")
print(string.format("PASS SparkStorm: %d assertions",n))
