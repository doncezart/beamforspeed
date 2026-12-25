-- A winding road with guard rails close to both edges, and one car on it with a good place to go to and nothing in the way. How often does
-- it brake for a wall that is not there? Env MOD = another version. Usage: rails.lua
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/vehicle/extensions/?.lua;' .. package.path
local Driver = require('policecommand/driverCore')
local sin, cos, sqrt, abs, min, max, floor, huge = math.sin, math.cos, math.sqrt, math.abs, math.min, math.max, math.floor, math.huge
local function clamp(v, a, b) return max(a, min(b, v)) end
local bad, worstAll = 0, 0
local function run(kmh, radius, gap, off)
  -- the road: 1 m steps, bends left and right with straights between them
  local X, Y, H, x, y, h = {}, {}, {}, 0, 0, 0
  for i = 0, 1400 do
    X[i], Y[i], H[i] = x, y, h
    local p = i % 280
    local k = p > 60 and p < 120 and 1 / radius or p > 200 and p < 260 and -1 / radius or 0
    h = h + k; x, y = x + sin(h), y + cos(h)
  end
  local function at(s, l) s = clamp(s, 0, 1399); local i = floor(s); local t = s - i; local a = H[i]
    return X[i] + (X[i + 1] - X[i]) * t + cos(a) * l, Y[i] + (Y[i + 1] - Y[i]) * t - sin(a) * l, a end
  local rails = {}
  for i = 0, 1390, 2 do for _, l in ipairs({-gap, gap}) do local ax, ay = at(i, l); local bx, by = at(i + 2, l); rails[#rails + 1] = {ax, ay, bx, by, i} end end
  local here = 0
  local function cast(ox, oy, dx, dy, d)
    local best = d
    for i = max(1, floor(here / 2) * 2 - 20), min(#rails, floor(here / 2) * 2 + 90) do
      local r = rails[i]; local ex, ey = r[3] - r[1], r[4] - r[2]; local den = dx * ey - dy * ex
      if abs(den) > 1e-9 then
        local qx, qy = r[1] - ox, r[2] - oy
        local t, u = (qx * ey - qy * ex) / den, (qx * dy - qy * dx) / den
        if t > 0 and t < best and u >= 0 and u <= 1 then best = t end
      end
    end
    return best
  end
  local st, v, s, e, dt = Driver.new(), kmh / 3.6, 5, {width = 1.95, length = 4.9, grip = 1.2, speed = kmh / 3.6}, 1 / 50
  local slow, count, frames = v, 0, 0
  local function ray(side, a, d, back)
    local ox, oy = e.x + e.dy * side, e.y - e.dx * side
    local dx, dy = e.dx, e.dy; if back then ox, oy, dx, dy = ox - dx * e.length, oy - dy * e.length, -dx, -dy end
    local c, n = cos(a), sin(a); if back then n = -n end
    return cast(ox, oy, dx * c + dy * n, dy * c - dx * n, d)
  end
  local function piece(ax, ay, bx, by) local ex, ey = bx - ax, by - ay; local d = sqrt(ex * ex + ey * ey); if d < 0.5 then return end
    local t = cast(ax, ay, ex / d, ey / d, d); if t < d then return t end end
  while s < 1250 do
    here = s
    local a; e.x, e.y, a = at(s, off); e.dx, e.dy = sin(a), cos(a)
    local look, path = v * 0.9, {}
    local from, far = look * 0.6, clamp(v * 1.5 + 9, 14, 58)
    for d = from, far, max(5, (far - from) / 6) do local px, py = at(s + d, off); path[#path + 1], path[#path + 2] = px, py end
    local gx, gy = at(s + look, off)
    local how, _, _, want = Driver.step(st, e, {x = gx, y = gy, speed = v + 5, path = path}, ray, dt, piece)
    if s > 40 then
      frames = frames + 1
      local w = how == 'go' and want or 0
      slow = min(slow, w); if w < v * 0.85 then count = count + 1 end
    end
    s = s + v * dt
  end
  return count / frames * 100, slow * 3.6
end
for _, t in ipairs({{60, 60, 4.5, 0}, {90, 130, 4.5, 0}, {130, 230, 4.5, 0}, {130, 230, 4.5, 2}, {130, 230, 5.5, -2.5}, {180, 420, 5, 1.5}, {220, 600, 6, 2}}) do
  local part, slow = run(unpack(t))
  local ok = part < 1
  if not ok then bad = bad + 1 end
  print(string.format('%3d km/h, bend %3d m, rail %.1f m from the middle, car %+.1f: brakes %4.1f%% of the time, down to %3.0f km/h %s', t[1], t[2], t[3], t[4], part, slow, ok and '' or '  <-- for nothing'))
end
print(bad == 0 and 'ALL OK' or bad .. ' of 7 brake for nothing')
