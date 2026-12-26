-- The living city of Beam for Speed: everybody else on the roads. They are all made once, behind the loading screen, and stay on the map
-- until the mode ends. Far from the player somebody is only a place on a road (lib/trafficcrowd.lua). From 830 m on they have a copy:
-- a rigid shape without physics that is moved along the road and costs next to nothing (lib/trafficcopy.lua). Only the few somebody could
-- touch are real cars. One mind drives them all (lib/trafficmind.lua). This file does what needs the game.
-- Nothing appears or vanishes within 700 m of the player. A line in the log says once a minute how near it was.
--
-- M.start(o): all optional. cars = how many real cars are made for ordinary people, 0 to 16 (12). Two or three of them are always to spare.
--   copies = how many copies there may be around the player, 0 to 200 (165, 0 = off). racers = so many racers' cars on top of that (4)
--   full = so many of them may be complete street, track and race cars with their liveries, only while enough memory stays free (4). About 0.3 GB each.
--   One of them is made before everything else and takes the place of a small one. Which ones: others at every start
--   screen = true: a loading screen is up, cars are made as fast as the game allows, M.progress() says how far it is
--   patrols = true: M.lend() comes later, wait for it (60 s at most)
--   prepare(), ready(): a black screen of the caller goes up and down. Without a screen cars are only made while the player stands still
-- M.update(dtReal, dtSim, S): S as in dev_tests/INTERFACES.md (traffic.lua, Round G). The rest: "For the others" at the end

local mindLib = require('/lua/ge/extensions/beamforspeed/lib/trafficmind')
local crowdLib = require('/lua/ge/extensions/beamforspeed/lib/trafficcrowd')
local roadLib = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
local routeLib = require('/lua/ge/extensions/beamforspeed/lib/trafficroute')
local copyLib = require('/lua/ge/extensions/beamforspeed/lib/trafficcopy')
local coverLib = require('/lua/ge/extensions/beamforspeed/lib/trafficcover')
local looks = require('/lua/ge/extensions/beamforspeed/lib/eventlooks')

if jit then jit.off(true, true) end -- a steady cost: this much branching makes the compiler start over and over (measured: 0.4 ms per frame like this, 2 ms with it)
local M = {}
local logTag = 'beamforspeed'
local sqrt, abs, min, max, floor, random = math.sqrt, math.abs, math.min, math.max, math.floor, math.random
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
local clock = os.clockhp or os.clock

local PAINTS = {{0.85, 0.85, 0.85, 5}, {0.02, 0.02, 0.02, 4}, {0.35, 0.36, 0.38, 4}, {0.6, 0.62, 0.64, 4}, {0.05, 0.12, 0.35, 3}, {0.45, 0.03, 0.03, 2},
  {0.1, 0.2, 0.12, 1}, {0.55, 0.47, 0.33, 1}, {0.16, 0.3, 0.45, 1}, {0.4, 0.2, 0.06, 0.5}} -- red, green, blue, how common
local BRIGHT = {{0.95, 0.35, 0.02, 1}, {0.98, 0.8, 0.02, 1}, {0.15, 0.8, 0.1, 1}, {0.02, 0.3, 0.95, 1}, {0.85, 0.02, 0.05, 1}, {0.55, 0.05, 0.75, 1}, {0.02, 0.75, 0.8, 1}, {0.95, 0.1, 0.5, 0.5}}
local FINISH = copyLib.FINISH
local COPIES = 130        -- around the player, if nobody says otherwise
local COMMAND = 0.1       -- s between two orders to a car
local GAS = 'ai.setAggression(0.55)' -- how quickly the game's driver presses the gas: as it comes it takes 3 s for half of it, and loses speed after every lift
local CLEAN = 20          -- damage up to which a body is good enough for the next driver
local STAY = 5            -- s: a real car stays real at least that long
local STAY_URGENT = 1     -- s: the same when somebody else needs it now
local URGENT = 4          -- s until somebody could touch it: then several change at once
local SOON = 0.35         -- s: a car that would touch somebody that soon does not turn real any more
local JUMP = 15           -- m in one frame: the player was put somewhere else
local CUT = 0.5            -- m a real car may cut a corner
local TIGHT = 8           -- m: who stands in the way after a reset where the player is. Everybody else stays, the street does not empty itself
local NEW_FAR = 150       -- m: from such a jump on everything around is filled up again at once
local REAL_WITHIN = 13    -- see urgency() in lib/trafficcrowd.lua: about 150 m
local WORN = 60           -- damage from which on a car is set back to new before somebody else drives it
local WRECKED = 1200
local WRECK_GOES = 400    -- m: from here on a wreck is gone, and its driver has a new car somewhere else
local LEAVE_UNSEEN = 200  -- m: wrecks, M.vanish() and M.clear() take somebody away from here on when the player cannot see it
local PATIENCE = 165      -- s: the screen never stays longer than that because of us
local ROUTE_STEPS = 300   -- pieces of road looked at per frame when somebody looks for a way
local FROM_POLICE, FROM_KEPT, FROM_THINGS = 70, 45, 18 -- m: nobody is put closer to them than this

local on, phase = false, 'off'
local opt = {}
local net, mind, crowd
local bodies = {}         -- the real cars: {id, model, driver, out, up, front, right, length, width, lent, car, foreign, ...}
local byId = {}
local models = {}         -- see lib/trafficcopy.lua, and: {role, stock = real cars, out = drivers around the player who have it, size, ratio}
local lentModels = {}     -- of police cars, by their kind
local taken = {}          -- cars somebody else drives for a while: id -> {body, driver}
local jobs, screen, screenTime = {}, false, 0
local waitLend = 0
local copiesOn, whyNoCopies = false, 'off'
local night, nightIn = false, 0
local listeners = {}
local S = {me = nil, chase = false, things = {}}
local known, others, none, carPool = {}, {}, {}, {}
local meCopy = {}
local ranked, carList, nearList = {}, {}, {}
local searches, leavers = {}, {}
local lookIn, swapIn, crashIn, slowIn, redIn, rays = 0, 0, 0, 0, 0, 0
local cost = 0
local failed = {}
local was = {}            -- where the player was in the last frame
local freshFor = 0
local counts = {removed = 0, ghosts = 0, swapped = 0, disguised = 0}
local turnedReal = {n = 0, sum = 0, away = 0, back = 0} -- in this minute: how far away copies became real cars, and why no further
local props = {n = 0, placed = 0, list = {}} -- parked cars that are only scenery
local patrol = {lookIn = 0, next = 0, here = false, tries = 0} -- when the next one may come near
local seen = {minute = 60, came = nil, went = nil} -- how near somebody appeared or vanished in this minute
local red = {}

local F, U, R, P, V = vec3(), vec3(), vec3(), vec3(), vec3()
local rot = quat(0, 0, 0, 1)
local eye, look, wide = vec3(), vec3(0, 1, 0), 0.5
local HALF_TURN = quat(0, 0, 1, 0) -- cars look the other way than their rotation says

local function trouble(what, err)
  if not failed[what] then log('E', logTag, 'Traffic, ' .. what .. ': ' .. tostring(err)) end
  failed[what] = tostring(err)
end
local function try(what, fn, ...)
  local ok, a, b = pcall(fn, ...)
  if not ok then trouble(what, a) return nil end
  return a, b
end
local function command(body, text)
  local veh = getObjectByID(body.id)
  if veh then veh:queueLuaCommand(text) end
end
local function far2(d) return (d.x - S.me.x) ^ 2 + (d.y - S.me.y) ^ 2 end -- from the player, squared

---------------------------------------------------------------------------------------------------
-- What the player can see
---------------------------------------------------------------------------------------------------

local function readCamera()
  local p, f = core_camera.getPosition(), core_camera.getForward()
  eye:set(p.x, p.y, p.z)
  local len = sqrt(f.x * f.x + f.y * f.y)
  if len > 0.05 then look:set(f.x / len, f.y / len, 0) end
  local fov = core_camera.getFovDeg and core_camera.getFovDeg() or 65
  wide = math.cos(min(1.5, math.atan(math.tan(math.rad(min(fov, 120)) / 2) * 1.9) + 0.1))
  if len < 0.5 then wide = -1 end -- from above
  rays = 0
end

local function inPicture(x, y)
  local rx, ry = x - eye.x, y - eye.y
  local dist = sqrt(rx * rx + ry * ry)
  return dist < 35 or (rx * look.x + ry * look.y) / dist > wide - min(0.3, 4 / dist)
end

local function look1(x, y, z) -- one look at one point
  local dx, dy, dz = x - eye.x, y - eye.y, z - eye.z
  local dist = sqrt(dx * dx + dy * dy + dz * dz)
  if dist < 35 then return true end
  rays = rays + 1
  if rays > 8 then return true end -- not known: then it counts as seen
  V:set(dx / dist, dy / dist, dz / dist)
  return castRayStatic(eye, V, dist) >= dist - 2
end

S.cover = coverLib.new(function(ax, ay, az, bx, by, bz) -- what stands behind buildings is not drawn. Its looks are counted by itself
  local dx, dy, dz = bx - ax, by - ay, bz - az
  local dist = sqrt(dx * dx + dy * dy + dz * dz)
  P:set(ax, ay, az)
  V:set(dx / dist, dy / dist, dz / dist)
  return castRayStatic(P, V, dist) >= dist - 2
end, inPicture)

-- the roof and both ends: one corner behind a house is not hidden. A tree trunk hides nothing for long, so this alone never lets
-- somebody appear or vanish nearby
local function sees(x, y, z, hx, hy)
  if screen or not inPicture(x, y) then return false end
  if look1(x, y, z + 1.5) then return true end
  if not hx then return false end
  return look1(x + hx * 2.3, y + hy * 2.3, z + 0.9) or look1(x - hx * 2.3, y - hy * 2.3, z + 0.9)
end

local function ground(x, y, z)
  P:set(x, y, z + 2)
  local h = be:getSurfaceHeightBelow(P)
  return h and abs(h - z) < 2 and h or z
end

local function changed(what, how, x, y) -- somebody has appeared or vanished: how near?
  if screen or S.fresh or not S.me then return end
  local d = sqrt((x - S.me.x) ^ 2 + (y - S.me.y) ^ 2)
  if not seen[what] or d < seen[what] then seen[what], seen[what .. 'How'] = d, how end
end

---------------------------------------------------------------------------------------------------
-- Real cars
---------------------------------------------------------------------------------------------------

local function paint(veh, color)
  local c = ColorF(color[1], color[2], color[3], 1):asLinear4F()
  veh.color, veh.colorPalette0, veh.colorPalette1 = c, c, c
  local p = {baseColor = {color[1], color[2], color[3], 1}, metallic = FINISH.metallic, roughness = FINISH.roughness, clearcoat = FINISH.clearcoat, clearcoatRoughness = FINISH.clearcoatRoughness}
  veh:setMetallicPaintData({p, p, p})
end

local function newPaint(d)
  local list, sum = d.role == 'racer' and BRIGHT or PAINTS, 0
  for _, p in ipairs(list) do sum = sum + p[4] end
  local at = random() * sum
  d.paint = list[1]
  for _, p in ipairs(list) do
    at = at - p[4]
    if at <= 0 then d.paint = p break end
  end
  d.color = copyLib.color(d.paint)
end

-- the same for a car that is asleep or driving: from its box
local function estimate(body, veh)
  local p, f, u = veh:getPosition(), veh:getDirectionVector(), veh:getDirectionVectorUp()
  local r = f:cross(u)
  local cx, cy, cz = be:getObjectOOBBCenterXYZ(body.id)
  local ax, ay, az = be:getObjectOOBBHalfAxisXYZ(body.id, 2)
  local dx, dy, dz = cx - p.x, cy - p.y, cz - p.z
  body.front = clamp(dx * f.x + dy * f.y + dz * f.z, -6, 6)
  body.right = clamp(dx * r.x + dy * r.y + dz * r.z, -1, 1)
  local up = max(abs(ax * u.x + ay * u.y + az * u.z), 0.3) -- half its height, whichever axis this is
  for i = 0, 1 do
    local bx, by, bz = be:getObjectOOBBHalfAxisXYZ(body.id, i)
    up = max(up, abs(bx * u.x + by * u.y + bz * u.z))
  end
  body.up = clamp(up - (dx * u.x + dy * u.y + dz * u.z), -0.5, 2)
  body.length, body.width = veh:getInitialLength(), veh:getInitialWidth()
end

-- where its reference point is compared to the ground under its middle. The car has to stand still on the road
local function measure(body, veh)
  local p, f, u = veh:getPosition(), veh:getDirectionVector(), veh:getDirectionVectorUp()
  local r = f:cross(u)
  local cx, cy, cz = be:getObjectOOBBCenterXYZ(body.id)
  local dx, dy, dz = cx - p.x, cy - p.y, cz - p.z
  body.front = clamp(dx * f.x + dy * f.y + dz * f.z, -4, 4)
  body.right = clamp(dx * r.x + dy * r.y + dz * r.z, -1, 1)
  body.up = clamp(p.z - ground(p.x, p.y, p.z), -0.5, 1.6)
  body.length, body.width = veh:getInitialLength(), veh:getInitialWidth()
  body.measured = true
end

local function basis(hx, hy, slope)
  F:set(hx, hy, slope) F:normalize()
  R:set(hy, -hx, 0)
  U:set(R.y * F.z - R.z * F.y, R.z * F.x - R.x * F.z, R.x * F.y - R.y * F.x) U:normalize()
end

-- puts a car on the road: the place is the ground under its middle, slope = metres up per metre
local function put(body, veh, x, y, z, hx, hy, slope, v)
  basis(hx, hy, slope)
  P:set(x + U.x * body.up - F.x * body.front - R.x * body.right, y + U.y * body.up - F.y * body.front - R.y * body.right, z + U.z * body.up - F.z * body.front + 0.02)
  local px, py, pz = P.x, P.y, P.z
  rot:setFromDir(F, U)
  local want = HALF_TURN * rot
  local node = veh:getRefNodeId()
  if body.worn then -- back to new, the way the game's checkpoints do it
    body.worn = nil
    veh:resetBrokenFlexMesh()
    veh:setPositionRotation(px, py, pz, want.x, want.y, want.z, want.w)
    return -- it gets its speed in drive()
  end
  local turn = quat(veh:getClusterRotationSlow(node)):inversed() * want
  veh:setClusterPosRelRot(node, px, py, pz, turn.x, turn.y, turn.z, turn.w)
  veh:applyClusterVelocityScaleAdd(node, 0, F.x * v, F.y * v, F.z * v)
end

local riding = {} -- copies on real cars that do not show their own body yet: {body, copy, time}

local function giveBackCopy(copy) -- nobody needs it now
  copyLib.show(copy, false)
  table.insert(copy.model.free[copy.which], copy)
end

local function stopRiding(body)
  for i = #riding, 1, -1 do
    local r = riding[i]
    if r.body == body then
      giveBackCopy(r.copy)
      table.remove(riding, i)
    end
  end
  body.hidden, body.disguise, body.veiled = nil, nil, nil
end
local function takeOff(body) -- the copy that rides on it, for its driver
  for i = #riding, 1, -1 do
    if riding[i].body == body then return table.remove(riding, i).copy end
  end
end

local function rest(body) -- off the road, it waits for the next driver
  local veh = getObjectByID(body.id)
  if veh then -- first it is gone, then its own body counts again: it may be another model than its copy
    veh.playerUsable = false
    veh:setActive(0)
    if body.hidden then veh:setMeshAlpha(1, '') end
  end
  stopRiding(body)
  body.out, body.driver, body.was, body.busy, body.claimed = false, nil, nil, nil, nil
end

local function forget(body) -- it is not ours any more: somebody else drives it, or it is gone
  byId[body.id] = nil
  for i, b in ipairs(bodies) do if b == body then table.remove(bodies, i) break end end
end

local function lookOf(d) -- somebody who stands there for a reason
  local l = d.look or {}
  if l.hood or l.flat then d.body.worn = true end -- the next driver gets it as new
  return looks.stand() .. ' ' .. looks.all(l)
end

local function wake(d, body, x, y, z, hx, hy, slope)
  local veh = getObjectByID(body.id)
  if not veh then forget(body) return false end
  if d.copy then veh:setMeshAlpha(0, '') end -- before it is there at all
  veh:setActive(1)
  put(body, veh, x, y, z, hx, hy, slope, d.v)
  if not body.lent and not body.foreign and not body.model.own then paint(veh, d.paint) end
  body.out, body.driver, body.since, body.damage, body.hold, body.orderIn = true, d, 0, nil, 0.6, 0
  body.hazard, body.horn, body.lit, body.hurt, body.wish, body.ref = nil, nil, nil, nil, d.v, d.v
  d.body, d.real, d.length, d.width, d.unseen = body, true, body.length, body.width, nil
  if d.mode == 'park' then veh:queueLuaCommand(lookOf(d))
  else
    veh:queueLuaCommand(string.format('input.event("parkingbrake", 0, FILTER_DIRECT) electrics.horn(false) electrics.set_warn_signal(false) electrics.setLightsState(%d) ai.setMode("disabled") ' .. GAS, night and 1 or 0))
    if body.lent or d.siren then veh:queueLuaCommand(looks.beacon(d.siren and 2 or 0)) end
  end
  return true
end

-- Is there flat, empty ground behind (way = -1) a real car, also beside the road? No wall, pole or tree over its whole width, no step, no ditch
local eyeAt, along_, down_ = vec3(), vec3(), vec3(0, 0, -1)
local function roomToReverse(d, way, metres)
  if d.roomTill and mind.time < d.roomTill then return d.roomIs end
  d.roomTill, d.roomIs = mind.time + 0.25, false
  local hx, hy = d.hx * way, d.hy * way
  local from, half = d.length / 2 - 0.4, d.width / 2 + 0.15
  along_:set(hx, hy, 0)
  for side = -1, 1 do
    local x, y = d.x + hx * from + hy * half * side, d.y + hy * from - hx * half * side
    eyeAt:set(x, y, d.z + 1.6)
    local here = castRayStatic(eyeAt, down_, 4)
    eyeAt:set(x, y, d.z + 1.6 - here + 0.55)
    if castRayStatic(eyeAt, along_, metres + 1) < metres + 0.9 then return false end
    if side ~= 0 then
      eyeAt:set(x + hx * metres, y + hy * metres, d.z + 1.6)
      if abs(castRayStatic(eyeAt, down_, 4) - here) > 0.18 * metres + 0.12 then return false end
    end
  end
  d.roomIs = true
  return true
end

-- The speed to order. The game's own driver knows no "hold it": at the ordered speed it gives no gas at all, and 1 m/s too fast is the full
-- brake. So the order is not "a bit less than now" (then it lost speed for good, or braked hard for a little), but a speed that goes up and
-- down as fast as the driver wants to. The car runs behind it with as much gas or brake as that takes
local function pace(body, d, dt)
  local a = d.a
  local up, down = a >= 0 and 0.6 + a * 0.35 or max(0, 0.5 + a * 0.5), 0.3 - min(0, a) * 0.25
  body.ref = clamp((body.ref or d.v) + a * dt, d.v - down, d.v + up)
  if a <= -4 then return max(0, d.v + a * 0.7) end -- an emergency
  return max(0, body.ref + a * 0.1)
end

local function drive(body, d, dt)
  body.since, body.orderIn = body.since + dt, body.orderIn - dt
  local v = pace(body, d, dt)
  local veh
  if body.hold > 0 then -- wheels and engine start from nothing: it is kept at its speed for a moment
    body.hold = body.hold - dt
    local o = map.objects[body.id]
    local lack = body.wish and o and body.wish - d.v or 0
    if lack > 0.3 and d.mode ~= 'wreck' and d.mode ~= 'park' then
      veh = getObjectByID(body.id)
      local add = min(1.2, lack * 0.35)
      if veh then veh:applyClusterVelocityScaleAdd(veh:getRefNodeId(), 1, d.hx * add, d.hy * add, 0) end
    end
    if body.wish then body.wish = max(0, body.wish + d.a * dt) end
  end
  if d.honk then
    command(body, 'electrics.horn(true)')
    body.horn, d.honk = d.honk, nil
  elseif body.horn then
    body.horn = body.horn - dt
    if body.horn <= 0 then body.horn = nil command(body, 'electrics.horn(false)') end
  end
  if d.mode == 'wreck' and d.rollTill then
    local go, steer = mind:roll(d)
    if go and go > 0 then
      veh = getObjectByID(body.id)
      local lack = go - (d.vf or d.v)
      if veh and lack > 0 then local add = min(0.6, lack) veh:applyClusterVelocityScaleAdd(veh:getRefNodeId(), 1, d.hx * add, d.hy * add, 0) end
      if body.orderIn > 0 then return end
      body.orderIn = COMMAND
      local first = not body.rolls and 'if controller.mainController then controller.mainController.setGearboxMode("realistic") controller.mainController.shiftToGearIndex(0) end ' or '' -- in arcade the gearbox holds a car that stands
      body.rolls = true
      return command(body, first .. string.format('if ai.mode ~= "disabled" then ai.setMode("disabled") end input.event("throttle", 0, "FILTER_AI", nil, nil, nil, "ai") input.event("brake", 0, "FILTER_AI", nil, nil, nil, "ai") input.event("parkingbrake", 0, "FILTER_AI", nil, nil, nil, "ai") input.event("steering", %.2f, "FILTER_AI", nil, nil, nil, "ai")', steer))
    end
  end
  if body.rolls and not (d.mode == 'wreck' and d.rollTill) then
    body.rolls = nil
    command(body, 'if controller.mainController then controller.mainController.setGearboxMode("arcade") end')
  end
  if body.orderIn > 0 or d.mode == 'park' then return end
  body.orderIn = COMMAND
  if d.turnWay and not d.backing then
    local steer, go = mind:turning(d)
    local v = d.vf or 0
    if not steer or go == 0 or go * v < -0.3 then return command(body, mindLib.halt(0.4)) end
    return command(body, string.format('if ai.mode ~= "disabled" then ai.setMode("disabled") end if controller.mainController then controller.mainController.setGearboxMode("arcade") end input.event("parkingbrake", 0, "FILTER_AI", nil, nil, nil, "ai") input.event("steering", %.2f, "FILTER_AI", nil, nil, nil, "ai") input.event("throttle", %.2f, "FILTER_AI", nil, nil, nil, "ai") input.event("brake", %.2f, "FILTER_AI", nil, nil, nil, "ai")',
      steer, go > 0 and clamp((go - v) * 0.5, 0, 0.5) or go < 0 and v < go - 0.7 and 0.4 or 0, go < 0 and v > go and 0.35 or 0))
  end
  if d.backing then -- the game's own AI does not reverse on this kind of order, but it reverses by the brake pedal in the arcade gearbox: so does this
    if not body.backing then
      body.backing = true
      command(body, 'ai.setMode("disabled") if controller.mainController then controller.mainController.setGearboxMode("arcade") end')
    end
    local e = d.e
    local side = d.latWant - d.lat - (d.offLat or 0)
    local ex, ey = roadLib.dir(e, d.s)
    local steer = clamp(2.5 * (d.hx * ey - d.hy * ex + clamp(side * 0.12, -0.3, 0.3)), -1, 1)
    local go = d.a < -0.05 and d.v > -2 and 0.35 or 0
    command(body, string.format('input.event("parkingbrake", %d, "FILTER_AI", nil, nil, nil, "ai") input.event("steering", %.2f, "FILTER_AI", nil, nil, nil, "ai") input.event("throttle", %.2f, "FILTER_AI", nil, nil, nil, "ai") input.event("brake", %.2f, "FILTER_AI", nil, nil, nil, "ai")',
      d.a >= 0 and d.v > -0.3 and 1 or 0, steer, d.a > 0.3 and d.v < -0.3 and 0.3 or 0, go))
    return
  elseif body.backing then
    body.backing = nil
    command(body, 'input.event("parkingbrake", 0, "FILTER_AI", nil, nil, nil, "ai") input.event("brake", 0, "FILTER_AI", nil, nil, nil, "ai")')
  end
  if d.mode == 'wreck' then
    if body.hazard ~= 'wreck' then
      body.hazard = 'wreck'
      command(body, 'electrics.set_warn_signal(true)')
    end
    return command(body, mindLib.halt(0.6))
  end
  veh = veh or getObjectByID(body.id)
  if not veh then return end
  -- He steers for a place on his way further on. In a tight corner the straight line to it leads over the inside of the bend, where the poles stand:
  -- then a nearer one, so that he drives round it
  local far = clamp(d.v * 0.7 + 6, 8, (d.wild or d.rush) and 48 or 28)
  local x, y, z = mind:ahead(d, far)
  for _ = 1, 4 do
    if far < 4.5 then break end
    local mx, my = mind:ahead(d, far * 0.5)
    local rx, ry = x - d.x, y - d.y
    local len = sqrt(rx * rx + ry * ry)
    if len < 1 or abs((mx - d.x) * ry - (my - d.y) * rx) / len < CUT then break end
    far = far * 0.75
    x, y, z = mind:ahead(d, far)
  end
  if d.a <= 0 and d.v < 0.5 then v = 0 end
  body.aimX, body.aimY, body.aimZ, body.aimV = x, y, z, v -- for roadview.lua
  local real = d.vf or d.v
  if v < 0.3 and real < 1.6 or real < -0.5 then -- it shall stand, or it rolls back: the game's AI only looks at how fast it is, not which way, and lets it roll
    if body.hold > 0 then body.wish = nil end
    command(body, mindLib.halt(0.5))
  else
    -- a car that shall go and does not (uphill, a wheel against the kerb) gets more gas. See Mind:pinned() for what comes after that
    local lack = v > 0.5 and real < 0.6
    body.push = lack and min(5, (body.push or 0) + 0.3) or max(0, (body.push or 0) - 0.6)
    veh:queueLuaCommand(string.format('ai.setSlotTrafficTarget(%.2f,%.2f,%.2f,%.2f)', x, y, z, v + body.push))
    body.cannot = lack and body.hold <= 0 and (body.cannot or 0) + COMMAND or 0
    if body.cannot > 3.5 then body.cannot = 0 mind:pinned(d) end
  end
  local hazard, lit = d.hazard and true or false, night
  if hazard ~= (body.hazard or false) then body.hazard = hazard veh:queueLuaCommand(looks.hazards(hazard)) end
  if body.lit == nil then body.lit = lit elseif lit ~= body.lit then body.lit = lit veh:queueLuaCommand('electrics.setLightsState(' .. (lit and 1 or 0) .. ')') end
end

---------------------------------------------------------------------------------------------------
-- Copies
---------------------------------------------------------------------------------------------------

local function noCopies(why)
  if whyNoCopies ~= why then log('W', logTag, 'Traffic: no copies, only real cars. ' .. tostring(why)) end
  copiesOn, whyNoCopies = false, tostring(why)
end

local function giveCopy(d, model)
  local which = night and 'night' or 'day'
  local copy = table.remove(model.free[which]) or try('making a copy', copyLib.make, model, which)
  if not copy then return false end
  copyLib.paint(copy, d.color)
  d.copy, d.model, d.drawn = copy, model, nil
  return true
end

local function takeCopy(d)
  if not d.copy then return end
  giveBackCopy(d.copy)
  d.copy = nil
end

local function height(d) -- the road under a copy, from two looks at the ground: one behind it, one ahead
  if d.mode == 'park' then return d.z, d.tilt or 0 end
  if not d.h1 or d.odo > d.o1 then
    local x, y, z = mind:ahead(d, d.h1 and 5 or 0)
    d.h0, d.o0 = d.h1 or ground(x, y, z), d.o1 or d.odo
    if not d.h1 then x, y, z = mind:ahead(d, 5) end
    d.h1, d.o1 = ground(x, y, z), max(d.odo, d.o1 or d.odo) + 5
  end
  local t = clamp((d.odo - d.o0) / max(0.1, d.o1 - d.o0), 0, 1)
  return d.h0 + (d.h1 - d.h0) * t, clamp((d.h1 - d.h0) / max(1, d.o1 - d.o0), -0.4, 0.4)
end

local function place(copy, x, y, z, hx, hy, slope)
  basis(hx, hy, slope)
  rot:setFromDir(F, U)
  copy.obj:setPosRot(x, y, z, rot.x, rot.y, rot.z, rot.w)
  copyLib.show(copy, true)
end

local function draw(d, dt)
  local copy = d.copy
  local r2 = (d.x - eye.x) ^ 2 + (d.y - eye.y) ^ 2
  local seenNow = r2 < 10000 or inPicture(d.x, d.y)
  if seenNow and r2 < 400 * 400 then d.seenAt = mind.time end
  local most = max(1, floor(3 / max(0.01, d.v * dt))) -- never more than 3 m at once
  d.every = min(most, seenNow and (r2 > 550 * 550 and 2 or 1) or 4) -- nobody looks: four times less often is enough
  if d.covered and d.coverOf == copy and d.visible then -- behind a house, see trafficcover.lua. It is still there for everybody else
    if copy.shown then copyLib.show(copy, false) end
    d.h1, d.slope, d.every = nil, nil, min(d.every, 2)
    return
  end
  if copy.shown and d.drawn == d.odo then return end -- it has not moved
  if not copy.shown and not d.visible then changed('came', 'copy', d.x, d.y) end
  d.visible = true
  local z, slope = height(d)
  d.coverZ = z
  d.slope = (d.slope or slope) + (slope - (d.slope or slope)) * min(1, dt * 6 * (d.every or 1))
  d.drawn = d.odo
  place(copy, d.x, d.y, z, d.hx, d.hy, d.slope)
end

local ride
do
local SHOW, SHOW_FRAMES = 0.25, 8 -- s and frames until a new real car shows its own body. Until then the copy rides on it
local OPEN = 60            -- m: nearer than this nobody sees a copy change into its body. It drives, stops and can be hit like the real car it is, but it keeps its look
local PATCHY = 1.5        -- s: a body that is still not complete then never shows itself, the copy stays on it
-- is all of it where it belongs? Its box says so: a body that is not put together yet, or has lost a wheel on the way, has another middle or size
local function complete(b, x, y, z)
  local o = map.objects[b.id]
  if not o or (o.damage or 0) > WORN then return false end
  b.whole = o.damage or 0
  local cx, cy, cz = be:getObjectOOBBCenterXYZ(b.id)
  if not cx then return false end
  local dx, dy = cx - x, cy - y
  return abs(dx * F.x + dy * F.y + (cz - z) * F.z - b.front) < 0.5 and abs(dx * R.x + dy * R.y + (cz - z) * R.z - b.right) < 0.4
end

local function directions(veh)
  if veh.getDirectionVectorXYZ then
    F:set(veh:getDirectionVectorXYZ()) U:set(veh:getDirectionVectorUpXYZ())
  else F:set(veh:getDirectionVector()) U:set(veh:getDirectionVectorUp()) end
  R:set(F.y * U.z - F.z * U.y, F.z * U.x - F.x * U.z, F.x * U.y - F.y * U.x)
end

-- A car that has just turned real: its copy stays on it until its own body is there and complete. body.disguise: a body of another model, or one
-- that is not complete: the copy stays on it for good. body.veiled: its own body is complete, but the player would see the change close up. So it
-- waits until they look elsewhere, are further away, or something hits it: then the dents count more. So nobody ever turns into another car in front of the player
local function mayShow(b)
  local d, o = b.driver, map.objects[b.id]
  if not d or not d.x or byId[b.id] ~= b or taken[b.id] or not copiesOn then return true end
  return far2(d) > OPEN * OPEN or not inPicture(d.x, d.y) or o and (o.damage or 0) > b.whole + 5
end

function ride(dt)
  for i = #riding, 1, -1 do
    local r = riding[i]
    local b = r.body
    local veh, x, y, z = getObjectByID(b.id), be:getObjectPositionXYZ(b.id)
    if not veh or not x or r.open or r.frames > 2 and not veh:getActive() then
      giveBackCopy(r.copy)
      b.hidden, b.disguise, b.veiled = nil, nil, nil
      table.remove(riding, i)
    else
      r.time, r.frames = r.time + dt, r.frames + 1
      if r.frames > 2 and r.time > 0.03 then directions(veh) else basis(r.x, r.y, r.slope) end
      local px, py, pz = x + F.x * b.front + R.x * b.right - U.x * b.up, y + F.y * b.front + R.y * b.right - U.y * b.up, z + F.z * b.front + R.z * b.right - U.z * b.up
      if not b.disguise and r.time > SHOW and r.frames >= SHOW_FRAMES then
        if b.veiled or complete(b, x, y, z) then
          if mayShow(b) then -- both for one frame, so that nothing blinks
            veh:setMeshAlpha(1, '')
            r.open = true
            local d = b.driver
            if d and d.x and far2(d) < 2500 and inPicture(d.x, d.y) then turnedReal.shown = (turnedReal.shown or 0) + 1 end
          elseif not b.veiled then b.veiled, turnedReal.veiled = true, (turnedReal.veiled or 0) + 1 end
        elseif r.time > PATCHY then
          b.disguise, b.worn = true, true
          turnedReal.patchy = (turnedReal.patchy or 0) + 1
        end
      elseif r.time < SHOW then veh:setMeshAlpha(0, '') end -- a reset may have made it visible again
      rot:setFromDir(F, U)
      r.copy.obj:setPosRot(px, py, pz, rot.x, rot.y, rot.z, rot.w)
      copyLib.show(r.copy, true)
      if (b.disguise or b.veiled) and night ~= (r.copy.which == 'night') then -- dusk and dawn
        local model, which = r.copy.model, night and 'night' or 'day'
        local other = table.remove(model.free[which]) or try('making a copy', copyLib.make, model, which)
        if other then
          copyLib.paint(other, r.copy.color or '1 1 1 1')
          giveBackCopy(r.copy)
          r.copy = other
          other.obj:setPosRot(px, py, pz, rot.x, rot.y, rot.z, rot.w)
          copyLib.show(other, true)
        end
      end
    end
  end
end
end

---------------------------------------------------------------------------------------------------
-- Copy to real car and back
---------------------------------------------------------------------------------------------------

local function idle(b) return not b.out and not b.busy and not b.waiting and not b.foreign end
local function freeBody(model) -- one that is as new if there is one. model: nil = any ordinary one
  local worn
  for _, b in ipairs(bodies) do
    if idle(b) and (b.model == model or not model and b.model.role == 'civil') then
      if not b.worn then return b end
      worn = worn or b
    end
  end
  return worn
end
-- any police car. Those kept for somebody who stands at an accident only when there is no other
local function freePolice(mayBeKept)
  local kept
  for _, b in ipairs(bodies) do
    if b.lent and b.measured and idle(b) then
      if not b.keptFor or crowd.all[b.keptFor.key] ~= b.keptFor then return b end
      if not b.keptFor.real then kept = kept or b end
    end
  end
  return mayBeKept and kept or nil
end

local meets, occupied
do -- in blocks like this one because a file may only have 200 names of its own
local boxA, boxB = {}, {}
local function box(b, x, y, dx, dy, length, width, v)
  b.x, b.y, b.dx, b.dy, b.length, b.width, b.v = x, y, dx, dy, length, width, v
  return b
end
local function boxOf(t) -- the reference point of a car is not its middle
  local x, y = t.x, t.y
  if t.id and getObjectByID(t.id) then
    local cx, cy = be:getObjectOOBBCenterXYZ(t.id)
    if cx and (cx - x) ^ 2 + (cy - y) ^ 2 < 25 then x, y = cx, cy end
  end
  return box(boxB, x, y, t.dx, t.dy, t.long, t.wide, t.speed)
end

function meets(d, t, seconds, grow) -- d and something of S.things. On a bridge above it is not in the way
  if abs(t.z - d.z) > 3.5 then return false end
  local far = 12 + (t.speed + d.v) * seconds
  if (t.x - d.x) ^ 2 + (t.y - d.y) ^ 2 > far * far then return false end
  return crowdLib.touch(box(boxA, d.x, d.y, d.hx, d.hy, d.length, d.width, d.v), boxOf(t), seconds, grow)
end

function occupied(d) -- would a real car stand in somebody there, or drive into them before anybody can react?
  for i = 1, #S.things do if meets(d, S.things[i], SOON, 0.3) then return true end end
  -- in a queue somebody is always close. After a second of waiting it is enough that the two do not touch
  local soon, room = SOON, 0.15
  if (d.inWay or 0) > 1 then soon, room = 0.12, 0.04 end
  local mine = box(boxA, d.x, d.y, d.hx, d.hy, d.length, d.width, d.v)
  for _, b in ipairs(bodies) do
    local o = b.driver or b.was -- a car that has just become a copy is still there for two frames
    if b.busy == 'new' then
      if (b.x - d.x) ^ 2 + (b.y - d.y) ^ 2 < 64 then return true end
    elseif b.out and b.was == d then return true -- its own last body is still there for two frames
    elseif b.out and o and o ~= d and o.x and abs(o.z - d.z) < 3.5 then
      if crowdLib.touch(mine, box(boxB, o.x, o.y, o.hx, o.hy, b.length, b.width, o.v), soon, room) then return true end
    end
  end
  return false
end
end

local function noteReal(d, body) -- for the line in the log: how far away, and what kept it from being further
  local t, dist = turnedReal, sqrt(far2(d))
  t.n, t.sum = t.n + 1, t.sum + dist
  if d.copyAt and mind.time - d.copyAt < 15 then t.back = t.back + 1 end
  if body.disguise then t.disguised, counts.disguised = (t.disguised or 0) + 1, counts.disguised + 1 end
  if dist < 50 then t.close = (t.close or 0) + 1 end
  if (not t.least or dist < t.least) and inPicture(d.x, d.y) then
    t.least, t.speed, t.why = dist, S.me.speed * 3.6, (d.blockedAt or -9) > mind.time - 5 and d.blocked or 'came into reach there'
  end
  if M.onReal then M.onReal(d, dist, S.me.speed, body.disguise) end -- for the tests
  d.blocked = nil
end

local function toReal(d, body)
  body.disguise = d.copy and d.model and body.model ~= d.model and not (d.role == 'patrol') or nil
  local z, slope = height(d)
  if d.copy and d.slope then slope = d.slope end -- exactly as its copy stands there
  if not wake(d, body, d.x, d.y, z, d.hx, d.hy, slope) then return false end
  local veh = getObjectByID(body.id)
  if d.copy then
    if veh then veh:setMeshAlpha(0, '') end
    body.hidden = true
    riding[#riding + 1] = {body = body, copy = d.copy, time = 0, frames = 0, x = d.hx, y = d.hy, slope = slope}
    d.copy = nil
    noteReal(d, body)
  else
    if veh then veh:setMeshAlpha(1, '') end
    if not d.visible then changed('came', 'real car', d.x, d.y) end
  end
  d.visible, d.inWay = true, nil
  return true
end

local function hidden(d) -- nobody can see it, or it is a dot
  local r2 = far2(d)
  return r2 > 500 * 500 or r2 > 130 * 130 and not sees(d.x, d.y, d.z, d.hx, d.hy)
end

local function mayBeCopy(d, urgent)
  local body = d.body
  if not body or d.kept or d.turnWay or body.foreign or body.busy or body.since < (urgent and STAY_URGENT or STAY) or body.hidden and not (body.disguise or body.veiled) or d.lost or d.hazard then return false end
  if d.mode == 'park' then return copiesOn and d.model ~= nil and d.model.day ~= nil and far2(d) > 330 * 330 end
  if d.mode ~= 'drive' and d.mode ~= 'aside' and d.mode ~= 'pull' and d.mode ~= 'wait' then return false end
  local o = map.objects[body.id]
  -- it has to stand like its copy would. More than 300 m away nobody sees the difference, and its body is needed near the player
  if not o or o.dirVecUp.z < 0.9 or far2(d) < 300 * 300 and (o.dirVec.x * d.e.dx + o.dirVec.y * d.e.dy < 0.8 or abs(d.offLat or 0) > 0.8) then return false end
  if not copiesOn then return hidden(d) end
  if d.noShape or not d.model or not d.model.day then return false end
  local near = far2(d)
  if (body.hurt or 0) > WORN and near < 300 * 300 then return false end -- its copy has no dents
  return near > (urgent and 45 * 45 or 60 * 60) or near > 30 * 30 and (not inPicture(d.x, d.y) or urgent and (body.disguise or body.veiled) and d.need > 2) -- the copy is there anyway
end

local leaving = {} -- cars that have just become copies: they go one frame later, so that nothing blinks
local function toCopy(d)
  local body = d.body
  local own = copiesOn and (body.disguise or body.veiled) and takeOff(body) -- the copy that is there anyway
  if own then d.copy, d.drawn, turnedReal.away = own, nil, turnedReal.away + 1
  elseif copiesOn then
    if not giveCopy(d, d.model) then return false end
    turnedReal.away = turnedReal.away + 1
  else
    d.unseen, d.visible = true, nil
    changed('went', 'real car', d.x, d.y)
  end
  if (body.hurt or 0) > CLEAN or (body.damage or 0) > CLEAN then body.worn = true end -- small dents add up: a bumper here, a wheel there
  d.h1, d.o1, d.slope, d.copyAt, d.seenAt = nil, nil, nil, mind.time, mind.time
  if d.mode ~= 'park' then d.lat = d.lat + (d.offLat or 0) end
  d.body, d.real, d.offLat = nil, false, 0
  body.driver, body.busy, body.was = nil, 2, d
  leaving[#leaving + 1] = body
  return true
end
local function finishLeaving() -- the cars that have just become copies go now, not in two frames
  for i = #leaving, 1, -1 do
    rest(leaving[i])
    leaving[i] = nil
  end
end

local function uncount(d)
  if d.counted then d.counted.out, d.counted = d.counted.out - 1, nil end
end
local function settleModel(d, model)
  uncount(d)
  d.model, d.counted = model, model
  model.out = model.out + 1
end

local function strip(d) -- takes away what can be seen of it
  if d.x and (d.copy and d.copy.shown or d.body) then changed('went', d.body and 'real car' or 'copy', d.x, d.y) end
  d.visible = nil
  takeCopy(d)
  local body = d.body
  if body then
    if (body.hurt or 0) > CLEAN or (body.damage or 0) > CLEAN or d.lost or d.mode == 'wreck' then body.worn = true end
    d.body, d.real = nil, false
    rest(body)
  end
  uncount(d)
  d.h1, d.o1, d.slope = nil, nil, nil
end

local function finished(d, ok) -- of M.goTo
  local fn = d.whenDone
  d.whenDone = nil
  if fn then try('telling about an arrival', fn, d.key, ok) end
end

local function gone(d) -- for good. Somebody of the population is replaced by a new driver far away
  local body = d.foreignBody
  strip(d)
  if body then
    d.foreignBody = nil
    forget(body)
  end
  crowd:drop(d)
  finished(d, false)
  if d.extra then return end
  local e, s, lane = crowd:place(nil, nil, nil, nil, 30)
  if e then
    local n = crowd:add(e, s, lane, d, d.role, d.wild)
    if d.role ~= 'civil' then n.model, n.noShape, n.ratio = d.model, d.noShape, d.ratio end
    newPaint(n)
    crowd:send(n, S.me)
  end
end

local function relocate(d) -- a wreck that is far enough away, or somebody who was hit: goes on somewhere else with a new car
  if d.extra then return gone(d) end
  strip(d)
  finished(d, false)
  crowd:sleep(d)
  if d.role == 'civil' then d.model = nil end
  d.ghost = nil
  newPaint(d)
  crowd:send(d, S.me)
end

local function goFar(d) -- it is only a place on a road from now on
  strip(d)
  crowd:sleep(d)
end

local function pickModel() -- the one there are fewest of around here, compared to its real cars: then everybody finds one to turn into
  local which, best, score = night and 'night' or 'day', nil, nil
  for _, m in ipairs(models) do
    if m.role == 'civil' and m.day and m.stock > 0 and m.free[which][1] and not (m.own and m.out >= m.stock) then -- of those there is only one real car: never two around
      local v = (m.out + random() * 0.5) / m.stock
      if m.own and random() > 0.12 then v = 1e6 end -- a taxi now and then, not always one
      if not best or v < score then best, score = m, v end
    end
  end
  return best
end

-- never two racers that look alike around the player, and never one without a body of its own. The one that has not been here for longest
function M.pickRacer(own, look) -- look: only whether there is one
  local best
  for _, m in ipairs(models) do
    if m.role == 'racer' and m.day and m.stock > 0 and m.out <= 0 and freeBody(m) and (not best or (m.usedAt or -1) < (best.usedAt or -1) or m == own and (m.usedAt or -1) == (best.usedAt or -1)) then best = m end
  end
  if best and not look then best.usedAt = mind.time + random() end
  return best
end

-- somebody comes near: they get a copy. must: there has to be one, somebody counts on them
local function comeNear(d, must)
  if d.noShape or d.role == 'patrol' and not must and not d.goal and not d.seek and not patrol.may(d) then return false end -- see patrol.watch()
  local body = d.foreignBody
  if body then
    crowd:wake(d)
    if wake(d, body, d.x, d.y, d.z, d.hx, d.hy, d.tilt or 0) then changed('came', 'real car', d.x, d.y)
    else
      d.foreignBody = nil
      crowd:drop(d)
    end
    return true
  end
  if not copiesOn then -- only real cars: nobody sees it until it is one
    if not must and #mind.drivers >= opt.cars * 4 then return false end
    crowd:wake(d)
    d.unseen = true
    return true
  end
  local model = d.model
  if M.full and not must and d.role == 'civil' and S.me.speed > 14 and (d.x - S.me.x) * S.me.dx + (d.y - S.me.y) * S.me.dy > 300 then return false end
  if d.role == 'civil' and not d.named then model = pickModel() or must and (model or models[1])
  elseif d.role == 'racer' and not d.extra and not d.kept then
    model = M.pickRacer(model) or must and model
    if model then d.ratio = model.ratio end
  end
  if not model or not model.day then return false end
  crowd:wake(d)
  d.seenAt, d.copyAt = nil, nil
  if d.role == 'patrol' and not d.extra then patrol.came() end
  if model.size then d.length, d.width = model.size.length, model.size.width end
  settleModel(d, model)
  if not giveCopy(d, model) then
    noCopies('a copy could not be made')
    d.unseen = true
  end
  return true
end

-- for crowd:fill(), which stops at the first one who gets no copy: a racer whose cars are all out is no reason to leave the streets empty
function M.comeFirst(d, must)
  local here = comeNear(d, must)
  if not here and d.role == 'racer' and not must then crowd:send(d, S.me) here = true end
  return here
end

local bodyFor, assign
do -- who has to be real
local MANY_COPS, FEWER = 5, {6, 6, 6, 5, 4, 4, 3} -- the second: with 5, 6, 7 ... of them; with so many police cars in a chase so many real civilians are enough
local SPARE = 3           -- so many more for a moment when somebody could touch them within seconds: better than a copy in the player's way
local AGAIN = 12          -- s: and a copy a copy, if it is not urgent
local ANY_BODY = 6        -- s: then somebody else gives theirs up
local LAST_CALL = 2.5     -- s: and then any body will do. It stays under the copy, so nobody sees another car
local function inTheWay(d) -- the player drives into it within a second or so if nobody steers
  local me = S.me
  local rx, ry = d.x - me.x, d.y - me.y
  return d.need < 1.3 and rx * me.dx + ry * me.dy > 0 and abs(rx * me.dy - ry * me.dx) < 3.2
end

-- No car of this model is free: it becomes another one, but only behind the player's back. Never in the picture, whatever the rays say:
-- a tree trunk hides nothing for long. And not when the player has seen it in the last minute: they may look again
local function exchange(d)
  if d.role ~= 'civil' or d.named or not copiesOn or not d.copy or inPicture(d.x, d.y) or far2(d) < 100 * 100 or mind.time - (d.seenAt or -99) < 60 then return end
  local which = night and 'night' or 'day'
  for _, m in ipairs(models) do
    local body = m ~= d.model and m.role == 'civil' and not (m.own and m.out >= m.stock) and m.free[which][1] and freeBody(m)
    if body then
      takeCopy(d)
      settleModel(d, m)
      if not giveCopy(d, m) then return end
      d.length, d.width = body.length, body.width
      counts.swapped = counts.swapped + 1
      return body
    end
  end
end
-- Long before somebody has to be real it is made sure that there is a body for them: the ones the player meets first get the bodies there are, by model.
-- Whoever is left over becomes a car of a model that still has one, but only as a dot (DOT metres away: 13 pixels long) or unseen. Until Round L it was
-- only looked at when the car was needed: then none was free, and the copy stayed, with any other body under it
local DOT = 430
local planned, byNeed = {}, function(a, b) if a.soon ~= b.soon then return a.soon < b.soon end return a.key < b.key end
local wants = {}
local function mayChange(d)
  if d.role ~= 'civil' or d.named or d.real or not d.copy or d.kept then return false end
  local r2 = far2(d)
  return mind.time - (d.seenAt or -99) > 60 and (r2 > DOT * DOT or r2 > 100 * 100 and not inPicture(d.x, d.y)) -- seenAt: nearer than 400 m, in the picture
end
function M.planAhead()
  local n, which = 0, night and 'night' or 'day'
  for _, d in ipairs(mind.drivers) do
    local past = d.x and d.body and (d.x - S.me.x) * S.me.dx + (d.y - S.me.y) * S.me.dy < -40 and S.me.speed > 8 -- its body is free again soon
    if d.x and d.model and not past and d.role == 'civil' and not d.foreignBody then
      n = n + 1
      d.soon = (d.body and not d.body.disguise and -100 or 0) + crowdLib.urgency(d, S)
      planned[n] = d
    end
  end
  for i = n + 1, #planned do planned[i] = nil end
  table.sort(planned, byNeed)
  local left, moved, soon, pool = 0, 0, 0, 0
  for _, m in ipairs(models) do if m.role == 'civil' then pool = pool + m.stock end end
  for i = 1, n do if planned[i].soon > 14 then break end soon = i end
  M.full = soon > pool - 2 -- more of them than bodies: nobody else comes near from ahead for now, see comeNear()
  for i = 1, n do
    local d = planned[i]
    local m = d.model
    if left <= 0 then -- all bodies have somebody: from here on it is about who gets them after that
      for _, o in ipairs(models) do wants[o] = 0 if o.role == 'civil' then left = left + o.stock end end
    end
    if (wants[m] or 0) >= m.stock and left > 0 and moved < 2 and mayChange(d) then
      local best, score
      for _, o in ipairs(models) do
        if o.role == 'civil' and o.day and wants[o] < o.stock and o.free[which][1] and not (o.own and o.out >= o.stock) then
          local v = o.stock - wants[o] + random() * 0.5
          if not best or v > score then best, score = o, v end
        end
      end
      if best then
        takeCopy(d)
        settleModel(d, best)
        if not giveCopy(d, best) then return end
        if best.size then d.length, d.width = best.size.length, best.size.width end
        counts.replanned, moved, m = (counts.replanned or 0) + 1, moved + 1, best
      end
    end
    if wants[m] then
      if wants[m] < m.stock and m.role == 'civil' then left = left - 1 end
      wants[m] = wants[m] + 1
    end
  end
end

local function anyBody(d, must) -- of whatever model: the copy stays on it. The one that is most like it in size. must: a racer's car too
  if d.named or not d.copy or d.role ~= 'civil' and d.role ~= 'racer' then return end
  local best, least
  for _, b in ipairs(bodies) do
    if idle(b) and (b.model.role == 'civil' or must and b.model.role == 'racer' and not b.model.full and b.model.out <= 0) and b.measured then
      local off = abs(b.length - d.length) + 2 * abs(b.width - d.width) + (b.model.role == 'racer' and 3 or 0) + (b.worn and 1 or 0) + (b.model.own and 0.5 or 0)
      if not best or off < least then best, least = b, off end
    end
  end
  return best
end

local function mostReal() -- many police cars need the computer more
  local most = S.chase and S.cops >= MANY_COPS and min(opt.real, FEWER[min(#FEWER, S.cops - MANY_COPS + 1)]) or opt.real
  return max(2, most - (S.ease or 0) * (S.chase and 1 or 2)) -- the computer cannot keep up: see lib/pace.lua
end

local function comingBack(d) -- a car it can have is on its way already: one that is just leaving
  for _, b in ipairs(leaving) do
    if not b.claimed and b.model == d.model then b.claimed = true return true end
  end
end

local function lessImportant(d, i, n, any, urgent, must) -- who could give one back
  for k = n, i + 1, -1 do
    local o = ranked[k]
    -- a real car counts as more important than it is (see urgency() in lib/trafficcrowd.lua): when it is urgent that is taken back
    if o.real and o.need > (urgent and d.need * 0.6 - 0.1 or d.need + 1) and (any and o.role ~= 'patrol' or o.model == d.model and not o.body.disguise or must and o.role == 'civil') and mayBeCopy(o, urgent) then return o end
  end
end

function bodyFor(d, must)
  if not copiesOn then return d.role ~= 'patrol' and hidden(d) and freeBody() or nil end
  if d.police then return d.police.keptFor == d and byId[d.police.id] and idle(d.police) and d.police or nil end
  if d.role == 'patrol' then
    local body = freeBody(d.model)
    if body and not (body.keptFor and crowd.all[body.keptFor.key] == body.keptFor) then return body end
    return not inPicture(d.x, d.y) and freePolice() or nil
  end
  return freeBody(d.model) or exchange(d) or nil
end

-- Who has to be real now? One change at a time, several when it is urgent. Police cars of the traffic do not count
function assign()
  local within = copiesOn and REAL_WITHIN or 38
  local n = crowd:rank(S, ranked, within)
  local most = mostReal()
  local real, last, spare = 0, nil, M.freeBodies()
  for i = 1, n do
    local d = ranked[i]
    if d.real and not d.foreignBody then
      if not d.body.lent then
        real = real + 1
        if mayBeCopy(d) then last = d end -- the least important one that may go
        if d.body.disguise and (d.need > 1.5 or d.need < 0) and d.model and mayBeCopy(d, true) then -- a car of its own model is free by now: it gets that one, under its copy
          local own = freeBody(d.model)
          if own and own.model == d.model and not own.worn and toCopy(d) then
            d.copyAt, real = nil, real - 1
            if last == d then last = nil end
          end
        end
      elseif d.need > within * 1.3 and mayBeCopy(d) then toCopy(d) end
      if d.real and not d.body.lent and copiesOn and spare < 4 and d.need > within * 1.2 and far2(d) > 240 * 240 and mayBeCopy(d) and toCopy(d) then -- its body is wanted elsewhere
        real, spare = real - 1, spare + 1
        if last == d then last = nil end
      end
    end
  end
  if last and real > most and (real > min(opt.real, most + 3) + SPARE or last.need > URGENT) then
    toCopy(last)
    real = real - 1
  end
  for _, b in ipairs(leaving) do -- they are still there for two frames
    b.claimed = nil
    if not b.lent then real = real + 1 end
  end
  local changes = 0
  for i = 1, n do
    local d = ranked[i]
    local urgent, police = d.need < URGENT, d.role == 'patrol' or d.police
    if d.need >= within or changes >= (urgent and 4 or 1) then break end
    if not d.real and not d.foreignBody and (i <= most or urgent or police) and occupied(d) then
      d.blocked, d.blockedAt, d.inWay = 'somebody was in its place', mind.time, (d.inWay or 0) + 0.05
      if d.inWay > 4 and far2(d) > 60 * 60 and not inPicture(d.x, d.y) and crowdLib.free(d) then -- a copy inside another car, for good: it goes while nobody looks
        counts.stacked = (counts.stacked or 0) + 1
        relocate(d)
        break
      end
    elseif not d.real and not d.foreignBody and (i <= most or urgent or police) then
      local must = urgent and (inTheWay(d) or d.role == 'civil' and d.need < 2) -- then any car will do
      local again = not urgent and d.copyAt and mind.time - d.copyAt < AGAIN -- not to and fro
      local body = not again and bodyFor(d, must) or nil
      if not body and not again and not police and copiesOn and (must or d.need < ANY_BODY and d.role == 'civil') then
        -- first the right car from somebody who needs it less, then any car under its copy
        local o = not comingBack(d) and lessImportant(d, i, n, false, true, false)
        if o and toCopy(o) then
          leaving[#leaving].claimed = true
          changes, again = changes + 1, true
          d.blocked, d.blockedAt = 'its body was still on the way', mind.time
        elseif must or d.need < LAST_CALL then body = anyBody(d, must) end
      end
      if not body and not again then d.blocked, d.blockedAt = 'no body of its model was free', mind.time elseif body and not police and real >= (urgent and most + SPARE or most) then d.blocked, d.blockedAt = 'all bodies were in use', mind.time end
      if not body or not police and real >= (urgent and most + SPARE or most) then -- no car free, or none of this model
        if not again and not comingBack(d) then
          local o = lessImportant(d, i, n, body and not police, urgent, must)
          if o and toCopy(o) then
            leaving[#leaving].claimed = true
            changes = changes + 1 -- real stays: its car counts until it is gone
          elseif d.need < 1 and not d.unseen and not d.ghost then
            d.ghost, counts.ghosts = true, counts.ghosts + 1
          end
        end
      elseif toReal(d, body) then
        changes = changes + 1
        if not police then real = real + 1 end
      end
    end
  end
end
end

local function driveThrough() -- a copy that somebody drives into has come too late: it goes, it must not turn solid inside them
  for i = #mind.drivers, 1, -1 do
    local d = mind.drivers[i]
    if d and not d.real and d.x and not d.unseen then
      for k = 1, #S.things do
        local o = S.things[k]
        if (o.kind ~= 'other' or o.id and taken[o.id]) and meets(d, o, 0, 0) then
          counts.removed = counts.removed + 1
          relocate(d)
          break
        end
      end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Who is near and who is far
---------------------------------------------------------------------------------------------------

local function mayStand(x, y) -- may somebody be put there?
  for i = 1, #S.things do
    local t = S.things[i]
    if t.kind ~= 'me' then
      local need = t.kind == 'cop' and FROM_POLICE or t.keep and FROM_KEPT or FROM_THINGS
      if (t.x - x) ^ 2 + (t.y - y) ^ 2 < need * need then return false end
    end
  end
  return true
end
local function mayStandUnseen(x, y) return (x - S.me.x) ^ 2 + (y - S.me.y) ^ 2 > 200 * 200 and not inPicture(x, y) and mayStand(x, y) end

local function mayGo(d) -- nobody would see it go: far away, or out of sight for a second
  local r2 = far2(d)
  d.dark = r2 > LEAVE_UNSEEN ^ 2 and not sees(d.x, d.y, d.z, d.hx, d.hy) and (d.dark or 0) + 1 or 0
  return d.fi ~= nil or r2 > WRECK_GOES ^ 2 or d.dark > 4
end

local function hides(x, y, z, hx, hy) -- a house or a hill is before the whole car, also if the player looks the other way just now
  return not (look1(x, y, z + 1.5) or look1(x + hx * 2.3, y + hy * 2.3, z + 0.9) or look1(x - hx * 2.3, y - hy * 2.3, z + 0.9))
end

local function comeAndGo(dt)
  crowd:look(S.me, dt)
  crowd:run(S, dt, comeNear)
  crowd:tide(S, dt)
  if copiesOn and not S.fresh and not screen then crowd:refill(S, dt, comeNear, hides) end
  local D = mind.drivers
  for _ = 1, min(5, #D) do -- some of those around the player per frame
    if #D == 0 then break end
    M.turn = (M.turn or 0) % #D + 1
    local d = D[M.turn]
    local r2 = d.x and far2(d) or 0
    if d.reroute and not d.swing and not d.turnWay and not d.seek then -- it had to turn round: another way to where it was going
      d.seek = {d = d, e = d.reroute.e, s = d.reroute.s, tries = 0}
      searches[#searches + 1], d.reroute = d.seek, nil
    end
    if r2 > crowdLib.SLEEP ^ 2 or d.noShape and r2 > crowdLib.CALM ^ 2 then goFar(d)
    elseif (d.mode == 'wreck' or d.lost) and not d.foreignBody and (r2 > WRECK_GOES ^ 2 or d.mode == 'wreck' and mind.time - (d.wreckAt or mind.time) > 20 and mayGo(d) and d.dark > 4) then relocate(d) -- old wrecks nobody looks at
    elseif d.unseen and copiesOn and not d.real and not d.extra then relocate(d)
    elseif d.hopeless and not d.foreignBody and not d.goal and not d.seek and not d.reroute and d.role ~= 'actor' and (mayGo(d) and d.dark > 4 or r2 > crowdLib.CALM ^ 2) then relocate(d) end -- in a jam that does not end
  end
  slowIn = slowIn - dt
  if slowIn > 0 then return end
  slowIn = 0.25
  for i = #leavers, 1, -1 do -- those who shall go
    local d = leavers[i]
    if crowd.all[d.key] ~= d then table.remove(leavers, i)
    elseif mayGo(d) then
      table.remove(leavers, i)
      gone(d)
    end
  end
end

---------------------------------------------------------------------------------------------------
-- The way to somewhere
---------------------------------------------------------------------------------------------------

local function lookForWays()
  local s = searches[1]
  if not s then return end
  local d = s.d
  if crowd.all[d.key] ~= d or d.seek ~= s then table.remove(searches, 1) return end
  if not s.search then
    s.from = d.plan[1] and d.e.len - d.s < max(30, d.v * 2) and d.plan[1] or d.e
    s.search = routeLib.new(s.from, s.e)
  end
  local list = s.search:run(ROUTE_STEPS)
  if list == nil then return end
  s.search = nil
  if list then
    local last = list[#list] or s.from
    local at = last == s.e and s.s or last.len - s.s
    if mind:follow(d, s.from, list, {e = last, s = clamp(at, 0, max(0, last.len - 2))}) then
      d.seek = nil
      table.remove(searches, 1)
      return
    end
    s.tries = s.tries + 1
    if s.tries < 6 then return end -- it has driven on meanwhile: once more
  end
  table.remove(searches, 1)
  mind:resume(d)
  finished(d, false)
end

local function standing(d) return d.mode == 'park' or d.mode == 'wait' end

local function setOff(d) -- somebody who stands there drives
  if d.mode == 'park' then
    local e, s, lat = net:nearest(d.x, d.y, d.z, 200, d.hx, d.hy)
    if e then
      d.e, d.s, d.lane, d.prev, d.lat = e, s, 1, nil, lat
      d.latWant = lat
      for i = #d.plan, 1, -1 do d.plan[i] = nil end
    end
    d.h1, d.o1, d.tilt = nil, nil, nil
  end
  mind:resume(d)
  if d.body then
    d.body.hold, d.body.wish, d.body.since = 0, nil, max(d.body.since, 0.2)
    command(d.body, 'input.event("brake", 0, FILTER_DIRECT) input.event("parkingbrake", 0, FILTER_DIRECT)')
  end
end

---------------------------------------------------------------------------------------------------
-- Getting ready
---------------------------------------------------------------------------------------------------

local startOver, hasShape, measuredBefore, newModel, addPatrols, lightUp, makeCars, sizeOfOne, fillStreets, getReady
do -- patrols: a few on the whole map, never two close together, and now and then one that comes the player's way
local FAR_FROM_ME, APART = 1100, 900 -- m
-- s until the next one may come near: 15 to 60. Round J had one near nearly always (too many), Round K one in 7 minutes (150 to 350 s, too few)
local PAUSE, MORE = 15, 45
local SECOND, BETWEEN = 0.25, 350     -- how often a second one may come along, and how far it stays away from the first
function patrol.came()
  patrol.second = not patrol.here and random() < SECOND + 0.05 * (M.hot or 0) -- once in a visit
  patrol.here = true
end
function patrol.may(d)
  if not patrol.here then return mind.time >= patrol.next end
  if not patrol.second then return false end
  local n = 0
  for _, o in ipairs(mind.drivers) do
    if o.role == 'patrol' and not o.extra and o.x then
      n = n + 1
      if (o.x - d.x) ^ 2 + (o.y - d.y) ^ 2 < BETWEEN * BETWEEN then return false end
    end
  end
  return n < 2
end
function patrol.room(x, y, _, _, _, me)
  for _, d in pairs(crowd.all) do
    if d.role == 'patrol' and d ~= me and d.x and not d.away and (d.x - x) ^ 2 + (d.y - y) ^ 2 < APART * APART then return false end
  end
  return true
end
function patrol.watch(dt)
  patrol.lookIn = patrol.lookIn - dt
  if patrol.lookIn > 0 then return end
  patrol.lookIn = 1
  local me, here, near = S.me, false, 0
  local D = mind.drivers
  for i = 1, #D do if D[i].role == 'patrol' and not D[i].extra then here, near = true, near + 1 end end
  if patrol.here and not here then patrol.next = mind.time + (PAUSE + random() * MORE) * (1 - 0.07 * (M.hot or 0)) end -- they look for a hot car, see lib/carbook.lua
  patrol.here = here
  local come = not here and mind.time >= patrol.next or near == 1 and patrol.second
  local far = crowd.far
  for i = 1, #far do
    local d = far[i]
    if d.role == 'patrol' and not d.extra and crowdLib.free(d) then
      local function room(x, y) return (x - me.x) ^ 2 + (y - me.y) ^ 2 > FAR_FROM_ME ^ 2 and patrol.room(x, y, nil, nil, nil, d) end
      if come and (d.away or far2(d) > crowdLib.RING ^ 2) then -- to a road the player may come to
        come = false
        -- ahead, if the player drives, and near enough that it is met before they have turned off
        local function ahead(x, y) return patrol.tries > 6 or (x - me.x) ^ 2 + (y - me.y) ^ 2 < 1000 ^ 2 and (me.speed < 5 or (x - me.x) * me.dx + (y - me.y) * me.dy > 200) end
        local e, s, lane = crowd:place(me.x, me.y, crowdLib.WAKE + 25, crowdLib.RING, 14, ahead)
        if e then crowd:move(d, e, s, lane) patrol.tries, d.lured = 0, mind.time else patrol.tries = (patrol.tries or 0) + 1 end
      elseif d.away or mind.time - (d.lured or -99) > 40 and (not come and far2(d) < (crowdLib.WAKE + 120) ^ 2 or not patrol.room(d.x, d.y, nil, nil, nil, d)) then
        local e, s, lane = crowd:place(nil, nil, nil, nil, 12, room)
        if e then crowd:move(d, e, s, lane) elseif far2(d) < (crowdLib.WAKE + 120) ^ 2 then d.away = true end
      end
    end
  end
end

-- He shall meet racers. There are a few on the whole map, and by chance alone he met two in a quarter of an hour: when none was near for about a minute the
-- next one gets a way to where he is going, on the road like everybody else. With none around one starts ahead of him, out of sight, as the patrols do
-- near: m that count as met. every, more: s until the next one. ahead: s he is ahead of the player by then. again: s until his way is looked at again, the
-- player drives on. most: s until another one is asked. pace: he is a racer, he does not stroll here
M.MEET = {near = 140, every = 25, more = 30, ahead = 9, again = 12, most = 40, pace = 1.35}
function M.comeHere(key) -- to where the player will be
  local me = S.me
  local on = min(400, me.speed * M.MEET.ahead)
  M.racing.aimedAt = mind.time
  return M.goTo(key, me.x + me.dx * on, me.y + me.dy * on, me.z, {speed = M.MEET.pace, done = M.free})
end
function M.watchRacers(dt)
  local w = M.racing or {lookIn = 0, next = mind.time + 20, tries = 0}
  M.racing = w
  w.lookIn = w.lookIn - dt
  if w.lookIn > 0 then return end
  w.lookIn = 1
  local me, best, bestD = S.me, nil, nil
  local sent = w.sent and crowd.all[w.sent]
  if sent and (sent.role ~= 'racer' or sent.kept or not sent.goal and not sent.seek) then sent, w.sent = nil, nil end
  for _, d in ipairs(mind.drivers) do
    if d.role == 'racer' and not d.extra and d.x and not d.unseen then
      local far = sqrt(far2(d))
      if far < M.MEET.near then
        w.next = mind.time + M.MEET.every + random() * M.MEET.more
        if sent == d then M.free(d.key) w.sent, sent = nil, nil end -- he is there: from here on he drives as he likes
      else -- one in front of him is met, one behind him has to catch up first
        if (d.x - me.x) * me.dx + (d.y - me.y) * me.dy < 0 then far = far + 20 * me.speed end
        if not bestD or far < bestD then best, bestD = d, far end
      end
    end
  end
  local past = sent and sent.x and me.speed > 8 and (sent.x - me.x) * me.dx + (sent.y - me.y) * me.dy < -60 -- the player went another way: the next one
  if sent and (S.chase or S.racing or mind.time - w.sentAt > (past and 8 or M.MEET.most)) then M.free(sent.key) w.sent, sent = nil, nil end
  if sent and mind.time - (w.aimedAt or 0) > M.MEET.again and sent.x and not sent.seek and sent.mode == 'drive' then M.comeHere(sent.key) end
  if sent or S.chase or S.racing or mind.time < w.next then return end
  -- One who is far away starts behind a house or a hill ahead of him, where the streets are filled up as well. Over the whole town it takes too long, and he is
  -- somewhere else by then: that brought no more racers than chance alone
  if w.tries < 10 and copiesOn and not S.fresh and not screen and (not bestD or bestD > 300) then
    w.tries = w.tries + 1
    local looks, speed = 0, me.speed
    local function ok(x, y, z, dx, dy)
      if speed > 5 and (x - me.x) * me.dx + (y - me.y) * me.dy < 100 or (me.x - x) * dx + (me.y - y) * dy < 0 or looks >= 2 then return false end -- ahead of him, and on the way here
      looks = looks + 1
      return hides(x, y, z, dx, dy)
    end
    local e, s, lane = crowd:place(me.x, me.y, min(600, max(crowdLib.HIDDEN, speed * 9)), 700, 20, ok, true)
    if not e then return end
    -- best one who is far away. Else one of those around him whom he cannot see: the few racing cars there are may all be out, in some other street
    local who, most = nil, 0
    for _, d in ipairs(crowd.far) do if d.role == 'racer' and not d.extra and not d.noShape and crowdLib.free(d) and (d.away or far2(d) > crowdLib.OUT ^ 2) then who = d break end end
    if not (who and M.pickRacer(who.model, true)) then
      who = nil
      for _, d in ipairs(mind.drivers) do if d.role == 'racer' and not d.extra and not d.noShape and not d.body and d.mode == 'drive' and crowdLib.free(d) and far2(d) > most and hidden(d) then who, most = d, far2(d) end end
      if who then goFar(who) end
    end
    if who then
      do local d = who
        crowd:move(d, e, s, lane)
        if comeNear(d) then
          M.comeHere(d.key)
          w.sent, w.sentAt, w.tries, w.next = d.key, mind.time, 0, mind.time + 20
          log('I', logTag, string.format('Traffic: racer #%s starts %.0f m away, out of sight', tostring(d.key), sqrt(far2(d))))
        else crowd:send(d, me) w.tries = 10 end -- all of their cars are out
        return
      end
    end
  end
  w.tries = 0
  if best and crowdLib.free(best) and best.mode == 'drive' then
    if M.comeHere(best.key) then
      w.sent, w.sentAt = best.key, mind.time
      log('I', logTag, string.format('Traffic: racer #%s, %.0f m away, comes this way', tostring(best.key), bestD))
    end
    return
  end
  if best then return end
  for _, d in ipairs(crowd.far) do
    if d.role == 'racer' and not d.extra and crowdLib.free(d) and (d.away or far2(d) > crowdLib.RING ^ 2) then
      local function ahead(x, y) return w.tries > 6 or (x - me.x) ^ 2 + (y - me.y) ^ 2 < 1000 ^ 2 and (me.speed < 5 or (x - me.x) * me.dx + (y - me.y) * me.dy > 200) end
      local e, s, lane = crowd:place(me.x, me.y, crowdLib.WAKE + 25, crowdLib.RING, 14, ahead)
      if e then
        crowd:move(d, e, s, lane)
        w.tries, w.next = 0, mind.time + 5
        M.comeHere(d.key) -- otherwise he may turn off before he is in sight
        w.sent, w.sentAt = d.key, mind.time
        log('I', logTag, string.format('Traffic: racer #%s starts %.0f m away and comes this way', tostring(d.key), sqrt(far2(d))))
      else w.tries = w.tries + 1 end
      return
    end
  end
end

-- Parked cars that are only scenery. Always with their lights off, and always there: they cost next to nothing
function props.put()
  for handle, p in pairs(props.list) do
    if not p.copy and not p.failed then
      local m = lentModels[p.car]
      if not (m and m.day) then
        m = nil
        if phase == 'ready' then for _, o in pairs(lentModels) do if o.day then m = o break end end end -- no such car here: another police car
      end
      if m then
        copyLib.makePaints(m.folder)
        p.copy = try('a parked car', copyLib.make, m, 'day')
        if not p.copy then p.failed = true
        else
          local z = ground(p.x, p.y, p.z)
          local slope = clamp((ground(p.x + p.dx * 1.4, p.y + p.dy * 1.4, z) - ground(p.x - p.dx * 1.4, p.y - p.dy * 1.4, z)) / 2.8, -0.2, 0.2)
          basis(p.dx, p.dy, slope)
          rot:setFromDir(F, U)
          p.copy.obj:setPosRot(p.x, p.y, z, rot.x, rot.y, rot.z, rot.w)
          copyLib.show(p.copy, true)
        end
        return handle -- one per frame
      end
    end
  end
end
end

do -- getting ready
local LEND_WAIT = 60      -- s for the police cars
-- name, how many of eleven, does it keep its own colours, 'event' = only for events, nobody drives about in it: its livery looks like the police
local MODELS = {{'covet_base', 2}, {'bastion_base', 2}, {'pickup_d15', 2}, {'lansdale_facelift_mid', 1}, {'roamer_standard_facelift', 1}, {'midsize_dx', 1}, {'vivace_base', 1},
  {'bastion_taxi', 1, true}, {'lansdale_facelift_security', 1, true, 'event'}}
-- sport cars and what they should have in hp per tonne: whoever races them tunes the engine. Others at every start, never two of one line (the third
-- entry) at once: no racer looks like another one
local RACERS = {{'bx_sport_coupe', 200, 'bx'}, {'bx_sport_hatch', 195, 'bx'}, {'vivace_wide', 260, 'vivace'}, {'vivace_sport', 220, 'vivace'}, {'etkc_kc6', 250, 'etkc'},
  {'sunburst2_sedan_wide', 290, 'sunburst2'}, {'sunburst2_wagon_wide', 280, 'sunburst2'}, {'sunburst2_sedan_aero', 230, 'sunburst2'}, {'pessima_tuner', 240, 'pessima'},
  {'ardente_sport', 210, 'ardente'}, {'bastion_sport', 260, 'bastion'}, {'midsize_sport', 180, 'midsize'}, {'etk800_high_wagon', 230, 'etk800'}, {'etki_facelift', 200, 'etki'}}
-- complete cars: street, drift, track, race and rally cars of the game as their makers built them: with their own parts, colours and liveries.
-- folder, config, hp per tonne as they come, do the police drive the same car (then most of its textures are in the memory already), g it can brake with: so
-- much its tyres hold (its info file). Others at every start, one of a kind. Only cars that are quick round a corner: no drift cars, no old boats
local FULL = {{'sunburst2', 'street_tuned', 296, true, 1.13}, {'sunburst2', 'trackday_M', 290, true, 1.18},
  {'sunburst2', 'track_attack', 470, true, 1.51}, {'sunburst2', 'rally_pro_asphalt', 233, true, 1.30}, {'midsize', 'race', 285, true, 1.73},
  {'midsize', 'custom', 285, true, 1.12}, {'bastion', 'street_tuned', 331, true, 1.04}, {'bastion', 'hotlap', 303, true, 1.25},
  {'etkc', 'race_DCT', 294, true, 1.42}, {'etkc', 'kc6x_trackday_A', 287, true, 1.13}, {'etkc', 'kc4_street_tuned_M', 266, true, 1.07},
  {'etkc', 'rennspecht_kr_A', 378, true, 1.07}, {'etkc', 'kc8x_ttsport_plus_DCT', 358, true, 1.04}, {'fullsize', 'track', 237, true, 1.31},
  {'sbr', 'custom', 361, false, 1.05}, {'sbr', 'track', 332, false, 1.40}, {'sbr', 'hillclimb', 542, false, 1.57},
  {'etk800', '846_ttSport_custom_DCT', 437, false, 1.07}, {'etk800', 'rennspecht_8r_A', 289, false, 1.07}, {'etki', 'cool', 338, false, 1.51},
  {'bx', 'track_M', 332, false, 1.26}, {'bx', 'runner_M', 388, false, 1.11}, {'vivace', 'ardente_tuned', 317, false, 1.05},
  {'vivace', 'hillclimb_SQ', 472, false, 1.67}, {'vivace', 'race_SQ', 251, false, 1.63}, {'vivace', 'asphalt_SQ', 271, false, 1.52},
  {'vivace', 'ardente_track', 235, false, 1.48}, {'vivace', 'trackday_M', 249, false, 1.66}, {'covet', 'race', 310, false, 1.54},
  {'covet', 'turbo_race', 431, false, 1.48}, {'covet', 'custom', 281, false, 1.09}, {'bolide', 'notte', 403, false, 1.33},
  {'bolide', 'race', 577, false, 1.35}, {'bolide', 'topspeed', 643, false, 1.25}, {'scintilla', 'race', 571, false, 1.44},
  {'scintilla', 'gts_corse', 474, false, 1.19}, {'scintilla', 'gtx', 419, false, 1.18}, {'scintilla', 'custom', 593, false, 1.32},
  {'pessima', 'custom2', 333, false, 1.20}, {'pessima', 'hillclimb', 388, false, 1.51}, {'pessima', 'race', 241, false, 1.43},
  {'moonhawk', 'race', 251, false, 1.53}, {'bluebuck', 'track', 251, false, 1.41}, {'barstow', 'custom', 286, false, 1.05},
  {'nine', 'nine_hotbeams', 401, false, 1.59}, {'wendover', 'hillclimb', 374, false, 1.54}}
local FULL_NEEDS = 1.95   -- GB that have to be free before a complete car is made: 1.5 stay
local EACH_NEEDS = 0.45   -- and so much more for every other one that is planned: the police want some as well. Too little: a small sport car takes its place
local FIRST_NEEDS = 2.4   -- the first one is made before all others, so that there is one at all: at the end the police garage has taken the memory

local function quiet() return screen or not S.chase and S.me and S.me.speed < 1.5 end

local spotRoads = {}
local function spot() -- somewhere on a road nearby, not in view and away from everything: here cars are made
  local n = net:near(S.me.x, S.me.y, 300, spotRoads)
  if n == 0 then return end
  for _ = 1, 25 do
    local e = spotRoads[random(n)]
    local s = random() * e.len
    local x, y, z = roadLib.point(e, s, roadLib.lane(e, s, 1))
    local d2 = (x - S.me.x) ^ 2 + (y - S.me.y) ^ 2
    local ok = d2 > 100 * 100 and d2 < 320 * 320 and abs(e.slope) < 0.05
    for i = 1, #S.things do
      local t = S.things[i]
      ok = ok and (t.x - x) ^ 2 + (t.y - y) ^ 2 > 400
    end
    for _, b in ipairs(bodies) do ok = ok and not (b.out and b.x and (b.x - x) ^ 2 + (b.y - y) ^ 2 < 144) end
    local dx, dy = roadLib.dir(e, s)
    if ok and not sees(x, y, z, dx, dy) then return e, x, y, z, dx, dy end
  end
end

function newModel(name, role, folder)
  return {name = name, role = role, folder = folder, free = {day = {}, night = {}}, made = 0, stock = 0, out = 0}
end

local function newBody(job) -- job = a model, or a police car that has to be measured and copied
  local e, x, y, z, dx, dy = spot()
  if not e then return end
  local h = ground(x, y, z)
  if job.id then
    local veh = getObjectByID(job.id)
    if not veh or byId[job.id] ~= job then return true end
    basis(dx, dy, e.slope)
    rot:setFromDir(F, U)
    local want = HALF_TURN * rot
    veh:setActive(1)
    veh:setMeshAlpha(1, '')
    veh:setPositionRotation(x, y, h + 0.8, want.x, want.y, want.z, want.w)
    job.out, job.busy, job.x, job.y, job.z, job.since, job.still = true, 'new', x, y, h, 0, 0
    veh:queueLuaCommand('ai.setMode("disabled") electrics.set_lightbar_signal(0) electrics.setLightsState(0) input.event("parkingbrake", 1, FILTER_DIRECT)')
    return job
  end
  local veh = core_vehicles.spawnNewVehicle(job.folder, {config = job.config or job.name, pos = vec3(x, y, h + 1), rot = quatFromDir(vec3(dx, dy, e.slope), vec3(0, 0, 1)),
    autoEnterVehicle = false, canSpawnAnotherVehicleCheck = false, centeredPosition = true, additionalVehicleData = {beamforspeedNoScreen = true}})
  if not veh then error('the car ' .. job.name .. ' could not be made', 0) end
  veh.playerUsable = false
  local body = {id = veh:getID(), model = job, out = true, busy = 'new', x = x, y = y, z = h, since = 0, still = 0, up = 0.3, front = 0, right = 0, length = 4.7, width = 1.9}
  bodies[#bodies + 1], byId[body.id] = body, body
  veh:queueLuaCommand('ai.setMode("disabled") electrics.setLightsState(0) input.event("parkingbrake", 1, FILTER_DIRECT)')
  if job.day then veh:setMeshAlpha(0, '') end -- nobody has to copy its body: then nobody has to see it either
  return body
end

function startOver(body) -- it must not stand in the road when the player comes along. It is done again the next time they stop
  local model = body.model
  body.stage = nil
  if model.maker == body then model.maker, model.day = nil, nil end
  if body.lent then
    rest(body)
    body.waiting = true
    jobs[#jobs + 1] = body
    return
  end
  local veh = getObjectByID(body.id)
  forget(body)
  if veh then veh:delete() end
  jobs[#jobs + 1] = model
end

function hasShape(model) -- its drivers can be seen from now on
  if model.role ~= 'patrol' or not model.day then return end
  local list, k = {}, 0
  for _, m in pairs(lentModels) do if m.day then list[#list + 1] = m end end
  for _, d in pairs(crowd.all) do
    if d.role == 'patrol' and d.noShape and not d.body then
      k = k + 1
      d.model, d.noShape = list[k % #list + 1], nil
      if not screen and not d.goal and not d.seek and far2(d) < crowdLib.WAKE ^ 2 then crowd:send(d, S.me) end -- not out of thin air
    end
  end
end

function measuredBefore(body, known) -- the same kind of car was measured at an earlier start
  body.up, body.front, body.right, body.length, body.width, body.measured = known.up, known.front, known.right, known.length, known.width, true
  body.model.size = body.model.size or {length = known.length, width = known.width}
end

local function settle(body, dt) -- a new car comes to rest, is measured, and if its model has no shape yet it is copied. Then it sleeps
  local veh = getObjectByID(body.id)
  if not veh then forget(body) return end
  local vx, vy, vz = be:getObjectVelocityXYZ(body.id)
  local model = body.model
  body.since = body.since + dt
  body.still = vx * vx + vy * vy + vz * vz < 0.004 and body.still + dt or 0
  if not quiet() then return startOver(body) end
  if body.stage ~= 'lit' then
    if body.since < 1 or body.still < 0.4 and body.since < 6 then return end
    if not body.measured then measure(body, veh) end
    if opt.copies > 0 and not model.bad and not model.day and (not model.maker or model.maker == body) then
      model.maker = body
      local ok, why = try('copying a car', copyLib.bake, body, veh, model, 'day')
      if ok then
        body.stage, body.since = 'lit', 0
        veh:queueLuaCommand('electrics.setLightsState(1)')
        return
      end
      model.bad, model.day = tostring(why or failed['copying a car']), nil
      log('W', logTag, 'Traffic: no shape of ' .. model.name .. ': ' .. model.bad)
    end
  else
    if body.since < 1.2 then return end
    if not try('copying a car with its lights on', copyLib.bake, body, veh, model, 'night') then model.night = model.day end
    body.stage = nil
    veh:queueLuaCommand('electrics.setLightsState(0)')
  end
  model.known = model.known or {up = body.up, front = body.front, right = body.right, length = body.length, width = body.width}
  model.size = model.size or {length = body.length, width = body.width}
  body.worn, body.waiting = nil, nil
  rest(body)
  hasShape(model)
end

local enough, smallRacer -- one more small sport car, if there is another line of them
local function chooseModels()
  models, lentModels, jobs, smallRacer = {}, {}, {}, nil
  if opt.cars == 0 then return end
  local function exists(name) return FS:fileExists('/vehicles/simple_traffic/' .. name .. '.pc') end
  local sport = 0
  if opt.copies > 0 then
    local lines, isThere = {}, function(f) return FS:fileExists('/vehicles/' .. f[1] .. '/' .. f[2] .. '.pc') end
    local function draw(list, may) -- one of the list by chance
      local n, one = 0, nil
      for _, r in ipairs(list) do if may(r) then n = n + 1 if random() * n < 1 then one = r end end end
      return one
    end
    local first = opt.full > 0 and enough(false, FIRST_NEEDS) and draw(FULL, function(f) return f[4] and isThere(f) end) or nil
    local whole = first and 1 or 0 -- complete cars. The first one is made before all others, the rest at the end: see enough()
    while first and whole < min(opt.full, opt.racers) and enough(false, FIRST_NEEDS + whole * EACH_NEEDS) do whole = whole + 1 end
    function smallRacer()
      local r = draw(RACERS, function(r) return not lines[r[3]] and not (first and first[1] == r[3]) and exists(r[1]) end)
      if not r then return end
      lines[r[3]] = true
      local m = newModel(r[1], 'racer', 'simple_traffic')
      m.ratio, m.stock = r[2], 1
      models[#models + 1], jobs[#jobs + 1] = m, m
      return true
    end
    for k = 1, opt.racers - whole do if smallRacer() then sport = sport + 1 end end
    local mine = S.me and S.me.ratio
    for k = 1, whole do
      local function may(f) return not lines[f[1]] and isThere(f) end
      -- every other one is about as strong as the player's car, the rest are anything from a hot hatch to a race car
      local f = k == 1 and first or mine and k % 2 == 0 and draw(FULL, function(f) return f[3] > mine * 0.7 and f[3] < mine * 1.6 and may(f) end) or draw(FULL, may)
      if f then
        lines[f[1]] = true
        local m = newModel(f[1] .. '_' .. f[2]:lower(), 'racer', f[1])
        m.config, m.full, m.ratio, m.holds, m.stock, m.own, m.first = f[2], true, f[3], f[5], 1, true, f == first or nil -- own: it keeps its livery
        models[#models + 1], jobs[#jobs + 1] = m, m
      end
    end
  end
  -- so many of each that whoever comes near finds a real car of their model. More would eat the memory the police need
  local civil, list, sum = max(1, opt.copies > 0 and opt.cars >= 10 and opt.cars - 1 or opt.cars - sport), {}, 0
  for _, t in ipairs(MODELS) do
    if exists(t[1]) then
      local m = newModel(t[1], 'civil', 'simple_traffic')
      m.want, m.own = t[2], t[3]
      if t[4] then m.role = t[4] else list[#list + 1] = m end
      if t[4] and opt.cars >= 10 and opt.copies > 0 then m.stock = 1 models[#models + 1] = m table.insert(jobs, 1, m) end
    end
  end
  for i = 1, #list > 0 and civil or 0 do
    local best
    for k, m in ipairs(list) do
      local v = (m.stock + 0.5) / m.want + (m.own and civil < 7 and 1e3 or 0) + k * 0.001
      if not best or v < sum then best, sum = m, v end
    end
    best.stock = best.stock + 1
    table.insert(jobs, i, best)
  end
  for i = #list, 1, -1 do if list[i].stock > 0 then table.insert(models, 1, list[i]) end end
  for i, m in ipairs(jobs) do if m.first then table.insert(jobs, 1, table.remove(jobs, i)) break end end
  M.jobs = #jobs
end

local function populate() -- everybody, all over the map
  local n = crowd:size(opt.copies > 0 and opt.copies or opt.cars * 3)
  local racers = {}
  for _, m in ipairs(models) do if m.role == 'racer' then racers[#racers + 1] = m end end
  local size, k = {length = 4.7, width = 1.9}, 0
  for i = 1, n do
    local e, s, lane = crowd:place(nil, nil, nil, nil, 30)
    if e then
      local racer = #racers > 0 and i % crowdLib.RACERS == 0
      if racer then k = k + 1 end
      local d = crowd:add(e, s, lane, size, racer and 'racer' or 'civil', racer and (k * crowdLib.WILD) % 1 < crowdLib.WILD)
      if racer then
        d.model = racers[k % #racers + 1]
        d.ratio = d.model.ratio
      end
      newPaint(d)
    end
  end
end

function addPatrols() -- one for every 4.5 km of road
  if M.patrols then return end
  M.patrols = clamp(floor(crowd.metres / 4500 + 0.5), 5, 14)
  crowd.police = function() return true end -- the crowd kept one near the player all the time. patrol.watch() does that now
  local size = {length = 4.9, width = 1.95}
  for _ = 1, M.patrols do
    local e, s, lane = crowd:place(nil, nil, nil, nil, 60, patrol.room)
    if not e then e, s, lane = crowd:place(nil, nil, nil, nil, 30) end
    if e then
      local d = crowd:add(e, s, lane, size, 'patrol')
      d.noShape = true
      newPaint(d)
    end
  end
end

local function prepareCopies() -- returns true when done. Shapes and objects for all who may be around the player at once
  local stock, need, have, police, ready = 0, 0, 0, 0, true
  for _, m in ipairs(models) do if m.day and m.role == 'civil' then stock = stock + (m.own and 0 or m.stock) end end
  for _, m in pairs(lentModels) do if m.day then police = police + 1 end end
  local function some(m, many)
    for _, which in ipairs(night and {'day', 'night'} or {'night', 'day'}) do
      local most = which == (night and 'night' or 'day') and many or 1 -- the first one of the other set, so that dusk does not stutter
      local free = m.free[which]
      for _ = 1, screen and 6 or 2 do
        if #free >= most then break end
        local copy = try('making a copy', copyLib.make, m, which)
        if not copy then noCopies(failed['making a copy']) return false end
        free[#free + 1] = copy
      end
      if #free < most then ready = false end
      need, have = need + most, have + min(most, #free)
    end
    return true
  end
  for _, m in ipairs(models) do
    if m.day and not some(m, m.role == 'civil' and not m.own and math.ceil(opt.copies * 1.05 * m.stock / max(1, stock)) + 3 or m.own and 2 or 5) then return true end
  end
  for _, m in pairs(lentModels) do if m.day and not some(m, math.ceil(14 / police)) then return true end end
  M.copiesPart = have / max(1, need)
  if ready then copiesOn, whyNoCopies = true, nil end
  return ready
end

function lightUp()
  if screen then
    screen = false
    if opt.ready then try('ending the black screen', opt.ready) end
  end
end

function enough(tell, needs) -- memory for a complete car?
  local ok, mem = pcall(function() return Engine.Platform.getMemoryInfo() end)
  local free = ok and mem and tonumber(mem.availableBytes)
  free = free and free > 0 and free / 1024 ^ 3 or nil
  if tell then return free end
  return free ~= nil and free >= (needs or FULL_NEEDS)
end

function makeCars(dtReal) -- returns true when there is nothing left to do
  M.spawnIn = (M.spawnIn or 0) - dtReal
  local settling = 0
  for i = #bodies, 1, -1 do
    if bodies[i] and bodies[i].busy == 'new' then
      settling = settling + 1
      settle(bodies[i], dtReal)
    end
  end
  M.settling = settling
  local job = jobs[1]
  if job and job.full and settling == 0 and not enough(false, job.first and FIRST_NEEDS) then -- its drivers get another car, see useableRacers()
    log('I', logTag, string.format('Traffic: no %s: only %.1f GB of memory free', job.name, enough(true) or -1))
    table.remove(jobs, 1)
    for i, m in ipairs(models) do if m == job then table.remove(models, i) break end end
    job.day, job.stock, job = nil, 0, nil
    if smallRacer then smallRacer() end
  end
  if job and quiet() and M.spawnIn <= 0 and settling < (job.full and 1 or screen and 14 or 4) then
    M.spawnIn = screen and 0 or 0.4
    if not job.id and opt.copies > 0 and not job.day then copyLib.onDisk(job) end
    if try('making a car', newBody, job) then
      table.remove(jobs, 1)
      M.noSpot = 0
    else
      M.noSpot = (M.noSpot or 0) + 1
      if failed['making a car'] or M.noSpot > 80 then jobs = {} end -- then there are fewer of them
    end
  end
  return not jobs[1] and settling == 0
end

function sizeOfOne() -- can the copies be seen? The size of one in the world says that its shape is loaded, upright and in one piece
  local made, shown, one, lit = 0, 0, nil, night and 'night' or 'day'
  for _, m in ipairs(models) do made = made + m.made end
  for _, m in pairs(lentModels) do made = made + m.made end
  for _, d in ipairs(mind.drivers) do
    if d.copy and d.copy.shown then
      shown = shown + 1
      if d.copy.which == lit then one = one or d end
    end
  end
  if not one then
    log('I', logTag, string.format('Traffic: %d copies made, none shown: nobody is around', made))
    return
  end
  local x, y, z = copyLib.size(one.copy)
  local c, s = abs(one.hx), abs(one.hy)
  local wx, wy = c * one.length + s * one.width, s * one.length + c * one.width
  local ok = abs(x - wx) < 0.9 and abs(y - wy) < 0.9 and z > 0.9 and z < 4.5
  M.boxOk = ok
  log(ok and 'I' or 'W', logTag, string.format('Traffic: %d copies made, %d shown. The box of one (%s, %.0f m away) is %.1f x %.1f x %.1f m in the world, expected %.1f x %.1f%s',
    made, shown, one.model.name, sqrt(far2(one)), x, y, z, wx, wy, ok and '' or ': WRONG, they may not be visible'))
end

local function useableRacers() -- a sport model nobody could copy
  local any
  local usable, k = {}, 0
  for _, m in ipairs(models) do if m.role == 'racer' and m.day then usable[#usable + 1] = m end end
  for _, d in pairs(crowd.all) do
    if d.role == 'racer' and not (d.model and d.model.day) then
      k = k + 1
      any = usable[k % max(1, #usable) + 1]
      if any then d.model, d.ratio = any, any.ratio else d.model, d.role, d.wild, d.pace, d.push = nil, 'civil', nil, min(d.pace, 1), nil end
    end
  end
end

function fillStreets()
  S.fresh = true
  crowd:fill(S, crowdLib.CLEAR, screen and mayStand or mayStandUnseen, M.comeFirst)
  M.checkIn = 1.5
end

function getReady(dtReal)
  if phase == 'roads' then
    if not net:build(screen and 4000 or 350) then return end
    if #net.edges == 0 then phase = 'none' lightUp() return end
    mind = mindLib.new(net, {random = random, side = net.side, light = M.light, room = roomToReverse})
    M.said, M.saidAt = 0, 0
    mind.say = function(d, what) -- at most eight lines a minute, those near the player first
      if mind.time - M.saidAt > 60 then M.said, M.saidAt = 0, mind.time end
      if M.said >= 8 or not d.x or not S.me or M.said >= 4 and far2(d) > 250 * 250 then return end
      M.said = M.said + 1
      log('I', logTag, string.format('Stuck: #%s %s%s at %.0f, %.0f (%.0f m away) %s', tostring(d.key), d.role, d.real and ', real car' or ', copy', d.x, d.y, sqrt(far2(d)), what))
    end
    crowd = crowdLib.new(net, mind, random)
    chooseModels()
    populate()
    phase = 'cars'
    local list = M.lendLater
    if list then M.lendLater = nil M.lend(list) end
    return
  end
  if phase == 'cars' then
    if not makeCars(dtReal) then return end
    if opt.patrols and not M.patrols and waitLend < LEND_WAIT then waitLend = waitLend + dtReal return end -- the police cars are still being made
    phase = 'ready'
    if opt.copies > 0 then
      local usable, bad
      for _, m in ipairs(models) do if m.role == 'civil' then if m.day then usable = true else bad = m.bad or bad end end end
      if usable then
        copyLib.makePaints('simple_traffic')
        for _, m in pairs(lentModels) do if m.day then copyLib.makePaints(m.folder) end end
        for _, m in ipairs(models) do if m.full and m.day then copyLib.makePaints(m.folder) end end
        phase = 'copies'
        return
      end
      noCopies(bad or 'no shape')
    end
  elseif phase == 'copies' then
    if not quiet() or not prepareCopies() then return end
    phase = 'ready'
  end
  if copiesOn then
    useableRacers()
    for i = #mind.drivers, 1, -1 do
      local d = mind.drivers[i]
      if d and d.unseen then relocate(d) end
    end
  end
  fillStreets()
  log('I', logTag, string.format('Traffic: ready after %.0f s. %d drivers on %.0f km of road, %d around the player, %d real cars', M.age, crowd.count, crowd.metres / 1000, #mind.drivers, #bodies))
  lightUp()
end
end

---------------------------------------------------------------------------------------------------
-- The player is put somewhere: respawn, reset, garage, recovery
---------------------------------------------------------------------------------------------------

local land, lostCar, update
do -- every frame
function land(x, y, z, new, wide) -- nobody may stand there, seen or not. new: a different part of the map. wide: he comes later, make more room
  local clear = (new or wide) and crowdLib.CLEAR or TIGHT
  if mind and phase == 'ready' then
    finishLeaving()
    S.fresh = true
    for i = #mind.drivers, 1, -1 do
      local d = mind.drivers[i]
      if d and d.x then
        local rx, ry = x - d.x, y - d.y
        local d2 = rx * rx + ry * ry
        -- and who would drive into him before he can stop
        local reach = not new and (d.v or 0) > 3 and rx * (d.hx or 0) + ry * (d.hy or 0) > 0.93 * sqrt(d2) and TIGHT + d.v * 1.1 or clear
        if d2 < reach ^ 2 and abs(d.z - z) < 12 then relocate(d)
        elseif new and d2 > crowdLib.SLEEP ^ 2 then goFar(d) end
      end
    end
  end
  for i = #bodies, 1, -1 do
    local b = bodies[i]
    if b.busy == 'new' and not screen and (b.x - x) ^ 2 + (b.y - y) ^ 2 < clear ^ 2 then startOver(b) end
  end
  if new and mind and phase == 'ready' then
    freshFor = 0.3
    crowd:fill(S, crowdLib.CLEAR, mayStand, M.comeFirst)
    M.checkIn = 1.5
  end
end

local function watchPlayer(me, dt)
  local x, y, z, id = me.x, me.y, me.z, me.id
  if id and getObjectByID(id) then x, y, z = be:getObjectPositionXYZ(id) end -- map.objects can be a frame behind
  local o = id and map.objects[id]
  local damage = o and o.damage or 0
  local far = was.x and sqrt((x - was.x) ^ 2 + (y - was.y) ^ 2) or 0
  local jumped = far > JUMP + abs(me.speed or 0) * dt * 1.5
  local reset = id == was.id and damage < (was.damage or 0) - 1 -- damage only goes down when the car is made new
  if was.x and (jumped or reset) and not (id and byId[id]) then
    S.me.x, S.me.y, S.me.z = x, y, z
    land(x, y, z, far > NEW_FAR)
  end
  was.x, was.y, was.id, was.damage = x, y, id, damage
end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

local function thing(id, kind)
  local t = known[id]
  if not t then
    local veh = getObjectByID(id)
    t = {id = id, long = 4.8, wide = 2, dx = 0, dy = 1, speed = 0}
    if veh then t.long, t.wide = veh:getInitialLength() or 4.8, veh:getInitialWidth() or 2 end
    known[id] = t
  end
  t.kind = kind
  return t
end

local function setThing(t, x, y, z, dx, dy, speed)
  local len = sqrt(dx * dx + dy * dy)
  if len > 0.05 then t.dx, t.dy = dx / len, dy / len end
  t.x, t.y, t.z, t.speed = x, y, z, speed
end

-- The middle of a car. The game's own point of a car can be a metre in front of it and half a metre to the side: the player's pickup counted as
-- 0.6 m further left than it was, and whoever came the other way braked for a car that was not there. The police already come with their middle
function M.middle(id, x, y)
  if id and getObjectByID(id) then
    local cx, cy = be:getObjectOOBBCenterXYZ(id)
    if cx and (cx - x) ^ 2 + (cy - y) ^ 2 < 25 then return cx, cy end
  end
  return x, y
end

local isCop = {}
local function gather(now, dt)
  local list, n = S.things, 0
  local me = now.me
  if me then
    local t = me.id and thing(me.id, 'me') or meCopy
    t.kind, t.long, t.wide = 'me', t.long or 0.8, t.wide or 0.8
    local x, y = M.middle(me.id, me.x, me.y)
    setThing(t, x, y, me.z, me.dx or 0, me.dy or 1, abs(me.speed or 0))
    if not t.dx then t.dx, t.dy = 0, 1 end
    S.me = t
    n = n + 1
    list[n] = t
  end
  table.clear(isCop)
  local cops = now.cops or none
  for i = 1, #cops do
    local c = cops[i]
    if c.id and not byId[c.id] and not (me and c.id == me.id) then
      local t = thing(c.id, 'cop')
      setThing(t, c.x, c.y, c.z, c.dx or 0, c.dy or 1, abs(c.speed or 0))
      t.siren, t.keep = c.siren and true or false, true
      isCop[c.id] = true
      n = n + 1
      list[n] = t
    end
  end
  lookIn = lookIn - dt
  if lookIn <= 0 then -- everything else that stands or drives around here
    lookIn = 0.2
    local k = 0
    for id, o in pairs(map.objects) do
      if not byId[id] and not isCop[id] and not (me and id == me.id) and o.pos and me and (o.pos.x - me.x) ^ 2 + (o.pos.y - me.y) ^ 2 < 900 * 900 then
        local t = thing(id, 'other')
        t.keep, t.siren = now.keep and now.keep[id] and true or false, nil
        k = k + 1
        others[k] = t
      end
    end
    for i = k + 1, #others do others[i] = nil end
  end
  for i = 1, #others do
    local t = others[i]
    if not isCop[t.id] and not byId[t.id] then
      t.race = t.id == now.racer or nil -- somebody races the player in this car: they make room for him as well
      local o = map.objects[t.id]
      if o and o.pos then local x, y = M.middle(t.id, o.pos.x, o.pos.y) setThing(t, x, y, o.pos.z, o.dirVec.x, o.dirVec.y, sqrt(o.vel.x ^ 2 + o.vel.y ^ 2)) end
      if t.x then
        n = n + 1
        list[n] = t
      end
    end
  end
  for i = n + 1, #list do list[i] = nil end
  S.cops = #cops
  S.racing = now.racer
  S.chase, S.heat, S.clouds, S.oil, S.ease, S.share = now.chase and true or false, now.heat, now.clouds, now.oil, now.ease or 0, now.share
end

local function checkNight(dt)
  nightIn = nightIn - dt
  if nightIn > 0 then return end
  nightIn = 2
  local time = core_environment and core_environment.getTimeOfDay and core_environment.getTimeOfDay()
  local dark = false
  if time and time.time and core_solarTimeOfDay then
    local from, to = core_solarTimeOfDay.getSolarNightWindow(time)
    dark = from ~= nil and to ~= nil and not (time.time < from or time.time > to)
  end
  night = dark
end

local function changeLights() -- dusk and dawn: a few copies per frame change to the other shape
  local which, n, D = night and 'night' or 'day', 0, mind.drivers
  for i = 1, #D do
    local d = D[i]
    if d.copy and d.copy.which ~= which then
      local x, y, z, slope = d.x, d.y, nil, d.slope or 0
      if d.copy.shown then z = height(d) end
      takeCopy(d)
      if not giveCopy(d, d.model) then noCopies('the lights') return end
      if z then place(d.copy, x, y, z, d.hx, d.hy, slope) end
      n = n + 1
      if n >= 2 then return end
    end
  end
end

local crash = {}
local function checkCrashes()
  for i = #bodies, 1, -1 do
    local b = bodies[i]
    local d, o = b.driver, map.objects[b.id]
    if d and o then
      local now = o.damage or 0
      b.first = b.damage and b.first or now
      local jump = now - (b.damage or now)
      b.damage, b.hurt = now, now - b.first
      if b.since > 1 and (jump > WORN or o.dirVecUp.z < 0.3 and d.mode ~= 'wreck') then
        mind:crash(d.x, d.y, d.z, d, b.hurt > WRECKED or o.dirVecUp.z < 0.3)
        crash.id, crash.key, crash.kind, crash.x, crash.y, crash.z, crash.damage, crash.by = b.id, d.key, d.shows or d.role, d.x, d.y, d.z, jump, nil
        local best = 9 * 9
        for k = 1, #S.things do
          local t = S.things[k]
          local d2 = (t.x - d.x) ^ 2 + (t.y - d.y) ^ 2
          if d2 < best then best, crash.by, crash.byId = d2, t.kind, t.id end
        end
        for k = 1, #listeners do try('telling about a crash', listeners[k], crash) end
      end
    end
  end
end

local function watchRed(dt) -- has the player just driven over a red light?
  redIn = redIn - dt
  if redIn > 0 then return end
  redIn = 0.1
  local me, e = S.me, red.e
  if e and me.speed > 2 then
    local s, lat = roadLib.project(e, me.x, me.y)
    local line = e.len - max(e.b.r, 2.5)
    if red.s < line and s >= line and s < line + 30 and abs(lat) < roadLib.half(e, e.len) + 3 and red.light == 'stop' then red.till = mind.time + 1.5 end
  end
  local s
  e, s = net:closest(me.x, me.y, me.z, me.dx, me.dy, 3)
  red.e, red.s, red.light = e, s, e and M.light(e.a.id, e.b.id) or nil
end

local function report()
  local n, k, D, mx, my = 0, 0, mind.drivers, S.me.x, S.me.y
  for i = 1, #D do
    local d = D[i]
    if d.x and not d.unseen then
      local r2 = (d.x - mx) ^ 2 + (d.y - my) ^ 2
      if r2 < 750 * 750 then
        n = n + 1
        local c = carPool[n]
        if not c then c = {} carPool[n] = c end
        c.key, c.id, c.x, c.y, c.z, c.dx, c.dy, c.speed, c.length, c.width = d.key, d.body and d.body.id or nil, d.x, d.y, d.z, d.hx, d.hy, d.v, d.length, d.width
        c.kind, c.model, c.real = d.shows or d.role, d.named or d.model and d.model.name or nil, d.body ~= nil
        carList[n] = c
        if r2 < 200 * 200 or d.body then
          k = k + 1
          nearList[k] = c
        end
      end
    end
  end
  for i = n + 1, #carList do carList[i] = nil end
  for i = k + 1, #nearList do nearList[i] = nil end
end

function M.freeBodies() local n = 0 for _, b in ipairs(bodies) do if idle(b) and not b.lent then n = n + 1 end end return n end
local function everyMinute(dt)
  if M.checkIn then
    M.checkIn = M.checkIn - dt
    if M.checkIn <= 0 then
      M.checkIn = nil
      if copiesOn and not M.checked then M.checked = true try('looking at a copy', sizeOfOne) end
    end
  end
  seen.minute = seen.minute - dt
  if seen.minute > 0 then return end
  seen.minute = 60
  local function part(d, how) return d and string.format('%.0f m, %s', d, how) or 'none' end
  log('I', logTag, string.format('Traffic: nearest car that appeared in the last minute: %s; that vanished: %s. %d drivers, %d around the player, %d hit as a copy, %d behind buildings and not drawn, %.2f ms per frame',
    part(seen.came, seen.cameHow), part(seen.went, seen.wentHow), crowd.count, #mind.drivers, counts.removed, S.cover.n, cost))
  local t, near = turnedReal, 0
  for i = 1, #mind.drivers do if mind.drivers[i].role == 'patrol' then near = near + 1 end end
  log('I', logTag, string.format('Traffic: %d copies turned real, on average %.0f m away, %d of them closer than 50 m (%d waited under their copy until nobody looked, %d changed close up in view); the nearest in view %s. %d real cars turned into copies, %d turned real again within 15 s. %d under the copy of another model, %d never complete, %d bodies free, %d patrols near, %d on the map; %d copies changed their model far away, %d left because they stood in another car',
    t.n, t.n > 0 and t.sum / t.n or 0, t.close or 0, t.veiled or 0, t.shown or 0, t.least and string.format('%.0f m at %.0f km/h: %s', t.least, t.speed, t.why) or 'none', t.away, t.back, t.disguised or 0, t.patchy or 0, M.freeBodies(), near, M.patrols or 0, counts.replanned or 0, counts.stacked or 0))
  counts.replanned, counts.stacked = nil, nil
  M.lastReal = t
  turnedReal = {n = 0, sum = 0, away = 0, back = 0}
  seen.lastCame, seen.lastWent = seen.came, seen.went
  seen.came, seen.went = nil, nil
end

function lostCar(b) -- somebody has deleted it
  local d = b.driver
  stopRiding(b)
  forget(b)
  if not d then return end
  d.body, d.real = nil, false
  if d.foreignBody == b then
    d.foreignBody = nil
    gone(d)
  else relocate(d) end
end

local function moveOn(dt)
  for i = #leaving, 1, -1 do
    local b = leaving[i]
    b.busy = b.busy - 1
    if b.busy <= 0 then
      table.remove(leaving, i)
      rest(b)
    end
  end
  for i = #bodies, 1, -1 do
    local b = bodies[i]
    local d = b and b.driver
    if d then
      local o = map.objects[b.id]
      local x, y, z = be:getObjectPositionXYZ(b.id)
      if not x or not getObjectByID(b.id) then lostCar(b)
      else
        local fx, fy = d.hx, d.hy
        if o and b.since > 0.1 then fx, fy = o.dirVec.x, o.dirVec.y end
        local len = max(0.05, sqrt(fx * fx + fy * fy))
        fx, fy = fx / len, fy / len
        local vx, vy = be:getObjectVelocityXYZ(b.id)
        mind:sync(d, x + fx * b.front + fy * b.right, y + fy * b.front - fx * b.right, z, fx, fy, vx * fx + vy * fy, dt)
      end
    end
  end
  mind:update(dt, S)
  if copiesOn then driveThrough() end
  comeAndGo(dt)
  if M.patrols then patrol.watch(dt) end
  if copiesOn then M.watchRacers(dt) end
  lookForWays()
  for i = #mind.arrived, 1, -1 do
    local d = mind.arrived[i]
    mind.arrived[i] = nil
    if crowd.all[d.key] == d then finished(d, true) end
  end
  swapIn = swapIn - dt
  if swapIn <= 0 then swapIn = 0.05 assign() end
  M.planIn = (M.planIn or 0) - dt
  if M.planIn <= 0 and copiesOn then M.planIn = 0.3 M.planAhead() end
  if copiesOn then changeLights() end
  crashIn = crashIn - dt
  if crashIn <= 0 then crashIn = 0.15 checkCrashes() end
  watchRed(dt)
end

function update(dtReal, dtSim, now)
  M.age = M.age + dtReal
  gather(now, dtReal)
  if not S.me then return end
  readCamera()
  watchPlayer(now.me, dtReal)
  freshFor = max(0, freshFor - dtReal)
  S.dark, S.fresh = screen, freshFor > 0
  if now.me.id and byId[now.me.id] then -- the player has taken one of ours
    local body = byId[now.me.id]
    command(body, 'ai.setMode("disabled") electrics.set_warn_signal(false) electrics.horn(false)')
    lostCar(body)
  end
  if now.keep then
    for id in pairs(now.keep) do -- the police have one of ours that was never lent
      local body = byId[id]
      if body and not body.busy and not body.lent then lostCar(body) end
    end
  end
  checkNight(dtReal)
  if screen then
    screenTime = screenTime + dtReal
    if screenTime > PATIENCE then
      trouble('getting ready', 'it takes too long')
      jobs, waitLend = {}, 1e9
      for i = #bodies, 1, -1 do if bodies[i].busy == 'new' then rest(bodies[i]) end end
      if phase == 'copies' then noCopies('it takes too long') phase = 'ready' fillStreets() end
      if phase ~= 'cars' then lightUp() end
    end
  end
  if phase ~= 'ready' then getReady(dtReal)
  elseif jobs[1] or M.settling > 0 then makeCars(dtReal) end -- police cars that came later
  if not mind or phase ~= 'ready' then return end

  local dt = min(dtSim, 0.1)
  if dt > 0 then moveOn(dt) end
  local D = mind.drivers
  for i = 1, #D do
    local d = D[i]
    if d.body and dt > 0 then drive(d.body, d, dt) end
    if d.copy and d.x then draw(d, dt) end
  end
  if not screen and dt > 0 then S.cover:step(dt, eye, D) end
  ride(dt)
  if props.placed ~= props.n and not props.put() then props.placed = props.n end
  report()
  everyMinute(dt)
end
end

---------------------------------------------------------------------------------------------------
-- For the others. A key that is not there any more is no fault: nothing happens
---------------------------------------------------------------------------------------------------

-- the traffic light at the end of the road from node a to node b
function M.light(a, b)
  local all = core_trafficSignals and core_trafficSignals.getMapNodeSignals and core_trafficSignals.getMapNodeSignals()
  local list = all and all[a] and all[a][b]
  local action = list and list[1] and list[1].action
  return action == 2 and 'stop' or action == 1 and 'slow' or nil
end

function M.start(o)
  if on then return true end
  o = o or {}
  if gameplay_traffic and gameplay_traffic.getState() ~= 'off' then return false end -- the game's own traffic is on: not both
  local graph = map.getGraphpath()
  if not graph or not graph.graph then return false end
  opt = {cars = floor(clamp(o.cars or 12, 0, 16)), copies = floor(clamp(o.copies or COPIES, 0, 200)), racers = floor(clamp(o.racers or 4, 0, 6)), patrols = o.patrols, prepare = o.prepare, ready = o.ready}
  if opt.cars == 0 then opt.copies = 0 end -- copies need real cars to turn into
  opt.racers, opt.full = opt.cars >= 7 and opt.racers or 0, opt.cars >= 10 and opt.copies > 0 and floor(clamp(o.full or 4, 0, 4)) or 0
  opt.real = opt.copies > 0 and max(1, min(12, opt.cars - 2)) or opt.cars -- at the same time: some to spare
  net = roadLib.new(graph.graph, graph.positions, graph.radius, map.getRoadRules().rightHandDrive and -1 or 1)
  failed, bodies, byId, known, jobs, ranked, leaving, taken, riding, searches, leavers = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
  models, lentModels, others = {}, {}, {}
  copiesOn, whyNoCopies = false, opt.copies == 0 and 'off' or 'not ready yet'
  night, nightIn, lookIn, swapIn, crashIn, slowIn, redIn, screenTime, waitLend, cost = false, 0, 0, 0, 0, 0, 0, 0, 0, 0
  M.spawnIn, M.noSpot, M.turn, M.jobs, M.settling, M.copiesPart, M.age, M.share = 0, 0, 0, 0, 0, 0, 0, 0
  M.patrols, M.lendLater, M.checkIn, M.checked, M.boxOk = nil, nil, nil, nil, nil
  S.me, S.things, S.cops = nil, {}, 0
  was, freshFor, counts, seen, red = {}, 0, {removed = 0, ghosts = 0, swapped = 0, disguised = 0}, {minute = 60}, {}
  turnedReal, props.list, props.placed, patrol.lookIn, patrol.next, patrol.here = {n = 0, sum = 0, away = 0, back = 0}, {}, props.n, 0, 10 + random() * 30, false
  on, phase, screen = true, opt.cars > 0 and 'roads' or 'none', o.screen and true or false
  if screen then opt.ready = nil
  elseif opt.prepare and phase == 'roads' then screen = try('the black screen', opt.prepare) ~= false and not failed['the black screen'] end
  if phase == 'none' then lightUp() end
  return true
end

function M.stop()
  if not on then return end
  on = false
  lightUp()
  for _, b in ipairs(bodies) do
    local veh = getObjectByID(b.id)
    if veh then
      if b.lent or b.foreign then -- not ours: hidden, whoever it belongs to takes it back
        veh:setMeshAlpha(1, '')
        veh:setActive(0)
      else try('removing a car', veh.delete, veh) end
    end
  end
  for _, t in pairs(taken) do -- ours, but somebody else has it: it goes with us
    local b = t.body
    local veh = not b.lent and not b.foreign and getObjectByID(b.id)
    if veh then try('removing a car', veh.delete, veh) end
  end
  for _, r in ipairs(riding) do try('removing a copy', copyLib.delete, r.copy) end
  for _, p in pairs(props.list) do if p.copy then try('removing a parked car', copyLib.delete, p.copy) end end
  props.list, props.placed = {}, props.n
  if mind then for _, d in ipairs(mind.drivers) do if d.copy then try('removing a copy', copyLib.delete, d.copy) end end end
  for _, list in ipairs({models, lentModels}) do
    for _, m in pairs(list) do
      for _, free in pairs(m.free) do for _, c in ipairs(free) do try('removing a copy', copyLib.delete, c) end end
    end
  end
  try('removing the copies', copyLib.stop)
  net, mind, crowd, models, lentModels, bodies, byId, known, jobs, ranked, leaving, taken, riding, searches, leavers = nil, nil, nil, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
  for i = #carList, 1, -1 do carList[i] = nil end
  for i = #nearList, 1, -1 do nearList[i] = nil end
  S.me, S.things, red = nil, {}, {}
  others = {}
  phase, copiesOn = 'off', false
end

local arg1, arg2, arg3
local function frame() update(arg1, arg2, arg3) end
function M.update(dtReal, dtSim, now)
  if not on or phase == 'none' then return end
  local t0 = clock()
  arg1, arg2, arg3 = dtReal, dtSim, now
  local ok, err = xpcall(frame, debug.traceback)
  cost = cost * 0.97 + (clock() - t0) * 1000 * 0.03
  if ok then
    M.bad = 0
  else
    trouble('every frame', err)
    M.bad = (M.bad or 0) + 1
    if M.bad > 20 then -- better no traffic than a broken one
      log('E', logTag, 'Traffic is off: ' .. tostring(err))
      M.stop()
      M.bad = 0
    end
  end
end

function M.isOn() return on end
function M.inside() return mind, net, S end -- for roadview.lua, which only looks
function M.isReady() return on and (phase == 'ready' or phase == 'none') and not screen end
function M.isOurs(id) return byId[id] ~= nil end
-- fn(c): c = {id, key, kind, x, y, z, damage, by = 'me', 'cop', 'other' or nil, byId}. The same table every time: keep nothing of it
function M.onCrash(fn) listeners[#listeners + 1] = fn end

-- how far it is, 0 to 1, and what it does now. 1 only when everything is there
function M.progress()
  if not on or M.isReady() then return 1, 'Ready' end
  if phase == 'roads' then return 0.02, 'Reading the roads' end
  if phase == 'cars' then
    local all = max(1, M.jobs)
    local part = clamp((all - #jobs - M.settling * 0.5) / (opt.patrols and not M.patrols and all + 4 or all), 0, 1) -- the police cars are still to come
    M.share = max(M.share, 0.05 + 0.75 * part)
    if not jobs[1] and M.settling == 0 then return M.share, 'Waiting for the police cars' end
    return M.share, string.format('Building traffic: %d of %d', min(all, all - #jobs - M.settling + 1), all)
  end
  M.share = max(M.share, 0.82 + 0.16 * M.copiesPart)
  return M.share, 'Filling the streets'
end

-- Everybody within 750 m: {key, id = nil for a copy, x, y, z, dx, dy, speed, length, width, kind, model, real}. The same tables every frame
function M.cars() return carList end
-- the same, but only those within 200 m and the real ones: enough for whoever has to steer round them
function M.near() return nearList end
function M.nearest(kind, x, y, reach)
  local best, dist = nil, (reach or 750) ^ 2
  for i = 1, #carList do
    local c = carList[i]
    local d2 = (c.x - x) ^ 2 + (c.y - y) ^ 2
    if (not kind or c.kind == kind) and d2 < dist then best, dist = c, d2 end
  end
  return best
end
function M.where(key) -- at any distance
  local d = crowd and crowd.all[key]
  if d and d.x then return d.x, d.y, d.z end
end
function M.racer(key)
  local d = crowd and crowd.all[key]
  if not d or d.role ~= 'racer' then return end
  d.about = d.about or {}
  d.about.style, d.about.model, d.about.ratio, d.about.holds = d.wild and 'wild' or 'calm', d.model and d.model.name, d.ratio, d.model and d.model.holds
  d.about.folder, d.about.config = d.model and d.model.folder, d.model and d.model.config
  return d.about
end
function M.tell(key, text)
  local d = crowd and crowd.all[key]
  if d and d.body then command(d.body, text) return true end
  return false
end

---------------------------------------------------------------------------------------------------
-- Police cars that are lent to the traffic, cars somebody takes and gives back
---------------------------------------------------------------------------------------------------

local function policeModel(car, veh)
  local m = lentModels[car]
  if not m then
    local folder = veh.getJBeamFilename and veh:getJBeamFilename() or 'common'
    m = newModel('police_' .. tostring(car):gsub('[^%w_]', '_'), 'patrol', folder)
    m.own = true
    if opt.copies > 0 then copyLib.onDisk(m) end
    lentModels[car] = m
  end
  return m
end

local function driverBack(id) -- somebody keeps the car: its driver goes on somewhere far away, or there is one less of them each time
  local t = taken[id]
  taken[id] = nil
  local d = t and t.driver
  if not d or d.extra or not mind or crowd.all[d.key] then return end
  mind:resume(d)
  crowd:back(d)
  crowd:send(d, S.me or d)
end

-- {{id, car = its kind, length, width}}: police cars of the garage, hidden. The traffic uses them for its patrols until reclaim()
function M.lend(list)
  if not on or not list then return false end
  if not mind then -- the roads are not known yet
    M.lendLater = M.lendLater or {}
    for _, c in ipairs(list) do M.lendLater[#M.lendLater + 1] = c end
    return true
  end
  for _, c in ipairs(list) do
    local veh = c.id and getObjectByID(c.id)
    if taken[c.id] then driverBack(c.id) end -- it was in a chase and has been in the garage since
    if veh and not byId[c.id] then
      local m = policeModel(c.car or 'police', veh)
      local body = {id = c.id, car = c.car, model = m, lent = true, out = false, since = 0, still = 0, up = 0.3, front = 0, right = 0, length = c.length or 4.9, width = c.width or 1.95}
      bodies[#bodies + 1], byId[c.id] = body, body
      m.stock = m.stock + 1
      if m.known then measuredBefore(body, m.known) end
      if not m.known or opt.copies > 0 and not m.day and not m.bad then
        body.waiting = true
        jobs[#jobs + 1] = body
        M.jobs = M.jobs + 1
      else hasShape(m) end
    end
  end
  addPatrols()
  for _, m in pairs(lentModels) do
    if m.day then
      if phase == 'ready' and copiesOn then copyLib.makePaints(m.folder) end
      hasShape(m)
    end
  end
  return true
end

function M.lent()
  local list = {}
  for _, b in ipairs(bodies) do if b.lent then list[#list + 1] = {id = b.id, car = b.car, out = b.out} end end
  return list
end

local function letGo(body) -- not in the traffic any more. Its driver, if it still has one, goes on as a place on a road
  local d = body.driver
  if d then
    if d.foreignBody then return gone(d) end
    goFar(d)
  end
  if d and d.extra and not d.goal and not d.seek then gone(d) end
  rest(body)
  forget(body)
end

-- May whoever owns this car have it back now? true: it does not belong to the traffic any more. false: somebody near the player drives it
function M.reclaim(id)
  local body = byId[id]
  if not on or not body then
    if on and taken[id] then driverBack(id) else taken[id] = nil end
    return true
  end
  if not getObjectByID(id) then lostCar(body) return true end
  if body.busy then return false end
  local d = body.driver
  if not d and body.foreign then -- its driver is far away
    for _, o in pairs(crowd.all) do if o.foreignBody == body then d = o break end end
    if d then gone(d) end
    if byId[id] then forget(body) end
    return true
  end
  if not d then
    if body.keptFor and crowd.all[body.keptFor.key] == body.keptFor then return false end -- somebody stands at an accident with it
    for i = #jobs, 1, -1 do if jobs[i] == body then table.remove(jobs, i) end end
    forget(body)
    return true
  end
  local r2 = far2(d)
  if r2 < LEAVE_UNSEEN ^ 2 or r2 < WRECK_GOES ^ 2 and sees(d.x, d.y, d.z, d.hx, d.hy) then return false end
  letGo(body)
  return true
end

-- A racer needs a car of his own model, not any other one under his copy. When somebody else drives it, they get another one. false: it cannot be had now.
-- (Six times in a row the player heard "He's in", and nothing came: an ordinary driver sat in the only Bolide, under the copy of another car.)
function M.ownBody(d)
  if d.foreignBody or d.body and not d.body.disguise then return true end
  if not d.model then return false end
  finishLeaving()
  if not freeBody(d.model) then
    for _, o in ipairs(mind.drivers) do
      local b = o ~= d and o.body
      if b and b.model == d.model and not b.busy and not b.foreign and not o.kept then
        local moves = o.mode == 'drive' or o.mode == 'aside' or o.mode == 'pull' or o.mode == 'wait'
        if mayBeCopy(o, true) or moves and (b.disguise or b.veiled) and not o.lost then toCopy(o) finishLeaving() break -- its copy is what everybody sees anyway
        elseif not o.named and hidden(o) then relocate(o) break end
      end
    end
  end
  if not freeBody(d.model) then return false end
  if d.body then
    if not toCopy(d) then return false end
    finishLeaving()
  end
  return true
end
-- Can he race: is his own car there, or can he have it at once?
function M.raceReady(key)
  local d = crowd and crowd.all[key]
  if not d or not S.me or phase ~= 'ready' then return false end
  if d.role ~= 'racer' or not d.fi and not d.x then return true end
  if not M.ownBody(d) then return false end
  if not d.body and not d.foreignBody and d.x and not d.unseen and not occupied(d) then toReal(d, freeBody(d.model)) end
  return true
end

-- This driver leaves the traffic and its car belongs to the caller: nobody steers it any more. nil when there is no car for it
function M.take(key)
  local d = crowd and crowd.all[key]
  if not d or not S.me or phase ~= 'ready' then return end
  local body = d.body
  if body and body.disguise then -- another car is under its copy: whoever takes it wants the right one
    if d.role == 'racer' then
      if not M.ownBody(d) then return end
      body = nil
    elseif freeBody(d.model) and toCopy(d) then
      finishLeaving()
      body = nil
    end
  elseif not body and d.role == 'racer' and d.x and not M.ownBody(d) then return end
  if not body then
    if d.foreignBody then
      if d.fi then comeNear(d, true) end
      body = d.body
    else
      if occupied(d) then return end
      body = d.police and bodyFor(d) or d.role == 'patrol' and freePolice(true) or not d.police and d.role ~= 'patrol' and d.model and freeBody(d.model) or nil
      if not body and d.role ~= 'patrol' and not d.police and d.model then -- from somebody who does not need it as much
        for _, o in ipairs(mind.drivers) do
          if o.model == d.model and mayBeCopy(o, true) and not o.named and o.role == 'civil' then
            toCopy(o)
            finishLeaving()
            body = freeBody(d.model)
            break
          end
        end
      end
      if not body then return end
      if d.fi then
        crowd:wake(d)
        if d.model and d.model.day and copiesOn then settleModel(d, d.model) end
      end
      if not toReal(d, body) then return end
    end
    if not body then return end
  end
  command(body, 'ai.setMode("disabled")')
  uncount(d)
  d.body, d.real, d.whenDone, d.seek, d.foreignBody = nil, false, nil, nil, nil
  crowd:drop(d)
  forget(body)
  body.driver, body.out, body.busy, body.keptFor = nil, true, nil, nil
  taken[body.id] = {body = body, driver = d}
  return body.id, d.x, d.y, d.z, d.hx, d.hy, d.v
end

-- A car that stands or drives there goes on as a driver from where it is. Stop your own steering first. kind: 'civil', 'patrol', 'racer' or 'actor'.
-- spec: {car = its kind, length, width}, for a car that has never been in the traffic
function M.giveBack(id, kind, spec)
  local veh = getObjectByID(id)
  if not on or not mind or not S.me or not veh then return end
  if byId[id] and byId[id].driver then return byId[id].driver.key end
  if byId[id] then letGo(byId[id]) end
  local was2 = taken[id]
  taken[id] = nil
  local body, d = was2 and was2.body, was2 and was2.driver
  if not body then
    body = {id = id, car = spec and spec.car, since = 0, still = 0}
    estimate(body, veh)
    body.length, body.width, body.measured = spec and spec.length or body.length, spec and spec.width or body.width, true
    if kind == 'patrol' then
      body.lent = true
      body.model = policeModel(body.car or 'police', veh)
    else body.foreign = true end
  end
  local o, f = map.objects[id], veh:getDirectionVector()
  local p, x, y = veh:getPosition(), be:getObjectOOBBCenterXYZ(id)
  local len = max(0.05, sqrt(f.x * f.x + f.y * f.y))
  local hx, hy = f.x / len, f.y / len
  local vx, vy = be:getObjectVelocityXYZ(id)
  local e, s, lat = net:closest(x, y, p.z, hx, hy, 6)
  if not e then e, s, lat = net:nearest(x, y, p.z, 400, hx, hy) end
  local lost = not e
  if lost then e, s = crowd:place(nil, nil, nil, nil, 30) lat = 0 end
  if not e then return end
  if d and not d.foreignBody and not body.foreign then
    mind:refresh(d, e, s, 1)
    crowd:back(d)
  else
    d = crowd:add(e, s, 1, body, kind == 'racer' and 'racer' or kind == 'patrol' and 'patrol' or kind == 'civil' and 'civil' or 'actor')
    d.extra, d.model, d.ratio = true, body.model, body.model and body.model.ratio
    newPaint(d)
    if body.foreign then d.foreignBody = body
    elseif not (d.model and d.model.day and copiesOn) then d.noShape = true end
  end
  crowd:wake(d)
  if d.model and not body.foreign then settleModel(d, d.role == 'patrol' and body.model or d.model) end
  d.x, d.y, d.z, d.hx, d.hy, d.lat, d.latWant = x, y, p.z, hx, hy, lat, lat
  d.v, d.lost, d.unseen = max(0, vx * hx + vy * hy), lost, nil
  d.body, d.real, d.length, d.width = body, true, body.length, body.width
  bodies[#bodies + 1], byId[id] = body, body
  body.out, body.driver, body.since, body.hold, body.orderIn, body.wish, body.busy, body.waiting = true, d, 0.2, 0, 0, nil, nil, nil
  body.first, body.damage, body.hurt = 0, o and o.damage or 0, o and o.damage or 0
  body.hazard, body.horn, body.lit, body.ref = nil, nil, nil, nil
  veh.playerUsable = false
  veh:queueLuaCommand('ai.setMode("disabled") electrics.horn(false) electrics.set_warn_signal(false) input.event("throttle", 0, FILTER_DIRECT) input.event("brake", 0, FILTER_DIRECT) input.event("parkingbrake", 0, FILTER_DIRECT) ' .. GAS)
  if body.lent then veh:queueLuaCommand(looks.beacon(0)) end
  return d.key
end

---------------------------------------------------------------------------------------------------
-- Somebody shall do something
---------------------------------------------------------------------------------------------------

-- how: {speed = times its usual speed, reckless = overtakes and takes bends fast, urgent = lights and rights of way do not count, siren, drunk,
-- done = fn(key, true when it got there)}. There it stops and waits
function M.goTo(key, x, y, z, how)
  local d = crowd and crowd.all[key]
  if not d then return false end
  how = how or none
  local e, s = net:nearest(x, y, z or d.z, 60)
  if not e then e, s = net:nearest(x, y, z or d.z, 500) end
  if not e then return false end
  for i = #leavers, 1, -1 do if leavers[i] == d then table.remove(leavers, i) end end
  local sirenBefore = d.siren
  if standing(d) then setOff(d) else mind:resume(d) end
  d.boost, d.rush, d.urgent, d.siren, d.drunk = how.speed or 1, how.reckless or nil, how.urgent or nil, how.siren or nil, how.drunk or nil
  d.whenDone, d.away = how.done, nil
  if d.body and (d.siren or sirenBefore) then command(d.body, looks.beacon(d.siren and 2 or 0)) end
  d.seek = {d = d, e = e, s = s, tries = 0}
  searches[#searches + 1] = d.seek
  return true
end

-- on = true: somebody races this driver. It never makes room for the player or sirens, keeps its real car and is never sent away
function M.keepFor(key, on)
  local d = crowd and crowd.all[key]
  if not d then return false end
  d.kept = on and true or nil
  if on and (d.mode == 'aside' or d.mode == 'pull' or d.mode == 'stop') then mind:resumeDrive(d) end
  log('I', logTag, string.format('Traffic: #%s %s', tostring(key), on and 'is kept for a race' or 'drives for itself again'))
  return true
end

function M.free(key) -- drives about like everybody else
  local d = crowd and crowd.all[key]
  if not d then return false end
  d.whenDone = nil
  local loud = d.siren
  if standing(d) then setOff(d) else mind:resume(d) end
  if loud and d.body then command(d.body, looks.beacon(0)) end
  if d.police then
    d.police.keptFor, d.police, d.role = nil, nil, 'patrol'
  end
  return true
end

function M.wait(key, seconds) -- somebody who stands there after a crash stays for so long
  local d = crowd and crowd.all[key]
  if d and d.mode == 'stop' then d.till = max(d.till or 0, mind.time + seconds) end
end

-- for the events: can nobody see it go from there? From 150 m on: whoever was stopped shall not stand there for ever
function M.hidden(x, y, z, dx, dy) return S.me ~= nil and mind ~= nil and far2({x = x, y = y}) > 150 ^ 2 and not sees(x, y, z, dx, dy) end
function M.sendAway(key) -- a driver whose car is broken goes on somewhere else with a new one. Only for somebody nobody sees
  local d = crowd and crowd.all[key]
  if not d or d.foreignBody then return false end
  relocate(d)
  return true
end

function M.vanish(key) -- as soon as the player is far away or cannot see it
  local d = crowd and crowd.all[key]
  if not d then return false end
  leavers[#leavers + 1] = d
  return true
end

local function modelNamed(name) -- one of ours that will do for this
  name = tostring(name)
  local taxi, any = name:find('taxi') ~= nil, {}
  for _, m in ipairs(models) do
    if m.name == name then return m end
    if m.day or not copiesOn then
      if taxi and m.name:find('taxi') then return m end
      if m.role == 'civil' and not m.own then any[#any + 1] = m end
    end
  end
  if taxi or name:find('security') then return end -- nothing else looks like one
  return any[1] and any[random(#any)]
end

-- Somebody who stands there for a reason: {model = name, or 'patrol' for one of the lent police cars, or id = a car that is there already,
-- x, y, z, dx, dy, look = {hazards, hood, flat = 'FL', beacon}, kind = 'actor'}
function M.park(o)
  if not on or not mind or not S.me or phase ~= 'ready' or not o or not o.x then return end
  local body, model, police
  if o.id then
    local veh = getObjectByID(o.id)
    if not veh then return end
    if byId[o.id] and not M.reclaim(o.id) then return end
    body = {id = o.id, foreign = true, since = 0, still = 0, worn = true, measured = true}
    estimate(body, veh)
  elseif o.model == 'patrol' then
    police = freePolice()
    if not police or not police.model.day and copiesOn then return end
    model = police.model
  else
    model = modelNamed(o.model)
    if not model or copiesOn and not model.day then return end
  end
  local len = max(0.05, sqrt((o.dx or 0) ^ 2 + (o.dy or 1) ^ 2))
  local hx, hy = (o.dx or 0) / len, (o.dy or 1) / len
  local z = ground(o.x, o.y, o.z or S.me.z)
  local e, s, lat = net:nearest(o.x, o.y, z, 200, hx, hy)
  if not e then return end
  local d = crowd:add(e, s, 1, body or model.size or {length = 4.7, width = 1.9}, 'actor')
  d.extra, d.model, d.named, d.look = true, model, o.id and 'truck' or model.name, o.look
  d.shows = o.kind or 'actor'
  d.mode, d.till, d.v, d.lat, d.latWant = 'park', 1e9, 0, lat, lat
  d.x, d.y, d.z, d.hx, d.hy = o.x, o.y, z, hx, hy
  local ahead, behind = ground(o.x + hx * 2, o.y + hy * 2, z), ground(o.x - hx * 2, o.y - hy * 2, z)
  d.tilt = clamp((ahead - behind) / 4, -0.3, 0.3)
  newPaint(d)
  if body then
    d.foreignBody = body
    bodies[#bodies + 1], byId[o.id] = body, body
  end
  if police then police.keptFor, d.police = d, police end
  if far2(d) < crowdLib.WAKE ^ 2 then comeNear(d, true) end
  return d.key
end

-- A parked car that is only scenery: {car = kind of police car ('cruiser', 'sedan', ...), x, y, z, dx, dy}. Nobody sits in it, it never turns real and
-- one can drive through it. Returns a handle. It may be asked for before the cars are ready: it is there as soon as its shape is
function M.prop(o)
  if not on or not o or not o.x or not o.y or opt.copies == 0 then return end
  local len = sqrt((o.dx or 0) ^ 2 + (o.dy or 0) ^ 2)
  props.n = props.n + 1
  props.list[props.n] = {car = o.car, x = o.x, y = o.y, z = o.z or 0, dx = len > 0.01 and o.dx / len or 0, dy = len > 0.01 and o.dy / len or 1}
  return props.n
end
function M.unprop(handle)
  local p = props.list[handle]
  if not p then return false end
  props.list[handle] = nil
  if p.copy then try('removing a parked car', copyLib.delete, p.copy) end
  return true
end

---------------------------------------------------------------------------------------------------
-- Places
---------------------------------------------------------------------------------------------------

local spots, spotSums = {}, {}
local function standsNear(x, y, r) -- somebody who does not drive on
  for _, d in pairs(crowd.all) do
    if standing(d) and d.x and (d.x - x) ^ 2 + (d.y - y) ^ 2 < r * r then return true end
  end
  for i = 1, #S.things do
    local t = S.things[i]
    if t.speed < 2 and (t.x - x) ^ 2 + (t.y - y) ^ 2 < r * r then return true end
  end
  return false
end

-- A place on the roads. o = {near = {x, y}, min, max, where = 'shoulder', 'lane' or 'road', straight, out = the player cannot see it}
-- Returns x, y, z, dx, dy, width of the road there
function M.spot(o)
  if not mind or not S.me then return end
  o = o or none
  local at = o.near or S.me
  local ax, ay, lo, hi = at.x or at[1], at.y or at[2], o.min or 0, o.max or 1000
  local n = net:near(ax, ay, hi, spots)
  roadLib.sums(spots, n, spotSums)
  local side = net.side
  for _ = 1, 80 do
    local e, s = roadLib.pick(spots, spotSums, n, random())
    if not e then return end
    local lat = roadLib.lane(e, s, 1)
    local x, y, z = roadLib.point(e, s, lat)
    local d2 = (x - ax) ^ 2 + (y - ay) ^ 2
    local ok = d2 >= lo * lo and d2 <= hi * hi and s > e.a.r + 4 and e.len - s > e.b.r + 4 and abs(e.slope) < 0.09
    if ok and (e.a.junction and s < e.a.r + 15 or e.b.junction and e.len - s < e.b.r + 15) then ok = false end
    if ok and o.straight and e.len < 60 then
      local f = roadLib.onward(e, random)
      ok = f ~= nil and roadLib.straight(e, f) > 0.97 and e.dx * f.dx + e.dy * f.dy > 0.97
    end
    if ok and o.where == 'shoulder' then -- half beside the road, where the ground is as high as the road
      local half = roadLib.half(e, s)
      lat = side * (half + 0.1)
      x, y, z = roadLib.point(e, s, lat)
      local x2, y2 = roadLib.point(e, s, lat + side * 0.9)
      if abs(ground(x2, y2, z) - ground(x, y, z)) > 0.25 then
        lat = side * max(0, half - 1.05)
        x, y, z = roadLib.point(e, s, lat)
      end
    end
    if ok and o.out then ok = not inPicture(x, y) or far2({x = x, y = y}) > 600 * 600 end
    if ok and not standsNear(x, y, 30) then 
      local dx, dy = roadLib.dir(e, s)
      return x, y, ground(x, y, z), dx, dy, roadLib.half(e, s) * 2
    end
  end
end

-- What road is it, for somebody at this place who drives this way: {on, limit in m/s, against, width, dist = metres beside its edge, junction,
-- red = the player has just driven over a red light}. The same table every time
local road = {}
function M.road(x, y, z, dx, dy)
  road.on, road.limit, road.against, road.width, road.dist, road.junction, road.red = false, nil, false, nil, nil, false, false
  if not net or not mind then return road end
  local e, s, lat = net:closest(x, y, z, dx, dy, 1.5)
  local wrong = false
  if not e then -- the wrong way into a one-way road?
    e, s, lat = net:closest(x, y, z, -dx, -dy, 1.5)
    wrong = e ~= nil and not e.two and e.dx * dx + e.dy * dy < -0.7
  elseif e.two then wrong = lat * net.side < -0.8 and e.dx * dx + e.dy * dy > 0.7 end
  if e then
    road.on, road.dist = true, max(0, abs(lat) - roadLib.half(e, s))
  else
    e, s, lat, road.dist = net:nearest(x, y, z, 60, dx, dy)
    if not e then return road end
  end
  road.limit, road.width, road.against = e.limit, roadLib.half(e, s) * 2, wrong
  road.junction = (e.a.junction and s < e.a.r + 6 or e.b.junction and e.len - s < e.b.r + 6) and true or false
  road.red = red.till ~= nil and mind.time < red.till and S.me ~= nil and (S.me.x - x) ^ 2 + (S.me.y - y) ^ 2 < 400
  return road
end

-- The police want to put something here (a roadblock, a car from a side road). Sends away who is far off or not seen; true = the place is free
function M.clear(x, y, radius)
  if not on or not mind or not S.me then return true end
  local nobody = true
  finishLeaving()
  for i = #mind.drivers, 1, -1 do
    local d = mind.drivers[i]
    if d and d.x and (d.x - x) ^ 2 + (d.y - y) ^ 2 < radius * radius then
      local r2 = far2(d)
      if crowdLib.free(d) and (r2 > crowdLib.CALM ^ 2 or r2 > LEAVE_UNSEEN ^ 2 and not inPicture(d.x, d.y)) then relocate(d) else nobody = false end
    end
  end
  for i = #bodies, 1, -1 do -- one that is still being made
    local b = bodies[i]
    if b.busy == 'new' and (b.x - x) ^ 2 + (b.y - y) ^ 2 < radius * radius then startOver(b) end
  end
  return nobody
end

-- Somebody is about to put the player there (garage, tow truck): makes the place free before they arrive. Optional: a jump is noticed anyway
function M.arrive(x, y, z) if on and S.me then land(x, y, z, false, true) end end

local info = {}
function M.info()
  info.phase, info.cars, info.ms, info.copies = phase, #bodies, floor(cost * 100) / 100, copiesOn
  info.whyNoCopies = not copiesOn and whyNoCopies or nil
  info.real, info.drivers, info.all = 0, mind and #mind.drivers or 0, crowd and crowd.count or 0
  for _, b in ipairs(bodies) do if b.driver then info.real = info.real + 1 end end
  info.roads = net and #net.edges or 0
  info.failed, info.removed, info.ghosts, info.swapped, info.boxOk = failed, counts.removed, counts.ghosts, counts.swapped, M.boxOk
  info.came, info.went = seen.lastCame or seen.came, seen.lastWent or seen.went
  info.text = string.format('Traffic: %s, %d drivers, %d around the player, %d of them real, %.2f ms%s', phase, info.all, info.drivers, info.real, info.ms, info.whyNoCopies and ', no copies (' .. info.whyNoCopies .. ')' or '')
  return info
end

return M
