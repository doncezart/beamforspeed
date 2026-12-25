-- The head of somebody who wants to get away at any price: the driver of the bank truck, and the guard in the car behind it.
-- He looks for a way over the road network, and on that way he does what hurts the player most just now: closes the door on him, swerves into
-- him, holds him on the wrong side when somebody comes, squeezes him to the outside of a bend, brakes in front of him, rams through him.
-- The pedals and the wheel are worked by V/policecommand/driver.lua, through V/beamforspeed/getaway.lua.
-- Plain maths and no game calls. s = metres along the way, l = metres to the right of the middle of the road, as in raceRoute.lua.

local M = {}

local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')
local routes = require('/lua/ge/extensions/beamforspeed/lib/raceRoute')

local sqrt, abs, min, max, floor = math.sqrt, math.abs, math.min, math.max, math.floor
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local FAR, POPS = 3500, 300        -- m of road he looks over, and places per order while he does: no hitch
local ENDS = 420                   -- m of way left when he looks for more
M.KINDS = {
  -- corner: part of the grip he uses in bends. A bank truck holds 5.9 m/s2 before it tips or slides (its own data sheet), the police use 8 at 1.
  -- top: m/s. town, plus: times the limit and m/s on top. side: m/s it moves over with
  truck = {corner = 0.5, wild = 0.09, top = 36, town = 2.1, plus = 8, side = 2.2, swerve = 3.6, brakes = true},
  van = {corner = 0.62, wild = 0.08, top = 40, town = 2.2, plus = 9, side = 2.6, swerve = 4.2, brakes = true},
  guard = {corner = 0.8, wild = 0.06, top = 46, town = 2.6, plus = 12, side = 3.2, swerve = 4.8, guard = true},
  thief = {corner = 0.74, wild = 0.05, top = 44, town = 2.4, plus = 10, side = 3, swerve = 3.6, flees = true}, -- a stolen car: he only wants to be gone, and fights nobody
  armor = {corner = 0.66, wild = 0.06, top = 42, town = 2.4, plus = 11, side = 2.7, swerve = 4.4, guard = true}, -- 3.5 t, high and heavy
}
-- He is no racer: far in front he takes it easier, so a player who has spun has a chance to come back. {m, part of his speed}
M.EASE = {{90, 1}, {200, 0.72}, {320, 0.62}}

-- o: {net = raceRoute net, closest = function(x, y, z) -> n1, n2, distance, random, log = function(text)}
function M.new(kind, o)
  return {kind = kind, k = M.KINDS[kind], o = o, random = o.random or math.random, time = 0, rest = 1.5, brakeRest = 5, huntRest = 9, shift = 0, stood = 0, free = 0, frees = 0, lost = 0, detourIn = 14, moves = {},
    cmd = {}, path = {}, cars = {}, road = {}, word = 'drives', panic = 0}
end

local function log(h, text) if h.o.log then h.o.log(text, true) end end
local function say(h, word, why)
  if h.word == word then return end
  h.word = word
  h.moves[word] = (h.moves[word] or 0) + 1
  if word ~= 'flees' and word ~= 'blocks' then log(h, h.kind .. ': ' .. word .. (why and ' (' .. why .. ')' or '')) end
end

---------------------------------------------------------------------------------------------------
-- The way
---------------------------------------------------------------------------------------------------

-- the end of the way he likes best. old: the way he wants to leave as soon as he can
local function pick(h, look, old)
  local known = {}
  if old then for _, n in ipairs(old.nodes) do known[n] = true end end
  look:reach() -- counts what is behind every place
  local best, bestScore
  for _, node in ipairs(look.order) do
    local d = look.dist[node]
    if look.deep[node] == d and d > (old and 900 or 60) then -- a detour has to lead somewhere
      local score = min(d, 2200) / 2200 * 6 - look.wind[node] / max(1, d) * 40 - look.thin[node] / max(1, d) * 3 + h.random() * 1.2
      if old then -- where does it leave the old way?
        local at = node
        while at and not known[at] do at = look.prev[at] end
        local out = at and look.dist[at] or 0
        score = score + (at == node and -4 or out < 350 and 3 or 0)
      end
      if not best or score > bestScore then best, bestScore = node, score end
    end
  end
  return best
end

local function seek(h, t, why, old)
  if h.look then return end
  local n1, n2, dist = h.o.closest(t.x, t.y, t.z)
  if not n1 or dist > 40 then return end
  local look = h.o.net:search(t.x, t.y, t.dx, t.dy, n1, n2, FAR, max(0, t.speed) * (old and 0.8 or 1))
  local back
  if not look then look, back = h.o.net:search(t.x, t.y, -t.dx, -t.dy, n1, n2, FAR, 0), true end
  if look then h.look, h.lookWhy, h.lookOld, h.lookBack = look, why, old, back end
end

local function think(h, t)
  local look = h.look
  if not look then return end
  if not look:more(POPS) then return end
  h.look = nil
  local node = pick(h, look, h.lookOld)
  if node and look.dist[node] < 150 and not h.lookBack then -- a dead end: turn round
    local n1, n2 = h.o.closest(t.x, t.y, t.z)
    local other = n1 and h.o.net:search(t.x, t.y, -t.dx, -t.dy, n1, n2, FAR, 0)
    if other then h.look, h.lookOld, h.lookBack, h.lookWhy = other, nil, true, 'dead end' return end
  end
  local nodes = node and look:nodes(node)
  local r = nodes and h.o.net:route(nodes, nil, look.from)
  if not r or r.length < 40 then h.noWay = h.time + 2 return end
  r:polish(30)
  h.r, h.s, h.lost, h.shift = r, nil, 0, 0
  log(h, string.format('%s: way of %d m, %s', h.kind, floor(r.length), h.lookWhy))
end

---------------------------------------------------------------------------------------------------
-- What to do to the player
---------------------------------------------------------------------------------------------------

local function start(h, kind, limit, why, side)
  h.move = {kind = kind, limit = limit, time = 0, side = side}
  say(h, kind, why)
end
local function stop(h, rest)
  h.move, h.rest = nil, rest
  say(h, 'flees')
end

-- which way the road bends in the next metres: + = to the right, rad
local function bendAhead(r, s, d)
  local _, _, _, ax, ay = r:at(s, 0)
  local _, _, _, bx, by = r:at(s + d, 0)
  return -math.atan2(ax * by - ay * bx, ax * bx + ay * by)
end

-- somebody coming the other way within this time, in his way or in the lane beside
local function oncoming(h, t, others, seconds)
  local best
  for i = 1, #others do
    local c = others[i]
    local rx, ry = c.x - t.x, c.y - t.y
    local a = rx * h.rx + ry * h.ry
    local v = -(c.dx * h.rx + c.dy * h.ry) * (c.speed or 0)
    if a > 0 and v > 2 and a < (max(0, t.speed) + v) * seconds and abs(rx * h.ry - ry * h.rx) < 9 then best = min(best or 1e9, a) end
  end
  return best
end

-- p: the player. a, b: how far he is ahead and to the right, along the road. da, db: the free metres between the two cars
local function decide(h, t, p, others, a, b, da, db, dt)
  local v, D = t.speed, h.panic
  local r = h.r
  h.rest, h.brakeRest, h.huntRest = h.rest - dt, h.brakeRest - dt, h.huntRest - dt
  local m = h.move
  local beside, behind = da < 0.8 and db > -0.5, a < 0 and da > 0.8
  if m then
    m.time = m.time + dt
    if m.kind == 'swerves' then
      if db < 0.3 then m.met = (m.met or 0) + dt end
      if m.time > m.limit or da > 2.5 or (m.met or 0) > 0.35 + 0.5 * D then return stop(h, h.k.guard and 0.8 or 1.9 - 1.1 * D) end
    elseif m.kind == 'squeezes' then
      if m.time > m.limit or da > 4 or b * m.side < 0 then return stop(h, 1.2) end
    elseif m.kind == 'brakes' then
      if m.time > m.limit or v < 6 or not behind or da > 25 then return stop(h, 1) end
    elseif m.kind == 'waits for you' then
      if beside or da < 2 or m.time > m.limit then return stop(h, 0) end
    elseif m.kind == 'rams' then
      if a < -2 or m.time > m.limit or da > 60 then return stop(h, 0.5) end
    end
    return
  end
  if v < 4 or h.k.flees then return end
  if beside and db < 5.5 and h.rest <= 0 then
    local side = b > 0 and 1 or -1
    local half = r:halfAt(h.s)
    local bend = bendAhead(r, h.s + 5, 25 + v * 1.4)
    local coming = side < 0 and p.speed > 4 and oncoming(h, t, others, 4) -- they drive on the right: he is on the wrong side
    local room = half - abs(h.l + b) - 1 -- m of road left beside him
    if coming then return start(h, 'squeezes', 2.6, 'somebody comes towards the player', side) end
    if bend * side < -0.25 then return start(h, 'squeezes', 2.4, 'to the outside of the bend', side) end
    return start(h, 'swerves', 1.7 + 0.8 * D, room < 2 and 'off the road with him' or 'he is beside', side)
  end
  if a > 0 and da > 0.5 and da < 45 and abs(b) < 3.2 and p.speed < v + 2 then
    return start(h, 'rams', 4, p.speed < 4 and 'he blocks the way' or 'he is in front')
  end
  if h.k.guard then return end
  if h.k.brakes and behind and da < 5 + v * 0.35 and abs(b) < 1.7 and v > 11 and h.brakeRest <= 0 and p.speed > v - 4 then
    h.brakeRest = 9 - 4 * D
    return start(h, 'brakes', 0.8 + 0.5 * D, 'he sits on the bumper')
  end
  -- desperate: he does not only defend himself any more
  if D > 0.45 and behind and da > 5 and da < 40 and h.huntRest <= 0 and v > 9 then
    h.huntRest = 13 - 6 * D
    return start(h, 'waits for you', 2.6, 'he wants the player beside him')
  end
end

---------------------------------------------------------------------------------------------------
-- The orders
---------------------------------------------------------------------------------------------------

local function wipe(list, from) for i = #list, from or 1, -1 do list[i] = nil end end

-- the cars he keeps clear of. The player is never one of them, and neither is his guard
local function near(h, t, others, reach)
  local cars, m = h.cars, 0
  for i = 1, #others do
    local c = others[i]
    if c.id ~= t.id and c.id ~= h.friend and m < 60 then
      local rx, ry = c.x - t.x, c.y - t.y
      local a = rx * t.dx + ry * t.dy
      if a > -8 and a < reach and abs(rx * t.dy - ry * t.dx) < 12 then
        cars[m + 1], cars[m + 2], cars[m + 3], cars[m + 4], cars[m + 5], cars[m + 6] = c.x, c.y, c.dx, c.dy, c.speed or 0, c.length or 4.6
        m = m + 6
      end
    end
  end
  wipe(cars, m + 1)
end

-- Somebody slower on his line: past him where there is room and nobody comes, otherwise he pushes on behind. Returns the line and a speed
-- A thief wants to get away with a car that still drives: he never uses the cars in front of him as brakes (from the recorded chases: "it just blasted
-- forward crashing into cars"). COMFORT: m/s2 he brakes with for somebody in his way
local COMFORT = 5.5
local function pass(h, t, others, line, half, v)
  local top, careful = 99, h.k.flees
  for i = 1, #others do
    local c = others[i]
    if c.id ~= t.id and c.id ~= h.friend then
      local rx, ry = c.x - t.x, c.y - t.y
      local a, b = rx * h.rx + ry * h.ry, rx * h.ry - ry * h.rx
      local w = (c.dx * h.rx + c.dy * h.ry) * (c.speed or 0)
      local free = a - (t.length + (c.length or 4.6)) * 0.5
      if a > 0 and free < 12 + v * 3 and abs(b) < 12 and w < v + 2 then
        local s = h.s + a
        local side = h.r:place(c.x, c.y, s, 40) and select(2, h.r:place(c.x, c.y, s, 40)) or h.l + b
        local need = (t.width + (c.width or 1.9)) * 0.5 + 0.5
        if abs(side - line) < need then
          local left, right = side - need, side + need
          local edge = half - t.width * 0.5
          local over = careful and 0 or 0.4
          local canLeft, canRight = left > -edge - over, right < edge + over
          if w < -2 then line = right < edge + 0.8 and right or line -- one who comes towards him: to the right of him
          elseif canLeft and not oncoming(h, t, others, careful and 6 or 4) then line = left
          elseif canRight then line = right
          elseif careful then line = clamp(line, -edge, edge)
          elseif free < 3 + v * 0.8 and h.panic < 0.5 then top = min(top, max(0, w) + max(1.5, free * 0.5)) end
        end
        local still = need - abs(side - h.l) -- m he has to move over until he is clear of him
        if careful and still > 0 then
          local other, gap = max(0, w), max(0, free - 2.5 - max(0, -w) * 1.5)
          local late = gap / (still / h.k.side + 0.4) -- no quicker than he gets past
          local stops = sqrt(2 * COMFORT * gap)
          local moves = abs(side - line) >= need - 0.05 and late or 0 -- 0: there is no way past, he stays behind
          top = min(top, other + max(gap > 0.5 and 1 or 0, min(stops, max(moves, gap * 0.35))))
        end
      end
    end
  end
  return line, top
end

-- the way the player has driven, for a guard
local CRUMB, CRUMBS = 6, 60        -- m between two marks of that way, and how many
local function crumbs(h, p)
  local trail = h.trail or {}
  h.trail = trail
  local last = trail[#trail]
  if not last or (last[1] - p.x) ^ 2 + (last[2] - p.y) ^ 2 > CRUMB * CRUMB then
    local mark = #trail >= CRUMBS and table.remove(trail, 1) or {}
    mark[1], mark[2] = p.x, p.y
    trail[#trail + 1] = mark
  end
  return trail
end

-- t: his own car {id, x, y, z, dx, dy, speed (along the nose), length, width}. p: the player, the same. others: everybody else.
-- health: 1..0. lead: the truck a guard looks after {x, y, speed}. Returns the orders, the same table every time, and never nil
function M.drive(h, t, p, others, health, dt, lead)
  h.time = h.time + dt
  h.panic = clamp(1 - (health or 1), 0, 1)
  local cmd, v, k, r = h.cmd, max(0, t.speed), h.k, h.r
  if k.guard then crumbs(h, p) end
  if h.hunts then h.hunts, h.r, h.stuck = nil, nil, 0 end -- back at the truck: the way he knew is an old one
  think(h, t)
  r = h.r
  cmd.push, cmd.cars, cmd.path, cmd.road = false, h.cars, h.path, h.road
  local d2 = sqrt((p.x - t.x) ^ 2 + (p.y - t.y) ^ 2)
  h.dist = d2

  -- where he is on his way
  local s, l
  if r then
    s, l = r:place(t.x, t.y, h.s, h.s and 50 + v * 2)
    if not s then s, l = r:place(t.x, t.y) end
    if not s or abs(l) > r:halfAt(s) + 10 then h.lost = h.lost + dt else h.lost = 0 end
    if h.lost > 1.2 then h.r, r = nil, nil elseif not s then r = nil end
  end
  if not r then
    if not h.r and not h.look and h.time > (h.noWay or 0) then seek(h, t, 'a new one') end
    -- nobody knows a road here: straight on, away from the player
    local x, y = t.dx, t.dy
    if d2 < 60 and (p.x - t.x) * x + (p.y - t.y) * y > 0 and v < 5 then x, y = (t.x - p.x) / max(1, d2), (t.y - p.y) / max(1, d2) end
    wipe(h.path) wipe(h.road) near(h, t, others, 40)
    cmd.x, cmd.y, cmd.z, cmd.speed = t.x + x * 25, t.y + y * 25, t.z or 0, 9
    return cmd
  end
  h.s, h.l = s, l
  local _, _, _, rx, ry = r:at(s, 0)
  h.rx, h.ry = rx, ry
  local a, b = (p.x - t.x) * rx + (p.y - t.y) * ry, (p.x - t.x) * ry - (p.y - t.y) * rx
  local da, db = abs(a) - (t.length + (p.length or 4.6)) * 0.5, abs(b) - (t.width + (p.width or 1.9)) * 0.5

  -- more road, or another one
  h.detourIn = h.detourIn - dt
  if not h.look and h.time > (h.noWay or 0) then
    if r.length - s < ENDS and (h.asked or 0) < h.time then h.asked = h.time + 4 seek(h, t, 'the old one ends')
    elseif h.detourIn <= 0 and d2 < 150 and not k.guard then
      h.detourIn = 16 + 14 * h.random()
      seek(h, t, 'a detour to shake him off', r)
    elseif a > 25 and a < 160 and p.speed < 5 and abs(h.l + b) < r:halfAt(s) + 1 and h.panic < 0.6 and (h.blockAt or -99) < h.time - 8 then
      h.blockAt = h.time -- he waits across the road: is there a way round him? If there is none he gets rammed
      seek(h, t, 'round the block', r)
    end
  end

  -- standing, or creeping along a wall: off it, backwards and forwards by turns. Whoever is in the way gets pushed
  local nose = t.dx * rx + t.dy * ry
  if h.free > 0 then
    h.free = h.free - dt
    local back = h.freeBack
    say(h, back and 'backs off' or 'pushes free')
    wipe(h.path) wipe(h.road) wipe(h.cars)
    local side = h.freeSide * 0.35
    if back then cmd.x, cmd.y, cmd.speed = t.x - t.dx * 14 + t.dy * side * 14, t.y - t.dy * 14 - t.dx * side * 14, -7
    else cmd.x, cmd.y, cmd.speed = t.x + t.dx * 14 + t.dy * side * 14, t.y + t.dy * 14 - t.dx * side * 14, 9 end
    cmd.z, cmd.push = t.z or 0, true
    if h.free <= 0 or not back and t.speed > 6 then h.free, h.stood = 0, 0 h.rest = 0.5 end
    return cmd
  end
  if abs(t.speed) < 1.6 then h.stood = h.stood + dt elseif abs(t.speed) > 5 then h.stood, h.frees = max(0, h.stood - 2 * dt), v > 10 and 0 or h.frees end
  if h.stood > 1.3 then
    h.frees = h.frees + 1
    h.stood, h.move = 0, nil
    h.freeBack = h.frees % 2 == 1
    h.freeSide = (h.frees % 4 < 2 and 1 or -1) * (l > 0 and 1 or -1)
    h.free = h.freeBack and 1.7 or 1.9
  end

  decide(h, t, p, others, a, b, da, db, dt)
  local m = h.move and h.move.kind
  local half = r:halfAt(s + v)
  local edge = max(0, half - t.width * 0.5 - 0.3)
  local from = s + t.length * 0.5

  -- which line
  local want = r:raceAt(s + v)
  local rate = k.side
  local blocks = false
  if k.guard and lead then -- beside the truck he is in its way: he stays behind it, or comes for the player
    if a > -45 and a < 60 and d2 < 60 then want = clamp(l + b, -edge, edge) end
  elseif not k.flees and a < 0 and da > 1 and da < 34 and p.speed > v - 3 then -- somebody comes up behind: he closes the door
    local door = clamp(l + b, -edge, edge)
    if h.panic < 0.25 and r:twoWay(s) then local own1, own2 = r:ownAt(s) door = clamp(door, min(own1 + t.width * 0.3, edge), max(own2 - t.width * 0.5, -edge)) end
    if door >= 0 or not oncoming(h, t, others, 4.5) then want, blocks = door, true end
  end
  if blocks and not m then say(h, 'blocks', 'somebody comes up behind') elseif not m and h.word ~= 'flees' then say(h, 'flees') end
  local line, slow = pass(h, t, others, want, half, v)
  if m == 'squeezes' or m == 'swerves' then
    local over = m == 'swerves' and 1.7 or 0.4
    local out = edge + 0.5 + (m == 'swerves' and 0.9 * h.panic or 0)
    line, rate = clamp(l + h.move.side * (max(0, db) + over), -out, out), k.swerve
    slow = 99
  elseif m == 'rams' then line, rate = clamp(l + b, -edge - 0.4, edge + 0.4), k.swerve end
  h.shift = clamp(h.shift + clamp(line - h.shift, -rate * dt, rate * dt), l - 2.6, l + 2.6)

  -- how fast
  local corner = (t.grip or 1) * (k.corner + k.wild * h.panic)
  local speed = roadnet.cornerSpeed(r, routes.raceLine, from, v, corner)
  speed = min(speed, k.top, r:limitAt(s + v * 2) * k.town + k.plus, r:crestSpeed(from, v) * 0.95)
  if slow < speed then speed = slow end
  if nose < 0.3 then speed = min(speed, 9) end -- it has turned round: slowly until it points the right way
  if not k.guard and a < 0 then
    local e, part = M.EASE, 1
    for i = 1, #e do
      local lo = e[i]
      local hi = e[i + 1]
      if da >= lo[1] then part = hi and da < hi[1] and lo[2] + (hi[2] - lo[2]) * (da - lo[1]) / (hi[1] - lo[1]) or lo[2] end
    end
    speed = speed * part
  end
  if m == 'brakes' then speed = 0.4 * v
  elseif m == 'waits for you' then speed = min(speed, max(7, p.speed - 5))
  elseif (m == 'swerves' or m == 'squeezes') then speed = min(speed, max(6, p.speed + clamp(a * 0.8, -3, 3)))
  elseif k.guard and lead then
    local gap = (lead.x - t.x) * rx + (lead.y - t.y) * ry -- m the truck is in front
    if d2 < 45 and a > -30 and a < 45 then
      -- in front of the player he is a rolling road block, but not one that lets the truck drive away alone
      speed = min(speed, max(5, p.speed + clamp(a * 0.5, -3, 7), a < -3 and 0.8 * lead.speed or 0))
    else speed = min(speed, max(4, lead.speed + clamp((gap - 14) * 0.35, -8, 12))) end
  end

  -- where to
  near(h, t, others, 30 + v * 2)
  local ahead = clamp(v * (0.72 + 0.2 * clamp((v - 18) / 14, 0, 1)), 10, 60)
  local path, road = h.path, h.road
  local shoved = m == 'swerves' or m == 'rams' and da < 25 or k.guard and d2 < 22
  if shoved then
    wipe(path)
    local d = max(9, v * (m == 'swerves' and 0.75 or 0.6)) -- a short aim is a hard turn of the wheel
    if m == 'swerves' then cmd.x, cmd.y, cmd.z = r:at(from + d, h.shift + (line - h.shift) * 0.6)
    else -- right at him, where he will be
      local when = clamp(max(0, da) / max(6, v - (p.vx or 0) * rx - (p.vy or 0) * ry), 0, 1)
      local px, py = p.x + (p.vx or 0) * when, p.y + (p.vy or 0) * when
      local gx, gy = px - t.x, py - t.y
      local far = max(1, sqrt(gx * gx + gy * gy))
      if gx * t.dx + gy * t.dy < far * 0.5 then cmd.x, cmd.y, cmd.z = r:at(from + d, clamp(l + b, -edge, edge))
      else cmd.x, cmd.y, cmd.z = px + gx / far * 6, py + gy / far * 6, t.z or 0 end
    end
    cmd.push = 2
  else
    cmd.x, cmd.y, cmd.z = r:at(from + ahead, clamp(h.shift, -r:halfAt(from + ahead), r:halfAt(from + ahead)))
    local n, d0, d1 = 0, max(5, ahead * 0.6), clamp(v * 1.5 + 9, 16, 70)
    for d = d0, d1, max(5, (d1 - d0) / 6) do
      local x, y = r:at(from + d, clamp(h.shift, -r:halfAt(from + d) + 1, r:halfAt(from + d) - 1))
      path[n + 1], path[n + 2], n = x, y, n + 2
    end
    wipe(path, n + 1)
    if m == 'squeezes' then cmd.push = 2 end
  end
  local x, y, _, dx, dy = r:at(from, 0)
  local wide = r:halfAt(from)
  road[1], road[2], road[3], road[4], road[5], road[6], road[7], road[8] = x, y, dx, dy, wide, wide, 0, 0
  cmd.speed = max(0, speed)
  return cmd
end

-- The truck stands, or is gone: from now on a guard only wants the player. He follows the way the player has driven, and close up he comes straight
-- at him. For the way round a block of houses he is no good: h.stuck tells for how long he has got nowhere, h.off that he is too far away
M.SHOVE, M.LEAVE = 1, 4            -- s he pushes at a stretch, and s between two pushes
M.STRAIGHT = 24                    -- m: closer than this he comes straight at him
function M.hunt(h, t, p, others, health, dt)
  h.time = h.time + dt
  h.panic = clamp(1 - (health or 1), 0, 1)
  local cmd, v, k = h.cmd, max(0, t.speed), h.k
  if not h.hunts then h.hunts, h.move, h.look, h.free = true, nil, nil, 0 log(h, h.kind .. ': comes after the player') end
  local trail = crumbs(h, p)
  local rx, ry = p.x - t.x, p.y - t.y
  local d = sqrt(rx * rx + ry * ry)
  h.dist = d
  cmd.cars, cmd.path, cmd.road, cmd.z = h.cars, h.path, h.road, t.z or 0
  wipe(h.path) wipe(h.road) near(h, t, others, 30 + v * 2)
  local grip = (t.grip or 1) * (k.corner + k.wild * h.panic) * 8
  local speed = min(k.top, p.speed + clamp((d - 8) * 0.4, 3, 14))
  local from, best = nil, 900                                  -- where he is on the player's way: not more than 30 m beside it
  if d > M.STRAIGHT then
    for i = #trail, 1, -1 do local q = (trail[i][1] - t.x) ^ 2 + (trail[i][2] - t.y) ^ 2 if q < best then best, from = q, i end end
  end
  h.off = d > M.STRAIGHT and not from
  if from and from < #trail then
    local reach = max(9, v * 0.8)
    local to = min(#trail, from + max(1, floor(reach / CRUMB + 0.5)))
    cmd.x, cmd.y = trail[to][1], trail[to][2]
    local n = 0
    for i = to, min(#trail, to + 5) do h.path[n + 1], h.path[n + 2], n = trail[i][1], trail[i][2], n + 2 end
    for i = from, min(#trail - 4, from + 14), 2 do              -- what the bends of that way allow
      local a, b, c = trail[i], trail[i + 2], trail[i + 4]
      local ax, ay, bx, by = b[1] - a[1], b[2] - a[2], c[1] - b[1], c[2] - b[2]
      local bend = abs(math.atan2(ax * by - ay * bx, ax * bx + ay * by)) / (CRUMB * 2)
      speed = min(speed, sqrt(grip / max(0.004, bend) + 9 * max(0, (i - from) * CRUMB - 6)))
    end
    cmd.push = false
  else -- straight at him, where he will be
    local when = clamp(d / max(8, v), 0, 1)
    local gx, gy = rx + (p.vx or 0) * when, ry + (p.vy or 0) * when
    local far = max(1, sqrt(gx * gx + gy * gy))
    cmd.x, cmd.y = t.x + gx + gx / far * 5, t.y + gy + gy / far * 5
    if gx * t.dx + gy * t.dy < far * 0.3 then speed = min(speed, 10) end -- he has to turn round first
    if h.off then speed = min(speed, 13) end
    -- Only as much faster as the player drives away from him: who stands, or comes towards him, is pushed and not smashed to pieces
    local away = max(0, ((p.vx or 0) * rx + (p.vy or 0) * ry) / max(1, d))
    speed = min(speed, away + sqrt(6 * 6 + 7 * max(0, d - 12)))
    cmd.push = 2
  end
  h.stuck = d > 11 and abs(t.speed) < 1.2 and (h.stuck or 0) + dt or 0
  -- He does not shove a player who stands or creeps across half the town: after a push he lets go for a while, then he comes again
  h.leave = max(0, (h.leave or 0) - dt)
  h.pushed = d < 7 and p.speed < 9 and (h.pushed or 0) + dt or 0
  if h.pushed > M.SHOVE then h.leave, h.pushed = M.LEAVE, 0 end
  say(h, h.leave > 0 and 'lets go' or d < M.STRAIGHT and 'rams' or 'follows')
  cmd.speed = max(3, speed)
  if h.leave > 0 then cmd.speed, cmd.push, h.stuck = 0, false, 0 end
  return cmd
end

return M
