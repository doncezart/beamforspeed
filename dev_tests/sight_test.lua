-- lib/sight.lua: who sees whom, with bridges, hills and houses. Run: python dev_tests/run_lua.py dev_tests/sight_test.lua
package.path = 'policecommand/lua/ge/extensions/policecommand/lib/?.lua;' .. package.path
local sight = require('sight')
local bad = 0
local function check(what, ok) if not ok then bad = bad + 1 end print((ok and 'ok    ' or 'WRONG ') .. what) end
-- A world of plates (x1, x2, y1, y2, height as a function, thickness) over a ground, and boxes. The ray is walked in small steps
local function world(o)
  local plates, boxes, rays = o.plates or {}, o.boxes or {}, 0
  local ground = o.ground or function() return 0 end
  local function solid(x, y, z)
    if z < ground(x, y) then return true end
    for _, p in ipairs(plates) do if x > p[1] and x < p[2] and y > p[3] and y < p[4] then local h = p[5](x, y) if z < h and z > h - 0.8 then return true end end end
    for _, b in ipairs(boxes) do if x > b[1] and x < b[2] and y > b[3] and y < b[4] and z < b[5] then return true end end
  end
  local S = sight.new(function(x, y, z, dx, dy, dz, dist)
    rays = rays + 1
    for d = 0, dist, 0.1 do if solid(x + dx * d, y + dy * d, z + dz * d) then return d end end
    return dist
  end, function(x, y, z)
    local best = -1e20
    local g = ground(x, y) if g <= z then best = g end
    for _, p in ipairs(plates) do if x > p[1] and x < p[2] and y > p[3] and y < p[4] then local h = p[5](x, y) if h <= z then best = math.max(best, h) end end end
    return best
  end)
  return S, function() return rays end
end
local function flat(h) return function() return h end end
local S, rays = world({})
check('on the same road, 100 m', S:sees(0, 0, 0, 100, 0, 0))
check('one ray for that', rays() == 1)
S = world({boxes = {{40, 60, -10, 10, 8}}})
check('a house in between', not S:sees(0, 0, 0, 100, 0, 0))
S = world({plates = {{-500, 500, -6, 6, flat(7)}}}) -- the highway goes over, along x
check('below the highway, the player right above', not S:sees(0, 0, 0, 0, 0, 7))
check('below, 60 m to the side: it could look up past the edge', not S:sees(0, 60, 0, 0, 4, 7))
check('on the highway, the player on the road below', not S:sees(0, 0, 7, 30, -40, 0))
check('both on the highway', S:sees(0, 0, 7, 120, 0, 7))
check('both on the road below, under the bridge', S:sees(0, -60, 0, 0, 60, 0))
S = world({plates = {{-500, 500, -6, 6, flat(20)}}})
check('a high bridge', not S:sees(0, 90, 0, 0, 5, 20))
S = world({ground = function(x) return x * 0.08 end})
check('a hill road, 8 %, 100 m', S:sees(0, 0, 0, 100, 0, 8))
check('and from the top down', S:sees(100, 0, 8, 0, 0, 0))
S = world({plates = {{0, 200, -6, 6, function(x) return x * 0.06 end}}})
check('up the ramp of the same bridge', S:sees(20, 0, 1.2, 120, 0, 7.2))
S = world({ground = function(x, y) return y > 20 and 7 or 0 end})
check('up on the embankment, back from the edge: hidden by it', not S:sees(0, 0, 0, 60, 40, 7))
print('RESULT: ' .. (bad == 0 and 'all ok' or bad .. ' WRONG'))
assert(bad == 0)
