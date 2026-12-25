-- Runs the real in-car extension (driver.lua) against stand-ins for the vehicle side of BeamNG.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = 'policecommand/lua/vehicle/?.lua;' .. GAME .. '?.lua;?.lua;' .. package.path
table.clear = require('table.clear'); nop = function() end; log = nop
dofile(GAME .. 'mathlib.lua'); package.loaded.particles = {getMaterialsParticlesTable = function() return {[10] = {name = 'ASPHALT'}, [4] = {name = 'RUBBER'}} end}
objectId = 7
local pos, dir, up, vel, wall, slope = vec3(0, 0, 0.5), vec3(0, 1, 0), vec3(0, 0, 1), vec3(0, 0, 0), nil, 0
local sent, pedals, target, mode, gear = {}, {}, nil, 'disabled', nil
obj = {getDirectionVector = function() return dir end, 
  getFrontPositionXYZ = function() return pos.x, pos.y, pos.z end, getDirectionVectorXYZ = function() return dir.x, dir.y, dir.z end,
  getDirectionVectorUpXYZ = function() return up.x, up.y, up.z end, getVelocityXYZ = function() return vel.x, vel.y, vel.z end,
  getSurfaceHeightBelow = function(_, p) return drop and p.y - pos.y > drop and -20 or 0 end, getInitialWidth = function() return 1.95 end, getInitialLength = function() return 5 end, getStaticFrictionCoef = function() return 0.9 end,
  queueGameEngineLua = function(_, t) local f = assert(loadstring(t), t); setfenv(f, {policecommand_boxTest = {telemetry = function(id, d, r) assert(id == 7); TELE, ROUTE, TELES = d, r, (TELES or 0) + 1 end, unitDoing = nop, jolt = function(id, g) assert(id == 7) JOLT = g; JOLTS = (JOLTS or 0) + 1 end, strength = function(id, p, w) assert(id == 7 and p >= 0 and w > 0) STRONG = true end}})(); if t:find('unitDoing') then sent[#sent + 1] = t end end,
  castRayStatic = function(_, o, d, dist)
    if wall and d.y > 0.01 then local t = (wall - o.y) / d.y if t > 0 and t < dist and math.abs(o.x + d.x * t) < 1.5 then return t end end
    if rail and d.y > 0.01 then local t = (rail - o.y) / d.y; local z = o.z + d.z * t; if t > 0 and t < dist and z > 0.45 and z < 0.75 then return t end end -- a guard rail: air under it and over it
    if side and d.x * side > 0.01 then local t = (side - o.x) / d.x if t > 0 and t < dist then return t end end
    if slope > 0 and d.y > 0.01 then local t = (o.z - (o.y - 5) * slope) / (d.y * slope - d.z) if t > 0 and t < dist then return t end end
    return dist end}
input = {event = function(n, v, f, _, _, _, src) assert(v == v and f == 'FILTER_AI' and src == 'ai'); pedals[n] = v end}
electrics = {values = {gear = 'D', rpm = 900}, set_lightbar_signal = function(v) bar = v end, set_warn_signal = function(v) hazard = v end}
thrusters = {applyVelocity = function(v, dt) pushed = v:length(); assert(dt > 0) end}
ai = {setAggression = function() end, setMode = function(m) mode = m; target = nil end, setSlotTrafficTarget = function() error('the police drive by themselves now') end}
thrusters = thrusters or {}; thrusters.applyAccel = function(a, t) assert(a.x == a.x and t > 0) ACC = a end
wheels = {wheels = {[0] = {}, {isBroken = false}}}; powertrain = {getDevice = function(n) if n == 'gearbox' then return gearboxDev end assert(n == 'mainEngine') return engineDev end}
controller = {mainController = {setGearboxMode = function(m) gear = m end, setAggressionOverride = function(a) HURRY = a end, shiftToGearIndex = function(i) assert(gear == 'realistic', 'direct gears only by hand') lever = i; if not lazy then electrics.values.gear = i == -1 and 'R' or i == 2 and 'D' or 'N' end end}}
local Pursuit, Senses = require('extensions/policecommand/pursuit'), require('extensions/policecommand/senses')
local follow, takeOver = Pursuit.follow, Senses.takeOver -- watch who has the pedals: driving forward ('slotTraffic' here) or manoeuvring ('disabled')
Pursuit.follow = function(e, x, y, v, dt) mode, target = 'slotTraffic', {x, y, 0, v}; return follow(e, x, y, v, dt) end
Senses.takeOver = function() takeOver() mode, target = 'disabled', nil end
local D = dofile('policecommand/lua/vehicle/extensions/policecommand/driver.lua')
local bad = 0
local function check(n, c) print((c and 'ok    ' or 'FAIL  ') .. n) if not c then bad = bad + 1 end end
local function go(sec, x, y, v, push) for _ = 1, sec * 60 do D.drive(x, y, 0, v, push or false); D.updateGFX(1 / 60) end end
D.updateGFX(1 / 60); check('does nothing without orders', target == nil and mode == 'disabled')
vel = vec3(0, 15, 0); go(1, 0, 20, 15); check('clear road: drives straight to the point', target and math.abs(target[1]) < 0.01 and target[4] == 15)
wall = 18; go(1, 0, 20, 15); check('wall ahead: steers away or slows', math.abs(target[1]) > 2 or target[4] < 10); wall = nil; go(2, 0, 20, 15)
slope = 0.25; go(1, 0, 20, 15); check('a hill is not an obstacle', math.abs(target[1]) < 0.01 and target[4] == 15); slope = 0
-- a slow automatic like the one in the game: 1.5 s on the pedal before it changes direction
local gearNow, shifting = 1, 0
local function roll(sec, x, y, v, push, cars) local moved = 0
  for _ = 1, sec * 60 do D.drive(x, y, 0, v, push or false, cars); D.updateGFX(1 / 60)
    local want = mode == 'disabled' and ((pedals.brake or 0) > 0.05 and -1 or (pedals.throttle or 0) > 0.05 and 1 or 0) or (target and target[4] > 0.3 and 1 or 0)
    if want ~= 0 and want ~= gearNow then shifting = shifting + 1 / 60; if shifting > 1.5 then gearNow, shifting = want, 0 end; want = 0 else shifting = 0 end
    if stuckFor and stuckFor(want) then want = 0 end
    local speed = want * 3; vel = dir * speed; pos = pos + vel * (1 / 60); moved = moved + speed / 60; if watch then watch(moved) end end
  return moved end
pos, vel = vec3(0, 0, 0.5), vec3(0, 0, 0); D.off(); D.onReset()
stuckFor = function(want) return want > 0 and pos.y > -0.5 end -- something is in front of it
local least = 0; watch = function(m) least = math.min(least, m) end
roll(8, 5, 20, 10); check(string.format('stuck: waits for the gearbox and really backs out (%.1f m)', -least), least < -3)
check('arcade gearbox while it works the pedals itself', gear == 'arcade')
pos = vec3(0, 0, 0.5); D.off(); D.onReset(); stuckFor = function() return true end; local ways = {}; watch = nil; sent = {}
roll(28, 5, 20, 10); for _, t in ipairs(sent) do local w = t:match(', (%d+), %d+%) end$'); if w ~= '0' then ways[w] = true end end
local n = 0; for _ in pairs(ways) do n = n + 1 end; check('held on all sides: tries ' .. n .. ' different ways', n >= 4)
stuckFor = nil
pos = vec3(0, 0, 0.5); vel = vec3(0, 0, 0); D.off(); D.onReset(); go(0.5, 0, 20, 10, true); go(2, 0, 20, 10, true); check('pushing a car is not being stuck', mode == 'slotTraffic')
sent, wheels.wheels[1].isBroken, engineDev = {}, true, {isDisabled = true}; pos = vec3(0, 0, 0.5); D.off(); D.onReset(); roll(2, 5, 20, 10); check('reports a lost wheel and a dead engine', sent[1]:find(', 11%) end$')); wheels.wheels[1].isBroken, engineDev, stuckFor = false, nil, nil
D.disable(); check('disabled: handbrake on, lights off, hazards on', pedals.parkingbrake == 1 and pedals.throttle == 0 and bar == 0 and hazard == true)
D.onReset(); D.join(2, 12); check('joins again: handbrake off, lights on, rolling', pedals.parkingbrake == 0 and bar == 2 and hazard == false and pushed == 12)
D.off(); go(0.2, 0, -20, 10); check('target behind, slow: turns round with full steering', math.abs(pedals.steering) == 1 and pedals.throttle > 0.3)
D.off(); D.onReset(); vel = vec3(0, 10, 0); go(0.5, 0, -40, 20); check('target behind, fast: handbrake turn', pedals.parkingbrake == 1 and math.abs(pedals.steering) == 1)
D.off(); D.onReset(); drop = 6; go(0.5, 0, -40, 20); check('no handbrake turn towards a drop', pedals.parkingbrake ~= 1); drop = nil
D.off(); D.onReset(); vel = vec3(0, 15, 0); D.drive(0, 60, 0, 15, false, {0, 25, 1, 0, 0, 5}); for _ = 1, 20 do D.drive(0, 60, 0, 15, false, {0, 25, 1, 0, 0, 5}); D.updateGFX(1 / 60) end; check('teammate standing across the road: goes round it or slows', math.abs(target[1]) > 1 or target[4] < 12)
D.off(); D.onReset(); vel = vec3(0, 0, 0); go(0.2, 0, -10, -2); check('backs up when told to', pedals.brake > 0.3 and pedals.throttle == 0)
for _ = 1, 70 do D.updateGFX(1 / 60) end; check('lets go when the orders stop', pedals.brake == 0 and mode == 'disabled')
check('reports to the game side', sent[1] and sent[1]:find('unitDoing%(7'))
check('tells the window about pedals and surroundings (' .. (TELES or 0) .. ' reports)', TELES > 50 and TELE.gear == 'D' and TELE.near and TELE.throttle and TELE.retrace ~= nil)
-- what it sees
do
  local S = require('extensions/policecommand/senses')
  pos, vel, dir = vec3(0, 0, 0.5), vec3(0, 0, 0), vec3(0, 1, 0); S.update(1 / 60)
  rail = 12; check(string.format('sees a guard rail (%.1f m)', S.ray(0, 0, 20)), math.abs(S.ray(0, 0, 20) - 12) < 0.1)
  local far = S.piece(0, 5, 0, 20); check('sees a guard rail further along the way', far and math.abs(far - 7) < 0.1); rail = nil
  slope = 0.25; check('a hill is still no obstacle', S.ray(0, 0, 20) == 20 and S.piece(0, 0, 0, 20) == nil); slope = 0
  side = 3 -- a wall on the right hand side of the car
  check('right is right, also when looking backwards', S.ray(0, 0.8, 20) < 6 and S.ray(0, -0.8, 20) == 20 and S.ray(0, 0.8, 20, true) < 6 and S.ray(0, -0.8, 20, true) == 20); side = nil
  drop = 6; check('sees a drop, a shallow one only when asked for', S.ray(0, 0, 20, false, true) < 9 and S.ray(0, 0, 20, false, 0.5) < 9 and S.ray(0, 0, 20) == 20); drop = nil
end
-- spike strips and orders with things missing
D.off(); D.onReset(); vel = vec3(0, 15, 0)
for _ = 1, 30 do D.drive(0, 60, 0, 15, false, nil, {0, 10, 0, 20, 0, 40}, {-9, 14, 9, 14}, {0, 0, 0, 1, 4, 4}); D.updateGFX(1 / 60) end
check('strip across the whole road: brakes', target and target[4] < 13)
D.off(); D.onReset(); for _ = 1, 10 do D.drive(0, 60, nil, 15); D.updateGFX(1 / 60); D.drive(0, 60, 0, 15, nil, {}, {}, {}, {}); D.updateGFX(1 / 60) end
check('orders without cars, way, strips or road', target and target[4] == 15)
-- quick gear changes
do
  D.off(); D.onReset(); vel = vec3(0, 0, 0); gearboxDev = {type = 'automaticGearbox'}; pos = vec3(0, 0, 0.5); electrics.values.gear = 'D'
  local function back(sec) for _ = 1, sec * 60 do D.drive(0, -10, 0, -2); D.updateGFX(1 / 60) end end
  back(0.1); check('automatic: takes reverse by hand and uses the throttle for it', gear == 'realistic' and lever == -1 and pedals.throttle > 0.2 and pedals.brake == 0)
  vel = vec3(0, 4, 0); D.off(); check('gives the gearbox back in D and arcade', gear == 'arcade' and lever == 2 and pedals.brake == 0)
  back(0.1); check('still rolling forward: brakes first', pedals.brake > 0.2 and pedals.throttle == 0 and lever == 2); D.off()
  vel, lazy = vec3(0, 0, 0), true; electrics.values.gear = 'D'; back(0.9)
  check('the gearbox does not obey: arcade takes over', gear == 'arcade' and pedals.brake > 0.2 and pedals.throttle == 0)
  D.off(); D.onReset(); back(0.1); check('and that car stays in arcade', gear == 'arcade'); lazy = nil
  D.off(); gearboxDev = {type = 'manualGearbox'}; back(0.1); check('any other gearbox: arcade', gear == 'arcade' and pedals.brake > 0.2); D.off(); gearboxDev = nil
end
-- waiting with the engine up, and a start from there
for _, box in ipairs({'automaticGearbox', 'dctGearbox'}) do
  D.off(); D.onReset(); vel, pos = vec3(0, 0, 0), vec3(0, 0, 0.5); gearboxDev = {type = box}; electrics.values.gear, electrics.values.rpm, electrics.values.maxrpm = 'D', 900, 6000
  local low, high, moved = 9999, 0, false
  local function wait(sec, v, start) for i = 1, sec * 60 do D.drive(0, 10, 0, v, false, nil, nil, nil, nil, start); D.updateGFX(1 / 60)
    if gear == 'realistic' and lever == 0 and pedals.parkingbrake == 1 then local e = electrics.values; e.rpm = math.max(900, e.rpm + ((pedals.throttle or 0) * 9000 - 2500) / 60); if start == 1 and i > 60 then low, high = math.min(low, e.rpm), math.max(high, e.rpm) end elseif start == 1 then moved = true end end end
  wait(3, 0, 1)
  if box == 'dctGearbox' then check('dctGearbox: does not rev in neutral, it would not get into gear in time', high < 1500 and gear == 'arcade' and lever == 2 and pedals.parkingbrake == 1 and pedals.throttle == 0)
  else check(string.format('%s: waits in neutral, handbrake on, engine between %.0f and %.0f rpm', box, low, high), not moved and low > 2200 and high > 4000 and high < 5800 and high - low > 500) end
  ACC = nil; wait(0.05, 15, 2); check(box .. ': go: in gear at once, full throttle, handbrake off, and a push', gear == 'arcade' and (box ~= 'automaticGearbox' or lever == 2) and pedals.throttle > 0.7 and pedals.parkingbrake == 0 and ACC and ACC.y > 3)
  D.off(); wait(1, 0, 1); ACC = nil; wait(0.05, -8, 2); check(box .. ': the same backwards', ACC and ACC.y < -3 and (box == 'automaticGearbox' and lever == -1 and pedals.throttle > 0.5 or pedals.brake > 0.5))
  D.off(); D.onReset(); electrics.values.rpm = 900; for _ = 1, 150 do electrics.values.rpm = 900; D.drive(0, 10, 0, 0, false, nil, nil, nil, nil, 1); D.updateGFX(1 / 60) end
  check(box .. ': one that does not rev just waits', gear == 'arcade' and pedals.throttle == 0 and pedals.parkingbrake == 1)
  Senses = nil; package.loaded['extensions/policecommand/senses'] = nil; D = dofile('policecommand/lua/vehicle/extensions/policecommand/driver.lua')
end
do -- a start does not push for ever against something
  D.off(); D.onReset(); vel = vec3(0, 0, 0); local n = 0; for _ = 1, 600 do ACC = nil; D.drive(0, 20, 0, 15, true); D.updateGFX(1 / 60); if ACC and ACC.y > 3 then n = n + 1 end end
  check(string.format('held by something: pushes for %.1f s, not longer', n / 60), n > 60 and n < 200); check('shifts late', HURRY == nil or HURRY == 1)
end
-- hits, in g on the car itself
do
  local function crash(from, to, time) D.off(); D.onReset(); JOLT, JOLTS = nil, 0; vel = vec3(0, from, 0)
    for _ = 1, 150 do D.drive(0, 60, 0, 15); D.updateGFX(1 / 60) end
    for i = 1, time * 60 do vel = vec3(0, from + (to - from) * i / (time * 60), 0); D.updateGFX(1 / 60) end
    for _ = 1, 40 do D.drive(0, 60, 0, 15); D.updateGFX(1 / 60) end return JOLT or 0, JOLTS end
  local g, n = crash(0, 18, 0.05); check(string.format('thrown aside to 65 km/h: %.0f g, told once', g), g > 14 and g < 20 and n == 1)
  g = crash(0, 4, 0.05); check(string.format('a heavy truck hit by a small car: %.0f g, nothing to tell', g), g == 0)
  g = crash(25, 0, 2.5); check('braking hard is no hit', g == 0)
  D.off(); D.onReset(); JOLT = nil; vel = vec3(0, 0, 0); D.drive(0, 60, 0, 15); D.updateGFX(1 / 60); vel = vec3(0, 25, 0); for _ = 1, 30 do D.updateGFX(1 / 60) end; check('put on the road with a speed of its own: no hit', JOLT == nil)
end
-- the suspect's watcher, against the game's own debug drawing file
do
  package.path = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/vehicle/?.lua;' .. package.path
  local debugDraw = require('aiDebugDraw')
  local plan = {planCount = 6, targetSpeed = 21}
  for i = 1, 6 do plan[i] = {pos = vec3(0, i * 10, 0), speed = i == 1 and -1 or 30 - i, pathidx = i <= 3 and 1 or 2} end
  local route = {plan = plan, path = {'a', 'b', 'c', 'd'}}
  local spots = {a = vec3(0, 10, 0), b = vec3(0, 60, 0), c = vec3(40, 60, 0), d = vec3(90, 60, 0)}
  debugDraw.setContextBinder(function() debugDraw.init({getCurrentRoute = function() return route end, getMapData = function() return {positions = spots} end}) end)
  obj.getDirectionVector = function() return dir end
  electrics.values = {throttle = 1, brake = 0, steering_input = -0.4, gear = 3, rpm = 3000, maxrpm = 6000, wheelspeed = 10}
  wheels.wheels = {[0] = {isTireDeflated = true}, {isBroken = true}, {}}; engineDev = {}
  ai.mode, ai.targetObjectID, ai.debugDraw = 'flee', 12, nop
  local W = dofile('policecommand/lua/vehicle/extensions/policecommand/watcher.lua')
  local before = TELES; W.updateGFX(1 / 60); check('watcher is quiet until it is started', TELES == before)
  W.start(); vel = vec3(0, 10, 0); for _ = 1, 60 do W.updateGFX(1 / 60) end
  check('watcher reports the car', TELES > before + 3 and TELE.flat == 1 and TELE.wheelsOff == 1 and TELE.engineDead == false and TELE.target == 12 and TELE.ai == 'flee' and math.abs(TELE.speed - 10) < 0.01)
  W.start(); W.updateGFX(1 / 60)
  check('watcher reads the planned route out of the game\'s AI', TELE.knows and ROUTE and #ROUTE.points == 8 * 4 and ROUTE.want == 21 and ROUTE.points[31] == 0 and ROUTE.points[8] == 28)
  check('and leaves the game\'s drawing switched off', ai.debugDraw == nop)
  route = nil; W.start(); W.updateGFX(1 / 60); check('no route is reported as no route', ROUTE == false)
  ai.mode = 'disabled'; W.start(); ROUTE = 1; W.updateGFX(1 / 60); check('a human driver has no planned route', ROUTE == nil and TELE.ai == 'disabled')
  local C = dofile('policecommand/lua/vehicle/extensions/policecommand/watcher.lua'); ai.mode = 'flee'; C.start(); C.updateGFX(1 / 60); check('works again after a reload', TELE.knows == true)
end
print(bad == 0 and 'RESULT: all ok' or 'RESULT: FAILURES')
