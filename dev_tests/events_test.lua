-- Random events: every kind through every ending, choosing and spacing, an hour of driving, nothing left behind.
-- The traffic, the police and the player here are small stand-ins that keep to the contract (Round J in INTERFACES.md).
-- Usage: run_lua.py dev_tests/events_test.lua [hour]
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local logs = {}
log = function(level, _, text) if level ~= 'I' then logs[#logs + 1] = text end end -- the diary of the events is no fault
map = {objects = {}}
local sent = {}
function getObjectByID(id) return {queueLuaCommand = function(_, text) sent[#sent + 1] = {id = id, text = text} assert(loadstring(text), 'a command that is no Lua: ' .. text) end} end

local VIEW = {bags = 0, zone = nil, offs = 0} -- instead of what one sees: only the orders are written down. Without a place of its own the rules use theirs
VIEW.place = function() return end
VIEW.zone = function(x, y, z, r, inside) VIEW.at = {x = x, y = y, r = r, inside = inside} end
VIEW.bag = function(x, y, z) VIEW.bags, VIEW.from = VIEW.bags + 1, {x = x, y = y, z = z} end
VIEW.off = function() VIEW.at, VIEW.offs = nil, VIEW.offs + 1 end
VIEW.update, VIEW.remove, VIEW.prepare = function() end, function() end, function() end
package.loaded['policecommand/lua/ge/extensions/beamforspeed/cashview'] = VIEW
local diary = {}
do local old = log log = function(level, tag, text) if level == 'I' then diary[#diary + 1] = text end old(level, tag, text) end end
local function wrote(text) for _, l in ipairs(diary) do if l:find(text, 1, true) then return true end end return false end
local E = require('/lua/ge/extensions/beamforspeed/events')
local core = require('/lua/ge/extensions/beamforspeed/lib/eventcore')
local small = require('/lua/ge/extensions/beamforspeed/lib/eventkinds')
local robbery = require('/lua/ge/extensions/beamforspeed/lib/eventrobbery')

local bad, good = 0, 0
local function check(ok, what)
  if ok then good = good + 1 else bad = bad + 1 print('WRONG ' .. what) end
end

local function far(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

---------------------------------------------------------------------------------------------------
-- A world: streets every 500 m in both directions
---------------------------------------------------------------------------------------------------

local seed = 1
local function random(n)
  seed = (seed * 16807) % 2147483647
  local r = seed / 2147483647
  return n and math.floor(r * n) + 1 or r
end

local joined = {} -- guards the police have taken over
local W, T, o, money, said, crimes, wanted, busy, guided, me, nextKey, nextId, notes
local SIZE = 2500 -- 110 km of road: with 700 drivers about 6 on each km, one in 12 of them a patrol
local LIMIT = 20

ears, news = {}, nil -- the sounds, and the last alert of a new event
local function build(opts)
  opts = opts or {}
  me = {id = 1, x = 0, y = 0, z = 0, dx = 1, dy = 0, vx = 0, vy = 0, vz = 0, speed = 0, damage = 0, slide = 0}
  money, said, crimes, wanted, busy, guided, sent = 0, {}, {}, {}, nil, nil, {}
  notes = {near = 0, seenGone = 0}
  joined = {}
  nextKey, nextId = 0, 100
  map.objects = {}
  T = {all = {}, taken = {}}
  local function add(d)
    nextKey = nextKey + 1
    d.key = nextKey
    d.length, d.width, d.z = 4.6, 1.9, d.z or 0
    T.all[d.key] = d
    return d
  end
  function T.spot(q)
    local nx, ny = q.near.x or q.near[1], q.near.y or q.near[2]
    for _ = 1, 30 do
      local a, r = random() * 2 * math.pi, q.min + (q.max - q.min) * random()
      local x, y = nx + math.cos(a) * r, ny + math.sin(a) * r
      local alongX = random() < 0.5
      if alongX then y = math.floor(y / 500 + 0.5) * 500 else x = math.floor(x / 500 + 0.5) * 500 end
      local d = far(x, y, nx, ny)
      if math.abs(x) < SIZE and math.abs(y) < SIZE and d >= q.min and d <= q.max then
        local s = random() < 0.5 and 1 or -1
        return x, y, 0, alongX and s or 0, alongX and 0 or s, 3.5
      end
    end
  end
  function T.park(p)
    if opts.noPark then return end
    if p.model == 'patrol' then
      local n = 0
      for _, d in pairs(T.all) do if d.kind == 'patrol' and d.actor then n = n + 1 end end
      if opts.noPatrol or n >= 4 then return end
    end
    if far(p.x, p.y, me.x, me.y) < 690 then notes.near = notes.near + 1 end
    local d = add({kind = p.kind, x = p.x, y = p.y, z = p.z, dx = p.dx, dy = p.dy, speed = 0, v0 = 0, actor = true, look = p.look, own = p.id, model = p.model})
    return d.key
  end
  function T.free(key) local d = T.all[key] if d then d.goal, d.v0, d.done = nil, 0.8 * LIMIT, nil end end
  function T.goTo(key, x, y, z, how)
    local d = T.all[key]
    if not d then return end
    d.goal, d.v0, d.done = {x = x, y = y}, LIMIT * (how and how.speed or 1), how and how.done
  end
  function T.vanish(key)
    local d = T.all[key]
    if not d then return end
    if far(d.x, d.y, me.x, me.y) < 400 then notes.seenGone = notes.seenGone + 1 end
    if not d.actor then notes.natives = (notes.natives or 0) + 1 end
    T.all[key] = nil
    if d.id then map.objects[d.id] = nil end
  end
  function T.hidden(x, y) return T.dark == true and far(x, y, me.x, me.y) > 150 end
  function T.sendAway(key) local d = T.all[key] if not d then return false end T.sent = (T.sent or 0) + 1 T.all[key] = nil if d.id then map.objects[d.id] = nil end return true end
  function T.take(key)
    local d = T.all[key]
    if not d or opts.noBody then return end
    if not d.id then nextId = nextId + 1 d.id = d.own or nextId end
    d.goal, d.v0, d.held = nil, 0, true
    T.all[key], T.taken[d.id] = nil, d
    return d.id, d.x, d.y, d.z, d.dx, d.dy, d.speed
  end
  function T.giveBack(id, kind)
    local d = T.taken[id]
    if not d then return end
    T.taken[id], d.held = nil, nil
    add(d)
    d.kind = kind
    return d.key
  end
  function T.tell(key, text) local d = T.all[key] if d and d.id then sent[#sent + 1] = {id = d.id, text = text} assert(loadstring(text), text) end end
  local list = {}
  function T.cars() return list end
  function T.move(dt)
    for i = #list, 1, -1 do list[i] = nil end
    local function run(d)
      local v = d.stopped and 0 or d.v0
      d.speed = d.speed + math.max(-10 * dt, math.min(4 * dt, v - d.speed))
      if d.speed > 0 then
        if d.goal then -- first along x, then along y
          local gx, gy = d.goal.x - d.x, d.goal.y - d.y
          if math.abs(gx) > 5 then d.dx, d.dy = gx > 0 and 1 or -1, 0 elseif math.abs(gy) > 5 then d.dx, d.dy = 0, gy > 0 and 1 or -1
          else d.goal, d.v0 = nil, 0 if d.done then local f = d.done d.done = nil f(d.key) end end
        elseif math.abs(d.x) > SIZE or math.abs(d.y) > SIZE then d.dx, d.dy, d.x, d.y = -d.dx, -d.dy, math.max(-SIZE, math.min(SIZE, d.x)), math.max(-SIZE, math.min(SIZE, d.y))
        elseif not d.held and random() < dt * 0.03 then d.dx, d.dy = d.dy, -d.dx end
        d.x, d.y = d.x + d.dx * d.speed * dt, d.y + d.dy * d.speed * dt
      end
      local r = far(d.x, d.y, me.x, me.y)
      if d.held or r < 180 then
        if not d.id then nextId = nextId + 1 d.id = d.own or nextId end
        d.real = true
        local m = map.objects[d.id] or {pos = {}, vel = {}, damage = 0}
        map.objects[d.id] = m
        m.pos.x, m.pos.y, m.pos.z, m.vel.x, m.vel.y, m.damage = d.x, d.y, d.z, d.dx * d.speed, d.dy * d.speed, d.damage or 0
      elseif d.id then map.objects[d.id] = nil d.id, d.real = nil, false end
      if not d.held and r < 750 then list[#list + 1] = d end
    end
    for _, d in pairs(T.all) do run(d) end
    for _, d in pairs(T.taken) do run(d) end
  end
  for i = 1, opts.drivers or 0 do
    local s = random() < 0.5 and 1 or -1
    local alongX = random() < 0.5
    local x, y = (random() * 2 - 1) * SIZE, (random() * 2 - 1) * SIZE
    if alongX then y = math.floor(y / 500 + 0.5) * 500 else x = math.floor(x / 500 + 0.5) * 500 end
    add({kind = i % 14 == 0 and 'racer' or i % 12 == 0 and 'patrol' or 'civil', x = x, y = y, dx = alongX and s or 0, dy = alongX and 0 or s, speed = 14, v0 = 0.8 * LIMIT})
  end
  T.add = add
  W = {time = 0, me = me, cars = T.cars(), cops = {}, road = {on = true, limit = LIMIT, width = 7}, chase = {on = false, heat = 0, unseen = 0, caught = false}, busy = nil, touching = {}}
  o = {traffic = T, random = random, density = opts.density,
    say = function(text, _, more) said[#said + 1] = text news = more or news end, ear = function(name) ears[#ears + 1] = name end,
    earn = function(n) money = money + n end,
    guide = function(x, y) guided = x and {x = x, y = y} or nil end,
    crime = function(kind, x, y, z, who) crimes[#crimes + 1] = {kind = kind, who = who} end,
    wanted = function(heat, why, held)
      wanted[#wanted + 1] = heat
      if opts.police == false then return end
      if held and opts.seats ~= false then for i = #held, 1, -1 do joined[#joined + 1] = held[i] T.taken[held[i]] = nil map.objects[held[i]] = nil table.remove(held, i) end end -- they are police cars now, not ours any more
      W.chase.on, W.chase.heat = true, math.max(W.chase.on and W.chase.heat or 0, heat)
    end,
    busy = function(name) if name == nil then if busy == 'event' then busy = nil end W.busy = busy return true end if busy and busy ~= name then return false end busy = name W.busy = busy return true end}
  E.stock('bank', opts.bank ~= false and 9001 or nil)
  E.stock('tow', opts.tow ~= false and 9002 or nil)
  E.stock('armor', opts.armor ~= false and 9003 or nil)
  E.stock('armor2', opts.armor ~= false and opts.armor2 ~= false and 9004 or nil)
  E.setDensity(1)
  E.start(o)
end

local hud = {}
local function tick(dt)
  dt = dt or 0.05
  W.time = W.time + dt
  T.move(dt)
  me.vx, me.vy = me.dx * me.speed, me.dy * me.speed
  W.busy = busy
  E.update(W, dt)
  hud.prompt = nil
  E.fields(hud)
  for i = #W.touching, 1, -1 do W.touching[i] = nil end
end

local function stand(seconds, stop) for _ = 1, seconds / 0.05 do me.speed = 0 tick() if stop and stop() then return true end end end
local function go(x, y, speed, reach, seconds)
  for _ = 1, (seconds or 600) / 0.05 do
    local tx, ty = type(x) == 'table' and x.x or x, type(x) == 'table' and x.y or y
    local d = far(me.x, me.y, tx, ty)
    if d <= (reach or 1) then return true end
    me.dx, me.dy, me.speed = (tx - me.x) / d, (ty - me.y) / d, math.min(speed or 30, math.max(2, d * 4))
    me.x, me.y = me.x + me.dx * me.speed * 0.05, me.y + me.dy * me.speed * 0.05
    tick()
  end
end
local function hit(a, n, damage) me.dx, me.dy = -a.dx, -a.dy for _ = 1, n or 1 do W.touching[1] = a.id me.speed = 25 a.damage = (a.damage or 0) + (damage or 0) tick(0.1) for _ = 1, 10 do tick(0.1) end end end

local function running(kind) for _, e in ipairs(E.info().events) do if not kind or e.kind == kind then return e end end end
local function count(kind) return E.info().count[kind] end
local function find(name) for _, d in pairs(T.all) do if d.actor and (not name or d.kind == name or d.own == name or d.model == name) then return d end end end
function rings() local n = 0 for _, e in ipairs(ears) do if e == 'event_new' then n = n + 1 end end return n end
local function has(text) for _, s in ipairs(said) do if s:find(text, 1, true) then return true end end return false end
local function actorsLeft()
  local n = 0
  for _, d in pairs(T.all) do if d.actor then n = n + 1 end end
  for _ in pairs(T.taken) do n = n + 1 end
  return n
end
-- away from everything, and nothing may be left
local function clean(what)
  E.setDensity(0)
  W.chase.on, W.chase.caught = false, false
  go(me.x > 0 and me.x - 3300 or me.x + 3300, me.y, 60)
  stand(2)
  local own = 0
  for _, d in pairs(T.all) do if d.actor then own = own + 1 end end
  check(own == 0 and next(T.taken) == nil and E.info().left == 0 and #E.info().events == 0, what .. ': nothing is left behind (' .. actorsLeft() .. ', ' .. E.info().left .. ', ' .. #E.info().events .. ')')
  check(busy == nil and guided == nil, what .. ': the player is free again')
  check(notes.near == 0 and notes.seenGone == 0, what .. ': nothing appears or goes near the player ' .. notes.near .. ' ' .. notes.seenGone)
  E.stop()
end

local function start(kind, opts)
  build(opts)
  E.setDensity(0) -- nothing else comes in between
  E.setDensity(1)
  for _ = 1, 400 do
    E.force(kind)
    for _ = 1, 10 do tick(0.1) if running(kind) then break end end
    if running(kind) then break end
  end
  E.setDensity(0)
  local e = running(kind)
  if not e then check(false, kind .. ' does not start') end
  return e
end

local function only() local list = {} for _, d in pairs(T.all) do if d.actor then list[#list + 1] = d end end table.sort(list, function(a, b) return a.key < b.key end) return list[1], list[2], list[3] end

---------------------------------------------------------------------------------------------------
-- Every event, every ending
---------------------------------------------------------------------------------------------------

-- traffic stop
start('stop')
local car, cop = only()
check(cop and cop.kind == 'patrol' and cop.look.beacon and math.abs(far(car.x, car.y, cop.x, cop.y) - 9) < 0.1, 'stop: the patrol with lights stands behind the car')
go(car, nil, 15, 30) go(car.x + 80, car.y, 15)
check(#crimes == 0 and money == 0, 'stop: who drives past normally has no trouble')
stand(140)
check(not running('stop') and car.v0 > 0, 'stop: after a while both drive on')
clean('stop, watched')
start('stop')
car = only()
go(car, nil, 45, 5)
check(#crimes == 1 and crimes[1].kind == 'reckless' and crimes[1].who[1] and money == small.PAY.stop, 'stop: flying past brings the patrol after the player')
clean('stop, reckless')
start('stop') W.busy, busy = 'race', 'race'
go(only(), nil, 45, 5)
check(#crimes == 0, 'stop: not during a race') busy = nil
clean('stop, race')

build({noPatrol = true}) tick(0.1) tick(0.1) E.force('stop') for _ = 1, 20 do tick(0.1) end
check(not running('stop') and actorsLeft() == 0, 'stop: no patrol free: nobody is left standing there') E.stop()

-- breakdown in the lane
start('lane')
car = only()
go(car, nil, 20, 5)
check(not hud.prompt and has('You can push') and news and news.kind == 'event' and news.title == 'Breakdown' and car.look.hazards, 'lane: the player is told what he can do')
me.speed = 3 tick(0.1) W.touching[1] = car.id tick(0.1) tick(0.1)
check(busy == 'event' and next(T.taken), 'lane: pushing starts it')
check(E.owns(car.id) and E.mayHit(car.id), 'lane: the car is ours, and may be touched')
local rx, ry = car.dy, -car.dx
for _ = 1, 40 do car.x, car.y = car.x + rx * 0.1, car.y + ry * 0.1 tick(0.1) end
check(money == small.PAY.lane, 'lane: off the lane it pays ' .. money)
clean('lane, pushed')
for _, how in ipairs({'left', 'crash'}) do -- into the other lane, or against something: no money
  start('lane') car = only() go(car, nil, 20, 5) me.speed = 3 tick(0.1) W.touching[1] = car.id tick(0.1) tick(0.1)
  local lx, ly = -car.dy, car.dx
  if how == 'left' then for _ = 1, 45 do car.x, car.y = car.x + lx * 0.1, car.y + ly * 0.1 tick(0.1) end
  else for i = 1, 40 do car.x, car.y = car.x - lx * 0.1, car.y - ly * 0.1 if i == 5 then car.damage = 9000 end tick(0.1) end end
  check(money == 0 and count('lane').failed == 1, 'lane, ' .. how .. ': no money, got ' .. money)
  clean('lane, ' .. how)
end
start('lane') car = only() go(car, nil, 20, 5) me.speed = 20 hit(car)
check(money == 0 and count('lane').failed == 1, 'lane: ramming it pays nothing')
clean('lane, rammed')
start('lane') car = only() go(car, nil, 20, 5) me.speed = 3 tick(0.1) W.touching[1] = car.id tick(0.1) go(car.x + 100, car.y, 20)
check(money == 0 and count('lane').failed == 1, 'lane: giving up is fine')
clean('lane, given up')
start('lane', {noBody = true}) car = only() go(car, nil, 20, 5) me.speed = 3 tick(0.1) W.touching[1] = car.id tick(0.1) tick(0.1)
check(busy == nil and running('lane'), 'lane: no real car free: nothing happens')
clean('lane, no body')

-- flat tyre or hood
start('shoulder') car = only()
check(car.look.hood or car.look.flat, 'shoulder: one can see what is broken')
check(not E.marks()[1] and not hud.prompt, 'shoulder: nothing is told from far away') go(car, nil, 20, 6) check(not hud.prompt and has('stop beside the car'), 'shoulder: offer') check(E.marks()[1].kind == 'event', 'shoulder: marked') stand(3)
check(busy == 'event' and hud.event and hud.event.part > 0.3, 'shoulder: helping takes a moment')
stand(4) check(money >= 50 and money <= 90, 'shoulder: small thanks ' .. money)
clean('shoulder, helped')
start('shoulder') car = only() go(car, nil, 20, 6) stand(2) go(car.x + 40, car.y, 10)
check(busy == nil and running('shoulder') and money == 0, 'shoulder: driving off early: can be done later')
W.chase.on = true go(car, nil, 20, 6) stand(8) check(money == 0 and busy == nil and not hud.prompt, 'shoulder: not during a chase')
clean('shoulder, chase')
start('shoulder') car = only() go(car, nil, 20, 6) stand(2) W.chase.on = true tick(0.1)
check(count('shoulder').failed == 1, 'shoulder: a chase ends it') clean('shoulder, chase starts')
start('shoulder') car = only() go(car, nil, 20, 6) T.all[car.key] = nil stand(6)
check(not running('shoulder'), 'shoulder: the car is gone, so is the event') clean('shoulder, destroyed')

-- rides
for _, kind in ipairs({'taxi', 'crash'}) do
  local function aboard(opts)
    start(kind, opts) car = only() go(car, nil, 20, 6) stand(4)
    check(E.marks()[1] and E.marks()[1].x == guided.x, kind .. ': the goal is on the circle')
    check(guided ~= nil and hud.event and hud.event.left, kind .. ': the way to the goal is shown, and the clock runs')
  end
  aboard() local d = far(me.x, me.y, guided.x, guided.y) go(guided.x, guided.y, 35, 3) stand(1)
  check(money > 200 and count(kind).done == 1, string.format('%s: %.1f km pay $%d', kind, d / 1000, money)) clean(kind .. ', done')
  aboard() stand(400) check(money == 0 and count(kind).failed == 1 and not guided, kind .. ': too late') clean(kind .. ', late')
  aboard() me.damage = 20000 tick(0.1) check(count(kind).failed == 1, kind .. ': too rough') clean(kind .. ', rough')
  aboard() me.id = 2 tick(0.1) check(count(kind).failed == 1, kind .. ': another car') clean(kind .. ', other car')
  aboard() me.x = me.x + 1000 tick(0.1) check(count(kind).failed == 1, kind .. ': put somewhere else') clean(kind .. ', reset')
  aboard() W.chase.on = true tick(0.1) check(count(kind).failed == 1, kind .. ': the police come') clean(kind .. ', chase')
  aboard() E.onBusted() check(count(kind).failed == 1 and busy == nil, kind .. ': busted') clean(kind .. ', busted')
  aboard() E.stop() check(actorsLeft() == 0 and busy == nil and guided == nil, kind .. ': the mode ends') notes.seenGone = 0 E.start(o) clean(kind .. ', mode ends')
end
start('crash', {noPatrol = true}) check(running('crash') and actorsLeft() == 2, 'crash: also without a patrol') clean('crash, no patrol')

-- tow truck
start('tow') car = only() go(car, nil, 12, 8) go(car.x + 200, car.y + 100, 12)
check(money == small.PAY.tow, 'tow: slowing down is noticed') clean('tow, slow')
start('tow') car = only() go(car, nil, 40, 8) go(car.x + 200, car.y + 100, 40)
check(money == 0, 'tow: nothing for racing past') clean('tow, fast')
build({tow = false}) tick(0.1) tick(0.1) check(E.force('tow') == false, 'tow: no truck, no event') E.stop()


-- behind him, the same way as him. m: how far, back: he comes the other way or the player drives past
function follow(car, m, s)
  for _ = 1, s * 20 do me.x, me.y, me.dx, me.dy, me.speed = car.x - m * car.dx, car.y - m * car.dy, car.dx, car.dy, car.speed tick() end
end

-- manhunt
local function hunt(opts)
  opts = opts or {} opts.drivers = 700
  start('manhunt', opts)
  local runner, police
  for _, d in pairs(T.all) do if d.goal and d.v0 > 30 then if d.kind == 'patrol' then police = d else runner = d end end end
  return runner, police
end
local runner, police = hunt()
check(runner and police and actorsLeft() == 0, 'manhunt: cars that were there anyway, nobody is made for it')
if runner then
  go(runner, nil, 70, 30) follow(runner, 45, 1.6) check(busy == 'event', 'manhunt: close to him it starts') hit(runner, 3)
  check(money == small.PAY.manhunt and next(T.taken), 'manhunt: three hard hits stop him') clean('manhunt, caught')
  runner = hunt() go(runner, nil, 70, 30) follow(runner, 45, 1.6) runner.stopped = true for _ = 1, 120 do me.x, me.y, me.speed = runner.x + 8, runner.y, 0 tick(0.05) end
  check(money == small.PAY.manhunt, 'manhunt: or he can not get past') clean('manhunt, blocked')
  runner = hunt() go(runner, nil, 70, 30) follow(runner, 45, 1.6) stand(60) check(count('manhunt').failed == 1 and money == 0, 'manhunt: he got away') clean('manhunt, lost')
  runner = hunt() W.chase.on = true tick(0.1) check(not running('manhunt') and not runner.goal, 'manhunt: the police are needed elsewhere') clean('manhunt, chase')
  runner = hunt({noBody = true}) go(runner, nil, 70, 30) follow(runner, 45, 1.6) hit(runner, 3) check(money == small.PAY.manhunt, 'manhunt: also when no body can be taken') clean('manhunt, no body')
end
build() tick(0.1) tick(0.1) check(E.force('manhunt') == false, 'manhunt: not without a patrol') E.stop()

-- drunk driver, stolen car
local function lent(kind, opts)
  opts = opts or {} opts.drivers = 700
  start(kind, opts)
  for _, d in pairs(T.all) do if d.goal then return d end end
end
car = lent('drunk') go(car, nil, 60, 20) follow(car, 40, 3) check(busy == 'event', 'drunk: starts') local v1 = car.v0 stand(0) for _ = 1, 160 do me.x, me.y = car.x - 20, car.y me.speed = car.speed tick() end
check(car.v0 ~= v1 and has('He will not stop'), 'drunk: he drives unevenly, and does not want to stop') car.stopped = true for _ = 1, 60 do me.x, me.y, me.speed = car.x + 7, car.y, 0 tick() end check(money == 0, 'drunk: standing still for a moment is not enough') for _ = 1, 140 do me.x, me.y, me.speed = car.x + 7, car.y, 0 tick() end
check(money == small.PAY.drunk and has('He gives up'), 'drunk: boxed in until he gives up ' .. money) 
car.stopped = false local ox, oy = car.x, car.y check(next(T.taken) ~= nil, 'drunk: he stands there at first') stand(90) check(next(T.taken) ~= nil and far(car.x, car.y, ox, oy) < 3, string.format('drunk: he never drives again: %.0f m', far(car.x, car.y, ox, oy)))
T.dark, T.sent = true, 0 stand(6) check(next(T.taken) ~= nil, 'drunk: next to him nothing happens to him') me.x = car.x + 200 stand(6) check(T.sent == 1 and next(T.taken) == nil, 'drunk: out of sight he is gone') T.dark = nil clean('drunk, stopped')
car = lent('drunk') go(car, nil, 60, 20) follow(car, 40, 3) for _ = 1, 100 do me.x, me.y = car.x - 20, car.y me.speed = car.speed tick() end car.stopped, car.damage = true, 31000 for _ = 1, 160 do me.x, me.y, me.speed = car.x + 7, car.y, 0 tick() end
stand(60) check(next(T.taken) ~= nil, 'drunk: a wrecked car cannot drive home') T.dark, T.sent = true, 0 me.x = car.x + 200 stand(6) check(T.sent == 1 and next(T.taken) == nil, 'drunk: it is cleared once nobody sees it, 200 m away') T.dark = nil clean('drunk, wrecked')
car = lent('drunk') go(car, nil, 60, 20) follow(car, 12, 2.5) hit(car, 6) car.stopped = true for _ = 1, 20 do me.x, me.y, me.speed = car.x + 7, car.y, 0 tick() end check(money == small.PAY.drunk, 'drunk: rammed until he has had enough ' .. money) clean('drunk, rammed')
car = lent('drunk') go(car, nil, 60, 20) follow(car, 40, 3) stand(60) check(money == 0 and count('drunk').failed == 1, 'drunk: lost ') clean('drunk, lost')
car = lent('stolen') go(car, nil, 60, 40) check(busy ~= 'event' and E.mayHit(car.id), 'stolen: hitting him is no accident, he calls nobody') follow(car, 40, 3) check(busy == 'event' and E.mayHit(car.id), 'stolen: starts')
for _ = 1, 540 do me.x, me.y, me.speed = car.x - 35 * car.dx, car.y - 35 * car.dy, car.speed tick() end
check(money == small.PAY.stolen, 'stolen: 25 s behind him ' .. money) clean('stolen, found')
car = lent('stolen') go(car, nil, 60, 40) follow(car, 40, 3) follow(car, 7, 2) check(not has('has noticed you'), 'stolen: right behind him for a moment is nothing') follow(car, 7, 4)
check(car.v0 > LIMIT * 1.5 and has('has noticed you'), 'stolen: too close, he runs') stand(60) check(count('stolen').failed == 1, 'stolen: lost') clean('stolen, lost')
car = lent('stolen') go(car, nil, 60, 40) follow(car, 40, 3) W.chase.on = true tick(0.1) check(count('stolen').failed == 1, 'stolen: chase') clean('stolen, chase')
-- ordinary traffic: whoever comes past, from the front or from behind, is nobody to be afraid of
for _, kind in ipairs({'stolen', 'drunk', 'manhunt'}) do
  for _, way in ipairs({-1, 1}) do
    local him
    if kind == 'manhunt' then him = hunt() else him = lent(kind) end
    for k = -60, 60 do -- 30 m/s faster than he is, or from the other side
      me.x, me.y = him.x + way * k * 1.5 * him.dx - 3.5 * him.dy, him.y + way * k * 1.5 * him.dy + 3.5 * him.dx
      me.dx, me.dy, me.speed = way * him.dx, way * him.dy, him.speed + 30
      tick()
    end
    check(busy == nil and not has('has noticed') and not has('will not stop'), kind .. (way > 0 and ': driving past him' or ': coming the other way') .. ' is nothing to him')
    clean(kind .. ', passed')
  end
end
print(string.format('  an event that comes up: %d quiet sounds so far, the last one: %s', rings(), tostring(news and news.title)))

---------------------------------------------------------------------------------------------------
-- Whoever was stopped stays stopped: neutral and by hand, never the brake pedal of the arcade gearbox alone (it is the reverse gear there)
---------------------------------------------------------------------------------------------------

for _, kind in ipairs({'drunk', 'manhunt'}) do
  local stop = false
  for _, c in ipairs(sent) do if c.text:find("'brake', 1", 1, true) then check(c.text:find("setGearboxMode('realistic')", 1, true) and c.text:find('shiftToGearIndex, 0', 1, true) and c.text:find("'parkingbrake', 1", 1, true), kind .. ': a held brake pedal without neutral') end end
end

---------------------------------------------------------------------------------------------------
-- The robbery
---------------------------------------------------------------------------------------------------

local push = hit -- without a dent
local function hit(d) -- a hard one: a sixth of what the car takes
  local e for _, k in ipairs(robbery.TIERS) do e = e or running(k) end
  local R = e and robbery.RULES[e.kind]
  push(d, 1, R and (d.kind == 'patrol' and robbery.GUARDS.patrol.crash or (d.id == 9003 or d.id == 9004) and robbery.GUARDS.armor.crash or R.crash) / 6 + 1 or 5000)
end
local function truckOf(kind) return find(robbery.RULES[kind].bank and 9001 or 'lansdale_facelift_security') end
local function meet(kind, opts)
  start(kind, opts)
  local t = truckOf(kind)
  check(t and t.goal and t.v0 < LIMIT, kind .. ': it drives a route at a normal speed')
  go(t, nil, 60, 25)
  local R = robbery.RULES[kind]
  local T = hud.target check(T and not hud.prompt and T.name == R.title and T.tier == R.tier and T.heat == (R.more or R.heat) and T.reward.hi == R.loot[2] and T.near > 0 and T.near <= 1, kind .. ': the card shows its tier and what it costs')
  check(has('take the money'), kind .. ': and an alert says so')
  local m = E.marks()[1] check(m and m.name and m.name:find(R.title, 1, true), kind .. ': and it has its name on the circle')
  check(E.mayHit(t.id), kind .. ': ramming it is a robbery, no accident')
  return t
end
local function stay(t, seconds, d) for _ = 1, seconds / 0.05 do me.x, me.y, me.speed = t.x - t.dx * (d or 9), t.y - t.dy * (d or 9), t.speed tick() end end

for _, kind in ipairs(robbery.TIERS) do
  local R = robbery.RULES[kind]
  local function phase() local e = running(kind) return e and e.phase end
  local function flees(opts)
    local t = meet(kind, opts) stay(t, 1) hit(t)
    check(phase() == 'flee' and t.v0 > LIMIT * 1.5, kind .. ': it runs')
    return t
  end
  local function opened(opts)
    VIEW.bags = 0
    local t = flees(opts)
    check(wanted[1] == R.at and (W.chase.heat == R.at or opts and opts.police == false) and #crimes == 1, kind .. ': the police come at once, at heat ' .. R.at)
    check(hud.event and not hud.event.left and hud.event.partName == 'Condition', kind .. ': no clock, only how it looks')
    local hits = 1
    while phase() == 'flee' and hits < 40 do stay(t, 1) hit(t) hits = hits + 1 end
    stay(t, 3)
    check(hits >= 3 and hits < 12, kind .. ': it takes some hits: ' .. hits)
    check(next(T.taken) and t.v0 == 0 and phase() == 'collect', kind .. ': broken open, it stops')
    check(#crimes == 1 and crimes[1].kind == 'robbery' and W.chase.heat == R.heat or opts and opts.police == false, kind .. ': one robbery, not two, at heat ' .. R.heat)
    return t
  end
  local t = opened()
  local doors, neutral for _, c in ipairs(sent) do
    doors = doors or c.text:find('doorRLLockCoupler', 1, true)
    neutral = neutral or c.id == t.id and c.text:find("setGearboxMode('realistic')", 1, true) and c.text:find("'parkingbrake', 1", 1, true)
  end
  check((not R.bank or doors) and neutral, kind .. ': the back doors open, and it stands in neutral with the handbrake')
  check(VIEW.at and far(VIEW.at.x, VIEW.at.y, t.x, t.y) > 5 and VIEW.bags <= 1 + R.bags * 0.7, kind .. ': the circle lies behind it')
  stay(t, R.load + 1)
  check(VIEW.bags == R.bags, kind .. ': one bag for every part of the money: ' .. VIEW.bags) check(not VIEW.at, kind .. ': and the light is gone')
  check(not R.more or wanted[#wanted] == R.more, kind .. ': the heat goes up with the money in the car')
  check(money == 0 and busy == 'event', kind .. ': loaded, but not his yet')
  check(hud.event and hud.event.x == nil, kind .. ': no mark while he only has to get away')
  for _, m in ipairs(E.marks()) do check(far(m.x, m.y, me.x, me.y) > 10, kind .. ': no mark on the player') end
  go(me.x + 900, me.y, 50) W.chase.on = false stand(3)
  check(money >= R.loot[1] and money <= R.loot[2], kind .. ': got away, pays ' .. money)
  check(hud.event and hud.event.text:find('The money is yours'), kind .. ': the end stays on the display') stand(8) check(not hud.event, kind .. ': and goes again') clean(kind .. ', robbed')

  t = opened() stay(t, R.load * 0.5 - 2) me.speed = 30 go(me.x + 100, me.y, 30) stand(6)
  check(hud.event and hud.event.text:find('Lose the police'), kind .. ': half of the money is money too') W.chase.on = false stand(3)
  check(money > 0 and money < R.loot[2] * 0.95, kind .. ': a part of it ' .. money) clean(kind .. ', part')

  t = opened() stay(t, R.load + 1) E.onBusted() stand(3) W.chase.on = false stand(3) check(money == 0 and count(kind).failed == 1, kind .. ': busted, the money is gone') clean(kind .. ', busted')
  t = opened() stay(t, R.load + 1) W.chase.caught = true stand(1) check(money == 0 and count(kind).failed == 1, kind .. ': caught') clean(kind .. ', caught')
  t = opened() stay(t, R.load + 1) E.stop() check(money == 0 and actorsLeft() == 0 and busy == nil, kind .. ': the mode ends with the money in the car') notes.seenGone = 0 E.start(o) clean(kind .. ', mode ends')
  t = flees() E.stop() check(actorsLeft() == 0 and busy == nil, kind .. ': the mode ends in the middle of the chase') notes.seenGone = 0 E.start(o) clean(kind .. ', mode ends early')
  t = opened() local got = hud.event and hud.event.part or 0 me.x = me.x + 300 stand(8) check(got > 0.05 and phase() == 'carry' or count(kind).failed == 1, kind .. ': left the rest of the money') W.chase.on = false stand(3) clean(kind .. ', money left')
  t = opened() T.taken[t.id] = nil map.objects[t.id] = nil stay(t, 6) check(not running(kind) or busy == 'event', kind .. ': the truck is taken off the map') if busy then W.chase.on = false stand(3) end clean(kind .. ', truck gone')
  t = opened({police = false}) stay(t, R.load + 1) go(me.x + 900, me.y, 30) stand(30) check(money > 0, kind .. ': nobody ever came') clean(kind .. ', no police')
  if not R.need then t = opened({noPatrol = true}) E.onBusted() clean(kind .. ', no escorts') end

  t = flees() stand(60) check(count(kind).failed == 1 and money == 0, kind .. ': it got away') clean(kind .. ', away')
  t = flees() t.stopped = true stay(t, 4) check(phase() == 'flee' and hud.event.text:find('Hold it there'), kind .. ': held for 4 s, he still tries') stay(t, 7) check(phase() == 'collect', kind .. ': then he gives up') E.onBusted() clean(kind .. ', held')
  t = flees() local whole = running(kind).health for _ = 1, 6 do stay(t, 1) push(t) end check(running(kind).health == whole and has('Pushing does not hurt it'), kind .. ': pushing it without a dent costs it nothing, and he is told') clean(kind .. ', pushed')
  t = meet(kind) stay(t, 1) t.stopped = true for _ = 1, 200 do me.x, me.y, me.dx, me.dy, me.speed = t.x + t.dx * 8, t.y + t.dy * 8, t.dy, -t.dx, 0 tick() end check(phase() ~= 'wait', kind .. ': blocking the road is a robbery too') clean(kind .. ', blocked')
  t = meet(kind) stay(t, 1) t.stopped = true for _ = 1, 200 do me.x, me.y, me.dx, me.dy, me.speed = t.x + t.dx * 8, t.y + t.dy * 8, t.dx, t.dy, 0 tick() end check(phase() == 'wait', kind .. ': waiting at a red light in front of it is not') clean(kind .. ', red light')
  t = meet(kind) busy = 'job' stay(t, 1) hit(t) check(#wanted == 0 and count(kind).failed == 1 and has('Finish what you are doing'), kind .. ': not in the middle of a job') busy = nil clean(kind .. ', job')
  t = meet(kind) W.chase.on, W.chase.heat = true, 2 stay(t, 1) hit(t) check(phase() == 'flee' and busy == 'event' and hud.event.left == nil, kind .. ': also when the police are there already') clean(kind .. ', chase before')
  t = meet(kind) t.stopped = true me.x = me.x - 300 stand(130) check(not running(kind), kind .. ': stuck without the player: it ends') clean(kind .. ', stuck')
  t = meet(kind) me.x = me.x - 300 for _ = 1, 8000 do me.x, me.y = t.x - 300, t.y tick() if not running(kind) then break end end check(not running(kind) and money == 0, kind .. ': it reaches the bank') clean(kind .. ', arrived')
end
do -- the tiers: every one of them rarer, dearer, harder and hotter than the one before
  local before, words = nil, {}
  for i, kind in ipairs(robbery.TIERS) do
    local R = robbery.RULES[kind]
    check(R.tier == i and robbery.LIST[i].id == kind, kind .. ': in order')
    if before then
      check(R.weight < before.weight and R.every > before.every, kind .. ': rarer')
      check(R.loot[1] > before.loot[2], kind .. ': more money, always')
      check((R.crash > before.crash or R.bank and not before.bank) and R.slow > before.slow, kind .. ': takes more') -- the bank truck hardly bends: less damage ends it, but that takes harder hits
      check((R.more or R.heat) > (before.more or before.heat) and R.load > before.load, kind .. ': more police, and longer to load')
    end
    before = R
  end
end
-- The guards: nobody drives off when the truck stands
local function broken(kind, opts) -- broken open, with the player behind it
  VIEW.bags, diary = 0, {}
  local t = meet(kind, opts) stay(t, 1) hit(t)
  for _ = 1, 40 do if running(kind).phase ~= 'flee' then break end stay(t, 1) hit(t) end
  stay(t, 3) check(running(kind).phase == 'collect', kind .. ': open')
  return t
end
for _, kind in ipairs({'guarded', 'convoy', 'heavy'}) do
  local t = broken(kind)
  check(#joined >= (kind == 'heavy' and 2 or 1) and wrote('joins the chase as a police car'), kind .. ': its patrol cars are cars of the chase now: ' .. #joined)
  check(not find('patrol'), kind .. ': and none of them drives on in the traffic') E.onBusted() clean(kind .. ', guards join')
  t = broken(kind, {seats = false}) stay(t, 4)
  local g = find('patrol')
  local comes = false for _ = 1, 100 do stay(t, 0.05) comes = comes or g and g.goal and far(g.goal.x, g.goal.y, me.x, me.y) < 40 and g.v0 > LIMIT * 1.5 end
  check(comes and far(g.x, g.y, me.x, me.y) < 60 and wrote('turns round and comes after the player'), kind .. ': no place in the chase: he turns round and comes after the player')
  stay(t, robbery.RULES[kind].load) go(me.x + 300, me.y, 25) stand(4)
  check(g and T.all[g.key] and (g.goal and far(g.goal.x, g.goal.y, me.x, me.y) < 60 or far(g.x, g.y, me.x, me.y) < 90), kind .. ': also when the player leaves with the money')
  W.chase.on = false stand(3) clean(kind .. ', guards follow')
end
do -- the biggest one
  local t = meet('reserve') local a, b = find(9003), find(9004) check(a and b and a.look.beacon and far(a.x, a.y, b.x, b.y) < 80, 'reserve: an armoured car in front and one behind')
  check(E.uses('armor') and E.uses('armor2') and E.uses('bank'), 'reserve: the stock knows that they are out') clean('reserve, seen')
  t = broken('reserve') a, b = find(9003), find(9004) check(a and b and a.goal and b.goal and #joined == 0, 'reserve: both armoured cars come after the player')
  if a then a.damage = 0 go(a, nil, 40, 5) for _ = 1, 40 do hit(a) if wrote('a guard is out') then break end end check(wrote('a guard is out') and running('reserve'), 'reserve: they can be wrecked') end E.onBusted() clean('reserve, guards')
  t = meet('reserve', {armor2 = false}) check(find(9003) and find('patrol'), 'reserve: memory for one armoured car only: a patrol car in front') clean('reserve, one armoured car')
end
build({armor = false}) tick(0.1) tick(0.1) check(E.force('reserve') == false and E.force('heavy') ~= false, 'no memory for the armoured cars: no such convoy, the others stay') E.stop()
build() tick(0.1) tick(0.1) E.force('cash') for _ = 1, 40 do tick(0.1) end if running('cash') then check(E.force('convoy') == false, 'one transport at a time') end E.stop()
do -- the circle
  local t = broken('convoy') local got = VIEW.bags
  for _ = 1, 60 do me.x, me.y, me.speed = t.x + t.dx * 9, t.y + t.dy * 9, 0 tick() end
  check(VIEW.bags == got and VIEW.at and not VIEW.at.inside and hud.event.text:find('circle behind the truck'), 'circle: in front of the truck there is nothing to get')
  check(far(hud.event.x, hud.event.y, VIEW.at.x, VIEW.at.y) < 0.1, 'circle: the mark is where it lies')
  VIEW.place = function() return t.x + 8, t.y + 8, 0, 5, t.x, t.y, 1, 'right' end t.x = t.x + 1 for _ = 1, 40 do me.x, me.y, me.speed = t.x + 8, t.y + 8, 0 tick() end
  check(VIEW.bags > got and VIEW.at.inside and VIEW.from.x == t.x, 'circle: a wall behind it: beside the truck it works as well, when it was pushed there too')
  VIEW.place = function() return end E.onBusted() check(not VIEW.at, 'circle: gone with the event') clean('circle')
end
do -- an escort is hit, not the truck
  meet('convoy') local escort = find('patrol')
  if escort then go(escort, nil, 50, 5) hit(escort) check(running('convoy').phase == 'flee', 'convoy: hitting an escort is enough') end clean('convoy, escort')
end
build({bank = false}) tick(0.1) tick(0.1) check(E.force('convoy') == false and E.force('cash') ~= false, 'no memory for the truck: only the cash van') E.stop()
build({noPark = true}) for _ = 1, 3000 do tick(0.1) end check(#E.info().events == 0 and #logs == 0, 'a traffic that can not place anybody') E.stop()
build() T.park = function() error('broken') end for _ = 1, 3000 do tick(0.1) end check(#logs == 1, 'a fault in the traffic: one line in the log, not one per frame') E.stop() logs = {}

---------------------------------------------------------------------------------------------------
-- An hour on the road
---------------------------------------------------------------------------------------------------

local function hour(density, curious, seconds, first)
  seed = first or 7
  build({drivers = 700})
  E.setDensity(density)
  local starts, last, twice, most, closest, chase, met, gaps, lastMet = {}, nil, 0, 0, 1e9, 0, {}, {}, 0
  local during, seen, before = 0, {}, {}
  local tx, ty = 500, 0
  local dt = 0.1
  for i = 1, seconds / dt do
    -- the player drives from crossing to crossing, at 15 to 40 m/s
    if far(me.x, me.y, tx, ty) < 5 then
      local turn = random()
      local dx, dy = me.dx, me.dy
      if turn < 0.25 then dx, dy = dy, -dx elseif turn < 0.5 then dx, dy = -dy, dx end
      tx, ty = math.floor(me.x / 500 + 0.5) * 500 + math.floor(dx + 0.5) * 500, math.floor(me.y / 500 + 0.5) * 500 + math.floor(dy + 0.5) * 500
      if math.abs(tx) > 2500 or math.abs(ty) > 2500 then tx, ty = math.floor(me.x / 500 + 0.5) * 500 - math.floor(dx + 0.5) * 500, math.floor(me.y / 500 + 0.5) * 500 - math.floor(dy + 0.5) * 500 end
    end
    local d = far(me.x, me.y, tx, ty)
    local want = 27 + 12 * math.sin(i * dt / 40)
    -- the curious one stops where he can help
    local inf = E.info()
    local stop
    if curious then for _, e in ipairs(inf.events) do if (e.kind == 'shoulder' or e.kind == 'taxi') and e.dist < 60 and not before[e] and (e.phase ~= 'drive') then
      local n = nil for _, a in pairs(T.all) do if a.actor and far(a.x, a.y, e.x, e.y) < 1 then n = a end end
      if n and random() < 1 and (e.phase == 'wait' or e.phase == 'help' or e.phase == 'board') then stop = n end end end end
    if stop then
      local r = far(me.x, me.y, stop.x, stop.y)
      if r > 5 then me.speed = math.min(15, r) me.x, me.y = me.x + (stop.x - me.x) / r * me.speed * dt, me.y + (stop.y - me.y) / r * me.speed * dt else me.speed = 0 end
    else
      me.dx, me.dy, me.speed = (tx - me.x) / d, (ty - me.y) / d, want
      me.x, me.y = me.x + me.dx * math.min(d, want * dt), me.y + me.dy * math.min(d, want * dt)
    end
    if chase > 0 then chase = chase - dt if chase <= 0 then W.chase.on = false end elseif W.chase.on then chase = 90 end
    if random() < dt / 900 and not W.chase.on then W.chase.on = true end -- now and then the police come for something else
    tick(dt)
    inf = E.info()
    most = math.max(most, #inf.events)
    for _, k in ipairs(E.kinds()) do
      local n = inf.count[k.id]
      local s = seen[k.id] or {started = 0, met = 0}
      seen[k.id] = s
      if n.started > s.started then
        s.started = n.started
        if last == k.id then twice = twice + 1 end
        last = k.id
        starts[#starts + 1] = k.id
        if busy then during = during + 1 end
      end
      if n.met > s.met then s.met = n.met met[#met + 1] = k.id gaps[#gaps + 1] = i * dt - lastMet lastMet = i * dt end
    end
  end
  local c = E.info().count
  local text = {}
  for _, k in ipairs(E.kinds()) do text[#text + 1] = string.format('%s %d/%d', k.id, c[k.id].met, c[k.id].started) end
  table.sort(gaps)
  local out = {starts = #starts, met = #met, twice = twice, most = most, during = during, text = table.concat(text, ', '), middle = gaps[math.floor(#gaps / 2) + 1] or 0, longest = gaps[#gaps] or 0,
    money = money, near = notes.near, gone = notes.seenGone, natives = notes.natives or 0, actors = actorsLeft()}
  local kinds = 0
  for _, k in ipairs(E.kinds()) do if c[k.id].met > 0 then kinds = kinds + 1 end end
  out.kinds = kinds
  E.setDensity(0)
  busy = nil
  W.chase.on = false
  go(me.x > 0 and me.x - 3500 or me.x + 3500, me.y, 60) stand(3)
  out.left = actorsLeft()
  if out.left > 0 then for _, d in pairs(T.all) do if d.actor then print('   left: ' .. tostring(d.model or d.own), d.kind, math.floor(far(d.x, d.y, me.x, me.y)), d.v0, 'known: ' .. E.info().left, #E.info().events) end end end
  E.stop()
  return out
end
for _, run in ipairs({{1, false, 3600, 7}, {1, true, 3600, 11}, {1, false, 3600, 23}, {2, false, 1800, 5}, {0.5, false, 1800, 5}}) do
  local r = hour(run[1], run[2], run[3], run[4])
  print(string.format('%d min, density %.1f%s: met %d of %d started, %d kinds, usual gap %d s, longest %d s, most at once %d, $%d', run[3] / 60, run[1], run[2] and ', stops to help' or '', r.met, r.starts, r.kinds, r.middle, r.longest, r.most, r.money))
  print('  met/started: ' .. r.text)
  check(r.twice == 0, 'never the same twice in a row')
  check(r.most <= 3, 'three at most: ' .. r.most)
  check(r.during == 0, 'nothing starts while the player is busy')
  check(r.near == 0 and r.gone == 0, 'nothing comes or goes near the player: ' .. r.near .. ' ' .. r.gone)
  check(r.natives == 0, 'nobody who lives there is taken away')
  check(r.actors <= 12, 'few cars out at the end: ' .. r.actors)
  check(r.left == 0, 'nothing left behind: ' .. r.left)
end
build() W.chase.on = true for _ = 1, 3000 do tick(0.1) end
for _, k in ipairs(E.kinds()) do if k.id ~= 'lane' then check(count(k.id).started == 0, k.id .. ' does not start in a chase') end end
check(count('lane').started > 0, 'a breakdown may stand in the way during a chase') E.stop()
build({density = 0}) for _ = 1, 6000 do tick(0.1) end check(#E.info().events == 0, 'density 0: none') E.stop()

local looks = require('/lua/ge/extensions/beamforspeed/lib/eventlooks')
for name, text in pairs({hazards = looks.hazards(false), beacon = looks.beacon(2), hood = looks.hood(), flat = looks.flat('RL'), stand = looks.stand(), halt = looks.halt(), wake = looks.wake(), loose = looks.loose(),
  doors = looks.bankDoors(), all = looks.all({hazards = true, hood = true, flat = 'FR', beacon = true})}) do check(loadstring(text) ~= nil, 'the command for ' .. name .. ' is Lua') end
check(looks.hazards(false):find('false') and #E.needs() == 4, 'hazards off is false, not 0. Four full vehicles at most')

for _, l in ipairs(logs) do print('LOG ' .. l) end
check(#logs == 0, 'no faults in the log')
print(string.format('%d checks, %s', good + bad, bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' WRONG'))
