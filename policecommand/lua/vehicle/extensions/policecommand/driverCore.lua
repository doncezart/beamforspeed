-- One police driver: gets a point and a speed, and works out how to get there without hitting things.
-- Plain maths and no game calls, so it can be tested outside BeamNG.
-- Angles are in radians from the car's nose, positive = right.

local M = {}

local sin, cos, atan2, sqrt, abs, min, max, floor, pi = math.sin, math.cos, math.atan2, math.sqrt, math.abs, math.min, math.max, math.floor, math.pi

local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
local function sign(v) return v < 0 and -1 or 1 end

local RAYS = 4              -- obstacle rays per frame, spread over the sweep a bit differently every frame
local LANES = 4             -- extra rays per frame along the way it wants to go, side by side, so that no pole fits between them
local MEMORY = 2.5          -- s an obstacle point is remembered
local SCAR = 12             -- s the place where it got stuck is remembered
local GOLDEN = 0.6180339887
local GEAR = 3.2            -- s, an automatic needs about 1.5 s to change between forward and reverse and get moving
local function gearTime(e) return e.quick and 1.8 or GEAR end -- told by hand it needs half a second
local SWAP = 0.6            -- m/s: slower than this the wheels go over to the other side while it still rolls out

function M.new()
  return {phase = 0, time = 0, points = {}, first = 1, last = 0, scars = {}, crumbs = {}, choice = 0, shift = 0, lane = 0, part = 0, stuck = 0, fails = {}, sinceStuck = 99, escape = nil, turn = nil, flick = nil, doing = 'driving',
    map = {}, feel = 0, from = 0, wheel = 0, rolled = 0, turned = 0, held = 0}
end

-- The way ahead as a line: from the nose through the points it was given. Returns the number of points in wx, wy, wd (metres from the nose).
local wx, wy, wd = {}, {}, {}
local function layWay(e, cmd, need)
  local n, path = 1, cmd.path
  wx[1], wy[1], wd[1] = e.x, e.y, 0
  for i = 1, path and #path - 1 or 0, 2 do
    local x, y = path[i], path[i + 1]
    local dx, dy = x - wx[n], y - wy[n]
    local d = sqrt(dx * dx + dy * dy)
    if d > 1.5 and (n > 1 or dx * e.dx + dy * e.dy > d * 0.7) then
      n = n + 1
      wx[n], wy[n], wd[n] = x, y, wd[n - 1] + d
      if wd[n] > need + 3 then break end
    end
  end
  return n
end

local function remember(st, x, y)
  st.last = st.last + 1
  st.points[st.last] = {x, y, st.time + MEMORY}
end

-- ray(side, angle, distance, backwards): metres to the next solid upright thing, or distance if clear
-- piece(ax, ay, bx, by): metres to something solid on the way from a to b, or nil. n: points of the way ahead
local function scan(st, e, ray, angleTo, piece, n, need)
  local v = abs(e.speed)
  local sweep = clamp(1.05 - v * 0.022, 0.4, 1.05)
  local range = clamp(v * 1.8 + 8, 12, 50)
  for _ = 1, RAYS do
    st.phase = (st.phase + GOLDEN) % 1
    local angle = sweep * (2 * st.phase - 1)
    local d = ray(0, angle, range)
    if d < range - 0.01 then
      local f, r = d * cos(angle), d * sin(angle)
      remember(st, e.x + e.dx * f + e.dy * r, e.y + e.dy * f - e.dx * r)
    end
  end
  local half = e.width * 0.5 + 0.25
  local a = clamp(angleTo, -sweep, sweep)
  local ca, sa = cos(a), sin(a)
  for _ = 1, LANES do
    st.lane = (st.lane + GOLDEN) % 1
    local side = half * (2 * st.lane - 1)
    if piece and n > 1 then -- piece by piece along the way it will really drive, bends included
      st.part = st.part % (n - 1) + 1
      local i = st.part
      if wd[i] > need then i, st.part = 1, 1 end
      local ex, ey, len = wx[i + 1] - wx[i], wy[i + 1] - wy[i], wd[i + 1] - wd[i]
      ex, ey = ex / len, ey / len
      side = side + (i > 1 and st.shift or 0)
      local ax, ay = wx[i] + ey * side, wy[i] - ex * side
      local d = piece(ax, ay, ax + ex * len, ay + ey * len)
      if d then remember(st, ax + ex * d, ay + ey * d) end
    else
      local d = ray(side, a, range)
      if d < range - 0.01 then
        local f, r = d * ca, side + d * sa
        remember(st, e.x + e.dx * f + e.dy * r, e.y + e.dy * f - e.dx * r)
      end
    end
  end
  while st.first <= st.last and st.points[st.first][3] < st.time do
    st.points[st.first] = nil
    st.first = st.first + 1
  end
  return range
end

---------------------------------------------------------------------------------------------------
-- The body of the car and the solid things close around it: where can it go without touching with any corner?
---------------------------------------------------------------------------------------------------

local CAR = 6               -- numbers per car in the list of cars: x, y, dx, dy, speed, length
local REACH = 11            -- m around the car that are kept in mind while it manoeuvres
local OVERHANG, WHEELBASE = 0.2, 0.58 -- parts of the length: bumper to axle at the back, axle to axle

local function note(st, x, y)
  local map = st.map
  for i = 1, #map do
    local p = map[i]
    local dx, dy = p[1] - x, p[2] - y
    if dx * dx + dy * dy < 0.14 then p[3] = st.time + 8 return end
  end
  if #map < 160 then map[#map + 1] = {x, y, st.time + 8} end
end

-- Looks around with some rays, all the way round: from the middle of the car (so a wall it leans on is seen as well), from the nose and from the tail.
local function feel(st, e, ray, piece, count)
  local map = st.map
  for i = #map, 1, -1 do
    local p = map[i]
    if p[3] < st.time or abs(p[1] - e.x) + abs(p[2] - e.y) > 26 then map[i] = map[#map]; map[#map] = nil end
  end
  local rx, ry = e.dy, -e.dx
  for _ = 1, count do
    st.feel, st.from = (st.feel + GOLDEN) % 1, st.from % 3 + 1
    local a = (2 * st.feel - 1) * pi
    if st.from == 1 and piece then
      local x, y = e.x - e.dx * e.length * 0.5, e.y - e.dy * e.length * 0.5
      local fx, fy = e.dx * cos(a) + rx * sin(a), e.dy * cos(a) + ry * sin(a)
      local d = piece(x, y, x + fx * REACH, y + fy * REACH)
      if d then note(st, x + fx * d, y + fy * d) end
    else
      local back = st.from == 3
      a = a * 0.6
      local d = ray(0, a, REACH, back, 0.5) -- a drop counts as solid, a ditch of half a metre as well
      if d < REACH - 0.01 then
        local f, r = d * cos(a), d * sin(a)
        if back then f = -f - e.length end
        note(st, e.x + e.dx * f + rx * r, e.y + e.dy * f + ry * r)
      end
    end
  end
end

-- does the line a-b cross the box x1..x2, y1..y2?
local function crosses(ax, ay, bx, by, x1, x2, y1, y2)
  local t1, t2, dx, dy = 0, 1, bx - ax, by - ay
  for i = 1, 4 do
    local p, q
    if i == 1 then p, q = -dx, ax - x1 elseif i == 2 then p, q = dx, x2 - ax elseif i == 3 then p, q = -dy, ay - y1 else p, q = dy, y2 - ay end
    if p == 0 then if q < 0 then return false end
    elseif p < 0 then t1 = max(t1, q / p)
    else t2 = min(t2, q / p) end
  end
  return t1 <= t2
end

-- Is the car standing on this line already? Then there is nothing left to save, it just drives on.
local function onLine(e, ax, ay, bx, by)
  local px, py, qx, qy = ax - e.x, ay - e.y, bx - e.x, by - e.y
  local w = e.width * 0.5
  return crosses(px * e.dx + py * e.dy, px * e.dy - py * e.dx, qx * e.dx + qy * e.dy, qx * e.dy - qy * e.dx, -e.length * (1 - OVERHANG), -e.length * (1 - OVERHANG - WHEELBASE), -w, w)
end

-- metres along a ray until a line that must not be crossed, for something this wide
local function toLine(ox, oy, rx, ry, half, ax, ay, bx, by)
  local px, py, qx, qy = ax - ox, ay - oy, bx - ox, by - oy
  local a1, l1, a2, l2 = px * rx + py * ry, px * ry - py * rx, qx * rx + qy * ry, qx * ry - qy * rx
  if l1 > l2 then a1, l1, a2, l2 = a2, l2, a1, l1 end
  if l1 > half or l2 < -half then return math.huge end
  local slope = (a2 - a1) / max(1e-6, l2 - l1)
  local d = min(a1 + slope * (max(l1, -half) - l1), a1 + slope * (min(l2, half) - l1))
  return d > -0.5 and max(0, d) or math.huge
end

-- the solid things near the car as points, with the distance to keep from each
local px, py, pm, pc, pn = {}, {}, {}, {}, 0
local function gather(st, e, cmd, tight)
  pn = 0
  local function add(x, y, keep)
    if abs(x - e.x) + abs(y - e.y) < 24 then pn = pn + 1; px[pn], py[pn], pm[pn] = x, y, keep end
  end
  local keep = tight and 0.08 or 0.25
  for i = 1, #st.map do add(st.map[i][1], st.map[i][2], keep) end
  local cars, walls = cmd.cars, cmd.walls
  for i = 1, cars and #cars or 0, CAR do
    local x, y, dx, dy, long = cars[i], cars[i + 1], cars[i + 2], cars[i + 3], cars[i + 5]
    if abs(x - e.x) + abs(y - e.y) < 22 then
      for k = -0.5, 0.5, 0.25 do for w = -0.9, 0.9, 0.9 do add(x + dx * long * k + dy * w, y + dy * long * k - dx * w, keep) end end
    end
  end
  for i = 1, walls and #walls or 0, 4 do
    local ax, ay, bx, by = walls[i], walls[i + 1], walls[i + 2], walls[i + 3]
    if not onLine(e, ax, ay, bx, by) then
      local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
      local n = max(1, floor(len / 0.6))
      for k = 0, n do add(ax + (bx - ax) * k / n, ay + (by - ay) * k / n, 0.2) end
    end
  end
end

-- Rolls the outline of the car along a curve, in steps. x, y = middle of the rear axle. drive: 1 or -1. steer: where the wheels go,
-- wheel: where they are now. road = {x, y, dx, dy, left, right, keep} or nil. gx, gy, gc: stop when the nose points that way (gc = cosine).
-- Returns metres it can go, the pose there, and whether the nose got round.
local STEP = 0.3
local function roll(st, e, x, y, dx, dy, drive, steer, wheel, reach, road, gx, gy, gc)
  local ahead, behind, w = e.length * (1 - OVERHANG), -e.length * OVERHANG, e.width * 0.5
  local n = 0
  local keepLeft, keepRight = 0, 0
  if road then -- over the edge only as far as the ground there is known to be flat and empty
    keepLeft = road.keep < 0 and road[7] and max(road.keep, -road[7]) or road.keep
    keepRight = road.keep < 0 and road[8] and max(road.keep, -road[8]) or road.keep
  end
  for i = 1, pn do -- only what is within reach; things it already touches only count when it would get closer
    local ex, ey = px[i] - x, py[i] - y
    if ex * ex + ey * ey < (reach + ahead + 1.5) ^ 2 then
      n = n + 1
      px[i], px[n], py[i], py[n], pm[i], pm[n] = px[n], px[i], py[n], py[i], pm[n], pm[i]
      local a, b = ex * dx + ey * dy, abs(ex * dy - ey * dx)
      pc[n] = min(pm[n], max(a - ahead, behind - a, b - w) - 0.04)
    end
  end
  local function outside(x, y, dx, dy) -- metres over the edge of the road
    local rx, ry = x - road[1], y - road[2]
    local l, la, lb = rx * road[4] - ry * road[3], dx * road[4] - dy * road[3], abs(dy * road[4] + dx * road[3]) * w
    local f, r = l + la * ahead, l + la * behind
    return max(max(f, r) + lb - road[6] + keepRight, -min(f, r) + lb - road[5] + keepLeft)
  end
  local over = road and max(0, outside(x, y, dx, dy)) + 0.03
  local done, step = 0, STEP
  while done < reach do
    local rate = 3.5 * step / max(1.2, abs(e.speed))
    local now = wheel + clamp(steer - wheel, -rate, rate)
    local t = step * drive / st.radius * now
    local c, s = cos(t * 0.5), sin(t * 0.5)
    local mx, my = dx * c + dy * s, dy * c - dx * s
    local nx, ny = x + mx * step * drive, y + my * step * drive
    local ndx, ndy = mx * c + my * s, my * c - mx * s
    local free, o = true, road and outside(nx, ny, ndx, ndy) or 0
    if road and o > over then free = false end
    for i = 1, free and n or 0 do
      local ex, ey = px[i] - nx, py[i] - ny
      local a, b = ex * ndx + ey * ndy, abs(ex * ndy - ey * ndx)
      if max(a - ahead, behind - a, b - w) < pc[i] then free = false break end
    end
    if free then
      done, x, y, dx, dy, wheel = done + step, nx, ny, ndx, ndy, now
      if road then over = min(over, max(0, o) + 0.03) end
      if gx and dx * gx + dy * gy > gc then return done, x, y, dx, dy, true end
    elseif step > 0.06 then step = step * 0.25 -- the last bit in small steps, every centimetre counts here
    else return done, x, y, dx, dy, false end
  end
  return reach, x, y, dx, dy, false
end

local function rearAxle(e)
  local back = e.length * (1 - OVERHANG)
  return e.x - e.dx * back, e.y - e.dy * back
end

-- Metres free on this curve from where the car is now. Call gather first.
local function curveRoom(st, e, drive, steer, reach, road)
  local x, y = rearAxle(e)
  return (roll(st, e, x, y, e.dx, e.dy, drive, steer, st.wheel, reach, road))
end

-- How tight does this car really turn? Learned from every slow metre with the wheels on full lock.
local function learnRadius(st, e, dt)
  st.radius = st.radius or 0.95 * e.length
  if abs(st.wheel) > 0.97 and abs(e.speed) > 0.8 and e.speed * e.speed < 3 * (e.grip or 0.8) * e.length and st.lastDx then -- faster than that it is the grip that decides
    st.rolled = st.rolled + abs(e.speed) * dt
    st.turned = st.turned + abs(st.lastDx * e.dy - st.lastDy * e.dx)
    if st.rolled > 1 then
      if st.turned > 0.05 then st.radius = clamp(st.radius + (st.rolled / st.turned - st.radius) * 0.3, 0.7 * e.length, 1.35 * e.length) end
      st.rolled, st.turned = 0, 0
    end
  end
  st.lastDx, st.lastDy = e.dx, e.dy
end

-- free distance in one direction, looking at solid things, holes in the ground and other cars
local function look(e, cmd, ray, angle, distance, back)
  local d = ray(0, angle, distance, back, true)
  local ox, oy, dx, dy = e.x, e.y, e.dx, e.dy
  if back then
    ox, oy = ox - dx * e.length, oy - dy * e.length
    dx, dy = -dx, -dy
  end
  local c, s = cos(angle), sin(angle)
  if back then s = -s end
  local rx, ry = dx * c + dy * s, dy * c - dx * s
  local cars = cmd.cars
  for i = 1, cars and #cars or 0, CAR do
    local third = cars[i + 5] / 3
    for k = -1, 1 do
      local px, py = cars[i] + cars[i + 2] * third * k - ox, cars[i + 1] + cars[i + 3] * third * k - oy
      local along, aside = px * rx + py * ry, abs(px * ry - py * rx)
      if along > 0 and aside < 1.9 then d = min(d, max(0, along - 1.2)) end
    end
  end
  local walls = cmd.walls
  for i = 1, walls and #walls or 0, 4 do
    local ax, ay, bx, by = walls[i], walls[i + 1], walls[i + 2], walls[i + 3]
    if not onLine(e, ax, ay, bx, by) then d = min(d, toLine(ox, oy, rx, ry, e.width * 0.5 + 0.2, ax, ay, bx, by)) end
  end
  return d
end

-- Where the remembered things are, seen along the way: metres on it (la) and beside it (lb, right = positive)
local lx, ly, la, lb, sure, kind = {}, {}, {}, {}, {}, {} -- sure: one sighting is enough. kind: 1 a standing car, 2 a line it must not cross, else nil
-- A thing belongs to a piece of the way when it is beside that piece, or outside a corner: past the end of one piece and before the start of
-- the next. Everything else is behind the car or beyond the end. (Before, whatever the car had just passed was put on the first corner
-- ahead, and in every bend with a guard rail it saw a wall across the whole road.)
local function alongWay(n, count)
  for i = 1, count do
    local best, x, y = 1e9, lx[i], ly[i]
    la[i], lb[i] = -1, 0
    local past = false -- past the end of the piece before this one
    for k = 1, n - 1 do
      local len = wd[k + 1] - wd[k]
      local ex, ey = (wx[k + 1] - wx[k]) / len, (wy[k + 1] - wy[k]) / len
      local px, py = x - wx[k], y - wy[k]
      local t = px * ex + py * ey
      if t >= 0 and t <= len then
        local side = px * ey - py * ex
        if side * side < best then best, la[i], lb[i] = side * side, wd[k] + t, side end
      elseif t < 0 and past then
        local d = px * px + py * py
        if d < best then best, la[i], lb[i] = d, wd[k], sqrt(d) * sign(px * ey - py * ex) end
      end
      past = t > len
    end
  end
end

-- how far the car could drive in a straight line at this angle
local lf, lr = {}, {}
local function freeDistance(n, angle, half, range, only)
  local c, s, best = cos(angle), sin(angle), range
  for i = 1, n do
    local along = lf[i] * c + lr[i] * s
    if along < best and along > -0.5 and abs(lr[i] * c - lf[i] * s) < half and (not only or (kind[i] or 0) >= only) then best = along end
  end
  return max(0, best)
end

-- how far the way is free when it is driven this far to one side; it takes some metres to get over there
local function freeWay(count, shift, over, half, need, only) -- only: 1 = just standing cars and lines, 2 = just the lines
  local first, second, certain = need, need, need
  for i = 1, count do
    local a = la[i]
    if a >= 0 and a < need and abs(lb[i] - shift * min(1, a / over)) < half and (not only or (kind[i] or 0) >= only) then
      if sure[i] or a < 5 then certain = min(certain, a)
      elseif a < first then first, second = a, first
      elseif a < second then second = a end
    end
  end
  return min(certain, second) -- one sighting far off proves nothing, two do
end

-- The way is free, but the car is not on it yet: it comes back to it in one long curve to the place it steers for (tx, ty). What stands in
-- that curve? Metres to it, or nil. Then it has to get over there sooner.
local function onTheWayBack(count, e, tx, ty, half, need)
  local rx, ry = tx - e.x, ty - e.y
  local A, L = rx * e.dx + ry * e.dy, rx * e.dy - ry * e.dx
  if A < 4 then return end
  local first, second, certain = need, need, need
  for i = 1, count do
    local x, y = lx[i] - e.x, ly[i] - e.y
    local a = x * e.dx + y * e.dy
    if a > 0 and a < need and a < A and abs(x * e.dy - y * e.dx - L * (a / A) ^ 2) < half then
      if sure[i] or a < 5 then certain = min(certain, a)
      elseif a < first then first, second = a, first
      elseif a < second then second = a end
    end
  end
  local a = min(certain, second)
  return a < need and a or nil
end

-- metres a car needs to stop from this speed, braking firmly but not to the limit
local function stopping(v, grip) return v * 0.13 + v * v / (14.5 * grip) end
-- and the fastest it may go with this much room
local function fastest(room, grip) local a = 7.5 * grip; return a * (sqrt(0.0225 + 2 * max(0, room) / a) - 0.15) end

-- The road under the car. While it turns the record is kept, a side road may be closer for a moment.
local function roadUnder(st, e, cmd)
  local new, road = cmd.road, st.turn and st.turn.road
  if not new or not new[6] then return road end
  local lat = (e.x - new[1]) * new[4] - (e.y - new[2]) * new[3]
  if lat > new[6] + 2.5 or lat < -new[5] - 2.5 then return road end -- it is not on that road
  if road and abs(road[3] * new[3] + road[4] * new[4]) < 0.93 then return road end
  road = road or st.road or {}
  st.road = road
  for i = 1, 8 do road[i] = new[i] end
  road.keep = road.keep or 0.4
  return road
end

---------------------------------------------------------------------------------------------------
-- Getting unstuck: five different ways out. It takes the roomiest one, and one that failed goes down the list.
---------------------------------------------------------------------------------------------------

local WAYS = { -- drive: 1 forward, -1 back. steer: relative to the way it wants to go. bonus: which one to try first
  {drive = -1, steer = -1, bonus = 1.5},
  {drive = -1, steer = 1,  bonus = 0.8},
  {drive = -1, steer = 0,  bonus = 0.6},
  {drive = 1,  steer = 1,  bonus = 0.4},
  {drive = 1,  steer = -1, bonus = 0.2},
}

-- Breadcrumbs: where this car has been, without the circles. The way it came in is a way out.
local function dropCrumb(st, e)
  local list = st.crumbs
  local last = list[#list]
  if last and (last[1] - e.x) ^ 2 + (last[2] - e.y) ^ 2 < 9 then return end
  for i = #list - 2, 1, -1 do
    if (list[i][1] - e.x) ^ 2 + (list[i][2] - e.y) ^ 2 < 9 then
      for k = #list, i + 1, -1 do list[k] = nil end
      return
    end
  end
  list[#list + 1] = {e.x, e.y, abs(e.speed)}
  if #list > 60 then table.remove(list, 1) end
end

-- the next point on the way back out, or nil when it is out
local function retrace(st, e, dt)
  local back, list = st.retrace, st.crumbs
  back.left = back.left - dt
  while back.at >= 1 and list[back.at] and (list[back.at][1] - e.x) ^ 2 + (list[back.at][2] - e.y) ^ 2 < 20 do
    if list[back.at][3] > 9 and back.steps >= 3 then back.at = 0 break end -- it was driving properly here
    back.at, back.steps = back.at - 1, back.steps + 1
  end
  if back.at < 1 or back.left <= 0 or not list[back.at] then
    st.retrace, st.crumbs, st.episodes = nil, {}, 0
    return
  end
  return list[back.at]
end

local function startEscape(st, e, cmd, ray, piece, angle)
  local side, best, bestScore, total = sign(angle), nil, -math.huge, 0
  -- Feel all round first. Leaning on a barrier, this finds the way back along it and not the one that swings a corner into it.
  feel(st, e, ray, piece, 60)
  gather(st, e, cmd)
  local road = roadUnder(st, e, cmd)
  if road then road.keep = 0 end
  for i, way in ipairs(WAYS) do
    local free = curveRoom(st, e, way.drive, way.steer * side, 7)
    local fails = st.fails[i] or 0
    total = total + fails
    local score = free * 0.8 + way.bonus - fails * 4
    if road and free > 0 then score = score - 0.3 * (free - min(free, curveRoom(st, e, way.drive, way.steer * side, 7, road))) end -- rather not off the road
    if score > bestScore then best, bestScore = i, score end
  end
  local way = WAYS[best]
  st.jam = 0
  st.escape = {way = best, drive = way.drive, steer = way.steer * side, x = e.x, y = e.y, still = 0, time = 0, want = 4 + 1.5 * min(total, 3)}
  st.scars[#st.scars + 1] = {e.x + e.dx * 0.8, e.y + e.dy * 0.8, st.time + SCAR}
  if #st.scars > 6 then table.remove(st.scars, 1) end
  st.stuck = 0
end

local function escape(st, e, cmd, ray, piece, angle, dt)
  local esc = st.escape
  local moved = sqrt((e.x - esc.x) ^ 2 + (e.y - esc.y) ^ 2)
  esc.time = esc.time + dt
  esc.still = abs(e.speed) < 0.4 and esc.still + dt or 0
  feel(st, e, ray, piece, 4)
  gather(st, e, cmd)
  st.wheel = st.wheel + clamp(esc.steer - st.wheel, -3.5 * dt, 3.5 * dt)
  local grip, v = e.grip or 0.8, abs(e.speed)
  local room = curveRoom(st, e, esc.drive, esc.steer, 3 + stopping(v, grip))
  local blocked = moved > 0.8 and room < stopping(v, grip) + 0.15
  if moved > esc.want or esc.still > (moved > 0.8 and 0.6 or gearTime(e)) or esc.time > 7 or blocked then
    if moved < 1.2 then st.fails[esc.way] = (st.fails[esc.way] or 0) + 1
    else st.episodes = (st.episodes or 0) + 1 end
    if (st.episodes or 0) >= 3 and #st.crumbs > 5 and not st.retrace then -- go back the way it came
      st.retrace = {at = #st.crumbs, left = 25, steps = 0}
    elseif (st.episodes or 0) == 2 then -- it got free before and came straight back: go round whatever is there
      local best, bestScore
      for i = -7, 8 do
        local a = i * 0.3927
        local free = look(e, cmd, ray, a, 26)
        local score = free + 7 * cos(a - angle) + 3 * cos(a)
        if not best or score > bestScore then best, bestScore = {a, free}, score end
      end
      local d, c, s = max(4, best[2] - 3), cos(best[1]), sin(best[1])
      st.detour = {x = e.x + (e.dx * c + e.dy * s) * d, y = e.y + (e.dy * c - e.dx * s) * d, left = 3 + st.episodes}
    end
    st.escape, st.stuck = nil, 0
    return
  end
  st.doing = 'getting unstuck'
  local push = clamp((min(5, moved < 0.8 and 2.5 or fastest(room, grip) + 0.3) - esc.drive * e.speed) * 0.8, -0.6, esc.still > 2.2 and 1 or 0.85)
  return 'pedals', esc.steer, esc.drive * push, 0
end

---------------------------------------------------------------------------------------------------
-- Turning round: slow down on the outer side, then full lock as far as all four corners stay on the road, back, and again.
---------------------------------------------------------------------------------------------------

local LEG = 17              -- m, longest piece in one direction: half a circle and a bit
local CHANGE, QUICK = 2.6, 1.5 -- s a change of direction costs: stopping, the gear, and getting going again

-- Tries the whole turn in its head. Returns seconds and pieces it takes, or nil when it does not get round.
local function rehearse(st, e, road, side, drive, gx, gy, most)
  local x, y = rearAxle(e)
  local dx, dy, wheel, time, stalls, d, done = e.dx, e.dy, st.wheel, 0, 0
  for leg = 1, most do
    if drive > 0 then
      d, x, y, dx, dy, done = roll(st, e, x, y, dx, dy, 1, side, wheel, LEG, road, gx, gy, 0.86)
      if done then return time + d / 3, leg end
    else
      d = 0
      while d < 7 do -- back only as far as it takes to get round with the next piece
        local s
        s, x, y, dx, dy = roll(st, e, x, y, dx, dy, -1, -side, wheel, 2 * STEP, road)
        d, wheel = d + s, -side
        if s < 2 * STEP - 0.01 then break end
        local _, _, _, _, _, round = roll(st, e, x, y, dx, dy, 1, side, side, LEG, road, gx, gy, 0.86)
        if round then break end
      end
    end
    time = time + d / 2.2 + (d > 0.1 and (e.quick and QUICK or CHANGE) or 0)
    stalls = d < 0.2 and stalls + 1 or 0
    if stalls >= 2 then return end
    drive = -drive
    wheel = drive * side
  end
end

-- Which way round, forward or back first, and how close to the edge? Returns side, drive, distance to keep, small gaps allowed.
-- Two wheels on a flat empty shoulder are better than seven little moves; further out is only for roads too narrow for anything else.
local WIDE = -8              -- m over the edge, in one swing. Only where the ground is known to be flat and empty (road[7] and road[8])
local TRIES = {{keep = 0.4, extra = 0}, {keep = 0.25, extra = 0.8}, {keep = -1.5, extra = 2.5}, {keep = -2.4, extra = 5}, {keep = WIDE, extra = 7}, {keep = 0.12, tight = true, extra = 5}}
local function choose(st, e, cmd, road, side, gx, gy, most)
  local best, bestDrive, bestTry, bestTime
  for i, try in ipairs(TRIES) do
    if (road or i == 1 or try.tight) and (try.keep > WIDE or not best and max(road[7] or 0, road[8] or 0) > 2.6) then -- the wide swing over the grass only when nothing else works
      gather(st, e, cmd, try.tight)
      if road then road.keep = try.keep end
      for s = -1, 1, 2 do for drive = e.speed > 0.8 and 1 or -1, e.speed < -0.8 and -1 or 1, 2 do
        local time, legs = rehearse(st, e, road, s, drive, gx, gy, most)
        if time then
          time = time + try.extra + (s == side and 0 or 0.7) + (drive < 0 and 0.4 or 0)
          if not bestTime or time < bestTime then best, bestDrive, bestTry, bestTime, st.legs = s, drive, try, time, legs end
        end
      end end
    end
    if bestTime and (bestTime < 5 and i < #TRIES - 1 or i == #TRIES - 1 and bestTime < 14) then break end -- in one go: no need to look further
  end
  return best, bestDrive, bestTry, bestTime
end

-- the side to turn to: the short way, unless the other one has clearly more room
local function turnSide(e, cmd, ray, angle)
  local side = sign(angle)
  if abs(angle) > 2.3 then
    local here, there = look(e, cmd, ray, side * 0.8, 14), look(e, cmd, ray, -side * 0.8, 14)
    if there > here + 3 then side = -side end
  end
  return side
end

-- Is there room for the whole car to slide round? It needs its length on both sides and some way to slide.
local function roomToSlide(st, e, cmd, ray, side, road)
  local room = e.speed * 0.8 + 3
  if look(e, cmd, ray, 0, room) < room or look(e, cmd, ray, side * 0.7, room) < room then return false end
  local wide, long = e.length * 0.5 + 1.8, e.speed * 1.1 + 3
  if road then
    local lat = (e.x - road[1]) * road[4] - (e.y - road[2]) * road[3]
    if road[6] - lat < wide or road[5] + lat < wide then return false end
  end
  gather(st, e, cmd)
  for i = 1, pn do
    local rx, ry = px[i] - e.x, py[i] - e.y
    local a = rx * e.dx + ry * e.dy
    if a > -e.length - 1 and a < long and abs(rx * e.dy - ry * e.dx) < wide then return false end
  end
  return true
end

-- Open country: flat empty ground on both sides, or no road at all. No need to plan anything there, full lock and round it goes.
-- The careful way below costs twice the time and is for barriers, slopes, ditches and strips.
local OPEN = 11.5            -- m of road and flat ground together
local VERGE = 0.3            -- m of that ground it counts on at each side: the road is where it turns, the grass is for a mistake
-- somebody else's car within so many metres of the middle of this one. A wreck does not move out of the way: there it has to think first
local function company(e, cmd, reach)
  local cars = cmd.cars
  local x, y = e.x - e.dx * e.length * 0.5, e.y - e.dy * e.length * 0.5
  for i = 1, cars and #cars or 0, CAR do
    if abs(cars[i + 4]) < 4 and (cars[i] - x) ^ 2 + (cars[i + 1] - y) ^ 2 < reach * reach then return true end
  end
  return false
end
local function isOpen(road, cmd, e)
  if cmd.walls and cmd.walls[1] or company(e, cmd, 14) then return false end
  if not cmd.road and not road then return true end
  return road and road[7] and road[8] and road[5] + road[6] + min(VERGE, road[7]) + min(VERGE, road[8]) >= OPEN or false
end

-- metres straight on until the flat ground ends
local function toEdge(e, road, back)
  if not road then return 99 end
  local f = back and -1 or 1
  local x, y = e.x, e.y
  if back then x, y = x - e.dx * e.length, y - e.dy * e.length end
  local lat, go = (x - road[1]) * road[4] - (y - road[2]) * road[3], (e.dx * road[4] - e.dy * road[3]) * f
  if go > 0.1 then return (road[6] + min(VERGE, road[8] or 0) - lat) / go elseif go < -0.1 then return (road[5] + min(VERGE, road[7] or 0) + lat) / -go end
  return 99
end

local function quickTurn(st, e, cmd, ray, piece, angle, dt, road)
  local flick, turn = st.flick, st.turn
  local grip = e.grip or 0.8
  if not flick and not turn then
    if abs(angle) <= 1.75 or e.speed >= 12.5 then return end
    local side = turnSide(e, cmd, ray, angle)
    local room = e.speed * 0.8 + 3
    if abs(angle) > 2.1 and e.speed > 6.5 and look(e, cmd, ray, 0, room) >= room and look(e, cmd, ray, side * 0.7, room) >= room and toEdge(e, road) > room and (not road or grip >= 0.5 and roomToSlide(st, e, cmd, ray, side, road)) then -- where it is slippery a slide ends on the grass
      flick = {side = side, time = 0}
      st.flick = flick
    else
      turn = {quick = true, side = side, drive = 1, still = 0, time = 0, moves = 0, stalls = 0, x = e.x, y = e.y, road = road}
      st.turn = turn
    end
  end
  if flick then
    flick.time = flick.time + dt
    if abs(angle) < 1 or flick.time > 2 or e.speed < 2 and flick.time > 0.5 then st.flick = nil return end
    st.doing = 'handbrake turn'
    return 'pedals', flick.side, 0, flick.time > 0.2 and 1 or 0
  end
  if abs(angle) < 0.9 then st.turn = nil return end
  st.doing = 'turning around'
  turn.time = turn.time + dt
  turn.still = abs(e.speed) < 0.4 and turn.still + dt or 0
  local moved = sqrt((e.x - turn.x) ^ 2 + (e.y - turn.y) ^ 2)
  local rolling = abs(e.speed) > 0.3
  local forwards = rolling and e.speed > 0 or not rolling and turn.drive > 0
  local settled = moved > 0.8 and e.speed * turn.drive > 0.3 -- once it has decided, it sees it through
  local room = min(look(e, cmd, ray, 0, 9, not forwards), look(e, cmd, ray, forwards and turn.side * 0.45 or -turn.side * 0.3, 9, not forwards), max(0, toEdge(e, road, not forwards)))
  if settled and room < 0.6 + e.speed ^ 2 / (12 * grip) or turn.still > (moved > 0.8 and 0.6 or gearTime(e)) or turn.time > 7 or turn.drive < 0 and moved > 7 then
    if moved < 0.8 then turn.stalls = turn.stalls + 1 end
    turn.drive, turn.still, turn.time, turn.x, turn.y, turn.moves = -turn.drive, 0, 0, e.x, e.y, turn.moves + 1
    if turn.moves > 5 or turn.stalls >= 2 then -- this is not getting anywhere: think first
      st.turn, st.careful = nil, st.time + 15
      return
    end
  end
  -- the wheels swap sides only when the car has stopped, so that it keeps turning the same way while it brakes
  local steer = forwards and turn.side or -turn.side
  if (turn.drive > 0) ~= forwards and abs(e.speed) < SWAP then steer = -steer end
  st.wheel = st.wheel + clamp(steer - st.wheel, -3.5 * dt, 3.5 * dt)
  local fast = sqrt(7 * grip * max(0.3, room - 0.5)) + 0.5
  if turn.drive > 0 then return 'pedals', steer, clamp((min(sqrt(54 * grip), fast) - e.speed) * 0.6, -0.5, 1), 0 end
  return 'pedals', steer, -clamp((e.speed + min(5, fast)) * 0.6, 0, 1), 0
end

local function turnRound(st, e, cmd, ray, piece, angle, dist, dt)
  local flick, turn = st.flick, st.turn
  local grip = e.grip or 0.8
  if st.noRoom and (abs(angle) < 1.2 or cmd.push) then st.noRoom = nil end

  -- the direction the nose has to end up in: along the road, or straight at the target off the road
  local road = roadUnder(st, e, cmd)
  if turn and turn.quick and company(e, cmd, 9) then st.turn, turn, st.careful = nil, nil, st.time + 15 end
  if turn and turn.quick or not turn and (st.careful or 0) < st.time and isOpen(road, cmd, e) then return quickTurn(st, e, cmd, ray, piece, angle, dt, road) end
  local tx, ty = (cmd.x - e.x) / dist, (cmd.y - e.y) / dist
  local gx, gy = tx, ty
  if road then
    local along = tx * road[3] + ty * road[4]
    if abs(along) > 0.35 then gx, gy = road[3] * sign(along), road[4] * sign(along) end
  end

  if not flick and not turn then
    -- Pointing across the road with something close in front is no way to drive on either: that takes some moves as well.
    local boxed = false
    if abs(angle) > 0.8 and abs(e.speed) < 3 and not cmd.push then
      feel(st, e, ray, piece, 4)
      gather(st, e, cmd)
      if road then road.keep = road[7] and WIDE or 0 end -- flat ground next to the road is a way round as well
      local x, y = rearAxle(e)
      local d, _, _, _, _, round = roll(st, e, x, y, e.dx, e.dy, 1, sign(angle), st.wheel, 8, road, tx, ty, 0.86)
      st.boxed = not round and d < 5 and (st.boxed or 0) + dt or 0
      boxed = st.boxed > 0.4
    else st.boxed = 0 end
    if abs(angle) <= 1.75 and not boxed then return end
    st.boxed = 0
    -- Here again? Three goes at the same place and it still does not point the right way: this is no place for it. On to another one
    local at = st.turnAt
    if not at or (at[1] - e.x) ^ 2 + (at[2] - e.y) ^ 2 > 35 * 35 or st.time - at[4] > 25 then at = {e.x, e.y, 0, st.time} st.turnAt = at end
    if st.time - at[4] > 1.5 or at[3] == 0 then at[3] = at[3] + 1 end
    at[4] = st.time
    if at[3] > 3 then
      st.turnAt, st.noRoom, st.again = nil, st.noRoom or st.time, st.time + 5
      return
    end
    do
      local side = turnSide(e, cmd, ray, angle)
      if road and e.speed > 5 then -- away from the edge it is closer to
        local lat = (e.x - road[1]) * road[4] - (e.y - road[2]) * road[3]
        side = lat > (road[6] - road[5]) * 0.5 and -1 or 1
      end
      turn = {side = side, mode = 'slow', still = 0, time = 0, moves = 0, stalls = 0, x = e.x, y = e.y, road = road}
      st.turn, st.wheel = turn, 0
    end
  end

  if turn and turn.mode == 'slow' and not turn.tried and e.speed < 12.5 and e.speed > 6.5 and abs(angle) > 2.1 then
    turn.tried = true
    feel(st, e, ray, piece, 36)
    local side = turnSide(e, cmd, ray, angle)
    if not roomToSlide(st, e, cmd, ray, side, road) then side = -side end
    if roomToSlide(st, e, cmd, ray, side, road) then
      flick = {side = side, time = 0}
      st.flick, st.turn = flick, nil
    end
  end

  if flick then -- handbrake turn
    flick.time = flick.time + dt
    if abs(angle) < 1 or flick.time > 2 or e.speed < 2 and flick.time > 0.5 then
      st.flick = nil
      return
    end
    st.doing = 'handbrake turn'
    return 'pedals', flick.side, 0, flick.time > 0.2 and 1 or 0
  end

  st.doing = 'turning around'
  local toGoal, toTarget = e.dx * gx + e.dy * gy, cos(angle)
  feel(st, e, ray, piece, turn.mode == 'slow' and 6 or 4)

  if turn.mode == 'slow' then
    if e.speed > 4.5 then -- brake, and move over to the outer side: that is the room it turns into
      local far = max(9, e.speed * 1.1)
      if not road then return 'go', e.x + e.dx * far, e.y + e.dy * far, 0 end
      local s = sign(e.dx * road[3] + e.dy * road[4])
      local lat = (e.x - road[1]) * road[4] - (e.y - road[2]) * road[3]
      local out = e.width * 0.5 + 0.7
      local want = clamp(-turn.side * s * 99, min(0, out - road[5]), max(0, road[6] - out))
      if e.speed < 7 then want = lat end -- no time left for that, get straight
      return 'go', road[1] + road[3] * s * far + road[4] * want, road[2] + road[4] * s * far - road[3] * want, 0
    end
    if not turn.looked then turn.looked = true; feel(st, e, ray, piece, 60) end
    local long = st.noRoom and st.time - st.noRoom > 12 -- it has looked for a better place long enough
    local side, drive, try, time = choose(st, e, cmd, road, turn.side, gx, gy, long and 15 or 9)
    if not side or time > 17 and not long and road then
      if not road and not side then st.turn = nil return startEscape(st, e, cmd, ray, piece, angle) end
      if long then st.turn, st.noRoom = nil, nil return startEscape(st, e, cmd, ray, piece, angle) end
      st.noRoom, st.turn = st.noRoom or st.time, nil
      st.again = st.time + 1.5
      return
    end
    turn.side, turn.drive, turn.keep, turn.tight, turn.mode = side, drive, try.keep, try.tight, 'legs'
    turn.x, turn.y = e.x, e.y
    st.noRoom = nil
  end

  turn.time = turn.time + dt
  turn.still = abs(e.speed) < 0.3 and turn.still + dt or 0
  if road then road.keep = turn.keep end
  gather(st, e, cmd, turn.tight)
  if turn.fresh and e.speed * turn.drive > -0.15 then turn.fresh, turn.still, turn.x, turn.y = false, 0, e.x, e.y end -- it has stopped, this piece starts here
  local moved = turn.fresh and 0 or sqrt((e.x - turn.x) ^ 2 + (e.y - turn.y) ^ 2)
  local function change(drive)
    turn.fresh = true
    turn.stalls = moved < 0.25 and turn.stalls + 1 or 0
    turn.drive, turn.still, turn.x, turn.y, turn.moves = drive, 0, e.x, e.y, turn.moves + 1
  end
  local x, y = rearAxle(e)
  local v = abs(e.speed)
  local rolling = v > 0.3
  local way = rolling and sign(e.speed) or turn.drive -- the way it really moves now
  local stop = stopping(v, grip)

  if toTarget > 0.6 and e.speed > -0.3 then -- the way to the target is open: done, whatever the road does here
    local bend = clamp(angle * 1.5, -1, 1)
    if toTarget > 0.8 and toGoal > 0.8 or roll(st, e, x, y, e.dx, e.dy, 1, bend, st.wheel, 9 + stop, road, tx, ty, 0.97) > 8 + stop then st.turn = nil return end
  end
  if turn.moves > 14 or turn.time > 40 then
    st.turn = nil
    return startEscape(st, e, cmd, ray, piece, angle)
  end
  if turn.stalls >= 3 then
    if turn.tight then st.turn = nil return startEscape(st, e, cmd, ray, piece, angle) end
    turn.tight, turn.keep, turn.stalls = true, min(turn.keep, 0.12), 0
  end
  if turn.still > (moved > 0.5 and 0.8 or gearTime(e)) then -- something it can not see stops it: remember where
    local s = turn.drive > 0 and 0.3 or -e.length - 0.3
    for k = -1, 1 do note(st, e.x + e.dx * s + e.dy * k * 0.8, e.y + e.dy * s - e.dx * k * 0.8) end
    change(-turn.drive)
  end

  if turn.drive > 0 and way > 0 and toGoal > 0.76 then -- nearly round: straighten up and go
    if toGoal > 0.955 then st.turn = nil return end
    local bend = clamp((gx * e.dy - gy * e.dx) * 1.8, -1, 1)
    st.wheel = st.wheel + clamp(bend - st.wheel, -3.5 * dt, 3.5 * dt)
    local room = roll(st, e, x, y, e.dx, e.dy, 1, bend, st.wheel, stop + 5, road)
    if room > 0.3 or rolling then
      return 'pedals', bend, clamp((min(7, fastest(room - 0.1, grip)) - e.speed) * 0.7, -1, 1), 0
    end
    change(-1)
  end

  local steer = way * turn.side -- the wheels swap sides when the car has nearly stopped, so it keeps turning the same way while it brakes
  local swap = way ~= turn.drive and v < SWAP
  st.wheel = st.wheel + clamp(steer - st.wheel, -3.5 * dt, 3.5 * dt)
  if way ~= turn.drive then -- the other pedal: first a brake, just strong enough to use all the room, then the other direction
    if not rolling then return 'pedals', steer, turn.drive, 0 end
    local left = roll(st, e, x, y, e.dx, e.dy, way, steer, st.wheel, stop + 0.5, road)
    if swap then steer = -steer; st.wheel = st.wheel + 2 * clamp(steer - st.wheel, -3.5 * dt, 3.5 * dt) end
    return 'pedals', steer, turn.drive * clamp(v * v / (2 * max(0.05, left - 0.05 - v * 0.05)) / (8.5 * grip), 0.3, 1), 0
  end
  local room, _, _, _, _, round = roll(st, e, x, y, e.dx, e.dy, way, steer, st.wheel, stop + 3, road, gx, gy, way > 0 and 0.86 or 2)
  if not round and stop >= room - 0.04 and (moved > 0.25 or room < 0.2) and not turn.fresh then
    change(-turn.drive)
  elseif way < 0 and moved > 0.4 then -- back far enough to get round in one go?
    local _, sx, sy, sdx, sdy = roll(st, e, x, y, e.dx, e.dy, -1, steer, st.wheel, stop, road)
    local _, _, _, _, _, enough = roll(st, e, sx, sy, sdx, sdy, 1, turn.side, turn.side, LEG, road, gx, gy, 0.86)
    if enough or moved > 7 then change(1) end
  elseif way > 0 and moved > LEG then change(-1) end
  if way ~= turn.drive then return 'pedals', steer, turn.drive, 0 end
  local fast = min(way > 0 and 6.5 or 5.5, sqrt(7.5 * grip * st.radius), round and 9 or fastest(room - 0.1, grip))
  return 'pedals', steer, way * clamp((max(fast, 0.4) - v) * 1.6, -1, 1), 0
end

-- Not enough room to turn round here: on to a wider place, or backwards if the way ahead is closed.
local function searchRoom(st, e, cmd, ray, piece)
  local grip, road = e.grip or 0.8, roadUnder(st, e, cmd)
  st.doing, st.wheel = 'no room to turn', 0
  feel(st, e, ray, piece, 4)
  gather(st, e, cmd)
  local stop = stopping(abs(e.speed), grip)
  local ahead = min(curveRoom(st, e, 1, 0, 12 + stop), look(e, cmd, ray, 0, 12 + stop))
  if st.backing or ahead < 4 and e.speed < 2 then
    local room = curveRoom(st, e, -1, 0, stop + 4)
    st.backing = room > stop + 0.3
    if st.backing then return 'pedals', 0, clamp((-min(5, fastest(room, grip)) - e.speed) * 0.7, -1, 1), 0 end
  end
  local far, x, y = max(8, e.speed), e.dx, e.dy
  if road then local s = sign(x * road[3] + y * road[4]); x, y = road[3] * s, road[4] * s end
  return 'go', e.x + x * far, e.y + y * far, min(cmd.speed, 10, fastest(ahead - 1.5, grip))
end

---------------------------------------------------------------------------------------------------

-- metres the way is free of standing cars and lines beyond the last point it was given, straight on from there
local function beyond(n, count, half, far)
  local k = n - 1
  local len, best = wd[n] - wd[k], math.huge
  local ex, ey = (wx[n] - wx[k]) / len, (wy[n] - wy[k]) / len
  for i = 1, count do
    if kind[i] then
      local px, py = lx[i] - wx[n], ly[i] - wy[n]
      local t = px * ex + py * ey
      if t > 0 and wd[n] + t < min(best, far) and abs(px * ey - py * ex) < half then best = wd[n] + t end
    end
  end
  return best
end

-- The fastest speed at which it still gets round the bends in the way ahead, with this grip. The orders should know that, but the car
-- feels the real grip first.
local function bendSpeed(n, grip)
  local fast = math.huge
  grip = min(grip, 1.3)
  for k = 2, n - 1 do
    local l1, l2 = wd[k] - wd[k - 1], wd[k + 1] - wd[k]
    local ax, ay, bx, by = (wx[k] - wx[k - 1]) / l1, (wy[k] - wy[k - 1]) / l1, (wx[k + 1] - wx[k]) / l2, (wy[k + 1] - wy[k]) / l2
    local turn = abs(ax * by - ay * bx)
    if turn > 0.08 and l1 > 3 then
      local r = max(10, (l1 + l2) * 0.5) / turn
      fast = min(fast, sqrt(9.3 * grip * r + 11 * grip * max(0, wd[k] - l1 * 0.5)))
    end
  end
  return fast
end

-- How far the way it is given may be shifted before the car leaves the road. Returns the limits, left negative.
local function shiftRoom(e, road)
  if not road or not road[6] then return -99, 99 end
  local s = (wx[2] - wx[1]) * road[3] + (wy[2] - wy[1]) * road[4] < 0 and -1 or 1
  local lat = (wx[2] - road[1]) * road[4] - (wy[2] - road[2]) * road[3]
  if lat > road[6] or lat < -road[5] then return -99, 99 end -- the way itself is not on this road
  local w = e.width * 0.5 + 0.15
  local lo, hi = min(0, w - road[5] - lat), max(0, road[6] - w - lat)
  if s < 0 then lo, hi = -hi, -lo end
  return lo, hi
end

-- Fast, and already beside the road while the way goes on along it: slower at once, the more the further out. Grass holds half as much, and behind it comes a
-- fence or the river. Returns the speed that is still all right
local function offTheRoad(e, cmd, v)
  local road = cmd.road
  if not road or not road[6] then return 1e9 end
  local lat = (e.x - road[1]) * road[4] - (e.y - road[2]) * road[3]
  local to = (cmd.x - road[1]) * road[4] - (cmd.y - road[2]) * road[3]
  local along = abs((cmd.x - road[1]) * road[3] + (cmd.y - road[2]) * road[4])
  if along < 40 and (to > road[6] + 1 or to < -road[5] - 1) then return 1e9 end -- it shall go there
  local over = max(lat - road[6], -road[5] - lat) - e.width * 0.25
  if over <= 0 or over > 25 then return 1e9 end
  return max(12, v - 1.5 - 2 * min(over, 4))
end

-- e: x, y (middle of the front bumper), dx, dy (nose direction), speed (negative = rolling back), width, length, grip
-- cmd: x, y, speed (negative = back up towards the point), push (contact is wanted, so standing still is fine), cars,
--      path (optional: x, y, x, y ... points of the way it should take from here),
--      walls (optional: ax, ay, bx, by ... lines it must never drive over),
--      road (optional: x, y, dx, dy, left, right: middle line of the road here and metres of road on both sides of it)
-- returns 'go', x, y, speed  or  'pedals', steering, throttle (negative = reverse), handbrake
function M.step(st, e, cmd, ray, dt, piece)
  st.time = st.time + dt
  st.sinceStuck = st.sinceStuck + dt
  if st.sinceStuck > 8 then st.fails = {} end
  if st.sinceStuck > 15 then st.episodes = 0 end
  learnRadius(st, e, dt)
  local rx, ry = cmd.x - e.x, cmd.y - e.y
  local grip, v = e.grip or 0.8, abs(e.speed)
  -- a standing car or a strip has to be seen while there is still room to stop: a second to react and firm braking
  local far = clamp(v * v / (14.7 * grip) + v + 8, 12, 170)
  local need = clamp(max(v * 1.5 + 7, min(far, 75)), 9, 75)
  local way = (st.retrace or st.detour) and 1 or layWay(e, cmd, need) -- number of points
  local range = scan(st, e, ray, abs(cmd.speed) > 0.5 and atan2(rx * e.dy - ry * e.dx, rx * e.dx + ry * e.dy) or 0, piece, way, need)
  local detour = st.detour
  if not st.retrace then dropCrumb(st, e) end
  local crumb = st.retrace and retrace(st, e, dt)
  if crumb and cmd.speed > 1 then
    rx, ry = crumb[1] - e.x, crumb[2] - e.y
    cmd = {x = crumb[1], y = crumb[2], speed = min(cmd.speed, 8), push = false, cars = cmd.cars, walls = cmd.walls, road = cmd.road}
  elseif detour then
    detour.left = detour.left - dt
    local dx, dy = detour.x - e.x, detour.y - e.y
    if detour.left <= 0 or dx * dx + dy * dy < 16 or cmd.speed < 1 then st.detour = nil
    else
      rx, ry = dx, dy
      cmd = {x = detour.x, y = detour.y, speed = min(cmd.speed, 9), push = false, cars = cmd.cars, walls = cmd.walls, road = cmd.road}
    end
  end
  local forward, right = rx * e.dx + ry * e.dy, rx * e.dy - ry * e.dx
  local dist, angle = sqrt(rx * rx + ry * ry), atan2(right, forward)

  if st.escape then
    st.sinceStuck = 0
    local action, a, b, c = escape(st, e, cmd, ray, piece, angle, dt)
    if action then return action, a, b, c end
  end

  -- wants to move but does not
  -- Leaning on a car may be the plan. Leaning on a pole or a wall never is.
  local leaning = cmd.push and v < 0.5 and cmd.speed > 1.2
    and min(ray(0, 0, 1.5), ray(-e.width * 0.4, 0, 1.5), ray(e.width * 0.4, 0, 1.5)) > 0.8
  local still = v < 0.5 and not leaning and not (cmd.push and cmd.speed <= 1.2) and not st.turn and abs(cmd.speed) > 1.2 and st.held == 0
  st.stuck = still and st.stuck + dt or max(0, st.stuck - 2 * dt)
  -- Creeping against a bank is stuck as well: the wheels turn a little, but it does not get anywhere.
  local been = st.been
  if not been or (been[1] - e.x) ^ 2 + (been[2] - e.y) ^ 2 > 9 or v > 2.5 or cmd.speed < 4 or cmd.push or st.turn or st.flick or st.held > 0 or (st.jam or 0) > 0 or (cmd.start or 0) > 0 then
    been = been or {}
    been[1], been[2], been[3], st.been = e.x, e.y, 0, been
  else
    been[3] = been[3] + dt
    if been[3] > 3.5 then st.stuck, been[3] = 9, 0 end
  end
  if e.speed < -0.5 then st.rolledBack = st.time end
  local shifting = cmd.speed >= 0 and st.rolledBack and st.time - st.rolledBack < 4 -- it was going backwards: the gearbox needs its time first
  if st.stuck > ((cmd.speed < 0 or shifting) and gearTime(e) or (cmd.start or 0) > 0 and 3 or 1.6) then -- pulling away takes a moment
    startEscape(st, e, cmd, ray, piece, angle)
    st.turn, st.flick, st.detour, st.noRoom = nil, nil, nil, nil
    local action, a, b, c = escape(st, e, cmd, ray, piece, angle, dt)
    if action then return action, a, b, c end
  end

  if cmd.speed < 0 then
    st.turn, st.flick, st.noRoom, st.held, st.doing = nil, nil, nil, 0, 'backing up'
    feel(st, e, ray, piece, 3)
    gather(st, e, cmd)
    local tail = atan2(right, -forward) -- in reverse the back of the car goes where the wheels point
    local steer = forward < 0 and clamp(tail * 1.5, -1, 1) or 0
    st.wheel = st.wheel + clamp(steer - st.wheel, -3.5 * dt, 3.5 * dt)
    local room = min(look(e, cmd, ray, 0, 6, true), curveRoom(st, e, -1, steer, 6))
    if room < 0.5 then return 'go', cmd.x, cmd.y, 0 end
    local fast = min(-cmd.speed, fastest(room - 0.3, grip) + 0.3)
    return 'pedals', steer, e.speed > -fast and -clamp((e.speed + fast) * 0.5, 0, 0.7) or clamp((-fast - e.speed) * 0.5, 0, 1), 0
  end

  local want = cmd.speed
  if not cmd.push and v > 14 then want = min(want, offTheRoad(e, cmd, v)) end
  if want > 0.5 and dist > 3 then
    if not st.noRoom or st.time > st.again then
      local action, a, b, c = turnRound(st, e, cmd, ray, piece, angle, dist, dt)
      if action then st.held = 0 return action, a, b, c end
    end
    if st.noRoom then return searchRoom(st, e, cmd, ray, piece) end
    st.backing = nil
    if abs(angle) > 1.2 then want = min(want, 10) end -- too fast to turn, slow down first
  else
    st.turn, st.flick, st.noRoom = nil, nil, nil
  end

  -- steer around obstacles
  st.free = nil -- metres of clear road on the way it picked, nil when nothing is near
  local n = 0
  local function add(x, y, certain, what)
    local px, py = x - e.x, y - e.y
    n = n + 1
    lx[n], ly[n], sure[n], kind[n] = x, y, certain, what
    lf[n], lr[n] = px * e.dx + py * e.dy, px * e.dy - py * e.dx
  end
  for i = st.first, st.last do add(st.points[i][1], st.points[i][2], false) end
  for i = #st.scars, 1, -1 do
    local p = st.scars[i]
    if p[3] < st.time then table.remove(st.scars, i) else add(p[1], p[2], true) end
  end
  local cars, walls, lines = cmd.cars, cmd.walls, false
  for i = 1, cars and #cars or 0, CAR do
    local cx, cy, cdx, cdy, speed, long = cars[i], cars[i + 1], cars[i + 2], cars[i + 3], cars[i + 4], cars[i + 5]
    local away = sqrt((cx - e.x) ^ 2 + (cy - e.y) ^ 2)
    local closing = e.speed - speed * (cdx * e.dx + cdy * e.dy)
    if abs(speed) < 2 then -- it just stands there: its real outline, from as far away as it takes to stop
      if away < far + 8 then
        local step = long / max(2, floor(long / 1.7))
        for k = -long * 0.5, long * 0.5 + 0.01, step do
          for w = -0.95, 0.95, 0.95 do add(cx + cdx * k + cdy * w, cy + cdy * k - cdx * w, true, 1) end
        end
      end
    else
      local meet = min(1.5, away / max(6, abs(closing))) -- where it will be when they meet
      cx, cy = cx + cdx * speed * meet, cy + cdy * speed * meet
      for k = -1, away < 12 + max(0, closing) * 1.8 and 1 or -2 do -- one that is far off or as fast as this car is no obstacle yet
        for w = -1, 1 do add(cx + cdx * long / 3 * k + cdy * w, cy + cdy * long / 3 * k - cdx * w, true) end
      end
    end
  end
  for i = 1, walls and #walls or 0, 4 do
    local ax, ay, bx, by = walls[i], walls[i + 1], walls[i + 2], walls[i + 3]
    if min((ax - e.x) ^ 2 + (ay - e.y) ^ 2, (bx - e.x) ^ 2 + (by - e.y) ^ 2) < (far + 12) ^ 2 and not onLine(e, ax, ay, bx, by) then
      lines = true
      local parts = max(1, floor(sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) / 0.8))
      for k = 0, parts do add(ax + (bx - ax) * k / parts, ay + (by - ay) * k / parts, true, 2) end
    end
  end
  st.doing = 'driving'
  if way > 2 and not cmd.push then want = min(want, max(5, bendSpeed(way, grip))) end
  if n == 0 or dist < 1 and not lines then
    st.choice, st.shift, st.held = angle, st.shift * 0.9, 0
    return 'go', cmd.x, cmd.y, want
  end

  -- the speed at which it still stops in front of something this far away; hard = not even a touch
  local function slowFor(free, hard) return sqrt(12 * min(grip, 1.4) * max(0, free - (hard and 1.5 or 1.2))) + (hard and 0 or 0.8) end
  -- Standing in front of a strip. Is there a way round it that needs a bit more run-up? Then back up, otherwise wait here.
  local function hold(free, round)
    if free > 2.2 or v > 0.5 then st.held = 0 return end
    st.held = st.held + dt
    st.doing = 'waiting at the spikes'
    if round and st.held > 0.7 then
      st.escape = {way = 3, drive = -1, steer = 0, x = e.x, y = e.y, still = 0, time = 0, want = clamp(abs(round) * 3 + 2, 5, 12)}
      st.held, st.wheel = 0, 0
    end
  end

  -- Never steer into something the car is just passing: its tail is not past it yet.
  local left, right = false, false
  for i = 1, cmd.push and 0 or n do
    if lf[i] < 0.3 and lf[i] > -e.length and (kind[i] or not sure[i]) then
      local gap = abs(lr[i]) - e.width * 0.5
      if gap > -0.3 and gap < 0.45 then if lr[i] > 0 then right = true else left = true end end
    end
  end
  local function aside(x, y, speed)
    local dx, dy = x - e.x, y - e.y
    local side = dx * e.dy - dy * e.dx
    if (side > 0 and right or side < 0 and left) and dx * e.dx + dy * e.dy > 0 then return e.x + e.dx * 12, e.y + e.dy * 12, min(speed, max(6, v)) end
    return x, y, speed
  end
  -- a place on the way: d metres on, this far to the side
  local function spot(d, shift, ...)
    local k = 1
    while k < way - 1 and wd[k + 1] < d do k = k + 1 end
    local len = wd[k + 1] - wd[k]
    local ex, ey, t = (wx[k + 1] - wx[k]) / len, (wy[k + 1] - wy[k]) / len, d - wd[k]
    return wx[k] + ex * t + ey * shift, wy[k] + ey * t - ex * shift, ...
  end

  -- With a way to follow: is that way itself free? If not, the same way a bit further left or right.
  if way > 1 and abs(angle) < 0.8 then
    local near = min(need, wd[way])
    local wide = e.width * 0.5 + 0.2
    if not cmd.push or lines then want = min(want, slowFor(beyond(way, n, wide, far), true)) end
    alongWay(way, n)
    local free = freeWay(n, 0, 1, abs(st.shift) > 0.3 and wide + 0.3 or wide, near)
    local late = free >= near - 0.01 and onTheWayBack(n, e, cmd.x, cmd.y, e.width * 0.5 + 0.2, near)
    if late then free = late
    elseif free >= near - 0.01 then
      st.choice, st.shift, st.held = angle, abs(st.shift) < 0.1 and 0 or st.shift * (1 - min(1, 4 * dt)), 0
      return 'go', aside(cmd.x, cmd.y, want)
    end
    local over = clamp(free - 2, 4, 6 + v * 0.8)
    local lo, hi = shiftRoom(e, cmd.road)
    local best, bestScore, bestFree = 0, math.huge, free
    local gate = max(free, 5) -- m: by there it has to be over. Which side is that from where the car is now, not from where its way leads?
    local quick = 2 / (gate / max(v, 3)) ^ 2
    for i = 0, 32 do
      local shift = (i % 2 == 0 and 1 or -1) * floor((i + 1) / 2) * 0.3
      local f = freeWay(n, shift, over, wide + 0.05, near)
      local score = abs(shift) * 0.5 + abs(shift - st.shift) * 0.3 + (f < near - 0.01 and 3 + 8 * (1 - f / near) or 0)
      if f >= near - 0.01 and freeWay(n, shift, over, wide + 0.25, near) < near - 0.01 then score = score + 0.6 end -- it fits, but only just
      if shift < lo or shift > hi then score = score + 2 + max(lo - shift, shift - hi) end -- off the road only when there is no other way
      local px, py = spot(gate, shift)
      local across = abs((px - e.x) * e.dy - (py - e.y) * e.dx)
      score = score + across * 0.2 + min(4, max(0, across * quick - 2.5 * grip) * 0.7)
      if score < bestScore then best, bestScore, bestFree = shift, score, f end
    end
    -- Standing cars from one edge of the road to the other: no use wriggling about in front of them. Now and then it tries all the same.
    if bestFree < near - 0.01 and bestFree < 5 and v < 1 and lo > -50 and not cmd.push and freeWay(n, best, over, wide, near, 1) <= bestFree + 0.5
        and (not lines or freeWay(n, best, over, wide, near, 2) > bestFree + 0.5) then -- strips have their own rule further down
      st.jam = (st.jam or 0) + dt
      if st.jam < 8 then
        st.stuck, st.doing = 0, 'waiting, the road is blocked'
        return 'go', cmd.x, cmd.y, 0
      end
    elseif v > 3 then st.jam = 0 end
    if bestFree > min(near - 0.01, free + 6) or free > 12 or lines then
      st.shift, st.free = best, free
      local wall = lines and freeWay(n, best, over, wide, near, 2) or math.huge
      if wall < near - 0.01 then
        want = min(want, slowFor(wall, true))
        local round
        for i = 1, 32 do
          local shift = (i % 2 == 0 and 1 or -1) * floor((i + 1) / 2) * 0.3
          if not round and shift >= lo - 0.3 and shift <= hi + 0.3 and freeWay(n, shift, 0.01, wide + 0.05, near) >= near - 0.01 then round = shift end
        end
        hold(wall, round)
        if st.held > 0 then return 'go', cmd.x, cmd.y, 0 end
      else st.held = 0 end
      if bestFree < near - 0.01 and not cmd.push then want = min(want, slowFor(bestFree, freeWay(n, best, over, wide, near, 1) <= bestFree + 0.5)) end
      if abs(best) < 0.3 then return 'go', aside(cmd.x, cmd.y, want) end
      if abs(best) > 1 then st.doing = 'avoiding an obstacle' end -- less than that is just driving
      local x, y = spot(max(free, 5), best)
      if not cmd.push then -- slow enough to get over there in time
        local over = abs((x - e.x) * e.dy - (y - e.y) * e.dx) - 0.3
        if over > 0 then want = min(want, max(lines and 3 or 4, free * sqrt((lines and 1.2 or 2) * grip / over))) end
      end
      -- in front of a strip it has to be all the way over before the strip, not next to it
      local aim = lines and clamp(min(dist, max(free * 0.6, free - 7)), 3.5, min(wd[way], 9 + v)) or clamp(min(dist, max(free * 0.8, free - 5)), 6, min(wd[way], 9 + v))
      return 'go', aside(spot(aim, best, want))
    end
  end

  -- otherwise, or when there is no way past on either side: try directions near the wanted one and take the best clear one
  local ahead, half = min(range, dist + 4), e.width * 0.5 + (way > 1 and 0.2 or 0.35)
  local widest = clamp(1.05 - abs(e.speed) * 0.023, 0.3, 1.05)
  local bestAngle, bestScore, bestFree = angle, math.huge, ahead
  for i = 0, 24 do
    local off = (i % 2 == 0 and 1 or -1) * floor((i + 1) / 2) * 0.07
    local a = angle + off
    if i == 0 or abs(a) <= widest then
      local free = freeDistance(n, a, half, ahead)
      local score = abs(off) + abs(a - st.choice) * 0.3 + (free < ahead and 0.6 + 3 * (1 - free / ahead) or 0)
      if score < bestScore then bestAngle, bestScore, bestFree = a, score, free end
    end
  end
  st.choice = bestAngle
  if bestFree < ahead then st.free = bestFree end
  if not cmd.push then
    if bestFree < ahead then want = min(want, slowFor(bestFree, freeDistance(n, bestAngle, half, ahead, 1) <= bestFree + 0.5)) end
    want = min(want, slowFor(max(ahead, freeDistance(n, bestAngle, half, far, 1)), true)) -- further on
  end
  local wall = lines and freeDistance(n, bestAngle, half, far, 2) or far
  if wall < far then
    want = min(want, slowFor(wall, true))
    hold(wall, st.held > 2.5 and 2 or nil)
    if st.held > 0 then return 'go', cmd.x, cmd.y, 0 end
  else st.held = 0 end
  if abs(bestAngle - angle) < 0.03 then return 'go', aside(cmd.x, cmd.y, want) end
  st.doing = 'avoiding an obstacle'
  local d = max(6, min(dist, bestFree))
  local c, s = cos(bestAngle) * d, sin(bestAngle) * d
  return 'go', e.x + e.dx * c + e.dy * s, e.y + e.dy * c - e.dx * s, want
end

-- for suspectBreakout.lua: the body of the car and the solid things around it
M.body = {feel = feel, note = note, gather = gather, roll = roll, rearAxle = rearAxle, learnRadius = learnRadius}

-- the direction with the most room, seen from here; straight on counts a bit more
function M.openWay(e, cmd, ray)
  local best, bestScore = 0, -math.huge
  for i = -5, 5 do
    local a = i * 0.35
    local score = look(e, cmd, ray, a, 30) + 5 * cos(a)
    if score > bestScore then best, bestScore = a, score end
  end
  return best
end

-- start a way out right now, without waiting for the usual signs of being stuck
function M.breakOut(st, e, cmd, ray, angle, piece)
  learnRadius(st, e, 0)
  startEscape(st, e, cmd, ray, piece, angle)
  st.escape.want = st.escape.want + 2
end

return M
