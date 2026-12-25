-- Offline chase: the real tactics and in-car driver against scripted escaping drivers.
-- Cars can touch, spin and hit poles. It is a rough stand-in for BeamNG physics: good for finding bad decisions,
-- not for tuning the exact feel. Usage: chase_sim.lua [suspect name] [seed]   (with a name it prints the story)
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/ge/extensions/?.lua;' .. (os.getenv('DRIVER') or MOD) .. '/lua/vehicle/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path = require('policecommand/lib/pathframe')
local Tactics = require('policecommand/lib/tactics')
local Driver = require('extensions/policecommand/driverCore')
local clamp = function(v, a, b) return math.max(a, math.min(b, v)) end
local sin, cos = math.sin, math.cos
local HALF = 4.5 -- road half width
LOG = os.getenv('LOG')
local GENTLE, BLIND = false, false
for _, a in ipairs(arg) do if a == 'gentle' then GENTLE = true elseif a == 'blind' then BLIND = true end end

local road, poles = {}, {}
do
  local x, y, h = 0, -150, 0
  local function go(len, r) for _ = 1, len / 10 do h = h + (r and 10 / r or 0) x, y = x - sin(h) * 10, y + cos(h) * 10 road[#road + 1] = {x, y, 0} end end
  road[1] = {x, y, 0}; go(500)
  for i = 1, 40 do go(80 + 40 * (i % 3), (i % 2 == 0 and 1 or -1) * (45 + 25 * (i % 4)) * (GENTLE and 3 or 1)) go(100 + 60 * (i % 3)) end
  for i = 2, #road - 1, 2 do
    local a, b = road[i], road[i + 1]; local dx, dy = (b[1] - a[1]) / 10, (b[2] - a[2]) / 10
    for _, l in ipairs({-6.2, 6.2}) do poles[#poles + 1] = {a[1] + dy * l, a[2] - dx * l} end
  end
end
local reversedRoad = {}; for i = #road, 1, -1 do reversedRoad[#reversedRoad + 1] = road[i] end

local function newCar(x, y) return {x = x, y = y, h = 0, vx = 0, vy = 0, yaw = 0, steer = 0, thr = 0, brk = 0, length = 5, width = 1.95, drv = Driver.new(), hits = 0, worst = 0, sinceHit = 9} end
local function nose(c) return -sin(c.h), cos(c.h) end

local function rayFor(c, near)
  return function(side, angle, dist, back)
    local dx, dy = nose(c); if back then dx, dy = -dx, -dy end
    local ox, oy = c.x + dx * 2.5 + dy * side, c.y + dy * 2.5 - dx * side
    local rx, ry = dx * cos(angle) + dy * sin(angle), dy * cos(angle) - dx * sin(angle)
    if BLIND then return dist end
    local best = dist
    for _, p in ipairs(near) do
      local px, py = p[1] - ox, p[2] - oy; local along = px * rx + py * ry
      if along > 0 and along < best and math.abs(px * ry - py * rx) < 0.15 then best = along end
    end
    return best
  end
end

local function pieceFor(near) return function(ax, ay, bx, by) -- how far from a to b before a pole is in the way
  local rx, ry = bx - ax, by - ay; local len = math.max(0.01, math.sqrt(rx * rx + ry * ry)); rx, ry = rx / len, ry / len; local best
  for _, p in ipairs(near) do local px, py = p[1] - ax, p[2] - ay; local along = px * rx + py * ry
    if along > 0 and along < (best or len) and math.abs(px * ry - py * rx) < 0.15 then best = along end end
  return best end end

local function drive(c, cmd, dt)
  local near = {}; for _, p in ipairs(poles) do if math.abs(p[1] - c.x) < 55 and math.abs(p[2] - c.y) < 55 then near[#near + 1] = p end end
  c.near = near
  local dx, dy = nose(c); local vf, vr = c.vx * dx + c.vy * dy, c.vx * dy - c.vy * dx
  local mode, a, b, want = Driver.step(c.drv, {x = c.x + dx * 2.5, y = c.y + dy * 2.5, dx = dx, dy = dy, speed = vf, width = c.width, length = 5, grip = 0.85}, cmd, rayFor(c, near), dt, pieceFor(near))
  local steer, thr, brk, back = 0, 0, 0, 0
  if mode == 'pedals' then steer = a; if b >= 0 then thr = b elseif vf > 0.3 then brk = -b else back = -b end; if want > 0.5 then brk = 0.5 end
  elseif mode == 'reverse' then steer = a; if vf > 0.3 then brk = b else back = b end
  else
    local tx, ty = a - c.x - dx * 2.5, b - c.y - dy * 2.5; local len = math.sqrt(tx * tx + ty * ty) + 1e-9
    steer = clamp(math.asin(clamp((tx * dy - ty * dx) / len, -1, 1)), -1, 1); thr, brk = clamp(want - vf, 0, 1), clamp(vf - want, 0, 1)
  end
  c.steer = c.steer + clamp(steer - c.steer, -3 * dt, 3 * dt); c.thr = c.thr + (thr - c.thr) * math.min(1, dt / 0.25); c.brk = c.brk + (brk - c.brk) * math.min(1, dt / 0.1)
  local grip = math.abs(vr) > 2.5 and 0.3 or 1
  local yaw = clamp(vf / 2.9 * math.tan(c.steer * 0.6) / (1 + 0.0015 * vf * vf), -8.3 / math.max(math.abs(vf), 1), 8.3 / math.max(math.abs(vf), 1))
  c.yaw = c.yaw + (yaw - c.yaw) * math.min(1, dt / 0.15 * grip); c.h = c.h - c.yaw * dt
  dx, dy = nose(c); vf, vr = c.vx * dx + c.vy * dy, c.vx * dy - c.vy * dx
  local f = c.thr * math.min(c.power or 5, 26 * (c.power or 5) / math.max(vf, 1)) - 0.0005 * vf * math.abs(vf) - back * 3
  vf = vf + f * dt; local slow = (c.brk * 8 + 0.15) * dt; vf = math.abs(vf) < slow and 0 or vf - (vf > 0 and slow or -slow)
  local hold = 8.3 * (grip < 1 and 0.65 or 1) * dt; vr = vr - clamp(vr, -hold, hold)
  c.vx, c.vy = dx * vf + dy * vr, dy * vf - dx * vr; c.v = vf
end

local OFF = {-1.55, 0, 1.55}
local function collide(cars, dt)
  for _, c in ipairs(cars) do c.sinceHit = c.sinceHit + dt; c.x, c.y = c.x + c.vx * dt, c.y + c.vy * dt end
  for i, a in ipairs(cars) do
    local ax, ay = nose(a)
    for j = i + 1, #cars do local b = cars[j]
      if math.abs(a.x - b.x) < 6 and math.abs(a.y - b.y) < 6 then local bx, by = nose(b)
        for _, oa in ipairs(OFF) do for _, ob in ipairs(OFF) do
          local nx, ny = b.x + bx * ob - a.x - ax * oa, b.y + by * ob - a.y - ay * oa; local d = math.sqrt(nx * nx + ny * ny)
          if d < 1.95 and d > 0.01 then nx, ny = nx / d, ny / d; local p = (1.95 - d) * 0.25
            a.x, a.y, b.x, b.y = a.x - nx * p, a.y - ny * p, b.x + nx * p, b.y + ny * p
            local vn = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny
            if vn < 0 then local J = -vn * 0.5; if J > 0.7 then a.sinceCar, b.sinceCar = 0, 0 end
              a.vx, a.vy, b.vx, b.vy = a.vx - nx * J, a.vy - ny * J, b.vx + nx * J, b.vy + ny * J
              a.yaw = a.yaw + (ax * oa * ny - ay * oa * nx) * J / 2; b.yaw = b.yaw - (bx * ob * ny - by * ob * nx) * J / 2
              if J > 2 and a.unit and b.unit and a.sinceHit > 1 then a.crash = (a.crash or 0) + 1; a.sinceHit = 0; if LOG and a.u and b.u then local p, q = a.u, b.u; if p.s > q.s then p, q = q, p end; print(string.format('      CRASH %s: back s %.0f l %.1f line %.1f v %.0f>%.0f [%s] | front s %.0f l %.1f line %.1f v %.0f>%.0f [%s]', PLAY, p.s, p.l, p.lineL, p.speed * 3.6, p.wantSpeed * 3.6, p.text, q.s, q.l, q.lineL, q.speed * 3.6, q.wantSpeed * 3.6, q.text)) end end
            end end end end end end
    for _, p in ipairs(a.near) do for _, o in ipairs(OFF) do
      local nx, ny = a.x + ax * o - p[1], a.y + ay * o - p[2]; local d = math.sqrt(nx * nx + ny * ny)
      if d < 1.12 then nx, ny = nx / d, ny / d; a.x, a.y = a.x + nx * (1.12 - d), a.y + ny * (1.12 - d)
        local vn = a.vx * nx + a.vy * ny
        if vn < 0 then a.vx, a.vy = a.vx - nx * vn, a.vy - ny * vn; if vn < -2 and a.sinceHit > 1 then a.hits = a.hits + 1; a.sinceHit = 0; if (STORY or LOG) and a.unit then local u = a.u print(string.format('      POLE unit %d at %.0f km/h, s %.0f l %.1f line %.1f, want %.0f, sideslip %.1f, touched a car %.1f s ago | %s [%s]', u.id, a.v * 3.6, u.s, u.l, u.lineL, u.wantSpeed * 3.6, a.vx * ay - a.vy * ax, a.sinceCar or 99, u.text, a.drv.doing)) end end; a.worst = math.max(a.worst, -vn) end
      end end end
  end
end

-- escaping drivers: return direction along the road, wanted speed, sideways offset, how far ahead they aim
local agents = {
  steady = function(t) return 1, 22, 2.2, 14 end,
  weaver = function(t) return 1, (t % 14 > 12.5) and 8 or 26, 2.8 * sin(t * 0.8), 14 end,
  ['corner cutter'] = function(t) return 1, 24, 0, 45 end,
  ['stop and go'] = function(t) return 1, (t % 24 > 17) and 0 or 26, (t % 48 > 24) and -2 or 2, 14 end,
  reverser = function(t) return (t % 60 > 30) and -1 or 1, (t % 30 > 27) and 0 or 22, 2, 14 end,
  fast = function(t) return 1, 38, 0, 24 end,
}
local names = {'steady', 'weaver', 'corner cutter', 'stop and go', 'reverser', 'fast'}

local function run(name, seed, level, duration, story, opt)
  math.randomseed(seed); opt = opt or {}
  local dt, agent = 1 / 50, agents[name]
  local sus = newCar(2.2, 0); sus.power = opt.power or 4.2
  local cars, units, team, T = {sus}, {}, Tactics.new(level), Path.newTracker()
  for i, p in ipairs({{-1.5, -13}, {2.2, -13}, {-1.5, -24}}) do
    local c = newCar(p[1], p[2]); c.unit = true; c.drv.phase = i * 0.3; cars[i + 1] = c
    units[i] = Tactics.newUnit(i, 'Unit ' .. i, c.length, c.width)
  end
  local r = {frozen = 0, pinned = 0, best = 0, contained = 0, far = 0}
  local ri, dirNow, seen, frozen, held = 16, 1, 0, {0, 0, 0}, 0
  for step = 1, duration / dt do
    local t = step * dt
    local way, speed, off, ahead = agent(t)
    local line = way > 0 and road or reversedRoad
    if way ~= dirNow then dirNow = way; ri = #road - ri end
    local dx, dy = nose(sus)
    local bestD = 1e9; for k = math.max(1, ri - 6), math.min(#line, ri + 8) do local d = (line[k][1] - sus.x) ^ 2 + (line[k][2] - sus.y) ^ 2 if d < bestD then bestD, ri = d, k end end
    local k = math.min(#line - 1, ri + math.floor(ahead / 10)); local a, b = line[k], line[k + 1]; local ex, ey = (b[1] - a[1]) / 10, (b[2] - a[2]) / 10
    if k >= #line - 1 then break end
    drive(sus, {x = a[1] + ey * off + ex * 4, y = a[2] - ex * off + ey * 4, speed = math.min(speed, T.started and T:cornerSpeed(0, sus.v or 0, 0.865) or speed), push = speed == 0}, dt)
    -- what boxTest.lua feeds the team
    local v = math.sqrt(sus.vx ^ 2 + sus.vy ^ 2); dx, dy = nose(sus)
    local tx, ty = dx, dy; if v > 3 then tx, ty = sus.vx / v, sus.vy / v end
    T:setRoad((tx * ex + ty * ey) * 1 >= 0 and line or (way > 0 and reversedRoad or road)); T:update(sus.x, sus.y, 0, tx, ty, v, dt)
    local o = T.roadOffset; local env = {roomLeft = o and HALF + 1 + o or 5, roomRight = o and HALF + 1 - o or 5, offRoad = o and math.abs(o) > HALF + 1 or false, grip = 0.85}
    local S = {x = sus.x, y = sus.y, dx = dx, dy = dy, length = 5, width = 1.95, speed = v, slide = v > 3 and math.acos(clamp(tx * dx + ty * dy, -1, 1)) or 0}
    for i, u in ipairs(units) do local c = cars[i + 1]; u.x, u.y, u.speed = c.x, c.y, math.sqrt(c.vx ^ 2 + c.vy ^ 2); u.dx, u.dy = nose(c) end
    team:update(T, units, S, env, dt)
    local allIn = true
    STORY = story; PLAY = team.play
    for i, u in ipairs(units) do local c = cars[i + 1]; c.u = u; c.sinceCar = (c.sinceCar or 99) + dt
      drive(c, {x = u.aimX, y = u.aimY, speed = u.wantSpeed, push = u.push, cars = u.cars, path = u.path}, dt)
      local d = math.sqrt((c.x - sus.x) ^ 2 + (c.y - sus.y) ^ 2)
      frozen[i] = (u.speed < 0.5 and d > 12) and frozen[i] + dt or 0; r.frozen = math.max(r.frozen, frozen[i]); if LOG and frozen[i] > 3 and frozen[i] <= 3 + dt then print(string.format('      FREEZE %s t %.0f play %s s %.0f l %.1f line %.1f goal %.0f %.1f want %.1f facing %.1f sus %.0f km/h [%s] [%s]', name, t, team.play, u.s, u.l, u.lineL, u.goalS, u.goalL, u.wantSpeed, u.facing, v * 3.6, u.text, c.drv.doing)) end; r.far = math.max(r.far, t > 15 and d or 0)
      if u.err > 2 then allIn = false end
    end
    collide(cars, dt)
    held = allIn and held + dt or 0; r.best = math.max(r.best, held)
    if v < 1 and team.play == 'pin' then r.pinned = r.pinned + dt end
    while story and seen < #team.events do seen = seen + 1; print(string.format('%5.1f s  %3.0f km/h  %s', team.events[seen].time, v * 3.6, team.events[seen].text)) end
    if story and step % 100 == 0 and story ~= 'short' then print(string.format('   %5.1f %s', t, team.play) .. string.format(' sus %3.0f |', v * 3.6) .. (function() local s = '' for i, u in ipairs(units) do s = s .. string.format(' %5.1f %5.1f %3.0f>%3.0f %s [%s] |', u.s, u.l, u.speed * 3.6, u.wantSpeed * 3.6, u.text, cars[i + 1].drv.doing) end return s end)()) end
    r.time = t
  end
  r.poles, r.worst, r.crashes = 0, 0, 0
  for i = 2, 4 do r.poles = r.poles + cars[i].hits; r.worst = math.max(r.worst, cars[i].worst); r.crashes = r.crashes + (cars[i].crash or 0) end
  r.team = team
  return r
end

if arg[1] and agents[arg[1]] then run(arg[1], tonumber(arg[2]) or 1, tonumber(arg[3]) or 3, 90, arg[4] or true) return end
local tot = {poles = 0, worst = 0, crashes = 0, frozen = 0, pit = 0, n = 0}
print(string.format('%-14s %4s | %5s %5s %6s %7s %7s %6s %5s | plays', 'suspect', 'seed', 'poles', 'worst', 'crash', 'frozen', 'pinned', 'far', 'swaps'))
local sum = {}
local only = os.getenv('SUSPECT')
for _, name in ipairs(only and {only} or names) do for seed = 1, tonumber(arg[1]) or 3 do
  local r = run(name, seed, 3, 90)
  tot.n, tot.poles, tot.worst, tot.crashes, tot.frozen, tot.pit = tot.n + 1, tot.poles + r.poles, math.max(tot.worst, r.worst * 3.6), tot.crashes + r.crashes, math.max(tot.frozen, r.frozen), tot.pit + r.team.hits
  local plays = {}; for _, p in ipairs({'box', 'press', 'pin', 'pit', 'ram', 'chase'}) do plays[#plays + 1] = p .. ' ' .. (r.team.plays[p] or 0) end
  print(string.format('%-14s %4d | %5d %5.0f %6d %6.1fs %6.0fs %5.0fm %5d | %s, PIT hits %d', name, seed, r.poles, r.worst * 3.6, r.crashes, r.frozen, r.pinned, r.far, r.team.swaps, table.concat(plays, ', '), r.team.hits))
end end
for _, kmh in ipairs({50, 80}) do agents.test = function() return 1, kmh / 3.6, 2.2, 14 end
  local r = run('test', 1, 1, 60); print(string.format('calm box, %d km/h: held within 2 m for %.0f s, poles %d, crashes %d', kmh, r.best, r.poles, r.crashes)) end
print(string.format('TOTAL %d chases: %d pole hits (worst %.0f km/h), %d police-on-police crashes, longest freeze %.1f s, %d PIT hits', tot.n, tot.poles, tot.worst, tot.crashes, tot.frozen, tot.pit))
