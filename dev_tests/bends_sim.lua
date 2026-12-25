-- Three police cars follow a fast suspect along a road with 40 bends and a barrier on both sides. The tactics say where to go and how
-- fast; the cars slide wide when the tyres can not do it. Counts the hits in bends to the left and to the right.
-- bends_sim.lua   env MOD = another version, SEEDS
package.path = (os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/?.lua;' .. package.path
local real = require; function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path, Tactics = require('policecommand/lib/pathframe'), require('policecommand/lib/tactics')
local sin, cos, abs, sqrt, min, max = math.sin, math.cos, math.abs, math.sqrt, math.min, math.max
local function clamp(v, a, b) return max(a, min(b, v)) end
local DT, HALF, LANE = 1 / 30, 4.3, 2.0
local sum = {left = {hits = 0, time = 0, outside = 0}, right = {hits = 0, time = 0, outside = 0}, straight = {hits = 0, time = 0, outside = 0}, away = 0, n = 0, speed = 0}
for seed = 1, tonumber(os.getenv('SEEDS') or 6) do
  math.randomseed(seed)
  local pts, x, y, h = {}, 0, 0, 0 -- a point every 2 m: x, y, direction, bend (right = +)
  local function go(len, k) for _ = 1, len / 2 do pts[#pts + 1] = {x, y, 0, h, k}; h = h + k * 2; x, y = x + sin(h) * 2, y + cos(h) * 2 end end
  go(200, 0)
  for i = 1, 40 do local r, way = 28 + math.random() * 60, i % 2 == 0 and 1 or -1; go(r * (0.7 + math.random() * 0.8), way / r); go(30 + math.random() * 120, 0) end
  local T, team = Path.newTracker(), Tactics.new(3)
  local function place(d) local i = clamp(math.floor(d / 2) + 1, 1, #pts - 1); local a, f = pts[i], d / 2 - math.floor(d / 2); local b = pts[i + 1]; return a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, a[4], a[5] end
  local d, v, units, cars = 110, 22, {}, {}
  for i = 1, 3 do local px, py, ph = place(110 - 45 - i * 14); local u = Tactics.newUnit(i, 'Alpha ' .. i, 4.8, 1.95); u.seat = i
    cars[i] = {x = px + cos(ph) * LANE, y = py - sin(ph) * LANE, h = ph, v = 22, k = 0, at = 110 - 45 - i * 14}; units[i] = u end
  while d < #pts * 2 - 330 do
    local limit = 45; for a = 0, 120, 6 do local _, _, _, k = place(d + a); if k ~= 0 then limit = min(limit, sqrt((tonumber(os.getenv('QUICK') or 9)) / abs(k) + 2 * 8 * a)) end end
    v = v + clamp(limit - v, -9 * DT, 6 * DT); d = d + v * DT
    local px, py, ph = place(d); local sx, sy = px + cos(ph) * LANE, py - sin(ph) * LANE
    local road = {}; for a = -20, 300, 10 do local rx, ry = place(max(0, d + a)); road[#road + 1] = {rx, ry, 0} end
    T:setRoad(road, HALF); T:update(sx, sy, 0, sin(ph), cos(ph), v, DT)
    for i, u in ipairs(units) do local c = cars[i]; u.x, u.y, u.z, u.dx, u.dy, u.speed, u.grip, u.doing = c.x, c.y, 0, sin(c.h), cos(c.h), c.v, 1, 'driving' end
    local off = T.roadOffset or LANE
    team:update(T, units, {x = sx, y = sy, dx = sin(ph), dy = cos(ph), speed = v, length = 4.6, width = 1.9, slide = 0}, {roomLeft = HALF + off, roomRight = HALF - off, grip = 1, offRoad = false, lane = 1, heat = 4, fury = 1}, DT)
    for i, u in ipairs(units) do local c = cars[i]
      c.v = max(0, c.v + clamp(u.wantSpeed - c.v, -8.5 * DT, 7 * DT))
      -- steer for the aim, seen from the front axle, a bit late; and the tyres have the last word
      local rx, ry = u.aimX - c.x, u.aimY - c.y; local len = max(1, sqrt(rx * rx + ry * ry))
      local side = (rx * cos(c.h) - ry * sin(c.h)) / len
      c.k = c.k + (clamp(2 * side / len, -0.15, 0.15) - c.k) * min(1, DT / 0.15)
      local most = (tonumber(os.getenv('TYRES') or 10.5)) / max(1, c.v * c.v)
      local k = clamp(c.k, -most, most); c.h = c.h + k * c.v * DT; c.x, c.y = c.x + sin(c.h) * c.v * DT, c.y + cos(c.h) * c.v * DT
      local best, at = 1e9, c.at; for a = -6, 12, 1 do local qx, qy = place(max(0, c.at + a)); local e = (qx - c.x) ^ 2 + (qy - c.y) ^ 2; if e < best then best, at = e, c.at + a end end; c.at = max(0, at)
      local qx, qy, qh, bend = place(c.at); local lat = (c.x - qx) * cos(qh) - (c.y - qy) * sin(qh)
      -- it slides out at the end of the bend: count that for the bend it came from
      if bend ~= 0 then c.last, c.lastAt = bend, c.at elseif c.lastAt and c.at - c.lastAt > 25 then c.last = nil end
      local S = sum[c.last and (c.last > 0 and 'right' or 'left') or 'straight']; S.time = S.time + DT
      sum.race = (sum.race or 0) + (u.race or 0); sum.n, sum.speed, sum.away = sum.n + 1, sum.speed + c.v, sum.away + (d - c.at)
      if abs(lat) > HALF - 0.5 then
        c.touch = (c.touch or 0); if c.touch <= 0 and c.v > 8 then if os.getenv('SHOW') then print(string.format('HIT %s s %.0f v %.0f want %.0f sus %.0f race %.2f line %.1f l %.1f err %.1f slip %.2f %s', c.last and (c.last > 0 and 'right' or 'left') or 'straight', u.s, c.v * 3.6, u.wantSpeed * 3.6, v * 3.6, u.race or 0, T.race and T:race(u.s) or 0, u.l, u.l - (u.lineL or 0), abs(c.k) / most, u.text or '-')) end; S.hits = S.hits + 1; if c.last and lat * c.last < 0 then S.outside = S.outside + 1 end; c.v = c.v * 0.5; c.h, c.k = qh, 0 end
        c.touch = 1.5; local l = clamp(lat, -HALF + 0.6, HALF - 0.6); c.x, c.y = qx + cos(qh) * l, qy - sin(qh) * l
      end
      c.touch = (c.touch or 0) - DT
    end
  end
end
local function per(S) return S.time > 0 and S.hits / S.time * 100 or 0 end
print(string.format('BENDS left %.1f hits per 100 s (%d, %d of them outside) | right %.1f (%d, %d outside) | straight %.1f | police %.0f km/h, %.0f m behind, on the line %.0f %%', per(sum.left), sum.left.hits, sum.left.outside, per(sum.right), sum.right.hits, sum.right.outside, per(sum.straight), sum.speed / sum.n * 3.6, sum.away / sum.n, sum.race / sum.n * 100))
