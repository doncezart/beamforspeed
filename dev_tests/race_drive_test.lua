-- How well does a rival drive? The real races.lua, racePilot, racePlan, racer.lua, pursuit and driverCore on the real roads of east_coast_usa (roads_east.lua, made by
-- the map.lua of the game), with its real trees, rocks and guard rails (things_east.lua). The car is a stand-in with tyres that let go, brakes that lock, an engine that has
-- to pull its weight, and steering and orders that come late. Cars touch each other and the rails and do not go through them. The traffic follows, waits at lights, crosses,
-- comes out of side roads, stands in the lane and brakes for him, but only as late as people do.
-- Run: python dev_tests/run_lua.py dev_tests/race_drive_test.lua     env SEED (1), RUNS (5), ROOM=0 = the traffic does not make room, ONLY = one race, DENS = cars per km (14), CAR = toy, toyrwd, full, KIND, STYLE,
-- MOD = another copy of the mod, LOG=1 touches and crashes, T0 T1 TS every detail between these seconds, NOTES=1 the log of races.lua, FREE=1 nobody else on the road
-- What it cannot show: houses, kerbs and walls of the town (not in the data), damage, hills under the wheels, how the traffic of the game really reacts, how it feels.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
local env_ = os.getenv
local MOD = env_('MOD') or 'policecommand'
package.path = MOD .. '/lua/vehicle/?.lua;?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear') pcall(function() table.new = require('table.new') end)
nop = function() end
local problems, LOG = {}, env_('LOG')
log = function(l, _, m) if l == 'I' and env_('NOTES') and m:find('Race') then print('        ' .. m) end if l == 'E' or l == 'W' then problems[#problems + 1] = tostring(m) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', MOD .. '/lua/ge/extensions/'))) end
local lib = function(n) return require('/lua/ge/extensions/beamforspeed/lib/' .. n) end
local rules, routes = lib('raceRules'), lib('raceRoute')
if env_('SKILL') then -- how a named rival with this skill drives
  local pilots = lib('racePilot')
  local make = pilots.new
  pilots.new = function(style, random) return make(style, random, tonumber(env_('SKILL'))) end
end
if env_('CORNER') then -- other drivers, for trying out: corner, brakes, sees of the wild ones. The calm ones a bit less
  local S = lib('racePilot').STYLES
  local c, b = tonumber(env_('CORNER')), tonumber(env_('BRAKES'))
  S.wild.corner, S.wild.brakes, S.calm.corner, S.calm.brakes = c, b, c - 0.06, b - 0.06
  if env_('SEES') then S.wild.sees, S.calm.sees = tonumber(env_('SEES')), tonumber(env_('SEES')) end
end
lib('racePilot').MIRRORS = tonumber(env_('MIRRORS') or 0) -- the cars here have no mirrors: their width is that of the body
if env_('TUNE') then assert(loadstring('local P, L = ... ' .. env_('TUNE')))(lib('racePilot'), lib('racePlan')) end
if env_('SWING') then lib('racePilot').SWING = tonumber(env_('SWING')) end
if env_('CAREFUL') then lib('racePilot').CAREFUL = tonumber(env_('CAREFUL')) end
if env_('LIFT') then lib('racePilot').LIFT = tonumber(env_('LIFT')) end
if env_('BUSY') then lib('racePlan').BUSY = tonumber(env_('BUSY')) end
if env_('ONLINE') then lib('racePilot').ONLINE = tonumber(env_('ONLINE')) end
if env_('BACK') then lib('racePilot').BACK = tonumber(env_('BACK')) end
if env_('AIM') then local a, b = env_('AIM'):match('(.*)/(.*)') lib('racePilot').AIM = {tonumber(a), tonumber(b)} end
local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')
local Driver = require('extensions/policecommand/driverCore')
local sin, cos, atan2, sqrt, abs, min, max, floor, huge = math.sin, math.cos, math.atan2, math.sqrt, math.abs, math.min, math.max, math.floor, math.huge
local function clamp(v, a, b) return max(a, min(b, v)) end
local good, bad = 0, 0
PEDAL = {}
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local seed = 7
local function dice() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
local DT = 1 / 50
ROLLS, BUMPS = tonumber(os.getenv('ROLLS') or 1.04), tonumber(os.getenv('BUMPS') or 0.6) -- how a wheel really reads: see where they are used

---------------------------------------------------------------------------------------------------
-- The map
---------------------------------------------------------------------------------------------------
local D = dofile('dev_tests/roads_east.lua')
local graph, pos, radius, grid, links = {}, {}, {}, {}, {}
for id, n in pairs(D.nodes) do pos[id], radius[id], graph[id] = vec3(n[1], n[2], n[3]), n[4], {} end
for _, e in ipairs(D.links) do
  local a, b = e[1], e[2]
  local d = {inNode = a, drivability = e[3], speedLimit = e[4], lanes = e[5], oneWay = e[6], type = e[11] and 'private' or nil}
  graph[a][b], graph[b][a] = d, d
  links[#links + 1] = e
  local p, q = pos[a], pos[b]
  for i = floor(min(p.x, q.x) / 50) - 1, floor(max(p.x, q.x) / 50) + 1 do for j = floor(min(p.y, q.y) / 50) - 1, floor(max(p.y, q.y) / 50) + 1 do
    local k = i * 10000 + j grid[k] = grid[k] or {} table.insert(grid[k], e) end end
end
-- the nearest road, how far it is, how far outside of any road (below 0: on one), and how good the ground is there
local function nearest(x, y, z)
  local best, a, b, over, soil = huge, nil, nil, huge, 1
  for _, e in ipairs(grid[floor(x / 50) * 10000 + floor(y / 50)] or {}) do
    local p, q = pos[e[1]], pos[e[2]]
    local ex, ey = q.x - p.x, q.y - p.y
    local t = clamp(((x - p.x) * ex + (y - p.y) * ey) / max(1e-6, ex * ex + ey * ey), 0, 1)
    if not z or abs(p.z + (q.z - p.z) * t - z) < 6 then
      local d = sqrt((p.x + ex * t - x) ^ 2 + (p.y + ey * t - y) ^ 2)
      if d < best then best, a, b = d, e[1], e[2] end
      local o = d - radius[e[1]] - (radius[e[2]] - radius[e[1]]) * t
      if o < over then over, soil = o, e[3] end
    end
  end
  return a, b, best, over, soil < 0.75 and 0.72 or 1 -- the log of the recorded drives: 0.6 where it was 0.87 before
end
local things = {}
do
  local T = dofile('dev_tests/things_east.lua')
  local function put(t, x1, y1, x2, y2)
    for i = floor(min(x1, x2) / 20), floor(max(x1, x2) / 20) do for j = floor(min(y1, y2) / 20), floor(max(y1, y2) / 20) do
      local k = i * 10000 + j things[k] = things[k] or {} table.insert(things[k], t) end end
  end
  for _, c in ipairs(T.round) do local _, _, _, over = nearest(c[1], c[2]) if over > c[3] then put({c[1], c[2], c[1], c[2], c[3]}, c[1], c[2], c[1], c[2]) end end
  for _, s in ipairs(T.rails) do local _, _, _, over = nearest((s[1] + s[3]) / 2, (s[2] + s[4]) / 2) if over > 0.1 then put({s[1], s[2], s[3], s[4], 0.1}, s[1], s[2], s[3], s[4]) end end
end
local around, mark = {}, 0 -- what stands near the car
local function gather(x, y, R)
  R = R or 70
  local n = 0
  mark = mark + 1
  for i = floor((x - R) / 20), floor((x + R) / 20) do for j = floor((y - R) / 20), floor((y + R) / 20) do
    local list = things[i * 10000 + j]
    if list then for k = 1, #list do local t = list[k] if t.mark ~= mark then t.mark = mark n = n + 1 around[n] = t end end end
  end end
  for i = #around, n + 1, -1 do around[i] = nil end
end
local function hits(x, y, dx, dy, far) -- metres along a ray to the first of them
  for i = 1, #around do
    local t = around[i]
    local ax, ay, bx, by, r = t[1] - x, t[2] - y, t[3] - x, t[4] - y, t[5]
    local a1, l1, a2, l2 = ax * dx + ay * dy, ax * dy - ay * dx, bx * dx + by * dy, bx * dy - by * dx
    if (a1 > -r or a2 > -r) and (a1 < far + r or a2 < far + r) and not (l1 > r and l2 > r or l1 < -r and l2 < -r) then
      local d
      if abs(l1 - l2) < 0.01 then d = min(a1, a2) - sqrt(max(0, r * r - l1 * l1))
      else local k = clamp((0 - l1) / (l2 - l1), 0, 1) if abs(l1 + (l2 - l1) * k) <= r then d = a1 + (a2 - a1) * k - r end end
      if d and d > -r and d < far then far = max(0, d) end
    end
  end
  return far
end

-- what races.lua sees beside the road. A third of the roads have a ditch
local function ditch(x, y) -- m the ground lies lower there
  local a, b, _, over = nearest(x, y)
  if not a or over < 0.6 then return 0 end
  if b < a then a, b = b, a end
  local h = 0
  for i = 1, #a do h = (h * 31 + a:byte(i)) % 1009 end
  for i = 1, #b do h = (h * 31 + b:byte(i)) % 1009 end
  return h % 3 == 0 and min(0.9, (over - 0.6) * 0.9) or min(0.12, (over - 0.6) * 0.1)
end
local rays, eyes = 0, {}
be = {getSurfaceHeightBelow = function(_, p) local a = nearest(p.x, p.y) return (a and pos[a].z or 0) - ditch(p.x, p.y) end}
castRayStatic = function(from, dir, far)
  rays = rays + 1
  if dir.z < -0.9 then return min(far, 1.5 + ditch(from.x, from.y)) end
  gather(from.x, from.y, far + 3)
  return hits(from.x, from.y, dir.x, dir.y, far)
end

---------------------------------------------------------------------------------------------------
-- The car of the rival
---------------------------------------------------------------------------------------------------
local PURSUIT, RACER = MOD .. '/lua/vehicle/extensions/policecommand/pursuit.lua', MOD .. '/lua/vehicle/extensions/beamforspeed/racer.lua'
-- A simple_traffic car: hard rings with ten corners, they tell and hold about 1.1, let go suddenly and then hold far less, there is no ABS, and the front brakes lock at
-- 40 % of the pedal. A full car: real tyres and ABS. Steering 1.25 a second from the middle to the lock in both. Orders arrive two frames late.
local KINDS = {
  toy = {told = 1.1, peak = 0.92, slides = 0.7, at = 0.07, front = 20500, rear = 8600, fwd = true, weight = 1250},
  toyrwd = {told = 1.1, peak = 0.92, slides = 0.7, at = 0.07, front = 20500, rear = 8600, weight = 1250},
  full = {told = 1.15, peak = 1.0, slides = 0.88, at = 0.11, front = 15000, rear = 9000, abs = true, weight = 1500},
  -- the complete cars as the info files of the game have them: hp per tonne, and g they brake with (they hold a little less than that in a bend)
  street = {told = 1, peak = 1.02, slides = 0.88, at = 0.11, front = 17000, rear = 10000, abs = true, weight = 1450, stock = 300, g = 1.07},
  race = {told = 1, peak = 1.36, slides = 1.08, at = 0.1, front = 21000, rear = 12000, abs = true, weight = 1300, stock = 320, g = 1.42},
}
local LF, LR, IZ, LOCK, G = 1.25, 1.4, 1.7, 0.6, 9.81
local cars, told, kindOf = {}, {}, 'toy'
local Car = {} Car.__index = Car
local function newCar(id, x, y, z, h, v)
  local k = KINDS[kindOf]
  local c = setmetatable({id = id, x = x, y = y, z = z, h = h, vf = v, vr = 0, r = 0, d = 0, st = 0, eng = 0, bp = 0, drv = Driver.new(), fx = 0, fy = 0, fz = 0, wheels = {}, kind = k, weight = k.weight,
    engine = {maxPower = (k.stock or 130) * k.weight / 1000, outputTorqueState = 1, maxTorqueRating = 500}, damage = 0, mu = 1, length = 4.6, width = 1.85, post = {}, age = 0}, Car)
  for i = 0, 3 do local front = i < 2
    c.wheels[i] = {isPropulsed = front == (k.fwd or false), wheelSpeed = v, brakeTorque = (front and k.front or k.rear) * 0.5 * 0.31, radius = 0.31, hasABS = k.abs or false, rayCount = k.abs and 16 or 10} end
  local e = setmetatable({}, {__index = _G})
  e._G, e.objectId, e.wheels = e, id, {wheels = c.wheels}
  e.powertrain = {getDevicesByCategory = function() return {c.engine} end, getDevice = function() return c.engine end}
  e.obj = {calcBeamStats = function() return {total_weight = c.weight} end, getStaticFrictionCoef = function() return c.mu * k.told end, getAirflowSpeed = function() return c.vf end, queueGameEngineLua = function(_, t) told[#told + 1] = t end}
  e.electrics = {values = {}, horn = nop, set_warn_signal = nop, setLightsState = nop}
  e.controller = {mainController = {setAggressionOverride = nop}}
  e.thrusters = {applyAccel = function(a) c.fx, c.fy, c.fz = c.fx + a.x, c.fy + a.y, c.fz + a.z end}
  local f = assert(loadfile(PURSUIT)) setfenv(f, e) c.P = f()
  e.require = function(n) if n == 'extensions/policecommand/pursuit' then return c.P end return require(n) end
  local driver = {join = function() c.cmd = nil end, off = function() c.cmd = nil end, tune = function(a, b, p, q) c.tuned = c.P.setup(a, b, p, q) end,
    drive = function(x1, y1, z1, speed, push, list, path, walls, road)
      assert(x1 == x1 and y1 == y1 and speed == speed and #list % 6 == 0 and #path % 2 == 0 and #road == 8)
      c.cmd = {x = x1, y = y1, z = z1, speed = speed, push = push, cars = #list >= 6 and list or nil, path = #path >= 2 and path or nil, road = road, start = 0} c.age = 0 end}
  e.extensions = {load = function(n)
    if n == 'policecommand_driver' then e.policecommand_driver = driver
    elseif n == 'beamforspeed_racer' and not e.beamforspeed_racer then local file = assert(io.open(RACER, 'rb'))
      local text = file:read('*a') file:close()
      for a, b in (env_('FEET') or ''):gmatch('([^=|]+)=([^|]+)') do local m m, text = text, text:gsub('local ' .. a .. ' = [%d%.]+', 'local ' .. a .. ' = ' .. b) assert(m ~= text, a) end
     
      if env_('WHY') then text = text:gsub('  throttle = min%(throttle, foot, full', '  WHYF = {throttle, foot, full > 0 and room * PULLS / full or 1, full, room, holds, pursuit.tune.watts, e.grip} throttle = min(throttle, foot, full', 1) end
      local g = assert(loadstring(text, '@' .. RACER)) setfenv(g, e) e.beamforspeed_racer = g() end end}
  c.env = e
  cars[id] = c
  return c
end
function Car:queueLuaCommand(t) self.post[#self.post + 1] = {t, 2} end
function Car:getInitialLength() return self.length end
function Car:getInitialWidth() return self.width end
function Car:getRefNodeId() return 0 end
function Car:setMeshAlpha() end
function Car:getSpawnWorldOOBB() return nil end
function Car:put(x, y, z, dx, dy, v) self.x, self.y, self.z, self.h, self.vf, self.vr, self.r, self.wf, self.wr, self.drv, self.broken = x, y, z, atan2(dx, dy), v or 0, 0, 0, v or 0, v or 0, Driver.new(), nil self.puts = (self.puts or 0) + 1 end
-- as races.lua uses them on a car of the game. Its speed after that says which way it looks
function Car:getDirectionVectorUp() return vec3(0, 0, 1) end
function Car:getClusterRotationSlow() return quat(0, 0, 0, 1) end
function Car:setClusterPosRelRot(_, x, y) self.x, self.y = x, y end
function Car:applyClusterVelocityScaleAdd(_, _, vx, vy) self:put(self.x, self.y, self.z, vx, vy, sqrt(vx * vx + vy * vy)) end
local function tyre(k, hop, w, vx, vy, n) -- both ways at once: a wheel that spins or stands holds nothing sideways
  local v = max(4, abs(vx))
  local sx, sy = (w - vx) / v, -vy / v
  local s = sqrt(sx * sx + sy * sy)
  if s < 1e-6 then return 0, 0 end
  local mu = s < k.at and s / k.at * (2 - s / k.at) or 1 - (1 - k.slides / k.peak) * min(1, (s - k.at) / 0.15)
  local f = mu * k.peak * hop * n
  return f * sx / s, f * sy / s
end
local function spin(k, hop, w, f, stop, pull, n)
  local lim = k.abs and min(stop, k.peak * hop * n * 0.93) or stop
  w = w + (pull - f) / 34 * (DT / 20)
  local b = lim / 34 * (DT / 20)
  return w > b and w - b or w < -b and w + b or 0
end
local DEAD = floor((tonumber(os.getenv('DEAD') or 0)) / DT + 0.5) -- steps until an order at the wheel shows at all: the wheel, its rods and the tyres, and the pose that comes a frame late
function Car:tyres(steer, thr, brk)
  if DEAD > 0 then
    local q = self.wheelq or {} self.wheelq = q
    q[#q + 1] = steer
    steer = q[1]
    if #q > DEAD then table.remove(q, 1) end
  end
  local k, H, m = self.kind, DT / 20, self.weight
  self.st = self.st + clamp(steer - self.st, -4 * DT, 4 * DT)
  self.eng = self.eng + (thr - self.eng) * min(1, DT / 0.25)
  local wf, wr = self.wf or self.vf, self.wr or self.vf
  local hop = self.mu * (1 - 0.12 * clamp((self.vf - 20) / 25, 0, 1)) * (k.abs and 1.03 or 1)
  local all = m * (G + max(0, -self.fz))
  local watts = self.engine.maxPower * self.engine.outputTorqueState * 745.7 * 0.82
  for _ = 1, 20 do
    self.bp = self.bp + clamp(brk - self.bp, -H / 0.04, H / 0.04)
    local weak = tonumber(os.getenv("STEER") or 1)
    if NEW then weak = 1 - (1 - weak) * clamp((abs(self.vf) - 8) / 16, 0, 1) end -- the recorded drives: 0.83 of it at 12-20 m/s, half from 20 m/s
    local lock = LOCK * weak -- a car that answers the wheel less, and later, than the driver thinks
    self.late = (self.late or 0) + (self.st - (self.late or 0)) * min(1, H / max(H, tonumber(os.getenv("LATE") or 0)))
    self.d = self.d + clamp(self.late * lock - self.d, -1.25 * LOCK * H, 1.25 * LOCK * H)
    local moved = m * (self.axl or 0) * 0.5 / (LF + LR)
    local nf, nr = max(300, all * LR / (LF + LR) - moved), max(300, all * LF / (LF + LR) + moved)
    local c, s = cos(self.d), sin(self.d)
    local vyf, vyr = self.vr + LF * self.r, self.vr - LR * self.r
    local fxf, fyf = tyre(k, hop, wf, self.vf * c + vyf * s, vyf * c - self.vf * s, nf)
    local fxr, fyr = tyre(k, hop, wr, self.vf, vyr, nr)
    local drive = self.broken and 0 or self.eng * min(m * 9, watts / max(8, abs(k.fwd and wf or wr)))
    wf, wr = spin(k, hop, wf, fxf, k.front * self.bp, k.fwd and drive or 0, nf), spin(k, hop, wr, fxr, k.rear * self.bp, k.fwd and 0 or drive, nr)
    local ax, ay = (fxf * c - fyf * s + fxr) / m, (fyf * c + fxf * s + fyr) / m
    self.axl, self.ay = ax, ay
    self.r = self.r + (((fyf * c + fxf * s) * LF - fyr * LR) / (IZ * m) - (self.split or 0) * max(0, -ax) * 0.11) * H
    local sx, sy = sin(self.h), cos(self.h)
    local vf = self.vf + (ax + self.fx * sx + self.fy * sy + self.vr * self.r - G * (self.slope or 0) - 0.00045 * self.vf * abs(self.vf) - 0.1 * clamp(self.vf * 5, -1, 1)) * H
    self.vr = self.vr + (ay - self.vf * self.r) * H
    self.vf = vf
    self.h = self.h + self.r * H
    self.x, self.y = self.x + (sx * self.vf + sy * self.vr) * H, self.y + (sy * self.vf - sx * self.vr) * H
  end
  self.wf, self.wr = wf, wr
  -- as the game reports them: a rolling wheel reads some percent too fast (the log of the recorded drive: 4 to 5 % at a steady 130 to 160 km/h), and every bump shows
  for i = 0, 3 do
    BUMP = ((BUMP or 7) * 16807) % 2147483647
    self.wheels[i].wheelSpeed = (i < 2 and wf or wr) * ROLLS + (BUMP / 2147483647 - 0.5) * 2 * BUMPS * min(1, abs(self.vf) / 20)
  end
end
-- pushed by something at a place of its body, at x, y, into the direction nx, ny: out of it by deep, and no faster into it. Returns m/s of the blow
function Car:push(x, y, nx, ny, deep, ovx, ovy, give)
  local sx, sy = sin(self.h), cos(self.h)
  local rx, ry = x - self.x, y - self.y
  local vx, vy = sx * self.vf + sy * self.vr + self.r * ry, sy * self.vf - sx * self.vr - self.r * rx -- r turns to the right
  self.x, self.y = self.x + nx * deep, self.y + ny * deep
  local into = -((vx - (ovx or 0)) * nx + (vy - (ovy or 0)) * ny)
  if into <= 0 then return 0 end
  local arm = rx * ny - ry * nx -- lever, + = turns to the left
  local j = into * 1.1 / (1 + arm * arm / IZ) * (give or 1)
  local tx, ty = vx + into * nx, vy + into * ny -- and it rubs
  local t = sqrt(tx * tx + ty * ty)
  local rub = t > 0.1 and min(0.3 * j, t * 0.5) / t or 0
  local px, py = nx * j - tx * rub, ny * j - ty * rub
  self.vf, self.vr = self.vf + px * sx + py * sy, self.vr + px * sy - py * sx
  self.r = clamp(self.r - (rx * py - ry * px) / IZ, -4, 4)
  return into
end
function Car:step()
  local dx, dy = sin(self.h), cos(self.h)
  for i = 1, #self.post do self.post[i][2] = self.post[i][2] - 1 end
  while self.post[1] and self.post[1][2] <= 0 do local t = table.remove(self.post, 1)[1] local f = assert(loadstring(t), t) setfenv(f, self.env) f() end
  if self.env.beamforspeed_racer then self.env.beamforspeed_racer.updateGFX(DT) end
  self.age = self.age + DT
  if self.age > 1 then self.cmd = nil end
  local e = self.e or {} self.e = e
  local half = self.length / 2
  e.x, e.y, e.dx, e.dy, e.speed, e.side, e.width, e.length, e.nx, e.ny, e.nz, e.level = self.x + dx * half, self.y + dy * half, dx, dy, self.vf, self.vr, self.width, self.length, dx, dy, 0, true
  local raw = self.mu * self.kind.told
  e.rawGrip = raw e.grip = self.P.grip(raw, self.vf)
  local steer, thr, brk = 0, 0, 0
  self.fx, self.fy, self.fz = 0, 0, 0
  if self.cmd then
    gather(self.x, self.y)
    local function ray(side, angle, far, back)
      local c, s = cos(angle), sin(angle)
      if back then c = -c end
      local ox, oy = e.x + dy * side, e.y - dx * side
      if back then ox, oy = ox - dx * self.length, oy - dy * self.length end
      return hits(ox, oy, dx * c + dy * s, dy * c - dx * s, far)
    end
    local function piece(ax, ay, bx, by)
      local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
      if len < 0.5 then return end
      local d = hits(ax, ay, (bx - ax) / len, (by - ay) / len, len)
      if d < len then return d end
    end
    local how, a, b, want = Driver.step(self.drv, e, self.cmd, ray, DT, piece)
    if how == 'pedals' then
      steer, thr, brk = a, max(0, b), max(0, -b)
      local rev = b < 0 and (self.vf < 0.5 or self.rev)
      if rev ~= (self.rev or false) then self.rev, self.gear = rev, 0.7 end
      if rev then thr, brk = -brk, 0 end
    else
      if self.rev then self.rev, self.gear = false, 1.2 end
      e.dodge = self.drv.doing ~= 'driving' or abs(self.drv.shift or 0) > 0.15
      steer, thr, brk = self.P.follow(e, a, b, want, DT) self.P.push(e, want, steer, DT)
      if want > self.vf + 3 then self.P.kick(e, want, DT) end
    end
    self.gear = max(0, (self.gear or 0) - DT) -- the gearbox needs its time
    if self.gear > 0 then thr = 0 end
  else brk = self.vf > 14 and 0.2 or 0 end
  self.gasNow, self.brakeNow, self.wantNow = thr, brk, self.cmd and self.cmd.speed
  self:tyres(steer, thr, brk)
end

---------------------------------------------------------------------------------------------------
-- The game around races.lua
---------------------------------------------------------------------------------------------------
local W = {me = {}, cars = {}, cops = {}, touching = {}, chase = {on = false}, road = {limit = 13}, time = 0}
local rival = {kind = 'racer', key = 'r1', model = 'bx_sport_coupe', length = 4.6, width = 1.85}
local style, hisRatio, busyNow = 'wild', 210, nil
map = {objects = {}, getGraphpath = function() return {graph = graph, positions = pos, radius = radius} end, getRoadRules = function() return {} end, findClosestRoad = function(p) return nearest(p.x, p.y, p.z) end}
getObjectByID = function(id) return cars[id] end
local races = require('/lua/ge/extensions/beamforspeed/races')
local traffic = {
  racer = function() local k = KINDS[kindOf] return {style = style, model = 'bx_sport_coupe', ratio = k.stock or hisRatio, holds = k.g} end,
  take = function(k)
    assert(k == 'r1')
    for i, c in ipairs(W.cars) do if c == rival then table.remove(W.cars, i) break end end
    newCar(77, rival.x, rival.y, rival.z, atan2(rival.dx, rival.dy), rival.speed)
    return 77
  end,
  vanish = function(k) for _, c in ipairs(W.cars) do if c.key == k then c.gone = true W.sent = (W.sent or 0) + 1 end end end,
  giveBack = function() return 'r2' end, keepFor = nop,
}
local services = {say = nop, earn = nop, pay = function() return true end, guide = nop, crime = nop, wanted = nop, busy = function(n) busyNow = n return true end, traffic = traffic, random = dice}
rules.accepts = function() return true end

---------------------------------------------------------------------------------------------------
-- Everybody else
---------------------------------------------------------------------------------------------------
local DENS = env_('FREE') and 0 or tonumber(env_('DENS') or 14)
local clock_, lights, sides = 0, {}, {}
local function onRoad(r, c) local x, y, z, dx, dy = r:at(c.s, c.l) c.x, c.y, c.z, c.dx, c.dy = x, y, z, dx * c.way, dy * c.way end
local function lane(r, c)
  local lo, hi = r:ownAt(c.s)
  if c.stand and not c.inLane then return c.way * (r:halfAt(c.s) - 0.7) end
  return (lo + hi) * 0.5 * c.way + c.lean
end
local function populate(r, from)
  local out = {}
  lights, sides = {}, {}
  if DENS <= 0 then return out end
  local s = from + 150 + dice() * 500
  while s < r.length - 150 do lights[#lights + 1] = {s = s, off = dice() * 24} s = s + 500 + dice() * 900 end
  s = from + 60
  while s < r.length - 40 do
    s = s - math.log(max(0.02, dice())) * 1000 / DENS
    local way = dice() < 0.5 and 1 or -1
    if s < r.length - 20 and (r:twoWay(s) or way > 0) then out[#out + 1] = {key = 'c' .. #out, id = #out % 3 == 0 and 200 + #out or nil, kind = 'civil', s = s, way = way, cruise = clamp(r:limitAt(s), 11, 25) * (0.7 + dice() * 0.4), length = 4.2 + dice() * 1.2, width = 1.85 + dice() * 0.2, lean = (dice() - 0.5) * 0.7} end
  end
  s = from + 200 + dice() * 600
  while s < r.length - 200 do -- somebody stands at the edge, or in the lane
    out[#out + 1] = {key = 'p' .. #out, kind = 'civil', s = s, way = dice() < 0.6 and 1 or -1, stand = true, inLane = dice() < 0.4, cruise = 0, length = 4.8, width = 1.9, lean = 0}
    s = s + 700 + dice() * 900
  end
  for k = 2, #r.nodes - 1 do -- somebody comes out of a side road
    local id = r.nodes[k]
    for other, edge in pairs(graph[id]) do
      if other ~= r.nodes[k - 1] and other ~= r.nodes[k + 1] and edge.drivability >= 0.5 and (r.nodeS[k] or 0) > from + 80 and dice() < 0.6 then
        local p, q = pos[id], pos[other]
        local ex, ey = p.x - q.x, p.y - q.y
        local len = sqrt(ex * ex + ey * ey)
        if len > 12 then
          local go = r.nodeS[k]
          local stop, _, _, _, dx, dy = nil, r:at(go, 0)
          for t = len, max(0, len - 30), -0.5 do -- the nose stays half a metre off the road
            local s2, l2 = r:place(q.x + ex / len * t, q.y + ey / len * t, go, 60)
            if not s2 or abs(l2) > r:halfAt(s2) + 2.9 then stop = t break end
          end
          if stop and abs(ex * dy - ey * dx) / len > 0.5 then out[#out + 1] = {key = 'e' .. #out, kind = 'civil', edge = {q.x, q.y, q.z, ex / len, ey / len}, t = max(0, len - 70), stop = stop, len = len, at = go, cruise = 9, speed = 0, length = 4.6, width = 1.9, bold = dice() < 0.25, way = 1, waits = 0, lean = 0} end
        end
      end
    end
  end
  for _, c in ipairs(out) do c.speed = c.speed or c.cruise if not c.edge then c.l = lane(r, c) onRoad(r, c) else c.x, c.y, c.z, c.dx, c.dy = c.edge[1] + c.edge[4] * c.t, c.edge[2] + c.edge[5] * c.t, c.edge[3], c.edge[4], c.edge[5] end end
  return out
end
-- ROOM: ordinary drivers make room for whoever races, as seesPlayer() and makeRoom() in lib/trafficmind.lua do it: the same shares, times and speeds.
-- ROOM=0: they do not. Its own dice, so that the traffic is the same with and without
local GENTLE = env_('ROOM') ~= '1' -- ROOM=1: they brake for him as they do for the player
local ROOM, roomSeed = env_('ROOM') ~= '0', 11 + 7 * tonumber(env_('SEED') or 1)
local function chance() roomSeed = (roomSeed * 16807) % 2147483647 return roomSeed / 2147483647 end
local function between_(a, b) return a + (b - a) * chance() end
local function edgeFree(c, r, order, want) -- free(): is anybody beside it, over there? lat: metres to the right of the middle as this driver counts
  local lat = c.l * c.way
  local lo, hi = min(lat, want) - c.width / 2 - 0.2, max(lat, want) + c.width / 2 + 0.2
  local function inWay(s, l, v, long, wide, ours)
    local ds, l2 = (s - c.s) * c.way, l * c.way
    local pad = ds > 0 and max(0, c.speed - v) * 0.8 or ours and max(0, v - c.speed) * 1.5 or 0
    return abs(ds) < (long + c.length) / 2 + 2 + pad and l2 + wide / 2 > lo and l2 - wide / 2 < hi and (ds > 0 or abs(l2 - lat) > (wide + c.width) / 2 - 0.3)
  end
  for i = 1, #order do local o = order[i] if o ~= c and o.s and abs(o.s - c.s) < 70 and inWay(o.s, o.l, (o.speed or 0) * c.way * (o.way or 1), o.length, o.width, true) then return false end end
  return true
end
local who_ = {}
local function sees(c, r, order)
  if c.stand or c.wreck then return end -- those who stand there have nobody at the wheel
  if not c.kind_ then -- M.SHARES and Mind:make
    local d = chance()
    c.kind_ = d <= 0.45 and 'calm' or d <= 0.88 and 'nervous' or 'eager' -- helpers and fans look out for the chase
    c.notice, c.react = c.kind_ == 'nervous' and between_(2, 3) or between_(2.4, 4), between_(0.3, 0.8)
    if c.kind_ == 'eager' then c.notice, c.react = 5, 0.3 end
  end
  local function far(t) return t and t.x and (t.x - c.x) ^ 2 + (t.y - c.y) ^ 2 or 1e9 end
  local him, me = cars[77], W.me
  local t = who_
  if him and races.isRunning() and far(him) < far(me) then t.race, t.x, t.y, t.dx, t.dy, t.speed, t.wide = true, him.x, him.y, sin(him.h), cos(him.h), him.vf, 1.9
  else t.race, t.x, t.y, t.dx, t.dy, t.speed, t.wide = false, me.x, me.y, me.dx, me.dy, me.speed, me.width end
  local rx, ry = t.x - c.x, t.y - c.y
  local dist2 = rx * rx + ry * ry
  if c.aside and clock_ > c.aside then c.aside, c.slow, c.toSide = nil, nil, nil end
  if dist2 > 250 * 250 or not (t.race and t.speed > 12 or t.speed > 17 and t.speed > r:limitAt(c.s) * 1.35) then c.saw = nil return end
  local fwd, side, along = rx * c.dx + ry * c.dy, rx * c.dy - ry * c.dx, t.dx * c.dx + t.dy * c.dy
  local closing, head
  if fwd < 0 and along > 0.5 then closing = t.speed * along - c.speed if t.race and fwd > -28 and (env_('MOD') == nil or env_('NEW')) then closing = max(closing, 9) end elseif fwd > 0 and along < -0.5 then closing, head = c.speed - t.speed * along, true end
  if not closing or closing < 4 or abs(side) > 5 + abs(fwd) * 0.12 then
    if c.aside and fwd * (c.cameFrom or 0) < 0 and abs(fwd) > 10 then c.aside = min(c.aside, clock_ + 0.8) end
    c.saw = nil
    return
  end
  local eager = t.race and (env_('MOD') == nil or env_('NEW')) and env_('EAGER') ~= '0' -- since round V they make room for a racer sooner, whatever side he is on just now
  local human = env_('OLDCROWD') == nil -- since 25 Dec: many do not react at all, and everybody else in his own way (mood() in trafficmind.lua)
  if human and not c.aside and not (c.moodTill and clock_ < c.moodTill) then
    c.moves, c.much = chance() < (t.race and 0.85 or 0.4), t.race and 0.75 + 0.25 * chance() or 0.25 + 0.7 * chance()
    c.swift, c.look, c.wait = 1.3 + 1.3 * chance(), t.race and 3.6 + 2.2 * chance() or 0.7 + 2.7 * chance(), t.race and 0.2 + 0.6 * chance() or 0.35 + 0.85 * chance()
    c.saw = nil
  end
  if human then c.moodTill = clock_ + 6 end
  if abs(fwd) / closing > (human and c.look or eager and max(c.notice, 5.5) or c.notice) then return end
  c.saw = c.saw or clock_ + (human and c.wait or eager and 0.3 or c.react + (chance() < 0.15 and 1.3 or 0))
  if clock_ < c.saw or human and not c.moves then return end
  local lat, nervous = c.l * c.way, c.kind_ == 'nervous'
  local line = lat + side
  if dist2 > 900 then local s, l = r:place(t.x, t.y, c.s + fwd * c.way, 60) if s then line = l * c.way end end
  local threat = abs(line - lat) < (c.width + t.wide) / 2 + (head and 1.2 or 0.9)
  if not c.aside then
    c.cameFrom = fwd
    if threat and head then c.slow, c.quick = nervous and 3 or 7, nervous and 3.4 or 2.4
    elseif threat then c.slow, c.quick = c.speed * (nervous and 0.6 or 0.8), 2.2
    else c.slow, c.quick = c.speed * 0.85, 1.4 end
    if human then c.quick = c.swift elseif eager then c.quick = max(c.quick, 2.2) end
    if t.race and not head and GENTLE then c.slow = c.speed end -- moves over and keeps its speed
    c.aside = clock_ + 5
  end
  c.aside = max(c.aside, clock_ + 1.2)
  local want = max(0, r:halfAt(c.s) - c.width / 2 - 0.15)
  if human then local mid = lane(r, c) * c.way want = mid + max(0, want - mid) * c.much end
  local reach = (c.width + t.wide) / 2 + 0.3
  if not (eager and dist2 > 22 * 22) and (line - lat) * (want - lat) > 0 and abs(line - lat) > 0.8 and abs(want - lat) > abs(line - lat) - reach or not edgeFree(c, r, order, want) then want = lat end
  c.toSide = want * c.way
end
local order = {}
local function moveAll(r, list, his)
  clock_ = clock_ + DT
  for i = #order, 1, -1 do order[i] = nil end
  for i = 1, #list do order[i] = list[i] end
  for i = 1, #order do
    local c = order[i]
    if c.wreck then -- it was hit: rolls out and stays there
      c.vx, c.vy = c.vx * (1 - 2.5 * DT), c.vy * (1 - 2.5 * DT)
      c.x, c.y = c.x + c.vx * DT, c.y + c.vy * DT
      c.speed = c.vx * c.dx + c.vy * c.dy
      c.wreck = c.wreck + DT
      local s, l = r:place(c.x, c.y, c.s, 60) c.s, c.l = s or c.s, l or 99
    elseif c.edge then
      local near = his.s and c.at - his.s
      if near and near < 260 and near > -60 then
        local want = c.cruise
        if not c.out then -- up to the edge of the road, a look, and out when there is time
          want = min(want, sqrt(2 * 2.5 * max(0, c.stop - c.t)))
          if c.t > c.stop - 0.6 then
            c.waits = c.waits + DT
            local time = near / max(5, his.v)
            if c.waits > 1.2 and (near < -8 or time > (c.bold and 2.5 or 5)) then c.out = true end
          end
        end
        c.speed = max(0, c.speed + clamp((want - c.speed) * 2, -6, 2.5) * DT)
        c.t = c.t + c.speed * DT
        if c.t > c.len + 45 then c.gone = true end
      end
      local e = c.edge
      c.x, c.y, c.z = e[1] + e[4] * c.t, e[2] + e[5] * c.t, pos[r.nodes[2]].z
      local _, _, z = r:at(c.at, 0) c.z = z
      c.dx, c.dy = e[4], e[5]
      local s, l = r:place(c.x, c.y, c.at, 40) c.s, c.l = s or c.at, l or 99
    elseif c.cross then
      c.l = c.l + c.cross * c.speed * DT
      local _, _, _, dx, dy = r:at(c.s, 0)
      c.x, c.y, c.z = r:at(c.s, c.l) c.dx, c.dy = dy * c.cross, -dx * c.cross
      if abs(c.l) > 45 then c.gone = true end
    else
      if not c.stand then
        if ROOM then sees(c, r, order) end
        local to = c.aside and c.toSide or lane(r, c)
        local _, _, _, ax, ay = r:at(c.s, 0)
        local _, _, _, bx, by = r:at(c.s + 14 * c.way, 0)
        local want = min(c.cruise, max(4, sqrt(2.8 * 14 / max(0.02, abs(atan2(ax * by - ay * bx, ax * bx + ay * by))))))
        if c.aside then want = min(want, c.slow) end
        local acc, side = clamp(want - c.speed, -4, 2), 0
        if c.aside and c.speed > c.slow + 1 then acc = min(acc, c.slow < 8 and -5.5 or -1.8) end
        local function behind(s2, l2, v2, long, wide)
          local gap = (s2 - c.s) * c.way - long
          if gap > -2 and gap < 70 and abs(l2 - c.l) < (wide or 1.75) then
            local wish = 2.5 + c.speed * 1.2 + max(0, c.speed * (c.speed - v2) / 6)
            acc = min(acc, 2 * (1 - (wish / max(0.5, gap)) ^ 2))
          end
        end
        for j = 1, #order do local o = order[j] if o ~= c and o.s and abs(o.s - c.s) < 75 then
          if o.stand or o.wreck then
            local g = (o.s - c.s) * c.way
            if g > -6 and g < 30 and abs(o.l - to) < 2.3 then
              side = o.l + (to > o.l and 2.4 or -2.4) - to
              if abs(to + side) > r:halfAt(c.s) - 0.6 then side = 0 behind(o.s, o.l, 0, (o.length + c.length) * 0.5) end
            end
          elseif o.edge or o.cross then if abs(o.l) < r:halfAt(c.s) + 1 then behind(o.s, to, 0, 3) end
          elseif o.way == c.way then behind(o.s, o.l, o.speed, (o.length + c.length) * 0.5) end
        end end
        if his.s then
          if his.v * c.way > -1 then behind(his.s, his.l, max(0, his.v * c.way), 4.6)
          else -- he comes towards this one in its lane: it sees that late, brakes and makes room
            local gap = (his.s - c.s) * c.way
            if gap > 0 and gap / (c.speed + abs(his.v)) < 1.8 and abs(his.l - c.l) < 2 then acc = min(acc, -5) side = c.way * 0.8 end
          end
        end
        for _, L in ipairs(lights) do if (clock_ + L.off) % 24 < 9 then
          local g = (L.s - 9 * c.way - c.s) * c.way
          if g > 0 and g < 60 and c.speed ^ 2 / 2 / g < 4 then acc = min(acc, g < 2 and -4 or -(c.speed ^ 2) / 2 / g) end
        end end
        c.speed = clamp(c.speed + clamp(acc, -7, 2) * DT, 0, 40)
        c.s = c.s + c.speed * c.way * DT
        local most = c.aside and min(c.quick, 0.05 + c.speed * 0.28) or 1.5
        c.l = c.l + clamp(to + side - c.l, -most * DT, most * DT)
        if not r:twoWay(c.s) and c.way < 0 then c.gone = true end
      end
      if c.s < 3 or c.s > r.length - 3 then c.gone = true else onRoad(r, c) end
    end
    if c.gone then for j = #list, 1, -1 do if list[j] == c then table.remove(list, j) end end for j = #W.cars, 1, -1 do if W.cars[j] == c then table.remove(W.cars, j) end end end
  end
  for _, L in ipairs(lights) do -- while they wait the others go across
    local t = (clock_ + L.off) % 24
    if t > 2 and t < 7 and his.s and abs(L.s - his.s) < 400 then L.next = (L.next or 0) - DT if L.next <= 0 then
      L.next = 1.2 + dice() * 3
      local way = dice() < 0.5 and 1 or -1
      local c = {key = 'x' .. floor(clock_ * 50) .. way, kind = 'civil', s = L.s - way * 2.2, l = -44 * way, cross = way, speed = 8 + dice() * 4, length = 4.6, width = 1.9, way = 1, lean = 0}
      local real = true -- not where the road itself bends round to where they would come from
      for _, q in ipairs({-44, -25, 25, 44}) do local x, y = r:at(c.s, q) local _, l2 = r:place(x, y) if not l2 or abs(l2 - q) > 3 then real = false end end
      if real then c.x, c.y, c.z = r:at(c.s, c.l) local _, _, _, dx, dy = r:at(c.s, 0) c.dx, c.dy = dy * way, -dx * way list[#list + 1] = c W.cars[#W.cars + 1] = c end
    end end
  end
end

---------------------------------------------------------------------------------------------------
-- The player: an own car on the line of the race, now in front of him, now behind him
---------------------------------------------------------------------------------------------------
local P = {}
local function seat() local m, x, y, z, dx, dy = W.me, P.r:at(P.s, P.l) m.x, m.y, m.z, m.dx, m.dy, m.speed = x, y, z, dx, dy, P.v end
local function player(want)
  local info, r = races.info(), P.r
  if info.track and info.track ~= r and info.phase ~= 'bring' and info.phase ~= 'plan' then local s, l = info.track:place(W.me.x, W.me.y) if s then P.r, P.s, P.l, r = info.track, s, l, info.track end end
  local v = min(want, (roadnet.cornerSpeed(r, routes.raceLine, P.s, P.v, 1.1)))
  P.v = max(0, P.v + (v > P.v and min(7, 745.7 * P.ratio / 1000 * 0.82 / max(P.v, 9), (v - P.v) * 2) or max(-8.5, (v - P.v) * 3)) * DT)
  P.s = min(P.s + P.v * DT, r.length - 2)
  local c, p, to = cars[77], info.pilot, r:raceAt(P.s)
  if c and p and p.l and p.s and (c.x - W.me.x) ^ 2 + (c.y - W.me.y) ^ 2 < 22 ^ 2 and info.way == r then -- past him, not through him
    P.side = P.side or (p.l > 0 and -1 or 1)
    local half = max(0, r:halfAt(P.s) - 1)
    to = clamp(p.l + 2.7 * P.side, -half, half)
    if abs(p.l - P.l) < 2 and p.s > P.s and p.s - P.s < 7 + P.v * 0.3 then P.v = min(P.v, max(0, c.vf - 0.5)) end
  else P.side = nil end
  P.l = P.l + clamp(to - P.l, -3.5 * DT, 3.5 * DT)
  seat()
end

-- the fastest this car could be on this road with nobody there: a line over the whole width, all of the grip, brakes at the last moment. s
local function ideal(r, from, goal, v0, k, ratio)
  local wide = routes.new(graph, pos, radius, 1):route(r.nodes, nil, {r:at(0, 0)})
  for i = 1, #wide.half do wide.own1[i], wide.own2[i] = -wide.half[i], wide.half[i] end
  wide:prepare() wide:polish(90)
  local n, step, v, g = floor((goal - from) / 4), 4, {}, {}
  for i = 0, n do
    local s = from + i * step
    local _, _, _, ax, ay = routes.raceLine(wide, s - 9)
    local _, _, _, bx, by = routes.raceLine(wide, s + 9)
    local bend = abs(atan2(ax * by - ay * bx, ax * bx + ay * by)) / 18
    local x, y, z = wide:at(s, 0)
    local _, _, _, _, soil = nearest(x, y, z)
    g[i] = k.peak * soil * G * (k.abs and 1.03 or 1.15)
    v[i] = min(70, sqrt(g[i] / max(1e-5, bend)))
  end
  for i = n - 1, 0, -1 do v[i] = min(v[i], sqrt(v[i + 1] ^ 2 + 2 * g[i] * 0.85 * step)) end
  local t, now, speeds = 0, min(v0, v[0]), {}
  for i = 1, n do
    local next_ = min(v[i], sqrt(now ^ 2 + 2 * step * min(g[i] * 0.55, 745.7 * ratio / 1000 * 0.82 / max(now, 6) - 0.00045 * now ^ 2)))
    t = t + step / max(1, (now + next_) / 2)
    now = next_
    speeds[i] = now
  end
  return t, speeds
end

---------------------------------------------------------------------------------------------------
-- Touching: the car as three discs one behind the other, the others as well
---------------------------------------------------------------------------------------------------
local function touch(c, list, out)
  local fx, fy, w = sin(c.h), cos(c.h), c.width / 2
  for i = 1, #list do
    local o = list[i]
    local rx, ry = o.x - c.x, o.y - c.y
    if rx * rx + ry * ry < 36 then
      local ow = o.width / 2
      local best, px, py, nx, ny = 0
      for a = -1, 1 do for b = -1, 1 do
        local ax, ay = c.x + fx * a * (c.length / 2 - w), c.y + fy * a * (c.length / 2 - w)
        local dx, dy = ax - o.x - o.dx * b * (o.length / 2 - ow), ay - o.y - o.dy * b * (o.length / 2 - ow)
        local d = max(0.01, sqrt(dx * dx + dy * dy))
        if w + ow - d > best then best, nx, ny = w + ow - d, dx / d, dy / d px, py = ax - nx * w, ay - ny * w end
      end end
      if best > 0.02 then
        local ovx, ovy = o.vx or o.dx * o.speed, o.vy or o.dy * o.speed
        local sx, sy = sin(c.h), cos(c.h)
        local vx, vy = sx * c.vf + sy * c.vr, sy * c.vf - sx * c.vr
        local blow = c:push(px, py, nx, ny, best * 0.6, ovx, ovy, 0.5)
        if o.player then out.player = max(out.player or 0, blow) elseif not o.touched or blow > 3 and (o.touchedAt or 0) < clock_ - 1 then out.touches, o.touched = out.touches + 1, true if blow > 5 then out.hard = out.hard + 1 end
          if LOG then print(string.format('    TOUCH %s at %.0f km/h, he %.0f km/h, blow %.0f km/h, l %.1f his l %.1f', o.cross and 'crossing' or o.edge and 'from the side' or o.stand and 'standing' or o.wreck and 'wreck' or o.way > 0 and 'same way' or 'oncoming', o.speed * 3.6, c.vf * 3.6, blow * 3.6, races.info().pilot.l or 0, o.l or 0)) end end
        o.touchedAt = clock_
        if blow > 0.5 and not o.player then
          if not o.vx then o.vx, o.vy = ovx, ovy end
          o.vx, o.vy = o.vx - nx * blow * 0.55, o.vy - ny * blow * 0.55
          if blow > 4 then o.wreck, o.stand = o.wreck or 0, nil elseif not o.wreck then o.vx, o.vy = nil, nil o.speed = max(0, o.speed - blow * 0.5) end
        end
        if blow > 0.5 or c.vf < 2 then o.x, o.y = o.x - nx * best * 0.4, o.y - ny * best * 0.4 end
        if blow > 16 then c.broken = true end
      end
    end
  end
  local wall = 0
  gather(c.x, c.y, 8)
  for i = 1, #around do
    local t = around[i]
    for a = -1, 1 do
      local ax, ay = c.x + fx * a * (c.length / 2 - w), c.y + fy * a * (c.length / 2 - w)
      local ex, ey = t[3] - t[1], t[4] - t[2]
      local k = clamp(((ax - t[1]) * ex + (ay - t[2]) * ey) / max(1e-6, ex * ex + ey * ey), 0, 1)
      local dx, dy = ax - t[1] - ex * k, ay - t[2] - ey * k
      local d = max(0.01, sqrt(dx * dx + dy * dy))
      if d < w + t[5] then wall = max(wall, c:push(ax - dx / d * w, ay - dy / d * w, dx / d, dy / d, w + t[5] - d)) out.leans = true end
    end
  end
  if wall > 1 then
    if (c.wallAt or -9) < clock_ - 1 then out.walls = out.walls + 1 if wall > 6 then out.crashes = out.crashes + 1 end if LOG then print(string.format('    WALL blow %.0f km/h, he %.0f km/h, l %.1f half %.1f', wall * 3.6, c.vf * 3.6, races.info().pilot.l or 0, races.info().way:halfAt(races.info().pilot.s or 0))) end end
    c.wallAt = clock_
    if wall > 13 then c.broken, out.dead = true, true end
  end
end

---------------------------------------------------------------------------------------------------
-- One race
---------------------------------------------------------------------------------------------------
local function pickRoad()
  for _ = 1, 600 do
    local e = links[1 + floor(dice() * #links)]
    if radius[e[1]] >= 3 and radius[e[2]] >= 3 and e[3] >= 0.9 then
      local n1, n2 = e[1], e[2]
      if not e[6] and dice() < 0.5 then n1, n2 = n2, n1 end
      local p, q = pos[n1], pos[n2]
      local d = sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2)
      local net = routes.new(graph, pos, radius, 1)
      local look = net:search(p.x, p.y, (q.x - p.x) / d, (q.y - p.y) / d, n1, n2, 4500)
      if look and d > 5 then
        look:more()
        local node = look:ahead(4500)
        if node and look.dist[node] > 2400 then local r = net:route((look:nodes(node)), nil, look.from) r:polish(90) return r end
      end
    end
  end
end
local worked, frames = 0, 0
POSTS_ = tonumber(env_('POSTS'))
core_camera = {getPosition = function() return eyes.at end, getForward = function() return eyes.to end}
local function frame(want, civ, his)
  W.time = W.time + DT
  player(want)
  if civ then moveAll(P.r0, civ, his) end
  local c = cars[77]
  if c then
    local a, b, _, over, soil = nearest(c.x, c.y, c.z)
    c.mu = over > 0.8 and 0.6 or soil
    -- one side on the grass: the side on the road brakes harder, and that turns the car
    c.split = 0
    if over > 0.05 and over < 1.6 and a then
      local A, B = pos[a], pos[b] local ex, ey = B.x - A.x, B.y - A.y
      local side = (c.x - A.x) * ey - (c.y - A.y) * ex if ex * sin(c.h) + ey * cos(c.h) < 0 then side = -side end -- + = the grass is on its right
      c.split = side > 0 and 1 or -1
    end
    local info = races.info()
    -- POSTS=0.15: so many of the places beside the road have a post or a rail close to the edge, as he finds them in the game. Without it the sides are empty
    if POSTS_ and info.way and not rawget(info.way, 'posts') then
      local way, learn = info.way, info.way.learn
      way.posts = true
      local function chance(i, k) local x = sin(i * 12.9898 + k * 78.233) * 43758.5453 return x - floor(x) end
      way.learn = function(r, i, side, v) return learn(r, i, side, chance(i, side) < POSTS_ and -0.6 * chance(i, side + 5) or v) end
    end
    if info.way and info.pilot and info.pilot.s then
      local _, _, z1, dx, dy = info.way:at(info.pilot.s - 4, 0) local _, _, z2 = info.way:at(info.pilot.s + 4, 0)
      c.z, c.slope = (z1 + z2) / 2, clamp((z2 - z1) / 8, -0.2, 0.2) * (sin(c.h) * dx + cos(c.h) * dy)
    end
    if over > 0.8 and ditch(c.x, c.y) > 0.3 then c.vf, c.vr = c.vf * (1 - 0.9 * DT), c.vr * (1 - 0.9 * DT) end
    c:step()
    local o = map.objects[77] or {pos = vec3(), vel = vec3(), dirVec = vec3()}
    map.objects[77] = o
    local sx, sy = sin(c.h), cos(c.h)
    o.pos:set(c.x, c.y, c.z) o.dirVec:set(sx, sy, 0) o.vel:set(sx * c.vf + sy * c.vr, sy * c.vf - sx * c.vr, 0) o.damage = c.damage
  end
  for i = 1, #told do beamforspeed_races = races assert(loadstring(told[i]))() told[i] = nil end
  local t = os.clock()
  -- the eyes of the player. NONET=1: they are everywhere, so nothing is ever put back or sent away
  local sees = env_('NONET') and c or W.me
  eyes.at, eyes.to = eyes.at or vec3(), eyes.to or vec3()
  eyes.at:set(sees.x, sees.y, (W.me.z or 0) + 1.5) eyes.to:set(W.me.dx, W.me.dy, 0)
  races.update(W, DT)
  worked, frames = worked + os.clock() - t, frames + 1
  return cars[77]
end
local carKinds, raceKinds = env_('CARS') == 'new' and {'street', 'race', 'race'} or {'toy', 'toyrwd', 'full'}, {'sprint', 'lead', 'tail'}
FOOT = {}
local function race(n, base)
  seed = base * 1000 + n * 7919
  for _ = 1, 5 do dice() end
  local r = pickRoad()
  if env_('STOCK') then KINDS.street.stock, KINDS.race.stock = tonumber(env_('STOCK')), tonumber(env_('STOCK')) * 1.1 end -- his hp per tonne
  kindOf = env_('CAR') or carKinds[1 + (n + base) % 3]
  local kind = env_('KIND') or raceKinds[1 + floor(n / 2) % 3]
  style, hisRatio = env_('STYLE') or (n % 2 == 0 and 'wild' or 'calm'), floor(190 + dice() * 130)
  P.ratio = (tonumber(env_('MINE') or 190)) + dice() * (tonumber(env_('SPREAD') or 260)) -- MINE: hp per tonne of the player's car at least
  races.stop()
  cars, map.objects, W.cars, told, W.time, clock_ = {}, {}, {rival}, {}, 0, dice() * 24
  assert(races.start(services))
  for _ = 1, 6 * 50 do races.update({me = {}}, DT) end
  local v = 14
  P.r, P.r0, P.s, P.l, P.v, P.side = r, r, 30, 1.5, v, nil
  W.me = {id = 5, length = 4.5, width = 1.85, damage = 0, slide = 0, air = false, ratio = P.ratio}
  seat()
  local s = 50
  rival.speed = v
  local old = rules.choose
  rules.choose = function() return kind end
  local begun, civ, his = false, nil, {}
  for i = 1, 25 * 50 do
    if not cars[77] then s = s + v * DT rival.x, rival.y, rival.z, rival.dx, rival.dy = r:at(s, 1.5) if i == 60 then races.action() end end
    if i > 60 and i % 100 == 0 and races.info().phase == 'none' then races.action() end
    frame(v, civ, his)
    if races.info().phase == 'race' then begun = true break end
  end
  rules.choose = old
  if not begun then return {n = n, none = true} end
  local update = rules.update
  rules.update = function(q, st, dt) q.time = q.time + dt q.gap = st.gap end -- how it ends is for races_test.lua, here he drives on
  local info = races.info()
  local way = info.track
  P.r0 = way
  local c = cars[77]
  local from = info.pilot.s
  local goal = way.goalS or way.length - 120
  goal = min(goal, from + 3500)
  civ = populate(way, from)
  for _, o in ipairs(civ) do W.cars[#W.cars + 1] = o end
  local x = {n = n, kind = kind, style = style, car = kindOf, t = 0, metres = 0, slow = 0, still = 0, off = 0, touches = 0, hard = 0, walls = 0, crashes = 0, back = 0, worst = 0, passed = 0, held = 0, beside = 0, spins = 0, player = 0}
  local v0 = c.vf
  local _, best = ideal(way, from, goal, v0, c.kind, (c.kind.stock or 130) * (c.P.tune.power or 1))
  x.lost = {}
  local meObj = {player = true, x = 0, y = 0, dx = 0, dy = 1, speed = 0, length = 4.5, width = 1.85}
  local list, stillNow, px, py, spun = {}, 0, c.x, c.y, false
  local swing = dice() * 6
  repeat
    x.t = x.t + DT
    info = races.info()
    local p = info.pilot
    if not p or info.phase ~= 'race' then x.why = 'the race broke off' break end
    -- the player: sprint = now in front, now behind. lead = in front of him. tail = behind him
    local gap = info.state and info.state.gap or 0
    local wish = kind == 'sprint' and 70 * sin(x.t * 0.1 + swing) or kind == 'lead' and 70 or -30
    his.s, his.l = way:place(c.x, c.y, his.s, his.s and 120)
    if not his.s then his.s, his.l = way:place(c.x, c.y) end
    his.v = c.vf
    if his.s then local _, _, _, dx, dy = way:at(his.s, 0) his.v = c.vf * (sin(c.h) * dx + cos(c.h) * dy) end
    -- in front the player drives a race of an own and does not stop because he does
    frame(clamp(max(c.vf, gap > -8 and wish > 0 and 18 or 0) + (wish - gap) * 0.3, gap > -8 and gap < 60 and 16 or 0, 90), civ, his)
    local cc = cars[77]
    if not cc then x.why = 'his car is gone' break end
    for i = #list, 1, -1 do list[i] = nil end
    for i = 1, #civ do list[i] = civ[i] end
    meObj.x, meObj.y, meObj.dx, meObj.dy, meObj.speed = W.me.x, W.me.y, W.me.dx, W.me.dy, W.me.speed
    if gap > 0 then list[#list + 1] = meObj end
    local hard = x.hard + x.crashes
    touch(c, list, x)
    if x.hard + x.crashes > hard and env_('CRASH') and x.tale then for _, t in ipairs(x.tale) do print(t) end x.tale = nil end -- CRASH=1: the last seconds before every crash
    if x.hard + x.crashes > hard and LOG then print(string.format('      race %d t %.1f at %.0f, %.0f (s %.0f)', n, x.t, c.x, c.y, p.s or -1)) end
    info = races.info() p = info.pilot
    if not p then break end
    x.metres = x.metres + sqrt((c.x - px) ^ 2 + (c.y - py) ^ 2) px, py = c.x, c.y
    if c.vf < 10 / 3.6 then x.slow = x.slow + DT stillNow = stillNow + DT x.still = max(x.still, stillNow) else stillNow = 0 end
    if c.vf < -0.5 then x.back = x.back + DT end
    local _, _, _, over = nearest(c.x, c.y)
    if p.l and p.s and info.way then over = min(over, abs(p.l) - info.way:halfAt(p.s)) end
    if over > 0.3 then x.off = x.off + DT end
    x.worst = max(x.worst, abs(p.off or 0))
    if abs(p.off or 0) > 1.5 then x.beside = x.beside + DT end
    local fast = his.s and best[floor((his.s - from) / 4)]
    local f = env_('WHY') and c.env.WHYF if f and (p.cmd.speed or 0) > c.vf + 2 and c.bp < 0.03 and c.eng < 0.8 and c.vf > 10 and floor(x.t * 50) % 10 == 0 then print(string.format('WHY v %.0f want %.0f eng %.2f | follow %.2f foot %.2f room %.2f | full %.1f room %.1f holds %.1f watts %.0f grip %.2f needs %.2f able %.2f', c.vf * 3.6, p.cmd.speed * 3.6, c.eng, f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8], c.P.state().needs or 0, c.P.state().able or 0)) end
    if c.vf > 17 and p.off then local o_ = abs(p.off) TRK = TRK or {0, 0, 0, 0} TRK[1], TRK[2], TRK[3], TRK[4] = TRK[1] + DT, TRK[2] + DT * o_, TRK[3] + (o_ > 1 and DT or 0), TRK[4] + (p.why == 'verge' and DT or 0) end
    if fast then -- by what his feet do: k = lost with ... in seconds of the race
      local want = p.cmd.speed or 0
      local k = c.bp > 0.03 and (want > c.vf + 4 and 'brakes_early' or 'brakes') or c.eng < 0.1 and (want > c.vf + 3 and 'rolls_free' or 'rolls') or want > c.vf + 2 and (c.eng < 0.9 and 'half_gas' or 'full_gas') or 'at_limit'
      if p.why == 'traffic' then k = 'traffic_' .. k end
      PEDAL[k] = PEDAL[k] or {0, 0} PEDAL[k][1], PEDAL[k][2] = PEDAL[k][1] + DT, PEDAL[k][2] + DT * (1 - clamp(c.vf / fast, 0, 1.2))
    end
    if fast then x.lost[p.why or '-'] = (x.lost[p.why or '-'] or 0) + DT * (1 - clamp(c.vf / fast, 0, 1.2)) end
    if fast and p.why == 'traffic' and p.plan.by then -- what holds him: who is it, and was the other side free?
      local by, near = p.plan.by, 999
      for _, o in ipairs(civ) do if (o.way == -1 or o.wreck) and o.s and o.s > his.s and o.s - his.s < 400 and (o.l or 9) < 1.2 and not o.edge and not o.cross then near = min(near, (o.s - his.s) / max(8, c.vf + 6 + abs(o.speed or 0))) end end
      local _, vr = 0, 0 if info.way.vergeAt then _, vr = info.way:vergeAt(by.s) end
      local see = (p.plan.seen or 0) - p.s
      local k = 'why_' .. (by.who.player and 'player' or by.v < -1.5 and 'oncoming' or by.crossing and 'crossing' or by.v < 2 and 'standing' or 'moving') .. (near > 5 and '_free' or '_busy') .. (see < 90 and '_blind' or '') .. (vr > 0 and '_verge' or '')
      x.lost[k] = (x.lost[k] or 0) + DT * (1 - clamp(c.vf / fast, 0, 1.2))
    end
    if p.why == 'traffic' then x.held = x.held + DT end
    if his.s and info.way == way and c.vf > 8 then -- how much of the tyres he uses in a bend, and how far from its inner edge he passes the middle of it
      local _, _, _, ax, ay = way:at(his.s - 9, 0)
      local _, _, _, bx, by = way:at(his.s + 9, 0)
      local bend = atan2(ax * by - ay * bx, ax * bx + ay * by) / 18 -- + = to the left
      if abs(bend) > 0.008 then
        x.bendT, x.bendV, x.bendG = (x.bendT or 0) + DT, (x.bendV or 0) + DT * c.vf, (x.bendG or 0) + DT * abs(c.ay or 0) / G
        if p.why == 'bend' then x.limT, x.limG = (x.limT or 0) + DT, (x.limG or 0) + DT * abs(c.ay or 0) / G / (c.kind.peak * c.mu) end
        x.near = min(x.near or 99, way:halfAt(his.s) + his.l * (bend > 0 and 1 or -1) - 0.93)
      elseif x.near then x.apexN, x.apexM, x.near = (x.apexN or 0) + 1, (x.apexM or 0) + x.near, nil end
    end
    -- the feet: how often he steps on the brake, how many of those are only a tap, how long he brakes, and how often he goes from one pedal straight to the other
    if c.bp > 0.06 and not x.press and c.vf > 6 then x.press, x.pressAt, x.top = true, x.t, c.bp x.presses = (x.presses or 0) + 1 if x.t - (x.letGo or -9) < 1 then x.again = (x.again or 0) + 1 end
    elseif x.press and c.bp < 0.03 then x.press, x.letGo = nil, x.t if x.t - x.pressAt < 0.6 then x.taps = (x.taps or 0) + 1 end end
    -- swerves: pushes to one side and then to the other that the bends of his line do not ask for, m/s2 smoothed over 0.15 s. jerk: how fast the sideways push changes
    if p.s and c.vf > 8 then
      local raw_ = c.ay or 0
      x.side = (x.side or raw_) + (raw_ - (x.side or raw_)) * DT / 0.15
      x.sideWas = x.sideWas or x.side
      if c.vf > 8 then -- off the gas and not on the brakes, though nobody told him to be slower than he is; and how often he lets go of it
        local g = c.gasNow or 0
        if g < 0.4 and (c.brakeNow or 0) < 0.03 and (c.gear or 0) <= 0 then x.coast = (x.coast or 0) + DT end
        if g > 0.8 then x.full = true elseif g < 0.4 and x.full then x.full, x.lifts = false, (x.lifts or 0) + 1 end
      end
      do -- the wheel to and fro: what is faster than about 0.6 s in how he turns. A player sees more than 6 degrees/s of it
        local q = x.yaws or {n = 0, sum = 0} x.yaws = q
        q.n = q.n + 1 local i = q.n % 30 q.sum = q.sum - (q[i] or 0) + c.r q[i] = c.r
        if q.n > 30 and c.vf > 8 then
          local e = (q[(q.n - 15) % 30] - q.sum / 30) * 57.3
          q.e = (q.e or 0) + (e * e - (q.e or 0)) * 0.03
          x.wagT = (x.wagT or 0) + DT if q.e > 36 then x.wag = (x.wag or 0) + DT end x.wagSum = (x.wagSum or 0) + e * e * DT
        end
      end
      x.jerk, x.jerkT = (x.jerk or 0) + abs(x.side - x.sideWas), (x.jerkT or 0) + DT
      x.sideWas = x.side
      x.calm = (x.calm or x.side) + (x.side - (x.calm or x.side)) * DT / 1.2
      local d_ = x.side - x.calm
      if d_ > 2 and x.swung ~= 1 then if x.swung and x.t - x.swungAt < 1.5 then x.swerves = (x.swerves or 0) + 1 end x.swung, x.swungAt = 1, x.t
      elseif d_ < -2 and x.swung ~= -1 then if x.swung and x.t - x.swungAt < 1.5 then x.swerves = (x.swerves or 0) + 1 end x.swung, x.swungAt = -1, x.t end
    end
    if env_('LAGS') and p.cmd and p.cmd.x then -- what he is asked for at the wheel, and what the car does some time later
      local fx, fy = sin(c.h), cos(c.h)
      local rx, ry = p.cmd.x - c.x, p.cmd.y - c.y
      local len = max(4, sqrt(rx * rx + ry * ry))
      x.asks, x.does = x.asks or {}, x.does or {}
      local turn = x.hWas and (c.h - x.hWas + math.pi) % (2 * math.pi) - math.pi or 0
      x.hWas = c.h
      x.asks[#x.asks + 1], x.does[#x.does + 1] = 2 * (rx * fy - ry * fx) / len / len * c.vf * c.vf, c.vf > 20 and turn / DT * c.vf or false
    end
    if c.bp > 0.06 and c.vf > 6 then x.brakeT = (x.brakeT or 0) + DT if x.press then local w = p.why or '-' FOOT[w] = (FOOT[w] or 0) + DT end end
    -- a gap: somebody comes towards him and is beside somebody he follows or stands behind within 3 s
    local sl = abs(atan2(c.vr, max(3, c.vf)))
    if sl > 0.6 and c.vf > 5 then if not spun then x.spins = x.spins + 1 end spun = true elseif sl < 0.1 then spun = false end
    if his.s then for _, o in ipairs(civ) do if o.way == 1 and not o.edge and not o.cross and not o.wreck then
      local before, now = o.rel, o.s - his.s
      if before and before > 0 and now <= 0 and now > -5 then x.overtook = (x.overtook or 0) + 1 end
      if before and before < 0 and now >= 0 and now < 5 then x.passed = x.passed + 1 end
      o.rel = now
    end end end
    if floor(x.t / DT + 0.5) % floor((tonumber(env_('TS') or 0.5)) / DT + 0.5) == 0 and (env_('CRASH') or x.t >= tonumber(env_('T0') or 9999) and x.t <= tonumber(env_('T1') or 9999)) then
      local by, near = p.plan.by, ''
      for _, o in ipairs(civ) do local d = o.s - (his.s or 0) if d > -12 and d < 160 and abs(o.l or 99) < 25 then near = near .. string.format(' %s%.0f/%.1f/%.0f', o.wreck and 'w' or o.edge and 'e' or o.cross and 'x' or '', d, o.l, o.speed * (o.way or 1) * 3.6) end end
      local vl, vr = 0, 0 if info.way.vergeAt then vl, vr = info.way:vergeAt((p.s or 0) + 8) end
      x.tale = x.tale or {}
      local print = env_('CRASH') and function(t) table.insert(x.tale, t) if #x.tale > tonumber(env_("TALE") or 14) then table.remove(x.tale, 1) end end or print
      print(string.format('  %5.1f s %.0f l %.1f half %.1f v%.0f/%.0f %3.0f km/h wants %3.0f %-8s %-22s q %.1f shift %.1f off %.1f plan %s cap %s by %s | st %.2f thr %.2f brk %.2f slide %.2f grip %.2f |%s', x.t, p.s or -1, p.l or 0, info.way:halfAt(p.s or 0), vl, vr, c.vf * 3.6, (p.cmd.speed or 0) * 3.6, p.why or '-', c.drv.doing, info.way:raceAt(p.s or 0), p.shift, p.off or 0,
        p.plan.n > 0 and string.format('%.1f>%.1f>%.1f', p.plan.O[2] or 0, p.plan.O[6] or 0, p.plan.O[12] or 0) or '-', p.plan.cap and string.format('%.0f', p.plan.cap * 3.6) or '-', by and string.format('%.0f/%.1f/%.0f', by.s - p.s, by.l, by.v * 3.6) or '-', c.st, c.eng, c.bp, atan2(c.vr, max(3, c.vf)), info.his.grip or 0, (env_('DBG') and string.format(' ay %.1f yaw %.2f d %.2f %s', c.ay or 0, c.r * c.vf, c.d, c.env.beamforspeed_racer.dbg or '') or '') .. near))
    end
    if his.s and his.s >= goal then x.done = true end
    if c.broken then x.why = 'broken' break end
  until x.done or x.t > 300
  x.tuned = c.tuned
  x.power = (c.kind.stock or 130) * (c.P.tune.power or 1) / P.ratio
  x.km = max(0.01, (his.s or from) - from) / 1000
  do -- what his own plan would give, driven without a mistake: PLANNED
    local st, pt, pv, ps, r_ = {corner = 0.83, brakes = 0.67}, 0, v0, from, (c.kind.stock or 130) * (c.P.tune.power or 1)
    local to, speeds_ = min(goal, his.s or goal), {}
    while ps < to do
      local g_ = (c.kind.told or 1)
      local want = min(83, (lib('racePilot').cornerSpeed(way, ps, pv, g_ * st.corner, g_ * st.brakes)), way:crestSpeed(ps, pv))
      local free = sqrt(pv * pv + 8 * min(g_ * G * 0.55, 745.7 * r_ / 1000 * 0.82 / max(pv, 6) - 0.00045 * pv * pv))
      local nx = max(5, min(want, free))
      pt, ps, pv = pt + 8 / (pv + nx), ps + 4, nx
      speeds_[#speeds_ + 1] = {ps, nx}
    end
    PLANNED = (PLANNED or 0) + pt
    if env_('VS') then VSP = speeds_ end
  end
  x.ideal = ideal(way, from, max(from + 50, min(goal, his.s or goal)), v0, c.kind, (c.kind.stock or 130) * (c.P.tune.power or 1))
  x.puts = c.puts or 0
  rules.update = update
  races.stop()
  return x
end

---------------------------------------------------------------------------------------------------
-- Rivals with a name: called, brought, raced and sent home again. race_challenge_test.lua
---------------------------------------------------------------------------------------------------
if CHALLENGE then
  local rivals = lib('rivals')
  local spawned, deleted, paid = 0, 0, 0
  core_vehicles = {spawnNewVehicle = function(model, q)
    spawned = spawned + 1
    local d = q.rot * vec3(0, 1, 0)
    newCar(77, q.pos.x, q.pos.y, q.pos.z, atan2(d.x, d.y), 0)
    local c = cars[77]
    c.getID = function() return 77 end
    c.delete = function() deleted = deleted + 1 cars[77], map.objects[77] = nil, nil end
    return c
  end}
  services.earn = function(n) paid = paid + n end
  traffic.giveBack = function() return 'r9' end
  local asks = 0 -- far away, or he has driven off after a while: here nobody drives him then
  traffic.reclaim = function() local c = cars[77] asks = asks + 1 return not c or (c.x - W.me.x) ^ 2 + (c.y - W.me.y) ^ 2 > 200 ^ 2 or asks % 20 == 0 end
  traffic.spot = function(q)
    for _ = 1, 400 do
      local e = links[1 + floor(dice() * #links)]
      local a, b = e[1], e[2]
      if not e[6] and dice() < 0.5 then a, b = b, a end
      local x, y, z = (pos[a].x + pos[b].x) / 2, (pos[a].y + pos[b].y) / 2, (pos[a].z + pos[b].z) / 2
      local d = sqrt((x - q.near.x) ^ 2 + (y - q.near.y) ^ 2)
      if d >= q.min and d <= q.max and radius[a] >= 3 and radius[b] >= 3 then
        local len = sqrt((pos[b].x - pos[a].x) ^ 2 + (pos[b].y - pos[a].y) ^ 2)
        return x, y, z, (pos[b].x - pos[a].x) / len, (pos[b].y - pos[a].y) / len
      end
    end
  end
  local function setOut(n) -- the player drives along a road
    seed = 5000 + n * 7919
    for _ = 1, 5 do dice() end
    races.stop()
    local r = pickRoad()
    cars, map.objects, W.cars, told, W.time, clock_ = {}, {}, {}, {}, 0, 0
    P.ratio, P.r, P.r0, P.s, P.l, P.v, P.side = 330, r, r, 400, 1.5, 14, nil
    W.me = {id = 5, length = 4.5, width = 1.85, damage = 0, slide = 0, air = false, ratio = P.ratio}
    W.chase = {on = false}
    seat()
    assert(races.start(services))
    kindOf = 'full'
    for _ = 1, 10 do frame(14) end
  end
  local hud = {}
  for n, p in ipairs(rivals.LIST) do
    setOut(n)
    local before, money = spawned, paid
    local ok, why = races.challenge({id = p.id, name = p.name, model = p.car[1], config = p.car[2], kind = p.kind, skill = p.skill, style = p.style, prize = p.stake})
    local again = races.challenge({id = 'x', model = 'bx'})
    local came, begun, over, t, kind, shown, prize, text
    for i = 1, 400 * 50 do
      t = i * DT
      local info = races.info()
      local c = cars[77]
      local gap = info.state and info.state.gap or 0
      -- slow until he is there; then the odd ones win and the even ones lose
      local go = not begun and (n % 3 == 0 and not came and 0 or 13) or c and (n % 2 == 1 and max(c.vf, 14) + (40 - gap) * 0.3 or min(c.vf - 1, 30) + (-60 - gap) * 0.2) or 13
      frame(max(info.phase == 'race' and 6 or 0, go))
      if c then touch(c, {}, {touches = 0, hard = 0, walls = 0, crashes = 0}) end
      hud.race, hud.prompt = nil, nil
      races.fields(hud)
      if info.phase == 'bring' and hud.prompt then text = hud.prompt.text end
      if hud.race and hud.race.prize then prize = hud.race.prize end
      if info.phase == 'plan' and not came then came = t end
      if LOG and info.phase == 'bring' and c and i % 200 == 0 and info.pilot.s then print(string.format('  %3.0f s apart %.0f, he %.0f km/h wants %.0f %s %s, s %.0f of %.0f, player %.0f km/h, same way %.1f', t, info.state.apart or -1, c.vf * 3.6, (info.pilot.cmd.speed or 0) * 3.6, info.pilot.why or '-', c.drv.doing, info.pilot.s, info.way.length, W.me.speed * 3.6, sin(c.h) * W.me.dx + cos(c.h) * W.me.dy)) end
      if info.phase == 'race' and not begun then begun, kind = t, info.kind end
      over = over or races.outcome()
      if over then break end
    end
    local page = races.result()
    for _ = 1, 60 * 50 do frame(25) if deleted == spawned then break end end
    check(ok == true and again == false and spawned == before + 1 and came and begun and over and over.id == p.id and (over.how == 'won' or over.how == 'lost') and races.outcome() == nil and paid == money and page and (over.how ~= 'won' or page.money == p.stake) and prize == p.stake and deleted == spawned,
      string.format('%s: called %s, one car %s, there after %s s, %s (wanted %s) after %s s, %s after %.0f s "%s", $%s on the page, nothing paid %s, gone afterwards %s, "%s"', p.id, tostring(ok and true or why), tostring(spawned == before + 1), came and floor(came) or 'never', tostring(kind), p.kind,
        begun and floor(begun) or 'never', over and over.how or 'nothing', t, page and page.why or '-', page and page.money or '-', tostring(paid == money), tostring(deleted == spawned), text or '-'))
  end
  -- every other way it can end tells it once
  local function ending(name, want, at, act)
    setOut(30)
    if setOutThen then setOutThen() end
    races.challenge({id = 'quill', name = 'Mara Quill', model = 'bx', config = 'street_tuned_M', kind = 'sprint', skill = 0.5, style = 'clean', prize = 600})
    local over, done
    for _ = 1, 220 * 50 do
      frame(races.info().phase == 'race' and 16 or 13)
      if races.info().phase == at and not done then done = true act() end
      over = races.outcome()
      if over then break end
    end
    check(over and over.id == 'quill' and over.how == want and races.outcome() == nil, string.format('%s: %s', name, over and over.how or 'nothing'))
    W.chase = {on = false}
  end
  ending('busted in the race', 'lost', 'race', function() races.onBusted() end)
  ending('the player resets the car', 'lost', 'race', function() races.onVehicleResetted(5) end)
  ending('the player gets out in the race', 'lost', 'race', function() races.update({me = {}}, DT) end)
  ending('the police come before he is there', 'off', 'bring', function() W.chase = {on = true, heat = 2} end)
  ending('the player gets out before he is there', 'off', 'bring', function() races.update({me = {}}, DT) end)
  local real = traffic.spot
  local road_ = map.findClosestRoad
  traffic.spot = function() end
  setOutThen = function() map.findClosestRoad = function() end end
  ending('no road for him', 'off', 'none', nop)
  traffic.spot, map.findClosestRoad, setOutThen = real, road_, nil
  W.chase = {on = true}
  setOut(31)
  W.chase = {on = true} frame(13)
  check(races.challenge({id = 'quill', model = 'bx'}) == false, 'not with the police behind you')
  W.chase = {on = false} frame(13)
  races.challenge({id = 'quill', name = 'Mara Quill', model = 'bx', kind = 'sprint'})
  for _ = 1, 1500 do frame(13) if cars[77] then break end end
  races.stop()
  check(cars[77] == nil and races.outcome() == nil, 'the mode stops: his car is gone, nothing more is told')
  if #problems > 0 then check(false, 'the log is clean: ' .. problems[1]) end
  print(string.format('%d ok, %d failed', good, bad))
  return
end

local base, wanted, only = tonumber(env_('SEED') or 1), tonumber(env_('RUNS') or 5), tonumber(env_('ONLY') or 0)
print(string.format('Rivals on the roads of east_coast_usa: MOD %s, seed %d, %g cars per km', MOD, base, DENS))
PEDALOUT = function() local l, t = {}, 0 for k, v in pairs(PEDAL) do l[#l + 1] = k t = t + v[1] end table.sort(l, function(a, b) return PEDAL[a][2] > PEDAL[b][2] end) for i, k in ipairs(l) do l[i] = string.format('pedal_%s_t %.1f pedal_%s_lost %.1f', k, PEDAL[k][1], k, PEDAL[k][2]) end return table.concat(l, ' ') end
local LOST, BENDS = {}, {bendT = 0, bendV = 0, bendG = 0, limT = 0, limG = 0, apexN = 0, apexM = 0, power = 0}
local A = {races = 0, done = 0, stuck = 0, crawled = 0, t = 0, ideal = 0, km = 0, slow = 0, off = 0, touches = 0, hard = 0, walls = 0, crashes = 0, back = 0, passed = 0, held = 0, beside = 0, spins = 0, worst = 0, dead = 0, puts = 0, long = 0}
for n = only > 0 and only or 1, only > 0 and only or wanted do
  local x = race(n, base)
  if x.none then print('  ' .. n .. ' did not start') else
    print(string.format('  %2d %-6s %-4s %-6s %4.1f km %4.0f s avg %3.0f best %3.0f km/h = %2.0f%% | below 10 km/h %4.1f s (at once %4.1f) back %3.1f off %3.1f | cars %d hard %d walls %d hard %d | held %2.0f%% beside %2.0f%% (%.1f m) passed %d spins %d puts %d %s', n, x.kind, x.style, x.car, x.km, x.t, x.km * 3600 / x.t, x.km * 3600 / x.ideal, 100 * x.ideal / x.t,
      x.slow, x.still, x.back, x.off, x.touches, x.hard, x.walls, x.crashes, 100 * x.held / x.t, 100 * x.beside / x.t, x.worst, x.passed, x.spins, x.puts, x.done and '' or x.why or 'NOT FINISHED'))
    A.races = A.races + 1
    if x.asks then
      LAGSUM = LAGSUM or {}
      for lag = 0, 40, 5 do local S = LAGSUM[lag] or {0, 0, 0} LAGSUM[lag] = S
        for i = 1, #x.asks - lag do local a, b = x.asks[i], x.does[i + lag] if b and abs(a) < 12 then S[1], S[2], S[3] = S[1] + a * b, S[2] + a * a, S[3] + b * b end end end
    end
    A.done = A.done + (x.done and 1 or 0)
    for _, k in ipairs({'swerves', 'jerk', 'jerkT', 'wag', 'wagT', 'wagSum', 'coast', 'lifts'}) do A[k] = (A[k] or 0) + (x[k] or 0) end
    if x.still > 4 then A.stuck = A.stuck + 1 end
    if x.still > 10 then A.long = A.long + 1 end
    if x.slow > 4 or not x.done then A.crawled = A.crawled + 1 end
    if x.dead or x.why == 'broken' then A.dead = A.dead + 1 end
    for _, k in ipairs({'t', 'ideal', 'km', 'slow', 'off', 'touches', 'hard', 'walls', 'crashes', 'back', 'passed', 'held', 'beside', 'spins', 'puts'}) do A[k] = A[k] + x[k] end for _, k in ipairs({"presses", "taps", "again", "brakeT", "overtook"}) do A[k] = (A[k] or 0) + (x[k] or 0) end
    A.worst = max(A.worst, x.worst)
    for k in pairs(BENDS) do BENDS[k] = BENDS[k] + (x[k] or 0) end
    for k, v in pairs(x.lost) do LOST[k] = (LOST[k] or 0) + v end
  end
  if #problems > 0 then print('LOG ' .. problems[1]) break end
end
if LAGSUM then for lag = 0, 40, 5 do local S = LAGSUM[lag] print(string.format('LAG %.1f s: correlation %.2f strength %.2f', lag * DT, S[1] / sqrt(max(1e-9, S[2] * S[3])), S[1] / max(1e-9, S[2]))) end end
local lost = ''
for k, v in pairs(BENDS) do lost = lost .. string.format(' %s %.2f', k, v) end
for _, k in ipairs({"presses", "taps", "again", "brakeT", "overtook", "swerves", "jerk", "jerkT", "wag", "wagT", "wagSum", "coast", "lifts"}) do lost = lost .. string.format(' %s %.1f', k, A[k] or 0) end for k, v in pairs(FOOT) do lost = lost .. string.format(' foot_%s %.1f', (k:gsub(' ', '_')), v) end
for k, v in pairs(LOST) do lost = lost .. string.format(' lost_%s %.1f', (k:gsub(' ', '_')), v) end
print(string.format('ALL races %d done %d stuck %d crawled %d dead %d km %.2f t %.1f ideal %.1f slow %.1f off %.1f touches %d hard %d walls %d crashes %d back %.1f passed %d held %.1f beside %.1f spins %d puts %d long %d worst %.1f ms %.3f', A.races, A.done, A.stuck, A.crawled, A.dead, A.km, A.t, A.ideal, A.slow, A.off, A.touches, A.hard, A.walls, A.crashes, A.back, A.passed, A.held, A.beside, A.spins, A.puts, A.long, A.worst, worked / max(1, frames) * 1000) .. lost .. ' ' .. PEDALOUT() .. string.format(' planned %.1f trkt %.1f trkoff %.2f trkfar %.2f trkverge %.2f', PLANNED or 0, TRK[1], TRK[2], TRK[3], TRK[4]))
