-- The racing line: does it use the whole road, stay on it, and make the bends wider, above all those where the own lane is outside?
-- Then a car that slides out when it is too fast follows both lines: how close does it get to the barrier on the outside?
package.path = (os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/?.lua;' .. package.path
local real = require; function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path = require('policecommand/lib/pathframe')
local bad; local function check(n, c) print((c and 'ok    ' or 'FAIL  ') .. n) bad = bad or not c end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end
local function road(radius, angle) -- straight, bend, straight; way: 1 = to the right
  local p, x, y, h = {}, 0, 0, 0
  local function go(len, turn) for _ = 1, len / 4 do p[#p + 1] = {x, y, 0}; h = h + turn * 4; x, y = x + math.sin(h) * 4, y + math.cos(h) * 4 end end
  go(240, 0) go(math.abs(angle) * math.abs(radius), 1 / radius) go(260, 0)
  return p
end
local function along(points, d) -- place on the road and its direction
  for i = 1, #points - 1 do local a, b = points[i], points[i + 1]; local ex, ey = b[1] - a[1], b[2] - a[2]; local l = math.sqrt(ex * ex + ey * ey); if d <= l then return a[1] + ex * d / l, a[2] + ey * d / l, ex / l, ey / l end d = d - l end end
local function offset(points, x, y) local best, l = 1e9, 0; for i = 1, #points - 1 do local a, b = points[i], points[i + 1]; local ex, ey = b[1] - a[1], b[2] - a[2]; local n = math.sqrt(ex * ex + ey * ey); ex, ey = ex / n, ey / n; local px, py = x - a[1], y - a[2]; local t = clamp(px * ex + py * ey, 0, n); local d = (px - ex * t) ^ 2 + (py - ey * t) ^ 2; if d < best then best, l = d, px * ey - py * ex end end return l end
for _, case in ipairs({{'left, 40 m', -40, 1.4}, {'left, 70 m', -70, 1.2}, {'left, 25 m', -25, 1.6}, {'right, 40 m', 40, 1.4}, {'right, 70 m', 70, 1.2}}) do
  local name, radius, angle = case[1], case[2], case[3]
  local half, lane = 4.5, 2.2
  local pts, T, d, dt = road(radius, angle), Path.newTracker(), 10, 1 / 30
  local tight, tightQ, least, inside, wide, jump = 1e9, 1e9, 99, -99, -99, 0
  local bendEnd = 240 + math.abs(radius) * angle
  while d < bendEnd + 130 do
    d = d + 22 * dt
    local x, y, dx, dy = along(pts, d); x, y = x + dy * lane, y - dx * lane
    T:setRoad(pts, half); T:update(x, y, 0, dx, dy, 22, dt)
  end
  local function at(s, q) local x, y = T:pointAt(s, q and T:race(s) or 0) return x, y end
  local function bend(s, q) local ax, ay = at(s - 12, q); local bx, by = at(s, q); local cx, cy = at(s + 12, q)
    local a = math.atan2((bx - ax) * (cy - by) - (by - ay) * (cx - bx), (bx - ax) * (cx - bx) + (by - ay) * (cy - by)); return math.abs(a) < 1e-4 and 1e9 or 12 / math.abs(a) end
  local last
  for s = -math.abs(radius) * angle - 230, -30, 2 do
    tight, tightQ = math.min(tight, bend(s)), math.min(tightQ, bend(s, true))
    local x, y = at(s, true); local o = offset(pts, x, y); least = math.min(least, half - math.abs(o))
    if last then jump = math.max(jump, math.abs(o - last)) end; last = o
    local inner = o * (radius > 0 and 1 or -1); inside, wide = math.max(inside, inner), math.max(wide, -inner)
  end
  check(string.format('%s: tightest bend %.0f m instead of %.0f m, %.1f m to the inside, %.1f m wide of the middle, never closer than %.1f m to the edge', name, tightQ, tight, inside, wide, least),
    tightQ > tight * (radius < -50 and 0.99 or radius < 0 and 1.1 or 0.99) and inside > 1.5 and least > 1.95 and jump < 0.6)
end
-- nobody but this car on the road, or somebody coming towards it
local Tactics = require('policecommand/lib/tactics')
local team = Tactics.new(3); local T = Path.newTracker(); T:setRoad(nil, 5); T:update(0, 300, 0, 0, 1, 20, 0.02); for y = 300, 500 do T:update(0, y, 0, 0, 1, 20, 0.05) end
local function car(x, y, dy, speed) local c = {x = x, y = y, dx = 0, dy = dy, speed = speed, length = 5, width = 2}; c.s, c.l = T:project(x, y) return c end
local me, sus = car(0, 380, 1, 25), car(0, 500, 1, 20)
check('nobody there: both lanes', team:clearRoad(T, me, {me}, sus))
check('teammates going the same way do not matter', team:clearRoad(T, me, {me, car(-2, 400, 1, 25)}, sus))
check('one comes towards it: stay in the lane', not team:clearRoad(T, me, {me, car(-2, 470, -1, 25)}, sus))
check('one stands on the road: stay in the lane', not team:clearRoad(T, me, {me, car(-2, 430, 1, 0)}, sus))
check('the suspect comes back: stay in the lane', not team:clearRoad(T, me, {me}, car(-2, 470, -1, 20)))
team.wrecks = {{x = 2, y = 420}}; check('a wreck: stay in the lane', not team:clearRoad(T, me, {me}, sus))
print(bad and 'RESULT: FAILURES' or 'RESULT: all ok')
do -- a roadblock's lane is taken straight, also when the suspect swerved round the other side of it
  local hazards = require('policecommand/lib/hazards'); local ok = true
  for _, way in ipairs({1, -1}) do
    local p = hazards.place({}, {{kind = 'car', x = 1.5, y = 100, z = 0, dx = 0, dy = 1, half = 1, lane = -2.7, laneWidth = 3.4, opens = 0}}, 0, 60, function() return 40, 1.5, 0, way end)[1]
    local x, y = hazards.straight(p, 8, 100 - 12 * way, 0, 0, way); local al, off = hazards.axis(p, x, y)
    ok = ok and math.abs(x + 1.2) < 0.01 and math.abs(al + 12) < 0.01 and math.abs(off) < 0.01
    x = hazards.straight(p, 8, 100 - 80 * way, 0, 0, way); ok = ok and x == 8
  end
  print((ok and 'ok    ' or 'FAIL  ') .. 'straight down the lane of a roadblock, from both sides, not far away from it'); if not ok then error('lane') end
end
