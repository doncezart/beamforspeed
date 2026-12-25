-- Where the garages and, on maps without any, the pumps are: the same places every time, spread over the map.
-- Plain tables only and no game calls, so it can be tested outside BeamNG.

local M = {}

local min, max, sqrt, huge = math.min, math.max, math.sqrt, math.huge

M.GARAGES, M.PUMPS = 9, 4
M.APART = 350             -- m between two places of the same kind, at least
M.REACH = 6               -- m round the marker that count as inside

local function far(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

-- first: the places with the lowest rank (the map's own), then always the one that is farthest from all others.
-- A tie goes to the name, so the order in which the game hands them over does not matter.
function M.spread(list, count, apart)
  local rest, out = {}, {}
  for i, p in ipairs(list) do rest[i] = p end
  table.sort(rest, function(a, b)
    if (a.rank or 9) ~= (b.rank or 9) then return (a.rank or 9) < (b.rank or 9) end
    if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
    return a.x < b.x
  end)
  while #out < count and rest[1] do
    local best, bestAt, bestScore
    for i, p in ipairs(rest) do
      local d = huge
      for _, q in ipairs(out) do d = min(d, far(p, q)) end
      if d >= (apart or M.APART) then
        local score = (d == huge and 1e5 or min(d, 1e5)) - (p.rank or 9) * 1e6
        if not bestScore or score > bestScore then best, bestAt, bestScore = p, i, score end
      end
    end
    if not best then break end
    out[#out + 1] = best
    table.remove(rest, bestAt)
  end
  return out
end

-- Two repair garages (they also have the tuning) for every respray garage, except where the map says what a place is. With a single place it does both.
function M.share(list)
  local repair, spray = 0, 0
  for _, p in ipairs(list) do if p.kind == 'repair' then repair = repair + 1 elseif p.kind == 'spray' then spray = spray + 1 end end
  for _, p in ipairs(list) do
    if not p.kind then
      if repair <= spray * 2 then p.kind, repair = 'repair', repair + 1 else p.kind, spray = 'spray', spray + 1 end
    end
  end
  if #list == 1 then list[1].kind = 'both'
  elseif repair == 0 and list[1] then list[#list].kind = 'repair'
  elseif spray == 0 and list[1] then list[#list].kind = 'spray' end
  return list
end

-- Road points where a car can stand beside the road, from the game's road graph.
-- busy: true = by a main road (pumps), false = away from it (garages). free(x, y, z, dx, dy): the ground there is flat and empty.
function M.besideRoads(graph, positions, radius, busy, free, most)
  local names, out = {}, {}
  for name in pairs(graph) do names[#names + 1] = name end
  table.sort(names)
  local step = max(1, math.floor(#names / 400)) -- big maps have tens of thousands of points
  for i = 1, #names, step do
    local name = names[i]
    local p, wide = positions[name], radius[name] or 0
    local links, other, best = 0, nil, 0
    for to, edge in pairs(graph[name]) do
      links = links + 1
      local drive = type(edge) == 'table' and edge.drivability or 1
      if positions[to] and (not other or tostring(to) < tostring(other)) then other = to end
      best = max(best, drive)
    end
    local fits = busy and wide >= 4 and best >= 0.7 or not busy and wide >= 2.2 and wide < 5.5 and best > 0.2
    if fits and links <= 2 and other then
      local q = positions[other]
      local dx, dy = q.x - p.x, q.y - p.y
      local len = sqrt(dx * dx + dy * dy)
      if len > 3 then
        dx, dy = dx / len, dy / len
        for side = 1, -1, -2 do
          local off = wide + 3.5
          local x, y = p.x + dy * off * side, p.y - dx * off * side
          if free(x, y, p.z, dx, dy) then
            out[#out + 1] = {x = x, y = y, z = p.z, dx = dx, dy = dy, name = tostring(name), rank = 5}
            break
          end
        end
      end
    end
    if #out >= (most or 60) then break end
  end
  return out
end

M.STATION = 60            -- m: pumps this near to each other belong to one gas station

-- One place per gas station, in the middle of its pumps. Each pump: {x, y, z, reach, electric, station = what the map calls it or nil}.
-- Pumps of one station belong together, and so do pumps close to each other: some maps have a station for every pump.
-- The pumps are kept as spots, because filling up works at each of them.
function M.stations(pumps)
  local group, out = {}, {}
  for i = 1, #pumps do group[i] = i end
  local function root(i) while group[i] ~= i do i = group[i] end return i end
  for i, p in ipairs(pumps) do
    for k = 1, i - 1 do
      local q = pumps[k]
      if (p.electric or false) == (q.electric or false) and (p.station ~= nil and p.station == q.station or far(p, q) < M.STATION) then
        local a, b = root(i), root(k)
        group[max(a, b)] = min(a, b)
      end
    end
  end
  local at = {}
  for i, p in ipairs(pumps) do
    local r = root(i)
    local s = at[r]
    if not s then
      s = {x = 0, y = 0, z = 0, kind = 'fuel', electric = p.electric, name = p.station or p.name, spots = {}}
      at[r], out[#out + 1] = s, s
    end
    s.spots[#s.spots + 1] = p
    s.x, s.y, s.z = s.x + p.x, s.y + p.y, s.z + p.z
  end
  for _, s in ipairs(out) do
    local n = #s.spots
    s.x, s.y, s.z, s.reach = s.x / n, s.y / n, s.z / n, 0
    for _, p in ipairs(s.spots) do s.reach = max(s.reach, far(s, p) + p.reach) end
  end
  return out
end

-- how far it is to a place, and to which spot of it. For a gas station the nearest pump counts
function M.to(p, x, y)
  if not p.spots then return sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2), p end
  local best, bestD = p, huge
  for _, q in ipairs(p.spots) do
    local d = (q.x - x) ^ 2 + (q.y - y) ^ 2
    if d < bestD then best, bestD = q, d end
  end
  return sqrt(bestD), best
end

-- the nearest of a kind, and how far it is. fits(place): false = not for this car
function M.nearest(list, kind, x, y, fits)
  local best, bestD = nil, huge
  for _, p in ipairs(list) do
    if (not kind or p.kind == kind or p.kind == 'both' and kind ~= 'fuel') and (not fits or fits(p)) then
      local d = M.to(p, x, y)
      if d < bestD then best, bestD = p, d end
    end
  end
  return best, bestD
end

return M
