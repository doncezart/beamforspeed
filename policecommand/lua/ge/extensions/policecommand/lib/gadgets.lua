-- Police gadgets: the EMP and the grappler (a net that is thrown over a rear wheel, on a strap to the police car).
-- The EMP works by touch only: a bump from behind sets it off. It takes the engine and the lights, never the steering or the brakes.
-- The net tangles itself round the wheel, which is locked from then on, and its strap pulls. The car swerves, but the engine still drives
-- the other wheels, and the driver can tear it off: weaving, full throttle or nitrous, or braking and then pulling away with a jerk. Both can be beaten. Plain numbers only and no game calls, so it can be tested outside BeamNG.
-- What it needs from the game comes in as G; gadgetView.lua has the real one:
--   G.touch(suspect, unit)           true while the two cars touch
--   G.emp(suspect, seconds, unit)    takes the suspect's engine and lights away for a while
--   G.net(suspect, side, seconds)    locks its rear wheel (side: -1 left, 1 right) until the time is up; called again and again
--   G.pull(car, ax, ay, az, seconds, police)  pulls at a car, m/s2, until the time is up or the next call
--   G.off(car)                       everything back to normal in this car

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}
local Gadgets = {}
Gadgets.__index = Gadgets

local min, max, abs, sqrt = math.min, math.max, math.abs, math.sqrt
local format, atan2, pi = string.format, math.atan2, math.pi
local GRAVITY = 9.81

M.EMP = {
  heat = 4, power = 2,            -- s without engine and lights
  fresh = 0.3,                    -- s: only the start of a touch counts, not leaning on it for long
  slowest = 3,                    -- m/s: not at a car that hardly moves
  near = 10, side = 1.6, turn = 4, -- m from nose to tail, m out of line, m/s2 in a bend: when a car goes for the bump
  time = 4,                       -- s it tries
  rest = 30, gap = 20,            -- s until this car / any car can do it again
  lostRest = 16, lostGap = 9,     -- the same after a bump that did not come: PITs and rams are worth more than trying again and again
}
M.GRAPPLER = {
  heat = 3, near = 2, far = 7,    -- m from the police car's nose to the suspect's tail
  side = 1.3, speed = 5,          -- m out of line, m/s of difference
  slowest = 9, aim = 1.3, slack = 0.4,
  throw = 0.35,                   -- s the net flies
  rope = 4, reel = 1.5,           -- m it is wound in to, m/s
  spring = 4, damper = 3,         -- m/s2 per m, m/s2 per m/s
  most = 0.26 * GRAVITY, mostPolice = 0.45 * GRAVITY,
  crawl = 10,                     -- m/s: below that it pulls less and less, so it never holds a car on the spot
  time = 6, snap = 12,            -- s, m
  -- what tears it, 1 = through:
  wear = 1.1,                     -- s of really hard cornering or pulling at an angle
  weave = 0.22,                   -- every change of direction with some grip behind it
  tug = 0.15, boost = 0.75,       -- per s against the full pull, and with nitrous
  jerk = 0.5,                     -- loose after braking, then tight again with a jerk
  mend = 0.08,                    -- per s when nothing of that happens
  rest = 45, gap = 20,            -- s until this car / any car can do it again
  lostRest = 9, lostGap = 3,      -- the same after a miss
}
-- The net on the wheel. As long as its strap holds it stays as it is. After that the road wears it through; when the strap was
-- torn off, the net goes with it a moment later. A car that stands gets it cut off after a while
M.NET = {
  wrap = 0.35,                    -- s until it is wound round the wheel
  metres = 150, time = 10,        -- driven that far, or that many s: gone (both count together)
  torn = 0.12, left = 0.4,        -- how much of it is left when the strap broke, and when the police car let go
  send = 0.1, hold = 0.4,         -- s between two calls to the car, and how long one counts
}
local function clamp(v, a, b) return v < a and a or v > b and b or v end

function M.new(G, random)
  local g = setmetatable({G = G or {}, random = random or math.random}, Gadgets)
  g.count = {emp = {used = 0, hit = 0, beaten = 0}, grappler = {used = 0, hit = 0, beaten = 0}}
  g:clear()
  return g
end

-- State for the HUD, the drawing and the recording:
-- emp    {unit, time, gap}                               while a car goes for the bump
-- stun   s left without engine and lights, stunTime = how long in all
-- strap  {unit, on, aim 0..1, fly 0..1, time, gap, rope, pull 0..1, strain 0..1, brake 0..1, side, tip}   fly: the net is in the air
--        wheel: 'RL' or 'RR' once the net has caught it
-- net    {unit, on, side, wheel, time, wrap 0..1, hold 1..0, firm 0..1, strain 0..1, tied}   tied: the strap still holds it; strain: how torn it is
-- last   {gadget, result, name, time}                    result: hit, beaten, held, over, missed; gadget 'net': off
-- See also Gadgets:hud()
function Gadgets:clear()
  self.time, self.emp, self.stun, self.stunTime, self.strap, self.last = 0, nil, 0, 0, nil, nil
  self.net = nil
  self.cool = {emp = {}, grappler = {}} -- [car id] = time from which it can do it again
  self.ready = {emp = 0, grappler = 0} -- the same for the whole team
  self.events, self.heard, self.lines = {}, 0, {}
  self.turnRate, self.heading, self.x, self.y = 0, nil, nil, nil
  self.touching = {} -- [car id] = s it has been touching the suspect
end

-- a new chase, or the end of one. The counters stay unless all is true
function Gadgets:reset(all)
  local s, off = self.suspect, self.G.off
  if off and s and (self.stun > 0 or self.strap or self.net) then off(s) end
  if off and self.strap and self.strap.on then off(self.strap.unit) end
  self:clear()
  self.suspect = nil
  if all then for _, c in pairs(self.count) do c.used, c.hit, c.beaten = 0, 0, 0 end end
end

function Gadgets:tell(event, unit, text)
  self.events[#self.events + 1] = {event = event, unit = unit, text = text}
end

-- the next thing for the radio, or nil: {event, unit, text}
function Gadgets:news()
  if self.heard >= #self.events then return end
  self.heard = self.heard + 1
  local e = self.events[self.heard]
  if self.heard == #self.events then self.events, self.heard = {}, 0 end
  return e
end

function Gadgets:finish(gadget, result, unit)
  self.last = {gadget = gadget, result = result, name = unit and unit.name, time = self.time}
  local c = self.count[gadget]
  if c and (result == 'hit' or result == 'beaten') then c[result] = c[result] + 1 end
end

---------------------------------------------------------------------------------------------------
-- Who can
---------------------------------------------------------------------------------------------------

local function fit(u)
  return u.id and u.x and u.dx and not u.out and not u.gone and not u.joining and not u.finished and (u.downFor or 0) < 0.5
    and not (u.solo and (u.solo.job == 'post' or u.solo.job == 'gate'))
end

local function find(units, id)
  for _, u in ipairs(units) do if u.id == id then return fit(u) and u or nil end end
end

function Gadgets:rested(gadget, u) return self.time >= (self.cool[gadget][u.id] or 0) end
function Gadgets:pause(gadget, u, rest, gap)
  if u then self.cool[gadget][u.id] = self.time + rest end
  self.ready[gadget] = max(self.ready[gadget], self.time + gap)
end

-- where the suspect is going: unit vector. Below walking pace that is where its nose points
local function going(s)
  local v = sqrt((s.vx or 0) ^ 2 + (s.vy or 0) ^ 2)
  if v > 3 then return s.vx / v, s.vy / v end
  return s.dx, s.dy
end

---------------------------------------------------------------------------------------------------
-- EMP
---------------------------------------------------------------------------------------------------

-- Where a police car is, seen from the suspect: m from its nose to the suspect's tail and m out of line. nil = not behind it, nose first
local function behind(u, s)
  local rx, ry = u.x - s.x, u.y - s.y
  local along, side = rx * s.dx + ry * s.dy, abs(rx * s.dy - ry * s.dx)
  if along > 0 or abs(s.z - u.z) > 2 or u.dx * s.dx + u.dy * s.dy < 0.7 then return end
  return -along - ((u.length or 4.8) + (s.length or 4.8)) * 0.5, side
end

-- the bump itself: nose against tail, and the police car did it, not a suspect that rolls back into it
local function bumps(u, s)
  local gap, side = behind(u, s)
  if not gap or gap < -1.2 or side > ((u.width or 2) + (s.width or 2)) * 0.4 then return false end
  return (s.vx or 0) * s.dx + (s.vy or 0) * s.dy > M.EMP.slowest
end

function Gadgets:updateEmp(dt, s, units, heat)
  local e, p = M.EMP, self.emp
  if self.stun > 0 then
    self.stun = max(0, self.stun - dt)
    if self.stun == 0 then self:finish('emp', 'over', self.stunBy) end
  end

  -- who touches it, and since when
  local hit
  for _, u in ipairs(units) do
    if u.id and u.x then
      local since = self.G.touch and self.G.touch(s, u) and (self.touching[u.id] or 0) + dt or nil
      self.touching[u.id] = since
      if since and since <= e.fresh + dt and not hit and fit(u) and self:rested('emp', u) and bumps(u, s) then hit = u end
    end
  end
  local ready = heat >= e.heat and self.stun == 0 and self.time >= self.ready.emp and not (self.strap and (self.strap.on or self.strap.fly)) and not self.net
  if hit and ready then
    if not (p and p.id == hit.id) then self.count.emp.used = self.count.emp.used + 1 end
    self.emp, self.strap = nil, nil
    self.stun, self.stunTime, self.stunBy = e.power, e.power, hit
    if self.G.emp then self.G.emp(s, e.power, hit) end
    self:finish('emp', 'hit', hit)
    self:tell('emp_hit', hit, hit.name .. ', EMP on target. The suspect has no engine')
    return self:pause('emp', hit, e.rest, e.gap)
  end

  -- the car right behind it goes for the bump
  local calm = s.speed > e.slowest + 2 and abs(self.turnRate) * s.speed < e.turn
  if not p then
    if not ready or self.strap or not calm then return end
    local best, bestGap
    for _, u in ipairs(units) do
      if fit(u) and u.slot ~= 'pit' and not u.strike and self:rested('emp', u) and not self.touching[u.id] then
        local gap, side = behind(u, s)
        if gap and gap < e.near and side < e.side and (not best or gap < bestGap) then best, bestGap = u, gap end
      end
    end
    if best then
      self.emp = {unit = best, id = best.id, time = 0, gap = bestGap}
      self.count.emp.used = self.count.emp.used + 1
      self:tell('emp_ready', best, best.name .. ', EMP is ready, going for the bump')
    end
    return
  end
  local u = find(units, p.id)
  p.time = p.time + dt
  local gap, side
  if u and not u.strike then p.unit = u gap, side = behind(u, s) end -- it has started a PIT or a ram: that comes first, and it is a touch as well
  if gap then p.gap = gap end
  if not gap or gap > e.near * 1.4 or side > e.side * 1.6 or not calm or not ready or p.time > e.time then
    self.emp = nil
    self:finish('emp', 'beaten', p.unit)
    self:pause('emp', p.unit, e.lostRest, e.lostGap)
  end
end

---------------------------------------------------------------------------------------------------
-- Grappler
---------------------------------------------------------------------------------------------------

-- the two ends of the strap: police nose and suspect tail
local function ends(u, s)
  local a, b = (u.length or 4.8) * 0.5, (s.length or 4.8) * 0.5
  return u.x + u.dx * a, u.y + u.dy * a, s.x - s.dx * b, s.y - s.dy * b
end

-- m from nose to tail when this car can fire its strap, else nil. loose: it is aiming already, a bit more is allowed
local function inLine(u, s, loose)
  local r = M.GRAPPLER
  local more = loose and 1.4 or 1
  if abs(u.speed - s.speed) > r.speed * more or abs(s.z - u.z) > 2 or u.dx * s.dx + u.dy * s.dy < (loose and 0.85 or 0.92) then return end
  local nx, ny, tx, ty = ends(u, s)
  local rx, ry = tx - nx, ty - ny
  local ahead, side = rx * u.dx + ry * u.dy, rx * u.dy - ry * u.dx
  if ahead < r.near / more or ahead > r.far * more or abs(side) > r.side * more then return end
  return ahead, side
end

function Gadgets:dropStrap(result, event, text)
  local p, r, n = self.strap, M.GRAPPLER, self.net
  self.strap = nil
  if p.on and n then -- the net stays on the wheel
    n.tied = false
    n.hold = min(n.hold, result == 'beaten' and M.NET.torn or M.NET.left)
  end
  if p.on and self.G.pull and self.suspect then -- lets go at once
    self.G.pull(self.suspect, 0, 0, 0, 0, false)
    self.G.pull(p.unit, 0, 0, 0, 0, true)
  end
  self:finish('grappler', result, p.unit)
  if event then self:tell(event, p.unit, p.unit.name .. text) end
  self:pause('grappler', p.unit, p.on and r.rest or r.lostRest, p.on and r.gap or r.lostGap)
end

function Gadgets:updateStrap(dt, s, units, heat)
  local r, p = M.GRAPPLER, self.strap
  -- how hard the suspect turns, from the way it moves
  local gx, gy = going(s)
  local heading = atan2(gy, gx)
  local turn = self.heading and (heading - self.heading + pi) % (2 * pi) - pi or 0
  self.heading = heading
  local rate = s.speed > 3 and clamp(turn / dt, -4, 4) or 0
  self.turnRate = self.turnRate + (rate - self.turnRate) * min(1, dt / 0.12)

  if not p then
    if heat < r.heat or self.stun > 0 or self.emp or self.net or self.time < self.ready.grappler or s.speed < r.slowest then return end
    for _, u in ipairs(units) do
      if fit(u) and u.slot ~= 'pit' and not u.strike and self:rested('grappler', u) then
        local gap, side = inLine(u, s)
        if gap then
          self.strap = {unit = u, id = u.id, on = false, aim = 0, lost = 0, time = 0, gap = gap, side = side > 0 and -1 or 1, pull = 0, strain = 0, brake = 0}
          return
        end
      end
    end
    return
  end

  local u = find(units, p.id)
  if not u then
    if p.on then return self:dropStrap('beaten', 'grapple_snapped', ', the strap is gone') end
    self.strap = nil
    return
  end
  p.unit = u
  if not p.on then
    local gap = inLine(u, s, true)
    if p.fly then -- in the air: out of line now and it lands on the road
      p.fly, p.gap = min(1, p.fly + dt / r.throw), gap or p.gap
      if p.fly < 1 then return end
      if not gap then return self:dropStrap('beaten', 'grapple_missed', ', the net missed') end
      p.fly = nil
      p.on, p.time, p.rope, p.speed = true, 0, max(r.rope, gap), 0
      local wheel = p.side < 0 and 'rear left' or 'rear right'
      p.wheel = p.side < 0 and 'RL' or 'RR'
      self.net = {unit = u, id = u.id, on = true, side = p.side, wheel = p.wheel, strain = 0, time = 0, wrap = 0, hold = 1, firm = 0, tied = true, send = 0}
      self:finish('grappler', 'hit', u)
      self:tell('grapple_on', u, u.name .. ', net is on the ' .. wheel .. ' wheel. Braking')
      return
    end
    if gap and s.speed > r.slowest * 0.7 then p.gap, p.lost, p.aim = gap, max(0, p.lost - dt), min(1, p.aim + dt / r.aim) else p.lost = p.lost + dt end
    if not p.said and p.aim > 0.25 then
      p.said = true
      self.count.grappler.used = self.count.grappler.used + 1
      self:tell('grapple_aim', u, u.name .. ', ready with the grappler')
    end
    if p.lost > r.slack then
      if p.said then return self:dropStrap('beaten', 'grapple_missed', ', grappler missed') end
      self:pause('grappler', u, 2, 0.5)
      self.strap = nil
    elseif p.aim >= 1 and gap then
      p.fly = 0
    end
    return
  end

  p.time = p.time + dt
  local nx, ny, tx, ty = ends(u, s)
  local rx, ry = nx - tx, ny - ty -- from the suspect back to the police car
  local gap = max(0.01, sqrt(rx * rx + ry * ry))
  if gap ~= gap or gap > r.snap then return self:dropStrap('beaten', 'grapple_snapped', ', the strap is broken') end
  if p.time > r.time then return self:dropStrap('held', 'grapple_over', ', releasing the strap') end
  rx, ry = rx / gap, ry / gap
  p.speed = p.speed + (clamp((gap - p.gap) / dt, -15, 15) - p.speed) * min(1, dt / 0.06) -- how fast it gets longer
  p.gap, p.rope = gap, max(r.rope, p.rope - r.reel * dt)

  -- a strap only pulls. Force from how far it is stretched, damped by how fast that changes
  local stretch, a = gap - p.rope, 0
  if stretch > 0 then a = clamp(r.spring * stretch + r.damper * p.speed, 0, r.most) * min(1, p.time / 0.4) * clamp(s.speed / r.crawl, 0.1, 1) end
  p.pull = a / r.most
  -- the police car brakes, but lets the strap do the work instead of tearing it off
  p.brake = clamp(1.6 - stretch - 0.6 * p.speed, 0, 1) * min(1, p.time / 0.6)

  -- what tears it: the angle it pulls at and how hard the suspect turns, every swerve to the other side, plain power, and a jerk after
  -- it hung loose
  local back = -(rx * s.dx + ry * s.dy)
  local angle = math.acos(clamp(back, -1, 1))
  local wear = clamp((angle - 0.2) / 0.35, 0, 2) + clamp((abs(self.turnRate) * s.speed - 3) / 3, 0, 2)
  local load = (p.load or 0) + wear * (0.4 + 0.6 * p.pull) / r.wear * dt
  local sideways = self.turnRate * s.speed -- m/s2
  local hand = abs(sideways) > 3 and (sideways > 0 and 1 or -1) or nil
  if hand and p.hand and hand ~= p.hand then load = load + r.weave end
  p.hand = hand or p.hand
  if p.pull > 0.5 then load = load + (s.boost and r.boost or r.tug) * p.pull * dt end
  if stretch < -0.25 then p.loose = min(1, (p.loose or 0) + dt)
  elseif stretch > 0.1 then
    if (p.loose or 0) > 0.12 and p.speed > 2 then load = load + r.jerk end
    p.loose = 0
  end
  if load == p.load then load = load - r.mend * dt end
  p.load = max(0, load)
  p.strain = clamp(max(p.load, (gap - p.rope - 2) / (r.snap - p.rope - 2)), 0, 1) -- outrunning it shows as well
  -- the best thing to do now, for the display
  p.tip = (p.loose or 0) > 0.12 and 'FLOOR IT' or (s.nitro or 0) > 0.2 and 'NITROUS' or s.speed < 9 and 'FLOOR IT' or 'WEAVE'
  if p.load >= 1 then return self:dropStrap('beaten', 'grapple_snapped', ', the strap is broken') end

  if self.G.pull then
    local mass = clamp((s.mass or 1500) / (u.mass or 1800), 0.4, 1.5)
    local b = min(a * mass, r.mostPolice)
    self.G.pull(s, rx * a, ry * a, 0, 0.15, false)
    self.G.pull(u, -rx * b, -ry * b, 0, 0.15, true)
  end
end

function Gadgets:updateNet(dt, s)
  local n, o = self.net, M.NET
  if not n then return end
  n.time, n.wrap = n.time + dt, min(1, n.wrap + dt / o.wrap)
  n.tied = self.strap and self.strap.on or false
  if not n.tied then n.hold = n.hold - s.speed * dt / o.metres - dt / o.time end
  n.firm, n.strain = max(0, n.wrap * n.hold), clamp(1 - n.hold, 0, 1)
  if n.hold <= 0 then
    self.net = nil
    if self.G.net then self.G.net(s, n.side, 0) end
    self:finish('net', 'off', n.unit)
    return self:tell('net_off', n.unit, n.unit.name .. ', the net is off the wheel')
  end
  n.send = n.send - dt
  if n.send <= 0 and self.G.net then
    n.send = o.send
    self.G.net(s, n.side, o.hold)
  end
end

-- For the driver: how hard this car should brake because its strap is on, 0..1. nil = it has no strap out, drive as always.
function Gadgets:wantsBrake(id)
  local p = self.strap
  if p and p.on and p.id == id then return p.brake end
end

-- How this car has to drive while it aims, goes for the bump or has its strap on: x, y, z to steer at and the speed. nil = as always.
-- Without it the pack keeps swapping places and few of them ever get a shot
function Gadgets:orders(id)
  local s, p, e = self.suspect, self.strap, self.emp
  if not s then return end
  local u, speed
  if p and p.id == id then
    u = p.unit
    speed = p.on and max(0, u.speed - 2.5 * p.brake) or s.speed + clamp((p.gap - 4) * 0.8, -3, 4)
  elseif e and e.id == id then
    u = e.unit
    speed = s.speed + clamp(e.gap * 0.8, 2.5, 7) -- a firm bump, not a crash
  else return end
  return s.x + (s.vx or 0) * 0.2, s.y + (s.vy or 0) * 0.2, s.z, speed
end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

-- suspect: x, y, z, dx, dy, vx, vy, speed, length, width, id, mass (kg), boost (its nitrous is on), nitro (0..1 left); the last three optional. units: see dev_tests/INTERFACES.md
-- heatLevel 1..5; 0 or nil: nothing new is started. Call it only while the chase is on (it runs, not caught)
function Gadgets:update(dt, suspect, units, heatLevel)
  if not dt or dt <= 0 or not suspect or not suspect.x or not suspect.dx then return end
  dt = min(dt, 0.1)
  self.time, self.suspect = self.time + dt, suspect
  if self.x and (suspect.x - self.x) ^ 2 + (suspect.y - self.y) ^ 2 > (10 + suspect.speed * 0.3) ^ 2 then -- the car was reset or moved, that repairs it
    if (self.stun > 0 or self.net) and self.G.off then self.G.off(suspect) end
    self.stun, self.stunTime, self.emp, self.net = 0, 0, nil, nil
  end
  self.x, self.y = suspect.x, suspect.y
  heatLevel = heatLevel or 0
  self:updateStrap(dt, suspect, units, heatLevel)
  self:updateNet(dt, suspect)
  self:updateEmp(dt, suspect, units, heatLevel)
end

-- What the driver of the suspect's car gets to read: a list of {text, how, level 0..1 or nil, by, color}, most urgent first.
-- The list is used again and again, so do not keep it
function Gadgets:warnings()
  local list, n = self.lines, 0
  local function add(kind, text, how, level, by)
    n = n + 1
    local w = list[n] or {}
    w.kind, w.text, w.how, w.level, w.by = kind, text, how, level, by and by.name
    list[n] = w
  end
  local e, p, o = self.emp, self.strap, self.net
  if self.stun > 0 then add('power', 'NO POWER', format('Steering and brakes work. Engine back in %.1f s', self.stun), 1 - self.stun / self.stunTime, self.stunBy) end
  if p and p.on then add('strap', 'NET ON YOUR WHEEL', 'Weave, floor it or use nitrous to tear it off', p.strain, p.unit)
  elseif o then add('strap', 'NET STILL ON THE WHEEL', 'Keep moving, it is coming off', 1 - o.hold)
  elseif p and p.fly then add('aim', 'NET COMING', 'Swerve', 1, p.unit)
  elseif p and p.aim > 0.1 then add('aim', 'GRAPPLER AIMING', 'Swerve out of line, or change speed', p.aim, p.unit) end
  if e then add('emp', 'EMP RIGHT BEHIND YOU', 'Do not let it bump you', nil, e.unit) end
  local l = self.last
  if n == 0 and l and self.time - l.time < 1.8 then
    if l.result == 'off' or l.result == 'beaten' and l.gadget ~= 'emp' then add('good', l.gadget == 'net' and 'WHEEL IS FREE' or 'GRAPPLER MISSED', nil, nil)
    elseif l.gadget == 'emp' and l.result == 'over' and self.stunTime > 0 then add('good', 'ENGINE IS BACK', nil, nil) end
  end
  for i = #list, n + 1, -1 do list[i] = nil end
  return list
end

-- For the HUD, plain values. The same table every time, so do not keep it.
-- wheel: nil, 'RL' or 'RR'; firm 0..1: how firmly the net sits on it; tied: the strap to the police car holds too
-- emp: the engine is off, empLeft s; empUnit: name of the car that is going for the bump
-- grappler: nil, 'aiming', 'thrown', 'on'; by: name of that car; aim 0..1
local facts = {}
function Gadgets:hud()
  local n, p, e = self.net, self.strap, self.emp
  facts.wheel, facts.side, facts.firm, facts.tied = n and n.wheel, n and n.side, n and n.firm or 0, n and n.tied or false
  facts.emp, facts.empLeft, facts.empUnit = self.stun > 0, self.stun, e and e.unit.name
  facts.grappler = p and (p.on and 'on' or p.fly and 'thrown' or p.aim > 0.1 and 'aiming') or nil
  facts.by, facts.aim = facts.grappler and p.unit.name or nil, p and p.aim or 0
  return facts
end

-- for the result file and the trace: short, plain values
function Gadgets:report()
  local r = {}
  for name, c in pairs(self.count) do r[name] = {used = c.used, hit = c.hit, beaten = c.beaten} end
  return r
end

-- one word about right now, for a trace line or a label
function Gadgets:doing(id)
  local e, p = self.emp, self.strap
  if p and p.id == id then return p.on and 'Net on, braking' or p.fly and 'Throwing the net' or 'Aiming the grappler' end
  if e and e.id == id then return 'Going for the EMP bump' end
end

return M
