-- What a car driven by this mod can see and feel: its own pose, solid things around it, the grip and the ground under it.
-- Used by the police driver and by the suspect's way out of trouble.

local M = {}

local min, max, abs = math.min, math.max, math.abs
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local ego = {}
local grip = 0.8
local front, nose, up, right = vec3(), vec3(), vec3(), vec3()
local origin, start, dir, probe = vec3(), vec3(), vec3(), vec3()
local UP = vec3(0, 0, 1)

-- reads the car's pose; call this first in every frame
function M.update(dt)
  front:set(obj:getFrontPositionXYZ())
  nose:set(obj:getDirectionVectorXYZ())
  up:set(obj:getDirectionVectorUpXYZ())
  right:setCross(nose, up)
  right:normalize()
  front.z = max(front.z - 1, obj:getSurfaceHeightBelow(front))
  local flat = max(0.01, math.sqrt(nose.x * nose.x + nose.y * nose.y))
  ego.x, ego.y, ego.dx, ego.dy = front.x, front.y, nose.x / flat, nose.y / flat
  ego.width = ego.width or obj:getInitialWidth()
  ego.length = ego.length or obj:getInitialLength()
  local vx, vy, vz = obj:getVelocityXYZ()
  ego.speed = vx * nose.x + vy * nose.y + vz * nose.z
  ego.side = vx * right.x + vy * right.y + vz * right.z
  ego.climb, ego.nx, ego.ny, ego.nz, ego.level = nose.z, nose.x, nose.y, nose.z, up.z > 0.75
  grip = grip + (obj:getStaticFrictionCoef() - grip) * min(1, dt * 2) -- one wheel on a patch of ice is not an icy road
  ego.grip, ego.rawGrip = max(0.25, min(1, grip)), max(0.25, grip)
  return ego
end

-- Is there something solid on the way, seen from a point on the ground? Two rays: at the height of a guard rail's beam (0.6 m) and lower
-- down (0.35 m). A wall, a pole or a rail stops the upper one; a hill stops the lower one first and the upper one clearly later.
-- (A ray at 0.85 m, as it was before, goes over every guard rail and took it for a hill.)
local base = vec3()
local function solid(from, along, upward, distance)
  base:set(from)
  origin:setAddScaled(base, upward, 0.6)
  local mid = obj:castRayStatic(origin, along, distance)
  origin:setAddScaled(base, upward, 0.35)
  local low = obj:castRayStatic(origin, along, distance)
  if mid >= distance and low >= distance then return distance end
  if mid - low < 0.25 then return min(low, mid) end -- upright, or a beam with nothing under it
  -- Only the low ray hit something: a hill, or a fallen tree, a rock, a low wall. A hill keeps rising, the others are a step.
  local function heightAt(d)
    probe:setAddScaled(base, along, d)
    probe.z = probe.z + 2
    return obj:getSurfaceHeightBelow(probe)
  end
  local before, on, behind = heightAt(low - 0.6), max(heightAt(low + 0.1), heightAt(low + 0.3)), heightAt(low + 2.3)
  local step = on - before
  if step > 0.35 and behind - on < step * 0.6 then return low end
  return distance
end

-- Metres to something solid from the nose, or from the tail when backwards. Angles and side: positive = to the right of the car, also backwards.
-- ground: a drop also counts, so nobody turns round into a ravine. true = 1.5 m deep, or a number for how deep.
function M.ray(side, angle, distance, backwards, ground)
  local c, s = math.cos(angle), math.sin(angle)
  if backwards then c = -c end
  dir:set(nose.x * c + right.x * s, nose.y * c + right.y * s, nose.z * c + right.z * s)
  start:setAddScaled(front, right, side)
  if backwards then start:setAddScaled(start, nose, -ego.length) end
  if ground then
    local deep = ground == true and 1.5 or ground
    for d = 2.5, distance, 2.5 do
      probe:setAddScaled(start, dir, d)
      local z = probe.z
      probe.z = z + 2
      if z - obj:getSurfaceHeightBelow(probe) > deep + d * 0.15 then
        distance = d - 1
        break
      end
    end
  end
  return solid(start, dir, up, distance)
end

-- The ground further on, for somebody who comes from height z. From 4 m above him he could look down onto the deck of a bridge he is about to go under: a road
-- that goes down to it was closed by a wall then, and he pulled off it at full speed (owner's recordings, three times at the same bridge). It is overhead when
-- there is room for a car under it and nothing between him and the ground there. A ramp he is about to climb stops that ray
local over = vec3()
local function groundAt(x, y, z)
  probe:set(x, y, z + 4)
  local h = obj:getSurfaceHeightBelow(probe)
  over:set(x - front.x, y - front.y, 0)
  local down = min(0, nose.z) * over:length() -- a steep road down: the deck may be no higher than he is now
  if h < min(z, front.z + down) + 0.5 then return h end
  probe:set(x, y, min(z, max(front.z + down, h - 3)) + 1)
  local low = obj:getSurfaceHeightBelow(probe)
  if h - low < 2.5 or low < z - 15 then return h end
  origin:set(front.x, front.y, front.z + 1.8)
  over:set(x - front.x, y - front.y, low + 1.8 - origin.z)
  local far = over:length()
  if far < 0.5 then return low end
  over:setScaled(1 / far)
  return obj:castRayStatic(origin, over, far) >= far and low or h
end

-- The same along a piece of the way further on, laid over the ground between two points: it follows bends and hills.
-- Returns metres from the first point to something solid, or nil when that piece is clear.
function M.piece(ax, ay, bx, by)
  local za = groundAt(ax, ay, front.z)
  local zb = groundAt(bx, by, max(za, front.z))
  if math.abs(za - front.z) > 15 or math.abs(zb - za) > 8 then return end -- no ground there, or the top of something tall
  start:set(ax, ay, za)
  dir:set(bx - ax, by - ay, zb - za)
  local distance = dir:length()
  if distance < 0.5 then return end
  dir:setScaled(1 / distance)
  local d = solid(start, dir, UP, distance)
  if d < distance then return d end
end

-- what the wheels stand on, as the game names it, or nil in the air
local names
function M.ground()
  if not names then
    local ok, list = pcall(function() return require('particles').getMaterialsParticlesTable() end)
    names = ok and list or {}
  end
  for _, wheel in pairs(wheels.wheels) do
    for _, id in ipairs({wheel.contactMaterialID1 or -1, wheel.contactMaterialID2 or -1}) do
      if id >= 0 and id ~= 4 and names[id] then return names[id].name end -- 4 is the tyre itself
    end
  end
end

function M.pedals(steering, throttle, brake, parkingbrake)
  input.event('steering', steering, 'FILTER_AI', nil, nil, nil, 'ai')
  input.event('throttle', throttle, 'FILTER_AI', nil, nil, nil, 'ai')
  input.event('brake', brake, 'FILTER_AI', nil, nil, nil, 'ai')
  input.event('parkingbrake', parkingbrake, 'FILTER_AI', nil, nil, nil, 'ai')
end

---------------------------------------------------------------------------------------------------
-- Working the pedals with quick changes between forward and reverse.
-- The arcade gearbox waits until the car has stood still for a while and goes through neutral: over a second for every change.
-- An automatic that is told by hand takes reverse while the car is still rolling out, like a driver in a hurry does it.
---------------------------------------------------------------------------------------------------

local revving, revTime, noRev = false, 0, false -- noRev: that did not work in this car
local direct, gear, since, broken = false, nil, 0, false -- direct: this file picks D and R. broken: that did not work in this car

function M.takeOver()
  revving = false
  local main = controller.mainController
  local ok, box = pcall(powertrain.getDevice, 'gearbox')
  direct = not broken and main ~= nil and main.shiftToGearIndex ~= nil and ok and box ~= nil and box.type == 'automaticGearbox'
  gear, since, ego.quick = nil, 0, direct
  if main then main.setGearboxMode(direct and 'realistic' or 'arcade') end
end

local DRIVE, REVERSE = 2, -1 -- how the game's automatic numbers its lever: -1 R, 0 N, 1 P, 2 D

function M.handBack()
  if direct then
    if gear ~= 1 and (ego.speed or 0) > -2 then controller.mainController.shiftToGearIndex(DRIVE) end
    controller.mainController.setGearboxMode('arcade')
  end
  direct, gear, ego.quick = false, nil, false
  M.pedals(0, 0, 0, 0)
end

-- push: 1 = full throttle forward, -1 = backwards; against the way the car is rolling it brakes
function M.work(steering, push, parkingbrake, dt)
  if not direct then return M.pedals(steering, max(0, push), max(0, -push), parkingbrake) end -- in arcade mode the brake pedal is also reverse
  local speed, want = ego.speed, push > 0 and 1 or push < 0 and -1 or gear or 1
  since = since + dt
  if want ~= gear and speed * want > -1.2 then
    controller.mainController.shiftToGearIndex(want > 0 and DRIVE or REVERSE)
    gear, since = want, 0
  end
  -- does the gearbox do what it is told, and does the engine still run? If not, the arcade gearbox takes over: that one sorts it out by itself
  local e = electrics.values
  if since > 0.5 and gear then
    local shown = tostring(e.gear or '?'):sub(1, 1)
    if (gear < 0) ~= (shown == 'R') or shown == 'N' or shown == 'P' or (e.rpm or 999) < 150 then
      broken, direct, ego.quick = (e.rpm or 999) >= 150, false, false
      controller.mainController.setGearboxMode('arcade')
      return M.pedals(steering, max(0, push), max(0, -push), parkingbrake)
    end
  end
  if want ~= gear or speed * want < -0.3 then M.pedals(steering, 0, math.abs(push), parkingbrake)
  elseif push == 0 then M.pedals(steering, 0, math.abs(speed) < 1 and 0.3 or 0, parkingbrake) -- an automatic creeps
  else M.pedals(steering, math.abs(push), 0, parkingbrake) end
end

-- Waiting for the start: neutral, handbrake on, and the right foot keeps the engine up, a stab at a time. Whoever has to be gone in a
-- moment does not start from idle. Returns false when this car does not do that.
local STAB, HIGH, LOW = 0.55, 0.78, 0.5 -- s from one stab to the next, and between which parts of the red line
function M.rev(dt)
  local main = controller.mainController
  if noRev or not main or not main.shiftToGearIndex then return false end
  local e = electrics.values
  if not revving then
    -- a double clutch that was revved in neutral slips for seconds before it takes hold: such a car starts from idle
    local ok, box = pcall(powertrain.getDevice, 'gearbox')
    if ok and box and box.type == 'dctGearbox' then noRev = true return false end
    revving, revTime = true, 0
    main.setGearboxMode('realistic')
    main.shiftToGearIndex(0)
  end
  revTime = revTime + dt
  local rpm, most = e.rpm or 0, (e.maxrpm or 0) > 1000 and e.maxrpm or 6000
  if revTime > 1.5 and (rpm < 0.25 * most or abs(ego.speed or 0) > 1) then -- it does not rev, or it drives off: never again with this one
    noRev = true
    M.launch()
    return false
  end
  local top = (revTime / STAB) % 1 < 0.6 and HIGH or LOW
  M.pedals(0, clamp((top * most - rpm) / (0.12 * most), 0, 1), 0, 1)
  return true
end

-- into gear, the engine is up already
function M.launch()
  if not revving then return end
  revving = false
  local main = controller.mainController
  local ok, box = pcall(powertrain.getDevice, 'gearbox')
  if ok and box and box.type == 'automaticGearbox' then main.shiftToGearIndex(2) end
  main.setGearboxMode('arcade')
end

return M
