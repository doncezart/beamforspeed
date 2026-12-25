-- The suspect's path as a coordinate system. Plain numbers only and no game calls, so it can be tested outside BeamNG.
--
-- Everything is measured in the suspect's "path frame":
--   s = metres along the suspect's path (0 = suspect's centre, positive = ahead)
--   l = metres to the side of it (positive = right)
-- Ahead of the suspect the path is the road if known, otherwise a constant-radius arc.
-- Behind the suspect it is the trail the suspect really drove.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local cornerSpeed = require('/lua/ge/extensions/policecommand/lib/roadnet').cornerSpeed

local sqrt, abs, min, max, sin, cos, atan2 = math.sqrt, math.abs, math.min, math.max, math.sin, math.cos, math.atan2

local raceline = require('/lua/ge/extensions/policecommand/lib/raceline')

local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
local function sign(v) return v < 0 and -1 or 1 end

---------------------------------------------------------------------------------------------------
-- Tracker: the suspect's path
---------------------------------------------------------------------------------------------------

local Tracker = {}
Tracker.__index = Tracker

local TRAIL_STEP, TRAIL_POINTS = 2, 320
local SAMPLE_STEP, SAMPLE_FROM, SAMPLE_TO = 2, -600, 420 -- ahead as far as a car at 220 km/h needs to slow down for what comes
local STRIDE = 4      -- m: two samples next to each other are never further apart than this, also where the path is moved back onto the road
local SLOW = 3        -- m/s, below this the suspect may be turning around, so its nose says little about where it is going
local MAX_TURN = 2.5  -- rad/s, how fast the box may swing round with the suspect

function M.newTracker()
  return setmetatable({x = 0, y = 0, z = 0, dx = 0, dy = 1, speed = 0, curvature = 0, trail = {}, behind = {}, road = nil, samples = {}}, Tracker)
end

-- Did the car get from where it was to here without driving? A reset puts it back a few metres or a few hundred. Whatever it drove before
-- that, down a slope for example, is no way for the police any more
function Tracker:jumped(x, y, speed, dt)
  if not self.started then return false end
  local far = 4 + 2 * max(speed or 0, self.speed) * max(dt or 0, 0)
  return (x - self.x) ^ 2 + (y - self.y) ^ 2 > far * far
end

-- points: list of {x, y, z} running forward along the road, or nil. ends: where it stops going straight on, see roadline.lua
function Tracker:setRoad(points, radius, ends)
  self.ends = ends
  self.road = points and points[2] and points or nil
  self.radius = radius or 5
end

function Tracker:update(x, y, z, dx, dy, speed, dt)
  local len = sqrt(dx * dx + dy * dy)
  if len < 1e-6 then dx, dy = self.dx, self.dy else dx, dy = dx / len, dy / len end

  if self.started then
    if speed < SLOW then
      dx, dy = self.dx, self.dy
    else
      local angle = atan2(self.dx * dy - self.dy * dx, self.dx * dx + self.dy * dy)
      local most = MAX_TURN * dt
      if abs(angle) > most then
        local c, sn = cos(most), sin(most) * sign(angle)
        dx, dy = self.dx * c - self.dy * sn, self.dx * sn + self.dy * c
      end
    end
  end

  if self.started and dt > 0 then
    -- positive curvature = turning left
    local cross = self.dx * dy - self.dy * dx
    local raw = speed > 3 and clamp(cross / dt / speed, -0.05, 0.05) or 0
    self.curvature = self.curvature + (raw - self.curvature) * min(1, dt * 4)
  end
  self.x, self.y, self.z, self.dx, self.dy, self.speed = x, y, z, dx, dy, speed

  local trail = self.trail
  if not self.started then
    self:_seedTrail()
    for _, p in ipairs(trail) do p.guess = true end
  end
  self.started = true
  local last = trail[#trail]
  while last and (last[1] - x) * dx + (last[2] - y) * dy > 0.3 and (last[1] - x) ^ 2 + (last[2] - y) ^ 2 < 400 do -- it backed up: forget that bit
    trail[#trail] = nil
    last = trail[#trail]
  end
  if not last or (x - last[1]) ^ 2 + (y - last[2]) ^ 2 > TRAIL_STEP * TRAIL_STEP then
    -- it drove a circle and is back on its own line: the circle is not worth following
    for i = #trail - 5, max(1, #trail - 130), -1 do
      local p, q = trail[i], trail[i + 1]
      if (x - p[1]) ^ 2 + (y - p[2]) ^ 2 < 25 and (q[1] - p[1]) * dx + (q[2] - p[2]) * dy > 0.5 * sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) then
        for k = #trail, i + 1, -1 do trail[k] = nil end
        break
      end
    end
    local p = self:_onRoadPoint({x, y, z}, trail[#trail])
    p.off, p.half = self.lastOffset, self.radius
    p.v = not p.fixX and speed or nil -- so fast can this bit be driven
    trail[#trail + 1] = p
    if #trail > TRAIL_POINTS then table.remove(trail, 1) end
  end

  self:_buildSamples()
  local zero = self.zero -- the sample where the suspect is
  raceline.update(trail, x, y, function(s)
    local px, py = self:pointAt(s, 0)
    local p = self.onRoad and s <= self.knownTo and self.samples[zero + math.floor(max(0, s) / SAMPLE_STEP + 0.5)]
    return px, py, p and p.side or nil, self.radius
  end)
  for i = zero, #self.samples do self.samples[i].q = raceline.ahead(trail, self.samples[i].s) end
end

-- Two wheels in the dirt or a short cut past a pole is not leaving the road: the police keep to the road there.
-- p.fixX, p.fixY = how far to move this point to be back on the road. p.out = the stretch it spent off the road.
local EDGE = 1.6      -- m, how close to the edge of the road the police drive
local WAY_OFF = 7     -- m past the edge, or
local LONG_OFF = 30   -- trail points (60 m) off the road in one go: it really has left the road
function Tracker:_onRoadPoint(p, before)
  local i, _, offset = self:_locateOnRoad()
  self.lastOffset = i and offset or nil
  local edge = max(0.5, self.radius - EDGE)
  local past = i and abs(offset) - edge or self.roadDist and self.roadDist - edge or math.huge
  if past > 0 then
    local out = before and before.out or {n = 0}
    if past > EDGE + 1 then out.n = out.n + 1 end -- two wheels in the dirt do not count
    if past > WAY_OFF or out.n > LONG_OFF then out.real = true end
    p.out = out
    if i then
      local a, b = self.road[i], self.road[i + 1]
      local ex, ey = b[1] - a[1], b[2] - a[2]
      local len = sqrt(ex * ex + ey * ey)
      p.fixX, p.fixY = -sign(offset) * past * ey / len, sign(offset) * past * ex / len
    end
  end
  self.wayOff = p.out ~= nil and p.out.real or false
  return p
end

-- before the suspect has driven anywhere, the road behind it (or a straight line) stands in for its trail
function Tracker:_seedTrail()
  local trail, back = self.trail, {}
  local i, _, offset = self:_locateOnRoad()
  if i then
    for k = i, max(1, i - 12), -1 do
      local a, b = self.road[k], self.road[k + 1]
      local ex, ey = b[1] - a[1], b[2] - a[2]
      local len = sqrt(ex * ex + ey * ey)
      if len > 0.01 then
        local px, py = a[1] + ey / len * offset, a[2] - ex / len * offset
        if (px - self.x) * self.dx + (py - self.y) * self.dy < -1 then back[#back + 1] = {px, py, a[3]} end
      end
    end
  end
  if not back[1] then back[1] = {self.x - self.dx * 20, self.y - self.dy * 20, self.z} end
  for k = #back, 1, -1 do trail[#trail + 1] = back[k] end
end

-- finds where the suspect is on the road line; returns segment index, distance into it and side offset
function Tracker:_locateOnRoad()
  local road = self.road
  if not road then self.roadDist = nil return end
  local bestD, bestI, bestT, bestL = 12 * 12, nil, nil, nil
  local nearest = math.huge -- to any piece of it, whichever way the suspect points
  for i = 1, #road - 1 do
    local a, b = road[i], road[i + 1]
    local ex, ey = b[1] - a[1], b[2] - a[2]
    local len = sqrt(ex * ex + ey * ey)
    if len > 0.01 then
      ex, ey = ex / len, ey / len
      local px, py = self.x - a[1], self.y - a[2]
      local t = clamp(px * ex + py * ey, 0, len)
      local d = (px - ex * t) ^ 2 + (py - ey * t) ^ 2
      nearest = min(nearest, d)
      if d < bestD and ex * self.dx + ey * self.dy > 0.85 then
        bestD, bestI, bestT, bestL = d, i, t, px * ey - py * ex
      end
    end
  end
  self.roadDist = sqrt(nearest)
  return bestI, bestT, bestL
end

local function addSample(list, n, s, x, y, z, dx, dy, off, v, q)
  local p = list[n]
  if not p then p = {} list[n] = p end
  p.s, p.x, p.y, p.z, p.dx, p.dy, p.off, p.v, p.q = s, x, y, z, dx, dy, off, v, q or 0
end

function Tracker:_buildSamples()
  local samples, n = self.samples, 0

  -- behind: walk back along the trail, oldest first
  local behind, b = self.behind, 0 -- reused every frame
  local fixed = false
  local function put(at, bx, by, bz, ex, ey, fx, fy, off, v, line)
    if fx ~= 0 or fy ~= 0 then -- blend in: right behind the suspect the path is where it really is
      local w = clamp((-at - 8) / 22, 0, 1)
      bx, by, fixed = bx + fx * w, by + fy * w, true
      line = line - (fx * ey - fy * ex) * w -- the racing line is measured from where it really drove
    end
    b = b + 1
    local q = behind[b]
    if not q then q = {} behind[b] = q end
    q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], q[9] = at, bx, by, bz, ex, ey, off, v, line
  end
  do
    local px, py, pz, s = self.x, self.y, self.z, 0
    local nextS = -SAMPLE_STEP
    local dx, dy = self.dx, self.dy
    local fx, fy = 0, 0
    local line = 0
    for i = #self.trail, 1, -1 do
      local t = self.trail[i]
      local keep = t.fixX and not t.out.real
      local gx, gy = keep and t.fixX or 0, keep and t.fixY or 0
      if i == #self.trail then fx, fy = gx, gy end
      local here = raceline.at(self.trail, i)
      local ex, ey = px - t[1], py - t[2]
      local len = sqrt(ex * ex + ey * ey)
      if len > 0.3 then
        dx, dy = ex / len, ey / len
        while s - len <= nextS and nextS >= SAMPLE_FROM do
          local f = (s - nextS) / len
          put(nextS, px - ex * f, py - ey * f, pz + (t[3] - pz) * f, dx, dy, fx + (gx - fx) * f, fy + (gy - fy) * f, t.out and t.out.real, t.v, line + (here - line) * f)
          nextS = nextS - SAMPLE_STEP
        end
        px, py, pz, s = t[1], t[2], t[3], s - len
        fx, fy, line = gx, gy, here
      end
    end
    while nextS >= SAMPLE_FROM do -- no trail yet: continue straight back
      local d = s - nextS
      put(nextS, px - dx * d, py - dy * d, pz, dx, dy, fx, fy, nil, nil, line)
      nextS = nextS - SAMPLE_STEP
    end
  end
  if fixed then -- moved points: the direction of the path has changed too
    for i = 2, b - 1 do
      local p, q = behind[i + 1], behind[i - 1]
      local ex, ey = q[2] - p[2], q[3] - p[3]
      local len = sqrt(ex * ex + ey * ey)
      if len > 0.5 then behind[i][5], behind[i][6] = ex / len, ey / len end
    end
  end
  for i = b, 1, -1 do
    local b = behind[i]
    n = n + 1
    addSample(samples, n, b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9])
  end

  n = n + 1
  self.zero = n
  addSample(samples, n, 0, self.x, self.y, self.z, self.dx, self.dy)

  -- ahead: follow the road, keeping the suspect's own offset from its centre line
  local s = 0
  local i, t, offset = self:_locateOnRoad()
  self.onRoad = i ~= nil
  samples[n].side = offset
  self.endS = nil -- metres to where the road ends or meets another one
  self.roadOffset = offset -- metres right of the road's centre line, nil when not following it
  if i then
    local road = self.road
    while i < #road and s < SAMPLE_TO do
      local a, b = road[i], road[i + 1]
      local ex, ey, ez = b[1] - a[1], b[2] - a[2], b[3] - a[3]
      local len = sqrt(ex * ex + ey * ey)
      if len > 0.01 then
        ex, ey = ex / len, ey / len
        while t + SAMPLE_STEP <= len and s < SAMPLE_TO do
          t = t + SAMPLE_STEP
          s = s + SAMPLE_STEP
          n = n + 1
          local edge = max(0.5, self.radius - EDGE)
          local side = self.wayOff and offset or offset + (clamp(offset, -edge, edge) - offset) * clamp(s / 25, 0, 1)
          addSample(samples, n, s, a[1] + ex * t + ey * side, a[2] + ey * t - ex * side, a[3] + ez * t / len, ex, ey)
          samples[n].side = side
        end
        t = t - len
      end
      i = i + 1
      if self.ends and i == self.ends.node and s < SAMPLE_TO then self.endS = s end
    end
  end

  -- no road, or the road ran out: continue on an arc
  local p = samples[n]
  local x, y, z, dx, dy = p.x, p.y, p.z, p.dx, p.dy
  local turn = (self.onRoad and 0 or self.curvature) * SAMPLE_STEP
  local c, sn = cos(turn), sin(turn)
  self.knownTo = self.onRoad and s or 40 -- further ahead than this is a guess
  while s < SAMPLE_TO do
    s = s + SAMPLE_STEP
    if s < 40 then dx, dy = dx * c - dy * sn, dx * sn + dy * c end
    x, y = x + dx * SAMPLE_STEP, y + dy * SAMPLE_STEP
    n = n + 1
    addSample(samples, n, s, x, y, z, dx, dy)
  end
  for k = n + 1, #samples do samples[k] = nil end
end

-- world position at (s, l)
-- the way the suspect really came, newest first, as {x, y, z} points
function Tracker:cameFrom()
  local points = {}
  for i = #self.trail, 1, -1 do
    local p = self.trail[i]
    if p.guess then break end
    points[#points + 1] = p
  end
  return points
end

function Tracker:pointAt(s, l)
  local samples = self.samples
  local f = (s - SAMPLE_FROM) / SAMPLE_STEP + 1
  local i = clamp(math.floor(f), 1, #samples - 1)
  local a, b = samples[i], samples[i + 1]
  local t = f - i
  local dx, dy = a.dx + (b.dx - a.dx) * clamp(t, 0, 1), a.dy + (b.dy - a.dy) * clamp(t, 0, 1)
  local len = sqrt(dx * dx + dy * dy)
  if len > 1e-6 then dx, dy = dx / len, dy / len end
  return a.x + (b.x - a.x) * t + dy * l, a.y + (b.y - a.y) * t - dx * l, a.z + (b.z - a.z) * t, dx, dy
end

-- (s, l) of a world position.
-- Where the path crosses itself or comes back along the same road, one place has several answers. Pick the one that
-- makes sense for a car heading (hx, hy) that was at s = before a moment ago: close to the line, close to the suspect.
function Tracker:project(x, y, hx, hy, before)
  local samples = self.samples
  local best, bestScore = nil, math.huge
  local fx, fy = x - self.x, y - self.y
  local inFront = self.onRoad and self.speed > SLOW and fx * self.dx + fy * self.dy > 0.6 * sqrt(fx * fx + fy * fy)
  local d0, d1 = math.huge, (x - samples[1].x) ^ 2 + (y - samples[1].y) ^ 2
  local i, n = 1, #samples
  while i <= n do
    local nxt = samples[i + 1]
    local d2 = nxt and (x - nxt.x) ^ 2 + (y - nxt.y) ^ 2 or math.huge
    if d1 <= d0 and d1 < d2 then -- a nearest point of this part of the path
      local p = samples[i]
      local score = sqrt(d1) + abs(p.s) * 0.03
      if hx then
        if p.s < 0 and hx * p.dx + hy * p.dy < 0 then score = score + 3 end
        if p.s > self.knownTo then score = score + 15 end
        if p.s < 0 and inFront then score = score + 8 end -- it turned back towards this car
      end
      if before then score = score + min(8, abs(p.s - before) * 0.2) end
      if score < bestScore then best, bestScore = i, score end
    end
    -- the score is never less than the distance: points that cannot be closer than the best one so far are left out. That is most of them,
    -- and this is asked a hundred times per frame
    local skip = bestScore < math.huge and nxt and math.floor((sqrt(d2) - bestScore) / STRIDE) - 1 or 0
    if skip > 1 then
      i = i + 1 + skip
      if i > n then break end
      local p, q = samples[i - 1], samples[i]
      d0, d1 = (x - p.x) ^ 2 + (y - p.y) ^ 2, (x - q.x) ^ 2 + (y - q.y) ^ 2
    else
      d0, d1 = d1, d2
      i = i + 1
    end
  end
  local p = samples[best or 1]
  local s = p.s + (x - p.x) * p.dx + (y - p.y) * p.dy
  local px, py, _, dx, dy = self:pointAt(s, 0)
  return s, (x - px) * dy - (y - py) * dx
end

-- metres to the right of the path where the racing line runs at s: see raceline.lua
function Tracker:race(s)
  local samples = self.samples
  local f = (s - SAMPLE_FROM) / SAMPLE_STEP + 1
  local i = clamp(math.floor(f), 1, #samples - 1)
  local a, b = samples[i].q or 0, samples[i + 1].q or 0
  return a + (b - a) * clamp(f - i, 0, 1)
end

-- the sharpest turn to one side between two places on the path: radians over 24 m, + = to the right
function Tracker:turn(from, to)
  local most = 0
  local _, _, _, ax, ay = self:pointAt(from, 0)
  local _, _, _, bx, by = self:pointAt(from + 12, 0)
  for s = from + 24, max(to, from + 24), 12 do
    local _, _, _, cx, cy = self:pointAt(s, 0)
    local a = -atan2(ax * cy - ay * cx, ax * cx + ay * cy)
    if abs(a) > abs(most) then most = a end
    ax, ay, bx, by = bx, by, cx, cy
  end
  return most
end

-- how much the road turns between two places on the path, in radians
function Tracker:bend(from, to)
  local most = 0
  local _, _, _, ax, ay = self:pointAt(from, 0)
  for s = from + 10, to, 10 do
    local _, _, _, bx, by = self:pointAt(s, 0)
    most = max(most, abs(atan2(ax * by - ay * bx, ax * bx + ay * by)))
  end
  return most
end

-- faster: how much faster than the suspect was there a car may go (1.05 = 5 %), or nil to leave its speed out of it
-- at: another line than the path itself, as pointAt gives it
function Tracker:cornerSpeed(s, speed, grip, gripAt, faster, at)
  local proven = faster and function(at)
    local v = at < 0 and self.samples[clamp(math.floor((at - SAMPLE_FROM) / SAMPLE_STEP + 1.5), 1, #self.samples)].v
    return v and v * faster or nil
  end
  local limit, worst = cornerSpeed(self, at or self.pointAt, s, speed, grip, gripAt, proven)
  if self.endS and s < self.endS then -- a T-junction or the end of the road: everybody here knows it comes
    limit = min(limit, sqrt(self.ends.speed ^ 2 + 9 * min(worst, 1.3) * max(0, self.endS - s - 6 - speed * 0.25)))
  end
  return limit, worst
end

-- how fast the suspect was at this place on its trail, or nil
function Tracker:drove(s)
  local samples = self.samples
  return s < 0 and samples[1] and samples[clamp(math.floor((s - SAMPLE_FROM) / SAMPLE_STEP + 1.5), 1, #samples)].v or nil
end

-- did the suspect really leave the road at this place on its trail?
function Tracker:offRoadAt(s)
  local samples = self.samples
  return samples[clamp(math.floor((s - SAMPLE_FROM) / SAMPLE_STEP + 1.5), 1, #samples)].off or false
end

return M
