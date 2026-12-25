-- Guards the faults that made the street racers drive badly: standing behind a car for ever, stopping for a car that stands although the other side is
-- free, needing the shoulder and not using it, and a skill that makes no difference. The real racePilot and racePlan with a car as simple as can be.
-- It proves the decisions, not how it feels: that needs the game. The whole drive in traffic on the real roads: race_drive_test.lua
-- Run: python dev_tests/run_lua.py dev_tests/race_guard_test.lua     env MOD = another copy of the mod
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
local MOD = os.getenv('MOD') or 'policecommand'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
log = nop
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', MOD .. '/lua/ge/extensions/'))) end
local lib = function(n) return require('/lua/ge/extensions/beamforspeed/lib/' .. n) end
local routes, pilots, rules = lib('raceRoute'), lib('racePilot'), lib('raceRules')
pilots.MIRRORS = 0 -- the cars here have no mirrors: their width is that of the body
local sin, cos, atan2, sqrt, abs, min, max = math.sin, math.cos, math.atan2, math.sqrt, math.abs, math.min, math.max
local function clamp(v, a, b) return max(a, min(b, v)) end
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end

-- a road: straight for 400 m, then bends when wanted
local function road(half, bends)
  local graph, pos, radius, x, y, h = {}, {}, {}, 0, 0, 0
  for i = 1, 60 do
    pos[i], radius[i], graph[i] = vec3(x, y, 0), half, {}
    if i > 10 and bends then h = h + 0.45 * sin(i * 0.8) end
    x, y = x + 40 * sin(h), y + 40 * cos(h)
  end
  for i = 1, 59 do local e = {drivability = 1, speedLimit = 25} graph[i][i + 1], graph[i + 1][i] = e, e end
  local nodes = {} for i = 1, 60 do nodes[i] = i end
  local r = routes.new(graph, pos, radius, 1):route(nodes)
  r:polish(90)
  return r
end

-- he drives from s with speed v for t seconds. Returns s where and s when he is past `past`, his slowest speed, how near he came to anybody (m, below 0 = touched)
local function drive(r, o)
  local L, W, R = 4.6, 1.9, 6
  local x, y, _, dx, dy = r:at(o.s, o.l or 1.7)
  local h, v = atan2(dx, dy), o.v or 0
  local p = pilots.new(o.style or 'calm', function() return 0.5 end, o.skill)
  local me = {id = 1, length = L, width = W, grip = o.grip or 1, z = 0}
  local others, slow, near, at = {}, 99, 99, nil
  for i, c in ipairs(o.others or {}) do
    local cx, cy, _, ex, ey = r:at(c.s, c.l)
    others[i] = {id = 10 + i, x = cx, y = cy, z = 0, dx = ex, dy = ey, speed = 0, length = L, width = W}
  end
  local dt, t, s = 0.05, 0, o.s
  while t < o.time do
    me.x, me.y, me.dx, me.dy, me.speed = x, y, sin(h), cos(h), v
    local cmd = pilots.drive(p, r, me, others, nil, {pull = 200, honest = true}, dt)
    if cmd then
      local rx, ry = cmd.x - x, cmd.y - y
      local d = max(2, sqrt(rx * rx + ry * ry))
      local turn = clamp(2 * (rx * cos(h) - ry * sin(h)) / (d * d), -1 / R, 1 / R)
      if v > 1 then turn = clamp(turn, -7.5 * me.grip / v ^ 2, 7.5 * me.grip / v ^ 2) end
      v = cmd.speed > v and min(cmd.speed, v + min(4.5 * me.grip, 150 / max(v, 9)) * dt) or max(cmd.speed, v - 7 * me.grip * dt)
      h = h + turn * v * dt
    end
    x, y, t = x + sin(h) * v * dt, y + cos(h) * v * dt, t + dt
    s = r:place(x, y, s, 60) or s
    slow = min(slow, v)
    for _, c in ipairs(others) do
      local ax, ay = x - c.x, y - c.y
      local along, side = abs(ax * c.dx + ay * c.dy) - L, abs(ax * c.dy - ay * c.dx) - W
      near = min(near, max(along, side))
    end
    if o.past and not at and s > o.past then at = t if not o.on then break end end
  end
  return s, at, slow, near
end

print('Out from behind a car that stands, the other side free')
local r = road(4)
for _, grip in ipairs({0.57, 0.7, 0.95}) do
  for _, gap in ipairs({8, 10, 13}) do
    local _, at, _, near = drive(r, {s = 100, grip = grip, time = 20, past = 100 + gap + 6, others = {{s = 100 + gap, l = 1.7}}})
    check(at and at < 14 and near > -0.25, -- the box of this simple car does not turn with it: 0.25 m is what that is worth
       string.format('grip %.2f, %.0f m from middle to middle: past it after %s s, %.1f m from it at least', grip, gap, at and string.format('%.1f', at) or 'never', near))
  end
end

print('A car that stands in his lane does not stop him')
for _, style in ipairs({'calm', 'wild'}) do
  local _, at, slow, near = drive(r, {s = 60, v = 20, style = style, time = 20, past = 200, others = {{s = 180, l = 1.7}, {s = 188, l = 1.7}}})
  check(at and slow > 8 and near > -0.05, string.format('%s: past two of them, slowest %.0f km/h, %.1f m from them at least', style, slow * 3.6, near))
end

print('The shoulder')
do
  local n = road(3.2)
  check(n.vergeAt ~= nil, 'a route knows its shoulders')
  local others = {{s = 180, l = -1.2}}
  local _, without = drive(n, {s = 100, v = 15, time = 25, past = 190, others = others})
  if n.vergeAt then n.vergeAt = function() return 0, 2 end end
  local _, with, slow, near = drive(n, {s = 100, v = 15, time = 25, past = 190, others = others})
  check(with and near > -0.05, string.format('a car across the middle of a narrow road: past it after %s s over the shoulder, slowest %.0f km/h, %.1f m from it (without a shoulder: %s)', with and string.format('%.1f', with) or 'never', slow * 3.6, near, without and string.format('%.1f s', without) or 'never'))
end

print('Skill')
do
  local b = road(5, true)
  local far = {}
  for i, skill in ipairs({0.55, 0.75, 0.94}) do far[i] = drive(b, {s = 100, v = 20, time = 60, skill = skill}) - 100 end
  -- the best one runs a little wide on this made-up road above 90 km/h (racePilot.CUTFAST); on the real roads the same setting was the faster one (25 Dec 2026)
  check(far[1] * 1.005 < far[2] and far[1] * 1.01 < far[3], string.format('skill 0.55, 0.75 and 0.94 in the same car: %.0f, %.0f and %.0f m in a minute of bends', far[1], far[2], far[3]))
  local k = rules.fit and {rules.fit('run', {reach = 3300, straight = 0}), rules.fit('catch', {reach = 1800, straight = 0}), rules.fit('duel', {reach = 2000, straight = 650, straightFrom = 1200}), rules.fit('run', {reach = 2000, straight = 0})} or {}
  check(k[1] == 'run' and k[2] == 'catch' and k[3] == 'duel' and k[4] == 'sprint', 'a rival keeps his own kind of race where the road allows it, else a sprint')
end
print(string.format('%d ok, %d failed', good, bad))
