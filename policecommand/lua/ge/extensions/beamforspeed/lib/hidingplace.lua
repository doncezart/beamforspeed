-- Where an unmarked police car waits for speeders beside a long fast road: in the mouth of a side road, behind a building or trees, and only if
-- there is nothing better on the verge. Plain maths, the questions about the map come in through G:
--   road(x, y, z, dx, dy) -> {on, dist, ...} or nil    is there a road that goes this way? One table, asked again it is another answer
--   ground(x, y, z) -> z       clear(x1, y1, z1, x2, y2, z2) -> true when nothing solid is in between       trees(x, y, z) -> 0..1
-- hidingplace.find(G, spot, random, verge) -> {x, y, z, dx, dy, kind = 'side' | 'cover' | 'verge'} or nil. spot: a place on the edge of the road
-- {x, y, z, dx, dy, width}, d = the way the traffic drives there; right = +1 when the edge is on the right of it

local M = {}

local abs = math.abs

M.TRIES = 3                 -- places along the road that are looked at in one go
M.SPREAD = 90               -- m along the road
M.SIDE = {13, 17}           -- m from the edge into a side road
M.OFF = {4.5, 6.5, 9}       -- m from the edge behind something
M.FLAT = 0.9                -- m the ground may be higher or lower than the road
M.FAR, M.NEAR = 170, 45     -- m up the road: from there he should not be seen, and from here on he has to see

local function level(G, x, y, z) -- flat enough for a car, and room for it
  local h = G.ground(x, y, z)
  if not h or abs(h - z) > M.FLAT then return end
  for k = 0, 3 do
    local dx, dy = k == 0 and 2.2 or k == 1 and -2.2 or 0, k == 2 and 2.2 or k == 3 and -2.2 or 0
    local g = G.ground(x + dx, y + dy, z)
    if not g or abs(g - h) > 0.5 then return end
    if not G.clear(x, y, h + 0.9, x + dx * 1.3, y + dy * 1.3, h + 0.9) then return end
  end
  return h
end

-- 0: he sees nobody. 1: he sees the cars when they are near. 2: and they do not see him from far away
local function view(G, x, y, h, rx, ry, z, dx, dy)
  if not G.clear(x, y, h + 1.2, rx - dx * M.NEAR, ry - dy * M.NEAR, z + 0.9) then return 0 end
  return G.clear(x, y, h + 1, rx - dx * M.FAR, ry - dy * M.FAR, z + 1.2) and 1 or 2
end

function M.find(G, s, random, verge)
  local best, bestScore
  for i = 1, M.TRIES do
    local along = (random() - 0.5) * 2 * M.SPREAD
    local rx, ry = s.x + s.dx * along, s.y + s.dy * along      -- on the edge of the road
    local z = G.ground(rx, ry, s.z) or s.z
    local nx, ny = s.dy * s.right, -s.dx * s.right              -- away from the road
    local function offer(x, y, kind, score, green)
      if bestScore and bestScore >= score then return end
      local h = level(G, x, y, z)
      if not h then return end
      local v = view(G, x, y, h, rx, ry, z, s.dx, s.dy)
      if v == 0 or not G.clear(x, y, h + 0.45, rx, ry, z + 0.45) then return end -- no guard rail between it and the road
      score = score + (v == 2 and 2 or 0)
      if kind == 'cover' and v ~= 2 and green < 0.5 then return end
      if not bestScore or score > bestScore then
        -- the nose to the road and a little towards where they come from
        local hx, hy = -nx * 0.87 - s.dx * 0.5, -ny * 0.87 - s.dy * 0.5
        if kind == 'verge' then hx, hy = s.dx * 0.94 - nx * 0.34, s.dy * 0.94 - ny * 0.34 end -- ready to go
        if kind == 'side' then hx, hy = -nx, -ny end
        best, bestScore = {x = x, y = y, z = h, dx = hx, dy = hy, kind = kind}, score
      end
    end
    for _, d in ipairs(M.SIDE) do
      local x, y = rx + nx * d, ry + ny * d
      local r = G.road(x, y, z, nx, ny)
      if r and r.on then
        offer(x + s.dx * 1.6, y + s.dy * 1.6, 'side', 4) -- not in the middle of it
        break
      end
    end
    local d = M.OFF[1 + math.floor(random() * #M.OFF) % #M.OFF]
    local x, y = rx + nx * d, ry + ny * d
    local r = G.road(x, y, z, s.dx, s.dy)
    if not (r and r.on) then
      local green = G.trees(x, y, z)
      offer(x, y, 'cover', 3 + green, green)
      if verge and i == M.TRIES and not best then offer(rx + nx * 3.2, ry + ny * 3.2, 'verge', 1 + green) end
    end
  end
  return best
end

return M
