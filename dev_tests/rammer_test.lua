-- The heavy unit that comes head-on: it aims for the suspect all the way, but a swerve in the last moment gets past. And nobody plans a box when nobody is near.
package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local base = 'policecommand/lib/'
local rammer, roadnet, heat, tactics = require(base .. 'rammer'), require(base .. 'roadnet'), require(base .. 'heat'), require(base .. 'tactics')
local bad = 0
local function check(ok, text) print((ok and '  ok    ' or '  FAIL  ') .. text) if not ok then bad = bad + 1 end end
local function dice(...) local list, i = {...}, 0 return function() i = i % #list + 1 return list[i] end end
local function path(bend) -- it drives south, the suspect north
  local p = {}
  for y = 520, -420, -12 do p[#p + 1] = {bend and bend * math.sin(y / 120) or 0, y, 0} end
  return p
end
-- dodge(t, eta): where the suspect wants to be across the road. It gets there like a car, with 8 m/s2 to the side at most. slow: s the truck needs to do what it is told.
-- Returns the job, how far apart they are when they meet, and the most the truck moved sideways in a second
local function drive(dodge, bend, pair, react)
  local plan = {points = path(bend), most = 4.2, starts = pair and {{shift = -2.9}, {shift = 2.9}} or {{shift = 0}}}
  local solo, two = rammer.job(plan, 1, nil, dice(react or 0.5)), pair and rammer.job(plan, 2, nil, dice(react or 0.5))
  local cars = {{solo = solo, x = 0, y = 500, dx = 0, dy = -1, speed = 60}, two and {solo = two, x = 0, y = 500, dx = 0, dy = -1, speed = 60}}
  local sus = {x = 0, y = 0, dx = 0, dy = 1, speed = 45}
  local t, dt, side, at, v, late = 0, 1 / 60, 0, 0, 0, 0
  while t < 9 and not solo.passed do
    sus.y = sus.y + sus.speed * dt
    local left = dodge(t, solo.eta or 9) - at -- as late as it can it brakes the swerve again
    local go = left == 0 and 0 or left / math.abs(left) * math.sqrt(2 * 8 * math.abs(left))
    v = v + math.max(-8 * dt, math.min(8 * dt, go - v)) at = at + v * dt
    sus.x = (bend and bend * math.sin(sus.y / 120) or 0) + at
    for _, u in ipairs(cars) do
      local d = u.solo.line:advance(u.x, u.y)
      rammer.update(u.solo, u, sus, dt)
      local want = u.solo.want
      local shift = rammer.steer(u.solo, sus, dt)
      if u.solo.want ~= want and u.solo.eta < rammer.LAST then late = late + 1 end
      u.lies = (u.lies or shift) + (shift - (u.lies or shift)) * math.min(1, dt / 0.25) -- a heavy car: a quarter of a second behind its wheel
      if u.last then side = math.max(side, math.abs(u.lies - u.last) / dt) end
      u.last = u.lies
      local x, y, _, dx, dy = u.solo.line:at(d + u.speed * dt)
      u.x, u.y, u.dx, u.dy = x + dy * u.lies, y - dx * u.lies, dx, dy
    end
    t = t + dt
  end
  local apart = 99
  for _, u in ipairs(cars) do apart = math.min(apart, math.abs((sus.x - u.x) * u.dy - (sus.y - u.y) * u.dx)) end
  return solo, apart, side, late, cars
end
print('The rammer')
local HIT = 1.9 -- m from middle to middle: closer than that they touch
local solo, apart, side, late = drive(function(t) return t > 0.8 and 3 or 0 end)
check(solo.passed and apart < 0.4, string.format('the suspect changes the lane early: it comes along, %.1f m apart', apart))
check(side < 6 and late == 0, string.format('it moves over with %.1f m/s, never in the last half second', side))
solo, apart = drive(function(t) return math.floor(t / 1.1) % 2 == 0 and -3 or 3 end) check(apart < HIT, string.format('swinging from side to side does not help: %.1f m', apart))
for _, r in ipairs({0, 0.5, 1}) do
  local line = {}
  for _, e in ipairs({2.5, 2, 1.6, 1.3, 1.1, 1, 0.9, 0.8, 0.7, 0.6, 0.5}) do
    local _, a = drive(function(_, eta) return eta < e and 3.5 or 0 end, nil, nil, r)
    line[#line + 1] = string.format('%.1f s %.1f m', e, a)
  end
  print('        swerve before they meet: ' .. table.concat(line, ', '))
end
local function past(e, r) local _, a = drive(function(_, eta) return eta < e and 3.5 or 0 end, nil, nil, r) return a end
check(past(2, 0.5) < HIT and past(1.6, 0.5) < HIT, 'swerve too early and it still gets you')
check(past(0.9, 0.5) > HIT and past(0.8, 1) > HIT, 'swerve in the last second and it goes past')
solo, apart = drive(function(t) return t > 0.8 and 3 or 0 end, 25) check(apart < 1, string.format('in bends too, %.1f m apart', apart))
solo = drive(function(t) return t > 0.8 and 30 or 0 end) check(math.abs(solo.want) <= 4.2 and math.abs(solo.shift) <= 4.2, 'it never leaves the road for it')
local _, a, _, _, cars = drive(function() return 0 end, nil, true) check(a > HIT + 0.8, string.format('two of them: straight between them is a way, %.1f m to each', a))
_, a, _, _, cars = drive(function(t) return t > 0.5 and 3.6 or 0 end, nil, true)
check(a < 0.8 and cars[1].solo.shift < -2.5, string.format('beside them is none: the nearer one comes over (%.1f m), the other one keeps its lane', a))

print('Heat')
local function chase(speed, events)
  local h, t = heat.new(3), 0
  while h.level < 10 and t < 3600 do
    t = t + 0.1
    heat.update(h, speed, 0, 0.1)
    if events and t % 60 < 0.1 then -- a hard minute: a wreck, a ram, a roadblock, ten touches
      heat.add(h, 2.5, 'wreck') heat.add(h, 2, 'roadblock')
      heat.ram(h, {x = 0, y = 0, vx = 0, vy = 12}, {x = 0, y = 4, dx = 0, dy = 1, speed = 0, name = 'A'})
      for _ = 1, 10 do heat.add(h, 0.1, 'contact') end
    end
  end
  return t / 60
end
local hard, fast = chase(35, true), chase(45)
check(hard > 4.5 and hard < 9, string.format('heat 3 to 10 in a hard chase: %.1f minutes', hard))
check(fast > 8 and fast < 15, string.format('only by driving fast: %.1f minutes', fast))

print('Nobody near')
local near = tactics.new(10, dice(0.5))
for k, v in pairs({units = {{x = 0, y = -400}, {x = 0, y = 300, solo = {job = 'post'}}}, suspectAt = {x = 0, y = 0}}) do near[k] = v end
check(near:somebodyClose() == false, 'one is 400 m behind, one waits up the road: nobody is near')
local said = 0
near.sayOnce, near.leader, near.plays, near.play = function() said = said + 1 end, function() end, {}, 'chase'
near.fury, near.random = 1, dice(0.5)
near:decide({x = 0, y = 0, speed = 30}) check(near.play == 'chase' and said == 0, 'no box is planned, nothing is said')
near:setPlay('pin', 'Surround it') check(said == 0, 'and nobody says "Surround it"')
near.units[1].y = -30 near:decide({x = 0, y = 0, speed = 30}) check(near.play == 'box' and said == 1, 'one is there: "Set up the box"')
if bad > 0 then error(bad .. ' checks failed') end
