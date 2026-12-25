-- What stands in the suspect's way (roadblock cars, spike strips, cars it is catching up with) and where it can get past.
-- Plain maths and no game calls. "side" = metres to the right of the middle of the road, see suspectPlan.lua.

local M = {}

local plans = require('extensions/policecommand/suspectPlan')

local abs, min, max, sqrt, floor = math.abs, math.min, math.max, math.sqrt, math.floor

local REMEMBER = 5       -- s something is kept in mind after it was last reported
local REACH = 260        -- m
local ROW = 8            -- m between two rows of obstacles that count as one block; more than that and it can weave through
local STEP = 0.25        -- m between the lines it considers
local VERGE = 4.5        -- m it looks beyond the edge of the road
local ROOM = 1.2         -- m it likes to have on each side
local PACE = 9           -- m/s through a gap without a hand's width to spare
local STRIP, HIT, WALL = 100, 20, 60 -- what it costs to drive over spikes, into a car, into something solid

function M.new() return {list = {}, time = 0, chosen = {}, solids = {}} end

-- A pole, a tree, the end of a barrier: a point it has seen on or right next to its line
local KEEP = 8           -- s
function M.solid(h, x, y, sure)
  local list = h.solids
  for _, s in ipairs(list) do
    if (s.x - x) ^ 2 + (s.y - y) ^ 2 < 0.12 then s.seen, s.count = h.time, s.count + sure return end
  end
  if #list > 140 then table.remove(list, 1) end
  list[#list + 1] = {x = x, y = y, seen = h.time, count = sure}
end

-- flat: kind (1 strip, 2 car), x, y, dx, dy, half, gap (99 = none), width for each of them
function M.receive(h, flat)
  for i = 1, #flat - 7, 8 do
    local kind, x, y, mine = flat[i], flat[i + 1], flat[i + 2], nil
    for _, o in ipairs(h.list) do
      if o.kind == kind and (o.x - x) ^ 2 + (o.y - y) ^ 2 < 16 and o.seen < h.time then mine = o break end
    end
    if not mine then
      mine = {kind = kind}
      h.list[#h.list + 1] = mine
    end
    mine.x, mine.y, mine.dx, mine.dy, mine.half, mine.seen = x, y, flat[i + 3], flat[i + 4], flat[i + 5], h.time
    mine.gap, mine.width = flat[i + 6] < 90 and flat[i + 6] or nil, flat[i + 7]
  end
end

function M.update(h, dt)
  h.time = h.time + dt
  for i = #h.list, 1, -1 do
    if h.time - h.list[i].seen > REMEMBER then table.remove(h.list, i) end
  end
  for i = #h.solids, 1, -1 do
    if h.time - h.solids[i].seen > KEEP then table.remove(h.solids, i) end
  end
end

-- the strips as lines a car must not cross: flat ax, ay, bx, by
function M.walls(h, out)
  local n = 0
  for _, o in ipairs(h.list) do
    if o.kind == 1 then
      out[n + 1], out[n + 2], out[n + 3], out[n + 4] = o.x + o.dy * o.half, o.y - o.dx * o.half, o.x - o.dy * o.half, o.y + o.dx * o.half
      n = n + 4
    end
  end
  for i = #out, n + 1, -1 do out[i] = nil end
  return out
end

-- one obstacle on the way: from..to metres ahead, a..b sideways
local function box(way, x, y, dx, dy, length, width)
  local ahead, side, i, off = plans.place(way, x, y, REACH)
  -- off: straight on behind a turn its side is small too, but it is not on the way
  if not ahead or ahead < -4 or ahead > REACH or off > way.half[i] + 7 then return end
  local len = way.d[i + 1] - way.d[i]
  local ex, ey = (way.x[i + 1] - way.x[i]) / len, (way.y[i + 1] - way.y[i]) / len
  local c, s = dx * ex + dy * ey, dx * ey - dy * ex -- its nose: along the way, to the right
  local deep, wide = (abs(c) * length + abs(s) * width) / 2, (abs(s) * length + abs(c) * width) / 2
  return {from = ahead - deep, to = ahead + deep, a = side - wide, b = side + wide, side = side, along = c, across = s, size = length * width}
end

-- cars: list of {x, y, dx, dy, speed, length, width}. me: x, y, dx, dy, speed, width, grip
function M.collect(h, way, cars, me)
  local out = {}
  local function free(o, r) -- the game side knows a free passage there: no need to check the verge for poles
    o.block = true
    if r.gap then
      local as = box(way, r.x, r.y, r.dx, r.dy, 1, 1)
      local gap = as and as.along < 0 and -r.gap or r.gap -- it may come from the other side than the police expected
      o.free, o.freeTo = o.side + gap - r.width / 2, o.side + gap + r.width / 2
    end
  end
  for _, r in ipairs(h.list) do r.met = false end
  for _, c in ipairs(cars) do
    local o = box(way, c.x, c.y, c.dx, c.dy, c.length, c.width)
    local rx, ry = c.x - me.x, c.y - me.y
    -- in a roundabout the way leads round to the cars right behind it
    if o and o.to > 1 and (rx * me.dx + ry * me.dy > 0 or rx * rx + ry * ry > 1600) then
      local keep = false
      local along, aside = c.speed * o.along, c.speed * o.across
      local closing = me.speed - along
      if abs(c.speed) < 1.5 then
        keep = o.from < 160
      elseif closing > 2 and o.from < closing * 4 then -- where it will be when they meet
        local t = max(0, o.from) / closing
        o.from, o.to = o.from + along * t, o.to + along * t
        aside = max(-3, min(3, aside * t))
        o.a, o.b, o.moving, keep = o.a + min(0, aside), o.b + max(0, aside), along, true
      end
      o.kind = 2
      for _, r in ipairs(h.list) do -- a car of a roadblock counts from far away
        if r.kind == 2 and (c.x - r.x) ^ 2 + (c.y - r.y) ^ 2 < 16 then r.met, keep = true, true; free(o, r) end
      end
      if keep then out[#out + 1] = o end
    end
  end
  for _, r in ipairs(h.list) do
    local o = not r.met and box(way, r.x, r.y, r.dx, r.dy, r.kind == 1 and 0.8 or 3, r.half * 2)
    if o and o.to > 0 then
      o.kind = r.kind
      free(o, r)
      out[#out + 1] = o
    end
  end
  for _, s in ipairs(h.solids) do
    if s.count > 1 then -- seen once proves nothing
      local ahead, side, i, off = plans.place(way, s.x, s.y, 120)
      if ahead and ahead > -me.width and ahead < 120 and off < way.half[i] + VERGE and abs(side) < way.half[i] + VERGE then
        out[#out + 1] = {kind = 4, from = ahead - 0.3, to = ahead + 0.3, a = side - 0.15, b = side + 0.15, side = side, along = 1, across = 0, size = 0, count = s.count}
      end
    end
  end
  table.sort(out, function(p, q) return p.from < q.from end)
  return out
end

-- What it costs to pass a row at this side. verge(ahead, side) = false when there is a wall, a pole or a drop.
local function price(row, side, half, me, before, chosen)
  local w = me.width / 2
  local cost, clear = abs(side - before) * 0.12 + (chosen and abs(side - chosen) * 0.5 or 0), 1.5 -- once it has picked a line it stays with it
  for _, o in ipairs(row) do
    local gap = max(o.a - side - w, side - w - o.b)
    if o.kind == 1 then
      if gap < 0.25 then cost = cost + STRIP elseif gap < 1 then cost = cost + (1 - gap) * 4 end
    elseif o.kind == 4 then -- it does not give way, and the tail swings out a bit
      if gap < 0.25 then cost = cost + WALL elseif gap < ROOM then cost = cost + (ROOM - gap) * 3 end
    elseif gap < 0.05 then
      -- the tail of a small car gives way most easily; the nose has the engine in it
      cost = cost + HIT + min(-gap, 3) * 6 + ((side - o.side) * o.across > 0 and 6 or 0) + o.size * 0.5
    elseif gap < ROOM then
      cost = cost + (ROOM - gap) * 3 -- the middle of a gap, not along its edge
    end
    clear = min(clear, gap)
  end
  local over = abs(side) + w - half
  if over > 0 then cost = cost + 3 + over * 0.7 end
  return cost, clear, over
end

-- Goes through the rows from near to far. Returns a list of gates for suspectPlan.lead, each with verdict 'pass', 'behind' (a car
-- it can only follow), or 'closed' (nothing but cars or spikes; side = the least bad line)
function M.gates(h, way, found, me, verge, length)
  local gates, before, i = {}, way.side, 1
  local reached = 0 -- how far it is taken care of
  while found[i] and #gates < 5 do
    local row, from, to, moving, block = {found[i]}, found[i].from, found[i].to, found[i].moving, found[i].block
    while found[i + 1] and found[i + 1].from < to + ROW do
      i = i + 1
      row[#row + 1] = found[i]
      to = max(to, found[i].to)
      moving = moving and found[i].moving and min(moving, found[i].moving)
      block = block or found[i].block
    end
    i = i + 1
    local solid, seen, near = true, 99, false -- nothing but poles and walls?
    for _, o in ipairs(row) do
      if o.kind ~= 4 then solid = false else seen = min(seen, o.count) end
    end
    local middle = (from + to) / 2
    local x, y, _, _, half = plans.at(way, middle, 0)
    local chosen
    for _, c in ipairs(h.chosen) do if (c.x - x) ^ 2 + (c.y - y) ^ 2 < 100 and h.time - c.time < 1.5 then chosen = c break end end
    -- Metres it needs for a move of one metre sideways, squared: at this speed, and at walking pace with full steering. A line it cannot reach
    -- in time costs more, and it slows down for it.
    local need, room = max(plans.FULL * me.speed ^ 2 / (0.38 * me.grip * 9.8), 24), max(0.5, from - 1)
    local function short(side) return max(0, sqrt(need * abs(side - before)) / room - 1) end
    local best, bestCost, bestClear, bestOver, lowest = 0, 1e9, 0, 0, 1e9
    local count = floor((half + VERGE) / STEP)
    local barred, slower, spare
    for try = 1, 5 do -- the best line may turn out to have a pole on it: then the next best
      best, bestCost, lowest = 0, 1e9, 1e9
      for k = -count, count do
        local side = k * STEP
        if not (barred and barred[k]) then
          local cost, clear, over = price(row, side, half, me, before, chosen and chosen.side)
          local late = #gates == 0 and min(12, 6 * max(0, short(side) - (chosen and 0.6 or 0))) or 0
          if cost + late < lowest then best, bestCost, bestClear, bestOver, lowest = side, cost, clear, over, cost + late end
        end
      end
      if bestCost >= 15 then
        if spare then best, bestCost, bestClear, bestOver, slower = spare.side, spare.real, spare.clear, spare.over, spare.speed end
        break
      end
      local open
      open, slower = verge(middle, best, (to - from) / 2)
      if not open then
        for _, o in ipairs(row) do if o.free and best - me.width / 2 > o.free - 0.1 and best + me.width / 2 < o.freeTo + 0.1 then open = true end end
      end
      if spare and (slower or lowest > spare.cost) then -- the slow way round is still the best one
        best, bestCost, bestClear, bestOver, slower = spare.side, spare.real, spare.clear, spare.over, spare.speed
        break
      end
      if open and not slower then break end
      if open then spare = {side = best, cost = lowest + (slower < 10 and 7 or 4), real = bestCost, clear = bestClear, over = bestOver, speed = slower} end
      barred = barred or {}
      for k = -count, count do if abs(k * STEP - best) < 0.8 or bestOver > 0 and k * best > 0 and abs(k * STEP) > abs(best) then barred[k] = true end end
      bestCost = WALL
    end
    if solid then
      for _, o in ipairs(row) do if abs(o.side) < half - 0.2 then near = true end end
      near = near or abs(before) + me.width / 2 > half or found[i] ~= nil and found[i].from < to + 45
    end
    local gate = {x = x, y = y, side = best, ahead = middle, from = from, before = (to - from) / 2 + 3 + min(5, me.speed * 0.25), after = (to - from) / 2 + length + 0.5, cost = bestCost, block = block, over = bestOver, row = row, slower = slower}
    if solid and bestCost >= 15 and seen < 8 then bestCost, bestClear = 14, 0 end -- not sure yet: carefully on, it is looking all the time
    if bestCost < 15 then
      gate.verdict = 'pass'
      gate.speed = min(slower or 99, PACE + 18 * max(0, bestClear))
      if bestOver > 0.3 then gate.speed = min(gate.speed, 22) end
      if #gates == 0 and short(best) > 0.1 then gate.speed = min(gate.speed, max(3, me.speed / (1 + short(best)))) end
      if #gates > 0 and abs(best - before) > 0.3 then -- slow enough to get over there from the gap before this one
        local room = max(3, from - reached)
        gate.move, gate.moveRun = max(3.5, room * sqrt(0.3 * me.grip * 9.8 / (plans.FULL * max(0.05, abs(best - before) - 0.3)))), room -- that slow all the way over, not only at the gap
        gate.speed = min(gate.speed, gate.move + 2)
      end
    elseif moving and moving > 1 then
      gate.verdict, gate.speed = 'behind', moving + 1.5
    else
      gate.verdict = 'closed'
    end
    local keep = chosen or {}
    if not chosen then h.chosen[#h.chosen + 1] = keep end
    keep.x, keep.y, keep.side, keep.time = x, y, best, h.time
    if not solid or near then gates[#gates + 1], before, reached = gate, best, to end -- next to the road and not on its line: nothing to do
  end
  for k = #h.chosen, 1, -1 do if h.time - h.chosen[k].time > 3 then table.remove(h.chosen, k) end end
  return gates
end

return M
