-- Builds a "keep going straight" route from BeamNG's road graph. No game calls in here.
-- graph[a][b] = edge {inNode, oneWay, drivability}, positions[a] = {x, y, z}

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, min, max, abs = math.sqrt, math.min, math.max, math.abs

local function flatDir(a, b)
  local x, y = b.x - a.x, b.y - a.y
  local len = sqrt(x * x + y * y)
  if len < 1e-6 then return 0, 0, 0 end
  return x / len, y / len, len
end

local function canDrive(edge, from, minDrivability)
  if edge.oneWay and edge.inNode ~= from then return false end
  return (edge.drivability or 1) >= minDrivability
end

-- At junctions the points of a road often jump a few metres to the side. So where nothing goes on straight at once: the way each road takes
-- over the next 30 m, against the way it came over the last 25 m. Returns the straightest one and how straight it is.
local function onward(graph, positions, nodes, visited, minDrivability)
  local current = nodes[#nodes]
  local here, back = positions[current], nil
  for i = #nodes - 1, 1, -1 do
    back = positions[nodes[i]]
    if (back.x - here.x) ^ 2 + (back.y - here.y) ^ 2 > 625 then break end
  end
  local hx, hy = flatDir(back, here)
  local best, bestDot = nil, -2
  for first, edge in pairs(graph[current] or {}) do
    if not visited[first] and canDrive(edge, current, minDrivability) then
      local before, at = current, first
      for _ = 1, 8 do
        local p, q = positions[at], positions[before]
        if (p.x - here.x) ^ 2 + (p.y - here.y) ^ 2 > 900 then break end
        local ex, ey = flatDir(q, p)
        local nextNode, nextDot
        for n, e in pairs(graph[at]) do
          if n ~= before and n ~= current and not visited[n] and canDrive(e, at, minDrivability) then
            local x, y = flatDir(p, positions[n])
            local dot = x * ex + y * ey
            if not nextDot or dot > nextDot then nextNode, nextDot = n, dot end
          end
        end
        if not nextNode then break end
        before, at = at, nextNode
      end
      local x, y = flatDir(here, positions[at])
      local dot = x * hx + y * hy
      if dot > bestDot then best, bestDot = first, dot end
    end
  end
  return best, bestDot
end

-- the map is not perfect: where one road stops and another point is right there, nobody knows whether it really ends
local function another(graph, positions, visited, x, y)
  for id, p in pairs(positions) do
    if not visited[id] and abs(p.x - x) < 16 and abs(p.y - y) < 16 and graph[id] and next(graph[id]) then return true end
  end
  return false
end

-- What somebody who lives here knows about the road ahead: where it stops going straight on.
local TEE, DEAD, TRACK = 11, 5, 14 -- m/s to be down to: at a T-junction, at the end of the road, where only a small track goes on

-- n1, n2: the road segment to start on. dx, dy: the way to go. radius[node]: half the width of the road, if known.
-- Returns node names, points {x,y,z}, length, and where the road ends: {node = index in the list, speed = m/s, why}, or nil
function M.build(graph, positions, n1, n2, dx, dy, wantedLength, minDrivability, radius)
  minDrivability = minDrivability or 0.25
  local ex, ey = flatDir(positions[n1], positions[n2])
  if ex * dx + ey * dy < 0 then n1, n2 = n2, n1 end
  if not canDrive(graph[n1][n2], n1, 0) then n1, n2 = n2, n1 end -- never against a one-way road

  local nodes, points, length = {n1, n2}, {}, 0
  local visited = {[n1] = true, [n2] = true}
  local hx, hy, len = flatDir(positions[n1], positions[n2])
  length = len
  local ends
  while length < wantedLength do
    local current, bestNode, bestDot = nodes[#nodes], nil, 0.8 -- about 37 degrees at most
    local ways, only, wide = 0, nil, 0
    for nextNode, edge in pairs(graph[current] or {}) do
      if not visited[nextNode] and canDrive(edge, current, minDrivability) then
        ways, only, wide = ways + 1, nextNode, max(wide, radius and radius[nextNode] or 0)
        local x, y = flatDir(positions[current], positions[nextNode])
        local dot = x * hx + y * hy
        if dot > bestDot then bestNode, bestDot = nextNode, dot end
      end
    end
    if not bestNode and ways > 0 then
      local on, dot = onward(graph, positions, nodes, visited, minDrivability)
      if dot > 0.72 then bestNode = on end
    end
    if not bestNode and ways == 1 then -- a sharp corner, but the road does go on
      local x, y = flatDir(positions[current], positions[only])
      if x * hx + y * hy > -0.35 then bestNode = only end
    end
    if not bestNode then
      if ways > 1 or ways == 0 and not another(graph, positions, visited, positions[current].x, positions[current].y) then
        ends = ends or {node = #nodes, speed = ways > 0 and TEE or DEAD, why = ways > 0 and 'junction' or 'end'}
      end
      break
    end
    -- straight on is only a track, the real road turns off here
    if radius and not ends and ways > 1 and (radius[bestNode] or 9) < 0.62 * min(wide, radius[current] or 0) then ends = {node = #nodes, speed = TRACK, why = 'track'} end
    hx, hy, len = flatDir(positions[current], positions[bestNode])
    length = length + len
    visited[bestNode] = true
    nodes[#nodes + 1] = bestNode
  end
  for i, id in ipairs(nodes) do
    local p = positions[id]
    points[i] = {p.x, p.y, p.z}
  end
  return nodes, points, length, ends
end

-- position and direction at a distance along the points; also returns the segment index
function M.at(points, dist)
  for i = 1, #points - 1 do
    local a, b = points[i], points[i + 1]
    local x, y = b[1] - a[1], b[2] - a[2]
    local len = sqrt(x * x + y * y)
    if len > 0.01 then
      if dist <= len or i == #points - 1 then
        local t = dist / len
        return {x = a[1] + x * t, y = a[2] + y * t, z = a[3] + (b[3] - a[3]) * t}, x / len, y / len, i
      end
      dist = dist - len
    end
  end
end

-- how far along the points a position is
function M.progress(points, px, py)
  local best, bestD, sum = 0, math.huge, 0
  for i = 1, #points - 1 do
    local a, b = points[i], points[i + 1]
    local x, y = b[1] - a[1], b[2] - a[2]
    local len = sqrt(x * x + y * y)
    if len > 0.01 then
      x, y = x / len, y / len
      local t = math.max(0, math.min(len, (px - a[1]) * x + (py - a[2]) * y))
      local d = (px - a[1] - x * t) ^ 2 + (py - a[2] - y * t) ^ 2
      if d < bestD then best, bestD = sum + t, d end
      sum = sum + len
    end
  end
  return best, sum
end

return M
