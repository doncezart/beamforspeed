-- The search after the suspect got away: patrol cars, the suspicion meter, hiding places. A small town, simple cars that do what
-- they are told, the real dispatch.lua, tactics.lua and search.lua.
-- run_lua.py dev_tests/search_test.lua [v] [tries]   (v = say more)
package.path = (os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local L = 'policecommand/lib/'
local Search, Dispatch, Tactics, Net, Path, Heat = require(L .. 'search'), require(L .. 'dispatch'), require(L .. 'tactics'), require(L .. 'roadnet'), require(L .. 'pathframe'), require(L .. 'heat')
local V = arg[1] == 'v'
local TRIES = tonumber(arg[2]) or 6
local bad = 0
local function check(name, ok, value) print((ok and 'ok    ' or 'FAIL  ') .. name .. (value and ' (' .. tostring(value) .. ')' or '')); if not ok then bad = bad + 1 end end
local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max
local function gap(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

---------------------------------------------------------------------------------------------------
-- The town: 21 x 21 crossings, 120 m apart, every fourth street is a main road. Houses fill the blocks, a lane leads into one of them.
---------------------------------------------------------------------------------------------------
local N, B = 20, 120
local pos, graph, radius = {}, {}, {}
local function node(id, x, y, r) pos[id], graph[id], radius[id] = {x = x, y = y, z = 0}, {}, r end
local function link(a, b) local e = {inNode = a, drivability = 1}; graph[a][b], graph[b][a] = e, e end
for i = 0, N do for j = 0, N do node(i .. '_' .. j, i * B, j * B, (i % 4 == 0 or j % 4 == 0) and 6 or 3) end end
for i = 0, N do for j = 0, N do
  if i < N then link(i .. '_' .. j, i + 1 .. '_' .. j) end
  if j < N then link(i .. '_' .. j, i .. '_' .. j + 1) end
end end
do -- the lane: off the side street x = 9 B, 80 m into the block to the east. The street is cut in two there
  node('l1', 9 * B, 9.5 * B, 3); node('l2', 9 * B + 40, 9.5 * B, 3); node('l3', 9 * B + 80, 9.5 * B, 3)
  graph['9_9']['9_10'], graph['9_10']['9_9'] = nil, nil
  link('9_9', 'l1'); link('l1', '9_10'); link('l1', 'l2'); link('l2', 'l3')
end
local PARK = {[14 .. '_' .. 14] = true} -- no houses here
local edges = {}
for a, others in pairs(graph) do for b in pairs(others) do if a < b then edges[#edges + 1] = {a, b} end end end
table.sort(edges, function(p, q) if p[1] ~= q[1] then return p[1] < q[1] end return p[2] < q[2] end)
local function closest(x, y, _, reach)
  local best, bestD = nil, reach or 60
  for _, e in ipairs(edges) do
    local a, b = pos[e[1]], pos[e[2]]
    local ex, ey = b.x - a.x, b.y - a.y
    local t = max(0, min(1, ((x - a.x) * ex + (y - a.y) * ey) / (ex * ex + ey * ey)))
    local d = sqrt((x - a.x - ex * t) ^ 2 + (y - a.y - ey * t) ^ 2)
    if d < bestD then best, bestD = e, d end
  end
  if best then return best[1], best[2] end
end
local function solid(x, y) -- a house here?
  local i, j = math.floor(x / B), math.floor(y / B)
  if i < 0 or j < 0 or i >= N or j >= N or PARK[i .. '_' .. j] then return false end
  local u, v = x - i * B, y - j * B
  if u < 12 or u > B - 12 or v < 12 or v > B - 12 then return false end
  return not (i == 9 and j == 9 and abs(v - B / 2) < 5 and u < 90)
end
local function clear(a, b)
  local d = gap(a, b)
  for m = 2, d - 2, 2 do if solid(a.x + (b.x - a.x) * m / d, a.y + (b.y - a.y) * m / d) then return false end end
  return true
end
local net = Net.newNet(graph, pos, closest, radius)

local KINDS = {'interceptor', 'interceptor', 'interceptor', 'interceptor', 'interceptor', 'interceptor', 'interceptor', 'interceptor', 'interceptor'}

-- a chase that has just lost its suspect. o: x, y, level, cars = places of the police cars, garage = hidden cars, off, speed, dx, dy
local function world(o)
  local w = {o = o, time = 0, placed = {}, hides = 0, inUse = {}, most = 0}
  local sus = {x = o.x, y = o.y, z = 0, dx = o.dx or 0, dy = o.dy or 1, speed = o.speed or 0, length = 5, width = 2, slide = 0}
  w.sus = sus
  local T, team = Path.newTracker(), Tactics.new(3, math.random)
  team.fled = true
  local S = {units = {}, wrecks = {}, replacements = {}, suspect = sus, tracker = T, team = team, heat = Heat.new(o.level), lost = true, need = {}, maxCars = o.maxCars or 6, replace = o.replace ~= false, net = net, graph = graph, positions = pos}
  w.S, w.team = S, team
  local G = {
    place = function(id, x, y) assert(not w.inUse[id], 'this car is already on the road'); w.inUse[id] = true; w.placed[#w.placed + 1] = {x = x, y = y, away = sqrt((x - sus.x) ^ 2 + (y - sus.y) ^ 2), seen = w.seen(x, y), time = w.time, angle = math.atan2(y - sus.y, x - sus.x), left = 99}
      for _, u in ipairs(S.units) do if not u.gone then w.placed[#w.placed].left = min(w.placed[#w.placed].left, sqrt((x - u.x) ^ 2 + (y - u.y) ^ 2)) end end end,
    hide = function(id) w.inUse[id] = nil end, remove = function() end, command = function() end, side = function() return 1 end, radius = function() return 4 end,
    route = function() end, seen = function(x, y) return w.seen(x, y) end, maySpawn = function() return false end,
    spawn = function() error('no car may be made during a chase') end,
  }
  function w.seen(x, y) local p = {x = x, y = y}; local d = gap(p, sus); return d < 60 or d < 380 and clear(sus, p) end
  w.desk = Dispatch.new(S, G, math.random)
  for i, c in ipairs(o.cars or {}) do
    local u = Dispatch.newUnit(i, nil, 'interceptor', 5, 2, i, math.random)
    u.x, u.y, u.z, u.dx, u.dy, u.speed, w.inUse[i] = c[1], c[2], 0, c[3] or 0, c[4] or 1, 15, true
    S.units[i] = u
  end
  for i = 1, o.garage or 6 do w.desk.hidden[i] = {id = 100 + i, car = KINDS[i] or 'interceptor', length = 5, width = 2} end
  w.cars = #S.units + #w.desk.hidden
  S.patrol = Search.new(math.random, clear)
  S.patrol:start(sus, o.level, net)
  w.unseen, w.lostFor = 10, 0
  return w
end

local DT = 1 / 20
local function step(w)
  local S, sus, desk, team = w.S, w.sus, w.desk, w.team
  w.time, w.unseen = w.time + DT, w.unseen + DT
  if w.each then w.each(w) end
  sus.vx, sus.vy = sus.dx * sus.speed, sus.dy * sus.speed
  sus.x, sus.y = sus.x + sus.vx * DT, sus.y + sus.vy * DT
  S.tracker:setRoad(nil, nil)
  S.tracker:update(sus.x, sus.y, 0, sus.dx, sus.dy, sus.speed, DT)
  local active, on = {}, 0
  for _, u in ipairs(S.units) do
    if not u.out then
      on = on + 1
      if u.joining then u.joining = u.joining - DT; if u.joining <= 0 then u.joining, u.speed = nil, u.start or 0 end end
      if not u.joining then active[#active + 1] = u end
    end
  end
  w.on, w.most = on, max(w.most, on)
  if S.lost and S.patrol:update(DT, sus, active, {level = S.heat.level, net = net, off = w.o.off, air = w.air}) then
    S.lost, w.found, w.finder = false, w.time, S.patrol.view.by
    S.patrol:stop(S.units)
  end
  if S.lost then w.lostFor = w.lostFor + S.patrol:clock() * DT end
  desk:update(DT)
  local env = {roomLeft = 5, roomRight = 5, grip = 0.9, net = net, lost = S.lost, unseen = w.unseen, patrol = S.lost and S.patrol or nil, lane = 1}
  if active[1] then team:update(S.tracker, active, sus, env, DT) end
  for _, u in ipairs(active) do -- reaches its speed at 5 m/s2, turns towards its aim
    local rx, ry = u.aimX - u.x, u.aimY - u.y
    local d = max(0.1, sqrt(rx * rx + ry * ry))
    u.speed = max(0, u.speed + max(-8 * DT, min(5 * DT, u.wantSpeed - u.speed)))
    if u.speed > 0.05 then
      local turn = math.atan2(rx * u.dy - ry * u.dx, rx * u.dx + ry * u.dy)
      local by = max(-1, min(1, turn / max(DT, u.speed * DT / 6 + 1e-6) * DT)) * 1
      by = max(-abs(turn), min(abs(turn), max(-u.speed * DT / 6 - 0.02, min(u.speed * DT / 6 + 0.02, turn))))
      local c, s = math.cos(-by), math.sin(-by)
      u.dx, u.dy = u.dx * c - u.dy * s, u.dx * s + u.dy * c
      u.x, u.y = u.x + u.dx * u.speed * DT, u.y + u.dy * u.speed * DT
    end
    if u.speed > 3 then u.moved = true end
  end
  return on
end
local function run(w, seconds, stop) for _ = 1, seconds / DT do step(w); if stop and stop(w) then return w.time end end end
local function used(w) local n = #w.desk.hidden; for _, list in ipairs({w.S.units, w.S.wrecks}) do for _, u in ipairs(list) do if not u.gone then n = n + 1 end end end return n end
local function hideFor(w) return run(w, 400, function(w) return w.found or w.lostFor > Heat.giveUp(w.S.heat) end) end

---------------------------------------------------------------------------------------------------
print('-- patrol cars turn up')
local FAR = {{1080, 100}, {1090, 60}, {1100, 20}, {60, 1000}}
for _, level in ipairs({1, 3, 5, 7, 9}) do
  math.randomseed(level)
  local w = world({x = 9 * B + 75, y = 9.5 * B, dx = -1, dy = 0, off = true, level = level, cars = FAR, garage = 6})
  w.each = function(w) w.S.patrol.suspicion = 0 end -- only the cars matter here
  local first = run(w, 5, function(w) return w.placed[1] end)
  run(w, 14)
  local near, faults, sides = 0, {}, {}
  for _, u in ipairs(w.S.units) do if not u.out and gap(u, w.sus) < 650 then near = near + 1 end end
  for _, p in ipairs(w.placed) do
    if p.away < 200 or p.away > 600 then faults[#faults + 1] = string.format('%.0f m away', p.away) end
    if p.seen then faults[#faults + 1] = 'in view' end
    if p.left < 15 then faults[#faults + 1] = 'on top of another one' end
    sides[math.floor((p.angle + math.pi) / (math.pi / 2)) % 4] = true
  end
  local n = 0; for _ in pairs(sides) do n = n + 1 end
  local want = Search.CARS[level]
  check(string.format('level %d: %d cars search near it after %.0f s, first one after %.1f s, from %d sides', level, near, w.time, first or 99, n), first and first < 1.6 and near >= want - 1 and w.on <= max(want, 4) and n >= 2, 'wanted ' .. want)
  check('  all at the right distance, out of view, not on top of each other', #faults == 0, faults[1])
  check('  no car made or lost', used(w) == w.cars, used(w) .. ' of ' .. w.cars)
  local still = 0; for _, u in ipairs(w.S.units) do if not u.out and not u.joining and not u.moved then still = still + 1 end end
  check('  they drive', still == 0, still)
end
do
  math.randomseed(3)
  local w = world({x = 9 * B + 75, y = 9.5 * B, dx = -1, dy = 0, off = true, level = 9, maxCars = 2, cars = FAR, garage = 8}); w.each = function(w) w.S.patrol.suspicion = 0 end; run(w, 20)
  check('the setting for the number of cars counts: 2 + 2', w.on == 4 and w.most == 4, w.on)
  w = world({x = 9 * B + 75, y = 9.5 * B, dx = -1, dy = 0, off = true, level = 9, maxCars = 8, cars = FAR, garage = 0}); w.each = function(w) w.S.patrol.suspicion = 0 end; run(w, 20)
  local near = 0; for _, u in ipairs(w.S.units) do if not u.out and gap(u, w.sus) < 650 then near = near + 1 end end
  check('empty garage: the ones that were left behind come back near it', used(w) == 4 and w.on == 4 and near == 4, near .. ' near, ' .. used(w) .. ' cars')
  w = world({x = 9 * B + 75, y = 9.5 * B, off = true, level = 9, maxCars = 8, cars = {}, garage = 14}); w.each = function(w) w.S.patrol.suspicion = 0 end; run(w, 25)
  check('never more than the seats', w.most <= Dispatch.SEATS and w.on == 7, w.on)
  w = world({x = 9 * B + 75, y = 9.5 * B, off = true, level = 5, cars = FAR, replace = false}); w.each = function(w) w.S.patrol.suspicion = 0 end; run(w, 20)
  check('replacements switched off: no extra cars', w.most == 4 and w.on == 4, w.on)
  w = world({x = 9 * B + 75, y = 9.5 * B, off = true, level = 5, cars = FAR}); w.each = function(w) w.S.patrol.suspicion = 0 end; w.S.replacements[1] = {slot = 2, wait = 0}; run(w, 20)
  local n = 0; for _, e in ipairs(w.team.events) do if e.event == 'search_units' then n = n + 1 end end
  check('one radio line for all of them, nobody "joins the chase"', n == 1 and #w.S.replacements == 0, n)
end

---------------------------------------------------------------------------------------------------
print('-- the suspicion meter')
do
  local function rate(d, angle, speed, off) local a = angle or 0; return Search.rate({x = 0, y = 0, dx = math.sin(a), dy = math.cos(a)}, {x = 0, y = d, speed = speed}, Search.range(5), off) end
  check('near is faster than far', rate(40, 0, 10) > 3 * rate(130, 0, 10), string.format('%.1f s at 40 m, %.1f s at 100 m, %.1f s at 140 m', 1 / rate(40, 0, 10), 1 / rate(100, 0, 10), 1 / rate(140, 0, 10)))
  check('moving fast is noticed sooner, standing off the road later', rate(80, 0, 30) > rate(80, 0, 10) and rate(80, 0, 0, true) < 0.5 * rate(80, 0, 10), string.format('%.1f s, %.1f s, %.1f s at 80 m', 1 / rate(80, 0, 30), 1 / rate(80, 0, 10), 1 / rate(80, 0, 0, true)))
  check('not behind its back, not out of range', rate(80, 2.5, 10) == 0 and rate(300, 0, 10) == 0 and rate(30, 2.5, 10) > 0)
  check('right next to it: at once', rate(15, 3, 0, true) == math.huge)
  local see = true; local s = Search.new(math.random, function() return see end)
  local u, sus = {x = 0, y = 0, dx = 0, dy = 1, solo = {job = 'search'}}, {x = 0, y = 90, z = 0, dx = 0, dy = 1, speed = 5}
  s:start(sus, 5, nil); s:update(0.05, sus, {u}, {level = 5}); local t = 0.05
  while s.suspicion < 0.5 and t < 20 do s:update(0.05, sus, {u}, {level = 5}); t = t + 0.05 end
  check('fills in some seconds, not at once', t > 0.8 and t < 5, string.format('half full after %.1f s', t))
  check('display: active, by whom, how far they see', s.view.active and s.view.by == u and u.sight.range == Search.range(5) and u.sight.half > 0.5 and abs(s.view.suspicion - s.suspicion) < 0.01)
  check('the clock stands while they think they saw something', s:clock() == 0); check('they remember the place', s.clue and s.clue.y == 90 and s.x == 0 and s.y == 90)
  see = false; local t2 = 0; while s.suspicion > 0 and t2 < 30 do s:update(0.05, sus, {u}, {level = 5}); t2 = t2 + 0.05 end
  check('it empties again when nobody sees it', t2 > 2 and t2 < 8, string.format('%.1f s', t2)); check('then the clock runs on, faster for somebody who stands still', s:clock() == 1)
  sus.speed = 0; for _ = 1, 60 do s:update(0.05, sus, {u}, {level = 5}) end; check('  ', s:clock() > 1.1)
  local n = 0; while not s:update(0.05, sus, {u}, {level = 5, air = true}) and n < 400 do n = n + 1 end; check('the helicopter fills it as well', n > 20 and n < 80, string.format('%.1f s', n * 0.05))
  s:stop({u}); check('all off afterwards', not s.view.active and s.view.suspicion == 0 and not u.sight)
  s:start(sus, 5, nil); check('touched: found', s:update(0.05, sus, {u}, {level = 5, touched = true}))
end

---------------------------------------------------------------------------------------------------
print('-- places to hide, ' .. TRIES .. ' tries each')
local PLACES = {
  {name = 'in the open on a main road', x = 8 * B + 3, y = 9.5 * B, dx = 0, dy = 1},
  {name = 'at the end of a lane between houses', x = 9 * B + 75, y = 9.5 * B, dx = -1, dy = 0},
  {name = 'in a side street', tries = 4, x = 10 * B + 2, y = 9.5 * B, dx = 0, dy = 1},
  {name = 'off the road in a park, 50 m from the road', x = 14.5 * B, y = 14.45 * B, dx = 0, dy = 1, off = true},
}
local got = {}
for i, p in ipairs(PLACES) do
  got[i] = {}
  for _, level in ipairs({1, 4, 8}) do
    local n, sum, most, scares = 0, 0, 0, 0
    local TRIES = level == 1 and p.tries and p.tries * TRIES or TRIES
    for try = 1, TRIES do
      math.randomseed(100 * i + 10 * level + try)
      local w = world({x = p.x, y = p.y, dx = p.dx, dy = p.dy, off = p.off, level = level, cars = {{p.x - 700, p.y - 500}, {p.x - 720, p.y - 500}, {p.x - 740, p.y - 500}}, garage = 6})
      do local a = math.random() * 6.28; w.S.patrol:centre(p.x + 200 * math.cos(a), p.y + 200 * math.sin(a), 0, 180) end -- they lost it 200 m from there
      local scared = false
      w.each = function(w) scared = scared or w.S.patrol.suspicion > 0.3 end
      hideFor(w)
      if w.found then n, sum = n + 1, sum + w.found else most = max(most, w.time) end
      if scared and not w.found then scares = scares + 1 end
    end
    got[i][level] = n / TRIES
    print(string.format('      %s, level %d: found %d of %d%s, %d close calls%s', p.name, level, n, TRIES, n > 0 and string.format(' after %.0f s', sum / n) or '', scares, most > 0 and string.format(', away after %.0f s at most', most) or ''))
  end
end
check('standing on the main road gets you found', got[1][1] >= 0.8 and got[1][4] >= 0.8 and got[1][8] >= 0.8)
check('a lane between houses works most of the time at low heat', got[2][1] <= 0.5 and got[2][4] <= 0.7) -- 2 to 4 of 6 at level 4, it differs from run to run
check('a side street is worth a try at low heat', got[3][1] <= 0.7, got[3][1])
check('off the road works most of the time at low heat', got[4][1] <= 0.5 and got[4][4] <= 0.5)

---------------------------------------------------------------------------------------------------
print('-- found: the chase goes on')
do
  math.randomseed(5)
  local w = world({x = 8 * B + 3, y = 9.5 * B, level = 7, cars = FAR, garage = 6}); hideFor(w)
  check('found by a car that is near', w.found and w.finder and gap(w.finder, w.sus) < 200, w.found and string.format('after %.0f s, %.0f m away', w.found, gap(w.finder, w.sus)))
  local on = w.on; w.o.off, w.sus.speed = nil, 14; w.team.noArrest = true
  w.each = function(w) if w.sus.y > 19 * B then w.sus.speed = 0 end end
  run(w, 30); local s = 0; for _, u in ipairs(w.S.units) do if not u.out and u.solo and u.solo.job == 'search' then s = s + 1 end end
  check('all of them drop the search and take part', s == 0 and w.on >= min(on, 5), w.on .. ' cars')
  local close = 0; for _, u in ipairs(w.S.units) do if not u.out and gap(u, w.sus) < 150 then close = close + 1 end end; check('and close in', close >= 2, close)
end
do -- the caller
  math.randomseed(6)
  local w = world({x = 9 * B + 75, y = 9.5 * B, off = true, level = 6, cars = FAR}); run(w, 15); w.each = function(w) w.S.patrol.suspicion = 0 end
  w.sus.x, w.sus.y = 15 * B, 5 * B + 20; w.S.patrol:call(w.sus); step(w); step(w)
  local n = 0; for _, u in ipairs(w.S.units) do if not u.out and u.solo and u.solo.clue then n = n + 1 end end
  check('a caller moves the search', abs(w.S.patrol.x - 15 * B) < 1 and w.S.patrol.radius < 200 and n >= 1, n .. ' cars go there')
end
do -- somebody reports a crime of his: the search moves there, the nearest go first, and a bad one brings more
  local function report(hard)
    math.randomseed(6)
    local w = world({x = 9 * B + 75, y = 9.5 * B, off = true, level = 6, cars = FAR}); run(w, 40); w.each = function(w) w.S.patrol.suspicion = 0 end
    local s = w.S.patrol; local wide = s.radius
    s:report({x = 15 * B, y = 5 * B + 20, z = 0, dx = 1, dy = 0}, hard); for _ = 1, 4 do step(w) end
    local n = 0; for _, u in ipairs(w.S.units) do if not u.out and u.solo and u.solo.clue and gap(u.solo.clue, {x = 15 * B, y = 5 * B + 20}) < 5 then n = n + 1 end end
    return s, n, wide, w
  end
  local s, few, wide = report(0.25); check('a report moves the search to the place of the crime', abs(s.x - 15 * B) < 1 and s.radius < wide and few >= 1, few .. ' cars go there')
  local s2, many = report(1); check('a bad one: more cars, a smaller circle', many >= 2 and many <= 4 and s2.radius < s.radius, many .. ' cars')
end
do -- nobody is arrested by a car that does not see it
  local w = world({x = 9 * B + 75, y = 9.5 * B, off = true, level = 6, cars = {{9 * B + 75, 9.5 * B - 15}}}); w.each = function(w) w.S.patrol.suspicion = 0; w.sus.speed = 0 end
  w.S.patrol.clear = function() return false end; run(w, 12); check('no arrest through a wall', w.team.arrest.meter == 0 and not w.team.caught)
end

do -- patrols of the ordinary traffic that only pass by: they have eyes as well
  local function pass(o) -- one comes the other way, 8 m beside him, and drives on. o: speed of the patrol and of him, open = nothing in between
    local s = Search.new(math.random, function() return o.open ~= false end)
    local sus = {x = 0, y = 0, z = 0, dx = 0, dy = 1, speed = o.me or 0}
    s:start({x = 0, y = -400, z = 0, dx = 0, dy = 1, speed = 0}, o.level or 2, net)
    local c = {key = 'p1', patrol = o.patrol ~= false, x = o.side or 8, y = 250, z = o.z or 0, dx = 0, dy = -1}
    local others = {{key = 'u1', patrol = false, x = 900, y = 900, z = 0, dx = 1, dy = 0}, c}
    for i = 1, 20 * 30 do
      c.y, sus.y = c.y - (o.speed or 14) / 20, sus.y + (o.me or 0) / 20
      if s:update(0.05, sus, {}, {level = o.level or 2, net = net, hideout = o.hideout, off = o.off, others = others}) then return i / 20, s.view.by and s.view.by.key end
    end
  end
  local t, by = pass({}) check('a patrol that passes by sees him', t and by == 'p1', t)
  check('also when he drives past it fast', pass({me = 40}))
  check('not through a wall', not pass({open = false}))
  check('not from the bridge above', not pass({z = 20}))
  check('not from two streets away', not pass({side = 170}))
  check('a car of the chase is not counted twice', not pass({patrol = false}))
  check('off the road in a hideout, 45 m away: it drives by', not pass({side = 45, off = true, hideout = true}))
end

---------------------------------------------------------------------------------------------------
print('-- a real map, cars that run along their line like on rails')
do
  local ok, W = pcall(dofile, 'dev_tests/world_snowy.lua')
  if not ok then print('      no map, skipped') else
    local p, g, r = {}, {}, {}
    for i, n in ipairs(W.nodes) do p[i], g[i], r[i] = {x = n[1], y = n[2], z = n[3]}, {}, n[4] end
    for _, e in ipairs(W.edges) do local d = {inNode = e[1], oneWay = e[3], drivability = e[4]}; g[e[1]][e[2]], g[e[2]][e[1]] = d, d end
    local function near(x, y, _, reach) -- the nearest road
      local best, bestD = nil, reach or 60
      for _, e in ipairs(W.edges) do
        local a, b = p[e[1]], p[e[2]]
        local ex, ey = b.x - a.x, b.y - a.y
        local t = max(0, min(1, ((x - a.x) * ex + (y - a.y) * ey) / max(0.01, ex * ex + ey * ey)))
        local d = sqrt((x - a.x - ex * t) ^ 2 + (y - a.y - ey * t) ^ 2)
        if d < bestD then best, bestD = e, d end
      end
      if best then return best[1], best[2] end
    end
    local map = Net.newNet(g, p, near, r)
    math.randomseed(11)
    local places, few, none, passed, slow, lines, wrong = 0, 0, 0, 0, 0, 0, 0
    for k = 1, 30 do
      local e = W.edges[math.random(#W.edges)]
      local sus = {x = p[e[1]].x, y = p[e[1]].y, z = p[e[1]].z, dx = 0, dy = 1, speed = 0}
      local s, units, by = Search.new(math.random, function() return false end), {}, false
      s:start(sus, 5, map)
      for i = 1, 45 * 10 do
        local t = os.clock()
        s:update(0.1, sus, units, {level = 5, net = map})
        for _, u in ipairs(units) do if (not u.solo or not u.solo.line) and not s:busy() then u.solo = {job = 'search'}; s:send(u, units) end end
        if i % 10 == 0 and #units < s:cars() then
          local x, y, z, dx, dy = s:spot(sus, units, function() return true end, function() return false end, 1)
          if x then units[#units + 1] = {x = x, y = y, z = z, dx = dx, dy = dy, id = i}; local d = gap(units[#units], sus); if d < 200 or d > 600 then wrong = wrong + 1 end end
        end
        slow = max(slow, os.clock() - t)
        for _, u in ipairs(units) do
          local l = u.solo and u.solo.line
          if l then
            u.at = l == u.on and u.at + (u.solo.pace or 15) * 0.1 or 0; u.on = l
            if u.at == 0 then lines = lines + 1 end
            u.x, u.y, u.z, u.dx, u.dy = l:at(min(u.at, l.length)); if u.at >= l.length then u.solo.line = nil end
          end
          if gap(u, sus) < 40 then by = true end
        end
      end
      places = places + 1
      if #units == 0 then none = none + 1 elseif #units < s:cars() then few = few + 1 end
      if by then passed = passed + 1 end
    end
    check(string.format('%d places: %d without any car, %d with fewer than wanted; in 45 s one came by at %d of them; %d routes', places, none, few, passed, lines), none <= places * 0.2 and wrong == 0 and passed >= places * 0.3)
    print(string.format('      slowest frame %.0f ms (with a slow stand-in for the game\'s road finder)', slow * 1000))
  end
end
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' FAILURES')
