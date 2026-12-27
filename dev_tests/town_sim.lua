-- Chases on the real roads and trees of Snowy Mountain, copied from the map by make_world.py.
-- The suspect replays a drive recorded in the game, or drives round the roundabout, or keeps turning back.
-- Usage: town_sim.lua [suspect] [story]   env MOD = folder with another version of the mod to compare, LOG=1
-- env DRIVER = folder to take driverCore.lua from (to compare tactics with the same driver)
-- env WITH = extras, comma separated: barriers (rails along every road), fresh (cars join ahead of the suspect),
--            truck (a slow heavy truck in front of the fast cars), block (roadblocks with a spike strip, half of the strips stay out),
--            wall (plain roadblocks without a strip, laid out by support.lua: how fast do the others get past?)
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/ge/extensions/?.lua;' .. (os.getenv('DRIVER') or MOD) .. '/lua/vehicle/?.lua;' .. package.path
local WITH = {}; for w in (os.getenv('WITH') or ''):gmatch('%a+') do WITH[w] = true end
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path, Tactics = require('policecommand/lib/pathframe'), require('policecommand/lib/tactics')
local Road, Driver = require('policecommand/lib/roadline'), require('extensions/policecommand/driverCore')
local SuspectDriver = os.getenv('SUSPECT') and dofile(os.getenv('SUSPECT') .. '/lua/vehicle/extensions/policecommand/driverCore.lua') or Driver -- the suspect's own driver, so that only the police change
local okNet, Net = pcall(require, 'policecommand/lib/roadnet')
local W = dofile('dev_tests/world_snowy.lua')
local clamp, sin, cos, sqrt, abs = function(v, a, b) return math.max(a, math.min(b, v)) end, math.sin, math.cos, math.sqrt, math.abs
local SHIFT = tonumber(os.getenv('SHIFT') or 1.4)
local GRIP, LOG, DT = tonumber(os.getenv('GRIP') or 0.55), os.getenv('LOG'), 1 / 50

local function nose(c) return -sin(c.h), cos(c.h) end
local graph, pos, radius = {}, {}, {}
for i, n in ipairs(W.nodes) do pos[i] = {x = n[1], y = n[2], z = n[3]}; radius[i] = n[4]; graph[i] = {} end
for _, e in ipairs(W.edges) do local d = {inNode = e[1], oneWay = e[3], drivability = e[4]}; graph[e[1]][e[2]], graph[e[2]][e[1]] = d, d end
local cells = {}
local function closest(x, y)
  local best, a, b = 1e9
  for _, e in ipairs(W.edges) do local p, q = pos[e[1]], pos[e[2]]
    if abs(p.x - x) < 250 and abs(p.y - y) < 250 then
      local ex, ey = q.x - p.x, q.y - p.y; local L = ex * ex + ey * ey; local t = clamp(((x - p.x) * ex + (y - p.y) * ey) / L, 0, 1)
      local d = (p.x + ex * t - x) ^ 2 + (p.y + ey * t - y) ^ 2; if d < best then best, a, b = d, e[1], e[2] end end end
  return a, b, sqrt(best)
end
local solid = {}; local function cell(x, y) return math.floor(x / 20) * 100000 + math.floor(y / 20) end
local function post(x, y, r) local c = cell(x, y); solid[c] = solid[c] or {}; table.insert(solid[c], {x, y, r}) end
for _, t in ipairs(W.trees) do local _, _, d = closest(t[1], t[2]); if d > 6 then post(t[1], t[2], 0.25) end end
for i, n in pairs(graph) do -- guard rails on the outside of bends
  local l = {}; for k in pairs(n) do l[#l + 1] = k end
  if #l == 2 then local p, a, b = pos[i], pos[l[1]], pos[l[2]]
    local h1, h2 = math.atan2(p.y - a.y, p.x - a.x), math.atan2(b.y - p.y, b.x - p.x); local turn = math.atan2(sin(h2 - h1), cos(h2 - h1))
    if abs(turn) > 0.2 and not n[l[1]].oneWay then for _, q in ipairs({a, b}) do local dx, dy = q.x - p.x, q.y - p.y; local L = sqrt(dx * dx + dy * dy)
      local s = (q == b and 1 or -1) * (turn > 0 and 1 or -1); local ox, oy = dy / L * s, -dx / L * s
      for d = 0, L / 2, 1.2 do post(p.x + dx / L * d + ox * (radius[i] + 1.5), p.y + dy / L * d + oy * (radius[i] + 1.5), 0.2) end end end end end

if WITH.barriers then for _, e in ipairs(W.edges) do local p, q = pos[e[1]], pos[e[2]]; local dx, dy = q.x - p.x, q.y - p.y; local L = sqrt(dx * dx + dy * dy)
  for d = 0, L, 1.2 do local r = radius[e[1]] + (radius[e[2]] - radius[e[1]]) * d / L; for _, sd in ipairs({-1, 1}) do local x, y = p.x + dx / L * d + dy / L * sd * (r + 0.8), p.y + dy / L * d - dx / L * sd * (r + 0.8)
    local a, b, off = closest(x, y); if off > math.max(radius[a], radius[b]) + 0.5 then post(x, y, 0.2) end end end end end

local function newCar(x, y, dx, dy) return {x = x, y = y, h = math.atan2(-dx, dy), vx = 0, vy = 0, yaw = 0, steer = 0, thr = 0, brk = 0, gear = 1, shift = 0, length = 5, width = 1.95, drv = Driver.new(), hits = 0, worst = 0, sinceHit = 9, sinceCar = 99, near = {}} end
local function rayFor(c) return function(side, angle, dist, back)
  local dx, dy = nose(c); if back then dx, dy = -dx, -dy end
  local ox, oy = c.x + dx * 2.5 + dy * side, c.y + dy * 2.5 - dx * side; local k = back and -1 or 1
  local rx, ry = dx * cos(angle) + dy * sin(angle) * k, dy * cos(angle) - dx * sin(angle) * k; local best = dist
  for _, p in ipairs(c.near) do local px, py = p[1] - ox, p[2] - oy; local along = px * rx + py * ry; if along > 0 and along < best and abs(px * ry - py * rx) < p[3] then best = along end end
  return best end end

local function pieceFor(c) return function(ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay; local len = sqrt(dx * dx + dy * dy); dx, dy = dx / len, dy / len; local best
  for _, p in ipairs(c.near) do local px, py = p[1] - ax, p[2] - ay; local along = px * dx + py * dy; if along > 0 and along < (best or len) and abs(px * dy - py * dx) < p[3] then best = along end end
  return best end end

KSTEER, KGAP, KTURN = tonumber(os.getenv('KSTEER') or 0.25), tonumber(os.getenv('KGAP') or 3), os.getenv('KTURN') ~= '0'
do local f = io.open(MOD .. '/lua/vehicle/extensions/policecommand/pursuit.lua'); local t = f and f:read('*a') or ''; PUSHED = t:find('function M.back', 1, true) ~= nil; KICKS = t:find('function M.kick', 1, true) ~= nil; if f then f:close() end end
local function drive(c, cmd, dt)
  if (c.scan or 0) <= 0 then c.scan = 0.25; c.near = {}; for i = -3, 3 do for j = -3, 3 do for _, p in ipairs(solid[cell(c.x + i * 20, c.y + j * 20)] or {}) do c.near[#c.near + 1] = p end end end end
  c.scan = c.scan - dt
  local dx, dy = nose(c); local vf, vr = c.vx * dx + c.vy * dy, c.vx * dy - c.vy * dx
  local mode, a, b, want = (c.drives or Driver).step(c.drv, {x = c.x + dx * 2.5, y = c.y + dy * 2.5, dx = dx, dy = dy, speed = vf, width = c.width, length = c.length, grip = c.gripNow or GRIP}, cmd, rayFor(c), dt, pieceFor(c))
  local steer, thr, brk, hand = 0, 0, 0, 0
  if mode == 'reverse' then steer, thr = a, -b elseif mode == 'pedals' then steer, thr, hand = a, b, want
  else local tx, ty = a - c.x - dx * 2.5, b - c.y - dy * 2.5; local len = sqrt(tx * tx + ty * ty) + 1e-9
    steer = clamp(math.asin(clamp((tx * dy - ty * dx) / len, -1, 1)), -1, 1); thr, brk = clamp(want - vf, 0, 1), clamp(vf - want, 0, 1); if vf < -0.3 then thr, brk = 0, 1 end end
  if c.topSpeed and vf > c.topSpeed then thr = 0 end
  if thr < 0 and vf > 0.4 then thr, brk = 0, -thr elseif thr > 0 and vf < -0.4 then thr, brk = 0, thr end
  -- the automatic needs 1.5 s at a standstill to change direction, as recorded in the game
  local wantGear = thr < 0 and -1 or thr > 0 and 1 or c.gear
  if wantGear ~= c.gear then c.shift = c.shift + dt; thr = 0; if c.shift > SHIFT * (KICKS and c.u and (c.u.ready or c.u.launch) and 0.25 or 1) then c.gear, c.shift = wantGear, 0 end else c.shift = 0 end
  c.steer = c.steer + clamp(steer - c.steer, -4 * dt, 4 * dt); c.thr = c.thr + (thr - c.thr) * math.min(1, dt / 0.2); c.brk = c.brk + (brk - c.brk) * math.min(1, dt / 0.1)
  local top = 9.81 * GRIP * (c.off and 0.7 or 1); local sliding = abs(vr) > 1.5
  local yaw = clamp(vf / 2.9 * math.tan(c.steer * 0.6) / (1 + 0.0015 * vf * vf), -top / math.max(abs(vf), 1), top / math.max(abs(vf), 1))
  if hand > 0.5 and abs(vf) > 2 then yaw = c.steer * 2.4; brk = 0 end
  c.yaw = c.yaw + (yaw - c.yaw) * math.min(1, dt / (sliding and 0.4 or 0.15)); c.h = c.h - c.yaw * dt
  dx, dy = nose(c); vf, vr = c.vx * dx + c.vy * dy, c.vx * dy - c.vy * dx
  local pull = math.min(5, top * 0.8) * (c.power or 1); vf = vf + c.thr * math.min(pull, pull * 22 / math.max(abs(vf), 1)) * dt - 0.0005 * vf * abs(vf) * dt
  if PUSHED and cmd.speed < -1 and c.drv.doing == 'backing up' and thr <= 0 and vf < 2 and vf > cmd.speed + 0.3 then vf = vf - 4.5 * math.min(1, (vf - cmd.speed) / 2) * dt; c.brk, brk = 0, 0 end -- pursuit.back
  if KICKS then -- pursuit.kick: a push from standing, and the engine is up already
    local goal = cmd.speed < -1 and c.drv.doing == 'backing up' and thr <= 0 and cmd.speed or KTURN and c.drv.doing == 'turning around' and mode == 'pedals' and abs(b) > 0.7 and b * vf > -0.5 and b * 4.5 or mode ~= 'pedals' and mode ~= 'reverse' and want > vf + KGAP and abs(steer) < KSTEER and want or 0
    local way = goal < 0 and -1 or 1; local v, g = vf * way, abs(goal); c.kick = c.kick or 2.5
    if v > 7 or g < 0.5 then c.kick = math.min(2.5, c.kick + dt * 2) elseif v > 1.5 then c.kick = math.min(2.5, c.kick + dt * 0.5) end
    if g > 0.5 and v < math.min(g - 0.3, 12) and v > -2 and c.kick > 0 and (goal < -1 and c.drv.doing == 'backing up' or c.shift == 0) then c.kick = c.kick - dt; vf = vf + 5 * way * math.min(1, (g - v) / 2, (12 - v) / 4 + 0.2) * dt; if goal < 0 then c.brk, brk = 0, 0 end end
  end
  local slow = (math.max(c.brk, hand * 0.5) * top + 0.15) * dt; vf = abs(vf) < slow and 0 or vf - (vf > 0 and slow or -slow)
  local hold = top * (hand > 0.5 and 0.6 or sliding and 0.75 or 1) * dt; vr = vr - clamp(vr, -hold, hold)
  c.vx, c.vy = dx * vf + dy * vr, dy * vf - dx * vr; c.v = vf; c.vr = vr
end

local OFF = {-1.55, 0, 1.55}
local function collide(cars, dt, t)
  for _, c in ipairs(cars) do c.sinceHit, c.sinceCar = c.sinceHit + dt, c.sinceCar + dt; c.x, c.y = c.x + c.vx * dt, c.y + c.vy * dt end
  for i, a in ipairs(cars) do local ax, ay = nose(a)
    for j = i + 1, #cars do local b = cars[j]
      if abs(a.x - b.x) < 6 and abs(a.y - b.y) < 6 then local bx, by = nose(b)
        for _, oa in ipairs(OFF) do for _, ob in ipairs(OFF) do
          local nx, ny = b.x + bx * ob - a.x - ax * oa, b.y + by * ob - a.y - ay * oa; local d = sqrt(nx * nx + ny * ny)
          if d < 1.95 and d > 0.01 then nx, ny = nx / d, ny / d; local p = (1.95 - d) * 0.25; a.x, a.y, b.x, b.y = a.x - nx * p, a.y - ny * p, b.x + nx * p, b.y + ny * p
            local vn = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny
            if vn < 0 then local J = -vn * 0.5; if J > 0.7 then a.sinceCar, b.sinceCar = 0, 0 end
              a.vx, a.vy, b.vx, b.vy = a.vx - nx * J, a.vy - ny * J, b.vx + nx * J, b.vy + ny * J
              a.yaw = a.yaw + (ax * oa * ny - ay * oa * nx) * J / 2; b.yaw = b.yaw - (bx * ob * ny - by * ob * nx) * J / 2
              if J > 1.5 and a.u and b.u and a.sinceHit > 1 then a.crash = (a.crash or 0) + 1; a.sinceHit = 0
                if a.guard ~= b.guard and (a.guard or b.guard) then a.intoBlock = (a.intoBlock or 0) + 1; if os.getenv('WALLS') and a.u and b.u then local g, o = a.guard and a or b, a.guard and b or a; local G = g.u.solo and g.u.solo.site; local x, y, x2, y2 = 0, 0, 0, 0; if G then x, y = Guard.at(G, g.x, g.y); x2, y2 = Guard.at(G, o.x, o.y) end
                  print(string.format('BUMP %.1f J %.1f block [%s|%s] at %.1f/%.1f v %.1f | %s [%s|%s|%s] at %.1f/%.1f v %.1f want %.1f', t, J or 0, g.u.text, g.u.solo and (g.u.solo.move or g.u.solo.phase or g.u.solo.job) or 'none', x, y, g.v or 0, o.u.name, o.u.text, o.u.limit or '-', o.drv.doing, x2, y2, o.v or 0, o.u.wantSpeed or 0)) end end
                if LOG then print(string.format('      CRASH t %.1f: %s [%s|%s] %.0f km/h  with  %s [%s|%s] %.0f km/h', t, a.u.name, a.u.text, a.drv.doing, a.v * 3.6, b.u.name, b.u.text, b.drv.doing, b.v * 3.6)) end end
            end end end end end end
    for _, p in ipairs(a.near) do if abs(p[1] - a.x) < 4 and abs(p[2] - a.y) < 4 then for _, o in ipairs(OFF) do
      local nx, ny = a.x + ax * o - p[1], a.y + ay * o - p[2]; local d = sqrt(nx * nx + ny * ny); local r = 0.95 + p[3]
      if d < r and d > 0.01 then nx, ny = nx / d, ny / d; a.x, a.y = a.x + nx * (r - d), a.y + ny * (r - d); local vn = a.vx * nx + a.vy * ny
        if vn < 0 then a.vx, a.vy = a.vx - nx * vn, a.vy - ny * vn
          if vn < -2 and a.sinceHit > 1 then a.hits = a.hits + 1; a.sinceHit = 0; a.worst = math.max(a.worst, -vn)
            if LOG and a.u then local u = a.u; print(string.format('      HIT t %.1f %s at %.0f km/h want %.0f, s %.0f l %.1f, touched a car %.1f s ago [%s|%s]', t, u.name, a.v * 3.6, u.wantSpeed * 3.6, u.s, u.l, a.sinceCar, u.text, a.drv.doing)) end end end end end end end
  end
end

-- suspects: a function (car, t, dt) that returns a driver command
local function follower(list, speedCap) local i = 1
  return function(c) while i < #list and (list[i][1] - c.x) ^ 2 + (list[i][2] - c.y) ^ 2 < 14 ^ 2 do i = i + 1 end
    if i >= #list then return nil end
    local p, q = list[i], list[math.min(#list, i + 2)]; local a1, a2 = math.atan2(p[2] - c.y, p[1] - c.x), math.atan2(q[2] - p[2], q[1] - p[1]); local turn = abs(math.atan2(sin(a2 - a1), cos(a2 - a1)))
    return {x = p[1], y = p[2], speed = math.min(speedCap, sqrt(9.81 * GRIP * 0.85 * 24 / math.max(0.02, turn)))} end end
local function dense(nodes) local o = {} for i = 1, #nodes - 1 do local a, b = pos[nodes[i]], pos[nodes[i + 1]]; local L = sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2); for d = 0, L, 8 do o[#o + 1] = {a.x + (b.x - a.x) * d / L, a.y + (b.y - a.y) * d / L} end end return o end
local function walk(n1, n2, len) local list, d = {n1, n2}, 0
  while d < len do local a, b = pos[list[#list - 1]], pos[list[#list]]; local best, bd = nil, -2
    for k, e in pairs(graph[list[#list]]) do if k ~= list[#list - 1] and not (e.oneWay and e.inNode ~= list[#list]) then local q = pos[k]; local L1, L2 = sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2), sqrt((q.x - b.x) ^ 2 + (q.y - b.y) ^ 2)
      local dot = ((b.x - a.x) * (q.x - b.x) + (b.y - a.y) * (q.y - b.y)) / L1 / L2 + math.random() * 0.5; if dot > bd then best, bd = k, dot end end end
    if not best then break end d = d + sqrt((pos[best].x - b.x) ^ 2 + (pos[best].y - b.y) ^ 2); list[#list + 1] = best end return list end
local makers = {}
for k, d in ipairs(W.drives) do makers['drive' .. k] = function() local T = 1
  return function(c, t, dt) local i = math.min(#d, math.floor(T)); local p = d[i]; local q = d[math.min(#d, i + 3)]
    local far = sqrt((p[2] - c.x) ^ 2 + (p[3] - c.y) ^ 2); if far < 14 then T = T + dt / 0.25 end; if i >= #d then return nil end
    local v = sqrt((q[2] - p[2]) ^ 2 + (q[3] - p[3]) ^ 2) / 0.75; local nx, ny = nose(c.v and c or {h = 0}); local behind = (q[2] - c.x) * nx + (q[3] - c.y) * ny < 0; return {x = q[2], y = q[3], speed = (v < 0.7 and far < 5 or behind and far < 6) and 0 or v + far * 0.35, push = v < 0.7}, {d[1][2], d[1][3], d[30][2], d[30][3]} end end end
do local start = {W.drives[1][1][2], W.drives[1][1][3]}; local a, b = closest(start[1], start[2]); if pos[a].x < pos[b].x then a, b = b, a end
  local ring = {}; for _, e in ipairs(W.edges) do if e[3] and radius[e[1]] > 2 then ring[e[1]] = e[2] end end
  local rn; for k, v in pairs(ring) do local n, x = 0, k; repeat x = ring[x]; n = n + 1 until not x or x == k or n > 40; if x == k then rn = k break end end
  makers.circler = function() local x = walk(b, a, 300); local l = {}; for _, n in ipairs(x) do l[#l + 1] = n if ring[n] then break end end
    for _ = 1, 26 do l[#l + 1] = ring[l[#l]] end; for _, n in ipairs(walk(l[#l - 1], l[#l], 900)) do l[#l + 1] = n end
    table.remove(l, #l > 3 and 1 or 99); return follower(dense(l), 22), {pos[l[1]].x, pos[l[1]].y, pos[l[2]].x, pos[l[2]].y} end
  makers.turner = function() local d, src = {}, W.drives[1]; for _, p in ipairs(src) do local q = d[#d]; if not q or (q[1] - p[2]) ^ 2 + (q[2] - p[3]) ^ 2 > 64 then d[#d + 1] = {p[2], p[3]} end end
    local out, i, dir, left = {}, 1, 1, 32 + math.random(8) -- 250 to 320 m on, then 120 to 200 m back, and so on
    while d[i] and #out < 900 do out[#out + 1] = d[i]; i = i + dir; left = left - 1; if left <= 0 then dir = -dir; left = dir > 0 and 32 + math.random(8) or 15 + math.random(10) end end
    return follower(out, 26), {d[1][1], d[1][2], d[2][1], d[2][2]} end
  makers.runner = function() local l = walk(b, a, 4500); return follower(dense(l), 34), {pos[b].x, pos[b].y, pos[a].x, pos[a].y} end
  makers.town = function() local n1, n2 = closest(1000, -1000); local l = walk(n1, n2, 2500); return follower(dense(l), 20), {pos[n1].x, pos[n1].y, pos[n2].x, pos[n2].y} end
end

local function nearestRoute(x, y, dx, dy, len) local n1, n2, d = closest(x, y); if not n1 or d > 30 then return end
  local nodes, points, length = Road.build(graph, pos, n1, n2, dx, dy, len); return {nodes = nodes, points = points, length = length, radius = radius[nodes[1]]} end

local function blockSpot(points, x, y, speed) -- on a straight bit, the same place for every version
  local start, total = Road.progress(points, x, y)
  for d = math.max(170, speed * 7), 560, 20 do if start + d > total - 15 then return end
    local p, dx, dy = Road.at(points, start + d); local _, ax, ay = Road.at(points, math.max(0, start + d - 35)); local _, bx, by = Road.at(points, start + d + 5)
    if ax * bx + ay * by > 0.9 then return p.x, p.y, p.z, dx, dy, d end end end
local function run(name, seed, duration, story)
  math.randomseed(seed); local agent, start = makers[name]()
  if not start then local _, s0 = agent({x = 0, y = 0}, 0, 0); start = s0 end
  local L = sqrt((start[3] - start[1]) ^ 2 + (start[4] - start[2]) ^ 2); local sx, sy = (start[3] - start[1]) / L, (start[4] - start[2]) / L
  local x0, y0 = start[1] + sx * 5 + sy * 2, start[2] + sy * 5 - sx * 2
  local sus = newCar(x0, y0, sx, sy); sus.drives, sus.drv = SuspectDriver, SuspectDriver.new(); sus.power = 1.02 + math.random() * 0.06 -- each seed starts a little differently
  local cars, units, team, T, seen = {sus}, {}, Tactics.new(3), Path.newTracker(), 0
  for i, p in ipairs({{13, -3.7}, {13, 0}, {24, -3.7}}) do p[1] = p[1] + math.random() * 5; local c = newCar(x0 - sx * p[1] + sy * p[2], y0 - sy * p[1] - sx * p[2], sx, sy); c.drv.phase = i * 0.3; cars[i + 1] = c; units[i] = Tactics.newUnit(i, 'Unit ' .. i, 5, 1.95); units[i].seat = i; if WITH.truck then units[i].power = {fast = 1, offroad = 0, heavy = 0.3} end end
  if WITH.truck then local c, u = cars[2], units[1]; c.power, c.topSpeed, c.length, c.width = 0.6, 17, 7.5, 2.3; u.length, u.width, u.power = 7.5, 2.3, {fast = 0, offroad = 0.1, heavy = 1} end
  local freshAt, blockAt, strips = 20, 35, {}
  local r = {near = 0, n = 0, still = 0, longest = 0, on = 0, flips = 0, spam = 0}; local st, route, timer, loopT = {0, 0, 0}, nil, 0, 0
  local net = okNet and Net.newNet(graph, pos, closest, radius); local loop
  for step = 1, duration / DT do local t = step * DT
    local cmd = agent(sus, t, DT); if not cmd then break end
    local sh = strips[1]; if sh then local a = (sus.x - sh.x) * sh.dx + (sus.y - sh.y) * sh.dy; if a > -50 and a < 14 and cmd.speed > 0 then local on = a < -22 and 0 or 12; cmd = {x = sh.x + sh.dx * on, y = sh.y + sh.dy * on, speed = math.min(cmd.speed, 18)} end end -- it takes the side with the strip
    drive(sus, cmd, DT)
    local v = sqrt(sus.vx ^ 2 + sus.vy ^ 2); local dx, dy = nose(sus); local tx, ty = dx, dy; if v > 3 then tx, ty = sus.vx / v, sus.vy / v end
    timer = timer - DT; if timer <= 0 then timer = 0.5; route = nearestRoute(sus.x, sus.y, tx, ty, 320)
      loop = net and route and net:loop(route.nodes[1], route.nodes[2], 260) end
    T:setRoad(route and route.points, route and route.radius); T:update(sus.x, sus.y, 0, tx, ty, v, DT)
    local o = T.roadOffset; local env = {roomLeft = 5, roomRight = 5, offRoad = true, grip = GRIP, net = net}
    if route and o then env.roomLeft, env.roomRight, env.offRoad = route.radius + 1 + o, route.radius + 1 - o, abs(o) > route.radius + 1.5 end
    if T.setRoad and Tactics.newUnit and pcall(real, 'policecommand/lib/arrest') then env.offRoad = T.wayOff and true or false; if route and o then env.roomLeft, env.roomRight = env.roomLeft - 0.7, env.roomRight - 0.7 end end
    if route and o then for _, sd in ipairs({-1, 1}) do local best = 1.5 -- the shoulder, looked at 6 to 36 m ahead
      for d = 6, 36, 6 do local p, ex, ey = Road.at(route.points, Road.progress(route.points, sus.x, sus.y) + d); for k = 0.4, 2, 0.4 do local off = (route.radius + k) * sd; local px, py = p.x + ey * off, p.y - ex * off
        for _, q in ipairs(solid[cell(px, py)] or {}) do if (q[1] - px) ^ 2 + (q[2] - py) ^ 2 < 0.36 then best = math.min(best, k - 0.8) end end end end
      env[sd < 0 and 'shoulderLeft' or 'shoulderRight'] = math.max(0, best) end end
    if os.getenv('NOARREST') then team.noArrest = true end
    if team.caught and not r.inHand then r.catches = (r.catches or 0) + 1; r.first = r.first or t end; r.inHand = team.caught
    if route then local ahead = {}; for i = 2, #route.nodes do ahead[i - 1] = route.nodes[i] end; env.road = {x = sus.x, y = sus.y, dx = tx, dy = ty, speed = v, n1 = route.nodes[1], n2 = route.nodes[2], ahead = ahead, loop = loop} end
    local S = {x = sus.x, y = sus.y, dx = dx, dy = dy, length = 5, width = 1.95, speed = v, slide = v > 3 and math.acos(clamp(tx * dx + ty * dy, -1, 1)) or 0}
    for i, u in ipairs(units) do local c = cars[i + 1]; u.x, u.y, u.z, u.speed, u.grip = c.x, c.y, 0, sqrt(c.vx ^ 2 + c.vy ^ 2), GRIP; u.dx, u.dy = nose(c); c.u = u; u.doing = c.drv.doing
      c.roadT = (c.roadT or i * 0.07) - DT; if c.roadT <= 0 then c.roadT = 0.2; local a, b, d = closest(c.x, c.y); c.off = d > math.max(radius[a], radius[b]) + 1 end; u.offRoad = c.off; if c.off then r.dirt = (r.dirt or 0) + DT; if not T.wayOff then r.own = (r.own or 0) + DT; r.why = r.why or {}; local k = (c.st and c.st.doing or u.doing or '?') .. ' | ' .. (u.solo and u.solo.job or u.slot and u.slot:match('^%a+') or '-') .. ' | ' .. (u.text or '?'):gsub('left', 'side'):gsub('right', 'side'); r.why[k] = (r.why[k] or 0) + DT end end end
    if WITH.fresh and t > freshAt and v > 6 and #units < 7 then -- a car joins ahead, the way dispatch.lua does it
      freshAt = t + 30; local road = nearestRoute(sus.x, sus.y, tx, ty, 640); local p, ex, ey
      if road then local s0, all = Road.progress(road.points, sus.x, sus.y); local d = s0 + math.max(130, v * 6) + 20; if d < all - 10 then p, ex, ey = Road.at(road.points, d) end end
      local on = p and nearestRoute(p.x, p.y, ex, ey, 1200)
      if on then local c = newCar(p.x + ey * road.radius * 0.5, p.y - ex * road.radius * 0.5, ex, ey); c.vx, c.vy = ex * 7, ey * 7; local i = #units + 1; cars[i + 1] = c; units[i] = Tactics.newUnit(i, 'Unit ' .. i, 5, 1.95)
        local u = units[i]; u.seat, u.solo = i, {job = 'lead', line = Net.newLine(on.points), time = 0}; u.x, u.y, u.z, u.speed, u.grip = c.x, c.y, 0, 7, GRIP; u.dx, u.dy = nose(c); c.u = u; r.ahead = (r.ahead or 0) + 1; team:say(u.name .. ' is waiting up ahead') end end
    if (WITH.block or WITH.wall) and t > blockAt and v > 6 and not strips.site then
      blockAt = t + 45; local road = nearestRoute(sus.x, sus.y, tx, ty, 700)
      local bx, by, bz, ex, ey = nil; if road then bx, by, bz, ex, ey = blockSpot(road.points, sus.x, sus.y, v) end
      if bx then local rad = radius[(closest(bx, by))]; local a = math.max(0, rad - 2.5) -- the car on the right half, the strip on the left half
        local nx, ny = -ex * 0.25 + ey * 0.97, -ey * 0.25 - ex * 0.97; local plain
        if WITH.wall then local okS, Sup = pcall(require, 'policecommand/lib/support'); local out = (r.blocks or 0) % 2 == 0 and false or true -- open ground beside it, or a wall
          plain = Sup.lunge and (os.getenv('KIND') == 'a' or math.floor((r.blocks or 0) / 2) % 2 == 1) and Sup.lunge({5, 1.95}, rad, 1, out, out) or Sup.layout({{5, 1.95}}, rad, 1, out, out)[1]; a = plain.aside; local co, si = math.cos(plain.angle), math.sin(plain.angle) * plain.nose; nx, ny = ex * co + ey * si, ey * co - ex * si end
         local c = newCar(bx + ey * a, by - ex * a, nx, ny); c.guard = true; local i = #units + 1
        for k, u in ipairs(units) do if u.guardGone then i = k end end
        cars[i + 1] = c; units[i] = Tactics.newUnit(i, 'Unit ' .. i, 5, 1.95); local u = units[i]; u.seat, u.solo = i, {job = 'post', time = 0, spikes = true}; u.x, u.y, u.z, u.speed, u.grip = c.x, c.y, 0, 0, GRIP; u.dx, u.dy = nose(c); c.u = u
        local half = math.min(1.95, rad * 0.5); local mid = -(rad - half) -- metres right of the middle of the road
        local site = {x = bx, y = by, z = 0, dx = ex, dy = ey, radius = rad, spikes = true, cars = {u}, line = road.points, strips = {}}; strips.site = site
        u.solo.site, u.solo.home, u.solo.px, u.solo.py, u.solo.nx, u.solo.ny = site, a, c.x, c.y, nx, ny
        if plain then u.solo.rest, u.solo.spikes, site.spikes = plain.rest, nil, nil; u.solo.close, site.kind = plain.close, plain.close and 'anticipating' or 'static'; r.kinds = (r.kinds or '') .. site.kind:sub(1, 1) end
        strips[1] = {kind = 'strip', x = bx + ey * mid - ex * 7, y = by - ex * mid - ey * 7, z = 0, dx = ex, dy = ey, half = half, seat = i, stays = (r.blocks or 0) % 2 == 1}; site.strips[1] = strips[1]
        if plain then strips[1], site.strips[1] = nil, nil end; strips.unit, strips.age, strips.gone = u, 0, nil; r.blocks = (r.blocks or 0) + 1; team:say(u.name .. ' put out spikes') end end
    for _, u in ipairs(units) do u.ready, u.launch = nil, nil end
    env.hazards = {}
    if strips.site then strips.age = strips.age + DT; local h, site, u = strips[1], strips.site, strips.unit; local a = (sus.x - site.x) * site.dx + (sus.y - site.y) * site.dy
      if Guard then Guard.watch(site, {x = sus.x, y = sus.y, dx = dx, dy = dy, vx = sus.vx, vy = sus.vy, speed = v, length = 5, width = 1.95}, nil, DT) end
      if h and a < -9 and a > -150 then env.spikes = -a end -- what the old version gets
      if a > 3 or strips.gone then strips.gone = (strips.gone or 0) + DT end
      if h and (strips.gone or 0) > (h.stays and 9 or 2) then strips[1], site.strips[1] = nil, nil; h = nil end
      local middle, width = 0, 0; if Guard then middle, width = Guard.passage(site) end
      if h then env.hazards[1] = h; h.gap = nil; if width > 2.4 and (middle - ((h.x - site.x) * site.dy - (h.y - site.y) * site.dx)) > h.half + 1 then h.gap, h.width = middle - ((h.x - site.x) * site.dy - (h.y - site.y) * site.dx), width end end
      if Guard and u.solo and u.solo.site == site then local al, lat = Guard.at(site, u.x, u.y); if abs(al) < 12 then local e = {kind = 'car', x = u.x, y = u.y, z = 0, dx = site.dx, dy = site.dy, half = Guard.half(site, u), seat = u.seat}; if not h and width >= 2.4 then e.gap, e.width = middle - lat, width end; if Guard.lane then local m, w, o = Guard.lane(site); if m then e.lane, e.laneWidth, e.opens = m - lat, w, o end end; env.hazards[#env.hazards + 1] = e end end
      if (strips.gone or 0) > 14 or strips.age > 70 then strips[1], strips.site, strips.unit = nil, nil, nil end end
    local act = {}; for _, u in ipairs(units) do if not u.out then act[#act + 1] = u end end; if act[1] then team:update(T, act, S, env, DT) end
    local gone = WITH.wall and strips.site; if gone and gone.passed then for i, u in ipairs(units) do if u ~= strips.unit and not u.out then -- how long from 80 m in front of it to 15 m behind it
      local al, lat = Guard.at(gone, u.x, u.y); u.cross = u.cross or {}; local q = u.cross
      if q.site ~= gone then if al < -20 and al > -110 and abs(lat) < 15 then q.site, q.t, q.al, q.done, q.low = gone, t, al, nil, 99 end
      elseif not q.done then if os.getenv('WALLS') and step % 15 == 0 then local g = strips.unit; local gal, glat = Guard.at(gone, g.x, g.y); local m, w, o; if Guard.lane then m, w, o = Guard.lane(gone) end; local pm, pw = Guard.passage(gone); print(string.format('WALL %.1f %s al %.0f lat %.1f v %.0f want %.0f [%s|%s|%s] sus %.0f | block al %.1f lat %.1f v %.1f [%s|%s] rest %.1f lane %s passage %.1f/%.1f rad %.1f', t, u.name, al, lat, u.speed * 3.6, u.wantSpeed * 3.6, u.text, u.limit or '-', cars[i + 1].drv.doing, v * 3.6, gal, glat, g.speed, g.text, cars[#units + 1] and g.solo and g.solo.move or '-', g.solo and g.solo.rest or 99, m and string.format('%.1f/%.1f/%.1f', m, w, o) or '-', pm, pw, gone.radius)) end
        q.low = math.min(q.low, u.speed); if (al > 15 or t - q.t > 12) and os.getenv('WALLS') then local g = strips.unit; print(string.format('PASS %s rad %.1f %s | %.0f km/h low %.0f | took %.1f | %s [%s|%s|%s] sus %.0f km/h | block %s', gone.kind or '?', gone.radius, al > 15 and 'past' or 'NOT', al > 15 and (15 - q.al) / (t - q.t) * 3.6 or 0, q.low * 3.6, t - q.t, u.name, u.text, u.limit or '-', cars[i + 1].drv.doing, v * 3.6, g and g.text or '-')) end; if al > 15 then q.done = true; r.cross = r.cross or {}; r.cross[#r.cross + 1] = {(15 - q.al) / (t - q.t) * 3.6, q.low * 3.6} elseif t - q.t > 12 then q.done = true; r.cross = r.cross or {}; r.cross[#r.cross + 1] = {0, 0} end end end end end
    local close = 0
    for i, u in ipairs(units) do local c = cars[i + 1]
      assert(u.wantSpeed == u.wantSpeed and u.aimX == u.aimX, 'nan')
      local here = c.roadNow; if not here or step % 5 == 0 then local a, b, off = closest(c.x, c.y); here = {}; c.roadNow = here
        if off < 20 then local p, q = pos[a], pos[b]; local ex, ey = q.x - p.x, q.y - p.y; local L = sqrt(ex * ex + ey * ey); ex, ey = ex / L, ey / L; local k = clamp((c.x - p.x) * ex + (c.y - p.y) * ey, 0, L); local w = math.min(radius[a], radius[b]); here[1], here[2], here[3], here[4], here[5], here[6] = p.x + ex * k, p.y + ey * k, ex, ey, w, w
          if not os.getenv('NOFLAT') then for sd = -1, 1, 2 do local best = 8; for al = -5, 5, 2.5 do for out = 0.5, 8.5, 0.5 do -- how much empty ground there is beside the road
            local px, py = here[1] + ex * al + ey * (w + out) * sd, here[2] + ey * al - ex * (w + out) * sd
            for _, q in ipairs(solid[cell(px, py)] or {}) do if (q[1] - px) ^ 2 + (q[2] - py) ^ 2 < 0.4 then best = math.min(best, out - 0.8) end end end end
            here[sd < 0 and 7 or 8] = math.max(0, best) end end end end
      local ox, oy = c.x, c.y
      if u.out then drive(c, {x = u.aimX, y = u.aimY, speed = 0, cars = {}}, DT) else drive(c, {x = u.aimX, y = u.aimY, speed = u.wantSpeed, push = u.push, cars = u.cars, path = u.path, walls = u.walls, road = here}, DT) end
      local h = strips[1] -- did it drive over the strip in this step?
      if h and not u.out then local function side(x, y) return (x - h.x) * h.dx + (y - h.y) * h.dy end; local nx, ny = c.x + c.vx * DT, c.y + c.vy * DT; if side(ox, oy) * side(nx, ny) < 0 and abs((nx - h.x) * h.dy - (ny - h.y) * h.dx) < h.half + 0.8 then r.over = (r.over or 0) + 1; if LOG or story then print(string.format('      STRIP t %.1f %s at %.0f km/h [%s|%s]', t, u.name, u.speed * 3.6, u.text, c.drv.doing)) end end end
      -- turning round: the nose points the other way and the car is still about where it was
      local ring = c.ring; if not ring then ring = {n = 0}; c.ring = ring end
      if step % 25 == 0 then ring.n = ring.n + 1; ring[ring.n] = {c.x, c.y, c.h}; ring[ring.n - 24] = nil; for k = ring.n - 23, ring.n - 1 do local o = ring[k]; if o and (o[1] - c.x) ^ 2 + (o[2] - c.y) ^ 2 < 625 and cos(o[3] - c.h) < -0.8 then r.turns = (r.turns or 0) + 1; c.ring = nil; break end end end
      if LOG and u.turning and not c.wasTurning then print(string.format('      TURN t %.1f %s s %.0f l %.0f facing %.1f job %s was [%s] suspect %.0f km/h', t, u.name, u.s, u.l, u.facing, u.solo and u.solo.job or u.slot or '?', c.lastText or '', v * 3.6)) end; c.wasTurning = u.turning; if not u.turning then c.lastText = u.text end
      if os.getenv('TURNS') then local on = c.drv.doing == 'turning around'; local q = c.ep; local hd = math.atan2(u.aimX - c.x, u.aimY - c.y); local hx, hy = nose(c); local ang = math.acos(clamp((math.sin(hd) * hx + math.cos(hd) * hy), -1, 1))
        if on and not q then q = {t = t, a = ang, v = u.speed, still = 0, off = c.off and 1 or 0, x = c.x, y = c.y, slow = 0}; c.ep = q end
        if on then q.tr = c.drv.turn or q.tr; if q.tr and q.tr.mode == 'legs' and not q.plan then q.plan = c.drv.legs or 0; q.dr = q.tr.drive end; if q.tr and q.tr.moves == 1 and not q.why then q.why = string.format('%.1f m at %.1f m/s', c.lastMove or -1, u.speed) end; if q.tr and q.tr.moves == 0 then c.lastMove = sqrt((c.x + 0 - q.x) ^ 2 + (c.y - q.y) ^ 2) end; if u.speed < 0.3 then q.still = q.still + DT end; if q.tr and q.tr.mode == 'slow' then q.slow = q.slow + DT end; q.wide = math.max(q.wide or 0, math.max(here[7] or 0, here[8] or 0)); q.w = here[5]
        elseif q then c.ep = nil; print(string.format('TURN;%.1f;%.2f;%.0f;%d;%.1f;%.1f;%s;%.2f;%.1f;%.1f;%d', t - q.t, q.a, q.v, q.tr and (q.tr.moves or q.tr.tries) or 0, q.still, q.slow, q.tr and q.tr.keep and string.format('%.1f', q.tr.keep) or '-', ang, q.wide or 0, q.w or 0, q.off) .. ';' .. (q.plan or 0) .. ';' .. (q.dr or 0) .. ';' .. (q.why or '')) end end
      if not u.out then r.doing = r.doing or {}; local k = c.drv.doing; r.doing[k] = (r.doing[k] or 0) + DT; r.lag = (r.lag or 0) + math.max(0, math.min(u.wantSpeed, 25) - math.abs(u.speed)) * DT; r.lagD = r.lagD or {}; r.lagD[k] = (r.lagD[k] or 0) + math.max(0, math.min(u.wantSpeed, 25) - math.abs(u.speed)) * DT end
      if c.drv.doing:find('turn') then r.turnT = (r.turnT or 0) + DT end
      if not u.out and (c.drv.doing == 'getting unstuck' or u.wantSpeed > 2 and u.speed < 0.5) then r.stuckT = (r.stuckT or 0) + DT end
      if WITH.truck and i > 1 and v > 6 and not u.out and not u.solo and u.s and u.s < -18 then local o = units[1]; if not o.out and o.s and o.s > u.s and o.s - u.s < 24 and abs(o.l - u.l) < 2 and o.s < -14 and u.speed < math.min(v + 2, o.speed + 3) then r.held = (r.held or 0) + DT end end
      if c.drv.doing == 'avoiding an obstacle' and u.speed > 14 then r.dodge = (r.dodge or 0) + DT end
      local d = sqrt((c.x - sus.x) ^ 2 + (c.y - sus.y) ^ 2); if d < 50 then close = close + 1 end
      if u.goalS and v > 2 and abs(u.goalS) < 3.5 and abs(u.goalL) < 1.2 and not (u.text == 'PIT!') then r.on = r.on + DT end
      local waiting = u.speed < 0.5 and d > 15 and v > 3 and not (u.solo and (u.solo.set or u.solo.job == 'post')); st[i] = waiting and (st[i] or 0) + DT or 0; r.longest = math.max(r.longest, st[i]); if waiting then r.still = r.still + DT end
      u.trapped = c.drv.wrecked
      if os.getenv("WRECK") and i == 1 and t > 40 and not r.gone then c.drv.gaveUp = true end
      if u.finished then c.drv.gaveUp = true end
      if c.drv.gaveUp and not u.out and BackupLib then u.out, u.wait = true, 6; r.gone = (r.gone or 0) + 1; team:say(u.name .. ' is out') end
      if u.out then u.wait = u.wait - DT
        if u.wait <= 0 then local back = nearestRoute(sus.x, sus.y, -tx, -ty, 380); local bx, by, _, bdx, bdy, bd
          if back then bx, by, _, bdx, bdy, bd = BackupLib.spot(back.points, sus.x, sus.y, back.radius * 0.5, function() return true end, function() return false end) end
          if bx then r.fresh = (r.fresh or 0) + 1; local n = newCar(bx, by, bdx, bdy); n.vx, n.vy = bdx * 12, bdy * 12; n.joined = t; cars[i + 1] = n; units[i] = Tactics.newUnit(i, 'Unit ' .. (3 + r.fresh), 5, 1.95); team:say(units[i].name .. ' joins ' .. math.floor(bd) .. ' m back') else u.wait = 1 end end end
      if c.joined and d < 40 then r.caughtUp = (r.caughtUp or 0) + 1; r.took = (r.took or 0) + t - c.joined; c.joined = nil end
      if c.drv.wrecked and not c.told then c.told = true; r.wrecked = (r.wrecked or 0) + 1; if LOG then print(string.format('      WRECKED t %.1f %s', t, u.name)) end end
    end
    for _, u in ipairs(units) do if not u.out and u.s and u.s > 4 and u.s < 25 and abs(u.l) < 3 and v > 6 then r.front = (r.front or 0) + DT break end end
    r.escort = math.max(r.escort or 0, team.escort or 0)
    if v > 3 then r.n = r.n + 1; r.near = r.near + close end
    collide(cars, DT, t)
    while seen < #team.events do seen = seen + 1; if story then print(string.format('%6.1f  %3.0f km/h  %s', t, v * 3.6, team.events[seen].text)) end end
    if story and step % (tonumber(os.getenv('EVERY')) or 100) == 0 then local s = string.format('  %6.1f %-5s sus %3.0f (%.0f,%.0f)%s |', t, team.play, v * 3.6, sus.x, sus.y, team.bendy and ' bend' or ''); for i, u in ipairs(units) do local q = cars[i + 1]; local dv = q.drv; if u.x then s = s .. string.format(' (%.0f,%.0f) %4.0f %4.1f %3.0f>%3.0f %s [%s]%s |', u.x, u.y, u.s or 0, u.l or 0, u.speed * 3.6, (u.wantSpeed or 0) * 3.6, u.text or "", dv.doing, (dv.retrace and ' RETRACE' or '') .. (dv.detour and ' DETOUR' or '')) end end print(s) end
    r.time = t
  end
  r.hits, r.worst, r.crash = 0, 0, 0; for i = 2, #cars do local c = cars[i]; r.into = (r.into or 0) + (c.intoBlock or 0); r.hits, r.worst, r.crash = r.hits + c.hits, math.max(r.worst, c.worst), r.crash + (c.crash or 0) end; r.team = team; return r
end

if arg[1] == 'turns' then -- how long one car needs to turn round and get 40 m the other way, on an open road
  for _, setup in ipairs({{'open snow'}, {'9 m between walls', 4.5}}) do for _, v in ipairs({0, 5, 10, 15, 22, 28}) do solid = {}
    if setup[2] then for y = -120, 160, 1.2 do for _, s in ipairs({-1, 1}) do post(s * setup[2], y, 0.2) end end end
    local c = newCar(1.5, 0, 0, 1); c.vy = v; local t, what, far = 0, {}, 0
    while t < 40 and c.y > -40 do t = t + DT; drive(c, {x = -1.5, y = math.min(c.y - 20, -40), speed = 25, cars = {}}, DT); collide({c}, DT, t); far = math.max(far, c.y); what[c.drv.doing] = (what[c.drv.doing] or 0) + DT end
    local l = ''; for k, x in pairs(what) do l = l .. string.format('%s %.1f  ', k, x) end
    print(string.format('%-18s at %3.0f km/h: back after %4.1f s, overshoot %3.0f m, hits %d | %s', setup[1], v * 3.6, t, far, c.hits, l)) end end
  return end
okGuard, Guard = pcall(require, '/lua/ge/extensions/policecommand/lib/roadblock'); if not okGuard then Guard = nil end
okBackup, BackupLib = pcall(require, '/lua/ge/extensions/policecommand/lib/backup'); if not okBackup then BackupLib = nil end
local only, story = arg[1], arg[2]
for _, name in ipairs(only and only ~= 'all' and {only} or {'drive1', 'drive2', 'drive3', 'circler', 'turner', 'runner', 'town'}) do
  for seed = 1, tonumber(os.getenv('SEEDS') or 1) do
    local r = run(name, seed, 170, story == 'story')
    if os.getenv('DOING') then for k, x in pairs(r.doing) do print(string.format('DOING;%s;%.1f;%.0f', k, x, r.lagD[k])) end end
    if r.cross then local a, l, no = 0, 0, 0; for _, q in ipairs(r.cross) do a, l = a + q[1], l + q[2]; if q[1] == 0 then no = no + 1 end end; print(string.format('PAST;%d;%.0f;%.0f;%d;%d', #r.cross, a, l, no, r.into or 0)) end
    if os.getenv('OWN') then for k, x in pairs(r.why or {}) do print(string.format('WHY;%.1f;%s', x, k)) end print(string.format('OWN;%s;%.1f;%.1f;%d;%.1f;%d;%d;%d;%.0f', name, r.own or 0, r.near / math.max(1, r.n), r.turns or 0, r.turnT or 0, r.crash, r.hits, r.first or 170, r.time)) end
    print(string.format('first arrest %d | ', r.first or 170) .. string.format('%-8s %3.0f s | police within 50 m %.1f | hit things %2d (worst %2.0f) | hit each other %2d | stood still %3.0f s, longest %4.1f | marker on suspect %3.0f s | radio %3d | cut-offs %d blocks %d PITs %d wrecked %d | off road %3.0f s, caught %d | given up %d, replaced %d, back with the suspect %d, after %.0f s | fast dodges %.1f s | in front %3.0f s, squeezes %d won %d, longest escort %.0f s | turned round %d in %.0f s, stuck %.0f s, held up %.0f s, over strips %d of %d, into roadblock %d, cutoff+block %d',
      name, r.time, r.near / math.max(1, r.n), r.hits, r.worst * 3.6, r.crash, r.still, r.longest, r.on, #r.team.events, r.team.cutoffs or 0, r.team.blocks or 0, r.team.hits, r.wrecked or 0, r.dirt or 0, r.catches or 0, r.gone or 0, r.fresh or 0, r.caughtUp or 0, (r.took or 0) / math.max(1, r.caughtUp or 0), r.dodge or 0, r.front or 0, r.team.tricks or 0, r.team.tricksWon or 0, r.escort or 0, r.turns or 0, r.turnT or 0, r.stuckT or 0, r.held or 0, r.over or 0, r.blocks or 0, r.into or 0, (r.team.cutoffs or 0) + (r.team.blocks or 0)))
  end end
