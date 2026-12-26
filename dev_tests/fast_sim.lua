-- Your own recorded drives on the real roads of East Coast (world_east.lua, made by make_world.py), chased by police cars with tyres that
-- slip, understeer and share their grip between turning and braking. The suspect is a replay; the tactics, the driver and the pedals are
-- the real files. Counts how often they leave the road at speed, how hard, and how close they stay.
-- Usage: fast_sim.lua [drive number]   env MOD = another version, MU = what the tyres really hold (default 1.12), CARS, TIER = heat 1 to 5, RAILS=1, LOG=1,
-- CIV=1 = civilian cars in both lanes, CIV=2 = the police know about them (counts how often they hit one)
local MOD = os.getenv('MOD') or 'policecommand'
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = MOD .. '/lua/ge/extensions/?.lua;' .. MOD .. '/lua/vehicle/?.lua;' .. GAME .. '?.lua;?.lua;' .. package.path
table.clear = require('table.clear'); nop = function() end; log = nop
dofile(GAME .. 'mathlib.lua')
local real = require; function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path, Tactics, Road, Fleet = require('policecommand/lib/pathframe'), require('policecommand/lib/tactics'), require('policecommand/lib/roadline'), require('policecommand/lib/fleet')
local Net, Driver = require('policecommand/lib/roadnet'), require('extensions/policecommand/driverCore')
local W = dofile('dev_tests/world_' .. (os.getenv('WORLD') or 'east') .. '.lua')
local sin, cos, atan2, sqrt, abs, min, max, floor = math.sin, math.cos, math.atan2, math.sqrt, math.abs, math.min, math.max, math.floor
local function clamp(v, a, b) return max(a, min(b, v)) end
local MU, CARS, TIER, LOG, DT = tonumber(os.getenv('MU') or 1.12), tonumber(os.getenv('CARS') or 3), tonumber(os.getenv('TIER') or 2), os.getenv('LOG'), 1 / tonumber(os.getenv('FPS') or 50)
local RAW = tonumber(os.getenv('RAW') or 1.7) -- what the game says the tyres hold; about 1.1 is what police cars report on asphalt
WILD = {t = 0, sum = 0, deep = 0} -- off the road at more than 50 km/h: s, how far out times how fast, s more than 6 m out
math.randomseed(tonumber(os.getenv('SEED') or 1)); ABLE = {0, 0, 0}

local graph, pos, radius, grid = {}, {}, {}, {}
for i, n in ipairs(W.nodes) do pos[i] = {x = n[1], y = n[2], z = n[3]}; radius[i] = n[4]; graph[i] = {} end
for _, e in ipairs(W.edges) do
  local d = {inNode = e[1], oneWay = e[3], drivability = e[4]}; graph[e[1]][e[2]], graph[e[2]][e[1]] = d, d
  local p, q = pos[e[1]], pos[e[2]]
  for i = floor(min(p.x, q.x) / 50) - 1, floor(max(p.x, q.x) / 50) + 1 do for j = floor(min(p.y, q.y) / 50) - 1, floor(max(p.y, q.y) / 50) + 1 do
    local k = i * 10000 + j; grid[k] = grid[k] or {}; table.insert(grid[k], e) end end
end
local function closest(x, y)
  local best, a, b, over = 1e9, nil, nil, 1e9
  for _, e in ipairs(grid[floor(x / 50) * 10000 + floor(y / 50)] or {}) do
    local p, q = pos[e[1]], pos[e[2]]; local ex, ey = q.x - p.x, q.y - p.y; local L = max(1e-6, ex * ex + ey * ey); local t = clamp(((x - p.x) * ex + (y - p.y) * ey) / L, 0, 1)
    local d = sqrt((p.x + ex * t - x) ^ 2 + (p.y + ey * t - y) ^ 2)
    if d < best then best, a, b = d, e[1], e[2] end
    over = min(over, d - radius[e[1]] - (radius[e[2]] - radius[e[1]]) * t)
  end
  return a, b, best, over -- over: metres past the edge of the widest thing it could be on
end
local function route(x, y, dx, dy, len) local n1, n2, d = closest(x, y); if not n1 or d > 30 then return end
  local nodes, points, length, ends = Road.build(graph, pos, n1, n2, dx, dy, len, nil, radius); return {nodes = nodes, points = points, length = length, radius = radius[nodes[1]], ends = ends} end

-- every car has its own copy of pursuit.lua, as in the game
local file = MOD .. '/lua/vehicle/extensions/policecommand/pursuit.lua'
local function pedals(c)
  local env = setmetatable({}, {__index = _G})
  env.powertrain = {getDevicesByCategory = function() return {c.engine} end}
  env.obj = {calcBeamStats = function() return {total_weight = 2000} end}
  env.wheels = {wheels = c.wheels}
  env.thrusters = {applyAccel = function(a) c.fx, c.fy, c.fz = c.fx + a.x, c.fy + a.y, c.fz + a.z end}
  local f = assert(loadfile(file)); setfenv(f, env); return f()
end
local function newCar(i, x, y, h, v)
  local c = {no = i, x = x, y = y, h = h, vf = v, vr = 0, r = 0, st = 0, thr = 0, brk = 0, drv = Driver.new(), fx = 0, fy = 0, fz = 0, wheels = {}, engine = {maxPower = 340, outputTorqueState = 1, maxTorqueRating = 500}, name = 'Alpha ' .. i, mu = MU * (1.06 - 0.06 * i)}
  for k = 0, 3 do c.wheels[k] = {isPropulsed = true, wheelSpeed = v} end
  local kind = os.getenv('KIND') or i == 3 and 'interceptor' or 'highway'; if os.getenv('RATIO') then c.engine.maxPower = Fleet.KINDS[kind].hp / Fleet.KINDS[kind].kg * 2000 end
  c.P = pedals(c); c.P.reset(); c.P.setup(Fleet.tune(kind, TIER, tonumber(os.getenv('RATIO') or 344 / 1.55), 2)) -- RATIO = hp per tonne of the suspect, KIND = all police cars are of this kind
  return c
end
local LF, LR = 1.35, 1.45
-- 1 a coupe, 2 a supercar, 3 a sedan: a sharp car answers twice as fast as a heavy one. LATE: frames until what they do arrives
local KINDS = {{iz = 1.6, lock = 0.65, stiff = 14, lag = 0.04}, {iz = 1.35, lock = 0.7, stiff = 18, lag = 0.03}, {iz = 1.9, lock = 0.6, stiff = 11, lag = 0.05}}
local HOLD = tonumber(os.getenv('HOLD') or 99) -- how many times its factory torque the clutch holds: 1.4 is what a tuned engine got to the wheels with the old clutch
local LATE = tonumber(os.getenv('LATE') or 2)
local function tyre(a, stiff) return sin(1.35 * math.atan(stiff * a)) end
local FRONT, REAR = tonumber(os.getenv('FRONT') or 0.94), 1.04 -- like most road cars it pushes straight on before the back comes round
local free = function(_, _, d) return d end
local function step(c, cmd)
  local dx, dy = sin(c.h), cos(c.h)
  local e = c.e or {}; c.e = e
  e.x, e.y, e.dx, e.dy, e.speed, e.side, e.width, e.length, e.nx, e.ny, e.nz, e.level = c.x + dx * 2.4, c.y + dy * 2.4, dx, dy, c.vf, c.vr, 1.9, 4.9, dx, dy, 0, true
  e.rawGrip = RAW; e.grip = c.P.grip(RAW, c.vf); if c.vf > 12 then ABLE[1], ABLE[2], ABLE[3] = ABLE[1] + DT, ABLE[2] + DT * c.P.state().able, ABLE[3] + (c.P.state().able < 0.72 and DT or 0) end
  local how, a, b, want = Driver.step(c.drv, e, cmd, free, DT, function() end)
  local steer, thr, brk = 0, 0, 0
  if how == 'pedals' then steer, thr, brk = a, max(0, b), max(0, -b) else steer, thr, brk = c.P.follow(e, a, b, want, DT); c.given = want end
  c.fx, c.fy, c.fz = 0, 0, 0; c.P.push(e, how == 'go' and want or nil, steer, DT)
  if c.P.kick and how == 'go' and want > c.vf + 3 and abs(steer) < 0.25 then c.P.kick(e, want, DT) end
  c.steer = steer
  local K = KINDS[(c.no - 1) % 3 + 1]; local IZ, LOCK = K.iz, K.lock
  c.queue = c.queue or {}; c.queue[#c.queue + 1] = {steer, thr, brk}
  if #c.queue > LATE then local q = table.remove(c.queue, 1); steer, thr, brk = q[1], q[2], q[3] end
  c.st = c.st + clamp(steer - c.st, -4 * DT, 4 * DT); c.thr = c.thr + (thr - c.thr) * min(1, DT / 0.15); c.brk = c.brk + (brk - c.brk) * min(1, DT / 0.08)
  local pf, pr = c.fx * dx + c.fy * dy, c.fx * dy - c.fy * dx -- pushes from outside, forward and right
  local H = DT / 5
  for _ = 1, 5 do
    c.d = (c.d or 0) + (c.st * LOCK - (c.d or 0)) * min(1, H / K.lag)
    local v = max(1, c.vf); local n = 9.81 - c.fz
    local ax = c.thr * min(9, min(HOLD, c.engine.outputTorqueState) * c.engine.maxPower * 735 * 0.85 / 2000 / max(v, 9)) - c.brk * 1.05 * c.mu * n * (c.vf > 0 and 1 or 0)
    ax = clamp(ax, -c.mu * n, c.mu * n)
    local moved = ax * 0.55 / (LF + LR)
    local nf, nr = n * LR / (LF + LR) - moved, n * LF / (LF + LR) + moved
    local back = c.brk > 0.05 and 0.62 or 1.03 -- the front brakes do most of the work, all wheels pull
    local keepF, keepR = sqrt(max(0.06, 1 - min(1, (ax * (2 - back) / (c.mu * n)) ^ 2) * 0.94)), sqrt(max(0.06, 1 - min(1, (ax * back / (c.mu * n)) ^ 2) * 0.94))
    local af, ar = c.d - atan2(c.vr + LF * c.r, v), -atan2(c.vr - LR * c.r, v)
    local ff, fr = c.mu * FRONT * nf * tyre(af, K.stiff) * keepF, c.mu * REAR * nr * tyre(ar, K.stiff) * keepR
    c.ay = ff + fr + pr
    c.r = c.r + (ff * LF - fr * LR) / IZ * H
    c.vr = c.vr + (c.ay - c.vf * c.r) * H
    c.vf = max(0, c.vf + (ax + pf - 0.00045 * c.vf ^ 2 - 0.1 + c.vr * c.r - (abs(ff) * abs(sin(c.d))) ) * H)
    c.h = c.h + c.r * H
    local sx, sy = sin(c.h), cos(c.h)
    c.x, c.y = c.x + (sx * c.vf + sy * c.vr) * H, c.y + (sy * c.vf - sx * c.vr) * H
  end
  for k = 0, 3 do c.wheels[k].wheelSpeed = c.vf end
end

TRACE = os.getenv('TRACE') and {} or nil; if TRACE then for v in os.getenv('TRACE'):gmatch('[%d.]+') do TRACE[#TRACE + 1] = tonumber(v) end end
WHYS = {}
TAPS = {n = 0, lost = 0, by = {}, close = 0, behind = 0} -- needless braking close behind a suspect that does not slow down (env TAP=1)
local function tap(c, u, v, t)
  c.vs = c.vs or {}; c.vs[floor(t * 50) % 60] = v
  local was = c.vs[(floor(t * 50) + 1) % 60] or v
  if u.s < -5 and u.s > -60 and v > 12 and v > was - 1.5 then
    TAPS.close = TAPS.close + DT; TAPS.behind = TAPS.behind + max(0, v - c.vf) * DT
    local on = u.wantSpeed < c.vf - 1.5 and u.wantSpeed < v - 1.5
    if on then local k = (u.limit or 'none'):gsub('%a+ %d+', 'N') .. ' / ' .. (u.text or '-'):gsub('%a+ %d+', 'N'):gsub('left', 'x'):gsub('right', 'x'); local b = TAPS.by[k] or {0, 0}; TAPS.by[k] = b; b[2] = b[2] + DT; if not c.tap then b[1] = b[1] + 1; TAPS.n = TAPS.n + 1 end end
    c.tap = on
  else c.tap = nil end
end
local all = {out = 0, hard = 0, time = 0, near = 0, far = 0, spin = 0, gap = 0, fast = 0, late = 0}
local only = tonumber(arg[1])
for di, d in ipairs(W.drives) do if not only or only == di then
  math.randomseed(tonumber(os.getenv('SEED') or 1))
  local s = {out = 0, hard = 0, time = 0, near = 0, far = 0, spin = 0, gap = 0, fast = 0, late = 0}
  local T, team = Path.newTracker(), Tactics.new(TIER >= 3 and 3 or 2)
  local net = Net.newNet(graph, pos, function(x, y, _, reach) local a, b, o = closest(x, y); if a and o < (reach or 60) then return a, b end end, radius)
  local k, t, cars, units, road, roadIn = 1, 0, {}, {}, nil, 0
  local function at(time) while k < #d - 1 and d[k + 1][1] < time do k = k + 1 end
    local a, b = d[k], d[k + 1]; local f = clamp((time - a[1]) / max(0.01, b[1] - a[1]), 0, 1); local g, z = d[max(1, k - 1)], d[min(#d, k + 2)]; local w = max(0.01, z[1] - g[1])
    return a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f, (z[2] - g[2]) / w, (z[3] - g[3]) / w, sqrt((b[2] - a[2]) ^ 2 + (b[3] - a[3]) ^ 2) end
  local px, py, hx, hy = nil, nil, 0, 1
  t = d[1][1]
  local stop = d[#d][1] - 1
  local CIV, civ, civIn, flip = tonumber(os.getenv('CIV') or 0), {}, 0, 1
  s.civ, s.civHard = 0, 0
  local function civilians()
    civIn = civIn - DT
    if civIn <= 0 and #civ < (tonumber(os.getenv('MANY') or 4)) then
      civIn = 3
      local i, x0, y0 = k, d[k][2], d[k][3]
      while i < #d - 3 and (d[i][2] - x0) ^ 2 + (d[i][3] - y0) ^ 2 < 130 * 130 and d[i][1] < t + 12 do i = i + 1 end
      flip = -flip
      if d[i][1] > t + 1.5 then civ[#civ + 1] = {i = i, f = 0, way = flip, v = flip > 0 and 15 or 13, hit = {}, length = 4.6} end
    end
    for n = #civ, 1, -1 do local c = civ[n]
      local near = false -- they pull over for what comes at them, like in traffic.lua
      if c.x then for i = 0, #cars do local o = cars[i] or {x = px, y = py} if (o.x - c.x) ^ 2 + (o.y - c.y) ^ 2 < 130 * 130 then near = true end end end
      c.heard = near and (c.heard or 0) + DT or 0; near = c.heard > 0.55
      c.side = clamp((c.side or 1.9) + (near and 1.6 or -1) * DT, 1.9, 3.4)
      c.v = clamp(c.v + (near and -4 or 2) * DT, near and 0.5 or 4, c.way > 0 and 15 or 13)
      local go, gone = c.v * DT, false
      while true do
        local a, b = d[c.i], d[c.i + 1]
        if not a or not b then gone = true break end
        local len = sqrt((b[2] - a[2]) ^ 2 + (b[3] - a[3]) ^ 2)
        if len > 60 then gone = true break end
        local left = c.way > 0 and len - c.f or c.f
        if go <= left then c.f = c.f + go * c.way
          if len > 0.05 then local ex, ey = (b[2] - a[2]) / len, (b[3] - a[3]) / len; c.dx, c.dy = ex * c.way, ey * c.way
            local x, y = a[2] + ex * c.f, a[3] + ey * c.f
            local n1, n2, _, over = closest(x, y) -- in its own lane of the real road, not beside your line
            if n1 and over < 1 then
              local p, q = pos[n1], pos[n2]; local ux, uy = q.x - p.x, q.y - p.y; local L = max(0.1, sqrt(ux * ux + uy * uy)); ux, uy = ux / L, uy / L
              local w = clamp((x - p.x) * ux + (y - p.y) * uy, 0, L); local r = radius[n1] + (radius[n2] - radius[n1]) * w / L
              if ux * c.dx + uy * c.dy < 0 then ux, uy = -ux, -uy end
              local out = r * 0.5 + (c.side - 1.9) / 1.5 * max(0, r * 0.5 - 0.7)
              local bx, by = p.x + (q.x - p.x) / L * w + uy * out, p.y + (q.y - p.y) / L * w - ux * out
              c.x, c.y = c.x and c.x + clamp(bx - c.x, -1, 1) or bx, c.y and c.y + clamp(by - c.y, -1, 1) or by
              c.dx, c.dy, c.speed = ux, uy, c.v
            elseif not c.x then gone = true break end
          end
          break end
        go = go - left; c.i = c.i + c.way
        local a2, b2 = d[c.i], d[c.i + 1]; if not a2 or not b2 then gone = true break end
        c.f = c.way > 0 and 0 or sqrt((b2[2] - a2[2]) ^ 2 + (b2[3] - a2[3]) ^ 2)
      end
      if gone or c.x and (c.x - px) ^ 2 + (c.y - py) ^ 2 > 260 * 260 then table.remove(civ, n) end
    end
    for n = #civ, 1, -1 do if not civ[n].x or not civ[n].speed then table.remove(civ, n) end end
    team.civilians = CIV == 2 and civ or nil
  end
  local function put(i, back) -- on the way it came
    local px2, py2, _, dx, dy = T:pointAt(-back, 0); local n, _, _, over = closest(px2, py2)
    if cars[i] and (not n or over > -0.5) then cars[i].wait = 1 return end -- no road there: again in a second
    local c = newCar(i, px2, py2, atan2(dx, dy), min(38, max(8, T.speed)))
    cars[i] = c; local u = Tactics.newUnit(i, c.name, 4.9, 1.9); u.seat, u.officer = i, units[i] and units[i].officer; units[i] = u; c.u = u end
  while t < stop do
    t = t + DT
    local x, y, vx, vy, jump = at(t); local v = sqrt(vx * vx + vy * vy)
    if v > 1.5 then hx, hy = vx / v, vy / v end
    if jump > 40 or not px then T = Path.newTracker(); road = nil; roadIn = 0; cars = {} end
    px, py = x, y
    roadIn = roadIn - DT; if roadIn <= 0 then roadIn = 0.5; road = route(x, y, hx, hy, MOD:find('pc_final') and 320 or 640) end
    T:setRoad(road and road.points, road and road.radius, road and road.ends)
    TURN, OWED = (TURN or 0) + 1, (OWED or 0) + DT -- LAZY=1: as boxTest.lua does it, every second frame when nobody is close
    local thinks = true
    if os.getenv('LAZY') and v > 8.3 and not team.boxIn then thinks = TURN % 2 == 0 or not cars[1] for _, u in ipairs(units) do if u.strike or not u.aimX or u.x and (u.x - x) ^ 2 + (u.y - y) ^ 2 < 625 then thinks = true end end end
    T.rests = not thinks and os.getenv('LAZY') ~= 'team'; if os.getenv('LAZY') == 'way' then thinks = true end T:update(x, y, 0, hx, hy, v, DT)
    if not cars[1] then for i = 1, CARS do put(i, 10 + 12 * i) end end
    if CIV > 0 then civilians() end
    local list = {}
    for i, u in ipairs(units) do local c = cars[i]; u.x, u.y, u.z, u.dx, u.dy, u.speed, u.grip, u.doing = c.x, c.y, 0, sin(c.h), cos(c.h), c.vf, c.e and c.e.grip or 1.2, c.drv.doing
      u.tele = {given = c.given}
      local n1, n2, off, over = closest(c.x, c.y); local wx, wy = T:pointAt(u.s or 0, 0); local _, _, _, his = closest(wx, wy); c.his = his or 99; u.offRoad = n1 and over > 1 and c.his < 1; c.over = n1 and (c.his < 0.5 and over or min(over, abs(u.l or 0) - 5)) or 99
      if n1 then local a, b = pos[n1], pos[n2]; local ex, ey = b.x - a.x, b.y - a.y; local L = max(0.1, sqrt(ex * ex + ey * ey)); ex, ey = ex / L, ey / L; if ex * u.dx + ey * u.dy < 0 then ex, ey = -ex, -ey end
        local q = clamp((c.x - a.x) * (b.x - a.x) / L / L + (c.y - a.y) * (b.y - a.y) / L / L, 0, 1); u.road = {a.x + (b.x - a.x) * q, a.y + (b.y - a.y) * q, ex, ey, radius[n1], radius[n1], 1, 1} end
      list[i] = u end
    local off = T.roadOffset or 0; local half = road and road.radius or 5
    local sus = {x = x, y = y, z = 0, dx = hx, dy = hy, vx = vx, vy = vy, speed = v, length = 4.6, width = 1.9, slide = 0}
    if thinks then team:update(T, list, sus, {roomLeft = half + 0.3 + off, roomRight = half + 0.3 - off, grip = 1.3, offRoad = T.wayOff, lane = 1, heat = TIER, fury = 1, gripAt = function() return 1.7 end}, OWED) OWED = 0 end
    team.caught = false; team.arrest.meter = 0
    for i, c in ipairs(cars) do local u = c.u
      if c.wait then c.wait = c.wait - DT; c.vf, c.vr, c.r = 0, 0, 0; if c.wait <= 0 then c.wait = nil; put(i, 110 + 14 * i) end goto next end
      do step(c, {x = u.aimX, y = u.aimY, speed = u.wantSpeed, push = u.push, cars = CIV > 0 and u.cars or {}, path = u.path, road = u.road})
      local away = sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2)
      for _, o in ipairs(civ) do local rx, ry = o.x - c.x, o.y - c.y
        if not o.hit[i] and c.vf > 5 and rx * rx + ry * ry < 40 then local fx, fy = sin(c.h), cos(c.h)
          if abs(rx * fx + ry * fy) < 4.7 and abs(rx * fy - ry * fx) < 1.85 then o.hit[i] = true; s.civ = s.civ + 1
            if LOG then local _, _, _, ov = closest(c.x, c.y); print(string.format('  CIV %s t %.1f %s cop %.0f km/h want %.0f given %.0f civ %.0f  edge %.1f civ side %.1f  along %.1f aside %.1f in list %d [%s|%s]', c.name, t, o.way > 0 and 'same' or 'oncoming', c.vf * 3.6, (u.wantSpeed or 0) * 3.6, (c.given or 0) * 3.6, o.v * 3.6, ov, o.side, rx * fx + ry * fy, rx * fy - ry * fx, #(u.cars or {}) / 6, u.text or '', c.drv.doing or '')) end
            if sqrt((fx * c.vf - o.dx * o.v) ^ 2 + (fy * c.vf - o.dy * o.v) ^ 2) > 10 then s.civHard = s.civHard + 1 end end end end
      s.time = s.time + DT; s.gap = s.gap + min(400, away) * DT; if away < 40 then s.near = s.near + DT end
      if c.vf > 25 then s.fast = s.fast + DT end
      if c.over > 1.2 and not T.wayOff and T.onRoad and c.vf > 14 then WILD.t, WILD.sum = WILD.t + DT, WILD.sum + (c.over - 1.2) * c.vf * DT; if c.over > 6 then WILD.deep = WILD.deep + DT end end
      if c.over > 1.2 and not T.wayOff and not c.off and c.vf > 14 and T.onRoad then c.off = true; s.out = s.out + 1; if c.vf > 22 then s.hard = s.hard + 1 end
        if LOG then print(string.format('  %s OFF t %.1f at %.0f %.0f  %.0f km/h given %.0f want %.0f  s %.0f l %.1f  ay %.1f of %.1f steer %.2f slide %.2f  you %.0f [%s|%s]', c.name, t, c.x, c.y, c.vf * 3.6, (c.given or 0) * 3.6, u.wantSpeed * 3.6, u.s, u.l, c.ay or 0, c.mu * (9.81 - c.fz), c.steer, atan2(c.vr, max(1, c.vf)), v * 3.6, u.text, u.limit or '-')) end
      elseif c.over < 0.2 then c.off = false end
      if abs(atan2(c.vr, max(3, c.vf))) > 0.6 and c.vf > 5 and not c.spun then c.spun = true; s.spin = s.spin + 1 elseif abs(c.vr) < 0.5 then c.spun = false end
      if os.getenv('TAP') then tap(c, u, v, t) end
      if os.getenv('WHY') and i == 1 then local key = (T.endS and u.s < T.endS and T.endS - u.s < 260 and 'END ' .. T.ends.why or u.limit or 'free'); local w = WHYS[key] or {0, 0, 0}; WHYS[key] = w; w[1], w[2], w[3] = w[1] + DT, w[2] + (v - c.vf) * DT, w[3] + max(0, v - c.vf) * DT end
      if TRACE and TRACE[1] == i and t > TRACE[2] and t < TRACE[3] and floor(t * 50) % 10 == 0 then print(string.format('  %.1f v %.0f given %.0f want %.0f s %.0f l %.1f line %.1f over %.1f ay %.1f steer %.2f brk %.2f slide %.2f [%s|%s]', t, c.vf * 3.6, (c.given or 0) * 3.6, u.wantSpeed * 3.6, u.s, u.l, u.lineL or 0, c.over, c.ay or 0, c.steer, c.brk, atan2(c.vr, max(1, c.vf)), u.text, u.limit or '-')) end
      if away > 380 or c.over > 9 or (c.vf < 2 and v > 12 and (c.slow or 0) > 4) then s.far = s.far + (away > 380 and 1 or 0); s.late = s.late + 1; put(i, 110 + 14 * i) end
      c.slow = c.vf < 2 and (c.slow or 0) + DT or 0 end
      ::next::
    end
  end
  print(string.format('%d %-18s %4.0f s  off the road %3d (fast %3d)  spins %d  lost %d of %d  within 40 m %2.0f %%  gap %.0f m', di, d.name:sub(-15), s.time / CARS, s.out, s.hard, s.spin, s.far, s.late, 100 * s.near / s.time, s.gap / s.time))
  if CIV > 0 then print(string.format('  civilians hit by police: %d, hard %d, in %.0f min of police driving', s.civ, s.civHard, s.time / 60)) end
  for n, q in pairs(s) do all[n] = (all[n] or 0) + q end
end end
print(string.format('ABLE mean %.2f, below 0.72 for %.0f %%', ABLE[2] / max(0.01, ABLE[1]), 100 * ABLE[3] / max(0.01, ABLE[1])))
print(string.format('ALL  off the road %.1f a minute at speed (fast ones %.1f)   spins %.2f   within 40 m %.0f %%   gap %.0f m   lost %d replaced %d', all.out / all.fast * 60, all.hard / all.fast * 60, all.spin / all.time * 60, 100 * all.near / all.time, all.gap / all.time, all.far, all.late))

if os.getenv('TAP') then
  print(string.format('TAPS %.1f a minute close behind, loses %.2f m/s on average, close for %.0f s', TAPS.n / max(0.1, TAPS.close / 60), TAPS.behind / max(1, TAPS.close), TAPS.close))
  local l = {}; for k, b in pairs(TAPS.by) do l[#l + 1] = {b[2], b[1], k} end; table.sort(l, function(a, b) return a[1] > b[1] end)
  for i = 1, min(12, #l) do print(string.format('   %5.1f s %4d x  %s', l[i][1], l[i][2], l[i][3])) end
end
for k, w in pairs(WHYS) do print(string.format('  %-28s %5.0f s  loses %6.0f m (net %.0f)', k, w[1], w[3], w[2])) end
print(string.format('WILD off at speed %.1f s, weight %.0f, more than 6 m out %.1f s', WILD.t, WILD.sum, WILD.deep))
