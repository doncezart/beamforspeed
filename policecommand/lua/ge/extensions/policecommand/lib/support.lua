-- Where help from ahead goes: fresh cars, roadblocks, spike strips and cars waiting in a side road.
-- Plain maths and no game calls, so it can be tested outside BeamNG.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local roadline = require('/lua/ge/extensions/policecommand/lib/roadline')

local M = {}

local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- how many metres in a row, going back (way = -1) or on (way = 1) from a place, the road keeps its direction
local function straight(points, d, way, most, total)
  local _, ax, ay = roadline.at(points, d)
  local run = 0
  for m = 10, most, 10 do
    local at = d + way * m
    if at < 0 or at > total then break end
    local _, bx, by = roadline.at(points, at)
    if ax * bx + ay * by < 0.97 then break end
    run = m
  end
  return run
end
M.straight = straight

-- A place on the road in front of the suspect, far enough away not to pop up in its face and out of its sight, not in a bend.
-- points: the road ahead. side: metres right of the middle. beyond: metres of road there have to be behind it.
-- returns x, y, z, dx, dy (the way the suspect drives), metres ahead
function M.ahead(points, x, y, speed, side, free, seen, far, beyond)
  local start, total = roadline.progress(points, x, y)
  for d = max(150, speed * 7), far or 480, 25 do
    if start + d > total - (beyond or 250) then return end
    local p, dx, dy = roadline.at(points, start + d)
    local px, py = p.x + dy * side, p.y - dx * side
    if straight(points, start + d, -1, 20, total) >= 20 and straight(points, start + d, 1, 40, total) >= 40
      and free(px, py, p.z) and not seen(px, py, p.z) then return px, py, p.z, dx, dy, d end
  end
end

-- From how far away can the suspect see what stands at this place of the road? Bends hide it, and so do hills and houses when
-- clear(ax, ay, az, bx, by, bz) is there to ask. Metres, at most far.
local function sight(points, at, far, clear)
  local p, ax, ay = roadline.at(points, at)
  for m = 15, far, 15 do
    if at - m < 0 then return m end
    local q, bx, by = roadline.at(points, at - m)
    if clear then if not clear(q.x, q.y, q.z, p.x, p.y, p.z) then return m - 15 end
    elseif ax * bx + ay * by < 0.9 then return m - 15 end
  end
  return far
end
M.sight = sight

-- the tightest bend in the metres before a place: the speed it can be driven at, about
local function bendSpeed(points, at, back, speed)
  local least = speed
  for m = 10, back, 10 do
    if at - m - 20 < 0 then break end
    local _, ax, ay = roadline.at(points, at - m)
    local _, bx, by = roadline.at(points, at - m - 20)
    local turn = abs(math.atan2(ax * by - ay * bx, ax * bx + ay * by)) / 20
    if turn > 0.004 then least = min(least, sqrt(9 / turn)) end
  end
  return least
end

-- The best place for a roadblock: behind a tight bend, a hill or a house, so that the suspect meets it late, but with enough road
-- left to do something about it at the speed that bend allows. Something beside the road helps, a junction right there does not.
-- Bridges and very narrow roads only when bridge is set: the suspect gets through there with luck, the police cars do not at all.
-- o: free, seen (functions of x, y, z); optional: radius(x, y, z), edges(x, y, z, dx, dy, half) -> left, right blocked,
--    junctions = {metres along the points}, clear (see sight), bridge
-- returns {x, y, z, dx, dy, d, radius, left, right, score, sight, poor = it can be seen from far away} or nil
local FAR = 210
function M.block(points, x, y, speed, o)
  local start, total = roadline.progress(points, x, y)
  local best
  for d = max(170, speed * 7), 620, 15 do
    local at = start + d
    if at > total - 40 then break end
    local p, dx, dy = roadline.at(points, at)
    if o.free(p.x, p.y, p.z) and not o.seen(p.x, p.y, p.z) and straight(points, at, 1, 20, total) >= 10 then
      local radius = o.radius and o.radius(p.x, p.y, p.z) or 4
      local far = sight(points, at, FAR, o.clear)
      local arrives = bendSpeed(points, at, min(far + 40, 120), max(speed, 18))
      local least = clamp(arrives * 1.35, 22, 60) -- time to see it, brake or swerve
      if far >= least then
        local hidden = far <= least + 45 and 1 or max(0, 1 - (far - least - 45) / 90)
        local score = 3 * hidden + (arrives < 17 and hidden > 0.5 and 0.8 or 0) - d / 400 - 0.3 * max(0, radius - 5)
        for _, j in ipairs(o.junctions or {}) do if abs(j - at) < 30 then score = score - 1.5 break end end
        local left, right
        if o.edges then
          left, right = o.edges(p.x, p.y, p.z, dx, dy, radius)
          for i = 1, 2 do
            local side
            if i == 1 then side = left else side = right end
            score = score + (side and 0.8 or side == false and -0.4 or 0)
          end
        end
        local narrow = radius < 3.2 or left and right and radius < 5.5
        if left and right then score = score - 1.6 end
        if (not narrow or o.bridge) and (not best or score > best.score) then
          best = {x = p.x, y = p.y, z = p.z, dx = dx, dy = dy, d = d, radius = radius, left = left, right = right, score = score, sight = far, poor = hidden < 0.25}
        end
      end
    end
  end
  return best
end

---------------------------------------------------------------------------------------------------
-- What stands where in a roadblock
---------------------------------------------------------------------------------------------------

local STEEP = math.rad(60)   -- how far a car is turned out of the road direction: closes as much as a car square across it,
                             -- but the nose already points the way the chase goes, so it is gone in one move
-- metres of road a car takes up, across the road and along it, when it is turned out of the road direction by this angle
function M.extent(length, width, angle)
  local s, c = abs(math.sin(angle)), abs(math.cos(angle))
  return length * s + width * c, length * c + width * s
end

-- the angle at which a car closes this many metres
local function angleFor(length, width, cover)
  local diagonal = sqrt(length * length + width * width)
  if cover >= M.extent(length, width, STEEP) then return STEEP end
  return max(math.rad(2), math.asin(max(0, min(1, cover / diagonal))) - math.atan(width / length))
end

-- Sideways from the middle of the road (right = positive) and along it (negative = nearer to the suspect).
-- cars: {length, width} each. radius: half the width of the road. lane: 1 = the suspect drives right of the middle, -1 = left.
-- left, right: true = nobody gets past beside the road there, false = open ground, nil = not known.
-- One car closes the suspect's side; two cars come from both sides.
-- The rule: afterwards every car backs straight up, and then the others have a lane in front of its nose. So it stands where that
-- works: with its tail to open ground, or with that lane left free from the start.
-- returns places {aside, along, angle, half, nose = -1|1 (side the nose points to), rest = aside once it has backed up}
local BACK = 3.2                 -- m it can back off the road where the ground beside it is open
M.LANE, M.LEAST = 4.2, 2.9       -- m of road the others should get, and the least they need
local function laid(cars, radius, lane, left, right)
  local list = {}
  for i, c in ipairs(cars) do list[i] = type(c) == 'number' and {c, 1.95} or c end
  local own, other -- the car's side of the road and the other one
  if lane > 0 then own, other = right, left else own, other = left, right end
  local function past(side) return radius + (side and 0.2 or side == false and 0.9 or 0.5) end -- how far out the car stands
  local places = {}
  for i = 1, min(2, #list) do
    local side = i == 1 and lane or -lane
    local edge = past(i == 1 and own or i == 2 and other)
    local angle = angleFor(list[i][1], list[i][2], 2 * radius - 0.9) -- not more than it takes: it has to turn out of there again
    local wide, long = M.extent(list[i][1], list[i][2], angle)
    places[i] = {aside = side * max(0, edge - wide * 0.5), along = 0, angle = angle, half = wide * 0.5, long = long, nose = -side, side = side}
    if (i == 1 and own or i == 2 and other) == false then places[i].back = BACK end
  end
  local a, b = places[1], places[2]
  if b and abs(a.aside - b.aside) < a.half + b.half + 0.4 then b.along = (a.long + b.long) * 0.5 + 0.6 end -- a narrow road: one behind the other
  local open = a.side * a.aside - a.half + (b and b.side * b.aside - b.half or radius) -- in front of the noses, as they stand
  local can = (a.back or 0) + (b and b.back or 0)
  local need = max(0, min(can, M.LANE - open))
  for _, p in ipairs(places) do p.rest = p.aside + p.side * (can > 0 and need * (p.back or 0) / can or 0) end
  return places, open + can
end

function M.layout(cars, radius, lane, left, right)
  local places, open = laid(cars, radius, lane, left, right)
  if cars[2] and open < M.LEAST then cars = {cars[1]}; places, open = laid(cars, radius, lane, left, right) end
  if open < M.LEAST then -- from the other side of the road, if it can back up there
    local others, more = laid(cars, radius, -lane, left, right)
    if more >= M.LEAST then return others end
    -- walls on both sides: it closes less, and moves up to the suspect when that comes
    local p = places[1]
    local size = type(cars[1]) == 'number' and {cars[1], 1.95} or cars[1]
    p.angle = angleFor(size[1], size[2], max(size[2], 2 * p.half - (M.LEAST - open)))
    local edge = p.side * p.aside + p.half
    local wide, long = M.extent(size[1], size[2], p.angle)
    p.half, p.long = wide * 0.5, long
    p.aside = p.side * max(0, edge - p.half)
    p.rest = p.aside
  end
  return places
end

-- A roadblock of the other kind: one car that waits at the side, looks harmless, and drives forward to close the gap when the suspect
-- is nearly there. Afterwards it goes on in the same direction, off the road on the far side or as close to the edge as it gets,
-- and the others have the road behind its tail. Returns one place as for layout, with close = where it stops to close the gap, or
-- nil when that would leave the others too little road.
local AHEAD = 3.2 -- m its nose goes over the far edge where that is open and flat
function M.lunge(car, radius, lane, left, right)
  if radius < 3.2 then return end -- no room to wait at the side
  local length, width = car[1], car[2]
  local best
  for i = 1, 2 do
    local side = i == 1 and -lane or lane -- rather from the other side: the suspect's own lane looks free
    local own, far
    if side > 0 then own, far = right, left else own, far = left, right end
    local out = radius + (own == false and 2 or own == nil and 0.4 or 0.1)       -- its tail, while it waits
    local over = radius + (far == false and AHEAD or far == nil and 0.3 or -0.1) -- its nose, in the end
    for degrees = 60, 24, -6 do
      local angle = math.rad(degrees)
      local wide, long = M.extent(length, width, angle)
      local half = wide * 0.5
      local open = over - wide + radius -- what the others get
      local waits, close = out - half, half - (radius - 0.6) -- middle of the car, measured to its own side
      if open >= M.LEAST and waits - half + radius >= 2.6 and waits - close > 0.8 then
        local score = min(open, M.LANE) + degrees / 60 - i * 0.3
        if not best or score > best.score then
          best = {aside = side * waits, along = 0, angle = angle, half = half, long = long, nose = -side, side = side, rest = -side * (over - half), close = side * close, score = score}
        end
      end
    end
  end
  return best
end

-- A road that is closed from edge to edge: cars next to each other, all at the same angle, so close that nobody fits between them.
-- cars: {length, width} each. Returns places as for layout, or nil when they are too few for this road
local GAP = 1            -- m between two of them: too little for a car
local LEAST = math.rad(75) -- the furthest they are turned
function M.across(cars, radius, left, right)
  if not cars[2] then return end
  local lo, hi = -radius - (left == false and 1 or 0.1), radius + (right == false and 1 or 0.1)
  local steps, first, last, total = {}, 0, 0, 0
  for degrees = 0, math.deg(LEAST), 5 do
    local angle = math.rad(degrees)
    total = 0
    for i, c in ipairs(cars) do
      local wide = M.extent(c[1], c[2], angle)
      if i == 1 then first, total = wide * 0.5, wide * 0.5
      else
        local p = cars[i - 1]
        local step = min((M.extent(p[1], p[2], angle) + wide) * 0.5 + 0.3, ((p[2] + c[2]) * 0.5 + GAP) / max(0.01, math.cos(angle)))
        steps[i], total = step, total + step
      end
      last = wide * 0.5
    end
    total = total + last
    if total >= hi - lo - 1 then
      local places, at = {}, (lo + hi - total) * 0.5 + first
      for i, c in ipairs(cars) do
        if i > 1 then at = at + steps[i] end
        local wide, long = M.extent(c[1], c[2], angle)
        places[i] = {aside = at, along = 0, angle = angle, half = wide * 0.5, long = long, nose = 1, side = at < 0 and -1 or 1}
      end
      return places
    end
  end
end

-- how many cars that takes
function M.cars(radius) return clamp(math.ceil((2 * radius - 0.8) / 4), 2, 4) end

-- Where such a road can be: right behind a junction, across the road that goes straight on, with another road to take there.
-- road: {nodes, points, radius}. o: free, seen, radius, edges, clear as for M.block; ring(a, b): is that a roundabout
-- returns a place as M.block does, with junction = metres to the junction, exits = how many other roads there are
local MOUTH, INSIDE = 7, 26 -- m behind the middle of the junction
local ROUND, CLEAR = 70, 3  -- m round the junction whose roads have to stay free, and m from the edge of such a road

-- all the roads near a junction but the one it drives on: {ax, ay, ex, ey, length, radius}
local function others(graph, positions, from, nodes, i, width)
  local own, list, open, seen, at = {}, {}, {{from, 0}}, {[from] = true}, 1
  for k = max(1, i - 6), min(#nodes, i + 12) do own[nodes[k]] = k end
  while open[at] and #list < 60 do
    local n, far = open[at][1], open[at][2]
    at = at + 1
    local a = positions[n]
    for other, edge in pairs(graph[n] or {}) do
      local b = positions[other]
      if b and (edge.drivability or 1) >= 0.25 then
        local ex, ey = b.x - a.x, b.y - a.y
        local len = sqrt(ex * ex + ey * ey)
        local mine = own[n] and own[other] and abs(own[n] - own[other]) == 1
        if not mine and len > 0.5 then
          list[#list + 1] = {a.x, a.y, ex / len, ey / len, len, width(a.x + ex * 0.5, a.y + ey * 0.5, a.z) or 3}
        end
        if not seen[other] then
          seen[other] = true
          if far + len < ROUND then open[#open + 1] = {other, far + len} end
        end
      end
    end
  end
  return list
end
function M.shut(graph, positions, road, x, y, speed, o)
  local points, nodes = road.points, road.nodes
  if not graph or not nodes then return end
  local start, total = roadline.progress(points, x, y)
  local width = o.radius or function() return road.radius or 4 end
  local d = 0
  for i = 2, #nodes - 1 do
    d = d + sqrt((points[i][1] - points[i - 1][1]) ^ 2 + (points[i][2] - points[i - 1][2]) ^ 2)
    local ahead = d - start
    if ahead > max(620, speed * 13) then return end
    local n, before, after = nodes[i], nodes[i - 1], nodes[i + 1]
    local here = positions[n]
    if ahead >= max(150, speed * 6) and here and graph[n] and not (o.ring and o.ring(n, after)) then
      local _, ix, iy = roadline.at(points, max(0, d - 12))
      local exits = {}
      for other, edge in pairs(graph[n]) do
        local p = positions[other]
        if other ~= before and other ~= after and p and (edge.drivability or 1) >= 0.25 then
          local ex, ey = p.x - here.x, p.y - here.y
          local len = sqrt(ex * ex + ey * ey)
          if len > 0.5 then
            ex, ey = ex / len, ey / len
            -- does it lead anywhere? Follow it while there is one way on
            local a, b, run = n, other, len
            for _ = 1, 12 do
              local on, ways = nil, 0
              for next in pairs(graph[b] or {}) do if next ~= a and positions[next] then on, ways = next, ways + 1 end end
              if run >= 150 or ways > 1 then run = 150 break end
              if ways == 0 then break end
              run = run + sqrt((positions[on].x - positions[b].x) ^ 2 + (positions[on].y - positions[b].y) ^ 2)
              a, b = b, on
            end
            exits[#exits + 1] = {good = run >= 150 and ex * ix + ey * iy > -0.6 and not (edge.oneWay and edge.inNode ~= n)}
          end
        end
      end
      local ways = 0
      for _, e in ipairs(exits) do if e.good then ways = ways + 1 end end
      if ways > 0 then
        -- time to see it, brake and turn
        local arrives = bendSpeed(points, d, 120, max(speed, 14))
        local least = clamp((arrives * arrives - 196) / 14 + arrives * 0.7, 25, 110)
        local roads = others(graph, positions, n, nodes, i, width)
        for back = MOUTH, INSIDE, 1.5 do
          local at = d + back
          if at > total - 25 then break end
          local p, dx, dy = roadline.at(points, at)
          local radius = width(p.x, p.y, p.z) or road.radius or 4
          local open = radius >= 2.2 and dx * ix + dy * iy > 0.75 and straight(points, at, 1, 20, total) >= 10
          if open then
            for _, e in ipairs(roads) do -- nothing of it stands in one of the others
              for side = -1, 1, 0.5 do
                local qx, qy = p.x + dy * side * (radius + 0.5) - e[1], p.y - dx * side * (radius + 0.5) - e[2]
                local along = clamp(qx * e[3] + qy * e[4], 0, e[5])
                if (qx - e[3] * along) ^ 2 + (qy - e[4] * along) ^ 2 < (e[6] + CLEAR) ^ 2 then open = false break end
              end
              if not open then break end
            end
          end
          if open then
            if o.free(p.x, p.y, p.z) and not o.seen(p.x, p.y, p.z) and sight(points, at, 210, o.clear) >= least then
              local left, right
              if o.edges then left, right = o.edges(p.x, p.y, p.z, dx, dy, radius) end
              return {x = p.x, y = p.y, z = p.z, dx = dx, dy = dy, d = at - start, radius = radius, left = left, right = right, junction = ahead, exits = ways}
            end
            break
          end
        end
      end
    end
  end
end

-- The third kind: a fast car at an angle across one lane, nose the way the chase goes, and the rest of the road open. It is off after
-- the suspect as soon as that is close. Returns one place as for layout, or nil when the road is too narrow even for that.
M.CHASER_OPEN = 2.5 -- m of road that stay open next to it, at least
function M.chaser(car, radius, side, left, right)
  local own
  if side > 0 then own = right else own = left end
  for out = 0, own == false and 1.6 or own == nil and 1.21 or 0, 0.4 do -- its tail beside the road, only as far as it has to
    for degrees = 45, 30, -5 do
      local wide, long = M.extent(car[1], car[2], math.rad(degrees))
      local open = 2 * radius + out - wide
      if open >= M.CHASER_OPEN then
        return {aside = side * (radius + out - wide * 0.5), along = 0, angle = math.rad(degrees), half = wide * 0.5, long = long, nose = -side, side = side, open = open}
      end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Spike strips. A strip is a test, not a wall: it lies where a good driver can avoid it, either right behind a junction (there
-- is another road to take) or on a wide road. Next to it there is always room for a car, and it can be seen in time.
---------------------------------------------------------------------------------------------------

M.SHORT, M.LONG = 3.9, 7.9
local OUTSIDE = 0.3          -- m the strip reaches over the edge of the road on its own side
local OPEN = {wide = 3.6, junction = 3.2} -- m of road that stay open next to it, at least
local COVER = 0.66           -- part of the road that is closed: more than one lane, never all of it
local BEHIND = {18, 26, 34}  -- m behind a junction
local SETS = {{'short'}, {'short', 'short'}, {'long'}, {'long', 'short'}, {'long', 'short', 'short'}} -- from little to much
local SIZE = {short = M.SHORT, long = M.LONG}

-- How the strips lie: from the edge of the road on one side (lane: 1 = right) past the middle, one a little behind the other so that they
-- overlap to just the length it takes, and behind the outer end the car that holds them.
-- have: {long = n, short = n}. why: 'wide' or 'junction'. car: {length, width}, may be nil to only ask if it fits.
-- returns {length, aside (of all of it), pieces = {{kind, length, aside, along}}, openAt, openWidth, car = {aside, along, angle, nose}}
-- or nil when it would leave too little open
function M.strip(radius, lane, have, why, car)
  local most = 2 * radius + OUTSIDE - OPEN[why]
  local want = min(most, 2 * radius * COVER + OUTSIDE)
  if want < M.SHORT then
    if most < M.SHORT then return end
    want = M.SHORT
  end
  local best, bestLength
  for _, set in ipairs(SETS) do
    local need, all, longest = {}, 0, 0
    for _, kind in ipairs(set) do need[kind], all, longest = (need[kind] or 0) + 1, all + SIZE[kind], max(longest, SIZE[kind]) end
    if (have.long or 0) >= (need.long or 0) and (have.short or 0) >= (need.short or 0) and longest <= want then
      local length = min(all, want)
      if not best or length > bestLength + 0.3 then best, bestLength = set, length end -- more of them only if it makes a difference
    end
  end
  if not best then return end
  local outer, length = radius + OUTSIDE, bestLength
  local r = {length = length, aside = lane * (outer - length * 0.5), pieces = {}, openWidth = 2 * radius + OUTSIDE - length}
  r.openAt = lane * (r.openWidth * 0.5 - radius)
  local all, from = 0, 0
  for _, kind in ipairs(best) do all = all + SIZE[kind] end
  local overlap = #best > 1 and (all - length) / (#best - 1) or 0
  for i, kind in ipairs(best) do
    r.pieces[i] = {kind = kind, length = SIZE[kind], aside = lane * (outer - from - SIZE[kind] * 0.5), along = (i - 1) * 0.6}
    from = from + SIZE[kind] - overlap
  end
  if car then
    local angle = math.rad(10)
    local wide, long = M.extent(car[1], car[2], angle)
    r.car = {aside = lane * max(outer - wide * 0.5, outer + 0.2 - length + wide * 0.5), along = long * 0.5 + 2 + (#best - 1) * 0.6, angle = angle, nose = -lane}
  end
  return r
end

-- The best place for a strip on the road ahead. points, x, y, speed: as for block.
-- o: free, seen; radius(x, y, z); junctions = {{at = metres along the points, exits = other roads it can take there}}; have = strips there are
-- returns {x, y, z, dx, dy, d, radius, why} or nil: better no strip than a bad one
function M.spikes(points, x, y, speed, o)
  local start, total = roadline.progress(points, x, y)
  local best
  local function try(at, why, sight, bonus)
    local d = at - start
    if d < max(190, speed * 7) or d > 650 or at > total - 40 then return end
    local p, dx, dy = roadline.at(points, at)
    if straight(points, at, -1, 150, total) < sight then return end -- nobody can avoid what he sees too late
    local radius = o.radius(p.x, p.y, p.z)
    if not radius then return end
    local lies = M.strip(radius, 1, o.have, why)
    if not lies or not o.free(p.x, p.y, p.z) or o.seen(p.x, p.y, p.z) then return end
    local score = bonus + min(2, (lies.openWidth - 3) * 0.4) - d / 500
    if not best or score > best.score then best = {x = p.x, y = p.y, z = p.z, dx = dx, dy = dy, d = d, radius = radius, why = why, score = score} end
  end
  for _, j in ipairs(o.junctions or {}) do
    if j.exits > 0 then for _, m in ipairs(BEHIND) do try(j.at + m, 'junction', min(100, m + max(30, speed * 1.4)), 1.5) end end
  end
  for d = max(190, speed * 7), 650, 20 do try(start + d, 'wide', min(130, max(70, speed * 2.8)), 0) end
  return best
end

-- A side road that meets the suspect's road ahead, for a car that comes in from the side.
-- nodes: the road ahead as node names. Returns the junction {x, y, z}, the start {x, y, z}, direction dx, dy and metres to go
local BACK = 36 -- m up the side road
function M.junction(graph, positions, nodes, x, y, speed, free, seen)
  local d, from = 0, {x = x, y = y}
  local used = {}
  for _, n in ipairs(nodes) do used[n] = true end
  for i, n in ipairs(nodes) do
    local p = positions[n]
    d = d + sqrt((p.x - from.x) ^ 2 + (p.y - from.y) ^ 2)
    if d > 520 then return end
    if i > 1 and nodes[i + 1] and d > max(130, speed * 6) then
      local a, b = positions[nodes[i - 1]], positions[nodes[i + 1]]
      local rx, ry = b.x - a.x, b.y - a.y
      local rl = max(0.1, sqrt(rx * rx + ry * ry))
      for other, edge in pairs(graph[n] or {}) do
        local q = positions[other]
        if not used[other] and (edge.drivability or 1) >= 0.25 then
          local sx, sy = q.x - p.x, q.y - p.y
          local sl = sqrt(sx * sx + sy * sy)
          if sl > BACK + 6 and abs(sx * rx + sy * ry) / sl / rl < 0.65 then
            sx, sy = sx / sl, sy / sl
            local px, py, pz = p.x + sx * BACK, p.y + sy * BACK, p.z + (q.z - p.z) * BACK / sl
            if free(px, py, pz) and not seen(px, py, pz) then
              return {x = p.x, y = p.y, z = p.z}, {x = px, y = py, z = pz}, -sx, -sy, d
            end
          end
        end
      end
    end
    from = p
  end
end

-- A side road that meets the suspect's road ahead, and a place in it for a car that comes out of there. Side roads on the maps are made
-- of short pieces, so it is followed from piece to piece.
-- road: {nodes, points}. Returns {x, y, z (the junction), at = metres of road.points up to there, points = its way from where it waits
-- across the junction, reach = metres of it up to the middle of the suspect's road, dx, dy (nose), d = metres ahead of the suspect} or nil
local WAIT = {38, 30, 46, 24} -- m up the side road, the best first
function M.sideStart(graph, positions, road, x, y, speed, free, seen, random)
  local nodes, points, used, found = road.nodes, road.points, {}, {}
  local start = roadline.progress(points, x, y)
  for _, n in ipairs(nodes) do used[n] = true end
  for i = 2, #nodes - 1 do
    local n = nodes[i]
    local p = positions[n]
    local at = roadline.progress(points, p.x, p.y)
    local d = at - start
    if d > max(620, speed * 13) or #found >= 3 then break end
    if d > max(130, speed * 5) then
      local a, b = positions[nodes[i - 1]], positions[nodes[i + 1]]
      local rx, ry = b.x - a.x, b.y - a.y
      local rl = max(0.1, sqrt(rx * rx + ry * ry))
      for other, edge in pairs(graph[n] or {}) do
        if not used[other] and (edge.drivability or 1) >= 0.25 then
          local way, been, len, from, to = {{p.x, p.y, p.z}}, {[n] = true}, 0, n, other
          while to and len < 60 and #way < 12 do
            local f, q = positions[from], positions[to]
            local fx, fy = q.x - f.x, q.y - f.y
            local fl = sqrt(fx * fx + fy * fy)
            way[#way + 1], been[to], len = {q.x, q.y, q.z}, true, len + fl
            local best, bestDot = nil, 0.6 -- on as straight as it goes
            for next, e in pairs(graph[to] or {}) do
              local r = positions[next]
              if r and not been[next] and not used[next] and (e.drivability or 1) >= 0.25 then
                local gx, gy = r.x - q.x, r.y - q.y
                local dot = (gx * fx + gy * fy) / max(0.01, fl * sqrt(gx * gx + gy * gy))
                if dot > bestDot then best, bestDot = next, dot end
              end
            end
            from, to = to, best
          end
          if len >= 26 then
            local e, ex, ey = roadline.at(way, 14)
            if abs(ex * rx + ey * ry) / rl < 0.7 then -- it really comes from the side
              for _, back in ipairs(WAIT) do
                if back + 2 <= len then
                  local w, wx, wy = roadline.at(way, back)
                  if free(w.x, w.y, w.z) and not seen(w.x, w.y, w.z) then
                    local list = {{w.x, w.y, w.z}}
                    for m = back - 6, 5, -6 do local q = roadline.at(way, m); list[#list + 1] = {q.x, q.y, q.z} end
                    list[#list + 1] = {p.x, p.y, p.z}
                    list[#list + 1] = {p.x - ex * 14, p.y - ey * 14, p.z}
                    found[#found + 1] = {x = p.x, y = p.y, z = p.z, at = at, points = list, reach = back, dx = -wx, dy = -wy, inX = -ex, inY = -ey, d = d}
                    break
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  if found[1] then return found[1 + math.floor((random and random() or 0) * #found * 0.999)] end
end

-- what to send next at this heat; returns 'block', 'spikes', 'side', 'chaser' or nil
function M.pick(plan, random)
  local kinds, total = {{'block', plan.block or 0}, {'spikes', plan.spikes or 0}, {'side', plan.side or 0}, {'chaser', plan.chaser or plan.block or 0}}, 0 -- interceptors as often as the two other roadblocks together
  for _, k in ipairs(kinds) do total = total + k[2] end
  if total <= 0 then return end
  local at = random() * total
  for _, k in ipairs(kinds) do
    if at < k[2] then return k[1] end
    at = at - k[2]
  end
end

return M
