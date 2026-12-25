-- Tests the police gadgets: lib/gadgets.lua in small made-up chases, the part inside the cars against stand-in engines,
-- and gadgetView.lua against a stand-in for the game's drawing.
-- Run: python dev_tests/run_lua.py dev_tests/gadgets_test.lua [trace]
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
log = nop
dofile(GAME .. 'mathlib.lua')
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local gadgets = require('/lua/ge/extensions/policecommand/lib/gadgets')
local trace = arg and arg[1] == 'trace'
local failed, count = 0, 0
local function check(ok, text) count = count + 1 if not ok then failed = failed + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local sin, cos, max, min, abs, sqrt = math.sin, math.cos, math.max, math.min, math.abs, math.sqrt
math.randomseed(5)
local f = string.format

-- a car at x, y driving in direction h (0 = +y, positive = to the right)
local nextId = 0
local function car(x, y, speed, h)
  nextId = nextId + 1
  h = h or 0
  local c = {id = nextId, name = 'Alpha ' .. nextId, x = x, y = y, z = 0.7, h = h, dx = sin(h), dy = cos(h), speed = speed, length = 4.8, width = 2}
  c.vx, c.vy = c.dx * speed, c.dy * speed
  return c
end
local function turn(c, h) c.h, c.dx, c.dy = h, sin(h), cos(h) c.vx, c.vy = c.dx * c.speed, c.dy * c.speed end
local function roll(c, dt) c.x, c.y = c.x + c.vx * dt, c.y + c.vy * dt end
local function world()
  local w = {emps = 0, pulls = {}, offs = {}, nets = {}}
  w.G = {
    touch = function(s, u) -- the two boxes touch, both about in the direction of the suspect
      if w.never then return false end
      local rx, ry = u.x - s.x, u.y - s.y
      return abs(rx * s.dx + ry * s.dy) < (s.length + u.length) * 0.5 + 0.02 and abs(rx * s.dy - ry * s.dx) < (s.width + u.width) * 0.5 + 0.02
    end,
    emp = function(s, t) w.emps, w.empTime, w.empFor = w.emps + 1, t, s.id end,
    pull = function(c, x, y, z, t, police) assert(x == x and y == y and z == z) w.pulls[c.id] = {x, y, t, police} end,
    net = function(c, side, t) w.nets[#w.nets + 1] = {side, t} end,
    off = function(c) w.offs[c.id] = true end,
  }
  return w
end
local DT = 1 / 60
-- runs for some seconds; each(t) may change things or return true to stop
local function run(g, s, units, heat, seconds, each)
  local t = 0
  while t < seconds do
    t = t + DT
    if each and each(t) then return t end
    roll(s, DT)
    for _, u in ipairs(units) do roll(u, DT) end
    g:update(DT, s, units, heat)
  end
  return t
end
local function heard(g) local list = {} for e in function() return g:news() end do list[#list + 1] = e.event end return table.concat(list, ' ') end

---------------------------------------------------------------------------------------------------
print('EMP')
-- u drives up to s at so many m/s more; x: m out of line. Returns the time until the pulse, or nil
local function bump(o)
  local w, s = world(), car(0, 0, o.v or 25, o.h)
  local u = o.u or car(o.x or 0, -4.8 - (o.gap or 3), (o.v or 25) + (o.more or 4))
  local g = o.g or gadgets.new(w.G, math.random)
  if o.g then w.G = nil end
  local touched, at
  run(g, s, {u}, o.heat or 4, o.seconds or 3, function(t)
    if o.each and o.each(t, s, u) then return true end
    if not touched and w.G and w.G.touch(s, u) then touched = t s.speed = s.speed s.vx, s.vy = u.vx, u.vy end -- pushed along
    if g.stun > 0 and not at then at = t end
  end)
  return w, g, s, u, touched, at
end
do
  local w, g, s, u, touched, at = bump({gap = 8, seconds = 2.5})
  check(w.emps == 1 and w.empFor == s.id and touched and at and at - touched <= DT * 1.5, f('goes off %.0f ms after the bump from behind', (at - touched) * 1000))
  check(w.empTime == 2 and g.warnings(g)[1].kind == 'power' and g.last.result == 'hit' and g.count.emp.used == 1 and g.count.emp.hit == 1, 'HUD and counters know')
  check(heard(g) == 'emp_ready emp_hit', 'radio: ready, then on target')
  local t = run(g, s, {u}, 4, 6, function() return g.stun == 0 end)
  check(g.last.result == 'over' and w.emps == 1, f('power is back after it, and leaning on it does not fire again'))
  run(g, s, {u}, 4, 40)
  check(w.emps == 1, 'still touching 40 s later: no second pulse without a new bump')
end
for _, o in ipairs({{'below heat 4', heat = 3}, {'close behind but no touch', more = 0, gap = 1, seconds = 8}, {'side by side', u = car(2.0, 0.5, 25)}, {'from in front', u = car(0, 7, 21)}, {'a PIT on the rear corner', u = car(1.95, -3, 25)},
  {'a suspect that rolls back into it', v = -4, u = car(0, -7, 0)}, {'a suspect that hardly moves', v = 1, more = 1.5}, {'nose to nose', u = car(0, -7, 28, math.pi)}}) do
  local w, g = bump(o)
  check(w.emps == 0, 'no pulse: ' .. o[1])
end
do
  local w = bump({x = 1.2})
  check(w.emps == 1, 'a bump half to the side of the tail counts')
  w = bump({v = 60, more = 9, gap = 6})
  check(w.emps == 1, 'at 216 km/h too')
end
do -- waiting times
  local w, s, u, u2 = world(), car(0, 0, 25), car(0, -8, 28), car(0, -30, 25)
  local g = gadgets.new(w.G, math.random)
  local function again(c, seconds) -- drops back and bumps every second
    local n = w.emps
    return run(g, s, {c}, 5, seconds, function(t) c.x, c.y = s.x, s.y - 4.7 - (t % 1 < 0.5 and 3 or 0) return w.emps > n end)
  end
  again(u, 3)
  local t = again(u2, 40)
  check(w.emps == 2 and t > 19 and t < 21.5, f('another car: %.1f s later', t))
  t = again(u2, 60)
  check(w.emps == 3 and t > 29 and t < 31.5, f('the same car: %.1f s later', t))
end
do -- going for the bump
  local w, s, u = world(), car(0, 0, 25), car(0, -12, 25)
  local g = gadgets.new(w.G, math.random)
  run(g, s, {u}, 4, 0.1)
  local x, y, z, v = g:orders(u.id)
  check(g.emp and v > s.speed + 2 and v <= s.speed + 7 and y > s.y, f('the car behind closes up with %.1f m/s', (v or 0) - s.speed))
  check(g:warnings()[1].kind == 'emp' and not g:warnings()[1].level, 'you are told, without a meter')
  local t = run(g, s, {u}, 4, 8, function() return not g.emp end)
  check(t > 3.5 and t < 4.5 and w.emps == 0 and g.count.emp.beaten == 1, f('gives up after %.1f s without a touch', t))
  g = gadgets.new(w.G, math.random)
  u = car(0, s.y - 12, 25)
  run(g, s, {u}, 4, 0.5)
  u.x = 4
  run(g, s, {u}, 4, 0.1)
  check(not g.emp, 'swerving away ends it')
  g = gadgets.new(w.G, math.random)
  u = car(0, s.y - 35, 25)
  run(g, s, {u}, 5, 3)
  check(not g.emp and not g:orders(u.id), 'from far away nothing happens at all')
  g = gadgets.new(w.G, math.random)
  u = car(0, s.y - 7, 28)
  run(g, s, {u}, 5, 4, function() return g.stun > 0 and g.stun < 1.5 end)
  check(g.stun > 0, 'hit')
  s.y = s.y + 50
  run(g, s, {u}, 5, 0.1)
  check(g.stun == 0 and w.offs[s.id], 'the car is reset while it has no power: power is back')
end

---------------------------------------------------------------------------------------------------
print('Grappler')
-- Two cars with weight: the strap's pull arrives one frame late and is dropped after 0.15 s, as in the game.
-- engine: m/s2 the suspect's engine makes. steer(t): the suspect's heading. The police car follows it and brakes as asked.
local function duel(o)
  local dt = o.dt or DT
  local w, s, u = world(), car(0, 0, o.speed or 25), car(0, -(o.gap or 4) - 4.8, o.speed or 25)
  s.mass, u.mass = o.ms or 1500, o.mu or 1800
  local g = gadgets.new(w.G, math.random)
  local units = {u}
  local r = {g = g, w = w, s = s, u = u, units = units, most = 0, worst = 0, flips = 0, start = nil, pull = 0}
  local lastRate, lastGap, late = 0, nil, {}
  for i = 1, math.ceil((o.seconds or 12) / dt) do
    local t = i * dt
    if o.each and o.each(r, t, dt) then break end
    local on = g.strap and g.strap.on
    if on and not r.start then r.start, r.v0 = t, s.speed end
    if r.start and not on then r.stop = t r.v1 = s.speed break end
    local ps, pu = late[s.id], late[u.id]
    if on and o.steer then turn(s, o.steer(t - r.start)) end
    local want = math.atan2(s.x - u.x, s.y - u.y) -- the police car steers after it
    local most = 8 / max(5, u.speed) * dt -- what tyres can do
    turn(u, u.h + max(-most, min(most, want - u.h)))
    local as, au = on and (o.engine or 0) or 0, 0
    if on then as = as - 1.1 au = au - (g:wantsBrake(u.id) or 0) * 7 - 0.3 else au = max(-4, min(4, (s.speed - u.speed) * 2)) end
    if ps then
      local along = ps[1] * s.dx + ps[2] * s.dy
      r.most = max(r.most, sqrt(ps[1] ^ 2 + ps[2] ^ 2)) r.mostPolice = max(r.mostPolice or 0, sqrt(pu[1] ^ 2 + pu[2] ^ 2))
      r.worst = max(r.worst, along)
      as, au = as + along, au + pu[1] * u.dx + pu[2] * u.dy
      r.pull = r.pull + along * dt
    end
    s.speed, u.speed = max(0, s.speed + as * dt), max(0, u.speed + au * dt)
    turn(s, s.h) turn(u, u.h)
    late = {[s.id] = w.pulls[s.id], [u.id] = w.pulls[u.id]}
    roll(s, dt) roll(u, dt)
    g:update(dt, s, units, o.heat or 3)
    local p = g.strap
    if p and p.on and p.time > 1.5 then
      r.longest, r.shortest = max(r.longest or 0, p.gap), min(r.shortest or 99, p.gap)
      local rate = lastGap and (p.gap - lastGap) / dt or 0
      if rate * lastRate < 0 and abs(rate - lastRate) > 0.05 then r.flips = r.flips + 1 end
      lastRate, lastGap = rate, p.gap
    end
    if trace and p and i % 15 == 0 then print(f('    %.2f s  gap %.2f  pull %.2f  strain %.2f  brake %.2f  v %.1f %.1f', t, p.gap, p.pull, p.strain, p.brake, s.speed, u.speed)) end
  end
  return r
end
do
  local r = duel({engine = 3})
  check(r.start and r.start > 1.5 and r.start < 2, f('fires after %.2f s of aiming', r.start or 0))
  check(r.stop and r.stop - r.start > 4.5 and r.stop - r.start < 6.1, f('lets go after %.1f s', (r.stop or 0) - (r.start or 0)))
  check(r.v1 < r.v0 - 1.5 and r.v1 > r.v0 - 8, f('costs a weak car some speed: %.0f to %.0f km/h', r.v0 * 3.6, r.v1 * 3.6))
  check(r.longest < 9 and r.shortest > 1.5, f('keeps %.1f to %.1f m apart', r.shortest, r.longest))
  check(r.most <= 0.26 * 9.81 + 0.01 and r.mostPolice <= 0.45 * 9.81 + 0.01, f('pulls %.2f g at most, the police car feels %.2f g', r.most / 9.81, r.mostPolice / 9.81))
  check(r.worst <= 0.001 and r.pull < 0, 'never pushes the suspect forward')
  check(r.flips <= 6, f('does not swing: %d changes of direction', r.flips))
  local said = heard(r.g) check(said == 'grapple_aim grapple_on grapple_over' or said == 'grapple_aim grapple_on grapple_snapped', 'radio: ready, strap on, over')
  local n = r.g.count.grappler
  check(n.used == 1 and n.hit == 1, 'counters')
  local p = r.w.pulls[r.s.id]
  check(p[1] == 0 and p[2] == 0 and r.w.pulls[r.u.id][4] == true, 'the pull is off again, and marked as police for the police car')
end
for _, o in ipairs({{'15 pictures a second', dt = 1 / 15, engine = 3}, {'144 pictures a second', dt = 1 / 144, engine = 3}, {'a strong engine', engine = 6}, {'a heavy suspect', ms = 4000, engine = 2}, {'a light suspect', ms = 900, mu = 2600, engine = 3}, {'no engine', engine = 0}, {'started 7 m away', gap = 6.8, engine = 3}, {'started 2 m away', gap = 2.2, engine = 3}}) do
  local r = duel(o)
  check(r.start and r.stop and r.flips <= 8 and r.longest <= 12.5 and r.most <= 2.56 and r.worst <= 0.001, f('%s: %.1f to %.1f m, %d swings, %.0f -> %.0f km/h', o[1], r.shortest or 0, r.longest or 0, r.flips, (r.v0 or 0) * 3.6, (r.v1 or 0) * 3.6))
end
do -- energy: no engine, no brakes, no drag; the strap alone must never add any
  local w, s, u = world(), car(0, 0, 27), car(0, -9.3, 25)
  s.mass, u.mass = 1500, 1800
  local g = gadgets.new(w.G, math.random)
  g.strap = {unit = u, id = u.id, on = true, aim = 1, lost = 0, time = 0, gap = 4.5, rope = 4, speed = 0, side = 1, pull = 0, strain = 0, brake = 0}
  local function energy() return 0.5 * s.mass * s.speed ^ 2 + 0.5 * u.mass * u.speed ^ 2 end
  local start, most = energy(), 0
  local momentum = s.mass * s.speed + u.mass * u.speed
  local late = {}
  for _ = 1, 400 do
    if late[1] then s.speed, u.speed = s.speed + late[1][2] * DT, u.speed + late[2][2] * DT end
    turn(s, 0) turn(u, 0)
    late = {w.pulls[s.id], w.pulls[u.id]}
    roll(s, DT) roll(u, DT)
    g:update(DT, s, {u}, 3)
    most = max(most, energy() / start)
  end
  check(most < 1.0001, f('no energy out of nothing: %.4f of the start at most', most))
  check(abs((s.mass * s.speed + u.mass * u.speed) / momentum - 1) < 0.01 and abs(s.speed - u.speed) < 2, f('momentum stays, the difference in speed gets smaller: %.1f and %.1f m/s', s.speed, u.speed))
end
do
  local r
  for _, v in ipairs({14, 25, 40}) do -- left and right with 0.8 g, about what tyres can do
    r = duel({engine = 3, speed = v, steer = function(t) return 8 / 3.5 / v * sin(t * 3.5) end})
    check(r.stop and r.g.last.result == 'beaten' and r.stop - r.start < 2.2 and r.stop - r.start > 0.9, f('%.0f km/h: hard swerving breaks it after %.1f s', v * 3.6, (r.stop or 99) - r.start))
  end
  r = duel({engine = 3, steer = function(t) return 0.08 * sin(t * 1.2) end})
  check(r.stop - r.start > 3.9, f('without doing anything it is over after %.1f s', r.stop - r.start))
  r = duel({engine = 8})
  check(r.stop and r.stop - r.start < 4 and r.g.last.result == 'beaten' and r.v1 > r.v0 + 4, f('a strong car at full throttle keeps getting faster, %.0f -> %.0f km/h, and tears it off after %.1f s', r.v0 * 3.6, r.v1 * 3.6, r.stop - r.start))
  r = duel({engine = 3, each = function(r) r.s.boost = r.g.strap and r.g.strap.on end})
  check(r.stop and r.stop - r.start < 2 and r.g.last.result == 'beaten', f('nitrous tears it off after %.1f s', r.stop - r.start))
  local tips = {}
  r = duel({engine = 0, each = function(r) -- brakes for a second, then goes
    local p = r.g.strap
    if p and p.on then tips[p.tip or '-'] = true if p.time > 0.5 and p.time < 1.4 then r.s.speed = r.s.speed - 9 * DT elseif p.time >= 1.4 then r.s.speed = r.s.speed + 9 * DT end end
  end})
  check(r.stop and r.stop - r.start < 4 and r.g.last.result == 'beaten' and tips['FLOOR IT'] and tips.WEAVE, f('braking, then pulling away: %.1f s, and the display says when', r.stop - r.start))
  r = duel({engine = 3, speed = 10})
  check(r.v1 > r.v0 - 4, f('it does not hold a slow car on the spot: %.0f -> %.0f km/h', r.v0 * 3.6, r.v1 * 3.6))
  r = duel({engine = 3, each = function(r) if r.g.strap and r.g.strap.time > 2 then r.u.out = true end end})
  check(r.stop and r.g.last.result == 'beaten' and r.w.pulls[r.s.id][2] == 0, 'the police car is wrecked: strap gone, pull off')
  r = duel({engine = 3, each = function(r) if r.g.strap and r.g.strap.time > 2 then r.units[1] = nil end end})
  check(r.stop and not r.g.strap and r.w.pulls[r.s.id][2] == 0, 'the police car is removed while attached: the same')
  r = duel({engine = 3, each = function(r) if r.g.strap and r.g.strap.time > 2 then r.s.y = r.s.y + 60 end end})
  check(r.stop and r.g.last.result == 'beaten' and r.most <= 2.56, 'the suspect is put somewhere else: it snaps, no big pull')
  r = duel({engine = 3, each = function(r) return r.g.strap and r.g.strap.time > 2 end})
  r.g:reset()
  check(not r.g.strap and r.w.offs[r.s.id] and r.w.offs[r.u.id] and r.g:wantsBrake(r.u.id) == nil and r.g.count.grappler.hit == 1, 'reset in the middle: both cars let go, counters stay')
  r = duel({seconds = 3, each = function(r, t) if t > 0.6 then r.s.x = 3.5 end end})
  check(not r.start and r.g.count.grappler.beaten == 1 and r.g.last.result == 'beaten', 'out of line while it aims: missed')
  r = duel({seconds = 3, heat = 2})
  check(not r.start and not r.g.strap, 'nothing below heat 3')
end
do
  local w, s = world(), car(0, 0, 25)
  local u, u2 = car(0, -9, 25), car(0.4, -9, 25)
  local g = gadgets.new(w.G, math.random)
  local ons, both = {}, 0
  run(g, s, {u, u2}, 3, 45, function(t)
    if g.strap and g.strap.on and g.strap.unit ~= ons[#ons] then ons[#ons + 1] = g.strap.unit end
    if g:wantsBrake(u.id) and g:wantsBrake(u2.id) then both = both + 1 end
  end)
  local x, y, z, v = g:orders(-1)
  check(x == nil and v == nil, 'no orders for a car without a gadget')
  g = gadgets.new(w.G, math.random)
  u.x, u.y = s.x, s.y - 11
  run(g, s, {u}, 3, 0.3)
  x, y, z, v = g:orders(u.id)
  check(g.strap and x and y > s.y and z == s.z and v > s.speed and v < s.speed + 4.1, 'while it aims it is told to follow and close up')
  check(both == 0 and #ons >= 2 and ons[1] ~= ons[2], f('one strap at a time, the cars take turns (%d in 45 s)', #ons))
end

---------------------------------------------------------------------------------------------------
print('The net')
do
  local r = duel({engine = 3})
  local n, g, s = r.g.net, r.g, r.s
  check(n and n.on and (n.wheel == 'RL' or n.wheel == 'RR') and n.hold > 0.05 and n.hold <= 0.4 and not n.tied and #r.w.nets > 50 and r.w.nets[1][2] > 0.2, 'the strap is gone after its time, a rest of the net is still on ' .. (n and n.wheel or '-'))
  local h = g:hud()
  check(h.wheel == n.wheel and h.firm > 0.05 and h.firm < 0.45 and not h.tied and not h.grappler and not h.emp, 'the HUD facts say so')
  s.speed = 20 turn(s, 0)
  local t = run(g, s, {}, 5, 20, function() return not g.net end)
  check(t > 0.2 and t < 2.5 and r.w.nets[#r.w.nets][2] == 0 and g.last.result == 'off', f('72 km/h: worn through after %.1f s', t))
  check(heard(g):find('net_off') and g:warnings()[1].text == 'WHEEL IS FREE', 'and says so')
  r = duel({engine = 3, steer = function(t) return 8 / 3.5 / 25 * sin(t * 3.5) end})
  t = run(r.g, r.s, {}, 5, 20, function() return not r.g.net end)
  check(t > 0.1 and t < 1, f('strap broken by swerving: the net is gone after %.1f s', t))
  r = duel({engine = 3})
  r.s.speed = 0 turn(r.s, 0)
  t = run(r.g, r.s, {car(0, r.s.y - 9, 0)}, 5, 20, function() return not r.g.net end)
  check(t > 0.5 and t < 4.5, f('standing still: gone after %.1f s', t))
  r = duel({engine = 3})
  r.s.y = r.s.y + 80
  run(r.g, r.s, {}, 5, 0.1)
  check(not r.g.net and r.w.offs[r.s.id], 'the car is reset: net gone')
  r = duel({engine = 3}) r.g:reset()
  check(not r.g.net and r.w.offs[r.s.id], 'end of the chase: net gone')
end

---------------------------------------------------------------------------------------------------
print('All together')
do -- a long wild chase with odd things happening: no crash, no double use, pulls always inside their limits
  local w, s = world(), car(0, 0, 25)
  local units = {car(0, -9, 25), car(1, -20, 25), car(0, 40, 25), car(-2, -30, 25)}
  local g = gadgets.new(w.G, math.random)
  local bad, starts = 0, 0
  for i = 1, 60 * 600 do
    local dt = i % 97 == 0 and 0.25 or DT
    if i % 400 == 0 then turn(s, s.h + (math.random() - 0.5) * 0.4) end
    if i % 700 == 0 then local u = units[math.random(#units)] u.out = not u.out end
    if i % 1500 == 0 then units[math.random(#units)] = car(s.x + math.random(-3, 3), s.y - 10, 25) end
    if i % 5000 == 0 then g:reset() starts = starts + 1 end
    roll(s, dt)
    for k, u in ipairs(units) do -- keep their places round the suspect
      local back, side = ({i % 600 < 60 and -0.3 or -6, -20, 42, -30})[k], ({0, 1, 0, -2})[k] + sin(i / 200 + k) * 1.5
      local x, y = s.x + s.dx * back + s.dy * side, s.y + s.dy * back - s.dx * side
      u.x, u.y = u.x + (x - u.x) * 0.1, u.y + (y - u.y) * 0.1
      turn(u, s.h) u.speed = s.speed
    end
    g:update(dt, s, units, i % 9000 < 6000 and 5 or 2)
    g:warnings()
    for _, p in pairs(w.pulls) do if sqrt(p[1] ^ 2 + p[2] ^ 2) > 5.9 then bad = bad + 1 end end
    if g.emp and g.strap or g.stun > 0 and g.strap and g.strap.on then bad = bad + 1 end
    while g:news() do end
  end
  local c = g.count
  check(bad == 0, f('10 minutes: EMP %d/%d/%d, grappler %d/%d/%d (used/hit/beaten)', c.emp.used, c.emp.hit, c.emp.beaten, c.grappler.used, c.grappler.hit, c.grappler.beaten))
  check(c.emp.hit > 3 and c.grappler.hit > 3, 'every gadget gets its turn')
  g:reset(true)
  check(g.count.emp.used == 0 and #g:warnings() == 0, 'a full reset clears everything')
end

---------------------------------------------------------------------------------------------------
print('Inside the cars')
do
  local applied, ignition, v2 = nil, nil, nil
  local gas = {type = 'combustionEngine', ignitionCutTime = 0, ignitionCoef = 1, outputAV1 = 300, starterMaxAV = 50, outputTorqueState = 0.8, cutIgnition = function(d, t) d.ignitionCutTime = t end}
  local gas2 = {type = 'combustionEngine', ignitionCutTime = 0, ignitionCoef = 1, outputAV1 = 300, starterMaxAV = 50, outputTorqueState = 1, cutIgnition = gas.cutIgnition}
  local motor = {type = 'electricMotor', isAffectedByIgnition = true, ignitionCoef = 1, outputTorqueState = 1, cutIgnition = nop, setIgnition = function(d, v) d.ignitionCoef = v > 0 and 1 or 0 end}
  local always = {type = 'electricMotor', isAffectedByIgnition = false, ignitionCoef = 1, outputTorqueState = 0.7, cutIgnition = nop, setIgnition = motor.setIgnition}
  local list = {gas, gas2, motor, always}
  powertrain = {getDevicesByCategory = function(c) assert(c == 'engine') return list end, getDevice = function() return gas end}
  electrics = {values = {ignitionLevel = 2}, setIgnitionLevel = function(v) ignition = v end}
  thrusters = {applyAccel = function(v, dt) assert(v.x == v.x and dt > 0) applied = {v.x, v.y, v.z} end}
  local v = 20
  obj = {getVelocityXYZ = function() return 0, v, 0 end}
  local c = realRequire('policecommand/lua/vehicle/extensions/policecommand/gadgets')
  local function step(n, each) for _ = 1, n do electrics.values.lowbeam, electrics.values.brakelights = 1, 1 if each then each() end applied = nil c.updateGFX(DT) for _, e in ipairs(list) do if e.ignitionCutTime then e.ignitionCutTime = max(0, e.ignitionCutTime - DT) end end end end
  local pedals = {}
  input = {steering = 0.5, throttle = 1, brake = 0, parkingbrake = 0, state = {steering = {val = 0.5}, throttle = {val = 1}, brake = {val = 0}, parkingbrake = {val = 0}}}
  input.updateGFX = function() for k, e in pairs(input.state) do input[k] = e.val pedals[k] = e.val end end
  local function sound() return gas.ignitionCutTime == 0 and gas.outputTorqueState == 0.8 and motor.ignitionCoef == 1 and always.outputTorqueState == 0.7 end
  step(5)
  check(applied == nil and sound(), 'does nothing until it is told to')
  c.emp(2.5)
  local dark, lit = 0, 0
  step(75, function() if electrics.values.lowbeam == 0 then dark = dark + 1 end end)
  check(gas.ignitionCutTime > 0 and gas2.ignitionCutTime > 0 and motor.ignitionCoef == 0 and always.outputTorqueState == 0, 'EMP: all four engines are off, petrol and electric')
  check(electrics.values.lowbeam == 0 and electrics.values.brakelights == 0, 'lights are dead in the middle')
  check(applied and applied[2] < 0 and applied[2] > -2, 'slows down a little')
  step(80)
  check(sound() and c.state().power and electrics.values.lowbeam == 1, 'after 2.5 s everything is as it was')
  do
    local function frame() input.updateGFX(DT) step(1) end
    frame()
    check(pedals.throttle == 1 and pedals.steering == 0.5, 'controls work before it')
    c.emp(2)
    for _ = 1, 40 do frame() end
    check(pedals.throttle == 1 and pedals.steering == 0.5 and gas.ignitionCutTime > 0, 'EMP: the engine is off, the steering works as before')
    input.state.brake.val, input.state.steering.val = 1, -0.8 -- the driver brakes and turns the wheel meanwhile
    for _ = 1, 10 do frame() end
    check(pedals.brake == 1 and pedals.steering == -0.8, 'the brakes too')
    input.state.brake.val, input.state.steering.val = 0, 0.5
    for _ = 1, 80 do frame() end
    c.emp(2) for _ = 1, 10 do frame() end
    c.stop() frame()
    check(pedals.steering == 0.5, 'and after stop')
  end
  c.emp(2.5) step(30) c.stop()
  check(sound(), 'stop in the middle: as it was')
  c.emp(2.5) step(30) c.onReset()
  check(sound() and ignition == nil, 'reset in the middle: as it was')
  c.emp(2.5) step(30) electrics.values.ignitionLevel = 0 step(130)
  check(motor.ignitionCoef == 0, 'switched off by the driver meanwhile: stays off')
  electrics.values.ignitionLevel, motor.ignitionCoef = 2, 1
  c.emp(2.5) step(30) always.isBroken = true step(130)
  check(always.outputTorqueState == 0, 'broken meanwhile: stays broken')
  always.isBroken, always.outputTorqueState = nil, 0.7
  c.emp(2.5) step(30) gas.outputAV1 = 5 step(130)
  check(ignition == 3, 'an engine that died is started again')
  gas.outputAV1 = 300
  c.emp(1) step(10) c.emp(2) step(20)
  c.emp(0)
  check(sound(), 'told twice, still given back right')
  c.pull(0, -4, 0, 0.15, false) step(1)
  check(applied and abs(applied[2] + 4) < 1e-6, 'pull: applied in the suspect\'s car')
  step(12)
  check(applied == nil and c.pullLeft == 0, 'and ends by itself after 0.15 s')
  c.pull(0, 4, 0, 0.15, true) step(1)
  check(applied == nil and c.pullY == 4 and c.pullLeft > 0, 'police car: only kept for pursuit.lua')
  c.pull(900, 0, 0, 9, true)
  check(c.pullX <= 7 and c.pullLeft <= 0.5, 'never more than 7 m/s2 or half a second')
  c.pull(0 / 0, 0, 0, 1)
  check(c.pullX == 0 and c.pullLeft == 0, 'nonsense is ignored')
  -- the net round a wheel: four wheels that brake as in the game's wheels.lua. x: to the left, y: to the back
  local function wheel(name, x, y, torque)
    local w = {name = name, node1 = name, wheelID = name, brakeTorque = torque, parkingTorque = 0, brakeSpring = 10, asked = 0, brakeThermalEfficiency = 1, brakePressureDelay = {set = function(_, value) assert(value == 0) end}}
    v2.data.nodes[name] = {pos = {x = x, y = y, z = 0.3}}
    w.updateBrake = function(wd, brake) wd.asked = wd.asked + 1 return wd.brakeTorque * brake end
    w.own = w.updateBrake
    return w
  end
  v2 = {data = {nodes = {}}}
  local soft = {}
  wheels = {wheels = {[0] = wheel('FL', 0.8, -1.3, 2500), wheel('FR', -0.8, -1.3, 2500), wheel('RL', 0.8, 1.4, 1500), wheel('RR', -0.8, 1.4, 1500)}}
  _G.v = v2
  obj.getWheel = function(_, id) return {setBrakeSpring = function(_, value) soft[id] = value end} end
  local W = wheels.wheels
  local function torque(k, brake) return W[k]:updateBrake(brake or 0) end
  local function free() for k = 0, 3 do if W[k].updateBrake ~= W[k].own then return false end end return true end
  c.net(-1, 0.4) step(3)
  local early = torque(2)
  step(17)
  local at = torque(2) check(early > 0 and early < 6000 and at >= 7500, f('net: the rear left wheel is locked with %.0f Nm', torque(2)))
  check(torque(0) == 0 and torque(1) == 0 and torque(3) == 0 and torque(0, 1) == 2500, 'the other wheels turn and brake as always')
  local before = W[2].asked
  torque(2)
  check(W[2].asked == before + 1, 'the game\'s own brake function still runs, for the anti-lock brakes of the others')
  for _ = 1, 20 do c.net(-1, 0.4) step(10) end
  check(torque(2) >= 7500, 'it is locked as long as it is told to')
  step(26)
  check(free() and torque(2) == 0, 'free again when nobody says so any more')
  c.net(1, 0.4) step(20)
  check(torque(3) >= 7500 and torque(2) == 0, 'the other side')
  c.net(1, 0) check(free(), 'told to let go')
  c.net(1, 0.4) step(5) c.stop() check(free(), 'stop lets go')
  c.net(1, 0.4) step(5) c.onReset() check(free(), 'reset lets go')
  c.net(1, 0.4) step(5)
  W[3].updateBrake = W[3].own -- the game puts its own function back when a setting changes
  step(1)
  check(torque(3) > 50 and (c.net(1, 0) or free()), 'a changed setting does not lose or keep the net')
  W[3].isBroken = true
  c.net(1, 0.4) step(20)
  check(torque(3) == 0 and torque(1) >= 7500, 'rear wheel gone: takes the front one')
  c.stop() W[3].isBroken = nil
  c.net(1, 0.4) step(5) W[3].isBroken = true step(1)
  check(free(), 'the wheel comes off while it is caught')
  W[3].isBroken = nil c.stop()
  W[2].brakeTorque = 0
  c.net(-1, 0.4) step(20)
  local hard = soft.RL
  c.net(-1, 0)
  check(hard == 80000 and soft.RL == 10 and free(), 'a wheel without brakes is held too, and given back')
  -- the drive: a rear axle with a limited slip differential, as in the game's differential.lua. The locked wheel must not hold the other one back
  local before, shaft = powertrain.getDevicesByType, {outputTorque1 = 1000, outputAV1 = 0}
  local d = {parent = shaft, parentOutputTorqueName = 'outputTorque1', parentOutputAVName = 'outputAV1', gearRatio = 3, outputAV1 = 0, outputAV2 = 0, speedLimitCoef = 1e-7, diffAngle = 0}
  local function lsd(x) local t = x.parent.outputTorque1 * x.gearRatio; local lock = math.min(0.4 * t, 900); x.outputTorque1, x.outputTorque2 = t / 2 + lock, t / 2 - lock end
  local function average(x) x.inputAV = (x.outputAV1 + x.outputAV2) / 2 * x.gearRatio x.parent.outputAV1 = x.inputAV end
  d.torqueUpdate, d.velocityUpdate = lsd, average
  powertrain.getDevicesByType = function(kind) return kind == 'differential' and {d} or {} end
  powertrain.getChildWheels = function(_, side) return {side == 1 and W[2] or W[3]} end
  local function drive() d.outputAV1, d.outputAV2 = 0, 90 d:velocityUpdate(0.0005) d:torqueUpdate(0.0005) end
  drive()
  local held = d.outputTorque2
  c.net(-1, 0.4) step(3) drive()
  check(held < 1000 and d.outputTorque1 == 0 and d.outputTorque2 == 3000, f('the free wheel gets %.0f Nm, with the lock it was %.0f', d.outputTorque2, held))
  check(d.inputAV == 270 and shaft.outputAV1 == 270 and d.speedLimitCoef == 0, 'and the engine turns with that wheel, not against the locked one')
  d.torqueUpdate = lsd c.net(-1, 0.4) step(1) drive()
  check(d.outputTorque1 == 0, 'also when the driver switches the differential')
  step(60)
  check(d.torqueUpdate == lsd and d.velocityUpdate == average and d.speedLimitCoef == 1e-7, 'afterwards the differential is as it was')
  c.net(1, 0.4) step(3) drive()
  check(d.outputTorque2 == 0 and d.outputTorque1 == 3000, 'the same on the other side') c.onReset()
  check(d.torqueUpdate == lsd and d.velocityUpdate == average, 'a reset gives it back as well')
  powertrain.getDevicesByType = before
  c.emp(2) c.net(1, 0.4) step(5)
  check(torque(3) > 0 and gas.ignitionCutTime > 0, 'EMP and net do not disturb each other')
  c.stop()
end

---------------------------------------------------------------------------------------------------
print('What you see')
do
  local drawn, texts, played, sent = 0, {}, {}, {}
  local function vec(p) assert(p.x == p.x and p.y == p.y and p.z == p.z) end
  ColorF = function(r, g, b, a) assert(r and g and b and a and a >= 0) return {r, g, b, a} end
  ColorI, String = ColorF, tostring
  map = {objects = {}}
  debugDrawer = {drawCylinder = function(_, a, b, r, c) vec(a) vec(b) assert(r > 0 and c) drawn = drawn + 1 end, drawSphere = function(_, a, r, c) vec(a) assert(r > 0 and c) end, drawTextAdvanced = function(_, a) vec(a) end}
  policecommand_boxTest = {playWarning = function(name) assert(io.open('policecommand/art/sound/policecommand_fx/' .. name .. '.ogg', 'rb'), name):close() played[name] = (played[name] or 0) + 1 end}
  ui_imgui = setmetatable({
    ImVec2 = function(x, y) return {x = x, y = y} end, ImVec4 = function(...) return {...} end, GetColorU322 = function() return 1 end, GetMainViewport = function() return {Pos = {x = 0, y = 0}, Size = {x = 1920, y = 1080}} end,
    GetFontSize = function() return 14 end, CalcTextSize = function(t) return {x = #t * 7, y = 14} end, SetWindowFontScale = function(z) assert(z > 0) end, GetFont = function() error('GetFont does not work in the game') end, ImDrawList_AddText2 = function() error('needs a font') end, ImDrawList_AddText1 = function(_, p, _, t) assert(p.x and type(t) == 'string') texts[t] = true end, Begin = function() return true end,
  }, {__index = function(_, k) if k:find('^WindowFlags') or k:find('^Cond') then return 1 end if k ~= 'uiscale' then return nop end end})
  local show = require('/lua/ge/extensions/policecommand/gadgetView')
  local G = show.game(function(id, text) assert(loadstring(text), text) sent[#sent + 1] = text end)
  local g = gadgets.new(G)
  local s, units = car(0, 0, 25), {car(0, -20, 25), car(0, 40, 25)}
  local function go(seconds) run(g, s, units, 5, seconds, function() show.show(g, s, DT, function(t) return t end) end) end
  units[1].y = s.y - 12
  go(0.5)
  check(texts['EMP right behind you'] and drawn > 100 and not texts['No power'], 'EMP: warning and the crackling push bar are drawn')
  units[1].y = s.y - 4.7
  map.objects[s.id] = {objectCollisions = {[units[1].id] = 1}}
  go(3)
  map.objects[s.id] = nil
  check(texts['No power'] and next(played) == nil, 'EMP: pulse and NO POWER, its sound comes from the warnings')
  units[1] = car(0, s.y - 9, 25)
  go(3)
  check(texts['Grappler aiming'] and texts['Net on your wheel'], 'grappler: warnings and strap are drawn')
  check(played.net_on == 1, 'the net is heard when it grabs the wheel')
  local shown = 0
  for k in pairs(texts) do texts[k] = nil end
  show.show(g, s, DT, nil, true)
  for _ in pairs(texts) do shown = shown + 1 end
  check(shown == 0, 'no text when the display on the screen shows it')
  local netCalls = 0 for _, text in ipairs(sent) do if text:find('gadgets.net') then netCalls = netCalls + 1 end end
  check(netCalls > 3 and g.net, 'the net is sent to the car')
  -- the wheel comes from the car itself
  getObjectByID = function() return {getPosition = function() return vec3(s.x, s.y, s.z) end, getWheelCount = function() return 4 end, getWheelAxisNodes = function(_, i) return {i * 2, i * 2 + 1} end,
    getNodePosition = function(_, k) local i = math.floor(k / 2) return vec3((i % 2 == 0 and -1 or 1) * (0.7 + k % 2 * 0.2), i < 2 and 1.3 or -1.4, -0.35) end} end
  be = {getSurfaceHeightBelow = function() return s.z - 0.7 end}
  local far, old = 0, debugDrawer.drawCylinder
  g.strap = nil g.net.tied, g.net.wrap = false, 1
  debugDrawer.drawCylinder = function(_, p, q, r, c) for _, e in ipairs({p, q}) do far = max(far, sqrt((e.x - s.x - 0.8 * g.net.side) ^ 2 + (e.y - s.y + 1.4) ^ 2)) end return old(_, p, q, r, c) end
  show.draw(g, s, DT)
  check(far > 0.3 and far < 2.2, f('the tangle sits on the rear wheel, nothing further than %.1f m from it', far))
  debugDrawer.drawCylinder, getObjectByID = old, nil
  g.last = {gadget = 'grapple', result = 'off', time = 1e9} show.show(g, s, DT, nil, true) show.show(g, s, DT, nil, true) check(played.net_off == 1, 'and once when it is off')
  g:reset()
  check(sent[#sent]:find('stop'), 'reset tells the cars, all commands are valid Lua')
end

print(f('%d checks, %d failed', count, failed))
if failed > 0 then error('failed', 0) end
