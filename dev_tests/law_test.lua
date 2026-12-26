-- Traffic law: every offence with a hand-made drive, who sees it, what it costs, and calls by other drivers.
-- Run: python dev_tests/run_lua.py dev_tests/law_test.lua
package.path = 'policecommand/lua/ge/extensions/beamforspeed/lib/?.lua;' .. package.path
local law = require('law')
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local function dice(v) return function() return v end end
local KMH = 1 / 3.6

local function world(limit)
  return {time = 0, me = {id = 1, x = 0, y = 0, z = 0, dx = 1, dy = 0, vx = 0, vy = 0, vz = 0, speed = 0, damage = 0, slide = 0, air = false},
    cars = {}, cops = {}, road = {on = true, limit = (limit or 50) * KMH, against = false}, chase = {on = false, heat = 1, unseen = 0}, touching = {}}
end
-- drives straight on along x for `time` s. each(W, t) may change anything. Returns all offences, orders and calls
local function drive(l, W, kmh, time, each, dt)
  dt = dt or 1 / 50
  local out = {n = 0, orders = {}, calls = {}, all = {}}
  local t = 0
  while t < time - 1e-9 do
    t = t + dt
    local m = W.me
    m.speed = kmh * KMH
    if each then each(W, t, dt) end
    m.vx, m.vy = m.dx * m.speed, m.dy * m.speed
    m.x, m.y = m.x + m.vx * dt, m.y + m.vy * dt
    for _, c in ipairs(W.cars) do c.x, c.y = c.x + c.dx * c.speed * dt, c.y + c.dy * c.speed * dt end
    for _, c in ipairs(W.cops) do c.x, c.y = c.x + c.dx * c.speed * dt, c.y + c.dy * c.speed * dt end
    for _, o in ipairs(law.update(l, W, dt)) do
      out.all[#out.all + 1] = o
      if not o.same then out.n = out.n + 1 out[o.kind] = (out[o.kind] or 0) + 1 end
      if o.seenBy then out.seen = (out.seen or 0) + 1 end
    end
    local o, c = law.order(l), law.call(l)
    if o then o.t = t out.orders[#out.orders + 1] = o end
    if c then c.t = t out.calls[#out.calls + 1] = c end
  end
  return out
end
local function cop(x, y, o)
  local c = {id = 90, x = x, y = y, z = 0, dx = -1, dy = 0, speed = 0, patrol = true}
  for k, v in pairs(o or {}) do c[k] = v end
  return c
end

print('Speeding')
do
  local r = drive(law.new(dice(0.9)), world(), 60, 30) check(r.n == 0, '60 in a 50 zone: nothing')
  r = drive(law.new(dice(0.9)), world(), 64, 30) check(r.n == 0, '64 in a 50 zone: nothing, it starts 15 km/h over')
  r = drive(law.new(dice(0.9)), world(120), 142, 30) check(r.n == 0, '142 in a 120 zone: under 20 %, nothing')
  r = drive(law.new(dice(0.9)), world(), 94, 1) check(r.n == 0, 'one second of 94: nothing')
  r = drive(law.new(dice(0.9)), world(), 94, 25) check(r.speeding == 1 and r.all[#r.all].level == 2 and r.all[#r.all].text == 'Speeding: 94 in a 50 zone', '25 s of 94 in 50 is one offence: ' .. r.all[#r.all].text)
  r = drive(law.new(dice(0.9)), world(), 94, 100) check(r.speeding == 4, '100 s of it are ' .. r.speeding)
  r = drive(law.new(dice(0.9)), world(), 160, 10) check(r.speeding == 1 and r.all[#r.all].level == 3 and r.all[#r.all].fine == 260, '160 in 50: the worst step')
  local l = law.new(dice(0.9), {mph = true})
  r = drive(l, world(56.3), 151, 5) check(r.all[1].text == 'Speeding: 94 in a 35 zone', 'in mph: ' .. r.all[1].text)
  r = drive(law.new(dice(0.9)), world(), 70, 60, function(W, t) W.me.speed = (t % 4 < 2.4 and 70 or 60) * KMH end) check((r.speeding or 0) <= 3, 'to and fro over the edge for a minute: ' .. tostring(r.speeding))
  r = drive(law.new(dice(0.9)), world(100), 100, 10, function(W, t) W.road.limit = (t > 4 and 50 or 100) * KMH W.me.speed = (t < 4 and 100 or math.max(50, 100 - (t - 4) * 20)) * KMH end) check(r.n == 0, 'braking from 100 into a 50 zone: nothing')
  r = drive(law.new(dice(0.9)), world(130), 130, 20, function(W, t) W.road.limit = ((t % 5 > 3.5) and 30 or 130) * KMH end) check(r.n == 0, 'side roads under a motorway bridge: nothing')
  local W = world() W.road = nil
  r = drive(law.new(dice(0.9)), W, 200, 20) check(r.n == 0, 'off the road: no limit')
  W = world() W.road.limit = nil
  r = drive(law.new(dice(0.9)), W, 200, 20) check(r.n == 0, 'a road without a known limit: nothing')
end

print('Red light, wrong side, reckless, race')
do
  local r = drive(law.new(dice(0.9)), world(), 40, 10, function(W, t) W.road.red = t > 3 and t < 3.5 end) check(r.redlight == 1 and r.n == 1, 'one red light, told for half a second, is one offence')
  r = drive(law.new(dice(0.9)), world(), 6, 10, function(W, t) W.road.red = t > 3 and t < 3.5 end) check(r.n == 0, 'rolling over the line at 6 km/h: nothing')
  r = drive(law.new(dice(0.9)), world(), 50, 12, function(W, t) W.road.against = t > 3 and t < 6 end) check(r.n == 0, '3 s on the other side to overtake: nothing')
  r = drive(law.new(dice(0.9)), world(), 50, 12, function(W, t) W.road.against = t > 3 end) check(r.wrongside == 1 and r.all[#r.all].fine == 220, '9 s: wrong side, and it got worse')
  r = drive(law.new(dice(0.9)), world(), 50, 12, function(W, t) W.road.against, W.road.junction = true, true end) check(r.n == 0, 'inside a junction: nothing')
  r = drive(law.new(dice(0.9)), world(100), 90, 4, function(W, t) W.me.slide = 0.7 end) check(r.n == 0, 'a 4 s drift: nothing yet')
  r = drive(law.new(dice(0.9)), world(100), 90, 20, function(W, t) W.me.slide = 0.7 end) check(r.reckless == 1, '20 s of drifting: reckless, once')
  local W = world() W.busy = 'race'
  r = drive(law.new(dice(0.9)), W, 110, 30) check(r.racing == 1, 'racing through the city: street racing, once in half a minute')
  W = world() W.busy = 'race'
  r = drive(law.new(dice(0.9)), W, 50, 30) check(r.n == 0, 'a race at the limit is no offence')
end

print('Who sees it')
do
  local l, W = law.new(dice(0.9)), world()
  W.cops[1] = cop(300, 5)
  local r = drive(l, W, 94, 25)
  check(r.speeding == 1 and r.seen == 1 and #r.orders == 1 and r.orders[1].act == 'stop' and r.orders[1].cop == 90 and r.orders[1].heat == 1, 'a patrol comes into sight later: seen once, counted once, stop with heat 1')
  local fine, laws, n = law.ticket(l)
  check(fine == 130 and laws[1] == 'Speeding: 94 in a 50 zone' and n == 1, 'the ticket: $' .. fine .. ', ' .. laws[1])
  law.paid(l, 90)
  check(law.ticket(l) == 0, 'paid: nothing left')
  W = world() W.cops[1] = cop(300, 5) W.sees = function() return false end
  r = drive(law.new(dice(0.9)), W, 94, 25) check(r.speeding == 1 and not r.seen and #r.orders == 0, 'a house in between: counted, but no stop')
  W = world() W.cops[1] = cop(-60, 5, {speed = 94 * KMH, dx = 1, x = 60})
  r = drive(law.new(dice(0.9)), W, 94, 5) check(not r.seen, '60 m ahead of us and driving the same way: he has his back to us')
  W = world() W.cops[1] = cop(-60, 5, {speed = 60 * KMH, dx = 1, x = 60})
  r = drive(law.new(dice(0.9)), W, 94, 12, function(W, t) W.cops[1].x = 60 + 60 * KMH * t end) check(r.seen, 'we overtake him: now he sees us')
  W = world() W.cops[1] = cop(0, 60, {speed = 75 * KMH, dx = 0.6, dy = 0.8}) -- the owner's run on 26 December: 206 on another road, 96 to 58 m behind the back of a patrol
  r = drive(law.new(dice(0.9)), W, 206, 2.5, function(W, t) W.cops[1].x, W.cops[1].y = W.me.x + 34, 48 end) check(r.speeding == 1 and not r.seen and #r.orders == 0, 'on another road behind his back: nobody has seen it')
  W = world() W.cops[1] = cop(0, 0, {dx = 0, dy = 1}) W.cops[1].y = 40 -- parked, across the road, 40 m beside it
  r = drive(law.new(dice(0.9)), W, 94, 4, function(W, t) W.cops[1].x = W.me.x + 12 end) check(not r.seen, 'parked with the back to the road: not seen either')
  W.cops[1].dy = -1 r = drive(law.new(dice(0.9)), W, 94, 4, function(W, t) W.cops[1].x = W.me.x + 12 end) check(r.seen, 'parked with a view of the road: seen')
  do -- the warning on the map says the same as the law
    local l = law.new(dice(0.9)) W = world() W.cops[1] = cop(100000, 0) W.cops[1].speed = 0
    drive(l, W, 94, 0.2) check(law.risk(l, W) == nil, 'too fast, and no patrol near: no warning')
    W.cops[1].x, W.cops[1].y = W.me.x + 100 + 0.5 * math.max(law.WARN, W.me.speed * law.WARN_FOR), 0 local a = law.risk(l, W) check(a and a.near == 0.5 and a.text == 'Speeding', 'a patrol 3 s or 60 m outside of its circle: half of the warning')
    W.cops[1].x = W.me.x + 99 check(law.risk(l, W).near == 1 and law.range(l, W.cops[1]) == 100, 'inside of its circle: all of it')
    law.rest(l, 45) check(law.risk(l, W) == nil and law.range(l, W.cops[1]) == 0, 'the calm after a chase: no circle and no warning')
    l.time = l.time + law.CALM + 0.1 check(law.range(l, W.cops[1]) == 100, 'ten seconds later the cars of the last chase look again')
  end
  do -- busted: ten seconds of driving in which nobody comes, whatever happens. The arrest itself does not count
    local l = law.new(dice(0.9)) W = world() W.known = 9 W.cops[1] = cop(-30, 5, {speed = 200 * KMH, dx = 1}) law.reset(l) law.rest(l, 45) law.letGo(l)
    W.chase = {on = true, heat = 5, caught = true, unseen = 0} drive(l, W, 0, 15) W.chase = {on = false} drive(l, W, 0, 20)
    check(law.peaceful(l) and law.range(l, W.cops[1]) == 0, 'the arrest and the page take their time: the ten seconds have not begun')
    law.crime(l, 'hitcop', W.me.x, W.me.y, 0) law.lasered(l, W.cops[1].id, 60, 14) law.provoked(l, W.cops[1].id)
    W.cops[1].x = W.me.x - 30 local r = drive(l, W, 200, 9.5) check(#r.orders == 0 and #l.list == 0, 'racing past them for 9.5 s: nobody comes')
    drive(l, W, 50, 1) check(not law.peaceful(l) and #l.book == 0 and not law.order(l), 'then it is over, and nothing of it is held against him')
    W.cops[1].x = W.me.x - 30 r = drive(l, W, 200, 5) check(#r.orders >= 1 and r.orders[1].act == 'stop', 'from then on they look again')
    law.letGo(l) W.chase = {on = true, heat = 4, unseen = 0} drive(l, W, 100, 0.2) check(not law.peaceful(l), 'whoever brings them upon himself has no peace')
  end
  do -- the ten seconds are over as soon as he rams them (26 Dec: stuck in a jam the clock stood still, and he could smash into them for minutes)
    local function rammed(speeds, o)
      local l, W = law.new(dice(0.5)), world() law.reset(l) law.rest(l, 45) law.letGo(l)
      local r = {hitcop = 0, orders = {}}
      for _, v in ipairs(speeds) do
        local c = {key = 'k1', id = 7, x = W.me.x + 30, y = 0, z = 0, dx = -1, dy = 0, speed = 0, length = 4.5, width = 1.9, kind = 'patrol', real = true}
        for k, x in pairs(o or {}) do c[k] = x end
        if c.cop then W.cops[1], W.cars[1] = c, nil else W.cars[1] = c end
        local hit
        local q = drive(l, W, v, 12, function(W, t)
          if not hit and math.abs(c.x - W.me.x) < 4.6 then hit = t end
          if hit then W.me.speed = 0 W.touching[1] = t < hit + 0.3 and 7 or nil end
        end)
        r.hitcop = r.hitcop + (q.hitcop or 0)
        for _, x in ipairs(q.orders) do r.orders[#r.orders + 1] = x end
      end
      return r, l
    end
    local r, l = rammed({45}, {cop = true, patrol = true})
    check(r.hitcop == 1 and r.orders[1] and r.orders[1].heat >= 3 and not law.peaceful(l), 'in peace, and rams a police car at 45 km/h: they come after him')
    r, l = rammed({18}, {cop = true, patrol = true}) check(r.hitcop == 0 and #r.orders == 0 and law.peaceful(l), 'one shove at 18 km/h: they let it go')
    r, l = rammed({18, 18}, {cop = true, patrol = true}) check(r.hitcop == 1 and #r.orders >= 1, 'the second one: no more')
    r, l = rammed({45}, {kind = 'civil'}) check(r.hitcop == 0 and #r.orders == 0 and law.peaceful(l), 'somebody else rammed: that is still forgiven')
  end
  do -- after a chase: the cars that took part are patrols, and see what every patrol sees
    local l = law.new(dice(0.9)) W = world() W.cops[1] = cop(-30, 5, {speed = 94 * KMH, dx = 1}) law.reset(l) law.rest(l, 45)
    local r = drive(l, W, 94, 9) check(#r.orders == 0, 'the first seconds after a chase: nobody minds a bit of speed')
    r = drive(l, W, 94, 14) check(#r.orders >= 1 and r.orders[1].act == 'stop', 'then it is after the player again')
    l = law.new(dice(0.9)) W = world() W.cops[1] = cop(-30, 5, {dx = 1}) law.reset(l) law.rest(l, 45)
    r = drive(l, W, 200, 6) check(#r.orders >= 1 and r.orders[1].act == 'stop', 'racing round them right after it: at once')
  end
  do
    local l = law.new(dice(0.9))
    l = law.new(dice(0.9)) drive(l, W, 45, 0.2) check(law.risk(l, W) == nil, 'not too fast: no warning')
  end
  W = world() W.cops[1] = cop(-30, 5, {speed = 94 * KMH, dx = 1})
  r = drive(law.new(dice(0.9)), W, 94, 5) check(r.seen, '30 m behind us: seen')
  W = world() W.cops[1] = cop(200, 5, {out = true})
  r = drive(law.new(dice(0.9)), W, 94, 10) check(not r.seen, 'a wrecked police car sees nothing')
  W = world() W.cops[1] = cop(200, 5, {siren = true})
  r = drive(law.new(dice(0.9)), W, 94, 10) check(not r.seen, 'one on its way to somebody else has no time for speeding')
  W = world() W.cops[1] = cop(200, 5, {siren = true})
  r = drive(law.new(dice(0.9)), W, 170, 6) check(r.seen, 'but 170 in 50 is too much for it as well')
  l, W = law.new(dice(0.9)), world() W.cops[1] = cop(20, 5) law.paid(l, 90)
  r = drive(l, W, 75, 20, function(W) W.cops[1].x = W.me.x + 20 end) check(not r.seen, 'it has just written a ticket: small things go')
  W = world() W.cops[1] = cop(200, 5)
  l = law.new(dice(0.2))
  r = drive(l, W, 70, 12) check(#r.orders == 1 and r.orders[1].act == 'warn' and law.ticket(l) == 0, 'a small thing may bring lights only')
  r = drive(l, W, 50, 60, function(W) W.cops[1].x = W.me.x + 20 end) check(#r.orders == 0, 'who slows down is left alone')
  r = drive(l, W, 70, 20, function(W) W.cops[1].x = W.me.x + 20 end) check(r.orders[1] and r.orders[1].act == 'stop', 'the next one within 3 minutes is a stop')
  l, W = law.new(dice(0.2)), world() W.cops[1] = cop(20, 5)
  r = drive(l, W, 70, 25, function(W) W.cops[1].x = W.me.x + 20 end) check(#r.orders == 2 and r.orders[1].act == 'warn' and r.orders[2].act == 'stop' and r.orders[2].t - r.orders[1].t > 8, 'who goes on after the lights is stopped, ' .. math.floor(r.orders[2] and r.orders[2].t - r.orders[1].t or 0) .. ' s later')
  W = world() W.cops[1] = cop(60, 5)
  r = drive(law.new(dice(0.9)), W, 40, 3, function(W, t) W.road.red = t > 1 and t < 1.1 W.sees = function() return t > 1.4 end end) check(r.redlight == 1 and r.seen == 1 and #r.all == 2 and r.all[2].same, 'the patrol looks up right after the red light: seen, counted once')
end

print('Fines')
do
  local l, W = law.new(dice(0.9)), world()
  W.cops[1] = cop(20, 5)
  drive(l, W, 180, 200, function(W, t) W.cops[1].x = W.me.x + 20 W.road.against = true W.road.red = t % 10 < 1 W.me.slide = 0.6 end)
  local fine, laws, n = law.ticket(l)
  check(fine == law.FINE_MOST, 'everything at once for 200 s: $' .. fine .. ' for ' .. n .. ' offences, that is the most')
  check(law.ticket(l, 700) == 350, 'and never more than half of what he has')
  print('        ' .. table.concat(laws, ', '))
  l, W = law.new(dice(0.9)), world() W.cops[1] = cop(100, 5)
  drive(l, W, 94, 3.5, function(W, t) W.road.red = t > 2.5 end)
  fine, laws = law.ticket(l)
  check(fine == 250, 'a usual stop: $' .. fine .. ' (' .. table.concat(laws, ', ') .. ')')
  local junk = law.new(dice(0.9)) law.crime(junk, 'something new', 1, 2, 3)
  local r = drive(junk, world(), 0, 1) check(r.n == 1 and r.all[1].text == 'Broke the law' and r.all[1].x == 1, 'an unknown crime does not break anything')
end

print('During a chase')
do
  local l, W = law.new(dice(0.9)), world()
  W.chase.on = true
  W.cops[1] = cop(-20, 0, {patrol = false, siren = true, dx = 1})
  local r = drive(l, W, 94, 60, function(W) W.cops[1].x = W.me.x - 20 end)
  check(r.evading == 2, 'driving on for a minute: did not stop, x' .. tostring(r.evading))
  check(r.orders[1] and r.orders[1].act == 'raise' and r.orders[1].heat == 2 and r.orders[1].t >= 15, 'and heat 2, after ' .. (r.orders[1] and math.floor(r.orders[1].t) or '-') .. ' s')
  l, W = law.new(dice(0.9)), world() W.chase.on = true
  r = drive(l, W, 50, 30, function(W, t) W.chase.unseen = t end) check(#r.orders == 1 and r.orders[1].act == 'drop' and r.orders[1].t > 24 and r.orders[1].t < 26, 'heat 1 and never seen again: they let it go after 25 s, not before')
  do local m, V = law.new(dice(1)), world(50) V.chase.on, V.chase.heat = true, 1 local at drive(m, V, 50, 45, function(V, t) V.chase.unseen = math.max(0, t - 40) end) check(law.dropsAfter(m, 1, 5) == 10 and law.dropsAfter(m, 4) == nil, 'later on 10 s are enough, and a real chase goes on: the escape bar knows both') end
  l, W = law.new(dice(0.9)), world() W.chase.on, W.chase.heat = true, 5
  r = drive(l, W, 94, 40, function(W, t) W.chase.unseen = t end) check(#r.orders == 0 and r.speeding == 2, 'heat 5: no orders from here, but the laws are counted')
end

-- a crash: my car at `mine` km/h into one that drives `its` km/h (minus = towards me)
local function crash(l, W, mine, its, o, after)
  local car = {key = 'k1', id = 7, x = 60, y = 0, z = 0, dx = its < 0 and -1 or 1, dy = 0, speed = math.abs(its) * KMH, length = 4.5, width = 1.9, kind = 'civil', real = true}
  for k, v in pairs(o or {}) do car[k] = v end
  if car.cop then W.cops[1] = car else W.cars[#W.cars + 1] = car end
  local hit
  return drive(l, W, mine, after or 40, function(W, t)
    if not hit and math.abs(car.x - W.me.x) < 4.6 then hit = t end
    if hit then
      W.me.speed = (W.leaves and t > hit + 1) and 50 * KMH or 0
      car.speed = 0
      W.touching[1] = t < hit + 0.3 and 7 or nil
    end
  end), hit
end

print('Crashes and calls')
do
  local r = crash(law.new(dice(0.1)), world(), 5, 0) check(r.n == 0 and #r.calls == 0, 'a nudge at walking speed: nothing, no call')
  r = crash(law.new(dice(0.9)), world(), 20, 0) check(r.hitcar == 1 and #r.calls == 0, '20 km/h: an offence, and this driver lets it go')
  do -- settling it
    local l, W, price = law.new(dice(0.3)), world(), nil
    local car = {key = 'k1', id = 7, x = 60, y = 0, z = 0, dx = 1, dy = 0, speed = 0, length = 4.5, width = 1.9, kind = 'civil', real = true}
    W.cars[1] = car
    local function hitAndStop(pay, cop)
      local hit
      return drive(l, W, 50, pay and 40 or 100, function(W, t)
        if not hit and math.abs(car.x - W.me.x) < 4.6 then hit = t if cop then W.cops[1] = {id = 90, key = 90, x = W.me.x + 30, y = 5, z = 0, dx = -1, dy = 0, speed = 0, patrol = true} end end
        if hit then
          W.me.speed = 0 W.touching[1] = t < hit + 0.3 and 7 or nil
          if t > hit + 1 and not price then price = law.claim(l) and law.claim(l).price end
          if pay and t > hit + pay then law.settle(l) end
        end
      end)
    end
    r = hitAndStop(5) check(r.hitcar == 1 and #r.calls == 0 and #r.orders == 0 and price >= 200 and price <= 400 and not law.claim(l), 'settled after 5 s for $' .. tostring(price) .. ': nobody calls')
    l, W, price = law.new(dice(0.3)), world(), nil W.cars[1] = car
    r = hitAndStop(5, true) check(#r.calls == 0 and #r.orders == 0 and law.ticket(l) == 0, 'a patrol that saw it lets them settle it')
    l, W, price = law.new(dice(0.3)), world(), nil W.cars[1] = car
    r = hitAndStop(nil, true) check(#r.orders == 1, 'and comes when nobody settles anything')
    check(law.settle(law.new(dice(0.3))) == false, 'nothing to settle')
  end
  local W = world() W.leaves = true
  local l = law.new(dice(0.3))
  r = crash(l, W, 40, 0, nil, 60) check(#r.calls == 1 and r.calls[1].heat == 3 and r.hitrun == 1 and r.calls[1].why == 'Hit and run', 'driving off: hit and run, heat 3')
  do -- what the caller says: the place of the crash. By now he is somewhere else
    local call, at = r.calls[1], W.me.x
    check(call and math.abs(call.x - W.me.x) > 250 and call.y and call.car == W.me.id, string.format('the caller tells where it happened (x = %.0f), not where he is (x = %.0f)', call.x, at))
  end
  W = world() W.leaves = true l = law.new(dice(0.5)) r = crash(l, W, 20, 0, nil, 60) check(#r.calls == 0 and not r.hitrun and law.verdict(l) == 'lets go' and not law.verdict(l), 'a small one, he drives off: they let it go')
  do -- the clock: how long, and what coming back is good for
    local function clock(v, back)
      local l, W, car = law.new(dice(0.3)), world(), {key = 'k1', id = 7, x = 60, y = 0, z = 0, dx = 1, dy = 0, speed = 0, length = 4.5, width = 1.9, kind = 'civil', real = true}
      W.cars[1] = car
      local hit, most, over
      local r = drive(l, W, v, 60, function(W, t)
        if not hit and math.abs(car.x - W.me.x) < 4.6 then hit = t end
        if not hit then return end
        W.touching[1] = t < hit + 0.3 and 7 or nil
        local c = law.claim(l)
        if c then most = most or c.left elseif most and not over then over = t - hit end
        W.me.speed = t < hit + 6 and 60 * KMH or 0
        if back and t > hit + back then W.me.x, W.me.speed = car.x + 6, 0 if t > hit + back + 2 then law.settle(l) end end
      end)
      return r, most or 0, over or 0, law.verdict(l)
    end
    local r, most, over, word = clock(30) check(most > 20 and over > 20 and over < 28 and #r.calls == 1, string.format('30 km/h: he waits %.0f s, then he calls (%s)', over, tostring(word)))
    local r2, most2 = clock(90) check(most2 < 14 and most2 >= 11.5 and #r2.calls == 1, string.format('90 km/h: only %.0f s', most2))
    r = clock(50, 10) check(#r.calls == 0 and not r.hitrun, 'back after 10 s and settled: no call')
    check(law.chance(3) == 0.1 and law.chance(12) > 0.5 and law.chance(12) < 0.6 and law.chance(40) == 1, 'the harder, the surer')
  end
  W = world() W.leaves = true l = law.new(dice(0.3)) r = crash(l, W, 40, 0, nil, 45)
  local fine, laws = law.ticket(l) check(fine >= 500 and fine <= 700, 'the police know both now: $' .. fine .. ', ' .. table.concat(laws, ', '))
  local hit
  r, hit = crash(law.new(dice(0.5)), world(), 50, 0, nil, 80) check(#r.calls == 1 and r.calls[1].heat == 2 and r.calls[1].t - hit >= 6 and r.calls[1].t - hit <= 56, string.format('50 km/h: heat 2, the call takes %.1f s', r.calls[1].t - hit))
  r = crash(law.new(dice(0.5)), world(), 60, -40, nil, 80) check(#r.calls == 1 and r.calls[1].heat == 3, 'head-on with 100 km/h: heat 3')
  r = crash(law.new(dice(0.5)), world(), 0, -40) check(r.n == 0 and #r.calls == 0, 'somebody drives into me while I stand: not my fault')
  r = crash(law.new(dice(0.5)), world(), 100, -60) check(r.hitcar == 1 and #r.calls == 0, '160 km/h: that caller cannot call any more, and nobody else is there')
  W = world() W.cars[1] = {key = 'k2', x = 80, y = 10, z = 0, dx = 1, dy = 0, speed = 0, kind = 'civil'}
  r = crash(law.new(dice(0.5)), W, 100, -60, nil, 80) check(#r.calls == 1 and r.calls[1].key == 'k2' and r.calls[1].heat == 3, 'with somebody near who saw it: he calls')
  r = crash(law.new(dice(0.5)), world(), 50, 0, {kind = 'racer'}) check(r.hitcar == 1 and #r.calls == 0, 'racers do not call')
  r = crash(law.new(dice(0.1)), world(), 50, 0, nil, 90) check(#r.calls == 1 and r.calls[1].t > 11, 'out of reach first: later, but it gets through')
  l = law.new(dice(0.5)) law.jammer(l, true)
  r = crash(l, world(), 50, 0) check(#r.calls == 0, 'the jammer is on: no call')
  l, W = law.new(dice(0.5)), world() W.chase.on, W.chase.heat = true, 5
  r = crash(l, W, 50, 0) check(r.hitcar == 1 and #r.calls == 0, 'in a chase nobody has to call')
  -- several cars one after the other
  l, W = law.new(dice(0.5)), world()
  local most, car = 0, nil
  for i = 1, 6 do W.cars[i] = {key = i, id = 100 + i, x = 60 * i, y = 0, z = 0, dx = 1, dy = 0, speed = 0, kind = 'civil'} end
  r = drive(l, W, 50, 60, function(W, t)
    W.touching[1] = nil
    for i = 1, 6 do if math.abs(W.cars[i].x - W.me.x) < 4.6 then W.touching[1] = 100 + i end end
    if law.calling(l) then most = most + 1 end
  end)
  check(r.hitcar == 6 and #r.calls >= 1 and #r.calls <= 3, 'six cars in a row: ' .. r.hitcar .. ' offences, ' .. #r.calls .. ' calls, one after the other')
  r = crash(law.new(dice(0.5)), world(), 50, 0, {cop = true, patrol = true, id = 7}) check(r.hitcop == 1 and r.orders[1] and r.orders[1].heat >= 3, 'into a patrol: heat ' .. (r.orders[1] and r.orders[1].heat or '-') .. ' at once')
  W = world() W.chase.on, W.chase.heat = true, 6
  r = crash(law.new(dice(0.5)), W, 30, -90, {cop = true, siren = true}) check(not r.hitcop, 'a police car rams me: not my offence')
  l = law.new(dice(0.5)) W = world() W.cars[1] = {key = 'k9', id = 9, x = 20, y = 0, z = 0, dx = 1, dy = 0, speed = 0, kind = 'civil'}
  law.crime(l, 'theft', 5, 5, 0, {'k9'})
  r = drive(l, W, 0, 20) check(r.theft == 1 and #r.calls == 1 and r.calls[1].heat == 2, 'a car theft with a witness: he calls, heat ' .. (r.calls[1] and r.calls[1].heat or '-'))
end

print('False alarms')
do
  local function wild(W, t) W.me.slide = 0 end
  local l, W = law.new(dice(0.9)), world()
  local r = drive(l, W, 0, 60) check(r.n == 0, 'standing for a minute')
  r = drive(l, W, 50, 10, function(W, t) if math.abs(t - 5) < 0.011 then W.me.x = W.me.x + 900 W.road.red = true end end) check(r.n == 0, 'a teleport onto a red light')
  W = world()
  local n = 0
  for _ = 1, 500 do W.me.speed = 60 n = n + #law.update(l, W, 0) end
  check(n == 0, 'paused: nothing counts')
  for _, dt in ipairs({1 / 144, 1 / 30, 0.1}) do
    local r1 = drive(law.new(dice(0.9)), world(), 94, 100, nil, dt)
    local r2 = crash(law.new(dice(0.5)), world(), 50, 0, nil, 80)
    check(r1.speeding == 4 and #r2.calls == 1, string.format('the same with %d frames per second', 1 / dt + 0.5))
  end
  W = {me = {id = 1, x = 0, y = 0, z = 0, speed = 40}}
  check(pcall(function() for _ = 1, 100 do law.update(l, W, 0.02) end end), 'a W with nothing but the car')
  check(#law.update(l, {}, 0.02) == 0, 'no car at all')
  -- an hour of proper driving past patrols
  l, W = law.new(math.random), world()
  W.cops[1] = cop(100, 5)
  r = drive(l, W, 52, 1800, function(W, t) W.cops[1].x = W.me.x + 80 * math.sin(t / 9) W.road.against = t % 40 < 2.5 W.me.slide = 0.1 * math.sin(t) W.me.air = t % 7 < 0.2 end)
  check(r.n == 0 and #r.orders == 0, 'half an hour of proper driving beside a patrol: no word')
end

print('Garbage')
do
  local l, W = law.new(math.random), world(100)
  for i = 1, 60 do W.cars[i] = {key = i, id = i < 12 and 200 + i or nil, x = i * 5, y = 6, z = 0, dx = 1, dy = 0, speed = 20, kind = 'civil'} end
  for i = 1, 8 do W.cops[i] = cop(i * 20, 9, {id = 300 + i}) end
  drive(l, W, 70, 5)
  local kb = 1e9
  for _ = 1, 4 do -- the compiler of Lua makes some of its own now and then: the best of four
    collectgarbage() collectgarbage('stop')
    local before = collectgarbage('count')
    W.me.speed = 70 * KMH
    for _ = 1, 10000 do W.me.x = W.me.x + 0.3 law.update(l, W, 0.016) law.order(l) law.call(l) end
    kb = math.min(kb, collectgarbage('count') - before)
    collectgarbage('restart')
  end
  check(kb < 100, string.format('10,000 frames with 60 cars make %.1f KB of garbage', kb))
end

print('Reported during a chase')
do
  local reports
  local function chased(rnd, setup, time, kmh, jam)
    local l, W = law.new(dice(rnd)), world(80) W.chase.on, W.chase.heat, W.chase.unseen = true, 4, 20
    setup(W, l) reports = {} if jam then law.jammer(l, true) end
    drive(l, W, kmh or 60, time or 10, function(W, t) local r = law.report(l) if r then reports[#reports + 1] = {t = t, x = r.x, hard = r.hard, by = r.by, text = r.text, me = W.me.x} end end)
    return reports[1]
  end
  local function other(x, o) local c = {id = 7, key = 7, kind = 'civil', x = x, y = 0, z = 0, dx = 1, dy = 0, speed = 5, length = 4.5, width = 1.8, damage = 0} for k, v in pairs(o or {}) do c[k] = v end return c end
  local r = chased(0.5, function(W) W.cars[1] = other(8) W.touching[1] = 7 end)
  check(r and r.by == 'driver' and r.t > 2.5 and r.t < 4.5, 'he hits a driver: reported ' .. (r and string.format('after %.1f s, %.0f %% bad', r.t, r.hard * 100) or 'never'))
  check(r and math.abs(r.x) < 5 and r.me > 40, 'the place is where it happened, not where he is now') check(#reports == 1, 'once')
  r = chased(0.5, function(W, l) law.crime(l, 'robbery') end) check(r and r.hard == 1, 'a robbery: as bad as it gets')
  r = chased(0.5, function(W, l) law.crime(l, 'property') end) check(not r, 'nobody saw it, nobody hurt: nothing')
  r = chased(0.4, function(W, l) W.road.limit = 14 end, 12, 200) check(not r, 'very fast, nobody there: nothing')
  r = chased(0.4, function(W, l) W.cars[1] = other(30, {speed = 200 * KMH, y = 6}) end, 12, 200) check(r and r.by == 'witness' and r.text:find('^Speeding'), 'very fast past a driver: ' .. tostring(r and r.text))
  r = chased(0.4, function(W, l) W.cops[1] = cop(60, 5) W.road.red = true end, 6) check(r and r.by == 'patrol' and r.t < 0.2, 'a red light in front of a patrol: at once')
  r = chased(0.5, function(W) W.cars[1] = other(8) W.touching[1] = 7 end, 10, 60, true) check(not r, 'with the jammer nobody gets through')
  local l, W = law.new(dice(0.5)), world(80) W.cars[1] = other(8) W.touching[1] = 7 local any drive(l, W, 60, 10, function() any = any or law.report(l) end) check(not any, 'no chase: the ordinary call instead')
end

print('The speed gun and the radar detector')
do
  local l, W = law.new(dice(0.1)), world(80) W.cops[1] = cop(400, 5, {trap = true})
  local r = drive(l, W, 150, 9) check(#r.orders == 0, 'so long the speed gun decides, the ordinary look does not count')
  law.lasered(l, 90, 156 * KMH, 80 * KMH) r = drive(l, W, 150, 1)
  check(#r.orders == 1 and r.orders[1].act == 'stop' and r.orders[1].cop == 90 and r.orders[1].why == 'Speeding: 156 in an 80 zone', 'measured: ' .. tostring(r.orders[1] and r.orders[1].why) .. ', heat ' .. tostring(r.orders[1] and r.orders[1].heat))
  check(r.n == 0 and (law.ticket(l, 5000)) >= 60, 'one offence, not two, and it is on the ticket')
  l, W = law.new(dice(0.9)), world(80) W.cops[1], W.cops[2] = cop(400, 0), cop(250, 0, {id = 91}) drive(l, W, 130, 1)
  local c, d, what = law.hunter(l, W, 300) check(c and c.id == 91 and d < 220 and what == 'Speeding', 'the detector hears the nearest: ' .. tostring(what))
  drive(l, W, 70, 1) check(law.hunter(l, W, 300) == nil, 'silent when he drives properly')
  W.cops[1].z, W.cops[2].z = 20, 20 drive(l, W, 130, 1) check(law.hunter(l, W, 300) == nil, 'a police car on the bridge above is none')
  W.cops[1].z, W.cops[2].z = 0, 0 W.known = 3 drive(l, W, 70, 0.1) check(law.hunter(l, W, 300) ~= nil, 'a car the police look for: also at 70') 
end

do
  local l, W = law.new(dice(0.9)), world(80) W.cops[1] = cop(250, 0, {trap = true}) drive(l, W, 130, 1) local before = law.hunter(l, W, 300) W.cops[1].secret = true check(before and law.hunter(l, W, 300) == nil, 'the detector does not know of an unmarked car that hides')
end
do -- revving at a patrol
  local l, W = law.new(dice(0.5)), world() law.provoked(l, 90) local r = drive(l, W, 0, 0.5)
  check(#r.orders == 1 and r.orders[1].act == 'stop' and r.orders[1].heat == 1 and r.orders[1].cop == 90 and law.ticket(l, 5000) == 80, 'revving at the police: heat 1, $80')
end

print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('failed') end
