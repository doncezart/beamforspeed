-- One police car on a road between two barriers: turning round, spike strips and roadblocks.
-- The car is a bicycle model that pivots on its rear axle, with a real body (four corners), limited grip, steering that needs time
-- and an automatic that needs 1.3 s to change direction. The barriers stand exactly on the edges of the road.
-- Usage: turns.lua [turn|strip|block|wedged] [story]   env MOD = folder with another version of the mod to compare
--        env ONLY = part of a scene name, SHIFT = s for a change of direction, OFTEN = s between two looks at the road (0.4 as in the game)
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/vehicle/?.lua;' .. package.path
local Driver = require('extensions/policecommand/driverCore')
local sin, cos, sqrt, abs, max, min, tan = math.sin, math.cos, math.sqrt, math.abs, math.max, math.min, math.tan
local function clamp(v, a, b) return max(a, min(b, v)) end
local DT, SHIFT, OFTEN, ONLY = 1 / 50, tonumber(os.getenv('SHIFT') or 1.3), tonumber(os.getenv('OFTEN') or 0.4), os.getenv('ONLY')
local KICK = os.getenv('KICK') ~= '0' and (function() local f = io.open(MOD .. '/lua/vehicle/extensions/policecommand/pursuit.lua'); local t = f and f:read('*a') or ''; if f then f:close() end return t:find('function M.kick', 1, true) end)()
local STORY = arg[2] == 'story'
local WALK = 1.4 -- m/s, a touch slower than this is walking pace

-- x, y = middle of the rear axle, h = heading (0 = +y, turning right makes it bigger), vf / vr = speed along and across the car
local function newCar(x, y, h, v, length, width)
  length = length or 5
  local c = {h = h, vf = v or 0, vr = 0, yaw = 0, steer = 0, thr = 0, brk = 0, gear = 1, shift = 0, length = length, width = width or 1.95, base = length * 0.58, tail = length * 0.2, drv = Driver.new(), hits = 0, hard = 0, worst = 0, since = 9, half = 4.5, bars = {}}
  c.x, c.y = x - sin(h) * (length * 0.5 - c.tail), y - cos(h) * (length * 0.5 - c.tail) -- given is the middle of the car
  return c
end
local function nose(c) return sin(c.h), cos(c.h) end
local function front(c) local dx, dy = nose(c); return c.x + dx * (c.length - c.tail), c.y + dy * (c.length - c.tail), dx, dy end

-- solid things: the two barriers x = -half and x = half, and other cars as four sided boxes (only the barriers for the rays, as in the game)
local function castLine(c, ax, ay, bx, by)
  local best = 1
  for s = -1, 1, 2 do local w = s * c.half; local t = (w - ax) / (bx - ax); if bx ~= ax and t >= 0 and t < best and (bx - ax) * s > 0 then best = t end end
  return best
end
local function rayFor(c) return function(side, angle, dist, back)
  local x, y, dx, dy = front(c); local rx, ry = dy, -dx -- right of the car
  x, y = x + rx * side, y + ry * side
  local fx, fy = dx * cos(angle), dy * cos(angle)
  if back then x, y, fx, fy = x - dx * c.length, y - dy * c.length, -fx, -fy end
  fx, fy = fx + rx * sin(angle), fy + ry * sin(angle)
  return castLine(c, x, y, x + fx * dist, y + fy * dist) * dist end end
local function pieceFor(c) return function(ax, ay, bx, by)
  local t = castLine(c, ax, ay, bx, by); if t < 1 then return t * sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) end end end

local function corners(c, f) local x, y, dx, dy = front(c); local rx, ry, w = dy, -dx, c.width * 0.5
  for i = 0, 1 do for s = -1, 1, 2 do f(x - dx * c.length * i + rx * w * s, y - dy * c.length * i + ry * w * s) end end end

local function step(c, cmd, grip)
  local fx, fy, dx, dy = front(c)
  c.ego = c.ego or {}; local e = c.ego
  e.x, e.y, e.dx, e.dy, e.speed, e.width, e.length, e.grip = fx, fy, dx, dy, c.vf, c.width, c.length, grip; e.quick = SHIFT < 1
  local mode, a, b, want = Driver.step(c.drv, e, cmd, c.ray, DT, c.piece)
  assert(a == a and b == b, 'nan')
  local steer, thr, brk, hand = 0, 0, 0, 0
  if mode == 'pedals' then steer, thr, hand = a, b, want
  else local tx, ty = a - fx, b - fy; local len = sqrt(tx * tx + ty * ty) + 1e-9
    steer = clamp(math.asin(clamp((tx * dy - ty * dx) / len, -1, 1)) * 1.2, -1, 1); thr, brk = clamp(want - c.vf, 0, 1), clamp((c.vf - want) * 0.7, 0, 1); if want < 0.1 then brk = max(brk, 0.3) end; if c.vf < -0.3 then thr, brk = 0, 1 end end
  if thr < 0 and c.vf > 0.4 then thr, brk = 0, -thr elseif thr > 0 and c.vf < -0.4 then thr, brk = 0, thr end
  local wantGear = thr < 0 and -1 or thr > 0 and 1 or c.gear
  if wantGear ~= c.gear then thr, brk = 0, max(brk, 0.3); c.shift = c.shift + DT; if c.shift > SHIFT then c.gear, c.shift = wantGear, 0 end else c.shift = 0 end
  c.steer = c.steer + clamp(steer - c.steer, -3.5 * DT, 3.5 * DT); c.thr = c.thr + (thr - c.thr) * min(1, DT / 0.2); c.brk = c.brk + (brk - c.brk) * min(1, DT / 0.1)
  local top, vf, vr = 9.81 * grip, c.vf, c.vr
  local sliding = abs(vr) > 1
  if KICK and c.drv.doing == 'turning around' and mode == 'pedals' and abs(b) > 0.7 and b * vf > -0.5 and c.shift == 0 and abs(vf) < 4.2 then vf = vf + 5 * (b < 0 and -1 or 1) * min(1, (4.5 - abs(vf)) / 2) * DT end -- as pursuit.kick
  local slow = max(c.brk, hand * 0.4) * top
  local side = sqrt(max(0.1, 1 - (slow / top * 0.8) ^ 2)) * top -- braking hard leaves less grip for turning
  local yaw = clamp(vf / c.base * tan(c.steer * 0.6), -side / max(abs(vf), 0.5), side / max(abs(vf), 0.5))
  if hand > 0.5 and abs(vf) > 2 then yaw = c.steer * 2.2 end
  c.yaw = c.yaw + (yaw - c.yaw) * min(1, DT / (sliding and 0.35 or 0.12))
  -- the speed keeps its direction in the world while the car turns under it; the tyres then pull it back in line
  local turn = c.yaw * DT; vf, vr = vf * cos(turn) + vr * sin(turn), vr * cos(turn) - vf * sin(turn); c.h = c.h + turn
  local pull = min(4.5, top * 0.6); vf = vf + c.thr * min(pull, pull * 18 / max(abs(vf), 1)) * DT
  local s = (slow + 0.15) * DT; vf = abs(vf) < s and 0 or vf - (vf > 0 and s or -s)
  local hold = top * (hand > 0.5 and 0.5 or 1) * DT; vr = vr - clamp(vr, -hold, hold)
  c.vf, c.vr = vf, vr; dx, dy = nose(c)
  c.x, c.y = c.x + (dx * vf + dy * vr) * DT, c.y + (dy * vf - dx * vr) * DT
  -- barriers
  c.since = c.since + DT; local deep, sgn, at = 0, 0, 0
  corners(c, function(px, py) local d = abs(px) - c.half; if d > deep then deep, sgn, at = d, px > 0 and 1 or -1, py - c.y end end)
  if deep > 0 then
    local vn = (dx * c.vf + dy * c.vr + at * c.yaw) * sgn
    c.x = c.x - sgn * deep
    if vn > 0 then
      if c.since > 0.5 and vn > 0.1 then c.hits = c.hits + 1; c.hard = c.hard + (vn > WALK and 1 or 0); if STORY then print(string.format('        TOUCH at %.1f km/h, %s', vn * 3.6, c.drv.doing)) end end
      c.worst = max(c.worst, vn); c.since = 0
      -- a barrier takes away the speed into it, and turns the car along it
      local wx = dx * c.vf + dy * c.vr; local wy = dy * c.vf - dx * c.vr; wx = wx - sgn * vn * 0.8; wy = wy * 0.98
      c.vf, c.vr = wx * dx + wy * dy, wx * dy - wy * dx; c.yaw = c.yaw - sgn * (at > 0 and 1 or -1) * vn * 0.1
    end
  end
end

local function setup(c, half, road) c.half = half; c.ray, c.piece = rayFor(c), pieceFor(c); c.road = road ~= false and {} or nil end
local function look(c, t) -- the game side tells it about the road now and then, with the direction it is facing
  if not c.road then return {} end
  if not c.seen or t - c.seen >= OFTEN then c.seen = t; local _, dy = nose(c); local x, y = front(c); c.road[1], c.road[2], c.road[3], c.road[4], c.road[5], c.road[6] = 0, y, 0, dy < 0 and -1 or 1, c.half, c.half end
  return c.road
end
local function median(l) table.sort(l); return l[math.ceil(#l / 2)] or 0 end
local GRIPS = {{'dry', 0.9}, {'wet', 0.6}, {'snow', 0.32}}

local function turn(name, half, grip, v, lat, o)
  o = o or {}; local c = newCar(lat, 0, o.h or 0, v, o.length, o.width); setup(c, half, o.road); local t, done, away, no, path = 0, nil, nil, 0, {}
  local last
  while t < 45 do t = t + DT
    local x, y, _, dy = front(c); local back = dy < -0.55
    local cmd = {x = -half * 0.45, y = min(y - 25, -60), speed = 22, cars = {}, road = look(c, t)}
    if back then for i = 1, 6 do path[i * 2 - 1], path[i * 2] = -half * 0.45, y - i * 7 end; cmd.path = path end
    step(c, cmd, grip); if c.drv.doing == 'no room to turn' then no = no + DT end
    if dy < -0.7 then done = done or t else done = nil end
    if STORY and math.floor(t * 4) ~= last then last = math.floor(t * 4); print(string.format('   %5.2f x %5.1f y %5.1f head %4.0f v %5.1f gear %2d steer %5.2f %s', t, c.x, c.y, math.deg(c.h), c.vf, c.gear, c.steer, c.drv.doing)) end
    if done and y < -30 then away = t break end
  end
  return {name = name, time = away and done or nil, away = away, hits = c.hits, hard = c.hard, worst = c.worst, no = no, y = c.y}
end

local function report(title, list)
  local times, fails, hits, hard, worst, no, aways = {}, 0, 0, 0, 0, 0, {}
  for _, r in ipairs(list) do if r.time then times[#times + 1], aways[#aways + 1] = r.time, r.away elseif r.no > 0 then no = no + 1 else fails = fails + 1 end; hits, hard, worst = hits + r.hits, hard + r.hard, max(worst, r.worst) end
  print(string.format('%-26s %3d runs | turned round in %4.1f s (slowest %4.1f), 30 m back after %4.1f s | failed %2d, no room %2d | touches %3d, above walking pace %2d, worst %2.0f km/h', title, #list, median(times), times[#times] or 0, median(aways), fails, no, hits, hard, worst * 3.6))
  return times
end

local what = arg[1] or 'all'
if what == 'all' or what == 'turn' then
  for _, half in ipairs({3, 3.5, 4.5, 6}) do local all = {}
    for _, g in ipairs(GRIPS) do local list = {}
      for _, kmh in ipairs({0, 30, 60}) do for _, lat in ipairs({half * 0.5, 0, half - 1.35, -half * 0.5}) do
        local name = string.format('%g m %s %d km/h at %.1f', half * 2, g[1], kmh, lat)
        if not ONLY or name:find(ONLY, 1, true) then if STORY then print(name) end
          local r = turn(name, half, g[2], kmh / 3.6, lat); list[#list + 1] = r; all[#all + 1] = r
          if ONLY or os.getenv('ALL') then print(string.format('  %-28s %s away %s touches %d hard %d worst %.0f', name, r.time and string.format('%.1f', r.time) or 'FAIL', r.away and string.format('%.1f', r.away) or '-', r.hits, r.hard, r.worst * 3.6)) end end end end
      if not ONLY then report(string.format('%g m wide, %s', half * 2, g[1]), list) end
    end
    if not ONLY then report(string.format('%g m WIDE, ALL', half * 2), all) end
  end
  if not ONLY then
    local list = {}; for _, half in ipairs({4.5, 6}) do for _, g in ipairs(GRIPS) do for _, kmh in ipairs({0, 40}) do list[#list + 1] = turn('truck', half, g[2], kmh / 3.6, half * 0.4, {length = 7.5, width = 2.3}) end end end
    report('7.5 m truck, 9 and 12 m', list)
    list = {}; for _, half in ipairs({3.5, 4.5}) do for _, g in ipairs(GRIPS) do for _, kmh in ipairs({0, 40}) do list[#list + 1] = turn('unknown', half, g[2], kmh / 3.6, half * 0.4, {road = false}) end end end
    report('road unknown, 7 and 9 m', list)
  end
end
if what == 'all' or what == 'wedged' then -- it has just run into the barrier with its nose and has to go back the other way, or on
  for _, k in ipairs({{'back', 1}, {'on', 2}}) do local list = {}
    for _, half in ipairs({3.5, 4.5}) do for _, g in ipairs(GRIPS) do for _, h in ipairs({0.5, 1, 1.4}) do
      local x = half - (sin(h) * 2.5 + cos(h) * 0.975) - 0.02
      if STORY then print(k[1], half, g[1], h) end
      if k[2] == 1 then list[#list + 1] = turn('wedged', half, g[2], 0, x, {h = h})
      else local c = newCar(x, 0, h, 0); setup(c, half); local t, path = 0, {}
        while t < 45 do t = t + DT; local _, y = front(c); for i = 1, 6 do path[i * 2 - 1], path[i * 2] = half * 0.45, y + i * 7 end
          step(c, {x = half * 0.45, y = y + 15, speed = 20, cars = {}, path = path, road = look(c, t)}, g[2]); if STORY and math.floor(t * 4) ~= math.floor((t - DT) * 4) then print(string.format('   %5.2f x %5.1f y %5.1f head %4.0f v %5.1f gear %2d %s', t, c.x, c.y, math.deg(c.h), c.vf, c.gear, c.drv.doing)) end; if y > 35 then break end end
        list[#list + 1] = {time = t < 45 and t or nil, away = t, hits = c.hits, hard = c.hard, worst = c.worst, no = 0} end
    end end end
    report('nose in barrier, go ' .. k[1], list) end
end

-- Things across the road ahead. cars: x, y, dx, dy, speed, length; walls: ax, ay, bx, by
local function ahead(name, half, grip, kmh, lane, cars, walls, sight, goal)
  local c = newCar(lane, 0, 0, kmh / 3.6); setup(c, half); local t, over, bump, path, seen, slowest, dodge = 0, false, 0, {}, {}, 99, 0
  while t < 40 do t = t + DT
    local x, y, dx, dy = front(c); for i = #seen, 1, -1 do seen[i] = nil end
    for i = 1, #cars, 6 do if abs(cars[i + 1] - y) < sight and abs(cars[i + 1] - y) + abs(cars[i] - x) > 0 then for k = 0, 5 do seen[#seen + 1] = cars[i + k] end end end
    local far = clamp(c.vf * 1.5 + 9, 14, 58); for i = 1, 7 do path[i * 2 - 1], path[i * 2] = lane, y + far * i / 7 end
    step(c, {x = lane, y = y + max(10, c.vf), speed = max(kmh, 40) / 3.6, cars = seen, walls = walls, path = path, road = look(c, t)}, grip)
    if c.drv.doing == 'avoiding an obstacle' then dodge = dodge + DT end
    if STORY and math.floor(t * 4) ~= math.floor((t - DT) * 4) then print(string.format('   %5.2f x %5.1f y %5.1f head %4.0f v %5.1f %s', t, c.x, c.y, math.deg(c.h), c.vf, c.drv.doing)) end
    for i = 1, #walls, 4 do for k = 0, 40 do local px, py = walls[i] + (walls[i + 2] - walls[i]) * k / 40 - c.x, walls[i + 1] + (walls[i + 3] - walls[i + 1]) * k / 40 - c.y -- wheels, not bumpers
      dx, dy = nose(c); local a, b = px * dx + py * dy, abs(px * dy - py * dx); if b < c.width * 0.5 and (abs(a) < 0.2 or abs(a - c.base) < 0.2) then over = true end end end
    for i = 1, #cars, 6 do for k = -4, 4 do for w = -1, 1 do local px, py = cars[i] + cars[i + 2] * cars[i + 5] / 8 * k + cars[i + 3] * w * 0.95, cars[i + 1] + cars[i + 3] * cars[i + 5] / 8 * k - cars[i + 2] * w * 0.95
      x, y, dx, dy = front(c); local a, b = (px - x) * dx + (py - y) * dy, abs((px - x) * dy - (py - y) * dx); if a < 0 and a > -c.length and b < c.width * 0.5 then bump = max(bump, abs(c.vf)); if a > -1 then c.vf = min(c.vf, 0.5) end end end end end
    slowest = min(slowest, c.vf); if y > goal then break end
  end
  local passed = t < 40
  print(string.format('  %-52s %-4s | %s | %s | slowest %3.0f km/h, %4.1f s | barrier touches %d (worst %.0f km/h), swerving %.1f s', name, grip > 0.8 and 'dry' or grip > 0.5 and 'wet' or 'snow', passed and 'got past  ' or 'stopped at ' .. string.format('%.1f m', select(2, front(c))), over and 'OVER THE STRIP' or bump > 0 and string.format('HIT A CAR at %.0f km/h', bump * 3.6) or 'clean', slowest * 3.6, t, c.hits, c.worst * 3.6, dodge))
  return c
end
if what == 'all' or what == 'strip' then print('Spike strips (strip 120 m ahead)')
  for _, g in ipairs(GRIPS) do
    ahead('right half of 9 m closed, drives there at 80 km/h', 4.5, g[2], 80, 2, {}, {0.2, 120, 4.5, 120}, 200, 150)
    ahead('the same, parked car on the left, 3 m gap', 5.5, g[2], 80, 2, {-3.4, 120, 1, 0, 0, 4.2}, {1.7, 120, 5.5, 120}, 200, 150)
    ahead('whole road closed at 80 km/h', 4.5, g[2], 80, 2, {}, {-4.5, 120, 4.5, 120}, 200, 150)
  end
for _, g in ipairs(GRIPS) do for _, d in ipairs({1, 4, 8, 15}) do ahead('starts ' .. d .. ' m in front of the strip, other half is free', 4.5, g[2], 0, 2, {}, {0.2, 5 + d, 4.5, 5 + d}, 200, 40) end end
end
if what == 'all' or what == 'block' then print('Roadblocks (120 m ahead)')
  for _, g in ipairs(GRIPS) do for _, sight in ipairs({200, 45}) do local s = sight == 45 and ', seen from 45 m' or ''
    ahead('two cars, 3 m gap in the middle, 100 km/h' .. s, 6, g[2], 100, 2.5, {-3.9, 120, 1, 0, 0, 4.8, 3.9, 120, 1, 0, 0, 4.8}, {}, sight, 150)
    ahead('no gap, 100 km/h' .. s, 5, g[2], 100, 2, {-2.6, 120, 1, 0, 0, 5, 2.6, 120, 1, 0, 0, 5}, {}, sight, 150)
  end end
  ahead('nothing in the way: parked cars on both sides', 6, 0.9, 100, 0, {-4.7, 90, 0, 1, 0, 5, 4.7, 90, 0, 1, 0, 5, 4.7, 120, 0, 1, 0, 5}, {}, 200, 250)
end
