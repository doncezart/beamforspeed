-- Runs inside the suspect's car and only reads: pedals, damage and, with the game's AI at the wheel, the route it has
-- planned and the speed it wants. It never touches the controls.

local M = {}

local senses = require('extensions/policecommand/senses')
local pursuit = require('extensions/policecommand/pursuit')
local plans = require('extensions/policecommand/suspectPlan')

local EVERY, ROUTE_EVERY = 0.2, 0.5
local ROUTE_LENGTH, ROUTE_STEP = 260, 9 -- m

local on, timer, routeTimer = false, 0, 0
local brain -- the inside of the game's AI, see suspectPlan.lua

-- How badly the car limps: 0 = drives like new, 1 = goes nowhere. Every damage takes its share of what is left.
local function limping(flat, off, engine, dead)
  if dead then return 1 end
  local good = 0.8 ^ flat * 0.6 ^ off
  if engine and engine.outputTorqueState then good = good * (0.15 + 0.85 * math.max(0, math.min(1, engine.outputTorqueState))) end
  local ok, devices = pcall(powertrain.getDevices)
  for _, device in pairs(ok and devices or {}) do -- drive shafts, gearbox, differentials
    if device.isBroken and device ~= engine then good = good * 0.65 end
  end
  return 1 - good
end
-- the way it wants to go: x, y, z and speed for a point every few metres
local function routeText()
  local route = brain.getCurrentRoute()
  local plan = route and route.plan
  if not plan or not plan[1] then return 'false' end
  local out, length, sinceLast = {}, 0, ROUTE_STEP
  local last, speed, pathidx
  local function add(p, v)
    local d = last and p:distance(last) or 0
    last = last or vec3()
    last:set(p)
    length, sinceLast = length + d, sinceLast + d
    if sinceLast >= ROUTE_STEP then
      sinceLast = 0
      out[#out + 1] = string.format('%.1f,%.1f,%.1f,%.1f', p.x, p.y, p.z, v or -1)
    end
  end
  for i = 1, plan.planCount or #plan do
    local n = plan[i]
    if not n or length > ROUTE_LENGTH then break end
    if n.speed and n.speed >= 0 and n.speed < 200 then speed = n.speed end
    pathidx = n.pathidx or pathidx
    add(n.pos, speed)
  end
  local path, positions = route.path, brain.getMapData() and brain.getMapData().positions
  if path and positions and pathidx then -- further on only the road is known, not the speed
    for i = pathidx + 1, #path do
      if length > ROUTE_LENGTH or not positions[path[i]] then break end
      add(positions[path[i]])
    end
  end
  return string.format('{length=%.0f,want=%.2f,points={%s}}', length, math.min(plan.targetSpeed or -1, 200), table.concat(out, ','))
end

local function updateGFX(dt)
  if not on or dt <= 0 then return end
  timer, routeTimer = timer - dt, routeTimer - dt
  if timer > 0 then return end
  timer = EVERY
  local e = electrics.values
  local flat, off = 0, 0
  for _, wheel in pairs(wheels.wheels) do
    if wheel.isBroken then off = off + 1 elseif wheel.isTireDeflated then flat = flat + 1 end
  end
  local engine = powertrain.getDevice('mainEngine')
  local dead = engine and (engine.isBroken or engine.isDisabled) or false
  local mode = ai.mode or 'disabled'
  local route = 'nil' -- nil: no news, false: it has no route
  if mode ~= 'disabled' and routeTimer <= 0 then
    routeTimer = ROUTE_EVERY
    brain = brain or plans.brain()
    if brain then
      local ok, text = pcall(routeText)
      if ok then route = text end
    end
  end
  local nose, vx, vy, vz = obj:getDirectionVector(), obj:getVelocityXYZ()
  obj:queueGameEngineLua(string.format(
    'if policecommand_boxTest then policecommand_boxTest.telemetry(%d,{throttle=%.2f,brake=%.2f,steer=%.2f,hand=%.2f,gear=%q,rpm=%.0f,maxRpm=%.0f,speed=%.2f,wheelSpeed=%.2f,flat=%d,wheelsOff=%d,engineDead=%s,ai=%q,target=%d,knows=%s,ground=%q,grip=%.2f,limp=%.2f},%s) end',
    objectId, e.throttle or 0, e.brake or 0, e.steering_input or 0, e.parkingbrake or 0, tostring(e.gear or '?'), e.rpm or 0, e.maxrpm or 0,
    vx * nose.x + vy * nose.y + vz * nose.z, e.wheelspeed or 0, flat, off, tostring(dead), mode, ai.targetObjectID or -1, tostring(brain ~= nil), senses.ground() or '', obj:getStaticFrictionCoef(), limping(flat, off, engine, dead), route))
end

M.start = function()
  on, timer, routeTimer = true, 0, 0
  local ok, power, weight = pcall(pursuit.strength) -- the police bring cars that can keep up with this one
  if ok then obj:queueGameEngineLua(string.format('if policecommand_boxTest then policecommand_boxTest.strength(%d,%.0f,%.0f) end', objectId, power, weight)) end
end
M.stop = function() on = false end
M.updateGFX = updateGFX

return M
