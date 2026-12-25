-- The pedals of the pursuit driver on a car with tyres that slip: how fast is it, does it keep the wheels from spinning, does it catch a slide?
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = 'policecommand/lua/vehicle/?.lua;' .. GAME .. '?.lua;?.lua;' .. package.path
table.clear = require('table.clear'); nop = function() end; log = nop
dofile(GAME .. 'mathlib.lua')
local bad = 0
local function check(n, c) print((c and 'ok    ' or 'FAIL  ') .. n) if not c then bad = bad + 1 end end
local push = vec3(); thrusters = {applyAccel = function(a, t) push:set(a) PUSHED = 3 end}
local engine = {maxPower = 369, outputTorqueState = 1, maxTorqueRating = 500}
powertrain = {getDevicesByCategory = function() return {engine} end}
obj = {calcBeamStats = function() return {total_weight = 2186} end}
wheels = {wheels = {}}
for i = 0, 3 do wheels.wheels[i] = {isPropulsed = true, wheelSpeed = 0} end
local P = require('extensions/policecommand/pursuit')

-- a point car with four driven wheels: slip gives force, up to a peak at 12 % and less beyond it
local function run(o)
  P.reset(); engine.outputTorqueState = 1
  if o.ratio then P.setup(o.ratio, 2.5, o.press, o.boost) else P.setup(0, 1, 0, 0) end
  local v, w, t, d, x, most, boosted = o.v or 0, o.v or 0, 0, 0, {}, 0, 0
  local mass, dt = 2186, 1 / 60
  while t < (o.time or 12) do
    local e = {x = 0, y = d, dx = 0, dy = 1, nx = 0, ny = 1, nz = 0, speed = v, side = 0, level = true, rawGrip = o.grip or 1.1}
    local want = o.want or 60
    local steer, thr, brk = P.follow(e, 0, d + 20, want, dt)
    PUSHED = (PUSHED or 0) - 1; if PUSHED < 0 then push:set(0, 0, 0) end
    P.push(e, want, steer, dt)
    if P.state().boosting then boosted = boosted + dt end
    local grip = (o.grip or 1.1) * (9.81 - push.z)
    for _ = 1, 10 do -- the wheels are light and need small steps
      local h = dt / 10
      local slip = (w - v) / math.max(2, v)
      local s = math.abs(slip) / 0.12
      local force = grip * (s < 1 and s * (2 - s) or math.max(0.72, 1 - (s - 1) * 0.08)) * (slip < 0 and -1 or 1)
      local drive = thr * math.min(engine.outputTorqueState * 369 * 735 * 0.85 / mass / math.max(w, 4), engine.outputTorqueState * 14)
      w = math.max(0, w + (drive - brk * 13 * (w > 0.1 and 1 or 0) - force) * h / 0.06)
      v = math.max(0, v + (force + push.y - 0.0004 * v * v - 0.1) * h)
    end
    for i = 0, 3 do wheels.wheels[i].wheelSpeed = w end
    most = math.max(most, w - v); t = t + dt; d = d + v * dt
    for _, k in ipairs({50, 100, 150, 200}) do if not x[k] and v * 3.6 >= k then x[k] = t end end
    if o.stop and v < 0.3 then break end
  end
  return x, v, d, most, t, boosted
end
local function say(n, x) print(string.format('      %-34s 0-50 %.1f s  0-100 %.1f s  0-150 %s  0-200 %s', n, x[50] or 99, x[100] or 99, x[150] and string.format('%.1f s', x[150]) or '-', x[200] and string.format('%.1f s', x[200]) or '-')) end
local a, _, _, spin = run({time = 30}); say('as it comes, dry', a); check(string.format('0-100 in %.1f s (the game AI took about 14), wheels spin at most %.1f m/s', a[100] or 99, spin), (a[100] or 99) < 6.6 and spin < 6)
local b = run({time = 30, ratio = 300, press = 0.3, boost = 3}); say('pursuit tune, 300 hp per tonne', b); check('the tune makes it clearly faster', b[100] < a[100] * 0.85 and b[150] < a[150] * 0.7)
local c, _, _, spinS = run({time = 30, grip = 0.35}); say('snow', c); check(string.format('snow: %.1f s, slip stays small (%.1f m/s)', c[50] or 99, spinS), (c[50] or 99) < 5 and spinS < 7)
local _, v, d, _, t = run({v = 40, want = 0, stop = true}); check(string.format('144 km/h to 0 in %.0f m, %.1f s', d, t), d < 95)
local _, v2 = run({v = 20, want = 25, time = 6}); check(string.format('holds 90 km/h (%.1f)', v2 * 3.6), math.abs(v2 - 25) < 0.8)
local _, _, _, _, _, boosted = run({time = 30, ratio = 300, press = 0.3, boost = 3, want = 80}); check(string.format('boost comes in bursts: %.1f of 30 s', boosted), boosted > 5 and boosted < 16)
-- the tune
P.reset(); engine.outputTorqueState, engine.maxTorqueRating = 1, 500
local f = P.setup(300, 2.5, 0.3, 3); check(string.format('369 hp and 2.2 t to 300 hp per tonne: x %.2f', f), math.abs(f - 300 * 2.186 / 369) < 0.01 and engine.outputTorqueState == f and engine.maxTorqueRating == -1)
engine.outputTorqueState = engine.outputTorqueState * 0.5; P.setup(200, 2.5, 0.3, 3); check('damage survives another tune', math.abs(engine.outputTorqueState - 0.5 * 200 * 2.186 / 369) < 0.01)
engine.outputTorqueState = 1; P.reset(); P.setup(100, 2.5); check('never weaker than it was', engine.outputTorqueState == 1)
-- a slide
local e = {x = 0, y = 0, dx = 0, dy = 1, nx = 0, ny = 1, nz = 0, speed = 20, side = 8, level = true}
P.reset(); local s, th = P.follow(e, 0, 20, 40, 1 / 60); check(string.format('drifts to the right: steers right (%.2f) and eases off (%.2f)', s, th), s > 0.15 and th < 0.6)
-- a long gentle bend at 160 km/h, the car turns a little less than asked: no reason to take the throttle away
do
  P.reset(); local h, low = 0, 1
  for i = 1, 300 do
    h = h + 0.07 / 60
    local e = {x = 0, y = 0, dx = math.sin(h), dy = math.cos(h), nx = 0, ny = 1, nz = 0, speed = 45, side = 0, level = true, grip = 1, rawGrip = 1.1}
    for k = 0, 3 do wheels.wheels[k].wheelSpeed = 45 end
    local a = h + 0.047; local _, t = P.follow(e, math.sin(a) * 40, math.cos(a) * 40, 60, 1 / 60)
    if i > 60 then low = math.min(low, t) end
  end
  check(string.format('gentle bend at 160 km/h: throttle never below %.2f', low), low > 0.3)
end
do -- the clutch and the converter hold what the stronger engine gives, and only that long
  local e = {maxPower = 145, outputTorqueState = 1, maxTorqueRating = 300, deviceCategories = {engine = true}}
  local wound = 0
  local function part(d) d.parent, d.calculateInertia = e, function() wound = wound + 1 end return d end
  local c, conv = part({lockTorque = 250}), part({converterTorque = 250, lockupClutchTorque = 100, kFactorCoef = 2})
  local shaft = {parent = c, calculateInertia = function() end, lockTorque = 7}
  local was = powertrain
  powertrain = {getDevicesByCategory = function() return {e} end, getDevices = function() return {a = c, b = conv, c = shaft, d = e} end}
  P.reset() local factor = P.setup(600, 5, 0, 0)
  check(string.format('the engine %.1f times as strong, and the clutch as well', factor), factor > 4 and math.abs(c.lockTorque - 250 * factor) < 0.01 and math.abs(conv.lockupClutchTorque - 100 * factor) < 0.01 and shaft.lockTorque == 7 and wound == 2)
  P.setup(600, 5, 0, 0) check('told twice: not twice as much', math.abs(c.lockTorque - 250 * factor) < 0.01 and wound == 2)
  P.setup(0, 1, 0, 0) check('after the chase all is as before', c.lockTorque == 250 and conv.converterTorque == 250 and conv.kFactorCoef == 2 and e.outputTorqueState == 1)
  powertrain = was
end
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' failed')
