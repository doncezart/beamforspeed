-- How the civilians drive. One mind for all of them, whether what you see is a real car or a copy without physics.
-- Plain maths and no game calls.
-- A driver: e, s = the piece of road and how far along it, lat = metres right of its middle, v, plan = the next pieces, kind = its
-- character, mode = what it is doing:
--   drive, aside (lets the player through), pull (lets the police through), stop (saw a crash), wreck, block (in the player's way on
--   purpose), guard (in the way of a police car on purpose), wait (it has arrived), park (somebody who stands there for a reason)
-- role = what it is: civil, patrol, racer, actor. wild: drives far too fast and overtakes. route, goal, boost, urgent: see M.goTo in traffic.lua
-- Only the drivers around the player are in self.drivers. Those far away only move along the roads: see trafficcrowd.lua
-- A thing: everything else on the road (the player, police cars, parked cars, wrecks): x, y, z, dx, dy, speed, length, width, kind

local roads = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
local order = require('/lua/ge/extensions/beamforspeed/lib/trafficjunction')
if jit then jit.off(true, true) end -- a steady cost: this much branching makes the compiler start over and over (measured: 0.4 ms per frame like this, 2 ms with it)
local M = {}

local sqrt, abs, min, max, floor = math.sqrt, math.abs, math.min, math.max, math.floor
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

M.SHARES = {{'calm', 0.45}, {'nervous', 0.43}, {'helper', 0.06}, {'fan', 0.06}}
local RACE, THROUGH = 5.8, 22 -- s before a racer is there the first of them move over for him, and m from which on it no longer matters on which side he is just now: he comes through the middle
local LATE = 0.15      -- share of those who notice the player too late
local HELP_AFTER = 45  -- s of a chase until helpers dare to (or heat 3)
local HELP_REST = 22   -- s between two of them
local FAST = 30        -- m/s: from here on the roads ahead of the player are kept passable
local BACK = 2.2       -- m/s: how fast somebody reverses who has to give way
local BACK_MOST, BACK_TIME = 8, 6 -- m and s of that at most
local OFF = 5.5         -- m beside the road somebody who turns round may use when he reverses, if it is flat and empty there
local LEG, SPACE = 15, 9.5 -- m he reverses at a stretch at most; and m round the place where somebody turns that everybody else leaves free
M.PASS = 3.2           -- m: a car always leaves at least this much road free for the player when it gets in the way on purpose

-- Stop and stay. Never with the brake pedal alone: in the arcade gearbox the brake pedal of a car that stands (or rolls back, or slides with
-- locked wheels) is the gas pedal in reverse. That was the car that "put it in reverse and started slamming". So the pedal only while the wheels
-- turn forwards, like the game's own ai.lua (smoothShiftLogicAV), then the parking brake. Has to be said again every tenth of a second
local HALT = 'if ai.mode ~= "disabled" then ai.setMode("disabled") end local a = electrics.values.smoothShiftLogicAV or 0 input.event("throttle", a < -2 and 0.4 or 0, "FILTER_AI", nil, nil, nil, "ai") input.event("brake", a > 4 and %.2f or 0, "FILTER_AI", nil, nil, nil, "ai") input.event("parkingbrake", a < 6 and 1 or 0, "FILTER_AI", nil, nil, nil, "ai")'
function M.halt(how) return string.format(HALT, how) end

local Mind = {}
Mind.__index = Mind

-- o.random, o.side (1 = drives on the right, -1 = left), o.light(node1, node2) = 'stop', 'slow' or nil: the traffic light at the end of a piece
function M.new(net, o)
  return setmetatable({net = net, random = o.random or math.random, side = o.side or 1, light = o.light, room = o.room, turners = {}, drivers = {}, things = {},
    lists = {}, used = {}, wrecks = {}, gates = {}, arrived = {}, loud = {}, frame = 0, time = 0, chaseTime = 0, lastHelp = -100, count = 0, locateIn = 0, fairIn = 0}, Mind)
end

---------------------------------------------------------------------------------------------------
-- Drivers come and go
---------------------------------------------------------------------------------------------------

local function between(random, lo, hi) return lo + (hi - lo) * random() end

function Mind:longer(d) -- one more piece
  local plan, f = d.plan, nil
  if d.route then
    f = d.route[d.ri]
    if f then d.ri = d.ri + 1 end
  else f = roads.onward(plan[#plan] or d.e, self.random) end
  plan[#plan + 1] = f
  return f
end

function Mind:plan(d)
  local plan, far = d.plan, 0
  for i = 1, #plan do far = far + plan[i].len end
  while #plan < 4 or far < 60 and #plan < 10 do -- pieces at a junction can be very short: it has to know its way out
    local f = self:longer(d)
    if not f then break end
    far = far + f.len
  end
end

local function clear(list) for i = #list, 1, -1 do list[i] = nil end end

-- somebody who is not on the road yet: enter() puts them there. role: nil = civil. wild: only for racers
function Mind:make(e, s, lane, v, size, kind, role, wild)
  local r = self.random
  if role and role ~= 'civil' then kind = kind or 'calm' end
  if not kind then
    local dice, sum = r(), 0
    for _, share in ipairs(M.SHARES) do
      sum = sum + share[2]
      if dice <= sum then kind = share[1] break end
    end
    kind = kind or 'calm'
  end
  self.count = self.count + 1
  local nervous = kind == 'nervous'
  local d = {n = self.count, kind = kind, e = e, s = s, lane = lane, v = v, a = 0, plan = {}, odo = 0, mode = 'drive', till = 0,
    length = size.length, width = size.width, nextThink = r() * 0.1, since = 0,
    pace = between(r, 0.82, 1.08), time = nervous and between(r, 1.5, 2) or between(r, 1, 1.6), gap = between(r, 2, 3.5),
    notice = nervous and between(r, 2, 3) or between(r, 2.4, 4), react = between(r, 0.3, 0.8), wobble = between(r, -0.2, 0.2)}
  if kind == 'fan' or kind == 'helper' then d.notice, d.react = 5, 0.3 end -- they look out for the chase
  d.role = role or 'civil'
  if role == 'patrol' then d.pace = between(r, 0.88, 1) -- they keep to the law
  elseif role == 'racer' then
    d.wild = wild and true or nil
    if wild then d.pace, d.time, d.gap, d.push = between(r, 1.4, 1.9), between(r, 0.6, 0.9), 2, 3.2 else d.pace = between(r, 0.95, 1.12) end
  end
  d.lat = roads.lane(e, s, lane) + d.wobble
  d.latWant = d.lat
  self:plan(d)
  return d
end

-- onto the road around the player
function Mind:enter(d)
  self.drivers[#self.drivers + 1] = d
  d.at, d.gone, d.owed, d.nextThink = #self.drivers, nil, 0, self.random() * 0.1
end

-- One line for the log: who was stuck, where, why and what helped. self.say is given by traffic.lua
function Mind:tell(d, what)
  if self.say then self.say(d, what) end
end

function Mind:add(...)
  local d = self:make(...)
  self:enter(d)
  return d
end

-- the same driver somewhere else, as if nothing had happened
function Mind:refresh(d, e, s, lane)
  d.e, d.s, d.lane, d.prev, d.hold, d.asks = e, s, lane, nil, nil, nil
  d.lat = roads.lane(e, s, lane) + d.wobble
  d.latWant, d.offLat, d.a, d.mode, d.till = d.lat, 0, 0, 'drive', 0
  d.closeAt = 0
  d.v = e.limit * min(1, d.pace) * 0.9
  d.slow, d.side, d.round, d.stuck, d.done, d.lost, d.honk, d.smoked, d.ease, d.saw, d.heard, d.hazard = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, false
  d.hug, d.roundAt, d.swing, d.shutAt, d.no, d.pins, d.turnWay, d.shaken, d.halted, d.toldAt, d.goes, d.reroute = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
  d.backing, d.backTill, d.noBack, d.patient, d.faced, d.stood, d.hopeless = nil, nil, nil, nil, nil, nil, nil
  d.route, d.ri, d.goal, d.seek, d.boost, d.urgent, d.rush, d.drunk, d.siren = nil, nil, nil, nil, nil, nil, nil, nil, nil
  d.rounds = nil
  d.arc, d.may, d.latV, d.yaw, d.skirts, d.skirtTo, d.skirtLat = nil, nil, nil, nil, nil, nil, nil
  clear(d.plan)
  self:plan(d)
  d.x, d.y, d.z, d.hx, d.hy = roads.pose(nil, e, d.plan[1], s, d.lat)
end

-- The way there: list = the pieces after `from` (see trafficroute.lua), goal = {e, s}. false = it has driven past `from` by now
function Mind:follow(d, from, list, goal)
  local plan, keep = d.plan, nil
  if d.e == from then keep = 0 end
  for i = 1, #plan do if not keep and plan[i] == from then keep = i end end
  if not keep then return false end
  if keep == 0 and plan[1] and plan[1] ~= list[1] and d.e.len - d.s < roads.corner(d.e, plan[1]).cut + 3 then return false end -- it is turning already
  for i = #plan, keep + 1, -1 do plan[i] = nil end
  if d.arc and not d.arc.on then d.arc = nil end
  d.route, d.ri, d.goal, d.done = list, 1, goal, nil
  if goal.e == d.e then goal.s = max(goal.s, min(d.s + 12, d.e.len)) end
  self:plan(d)
  return true
end

local leaveJunction = order.leave

function Mind:remove(d)
  leaveJunction(d)
  order.forget(d)
  d.arc = nil
  local D, i = self.drivers, d.at
  if i and D[i] == d then
    D[i] = D[#D]
    D[i].at = i
    D[#D] = nil
  end
  d.at, d.gone = nil, true
end

---------------------------------------------------------------------------------------------------
-- Who is where
---------------------------------------------------------------------------------------------------

local function enter(self, e, o)
  local list = self.lists[e]
  if not list then list = {} self.lists[e] = list end
  if #list == 0 then self.used[#self.used + 1] = list end
  list[#list + 1] = o
end

local function mirror(o, e) -- the same car as somebody sees it who comes the other way
  local r = o.mirror
  if not r then r = {} o.mirror = r end
  r.s, r.lat, r.v, r.length, r.width, r.of, r.kind = e.len - o.s, -o.lat, -o.v, o.length, o.width, o, o.kind
  return r
end

local function locate(self, t)
  local net = self.net
  local e, s, lat = net:closest(t.x, t.y, t.z, t.dx, t.dy, 2)
  if not e and t.speed < 4 then -- it stands in the road some other way round
    e, s, lat = net:closest(t.x, t.y, t.z, -t.dx, -t.dy, 2)
    if not e then e, s, lat = net:closest(t.x, t.y, t.z, -t.dy, t.dx, 2) end
    if not e then e, s, lat = net:closest(t.x, t.y, t.z, t.dy, -t.dx, 2) end
  end
  t.e, t.s, t.lat = e, s, lat
  if not e then return end
  local along = t.dx * e.dx + t.dy * e.dy
  local across = sqrt(max(0, 1 - along * along))
  t.v = t.speed * along
  t.span = abs(along) * t.wide + across * t.long
  t.length, t.width = abs(along) * t.long + across * t.wide, t.span
end

local function stays(self, t) -- since when does it stand? Somebody who has just stopped may drive on
  if t.speed > 0.7 then t.standsAt = nil elseif not t.standsAt then t.standsAt = self.time end
end

local function lookAround(self)
  local used = self.used
  for i = 1, #used do
    local list = used[i]
    for k = #list, 1, -1 do list[k] = nil end
    used[i] = nil
  end
  local w, n = self.wrecks, 0
  for _, d in ipairs(self.drivers) do
    if d.mode == 'wreck' and d.x then n = n + 1 w[n] = d end
    if not d.unseen then enter(self, d.e, d) end
    if not d.unseen and d.e.back and d.lat * self.side < d.width / 2 + 2.2 then enter(self, d.e.back, mirror(d, d.e)) end
  end
  for i = n + 1, #w do w[i] = nil end
  for i = 1, #self.things do
    local t = self.things[i]
    if t.e then
      enter(self, t.e, t)
      if t.e.back then enter(self, t.e.back, mirror(t, t.e)) end
    end
  end
end

-- Whoever is in the way ahead: metres to it, how fast it goes our way, and who. lat, lat2: the strip of road looked at.
-- from: only those whose middle is further away than that
local function leader(self, d, far, lat, lat2, from, less)
  from = from or 0
  local best, bestV, who
  local avoid, skip = d.arc and d.arc.avoid, d.skirts
  local e, base = d.e, -d.s
  local side = d.width / 2 + 0.35 - (less or 0)
  local lo, hi = min(lat, lat2 or lat) - side, max(lat, lat2 or lat) + side
  for i = 0, #d.plan do
    if i > 0 then e = d.plan[i] end
    local list = self.lists[e]
    if list then
      for k = 1, #list do
        local o = list[k]
        if o ~= d and o.of ~= d and not (avoid and avoid[o.of or o] and abs(o.v) < 0.7) and (o.of or o) ~= skip then
          local middle = base + o.s
          if middle > from and o.lat + o.width / 2 > lo and o.lat - o.width / 2 < hi then
            local gap = middle - (d.length + o.length) / 2
            if gap < far and (not best or gap < best) then best, bestV, who = gap, o.v, o end
          end
        end
      end
    end
    if best then break end
    base = base + e.len
    if base > far then break end
  end
  return best, bestV, who
end

-- is there room beside, to move over to lat?
local function free(self, d, lat)
  local list = self.lists[d.e]
  local lo, hi = min(d.lat, lat) - d.width / 2 - 0.2, max(d.lat, lat) + d.width / 2 + 0.2
  for k = 1, #(list or '') do
    local o = list[k]
    if o ~= d and o.of ~= d and abs(o.s - d.s) < (o.length + d.length) / 2 + 2 + (o.s > d.s and max(0, d.v - o.v) * 0.8 or o.n and max(0, o.v - d.v) * 1.5 or 0) -- also one of us, fast from behind
      and o.lat + o.width / 2 > lo and o.lat - o.width / 2 < hi
      and not (o.of and o.s - d.s > (o.length + d.length) / 2 + 0.4 and (lat - d.lat) * (o.lat - d.lat) < 0 and abs(o.lat - d.lat) > 0.6) -- he faces us: away from him is always right
      and (o.s > d.s or abs(o.lat - d.lat) > (o.width + d.width) / 2 - 0.3) then return false, o end -- whoever is right behind does not mind
  end
  return true
end

-- the line of the lane goes over to where somebody is right beside us, as where two lanes become one: only as far as there is room
local function squeeze(self, d, want)
  local list, way = self.lists[d.e], want > d.lat and 1 or -1
  for k = 1, #(list or '') do
    local o = list[k]
    if o ~= d and o.of ~= d and (o.lat - d.lat) * way > 0 and abs(o.s - d.s) < (o.length + d.length) / 2 + 0.5 then
      local most = o.lat - way * ((o.width + d.width) / 2 + 0.15)
      if (want - most) * way > 0 then want = (most - d.lat) * way > 0 and most or d.lat end
    end
  end
  return want
end

-- as far to the side as this car can go: the outer edge, on a wide one-way road for the inner lane the other one
local function edge(self, d)
  local e, side = d.e, self.side
  local out = max(0, roads.half(e, d.s) - d.width / 2 - 0.15)
  if not e.two and #e.lanes > 1 and d.lane == #e.lanes then return -side * out end
  return side * out
end

local function hazards(d, on) d.hazard = on end

---------------------------------------------------------------------------------------------------
-- Junctions
---------------------------------------------------------------------------------------------------

-- how far it may go before it has to stop for a junction or a light, or nil. Who may go in when: trafficjunction.lua
local function junction(self, d)
  if d.hold and d.odo > d.holdEnd then leaveJunction(d) end
  local reach = d.v * d.v / 4 + 14
  local sees = d.sees -- where it had to stop when it looked last. Reach gets less as it slows down: without this it forgot the junction, sped up, saw it again, braked...
  d.sees = nil
  local e, base = d.e, d.e.len - d.s
  for i = 1, #d.plan do
    local node, onto = e.b, d.plan[i]
    if base > reach and not (sees and d.odo + base < sees) and not (base < 30 and node.place and order.blocked(self, node.place)) then break end
    local line = base - max(node.r, 2.5) - 1.5 - d.length / 2
    if line > -1 and self.light and not d.wild and not d.urgent then
      local light = self.light(e.a.id, node.id)
      if light == 'stop' or light == 'slow' and line > d.v * d.v / 6 then d.why, d.whom, d.may, d.sees = 'light', nil, nil, d.odo + base + 1 return max(0, line) end
    end
    if node.place and node.place ~= d.hold then
      local isIn = line < -2 or i == 1 and e.a.place == node.place
      if e.setback then line = min(line, base - e.setback - d.length / 2) end -- others turn across the end of this road
      local stop = order.ask(self, d, e, i, base, line, isIn)
      if stop then d.sees = d.odo + base + 1 return stop end
    end
    e, base = onto, base + onto.len
  end
end

---------------------------------------------------------------------------------------------------
-- Reactions
---------------------------------------------------------------------------------------------------

local function mode(self, d, name, seconds)
  d.mode, d.till = name, self.time + seconds
end
local function stands(d) return d.mode == 'wait' or d.mode == 'park' end

local function back(self, d) -- everything as before
  mode(self, d, 'drive', 0)
  d.slow, d.side = nil, nil
  hazards(d, false)
end

-- What somebody makes of a fast car, thrown anew every time one comes: most drivers just carry on, some ease off, some move over a little, few do it early and all the way.
-- case: 1 = somebody who races the player (he counts on them), 2 = comes towards them on their own side, 3 = is about to run into them from behind, 4 = will pass beside them.
--   moves: goes to the side, much: how far (part of the way to the edge), swift: how quickly, m/s, look: s before he is there that they notice, wait: s until they do something,
--   eases: takes the foot off
local MOVES = {0.85, 0.75, 0.35, 0.12}
local function mood(self, d, case)
  local r = self.random
  if d.moodTill and self.time < d.moodTill and (d.moves or case >= d.moodFor) then d.moodTill = self.time + 6 return end -- one that got more serious than it looked: thought over again
  local chance = MOVES[case]
  if case > 1 then
    if d.kind == 'nervous' then chance = chance + 0.12 elseif d.kind == 'fan' or d.kind == 'helper' then chance = 0.8 end
  end
  d.moodFor, d.moodTill, d.saw = case, self.time + 6, nil
  d.moves = r() < chance
  d.much = case == 1 and between(r, 0.75, 1) or case == 2 and between(r, 0.6, 1) or between(r, 0.25, 0.95)
  d.swift = case == 2 and between(r, 1.4, 3.2) or case == 1 and between(r, 1.3, 2.6) or between(r, 0.7, 2.1)
  d.look = case == 1 and between(r, 3.6, RACE) or case == 2 and between(r, 1.6, 4.2) or between(r, 0.7, 3.4)
  d.wait = case == 1 and between(r, 0.2, 0.8) or between(r, 0.35, 1.2) + (r() < LATE and 1.1 or 0)
  d.eases = r() < (case == 2 and 0.85 or 0.3)
end

-- where the player will come past, in metres right of the middle as this driver counts
local function playerLine(d, me, rx, ry, along)
  if me.e and rx * rx + ry * ry > 900 then return along > 0 and me.lat or -me.lat end
  return (d.lat or 0) + rx * d.hy - ry * d.hx
end

local function makeRoom(self, d, me, rx, ry, along)
  if d.arc then return end -- right before a turn and in it: whoever starts it from the edge of the road cuts the corner, into the barrier there
  local lane, line = roads.lane(d.e, d.s, d.lane), playerLine(d, me, rx, ry, along)
  local want = lane + (edge(self, d) - lane) * (d.much or 1)
  local reach = (d.width + me.wide) / 2 + 0.3
  -- never across the line the player has chosen: then it is better to stay where it is
  if not (me.race and rx * rx + ry * ry > THROUGH * THROUGH) and (line - d.lat) * (want - d.lat) > 0 and abs(line - d.lat) > 0.8 and abs(want - d.lat) > abs(line - d.lat) - reach then return d.lat end
  return free(self, d, want) and want or d.lat
end

-- me: the player, or whoever races him (me.race): they make room for both
local function seesPlayer(self, d, me, S)
  local rx, ry = me.x - d.x, me.y - d.y
  local dist2 = rx * rx + ry * ry
  if dist2 > 250 * 250 or abs(me.z - d.z) > 8 then d.saw = nil return end
  local fast = me.race and me.speed > 12 or me.speed > 17 and (S.chase or me.speed > d.e.limit * 1.35)
  if not fast then d.saw = nil return end
  local fwd, side = rx * d.hx + ry * d.hy, rx * d.hy - ry * d.hx
  local along = me.dx * d.hx + me.dy * d.hy
  local closing, head = nil, false
  if fwd < 0 and along > 0.5 then
    closing = me.speed * along - d.v
    if me.race and fwd > -28 then closing = max(closing, 9) end -- a racer who sits right behind is noticed just as well
  elseif fwd > 0 and along < -0.5 then closing, head = d.v - me.speed * along, true end
  if d.role == 'patrol' and not head then d.saw = nil return end -- the police do not pull over for somebody who speeds: he stood at the edge of the road, and then the chase began
  if not closing or closing < 4 or abs(side) > 5 + abs(fwd) * 0.12 then
    if d.mode == 'aside' and fwd * (d.cameFrom or 0) < 0 and abs(fwd) > 10 then d.till = min(d.till, self.time + 0.8) end -- it is through
    d.saw = nil
    return
  end
  local time = abs(fwd) / closing
  if time > RACE then return end
  local line = playerLine(d, me, rx, ry, along)
  local threat = abs(line - d.lat) < (d.width + me.wide) / 2 + (head and 1.2 or 0.9)
  if d.mode ~= 'aside' then mood(self, d, me.race and 1 or threat and (head and 2 or 3) or 4) end
  if time > (d.look or RACE) then return end
  d.saw = d.saw or self.time + (d.wait or 0)
  if self.time < d.saw or d.mode == 'block' or d.mode == 'stop' or stands(d) then return end
  if not d.moves and not d.eases then return end -- did not see him, or does not care
  if d.mode ~= 'aside' then
    mode(self, d, 'aside', 5)
    d.cameFrom, d.startV = fwd, d.v
    if threat and head then
      d.slow, d.honk = d.kind == 'nervous' and 3 or 7, d.kind == 'nervous' and 1.6 or 0.8
    elseif threat then -- from behind: moving over helps, a full stop in front of it does not
      d.slow = d.v * (d.eases and (d.kind == 'nervous' and 0.6 or 0.8) or 1)
      if d.kind == 'nervous' and self.random() < 0.4 then d.honk = 0.6 end
    else
      d.slow = d.v * (d.eases and 0.85 or 1)
    end
    d.quick = d.swift
    if me.race and not head then d.slow = d.v end -- over to the side, at the speed they have
    if d.kind == 'fan' then d.honk = nil end
  end
  d.till = max(d.till, self.time + 1.2)
  d.side = d.moves and makeRoom(self, d, me, rx, ry, along) or nil
end

local function siren(d, near, x, y, z, dx, dy, speed) -- one is coming, from behind or from ahead: how far away?
  local rx, ry = x - d.x, y - d.y
  local dist = sqrt(rx * rx + ry * ry)
  if dist >= 130 or abs(z - d.z) >= 8 then return near end
  local fwd, along = rx * d.hx + ry * d.hy, dx * d.hx + dy * d.hy
  local comes = fwd < 6 and along > 0.4 or fwd > -6 and along < -0.4
  if comes and (speed > 5 or dist < 35) and (not near or dist < near) then return dist end
  return near
end

local function hearsPolice(self, d)
  local near
  for i = 1, #self.things do
    local t = self.things[i]
    if t.kind == 'cop' and t.siren then near = siren(d, near, t.x, t.y, t.z, t.dx, t.dy, t.speed) end
  end
  for i = 1, #self.loud do -- one of ours: a police car on its way to an accident
    local o = self.loud[i]
    if o ~= d and o.x then near = siren(d, near, o.x, o.y, o.z, o.hx, o.hy, o.v) end
  end
  if near and (d.mode == 'drive' or d.mode == 'pull') then
    if d.mode == 'drive' then
      if not d.heard then d.heard, d.much, d.stops = self.time + between(self.random, 0.3, 2), between(self.random, 0.6, 1), self.random() < 0.75 end
      if self.time < d.heard then return end
    end
    mode(self, d, 'pull', 2.2 + (d.n % 5) * 0.4) -- they do not all set off again together
    d.quick = 1.8
    local lane = roads.lane(d.e, d.s, d.lane)
    local want = lane + (edge(self, d) - lane) * (d.much or 1)
    d.side = free(self, d, want) and want or d.side or d.lat
    d.slow = near < 60 and not d.hold and (d.stops ~= false or near < 25) and 0 or min(d.e.limit * 0.6, 9) -- not in the middle of a junction
  elseif not near then
    d.heard = nil
  end
end

-- a few want to help: one at a time, the player sees it in time and always has a way past
local function wantsToHelp(self, d, me, S)
  if d.kind ~= 'helper' or d.mode ~= 'drive' and d.mode ~= 'aside' or not S.chase or not d.real then return end
  if self.chaseTime < HELP_AFTER and (S.heat or 0) < 3 then return end
  if self.time - self.lastHelp < HELP_REST or d.hold or d.e.len - d.s < 5 then return end
  local rx, ry = me.x - d.x, me.y - d.y
  local fwd, along = rx * d.hx + ry * d.hy, me.dx * d.hx + me.dy * d.hy
  local closing = me.speed - d.v
  if fwd > -60 or fwd < -190 or along < 0.8 or closing < 6 or -fwd / closing < 3 then return end
  if roads.half(d.e, d.s) * 2 - d.width - 0.3 < M.PASS or not me.e then return end
  local out = roads.half(d.e, d.s) - d.width / 2 - 0.15
  local lat = clamp(me.lat, -out, out)
  if abs(lat) < M.PASS / 2 then lat = lat < 0 and -out or out end -- to one side, never in the middle
  for _, o in ipairs(self.drivers) do -- with somebody beside or coming the other way it would be a wall
    if o ~= d and o.x and (o.x - d.x) ^ 2 + (o.y - d.y) ^ 2 < 150 * 150 and (o.hx * d.hx + o.hy * d.hy < -0.5 or (o.x - d.x) ^ 2 + (o.y - d.y) ^ 2 < 900) then return end
  end
  if not free(self, d, lat) then return end
  mode(self, d, 'block', 8)
  self.lastHelp = self.time
  d.side, d.quick, d.slow = lat, 1.6, max(8, me.speed * 0.45)
  hazards(d, true)
end

local function wantsToGuard(self, d, me, S)
  if d.kind ~= 'fan' or d.mode == 'guard' or d.mode == 'wreck' or not S.chase or not d.real or not me then return end
  if self.time - (self.lastGuard or -100) < HELP_REST or d.hold then return end
  if (me.x - d.x) * d.hx + (me.y - d.y) * d.hy < 15 then return end -- only once the player is past
  for i = 1, #self.things do
    local t = self.things[i]
    if t.kind == 'cop' and t.siren and t.e and t.speed > d.v + 3 then
      local fwd = (t.x - d.x) * d.hx + (t.y - d.y) * d.hy
      if fwd < -18 and fwd > -80 and t.dx * d.hx + t.dy * d.hy > 0.8 then
        local out = roads.half(d.e, d.s) - d.width / 2 - 0.15
        local lat = clamp(t.lat, -out, out)
        if free(self, d, lat) then
          mode(self, d, 'guard', 3.5)
          self.lastGuard = self.time
          d.side, d.quick, d.slow = lat, 2, max(9, d.v)
          return
        end
      end
    end
  end
end

function Mind:resumeDrive(d) back(self, d) end

-- a crash: whoever sees it stops and puts the hazard lights on. d is the car itself, if it was one of ours
function Mind:crash(x, y, z, d, bad)
  if d and stands(d) and not bad then hazards(d, true)
  elseif d and d.mode ~= 'wreck' then
    mode(self, d, bad and 'wreck' or 'stop', bad and 1e9 or 9)
    d.slow, d.side = 0, nil
    d.shaken = self.time + 35 -- then on, but slowly
    if bad then d.wreckAt = self.time leaveJunction(d) order.forget(d) d.arc = nil end -- from now on it is a thing in the way, nobody waits for it to drive on
    d.backing, d.backTill, d.backMost, d.turnWay, d.round, d.passing = nil, nil, nil, nil, nil, nil
    hazards(d, true)
  end
  for _, o in ipairs(self.drivers) do
    if o ~= d and o.x and not o.kept and (o.mode == 'drive' or o.mode == 'pull') and abs(o.z - z) < 8 then
      local rx, ry = x - o.x, y - o.y
      if rx * rx + ry * ry < 55 * 55 and rx * o.hx + ry * o.hy > -4 and not o.hold then
        mode(self, o, 'stop', 5 + (o.n % 7))
        o.slow, o.side = 0, edge(self, o)
        o.quick = 1.4
        if not free(self, o, o.side) then o.side = nil end
        hazards(o, true)
      end
    end
  end
end

local function inSmoke(S, x, y)
  for i = 1, #(S.clouds or '') do
    local c = S.clouds[i]
    if (c.x - x) ^ 2 + (c.y - y) ^ 2 < (c.r + 2) ^ 2 then return true end
  end
end

---------------------------------------------------------------------------------------------------
-- Driving
---------------------------------------------------------------------------------------------------

local function follow(d, v0, gap, v)
  local a = v0 < 0.3 and (d.v > 0.2 and -3 or 0) or d.v > v0 and max(-4, 6 * (1 - (d.v / v0) ^ 2)) or (d.push or 1.7) * (1 - (d.v / v0) ^ 4)
  if gap then
    local closing = d.v - max(-3, v)
    local wish = d.gap + max(0, d.v * d.time + d.v * closing / 4.2)
    a = min(a, 1.7 * (1 - (wish / max(0.3, gap)) ^ 2))
    if gap < 0.4 then a = -8 end
  end
  return a
end

local function toGoal(d) -- metres to where it wants to go, once that is close
  local g = d.goal
  if d.e == g.e then return g.s - d.s end
  local base = d.e.len - d.s
  for i = 1, #d.plan do
    local f = d.plan[i]
    if f == g.e then return base + g.s end
    base = base + f.len
  end
end

function Mind:arrive(d) -- it stands there until somebody says what comes next
  d.goal, d.route, d.ri, d.side, d.round, d.boost, d.urgent, d.rush, d.drunk, d.siren = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
  mode(self, d, 'wait', 1e9)
  d.slow = 0
  self.arrived[#self.arrived + 1] = d
end

function Mind:resume(d) -- drives about again
  d.goal, d.route, d.ri, d.boost, d.urgent, d.rush, d.seek, d.drunk, d.siren, d.reroute = nil, nil, nil, nil, nil, nil, nil, nil, nil
  if stands(d) then back(self, d) end
  self:plan(d)
end

local function parks(o) -- it stands and will not move on by itself. o may be the mirror of somebody who faces us
  o = o.of or o
  return o.mode == nil and (o.kind ~= 'me' or not o.clock or o.standsAt ~= nil and o.standsAt < o.clock - 3) or o.hopeless or o.mode == 'wreck' or o.mode == 'stop' or o.mode == 'pull' or stands(o)
end

-- Metres until d is past `who` and whatever stands right behind it, if there is room to pull in again there. nil: that is a queue.
-- Then: how far the others of that group stick out, left and right (a tow truck is wider than the car it has come for)
local function past(self, d, gap, who, v)
  local lo, hi = math.huge, -math.huge
  local lane, far = roads.lane(d.e, d.s, d.lane), gap + who.length
  local need = d.length + 5 + max(0, v) * 0.6
  for _ = 1, 4 do
    local g, ov, o = leader(self, d, far + need, lane, nil, far + d.length / 2 - 0.5)
    if not g then return far, lo, hi end
    if g - far >= need or ov > max(1.5, v + 1) then return far, lo, hi end
    if abs(ov) > 0.5 or not parks(o) then return end
    far = max(far, g + o.length)
    if o.lat and o.width and (o.e == nil or o.e == d.e) then lo, hi = min(lo, o.lat - o.width / 2), max(hi, o.lat + o.width / 2) end
  end
end

-- nobody at all behind the car, on a road or not, within so many metres
local function clearBehind(self, d, metres)
  local function there(x, y, z, long, wide)
    local rx, ry = x - d.x, y - d.y
    if rx * rx + ry * ry > 400 or abs(z - d.z) > 4 then return false end
    local back = -(rx * d.hx + ry * d.hy)
    return back > 0 and back - (d.length + long) / 2 < metres and abs(rx * d.hy - ry * d.hx) < (d.width + wide) / 2 + (d.real and 0.4 or -0.1) -- a copy goes back exactly along its line
  end
  for i = 1, #self.things do
    local t = self.things[i]
    if there(t.x, t.y, t.z, t.long, t.wide) then return false end
  end
  for i = 1, #self.drivers do
    local o = self.drivers[i]
    if o ~= d and o.x and not o.unseen and there(o.x, o.y, o.z, o.length, o.width) then return false end
  end
  return true
end

local function roomBehind(self, d) -- metres back until somebody. The pieces of road can be very short: then the one before it counts, too
  local list, room = self.lists[d.e], d.s
  if d.prev and room < 9 and clearBehind(self, d, 9) then room = 9 end
  for k = 1, #(list or '') do
    local o = list[k]
    if o ~= d and o.of ~= d and o.s < d.s and abs(o.lat - d.lat) < (o.width + d.width) / 2 + (d.real and 0.2 or -0.1) then room = min(room, d.s - o.s - (d.length + o.length) / 2) end
  end
  return room
end

-- Nose to nose with somebody, and neither can go on: one of them reverses a few metres, back into its lane if there is room.
-- Never far, never long, never again for a while: otherwise a whole queue drives backwards
local function giveWay(self, d, gap, v, who, lane)
  local o = who and (who.of or who.faced and who) -- or the one ahead has somebody before his nose and needs the room
  if not o or gap > 7 or abs(v) > 0.5 or d.v > 0.5 then d.faced = nil return end
  d.faced = d.faced or self.time
  local time, off = self.time - d.faced, abs(d.lat - lane)
  if time > 2 and off > 0.9 and d.round and who.of then d.round, d.side, d.passing, d.patient = nil, nil, nil, self.time + 15 end -- no way past: into the lane as soon as it can
  if time < 5 or off < 0.9 or d.noBack and self.time < d.noBack or roomBehind(self, d) < 4 then return end
  local his = o.mode == 'drive' and abs(o.lat - roads.lane(o.e, o.s, o.lane)) or 0
  if o.backing or who.of and his > 0.9 and time < 15 and (his > off + 0.3 or his > off - 0.3 and o.n and o.n > d.n) then return end
  d.backing, d.backTill, d.noBack = d.odo, self.time + BACK_TIME, self.time + BACK_TIME + 60
  d.round, d.side, d.passing, d.stuck, d.faced = nil, nil, nil, nil, nil
end

local function goBack(self, d)
  local lane = roads.lane(d.e, d.s, d.lane) + d.wobble
  d.latWant = free(self, d, lane) and lane or d.lat
  local most = d.backMost or BACK_MOST - 1
  if d.mode ~= 'drive' or self.time > d.backTill or d.backing - d.odo > most or not d.backMost and abs(d.lat - lane) < 0.5 or roomBehind(self, d) < 1.5 or not clearBehind(self, d, 2) then
    d.a = d.v < 0 and 3 or 0
    if d.v > -0.2 or self.time > d.backTill + 1.5 then d.backing, d.backTill, d.backMost, d.patient, d.v = nil, nil, nil, not d.backMost and self.time + 25 or d.patient, max(0, d.v) end
    return
  end
  d.a = clamp((-(d.backMost and 1.3 or BACK) - d.v) * 2, -1.5, 3)
end

-- A real car that shall go and cannot: against a rail, a kerb, somebody it does not see. Once or twice a short slow way back if nobody
-- is behind it, then it gives up: hazard lights, and it is gone as soon as nobody sees it
function Mind:pinned(d)
  if d.mode ~= 'drive' or d.backing then return end
  d.pins = self.time - (d.pinAt or -100) < 40 and (d.pins or 0) + 1 or 1
  d.pinAt = self.time
  if d.pins == 1 then d.pinX, d.pinY, d.pinBack = d.x, d.y, nil end
  local dead = d.pinBack and d.x and (d.x - d.pinX) ^ 2 + (d.y - d.pinY) ^ 2 < 0.09 -- neither forward nor back: this car is done for, no use trying on
  if not dead and d.pins <= 2 and clearBehind(self, d, 5.5) then
    d.pinBack = true
    d.backing, d.backTill, d.backMost = d.odo, self.time + 4, 2.5
    d.round, d.side, d.passing, d.stuck, d.faced = nil, nil, nil, nil, nil
    self:tell(d, 'cannot move, a little way back')
  elseif dead or d.pins > 3 then
    mode(self, d, 'wreck', 1e9)
    d.slow, d.wreckAt, d.arc = 0, self.time, nil
    leaveJunction(d)
    order.forget(d)
    hazards(d, true)
    if d.real then d.rollTill, d.rollFrom = self.time + 15, d.odo end
    d.gaveUp = (d.gaveUp or 0) + 1
    if d.gaveUp <= 3 then d.tryAgain = self.time + 10 + 10 * d.gaveUp end -- it may only have been wedged between others
    self:tell(d, 'cannot move at all, gives up')
  end
end

-- A car that has given up is let roll to the side, out of the junction and out of the lane, as people do: nobody has to stand behind it for good.
-- Returns how fast and how far to steer (-1 to 1, + = right), or nil: it stays where it is now
function Mind:roll(d)
  local place, far = false, d.odo - (d.rollFrom or d.odo)
  if self.time > d.rollTill or far > 25 then d.rollTill = nil return end
  for i = 0, 1 do
    local e = i == 0 and d.e or d.plan[1]
    if e then for k = 1, 2 do local n = k == 1 and e.a or e.b if n.place and (n.x - d.x) ^ 2 + (n.y - d.y) ^ 2 < (max(n.r, 3) + 5) ^ 2 then place = true end end end
  end
  local to = edge(self, d)
  if not place and far > 2 and abs(to - d.lat) < 0.5 then d.rollTill = nil return end
  local gap = leader(self, d, 8, d.lat, clamp(to, d.lat - 1, d.lat + 1))
  if gap and gap < 1.5 then return 0, 0 end
  local x, y, _, hx, hy = self:ahead(d, 6)
  local over = clamp(to - d.lat, -2, 2)
  x, y = x + hy * over, y - hx * over
  local rx, ry = x - d.x, y - d.y
  return 1.4, clamp((rx * d.hy - ry * d.hx) / max(1, sqrt(rx * rx + ry * ry)) * 1.6, -1, 1)
end

-- Somebody in a hurry comes up behind a slow one: the next lane, or past it on the other side when nobody comes
local function shutAhead(self, d, far) -- does something stand in our lane there? Then nobody jumps the queue: he would be in the way of those who come round it
  local e, base, lane = d.e, -d.s, roads.lane(d.e, d.s, d.lane)
  for i = 0, #d.plan do
    if i > 0 then e = d.plan[i] end
    local list = self.lists[e]
    for k = 1, #(list or '') do
      local o = list[k]
      if o ~= d and o.of ~= d and base + o.s > 0 and base + o.s < far and abs(o.v) < 0.5 and abs(o.lat - lane) < 2 and parks(o) then return true end
    end
    base = base + e.len
    if base > far then return false end
  end
  return false
end

local function overtake(self, d, gap, v, who, v0)
  if d.round then
    if d.passing then
      local g, ov = leader(self, d, 30 + d.v * 5, d.side)
      if g and ov < 0 and g < (d.v - ov) * 2.2 and abs(d.lat - d.side) > 0.8 then d.round, d.side, d.passing = nil, nil, nil
      elseif g and ov < 1 and g < 15 + d.v * 2.5 and free(self, d, roads.lane(d.e, d.s, d.lane)) then -- the road ends there: back into the lane while it still can
        local g2, v2 = leader(self, d, 90, roads.lane(d.e, d.s, d.lane))
        if not g2 or g2 > max(0, d.v - v2) ^ 2 / 8 + 6 then d.round, d.side, d.passing, d.patient = nil, nil, nil, self.time + 10 end -- not into the end of a queue
      end
    end
    return
  end
  if not gap or not who.length or v > v0 - 3 or v < -0.5 or gap > 10 + d.v * 1.3 then return end
  local e = d.e
  for i = d.lane - 1, d.lane + 1, 2 do
    if e.lanes[i] then
      local lat = roads.lane(e, d.s, i)
      if free(self, d, lat) then
        local g, ov = leader(self, d, gap + 40, lat)
        if not g or g > gap + 25 or ov > v + 3 then d.lane = i return end
      end
    end
  end
  if not e.two or not who.lat or d.patient and self.time < d.patient then return end
  if v < 3 and not parks(who) or who.round or who.backing then return end -- a queue, or he is just going round something: it waits like everybody else
  if not parks(who) and shutAhead(self, d, 120) then return end
  local far = past(self, d, gap, who, v)
  if not far then return end
  local lat = who.lat - self.side * ((who.width + d.width) / 2 + 0.8)
  if abs(lat) > roads.half(e, d.s) - d.width / 2 - 0.1 or not free(self, d, lat) then return end
  local time = (far + d.length + 8) / max(5, min(v0, d.v + 6) - v)
  if e.len - d.s + (d.plan[1] and roads.corner(e, d.plan[1]).speed > 25 and d.plan[1].len or 0) < d.v * time * 0.8 then return end -- a bend: nobody overtakes there
  local g, ov = leader(self, d, (d.v + e.limit) * (time + 1.5), lat)
  if g and (ov < 0 or g < max(d.v, v) * time + far + d.length + 12) then return end -- whoever stands there has to be well behind the place where it pulls in
  d.side, d.round, d.passing, d.passMost = lat, d.odo + max(far, d.v * time) + who.length + 4, who, d.odo + 400
end

local function known(self, o) -- anybody can see that it will not drive on: a wreck, hazard lights, or it has stood there for a while
  o = o.of or o
  return o.mode == 'wreck' or o.mode == 'park' or o.hopeless or o.mode == nil and o.standsAt ~= nil and self.time - o.standsAt > 6
end

-- Round something that stands in the lane: on its own side if there is room, else over the other lane when nobody comes. d.no = why not
local function goRound(self, d, gap, who, sure)
  local waited = d.stuck and self.time - d.stuck or 0
  if not (sure and d.v > 1.5) and waited < (sure and 0.4 or 3) + d.n % 3 * 0.8 then d.no = 'looks' return end
  if d.v > 9 then d.no = 'too fast' return end
  local e, o = d.e, who.of or who
  local verge = waited > 9 and 0.7 or 0 -- a wheel on the grass
  local out = roads.half(e, d.s) - d.width / 2 - 0.15 + verge
  local hisLat, hisWidth = who.lat, who.width
  if who.long and who.e ~= e and who.x and d.x then -- it stands on another road of the junction: where is it on ours?
    local rx, ry, along = who.x - d.x, who.y - d.y, abs(who.dx * d.hx + who.dy * d.hy)
    hisLat, hisWidth = d.lat + rx * d.hy - ry * d.hx, along * who.wide + sqrt(max(0, 1 - along * along)) * who.long
  end
  local reach = hisLat and (hisWidth + d.width) / 2 + 0.4 -- more than leader() looks to the side, or the thing itself would be "somebody who comes"
  if not reach then d.no = 'off the road' return end
  local far, lo, hi = past(self, d, gap, who, 0)
  if not far then
    d.no = 'a queue behind it'
    return
  end
  local function clears(side) -- where it is past all of them on that side
    local edge = side > 0 and hi or -lo
    return side * max(hisLat * side + reach, edge + d.width / 2 + 0.4)
  end
  if gap < 3.2 and d.v < 0.5 and d.real and waited < 12 then -- too close to steer round it: a little way back first, if nobody is there
    d.no = 'too close'
    if not (d.noBack and self.time < d.noBack) and clearBehind(self, d, 5) then
      d.backing, d.backTill, d.backMost, d.noBack = d.odo, self.time + 5, 5.5 - gap, self.time + 20
    end
    return
  end
  local own = clears(self.side)
  if abs(own) <= out and free(self, d, own) and not leader(self, d, far + d.length, own) then -- nobody else has to wait
    d.passing, d.side, d.round, d.no, d.rounds = nil, own, d.odo + far + d.length + 1.5, nil, o
    return
  end
  local lat = clears(-self.side) - self.side * (waited > 9 and 0 or 0.3)
  if abs(lat) > out then d.no, d.shutAt = 'the whole road is blocked', d.shutAt or self.time return end
  if not free(self, d, lat) then
    d.no = 'somebody beside'
    if waited > 3 and sure then order.gate(self, d, o) end
    return
  end
  local g, ov, other = leader(self, d, 170, lat)
  other = other and (other.of or other)
  local meet = max(waited > 14 and 35 or 60, far + 20 - (ov or 0) * (far + 10) / (waited > 14 and 6 or 4.5)) -- after a while it takes a smaller gap: the others see it and brake
  if not g or g > meet or g > 15 and ov > 1 and not other.backing or ov > -0.5 and not other.backing and g > far + d.length + 12 then
    d.passing, d.side, d.round, d.no, d.shutAt, d.rounds = nil, lat, d.odo + far + d.length + 1.5, nil, nil, o
    order.passes(o, self.time)
    return
  end
  d.no = 'somebody comes'
  if waited > 3 and sure then order.gate(self, d, o) end
end

-- The lane it should be in there. Where the number of lanes changes the shares of the road change, too: it takes the one that lies in front of it, or
-- the one for the turn it is about to make. Without that a car going straight on over a crossing went right, left and right again
local function pickLane(self, d, e)
  local n = #e.lanes
  local was = d.prev and #d.prev.lanes or n
  if n == 1 then return 1 end
  if n == was then return min(d.lane, n) end
  local f, best, cost = d.plan[1], 1, nil
  local bend = f and f ~= e.back and roads.straight(e, f) or 1
  local fx, fy, gx, gy = 0, 0, 0, 0
  if bend < 0.82 then
    fx, fy = roads.dir(e, e.len)
    gx, gy = roads.dir(f, 0)
    return (fy * gx - fx * gy) * self.side > 0 and 1 or n -- to the near side from the outer lane, across the road from the inner one
  end
  for i = 1, n do
    local c = abs(roads.lane(e, 0, i) - d.lat)
    if f then
      local to, there = roads.lane(e, e.len, i), 99
      for k = 1, #f.lanes do there = min(there, abs(roads.lane(f, 0, k) - to)) end
      c = c + there
    end
    if not cost or c < cost - 0.05 then best, cost = i, c end
  end
  return best
end

-- Where it wants to be beside the middle of the road. The width of a road and the number of its lanes change from point to point, at a junction for 14 m or
-- so. Somebody who drives followed all that would weave: people go straight through. So it is the middle over a stretch before and behind it, and a short
-- piece with more lanes than the roads before and after it counts as a wide place on the way from the one to the other
local WIDE = roads.WIDE
local function lat1(self, d, e, s, lane)
  local p, f = e == d.e and d.prev or nil, e == d.e and d.plan[1] or nil
  if e ~= d.e and #e.lanes > 1 and e.len < WIDE then
    p = d.e
    for i = 1, #d.plan do
      if d.plan[i] == e then f = d.plan[i + 1] break end
      p = d.plan[i]
    end
  end
  return roads.line(p, e, f, s, lane)
end
local function laneAt(self, d)
  local e, s = d.e, d.s
  local here = lat1(self, d, e, s, d.lane)
  local reach = clamp(d.v * 1.3, 8, 22)
  local sum, n = here, 1
  for k = 1, 2 do -- before it, as far as it goes straight on
    local q, at = e, s + reach * k / 2
    for i = 1, 4 do
      if at <= q.len then break end
      local f = d.plan[i]
      if not f or f == q.back or roads.straight(q, f) < 0.9 or #f.lanes ~= #q.lanes and f.len >= WIDE and #f.lanes > 1 then at = q.len break end
      at, q = at - q.len, f
    end
    sum, n = sum + lat1(self, d, q, min(at, q.len), d.lane), n + 1
  end
  local p = d.prev
  for k = 1, 2 do -- and behind it
    local at = s - reach * k / 2
    if at >= 0 then sum = sum + lat1(self, d, e, at, d.lane)
    elseif p and p ~= e.back and roads.straight(p, e) > 0.9 and (#p.lanes == #e.lanes or e.len < WIDE) then sum = sum + roads.lane(p, max(0, p.len + at), min(d.lane, #p.lanes))
    else sum = sum + lat1(self, d, e, 0, d.lane) end
    n = n + 1
  end
  local out = max(0, roads.half(e, s) - d.width / 2 - 0.1)
  return clamp(sum / n + d.wobble, -out, out)
end

-- How fast may it go so that it is over at the side before its front is there? Beside it: at a walk if it is tight, else like anybody
local function before(d, o) return (o.x - d.x) * d.hx + (o.y - d.y) * d.hy - (d.length + (o.length or o.long)) / 2 end -- m from bumper to bumper
local function beside(d, o, to)
  if not o.x or not d.x then return 99 end
  local ahead = before(d, o)
  if ahead < -d.length - 2 or ahead > 60 then return 99 end
  local move = abs(to - d.lat) - 0.35 -- the last bit is no matter
  if move > 0.05 then return max(1.5, (ahead - 0.8) / (0.5 + move / 1.2)) end
  return 9 + max(0, ahead) * 0.4
end

-- Something stands in the way and the road beside it is wide enough: it swings round without stopping first, like anybody would. Returns where to drive.
-- d.skirts = what it goes round, d.skirtTo = odo at which it is past it. Over the middle of the road only when nobody comes.
-- What needs more than that (a queue, no room, somebody who comes) is for goRound()
local SKIRT, EASY = 0.45, 0.55 -- m between the two cars at least, and so much more where the road has it: a real car steers a little later than it means to
local function stopped(self, o) -- it stands and is no part of the traffic that is about to go on
  o = o.of or o
  if abs(o.v or 0) > 0.6 then return false end
  if o.kind ~= 'me' then return parks(o) end
  local stood = o.standsAt and self.time - o.standsAt or 0
  local e = o.e
  if e and #e.b.out > 2 and e.len - o.s < 25 then return stood > 8 end -- he waits at the junction like everybody: nobody pushes past him there
  return stood > 1.2
end
local function skirt(self, d, lane)
  local o = d.skirts
  if o then
    if d.odo > d.skirtTo or o.gone or not stopped(self, o) and abs(o.v or 0) > 1.5 then d.skirts, d.skirtTo, d.skirtLat = nil, nil, nil
    else
      local _, _, next = leader(self, d, 6 + d.v * 1.5, d.skirtLat) -- somebody else is there: stop, and look again
      if not next or abs(next.v) > 1 then return d.skirtLat end
      d.skirts, d.skirtTo, d.skirtLat = nil, nil, nil
      return
    end
  end
  if d.arc and (d.arc.on or d.arc.at - d.odo < 12 + d.v) or d.hold or d.backing or d.drunk then return end
  local gap, v, who = leader(self, d, clamp(10 + d.v * 4, 18, 75), lane)
  if not gap or not who.lat or not who.s or not stopped(self, who) then return end
  o = who.of or who
  local e, side = who.of and o.e and o.e.back or who.e or d.e, self.side
  if not e or not e.lanes then return end
  local reach = (who.width + d.width) / 2 + SKIRT
  local out = roads.half(e, clamp(who.s, 0, e.len)) - d.width / 2 - 0.1
  local function beyond(way)
    local to = who.lat + way * reach
    return abs(to) <= out and clamp(to + way * EASY, -out, out) or to
  end
  local own, across = beyond(side), beyond(-side)
  local far = past(self, d, gap, who, 0) -- with whatever stands right behind it
  if not far then return end -- a queue
  local long = far + d.length + 2
  far = far + d.length + 3
  local base, q = d.e.len - d.s, d.e
  for i = 1, #d.plan do -- not over a junction: there it is a matter of turns, see trafficjunction.lua
    if base > far then break end
    if #q.b.out > 2 and not (d.hold and base < 8) then return end
    q = d.plan[i]
    base = base + q.len
  end
  local lat, cost
  local function look(to, least)
    if abs(to) > out or abs(to - lane) > 6 then return end
    local c = abs(to - lane) + least
    if cost and c >= cost then return end
    d.skirts = o -- it does not count itself
    local g, ov, other = leader(self, d, far + 6, to)
    d.skirts = nil
    if g and abs(ov) < 1.5 and g < far + 4 then return end -- it is shut there as well, or that is a queue
    if e.two and to * side < d.width / 2 - 0.5 then -- over the middle
      local v1 = max(d.v, 4)
      local time = far / v1 + 0.8
      d.skirts = o
      g, ov = leader(self, d, far + 25 + 20 * time, to)
      d.skirts = nil
      if g and ov < -0.3 and g < far + (4 - ov) * time then return end
      if g and ov >= -0.3 and ov < 1 and g < far + 8 then return end
    end
    if not free(self, d, d.lat + clamp(to - d.lat, -1.2, 1.2)) then return end
    lat, cost = to, c
  end
  look(own, 0)
  look(across, 0.6)
  if not lat then return end
  local move = abs(lat - d.lat)
  if gap < 1.5 + move * 1.9 and move > 0.35 then return end -- too close to steer round it
  if self.tellSkirt then self.tellSkirt(d, o, lat) end
  d.skirtLeast = who.lat + (lat > who.lat and reach or -reach)
  d.skirts, d.skirtTo, d.skirtLat = o, d.odo + long, lat
  d.stuck = nil
  return lat
end

-- Before a copy turns round: does anybody drive into the other lane here within the next 4 s, also out of the junction or from behind?
local function comesInto(self, d)
  local x, y = d.x - d.e.dy * d.lat * 2, d.y + d.e.dx * d.lat * 2 -- there it is when it has turned
  local function near(o, hx, hy, v)
    local rx, ry = x - o.x, y - o.y
    local fwd = rx * hx + ry * hy
    return v > 0.7 and abs(o.z - d.z) < 4 and fwd > -6 and fwd < 8 + v * 4 and abs(rx * hy - ry * hx) < 3.5
  end
  for i = 1, #self.drivers do
    local o = self.drivers[i]
    if o ~= d and o.x and not o.unseen and near(o, o.hx, o.hy, o.v) then return true end
  end
  for i = 1, #self.things do
    local t = self.things[i]
    if near(t, t.dx, t.dy, t.speed) then return true end
  end
  return false
end

-- Everything is shut: a copy turns round on the spot, half a circle into the other lane (a real car has no room for that: it waits)
local function turnRound(self, d, gap)
  local e = d.e
  if d.goal then
    if d.halted and self.time - d.halted > 45 then self:turnAway(d) end
    return
  end
  if d.real and e.back and not d.goal and d.v < 0.5 and gap > 1.5 then
    self:tell(d, 'the road is blocked, turns round')
    return self:turnBack(d)
  end
  if d.real or not e.back or d.goal or d.v > 0.5 or gap < 3 or d.lat * self.side < 0.8 or d.s < 3 or e.len - d.s < 1 then return end
  if not clearBehind(self, d, 1) or leader(self, d, 60, -d.lat) or comesInto(self, d) then return end
  d.swing, d.stuck, d.shutAt, d.arc = 0, nil, nil, nil
  self:tell(d, 'the road is blocked, turns round')
end
-- A real car turns in several moves: forwards to the left, back to the right... Its steps are ordered by traffic.lua (Mind:turning)
function Mind:turnAway(d) -- no way over the junction: back where it came from
  if d.kept or d.seek or not d.e.back or d.v > 0.5 or d.goal and not d.route then return end
  if d.real then
    if d.goal then d.reroute, d.goal, d.route, d.ri = d.goal, nil, nil, nil end -- traffic.lua looks for another way there
    self:tell(d, 'no way over the junction, turns round')
    return self:turnBack(d)
  end
  if leader(self, d, 25, -d.lat) or comesInto(self, d) or d.lat * self.side < 0.8 or d.s < 3 then return end
  self:tell(d, 'no way over the junction, turns round')
  if d.goal then d.reroute, d.goal, d.route, d.ri = d.goal, nil, nil, nil end
  d.swing, d.stuck, d.shutAt, d.arc = 0, nil, nil, nil
end
function Mind:turnBack(d)
  if d.turnWay or not d.e.back then return end
  d.arc = nil
  d.turnWay, d.turnFrom, d.turnAt, d.turnTill = 1, d.odo, self.time, self.time + 45
  -- what the others keep free: a circle that stays where it is, a little to the side he turns to. Whoever kept his distance from the car itself crept
  -- into every gap it made by reversing
  d.turnX, d.turnY = d.x + d.hx * 2 + d.hy * -self.side * 2, d.y + d.hy * 2 + d.hx * self.side * 2
  d.round, d.side, d.passing, d.stuck, d.shutAt = nil, nil, nil, nil, nil
end
local function noseTo(self, d, way, metres) -- is somebody that close before the nose (way = 1) or the tail (-1)?
  if way < 0 then return not clearBehind(self, d, metres) end
  d.hx, d.hy = -d.hx, -d.hy
  local clear = clearBehind(self, d, metres)
  d.hx, d.hy = -d.hx, -d.hy
  return not clear
end
-- returns how to steer (-1 left to 1) and how fast (minus = back) now, or nil when it is done
function Mind:turning(d)
  local e, way = d.e, d.turnWay
  local along = d.hx * e.dx + d.hy * e.dy
  if along < -0.75 or self.time > d.turnTill or d.mode ~= 'drive' then
    d.turnWay = nil
    if along < 0 then
      local s, lat = roads.project(e.back, d.x, d.y)
      leaveJunction(d)
      order.forget(d)
      d.e, d.s, d.prev, d.lane, d.lat, d.latWant, d.offLat, d.lost = e.back, clamp(s, 0, e.len), nil, 1, lat, lat, 0, nil
      clear(d.plan)
      self:plan(d)
    end
    return
  end
  local out = roads.half(e, d.s) + 0.6
  -- Backwards he goes on until he points the way he wants to go, also beside the road where it is flat and empty: one long move and not ten short ones
  local reach = 9
  if way < 0 then
    if along < -0.93 or along < -0.8 and d.lat * self.side < -0.5 then d.turnTill = self.time return self:turning(d) end
    if self.room and self.room(d, -1, 2.6) then out, reach = out + OFF, LEG end
  end
  local _, lat = roads.project(e, d.x + way * d.hx * d.length / 2, d.y + way * d.hy * d.length / 2)
  local toSide = (d.hx * e.dy - d.hy * e.dx) * way -- does this end go to the right?
  local gone = abs(d.odo - d.turnFrom)
  if gone > 0.7 and (gone > reach or abs(lat) > out and lat * toSide > 0) or self.time - d.turnAt > (reach > 9 and 10 or 6) or noseTo(self, d, way, 1.2) then
    if abs(d.vf or 0) < 0.3 then d.turnWay, d.turnFrom, d.turnAt = -way, d.odo, self.time end
    return 0, 0
  end
  return -self.side * way, way * (reach > 9 and 2.6 or 1.8)
end

-- Somebody is turning round ahead of us, or the player is: how far to the place he needs (minus: we stand in it), and who. nil: nobody
local function turnsAhead(self, d)
  local best, who
  for i = 1, #self.turners do
    local t = self.turners[i]
    if t.o ~= d and abs(t.z - d.z) < 4 then
      local rx, ry = t.x - d.x, t.y - d.y
      local fwd = rx * d.hx + ry * d.hy
      if fwd > 0 and fwd < 45 and abs(rx * d.hy - ry * d.hx) < 7 then
        local gap = fwd - d.length / 2 - SPACE
        if not best or gap < best then best, who = gap, t.o end
      end
    end
  end
  return best, who
end

-- A little way back, so that somebody has room to turn. Who has another one behind him asks him first, and he the next one
local function giveRoom(self, d, metres)
  if d.backing or d.role == 'racer' or d.v > 0.4 or d.noBack and self.time < d.noBack then return end
  if clearBehind(self, d, metres + 1) then
    d.backing, d.backTill, d.backMost, d.noBack, d.askedRoom = d.odo, self.time + 5, metres, self.time + 9, nil
    d.round, d.side, d.passing, d.stuck, d.faced = nil, nil, nil, nil, nil
    return
  end
  for i = 1, #self.drivers do
    local o = self.drivers[i]
    if o ~= d and o.x and not o.unseen and o.mode == 'drive' and o.hx * d.hx + o.hy * d.hy > 0.7 then
      local rx, ry = o.x - d.x, o.y - d.y
      local back = -(rx * d.hx + ry * d.hy)
      if back > 0 and back < metres + 1 + (d.length + o.length) / 2 and abs(rx * d.hy - ry * d.hx) < 1.8 then o.askedRoom, o.roomFor = self.time + 3, metres end
    end
  end
end

-- who is turning round now: drivers, and the player when he stands across the road
local function lookForTurners(self)
  local list, n = self.turners, 0
  local function put(o, x, y, z)
    n = n + 1
    local t = list[n] or {}
    list[n], t.o, t.x, t.y, t.z = t, o, x, y, z
  end
  for i = 1, #self.drivers do
    local o = self.drivers[i]
    if (o.turnWay or o.swing) and o.x and not o.unseen then put(o, o.turnX or o.x, o.turnY or o.y, o.z) end
  end
  local me = self.me
  if me and me.e then
    local across = abs(me.dx * me.e.dy - me.dy * me.e.dx) > 0.6 and abs(me.speed) < 6
    if across then
      if not self.meTurns then self.meTurns = {self.time, me.x, me.y} end
      if self.time - self.meTurns[1] < 14 then put(me, self.meTurns[2], self.meTurns[3], me.z) end -- after that he is just in the way
    else self.meTurns = nil end
  else self.meTurns = nil end
  for i = #list, n + 1, -1 do list[i] = nil end
end

function Mind:swing(d, dt)
  local r = max(1.6, abs(d.lat))
  d.v = min(2, d.v + 1.5 * dt)
  d.swing = min(1, d.swing + d.v * dt / (math.pi * r))
  local e, w = d.e, math.pi * d.swing
  local x, y, z = roads.point(e, min(e.len, d.s + r * math.sin(w)), d.lat * math.cos(w))
  local fwd, right = math.cos(w) * abs(d.lat), -math.sin(w) * d.lat
  local hx, hy = e.dx * fwd + e.dy * right, e.dy * fwd - e.dx * right
  local len = max(1e-3, sqrt(hx * hx + hy * hy))
  d.x, d.y, d.z, d.hx, d.hy, d.odo = x, y, z, hx / len, hy / len, d.odo + d.v * dt
  if d.swing >= 1 then
    leaveJunction(d)
    order.forget(d)
    d.swing, d.e, d.s, d.prev, d.lane = nil, e.back, e.len - d.s, nil, 1
    d.latWant, d.side, d.round, d.passing = d.lat, nil, nil, nil
    clear(d.plan)
    self:plan(d)
  end
end

-- Each waits for the next one, and the last one for the first: somebody has to go. The one who is only held up by somebody across its way,
-- after 2.5 s; if there is none, the oldest one after 8 s. It goes slowly and close past the others
function Mind:untie(d)
  local o, first, skips = d, d, d.skips and d or nil
  for i = 1, 14 do
    o = o.whom
    if not o or not o.n or o.mode ~= 'drive' and o.mode ~= 'pull' and o.mode ~= 'aside' or o.v > 0.5 then return end
    if o == d then
      local wait = self.time - d.stood
      if (skips or first) ~= d or not skips and wait < 8 then return end
      d.goes, d.goesHard = self.time + 5, wait > 14
      d.knot = wait > 25 or nil -- nothing helps: gone as soon as nobody sees it
      if wait > 8 and wait < 35 then self:tell(d, string.format('%d wait for each other for %.0f s, this one goes', i, wait)) end
      return
    end
    if o.goes and self.time < o.goes then return end
    if o.n < first.n then first = o end
    if o.skips and (not skips or o.n < skips.n) then skips = o end
  end
end

-- v0, or v if that is less. CAUSE = what holds it back most, for roadview.lua: it shows why somebody brakes
local CAUSE
local function lower(v0, v, why)
  if v < v0 then CAUSE = why return v end
  return v0
end

function Mind:think(d, S)
  if d.swing or d.turnWay then d.a = 0 return end
  local me = self.me
  if d.mode == 'park' then d.a, d.v = 0, d.real and d.v or 0 return end
  if d.mode ~= 'wreck' then
    local free = d.role ~= 'racer' and not d.kept -- racers do not make room for anybody: they would pull over whenever somebody tries to race them
    local who, rival = me, self.rival
    if rival and rival.x and (not me or (rival.x - d.x) ^ 2 + (rival.y - d.y) ^ 2 < (me.x - d.x) ^ 2 + (me.y - d.y) ^ 2) then who = rival end -- the one who is nearer
    if who and free then seesPlayer(self, d, who, S) end
    if free and not d.wild and not d.urgent then hearsPolice(self, d) end
    if me and free then wantsToHelp(self, d, me, S) wantsToGuard(self, d, me, S) end
    if d.mode == 'block' and me then
      local fwd = (me.x - d.x) * d.hx + (me.y - d.y) * d.hy
      if fwd > 5 then d.till = min(d.till, self.time) end
    end
    if d.mode ~= 'drive' and self.time > d.till then back(self, d) end
  end

  if d.backing then return goBack(self, d) end
  local e, pace = d.e, d.boost and max(1, d.pace) * d.boost or d.pace
  local v0, dare = e.limit * pace, (d.wild or d.rush) and 1.3 or 1
  CAUSE = 'limit'
  if d.slow then v0 = lower(v0, d.slow, d.mode) end
  if d.shaken then if self.time < d.shaken then v0 = lower(v0, v0 * 0.6, 'shaken') else d.shaken = nil end end
  -- bends and slower roads ahead
  local base, piece, far = e.len - d.s, e, 15 + d.v * d.v / 5
  local late = d.real and d.v * 0.45 or 0 -- a real car answers late, more so at a low frame rate: one shot over a T junction into a pole
  far = far + late
  order.look(d)
  if d.arc then v0 = lower(v0, sqrt((d.arc.speed * dare) ^ 2 + 4 * max(0, d.arc.at - d.odo - late)), 'turn') end
  -- the bend of the road itself, here and at the end of this piece. In a turn of a junction the turn counts
  local curved = not (d.arc and d.arc.on)
  if e.ma and curved then
    v0 = lower(v0, roads.bend(e, d.s + d.v * 0.5) * dare, 'bend')
    if not (d.arc and d.arc.at < d.odo + base) then v0 = lower(v0, sqrt((e.vb * dare) ^ 2 + 4 * max(0, base - late)), 'bend') end
  end
  for i = 1, #d.plan do
    if base > far then break end
    local f = d.plan[i]
    local c = roads.corner(piece, f)
    if f.ma and not (d.arc and base < d.arc.at + d.arc.way - d.odo) then
      v0 = lower(v0, sqrt((f.va * dare) ^ 2 + 4 * max(0, base - late)), 'bend')
      v0 = lower(v0, sqrt((f.vb * dare) ^ 2 + 4 * max(0, base + f.len - late)), 'bend')
    end
    local slow = min(c.speed * dare, f.limit * pace * 1.15)
    if slow < 100 and not (d.arc and base < d.arc.at + d.arc.way - d.odo) then v0 = lower(v0, sqrt(slow * slow + 4 * max(0, base - c.cut - late)), slow < c.speed * dare and 'slower road' or 'bend') end
    piece, base = f, base + f.len
  end
  if #d.plan == 0 and base < far then v0 = lower(v0, sqrt(4 * max(0, base - 6)), 'road ends') d.done = not d.goal end -- the road ends here
  if d.real and d.plan[1] and d.plan[1] == e.back and e.len - d.s < far then -- a real car cannot turn on the spot there: to and fro, like everybody has to
    v0 = lower(v0, sqrt(4 * max(0, e.len - d.s - 6)), 'road ends')
    if e.len - d.s < 8 and d.v < 1 and d.mode == 'drive' then return self:turnBack(d) end
  end
  if S.clouds and #S.clouds > 0 then
    if inSmoke(S, d.x, d.y) then v0 = lower(v0, 5, 'smoke') hazards(d, true) d.smoked = true
    elseif inSmoke(S, d.x + d.hx * (8 + d.v), d.y + d.hy * (8 + d.v)) then v0 = lower(v0, 7, 'smoke')
    elseif d.smoked then d.smoked = nil hazards(d, d.mode == 'stop' or d.mode == 'block') end
  end
  for i = 1, #(S.oil or '') do
    local c = S.oil[i]
    local fwd, side = (c.x - d.x) * d.hx + (c.y - d.y) * d.hy, (c.x - d.x) * d.hy - (c.y - d.y) * d.hx
    if fwd > 0 and fwd < 35 and abs(side) < c.r + 1 then v0 = lower(v0, 6, 'oil') end
  end

  local lane = laneAt(self, d)
  if d.arc and d.side and (d.mode == 'aside' or d.mode == 'pull' or d.mode == 'stop') then d.side = nil end -- a turn starts from the lane, never from the edge
  if d.mode == 'drive' and not d.side and not d.round then
    local to = skirt(self, d, lane)
    if to then
      lane = to
      v0 = lower(v0, beside(d, d.skirts, to), 'goes round')
    end
  elseif d.skirts then d.skirts, d.skirtTo, d.skirtLat = nil, nil, nil end
  if d.round and d.side and d.rounds and not (d.arc and d.arc.on) then v0 = lower(v0, beside(d, d.rounds, d.side), 'goes round') elseif not d.round then d.rounds = nil end
  local want = d.side or lane
  d.beside = nil
  if not d.side and d.mode == 'drive' and abs(lane - d.lat) > 0.9 and not free(self, d, lane) then -- somebody is beside it
    want = d.lat
    if d.skirts and d.x and d.skirts.x then
      local least = d.skirtLeast
      local ok, by = free(self, d, least)
      if ok then want = least -- a little closer to it will do
      elseif (least - d.lat) * (lane - d.lat) > 0 and abs(by.v) > 1 and before(d, d.skirts) > -1 then -- it cannot get over any further until that one is gone: not on into the thing itself
        v0 = lower(v0, max(0, (before(d, d.skirts) - 1) * 0.5), 'beside')
      end
    end
    if e.two and d.lat * self.side < 0.4 and not (d.arc and d.arc.on) then -- and it is on the wrong side: nobody passes a queue there, it falls back behind them
      d.beside = d.beside0 or self.time
      v0 = lower(v0, 2, 'beside')
      if self.time - d.beside > 2 and d.v < 0.5 and not (d.noBack and self.time < d.noBack) and clearBehind(self, d, 5) then
        d.backing, d.backTill, d.backMost, d.noBack = d.odo, self.time + 5, 5, self.time + 12
      end
    end
  end
  if not d.side and d.mode == 'drive' and abs(want - d.lat) > 0.1 then want = squeeze(self, d, want) end
  d.beside0 = d.beside
  if d.drunk and not d.side then -- all over the road
    local out = max(0, roads.half(e, d.s) - d.width / 2 - 0.2)
    want = clamp(lane + math.sin(d.odo / (9 + d.v) + d.n) * 1.5, -out, out)
  end
  if d.hug and not d.side and not d.skirts then if self.time < d.hug then want = edge(self, d) else d.hug = nil end end
  local gap, v, who = leader(self, d, 15 + d.v * 4, d.lat, clamp(want, d.lat - 1, d.lat + 1))
  if gap and gap < 9 and not who.of and who.x and who.hx and d.x then -- close up it is the cars themselves that count: a queue in a tight turn stands nearer than along the road
    local rx, ry, dot = who.x - d.x, who.y - d.y, who.hx * d.hx + who.hy * d.hy
    if dot > 0 and rx * d.hx + ry * d.hy > 0 then
      gap = min(gap, sqrt(rx * rx + ry * ry) - (d.length + who.length) / 2 * sqrt((1 + dot) / 2) - (d.width + who.width) / 2 * sqrt(max(0, 1 - dot) / 2))
    end
  end
  if gap and who.of and gap < 70 and not d.side and d.mode == 'drive' and abs(d.lat - lane) < 1.3 then d.hug = self.time + 1.5 end -- somebody comes round something on our side: over to the edge
  if gap and d.v < 2.5 and who.of and abs(v) < 2.5 and abs(who.lat - d.lat) > (who.width + d.width) / 2 + 0.05 and (want - d.lat) * (who.lat - d.lat) <= 0 then
    local g, ov, o = leader(self, d, 15, d.lat, nil, gap + (d.length + who.length) / 2 + 0.1) -- somebody who faces us, and there is just room beside: slowly past
    if g and abs(o.lat - d.lat) > (o.width + d.width) / 2 + 0.05 then g, ov, o = nil, nil, nil end
    gap, v, who, v0 = g, ov, o, lower(v0, 2, 'narrow')
  end
  -- Beside something parked, 10 cm nearer than planned (a real car does not hit its line to the centimetre): it is not in our way when there is room between
  -- the two. It stood there for good, too close to steer, and everybody behind it as well
  if gap and gap < 9 and d.v < 4 and d.mode == 'drive' and not who.of and who.lat and who.width and abs(v) < 0.5 and parks(who)
    and abs(who.lat - d.lat) > (who.width + d.width) / 2 + 0.1 and (want - d.lat) * (who.lat - d.lat) <= 0.1 then
    gap, v, who = leader(self, d, 15 + d.v * 4, d.lat, nil, nil, 0.25)
    v0 = lower(v0, 2.5, 'narrow')
  end
  -- cars on no road at all, or in the middle of a corner
  for i = 1, #self.things do
    local t = self.things[i]
    local rx, ry = t.x - d.x, t.y - d.y
    if rx * rx + ry * ry < 625 and abs(t.z - d.z) < 4 and not (t == d.skirts and abs(d.lat - d.skirtLat) < 1.5 + max(0, rx * d.hx + ry * d.hy - (d.length + t.long) / 2) * 0.5) and not (d.arc and d.arc.avoid and d.arc.avoid[t] and t.speed < 0.7) then
      local fwd, side = rx * d.hx + ry * d.hy, rx * d.hy - ry * d.hx
      if fwd > 0 and abs(side) < (d.width + (t.span or t.wide)) / 2 + 0.2 then
        local g = fwd - (d.length + t.long) / 2
        if not gap or g < gap then gap, v, who = g, t.speed * (t.dx * d.hx + t.dy * d.hy), t end
      end
    end
  end
  d.skips = nil
  local goes = d.goes and self.time < d.goes
  if goes then
    v0 = lower(v0, 2.5, 'goes first')
    if gap and who.n and gap < 6 and v < 1 and d.goesHard and not d.real and not (who.of or who).real and self.me and (self.me.x - d.x) ^ 2 + (self.me.y - d.y) ^ 2 > 300 * 300 then gap, v, who = nil, nil, nil -- two copies far from the player, and nothing else has helped
    elseif gap and gap < 6 then
      local g, ov, o = leader(self, d, 15, d.lat, nil, nil, 0.3) -- just past each other
      gap, v, who = g, ov, o
    end
  end
  if d.x then
    local g, ov, o = self:across(d)
    if g and (not gap or g < gap - 0.5) then
      if goes and (not d.real or g > 1) and not (o.mode == 'wreck' and o.real) then v0 = lower(v0, 2, 'goes first')
      else gap, v, who, d.skips = g, ov, o, g > 1 or not d.real end
    end
  end
  if #self.turners > 0 and d.mode == 'drive' then
    local g, o = turnsAhead(self, d)
    if g then
      if not gap or g < gap then gap, v, who = max(0.3, g), 0, o end
      v0 = lower(v0, g < 1 and 0.2 or 6, 'turner')
      if g < -1.5 and d.v < 0.4 then giveRoom(self, d, min(5, -g)) end
    end
  end
  if d.askedRoom then if self.time < d.askedRoom and d.mode == 'drive' then giveRoom(self, d, d.roomFor) else d.askedRoom = nil end end
  -- behind something that will not move it stops further back: it needs the room to steer round it
  local parked = who and abs(v) < 0.5 and parks(who) and (known(self, who) and 'known' or 'parks')
  d.why, d.whom = d.mode ~= 'drive' and d.mode or gap and 'ahead' or 'road', who and (who.of or who)
  local a = follow(d, v0, gap and parked and not d.round and max(0.4, gap - max(4, 7.5 - d.gap)) or gap, v or 0)
  -- by = what decides now, room = m to who is ahead, stop = m to where it has to stand. For roadview.lua only
  d.by, d.v0, d.room, d.stop = gap and a < follow(d, v0) - 0.05 and 'ahead' or CAUSE, v0, gap, nil
  local line = d.mode ~= 'wreck' and junction(self, d)
  if line then
    local b = follow(d, v0, line + d.gap, 0)
    d.stop = line
    if b < a then a, d.by = b, d.why end
  end
  if #self.gates > 0 and d.x and d.mode == 'drive' and not d.round and not d.hold and not d.wild and not d.urgent then
    local stop, o = order.yields(self, d)
    if stop then
      local b = follow(d, v0, stop + d.gap, 0)
      if b < a then a, d.by, d.stop = b, 'lets others past', stop end
      if stop < 2 and not (gap and gap < 4) then d.why, d.whom, line = 'lets others past', o, line or stop end
    end
  end
  local left = d.goal and d.mode == 'drive' and toGoal(d)
  if left then
    if left < 2 or left < 12 and d.v < 0.5 then return self:arrive(d) end
    if left < 45 and not d.round then
      local out = edge(self, d)
      d.side = free(self, d, out) and out or nil
    end
    local b = follow(d, v0, left + d.gap, 0)
    if b < a then a, d.by, d.stop = b, 'arrives', left end
  end
  if d.mode == 'aside' and d.v > (d.slow or 0) + 1 then a = min(a, d.slow < 8 and -5.5 or -1.8) end
  if d.mode == 'stop' or d.mode == 'pull' and d.slow == 0 then a = min(a, d.v > 0.3 and -3.2 or 0) end
  if d.mode == 'wreck' then
    a = -8
    if d.tryAgain and self.time > d.tryAgain and not d.lost then
      d.tryAgain, d.rollTill, d.wreckAt, d.pins, d.pinBack = nil, nil, nil, 0, nil
      back(self, d)
      self:tell(d, 'tries again')
    end
  end
  d.a = clamp(a, -8, d.push or 2)
  if (d.wild or d.rush) and d.mode == 'drive' and not line and not left and not (who and not who.of and not parks(who) and v < 2) then overtake(self, d, gap, v, who, v0) end

  -- for the log: who stands where, why, and what helped
  if d.v > 0.5 or d.why == 'light' or d.mode ~= 'drive' then
    if d.toldAt and d.v > 0.5 then
      self:tell(d, string.format('goes on after %.0f s%s', self.time - d.halted, d.goes and ' (it went first)' or d.round and ' (round it)' or ''))
    end
    d.halted, d.toldAt = nil, nil
  else
    d.halted = d.halted or self.time
    if self.time - d.halted > 20 and not d.toldAt then
      d.toldAt = self.time
      local w = d.whom
      self:tell(d, string.format('stands for 20 s: %s%s%s', tostring(d.why), d.no and ', ' .. d.no or '', w and string.format(', because of %s %s', w.key and '#' .. w.key or tostring(w.kind), tostring(w.mode or w.id)) or '') .. order.order(d))
    end
  end

  -- something stands in the lane and the road beside it is free: round it
  if d.mode == 'drive' then
    if d.v > 0.3 or line then d.stood = nil else d.stood = d.stood or self.time end
    if d.stood and self.time - d.stood > 2.5 and not goes then self:untie(d) end
    if not d.stood then d.knot = nil end
    d.hopeless = d.stood and not d.kept and (d.knot or d.done and self.time - d.stood > 5 or d.halted and self.time - d.halted > (d.asks and 45 or 60) or self.time - d.stood > 40 and (not who or who.of or parks(who))) or nil -- the first of a queue: traffic.lua may send it somewhere else when nobody sees it
    if not d.round then d.roundAt = self.time end
    if d.round and d.stood and self.time - max(d.stood, d.roundAt or 0) > 4 and free(self, d, lane) then d.round, d.side, d.passing, d.stuck = nil, nil, nil, nil end -- that went wrong: it looks again
    if d.round and parked and gap < 5 and d.stood and self.time - d.stood > 1.5 and (who.of or who) ~= d.rounds and not d.backing then -- halfway round, and the next one of them sticks out further: it plans again, for that one
      d.round, d.side, d.passing, d.stuck = nil, nil, nil, self.time - 6
    end
    if parked and gap < 14 + d.v * 2.2 and not line and not d.round then
      if d.v < 1.5 or parked ~= 'known' then d.stuck = d.stuck or self.time end
      if d.hold then -- in the middle of a junction: the junction knows a way, or it goes back out of it
        if self.time > (d.tryAt or 0) then
          d.tryAt = self.time + 1
          if d.arc and d.arc.px and d.stuck and self.time - d.stuck > 5 and d.v < 0.3 then d.arc, d.stuck = nil, self.time - 3.5 end -- a way round that leads nowhere: look again
          local way = not (d.arc and d.arc.px) and order.around(self, d, d.hold, true)
          if way == 'clear' then goRound(self, d, gap, who, parked == 'known')
          elseif way then if not order.meets(d, d.hold, way, self) then d.arc = way end
          elseif d.stuck and self.time - d.stuck > 5 and d.odo < (d.holdFrom or 0) then order.leave(d) -- not in it yet: somebody else first
          elseif d.stuck and self.time - d.stuck > 3 and not (d.noBack and self.time < d.noBack) then
            if clearBehind(self, d, 5) then d.backing, d.backTill, d.backMost, d.noBack = d.odo, self.time + 5, 5, self.time + 8
            else -- somebody close behind: he shall make room, and until then we take what there is
              local waits = self.time - d.stuck
              giveRoom(self, d, 5)
              for m = 3, 1.5, -0.5 do
                if waits > 6 and not d.backing and clearBehind(self, d, m + 0.8) then d.backing, d.backTill, d.backMost, d.noBack = d.odo, self.time + 4, m, self.time + 6 end
              end
            end
          end
        end
      else goRound(self, d, gap, who, parked == 'known') end
    elseif not d.round then
      d.stuck = nil
    end
    if d.shutAt and not d.round and parked and self.time - d.shutAt > 6 then turnRound(self, d, gap) end
    if not d.stuck then d.no, d.shutAt = nil, nil end
    if d.round and d.odo > d.round and d.passing and d.odo < d.passMost and d.passing.x then -- not past it yet?
      local rx, ry = d.passing.x - d.x, d.passing.y - d.y
      local fwd = rx * d.hx + ry * d.hy
      if fwd > -(d.length + d.passing.length) / 2 - 3 - d.v * 0.2 and fwd < 40 and abs(rx * d.hy - ry * d.hx) < 8 then d.round = d.odo + 3 end
    end
    if d.round and d.odo > d.round then d.round, d.side, d.stuck, d.passing = nil, nil, nil, nil end
  else
    d.round, d.passing, d.stood, d.hopeless, d.faced = nil, nil, nil, nil, nil
  end
  if d.mode == 'drive' then giveWay(self, d, gap, v, who, lane) end
  if d.round and not d.passing and not (who and who.of and who.of.n and not parks(who)) then d.a = max(d.a, d.v < 4 and gap and gap > 1.2 and 1 or d.a) end
  d.latWant = want
  -- half way round it and too close to it to steer: a copy may creep sideways
  d.creeps = d.round and not d.real and d.stood and self.time - d.stood > 2 and parked and gap < 2 or nil
end

local function step(self, d) -- onto the next piece of road
  d.prev, d.e, d.straight = d.e, table.remove(d.plan, 1), nil
  self:plan(d)
  d.lane = pickLane(self, d, d.e)
end

local function stepBack(self, d) -- reversing over the start of this piece onto the one before
  local e = d.prev
  if not e or e == d.e.back then return false end
  table.insert(d.plan, 1, d.e)
  d.e, d.prev, d.s = e, nil, e.len
  return true
end

local function sideways(self, d, dt) -- a car that stands cannot move over
  local a = d.arc
  if a and a.on then -- the turn ends in the right lane. Round something: beside its curve
    local want = d.round and d.side and clamp(d.side - a.lat, -3.5, 3.5) or 0
    local most = (0.05 + abs(d.v) * 0.4) * dt
    a.off = a.off + clamp(want - a.off, -most, most)
    return
  end
  local most = min(d.mode == 'drive' and ((d.wild or d.rush) and 2.8 or 1.1) or d.quick or 1.6, ((d.creeps or d.faced and not d.real) and 0.35 or 0.05) + abs(d.v) * (d.round and (d.v < 4 and 0.6 or 0.45) or 0.28))
  if d.skirts then most = max(most, min(1.7, abs(d.v) * 0.5)) end
  -- it begins and ends softly, as with a steering wheel
  local want, v = clamp((d.latWant - d.lat) * 1.7, -most, most), d.latV or 0
  local acc = (abs(want) < abs(v) and 4 or 2.4) * dt
  v = v + clamp(want - v, -acc, acc)
  if abs(d.v) < 0.1 and not d.creeps then v = clamp(v, -most, most) end
  d.latV = v
  d.lat = d.lat + v * dt
end

local function here(d)
  local a = d.arc
  if a and a.on then d.x, d.y, d.z, d.hx, d.hy = order.beside(a, clamp((d.odo - a.at) / a.len, 0, 1)) return end
  d.x, d.y, d.z, d.hx, d.hy = roads.pose(d.straight ~= d.e and d.prev or nil, d.e, d.plan[1], d.s, d.lat) -- straight: its curve has ended on this piece
  local q = d.yaw or 0 -- the nose points where it goes, also when it moves over
  if abs(q) > 0.002 then
    local hx, hy = d.hx + d.hy * q, d.hy - d.hx * q
    local n = 1 / sqrt(hx * hx + hy * hy)
    d.hx, d.hy = hx * n, hy * n
  end
end

function Mind:along(d, way) -- so far along the pieces of road
  if way < 0 and d.s + way < 0 then stepBack(self, d) end
  d.s = max(0, d.s + way)
  while d.s > d.e.len and d.plan[1] do
    d.s = d.s - d.e.len
    step(self, d)
  end
end

function Mind:turned(d, t) -- how far it is through its turn
  local a = d.arc
  if t > 0.5 and not a.half then
    a.half = true
    d.lat, d.latWant, d.offLat = a.lat, a.lat, 0
  end
  if t >= 1 then
    d.lat = a.lat + a.off
    a.on, d.arc, d.straight = false, nil, d.e
  end
end

function Mind:move(d, dt)
  if d.swing then return self:swing(d, dt) end
  local v = max(d.backing and -BACK or 0, d.v + d.a * dt)
  local way = (d.v + v) * 0.5 * dt
  local a, along = d.arc, way
  if a then
    if not a.on and d.odo >= a.at then order.begin(d) end
    if a.on then
      along = way * a.way / a.len
      if d.odo + way < a.at - 0.01 then a.on, d.arc = false, nil end -- it has reversed out of it
    end
  end
  d.v, d.odo = v, d.odo + way
  self:along(d, along)
  if a and a.on and d.arc then self:turned(d, (d.odo - a.at) / a.len) end
  if d.s > d.e.len then d.s, d.v = d.e.len, 0 end
  sideways(self, d, dt)
  local q = a and a.on and 0 or v > 0.3 and clamp((d.latV or 0) / max(v, 2), -0.4, 0.4) or d.yaw or 0
  d.yaw = (d.yaw or 0) + (q - (d.yaw or 0)) * min(1, max(0, v) * dt / 1.2)
  here(d)
end

-- a real car: the game moved it, the mind only looks where it is now
function Mind:sync(d, x, y, z, hx, hy, v, dt)
  d.vf = v -- also backwards
  d.v = d.backing and v or max(0, v)
  d.odo = d.odo + (d.turnWay and v or d.v) * dt
  local a = d.arc
  if a and not d.turnWay and d.mode ~= 'wreck' and d.mode ~= 'park' then
    if not a.on and d.odo >= a.at - 0.5 then
      d.x, d.y, d.z, d.hx, d.hy = x, y, z, hx, hy
      order.begin(d)
    end
    if a.on then
      local t, off, far = order.track(a, x, y)
      if far < 25 then
        self:along(d, (t - a.t) * a.way)
        a.t = t
        sideways(self, d, dt)
        d.offLat = off - a.off
        d.x, d.y, d.z, d.hx, d.hy, d.lost = x, y, z, hx, hy, nil
        self:turned(d, t > 0.97 and 1 or t)
        return
      end
      a.on, d.arc = false, nil
    end
  end
  local s, lat = roads.project(d.e, x, y)
  if d.backing and s < 0 and stepBack(self, d) then s, lat = roads.project(d.e, x, y) end
  if d.mode == 'park' then
    d.s, d.lat, d.offLat, d.x, d.y, d.z, d.hx, d.hy = clamp(s, 0, d.e.len), lat, 0, x, y, z, hx, hy
    return
  end
  for _ = 1, 3 do
    local f = d.plan[1]
    if not f or d.turnWay then break end
    local s2, lat2 = roads.project(f, x, y)
    if s2 <= d.e.len - s or s < d.e.len - 40 then break end
    step(self, d)
    s, lat = s2, lat2
  end
  if d.mode == 'wreck' then -- it may stand across the road: then it is as wide as it is long
    local along = abs(hx * d.e.dx + hy * d.e.dy)
    local across = sqrt(max(0, 1 - along * along))
    if not d.wreckLong then d.wreckLong, d.wreckWide = d.length, d.width end
    d.length, d.width = along * d.wreckLong + across * d.wreckWide, along * d.wreckWide + across * d.wreckLong
  else d.wreckLong = nil end
  d.lost = abs(lat) > roads.half(d.e, s) + 6 or s < -15 or s > d.e.len + 15
  d.s, d.offLat = clamp(s, 0, d.e.len), lat - d.lat
  if abs(d.offLat) > 1.5 or d.round and abs(d.offLat) > 0.25 then d.lat, d.offLat = lat, 0 end -- pushed aside: it goes on from there. Going round something: where it really is counts
  sideways(self, d, dt)
  d.x, d.y, d.z, d.hx, d.hy = x, y, z, hx, hy
end

function Mind:ahead(d, metres) -- a place further on along its way
  local a = d.arc
  if a then
    local q = a.on and (d.real and a.t * a.len or d.odo - a.at) + metres or d.odo + metres - a.at
    if q > 0 and q <= a.len then return order.beside(a, q / a.len) end
    if q > a.len then
      return order.further(d, (a.on and (1 - (d.real and a.t or (d.odo - a.at) / a.len)) or 1) * a.way + (a.on and 0 or a.at - d.odo) + q - a.len, a.lat)
    end
  end
  local e, prev, s, i = d.e, d.straight ~= d.e and d.prev or nil, d.s + metres, 0
  while s > e.len and d.plan[i + 1] do
    s, prev, i = s - e.len, e, i + 1
    e = d.plan[i]
  end
  local lat, want = d.round and d.side or d.lat, d.latWant or d.lat
  if not d.round and d.mode == 'drive' and abs(want - lat) > 0.1 then -- it is on its way to the side: that is how far it will have come there
    local t = min(1, metres / max(9, d.v * 1.8))
    lat = lat + (want - lat) * t * t * (3 - 2 * t)
  end
  return roads.pose(prev, e, d.plan[i + 1], s, lat)
end

-- Somebody who is in our way without being on our way: in the middle of a junction, across the road, turning round. Metres, his speed our way, who
local spots = {}
function Mind:across(d)
  local reach, n = min(26, 9 + d.v * 1.6 + d.v * d.v / 9), 0
  local close, now = d.close, self.time
  if not close or now > d.closeAt or now < d.closeAt - 1 then -- who is round here at all: a few times a second is enough, everybody with everybody every time is not cheap
    if not close then close = {} d.close = close end
    d.closeAt = now + 0.25 + (d.n % 5) * 0.02
    local far, c = (reach + 22) ^ 2, 0
    local x, y = d.x, d.y
    for i = 1, #self.drivers do
      local o = self.drivers[i]
      if o.x and o ~= d and (o.x - x) ^ 2 + (o.y - y) ^ 2 < far then c = c + 1 close[c] = o end
    end
    for i = c + 1, #close do close[i] = nil end
  end
  for i = 1, #close do
    local o = close[i]
    if o ~= d and o.x and not o.unseen and o ~= d.skirts and abs(o.z - d.z) < 4 and not (d.arc and d.arc.avoid and d.arc.avoid[o] and o.v < 0.7) then
      local rx, ry = o.x - d.x, o.y - d.y
      local r2 = rx * rx + ry * ry
      local odd = (o.hold or o.mode == 'wreck' or o.turnWay or o.swing or o.mode == 'stop') and not (o.e == d.e and o.mode == 'drive' and not o.turnWay)
      -- and somebody who goes our way close by, in the next lane or out of another road: where the lanes come together the one behind lets him in
      -- somebody who stands and waits on another road, but his body is where we want to drive: not into him. After a while we creep on, else two could wait for each other for good
      local stands = not odd and o.e ~= d.e and abs(o.v) < 0.5 and o.mode ~= 'park' and d.real and (d.v > 0.5 or not d.stood or now - d.stood < 6)
      if (stands and r2 < (reach + 4) ^ 2 or odd and r2 < (reach + 4) ^ 2 or not odd and r2 < 169 and d.v > 0.1 and o.mode ~= 'park' and o.hx * d.hx + o.hy * d.hy > 0.2 and (o.e ~= d.e or abs(o.lat - d.lat) > 0.6) and abs(rx * d.hy - ry * d.hx) > 0.6 and abs(rx * d.hy - ry * d.hx) < 5) and rx * d.hx + ry * d.hy > (odd and -1 or 0.5) then
        local long, wide = o.wreckLong or o.length, o.wreckWide or o.width
        for k = 1, floor(min(reach, sqrt(r2) + 5) / 2) do
          local p = spots[k]
          if k > n then -- our way, every two metres and only as far as somebody is there
            p = p or {}
            spots[k], n = p, k
            p.x, p.y, p.z, p.hx, p.hy = self:ahead(d, k * 2)
          end
          local qx, qy = o.x - p.x, o.y - p.y
          local along = p.hx * o.hx + p.hy * o.hy
          local cross = abs(p.hx * o.hy - p.hy * o.hx)
          local beside = abs(qx * p.hy - qy * p.hx)
          if abs(qx * p.hx + qy * p.hy) < 1.1 and beside < (d.width + abs(along) * wide + cross * long) / 2 + (odd and 0.2 or stands and -0.15 or 0) then
            local gap = k * 2 + qx * p.hx + qy * p.hy - (d.length + abs(along) * long + cross * wide) / 2
            local soon = o.v < 1.5 or o.v * (gap / max(2, d.v)) < long / 2 + 3 -- else it is gone until we are there
            local mutual = o.whom == d and (o.mode == 'drive') and d.n < o.n and (o.v > 1.5 or beside > (d.width + abs(along) * wide + cross * long) / 2 - 0.3) -- each waits for the other: this one goes, if it does not go right through him
            if soon and not mutual and (not self.acrossGap or gap < self.acrossGap) then self.acrossGap, self.acrossV, self.acrossWho = gap, o.v * along, o end
            break
          end
        end
      end
    end
  end
  local g, v, who = self.acrossGap, self.acrossV, self.acrossWho
  self.acrossGap, self.acrossV, self.acrossWho = nil, nil, nil
  return g, v, who
end

---------------------------------------------------------------------------------------------------
-- Fair at 200 km/h: never both lanes shut where the player comes past
---------------------------------------------------------------------------------------------------

function Mind:fair(me)
  if not me or me.speed < FAST then return end
  local D = self.drivers
  for i = 1, #D do
    local d = D[i]
    d.fwd = nil
    if d.x then
      local rx, ry = d.x - me.x, d.y - me.y
      local fwd = rx * me.dx + ry * me.dy
      if fwd > 0 and fwd < 450 and abs(rx * me.dy - ry * me.dx) < 25 + fwd * 0.25 then d.fwd, d.with = fwd, me.dx * d.hx + me.dy * d.hy end
    end
  end
  for i = 1, #D do
    local d = D[i]
    if d.fwd and d.with > 0.5 then
      local mine = d.fwd / max(5, me.speed - d.v)
      for k = 1, #D do
        local o = D[k]
        if o ~= d and o.fwd and o.mode ~= 'wreck' then
          if o.with < -0.5 and o.e.two then
            local meet = (o.fwd - d.fwd) / max(1, o.v + d.v)
            if abs(meet) < 9 and abs(meet - mine) < 1.6 then -- they would pass each other just as the player arrives
              for n = 1, 2 do
                local c = n == 1 and o or d
                if not c.fairTill or self.time > c.fairTill then c.fairs, c.much = self.random() < 0.65, between(self.random, 0.5, 1) end -- not everybody sees that coming
                c.fairTill = self.time + 6
                if c.fairs and c.role ~= 'racer' and not c.kept and (c.mode == 'drive' or c.mode == 'pull' or c.mode == 'aside') then
                  local lane = roads.lane(c.e, c.s, c.lane)
                  local want = lane + (edge(self, c) - lane) * (c.much or 1)
                  if c.mode ~= 'aside' then
                    mode(self, c, 'aside', 3)
                    c.cameFrom, c.quick = nil, 2.2
                  end
                  c.till = max(c.till, self.time + 1.5)
                  if free(self, c, want) then c.side = want end
                  c.slow = n == 1 and max(4, c.v * 0.4) or max(6, c.v * 0.85) -- the one coming towards the player slows down most
                end
              end
            end
          elseif o.with > 0.5 and o.lane ~= d.lane and abs(o.fwd - d.fwd) < 16 and o.fwd < d.fwd and o.mode == 'drive' then
            o.ease = self.time + 2 -- side by side: the one behind falls back
          end
        end
      end
    end
  end
end

---------------------------------------------------------------------------------------------------

-- S as in traffic.lua. S.things: everything on the road that is not ours. d.real: a real car, moved by the game (sync comes first)
function Mind:update(dt, S)
  self.time, self.frame = self.time + dt, self.frame + 1
  self.chaseTime = S.chase and self.chaseTime + dt or 0
  self.things, self.me, self.rival = S.things, nil, nil
  for i = 1, #S.things do
    local t = S.things[i]
    t.clock = self.time
    if t.kind == 'me' then self.me = t elseif t.race then self.rival = t end
  end
  self.locateIn = self.locateIn - dt
  if self.locateIn <= 0 then
    self.locateIn = 0.1
    for i = 1, #S.things do locate(self, S.things[i]) stays(self, S.things[i]) end
    lookAround(self)
    lookForTurners(self)
    order.tidyGates(self)
  end
  self.fairIn = self.fairIn - dt
  if self.fairIn <= 0 then self.fairIn = 0.2 self:fair(self.me) end
  local D, me, loud = self.drivers, self.me, 0
  for i = 1, #D do
    if D[i].siren then
      loud = loud + 1
      self.loud[loud] = D[i]
    end
  end
  for i = #self.loud, loud + 1, -1 do self.loud[i] = nil end
  for i = 1, #D do
    local d = D[i]
    if not d.x then here(d) end
    d.nextThink = d.nextThink - dt
    if d.nextThink <= 0 then
      local far = me and (me.x - d.x) ^ 2 + (me.y - d.y) ^ 2 or 0
      d.nextThink = far < 200 * 200 and 0.1 or far < 400 * 400 and 0.2 or 0.35
      self:think(d, S)
      if d.ease and self.time < d.ease and d.a > -1 then d.a, d.by = -1, 'falls back' end
    end
    if not d.real and d.mode ~= 'park' then -- every: nobody looks at it, then it moves less often
      local every, owed = d.every or 1, (d.owed or 0) + dt
      if every <= 1 or (d.n + self.frame) % every == 0 then
        d.owed = 0
        self:move(d, owed)
      else d.owed = owed end
    end
  end
end

return M
