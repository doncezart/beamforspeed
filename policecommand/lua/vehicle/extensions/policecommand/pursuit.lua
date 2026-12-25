-- How a police car drives forward: throttle, brake and steering towards a point, like somebody who means it.
-- The game's own AI was used for this before. It lets off as soon as a wheel slips a little, and a pursuit car then
-- accelerates like a delivery van (2 m/s2 measured, where the car can do 5).
-- Also what makes a police car a pursuit car: more engine, air pressure that pushes it onto the road, and a boost to catch up.

local M = {}

local min, max, abs, sqrt = math.min, math.max, math.abs, math.sqrt
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local BOOST_TIME, BOOST_REST = 5, 5 -- s of full boost, s of rest
local KICK, KICK_TIME, KICK_TO = 5, 2.5, 12 -- m/s2 on top of what the tyres do when it starts from standing, for how long, and up to which speed
local STEADY = 0.6                  -- of the boost that it always has while it is far too slow
local G = 9.81

local HOOK, RACER = 0.95, 1.25      -- of what the tyres should hold: how much of the engine it dares to use. A racer dares more
local FIRST = 17                    -- m/s, about where first gear ends: below that the engine never pushes harder

local tune = {watts = 0, power = 1, press = 0, boost = 0} -- power: engine multiplier. press: g of extra weight on the wheels at speed. boost: m/s2
local traction, hold = 1, 1
local boostLeft, resting, boosting = BOOST_TIME, 0, false
local kickLeft = KICK_TIME
local accel, gadgets = vec3(), nil
local lastX, lastY, turning = nil, nil, 0 -- heading a moment ago, and how fast it turns: rad/s, + = to the left

-- Steering at speed, by how fast the car really turns and not only by where it should go
local LOCK, AXLES = 0.6, 2.9        -- rad of the front wheels at full steering, m between the axles
local PUSHES = 0.0006               -- rad per m/s2: a car pushes straight on a bit, the faster the more
local MIDDLE = 1.0                  -- m from the place where the slide is measured to the back axle
local HELP, SHARP, LEARN = 0.9, 45, 0.4 -- how hard it corrects, the speed from which it does so gently, and how fast it adds up. See dev_tests/weave.lua
local sway, swung = 0, 0             -- 0 to 1: how much it swings from side to side, and to which side it swung last
local DODGE = 0.21                  -- round something in the way it turns in harder than the circle to the free spot needs
local BITE = 0.15                   -- rad: more angle than this between tyre and road only makes smoke
local more, able, atLimit = 0, 1, 0 -- what steering had to be added so far, what the tyres proved to hold of what they should, s at the limit
local ASKS = 0.7                    -- of what the tyres should hold: a bend has to ask for more than this before it proves anything
local TRUST = 0.05                  -- per second: how fast it believes in its tyres again
local braking = 0                   -- the brakes a moment ago, 0 to 1
-- How much steering this car needs for the same bend, as a part of what is worked out here. In the recorded drives the rivals turned only two thirds as
-- much as asked at the start of every bend, and ran wide until `more` had caught up. Learned while it drives and kept: the next bend begins right
local answers, given = 1.3, 0
local bending, shaky = 0, 0 -- shaky: m/s2 of wobble, over a moment
local SLACK = {0.6, 2.4, 0.8}        -- the least and the most of that, and how fast it is learned, per second
local asked, needs = 0, 0           -- how fast it should turn (rad/s, + = right) and what the bend needs of the tyres (0 to 1 and more)

---------------------------------------------------------------------------------------------------
-- The car
---------------------------------------------------------------------------------------------------

local function engines()
  local ok, list = pcall(powertrain.getDevicesByCategory, 'engine')
  return ok and list or {}
end

-- horsepower of this car as it left the factory, and its weight in kg
function M.strength()
  local power = 0
  for _, engine in ipairs(engines()) do power = power + (engine.maxPower or 0) end
  local ok, stats = pcall(function() return obj:calcBeamStats() end)
  return power, ok and stats and stats.total_weight or 1600
end

-- The clutch, or whatever is there instead, holds a quarter more than the engine gives as it left the factory. All power on top of that only
-- made it slip and never got to the wheels, so it grows with the engine. The spring in it stays: that has to suit the step of the physics.
local HOLDS = {'lockTorque', 'converterTorque', 'lockupClutchTorque'}
local function clutches(factor)
  local ok, list = pcall(function() return powertrain.getDevices() end)
  for _, d in pairs(ok and list or {}) do
    local engine = d.parent and d.parent.deviceCategories and d.parent.deviceCategories.engine
    if engine and d.calculateInertia and (d.policeHolds or factor > 1) and (d.policeHolds or {}).factor ~= factor then
      local own = d.policeHolds or {coef = d.kFactorCoef}
      for _, name in ipairs(HOLDS) do
        own[name] = own[name] or d[name]
        if own[name] then d[name] = own[name] * factor end
      end
      if own.coef then d.kFactorCoef = own.coef * sqrt(factor) end -- a converter: as if it was a size bigger
      own.factor, d.policeHolds = factor, own
      pcall(d.calculateInertia, d) -- works out how far its spring may wind up
    end
  end
end

-- ratio: horsepower per tonne it should have. A strong car is never made weaker. most: the most its engine may be multiplied with
function M.setup(ratio, most, press, boost)
  local power, weight = M.strength()
  local factor = power > 0 and clamp((ratio or 0) * weight / 1000 / power, 1, most or 2) or 1
  for _, engine in ipairs(engines()) do
    local sound = engine.outputTorqueState or 1 -- damage makes this smaller, that stays
    if (engine.policeTuned or 1) ~= factor then
      engine.outputTorqueState = sound / (engine.policeTuned or 1) * factor
      engine.policeTuned = factor
    end
    if factor > 1 then engine.maxTorqueRating = -1 end -- else the game breaks the engine for being too strong
  end
  clutches(factor)
  tune.power, tune.press, tune.boost = factor, press or 0, boost or 0
  tune.watts = power * factor * 745.7 / max(500, weight) -- per kg
  return factor, power * factor, weight
end

-- the game repairs an engine by setting it back to normal
function M.reset()
  for _, engine in ipairs(engines()) do engine.policeTuned = nil end
  traction, hold, boostLeft, resting, boosting, kickLeft = 1, 1, BOOST_TIME, 0, false, KICK_TIME
  braking, answers, given, tune.given, bending, shaky = 0, 1.3, 0, nil, 0, 0
  more, able, atLimit, asked, needs, lastX, lastY, turning, sway, swung = 0, 1, 0, 0, 0, nil, nil, 0, 0, 0
end

-- grip as the driver may count on it: the tyres hold a bit less than the game says once it is a lot, plus the extra weight
function M.grip(raw, speed)
  local real = raw <= 1 and raw or 1 + (raw - 1) * 0.75
  return min(1.7, real * (1 + tune.press * clamp((abs(speed) - 6) / 14, 0, 1) * 0.8)) * able
end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

-- forces from outside the tyres. e: the pose from senses. want: speed it is after, or nil while it manoeuvres. steer: -1 to 1
function M.push(e, want, steer, dt)
  local v = e.speed
  accel:set(0, 0, 0)
  if tune.press > 0 and v > 6 and e.level then accel.z = -tune.press * G * min(1, (v - 6) / 14) end
  local more, bend = tune.racer and 5 or 1.5, tune.racer and 0.2 or 0.35 -- a racer uses it on the straights only, and lets go in time for the next bend
  if boosting then
    boostLeft = boostLeft - dt
    if boostLeft <= 0 or not want or want < v + more or abs(steer) > bend or not e.level then boosting, resting = false, BOOST_REST * (1 - max(0, boostLeft) / BOOST_TIME) end
  else
    resting = max(0, resting - dt)
    if resting <= 0 then boostLeft = min(BOOST_TIME, boostLeft + dt) end
    boosting = tune.boost > 0 and resting <= 0 and boostLeft > 1 and want ~= nil and v > (tune.racer and 12 or 4) and want > v + (tune.racer and 9 or 5) and abs(steer) < (tune.racer and 0.08 or 0.2) and e.level or false
  end
  local part = boosting and 1 or 0
  if not boosting and not tune.racer and want and v > 0.7 and want > v + 2 and e.level then part = STEADY * clamp(1.2 - abs(steer) * 2.5, 0, 1) end
  if part > 0 and tune.boost > 0 then
    local a = tune.boost * part * min(1, (want - v) / 6)
    accel.x, accel.y, accel.z = accel.x + e.nx * a, accel.y + e.ny * a, accel.z + e.nz * a
  end
  gadgets = gadgets or rawget(_G, 'policecommand_gadgets')
  if gadgets and (gadgets.pullLeft or 0) > 0 then accel.x, accel.y, accel.z = accel.x + (gadgets.pullX or 0), accel.y + (gadgets.pullY or 0), accel.z + (gadgets.pullZ or 0) end
  if accel:squaredLength() > 0.01 then thrusters.applyAccel(vec3(accel), max(0.03, dt * 1.5)) end
end

-- A start like somebody means it: away from a roadblock, out of a side road, and every piece of turning round. want: speed, less than 0
-- backwards. Only from standing, and only for a moment: a car that is held by something does not push for ever.
function M.kick(e, want, dt)
  local way = want < 0 and -1 or 1
  local v, goal = e.speed * way, abs(want)
  if v > KICK_TO * 0.6 or goal < 0.5 then kickLeft = min(KICK_TIME, kickLeft + dt * 2)
  elseif v > 1.5 then kickLeft = min(KICK_TIME, kickLeft + dt * 0.5) end
  if not e.level or v > min(goal - 0.3, KICK_TO) or v < -2 or kickLeft <= 0 then return end
  kickLeft = kickLeft - dt
  local a = KICK * way * min(1, (goal - v) / 2, (KICK_TO - v) / 4 + 0.2)
  thrusters.applyAccel(vec3(e.nx, e.ny, e.nz) * a, max(0.03, dt * 1.5))
end

-- How much of the throttle the driven wheels take, and of the brakes the others: a bit of slip is where a tyre pulls best
local function slips(v)
  local spin, driven, lock, rolling = 0, 0, 0, 0
  for _, wheel in pairs(wheels.wheels) do
    if not wheel.isBroken and wheel.wheelSpeed then
      if wheel.isPropulsed then spin, driven = spin + max(0, wheel.wheelSpeed - v), driven + 1 end
      lock, rolling = lock + max(0, v - wheel.wheelSpeed), rolling + 1
    end
  end
  return driven > 0 and spin / driven or 0, rolling > 0 and lock / rolling or 0
end

-- Which way to hold the wheel at speed. The circle through the place to go to says how fast the car has to turn. If it turns slower than
-- that the wheel goes further, if it turns faster it comes back, and never so far that the front tyres only slide: that is also what
-- catches a car whose back comes round. rx, ry: from the nose to that place. slide: rad, + = it drifts to its right
local function steerFast(e, rx, ry, v, slide, dt)
  local mx, my = rx + e.dx * (e.length or 4.8) * 0.5, ry + e.dy * (e.length or 4.8) * 0.5 -- from the middle of the car
  local len = max(4, sqrt(mx * mx + my * my))
  -- Seen along the way the car really travels, not along its nose: a car that drifts a little and still goes to the right place needs no
  -- correction. Steering by the nose made sharp cars swing from side to side, more each time.
  local gone = clamp(slide - turning * MIDDLE / v, -0.5, 0.5)
  local wx, wy = e.dx * math.cos(gone) + e.dy * math.sin(gone), e.dy * math.cos(gone) - e.dx * math.sin(gone)
  local along, side = (mx * wx + my * wy) / len, (mx * wy - my * wx) / len
  side = along > 0 and side or side < 0 and -1 or 1
  local curve = 2 * side / len
  if e.dodge then curve = side * max(2 / len, DODGE / (1 + 0.0012 * v * v)) end
  local holds = G * (e.grip or 1)
  local wish = curve * v * v
  needs = abs(wish) / holds
  local side1 = clamp(wish, -holds * 1.02, holds * 1.02)
  asked = side1 / v
  local turns = -turning
  local missing = asked - turns
  local per = (AXLES / v + PUSHES * v) / LOCK -- steering per rad/s
  if tune.racer then
    given = given + ((tune.given or 0) - given) * min(1, dt * 9)
    local pull = abs(turns) * v
    if v > 15 and abs(slide) < 0.09 and braking < 0.4 and pull > 1.2 and pull < holds * 0.65 and given * turns > 0 then
      answers = answers + (clamp(given / (turns * per), SLACK[1], SLACK[2]) - answers) * min(1, SLACK[3] * dt)
    end
    per = per * answers
  end
  local base = asked * per
  -- What is missing for longer than a moment is added up. Every car answers differently: a sharp one turns twice as much for the same
  -- steering as a heavy one, so what comes on top is gentle, and gentler the faster it goes.
  local calm = 1 / (1 + (v / SHARP) ^ 2)
  more = clamp(more + missing * per * LEARN * dt, -0.35, 0.35)
  if abs(asked) < 0.02 and abs(turns) < 0.05 then more = more * max(0, 1 - 2 * dt) end
  -- a car that swings from side to side anyway gets a calmer hand until it has settled
  if abs(missing) > 0.14 and v > 22 then
    local way = missing > 0 and 1 or -1
    if swung == -way then sway = min(1, sway + 0.3) end
    swung = way
  end
  sway = max(0, sway - 0.35 * dt)
  if sway == 0 then swung = 0 end
  local steer = base + missing * per * HELP * calm * (1 - 0.6 * sway) + more
  -- the way the front tyres really travel
  local travel = slide + turns * AXLES * 0.5 / v
  local bite = min(BITE, 0.075 + 1.4 / v) * (tune.racer and clamp(answers, 1, 1.5) or 1)
  local lo, hi = (travel - bite) / LOCK, (travel + bite) / LOCK
  local bounded = clamp(steer, lo, hi)
  if bounded ~= steer then more = more - clamp(steer - bounded, -1, 1) * min(1, 6 * dt) end
  -- At the limit and still not round: these tyres hold less than thought. Only in a bend that asks for most of
  -- what they hold, and not on the brakes. A car that is just slow to answer in a gentle curve proves nothing: that counted
  -- once, and nearly every car thought for minutes that it had a third less grip than it has.
  local real = abs(turns) * v
  if not e.push and braking < 0.3 and abs(asked) * v > holds * ASKS and real > holds * 0.45 and asked * turns > 0 and abs(asked) > abs(turns) * 1.12 and v > 12 then
    atLimit = atLimit + dt
    if atLimit > 0.3 then able = max(0.65, able - max(0, able - max(0.65, able * real / holds)) * min(1, 2.5 * dt)) end
  else
    atLimit = max(0, atLimit - 2 * dt)
    able = min(1, able + (real > holds * 0.9 and 0.25 or TRUST) * dt)
  end
  return bounded
end

-- x, y: where to go. want: how fast. Returns steering, throttle, brake, handbrake, each as the game's inputs take them
function M.follow(e, x, y, want, dt)
  local rx, ry, v = x - e.x, y - e.y, e.speed
  local len = max(0.1, sqrt(rx * rx + ry * ry))
  local along, side = (rx * e.dx + ry * e.dy) / len, (rx * e.dy - ry * e.dx) / len
  local steer = along > 0 and math.asin(clamp(side, -1, 1)) or (side < 0 and -1 or 1)
  local slide = v > 5 and math.atan2(e.side or 0, v) or 0 -- positive: the car drifts to its right
  if abs(slide) > 0.06 then steer = steer + (slide - (slide > 0 and 0.06 or -0.06)) * 0.7 end -- steer into it
  steer = clamp(steer, -1, 1)
  if lastX and dt > 0 then turning = turning + (clamp((e.dy * lastX - e.dx * lastY) / dt, -3, 3) - turning) * min(1, dt * 14) end
  lastX, lastY = e.dx, e.dy
  bending = bending + (turning - bending) * min(1, dt / 0.25) -- the bend without the wobble of the car
  shaky = shaky + (abs(turning - bending) * v - shaky) * min(1, dt / 0.5)
  -- slower than about 60 km/h, and round poles up to about 110, pointing at the spot is quicker and exact enough
  local fast = e.dodge and clamp((v - 29) / 6, 0, 1) or clamp((v - 14) / 7, 0, 1)
  if fast > 0 then steer = clamp(steer + (steerFast(e, rx, ry, v, slide, dt) - steer) * fast, -1, 1) else more, atLimit, needs, sway, swung = 0, 0, 0, 0, 0 end

  local throttle, brake, hand = clamp((want - v) * 0.8, 0, 1), clamp((v - want - 0.2) * 0.5, 0, 1), 0
  if v < 0.15 and want <= 0.25 then return steer, 0, 0, 1 end
  if v < -0.1 then brake = 0 end -- rolling back: only the throttle, the arcade gearbox sorts it out
  local spin, lock = slips(max(0, v))
  local dry = clamp(e.rawGrip or e.grip or 1, 0.3, 1)
  local over = spin / ((1.1 + 0.1 * abs(v)) * dry)
  local good = over <= 1 and 1 or max((0.05 + 0.2 * dry * dry) / tune.power, 1 - (over - 1) * 0.8) -- a tuned engine keeps the wheels spinning with a quarter of its power
  if tune.racer then good = 1 end -- a racer feels it in his own foot, see feet() in beamforspeed/racer.lua: two of them took the gas away twice
  traction = traction + clamp(good - traction, -9 * dt, 3.5 * dt)
  local stops = lock / (1 + 0.14 * abs(v))
  good = stops <= 1 and 1 or max(0.3, 1 - (stops - 1) * 0.8)
  hold = hold + clamp(good - hold, -9 * dt, 5 * dt)
  local ease = 1
  if v > 8 then
    ease = clamp(1 - (abs(slide) - 0.12) * 4, 0.15, 1)                      -- the back comes round
    if abs(steer) > 0.45 then ease = min(ease, clamp(1.6 - abs(steer) * 1.3, 0.35, 1)) end -- it pushes straight on
  end
  -- What the tyres do not need for the bend is left for the engine. Anything above that only makes smoke, or turns the car round.
  if tune.watts > 0 and v > 1 then
    local most = G * (e.grip or 1) * max(able, 0.8) / able -- what it proved to hold is a careful guess, made for bends
    local hook, bend = RACER, min(most * 0.97, (tune.racer and abs(turning) + (min(abs(turning), abs(bending)) - abs(turning)) * clamp((shaky - 2.5) / 2, 0, 1) or 1.15 * abs(turning)) * v) -- a bit in hand, and less gas the harder the bend: all the power gets to the wheels now, see clutches()
    if not tune.racer then hook = HOOK * (1 - 0.8 * bend / most) end
    ease = min(ease, max(e.push and 0.5 or 0.15, sqrt(most * most - bend * bend) * hook / (tune.watts / max(v, FIRST))))
  end
  -- A tyre can brake or turn, not both at full: in a bend the brakes only get what the bend leaves
  if v > 12 then
    local used = min(0.97, max(abs(turning) * v / (G * (e.grip or 1)), min(needs, 1) * 0.9))
    brake = min(brake, max(0.2, sqrt(1 - used * used)))
    if sway > 0.5 then ease = min(ease, 0.4) end
    if (needs > 1 or atLimit > 0.15) and abs(asked) * v > 0.6 * G * (e.rawGrip or e.grip or 1) and not e.push then ease = min(ease, 0.15) end -- it runs wide: no more speed now. Only in a real bend: on a nearly straight road there is grip to spare
  end
  braking = brake * hold
  return steer, throttle * traction * ease, braking, hand
end

-- what the window shows
function M.state() return {power = tune.power, boosting = boosting, boost = tune.boost > 0 and boostLeft / BOOST_TIME or 0, able = able, turning = -turning, asked = asked, needs = needs, sway = sway, answers = answers} end
M.tune = tune

return M
