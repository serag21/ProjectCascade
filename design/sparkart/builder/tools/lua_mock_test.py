import lupa, os, re, sys
from lupa import LuaRuntime
L = LuaRuntime(unpack_returned_tuples=True)
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', 'SparkArt'))
L.execute(r'''
Vector3 = {}
local V = {}
V.__index = function(t, k)
  if k == "Magnitude" then return math.sqrt(t.X*t.X+t.Y*t.Y+t.Z*t.Z) end
  if k == "Unit" then local m = math.sqrt(t.X*t.X+t.Y*t.Y+t.Z*t.Z); return Vector3.new(t.X/m,t.Y/m,t.Z/m) end
  return V[k]
end
function Vector3.new(x,y,z) return setmetatable({X=x or 0,Y=y or 0,Z=z or 0}, V) end
function V.Dot(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end
function V.Cross(a,b) return Vector3.new(a.Y*b.Z-a.Z*b.Y, a.Z*b.X-a.X*b.Z, a.X*b.Y-a.Y*b.X) end
V.__add = function(a,b) return Vector3.new(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
V.__sub = function(a,b) return Vector3.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
V.__unm = function(a) return Vector3.new(-a.X,-a.Y,-a.Z) end
V.__mul = function(a,b)
  if type(a)=="number" then return Vector3.new(a*b.X,a*b.Y,a*b.Z) end
  if type(b)=="number" then return Vector3.new(a.X*b,a.Y*b,a.Z*b) end
  return Vector3.new(a.X*b.X,a.Y*b.Y,a.Z*b.Z) end
CFrame = {}
local C = {}
C.__index = function(t,k) if k=="Position" then return Vector3.new(t.x,t.y,t.z) end; if k=="XVector" then return Vector3.new(t.r11,t.r21,t.r31) end; if k=="YVector" then return Vector3.new(t.r12,t.r22,t.r32) end; return C[k] end
local function mk(x,y,z,r) r=r or {1,0,0,0,1,0,0,0,1}; return setmetatable({x=x,y=y,z=z,r11=r[1],r12=r[2],r13=r[3],r21=r[4],r22=r[5],r23=r[6],r31=r[7],r32=r[8],r33=r[9]}, C) end
function CFrame.new(a,b,c) if a==nil then return mk(0,0,0) end; if type(a)=="table" then return mk(a.X,a.Y,a.Z) end; return mk(a,b,c) end
function CFrame.fromMatrix(p,vx,vy,vz) return mk(p.X,p.Y,p.Z,{vx.X,vy.X,vz.X, vx.Y,vy.Y,vz.Y, vx.Z,vy.Z,vz.Z}) end
local function mm(a,b) -- 3x3 mult arrays
  local r={} for i=0,2 do for j=0,2 do local s=0 for k=0,2 do s=s+a[i*3+k+1]*b[k*3+j+1] end r[i*3+j+1]=s end end return r end
function CFrame.Angles(rx,ry,rz)
  local cx,sx,cy,sy,cz,sz=math.cos(rx),math.sin(rx),math.cos(ry),math.sin(ry),math.cos(rz),math.sin(rz)
  local Rx={1,0,0,0,cx,-sx,0,sx,cx}; local Ry={cy,0,sy,0,1,0,-sy,0,cy}; local Rz={cz,-sz,0,sz,cz,0,0,0,1}
  return mk(0,0,0,mm(mm(Rx,Ry),Rz)) end
local function arr(c) return {c.r11,c.r12,c.r13,c.r21,c.r22,c.r23,c.r31,c.r32,c.r33} end
C.__mul = function(a,b)
  if getmetatable(b)==V then return Vector3.new(a.r11*b.X+a.r12*b.Y+a.r13*b.Z+a.x, a.r21*b.X+a.r22*b.Y+a.r23*b.Z+a.y, a.r31*b.X+a.r32*b.Y+a.r33*b.Z+a.z) end
  local r=mm(arr(a),arr(b)); local p=a*Vector3.new(b.x,b.y,b.z); return mk(p.X,p.Y,p.Z,r) end
function C.Inverse(a) local r={a.r11,a.r21,a.r31,a.r12,a.r22,a.r32,a.r13,a.r23,a.r33}; local p=Vector3.new(-a.x,-a.y,-a.z); local q=mk(0,0,0,r)*p; return mk(q.X,q.Y,q.Z,r) end
C.__sub = function(a,v) return mk(a.x-v.X,a.y-v.Y,a.z-v.Z,arr(a)) end
C.__add = function(a,v) return mk(a.x+v.X,a.y+v.Y,a.z+v.Z,arr(a)) end
Color3 = { fromHex=function(h) return setmetatable({hex=h},{__index={Lerp=function(self,o,t) return self end}}) end }
Enum = setmetatable({}, {__index=function(t,k) local e=setmetatable({}, {__index=function(_,n) return k.."."..n end}); rawset(t,k,e); return e end})
UDim2 = {fromOffset=function() return {} end, fromScale=function() return {} end}
UDim = {new=function() return {} end}
Vector2 = {new=function(x,y) return {X=x,Y=y} end}
function math.clamp(x,a,b) return math.max(a,math.min(b,x)) end
instances = {}
local I = {}
I.__index = I
function I:SetAttribute(k,v) self.attrs[k]=v end
function I:Destroy() end
function I:WaitForChild(n) return self[n] end
function Instance_new(cls) local t=setmetatable({ClassName=cls, attrs={}}, I); table.insert(instances,t); return t end
Instance = {new=Instance_new}
heart = {}
RunService = {Heartbeat={Connect=function(self,f) table.insert(heart,f); return {Disconnect=function() end} end}}
game = {GetService=function(self,n) return RunService end}
''')
# bindable events need Fire/Connect: patch Instance.new for BindableEvent
L.execute(r'''
local old = Instance.new
Instance.new = function(c) local t = old(c); if c=="BindableEvent" then t.Fire=function() fired=(fired or 0)+1 end end; return t end
''')
def load(path, name):
    src = open(path).read()
    src = re.sub(r'^--!.*$', '', src, flags=re.M)
    src = src.replace('local species: any =', 'local species =').replace('local meta: any =', 'local meta =')
    return src
L.execute('modules = {}')
mods = {}
def reg(tbl_name, path):
    src = load(path, tbl_name)
    L.globals()['_src_' + tbl_name] = src
loaders = {}
SPEC = ROOT + '/CreatureSpec'
for f in os.listdir(SPEC):
    if f.endswith('.luau') and f != 'init.luau': loaders['CreatureSpec.' + f[:-5]] = load(f'{SPEC}/{f}', f)
loaders['CreatureSpec'] = load(f'{SPEC}/init.luau', 'init')
for n in ('SparkBuilder', 'SparkAnimator', 'SparkShapes'): loaders[n] = load(f'{ROOT}/{n}.luau', n)
L.globals()['loaders'] = L.table_from(loaders)
L.execute(r'''
cache = {}
function req(key, selfscript)
  if cache[key] then return cache[key] end
  local env = setmetatable({}, {__index=_G})
  env.script = setmetatable({Parent={SparkShapes={__mod="SparkShapes"}}}, {__index=function(t,k) if k=="WaitForChild" then return function(self,n) return {__mod=key.."."..n} end end end})
  env.require = function(h) if type(h)=="table" and h.__mod then return req(h.__mod) end; return req(h) end
  local f, err = load(loaders[key], key, 't', env)
  if not f then error(key..": "..tostring(err)) end
  local r = f(); cache[key]=r; return r
end
''')
run = L.execute
run(r'''
Spec = req("CreatureSpec"); Builder = req("SparkBuilder"); Anim = req("SparkAnimator")
local ok, problems, counts = Builder.audit(Spec)
print("audit ok", ok, #problems)
for _,p in ipairs(problems) do print(p) end
-- build every combination, with sizes and mutations for a sample
local n, detailedMax, fallbackMax = 0, 0, 0
for _, sid in ipairs(Spec.SpeciesIds) do for _, rid in ipairs(Spec.RarityIds) do
  local m, info = Builder.build(Spec, sid, rid, {origin=CFrame.new(5,0,3)})
  assert(info.counts.base == counts[sid.."/"..rid].base, sid..rid.." base "..info.counts.base.." vs "..counts[sid.."/"..rid].base)
  assert(info.counts.effect == counts[sid.."/"..rid].effect, sid..rid.." effect")
  local _, fallback = Builder.build(Spec, sid, rid, {geometry="primitive",details=false,outline=false})
  assert(fallback.physicalParts == fallback.counts.base + fallback.counts.effect)
  assert(info.physicalParts >= fallback.physicalParts)
  detailedMax = math.max(detailedMax, info.physicalParts)
  fallbackMax = math.max(fallbackMax, fallback.physicalParts)
  n = n + 1
end end
assert(n == 84)
print("built each variant in detailed and primitive mode", n, "max physical parts", detailedMax, fallbackMax)
for _, size in ipairs({"tiny","big","huge","colossal"}) do for _, mut in ipairs({"gold","rainbow"}) do
  Builder.build(Spec, "antlume", "mythic", {size=size, mutation=mut})
end end
-- Representative merge checks for the shaped tube, plate, stripe and retained face.
local _, pip = Builder.build(Spec, "pip", "uncommon")
assert(#pip.subs.EarL > 1 and pip.parts.Scarf.Size.X > 0.15)
local _, bunvolt = Builder.build(Spec, "bunvolt", "uncommon")
assert(bunvolt.parts.Badge and #bunvolt.subs.Badge > 1)
local _, ziptail = Builder.build(Spec, "ziptail", "uncommon")
assert(ziptail.parts.Stripe and #ziptail.subs.Stripe > 0)
local _, prickle = Builder.build(Spec, "prickle", "common")
assert(prickle.locals.EyeL.Position.Z < prickle.locals.Body.Position.Z - prickle.parts.Body.Size.Z / 2)
-- animate
local m2, info2 = Builder.build(Spec, "pip", "secret", {})
local a = Anim.new(info2); a:Start()
local function tick(k) for i=1,k do for _,f in ipairs(heart) do f(1/30) end end end
tick(60); a:Play("flee"); tick(20); a:Play("dart"); tick(30); a:Play("pose"); tick(50); a:Play("caught"); tick(60)
assert(info2.root.Size.Y < info2.baseSize[info2.root.Name].Y, "caught must shrink the root as well as its children")
local earPiece = assert(info2.subs.EarL)[1]
assert(earPiece.part.Size.X < earPiece.size.X, "caught must shrink a composite piece")
a:Play("idle")
assert(info2.root.Size.Y == info2.baseSize[info2.root.Name].Y, "replaying after caught must restore the root")
assert(earPiece.part.Size.X == earPiece.size.X, "replaying after caught must restore the composite piece")
a.dartP = 0.7; a:Play("dart"); assert(a.dartP == nil, "a restarted dart must start from zero")
local p = info2.root.CFrame
print("root after anim", p.x, p.y, p.z, "fired", fired)
assert(p.x == p.x and p.y == p.y)
print("ALL OK")
''')
