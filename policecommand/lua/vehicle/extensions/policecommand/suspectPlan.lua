-- Works on the route the game's AI has planned, from the outside: which strip of the road it may use, how fast it may be
-- at a place, and which roads it should rather not take. The AI then steers, brakes and accelerates by itself.
-- It reads these numbers again in every frame:
--   node.laneLimLeft / laneLimRight   metres right of the road's middle line between which its line has to stay
--   node.manSpeed                     speed at that node; it brakes in time for it
--   edge.drivability                  how much it likes a road when it picks its way (this car's own copy of the map)
--   plan.reRoute                      pick a new way now
-- Sideways is always metres to the RIGHT of the middle of the road, seen in the direction of travel.

local M = {}

local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max

local EDGE = 0.4         -- m its side stays away from the edge of the road; the game's AI plans right up to the edge
M.EASY = 0.22           -- of the grip for moving over: it starts early, the AI follows its line with some delay
M.FULL = 5.77            -- a smooth change of lane over L metres at v m/s needs FULL * width * v^2 / L^2 of side grip

---------------------------------------------------------------------------------------------------
-- The inside of the game's AI. It hands it to its own debug drawing the first time that is switched on: listen in on that
-- once, then switch the drawing off again. nil if the game ever changes this.
---------------------------------------------------------------------------------------------------
local brain
function M.brain()
  if brain then return brain end
  local ok, found = pcall(function()
    local debugDraw = require('aiDebugDraw')
    if debugDraw.policecommandBrain then return debugDraw.policecommandBrain end
    local init, got = debugDraw.init, nil
    debugDraw.init = function(context) got = context; return init(context) end
    local before = ai.debugDraw
    pcall(debugDraw.enable)
    debugDraw.init = init
    ai.debugDraw = before
    debugDraw.policecommandBrain = got
    return got
  end)
  brain = ok and found or nil
  return brain
end

---------------------------------------------------------------------------------------------------
-- The way ahead as a line along the middle of the road
---------------------------------------------------------------------------------------------------

-- Half the road's real width at a node of the plan. Not simply halfWidth: lead() makes the road wider on paper, and the AI copies that number to
-- its next plan without saying so.
local function halfOf(n, path, map)
  local i, half = n.pathidx, n.pcHalf and n.halfWidth == n.pcWide and n.pcHalf or n.halfWidth
  local a, b = i and path and map and map.radius[path[i]], i and path and map and map.radius[path[i - 1] or path[i + 1]]
  return a and min(half, max(a, b or a)) or half
end

-- way: n points with x, y, d (metres from the car), half (half the road's width), node = index in route.path of the node it leads to
function M.newWay() return {n = 0, x = {}, y = {}, d = {}, half = {}, node = {}} end

function M.readWay(way, route, map, x, y, range)
  way.n = 0
  local plan = route and route.plan
  if not plan or not plan[2] then return false end
  local path = route.path
  local n = 0
  local function add(p, half, node)
    if n > 0 and (p.x - way.x[n]) ^ 2 + (p.y - way.y[n]) ^ 2 < 0.25 then return end
    n = n + 1
    way.x[n], way.y[n], way.half[n], way.node[n] = p.x, p.y, half, node
    way.d[n] = n > 1 and way.d[n - 1] + sqrt((p.x - way.x[n - 1]) ^ 2 + (p.y - way.y[n - 1]) ^ 2) or 0
  end
  for i = 1, plan.planCount or #plan do
    local p = plan[i]
    if not p then break end
    add(p.posOrig, halfOf(p, path, map), p.pathidx)
  end
  local last = way.node[n]
  if map and path and last then
    for i = last + 1, #path do
      if way.d[n] > range or not map.positions[path[i]] then break end
      add(map.positions[path[i]], map.radius[path[i]], i)
    end
  end
  way.n = n
  if n < 2 then return false end
  local here, side = M.place(way, x, y, 60) -- distances from the car, not from the first point
  here = here or 0
  for i = 1, n do way.d[i] = way.d[i] - here end
  way.side = side or 0
  return true
end

-- where a point is on the way: metres ahead, metres to the right, segment, distance from the line. far: only look this far ahead
function M.place(way, x, y, far)
  local best, ahead, side, at = 1e9
  for i = 1, way.n - 1 do
    if way.d[i] > (far or 1e9) then break end
    local len = way.d[i + 1] - way.d[i]
    local ex, ey = (way.x[i + 1] - way.x[i]) / len, (way.y[i + 1] - way.y[i]) / len
    local px, py = x - way.x[i], y - way.y[i]
    local t = px * ex + py * ey
    if i > 1 and t < 0 then t = 0 end
    if t > len then t = len end
    local rx, ry = px - ex * t, py - ey * t
    local d = rx * rx + ry * ry
    if d < best then best, ahead, side, at = d, way.d[i] + t, px * ey - py * ex, i end
  end
  return ahead, side, at, sqrt(best)
end

-- the other way round: a point on the way, this far ahead and this far to the right. Also returns the direction and half the width there
function M.at(way, ahead, side)
  local i = 1
  while i < way.n - 1 and way.d[i + 1] < ahead do i = i + 1 end
  local len = way.d[i + 1] - way.d[i]
  local ex, ey = (way.x[i + 1] - way.x[i]) / len, (way.y[i + 1] - way.y[i]) / len
  local t = ahead - way.d[i]
  local k = min(1, max(0, t / len))
  return way.x[i] + ex * t + ey * side, way.y[i] + ey * t - ex * side, ex, ey, way.half[i] + (way.half[i + 1] - way.half[i]) * k, i
end

-- metres ahead where the way turns back on itself, or nil: the AI plans that when a road is closed for it
function M.turnsBack(way)
  for i = 2, way.n - 1 do
    if way.d[i] > 0 then
      local ax, ay, bx, by = way.x[i] - way.x[i - 1], way.y[i] - way.y[i - 1], way.x[i + 1] - way.x[i], way.y[i + 1] - way.y[i]
      if ax * bx + ay * by < -0.8 * sqrt((ax * ax + ay * ay) * (bx * bx + by * by)) then return way.d[i] end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Leading its line
---------------------------------------------------------------------------------------------------

local function setLimits(n, half, low, high, width)
  local need = max(abs(low), abs(high)) + width * 0.5
  if need > half + 0.01 then -- beyond the edge: make the road wider for it
    n.pcHalf, n.pcWide, n.halfWidth = half, need + 0.1, need + 0.1
  else
    n.pcHalf, n.pcWide, n.halfWidth = nil, nil, half
  end
  -- its line stays 0.4 car widths inside the limits
  n.laneLimLeft, n.laneLimRight = low - 0.4 * width, high + 0.4 * width
  n.rangeLeft, n.rangeRight = 0.5 + 0.5 * n.laneLimLeft / n.halfWidth, 0.5 + 0.5 * n.laneLimRight / n.halfWidth -- near a parked car it goes back to these
  n.rangeLaneCount, n.rangeBestLane = 1, 0
end

-- gates: list of {x, y, side, before, after (metres it has to hold that line), speed}, nearest first. grip 0..1
function M.lead(route, map, gates, speed, width, grip)
  local plan, path = route.plan, route.path
  local count = plan.planCount or #plan
  for _, g in ipairs(gates) do -- where they are on the plan, along the middle line
    local best, sum = 36 * 36, 0
    g.at = nil
    for i = 1, count - 1 do
      local a, b = plan[i].posOrig, plan[i + 1].posOrig
      local ex, ey = b.x - a.x, b.y - a.y
      local len = sqrt(ex * ex + ey * ey)
      if len > 0.01 then
        ex, ey = ex / len, ey / len
        local t = (g.x - a.x) * ex + (g.y - a.y) * ey
        if (t >= 0 or i == 1) and t <= len then
          local d = ((g.x - a.x) * ey - (g.y - a.y) * ex) ^ 2
          if d < best then best, g.at = d, sum + t end
        end
        sum = sum + len
      end
    end
  end
  local reach = M.FULL * max(speed, 6) ^ 2 / (M.EASY * grip * 9.8) -- metres^2 of road for every metre sideways
  for _, g in ipairs(gates) do -- a gap it only gets to without touching anything when it is slow by the time it moves over
    g.reach, g.run, g.early = reach, 0, speed * 0.35
    if g.slower and g.over then
      g.reach = min(reach, M.FULL * g.slower ^ 2 / (0.38 * grip * 9.8))
      g.run = sqrt(max(0.5, g.over) * g.reach)
    end
  end
  local sum = 0
  for i = 1, count do
    local n = plan[i]
    if i > 1 then sum = sum + sqrt((n.posOrig.x - plan[i - 1].posOrig.x) ^ 2 + (n.posOrig.y - plan[i - 1].posOrig.y) ^ 2) end
    n.manSpeed = nil
    local half = halfOf(n, path, map)
    local room = max(0, half - width * 0.5 - min(EDGE, half * 0.1))
    local low, high = -room, room
    for k = #gates, 1, -1 do -- the nearest one last: where two of them do not go together, that is the one that counts
      local g = gates[k]
      if g.at then
        local u = g.at - sum
        local nextGap = plan[i + 1] and plan[i].length or 0
        local hold = u <= g.before and u >= -g.after or u > 0 and u < nextGap or u < 0 and i > 1 and -u < plan[i - 1].length -- also the nodes right before and after it
        local left = hold and 0 or u > 0 and max(0, u - g.before - g.early) ^ 2 / g.reach or 1e9
        if g.side and left < 50 then
          local a, b = g.side - left, g.side + left
          if a > high then low, high = a, a elseif b < low then low, high = b, b else low, high = max(low, a), min(high, b) end
        end
        if g.speed and (u <= g.before + g.run and u > -g.after or u < 0 and i > 1 and -u < plan[i - 1].length) then
          n.manSpeed = min(n.manSpeed or 1e9, g.speed)
        end
        if g.move and u <= g.before + g.moveRun and u > -g.after then n.manSpeed = min(n.manSpeed or 1e9, g.move) end
        if g.block and u < 60 and u > -25 then n.manSpeed = min(n.manSpeed or 1e9, 27) end -- there may be more around a roadblock than it can see from afar
      end
    end
    setLimits(n, half, low, high, width)
  end
end

function M.letGo(route, map)
  local plan = route.plan
  for i = 1, plan.planCount or #plan do
    local n = plan[i]
    if n then
      n.halfWidth = halfOf(n, route.path, map)
      n.manSpeed, n.pcHalf, n.pcWide = nil, nil, nil
    end
  end
end

-- 1 / radius of the circle through the line at s - h, s and s + h metres. key: 'pos' = the line it wants to drive, 'posOrig' = middle of the road
local dist = {}
local function onLine(plan, count, key, k, s) -- the point s metres along, looking from node k on
  if s < dist[k] then while k > 1 and dist[k] > s do k = k - 1 end else while k < count - 1 and dist[k + 1] < s do k = k + 1 end end
  if k >= count then k = count - 1 end
  local a, b = plan[k][key], plan[k + 1][key]
  local t = max(0, min(1, (s - dist[k]) / max(0.01, dist[k + 1] - dist[k])))
  return a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t
end
local function bendAt(plan, count, key, i, h)
  local ax, ay = onLine(plan, count, key, i, dist[i] - h)
  local cx, cy = onLine(plan, count, key, i, dist[i] + h)
  local b = plan[i][key]
  local ux, uy, vx, vy = b.x - ax, b.y - ay, cx - b.x, cy - b.y
  local bottom = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy) * ((cx - ax) ^ 2 + (cy - ay) ^ 2))
  return bottom > 0.01 and 2 * abs(ux * vy - uy * vx) / bottom or 0
end

-- The speed for every node, instead of the AI's own numbers (see suspectCorner.lua): side = m/s^2 for bends, brake = m/s^2 for slowing down
function M.pace(plan, side, brake)
  local count = plan.planCount or #plan
  dist[1] = 0
  for i = 2, count do dist[i] = dist[i - 1] + sqrt((plan[i].pos.x - plan[i - 1].pos.x) ^ 2 + (plan[i].pos.y - plan[i - 1].pos.y) ^ 2) end
  local after
  for i = count - 1, 1, -1 do
    local n = plan[i]
    local bend = max(bendAt(plan, count, 'pos', i, 9), bendAt(plan, count, 'pos', i, 16), 0.8 * bendAt(plan, count, 'posOrig', i, 16), 1e-4)
    local v2 = min(side / bend, n.manSpeed and n.manSpeed ^ 2 or 1e9)
    if after then
      local share = min(1, after * bend / side) -- what the bend already takes
      v2 = min(v2, after + 2 * brake * sqrt(max(0.04, 1 - share * share)) * (dist[i + 1] - dist[i]))
    end
    after, n.manSpeed = v2, sqrt(v2)
  end
end

---------------------------------------------------------------------------------------------------
-- Roads it should rather not take
---------------------------------------------------------------------------------------------------

function M.newRoads() return {edges = {}, last = nil} end

-- makes a road less attractive for a while
function M.avoid(roads, map, a, b, factor, seconds)
  local edge = map and map.graph[a] and map.graph[a][b]
  if not edge or not edge.drivability then return false end
  local mine = roads.edges[edge]
  if mine and edge.drivability ~= mine.now then mine = nil end -- the game changed it: start from that
  if not mine then
    mine = {was = edge.drivability, factor = 1}
    roads.edges[edge] = mine
  end
  mine.factor = max(1e-4, min(mine.factor, mine.factor * factor))
  mine.left = max(mine.left or 0, seconds)
  edge.drivability = mine.was * mine.factor
  mine.now = edge.drivability
  return true
end

function M.updateRoads(roads, dt)
  for edge, mine in pairs(roads.edges) do
    mine.left = mine.left - dt
    if mine.left <= 0 then
      if edge.drivability == mine.now then edge.drivability = mine.was end
      roads.edges[edge] = nil
    end
  end
end

function M.forget(roads)
  for _, mine in pairs(roads.edges) do mine.left = 0 end
  M.updateRoads(roads, 0)
end

-- A flee path that comes past the same place twice goes round in a circle, and the AI trips over that: when it joins the new path to the
-- old one it takes the LAST time that place is in the list (mergePathPrefix), the round drops out and what stays is a turn on the spot, in
-- the entry of the roundabout. So: leave the circle at its best exit. This car's own copy of the map only.
local exit = {left = 0}  -- the exit it has decided on: it plans anew every second and must not change its mind each time

-- the path up to its k-th node, then on by way of the node next
local function leave(find, map, path, k, next, chase, limit, a, b)
  local cut, seen = {}, {}
  for i = 1, k do cut[i], seen[path[i]] = path[i], true end
  local dir = map.positions[next] - map.positions[path[k]]
  dir:normalize()
  for _, n in ipairs(find(map, next, dir, chase, max(40, limit * 0.5), a, b) or {}) do
    if seen[n] then break end
    seen[n] = true
    cut[#cut + 1] = n
  end
  return cut
end

local function exitsOnly(find, map, path, chase, limit, a, b)
  local at = {}
  if exit.left > 0 then
    exit.left = exit.left - 1
    for i, node in ipairs(path) do
      if node == exit.node and map.graph[node] and map.graph[node][exit.to] and map.graph[node][exit.to].drivability > 0.03 and path[i - 1] ~= exit.to then return leave(find, map, path, i, exit.to, chase, limit, a, b) end
    end
  end
  for i, node in ipairs(path) do
    if at[node] then
      if path[i - 2] == node then return path end -- it turns back, that is not a circle
      local graph, pos = map.graph, map.positions
      local on, best, bestScore, bestNode = {}, nil, -1, nil
      for k = 1, i do on[path[k]] = true end
      for k = max(2, at[node]), i - 1 do -- not back at its first node: it has just come from there
        local p, q = pos[path[k - 1]], pos[path[k]]
        for other, link in pairs(graph[path[k]]) do
          if not on[other] and link.drivability > 0.03 and not (link.oneWay and link.inNode == other) then
            local o = pos[other]
            local ox, oy, ix, iy, cx, cy = o.x - q.x, o.y - q.y, q.x - p.x, q.y - p.y, q.x - chase.x, q.y - chase.y
            local ol, il, cl = max(0.1, sqrt(ox * ox + oy * oy)), max(0.1, sqrt(ix * ix + iy * iy)), max(0.1, sqrt(cx * cx + cy * cy))
            local score = link.drivability * (2 + (ox * ix + oy * iy) / (ol * il) + (ox * cx + oy * cy) / (ol * cl))
            if score > bestScore then best, bestScore, bestNode = k, score, other end
          end
        end
      end
      if not best then
        for k = #path, i, -1 do path[k] = nil end
        return path
      end
      exit.node, exit.to, exit.left = path[best], bestNode, 12
      return leave(find, map, path, best, bestNode, chase, limit, a, b)
    end
    at[node] = i
  end
  return path
end

function M.noCircles(map, on)
  if not on then exit.left = 0 end
  if not map or not map.getFleePath then return end
  local mine = rawget(map, 'policecommandFlee')
  if on and not mine then
    local find = map.getFleePath
    map.policecommandFlee = true
    map.getFleePath = function(self, start, dir, chase, limit, a, b)
      local path = find(self, start, dir, chase, limit, a, b)
      return path and path[2] and exitsOnly(find, self, path, chase, limit or 100, a, b) or path
    end
  elseif not on and mine then
    map.policecommandFlee, map.getFleePath = nil, nil -- back to the game's own
  end
end

-- The AI picks its way without knowing where it has been: in a roundabout "straight on along the ring" wins every time.
-- Roads it has just driven count less.
function M.remember(roads, map, route)
  local plan, path = route.plan, route.path
  local i = plan and plan[2] and plan[2].pathidx
  local a, b = i and path[i - 1], i and path[i]
  if not a or not b or roads.b == b then return end
  if roads.a and roads.b == a then M.avoid(roads, map, roads.a, a, 0.45, 45) end
  roads.a, roads.b = a, b
end

return M
