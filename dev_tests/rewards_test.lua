-- Small money for good driving: every kind with a hand-made drive, false alarms, tricks to get rich, and ten minutes of normal wild driving.
-- Run: python dev_tests/run_lua.py dev_tests/rewards_test.lua [show]
package.path = 'policecommand/lua/ge/extensions/beamforspeed/lib/?.lua;' .. package.path
local rewards = require('rewards')
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local KMH, PI = 1 / 3.6, math.pi
local cos, sin, floor, abs, min, max = math.cos, math.sin, math.floor, math.abs, math.min, math.max

local function world()
  return {me = {id = 1, x = 0, y = 0, z = 0, dx = 1, dy = 0, vx = 0, vy = 0, vz = 0, speed = 0, damage = 0, slide = 0, air = false, length = 4.6, width = 1.9},
    cars = {}, cops = {}, road = {on = true, limit = 25, against = false}, chase = {on = false}, touching = {}}
end
-- way = where it goes (rad), nose = where it points, both change in each(W, t, c, dt); c = {v, way, nose}
local function drive(r, W, v, time, each, dt, c)
  dt = dt or 1 / 60
  c = c or {way = 0, nose = 0}
  c.v = v
  local out, t = {sum = 0, all = {}}, 0
  while t < time - 1e-9 do
    t = t + dt
    c.off = 0
    if each then each(W, t, c, dt) end
    local m = W.me
    m.dx, m.dy, m.vx, m.vy = cos(c.nose + c.off), sin(c.nose + c.off), c.v * cos(c.way), c.v * sin(c.way)
    m.speed, m.slide = c.v, c.off
    m.x, m.y = m.x + m.vx * dt, m.y + m.vy * dt
    for _, o in ipairs(W.cars) do o.x, o.y = o.x + o.dx * o.speed * dt, o.y + o.dy * o.speed * dt end
    for _, o in ipairs(W.cops) do o.x, o.y = o.x + o.dx * o.speed * dt, o.y + o.dy * o.speed * dt end
    for _, e in ipairs(rewards.update(r, W, dt)) do
      out.sum, out.all[#out.all + 1] = out.sum + e.money, e
      out[e.kind] = (out[e.kind] or 0) + 1
      out.last = e
    end
    local l = rewards.live(r)
    if l then out.live = l.text end
  end
  return out
end
local function said(e) return e and string.format('%s %s %s $%d', e.text, tostring(e.value), e.unit, e.money) or 'nothing' end
-- a jump from t0 for `long` s, up and down like a stone
local function hop(W, t, dt, t0, long)
  local m = W.me
  if t > t0 and t <= t0 + long then
    if not m.air then m.vz = 9.81 * long / 2 end
    m.air, m.vz = true, m.vz - 9.81 * dt
  else m.air, m.vz = false, 0 end
end
local function car(key, x, y, v, back, id) return {key = key, id = id, x = x, y = y, z = 0, dx = back and -1 or 1, dy = 0, speed = v, length = 4.6, width = 1.9, kind = 'civil'} end

print('Air')
do
  local r = drive(rewards.new(), world(), 25, 6, function(W, t, c, dt) hop(W, t, dt, 1, 1) end) check(r.air == 1 and not r.jump, 'one second in the air: ' .. said(r.last))
  r = drive(rewards.new(), world(), 35, 6, function(W, t, c, dt) hop(W, t, dt, 1, 2) end) check(r.air == 1 and r.jump == 1, 'two seconds at 126 km/h: ' .. said(r.all[1]) .. ', ' .. said(r.all[2]))
  r = drive(rewards.new(), world(), 35, 6, function(W, t, c, dt) hop(W, t, dt, 1, 2) if t > 3.1 then W.me.damage = 3000 end end) check(#r.all == 0, 'the same with a bad landing: nothing')
  r = drive(rewards.new(), world(), 35, 6, function(W, t, c, dt) hop(W, t, dt, 1, 2) if t > 3.1 then W.me.damage = 400 end end) check(r.air == 1, 'a few scratches are fine')
  r = drive(rewards.new(), world(), 35, 6, function(W, t, c, dt) hop(W, t, dt, 1, 2) if t > 3.5 then c.v = 2 end end) check(#r.all == 0, 'landed, but not driving any more: nothing')
  r = drive(rewards.new(), world(), 25, 30, function(W, t, c, dt) hop(W, t % 3, dt, 1, 0.35) end) check(#r.all == 0, 'kerbs and bumps: nothing')
  r = drive(rewards.new(), world(), 20, 10, function(W, t) W.me.air = t > 1 and t < 6 end) check(not r.air, 'on the roof, sliding: no wheel on the ground, but it does not fall')
  r = drive(rewards.new(), world(), 0.5, 10, function(W, t, c, dt) hop(W, t, dt, 1, 1.5) end) check(#r.all == 0, 'dropped by a reset: nothing')
  r = drive(rewards.new(), world(), 30, 8, function(W, t, c, dt) if t < 2.2 then hop(W, t, dt, 1, 1.2) else hop(W, t, dt, 2.35, 0.7) end end) check(r.air == 1, 'a bounce is still one jump: ' .. said(r.all[1]))
end

print('Drift')
do
  local r = drive(rewards.new(), world(), 18, 6, function(W, t, c, dt) if t > 1 and t < 4 then c.off = 0.6 c.way = c.way + 0.4 * dt c.nose = c.way end end) check(r.drift == 1, '3 s at 35 degrees: ' .. said(r.last))
  r = drive(rewards.new(), world(), 18, 12, function(W, t, c, dt) if t > 1 and t < 9 then c.off = sin((t - 1) * 1.6) > 0 and 0.6 or -0.6 if abs(sin((t - 1) * 1.6)) < 0.3 then c.off = 0 end end end) check(r.drift == 1 and r.last.text == 'LINKED DRIFT', 'left, right, left: one drift, ' .. said(r.last))
  r = drive(rewards.new(), world(), 22, 60, function(W, t, c, dt) c.off = 0.2 * sin(t * 2) end) check(#r.all == 0, 'normal cornering up to 11 degrees: nothing')
  r = drive(rewards.new(), world(), 18, 6, function(W, t, c, dt) if t > 1 and t < 1.7 then c.off = 0.6 end end) check(not r.drift, 'a short slip: nothing')
  r = drive(rewards.new(), world(), 15, 8, function(W, t, c, dt) if t > 1 then c.off = min(PI, (t - 1) * 1.1) end end) check(not r.drift, 'it ends in a spin: nothing')
  r = drive(rewards.new(), world(), 15, 20, function(W, t, c, dt) c.off = PI end) check(#r.all == 0, 'reversing fast is no drift')
  r = drive(rewards.new(), world(), 18, 5, function(W, t, c, dt) if t > 1 and t < 4 then c.off = 0.6 end if t > 3 then W.me.damage = 5000 end end) check(#r.all == 0, 'into a wall in the middle of it: nothing')
  local way = drive(rewards.new(), world(), 14, 64, function(W, t, c, dt) if t < 60 then c.off = 0.7 c.way = c.way + 14 / 12 * dt c.nose = c.way end end)
  check(way.sum <= 20, 'one minute round and round on 24 m: ' .. said(way.last))
end

print('Other cars')
do
  local function pass(gap, v, his, back, o)
    local W = world()
    W.cars[1] = car('a', 80, -(1.9 + gap), his, back, 5)
    return drive(rewards.new(o), W, v, 8)
  end
  local r = pass(0.5, 30, 15, true) check(r.near == 1, 'oncoming, half a metre: ' .. said(r.last))
  r = pass(0.5, 30, 14) check(r.near == 1, 'overtaking, half a metre: ' .. said(r.last))
  r = pass(0.5, 30, 14, false, {mph = true}) check(r.last and r.last.unit == 'ft', 'in feet: ' .. said(r.last))
  check(#pass(1.3, 30, 15, true).all == 0, '1.3 m: nothing')
  check(#pass(0.5, 24, 14).all == 0, 'only 10 m/s faster: nothing')
  check(#pass(0.5, 0, 25, true).all == 0, 'somebody passes me while I stand: nothing')
  local W = world() W.cars[1] = car('a', 80, -2.4, 0, false, 5)
  r = drive(rewards.new(), W, 30, 8, function(W, t) W.touching[1] = t > 2.6 and t < 2.7 and 5 or nil end) check(#r.all == 0, 'it touched: nothing')
  W = world() W.cars[1] = car('a', 80, -2.4, 0) W.cars[1].z = 6
  check(#drive(rewards.new(), W, 30, 8).all == 0, 'a car on the bridge above: nothing')
  W = world() W.cars[1] = car('a', 80, -2.4, 0)
  local c = {way = 0, nose = 0}
  r = drive(rewards.new(), W, 30, 40, function(W, t, c) if t % 8 > 4 then c.way, c.nose = PI, PI else c.way, c.nose = 0, 0 end end, nil, c) check(r.near == 1, 'the same car again and again: once')
  for _, dt in ipairs({1 / 144, 1 / 25, 0.1}) do
    W = world() W.cars[1] = car('a', 82, -2.4, 25, true)
    r = drive(rewards.new(), W, 65, 5, nil, dt) local e for _, a in ipairs(r.all) do if a.kind == 'near' then e = a end end
    check(r.near == 1 and e.value == 0.5, string.format('at 324 km/h between the two with %d frames per second: %s', 1 / dt + 0.5, said(e)))
  end
  W = world() W.cars[1], W.cars[2] = car('a', 80, -2.6, 10), car('b', 84, 2.6, 0)
  W.cars[1].speed = 0
  r = drive(rewards.new(), W, 28, 6) check(r.needle == 1, 'between two cars: ' .. said(r.all[#r.all]))
  W = world() for i = 1, 6 do W.cars[i] = car(i, 40 * i, i % 2 == 0 and -4.5 or 4.5, 12) end
  r = drive(rewards.new(), W, 38, 14) check(r.weave == 1 and not r.near, 'six cars overtaken in 10 s: ' .. said(r.last))
  W = world() W.cops[1] = {id = 77, x = 80, y = -2.6, z = 0, dx = -1, dy = 0, speed = 20, siren = true}
  r = drive(rewards.new(), W, 28, 6) check(r.cop == 1, 'past a police car: ' .. said(r.last))
  W = world() W.cops[1] = {id = 77, x = 80, y = -2.6, z = 0, dx = -1, dy = 0, speed = 20, patrol = true}
  W.cars[1] = {key = 'p', id = 77, x = 80, y = -2.6, z = 0, dx = -1, dy = 0, speed = 20, kind = 'patrol'}
  r = drive(rewards.new(), W, 28, 6) check(#r.all == 1 and r.near == 1, 'a patrol that is in both lists counts once')
  W = world() W.cops[1] = {id = 77, x = -9, y = 0.4, z = 0, dx = 1, dy = 0, speed = 30, siren = true}
  r = drive(rewards.new(), W, 30, 60, function(W, t) W.cops[1].x = W.me.x + 7 * sin(t) W.cops[1].y = W.me.y + 2.5 end) check(#r.all == 0, 'a police car that stays beside me for a minute: nothing')
  W = world() W.cars[1] = car('a', 14, 0, 40)
  r = drive(rewards.new(), W, 40, 12, function(W, t, c) if t > 8 then W.me.y = 4 end end) check(r.draft == 1, 'behind a fast car: ' .. said(r.last))
end

print('Speed, wrong side, clean run, turns, two wheels')
do
  local function burst(kmh, long, o) return drive(rewards.new(o), world(), kmh * KMH, long + 3, function(W, t, c) c.v = (t < long and kmh or 150) * KMH end) end
  local r = burst(210, 5) check(r.speed == 1 and r.last.text == 'HIGH SPEED', '5 s at 210: ' .. said(r.last))
  local long = burst(210, 15) check(long.speed == 1 and long.sum > 4 * r.sum, '15 s of it are worth more than three times as much: ' .. said(long.last))
  check(burst(300, 5).sum > 2 * r.sum, 'and 300 pays more than 210: ' .. said(burst(300, 5).last))
  r = drive(rewards.new(), world(), 199 * KMH, 25) check(not r.speed, '199: nothing')
  check(#burst(210, 3).all == 0, '3 s at 210: nothing')
  r = drive(rewards.new(), world(), 200 * KMH, 30, function(W, t, c) c.v = (200 + min(120, t * 5)) * KMH end) check(r.speed == 1, 'from 200 up to 320 in 30 s, paid on the way: ' .. said(r.all[1]))
  r = drive(rewards.new(), world(), 8, 20, function(W, t) W.me.vz = -80 end) check(#r.all == 0, 'falling at 288 km/h is not speed')
  r = burst(210, 5, {mph = true}) check(r.last.value == 130 and r.last.unit == 'mph', 'in mph: ' .. said(r.last))
  local W = world() for i = 1, 6 do W.cars[i] = car(i, 100 * i, -4.5, 15, true) end
  r = drive(rewards.new(), W, 25, 12, function(W, t) W.road.against = t > 1 and t < 9 end) check(r.against == 1, '8 s against the traffic: ' .. said(r.last))
  local empty = drive(rewards.new(), world(), 25, 12, function(W, t) W.road.against = t > 1 and t < 9 end) check(empty.against == 1 and empty.sum * 3 < r.sum, 'the same on an empty road: ' .. said(empty.last))
  r = drive(rewards.new(), world(), 25, 12, function(W, t) W.road.against = t % 4 < 2 end) check(not r.against, '2 s to overtake: nothing')
  r = drive(rewards.new(), world(), 30, 210) check(r.clean == 3, '6 km without touching anything: ' .. said(r.all[1]) .. ' ... ' .. said(r.last))
  r = drive(rewards.new(), world(), 30, 210, function(W, t) W.touching[1] = t % 50 < 0.1 and 9 or nil end) check(not r.clean, 'touching somebody every 50 s: nothing')
  -- handbrake: the nose turns by 90 degrees, the way follows
  local function spin(deg, v, back)
    local to = deg * PI / 180
    return drive(rewards.new(), world(), v, 7, function(W, t, c, dt)
      local k = max(0, min(1, (t - 1) / 1.4))
      if back then c.way, c.nose, c.v = PI, k * PI, v else
        c.nose = k * to
        c.way = max(0, min(1, (t - 1.7) / 1.1)) * to
        c.v = t < 1 and v or max(8, v - (t - 1) * 5)
      end
    end)
  end
  r = spin(90, 17) check(r.turn == 1, 'handbrake turn: ' .. said(r.all[1]))
  r = spin(180, 17) check(r.turn == 1 and r.all[1].text == 'HANDBRAKE 180', 'all the way round: ' .. said(r.all[1]))
  r = spin(180, 14, true) check(r.jturn == 1, 'from reverse: ' .. said(r.all[1]))
  r = drive(rewards.new(), world(), 14, 30, function(W, t, c, dt) c.way = c.way + 14 / 15 * dt c.nose = c.way end) check(not r.turn and not r.spin, 'round a roundabout: nothing')
  W = world()
  r = drive(rewards.new(), W, 18, 9, function(W, t) W.me.wheels = t > 2 and t < 5 and 2 or 4 end) check(r.wheels == 1, 'two wheels for 3 s: ' .. said(r.last))
end

print('The chain')
do
  local function mult(r) return select(3, rewards.combo(r)) end
  local r, W = rewards.new(), world()
  drive(r, W, 60, 1) check(mult(r) == 1, 'nothing special: x1')
  drive(r, W, 60, 10) local one = r.mult check(one > 1.1 and one < 1.3, string.format('10 s fast: it creeps up to x%.2f', one))
  drive(r, W, 60, 5, function(W) W.road.against = true end) check(r.mult > one + 0.35, string.format('on the wrong side as well: x%.2f', r.mult))
  local list = rewards.show(r)
  check(#list == 2 and list[1].name == 'HIGH SPEED' and list[1].live and list[2].name == 'WRONG SIDE' and list[1].value > 10 and list[1].id ~= list[2].id, 'two rows that count up: ' .. list[1].value .. ' and ' .. list[2].value)
  local v1 = list[1].value drive(r, W, 60, 2) local first = rewards.show(r)[1].value - v1
  W.cars[1] = car('a', W.me.x + 80, W.me.y - 2.4, 15, true) local before = r.mult
  drive(r, W, 60, 2.5) check(r.mult >= before + 0.25, string.format('a close call: x%.2f', r.mult))
  list = rewards.show(r) local seen = false for _, e in ipairs(list) do if e.name == 'NEAR MISS' and not e.live and e.value > 0 then seen = true end end check(seen and #list <= 4, 'it stands there for a moment with what it paid')
  W.road.against = false
  drive(r, W, 20, 5) check(mult(r) > 1, 'five seconds of nothing: the chain still holds')
  drive(r, W, 20, 3) check(mult(r) == 1 and rewards.combo(r) == 0 and #rewards.show(r) == 0, 'then it is over')
  r, W = rewards.new({free = true}), world()
  for i = 1, 60 do W.cars[i] = car(i, 100 * i, i % 2 == 0 and 2.4 or -2.4, 15, true) end
  drive(r, W, 60, 40) check(mult(r) == 5, 'never more than x5')
  drive(r, W, 60, 0.3, function(W) W.me.damage = 4000 end) list = rewards.show(r) check(mult(r) == 1 and not (list[1] and list[1].live) and select(2, rewards.combo(r)) == 0, 'a hard crash ends it at once')
  local a, b = drive(rewards.new({free = true}), world(), 60, 200, function(W, t, c) c.v = t % 40 < 30 and 60 or 20 end), drive(rewards.new(), world(), 60, 200, function(W, t, c) c.v = t % 40 < 30 and 60 or 20 end)
  check(a.sum > 2 * b.sum, string.format('points do not wear out: %d, in the career $%d', a.sum, b.sum))
end

print('Combo, crash, reset')
do
  local r = rewards.new()
  local W = world() for i = 1, 3 do W.cars[i] = car(i, 100 * i, -2.4, 15, true) end
  local o = drive(r, W, 60, 9, function(W, t, c, dt) if t > 5.5 and t < 7 then c.off = 0.6 end hop(W, t, dt, 2, 1) end)
  local n = rewards.combo(r) check(n >= 3, 'near miss, speed, drift, air: combo ' .. n .. ', ' .. said(o.last))
  drive(r, W, 60, 0.5, function(W) W.me.damage = 4000 end) check(rewards.combo(r) == 0, 'a crash ends it')
  r = rewards.new()
  o = drive(r, world(), 30, 30, function(W, t, c, dt) if floor(t / dt) % 200 == 0 then W.me.x = W.me.x + 500 end c.off = 0.6 end) check(o.sum <= 40, 'teleports all the time while sliding: $' .. o.sum)
  o = drive(rewards.new(), world(), 60, 60, function(W, t, c, dt) if floor(t / dt) % 240 == 0 then W.me.x = 0 end end) check(#o.all == 0, 'put back to the start every 4 s: nothing')
  o = drive(rewards.new(), world(), 60, 60, function(W, t, c, dt) W.busy = 'shop' end) check(#o.all == 0, 'in a garage: nothing')
  r, W = rewards.new(), world() W.me.air, W.me.speed, W.me.vx = true, 60, 60
  local k = 0 for _ = 1, 3000 do k = k + #rewards.update(r, W, 0) end check(k == 0 and #rewards.update(r, {}, 0.02) == 0, 'paused, or no car: nothing')
  W = {me = {id = 1, x = 0, y = 0, z = 0, dx = 1, dy = 0, speed = 30}}
  check(pcall(function() for i = 1, 300 do W.me.x = i * 0.6 rewards.update(r, W, 0.02) rewards.live(r) end end), 'a W with nothing but the car')
end

---------------------------------------------------------------------------------------------------
-- Ten minutes of wild driving on a made-up road: bends, right-angle corners, traffic both ways, small hills
---------------------------------------------------------------------------------------------------

local function wild(seed, dt, mad) -- mad: a driver who does not let one chance go by
  math.randomseed(seed)
  local rnd = math.random
  -- the middle of the road, one point per metre; bend = how tight
  local X, Y, H, B = {}, {}, {}, {}
  local x, y, h, bend, left, corner = 0, 0, 0, 0, 200, 900
  for i = 1, 45000 do
    left, corner = left - 1, corner - 1
    if left <= 0 then
      if corner <= 0 then bend, left, corner = (rnd() < 0.5 and 1 or -1) / 13, 20, 700 + 900 * rnd()
      elseif bend == 0 then bend, left = (rnd() < 0.5 and 1 or -1) / (50 + 250 * rnd()), 40 + 80 * rnd()
      else bend, left = 0, 80 + 400 * rnd() end
    end
    h, x, y = h + bend, x + cos(h), y + sin(h)
    X[i], Y[i], H[i], B[i] = x, y, h, abs(bend)
  end
  local r, W = rewards.new(), world()
  local cars = {}
  for i = 1, mad and 9 or 7 do cars[i] = {key = 0, s = 0, length = 4.6, width = 1.9, z = 0, kind = 'civil'} end
  local key = 0
  local function put(c, from, to)
    key = key + 1
    c.key, c.s, c.back, c.speed = key, from + (to - from) * rnd(), rnd() < 0.5, 13 + 8 * rnd()
    c.lat = c.back and 1.8 + rnd() * 0.5 or -1.8 - rnd() * 0.5
  end
  for _, c in ipairs(cars) do put(c, 60, 900) end
  W.cars = cars
  local s, lat, v, damage, want, slide, airT, nextJump, stun, crashes = 10, -1.8, 10, 0, -1.8, 0, 0, 30, 0, 0
  local kinds, sum, t, count = {}, 0, 0, 0
  local top = 52
  while t < 600 do
    t = t + dt
    local i = floor(s)
    -- as fast as the next bends allow
    local go = (t % 200 > 150) and 62 or 42 -- a stretch of motorway now and then
    for k = 0, 90, 10 do local b = B[min(#B, i + k)] if b > 0 then go = min(go, max(12, math.sqrt(9 / b)) + k * 0.25) end end
    if stun > 0 then stun = stun - dt go = 5 end
    -- round the cars, sometimes closely
    local near, nearD = nil, 70
    for _, c in ipairs(cars) do
      c.s = c.s + (c.back and -1 or 1) * c.speed * dt
      if c.s < s - 100 or c.s > s + 1000 then put(c, s + 500, s + 950) end
      local d = c.s - s
      if d > -7 and d < nearD then near, nearD = c, d end
    end
    -- behind a slow one while somebody comes the other way: wait for a gap, most of the time
    local wait = false
    if near and not near.back and near.s - s > 5 and lat < 0 then
      for _, c in ipairs(cars) do if c.back and c.s > near.s - 25 and c.s - s < 45 + 3 * v then wait = true end end
      if wait and near.s - s < 12 + v - near.speed + (v - near.speed) ^ 2 / 14 then go = min(go, near.speed) end
    end
    v = v + max(-11 * dt, min(6 * dt, go - v))
    if wait then want, W.near = -1.8, nil
    elseif near and near ~= W.near then
      W.near = near
      local gap = 0.35 + (mad and 2.6 or 3.4) * rnd()
      want = near.lat + (near.lat > 0 and -1 or 1) * (1.9 + gap)
      if rnd() < 0.025 then want = near.lat + 0.8 end -- did not work out
    elseif not near then want = -1.8 end
    lat = lat + max(-5 * dt, min(5 * dt, want - lat))
    s = s + v * dt
    i = floor(s)
    local f, hh = s - i, H[i]
    local m = W.me
    -- the back steps out in the tight ones
    local b = B[i]
    if b == 0 then W.slides = mad or rnd() < 0.5 end
    local out = (b > 1 / 80 and v > 10 and W.slides) and (H[i + 1] > H[i] and 1 or -1) * (b > 1 / 20 and 0.9 or 0.45) or 0
    slide = slide + max(-2.5 * dt, min(2.5 * dt, out - slide))
    nextJump = nextJump - dt
    if nextJump <= 0 and v > 25 then airT, nextJump = 0.35 + 1.1 * rnd(), (mad and 25 or 50) + 70 * rnd() m.vz = 9.81 * airT / 2 end
    m.air = airT > 0
    if m.air then airT, m.vz = airT - dt, m.vz - 9.81 * dt else m.vz = 0 end
    m.x, m.y = X[i] + f * cos(hh) - sin(hh) * lat, Y[i] + f * sin(hh) + cos(hh) * lat
    m.dx, m.dy, m.speed = cos(hh + slide), sin(hh + slide), v
    m.vx, m.vy = v * cos(hh), v * sin(hh)
    W.road.against = lat > 0.3
    W.touching[1] = nil
    for _, c in ipairs(cars) do
      local j = max(1, min(#X, floor(c.s)))
      local g, ch = c.s - j, H[j]
      c.x, c.y = X[j] + g * cos(ch) - sin(ch) * c.lat, Y[j] + g * sin(ch) + cos(ch) * c.lat
      local way = c.back and -1 or 1
      c.dx, c.dy = way * cos(ch), way * sin(ch)
      if abs(c.s - s) < 4.6 and abs(c.lat - lat) < 1.85 and stun <= 0 then
        c.id, W.touching[1] = 50, 50
        damage, stun, v, crashes = damage + 2500 + 5000 * rnd(), 3, v * 0.4, crashes + 1
        put(c, s + 500, s + 950)
      end
    end
    m.damage = damage
    for _, e in ipairs(rewards.update(r, W, dt)) do
      sum, count = sum + e.money, count + 1
      kinds[e.text] = kinds[e.text] or {0, 0}
      kinds[e.text][1], kinds[e.text][2] = kinds[e.text][1] + 1, kinds[e.text][2] + e.money
    end
  end
  return sum, count, kinds, crashes, s
end

print('Ten minutes of wild driving')
local normal = 0
do
  local lo, hi, n, entries, all = 1e9, 0, 8, 0, {}
  for seed = 1, n do
    local sum, count, kinds, crashes, s = wild(seed, 1 / 30)
    normal, lo, hi, entries = normal + sum / n, min(lo, sum), max(hi, sum), entries + count / n
    for k, v in pairs(kinds) do all[k] = all[k] or {0, 0} all[k][1], all[k][2] = all[k][1] + v[1] / n, all[k][2] + v[2] / n end
    print(string.format('        drive %d: $%d in %d rewards, %.0f km, %d crashes', seed, sum, count, s / 1000, crashes))
  end
  for k, v in pairs(all) do print(string.format('          %-16s %5.1f times  $%.0f', k, v[1], v[2])) end
  check(normal >= 300 and normal <= 580, string.format('on average $%.0f (%d to %d), one every %.0f s', normal, lo, hi, 600 / entries))
  local mad = 0 for seed = 1, 4 do mad = mad + wild(seed, 1 / 30, true) / 4 end
  check(mad > normal and mad < 2 * normal, string.format('somebody who takes every chance: $%.0f', mad))
  local slow = 0 for seed = 1, 4 do slow = slow + wild(seed, 0.1) / 4 end
  check(slow > normal * 0.7 and slow < normal * 1.3, string.format('with 10 frames per second $%.0f', slow))
end

print('Tricks to get rich, ten minutes each')
do
  local function try(name, v, each, W, c, most)
    W = W or world()
    local o = drive(rewards.new(), W, v, 600, each, 1 / 30, c)
    check(o.sum <= (most or 2) * normal, string.format('%-46s $%d', name, o.sum))
    return o.sum
  end
  try('round and round on a parking lot', 14, function(W, t, c, dt) W.road.on = false c.off = 0.7 c.way = c.way + 14 / 14 * dt c.nose = c.way end)
  try('the same, with a stop every 8 s', 14, function(W, t, c, dt) c.off = t % 8 < 6 and 0.7 or 0 c.way = c.way + 14 / 14 * dt c.nose = c.way end)
  try('one long drift, straight on for ever', 25, function(W, t, c, dt) c.off = t % 14 < 12 and 0.8 or 0 end)
  try('over the same ramp again and again', 30, function(W, t, c, dt) if t % 12 < dt then W.me.x = 0 end c.way = t % 12 / 12 * 2 * PI c.nose = c.way hop(W, t % 12, dt, 1, 1.8) end)
  try('handbrake turns on one spot', 15, function(W, t, c, dt) local k = floor(t / 5) c.nose = (k + min(1, t % 5 / 1.4)) * PI c.way = (k + max(0, min(1, (t % 5 - 0.7) / 1.1))) * PI end)
  try('210 km/h on an empty motorway', 210 * KMH)
  try('360 km/h on an empty motorway', 100)
  try('on the wrong side of an empty road', 25, function(W, t) W.road.against = t % 20 < 18 end)
  local W = world() for i = 1, 40 do W.cars[i] = car(i, 30 * i, i % 2 == 0 and 2.4 or -2.4, 0) end
  try('up and down a street of parked cars', 25, function(W, t, c) c.way = floor(t / 50) % 2 * PI c.nose = c.way end, W)
  W = world() W.cars[1] = car('a', 14, 0, 40)
  try('behind the same fast car', 40, function(W, t) W.me.y = t % 12 < 10 and 0 or 5 W.cars[1].x = W.me.x + 14 end, W)
  -- a new pair of cars every 6 s, forever, never a mistake: that is no simple trick any more, but it has to have an end too
  W = world() for i = 1, 200 do W.cars[i] = car(i, 100 * i, i % 2 == 0 and 2.4 or -2.4, 0) end
  try('a perfect robot: 200 new cars at 0.5 m', 33, function(W, t) end, W)
  W = world() for i = 1, 200 do W.cars[i] = car(i, 190 * i, i % 2 == 0 and 2.4 or -2.4, 0) end
  try('and it jumps, drifts and speeds as well', 62, function(W, t, c, dt) hop(W, t % 15, dt, 2, 1.5) if t % 15 > 6 and t % 15 < 9 then c.off = 0.7 end W.road.against = t % 30 > 20 end, W, nil, 2.5)
end

print('Garbage')
do
  local r, W = rewards.new(), world()
  for i = 1, 60 do W.cars[i] = car(i, i * 9, i % 2 * 9 - 4.5, 15) end
  drive(r, W, 20, 3)
  if jit then jit.off() jit.flush() end -- its compiled code would count as garbage
  collectgarbage() collectgarbage('stop')
  local before = collectgarbage('count')
  local m = W.me
  for _ = 1, 10000 do m.x = m.x + 20 * 0.016 for i = 1, 60 do W.cars[i].x = W.cars[i].x + 0.24 end rewards.update(r, W, 0.016) rewards.live(r) end
  local kb = collectgarbage('count') - before
  collectgarbage('restart')
  check(kb < 100, string.format('10,000 frames with 60 cars make %.1f KB of garbage', kb))
  if jit then jit.on() end
  local t = os.clock()
  for i = 1, 60 do W.cars[i].x, W.cars[i].speed = m.x + i * 1.2 - 36, 20 end
  for _ = 1, 100000 do m.x = m.x + 0.32 for i = 1, 60 do W.cars[i].x = W.cars[i].x + 0.32 end rewards.update(r, W, 0.016) end
  print(string.format('        %.1f microseconds per frame with 60 cars within 40 m', (os.clock() - t) / 100000 * 1e6))
end

print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('failed') end
