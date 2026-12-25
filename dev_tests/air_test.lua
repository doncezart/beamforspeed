-- Tests lib/air.lua (flight and eyes) on a made-up landscape, and helicopter.lua against a stand-in for the game.
-- Run: python dev_tests/run_lua.py dev_tests/air_test.lua [trace]
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local air = require('/lua/ge/extensions/policecommand/lib/air')
local trace = arg and arg[1] == 'trace'
local failed, count = 0, 0
local function check(ok, text) count = count + 1 if not ok then failed = failed + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local sin, cos, max, min, abs, sqrt = math.sin, math.cos, math.max, math.min, math.abs, math.sqrt
math.randomseed(7)
local seed = 5
local function random() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end

-- landscape: rolling hills up to 45 m, a ridge of 120 m that the road goes through in a tunnel (y 2600..2900), a tower
local function hills(x, y)
  local z = 22 * sin(x / 260) + 23 * sin(y / 310 + 1)
  local d = abs(y - 2750)
  if d < 260 then z = z + 120 * (1 - (d / 260) ^ 2) end
  if abs(x - 900) < 12 and abs(y - 1500) < 12 then z = z + 90 end
  return z
end
local TUNNEL = {from = 2600, to = 2900}
-- the road: a list of points made by driving, so that every test drives the same one
local function road(x, y) return y > TUNNEL.from - 60 and y < TUNNEL.to + 60 and 2 or hills(x, y) end
local function newWorld(tunnelX)
  local w = {calls = 0}
  local function cut(x, y) return abs(x - tunnelX) < 7 and y > TUNNEL.from - 60 and y < TUNNEL.to + 60 end
  local function surface(x, y) -- what is highest here; the road lies in a cutting before and after the tunnel
    if cut(x, y) and (y < TUNNEL.from or y > TUNNEL.to) then return 2 end
    return hills(x, y)
  end
  w.ground = function(x, y) w.calls = w.calls + 1 return surface(x, y) end
  w.surface = surface
  w.clear = function(ax, ay, az, bx, by, bz)
    w.calls = w.calls + 1
    local d = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2 + (bz - az) ^ 2)
    local n = math.ceil(d / 3)
    for i = 1, n - 1 do
      local t = i / n
      local x, y, z = ax + (bx - ax) * t, ay + (by - ay) * t, az + (bz - az) * t
      if z < surface(x, y) - 0.1 and not (cut(x, y) and z > 1.5 and z < 8) then return false end
    end
    return true
  end
  return w
end

-- a car: turn(t, car) -> yaw rate, speed(t, car) -> wanted m/s
local function newCar(x, y, a, v) return {x = x, y = y, a = a, speed = v, z = road(x, y), vx = cos(a) * v, vy = sin(a) * v} end
local function drive(c, rate, want, dt)
  c.speed = c.speed + max(-9, min(5, (want - c.speed) / 0.5)) * dt
  c.a = c.a + rate * dt
  c.vx, c.vy = cos(c.a) * c.speed, sin(c.a) * c.speed
  c.x, c.y = c.x + c.vx * dt, c.y + c.vy * dt
  c.z = road(c.x, c.y)
end

-- flies along and measures
local function run(name, h, car, world, seconds, control, each)
  local dt = 1 / 60
  local r = {seen = 0, low = 1e9, top = 0, push = 0, jerk = 0, lean = 0, calls = world.calls, far = 0, news = {}, high = 0, n = 0, turn = 0}
  local vx, vy, vz, yaw
  for i = 1, seconds * 60 do
    local t = i * dt
    local rate, want = control(t, car)
    drive(car, rate, want, dt)
    if each then each(t, car, h) end
    air.update(h, car, world, dt)
    if h.visible then
      r.n = r.n + 1
      if h.sees then r.seen = r.seen + 1 r.far = max(r.far, h.distance) end
      r.low = min(r.low, h.z - world.surface(h.x, h.y))
      r.high = max(r.high, h.z - car.z)
      r.top = max(r.top, sqrt(h.vx ^ 2 + h.vy ^ 2))
      if vx and r.was then
        local ax, ay, az = (h.vx - vx) / dt, (h.vy - vy) / dt, (h.vz - vz) / dt
        r.push, r.lift = max(r.push, sqrt(ax * ax + ay * ay)), max(r.lift or 0, abs(az))
        if r.ax then r.jerk = max(r.jerk, sqrt((ax - r.ax) ^ 2 + (ay - r.ay) ^ 2) / dt) end
        r.ax, r.ay = ax, ay
        r.turn = max(r.turn, abs((h.yaw - yaw + math.pi) % (2 * math.pi) - math.pi) / dt)
      end
      r.lean = max(r.lean, abs(h.roll))
      if h.mode == 'follow' and h.sees and t > 45 then r.calm, r.away, r.m = (r.calm or 0) + abs(h.roll), max(r.away or 0, h.distance), (r.m or 0) + 1 end
      for _, v in ipairs({h.x, h.y, h.z, h.dx, h.dy, h.dz, h.ux, h.uy, h.uz}) do assert(v == v and abs(v) < 1e6) end
      assert(abs(h.dx ^ 2 + h.dy ^ 2 + h.dz ^ 2 - 1) < 1e-6 and abs(h.ux ^ 2 + h.uy ^ 2 + h.uz ^ 2 - 1) < 1e-6 and abs(h.dx * h.ux + h.dy * h.uy + h.dz * h.uz) < 1e-6, 'nose and roof are not square')
      vx, vy, vz, yaw = h.vx, h.vy, h.vz, h.yaw
    end
    r.was = h.visible
    while h.news[1] do local e = table.remove(h.news, 1) r.news[#r.news + 1] = {t, e.event, e.text} if trace then print(string.format('    %6.1f s  %s: %s', t, e.event, e.text)) end end
    if trace and i % 120 == 0 then print(string.format('    %6.1f s  car %6.0f %6.0f %4.0f km/h | air %6.0f %6.0f %4.0f (%3.0f over ground) %4.0f km/h, %4.0f m, roll %5.1f, %s', t, car.x, car.y, car.speed * 3.6, h.x, h.y, h.z, h.z - world.surface(h.x, h.y), sqrt(h.vx ^ 2 + h.vy ^ 2) * 3.6, h.distance, math.deg(h.roll), air.words(h))) end
  end
  r.rate = (world.calls - r.calls) / seconds
  print(string.format('%s: seen %.0f %% of the time, lowest %.0f m over the ground, up to %.0f m from it while seen, top speed %.0f km/h, push %.1f m/s2, jerk %.0f m/s3, lift %.0f m/s2, lean %.0f deg (usually %.0f), after 45 s at most %.0f m away, turns %.0f deg/s, %.1f rays a second',
    name, 100 * r.seen / max(1, r.n), r.low, r.far, r.top * 3.6, r.push, r.jerk, r.lift, math.deg(r.lean), math.deg((r.calm or 0) / (r.m or 1)), r.away or 0, math.deg(r.turn), r.rate))
  return r
end
local function when(r, event, after) for _, e in ipairs(r.news) do if e[2] == event and e[1] >= (after or 0) then return e[1], e[3] end end end
-- it flies low and quick now (it used to stay 25 m up and more, and push with 10 m/s2 at most)
local function safe(r) return r.low >= 8 and r.top <= 72.01 and r.push <= 12.6 and r.jerk < 60 and r.lift < 15 end

-- 1. 150 km/h over hills with bends and a U-turn
do
  local car = newCar(0, -6000, math.pi / 2, 42)
  local h = air.new({random = random})
  local r = run('Fast chase with bends and a U-turn', h, car, newWorld(1e6), 150, function(t)
    if t > 90 and t < 92 then return 0, 9 end
    if t >= 92 and t < 95.2 then return 0.98, 9 end
    return 0.22 * sin(t / 5) + 0.12 * sin(t / 1.7), 41.7
  end)
  local first = when(r, 'air_visual')
  check(first and first < 30, string.format('sees it after %.1f s', first or -1))
  local lost = 0 for _, e in ipairs(r.news) do if e[2] == 'air_lost' then lost = lost + 1 end end
  check(r.seen / r.n > 0.8 and lost <= 1, 'keeps sight of it over the hills, lost ' .. lost .. ' times')
  check(h.sees and h.distance < 160, string.format('still with it at the end, %.0f m away', h.distance))
  check(safe(r), 'flies smoothly and safely')
  check(r.away < 200 and math.deg(r.calm / r.m) < 35, 'stays close without being thrown about')
  check(r.rate < 200, string.format('%.1f rays a second', r.rate))
end

-- 2. through a tunnel under a ridge
for _, how in ipairs({'road known', 'exit given', 'nothing known'}) do
  local car = newCar(0, 1300, math.pi / 2, 30)
  local h, world = air.new({random = random}), newWorld(0)
  if how == 'exit given' then world.exits = {{x = 0, y = 2910, z = 2}} end
  if how == 'road known' then
    car.path = {}
    for y = 2400, 3100, 20 do car.path[#car.path + 1] = {0, y, road(0, y)} end
  end
  local out
  local r = run('Tunnel, ' .. how, h, car, world, 95, function(t, c) return 0, 30 end, function(t, c) if not out and c.y > TUNNEL.to then out = t end end)
  local lost = when(r, 'air_lost')
  local back = lost and when(r, 'air_visual', lost)
  check(lost and lost < out, string.format('loses it in the tunnel at %.1f s (it comes out at %.1f s)', lost or -1, out))
  check(back and back < out + (how == 'nothing known' and 12 or 4), string.format('sees it again %.1f s after the exit', (back or 999) - out))
  check(safe(r), 'flies smoothly and safely over the ridge')
end

-- 3. it stops inside: circles wider and wider, says so once
do
  local car = newCar(0, 2300, math.pi / 2, 30)
  local h, wide = air.new({random = random}), 0
  local r = run('Hides in the tunnel', h, car, newWorld(0), 110, function(t, c) return 0, c.y > 2720 and 0 or 14 end, function(t) if t > 60 then wide = max(wide, sqrt((h.x - h.lost.x) ^ 2 + (h.y - h.lost.y) ^ 2)) end end)
  local n = 0 for _, e in ipairs(r.news) do if e[2] == 'air_lost' then n = n + 1 end end
  check(not h.sees and h.mode == 'search' and n == 1, 'keeps searching, one radio message')
  check(wide > 150 and wide < 420, string.format('looks up to %.0f m around the place', wide))
  check(safe(r), 'flies smoothly and safely')
end

-- 4. slow and standing: circles above it
do
  local car = newCar(400, 0, 0, 3)
  local h, a, turned, last = air.new({random = random}), nil, 0, nil
  local r = run('Slow suspect', h, car, newWorld(1e6), 90, function(t) return 0.1, t > 50 and 0 or 5 end, function(t, c)
    if t > 45 then
      local b = math.atan2(h.y - c.y, h.x - c.x)
      if last then turned = turned + (b - last + math.pi) % (2 * math.pi) - math.pi end
      last = b
    end
  end)
  check(abs(turned) > 2, string.format('hangs in front of it first, then circles, %.1f rounds in 45 s', abs(turned) / 6.283))
  check(h.sees and h.z - car.z > 10 and h.z - car.z < 32, string.format('%.0f m above it', h.z - car.z))
  check(safe(r), 'flies smoothly and safely')
end

-- 5. trees: the road goes through a forest for a while
do
  local trees, n = {}, 0
  for i = 1, 60 do for side = -1, 1, 2 do
    trees[n + 1], trees[n + 2], trees[n + 3], trees[n + 4], trees[n + 5] = side * 4.5, -400 + i * 7, road(0, -400 + i * 7), 4.5, 15
    n = n + 5
  end end
  local world = newWorld(1e6)
  world.cover = function(x, y, z, ex, ey, ez) return air.shade(trees, n, x, y, z, ex, ey, ez) end
  local car = newCar(0, -1500, math.pi / 2, 22)
  local h = air.new({random = random})
  local r = run('Forest road', h, car, world, 95, function() return 0, 22 end)
  local at, text = when(r, 'air_lost')
  check(at and text:find('trees'), 'loses it under the trees: ' .. tostring(text))
  check(at and when(r, 'air_visual', at) ~= nil, 'and finds it behind them')
  local one = {4, 0, 0, 3, 14}
  check(air.shade(one, 5, 0, 0, 0, 40, 0, 80) > 0.6 and air.shade(one, 5, 0, 0, 0, -40, 0, 80) == 0 and air.shade(one, 5, 0, 0, 0, 80, 0, 2) < 0.2, 'one tree hides on its own side only, not under its crown')
  -- police cars see it in there and say so: stays above it
  car = newCar(0, -900, math.pi / 2, 14)
  h = air.new({random = random})
  r = run('Forest road, ground units see it', h, car, world, 80, function() return 0, 12 end, function(t, c) c.radio = true end)
  check(h.mode == 'follow' and h.distance < 170, 'stays with it on the word of the ground units')
end

-- 6. fuel, coming back, going home
do
  local car = newCar(0, -3000, math.pi / 2, 20)
  local h = air.new({random = random, fuel = 60, rest = 30})
  local home, again
  local r = run('Fuel', h, car, newWorld(1e6), 170, function(t) return 0.05, 20 end, function(t)
    if h.mode == 'away' and t > 1 then home = home or t end
    if home and not again and h.mode == 'arrive' then again = t end
  end)
  check(home and home > 60 and home < 100, string.format('away for fuel at %.0f s', home or -1))
  check(again and again - home > 29 and again - home < 32, 'back after its rest')
  air.dismiss(h)
  r = run('Going home', h, car, newWorld(1e6), 40, function() return 0, 20 end)
  check(h.gone and not h.visible and not h.sees, 'leaves when told')
  air.call(h)
  air.update(h, car, newWorld(1e6), 0.02)
  check(not h.gone, 'and can be called again')
end

-- 7. a tower and a cliff in the way
do
  local car = newCar(900, 500, math.pi / 2, 40)
  local r = run('Tower on the way', air.new({random = random}), car, newWorld(1e6), 60, function() return 0, 40 end)
  check(safe(r), string.format('over the tower with %.0f m to spare', r.low))
  local world = newWorld(1e6)
  world.surface = function(x, y) return y > 0 and 160 or 0 end -- a 160 m cliff
  world.ground = world.surface
  car = newCar(0, -900, math.pi / 2, 42)
  local h = air.new({random = random})
  r = run('Cliff', h, car, world, 60, function() return 0, 42 end, function(t, c) c.z, c.radio = c.y > 0 and 160 or 0, true end)
  check(r.low >= 8, string.format('over the cliff with %.0f m to spare', r.low))
end

-- 8. how it leans: turning right puts the right side down, speeding up puts the nose down
do
  local car = newCar(0, -5000, math.pi / 2, 30)
  local h, right, dive = air.new({random = random}), 0, 0
  run('Long right bend', h, car, newWorld(1e6), 60, function(t) return t > 30 and -0.12 or 0, 30 end, function(t)
    if t > 40 then right = right + (h.ux * h.dy - h.uy * h.dx > 0.02 and 1 or -1) end
  end)
  check(right > 600, 'leans into a right bend')
end

-- 9. garbage: a minute of flying must not pile up
do
  local car, world = newCar(0, 0, 1, 30), newWorld(1e6)
  local h = air.new({random = random})
  for i = 1, 1800 do drive(car, 0, 30, 1 / 60) air.update(h, car, world, 1 / 60) end
  collectgarbage() collectgarbage('stop')
  local before = collectgarbage('count')
  for i = 1, 3600 do drive(car, 0, 30, 1 / 60) air.update(h, car, world, 1 / 60) end
  local used = collectgarbage('count') - before
  collectgarbage('restart')
  local t = os.clock()
  for i = 1, 60000 do air.update(h, car, world, 1 / 60) end
  check(used < 1000, string.format('%.1f KB of garbage in a minute, %.4f ms per frame (with this test landscape)', used, (os.clock() - t) / 60))
end

-- 10. low and in front of the driver, on real roads: three drives that were recorded in the game, and a made-up town
do
  local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')
  local floor, atan2, pi = math.floor, math.atan2, math.pi
  local function build(nodes, edges, trees, surface)
    local graph, positions, radius, hash = {}, {}, {}, {}
    for i, n in ipairs(nodes) do positions[i], radius[i], graph[i] = {x = n[1], y = n[2], z = n[3]}, n[4], {} end
    for _, e in ipairs(edges) do
      local a, b = e[1], e[2]
      graph[a][b] = {inNode = a, oneWay = e[3], drivability = e[4]}
      graph[b][a] = graph[a][b]
      local p, q, seen = positions[a], positions[b], {}
      local len = max(0.1, sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2))
      for d = 0, len, 8 do
        local cx, cy = floor((p.x + (q.x - p.x) * d / len) / 40), floor((p.y + (q.y - p.y) * d / len) / 40)
        for i = -1, 1 do for j = -1, 1 do
          local k = (cx + i) * 100000 + cy + j
          if not seen[k] then seen[k], hash[k] = true, hash[k] or {} table.insert(hash[k], {a, b}) end
        end end
      end
    end
    local function closest(x, y)
      local best, far, height = nil, 1e18, 0
      for _, e in ipairs(hash[floor(x / 40) * 100000 + floor(y / 40)] or {}) do
        local p, q = positions[e[1]], positions[e[2]]
        local ex, ey = q.x - p.x, q.y - p.y
        local t = max(0, min(1, ((x - p.x) * ex + (y - p.y) * ey) / max(1e-6, ex * ex + ey * ey)))
        local d = (x - p.x - ex * t) ^ 2 + (y - p.y - ey * t) ^ 2
        if d < far then best, far, height = e, d, p.z + (q.z - p.z) * t end
      end
      if best then return best[1], best[2], sqrt(far), height end
    end
    local w = {net = {graph = graph, positions = positions, radius = radius, closest = closest}}
    w.surface = function(x, y) return surface(x, y, closest) end
    w.ground = w.surface
    w.clear = function(ax, ay, az, bx, by, bz)
      local n = math.ceil(sqrt((bx - ax) ^ 2 + (by - ay) ^ 2 + (bz - az) ^ 2) / 4)
      for i = 1, n - 1 do local t = i / n if az + (bz - az) * t < w.surface(ax + (bx - ax) * t, ay + (by - ay) * t) - 0.3 then return false end end
      return true
    end
    if trees then
      local cells, list = {}, {}
      for _, t in ipairs(trees) do
        local k = floor(t[1] / 40) * 100000 + floor(t[2] / 40)
        cells[k] = cells[k] or {}
        table.insert(cells[k], {t[1], t[2], w.surface(t[1], t[2]), 3, 14})
      end
      w.tall = function(x, y, r)
        local n = 0
        for i = floor((x - r) / 40), floor((x + r) / 40) do for j = floor((y - r) / 40), floor((y + r) / 40) do
          for _, t in ipairs(cells[i * 100000 + j] or {}) do
            if (t[1] - x) ^ 2 + (t[2] - y) ^ 2 < r * r then for q = 1, 5 do list[n + q] = t[q] end n = n + 5 end
          end
        end end
        return list, n
      end
    end
    return w
  end
  local map = dofile('dev_tests/world_snowy.lua')
  local mountain = build(map.nodes, map.edges, map.trees, function(x, y, closest) -- the recording has no ground: hillsides next to the roads
    local _, _, d, z = closest(x, y)
    return d and z + max(-25, min(35, max(0, d - 7) * 0.45 * sin(x / 90) * cos(y / 70))) or 1500
  end)
  local nodes, edges, N = {}, {}, 16
  for i = 0, N do for j = 0, N do
    nodes[#nodes + 1] = {i * 90, j * 90, 10, 7}
    local a = #nodes
    if i < N then edges[#edges + 1] = {a, a + N + 1, false, 1} end
    if j < N then edges[#edges + 1] = {a, a + 1, false, 1} end
  end end
  local town = build(nodes, edges, nil, function(x, y) -- houses of 6 to 22 m along streets of 24 m
    local bx, by = floor(x / 90), floor(y / 90)
    local ix, iy = x - bx * 90, y - by * 90
    return ix > 12 and ix < 78 and iy > 12 and iy < 78 and bx >= 0 and by >= 0 and bx < N and by < N and 16 + (bx * 7 + by * 13) % 5 * 4 or 10
  end)
  local function replay(d)
    local i = 1
    return function(t)
      while d[i + 1] and d[i + 1][1] <= t do i = i + 1 end
      if not d[i + 3] then return end
      local a, b, p, q = d[i], d[i + 1], d[max(1, i - 1)], d[i + 2]
      local dt = b[1] - a[1]
      local u = (t - a[1]) / dt
      local f, g = dt / max(0.01, b[1] - p[1]), dt / (q[1] - a[1])
      local h1, h2, h3, h4 = 2 * u ^ 3 - 3 * u ^ 2 + 1, u ^ 3 - 2 * u ^ 2 + u, -2 * u ^ 3 + 3 * u ^ 2, u ^ 3 - u ^ 2
      return h1 * a[2] + h2 * (b[2] - p[2]) * f + h3 * b[2] + h4 * (q[2] - a[2]) * g, h1 * a[3] + h2 * (b[3] - p[3]) * f + h3 * b[3] + h4 * (q[3] - a[3]) * g
    end
  end
  -- somebody driving through the town, turning off at every third corner or so, slowing down for it
  local function wander(top)
    local points, corners, turns, x, y, dx, dy = {{720, 90, 10}}, {}, {}, 720, 90, 0, 1
    for i = 1, 120 do
      x, y = x + dx * 90, y + dy * 90
      points[#points + 1] = {x - dx * 18, y - dy * 18, 10} -- the bend itself is short
      local way = random() < 0.35 and (random() < 0.5 and 1 or -1) or 0
      for _, try in ipairs({way, 1, -1}) do
        local nx, ny = try == 0 and dx or -dy * try, try == 0 and dy or dx * try
        if x + nx * 90 >= 90 and x + nx * 90 <= 1350 and y + ny * 90 >= 90 and y + ny * 90 <= 1350 then way, dx, dy = try, nx, ny break end
      end
      points[#points + 1], corners[i] = {x, y, 10}, {x, y}
      points[#points + 1] = {x + dx * 18, y + dy * 18, 10}
      turns[i] = way == 0 and 'straight' or way > 0 and 'left' or 'right'
    end
    local line = roadnet.newLine(points)
    local s, v, last, corner = 0, 5, 0, 1
    return function(t)
      local dt = t - last
      last = t
      local most = roadnet.cornerSpeed(line, function(l, d) return l:at(max(0, d)) end, s, v, 1)
      v = v + max(-9, min(5, (min(top, most) - v) * 3)) * dt
      s = s + v * dt
      local x, y = line:at(s)
      local c = corners[corner]
      local to = sqrt((c[1] - x) ^ 2 + (c[2] - y) ^ 2)
      if to < 15 then corner = corner + 1 end
      return x, y, turns[corner], to
    end
  end
  local all = {n = 0, ahead = 0, view = 0, right = 0, asked = 0, sure = 0}
  local function follow(name, w, drive, seconds)
    local h, c, dt = air.new({random = random, fuel = 1e9}), {radio = true}, 1 / 60
    local r = {n = 0, ahead = 0, view = 0, seen = 0, heights = {}, low = 1e9, trees = 1e9, car = 1e9, push = 0, jerk = 0, jump = 0, moves = {}}
    local px, py = drive(0)
    local sx, sy, cam, vx, vy, z, ax, ay, asked = 0, 0, 0, nil, nil, nil, nil, nil, nil
    for i = 1, seconds * 60 do
      local x, y, turn, to = drive(i * dt)
      if not x then break end
      sx, sy = sx + ((x - px) / dt - sx) * 0.15, sy + ((y - py) / dt - sy) * 0.15
      px, py = x, y
      local _, _, _, road = w.net.closest(x, y)
      c.x, c.y, c.z, c.vx, c.vy, c.speed = x, y, (road or w.surface(x, y)) + 0.7, sx, sy, sqrt(sx * sx + sy * sy)
      air.update(h, c, w, dt)
      if c.speed > 2 then cam = cam + ((atan2(sy, sx) - cam + pi) % (2 * pi) - pi) * min(1, dt / 0.25) end -- the camera behind the car
      if turn and to < 22 and to >= 15 and asked ~= turn .. floor(x / 90 + 0.5) .. '/' .. floor(y / 90 + 0.5) and c.speed > 5 then
        asked = turn .. floor(x / 90 + 0.5) .. '/' .. floor(y / 90 + 0.5)
        all.asked, all.right = all.asked + 1, all.right + ((h.guess == 'straight') == (turn == 'straight') and 1 or 0) -- the brakes give a turn away, not the side
      end
      if h.visible then
        if vx then
          local nx, ny = (h.vx - vx) / dt, (h.vy - vy) / dt
          r.push, r.jump = max(r.push, sqrt(nx * nx + ny * ny)), max(r.jump, abs(h.z - z) / dt)
          if ax then r.jerk = max(r.jerk, sqrt((nx - ax) ^ 2 + (ny - ay) ^ 2) / dt) end
          ax, ay = nx, ny
        end
        vx, vy, z = h.vx, h.vy, h.z
        local top = w.surface(h.x, h.y)
        for a = 0, 5 do top = max(top, w.surface(h.x + 5 * cos(a * pi / 3), h.y + 5 * sin(a * pi / 3))) end
        r.low = min(r.low, h.z - top)
        if w.tall then local list, n = w.tall(h.x, h.y, 7) for j = 1, n, 5 do r.trees = min(r.trees, h.z - list[j + 2] - list[j + 4]) end end
        if (h.x - x) ^ 2 + (h.y - y) ^ 2 < 100 then r.car = min(r.car, h.z - c.z) end
      end
      if h.mode ~= 'arrive' and i > 900 then
        r.n = r.n + 1
        local rx, ry = h.x - x + 6 * cos(cam), h.y - y + 6 * sin(cam)
        local ahead, side = rx * cos(cam) + ry * sin(cam), rx * sin(cam) - ry * cos(cam)
        if ahead > 10 then
          r.ahead = r.ahead + 1
          if abs(side) < ahead and h.z - c.z - 2.1 < 0.277 * sqrt(rx * rx + ry * ry) then r.view = r.view + 1 end -- 45 degrees to each side, 15.5 up
        end
        if h.sees then r.seen = r.seen + 1 end
        r.heights[#r.heights + 1] = h.z - c.z
        r.moves[h.move] = (r.moves[h.move] or 0) + dt
      end
    end
    table.sort(r.heights)
    local list = {} for m, t in pairs(r.moves) do list[#list + 1] = string.format('%s %.0f s', m, t) end table.sort(list)
    print(string.format('%s: height %.0f m (half of the time), %.0f m (nine tenths), ahead %.0f %%, in the picture %.0f %%, sees it %.0f %%, clear of ground and houses by %.1f m, trees %.1f m, car %.1f m, %s', name,
      r.heights[floor(#r.heights / 2)], r.heights[floor(#r.heights * 0.9)], 100 * r.ahead / r.n, 100 * r.view / r.n, 100 * r.seen / r.n, r.low, r.trees, r.car, table.concat(list, ', ')))
    check(r.low > 6 and r.trees > 2.5 and r.car > 9, 'touches nothing: ground, houses, trees, the car')
    check(r.push <= 12.6 and r.jerk < 60 and r.jump < 21, string.format('no jumps: push %.1f m/s2, jerk %.0f m/s3, up and down %.0f m/s', r.push, r.jerk, r.jump))
    check(r.seen / r.n > 0.8, 'keeps its eyes on it')
    all.n, all.ahead, all.view = all.n + 1, all.ahead + r.ahead / r.n, all.view + r.view / r.n
    all.low = max(all.low or 0, r.heights[floor(#r.heights / 2)])
    return r
  end
  for i, d in ipairs(map.drives) do follow('Recorded drive ' .. i, mountain, replay(d), 150) end
  follow('Town, 72 km/h', town, wander(20), 100)
  follow('Town, 100 km/h', town, wander(28), 100)
  print(string.format('all drives: ahead of the car %.0f %% of the time, in the picture of the camera behind it %.0f %%, 20 m before a corner it knew whether the car turns off %d of %d times', 100 * all.ahead / all.n, 100 * all.view / all.n, all.right, all.asked))
  check(all.low < 30, 'flies low')
  check(all.ahead / all.n > 0.7, 'most of the time ahead of the car')
  check(all.view / all.n > 0.35, 'and often in the picture')
  check(all.right / all.asked > 0.8, 'guesses at a corner whether it turns off')
end

---------------------------------------------------------------------------------------------------
-- helicopter.lua against a stand-in for the game
---------------------------------------------------------------------------------------------------
print('helicopter.lua')
table.clear = realRequire('table.clear')
pcall(function() table.new = realRequire('table.new') end)
nop = nop or function() end
log = function(l, t, m) if l ~= 'D' then print('  [' .. l .. '] ' .. tostring(m)) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local objects, nextId, missing, forestBroken = {}, 1, {}, false
local Obj = {}
Obj.__index = Obj
function Obj:setField(k, i, v) assert(type(k) == 'string' and i == 0 and type(v) == 'string', 'setField ' .. tostring(k)) self.fields[k] = v end
function Obj:registerObject(n) assert(not self.id) self.name, self.id = n, nextId nextId = nextId + 1 objects[self.id] = self end
function Obj:getId() return self.id end
function Obj:delete() assert(objects[self.id], 'deleted twice') objects[self.id] = nil end
function Obj:setPosition(p) self.pos = vec3(p) end
function Obj:setPosRot(x, y, z, a, b, c, d) assert(x == x and a == a and abs(a * a + b * b + c * c + d * d - 1) < 1e-4) self.pos, self.rot, self.moves = vec3(x, y, z), quat(a, b, c, d), (self.moves or 0) + 1 end
function Obj:setTransform() end
function Obj:play() self.playing = true end
function Obj:stop() self.playing = false end
function Obj:postApply() end
createObject = function(class) return setmetatable({class = class, fields = {}}, Obj) end
simObjectExists = function(o) return objects[o.id] ~= nil end
scenetree = {findObjectById = function(id) return objects[id] end, findObject = function(n) for _, o in pairs(objects) do if o.name == n then return o end end end}
Sim = {upcast = function(o) return o end}
MatrixF = function() return {} end
FS = {fileExists = function(_, f)
  if missing[f] then return false end
  local file = io.open('policecommand' .. f, 'rb') -- the real files must be where the script looks
  if file then file:close() return true end
  return false
end}
loadJsonMaterialsFile = function(f) assert(FS:fileExists(f)) MATERIALS_LOADED = true end
local land = newWorld(1e6)
be = {getSurfaceHeightBelow = function(_, p) return land.ground(p.x, p.y) end}
castRayStatic = function(o, d, l) assert(abs(d:length() - 1) < 1e-4) local e = o + d * l return land.clear(o.x, o.y, o.z, e.x, e.y, e.z) and l or l * 0.5 end
local isDark = true
core_environment = {getLightState = function() return {isNight = isDark} end}
local function tree(x, y, file, high) return {getData = function() return {getShapeFile = function() return file end} end, getObjBox = function() return {minExtents = vec3(-4, -4, 0), maxExtents = vec3(4, 4, high or 15)} end, getScale = function() return 1 end, getPosition = function() return vec3(x, y, hills(x, y)) end} end
local wood = {tree(0, 3, 'levels/a/eca_rock.dae')}
for i = 0, 7 do wood[#wood + 1] = tree(6 * cos(i * 0.785), 6 * sin(i * 0.785), 'levels/a/tree_oak_large.dae') end
core_forest = {getForestObject = function() return {getData = function() return {getItemsCircle = function(_, p, r) if forestBroken then error('odd forest') end assert(p.x and r) return p:length() < 80 and wood or {} end} end} end}

local heli = require('/lua/ge/extensions/policecommand/helicopter')
local function count_() local n = 0 for _ in pairs(objects) do n = n + 1 end return n end
local function fly(car, seconds, rate)
  local sees
  for i = 1, seconds * 60 do drive(car, rate or 0, 30, 1 / 60) sees = heli.update(1 / 60, car) end
  return sees
end
do
  local car = newCar(0, -5000, math.pi / 2, 30)
  check(heli.update(0.02, car) == false and heli.state() == nil, 'does nothing before it is started')
  heli.prepare()
  local body, rotor, lamp, sound = scenetree.findObject('policecommand_air_body'), scenetree.findObject('policecommand_air_rotor'), scenetree.findObject('policecommand_air_lamp'), scenetree.findObject('policecommand_air_sound')
  check(body and rotor and lamp and sound and body.hidden and MATERIALS_LOADED, 'makes its four objects, unseen')
  check(body.fields.collisionType == 'None' and rotor.fields.collisionType == 'None', 'without collision')
  heli.start({random = random})
  check(fly(car, 40), 'sees the suspect')
  local s = heli.state()
  check(not body.hidden and body.moves > 2000 and s.drawn and s.name == 'Air 1', 'drawn and moved every frame, ' .. s.doing)
  check((body.pos - vec3(s.x, s.y, s.z)):length() < 1e-3, 'body is where the flight says')
  local nose, top = body.rot * vec3(0, 1, 0), body.rot * vec3(0, 0, 1)
  check(abs(nose.x - s.dx) < 1e-3 and abs(nose.y - s.dy) < 1e-3, 'nose (+Y of the model) points where it flies')
  fly(car, 6, -0.3) -- leaning now
  top, s = body.rot * vec3(0, 0, 1), heli.state()
  local axis = rotor.rot * vec3(0, 0, 1)
  axis = vec3(axis)
  check(axis:dot(top) > 0.9999 and top.z < 0.999, 'rotor turns on its own axis, also when it leans')
  local blade = rotor.rot * vec3(1, 0, 0)
  fly(car, 2 / 60)
  check(blade:dot(rotor.rot * vec3(1, 0, 0)) < 0.95, 'rotor spins')
  local beam = lamp.rot * vec3(0, 1, 0)
  local want = (vec3(car.x, car.y, car.z) - lamp.pos):normalized()
  check(lamp.fields.isEnabled == 'true' and beam:dot(want) > 0.985, string.format('lamp is on at night and points at it (%.1f deg off)', math.deg(math.acos(min(1, beam:dot(want))))))
  check(sound.playing and (sound.pos - body.pos):length() < 1, 'rotor sound is with it')
  heli.pause()
  check(not sound.playing, 'quiet while the game is paused')
  isDark = false
  fly(car, 3)
  check(lamp.fields.isEnabled == 'false', 'lamp off by day')
  local e, text = heli.news()
  check(e == 'air_on' and text and heli.news() == 'air_visual' and heli.news() == nil, 'radio events in order')
  print(string.format('  %.1f rays a second', heli.state().rays))
  heli.stop()
  fly(car, 45)
  check(not heli.active() and body.hidden and not sound.playing, 'gone after stop, objects kept for the next time')
  heli.start({random = random})
  check(count_() == 4, 'starts again without new objects')
  heli.cleanup()
  check(count_() == 0 and not heli.active(), 'cleanup removes everything')
  heli.cleanup()
  -- the map was closed: the objects are already gone
  heli.start({random = random}) fly(car, 2)
  for k in pairs(objects) do objects[k] = nil end
  check(pcall(fly, car, 1) and pcall(heli.cleanup), 'no error when the map took the objects away')
  -- low as it flies it looks in under high crowns, so these are small trees around the car
  wood = {tree(0, 3, 'levels/a/eca_rock.dae')}
  for i = 0, 11 do wood[#wood + 1] = tree(12 * cos(i * 0.5236), 12 * sin(i * 0.5236), 'levels/a/tree_oak_large.dae', 10) end
  -- trees, and a forest that cannot be read
  car = newCar(0, -300, math.pi / 2, 30)
  heli.start({random = random, fuel = 900}) heli.prepare()
  local parked = {x = 0, y = 0, z = hills(0, 0), vx = 0, vy = 0, speed = 0}
  local cover = 0
  for i = 1, 60 * 60 do heli.update(1 / 60, parked) cover = max(cover, heli.state().cover) end
  check(cover > 0.5, string.format('trees around a parked car count, %.2f', cover))
  forestBroken = true
  check(pcall(function() for i = 1, 120 do heli.update(1 / 60, parked) end end), 'a forest that cannot be read is left out')
  heli.cleanup()
  forestBroken = false
  -- no model, no sound
  missing['/art/helicopter/helicopter_body.dae'], missing['/art/helicopter/helicopter_rotor.dae'], missing['/art/helicopter/rotor_loop.wav'] = true, true, true
  car = newCar(0, -5000, math.pi / 2, 30)
  heli.start({random = random})
  check(fly(car, 40) and not heli.state().drawn, 'without its files it is unseen but still works')
  heli.cleanup()
  check(count_() == 0, 'nothing left behind')
  -- as in mock_game.lua: hardly any of the game is there
  FS, createObject, scenetree, core_environment, core_forest, Sim, MatrixF = nil
  log = function() end
  heli.start({random = random})
  check(fly(car, 30) and pcall(heli.cleanup), 'works without the drawing part of the game')
end
print(string.format('%d checks, %d failed', count, failed))
if failed > 0 then error('failed', 0) end
