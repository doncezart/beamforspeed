-- The dispatcher with a stand-in for the game: garage, spike layout, roadblock cars that move, strips that are pulled in, funnels.
-- run_lua.py dev_tests/dispatch_test.lua [v]   (v = say everything)
local real = require; package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local L = 'policecommand/lib/'
local dispatch, support, fleet, roadblock, heats = require(L .. 'dispatch'), require(L .. 'support'), require(L .. 'fleet'), require(L .. 'roadblock'), require(L .. 'heat')
local Path, roadline, funnel = require(L .. 'pathframe'), require(L .. 'roadline'), require(L .. 'funnel')
local V = arg[1] == 'v'
local bad; local function check(n, c) print((c and 'ok    ' or 'FAIL  ') .. n); bad = bad or not c end
local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max
local function clamp(v, a, b) return max(a, min(b, v)) end
math.randomseed(7)

---------------------------------------------------------------------------------------------------
print('-- layout of roadblocks')
-- which metres across the road a car takes, from its corners
local function cover(p, length, width) local w = support.extent(length, width, p.angle) return p.aside - w / 2, p.aside + w / 2 end
do
  local faults, n, least, kinds, share = {}, 0, 99, {}, {9, 0}
  for r = 2.5, 9, 0.25 do for _, lane in ipairs({1, -1}) do for _, why in ipairs({'wide', 'junction'}) do for _, size in ipairs({{4.9, 1.95}, {5.8, 2.3}, {7.5, 2.5}}) do for _, have in ipairs({{long = 1, short = 2}, {short = 1}, {long = 1}}) do
    local s = support.strip(r, lane, have, why, size)
    if s then
      n = n + 1; local names, used = '', {}; for _, q in ipairs(s.pieces) do kinds[q.kind] = true; used[q.kind] = (used[q.kind] or 0) + 1; names = names .. ' ' .. q.kind end
      local function fault(t) faults[#faults + 1] = string.format('%s: r %.2f lane %d %s size %.1f %s', t, r, lane, why, size[1], names) end
      local a, b = s.aside - s.length / 2, s.aside + s.length / 2
      local open = lane > 0 and a + r or r - b -- metres of road without strip
      local lo, hi = s.openAt - s.openWidth / 2, s.openAt + s.openWidth / 2
      least = min(least, open)
      if abs(open - s.openWidth) > 0.01 or lo < -r - 0.01 or hi > r + 0.01 then fault('open part is wrong') end
      if open < (why == 'wide' and 3.59 or 3.19) then fault('too little open ' .. open) end
      for k, c in pairs(used) do if c > (have[k] or 0) then fault('no such strip') end end
      local out, inner = -99, 99 -- together they cover exactly that length, without a hole
      for i, q in ipairs(s.pieces) do local f, t = (q.aside - lane * s.aside * lane) * lane - q.length / 2, (q.aside - s.aside) * lane + q.length / 2; out, inner = max(out, t), min(inner, f) if i > 1 and t < -s.length then fault('hole') end end
      if abs(out - s.length / 2) > 0.02 or abs(inner + s.length / 2) > 0.02 then fault(string.format('the pieces cover %.1f to %.1f of %.1f', inner, out, s.length)) end
      if have.short and have.long then share[1], share[2] = min(share[1], s.length / (2 * r)), max(share[2], s.length / (2 * r)) end
      if s.aside * lane <= 0 then fault('strip on the wrong side') end
      local c, d = cover(s.car, size[1], size[2])
      if hi > c + 0.01 and lo < d - 0.01 then fault('the car stands in the open part') end
      if s.car.along - size[1] / 2 < 1 then fault('the car stands on the strip') end
    end
  end end end end end
  for i = 1, min(6, #faults) do print('      ' .. faults[i]) end
  check(string.format('%d spike strips: always at least %.1f m of road next to them, the car hides behind the strip', n, least), #faults == 0 and n > 100 and kinds.long and kinds.short)
  check(string.format('they close %.0f to %.0f %% of the road', share[1] * 100, share[2] * 100), share[1] > 0.5 and share[2] < 0.75)
  check('a narrow road gets none', support.strip(3, 1, {long = 1, short = 1}, 'wide') == nil and support.strip(3, 1, {long = 1, short = 1}, 'junction') == nil)
  local line, yes, no = {}, function() return true end, function() return false end
  for k = 0, 60 do line[#line + 1] = {0, k * 20, 0} end
  local o = {free = yes, seen = no, have = {short = 1}, radius = function() return 3.6 end, junctions = {{at = 400, exits = 1}, {at = 300, exits = 0}}}
  local s = support.spikes(line, 0, 0, 25, o); check('right behind a junction with another way out', s and s.why == 'junction' and s.d > 415 and s.d < 440)
  o.junctions = {}; o.radius = function() return 3.4 end; check('narrow and no junction: no strip at all', support.spikes(line, 0, 0, 25, o) == nil)
  o.radius = function() return 5 end; s = support.spikes(line, 0, 0, 40, o); check('wide road: far enough away to react', s and s.why == 'wide' and s.d >= 280)
  local bends = {}; do local x, y, h = 0, 0, 0; for k = 0, 80 do bends[#bends + 1] = {x, y, 0}; h = h + 0.35 * (k % 6 < 3 and 1 or -1); x, y = x + math.sin(h) * 20, y + math.cos(h) * 20 end end
  check('one bend after the other: no strip', support.spikes(bends, 0, 0, 25, o) == nil)
  local clash
  for r = 2.5, 7, 0.5 do local q = support.layout({{4.9, 1.95}, {5.8, 2.3}}, r, 1); if q[2] and abs(q[1].aside - q[2].aside) < q[1].half + q[2].half and abs(q[2].along) < 4 then clash = true end end
  check('plain roadblock of two: never inside each other', not clash)
end

---------------------------------------------------------------------------------------------------
-- The stand-in for the game
---------------------------------------------------------------------------------------------------
local function straightRoad() local p = {} for i = 0, 400 do p[#p + 1] = {0, i * 20, 0} end return p end
local function windingRoad(n) -- 300 m straight, then a bend of 60 degrees, and so on
  local p, x, y, h = {{0, 0, 0}}, 0, 0, 0
  for i = 1, n or 600 do local k = i % 30; if k > 20 then h = h + 0.105 * (math.floor(i / 30) % 2 == 0 and 1 or -1) end x, y = x + math.sin(h) * 20, y + math.cos(h) * 20; p[#p + 1] = {x, y, 0} end return p end

local function world(o)
  local W = {road = o.road or straightRoad(), radius = o.radius or 4, spawns = 0, time = 0, vehicles = {}, clash = nil}
  local units, wrecks, reps = {}, {}, {}
  local events = {}
  local team = {time = 0, fled = true, events = events, lastSaid = {}}
  function team:say(t, e, u) events[#events + 1] = {time = W.time, text = t, event = e, unit = u} if V then print(string.format('      %6.1f %-16s %s', W.time, tostring(e), t)) end end
  function team:sayOnce(t, e, u) if self.time - (self.lastSaid[t] or -99) > 6 then self.lastSaid[t] = self.time self:say(t, e, u) end end
  local sus = {x = 0, y = 100, z = 0, dx = 0, dy = 1, speed = o.speed or 25, length = 4.8, width = 1.9, vx = 0, vy = 0, tele = {flat = 0}}
  local S = {units = units, wrecks = wrecks, replacements = reps, team = team, need = {speed = 25}, maxCars = o.maxCars or 5, replace = true, lost = false, heat = heats.new(o.heat or 7), habits = o.habits}
  W.S, W.sus, W.team, W.units, W.lat, W.at = S, sus, team, units, o.lat or 2, 100
  local function route(x, y, z, dx, dy, length)
    local at = roadline.progress(W.road, x, y)
    local _, ex, ey = roadline.at(W.road, at)
    local way = ex * dx + ey * dy > 0 and 1 or -1
    if o.oneWay then way = 1 end
    local pts, k = {}, 0
    for d = -way * (at % 20 == 0 and 0 or 0), length, 20 do local q = at + way * d; if q < 0 or q > (#W.road - 1) * 20 then break end local p = roadline.at(W.road, q); pts[#pts + 1] = {p.x, p.y, p.z} end
    if not pts[2] then return end
    return {nodes = {}, points = pts, length = (#pts - 1) * 20, radius = W.radius, oneWay = o.oneWay}
  end
  W.free = o.memory
  W.G = {
    spawn = function(data) W.spawns = W.spawns + 1; W.made = (W.made or 0) + 1; W.vehicles[1000 + W.made] = {shown = true, data = data}; return 1000 + W.made, data.model == 'spikestrip' and 0.3 or data.length or 4.9, 1.95 end,
    place = function(id, x, y, z, dx, dy) local v = W.vehicles[id]; assert(v and not v.shown or v.wreck, 'placed a car that is in use'); v.shown, v.wreck, v.x, v.y = true, nil, x, y; W.placed = (W.placed or 0) + 1 end,
    hide = function(id) W.vehicles[id].shown = false end, remove = function(id) assert(W.vehicles[id]); W.vehicles[id] = nil; W.removed = (W.removed or 0) + 1 end,
    command = function() end, route = route, radius = function() return W.radius end, side = function() return o.left and -1 or 1 end,
    seen = function(x, y) return (x - sus.x) ^ 2 + (y - sus.y) ^ 2 < 110 * 110 end, memory = o.memory and function() return o.memory end,
    edges = o.edges, maySpawn = function() return W.idle end,
  }
  W.desk = dispatch.new(S, W.G, o.random)
  W.tracker = Path.newTracker()
  S.suspect, S.tracker = sus, W.tracker
  function W.fill(level) -- what boxTest.lua does before the chase
    W.idle = true
    for _, c in ipairs(W.desk:garage(level or S.heat.level, S.maxCars)) do local id, l, w = W.G.spawn(c.data); W.desk:stock(id, c.kind, l, w) end
    W.idle = false; W.spawns = 0
  end
  -- one car, moved like a car: it can only turn while it rolls
  local function drive(u, x, y, v, dt)
    u.vel = u.vel or 0
    if v * u.vel < 0 then u.gear = v < 0 and 0.35 or 1.2 end -- backwards it has a push from behind, see pursuit.back
    if (u.gear or 0) > 0 and abs(u.vel) < 0.3 then u.gear = u.gear - dt; v = 0 end
    u.vel = u.vel + clamp(v - u.vel, (u.vel <= 0 and -5 or -7) * dt, (u.vel < 0 and 7 or 4) * dt)
    local rx, ry = x - u.x, y - u.y
    local angle = math.atan2(rx * u.dy - ry * u.dx, rx * u.dx + ry * u.dy)
    if u.vel < 0 or v < 0 then angle = 0 end
    local turn = clamp(angle * 1.5, -1, 1) * u.vel / 5.5 * dt
    local c, s = math.cos(turn), math.sin(turn)
    u.dx, u.dy = u.dx * c + u.dy * s, u.dy * c - u.dx * s
    u.x, u.y, u.speed = u.x + u.dx * u.vel * dt, u.y + u.dy * u.vel * dt, abs(u.vel)
  end
  function W.pose(at, lat) local p, dx, dy = roadline.at(W.road, at); return p.x + dy * lat, p.y - dx * lat, dx, dy end
  function W.step(dt)
    W.time, team.time = W.time + dt, team.time + dt
    -- the suspect follows the road at its own offset
    if W.steer then W.steer(W, dt) end
    W.at = W.at + sus.speed * dt
    local ox, oy = sus.x, sus.y
    sus.x, sus.y, sus.dx, sus.dy = W.pose(W.at, W.lat)
    sus.vx, sus.vy = (sus.x - ox) / dt, (sus.y - oy) / dt
    if abs(sus.vx) + abs(sus.vy) > 200 then sus.vx, sus.vy = sus.dx * sus.speed, sus.dy * sus.speed end
    if not W.points or W.time - W.points > 0.5 then W.points = W.time; local r = route(sus.x, sus.y, 0, sus.dx, sus.dy, 320); W.tracker:setRoad(r.points, W.radius) end
    W.tracker:update(sus.x, sus.y, 0, sus.dx, sus.dy, sus.speed, dt)
    for _, u in ipairs(units) do if not u.gone then
      if u.joining then u.joining = u.joining - dt if u.joining <= 0 then u.joining = nil u.vel = u.start end end
      u.s = u.s or 0
    end end
    W.desk:update(dt)
    for _, u in ipairs(units) do if not u.out and not u.joining then
      local solo = u.solo
      if solo and (solo.job == 'post' or solo.job == 'gate') then
        u.path = nil; solo.time = solo.time + dt
        local x, y, z, v, push, text = roadblock.post(team, u, units, sus, W.tracker, {hazards = W.desk:hazards(), lost = S.lost}, dt)
        assert(x == nil or x == x and y == y and v == v and type(text) == 'string')
        if x then u.aimX, u.aimY, u.wantSpeed, u.text = x, y, v, text; drive(u, x, y, v, dt) else u.solo = nil; u.freed = W.time end
      elseif u.script then u.script(u, dt)
      elseif u.freed then local at = roadline.progress(W.road, u.x, u.y); local x, y = W.pose(at + 12, 2); drive(u, x, y, W.sus.speed, dt) -- off after it
      elseif o.pack ~= false then -- follow the suspect, not perfectly
        if solo and (solo.job == 'lead' or solo.job == 'side') then if sqrt((u.x - sus.x) ^ 2 + (u.y - sus.y) ^ 2) < 90 or (u.x - sus.x) * sus.dx + (u.y - sus.y) * sus.dy < 0 then u.solo = nil end drive(u, u.x + u.dx * 9, u.y + u.dy * 9, 0, dt)
        else
          local at = roadline.progress(W.road, u.x, u.y); local gone = W.at - at
          local v = gone > 0 and min(u.power.fast * 20 + 24, sus.speed + (gone - 15 * u.seat) * 0.2) or 0
          u.at = at + max(0, v) * dt; u.x, u.y, u.dx, u.dy = W.pose(u.at, 1); u.speed, u.vel = max(0, v), max(0, v)
        end
      end
      if W.watch then W.watch(u) end
    end end
    local h = W.desk:hazards()
    for i, d in ipairs(h) do assert(d.half > 0 and abs(d.dx ^ 2 + d.dy ^ 2 - 1) < 1e-3 and (d.kind == 'strip' or d.kind == 'car')) end
  end
  function W.run(t, stop) for _ = 1, t * 30 do W.step(1 / 30) if stop and stop() then return true end end end
  function W.said(e) local n, last = 0, nil for _, v in ipairs(events) do if v.event == e then n, last = n + 1, v end end return n, last end
  return W
end
local function unit(W, slot, kind, at, lat, speed) local x, y, dx, dy = W.pose(at, lat); local u = W.desk:join(slot, kind, x, y, 0, dx, dy); u.joining, u.speed, u.vel = nil, speed or 0, speed or 0; return u end

---------------------------------------------------------------------------------------------------
print('-- the garage')
do
  for level = 1, 5 do
    local n, l = {}, fleet.garage(level, 10); for _, k in ipairs(l) do n[k] = (n[k] or 0) + 1 end
    if V then print('      ' .. level .. ': ' .. table.concat(l, ', ')) end
    local block, off = 0, 0; for k, c in pairs(n) do if (fleet.KINDS[k].block or 0) > 0 then block = block + c end if fleet.KINDS[k].power.offroad >= 0.5 then off = off + c end end
    check('heat ' .. level .. ': something for blocks, for dirt and for speed', block > 0 and off > 0 and (n.interceptor or 0) + (n.fast or 0) > 1 and (level > 2 or (n.cruiser or 0) + (n.sedan or 0) + (n.interceptor or 0) >= 2))
  end
  local W = world({heat = 3}); local list = W.desk:garage(3, 5); local strips = 0; for _, c in ipairs(list) do assert(c.data.model) if c.kind == 'long' or c.kind == 'short' then strips = strips + 1 end end
  check(string.format('%d cars and %d strips', #list - strips, strips), #list == 13 and strips == 3)
  W = world({heat = 3, memory = 4.4}); check('little memory: ' .. #W.desk:garage(3, 5) - 3 .. ' cars', #W.desk:garage(3, 5) - 3 == 8)
  W = world({heat = 5, memory = 1}); check('hardly any memory: still enough for a whole chase', #W.desk:garage(5, 6) - 3 == 9)
  for level = 3, 10 do
    local side = 0; for i, k in ipairs(fleet.garage(heats.tier(level), 9)) do if fleet.weight(k, heats.tier(level), {role = 'side'}, {}) > 0 then side = side + 1 end end
    check('heat ' .. level .. ': ' .. side .. ' cars for side roads, also with little memory', side >= (level >= 5 and 2 or 1))
  end
  W = world({heat = 3}); W.fill(); for i = 1, 3 do unit(W, i, W.desk:choose(), 60 - i * 10, 1) end
  check('names and teams', W.units[1].name == 'Alpha 1' and W.units[3].name == 'Alpha 3' and W.units[1].lead and not W.units[2].lead and dispatch.newUnit(1, nil, 'suv', 5, 2, 6).name == 'Bravo 2' and W.units[1].officer.speed and W.units[1].power.fast)
  W.units[1].out = true; W.desk:leaders(); check('the next one leads when the leader is out', W.units[2].lead and not W.units[1].lead)
  W.desk:reset(); local shown = 0; for _, v in pairs(W.vehicles) do if v.shown then shown = shown + 1 end end
  check('after the chase everything is in the garage, nothing new needed', #W.desk.hidden == 13 and shown == 0 and #W.units == 0 and #W.desk:garage(3, 5) == 0)
  local more = #W.desk:garage(9, 5); check('another heat: ' .. more .. ' other cars, ' .. (W.removed or 0) .. ' old ones go', more > 0 and #W.desk.hidden + more <= 19)
  -- out of a side road: heavy cars with a bar in front, the really big ones only at the top
  local BIG, ok, seen = {armored = true, bulldog = true, plough = true}, true, {}
  for level = 1, 5 do
    local ready = 0; for _, k in ipairs(fleet.garage(level, 10)) do if fleet.weight(k, level, {role = 'side'}, {}) > 0 then ready = ready + 1 end end
    if ready < 1 then ok = false end
    for i = 0, 200 do local k = fleet.choose(level, {role = 'side', speed = 50}, {}, nil, function() return i / 200.01 end); local c = fleet.KINDS[k]; seen[level .. k] = true
      if not c.bar or c.power.heavy < 0.6 or BIG[k] and level < 4 or c.model == 'md_series' and level < 5 then ok = false print('      ' .. level .. ' ' .. k) end end
    local all = {}; for k in pairs(fleet.KINDS) do all[k] = 1 end; local k = fleet.nearest(level, {role = 'side'}, all); if BIG[k] and level < 4 or not fleet.KINDS[k].bar then ok = false end
  end
  check('out of a side road: only heavy ones with a bar, one ready at every heat', ok and seen['5plough'] and seen['5bulldog'] and seen['3van'] and fleet.nearest(5, {role = 'side'}, {highway = 3, super = 2, interceptor = 1}) == nil)
end

print('-- the garage of the city')
do
  local ROUGH, HEAVY, seen, mixes = {ranger = 1, extcab = 1, crewcab = 1, offroader = 1}, {heavy = 1, crewcab = 1, offroader = 1}, {}, {}
  local function made(free, ratio, seed)
    math.randomseed(seed) for _ = 1, 5 do math.random() end
    local W = world({heat = 10, memory = free}); W.S.patrols, W.S.ratio, W.S.maxCars = 3, ratio, 10; W.fill()
    local l = {} for _, c in ipairs(W.desk.hidden) do if c.car ~= 'long' and c.car ~= 'short' then l[#l + 1] = c.car end end return l, W
  end
  for _, free in ipairs({2.1, 4, 6}) do for _, ratio in ipairs({160, 467}) do
    local good, size = true, 0
    for seed = 1, 12 do
      local l, W = made(free, ratio, seed); local n, rough, heavy, first = {}, 0, 0, 99
      for i, k in ipairs(l) do n[k] = (n[k] or 0) + 1 seen[k] = true rough, heavy = rough + (ROUGH[k] and 1 or 0), heavy + (HEAVY[k] and 1 or 0) if (fleet.KINDS[k].fast or 0) >= 1 then first = min(first, i) end end
      if not n.ram or rough < 1 or heavy < 1 or ratio > 250 and (not n.super or first > 4) then good = false print('      ' .. table.concat(l, ', ')) end
      if #l > 9 and free - #l * 0.3 < 1 then good = false end
      size = #l; mixes[free .. ratio .. table.concat(l, ' ')] = true
      if seed == 1 then print(string.format('      %.1f GB, %d hp/t: %s', free, ratio, table.concat(l, ', '))) end
    end
    check(string.format('%.1f GB, player %d hp per tonne: %d cars, a ram unit, a heavy one, one for the dirt%s', free, ratio, size, ratio > 250 and ', the Civetta among the first' or ''), good and size == (free < 5 and 9 or 16))
  end end
  local n = 0 for _ in pairs(mixes) do n = n + 1 end check('another mix at every start: ' .. n .. ' of 72', n > 40)
  check('the new ones are met', seen.custom and seen.widebody and seen.crewcab and seen.extcab and seen.offroader and seen.super and seen.fast and seen.coupe and seen.muscle and seen.unmarked)
  local ok, used = true, {} for i = 1, dispatch.SEATS do local name = dispatch.nameOf(i) if used[name] or dispatch.seatOf(name) ~= i then ok = false end used[name] = true end check('names for all 14 seats, up to ' .. dispatch.nameOf(14), ok and dispatch.nameOf(14) == 'Delta 2' and dispatch.nameOf(12) == 'Charlie 4')
  do local l, W = made(8, 467, 1) check('8 GB: all 17, and whoever asks again gets no more', #l == 17 and #W.desk:garage(10, 10) == 0) end
  do -- the computer cannot keep up: fewer at once, but never less than eight at heat 10
    local _, W = made(8, 467, 1); W.S.heat.level = 10; local all = W.desk:most(); W.S.fewer = 2; local two = W.desk:most(); W.S.fewer = 9; local least = W.desk:most(); W.S.fewer = nil
    check(string.format('thinned out: %d, %d, at least %d at once', all, two, least), all == 14 and two == 12 and least == 8 and W.desk:most() == 14)
  end
  -- when it is serious the weak ones stay at home
  local _, W = made(6, 467, 3); local weak = 0
  for i = 1, 7 do local k = W.desk:choose() if fleet.weak(k, 10) then weak = weak + 1 end unit(W, i, k, W.at - 12 * i, 1) end
  check('heat 10: no ordinary patrol car while there is something better', weak == 0)
  W = world({heat = 9}); W.vehicles[899] = {} W.desk:stock(899, 'cruiser', 5, 2); unit(W, 1, 'cruiser', W.at - 150, 1); W.vehicles[900] = {} W.desk:stock(900, 'highway', 5, 2); W.G.seen = function() return false end; W.units[1].s = -150; W.desk.swapIn = 0; W.desk:review(5, 1); check('a weak one is swapped out as soon as nobody sees it', W.units[1].gone)
  W = world({heat = 9}); for i = 1, 5 do W.vehicles[901 + i] = {} W.desk:stock(901 + i, 'highway', 5, 2) unit(W, i, 'highway', W.at - 12 * i, 1) end W.vehicles[901] = {} W.desk:stock(901, 'cruiser', 5, 2)
  W.units[6] = {out = true, car = 'custom', x = 0, y = -900, id = 1}; W.sus.y = 100
  W.G.seen = function() return true end; local first = W.desk:choose(); W.team.time = 13; local later = W.desk:choose(); check('a better one is a wreck that comes back soon: they wait for it, but not for ever', first == nil and later == 'cruiser')
  -- the power they get
  local all = true for id, k in pairs(fleet.KINDS) do if (k.fast or 0) >= 0.5 then for tier = 2, 5 do local got, want = fleet.strength(id, tier, 467) if got < want * 0.92 or got < 467 * 1.04 or got > 467 * 1.45 then all = false print('      ' .. id, tier, got, want) end end end end
  check('against 700 hp and 1500 kg every pursuit car is stronger, none more than 1.45 times', all)
end

---------------------------------------------------------------------------------------------------
print('-- spikes')
local always = function(v) return function() return v end end
local function trap(o) -- a world with a spike trap on the way
  o.random = always(0.6); o.pack = false; local W = world(o); W.S.replace = false; W.fill(); W.tracker:setRoad(W.road, W.radius); W.run(0.5); if o.spikes == false then W.desk.poor = 99; W.desk.random = always(0.75); if o.rush then W.desk.random = always(0.1); W.desk.funnel = function() return false end end assert(W.desk:roadblock()) else W.desk.spikesIn = 0; assert(W.desk:spikes()) end W.run(1); W.site = W.desk.sites[1]
  W.desk.roadblock = function() return false end; W.desk.spikes, W.desk.sideRoad, W.S.replace = W.desk.roadblock, W.desk.roadblock, false; return W -- one at a time
end
for _, name in ipairs({'straight', 'bends'}) do
  local W = trap({heat = 5, road = name == 'bends' and windingRoad() or nil}); local site = W.site
  local cop = unit(W, nil, W.desk:choose(), W.at - 20, 1); cop.script = function(u, dt) u.at = (u.at or W.at - 20) + W.sus.speed * dt; u.x, u.y, u.dx, u.dy = W.pose(u.at, -2) u.speed = W.sus.speed end
  check(name .. ': spikes out', W.said('spikes_set') == 1 and #W.desk.strips >= 1 and #W.desk.strips == #site.strips); local h = W.desk:hazards()
  check(name .. ': hazards list the strip and the car, and where the road is open', (function() local n, cars = 0, 0; for _, e in ipairs(h) do if e.kind == 'strip' then n = n + 1; if e.seat ~= site.cars[1].seat or e.gap >= 0 or e.width < 3.1 then return false end else cars = cars + 1; if e.gap >= 0 then return false end end end return n == #site.strips and cars == 1 end)())
  local over, passedAt, copAt; local along = function(u) return (roadblock.at(site, u.x, u.y)) end
  W.watch = function() local s = W.desk.strips[1]; if s then over = min(over or 99, (s.x - cop.x) * s.dx + (s.y - cop.y) * s.dy - 2.4) end if not passedAt and along(W.sus) > -3 then passedAt = W.time; W.sus.tele.flat = 2 end end
  W.run(40, function() return W.said('strip_clear') > 0 end)
  check(name .. string.format(': pulled in before the car behind it gets there (%.1f m to spare)', over or -9), W.said('strip_clear') == 1 and #W.desk.strips == 0 and over and over > 5)
  W.run(2); check(name .. ': and it worked', W.said('spikes_hit') == 1 and W.said('spikes_missed') == 0)
  W.run(12); check(name .. ': the car joins the chase', site.cars[1].solo == nil and site.done)
end
do
  local W = trap({heat = 5}); local site, strip = W.site, W.desk.strips[1]; local u = site.cars[1]
  W.run(60, function() return site.eta < 0.3 end); u.x, u.y = u.x + 5, u.y + 5; u.vel = 0 -- the suspect rams it away
  local passed, gone; W.run(20, function() if site.passed and not passed then passed = W.time; local h = W.desk:hazards(); check('knocked away: the strip stays a hazard', #h >= 1 and h[1].kind == 'strip') end if passed and #W.desk.strips == 0 then gone = W.time return true end end)
  check(string.format('nobody holds it: gone after %.1f s', gone and gone - passed or -1), gone and gone - passed > 3.5 and gone - passed < 5)
  W = trap({heat = 5}); site = W.site; W.steer = function(w) if site.away < 90 then w.sus.speed = max(0.1, w.sus.speed - 0.4) end end
  W.run(40, function() return W.said('strip_clear') > 0 end); check('it stops in front of the strip: taken in, the car goes for it', W.said('strip_clear') == 1 and site.cars[1].solo == nil and not site.passed)
  W = trap({heat = 5}); site = W.site; W.run(4); W.road = {}; for i = 0, 300 do W.road[#W.road + 1] = {i * 20 - 100, W.sus.y, 0} end W.at = 100; W.points = nil; W.tracker = Path.newTracker(); W.S.tracker = W.tracker
  local ok = W.run(15, function() return #W.desk.strips == 0 end); check('it turned off: strip in after ' .. string.format('%.0f s, no "got round it"', W.time - 5.5), ok and W.said('spikes_missed') == 0)
  W = trap({heat = 5, left = true}); local _, l = roadblock.at(W.site, W.desk.strips[1].x, W.desk.strips[1].y); check('they drive on the left here: that is where the strip is', l < 0)
  W = trap({heat = 5}); site = W.site; u = site.cars[1]; local ux, uy = u.x, u.y; W.steer = function(w) if site.eta < 3 then w.lat = max(-2.2, w.lat - 0.12) end end
  W.run(40, function() return W.said('spikes_missed') > 0 or W.said('spikes_hit') > 0 end); check('steers over to the open side: gets past, nobody closes it', W.said('spikes_missed') == 1 and abs(u.x - ux) < 6)
  check('the next strip has to wait', heats.PLAN[5].rest >= 90 and heats.PLAN[10].rest >= 60)
  W = trap({heat = 5}); site = W.site; local own = unit(W, nil, W.desk:choose(), W.at + 60, -2); own.script = function(c, dt) c.at = (c.at or W.at + 60) + 25 * dt; c.x, c.y, c.dx, c.dy = W.pose(c.at, -2); c.speed = 25 end
  own.x, own.y = own.x, own.y; own.script = function(c, dt) c.at = (c.at or W.at + 60) + 25 * dt; c.x, c.y, c.dx, c.dy = W.pose(c.at, 2); c.speed = 25 end
  local gap; W.run(30, function() if #W.desk.strips == 0 then gap = (site.y - own.y) return true end end); check(string.format('own car in front of the suspect: strip in %.0f m before it', gap or -1), gap and gap > 5)
end

---------------------------------------------------------------------------------------------------
print('-- roadblocks move')
local open = function() return false, false end; local left, right, walls = function() return true, false end, function() return false, true end, function() return true, true end
do -- the static kind
  local W = trap({heat = 7, radius = 7, lat = 3, spikes = false}); local site = W.site; local far = 0; local start = {}
  for i, u in ipairs(site.cars) do start[i] = {u.x, u.y} end; W.steer = function(w, dt) if site.eta < 7 then w.lat = w.lat + clamp(0.5 - w.lat, -1.5 * dt, 1.5 * dt) end end
  W.watch = function(u) for i, o in ipairs(site.cars) do if o == u and not site.passed then far = max(far, sqrt((u.x - start[i][1]) ^ 2 + (u.y - start[i][2]) ^ 2)) end end end
  local ready; W.run(60, function() ready = ready or site.cars[1].ready; return site.passed end)
  check(string.format('static, %d cars: does not move until it is past (%.2f m), engines up before that', #site.cars, far), site.kind == 'static' and #site.cars == 2 and far < 0.05 and ready)
end
for _, case in ipairs({{name = '10 m road', radius = 5, lat = 2}, {name = '10 m, left-hand traffic', radius = 5, lat = -2, left = true}, {name = '8 m, open ground', radius = 4, lat = 2, edges = open}, {name = '8 m, wall on the left', radius = 4, lat = 2, edges = left}, {name = '14 m', radius = 7, lat = 3},
  {name = '8 m, fast', radius = 4, lat = 2, edges = open, speed = 45}, {name = '10 m, slow', radius = 5, lat = 2, edges = open, speed = 14}}) do
  local W = trap({heat = 5, radius = case.radius, lat = case.lat, left = case.left, edges = case.edges, speed = case.speed, spikes = false, rush = true}); local site = W.site; local u = site.cars[1]
  local function gap() local _, l = roadblock.at(site, u.x, u.y); return max(0, abs(l - W.lat) - roadblock.half(site, u)) end
  local far = site.kind == 'anticipating' and gap() or -1; local x, y = u.x, u.y; local _, before = roadblock.lane(site); local launched, revs
  W.run(60, function() if u.ready and not launched then revs = true end if not launched and u.launch then launched = site.eta end return site.eta < 0.25 end); local near, still = gap(), u.speed
  local ahead = (u.x - x) * u.dx + (u.y - y) * u.dy
  W.run(60, function() return site.passed end); local t0 = W.time; local rest; W.run(4, function() rest = rest or roadblock.toClear(site, u) and abs(roadblock.toClear(site, u)) < 0.3 and W.time - t0; return rest end)
  local _, l = roadblock.at(site, u.x, u.y); local side = (u.dx * site.dy - u.dy * site.dx) > 0 and 1 or -1; local edge = l * side + roadblock.half(site, u) - site.radius
  check(string.format('anticipating, %s: %.1f m free in front of it, %.1f m when the suspect is there; engine up, goes %.1f s before, %.1f m forward; then on to the far side in %.1f s, nose %.1f m over the edge, %.1f m free behind it', case.name, far, near, launched or -1, ahead, rest or 99, edge, before or -1),
    far > 0.8 and near < 0.7 and still < 2.5 and revs and launched and launched < 3.4 and ahead > 0.8 and rest and rest < 2 and before and before >= support.LEAST - 0.05 and edge < (case.edges and 3.6 or 0.6))
end
do
  local W = trap({heat = 5, radius = 5, lat = 2, spikes = false, rush = true}); local site = W.site; local u = site.cars[1]; local side = select(2, roadblock.at(site, u.x, u.y)) > 0 and 1 or -1
  check('narrow between walls: never the kind that drives forward', support.lunge({4.9, 1.95}, 2.75, 1, true, true) == nil and support.lunge({4.9, 1.95}, 3, 1, false, false) == nil)
  local n, least = 0, 99; for r = 2.5, 9, 0.25 do for _, lane in ipairs({1, -1}) do for a = 1, 3 do for b = 1, 3 do local L1, R1 = ({true, false})[a], ({true, false})[b]; local p = support.lunge({5.2, 2}, r, lane, L1, R1)
    if p then n = n + 1; local lo, hi = -r, r; if p.rest > 0 then hi = p.rest - p.half else lo = p.rest + p.half end least = min(least, hi - lo); assert(p.close * p.side < p.aside * p.side and p.rest * p.side < p.close * p.side + 0.01, 'goes forward all the way') end end end end end
  check(string.format('%d places for it: always %.1f m or more behind its tail afterwards', n, least), n > 100 and least >= support.LEAST - 0.01)
end

---------------------------------------------------------------------------------------------------
print('-- roadblocks clear the road at once, static ones backwards, anticipating ones forward; the pursuers do not slow down for it')
local Hazards = require(L .. 'hazards')
-- do these two cars touch? Corners of one inside the other, both ways
local function touch(a, b)
  local function inside(p, q) for _, k in ipairs({-0.5, 0, 0.5}) do for _, w in ipairs({-0.5, 0, 0.5}) do
    local x, y = p.x + p.dx * p.length * k + p.dy * p.width * w - q.x, p.y + p.dy * p.length * k - p.dx * p.width * w - q.y
    if abs(x * q.dx + y * q.dy) < q.length / 2 and abs(x * q.dy - y * q.dx) < q.width / 2 then return true end end end end
  return inside(a, b) or inside(b, a)
end
for _, case in ipairs({{name = '8 m road', radius = 4, heat = 5}, {name = '8 m, open ground', radius = 4, heat = 5, edges = open}, {name = '8 m, wall behind it', radius = 4, heat = 5, edges = right}, {name = '8 m, walls on both sides', radius = 4.2, heat = 5, edges = walls},
  {name = '10 m, two cars', radius = 5, heat = 7, edges = open}, {name = '10 m, two cars, walls', radius = 5, heat = 7, edges = walls}, {name = '14 m, two cars', radius = 7, heat = 9, edges = walls}, {name = '5.5 m, open ground', radius = 2.75, heat = 5, edges = open},
  {name = '5.5 m, wall on the left', radius = 2.75, heat = 5, edges = left}, {name = '5.5 m, wall on the right', radius = 2.75, heat = 5, edges = right}, {name = '6.6 m, walls', radius = 3.3, heat = 5, edges = walls}, {name = 'bends', radius = 4, heat = 5, road = windingRoad(), edges = open},
  {name = '8 m, 70 m apart', radius = 4, heat = 5, back = 70, edges = open}, {name = '10 m, two cars, 80 m apart', radius = 5, heat = 7, back = 80, edges = open}, {name = '5.5 m, 60 m apart', radius = 2.75, heat = 5, back = 60, edges = open},
  {name = 'forward, 8 m, open ground', radius = 4, heat = 5, edges = open, rush = true}, {name = 'forward, 10 m, walls', radius = 5, heat = 5, edges = walls, rush = true}, {name = 'forward, bends', radius = 4, heat = 5, road = windingRoad(), edges = open, rush = true}, {name = 'forward, 60 m apart', radius = 5, heat = 5, back = 60, rush = true}}) do
  local narrow = case.radius < 3.2 or case.edges == walls and case.radius < 5.5 -- only at the highest heat
  local W = trap({heat = narrow and 9 or case.heat, radius = case.radius, road = case.road, spikes = false, edges = case.edges, rush = case.rush}); local site = W.site
  local cops, hits, slowest, first = {}, 0, 99, nil
  for i = 1, 2 do -- two pursuers, driving like tactics.lua lets them: hazards.approach, and nothing else tells them to brake
    local u = unit(W, nil, W.desk:choose(), W.at - (case.back or 42) * i, 1); cops[i] = u; u.lat, u.at, u.speed = 1, W.at - (case.back or 42) * i, W.sus.speed
    u.script = function(c, dt)
      local traps = Hazards.place(c.traps or {}, W.desk:hazards(), c.x, c.y, function(x, y) local at = roadline.progress(W.road, x, y); local p, dx, dy = roadline.at(W.road, at); return at, (x - p.x) * dy - (y - p.y) * dx, dx, dy end); c.traps = traps
      local next, want, v = Hazards.next(traps, c.at, c.length, c.seat), 1, W.sus.speed
      if next then local l, top = Hazards.approach(next, c.at, c.lat, c.speed, c.length, c.width, 0.9); want = l or want; v = min(v, top) end
      c.lat = c.lat + clamp(want - c.lat, -3 * dt, 3 * dt)
      c.speed = c.speed + clamp(v - c.speed, -8 * dt, 5 * dt); c.at = c.at + c.speed * dt; c.x, c.y, c.dx, c.dy = W.pose(c.at, c.lat)
      local along = roadblock.at(site, c.x, c.y); if along > -90 and along < 12 then slowest = min(slowest, c.speed) end
      for _, o in ipairs(site.cars) do if touch(c, o) and not (o.hit and o.hit > W.time - 2) then o.hit = W.time; hits = hits + 1 end end
    end
  end
  local width = (roadblock.passage(site))
  W.steer = function(w) if site.eta < 3 then local m, wd = roadblock.passage(site); if wd > 2 then w.lat = w.lat + clamp(m - w.lat, -0.2, 0.2) end end end
  W.run(60, function() return site.passed end); local t0 = W.time; local through, joined, forward, backed
  W.watch = function(u) if u.solo and u.solo.site == site then
    if u.solo.move == 'ahead' and not through and not forward then for _, c in ipairs(cops) do local a = roadblock.at(site, c.x, c.y); if a < 0 and a > -40 then forward = true end end end
    if u.solo.move == 'off' then backed = backed or W.time - t0 end end end
  W.run(25, function() local all = true for _, c in ipairs(cops) do if (roadblock.at(site, c.x, c.y)) < 8 then all = false end end if all and not through then through = W.time - t0 end
    local free = true for _, u in ipairs(site.cars) do if u.solo then free = false end end if free and not joined then joined = W.time - t0 end return through and joined end)
  local best = ((case.back or 42) * 2 + 10) / W.sus.speed
  check(string.format('%s: %d car(s), both through after %.1f s (%.1f without any roadblock), never below %.0f of %.0f km/h, clears %s, gone after %.1f s, %d bumps', case.name, #site.cars, through or 99, best, slowest * 3.6, W.sus.speed * 3.6, backed and string.format('after %.1f s', backed) or 'not needed', joined or 99, hits),
    through and joined and through < best + 1.5 and slowest > 0.6 * W.sus.speed and joined < 16 and hits == 0 and not forward and (not backed or backed < 0.1) and (site.kind == 'anticipating') == (case.rush or false))
end
do -- one that is wedged in: nobody runs into it
  local W = trap({heat = 9, radius = 2.75, spikes = false, edges = open}); local site = W.site; local u = site.cars[1]
  W.watch = function(o) if o == u and u.solo and u.solo.move == 'off' then u.vel, u.speed = 0, 0; u.x, u.y = u.keepX or u.x, u.keepY or u.y; u.keepX, u.keepY = u.x, u.y end end
  W.run(60, function() return site.passed end); W.run(1); check('wedged in: for the first second they count on it', roadblock.lane(site) ~= nil); W.run(2)
  check('then they are told that it does not move', roadblock.lane(site) == nil and (u.solo == nil or u.solo.jammed))
end
do
  local n, faults = 0, 0
  for r = 2.5, 9, 0.25 do for _, lane in ipairs({1, -1}) do for _, l in ipairs({true, false, 'nil'}) do for _, g in ipairs({true, false, 'nil'}) do for _, cars in ipairs({{{4.9, 1.95}}, {{4.9, 1.95}, {5.2, 2.0}}, {{5.8, 2.3}, {7.5, 2.5}}, {{7.5, 2.5}}}) do
    local L1, R1 = l, g; if l == 'nil' then L1 = nil end if g == 'nil' then R1 = nil end
    local q = support.layout(cars, r, lane, L1, R1); local lo, hi = -r, r
    for _, p in ipairs(q) do if p.nose > 0 then lo = max(lo, p.rest + p.half) else hi = min(hi, p.rest - p.half) end end
    n = n + 1; if hi - lo < 2.85 and 2 * r > 5.4 then faults = faults + 1; if faults < 5 then print('      ', r, lane, tostring(L1), tostring(R1), #cars, #q, hi - lo) end end
  end end end end end
  check(string.format('%d layouts: backing up always leaves a lane in front of the noses (%d do not)', n, faults), faults == 0)
end
do
  local W = trap({heat = 5, spikes = false}); local site = W.site; local u = site.cars[1]
  W.run(60, function() return site.passed end); local t0 = W.time; W.run(15, function() return not u.solo end)
  check(string.format('nobody behind: out of the way in %.1f s, in line with the road', W.time - t0), W.time - t0 < 6 and u.dx * site.dx + u.dy * site.dy > 0.9); check('says that it got past', W.said('roadblock_passed') == 1)
end

---------------------------------------------------------------------------------------------------
print('-- best place')
do
  local free, unseen = function() return true end, function() return false end
  local pts = straightRoad(); local o = {free = free, seen = unseen}
  local b = support.block(pts, 0, 100, 20, o); check('a straight road: seen from far away, so only for want of anything better', b and b.poor and b.sight >= 200)
  o.radius = function() return 2.75 end; check('a narrow road: none', support.block(pts, 0, 0, 20, o) == nil); o.bridge = true; check('a narrow road when they are desperate: yes', support.block(pts, 0, 0, 20, o) ~= nil); o.bridge = nil
  o.edges = function() return true, true end; o.radius = function() return 5 end; check('a bridge: none', support.block(pts, 0, 0, 20, o) == nil); o.bridge = true; check('a bridge at the highest heat: yes', support.block(pts, 0, 0, 20, o) ~= nil); o.bridge, o.edges, o.radius = nil, nil, nil
  o.junctions = {270}; b = support.block(pts, 0, 0, 20, o); check('not right at a junction', abs(b.d - 270) >= 30); o.junctions = nil
  local tight = {}; do local x, y, h = 0, 0, 0; for i = 0, 500 do tight[#tight + 1] = {x, y, 0}; local k = i % 24; if k >= 19 then h = h + 0.32 * (math.floor(i / 24) % 2 == 0 and 1 or -1) end x, y = x + math.sin(h) * 20, y + math.cos(h) * 20 end end -- a bend of 90 degrees every 480 m
  local n, late, soonest, longest = 0, 0, 999, 0
  for y = 100, 8000, 130 do local p = roadline.at(tight, y); local s = support.block(tight, p.x, p.y, 25, o); if s then n = n + 1; soonest, longest = min(soonest, s.sight), max(longest, s.sight); if s.sight <= 105 then late = late + 1 end end end
  check(string.format('a tight bend every 480 m: %d of %d places can only be seen from less than 105 m (between %d and %d m)', late, n, soonest, longest), n > 55 and late > n * 0.9 and soonest >= 22)
  o.clear = function(ax, ay, az, bx, by) return not (ay < 500 and by > 500) end; b = support.block(pts, 0, 100, 20, o); check(string.format('a hill at 500 m: right behind it (%.0f)', b.y), b.y > 515 and b.y < 580 and not b.poor)
  local w = windingRoad()
  local fine = true; local function yes() return true end local function no() return false end
  for y = 100, 9000, 130 do local p = roadline.at(w, y); local x, yy, _, dx, dy, d = support.ahead(w, p.x, p.y, 22, 2, yes, no); if x then local _, ex, ey = roadline.at(w, y + d); local _, fx, fy = roadline.at(w, y + d + 35); if ex * dx + ey * dy < 0.99 or fx * dx + fy * dy < 0.95 then fine = false end end end
  check('fresh cars ahead face the right way, never in a bend', fine); local short = {}; for i = 0, 18 do short[#short + 1] = {0, i * 20, 0} end check('not when the road ends soon', support.ahead(short, 0, 0, 20, 2, yes, no) == nil)
  local W = world({heat = 5, oneWay = true, random = always(0.99)}); W.fill(); W.run(1); W.desk:fresh({wait = 0}); local wrong; for _, u in ipairs(W.units) do if u.dx * W.sus.dx + u.dy * W.sus.dy < 0 then wrong = true end end; check('one-way road: nobody is put there against the traffic', not wrong)
end

do -- on a long straight it waits a moment for a better place
  local W = world({heat = 5, random = always(0.99), pack = false}); W.fill(); W.S.replace = false; W.run(0.5); local n = 0; while n < 20 and not W.desk:roadblock() do n = n + 1 end check('on a straight it hopes for something better, but not for ever: ' .. n .. ' times', n == 5)
end

do -- a fresh car does not appear in front of the pack
  local worst, n, late = 99, 0, 0
  for k = 1, 30 do
    local W = world({heat = 7, random = always(0.99), pack = false}); W.fill(); W.S.replace = false; W.desk.roadblock = function() return false end; W.desk.spikes, W.desk.sideRoad = W.desk.roadblock, W.desk.roadblock
    W.run(20); local pack = {}
    for i = 1, 3 do local at = W.at - 60 - k * 9 - i * 14; pack[i] = unit(W, i, W.desk:choose(), at, 1, 30); pack[i].script = function(u, dt) at = at + 30 * dt; u.x, u.y, u.dx, u.dy = W.pose(at, 1); u.speed = 30 end end
    W.sus.speed = 24
    local r, before, tries = {wait = 0}, #W.desk.sent, 0
    while tries < 12 and not W.desk:fresh(r) do tries = tries + 1; W.run(1) end
    if #W.desk.sent > before then n = n + 1; late = max(late, tries); local s = W.desk.sent[#W.desk.sent]
      for _, u in ipairs(pack) do local d = s.y - u.y; if d > 0 and s.y < W.sus.y then worst = min(worst, d / 30) end end end
  end
  check(string.format('%d fresh cars behind a pack at 108 km/h: never closer than %.1f s in front of it, at most %d s later', n, worst, late), n == 30 and worst >= 3)
end

---------------------------------------------------------------------------------------------------
print('-- funnel')
do
  local plan = funnel.plan
  funnel.plan = function(g, p, nodes, x, y, speed, o) assert(o.cars >= 1 and o.free and o.seen); return {trap = {x = 0, y = y + 400, z = 0, dx = 0, dy = 1, d = 400}, gates = {{x = 25, y = y + 250, z = 0, dx = 0, dy = 1, d = 250}, {x = -25, y = y + 320, z = 0, dx = 0, dy = 1, d = 320}}} end
  local W = world({heat = 9, random = always(0.1), pack = false}); W.fill(); W.S.graph, W.S.positions = {}, {}; W.run(0.5); W.desk.poor = 99; assert(W.desk:roadblock()); W.desk.roadblock = function() return false end; W.desk.spikes, W.desk.sideRoad, W.S.replace = W.desk.roadblock, W.desk.roadblock, false; local n = 0; for _, u in ipairs(W.units) do if u.solo and u.solo.job == 'gate' then n = n + 1 end end
  local _, e = W.said('funnel_start'); check('two gates and a roadblock: ' .. (e and e.text or '-'), n == 2 and #W.desk.strips == 0 and e); W.run(1); local gates = 0; for _, h in ipairs(W.desk:hazards()) do if abs(h.dx) > 0.9 then gates = gates + 1 end end check('gates are on the hazard list, seen from the junction', gates == 2)
  local site; for _, s in ipairs(W.desk.sites) do if not s.gate then site = s end end W.run(40, function() return site.passed end); local held = 0; for _, u in ipairs(W.units) do if u.solo and u.solo.job == 'gate' then held = held + 1 end end; W.run(14); local left = 0; for _, u in ipairs(W.units) do if u.solo and u.solo.job ~= 'lead' then left = left + 1 end end
  check('gates stay shut until it is through, then all join', held == 2 and left == 0 and #W.desk.sites == 0); funnel.plan = plan
end

---------------------------------------------------------------------------------------------------
print('-- wrecks')
do
  local W = world({heat = 9, pack = false}); W.fill(); W.S.replace = false; W.run(0.5)
  local u = unit(W, nil, W.desk:choose(), W.at + 5, 1); u.out, u.script = true, function() end; W.vehicles[u.id].wreck = true
  local open, asked = W.G.seen, 0; W.G.seen = function(x, y, z, reach) if x == u.x and y == u.y then asked = max(asked, reach or 0) return true end return open(x, y) end
  W.run(40); check(string.format('in view it stays, %.0f m away', W.at - 105), not u.gone and W.vehicles[u.id].shown and asked >= 600)
  W.G.seen = open; W.run(3); check('nobody looks: it goes into the garage', u.gone)
end

print('-- ten minutes')
for _, heat in ipairs({3, 9}) do
  local W = world({heat = heat, road = windingRoad(1000), radius = 5}); W.S.maxCars = 5; W.fill(); for i = 1, 3 do unit(W, i, W.desk:choose(), W.at - 15 * i, 1, 20) end
  local cars, most, lead, wrong, names = #W.desk.hidden + 3, 0, 0, 0, true
  local function crash() for _, u in ipairs(W.units) do if not u.out and not u.solo and not u.joining then u.out = true; u.speed = 0; W.vehicles[u.id].wreck = true; W.team.wrecks = W.team.wrecks or {}; table.insert(W.team.wrecks, u); W.S.replacements[#W.S.replacements + 1] = {slot = u.seat, wait = 4} return end end end
  for t = 1, 600 do
    if t % 45 == 0 then crash() end
    if W.at > 18500 then break end
    W.sus.speed = 22 + 8 * math.sin(t / 9)
    W.run(1); local on, l, used = 0, 0, {}
    for i, u in ipairs(W.units) do if not u.out then on = on + 1; if u.solo and u.solo.job == 'lead' then l = l + 1 end if used[u.name] or u.name ~= dispatch.nameOf(i) then names = false end used[u.name] = true end end
    most, lead = max(most, on), max(lead, l)
  end
  local count = 0; for _ in pairs(W.vehicles) do count = count + 1 end; local n = W.desk.number - 3
  local ev = {}; for _, e in ipairs(W.team.events) do ev[e.event or '?'] = (ev[e.event or '?'] or 0) + 1 end; local s = {}; for k, v in pairs(ev) do s[#s + 1] = k .. ' ' .. v end table.sort(s); print('      ' .. table.concat(s, ', '))
  check(string.format('heat %d: %.0f s, nothing made during the chase, %d cars sent, at most %d at once, %d waiting ahead', heat, W.time, n, most, lead), W.spawns == 0 and count == cars and most <= heats.PLAN[heat].total and lead <= 2 and names)
  check(string.format('heat %d: turnover is calm (%d sent, 13 wrecks replaced)', heat, n), n < (heat == 3 and 30 or 60))
  W.team.caught = true; W.S.replacements[1] = {wait = 0}; local before = W.desk.number; W.run(5); local jobs = 0; for _, u in ipairs(W.units) do if u.solo then jobs = jobs + 1 end end
  check('caught: nobody else comes, no jobs, no strips', W.desk.number == before and jobs == 0 and #W.desk.strips == 0 and #W.S.replacements == 0 and #W.desk:hazards() == 0)
  W.desk:reset(); check('all back in the garage', #W.desk.hidden == cars)
end
print(bad and 'RESULT: FAILURES' or 'RESULT: all ok')
