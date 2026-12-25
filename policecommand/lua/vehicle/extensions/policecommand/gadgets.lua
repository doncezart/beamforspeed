-- What the police gadgets do to a car: no engine and dying lights (EMP), a wheel that a net has locked and the pull of its
-- strap (grappler). Steering and brakes are never touched, they work like in any car whose engine is off.
-- Runs in any car, also in the player's own. Every effect ends by itself when the game side goes quiet.
-- lib/gadgets.lua decides, gadgetView.lua sends the calls.

local M = {}

local min, max, sqrt, sin, abs = math.min, math.max, math.sqrt, math.sin, math.abs

-- The pull in m/s2 and how long it still counts. In a police car pursuit.lua adds it to its own push, because the game keeps
-- only one push per car. In the suspect's car this file does it itself.
M.pullX, M.pullY, M.pullZ, M.pullLeft = 0, 0, 0, 0
M.police = false

local MOST = 7          -- m/s2, never more than this
local HOLD = 0.15       -- s the ignition is cut for at a time, renewed every frame
local DRAG = 1.2        -- m/s2 it is slowed down without power
local GROW, FADE = 0.7, 0.5 -- s of flickering at the start and at the end

local left, total, clock = 0, 0, 0 -- of the EMP
local saved = {}        -- what the engines were set to
local running           -- the main engine was running before
local push = vec3()

-- worked out by the game in every frame, so nothing has to be put back
local LIGHTS = {'lights', 'lowbeam', 'highbeam', 'lowhighbeam', 'fog', 'brakelights', 'brakelight_signal_L', 'brakelight_signal_R', 'signal_L', 'signal_R', 'hazard',
  'lowhighbeam_signal_L', 'lowhighbeam_signal_R', 'highbeam_wigwag_L', 'highbeam_wigwag_R', 'reverse_wigwag_L', 'reverse_wigwag_R', 'parkinglights'}

local function engines()
  local ok, list = pcall(powertrain.getDevicesByCategory, 'engine') -- combustion, electric, all of them
  return ok and list or {}
end

local function level() return electrics.values.ignitionLevel or 2 end

local function turns(engine) return engine and engine.starterMaxAV and (engine.outputAV1 or 0) > engine.starterMaxAV * 0.8 end

local function remember()
  saved = {}
  for _, e in ipairs(engines()) do
    if e.type == 'combustionEngine' then saved[#saved + 1] = {engine = e, how = 'spark'}
    elseif e.type == 'electricMotor' and e.isAffectedByIgnition and e.setIgnition then saved[#saved + 1] = {engine = e, how = 'key', was = e.ignitionCoef or 1, level = level()}
    elseif e.outputTorqueState then saved[#saved + 1] = {engine = e, how = 'torque', was = e.outputTorqueState} end
  end
  local main = powertrain.getDevice('mainEngine')
  running = main and main.type == 'combustionEngine' and turns(main) and (main.ignitionCoef or 0) > 0 or false
end

local function cut()
  for _, s in ipairs(saved) do
    local e = s.engine
    if s.how == 'spark' then
      if (e.ignitionCutTime or 0) < HOLD then e:cutIgnition(HOLD) end
    elseif s.how == 'key' then
      if e.ignitionCoef ~= 0 then e:setIgnition(0) end
    elseif e.outputTorqueState ~= 0 then
      s.was = e.outputTorqueState -- changed in the meantime
      e.outputTorqueState = 0
    end
  end
end

-- everything as it was. Something that broke or was switched off meanwhile stays that way
local function giveBack()
  for _, s in ipairs(saved) do
    local e = s.engine
    if s.how == 'spark' then
      if (e.ignitionCutTime or 0) <= HOLD then e:cutIgnition(0) end
    elseif s.how == 'key' then
      e:setIgnition(level() > 1 and (s.level > 1 and s.was or 1) or 0)
    elseif e.outputTorqueState == 0 and not e.isBroken and not e.isDisabled then e.outputTorqueState = s.was end
  end
  saved = {}
end

local function powerBack()
  if left <= 0 and not saved[1] then return end
  left = 0
  giveBack()
  local main = running and powertrain.getDevice('mainEngine')
  running = false
  -- it died while the car was slow: start it again. The game sets the key back by itself once it runs
  if main and not turns(main) and not main.isDisabled and not main.isBroken and level() == 2 then electrics.setIgnitionLevel(3) end
end

function M.emp(seconds)
  seconds = max(0, min(5, seconds or 2.5))
  if seconds == 0 then return powerBack() end
  if left <= 0 then
    remember()
    clock = 0
  end
  left = max(left, seconds)
  total = clock + left
end

-- ax, ay, az: m/s2 in the directions of the map. police: only keep it, pursuit.lua uses it
function M.pull(ax, ay, az, seconds, police)
  local a = sqrt((ax or 0) ^ 2 + (ay or 0) ^ 2 + (az or 0) ^ 2)
  if a ~= a or a <= 0 or not seconds or seconds <= 0 then
    M.pullX, M.pullY, M.pullZ, M.pullLeft = 0, 0, 0, 0
    return
  end
  local f = a > MOST and MOST / a or 1
  M.pullX, M.pullY, M.pullZ, M.pullLeft, M.police = ax * f, ay * f, (az or 0) * f, min(0.5, seconds), police or false
end

---------------------------------------------------------------------------------------------------
-- The net round a wheel
---------------------------------------------------------------------------------------------------

-- The game asks every wheel in every step of the physics how hard it brakes (wheel.updateBrake). For a wheel with a net on it the
-- answer is: harder than any tyre can turn it, so that one wheel is locked and the car swerves.
-- A locked wheel would also hold back the other one on its axle, most of all with a limited slip or a locked differential. So for as long
-- as the net is on, the differential sends everything the engine gives to the wheel that still turns: the driver can always power out of it.
-- The game's own function still runs, the anti-lock brakes of the others need it.
local WIND = 0.3        -- s until it is wound tight
local netted = {}       -- the wheels it is on: {wheel, before, mine, torque, spring}
local netLeft, netTime, netSide = 0, 0, 0

local opened = {}         -- the differentials that drive only one side for now: {device, own, mine, turns, mine2, tied}

local function drivesOneSide(d, tied)
  local o = {device = d, tied = tied, own = d.torqueUpdate, turns = d.velocityUpdate}
  local lockedOut, freeOut = 'outputTorque' .. tied, 'outputTorque' .. (3 - tied)
  local freeAV = 'outputAV' .. (3 - tied)
  o.mine = function(device, dt)
    o.own(device, dt) -- its friction and losses as always
    local all = device.outputTorque1 + device.outputTorque2 -- the lock only moves it from one side to the other, the sum is what comes in
    device[lockedOut], device[freeOut] = 0, all
  end
  o.mine2 = function(device)
    device.inputAV = device[freeAV] * device.gearRatio
    device.parent[device.parentOutputAVName] = device.inputAV
  end
  o.limit, d.speedLimitCoef = d.speedLimitCoef, 0 -- the difference between the two sides is meant to be big now
  d.torqueUpdate, d.velocityUpdate = o.mine, o.mine2
  opened[#opened + 1] = o
end

local function closeDifferentials()
  for i = #opened, 1, -1 do
    local o = opened[i]
    local d = o.device
    if d.torqueUpdate == o.mine then d.torqueUpdate = o.own end
    if d.velocityUpdate == o.mine2 then d.velocityUpdate = o.turns end
    d.speedLimitCoef, d.diffAngle = o.limit, 0
    opened[i] = nil
  end
end

-- the ones with a locked wheel on one side and none on the other
local function openDifferentials()
  local ok, list = pcall(powertrain.getDevicesByType, 'differential')
  for _, d in ipairs(ok and list or {}) do
    if d.torqueUpdate and d.velocityUpdate and d.parent and not d.isBroken then
      local tied, wheelsOn = {0, 0}, {0, 0}
      for side = 1, 2 do
        for _, w in ipairs(powertrain.getChildWheels(d, side)) do
          wheelsOn[side] = wheelsOn[side] + 1
          for _, n in ipairs(netted) do if n.wheel.name == w.name then tied[side] = tied[side] + 1 end end
        end
      end
      for side = 1, 2 do
        if tied[side] > 0 and tied[side] == wheelsOn[side] and tied[3 - side] == 0 and wheelsOn[3 - side] > 0 then drivesOneSide(d, side) end
      end
    end
  end
end

local function untie(n)
  local w = n.wheel
  if w.updateBrake == n.mine then w.updateBrake = n.before end -- unless the game has put its own back already
  if w.brakePressureDelay then w.brakePressureDelay:set(0) end -- free at once
  if n.spring then n.spring:setBrakeSpring(n.stiff) end
end

local function freeWheel()
  closeDifferentials()
  for i = #netted, 1, -1 do untie(netted[i]) netted[i] = nil end
  netLeft, netTime, netSide = 0, 0, 0
end

local function tie(w)
  local own = max(w.brakeTorque or 0, w.parkingTorque or 0)
  local n = {wheel = w, before = w.updateBrake, torque = max(8000, 5 * own)}
  n.mine = function(wd, ...)
    local brakes = n.before(wd, ...)
    return max(brakes or 0, n.torque * min(1, netTime / WIND) / max(0.2, wd.brakeThermalEfficiency or 1))
  end
  w.updateBrake = n.mine
  if own < 500 then -- a wheel without brakes: they would be too soft for it
    local ok, wheel = pcall(function() return obj:getWheel(w.wheelID) end)
    if ok and wheel then
      n.spring, n.stiff = wheel, max(own, 1) * (w.brakeSpring or 10)
      wheel:setBrakeSpring(n.torque * 10)
    end
  end
  netted[#netted + 1] = n
end

-- the last wheel on that side that is still on the car, and its twin on the same axle. x: to the left, y: to the back
local function rearWheels(side)
  local list, last = {}, nil
  for _, w in pairs(wheels.wheels) do
    local node = not w.isBroken and w.updateBrake and v.data.nodes[w.node1]
    if node and node.pos.x * side < 0 then
      list[#list + 1] = {w, node.pos.y}
      last = max(last or -1e9, node.pos.y)
    end
  end
  for i = #list, 1, -1 do if list[i][2] < last - 0.3 then table.remove(list, i) end end
  return list
end

-- side: -1 left, 1 right. The game side calls it again and again; without that the wheel is free after so many seconds
function M.net(side, seconds)
  if not seconds or seconds ~= seconds or seconds <= 0 or (side ~= 1 and side ~= -1) then return freeWheel() end
  if side ~= netSide then
    freeWheel()
    for _, e in ipairs(rearWheels(side)) do tie(e[1]) end
    if not netted[1] then return end
    local ok, err = pcall(openDifferentials)
    if not ok then closeDifferentials() log('E', 'policecommand_gadgets', 'The differentials: ' .. tostring(err)) end
    netSide = side
  end
  netLeft = min(1, seconds)
end

local function updateNet(dt)
  netLeft, netTime = netLeft - dt, netTime + dt
  if netLeft <= 0 then return freeWheel() end
  for i = #netted, 1, -1 do
    local n = netted[i]
    if n.wheel.isBroken then -- the wheel came off
      untie(n)
      table.remove(netted, i)
      closeDifferentials()
    elseif n.wheel.updateBrake ~= n.mine then n.before, n.wheel.updateBrake = n.wheel.updateBrake, n.mine end -- a setting was changed
  end
  for _, o in ipairs(opened) do -- the driver switched the differential
    local d = o.device
    if d.isBroken then closeDifferentials() break end
    if d.torqueUpdate ~= o.mine then o.own, d.torqueUpdate = d.torqueUpdate, o.mine end
    if d.velocityUpdate ~= o.mine2 then o.turns, d.velocityUpdate = d.velocityUpdate, o.mine2 end
  end
end

---------------------------------------------------------------------------------------------------
-- What the suspect leaves behind it: oil on the tyres, and smoke
---------------------------------------------------------------------------------------------------

local oily, oilLeft = {}, 0    -- tread nodes and what their grip was: {node, grip, sliding}
local smokeLeft, smokeWait, tail = 0, 0, nil

local function wipe()
  for i = #oily, 1, -1 do local n = oily[i] obj:setNodeFrictionSlidingCoefs(n[1], n[2], n[3]) oily[i] = nil end
  oilLeft = 0
end

-- grip: what is left of it, 0..1
function M.oil(seconds, grip)
  if not seconds or seconds <= 0 then return wipe() end
  oilLeft = max(oilLeft, min(4, seconds))
  if oily[1] then return end
  grip = max(0.1, min(1, grip or 0.25))
  for _, w in pairs(wheels.wheels) do
    local flat = w.isTireDeflated and 0.6 or 1 -- the game takes that off a flat tyre
    for _, id in pairs(w.treadNodes or w.nodes or {}) do
      local node = v.data.nodes[id]
      if node and node.frictionCoef then
        local g, s = node.frictionCoef * flat, (node.slidingFrictionCoef or node.frictionCoef) * flat
        oily[#oily + 1] = {id, g, s}
        obj:setNodeFrictionSlidingCoefs(id, g * grip, s * grip)
      end
    end
  end
end

-- white smoke out of the back for so many seconds. The game's own thick steam: every puff lives about five seconds
function M.smoke(seconds) smokeLeft, smokeWait = max(0, min(6, seconds or 2)), 0 end

local function puff(dt)
  smokeLeft, smokeWait = smokeLeft - dt, smokeWait - dt
  if smokeWait > 0 then return end
  smokeWait = 0.03
  if not tail then -- the two nodes furthest back near the middle, and one in front of them for the direction
    local a, b, front
    for _, n in pairs(v.data.nodes) do
      if n.pos and abs(n.pos.x) < 0.75 and n.pos.z < 1 then
        if not a or n.pos.y > a.pos.y then a, b = n, a elseif not b or n.pos.y > b.pos.y then b = n end
        if not front or n.pos.y < front.pos.y then front = n end
      end
    end
    tail = a and front and {a.cid, (b or a).cid, front.cid} or {}
  end
  if tail[1] then
    obj:addParticleByNodesRelative(tail[1], tail[3], -2 - math.random() * 3, 24, 0.6, 2)
    obj:addParticleByNodesRelative(tail[2], tail[3], -1 - math.random() * 3, 24, 0.9, 2)
  end
end

function M.stop()
  freeWheel()
  wipe()
  smokeLeft = 0
  M.pullX, M.pullY, M.pullZ, M.pullLeft = 0, 0, 0, 0
  powerBack()
end

-- on and off at random, more dark than light near the middle
local function dark()
  local shine = 0
  if clock < GROW then shine = 1 - clock / GROW elseif left < FADE then shine = 1 - left / FADE end
  return math.random() > shine * 0.8
end

local blink, isDark = 0, false
local function updateGFX(dt)
  if dt <= 0 then return end
  if netLeft > 0 then updateNet(dt) end
  if oilLeft > 0 then oilLeft = oilLeft - dt if oilLeft <= 0 then wipe() end end
  if smokeLeft > 0 then puff(dt) end
  if left <= 0 and M.pullLeft <= 0 then return end
  local x, y, z = 0, 0, 0
  if M.pullLeft > 0 then
    if not M.police then x, y, z = M.pullX, M.pullY, M.pullZ end
    M.pullLeft = M.pullLeft - dt
    if M.pullLeft <= 0 then M.pullX, M.pullY, M.pullZ, M.pullLeft = 0, 0, 0, 0 end
  end
  if left > 0 then
    clock, left, blink = clock + dt, left - dt, blink - dt
    if left <= 0 then powerBack()
    else
      cut()
      if blink <= 0 then blink, isDark = 0.03 + math.random() * 0.06, dark() end
      if isDark then
        local values = electrics.values
        for _, name in ipairs(LIGHTS) do if values[name] then values[name] = 0 end end
      end
      local vx, vy = obj:getVelocityXYZ()
      local speed = sqrt(vx * vx + vy * vy)
      if speed > 3 and not M.police then x, y = x - vx / speed * DRAG, y - vy / speed * DRAG end
    end
  end
  if x ~= 0 or y ~= 0 or z ~= 0 then
    push:set(x, y, z)
    thrusters.applyAccel(push, max(0.03, dt * 1.5)) -- one push per car, renewed every frame
  end
end

M.updateGFX = updateGFX
M.state = function() return {power = left <= 0, left = max(0, left), total = total, net = netLeft > 0 and netSide or nil} end
-- the game puts the engines right after this, but only what it knows about
M.onReset = function()
  freeWheel()
  wipe()
  smokeLeft = 0
  M.pullX, M.pullY, M.pullZ, M.pullLeft = 0, 0, 0, 0
  running = false -- it starts them itself
  powerBack()
end
M.onExtensionUnloaded = M.stop

return M
