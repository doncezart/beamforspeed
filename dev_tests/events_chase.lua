-- The getaway of the bank truck and the cash van on the real roads of East Coast (world_east.lua): the real events.lua, eventrobbery, eventgetaway,
-- getaway.lua, driverCore and pursuit. The truck is 8.1 t with tyres that slip, a slow wheel and orders that arrive late; cars bump into each other with
-- their real weights. The players: ram, follow, beside, block, nothing, slow (a weak car, few hits).
-- Run: python dev_tests/run_lua.py dev_tests/events_chase.lua [player] [cash|guarded|convoy|heavy|reserve]    env RUNS, SEED, LOG=1 tells what he does, TRACE=1 every second, COPS=1 no guard
-- It proves that it works, how long it lasts and that it can be won, not how it feels.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/vehicle/?.lua;?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
local LOG, TRACE = os.getenv('LOG'), os.getenv('TRACE')
local faults, now = {}, 0
log = function(l, _, m) if l == 'E' or l == 'W' then faults[#faults + 1] = tostring(m) print('FAULT ' .. tostring(m)) elseif LOG then print(string.format('   %6.1f  %s', now, m)) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', MOD .. '/lua/ge/extensions/'))) end
local Driver = require('extensions/policecommand/driverCore')
local routes = require('/lua/ge/extensions/beamforspeed/lib/raceRoute')
local sin, cos, atan2, sqrt, abs, min, max, floor, huge = math.sin, math.cos, math.atan2, math.sqrt, math.abs, math.min, math.max, math.floor, math.huge
local function clamp(v, a, b) return max(a, min(b, v)) end
local DT = 1 / 50
local seed = 7
local function dice() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end

-- the roads
local world = dofile('dev_tests/world_east.lua')
local graph, pos, radius, grid = {}, {}, {}, {}
for i, n in ipairs(world.nodes) do pos[i], radius[i], graph[i] = vec3(n[1], n[2], n[3]), n[4], {} end
for _, e in ipairs(world.edges) do
  local d = {inNode = e[1], oneWay = e[3], drivability = e[4], speedLimit = 14 + 8 * (e[4] or 1)}
  graph[e[1]][e[2]], graph[e[2]][e[1]] = d, d
  local p, q = pos[e[1]], pos[e[2]]
  for i = floor(min(p.x, q.x) / 100) - 1, floor(max(p.x, q.x) / 100) + 1 do for j = floor(min(p.y, q.y) / 100) - 1, floor(max(p.y, q.y) / 100) + 1 do
    local k = i * 10000 + j grid[k] = grid[k] or {} table.insert(grid[k], e) end end
end
local function nearest(x, y)
  local best, a, b, over = huge, nil, nil, huge
  for _, e in ipairs(grid[floor(x / 100) * 10000 + floor(y / 100)] or {}) do
    local p, q = pos[e[1]], pos[e[2]]
    local ex, ey = q.x - p.x, q.y - p.y
    local t = clamp(((x - p.x) * ex + (y - p.y) * ey) / max(1e-6, ex * ex + ey * ey), 0, 1)
    local d = sqrt((p.x + ex * t - x) ^ 2 + (p.y + ey * t - y) ^ 2)
    if d < best then best, a, b = d, e[1], e[2] end
    over = min(over, d - radius[e[1]] - (radius[e[2]] - radius[e[1]]) * t)
  end
  return a, b, best, over
end
local trees = {}
for _, t in ipairs(world.trees or {}) do local k = floor(t[1] / 20) * 10000 + floor(t[2] / 20) trees[k] = trees[k] or {} table.insert(trees[k], t) end

-- a car: two axles, tyres that slip and share their grip between turning and pulling. Forwards and backwards
local PURSUIT, GETAWAY = MOD .. '/lua/vehicle/extensions/policecommand/pursuit.lua', MOD .. '/lua/vehicle/extensions/beamforspeed/getaway.lua'
local KINDS = {
  truck = {weight = 8141, hp = 254, length = 5.7, width = 2.3, lf = 1.9, lr = 1.7, mu = 0.72, lag = 0.12, stiff = 8, lock = 0.55, late = 4},
  van = {weight = 2300, hp = 160, length = 5.3, width = 2.0, lf = 1.6, lr = 1.6, mu = 0.82, lag = 0.08, stiff = 9, lock = 0.6, late = 3},
  guard = {weight = 1900, hp = 280, length = 5, width = 1.95, lf = 1.35, lr = 1.45, mu = 0.95, lag = 0.05, stiff = 11, lock = 0.6, late = 3},
  sport = {weight = 1500, hp = 330, length = 4.5, width = 1.85, lf = 1.25, lr = 1.4, mu = 1.05, lag = 0.045, stiff = 13, lock = 0.62, late = 1},
  armor = {weight = 3525, hp = 292, length = 5, width = 2.05, lf = 1.4, lr = 1.5, mu = 0.85, lag = 0.07, stiff = 9, lock = 0.6, late = 3},
  weak = {weight = 1250, hp = 110, length = 4.2, width = 1.75, lf = 1.2, lr = 1.35, mu = 0.95, lag = 0.045, stiff = 12, lock = 0.62, late = 1},
}
local cars = {}
local Car = {}; Car.__index = Car
local function newCar(id, kind, x, y, h, v)
  local K = KINDS[kind]
  local c = setmetatable({id = id, K = K, x = x, y = y, z = 0, h = h, vf = v, vr = 0, r = 0, d = 0, st = 0, thr = 0, brk = 0, drv = Driver.new(), fx = 0, fy = 0, wheels = {}, engine = {maxPower = K.hp, outputTorqueState = 1, maxTorqueRating = 500},
    weight = K.weight, damage = 0, mu = K.mu, length = K.length, width = K.width, iz = K.weight * (K.length ^ 2 + K.width ^ 2) / 12, queue = {}, up = 1, inputs = {}}, Car)
  for k = 0, 3 do c.wheels[k] = {isPropulsed = k < 2, wheelSpeed = v} end
  local env = setmetatable({}, {__index = _G})
  env._G = env
  env.powertrain = {getDevicesByCategory = function() return {c.engine} end, getDevice = function() return c.engine end}
  env.obj = {calcBeamStats = function() return {total_weight = c.weight} end, getStaticFrictionCoef = function() return c.mu / 0.72 end, queueGameEngineLua = function(_, t) assert(loadstring(t), t)() end}
  env.objectId = id
  env.wheels = {wheels = c.wheels}
  env.FILTER_DIRECT = 1
  env.input = {event = function(what, v) c.inputs[what] = v end}
  env.ai = {setMode = nop}
  env.electrics = {values = {}, horn = nop, set_warn_signal = nop, set_lightbar_signal = nop}
  env.controller = {mainController = {setAggressionOverride = nop, setGearboxMode = function(m) c.box = m end, shiftToGearIndex = function(g) c.gear = g end}, getController = nop}
  env.thrusters = {applyAccel = function(a) c.fx, c.fy = c.fx + a.x, c.fy + a.y end}
  local f = assert(loadfile(PURSUIT)); setfenv(f, env); c.P = f()
  env.require = function(n) if n == 'extensions/policecommand/pursuit' then return c.P end return require(n) end
  local D = {join = nop, off = function() c.cmd = nil end, tune = function(a, b, p, q) c.P.setup(a, b, p, q) end,
    drive = function(x1, y1, z1, speed, push, list, path, walls, road, start)
      assert(x1 == x1 and y1 == y1 and speed == speed and #list % 6 == 0 and #path % 2 == 0 and #walls == 0 and start == 0)
      c.cmd = {x = x1, y = y1, z = z1, speed = speed, push = push, cars = #list >= 6 and list or nil, path = #path >= 2 and path or nil, road = #road >= 6 and road or nil, start = 0} c.age = 0 end}
  env.extensions = {load = function(n)
    if n == 'policecommand_driver' then env.policecommand_driver = D
    elseif n == 'beamforspeed_getaway' then if not env.beamforspeed_getaway then local g = assert(loadfile(GETAWAY)); setfenv(g, env); env.beamforspeed_getaway = g() end
    else error('unknown ' .. n) end end}
  c.env, c.D = env, D
  cars[id] = c
  return c
end
function Car:queueLuaCommand(t) self.queue[#self.queue + 1] = {t, self.K.late} end
function Car:getInitialLength() return self.length end
function Car:getInitialWidth() return self.width end
local function treeRay(self) -- the trees as solid things for the driver's eyes
  return function(side, angle, distance, back)
    local dx, dy = sin(self.h), cos(self.h)
    local f, a = back and -1 or 1, angle
    local ux, uy = (dx * cos(a) + dy * f * sin(a)) * 1, (dy * cos(a) - dx * f * sin(a)) * 1
    if back then ux, uy = -dx * cos(a) + dy * sin(a), -dy * cos(a) - dx * sin(a) end
    local ox, oy = self.x + dx * self.length / 2 * f + dy * side, self.y + dy * self.length / 2 * f - dx * side
    local best = distance
    for i = floor((ox - 20) / 20), floor((ox + 20) / 20) do for j = floor((oy - 20) / 20), floor((oy + 20) / 20) do
      for _, t in ipairs(trees[i * 10000 + j] or {}) do
        local rx, ry = t[1] - ox, t[2] - oy
        local along, off = rx * ux + ry * uy, abs(rx * uy - ry * ux)
        if along > 0 and off < 0.35 and along < best then best = along end
      end end end
    return best
  end
end
function Car:step()
  for i = #self.queue, 1, -1 do local q = self.queue[i] q[2] = q[2] - 1 end
  while self.queue[1] and self.queue[1][2] <= 0 do local f = assert(loadstring(self.queue[1][1])) setfenv(f, self.env) f() table.remove(self.queue, 1) end
  local dx, dy = sin(self.h), cos(self.h)
  local G = self.env.beamforspeed_getaway
  if G then G.updateGFX(DT) end
  self.age = (self.age or 0) + DT
  if self.age > 1 then self.cmd = nil end
  local e = self.e or {} self.e = e
  e.x, e.y, e.dx, e.dy, e.speed, e.side, e.width, e.length, e.nx, e.ny, e.nz, e.level = self.x + dx * self.length / 2, self.y + dy * self.length / 2, dx, dy, self.vf, self.vr, self.width, self.length, dx, dy, 0, self.up > 0.75
  e.rawGrip = self.mu / 0.95 e.grip = self.P.grip(min(1, e.rawGrip), self.vf) e.quick = true
  local steer, push, brk = 0, 0, 0
  self.fx, self.fy = 0, 0
  self.eyes = self.eyes or treeRay(self)
  if self.cmd then
    local how, a, b, want, hand = Driver.step(self.drv, e, self.cmd, self.eyes, DT, nop)
    if how == 'pedals' then
      steer = a
      if b * self.vf < -0.6 then brk = abs(b) else push = b end
      if (want or 0) > 0 then brk = 1 end
      if self.cmd.speed < -1 and b < 0 then self.P.kick(e, self.cmd.speed, DT) end
    else
      e.dodge = self.drv.doing ~= 'driving' or abs(self.drv.shift or 0) > 0.15
      e.push = self.cmd.push == 2
      local thr
      steer, thr, brk = self.P.follow(e, a, b, want, DT) self.P.push(e, want, steer, DT)
      push = thr
      if want > self.vf + 3 and abs(steer) < 0.25 then self.P.kick(e, want, DT) end
    end
  elseif self.inputs.brake then brk = max(self.inputs.brake, self.inputs.parkingbrake or 0)
    if self.box ~= 'realistic' and abs(self.vf) < 0.3 and self.inputs.brake > 0.1 then push, brk = -self.inputs.brake, 0 end -- the arcade gearbox: the brake is the reverse gear
  end
  local K = self.K
  self.st = self.st + clamp(steer - self.st, -4 * DT, 4 * DT)
  self.thr, self.brk = self.thr + (push - self.thr) * min(1, DT / (K.weight > 5000 and 0.3 or 0.12)), self.brk + (brk - self.brk) * min(1, DT / (K.weight > 5000 and 0.2 or 0.08))
  local _, _, _, off = nearest(self.x, self.y)
  self.off = off
  local mu = self.mu * (off > 1 and 0.72 or 1)
  local H, LF, LR = DT / 5, K.lf, K.lr
  for _ = 1, 5 do
    self.d = self.d + (self.st * K.lock - self.d) * min(1, H / K.lag)
    local n, way = 9.81, self.vf < -0.3 and -1 or 1
    local v = max(1.5, abs(self.vf))
    local watts = self.engine.maxPower * self.engine.outputTorqueState * 745.7 * 0.8 / self.weight
    local ax = self.thr * min(7, watts / max(v, 8)) - self.brk * mu * n * clamp(self.vf, -1, 1)
    ax = clamp(ax, -mu * n, mu * n * 0.6)
    local nf, nr = n * LR / (LF + LR) - ax * 0.12, n * LF / (LF + LR) + ax * 0.12
    local keep = sqrt(max(0.08, 1 - min(1, (ax / (mu * n)) ^ 2) * 0.92))
    local af, ar = self.d * way - atan2(self.vr + LF * self.r, v), -atan2(self.vr - LR * self.r, v)
    local ff, fr = mu * 0.95 * nf * sin(1.35 * math.atan(K.stiff * af)) * keep, mu * 1.05 * nr * sin(1.35 * math.atan(K.stiff * ar)) * keep
    self.ay = ff + fr
    self.r = self.r + (ff * LF - fr * LR) * self.weight / self.iz * H
    self.vr = self.vr + (self.ay - self.vf * self.r) * H
    local grass = off > 1 and 1.2 * clamp(self.vf, -1, 1) or 0
    self.vf = self.vf + (ax + self.fx * dx + self.fy * dy - 0.0005 * self.vf * abs(self.vf) - 0.12 * clamp(self.vf, -1, 1) - grass + self.vr * self.r - abs(ff) * abs(sin(self.d)) * clamp(self.vf, -1, 1)) * H
    self.h = self.h + self.r * H
    local sx, sy = sin(self.h), cos(self.h)
    self.x, self.y = self.x + (sx * self.vf + sy * self.vr) * H, self.y + (sy * self.vf - sx * self.vr) * H
  end
  for k = 0, 3 do self.wheels[k].wheelSpeed = self.vf end
end
function Car:world() local dx, dy = sin(self.h), cos(self.h) return self.vf * dx + self.vr * dy, self.vf * dy - self.vr * dx end
function Car:give(vx, vy) local dx, dy = sin(self.h), cos(self.h) self.vf, self.vr = vx * dx + vy * dy, vx * dy - vy * dx end

-- two boxes: where they overlap least, an impulse with both weights, and the turn it gives them
local stats
local function bump(a, b)
  local ax, ay, bx, by = sin(a.h), cos(a.h), sin(b.h), cos(b.h)
  local rx, ry = b.x - a.x, b.y - a.y
  if rx * rx + ry * ry > 49 then return end
  local best, nx, ny = huge, 0, 0
  for i = 1, 4 do
    local ux, uy
    if i == 1 then ux, uy = ax, ay elseif i == 2 then ux, uy = ay, -ax elseif i == 3 then ux, uy = bx, by else ux, uy = by, -bx end
    local ra = abs(ax * ux + ay * uy) * a.length / 2 + abs(ay * ux - ax * uy) * a.width / 2
    local rb = abs(bx * ux + by * uy) * b.length / 2 + abs(by * ux - bx * uy) * b.width / 2
    local d = rx * ux + ry * uy
    local deep = ra + rb - abs(d)
    if deep <= 0 then return end
    if deep < best then best, nx, ny = deep, d < 0 and -ux or ux, d < 0 and -uy or uy end
  end
  -- the corner of one that is deepest in the other
  local px, py, far = (a.x + b.x) / 2, (a.y + b.y) / 2, -huge
  for i = 0, 3 do
    local l, w = i < 2 and 0.5 or -0.5, i % 2 == 0 and 0.5 or -0.5
    local x, y = b.x + bx * l * b.length + by * w * b.width, b.y + by * l * b.length - bx * w * b.width
    local d = -(x * nx + y * ny) + a.x * nx + a.y * ny + 100
    if d > far + 0.05 then far, px, py = d, x, y elseif d > far - 0.05 then px, py = (px + x) / 2, (py + y) / 2 end
  end
  local ma, mb = a.weight, b.weight
  local vax, vay = a:world() local vbx, vby = b:world()
  local qx, qy, sx, sy = px - a.x, py - a.y, px - b.x, py - b.y
  -- turning clockwise: the speed of a point is r * (its place turned to the right)
  local wx, wy = (vbx + b.r * sy) - (vax + a.r * qy), (vby - b.r * sx) - (vay - a.r * qx)
  local vn = wx * nx + wy * ny
  local push = best * 0.4
  a.x, a.y, b.x, b.y = a.x - nx * push * mb / (ma + mb), a.y - ny * push * mb / (ma + mb), b.x + nx * push * ma / (ma + mb), b.y + ny * push * ma / (ma + mb)
  a.met, b.met = b.id, a.id
  if vn < 0 then
    local ca, cb = qy * nx - qx * ny, sy * nx - sx * ny
    local J = -1.15 * vn / (1 / ma + 1 / mb + ca * ca / a.iz + cb * cb / b.iz)
    a:give(vax - nx * J / ma, vay - ny * J / ma) b:give(vbx + nx * J / mb, vby + ny * J / mb)
    a.r, b.r = clamp(a.r - ca * J / a.iz, -3, 3), clamp(b.r + cb * J / b.iz, -3, 3)
    if J > 1500 then a.damage, b.damage = a.damage + J * 0.3, b.damage + J * 0.3 end
    return J
  end
end
local function wood(c) -- trees
  for i = floor((c.x - 4) / 20), floor((c.x + 4) / 20) do for j = floor((c.y - 4) / 20), floor((c.y + 4) / 20) do
    for _, t in ipairs(trees[i * 10000 + j] or {}) do
      local dx, dy = sin(c.h), cos(c.h)
      local rx, ry = t[1] - c.x, t[2] - c.y
      local a, b = rx * dx + ry * dy, rx * dy - ry * dx
      if abs(a) < c.length / 2 + 0.2 and abs(b) < c.width / 2 + 0.2 then
        local v = sqrt(c.vf ^ 2 + c.vr ^ 2)
        if v > 3 then c.damage = c.damage + v * c.weight * 0.35 end
        c.trees = (c.trees or 0) + (v > 3 and 1 or 0)
        if abs(a) > abs(b) then c.vf, c.x, c.y = -c.vf * 0.15, c.x - dx * (a > 0 and 0.3 or -0.3), c.y - dy * (a > 0 and 0.3 or -0.3)
        else c.vr, c.x, c.y = -c.vr * 0.15, c.x - dy * (b > 0 and 0.3 or -0.3), c.y + dx * (b > 0 and 0.3 or -0.3) end
      end
    end end end
end

map = {objects = {}, getGraphpath = function() return {graph = graph, positions = pos, radius = radius} end, getRoadRules = function() return {} end, findClosestRoad = function(p) return nearest(p.x, p.y) end}
getObjectByID = function(id) return cars[id] end
local view = {bags = 0}                   -- what one sees is not tested here
for _, n in ipairs({'place', 'zone', 'off', 'update', 'remove', 'prepare'}) do view[n] = nop end
view.zone = function(x, y) view.x, view.y = x, y end
view.bag = function() view.bags = view.bags + 1 end
package.loaded[MOD .. '/lua/ge/extensions/beamforspeed/cashview'] = view
local rules = require('/lua/ge/extensions/beamforspeed/lib/eventrobbery')
local E = require('/lua/ge/extensions/beamforspeed/events')
local net = routes.new(graph, pos, radius, 1)

local function run(style, kind, first)
  seed = first
  for i = 1, 20 do dice() end
  cars, map.objects, now = {}, {}, 0
  local me = {id = 5}
  local W = {time = 0, me = me, cars = {}, cops = {}, touching = {}, chase = {on = false, heat = 0}, road = {on = true, limit = 20, width = 7}}
  local money, said, busy, wanted, longest = 0, {}, nil, {}, 0
  -- a good stretch of road to begin on
  local line
  for _ = 1, 400 do
    local n1 = floor(dice() * #world.nodes) + 1
    local n2 = next(graph[n1])
    if n2 and radius[n1] >= 3.4 then
      local p, q = pos[n1], pos[n2]
      local s = net:search(p.x, p.y, q.x - p.x, q.y - p.y, n1, n2, 4000)
      if s then s:more()
        if s:reach() > 2500 then local r = net:route(s:nodes(s:ahead(2500)), nil, s.from) if r and r.length > 1500 then line = r line:polish(20) break end end end
    end
  end
  assert(line, 'no road')
  local T, parked, nextKey = {}, {}, 0
  -- the others: they drive along the way the truck begins on, both ways
  local civil = {}
  for i = 1, 14 do civil[i] = {s = 250 + 160 * i * (0.7 + 0.6 * dice()), way = i % 3 == 0 and 1 or -1, v = 11 + 5 * dice(), id = 100 + i, key = 'c' .. i, kind = 'civil', length = 4.6, width = 1.85, z = 0} end
  function T.spot(q) local x1, y1, _, a1, b1 = line:at(130, 0) return x1, y1, 0, a1, b1, 3.5 end
  function T.park(p)
    nextKey = nextKey + 1
    local armor = p.id == 9003 or p.id == 9004
    local guard = p.kind == 'patrol' or armor
    if guard and os.getenv('COPS') then return end
    local name = not guard and 'truck' or parked.guard and 'guard2' or 'guard'
    local d = {key = 'k' .. nextKey, s = name == 'guard' and 103 or name == 'guard2' and 157 or 130, v = 12, id = name == 'guard' and 78 or name == 'guard2' and 79 or 77, kind = p.kind, what = armor and 'armor' or guard and 'guard' or p.id and 'truck' or 'van', length = 5.5, width = 2.2, real = true, z = 0}
    parked[name] = d
    return d.key
  end
  T.goTo, T.free, T.vanish, T.tell = function(key) for _, d in pairs(parked) do if d.key == key then d.asked = (d.asked or 0) + 1 end end end, nop, nop, nop
  function T.take(key)
    for _, d in pairs(parked) do if d.key == key then
      d.taken = true if cars[d.id] then error('taken twice') end
      newCar(d.id, d.what, d.x, d.y, atan2(d.dx, d.dy), d.v)
      return d.id
    end end
  end
  -- back in the traffic: from there it comes straight to the player, that is enough for here
  function T.giveBack(id) for _, d in pairs(parked) do if d.id == id then
    local c = cars[id]
    if id ~= 77 and c then d.taken, d.loose, d.x, d.y, d.dx, d.dy = false, true, c.x, c.y, sin(c.h), cos(c.h) cars[id] = nil end
    return d.key
  end end end
  view.bags, view.x = 0, nil
  E.stock('bank', rules.RULES[kind].bank and 9001 or nil) E.stock('armor', 9003) E.stock('armor2', 9004)
  E.setDensity(0)
  local x, y, _, dx, dy = line:at(60, 0)
  local p = newCar(5, style == 'slow' and 'weak' or 'sport', x, y, atan2(dx, dy), 14)
  p.P.setup(0, 1, 0, 0)
  me.x, me.y, me.z, me.speed, me.vx, me.vy, me.dx, me.dy, me.length, me.width, me.damage = x + 1100, y + 100, 0, 0, 0, 0, dx, dy, 4.5, 1.85, 0
  E.chatty = true
  E.start({traffic = T, random = dice, say = function(t) said[#said + 1] = {now, t} if LOG then print(string.format('   %6.1f  "%s"', now, t)) end end, earn = function(n) money = money + n end, guide = nop, crime = nop,
    wanted = function(h) wanted[#wanted + 1] = {now, h} end, busy = function(n) busy = n return true end})
  E.setDensity(1) E.update(W, 0.1)
  local jobs = require('/lua/ge/extensions/beamforspeed/lib/eventcore') -- only for its numbers
  local trail, hits, moves, lastWord, P = {}, {}, {}, nil, {rest = 0, mode = 'near'}
  local hud, out = {}, {style = style, kind = kind, seed = first, max = 0, slams = 0, off = 0, texts = {}}
  local forced, flee0, words, wordsAt = false, nil, nil, 0
  local offBefore, close = false, 0
  for i = 1, 330 / DT do
    now = i * DT W.time = now
    -- the ordinary drivers, and the truck as long as it is one of them
    local list = {}
    local truck = cars[77]
    for _, c in ipairs(civil) do
      if not c.hit then
        c.s = c.s + c.way * c.v * DT
        if c.s < 5 or c.s > line.length - 5 then c.hit = 'gone' end
        local half = line:halfAt(c.s)
        c.x, c.y, _, c.dx, c.dy = line:at(c.s, c.way * half * 0.5)
        c.dx, c.dy = c.dx * c.way, c.dy * c.way c.speed = c.v
        for _, big in ipairs({truck or false, p, cars[78] or false, cars[79] or false}) do if big and (c.x - big.x) ^ 2 + (c.y - big.y) ^ 2 < 36 then
          local o = {x = c.x, y = c.y, h = atan2(c.dx, c.dy), length = 4.6, width = 1.85, weight = 1400, iz = 2900, vf = c.v, vr = 0, r = 0, damage = 0, world = Car.world, give = Car.give, id = c.id}
          if bump(big, o) then c.hit, c.v, c.body = 'hit', 0, o out.crashes = (out.crashes or 0) + 1 end
        end end
      elseif c.body then -- it slides to a stop
        local o = c.body o.vf, o.vr, o.r = o.vf * 0.97, o.vr * 0.95, o.r * 0.95
        local vx, vy = o:world() o.x, o.y, o.h = o.x + vx * DT, o.y + vy * DT, o.h + o.r * DT
        for _, big in ipairs({truck or false, p, cars[78] or false, cars[79] or false}) do if big then bump(big, o) end end
        c.x, c.y, c.dx, c.dy, c.speed = o.x, o.y, sin(o.h), cos(o.h), o.vf
      end
      if c.hit ~= 'gone' then list[#list + 1] = c end
    end
    for _, d in pairs(parked) do if not d.taken then
      if d.loose then
        local rx, ry = p.x - d.x, p.y - d.y
        local r = max(1, sqrt(rx * rx + ry * ry))
        d.dx, d.dy, d.v = rx / r, ry / r, (d.asked or 0) > 0 and r > 25 and 18 or 0
        d.x, d.y, d.speed = d.x + d.dx * d.v * DT, d.y + d.dy * d.v * DT, d.v
      else
        d.s = d.s + d.v * DT
        d.x, d.y, _, d.dx, d.dy = line:at(d.s, line:raceAt(d.s)) d.speed = d.v
      end
      list[#list + 1] = d
      map.objects[d.id] = {pos = {x = d.x, y = d.y, z = 0}, vel = {x = d.dx * d.v, y = d.dy * d.v}, dirVec = {x = d.dx, y = d.dy}, dirVecUp = {z = 1}, damage = 0}
    end end
    W.cars = list
    -- the player
    local t = truck or parked.truck
    if t then
      local tx, ty, tdx, tdy, tv = t.x, t.y, truck and sin(t.h) or t.dx, truck and cos(t.h) or t.dy, truck and t.vf or t.v
      local c = trail[#trail]
      if not c or (c[1] - tx) ^ 2 + (c[2] - ty) ^ 2 > 25 then trail[#trail + 1] = {tx, ty} end
      local rx, ry = tx - p.x, ty - p.y
      local dist = sqrt(rx * rx + ry * ry)
      local px, py = sin(p.h), cos(p.h)
      P.rest = P.rest - DT
      if i % 2 == 0 then -- 25 times per second he thinks
        local gx, gy, speed, push, path = tx, ty, 0, false, {}
        local info = E.info() info = info and info.events[1]
        local phase = info and info.phase
        local reach = 4.8
        local a = (p.x - tx) * tdx + (p.y - ty) * tdy
        local lat = (p.x - tx) * tdy - (p.y - ty) * tdx
        if phase == 'collect' and view.x then -- into the circle, round the truck when it is in the way
          gx, gy = view.x, view.y
          local r = sqrt((gx - p.x) ^ 2 + (gy - p.y) ^ 2)
          speed = r > 2.5 and min(20, max(3, r * 0.6)) or 0
          if a > -3 and r > 5 and dist < 25 then
            local s = lat >= 0 and 1 or -1
            if abs(lat) < 3.6 and a > 0 then gx, gy = tx + tdx * 5 + tdy * 6 * s, ty + tdy * 5 - tdx * 6 * s
            else gx, gy = tx - tdx * 7 + tdy * 5 * s, ty - tdy * 7 - tdx * 5 * s end
            speed = min(speed, 7)
          end
        elseif style == 'nothing' and phase == 'flee' then speed = 0
        elseif dist > 32 then -- along the way it took
          local best, from = 1e9, nil
          for k = max(1, (P.at or 1) - 2), min(#trail, (P.at or 1) + 60) do local d = (trail[k][1] - p.x) ^ 2 + (trail[k][2] - p.y) ^ 2 if d < best then best, from = d, k end end
          P.at = from
          local k = min(#trail, from + 2 + floor(p.vf * 0.8 / 5)) gx, gy = trail[k][1], trail[k][2]
          speed = min(48, tv + 7 + (dist - 25) * 0.4)
          -- what the next bends allow
          for q = from, min(#trail - 6, from + 18), 3 do
            local k0, k1, k2 = trail[q], trail[q + 3], trail[q + 6]
            local ax, ay, bx, by = k1[1] - k0[1], k1[2] - k0[2], k2[1] - k1[1], k2[2] - k1[2]
            local b = abs(atan2(ax * by - ay * bx, ax * bx + ay * by)) / 15
            speed = min(speed, sqrt(8.2 / max(0.004, b) + 12 * max(0, (q - from) * 5 - 5)))
          end
        else
          P.at = max(1, #trail - 6)
          local want = style
          if phase ~= 'flee' and phase ~= 'dying' then want = 'ram' end -- it has to begin somehow
          if want == 'ram' or want == 'slow' then
            local side = (i * DT) % 24 < 12 and 0.6 or -0.6
            if P.rest > 0 then speed, gx, gy = max(3, tv - 5), tx - tdx * 14 + tdy * side, ty - tdy * 14 - tdx * side
            else speed, push = tv + (want == 'slow' and 6 or 10), 2
              gx, gy = tx + tdx * tv * 0.25 + tdy * side, ty + tdy * tv * 0.25 - tdx * side end
          elseif want == 'follow' then speed, gx, gy = tv + (dist - 14) * 0.5, tx - tdx * 5, ty - tdy * 5
          elseif want == 'beside' then
            local s = lat >= 0 and 1 or -1
            speed, gx, gy = tv + clamp(-a * 0.5, -5, 9), tx + tdx * (14 + tv * 0.5) + tdy * 3.4 * s, ty + tdy * (14 + tv * 0.5) - tdx * 3.4 * s
          elseif want == 'block' then
            local s = P.side or (lat >= 0 and 1 or -1)
            if a < 10 and P.mode ~= 'front' then P.side, P.mode = s, 'pass' speed, gx, gy = tv + 14, tx + tdx * (16 + tv * 0.5) + tdy * 3.8 * s, ty + tdy * (16 + tv * 0.5) - tdx * 3.8 * s
            else P.mode, P.side = a > 5 and 'front' or 'near', nil speed, gx, gy = a > 25 and 1 or max(0, tv - 9), p.x + tdx * 20 - tdy * clamp(lat, -4, 4), p.y + tdy * 20 + tdx * clamp(lat, -4, 4) end
          end
          speed = min(speed, 45)
        end
        local seen = {}
        if dist > 20 then
          local function see(c, x1, y1, a1, b1, v1, len) if (x1 - p.x) ^ 2 + (y1 - p.y) ^ 2 < 3600 then for _, q in ipairs({x1, y1, a1, b1, v1, len}) do seen[#seen + 1] = q end end end
          for _, c in ipairs(civil) do if c.hit ~= 'gone' and c.x then see(c, c.x, c.y, c.dx, c.dy, c.speed, 4.6) end end
          for id = 78, 79 do local g = cars[id] if g then see(g, g.x, g.y, sin(g.h), cos(g.h), g.vf, 5) end end
        end
        p.D.drive(gx, gy, 0, max(0, speed), push, seen, path, {}, {}, 0)
      end
    end
    for _, c in pairs(cars) do c.met = nil end
    for _, c in pairs(cars) do c:step() wood(c) end
    for i1 = #W.touching, 1, -1 do W.touching[i1] = nil end
    local ids = {5, 77, 78, 79}
    for a1 = 1, 4 do for b1 = a1 + 1, 4 do local A, B = cars[ids[a1]], cars[ids[b1]] if A and B then
      local J = bump(A, B)
      if ids[a1] == 5 and p.met == B.id then
        W.touching[1] = B.id
        if B.id > 77 and J and flee0 then out.guardHits = (out.guardHits or 0) + (now - (hits.guard or -9) > 1 and 1 or 0) hits.guard = now
          if TRACE and J / p.weight > 9 then print(string.format('   %6.1f  HARD %d: %.1f m/s, player %.1f h %.2f at %.0f,%.0f, guard %.1f h %.2f %s at %.0f,%.0f, truck at %.0f,%.0f', now, B.id, J / p.weight, p.vf, p.h, p.x, p.y, B.vf, B.h, tostring(B.drv.doing), B.x, B.y, truck and truck.x or 0, truck and truck.y or 0)) end
          out.hardest = max(out.hardest or 0, J / p.weight) end
        if B.id == 77 and J and J > 2500 then
          if now - (hits.last or -9) > 0.6 then hits[#hits + 1] = {now, J} end hits.last = now
          local e = E.info().events[1]
        end
      end
    end end end
    for d, info in pairs(parked) do if not info.taken and (info.x - p.x) ^ 2 + (info.y - p.y) ^ 2 < 30 then W.touching[1] = info.id end end
    for id, c in pairs(cars) do
      local vx, vy = c:world()
      map.objects[id] = {pos = {x = c.x, y = c.y, z = 0}, vel = {x = vx, y = vy}, dirVec = {x = sin(c.h), y = cos(c.h)}, dirVecUp = {z = 1}, damage = c.damage}
    end
    local vx, vy = p:world()
    if forced then me.x, me.y, me.vx, me.vy, me.dx, me.dy, me.speed, me.damage = p.x, p.y, vx, vy, sin(p.h), cos(p.h), sqrt(vx * vx + vy * vy), p.damage
    elseif i > 5 then -- the event is made while the player is far away
      if E.force(kind) then for _ = 1, 12 do E.update(W, 0.1) end end
      forced = parked.truck ~= nil and E.info().events[1] ~= nil
      E.setDensity(0)
    end
    W.busy = busy
    E.update(W, DT)
    E.fields(hud)
    for _, m in ipairs(not (E.info().events[1] and E.info().events[1].phase == 'collect') and E.marks() or {}) do if (m.x - me.x) ^ 2 + (m.y - me.y) ^ 2 < 1 then out.markOnMe = true end end
    if hud.event and hud.event.x and forced and E.info().events[1] and E.info().events[1].phase ~= 'collect' and (hud.event.x - me.x) ^ 2 + (hud.event.y - me.y) ^ 2 < 1 then out.markOnMe = true end
    local e = E.info().events[1]
    if e and (e.phase == 'collect' or e.phase == 'carry') then -- where are the guards?
      out.after = (out.after or 0) + DT
      for id = 78, 79 do local g = cars[id] if g and not g.halted then
        local d = sqrt((g.x - p.x) ^ 2 + (g.y - p.y) ^ 2)
        out.guards = out.guards or {} local q = out.guards[id] or {first = d, near = d} out.guards[id] = q
        q.near, q.last = min(q.near, d), d
      end end
      if e.phase == 'collect' then out.collect = (out.collect or 0) + DT end
    end
    if e and e.phase == 'flee' then
      flee0 = flee0 or now
      out.fled = now - flee0
      if t then close = close + (sqrt((t.x - p.x) ^ 2 + (t.y - p.y) ^ 2) < 40 and DT or 0) end
      if truck then
        out.max = max(out.max, truck.vf)
        out.sum, out.n = (out.sum or 0) + truck.vf, (out.n or 0) + 1
        if (truck.off or 0) > 3 then out.off = out.off + DT end
      end
      if (p.off or 0) > 2.5 and not offBefore and t and sqrt((t.x - p.x) ^ 2 + (t.y - p.y) ^ 2) < 25 then out.ranOff = (out.ranOff or 0) + 1 end
      offBefore = (p.off or 0) > 2.5
    end
    if hud.event and hud.event.text ~= words then words, wordsAt = hud.event.text, now if TRACE then print(string.format('   %6.1f  [%s] %s', now, tostring(hud.event.left and floor(hud.event.left) or '-'), words)) end end
    if TRACE and i % 50 == 0 and truck then print(string.format('   %6.1f  truck %.0f,%.0f v %.1f off %.1f %s | player v %.1f at %.0f m %s at %s off %.1f  %.0f,%.0f st %.2f want %.1f thr %.2f brk %.2f fx %.1f %.1f vr %.1f h %.2f met %s dmg %.0f out %.2f', now, truck.x, truck.y, truck.vf, truck.off or 0, tostring(truck.drv.doing), p.vf, sqrt((truck.x - p.x) ^ 2 + (truck.y - p.y) ^ 2), tostring(p.drv.doing), tostring(P.at), p.off or 0, p.x, p.y, p.st, p.cmd and p.cmd.speed or -1, p.thr, p.brk, p.fx, p.fy, p.vr, p.h, tostring(p.met), p.damage, p.engine.outputTorqueState)) end
    if e and e.phase == 'carry' then W.chase.on = true P.carry = (P.carry or 0) + DT if P.carry > 2 then W.chase.on = false end end
    if forced and flee0 and not e then break end
    if forced and not e and i > 200 then break end
    if forced and not flee0 and now > 60 then out.why = 'never began' break end
  end
  local n = E.info().count[kind]
  out.how = n.done > 0 and 'won' or n.failed > 0 and 'lost' or 'open'
  out.money, out.hits, out.said, out.wanted, out.why = money, #hits, said, wanted, out.why or said[#said] and said[#said][2]
  out.close, out.hurt, out.bags = close, p.damage, view.bags
  local truck = cars[77]
  out.reversed = truck and truck.halted
  if truck then -- and then it stays there, whatever bumps into it
    local x0, y0 = truck.x, truck.y
    for _ = 1, 10 / DT do truck:step() end
    out.creeps = sqrt((truck.x - x0) ^ 2 + (truck.y - y0) ^ 2)
    if out.how == 'won' and (truck.box ~= 'realistic' or truck.gear ~= 0) then out.creeps = 99 end
  end
  E.stop()
  return out
end

local only, which = arg and arg[1] ~= '' and arg[1] or nil, arg and arg[2]
local RUNS, SEED = tonumber(os.getenv('RUNS') or 6), tonumber(os.getenv('SEED') or 1)
local bad = 0
for _, kind in ipairs(rules.TIERS) do for _, style in ipairs({'ram', 'slow', 'block', 'beside', 'follow', 'nothing'}) do
  if (not only or only == style or only == 'all') and (not which or which == kind) then
    local won, times, clean = 0, {}, {}
    for k = 0, RUNS - 1 do
      local r = run(style, kind, (SEED + k) * 7919)
      if r.how == 'won' then won = won + 1 end
      times[#times + 1] = r.fled or 0
      print(string.format('  %-6s %-7s %d: %-4s after %3.0f s, %2d hits, %3.0f s close, truck up to %2.0f, mean %2.0f m/s, off road %2.0f s, player run off the road %d x, player damage %5.0f, other cars hit %d, $%d  %s%s%s', kind, style, SEED + k, r.how, r.fled or 0, r.hits, r.close,
        r.max, (r.sum or 0) / max(1, r.n or 1), r.off, r.ranOff or 0, r.hurt, r.crashes or 0, r.money, r.why or '', r.markOnMe and '  MARK ON THE PLAYER' or '', (r.creeps or 0) > 1 and r.how == 'won' and '  IT DRIVES ON' or ''))
      if r.after then
        local w = {} for id, q in pairs(r.guards or {}) do w[#w + 1] = string.format('%.0f m, then %.0f m', q.first, q.near) end
        print(string.format('           %d bags in %.0f s; guards: %s; they hit the player %d x, hardest %.1f m/s', r.bags, r.collect or 0, #w > 0 and table.concat(w, ' and ') or 'none left', r.guardHits or 0, r.hardest or 0))
        if r.how == 'won' and r.bags ~= rules.RULES[kind].bags then bad = bad + 1 print('  NOT EVERY BAG') end
      end
      if r.markOnMe or (r.creeps or 0) > 1 and r.how == 'won' then bad = bad + 1 end
    end
    table.sort(times)
    print(string.format('%s, %s: %d of %d won, middle %.0f s (%.0f to %.0f)', kind, style, won, RUNS, times[floor(#times / 2) + 1], times[1], times[#times]))
  end
end end
print(#faults == 0 and bad == 0 and 'RESULT: no faults' or 'RESULT: ' .. #faults .. ' faults, ' .. bad .. ' wrong')
