-- Who steers the broken car (vehicle beamforspeed/helm.lua), with a simple car that is pushed: python dev_tests/run_lua.py dev_tests/helm_test.lua
local good, bad = 0, 0
local function check(yes, what) if yes then good = good + 1 else bad = bad + 1 print('  FAIL  ' .. what) end end
local car = {x = 0, y = 0, a = 0, v = 0} -- a: rad to the right of the road (+y)
local inputs = {}
FILTER_DIRECT = 1
input = {event = function(name, value) inputs[name] = value end}
obj = {getPosition = function() return {x = car.x, y = car.y, z = 0} end, getDirectionVector = function() return {x = math.sin(car.a), y = math.cos(car.a), z = 0} end,
  getVelocity = function() return {x = math.sin(car.a) * car.v, y = math.cos(car.a) * car.v, z = 0} end}
local H = dofile('policecommand/lua/vehicle/extensions/beamforspeed/helm.lua')
-- push: m/s2 from behind, turn: rad/s the push turns the car by, because it does not hit the middle
local function drive(seconds, push, turn, most)
  local right, left, angle = -99, 99, 0
  for _ = 1, seconds * 50 do
    H.updateGFX(0.02)
    local brake = (inputs.brake or 0) + (inputs.parkingbrake or 0)
    local a = (car.v < most and push or 0) - 0.4 - 8 * math.min(1, brake)
    car.v = math.max(0, car.v + a * 0.02)
    car.a = car.a + (car.v / 2.7 * math.tan(0.5 * (inputs.steering or 0)) + (car.v > 0.2 and turn or 0)) * 0.02
    car.x, car.y = car.x + math.sin(car.a) * car.v * 0.02, car.y + math.cos(car.a) * car.v * 0.02
    right, left, angle = math.max(right, car.x), math.min(left, car.x), math.max(angle, math.abs(car.a))
  end
  return right, left, angle
end
for _, c in ipairs({{'straight', 0}, {'pushed on its right corner, it wants to turn left', -0.25}, {'pushed on its left corner', 0.25}}) do for _, most in ipairs({3, 6, 12}) do
  car.x, car.y, car.a, car.v, inputs = 0, 0, 0, 0, {}
  H.start(0, 0, 0, 1, 3.4)
  local right, left, angle = drive(30, 3, c[2], most)
  check(left > -1 and right > 2.6 and right < 5 and angle < 0.6 and car.v < 0.1 and inputs.parkingbrake == 1, string.format('%s, up to %d m/s: %.1f m right (%.1f left), %.0f degrees, %.1f m/s, after %.0f m', c[1], most, right, left, math.deg(angle), car.v, car.y))
end end
car.x, car.y, car.a, car.v, inputs = 0, 0, 0, 0, {} H.start(0, 0, 0, 1, 3.4) drive(3, 0, 0, 5) check(car.v == 0 and inputs.parkingbrake == nil, 'nobody pushes: it waits, without the handbrake')
H.stop() check(inputs.steering == 0, 'given up: wheel straight')
print(good .. ' ok, ' .. bad .. ' failed') if bad > 0 then error('failed') end
