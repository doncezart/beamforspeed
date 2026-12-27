-- The living city of Beam for Speed. This file starts, feeds and connects everything that lives in it: the traffic with its patrol cars and
-- racers (traffic.lua), the law and the fines (lib/law.lua), the small rewards (lib/rewards.lua), the statistics of a chase
-- (lib/chasestats.lua), street races (races.lua), events (events.lua), and what happens to the police cars after a chase (lib/aftermath.lua).
-- Each of them only knows W, the world as it is right now, and the services in `service`. extras.lua calls this file.

local M = {}
local logTag = 'beamforspeed_life'

local FOLDER = '/lua/ge/extensions/beamforspeed/'
local pace = require(FOLDER .. 'lib/pace')
local meter = require('/lua/ge/extensions/beamforspeed/lib/meter')
local PATROLS = 3            -- ordinary patrol cars in the traffic. The memory of a fourth one is better spent on a car that can keep up
local NEAR_PATROL = 700      -- m: a patrol car this near comes when there is something
local SPARE_GB = 2.2         -- memory that has to be left before a tow truck or a bank truck is made
local LONGEST = 290          -- s of loading, then it goes on with what there is
local CALM = 45              -- s after a stop or a chase in which small things are let go
local BASIC = 14             -- real cars for everybody. How many copies: traffic.lua knows best

local lib = {}               -- the parts, by name; a missing or broken one is false and the rest works without it
local faults = {}
local o                      -- the services of main.lua
local on, phase, clock = false, nil, 0
local W = {time = 0, me = {}, cars = {}, cops = {}, chase = {on = false, heat = 0, unseen = 0, caught = false}, touching = {}, loose = {}}
local L                      -- what is only valid while it runs
local shown = {rewards = {n = 0, list = {}}, law = {n = 0}, stop = {}, crash = {}}
local marks = {}
local EMPTY = {}

local function safely(what, fn, ...)
  if not fn then return end
  local ok, a, b, c, d, e, f, g = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g end
  if not faults[what] then
    faults[what] = true
    log('W', logTag, what .. ' failed: ' .. tostring(a))
  end
end

local function part(name, file)
  if lib[name] == nil then
    local ok, m = pcall(require, FOLDER .. file)
    lib[name] = ok and type(m) == 'table' and m or false
    if not ok then log('W', logTag, 'without ' .. name .. ': ' .. tostring(m)) end
  end
  return lib[name] or nil
end

local function police() return policecommand_boxTest end
local function command(id, text) local veh = id and getObjectByID(id) if veh then veh:queueLuaCommand(text) end end

local function memory()
  local ok, mem = pcall(function() return Engine.Platform.getMemoryInfo() end)
  local free = ok and mem and tonumber(mem.availableBytes)
  return free and free > 0 and free / 1024 ^ 3 or nil
end

---------------------------------------------------------------------------------------------------
-- The police and the city
---------------------------------------------------------------------------------------------------

local function flat(id) -- x, y, z, dx, dy, speed of a real car
  local obj = map.objects[id]
  if obj and obj.dirVec and obj.vel then
    local d = math.sqrt(obj.dirVec.x ^ 2 + obj.dirVec.y ^ 2)
    if d < 0.01 then d = 1 end
    return obj.pos.x, obj.pos.y, obj.pos.z, obj.dirVec.x / d, obj.dirVec.y / d, math.sqrt(obj.vel.x ^ 2 + obj.vel.y ^ 2)
  end
  local veh = getObjectByID(id)
  if not veh then return end
  local p, d = veh:getPosition(), veh:getDirectionVector()
  return p.x, p.y, p.z, d.x, d.y, 0
end

-- the nearest patrol car leaves the traffic and is a car of the chase from now on. An entry for policecommand_boxTest, or nil
local function takePatrol(x, y, reach, first)
  local t = lib.traffic
  if not t or not t.nearest or not t.take then return end
  local c = first or safely('Looking for a patrol car', t.nearest, 'patrol', x, y, reach)
  if not c or not c.key then return end
  local id, px, py, pz, dx, dy, speed = safely('Taking a patrol car', t.take, c.key)
  if not id then return end
  local out = police().isOut and police().isOut(id)
  if not out then -- not one of the police garage: it goes on in the traffic
    safely('Giving a patrol car back', t.giveBack, id, 'patrol')
    return
  end
  if L.after then lib.aftermath.drop(L.after, id) end
  if not px then px, py, pz, dx, dy, speed = flat(id) end
  return px and {id = id, car = out.car, length = out.length, width = out.width, x = px, y = py, z = pz, dx = dx, dy = dy, speed = speed or 0} or nil
end

-- During a chase the patrols of the traffic look out for him as well. The one that finds him goes after him
local function passers()
  local p = police()
  if not W.chase.on or not p or not p.others then return end
  local key = p.others(W.cops)
  if not key then return end
  local _, desk, team = p.getChase()
  for _, c in ipairs(W.cars) do
    if c.key == key and desk and desk.adopt and team and not team.caught then
      local entry = takePatrol(c.x, c.y, 10, c)
      local u = entry and desk:adopt(nil, entry)
      if u then
        u.joining = 0.01
        team:say(u.name .. ' is joining the chase', 'joining', u)
      elseif entry then safely('Giving a patrol car back', lib.traffic.giveBack, entry.id, 'patrol', entry) end
      log('I', logTag, string.format('A patrol that came by has found him, %.0f m away%s', math.sqrt((c.x - W.me.x) ^ 2 + (c.y - W.me.y) ^ 2), u and ', and joins the chase' or ''))
      return
    end
  end
end

local world = {
  patrol = function(x, y, reach) return on and phase == 'run' and takePatrol(x, y, reach) or nil end,
  keep = function(u, wreck) return on and phase == 'run' and L.after ~= nil and lib.aftermath.add(L.after, u.id, u.car, wreck) or false end,
}

-- "white sports coupe": what the police call the car he drives
local function carName()
  local id = W.me.id
  local w = part('carwords', 'lib/carwords')
  if not id or not w then return end
  local okay, d = pcall(function() return core_vehicles.getVehicleDetails(id) end)
  okay = okay and type(d) == 'table'
  local c, m = okay and type(d.configs) == 'table' and d.configs or EMPTY, okay and type(d.model) == 'table' and d.model or EMPTY
  local paint = okay and type(d.current) == 'table' and d.current.color or nil
  local ok, colour = pcall(function() return paint and w.colour(paint.x, paint.y, paint.z) end)
  local power, weight = tonumber(c.Power), tonumber(c.Weight)
  local ratio = W.me.ratio or power and weight and weight > 0 and power / weight * 1000 or nil
  return w.describe(ok and colour or nil, w.body(c['Body Style'] or m['Body Style'], m.Type, ratio))
end
local function firstLine(why) return lib.carwords ~= false and part('carwords', 'lib/carwords') and lib.carwords.pursuit(safely('The name of the car', carName), why) or nil end

local function chaseOn() local p = police() return p and p.getState and p.getState() ~= 'idle' or false end

-- The police come after the player. heat: level 1 to 10. key: the patrol car that saw it
-- held: ids of patrol cars somebody has already in his hands (the guards of a bank truck): they are units from the first moment. Those the police
-- have taken are gone from the list afterwards
local function unitOf(id)
  local out = police().isOut and police().isOut(id)
  local x, y, z, dx, dy, speed = flat(id)
  if not out or not x then return end
  if L.after then lib.aftermath.drop(L.after, id) end
  return {id = id, car = out.car, length = out.length, width = out.width, x = x, y = y, z = z, dx = dx, dy = dy, speed = speed or 0}
end
local function joinIn(held) -- in the middle of a chase
  local p = police()
  if p.getState() ~= 'run' or not p.getChase then return end
  local _, desk, team = p.getChase()
  if not desk or not desk.adopt or not team or team.caught then return end
  for i = #held, 1, -1 do
    local entry = unitOf(held[i])
    local u = entry and desk:adopt(nil, entry)
    if u then
      u.joining = 0.01 -- started like the others, in the next frame
      table.remove(held, i)
      team:say(u.name .. ' is joining the chase', 'joining', u)
    end
  end
end

function M.wanted(heat, why, key, held)
  local p = police()
  if not on or not p or not p.startOnPlayer or not W.me.id then return false end
  heat = math.max(1, math.min(10, math.floor(heat or 3)))
  if not chaseOn() and lib.carbook then heat = lib.carbook.startHeat(W.known, heat) end -- a car they know starts higher
  if chaseOn() then
    if held and held[1] then safely('The guards join in', joinIn, held) end
    return p.raise and p.raise(heat, why) or false
  end
  if phase ~= 'run' then return p.startOnPlayer({heat = heat, why = why, line = firstLine(why)}) or false end
  local units, me, first = {}, W.me, nil
  if key then for _, c in ipairs(W.cars) do if c.key == key or c.id == key then first = c end end end
  for i = 1, held and #held or 0 do units[#units + 1] = unitOf(held[i]) end
  local own = #units
  for i = own + 1, heat >= 2 and math.min(heat, 5) or 1 do -- from the third on only those right here: after a chase its cars are still around
    local entry = takePatrol(me.x, me.y, i == 1 and NEAR_PATROL or i == 2 and 350 or 160, i == 1 and first or nil)
    if not entry then break end
    units[#units + 1] = entry
  end
  log('I', logTag, string.format('The police come: heat %d, %s, %d patrol cars from the traffic%s', heat, tostring(why), #units - own, own > 0 and ', ' .. own .. ' that were with the truck' or ''))
  if p.startOnPlayer({heat = heat, why = why, units = units, line = firstLine(why)}) then
    for i = held and #held or 0, 1, -1 do for k = 1, own do if units[k].id == held[i] then table.remove(held, i) break end end end
    return true
  end
  for _ = 1, own do table.remove(units, 1) end -- those go on as before
  for _, u in ipairs(units) do safely('Giving a patrol car back', lib.traffic.giveBack, u.id, 'patrol', u) end
  return false
end

local function station() -- where police cars go to
  local level = getCurrentLevelIdentifier()
  if L.station == nil then
    local nodes = {}
    if not lib.aftermath.STATIONS[level] then
      local g = map.getGraphpath()
      for name, links in pairs(g and g.graph or EMPTY) do
        local n, p = 0, g.positions[name]
        for _ in pairs(links) do n = n + 1 end
        if p and n >= 3 then nodes[#nodes + 1] = {p.x, p.y, p.z, links = n} end
      end
      table.sort(nodes, function(a, b) return a[1] < b[1] or a[1] == b[1] and a[2] < b[2] end) -- the same place every time
    end
    L.station = nodes
  end
  return lib.aftermath.station(level, W.me.x or 0, W.me.y or 0, L.station)
end

-- Police cars that stand at the station: scenery, on the parking spaces of the map that are real ones, and never where the player starts
local KINDS = {'cruiser', 'saloon', 'cruiser', 'sedan'} -- ordinary patrol cars, see fleet.PATROL: only those have a shape in the traffic
local function parkAtStation()
  local t = lib.traffic
  L.parked = {}
  if not t or not t.prop or not lib.aftermath then return end
  local spots, made = lib.aftermath.PARKING[getCurrentLevelIdentifier()] or EMPTY, {}
  local keep = {} -- where the player is, and where he drives in and out
  local car = W.me.id and getObjectByID(W.me.id)
  if car then keep[1] = car:getPosition() end
  for _, p in ipairs(o.places and o.places() or EMPTY) do keep[#keep + 1] = p end
  local function put(x, y, z, dx, dy)
    for _, p in ipairs(keep) do if (p.x - x) ^ 2 + (p.y - y) ^ 2 < 14 ^ 2 then return end end
    for _, m in ipairs(made) do if (m[1] - x) ^ 2 + (m[2] - y) ^ 2 < 2.7 ^ 2 then return end end
    local h = safely('A car at the police station', t.prop, {car = KINDS[#made % #KINDS + 1], x = x, y = y, z = z, dx = dx, dy = dy})
    if h then made[#made + 1], L.parked[#L.parked + 1] = {x, y}, h end
  end
  for _, s in ipairs(spots) do put(s[1], s[2], s[3], s[4], s[5]) end
  if spots[1] then log('I', logTag, string.format('%d police cars parked at the station', #made)) end
end

-- A car of the traffic the player has driven and left: it stays where it is while somebody could see it, then it is gone
local function leftCars(dt)
  L.leftIn = (L.leftIn or 0) - dt
  if L.leftIn > 0 then return end
  L.leftIn = 0.5
  local p = police()
  for id, since in pairs(L.left) do
    local x, y, z = flat(id)
    if not x or id == W.me.id then L.left[id] = nil
    elseif not chaseOn() then
      local d = math.sqrt((x - W.me.x) ^ 2 + (y - W.me.y) ^ 2)
      if d > 380 or d > 130 and not (p.seen and p.seen(x, y, z)) then
        L.left[id], L.borrowed[id] = nil, nil
        if p.isOut and p.isOut(id) then p.takeBack(id) else
          local veh = getObjectByID(id)
          if veh then veh:delete() end
        end
        log('I', logTag, string.format('The car the player left is cleared away: %.0f m from him, after %.0f s', d, W.time - since))
      end
    end
  end
end

local function newAftermath()
  local t, p = lib.traffic, police()
  local G = {
    me = function() return W.me.x, W.me.y end,
    pos = flat,
    seen = function(x, y, z) return p.seen and p.seen(x, y, z) end,
    drive = function(id, car, home)
      local entry = p.isOut(id)
      if entry and p.release then p.release(id) end -- pedals, brakes, gearbox and engine as they were before the chase, or it just stands there
      local key = entry and safely('A police car goes on', t.giveBack, id, 'patrol', entry)
      if not key then return end
      command(id, 'electrics.set_lightbar_signal(0)')
      if not home then return key end -- it drives about like every patrol, and is cleared away once the player is out of range
      local x, y, z = station()
      if x then safely('The way home', t.goTo, key, x, y, z, {done = function() L.home[id] = true safely('At the station', t.vanish, key) end}) end
      return key
    end,
    back = function(id) return safely('Is the police car free', t.reclaim, id) or false end,
    stock = function(id) L.home[id] = nil p.takeBack(id) end,
    hazards = function(id, yes) command(id, 'electrics.set_lightbar_signal(0) electrics.set_warn_signal(' .. (yes and 'true' or 'false') .. ')') end,
  }
  local id = L.trucks.tow
  if id then -- the tow truck: hidden until somebody needs it
    local T = {}
    local ev = lib.events or EMPTY -- they use the same truck now and then
    local function park() T.key, T.there = nil, nil safely('The tow truck goes', p.setActiveCar, id, false) safely('The events', ev.stock, 'tow', id) end
    G.truck = {
      free = function() return not T.key and not T.leaving and not L.away.tow and not safely('The events', ev.uses, 'tow') end,
      send = function(x, y, z)
        local sx, sy, sz, dx, dy = safely('A place for the tow truck', t.spot, {near = {x = x, y = y}, min = 220, max = 650, where = 'lane', out = true})
        if not sx then return false end
        local veh = getObjectByID(id)
        if not veh then return false end
        safely('The events', ev.stock, 'tow', nil)
        p.setActiveCar(id, true)
        p.place(id, sx, sy, sz, dx, dy)
        T.key = safely('The tow truck', t.giveBack, id, 'actor', {car = 'tow'})
        if not T.key then park() return false end
        command(id, 'electrics.set_lightbar_signal(1)')
        safely('The way of the tow truck', t.goTo, T.key, x, y, z, {done = function() T.there = true end})
        return true
      end,
      near = function(x, y)
        local tx, ty, _, _, _, speed = flat(id)
        return tx and (tx - x) ^ 2 + (ty - y) ^ 2 < 18 * 18 and speed < 1.5 or T.there or false
      end,
      away = function() T.leaving, T.there = T.key ~= nil, nil if T.key then safely('The tow truck leaves', t.free, T.key) end end,
    }
    L.truckBack = function() -- it drives about like everybody until nobody is near, then it is hidden again
      if T.leaving and safely('Is the tow truck free', t.reclaim, id) then T.leaving = nil park() end
    end
  end
  return lib.aftermath.new(G)
end

---------------------------------------------------------------------------------------------------
-- Services for races, events and the law
---------------------------------------------------------------------------------------------------

local QUIET = 0.5 -- of the usual traffic during a race: with all of it the rival stands in it too often, see dev_tests/race_drive_test.lua
local pageUntil, pageClock = 0, 0 -- the result page is up until then, in real seconds
local pageNext, pageAt = nil, 0   -- the page that comes after the big final screen of the display, and when
local BIG = {busted = 5.6, escaped = 3.8} -- s that the big screen has for itself: the arrest is told 1.5 s before it stands there
local function page(data)
  if not data then return end
  pageNext = nil
  data.on, data.key = true, o and o.key and o.key() or nil
  pageUntil = pageClock + 14
  guihooks.trigger('BeamForSpeedResult', data)
end
function M.raceKey() -- the action key: true when it asked a racer for a race
  if not lib.races or not lib.races.action then return false end
  return safely('Asking for a race', lib.races.action) == true
end

function M.raceHold(down) return lib.races and lib.races.hold and safely('Holding the key', lib.races.hold, down) == true end -- the action key in a race: held, it ends it
function M.raceKind() return lib.races and lib.races.nextKind and safely('Another kind of race', lib.races.nextKind) == true end -- the other key near a racer
function M.cards(dt) if on and lib.races and lib.races.draw then safely('The cards above the cars', lib.races.draw, dt) end end

function M.challenge(c) -- one of the ten rivals, see rivalwork.lua
  if not L or not lib.races or not lib.races.challenge then return false, 'Nobody can race here' end
  local ok, why = safely('The challenge', lib.races.challenge, c)
  return ok == true, why
end
function M.raceRoad() if L and lib.races and lib.races.road then return lib.races.road() end end
function M.outcome() return L and lib.races and lib.races.outcome and safely('How the race ended', lib.races.outcome) or nil end

function M.closePage() -- the action key: true when there was a page to close
  if pageNext then page(pageNext) return true end -- he has seen the big screen: the numbers now
  if pageClock >= pageUntil then return false end
  pageUntil = 0
  guihooks.trigger('BeamForSpeedResult', {on = false})
  local p = police()
  if W.chase.caught and p and p.freed then p.freed() end -- he has read it and wants to go on: nobody stands around him until the arrest is over by itself
  return true
end

local service = {
  say = function(...) return o and o.say and o.say(...) end,
  earn = function(amount, why) if o and amount and amount > 0 then o.earn(amount, why) if L and L.stats and why ~= 'trick' then L.extra = (L.extra or 0) + amount end end end,
  pay = function(amount, why) return o ~= nil and o.pay(amount, why) or false end,
  money = function() return o and o.money() or 0 end,
  guide = function(x, y, z, name, via) if o and o.guide then o.guide(x, y, z, name, via) end end,
  crime = function(kind, x, y, z, witnesses, level) if L and L.law then lib.law.crime(L.law, kind, x, y, z, witnesses, level) end end,
  wanted = function(heat, why, held) return M.wanted(heat, why, nil, held) end,
  busy = function(name, by)
    if not L then return false end
    if name == nil then if not by or L.busy == by then L.busy = nil end return true end
    if L.busy and L.busy ~= name or L.outside then return false end
    L.busy = name
    return true
  end,
  ear = function(name) if o and o.ear then o.ear(name) end end, -- one of our own sounds
  random = math.random,
  result = page,
  police = police,
}

---------------------------------------------------------------------------------------------------
-- The loading screen: everything is made before the player drives
---------------------------------------------------------------------------------------------------

local STEPS = {'Reading the roads', 'Police cars', 'Trucks', 'Traffic'}
local ORDER = {roads = 1, police = 2, trucks = 3, traffic = 4}
local SHARE = {{0, 0.05}, {0.05, 0.4}, {0.45, 0.05}, {0.5, 0.5}}
local steps = {}
local function progress(part_, text)
  local now = ORDER[phase] or 1
  for i, name in ipairs(STEPS) do
    steps[i] = steps[i] or {}
    steps[i].text, steps[i].state = name, i < now and 'done' or i == now and 'now' or 'next'
  end
  if lib.loading then safely('The loading screen', lib.loading.set, SHARE[now][1] + SHARE[now][2] * math.max(0, math.min(1, part_ or 0)), text or STEPS[now], steps) end
end

local function roadsKnown()
  local g = map.getGraphpath()
  return g and g.graph and next(g.graph) ~= nil or false
end

local function lendPatrols()
  local t, p = lib.traffic, police()
  if not t or not t.lend or not p.lendPatrols then return end
  local list = p.lendPatrols()
  if list[1] then safely('Patrol cars for the traffic', t.lend, list) end
  return #list
end

local function makeTrucks()
  L.trucks = {}
  local want = {}
  if lib.events and lib.events.needs then for _, n in ipairs(safely('What the events need', lib.events.needs) or EMPTY) do want[#want + 1] = n end end
  local tow
  for _, n in ipairs(want) do tow = tow or n.what == 'tow' end
  if not tow then want[#want + 1] = {model = 'md_series', config = 'md_60_towrig', what = 'tow'} end
  table.sort(want, function(a, b) return (a.what == 'tow' and -1 or a.spare or 0) < (b.what == 'tow' and -1 or b.spare or 0) end) -- the tow truck is needed most
  L.want = want
end

local function makeTruck() -- one per call; true when there are no more
  local n = table.remove(L.want, 1)
  if not n then return true end
  local free = memory()
  if free and free < SPARE_GB + 0.35 + (n.spare or 0) then
    log('I', logTag, string.format('no %s: only %.1f GB of memory free', n.what, free))
    return
  end
  local x, y, z, dx, dy = flat(W.me.id)
  if not x then return end
  local veh = core_vehicles.spawnNewVehicle(n.model, {config = n.config, pos = vec3(x - dx * 25, y - dy * 25, z + 1), rot = quatFromDir(vec3(dx, dy, 0), vec3(0, 0, 1)), autoEnterVehicle = false, additionalVehicleData = {beamforspeedNoScreen = true}})
  if not veh then return log('W', logTag, 'could not make the ' .. n.what) end
  local id = veh:getID()
  L.trucks[n.what], L.made[id] = id, true
  L.settle = {id = id, what = n.what, frames = 5} -- a few frames to come to rest, then it is hidden
end

local options = {}
local function startTraffic()
  local t = lib.traffic
  options.cars, options.copies, options.say, options.screen, options.patrols = BASIC, not M.copies and 0 or nil, service.say, true, true
  if not t or safely('The start of the traffic', t.start, options) == nil and faults['The start of the traffic'] then return false end
  L.lent = lendPatrols()
  return true
end

local function enter(name) phase, clock = name, 0 progress(0) end

local function finish(why)
  phase = 'run'
  if lib.loading then safely('The loading screen', lib.loading.hide) end
  if part('aftermath', 'lib/aftermath') and lib.traffic and lib.traffic.giveBack and police().isOut then L.after = newAftermath() end
  safely('The cars at the police station', parkAtStation)
  if lib.races then safely('The races', lib.races.start, service) end
  if lib.events then
    if lib.events.stock then for what, id in pairs(L.trucks) do safely('The events', lib.events.stock, what, id) end end
    safely('The events', lib.events.start, service)
  end
  log('I', logTag, string.format('The city is ready after %.0f s%s: %d patrol cars, trucks: %s, %.1f GB free', L.since, why and ' (' .. why .. ')' or '', L.lent or 0,
    (L.trucks.tow and 'tow ' or '') .. (next(L.trucks) and 'yes' or 'none'), memory() or -1))
end

local ASK = "local p = 0 for _, e in ipairs(powertrain.getDevicesByCategory('engine') or {}) do p = p + (e.maxPower or 0) end local ok, s = pcall(function() return obj:calcBeamStats() end) " ..
  "obj:queueGameEngineLua(string.format('if beamforspeed_main then beamforspeed_main.strength(%d,%.0f,%.0f) end', obj:getId(), p, ok and s and s.total_weight or 1600))"

-- hp per tonne of the player's car, for the choice of the police cars: what the car said itself, else its info file. nil = not known
local function playerRatio()
  if W.me.ratio then return W.me.ratio end
  local id = W.me.id
  local okay, d = pcall(function() return id and core_vehicles.getVehicleDetails(id) end)
  local c = okay and type(d) == 'table' and d.configs or EMPTY
  local power, weight = tonumber(c.Power), tonumber(c.Weight)
  return power and weight and weight > 0 and power / weight * 1000 or nil
end

local function boot(dt)
  clock, L.since = clock + dt, L.since + dt
  local p = police()
  if L.since > LONGEST then return finish('it took too long') end
  L.askWait = (L.askWait or 0) + 1 -- frames since the question. The answer comes within two or three
  if W.me.id and L.askedFor ~= W.me.id then -- readMe() only asks once the game runs, and the choice of the police cars needs it now
    L.askedFor, L.askWait, W.me.ratio = W.me.id, 0, nil
    command(W.me.id, ASK)
  end
  if phase == 'cover' then
    if not lib.loading or not lib.loading.isUp() or lib.loading.covered() or clock > 6 then enter('roads') end
  elseif phase == 'roads' then
    progress(clock / 20)
    if clock > 60 or roadsKnown() and (W.me.ratio or L.askWait > 10) then
      local ratio = playerRatio()
      enter('police')
      if p and p.city then
        p.city(world, PATROLS, 1.8, ratio)
        if not p.prepare() then log('W', logTag, 'the police cars could not be made: ' .. tostring(select(2, p.getState()))) L.noPolice = true end
      end
    end
  elseif phase == 'police' then
    local share, all = 1, 0
    if p and p.progress then share, all = p.progress() end
    progress(share, all > 0 and string.format('Police cars: %d of %d', math.min(all, math.floor(share * all) + 1), all) or nil)
    if not p or not p.getState or p.getState() == 'idle' then enter('trucks') makeTrucks() end
  elseif phase == 'trucks' then
    if L.settle then
      L.settle.frames = L.settle.frames - 1
      if L.settle.frames <= 0 then safely('Hiding a truck', police().setActiveCar, L.settle.id, false) L.settle = nil end
    elseif makeTruck() then
      enter('traffic')
      if not startTraffic() then finish('no traffic') end
    end
  elseif phase == 'traffic' then
    local share, text = safely('The progress of the traffic', lib.traffic.progress)
    progress(share, text)
    if lib.traffic.isReady and lib.traffic.isReady() or (share or 0) >= 1 then finish() end
  end
end

---------------------------------------------------------------------------------------------------
-- On and off
---------------------------------------------------------------------------------------------------

M.copies = true

-- for the hideouts: trees above or a roof, 0..1
local function covered(x, y, z)
  local okay, air = pcall(require, '/lua/ge/extensions/policecommand/helicopter')
  local trees = okay and air.thicket and safely('Trees above a hideout', air.thicket, x, y, z) or 0
  local roof = castRayStatic(vec3(x, y, z + 1), vec3(0, 0, 1), 30) < 29 and 0.9 or 0
  return math.max(tonumber(trees) or 0, roof)
end

local function drivable(x, y, z) -- is there a road to it from where the player is?
  local from = map.findClosestRoad(vec3(W.me.x, W.me.y, W.me.z))
  local to = map.findClosestRoad(vec3(x, y, z))
  if not from or not to then return end
  local way = map.getPath(from, to)
  return from == to and 0 or way and way[2] and #way or nil
end

-- quiet places where the police give up sooner, while they search
local function hideAway(dt)
  local h, p = L.hide, police()
  if not h then return end
  if not h.ready then
    local g = map.getGraphpath()
    if g and g.graph then
      if lib.hideouts.read(h, g.graph, g.positions, g.radius, 400) then log('I', logTag, #h.places .. ' places on this map are good for hiding') end
    end
  end
  L.hideIn = (L.hideIn or 0) - dt
  if L.hideIn > 0 then return end
  L.hideIn = 0.2
  local chase = W.chase.on and not W.chase.caught and p.getChase and p.getChase() or nil
  local look = chase and chase.lookout
  if L.hideChase ~= (chase ~= nil) then L.hideChase, L.hideFactor = chase ~= nil, nil end -- the police start every chase with 1
  local had = #h.list
  local factor = lib.hideouts.update(h, W.me, chase ~= nil and (look ~= nil or (chase.unseen or 0) > 3), look, W.cops, 0.2)
  if #h.list ~= had and h.list[1] and #h.list > had then
    local new = h.list[#h.list]
    log('I', logTag, string.format('A hideout at %.0f %.0f, %.0f m away', new.x, new.y, math.sqrt((new.x - W.me.x) ^ 2 + (new.y - W.me.y) ^ 2)))
  end
  if p.hideout and factor ~= L.hideFactor then L.hideFactor = factor p.hideout(factor) end
end

function M.start(services, traffic)
  M.stop()
  faults, o, on = {}, services or {}, true
  lib.traffic = traffic or false
  if part('loading', 'loading') and core_vehicles == nil then lib.loading = false end
  part('law', 'lib/law') part('wallet', 'lib/wallet') part('rewards', 'lib/rewards') part('stats', 'lib/chasestats') part('aftermath', 'lib/aftermath') part('races', 'races') part('events', 'events') part('hideouts', 'lib/hideouts') part('carbook', 'lib/carbook') part('trap', 'lib/speedtrap') part('hiding', 'lib/hidingplace') part('lookout', 'lib/lookout') part('detector', 'lib/detector')
  local mph = settings and settings.getValue and settings.getValue('uiUnitLength') == 'imperial' or false
  L = {since = 0, trucks = {}, made = {}, home = {}, left = {}, borrowed = {}, mph = mph, dam = {}, mine = {}, hits = {}, away = {}, patrolIn = 3, claim = {}}
  L.law = lib.law and lib.law.new(math.random, {mph = mph}) or nil
  L.rewards = lib.rewards and lib.rewards.new({mph = mph, free = lib.wallet and lib.wallet.points}) or nil
  L.hide = lib.hideouts and lib.hideouts.new({random = math.random, cover = covered, way = drivable}) or nil
  L.trap = lib.trap and lib.trap.new(math.random) or nil
  L.look = lib.lookout and lib.lookout.new(math.random) or nil
  L.radar, L.radarIn = lib.detector and lib.detector.new() or nil, 0
  service.traffic = lib.traffic or nil
  for i = #shown.rewards.list, 1, -1 do shown.rewards.list[i] = nil end
  W.time, W.chase.on, W.chase.heat, W.sees = 0, false, 0, M.sees
  phase, clock = 'cover', 0
  if lib.loading then safely('The loading screen', lib.loading.show, 'Beam for Speed') end
end

function M.stop()
  if not on then return end
  on = false
  if lib.loading then safely('The loading screen', lib.loading.hide) end
  if lib.races then safely('The end of the races', lib.races.stop) end
  if lib.events then safely('The end of the events', lib.events.stop) end
  if L and L.after then safely('The police cars', lib.aftermath.clear, L.after) L.after = nil end
  if lib.traffic then safely('The end of the traffic', lib.traffic.stop) end
  local p = police()
  if p and p.city then
    if p.getState and p.getState() ~= 'idle' then safely('The police', p.stop) end
    safely('The police', p.allBack)
    p.city(nil)
  end
  for id in pairs(L and L.made or EMPTY) do local veh = getObjectByID(id) if veh then veh:delete() end end
  L, phase, o = nil, nil, nil
end

M.isRunning = function() return on and phase == 'run' end
M.isLoading = function() return on and phase ~= 'run' end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

-- can the people in this car see the player? They look ahead: behind their back they notice only who is right there
function M.sees(cop)
  local me = W.me
  if not cop.trap and not lib.law.faces(cop, me.x, me.y) then return false end
  lib.sight = lib.sight or require('/lua/ge/extensions/policecommand/lib/sight') -- not from below a bridge either
  return lib.sight.game():sees(cop.x, cop.y, cop.z, me.x, me.y, me.z)
end

function M.strength(power, weight) if weight and weight > 0 and power > 0 then W.me.ratio, W.me.weight = power / weight * 1000, weight end end

local function readMe(id, car, extra, dt)
  local me, obj = W.me, map.objects[id]
  if not obj then return end
  if car.walking then id = nil end
  if me.id ~= id then
    me.ratio = nil
    if me.id and L.rewards and lib.rewards.crash then safely('The rewards', lib.rewards.crash, L.rewards) end
    if me.id and id then M.count('swap') end
    if me.id and L.borrowed[me.id] then L.left[me.id] = W.time end
    if id then L.left[id] = nil end
  end
  if id and L.asked ~= id then -- not together with the change above: while the city is loading, the car is known already
    L.asked, me.ratio = id, nil
    command(id, ASK)
  end
  me.id, me.x, me.y, me.z, me.dx, me.dy, me.length, me.width = id, car.x, car.y, car.z, car.dx, car.dy, car.length, car.width
  me.vx, me.vy, me.vz, me.damage = obj.vel.x, obj.vel.y, obj.vel.z, obj.damage or 0
  me.speed = math.sqrt(me.vx * me.vx + me.vy * me.vy)
  me.slide = me.speed > 3 and math.acos(math.max(-1, math.min(1, (me.vx * me.dx + me.vy * me.dy) / me.speed))) or 0
  me.wheels = extra and extra.ground and math.floor(extra.ground * 4 + 0.5) or nil
  -- how long he has been revving on the spot, or nearly so. Bursts count as one as long as the breaks are short
  local r = me.revs or {level = 0, time = 0, rest = 0}
  me.revs = r
  r.level = math.max(0, math.min(1, ((extra and extra.revs or 0) - 0.3) / 0.6))
  if me.speed > 15 / 3.6 or not id then r.time, r.rest = 0, 0
  elseif r.level >= 0.35 then r.time, r.rest = r.time + (dt or 0), 0
  elseif r.time > 0 then
    r.rest = r.rest + (dt or 0)
    if r.rest > 0.9 then r.time, r.rest = 0, 0 end
  end
  me.air, me.nitro = extra and extra.ground ~= nil and extra.ground < 0.05 or false, extra and extra.nitro or false
  local n = 0
  for other, yes in pairs(obj.objectCollisions or EMPTY) do if yes == 1 then n = n + 1 W.touching[n] = other end end
  for i = #W.touching, n + 1, -1 do W.touching[i] = nil end
  -- walls, signs and lamp posts: damage without touching a car, and not from a landing
  if n > 0 or me.air then L.touched = W.time end
  local jump = me.damage - (L.damage or me.damage)
  L.damage = me.damage
  if jump > 1500 and L.stats and W.time - (L.touched or -9) > 1 then safely('The statistics', lib.stats.hit, L.stats, {kind = 'thing', damage = jump}) end
  return obj
end

local function readOthers(cops, cars)
  W.cars = cars or EMPTY
  local n, chase = 0, W.chase.on
  for _, c in ipairs(cops) do
    n = n + 1
    local e = W.loose[n] or {}
    W.loose[n], W.cops[n] = e, e
    e.trap, e.secret = false, false
    local obj = map.objects[c.id]
    e.id, e.key, e.x, e.y, e.z, e.dx, e.dy, e.speed, e.siren, e.patrol, e.out, e.damage = c.id, nil, c.x, c.y, c.z, c.dx, c.dy, c.speed, c.siren, false, c.out, obj and obj.damage or nil
  end
  for _, c in ipairs(W.cars) do
    if c.kind == 'patrol' and (c.x - W.me.x) ^ 2 + (c.y - W.me.y) ^ 2 < 500 * 500 then
      n = n + 1
      local e = W.loose[n] or {}
      W.loose[n], W.cops[n] = e, e
      e.trap = L.trap ~= nil and lib.trap.decides(L.trap, c.key)
      e.secret = e.trap and lib.trap.secret(L.trap, c.key)
      e.id, e.key, e.x, e.y, e.z, e.dx, e.dy, e.speed, e.siren, e.patrol, e.out, e.damage = c.id or c.key, c.key, c.x, c.y, c.z, c.dx, c.dy, c.speed, false, true, false, nil
    end
  end
  for i = #W.cops, n + 1, -1 do W.cops[i] = nil end
  if chase and L.stats then -- damage to other drivers counts from the moment the player touches them
    for _, id in ipairs(W.touching) do if not L.mine[id] then L.mine[id] = true end end
    for _, c in ipairs(W.cars) do
      local obj = c.id and c.kind ~= 'patrol' and map.objects[c.id]
      if obj then
        local d = obj.damage or 0
        if L.mine[c.id] == true then
          L.mine[c.id] = 'counted'
          local kind = c.kind == 'racer' and 'racer' or 'civil'
          lib.stats.see(L.stats, kind, c.id, L.dam[c.id] or d)
          lib.stats.hit(L.stats, {kind = kind, id = c.id, damage = 0}) -- one more driver, the dollars come from what is seen
        end
        if L.mine[c.id] then lib.stats.see(L.stats, c.kind == 'racer' and 'racer' or 'civil', c.id, d) else L.dam[c.id] = d end
      end
    end
  end
end

local LOGGED = {roadblock = true, spikes = true}
local function readChase()
  local p, c = police(), W.chase
  local state = p and p.getState and p.getState() or 'idle'
  local chase, _, team
  if state == 'run' then chase, _, team = p.getChase() end
  c.on = state == 'run'
  c.coming = state ~= 'idle' and state ~= 'run'
  c.heat = chase and chase.heat and chase.heat.level or 0
  c.unseen, c.caught = chase and chase.unseen or 0, team and team.caught or false
  if chase then chase.dropAt = L.law and lib.law.dropsAfter and lib.law.dropsAfter(L.law, c.heat, c.unseen) or nil end -- for the escape bar
  if c.on and not L.stats and not L.closed and lib.stats then
    L.stats, L.extra = lib.stats.new({mph = L.mph}), 0
    L.read = 0
    for id in pairs(L.mine) do L.mine[id] = nil end
    pageUntil, pageNext = 0, nil
    guihooks.trigger('BeamForSpeedResult', {on = false})
  end
  if not c.on then L.closed = nil end
  if L.stats and chase and chase.log then
    for i = L.read + 1, #chase.log do
      local e = chase.log[i]
      if LOGGED[e.what] then safely('The statistics', lib.stats.event, L.stats, e.what)
      elseif (e.what == 'ignored' or e.what == 'left') and L.law then safely('The law', lib.law.crime, L.law, 'evading', W.me.x, W.me.y, W.me.z) end
      L.read = i
    end
  end
end

-- Somebody has told the police, but none of them has seen him: they look for the car around the place of the crime, see lib/lookout.lua
local G -- what the lookout can do with the patrol cars of the traffic
G = {
  where = function(key) return lib.traffic.where and lib.traffic.where(key) end,
  free = function(key) return safely('A patrol drives on', lib.traffic.free, key) end,
  goTo = function(key, x, y, z, urgent, done)
    return safely('Sending a patrol', lib.traffic.goTo, key, x, y, z, urgent and {speed = 1.25, urgent = true, siren = true, done = done} or {speed = 0.9, done = done})
  end,
  patrol = function(x, y, reach, busy)
    local best, bestD = nil, reach * reach
    for _, c in ipairs(W.cars) do
      if c.kind == 'patrol' and not (L.trap and L.trap.phase ~= 'none' and L.trap.key == c.key) then
        local d, used = (c.x - x) ^ 2 + (c.y - y) ^ 2, false
        for i = 1, #busy do used = used or busy[i].key == c.key end
        if d < bestD and not used then best, bestD = c.key, d end
      end
    end
    if best then return best end
    local t = lib.traffic -- none on the road: one that was round the corner
    if not t.spot or not t.park then return end
    local px, py, pz, dx, dy = safely('A place for a patrol', t.spot, {near = {x = x, y = y}, min = 250, max = 700, where = 'lane', out = true})
    return px and safely('Another patrol', t.park, {model = 'patrol', kind = 'patrol', x = px, y = py, z = pz, dx = dx, dy = dy}) or nil
  end,
}

local function lookFor(c) -- {x, y, z, heat, why, car}
  local t = lib.traffic
  if not L.look or not t or not t.goTo or not t.where then return M.wanted(c.heat, c.why) end
  if W.chase.on or W.chase.coming then return false end
  local id = c.car or W.me.id
  if not lib.lookout.start(L.look, {x = c.x, y = c.y, z = c.z, heat = c.heat, why = c.why, id = id}) then return false end
  local name = id == W.me.id and part('carwords', 'lib/carwords') and safely('The name of the car', carName) or 'car'
  log('I', logTag, string.format('The police look for a %s: %s, heat %d, at %.0f %.0f. He is %.0f m away from there, and they do not know that', name, tostring(c.why), c.heat, c.x, c.y,
    math.sqrt((c.x - W.me.x) ^ 2 + (c.y - W.me.y) ^ 2)))
  service.say(string.format('Somebody called the police. They look for a %s where it happened', name), 'danger')
  return true
end

local function lookout(dt) -- five times a second is enough
  local a = L.look
  if not a then return end
  L.law.sought = a.on and W.me.id == a.id or nil
  if not a.on then return end
  if W.chase.on or W.chase.coming then return lib.lookout.stop(a, G) end
  L.lookIn = (L.lookIn or 0) + dt
  if L.lookIn < 0.2 then return end
  local news, key = lib.lookout.update(a, L.lookIn, W, G)
  L.lookIn = 0
  if news == 'seen' then
    log('I', logTag, 'A patrol has seen the car they look for')
    lib.law.found(L.law)
    M.wanted(a.heat, a.why, key)
  elseif news == 'over' then
    log('I', logTag, 'They do not look for him any more')
    service.say('The police have stopped looking for you', 'good')
  end
end

-- his car has another colour now. true: they were looking for it, and nobody finds it like this
function M.newLook()
  if not on or phase ~= 'run' or not L.look or not L.look.on then return false end
  lib.lookout.stop(L.look, G)
  return true
end

-- Revving beside a patrol car: first they look, then one has enough. W.me.revs comes from readMe()
local ANGRY = {near = 25, look = 1.8, comes = 5} -- m, s, s
local function provoke(dt)
  local r, a, me = W.me.revs, L.angry or {t = 0}, W.me
  L.angry = a
  local best, bestD
  if r and r.time > 0 and not W.chase.on and not W.chase.coming and W.busy ~= 'shop' then
    bestD = ANGRY.near
    for i = 1, #W.cops do
      local c = W.cops[i]
      if c.patrol and not c.out and (c.speed or 0) < 6 and math.abs(c.z - me.z) < 4 then
        local d = math.sqrt((c.x - me.x) ^ 2 + (c.y - me.y) ^ 2)
        if d < bestD and (c.trap or lib.law.range(L.law, c) > 0) and M.sees(c) then best, bestD = c, d end
      end
    end
  end
  if not best then
    a.t = math.max(0, a.t - dt)
    if a.t == 0 then a.told = nil end
    return
  end
  if r.rest == 0 then a.t = a.t + dt * (0.6 + 0.8 * r.level) end
  if a.t >= ANGRY.look and not a.told then
    a.told = true
    service.say('The officer looks at you. Rev on and he comes after you', 'info')
  elseif a.t >= ANGRY.comes then
    a.t, a.told = 0, nil
    log('I', logTag, string.format('Revving beside a patrol, %.0f m away: it has enough', bestD))
    lib.law.provoked(L.law, best.id)
  end
end

local function justSaw(id) -- the patrol that decides is near enough to have him in view, or had a moment ago
  for i = 1, #W.cops do
    local c = W.cops[i]
    if c.id == id or c.key == id then return (c.x - W.me.x) ^ 2 + (c.y - W.me.y) ^ 2 < 320 ^ 2 end
  end
  return false
end

-- Is the car the player has hit still there? Reset or moved by the game it has no driver who waits, and the clock ran on for nobody
local GONE = 120 -- m from where it happened: it did not drive there
-- Where he is, or nil: then he is gone. Always the driver, never the car he sat in: the game gives that to somebody else, and the driver goes on somewhere
-- else in a new one. The mark went with both of them, to a car in front of the player that he had never touched
local function otherAt(h)
  local x, y
  for _, c in ipairs(W.cars) do if (c.key or c.id) == h.car then x, y = c.x, c.y break end end
  if not x and lib.traffic and lib.traffic.where then x, y = lib.traffic.where(h.car) end
  if not x and h.car == h.id then -- not one of the traffic
    local obj = getObjectByID(h.id) and map.objects[h.id]
    if obj and obj.pos then x, y = obj.pos.x, obj.pos.y end
  end
  if x and (x - h.x) ^ 2 + (y - h.y) ^ 2 <= GONE * GONE then return x, y end
end

local function lawAndOrder(dt)
  if not L.law then return end
  local law, l = lib.law, L.law
  local h = not W.chase.on and law.claim and law.claim(l)
  if h and h.time > 0.5 and (h.reset or (W.me.x - h.x) ^ 2 + (W.me.y - h.y) ^ 2 < 100 * 100) then -- who drives away has run away, whatever becomes of the other one
    h.gone = not otherAt(h) and (h.gone or 0) + dt or 0
    if h.gone > 0.7 and law.vanished(l) then
      L.claim.at, h.reset = nil, nil
      log('I', logTag, 'The other driver of the crash is not there any more: nobody calls')
    end
  end
  local all, mayHit = W.touching, lib.events and lib.events.mayHit
  if mayHit and all[1] then -- a car the player was asked to stop is no offence
    for i = #L.hits, 1, -1 do L.hits[i] = nil end
    for _, id in ipairs(all) do if not mayHit(id) then L.hits[#L.hits + 1] = id end end
    W.touching = L.hits
  end
  local list = safely('The law', law.update, l, W, dt) or EMPTY
  W.touching = all
  for _, offence in ipairs(list) do
    if L.stats then safely('The statistics', lib.stats.offence, L.stats, offence) end
    if offence.seenBy and o.offence then o.offence((offence.weight or 1) * (offence.same and 0.5 or 1)) end -- the car gets known for it
    if not offence.same then
      shown.law.n, shown.law.text, shown.law.seen = shown.law.n + 1, offence.text, offence.seenBy == 'patrol'
      shown.law.by = offence.seenBy == 'patrol' and 'police' or offence.seenBy and 'witness' or nil
      if offence.seenBy then
        local c = offence.cop
        log('I', logTag, string.format('The law: %s, seen by %s %s', tostring(offence.text), offence.seenBy, tostring(c or '')))
      end
      shown.law.at = W.time
    end
  end
  local order = law.order(l)
  if order then
    log('I', logTag, string.format('The police decide: %s, heat %s, %s', order.act, tostring(order.heat), tostring(order.why)))
    if order.act == 'warn' then
      service.say('Slow down. The police are watching', 'info')
      command(type(order.cop) == 'number' and order.cop or nil, 'electrics.set_lightbar_signal(1)')
      L.lights, L.lightsOff = order.cop, W.time + 4
    elseif order.act == 'stop' then
      if order.known then service.say('They recognised your car', 'danger') end
      if justSaw(order.cop) then M.wanted(order.heat, order.why, order.cop) else lookFor(order) end
    elseif order.act == 'raise' and police().raise then police().raise(order.heat, order.why)
    elseif order.act == 'drop' and police().standDown then police().standDown() end
  end
  if L.lights and W.time > L.lightsOff then
    if not chaseOn() then command(type(L.lights) == 'number' and L.lights or nil, 'electrics.set_lightbar_signal(0)') end
    L.lights = nil
  end
  local told = law.report(l) -- somebody has given him away while they were looking for him
  if told and W.chase.on and police().report then
    told.line = part('carwords', 'lib/carwords') and lib.carwords.report(safely('The name of the car', carName), told.text, told.by) or nil
    if safely('A report', police().report, told) then
      log('I', logTag, string.format('Reported by a %s: %s, %.0f %% bad', told.by, tostring(told.text), told.hard * 100))
      service.say(told.by == 'patrol' and 'A patrol saw you' or told.by == 'driver' and 'A driver reported you' or 'A witness reported you', 'danger')
    end
  end
  local verdict = law.verdict(l)
  if verdict then
    log('I', logTag, 'The driver who was hit ' .. verdict)
    service.say(verdict == 'calls' and 'They are calling the police' or 'They let it go', verdict == 'calls' and 'danger' or 'good')
  end
  local call = law.call(l)
  if call then
    lookFor(call)
  end
  safely('Looking for the car', lookout, dt)
  safely('Revving at the police', provoke, dt)
end

-- The policeman with the speed gun, see lib/speedtrap.lua. This part looks for the place: before W.road is read, traffic.road() has only one table
local function findTrap(dt)
  local t, tr, me = L.trap, lib.traffic, W.me
  if not t or not tr or not tr.spot or not tr.park or not tr.road then return end
  if not lib.trap.wants(t, dt, me.id and me.speed > 8 and not W.chase.on and not W.chase.coming and not W.busy) then return end
  if t.hide and (L.hid or not lib.hiding or not police().lendUnmarked) then t.hide = false end
  local x, y, z, dx, dy
  for _ = 1, 6 do -- several places at a time: with one there was none at all in 13 minutes on a map with few straight roads
    x, y, z, dx, dy = tr.spot({min = lib.trap.MIN, max = lib.trap.MAX, where = 'shoulder', out = true})
    if x and (x - me.x) * me.dx + (y - me.y) * me.dy < 0.2 * lib.trap.MIN then x = nil end -- somewhere ahead of him
    for i = 0, x and 2 or -1 do -- the road before it is fast and straight as well
      local back = i * lib.trap.CLEAR / 2
      local r = tr.road(x - dx * back, y - dy * back, z, dx, dy)
      if not r or not r.on or (r.limit or 0) < lib.trap.FAST then x = nil break end
    end
    if x then break end
  end
  if not x then return end
  local side = tr.road(x + dy * 3, y - dx * 3, z, dx, dy) -- which side of the road is this? The nose points to the road
  local s = side and side.on and side.dist and side.dist <= 0 and 1 or -1
  if t.hide then -- an unmarked one, where nobody looks
    local way = dx * me.dx + dy * me.dy < 0 and -1 or 1 -- the way he comes along here
    local spot = {x = x, y = y, z = z, dx = dx * way, dy = dy * way, right = -s * way}
    local p = lib.hiding.find({road = tr.road, ground = function(a, b, c) return be:getSurfaceHeightBelow(vec3(a, b, c + 2.5)) end,
      clear = function(ax, ay, az, bx, by, bz)
        local from, to = vec3(ax, ay, az), vec3(bx - ax, by - ay, bz - az)
        local len = to:length()
        return len < 0.5 or castRayStatic(from, to / len, len) >= len - 0.3
      end,
      trees = function(a, b, c)
        local okay, air = pcall(require, '/lua/ge/extensions/policecommand/helicopter')
        return okay and air.thicket and tonumber(safely('Trees above a hiding place', air.thicket, a, b, c)) or 0
      end}, spot, math.random, t.tries >= 6)
    if not p then return end
    local c = police().lendUnmarked()
    if not c then t.hide = false return end -- none of them in the garage
    local key = tr.park({id = c.id, kind = 'patrol', x = p.x, y = p.y, z = p.z, dx = p.dx, dy = p.dy})
    if not key then police().takeBack(c.id) t.wait = 20 return end
    L.hid = c.id
    command(c.id, 'electrics.set_lightbar_signal(0) electrics.setLightsState(0)')
    lib.trap.stand(t, key, p.x, p.y, p.z, true)
    log('I', logTag, string.format('An unmarked car hides at %.0f %.0f (%s), %.0f m away', p.x, p.y, p.kind, math.sqrt((p.x - me.x) ^ 2 + (p.y - me.y) ^ 2)))
    return
  end
  local key = tr.park({model = 'patrol', kind = 'patrol', x = x - dy * s * 0.8, y = y + dx * s * 0.8, z = z, dx = dx * 0.94 + dy * s * 0.34, dy = dy * 0.94 - dx * s * 0.34})
  if not key then t.wait = 20 return end -- no car free
  lib.trap.stand(t, key, x, y, z)
  log('I', logTag, string.format('A speed gun stands at %.0f %.0f, %.0f m away', x, y, math.sqrt((x - me.x) ^ 2 + (y - me.y) ^ 2)))
end

-- the unmarked car goes back into the garage once its work is done and nobody is near
local function hiddenHome(dt)
  local id, t = L.hid, L.trap
  if not id or t.phase ~= 'none' then return end
  L.hidIn = (L.hidIn or 0) - dt
  if L.hidIn > 0 then return end
  L.hidIn = 1
  local p = police()
  if not (p.isOut and p.isOut(id)) then L.hid = nil return end -- it is part of a chase, or has been fetched
  if lib.traffic.reclaim(id) then L.hid = nil p.takeBack(id) end
end

local function speedGun(dt)
  local t, tr, me = L.trap, lib.traffic, W.me
  if not t or t.phase == 'none' or not L.law then return end
  if W.chase.on or W.chase.coming or not tr.where or not tr.where(t.key) then -- he is an ordinary patrol from now on, or one of those who come
    if tr.where and tr.where(t.key) then if t.hidden then tr.vanish(t.key) else tr.free(t.key) end end
    return lib.trap.away(t)
  end
  if t.hidden and t.phase == 'waiting' then -- it stands in the dark, also when the traffic switches the lights on
    t.darkIn = (t.darkIn or 0) - dt
    if t.darkIn <= 0 then t.darkIn = 3 command(L.hid, 'electrics.setLightsState(0) electrics.set_lightbar_signal(0)') end
  end
  local limit = W.road and W.road.on and W.road.limit or nil
  local fast = lib.law.tooFast(me.speed, limit) > 0
  local near = t.phase ~= 'done' and (me.x - t.x) ^ 2 + (me.y - t.y) ^ 2 < lib.trap.LOSE ^ 2 and math.abs(me.z - t.z) < lib.trap.LEVEL
  local news = lib.trap.update(t, dt, me, fast, near and (fast or t.phase == 'laser') and M.sees(t))
  if not news then return end
  log('I', logTag, string.format('The speed gun: %s, %.0f km/h, %.0f m', news, me.speed * 3.6, t.dist))
  if L.radar and (news == 'clear' or news == 'lost') then lib.detector.clear(L.radar, news == 'clear' and 'Slow enough. You can go' or 'Out of its sight') end
  if news == 'clear' then -- it stands in the panel
  elseif news == 'caught' then lib.law.lasered(L.law, t.key, me.speed, limit)
  elseif news == 'gone' then
    tr.vanish(t.key)
    lib.trap.away(t)
  end
end

-- What the radar detector hears, five times a second, and its beeps
local function radar(dt)
  local d = L.radar
  if not d or not L.law then return end
  if (W.chase.on or W.chase.coming) and L.trap and L.trap.phase ~= 'none' then speedGun(0) end
  if W.chase.on or W.chase.coming or W.busy == 'shop' then if d.on or d.found then lib.detector.off(d) end return end
  L.radarIn = L.radarIn - dt
  if L.radarIn <= 0 then
    L.radarIn = L.radarIn + 0.2
    if L.radarIn < 0 then L.radarIn = 0.2 end
    speedGun(0.2)
    local t = L.trap
    if t and t.phase == 'laser' then lib.detector.see(d, 'laser', t.dist, lib.trap.LOSE, t.left, t.hidden and 'Unmarked car. Slow down' or 'Speed gun. Slow down')
    elseif t and lib.trap.known(t) and M.sees(t) then
      local fast = t.phase == 'waiting' and lib.law.tooFast(W.me.speed, W.road and W.road.on and W.road.limit or nil) > 0
      lib.detector.see(d, 'gun', t.dist, lib.trap.LOSE, nil, fast and 'Speed gun ahead. Slow down' or 'Speed gun', not fast)
    else
      local cop, dist, what = lib.law.hunter(L.law, W, lib.detector.REACH)
      if cop and M.sees(cop) then lib.detector.see(d, 'patrol', dist, nil, nil, what) else lib.detector.see(d) end
    end
  end
  local sound = lib.detector.update(d, dt)
  if sound and o.ear then o.ear(sound) end
end

local function tricks(dt)
  if not L.rewards or W.chase.caught then return end
  local list = shown.rewards.list
  for _, e in ipairs(safely('The rewards', lib.rewards.update, L.rewards, W, dt) or EMPTY) do
    if e.money > 0 then
      o.earn(e.money, 'trick')
      if o.trick then o.trick(e.money) end
    end
    if L.stats then safely('The statistics', lib.stats.reward, L.stats, e) end
    shown.rewards.n = shown.rewards.n + 1
    table.insert(list, 1, e)
    list[4] = nil
    shown.rewards.at = W.time
  end
  if shown.rewards.at and W.time - shown.rewards.at > 6 then for i = #list, 1, -1 do list[i] = nil end end
end

local function engine(what) return getConsoleNumber and tonumber(getConsoleNumber(what)) or -1 end -- what the game measures itself

local function watchPace(dtReal, dtSim)
  local p = L.pace
  if not p then
    p = pace.new()
    L.pace = p
    if police() and police().fewer then police().fewer(0) end
  end
  p.meter = p.meter or meter.new()
  meter.look(p.meter, dtReal)
  p.askIn = (p.askIn or 0) - dtReal
  if p.askIn <= 0 then -- is he in another window, or has he set a limit himself?
    p.askIn = 0.5
    local ok, why = pcall(function() return Engine.getCurrentFpsLimitReason() end)
    local away, cap = pace.held(ok and why)
    if away then p.awayFor = 1.5 end
    p.cap = cap
  end
  p.awayFor = math.max(0, (p.awayFor or 0) - dtReal)
  local step = pace.update(p, dtReal, dtSim <= 0 or p.awayFor > 0, p.cap)
  if step then
    if police() and police().fewer then police().fewer(pace.POLICE[step]) end
    log('I', logTag, string.format('Frame rate: %.0f per second. Cars thinned out: step %d of %d', p.fps, step, pace.MOST))
  end
  local average, worst, most = pace.report(p)
  if average then
    local t = lib.traffic and lib.traffic.info and lib.traffic.info() or EMPTY
    local awake = 0
    for id in pairs(map and map.objects or EMPTY) do
      local veh = getObjectByID(id)
      if veh and veh.getActive and veh:getActive() then awake = awake + 1 end
    end
    log('I', logTag, string.format('Frame rate, last minute: %.0f on average, %.0f in the worst two seconds, thinned out to step %d. Heat %s, %d real cars awake, %.1f ms for the police, %.1f ms for the traffic, %.1f GB free. The game: %.1f ms processor, %.1f ms graphics card',
      average, worst, most, tostring(W.chase and W.chase.on and W.chase.heat or 'none'), awake, police() and police().ms or 0, t.ms or 0, memory() or -1, engine('fps::cpuTime'), engine('fps::gpuTime')))
    local parts = meter.report(p.meter)
    if parts then log('I', logTag, 'Time of a frame in ms: ' .. parts) end
  end
end

-- S: what extras.lua knows (chase, cops ...). car: the player's car. extra: {ground, nitro, busy}
function M.update(dtReal, dtSim, S, car, extra)
  if not on then return end
  if phase == 'run' then watchPace(dtReal, dtSim) end
  S.share = nil
  if L.pace then S.ease, S.share = L.pace.ease, pace.TRAFFIC[L.pace.ease] end
  local racing = lib.races and lib.races.isRunning and lib.races.isRunning()
  S.racer = racing and lib.races.rival() or nil
  if police() and police().racing then police().racing(racing) end
  if racing then S.share = (S.share or 1) * QUIET end -- fewer cars on the streets while two of them race
  pageClock = pageClock + dtReal
  if pageNext and pageClock >= pageAt then page(pageNext) end
  if phase ~= 'run' then
    W.me.id = car.id
    boot(dtReal)
    if lib.traffic and phase == 'traffic' then safely('The traffic', lib.traffic.update, dtReal, dtSim, S) end
    return
  end
  local t = lib.traffic
  if t and car.id ~= L.sat then -- before the traffic forgets that it was one of its cars
    L.sat = car.id
    if car.id and t.isOurs and t.isOurs(car.id) then L.borrowed[car.id] = true end
  end
  if t then safely('The traffic', t.update, dtReal, dtSim, S) end
  if dtSim <= 0 or not readMe(car.id, car, extra, dtSim) then return end
  W.time = W.time + dtSim
  readChase()
  readOthers(S.cops or EMPTY, t and t.cars and safely('The list of cars', t.cars))
  safely('Patrols that pass by', passers)
  safely('A place for a speed gun', findTrap, dtSim)
  safely('The hidden car', hiddenHome, dtSim)
  W.road = t and t.road and safely('The road', t.road, W.me.x, W.me.y, W.me.z, W.me.dx, W.me.dy) or nil
  L.outside = extra and extra.busy or nil
  W.busy = L.outside or L.busy
  lawAndOrder(dtSim)
  safely('The radar detector', radar, dtSim)
  safely('The hideouts', hideAway, dtSim)
  tricks(dtSim)
  if L.stats then safely('The statistics', lib.stats.update, L.stats, W, dtSim) end
  if lib.races then
    safely('The races', lib.races.update, W, dtSim)
    local data = lib.races.result and safely('The result of the race', lib.races.result)
    if data and not W.chase.on then service.result(data) end
  end
  if lib.events then safely('The events', lib.events.update, W, dtSim) end
  if L.after then
    safely('After the chase', lib.aftermath.update, L.after, dtSim)
    if L.truckBack then safely('The tow truck', L.truckBack) end
  end
  -- a truck an event has used: hidden again once the traffic is done with it
  if lib.events and lib.events.uses and t then for what, id in pairs(L.trucks) do
    if safely('Who has the truck', lib.events.uses, what) then L.away[what] = 'used'
    elseif L.away[what] then
      if L.away[what] == 'used' then L.away[what] = 'back' safely('The events', lib.events.stock, what, nil) end
      if safely('Is the truck free', t.reclaim, id) then
        L.away[what] = nil
        safely('Hiding a truck', police().setActiveCar, id, false)
        safely('The events', lib.events.stock, what, id)
      end
    end
  end end
  leftCars(dtSim)
  L.patrolIn = L.patrolIn - dtSim
  if L.patrolIn <= 0 then L.patrolIn = 5 if not chaseOn() then lendPatrols() end end -- patrol cars that came home go out again
end

-- The driver he has just hit, while the two of them can still settle it: price, how far away. nil: nobody
function M.claim()
  if not on or phase ~= 'run' or not L.law or not lib.law.claim or W.chase.on then return end
  local h = lib.law.claim(L.law)
  if not h then return end
  local x, y = otherAt(h)
  if not x then x, y = h.x, h.y end -- the place of the crash: it does not move
  if lib.traffic.wait then lib.traffic.wait(h.car, 6) end -- so long as it is open the other one does not drive on
  local d = math.sqrt(math.min((x - W.me.x) ^ 2 + (y - W.me.y) ^ 2, (h.x - W.me.x) ^ 2 + (h.y - W.me.y) ^ 2))
  L.claim.at, L.claim.x, L.claim.y, L.claim.dist = W.time, x, y, d
  return h.price, d
end
function M.settle()
  if not L or not L.law then return false end
  local h = lib.law.claim(L.law)
  if not h then return false end
  if lib.traffic.wait then lib.traffic.wait(h.car, 3) end
  log('I', logTag, 'Settled with the other driver: ' .. (lib.wallet and lib.wallet.text(h.price) or tostring(h.price)))
  return lib.law.settle(L.law)
end

function M.known(level) if W then W.known = level end end
function M.newCar() -- the car he sits in was changed for another one, but the game gave it the same number
  if L and W.me.id then L.borrowed[W.me.id], L.left[W.me.id] = nil, nil end
  if L and L.look and L.look.on then lib.lookout.stop(L.look, G) end
  if W then W.me.id = nil end
end

-- the player set his car back (R)
function M.reset(id)
  local h = on and L and L.law and lib.law and lib.law.claim and lib.law.claim(L.law)
  if h then h.reset = true end
  if on and lib.races and lib.races.onVehicleResetted then safely('The races', lib.races.onVehicleResetted, id) end
end

-- something for the statistics of the chase: 'power', 'spiked', 'swap' ...
function M.count(what) if L and L.stats then safely('The statistics', lib.stats.event, L.stats, what) end end

-- the smoke screen and the jammer of the player, see powers.lua
function M.jammer(yes) if L and L.law then lib.law.jammer(L.law, yes) end end

---------------------------------------------------------------------------------------------------
-- The end of a chase
---------------------------------------------------------------------------------------------------

function M.ticket(money) -- the fine, the reasons
  if not L or not L.law then return 0, EMPTY end
  local fine, laws = lib.law.ticket(L.law, money)
  return fine, laws
end

-- how: 'escaped', 'busted', 'fined' or 'over'. money: what the player got or lost by it
function M.over(how, money)
  if not L then return end
  if L.law and how ~= 'over' then
    if how == 'fined' then safely('The law', lib.law.paid, L.law) else safely('The law', lib.law.reset, L.law) end
    if lib.law.rest then lib.law.rest(L.law, CALM) end
    if how == 'busted' then
      lib.law.letGo(L.law)
      if L.look and L.look.on then lib.lookout.stop(L.look, G) end
    end
  end
  if how == 'busted' and lib.races and lib.races.onBusted then safely('The races', lib.races.onBusted) end
  if (how == 'busted' or how == 'fined') and lib.events and lib.events.onBusted then safely('The events', lib.events.onBusted) end
  local s, record = L.stats, o.record and o.record()
  L.stats, L.closed = nil, true
  if not s or how == 'over' then return end
  local data = safely('The result', lib.stats.result, s, how, {save = record, money = money})
  if record then safely('The records', lib.stats.total, record, s, how) end
  if data and BIG[how] then pageNext, pageAt = data, pageClock + BIG[how] else page(data) end
end

---------------------------------------------------------------------------------------------------
-- For the display
---------------------------------------------------------------------------------------------------

function M.fields(hud)
  hud.rewards, hud.race, hud.event, hud.stop, hud.law, hud.risk, hud.detector, hud.beeps = nil, nil, nil, nil, nil, nil, nil, nil
  if not on or phase ~= 'run' then return end
  local r = shown.rewards
  if L.rewards then
    r.live = safely('The rewards', lib.rewards.live, L.rewards)
    r.combo, r.chain, r.mult = lib.rewards.combo(L.rewards) -- the multiplier, and how long it still holds (1..0)
    r.items = safely('The rewards', lib.rewards.show, L.rewards)
    if r.live or r.list[1] or (r.chain or 0) > 0 then hud.rewards = r end
  end
  if shown.law.at and W.time - shown.law.at < 5 then hud.law = shown.law end
  hud.risk = L.law and safely('The warning on the map', lib.law.risk, L.law, W) or nil
  if L.radar then
    hud.beeps = lib.detector.beeps(L.radar)
    if hud.beeps and not hud.risk then hud.risk = {text = L.radar.text or '', near = 0.02} end -- what beeps has its sign on the circle
    hud.detector = lib.detector.show(L.radar, W.me.speed, W.road and W.road.on and W.road.limit)
  end
  local p = police()
  local stop = p and p.getStop and p.getStop()
  if stop and L.law then
    local s = shown.stop
    s.text = stop.phase == 'stopped' and 'WAIT FOR THE OFFICER' or 'PULL OVER'
    s.fine, s.laws = lib.law.ticket(L.law, service.money())
    s.part = stop.part
    -- big in the middle at first; who drives on has it small at the edge, brighter again when he slows down for them
    s.phase = stop.phase ~= 'stopped' and ((stop.ignored or 0) > 2.5 or stop.again and W.me.speed > 9 or (stop.time or 0) > 5 and W.me.speed > 9) and 'aside' or 'ask'
    hud.stop = s
  end
  local words = hud.prompt -- what the action key does here is more important than a chance on the road
  if lib.races then safely('The race on the display', lib.races.fields, hud) end
  if lib.events then safely('The event on the display', lib.events.fields, hud) end
  if words then hud.prompt = words end
  -- the clock of somebody he has hit
  local h = L.law and not W.chase.on and lib.law.claim(L.law)
  if h and not hud.event then
    local e = shown.crash
    e.title, e.left, e.part, e.tone = 'CRASH', math.ceil(h.left), math.max(0, h.left / h.whole), h.chance > 0.6 and 'bad' or nil
    e.text = (h.chance > 0.85 and 'They will call the police. ' or h.chance > 0.4 and 'They will probably call the police. ' or 'They might call the police. ') .. 'Go back and exchange insurance'
    e.x, e.y = L.claim.x or h.x, L.claim.y or h.y
    hud.event = e
  end
end

local pool = {}
function M.places(far) -- races, events and patrol cars for the circle. far: m a lookout sees them, or nil
  for i = #marks, 1, -1 do marks[i] = nil end
  if not on or phase ~= 'run' then return marks end
  for _, c in ipairs(W.cops) do
    if c.patrol and not c.secret then
      local n = #marks + 1
      local m = pool[n] or {kind = 'patrol'}
      pool[n], marks[n] = m, m
      m.x, m.y, m.z, m.id, m.vx, m.vy = c.x, c.y, c.z, c.key, (c.dx or 0) * (c.speed or 0), (c.dy or 0) * (c.speed or 0)
      m.range = L.law and not W.chase.on and lib.law.range(L.law, c) or 0 -- 0: at the moment it does not care
      m.h, m.fan, m.near = math.atan2(c.dx or 0, c.dy or 1), c.trap and math.pi or lib.law.fan(c), lib.law.NEAR
      m.sees = m.range > 0 and (c.x - W.me.x) ^ 2 + (c.y - W.me.y) ^ 2 < 200 * 200 and M.sees(c) or false
      m.always = nil
    end
  end
  for _, c in ipairs(far and W.cars or EMPTY) do -- those further away, which nobody else can see
    local d = c.kind == 'patrol' and (c.x - W.me.x) ^ 2 + (c.y - W.me.y) ^ 2 or 0
    if d >= 500 * 500 and d < far * far and not (L.trap and lib.trap.secret(L.trap, c.key)) then
      local n = #marks + 1
      local m = pool[n] or {kind = 'patrol'}
      pool[n], marks[n] = m, m
      m.x, m.y, m.z, m.id, m.vx, m.vy = c.x, c.y, c.z, c.key, (c.dx or 0) * (c.speed or 0), (c.dy or 0) * (c.speed or 0)
      m.range, m.sees, m.always = 0, false, true
    end
  end
  for _, m in ipairs(L.hide and L.hide.list or EMPTY) do marks[#marks + 1] = m end
  if L.claim.at and W.time - L.claim.at < 0.5 and L.claim.dist > 12 then
    local c = L.claim
    c.kind, c.z, c.name = 'event', W.me.z, 'Insurance'
    marks[#marks + 1] = c
  end
  if lib.races and lib.races.marks then safely('The marks of the race', lib.races.marks, marks) end -- writes into the list
  for _, m in ipairs(lib.events and lib.events.marks and safely('The marks of the events', lib.events.marks) or EMPTY) do marks[#marks + 1] = m end
  return marks
end

-- where a moving mark is at this moment: id = the key of a driver, or of a car. Returns x, y, vx, vy
function M.track(id)
  if not on or phase ~= 'run' then return end
  for _, c in ipairs(W.cars) do
    if c.key == id or c.id == id then return c.x, c.y, (c.dx or 0) * (c.speed or 0), (c.dy or 0) * (c.speed or 0) end
  end
  local obj = map.objects[id]
  if obj and obj.vel then return obj.pos.x, obj.pos.y, obj.vel.x, obj.vel.y end
end

function M.info()
  local home, wrecks = 0, 0
  if L and L.after then home, wrecks = lib.aftermath.counts(L.after) end
  return {phase = phase, home = home, wrecks = wrecks, busy = L and L.busy}
end
M.world = function() return W end

return M
