-- Tests for lib/rolling, lib/funnel, lib/officers and lib/habits with small made-up worlds.
-- Cars are points on a road with limits on braking, pulling and moving sideways: good for finding bad decisions, not for exact feel.
-- Usage: moves_test.lua [part of a test name] [story]
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/ge/extensions/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path = require('policecommand/lib/pathframe')
local Rolling, Funnel = require('policecommand/lib/rolling'), require('policecommand/lib/funnel')
local Officers, Habits = require('policecommand/lib/officers'), require('policecommand/lib/habits')
local Roadline = require('policecommand/lib/roadline')
local sqrt, abs, min, max, sin, cos = math.sqrt, math.abs, math.min, math.max, math.sin, math.cos
local function clamp(v, a, b) return max(a, min(b, v)) end
local only, STORY = arg[1], arg[2] == 'story'
local good, bad = 0, 0
local function check(ok, what, ...)
  if ok then good = good + 1 else bad = bad + 1 end
  if not ok or STORY then print((ok and '  ok    ' or '  FAIL  ') .. string.format(what, ...)) end
end
local function test(name, fn)
  if only and only ~= 'all' and not name:find(only, 1, true) then return end
  math.randomseed(7)
  print(name)
  fn()
end
local DT = 1 / 30

---------------------------------------------------------------------------------------------------
-- A road and cars on it. c = metres right of the middle, d = metres along the road
---------------------------------------------------------------------------------------------------

local function newRoad(parts, step) -- parts: {length, radius or nil (positive = left)}
  local fine, h, x, y = {{0, 0, 0}}, 0, 0, 0
  local pts, n = {{0, 0, 0}}, 0
  for _, p in ipairs(parts) do
    for _ = 1, p[1] do
      if p[2] then h = h + 1 / p[2] end
      x, y, n = x - sin(h), y + cos(h), n + 1
      fine[#fine + 1] = {x, y, h, p[2] and 1 / p[2] or 0}
      if n % (step or 15) == 0 then pts[#pts + 1] = {x, y, 0} end
    end
  end
  return {fine = fine, points = pts, length = #fine - 1}
end
local function place(road, car)
  local i = clamp(math.floor(car.d) + 1, 1, #road.fine - 1)
  local p, q, t = road.fine[i], road.fine[i + 1], car.d - i + 1
  local h = q[3]
  local dx, dy = -sin(h), cos(h)
  car.x, car.y, car.z = p[1] + (q[1] - p[1]) * t + dy * car.c, p[2] + (q[2] - p[2]) * t - dx * car.c, 0
  local a = math.atan(clamp(car.vc / max(4, car.speed), -0.5, 0.5))
  car.dx, car.dy = dx * cos(a) + dy * sin(a), dy * cos(a) - dx * sin(a)
  car.bend = q[4] or 0
end
local function roll(road, car, want, side, pull, brake, dt) -- side: wanted speed sideways
  car.speed = max(0, car.speed + clamp(want - car.speed, -brake * dt, pull * dt))
  local most = min(3.2, car.speed * 0.35)
  car.vc = car.vc + clamp(clamp(side, -most, most) - car.vc, -7 * dt, 7 * dt)
  car.c = car.c + car.vc * dt
  car.d = car.d + car.speed / (1 + (car.bend or 0) * car.c) * dt
  place(road, car)
end
local function newCar(road, d, c, speed, more)
  local car = {d = d, c = c, speed = speed, vc = 0, length = 5, width = 2, id = d, name = 'Alpha ' .. d, power = {fast = 0.5, offroad = 0.3, heavy = 0.3}}
  for k, v in pairs(more or {}) do car[k] = v end
  place(road, car)
  return car
end
local function measure(tracker, u)
  u.s, u.l = tracker:project(u.x, u.y, u.dx, u.dy, u.s)
  local _, _, _, dx, dy = tracker:pointAt(u.s, 0)
  u.facing = u.dx * dx + u.dy * dy
end
local function look(world)
  local s, t = world.suspect, world.tracker
  t:update(s.x, s.y, s.z, s.dx, s.dy, s.speed, DT)
  local o = t.roadOffset or 0
  world.env.roomLeft, world.env.roomRight = world.half + 0.3 + o, world.half + 0.3 - o
  for _, u in ipairs(world.units) do measure(t, u) end
end
local function newWorld(road, half, speed, units, grip)
  local w = {road = road, half = half, units = units, suspect = newCar(road, 200, 1.5, speed, {width = 1.9, length = 4.6}), tracker = Path.newTracker(), env = {grip = grip or 0.85, hazards = {}}}
  w.tracker:setRoad(road.points, half)
  look(w)
  return w
end

-- the free width between the cars and the edges of the road, and the widest place
local function widest(w)
  local list = {}
  for _, u in ipairs(w.units) do if abs(u.s - w.units[1].s) < 9 then list[#list + 1] = {u.c - u.width / 2, u.c + u.width / 2} end end
  table.sort(list, function(a, b) return a[1] < b[1] end)
  local at, best, mid = -w.half, 0, 0
  for _, p in ipairs(list) do
    if p[1] - at > best then best, mid = p[1] - at, (p[1] + at) / 2 end
    at = max(at, p[2])
  end
  if w.half - at > best then best, mid = w.half - at, (w.half + at) / 2 end
  return best, mid
end

-- think(w, t) -> wanted speed, wanted place sideways. The suspect can not drive through cars.
local function run(w, think, seconds, each)
  local s, r = w.suspect, {level = 0, gap = 0, startedAt = nil}
  local plan
  for i = 1, seconds / DT do
    local t = i * DT
    look(w)
    if not plan then
      plan = Rolling.plan(w.units, s, w.tracker, w.env)
      if plan then r.startedAt = t end
    end
    if plan and not plan.done then
      Rolling.update(plan, w.units, s, w.tracker, w.env, DT)
      if plan.phase ~= r.last then
        r[plan.phase], r.last = t, plan.phase
        if STORY then print(string.format('    %5.1f s  %-6s suspect %4.1f m/s, distance %.0f m', t, plan.phase, s.speed, plan.distance or -1)) end
      end
      if plan.phase ~= 'gather' and #plan.cars >= plan.need then
        r.level, r.gap = max(r.level, plan.spread), max(r.gap, (widest(w)))
      end
    end
    if plan and plan.done and not r.done then r.done, r.why = t, plan.why if STORY then print(string.format('    %5.1f s  done: %s', t, plan.why)) end end
    for _, u in ipairs(w.units) do
      local slot = plan and not plan.done and plan.slots[u]
      if u.dead then roll(w.road, u, 0, 0, 1, 6, DT)
      elseif slot then
        local speed, side = slot.speed, clamp((slot.l - u.l) * 1.6, -2.6, 2.6)
        if w.lag then speed, side = w.lag(u, speed, side) end
        roll(w.road, u, speed, side, 2 + 2 * u.power.fast, 7 * w.env.grip, DT)
      else roll(w.road, u, u.cruise or 20, 0, 3, 5, DT) end
    end
    local want, c = think(w, t, plan)
    local before = s.speed
    roll(w.road, s, want, clamp((c - s.c) * 2, -3.2, 3.2), 5, 8 * w.env.grip, DT)
    for _, u in ipairs(w.units) do
      local gap = u.d - s.d - (u.length + s.length) / 2
      if gap < 0 and gap > -3 and abs(u.c - s.c) < (u.width + s.width) / 2 - 0.05 then -- bumper to bumper
        r.bump = max(r.bump or 0, before - u.speed)
        s.d, s.speed = s.d + gap, min(s.speed, u.speed)
        place(w.road, s)
      end
    end
    if each then each(w, t, plan) end
    r.time = t
    if r.done and t > r.done + 1 then break end
  end
  r.plan = plan
  r.passed = true
  for _, u in ipairs(w.units) do if u.s > 0 then r.passed = false end end
  return r
end

---------------------------------------------------------------------------------------------------

local LONG = {{3000}}
local function pair(road, a, b) return {newCar(road, 200 + a, -1, 20), newCar(road, 200 + b, 1, 20)} end

test('rolling: a suspect that just drives on is brought to a stop', function()
  local road = newRoad(LONG)
  local w = newWorld(road, 4, 28, pair(road, 90, 130))
  local r = run(w, function() return 30, 1.5 end, 60)
  check(r.slow and r.hold, 'gather, slow, hold (slow at %s)', tostring(r.slow))
  check(r.plan and r.plan.closed and w.suspect.speed < 1, 'stopped behind them, %.1f m/s', w.suspect.speed)
  check(r.level < 1.5, 'level within 1.5 m, worst %.2f', r.level)
  check(r.gap < 1.9, 'no gap for it, widest %.2f', r.gap)
  check((r.bump or 0) < 4, 'no crash into the line, %.1f m/s', r.bump or 0)
  check(not r.passed, 'nobody got past')
end)

test('rolling: swerving and going for the widest gap', function()
  for _, half in ipairs({4, 4.5, 5.5}) do
    local road = newRoad(LONG)
    local units = pair(road, 80, 120)
    if half > 4.6 then units[3] = newCar(road, 300, 0, 20) end
    local w = newWorld(road, half, 28, units)
    local r = run(w, function(w, t) local _, mid = widest(w) return 32, mid end, 70)
    check(r.slow ~= nil, '%.0f m road: it starts', half * 2)
    check(r.level < 1.8 and r.gap < 1.9, '%.0f m road: level %.2f, widest gap %.2f', half * 2, r.level, r.gap)
    check(not r.passed and w.suspect.speed < 2, '%.0f m road: stopped, %.1f m/s', half * 2, w.suspect.speed)
    units = pair(road, 80, 120)
    if half > 4.6 then units[3] = newCar(road, 300, 0, 20) end
    w = newWorld(road, half, 28, units)
    r = run(w, function(w, t) return 32, math.floor(t / 1.6) % 2 == 0 and half - 1 or 1 - half end, 70)
    check(not r.passed and w.suspect.speed < 2, '%.0f m road, zigzag: stopped, widest gap %.2f', half * 2, r.gap)
  end
end)

test('rolling: the line closes up on the side it goes to', function()
  local road = newRoad(LONG)
  local w = newWorld(road, 4.5, 28, pair(road, 80, 110))
  local left, right = {}, {}
  run(w, function(w, t, plan)
    if plan and plan.phase == 'slow' and not plan.done then
      local a, b = min(w.units[1].c, w.units[2].c) - 1 + 4.5, 4.5 - max(w.units[1].c, w.units[2].c) - 1
      local list = w.suspect.c < 0 and left or right
      if abs(w.suspect.c) > 2.8 then list[#list + 1] = {a, b} end
    end
    return 30, math.floor(t / 5) % 2 == 0 and -3.3 or 3.3
  end, 60)
  local l, r = left[#left], right[#right]
  check(l and l[1] < l[2] - 0.3, 'suspect left: gap left %.2f, right %.2f', l and l[1] or -1, l and l[2] or -1)
  check(r and r[2] < r[1] - 0.3, 'suspect right: gap left %.2f, right %.2f', r and r[1] or -1, r and r[2] or -1)
end)

test('rolling: bends', function()
  local road = newRoad({{420}, {250, 170}, {120}, {250, -170}, {1500}})
  local w = newWorld(road, 4, 24, pair(road, 90, 125))
  local r = run(w, function(w, t) return 26, 0 end, 60)
  check(r.slow and r.level < 1.8, 'level in bends, worst %.2f', r.level)
  check(not r.passed and w.suspect.speed < 2, 'stopped')
end)

test('rolling: slippery is gentler', function()
  local road = newRoad(LONG)
  local function slowing(grip)
    local w = newWorld(road, 4, 24, pair(road, 90, 120), grip)
    local r = run(w, function() return 26, 1 end, 90)
    check(r.hold and not r.passed, 'grip %.2f: works, level %.2f', grip, r.level)
    return r.hold and r.hold - r.slow or 0
  end
  local dry, snow = slowing(0.85), slowing(0.45)
  check(snow > dry * 1.4, 'snow takes longer: %.1f s, dry %.1f s', snow, dry)
end)

test('rolling: ways out for the suspect', function()
  local road = newRoad(LONG)
  local w = newWorld(road, 4, 28, pair(road, 90, 120))
  local r = run(w, function(w, t, plan) return plan and plan.phase == 'slow' and 0 or 30, 1 end, 60)
  check(r.done or w.suspect.speed < 1, 'brakes hard: %s', r.why or 'stands behind the line')
  check(not r.plan.closed or r.plan.distance < 15, 'only closed when it is near')

  w = newWorld(road, 4, 28, pair(road, 90, 120))
  r = run(w, function(w, t, plan)
    if plan and plan.phase == 'slow' then w.tracker:setRoad(nil) end -- takes a side road: the old road is no longer its road
    return 25, 1
  end, 60)
  check(r.done and r.why == 'It left the road', 'turns off: %s', tostring(r.why))

  w = newWorld(road, 4, 28, pair(road, 90, 120))
  r = run(w, function(w, t, plan)
    if plan and plan.phase == 'slow' then w.units[1].out = true w.units[1].dead = true end
    return 30, 1
  end, 60)
  check(r.done and r.why:find('dropped out'), 'a car is lost: %s', tostring(r.why))

  w = newWorld(road, 4, 28, pair(road, 90, 120))
  r = run(w, function(w, t, plan) -- one car can not move over: there is a hole
    if plan and plan.phase == 'slow' then w.units[1].c, w.units[2].c = -3, -0.8 return 32, 2.9 end
    return 30, 1
  end, 60)
  check(r.done and r.why == 'It got through on the right', 'a hole: %s', tostring(r.why))
end)

test('rolling: when not to start', function()
  local road = newRoad(LONG)
  local function try(half, speed, units, change)
    local w = newWorld(road, half, speed, units)
    if change then change(w) end
    look(w)
    return Rolling.plan(w.units, w.suspect, w.tracker, w.env)
  end
  check(try(4, 28, pair(road, 90, 120)), 'normal case starts')
  check(not try(4, 40, pair(road, 20, 90)), 'suspect is there before they are in line')
  check(not try(4, 28, {newCar(road, 290, 0, 20)}), 'one car is not enough')
  check(not try(5.5, 28, pair(road, 90, 120)), 'two cars do not close a wide road')
  check(not try(8, 28, {newCar(road, 290, 0, 20), newCar(road, 300, 2, 20), newCar(road, 310, -2, 20)}), 'far too wide')
  check(not try(4, 28, pair(road, 90, 120), function(w) w.units[1].solo = {job = 'post'} end), 'a roadblock is not taken away')
  check(try(4, 28, pair(road, 90, 120), function(w) w.units[1].solo = {job = 'lead'} end), 'cars waiting ahead are used')
  check(not try(4, 28, pair(road, 90, 120), function(w) w.env.hazards = {{kind = 'car', x = 0, y = 350, z = 0, dx = 0, dy = 1, half = 3}} end), 'something stands ahead')
  local w = newWorld(road, 4, 28, {newCar(road, 290, -1, 20), newCar(road, 300, 1, 20), newCar(road, 310, 1, 20, {power = {heavy = 1, fast = 0.3}, officer = {brave = 0.2}})})
  local p = Rolling.plan(w.units, w.suspect, w.tracker, w.env)
  check(p and p.slots[w.units[3]], 'the heavy car with the calm driver is chosen')
  w = newWorld(road, 4, 28, pair(road, 90, 120))
  local r = run(w, function() return 30, 1 end, 60, function(w, t, plan)
    if plan and plan.phase == 'slow' and not w.env.hazards[1] then
      local far = w.units[1].d + 60
      w.env.hazards[1] = {kind = 'strip', x = 0, y = far, z = 0, dx = 0, dy = 1, half = 3}
    end
  end)
  check(r.done and r.why == 'Something on the road ahead', 'a strip ahead: %s', tostring(r.why))
end)

test('rolling: many speeds and distances', function()
  local road = newRoad(LONG)
  local started, stopped, through, other, worst = 0, 0, 0, {}, 0
  for speed = 14, 44, 6 do
    for a = 40, 130, 30 do
      for off = 0, 40, 20 do
        local w = newWorld(road, 4.2, speed, pair(road, a, a + off))
        local phase = math.random() * 6
        local r = run(w, function(w, t) local _, mid = widest(w) return speed + 2, sin(t * 1.3 + phase) > 0 and mid or 2.4 * sin(t + phase) end, 60)
        if r.startedAt then
          started = started + 1
          if r.passed then through = through + 1 elseif w.suspect.speed < 2 then stopped = stopped + 1 else other[#other + 1] = r.why or '?' end
          worst = max(worst, r.level)
        end
      end
    end
  end
  print(string.format('    %d started of 72, %d stopped, %d got through, others: %s; worst level %.1f m', started, stopped, through, table.concat(other, ', '), worst))
  check(started > 30 and stopped / started > 0.85, 'most work')
end)

test('rolling: clumsy drivers', function()
  -- late reactions, wrong speed, unsteady steering
  local road = newRoad({{500}, {200, 220}, {2500}})
  local slow, stopped, through, other, worst = 0, 0, 0, {}, 0
  for k = 1, 24 do
    local w = newWorld(road, 4.2, 20 + k % 4 * 4, pair(road, 70 + k % 3 * 15, 100 + k % 5 * 8))
    local queue = {}
    w.lag = function(u, speed, side)
      local q = queue[u] or {} queue[u] = q
      q[#q + 1] = {speed + 0.8 * sin(w.suspect.d / 30 + u.id) , side + 0.3 * sin(w.suspect.d / 21 + u.id * 2)}
      local old = #q > 9 and table.remove(q, 1) or q[1] -- 0.3 s
      return old[1], old[2]
    end
    local phase = math.random() * 6
    local r = run(w, function(w, t) local _, mid = widest(w) return 34, sin(t * 0.9 + phase) > 0 and mid or 2.6 * sin(t + phase) end, 60)
    if r.slow then
      slow = slow + 1
      if r.passed then through = through + 1 elseif w.suspect.speed < 2 then stopped = stopped + 1 else other[#other + 1] = r.why or '?' end
      worst = max(worst, r.level)
    end
  end
  print(string.format('    %d of 24 got to slowing down, %d stopped, %d got through, others: %s; worst level %.1f m', slow, stopped, through, table.concat(other, ', '), worst))
  check(slow > 12 and stopped / slow > 0.7, 'most still work')
end)

---------------------------------------------------------------------------------------------------
-- Funnel
---------------------------------------------------------------------------------------------------

local function net()
  local g, p = {}, {}
  local o = {graph = g, pos = p}
  function o.node(id, x, y) p[id] = {x = x, y = y, z = 0} g[id] = g[id] or {} return id end
  function o.link(a, b, oneWay, driv) local e = {inNode = a, oneWay = oneWay or false, drivability = driv or 1} g[a][b], g[b][a] = e, e end
  function o.line(name, x, y, dx, dy, n, step, first)
    local before = first
    for i = 1, n do
      local id = o.node(name .. i, x + dx * step * i, y + dy * step * i)
      if before then o.link(before, id) end
      before = id
    end
  end
  function o.ahead(a, b, x, y) return (Roadline.build(g, p, a, b, p[b].x - p[a].x, p[b].y - p[a].y, 760)) end
  return o
end
local function yes() return true end
local function no() return false end
-- gates must be off the main road, across the side road, and near the junction
local function sane(plan, o, half)
  for _, g in ipairs(plan.gates) do
    local j = o.pos[g.node]
    local far = sqrt((g.x - j.x) ^ 2 + (g.y - j.y) ^ 2)
    local along = ((g.x - j.x) * g.dx + (g.y - j.y) * g.dy) / far
    if far < 7.9 or far > 24.5 or abs(along) > 0.35 then return false end
  end
  return true
end

test('funnel: a mountain road with few side roads', function()
  local o = net()
  local before
  for i = 0, 60 do
    local id = o.node('m' .. i, 30 * sin(i * 20 / 200), i * 20)
    if before then o.link(before, id) end
    before = id
  end
  local function side(at, name, n, step, driv)
    local p, last = o.pos[at], at
    for i = 1, n do local id = o.node(name .. i, p.x + step * i, p.y) o.link(last, id, false, driv) last = id end
  end
  side('m12', 'a', 8, 40)          -- a real side road at about 240 m
  side('m15', 'stub', 1, 18)       -- a lay-by
  side('m17', 'track', 8, 40, 0.1) -- a track
  local nodes = o.ahead('m0', 'm1')
  local plan = Funnel.plan(o.graph, o.pos, nodes, 0, 5, 25, {free = yes, seen = no, cars = 2})
  check(plan and #plan.gates == 1 and plan.gates[1].node == 'm12', 'one gate, at the real side road (%s)', plan and #plan.gates or 'no plan')
  check(plan and plan.trap.d >= 350 and plan.trap.d <= 800 and sane(plan, o), 'trap at %.0f m', plan and plan.trap.d or 0)
  check(plan and plan.trap.dy > 0.8 and plan.gates[1].dy > 0.8, 'both face the way the suspect drives')
  plan = Funnel.plan(o.graph, o.pos, nodes, 0, 5, 25, {free = yes, seen = no, cars = 2, offroader = true})
  check(plan and #plan.gates == 2, 'an off-roader: the track is closed too')
  check(not Funnel.plan(o.graph, o.pos, nodes, 0, 5, 25, {free = yes, seen = no, cars = 0}), 'no cars: no funnel')
  check(not Funnel.plan(o.graph, o.pos, nodes, 0, 5, 25, {free = function(x) return x < 35 end, seen = no, cars = 2}), 'no room for the gate: no funnel')
  check(not Funnel.plan(o.graph, o.pos, nodes, 0, 5, 25, {free = yes, seen = yes, cars = 2}), 'everything in sight: no funnel')
  plan = Funnel.plan(o.graph, o.pos, nodes, 0, 5, 45, {free = yes, seen = no, cars = 2})
  check(plan and plan.trap.d >= 45 * 14, 'fast suspect: further away, %.0f m', plan and plan.trap.d or 0)
end)

test('funnel: a loop back to the road, flat angles, one-way roads', function()
  local o = net()
  o.line('r', 0, -20, 0, 1, 60, 20)
  o.node('p1', 30, 200) o.node('p2', 30, 260) o.link('r11', 'p1') o.link('p1', 'p2') o.link('p2', 'r14') -- a car park: in and out again
  local nodes = o.ahead('r1', 'r2')
  local plan = Funnel.plan(o.graph, o.pos, nodes, 0, 5, 25, {free = yes, seen = no, cars = 1})
  check(plan and #plan.gates == 0, 'a loop needs no gate')
  o.node('f1', 10, 280) o.node('f2', 20, 300) o.node('f3', 90, 430) o.link('r14', 'f1') o.link('f1', 'f2') o.link('f2', 'f3')
  plan = Funnel.plan(o.graph, o.pos, nodes, 0, 5, 25, {free = yes, seen = no, cars = 3})
  local g = plan and plan.gates[1]
  check(g and abs(g.x) >= 7.4, 'flat angle: the gate is not on the main road, %.1f m', g and g.x or -1)
  o = net()
  o.line('r', 0, -20, 0, 1, 60, 20)
  o.line('i', 0, 260, -1, 0, 6, 40, 'r14')
  o.graph.r14.i1.oneWay, o.graph.r14.i1.inNode = true, 'i1' -- comes in, leads nowhere for a law-abiding driver
  o.line('b', 0, 200, 1, 0, 6, 40, 'r11')
  plan = Funnel.plan(o.graph, o.pos, o.ahead('r1', 'r2'), 0, 5, 25, {free = yes, seen = no, cars = 1})
  check(plan and #plan.gates == 1 and plan.gates[1].node == 'r11', 'one car: the open road first')
  plan = Funnel.plan(o.graph, o.pos, o.ahead('r1', 'r2'), 0, 5, 25, {free = yes, seen = no, cars = 2})
  check(plan and #plan.gates == 2, 'a car to spare: the one-way road too')
end)

local function grid(size)
  local o = net()
  for i = 0, 10 do for j = 0, 10 do o.node(i .. '_' .. j, i * size, j * size) end end
  for i = 0, 10 do for j = 0, 10 do
    if i < 10 then o.link(i .. '_' .. j, (i + 1) .. '_' .. j) end
    if j < 10 then o.link(i .. '_' .. j, i .. '_' .. (j + 1)) end
  end end
  return o
end
test('funnel: a town grid', function()
  local o = grid(100)
  local nodes = o.ahead('5_0', '5_1')
  check(not Funnel.plan(o.graph, o.pos, nodes, 500, 5, 20, {free = yes, seen = no, cars = 2}), 'small blocks: hopeless with 2 cars')
  o = grid(200)
  nodes = o.ahead('5_0', '5_1')
  local plan = Funnel.plan(o.graph, o.pos, nodes, 1000, 150, 20, {free = yes, seen = no, cars = 4})
  check(plan and #plan.gates >= 2 and #plan.gates <= 4 and sane(plan, o), 'large blocks, 4 cars: %s gates', plan and #plan.gates or 'no')
end)

test('funnel: a roundabout', function()
  local o = net()
  o.line('r', 0, -20, 0, 1, 26, 20) -- ends at y = 500
  local ring = {}
  for i = 0, 7 do local a = -math.pi / 2 + i * math.pi / 4 ring[i] = o.node('c' .. i, 15 * cos(a), 515 + 15 * sin(a)) end
  for i = 0, 7 do o.link('c' .. i, 'c' .. (i + 1) % 8, true) end
  o.link('r26', 'c0')
  o.line('e', 0, 530, 0, 1, 20, 20, 'c4')
  o.line('w', 15, 515, 1, 0, 10, 20, 'c2')
  local nodes = {} for i = 1, 26 do nodes[i] = 'r' .. i end
  for _, n in ipairs({'c0', 'c1', 'c2', 'c3', 'c4', 'e1', 'e2', 'e3', 'e4', 'e5', 'e6', 'e7', 'e8', 'e9', 'e10'}) do nodes[#nodes + 1] = n end
  local plan = Funnel.plan(o.graph, o.pos, nodes, 0, 5, 20, {free = yes, seen = no, cars = 2})
  check(plan and plan.trap.d < 475, 'the trap is in front of it, %.0f m', plan and plan.trap.d or 0)
  check(not Funnel.plan(o.graph, o.pos, nodes, 0, 200, 20, {free = yes, seen = no, cars = 2}), 'too near to it: nothing')
end)

test('funnel: Snowy Mountain and time per call', function()
  local ok, W = pcall(dofile, 'dev_tests/world_snowy.lua')
  if not ok then print('    no map, skipped') return end
  local graph, pos = {}, {}
  for i, n in ipairs(W.nodes) do pos[i], graph[i] = {x = n[1], y = n[2], z = n[3]}, {} end
  for _, e in ipairs(W.edges) do local d = {inNode = e[1], oneWay = e[3], drivability = e[4]} graph[e[1]][e[2]], graph[e[2]][e[1]] = d, d end
  for _, extend in ipairs({false, true}) do
  local calls, plans, gates, wrong, time, longest, short, closed = 0, 0, 0, 0, 0, 0, 0, 0
  for k = 1, #W.edges, 2 do
    local e = W.edges[k]
    if e[4] >= 0.25 then
      local a, b = pos[e[1]], pos[e[2]]
      local nodes = Roadline.build(graph, pos, e[1], e[2], b.x - a.x, b.y - a.y, 760)
      local t = os.clock()
      local plan = Funnel.plan(graph, pos, nodes, a.x, a.y, 22, {free = yes, seen = no, cars = 2, extend = extend})
      t = os.clock() - t
      time, longest, calls = time + t, max(longest, t), calls + 1
      if plan then
        plans, gates = plans + 1, gates + #plan.gates
        if plan.gates[1] then closed = closed + 1 end
        if not sane(plan, {pos = pos}) then wrong = wrong + 1 end
      else
        local _, _, known = Roadline.build(graph, pos, e[1], e[2], b.x - a.x, b.y - a.y, 600)
        if known < 365 then short = short + 1 end
      end
    end
  end
  print(string.format('    %s: %d places, %d with a plan (%d with gates), %d without have less than 365 m of known road; %.3f ms per call, longest %.2f ms', extend and 'looking on' or 'given road only', calls, plans, closed, short, time / calls * 1000, longest * 1000))
  check(plans > 0 and wrong == 0, 'plans are sound, %d wrong', wrong)
  check(time / calls < 0.001, 'fast enough on average')
  end
end)

---------------------------------------------------------------------------------------------------
-- Officers
---------------------------------------------------------------------------------------------------

test('officers: every team is a mix', function()
  for round = 1, 20 do
    Officers.deal()
    for team = 0, 1 do
      local ids, n = {}, 0
      for seat = 1, 4 do
        local o = Officers.new(team * 4 + seat, math.random)
        if not ids[o.id] then n = n + 1 end
        ids[o.id] = true
        for _, k in ipairs({'speed', 'gap', 'contact', 'squeeze', 'pit', 'patience'}) do
          if not (o[k] >= 0.85 and o[k] <= 1.2) then check(false, '%s %s = %s', o.id, k, tostring(o[k])) end
        end
        if seat == 1 and (o.id == 'reckless' or o.id == 'careful') then check(false, 'leader is %s', o.id) end
      end
      if n ~= 4 then check(false, 'round %d: only %d characters', round, n) end
    end
  end
  local a, b = Officers.new(3, math.random), Officers.new(3, math.random)
  check(a.id == b.id and a ~= b, 'a seat keeps its character, every car gets its own table')
  check(type(Officers.new(2).word) == 'string', 'works without a random function')
end)

---------------------------------------------------------------------------------------------------
-- Habits
---------------------------------------------------------------------------------------------------

-- a suspect with a police car on its tail for some minutes. drive(w, t, near) -> speed, place sideways
local function watch(road, seconds, drive, opts)
  opts = opts or {}
  local police = newCar(road, 188, 1, 25)
  local w = newWorld(road, 4.5, 25, {police})
  local h = opts.h or Habits.new()
  for i = 1, seconds / DT do
    local t = i * DT
    look(w)
    Habits.learn(h, w.suspect, w.tracker, w.units, w.env, DT)
    local near = math.floor(t / 7) % 2 == 0 -- it comes near and falls back
    if opts.close then near = true end
    local want, c = drive(w, t, near)
    roll(road, w.suspect, want, clamp((c - w.suspect.c) * 1.8, -3, 3), 4, 8, DT)
    local goal = w.suspect.d - (near and 10 or 32)
    roll(road, police, w.suspect.speed + clamp((goal - police.d) * 1.2, -8, 8), clamp(w.suspect.c - police.c, -1.5, 1.5), 7, 9, DT)
    if w.suspect.d > road.length - 250 then break end
  end
  return h, w
end
local function winding(n)
  local parts = {{260}}
  for i = 1, n do
    parts[#parts + 1] = {60 + 15 * (i % 4), (i % 2 == 0 and 1 or -1) * (60 + 25 * (i % 3))}
    parts[#parts + 1] = {90 + 50 * (i % 3)}
  end
  return newRoad(parts, 18)
end
local function show(h) local g = Habits.guess(h) if STORY then print(string.format('    dodge %.2f brake %.2f turn %.2f off %.2f weave %.2f pass %.2f sure %.2f | %s', g.dodge, g.brakeCheck, g.turn, g.offRoad, g.weave, g.pass, g.sure, table.concat(Habits.words(h), '; '))) end return g end
local function corner(w, base) -- the speed a sane driver has here
  local v = base
  for ahead = 0, 60, 5 do
    local p = w.road.fine[clamp(math.floor(w.suspect.d + ahead) + 1, 1, #w.road.fine)]
    local k = abs(p[4] or 0)
    if k > 0 then v = min(v, sqrt(6 / k + 8 * ahead)) end
  end
  return v
end

test('habits: a clean driver has none', function()
  for name, road in pairs({straight = newRoad({{9000}}), winding = winding(60)}) do
    local h = show and watch(road, 300, function(w, t) return corner(w, 28), 1.5 + 0.3 * sin(t * 0.7) end)
    local g = show(h)
    check(#Habits.words(h) == 0, '%s: no words (%s)', name, table.concat(Habits.words(h), '; '))
    check(abs(g.dodge) < 0.15 and g.brakeCheck < 0.1 and g.weave < 0.1 and g.offRoad < 0.1, '%s: nothing guessed', name)
  end
  -- somebody who cuts corners: the inside of every bend
  local h = watch(winding(60), 300, function(w, t)
    local p = w.road.fine[clamp(math.floor(w.suspect.d + 25), 1, #w.road.fine)]
    return corner(w, 28), (p[4] or 0) == 0 and 1 or (p[4] > 0 and -2.5 or 2.5)
  end)
  local g = show(h)
  check(#Habits.words(h) == 0 and abs(g.dodge) < 0.3, 'cutting corners is no dodging, %.2f', g.dodge)
end)

test('habits: dodging to one side', function()
  for _, side in ipairs({-1, 1}) do
    local n, was, till = 0, false, -1
    local h = watch(newRoad({{9000}}), 280, function(w, t, near)
      if near and not was then n = n + 1 till = t + (n % 2 == 0 and 5.5 or 3) end -- sometimes before the police car is close
      was = near
      local s = n % 5 == 4 and -side or side -- four of five times
      return 28, t < till and t > till - 2 and s * 3 or 0
    end)
    local g = show(h)
    check(g.dodge * side > 0.35, 'side %d: guess %.2f, sure %.2f', side, g.dodge, g.sure)
    local words = Habits.words(h)
    check(words[1] and words[1]:find('Usually dodges to the ' .. (side < 0 and 'left' or 'right')), 'side %d: %s', side, words[1] or 'no words')
    check(words == Habits.words(h), 'the list is kept, not made again')
  end
end)

test('habits: little evidence', function()
  local h = watch(newRoad({{3000}}), 14, function(w, t) return 28, t > 3 and t < 5 and 3 or 0 end)
  local g = show(h)
  check(abs(g.dodge) < 0.3 and #Habits.words(h) == 0, 'one dodge: guess %.2f', g.dodge)
  g = Habits.guess(Habits.new())
  check(g.dodge == 0 and g.sure == 0 and #Habits.words(Habits.new()) == 0, 'nothing known: zeros')
end)

test('habits: brake checks and weaving', function()
  local h = watch(newRoad({{9000}}), 280, function(w, t) return t % 14 > 4 and t % 14 < 5.2 and 12 or 27, 1 end)
  local g = show(h)
  check(g.brakeCheck > 0.4, 'brake checks: %.2f', g.brakeCheck)
  check((Habits.words(h)[1] or ''):find('Brake%-checks'), 'words: %s', Habits.words(h)[1] or 'none')
  h = watch(winding(60), 300, function(w, t) return corner(w, 28), 1 end, {close = true})
  g = show(h)
  check(g.brakeCheck < 0.1, 'braking for bends is not a brake check: %.2f', g.brakeCheck)
  h = watch(newRoad({{9000}}), 280, function(w, t, near) return 27, near and 2.6 * sin(t * 2.2) or 0 end)
  g = show(h)
  check(g.weave > 0.4 and abs(g.dodge) < 0.3, 'weaving: %.2f, dodge %.2f', g.weave, g.dodge)
end)

test('habits: pushed by a police car is no dodge', function()
  local road = newRoad({{9000}})
  local h = watch(road, 200, function(w, t)
    local u = {length = 5, width = 2, speed = w.suspect.speed, s = 1, l = t % 8 < 2 and -1.9 or -4.5}
    w.units[2] = u
    u.x, u.y, u.dx, u.dy = w.suspect.x + u.l, w.suspect.y, 0, 1
    return 27, t % 8 < 2 and 3 or 0
  end)
  local g = show(h)
  check(abs(g.dodge) < 0.1, 'dodge %.2f', g.dodge)
end)

test('habits: roadblocks', function()
  local road = newRoad({{9000}})
  local h = watch(road, 250, function(w, t)
    local d = math.floor(w.suspect.d / 600) * 600 + 400
    w.env.hazards = {{kind = 'car', x = 0, y = d, z = 0, dx = 0, dy = 1, half = 2.5}, {kind = 'strip', x = 2, y = d + 7, z = 0, dx = 0, dy = 1, half = 2}}
    local near = d - w.suspect.d
    return 28, near > -20 and near < 80 and -3 or 0.5
  end)
  local g = show(h)
  check(g.pass < -0.5, 'passes on the left: %.2f', g.pass)
  check(abs(g.dodge) < 0.3, 'steering round a roadblock is no dodge: %.2f', g.dodge)
  check((table.concat(Habits.words(h), ' ')):find('roadblocks on the left'), 'words: %s', table.concat(Habits.words(h), '; '))
end)

-- turning at junctions: the suspect drives a zigzag through a grid, the road line always says "straight on"
test('habits: turns at junctions', function()
  local size = 160
  for _, mode in ipairs({'right', 'left', 'road bends'}) do
    local h, tracker = Habits.new(), Path.newTracker()
    local x, y, a, speed, driven = 0, 0, 0, 15, 0
    local env = {grip = 0.8, roomLeft = 5, roomRight = 5, road = {}, net = {graph = {j = {a = {}, b = {}, c = {}, d = {}}, k = {a = {}, b = {}}}}}
    local s = {length = 4.6, width = 1.9}
    local turn, sinceTurn, legs = nil, 0, 0
    local sx, sy, sa = 0, 0, 0 -- start of this leg
    local bend = mode == 'road bends'
    for i = 1, 200 / DT do
      local dx, dy = -sin(a), cos(a)
      local px, py = -sin(sa), cos(sa)
      local on = (x - sx) * px + (y - sy) * py
      local side = legs % 4 == 3 and mode ~= 'road bends' and (mode == 'right' and 1 or -1) or (mode == 'right' and -1 or 1) -- 3 of 4 one way
      -- the road ahead: straight on, or round the bend when it is one
      local pts = {}
      for d = -40, 260, 10 do
        if bend and d > size then
          local e, na = d - size, sa + side * math.pi / 2
          pts[#pts + 1] = {sx + px * size - sin(na) * e, sy + py * size + cos(na) * e, 0}
        else pts[#pts + 1] = {sx + px * d, sy + py * d, 0} end
      end
      tracker:setRoad(pts, 4)
      env.road.n2 = bend and 'k' or on > 60 and 'j' or 'k'
      if not turn and on > size - 14 then turn = side end
      if turn then
        local to = sa + turn * math.pi / 2
        a = a + turn * speed / 14 * DT
        if (a - to) * turn >= 0 then
          a, sa, turn, legs = to, to, nil, legs + 1
          sx, sy = x, y
        end
      end
      x, y = x - sin(a) * speed * DT, y + cos(a) * speed * DT
      s.x, s.y, s.z, s.dx, s.dy, s.speed = x, y, 0, -sin(a), cos(a), speed
      tracker:update(x, y, 0, s.dx, s.dy, speed, DT)
      Habits.learn(h, s, tracker, {}, env, DT)
    end
    local g = show(h)
    if bend then check(abs(g.turn) < 0.01, 'the road itself bends: %.2f', g.turn)
    else check(g.turn * (mode == 'right' and 1 or -1) > 0.25, '%s: %.2f after %d turns', mode, g.turn, h.turn.total) end
  end
end)

test('habits: drives recorded in the game', function()
  local ok, W = pcall(dofile, 'dev_tests/world_snowy.lua')
  if not ok or not W.drives then print('    no drives, skipped') return end
  local graph, pos = {}, {}
  for i, n in ipairs(W.nodes) do pos[i], graph[i] = {x = n[1], y = n[2], z = n[3]}, {} end
  for _, e in ipairs(W.edges) do local d = {inNode = e[1], oneWay = e[3], drivability = e[4]} graph[e[1]][e[2]], graph[e[2]][e[1]] = d, d end
  for _, drive in ipairs(W.drives) do
    local h, tracker = Habits.new(), Path.newTracker()
    local s, env = {length = 4.6, width = 1.9}, {grip = 0.55, roomLeft = 4, roomRight = 4, net = {graph = graph}}
    local police = {s = -9, l = 0, length = 5, width = 2, speed = 20} -- always close behind: the worst case for false alarms
    local wait, first, last = 0, drive[1][1], drive[#drive][1]
    local k, speed, dx, dy = 1, 0, 0, 1
    for t = first, last - 0.6, DT do
      while drive[k + 1] and drive[k + 1][1] <= t do k = k + 1 end
      local function at(time) -- smooth line through the recorded points
        local i = k
        while drive[i + 1] and drive[i + 1][1] <= time do i = i + 1 end
        local a, b, c, d = drive[max(1, i - 1)], drive[i], drive[min(#drive, i + 1)], drive[min(#drive, i + 2)]
        local f = clamp((time - b[1]) / max(0.001, c[1] - b[1]), 0, 1)
        local function mix(n) return 0.5 * (2 * b[n] + (c[n] - a[n]) * f + (2 * a[n] - 5 * b[n] + 4 * c[n] - d[n]) * f * f + (3 * b[n] - a[n] - 3 * c[n] + d[n]) * f ^ 3) end
        return mix(2), mix(3)
      end
      local x, y = at(t)
      local x2, y2 = at(t + 0.2)
      local v = sqrt((x2 - x) ^ 2 + (y2 - y) ^ 2) / 0.2
      if v > 1 then dx, dy = (x2 - x) / 0.2 / v, (y2 - y) / 0.2 / v end
      speed = speed + (v - speed) * 0.2
      s.x, s.y, s.z, s.dx, s.dy, s.speed = x, y, 0, dx, dy, speed
      wait = wait - DT
      if wait <= 0 then
        wait = 0.25
        local best, a, b = 1e9
        for _, e in ipairs(W.edges) do
          local p, q = pos[e[1]], pos[e[2]]
          if abs(p.x - x) < 120 and abs(p.y - y) < 120 then
            local ex, ey = q.x - p.x, q.y - p.y
            local f = clamp(((x - p.x) * ex + (y - p.y) * ey) / (ex * ex + ey * ey), 0, 1)
            local d = (p.x + ex * f - x) ^ 2 + (p.y + ey * f - y) ^ 2
            if d < best then best, a, b = d, e[1], e[2] end
          end
        end
        if a and best < 15 * 15 then
          local nodes, points = Roadline.build(graph, pos, a, b, dx, dy, 300)
          tracker:setRoad(points, 3.8)
          env.road = {n1 = nodes[1], n2 = nodes[2]}
        else tracker:setRoad(nil) env.road = nil end
      end
      tracker:update(x, y, 0, dx, dy, speed, DT)
      police.speed = speed
      Habits.learn(h, s, tracker, {police}, env, DT)
    end
    local g = Habits.guess(h)
    print(string.format('    %s %s %.0f s, %.1f km: dodges %d (%.2f), brakes %d (%.2f), weave %.2f, turns %d (%.2f), off %d (%.2f) | %s', drive.name, drive.mode, last - first, h.driven / 1000,
      h.dodge.total, g.dodge, h.brake.total, g.brakeCheck, g.weave, h.turn.total, g.turn, h.off.total, g.offRoad, table.concat(Habits.words(h), '; ')))
    check(h.turn.total < 8 and h.dodge.total < 25, 'no flood of false alarms')
  end
end)

test('cost per frame', function()
  local road = newRoad(LONG)
  local w = newWorld(road, 4, 28, pair(road, 90, 120))
  local plan = Rolling.plan(w.units, w.suspect, w.tracker, w.env)
  local h, t = Habits.new(), os.clock()
  for i = 1, 5000 do Rolling.update(plan, w.units, w.suspect, w.tracker, w.env, 0) end
  local a = (os.clock() - t) / 5000
  t = os.clock()
  for i = 1, 5000 do Habits.learn(h, w.suspect, w.tracker, w.units, w.env, 0.02) end
  local b = (os.clock() - t) / 5000
  t = os.clock()
  for i = 1, 5000 do Rolling.plan(w.units, w.suspect, w.tracker, w.env) end
  print(string.format('    rolling.update %.3f ms, habits.learn %.3f ms, rolling.plan %.3f ms', a * 1000, b * 1000, (os.clock() - t) / 5))
  check(a < 0.0005 and b < 0.0005, 'light')
end)

print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('tests failed', 0) end
