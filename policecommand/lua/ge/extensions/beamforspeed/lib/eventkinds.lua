-- The small events, one table of rules each. What the fields mean stands at the top of eventcore.lua. No game calls here.

local looks = require('/lua/ge/extensions/beamforspeed/lib/eventlooks')
local core = require('/lua/ge/extensions/beamforspeed/lib/eventcore')

local M = {}

local sqrt, max, min, floor, abs = math.sqrt, math.max, math.min, math.floor, math.abs
local far = core.far

-- dollars
M.PAY = {help = {50, 90}, lane = 120, taxi = {100, 150}, crash = {140, 180}, tow = 20, stop = 30, manhunt = 350, drunk = 250, stolen = 300}
M.BESIDE, M.STILL = 9, 0.9         -- m and m/s: what counts as standing next to somebody
M.HELP = 5                         -- s it takes to help
M.ABOARD = 2.5                     -- s until a passenger is in
M.PACE, M.SPARE, M.DETOUR = 17, 25, 1.35 -- m/s the clock of a ride allows for, s on top, and how much longer a road is than the straight line
M.ROUGH = 9000                     -- damage of the player's car that a passenger does not put up with
M.WRECKED = 4000                  -- more damage than this since the first push is a crash, not a dent
M.SMASH = 9                        -- m/s: harder than this is no push, it is a crash

local CARS = {'covet_base', 'covet_high', 'pessima_standard', 'midsize_dx', 'midsize_lx', 'legran_sedan_pre_regulier', 'lansdale_pre_base', 'etk800_base_sedan', 'bastion_base',
  'sunburst2_sedan_base', 'vivace_base', 'wendover_pre_base', 'roamer_base', 'pickup_d15', 'van_passenger', 'fullsize_stock'}
M.CARS = CARS
local function anyCar(c) return CARS[floor(c:rnd() * #CARS) + 1] or CARS[1] end
local WHEELS = {'FL', 'FR', 'RL', 'RR'}
local CIVIL, PATROL = {civil = true}, {patrol = true}
local ANY = {civil = true, racer = true}

local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')
local function money(n) return wallet.text(floor(n)) end -- dollars, or points in freeplay
M.money = money
local function clock(s) s = max(0, floor(s + 0.5)) return string.format('%d:%02d', floor(s / 60), s % 60) end
local function behind(e, m) return e.x - e.dx * m, e.y - e.dy * m end
local function beside(c, a) return a.dist < M.BESIDE and c.me.speed < M.STILL and abs((c.me.z or 0) - (a.z or 0)) < 4 end

---------------------------------------------------------------------------------------------------
-- A patrol has stopped somebody
---------------------------------------------------------------------------------------------------

M.REVS = 2.2                       -- s the player revs at a standstill beside a patrol until that is enough for him
M.stop = {id = 'stop', title = 'Traffic stop', weight = 3, every = 240, life = 300, place = {where = 'shoulder', straight = true}, near = 90,
  start = function(c, e)
    local car = c:cast(e, 'car', {model = anyCar(c), x = e.x, y = e.y, z = e.z, dx = e.dx, dy = e.dy, look = {}})
    if not car then return false end
    local x, y = behind(e, 9)
    local cop = c:cast(e, 'cop', {model = 'patrol', kind = 'patrol', x = x, y = y, z = e.z, dx = e.dx, dy = e.dy, look = {beacon = true}})
    if not cop then return false end
    car.off, cop.off = true, true -- both drive on afterwards
    c:tell(cop, looks.beacon(1))
    e.lasts = c:between(60, 130)
  end,
  phases = {
    wait = function(c, e, dt)
      local d = min(e.car.dist, e.cop.dist)
      if e.car.hit and e.car.hit > 4 or e.cop.hit and e.cop.hit > 2 or (d < 60 and c:free() and (c:reckless() or (c.me.revs and c.me.revs.time or 0) > M.REVS)) then
        c:tell(e.cop, looks.beacon(2))
        c.o.crime('reckless', c.me.x, c.me.y, c.me.z, {e.cop.key or e.cop.id}, 2)
        c:earn(e, M.PAY.stop, 'He got away because of you')
        return c:finish(e, 'done', 'The patrol lets him go and wants you now', 'bad')
      end
      if d < 90 and d > 12 and c:free() then c:offer(e, 'The police have stopped somebody. You can lure them away, race past or rev: ' .. money(M.PAY.stop)) end
      if e.met then e.seenFor = (e.seenFor or 0) + dt end
      if (e.seenFor or 0) > e.lasts then c:tell(e.cop, looks.beacon(0)) c:finish(e, 'gone') end
    end}}

---------------------------------------------------------------------------------------------------
-- Broken down in the lane: push it out of the way
---------------------------------------------------------------------------------------------------

M.lane = {id = 'lane', title = 'Breakdown', info = {push = 'This car has broken down and blocks the road. Push it onto the shoulder without wrecking it.'}, weight = 3, every = 200, life = 420, chase = true, place = {where = 'lane', straight = true}, near = 90,
  start = function(c, e)
    return c:cast(e, 'car', {model = anyCar(c), x = e.x, y = e.y, z = e.z, dx = e.dx, dy = e.dy, look = {hazards = true, hood = c:rnd() < 0.6}}) ~= nil
  end,
  phases = {
    wait = function(c, e)
      local a = e.car
      if a.hit and a.hit > M.SMASH then return c:finish(e, 'failed', 'You wrecked it') end
      if a.dist < 60 then c:offer(e, 'A broken car blocks the road. You can push it onto the shoulder: ' .. money(M.PAY.lane)) end
      if a.touch and c:free() and c:hold(a) then
        if not c:engage(e) then return end
        e.px, e.py, e.pz = a.x, a.y, a.z
        a.handled = true
        -- somebody sits in it and steers: to the right until it is off the road, never into the other lane
        e.need = max(2.6, (e.width or 7) * 0.25 + 0.9)
        e.harm = c.o.damage and c.o.damage(a.id) or nil
        c:tell(a, looks.helm(a.x, a.y, e.dx, e.dy, e.need + 0.8) .. ' ' .. looks.hazards(true))
        return 'push'
      end
    end,
    push = function(c, e)
      local a = e.car
      if a.hit and a.hit > M.SMASH then return c:finish(e, 'failed', 'You wrecked it') end
      local x, y = a.x - e.px, a.y - e.py
      local right, along = x * e.dy - y * e.dx, x * e.dx + y * e.dy
      -- it only counts on the right side of the road, off the lane, and in one piece. What a push does to its bumper does not matter
      local need = e.need
      local harm = a.id and c.o.damage and c.o.damage(a.id)
      if harm and not e.harm then e.harm = harm end
      local crashed = harm and e.harm and harm - e.harm > M.WRECKED
      if crashed or right < -4 and a.speed < 0.8 then
        c:tell(a, looks.halt() .. ' ' .. looks.hazards(true))
        return c:finish(e, 'failed', crashed and 'It crashed. No money for that' or 'Now it blocks the other lane. No money for that')
      end
      if right >= need then
        c:show(e, 'Off the road. The driver brakes', 1)
        if a.speed < 0.8 then
          c:tell(a, looks.stand() .. ' ' .. looks.hazards(true))
          c:earn(e, M.PAY.lane, 'Cleared the road')
          return c:finish(e, 'done', 'The road is clear. Thank you!')
        end
      else c:show(e, right < -1.2 and 'Too far left. Push gently, the driver steers right' or a.speed > 7 and 'Slower, the driver has to steer' or 'Push gently from behind, the driver steers', max(0, right) / need) end
      if a.dist > 60 or abs(along) > 150 or e.phaseTime > 90 then
        c:tell(a, looks.stand() .. ' ' .. looks.hazards(true))
        c:finish(e, 'failed', a.dist > 60 and 'You left the car in the way' or 'That took too long. A tow truck does it now')
      end
    end},
}

---------------------------------------------------------------------------------------------------
-- A flat tyre or an open hood on the shoulder: help
---------------------------------------------------------------------------------------------------

M.shoulder = {id = 'shoulder', title = 'Broken down', info = {help = 'You are helping a driver to get going again. Stay beside the car until it is done.'}, weight = 4, every = 150, life = 420, place = {where = 'shoulder', straight = true}, near = 90,
  start = function(c, e)
    e.flat = c:rnd() < 0.5
    e.pay = c:between(M.PAY.help[1], M.PAY.help[2])
    e.pay = floor(e.pay / 10 + 0.5) * 10
    return c:cast(e, 'car', {model = anyCar(c), x = e.x, y = e.y, z = e.z, dx = e.dx, dy = e.dy,
      look = {hazards = true, hood = not e.flat, flat = e.flat and WHEELS[floor(c:rnd() * 4) + 1] or nil}}) ~= nil
  end,
  phases = {
    wait = function(c, e)
      local a = e.car
      if a.hit and a.hit > 3 then return c:finish(e, 'failed', 'He does not want your help any more') end
      if a.dist < 70 then c:offer(e, string.format('%s. You can stop beside the car and help: %s', e.flat and 'A driver has a flat tyre' or 'A driver has engine trouble', money(e.pay))) end
      if beside(c, a) and c:engage(e) then return 'help' end
    end,
    help = function(c, e)
      if not beside(c, e.car) then c:disengage(e) return 'wait' end
      c:show(e, e.flat and 'Changing the wheel' or 'Fixing the engine', min(1, e.phaseTime / M.HELP), M.HELP - e.phaseTime)
      if e.phaseTime >= M.HELP then
        c:earn(e, e.pay, 'Helped a driver')
        if not e.flat then c:tell(e.car, looks.hazards(false)) end
        c:finish(e, 'done', 'Thank you! That was kind')
      end
    end},
}

---------------------------------------------------------------------------------------------------
-- Rides: somebody has to be somewhere in time
---------------------------------------------------------------------------------------------------

local function ride(id, title, weight, every, words, cast)
  local pay = M.PAY[id]
  return {id = id, title = title, info = {board = words.info, drive = words.info}, weight = weight, every = every, life = 420, place = {where = 'shoulder', straight = true}, near = 90,
    lostText = 'You lost your passenger', carText = 'Your passenger is still in the other car', bustedText = 'Busted. Your passenger takes a bus',
    chaseText = words.chase,
    start = function(c, e)
      local x, y, z = c.t.spot({near = core.point(e.x, e.y), min = 1300, max = 3200, where = 'shoulder'})
      if not x then return false end
      e.goal = {x = x, y = y, z = z}
      e.metres = far(e.x, e.y, x, y) * M.DETOUR
      e.pay = floor((pay[1] + pay[2] * e.metres / 1000) / 10 + 0.5) * 10
      e.clock = floor(e.metres / M.PACE + M.SPARE)
      return cast(c, e)
    end,
    phases = {
      wait = function(c, e)
        local a = e.car
        if a.hit and a.hit > 3 then return c:finish(e, 'failed', words.hit) end
        if a.dist < 80 then c:offer(e, string.format('%s %.1f km in %s, %s', words.ask, e.metres / 1000, clock(e.clock), money(e.pay))) end
        if beside(c, a) and c:engage(e) then return 'board' end
      end,
      board = function(c, e)
        if not beside(c, e.car) then c:disengage(e) return 'wait' end
        c:show(e, words.board, min(1, e.phaseTime / M.ABOARD), M.ABOARD - e.phaseTime)
        if e.phaseTime >= M.ABOARD then
          e.left, e.damage = e.clock, c.me.damage or 0
          c:guide(e, e.goal.x, e.goal.y, e.goal.z, words.goal)
          c:say(words.go, 'good')
          e.car.need = false -- the car they came from does not matter any more
          return 'drive'
        end
      end,
      drive = function(c, e, dt)
        local me = c.me
        e.left = e.left - dt
        local d = far(me.x, me.y, e.goal.x, e.goal.y)
        local hurt = max(0, (me.damage or 0) - e.damage)
        if (me.damage or 0) < e.damage then e.damage = me.damage or 0 end -- repaired on the way
        if hurt > M.ROUGH then return c:finish(e, 'failed', words.rough) end
        if e.left <= 0 then return c:finish(e, 'failed', words.late) end
        local there = d < 12 and abs((me.z or 0) - (e.goal.z or 0)) < 6
        c:show(e, there and 'Stop here' or string.format('%s: %.1f km', words.goal, d / 1000), max(0, 1 - e.left / e.clock), e.left, e.left < 15 and 'bad' or nil, e.goal.x, e.goal.y)
        if there and me.speed < 1.5 then
          -- in time is the full pay. A rough ride takes off up to 40 %, a quick one adds up to 25 %
          local got = e.pay * (1 - 0.4 * hurt / M.ROUGH) * (1 + min(0.25, 0.5 * e.left / e.clock))
          c:earn(e, got, title)
          c:finish(e, 'done', words.thanks)
        end
      end},
  }
end

M.taxi = ride('taxi', 'Stranded taxi', 2.5, 420,
  {ask = 'A taxi has broken down. You can stop and drive its passenger:', board = 'The passenger is getting in', goal = 'Destination', info = 'You are driving the passenger of a broken taxi. Be there in time, and do not crash.',
    go = 'The passenger is in. Follow the route, you have to be there in time', thanks = 'Just in time. Thank you!', late = 'Too late. He gets out and walks',
    rough = 'He has had enough and jumps out', hit = 'He would rather walk than drive with you', chase = 'Police! Your passenger jumps out'},
  function(c, e)
    return c:cast(e, 'car', {model = c:rnd() < 0.5 and 'fullsize_taxi' or 'bastion_taxi', x = e.x, y = e.y, z = e.z, dx = e.dx, dy = e.dy, look = {hazards = true, hood = true}}) ~= nil
  end)

M.crash = ride('crash', 'Accident', 2, 480,
  {ask = 'Somebody is hurt after an accident. You can stop and drive them to the hospital:', board = 'Helping the injured driver in', goal = 'Hospital', info = 'You are driving somebody who was hurt in an accident to the hospital. Be quick, but do not crash.',
    go = 'The injured driver is in. Follow the route to the hospital, quick but careful', thanks = 'They will be fine. Well driven!', late = 'Too late. An ambulance has taken over',
    rough = 'That was too rough. They wait for an ambulance', hit = 'They do not want your help any more', chase = 'The police are after you. An officer takes the injured driver along'},
  function(c, e)
    -- two cars that have met: one on the shoulder, the other one across behind it
    if not c:cast(e, 'car', {model = anyCar(c), x = e.x, y = e.y, z = e.z, dx = e.dx, dy = e.dy, look = {hazards = true, hood = true, flat = 'FL'}}) then return false end
    local x, y = behind(e, 6.5)
    local dx, dy = e.dx * 0.77 + e.dy * 0.64, e.dy * 0.77 - e.dx * 0.64 -- 40 degrees to the right, away from the lane
    if not c:cast(e, 'other', {model = anyCar(c), x = x, y = y, z = e.z, dx = dx, dy = dy, look = {hazards = true, hood = true, flat = 'FR'}}) then return false end
    e.other.need = false
    if c:rnd() < 0.5 then -- a patrol is there already, if one is free
      local cx, cy = behind(e, 22)
      local cop = c:cast(e, 'cop', {model = 'patrol', kind = 'patrol', x = cx, y = cy, z = e.z, dx = e.dx, dy = e.dy, look = {beacon = true}})
      if cop then cop.need, cop.off = false, true c:tell(cop, looks.beacon(1)) end
    end
  end)

---------------------------------------------------------------------------------------------------
-- A tow truck at work: slow down
---------------------------------------------------------------------------------------------------

M.tow = {id = 'tow', title = 'Tow truck at work', weight = 1.5, every = 400, life = 420, place = {where = 'shoulder', straight = true}, near = 90,
  can = function(c) return c.stock.tow ~= nil and not c:uses('tow') end,
  start = function(c, e)
    if not c:cast(e, 'car', {model = anyCar(c), x = e.x, y = e.y, z = e.z, dx = e.dx, dy = e.dy, look = {hazards = true, flat = 'FR'}}) then return false end
    local truck = c:cast(e, 'truck', {id = c.stock.tow, stock = 'tow', x = e.x + e.dx * 11, y = e.y + e.dy * 11, z = e.z, dx = e.dx, dy = e.dy, look = {beacon = true, hazards = true}})
    if not truck then return false end
    c:tell(truck, looks.beacon(1) .. ' ' .. looks.hazards(true))
  end,
  phases = {
    wait = function(c, e)
      local d = min(e.car.dist, e.truck.dist)
      if e.car.hit or e.truck.hit then return c:finish(e, 'failed', 'Watch where you are going!') end
      if d < 60 then
        e.fastest = max(e.fastest or 0, c.me.speed)
        e.closest = min(e.closest or 99, d)
        if c.me.speed > 14 then c:offer(e, 'People are working on the road. You get paid for passing slowly: ' .. money(M.PAY.tow)) end
      elseif e.closest and d > 75 then
        if e.closest < 25 and e.fastest < 14 and c:free() then
          c:earn(e, M.PAY.tow, 'Slowed down')
          return c:finish(e, 'done', 'Thanks for slowing down')
        end
        e.closest, e.fastest = nil, nil
      end
    end},
}

---------------------------------------------------------------------------------------------------
-- Stopping somebody. For the police, for once
---------------------------------------------------------------------------------------------------

-- The runner is caught when he stands still near the player, or after hard hits. Returns true once, and how far it is, 0..1
local function caught(c, e, a, dt, need)
  if a.near and a.dist < 25 and a.speed < 1.5 then e.stuck = (e.stuck or 0) + dt else e.stuck = max(0, (e.stuck or 0) - dt * 2) end
  if a.hit and a.hit > 4 then e.slams = (e.slams or 0) + 1 end
  local part = max(e.stuck / 2.5, (e.slams or 0) / need)
  return part >= 1, min(1, part)
end

-- what to do now, for the two who have to be stopped
function M.stopHim(e, a, words)
  if (e.away or 0) > 1 or a.dist > 90 then return 'He is getting away: ' .. floor(a.dist / 10 + 0.5) * 10 .. ' m' end
  if (e.stuck or 0) > 0.4 then return 'Hold him there' end
  if (e.slams or 0) > 0 then return e.slams == 1 and 'Good hit. Two more, or block him' or 'Good hit. One more' end
  return words
end

M.manhunt = {id = 'manhunt', title = 'Manhunt', info = {hunt = 'The police are chasing this driver. Stop the car for them: ram it three times, or box it in.'}, weight = 2.5, every = 420, moves = true, life = 150, near = 180, lentOnly = true, forget = 1300,
  chaseText = 'Now they want you as well',
  start = function(c, e)
    local cop = c:driver(PATROL, 250, 760)
    if not cop then return false end
    local runner = c:driver(ANY, 350, 760, true, function(car) return far(car.x, car.y, cop.x, cop.y) < 450 end)
    if not runner then return false end
    -- he drives to the other side of the player, so that the chase comes past
    local me = c.me
    local d = max(1, far(runner.x, runner.y, me.x, me.y))
    local x, y, z = c.t.spot({near = core.point(me.x + (me.x - runner.x) / d * 900, me.y + (me.y - runner.y) / d * 900), min = 0, max = 600, where = 'road'})
    if not x then return false end
    local a, b = c:borrow(e, 'runner', runner), c:borrow(e, 'cop', cop)
    if not a or not b then return false end
    e.lentOnly, b.need = true, false
    c:goTo(a, x, y, z, {speed = 1.7, reckless = true, urgent = true})
    c:goTo(b, x, y, z, {speed = 1.8, reckless = true, urgent = true, siren = true})
    c:tell(b, looks.beacon(2))
  end,
  finish = function(c, e) if e.cop then c:tell(e.cop, looks.beacon(0)) end end,
  phases = {
    wait = function(c, e, dt)
      local a = e.runner
      if a.near and a.dist < 220 then
        c:offer(e, 'The police are chasing somebody near you. You can stop the car for them: ' .. money(M.PAY.manhunt))
        if (a.touch or c:follows(e, a, dt, 70) > 1 or a.dist < 25 and a.speed < 3) and c:engage(e) then return 'hunt' end
      end
      if e.time > 100 then c:finish(e, 'gone') end
    end,
    hunt = function(c, e, dt)
      local a = e.runner
      local yes, part = caught(c, e, a, dt, 3)
      if yes then
        c:halt(a)
        c:earn(e, M.PAY.manhunt, 'Stopped a runaway')
        return c:finish(e, 'done', 'Got him! The police say thank you')
      end
      c:show(e, M.stopHim(e, a, 'Stop the car the police are after'), part, nil, e.away and e.away > 2 and 'bad' or nil, a.x, a.y)
      if a.near and a.dist < 220 then e.away = 0 else e.away = (e.away or 0) + dt end
      if e.away > 10 or e.phaseTime > 120 then c:finish(e, 'failed', 'He got away') end
    end},
}

-- sees: s with somebody at his side until he understands. hit: what a push of 1 m/s takes from him, most: at most per push. pin: s boxed in, tired: s
-- with somebody near, until he has had enough. wreck: damage after which the car is finished
M.DRUNK = {sees = 3, hit = 0.03, most = 0.3, pin = 7, tired = 100, wreck = 30000, engine = {110, 1.5, 0.1, 0},
  off = 'if beamforspeed_getaway then beamforspeed_getaway.stop() end'}
local around = {}
local function robbery() return require('/lua/ge/extensions/beamforspeed/lib/eventrobbery') end -- here and not at the top: that file needs this one
-- somebody with a head of his own (eventgetaway.lua): his orders, 20 times a second. sways: m/s he wanders to and fro
local function drives(c, e, W, dt, sways)
  local a = e.car
  if not a or not a.head or not a.held or a.halted then return end
  e.orderIn = (e.orderIn or 0) - dt
  if e.orderIn > 0 then return end
  local step = 0.05 - max(-0.05, e.orderIn)
  e.orderIn, e.sway = 0.05, (e.sway or 0) + step
  local n = 0
  for _, name in ipairs({'cars', 'cops'}) do
    for _, o in ipairs(W[name] or {}) do if o.x and o.id ~= a.id and (name == 'cars' or not o.key) then n = n + 1 around[n] = o end end
  end
  for i = #around, n + 1, -1 do around[i] = nil end
  if sways then a.head.shift = a.head.shift + sways * math.cos(e.sway * 1.4) * step end -- he does not hold his lane
  robbery().steer(c, e, a, W, step, max(0.35, e.will or 1))
end
local function letGo(c, e) -- we have driven him: he goes back to the traffic, or stays where he is when the car is done for
  local a = e.car
  if not a.head then return false end
  a.head = nil
  c.o.send(a.id, M.DRUNK.off)
  if (c.o.damage and c.o.damage(a.id) or 0) > core.HARM then c:halt(a) else c:driveOn(e, a) end
  return true
end

M.drunk = {id = 'drunk', title = 'Drunk driver', info = {hunt = 'This driver is drunk and a danger to everybody. Block the car in or ram it until the driver gives up.'}, weight = 2, every = 420, moves = true, life = 200, near = 130, lentOnly = true, forget = 1300,
  start = function(c, e)
    local car = c:driver(CIVIL, 300, 760, true)
    local a = car and c:borrow(e, 'car', car)
    if not a then return false end
    e.lentOnly = true
    e.gx, e.gy, e.gz = c:target(1200, 3000)
    if not e.gx then return false end
    e.swing = 0
  end,
  finish = function(c, e)
    local a = e.car
    if not a or a.halted then return end
    if not letGo(c, e) and a.key then c:tell(a, looks.hazards(false)) end
  end,
  quick = function(c, e, W, dt) drives(c, e, W, dt, 3.6) end,
  phases = {
    wait = function(c, e, dt)
      local a = e.car
      M.drunk.steer(c, e, dt)
      if a.near and a.dist < 130 then
        c:offer(e, 'A drunk driver is near you. You can stop the car: ' .. money(M.PAY.drunk))
        if (a.touch or c:follows(e, a, dt, 45) > 2) and c:engage(e) then e.rammed = a.touch return 'hunt' end
      end
      if e.time > 180 then c:finish(e, 'gone') end
    end,
    hunt = function(c, e, dt)
      local a = e.car
      local D = M.DRUNK
      if not a.head then
        M.drunk.steer(c, e, dt)
        -- he sees that somebody wants him to stop, and he does not want to
        local same = c.me.dx * a.dx + c.me.dy * a.dy > 0.5 -- not somebody who only comes past
        e.close = a.near and a.dist < 30 and same and (e.close or 0) + dt or 0
        if not e.angry and (a.hit and a.hit > 1.5 or e.rammed or e.close > D.sees or a.near and a.dist < 20 and a.speed < 2) then
          e.angry, e.will = true, 1
          M.drunk.ways(c)
          c:say('He will not stop. Block him in or ram him', 'bad', true)
          if not robbery().takeWheel(c, e, a, 'drunk', D.engine) then c:goTo(a, e.gx, e.gy, e.gz, {speed = 1.7, reckless = true, urgent = true, drunk = true}) end -- no body for him: at least he hurries
        end
      end
      if e.angry then
        local loss = 0
        if a.hit and a.hit > 2 then loss = min(D.most, a.hit * D.hit) end
        local held_ = a.near and a.dist < 14 and a.speed < 2
        if held_ then loss = loss + dt / D.pin elseif a.near and a.dist < 40 then loss = loss + dt / D.tired end
        e.will = e.will - loss
        local done = a.id and c.o.damage and c.o.damage(a.id) > D.wreck
        if e.will <= 0 and a.near and a.speed < 4 or done or e.will < -0.6 then
          if a.head then c.o.send(a.id, D.off) a.head = nil end
          c:halt(a)
          c:earn(e, M.PAY.drunk, 'Stopped a drunk driver')
          return c:finish(e, 'done', done and 'His car is done for. He is off the road' or 'He gives up. He is off the road')
        end
        c:show(e, (a.dist > 90 or (e.away or 0) > 1) and M.stopHim(e, a) or e.will <= 0 and 'He has had enough. Bring him to a stop' or held_ and 'Keep him there' or 'Block him in or ram him until he gives up',
          max(0, min(1, 1 - e.will)), nil, e.away and e.away > 2 and 'bad' or nil, a.x, a.y)
      else c:show(e, 'Get in front of him and make him stop', nil, nil, nil, a.x, a.y) end
      if a.near and a.dist < 180 then e.away = 0 else e.away = (e.away or 0) + dt end
      if e.away > 10 then c:finish(e, 'failed', 'You lost him') elseif e.phaseTime > 180 then c:finish(e, 'failed', 'The police have taken over') end
    end},
}
function M.drunk.ways() -- how he drives when he wants to get away: strong moves, slow head
  local K = require('/lua/ge/extensions/beamforspeed/lib/eventgetaway').KINDS
  K.drunk = K.drunk or {corner = 0.6, wild = 0.1, top = 31, town = 1.7, plus = 7, side = 2.4, swerve = 4, brakes = true}
end
-- now too fast, now too slow
function M.drunk.steer(c, e, dt)
  e.swing = e.swing - dt
  if e.swing > 0 then return end
  e.swing = c:between(3, 7)
  c:goTo(e.car, e.gx, e.gy, e.gz, {speed = c:between(0.5, 1.5), reckless = true, drunk = true})
end

---------------------------------------------------------------------------------------------------
-- A stolen car: follow it until the police are there, not too close
---------------------------------------------------------------------------------------------------

-- close, most: m, between the two the time counts. most2: once he knows and runs. stands: s until he finds a way out of a jam himself
-- follow: s behind him until it is clear that the player follows. sees: s right behind him until he notices, within `close`
M.STOLEN = {close = 14, follow = 2.5, sees = 5, most = 75, most2 = 130, need = 25, lost = 190, stands = 4, engine = {200, 1.6, 0.1, 0}}

M.stolen = {id = 'stolen', title = 'Stolen car', info = {follow = 'This car was stolen. Keep it in sight until the police know where it is, but do not sit right behind it.'}, weight = 2.5, every = 480, moves = true, life = 200, near = 150, lentOnly = true, forget = 1300,
  start = function(c, e)
    local car = c:driver({racer = true}, 300, 760, true) or c:driver(CIVIL, 300, 760, true)
    local a = car and c:borrow(e, 'car', car)
    if not a then return false end
    e.lentOnly = true
    e.gx, e.gy, e.gz = c:target(1500, 3500)
    if not e.gx then return false end
    c:goTo(a, e.gx, e.gy, e.gz, {speed = 1.05})
  end,
  finish = function(c, e) if e.car and not e.car.halted then letGo(c, e) end end,
  quick = function(c, e, W, dt) drives(c, e, W, dt) end,
  phases = {
    wait = function(c, e, dt)
      local a, S = e.car, M.STOLEN
      if a.near and a.dist < 150 then
        c:offer(e, 'A stolen car is near you. You can follow it for the police: ' .. money(M.PAY.stolen))
        -- whoever drives past, or comes the other way, is ordinary traffic to him
        if (c:follows(e, a, dt, S.most) > S.follow or a.touch) and c:engage(e) then e.rammed = a.touch return 'follow' end
      end
      if e.time > 180 then c:finish(e, 'gone') end
    end,
    follow = function(c, e, dt)
      local a, S = e.car, M.STOLEN
      e.good = e.good or 0
      -- From here on he drives himself. The traffic took his orders before: at a full junction it turned round, stood nose to nose with somebody and
      -- revved, and the time stood still with him
      local function runs()
        if a.head or e.tried and e.phaseTime - e.tried < 3 then return end
        e.tried = e.phaseTime
        if not robbery().takeWheel(c, e, a, 'thief', S.engine) then c:goTo(a, e.gx, e.gy, e.gz, {speed = 1.6, reckless = true, urgent = true}) end
      end
      local behind = c:follows(e, a, dt, S.close, 'tail')
      if (a.touch or e.rammed or behind > S.sees) and not e.warned then
        e.warned = true
        c:say('The thief has noticed you and runs. Stay with the car!', 'bad', true)
        runs()
      end
      e.stands = a.near and a.speed < 1.5 and (e.stands or 0) + dt or 0
      if e.stands > S.stands or e.warned and not a.head then runs() end
      -- The time counts for as long as the player has him in sight, also when he is held up. Too close or too far it stands, and then the card says so
      local most = e.warned and S.most2 or S.most
      local far, close = a.dist > most, not e.warned and a.dist < S.close and behind > 1
      if a.near and not far and not close then e.good = e.good + dt end
      if a.near and a.dist < S.lost then e.away = 0 else e.away = (e.away or 0) + dt end
      if e.good >= S.need then
        c:earn(e, e.warned and M.PAY.stolen * 0.7 or M.PAY.stolen, 'Found a stolen car')
        return c:finish(e, 'done', 'The police know where he is. Good eyes!')
      end
      if (a.hits or 0) >= 3 then return c:finish(e, 'failed', 'The owner wanted it back in one piece') end
      if e.away > 10 or e.phaseTime > 150 then return c:finish(e, 'failed', 'You lost the stolen car') end
      c:show(e, far and 'Too far away. Get closer' or close and 'Too close, you will be noticed. Drop back' or e.warned and 'He runs. Stay with him' or 'Follow him. Keep some distance', e.good / S.need, S.need - e.good,
        (far or close) and 'bad' or nil, a.x, a.y)
    end},
}

M.LIST = {M.stop, M.lane, M.shoulder, M.taxi, M.crash, M.tow, M.manhunt, M.drunk, M.stolen}

return M
