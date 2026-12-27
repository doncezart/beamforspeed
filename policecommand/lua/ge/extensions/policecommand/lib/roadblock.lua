-- What a car in a roadblock does: wait, and get out of everybody's way afterwards. There are two kinds (site.kind):
--   static        stands there and does not move, whatever the suspect does. Once that is past, it backs straight up.
--   anticipating  waits at the side, drives forward to close the gap when the suspect is nearly there, and once that is past it
--                 goes on forward, off the road or as close to the far edge as it gets.
-- The rule everybody can count on: it does that at once, whatever else is going on. The others know the kind from the start, and so
-- the lane that will be open and when (M.lane), and keep their speed. Only when all of them are through does it join in.
-- Plain maths and no game calls, so it can be tested outside BeamNG.
--
-- A site is made by dispatch.lua and shared by all cars of one roadblock (u.solo.site):
--   x, y, z, dx, dy (the way the suspect comes), radius (half the road), left, right (true = nobody gets past beside the road
--   there, false = open and flat, nil = not known), spikes, cars = units, strips = strips still lying there,
--   line = the road from here on, as a list of {x, y, z}; passed / turned / stopped: set by watch()
-- Across the road everything is measured from its middle, right = positive ("lat").

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local habits = require('/lua/ge/extensions/policecommand/lib/habits')

local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local WATCH = 8                         -- s before the suspect arrives it looks where that is heading
local SHIFT = 3                         -- m from its post: more than that and somebody has pushed it
local TURN = 5.5                        -- m, turning circle of a police car (radius)
local PASS = 2.6                        -- m a police car needs to get through
local SQUEEZE = 2.1                     -- m it can just get through, slowly
local YIELD = 4.5                       -- s: a police car that is this close goes first
local BACK_UP, REACT = 6, 0.3            -- m/s2 and s: how quickly it gets going, engine already revving (pursuit.lua helps it along)
local EARLY = 0.8                       -- s before the suspect arrives the gap is closed
local REV = 7                           -- s before the suspect arrives the engine comes up
local LONGEST = 80                      -- s, no roadblock stands longer than this
local AGREED = 3.3                      -- m: the lane the others go through, on the side the blocker leaves first. Nobody waits for more
local INTO_GEAR = 0.6                   -- s: a car that backs up needs this long to get into reverse, so it does that while the suspect passes

---------------------------------------------------------------------------------------------------
-- The suspect and the site
---------------------------------------------------------------------------------------------------

-- metres past the site and metres right of the middle of the road
function M.at(site, x, y)
  local rx, ry = x - site.x, y - site.y
  return rx * site.dx + ry * site.dy, rx * site.dy - ry * site.dx
end

-- half of what a car takes up across the road and along it
function M.half(site, u)
  local c, s = abs(u.dx * site.dx + u.dy * site.dy), abs(u.dx * site.dy - u.dy * site.dx)
  local length, width = u.length or 4.8, u.width or 1.95
  return (length * s + width * c) * 0.5, (length * c + width * s) * 0.5
end

-- Is the suspect past it, has it turned off or stopped in front of it? onRoute: does its road still lead here (nil = no idea)
function M.watch(site, suspect, onRoute, dt)
  site.time = (site.time or 0) + dt
  local along, lat = M.at(site, suspect.x, suspect.y)
  local _, half = M.half(site, suspect)
  local away = sqrt((suspect.x - site.x) ^ 2 + (suspect.y - site.y) ^ 2)
  site.away, site.along, site.lat, site.tail = away, along, lat, along - half
  site.nearest = min(site.nearest or away, away)
  if along < -1 then site.ahead = true end
  -- how long until it is here
  local to = suspect.vx and away > 1 and -(suspect.vx * (suspect.x - site.x) + suspect.vy * (suspect.y - site.y)) / away or suspect.speed
  if away > 60 and onRoute ~= false then to = max(to, suspect.speed) end -- the road may wind on the way here
  site.eta = along < 0 and to > 1 and max(0, away - half) / to or 99
  if along >= 0 and along < half + 0.5 then site.eta = 0 end
  if onRoute == false then site.off = (site.off or 0) + dt elseif onRoute then site.off = 0 end
  local further = away - site.nearest
  site.stillFor = suspect.speed < 2 and away < 150 and (site.stillFor or 0) + dt or 0
  if site.passed or site.turned then return end
  if site.shut and site.ahead and along - half > 0.4 and abs(lat) > site.radius + 9 then site.turned = true -- it took another road
  elseif site.ahead and along - half > 0.4 and away < 70 then site.passed = true
  elseif (site.off or 0) > 1.5 and further > 15 or further > 70 then site.turned = true end
  site.stopped = site.stillFor > (away < 60 and 3 or 8)
end

-- metres to the right for every metre along its nose
function M.across(site, u) return u.dx * site.dy - u.dy * site.dx end

-- How far this car still has to go until it is out of the way: metres along its nose, less than 0 = backwards. nil if it can not
function M.toClear(site, u)
  local solo = u.solo
  if u.out or u.gone or not solo or solo.site ~= site or not solo.rest or solo.jammed or solo.move == 'ahead' then return end
  local side = M.across(site, u)
  local out = solo.rest >= 0 and 1 or -1 -- the side it should go to
  local left = solo.rest - select(2, M.at(site, u.x, u.y))
  if left * out < 0.2 then return 0 end
  local ahead = site.kind == 'anticipating'
  if side * out * (ahead and 1 or -1) < 0.4 then return end -- it has been turned round: that would not open anything
  return ahead and max(0, left / side) or min(0, left / side)
end

-- The lane the others can count on: middle, width, and in how many seconds it is open. nil: nobody here will move
function M.lane(site)
  if site.spikes or site.gate then return end
  if site.kind == 'chaser' then -- the other lane is free from the start
    local middle, width = M.passage(site)
    return middle, width, 0
  end
  local longest
  local movers, mover, middle, width = 0, nil, nil, nil
  for _, u in ipairs(site.cars) do if (M.toClear(site, u) or 0) ~= 0 then movers, mover = movers + 1, u end end
  middle, width = M.passage(site, nil, true)
  -- One car that moves: the lane is the part furthest away from where it stands then, because that part is free first
  local less = 0
  if movers <= 1 and width > AGREED then
    if mover then
      local d = M.toClear(site, mover)
      local after = select(2, M.at(site, mover.x, mover.y)) + d * M.across(site, mover)
      less = (width - AGREED) / max(0.2, abs(M.across(site, mover)))
      middle = middle + (after > middle and -1 or 1) * (width - AGREED) * 0.5
      width = AGREED
    end
  end
  for _, u in ipairs(site.cars) do
    local d = M.toClear(site, u)
    if d then
      -- one that still waits at the side will have closed the gap by then, and starts from there
      local solo = u.solo
      if solo.close and not (site.passed or site.turned) then d = (solo.rest - solo.close) / max(0.2, abs(M.across(site, u))) end
      d = max(0, abs(d) - less)
      local v = min(8, u.solo.move == 'off' and (u.speed or 0) or 0)
      local t = d < 0.3 and 0 or (v > 0.5 and 0 or REACT) + (sqrt(v * v + 2 * BACK_UP * d) - v) / BACK_UP
      longest = max(longest or 0, t)
    end
  end
  if not longest then return end
  -- What is free already stays free: then nobody has to wait for anything. (One that drives forward still closes that first.)
  if longest > 0 and not (site.passed or site.turned) then longest = longest + min(site.eta or 99, 99)
  elseif not (site.passed or site.turned) and site.kind == 'anticipating' then longest = min(site.eta or 99, 99) + 0.1 end
  return middle, width, longest
end

-- where this car will stand when it is out of the way, for drivers that would brake for it: x, y, or nil while it is just there
function M.later(u)
  local site = u.solo and u.solo.site
  if not site or site.spikes or site.gate then return end
  local d = M.toClear(site, u)
  if d then return u.x + u.dx * d, u.y + u.dy * d, abs(d * M.across(site, u)) end
end

-- Free passages between the cars, and between them and the edge. Returns the middle (lat) and the width of the widest one.
local from, to, order = {}, {}, {} -- reused
local function spans(site, skip, later)
  local n = 0
  for _, u in ipairs(site.cars) do
    if u ~= skip and not u.gone and u.x then
      local along, lat = M.at(site, u.x, u.y)
      if later then lat = lat + (M.toClear(site, u) or 0) * M.across(site, u) end
      if abs(along) < 13 and abs(lat) < site.radius + 8 then
        local h = M.half(site, u)
        n = n + 1
        from[n], to[n], order[n] = lat - h, lat + h, u
      end
    end
  end
  for i = 2, n do -- sorted from left to right
    local a, b, u, k = from[i], to[i], order[i], i - 1
    while k > 0 and from[k] > a do from[k + 1], to[k + 1], order[k + 1], k = from[k], to[k], order[k], k - 1 end
    from[k + 1], to[k + 1], order[k + 1] = a, b, u
  end
  return n
end

-- later: as it will be when all of them are out of the way
function M.passage(site, skip, later)
  local n = spans(site, skip, later)
  local lo = -site.radius - (site.left == true and 0 or 0.5)
  local hi = site.radius + (site.right == true and 0 or 0.5)
  local best, middle, at = 0, 0, lo
  for i = 1, n + 1 do
    local stop = i <= n and min(from[i], hi) or hi
    if stop - at > best then best, middle = stop - at, (stop + at) * 0.5 end
    if i <= n then at = max(at, to[i]) end
  end
  return middle, best
end

-- Has it been pushed off its post? Then nobody is holding the string of the strip.
function M.displaced(u)
  local solo = u.solo
  if u.out or u.gone or not solo or not solo.site then return true end
  if solo.phase == 'clear' then return solo.pushed or false end
  if not solo.px then return false end
  local rx, ry = u.x - solo.px, u.y - solo.py
  local along, aside = rx * solo.nx + ry * solo.ny, abs(rx * solo.ny - ry * solo.nx)
  return aside > 1.6 or abs(along) > (solo.close and 2 * solo.site.radius + 5 or SHIFT) or u.dx * solo.nx + u.dy * solo.ny < 0.88
end

---------------------------------------------------------------------------------------------------
-- While it is coming
---------------------------------------------------------------------------------------------------

-- where the suspect will be, across the road, when it gets here
local function predict(site, suspect, tracker, env, dt)
  local near = site.away < 70
  local off = near and site.lat or tracker.roadOffset or 0
  local rate = 0
  if site.offFrom == near and site.lastOff and dt > 0 then rate = clamp((off - site.lastOff) / dt, -5, 5) end
  site.rate = (site.rate or 0) + (rate - (site.rate or 0)) * min(1, dt * 4)
  site.lastOff, site.offFrom = off, near
  local at = off + site.rate * min(site.eta, 1.5)
  if env and env.habits then -- it has a favourite side for getting past
    local h = habits.guess(env.habits)
    at = at + 1.5 * (h.pass or 0) * (h.sure or 0)
  end
  site.aim = clamp(at, -site.radius - 0.5, site.radius + 0.5)
end

local function hold(u) return u.x + u.dx * 10, u.y + u.dy * 10, u.z, 0, false end

-- The car of an anticipating roadblock: across the road in one go, late enough that the suspect has already chosen the gap in front of
-- its nose. When that heads for the road behind its tail there is nothing to close: then it stays where it is.
local function lunge(u, site)
  local solo = u.solo
  local side = M.across(site, u)
  if abs(side) < 0.35 then return end
  local out = side > 0 and 1 or -1
  local lat = select(2, M.at(site, u.x, u.y))
  local goal = solo.went and solo.close or clamp(site.aim * out + 1, lat * out, solo.close * out) * out -- a bit further than it is aiming
  local need = (goal - lat) / side
  if not solo.went then
    if need < 0.6 then return end
    if site.eta > REACT + sqrt(2 * need / BACK_UP) + EARLY then return end
    solo.went = true
  end
  if need < 0.2 then return end
  u.launch = true
  return u.x + u.dx * 10, u.y + u.dy * 10, u.z, min(9, sqrt(2 * BACK_UP * need) + 0.4), false
end

---------------------------------------------------------------------------------------------------
-- Afterwards: out of the way
---------------------------------------------------------------------------------------------------

-- place on the road from the site on: metres along it, metres right of the middle, direction
local function onLine(site, x, y)
  local along, lat = M.at(site, x, y)
  local line = site.line
  if along < 8 or not line or not line[2] then return along, lat, site.dx, site.dy end
  local best, sum, s, l, dx, dy = math.huge, 0, along, lat, site.dx, site.dy
  for i = 1, #line - 1 do
    local a, b = line[i], line[i + 1]
    local ex, ey = b[1] - a[1], b[2] - a[2]
    local len = sqrt(ex * ex + ey * ey)
    if len > 0.01 then
      ex, ey = ex / len, ey / len
      local px, py = x - a[1], y - a[2]
      local t = clamp(px * ex + py * ey, 0, len)
      local d = (px - ex * t) ^ 2 + (py - ey * t) ^ 2
      if d < best then best, s, l, dx, dy = d, sum + t, px * ey - py * ex, ex, ey end
      sum = sum + len
    end
  end
  return s, l, dx, dy
end

local function lineAt(site, s, lat)
  local line = site.line
  local x, y, z, dx, dy = site.x + site.dx * s, site.y + site.dy * s, site.z, site.dx, site.dy
  if s > 0 and line and line[2] then
    local left = s
    for i = 1, #line - 1 do
      local a, b = line[i], line[i + 1]
      local ex, ey = b[1] - a[1], b[2] - a[2]
      local len = sqrt(ex * ex + ey * ey)
      if len > 0.01 then
        ex, ey = ex / len, ey / len
        x, y, z, dx, dy = a[1] + ex * left, a[2] + ey * left, a[3] + (b[3] - a[3]) * min(1, left / len), ex, ey
        if left <= len then break end
        left = left - len
      end
    end
  end
  return x + dy * lat, y - dx * lat, z
end

-- where another police car is going to cross the site, sideways from the middle: its own path if it has one, else its nose
local function crossing(site, o)
  local path = o.path
  local a0, l0 = M.at(site, o.x, o.y)
  if path then
    for i = 1, #path - 1, 2 do
      local a, l = M.at(site, path[i], path[i + 1])
      if a0 < 0 and a >= 0 or a0 > 0 and a <= 0 then
        local t = a0 / (a0 - a)
        return l0 + (l - l0) * t
      end
      a0, l0 = a, l
    end
    return clamp(l0, -site.radius, site.radius)
  end
  if o.aimX and (o.wantSpeed or 0) > 1 then
    local a, l = M.at(site, o.aimX, o.aimY)
    if a0 * a < 0 then return l0 + (l - l0) * a0 / (a0 - a) end
    return clamp(l, -site.radius, site.radius)
  end
  return clamp(l0, -site.radius, site.radius)
end

-- The police cars that want to come through here: seconds until the first one, and how full each half of the road gets.
local function traffic(site, u, units)
  local first, leftFull, rightFull = 99, 0, 0
  for _, o in ipairs(units) do
    if o ~= u and not o.out and not o.gone and o.x and not (o.solo and o.solo.site == site) then
      local rx, ry = u.x - o.x, u.y - o.y
      local dist = max(0.1, sqrt(rx * rx + ry * ry))
      local speed = o.speed or 0
      local toward = (o.dx * rx + o.dy * ry) / dist
      local eta
      if dist < 9 and speed > 2 then eta = 0 -- going by right now
      elseif speed > 3 and toward > 0.6 and dist < 140 then eta = max(0, dist - 5) / (speed * toward) end
      if eta and eta < 8 then
        first = min(first, eta)
        local lat = crossing(site, o)
        if lat < 0 then leftFull = leftFull + 1 / (1 + eta) else rightFull = rightFull + 1 / (1 + eta) end
      end
    end
  end
  return first, leftFull, rightFull
end

local function path(u, site, s, lat, lane)
  local solo = u.solo
  local list = solo.path or {}
  for i = 1, 6 do
    local k = min(1, i / 3)
    list[i * 2 - 1], list[i * 2] = lineAt(site, s + 3 + i * 5, lat + (lane - lat) * k)
  end
  solo.path, u.path = list, list
end

local function clear(u, site, units, dt)
  local solo = u.solo
  solo.clearFor = (solo.clearFor or 0) + dt
  if solo.clearFor > 16 then return end -- whatever is wrong here, the chase needs it more
  local first, leftFull, rightFull = traffic(site, u, units)
  local s, lat, dx, dy = onLine(site, u.x, u.y)
  local straight = u.dx * dx + u.dy * dy
  local width = (u.width or 1.95) * 0.5
  if solo.job == 'gate' and straight < -0.3 then -- it has to turn round anyway, the others know how to do that
    if first > YIELD or solo.clearFor > 6 then return end
    local x, y, z, v, push = hold(u)
    return x, y, z, v, push, 'Letting the others through'
  end

  -- first of all, and without looking at anybody: out of the way
  local go = not solo.backed and M.toClear(site, u)
  if go and abs(go) > 0.25 and solo.clearFor < 6 then
    local way = go < 0 and -1 or 1
    solo.move, u.launch = 'off', true
    solo.stillFor = (u.speed or 0) < 0.4 and (solo.stillFor or 0) + dt or 0
    if solo.stillFor < 1.8 then return u.x + u.dx * 10 * way, u.y + u.dy * 10 * way, u.z, way * clamp(sqrt(2 * BACK_UP * abs(go)), 1.5, 9), false, way < 0 and 'Backing out of the way' or 'Driving off the road, out of the way' end
    solo.jammed = true -- something behind it: from now on the others see it as it stands
  end
  if solo.move == 'off' then solo.move = nil end
  solo.backed = true

  if not solo.move then
    local _, room = M.passage(site)
    local open = solo.job == 'gate' or room >= PASS
    local busy = site.going and site.going ~= u and site.going.solo and site.going.solo.site == site and site.goingFor < 3.5
    local go = false
    if busy then -- one after the other, or they meet in the middle
    elseif open then go = first > YIELD or solo.clearFor > 9 and first > 1.2
    else go = first > (room >= SQUEEZE and solo.clearFor < 6 and YIELD or 1.1) end -- it could not get away: open the road for them
    if not go then
      u.ready = true
      local x, y, z, v, push = hold(u)
      return x, y, z, v, push, 'Letting the others through'
    end
    site.going, site.goingFor = u, 0
    solo.moveFor, solo.move = 0, 'ahead'
    -- the half of the road the others do not want; its own one costs nothing
    local home = solo.home or lat
    local mine = home < 0 and -1 or 1
    local here, there = mine < 0 and leftFull or rightFull, mine < 0 and rightFull or leftFull
    if abs(home) < 0.4 then mine = leftFull < rightFull and -1 or 1
    elseif here > there + 0.25 then mine = -mine end
    solo.lane = mine * max(0, min(site.radius * 0.5, site.radius - width - 0.3))
  end

  solo.moveFor = solo.moveFor + dt
  if solo.moveFor > 8 then return end
  if first < YIELD and first > 0 and (u.speed or 0) < 1.5 and straight < 0.92 and solo.moveFor < 2 and solo.clearFor < 9 and select(2, M.passage(site)) >= SQUEEZE then
    solo.move = nil -- somebody turned up before it got going
    local x, y, z, v, push = hold(u)
    return x, y, z, v, push, 'Letting the others through'
  end
  local ready = straight > 0.92 and abs(lat - solo.lane) < 1.2
  if ready and (first > YIELD or solo.moveFor > 6) then return end -- in line with the road and nobody right behind: join in
  local look = clamp((u.speed or 0) * 0.8 + 6, 8, 18)
  local x, y, z = lineAt(site, s + look, solo.lane)
  path(u, site, s, lat, solo.lane)
  u.launch = true
  return x, y, z, straight < 0.75 and 7 or 20, false, ready and 'Keeping to the side for the others' or 'Clearing the road'
end

---------------------------------------------------------------------------------------------------

-- The interceptor (site.kind == 'chaser'): waits at an angle across one lane, and is off as soon as it can be up to speed by the time the
-- suspect gets past. How many seconds before it arrives is that? pull: m/s2 it gets away with
local LATEST, SOONEST = 0.9, 4.5 -- s
function M.launchTime(speed, pull)
  local t = max(0, speed - 4) / pull -- until it is nearly as fast
  return clamp(t - 0.5 * pull * t * t / max(1, speed) + REACT, LATEST, SOONEST)
end

local function waitToIntercept(team, u, site, suspect, env)
  local solo = u.solo
  local eta = site.eta or 99
  local slow = suspect.speed < 5 and (site.away or 999) < 160 and (site.stillFor or 0) > 1
  local pull = 5 + 2 * (u.power and u.power.fast or 0.8)
  local near = eta < M.launchTime(suspect.speed, pull) and (site.away or 999) < 420
  if near and not site.turned and not site.passed or site.passed then
    if team.sayOnce then team:sayOnce(u.name .. ' is moving to intercept', 'cutoff', u) end
    u.solo = {job = 'intercept', line = site.run, time = 0, lane = clamp(solo.home or 0, -site.radius + 1.2, site.radius - 1.2)}
    u.launch = true
    return u.x + u.dx * 12, u.y + u.dy * 12, u.z, 30, false, 'Moving to intercept'
  end
  -- it stopped or went another way, or somebody ran into this car: nothing to wait for
  if slow and env and env.net and env.net.shadow then -- back down the road to it
    local line = env.net:shadow(u, suspect.x, suspect.y, suspect.z or u.z)
    if line then
      u.solo = {job = 'intercept', back = true, line = line, time = 0, lane = 0}
      local x, y, z = line:at(12)
      return x, y, z, 8, false, 'Going for it'
    end
  end
  if slow or site.turned or solo.clock > LONGEST or M.displaced(u) or solo.lostFor > 15 then return end
  if eta < REV then u.ready = true end
  local x, y, z, v, push = hold(u)
  return x, y, z, v, push, 'Interceptor waiting'
end

-- Called every frame for u.solo.job == 'post' and 'gate'. Returns x, y, z, speed, push, text, or nil when the job is done.
-- Negative speed = back up towards the point.
function M.post(team, u, units, suspect, tracker, env, dt)
  local solo = u.solo
  local site = solo.site
  if not site then return end
  solo.clock = (solo.clock or 0) + dt
  if not solo.px then solo.px, solo.py, solo.nx, solo.ny = u.x, u.y, u.dx, u.dy end
  if not solo.home then solo.home = select(2, M.at(site, u.x, u.y)) end
  if site.going == u then site.goingFor = site.goingFor + dt end

  if site.kind == 'chaser' then
    solo.lostFor = env and env.lost and (solo.lostFor or 0) + dt or 0
    return waitToIntercept(team, u, site, suspect, env)
  end
  if solo.phase ~= 'clear' then
    local pushed = M.displaced(u)
    local over
    if solo.job == 'gate' then
      local trap = site.trap
      over = not trap or trap.passed or trap.turned or trap.done or solo.clock > LONGEST or site.passed
    else
      over = site.passed or site.turned or solo.clock > LONGEST
      if site.stopped or suspect.speed < 2 and (site.away or 99) < 12 then return end -- it stands in front of them: go and get it
    end
    if (env and env.lost) then solo.lostFor = (solo.lostFor or 0) + dt else solo.lostFor = 0 end
    if over or pushed or solo.lostFor > 15 then
      solo.phase, solo.pushed, solo.clearFor, solo.move = 'clear', pushed, 0, nil
      if site.passed and not site.spikes and solo.job == 'post' and not site.said and team.sayOnce then
        site.said = true
        team:sayOnce('It got past the roadblock', 'roadblock_passed', u)
      end
    end
  end
  if solo.phase == 'clear' then return clear(u, site, units, dt) end

  if solo.job == 'gate' then
    local x, y, z, v, push = hold(u)
    return x, y, z, v, push, 'Closing off the side road'
  end
  local eta = site.eta or 99
  if site.predicted ~= site.time then -- once per frame, whoever comes first
    site.predicted = site.time
    if eta < WATCH then predict(site, suspect, tracker, env, dt) end
  end
  if solo.close and site.aim and not solo.blocked and not (env and env.lost) then
    local x, y, z, v, push = lunge(u, site)
    if x then
      solo.phase = 'adjust'
      -- something is in its way: leave it at that, the driver would start a big escape
      solo.stuckFor = (u.speed or 0) < 0.3 and (solo.stuckFor or 0) + dt or 0
      if solo.stuckFor > 1.4 then solo.blocked = true end
      return x, y, z, v, push, 'Closing the gap'
    end
  end
  if eta < 1 then solo.phase = 'brace' end
  -- engine up: it has to be gone the moment the suspect is past, or in front of it before that
  if eta < REV and not site.spikes then u.ready = true end
  local x, y, z, v, push = hold(u)
  -- reverse gear while the suspect goes by: it does not move yet, but it is gone at once afterwards
  if site.kind == 'static' and eta < INTO_GEAR and not site.spikes and (M.toClear(site, u) or 0) < -0.25 then x, y, v = u.x - u.dx * 10, u.y - u.dy * 10, -0.1 end
  return x, y, z, v, push, site.spikes and 'Holding the spike strip' or 'Roadblock'
end

return M
