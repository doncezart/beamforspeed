-- The map's roads as the civilians see them: one piece of road per driving direction, with its lanes.
-- Plain maths and no game calls. graph, positions and radius are those of map.getGraphpath().
-- A piece (edge): a, b = its nodes, len, dx, dy = direction, lanes = metres right of the middle as a share of the half width, the outer
-- lane first, two = traffic comes the other way on it, back = the same road the other way, limit in m/s

local M = {}

local sqrt, abs, min, max, floor, tan, acos = math.sqrt, math.abs, math.min, math.max, math.floor, math.tan, math.acos
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local CELL = 100
local DRIVABLE = 0.55 -- below this it is a dirt track
local NARROW = 1.9    -- m, half the width: no civilian goes down there
local NARROW_ONE = 1.4 -- the same for a one-way road, but only where a road would just end without it: many slip roads are drawn 3 to 3.7 m wide
local GRIP = 3        -- m/s2: how hard civilians take a bend

local Roads = {}
Roads.__index = Roads

-- side: 1 = they drive on the right, -1 = on the left
function M.new(graph, positions, radius, side)
  return setmetatable({graph = graph, positions = positions, radius = radius or {}, side = side or 1, nodes = {}, edges = {}, cells = {},
    stamp = 0, ready = false, thin = {}}, Roads)
end

local function laneShares(lanes, forward, side)
  local out, n = {}, #lanes
  for i = 1, n do
    local mid, way = (2 * i - 1) / n - 1, lanes:sub(i, i)
    if way == '+' and forward then out[#out + 1] = mid elseif way == '-' and not forward then out[#out + 1] = -mid end
  end
  table.sort(out, function(a, b) return a * side > b * side end)
  return out
end

function Roads:node(id)
  local n = self.nodes[id]
  if n then return n end
  local p = self.positions[id]
  if not p then return end
  n = {id = id, x = p.x, y = p.y, z = p.z, r = self.radius[id] or 3, out = {}, ways = 0}
  self.nodes[id] = n
  return n
end

local function key(x, y) return (floor(x / CELL) + 4096) * 8192 + floor(y / CELL) + 4096 end

function Roads:piece(a, b, data, forward)
  -- where two roads were joined in the map, the end of a piece can lie beside its node
  local p, q, rp, rq = data.outPos or a, data.inPos or b, data.outRadius or a.r, data.inRadius or b.r
  if data.inNode == a.id then p, q, rp, rq = data.inPos or a, data.outPos or b, data.inRadius or a.r, data.outRadius or b.r end
  local dx, dy, dz = q.x - p.x, q.y - p.y, q.z - p.z
  local len = sqrt(dx * dx + dy * dy)
  if len < 0.5 then return end
  local lanes = data.lanes
  if type(lanes) ~= 'string' or lanes == '' then lanes = data.oneWay and '+' or (self.side > 0 and '-+' or '+-') end
  local shares = laneShares(lanes, forward, self.side)
  if #shares == 0 then return end
  local limit = data.speedLimit or 14
  local e = {a = a, b = b, x = p.x, y = p.y, z = p.z, ra = rp, rb = rq, len = len, dx = dx / len, dy = dy / len, slope = dz / len, lanes = shares, limit = clamp(limit, 7, 33)}
  self.edges[#self.edges + 1] = e
  a.out[#a.out + 1] = e
  local last
  for i = 0, max(1, floor(len / 40)) do
    local t = i / max(1, floor(len / 40))
    local k = key(p.x + dx * t, p.y + dy * t)
    if k ~= last then
      last = k
      local list = self.cells[k]
      if not list then list = {} self.cells[k] = list end
      list[#list + 1] = e
    end
  end
  return e
end

-- Builds some of it. Call it until it returns true: a big map has many thousand nodes, and all at once would be a hitch.
function Roads:build(count)
  if self.ready then return true end
  local graph = self.graph
  for _ = 1, count or math.huge do
    local id, links = next(graph, self.at)
    if id == nil then
      self:openSlipRoads()
      self:cutDeadEnds()
      self:joinJunctions()
      self:findTraps()
      self.thin = nil
      self.ready, self.at, self.graph = true, nil, nil
      return true
    end
    self.at = id
    for other, data in pairs(links) do
      if data.inNode == id or (data.inNode ~= other and tostring(id) < tostring(other)) then -- each road once
        local ra, rb = self.radius[id] or 3, self.radius[other] or 3
        local wide = min(ra, rb)
        if (data.drivability or 1) >= DRIVABLE and data.type ~= 'private' and wide < NARROW and data.oneWay and wide >= NARROW_ONE then
          for i = 1, 2 do -- maybe needed later, see openSlipRoads()
            local n = i == 1 and id or other
            local list = self.thin[n]
            if not list then list = {} self.thin[n] = list end
            list[#list + 1] = {id, other, data}
          end
        end
        if (data.drivability or 1) >= DRIVABLE and data.type ~= 'private' and wide >= NARROW then
          local a, b = self:node(id), self:node(other)
          if a and b then
            local go = self:piece(a, b, data, true)
            local come = not data.oneWay and self:piece(b, a, data, false) or nil
            if go or come then a.ways, b.ways = a.ways + 1, b.ways + 1 end
            if go and come then go.back, come.back, go.two, come.two = come, go, true, true end
          end
        end
      end
    end
  end
  return false
end

local function endsOf(self) -- where one-way roads end and nobody can go on, and all pieces that lead to each node
  local into, ends = {}, {}
  for _, e in ipairs(self.edges) do
    local list = into[e.b]
    if not list then
      list = {}
      into[e.b] = list
      if #e.b.out == 0 then ends[#ends + 1] = e.b end
    end
    list[#list + 1] = e
  end
  return ends, into
end

-- A road that ends only because what comes next is a narrow slip road: that one is opened, up to the next real road. Whoever came there before
-- stood for good, with a queue behind them (West Coast USA had 28 such places)
function Roads:openSlipRoads()
  local thin = self.thin
  for _, from in ipairs((endsOf(self))) do
    if #from.out == 0 then
      local list, came, at, goal = {from.id}, {[from.id] = false}, 1, nil
      while list[at] and at < 80 and not goal do
        local id = list[at]
        at = at + 1
        for _, t in ipairs(thin[id] or {}) do
          local start, onto = t[3].inNode or t[1], nil
          onto = start == t[1] and t[2] or t[1]
          if start == id and came[onto] == nil and self.positions[onto] then
            came[onto] = t
            list[#list + 1] = onto
            if self.nodes[onto] and #self.nodes[onto].out > 0 then goal = onto break end
          end
        end
      end
      while goal and came[goal] do
        local t = came[goal]
        local back = t[1] == goal and t[2] or t[1]
        local a, b = self:node(back), self:node(goal)
        if self:piece(a, b, t[3], true) then a.ways, b.ways = a.ways + 1, b.ways + 1 end
        goal = back
      end
    end
  end
end

-- What is still a one-way road that leads nowhere: nobody goes in there any more, back to the last place where there is another way
function Roads:cutDeadEnds()
  local ends, into = endsOf(self)
  local cut, all, left = 0, 0, {}
  for _, e in ipairs(self.edges) do all = all + e.len end
  while ends[1] do
    local n = table.remove(ends)
    for _, e in ipairs(into[n] or {}) do
      if not e.dead then
        e.dead, cut = true, cut + e.len
        left[e.a] = (left[e.a] or #e.a.out) - 1
        if left[e.a] == 0 then ends[#ends + 1] = e.a end
      end
    end
  end
  self.cut = cut
  if cut == 0 or cut > all / 3 then -- a map of nothing but one-way roads with an end: better those than none
    for _, e in ipairs(self.edges) do e.dead = nil end
    return
  end
  for _, e in ipairs(self.edges) do
    if e.dead then
      local a = e.a
      for i = #a.out, 1, -1 do if a.out[i] == e then table.remove(a.out, i) end end
      a.ways, e.b.ways = a.ways - 1, e.b.ways - 1
    end
  end
  local function living(list)
    local k = 0
    for i = 1, #list do
      local e = list[i]
      list[i] = nil
      if not e.dead then k = k + 1 list[k] = e end
    end
  end
  living(self.edges)
  for _, list in pairs(self.cells) do living(list) end
end

-- Parts of the map one can drive into but never out of again (West Coast USA: the port). In time the whole town would be in there: whoever has
-- no goal does not go in. e.trap = the piece that leads out of the biggest part of the map (Tarjan, without recursion)
function Roads:findTraps()
  local index, low, part, open, stack, n, parts = {}, {}, {}, {}, {}, 0, 0
  for _, first in ipairs(self.edges) do
    local root = first.a
    if not index[root] then
      n = n + 1
      index[root], low[root], open[root], stack[#stack + 1] = n, n, true, root
      local work, at = {root}, {1}
      while work[1] do
        local k = #work
        local v = work[k]
        local e = v.out[at[k]]
        if e then
          at[k] = at[k] + 1
          local u = e.b
          if not index[u] then
            n = n + 1
            index[u], low[u], open[u], stack[#stack + 1] = n, n, true, u
            work[k + 1], at[k + 1] = u, 1
          elseif open[u] then low[v] = min(low[v], index[u]) end
        else
          work[k], at[k] = nil, nil
          if k > 1 then low[work[k - 1]] = min(low[work[k - 1]], low[v]) end
          if low[v] == index[v] then
            parts = parts + 1
            local u
            repeat
              u = table.remove(stack)
              open[u], part[u] = nil, parts
            until u == v
          end
        end
      end
    end
  end
  local size, big = {}, nil
  for _, e in ipairs(self.edges) do
    local p = part[e.a]
    if p == part[e.b] then
      size[p] = (size[p] or 0) + e.len
      if not big or size[p] > size[big] then big = p end
    end
  end
  self.traps = 0
  for _, e in ipairs(self.edges) do
    if part[e.a] == big and part[e.b] ~= big then e.trap, self.traps = true, self.traps + 1 end
  end
end

-- Big junctions are drawn with several nodes close together. For the right of way they are one place.
function Roads:joinJunctions()
  local function root(n) while n.up do n = n.up end return n end
  for _, n in pairs(self.nodes) do if n.ways >= 3 then n.junction = true end end
  for _, e in ipairs(self.edges) do
    if e.a.junction then -- also with a bend or two between them: nobody can wait on so short a bit of road
      local f, len = e, e.len
      for _ = 1, 6 do
        if f.b.junction or len > 22 or #f.b.out > 2 then break end
        local g = f.b.out[1]
        if g == f.back then g = f.b.out[2] end
        if not g then break end
        f, len = g, len + g.len
      end
      if f.b.junction and len < 22 then
        local p, q = root(e.a), root(f.b)
        if p ~= q then p.up = q end
      end
    end
  end
  for _, n in pairs(self.nodes) do
    if n.junction then
      local r = root(n)
      r.place = r.place or {x = r.x, y = r.y, inside = {}, nodes = {}}
      n.place = r.place
      r.place.nodes[#r.place.nodes + 1] = n
    end
  end
end

-- all pieces of road around a place, into out. They can be a little further away than reach
function Roads:near(x, y, reach, out)
  self.stamp = self.stamp + 1
  local n, stamp = 0, self.stamp
  for cx = floor((x - reach) / CELL), floor((x + reach) / CELL) do
    for cy = floor((y - reach) / CELL), floor((y + reach) / CELL) do
      local list = self.cells[(cx + 4096) * 8192 + cy + 4096]
      if list then
        for i = 1, #list do
          local e = list[i]
          if e.seen ~= stamp then
            e.seen = stamp
            n = n + 1
            out[n] = e
          end
        end
      end
    end
  end
  for i = n + 1, #out do out[i] = nil end
  return n
end

function M.half(e, s) -- half the width of the road there
  return e.ra + (e.rb - e.ra) * clamp(s / e.len, 0, 1)
end

function M.lane(e, s, i) -- metres right of the middle of the road
  local lat = e.lanes[min(i, #e.lanes)] * M.half(e, s)
  if e.two and abs(lat) < 1.3 then lat = lat < 0 and -1.3 or 1.3 end
  return lat
end

function M.point(e, s, lat)
  return e.x + e.dx * s + e.dy * lat, e.y + e.dy * s - e.dx * lat, e.z + e.slope * s
end

-- metres along the piece and metres to the right of its middle
function M.project(e, x, y)
  local rx, ry = x - e.x, y - e.y
  return rx * e.dx + ry * e.dy, rx * e.dy - ry * e.dx
end

-- Where along all roads a random metre lies. Long roads get more. from, count: only this list of pieces, or all of them
function M.sums(list, count, out)
  local sum = 0
  for i = 1, count do
    sum = sum + list[i].len
    out[i] = sum
  end
  for i = count + 1, #out do out[i] = nil end
  return sum
end
function M.pick(list, sums, count, at) -- at = 0 to 1. Returns the piece and how far along it
  if count == 0 then return end
  local want, lo, hi = at * sums[count], 1, count
  while lo < hi do
    local mid = floor((lo + hi) / 2)
    if sums[mid] < want then lo = mid + 1 else hi = mid end
  end
  return list[lo], clamp(want - (sums[lo] - list[lo].len), 0, list[lo].len)
end

local scratch = {}
-- the nearest road, however far beside it and whichever way it goes. dx, dy: of two directions the one that fits better (optional)
function Roads:nearest(x, y, z, reach, dx, dy)
  local best, bestS, bestLat, bestD
  for i = 1, self:near(x, y, reach, scratch) do
    local e = scratch[i]
    local s, lat = M.project(e, x, y)
    local along = max(0, -s, s - e.len)
    s = clamp(s, 0, e.len)
    local d = sqrt(along * along + max(0, abs(lat) - M.half(e, s)) ^ 2)
    if abs(e.z + e.slope * s - z) > 6 then d = d + 20 end
    if dx then d = d + (1 - (e.dx * dx + e.dy * dy)) * 0.5 elseif lat * self.side < 0 and e.back then d = d + 0.2 end
    if d < reach and (not bestD or d < bestD) then best, bestS, bestLat, bestD = e, s, lat, d end
  end
  return best, bestS, bestLat, bestD
end

-- the piece of road somebody is on who drives in this direction, how far along it and how far right of its middle
function Roads:closest(x, y, z, hx, hy, reach)
  local best, bestS, bestLat, bestD
  for i = 1, self:near(x, y, 30, scratch) do
    local e = scratch[i]
    local along = e.dx * hx + e.dy * hy
    if along > 0.3 then
      local s, lat = M.project(e, x, y)
      if s > -4 and s < e.len + 4 and abs(e.z + e.slope * s - z) < 5 then
        local d = max(0, abs(lat) - M.half(e, s)) + (1 - along) * 4 + max(0, -s, s - e.len)
        if d < (reach or 3) and (not bestD or d < bestD) then best, bestS, bestLat, bestD = e, clamp(s, 0, e.len), lat, d end
      end
    end
  end
  return best, bestS, bestLat
end

-- the corner between two pieces: how far from the node the bend begins, and how fast it can be taken
local TURN = {cut = 0, speed = 3} -- round at the end of the road
local function corner(e, f)
  if f == e.back then return TURN end
  local c = e.corners
  if not c then c = {} e.corners = c end
  local k = c[f]
  if not k then
    local angle = acos(clamp(e.dx * f.dx + e.dy * f.dy, -1, 1))
    k = {cut = 0, speed = math.huge}
    if angle > 0.02 then
      local t = tan(min(angle, 2.6) / 2)
      k.cut = min(max(9 * t, 3), e.len * 0.45, f.len * 0.45)
      k.speed = max(3.5, sqrt(GRIP * k.cut / t))
    end
    c[f] = k
  end
  return k
end
M.corner = corner

local function bend(e, f, cut, t, lat)
  local x0, y0, z0 = M.point(e, e.len - cut, lat)
  local x2, y2, z2 = M.point(f, cut, lat)
  local mx, my = (x0 + x2) * 0.5, (y0 + y2) * 0.5 -- the middle point of the curve: where the two lines meet
  local cross = e.dx * f.dy - e.dy * f.dx
  if abs(cross) > 0.05 then
    local u = ((x2 - x0) * f.dy - (y2 - y0) * f.dx) / cross
    if u > 0 and u < cut * 4 then mx, my = x0 + e.dx * u, y0 + e.dy * u end
  end
  local r = 1 - t
  local hx, hy = r * (mx - x0) + t * (x2 - mx), r * (my - y0) + t * (y2 - my)
  local len = sqrt(hx * hx + hy * hy)
  if len < 1e-4 then hx, hy, len = e.dx, e.dy, 1 end
  return r * r * x0 + 2 * r * t * mx + t * t * x2, r * r * y0 + 2 * r * t * my + t * t * y2, z0 + (z2 - z0) * t, hx / len, hy / len
end

-- Round at a dead end: half a circle from the own lane into the other one. t = 0 to 1
local function around(e, lat, cut, t)
  local r, w = max(1.3, abs(lat)), math.pi * t
  local x, y, z = M.point(e, e.len - cut + r * math.sin(w), lat * math.cos(w))
  local fwd, right = r * math.cos(w), -lat * math.sin(w)
  local hx, hy = e.dx * fwd + e.dy * right, e.dy * fwd - e.dx * right
  local len = sqrt(hx * hx + hy * hy)
  if len < 1e-4 then return x, y, z, e.dx, e.dy end
  return x, y, z, hx / len, hy / len
end
local function turnLength(e, lat) return min(1.57 * max(1.3, abs(lat)), e.len * 0.45) end

-- place and direction on the way of somebody at s on e, coming from before and going on to after (both may be nil)
function M.pose(before, e, after, s, lat)
  if after and after == e.back then
    local cut = turnLength(e, lat)
    if s > e.len - cut then return around(e, lat, cut, min(1, (s - e.len + cut) / (2 * cut))) end
  elseif after then
    local cut = corner(e, after).cut
    if cut > 0 and s > e.len - cut then return bend(e, after, cut, min(1, (s - e.len + cut) / (2 * cut)), lat) end
  end
  if before and before == e.back then
    local cut = turnLength(e, lat)
    if s < cut then return around(before, lat, cut, max(0, (s + cut) / (2 * cut))) end
  elseif before then
    local cut = corner(before, e).cut
    if cut > 0 and s < cut then return bend(before, e, cut, max(0, (s + cut) / (2 * cut)), lat) end
  end
  local x, y, z = M.point(e, s, lat)
  return x, y, z, e.dx, e.dy
end

-- where to go at the end of a piece. Mostly straight on, never back, and dead ends only when there is nothing else
function M.onward(e, random)
  local best, bestW
  local out = e.b.out
  for i = 1, #out do
    local f = out[i]
    if f ~= e.back then
      local along = e.dx * f.dx + e.dy * f.dy
      if along > -0.75 then
        local w = (0.3 + max(0, along) * 1.4) * (0.4 + random()) * (0.5 + f.limit / 30)
        if #f.b.out == 0 or #f.b.out == 1 and f.b.out[1] == f.back then w = w * 0.05 end
        if f.trap then w = w * 1e-6 end
        if not bestW or w > bestW then best, bestW = f, w end
      end
    end
  end
  return best or e.back -- the end of the road: round and back
end

return M
