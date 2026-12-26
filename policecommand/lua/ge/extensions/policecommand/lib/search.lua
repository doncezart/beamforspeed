-- The search after the suspect got out of sight: patrol cars in the area, where they drive, and how they notice it.
-- They do not know where it is. They drive round the last known place, and now and then one of them happens to come by.
-- Being noticed is a meter from 0 to 1 (suspicion): full = found, the chase goes on. While it is not empty nobody gives up.
-- Plain numbers and no game calls, so it can be tested outside BeamNG. lib/dispatch.lua puts the cars there, lib/tactics.lua drives them.
--
-- net: the road network, see lib/roadnet.lua. sus: x, y, z, dx, dy, speed. units: police cars that can drive

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')

local sqrt, abs, min, max, huge = math.sqrt, math.abs, math.min, math.max, math.huge
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
local function gap(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

M.CARS = {3, 3, 4, 4, 5, 5, 6, 6, 7, 7}     -- cars that search, by heat level
M.NEAR, M.FAR = 200, 600                    -- m from the suspect: patrol cars appear between these; further away than FAR they are of no use
local CLOSE = 20                            -- m: this close with a clear view it is found at once
local ROUND = 35                            -- m: this close they also notice what is beside and behind them
local HALF = 0.85                           -- rad to each side of the nose: what a driver looks at
local LOOK = 0.06                           -- s between two looks, one car each
local CLUE = 0.3                            -- from here on they go and see what that was
local AGAIN = 50                            -- s until they look at the same place again
local DRAIN, DRAIN_WAIT = 0.18, 1.2         -- per s, once nobody has seen anything for DRAIN_WAIT s
local AREA, GROW, WIDEST = 120, 5.5, 450    -- m, m/s, m: how far round the last known place they look. The circle on the map is the same one
local EXITS = 4                             -- every so many cars watch the junctions just outside instead
local MAIN = 0.6                            -- a road this big (see size) is always driven along
local HID = 0.4                             -- times as quickly noticed by a patrol that only passes, for somebody in a good hideout
local STILL = 1.2                           -- the time runs this much faster for somebody who stands still where nobody sees it

function M.range(level) return 130 + 5 * level end -- m
function M.exact(level) return 0.08 + 0.04 * level end -- how often they look into the small street where the suspect is
function M.every(level) return 25 - 15 * (level - 1) / 9 end -- s until the next car happens to come by

local Search = {}
Search.__index = Search
Search.FAR = M.FAR

-- clear(u, sus): is there nothing solid between a police car and the suspect?
function M.new(random, clear)
  return setmetatable({random = random or math.random, clear = clear or function() return true end, active = false, suspicion = 0, routes = 0,
    view = {active = false, suspicion = 0, x = 0, y = 0, radius = 0}}, Search)
end

function Search:start(sus, level, net)
  self.sus, self.net, self.routes, self.phoned, self.checked, self.from = sus, net, 0, nil, nil, 0
  self.active, self.suspicion, self.time, self.level, self.begun = true, 0, 0, level, level
  self.lookIn, self.next, self.unseenFor, self.stillFor = 0, 0, 99, 0
  self.passers, self.turn = {}, 0
  self.passIn, self.been, self.near, self.area, self.clue, self.told = M.every(level) * 0.5, {}, nil, nil, nil, false
  self.dx, self.dy, self.moved = sus.dx, sus.dy, sus.moved
  self:centre(sus.x, sus.y, sus.z, AREA)
end

function Search:stop(units)
  if not self.active then return end
  self.active, self.suspicion, self.near, self.area, self.clue = false, 0, nil, nil, nil
  local v = self.view
  v.active, v.suspicion, v.by = false, 0, nil
  for _, u in ipairs(units or {}) do u.sight, u.glimpse = nil, nil end
end

-- nobody has seen it for this many seconds already when the search begins: it may have come further
function Search:grow(seconds) self.radius = min(WIDEST, self.radius + GROW * seconds) end

-- the place they search round
function Search:centre(x, y, z, radius) self.x, self.y, self.z, self.radius, self.area = x, y, z, radius, nil end

---------------------------------------------------------------------------------------------------
-- Being noticed
---------------------------------------------------------------------------------------------------

-- How fast the meter fills when this car has a clear view, per second. 0 = it does not look there. off: the suspect is off the road
function M.rate(u, sus, range, off)
  local rx, ry = sus.x - u.x, sus.y - u.y
  local dist = sqrt(rx * rx + ry * ry)
  local hide = sus.hide or 0 -- in the woods, see air.lua
  if dist < CLOSE * (1 - 0.4 * hide) then return huge end
  range = max(ROUND, range * (1 - 0.75 * hide))
  local angle = math.acos(clamp((rx * u.dx + ry * u.dy) / dist, -1, 1))
  if dist > range or angle > HALF and dist > ROUND then return 0 end
  local near = clamp(1 - (dist - CLOSE) / (range - CLOSE), 0, 1)
  local rate = 0.1 + 1.2 * near * near
  rate = rate * (angle > HALF and 0.4 or 1 - 0.5 * angle / HALF)
  local v = sus.speed
  return rate * (1 - 0.5 * hide) * (off and (v < 1.5 and 0.35 or 0.75) or v < 1.5 and 0.8 or v > 20 and 1.4 or 1)
end

function Search:look(dt, sus, units, o)
  local range = M.range(self.level)
  self.lookIn = self.lookIn - dt
  if self.lookIn <= 0 then self.lookIn, self.next = LOOK, units[1] and self.next % #units + 1 or 0 end
  if self.lookIn == LOOK and units[1] then
    local u = units[self.next]
    local rate = M.rate(u, sus, range, o.off)
    u.glimpse = rate > 0 and self.clear(u, sus) and rate or nil
  end
  local best, all, by = 0, 0, nil
  for _, u in ipairs(units) do
    local s = u.sight or {}
    u.sight, s.range, s.half = s, range, HALF
    if u.glimpse then
      u.glimpsedAt = self.time
      all = all + u.glimpse
      if u.glimpse > best then best, by = u.glimpse, u end
    end
  end
  -- Patrols of the traffic that only pass by have eyes as well: they have heard whom everybody is looking for. One look each in turn
  local others, seen = o.others, self.passers
  if others and others[1] then
    if self.lookIn == LOOK then
      self.turn = (self.turn or 0) % #others + 1
      local c = others[self.turn]
      if c.patrol and not c.out and abs((c.z or 0) - (sus.z or 0)) < 14 then
        local rate = M.rate(c, sus, range, o.off) * (o.hideout and HID or 1)
        local e = seen[c.key] or {}
        seen[c.key] = e
        e.rate, e.at = rate > 0 and self.clear(c, sus) and rate or 0, self.time
      end
    end
    for i = 1, #others do
      local e = others[i].patrol and seen[others[i].key]
      if e and e.rate > 0 and self.time - e.at < LOOK * #others + 0.3 then
        all = all + e.rate
        if e.rate > best then best, by = e.rate, others[i] end
      end
    end
  end
  local rate = by and best + 0.25 * min(2, all - best) or 0 -- more eyes see more
  if best == huge or o.touched then rate = huge end
  if o.air then rate = rate + (o.off and 0.35 or sus.speed < 1.5 and 0.5 or 0.8) end
  if rate > 0 then
    self.unseenFor = 0
    self.suspicion = rate == huge and 1 or min(1, self.suspicion + rate * dt)
  else
    self.unseenFor = self.unseenFor + dt
    if self.unseenFor > DRAIN_WAIT then self.suspicion = max(0, self.suspicion - DRAIN * dt) end
  end
  self.view.by = by
  if self.suspicion > CLUE and rate > 0 then -- what they saw, and where. They only know the place, not where it goes from there
    local last = self.checked -- they were there a moment ago and found nothing: not again so soon
    if (not self.clue or gap(self.clue, sus) > 25) and not (last and self.time - last.time < AGAIN and gap(last, sus) < 40) then
      self.clue = {x = sus.x, y = sus.y, z = sus.z, time = self.time, all = not by or by.patrol} -- all: only the helicopter or somebody who passed by saw it, any car may go
      self.checked = self.clue
      self:centre(sus.x, sus.y, sus.z, 90)
    end
  elseif self.suspicion <= 0 then self.clue = nil end
end

---------------------------------------------------------------------------------------------------
-- Roads
---------------------------------------------------------------------------------------------------

local function links(net, node) local n = 0 for _ in pairs(net.graph[node] or {}) do n = n + 1 end return n end

-- how much of a main road this is, 0 to 1
local function size(net, a, b)
  local edge = (net.graph[a] or {})[b]
  if not edge then return 0 end
  local r = net.radius and min(net.radius[a] or 4, net.radius[b] or 4) or 4
  return (edge.drivability or 1) * clamp(r / 6, 0.2, 1) * ((links(net, a) < 2 or links(net, b) < 2) and 0.6 or 1)
end

local function nodesRound(net, x, y, z, far, limit)
  local a, b = net.closest(x, y, z, 700)
  if not a or not net.positions[a] or not net.positions[b] then return {} end
  local here = {x = x, y = y}
  local list = {}
  for node in pairs((net:search({[a] = gap(here, net.positions[a]), [b] = gap(here, net.positions[b])}, limit))) do
    local p = net.positions[node]
    if gap(p, here) < far then list[#list + 1] = {node = node, x = p.x, y = p.y, z = p.z} end
  end
  table.sort(list, function(p, q) return tostring(p.node) < tostring(q.node) end)
  return list, a, b
end

-- the roads round the suspect. Only for where cars appear and for the one that happens to come by
function Search:nearby(sus)
  local n = self.near
  if not n or self.time - n.time > 6 or gap(n, sus) > 100 then
    local list, a, b = nodesRound(self.net, sus.x, sus.y, sus.z, M.FAR, 1300)
    n = {x = sus.x, y = sus.y, time = self.time, list = list, a = a, b = b}
    self.near = n
  end
  return n
end

-- A place for a patrol car: on a road, out of sight, in a direction where nobody is yet. Returns x, y, z, dx, dy, or nil
-- free(x, y, z, dx, dy), seen(x, y, z): see lib/dispatch.lua. side: 1 = they drive on the right
function Search:spot(sus, units, free, seen, side)
  if self.moved then sus = self.moved end -- it was put somewhere else: they look where it was
  local net = self.net
  if not net then return end
  local list = {}
  for _, h in ipairs(self:nearby(sus).list) do
    local d = gap(h, sus)
    if d > M.NEAR + 20 and d < M.FAR - 40 then
      local apart = 1
      for _, u in ipairs(units) do
        if not u.out and u.x and gap(u, sus) > 1 then
          local dot = ((u.x - sus.x) * (h.x - sus.x) + (u.y - sus.y) * (h.y - sus.y)) / (gap(u, sus) * d)
          apart = min(apart, (1 - dot) * 0.5)
          if gap(u, h) < 90 then apart = -1 end
        end
      end
      h.score = 2 * apart + 0.5 * self.random() - abs(d - 330) / 400
      list[#list + 1] = h
    end
  end
  table.sort(list, function(p, q) if p.score ~= q.score then return p.score > q.score end return tostring(p.node) < tostring(q.node) end)
  for i = 1, min(16, #list) do
    local a = list[i]
    local best, most, one
    for other, edge in pairs(net.graph[a.node] or {}) do
      local p = net.positions[other]
      local len = p and gap(a, p) or 0
      if len > 12 and (edge.drivability or 1) >= 0.25 and not (edge.oneWay and edge.inNode ~= a.node) and links(net, other) > 1 then
        local dx, dy = (p.x - a.x) / len, (p.y - a.y) / len
        local cx, cy = self.x - a.x, self.y - a.y
        local score = (cx * dx + cy * dy) / max(1, sqrt(cx * cx + cy * cy)) + size(net, a.node, other) -- rather towards the middle, rather on a big road
        if not most or score > most then best, most, one = {dx = dx, dy = dy, len = len, z = p.z, node = other}, score, edge.oneWay end
      end
    end
    if best then
      local at = clamp(best.len * 0.3, 6, 25)
      local aside = one and 0 or (net.radius and min(net.radius[a.node] or 4, net.radius[best.node] or 4) or 4) * 0.5 * side
      local x, y, z = a.x + best.dx * at + best.dy * aside, a.y + best.dy * at - best.dx * aside, a.z + (best.z - a.z) * at / best.len
      local d = sqrt((x - sus.x) ^ 2 + (y - sus.y) ^ 2)
      if d > M.NEAR and d < M.FAR and free(x, y, z, best.dx, best.dy) and not seen(x, y, z) then return x, y, z, best.dx, best.dy end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Where they drive
---------------------------------------------------------------------------------------------------

local function job(line, node, pace) return {job = 'search', time = 0, till = 0, line = line, node = node, pace = pace} end

-- how fast a car on patrol drives: slowly enough to look around, but quickly to get there
function Search:pace(u)
  if self.time - self.from < 8 or gap(u, self) > self.radius + 250 then return 30 end
  return 13 + 0.6 * self.level
end

function Search:busy() return self.routes >= 2 end -- a road search is not free: two cars per frame, the others go on with what they do

-- the next part of its round for a car: u.solo gets a line to a place in the area
function Search:send(u, units)
  local net, sus = self.net, self.sus
  u.solo.pace = self:pace(u)
  if not net or not sus then return end
  self.routes = self.routes + 1
  if not self.area or self.time - self.area.time > 8 then
    self.area = {time = self.time, list = nodesRound(net, self.x, self.y, self.z, max(170, self.radius * 1.5), self.radius * 2.2 + 150)}
  end
  local forward = max(0, 1 - (self.time - self.from) / 20) -- at first they look where it was going
  local best, most
  local number = 0 -- which of the cars that search it is
  for _, other in ipairs(units) do if other.solo and other.solo.job == 'search' then number = number + 1 end if other == u then break end end
  local exits = number % EXITS == 0 and number > 0
  for _, h in ipairs(self.area.list) do
    local d, out = gap(h, u), gap(h, self) - self.radius
    if d > 90 and (exits and out > 0 or not exits and out <= max(0, 170 - self.radius)) then
      local rx, ry = h.x - self.x, h.y - self.y
      local score = self.random() - d / 900 + forward * (rx * self.dx + ry * self.dy) / max(1, sqrt(rx * rx + ry * ry))
      if self.time - (self.been[h.node] or -99) < 45 then score = score - 0.8 end
      if h.ends == nil then
        h.ends, h.size = links(net, h.node) < 2, 0
        for other in pairs(net.graph[h.node] or {}) do h.ends, h.size = h.ends or links(net, other) < 2, max(h.size, size(net, h.node, other)) end
      end
      score = score + h.size * (1.6 - 0.08 * self.level) -- rather on the main roads: a side street is a place to hide
      if h.ends then score = score - 0.7 end -- a dead end: not often
      if exits and links(net, h.node) > 2 then score = score + 0.6 end
      if gap(h, sus) > M.FAR then score = score - 0.6 end -- they would be taken away there
      for _, other in ipairs(units) do
        local p = other ~= u and other.solo and other.solo.node and net.positions[other.solo.node]
        if p and gap(p, h) < 120 then score = score - 0.7 end -- not the same corner as somebody else
      end
      if not most or score > most then best, most = h, score end
    end
  end
  if not best then return end
  self.been[best.node] = self.time
  local line = net:to(u, best.node)
  if line then u.solo.line, u.solo.node = line, best.node end
end

-- A way that leads past the place where the suspect is, and on from there. Not into every side road: mostly they take a
-- bigger one near it, or the next street.
function Search:wayPast(u, sus)
  local net = self.net
  local n = self:nearby(sus)
  local pos = net.positions
  local a, b = n.a, n.b
  if not a then return end
  local own = size(net, a, b)
  local best, most, others = nil, own * 1.15, {}
  for _, h in ipairs(n.list) do
    if gap(h, sus) < 170 then
      for other in pairs(net.graph[h.node] or {}) do
        local s = size(net, h.node, other)
        local mx, my = (h.x + pos[other].x) * 0.5 - sus.x, (h.y + pos[other].y) * 0.5 - sus.y
        if gap(pos[other], sus) < 250 then
          if s > most then best, most = {h.node, other}, s end
          if own < MAIN and mx * mx + my * my > 60 * 60 and h.node ~= a and h.node ~= b and other ~= a and other ~= b then others[#others + 1] = {h.node, other} end
        end
      end
    end
  end
  local exact = self.random() <= M.exact(self.level)
  if best and not exact then return self:along(u, sus, best[1], best[2]) end
  if not others[1] or exact then return self:along(u, sus, a, b) end
  local line, node
  for _ = 1, 3 do -- the next street, and not through this one on the way there
    local e = others[max(1, math.ceil(self.random() * #others))]
    line, node = self:along(u, sus, e[1], e[2])
    local apart = line ~= nil
    for _, p in ipairs(line and line.points or {}) do if (p[1] - sus.x) ^ 2 + (p[2] - sus.y) ^ 2 < 40 * 40 then apart = false break end end
    if apart then break end
  end
  return line, node
end

-- the way to the road between two nodes, along it and straight on
function Search:along(u, sus, a, b)
  local net = self.net
  local pos = net.positions
  local c, d = net.closest(u.x, u.y, u.z)
  if c == a and d == b or c == b and d == a then -- on the same bit of road: to the end behind the suspect
    local ex, ey = pos[b].x - pos[a].x, pos[b].y - pos[a].y
    if (sus.x - u.x) * ex + (sus.y - u.y) * ey < 0 then b = a end
    return net:to(u, b), b
  end
  local one, way1 = net:to(u, a)
  local two, way2 = net:to(u, b)
  if not one and not two then return end
  if not one or two and way2 < way1 then a, b, one = b, a, two end
  local points, length = one.points, 0
  while b and length < 220 do -- through, and straight on
    local p, q = pos[a], pos[b]
    points[#points + 1] = {q.x, q.y, q.z}
    length = length + gap(p, q)
    local on, straight
    for other, edge in pairs(net.graph[b] or {}) do
      if other ~= a and (edge.drivability or 1) >= 0.25 then
        local r = pos[other]
        local dot = ((q.x - p.x) * (r.x - q.x) + (q.y - p.y) * (r.y - q.y)) / max(0.1, gap(p, q) * gap(q, r))
        if dot > -0.2 and (not straight or dot > straight) then on, straight = other, dot end
      end
    end
    a, b = b, on
  end
  return roadnet.newLine(points), a
end

local function searching(u) return u.solo and u.solo.job == 'search' end

-- one of them happens to come by
function Search:comeBy(dt, sus, units)
  if self.moved then return end
  self.passIn = self.passIn - dt
  if self.passIn > 0 then return end
  local best, bestAway, coming = nil, 1200, 0
  for _, u in ipairs(units) do
    if searching(u) then
      local away = gap(u, sus)
      if u.solo.pass then coming = coming + 1
      elseif not u.solo.clue and away > 120 and away < bestAway then best, bestAway = u, away end
    end
  end
  self.passIn = 2
  if not best or coming >= (self.level >= 6 and 2 or 1) or self:busy() then return end
  self.routes = self.routes + 2
  local line, node = self:wayPast(best, sus)
  if not line then return end
  best.solo = job(line, node, 13 + 0.6 * self.level)
  best.solo.pass = true
  self.passIn = M.every(self.level) * (0.8 + 0.4 * self.random())
end

-- Something was noticed, or somebody phoned: these cars go to that place. most: how many
function Search:goSee(place, units, most, all)
  local sent = 0
  for _, u in ipairs(units) do if searching(u) and u.solo.clue and gap(u.solo.clue, place) < 40 then sent = sent + 1 end end
  while sent < most and not self:busy() do
    local best, bestAway = nil, all and 900 or 400
    for _, u in ipairs(units) do
      local saw = self.time - (u.glimpsedAt or -99) < 3
      if searching(u) and (all or saw) and not (u.solo.clue and gap(u.solo.clue, place) < 40) and self.time > (u.clueAgain or 0) then
        local away = gap(u, place)
        if away < bestAway then best, bestAway = u, away end
      end
    end
    if not best then return end
    self.routes = self.routes + 1
    best.clueAgain = self.time + 4
    local line = self.net:shadow(best, place.x, place.y, place.z)
    if line then
      best.solo = job(line, nil, bestAway > 250 and 26 or 16)
      best.solo.clue, sent = place, sent + 1
    end
  end
end

-- somebody phoned: this is where it is right now
function Search:call(sus)
  self.moved = nil
  self.dx, self.dy = sus.dx, sus.dy
  self:centre(sus.x, sus.y, sus.z, AREA * 0.7)
  self.phoned = {x = sus.x, y = sus.y, z = sus.z}
end

-- Somebody reports a crime of his: where that was, and hard = 0..1 how bad. The search begins again there, in a small circle, with the nearest cars first.
-- The worse it was, the more cars and the sooner the next one comes by. dx, dy: where he was heading
function Search:report(place, hard)
  self.moved, self.clue = nil, nil
  self.dx, self.dy = place.dx or self.dx, place.dy or self.dy
  self.from = self.time
  self:centre(place.x, place.y, place.z, AREA * (1 - 0.5 * hard))
  self.phoned = {x = place.x, y = place.y, z = place.z, most = 2 + math.floor(hard * 2.5), tries = 3}
  self.passIn = min(self.passIn, M.every(self.level) * (1 - 0.7 * hard))
end

---------------------------------------------------------------------------------------------------
-- Every frame of a search
---------------------------------------------------------------------------------------------------

-- o: others (police cars that are not part of the chase and only pass: {key, x, y, z, dx, dy, patrol = true}), hideout (it is in a good one), level, net, off (it is off the road), air (the helicopter sees it), touched (a police car touches it). Returns true when it is found.
function Search:update(dt, sus, units, o)
  self.time, self.net, self.sus, self.routes = self.time + dt, o.net, sus, 0
  self.level = max(o.level, self.begun - 2) -- the heat cools down quickly out of sight, the search does not
  self.radius = min(WIDEST, self.radius + GROW * dt)
  self.stillFor = sus.speed < 1 and self.stillFor + dt or 0
  self:look(dt, sus, units, o)
  if self.net then
    if self.clue then self:goSee(self.clue, units, self.suspicion > 0.6 and 2 or 1, self.clue.all)
    elseif self.phoned then
      local p = self.phoned
      self:goSee(p, units, p.most or 2, true)
      p.tries = (p.tries or 1) - 1 -- only two routes per frame: more than two cars take a few frames
      if p.tries <= 0 then self.phoned = nil end
    elseif not o.hideout then self:comeBy(dt, sus, units) end -- well hidden: nobody happens to come by
  end
  local v = self.view
  v.active, v.suspicion, v.x, v.y, v.radius = true, self.suspicion, self.x, self.y, self.radius
  return self.suspicion >= 1
end

-- how fast the time until they give up runs
function Search:clock()
  if self.suspicion > 0 then return 0 end
  return self.stillFor > 2 and STILL or 1
end

-- how many cars there should be, at most
function Search:cars() return self.moved and 2 or M.CARS[clamp(self.level, 1, #M.CARS)] end

return M
