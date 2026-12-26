-- The city (beamforspeed/life.lua) with stand-ins for the game, the police and the traffic: loading, traffic stops, calls, the end of a chase
local real = require
local parts = {}
function require(n)
  local p = parts[n:match('([^/]+)$')] if p then return p end
  return real((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/')))
end
local logged = {}
log = function(l, _, m) if l == 'W' or l == 'E' then logged[#logged + 1] = m end if os.getenv('LOG') then print(l, m) end end
nop = function() end
local V = {} V.__index = V function V:set(x, y, z) self.x, self.y, self.z = x, y, z end
vec3 = function(x, y, z) return setmetatable({x = x or 0, y = y or 0, z = z or 0}, V) end quatFromDir = function() return {} end
castRayStatic = function(_, _, d) return BLIND and 1 or d end
local bad = 0
local function check(what, ok) if not ok then bad = bad + 1 end print((ok and 'ok    ' or 'WRONG ') .. what) end
local sent = {}
guihooks = {trigger = function(n, d) sent[n] = d end}
settings = {getValue = function() return 'metric' end}
getCurrentLevelIdentifier = function() return 'east_coast_usa' end
local cars, commands = {}, {}
map = {objects = {}, getGraphpath = function() return ROADS end}
local function car(id, x, y) local v = {id = id, getID = function() return id end, queueLuaCommand = function(_, t) commands[id] = (commands[id] or '') .. t end, delete = function() cars[id] = nil map.objects[id] = nil end,
  getPosition = function() return map.objects[id].pos end, getDirectionVector = function() return map.objects[id].dirVec end}
  cars[id] = v map.objects[id] = {pos = vec3(x, y, 0), vel = vec3(0, 0, 0), dirVec = vec3(0, 1, 0), damage = 0, objectCollisions = {}} return v end
getObjectByID = function(id) return cars[id] end
Engine = {Platform = {getMemoryInfo = function() return {availableBytes = (FREE or 6) * 1024 ^ 3} end}}
local nextId = 500
core_vehicles = {spawnNewVehicle = function(m, o) assert(o.pos and o.rot and o.config) nextId = nextId + 1 SPAWNED = (SPAWNED or '') .. m .. ' ' return car(nextId, o.pos.x, o.pos.y) end}
-- the police
local P = {state = 'idle', lent = {}, hidden = {}, chase = {units = {}, log = {}, heat = {level = 1}, unseen = 0}, team = {}, active = {}}
for i = 1, 4 do P.hidden[i] = {id = 200 + i, car = 'cruiser', length = 4.8, width = 1.9} car(200 + i, 5000, 5000) end
policecommand_boxTest = {getState = function() return P.state, '' end, getChase = function() return P.chase, P.desk, P.team end, getUnits = function() return P.chase.units end,
  city = function(w, n, r) P.world = w end, prepare = function() P.state, P.made = 'garage', 0 return true end, progress = function() return P.made / 10, 10 end,
  lendPatrols = function() local l = P.hidden P.hidden = {} for _, c in ipairs(l) do P.lent[c.id] = c end return l end, isOut = function(id) return P.lent[id] end,
  takeBack = function(id) P.back = P.back or {} P.back[id] = true P.hidden[#P.hidden + 1], P.lent[id] = P.lent[id], nil end, allBack = nop, stop = function() P.state = 'idle' end, seen = function() return not UNSEEN end,
  startOnPlayer = function(o) P.order, P.state = o, 'run' P.chase.heat.level, P.chase.unseen, P.chase.log = o.heat, 0, {} P.chase.units = {} for _, u in ipairs(o.units or {}) do P.lent[u.id] = nil P.chase.units[#P.chase.units + 1] = u end return true end,
  raise = function(h) P.raised = h return true end, standDown = function() P.down = true P.state = 'idle' end, setActiveCar = function(id, on) P.active[id] = on end, place = nop, getStop = function() return P.stop end}
-- the traffic
local T = {list = {}, bodies = {}}
parts.traffic = nil
local traffic = {start = function(o) T.on, T.o = true, o return true end, stop = function() T.on = false end, update = function() T.n = (T.n or 0) + 1 end, progress = function() return math.min(1, (T.n or 0) / 50), 'Building traffic' end,
  isReady = function() return (T.n or 0) > 50 end, isOurs = function(id) return id == 300 end, prop = function(o) T.props = T.props or {} T.props[#T.props + 1] = o return #T.props end, cars = function() return T.list end, lend = function(l) for _, c in ipairs(l) do T.bodies[c.id] = c end T.lends = (T.lends or 0) + #l end,
  nearest = function(kind, x, y, max) local b, bd for _, c in ipairs(T.list) do local d = math.sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2) if c.kind == kind and d < max and (not b or d < bd) then b, bd = c, d end end return b end,
  take = function(key) for i, c in ipairs(T.list) do if c.key == key then table.remove(T.list, i) T.bodies[c.id] = nil return c.id, c.x, c.y, c.z, c.dx, c.dy, c.speed end end end,
  giveBack = function(id, kind) T.given = T.given or {} T.given[id] = kind return 'g' .. id end, goTo = function(key, x, y, z, o) T.goes = T.goes or {} T.goes[key] = {x, y, o} end, free = nop, vanish = function(k) T.vanished = k end,
  reclaim = function(id) return RECLAIM end, road = function() return T.road end, spot = function() return 300, 0, 0, 1, 0, 4 end}
local up
parts.loading = {show = function() up = 0 end, set = function(p, t, s) assert(p >= 0 and p <= 1 and t and #s == 4) up = p LAST = t end, hide = function() up = nil end, isUp = function() return up ~= nil end, covered = function() return true end}
local usesTow
parts.events = {needs = function() return {{model = 'md_series', config = 'b', what = 'bank'}, {model = 'van', config = 't', what = 'tow'}} end, start = function(s) EV = s end, stop = nop, update = nop, fields = nop, stock = function(w, id) STOCK = STOCK or {} STOCK[w] = id or false end, uses = function() return usesTow end}
parts.races = {start = nop, stop = nop, update = nop, fields = function(h) h.race = RACE end}
local L = require('/lua/ge/extensions/beamforspeed/life')
local M, purse, said = {}, 1000, {}
local me = {id = 1, x = 0, y = 0, z = 0, dx = 0, dy = 1, length = 4.5, width = 1.9, speed = 0}
car(1, 0, 0)
local S = {cops = {}, chase = false}
local extra = {ground = 1, nitro = false}
local record = {}
local function run(t, dt) for _ = 1, t / (dt or 0.05) do
  if P.state == 'garage' then P.made = P.made + 1 if P.made >= 10 then P.state = 'idle' end end
  local o = map.objects[1] me.x, me.y = me.x + o.vel.x * (dt or 0.05), me.y + o.vel.y * (dt or 0.05) o.pos.x, o.pos.y = me.x, me.y
  for i = #S.cops, 1, -1 do S.cops[i] = nil end for i, u in ipairs(P.state == 'run' and P.chase.units or {}) do S.cops[i] = {id = u.id, x = u.x, y = u.y, z = 0, dx = 0, dy = 1, speed = 0, siren = true, out = u.out or false} end
  L.update(dt or 0.05, dt or 0.05, S, me, extra) end end
L.start({say = function(t) said[#said + 1] = t end, earn = function(a) purse = purse + a end, pay = nop, money = function() return purse end, record = function() return record end, trick = function(a) TRICKS = (TRICKS or 0) + a end, ear = function(n) if o_ear then o_ear(n) end end}, traffic)
check('the loading screen comes first', up ~= nil and L.isLoading()); run(1); check('it waits for the roads', not T.on and LAST == 'Reading the roads'); ROADS = {graph = {a = {b = {}}}, positions = {}}
run(0.4); check('police: ' .. tostring(LAST), LAST:find('Police cars: %d+ of 10')); run(6); check('then trucks and traffic, then it is gone', up == nil and L.isRunning() and T.on and T.o.screen and T.o.patrols and T.lends == 4)
check('police cars stand at the station: ' .. #(T.props or {}), T.props and #T.props >= 3 and T.props[1].car == 'cruiser')
check('two trucks, both hidden: ' .. SPAWNED, SPAWNED == 'van md_series ' and P.active[501] == false and P.active[502] == false and STOCK.tow == 501 and STOCK.bank == 502)
-- a patrol sees the player speeding
local function patrol(key, id, x, y) T.list[#T.list + 1] = {key = key, id = id, x = x, y = y, z = 0, dx = 0, dy = -1, speed = 10, length = 4.8, width = 1.9, kind = 'patrol', real = true} end
T.road = {on = true, limit = 14, against = false, width = 5, dist = 1}
map.objects[1].vel.y = 30 run(4); check('nobody sees it: nothing happens', P.state == 'idle'); map.objects[1].vel.y = 0 run(14) map.objects[1].vel.y = 30 me.x, me.y = 0, 0 patrol('p1', 201, 0, 100) patrol('p2', 202, 0, 420) map.objects[201].pos = vec3(0, 100, 0) run(3.3)
check('seen: the patrol car itself comes, heat ' .. tostring(P.order and P.order.heat), P.state == 'run' and P.order.heat <= 2 and P.order.units[1].id == 201)
P.stop = {phase = 'signal', part = 0} local hud = {} L.fields(hud) check('the display asks to pull over: $' .. tostring(hud.stop and hud.stop.fine) .. ', ' .. tostring(hud.stop and hud.stop.laws[1]), hud.stop and hud.stop.fine > 0 and hud.stop.laws[1]:find('in a 50'))
run(3) map.objects[1].vel.y = 0 run(2) P.stop = nil P.state = 'idle' local fine, laws = L.ticket(purse) check('the ticket: $' .. fine, fine >= 40 and fine <= 500 and #laws >= 1) check('a car nobody lent is not ours', not P.world.keep({id = 201, car = 'cruiser'}, false) and T.given == nil)
P.lent[201] = {id = 201, car = 'cruiser', length = 4.8, width = 1.9} check('the police car goes on patrol again', P.world.keep({id = 201, car = 'cruiser'}, false) and T.given[201] == 'patrol' and T.goes == nil)
for i = 211, 214 do car(i, 0, 100) P.lent[i] = {id = i, car = 'cruiser', length = 4.8, width = 1.9} P.world.keep({id = i, car = 'cruiser'}, false) end
do local n = 0 for _, g in pairs(T.goes or {}) do n = n + 1 assert(g[1] == 387.5) end check('of five cars ' .. n .. ' drive to the station, the others stay on patrol', n >= 1 and n <= 2) end
RECLAIM = true run(1) RECLAIM = false check('out of range they are in the garage again', L.info().home == 0) for i = 211, 214 do for k = #P.hidden, 1, -1 do if P.hidden[k].id == i then table.remove(P.hidden, k) end end end
run(0.2) L.over('fined', -fine) check('the result page', sent.BeamForSpeedResult and sent.BeamForSpeedResult.on and sent.BeamForSpeedResult.how == 'fined' and record.chases == 1); check('the law starts afresh', L.ticket(purse) == 0)
RECLAIM = true run(6) check('at home, and out again as a patrol', T.lends == 5) RECLAIM = false
do -- after a chase its cars stand and drive about here: whoever starts something right there has them all after him again
  local list, order = T.list, P.order T.list = {}
  for i = 231, 234 do car(i, me.x + 20 * (i - 230), me.y) P.lent[i] = {id = i, car = 'interceptor', length = 4.8, width = 1.9} patrol('q' .. i, i, me.x + 20 * (i - 230), me.y) end
  check('heat 4 in the middle of the cars of the last chase: ' .. (L.wanted(4, 'test') and #P.order.units or 0) .. ' of 4 come', #P.order.units == 4)
  P.state = 'idle' for i = 231, 234 do P.lent[i] = nil end
  T.list, P.order = list, order
end
-- wreck and tow truck
P.lent[202] = {id = 202, car = 'cruiser', length = 4.8, width = 1.9} map.objects[202].pos = vec3(me.x + 40, me.y, 0) check('a wreck waits', P.world.keep({id = 202, car = 'cruiser'}, true) and commands[202]:find('set_warn_signal%(true'))
run(8) check('the tow truck comes', P.active[501] and T.given[501] == 'actor' and STOCK.tow == false) T.goes.g501[3].done() run(9) check('not while he looks', P.lent[202]) UNSEEN = true run(1) check('towed', P.back[202] and L.info().wrecks == 0) RECLAIM = true run(1) check('the truck is free for others again', STOCK.tow == 501 and P.active[501] == false) RECLAIM, UNSEEN = false, false
-- events and services
check('one at a time', EV.busy('event') and not EV.busy('race')) EV.busy(nil) check('free', EV.busy('race')) EV.busy(nil) check('a robbery', EV.wanted(5, 'robbery') and P.order.heat == 5) check('and worse', EV.wanted(7, 'x') and P.raised == 7) run(1)
-- the guards of a bank truck: patrol cars somebody has already in his hands
do
  local spoken, given = 0, nil
  P.team.say = function() spoken = spoken + 1 end
  for i = 1, 3 do P.lent[600 + i] = {id = 600 + i, car = 'cruiser', length = 4.8, width = 1.9} car(600 + i, me.x + 30 * i, me.y) end
  P.desk = {adopt = function(_, _, e) if e.id == 602 then return end given = e P.lent[e.id] = nil return {name = 'Unit 7'} end} P.state = 'run'
  local held = {601, 602, 999} EV.wanted(7, 'x', held)
  check('in the middle of a chase the guard joins it', #held == 2 and held[1] == 602 and held[2] == 999 and given.id == 601 and given.car == 'cruiser' and given.x == me.x + 30 and given.dx and given.speed and spoken == 1 and P.raised == 7)
  P.state = 'idle' run(0.2) held = {602, 603, 999} EV.wanted(6, 'robbery', held)
  local first = P.order.units[1] check('and at the start of one they are its first cars', P.order.heat == 6 and first and first.id == 602 and P.order.units[2].id == 603 and first.x == me.x + 60 and #held == 1 and held[1] == 999, #P.order.units)
  local seen = {} for _, u in ipairs(P.order.units) do check('nobody twice', not seen[u.id]) seen[u.id] = true end
  P.desk, P.team.say = nil, nil run(0.3)
end
P.chase.log[1] = {what = 'roadblock'} run(0.2) local was = sent.BeamForSpeedResult L.over('escaped', 900) check('first the big screen, no page yet', sent.BeamForSpeedResult == was) run(3) check('still not', sent.BeamForSpeedResult == was) run(1.2) check('statistics: ' .. #sent.BeamForSpeedResult.groups .. ' groups', #sent.BeamForSpeedResult.groups > 0) P.state = 'idle' run(0.5)
usesTow = true run(0.2) usesTow = false run(0.2) check('a truck of an event is kept back', STOCK.tow == false) RECLAIM = true P.active[501] = 1 run(0.2) check('and hidden when it is free', STOCK.tow == 501 and P.active[501] == false) RECLAIM = false
-- damage to others counts only when the player did it
P.startOnPlayer = nil EV.wanted(3, 'y') T.list = {{key = 'c1', id = 301, x = 20, y = me.y, z = 0, dx = 0, dy = 1, speed = 0, length = 4.5, width = 1.9, kind = 'civil', real = true}, {key = 'c2', id = 302, x = 30, y = me.y, z = 0, dx = 0, dy = 1, speed = 0, length = 4.5, width = 1.9, kind = 'civil', real = true}}
car(301, 20, 0) car(302, 30, 0) map.objects[301].damage, map.objects[302].damage = 3000, 100 run(0.5) map.objects[302].damage = 9000 map.objects[1].objectCollisions[301] = 1 map.objects[301].damage = 6000 run(0.5) map.objects[1].objectCollisions = {} run(0.5)
L.over('busted', -500) check('the key brings the numbers at once', L.closePage() and sent.BeamForSpeedResult.how == 'busted') do local one_ = sent.BeamForSpeedResult local freed = 0 policecommand_boxTest.freed = function() freed = freed + 1 end local w = L.world().chase local was = w.caught w.caught = true check('closing them ends the arrest at once', L.closePage() and freed == 1 and not L.closePage() and freed == 1) w.caught = was policecommand_boxTest.freed = nil sent.BeamForSpeedResult = one_ end local one for _, g in ipairs(sent.BeamForSpeedResult.groups) do if g.name == 'Traffic' then for _, r in ipairs(g.rows) do if r.name == 'Drivers hit' then one = r.value end end end end check('drivers hit: ' .. tostring(one), one == '1') P.state = 'idle' run(0.3)
-- a car of the traffic: taken, driven, left
car(300, me.x + 5, me.y) me.id = 300 run(0.3) me.id = 1 run(3) check('the car he left stays where it is while he is near', cars[300])
map.objects[300].pos = vec3(me.x + 200, me.y, 0) run(1) check('and while he can see it', cars[300]) P.state = 'run' UNSEEN = true run(1) check('and during a chase', cars[300])
P.state = 'idle' run(1) check('then it is gone, and his own car is not', not cars[300] and cars[1]) UNSEEN = false
me.id = 302 run(0.3) me.id = 1 map.objects[302].pos = vec3(me.x + 900, me.y, 0) run(1) check('a car that was never one of the traffic stays for good', cars[302])
do local x, y, vx, vy = L.track(1) check('where a car is now, for the map', x == map.objects[1].pos.x and vx == 0 and L.track('nobody') == nil) end
do -- he hits somebody and drives on: the clock runs on the display, the place is marked, and coming back ends it
  map.objects[1].vel.y = 0 T.list = {{key = 'c7', id = 307, x = me.x, y = me.y + 30, z = 0, dx = 0, dy = 1, speed = 0, length = 4.5, width = 1.9, kind = 'civil', real = true}} car(307, me.x, me.y + 30) run(12)
  map.objects[1].vel.y = 14 local n = 0 while T.list[1].y - me.y > 4.7 and n < 100 do n = n + 1 run(0.05) end
  map.objects[1].objectCollisions[307] = 1 run(0.1) map.objects[1].objectCollisions = {} map.objects[1].vel.y = 14
  local h = {} run(2) local price, away = L.claim() L.fields(h) local mark for _, m in ipairs(L.places()) do if m.name == 'Insurance' then mark = m end end
  check('a crash: the clock is on the display (' .. tostring(h.event and h.event.text) .. ', ' .. tostring(h.event and h.event.left) .. ' s)', price and h.event and h.event.title == 'CRASH' and h.event.left >= 8 and h.event.left <= 16 and h.event.part < 1)
  check('and where he stands is on the map', mark and mark.kind == 'event' and math.abs(mark.y - T.list[1].y) < 1)
  map.objects[1].vel.y = -12 n = 0 while me.y > T.list[1].y + 7 and n < 100 do n = n + 1 run(0.05) end map.objects[1].vel.y = 0 run(0.5) price, away = L.claim()
  check('back with him: $' .. tostring(price), price and away < 10 and L.settle() and not L.claim()) h = {} L.fields(h) check('and the clock is gone', not (h.event and h.event.title == 'CRASH'))
end
for _, case in ipairs({'gone', 'moved', 'reset far', 'left him', 'stays'}) do -- the other car is gone after a reset, or put somewhere else: nobody is left who could call
  T.list, me.x = {}, me.x run(12)
  map.objects[1].vel.y = 0 T.list = {{key = 'c8', id = 308, x = me.x, y = me.y + 30, z = 0, dx = 0, dy = 1, speed = 0, length = 4.5, width = 1.9, kind = 'civil', real = true}} car(308, me.x, me.y + 30) run(1)
  map.objects[1].vel.y = 14 local n = 0 while T.list[1].y - me.y > 4.7 and n < 100 do n = n + 1 run(0.05) end
  map.objects[1].objectCollisions[308] = 1 run(0.1) map.objects[1].objectCollisions = {} map.objects[1].vel.y = 0 run(1)
  local was, h = L.claim(), {}
  if case == 'reset far' or case == 'left him' then map.objects[1].vel.y = 45 run(3) map.objects[1].vel.y = 0 run(0.1) end
  if case == 'reset far' or case == 'gone' or case == 'stays' then L.reset(1) end
  if case == 'moved' then T.list[1].x = T.list[1].x + 600 elseif case ~= 'stays' then T.list = {} end
  run(1.5) L.fields(h)
  local clock, want = L.claim() ~= nil, case == 'stays' or case == 'left him'
  check('the car he hit, ' .. case .. ': ' .. (want and 'the clock runs on' or 'no clock any more'), was and clock == want and (h.event and h.event.title == 'CRASH' or false) == want)
  local calls = #said
  if not want then run(25) check('and nobody calls the police', #said == calls and not L.claim()) end
  if case == 'left him' then -- the driver goes on far ahead in a new car, and his old one is somebody else's now, right in front of the player
    local hx, hy = me.x, me.y - 135
    for _, ahead in ipairs({{key = 'c9', id = 308}, {key = 'c8', id = 309}}) do
      ahead.x, ahead.y, ahead.z, ahead.dx, ahead.dy, ahead.speed, ahead.length, ahead.width, ahead.kind, ahead.real = me.x, me.y + 60, 0, 0, 1, 10, 4.5, 1.9, 'civil', true
      T.list = {ahead} run(0.3) L.claim()
      local mark for _, m in ipairs(L.places()) do if m.name == 'Insurance' then mark = m end end
      check('driven away: the mark stays where it happened, not on ' .. ahead.key .. ' in car ' .. ahead.id, mark and math.abs(mark.x - hx) < 3 and mark.y < me.y - 100, mark and mark.y - me.y)
    end
  end
  L.settle() run(0.5)
end
-- 200 km/h
T.road = {on = true, limit = 60, against = false} T.list = {} map.objects[1].vel.y = 60 run(12) L.fields(hud) local R = hud.rewards check('high speed runs: a row that counts up, the chain holds', R.items[1].name == 'HIGH SPEED' and R.items[1].live and R.items[1].value > 5 and R.chain > 0.9 and R.mult > 1) map.objects[1].vel.y = 40 run(3) check('fast driving pays a little: $' .. (TRICKS or 0), (TRICKS or 0) >= 5 and TRICKS < 100) L.fields(hud) check('and shows', hud.rewards and hud.rewards.n > 0)
do -- the frame rate: this test runs with 20 pictures per second, so everything is thinned out. With 60 it all comes back
  policecommand_boxTest.fewer = function(n) P.less = n end
  check('20 per second: the least traffic', S.ease == 3 and S.share == 0.68) local told, was = '', log log = function(l, t, m) if tostring(m):find('Frame rate, last') then told = m end return was(l, t, m) end
  for _ = 1, 160 do run(1.25, 1 / 60) end check('60 per second: everything is back (' .. S.ease .. ', ' .. tostring(P.less) .. ')', S.ease == 0 and S.share == 1 and P.less == 0) log = was print('      ' .. told) check('a line in the log once a minute', told:find('60 on average'))
end
do -- the first line of a pursuit, a report, the speed gun and the detector
  run(120, 0.25) L.over('over') local beeps = {} o_ear = function(n) beeps[#beeps + 1] = n end
  P.state = 'idle' T.list, P.chase.caught, P.order = {}, nil, nil
  core_vehicles.getVehicleDetails = function() return {current = {color = {x = 0.95, y = 0.95, z = 0.95, w = 1}}, model = {Type = 'Car', ['Body Style'] = 'Coupe'}, configs = {Power = 500, Weight = 1400}} end
  local function free() P.state = 'idle' run(40, 0.25) L.over('over') run(1) end
  -- the speed gun
  T.where = function(k) for _, c in ipairs(T.list) do if c.key == k then return c.x, c.y, 0 end end end
  traffic.where, traffic.free = T.where, function(k) T.freed = k end
  traffic.park = function(o) T.parked = o patrol('trap', 240, o.x, o.y) T.list[#T.list].speed = 0 P.lent[240] = {id = 240, car = 'cruiser', length = 4.8, width = 1.9} car(240, o.x, o.y) return 'trap' end
  traffic.spot = function(q) T.asked = q return me.x + 3, me.y + 700, 0, 0, 1, 7 end
  T.road = {on = true, limit = 80 / 3.6, against = false, width = 7, dist = 0}
  map.objects[1].vel.y = 21 local n = 0 while not T.parked and n < 400 do n = n + 1 run(1) end
  check('a speed gun gets a place beside a fast straight road after ' .. n .. ' s', T.parked and T.asked.where == 'shoulder' and T.asked.out and T.parked.kind == 'patrol')
  run(8) check('driving properly: silent', #beeps == 0 and P.state == 'idle')
  map.objects[1].vel.y = 156 / 3.6 local h, first, stood = {}, nil, nil for _ = 1, 200 do run(0.05) L.fields(h) if h.detector and h.detector.kind == 'laser' then stood = stood or h.detector.text if h.detector.left then first = h.detector break end end end
  check('too fast: the laser, ' .. tostring(first and first.speed) .. ' in ' .. tostring(first and first.limit) .. ', ' .. tostring(first and first.left) .. ' s left', first and first.speed == 156 and first.limit == 80 and first.left > 2.5 and first.left <= 3)
  run(2) check('and it beeps: ' .. #beeps, #beeps >= 3 and beeps[#beeps] == 'detector_laser' and P.state == 'idle') run(3)
  check('did not slow down: ' .. tostring(P.order and P.order.line), P.state == 'run' and P.order.line == 'White sports coupe, 156 in an 80 zone, in pursuit' and P.order.units[1].id == 240)
  L.fields(h) run(0.2) L.fields(h) check('no detector in a chase', h.detector == nil)
  -- somebody reports him
  P.chase.heat.level, P.chase.unseen, P.chase.units = 4, 30, {} T.list = {} map.objects[1].vel.y = 22 run(1) policecommand_boxTest.report = function(r) P.told = r return true end
  car(241, me.x, me.y + 14) T.list[1] = {key = 'c1', id = 241, x = me.x, y = me.y + 14, z = 0, dx = 0, dy = 1, speed = 10, length = 4.5, width = 1.8, kind = 'civil', real = true, damage = 0}
  run(0.4) map.objects[1].objectCollisions[241] = 1 run(0.1) map.objects[1].objectCollisions[241] = nil run(6)
  check('hit a driver while they search: ' .. tostring(P.told and P.told.line), P.told and P.told.by == 'driver' and P.told.line:find('^Caller reports a white sports coupe') and P.told.y < me.y - 50)
  local heard for _, t in ipairs(said) do heard = heard or t == 'A driver reported you' end check('and he is told', heard)
  P.stop = {phase = 'signal', part = 0, time = 1, ignored = 0} L.fields(h) local a = h.stop.phase P.stop.time, P.stop.ignored = 8, 5 L.fields(h) check('pull over: ' .. a .. ', then ' .. h.stop.phase, a == 'ask' and h.stop.phase == 'aside') P.stop = nil
  P.state = 'idle' T.list = {} map.objects[1].vel.y = 0 run(1)
  L.world().known = 0 free() T.road = {on = true, limit = 80 / 3.6, against = false, width = 7, dist = 0} traffic.spot, traffic.park = function() end, function() end
  -- hit and run, and nobody saw it but the driver
  local law = L.world() P.order, T.goes = nil, {} local lawLib = require('/lua/ge/extensions/beamforspeed/lib/law') local call = lawLib.call
  for _, i in ipairs({250, 251, 252, 253}) do P.lent[i] = {id = i, car = 'cruiser', length = 4.8, width = 1.9} car(i, 9000, 9000) end
  patrol('q1', 250, me.x + 700, me.y) local px, py = me.x, me.y - 900 local once = true
  lawLib.call = function(l) if once then once = nil return {x = px, y = py, z = 0, heat = 3, why = 'Hit and run', key = 'c9'} end end run(0.5) lawLib.call = call
  check('a call: no chase, they do not know where he is', P.state == 'idle' and P.order == nil and said[#said] == 'Somebody called the police. They look for a white sports coupe where it happened')
  check('one drives to the place, not to him', T.goes.q1 and T.goes.q1[1] == px and T.goes.q1[2] == py and T.goes.q1[3].siren)
  L.fields(h) run(20) check('still nobody after him', P.state == 'idle') T.list[1].x, T.list[1].y, T.list[1].dx, T.list[1].dy = me.x + 40, me.y, 1, 0 run(3) check('with his back to it he does not see the car', P.state == 'idle') T.list[1].dx = -1 run(3)
  check('a patrol sees the car: now they come, ' .. tostring(P.order and P.order.line), P.state == 'run' and P.order.heat == 3 and P.order.units[1].id == 250 and P.order.line == 'White sports coupe, hit and run, in pursuit') T.list = {} free()
  once = true lawLib.call = function(l) if once then once = nil return {x = px, y = py, z = 0, heat = 3, why = 'Hit and run'} end end run(0.5) lawLib.call = call T.list = {} P.order = nil
  check('another colour: they look for the old one', L.newLook() and not L.newLook()) patrol('q2', 251, me.x + 40, me.y) run(3) check('and do not know him', P.state == 'idle') T.list = {}
  once = true lawLib.call = function(l) if once then once = nil return {x = px, y = py, z = 0, heat = 1, why = 'Hit and run'} end end run(0.5) lawLib.call = call run(130, 0.1) check('later they give up: ' .. said[#said], P.state == 'idle' and said[#said] == 'The police have stopped looking for you')
  -- revving beside a patrol
  patrol('q3', 252, me.x + 8, me.y) T.list[1].speed = 0 P.order = nil extra.revs = 0.15 run(10) check('standing beside a patrol: nothing', P.state == 'idle' and L.world().me.revs.time == 0)
  extra.revs = 0.85 run(1) extra.revs = 0.2 run(0.5) extra.revs = 0.85 run(1) local r = L.world().me.revs check(string.format('revs for the events: level %.2f, %.1f s with a break', r.level, r.time), r.level > 0.8 and r.time > 1.8 and r.time < 2.3)
  check('first he looks: ' .. said[#said], said[#said]:find('^The officer looks at you') and P.state == 'idle') run(4) check('then he comes, heat 1: ' .. tostring(P.order and P.order.line), P.state == 'run' and P.order.heat == 1 and P.order.units[1].id == 252 and P.order.line:find('provoking a patrol'))
  T.list = {} free() patrol('q4', 253, me.x + 8, me.y) T.list[1].speed = 0 map.objects[1].vel.y = 8 P.order = nil for _ = 1, 30 do run(0.2) T.list[1].y = me.y end check('driving past with high revs is no provocation', P.state == 'idle' and L.world().me.revs.time == 0) extra.revs = nil T.list = {} map.objects[1].vel.y = 0
  -- the unmarked car
  local lent traffic.spot = function() return me.x + 3, me.y + 700, 0, 0, 1, 7 end P.lent[260] = nil car(260, 9000, 9000)
  policecommand_boxTest.lendUnmarked = function() if lent then return end lent = {id = 260, car = 'unmarked', length = 5, width = 2} P.lent[260] = lent return lent end
  T.parked = nil traffic.park = function(q) T.parked = q patrol('hid', q.id or 240, q.x, q.y) T.list[#T.list].speed = 0 car(q.id or 240, q.x, q.y) return 'hid' end be = {getSurfaceHeightBelow = function() return 0 end}
  local was = castRayStatic castRayStatic = function(from, dir, len) return len end
  package.loaded['/lua/ge/extensions/beamforspeed/lib/hidingplace'] = nil local hid = require('/lua/ge/extensions/beamforspeed/lib/hidingplace') hid.find = function(G, s) T.spot = s return {x = s.x + 14 * s.right, y = s.y, z = 0, dx = -1, dy = 0, kind = 'side'} end
  local trap = require('/lua/ge/extensions/beamforspeed/lib/speedtrap') trap.HIDES = 1 map.objects[1].vel.y = 21 n = 0 while not (T.parked and T.parked.id) and n < 900 do n = n + 1 run(1) if P.state == 'run' then free() end if T.parked and not T.parked.id then T.parked = nil end if n % 60 == 0 then T.list = {} end end
  check('an unmarked car hides beside the road', T.parked and T.parked.id == 260 and T.parked.kind == 'patrol' and T.spot.right == -1) T.list = {T.list[#T.list]}
  local seen, beep = 0, 0 beeps = {} map.objects[1].vel.y = 156 / 3.6 h = {} P.order = nil local far for _ = 1, 500 do run(0.05) for _, m in ipairs(L.places()) do if m.kind == 'patrol' and P.state == 'idle' and not far then seen = seen + 1 end end L.fields(h) if h.detector and not far then far = {h.detector.kind, T.list[1] and math.abs(T.list[1].y - me.y) or 0} end if P.state == 'run' then break end end
  check('neither the map nor the detector knows of it before the laser (' .. tostring(far and far[1]) .. string.format(', %.0f m)', far and far[2] or -1), seen == 0 and far and far[1] == 'laser' and far[2] <= 155)
  check('he does not slow down: it comes', P.state == 'run' and P.order.units[1].id == 260) castRayStatic = was map.objects[1].vel.y = 0 P.state = 'idle' T.list = {} run(1)
end
L.stop() check('all put away', not T.on and not cars[501] and not cars[502] and not L.isRunning()) L.fields(hud) check('nothing on the display', hud.rewards == nil)
FREE, T.n = 1.5, 0 L.start({say = nop, earn = nop, money = function() return 0 end}, traffic) SPAWNED = '' run(8) check('little memory: no trucks, all else works', SPAWNED == '' and L.isRunning()) L.stop()
traffic.isReady, traffic.progress = function() return false end, function() return 0.3, 'x' end L.start({say = nop, earn = nop, money = function() return 0 end}, traffic) run(295) check('never stuck in the loading screen', L.isRunning() and up == nil) L.stop()
for _, m in ipairs(logged) do print('      log: ' .. m) end check('nothing broke on the way', #logged <= 1)
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' WRONG') assert(bad == 0)
