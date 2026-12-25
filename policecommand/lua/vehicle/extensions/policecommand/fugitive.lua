-- Runs inside the suspect's car when the game's AI drives it. That AI flees well on an open road, but: it never brakes for
-- cars, does not know spike strips, uses every bit of grip and road there is, lets go of the brakes when it runs wide,
-- keeps pushing when something is in the way, and forgets where it has just been.
-- This looks ahead for it and leads its planned route (suspectPlan.lua) round what it sees (suspectHazards.lua). Only for
-- turning round and for getting free it takes the wheel itself for a few seconds and then hands the car back.

local M = {}

local core = require('extensions/policecommand/driverCore')
local senses = require('extensions/policecommand/senses')
local plans = require('extensions/policecommand/suspectPlan')
local hazards = require('extensions/policecommand/suspectHazards')
local corner = require('extensions/policecommand/suspectCorner')
local breakout = require('extensions/policecommand/suspectBreakout')

local abs, min, max, sqrt, sin, cos, atan2 = math.abs, math.min, math.max, math.sqrt, math.sin, math.cos, math.atan2

local LOOK_EVERY = 0.1   -- s
local RANGE = 260        -- m

local on, target = false, nil
local listed, listedAt = {}, -9        -- the police cars as the game side sends them
local seen = hazards.new()
local way, roads, bend = plans.newWay(), plans.newRoads(), corner.new()
local gates, cars, walls = {}, {}, {}
local cmd = {}
local busy, state, manual              -- busy = it has the wheel itself: {kind = 'free' or 'turn', ...}
local time, since = 0, 0               -- since: s since the game's AI has the wheel (again)
local still, rub, behind, slow = 0, 0, 0, 0 -- s: standing, leaning on a car, its way points backwards, crawling behind one
local lookTimer, trailTimer, tellTimer, roadTimer = 0, 0, 0, 0
local trail, crumbs = {}, {}           -- where it was in the last seconds / every 8 m
local radius                           -- how tight this car turns, learned while turning
local closed                           -- the block it has decided not to drive through: {x, y, what, time}
local word, wordTime = nil, 0
local spin = {turned = 0, x = 0, y = 0, time = 0}

local function say(text, seconds) word, wordTime = text, seconds or 0.5 end

local function release()
  if manual then senses.handBack() end
  if state then radius = state.radius or radius end
  manual, busy, state = false, nil, nil
end

local function runAgain()
  release()
  ai.setMode('flee')
  if target and target > 0 then ai.setTargetObjectID(target) end
  ai.driveInLane('off')
  still, rub, behind, slow, since = 0, 0, 0, 0, 0
  gates, trail = {}, {}
  spin.turned, spin.time = 0, 99
end

---------------------------------------------------------------------------------------------------
-- Seeing
---------------------------------------------------------------------------------------------------

-- every car near it. The game keeps a list in each car; without it the one from the game side has to do
local lengths, widths = {}, {}
local chaser                           -- m to the car it runs from
local flatCars = {}
local function lookAtCars(e)
  local n, m = 0, 0
  for id, o in pairs(mapmgr and mapmgr.getObjects and mapmgr.getObjects() or {}) do
    if id ~= objectId then
      local x, y = obj:getObjectFrontPositionXYZ(id)
      local d = (x - e.x) ^ 2 + (y - e.y) ^ 2
      if id == target then chaser = sqrt(d) end
      if d < RANGE * RANGE then
        lengths[id] = lengths[id] or obj:getObjectInitialLength(id)
        widths[id] = widths[id] or obj:getObjectInitialWidth(id)
        local flat = max(0.01, sqrt(o.dirVec.x ^ 2 + o.dirVec.y ^ 2))
        n = n + 1
        local c = cars[n] or {}
        cars[n] = c
        c.dx, c.dy, c.length, c.width = o.dirVec.x / flat, o.dirVec.y / flat, lengths[id], widths[id]
        c.x, c.y = x - c.dx * c.length / 2, y - c.dy * c.length / 2
        c.speed = o.vel.x * c.dx + o.vel.y * c.dy
        if d < 1600 then
          flatCars[m + 1], flatCars[m + 2], flatCars[m + 3], flatCars[m + 4], flatCars[m + 5], flatCars[m + 6] = c.x, c.y, c.dx, c.dy, c.speed, c.length
          m = m + 6
        end
      end
    end
  end
  for i = #cars, n + 1, -1 do cars[i] = nil end
  for i = #flatCars, m + 1, -1 do flatCars[i] = nil end
  return n
end

-- cars close to it, as driverCore wants them
local function near() return #flatCars == 0 and time - listedAt < 1 and listed or flatCars end

local probe = vec3()

-- Is there room to drive at this place of the way, this far to the side? No wall, no pole, no drop. Returns false, or true and the speed at which
-- it also gets there without touching anything: the faster it is, the longer it is out there before the gap already.
local function verge(ahead, side, deep)
  local half = select(5, plans.at(way, ahead, 0))
  local w = senses.update(0).width / 2
  local function solid(x1, y1, x2, y2) -- what it hits is kept in mind, so that the next line it thinks of keeps its distance
    local d = senses.piece(x1, y1, x2, y2)
    if not d then return false end
    local len = max(0.1, sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2))
    hazards.solid(seen, x1 + (x2 - x1) * d / len, y1 + (y2 - y1) * d / len, 3)
    return true
  end
  local ax, ay = plans.at(way, ahead, max(-half, min(half, side)))
  local function height(x, y)
    probe:set(x, y, obj:getPosition().z + 25)
    return obj:getSurfaceHeightBelow(probe)
  end
  local sign = side > 0 and 1 or -1
  if abs(side) + w > half then
    local edge = height(ax, ay)
    for d = -deep - 6, deep + 6, 6 do
      local x, y = plans.at(way, ahead + d, side + (side > 0 and w or -w))
      if abs(height(x, y) - edge) > 0.5 + abs(d) * 0.12 + (abs(side) + w - half) * 0.3 then return false end
    end
  end
  if abs(side) + w > half then -- can it get there and back at all, or is it behind a barrier?
    local inner, outer = (half - w) * (side > 0 and 1 or -1), side + (side > 0 and w or -w)
    for d = -deep - 24, deep + 8, 8 do
      local x1, y1 = plans.at(way, ahead + d, inner)
      local x2, y2 = plans.at(way, ahead + d, outer)
      if solid(x1, y1, x2, y2) then return false end
    end
  end
  local clear = true
  for k = -1.25, 1.25, 0.25 do -- the whole width of the car and a hand on each side, close enough together for a pole
    local x1, y1 = plans.at(way, ahead - deep - 10, side + k * w)
    local x2, y2 = plans.at(way, ahead + deep + 8, side + k * w)
    if solid(x1, y1, x2, y2) then clear = false end
  end
  if not clear or abs(side) + w <= half then return clear end
  local e = senses.update(0)
  for try = 1, 3 do
    local v = max(8, min(e.speed, try == 1 and 99 or try == 2 and 16 or 8))
    local reach = plans.FULL * v * v / (0.38 * e.grip * 9.8)
    local free, out = true, abs(side) + w - half -- m it is over the edge
    local long = min(sqrt(out * reach), max(5, ahead - deep - 12))
    local parts = math.ceil(long / 7)
    for i = 1, parts do
      local u1, u2 = long * (i - 1) / parts, long * i / parts
      local s1, s2 = side - sign * u1 * u1 / reach, side - sign * u2 * u2 / reach
      for k = -1.3, 1.31, 0.325 do
        local x1, y1 = plans.at(way, ahead - deep - 3 - u2, s2 + k * w)
        local x2, y2 = plans.at(way, ahead - deep - 3 - u1, s1 + k * w)
        if senses.piece(x1, y1, x2, y2) then free = false break end
      end
      if not free then break end
    end
    if free then return true, try > 1 and v or nil end
  end
  return false
end

-- The line it is really going to drive, looked at over the full width of the car: poles, trees and the ends of barriers next to that line
-- are found before a mirror finds them. Some rays per frame, a bit differently every time.
local SWEEP, SPARE, WIDE = 16, 0.45, 2.2 -- rays per frame, m on each side; every other ray looks further out, for the line it may want to change to
local sx, sy, phase, part = {}, {}, 0, 0
local function sweep(e, plan)
  local far, n, long = min(110, max(25, e.speed * 3.4)), 1, 0
  sx[1], sy[1] = e.x, e.y
  for i = 1, plan.planCount or #plan do
    local p = plan[i] and plan[i].pos
    if not p or long > far then break end
    local dx, dy = p.x - sx[n], p.y - sy[n]
    local d = sqrt(dx * dx + dy * dy)
    if d > 2 and (n > 1 or dx * e.dx + dy * e.dy > d * 0.7) then
      local parts = math.ceil(d / 9)
      for k = 1, parts do sx[n + k], sy[n + k] = sx[n] + dx * k / parts, sy[n] + dy * k / parts end
      n, long = n + parts, long + d
    end
  end
  if n < 2 then return end
  for ray = 1, SWEEP do
    phase, part = (phase + 0.6180339887) % 1, part % (n - 1) + 1
    local ax, ay, bx, by = sx[part], sy[part], sx[part + 1], sy[part + 1]
    local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local ex, ey, side = (bx - ax) / len, (by - ay) / len, (e.width / 2 + (ray % 2 == 0 and WIDE or SPARE)) * (2 * phase - 1)
    local d = senses.piece(ax + ey * side, ay - ex * side, bx + ey * side, by - ex * side)
    if d then -- a second look from the other end, at once: then it is certain
      local again = senses.piece(bx + ey * side, by - ex * side, ax + ey * side, ay - ex * side)
      hazards.solid(seen, ax + ey * side + ex * d, ay - ex * side + ey * d, again and abs(len - again - d) < 1 and 2 or 1)
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Taking the wheel
---------------------------------------------------------------------------------------------------

local function take(kind, x, y, limit)
  busy = {kind = kind, time = 0, x0 = 0, y0 = 0, x = x, y = y, limit = limit}
  state = core.new()
  state.radius = radius
  still, rub, behind, slow = 0, 0, 0, 0
  senses.takeOver() -- D and R by hand: the arcade gearbox takes over a second for every change
  ai.setMode('disabled')
  manual = true
end

-- round it goes, towards where it came from
local function turnBack(e, map)
  if closed then -- not back to that place for a while. Only now: earlier the AI would plan its own turn somewhere before it
    for k = 0, 1 do -- the piece of road it stands on, and the one on this side of it: it may stand right where two meet
      local x, y = closed.x, closed.y
      local d = max(1, sqrt((e.x - x) ^ 2 + (e.y - y) ^ 2))
      local back = k * min(6, d * 0.6) / d
      probe:set(x + (e.x - x) * back, y + (e.y - y) * back, obj:getPosition().z)
      local ok, a, b = pcall(mapmgr.findClosestRoad, probe)
      if ok and a and b then plans.avoid(roads, map, a, b, 1e-3, 60) end
    end
  end
  local x, y
  local far = 0
  for i = #crumbs, 1, -1 do
    local c = crumbs[i]
    far = sqrt((c[1] - e.x) ^ 2 + (c[2] - e.y) ^ 2)
    if far > 40 then x, y = c[1], c[2] break end
  end
  if not x or (x - e.x) * e.dx + (y - e.y) * e.dy > 0 then x, y = e.x - e.dx * 45, e.y - e.dy * 45 end
  take('turn', x, y, 16)
end

-- free itself: see suspectBreakout.lua
local function breakFree()
  take('free', 0, 0, 30)
  busy.plan = breakout.new(state)
end

-- the road under it, for turning round in as few moves as the road allows
local road = {}
local function readRoad(e)
  local map = mapmgr and mapmgr.mapData
  if not map or not mapmgr.findClosestRoad then return end
  local ok, a, b, dist = pcall(mapmgr.findClosestRoad, obj:getPosition())
  if not ok or not a or not b or dist > 20 then return end
  local p, q = map.positions[a], map.positions[b]
  local dx, dy = q.x - p.x, q.y - p.y
  local len = sqrt(dx * dx + dy * dy)
  if len < 0.1 then return end
  dx, dy = dx / len, dy / len
  local t = (e.x - p.x) * dx + (e.y - p.y) * dy
  local half = (map.radius[a] + map.radius[b]) / 2
  road[1], road[2], road[3], road[4], road[5], road[6] = p.x + dx * t, p.y + dy * t, dx, dy, half, half -- as driverCore wants it
  return road
end

local function work(e, dt)
  busy.time = busy.time + dt
  roadTimer = roadTimer - dt
  if roadTimer <= 0 or busy.time <= dt * 1.5 then roadTimer = 0.25; cmd.road = readRoad(e) end
  cmd.cars, cmd.walls = near(), walls
  if busy.plan then
    local steer, push, doing, out = breakout.step(busy.plan, e, cmd, cmd.road, senses.ray, senses.piece, dt)
    if out or busy.time > busy.limit then return runAgain() end
    senses.work(steer, push, 0, dt)
    return say(doing)
  end
  local rx, ry = busy.x - e.x, busy.y - e.y
  local d = sqrt(rx * rx + ry * ry)
  if d < 6 or busy.time > 0.5 and not state.escape and e.speed > 3 and rx * e.dx + ry * e.dy > d * 0.8 or busy.time > busy.limit then return runAgain() end
  cmd.x, cmd.y, cmd.speed, cmd.push = busy.x, busy.y, 14, false
  local action, a, b, c = core.step(state, e, cmd, senses.ray, dt, senses.piece)
  if state.escape then return breakFree() end -- it is caught on something: think about the whole way out
  if action == 'pedals' then
    if not manual then
      ai.setMode('disabled')
      senses.takeOver()
      manual = true
    end
    senses.work(a, b, c, dt)
  else
    if manual then senses.handBack() manual = false end
    ai.setSlotTrafficTarget(a, b, obj:getPosition().z, c)
  end
  say('no way through, turning')
end

---------------------------------------------------------------------------------------------------
-- Deciding what to do about what it sees
---------------------------------------------------------------------------------------------------

-- a junction on the way before a closed place that it can still take at a sane speed. Returns its index in route.path
local function junction(path, map, speed, grip, limit)
  local found
  local brakes = max(4, (speed * speed - 100) / (2 * 5.5 * grip))
  for i = 2, way.n - 1 do
    local node = path[way.node[i]]
    if way.d[i] >= limit - 10 then break end
    if way.d[i] > brakes and node and way.node[i] ~= way.node[i + 1] then
      local before, after = path[way.node[i] - 1], path[way.node[i] + 1]
      local ix, iy = way.x[i] - way.x[i - 1], way.y[i] - way.y[i - 1]
      for other, link in pairs(map.graph[node] or {}) do
        if other ~= before and other ~= after and link.drivability > 0.05 and not (link.oneWay and link.inNode == other) then
          local p = map.positions[other]
          local ox, oy = p.x - way.x[i], p.y - way.y[i]
          if ix * ox + iy * oy > -0.6 * sqrt((ix * ix + iy * iy) * (ox * ox + oy * oy)) then found = way.node[i] end
        end
      end
    end
  end
  return found
end

local function decide(e, route, map)
  local list = {}
  for _, g in ipairs(gates) do
    if g.verdict == 'closed' then
      local grip = e.grip
      local stop = e.speed ^ 2 / (2 * 7.6 * grip) + 2 + min(4, e.speed * 0.2) -- can it stop at all? Turning round works from close by too
      if not closed or (closed.x - g.x) ^ 2 + (closed.y - g.y) ^ 2 > 400 then closed = {x = g.x, y = g.y} end
      closed.time = time
      if not closed.what then
        local path = route.path
        local at = junction(path, map, e.speed, grip, g.from)
        local ends = way.node[select(6, plans.at(way, g.ahead, 0)) + 1] -- the node behind the block
        for i = at or 1, at and (ends or at) - 1 or 0 do plans.avoid(roads, map, path[i], path[i + 1], 1e-3, 60) end
        if at then
          closed.what = 'side road'
          say('taking a side road', 3)
          route.plan.reRoute = true
        else
          closed.what = g.from > stop and 'turn' or 'hit'
        end
      elseif closed.what == 'side road' then closed.what = 'turn' end -- the way still leads there
      if closed.what == 'hit' and g.from > stop + 1 then closed.what = 'turn' end -- it stopped in time after all
      if closed.what == 'turn' then
        say('no way through, turning')
        list[#list + 1] = {x = g.x, y = g.y, before = max(0, g.ahead - g.from) + 24, after = g.after, speed = 4} -- it needs some room to turn
        if e.speed < 11 or g.from < 9 then return turnBack(e, map) end
      elseif closed.what == 'hit' then
        say(g.cost >= 100 and 'braking for the spikes' or 'no way out, hitting the weak end')
        g.speed, g.before = g.cost >= 100 and 1 or 13, g.before + 4
        list[#list + 1] = g
      end
      break -- nothing behind it matters now
    end
    list[#list + 1] = g
    if g.from < max(60, e.speed * 5) and abs(g.side - way.side) > 0.6 or g.block and g.from < 200 then
      if g.verdict == 'behind' then say('stuck behind a car') elseif g.over > 0.3 then say('going round on the verge') elseif g.block then say('going for the gap') else say('driving round them') end
    end
  end
  gates = list
  -- a road closed for it makes the AI plan a turn on the spot, at any speed: do that properly
  local back = plans.turnsBack(way)
  if back and back < e.speed ^ 2 / (2 * 6 * e.grip) + 10 then
    say('no way through, turning')
    local x, y = plans.at(way, back, 0)
    gates[#gates + 1] = {x = x, y = y, before = 8, after = 8, speed = 4}
    if e.speed < 8.5 then return turnBack(e, map) end
  end
end

---------------------------------------------------------------------------------------------------
-- Noticing that it gets nowhere
---------------------------------------------------------------------------------------------------

local function leaning(e) -- is its nose against a car?
  for _, c in ipairs(cars) do
    if (c.x - e.x) ^ 2 + (c.y - e.y) ^ 2 < 25 then
      for k = -1, 1 do
        local px, py = e.x + e.dx * 0.7 + e.dy * e.width * 0.5 * k - c.x, e.y + e.dy * 0.7 - e.dx * e.width * 0.5 * k - c.y
        if abs(px * c.dx + py * c.dy) < c.length / 2 + 0.1 and abs(px * c.dy - py * c.dx) < c.width / 2 + 0.1 then return true end
      end
    end
  end
  return false
end

local function goingNowhere(e, dt)
  local v = abs(e.speed)
  still = v < 1.2 and still + dt or max(0, still - dt)
  rub = v < 4 and leaning(e) and rub + dt or max(0, rub - 2 * dt)
  -- a police car in front that slows it down more and more: it does not wait until it stands
  local g = gates[1]
  slow = g and g.verdict == 'behind' and g.from < 9 and v < 7 and slow + dt or max(0, slow - dt)
  if since < 1 then return false end
  if still > 0.6 or rub > 0.6 or slow > 1.2 then return true end
  trailTimer = trailTimer - dt
  if trailTimer <= 0 then -- creeping about: a lot of driving, no distance
    trailTimer = 0.5
    trail[#trail + 1] = {e.x, e.y}
    if #trail > 9 then table.remove(trail, 1) end
    if #trail == 9 and v < 5 then
      local far = 0
      for i = 1, 8 do far = max(far, (trail[i][1] - e.x) ^ 2 + (trail[i][2] - e.y) ^ 2) end
      if far < 36 then trail = {}; return true end
    end
  end
  return false
end

-- Round and round the same small ring: after a round and a half the ring is made unattractive, so the next exit wins.
local function circling(e, route, map, dt)
  local turned = atan2(e.dx * (spin.dy or e.dy) - e.dy * (spin.dx or e.dx), e.dx * (spin.dx or e.dx) + e.dy * (spin.dy or e.dy))
  spin.dx, spin.dy = e.dx, e.dy
  spin.turned, spin.time = spin.turned + turned, spin.time + dt
  local far = (e.x - spin.x) ^ 2 + (e.y - spin.y) ^ 2
  if far > 90 * 90 or spin.time > 60 then spin.turned, spin.time, spin.x, spin.y = 0, 0, e.x, e.y end
  if abs(spin.turned) < 8 then return end -- 1.3 rounds
  spin.turned, spin.time = 0, 0
  local path = route.path
  for i = 2, #path do
    local a, b = map.positions[path[i - 1]], map.positions[path[i]]
    if (b.x - e.x) ^ 2 + (b.y - e.y) ^ 2 > 90 * 90 then break end
    if #crumbs > 0 then
      for _, c in ipairs(crumbs) do
        if (c[1] - (a.x + b.x) / 2) ^ 2 + (c[2] - (a.y + b.y) / 2) ^ 2 < 100 then plans.avoid(roads, map, path[i - 1], path[i], 0.1, 30) break end
      end
    end
  end
  route.plan.reRoute = true
  say('leaving by the next exit', 2)
end

---------------------------------------------------------------------------------------------------

local function watch(e, dt)
  since = since + dt
  local brain = plans.brain()
  local route, map = brain and brain.getCurrentRoute(), brain and brain.getMapData()
  corner.tune(bend, gates[1] ~= nil)
  if route and route.plan and route.plan[2] and map then
    plans.noCircles(map, true)
    plans.remember(roads, map, route)
    circling(e, route, map, dt)
    if e.speed > 1 then sweep(e, route.plan) end
    lookTimer = lookTimer - dt
    if lookTimer <= 0 then
      lookTimer = LOOK_EVERY
      lookAtCars(e)
      gates = {}
      if plans.readWay(way, route, map, e.x, e.y, RANGE) then
        gates = hazards.gates(seen, way, hazards.collect(seen, way, cars, e), e, verge, e.length)
        decide(e, route, map)
        if busy then return end
      end
    end
    if closed and time - closed.time > 4 then closed = nil end
    plans.lead(route, map, gates, e.speed, e.width, e.grip)
    plans.pace(route.plan, corner.limits(bend, e.grip, chaser, closed and closed.what ~= 'side road'))
    -- after a spin or a slide its way is behind it: the AI then coasts straight on with a third of the brakes
    local p = route.plan.targetPos
    if p and (p.x - e.x) * e.dx + (p.y - e.y) * e.dy < -1 and e.speed > 3 then behind = behind + dt else behind = 0 end
    if behind > 0.25 then
      local x, y = p.x, p.y
      if way.n > 1 and (x - e.x) ^ 2 + (y - e.y) ^ 2 < 200 then x, y = plans.at(way, 16, 0) end
      return take('turn', x, y, 9)
    end
  else
    lookTimer = lookTimer - dt
    if lookTimer <= 0 then lookTimer = LOOK_EVERY; lookAtCars(e) end
  end
  if goingNowhere(e, dt) then breakFree() end
end

-- between the AI and the car's controls, see suspectCorner.lua
local function guard(dt)
  if not on or busy or ai.mode ~= 'flee' then return end
  local brain = plans.brain()
  local doing = brain and brain.getCurrentRoute() and corner.guard(bend, brain, senses.update(0), way, dt)
  if doing then say(doing, 0.4) end
end

local function updateGFX(dt)
  if not on or dt <= 0 then return end
  time = time + dt
  hazards.update(seen, dt)
  plans.updateRoads(roads, dt)
  if not busy and ai.mode ~= 'flee' then return end
  local e = senses.update(dt)
  local c = crumbs[#crumbs]
  if not c or (c[1] - e.x) ^ 2 + (c[2] - e.y) ^ 2 > 64 then
    crumbs[#crumbs + 1] = {e.x, e.y}
    if #crumbs > 25 then table.remove(crumbs, 1) end
  end
  hazards.walls(seen, walls)
  if not busy then watch(e, dt) end
  if busy then
    lookTimer = lookTimer - dt
    if lookTimer <= 0 then lookTimer = LOOK_EVERY; lookAtCars(e) end
    work(e, dt)
  end
  wordTime, tellTimer = wordTime - dt, tellTimer - dt
  if word and wordTime > 0 and tellTimer <= 0 then
    tellTimer = 0.3
    obj:queueGameEngineLua(string.format('if policecommand_boxTest then policecommand_boxTest.fugitive(%d, %q) end', objectId, word))
  end
end

local function start(id)
  on, target, still, rub, behind, since, time = true, id, 0, 0, 0, 0, 0
  listedAt, closed, gates, trail, crumbs, slow = -9, nil, {}, {}, {}, 0
  seen, bend = hazards.new(), corner.new()
  spin.turned, spin.time = 0, 99
  release()
  corner.install(guard)
end

local function stop()
  if on then
    plans.forget(roads)
    local brain = plans.brain()
    if brain then
      plans.noCircles(brain.getMapData(), false)
      local route = brain.getCurrentRoute()
      if route and route.plan then plans.letGo(route, brain.getMapData()) end
    end
    corner.untune()
  end
  on = false
  if busy then release() end
end

M.start = start
M.stop = stop
M.setTarget = function(id)
  target = id
  if on and not busy and ai.mode == 'flee' then ai.setTargetObjectID(id) end
end
M.police = function(list) listed, listedAt = list, time end -- the same flat list the police drivers get, see driverCore
M.hazards = function(list) hazards.receive(seen, list) end -- strips and roadblock cars it can see: kind, x, y, dx, dy, half, gap, width
M.updateGFX = updateGFX
M.onReset = function() still, since = 0, 0; release() end
M.onExtensionUnloaded = function() stop(); corner.install(nil) end

return M
