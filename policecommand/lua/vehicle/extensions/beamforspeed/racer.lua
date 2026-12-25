-- Runs inside a rival's car for as long as a race lasts. The driving itself is done by policecommand/driver.lua, the same one the police
-- have. This makes a racer out of the car, gives the driver the feet this car needs, shows the player that he is meant, and reports how it goes.
-- What the police get and a rival does not: the boost, and the push from standing (pursuit.kick).
--
-- Why the feet: the police driver was made for cars with real tyres and ABS. Some rivals are cars of the traffic (simple_traffic): their wheels
-- are hard rings with ten corners that let go all at once, there is no ABS, and the front wheels stand still from 40 % of the brake pedal on.
-- Then the car goes straight on where the bend begins, or turns round as soon as the tuned engine spins the wheels.

local M = {}

local pursuit = require('extensions/policecommand/pursuit')

local max, min, abs, sqrt, atan2 = math.max, math.min, math.abs, math.sqrt, math.atan2
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
local G = 9.81
local REPORT, QUIET = 0.25, 3     -- s between two reports, and without a word from the game side until he is an ordinary car again
local BLINK = 0.14                -- s the headlights are on and off
-- What the tyres hold for sure, as a part of what the game says about them, and the weight on top that makes up for hard rings instead of
-- tyres: with it such a car holds about as much as a car on sport tyres. A car with real tyres gets none.
local TOY, REAL = {holds = 0.76, press = 0.3, hands = 9}, {holds = 0.95, press = 0.65, hands = 0.95}
local FIRST = 16                  -- m/s, about where first gear ends: below that no engine pushes harder. Counted from 10 on he crept away with a fifth of the pedal
local FAST = 0.25                 -- part of the grip that is gone at 160 km/h
local BEND = 0.9                  -- how much of that the turned wheel counts for the brakes
local PULLS = 1.2                 -- more gas than the engine would need at its best: it rarely is. When a wheel does spin, feet() feels it
local STARTS = 0.3                -- and so much more of it when he goes straight: with less, 380 hp/t got away from a standstill slower than 250
local PRESS = 0.65                -- weight on top for cars with real tyres, as a part of their own: more grip than the real car has. On an empty road 135 km/h instead of 123 with it, and he no longer ends in a wall
local NITRO = 2                   -- m/s2 of his nitrous, for five seconds, then five of rest: see pursuit.push
local TRUST = 0.25                -- how much of that he knows about: the rest is in hand when a bend gets tighter than he thought
local FREES, FLOORS = 9, 9        -- how fast his foot leaves the brake and goes down on the gas, parts of the pedal a second. With 5 and 4 it took him most of a second after every bend
-- When he lifts off the gas for a spinning wheel: m/s it may turn too fast, and so much more for each m/s he goes. A wheel that only rolls reads 3 to 5 % too
-- fast already, because a loaded tyre is smaller than it is counted with, and it pulls best at about 10 % more. With {0.5, 0.05} he lifted on every straight, in
-- one frame, also for a bump, and took half a second to be back on it: the recordings had him at half his power. BLUR: s a bump is ignored. BACK: how fast he is on it again
local SPINS, BLUR, BACK = {0.8, 0.13}, 0.06, 6
local LEAST = 0.6                 -- it never counts on less than this part of that

local on, reportIn, silent = false, 0, 0
local blinks, blinkIn, lights = 0, 0, 1
local kick, ratio, follow, gripOf
local tyres, learned, foot, brakes, cap, share, weight = REAL, 1, 1, 1, 1, 0.5, 1500
local able = 1
local whirl = 0 -- m/s the worst wheel turns too fast, over a moment
local slide, locked, spun, settle, pulls, anti, turning = 0, 0, 0, 0, 0, 1, 0 -- turning: rad/s, + = to the left. pulls: m/s2 sideways right now. anti: how much of the brakes the wheels take

local honks = 0 -- s his horn still sounds
local slow, told = -1, 0 -- m/s2 he is told to lose (0 = off the brake, below 0: he sees to it himself), and the speed that was told with it
local pedal, gas, lost, lastV, trim, own = 0, 0, 0, nil, 0, false

local function driver(name, ...)
  local d = rawget(_G, 'policecommand_driver')
  if d and d[name] then d[name](...) end
end

local function hurry(how)
  local main = controller.mainController
  if main and main.setAggressionOverride then main.setAggressionOverride(how) end
end

-- Hard rings instead of tyres? Seen by the corners of the wheels: those of the traffic have ten, a real tyre has twelve and more. Only where the game
-- does not say that, the folder of the car decides
local function toy()
  local most = 0
  for _, w in pairs(wheels and wheels.wheels or {}) do most = max(most, w.rayCount or 0) end
  if most > 0 then return most <= 11 end
  local data = rawget(_G, 'v') and v.data
  return data and tostring(data.vehicleDirectory or ''):find('simple_traffic', 1, true) and true or false
end

local function measure() -- the brakes and the wheels of this car
  local stops, driven, count, abs_ = 0, 0, 0, true
  for _, w in pairs(wheels.wheels) do
    count = count + 1
    stops = stops + (w.brakeTorque or 0) / max(0.15, w.radius or 0.31)
    if w.isPropulsed then driven = driven + 1 end
    if not w.hasABS then abs_ = false end
  end
  share = driven >= count and 0.95 or 0.56
  cap = (abs_ or stops <= 0) and 1 or nil -- nil: worked out from the grip, see feet()
  brakes = stops / max(300, weight) -- m/s2 with the pedal down, if the wheels held it
end

-- the pedals, by the wheel that has the least left
-- The police driver corrects a slide gently: police cars are pressed onto the road. This one needs quick hands: the front wheels go where the car goes
local LOCK, HALF = 0.6, 1.45 -- rad at full steering, and m from the middle of the car to the front axle, as in pursuit.lua
local function catch(steer, v, holds)
  local out = abs(slide)
  if v < 8 then return steer end
  local along = clamp((slide - turning * HALF / v) / LOCK * 1.1, -1, 1)
  if v > 12 then -- and never more angle than the grip is good for: a jerk round an obstacle at 90 km/h throws the back out
    local most = (holds * tyres.hands / (v * v) * 2 * HALF + 0.05) / LOCK * clamp(pursuit.state().answers or 1, 1, 1.5) -- a car that answers the wheel less needs more of it
    local bounded = clamp(steer, along - most, along + most)
    steer = steer + (bounded - steer) * min(1, (v - 12) / 6)
  end
  if out < 0.07 then return steer end
  return steer + (along - steer) * clamp((out - 0.07) * 9, 0, 1)
end

-- Full gas and no faster: something is bent and drags. In the recorded drives one drove on like that for half a minute, at 110 km/h with the pedal down
local weak, weakFor, weakV, dragged = 0, 0, 0, 0
local function drags(e, want, throttle, v, dt)
  if throttle < 0.9 or v < 10 or v > 42 or want < v + 4 or (e.climb or 0) > 0.08 or abs(slide) > 0.1 then
    weakFor, weakV, dragged = 0, v, 0
    if v > 42 then weak = 0 end
    return
  end
  weakFor, dragged = weakFor + dt, max(dragged, locked)
  if weakFor < 1 then return end
  if v - weakV < 0.5 and dragged > 0.25 then weak = weak + 1 else weak = 0 end -- one of the wheels turns slower than the car goes, too
  weakFor, weakV, dragged = 0, v, 0
end

-- A bend, and not every twitch of the car: a car that wobbles pulls to one side and then to the other, and over a moment that is nothing. Without this a wobble
-- looked like a hard bend and took his gas away, on a straight road
local bends, shaky = 0, 0
local function feet(e, want, throttle, brake, dt)
  local v = max(0, e.speed)
  local turns = pulls
  local holds = G * (e.grip or 0.8)
  local spin, lock = 0, 0
  for _, w in pairs(wheels.wheels) do
    if not w.isBroken and w.wheelSpeed then
      local more = w.wheelSpeed - v
      if w.isPropulsed then spin = max(spin, more - turns / max(v, 6) * 0.8) end -- the outer wheel of a bend turns faster anyway
      lock = max(lock, -more - turns / max(v, 6) * 0.8)
    end
  end
  locked, spun = lock / max(v, 4), spin / max(v, 4)
  -- the engine: what the bend leaves of the grip, on the wheels that pull
  whirl = whirl + (spin - whirl) * min(1, dt / BLUR)
  local over = whirl / (SPINS[1] + SPINS[2] * v)
  foot = foot + clamp((over <= 1 and 1 or max(0.15, 1 - (over - 1) * 0.8)) - foot, -10 * dt, BACK * dt)
  bends = bends + (turning * v - bends) * min(1, dt / 0.25)
  shaky = shaky + (abs(turning * v - bends) - shaky) * min(1, dt / 0.5)
  local bend = turns + (min(turns, abs(bends)) - turns) * clamp((shaky - 2.5) / 2, 0, 1)
  local room = sqrt(max(0.5, holds * holds - bend * bend)) * share
  local full = (pursuit.tune.watts or 0) * 0.85 / max(v, FIRST)
  throttle = min(throttle, foot, full > 0 and max(0.08, room * (PULLS + STARTS * clamp(1 - bend / 3, 0, 1)) / full) or 1)
  -- the brakes
  if brake > 0 then
    local left = sqrt(max(0.05, 1 - min(1, turns / holds) ^ 2))
    -- with ABS in a straight line all of it. In a bend no more than the bend leaves, or the back comes round
    if not cap or pulls > 2 then brake = min(brake, holds * left * 0.95 / max(brakes, 1)) end
    local free = lock / (0.6 + 0.07 * v)
    anti = clamp(anti + clamp((free <= 1 and 1 or max(0.1, 1 - (free - 1))) - anti, -16 * dt, 6 * dt), 0.1, 1)
    brake = brake * (cap and 1 or anti)
  else anti = 1 end
  -- the back comes round: no feet at all, the wheels have to roll to hold sideways. Once it has gone all the way: stop it
  local out = abs(slide)
  if v > 6 and out > 0.12 then
    throttle = throttle * clamp(1 - (out - 0.12) * 7, 0, 1)
    if out < 0.7 then brake = brake * clamp(1 - (out - 0.12) * 8, 0.05, 1) else throttle, brake = 0, max(brake, cap and 0.8 or min(1, holds * 0.9 / max(brakes, 1))) end
    settle = 0.6
  elseif settle > 0 then -- and gently on
    settle = settle - dt
    throttle = min(throttle, 0.5)
  end
  drags(e, want, throttle, v, dt)
  return throttle, brake
end

-- One step on the brake and not twenty: the head says how hard, the foot goes there and stays there. wish: the speed the driver in the car is after,
-- which is less than what was told when he has seen something himself
local function press(v, wish, throttle, brake, holds, dt)
  lost = lost + (((lastV or v) - v) / max(dt, 0.001) - lost) * min(1, 6 * dt)
  lastV = v
  if v < 5 or slow < 0 then pedal, gas, trim, own = brake, throttle, 0, false return throttle, brake end
  local a = slow
  if wish < told - 0.5 then -- something close by
    local over = v - wish
    if over > 1.5 then own = true elseif over < 0.3 then own = false end
    if own then a = max(a, 2 + over * 2) end
  else own = false end
  if v - wish > 9 then a = max(a, 6) end
  if a > 0 then
    trim = clamp(trim + (a - lost) / max(brakes, 5) * 1.2 * dt, -0.15, 0.3)
    -- a tyre brakes or turns, not both at full: what the bend takes, and what the wheel already asks for, is not there for the brakes
    holds = holds * (1 - FAST * clamp((v - 15) / 30, 0, 1)) -- fast, over every bump, it holds less than it says
    local used = min(0.99, max(abs(pulls) / holds, min(pursuit.state().needs or 0, 1) * BEND))
    local want = clamp(min(a / max(brakes, 5) + trim, holds * 1.05 / max(brakes, 5) * sqrt(1 - used * used)), 0.04, 1)
    pedal = pedal + clamp(want - pedal, -3 * dt, (a > 8 and 7 or 4.5) * dt)
    gas = 0
  else
    pedal, trim = max(0, pedal - FREES * dt), 0
    gas = pedal > 0.05 and 0 or min(throttle, gas + FLOORS * dt)
  end
  return min(throttle, gas), pedal
end

-- what these tyres really hold: seen when the car slides, and when it holds more than thought
local sideways, lastSide = 0, nil -- m/s2 the car is really pulled sideways, over a moment: while its back comes round it turns faster than that
local function learn(e, dt)
  local v = max(0, e.speed)
  slide = v > 4 and atan2(e.side or 0, v) or 0
  turning = -pursuit.state().turning
  pulls = abs(turning) * v
  local side = e.side or 0
  sideways = sideways + ((side - (lastSide or side)) / max(dt, 0.001) - turning * v - sideways) * min(1, 4 * dt)
  lastSide = side
  local real = abs(sideways)
  if v < 11 or not e.level then return end
  local holds = G * (e.grip or 0.8)
  if abs(slide) > 0.11 and real > 2.5 and real < holds then learned = max(LEAST, learned - (1 - real / holds) * learned * min(1, 1.5 * dt))
  elseif abs(slide) < 0.07 and real > holds * 0.98 then learned = min(1.12, learned + 0.3 * dt)
  else learned = learned + (1 - learned) * min(1, 0.02 * dt) end
end

-- A car that is far too strong for this race gets less engine: pursuit.setup only ever adds some. The way back is in pursuit.setup as well
local function tame(want)
  local power, mass = pursuit.strength()
  local tune = pursuit.tune
  local has = power / max(300, mass) * 1000
  if want <= 0 or has <= want * 1.05 or (tune.power or 1) > 1 then return end
  local part = max(0.4, want / has)
  local ok, list = pcall(powertrain.getDevicesByCategory, 'engine')
  for _, engine in pairs(ok and list or {}) do
    engine.outputTorqueState = (engine.outputTorqueState or 1) / (engine.policeTuned or 1) * part
    engine.policeTuned = part
  end
  tune.watts, tune.power = (tune.watts or 0) * part, part
end

-- want: hp per tonne it should have. most: what its engine is multiplied with at most. grips: g its tyres hold, or nil when nobody knows
-- nitro: m/s2 of his nitrous, in bursts on the straights like the player's. even: a stronger engine is
-- held down to `want` (a rival with a name, whose strength belongs to his place on the list). Nobody else is ever made weaker
function M.start(want, most, grips, nitro, even)
  if not on then
    extensions.load('policecommand_driver')
    tyres = toy() and TOY or REAL
    if tyres == REAL and (grips or 0) > 0 then tyres = {holds = clamp(grips * 0.93, 0.75, 1.5), press = PRESS, hands = 0.95} end
    kick, follow, gripOf = pursuit.kick, pursuit.follow, pursuit.grip
    pursuit.kick = function() end -- he gets away from standing with his own wheels
    pursuit.tune.racer = true -- and has his own feeling for the gas in a bend: feet()
    -- the driver has a guess of his own (able), made for police cars, and it drops a lot when a car pushes wide: counted in only a little
    pursuit.grip = function(raw, speed)
      able = max(0.3, pursuit.state().able or 1)
      if tyres ~= TOY then raw = raw * (1 - 0.1 * clamp((abs(speed) - 20) / 25, 0, 1)) end -- a tyre holds a bit less the faster it rolls
      local more = tyres.press * clamp((abs(speed) - 6) / 14, 0, 1) * 0.8 -- as pursuit.grip counts it
      return gripOf(raw, speed) * (1 + more * TRUST) / (1 + more) / able * max(0.88, able) * tyres.holds * learned
    end
    pursuit.follow = function(e, x, y, wish, dt)
      learn(e, dt)
      local steer, throttle, brake, hand = follow(e, x, y, wish, dt)
      throttle, brake = press(max(0, e.speed), wish, throttle, brake, G * (e.grip or 0.8), dt)
      throttle, brake = feet(e, wish, throttle, brake, dt)
      steer = catch(steer, max(0, e.speed), G * (e.grip or 0.8))
      pursuit.tune.given = steer
      return steer, throttle, brake, hand
    end
  end
  on, reportIn, silent, blinks = true, 0, 0, 0
  slow, pedal, gas, lost, lastV, trim, own = -1, 0, 0, 0, nil, 0, false
  learned, foot, slide, settle, whirl = 1, 1, 0, 0, 0
  weak, weakFor = 0, 0
  driver('join', 0)
  driver('tune', want or 0, most or 1, tyres.press, nitro or NITRO)
  if even then tame(want or 0) end
  local power
  power, weight = pursuit.strength()
  ratio = power * (pursuit.tune.power or 1) / max(300, weight) * 1000
  measure()
  -- whoever drove it before may have left a foot on something
  if rawget(_G, 'input') and input.event then for _, name in ipairs({'throttle', 'brake', 'parkingbrake'}) do input.event(name, 0, 'FILTER_AI', nil, nil, nil, 'ai') end end
  electrics.horn(false)
  electrics.set_warn_signal(false)
end

-- the headlights a few times: he means you. horn: a short one as well
function M.flash(times, horn)
  if blinks <= 0 then lights = (electrics.values.lowhighbeam or 0) > 0 and 1 or 0 end
  blinks, blinkIn = (times or 2) * 2, 0
  if horn then electrics.horn(true) end
end

-- his horn, so many seconds: the start of a race
function M.honk(seconds)
  local d = v and v.data or {}
  d.soundscape = d.soundscape or {}
  d.soundscape.horn = d.soundscape.horn or {src = 'event:>Vehicle>Electrics>Horns>SUB_V1'} -- a car without one gets an ordinary one
  if honks > 0 then electrics.horn(false) end
  honks = seconds or 0.2
  electrics.horn(true)
end

-- he was put somewhere else: what the driver was busy with there is over
function M.dry() pursuit.tune.boost = 0 end -- no nitrous in this race
function M.placed()
  driver('join', 0)
  learned, foot, slide, settle, whirl = 1, 1, 0, 0, 0
end

function M.word(a, speed) silent, slow, told = 0, a or -1, speed or 0 end -- still racing
function M.stop()
  if not on then return end
  on = false
  if blinks > 0 then electrics.setLightsState(lights) end
  honks = 0
  electrics.horn(false)
  driver('off')
  driver('tune', 0, 1, 0, 0) -- the engine it came with: the next one who drives this car is no racer
  if kick then pursuit.kick, pursuit.follow, pursuit.grip, pursuit.tune.racer, kick = kick, follow, gripOf, nil, nil end
  hurry(nil)
end

function M.updateGFX(dt)
  if not on or dt <= 0 then return end
  silent = silent + dt
  if silent > QUIET then return M.stop() end
  if honks > 0 then honks = honks - dt if honks <= 0 then electrics.horn(false) end end
  if blinks > 0 then
    blinkIn = blinkIn - dt
    if blinkIn <= 0 then
      blinks, blinkIn = blinks - 1, BLINK
      electrics.setLightsState(blinks % 2 == 1 and 2 or blinks == 0 and lights or 0)
      if blinks <= 1 then electrics.horn(false) end
    end
  end
  reportIn = reportIn - dt
  if reportIn <= 0 then
    reportIn = REPORT
    local broken = 0
    for _, wheel in pairs(wheels.wheels) do if wheel.isBroken then broken = broken + 1 end end
    local engine = powertrain.getDevice('mainEngine')
    if engine and (engine.isBroken or engine.isDisabled) then broken = broken + 10 end
    if weak >= 5 then broken = broken + 100 end
    obj:queueGameEngineLua(string.format('if beamforspeed_races then beamforspeed_races.onRacer(%d,%.0f,%.2f,%d,%.2f,%.2f,%.2f,%.2f,%.2f,%d,%.0f) end',
      objectId, ratio or 0, pursuit.grip(max(0.25, obj:getStaticFrictionCoef()), obj:getAirflowSpeed()), broken, learned, locked, spun,
      electrics.values.throttle or 0, electrics.values.brake or 0, tonumber(electrics.values.gearIndex) or 0, electrics.values.rpm or 0)) -- his feet: for the recorder
  end
end

M.onReset = function() if on then M.stop() end end

return M
