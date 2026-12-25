-- Quiet places where the police give up sooner, on the map only while they search: dead ends, dirt tracks, under trees or a roof.
-- Never where the player was seen last, that is where they look. Plain maths, no game calls: graph, positions, radius are those of
-- map.getGraphpath(), everything else comes in through `o`.

local M = {}

local sqrt, min, max, floor = math.sqrt, math.min, math.max, math.floor

M.RADIUS = 28              -- m
M.FACTOR = 2.5             -- how much faster they give up while the player is in one
M.NEAR, M.FAR = 250, 1300  -- m from the player, as the crow flies
M.SEEN = 350               -- m at least from the place where they saw the player last
M.POLICE = 220             -- m at least from every police car when it appears
M.APART = 350              -- m between two of them
M.MOST = 4
M.WAIT = 4                 -- s without anybody seeing the player until they appear
local TRIES = 14           -- places looked at closely (trees, roof, the way there) per step

-- o: random() 0..1, cover(x, y, z) -> 0..1 hidden from above, way(x, y, z) -> m to drive or nil when there is no way
function M.new(o) return {o = o, list = {}, places = {}, on = false, since = 0} end

-- how quiet a node of the road map is. 0: no hideout. Only roads a car can use
function M.score(links, r)
  local ways, best, rough = 0, 0, 1
  for _, data in pairs(links) do
    local d = data.drivability or 1
    if d < 0.12 then return 0 end
    ways, best, rough = ways + 1, max(best, data.speedLimit or 0), min(rough, d)
  end
  if ways == 0 or best > 20 then return 0 end -- not beside a fast road
  local s = (ways == 1 and 3 or 0) + (rough < 0.6 and 2 or 0) + ((r or 3) < 2.6 and 1 or 0)
  return s >= 2 and s or 0
end

-- reads the road map in pieces, so that a big one is no hitch. True when it is done
function M.read(h, graph, positions, radius, count)
  if h.ready then return true end
  for _ = 1, count or math.huge do
    local id, links = next(graph, h.at)
    if id == nil then h.ready, h.at = true, nil return true end
    h.at = id
    local p = positions[id]
    local s = p and M.score(links, radius and radius[id]) or 0
    if s > 0 then h.places[#h.places + 1] = {x = p.x, y = p.y, z = p.z, s = s} end
  end
  return false
end

local function far(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local function free(h, p, me, seen, cops)
  local d = far(p, me)
  if d < M.NEAR or d > M.FAR or seen and far(p, seen) < M.SEEN then return false end
  for i = 1, #h.list do if far(p, h.list[i]) < M.APART then return false end end
  for i = 1, #cops do if far(p, cops[i]) < M.POLICE then return false end end
  return true
end

-- one more, or nothing when there is no good place this time
local function add(h, me, seen, cops)
  local o, sum, fits = h.o, 0, {}
  for i = 1, #h.places do
    local p = h.places[i]
    if free(h, p, me, seen, cops) then sum = sum + p.s fits[#fits + 1] = p end
  end
  local best, bestScore
  for _ = 1, min(TRIES, #fits) do
    local at, p = o.random() * sum, nil
    for i = 1, #fits do at = at - fits[i].s if at <= 0 then p = fits[i] break end end
    p = p or fits[#fits]
    if p.cover == nil then p.cover = o.cover and o.cover(p.x, p.y, p.z) or 0 end
    local score = p.s + 4 * p.cover + 3 * o.random() -- luck counts as much as the place, or it would always be the same ones
    if not best or score > bestScore then best, bestScore = p, score end
  end
  if not best then return end
  if o.way and not o.way(best.x, best.y, best.z) then
    best.s = 0 -- nobody can drive there: never again
    for i = #h.places, 1, -1 do if h.places[i] == best then table.remove(h.places, i) end end
    return
  end
  h.list[#h.list + 1] = {kind = 'hideout', x = best.x, y = best.y, z = best.z, r = M.RADIUS, inside = false}
end

local function clear(h) for i = #h.list, 1, -1 do h.list[i] = nil end h.on, h.inside, h.want, h.tries = false, false, nil, nil end
M.clear = clear

-- searching: a chase, and nobody sees the player. seen: {x, y} the last place they know of, or nil. Returns how much faster they give up
function M.update(h, me, searching, seen, cops, dt)
  if not searching then
    if h.on then clear(h) end
    h.since = 0
    return 1
  end
  h.since = h.since + dt
  if not h.ready or h.since < M.WAIT then return 1 end
  if not h.on then h.on, h.want, h.tries = true, 2 + floor(h.o.random() * (M.MOST - 1)), 0 end
  if #h.list < h.want and h.tries < 12 then h.tries = h.tries + 1 add(h, me, seen, cops) end -- one per step
  h.inside = false
  for i = 1, #h.list do
    local p = h.list[i]
    p.inside = far(p, me) <= p.r and math.abs((me.z or p.z) - p.z) < 12
    if p.inside then h.inside = true end
  end
  return h.inside and M.FACTOR or 1
end

return M
