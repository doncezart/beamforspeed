-- The single behaviours of the police team, on a straight road with simple stand-in cars that do what they are told.
-- Usage: python dev_tests/run_lua.py dev_tests/tactics_test.lua
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/ge/extensions/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path, Tactics, Net = require('policecommand/lib/pathframe'), require('policecommand/lib/tactics'), require('policecommand/lib/roadnet')
local Priority, Hazards = require('policecommand/lib/priority'), require('policecommand/lib/hazards')
local bad, DT = 0, 1 / 30
local function check(name, ok, value) print((ok and 'ok    ' or 'FAIL  ') .. name .. (value and ' (' .. tostring(value) .. ')' or '')); if not ok then bad = bad + 1 end end
local abs, sqrt, max, min = math.abs, math.sqrt, math.max, math.min

-- one road north, a node every 100 m, a side road to the east at y = 1000
local pos, graph, radius = {}, {}, {}
local function node(id, x, y) pos[id], graph[id], radius[id] = {x = x, y = y, z = 0}, {}, 3.7 end
local function link(a, b) local e = {inNode = a, drivability = 1}; graph[a][b], graph[b][a] = e, e end
for i = 0, 40 do node('n' .. i, 0, i * 100); if i > 0 then link('n' .. i - 1, 'n' .. i) end end
node('s1', 100, 1000); node('s2', 200, 1000); link('n10', 's1'); link('s1', 's2')
local function closest(x, y) if x > 20 and abs(y - 1000) < 20 then return x < 100 and 'n10' or 's1', x < 100 and 's1' or 's2' end local i = max(0, min(39, math.floor(y / 100))); return 'n' .. i, 'n' .. i + 1 end
local line = {}; for i = 0, 40 do line[i + 1] = {0, i * 100, 0} end

local function world(o)
  local w = {t = 0, team = Tactics.new(o.level or 3, o.random or function() return 0 end), T = Path.newTracker(), units = {}, sus = {x = 1.8, y = o.y or 400, dx = 0, dy = o.back and -1 or 1, speed = o.speed or 20, length = 5, width = 2, slide = 0}, o = o, net = Net.newNet(graph, pos, closest, radius)}
  for i, c in ipairs(o.cars) do local u = Tactics.newUnit(i, 'Alpha ' .. i, c.length or 5, c.width or 2)
    u.x, u.y, u.z, u.dx, u.dy, u.speed, u.grip, u.seat, u.team, u.lead, u.power, u.top = c.x or 1.8, w.sus.y + c.s, 0, 0, c.dir or 1, c.speed or w.sus.speed, 0.9, i, 1, i == 1, c.power, c.top or 60; u.solo = c.solo; if c.lead then u.solo = {job = 'lead', time = 0, line = Net.newLine({{0, u.y, 0}, {0, u.y + 1200, 0}})} end; w.units[i] = u end
  return w end
local rev = {}; for i = #line, 1, -1 do rev[#rev + 1] = line[i] end
local function step(w, each) w.t = w.t + DT; local s = w.sus; s.y = s.y + s.dy * s.speed * DT
  w.T:setRoad(s.dy > 0 and line or rev, 3.7); w.T:update(s.x, s.y, 0, s.dx, s.dy, s.speed, DT)
  local off = s.x * s.dy; local i = math.floor(s.y / 100); local ahead = {}; for k = 1, 4 do ahead[k] = s.dy > 0 and 'n' .. i + k or 'n' .. max(0, i + 1 - k) end
  local env = {roomLeft = 4 + off, roomRight = 4 - off, grip = 0.9, net = w.net, hazards = w.hazards, habits = nil, offRoad = false,
    road = {x = s.x, y = s.y, dx = s.dx, dy = s.dy, speed = s.speed, n1 = s.dy > 0 and 'n' .. i or 'n' .. i + 1, n2 = ahead[1], ahead = ahead}}
  w.team:update(w.T, w.units, s, env, DT)
  for _, u in ipairs(w.units) do -- a car that reaches its speed at 5 m/s2 and points at its aim at once unless that is behind it
    local rx, ry = u.aimX - u.x, u.aimY - u.y; local d = max(0.1, sqrt(rx * rx + ry * ry)); local want = min(u.wantSpeed, u.top)
    u.speed = max(0, abs(u.speed) + max(-8 * DT, min(5 * DT, abs(want) - abs(u.speed)))); local back = want < 0 and -1 or 1
    if u.speed > 0.05 then local hx, hy = rx / d * back, ry / d * back
      if hx * u.dx + hy * u.dy < 0 then w.turned = w.turned or {}; w.turned[u.id] = true; u.speed = min(u.speed, 5); u.turnFor = (u.turnFor or 0) + DT; if u.turnFor > 8 then u.dx, u.dy, u.turnFor = hx, hy, 0 end
      else u.turnFor = 0; u.dx, u.dy = hx, hy end
      local px, py = u.x, u.y; u.x, u.y = u.x + u.dx * back * u.speed * DT, u.y + u.dy * back * u.speed * DT
      for _, h in ipairs(w.hazards or {}) do if (py - h.y) * (u.y - h.y) < 0 and abs(u.x - h.x) < h.half + u.width * 0.5 then w.over = (w.over or '') .. u.name .. ' ' end end end
    if each then each(u, w) end end end
local function run(w, seconds, each) for _ = 1, seconds / DT do step(w, each) end return w end
local function said(w, event) local n = 0; for _, e in ipairs(w.team.events) do if e.event == event then n = n + 1 end end return n end

do -- a car waiting ahead
  local w = world({cars = {{s = -14}, {s = 160, speed = 8, lead = true}}, speed = 22}); local cut, near
  run(w, 25, function(u, w) if u.id == 2 then if u.solo and u.solo.job ~= 'lead' then cut = u.solo.job end; if not near and u.s < 20 then near = w.t end; if u.slot == 'front' and u.s > 4 and u.s < 20 then w.front = (w.front or 0) + DT end end end)
  check('fresh car ahead never turns round and gets no cut-off or block', not (w.turned or {})[2] and not cut, cut or 'none')
  check('the suspect catches up with it in a sensible time', near and near < 20, near and string.format('%.0f s', near) or 'never')
  check('and it is the front car then', (w.front or 0) > 1.5, string.format('%.0f s in front of it', w.front or 0))
end
do -- the suspect turns off before it gets to the waiting car
  local w = world({cars = {{s = -14}, {s = 170, speed = 8, lead = true}}, speed = 15}); run(w, 1); local s = w.sus; s.dx, s.dy, s.x = 0, -1, -1.8 -- turns back
  run(w, 5); check('suspect went another way: the waiting stops', not (w.units[2].solo and w.units[2].solo.job == 'lead'))
end
do -- turning round together
  local w = world({y = 1500, cars = {{s = 12}, {s = 20}, {s = 28}, {s = 36}, {s = 44}}, back = true, speed = 15}); local most = 0
  for _, u in ipairs(w.units) do u.dy = 1 end
  run(w, 6, function(_, w) local n = 0; for _, u in ipairs(w.units) do if u.turnGo then n = n + 1 end end; most = max(most, n) end)
  check('five cars, suspect turned back: at most two turn at once', most >= 1 and most <= 2, most)
end
do -- fast ones slide a long way while they turn: the second one waits until there is room
  local w = world({y = 1500, cars = {{s = 30}, {s = 42}}, back = true, speed = 15}); local worst, at, busy = 99, 0, 0
  for _, u in ipairs(w.units) do u.dy, u.speed = 1, 28 end
  run(w, 6, function(_, w) local a, b = w.units[1], w.units[2]; if a.turnGo and b.turnGo then local need = 14 + (a.speed + b.speed) * 0.9; local d = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2); if d < need and not (a.wasGo and b.wasGo) then worst = math.min(worst, d) end end; a.wasGo, b.wasGo = a.turnGo, b.turnGo end)
  check('two at 100 km/h close to each other do not start to turn at the same time', worst == 99, worst)
end
do -- no room: on to the junction
  local w = world({y = 850, cars = {{s = 10}}, back = true, speed = 15}); w.units[1].dy = 1; w.units[1].speed = 5; local at
  run(w, 24, function(u) if u.turnHere and not at then at = u.y end; u.doing = u.turnGo and abs(u.y - 1000) > 20 and 'no room to turn' or 'driving' end)
  check('no room to turn: drives on and turns at the junction', at and at > 985 and at < 1015, at and string.format('turned at %.0f, junction at 1000', at) or 'never')
end
for _, n in ipairs({4, 7}) do -- everybody could cut it off at the same junction
  local cars = {}; for i = 1, n do cars[i] = {s = -14 - i * 60} end
  local w = world({cars = cars, speed = 12}); local most, one = 0, false
  w.net.plan = function(_, car, sus) return {node = 'n8', d = 150, early = 4, dirX = 0, dirY = 1, line = Net.newLine({{car.x, car.y, 0}, {60, car.y, 0}, {60, sus.y + 150, 0}, {0, sus.y + 150, 0}})}, 400 end
  run(w, 12, function(_, w) local k = 0; for _, u in ipairs(w.units) do if u.solo and (u.solo.job == 'cutoff' or u.solo.job == 'block') then k, one = k + 1, true end end; most = max(most, k) end)
  check(n .. ' cars, all could cut it off at one place: only one goes, the others stay on its tail', one and most == 1, most)
end
do -- a truck in front of an interceptor
  local fast, truck = {fast = 1, offroad = 0, heavy = 0.2}, {fast = 0, offroad = 0.2, heavy = 1}
  local w = world({cars = {{s = -60, power = truck, top = 17, length = 7, width = 2.4}, {s = -72, power = fast}}, speed = 25}); local past
  run(w, 12, function(u, w) if not past and w.units[2].s > w.units[1].s + 6 then past = w.t end end)
  check('slow truck lets the interceptor past', past and past < 9, past and string.format('%.1f s', past) or 'never'); check('and says so once', said(w, 'give_way') == 1, said(w, 'give_way'))
  w = world({cars = {{s = -60, power = fast}, {s = -72, power = fast}}, speed = 25}); run(w, 12); check('two equal cars: nobody has to make way', said(w, 'give_way') == 0)
  local pickup = {fast = 0.2, offroad = 0.9, heavy = 0.6}
  check('dry road: interceptor first, mud: off-road pickup first', Priority.pace({power = fast}, {grip = 1}) > Priority.pace({power = pickup}, {grip = 1}) + 0.3 and Priority.pace({power = pickup}, {grip = 0.35, offRoad = true}) > Priority.pace({power = fast}, {grip = 0.35, offRoad = true}) + 0.3)
end
do -- spikes
  local function strip(gap) return {{kind = 'strip', x = 2, y = 900, z = 0, dx = 0, dy = 1, half = 1.9, gap = gap, width = gap and 3.6}} end
  local function guarded() local list = strip(); list[2] = {kind = 'car', x = -1.8, y = 907, z = 0, dx = 0, dy = 1, half = 1.8, seat = 9}; return list end
  local w = world({cars = {{s = -9}, {s = -18, x = -1.8}, {s = -28}}, speed = 25}); w.hazards = guarded(); w.sus.x = 2; local gapAt
  run(w, 26, function(u, w) if w.sus.y > 890 and w.sus.y < 891 and u.s < 0 then gapAt = max(gapAt or 0, -u.s) end end)
  local y = 0; for _, u in ipairs(w.units) do y = max(y, u.y) end
  check('no way past the strip: they stop in front of it', not w.over and y < 899 and y > 870, string.format('%.0f m before it', 900 - y))
  check('and hang back while the suspect drives into it', gapAt and gapAt > 25 and gapAt < 75, gapAt and string.format('%.0f m', gapAt)); check('no contact in front of the trap', said(w, 'pit') + said(w, 'ram') == 0)
  w = world({cars = {{s = -9}, {s = -18, x = -1.8}, {s = -28}, {s = 60, lead = true}}, speed = 25}); w.hazards = strip(-3.7); w.sus.x = 2; run(w, 32)
  y = 1e9; for _, u in ipairs(w.units) do y = min(y, u.y) end; check('with a gap everybody goes round it, the one ahead too', not w.over and y > 905, w.over or string.format('last one %.0f m past it', y - 900))
  w = world({cars = {{s = -9}, {s = -18, x = -1.8}, {s = -28}}, speed = 25}); w.hazards = strip(); w.sus.x = 2; run(w, 32)
  y = 1e9; for _, u in ipairs(w.units) do y = min(y, u.y) end; check('strip left lying, its car gone: they pass on the free side', not w.over and y > 905, w.over or string.format('last one %.0f m past it', y - 900))
  check('the driver gets the strip as a line', #Hazards.walls(strip(), 0, 850) == 4 and #Hazards.walls(strip(), 0, 500) == 0)
end
do -- the pack never falls apart, orders come from the leader
  local w = world({cars = {{s = -10}, {s = -20}, {s = -30}}, speed = 20}); local least = 9
  run(w, 40, function(_, w) local n = 0; for _, u in ipairs(w.units) do if not u.solo then n = n + 1 end end; least = min(least, n) end)
  check('somebody always stays on its tail', least >= 1, least); local e = w.team.events[1]; check('orders carry event, seat and team', e.event and e.seat == 1 and e.team == 1, e.text)
end
do -- two cars ahead, side by side
  local w = world({level = 3, cars = {{s = -14}, {s = 45, x = -1.8, speed = 22}, {s = 52, x = 1.8, speed = 22}}, speed = 22}); w.sus.x = 0; run(w, 12)
  check('two cars ahead: rolling roadblock', said(w, 'rolling_start') == 1); check('one stays behind it', not w.units[1].solo)
end
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' FAILURES')
