-- The look beside the road (verge() in races.lua) on ground made up here. At the bridge of drive_2026-12-26_092016 a kerb of 20 cm and a wall counted as
-- 1.9 m of free ground, and the rival drove into them at 158 km/h. MOD = another copy of the mod: the old one has to fail
local MOD = os.getenv('MOD') or 'policecommand'
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear') pcall(function() table.new = require('table.new') end) nop = function() end log = nop
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local n, bad = 0, 0
local function check(ok, what) n = n + 1 if not ok then bad = bad + 1 print('FAILED ' .. what) else print('  ok    ' .. what) end end

local f = assert(io.open(MOD .. '/lua/ge/extensions/beamforspeed/races.lua', 'rb')) local text = f:read('*a'):gsub('\r\n', '\n') f:close()
local a, b = text:find('local LOOK, VERGE = 220', 1, true), text:find('local function lookBeside()', 1, true)
local verge = assert(loadstring([[local floor, ceil, max, min, abs, sqrt, huge = math.floor, math.ceil, math.max, math.min, math.abs, math.sqrt, math.huge
local eye, ray_, down = vec3(), vec3(), vec3(0, 0, -1)
]] .. text:sub(a, b - 1) .. '\nreturn verge'))()

-- a straight road along y, HALF wide to each side. world.h(x) = height at x m to the right, world.wall = {x, top}
local HALF = 4.25
local way = {halfAt = function() return HALF end, at = function(_, s, l) return l, s, 0, 0, 1 end}
local world
castRayStatic = function(from, dir, far)
  if dir.z < -0.9 then return math.min(far, from.z - world.h(from.x)) end
  local w = world.wall
  if w and math.abs(dir.x) > 0.01 then local d = (w[1] - from.x) / dir.x if d > 0 and d < far and from.z + dir.z * d < world.h(w[1]) + w[2] then return d end end
  for d = 0, far, 0.05 do local x = from.x + dir.x * d if from.z + dir.z * d < world.h(x) then return d end end
  return far
end
local function look(h, wall, side) world = {h = h, wall = wall} return verge(way, 1, side or 1) end
local flat = function() return 0 end
local function step(at, up) return function(x) return x > at and up or 0 end end
local v
v = look(flat) check(v > 1.8, string.format('flat ground: %.2f m', v))
v = look(function(x) return -0.06 * math.max(0, x - HALF) end) check(v > 1.8, string.format('ground that falls gently: %.2f m', v))
v = look(function(x) return 0.05 * x end) check(v > 1.8, string.format('a road that leans, with ground that goes on like it: %.2f m', v))
v = look(function(x) return -0.05 * x end, nil, -1) check(v > 1.8, string.format('the same on the other side: %.2f m', v))
v = look(step(HALF + 0.3, 0.05)) check(v > 1.8, string.format('an edge of 5 cm is no kerb: %.2f m', v))
v = look(step(HALF + 0.3, 0.2)) check(v <= 0, string.format('a kerb of 20 cm: %.2f m', v))
v = look(step(HALF, 0.15)) check(v <= 0, string.format('a kerb of 15 cm right at the edge: %.2f m', v))
v = look(step(HALF + 0.5, -0.6)) check(v <= 0, string.format('a ditch: %.2f m', v))
v = look(flat, {HALF + 0.4, 0.8}) check(v <= 0.11, string.format('a rail 0.4 m beside the road: %.2f m', v))
v = look(flat, {HALF + 1.5, 0.8}) check(v > 0.8 and v < 1.5, string.format('a rail 1.5 m beside it: %.2f m, he does not touch it', v))
v = look(flat, {HALF - 0.4, 0.8}) check(v < -0.35 and v > -0.45, string.format('a wall inside the edge the map gives: %.2f m', v))
v = look(flat, {-HALF + 0.4, 0.8}) check(v > 1.8, string.format('a wall on the other side does not count: %.2f m', v))
local map = io.open('dev_tests/roads_east.lua', 'rb') if map then map:close() else print('  skipped: from the middle of a route (needs dev_tests/roads_east.lua, map data of the game, not in the repo)') end
if map then -- a race may start in the middle of a route, and walls and kerbs come and go
  local rr = require
  require = function(m) return rr((m:gsub('^/lua/ge/extensions/', MOD .. '/lua/ge/extensions/'))) end
  local routes = require('/lua/ge/extensions/beamforspeed/lib/raceRoute')
  local D = dofile('dev_tests/roads_east.lua')
  local graph, pos, radius = {}, {}, {}
  for id, p in pairs(D.nodes) do pos[id], radius[id], graph[id] = vec3(p[1], p[2], p[3]), p[4], {} end
  for _, e in ipairs(D.links) do local d = {inNode = e[1], drivability = e[3], speedLimit = e[4], lanes = e[5], oneWay = e[6]} graph[e[1]][e[2]], graph[e[2]][e[1]] = d, d end
  local learn = routes.new(graph, pos, radius, 1):route({'a_e_straight_d2', 'wp15'}).learn
  local r, seen, ok = {verge1 = {}, verge2 = {}}, {}, learn ~= nil
  math.randomseed(4)
  if learn then
    for i = 101, 401, 2 do local w = math.random() < 0.15 and 0 or math.random() < 0.05 and -0.5 or 1.9 seen[i], seen[i + 1] = w, w learn(r, i, 1, w) end
    for i = 101, 402 do if not r.verge2[i] or r.verge2[i] > seen[i] or seen[i - 1] and seen[i - 1] < 0 and r.verge2[i] >= 0 then ok = false end end
  end
  check(ok and r.verge2[80] == nil, 'from the middle of a route: never more room than there is, less beside a wall')
end
print(string.format('%d ok, %d failed', n - bad, bad)) if bad > 0 then error('bridge_test failed') end
