-- Somebody calls the police and nobody has seen him: lib/lookout.lua. And where an unmarked car hides: lib/hidingplace.lua
package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
local K, H = require('beamforspeed/lib/lookout'), require('beamforspeed/lib/hidingplace')
local n, bad = 0, 0
local function check(ok, what) n = n + 1 if not ok then bad = bad + 1 print('FAILED ' .. what) else print('  ok    ' .. what) end end
local sqrt = math.sqrt
-- patrols drive straight to where they are sent, 15 m/s
local function world(patrols, me, sees)
  local w = {t = 0, W = {me = me, cops = {}, sees = sees or function() return true end}, cars = {}, sent = {}, freed = 0, far = 0}
  for i, p in ipairs(patrols) do local c = {key = 'p' .. i, id = 'p' .. i, x = p[1], y = p[2], z = 0, patrol = true} w.cars[i], w.W.cops[i] = c, c end
  local function get(k) for _, c in ipairs(w.cars) do if c.key == k then return c end end end
  w.G = {where = function(k) local c = get(k) if c then return c.x, c.y, c.z end end, free = function(k) w.freed = w.freed + 1 get(k).go = nil end,
    goTo = function(k, x, y, z, urgent, done) get(k).go = {x, y, done} w.sent[#w.sent + 1] = {k = k, x = x, y = y, urgent = urgent} return true end,
    patrol = function(x, y, reach, busy) local best, d for _, c in ipairs(w.cars) do local u for _, b in ipairs(busy) do u = u or b.key == c.key end local e = sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2) if not u and e < reach and (not d or e < d) then best, d = c.key, e end end return best end}
  return w
end
local function run(a, w, s, drive)
  for _ = 1, s / 0.2 do
    w.t = w.t + 0.2 if drive then drive(w.W.me, w.t) end
    for _, c in ipairs(w.cars) do local g = c.go if g then local dx, dy = g[1] - c.x, g[2] - c.y local d = sqrt(dx * dx + dy * dy) if d < 4 then c.go = nil g[3](c.key, true) else c.x, c.y = c.x + dx / d * 3, c.y + dy / d * 3 end end end
    local news, key = K.update(a, 0.2, w.W, w.G) if news then return news, key end
  end
end
do -- he left long ago
  local a, w = K.new(math.random), world({{600, 0}, {-900, 200}, {0, -3000}}, {id = 1, x = 0, y = 2000, z = 0})
  K.start(a, {x = 0, y = 0, z = 0, heat = 3, why = 'Hit and run', id = 1})
  local news = run(a, w, 400, function(me, t) me.y = 2000 + 20 * t end)
  check(news == 'over' and w.t < 200, string.format('he left long ago: nobody finds him, over after %.0f s', w.t))
  local one, worst, two = w.sent[1], 0, {} for _, s in ipairs(w.sent) do worst = math.max(worst, sqrt(s.x ^ 2 + s.y ^ 2)) two[s.k] = true end
  check(one.x == 0 and one.y == 0 and one.urgent and one.k == 'p1', 'the nearest one drives to the place first') check(two.p2 and not two.p3, 'two of them, not one 3 km away')
  check(#w.sent > 6 and worst <= K.AROUND[2] + 1, string.format('they look around it %d times, never further than %.0f m', #w.sent, worst)) check(w.freed == 2 and #a.cars == 0, 'then they drive on')
  -- where he is changes nothing at all
  local function log(x, y) math.randomseed(5) local a, w = K.new(math.random), world({{600, 0}, {-900, 200}}, {id = 1, x = x, y = y, z = 0}) K.start(a, {x = 0, y = 0, z = 0, heat = 3, id = 1}) run(a, w, 100) local s = {} for _, e in ipairs(w.sent) do s[#s + 1] = string.format('%s %.1f %.1f', e.k, e.x, e.y) end return table.concat(s, '|') end
  check(log(5000, 0) == log(-300, 9000), 'the same search wherever he is')
end
do -- he stays there
  local a, w = K.new(math.random), world({{600, 0}}, {id = 1, x = 10, y = 0, z = 0}) K.start(a, {x = 0, y = 0, z = 0, heat = 2, why = 'x', id = 1}) local news, key = run(a, w, 100)
  check(news == 'seen' and key == 'p1' and w.t > 35 and w.t < 45, string.format('he stays: seen when they get there, %.0f s', w.t))
  a, w = K.new(math.random), world({{600, 0}}, {id = 2, x = 10, y = 0, z = 0}) K.start(a, {x = 0, y = 0, z = 0, heat = 2, id = 1}) check(run(a, w, 100) == nil, 'another car: nobody knows it')
  a, w = K.new(math.random), world({{600, 0}}, {id = 1, x = 10, y = 0, z = 0}, function() return false end) K.start(a, {x = 0, y = 0, z = 0, heat = 2, id = 1}) check(run(a, w, 100) == nil, 'behind a wall: not seen')
  a, w = K.new(math.random), world({{600, 0}}, {id = 1, x = 0, y = 0, z = 0}) K.start(a, {x = 0, y = 3000, z = 0, heat = 2, id = 1}) w.cars[1].x, w.cars[1].y = 60, 0 w.G.patrol = function() end
  check(run(a, w, 10) == 'seen', 'any patrol he meets knows what the car looks like')
  a = K.new(math.random) K.start(a, {x = 0, y = 0, heat = 3, id = 1}) check(not K.start(a, {x = 9, y = 9, heat = 1, id = 1}) and a.x == 0, 'the worse call counts')
end
do -- a road to the north at x = 0, 4 m to each side. walls: {x1, y1, x2, y2}
  local function map(o)
    local function hit(ax, ay, bx, by) for _, b in ipairs(o.walls or {}) do for i = 0, 200 do local x, y = ax + (bx - ax) * i / 200, ay + (by - ay) * i / 200 if x > b[1] and x < b[3] and y > b[2] and y < b[4] then return true end end end return false end
    return {road = function(x, y, _, dx, dy) local on = math.abs(dy) > 0.7 and math.abs(x) < 4 or math.abs(dx) > 0.7 and o.side and x > 0 and math.abs(y - o.side) < 3.5 return {on = on or false} end,
      ground = function(x, y) return o.hill and x > 6 and (x - 6) * o.hill or 0 end, clear = function(ax, ay, _, bx, by) return not hit(ax, ay, bx, by) end, trees = function(x) return o.trees and x > 6 and 0.8 or 0 end}
  end
  local spot = {x = 4, y = 0, z = 0, dx = 0, dy = 1, right = 1}
  local function find(o, verge) local g = map(o) for i = 1, 300 do local p = H.find(g, spot, math.random, verge) if p then return p, i end end end
  local p = find({side = 20}) check(p and p.kind == 'side' and p.x > 16 and math.abs(p.y - 20) < 6 and p.dx < -0.9, 'a side road: in its mouth, nose to the road')
  p = find({walls = {{5, -30, 11, -8}}}) check(p and p.kind == 'cover' and p.x > 8 and p.y > -9, 'a building: behind it') p = find({trees = true}) check(p and p.kind == 'cover', 'trees')
  check(not find({}), 'an open field: no place') p = find({}, true) check(p and p.kind == 'verge' and p.x < 9 and p.x > 6, 'the verge only when nothing else is left') check(not find({hill = 0.6}, true), 'not on a slope') check(not find({trees = true, walls = {{4.3, -200, 4.6, 200}}}, true), 'not behind a guard rail')
  local rays, g = 0, map({trees = true}) local c = g.clear g.clear = function(...) rays = rays + 1 return c(...) end for _ = 1, 100 do H.find(g, spot, math.random, true) end check(rays / 100 < 45, string.format('%.0f rays each time', rays / 100))
end
print(string.format('%d ok, %d failed', n - bad, bad)) if bad > 0 then error('lookout_test failed') end
