-- WP-03: dash state machine (charges, recharge, 0.12 s buffer, speed curve,
-- steering), camera maths and ribbon claim bookkeeping, on a fake clock.
-- These are the pure halves of client modules (no Roblox globals needed).
local V3={}
function V3.new(x,y,z) return {X=x,Y=y,Z=z} end
local Movement=require("../game/StarterPlayer/StarterPlayerScripts/Spark/Movement")
local SparkCamera=require("../game/StarterPlayer/StarterPlayerScripts/Spark/SparkCamera")
local Ribbon=require("../game/StarterPlayer/StarterPlayerScripts/Spark/Ribbon")
local Loop=require("../game/ReplicatedStorage/Spark/Loop")
local Tuning=require("../game/ReplicatedStorage/Spark/Design/Tuning")
local assertions=0
local function check(c,m) assertions+=1; assert(c,m) end
local function equal(a,b,m) check(a==b,(m or "Mismatch")..": "..tostring(a).." ~= "..tostring(b)) end
local function near(a,b,tol,m) check(a~=nil and math.abs(a-b)<=tol,(m or "Mismatch")..": "..tostring(a).." vs "..tostring(b)) end
local north=V3.new(0,0,-1)

-- Charges and recharge (2 charges, 2.4 s each, one at a time).
do
	local d=Movement.newDash(Tuning.dash,Tuning.movement.walkSpeed)
	equal(d.charges,2); equal(d.maxCharges,Tuning.dash.charges)
	equal(Movement.press(d,0,north),"start","first dash starts on the input frame")
	near(Movement.speedAt(d,0),Tuning.dash.speedCurve[1][2],1e-9,"motion at t=0 (same frame)")
	equal(d.charges,1)
	equal(Movement.press(d,0.1,north),"buffered","a press during the motion phase is buffered")
	equal(Movement.update(d,0.2),nil,"buffer expired after 0.12 s while still dashing")
	equal(Movement.press(d,0.3,north),"start","second charge after the first dash")
	equal(d.charges,0)
	equal(Movement.press(d,0.7,north),"empty","no charge, recharge far away -> empty")
	equal(Movement.update(d,2.39),nil)
	Movement.refill(d,2.4)
	equal(d.charges,1,"one charge back 2.4 s after the first use")
	Movement.refill(d,4.79); equal(d.charges,1)
	Movement.refill(d,4.8); equal(d.charges,2,"second charge 2.4 s later (one at a time)")
	near(Movement.nextChargeIn(d,4.8),0,1e-9)
end

-- Buffer: a press up to 0.12 s before the charge returns fires when it does.
do
	local d=Movement.newDash(Tuning.dash,24)
	Movement.press(d,0,north); Movement.press(d,0.5,north)
	equal(d.charges,0)
	equal(Movement.press(d,2.3,north),"buffered","0.10 s early is inside the buffer")
	equal(Movement.update(d,2.35),nil)
	equal(Movement.update(d,2.4),"start","buffered press fires at the recharge")
	local d2=Movement.newDash(Tuning.dash,24)
	Movement.press(d2,0,north); Movement.press(d2,0.5,north)
	equal(Movement.press(d2,2.2,north),"empty","0.20 s early is outside the buffer")
	equal(Movement.update(d2,2.4),nil,"an expired buffer never fires")
	equal(d2.dashes,2)
end

-- Speed curve sampling, exit blend to walk, and the distance it covers.
do
	local d=Movement.newDash(Tuning.dash,24)
	Movement.press(d,10,north)
	local curve=Tuning.dash.speedCurve
	for _,k in ipairs(curve) do near(Movement.speedAt(d,10+k[1]),k[2],1e-9,"curve key "..k[1]) end
	near(Movement.speedAt(d,10.02),(curve[1][2]+curve[2][2])/2,1e-9,"linear between keys")
	near(Movement.speedAt(d,10+Tuning.dash.duration+0.05),(curve[#curve][2]+24)/2,1e-9,"blend halfway to walk")
	equal(Movement.speedAt(d,10+Tuning.dash.duration+0.11),nil,"dash over after the blend")
	local distance=0
	for i=0,399 do distance+=(Movement.speedAt(d,10+i/1000) or 0)/1000 end
	check(distance>12 and distance<17,"dash covers ~15 studs ("..distance..")")
	local reference=Movement.curveDistance(curve)
	local scaled=Movement.newDash(Tuning.dash,24,{distance=18})
	Movement.press(scaled,0,north)
	near(Movement.speedAt(scaled,0.04),curve[2][2]*18/reference,1e-9,"F9 dash distance scales the curve")
end

-- Steering: 40 % of live input bends the direction.
do
	local d=Movement.newDash(Tuning.dash,24)
	Movement.press(d,0,north)
	local east=V3.new(1,0,0)
	local dir=Movement.steerDirection(d,east)
	local s=Tuning.dash.steerFraction
	local m=math.sqrt(s*s+(1-s)^2)
	near(dir.X,s/m,1e-9,"steer x"); near(dir.Z,-(1-s)/m,1e-9,"steer z")
	equal(Movement.steerDirection(d,nil),north,"no input keeps the direction")
end

-- Camera maths: preset stepping, offsets, smoothing.
do
	equal(SparkCamera.step(2,-1,3),1); equal(SparkCamera.step(1,-1,3),1); equal(SparkCamera.step(3,1,3),3)
	local presets=Tuning.camera.pitchPresets
	equal(presets[2],Tuning.camera.pitchDegrees,"default is the middle preset")
	local x,y,z=SparkCamera.offset(0,math.rad(46),38)
	near(x,0,1e-9); near(y,38*math.sin(math.rad(46)),1e-9); near(z,38*math.cos(math.rad(46)),1e-9,"camera sits behind (+z) at yaw 0")
	near(SparkCamera.alpha(0.12,0.12),1-math.exp(-1),1e-12)
	equal(SparkCamera.alpha(1,0),1)
end

-- Camera v2 (2026-12-18 owner test: "so zoomed out", "can only move it left and
-- right"): free tilt from looking up to top-down, zoom, floor, saved view.
do
	local minP,maxP,minD,maxD=SparkCamera.limits(Tuning)
	check(minP<0,"the player can tilt below level (look up)"); check(maxP>=math.rad(75),"and to nearly top-down")
	check(minD<=12 and maxD>=55,"zoom reaches close and far")
	check(Tuning.camera.distance<38,"the default is closer than the 38 the owner found too far")
	check(Tuning.camera.distance>=minD and Tuning.camera.distance<=maxD,"default distance inside the zoom range")
	local d=math.rad(Tuning.camera.pitchDegrees); check(d>=minP and d<=maxP,"default pitch inside the tilt range")
	for _,p in ipairs(Tuning.camera.pitchPresets) do local r=math.rad(p); check(r>=minP and r<=maxP,"quick angle "..p.." inside the range") end
	equal(Tuning.camera.zoomPresets[2],Tuning.camera.distance,"middle zoom preset is the default")
	-- Tilt: mouse up (negative delta) lowers the camera; clamped both ways; junk ignored.
	near(SparkCamera.tilt(0.5,-0.2,minP,maxP),0.3,1e-12)
	equal(SparkCamera.tilt(0.5,-10,minP,maxP),minP,"clamped at the lowest tilt")
	equal(SparkCamera.tilt(0.5,10,minP,maxP),maxP,"clamped at top-down")
	equal(SparkCamera.tilt(0.5,0/0,minP,maxP),0.5,"NaN delta ignored")
	-- Zoom: wheel notches multiply by 0.85; clamped; pinch divides by the scale.
	near(SparkCamera.zoom(26,1,minD,maxD),26*0.85,1e-9,"one notch in")
	near(SparkCamera.zoom(26,-2,minD,maxD),26/0.85^2,1e-9,"two notches out")
	equal(SparkCamera.zoom(26,50,minD,maxD),minD); equal(SparkCamera.zoom(26,-50,minD,maxD),maxD)
	equal(SparkCamera.zoom(26,math.huge,minD,maxD),26,"infinite notches ignored")
	near(SparkCamera.pinch(30,2,minD,maxD),15,1e-9,"fingers apart zooms in")
	equal(SparkCamera.pinch(30,0,minD,maxD),30,"zero scale ignored"); equal(SparkCamera.pinch(30,0.01,minD,maxD),maxD)
	-- R3 cycles the zoom presets from the nearest one.
	local zp=Tuning.camera.zoomPresets
	equal(SparkCamera.cycle(zp,zp[1]),zp[2]); equal(SparkCamera.cycle(zp,zp[#zp]),zp[1],"wraps")
	equal(SparkCamera.cycle(zp,zp[2]+1),zp[3],"from a hand-zoomed distance: the preset after the nearest")
	-- Floor: the camera slides along the head-to-camera line to stay above the ground.
	equal(SparkCamera.floorFraction(5,8,1),1,"above the floor: unchanged")
	near(SparkCamera.floorFraction(5,-3,1),0.5,1e-12,"halfway down to the floor")
	equal(SparkCamera.floorFraction(0,-3,1),0,"head under the floor: caller keeps the minimum distance")
	-- Saved view: fractions of the ranges, round trip, nothing until the player chose one.
	equal(SparkCamera.savedView({camSaved=false,camTilt=0.2,camZoom=0.2},Tuning),nil,"not saved: follow the default")
	equal(SparkCamera.savedView(nil,Tuning),nil); equal(SparkCamera.savedView({camSaved=true,camTilt=0/0,camZoom=0.5},Tuning),nil,"NaN refused")
	local view=SparkCamera.viewSettings(math.rad(20),40,Tuning)
	equal(view.camSaved,true)
	check(view.camTilt>=0 and view.camTilt<=1 and view.camZoom>=0 and view.camZoom<=1,"fractions in 0..1")
	equal(view.camTilt,math.floor(view.camTilt*100+0.5)/100,"rounded to 0.01")
	local p,dist=SparkCamera.savedView(view,Tuning)
	near(p,math.rad(20),math.rad(1.1),"tilt survives the round trip (0.01 of the range)")
	near(dist,40,0.51,"zoom survives the round trip")
	local outP,outD=SparkCamera.savedView({camSaved=true,camTilt=5,camZoom=-3},Tuning)
	equal(outP,maxP,"out-of-range tilt clamps"); equal(outD,minD,"out-of-range zoom clamps")
	-- The profile defaults the server stores match the tuning defaults.
	local Profile=require("../game/ReplicatedStorage/Spark/Profile")
	local defaults=Profile.new().settings
	equal(defaults.camSaved,false)
	near(SparkCamera.fromFraction(defaults.camZoom,minD,maxD),Tuning.camera.distance,0.5,"profile camZoom default = tuning distance")
	near(SparkCamera.fromFraction(defaults.camTilt,minP,maxP),math.rad(Tuning.camera.pitchDegrees),math.rad(1.1),"profile camTilt default = tuning pitch")
end

-- Camera pull-in (2026-12-14): terrain and cliff faces pull the camera in front of
-- them; fading occluders, rocks and transparent parts never do.
do
	local V={}
	V.__index=function(v,k)
		if k=="Magnitude" then return math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z) end
		if k=="Dot" then return function(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end end
		return nil
	end
	local function v3(x,y,z) return setmetatable({X=x,Y=y,Z=z},V) end
	V.__add=function(a,b) return v3(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
	V.__sub=function(a,b) return v3(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
	V.__mul=function(a,b) if type(a)=="number" then a,b=b,a end return v3(a.X*b,a.Y*b,a.Z*b) end
	V.__div=function(a,b) return v3(a.X/b,a.Y/b,a.Z/b) end
	local function inst(class,props)
		local o=props or {}
		o.attrs=o.attrs or {}
		o.IsA=function(self,name) return name==class or (name=="BasePart" and class=="Part") end
		o.GetAttribute=function(self,name) return self.attrs[name] end
		return o
	end
	local terrain=inst("Terrain")
	local cliffModel=inst("Model",{attrs={FeatureType="cliff_line"}})
	local fadeModel=inst("Model",{attrs={FeatureType="cliff_circle",Occluder=true}})
	local rockModel=inst("Model",{attrs={FeatureType="rock"}})
	local cliff=inst("Part",{Transparency=0,Parent=cliffModel})
	local collider=inst("Part",{Transparency=1,Parent=cliffModel})
	local butte=inst("Part",{Transparency=0,Parent=fadeModel})
	local rock=inst("Part",{Transparency=0,Parent=rockModel})
	check(SparkCamera.blocksView(terrain),"terrain blocks the view")
	check(SparkCamera.blocksView(cliff),"a visible cliff face blocks the view")
	check(not SparkCamera.blocksView(collider),"an invisible collider never pulls the camera in")
	check(not SparkCamera.blocksView(butte),"an Occluder feature fades instead")
	check(not SparkCamera.blocksView(rock),"rocks, trees and signs never pull the camera in")
	check(not SparkCamera.blocksView(nil),"no hit")
	-- A 38-stud line straight up the +z/+y diagonal; hits are placed along it.
	local head,cam=v3(0,2,0),v3(0,2+38*math.sin(math.rad(46)),38*math.cos(math.rad(46)))
	local unit=(cam-head)/38
	local function caster(hits)
		local calls=0
		return function(origin,direction)
			calls+=1
			for _,h in ipairs(hits) do
				local at=(h.at*unit+head-origin):Dot(unit)
				if at>=-1e-9 and at<=direction.Magnitude then return {Position=head+unit*h.at,Instance=h.inst} end
			end
			return nil
		end,function() return calls end
	end
	local blocks=SparkCamera.blocksView
	equal(SparkCamera.clearance(head,cam,caster({}),blocks,2.5),1,"nothing in the way: full distance")
	near(SparkCamera.clearance(head,cam,caster({{at=10,inst=terrain}}),blocks,2.5),9/38,1e-9,"terrain at 10 studs: camera 1 stud in front of it")
	near(SparkCamera.clearance(head,cam,caster({{at=6,inst=butte},{at=20,inst=cliff}}),blocks,2.5),19/38,1e-9,"steps through a fading occluder to the cliff behind it")
	near(SparkCamera.clearance(head,cam,caster({{at=1,inst=terrain}}),blocks,2.5),2.5/38,1e-9,"never closer than PULL_MIN")
	equal(SparkCamera.clearance(head,cam,caster({{at=8,inst=rock},{at=12,inst=collider}}),blocks,2.5),1,"rocks and colliders alone: full distance")
	equal(SparkCamera.clearance(head,head,caster({{at=0,inst=terrain}}),blocks,2.5),1,"degenerate line")
	-- The ray only meets terrain and visible, non-fading cliff and plateau parts.
	local function holder(children) return {GetChildren=function() return children end} end
	local function feature(attrs,parts)
		local m=inst("Model",{attrs=attrs})
		m.GetChildren=function() return parts end
		m.GetDescendants=function() return parts end
		return m
	end
	local face=inst("Part",{Transparency=0})
	local hidden=inst("Part",{Transparency=1})
	local top=inst("Part",{Transparency=0})
	local fadeFace=inst("Part",{Transparency=0})
	local tree=inst("Part",{Transparency=0})
	local world=holder({holder({feature({FeatureType="cliff_line"},{face,hidden}),feature({FeatureType="plateau"},{top}),
		feature({FeatureType="plateau",Occluder=true},{fadeFace}),feature({FeatureType="landmark_tree"},{tree})})})
	local list=SparkCamera.blockers(world,terrain)
	equal(#list,3,"terrain + the visible cliff face + the plateau top")
	check(list[1]==terrain and table.find(list,face)~=nil and table.find(list,top)~=nil,"the right parts")
	check(table.find(list,hidden)==nil and table.find(list,fadeFace)==nil and table.find(list,tree)==nil,"never colliders, fading features or props")
	-- Easing: in fast, out slowly; settles on the target.
	local inStep=SparkCamera.ease(1,0.3,1/60)
	local outStep=SparkCamera.ease(0.3,1,1/60)
	check(1-inStep>(outStep-0.3)*3,"pulls in much faster than it eases out")
	local v=1
	for _=1,120 do v=SparkCamera.ease(v,0.3,1/60) end
	near(v,0.3,1e-6,"settles in 2 s")
end

-- Ribbon claim bookkeeping: rate limit 3/s, slip after resultTimeout, in-order results.
do
	local T=Loop.tuning(Tuning)
	local c=Ribbon.newClaims(T,Tuning.ribbon.claimRateLimitPerSecond)
	local ids={}
	for i=1,4 do ids[i]=Ribbon.openClaim(c,10+i*0.01,{},"snap") end
	check(ids[1] and ids[2] and ids[3],"three claims in a second")
	equal(ids[4],nil,"the fourth claim inside a second is not sent")
	equal(Ribbon.resolveClaim(c,nil).id,ids[1],"oldest pending resolves first")
	local slipped=Ribbon.expireClaims(c,10.03+T.resultTimeout)
	equal(#slipped,2,"unanswered claims slip at resultTimeout")
	equal(#Ribbon.expireClaims(c,20),0,"slips are reported once")
	check(Ribbon.openClaim(c,11.5,{},"cross")~=nil,"rate window rolls")
end
print("SparkMovement: "..assertions.." assertions passed")
