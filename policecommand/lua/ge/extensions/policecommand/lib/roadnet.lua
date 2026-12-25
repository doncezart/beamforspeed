-- The map's roads as a network: other ways to get somewhere, and places to cut the suspect off.
-- Plain maths and no game calls, so it can be tested outside BeamNG.
-- graph[a][b] = edge {inNode, oneWay, drivability}, positions[a] = {x, y, z}

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, abs, min, max, atan2 = math.sqrt, math.abs, math.min, math.max, math.atan2
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

---------------------------------------------------------------------------------------------------
-- Line: a drivable line through a list of points
---------------------------------------------------------------------------------------------------

local Line = {}
Line.__index = Line
local STEP = 3

-- rounds off the corners of the road points and puts a point every 3 m
function M.newLine(points)
  local p = points
  for _ = 1, 2 do -- cut the corners twice
    if #p < 3 then break end
    local q = {p[1]}
    for i = 1, #p - 1 do
      local a, b = p[i], p[i + 1]
      if i > 1 then q[#q + 1] = {a[1] * 0.75 + b[1] * 0.25, a[2] * 0.75 + b[2] * 0.25, a[3] * 0.75 + b[3] * 0.25} end
      if i < #p - 1 then q[#q + 1] = {a[1] * 0.25 + b[1] * 0.75, a[2] * 0.25 + b[2] * 0.75, a[3] * 0.25 + b[3] * 0.75} end
    end
    q[#q + 1] = p[#p]
    p = q
  end
  local out, rest = {p[1]}, STEP
  for i = 1, #p - 1 do
    local a, b = p[i], p[i + 1]
    local ex, ey, ez = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local len, at = sqrt(ex * ex + ey * ey), 0
    while len - at >= rest do
      at, rest = at + rest, STEP
      local t = at / len
      out[#out + 1] = {a[1] + ex * t, a[2] + ey * t, a[3] + ez * t}
    end
    rest = rest - (len - at)
  end
  if #out < 2 then out[2] = p[#p] end
  return setmetatable({points = out, length = (#out - 1) * STEP, done = 0}, Line)
end

-- x, y, z and direction at a distance along the line; past the end it goes on straight
function Line:at(d)
  local p = self.points
  local i = clamp(math.floor(d / STEP) + 1, 1, #p - 1)
  local a, b, t = p[i], p[i + 1], d / STEP - i + 1
  local ex, ey = b[1] - a[1], b[2] - a[2]
  local len = max(1e-6, sqrt(ex * ex + ey * ey))
  return a[1] + ex * t, a[2] + ey * t, a[3] + (b[3] - a[3]) * clamp(t, 0, 1), ex / len, ey / len
end

-- where a position is on the line between two distances: metres along it, metres to the right, direction there. nil = nowhere near
function Line:place(x, y, from, to, wide) -- wide: m beside it at most (40)
  local p, best, bestD = self.points, nil, (wide or 40) ^ 2
  for i = max(1, math.floor(from / STEP)), min(#p, math.floor(to / STEP) + 1) do
    local d = (x - p[i][1]) ^ 2 + (y - p[i][2]) ^ 2
    if d < bestD then best, bestD = i, d end
  end
  if not best then return end
  local px, py, _, dx, dy = self:at((best - 1) * STEP)
  return (best - 1) * STEP + (x - px) * dx + (y - py) * dy, (x - px) * dy - (y - py) * dx, dx, dy
end

-- moves the line's own progress on to a position; returns it and the distance to the line (self.side: metres right of it)
function Line:advance(x, y)
  local p, best, bestD = self.points, 1, math.huge
  local from = max(1, math.floor(self.done / STEP) - 3)
  for i = from, min(#p, from + 24) do
    local d = (x - p[i][1]) ^ 2 + (y - p[i][2]) ^ 2
    if d < bestD then best, bestD = i, d end
  end
  local px, py, _, dx, dy = self:at((best - 1) * STEP)
  self.done = clamp((best - 1) * STEP + (x - px) * dx + (y - py) * dy, 0, self.length)
  self.side = (x - px) * dy - (y - py) * dx
  return self.done, sqrt(bestD)
end

-- Fastest sensible speed from a place on a path, looking ahead far enough to brake for the next bend.
-- pathAt(d) returns x, y, z, dx, dy. grip: 1 = dry road, about 0.5 = snow
-- gripAt(x, y) returns what is known about the grip of a place, or nil: ice in the next bend counts now, not when it is there
-- provenAt(d): the speed somebody already drove there, or nil: what the suspect just did, a pursuit car can do as well
-- returns the speed, and the worst grip on the way
-- Measured in chases on asphalt: the player corners with up to 12 m/s2, a police car brakes with 8.5. So whatever the grip says, a plan
-- counts on 1.3 at most: more than that ends in the barrier.
local LATERAL, BRAKING, MOST = 8, 9, 1.3 -- m/s2 at grip 1 (braking: twice what it is, for v2 = 2as)
local SLICK = 9.8                       -- m/s2 at grip 1: the same where it is slippery
local PROVEN = 11.5                      -- m/s2: nobody follows round a bend faster than this, whatever the suspect did
function M.cornerSpeed(path, pathAt, from, speed, grip, gripAt, provenAt)
  grip = min(grip, MOST)
  local limit, worst = math.huge, grip
  local late = 3 + speed * 0.25 -- m until the brakes bite
  local lateral = LATERAL + max(0, min(1, (speed - 22) / 8)) -- a little more on fast roads; in town it only leads into walls
  local ahead, far = 0, max(15, speed * speed / (9 * grip) + 7 + late)
  while ahead <= far do
    local ax0, ay0, _, ax, ay = pathAt(path, from + ahead - 9, 0)
    local bx0, by0, _, bx, by = pathAt(path, from + ahead + 9, 0)
    local here = min(grip, gripAt and gripAt((ax0 + bx0) * 0.5, (ay0 + by0) * 0.5) or grip)
    if here < worst then
      worst = here
      far = max(far, min(260, speed * speed / (9 * here) + 7 + late))
    end
    local bend = abs(atan2(ax * by - ay * bx, ax * bx + ay * by)) / 18
    if bend > 0.002 then
      local square = lateral * here / bend
      local proven = provenAt and provenAt(from + ahead)
      if proven and here > 0.62 then square = max(square, min(proven * proven, PROVEN * here / (0.9 * MOST) / bend))
      elseif proven then square = max(square, min(0.85 * proven * proven, SLICK * here / bend)) end -- grass, dirt, snow: what it got away with, with something in hand
      limit = min(limit, sqrt(square + BRAKING * worst * max(0, ahead - late)))
    end
    ahead = ahead + 6
  end
  return limit, worst
end

---------------------------------------------------------------------------------------------------
-- Net: the road graph
---------------------------------------------------------------------------------------------------

local Net = {}
Net.__index = Net

-- closest(x, y, z) returns the two nodes of the nearest road and the distance to it (the game has one, tests bring their own)
-- radius[node] = half the width of the road there (optional: without it nobody knows how wide a road is)
function M.newNet(graph, positions, closest, radius)
  return setmetatable({graph = graph, positions = positions, closest = closest, radius = radius}, Net)
end

local function gap(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

-- shortest ways from one or more nodes. starts = {[node] = metres}. The road between block1 and block2 is closed.
-- Going against a one-way road is allowed (this is the police) but counts a little longer.
function Net:search(starts, limit, block1, block2)
  local graph, pos = self.graph, self.positions
  local dist, prev, final = {}, {}, {}
  local heap, n = {}, 0
  local function push(node, d)
    n = n + 1
    local i = n
    while i > 1 do
      local up = math.floor(i / 2)
      if heap[up][1] <= d then break end
      heap[i] = heap[up]
      i = up
    end
    heap[i] = {d, node}
  end
  local function pop()
    local top, last = heap[1], heap[n]
    heap[n] = nil
    n = n - 1
    if n > 0 then
      local i = 1
      while true do
        local k = i * 2
        if k > n then break end
        if k < n and heap[k + 1][1] < heap[k][1] then k = k + 1 end
        if heap[k][1] >= last[1] then break end
        heap[i] = heap[k]
        i = k
      end
      heap[i] = last
    end
    return top[2], top[1]
  end
  for node, d in pairs(starts) do
    dist[node] = d
    push(node, d)
  end
  while n > 0 do
    local node, d = pop()
    if not final[node] then
      final[node] = true
      for other, edge in pairs(graph[node] or {}) do
        local closed = (node == block1 and other == block2) or (node == block2 and other == block1)
        if not closed and not final[other] and (edge.drivability or 1) >= 0.25 then
          local to = d + gap(pos[node], pos[other]) * ((edge.oneWay and edge.inNode ~= node) and 1.1 or 1)
          if to < limit and to < (dist[other] or math.huge) then
            dist[other], prev[other] = to, node
            push(other, to)
          end
        end
      end
    end
  end
  return dist, prev
end

-- If the road n1 -> n2 is part of a small loop (a roundabout, a block of houses): the nodes around it after n2, back to n1
function Net:loop(n1, n2, longest)
  local dist, prev = self:search({[n2] = 0}, longest, n1, n2)
  if not dist[n1] then return end
  local list, node = {}, n1
  while node do
    table.insert(list, 1, node)
    node = prev[node]
  end
  return list, dist[n1] + gap(self.positions[n1], self.positions[n2])
end

local TURN = 150 -- m: turning round takes about 12 s, a car on its way drives this far in that time
M.TURN = TURN

-- where a car can start from: both ends of the road it is on
local function startNodes(self, car, sus)
  local a, b = self.closest(car.x, car.y, car.z)
  if not a or not self.positions[b] then return end
  local pa, pb = self.positions[a], self.positions[b]
  local len = max(0.01, gap(pa, pb))
  local ex, ey = (pb.x - pa.x) / len, (pb.y - pa.y) / len
  local t = clamp((car.x - pa.x) * ex + (car.y - pa.y) * ey, 0, len)
  local along = car.dx * ex + car.dy * ey
  local starts = {[a] = t + (along > 0.3 and TURN or 0), [b] = len - t + (along < -0.3 and TURN or 0)}
  if (a == sus.n1 and b == sus.n2) or (a == sus.n2 and b == sus.n1) then -- same bit of road: it cannot drive through the suspect
    local ahead = (car.x - sus.x) * sus.dx + (car.y - sus.y) * sus.dy > 0
    starts[ahead and sus.n1 or sus.n2] = nil
  end
  return starts
end

local function lineTo(self, car, prev, node)
  local nodes = {}
  while node do
    table.insert(nodes, 1, node)
    node = prev[node]
  end
  local points = {{car.x, car.y, car.z}}
  for i, id in ipairs(nodes) do
    local p = self.positions[id]
    if i > 1 or #nodes == 1 or (p.x - car.x) ^ 2 + (p.y - car.y) ^ 2 > 36 then points[#points + 1] = {p.x, p.y, p.z} end
  end
  return M.newLine(points)
end

-- car: x, y, z, dx, dy. sus: x, y, dx, dy, speed, n1, n2 (its road, in its direction). ahead: nodes it will probably pass, from n2 on
-- Returns a cut-off {line, node, dirX, dirY, early} if the car can be somewhere on the suspect's way before it,
-- and the length of the shortest road route to the suspect with its line.
-- horizon: how far ahead of the suspect it looks for a place, in metres
-- other: the nodes it passes if it turns off where it usually does (optional)
function Net:plan(car, sus, ahead, grip, keepNode, loopNodes, horizon, other)
  local starts = startNodes(self, car, sus)
  if not starts then return end
  horizon = horizon or 320
  local dist, prev = self:search(starts, max(900, horizon * 1.8), sus.n1, sus.n2)
  local pos = self.positions

  local best
  local function try(nodes, isLoop)
    local from, d = sus, 0
    for i, node in ipairs(nodes) do
      local p = pos[node]
      d = d + gap(from, p)
      if d > horizon then break end
      local way = dist[node]
      if way and d > 22 then
        local mine = way / clamp((12 + way / 25) * sqrt(grip / 0.8), 9, 28) + 1
        local early = d / max(9, sus.speed, (sus.pace or 0) * 0.8) - mine -- pace: how fast it has been going lately. A short stop at a roadblock is no slow suspect
        if node == keepNode then early = early + 2 end
        if early > 0.7 and (not best or node == keepNode or (d < best.d and best.node ~= keepNode)) then
          local len = max(0.01, gap(from, p))
          best = {node = node, d = d, early = early, dirX = (p.x - from.x) / len, dirY = (p.y - from.y) / len, loop = isLoop}
        end
      end
      from = p
    end
  end
  try(ahead, false)
  if loopNodes then try(loopNodes, true) end
  if other then try(other, false) end
  if best then best.line = lineTo(self, car, prev, best.node) end

  local back = dist[sus.n1]
  local length = back and back + gap(pos[sus.n1], sus)
  return best, length, back and function()
    local line = lineTo(self, car, prev, sus.n1)
    return line
  end
end

-- The way by road to the place on the road nearest to (x, y), for a suspect who left it. Returns the line and that place.
function Net:shadow(car, x, y, z)
  local a, b = self.closest(x, y, z, 700)
  if not a or not self.positions[b] then return end
  local pa, pb = self.positions[a], self.positions[b]
  local len = max(0.01, gap(pa, pb))
  local ex, ey = (pb.x - pa.x) / len, (pb.y - pa.y) / len
  local t = clamp((x - pa.x) * ex + (y - pa.y) * ey, 0, len)
  local place = {x = pa.x + ex * t, y = pa.y + ey * t, z = pa.z + (pb.z - pa.z) * t / len}
  if gap(car, place) < 45 then return M.newLine({{car.x, car.y, car.z}, {place.x, place.y, place.z}}), place end
  local starts = startNodes(self, car, {})
  if not starts then return end
  local dist, prev = self:search(starts, 2500)
  if not dist[a] and not dist[b] then return end
  local node = (dist[a] or math.huge) + t < (dist[b] or math.huge) + len - t and a or b
  local line = lineTo(self, car, prev, node)
  local points = line.points
  points[#points + 1] = {place.x, place.y, place.z}
  return M.newLine(points), place
end

-- The first place on the road ahead of a car where there is room to turn round: a junction or a wide bit of road.
-- wide: half the width it takes. Returns the line there, the metres and the node, or nil if there is none within far metres
function Net:turnPlace(car, far, wide)
  local a, b = self.closest(car.x, car.y, car.z)
  if not a or not self.positions[b] then return end
  local pos, radius = self.positions, self.radius
  local ex, ey = pos[b].x - pos[a].x, pos[b].y - pos[a].y
  if ex * car.dx + ey * car.dy < 0 then a, b = b, a end
  local points, d = {{car.x, car.y, car.z}}, gap(car, pos[b])
  for _ = 1, 40 do
    if d > far then return end
    local p = pos[b]
    points[#points + 1] = {p.x, p.y, p.z}
    local ways, onward = 0, nil
    for other in pairs(self.graph[b] or {}) do
      ways = ways + 1
      if other ~= a then onward = other end
    end
    if d > 8 and (ways > 2 or radius and (radius[b] or 0) >= wide) then return M.newLine(points), d, b end
    if ways ~= 2 or not onward then return end -- the road ends here
    d = d + gap(p, pos[onward])
    a, b = b, onward
  end
end

-- half the width of the road a car is on, nil if nobody knows
function Net:halfWidth(car)
  local a, b = self.closest(car.x, car.y, car.z)
  if a and self.radius then return min(self.radius[a] or 4, self.radius[b] or 4) end
end

-- The free road next to something that lies across part of it (x, y, dx, dy, half as in hazards.lua), as if no car stood there:
-- metres to the right of its middle, and the width
function Net:beside(h)
  local a, b = self.closest(h.x, h.y, h.z)
  local pa, pb = self.positions[a or false], self.positions[b or false]
  if not pa or not pb then return end
  local ex, ey = pb.x - pa.x, pb.y - pa.y
  local len = max(0.1, sqrt(ex * ex + ey * ey))
  local off = ((h.x - pa.x) * ey - (h.y - pa.y) * ex) / len -- right of the middle of the road, seen from a to b
  if ex * h.dx + ey * h.dy < 0 then off = -off end
  local radius = self:halfWidth(h) or 3.5
  local left, right = radius + off - h.half, radius - off - h.half
  if left > right then return -h.half - left * 0.5, left end
  return h.half + right * 0.5, right
end

-- The nodes the suspect passes if it turns off at the next junction. side: -1 left, 1 right. nodes: n1, then the road straight on
function Net:turnOff(n1, nodes, side)
  local pos = self.positions
  for i = 1, #nodes - 1 do
    local before, at, on = pos[nodes[i - 1] or n1], pos[nodes[i]], nodes[i + 1]
    local hx, hy = at.x - before.x, at.y - before.y
    for other, edge in pairs(self.graph[nodes[i]] or {}) do
      if other ~= on and other ~= (nodes[i - 1] or n1) and (edge.drivability or 1) >= 0.25 then
        local rx, ry = pos[other].x - at.x, pos[other].y - at.y
        local right = (rx * hy - ry * hx) / max(0.1, sqrt((rx * rx + ry * ry) * (hx * hx + hy * hy)))
        if right * side > 0.5 then
          local list = {}
          for k = 1, i do list[k] = nodes[k] end
          local from, here, d = nodes[i], other, 0
          while here and d < 300 do -- straight on from there
            list[#list + 1] = here
            local p, q, best, bestDot = pos[from], pos[here], nil, 0.5
            d = d + gap(p, q)
            for n in pairs(self.graph[here] or {}) do
              if n ~= from then
                local ax, ay, bx, by = q.x - p.x, q.y - p.y, pos[n].x - q.x, pos[n].y - q.y
                local dot = (ax * bx + ay * by) / max(0.1, sqrt((ax * ax + ay * ay) * (bx * bx + by * by)))
                if dot > bestDot then best, bestDot = n, dot end
              end
            end
            from, here = here, best
          end
          return list
        end
      end
    end
  end
end

-- the way by road to a node
function Net:to(car, node)
  local starts = startNodes(self, car, {})
  if not starts then return end
  local dist, prev = self:search(starts, 1800)
  if dist[node] then return lineTo(self, car, prev, node), dist[node] end
end

-- Places to look for a suspect who got out of sight: road nodes up to far metres by road from where it was last seen,
-- first the ones it may just have reached and the ones in the direction it was going
function Net:hideouts(x, y, z, dx, dy, far)
  local a, b = self.closest(x, y, z, 700)
  if not a or not self.positions[b] then return {} end
  local dist = self:search({[a] = gap({x = x, y = y}, self.positions[a]), [b] = gap({x = x, y = y}, self.positions[b])}, far)
  local list = {}
  for node, d in pairs(dist) do
    if d > 120 then
      local p = self.positions[node]
      local rx, ry = p.x - x, p.y - y
      list[#list + 1] = {node = node, x = p.x, y = p.y, score = abs(d - far * 0.6) / 100 - 2 * (rx * dx + ry * dy) / max(1, sqrt(rx * rx + ry * ry))}
    end
  end
  table.sort(list, function(p, q) if p.score ~= q.score then return p.score < q.score end return tostring(p.node) < tostring(q.node) end)
  return list
end

return M
