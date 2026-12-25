-- The racing line along the way the suspect came: start wide, touch the inside of the bend, run out wide again.
-- Following the suspect metre by metre keeps a car in its own lane. In a bend to the left (where they drive on the right) that is the
-- outside: the tighter it takes the bend the further out it slides, and there is the barrier. With the whole road to use the bend
-- gets wider, and there is room left when it does slide.
-- Plain maths and no game calls, so it can be tested outside BeamNG.
--
-- Works on the points of the suspect's trail (pathframe.lua): p[1], p[2], and p.off, p.half: metres right of the middle of the road
-- and half its width at that place, nil where it was not on a road. Writes p.q = metres to the right of the trail.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, max, min, abs = math.sqrt, math.max, math.min, math.abs
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local STEP = 3        -- one node for so many trail points: about 6 m
local NODE = 6.6      -- m
local NODES = 70      -- so many of them, from the suspect backwards: 400 m
local MARGIN = 2.1    -- m between the middle of the car and the edge of the road, on the inside of a bend
local WIDE = 3.2      -- m, the same everywhere else: on the outside it needs room to slide
local SWEEPS = 5      -- each time; it starts from the line it had, so it gets better with every call: 30 times a second and more
local SOFT = 1.7      -- over-relaxation: gets there faster

local AHEAD = 15      -- nodes in front of the suspect, on the road it is expected to take: 90 m

local nodes = {} -- reused

-- The line is a rod that bends as little as it can: every node moves sideways until the bends to both sides of it are the smallest.
-- x, y: the suspect. pointAhead(s) returns x, y, off, half for a place s metres in front of it (off nil = no road there).
function M.update(trail, x, y, pointAhead)
  local n, count = 0, #trail
  local front = trail.front or {}
  trail.front = front
  if count < 1 then return end
  -- a point stays a node for as long as it is on the trail
  for i = count, 1, -1 do
    local p = trail[i]
    if not p.nr then
      local before = trail[i - 1]
      if before and before.nr then p.nr = before.nr + 1
      elseif i == 1 then p.nr = 0
      else
        for k = 1, i do if not trail[k].nr then trail[k].nr = k > 1 and trail[k - 1].nr + 1 or 0 end end
      end
    end
    if p.nr % STEP == 0 and n == 0 and pointAhead then -- the newest node: the ones ahead go on from there, evenly
      local key, gone = p.nr / STEP, sqrt((x - p[1]) ^ 2 + (y - p[2]) ^ 2)
      if not p.q and front[1] and front.key == key - 1 then -- it was the first one ahead a moment ago
        p.q = p.off and front[1].side and front[1].side - p.off or 0
        table.insert(front, table.remove(front, 1))
        front[#front].side = nil
      end
      front.key, front.gone = key, gone
      for j = AHEAD, 1, -1 do
        local f = front[j]
        if not f then f = {} front[j] = f end
        f[1], f[2], f.off, f.half = pointAhead(j * NODE - gone)
        f.q = f.off and f.side and f.side - f.off or 0
        n = n + 1
        nodes[n] = f
      end
    end
    if p.nr % STEP == 0 then
      n = n + 1
      nodes[n] = p
      if n >= NODES + AHEAD then break end
    end
  end
  for i = n + 1, #nodes do nodes[i] = nil end
  if n < 5 then return end
  for i = 1, n do -- newest first
    local p = nodes[i]
    local a, b = nodes[min(n, i + 1)], nodes[max(1, i - 1)]
    local ex, ey = b[1] - a[1], b[2] - a[2]
    local len = sqrt(ex * ex + ey * ey)
    if len > 0.1 then ex, ey = ex / len, ey / len else ex, ey = 0, 0 end
    p.nx, p.ny = ey, -ex -- to the right
    p.q = p.q or 0
    if p.off and not (p.out and p.out.real) then
      local turn = (b[1] - p[1]) * p.nx + (b[2] - p[2]) * p.ny - (p[1] - a[1]) * p.nx - (p[2] - a[2]) * p.ny -- m, + = to the right
      local inner = clamp((abs(turn) - 0.2) / 0.5, 0, 1) * (WIDE - MARGIN)
      p.lo = -p.half + WIDE - (turn < 0 and inner or 0) - p.off
      p.hi = p.half - WIDE + (turn > 0 and inner or 0) - p.off
      if p.lo > p.hi then p.lo = (p.lo + p.hi) * 0.5; p.hi = p.lo end -- a narrow road: the middle of it
    else p.lo, p.hi = 0, 0 end
  end
  for _ = 1, SWEEPS do
    for i = 3, n - 2 do
      local a, b, c, d, e = nodes[i - 2], nodes[i - 1], nodes[i], nodes[i + 1], nodes[i + 2]
      -- a - 4b + 6c - 4d + e, each where the line has it now
      local x = a[1] + a.nx * a.q - 4 * (b[1] + b.nx * b.q) + 6 * (c[1] + c.nx * c.q) - 4 * (d[1] + d.nx * d.q) + e[1] + e.nx * e.q
      local y = a[2] + a.ny * a.q - 4 * (b[2] + b.ny * b.q) + 6 * (c[2] + c.ny * c.q) - 4 * (d[2] + d.ny * d.q) + e[2] + e.ny * e.q
      c.q = clamp(c.q - SOFT * (x * c.nx + y * c.ny) / 6, c.lo, c.hi)
    end
  end
  for _, f in ipairs(front) do f.side = f.off and f.q + f.off or nil end -- metres right of the middle of the road, for the next time
end

-- for a point of the trail between two nodes. i: its place in the list
function M.at(trail, i)
  local p = trail[i]
  if not p.nr then return 0 end
  local k = p.nr % STEP
  local a, b = trail[i - k], trail[i - k + STEP]
  local first = trail.front and trail.front[1]
  local qb = b and b.q or first and first.q
  local qa = a and a.q or qb or 0
  return qa + ((qb or qa) - qa) * k / STEP
end

-- for a place s metres in front of the suspect
function M.ahead(trail, s)
  local front = trail.front
  if not front or not front[1] then return 0 end
  local f = (s + front.gone) / NODE
  local j = math.floor(f)
  local newest = trail[#trail]
  if j < 1 then
    local k = newest and newest.nr and trail[#trail - newest.nr % STEP]
    local qa = k and k.q or front[1].q
    return qa + (front[1].q - qa) * clamp(f, 0, 1)
  end
  local a, b = front[j], front[j + 1]
  if not a or not b then return 0 end
  return a.q + (b.q - a.q) * (f - j)
end

return M
