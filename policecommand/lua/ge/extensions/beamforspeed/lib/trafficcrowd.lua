-- Who lives on this map, where they are when nobody is near them, and which of them have to be real cars.
-- Everybody is made once at the start and stays until the end. Far from the player they only move along the roads, a few per frame.
-- Nothing comes or goes within M.CALM metres of the player: whoever gets a body or loses it does so further away. One exception: when the
-- streets are too empty somebody may start nearer, but only where a house or a hill hides the place (see Crowd:refill).
-- Plain maths and no game calls.

local roads = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
if jit then jit.off(true, true) end -- a steady cost: this much branching makes the compiler start over and over (measured: 0.4 ms per frame like this, 2 ms with it)
local M = {}

local sqrt, abs, min, max, floor, ceil = math.sqrt, math.abs, math.min, math.max, math.floor, math.ceil
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

M.PER_KM = 12        -- drivers per km of road
M.MOST = 1000        -- on the whole map
M.LEAST = 24
M.CALM = 700         -- m: the promise. Inside of this nobody appears or vanishes
M.WAKE = 830         -- m: from here on somebody who comes closer has a copy. The rest up to CALM is for how fast everybody is
M.SLEEP = 900        -- m: from here on somebody who goes away has none
M.RING = 1500        -- m: between WAKE and here are those who come into sight next. There the streets are kept as full as they should be
M.OUT = 1700         -- m: whoever is further away than this can be used for that
M.CLEAR = 40         -- m round the player when they are put somewhere
M.SPACE = 24         -- m between two in one lane when they are placed
M.EMPTY = 0.92       -- fewer than this share of what there should be: refill() helps
M.HIDDEN = 330       -- m: behind a house or a hill somebody may start from here on
M.EDGE = 775         -- m: and from here on anywhere, they are dots
M.TURN = 0.5         -- s until everybody far away has been moved on once
M.RACERS = 14        -- one in so many is a racer
M.WILD = 0.45        -- share of them who drive like it

local Crowd = {}
Crowd.__index = Crowd

function M.new(net, mind, random)
  return setmetatable({net = net, mind = mind, random = random or math.random, all = {}, count = 0, far = {}, at = 0, keys = 0, turn = 0,
    sums = {}, metres = 0, ring = {}, ringSums = {}, ringCount = 0, ringMetres = 0, nearMetres = 0, listIn = 0, tideIn = 0, around = 100, sent = 0}, Crowd)
end

-- how much of the normal traffic there is at this speed: 1 in town, two thirds at 200 km/h in a chase.
-- share: less than 1 while the computer cannot keep up, see pace.lua
function M.density(speed, chase, share)
  local k = clamp((speed - 20) / 35, 0, 1)
  return (1 - (chase and 0.35 or 0.1) * k) * (share or 1)
end

local function metres(e) return e.two and e.len / 2 or e.len end -- both directions together are one road

---------------------------------------------------------------------------------------------------
-- Everybody
---------------------------------------------------------------------------------------------------

-- how many live here. around: so many copies there can be near the player
function Crowd:size(around)
  local edges = self.net.edges
  self.metres = 0
  for i = 1, #edges do self.metres = self.metres + metres(edges[i]) end
  roads.sums(edges, #edges, self.sums)
  self.around = around
  return floor(clamp(self.metres / 1000 * M.PER_KM, M.LEAST, M.MOST))
end

local function join(self, d) -- to those far away
  self.far[#self.far + 1] = d
  d.fi, d.last = #self.far, self.mind.time
end
local function part(self, d)
  local far, i = self.far, d.fi
  if not i then return end
  far[i] = far[#far]
  far[i].fi = i
  far[#far] = nil
  d.fi = nil
end

-- somebody new, far away at first. d.key never changes
function Crowd:add(e, s, lane, size, role, wild)
  local d = self.mind:make(e, s, lane, e.limit * 0.8, size, nil, role, wild)
  self.keys = self.keys + 1
  d.key = self.keys
  self.all[d.key], self.count = d, self.count + 1
  d.x, d.y, d.z, d.hx, d.hy = roads.pose(nil, e, d.plan[1], s, d.lat)
  join(self, d)
  return d
end
function Crowd:back(d) -- one who was away (somebody else drove the car)
  if self.all[d.key] then return end
  self.all[d.key], self.count = d, self.count + 1
  join(self, d)
end
function Crowd:drop(d) -- for good, or until back()
  if self.all[d.key] ~= d then return end
  self.all[d.key], self.count = nil, self.count - 1
  if d.fi then part(self, d) else self.mind:remove(d) end
end

function Crowd:wake(d) -- it is near now: it drives properly
  if not d.fi then return end
  part(self, d)
  if d.mode ~= 'park' and d.mode ~= 'wait' then
    d.prev = nil
    d.lat = roads.lane(d.e, d.s, d.lane) + d.wobble
    d.latWant = d.lat
    d.x, d.y, d.z, d.hx, d.hy = roads.pose(nil, d.e, d.plan[1], d.s, d.lat)
  end
  self.mind:enter(d)
end
function Crowd:sleep(d) -- and now it is far away
  if d.fi then return end
  self.mind:remove(d)
  d.gone = nil
  if d.mode ~= 'wait' and d.mode ~= 'park' then
    d.mode, d.till, d.hazard = 'drive', 0, false
    d.slow, d.side, d.round, d.passing, d.stuck, d.saw, d.heard, d.smoked, d.ease = nil, nil, nil, nil, nil, nil, nil, nil, nil
  end
  d.lost, d.offLat, d.unseen = nil, 0, nil
  join(self, d)
end

---------------------------------------------------------------------------------------------------
-- Places
---------------------------------------------------------------------------------------------------

local function badPlace(e, s) -- in the middle of a junction, or a bit of road that is none
  return e.len < 3 or e.a.junction and s < e.a.r + 8 or e.b.junction and e.len - s < e.b.r + 8
end

local function crowded(list, d, e, lane, x, y, space) -- is somebody there already?
  for i = 1, #list do
    local o = list[i]
    if o ~= d and o.x then
      local d2 = (o.x - x) ^ 2 + (o.y - y) ^ 2
      if d2 < space * space and ((o.hx or 0) * e.dx + (o.hy or 1) * e.dy > 0 and (o.e ~= e or o.lane == lane) or d2 < 9) then return true end
    end
  end
  return false
end

-- A free place between lo and hi metres from (x, y), or anywhere without x. ok(x, y, z, dx, dy): may it be there?
-- near: this close to the player others can be seen already, so keep away from them
function Crowd:place(x, y, lo, hi, tries, ok, near)
  local r, edges = self.random, self.net.edges
  for _ = 1, tries or 8 do
    local e, s
    if x then e, s = roads.pick(self.ring, self.ringSums, self.ringCount, r()) else e, s = roads.pick(edges, self.sums, #edges, r()) end
    if not e then return end
    if not badPlace(e, s) then
      local lane = floor(r() * #e.lanes) + 1
      local px, py, pz = roads.point(e, s, roads.lane(e, s, lane))
      local d2 = x and (px - x) ^ 2 + (py - y) ^ 2
      if (not x or d2 > lo * lo and d2 < hi * hi) and not (near and crowded(self.mind.drivers, nil, e, lane, px, py, M.SPACE))
        and (not ok or ok(px, py, pz, roads.dir(e, s))) then return e, s, lane end
    end
  end
end

-- the roads around the player. Now and then is enough
function Crowd:look(me, dt)
  self.listIn = self.listIn - dt
  if self.listIn > 0 then return end
  self.listIn = 1.2
  self.ringCount = self.net:near(me.x, me.y, M.RING, self.ring)
  roads.sums(self.ring, self.ringCount, self.ringSums)
  local near, ring = 0, 0
  for i = 1, self.ringCount do
    local e = self.ring[i]
    local d2 = (e.x + e.dx * e.len / 2 - me.x) ^ 2 + (e.y + e.dy * e.len / 2 - me.y) ^ 2
    if d2 < M.WAKE * M.WAKE then near = near + metres(e) elseif d2 < M.RING * M.RING then ring = ring + metres(e) end
  end
  self.nearMetres, self.ringMetres = near, ring
end

local function free(d) -- may it be put somewhere else? Not when somebody has asked something of it
  return d.role ~= 'actor' and not d.kept and not d.goal and not d.seek and d.mode ~= 'wait' and not d.named and not d.noShape
end
M.free = free

-- drivers per metre of road around the player, so that there is a copy for everybody who comes into sight
function Crowd:thick(S)
  return min(M.PER_KM / 1000, self.around * 0.8 / max(1, self.nearMetres)) * M.density(S.me.speed, S.chase, S.share)
end

function Crowd:move(d, e, s, lane) -- nobody sees it: somewhere else
  d.away = nil
  self.mind:refresh(d, e, s, lane)
  d.last = self.mind.time
end

-- far from the player. On a small map there is no such place: then it is at home until it is needed
function Crowd:send(d, me)
  self.sent = self.sent + 1
  for _ = 1, 5 do
    local e, s, lane = self:place(nil, nil, nil, nil, 3)
    if e and (e.x - me.x) ^ 2 + (e.y - me.y) ^ 2 > (M.OUT + e.len) ^ 2 then return self:move(d, e, s, lane) end
  end
  d.away = true
end

function Crowd:police() -- is a patrol near, or about to come near?
  local D, far = self.mind.drivers, self.far
  for i = 1, #D do if D[i].role == 'patrol' then return true end end
  for i = 1, #far do if far[i].role == 'patrol' and (far[i].d2 or 1e12) < M.RING * M.RING then return true end end
  return false
end

-- The streets the player comes to stay as full as they should be: somebody from the other end of the map comes here when there are too few
function Crowd:tide(S, dt)
  self.tideIn = self.tideIn - dt
  if self.tideIn > 0 then return end
  self.tideIn = 0.2
  local me, far = S.me, self.far
  if #far == 0 then return end
  local want, have, hi, out = self:thick(S) * self.ringMetres, 0, M.RING * M.RING, M.OUT * M.OUT
  for i = 1, #far do
    local d = far[i]
    d.d2 = d.away and 1e12 or (d.x - me.x) ^ 2 + (d.y - me.y) ^ 2
    if d.d2 < hi then have = have + 1 end
  end
  if not self:police() then -- a patrol should always be somewhere about
    for i = 1, #far do
      local d = far[i]
      if d.role == 'patrol' and d.d2 > out and free(d) then
        local e, s, lane = self:place(me.x, me.y, M.WAKE + 25, M.RING, 5)
        if e then
          self:move(d, e, s, lane)
          d.d2 = 0
        end
        break
      end
    end
  end
  if have < want - 1 then
    local function comes(x, y, _, dx, dy) return (me.x - x) * dx + (me.y - y) * dy > 0 or self.random() < 0.25 end -- most of them on their way to here
    local n = min(8, ceil((want - have) / 3))
    for _ = 1, #far do -- whoever is of no use where they are
      if n <= 0 then break end
      self.turn = self.turn % #far + 1
      local d = far[self.turn]
      if d.d2 > out and d.role ~= 'patrol' and free(d) then -- patrols: see above
        n = n - 1
        local e, s, lane = self:place(me.x, me.y, M.WAKE + 25, M.RING, 5, comes)
        local behind = e and me.speed > 15 and (e.x - me.x) * me.dx + (e.y - me.y) * me.dy < 0 -- a fast one needs them ahead
        if e and not (behind and self.random() < 0.7) then
          self:move(d, e, s, lane)
          d.d2 = 0
        end
      end
    end
  elseif have > want * 1.3 + 3 then
    local d = far[floor(self.random() * #far) + 1]
    if d.d2 < hi and d.d2 > M.CALM ^ 2 and free(d) then self:send(d, me) end
  end
end

-- After a fast drive the streets around the player are nearly empty: hardly anybody could keep up, and those further out need minutes to get
-- here. So some start where the player cannot see it: far out, or nearer behind something. hides(x, y, z, dx, dy): is that place hidden?
function Crowd:refill(S, dt, near, hides)
  self.fillIn = (self.fillIn or 0) - dt
  if self.fillIn > 0 then return end
  self.fillIn = 0.2
  local me, far, D = S.me, self.far, self.mind.drivers
  local want, have, inner, calm = self:thick(S) * self.nearMetres * M.EMPTY, 0, 0, M.CALM * M.CALM
  for i = 1, #D do
    local d = D[i]
    if not d.extra and d.x then
      have = have + 1
      if (d.x - me.x) ^ 2 + (d.y - me.y) ^ 2 < calm then inner = inner + 1 end
    end
  end
  local thin = inner < want * 0.7 -- all of them are at the edge: then only the hidden places count
  if have >= want * (thin and 1.15 or 1) or #far == 0 then return end
  if inner < want * 0.6 then self.fillIn = 0.08 end -- as good as empty: faster
  local lo, looks = max(M.HIDDEN, me.speed * 9), 0
  local function ok(x, y, z, dx, dy)
    if (x - me.x) ^ 2 + (y - me.y) ^ 2 > M.EDGE * M.EDGE then return (not thin or have < want * 0.8) and ((me.x - x) * dx + (me.y - y) * dy > 0 or self.random() < 0.2) end -- most of them on their way to here
    if looks >= 2 then return false end -- a look costs up to three rays
    looks = looks + 1
    return hides(x, y, z, dx, dy)
  end
  local e, s, lane = self:place(me.x, me.y, min(lo, M.EDGE), M.WAKE - 5, 14, ok, true)
  if not e then return end
  for _ = 1, min(#far, 40) do -- whoever is of no use where they are
    self.turn = self.turn % #far + 1
    local d = far[self.turn]
    if d.role ~= 'patrol' and not d.noShape and free(d) and (d.away or (d.x - me.x) ^ 2 + (d.y - me.y) ^ 2 > M.OUT * M.OUT) then
      self:move(d, e, s, lane)
      if near(d) then self.filled = (self.filled or 0) + 1 else self:send(d, me) end
      return
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Far away
---------------------------------------------------------------------------------------------------

local function along(self, d, dt) -- it moves along its road, that is all
  local mind, e, goal = self.mind, d.e, d.goal
  d.v = min(60, e.limit * (d.boost and max(1, d.pace) * d.boost or d.pace)) * 0.9
  local s = d.s + d.v * dt
  for _ = 1, 60 do
    if goal and e == goal.e and s >= goal.s - 1 then
      d.s = goal.s
      return mind:arrive(d)
    end
    if s <= e.len then break end
    if not d.plan[1] then mind:plan(d) end
    local f = d.plan[1]
    if not f then d.done = true break end
    s, d.prev, d.e = s - e.len, e, table.remove(d.plan, 1)
    e = f
    d.lane = min(d.lane, #f.lanes)
    mind:plan(d)
  end
  d.s = min(s, e.len)
end

-- Moves some of those far away on. near(d, must): somebody has come close; it says true when they have a body now.
-- must: this one cannot be left out
function Crowd:run(S, dt, near)
  local far, me, time = self.far, S.me, self.mind.time
  for _ = 1, min(#far, 60, max(1, ceil(#far * dt / M.TURN))) do
    if #far == 0 then break end
    self.at = self.at % #far + 1
    local d = far[self.at]
    if not d.away then
      if d.mode ~= 'wait' and d.mode ~= 'park' then
        local gone = min(20, time - (d.last or time))
        if gone > 0 and not d.held then along(self, d, gone) end
        d.x, d.y, d.z = roads.point(d.e, d.s, d.lat)
        d.hx, d.hy = roads.dir(d.e, d.s)
        if d.done and free(d) then self:send(d, me) end -- its road just ends
      end
      d.last, d.held = time, nil
      local d2 = (d.x - me.x) ^ 2 + (d.y - me.y) ^ 2
      if d2 < M.WAKE * M.WAKE and not d.away and not d.noShape then self:close(d, d2, S, near) end
    end
  end
end

function Crowd:close(d, d2, S, near)
  local list, calm = self.mind.drivers, M.CALM * M.CALM
  local clash = d.mode ~= 'park' and crowded(list, d, d.e, d.lane, d.x, d.y, 11)
  if not clash and d.mode ~= 'park' and d.mode ~= 'wait' then -- whoever comes up behind a queue comes slowly, or not at all: with 40 km/h and 11 m it would be inside of them
    local gap, v = 1e9, 0
    for i = 1, #list do
      local o = list[i]
      if o.x and o.hx and o.hx * d.e.dx + o.hy * d.e.dy > 0.5 then
        local rx, ry = o.x - d.x, o.y - d.y
        local fwd = rx * d.e.dx + ry * d.e.dy
        if fwd > 0 and fwd < 90 and abs(rx * d.e.dy - ry * d.e.dx) < 2.2 + fwd * 0.05 and fwd - (o.length + d.length) / 2 < gap then gap, v = fwd - (o.length + d.length) / 2, max(0, o.v) end
      end
    end
    if gap < 5 then clash = true else d.v = min(d.v, sqrt(v * v + 5 * (gap - 4))) end
  end
  if d2 > calm and not clash and near(d) then return end
  local late = d2 < (M.CALM + 50) ^ 2
  if clash and not late then d.held = true return end -- it waits until the other one is out of the way
  if not free(d) then return near(d, true) end -- somebody counts on this one
  self:send(d, S.me) -- no copy is left, or it has come too close: not here
end

-- The player has just been put here, or it all begins: the streets are full at once. lo: so many metres round them stay free.
-- ok: see place(). near: see run()
function Crowd:fill(S, lo, ok, near)
  local me, far, mind = S.me, self.far, self.mind
  self.listIn = 0
  self:look(me, 0)
  for i = #far, 1, -1 do
    local d = far[i]
    if d and not d.away and not d.noShape then
      local d2 = (d.x - me.x) ^ 2 + (d.y - me.y) ^ 2
      if d2 < M.WAKE * M.WAKE then
        if not free(d) then near(d, true)
        elseif d2 < lo * lo or badPlace(d.e, d.s) or ok and not ok(d.x, d.y, d.z, roads.dir(d.e, d.s))
          or crowded(mind.drivers, d, d.e, d.lane, d.x, d.y, M.SPACE) or not near(d) then self:send(d, me) end
      end
    end
  end
  local want = floor(self:thick(S) * self.nearMetres + 0.5)
  local patrol
  if not self:police() then -- one patrol, and no more: they stand together in the list
    for i = 1, #far do if far[i].role == 'patrol' and not far[i].noShape and free(far[i]) then patrol = far[i] break end end
  end
  for k = #far, 1, -1 do
    if #mind.drivers >= want then break end
    local d = far[k]
    if patrol then d, patrol = patrol, nil end
    if d and (d.role ~= 'patrol' or not self:police()) and free(d) and (d.away or (d.x - me.x) ^ 2 + (d.y - me.y) ^ 2 > M.OUT * M.OUT) then
      local e, s, lane = self:place(me.x, me.y, lo, M.WAKE - 5, 12, ok, true)
      if e then
        self:move(d, e, s, lane)
        if not near(d) then self:send(d, me) break end
      end
    end
  end
  for _ = 1, 40 do
    self.tideIn = 0
    self:tide(S, 0)
  end
end

---------------------------------------------------------------------------------------------------
-- Real or not
---------------------------------------------------------------------------------------------------

local function ahead(me, x, y)
  local rx, ry = x - me.x, y - me.y
  return rx * me.dx + ry * me.dy, abs(rx * me.dy - ry * me.dx)
end

-- Do two cars touch, now or within the next seconds if both go on like this? {x, y = the middle, dx, dy, length, width, v}
function M.touch(a, b, seconds, grow)
  local rx, ry = b.x - a.x, b.y - a.y
  local vx, vy = (b.dx * b.v - a.dx * a.v) * seconds, (b.dy * b.v - a.dy * a.v) * seconds
  local way = sqrt(vx * vx + vy * vy)
  local far = (a.length + b.length + a.width + b.width) / 2 + 2 * grow + way
  if rx * rx + ry * ry > far * far then return false end
  local al, aw, bl, bw = a.length / 2 + grow, a.width / 2 + grow, b.length / 2, b.width / 2
  local c, s = abs(a.dx * b.dx + a.dy * b.dy), abs(a.dx * b.dy - a.dy * b.dx)
  local n = min(30, ceil(way / 1.5))
  for i = 0, n do
    local t = n > 0 and i / n or 0
    local x, y = rx + vx * t, ry + vy * t
    if abs(x * a.dx + y * a.dy) < al + bl * c + bw * s and abs(x * a.dy - y * a.dx) < aw + bl * s + bw * c
      and abs(x * b.dx + y * b.dy) < bl + al * c + aw * s and abs(x * b.dy - y * b.dx) < bw + al * s + aw * c then return true end
  end
  return false
end

-- How badly does this one have to be a real car? Lower = more. In seconds, roughly: when could somebody touch it
function M.urgency(d, S)
  local me = S.me
  local rx, ry = d.x - me.x, d.y - me.y
  local dist = sqrt(rx * rx + ry * ry)
  local fwd, side = ahead(me, d.x, d.y)
  local closing = me.speed - d.v * (d.hx * me.dx + d.hy * me.dy)
  local u = dist / 12
  local rate = 0 -- how fast the two come closer
  if dist > 1 then rate = (rx * (me.speed * me.dx - d.v * d.hx) + ry * (me.speed * me.dy - d.v * d.hy)) / dist end
  if rate < 0 and dist > 15 then u = u + min(6, -rate * 0.3) -- it is past
  elseif rate > 8 then u = min(u, dist / rate * 1.6) end -- also round a bend
  if fwd > -8 and side < 6 + fwd * 0.2 then u = min(u, max(0, fwd) / max(6, closing)) end
  if dist < 25 then u = min(u, dist / 25) end
  for i = 1, #S.things do
    local t = S.things[i]
    if t.kind == 'cop' and t.speed > 5 then
      local cx, cy = d.x - t.x, d.y - t.y
      local f, w = cx * t.dx + cy * t.dy, abs(cx * t.dy - cy * t.dx)
      if f > -6 and f < 80 and w < 5 then u = min(u, 1.5 + max(0, f) / max(6, t.speed - d.v * (d.hx * t.dx + d.hy * t.dy)) + dist / 60) end
    end
  end
  if d.kind == 'helper' or d.kind == 'fan' or d.role == 'actor' or d.role == 'racer' then u = u * 0.7 end -- they need a real car for what they do
  if d.real then u = u * 0.6 - 0.5 end -- not to and fro
  if d.mode == 'wreck' or d.mode == 'block' or d.mode == 'guard' then u = u - 5 end
  if d.kept then u = u - 50 end -- somebody is racing them
  return u
end

local function first(a, b) if a.need ~= b.need then return a.need < b.need end return a.n < b.n end

-- Sets d.need and sorts them into out: the first ones should be real. within: only those who need it that much, and the real ones
function Crowd:rank(S, out, within)
  local n = 0
  for _, d in ipairs(self.mind.drivers) do
    if d.x then
      d.need = M.urgency(d, S)
      if d.real or not within or d.need < within then
        n = n + 1
        out[n] = d
      end
    end
  end
  for i = n + 1, #out do out[i] = nil end
  table.sort(out, first)
  return n
end

return M
