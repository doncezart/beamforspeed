-- He turns round in the middle of a chase: who goes in, how hard, and who does not. lib/turnram.lua with the real lib/tactics.lua
-- Usage: python dev_tests/run_lua.py dev_tests/turnram_test.lua
package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path, Tactics, Turn = require('policecommand/lib/pathframe'), require('policecommand/lib/tactics'), require('policecommand/lib/turnram')
local bad, DT = 0, 1 / 30
local function check(name, ok) print((ok and 'ok    ' or 'FAIL  ') .. name) if not ok then bad = bad + 1 end end
local sqrt, abs, min, max, sin, cos = math.sqrt, math.abs, math.min, math.max, math.sin, math.cos
local line = {} for i = 0, 40 do line[i + 1] = {0, i * 100, 0} end

-- the suspect: fast(t) -> speed along its nose, turn -> rad/s. The police cars steer like cars and brake with 7 m/s2
local function world(o)
  local w = {t = 0, h = 0, team = Tactics.new(o.level or 3, function() return 0.5 end), T = Path.newTracker(), units = {}, sus = {x = 1.8, y = 400, z = 0, dx = 0, dy = 1, speed = 20, length = 4.6, width = 1.9, slide = 0}, hits = {}, most = 0}
  for i, c in ipairs(o.cars) do
    local u = Tactics.newUnit(i, 'Alpha ' .. i, 5, 2) u.x, u.y, u.z, u.dx, u.dy, u.speed, u.grip, u.seat, u.team, u.lead = c.x or 1.8, 400 + c.s, 0, 0, c.dir or 1, c.speed or 20, 0.9, i, 1, i == 1
    w.units[i] = u
  end
  w.team.fled = true w.team.follow, w.team.noArrest = o.follow, true
  return w
end
local function run(w, seconds, drive, env)
  for _ = 1, seconds / DT do
    w.t = w.t + DT local s = w.sus local v, turn = drive(w.t, w)
    if not w.stopped then w.h = w.h + turn * DT end
    if w.stopped then v = 0 end
    s.dx, s.dy = sin(w.h), cos(w.h) s.vx, s.vy = s.dx * v, s.dy * v s.speed = abs(v) s.x, s.y = s.x + s.vx * DT, s.y + s.vy * DT
    w.T:setRoad(line, 3.7) w.T:update(s.x, s.y, 0, s.dx, s.dy, s.speed, DT)
    local e = {roomLeft = 4, roomRight = 4, grip = 0.9, heat = w.team.level == 1 and 1 or 4, unseen = env and env.unseen or 0}
    w.team:update(w.T, w.units, s, e, DT)
    local n = w.team.flank and 1 or 0 w.most = max(w.most, n)
    if n == 1 then w.first = w.first or w.t w.who = w.team.flank.unit.id w.block = w.team.flank.block end
    for _, u in ipairs(w.units) do
      local rx, ry = u.aimX - u.x, u.aimY - u.y local d = max(0.1, sqrt(rx * rx + ry * ry)) rx, ry = rx / d, ry / d
      local a = math.atan2(u.dx * ry - u.dy * rx, u.dx * rx + u.dy * ry) local most = min(1.2, 8 / max(3, u.speed)) * DT a = max(-most, min(most, a))
      u.dx, u.dy = u.dx * cos(a) - u.dy * sin(a), u.dx * sin(a) + u.dy * cos(a)
      u.speed = max(0, u.speed + max(-7 * DT, min(4.5 * DT, max(0, u.wantSpeed) - u.speed))) u.x, u.y = u.x + u.dx * u.speed * DT, u.y + u.dy * u.speed * DT
      local gx, gy = u.x + u.dx * 2.5 - s.x, u.y + u.dy * 2.5 - s.y -- its nose in the car of the suspect?
      local on, aside = gx * s.dx + gy * s.dy, gx * s.dy - gy * s.dx
      if abs(on) < 2.4 and abs(aside) < 1.05 and not w.hits[u.id] then w.hits[u.id] = {t = w.t, v = u.speed, on = on, flank = w.team.flank and w.team.flank.unit == u, across = abs(u.dx * s.dy - u.dy * s.dx)} if u.speed > 5 then w.stopped = true end end
    end
  end
  return w
end
-- 20 m/s, brakes to 4 m/s within 2.5 s and turns right round
local function uturn(t) if t < 2 then return 20, 0 elseif t < 4.3 then return max(4, 20 - (t - 2) * 7), 0 elseif t < 7.5 then return 4, 1.0 end return min(20, 4 + (t - 7.5) * 4), 0 end
local w = run(world({cars = {{s = -30}, {s = -48, x = -1.8}, {s = -70}}}), 9, uturn) local h = w.who and w.hits[w.who]
check(string.format('one goes in %.1f s after he begins to turn', (w.first or 99) - 4.3), w.first and w.first > 4.5 and w.first < 6.5)
check('hits his flank at ' .. (h and string.format('%.0f km/h, %.1f m before his middle', h.v * 3.6, h.on) or 'nothing'), h and h.flank and h.v > 6 and h.v < 16 and h.across > 0.5)
w = run(world({cars = {{s = -65}}}), 9, function(t) if t < 2 then return 20, 0 elseif t < 4.3 then return max(3, 20 - (t - 2) * 7.4), t > 3.8 and 0.9 or 0 elseif t < 5.3 then return 3, 0.9 elseif t < 7 then return -3, 0.9 end return 5, 0.5 end)
check('three points: ' .. tostring(w.first and string.format('%.1f s', w.first)), w.first and w.who and w.hits[w.who])
w = run(world({level = 1, follow = true, cars = {{s = -30}, {s = -45}}}), 8, uturn) local worst = 0 for _, x in pairs(w.hits) do worst = max(worst, x.v) end
check(string.format('heat 1: one stands in his way, nobody rams (%s, contact at %.0f km/h)', tostring(w.block), worst * 3.6), w.block and worst < 5)
w = run(world({cars = {{s = -30}}}), 12, function(t) if t < 3 then return 20, 0 elseif t < 4.5 then return 9, 0 elseif t < 5.7 then return 8.5, 1.31 end return 15, 0 end)
check('an ordinary corner at 30 km/h is no turning round', not w.first)
w = run(world({cars = {{s = -30}}}), 9, function(t) return max(0, 20 - t * 6), 0 end) check('he only stops: nothing', not w.first)
w = run(world({cars = {{s = -30}}}), 9, uturn, {unseen = 3}) check('nobody sees it: nothing', not w.first)
do -- in no place for it
  local s = {x = 0, y = 0, dx = 1, dy = 0, speed = 3, length = 4.6, width = 1.9} local function u(o) local c = {x = 0, y = -30, dx = 0, dy = 1, speed = 15, length = 5, width = 2} for k, v in pairs(o) do c[k] = v end return c end
  local W = Turn.new() W.on, W.time = true, 10
  check('a good place', Turn.pick(W, s, {u {}}) ~= nil) check('far away', not Turn.pick(W, s, {u {y = -90}})) check('150 km/h, 30 m away', not Turn.pick(W, s, {u {speed = 41}}))
  check('looks the other way', not Turn.pick(W, s, {u {dy = -1}})) check('a colleague in between', Turn.pick(W, s, {u {}, u {y = -15, speed = 0, out = false}}).y == -15) check('a wreck', not Turn.pick(W, s, {u {lame = true}}))
  local x, y, v = Turn.aim(u {speed = 30, y = -60}, s, 1) check(string.format('60 m away it aims at %.0f km/h, right in front %.0f', v * 3.6, select(3, Turn.aim(u {y = -5}, s, 1)) * 3.6), v <= Turn.MOST and select(3, Turn.aim(u {y = -5}, s, 1)) <= 12.1)
end
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' FAILURES') assert(bad == 0)
