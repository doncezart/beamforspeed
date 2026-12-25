-- Spike strips and roadblocks in the way: where the free passage is, how fast to come up to it, which lines nobody may cross.
-- A hazard (see desk:hazards()): kind 'strip' or 'car', x, y, z (middle), dx, dy (along the road, the way the suspect comes),
-- half (half its extent across the road), openGap, openWidth (free road next to a strip once no car guards it, from the map), gap (metres to the right of the middle where the free passage is, or nil), width (of it), seat.
-- lane, laneWidth, opens: a roadblock that is going to back up: the lane it leaves (like gap and width), and in how many seconds.
-- Plain maths and no game calls, so it can be tested outside BeamNG.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local REACH = 230   -- m, further away than this it does not matter yet
local SURE = 2.6    -- m, a lane at least this wide is one they can count on
local BESIDE = 1.7  -- m next to a strip where a car waits when there is no way past

-- Where the hazards lie along a path. list: reused, one entry per hazard: s, l (middle), gapL (free passage), waitL (where to stand
-- when there is none), half, width. project(x, y) returns metres along the path and to the right of it, and the path's direction there
function M.place(list, hazards, x, y, project)
  local n = 0
  for _, h in ipairs(hazards or {}) do
    if (h.x - x) ^ 2 + (h.y - y) ^ 2 < REACH * REACH then
      local s, l, dx, dy = project(h.x, h.y)
      -- on this road, and not on one that crosses it
      if s and abs(l) < h.half + abs(h.gap or 0) + 5 and abs(h.dx * dx + h.dy * dy) > 0.7 then
        n = n + 1
        local p = list[n] or {}
        list[n] = p
        local way = h.dx * dx + h.dy * dy < 0 and -1 or 1 -- seen from the other side left is right
        p.h, p.s, p.l, p.half, p.width, p.way, p.kind, p.seat = h, s, l, h.half, h.width or 0, way, h.kind, h.seat
        p.gapL = h.gap and l + way * h.gap or nil
        p.opens = nil
        if h.lane then p.gapL, p.width, p.opens = l + way * h.lane, h.laneWidth, h.opens end
        p.gate = h.lane and h.laneWidth >= SURE or nil -- agreed and wide enough: no reason to drop back for it, see Team:lookAhead. approach() does the timing
        p.waitL = nil
      end
    end
  end
  for i = n + 1, #list do list[i] = nil end
  for _, p in ipairs(list) do -- wait on the side where the police car stands: the strip has to stay open for the suspect
    if p.kind == 'strip' then
      local side, guarded = 0, false
      for _, q in ipairs(list) do if q.kind == 'car' and abs(q.s - p.s) < 25 then guarded = true; side = q.l > p.l and 1 or -1 end end
      if side == 0 then side = p.gapL and (p.gapL > p.l and 1 or -1) or p.l > 0 and -1 or 1 end
      p.waitL = p.l + side * (p.half + BESIDE)
      -- nobody guards it any more (its car has cleared off): the road next to it is simply free
      if not p.gapL and not guarded and p.h.openGap then
        p.gapL, p.width = p.l + p.way * p.h.openGap, p.h.openWidth
        p.waitL = p.gapL
      end
    else p.waitL = p.l end
  end
  return list
end

-- the next one on the path in front of a car whose middle is at s; one it is just passing still counts
function M.next(list, s, length, seat)
  local best
  for _, p in ipairs(list) do
    if p.s > s - length * 0.5 - 1.5 and p.s < s + 190 and not (seat and p.kind == 'car' and p.seat == seat) and (not best or p.s < best.s) then best = p end
  end
  return best
end

-- The line through a lane that a roadblock leaves: straight on where the suspect went, if that is inside it
function M.through(p, width)
  local spare = max(0, (p.width - width) * 0.5 - 0.6)
  return clamp(0, p.gapL - spare, p.gapL + spare)
end

-- A roadblock's lane runs straight along the road, whatever the suspect did there: it may have gone round the other side, over the grass.
-- Where x, y is, seen from that lane: metres past the roadblock (minus = still in front of it), metres right of the middle of the lane
local SIDEWAYS = 3  -- m/s, how fast a car moves over to that lane
local STRAIGHT = 45 -- m in front of it the cars leave the suspect's line for the lane
function M.axis(p, x, y)
  local h = p.h
  if not p.opens or not h or not h.lane then return end
  local rx, ry = x - h.x, y - h.y
  return (rx * h.dx + ry * h.dy) * p.way, (rx * h.dy - ry * h.dx - h.lane) * p.way
end

-- moves a point of the path (and its direction) over to the lane
function M.straight(p, x, y, z, dx, dy)
  local along, off = M.axis(p, x, y)
  if not along then return x, y, z, dx, dy end
  local w = along < 0 and clamp((STRAIGHT + along) / 15, 0, 1) or clamp((14 - along) / 8, 0, 1)
  if w == 0 or abs(off) > 20 then return x, y, z, dx, dy end
  local hx, hy = p.h.dx * p.way, p.h.dy * p.way
  x, y = x - hy * off * w, y + hx * off * w
  if dx then dx, dy = dx + (hx - dx) * w, dy + (hy - dy) * w end
  return x, y, z, dx, dy
end

function M.fits(p, width) return p.gapL ~= nil and p.width >= width + 0.3 end

-- For one car on its way to a hazard: the line to take (metres right of the path, nil = no matter yet) and the top speed.
function M.approach(p, s, l, speed, length, width, grip)
  local d = p.s - s - length * 0.5
  local pull = 2 * (p.opens and 6 or 4.2) * clamp(grip, 0.2, 1)
  local near = clamp(speed * (p.opens and 3 or 2.4) + 14, 24, p.opens and 170 or 110)
  if M.fits(p, width) then
    local spare = (p.width - width) * 0.5
    local through = p.opens and clamp(14 + 60 * (spare - 0.2), 8, 75) or clamp(5 + 3.5 * (spare - 0.15), 6, 16)
    local top = sqrt(through * through + pull * max(0, d - 4))
    local off = abs(l - p.gapL) - (p.opens and max(0, spare - 0.3) or spare)
    if off > 0 and d > -1 then -- not lined up yet. In front of a roadblock's lane it is enough to be there in time
      local safe = sqrt(pull * max(0, d - 7)) + 2
      top = min(top, p.opens and max(safe, SIDEWAYS * (d - 1) / off) or safe)
    end
    -- not open yet, but it will be: be there when it is, that costs less than stopping
    if p.opens and p.opens > 0.05 and d > 0 then top = min(top, max(d < 7 and 0 or sqrt(pull * (d - 7)), (d - 1) / p.opens)) end
    return d < near and (p.opens and M.through(p, width) or p.gapL) or nil, top, d
  end
  if d < 0 then return nil, math.huge, d end -- on it already: get off it
  return d < near and p.waitL or nil, d < 7 and 0 or sqrt(pull * (d - 7)), d
end

-- the strips near a car as a flat list ax, ay, bx, by ...: its driver must never drive over these lines
function M.walls(hazards, x, y, walls)
  walls = walls or {}
  local n = 0
  for _, h in ipairs(hazards or {}) do
    if h.kind == 'strip' and (h.x - x) ^ 2 + (h.y - y) ^ 2 < 150 * 150 then
      walls[n + 1], walls[n + 2] = h.x - h.dy * h.half, h.y + h.dx * h.half
      walls[n + 3], walls[n + 4] = h.x + h.dy * h.half, h.y - h.dx * h.half
      n = n + 4
    end
  end
  for i = #walls, n + 1, -1 do walls[i] = nil end
  return walls
end

return M
