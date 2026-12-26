-- The order at junctions: one mind per junction (a "place" of trafficroads.lua, close junctions are one), and turns a real car can drive.
-- Plain maths and no game calls.
-- Who comes asks (Junction.ask). The place knows who is inside, who waits since when and where their ways cross. It lets in: several at once if
-- they do not cross, 2 to 4 of one road in a row, else whoever came first. Nobody goes in who could not get out again.
-- An arc: the turn as one curve over as many pieces of road as it needs, from the own lane into the right lane of the exit. The pieces at a
-- junction are often shorter than a car, so a curve inside two of them would be tighter than any car can turn.

local roads = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
if jit then jit.off(true, true) end -- as in trafficmind.lua
local M = {}

local sqrt, abs, min, max, floor, tan, acos, sin = math.sqrt, math.abs, math.min, math.max, math.floor, math.tan, math.acos, math.sin
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local RADIUS = 6.3   -- m: a car turns this tight without trouble
local GRIP = 3       -- m/s2, as in trafficroads.lua
local BODY = 2.3     -- m between two ways: closer than that and they cross
local BACK = {20, 45} -- m before the end of its road from where a way is looked at, on a road with both directions and on a one-way one: slip roads run beside the motorway for a while
local ROOM = 3       -- m: somebody who stands behind the junction leaves this much free
M.HOLD = 25          -- s: then somebody may go in although something stands in the exit, alone

---------------------------------------------------------------------------------------------------
-- Turns
---------------------------------------------------------------------------------------------------

local function curve(a, t) -- place and direction, t = 0 to 1
  local r = 1 - t
  local b0, b1, b2, b3 = r * r * r, 3 * r * r * t, 3 * r * t * t, t * t * t
  local hx = r * r * (a.x1 - a.x0) + 2 * r * t * (a.x2 - a.x1) + t * t * (a.x3 - a.x2)
  local hy = r * r * (a.y1 - a.y0) + 2 * r * t * (a.y2 - a.y1) + t * t * (a.y3 - a.y2)
  local len = sqrt(hx * hx + hy * hy)
  if len < 1e-4 then hx, hy, len = a.hx, a.hy, 1 end
  return b0 * a.x0 + b1 * a.x1 + b2 * a.x2 + b3 * a.x3, b0 * a.y0 + b1 * a.y1 + b2 * a.y2 + b3 * a.y3, a.z0 + (a.z3 - a.z0) * t, hx / len, hy / len
end
local function at(a, u) -- the same by the share of its length, so that nobody jumps ahead in the middle of a turn
  if a.px then -- a way round something: many short straight bits
    local q = clamp(u, 0, 1) * (a.n - 1)
    local i = min(a.n - 1, floor(q) + 1)
    local t = q - i + 1
    local hx, hy = a.dx[i] + (a.dx[i + 1] - a.dx[i]) * t, a.dy[i] + (a.dy[i + 1] - a.dy[i]) * t
    local len = max(1e-3, sqrt(hx * hx + hy * hy))
    return a.px[i] + (a.px[i + 1] - a.px[i]) * t, a.py[i] + (a.py[i + 1] - a.py[i]) * t, a.z0 + (a.z3 - a.z0) * u, hx / len, hy / len
  end
  local l = a.l
  local want = u * a.len
  for i = 1, 8 do
    if want <= l[i] or i == 8 then
      local from = i > 1 and l[i - 1] or 0
      return curve(a, (i - 1 + clamp((want - from) / max(1e-3, l[i] - from), 0, 1)) / 8)
    end
  end
end
function M.beside(a, u) -- the same for somebody who goes round something on it
  local x, y, z, hx, hy = at(a, u)
  return x + hy * a.off, y - hx * a.off, z, hx, hy
end

local function bow(a, x, y, z, hx, hy) -- from here to the end it already has
  local rx, ry = a.x3 - x, a.y3 - y
  local chord = sqrt(rx * rx + ry * ry)
  local angle = max(0.3, acos(clamp(hx * a.hx + hy * a.hy, -1, 1)))
  local k = chord * min(0.66, 0.667 * tan(angle / 4) / sin(min(angle, 3) / 2))
  a.x0, a.y0, a.z0, a.x1, a.y1, a.x2, a.y2 = x, y, z, x + hx * k, y + hy * k, a.x3 - a.hx * k, a.y3 - a.hy * k
  local len, px, py, ox, oy, tight = 0, x, y, hx, hy, 60
  local l = a.l
  if not l then l = {} a.l = l end
  for i = 1, 8 do
    local qx, qy, _, dx, dy = curve(a, i / 8)
    local way = sqrt((qx - px) ^ 2 + (qy - py) ^ 2)
    len = len + way
    l[i] = len
    tight = min(tight, way / max(1e-3, abs(ox * dy - oy * dx)))
    px, py, ox, oy = qx, qy, dx, dy
  end
  a.len, a.speed = max(1, len), clamp(sqrt(GRIP * tight), 3, 13)
end

-- a place `metres` further along the pieces e, plan[1], plan[2]..., without any arc
local function further(d, metres, lat)
  local e, prev, s, i = d.e, d.straight ~= d.e and d.prev or nil, d.s + metres, 0
  while s > e.len and d.plan[i + 1] do
    s, prev, i = s - e.len, e, i + 1
    e = d.plan[i]
  end
  return roads.pose(prev, e, d.plan[i + 1], s, lat)
end
M.further = further

-- d.arc = its next sharp turn, once that is close
function M.look(d)
  if d.arc or d.backing or d.turnWay or d.swing then return end
  local plan, e, base, i = d.plan, d.e, d.e.len - d.s, 1
  while true do
    local f = plan[i]
    if not f or base > 28 + d.v * d.v / 5 or f == e.back then return end
    if roads.straight(e, f) < 0.82 then break end
    e, base, i = f, base + f.len, i + 1
  end
  if base < 0.5 then return end
  local first, total, j = e, base, i
  while plan[j + 1] and plan[j].len < 7 and plan[j + 1] ~= plan[j].back and roads.straight(plan[j], plan[j + 1]) < 0.94 do
    total, j = total + plan[j].len, j + 1
  end
  local out = plan[j]
  local fx, fy = roads.dir(first, first.len)
  local ox, oy = roads.dir(out, 0)
  local angle = acos(clamp(fx * ox + fy * oy, -1, 1))
  local right = fx * oy - fy * ox < 0
  local lat = d.round and d.side or roads.line(i > 2 and plan[i - 2] or i == 2 and d.e or d.prev, first, plan[i], first.len, d.lane) + d.wobble
  local radius = max(RADIUS, d.length * 1.3)
  local cut = clamp((radius + (right and lat or -lat)) * tan(min(angle, 2.3) / 2), 3.5, 14)
  local start = base - cut
  if start > 10 + d.v * d.v / 5 then return end
  -- where it ends: in the lane of the exit
  local g, s, k = out, cut, j
  while s > g.len and plan[k + 1] and plan[k + 1] ~= g.back and roads.straight(g, plan[k + 1]) > 0.82 do s, k = s - g.len, k + 1 g = plan[k] end
  if s > g.len * 0.95 then cut, s = cut - (s - g.len * 0.95), g.len * 0.95 end
  if cut < 1 then return end
  local a = d.bow
  if not a then a = {} d.bow = a end
  a.lat = roads.line(k > 1 and plan[k - 1] or first, g, plan[k + 1], s, d.lane) + d.wobble
  a.x3, a.y3, a.z3 = roads.point(g, s, a.lat)
  a.hx, a.hy = roads.dir(g, s)
  a.on, a.half, a.t, a.off = false, false, 0, 0
  if start < 0.3 then start = 0 end
  a.at, a.way = d.odo + start, total + cut - start
  if start == 0 and d.x then bow(a, d.x, d.y, d.z, d.hx, d.hy) else bow(a, further(d, start, lat)) end
  d.arc = a
end

-- it is where the turn begins: from where it really is
function M.begin(d)
  local a = d.arc
  a.way = max(1, a.way - (d.odo - a.at))
  a.on, a.at, a.t = true, d.odo, 0
  if d.x and (d.x - a.x0) ^ 2 + (d.y - a.y0) ^ 2 < 16 then bow(a, d.x, d.y, a.z0, d.hx, d.hy) end
end

-- how far along the curve is a real car? Returns t, and how far it is beside it (to the right)
function M.track(a, x, y)
  local best, bestT, side = 1e9, a.t, 0
  for i = -1, 6 do
    local t = clamp(a.t + i * 0.04, 0, 1)
    local px, py, _, hx, hy = at(a, t)
    local d2 = (x - px) ^ 2 + (y - py) ^ 2
    if d2 < best then best, bestT, side = d2, t, (x - px) * hy - (y - py) * hx end
  end
  return bestT, side, best
end

---------------------------------------------------------------------------------------------------
-- Ways through a junction, and where they cross
---------------------------------------------------------------------------------------------------

local ghost = {plan = {}, lane = 1, wobble = 0, v = 0, length = 4.5, width = 1.9, odo = 0}
-- the way from piece e over plan[i...k]. Points every 1.5 m with how far they are from the end of e
local function movement(e, plan, i, k, lane, only) -- only: this one piece instead
  local out = only or plan[k]
  lane = min(lane or 1, #e.lanes)
  if not e.moves then e.moves = {} end
  local all = e.moves[lane] -- every lane has its own way: one for all of them let cars in across somebody who came in the other lane
  if not all then all = {} e.moves[lane] = all end
  local m = all[out]
  if m then return m end
  local d = ghost
  for n = #d.plan, 1, -1 do d.plan[n] = nil end
  for n = i, k do d.plan[#d.plan + 1] = only or plan[n] end
  d.e, d.prev, d.arc, d.x, d.round, d.lane = e, nil, nil, nil, nil, lane
  local back = min(BACK[e.two and 1 or 2], e.len)
  d.s = e.len - back
  d.lat, d.odo = roads.lane(e, d.s, d.lane), 0
  M.look(d)
  local a = d.arc
  local past = 0
  for n = i, k - 1 do past = past + plan[n].len end
  m = {from = e, out = out, past = past, cross = {}, n = 0}
  local way = back + past + min(10, out.len)
  local x, y
  for q = 0, floor(way / 1.5) do
    local r = q * 1.5
    if a and r >= a.at and r <= a.at + a.way then x, y = at(a, (r - a.at) / a.way)
    else
      local lat = a and r > a.at and a.lat or d.lat
      if not a and r > back then lat = roads.lane(out, 0, d.lane) end
      x, y = further(d, r, lat)
    end
    m.n = m.n + 1
    m[m.n * 3 - 2], m[m.n * 3 - 1], m[m.n * 3] = x, y, r - back
  end
  all[out] = m
  return m, true
end

-- Do two ways cross? Returns where the first one gets there and where it is out of it again, in metres from the end of its road, and the same
-- for the second one
local function crossing(m, o)
  if m.from == o.from then return end
  local c = m.cross[o]
  if c == nil then
    c = false
    for i = 1, m.n do
      local x, y, r = m[i * 3 - 2], m[i * 3 - 1], m[i * 3]
      for k = 1, o.n do
        if (o[k * 3 - 2] - x) ^ 2 + (o[k * 3 - 1] - y) ^ 2 < BODY * BODY then
          local q = o[k * 3]
          if not c then c = {r, r, q, q}
          else c[2] = max(c[2], r) c[3], c[4] = min(c[3], q), max(c[4], q) end
        end
      end
    end
    m.cross[o] = c
    o.cross[m] = c and {c[3], c[4], c[1], c[2]} or false
  end
  return c or nil
end

-- Who waits must not stand where the others turn: the line of a road moves back when a new way across it is known
local function known(place, m)
  local ways = place.ways
  if not ways then ways = {} place.ways = ways end
  for i = 1, #ways do
    local o = ways[i]
    local c = o.out ~= m.from.back and m.out ~= o.from.back and crossing(m, o) or nil
    if c then
      local far = -BACK[2] - 1 -- roads that meet at a flat angle touch long before the node: 14 m and more
      if c[1] < 0 and c[1] > far then m.from.setback = max(m.from.setback or 0, 0.5 - c[1]) end
      if c[3] < 0 and c[3] > far then o.from.setback = max(o.from.setback or 0, 0.5 - c[3]) end
    end
  end
  ways[#ways + 1] = m
end

---------------------------------------------------------------------------------------------------
-- The order
---------------------------------------------------------------------------------------------------

local function parked(o) -- it will not drive on by itself
  o = o.of or o
  return o.mode == nil and o.kind ~= 'me' or o.mode == 'wreck' or o.mode == 'park' or o.mode == 'wait' or o.hopeless
end

-- is there room for it behind the junction, together with those who are on their way there? nil = yes, else who stands there
local function full(mind, d, place, k)
  local need = d.length + ROOM
  local out = d.plan[k]
  for o in pairs(place.inside) do
    if o ~= d and o.into == out and not (o.e == out and o.s > o.length / 2 + 1) then need = need + o.length + ROOM end
  end
  local base, i, e = 0, k, out
  while e and base < need do
    local list = mind.lists[e]
    if list then
      local lane = roads.lane(e, e.len * 0.5, min(d.lane, #e.lanes))
      for n = 1, #list do
        local o = list[n]
        if o ~= d and o.of ~= d and o.v < 3 and abs(o.lat - lane) < (o.width + d.width) / 2 - 0.1 and base + o.s - o.length / 2 < need then return o.of or o end
      end
    end
    base, i = base + e.len, i + 1
    e = d.plan[i]
  end
end

-- somebody drives before us in our lane and has not been let in yet: then it is his turn first, however slow he is
local function before(mind, d, place, i)
  local e, base = d.e, -d.s
  for n = 0, i - 1 do
    if n > 0 then e = d.plan[n] end
    local list = mind.lists[e]
    for q = 1, #(list or '') do
      local o = list[q]
      if o.n and o ~= d and not o.of and o.hold ~= place and base + o.s > 0.5 and abs(o.lat - d.lat) < 1.5 and (o.mode == 'drive' or o.mode == 'aside' or o.mode == 'pull') then return o end
    end
    base = base + e.len
  end
end

---------------------------------------------------------------------------------------------------
-- Round whatever stands in the middle: it is a thing in the way, not somebody who takes part
---------------------------------------------------------------------------------------------------

local STANDS = 4 -- s
-- everything that stands on the junction for longer: the player, wrecks, cars somebody has left there. Into place.obst, looked at twice a second
local function obstacles(mind, place)
  if place.obstAt and mind.time - place.obstAt < 0.5 then return place.obst end
  place.obstAt = mind.time
  if not place.reach then
    place.reach = 0
    for i = 1, #place.nodes do local n = place.nodes[i] place.reach = max(place.reach, sqrt((n.x - place.x) ^ 2 + (n.y - place.y) ^ 2) + 13) end
    place.obst = {}
  end
  local list, n, r2 = place.obst, 0, place.reach ^ 2
  for i = 1, #mind.things do
    local t = mind.things[i]
    if t.standsAt and mind.time - t.standsAt > STANDS and (t.x - place.x) ^ 2 + (t.y - place.y) ^ 2 < r2 and abs(t.z - (place.nodes[1].z)) < 5 then n = n + 1 list[n] = t end
  end
  for i = 1, #mind.wrecks do
    local o = mind.wrecks[i]
    if (o.x - place.x) ^ 2 + (o.y - place.y) ^ 2 < r2 and abs(o.z - (place.nodes[1].z)) < 5 then n = n + 1 list[n] = o end
  end
  for i = n + 1, #list do list[i] = nil end
  return list
end

function M.blocked(mind, place) return #obstacles(mind, place) > 0 end

local function boxes(x, y, dx, dy, l, w, o, grow) -- does this body touch o?
  local ox, oy, ol, ow = o.dx or o.hx, o.dy or o.hy, (o.long or o.wreckLong or o.length) / 2 + grow, (o.wide or o.wreckWide or o.width) / 2 + grow
  local rx, ry = o.x - x, o.y - y
  local far = l + w + ol + ow
  if rx * rx + ry * ry > far * far then return false end
  local c, s = abs(dx * ox + dy * oy), abs(dx * oy - dy * ox)
  return abs(rx * dx + ry * dy) < l + ol * c + ow * s and abs(rx * dy - ry * dx) < w + ol * s + ow * c
    and abs(rx * ox + ry * oy) < ol + l * c + w * s and abs(rx * oy - ry * ox) < ow + l * s + w * c
end

local function onRoad(d, place, x, y) -- junctions are wide: any of its roads will do, and the ground round its nodes
  local side = d.width / 2 - 0.5 -- half a metre of the verge
  for i = 1, #place.nodes do
    local n = place.nodes[i]
    if (n.x - x) ^ 2 + (n.y - y) ^ 2 < (max(n.r, 3) + 1.5) ^ 2 then return true end
    for k = 1, #n.out do
      local e = n.out[k]
      local s, lat = roads.project(e, x, y)
      if s > -3 and s < e.len + 3 and abs(lat) + side < roads.half(e, s) then return true end
    end
  end
  for i = 0, #d.plan do
    local e = i == 0 and d.e or d.plan[i]
    local s, lat = roads.project(e, x, y)
    if s > -3 and s < e.len + 3 and abs(lat) + side < roads.half(e, s) then return true end
  end
  return false
end

local STEP = 1.25
local bx, by, bdx, bdy, qx, qy, still = {}, {}, {}, {}, {}, {}, {}
-- Is something in the way of d on its way over the junction, and is there a way round it? Returns 'clear', or a new way for d.arc, or nil: none
function M.around(mind, d, place, must) -- must: a way in any case, also if it is clear as it is
  local list = obstacles(mind, place)
  if #list == 0 then return 'clear' end
  local n = 0
  for i = 0, 29 do -- the way it would drive
    local x, y, _, hx, hy = mind:ahead(d, i * STEP)
    n = n + 1
    bx[n], by[n], bdx[n], bdy[n] = x, y, hx, hy
  end
  local l, w = d.length / 2, d.width / 2
  local first, last, close
  for i = 1, n do
    for k = 1, #list do
      local o = list[k]
      if o ~= d and boxes(bx[i], by[i], bdx[i], bdy[i], l, w, o, 0.9) then
        close = true
        if boxes(bx[i], by[i], bdx[i], bdy[i], l, w, o, 0.3) then first, last = first or i, i end
      end
    end
  end
  if not close and not must then return 'clear' end
  if not first then first, last = 2, n - 7 end -- just past it
  if last > n - 5 then return nil end
  -- whoever stands about there has to be left alone as well
  local m = 0
  for k = 1, #list do if list[k] ~= d then m = m + 1 still[m] = list[k] end end
  local things = m
  for i = 1, #mind.drivers do
    local o = mind.drivers[i]
    local listed = false -- the list is up to half a second old: one that has just become a wreck was on neither, and the way round led through it
    if o.mode == 'wreck' then for k = 1, things do listed = listed or still[k] == o end end
    if o ~= d and o.x and not o.unseen and o.v < 1 and not listed and (o.x - d.x) ^ 2 + (o.y - d.y) ^ 2 < 1600 and (o.x - d.x) * d.hx + (o.y - d.y) * d.hy > 0 then m = m + 1 still[m] = o end
  end
  for i = m + 1, #still do still[i] = nil end
  local steep = d.real and 0.55 or 0.8
  for try = 0, 21 do -- 0: it is just enough room as it is
    local off = try == 0 and 0 or floor((try + 1) / 2) * 0.5 * (try % 2 == 1 and mind.side or -mind.side)
    local up, down, ok = max(2, first - 1), last + 1, true
    if abs(off) > steep * (up - 1) * STEP then ok = false end
    local back = max(4, floor(abs(off) / 0.5 / STEP + 0.5)) -- so many bits until it is in its lane again
    local stop = min(n, down + back + 2)
    if stop - down < 4 then ok = false end
    if ok then
      for i = 1, stop do
        local k = i < up and (i - 1) / (up - 1) or i <= down and 1 or max(0, 1 - (i - down) / min(back, stop - down))
        k = k * k * (3 - 2 * k) * off
        qx[i], qy[i] = bx[i] + bdy[i] * k, by[i] - bdx[i] * k
      end
      for i = 1, stop do
        local a, b = max(1, i - 1), min(stop, i + 1)
        local hx, hy = qx[b] - qx[a], qy[b] - qy[a]
        local len = max(1e-3, sqrt(hx * hx + hy * hy))
        hx, hy = hx / len, hy / len
        if i > 1 then
          if not onRoad(d, place, qx[i], qy[i]) then ok = false break end
          for k = 1, m do if boxes(qx[i], qy[i], hx, hy, l, w, still[k], k <= things and 0.2 or 0.1) then ok = false break end end
          if not ok then break end
        end
      end
    end
    if ok then
      local a = {px = {}, py = {}, dx = {}, dy = {}, n = stop, avoid = {}, way = 0, len = 0, z0 = d.z}
      for i = 1, stop do
        a.px[i], a.py[i] = qx[i], qy[i]
        local p, q = max(1, i - 1), min(stop, i + 1)
        a.dx[i], a.dy[i] = qx[q] - qx[p], qy[q] - qy[p]
        if i > 1 then a.len = a.len + sqrt((qx[i] - qx[i - 1]) ^ 2 + (qy[i] - qy[i - 1]) ^ 2) end
      end
      for k = 1, m do a.avoid[still[k]] = true end
      local q, c = (stop - 1) * STEP, d.arc -- the same end in metres along the road
      if c then
        local start = c.on and -(d.real and c.t * c.len or d.odo - c.at) or c.at - d.odo
        local with = clamp(q - start, 0, c.len) - max(0, -start)
        q = q + with * (c.way / c.len - 1)
      end
      a.way, a.lat = q, c and c.lat or d.lat
      local _, _, z = mind:ahead(d, (stop - 1) * STEP)
      a.z3, a.speed, a.at, a.t, a.on, a.off, a.half = z, 3, d.odo, 0, true, 0, false
      return a
    end
  end
end

local function detours(m, a) -- does this way cross somebody's way round?
  for i = 1, m.n do
    if m[i * 3] > -5 then
      for k = 1, a.n do if (m[i * 3 - 2] - a.px[k]) ^ 2 + (m[i * 3 - 1] - a.py[k]) ^ 2 < BODY * BODY then return true end end
    end
  end
  return false
end

-- somebody drives where this way round leads, also one who has left the junction already: he comes towards us
local function comesAlong(mind, d, a)
  for i = 1, #mind.drivers do
    local o = mind.drivers[i]
    if o ~= d and o.x and o.v >= 1 and not o.unseen and (o.x - d.x) ^ 2 + (o.y - d.y) ^ 2 < 900 and o.hx * d.hx + o.hy * d.hy < 0.5 then
      for q = 0, 3 do
        local x, y = o.x + o.hx * o.v * q * 0.6, o.y + o.hy * o.v * q * 0.6
        for k = 1, a.n do if (x - a.px[k]) ^ 2 + (y - a.py[k]) ^ 2 < BODY * BODY then return o end end
      end
    end
  end
end

function M.meets(d, place, a, mind) -- somebody from another road is driving there just now (those who stand are looked at in M.around)
  for o in pairs(place.inside) do if o ~= d and o.from ~= d.from and o.v >= 1 and o.way and detours(o.way, a) then return true end end
  return mind ~= nil and comesAlong(mind, d, a) ~= nil
end

local function hits(m, x, y, reach) -- does this way come close to that point, behind the line?
  for i = 1, m.n do
    if m[i * 3] > -4 and (m[i * 3 - 2] - x) ^ 2 + (m[i * 3 - 1] - y) ^ 2 < reach * reach then return true end
  end
  return false
end

local function heading(t, x, y, reach, fast) -- somebody fast on the way to this place
  local rx, ry = x - t.x, y - t.y
  local dist = sqrt(rx * rx + ry * ry)
  return t.speed > fast and dist < reach and rx * t.dx + ry * t.dy > dist * 0.85
end

-- The player and the police do not wait for anybody: whoever they would hit stays out
local function dangers(mind, d, place, m, wait)
  for i = 1, #mind.things do
    local t = mind.things[i]
    local rx, ry = d.x and t.x - d.x or 0, d.x and t.y - d.y or 0
    if t.kind == 'cop' and t.siren or t.kind == 'me' or t.race then
      local behind = d.x and rx * d.hx + ry * d.hy < 0 and t.dx * d.hx + t.dy * d.hy > 0.7 -- comes up behind us: then on, out of its way
      if not behind and abs(t.x - place.x) < 160 and abs(t.y - place.y) < 160 then
        if t.kind == 'cop' then
          if heading(t, place.x, place.y, 130, 8) then return 'police', t end
        elseif heading(t, place.x, place.y, t.speed * 3.5, 16) and not d.blind then return 'player', t end
        if t.speed > 1.5 and wait < 12 then -- slowly over the junction: only those whose way it comes across
          for k = 0, 4 do
            local far = t.speed * k * 0.6
            if hits(m, t.x + t.dx * far, t.y + t.dy * far, 2.8) then return t.kind == 'me' and 'player' or 'police', t end
          end
        elseif t.speed <= 1.5 and not (t.standsAt and mind.time - t.standsAt > STANDS) and hits(m, t.x, t.y, 2.3) then return 'player', t end -- if it stays there it is something to drive round
      end
    end
  end
end

-- May d go in? d.plan[i...k] is its way through, line = metres to where it would stop, wait = s since it asked.
-- Returns true, or false, why, who
local function may(mind, d, place, i, k, line, wait)
  local m, new = movement(d.askFrom, d.plan, i, k, d.lane)
  if new then known(place, m) end
  d.way = m
  local why, who = dangers(mind, d, place, m, wait)
  if why then return false, why, who end
  local alone = next(place.inside) == nil
  local first = before(mind, d, place, i)
  if first then return false, 'behind', first end -- it asks for nothing yet: nobody has to wait for it
  local list, round = obstacles(mind, place), nil
  if #list > 0 and d.x and line < 9 then -- something stands there: only with a way round it
    if d.v > 4 then return false, 'looks', list[1] end
    if not d.tryAt or mind.time > d.tryAt then
      d.tryAt = mind.time + 0.7
      d.found = M.around(mind, d, place)
      if not d.found and wait > 5 then place.tight, place.tightFor = mind.time, d end
    end
    round = d.found
    if not round then return false, 'no way round', list[1] end
    if round ~= 'clear' then
      for o in pairs(place.inside) do if o ~= d and o.from ~= d.askFrom then return false, 'inside', o end end -- one road after the other
      d.found, d.tryAt = nil, nil
      round = M.around(mind, d, place) -- from where it stands now
      if not round then return false, 'no way round', list[1] end
      local o = round ~= 'clear' and comesAlong(mind, d, round)
      if o then return false, 'inside', o end
    end
  elseif #list > 0 then return false, 'looks', list[1] end
  for o in pairs(place.inside) do if o ~= d and o.from ~= d.askFrom and o.arc and o.arc.px and detours(m, o.arc) then return false, 'inside', o end end
  local block = full(mind, d, place, k)
  for q = 1, #list do if block == list[q] then block = nil end end
  if block and not (alone and wait > (parked(block) and 9 or M.HOLD)) then return false, 'no room', block end
  -- those inside: their ways are theirs until they are through
  for o in pairs(place.inside) do
    if o ~= d and o.way and not (o.hopeless and wait > 12) then
      local c = crossing(m, o.way)
      if c then
        local gone = o.odo - (o.holdFrom or o.odo) -- metres from the end of its road
        local left = c[4] - gone + (o.length + 1) / 2
        if left > 0 then
          local there, his = (line + c[1] + 3) / max(3.5, d.v), left / max(0.5, o.v)
          if o.into == d.askInto then -- the same exit: he has it until he is on it, whether there is room behind him is asked above
            if gone < o.way.past + o.length / 2 + 1 then return false, 'inside', o end
          elseif o.v < 2 or his + 1.5 + d.gap * 0.15 > there then return false, 'inside', o end
        end
      end
    end
  end
  -- those who wait: first come, first served, but the bigger road counts for a few seconds, and some let others go first
  local row = place.row
  local inRow = row == d.askFrom and place.rowLeft > 0 and mind.time - place.rowAt < 3.5
  local mine = d.asked - (inRow and 8 or 0) - d.askFrom.limit * 0.15 + (d.gap - 2.7) * 0.6
  for o in pairs(place.asks) do
    if o ~= d and o.way and o.askedAt and mind.time - o.askedAt < 0.5 and o.may then -- it only waits for its turn
      local c = crossing(m, o.way)
      if c then
        local his = o.asked - (row == o.askFrom and place.rowLeft > 0 and mind.time - place.rowAt < 3.5 and 8 or 0) - o.askFrom.limit * 0.15 + (o.gap - 2.7) * 0.6
        if (his < mine or his == mine and o.n < d.n) and (line < 6 or o.askLine < line + 8) then return false, 'first', o end
      end
    end
  end
  if round and round ~= 'clear' then d.arc = round end
  return true
end

function M.leave(d)
  if d.hold then d.hold.inside[d] = nil d.hold = nil end
end
function M.forget(d) -- it does not want to go there any more
  if d.asks then d.asks.asks[d] = nil d.asks = nil end
  d.may = nil
end

-- Its exit is shut and will be for a while: another one, if it is free. Only those who have no goal
local function otherExit(mind, d, place, i)
  if d.goal or d.route or d.kept or d.seek then return false end
  local from, old = d.askFrom, d.plan[i]
  local outs, best = from.b.out, nil
  for n = 1, #outs do
    local f = outs[n]
    if f ~= old and f ~= from.back and #f.b.out > 0 and f.len > 4 and from.dx * f.dx + from.dy * f.dy > -0.75 and (not best or mind.random() < 0.5) then
      local list, shut = mind.lists[f], false
      local m = movement(from, d.plan, i, i, d.lane, f)
      local list2 = obstacles(mind, place)
      for q = 1, #list2 do if hits(m, list2[q].x, list2[q].y, 2.3) then shut = true end end
      for q = 1, #(list or '') do if list[q].v < 1.5 and list[q].lat * mind.side > -0.5 and list[q].s < d.length + 9 then shut = true end end
      if not shut then best = f end
    end
  end
  if not best then return false end
  for n = #d.plan, i, -1 do d.plan[n] = nil end
  d.plan[i] = best
  mind:plan(d)
  d.arc = nil
  return true
end

-- d wants through the junction that begins behind plan piece i - 1 (e = the piece before it), base = metres to that node.
-- Returns nil if it may, else metres to where it has to stop. isIn: it stands in the middle already, then it is one of those inside
function M.ask(mind, d, e, i, base, line, isIn)
  local place = e.b.place
  local k, past = i, 0
  local far = 0
  for n = i, 14 do -- the first piece that leads out of it. A bend between two of its nodes is not the way out
    if not d.plan[n] and not mind:longer(d) then break end
    if d.plan[n].b.place == place then
      k, past, far = n + 1, past + far + d.plan[n].len, 0
    else
      far = far + d.plan[n].len
      if far > 40 or #d.plan[n].b.out > 2 then break end
    end
  end
  k = min(k, #d.plan)
  d.askFrom, d.askInto, d.askLine = e, d.plan[k], line
  if not place.asks then place.asks, place.rowLeft, place.rowAt = {}, 0, 0 end
  if d.asks ~= place then
    M.forget(d)
    d.asks, d.asked = place, mind.time
    d.blind = mind.random() < 0.15 -- some just do not look
    place.asks[d] = d.asked
  end
  d.askedAt = mind.time
  if not isIn and #obstacles(mind, place) > 0 then line = line - (place.tight and mind.time - place.tight < 15 and place.tightFor ~= d and 9 or 5) end -- they stop further away, so that there is room to drive round it
  local wait = mind.time - d.asked + ((d.wild or d.urgent) and 3 or 0)
  local ok, why, who = true, nil, nil
  if isIn then d.way = movement(e, d.plan, i, k, d.lane) else ok, why, who = may(mind, d, place, i, k, line, wait) end
  d.may = ok or why == 'first' or why == 'inside'
  if ok then
    M.leave(d)
    M.forget(d)
    if isIn then -- it is nobody's turn
    elseif place.row == e and mind.time - place.rowAt < 6 then place.rowLeft = place.rowLeft - 1
    else place.row, place.rowLeft = e, 1 + d.n % 3 end
    if not isIn then place.rowAt = mind.time end
    place.inside[d], d.hold, d.from, d.into = true, place, e, d.plan[k]
    d.holdFrom = d.odo + base
    d.holdEnd = d.odo + base + past + max(d.plan[k].a.r, 3) + d.length
    return
  end
  if (why == 'no room' or why == 'no way round') and wait > 7 + d.n % 6 and d.v < 0.5 and mind.time > (d.otherAt or 0) then
    d.otherAt = mind.time + 5
    if otherExit(mind, d, place, i) then
      M.forget(d)
      mind:tell(d, 'its exit is shut, takes another one')
    elseif why == 'no way round' and wait > 20 then mind:turnAway(d) end
  elseif why ~= 'behind' and d.halted and mind.time - d.halted > 45 and d.v < 0.5 and mind.time > (d.otherAt or 0) then -- whatever it is, that is long enough
    d.otherAt = mind.time + 5
    if otherExit(mind, d, place, i) then M.forget(d) else mind:turnAway(d) end
  end
  d.why, d.whom = why, who
  return max(0, line)
end

---------------------------------------------------------------------------------------------------
-- Past a wreck in turns: whoever waits behind it asks for the other lane, those who come the other way stop well before it and let 2 to 4 past
---------------------------------------------------------------------------------------------------

function M.gate(mind, d, o) -- d wants round o and cannot, somebody comes
  local g, now = o.gate, mind.time
  if not g then
    g = {rest = 0}
    o.gate = g
  end
  if not g.listed then g.listed, g.o, g.open = true, o, false mind.gates[#mind.gates + 1] = g end
  g.asked = now
  if not g.open and now > g.rest then
    g.open, g.till, g.left = true, now + 14, 2 + d.n % 3
    g.x, g.y, g.dx, g.dy, g.long = o.x, o.y, d.e.dx, d.e.dy, o.length
  end
end

function M.passes(o, now) -- one more has set off round it
  local g = o.gate
  if not g or not g.open then return end
  g.left = g.left - 1
  if g.left <= 0 then g.open, g.rest = false, now + 9 end
end

function M.tidyGates(mind)
  local now = mind.time
  for i = #mind.gates, 1, -1 do
    local g = mind.gates[i]
    if g.open and (now > g.till or now - g.asked > 6 and g.left > 0) then g.open, g.rest = false, now + 9 end
    if now - g.asked > 20 then g.listed = nil table.remove(mind.gates, i) end
  end
end

function M.yields(mind, d) -- metres to where it stops for them, or nil
  for i = 1, #mind.gates do
    local g = mind.gates[i]
    if g.open and d.hx * g.dx + d.hy * g.dy < -0.6 then
      local rx, ry = g.x - d.x, g.y - d.y
      local fwd = rx * d.hx + ry * d.hy
      local stop = fwd - (g.long + d.length) / 2 - 18
      if stop < 45 and stop > d.v * d.v / 6 - 0.5 and abs(rx * d.hy - ry * d.hx) < 8 then return max(0, stop), g.o end
    end
  end
end

-- for the log
function M.order(d)
  local place = d.asks
  if not place then return '' end
  local inside, waits = nil, 0
  for o in pairs(place.inside) do inside = (inside and inside .. ' ' or '') .. '#' .. tostring(o.key) end
  for _ in pairs(place.asks) do waits = waits + 1 end
  return string.format(', junction: %s inside, %d wait', inside or 'nobody', waits)
end

return M
