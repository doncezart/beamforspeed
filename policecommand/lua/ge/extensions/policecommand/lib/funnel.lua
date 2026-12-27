-- The funnel: close the side roads, so that the suspect can only go where the trap is.
-- Plain maths and no game calls, so it can be tested outside BeamNG.
-- graph[a][b] = edge {inNode, oneWay, drivability}, positions[a] = {x, y, z}
--
-- opts: free(x, y, z), seen(x, y, z), cars = gates at most (2), offroader = the suspect also takes tracks,
--       seconds = time needed to set it up (14), extend = also look past the end of the given nodes: around sharp bends,
--       where "straight on" ends. The trap may then be beyond the caller's own road points; plan.nodes has the whole way

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, abs, min, max, huge = math.sqrt, math.abs, math.min, math.max, math.huge

local NEAR, FAR = 350, 800   -- m to the trap
local TRACK = 0.25           -- roads worse than this are tracks
local STUB = 25              -- m, a dead end shorter than this leads nowhere
local RING = 130             -- m, a one-way circle up to this long is a roundabout
local GATE_FROM, GATE_TO = 10, 24 -- m from the junction. 8-14 at a square corner, further up a road that leaves at a flat angle
local CLEAR = 7.5            -- m between a gate and the middle of the main road
local WORK = 500             -- road nodes looked at in one call at most

local work = 0 -- what is left of it

local function gap(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
local function dir(a, b)
  local x, y = b.x - a.x, b.y - a.y
  local len = max(0.01, sqrt(x * x + y * y))
  return x / len, y / len, len
end

-- the road ahead as given, then on along the most natural way until it is long enough
local function wayOn(graph, pos, nodes, x, y, length, least)
  local path, used = {}, {}
  for i, n in ipairs(nodes) do
    if not pos[n] then break end
    path[i], used[n] = n, true
  end
  if not path[2] then return end
  local d, start, nearest = {0}, 0, huge -- metres along it, first from its beginning, then from the suspect
  for i = 2, #path do
    local a, b = pos[path[i - 1]], pos[path[i]]
    local ex, ey, len = dir(a, b)
    local t = max(0, min(len, (x - a.x) * ex + (y - a.y) * ey))
    local off = (x - a.x - ex * t) ^ 2 + (y - a.y - ey * t) ^ 2
    if off < nearest then nearest, start = off, d[i - 1] + t end
    d[i] = d[i - 1] + len
  end
  for i = 1, #d do d[i] = d[i] - start end
  while d[#path] < length and work > 0 do
    work = work - 1
    local here = path[#path]
    local hx, hy = dir(pos[path[#path - 1]], pos[here])
    local best, bestDot, ways = nil, -1, 0
    for other, edge in pairs(graph[here] or {}) do
      if not used[other] and pos[other] and (edge.drivability or 1) >= least and not (edge.oneWay and edge.inNode ~= here) then
        local ox, oy = dir(pos[here], pos[other])
        local dot = hx * ox + hy * oy
        ways = ways + 1
        if dot > bestDot then best, bestDot = other, dot end
      end
    end
    if not best or ways > 1 and bestDot < 0.8 then break end -- a real choice: nobody knows where it goes from here
    path[#path + 1], used[best] = best, true
    d[#path] = d[#path - 1] + gap(pos[here], pos[best])
  end
  return path, d
end

-- does the one-way road a -> b come back to a within a short circle?
local function ring(graph, pos, a, b)
  local list, dist, i = {b}, {[b] = gap(pos[a], pos[b])}, 1
  while list[i] and i <= 40 and work > 0 do
    local n = list[i]
    i, work = i + 1, work - 1
    for other, edge in pairs(graph[n] or {}) do
      if edge.oneWay and edge.inNode == n and pos[other] then
        local to = dist[n] + gap(pos[n], pos[other])
        if to <= RING then
          if other == a then return true end
          if not dist[other] then list[#list + 1], dist[other] = other, to end
        end
      end
    end
  end
  return false
end

function M.ring(graph, pos, a, b) work = 200 return ring(graph, pos, a, b) end

-- What is behind a side road? at[n] = place of node n on the path.
-- Returns 'stub' (nothing), 'loop' and the furthest place where it comes back to our road, or nil: it leads away
local function behind(graph, pos, at, from, side, least)
  local list, seen, length, last, i = {side}, {[side] = true}, gap(pos[from], pos[side]), nil, 1
  while list[i] do
    local n = list[i]
    i, work = i + 1, work - 1
    if i > 26 or work <= 0 then return end
    for other, edge in pairs(graph[n] or {}) do
      if pos[other] and (edge.drivability or 1) >= least and not (n == side and other == from) then
        if at[other] then
          if at[other] < 2 then return end -- back to where the suspect came from
          last = max(last or 0, at[other])
        elseif not seen[other] then
          seen[other] = true
          length = length + gap(pos[n], pos[other])
          if length > 400 then return end
          list[#list + 1] = other
        end
      end
    end
  end
  if last then return 'loop', last end
  if length < STUB then return 'stub' end
end

-- a parked car across the mouth of the side road from -> side
local function gate(graph, pos, before, from, after, side, least, free, seen)
  local p = pos[from]
  local mx, my = dir(before or p, after or p)
  local a, b, start = from, side, 0
  local tries = 0
  for t = GATE_FROM, GATE_TO, 2 do
    local q, r = pos[a], pos[b]
    local sx, sy, len = dir(q, r)
    while t > start + len do -- the next bit of the side road, unless it splits up here
      local on, ways = nil, 0
      for other, edge in pairs(graph[b] or {}) do
        if other ~= a and pos[other] and (edge.drivability or 1) >= least then on, ways = other, ways + 1 end
      end
      if ways ~= 1 or on == from then return end
      a, b, start = b, on, start + len
      q, r = pos[a], pos[b]
      sx, sy, len = dir(q, r)
    end
    local f = (t - start) / len
    local x, y, z = q.x + (r.x - q.x) * f, q.y + (r.y - q.y) * f, q.z + (r.z - q.z) * f
    local clear = huge -- distance to the main road, both ways from the junction
    for k = 1, 2 do
      local o = k == 1 and before or after
      if o then
        local ox, oy, ol = dir(p, o)
        local along = max(0, min(max(ol, 40), (x - p.x) * ox + (y - p.y) * oy))
        clear = min(clear, sqrt((x - p.x - ox * along) ^ 2 + (y - p.y - oy * along) ^ 2))
      end
    end
    if clear >= CLEAR then
      tries = tries + 1
      if (not free or free(x, y, z)) and not (seen and seen(x, y, z)) then
        local dx, dy = -sy, sx -- across, nose the way the suspect drives, so that it can join in afterwards
        if dx * mx + dy * my < 0 then dx, dy = -dx, -dy end
        return {x = x, y = y, z = z, dx = dx, dy = dy, node = from}
      end
      if tries >= 3 then return end
    end
  end
end

function M.plan(graph, positions, nodes, x, y, speed, opts)
  if not graph or not positions or not nodes or not nodes[2] then return end
  opts = opts or {}
  work = WORK
  local pos, least = positions, opts.offroader and 0.05 or TRACK
  local cars = opts.cars or 2
  local from = max(NEAR, speed * (opts.seconds or 14))
  local to = min(1000, max(FAR, from + 150))
  local path, d = wayOn(graph, pos, nodes, x, y, opts.extend and to + 30 or 0, least)
  if not path or d[#path] < from + 15 then return end
  local n, at = #path, {}
  for i, node in ipairs(path) do at[node] = i end

  -- every side road on the way
  local sides, last, soon = {}, d[n] - 15, max(80, speed * 4)
  for i = 2, n - 1 do
    if d[i] > to then break end
    if d[i] > 0 then
      local here = path[i]
      local ways = 0
      for _ in pairs(graph[here] or {}) do ways = ways + 1 end
      if ways > 2 then
        local on = graph[here][path[i + 1]]
        if on and on.oneWay and ring(graph, pos, here, path[i + 1]) then -- a roundabout has too many ways out: stay in front of it
          last = min(last, d[i] - 30)
          break
        end
        for other, edge in pairs(graph[here]) do
          if other ~= path[i - 1] and other ~= path[i + 1] and pos[other] and (edge.drivability or 1) >= least then
            local kind, back = behind(graph, pos, at, here, other, least)
            if kind ~= 'stub' then
              sides[#sides + 1] = {i = i, d = d[i], side = other, back = kind == 'loop' and back or huge, against = edge.oneWay and edge.inNode ~= here}
            end
          end
        end
      end
    end
    if work <= 0 then last = min(last, d[i]) break end -- nothing is known beyond here
  end

  -- the cheapest place for the trap
  local function place(m)
    local i = 1
    while i < n - 1 and d[i + 1] < m do i = i + 1 end
    local a, b = pos[path[i]], pos[path[i + 1]]
    local dx, dy, len = dir(a, b)
    local f = (m - d[i]) / len
    return a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f, dx, dy, i
  end
  local function close(s) -- the gate of a side road, worked out once
    if s.gate == nil then
      s.gate = gate(graph, pos, pos[path[s.i - 1]], path[s.i], pos[path[s.i + 1]], s.side, least, opts.free, opts.seen) or false
    end
    return s.gate
  end
  local best, bestCost
  for m = from, min(to, last), 25 do
    local px, py, pz, dx, dy, i = place(m)
    local ok, cost, count = true, (m - from) / 300, 0
    for back = 20, 80, 20 do -- it needs a straight run-up
      local _, _, _, bx, by = place(m - back)
      if bx * dx + by * dy < 0.96 then ok = false break end
    end
    if ok then
      for _, s in ipairs(sides) do
        if abs(s.d - m) < 22 then ok = false break end -- not in a junction
        if s.d < m and s.back > i then
          if s.d < soon then cost = cost + (s.against and 0.2 or 0.6) -- too near to close in time
          elseif s.against then cost = cost + 0.3 -- against the traffic: closed only if there is a car to spare
          else count = count + 1 end
        end
      end
      cost = cost + count
    end
    if ok and count <= cars and (not best or cost < bestCost) and (not opts.free or opts.free(px, py, pz)) and not (opts.seen and opts.seen(px, py, pz)) then
      local gates = {}
      for pass = 1, 2 do
        for _, s in ipairs(sides) do
          if ok and s.d >= soon and s.d < m and s.back > i and (pass == 2) == (s.against or false) and #gates < cars then
            local g = close(s)
            if g then
              local double = false -- two edges into the same road
              for _, other in ipairs(gates) do if gap(other, g) < 6 then double = true end end
              g.d = s.d
              if not double then gates[#gates + 1] = g end
            elseif pass == 1 then ok = false end
          end
        end
      end
      if ok then
        table.sort(gates, function(a, b) return a.d < b.d end)
        best, bestCost = {trap = {x = px, y = py, z = pz, dx = dx, dy = dy, d = m}, gates = gates}, cost
      end
    end
  end
  if best then best.cost, best.nodes = bestCost, path end
  return best
end

return M
