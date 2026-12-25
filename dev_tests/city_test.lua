-- Everything of the living city together: the real life.lua, traffic, law, rewards, statistics, events, races and aftermath, in the simulated game of
-- traffic_city_test.lua. Only the police (policecommand_boxTest) is a stand-in; with the real police see mock_game.lua, PART=life.
-- Run: python dev_tests/run_lua.py dev_tests/city_test.lua      env SEED, MINUTES (5), KMH (90)
local file = assert(io.open('dev_tests/traffic_city_test.lua')) local text = file:read('*a'):gsub('\r', '') file:close()
local stop = assert(text:find('\nlocal function load(o', 1, true))
text = text:sub(1, stop):gsub("traffic%.update%(dt, dt, S%)", "UPDATE(dt)"):gsub("assert%(m == 'simple_traffic' and o%.config", "assert(o.config")
text = text:gsub("local env = {FILTER_DIRECT = 1,", "local env = {FILTER_DIRECT = 1, ipairs = ipairs, pcall = pcall, powertrain = {getDevicesByCategory = function() return {{maxPower = 300}} end}, string = string, tonumber = tonumber, rawget = rawget, _G = {}, objectId = self.id, extensions = {load = nop}, beamforspeed_getaway = setmetatable({}, {__index = function() return nop end}), beamforspeed_racer = setmetatable({}, {__index = function() return nop end}), policecommand_driver = setmetatable({drive = function(x, y, z, v) self.goal = {x, y, v, NOW} end}, {__index = function() return nop end}),")
text = text:gsub('obj = {applyForceVectorTime', 'obj = {getId = function() return self.id end, queueGameEngineLua = function(_, t) assert(loadstring(t, t))() end, applyForceVectorTime')
text = text .. [[
UPDATE = function(dt) traffic.update(dt, dt, S) end
return {begin = begin, frame = frame, seconds = seconds, big = big, town = town, police = police, traffic = traffic, put = put, check = check, count = count, problems = function() return problems end,
  player = function() return player end, S = function() return S end, cars = function() return cars end, watch = function(w) watching = w end, live = live, score = function() return good, bad end, shown = shownNow, newCar = newCar}
]]
local G = assert(loadstring(text, 'game'))()
local check, minutes, kmh = G.check, tonumber(os.getenv('MINUTES') or 5), tonumber(os.getenv('KMH') or 90)
if os.getenv('LOG') then local was = log log = function(l, t, m) print('    ' .. l .. ' ' .. tostring(m)) was(l, t, m) end end
settings = {getValue = function() return 'metric' end} getCurrentLevelIdentifier = function() return 'mock' end
local events = {} guihooks = {trigger = function(n, d) events[n] = (events[n] or 0) + 1 if n == 'BeamForSpeedResult' and d.on then RESULT = d end end}
Engine = {Platform = {getMemoryInfo = function() return {availableBytes = 6 * 1024 ^ 3} end}}
map.surfaceNormal = function() return vec3(0, 0, 1) end
map.getNodeLinks = map.getNodeLinks or function() return {} end
map.findClosestRoad = function(p) -- like the game: the piece of road that is nearest, and how far it is from there
  local g = map.getGraphpath() local a1, b1, bd
  for a, p1 in pairs(g.positions) do for b in pairs(g.graph[a] or {}) do local p2 = g.positions[b]
    local ex, ey = p2.x - p1.x, p2.y - p1.y local t = math.max(0, math.min(1, ((p.x - p1.x) * ex + (p.y - p1.y) * ey) / math.max(0.01, ex * ex + ey * ey)))
    local d = (p1.x + ex * t - p.x) ^ 2 + (p1.y + ey * t - p.y) ^ 2 if not bd or d < bd then a1, b1, bd = a, b, d end end end
  return a1, b1, math.sqrt(bd or 1e12) end
package.loaded['policecommand/lua/ge/extensions/beamforspeed/loading'] = {show = function() UP = true end, set = function(p, t, s) assert(p >= 0 and p <= 1 and #s == 4) SAID = SAID or {} SAID[t] = true end, hide = function() UP = false end, isUp = function() return UP end, covered = function() return true end}
-- a simple police: comes, follows 12 m behind, ends after a while
local P = {state = 'idle', hidden = {}, lent = {}, units = {}, stops = 0, chases = 0, time = 0, busy = 0}
local chase = {units = P.units, log = {}, heat = {level = 0}, unseen = 0}
local function free(id) for i, u in ipairs(P.units) do if u.id == id then table.remove(P.units, i) end end end
policecommand_boxTest = {getState = function() return P.state, '' end, getChase = function() return chase, nil, {} end, getUnits = function() return P.units end, city = function(w) P.world = w end,
  prepare = function() P.hidden = G.police(9) P.state = 'garage' P.wait = 1 return true end, progress = function() return P.wait > 0 and 1 - P.wait or 1, 9 end,
  lendPatrols = function() local l = {} for i = math.min(4, #P.hidden), 1, -1 do local c = P.hidden[i] if P.out4 == nil or P.out4 < 4 then P.out4 = (P.out4 or 0) + 1 table.remove(P.hidden, i) P.lent[c.id] = c l[#l + 1] = c end end return l end,
  isOut = function(id) return P.lent[id] end, takeBack = function(id) if P.lent[id] then P.hidden[#P.hidden + 1] = P.lent[id] P.lent[id] = nil P.out4 = P.out4 - 1 local v = G.cars()[id] if v then v.active = 0 end end end,
  allBack = function() for id in pairs(P.lent) do G.cars()[id].active = 0 end end, stop = function() P.state = 'idle' for _, u in ipairs(P.units) do G.cars()[u.id].active = 0 end end, seen = function() return false end, raise = function(h) if h > chase.heat.level then chase.heat.level = h return true end return false end, standDown = function() P.over = 'escaped' end,
  setActiveCar = function(id, on) local v = getObjectByID(id) if v then v:setActive(on and 1 or 0) end end, place = function(id, x, y, z, dx, dy) local v = getObjectByID(id) v.x, v.y, v.fx, v.fy, v.v = x, y, dx, dy, 0 end,
  getStop = function() return P.state == 'run' and chase.heat.level <= 2 and {phase = 'signal', part = 0} or nil end,
  startOnPlayer = function(o) assert(P.state == 'idle') P.state, P.time, P.over = 'run', 0, nil chase.heat.level, chase.unseen, chase.log = o.heat, 0, {} P.chases = P.chases + 1 if o.heat <= 2 then P.stops = P.stops + 1 end
    for _, u in ipairs(o.units or {}) do assert(P.lent[u.id] and u.x and u.dx) P.lent[u.id] = nil P.units[#P.units + 1] = u G.cars()[u.id].byHand = true TAKEN = (TAKEN or 0) + 1 end return true end}
local life = require('/lua/ge/extensions/beamforspeed/life')
G.big() G.begin({cars = 0}) G.traffic.stop()
local me = G.player() G.put(2502.5, 100, 0, 1)
local purse, said, record, earned = 1000, {}, {}, {}
local S, hud, extra = {cops = {}, clouds = {}, oil = {}, keep = {}, me = G.S().me}, {}, {ground = 1, nitro = false, busy = nil}
local function finish(how)
  P.state = 'idle'
  for i = #P.units, 1, -1 do local u = P.units[i] P.units[i] = nil P.lent[u.id] = u G.cars()[u.id].byHand = nil if not P.world.keep(u, false) then policecommand_boxTest.takeBack(u.id) end end
  local pay = how == 'fined' and -life.ticket(purse) or how == 'escaped' and 600 or -500
  purse = purse + pay life.over(how, pay) ENDS = ENDS or {} ENDS[how] = (ENDS[how] or 0) + 1
end
UPDATE = function(dt)
  if P.state == 'garage' then P.wait = P.wait - dt if P.wait <= 0 then P.state = 'idle' end end
  for i = #S.cops, 1, -1 do S.cops[i] = nil end
  if P.state == 'run' then
    P.time = P.time + dt
    for i, u in ipairs(P.units) do local v = G.cars()[u.id] local gx, gy = me.x - me.fx * 12 * i - v.x, me.y - me.fy * 12 * i - v.y local d = math.sqrt(gx * gx + gy * gy) local k = math.min(1, (me.v + 15) * dt / math.max(d, 0.01)) v.x, v.y, v.fx, v.fy, v.v = v.x + gx * k, v.y + gy * k, me.fx, me.fy, me.v u.x, u.y, u.z, u.dx, u.dy, u.speed = v.x, v.y, 0, me.fx, me.fy, me.v
      S.cops[i] = {id = u.id, x = v.x, y = v.y, z = 0, dx = me.fx, dy = me.fy, speed = me.v, siren = true} end
    if P.over or P.time > 25 then finish(P.over or chase.heat.level <= 2 and 'fined' or 'escaped') end
  end
  S.chase = P.state == 'run'
  local m = G.S().me
  life.update(dt, dt, S, {id = me.id, x = me.x, y = me.y, z = me.z, dx = me.fx, dy = me.fy, length = 4.4, width = 1.8, speed = me.v}, extra)
  for k in pairs(hud) do hud[k] = nil end life.fields(hud)
  for _, k in ipairs({'race', 'event', 'stop', 'law', 'rewards', 'prompt'}) do if hud[k] then SEEN = SEEN or {} SEEN[k] = (SEEN[k] or 0) + dt end end
  if hud.race and hud.race.title then RACES = RACES or {} RACES[hud.race.title] = true end
  for _, p in ipairs(life.places()) do assert(p.kind and p.x and p.y) MARKS = MARKS or {} MARKS[p.kind] = true end
end
do local after = require('/lua/ge/extensions/beamforspeed/lib/aftermath') after.PARKING.mock = {{2530, 100, 0, 0, 1}, {2540, 100, 0, 0, 1}, {2550, 100, 0, 0, 1}} end -- a police station near the start
print('Loading')
life.start({say = function(t) said[#said + 1] = t end, earn = function(a, why) purse = purse + a earned[tostring(why)] = (earned[tostring(why)] or 0) + a end, pay = function() return true end, money = function() return purse end,
  record = function() return record end, trick = function(a) TRICKS = (TRICKS or 0) + a end, guide = function(x) GUIDED = GUIDED or x ~= nil end, key = function() return 'T' end}, G.traffic)
local t = 0 while not life.isRunning() and t < 200 do G.frame(0) t = t + 1 / 60 end
local kinds = {} for _, c in ipairs(G.traffic.cars()) do kinds[c.kind] = (kinds[c.kind] or 0) + 1 end
local i = G.traffic.info()
check(life.isRunning() and not UP, string.format('ready after %.0f simulated seconds', t)) check(SAID['Reading the roads'] ~= nil, 'the steps are shown')
print('    around the player: civil ' .. (kinds.civil or 0) .. ', racers ' .. (kinds.racer or 0) .. ', patrols ' .. (kinds.patrol or 0))
check((kinds.civil or 0) > 20, 'the streets are full')
print(string.format('%d minutes at about %d km/h', minutes, kmh))
local before = 0 for _ in pairs(G.cars()) do before = before + 1 end
local function names(l) local o = {} for k, v in pairs(l or {}) do o[#o + 1] = k .. (type(v) == 'number' and string.format(' %.0f', v) or '') end table.sort(o) return table.concat(o, ', ') end
local clock, near, stuck = os.clock(), {came = 1e9, went = 1e9, blink = 1e9}, 0
for n = 1, minutes * 60 * 60 do
  if n == 60 then G.watch(near) end
  local want = P.state == 'run' and chase.heat.level <= 2 and P.time > 12 and 0 or (kmh + 60 * math.sin(n / 900)) / 3.6
  -- slows down behind others, as people do; drives round what stands
  for _, c in ipairs(G.traffic.cars()) do local rx, ry = c.x - me.x, c.y - me.y local a, b = rx * me.fx + ry * me.fy, rx * me.fy - ry * me.fx if a > 3 and a < 35 and math.abs(b) < 1.6 and c.speed > 3 then want = math.min(want, math.max(c.speed, 5)) end end
  local v = me.v + math.max(-0.13, math.min(0.09, want - me.v))
  -- turn at some crossings, on the right-hand side
  local turn
  if v > 0 and (me.fy ~= 0 and (me.y > 5700 or me.y < 200) or me.fx ~= 0 and (me.x > 5700 or me.x < 200)) and not JUST then JUST = 300
    local cx, cy = math.floor(me.x / 500 + 0.5) * 500, math.floor(me.y / 500 + 0.5) * 500
    local nx, ny = me.fy, -me.fx if cx + nx * 600 > 6000 or cx + nx * 600 < 0 or cy + ny * 600 > 6000 or cy + ny * 600 < 0 then nx, ny = -nx, -ny end
    if me.fx ~= 0 then G.put(cx + (ny > 0 and 2.5 or -2.5), me.y) else G.put(me.x, cy + (nx > 0 and -2.5 or 2.5)) end turn = {nx, ny} G.watch(nil) near.pause = n + 60 end
  if near.pause and n > near.pause then near.pause = nil G.watch(near) end
  if JUST then JUST = JUST - 1 if JUST <= 0 then JUST = nil end end
  local c0, w0 = near.came, near.went
  if n % 600 == 0 then COUNTS = COUNTS or {civil = 0, racer = 0, patrol = 0, actor = 0, most = 0, n = 0} COUNTS.n = COUNTS.n + 1 local p = 0 for _, c in ipairs(G.traffic.cars()) do COUNTS[c.kind] = COUNTS[c.kind] + 1 if c.kind == 'patrol' then p = p + 1 end end COUNTS.most = math.max(COUNTS.most, p) end
  TURNED = turn and n or TURNED or -1e9
  local hits = G.traffic.info().removed
  for _, c in ipairs(G.traffic.cars()) do if not c.id then local d = math.sqrt((c.x - me.x) ^ 2 + (c.y - me.y) ^ 2) if d < 30 then COPY = {d = d, along = (c.x - me.x) * me.fx + (c.y - me.y) * me.fy, across = (c.x - me.x) * me.fy - (c.y - me.y) * me.fx, dot = c.dx * me.fx + c.dy * me.fy, speed = c.speed, model = c.model, kind = c.kind} if d < 6 then CLOSE = COPY end end end end
  if n % 60 == 0 then -- who stands, and for how long
    STAND = STAND or {}
    for _, c in ipairs(G.traffic.cars()) do
      if c.kind ~= 'actor' and c.kind ~= 'patrol' then local s = STAND[c.key] or {t = 0} STAND[c.key] = s if c.speed < 0.5 then s.t = s.t + 1 else s.t = 0 end
        if s.t > (LONGSTAND or 0) then LONGSTAND = s.t STANDS = c end if s.t == tonumber(os.getenv('JAM') or 1e9) and not JAMDONE then JAMDONE = true print(string.format('JAM at %.0f s, first who stands: %.0f, %.0f', n / 60, c.x, c.y)) for _, o in ipairs(G.traffic.cars()) do if (o.x - c.x) ^ 2 + (o.y - c.y) ^ 2 < 130 * 130 then print(string.format('    %-7s %-22s key %s id %s  %.1f, %.1f  dir %.1f %.1f  %.0f km/h', o.kind, tostring(o.model), o.key, tostring(o.id), o.x, o.y, o.dx, o.dy, o.speed * 3.6)) end end for id, v in pairs(G.cars()) do if (v.x - c.x) ^ 2 + (v.y - c.y) ^ 2 < 130 * 130 then print('    body', id, v.model, v.x, v.y, 'active', v.active) end end local ev = require('/lua/ge/extensions/beamforspeed/events').info() for _, e in ipairs(ev.events) do print('    event ' .. e.kind .. ' ' .. tostring(e.phase) .. ' ' .. math.floor(e.x) .. ', ' .. math.floor(e.y)) end end if s.t == 60 then STUCK = (STUCK or 0) + 1
          if os.getenv('HITS') then local why = '' for _, o in ipairs(G.traffic.cars()) do local a, b = (o.x - c.x) * c.dx + (o.y - c.y) * c.dy, (o.x - c.x) * c.dy - (o.y - c.y) * c.dx if o ~= c and a > -3 and a < 25 and math.abs(b) < 8 then why = why .. string.format(' [%s %s %.0f/%.1f m %.0f km/h real %s]', o.kind, tostring(o.model), a, b, o.speed * 3.6, tostring(o.real)) end end
            print(string.format('    stands for 60 s at %.0f s: %s %s real %s %.0f m from me (%.0f, %.0f) heading %.0f %.0f:%s', n / 60, c.kind, tostring(c.model), tostring(c.real), math.sqrt((c.x - me.x) ^ 2 + (c.y - me.y) ^ 2), c.x, c.y, c.dx, c.dy, why)) end end end
    end
  end
  G.frame(v, turn)
  if G.traffic.info().removed > hits then
    HITS = (HITS or 0) + 1 near.came, near.went = c0, w0
    local real, still = 0, 0 for _, c in ipairs(G.traffic.cars()) do if c.real then real = real + 1 local d = math.sqrt((c.x - me.x) ^ 2 + (c.y - me.y) ^ 2) if d < 60 then still = still + 1 end end end
    if still < 4 and n - TURNED > 120 then REALHITS = (REALHITS or 0) + 1 end -- with more of them it is a column of slow cars, and this player drives through it: nothing is solid here
    local q = CLOSE or {} if os.getenv('HITS') then print(string.format('    hit a copy at %.1f s, %.1f s after a turn, me %.0f km/h, police %s; %s %s %.0f km/h, dot %.1f, across %.1f; real cars %d, %d within 60 m', n / 60, (n - TURNED) / 60, me.v * 3.6, P.state, tostring(q.kind), tostring(q.model), (q.speed or 0) * 3.6, q.dot or 0, q.across or 0, real, still)) end
  end
  if P.time < 0.3 and P.state == 'run' or (P.ended or -9) > n / 60 - 1 then near.came, near.went = c0, w0 end -- a patrol car changes between copy and car, on the spot
  if P.was == 'run' and P.state ~= 'run' then P.ended = n / 60 end P.was = P.state
  if near.came < c0 and near.came < 400 or near.went < w0 and near.went < 400 then
    local w = near.went < w0 print(string.format('    %.1f s: a %s %s at %.0f m   police %s %.1f s, ends %s', n / 60, tostring(near[(w and 'went' or 'came') .. 'How']), w and 'vanished' or 'appeared', w and near.went or near.came, P.state, P.time, names(ENDS)))
    for _, c in pairs(G.cars()) do local d = math.sqrt((c.x - me.x) ^ 2 + (c.y - me.y) ^ 2) if c ~= me and d < 40 then print(string.format('        car %d %s %.0f m active %s alpha %s', c.id, tostring(c.model), d, tostring(c.active), tostring(c.alpha))) end end
  end
end
if os.getenv('RACE') then -- stays on a racer and drives hard, until a race has been and gone
  G.watch(nil) local t, id = 0, nil
  while t < 400 and not RACED do
    do local ph = (require('/lua/ge/extensions/beamforspeed/races').info() or {}).phase or 'none' if ph == 'race' then WASPH = ph elseif ph == 'none' and WASPH then RACED = true end
      if ph == 'none' and id and P.state ~= 'run' and life.world().busy == nil then DULL = (DULL or 0) + 1 / 60 else DULL = 0 end
      if DULL > 25 then BORED = BORED or {} BORED[id] = true id, DULL = nil, 0 LOST = 0 G.put(500 * math.random(2, 10) + 2.5, 500 * math.random(2, 9), 0, 1) end end
    t = t + 1 / 60 local r
    for _, c in ipairs(G.traffic.cars()) do if c.kind == 'racer' and not (BORED and BORED[c.key]) and (not id or c.key == id) then r = c end end
    local rid = require('/lua/ge/extensions/beamforspeed/races').rival() local car = rid and G.cars()[rid]
    if r then id = r.key elseif not car then id = nil end
    if car then r = {x = car.x, y = car.y, dx = car.fx, dy = car.fy, speed = car.v} end
    if not r and (LOST or 0) < t - 8 then LOST = t G.put(500 * math.random(2, 10) + 2.5, 500 * math.random(2, 9), 0, 1) end -- looks for one somewhere else
    if r then -- never more than 12 m in a frame: a jump would fill the streets anew
      local gx, gy = r.x - r.dx * 14 - me.x, r.y - r.dy * 14 - me.y local d = math.sqrt(gx * gx + gy * gy) local k = math.min(1, 11 / math.max(d, 0.01))
      G.put(me.x + gx * k, me.y + gy * k, r.dx, r.dy)
    end
    if os.getenv('RACE') == 'key' and math.floor(t * 60) % 60 == 0 and life.raceKey() then ASKED = (ASKED or 0) + 1 end
    G.frame(r and (os.getenv('RACE') == 'key' and not car and r.speed or math.max(r.speed + 1, 20)) or 30)
    if os.getenv('HITS') and math.floor(t * 60) % 120 == 0 then print(string.format('    meter %.2f  gap %.0f  ', (require('/lua/ge/extensions/beamforspeed/races').info() or {}).meter or -1, r and math.sqrt((r.x - me.x) ^ 2 + (r.y - me.y) ^ 2) or -1) .. string.format('%.0f s racer %s %.0f km/h real %s, %s, busy %s, police %s, phase %s', t, tostring(id), (r and r.speed or 0) * 3.6, tostring(car ~= nil), tostring(hud.prompt and hud.prompt.text), tostring(life.world().busy), P.state, tostring((require('/lua/ge/extensions/beamforspeed/races').info() or {}).phase))) end
  end
  print('    race: ' .. names(RACES) .. '  after ' .. math.floor(t) .. ' s: ' .. tostring(RESULT and RESULT.how) .. ' ' .. tostring(RESULT and RESULT.title)) check(RACED and life.world().busy ~= 'race', 'a race from start to result, and the road is free again')
end
print('    stood for a minute: ' .. (STUCK or 0) .. ', the longest ' .. (LONGSTAND or 0) .. ' s') if COUNTS then local q = COUNTS print(string.format('    within 750 m on average: civil %.1f, racers %.1f, patrols %.1f (at most %d)', q.civil / q.n, q.racer / q.n, q.patrol / q.n, q.most)) end
local after = 0 for _ in pairs(G.cars()) do after = after + 1 end
JAMDONE = true
local ms = (os.clock() - clock) * 1000 / (minutes * 3600)
check(near.came > 195 and near.went > 195, string.format('nearest car that appeared %.0f m, that vanished %.0f m', near.came, near.went))
check((REALHITS or 0) <= 3, 'copies that were driven into although hardly anybody was around: ' .. (REALHITS or 0) .. ', in columns ' .. (HITS or 0) - (REALHITS or 0)) check(after <= before, 'no car was made on the way: ' .. before .. ' before, ' .. after .. ' after')
local function names(l) local o = {} for k, v in pairs(l or {}) do o[#o + 1] = k .. (type(v) == 'number' and string.format(' %.0f', v) or '') end table.sort(o) return table.concat(o, ', ') end
print('    police: ' .. P.chases .. ' times, ' .. P.stops .. ' of them a stop, patrol cars taken from the traffic ' .. (TAKEN or 0) .. ', ends: ' .. names(ENDS)) print('    seconds on the display: ' .. names(SEEN)) print('    marks: ' .. names(MARKS) .. '   races: ' .. names(RACES))
print('    money: ' .. names(earned) .. '   records: ' .. names(record)) print('    said: ' .. table.concat(said, ' | '):sub(1, 700)) print(string.format('    all of it with the simulated game: %.2f ms per frame', ms))
local ev = require('/lua/ge/extensions/beamforspeed/events').info() print('    events met: ' .. tostring(ev and type(ev.count) == 'table' and names(ev.count) or ev and ev.count) .. ', on the map now ' .. (ev and #ev.events or 0))
check(SEEN and SEEN.rewards and SEEN.law, 'rewards and laws reach the display') do local l = G.problems() for i = #l, 1, -1 do if l[i]:find('^No shapes for the money') then table.remove(l, i) end end end -- the simulated game has no files
check(#G.problems() == 0, 'no trouble in the log' .. (G.problems()[1] and ': ' .. table.concat(G.problems(), ' | '):sub(1, 900) or ''))
life.stop() local left = G.count(function(c) return c ~= me and c.active == 1 end) check(left == 0 and #G.shown() == 0, 'all put away: ' .. left .. ' left')
local good, bad = G.score() print(good .. ' ok, ' .. bad .. ' failed') print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' WRONG')
