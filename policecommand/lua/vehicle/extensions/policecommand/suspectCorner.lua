-- Keeps the suspect on the road in bends.
-- Why the game's AI runs wide with grip to spare (lua/vehicle/ai.lua):
--   it plans bends for 95 % of the grip, so nothing is left for a bump, a late brake or a rough route;
--   and as soon as it is outside its line with the wheels turned, it lets go of the brakes completely ("underSteerBrakeControl").
-- Both are settings it offers. What is left is done in guard(), which runs after the AI and before the car reads the pedals.

local M = {}

local plans = require('extensions/policecommand/suspectPlan')

local min, max, abs, sqrt = math.min, math.max, math.abs, math.sqrt

local RESERVE = 0.83     -- share of the grip it plans with

function M.new() return {reserve = RESERVE} end

function M.tune(b, leading)
  local p = ai.getParameters()
  if p.staticFrictionCoefMult ~= b.reserve or p.underSteerBrakeControl ~= 'off' or p.awarenessForceCoef ~= (leading and 0.02 or 0.25) then
    ai.setParameters({staticFrictionCoefMult = b.reserve, underSteerBrakeControl = 'off', awarenessForceCoef = leading and 0.02 or 0.25})
  end
end

function M.untune()
  ai.setParameters({staticFrictionCoefMult = 0.95, underSteerBrakeControl = 'on', awarenessForceCoef = 0.25})
end

function M.install(guard)
  input.policecommandGuard = guard
  if guard and not input.policecommandGuarded then
    local before = input.updateGFX
    input.policecommandGuarded = true
    input.updateGFX = function(dt)
      if input.policecommandGuard then input.policecommandGuard(dt) end
      return before(dt)
    end
  end
end

-- how hard it may corner and brake now, m/s^2. The AI drives softer when nobody is near; that stays
function M.limits(b, grip, chaser, closed)
  local use = min(grip, max(0.5, 0.95 - 0.0015 * (chaser or 0))) * 9.8
  return use * b.reserve, closed and grip * 5.4 or use * 0.65 -- a closed road: brake early, whatever the chaser does
end

local LOCK = 0.6         -- rad the front wheels turn at full steering, about right for most cars
local SLIP = 0.16        -- rad beyond that the front tyres only push: more steering does not help

-- How far outwards it gets if it brakes with this share of the grip and corners with the rest, metres.
-- out: metres outside the middle of the road, drift: m/s outwards, bend: 1/radius of the road
local function furthest(out, drift, v, bend, hold, share)
  local most, side = out, hold * sqrt(1 - share * share) * 0.95
  for _ = 1, 25 do
    v = max(3, v - hold * share * 0.9 * 0.1)
    drift = drift + (v * v * bend - side) * 0.1
    out = out + drift * 0.1
    if out > most then most = out end
    if drift < 0 then break end
  end
  return most
end

-- Runs in every frame between the AI and the controls. e: the car, way: see suspectPlan.lua. Changes the pedals only when it is about to run off
-- the outside of a bend. Returns what it is doing, or nil.
function M.guard(b, brain, e, way, dt)
  b.time = max(0, (b.time or 0) - dt)
  local v = e.speed
  if v < 7 or way.n < 3 then return end
  local ahead, side, i = plans.place(way, e.x, e.y, 60)
  if not ahead then return end
  local _, _, dx, dy, half = plans.at(way, ahead, 0)
  -- the bend it is in or about to enter
  local x2, y2 = plans.at(way, ahead + v * 0.5 + 4, 0)
  local x1, y1 = plans.at(way, max(way.d[1], ahead - 6), 0)
  local x3, y3 = plans.at(way, ahead + v * 1.0 + 14, 0)
  local ux, uy, wx, wy = x2 - x1, y2 - y1, x3 - x2, y3 - y2
  local bottom = sqrt((ux * ux + uy * uy) * (wx * wx + wy * wy) * ((x3 - x1) ^ 2 + (y3 - y1) ^ 2))
  local bend = bottom > 1 and 2 * (uy * wx - ux * wy) / bottom or 0 -- positive = to the right
  local right = bend > 0 and 1 or -1
  bend = abs(bend)
  if bend < 1 / 250 then return end
  local vx, vy = obj:getVelocityXYZ()
  local now = obj:getStaticFrictionCoef()
  local hold = min(e.grip, now) * 9.8
  local drift = -(vx * dy - vy * dx) * right -- outwards
  local out = -side * right
  local room = half - e.width * 0.5 - 0.15
  if furthest(out, drift, v, bend, hold, 0) < room and b.time <= 0 then return end
  if furthest(out, drift, v, bend, hold, 0) < room - 0.6 then b.time = 0 return end
  if b.time <= 0 then b.time = 0.25 end
  local best, most = 0, 1e9
  for share = 0, 0.9, 0.15 do
    local far = furthest(out, drift, v, bend, hold, share)
    if far < most - 0.05 then best, most = share, far end
  end
  if now < e.grip * 0.85 then best = min(best, 0.45) end -- a wheel is on the dirt: braking hard there with the wheels turned spins or ploughs
  local command = brain.lastCommand
  local limit = min(1, (math.atan(2.7 * hold / (v * v)) + SLIP) / LOCK)
  local steer = max(command.steering * right, limit * sqrt(1 - best * best))
  input.event('steering', min(steer, limit) * right, 'FILTER_AI', nil, nil, nil, 'ai')
  input.event('throttle', 0, 'FILTER_AI', nil, nil, nil, 'ai')
  input.event('brake', best, 'FILTER_AI', nil, nil, nil, 'ai')
  return 'saving the corner'
end

return M