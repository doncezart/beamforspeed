-- A closed road (support.shut, support.across): where on the real roads of east_coast_usa there is a place for it, and whether it is really shut there
-- while the other roads of the junction stay free. Run: python dev_tests/run_lua.py dev_tests/shut_test.lua [V=1]
package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local P = 'policecommand/lib/'
local support, Road, fleet, funnel = require(P .. 'support'), require(P .. 'roadline'), require(P .. 'fleet'), require(P .. 'funnel')
local failed = 0
local function check(ok, name) if not ok then failed = failed + 1 end print((ok and '  ok    ' or '  FAIL  ') .. name) end
local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max

print('The line of cars')
local SIZES = {{4.9, 1.95}, {5.3, 2.05}, {4.7, 1.9}, {6.2, 2.3}}
local widest, bare, n, none = 0, 0, 0, 0
for r = 2.2, 9, 0.2 do for shift = 0, 3 do
  local cars = {}
  for i = 1, support.cars(r) do cars[i] = SIZES[(i + shift) % 4 + 1] end
  local p = support.across(cars, r)
  if not p then none = none + 1 else
    n = n + 1
    for i = 2, #p do
      local free = (p[i].aside - p[i - 1].aside) * math.cos(p[i].angle) - (cars[i][2] + cars[i - 1][2]) * 0.5 -- between their sides
      local ends = p[i].aside - p[i].half - p[i - 1].aside - p[i - 1].half -- or straight through, between nose and tail
      widest = max(widest, min(free, max(free, ends)))
    end
    bare = max(bare, p[1].aside - p[1].half + r, r - p[#p].aside - p[#p].half)
  end
end end
check(n > 0 and none == 0, string.format('roads from 4.4 to 18 m: closed with 2 to 4 cars, %d of %d', n, n + none))
check(widest <= 1.01, string.format('nobody fits between them: %.1f m at most', widest))
check(bare <= 0.7, string.format('and nobody past the ends: %.1f m of road at most', bare))
check(not support.across({SIZES[1]}, 4), 'one car is no closed road')

print('The real roads')
local W = dofile('dev_tests/roads_east.lua')
local graph, pos, radii = {}, {}, {}
for id, p in pairs(W.nodes) do graph[id], pos[id], radii[id] = {}, {x = p[1], y = p[2], z = 0}, p[4] end
local starts = {}
for _, l in ipairs(W.links) do
  local e = {inNode = l[1], outNode = l[2], drivability = l[3], oneWay = l[6]}
  graph[l[1]][l[2]], graph[l[2]][l[1]] = e, e
  if (l[3] or 1) >= 0.8 then starts[#starts + 1] = l end
end
local near = {} -- the edges by 50 m squares
for _, l in ipairs(W.links) do
  local a, b = pos[l[1]], pos[l[2]]
  local steps, was = max(1, math.ceil(sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) / 20)), {}
  for i = 0, steps do
    local key = math.floor((a.x + (b.x - a.x) * i / steps) / 50) * 10000 + math.floor((a.y + (b.y - a.y) * i / steps) / 50)
    if not was[key] then was[key] = true near[key] = near[key] or {} table.insert(near[key], l) end
  end
end
local function off(l, x, y)
  local a, b = pos[l[1]], pos[l[2]]
  local ex, ey = b.x - a.x, b.y - a.y
  local t = max(0, min(1, ((x - a.x) * ex + (y - a.y) * ey) / max(0.01, ex * ex + ey * ey)))
  return sqrt((a.x + ex * t - x) ^ 2 + (a.y + ey * t - y) ^ 2), radii[l[1]] + (radii[l[2]] - radii[l[1]]) * t
end
local function around(x, y, far, use)
  local cx, cy = math.floor(x / 50), math.floor(y / 50)
  for i = cx - 1, cx + 1 do for j = cy - 1, cy + 1 do for _, l in ipairs(near[i * 10000 + j] or {}) do local d, r = off(l, x, y) if d < far then use(l, d, r) end end end end
end
local function radius(x, y) local best, r = 99, nil around(x, y, 30, function(_, d, w) if d < best then best, r = d, w end end) return r end
math.randomseed(tonumber(os.getenv('SEED') or 1))
local detail
local tries, found, wrong, first, meters, exits, slow, late = 0, 0, 0, nil, {}, 0, 0, 0
for _ = 1, 600 do
  local l = starts[math.random(#starts)]
  local a, b = l[1], l[2]
  if math.random() < 0.5 and not l[6] then a, b = b, a end
  if l[6] then a, b = l[1], l[2] end
  local p, q = pos[a], pos[b]
  local len = sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2)
  if len > 1 then
    local nodes, points = Road.build(graph, pos, a, b, (q.x - p.x) / len, (q.y - p.y) / len, 760)
    if nodes and nodes[3] then
      tries = tries + 1
      local speed = 15 + math.random() * 40
      local clock = os.clock()
      local spot = support.shut(graph, pos, {nodes = nodes, points = points, radius = radii[a]}, p.x, p.y, speed, {free = function() return true end, seen = function() return false end, radius = radius,
        ring = function(m, k) local e = graph[m][k] return e and e.oneWay and funnel.ring(graph, pos, m, k) end})
      slow = max(slow, os.clock() - clock)
      if spot then
        found, exits = found + 1, exits + spot.exits
        meters[#meters + 1] = spot.d - spot.junction
        if spot.d < speed * 5 then late = late + 1 end
        local cars = {}
        for i = 1, support.cars(spot.radius) do cars[i] = SIZES[i] end
        local places, bad = support.across(cars, spot.radius), nil
        if not places then bad = 'no line of cars for ' .. spot.radius .. ' m' end
        for i, c in ipairs(places or {}) do -- no corner of any car on another road
          local co, si = math.cos(c.angle), math.sin(c.angle)
          local ux, uy = spot.dx * co + spot.dy * si, spot.dy * co - spot.dx * si
          local mx, my = spot.x + spot.dy * c.aside, spot.y - spot.dx * c.aside
          for s = -1, 1, 2 do for t = -1, 1, 2 do
            local x, y = mx + ux * s * cars[i][1] / 2 + uy * t * cars[i][2] / 2, my + uy * s * cars[i][1] / 2 - ux * t * cars[i][2] / 2
            around(x, y, 12, function(k, d, r)
              local a1, b1 = pos[k[1]], pos[k[2]]
              local kl = max(0.01, sqrt((a1.x - b1.x) ^ 2 + (a1.y - b1.y) ^ 2))
              local along = abs(((b1.x - a1.x) * spot.dx + (b1.y - a1.y) * spot.dy) / kl)
              if along < 0.8 and d < r - 0.8 and (k[3] or 1) >= 0.25 and kl > 8 then bad = string.format('%.1f m into another road', r - d) detail = k[1] .. ' ' .. k[2] .. string.format(' angle %.2f, %.0f m long, wide %.1f, links %d', along, kl, r, (function() local c = 0 for _ in pairs(graph[k[1]]) do c = c + 1 end return c end)()) end
            end)
          end end
        end
        if bad then wrong = wrong + 1 first = first or string.format('%s at %.0f, %.0f', bad, spot.x, spot.y) if os.getenv('V') then print('     ', bad, math.floor(spot.x), math.floor(spot.y), 'r ' .. spot.radius, 'behind ' .. math.floor(spot.d - spot.junction), detail) end end
      end
    end
  end
end
table.sort(meters)
print(string.format('        %d roads, %d with a place for it, %.1f other roads there, %.0f m behind the junction (middle), %.0f to %.0f', tries, found, exits / max(1, found), meters[math.ceil(#meters / 2)] or 0, meters[1] or 0, meters[#meters] or 0))
check(found > tries * 0.15, 'there is a place often enough')
check(wrong <= found * 0.03, string.format('the other roads stay free: %d of %d stand in one%s', wrong, found, first and ', ' .. first or ''))
check(late == 0, 'never closer than 5 s')
check(slow < 0.03, string.format('finding it takes %.1f ms at most', slow * 1000))
print(failed == 0 and 'ALL OK' or failed .. ' FAILED')
