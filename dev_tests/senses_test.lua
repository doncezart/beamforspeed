-- What a driver takes for a wall (senses.lua): bridges over his road, ramps, hills, real walls.
-- Run: python dev_tests/run_lua.py dev_tests/senses_test.lua    env OLD=1: with the file of before 25 Dec, which has to fail at the bridge
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear') pcall(function() table.new = require('table.new') end)
nop = function() end log = nop
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local good, bad = 0, 0
local function check(ok, t) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. t) end
-- the world: layers(x, y) = {{bottom, top}, ...}: everything between is solid. The lowest layer has no bottom
local layers
local function solidAt(x, y, z) for _, l in ipairs(layers(x, y)) do if z >= l[1] and z <= l[2] then return true end end end
local car = {x = 0, y = 0, z = 0, climb = 0}
obj = {
  getFrontPositionXYZ = function() return car.x, car.y, car.z + 1 end,
  getDirectionVectorXYZ = function() local f = math.sqrt(1 - car.climb ^ 2) return 0, f, car.climb end,
  getDirectionVectorUpXYZ = function() local f = math.sqrt(1 - car.climb ^ 2) return 0, -car.climb, f end,
  getInitialWidth = function() return 1.9 end, getInitialLength = function() return 4.6 end, getVelocityXYZ = function() return 0, 20, 0 end, getStaticFrictionCoef = function() return 1 end,
  getSurfaceHeightBelow = function(_, p) local best = -1e10 for _, l in ipairs(layers(p.x, p.y)) do if l[2] <= p.z and l[2] > best then best = l[2] end end return best end,
  castRayStatic = function(_, o, d, far)
    local was = solidAt(o.x, o.y, o.z)
    for t = 0, far, 0.05 do local s = solidAt(o.x + d.x * t, o.y + d.y * t, o.z + d.z * t) if s and not was then return t end was = s end
    return far
  end}
local senses = dofile(os.getenv('OLD') or 'policecommand/lua/vehicle/extensions/policecommand/senses.lua')
local function walls(ground) -- drives along x = 0 and looks 10 to 60 m ahead at every place; how many pieces were closed, and where the first was
  local n, first = 0, nil
  SEEN = {}
  for y = 0, 100, 4 do
    car.y, car.z = y, ground(y)
    car.climb = (ground(y + 1) - ground(y)) / math.sqrt(1 + (ground(y + 1) - ground(y)) ^ 2)
    senses.update(0.02)
    for a = 4, 56, 6 do local d = senses.piece(0, y + a, 0, y + a + 6) if d then n = n + 1 first = first or y + a + d SEEN[#SEEN + 1] = string.format('%d:%.1f', y, y + a + d) end end
  end
  return n, first
end
local function road(slope, z0) return function(y) return (z0 or 40) + slope * y end end
-- the bridge of the recordings: the road goes down by 5 % and the deck is 4.5 m above it, 0.6 m thick, 9 m wide
for _, c in ipairs({{-0.05, 'down to it by 5 %, as at 415, -783'}, {-0.02, 'down by 2 %'}, {0, 'level'}, {0.05, 'up to it by 5 %'}, {-0.09, 'down by 9 %'}}) do
  for _, clear in ipairs({3.6, 4.0, 4.5, 5.5}) do
    local g = road(c[1])
    layers = function(x, y) local z = g(y) if math.abs(y - 80) < 4.5 then return {{-1e9, z}, {g(80) + clear - 0.6 + 0.6, g(80) + clear + 0.6}} end return {{-1e9, z}} end
    local n = walls(g)
    check(n == 0, string.format('under a bridge with %.1f m of room, %s: %d pieces closed', clear, c[2], n))
  end
end
do -- a real wall across the road, a wall under the bridge, a building, a ramp over nothing, a hill, a crest
  local g = road(-0.05)
  layers = function(x, y) local z = g(y) if math.abs(y - 80) < 0.3 then return {{-1e9, z + 1.2}} end return {{-1e9, z}} end
  local n, first = walls(g) check(n > 3 and math.abs(first - 80) < 1, 'a wall across the road is seen, at ' .. tostring(first))
  layers = function(x, y) local z = g(y) local l = {{-1e9, math.abs(y - 80) < 0.3 and z + 1.2 or z}} if math.abs(y - 80) < 4.5 then l[2] = {z + 4.3, z + 4.9} end return l end
  n, first = walls(g) check(n > 3 and first > 74 and first < 81, 'and one under a bridge, at ' .. tostring(first))
  layers = function(x, y) local z = g(y) if y > 80 then return {{-1e9, z}, {z + 0.01, z + 3.4}} end return {{-1e9, z}} end
  n, first = walls(g) check(n > 3 and first > 74 and first < 81, 'and the front of a building, at ' .. tostring(first))
  for _, up in ipairs({0.06, 0.1, 0.14}) do
    local h = function(y) return 40 + math.max(0, y - 30) * up end
    layers = function(x, y) if y > 30 then return {{-1e9, 40 - 0.05}, {math.max(39.96, h(y) - 0.6), h(y)}} end return {{-1e9, 40}} end
    n = walls(h) check(n == 0, string.format('a ramp of %.0f %% over nothing is no wall: %d', up * 100, n))
  end
  local h = function(y) return 40 + 4 * math.sin(y / 25) end
  layers = function(x, y) return {{-1e9, h(y)}} end
  n = walls(h) check(n == 0, 'hills are no walls: ' .. n)
end
print(string.format('\n%d ok, %d failed', good, bad))
if bad > 0 then error('failed') end
