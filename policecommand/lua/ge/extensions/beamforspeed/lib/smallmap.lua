-- The way on the small map: the road of the race up to its finish, or else the directions the game has (GPS). The game's own small map draws the
-- directions by itself and asks for more with onMinimapRouteOverride; for others the next piece goes to the display as BeamForSpeedWay, see
-- ui/modules/apps/BeamForSpeedHud/way.js. Twice a second is enough: the map itself turns and moves under it.
local M = {}

local sqrt, abs, max, min, floor = math.sqrt, math.abs, math.max, math.min, math.floor
local EVERY = 0.5   -- s
local AHEAD = 900   -- m of it that are sent: more than any small map shows
local STEP = 8      -- m between two places on the road of a race
local OFF = 0.5     -- m the line may be off the road before it needs another point
local LONGEST = 40  -- places left out in a row, at most

function M.new() return {wait = 0, sent = '', first = 1} end

-- places x, y, ... in a row with only those that matter. list: {{x, y} or vec3}, from, to: which of them
function M.simple(list, from, to, at)
  local out, n = {}, 0
  local function add(p) out[n + 1], out[n + 2], n = floor(p.x * 10 + 0.5) / 10, floor(p.y * 10 + 0.5) / 10, n + 2 end
  if to <= from then return out end
  local i = from
  add(at(list, i))
  while i < to do
    local a, best = at(list, i), i + 1
    for k = i + 2, min(to, i + LONGEST) do
      local b = at(list, k)
      local ex, ey = b.x - a.x, b.y - a.y
      local len = max(0.01, sqrt(ex * ex + ey * ey))
      local fits = true
      for j = i + 1, k - 1 do
        local p = at(list, j)
        if abs((p.x - a.x) * ey - (p.y - a.y) * ex) / len > OFF then fits = false break end
      end
      if not fits then break end
      best = k
    end
    i = best
    add(at(list, i))
  end
  return out
end


local function placed(list, i) return list[i].pos end

-- the whole road of a race as the game's small map wants it, worked out once
local function whole(o, road, stop, make)
  if o.road == road and o.stop == stop then return end
  o.road, o.stop, o.list, o.first = road, stop, {}, 1
  for s = 0, stop, STEP do
    local x, y, z = road:at(s, road:raceAt(s))
    o.list[#o.list + 1] = {pos = make(x, y, z or 0), distToTarget = stop - s}
  end
  local x, y, z = road:at(stop, road:raceAt(stop))
  o.list[#o.list + 1] = {pos = make(x, y, z or 0), distToTarget = 0}
end

-- how far from i on until AHEAD metres are full
local function reach(list, i, at)
  local d, k = 0, i
  while list[k + 1] and d < AHEAD do
    local a, b = at(list, k), at(list, k + 1)
    d, k = d + sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2), k + 1
  end
  return k
end

-- road, s, stop: the road of the race, where he is on it and where it ends (nil = no race). path: the directions of the game. send(points or false)
function M.update(o, dt, road, s, stop, path, make, send)
  o.wait = o.wait - dt
  if o.wait > 0 then return end
  o.wait = EVERY
  local points
  if road and stop then
    whole(o, road, stop, make)
    if s then o.first = max(1, min(#o.list - 1, floor(s / STEP) + 1)) end
    points = M.simple(o.list, o.first, reach(o.list, o.first, placed), placed)
  else
    o.road, o.list, o.stop = nil, nil, nil
    if path and path[2] and path[1].pos then points = M.simple(path, 1, reach(path, 1, placed), placed) end
  end
  local now = points and points[4] and table.concat(points, ',') or ''
  if now ~= o.sent then
    o.sent = now
    send(now ~= '' and points or false)
  end
end

-- the rest of the race for the small map of the game: the same table until he gets on
function M.rest(o)
  if not o.list then return end
  if o.rest and o.restOf == o.list and o.restFrom == o.first then return o.rest end
  local rest = {}
  for i = o.first, #o.list do rest[#rest + 1] = o.list[i] end
  o.rest, o.restOf, o.restFrom = rest, o.list, o.first
  return rest
end


return M
