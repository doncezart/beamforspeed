-- The police helicopter: how it flies and what it sees. A point with a speed and a lean, no physics.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG. helicopter.lua draws it.
-- It only knows where the suspect is while it sees it, or while somebody on the ground does (suspect.radio) and tells it.
-- It flies low and in front of the suspect, where the driver sees it: it guesses the way the suspect will take from the roads
-- (predict), picks a place over that way (place), and keeps a map of how high everything around it is (survey).

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local min, max, abs, sqrt, floor = math.min, math.max, math.abs, math.sqrt, math.floor
local sin, cos, atan2, exp, pi = math.sin, math.cos, math.atan2, math.exp, math.pi

local TOP = 72          -- m/s, about what a light police helicopter can do in a dive
local PUSH = 12.5       -- m/s2, sideways and forwards: a lean of about 50 degrees
local JERK = 55         -- m/s3, how fast that push may change
local CLIMB, SINK = 13, 8
local LOW = 13          -- m above the road it likes to fly
local ROOM, LEAVES = 10, 5.5 -- m it stays above ground, bridges and buildings, and above the tops of trees
local OVER = 12.5       -- m above the car when it is close to it
local FAR = 700         -- m, where it comes from
local EYES = 0.25       -- s between two looks
local WOODS = 0.4       -- hide (see M.thicket) from here on counts as a forest
local BELLY = 1.4       -- m the camera hangs below the middle
local CELL, BLOCK = 8, 32 -- m: one height is kept for every such square, trees are read in bigger ones
local MAP = 9000        -- so many squares are kept
local STEP, WAY = 8, 36 -- m between two points of the way ahead of the suspect, and how many
local THINK = 0.1       -- s between two plans
local TRACK = 20        -- places on its own way that are checked, 0.2 s apart
local WINDOW = 6        -- so many places on the way are put together to one
local NEAR = 48         -- m it keeps ahead of a slow car, more for a fast one
local HIGHER = 25       -- m more than that when houses or trees keep it high up, so that it stays in the windscreen
local SLOW = 0.6        -- s until its engine has moved it anywhere
local SOON = 0.5        -- s it is ahead of the driver's eyes: it needs that long to get anywhere
local ASIDE = 0.3      -- how far beside the way the car points it may be, to stay in the windscreen

local function clamp(v, a, b) return v < a and a or v > b and b or v end
local function smooth(v, a, b) v = clamp((v - a) / (b - a), 0, 1) return v * v * (3 - 2 * v) end
local function turnTo(a, b, step) -- from angle a towards angle b
  local d = (b - a + pi) % (2 * pi) - pi
  return a + clamp(d, -step, step)
end
local function off(a, b) return (b - a + pi) % (2 * pi) - pi end -- how far to turn from a to b

-- opts: fuel (s it can stay), rest (s until it is back), view, viewNight (m it can see), random (function)
function M.new(opts)
  opts = opts or {}
  local h = {
    fuelTime = opts.fuel or 300, rest = opts.rest or 120, view = opts.view or 450, viewNight = opts.viewNight or 320, random = opts.random or math.random,
    mode = 'away', wait = 0, fuel = 0, sees = false, visible = false, gone = false, dismissed = false,
    x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0, ax = 0, ay = 0, yaw = 0, turn = 0, pitch = 0, roll = 0,
    dx = 0, dy = 1, dz = 0, ux = 0, uy = 0, uz = 1, -- nose and roof
    know = {x = 0, y = 0, z = 0, vx = 0, vy = 0}, lost = {x = 0, y = 0, z = 0, vx = 0, vy = 0, t = 0}, exits = {},
    good = 0, bad = 0, lookIn = 0, wallIn = 0, wall = 0, steep = 0, unseen = 0, cover = 0, side = 1, news = {}, rays = 0, time = 0, distance = 0,
    -- what it knows about the ground: [square] = height
    tops = {}, leaves = {}, blocks = {}, roofs = {}, squares = 0,
    -- the way it expects the suspect to take: points STEP m apart, the first one at the suspect
    way = {n = 0, x = {}, y = {}, z = {}, done = 0, open = false}, chosen = {}, guess = nil, guessIn = 0,
    -- its own way of the next seconds: how high it has to be at each of those places
    need = {}, needAt = 0, needs = 0,
    predictIn = 0, thinkIn = 0, ray = 0, lead = 0, pace = 0, heading = 0, bend = 0, brakes = 0, still = 0, wave = 0, move = 'lead', passIn = 20, sideX = 0, sideY = 0, swing = 0, sure = 0, room = 1, narrow = false, awayX = 0, awayY = 0, under = -1e9,
  }
  return h
end

local WAYS = {'east', 'north-east', 'north', 'north-west', 'west', 'south-west', 'south', 'south-east'}
function M.way(vx, vy) return WAYS[floor(atan2(vy, vx) / (pi / 4) + 0.5) % 8 + 1] end

local function tell(h, event, text)
  if event == 'air_lost' and h.told == event and h.mode ~= 'leave' then return end -- once is enough
  h.told = event
  if #h.news < 6 then h.news[#h.news + 1] = {event = event, text = text} end
end

local lose -- see below

-- go home for good (the heat is down, the chase is over), or come back to work
function M.dismiss(h)
  h.dismissed = true
  if h.mode ~= 'away' and h.mode ~= 'leave' then h.mode, h.sees, h.left = 'leave', false, 0 end
end
-- The suspect was put somewhere else (reset, teleport): nobody up there saw where it went. They look round the place they last saw it
function M.forget(h, s, world)
  h.last, h.way.n, h.good, h.bad, h.blind = nil, 0, 0, 0, 12
  if h.mode == 'follow' or h.mode == 'arrive' then
    h.had, h.why = true, 'gone'
    s = setmetatable({path = false}, {__index = s})
    lose(h, s, world)
    h.exits[1] = nil
  end
end
function M.call(h)
  h.dismissed, h.gone = false, false
  if h.mode == 'leave' and h.fuel > 60 then h.mode, h.good, h.bad = 'arrive', 0, 0 end
end

-- its first moment in the sky, far off to the front or side of the suspect: from behind it would take forever to catch up
local function appear(h, s, world)
  local dir = s.speed and s.speed > 4 and atan2(s.vy, s.vx) or h.random() * 2 * pi
  dir = dir + (h.random() - 0.5) * 2
  h.x, h.y = s.x + cos(dir) * FAR, s.y + sin(dir) * FAR
  local ground = world.ground(h.x, h.y)
  h.z = max(s.z, ground or s.z) + 90
  h.vx, h.vy, h.vz, h.ax, h.ay = -cos(dir) * 45, -sin(dir) * 45, 0, 0, 0
  h.yaw, h.turn, h.pitch, h.roll = atan2(h.vy, h.vx), 0, 0, 0
  h.mode, h.fuel, h.good, h.bad, h.sees, h.unseen, h.wall, h.steep = 'arrive', h.fuelTime, 0, 0, false, 0, 0, 0
  h.know.x, h.know.y, h.know.z, h.know.vx, h.know.vy = s.x, s.y, s.z, s.vx, s.vy
  h.heading, h.pace, h.lead, h.still, h.move, h.passIn = atan2(s.vy, s.vx), s.speed or 0, 70, 0, 'lead', 25 + 15 * h.random()
  h.way.n, h.needs, h.predictIn, h.thinkIn, h.tunnel, h.last = 0, 0, 0, 0, nil, nil
  h.side = h.random() < 0.5 and -1 or 1
  tell(h, 'air_on', 'Air 1 is airborne and joining the pursuit')
end

-- Where the road ahead comes out into the open again: road points {x, y, z} from the last seen place on, and what is above them.
-- Fills h.exits, best guess first.
local function findExits(h, s, world)
  local list = h.exits
  for i = #list, 1, -1 do list[i] = nil end
  if world.exits and world.exits[1] then
    for i, e in ipairs(world.exits) do list[i] = {x = e.x or e[1], y = e.y or e[2], z = e.z or e[3] or s.z} end
    return
  end
  local path, l = s.path, h.lost
  local w, t = h.way, h.tunnel
  if t and w.n > 1 then -- it saw the tunnel coming and knows the way out
    local i = min(w.n, t.to)
    list[1] = {x = w.x[i], y = w.y[i], z = w.z[i]}
    return
  end
  if not path or not path[2] then return end
  local near, from = 1e18, 1
  for i, p in ipairs(path) do
    local d = (p[1] - l.x) ^ 2 + (p[2] - l.y) ^ 2
    if d < near then near, from = d, i end
  end
  local covered, looked = false, 0
  for i = from, #path do
    local p = path[i]
    if (p[1] - l.x) ^ 2 + (p[2] - l.y) ^ 2 > 12 * 12 and looked < 30 then
      looked, h.rays = looked + 1, h.rays + 1
      local roof = world.ground(p[1], p[2])
      local open = roof and roof < p[3] + 2.5 and not (world.cover and world.cover(p[1], p[2], p[3], p[1], p[2], p[3] + 80) > 0.5)
      if not open then covered = true
      elseif covered then list[1] = {x = p[1], y = p[2], z = p[3]} return end
    end
  end
  local p = path[#path] -- no opening in sight: wait where the known road ends
  if covered then list[1] = {x = p[1], y = p[2], z = p[3]} end
end

lose = function(h, s, world)
  local k, l = h.know, h.lost
  h.sees, h.mode = false, 'search'
  l.x, l.y, l.z, l.vx, l.vy, l.t = k.x, k.y, k.z, k.vx, k.vy, 0
  l.why, l.woods = h.why, h.woods
  findExits(h, s, world)
  if h.had then tell(h, 'air_lost', h.why == 'trees' and 'Air 1 has lost it under the trees, searching' or h.exits[1] and 'Air 1 has lost it under cover, watching the way out' or 'Air 1 has lost sight of it, searching') end
end

-- can the camera under the belly see it?
local function look(h, s, world)
  local ex, ey, ez = h.x, h.y, h.z - BELLY
  local tx, ty, tz = s.x, s.y, s.z + 0.7
  local d = sqrt((tx - ex) ^ 2 + (ty - ey) ^ 2 + (tz - ez) ^ 2)
  local result, why = 1, nil
  h.cover = 0
  if d > (world.night and h.viewNight or h.view) then result, why = -1, 'far'
  else
    -- both ways: a ray goes through the back of a surface, and some tunnels only have an inside
    h.rays = h.rays + 1
    if not world.clear(ex, ey, ez, tx, ty, tz) then result, why = -1, 'roof'
    else
      h.rays = h.rays + 1
      if not world.clear(tx, ty, tz, ex, ey, ez) then result, why = -1, 'roof'
      elseif world.cover then
        h.cover = world.cover(tx, ty, tz, ex, ey, ez) or 0
        if h.cover > 0.6 then result, why = -1, 'trees' elseif h.cover > 0.35 then result = 0 end
      end
    end
  end
  -- in the woods: what flashes up between two crowns is not worth anything, and somebody who stands still there is a shadow like all others
  local hide = s.hide or 0
  local woods, slow = hide > WOODS, (s.speed or 0) < 4
  h.woods = woods
  if woods and result >= 0 and (h.cover > 0.2 or slow and hide > 0.45 and not h.sees) then result, why = -1, 'trees' end
  if result > 0 then h.good, h.bad = h.good + 1, 0
  elseif result < 0 then h.good, h.bad, h.why = 0, h.bad + 1, why end
  -- something is in the way: look from more straight above
  if result < 0 and why ~= 'far' then h.steep = min(1, h.steep + 0.2) else h.steep = max(0, h.steep - 0.03) end

  if h.sees then
    if h.bad >= (h.why == 'trees' and (woods and 6 or 14) or 5) then -- a few trees: it passes over them and has the car again
      if s.radio then h.sees = false -- the cars still have it and tell where it is
        if h.had then tell(h, 'air_lost', 'Air 1 has no visual, staying with the ground units') end
      else lose(h, s, world) end
    end
  elseif h.good >= (woods and 2 + floor(20 * hide) or (h.lost.woods or hide > 0.12) and 10 or 2) then -- s of clear view / EYES
    h.sees, h.had, h.lost.woods = true, true, nil
    if h.mode ~= 'leave' then h.mode = 'follow' end
    h.unseen = 0
    tell(h, 'air_visual', s.speed > 4 and string.format('Air 1 has visual, suspect heading %s, %d kilometres an hour', M.way(s.vx, s.vy), floor(s.speed * 3.6 / 10 + 0.5) * 10) or 'Air 1 has visual, suspect is stopped')
  end
end

---------------------------------------------------------------------------------------------------
-- How high everything is
---------------------------------------------------------------------------------------------------

local function square(x, y, size) return (floor(x / size) + 40000) * 100000 + floor(y / size) + 40000 end

-- the height of the square this place is in, measured when it is not known yet and more rays are allowed. nil = not known
local function height(h, world, x, y)
  local key = square(x, y, CELL)
  local z = h.tops[key]
  if z then return z end
  if h.ray <= 0 then return end
  if h.squares > MAP then h.tops, h.leaves, h.blocks, h.roofs, h.squares = {}, {}, {}, {}, 0 end
  h.ray, h.rays, h.squares = h.ray - 1, h.rays + 2, h.squares + 1
  x, y = floor(x / CELL) * CELL, floor(y / CELL) * CELL -- two places in it, so that the edge of a house is not missed
  z = max(world.ground(x + CELL * 0.25, y + CELL * 0.25) or -1e9, world.ground(x + CELL * 0.75, y + CELL * 0.75) or -1e9)
  h.tops[key] = z
  return z
end

-- trees, masts and wires in the block this place is in: rays go through leaves, so the forest is asked
local function readBlock(h, world, x, y)
  local key = square(x, y, BLOCK)
  if h.blocks[key] or h.blockIn > 0 then return h.blocks[key] end
  h.blocks[key], h.blockIn = true, h.blockIn + 1
  local list, n = world.tall((floor(x / BLOCK) + 0.5) * BLOCK, (floor(y / BLOCK) + 0.5) * BLOCK, BLOCK * 1.2) -- wider than the block: the wires of a mast next to it
  for i = 1, n or 0, 5 do
    local tx, ty, r, top = list[i], list[i + 1], max(1.5, list[i + 3]), list[i + 2] + list[i + 4]
    for cx = floor((tx - r) / CELL), floor((tx + r) / CELL) do
      for cy = floor((ty - r) / CELL), floor((ty + r) / CELL) do
        local cell = (cx + 40000) * 100000 + cy + 40000
        if top > (h.leaves[cell] or -1e9) then h.leaves[cell] = top end
      end
    end
  end
  return true
end

-- how high it has to be here to be clear of everything. nil = not measured yet
local function clearOf(h, world, x, y)
  local z = height(h, world, x, y)
  if not z then return end
  z = z + ROOM
  if world.tall then
    readBlock(h, world, x, y)
    local top = h.leaves[square(x, y, CELL)]
    if top and top + LEAVES > z then z = top + LEAVES end
  end
  return z
end

---------------------------------------------------------------------------------------------------
-- Where the suspect will go
---------------------------------------------------------------------------------------------------

local lx, ly, lz, rest = 0, 0, 0, 0
local function begin(w, x, y, z)
  w.n, w.done, w.x[1], w.y[1], w.z[1] = 1, 0, x, y, z
  lx, ly, lz, rest = x, y, z, STEP
end
local function extend(w, x, y, z) -- true while there is room for more
  local dx, dy, dz = x - lx, y - ly, z - lz
  local len, at = sqrt(dx * dx + dy * dy), 0
  while len - at >= rest and w.n < WAY do
    at, rest = at + rest, STEP
    local n, t = w.n + 1, at / len
    w.n, w.x[n], w.y[n], w.z[n] = n, lx + dx * t, ly + dy * t, lz + dz * t
  end
  rest = rest - (len - at)
  lx, ly, lz = x, y, z
  return w.n < WAY
end

local been, turnNo = {}, 0
-- Along the roads. At a junction every way out gets points: how straight it is and how big, and what the driver is doing right now.
-- Nobody takes a sharp turn at full speed, and nobody brakes hard for going straight on.
local function alongRoads(h, net, k, speed)
  local n1, n2, dist = net.closest(k.x, k.y, k.z)
  local graph, positions, w = net.graph, net.positions, h.way
  local p1, p2 = n1 and positions[n1], n2 and positions[n2]
  if not p1 or not p2 or dist > 25 or not graph[n2] then return false end
  local hx, hy = cos(h.heading), sin(h.heading)
  local ex, ey = p2.x - p1.x, p2.y - p1.y
  if ex * hx + ey * hy < 0 then n1, n2, p1, p2, ex, ey = n2, n1, p2, p1, -ex, -ey end
  local len = max(0.1, sqrt(ex * ex + ey * ey))
  ex, ey = ex / len, ey / len
  local beside = (k.x - p1.x) * -ey + (k.y - p1.y) * ex -- to the left of the middle of the road
  begin(w, k.x, k.y, k.z)
  -- back to the middle of the road over a while, not at once
  local left = max(0, (p2.x - k.x) * ex + (p2.y - k.y) * ey)
  local far, from, node = left, n1, n2
  local more = left < 4 or extend(w, p2.x, p2.y, p2.z)
  turnNo = turnNo + 1
  been[n1], been[n2] = turnNo, turnNo
  h.guess, h.guessIn, h.sure = nil, 0, 1
  while more do
    local p, best, second, bestScore, bestAngle, ways = positions[node], nil, -99, -99, 0, 0
    for other, edge in pairs(graph[node] or {}) do
      local q = other ~= from and been[other] ~= turnNo and positions[other]
      if q then
        local qx, qy = q.x - p.x, q.y - p.y
        local angle = atan2(ex * qy - ey * qx, ex * qx + ey * qy) -- to the left = positive
        local sharp = abs(angle)
        local score = 1.1 * cos(angle) + 0.4 * (edge.drivability or 1) + 0.3 * min(1, (net.radius and net.radius[other] or 4) / 5)
        if edge.oneWay and edge.inNode ~= node then score = score - 0.8 end
        if h.chosen[node] == other then score = score + 0.2 end -- does not change its mind for nothing
        if far < 140 then
          local slowest = sharp > 0.35 and 15 / max(0.6, sharp) or 60                 -- m/s such a turn is taken with
          if speed > sqrt(slowest * slowest + 14 * far) * 1.08 then score = score - 1.6 * min(1.5, sharp) end
          local stops = speed * speed / 7 + 15
          if h.brakes < -2.5 and far < stops then score = score + (sharp > 0.6 and 1 or sharp < 0.35 and -0.8 or 0) * min(1, -h.brakes / 4) end
          if far < 45 then
            score = score + clamp(h.bend * 1.6, -1, 1) * clamp(angle, -1, 1) * (1 - far / 60)
            score = score + 0.12 * clamp(beside, -3, 3) / 3 * clamp(angle, -1, 1)
          end
        end
        ways = ways + 1
        if score > bestScore then best, second, bestScore, bestAngle = other, bestScore, score, angle
        elseif score > second then second = score end
      end
    end
    if not best then break end -- the road ends here
    if ways > 1 then
      h.chosen[node] = best
      if not h.guess and far < 200 then h.guess, h.guessIn, h.sure = bestAngle > 0.5 and 'left' or bestAngle < -0.5 and 'right' or 'straight', far, clamp(bestScore - second, 0, 1) end
    end
    local q = positions[best]
    ex, ey = q.x - p.x, q.y - p.y
    len = max(0.1, sqrt(ex * ex + ey * ey))
    ex, ey, far = ex / len, ey / len, far + len
    been[best], from, node = turnNo, node, best
    more = extend(w, q.x, q.y, q.z)
  end
  w.open = more == false
  return w.n > 1
end

-- with a list of points of the road instead of the whole network
local function alongPath(h, path, k)
  local w, best, bestD, bestT = h.way, nil, 30 * 30, 0
  for i = 1, #path - 1 do
    local a, b = path[i], path[i + 1]
    local ex, ey = b[1] - a[1], b[2] - a[2]
    local t = clamp(((k.x - a[1]) * ex + (k.y - a[2]) * ey) / max(0.01, ex * ex + ey * ey), 0, 1)
    local d = (a[1] + ex * t - k.x) ^ 2 + (a[2] + ey * t - k.y) ^ 2
    if d < bestD then best, bestD, bestT = i, d, t end
  end
  if not best then return false end
  local a, b = path[best], path[best + 1]
  if (b[1] - a[1]) * cos(h.heading) + (b[2] - a[2]) * sin(h.heading) < 0 then return false end -- it drives the other way now
  begin(w, k.x, k.y, k.z)
  local more = true
  for i = best + 1, #path do
    if more and (i > best + 1 or bestT < 0.95) then more = extend(w, path[i][1], path[i][2], path[i][3]) end
  end
  w.open = not more
  return w.n > 1
end

local function predict(h, s, world)
  local k, w = h.know, h.way
  local speed = sqrt(k.vx * k.vx + k.vy * k.vy)
  if speed < 2.5 and w.n > 1 then return end -- standing: what it thought last
  h.guess = nil
  if not (world.net and alongRoads(h, world.net, k, speed)) and not (s.path and s.path[2] and alongPath(h, s.path, k)) then
    -- no road: on as it drives now, a bend slowly ends
    local x, y, a, v = k.x, k.y, h.heading, max(8, speed)
    begin(w, x, y, k.z)
    local rate = clamp(h.bend, -0.6, 0.6) / v
    for i = 1, WAY do
      x, y, a = x + cos(a) * STEP, y + sin(a) * STEP, a + rate * STEP * exp(-i / 5)
      extend(w, x, y, k.z)
    end
    w.open = true
  end
  -- where the road goes in under something for a longer way: a bridge over it does not count
  local run, from = 0, nil
  h.tunnel = nil
  h.ray = h.ray + 8
  for i = 1, min(w.n, 34) do
    local key = square(w.x[i], w.y[i], 4)
    local top = h.roofs[key]
    if not top and h.ray > 0 then
      h.ray, h.rays = h.ray - 1, h.rays + 1
      top = world.ground(w.x[i], w.y[i]) or -1e9
      h.roofs[key] = top
    end
    if top and top > w.z[i] + 4.5 then
      run = run + 1
      if run == 1 then from = i end
    else
      if run >= 3 then break end
      run, from = 0, nil
    end
  end
  h.ray = 0
  if run >= 3 then
    h.hole = h.hole or {}
    h.hole.from, h.hole.to = from, min(w.n, from + run + 1)
    h.tunnel = h.hole
  end
end

-- What it does right now: how hard it brakes, how it turns. Only what somebody sees.
local function feel(h, s, dt)
  if dt <= 0 or not (h.sees or s.radio or s.radio == nil and h.mode == 'arrive') then return end
  local v = s.speed or sqrt(s.vx * s.vx + s.vy * s.vy)
  local ease = min(1, dt / 0.25)
  local l = h.last
  if l and (s.x - l.x) ^ 2 + (s.y - l.y) ^ 2 > (15 + 2 * v * dt) ^ 2 then l, h.way.n, h.bend, h.brakes = nil, 0, 0, 0 end -- put somewhere else
  if v > 2.5 then
    local a = atan2(s.vy, s.vx)
    if l then
      h.bend = h.bend + (clamp(off(h.heading, a) / dt, -2, 2) - h.bend) * ease
      h.brakes = h.brakes + (clamp((v - l.v) / dt, -15, 15) - h.brakes) * ease
    end
    h.heading = a
  else h.bend, h.brakes = h.bend * (1 - ease), h.brakes * (1 - ease) end
  h.seen = h.seen or {}
  l = h.seen
  l.x, l.y, l.v = s.x, s.y, v
  h.last = l
end

---------------------------------------------------------------------------------------------------
-- Where it wants to be
---------------------------------------------------------------------------------------------------

-- a place on the way, so many metres from the suspect on
local function along(h, d)
  local k, w = h.know, h.way
  if w.n < 2 then return k.x + cos(h.heading) * d, k.y + sin(h.heading) * d, k.z end
  d = max(0, d + w.done) / STEP
  local n = min(floor(d), w.n - 2)
  local t = min(d - n, 1) -- at the end of a dead end it stops
  return w.x[n + 1] + (w.x[n + 2] - w.x[n + 1]) * t, w.y[n + 1] + (w.y[n + 2] - w.y[n + 1]) * t, w.z[n + 1] + (w.z[n + 2] - w.z[n + 1]) * t
end

-- Where it wants to be in t seconds when the suspect goes on like this: x, y, z of the road.
-- It is the middle of a longer piece of the way, so bends are cut on the inside and corners are rounded. In a bend the road ahead is
-- out of sight of the driver, so it never goes further to the side than the driver will see, where the car will point by then.
local function place(h, lead, t)
  local gone = h.pace * t
  local cx, cy, cz = along(h, gone)
  local near = gone + max(5, h.pace * SOON)
  local ax, ay = along(h, near - 7)
  local bx, by = along(h, near + 7)
  local a = (bx - ax) ^ 2 + (by - ay) ^ 2 > 4 and atan2(by - ay, bx - ax) or h.heading
  local hx, hy = cos(a), sin(a)
  if lead <= 12 then return cx + hx * lead, cy + hy * lead, cz end -- over the car and behind it there is only its direction
  local x, y, z = 0, 0, 0
  for i = 1, WINDOW do
    local px, py, pz = along(h, gone + lead * (0.6 + 0.85 * (i - 1) / (WINDOW - 1)))
    x, y, z = x + px, y + py, z + pz
  end
  x, y, z = x / WINDOW, y / WINDOW, z / WINDOW
  local rx, ry = x - cx, y - cy
  local d = max(lead * 0.72, sqrt(rx * rx + ry * ry))
  a = a + clamp(off(a, atan2(ry, rx)), -ASIDE, ASIDE)
  x, y = cx + cos(a) * d, cy + sin(a) * d
  if lead < 40 then
    local m = smooth(lead, 12, 40)
    x, y = cx + hx * lead + (x - cx - hx * lead) * m, cy + hy * lead + (y - cy - hy * lead) * m
  end
  return x, y, z
end

-- is the way ahead straight enough and the sky above it free for a low pass?
local function freeAhead(h)
  local w = h.way
  if w.n < 24 or h.tunnel then return false end
  local a = h.heading
  for i = 4, 22, 6 do if abs(off(a, atan2(w.y[i + 2] - w.y[i], w.x[i + 2] - w.x[i]))) > 0.35 then return false end end
  for i = 1, h.needs do if h.need[i] > h.know.z + LOW + 4 then return false end end
  return true
end

local function circle(h, x, y, r, speed, vx, vy)
  local rx, ry = h.x - x, h.y - y
  local d = max(1, sqrt(rx * rx + ry * ry))
  rx, ry = rx / d, ry / d
  local out = clamp((r - d) * 0.5, -TOP, TOP)
  if abs(out) > 12 then out = clamp(sqrt(2 * 5 * abs(r - d)), 12, TOP) * (out < 0 and -1 or 1) end
  local round = speed * h.side * max(0, 1 - abs(out) / 40)
  return vx + rx * out - ry * round, vy + ry * out + rx * round
end

local function goTo(h, x, y, vx, vy, soft)
  local dx, dy = x - h.x, y - h.y
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.1 then return vx, vy end
  local v = min((soft or 0.8) * d, sqrt(2 * 5.5 * d), TOP)
  return vx + dx / d * v, vy + dy / d * v
end

-- Looks along its own way of the next 4 s and notes how high it has to be at every place
local function survey(h, world, onWay)
  h.ray, h.blockIn = 7, 0
  local v = sqrt(h.vx * h.vx + h.vy * h.vy)
  local px, py = h.x, h.y
  local low = -1e9
  h.awayX, h.awayY = 0, 0
  for i = 0, 4 do -- right below, and a rotor's width to all sides
    local ox, oy = i == 1 and 7 or i == 2 and -7 or 0, i == 3 and 7 or i == 4 and -7 or 0
    local z = clearOf(h, world, h.x + ox, h.y + oy)
    if i == 0 then h.under = (z or -1e9) - ROOM end
    if z then
      low = max(low, z)
      if z > h.z + 4 then h.awayX, h.awayY = h.awayX - ox, h.awayY - oy end -- a wall next to it: away from there
    end
  end
  h.low, h.needs, h.needAt = low, TRACK, h.time
  if onWay and h.goalX then -- a street between houses or trees: there it stays over the middle
    local x, y = h.goalX - h.sideX, h.goalY - h.sideY
    local d = max(1, sqrt(h.goalVX * h.goalVX + h.goalVY * h.goalVY))
    local nx, ny = -h.goalVY / d * 13, h.goalVX / d * 13
    h.narrow = max(clearOf(h, world, x + nx, y + ny) or -1e9, clearOf(h, world, x - nx, y - ny) or -1e9) > h.know.z + LOW + 3
  end
  local dist = 0
  for i = 1, TRACK do
    local t = i * 0.2
    local u = min(t, 1.2)
    local x, y = h.x + h.vx * t + 0.5 * h.ax * u * u, h.y + h.vy * t + 0.5 * h.ay * u * u
    if h.goalX then
      local gx, gy
      if onWay then gx, gy = place(h, h.lead, t) gx, gy = gx + h.sideX, gy + h.sideY
      else gx, gy = h.goalX + h.goalVX * t, h.goalY + h.goalVY * t end
      local share = smooth(t, 0.6, 3.2)
      gx, gy = gx - h.x, gy - h.y -- never further than it can fly
      local d, most = sqrt(gx * gx + gy * gy), (v + 6 * t) * t + 5
      if d > most then gx, gy = gx / d * most, gy / d * most end
      x, y = x + (h.x + gx - x) * share, y + (h.y + gy - y) * share
    end
    local dx, dy = x - px, y - py
    local d = sqrt(dx * dx + dy * dy)
    dist = dist + d
    local nx, ny = 0, 0
    if d > 0.3 then nx, ny = -dy / d * 7, dx / d * 7 end
    local a, b, c = clearOf(h, world, x, y), clearOf(h, world, x + nx, y + ny), clearOf(h, world, x - nx, y - ny)
    local need = max(a or -1e9, b or -1e9, c or -1e9)
    if not a and i < 14 then need = max(need, h.z) end -- not measured yet: at least no lower than now
    h.need[i], h.need[i + TRACK] = need, dist
    px, py = x, y
  end
end

---------------------------------------------------------------------------------------------------
-- Flying
---------------------------------------------------------------------------------------------------

-- In front of the suspect and in sight of the driver. Returns the speed it wants over the ground and the height.
local function follow(h, s, dt)
  local k, w = h.know, h.way
  local speed = sqrt(k.vx * k.vx + k.vy * k.vy)
  h.pace = h.pace + (speed - h.pace) * min(1, dt / 0.4)
  h.still = speed < 1.5 and h.still + dt or 0
  w.done = w.done + speed * dt
  local fast = smooth(h.pace, 2.5, 8)
  local above = max(0, h.z - k.z)
  local want = clamp(NEAR + 1.05 * h.pace, NEAR, 95)
  want = max(want, min(3.9 * above - 12, want + HIGHER, 110)) * (1 - 0.5 * h.steep) -- the higher it has to be, the further ahead, or the roof of the car hides it

  -- once in a while it lets the car drive through under it and overtakes low over the roof
  h.passIn = h.passIn - dt
  if h.move == 'arrive' or h.move == 'search' then h.move = 'lead' end
  if h.move == 'pass' then
    h.passFor = h.passFor + dt
    if h.passBack then
      if h.lead > 30 then h.move, h.passIn, h.side = 'lead', 45 + 30 * h.random(), -h.side end
    else
      want = -34
      if h.lead < -24 then h.passBack = true end
    end
    if h.passFor > 14 or h.pace < 8 or h.steep > 0.3 or h.tunnel then h.move, h.passIn = 'lead', 20 end
  elseif h.passIn <= 0 then
    if h.sees and h.pace > 14 and h.pace < TOP - 22 and freeAhead(h) then h.move, h.passFor, h.passBack = 'pass', 0, false else h.passIn = 2 end
  end
  local change = clamp((want - h.lead) * 0.6, -19, 20)
  if h.pace > TOP - 14 and change > 0 then change = min(change, max(3, TOP - h.pace)) end
  h.lead = h.lead + change * dt

  local wx, wy, z
  local t = h.tunnel
  if t and t.from * STEP - w.done < h.lead * 1.2 then
    -- it goes in under something: over the top and wait on the other side
    local i = min(w.n, t.to + 5)
    if h.move ~= 'pass' then h.move = 'tunnel' end
    h.goalX, h.goalY, h.goalVX, h.goalVY, h.onWay = w.x[i], w.y[i], 0, 0, false
    wx, wy = goTo(h, h.goalX, h.goalY, 0, 0)
    z = w.z[i] + LOW
    h.lead = max(20, sqrt((h.x - k.x) ^ 2 + (h.y - k.y) ^ 2))
  else
    if h.move == 'tunnel' then h.move = 'lead' end
    local x, y, x2, y2
    x, y, z = place(h, h.lead, SLOW) -- that long until a push has moved it anywhere, so it steers for that moment
    x2, y2 = place(h, h.lead + change * 0.4, SLOW + 0.4)
    local tx, ty = (x2 - x) / 0.4, (y2 - y) / 0.4 -- how fast that place moves
    -- swings from side to side a little
    h.wave = h.wave + 0.62 * dt
    h.room = h.room + ((h.narrow and 0 or 1) - h.room) * min(1, dt / 0.8)
    local much = smooth(h.pace, 10, 20) * (h.move == 'pass' and 0.35 or 1) * h.room -- not between houses or trees
    local len = max(3, sqrt(tx * tx + ty * ty))
    local nx, ny, out = -ty / len, tx / len, (h.side * 4 + 8 * sin(h.wave)) * much
    h.sideX, h.sideY = nx * out, ny * out
    x, y = x + h.sideX, y + h.sideY
    local over = 8 * 0.62 * cos(h.wave) * much
    local vx, vy = tx + nx * over, ty + ny * over
    h.goalX, h.goalY, h.goalVX, h.goalVY, h.onWay = x, y, vx, vy, true
    wx, wy = goTo(h, x - h.vx * SLOW, y - h.vy * SLOW, vx, vy)
  end
  if fast < 1 then -- slow or standing: hangs in front of it, nose to nose, and swings from one side to the other; after a while it circles
    local ox, oy
    h.sway = (h.sway or 0) + 0.45 * dt
    if h.still < 15 then
      local a, r = h.heading + 0.42 * sin(h.sway), 46 + 0.8 * h.pace
      ox, oy = k.x + cos(a) * r, k.y + sin(a) * r
      local round = r * 0.42 * 0.45 * cos(h.sway)
      ox, oy = goTo(h, ox, oy, k.vx - sin(a) * round, k.vy + cos(a) * round)
    else ox, oy = circle(h, k.x, k.y, 36, 10, k.vx, k.vy) end
    wx, wy, z = ox + (wx - ox) * fast, oy + (wy - oy) * fast, k.z + (z - k.z) * fast
    if fast < 0.5 then h.onWay, h.goalX, h.goalY, h.goalVX, h.goalVY = false, h.x + ox * 2, h.y + oy * 2, 0, 0 end
    if h.move ~= 'pass' then h.move = fast < 0.5 and (h.still < 15 and 'hover' or 'orbit') or 'lead' end
  elseif h.move == 'hover' or h.move == 'orbit' then h.move = 'lead' end
  return wx, wy, max(z, k.z - 12) + LOW + 4 * smooth(h.pace, 28, 50) + 20 * h.steep
end

local function step(h, s, world, dt)
  h.time = h.time + dt
  if h.mode == 'away' then
    h.visible, h.sees = false, false
    if h.dismissed then h.gone = true return end
    h.wait = h.wait - dt
    if h.wait > 0 then return end
    appear(h, s, world)
  end
  h.visible = true
  h.fuel = h.fuel - dt
  if h.mode ~= 'leave' and h.fuel <= 0 then
    h.mode, h.sees, h.left = 'leave', false, 0
    tell(h, 'air_lost', 'Air 1 is low on fuel, back in about ' .. max(1, floor(h.rest / 60 + 0.5)) .. ' minutes')
  end

  local k = h.know
  local knows = h.sees or s.radio or s.radio == nil and h.mode == 'arrive'
  if knows then k.x, k.y, k.z, k.vx, k.vy = s.x, s.y, s.z, s.vx, s.vy end
  h.unseen = h.sees and 0 or h.unseen + dt
  if h.mode ~= 'leave' then
    h.lookIn = h.lookIn - dt
    if h.blind then h.blind = h.blind > dt and h.blind - dt or nil end
    if h.lookIn <= 0 and not h.blind then h.lookIn = EYES look(h, s, world) end
    if h.mode == 'search' and s.radio then h.mode = 'follow' end -- somebody on the ground has found it
    if h.mode == 'follow' and not h.sees and not s.radio then lose(h, s, world) end
    h.predictIn = h.predictIn - dt
    if knows and h.mode ~= 'search' and h.predictIn <= 0 then h.predictIn = 0.2 predict(h, s, world) end
  end

  -- what it wants: a speed over the ground and a height
  local wx, wy, wz
  local away = sqrt((h.x - k.x) ^ 2 + (h.y - k.y) ^ 2)
  local lookX, lookY = k.x, k.y -- where the crew looks
  if h.mode == 'leave' then
    h.left = h.left + dt
    local d = max(1, away)
    wx, wy, wz = h.vx + (h.x - k.x) / d * 10, h.vy + (h.y - k.y) / d * 10, k.z + 140
    local v = max(1, sqrt(wx * wx + wy * wy))
    wx, wy = wx / v * 55, wy / v * 55
    h.goalX, h.onWay, h.move, lookX = nil, false, 'leave', nil
    if away > FAR + 200 or h.left > 35 then
      h.mode, h.visible, h.wait = 'away', false, h.rest
      if h.dismissed then h.gone = true end
      return
    end
  elseif h.mode == 'arrive' then
    wx, wy, wz = follow(h, s, dt)
    wz = wz + clamp((away - 120) * 0.12, 0, 50)
    h.passIn, h.move, h.lead = max(h.passIn, 8), 'arrive', max(40, h.lead)
    if away > 220 then lookX = nil end
    if away < 160 then
      if h.sees or s.radio then h.mode = 'follow' else lose(h, s, world) end
    end
  elseif h.mode == 'follow' then wx, wy, wz = follow(h, s, dt)
  else -- search
    local l = h.lost
    l.t = l.t + dt
    local v = sqrt(l.vx * l.vx + l.vy * l.vy)
    local e = h.exits[1]
    h.onWay, h.move = false, 'search'
    if e then
      -- it should come out there after the time it needs at its last speed; give it a while longer, then look elsewhere
      local need = sqrt((e.x - l.x) ^ 2 + (e.y - l.y) ^ 2) / max(8, v) + 12
      if l.t > need then
        table.remove(h.exits, 1)
        if not h.exits[1] then l.x, l.y, l.z, l.vx, l.vy, l.t = e.x, e.y, e.z, 0, 0, 0 end
      end
      -- hangs in front of the way out with its nose to it, a bit down the road
      local ex, ey = e.x - l.x, e.y - l.y
      local d = max(1, sqrt(ex * ex + ey * ey))
      h.sway = (h.sway or 0) + 0.4 * dt
      local a = atan2(ey, ex) + 0.35 * sin(h.sway)
      h.goalX, h.goalY, h.goalVX, h.goalVY = e.x + cos(a) * 45, e.y + sin(a) * 45, 0, 0
      wx, wy = goTo(h, h.goalX, h.goalY, 0, 0)
      wz, lookX, lookY = e.z + LOW + 3, e.x, e.y
    else
      local on = min(l.t, 5) -- the first moments it goes on the way the suspect went, then wider and wider circles
      wx, wy = circle(h, l.x + l.vx * on, l.y + l.vy * on, min(260, 45 + 4.5 * l.t), min(26, 14 + 0.2 * l.t), l.t < 5 and l.vx * 0.6 or 0, l.t < 5 and l.vy * 0.6 or 0)
      wz = l.z + 36 + min(24, l.t)
      h.goalX, h.goalY, h.goalVX, h.goalVY = h.x, h.y, wx, wy
      if l.t > 8 then lookX = nil end
    end
  end
  if away < 18 and h.mode ~= 'leave' then wz = max(wz, k.z + OVER) end

  -- high enough for everything on its way, and slow enough to be that high in time
  h.thinkIn = h.thinkIn - dt
  if h.thinkIn <= 0 then h.thinkIn = THINK survey(h, world, h.onWay) end
  local v = sqrt(h.vx * h.vx + h.vy * h.vy)
  local cap, since = TOP - 1, h.time - h.needAt
  for i = 1, h.needs do
    local need, t = h.need[i], i * 0.2 - since
    if need > h.z - 60 then
      wz = max(wz, need - 7 * max(0, t - 1.1))
      local up = need - 2 - h.z
      if up > 0 then cap = min(cap, max(4, (h.need[i + TRACK] - v * since - 8) / (up / (CLIMB * 0.8) + 0.5))) end
    end
  end
  h.wallIn, h.wall = h.wallIn - dt, max(0, h.wall - dt)
  if h.wallIn <= 0 and v > 5 then -- thin things that the squares miss: a ray along its way, in turn left and right of the middle
    h.wallIn, h.rays, h.eye = 0.25, h.rays + 1, ((h.eye or 0) + 1) % 4
    local t, out = h.eye < 2 and 1.3 or 2.4, (h.eye % 2 == 0 and 3.5 or -3.5) / v
    local px, py, z = h.x - h.vy * out, h.y + h.vx * out, h.z - 2.2
    local z2 = max(h.z + min(0, h.vz) * t, min(wz, h.z + 6 * t), (h.need[min(TRACK, floor(t * 5))] or -1e9) - 4) - 2.2
    if not world.clear(px, py, z, px + h.vx * t + 0.5 * h.ax * t * t, py + h.vy * t + 0.5 * h.ay * t * t, z2) then h.wall = 1.6 end
  end
  if h.wall > 0 then wz, cap = max(wz, h.z + 14), min(cap, 12) end

  -- To go back the way it came it flies a bend, like a real one: stopping and starting again is only for slow flight.
  local wish = sqrt(wx * wx + wy * wy)
  if wish > cap then wx, wy, wish = wx / wish * cap, wy / wish * cap, cap end
  if h.awayX ~= 0 or h.awayY ~= 0 then wx, wy = wx * 0.4 + h.awayX, wy * 0.4 + h.awayY wish = 0 end
  if wish > 15 and v > 22 then
    local a, d = atan2(h.vy, h.vx), 0
    d = off(a, atan2(wy, wx))
    if abs(d) > 1.9 then
      if abs(d) < 2.6 or not h.round then h.round = d > 0 and 1 or -1 end -- keeps to the side it started with
      a = a + h.round * 1.9
      wish = clamp(v, 15, 22)
      if cap < wish then wish = cap end
      wx, wy = cos(a) * wish, sin(a) * wish
      h.swing = 1
    else h.round = nil end
  else h.round = nil end
  h.swing = max(0, h.swing - dt)

  -- speed follows the wish, the push follows the speed, so that nothing jerks
  local ax, ay = (wx - h.vx) / 0.6, (wy - h.vy) / 0.6
  local a = sqrt(ax * ax + ay * ay)
  if a > PUSH then ax, ay = ax / a * PUSH, ay / a * PUSH end
  local ease = min(1, dt / 0.25)
  local jx, jy = (ax - h.ax) * ease, (ay - h.ay) * ease
  local j = sqrt(jx * jx + jy * jy)
  if j > JERK * dt then jx, jy = jx / j * JERK * dt, jy / j * JERK * dt end
  h.ax, h.ay = h.ax + jx, h.ay + jy
  h.vx, h.vy = h.vx + h.ax * dt, h.vy + h.ay * dt
  v = sqrt(h.vx * h.vx + h.vy * h.vy)
  if v > TOP then h.vx, h.vy, v = h.vx / v * TOP, h.vy / v * TOP, TOP end
  local climb = clamp((wz - h.z) * 0.9, -SINK, CLIMB)
  local under = h.z - (h.low or -1e9) -- below zero: closer than it should be
  if under < 0 then climb = max(climb, min(CLIMB, 2 - 3 * under)) end
  h.vz = h.vz + clamp((climb - h.vz) / 0.45, -6, under < -1.5 and 14 or 8) * dt
  h.x, h.y, h.z = h.x + h.vx * dt, h.y + h.vy * dt, h.z + h.vz * dt
  if h.z < h.under + 4 then h.z, h.vz = min(h.under + 4, h.z + 20 * dt), max(0, h.vz) end -- the last safety, should never be needed

  -- The crew turns the side to the suspect as far as the speed allows it, and hangs nose to nose when it is slow. It leans into every push.
  local nose = v > 7 and atan2(h.vy, h.vx) or h.yaw
  if lookX then
    local to = atan2(lookY - h.y, lookX - h.x)
    if v <= 4 then nose = to
    else
      local most = v < 14 and 3.15 - (v - 4) * 0.125 or v < 30 and 1.9 - (v - 14) * 0.044 or max(0.55, 1.2 - (v - 30) * 0.018)
      local d = off(atan2(h.vy, h.vx), to)
      if abs(d) < 2.3 or not h.flank then h.flank = d > 0 and 1 or -1 end -- stays with one side
      nose = atan2(h.vy, h.vx) + h.flank * min(abs(d), most)
    end
  end
  h.turn = h.turn + (clamp(2 * off(h.yaw, nose), -1.5, 1.5) - h.turn) * min(1, dt / 0.35)
  h.yaw = h.yaw + h.turn * dt
  local fx, fy = cos(h.yaw), sin(h.yaw)
  local gx, gy = h.ax + 0.05 * h.vx, h.ay + 0.05 * h.vy -- the wind has to be held against as well
  local forward, right = gx * fx + gy * fy, gx * fy - gy * fx
  local tilt = min(1, dt / 0.3)
  h.pitch = h.pitch + (clamp(-forward / 9.81 * 0.8, -0.55, 0.50) - h.pitch) * tilt -- nose down when it speeds up, up when it stops: the flare
  h.roll = h.roll + (clamp(right / 9.81 * 0.85, -0.8, 0.8) - h.roll) * tilt         -- to the right = positive
  local cp, sp, cr, sr = cos(h.pitch), sin(h.pitch), cos(h.roll), sin(h.roll)
  h.dx, h.dy, h.dz = fx * cp, fy * cp, sp
  -- roof: straight up tilted by the pitch, then rolled towards the right side (fy, -fx)
  h.ux, h.uy, h.uz = -fx * sp * cr + fy * sr, -fy * sp * cr - fx * sr, cp * cr
  h.distance = sqrt((h.x - s.x) ^ 2 + (h.y - s.y) ^ 2 + (h.z - s.z) ^ 2)
end

-- where it is, seen from the suspect: m ahead (behind = negative), m to the right, m above
function M.from(h)
  local k, hx, hy = h.know, cos(h.heading), sin(h.heading)
  local rx, ry = h.x - k.x, h.y - k.y
  return rx * hx + ry * hy, rx * hy - ry * hx, h.z - k.z
end

-- suspect: x, y, z, vx, vy, speed. Optional: radio = true while a police car sees it, false while none does (nil: not known, then it is only led there once), path = road points ahead {{x, y, z}...}
-- world: ground(x, y) -> z, clear(ax, ay, az, bx, by, bz) -> bool. Optional: cover(x, y, z, eye x, y, z) -> 0..1, exits = {{x, y, z}...}, night,
-- tall(x, y, r) -> flat list x, y, foot z, radius, height ... and how many numbers: trees, masts and wires around a place,
-- net = {graph, positions, radius, closest(x, y, z) -> node, node, m}: the roads, as in lib/roadnet.lua
function M.update(h, suspect, world, dt)
  dt = min(dt, 0.5)
  feel(h, suspect, dt)
  while dt > 1e-6 do
    local part = min(dt, 0.05)
    step(h, suspect, world, part)
    dt = dt - part
  end
  return h.sees
end

-- for the information window
function M.words(h)
  if h.mode == 'away' then return h.dismissed and 'at the base' or string.format('refuelling, back in %.0f s', max(0, h.wait)) end
  if h.mode == 'leave' then return h.dismissed and 'flying home' or 'flying home for fuel' end
  if h.sees then return 'has eyes on the suspect' end
  if h.mode == 'arrive' then return string.format('on the way, %.0f m out', h.distance) end
  if h.mode == 'follow' then return 'no visual, following the radio' end
  if h.exits[1] then return 'lost it, watching the way out' end
  return string.format('lost it %.0f s ago, searching', h.lost.t)
end

-- How much of the sky over a car is leaves, 0..1: 0 = in the open, 0.4 = under some trees, 0.8 = deep in the woods.
-- cover: like world.cover. Looks straight up and to eight sides
function M.thicket(cover, x, y, z)
  local sum = cover(x, y, z, x, y, z + 60) * 2
  for i = 0, 7 do
    local a = i * pi / 4
    sum = sum + cover(x, y, z, x + cos(a) * 45, y + sin(a) * 45, z + 40)
  end
  return sum / 10
end

-- How well trees hide a car, 0..1. trees: flat list x, y, foot z, crown radius, height, ... of n numbers.
-- The way from the car to the eye through every crown is added up: a few metres of leaves are a curtain.
function M.shade(trees, n, x, y, z, ex, ey, ez)
  local dx, dy, dz = ex - x, ey - y, ez - z
  local len = sqrt(dx * dx + dy * dy + dz * dz)
  if len < 1 then return 0 end
  dx, dy, dz = dx / len, dy / len, dz / len
  local leaves = 0
  for i = 1, n, 5 do
    local r, high = trees[i + 3], trees[i + 4]
    local half = high * 0.36                         -- the crown: an egg over the upper 72 % of the tree
    local cx, cy, cz = trees[i] - x, trees[i + 1] - y, trees[i + 2] + high - half - z
    local s = r / half                               -- squeezed so that the egg becomes a ball
    local bz, qz = cz * s, dz * s
    local a = dx * dx + dy * dy + qz * qz
    local b = (cx * dx + cy * dy + bz * qz) / a
    local c = (cx * cx + cy * cy + bz * bz - r * r) / a
    local d = b * b - c
    if d > 0 then
      d = sqrt(d)
      leaves = leaves + max(0, min(len, b + d) - max(0, b - d))
    end
  end
  return 1 - exp(-leaves / 5)
end

return M
