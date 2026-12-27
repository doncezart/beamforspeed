-- The street races of Beam for Speed: the rules by themselves, then the real races.lua against a small stand-in for the game, in which the
-- rival is a car with tyres that slip, driven by the real racePilot, driverCore and pursuit over a road network.
-- Run: python dev_tests/run_lua.py dev_tests/races_test.lua [rules|glue|drive]    env LOG=1 tells more, WORLD = east, snowy, runh for drive, RUNS = how many,
-- SEED, EMPTY=1 no traffic, T0 and T1 every detail between these seconds, a number after drive: only that race
-- It proves the rules, that nothing breaks and that he stays on the road, not how it feels.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/vehicle/?.lua;?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
local problems = {}
log = function(l, _, m) if l == 'I' and os.getenv('NOTES') then print('        ' .. m) end if l == 'E' or l == 'W' then problems[#problems + 1] = tostring(m) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', MOD .. '/lua/ge/extensions/'))) end
local lib = function(n) return require('/lua/ge/extensions/beamforspeed/lib/' .. n) end
local rules, routes, pilots = lib('raceRules'), lib('raceRoute'), lib('racePilot')
if os.getenv('TUNE') then assert(loadstring('local P, L = ... ' .. os.getenv('TUNE')))(pilots, lib('racePlan')) end pilots.MIRRORS = 0 -- the cars here have no mirrors: their width is that of the body
local Driver = require('extensions/policecommand/driverCore')
local sin, cos, atan2, sqrt, abs, min, max, floor, huge = math.sin, math.cos, math.atan2, math.sqrt, math.abs, math.min, math.max, math.floor, math.huge
local function clamp(v, a, b) return max(a, min(b, v)) end
local part, LOG = arg and arg[1], os.getenv('LOG')

local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local seed = 7
local function dice() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end

---------------------------------------------------------------------------------------------------
if not part or part == 'rules' then
print('Which race')
do
  local function at(o) local i = {reach = 8000, straight = 300, straightFrom = 100, bends = 100, half = 4, mine = 200, his = 200, ahead = false, traffic = 5} for k, v in pairs(o) do i[k] = v end return i end
  local function counts(i) local c, l = {}, nil for _ = 1, 3000 do local k = rules.choose(i, l, dice) assert(k ~= l, 'twice in a row') if k then c[k] = (c[k] or 0) + 1 end l = k end return c end
  local c = counts(at({straight = 1200, mine = 250}))
  local all = true for _, k in ipairs(rules.ORDER) do all = all and (c[k] or 0) > 60 end
  check(all, 'all seven come up on a good road, never one twice in a row')
  c = counts(at({})) check(not c.duel, 'no top speed race without a straight')
  c = counts(at({reach = 3000})) check(not c.run and c.sprint, 'no long run on 3 km of road')
  c = counts(at({mine = 120, his = 260})) check(not c.catch and not c.outrun and (c.tail or 0) > 400, 'a weak car does not have to lose or catch a strong one')
  c = counts(at({mine = 400, his = 200})) check(not c.tail and not c.duel and (c.catch or 0) > 400, 'a strong car gets no easy tail or top speed race')
  c = counts(at({mine = false})) check(c.sprint, 'works without knowing the cars')
  check(not rules.choose(at({reach = 900}), nil, dice), 'no race on 900 m')
end

print('Money')
do
  local P = rules.prize
  check(P('sprint', {metres = 2500, mine = 200, his = 200}) == 445, 'even sprint over 2.5 km: $' .. P('sprint', {metres = 2500, mine = 200, his = 200}))
  check(P('sprint', {metres = 2500, mine = 120, his = 240}) > 850 and P('sprint', {metres = 2500, mine = 400, his = 200}) < 220, 'weak car $' .. P('sprint', {metres = 2500, mine = 120, his = 240}) .. ', strong car $' .. P('sprint', {metres = 2500, mine = 400, his = 200}))
  check(P('run', {metres = 8000, checks = 6, mine = 100, his = 400, traffic = 20, style = 'wild'}) == rules.MOST, 'never more than $' .. rules.MOST)
  check(P('sprint', {metres = 2500, traffic = 12}) > P('sprint', {metres = 2500}), 'traffic pays')
  if LOG or part == 'rules' then
    for _, c in ipairs({{'sprint', 1500}, {'sprint', 2500}, {'sprint', 4000}, {'run', 6000, checks = 4}, {'catch', 2500}, {'lead'}, {'outrun'}, {'tail'}, {'duel', 1200}}) do
      local t = {}
      for _, cars in ipairs({{300, 200}, {200, 200}, {200, 260}, {130, 260}}) do
        local r = rules.new(c[1], {metres = c[2], checks = c.checks, mine = cars[1], his = cars[2], traffic = 6, style = 'calm'}) t[#t + 1] = string.format('%5d', r.prize) end
      print(string.format('    %-7s %5s m  %s', c[1], c[2] or '-', table.concat(t, ' ')))
    end
  end
end

print('Every kind won and lost')
do
  local O = {metres = 2000, checks = 0, mine = 200, his = 200, style = 'calm', damage = 0}
  local function play(kind, f, o)
    local r = rules.new(kind, o or O)
    local s = {gap = -20, apart = 20, speed = 30, hisSpeed = 30, damage = 0, me = r.metres, his = r.metres and r.metres - 20}
    if not rules.KINDS[kind].goal then s.me, s.his = nil, nil end
    for i = 1, 60 * 400 do s.check = nil f(s, r, i / 60) local how, why = rules.update(r, s, 1 / 60) if how then return how, why, r end end
    return 'never'
  end
  local function moves(vm, vh) return function(s) s.me, s.his = s.me - vm / 60, s.his - vh / 60 s.gap = s.his - s.me s.apart = abs(s.gap) s.speed, s.hisSpeed = vm, vh end end
  local function gap(v) return function(s) s.gap = s.gap + v / 60 s.apart = abs(s.gap) end end
  local function is(kind, f, want, wantWhy, o) local how, why = play(kind, f, o) check(how == want and (not wantWhy or why == wantWhy), string.format('%-7s %-5s %s', kind, how, why or '')) end
  is('sprint', moves(35, 30), 'won', 'You were first') is('sprint', moves(28, 30), 'lost', 'He was first') is('sprint', moves(60, 15), 'won', 'He gave up') is('sprint', moves(12, 45), 'lost', 'He is gone')
  is('sprint', moves(9, 9), 'lost', 'Too late')
  local function line(a, b) return function(s, r, t) moves(30, 30)(s) if t > 10 then s.me, s.his, s.meAt, s.hisAt = -1, -1, a, b end end end
  is('sprint', line(10.02, 10.01), 'lost', 'He was first') is('sprint', line(10.01, 10.02), 'won', 'You were first') -- both over it between two looks
  local C = {metres = 6000, checks = 4, mine = 200, his = 200, style = 'calm', damage = 0}
  local function run(f, skip) return function(s, r, t) f(s) local at = 6000 * (1 - r.check / 5) if s.me <= at and r.check <= 4 and not skip then s.check = true end end end
  is('run', run(moves(36, 32)), 'won', 'You were first', C) is('run', run(moves(30, 32)), 'lost', 'He was first', C) is('run', run(moves(33, 32), true), 'lost', nil, C)
  is('catch', moves(34, 30), 'won', 'You caught him') is('catch', function(s, r, t) if t < 0.02 then s.me = s.me + 200 end moves(31, 30)(s) end, 'lost', 'He got there')
  is('lead', gap(3), 'won') is('lead', gap(0), 'lost', 'He was in front at the end') is('lead', function(s, r, t) gap(0)(s) if t < 0.02 then s.gap = s.gap + 30 end end, 'won') is('lead', gap(-20), 'lost', 'He is gone')
  is('outrun', gap(8), 'won', 'You lost him') is('outrun', gap(1), 'lost', 'He is still there') is('outrun', gap(-10), 'lost', 'He is gone')
  is('tail', gap(0), 'won', 'You stayed on him') is('tail', gap(-3), 'lost', 'He got away')
  is('duel', moves(50, 45), 'lost', 'Too late') -- never both on the straight
  local function duel(a, b) return function(s) moves(a, b)(s) s.onStraight = true end end
  is('duel', duel(50, 48), 'won', 'You were faster') is('duel', duel(47, 50), 'lost', 'He was faster')
  print('All the ways out')
  local function with(k, v) return function(s, r, t) moves(31, 30)(s) if t > 2 then s[k] = v end end end
  is('sprint', with('busted', true), 'lost', 'Busted') is('sprint', with('car', false), 'lost', 'You left your car') is('sprint', with('reset', true), 'lost', 'You reset your car') is('sprint', with('lost', 600), 'lost', 'You went the wrong way')
  is('sprint', function(s, r, t) s.speed = t > 2 and 0 or 30 end, 'lost', 'You stopped')
  is('lead', function(s, r, t) if t > 2 then s.speed, s.damage = 0, 40000 end end, 'lost', 'You wrecked your car')
  is('sprint', with('hisOut', 'He is stuck'), 'won', 'He is stuck')
  is('lead', function(s, r, t) s.gap = 10 s.roadEnds = t > 3 end, 'won', 'The road ends here') is('outrun', function(s, r, t) s.gap = 10 s.roadEnds = t > 3 end, 'off', 'The road ends here')
  local _, _, r = play('sprint', function(s) s.hisOut, s.dirty = 'He is stuck', true end)
  check(rules.pay(r) == floor(r.prize * 0.5 / 5 + 0.5) * 5, 'putting him into the wall pays half')
  _, _, r = play('sprint', function(s) moves(35, 30)(s) s.chase = true end)
  local pay, note = rules.pay(r) check(pay > r.prize and note:find('police'), 'winning with the police behind you pays more')
  _, _, r = play('sprint', moves(28, 30)) check(rules.pay(r) == 0, 'losing costs nothing and pays nothing')
end
end

---------------------------------------------------------------------------------------------------
-- The stand-in for the game
---------------------------------------------------------------------------------------------------

local DT = 1 / 50
ROLLS, BUMPS = tonumber(os.getenv('ROLLS') or 1.04), tonumber(os.getenv('BUMPS') or 0.6) -- how a wheel really reads: see where they are used
local graph, pos, radius, edges, grid = {}, {}, {}, {}, {}
local function world(nodes, links)
  graph, pos, radius, edges, grid = {}, {}, {}, links, {}
  for i, n in ipairs(nodes) do pos[i], radius[i], graph[i] = vec3(n[1], n[2], n[3] or 0), n[4] or 4, {} end
  for _, e in ipairs(links) do
    local d = {inNode = e[1], oneWay = e[3] or false, drivability = e[4] or 1, speedLimit = e[5], lanes = e[6]}
    graph[e[1]][e[2]], graph[e[2]][e[1]] = d, d
    local p, q = pos[e[1]], pos[e[2]]
    for i = floor(min(p.x, q.x) / 100) - 1, floor(max(p.x, q.x) / 100) + 1 do for j = floor(min(p.y, q.y) / 100) - 1, floor(max(p.y, q.y) / 100) + 1 do
      local k = i * 10000 + j grid[k] = grid[k] or {} table.insert(grid[k], e) end end
  end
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
-- a long road with bends, a side road every 1500 m that goes round and comes back, and a straight of 1.6 km
local function longRoad()
  local nodes, links, x, y, h = {}, {}, 0, 0, 0
  for i = 1, 260 do
    nodes[i] = {x, y, 0, 5}
    if i > 1 then links[#links + 1] = {i - 1, i, false, 1, 25} end
    h = h + ((i % 60 < 32) and 0 or 0.16 * sin(i * 0.35))
    x, y = x + 50 * sin(h), y + 50 * cos(h)
  end
  for i = 30, 200, 30 do
    local a, b = nodes[i], nodes[i + 10]
    local n = #nodes
    local ex, ey = b[1] - a[1], b[2] - a[2]
    for k = 1, 9 do
      local out = 220 * sin(math.pi * k / 10)
      nodes[n + k] = {a[1] + ex * k / 10 + ey / 500 * out, a[2] + ey * k / 10 - ex / 500 * out, 0, 4}
      links[#links + 1] = {k == 1 and i or n + k - 1, n + k, false, 1, 20}
    end
    links[#links + 1] = {n + 9, i + 10, false, 1, 20}
  end
  world(nodes, links)
end

-- The rival: two axles, tyres that slip and share their grip between turning and pulling, front wheels that need time. As in fast_sim.lua
local PURSUIT = MOD .. '/lua/vehicle/extensions/policecommand/pursuit.lua'
local RACER = MOD .. '/lua/vehicle/extensions/beamforspeed/racer.lua'
local KINDS, kindOf -- see below
local Car = {}; Car.__index = Car
local LF, LR, IZ, LOCK, STIFF, LAG = 1.25, 1.4, 1.7, 0.6, 12, 0.045
local MU = tonumber(os.getenv('MU') or 1.0)
local cars, honks = {}, {}
local told = {}
local function newCar(id, x, y, h, v, hp, weight)
  local c = setmetatable({id = id, x = x, y = y, h = h, vf = v, vr = 0, r = 0, d = 0, st = 0, thr = 0, brk = 0, drv = Driver.new(), fx = 0, fy = 0, wheels = {}, engine = {maxPower = hp, outputTorqueState = 1, maxTorqueRating = 500}, weight = weight, damage = 0, mu = MU, length = 4.6, width = 1.85}, Car)
  for k = 0, 3 do c.wheels[k] = {isPropulsed = k < 2, wheelSpeed = v} end
  local env = setmetatable({}, {__index = _G})
  env._G = env
  env.powertrain = {getDevicesByCategory = function() return {c.engine} end, getDevice = function() return c.engine end}
  env.obj = {calcBeamStats = function() return {total_weight = c.weight} end, getStaticFrictionCoef = function() return c.mu end, getAirflowSpeed = function() return c.vf end, queueGameEngineLua = function(_, t) told[#told + 1] = t end}
  env.objectId = id
  env.wheels = {wheels = c.wheels}
  env.electrics = {values = {}, horn = function(yes) if yes then honks[#honks + 1] = true end end, set_warn_signal = nop, setLightsState = function(n) c.flashes = (c.flashes or 0) + (n == 2 and 1 or 0) end}
  env.controller = {mainController = {setAggressionOverride = nop}}
  env.thrusters = {applyAccel = function(a) c.fx, c.fy = c.fx + a.x, c.fy + a.y c.pushed = true end}
  local f = assert(loadfile(PURSUIT)); setfenv(f, env); c.P = f()
  env.require = function(n) if n == 'extensions/policecommand/pursuit' then return c.P end return require(n) end
  env.policecommand_driver = nil
  local D = {join = function(l) assert(l == 0) c.cmd = nil end, off = function() c.cmd = nil end, tune = function(a, b, p, q) c.tuned = c.P.setup(a, b, p, q) end,
    drive = function(x1, y1, z1, speed, push, list, path, walls, road, start)
      assert(x1 == x1 and y1 == y1 and speed == speed and speed >= -6 and push == false and #list % 6 == 0 and #path % 2 == 0 and #walls == 0 and #road == 8 and start == 0)
      c.cmd = {x = x1, y = y1, z = z1, speed = speed, push = push, cars = #list >= 6 and list or nil, path = #path >= 2 and path or nil, road = road, start = 0} c.age = 0 end}
  env.extensions = {load = function(n)
    if n == 'policecommand_driver' then env.policecommand_driver = D
    elseif n == 'beamforspeed_racer' then if not env.beamforspeed_racer then local g = assert(loadfile(RACER)); setfenv(g, env); env.beamforspeed_racer = g() end
    else error('unknown ' .. n) end end}
  c.env = env
  c.kind = KINDS[kindOf]
  if c.kind then
    c.weight = c.kind.weight or weight
    env.obj.getStaticFrictionCoef = function() return c.mu * c.kind.told end
    env.thrusters.applyAccel = function(a) c.fx, c.fy, c.fz, c.pushed = c.fx + a.x, c.fy + a.y, (c.fz or 0) + a.z, true end
    env.v = {data = {vehicleDirectory = c.kind.abs and '/vehicles/bx/' or '/vehicles/simple_traffic/'}}
    for k = 0, 3 do local w, front = c.wheels[k], (k < 2) == (c.kind.fwd or false) w.brakeTorque, w.radius, w.hasABS = (front and c.kind.front or c.kind.rear) * 0.5 * 0.31, 0.31, c.kind.abs or false end
  end
  cars[id] = c
  return c
end
-- What the real cars of the rivals are like. The wheels of a simple_traffic car are hard rings with ten corners: they hold (and tell) 1.1 of the ground, let go
-- suddenly and then hold far less, there is no ABS, and the front brakes lock at 40 % of the pedal. A full car has real tyres and ABS. Steering: 1.25 a second from
-- the middle to the lock in both. Orders arrive two frames late.
KINDS = {
  toy = {told = 1.1, peak = 0.92, slides = 0.7, at = 0.07, front = 20500, rear = 8600, fwd = true},
  toyrwd = {told = 1.1, peak = 0.92, slides = 0.7, at = 0.07, front = 20500, rear = 8600},
  bad = {told = 1.1, peak = 0.78, slides = 0.58, at = 0.06, front = 20500, rear = 8600, weight = 1650},
  full = {told = 1.15, peak = 1.0, slides = 0.88, at = 0.11, front = 15000, rear = 9000, abs = true, weight = 1600},
}
kindOf = os.getenv('CAR')
function Car:tyres(k, steer, thr, brk)
  self.st = self.st + clamp(steer - self.st, -4 * DT, 4 * DT)
  self.eng = (self.eng or 0) + (thr - (self.eng or 0)) * min(1, DT / 0.25)
  local H, G, h, m = DT / 20, 9.81, 0.5, self.weight
  local wf, wr = self.wf or self.vf, self.wr or self.vf
  self.bp = self.bp or 0
  local hop = self.mu * (1 - 0.12 * clamp((self.vf - 20) / 25, 0, 1)) * (k.abs and 1.03 or 1)
  local function tyre(w, vx, vy, n) -- both ways at once: a wheel that spins or stands holds nothing sideways
    local v = max(4, abs(vx))
    local sx, sy = (w - vx) / v, -vy / v
    local s = sqrt(sx * sx + sy * sy)
    if s < 1e-6 then return 0, 0 end
    local mu = s < k.at and s / k.at * (2 - s / k.at) or 1 - (1 - k.slides / k.peak) * min(1, (s - k.at) / 0.15)
    local f = mu * k.peak * hop * n
    return f * sx / s, f * sy / s
  end
  local press = max(0, -(self.fz or 0))
  for _ = 1, 20 do
    self.bp = self.bp + clamp(brk - self.bp, -H / 0.04, H / 0.04)
    self.d = self.d + clamp(self.st * LOCK - self.d, -1.25 * LOCK * H, 1.25 * LOCK * H)
    local watts = self.engine.maxPower * self.engine.outputTorqueState * 745.7 * 0.82
    local moved = m * (self.axl or 0) * h / (LF + LR)
    local all = m * (G + press)
    local nf, nr = max(300, all * LR / (LF + LR) - moved), max(300, all * LF / (LF + LR) + moved)
    local c, s = cos(self.d), sin(self.d)
    local vyf, vyr = self.vr + LF * self.r, self.vr - LR * self.r
    local fxf, fyf = tyre(wf, self.vf * c + vyf * s, vyf * c - self.vf * s, nf)
    local fxr, fyr = tyre(wr, self.vf, vyr, nr)
    local function spin(w, f, stop, pull, n)
      local lim = k.abs and min(stop, k.peak * hop * n * 0.93) or stop
      w = w + (pull - f) / 34 * H
      local b = lim / 34 * H
      return w > b and w - b or w < -b and w + b or 0
    end
    local drive = self.eng * min(m * 9, watts / max(8, abs(k.fwd and wf or wr)))
    wf, wr = spin(wf, fxf, k.front * self.bp, k.fwd and drive or 0, nf), spin(wr, fxr, k.rear * self.bp, k.fwd and 0 or drive, nr)
    local ax, ay = (fxf * c - fyf * s + fxr) / m, (fyf * c + fxf * s + fyr) / m
    self.axl, self.ay = ax, ay
    self.r = self.r + ((fyf * c + fxf * s) * LF - fyr * LR) / (IZ * m) * H
    local sx, sy = sin(self.h), cos(self.h)
    local vf = self.vf + (ax + self.vr * self.r - 0.00045 * self.vf * abs(self.vf) - 0.1 * (self.vf > 0 and 1 or -1)) * H
    self.vr = self.vr + (ay - self.vf * self.r) * H
    self.vf = vf
    self.h = self.h + self.r * H
    self.x, self.y = self.x + (sx * self.vf + sy * self.vr) * H, self.y + (sy * self.vf - sx * self.vr) * H
  end
  self.wf, self.wr, self.thr, self.brk = wf, wr, self.eng, self.bp
  -- as the game reports them: a rolling wheel reads some percent too fast (the log of the recorded drive: 4 to 5 % at a steady 130 to 160 km/h), and every bump shows
  for i = 0, 3 do
    BUMP = ((BUMP or 7) * 16807) % 2147483647
    self.wheels[i].wheelSpeed = (abs(i < 2 and (k.fwd and wf or wr) or (k.fwd and wr or wf))) * ROLLS + (BUMP / 2147483647 - 0.5) * 2 * BUMPS * min(1, abs(self.vf) / 20)
  end
end
function Car:queueLuaCommand(t)
  if self.kind then self.post = self.post or {} self.post[#self.post + 1] = {t, 2} return end
  self:run(t)
end
function Car:run(t) local f = assert(loadstring(t), t) setfenv(f, self.env) f() end
function Car:getInitialLength() return self.length end
function Car:getInitialWidth() return self.width end
local function clear(_, _, d) return d end
function Car:step()
  local dx, dy = sin(self.h), cos(self.h)
  if self.post then for i = #self.post, 1, -1 do self.post[i][2] = self.post[i][2] - 1 end while self.post[1] and self.post[1][2] <= 0 do self:run(table.remove(self.post, 1)[1]) end end
  if self.env.beamforspeed_racer then self.env.beamforspeed_racer.updateGFX(DT) end
  self.age = (self.age or 0) + DT
  if self.age > 1 then self.cmd = nil end
  if self.stuck then self.vf, self.vr, self.r = 0, 0, 0 return end
  local e = self.e or {} self.e = e
  e.x, e.y, e.dx, e.dy, e.speed, e.side, e.width, e.length, e.nx, e.ny, e.nz, e.level = self.x + dx * self.length / 2, self.y + dy * self.length / 2, dx, dy, self.vf, self.vr, self.width, self.length, dx, dy, 0, true
  local told_ = self.mu * (self.kind and self.kind.told or 1)
  e.rawGrip = told_ e.grip = self.P.grip(told_, self.vf)
  local steer, thr, brk = 0, 0, 0
  self.fx, self.fy, self.fz = 0, 0, 0
  if self.cmd then
    local how, a, b, want = Driver.step(self.drv, e, self.cmd, clear, DT, nop)
    if how == 'pedals' then steer, thr, brk = a, max(0, b), max(0, -b) self.back = self.kind and b < 0 and self.vf < 0.5 or self.kind and b <= 0 and self.back if self.back then thr, brk = -brk, 0 end else self.back = nil
      e.dodge = self.drv.doing ~= 'driving' or abs(self.drv.shift or 0) > 0.15
      steer, thr, brk = self.P.follow(e, a, b, want, DT) self.P.push(e, want, steer, DT)
      if want > self.vf + 3 then self.P.kick(e, want, DT) end end
  else brk = self.vf > 14 and 0.2 or 0 end
  if self.kind then return self:tyres(self.kind, steer, thr, brk) end
  self.st = self.st + clamp(steer - self.st, -4 * DT, 4 * DT)
  self.thr, self.brk = self.thr + (thr - self.thr) * min(1, DT / 0.15), self.brk + (brk - self.brk) * min(1, DT / 0.08)
  local H = DT / 5
  for _ = 1, 5 do
    self.d = self.d + (self.st * LOCK - self.d) * min(1, H / LAG)
    local v, n = max(1, self.vf), 9.81
    local watts = self.engine.maxPower * self.engine.outputTorqueState * 745.7 * 0.82 / self.weight
    local ax = self.thr * min(8, watts / max(v, 9)) - self.brk * 1.05 * self.mu * n * (self.vf > 0 and 1 or 0)
    ax = clamp(ax, -self.mu * n, self.mu * n * 0.62) -- two driven wheels
    local moved = ax * 0.55 / (LF + LR)
    local nf, nr = n * LR / (LF + LR) - moved, n * LF / (LF + LR) + moved
    local back = self.brk > 0.05 and 0.62 or 0.9
    local keepF, keepR = sqrt(max(0.06, 1 - min(1, (ax * (2 - back) / (self.mu * n)) ^ 2) * 0.94)), sqrt(max(0.06, 1 - min(1, (ax * back / (self.mu * n)) ^ 2) * 0.94))
    local af, ar = self.d - atan2(self.vr + LF * self.r, v), -atan2(self.vr - LR * self.r, v)
    local ff, fr = self.mu * 0.94 * nf * sin(1.35 * math.atan(STIFF * af)) * keepF, self.mu * 1.04 * nr * sin(1.35 * math.atan(STIFF * ar)) * keepR
    self.ay = ff + fr
    self.r = self.r + (ff * LF - fr * LR) / IZ * H
    self.vr = self.vr + (self.ay - self.vf * self.r) * H
    self.vf = max(0, self.vf + (ax + self.fx * dx + self.fy * dy - 0.00045 * self.vf ^ 2 - 0.1 + self.vr * self.r - abs(ff) * abs(sin(self.d))) * H)
    self.h = self.h + self.r * H
    local sx, sy = sin(self.h), cos(self.h)
    self.x, self.y = self.x + (sx * self.vf + sy * self.vr) * H, self.y + (sy * self.vf - sx * self.vr) * H
  end
  for k = 0, 3 do self.wheels[k].wheelSpeed = self.vf end
end

-- flat open ground on all sides: down from the eye it is as far as the eye is high (all roads of this world lie at 0), along it nothing is in the way
local gates = 0
FS = {fileExists = function() return true end, directoryExists = function() return true end, findFiles = function() local l = {} for i = 1, 99 do l[i] = "x" end return l end} loadJsonMaterialsFile = nop be = be or {} be.getSurfaceHeightBelow = be.getSurfaceHeightBelow or function() return 0 end
do local things = {} -- the finish gate
  createObject = function() return {setField = nop, registerObject = nop, setPosRot = nop, setScale = nop, delete = function(s) things[s.n] = nil gates = gates - 1 end, getId = function(s) gates = gates + 1 s.n = #things + 1 things[s.n] = s return s.n end} end
  scenetree = {findObject = nop, findObjectById = function(i) return things[i] end} GATE = things
  settings = settings or {getValue = function() return false end}
  ColorF = ColorF or function() return {} end quatFromDir = quatFromDir or function() return {x = 0, y = 0, z = 0, w = 1} end end
castRayStatic = function(from, dir, far) return dir.z < -0.5 and min(far, from.z) or far end
core_camera = core_camera or {getPosition = function() return vec3(0, 0, 500) end, getForward = function() return vec3(0, 0, -1) end} -- from above everything is seen: nobody is put anywhere
local heard, money, crimes, guides, busyNow, backs, takes = {}, 0, 0, {}, nil, 0, 0
local key, noCar, style, hisRatio, reply = 'r1', false, 'wild', 210, nil
map = {objects = {}, getGraphpath = function() return {graph = graph, positions = pos, radius = radius} end, getRoadRules = function() return {} end,
  findClosestRoad = function(p) return nearest(p.x, p.y) end}
getObjectByID = function(id) return cars[id] end
local races = require('/lua/ge/extensions/beamforspeed/races')

local W = {me = {}, cars = {}, cops = {}, touching = {}, chase = {on = false}, road = {}, time = 0}
local rivalEntry = {kind = 'racer', key = 'r1', model = 'bx_sport_coupe', length = 4.6, width = 1.85}
local traffic = {
  racer = function(k) assert(k) return {style = style, model = 'bx_sport_coupe', ratio = hisRatio} end,
  take = function(k)
    if noCar then return nil end
    takes = takes + 1
    local e = rivalEntry
    assert(k == e.key)
    for i, c in ipairs(W.cars) do if c == e then table.remove(W.cars, i) break end end
    newCar(77, e.x, e.y, atan2(e.dx, e.dy), e.speed, 165, 1250)
    return 77, e.x, e.y, e.z, e.dx, e.dy, e.speed
  end,
  giveBack = function(id, kind) assert(id == 77 and kind == 'racer') backs = backs + 1 return 'r2' end,
}
local tones = {}
local services = {ear = function(name) tones[#tones + 1] = name end, say = function(t, tone) assert(type(t) == 'string') heard[#heard + 1] = t if LOG then print(string.format('      %6.1f  %s', W.time, t)) end end, earn = function(a, w) assert(a > 0 and w) money = money + a end,
  pay = function() return true end, guide = function(x, y, z, n) guides[#guides + 1] = n or false if x then assert(x == x and z and n) end end, crime = function(k, x, y) assert(k == 'racing' and x and y) crimes = crimes + 1 end, wanted = nop,
  busy = function(n) if busyNow and n and busyNow ~= n then return false end busyNow = n return true end, traffic = traffic, random = dice}

-- The player: on the line of the race, as fast as this car and driver can. how: {ratio, brave = part of the grip, power = part of the engine, l}
local P = {}
local function place(r, s, l, v) P.r, P.s, P.l, P.v, P.time = r, s, l or 0, v, 0 local x, y, z, dx, dy = r:at(s, P.l) local m = W.me m.id, m.x, m.y, m.z, m.dx, m.dy, m.speed, m.length, m.width, m.damage, m.slide, m.air, m.ratio = 5, x, y, z, dx, dy, v, 4.5, 1.85, 0, 0, false, P.ratio end
local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')
local function player(how)
  local info, m = races.info(), W.me
  if info.track and info.track ~= P.r and not how.own then -- the race goes on on another line
    local s = info.track:place(m.x, m.y)
    if s then P.r, P.s = info.track, s end
  end
  local r = P.r
  local corner = roadnet.cornerSpeed(r, routes.raceLine, P.s, P.v, how.brave or 0.9)
  local want = min(how.top or 90, corner)
  local a = want > P.v and min(7, 745.7 * (P.ratio or 200) / 1000 * 0.82 * (how.power or 1) / max(P.v, 9) - 0.00045 * P.v ^ 2, (want - P.v) * 2) or max(-8.5, (want - P.v) * 3)
  P.v = max(0, P.v + a * DT)
  P.s = P.s + P.v * DT
  local to = how.l or r:raceAt(P.s)
  local c, p = cars[77], info.pilot
  if c and p and p.l and (c.x - m.x) ^ 2 + (c.y - m.y) ^ 2 < 22 ^ 2 and info.way == r then -- past him, not through him
    local half = max(0, r:halfAt(P.s) - 1)
    P.side = P.side or (p.l > 0 and -1 or 1)
    to = clamp(p.l + 2.7 * P.side, -half, half)
  else P.side = nil end
  P.l = P.l + clamp(to - P.l, -3.5 * DT, 3.5 * DT)
  local x, y, z, dx, dy = r:at(P.s, P.l)
  m.x, m.y, m.z, m.dx, m.dy, m.speed = x, y, z, dx, dy, P.v
end

-- other cars on the player's line, both ways, who do not look out for anybody
local function civilians(r, from, per, random)
  local out = {}
  local s = from
  while s < r.length - 50 do
    s = s + (30 + random() * 140) * 10 / per
    local way = random() < 0.5 and 1 or -1
    if s < r.length - 20 then out[#out + 1] = {key = 'c' .. #out, id = #out % 3 == 0 and 200 + #out or nil, kind = 'civil', r = r, s = s, way = way, speed = min(r:limitAt(s), 25) * (0.75 + random() * 0.3), length = 4.6, width = 1.9, z = 0} end
  end
  return out
end
local function moveCivilians(list)
  for i = #list, 1, -1 do
    local c = list[i]
    c.cruise = c.cruise or c.speed
    local _, _, _, ax, ay = c.r:at(c.s, 0)
    local _, _, _, bx, by = c.r:at(c.s + 14 * c.way, 0)
    local top = sqrt(2.8 * 14 / max(0.02, abs(atan2(ax * by - ay * bx, ax * bx + ay * by)))) -- they go round bends as people do
    c.speed = c.speed + clamp(min(c.cruise, max(4, top)) - c.speed, -5 * DT, 2 * DT)
    c.s = c.s + c.speed * c.way * DT
    if c.s < 5 or c.s > c.r.length - 5 then table.remove(list, i) else
      local lo, hi = c.r:ownAt(c.s)
      local l = (lo + hi) * 0.5
      if not c.r:twoWay(c.s) then c.way = 1 end
      if c.way < 0 then l = -l end
      local x, y, z, dx, dy = c.r:at(c.s, l)
      c.x, c.y, c.z, c.dx, c.dy = x, y, z, dx * c.way, dy * c.way
    end
  end
end

-- one frame of everything. Returns the car of the rival if there is one
local HUD = {}
local stats
local function frame(how, civ)
  W.time = W.time + DT
  player(how)
  if civ then moveCivilians(civ) end
  local c = cars[77]
  if c then
    c:step()
    local o = map.objects[77] or {pos = vec3(), vel = vec3(), dirVec = vec3()}
    map.objects[77] = o
    local sx, sy = sin(c.h), cos(c.h)
    local n1, n2 = nearest(c.x, c.y)
    if n1 then c.z = pos[abs(pos[n1].x - c.x) + abs(pos[n1].y - c.y) < abs(pos[n2].x - c.x) + abs(pos[n2].y - c.y) and n1 or n2].z end
    o.pos:set(c.x, c.y, c.z or 0) o.dirVec:set(sx, sy, 0) o.vel:set(sx * c.vf + sy * c.vr, sy * c.vf - sx * c.vr, 0) o.damage = c.damage
  end
  for i = 1, #told do local f = assert(loadstring(told[i])) beamforspeed_races = races f() told[i] = nil end
  races.update(W, DT)
  HUD.race, HUD.prompt = nil, nil
  races.fields(HUD)
  if HUD.race then for k, v in pairs(HUD.race) do if type(v) == 'number' then assert(v == v and abs(v) < 1e6, k) end end assert(HUD.race.title and HUD.race.text and HUD.race.prize) end
  return c
end

local net
local function setup(o) -- the player 25 m behind a racer. o: {s, v, mine, his, style, back}
  races.stop()
  assert(o.net or true)
  cars, map.objects, W.cars, W.cops, W.touching, W.chase, W.busy = {}, {}, {}, {}, {}, {on = false}, nil
  told, heard, money, crimes, guides, busyNow, backs, takes = {}, {}, 0, 0, {}, nil, 0, 0
  noCar, style, hisRatio, P.ratio = false, o.style or 'wild', o.his or 210, o.mine or 210
  assert(races.start(services))
  net = routes.new(graph, pos, radius, 1)
  local r = o.route
  place(r, o.s, 2, o.v or 32)
  W.road = {limit = 20}
  local e = rivalEntry
  e.key = 'r1'
  e.x, e.y, e.z, e.dx, e.dy = r:at(o.s + (o.back or 25), 2)
  e.speed = o.hisV or o.v or 32
  W.cars[1] = e
  for _ = 1, 11 * 50 do races.update({me = {}}, DT) end -- the first seconds of the mode
end
local function lead(o) -- until a race is on: the racer drives along as traffic
  local e = rivalEntry
  local s = o.s + (o.back or 25)
  for i = 1, 20 * 50 do
    if not cars[77] then
      local slow = roadnet.cornerSpeed(o.route, routes.raceLine, s, e.speed, 0.55)
      o.pace = o.pace or e.speed
      e.speed = clamp(min(o.pace, slow), e.speed - 5 * DT, e.speed + 3 * DT)
      s = s + e.speed * DT
      e.x, e.y, e.z, e.dx, e.dy = o.route:at(s, 2)
    end
    if not o.silent and not cars[77] and i % 25 == 0 then races.action() end
    frame({top = o.rush and 90 or o.wait and races.info().phase == 'count' and 21 or o.hisV or o.v or 32}, o.civ)
    local phase = races.info().phase
    if o.till and phase == o.till or not o.till and phase == 'race' then return i * DT end
    if o.stop and o.stop(i * DT) then return end
  end
end
local function chosen(kind) -- makes the choice for the test
  local old = rules.choose
  rules.choose = function() rules.choose = old return kind end
end
local function routeFrom(n1, n2, far)
  local p, q = pos[n1], pos[n2]
  local d = sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2)
  local look = routes.new(graph, pos, radius, 1):search(p.x, p.y, (q.x - p.x) / d, (q.y - p.y) / d, n1, n2, far or 9000)
  if not look then return end
  look:more()
  local node = look:ahead(far or 9000)
  if not node then return end
  local r = routes.new(graph, pos, radius, 1):route((look:nodes(node)), nil, look.from)
  r:polish(90)
  return r
end

---------------------------------------------------------------------------------------------------
if not part or part == 'glue' then
longRoad()
local road = routeFrom(1, 2, 12000)
print(string.format('In the game\n    test road %.1f km', road.length / 1000))
do
  setup({route = road, s = 300})
  local asked
  local t = lead({route = road, s = 300, stop = function() asked = asked or HUD.prompt and HUD.prompt.text end})
  check(t and t > 2 and t < 5, string.format('from asking to GO: %.1f s, prompt "%s"', t or -1, asked or '-'))
  check(cars[77] and cars[77].flashes and cars[77].flashes > 0 and busyNow == 'race' and crimes == 0, 'he flashes his lights, nobody else may start something')
  check(cars[77].tuned > 1.3 and abs(races.info().rules.prize - rules.prize(races.info().kind, {})) >= 0, string.format('his engine is tuned: %.2f times', cars[77].tuned))
  for _ = 1, 5 do frame({}) end check(crimes == 1, 'the police hear of it once it goes')
  races.stop() check(backs == 1 and busyNow == nil and not cars[77].env.policecommand_driver.gone and cars[77].cmd == nil and cars[77].tuned == 1, 'leaving the mode: his car goes back with its own engine')
  -- the ways out before the start
  setup({route = road, s = 300}) lead({route = road, s = 300, till = 'count'})
  for _ = 1, 50 * 10 do P.v = 0 frame({top = 0}) end
  check(races.info().phase == 'none' and backs == 1 and money == 0, 'stopping before the start: no race, no cost (' .. tostring(heard[#heard]) .. ')')
  setup({route = road, s = 300}) noCar = true lead({route = road, s = 300, silent = true, stop = function(t) if t > 0.5 and t < 0.53 then races.action() end return t > 20 end}) -- he waits 16 s for his car
  check(not races.isRunning() and busyNow == nil, 'no car free: no race, nothing hangs')
  setup({route = road, s = 300}) W.busy = 'job' check(not lead({route = road, s = 300, stop = function(t) return t > 9 end}), 'nothing starts during a job')
  setup({route = road, s = 300}) W.chase = {on = true, heat = 3} check(not lead({route = road, s = 300, stop = function(t) return t > 9 end}), 'nothing starts during a chase')
  setup({route = road, s = 300, style = 'calm'}) check(not lead({route = road, s = 300, silent = true, rush = true, stop = function(t) return t > 15 end}) and takes == 0, 'nothing starts however hard the player drives behind him, as long as he does not ask')
  -- the kind of race, calling it off, once more
  setup({route = road, s = 300}) lead({route = road, s = 300, silent = true, stop = function(t) return t > 1 end})
  local kinds = {} for i = 1, #rules.ORDER + 1 do kinds[i] = races.nextKind() and (races.info().want or 'any') end
  check(table.concat(kinds, ' ') == table.concat(rules.ORDER, ' ') .. ' any', 'the other key goes through the kinds: ' .. table.concat(kinds, ' '))
  races.nextKind()
  lead({route = road, s = 340}) -- both have come a bit further
  check(races.info().kind == 'sprint' and races.info().phase == 'race' and not races.nextKind(), 'and that one it is')
  check(#GATE == 4 and not GATE[3].hidden, 'the gate stands at the finish')
  do -- his way on the small map
    local track, s, stop = races.road()
    local x, y = track:at(s, track:raceAt(s))
    check(sqrt((x - W.me.x) ^ 2 + (y - W.me.y) ^ 2) < 12 and stop > s and stop <= track.length, string.format('the small map gets the road of the race: %.0f m to go', stop - s))
    local small = lib('smallmap') local o, sent = small.new(), nil
    small.update(o, 1, track, s, stop, nil, vec3, function(p) sent = p end)
    check(sent and #sent >= 4 and #small.rest(o) > 10, #sent / 2 .. ' points of it are enough')
  end
  do -- the column of light: over the place he goes to, it stands still while the player drives, and it is gone with the race
    local before, spots, n = debugDrawer, {}, 0
    debugDrawer = {drawCylinder = function(_, a, b) n = n + 1 spots[string.format('%.1f %.1f', a.x, a.y)] = true assert(b.z > a.z + 500 and a.x == b.x) end}
    local g = races.marks({})
    local x0 = W.me.x
    local out = {} races.marks(out)
    for _ = 1, 30 do frame({}) races.draw(0.02) end
    local kinds = 0 for k in pairs(spots) do kinds = kinds + 1 check(k == string.format('%.1f %.1f', out[#out].x, out[#out].y), 'the column of light stands at the goal: ' .. k) end
    check(n == 30 and kinds == 1, string.format('and does not come along with the car: %d pictures, %d place', n, kinds))
    debugDrawer = before
  end
  for _ = 1, 20 do frame({}) end
  races.hold(true) for _ = 1, 20 do frame({}) end local part = HUD.race.quit.part check(races.hold(false) and part > 0.2 and part < 0.7, 'letting go of the key early: it goes on')
  for _ = 1, 5 do frame({}) end check(HUD.race.quit.part == 0 and races.isRunning(), 'nothing left of it')
  races.hold(true) for _ = 1, 55 do frame({}) end races.hold(false)
  check(not races.isRunning() and not races.result() and money == 0, 'held for a second: over, without a page (' .. tostring(heard[#heard]) .. ')')
  for _ = 1, 100 do frame({}) end check(races.info().phase == 'none' and busyNow == nil and backs == 1 and GATE[3].hidden, 'he goes back into the traffic, the gate is gone')
  local e, c = rivalEntry, W.me cars[77] = nil e.key, e.x, e.y, e.speed = 'r2', c.x + c.dx * 20, c.y + c.dy * 20, 20 e.dx, e.dy = c.dx, c.dy W.cars[1] = e
  frame({}) races.action() frame({}) check(races.info().phase == 'plan', 'and can be asked again at once')
  races.stop() check(gates == 0, 'nothing of the gate is left behind') races.start(services) for _ = 1, #rules.ORDER do setup({route = road, s = 300}) for _ = 1, 3 do frame({}) end if races.info().want then races.nextKind() end end
  -- a wild one challenges
  local function dare(yes)
    setup({route = road, s = 300, v = 24, back = -25, hisV = 27})
    local e, s, was = rivalEntry, 275, false
    seed = 5
    for i = 1, 50 * 25 do
      if not cars[77] then s = s + 27 * DT e.x, e.y, e.z, e.dx, e.dy = road:at(s, 2) end
      if yes and was and races.info().phase == 'dare' then races.action() end
      frame({top = 24, l = 2})
      if races.info().phase == 'dare' then was = true elseif was and races.info().phase == 'race' then return true, was elseif was and races.info().phase == 'none' then return false, was end
      if not cars[77] and s > P.s + 30 then races.stop() races.start(services) for _ = 1, 11 * 50 do races.update({me = {}}, DT) end s = P.s - 25 end
    end
    return nil, was
  end
  local a, was = dare(true) check(a == true and was, 'a wild one comes from behind, the player takes it: race')
  a, was = dare(false) check(a == false and was and backs == 1, 'the player does not: he goes his way')
end

print('Races to the end')
do
  -- mine, his: hp per tonne. how: the player. Returns what came out
  local function play(kind, o)
    chosen(kind)
    local s0 = o.s or 300
    setup({route = road, s = s0, mine = o.mine, his = o.his, style = o.style})
    lead({route = road, s = s0, wait = o.wait, rush = o.rush})
    local got = races.info()
    if got.phase ~= 'race' then return 'no start', heard[#heard] end
    if not tones.checked then tones.checked = true check(#tones == 0 and #honks >= 3, 'three honks and no tones: ' .. #honks) end
    local seenKind = got.kind
    local t, res, offs = 0, nil, 0
    repeat
      t = t + DT
      local how = type(o.how) == 'function' and o.how(t, races.info()) or o.how or {}
      if o.each then o.each(t, races.info()) end
      local c = frame(how)
      if c then local _, _, _, over = nearest(c.x, c.y) local q = races.info() if q.way and q.pilot.l then over = min(over, abs(q.pilot.l) - q.way:halfAt(q.pilot.s)) end if over > 0.5 and not c.stuck then offs = offs + DT if LOG and floor(t * 50) % 10 == 0 then local i = races.info() print(string.format('      off t %.1f %.0f km/h given %.0f s %.0f of %.0f l %.1f q %.1f shift %.1f over %.1f slide %.2f [%s|%s]', t, c.vf * 3.6, i.pilot.cmd and i.pilot.cmd.speed * 3.6 or 0, i.pilot.s or -1, i.way.length, i.pilot.l or 0, i.way:raceAt(i.pilot.s or 0), i.pilot.shift, over, atan2(c.vr, max(1, c.vf)), i.pilot.why or '', c.drv.doing)) end end end
      res = races.result()
    until res or t > 420
    local shown = res and res.title
    for _ = 1, 50 * 7 do frame({top = 20}) end
    local ended = not races.isRunning() and races.info().phase == 'none' and busyNow == nil and guides[#guides] ~= nil and guides[#guides] == false or not rules.KINDS[seenKind].goal
    return res and (res.won and 'won' or 'lost') or 'never', res and res.why, t, offs, ended and backs == 1, seenKind, res, shown
  end
  local function is(kind, name, o, want, why, as)
    local how, reason, t, offs, clean, seen, res = play(kind, o)
    check((not want and how ~= 'never' or how == want) and (not why or reason == why) and clean and (offs or 0) < 0.4 and seen == (as or kind) and (how == 'won') == (money > 0) and #res.rows >= 4,
      string.format('%-7s %-26s %-5s %-24s %4.0f s  $%d%s%s', kind, name, how, reason or '', t or 0, money, (offs or 0) > 0 and string.format('  off the road %.1f s', offs) or '', clean and '' or '  NOT CLEANED UP'))
  end
  is('sprint', 'stronger car', {mine = 380, his = 200, how = {brave = 1}}, 'won')
  is('sprint', 'weak car, careful player', {mine = 110, his = 260, how = {brave = 0.45}}, 'lost') -- his engine is held back to about the player's: it is the driving that counts
  is('run', 'stronger car', {mine = 380, his = 200, how = {brave = 1}}, 'won')
  is('run', 'weak car, careful player', {mine = 110, his = 260, how = {brave = 0.45}}, 'lost')
  is('lead', 'stronger car', {mine = 380, his = 200, how = {brave = 1}}, 'won')
  is('lead', 'weak car, careful player', {mine = 110, his = 260, how = {brave = 0.45}}, 'lost')
  is('outrun', 'stronger car', {mine = 480, his = 170, how = {brave = 1.05}}, 'won')
  is('outrun', 'even', {mine = 170, his = 210, how = {brave = 0.62}}, 'lost')
  is('tail', 'even', {mine = 230, his = 210, how = function(_, i) return {brave = 1, top = max(8, (i.his.speed or 20) + ((i.state.gap or 0) < -25 and 6 or -2))} end}, 'won')
  is('tail', 'weak car, careful player', {mine = 110, his = 280, how = {brave = 0.3}}, 'lost', 'He got away')
  is('duel', 'stronger car', {s = 2900, mine = 330, his = 110}, 'won', 'You were faster')
  is('duel', 'weak car', {s = 2900, mine = 110, his = 260, how = {top = 30}}, 'lost', 'He was faster')
  do -- the top speed race: nobody lifts before the line
    local most, atLine = 0, nil
    play('duel', {s = 2900, mine = 260, his = 260, each = function(_, i) if i.phase == 'race' and i.state and i.state.his then most, atLine = max(most, i.his.speed), i.his.speed end end}) -- the last one is the one over the line
    check(atLine and atLine > most - 0.3, string.format('duel: he is at %.0f km/h over the line, his fastest was %.0f', (atLine or 0) * 3.6, most * 3.6))
  end
  is('catch', 'stronger car', {mine = 380, his = 170, how = {brave = 1.08}, wait = 14}, 'won', 'You caught him')
  is('catch', 'did not wait', {mine = 380, his = 200, how = {brave = 1}, rush = true}, 'won', nil, 'sprint')

  print('Things that happen on the way')
  local function at(time, f) local done return function(t, i) if t > time and not done then done = true f(i) end end end
  is('sprint', 'reset', {each = at(5, function() P.v = 0 P.s = P.s - 60 end)}, 'lost', 'You reset your car')
  is('sprint', 'repaired', {each = function(t) W.me.damage = t < 5 and 3000 or 0 end}, 'lost', 'You reset your car')
  is('sprint', 'other car', {each = at(5, function() W.me.id = 6 end)}, 'lost', 'You left your car')
  is('sprint', 'busted', {each = at(5, function() races.onBusted() end)}, 'lost', 'Busted')
  is('sprint', 'player stops', {how = function(t) return {top = t > 5 and 0 or 90} end}, 'lost')
  is('sprint', 'he crashes by himself', {mine = 150, how = {brave = 0.6}, each = at(8, function() cars[77].stuck = true end)}, 'won', 'He is stuck')
  local aside = routeFrom(60, 270, 700) -- the second side road
  P.off, P.seen = nil, 0
  is('outrun', 'the player turns off', {mine = 420, his = 90, s = 1700, how = function(t, i) -- into the side road, and he comes after
    if not P.off then
      local s = aside:place(W.me.x, W.me.y)
      if s and s > 2 and s < 40 and (W.me.x - pos[60].x) ^ 2 + (W.me.y - pos[60].y) ^ 2 < 30 ^ 2 then P.r, P.s, P.off = aside, s, true end
    elseif i.way and i.his.x then
      local s, l = aside:place(i.his.x, i.his.y)
      if s and s > 100 and s < aside.length - 100 and abs(l) < 5 then P.seen = P.seen + DT end
    end
    if LOG and floor(t * 50 + 0.5) % 50 == 0 then print(string.format('      %.0f me %.0f of %s gap %.0f way %.0f his %.0f km/h mine %.0f sMe %s', t, P.s, P.off and 'aside' or 'road', i.state.gap or 0, i.way.length, (i.his.speed or 0) * 3.6, P.v * 3.6, tostring(i.state.apart))) end
    return {own = P.off, brave = 0.8, top = P.off and 24 or P.r and (W.me.x - pos[60].x) ^ 2 + (W.me.y - pos[60].y) ^ 2 < 110 ^ 2 and 22 or 54}
  end}, nil)
  check(P.off and P.seen > 1, string.format('        he turned off as well: %.1f s on the side road', P.seen))
  is('lead', 'police come, a calm one', {style = 'calm', mine = 150, how = {brave = 0.6}, each = at(3, function() W.chase = {on = true, heat = 5} end)}, 'won', 'He backs out, too much police')
  W.chase = {on = false}
  setup({route = road, s = 300}) chosen('sprint') lead({route = road, s = 300}) for _ = 1, 100 do frame({}) end
  cars[77], map.objects[77] = nil, nil for _ = 1, 120 do frame({}) end
  check(races.result() and money > 0 and not races.isRunning(), 'his car is gone: the race is over, nothing hangs')
  do -- the game's place of a car is not its middle: here his is 0.6 m beside it and mine 1 m in front of it
    setup({route = road, s = 300}) chosen('sprint') lead({route = road, s = 300})
    for _ = 1, 400 do frame({top = 0}) end -- standing, so that only the place changes
    local i, m = races.info(), W.me
    local h, plain = i.his, i.state.me
    traffic.middle = function(id, x, y) if id == 77 then return x + 0.6 * h.dy, y - 0.6 * h.dx end return x - m.dx, y - m.dy end
    for _ = 1, 20 do frame({top = 0}) end
    local ox, oy = h.x - map.objects[77].pos.x, h.y - map.objects[77].pos.y
    check(i.phase == 'race' and abs(sqrt(ox * ox + oy * oy) - 0.6) < 0.01, string.format('he measures from the middle of his car, %.2f m beside the place the game says', sqrt(ox * ox + oy * oy)))
    check(abs(i.state.me - plain - 1) < 0.05, string.format('and the line waits for the front of mine: %.2f m further than from the place the game says', i.state.me - plain))
    traffic.middle = nil
    races.stop() races.start(services)
  end
end
end

---------------------------------------------------------------------------------------------------
if not part or part == 'drive' then
local name = os.getenv('WORLD') or 'east'
local D = dofile('dev_tests/world_' .. name .. '.lua')
local links = {}
for _, e in ipairs(D.edges) do links[#links + 1] = {e[1], e[2], e[3], e[4], e[5]} end
world(D.nodes, links)
print('A rival on the real roads of ' .. name .. ', with traffic that does not look out for him')
local sum = {time = 0, metres = 0, off = 0, offs = 0, hits = 0, hard = 0, runs = 0, done = 0, spins = 0, met = 0, slow = 0, jumps = 0}
local T0, T1 = tonumber(os.getenv('T0') or 999), tonumber(os.getenv('T1') or 999)
local wanted = tonumber(os.getenv('RUNS') or 14)
local only = tonumber(arg[2])
local tries = 0
seed = tonumber(os.getenv('SEED') or 11)
local function pickRoad()
  for _ = 1, 400 do
    tries = tries + 1
    local e = links[1 + floor(dice() * #links)]
    if e and radius[e[1]] >= 3 and radius[e[2]] >= 3 and (e[4] or 1) >= 0.5 then
      local r = routeFrom(e[1], e[2], 3600)
      if r and r.length > 2300 then return r end
    end
  end
end
local base = seed
for n = 1, wanted do
  seed = base * 1000 + n * 7919 -- every race can be repeated by itself
  local r = pickRoad()
  if not r then break end
  local mine, his = 140 + dice() * 200, 150 + dice() * 150
  local s1 = 40
  chosen('sprint')
  local wild = n % 2 == 0
  setup({route = r, s = s1, v = 18, hisV = 18, mine = mine, his = his, style = wild and 'wild' or 'calm'})
  W.road = {limit = 13}
  local civ = os.getenv('EMPTY') and {} or civilians(r, 260, 8, dice)
  for _, c in ipairs(civ) do W.cars[#W.cars + 1] = c end
  local function sync() for i = #W.cars, 1, -1 do local c = W.cars[i] if c.kind == 'civil' and c.gone then table.remove(W.cars, i) end end end
  if not only or only == n then
  moveCivilians(civ)
  local t0 = lead({route = r, s = s1, v = 18, hisV = 18, civ = civ})
  if not t0 then print(string.format('  %2d  did not start: %s', n, tostring(heard[#heard]))) else
    local t, off, offs, hits, hard, met, top, spins, on, res, travelled, worst, why, slow, spun = 0, 0, 0, 0, 0, 0, 0, 0, true, nil, 0, 0, {}, 0, false
    local c = cars[77]
    local px, py = c.x, c.y
    local i0 = races.info()
    local goal = i0.track.goalS or i0.track.length
    for _, q in ipairs(civ) do q.hit = nil end
    local arrived
    repeat
      t = t + DT
      if os.getenv('PUSH') and floor(t / 15) > floor((t - DT) / 15) then c.vr, c.r = c.vr + 3 * os.getenv("PUSH"), c.r - 1 * os.getenv("PUSH") end -- somebody hits his back corner every 15 s
      -- the player does not have to look out for anybody here, so he stays with the rival: near enough that nobody gives up
      local st = races.info().state
      local behind = -(st and st.gap or 0)
      frame({brave = 1.1, top = clamp(c.vf + (behind - 25) * 0.3, 0, 90)}, civ)
      sync()
      local info = races.info()
      travelled = travelled + sqrt((c.x - px) ^ 2 + (c.y - py) ^ 2) px, py = c.x, c.y
      top = max(top, c.vf)
      local _, _, _, over = nearest(c.x, c.y) -- beside the road: so far from the straight pieces between the points of the map, and from the road with its bows too
      if info.way and info.pilot.l then over = min(over, abs(info.pilot.l) - info.way:halfAt(info.pilot.s)) end
      worst = max(worst, over)
      if over > 0.4 then off = off + DT if on then offs = offs + 1 on = false
        if LOG then print(string.format('      OFF t %.1f %.0f km/h given %.0f at %.0f %.0f s %.0f of %.0f over %.1f slide %.2f [%s|%s] shift %.1f', t, c.vf * 3.6, info.pilot.cmd.speed * 3.6, c.x, c.y, info.pilot.s or -1, goal, over, atan2(c.vr, max(1, c.vf)), info.why or '', c.drv.doing, info.pilot.shift)) end end
      elseif over < -0.2 then on = true end
      if c.vf < 6 then slow = slow + DT end
      if info.why then why[info.why] = (why[info.why] or 0) + DT end
      if abs(atan2(c.vr, max(3, c.vf))) > 0.6 and c.vf > 5 then if not spun then spins = spins + 1 end spun = true elseif abs(c.vr) < 0.5 then spun = false end
      for _, q in ipairs(civ) do
        local rx, ry = q.x - c.x, q.y - c.y
        if rx * rx + ry * ry < 45 then
          if not q.near then met, q.near = met + 1, true end
          local fx, fy = sin(c.h), cos(c.h)
          if not q.hit and abs(rx * fx + ry * fy) < 4.4 and abs(rx * fy - ry * fx) < 1.75 then
            q.hit, hits = true, hits + 1
            local dv = sqrt((fx * c.vf - q.dx * q.speed) ^ 2 + (fy * c.vf - q.dy * q.speed) ^ 2)
            if dv > 10 then hard = hard + 1 end
            if LOG then print(string.format('      HIT t %.1f %.0f km/h, %s at %.0f, s %.0f  l %.1f shift %.1f wish %.1f half %.1f [%s|%s]', t, c.vf * 3.6, q.way > 0 and 'same way' or 'oncoming', q.speed * 3.6, info.pilot.s or -1, info.pilot.l or 0, info.pilot.shift, info.pilot.wish, info.way and info.pilot.s and info.way:halfAt(info.pilot.s) or 0, info.why or '', c.drv.doing)) end
          end
        end
      end
      if t > T0 and t < T1 and floor(t * 50 + 0.5) % 8 == 0 then -- env T0, T1: every detail of these seconds
        local p, ps, w, q, near = info.pilot, c.P.state(), info.way, info.pilot.cars, ''
        local fx, fy = sin(c.h), cos(c.h)
        for i = 1, #q, 6 do local rx, ry = q[i] - c.x, q[i + 1] - c.y near = near .. string.format('(%.0f,%.1f v%.0f)', rx * fx + ry * fy, rx * fy - ry * fx, q[i + 4] * (q[i + 2] * fx + q[i + 3] * fy)) end
        print(string.format('   t %.2f s %.0f v %.1f give %.1f l %.1f q %.1f/%.1f half %.1f sh %.2f w %.1f st %.2f thr %.2f brk %.2f ay %.1f able %.2f ask %.3f turn %.3f slide %.2f over %.1f [%s|%s] %s', t, p.s or -1, c.vf, p.cmd.speed or 0, p.l or 0, w:raceAt(p.s), w:raceAt(p.s + c.vf), w:halfAt(p.s),
          p.shift, p.wish, c.st, c.thr, c.brk, c.ay or 0, ps.able or 0, ps.asked or 0, ps.turning or 0, atan2(c.vr, max(1, c.vf)), over, p.why, c.drv.doing, near))
      end
      if (info.state and info.state.his or 1) <= 0 then arrived = arrived or t end
      local x = races.result() res = res or x
      if res and not arrived and not cars[77].cmd then break end
    until arrived or t > 260 or res and races.info().phase == 'none'
    local done = arrived ~= nil
    sum.time, sum.metres, sum.off, sum.offs, sum.hits, sum.hard, sum.runs, sum.done, sum.spins, sum.met, sum.slow = sum.time + t, sum.metres + travelled, sum.off + off, sum.offs + offs, sum.hits + hits, sum.hard + hard, sum.runs + 1, sum.done + (done and 1 or 0), sum.spins + spins, sum.met + met, sum.slow + slow
    local w = {} for k, v in pairs(why) do w[#w + 1] = string.format('%s %.0f', k, v) end
    print(string.format('  %2d %-4s %3.0f hp/t %4.1f km  %4.0f s  avg %3.0f top %3.0f km/h  off %d (%.1f s, %.1f m)  hits %d of %d  spins %d  %s  [%s]', n, style, his, travelled / 1000, t, travelled / t * 3.6, top * 3.6, offs, off, max(0, worst), hits, met, spins, res and res.title .. ': ' .. res.why or done and 'he finished' or 'NOT FINISHED', table.concat(w, ', ')))
  end end
end
print(string.format('  ALL %d races, %d reached the end, %.1f km, average %.0f km/h, off the road %.1f times per 10 km (%.1f %% of the time), %d touches with %d cars met (%d hard), spins %d, crawling %.1f %%', sum.runs, sum.done, sum.metres / 1000, sum.metres / sum.time * 3.6, sum.offs / sum.metres * 10000, 100 * sum.off / sum.time, sum.hits, sum.met, sum.hard, sum.spins, 100 * sum.slow / sum.time))
if sum.runs >= 6 then
  check(sum.done >= sum.runs * 0.8, 'he gets to the end')
  check(sum.off / sum.time < 0.02 and sum.offs / sum.metres * 10000 < 4, 'he stays on the road')
  check(sum.metres / sum.time * 3.6 > (name == 'snowy' and 50 or 70), 'at a believable speed')
  check(sum.hits <= sum.met * 0.08, 'he gets past the others')
end
end

---------------------------------------------------------------------------------------------------
-- Does a race start at all? A player as people drive: starts well, lifts for bends, wobbles, slides, bumps into him, drops back a little
if part == 'start' then
local name = os.getenv('WORLD') or 'east'
local D = dofile('dev_tests/world_' .. name .. '.lua')
local links = {}
for _, e in ipairs(D.edges) do links[#links + 1] = {e[1], e[2], e[3], e[4], e[5]} end
world(D.nodes, links)
print('A sloppy player on the roads of ' .. name .. ' asks for a race')
local real = {keep = traffic.keepFor}
local ways, wanted = {'key', 'horn', 'lights'}, tonumber(os.getenv('RUNS') or 60)
local tried, started, silent, unkept, refused, by, waits = 0, 0, 0, 0, 0, {}, 0
local base = tonumber(os.getenv('SEED') or 11)
local only = tonumber(arg[2])
for n = 1, wanted do
  seed = base * 1000 + n * 6007
  local r
  for _ = 1, 400 do
    local e = links[1 + floor(dice() * #links)]
    if e and radius[e[1]] >= 3 and radius[e[2]] >= 3 and (e[4] or 1) >= 0.5 then
      r = routeFrom(e[1], e[2], 3600)
      if r and r.length > 2300 then break end
      r = nil
    end
  end
  if not r then break end
  local way, v = ways[1 + n % 3], 12 + dice() * 10
  if not only or only == n then
  local held = {}
  traffic.keepFor = function(k, on) held[k] = on or nil end
  setup({route = r, s = 40, v = v, back = 15 + dice() * 30, mine = 140 + dice() * 260, his = 150 + dice() * 150, style = dice() < 0.5 and 'wild' or 'calm'})
  races.stop() money = 0
  assert(races.start(services)) -- the first seconds of the mode count too
  W.road = {limit = 13}
  local civ = civilians(r, 200, 8, dice)
  for _, q in ipairs(civ) do W.cars[#W.cars + 1] = q end
  moveCivilians(civ)
  local e, hisS, pace = rivalEntry, r:place(rivalEntry.x, rivalEntry.y), v
  local t, asks, nextAsk, factor, factorFor, drop, bump, no, reasons = 0, 0, 5 + dice() * 3, 1, 0, 3 + dice() * 6, dice() < 0.4, false, {}
  local ok, bad_
  local began, words = nil, 0
  while t < 45 do
    t = t + DT
    local i = races.info()
    if i.phase == 'race' then ok = true break end
    if began and i.phase == 'none' then bad_ = heard[#heard] break end -- it was cancelled
    if i.phase ~= 'none' and not began then began = t words = #heard end
    if not cars[77] then
      local slow = roadnet.cornerSpeed(r, routes.raceLine, hisS, e.speed, 0.55)
      e.speed = clamp(min(pace, slow), e.speed - 5 * DT, e.speed + 3 * DT)
      hisS = min(hisS + e.speed * DT, r.length - 5)
      e.x, e.y, e.z, e.dx, e.dy = r:at(hisS, 2)
    end
    -- the asking
    local pushing = way == 'driving' and not began and t > 5
    map.objects[5] = map.objects[5] or {pos = vec3(), vel = vec3(), dirVec = vec3(1, 0, 0), states = {}}
    map.objects[5].states.horn = nil
    if not began and way ~= 'driving' and t > nextAsk then
      nextAsk, asks = t + 4 + dice() * 4, asks + 1
      if way == 'key' then races.action() elseif way == 'horn' then map.objects[5].states.horn = 1 else races.onLights(5, asks % 2) end
    elseif way == 'lights' and not began and floor(t * 50) % 10 == 0 then races.onLights(5, asks % 2) end
    -- the driving
    factorFor = factorFor - DT
    if factorFor <= 0 then factorFor, factor = 0.6 + dice() * 2, 0.75 + dice() * 0.6 end
    local his = cars[77] and cars[77].vf or e.speed
    local gap = sqrt((e.x - W.me.x) ^ 2 + (e.y - W.me.y) ^ 2)
    local top
    if began then
      top = max(6, his * factor)
      if t - began > drop and t - began < drop + 3.5 then top = 7 end -- a bend gone wrong
      local h = i.his
      if h and h.x then local far = sqrt((h.x - W.me.x) ^ 2 + (h.y - W.me.y) ^ 2) if far > 60 then top = (i.state and i.state.gap or 0) > 0 and his * 0.7 or his + 12 end end
      if bump and t - began > 1 then W.me.damage, bump = (W.me.damage or 0) + 900, false W.touching = {77} end
    elseif pushing then top = max(6, his + clamp((gap - 9) * 0.5, -6, 9) + (factor - 1) * 8)
    else top = max(6, his + clamp((gap - 20) * 0.4, -5, 8) + (factor - 1) * 4) end
    P.wobble = (P.wobble or 0) + ((dice() - 0.5) * 3 - (P.wobble or 0)) * DT * 2
    frame({top = top, brave = 0.8 + 0.2 * factor, l = P.wobble}, civ)
    W.me.slide = factor > 1.25 and 0.2 or 0.02
    local key_ = races.info().key or began and 'r1'
    if began and races.info().phase ~= 'none' and not (held.r1 and W.race == 'r1') then unkept = unkept + 1 end
  end
  tried = tried + 1
  by[way] = by[way] or {0, 0}
  by[way][1] = by[way][1] + 1
  for _, h in ipairs(heard) do if h:find('Ask again') then refused = refused + 1 end end
  if ok then started, by[way][2], waits = started + 1, by[way][2] + 1, waits + t else
    if began and #heard <= words then silent = silent + 1 end
    print(string.format('  %2d %-7s %s after %.0f s: %s', n, way, began and 'CANCELLED' or 'never began', t, tostring(bad_ or heard[#heard])))
  end
  races.stop()
  for k in pairs(held) do print('  still kept: ' .. k) unkept = unkept + 1 end
  end
end
traffic.keepFor = real.keep
map.objects[5] = nil
local w = {} for _, k in ipairs(ways) do if by[k] then w[#w + 1] = string.format('%s %d of %d', k, by[k][2], by[k][1]) end end
print(string.format('  %d of %d attempts became a race (%s), %.0f s until GO on average, %d refusals on the way', started, tried, table.concat(w, ', '), waits / max(1, started), refused))
check(started >= tried * 0.9, 'at least 9 of 10')
check(silent == 0, 'none ended without a word')
check(unkept == 0, 'the traffic was told to leave him alone the whole time, and that it is over')
end

if #problems > 0 then for i = 1, min(5, #problems) do print('  LOG ' .. problems[i]) end end
check(#problems == 0, 'no trouble in the log')
print(string.format('%d ok, %d failed', good, bad))
