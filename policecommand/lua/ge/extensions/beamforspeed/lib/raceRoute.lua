-- The road a race goes over: finds a way over the road network, knows how wide it is and which part of it is ours, and lays a
-- racing line into it. Plain maths and no game calls, so it can be tested outside BeamNG.
-- graph, positions and radius are those of map.getGraphpath(). side: 1 = they drive on the right, -1 = on the left.
-- Everywhere: s = metres along the route, l = metres to the right of the middle of the road.

local M = {}

local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')

local sqrt, abs, min, max, floor, atan2, sin, asin = math.sqrt, math.abs, math.min, math.max, math.floor, math.atan2, math.sin, math.asin
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local STEP = 3            -- m between two points of a line, as in roadnet.lua
local DRIVABLE, NARROW = 0.5, 2.4 -- nobody races down a track, or down a road this narrow (m, half the width)
local SHARP = 2.1         -- rad: no turning back on itself at a junction
local BEND = 0.45         -- rad: from here on it is a turn he has to slow down for
local RUNOUT = 200        -- m of road behind the finish, to slow down on
local EDGE = 1.45         -- m from the middle of the car to the edge of the road

---------------------------------------------------------------------------------------------------
-- Finding a way
---------------------------------------------------------------------------------------------------

local Net = {}
Net.__index = Net

function M.new(graph, positions, radius, side)
  return setmetatable({graph = graph, positions = positions, radius = radius or {}, side = side or 1}, Net)
end

local function open(self, from, to, edge)
  if edge.oneWay and edge.inNode ~= from then return false end
  return (edge.drivability or 1) >= DRIVABLE and edge.type ~= 'private' and min(self.radius[from] or 3, self.radius[to] or 3) >= NARROW and self.positions[to] ~= nil
end

-- m/s somebody in a hurry makes good on this piece: big roads are liked better than back alleys
local function pace(self, from, to, edge)
  local wide = min(self.radius[from] or 3, self.radius[to] or 3)
  return clamp((edge.speedLimit or 6 + wide * 3) * 1.3, 9, 45) * (wide < 3 and 0.8 or 1)
end

-- Starts looking over the roads ahead of a place. n1, n2: the road it is on (as the game's findClosestRoad gives it). far: m by road.
-- speed: how fast he is, no turning off before he can have slowed down for it.
-- Call search:more(n) until it returns true. nil: this road cannot be driven that way.
local Search = {}
Search.__index = Search
-- At a junction the nearest road may be the one that goes off to the side. Of all that begin or end here: the one that goes his way
function Net:onto(x, y, dx, dy, n1, n2)
  local best, bestScore, a1, a2 = nil, math.huge, n1, n2
  for i = 1, 2 do
    local a = i == 1 and n1 or n2
    local p = self.positions[a]
    for b in pairs(self.graph[a] or {}) do
      local q = self.positions[b]
      if p and q then
        local ex, ey = q.x - p.x, q.y - p.y
        local len = max(0.01, sqrt(ex * ex + ey * ey))
        ex, ey = ex / len, ey / len
        local t = clamp((x - p.x) * ex + (y - p.y) * ey, 0, len)
        local off = sqrt((p.x + ex * t - x) ^ 2 + (p.y + ey * t - y) ^ 2)
        local score = max(0, off - 2) * 0.5 + (1 - abs(ex * dx + ey * dy)) * 10 + (len < 8 and 0.5 or 0)
        if score < bestScore then best, bestScore, a1, a2 = true, score, a, b end
      end
    end
  end
  return a1, a2
end

function Net:search(x, y, dx, dy, n1, n2, far, speed)
  if not n1 or not n2 then return end
  n1, n2 = self:onto(x, y, dx, dy, n1, n2)
  local p, q = self.positions[n1], self.positions[n2]
  if not p or not q or not self.graph[n1] then return end
  if (q.x - p.x) * dx + (q.y - p.y) * dy < 0 then n1, n2, p, q = n2, n1, q, p end
  local edge = self.graph[n1] and self.graph[n1][n2]
  if not edge or not open(self, n1, n2, edge) then return end
  local ex, ey = q.x - p.x, q.y - p.y
  local len = max(0.01, sqrt(ex * ex + ey * ey))
  ex, ey = ex / len, ey / len
  local t = clamp((x - p.x) * ex + (y - p.y) * ey, 0, len)
  local s = setmetatable({net = self, far = far, roll = (speed or 0) * 1.5 + (speed or 0) ^ 2 / 9, n1 = n1, from = {p.x + ex * max(0, t - 12), p.y + ey * max(0, t - 12), p.z + ((q.z or 0) - (p.z or 0)) * t / len}, behind = min(t, 12),
    cost = {[n2] = 0}, dist = {[n2] = len - t}, prev = {[n2] = n1}, wind = {[n2] = 0}, thin = {[n2] = 0}, final = {[n1] = true}, order = {}, heap = {{0, n2}}, n = 1}, Search)
  return s
end

function Search:push(node, d)
  local heap = self.heap
  self.n = self.n + 1
  local i = self.n
  while i > 1 do
    local up = floor(i / 2)
    if heap[up][1] <= d then break end
    heap[i], i = heap[up], up
  end
  heap[i] = {d, node}
end

function Search:pop()
  local heap, n = self.heap, self.n
  local top, last = heap[1], heap[n]
  heap[n], self.n = nil, n - 1
  n = n - 1
  if n > 0 then
    local i = 1
    while true do
      local k = i * 2
      if k > n then break end
      if k < n and heap[k + 1][1] < heap[k][1] then k = k + 1 end
      if heap[k][1] >= last[1] then break end
      heap[i], i = heap[k], k
    end
    heap[i] = last
  end
  return top[2]
end

function Search:more(count)
  local net = self.net
  local graph, pos, radius = net.graph, net.positions, net.radius
  for _ = 1, count or math.huge do
    if self.n == 0 then
      self.done = true
      return true
    end
    local node = self:pop()
    if not self.final[node] then
      self.final[node] = true
      self.order[#self.order + 1] = node
      local p, b = pos[node], pos[self.prev[node]]
      local hx, hy = p.x - b.x, p.y - b.y
      local straight = 9 -- so near that he cannot slow down for a turn he goes on along the road, however that bends
      if self.dist[node] < self.roll then
        for other, edge in pairs(graph[node] or {}) do
          if other ~= self.prev[node] and open(net, node, other, edge) then
            local ex, ey = pos[other].x - p.x, pos[other].y - p.y
            straight = min(straight, abs(atan2(hx * ey - hy * ex, hx * ex + hy * ey)))
          end
        end
      end
      for other, edge in pairs(graph[node] or {}) do
        if not self.final[other] and open(net, node, other, edge) then
          local q = pos[other]
          local ex, ey = q.x - p.x, q.y - p.y
          local len = sqrt(ex * ex + ey * ey)
          local turn = abs(atan2(hx * ey - hy * ex, hx * ex + hy * ey))
          local d = self.dist[node] + len
          if turn < SHARP and d <= self.far and (turn < BEND or turn <= straight + 0.01) then
            local c = self.cost[node] + len / pace(net, node, other, edge) + max(0, turn - 0.5) * 4
            if c < (self.cost[other] or math.huge) then
              self.cost[other], self.dist[other], self.prev[other] = c, d, node
              self.wind[other] = self.wind[node] + turn
              self.thin[other] = self.thin[node] + ((radius[other] or 3) < 3 and len or 0)
              self:push(other, c)
            end
          end
        end
      end
    end
  end
  return false
end

-- Backwards along the roads that lead to n1 and on to n2: the first place at least lo and at most hi m before n1 that ok(x, y, z) likes.
-- Returns x, y, z, dx, dy (he drives towards n1). One way back at random, so ask a few times
function Net:behind(n1, n2, lo, hi, ok, random)
  local pos, graph, radius, d = self.positions, self.graph, self.radius, 0
  local node, on = n1, n2
  for _ = 1, 60 do
    local p, q = pos[node], pos[on]
    local hx, hy = q.x - p.x, q.y - p.y
    local best, count = nil, 0
    for other, edge in pairs(graph[node] or {}) do
      if other ~= on and pos[other] and (radius[other] or 3) >= 2.8 then
        local back = graph[other] and graph[other][node]
        local ex, ey = p.x - pos[other].x, p.y - pos[other].y
        if back and open(self, other, node, back) and abs(atan2(ex * hy - ey * hx, ex * hx + ey * hy)) < 1.1 then
          count = count + 1
          if random() * count <= 1 then best = other end
        end
      end
    end
    if not best then return end
    local b = pos[best]
    local ex, ey = p.x - b.x, p.y - b.y
    local len = max(0.1, sqrt(ex * ex + ey * ey))
    ex, ey = ex / len, ey / len
    for k = 1, max(1, floor(len / 25)) do
      local t = min(len, k * 25 - 10)
      if len < 25 then t = len * 0.5 end
      if d + t > hi then return end
      if d + t >= lo then
        local side = self.side * min(radius[node] or 3, radius[best] or 3) * (open(self, node, best, graph[node][best]) and 0.5 or 0)
        local x, y, z = p.x - ex * t + ey * side, p.y - ey * t - ex * side, p.z + (b.z - p.z) * t / len
        if ok(x, y, z) then return x, y, z, ex, ey end
      end
    end
    d = d + len
    node, on = best, node
  end
end

-- After the search: how much road there still is behind every place
local function onward(self)
  if self.deep then return end
  local deep, child = {}, {}
  for i = #self.order, 1, -1 do -- the last ones first: whoever comes later was reached from one before it
    local node = self.order[i]
    deep[node] = deep[node] or self.dist[node]
    local up = self.prev[node]
    if up and self.dist[up] and deep[node] > (deep[up] or 0) then deep[up], child[up] = deep[node], node end
  end
  self.deep, self.child = deep, child
end

-- the longest way that was found, m
function Search:reach()
  onward(self)
  local far = 0
  for _, d in pairs(self.deep) do far = max(far, d) end
  return far
end

-- A place about want m away, between lo and hi, that makes a good finish. random: 0..1. nil = there is none
function Search:goal(want, lo, hi, random)
  onward(self)
  local best, bestScore
  local pos, radius = self.net.positions, self.net.radius
  for _, node in ipairs(self.order) do
    local d = self.dist[node]
    if d >= lo and d <= hi and self.deep[node] >= d + 90 then
      local p, ways = pos[node], 0
      for _ in pairs(self.net.graph[node]) do ways = ways + 1 end
      local crow = sqrt((p.x - self.from[1]) ^ 2 + (p.y - self.from[2]) ^ 2)
      local score = abs(d - want) / want * 2 + self.thin[node] / d * 1.5 + max(0, d / max(1, crow) - 1.6) * 0.8
        + (ways > 2 and 0.7 or 0) + ((radius[node] or 3) < 3 and 0.5 or 0) + (random and random() or 0.5) * 0.8
      if not best or score < bestScore then best, bestScore = node, score end
    end
  end
  return best
end

-- the end of the longest easy way ahead, for a race without a finish. want: m
function Search:ahead(want)
  onward(self)
  local best, bestScore
  for _, node in ipairs(self.order) do
    local d = self.dist[node]
    if self.deep[node] == d then -- the end of a branch
      local score = min(d, want) / want * 6 - self.wind[node] / max(1, d) * 60 - self.thin[node] / max(1, d) * 2
      if not best or score > bestScore then best, bestScore = node, score end
    end
  end
  return best
end

-- the nodes from the start to a place, and on from there for the run-out. Returns them and the number of the place in the list
function Search:nodes(node)
  onward(self)
  local list, at = {}, node
  while at do
    table.insert(list, 1, at)
    if at == self.n1 then break end
    at = self.prev[at]
  end
  local index, d = #list, self.dist[node]
  local on = self.child[node]
  while on and self.dist[on] < d + RUNOUT + 100 do
    list[#list + 1] = on
    on = self.child[on]
  end
  return list, index
end

---------------------------------------------------------------------------------------------------
-- The route itself
---------------------------------------------------------------------------------------------------

local Route = {}
Route.__index = Route

-- which part of the road is ours when driving from a to b: from, to as a share of half the width, -1 = left edge, 1 = right edge
local function ours(self, a, edge)
  local lanes, forward = edge.lanes, edge.inNode == a
  if edge.oneWay then return -1, 1 end
  if type(lanes) ~= 'string' or lanes == '' then
    if self.side > 0 then return 0, 1 end
    return -1, 0
  end
  local n, lo, hi = #lanes, nil, nil
  for i = 1, n do
    if (lanes:sub(i, i) == '+') == forward then
      local mid = ((2 * i - 1) / n - 1) * (forward and 1 or -1)
      lo, hi = min(lo or 9, mid - 1 / n), max(hi or -9, mid + 1 / n)
    end
  end
  if not lo then return -1, 1 end
  return lo, hi
end

-- The points of the map lie on the middle of the road, which bows out between them. roadnet.newLine cuts its corners to the inside, by
-- more than a metre where the points are far apart, and by 10 m and more at a crossroads: good enough to chase somebody, not to race along
-- the edge. So this puts points in between, on the bow. At a real corner it leaves one of the size that cars can drive there.
local CORNER = 0.7 -- rad
-- How far a point bends the piece beside it: at most so many times the piece on its other side. After a tight bend with points close together comes a straight
-- street of 100 m: without this it went on bending, up to 6 m beside the road, through the front gardens of the houses
local REACH = 2
local function bowed(points, radii)
  local n, out = #points, {points[1]}
  local tx, ty, near = {}, {}, {} -- which way the road goes at every point. false: a corner
  for i = 1, n do
    local a, b, c = points[max(1, i - 1)], points[i], points[min(n, i + 1)]
    local ax, ay, bx, by = b[1] - a[1], b[2] - a[2], c[1] - b[1], c[2] - b[2]
    local la, lb = sqrt(ax * ax + ay * ay), sqrt(bx * bx + by * by)
    near[i] = la > 0.01 and lb > 0.01 and min(la, lb) * REACH or 1e9
    if la > 0.01 and lb > 0.01 then
      if abs(atan2(ax * by - ay * bx, ax * bx + ay * by)) > CORNER then tx[i] = false
      else -- the way of the shorter piece counts more
        local x, y = ax / la * lb + bx / lb * la, ay / la * lb + by / lb * la
        local len = max(0.01, sqrt(x * x + y * y))
        tx[i], ty[i] = x / len, y / len
      end
    else
      local len = max(0.01, la + lb)
      tx[i], ty[i] = (ax + bx) / len, (ay + by) / len
    end
  end
  for i = 1, n - 1 do
    local a, b = points[i], points[i + 1]
    local ex, ey, ez = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local len = sqrt(ex * ex + ey * ey)
    local ux, uy = ex / max(len, 0.01), ey / max(len, 0.01)
    local from, to = 0, 1
    local ax, ay, bx, by = tx[i] or ux, tx[i] and ty[i] or uy, tx[i + 1] or ux, tx[i + 1] and ty[i + 1] or uy
    if tx[i] == false then from = min(0.45, clamp((radii[i] or 3) * 2.2, 7, 14) / max(len, 0.01)) end
    if tx[i + 1] == false then to = 1 - min(0.45, clamp((radii[i + 1] or 3) * 2.2, 7, 14) / max(len, 0.01)) end
    local count = max(1, floor(len * (to - from) / 7 + 0.5))
    local la, lb = min(len, near[i]), min(len, near[i + 1])
    for k = 0, count do
      local t = from + (to - from) * k / count
      if t > 0.001 and t < 0.999 then
        local t2, t3 = t * t, t * t * t
        local h1, h2, h3, h4 = 2 * t3 - 3 * t2 + 1, t3 - 2 * t2 + t, -2 * t3 + 3 * t2, t3 - t2
        out[#out + 1] = {h1 * a[1] + h2 * la * ax + h3 * b[1] + h4 * lb * bx, h1 * a[2] + h2 * la * ay + h3 * b[2] + h4 * lb * by, a[3] + ez * t}
      end
    end
    out[#out + 1] = b
  end
  return out
end

-- nodes: names in driving order. index: which of them is the finish, or nil. from: {x, y, z} where it starts, on the first piece, or nil
function Net:route(nodes, index, from)
  if #nodes < 2 then return end
  local pos, radius = self.positions, self.radius
  local points = {}
  for i, id in ipairs(nodes) do points[i] = {pos[id].x, pos[id].y, pos[id].z or 0} end
  if from then points[1] = {from[1], from[2], from[3]} end
  local radii = {}
  for i, id in ipairs(nodes) do radii[i] = radius[id] or 3 end
  local line = roadnet.newLine(bowed(points, radii))
  local p = line.points
  local r = setmetatable({net = self, line = line, length = line.length, nodes = nodes, nodeS = {}, half = {}, lo = {}, hi = {}, own1 = {}, own2 = {}, q = {}, limit = {}, two = {}, crest = {}, verge1 = {}, verge2 = {}, sweeps = 0}, Route)
  local k = 1
  local function near(k, x, y) -- how far a place is from piece k (squared), and how far along that piece, 0 to 1
    local a, b = points[k], points[k + 1]
    local ex, ey = b[1] - a[1], b[2] - a[2]
    local t = clamp(((x - a[1]) * ex + (y - a[2]) * ey) / max(1e-4, ex * ex + ey * ey), 0, 1)
    return (a[1] + ex * t - x) ^ 2 + (a[2] + ey * t - y) ^ 2, t
  end
  r.nodeS[1] = 0
  for i = 1, #p do
    -- On to the next piece as soon as that one is nearer. Not when this one is over: at a corner of more than 90 degrees it never is, and then all
    -- of the way after it had the width and the limit of the piece before the corner
    local d, t = near(k, p[i][1], p[i][2])
    local on, m = true, nil
    while on do
      on = false
      for ahead = 1, 3 do -- pieces can be shorter than the steps
        if k + ahead < #points then
          local d2, t2 = near(k + ahead, p[i][1], p[i][2])
          if d2 <= d + 1e-6 then m, d, t, on = k + ahead, d2, t2, true break end
        end
      end
      if on then for n = k + 1, m do r.nodeS[n] = (i - 1) * STEP end k = m end
    end
    local n1, n2 = nodes[k], nodes[k + 1]
    local edge = self.graph[n1] and self.graph[n1][n2] or {}
    local r1, r2 = radius[n1] or 3, radius[n2] or 3
    local half = r1 + (r2 - r1) * t
    local a1, a2 = ours(self, n1, edge)
    r.half[i], r.own1[i], r.own2[i], r.two[i] = half, a1 * half, a2 * half, not edge.oneWay
    r.limit[i] = edge.speedLimit or 14
  end
  for i = k + 1, #nodes do r.nodeS[i] = line.length end
  r.goalS = index and (r.nodeS[index] or line.length) or nil
  r:prepare()
  return r
end

-- the room for the racing line, where the road goes over a crest, and how the road is as a whole
function Route:prepare()
  local p, n = self.line.points, #self.line.points
  for i = 1, n do
    local lo, hi = self.own1[i] + 1.15, self.own2[i] - 1.15 -- on its own side, all of it
    lo, hi = max(lo, -self.half[i] + EDGE), min(hi, self.half[i] - EDGE)
    if lo > hi then lo = clamp((lo + hi) * 0.5, -max(0, self.half[i] - EDGE), max(0, self.half[i] - EDGE)) hi = lo end
    self.lo[i], self.hi[i] = lo, hi
    self.q[i] = (lo + hi) * 0.5
  end
  -- one place cannot be much further in than the place 3 m on: the lanes change their number at a node, the car does not jump there
  for i = 2, n do self.q[i] = clamp(self.q[i], self.q[i - 1] - 0.25, self.q[i - 1] + 0.25) end
  local w = 8 -- 24 m to both sides: the heights of the map's points are not exact to the centimetre
  for i = 1, n do
    local a, b = p[max(1, i - w)], p[min(n, i + w)]
    local d = STEP * w
    local bow = i > w and i <= n - w and (2 * p[i][3] - a[3] - b[3]) / (d * d) or 0 -- 1/m, + = a crest
    self.crest[i] = bow > 0.0008 and sqrt(0.85 * 9.81 / bow) or math.huge
  end
end

-- Lays the racing line, a few sweeps at a time: every place moves sideways until the line bends as little as it can. First with places far apart:
-- that finds the long sweep from the outside to the inside and out again, which small steps never get to. The first and the last points stay.
-- After that a second line over the whole width of the road, for where nobody comes: see open(). Returns true when the first one is good
local LEVELS, SOFT, SWEEPS = {8, 4, 2}, 1.6, 60 -- points from one place to the next, 3 m each
local function relax(self, w, sweeps) -- sweeps: counted as those of the finest level. true = done
  local p, q, lo, hi, nx, ny, n = self.line.points, w.q, w.lo, w.hi, self.nx, self.ny, #self.line.points
  while w.level <= #LEVELS and sweeps > 0 do
    local g = LEVELS[w.level]
    local count = floor((n - 1) / g) + 1
    local now = count < 6 and SWEEPS or min(SWEEPS - w.done, max(1, floor(sweeps * g / 2)))
    if count >= 6 then
      for _ = 1, now do
        for k = 3, count - 2 do
          local x, y = 0, 0
          for j = -2, 2 do
            local i, m = 1 + (k + j - 1) * g, j == 0 and 6 or (j == 1 or j == -1) and -4 or 1
            x, y = x + m * (p[i][1] + nx[i] * q[i]), y + m * (p[i][2] + ny[i] * q[i])
          end
          local i = 1 + (k - 1) * g
          q[i] = clamp(q[i] - SOFT * (x * nx[i] + y * ny[i]) / 6, lo[i], hi[i])
        end
      end
      for k = 1, count - 1 do
        local i = 1 + (k - 1) * g
        for j = 1, g - 1 do q[i + j] = clamp(q[i] + (q[i + g] - q[i]) * j / g, lo[i + j], hi[i + j]) end
      end
    end
    w.done, sweeps = w.done + now, sweeps - now * 2 / g
    if w.done >= SWEEPS then w.level, w.done = w.level + 1, 0 end
  end
  return w.level > #LEVELS
end
function Route:polish(sweeps)
  local n = #self.line.points
  if not self.nx then
    local p = self.line.points
    self.nx, self.ny = {}, {}
    for i = 1, n do
      local a, b = p[max(1, i - 2)], p[min(n, i + 2)]
      local ex, ey = b[1] - a[1], b[2] - a[2]
      local len = max(0.01, sqrt(ex * ex + ey * ey))
      self.nx[i], self.ny[i] = ey / len, -ex / len
    end
    self.work = {q = self.q, lo = self.lo, hi = self.hi, level = 1, done = 0}
  end
  if self.sweeps < 90 then
    self.sweeps = self.sweeps + sweeps
    if relax(self, self.work, sweeps) then self.sweeps = max(90, self.sweeps) else self.sweeps = min(89, self.sweeps) end
    return self.sweeps >= 90
  end
  if self.wide == nil then -- the own side is done: now all of the road
    local q, lo, hi = {}, {}, {}
    for i = 1, n do
      local room = max(0, self.half[i] - EDGE)
      lo[i], hi[i], q[i] = min(self.lo[i], -room), max(self.hi[i], room), self.q[i]
    end
    self.wide = {q = q, lo = lo, hi = hi, level = 1, done = 0}
  elseif self.wide and not self.near and relax(self, self.wide, sweeps) then
    self.near, self.part = {}, {}
    for i = 1, n do self.near[i], self.part[i] = self.q[i], 0 end
  end
  return true
end

-- Where the other side of the road is free he takes it: from the line on his own side over to the one over all of the road and back, before
-- somebody comes. Also a bit over the inside edge of a bend where the ground beside it is flat. What is right in front of him stays as it is.
-- list, n: the others as in racePilot.lua. see: s up to where he can see. meet: s of room to somebody who comes towards him
local WALL = 0.35            -- m more to an edge with no flat ground behind it, when he is fast: a bridge wall, a rail, a ditch
M.EASY = 3                  -- m/s2 sideways that going over from one line to the other may take. See open()
local AHEAD, CUT = 90, 1.1 -- points he looks ahead, and m over the edge at most
M.FAST = 38                 -- m/s: from here on the line is evened out as well. Slower than that quick ways round things matter more: evened out everywhere he
-- was wrecked 44 times in 200 starts instead of 28 (37 as it is now), and won 4 % of the time (6 % now)
local away, over, push, held, want = {}, {}, {}, {}, {}
local function soft(t) return t * t * (3 - 2 * t) end
local function hardly(y) return 0.5 - sin(asin(1 - 2 * y) / 3) end -- back from soft()
function Route:open(s, v, list, n, see, meet)
  if not self.near then return end
  local q, near, wide, part, count = self.q, self.near, self.wide.q, self.part, #self.q
  local from = max(2, floor((s + max(7, v * 0.5)) / STEP) + 2)
  local to = min(count, from + AHEAD)
  if from >= to then return end
  local far = 1e6
  local fast = v >= M.FAST
  if fast then see = max(see, self.seenTo or 0) self.seenTo = see end -- what he has seen of the road he knows: a hedge that hides it again does not send him back to his own side
  local even = fast and clamp(floor(v * 0.6 / STEP + 0.5), 4, 12) or 0 -- points to each side it is evened out over
  for i = from, to do away[i] = (i - 1) * STEP > see and 0 or far end
  for k = 1, n do
    local c = list[k]
    local own1, own2 = self:ownAt(c.s)
    local half = self:halfAt(c.s)
    local there = own1 > 0.5 - half and c.l < own1 + c.wide * 0.5 or own2 < half - 0.5 and c.l > own2 - c.wide * 0.5 -- on the other side
    if not c.follows and c.s > s - 5 and (c.v < -1 or c.v < 2 and there) then
      local vc = max(0, -c.v)
      local at = s + (c.s - s) * v / max(1, v + vc) -- here they meet
      local a, b = at - meet * v * 0.8 - 8, at + 8 + vc * 0.4
      if vc < 1 then a, b = c.s - 10 - v * 0.6, c.s + 10 end
      for i = max(from, floor(a / STEP) + 1 - even), min(to, floor(b / STEP) + 2 + even) do away[i] = 0 end
    end
  end
  for i = from + 1, to do away[i] = min(away[i], away[i - 1] + STEP) end
  for i = to - 1, from, -1 do away[i] = min(away[i], away[i + 1] + STEP) end
  -- m from one line to the other. hard: when somebody comes and it has to be quick. ramp: else so long that it is no bend worth lifting for, however far
  -- the lines are apart. It was always the hard one: with more than 2.4 m to go over that was a bend he had to brake for, slower made it shorter, and
  -- he braked again. In the recorded drive a rival of 250 hp/t went 95 km/h that way where the road is good for 230
  local hard, most = max(clamp(v * 1.2, 14, 50), (v - 20) * 2.6), 0
  for i = from, to do most = max(most, abs(wide[i] - near[i])) end
  local ramp = max(hard, v * sqrt(6 * most / M.EASY))
  -- where he stops looking the line is still the old one: without a way over to it there was a kink there, always as far ahead of him, and fast
  -- enough to see that far he braked for it on a straight
  if to < count then for i = to, max(from, to - floor(ramp / STEP) - 1), -1 do away[i] = min(away[i], (hardly(part[to + 1] or 0) + (to + 1 - i) * STEP / ramp) * ramp) end end
  -- How much of the whole road he takes, 0 to 1. One straight piece after the other, begun anew with every look: each joint is a kink, and at 190 km/h he
  -- braked for it, down to 130 and up again. So when he is fast what is right in front of him stays, and further ahead it follows what is wanted now
  local soon, last = hard / STEP, hardly(part[from - 1] or 0)
  if fast then for i = from, to do want[i] = soft(clamp(away[i] / ramp, 0, 1)) end end
  for i = from, to do
    if fast then
      local all, was = 0, part[i] or 0
      for j = -even, even do all = all + want[clamp(i + j, from, to)] end
      part[i] = was + (all / (2 * even + 1) - was) * soft(clamp((i - from) / soon, 0, 1))
    else
      last = clamp(clamp(away[i] / ramp, 0, 1), last - STEP / hard, last + STEP / ramp)
      part[i] = soft(last)
    end
    -- over the edge
    local m, b, c = self.line.points[i], self.line.points[max(1, i - 4)], self.line.points[min(count, i + 4)]
    local ax, ay, bx, by = m[1] - b[1], m[2] - b[2], c[1] - m[1], c[2] - m[2]
    local turn = atan2(ay * bx - ax * by, ax * bx + ay * by) / (4 * STEP) -- + = to the right
    local l = near[i] + (wide[i] - near[i]) * part[i]
    local side = turn > 0 and 1 or -1
    over[i] = abs(turn) > 0.007 and l * side > self.half[i] - EDGE - 0.35 and min(CUT, (side > 0 and self.verge2[i] or self.verge1[i]) or 0) * side or 0
    local out = l > 0 and 1 or -1
    local room = (out > 0 and self.verge2[i] or self.verge1[i]) or 0
    push[i] = 0
    if room < 0 then over[i], push[i] = 0, -out * max(0, l * out - max(0, self.half[i] - EDGE + room - WALL * clamp((v - 18) / 14, 0, 1))) -- a wall inside the edge of the road
    elseif v > 18 and room < 0.4 then
      push[i] = -out * max(0, l * out - max(0, self.half[i] - EDGE - WALL * clamp((v - 18) / 14, 0, 1)))
    end
  end
  -- Away from the edge: a post here and a rail there were each a little bend of their own, 30 m long, and at 190 km/h he braked for every one of them.
  -- The faster he is, the earlier he moves over and the longer he stays there: the most of what is asked for within `reach` points, evened out over as many
  local reach = fast and clamp(floor(v * 0.75 / STEP + 0.5), 5, 18) or 5
  if fast then for i = from, to do
    local lo, hi = 0, 0
    for j = max(from, i - reach), min(to, i + reach) do
      local x = push[j]
      if x < lo then lo = x elseif x > hi then hi = x end
    end
    held[i] = lo + hi
  end end
  local moved = self.moved or {}
  self.moved = moved
  for i = from, to do
    local sum, all, was, side = 0, 0, moved[i] or 0, fast and held or push
    for j = -5, 5 do sum = sum + (over[clamp(i + j, from, to)] or 0) end
    for j = -reach, reach do all = all + side[clamp(i + j, from, to)] end
    sum = sum / 11 + all / (2 * reach + 1)
    if fast then was = was + (sum - was) * soft(clamp((i - from) / soon, 0, 1)) else was = sum * clamp((i - from) / 8, 0, 1) end
    moved[i] = was
    q[i] = near[i] + (wide[i] - near[i]) * part[i] + was
  end
  if not fast then q[from] = (q[from - 1] + q[from + 1]) * 0.5 end
  if self.bent then for i = floor((from - 5) * STEP / 8), floor((to + 5) * STEP / 8) + 1 do self.bent[i] = nil end end -- see racePlan.lua
end
function Route:openAt(s) return self.part and hardly(self.part[clamp(floor(s / STEP) + 1, 1, #self.half)] or 0) or 0 end -- 1 = he has the whole road there

local function pick(list, s, n)
  local f = clamp(s / STEP, 0, n - 1.001)
  local i = floor(f) + 1
  return list[i] + (list[i + 1] - list[i]) * (f - i + 1)
end
function Route:raceAt(s) return pick(self.q, s, #self.q) end       -- where the racing line runs
function Route:halfAt(s) return pick(self.half, s, #self.half) end
function Route:ownAt(s) return pick(self.own1, s, #self.own1), pick(self.own2, s, #self.own2) end
-- m beside the road, left and right, where the ground is known to be flat and empty: races.lua looks there while they drive. 0 = nobody knows, so no
-- What races.lua found from point i to i + 2. A wall inside the edge counts a bit before and after it too.
function Route:learn(i, side, v)
  local t = side < 0 and self.verge1 or self.verge2
  for k = i, i + 1 do t[k] = t[k] and t[k] < 0 and min(t[k], v) or v end
  if v < 0 then for k = max(1, i - 2), i + 3 do t[k] = min(t[k] or 0, v) end end
end
function Route:vergeAt(s)
  local i, a, b = clamp(floor(s / STEP) + 1, 1, #self.half), self.verge1, self.verge2
  return min(a[i] or 0, a[i + 1] or 0), min(b[i] or 0, b[i + 1] or 0)
end
function Route:limitAt(s) return self.limit[clamp(floor(s / STEP) + 1, 1, #self.limit)] end
function Route:twoWay(s) return self.two[clamp(floor(s / STEP) + 1, 1, #self.two)] end

-- x, y, z and direction at s, l metres right of the middle. In front of the start and past the end it goes straight on
function Route:at(s, l)
  local x, y, z, dx, dy = self.line:at(s)
  return x + dy * l, y - dx * l, z, dx, dy
end

-- the same on the racing line, with the direction of that line: as roadnet.cornerSpeed asks for it
function M.raceLine(r, s)
  local x, y, z, dx, dy = r:at(s, r:raceAt(s))
  local ax, ay = r:at(s - 3, r:raceAt(s - 3))
  local bx, by = r:at(s + 3, r:raceAt(s + 3))
  local ex, ey = bx - ax, by - ay
  local len = sqrt(ex * ex + ey * ey)
  if len > 1 then dx, dy = ex / len, ey / len end
  return x, y, z, dx, dy
end

-- where something is: s and l, or nil when it is not near this road. around: about where it was, or nil. reach: how far from there. wide: m beside it that still count
function Route:place(x, y, around, reach, wide)
  local from, to = 0, self.length
  if around then from, to = max(0, around - (reach or 120)), min(self.length, around + (reach or 120)) end
  if from >= to then return end
  local s, l, dx, dy = self.line:place(x, y, from, to, wide)
  if s and abs(l) < (wide or 40) then return s, l, dx, dy end
end

-- the slowest it has to be at s to stay on the ground at the crests ahead
function Route:crestSpeed(s, v)
  local slow = math.huge
  for i = max(1, floor(s / STEP)), min(#self.crest, floor((s + v * v / 9 + 20) / STEP)), 2 do
    local c = self.crest[i]
    if c < 90 then slow = min(slow, sqrt(c * c + 9 * max(0, (i - 1) * STEP - s))) end
  end
  return slow
end

-- How the road is, for choosing a race. to: m, or nil for all of it. Returns {length, bends = degrees per km, straight = m, straightFrom, half, junctions}
function Route:look(to)
  local p, n = self.line.points, min(#self.line.points, floor((to or self.length) / STEP) + 1)
  local turned, run, best, bestFrom, wide = 0, 0, 0, 0, 0
  local W = 7 -- 21 m to both sides
  for i = 1, n do
    wide = wide + self.half[i]
    if i > W and i <= n - W then
      local a, b, c = p[i - W], p[i], p[i + W]
      local ax, ay, bx, by = b[1] - a[1], b[2] - a[2], c[1] - b[1], c[2] - b[2]
      local turn = abs(atan2(ax * by - ay * bx, ax * bx + ay * by))
      turned = turned + turn / W
      if turn < 0.06 and self.half[i] >= 3 then -- a radius of 350 m and more
        run = run + STEP
        if run > best then best, bestFrom = run, i * STEP - run end
      else run = 0 end
    end
  end
  local ways = 0
  for k = 2, #self.nodes - 1 do
    if (self.nodeS[k] or 0) < n * STEP then
      local c = 0
      for _ in pairs(self.net.graph[self.nodes[k]]) do c = c + 1 end
      if c > 2 then ways = ways + 1 end
    end
  end
  local km = max(0.1, n * STEP / 1000)
  return {length = n * STEP, bends = math.deg(turned) / km, straight = best, straightFrom = bestFrom, half = wide / max(1, n), junctions = ways}
end

-- m that are straight and wide from s on
function Route:straightFrom(s)
  local p, n, W = self.line.points, #self.line.points, 7
  local i = max(W + 1, floor(s / STEP) + 1)
  local d = 0
  while i <= n - W do
    local a, b, c = p[i - W], p[i], p[i + W]
    local ax, ay, bx, by = b[1] - a[1], b[2] - a[2], c[1] - b[1], c[2] - b[2]
    if abs(atan2(ax * by - ay * bx, ax * bx + ay * by)) >= 0.075 or self.half[i] < 3 then break end
    i, d = i + 1, d + STEP
  end
  return d
end

-- Places for checkpoints: count of them, evenly spread before the finish. Returns a list of s
function Route:checkpoints(count)
  local out, all = {}, self.goalS or self.length
  for i = 1, count do out[i] = all * i / (count + 1) end
  return out
end

-- A race without a finish needs more road: the same route from a bit behind s on, with new road at its end. want: m ahead of s
function Net:further(r, s, want)
  local nodes, n = r.nodes, #r.nodes
  local a, b = nodes[n - 1], nodes[n]
  local p, q = self.positions[a], self.positions[b]
  if not p or not q then return end
  local first = 1
  while first < n - 1 and (r.nodeS[first + 1] or 0) < s - 60 do first = first + 1 end
  local list, known = {}, {}
  for i = first, n do list[#list + 1] = nodes[i] known[nodes[i]] = true end
  local look = self:search(q.x, q.y, q.x - p.x, q.y - p.y, a, b, max(400, want - (r.length - s)))
  if not look then return end
  for node in pairs(known) do if node ~= b then look.final[node] = true end end
  look:more()
  local last = look:ahead(want)
  if not last or last == b then return end
  local on = look:nodes(last)
  for i = 3, #on do if known[on[i]] then break end list[#list + 1] = on[i] end
  if #list <= n - first + 1 then return end
  return self:route(list)
end

return M
