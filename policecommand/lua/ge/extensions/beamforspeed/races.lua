-- Street races against the racers in the traffic. Near one: the action key, the horn or the headlights ask him. Nothing else does: the player may just want to drive
-- behind him. Which race it shall be is picked on the card above his car (carcard.lua), and holding the action key ends one.
-- Then a rolling start, no menu, no stopping. Once he is in, only leaving him far behind, stopping or being caught ends it before the start.
-- Nothing ends without a line in the log that says why: look for "Race:" in beamng.log.
-- Who wins and what it pays is in lib/raceRules.lua, the road in lib/raceRoute.lua, the rival's head in lib/racePilot.lua, and his car is
-- driven by V/policecommand/driver.lua. This file connects them with the game. life.lua calls start, update, fields and stop.

local M = {}

local logTag = 'beamforspeed_races'
local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')
local rules = require('/lua/ge/extensions/beamforspeed/lib/raceRules')
local routes = require('/lua/ge/extensions/beamforspeed/lib/raceRoute')
local pilots = require('/lua/ge/extensions/beamforspeed/lib/racePilot')
local gate = require('/lua/ge/extensions/beamforspeed/finishline')
local wayline = require('/lua/ge/extensions/beamforspeed/wayline')
local cards = require('/lua/ge/extensions/beamforspeed/carcard')
local drives = require('/lua/ge/extensions/beamforspeed/telemetry')

local floor, ceil, max, min, abs, sqrt, huge = math.floor, math.ceil, math.max, math.min, math.abs, math.sqrt, math.huge
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local TICK = 0.05           -- s between two orders for the rival
local FAR = 8500            -- m of road he looks over for a race
local POPS = 250            -- places on the map per frame while he does: no hitch
local REST = 1              -- s until the next race can start: anybody can be asked again at once, also the one who has just lost
local QUIT = 0.9            -- s the action key is held to end a race
local DROPPED, DROPPED_FOR = 300, 3 -- m and s: whoever is this far away for so long before the start does not want to
local STANDS, STANDS_FOR = 2, 6     -- m/s and s: the same for somebody who stands
local ROOM = 320            -- m of straight that are left behind the line of a top speed race
local TOGETHER, HOLD = 70, 8 -- m between the two at the start, and s the start waits for that
local NO_CAR = 3 -- s until he says no when his car cannot be had: 'He's in' for ever is worse than a no
local ROADS, TAKES = 8, 16   -- s he goes on looking for a good road, and for his car to be ready, before he says no: his own car may still be on its way
local COOL = 5              -- s the rival drives on after the race before he goes back into the traffic
local CRIME = 15            -- s between two reports of the race to LAW
local MOST = 2.8            -- the engine of a rival's car is never multiplied with more than this, as for the police
local EVEN = {calm = 0.95, wild = 1.05, more = 0.1} -- part of the player's hp per tonne an ordinary racer has, and what chance adds. A named one: by his skill
local USUAL = 190           -- hp per tonne of a racer nobody knows more about
local DARE = 10             -- s a wild one stays behind the player and waits for an answer
local DARES = 0.5           -- how often a wild one who comes across the player does that
local SCARED = {heat = 4, time = 8} -- a calm one gives up when the police are after the player like this for so long

local o                     -- the services of life.lua, nil = off
local net, closest
local random = math.random
local asked = nil           -- how the player asked: 'key', 'horn', 'lights'. For the next look at who is near
local askedFor = 0          -- s that still counts: the one just raced needs a moment to be back in the traffic
local want                  -- the kind of race the player picked, nil = any
local holds                 -- s the action key is held down in a race, nil = it is not
local kept                  -- the driver the traffic keeps free of other ideas for us
local lights, probeIn, horn, keyName, kindKey, keyIn = nil, 0, false, 'T', 'U', 0
local follow = {}           -- {key, near, force}: the racer the player is near, and how strong each of them will be
local race                  -- all about the one that is going on, or nil: see begin()
local last                  -- the kind of the last race
local nextAt, time = 0, 0
local outcome               -- how the last race ended, until main fetches it: {id, how}
local leaving = {}          -- cars we made for a named rival: they go as soon as nobody sees them
local result                -- for the result page, until somebody fetches it
local eye, ray_, down = vec3(), vec3(), vec3(0, 0, -1) -- for looks at the map
local before = {}           -- the player's car a moment ago
local others, copsList = {}, {}
local faults = {}
local prompt = {}
local field, leave = {}, {} -- leave: how far the player has come with calling it off

local function trouble(what, err)
  if faults[what] then return end
  faults[what] = true
  log('E', logTag, what .. ' failed: ' .. tostring(err))
end
local function safely(what, fn, ...)
  local ok, a, b, c, d, e, f, g = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g end
  trouble(what, a)
end

local function note(...) -- the log of the game: the next drive has to tell what went wrong
  log('I', 'beamforspeed', 'Race: ' .. string.format(...))
end

local function say(text, tone) if o and o.say then safely('say', o.say, text, tone) end end
local function guide(x, y, z, name, via, on)
  if not x then safely('the arrows on the road', wayline.hide) end
  if o and o.guide then safely('guide', o.guide, x, y, z, name, via, on) end
end
local function busy(name) if o and o.busy then return safely('busy', o.busy, name) end return true end

-- the traffic leaves this driver alone: he does not pull over, his car stays real. nil: nobody any more
local function keep(key)
  if kept == key then return end
  local t = o and o.traffic
  if kept and t and t.keepFor then safely('letting him go', t.keepFor, kept, false) end
  kept = key
  if key and t and t.keepFor then safely('keeping him', t.keepFor, key, true) end
end

-- a named rival is called by name: 'He was first' -> 'Mara Quill was first'
local function named(text)
  local c = race and race.challenge
  if not c or type(text) ~= 'string' then return text end
  local name = race.name:gsub('%%', '%%%%')
  return (text:gsub('^He ', name .. ' '):gsub('^His ', name .. "'s "):gsub('%f[%a]him%f[%A]', name):gsub('%f[%a]he%f[%A]', name))
end

local function command(id, text)
  local veh = id and getObjectByID(id)
  if veh then veh:queueLuaCommand(text) end
end

local NAMES = {bx = '200BX', ardente = 'Ardente', bastion = 'Bastion', legran = 'LeGran', midsize = 'Pessima', pessima = 'Pessima', sunburst2 = 'Sunburst', vivace = 'Vivace', covet = 'Covet', etkc = 'K-Series', sbr = 'SBR4', moonhawk = 'Moonhawk', barstow = 'Barstow'}
-- the name of the configuration when the traffic knows it (racer() -> title, or car.title), else made out of the model
local function carName(info, car)
  local title = info and info.title or car.title
  if type(title) == 'string' and title ~= '' then return title end
  local first = tostring(info and info.model or car.model or ''):match('^%w+') or ''
  return NAMES[first] or first ~= '' and first:sub(1, 1):upper() .. first:sub(2) or 'Racer'
end

---------------------------------------------------------------------------------------------------
-- The rival's car
---------------------------------------------------------------------------------------------------

-- The game's place of a car is a point somewhere in it: on the pickup 1 m in front of the middle and 0.6 m left of it. Who measures gaps
-- or looks who is over the line first needs the middle
local function middle(id, x, y)
  local t = o and o.traffic
  if t and t.middle then return t.middle(id, x, y) end
  return x, y
end
local meSeen, meReal = {}, nil
setmetatable(meSeen, {__index = function(_, k) return meReal and meReal[k] end})
local function seen(me) -- the player with the middle of his car as his place
  meReal = me
  meSeen.x, meSeen.y = middle(me.id, me.x, me.y)
  return meSeen
end

-- where it is now, into race.his. false = it is gone
local argW, argDt
local function lookAtHim()
  local h, data = race.his, map.objects[race.id]
  if not data then return false end
  local d = data.dirVec
  local flat = max(0.01, sqrt(d.x * d.x + d.y * d.y))
  h.id, h.z, h.dx, h.dy = race.id, data.pos.z, d.x / flat, d.y / flat
  h.x, h.y = middle(race.id, data.pos.x, data.pos.y)
  h.speed = data.vel.x * h.dx + data.vel.y * h.dy
  h.side = data.vel.x * h.dy - data.vel.y * h.dx
  h.slide = h.speed > 4 and math.atan2(h.side, h.speed) or 0
  h.damage = data.damage or 0
  h.up = 1 -- 1: on his wheels, -1: on his roof. Only looked at when he hardly moves
  if abs(h.speed) < 5 then
    local veh = getObjectByID(race.id)
    local up = veh and veh.getDirectionVectorUp and veh:getDirectionVectorUp()
    h.up = up and up.z or 1
  end
  return true
end

local text = {}
local function list(t)
  local n = #t
  for i = 1, n do text[i] = string.format('%.2f', t[i]) end
  return table.concat(text, ',', 1, n)
end

local function order(cmd)
  command(race.id, string.format('if policecommand_driver and beamforspeed_racer then beamforspeed_racer.word(%.2f,%.2f) policecommand_driver.drive(%.3f,%.3f,%.3f,%.3f,false,{%s},{%s},{},{%s},0) end',
    cmd.slow or -1, cmd.speed, cmd.x, cmd.y, cmd.z or 0, cmd.speed, list(cmd.cars), list(cmd.path), list(cmd.road)))
end

-- everybody he has to look out for: the traffic, and the police with a bit more air
local function everybody(W)
  local n = 0
  for _, c in ipairs(W.cars or {}) do
    if c.x and not (c.id and c.id == race.id) and c.key ~= race.key then n = n + 1 others[n] = c end
  end
  for i, c in ipairs(W.cops or {}) do
    if c.x then
      local p = copsList[i] or {keep = 0.5}
      copsList[i] = p
      p.id, p.x, p.y, p.z, p.dx, p.dy, p.speed, p.length, p.width = c.id, c.x, c.y, c.z, c.dx, c.dy, c.speed or 0, c.length or 5, c.width or 2
      n = n + 1
      others[n] = p
    end
  end
  for i = #others, n + 1, -1 do others[i] = nil end
  return others
end

local function release() -- his car goes back into the traffic
  if not race or not race.id then return end
  command(race.id, 'if beamforspeed_racer then beamforspeed_racer.stop() end')
  if race.made then -- made for this race only: drives off like everybody else, and is gone when nobody looks
    if o.traffic.giveBack then safely('letting the rival drive off', o.traffic.giveBack, race.id, 'civil', {car = race.challenge.model, length = race.his.length, width = race.his.width}) end
    leaving[#leaving + 1] = race.id
  elseif getObjectByID(race.id) and o.traffic and o.traffic.giveBack then
    local key = safely('giving the car back', o.traffic.giveBack, race.id, 'racer')
    if key and follow.force then follow.force[key] = race.force end
  end
  race.id = nil
end

-- the end of everything, whatever the state. why: for the log
local function clean(rest, why)
  if not race then return end
  local st, h = race.state or {}, race.his or {}
  note('over in "%s" after %.1f s: %s (between them %.0f m, player %.0f km/h, he %.0f km/h)', race.phase, race.time, why or 'done', st.apart or -1, (race.vMe or 0) * 3.6, (h.speed or 0) * 3.6)
  release()
  if race.guided then guide(nil) end
  if race.busy then busy(nil) end
  if race.challenge and not race.told then outcome = {id = race.challenge.id, how = 'off'} end
  safely('the finish line', gate.hide)
  race, nextAt, holds = nil, time + (rest or REST), nil
  follow.key = nil
end

---------------------------------------------------------------------------------------------------
-- How it begins
---------------------------------------------------------------------------------------------------

local function styleOf(car)
  local r = o.traffic and o.traffic.racer and safely('asking for the racer', o.traffic.racer, car.key)
  return type(r) == 'table' and r or {style = 'calm', model = car.model}
end

local function searchFrom(x, y, z, dx, dy, far, speed)
  local n1, n2, dist = closest(x, y, z)
  if not n1 or not n2 or dist > 20 then return end
  return net:search(x, y, dx, dy, n1, n2, far or FAR, speed)
end

-- hp per tonne his car will have in the race: at least like the player's, as far as his engine goes, and what it really has when that is more: a car
-- of 640 hp drives like one, and the card above it says so (it was held down to the player's). force: how strong a weaker one is made
local function matched(stock, mine, force)
  stock = stock or USUAL
  if not mine then return stock end
  return max(stock, min(mine * force, stock * MOST))
end

local function force(key, style) -- how strong he is against the player: the card above his car says it, so it stays the same
  follow.force = follow.force or {}
  follow.force[key] = follow.force[key] or (EVEN[style] or EVEN.calm) + EVEN.more * random()
  return follow.force[key]
end

-- He is in. From here to the start it takes about three seconds: finding the road, choosing the race, getting his car.
-- dared: he asked the player and not the other way round. how: for the log
local function begin(W, car, info, dared, how)
  if busy('race') == false then
    note('not now, the player is busy with something else (%s)', tostring(W.busy))
    say('Finish what you are doing first', 'info')
    return false
  end
  local me = W.me
  race = {phase = 'plan', key = car.key, name = carName(info, car), style = info.style or 'calm', dared = dared, his = {}, busy = true, time = 0, vMe = me.speed,
    ratio = info.ratio, x = car.x, y = car.y, z = car.z, dx = car.dx, dy = car.dy, speed = car.speed, length = car.length, width = car.width, planFor = 0}
  race.force = force(car.key, race.style)
  race.ratio = matched(info.ratio, me.ratio, race.force)
  keep(car.key)
  note('%s by %s: %s (%s, %s hp/t against %s), %.0f m away, player %.0f km/h, he %.0f km/h', dared and 'he asks' or 'asked', how, race.name, race.style, tostring(race.ratio and floor(race.ratio)),
    tostring(me.ratio and floor(me.ratio)), sqrt((car.x - me.x) ^ 2 + (car.y - me.y) ^ 2), me.speed * 3.6, car.speed * 3.6)
  race.look = searchFrom(car.x, car.y, car.z, car.dx, car.dy, FAR, car.speed)
  return true
end

local function takeCar() -- true once his car is ours
  if race.id then return true end
  local id = safely('taking the car', o.traffic.take, race.key)
  if not id then return false end
  race.id = id
  local veh = getObjectByID(id)
  if veh then
    race.his.length = safely('measuring him', function() return veh:getInitialLength() end) or race.length
    race.his.width = safely('measuring him', function() return veh:getInitialWidth() end) or race.width
  end
  race.his.length, race.his.width, race.his.grip = race.his.length or 4.6, race.his.width or 1.9, 1
  race.pilot = pilots.new(race.style, random, race.skill)
  -- the traffic picks the car of a racer only when somebody comes near: what it is now counts
  local info = styleOf({key = race.key})
  if info.model or info.title then race.name = carName(info, {}) end
  -- What he really has comes back from his car
  race.ratio = matched(info.ratio, argW and argW.me.ratio, race.force or 1)
  command(id, string.format('extensions.load("beamforspeed_racer") beamforspeed_racer.start(%.0f,%.2f,%.2f%s)', race.ratio, MOST, info.holds or 0, race.kind == 'tail' and ',0' or '')) -- whoever has to stay behind him has no chance if he has nitrous as well
  return true
end

-- cars per km on the road ahead, both ways
local function density(W, r)
  local n = 0
  for _, c in ipairs(W.cars or {}) do
    if c.x and c.kind ~= 'racer' then
      local s, l = r:place(c.x, c.y)
      if s and s < 800 and abs(l) < r:halfAt(s) + 1 then n = n + 1 end
    end
  end
  return n / (min(800, max(200, r.length)) / 1000)
end

-- the road is known: which race, how far, where to
local function plan(W)
  local look, me = race.look, W.me
  local easy = look:ahead(3000)
  if not easy then return false, 'no way ahead' end
  local nodes = look:nodes(easy)
  local r = net:route(nodes, nil, look.from)
  if not r or r.length < 700 then return false, string.format('only %.0f m of road', r and r.length or 0) end
  local seen = r:look(min(r.length, 3000))
  local reach = look:reach()
  local ahead = (me.x - race.x) * race.dx + (me.y - race.y) * race.dy > 0
  race.traffic = density(W, r)
  local road = {reach = reach, straight = seen.straight, straightFrom = seen.straightFrom, bends = seen.bends, half = seen.half, mine = me.ratio, his = race.ratio or USUAL,
    ahead = ahead, traffic = race.traffic}
  local kind
  if race.challenge then kind = rules.fit(race.challenge.kind, road)
  elseif want then
    kind = rules.fit(want, road)
    if kind and kind ~= want then say(string.format('%s for %s here. %s instead', want == 'duel' and 'No straight' or 'Not enough road', rules.KINDS[want].title, rules.KINDS[kind].title), 'info') end
  else kind = rules.choose(road, last, random) end
  if not kind then return false, string.format('no race fits %.0f m of road', reach) end
  local checks
  local picked = (race.challenge or want) and kind -- somebody chose this race
  if kind == 'duel' then
    -- flat out over the line: it stands so far before the end of the straight that there is room to brake behind it
    local flat = max(me.ratio or 0, race.ratio or USUAL) * 1.8 * seen.straight * 0.7 -- the faster of the two comes to about the third root of that
    local room = clamp((flat + max(me.speed, 15) ^ 3) ^ (2 / 3) / 14, ROOM, 560)
    r.goalS = min(seen.straightFrom + max(seen.straight * 0.5, seen.straight - room), r.length - room)
    race.from = seen.straightFrom + 20
  elseif rules.KINDS[kind].goal then
    local want = rules.length(kind, reach, random)
    local least = rules.KINDS[kind].from
    if picked then least = min(least, max(1300, reach * 0.6)) want = clamp(want, least, max(least, reach - 250)) end -- rather a shorter race of his own kind than another one
    local node = look:goal(want, least, rules.KINDS[kind].to + 500, random)
    if not node then -- no good place for a finish: then one without
      kind = last ~= 'lead' and 'lead' or 'tail'
      if picked then say(string.format('No good finish for %s here. %s instead', rules.KINDS[picked].title, rules.KINDS[kind].title), 'info') end
    else
      local names, at = look:nodes(node)
      r = net:route(names, at, look.from)
      if not r then return false, 'no way to the finish' end
      race.goalNode = node
      if kind == 'run' then checks = r:checkpoints(clamp(floor(r.goalS / 1300), race.challenge and 2 or 3, 6)) end
    end
  end
  race.kind, race.track, race.way, race.checks, race.ahead = kind, r, r, checks, ahead
  return true
end

local function makeRules(W)
  local track = race.track
  local s = track:place(W.me.x, W.me.y)
  race.sMe = s
  race.rules = rules.new(race.kind, {metres = track.goalS and max(200, track.goalS - (s or 0)) or nil, checks = race.checks and #race.checks, mine = W.me.ratio, his = race.ratio, style = race.style,
    traffic = race.traffic, damage = W.me.damage or 0})
  local c = race.challenge
  if c then race.rules.text = named(race.rules.text) if c.prize then race.rules.prize = c.prize end end
end

-- The road he takes there, as places for the directions: every junction and the first piece of road after it. Without them the game looks for a way of its own
local function sameWay(track, from, to)
  local list, last, turned = {}, from, true
  for k = 2, #(track.nodes or {}) - 1 do
    local s, node = track.nodeS[k], track.nodes[k]
    if s and s > from + 40 and s < to - 20 then
      local n = 0
      for _ in pairs(net.graph[node] or {}) do n = n + 1 end
      if n > 2 or turned or s - last > 350 then
        local p = net.positions[node]
        list[#list + 1] = {p.x, p.y, p.z or 0}
        last = s
      end
      turned = n > 2
    end
  end
  return list
end

-- the column of light over the next checkpoint, like the game's own over a goal: it stands still and is gone once he is there. The finish has its gate as well
local COLUMN = 1000 -- m high
local foot, top, light
local function column(t)
  if not foot then foot, top, light = vec3(), vec3(), ColorF(1, 1, 1, 1) end
  local cam = core_camera.getPosition()
  local far = sqrt((cam.x - t.x) ^ 2 + (cam.y - t.y) ^ 2)
  foot:set(t.x, t.y, t.z)
  top:set(t.x, t.y, t.z + COLUMN)
  light.alpha = clamp((far - 50) / 200, 0.1, 0.6)
  debugDrawer:drawCylinder(foot, top, max(far / 400, 0.1), light)
end

local function showGoal() -- directions to the next checkpoint or the finish
  local track, n = race.track, race.rules and race.rules.check or 1
  local s, name = track.goalS, 'Finish'
  if s then safely('the finish line', gate.show, track, s) end
  if race.checks and race.checks[n] then s, name = race.checks[n], string.format('Checkpoint %d of %d', n, #race.checks) end
  if not s then return end
  local x, y, z = track:at(s, 0)
  race.target = {x = x, y = y, z = z, name = name, s = s}
  race.nearest, race.guided = huge, true
  local on -- and how it goes on after that, up to the finish
  if track.goalS and track.goalS > s + 20 then
    on = safely('the way after it', sameWay, track, s, track.goalS) or {}
    local gx, gy, gz = track:at(track.goalS, 0)
    on[#on + 1] = {gx, gy, gz}
  end
  guide(x, y, z, name, safely('the way there', sameWay, track, race.sMe or 0, s), on)
  safely('the arrows on the road', wayline.show, track, s, track.goalS)
end

local askIn, STRENGTH = 0, "local p = 0 for _, e in pairs(powertrain and powertrain.getDevicesByCategory('engine') or {}) do p = p + (e.maxPower or 0) end local ok, s = pcall(function() return obj:calcBeamStats() end) " ..
  "obj:queueGameEngineLua(string.format('if beamforspeed_races then beamforspeed_races.onStrength(%d,%.0f,%.0f) end', obj:getId(), p, ok and s and s.total_weight or 1600))"
local function flashed() -- did the player use the horn or the headlights just now?
  local how
  local me = argW.me
  local data = map.objects[me.id]
  local now = data and data.states and data.states.horn
  now = now and now ~= 0 or me.horn or false
  if now and not horn then how = 'horn' end
  horn = now
  if follow.key or race then -- his headlights are only known inside his car: asked for while a racer is near
    probeIn = probeIn - argDt
    if probeIn <= 0 then
      probeIn = 0.15
      command(me.id, "obj:queueGameEngineLua(string.format('if beamforspeed_races then beamforspeed_races.onLights(%d,%d) end', objectId, electrics.values.lights_state or 0))")
    end
    askIn = askIn - argDt
    if not me.ratio and askIn <= 0 then -- how strong the player's car is. life.lua asks once, and when that answer is lost the race was made for nobody
      askIn = 2
      command(me.id, STRENGTH)
    end
  end
  if lights and lights.changed then how, lights.changed = how or 'lights', false end
  if not follow.key and not race then lights = nil end
  return how
end

-- The nearest racer: behind, beside or in front, as long as both go about the same way
local function nearRacer(W)
  local me, best, bestScore = W.me, nil, huge
  for _, c in ipairs(W.cars or {}) do
    if c.kind == 'racer' and c.key and c.x and abs((c.z or me.z) - me.z) < 6 then
      local rx, ry = c.x - me.x, c.y - me.y
      local d = sqrt(rx * rx + ry * ry)
      local along, across, way = rx * me.dx + ry * me.dy, abs(rx * me.dy - ry * me.dx), c.dx * me.dx + c.dy * me.dy
      if along < rules.NEAR.ahead and along > -rules.NEAR.behind and across < rules.NEAR.side + abs(along) * 0.35 and (way > 0.4 or d < 14 and way > -0.3) then
        local score = d - (c.key == follow.key and 12 or 0) -- the one he is on already, unless another one is clearly nearer
        if score < bestScore then best, bestScore, follow.gap = c, score, d - ((me.length or 4.6) + (c.length or 4.6)) * 0.5 end
      end
    end
  end
  return best
end

-- The player is near a racer, or somebody wild comes across the player
local function watch(W, dt)
  local me = W.me
  local how = asked or flashed()
  asked = nil
  local best = nearRacer(W)
  local free = not W.busy and not (W.chase and W.chase.on)
  if not best or not free or time < nextAt then
    askedFor = askedFor - dt
    if how and free and askedFor > 0 then asked = how -- he is on his way back into the traffic
    elseif best and how and not free and time - (follow.told or -9) > 3 then
      follow.told = time
      local why = W.busy and 'Finish what you are doing first' or 'Not with the police behind you'
      note('asked by %s, but not now: %s', how, why)
      say(why, 'info')
    end
    follow.near = nil
    if not best then follow.key = nil end
    keep(free and best and best.key or nil)
    return
  end
  -- can he race at all? Whoever has no car of his own right now is not offered one
  follow.readyIn = (follow.readyIn or 0) - dt
  if follow.key ~= best.key or follow.readyIn <= 0 or how then
    local t = o.traffic
    follow.readyIn = 0.5
    follow.ready = not (t and t.raceReady) or safely('is he ready', t.raceReady, best.key) ~= false
    if follow.no == best.key and time < (follow.noTill or 0) then follow.ready = false end
  end
  if follow.key ~= best.key then
    follow.key = best.key
    note('a racer is near: %s, %.0f m, player %.0f km/h, he %.0f km/h', carName(nil, best), follow.gap, me.speed * 3.6, best.speed * 3.6)
  end
  keep(best.key) -- from now on: whoever pulls over to let the player by cannot be asked
  if not follow.ready then
    follow.near = nil
    if how then
      note('asked by %s, but %s has no car of his own right now', how, tostring(best.key))
      say('He cannot race right now', 'info')
    end
    return
  end
  follow.near, follow.car = true, best
  if how then return begin(W, best, styleOf(best), false, how) end
  -- somebody wild behind or beside the player may ask by himself
  local along = (best.x - me.x) * me.dx + (best.y - me.y) * me.dy
  if along < 5 and me.speed > 16 and best.speed > me.speed - 2 and (follow.thought or {})[best.key] == nil then
    follow.thought = follow.thought or {}
    local info = styleOf(best)
    follow.thought[best.key] = info.style == 'wild' and random() < DARES
    if follow.thought[best.key] then begin(W, best, info, true, 'himself') end
  end
end

---------------------------------------------------------------------------------------------------
-- While it goes on
---------------------------------------------------------------------------------------------------

local function newWay(r)
  if not r then return false end
  r:polish(90)
  race.way = r
  pilots.reroute(race.pilot)
  return true
end

-- a new way for him from where he is. To the finish, or after the player
local function replan(W)
  local h = race.his
  local look = searchFrom(h.x, h.y, h.z, h.dx, h.dy, race.goalNode and FAR or 2500, h.speed * 0.65) -- he brakes as hard as he can for that
  if not look then return false end
  look:more()
  local node = race.goalNode
  if not node and race.track.goalS then return false end
  if not node then
    local me = W.me
    local n1, n2, dist = closest(me.x, me.y, me.z)
    if not n1 or dist > 25 then return false end
    local p, q = net.positions[n1], net.positions[n2]
    if (q.x - p.x) * me.dx + (q.y - p.y) * me.dy < 0 then n1, n2 = n2, n1 end
    node = look.final[n2] and look.dist[n2] and look.prev[n2] == n1 and n2 or nil -- onto the same road behind him, or not at all
    if not node and look.n1 == n1 and look.dist[n2] then node = n2 end
  end
  if not node or not look.dist[node] then return false end
  local nodes, at = look:nodes(node)
  local r = net:route(nodes, race.goalNode and at or nil, look.from)
  if not newWay(r) then return false end
  if not race.goalNode then race.track, race.sMe, race.noMore = r, nil, nil end
  return true
end

local function moreRoad() -- a race without a finish needs road for as long as it lasts
  if race.track.goalS or race.noMore then return end
  local s = max(race.pilot.s or 0, race.sMe or 0)
  if race.track.length - s > 700 then return end
  local r = net:further(race.track, max(0, min(race.pilot.s or s, race.sMe or s)), 2200)
  if newWay(r) then race.track, race.sMe = r, nil else race.noMore = true end
end

-- The safety net: he hangs somewhere, and the player cannot see it. Then he is back on the road, no further on than he would be by now without that,
-- behind the player, where nobody is. Never while the player could watch it, and not without end.
local HANGS, FAR_OFF, AGAIN_IN, NETS = 4, 150, 10, 4 -- s, m from the player at least, s until the next time, and how often in one race
local HALF_TURN = quat(0, 0, 1, 0) -- cars look the other way than their rotation says
local function hidden(x, y, z) -- nobody at the wheel of the player's car sees this place
  local p, f = core_camera.getPosition(), core_camera.getForward()
  local rx, ry, rz = x - p.x, y - p.y, z + 1.2 - p.z
  local d = sqrt(rx * rx + ry * ry)
  if d < FAR_OFF then return false end
  local flat = sqrt(f.x * f.x + f.y * f.y)
  if flat < 0.5 then return false end -- from above everything is seen
  if (rx * f.x + ry * f.y) / (d * flat) < 0.2 then return true end
  if d < FAR_OFF * 1.7 then return false end
  eye:set(p.x, p.y, p.z)
  for k = -1, 1 do -- in the picture, then: behind a house or a hill with both ends and the roof. A tree does not hide a car
    local ax, ay, az = rx - ry / d * 2.6 * k, ry + rx / d * 2.6 * k, rz + (k == 0 and 0.4 or 0)
    local all = sqrt(ax * ax + ay * ay + az * az)
    ray_:set(ax / all, ay / all, az / all)
    if castRayStatic(eye, ray_, all) >= all - 4 then return false end
  end
  return true
end
local function emptyAt(W, x, y, dx, dy)
  for _, c in ipairs(everybody(W)) do
    local rx, ry = c.x - x, c.y - y
    local along, across = rx * dx + ry * dy, abs(rx * dy - ry * dx)
    if across < 7 and along > -14 and along < (c.dx * dx + c.dy * dy < 0 and 45 or 25) then return false end
  end
  return true
end
-- onto the road at a place, rolling. false: there is no ground to stand on
local function placeHim(veh, x, y, z, dx, dy, rise, v)
  local h = race.his
  eye:set(x, y, z + 1.5)
  local ground = be:getSurfaceHeightBelow(eye)
  eye:set(h.x, h.y, h.z + 0.5)
  local under = be:getSurfaceHeightBelow(eye)
  if not ground or not under or abs(ground - z) > 1.5 then return false end
  ray_:set(dx, dy, rise)
  ray_:normalize()
  local want, node = HALF_TURN * quatFromDir(ray_, vec3(0, 0, 1)), veh:getRefNodeId()
  local turn = quat(veh:getClusterRotationSlow(node)):inversed() * want
  veh:setClusterPosRelRot(node, x, y, ground + clamp(h.z - under, 0.1, 1) + 0.05, turn.x, turn.y, turn.z, turn.w)
  veh:applyClusterVelocityScaleAdd(node, 0, ray_.x * v, ray_.y * v, ray_.z * v)
  command(race.id, 'if beamforspeed_racer then beamforspeed_racer.placed() end')
  pilots.reroute(race.pilot)
  race.stoodAt = nil
  return true
end
local function backOnTheRoad(W)
  local h, way, st, p = race.his, race.way, race.state, race.pilot
  local veh = getObjectByID(race.id)
  if not veh or not p.s or (st.gap or 0) < FAR_OFF or not hidden(h.x, h.y, h.z) then return false end -- in front of the player he helps himself
  if veh:getDirectionVectorUp().z < 0.7 then return false end
  local most = p.s + min(60, (race.hangs or 0) * 6) -- where he would be at a crawl
  if race.sMe and way == race.track then most = min(most, race.sMe - FAR_OFF) end
  most = min(most, way.length - 60)
  for s = most, max(5, p.s - 60), -12 do
    local lo, hi = way:ownAt(s)
    local x, y, z, dx, dy = way:at(s, (lo + hi) * 0.5)
    if hidden(x, y, z) and emptyAt(W, x, y, dx, dy) then
      local _, _, z2 = way:at(s + 6, 0)
      local from = p.s
      if placeHim(veh, x, y, z, dx, dy, (z2 - z) / 6, 11) then
        note('%.0f s: he hung for %.0f s, %.0f m from the player and out of sight: back on the road, %.0f m further on', race.time, race.hangs, st.apart, s - from)
        return true
      end
    end
  end
  return false
end
local function watchHim(W, dt)
  local h, p = race.his, race.pilot
  race.netIn = max(0, (race.netIn or 0) - dt)
  if not race.hungAt or (h.x - race.hungAt[1]) ^ 2 + (h.y - race.hungAt[2]) ^ 2 > 144 and p.lost == 0 then -- 12 m on: he gets along
    race.hungAt = race.hungAt or {}
    race.hungAt[1], race.hungAt[2], race.hangs = h.x, h.y, 0
  else race.hangs = race.hangs + dt end
  if race.hangs > HANGS and race.netIn == 0 and (race.nets or 0) < NETS and not race.broken then
    race.netIn = 0.5
    if safely('back on the road', backOnTheRoad, W) then race.netIn, race.nets, race.hungAt = AGAIN_IN, (race.nets or 0) + 1, nil end
  end
  -- somebody of the traffic holds him up where the player is not: the traffic may use him elsewhere. It only does that far off and out of sight itself
  race.sendIn = (race.sendIn or 0) - dt
  local by = race.sendIn <= 0 and p.plan.cap and p.plan.by
  if by and o.traffic.vanish and race.state.apart > 200 and by.who.kind == 'civil' and by.who.key and h.speed < 14 and hidden(by.who.x, by.who.y, h.z) then
    race.sendIn, race.sent = 1, race.sent or {}
    if not race.sent[by.who.key] then
      race.sent[by.who.key] = true
      safely('sending somebody away', o.traffic.vanish, by.who.key)
    end
  end
end

-- where the player is in the race, into race.state
-- What is beside the road in front of him: flat and empty, or a ditch, a pole, a rail? A few rays per order, on both sides
local LOOK, VERGE = 220, 1.9 -- m ahead, and m he may use there
local KERB, AIR = 0.1, 0.3 -- m: more from one foot to the next is a kerb and not flat ground. And m he keeps to a wall or a rail beside the road
local function groundAt(x, y, z) eye:set(x, y, z + 1.5) return castRayStatic(eye, down, 5) end -- m below the eye
-- m from the edge of the road to a wall or a rail, below 0 when it stands inside the edge the map gives: some bridges are narrower than their road
local function wall(r, s, side)
  local half = r:halfAt(s)
  local inner = max(0, half - 2.4)
  local x, y, z, dx, dy = r:at(s, inner * side)
  local wx, wy = dy * side, -dx * side -- away from the road
  local g0 = groundAt(x, y, z)
  if g0 > 4 then return VERGE + AIR end
  local out = half - inner
  local rise = (g0 - groundAt(x + wx * (out - 0.2), y + wy * (out - 0.2), z)) / (out - 0.2) -- the road leans in a bend: look along it
  if abs(rise) > 0.15 then rise = 0 end
  local long, room = sqrt(1 + rise * rise), VERGE + AIR
  local len = (out + VERGE + AIR) * long
  ray_:set(wx / long, wy / long, rise / long)
  for h = 0.35, 0.75, 0.4 do
    eye:set(x, y, z + 1.5 - g0 + h)
    local d = castRayStatic(eye, ray_, len)
    if d < len - 0.01 then room = min(room, d / long - out) end
  end
  return room
end
local function verge(r, i, side) -- from point i to i + 2, 6 m
  local s = (i - 1) * 3
  local half = r:halfAt(s)
  local room = min(wall(r, s, side), wall(r, s + 3, side))
  if room < AIR + 0.35 then return max(min(room, 0), -max(0, half - 1.15)) end -- on the road itself he keeps his air to the edge anyway
  local x, y, z, dx, dy = r:at(s, half * side)
  local wx, wy = dy * side, -dx * side
  local x2, y2 = r:at(s + 6, r:halfAt(s + 6) * side)
  local len = max(0.1, sqrt((x2 - x) ^ 2 + (y2 - y) ^ 2))
  local ground = groundAt(x - wx * 0.5, y - wy * 0.5, z)
  if ground > 3.5 then return 0 end
  for n = 0, 3, 3 do -- a kerb, a ditch? Every 35 cm, at two places
    local xn, yn = x + (x2 - x) * n / 6, y + (y2 - y) * n / 6
    local last = groundAt(xn - wx * 0.35, yn - wy * 0.35, z)
    local first = last
    for k = 0, 6 do
      local g = groundAt(xn + wx * k * 0.35, yn + wy * k * 0.35, z)
      if abs(g - last) > KERB or abs(g - first) > 0.16 + 0.05 * k then return 0 end
      last = g
    end
  end
  ray_:set((x2 - x) / len, (y2 - y) / len, 0)
  for k = 0, 2 do
    eye:set(x + wx * k * 1.05, y + wy * k * 1.05, z + 2.1 - ground)
    if castRayStatic(eye, ray_, len + 1) < len + 0.9 then return 0 end
  end
  return min(VERGE, room - AIR)
end
local function lookBeside()
  local r, s = race.way, race.pilot.s
  if not s then return end
  local i = max(r.probed or 1, floor(s / 3) + 1)
  for _ = 1, 2 do
    if i > #r.half - 2 or i * 3 > s + LOOK then break end
    for side = -1, 1, 2 do
      local v = safely('looking beside the road', verge, r, i, side) or 0
      r:learn(i, side, v)
    end
    i = i + 2
  end
  r.probed = i
end

local function measure(W, dt)
  local me, h, st, track, way = seen(W.me), race.his, race.state, race.track, race.way
  local s, l = track:place(me.x, me.y, race.sMe, 80 + me.speed * 2)
  if not s then s, l = track:place(me.x, me.y) end
  local onTrack = s and abs(l) < track:halfAt(s) + 14
  race.sMe = onTrack and s or nil
  st.apart = sqrt((me.x - h.x) ^ 2 + (me.y - h.y) ^ 2)
  local sHis = race.pilot.s
  if track.goalS then
    -- To the line from the front of each car, not from its middle: whoever is over it first has won. When exactly is worked out between two looks
    local goal = track.goalS
    local gx, gy = track:at(goal, 0)
    local crow = sqrt((me.x - gx) ^ 2 + (me.y - gy) ^ 2)
    local mine, hers = (me.length or 4.6) * 0.5, (h.length or 4.6) * 0.5
    local wasMe, wasHis = st.me, st.his
    st.his = way.goalS - (sHis or 0) - hers
    st.me = onTrack and goal - s - mine or max(1, crow * 1.15)
    if not onTrack and crow < track:halfAt(goal) + mine then st.me = 0 end -- he came to it on another road
    st.meAt = st.me <= 0 and (st.meAt or time - (wasMe and wasMe > 0 and dt * -st.me / (wasMe - st.me) or 0)) or nil
    st.hisAt = st.his <= 0 and (st.hisAt or time - (wasHis and wasHis > 0 and dt * -st.his / (wasHis - st.his) or 0)) or nil
    st.gap = st.his - st.me
    -- off the track nobody knows his way to the finish, only how far it is as the crow flies. That made 970 m out of 235, and "He gave up"
    if not onTrack then st.gap = clamp(st.gap, -st.apart * 1.6 - 30, st.apart * 1.6 + 30) end
  else
    st.me, st.his = nil, nil
    if onTrack and sHis then
      st.gap, race.front = s - sHis, nil
      if st.gap > 0 then race.frontAt = time end
    else -- off his road: whoever turned off in front of him is still in front of him, also when he shot past
      if race.front == nil then race.front = time - (race.frontAt or -99) < 6 end
      st.gap = (race.front and 1 or -1) * st.apart
    end
  end
  st.check, st.lost = nil, nil
  local t = race.target
  if t then
    local d = sqrt((me.x - t.x) ^ 2 + (me.y - t.y) ^ 2)
    race.nearest = min(race.nearest, d)
    st.lost = d - race.nearest
    if onTrack and s < t.s then st.lost = 0 end -- the road there may lead away from it first
    if race.checks and race.checks[race.rules.check] and (d < 28 or onTrack and s >= t.s and s < t.s + 60) then st.check = true end
  end
  st.speed, st.hisSpeed, st.damage = me.speed, max(0, h.speed), me.damage or 0
  race.trouble = (h.speed < 4 or race.pilot.back) and 3 or max(0, (race.trouble or 0) - dt)
  st.hisTrouble = race.trouble > 0 and me.speed > 4 or nil
  st.hisDown = race.trouble > 0 and race.time > 6 or nil
  st.onStraight = race.from and onTrack and s >= race.from and (sHis or 0) >= race.from - 60
  st.roadEnds = race.noMore and max(sHis or 0, s or 0) > track.length - 50 or false
  local chase = W.chase
  st.chase = chase and chase.on or false
end

-- Is he out of it? His car broken, stuck, or nowhere near a road
local function hisState(W, dt)
  local st, h = race.state, race.his
  for _, id in ipairs(W.touching or {}) do
    if id == race.id and (st.gap or 0) < 0 then race.touched = time end -- the player ran into him, not he into the player
  end
  if h.speed < 2 then
    race.stoodAt = race.stoodAt or time
  elseif h.speed > 6 then race.stoodAt = nil end
  local stood = race.stoodAt and time - race.stoodAt or 0
  st.hisOut = nil
  race.rolled = (h.up or 1) < 0.35 and h.speed < 1.5 and (race.rolled or 0) + dt or 0 -- on his roof or side and not moving any more. Who rolls over and lands on his wheels goes on
  if race.broken and stood > 3 or race.drags then st.hisOut = 'His car is broken' -- it still rolls, but it is no race any more
  elseif race.rolled > 5 then st.hisOut = 'He is stuck on his roof'
  elseif stood > 14 or (race.hangs or 0) > 14 and h.speed < 6 then st.hisOut = 'He is stuck'
  elseif race.pilot.lost > 10 then st.hisOut = 'He lost his way' end
  st.dirty = st.hisOut and race.touched and race.stoodAt and race.touched > race.stoodAt - 5 and race.touched < race.stoodAt + 2 or nil
  if not st.hisOut and race.style == 'calm' and W.chase and W.chase.on and (W.chase.heat or 0) >= SCARED.heat then
    race.scared = (race.scared or 0) + dt
    if race.scared > SCARED.time then st.hisOut, st.scared = 'He backs out, too much police', true end
  end
end

local function km(v) return string.format('%d km/h', floor(v * 3.6 + 0.5)) end
local function clock(t) return string.format('%d:%04.1f', floor(t / 60), t % 60) end

local function finish(W)
  local r = race.rules
  local pay, notes = rules.pay(r)
  local c = race.challenge
  local stake = c and c.prize -- somebody else pays that
  if stake then pay, notes = r.over == 'won' and stake or 0, '' end
  r.why = named(r.why)
  outcome, race.told = {id = c and c.id, how = r.over}, true
  last = race.kind
  note('%s %s after %.0f s: %s. $%d, off the road %.1f s', race.kind, r.over, r.time, r.why, pay, race.offFor or 0)
  local won, off = r.over == 'won', r.over == 'off'
  if pay > 0 and not stake and o.earn then safely('the prize', o.earn, pay, 'Race won') end
  say(won and r.why .. '. ' .. wallet.text(pay, true) or r.why, won and 'good' or off and 'info' or 'bad')
  local rows = {
    {name = c and 'Against' or 'Rival', value = race.name, note = race.style == 'wild' and 'reckless' or 'calm'},
    {name = 'Time', value = clock(r.time)},
    {name = 'Your top speed', value = km(r.topMe)},
    {name = 'His top speed', value = km(r.topHis)},
  }
  if r.kind == 'duel' and r.fastMe then rows[3].value, rows[4].value = km(r.fastMe), km(r.fastHis) end
  if r.metres then table.insert(rows, 2, {name = 'Distance', value = string.format('%.1f km', r.metres / 1000)}) end
  if r.bestLead > 5 then rows[#rows + 1] = {name = 'Biggest lead', value = string.format('%d m', floor(r.bestLead))} end
  local mine, his = W.me and W.me.ratio, race.ratio
  if mine and his then rows[#rows + 1] = {name = 'Cars', value = string.format('%d : %d hp/t', floor(mine + 0.5), floor(his + 0.5)), note = his > mine * 1.1 and 'his is stronger' or mine > his * 1.1 and 'yours is stronger' or 'even'} end
  if won then rows[#rows + 1] = {name = 'Prize', value = wallet.text(pay), note = notes ~= '' and notes or nil} end
  -- in the middle of a chase the page would only be in the way: during = true
  result = {on = true, how = 'race', title = won and r.title .. ' WON' or off and r.title .. ', NO WINNER' or r.title .. ' LOST', money = pay, rows = rows, groups = {{name = r.why, rows = {}}}, best = {},
    race = r.kind, won = won, why = r.why, during = W.chase and W.chase.on or false}
  if race.guided then guide(nil) race.guided = nil end
  if race.busy then busy(nil) race.busy = nil end
  race.phase, race.cool, race.target = 'after', r.over == 'won' and race.state.hisOut and 0.5 or COOL, nil
  nextAt = time + REST
end

local steer = {}
local function driveHim(W, dt) -- one order for the rival
  local h, me, way = race.his, W.me, race.way
  h.grip = clamp(race.grip or 1, 0.25, 1.65)
  steer.pull = race.ratio
  steer.lead, steer.cover, steer.top, steer.honest = nil, nil, nil, nil
  local gap = race.state.gap or 0
  if race.phase == 'bring' then steer.top = race.state.apart < 90 and max(8, me.speed + clamp((race.state.apart - 14) * 0.3, -6, 14)) or 45
  elseif race.phase == 'count' or race.phase == 'dare' then
    if race.kind == 'catch' then steer.honest = true
    else -- side by side with the player's speed: a rolling start
      local want = (race.state.gap or 0) > 0 and -8 or 11 -- m he is in front of the player
      if race.phase == 'dare' then want = race.time > DARE * 0.6 and 6 or -9 end -- first behind him, then beside him
      steer.top = max(9, me.speed + clamp((want + gap) * 0.3, -6, 12))
    end
  elseif race.phase == 'after' then steer.top = max(h.speed - 4 * TICK - 1, way:limitAt(race.pilot.s or 0))
  else
    steer.lead = -gap / max(8, me.speed)
    steer.cover = not (W.chase and W.chase.on) and race.kind ~= 'duel' and race.kind ~= 'tail'
    steer.honest = race.kind == 'duel' or race.kind == 'catch'
  end
  if W.chase and W.chase.on and race.phase == 'race' then steer.lead = 0 end -- now he only wants to be gone
  lookBeside()
  local cmd = pilots.drive(race.pilot, way, h, everybody(W), me and seen(me), steer, dt)
  if cmd then order(cmd) end
  local told = race.pilot.events -- one line for everybody he went past, and how it ended
  for i = 1, #told do note('%.0f s: he %s', race.time, told[i]) told[i] = nil end
  race.cmd = cmd
end

local function go(W)
  if race.kind == 'catch' and (race.state.gap or 0) > -70 then -- the player did not wait
    race.kind = 'sprint'
    say('You did not wait. First at the finish wins', 'info')
  end
  makeRules(W)
  race.phase, race.crimeIn, race.time, race.noteIn = 'race', 0, 0, 0
  note('GO: %s, gap %.0f m, player %.0f km/h, he %.0f km/h%s', race.kind, race.state.gap or 0, W.me.speed * 3.6, race.his.speed * 3.6, race.held > 0 and string.format(', the start waited %.1f s', race.held) or '')
  if race.track.goalS then showGoal() end
  command(race.id, 'if beamforspeed_racer then beamforspeed_racer.honk(0.6) end') -- the long one
  say('GO', 'good')
end

local function playerJumped(me) -- reset, repaired or put somewhere else. The game tells nobody in this file, so it is seen from outside
  local b = before
  local jumped = false
  if b.id == me.id and b.x then
    local d = sqrt((me.x - b.x) ^ 2 + (me.y - b.y) ^ 2 + (me.z - b.z) ^ 2)
    jumped = d > 20 + max(b.speed, me.speed) * 0.6 or b.damage > 500 and (me.damage or 0) < b.damage * 0.5
  end
  b.id, b.x, b.y, b.z, b.speed, b.damage = me.id, me.x, me.y, me.z, me.speed, me.damage or 0
  return jumped
end

local function drop(text_, why) -- before the start: costs nobody anything. Never without a word
  say(text_, 'info')
  clean(nil, why or text_)
end

-- what went on in the race, every 5 s
local function report(W, dt)
  local h, p, st, cmd = race.his, race.pilot, race.state, race.cmd or {}
  race.offFor = (race.offFor or 0) + (p.l and race.way and abs(p.l) > race.way:halfAt(p.s or 0) + 0.5 and dt or 0)
  race.worst = max(race.worst or 0, abs(h.slide or 0))
  race.noteIn = (race.noteIn or 0) - dt
  if race.noteIn > 0 then return end
  race.noteIn = 5
  note('%s %.0f s: he %.0f km/h, wants %.0f (%s), %.1f m beside his line, road %.1f m to each side, sliding %.2f (worst %.2f), off the road %.1f s, grip %.2f (%s), wheels lock %.2f spin %.2f, gap %.0f m, player %.0f km/h',
    race.kind, race.time, h.speed * 3.6, (cmd.speed or 0) * 3.6, p.why or '-', p.off or 0, race.way:halfAt(p.s or 0), h.slide or 0, race.worst, race.offFor, race.grip or 1, race.learned or '-', race.locks or 0, race.spins or 0,
    st.gap or 0, W.me.speed * 3.6)
  race.worst = 0
end

-- A named rival comes: a place on a road out of sight from where he can drive up to the player, his car there, and then he does
local BRING = {time = 120, near = 60, tries = 60} -- s until nobody comes any more, m that count as being there, places he looks for
local function wayTo(look, me) -- the end of the road the player is on, reached the way the player looks
  local n1, n2, dist = closest(me.x, me.y, me.z)
  if not n1 or not n2 or dist > 60 then return end
  local p, q = net.positions[n1], net.positions[n2]
  if (q.x - p.x) * me.dx + (q.y - p.y) * me.dy < 0 then n1, n2 = n2, n1 end
  if look.dist[n2] and (look.prev[n2] == n1 or look.n1 == n1) then return n2 end
  if me.speed < 3 then return look.dist[n2] and n2 or look.dist[n1] and n1 or nil end -- in a yard: any way will do
end
local function placeBehind(me) -- on a road that leads to the player from behind: from there he needs no turn
  local n1, n2, dist = closest(me.x, me.y, me.z)
  if not n1 or not n2 or dist > 60 then return end
  local p, q = net.positions[n1], net.positions[n2]
  if (q.x - p.x) * me.dx + (q.y - p.y) * me.dy < 0 then n1, n2 = n2, n1 end
  local x, y, z, dx, dy = net:behind(n1, n2, 160, 380, hidden, random) -- one way back per order
  if not x then return end
  eye:set(x, y, z + 2)
  local ground = be:getSurfaceHeightBelow(eye)
  if ground and abs(ground - z) < 2 and emptyAt(argW, x, y, dx, dy) then return x, y, ground, dx, dy end
end
local function make(c, x, y, z, dx, dy)
  local veh = core_vehicles.spawnNewVehicle(c.model, {config = c.config, pos = vec3(x, y, z + 0.6), rot = quatFromDir(vec3(dx, dy, 0), vec3(0, 0, 1)), paint = c.paint, paint2 = c.paint2, paint3 = c.paint3,
    autoEnterVehicle = false, canSpawnAnotherVehicleCheck = false, centeredPosition = true, additionalVehicleData = {beamforspeedNoScreen = true}})
  if not veh then return end
  veh.playerUsable = false
  return veh
end
local function brakesWith(model, config) -- g, from the info file of the game: about what its tyres hold. 0 = nobody knows
  local ok, info = pcall(function() return jsonReadFile(string.format('/vehicles/%s/info_%s.json', model, tostring(config))) end)
  return ok and type(info) == 'table' and tonumber(info['Braking G']) or 0
end
local function startHim() -- his car becomes a racer
  local c, me = race.challenge, argW.me
  local want = me.ratio and me.ratio * (0.9 + 0.25 * race.skill) or 0 -- a strong player meets a strong car
  command(race.id, string.format('extensions.load("beamforspeed_racer") beamforspeed_racer.start(%.0f,%.2f,%.2f,nil,true)', want, MOST, brakesWith(c.model, c.config)))
end
local function bring(W, dt)
  local c, me = race.challenge, W.me
  race.bringFor = (race.bringFor or 0) + dt
  if race.bringFor > BRING.time then return false, 'he did not get here in time' end
  if W.chase and W.chase.on then return false, 'the police came' end
  if not race.id or race.again then -- a place for him
    if not race.look then
      race.lookIn = (race.lookIn or 0) - dt
      if race.lookIn > 0 then return true end
      race.lookIn, race.places = 0.05, (race.places or 0) + 1
      if race.places > BRING.tries * 5 then return false, 'there is no road near here for him' end
      local far = race.places > BRING.tries and 900 or 450
      local x, y, z, dx, dy = safely('a place behind the player', placeBehind, me)
      if not x and race.places > 30 then x, y, z, dx, dy = safely('a place for the rival', o.traffic.spot, {near = me, min = 155, max = far, out = true}) end
      if not x or not hidden(x, y, z) then return true end
      race.x, race.y, race.z, race.dx, race.dy = x, y, z, dx, dy
      race.look = searchFrom(x, y, z, dx, dy, race.places > BRING.tries and 2000 or 520, 8)
      return true
    end
    if not race.look:more(POPS) then return true end
    local look = race.look
    race.look = nil
    local node = wayTo(look, me)
    if not node or look.dist[node] > (race.places > BRING.tries * 3 and 2000 or race.places > BRING.tries and 1000 or 520) then return true end
    if not hidden(race.x, race.y, race.z) then return true end
    local r = net:route((look:nodes(node)), nil, look.from)
    if not r then return true end
    if race.id then
      if not placeHim(getObjectByID(race.id), race.x, race.y, race.z, race.dx, race.dy, 0, 8) then return true end
      race.again = nil
    else
      local veh = safely('making the car of the rival', make, c, race.x, race.y, race.z, race.dx, race.dy)
      if not veh then return false, 'his car could not be made' end
      race.id, race.made = veh:getID(), true
      race.his.length, race.his.width = safely('measuring him', function() return veh:getInitialLength() end) or 4.6, safely('measuring him', function() return veh:getInitialWidth() end) or 1.9
      race.his.grip, race.ratio = 1, race.ratio or me.ratio or USUAL
      race.pilot = pilots.new('calm', random, 1) -- everybody hurries to get here
      startHim()
      note('%s comes in a %s %s, %.0f m away, %.0f m by road', race.name, c.model, tostring(c.config), sqrt((race.x - me.x) ^ 2 + (race.y - me.y) ^ 2), look.dist[node])
    end
    r:polish(90)
    race.track, race.way, race.state, race.noWay, race.since = r, r, race.state or {}, 0, race.bringFor
    pilots.reroute(race.pilot)
  end
  return true
end

-- Somebody named wants to race: he drives up to the player. Returns false and why when there is no way
local function comes(W, dt) -- once per order
  local st, p = race.state, race.pilot
  measure(W, dt)
  race.planIn = (race.planIn or 1) - dt
  if race.planIn <= 0 then
    race.planIn = 1.5
    local h, me = race.his, W.me
    local look = searchFrom(h.x, h.y, h.z, h.dx, h.dy, 2600, h.speed * 0.65)
    if look then look:more() end
    local node = look and wayTo(look, me)
    local r = node and net:route((look:nodes(node)), nil, look.from)
    if r then
      r:polish(90)
      race.track, race.way, race.sMe, race.noWay = r, r, nil, 0
      pilots.reroute(p)
    else race.noWay = race.noWay + 1.5 end
  end
  local h, me = race.his, W.me
  race.hangsFor = h.speed < 1.5 and st.apart > BRING.near and (race.hangsFor or 0) + dt or 0
  if not race.again and (race.noWay > 4 or race.hangsFor > 4 or race.bringFor - race.since > 14) and st.apart > FAR_OFF and hidden(h.x, h.y, h.z) then -- the player drove off another way: he starts from somewhere else
    race.again, race.look, race.places, race.noWay, race.hangsFor = true, nil, 0, 0, 0
    return
  end
  if st.apart < BRING.near and (h.dx * me.dx + h.dy * me.dy > 0.4 or me.speed < 3) and h.speed < me.speed + 14 then
    note('%s is here after %.0f s, %.0f m away', race.name, race.bringFor, st.apart)
    say(race.name .. (me.speed < 3 and ' is here. Drive off when you are ready' or ' is here'), 'good')
    race.phase, race.time, race.planFor, race.look = 'plan', 0, 0, nil
    race.pilot = pilots.new(race.style, random, race.skill)
    p = race.pilot
  end
  driveHim(W, dt)
end

local function goodbye() -- the cars of earlier rivals
  for i = #leaving, 1, -1 do
    local id = leaving[i]
    local veh = getObjectByID(id)
    if not veh then table.remove(leaving, i)
    elseif o.traffic.reclaim and safely('sending a rival home', o.traffic.reclaim, id) then
      veh:delete()
      table.remove(leaving, i)
    end
  end
end

local tickIn = 0
local function run(W, dt)
  race.time = race.time + dt
  local me = W.me
  race.vMe = me.speed
  local jumped = playerJumped(me) or race.reset
  race.reset = nil

  local c = race.challenge
  if race.phase == 'bring' then
    local ok, why = bring(W, dt)
    if not ok then return drop(race.name .. ' cannot come', why) end
    if not race.id then return end
  end

  if race.phase == 'plan' then
    race.planFor = race.planFor + dt
    if not race.look then -- where he is by now: he drives on meanwhile, in his own car or in the traffic
      if race.id then race.x, race.y, race.z, race.dx, race.dy, race.speed = race.his.x, race.his.y, race.his.z, race.his.dx, race.his.dy, race.his.speed
      else for _, c in ipairs(W.cars or {}) do if c.key == race.key then race.x, race.y, race.z, race.dx, race.dy, race.speed = c.x, c.y, c.z, c.dx, c.dy, c.speed break end end end
    end
    local no
    if not race.look then
      race.lookIn = (race.lookIn or 0) - dt
      if race.lookIn <= 0 then
        race.lookIn = 0.5
        race.look = searchFrom(race.x, race.y, race.z, race.dx, race.dy, FAR, race.speed)
      end
      no = not race.look and 'he is on no road'
    end
    if race.look and race.look:more(POPS) then
      if race.dared and not race.asked and not c then -- he only wants to know: the easy road ahead will do
        local node = race.look:ahead(2500)
        local r = node and net:route((race.look:nodes(node)), nil, race.look.from)
        if not r or r.length < 700 then return clean(nil, 'he does not ask, the road ahead is too short') end
        if not takeCar() then return clean(nil, 'he does not ask, there is no car for him') end
        r:polish(90)
        race.track, race.way, race.phase, race.time, race.asked, race.speed0 = r, r, 'dare', 0, true, me.speed
        race.state = {}
        command(race.id, 'if beamforspeed_racer then beamforspeed_racer.flash(3) end')
      else
        local ok, why = race.planned, nil
        if not ok then ok, why = plan(W) race.planned = ok end
        if not ok then -- a bit further on it may look better
          race.look, race.lookIn, no = nil, 1, why
        elseif takeCar() then
          race.state = race.state or {}
          pilots.reroute(race.pilot)
          race.speed0 = me.speed
          race.phase, race.count, race.held, race.away, race.stands = 'count', rules.KINDS[race.kind].start or rules.COUNT, 0, 0, 0
          race.pass = race.kind == 'catch'
          makeRules(W)
          command(race.id, 'if beamforspeed_racer then beamforspeed_racer.flash(2,true) end')
          if race.kind == 'tail' then command(race.id, 'if beamforspeed_racer then beamforspeed_racer.dry() end') end -- who asked himself got his car before the race was known
          note('%s, %s, %.0f m of road, he drives %s', race.kind, race.ahead and 'player in front' or 'he is in front', race.track.goalS or race.track.length, tostring(race.id))
        else
          no, race.noCar = 'there is no car for him', (race.noCar or 0) + dt
          if race.noCar > NO_CAR and not c then
            follow.no, follow.noTill = race.key, time + 30
            return drop('He cannot race right now', no)
          end
        end
      end
    end
    race.no = no or race.no
    if race.phase == 'plan' then
      if race.planFor > (c and 60 or race.planned and TAKES or ROADS) then return drop(race.no == 'there is no car for him' and 'He cannot race right now' or 'No road for a race here', race.no or 'the way was not found in time') end
      if not race.id and race.planFor > TAKES then return drop('He cannot race right now', 'the traffic did not give his car') end
    end
    if not race.id then return end
  end

  if not lookAtHim() then
    race.blind = (race.blind or 0) + dt
    if race.blind < 1 then return end -- a car that was asleep needs a moment until the game lists it
    if race.phase == 'race' then race.state.hisOut = 'He is gone' rules.update(race.rules, race.state, 0) return finish(W) end
    race.id = nil
    say('He is gone', 'info')
    return clean(nil, 'his car is gone')
  end
  race.blind = 0
  if race.phase ~= 'after' and race.phase ~= 'race' and W.chase and W.chase.caught then return drop('No race, the police have you', 'caught') end

  race.track:polish(8)
  if race.way ~= race.track then race.way:polish(8) end

  tickIn = tickIn + dt
  local tick = tickIn >= TICK and tickIn or nil
  if not tick then
    if jumped and race.phase == 'race' then race.reset = true end
    return
  end
  tickIn = 0

  if race.phase == 'after' then
    race.cool = race.cool - tick
    if race.cool <= 0 then return clean(nil, 'the race is run') end
    race.state.gap = 0
    return driveHim(W, tick)
  end

  measure(W, tick)
  local st = race.state

  if race.phase == 'dare' then
    driveHim(W, tick)
    if st.apart > DROPPED * 0.5 or me.speed < 4 or race.time > DARE then return clean(nil, 'he asked and got no answer') end
    if W.chase and W.chase.on then return clean(nil, 'he asked, and then the police came') end
    race.flashIn = (race.flashIn or 2.5) - tick
    if race.flashIn <= 0 then race.flashIn = 2.5 command(race.id, 'if beamforspeed_racer then beamforspeed_racer.flash(2) end') end
    local how = race.answer
    if how then -- taken: the same as from the other side, only that his car is here already
      local h = race.his
      note('the player takes it, by %s', how)
      race.x, race.y, race.z, race.dx, race.dy, race.speed = h.x, h.y, h.z, h.dx, h.dy, h.speed
      race.look = searchFrom(h.x, h.y, h.z, h.dx, h.dy, FAR, h.speed)
      race.phase, race.time, race.planFor = 'plan', 0, 0
    end
    return
  end

  if race.phase == 'bring' then return comes(W, tick) end
  if race.phase == 'plan' then
    if c and race.way.length - (race.pilot.s or 0) < 150 then replan(W) end
    return driveHim(W, tick)
  end -- he waits beside the player while the road is looked over

  if race.phase == 'count' then
    -- honk, honk, hoooonk: his own horn, and the last one is the start. Once the first is out nothing holds it up any more
    local apart = race.stands > 0 or not race.pass and st.apart > TOGETHER and race.held < (c and 45 or HOLD) -- the start waits until they are together
    if apart and not race.honked and race.count - tick <= 2 * rules.BEAT then race.held = race.held + tick
    else race.count = race.count - tick end
    local number = max(1, ceil(race.count / rules.BEAT))
    if race.count > 0 and race.count <= 2 * rules.BEAT and number ~= race.honked then
      race.honked = number
      command(race.id, 'if beamforspeed_racer then beamforspeed_racer.honk(0.16) end')
    end
    driveHim(W, tick)
    race.away = st.apart > DROPPED + (race.pass and 150 or 0) and race.away + tick or 0
    race.stands = me.speed < STANDS and race.stands + tick or 0
    if race.away > (c and 60 or DROPPED_FOR) then return drop('You left him behind. No race', 'too far apart') end
    if race.stands > (c and 75 or STANDS_FOR) then return drop('You stopped. No race', 'the player stands') end
    if race.count <= 0 then go(W) end
    return
  end

  -- the race itself
  hisState(W, tick)
  watchHim(W, tick)
  moreRoad()
  race.planIn = (race.planIn or 0) - tick
  if race.planIn <= 0 then
    local chaseHim = not race.track.goalS and race.kind ~= 'tail' and not race.sMe and st.gap > 0 and st.apart < 260 -- the player turned off, and he saw it
    if chaseHim or race.pilot.lost > 3 then
      race.planIn = 2
      replan(W)
    end
  end
  safely('the finish line', gate.update, me.x, me.y)
  safely('the arrows on the road', wayline.update, race.track, race.sMe)
  driveHim(W, tick)
  report(W, tick)
  st.reset, st.busted = jumped or nil, race.busted or W.chase and W.chase.caught or nil
  st.car = me.id == race.car
  local how = rules.update(race.rules, st, tick)
  if st.check and not how then
    showGoal()
    say(race.rules.check > race.rules.checks and 'Last one. To the finish' or string.format('Checkpoint, %d to go', race.rules.checks - race.rules.check + 1), 'good')
  end
  race.crimeIn = race.crimeIn - tick
  if race.crimeIn <= 0 and not how then
    race.crimeIn = CRIME
    if o.crime then safely('the police', o.crime, 'racing', me.x, me.y, me.z) end
  end
  if how then finish(W) end
end

---------------------------------------------------------------------------------------------------
-- For life.lua
---------------------------------------------------------------------------------------------------

-- services: see INTERFACES.md, Round J. Returns false when the map has no roads
function M.start(services)
  if o then return true end
  local gp = map.getGraphpath()
  if not gp or not gp.graph or not services or not services.traffic then return false end
  o, random = services, services.random or math.random
  net = routes.new(gp.graph, gp.positions, gp.radius, (map.getRoadRules() or {}).rightHandDrive and -1 or 1)
  local spot = vec3()
  closest = function(x, y, z)
    spot:set(x, y, z or 0)
    return map.findClosestRoad(spot)
  end
  outcome, leaving = nil, {}
  race, last, result, nextAt, time, faults, before, follow = nil, nil, nil, 1, 0, {}, {}, {}
  asked, kept, lights, horn, holds = nil, nil, nil, false, nil
  if rawget(_G, logTag) == nil then rawset(_G, logTag, M) M.global = true end -- the rival's car reports to beamforspeed_races.onRacer
  return true
end

function M.stop()
  if not o then return end
  if race then
    say('The race is off', 'info')
    safely('the end', clean, nil, 'the mode ends')
  end
  safely('letting him go', keep, nil)
  for i = #leaving, 1, -1 do -- ours alone: nobody else would clean up after them
    local veh = getObjectByID(leaving[i])
    if veh then safely('taking the rival away', function() if o.traffic.reclaim then o.traffic.reclaim(leaving[i]) end veh:delete() end) end
    leaving[i] = nil
  end
  safely('the finish line', gate.remove)
  safely('the end of the recording', drives.stop)
  race, result, outcome, o, net = nil, nil, nil, nil, nil
  if M.global then rawset(_G, logTag, nil) M.global = nil end
end

local function quit(W) -- the player has held the key: it is over at once, and no page about it
  holds = nil
  if race.phase ~= 'race' then return drop('Race called off', 'the player called it off') end
  race.rules.over, race.rules.why = 'lost', 'You quit the race'
  finish(W)
  result, race.cool = nil, 1
end

local function frame()
  if race then
    race.car = race.car or argW.me.id
    if argW.me.id ~= race.car and race.phase ~= 'race' and race.phase ~= 'after' then return drop('Another car, no race', 'the player changed cars') end
    local how = flashed()
    if race.phase == 'dare' then race.answer = race.answer or asked or how end
    if race.phase == 'after' and not race.challenge and (asked or how) then -- once more
      asked, askedFor = asked or how, 1.5
      return clean(0, 'the player asks for another one')
    end
    asked = nil
    if holds then
      holds = holds + argDt
      if holds >= QUIT then return quit(argW) end
    end
    run(argW, argDt)
  else
    playerJumped(argW.me)
    watch(argW, argDt)
  end
  if race then keep(race.key) end
end

local goneIn = 1
function M.update(W, dt)
  if not o or not W or not dt or dt <= 0 then return end
  time = time + dt
  safely('writing down the drive', drives.update, W, race, dt)
  goneIn = goneIn - dt
  if goneIn <= 0 then goneIn = 1 if #leaving > 0 then goodbye() end end
  if not W.me or not W.me.id or not W.me.x then -- on foot
    if race and race.phase == 'race' then
      race.rules.over, race.rules.why = 'lost', 'You left your car'
      safely('the end', finish, W)
    elseif race and race.phase ~= 'after' then safely('the end', drop, 'No race on foot', 'the player left the car') end
    if race and race.phase == 'after' then safely('the end', clean, nil, 'the player left the car') end
    follow.near = nil
    safely('letting him go', keep, race and race.key or nil)
    W.race = race and race.key or nil
    return
  end
  argW, argDt = W, dt
  local ok, err = xpcall(frame, debug.traceback)
  if not ok then -- better no race than one that hangs
    trouble('the race', err)
    if race then
      say('The race is off', 'info')
      safely('the end', clean, nil, 'an error, see above')
      race = nil
    end
  end
  W.race = kept -- the rival, or the racer who may be asked: the traffic leaves him alone
end

local function keys() -- what the player has set
  keyIn = keyIn - 1
  if keyIn > 0 then return end
  keyIn = 120
  local function name(action, else_)
    local ok, n = pcall(function() return core_input_bindings.getControlForAction(action) end)
    return tostring(ok and n or else_):upper()
  end
  keyName, kindKey = name('beamforspeed_action', 't'), name('beamforspeed_nextPower', 'u')
end

-- hud.race and hud.prompt as in INTERFACES.md. Both tables are the same ones every time
function M.fields(hud)
  hud.race = nil
  if not o then return end
  if not race then
    if follow.near and M.interested() then -- not to everybody who drives past
      keys()
      if not cards.sees(follow.key) then -- the card above his car says it, as long as it is in the picture
        prompt.text, prompt.key, prompt.part = '{key}, horn or headlights: race him' .. (want and ' (' .. rules.KINDS[want].title:lower() .. ')' or ''), keyName, nil
        hud.prompt = prompt
      end
    end
    return
  end
  keys()
  if race.phase == 'dare' then
    prompt.text, prompt.key, prompt.part = '{key}, horn or headlights: he wants to race', keyName, clamp(1 - race.time / DARE, 0, 1)
    hud.prompt = prompt
    return
  end
  if race.phase == 'bring' then
    prompt.text, prompt.key, prompt.part = race.name .. ' is on the way', nil, nil
    hud.prompt = prompt
    return
  end
  if race.phase == 'plan' then
    prompt.text, prompt.key, prompt.part = race.challenge and 'Stay near ' .. race.name or 'He is in. Stay near him', nil, nil
    if not race.dared or race.asked then hud.prompt = prompt end
    return
  end
  if not race.rules or race.phase == 'after' then return end
  local r, f = race.rules, field
  leave.key, leave.part = keyName, holds and clamp(holds / QUIT, 0, 1) or 0
  f.quit = leave
  f.kind, f.title, f.prize, f.of, f.countdown, f.gap, f.place, f.left, f.leftText, f.waits = r.kind, r.title, r.prize, 2, nil, nil, nil, nil, nil, nil
  if race.phase == 'count' then
    f.text, f.part = race.pass and named('Let him go first, then catch him') or r.text, 0
    f.countdown, f.waits = race.honked or nil, true -- a number for every honk
    if race.pass and not race.honked then f.leftText = string.format('%d s', ceil(race.count)) elseif r.metres then f.left, f.leftText = r.metres, string.format('%.1f km', r.metres / 1000) end
    prompt.text, prompt.key, prompt.part = race.stands > 0 and race.challenge and 'Drive off, then it starts' or race.held > 0 and ((race.state.gap or 0) > 0 and 'Let him catch up' or 'Get closer to him') or 'Race him for ' .. wallet.text(r.prize), nil, nil
    prompt.text = named(prompt.text)
    if not race.pass then hud.prompt = prompt end
  else
    local st = race.state
    f.text, f.left, f.leftText = rules.line(r)
    f.text = named(f.text)
    f.part, f.place = r.part or 0, r.place
    local gap = st.gap or 0
    f.gap = clamp(floor(gap / max(8, gap > 0 and st.hisSpeed or st.speed) * 10 + 0.5) / 10, -99, 99)
    if not f.left and st.me then
      f.left = max(0, race.target and race.checks and race.checks[r.check] and race.sMe and race.target.s - race.sMe or st.me)
      f.leftText = f.left >= 1000 and string.format('%.1f km', f.left / 1000) or string.format('%d m', floor(f.left / 10) * 10)
    end
  end
  hud.race = f
end

-- places for the circle: adds {kind = 'race', x, y, name} for the next checkpoint or the finish, and for the rival. Returns the new length
local rival, target = {kind = 'race', name = 'Rival'}, {kind = 'race'}
function M.marks(out)
  local n = #out
  if race and race.id and race.his.x and race.phase ~= 'after' then
    rival.x, rival.y, rival.name = race.his.x, race.his.y, race.challenge and race.name or 'Rival'
    n = n + 1
    out[n] = rival
    if race.target then
      target.x, target.y, target.name = race.target.x, race.target.y, race.target.name
      n = n + 1
      out[n] = target
    end
  end
  return n
end

-- the road of the race, where the player is on it and where it ends
function M.road()
  if not race or race.phase == 'after' or not race.track or not race.track.nodes then return end
  local stop = race.track.goalS or race.checks and race.checks[#race.checks]
  if stop then return race.track, race.sMe, stop end
end
function M.isRunning() return race ~= nil and race.phase ~= 'after' end
function M.rival() return race and race.id or nil end -- his car: nobody else may take it, move it or remove it
function M.onBusted() if race and race.phase == 'race' then race.busted = true elseif race and race.phase ~= 'after' then safely('the end', drop, 'No race, the police have you', 'busted') end end
function M.onVehicleResetted(id) if race and id == race.car then race.reset = true end end

-- The result of the last race for the page 'BeamForSpeedResult', once, or nil. during = true: it ended in the middle of a chase, no page then
function M.result()
  local r = result
  result = nil
  return r
end

-- A named rival. c = {id, name, model, config, paint (optional), kind = any of raceRules.KINDS but outrun, skill = 0..1, style = 'clean' or 'wild', prize = $ shown, not paid}
-- His car appears out of sight, he drives up to the player, and then it is a race like any other. Returns true, or false and why.
-- How it ended: M.outcome()
function M.challenge(c)
  local me = argW and argW.me
  if not o or not me or not me.id or not me.x then return false, 'Nobody can race here' end
  if type(c) ~= 'table' or not c.model then return false, 'Nobody can race here' end
  if race then return false, 'You are in a race already' end
  if argW.chase and argW.chase.on then return false, 'Not with the police behind you' end
  if not o.traffic.spot or not o.traffic.giveBack then return false, 'Nobody can race here' end
  if busy('race') == false then return false, 'Finish what you are doing first' end
  race = {phase = 'bring', challenge = c, key = 'rival ' .. tostring(c.id), name = c.name or 'Your rival', style = c.style == 'wild' and 'wild' or 'calm', skill = clamp(tonumber(c.skill) or 0.6, 0, 1), his = {}, busy = true, time = 0, vMe = me.speed, planFor = 0,
    car = me.id}
  outcome = nil
  note('%s is called: %s %s, skill %.2f, %s, %s for $%s', race.name, tostring(c.model), tostring(c.config), race.skill, race.style, tostring(c.kind), tostring(c.prize))
  return true
end

-- How the last race ended, once: {id = of the challenge, nil for a racer of the street, how = 'won', 'lost' or 'off'}. Races that never started count only for a challenge
function M.outcome()
  local r = outcome
  outcome = nil
  return r
end

-- the action key was tapped and nothing else needed it. true = it was for a racer
function M.action()
  if not o then return false end
  if race then
    if race.phase == 'dare' then asked = 'key' return true end
    if race.phase == 'after' and not race.challenge then asked = 'key' return true end
    return race.phase == 'plan' or race.phase == 'count'
  end
  if not follow.near then return false end
  asked = 'key'
  return true
end

-- the player's headlights, sent by his car while a racer is near
function M.onLights(id, state)
  if not argW or not argW.me or argW.me.id ~= id then return end
  if lights and lights.id == id and lights.state ~= state then lights.changed = true end
  lights = lights or {}
  lights.id, lights.state = id, state
end

-- the answer of the player's car: hp and kg
function M.onStrength(id, power, weight)
  local me = argW and argW.me
  if not me or me.id ~= id or me.ratio or not power or not weight or power <= 0 or weight <= 0 then return end
  me.ratio, me.weight = power / weight * 1000, weight
  note('the player has %.0f hp and %.0f kg, %.0f hp/t', power, weight, me.ratio)
end

-- sent by racer.lua in the rival's car
function M.onRacer(id, ratio, grip, broken, learned, locks, spins, gas, brakes, gear, revs)
  if not race or race.id ~= id then return end
  race.grip, race.learned, race.locks, race.spins = grip, learned, max(locks or 0, (race.locks or 0) * 0.9), max(spins or 0, (race.spins or 0) * 0.9)
  race.broken, race.drags = (broken or 0) % 100 >= 1, (broken or 0) >= 100
  race.gas, race.brakes, race.gear, race.revs = gas, brakes, gear, revs -- for the recorder
  if ratio and ratio > 0 and not race.known then
    race.known, race.ratio = true, ratio
    if race.phase == 'count' and argW and argW.me then safely('the rules', makeRules, argW) end
  end
end

-- the action key goes down or comes up. In a race it is held to end it; true: it was for that
function M.hold(down)
  if not down then
    local was = holds
    holds = nil
    return was ~= nil
  end
  if not o or not race or race.phase == 'after' or race.phase == 'dare' then return false end
  holds = 0
  return true
end

-- the key for the next power, which nobody needs while he looks at a racer: the next kind of race. true = it was for that
function M.nextKind()
  if not o or race and race.phase ~= 'dare' and race.phase ~= 'after' or not race and not follow.near then return false end
  local n = 0
  for i, k in ipairs(rules.ORDER) do if k == want then n = i end end
  want = rules.ORDER[n + 1] -- behind the last one: any
  return true
end

-- The panel beside his car (carcard.lua): only once the player shows interest in him, or when he himself asks. It is gone with the first number of the countdown
local his, interest, mine = {}, {}, {}
local function towards(W, c) -- m between the two, m/s between their speeds, and whether they go about the same way
  local me = W.me
  local dx, dy = c.x - me.x, c.y - me.y
  return sqrt(dx * dx + dy * dy), (c.speed or 0) - (me.speed or 0), (c.dx or 0) * (me.dx or 0) + (c.dy or 0) * (me.dy or 0) > 0.5
end

-- the key of the racer the player shows interest in, or false. For whoever says something about it (the key at the bottom of the screen)
function M.interested() return interest.on and interest.key or false end

function M.draw(dtReal)
  local W, card = argW, nil
  if race then safely('the arrows on the road', wayline.draw) end
  local ready = o and W and W.me and W.me.id and W.me.x and not (W.chase and W.chase.on)
  local near = ready and not race and follow.near and follow.car or nil
  local key = near and (follow.key or near.key) or nil -- after a race he is a car of the traffic again: the key is new, or not there yet
  if key ~= nil and near.x then cards.interest(interest, dtReal, key, towards(W, near)) else cards.interest(interest, dtReal, nil) end
  if ready then
    safely('the band on the road', gate.draw)
    if race and race.phase == 'race' and race.target then safely('the column of light', column, race.target) end
    local c, ratio, phase
    if race then
      phase = race.phase
      if (phase == 'dare' or phase == 'plan') and race.his.x and race.key ~= nil then c, key, ratio = race.his, race.key, race.ratio end
      if c and towards(W, c) > cards.GOES.far then c = nil end
    elseif interest.on then c, phase = near, 'near' end
    if c then
      if his.key ~= key or his.with ~= W.me.ratio then -- worked out once for each of them
        local info = race and {style = race.style} or styleOf(c)
        his.key, his.with = key, W.me.ratio
        ratio = ratio or matched(info.ratio, W.me.ratio, force(key, info.style))
        his.title, his.tag = race and race.name or carName(info, c), info.style == 'wild' and 'Reckless' or 'Calm'
        his.stats = cards.stats(ratio, cards.weight(info.folder, info.config))
      end
      if W.me.ratio and (mine.ratio ~= W.me.ratio or mine.weight ~= W.me.weight) then mine.ratio, mine.weight, mine.stats = W.me.ratio, W.me.weight, cards.stats(W.me.ratio, W.me.weight) end
      his.mine = W.me.ratio and mine.stats or nil
      his.id, his.x, his.y, his.z = race and race.id or c.id, c.x, c.y, c.z
      local asks = phase == 'near' or phase == 'dare'
      his.goKey, his.kindKey, his.dare = asks and keyName or nil, asks and kindKey or nil, phase == 'dare' or nil
      his.go = phase == 'near' and 'Race him' or phase == 'dare' and 'Accept' or 'He is in'
      his.kind = asks and (want and rules.KINDS[want].title or 'Any race') or race and race.kind and rules.KINDS[race.kind].title or nil
      card = his
    end
  end
  cards.set(card)
end

function M.info()
  return {phase = race and race.phase or 'none', kind = race and race.kind, want = want, why = race and race.pilot and race.pilot.why, rules = race and race.rules, his = race and race.his, track = race and race.track, way = race and race.way, state = race and race.state, pilot = race and race.pilot, last = last}
end

return M
