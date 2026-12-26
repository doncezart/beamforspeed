-- The way of a race on the street: arrows along the smooth line of the race, on the right side of the road, also round the junctions. The game's own go straight from one
-- point of the map to the next, so they swing to and fro in junctions and bends, and they end at the next checkpoint. These go on to the finish.
-- Laid on the road the way the game lays its own, in the same colour. A race keeps the game's way as well, but only for the line on the small map.

local M = {}

local PICTURE = 'art/shapes/arrows/arrow_groundmarkers_1.png' -- comes with the game
local STEP, FIRST, FAR = 3, 6, 150        -- m from one arrow to the next, before the first one, and how far they go
local MORE = 45                           -- m past the checkpoint ahead they always reach, however far away it is seen
local FADE = 40                           -- m at the far end in which they fade away
local floor, ceil, min, max, sqrt = math.floor, math.ceil, math.min, math.max, math.sqrt

M.pool = {}
local track, goal, count, laid = nil, 0, 0, nil
local spots = {}

-- The places of the arrows number k1 to k2 of a route, in P (x, y, z): along the race line, then evened out. In the middle of a junction the line of the map has a
-- corner, and beside it on the inside it even folds back: a car goes round there in a bow, and so do the arrows
local X, Y, Z, X2, Y2 = {}, {}, {}, {}, {}
local ROUNDS, WIDE = 3, 2                 -- how often it is evened out, over so many arrows to each side
function M.places(r, k1, k2, P)
  local more = ROUNDS * WIDE
  local n = k2 - k1 + 1 + 2 * more
  for i = 1, n do
    local s = max(0, min(r.length, (k1 - more + i - 1) * STEP))
    X[i], Y[i], Z[i] = r:at(s, r:raceAt(s))
  end
  local ax, ay, bx, by = X, Y, X2, Y2
  for round = 1, ROUNDS do
    for i = 1 + round * WIDE, n - round * WIDE do
      bx[i] = (ax[i - 2] + 2 * ax[i - 1] + 3 * ax[i] + 2 * ax[i + 1] + ax[i + 2]) / 9
      by[i] = (ay[i - 2] + 2 * ay[i - 1] + 3 * ay[i] + 2 * ay[i + 1] + ay[i + 2]) / 9
    end
    ax, ay, bx, by = bx, by, ax, ay
  end
  for i = 1, k2 - k1 + 1 do
    local p = P[i] or {}
    P[i] = p
    p[1], p[2], p[3] = ax[i + more], ay[i + more], Z[i + more]
  end
  return P
end

local function arrow(i)
  local a = M.pool[i]
  if not a then
    local c = core_groundMarkers and core_groundMarkers.colorSets and core_groundMarkers.colorSets[core_groundMarkers.colorSet or 'blue']
    c = c and c.decals or {0, 0.4, 1}
    a = {texture = PICTURE, position = vec3(), forwardVec = vec3(), color = ColorF(c[1], c[2], c[3], 0), scale = vec3(1.5, 3, 2), fadeStart = FAR + 30, fadeEnd = FAR + 60, s = 0}
    M.pool[i] = a
  end
  return a
end

-- r: the route, to: m along it where it ends. next: m along it to the checkpoint he drives to
function M.show(r, next, to) track, goal, M.next, laid = r, to or r.length, next, nil end
local function theirs(on) -- the game's own arrows on the road: only where ours do not lie, so off the road they lead back to it
  if core_groundMarkers and core_groundMarkers.renderDecals ~= nil then core_groundMarkers.renderDecals = on end
end
function M.hide()
  if track then theirs(true) end
  track, laid, count = nil, nil, 0
end

-- r: the route he is on, or nil. s: how far along it. Lays them again after every metre
function M.update(r, s)
  if not track then return end
  theirs(r ~= track or not s)
  if r ~= track or not s then count, laid = 0, nil return end
  if laid and s >= laid and s - laid < 1 then return end
  laid = s
  local last = min(goal, max(s + FAR, min((M.next or 0) + MORE, s + FAR + MORE)))
  local k1, k2 = ceil((s + FIRST) / STEP), floor(last / STEP) -- always at the same places: they lie still while he drives over them
  count = max(0, k2 - k1 + 1)
  if settings.getValue('showNavigationArrows') and core_groundMarkerArrows then -- the floating ones, for whoever has them on: the game leaves them alone together with those on the road
    local path = core_groundMarkers.routePlanner.path
    if path and path[2] then core_groundMarkerArrows.updateArrows(path, path[1].distToTarget or 0) end
  end
  if count == 0 then return end
  M.places(r, k1, k2 + 1, spots)
  for i = 1, count do
    local p, q, a = spots[i], spots[i + 1], arrow(i)
    local ex, ey, ez = q[1] - p[1], q[2] - p[2], q[3] - p[3]
    local len = max(0.01, sqrt(ex * ex + ey * ey + ez * ez))
    a.s = (k1 + i - 1) * STEP
    a.position:set(p[1], p[2], p[3])
    if len > 0.2 then a.forwardVec:set(ex / len, ey / len, ez / len) end
    a.color.a = max(0, min(1, (a.s - s - 1) / 9, (last - a.s) / FADE + (last >= goal and 1 or 0)))
  end
end

function M.draw() -- every picture
  if track and count > 0 and settings.getValue('showNavigationGroundmarkers') ~= false then Engine.Render.DynamicDecalMgr.addDecals(M.pool, count) end
end

return M
