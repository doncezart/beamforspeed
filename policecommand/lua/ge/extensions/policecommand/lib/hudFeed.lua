-- Turns the state of the chase into the small table the screen display (ui/modules/apps/PoliceChaseHud/hud.js) gets.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.
--
-- local feed = hudFeed.new()
-- local data = feed:build(input)      about 20 times a second; the same table every time, so send it at once and do not keep it
-- local list = feed:roads(graph, positions, radius, x, y)   the streets around x, y when it is time to send them again, else nil
-- hudFeed.build(input)                the same with one feed shared by everybody
-- hudFeed.ending('escaped', data)     the last message of a chase: 'escaped', 'busted' or 'stopped'
--
-- input, everything but suspect may be missing:
--   now       s, chase time (try.time)            real     s, a clock that also runs while the game is paused
--   paused    true while the game stands still    hideStock  true: the game's own gauges go away while this display is there
--   suspect   {id, x, y, dx, dy, vx, vy, speed, length, width, limp}
--   damage    the game's damage number of the suspect's car (map.objects[id].damage), and damageStart: the same at the start
--   units     list of police cars, see dev_tests/INTERFACES.md: x, y, dx, dy, speed, length, width, name, seat, kind, power, out, gone,
--             kind 'ram' (or ram = true): the heavy one that comes from ahead and keeps its line. joining, launch, text, solo = {job, site}, strike = {kind, side, phase}
--   coming    number of police cars on their way (#replacements)       wrecked  number of cars that are out for good (#wrecks)
--   heat      lib/heat.lua: {points, level, trend, news}               levels, names = heat.LEVELS, heat.NAMES
--   unseen    s nobody has seen the suspect       trail   s they keep the trail without seeing it (heat.SEARCH[level].trail)
--   lost      true while they have to search      lostFor, giveUp  s searched so far, s until they give up
--   tip       s they know the place because of a call
--   search    chase.search or nil: {active, suspicion 0..1, x, y, radius = where they look, by = who is looking at the suspect}. A unit that
--             looks for it has sight = {range = m, half = half the angle in radians} or nil
--   lookout   chase.lookout or nil: {x, y, r}, only while they have lost the suspect: where it was last seen, and how far around it they look
--   fled      true once the suspect runs          arrest  0..1, the arrest meter      caught  true = in custody
--   gadgets   lib/gadgets.lua: {emp, stun, stunTime, strap}. strap.on: threat 'hooked' with lv = 1 - strap.strain (what it has left), tip = what to do
--   air       helicopter.state() or nil: {x, y, dx, dy, sees, visible, mode}
--   sites     desk.sites: roadblocks {x, y, dx, dy, radius, along, eta, passed, turned, strips, cars}
--   strips    desk.strips: spike strips {x, y, length, site}
--   idle      true outside a chase (Beam for Speed): only the car, its damage and the clocks count, everything else is left out
--   warnings  lib/warnings.lua: list of {kind, level 0..1, eta, x, y, id}. They go out as warn = {k, l, a, d, eta, id}: a = where it comes
--             from, radians clockwise from the nose of the car, d = m. A roadblock or an attack that is missing in the list is added here.
--             Whatever the list calls it: a warning of a unit of kind 'ram' goes out as 'rammer', and one that comes closer from ahead is added
--   alert     {n = running number, text, sub, tone = 'danger'|'bad'|'good'|'info'}, the words at the top; the page shows each n once
--   route     {{x, y}, ...} the road ahead        radio   the newest entry of team.events {time, text, event, seat, team}, with who
--
-- What the player must not learn is left out: whether a roadblock moves (site.kind) and where its gap is.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}
local Feed = {}
Feed.__index = Feed

local min, max, abs, sqrt, floor, huge = math.min, math.max, math.abs, math.sqrt, math.floor, math.huge
local atan2 = math.atan2

M.WARN = {eta = 7, near = 200, far = 450} -- a roadblock is announced this many s, or m, before it. Never further away than far: no spoilers
M.RADAR = 45                              -- m, how far the radar behind the car looks
M.RAMMER = {eta = 8, far = 450}            -- s, m: from here on the heavy one from ahead is announced, should the list not have it
M.WRECK = 45000                           -- damage number of a car that hardly holds together
M.WARNINGS = 8                            -- never more of them at once
M.REACH, M.MOVE, M.AGAIN = 700, 180, 6    -- m of streets that are sent, m until they are sent again, s until they are sent again anyway

local function clamp(v, a, b) return v < a and a or v > b and b or v end
local function round(v, n) return floor(v * n + 0.5) / n end
local function whole(v) return v and v == v and abs(v) < 1e8 and v or 0 end -- never send nan or inf, the page would choke on it

function M.new()
  return setmetatable({
    out = {v = 1, me = {}, heat = {}, units = {}, blocks = {}, news = {}, count = {}, warn = {}},
    pool = {}, blockPool = {}, warnPool = {}, newsPool = {}, routeAt = -1e9, roadsAt = -1e9, newsSeen = {}, radioId = 0, down = 0, top = 0,
  }, Feed)
end

---------------------------------------------------------------------------------------------------
-- Who is about to do what
---------------------------------------------------------------------------------------------------

-- a police car seen from the suspect: m from bumper to bumper (0 = touching), m right of it, how fast it comes closer (m/s), m ahead of it
local function seenFrom(s, u)
  local rx, ry = u.x - s.x, u.y - s.y
  local along, side = rx * s.dx + ry * s.dy, rx * s.dy - ry * s.dx
  local dist = max(0.1, sqrt(rx * rx + ry * ry))
  local uv = u.speed or 0
  local rvx, rvy = (u.dx or 0) * uv - (s.vx or 0), (u.dy or 0) * uv - (s.vy or 0)
  local closing = -(rvx * rx + rvy * ry) / dist
  -- how much of the distance is car: lengthways behind it, sideways next to it
  local lengthy = abs(along) / dist
  local cars = lengthy * ((u.length or 4.8) + (s.length or 4.8)) * 0.5 + (1 - lengthy) * ((u.width or 2) + (s.width or 2)) * 0.5
  return max(0, dist - cars), side, closing, along
end
M.seenFrom = seenFrom

local function sideOf(side) return side < -1.1 and -1 or side > 1.1 and 1 or 0 end

-- The one danger worth a warning, the most urgent first. now = it is happening, not only being prepared
local function threat(self, s, units, gadgets)
  local best, bestRank = nil, 0
  self.threatUnit = nil
  local function offer(rank, kind, u, how, level, side)
    if rank <= bestRank or not u or not u.x then return end
    local gap, right, closing = seenFrom(s, u)
    best = self.threatTable or {}
    self.threatTable, self.threatUnit, bestRank = best, u, rank
    best.k, best.n, best.d, best.c = kind, u.name, round(whole(gap), 10), round(whole(closing), 10)
    best.side = side and side ~= 0 and (side < 0 and -1 or 1) or sideOf(right)
    best.ph, best.lv = how, round(clamp(whole(level), 0, 1), 100)
  end
  if gadgets then
    local p, e = gadgets.strap, gadgets.emp -- the rest of a net without its strap falls off by itself: no sign for that
    if p and p.on then
      offer(100, 'hooked', p.unit, 'now', 1 - (p.strain or 0)) -- what the strap has left: 1 = like new, 0 = torn
      if best then best.wheel, best.tip = type(p.wheel) == 'string' and p.wheel or nil, type(p.tip) == 'string' and p.tip or nil end
    elseif p and p.fly then offer(95, 'grappler', p.unit, 'now', 1)
    elseif p and (p.aim or 0) > 0.1 then offer(70, 'grappler', p.unit, 'soon', p.aim) end
    if e then offer(90, 'emp', e.unit, (e.gap or 9) < 4 and 'now' or 'soon', 1 - clamp((e.gap or 9) / 10, 0, 1)) end
  end
  for _, u in ipairs(units) do
    if u.x and u.dx and not u.out and not u.gone and not u.joining then
      local a = u.strike
      if a and (a.phase == 'strike' or a.phase == 'line up') then
        local gap = seenFrom(s, u)
        local hot = a.phase == 'strike'
        if gap < M.RADAR then
          offer((hot and 80 or 60) - gap * 0.1, a.kind or 'ram', u, hot and 'now' or 'soon', hot and 1 or clamp(1 - gap / 25, 0.2, 0.9), a.kind == 'pit' and a.side or nil)
        end
      elseif not (u.solo and (u.solo.job == 'post' or u.solo.job == 'gate')) then -- nobody planned it, but it will hit
        local gap, _, closing, along = seenFrom(s, u)
        if along < 0 and gap < 30 and closing > 4 and gap / closing < 1.5 then offer(50 - gap * 0.1, 'fast', u, gap / closing < 0.7 and 'now' or 'soon', clamp(1.3 - gap / closing, 0.2, 1)) end
      end
    end
  end
  if best and best.k ~= 'hooked' then best.wheel, best.tip = nil, nil end -- the table is used again
  return best
end

---------------------------------------------------------------------------------------------------
-- Status
---------------------------------------------------------------------------------------------------

-- pullover: not running yet. pursuit: they see you. losing: out of sight, they still have the trail. searching, cooldown: nobody knows
-- where you are; cooldown is the last part. spotted: somebody phoned it in. busting: the arrest meter fills. busted: over.
function M.status(i)
  if i.idle then return 'idle' end
  if i.caught then return 'busted' end
  if i.fled == false then return 'pullover' end
  if (i.arrest or 0) > 0.04 then return 'busting' end
  local part = (i.giveUp or 0) > 0 and clamp((i.lostFor or 0) / i.giveUp, 0, 1) or 0
  if i.lost then return part > 0.6 and 'cooldown' or 'searching' end
  if (i.tip or 0) > 0 then return 'spotted' end
  if (i.unseen or 0) > 1.2 then return 'losing' end
  return 'pursuit'
end

-- How far it is with getting away: 0 to 1, and s left. It begins with the first moment out of sight. First they keep the trail, then they search; what is not
-- worth that they drop earlier, after dropAt s (lib/law.lua). Whichever comes first counts, so the bar is full when it is over
function M.escape(i)
  if not i.giveUp or i.giveUp <= 0 or i.caught or i.fled == false then return 0, 0 end
  local trail, unseen = i.trail or 0, i.unseen or 0
  local all = trail + i.giveUp
  local searched = i.lost or (i.lostFor or 0) > 0 or (i.tip or 0) > 0
  local gone = (searched and trail or min(unseen, trail)) + (i.lostFor or 0)
  local part, left = clamp(gone / all, 0, 1), max(0, all - gone)
  local drop = i.dropAt
  if drop and drop > 0 and drop - unseen < left then part, left = max(part, clamp(unseen / drop, 0, 1)), max(0, drop - unseen) end
  return part, left
end

local function heatPart(h, levels) -- how far it is to the next level, 0..1
  local at, next = levels and levels[h.level or 1], levels and levels[(h.level or 1) + 1]
  if not at then return 0 end
  next = next or 100
  return next > at and clamp(((h.points or 0) - at) / (next - at), 0, 1) or 1
end

local STATE = {post = 'block', gate = 'block'}
local function unitState(u)
  if u.out then return u.text == 'Knocked out' and 'ko' or 'out' end
  if u.strike and u.strike.phase == 'strike' then return 'strike' end
  local post = u.solo and STATE[u.solo.job]
  if post and not (u.solo.site and u.solo.site.passed) then return post end -- also while it revs: that would tell which kind it is
  if u.launch then return 'launch' end
  return post or 'chase'
end

---------------------------------------------------------------------------------------------------
-- Where the dangers come from
---------------------------------------------------------------------------------------------------

local ATTACK = {ram = 'ram', pit = 'ram', swipe = 'ram', head = 'ram', fast = 'ram', emp = 'emp', grappler = 'grapple', hooked = 'grapple'}
local SAME = {chaser = 'ram', cutoff = 'ram', side = 'ram', rammer = 'ram'} -- the same car, said more exactly

-- radians clockwise from the nose (0 = ahead, pi / 2 = right), and m
function M.angle(s, x, y)
  local rx, ry, dx, dy = x - s.x, y - s.y, s.dx or 0, s.dy or 1
  return atan2(rx * dy - ry * dx, rx * dx + ry * dy), sqrt(rx * rx + ry * ry)
end

local function warn(self, n, s, kind, level, eta, x, y, id) -- gives back how many there are now
  if n >= M.WARNINGS or type(kind) ~= 'string' or not x or not y or x ~= x or y ~= y then return n end
  n = n + 1
  local t = self.warnPool[n] or {}
  self.warnPool[n], self.out.warn[n] = t, t
  local a, d = M.angle(s, x, y)
  t.k, t.l, t.a, t.d = kind, round(clamp(whole(level), 0, 1), 100), round(whole(a), 1000), floor(whole(d) + 0.5)
  t.eta, t.id = eta and whole(eta) < 100 and round(max(0, whole(eta)), 10) or nil, id
  return n
end

local NONE = {}
local function isRam(u) return u.ram == true or u.kind == 'ram' end
local function ramOf(units, id) -- the heavy one with this number, if it is one
  if id == nil then return end
  for _, u in ipairs(units) do if u.id == id then return isRam(u) and u or nil end end
end
local function warnings(self, i, s, danger, ahead, aheadX, aheadY)
  local out, units, n = self.out.warn, i.units or NONE, 0
  for _, w in ipairs(type(i.warnings) == 'table' and i.warnings or NONE) do
    if type(w) == 'table' then n = warn(self, n, s, ramOf(units, w.id) and 'rammer' or w.kind, w.level, w.eta, w.x, w.y, w.id) end
  end
  for _, u in ipairs(units) do
    if isRam(u) and u.x and u.dx and not u.out and not u.gone and not u.joining then
      local there = false
      for k = 1, n do there = there or out[k].id == u.id end
      local gap, _, closing, along = seenFrom(s, u)
      if not there and along > 0 and closing > 3 and gap < M.RAMMER.far and gap / closing < M.RAMMER.eta then
        n = warn(self, n, s, 'rammer', 1 - gap / closing / M.RAMMER.eta, gap / closing, u.x, u.y, u.id)
      end
    end
  end
  local told = n
  -- what the list does not say, so that nothing is lost when it is not there
  local u = danger and self.threatUnit
  if u and u.x then
    local kind, there = ATTACK[danger.k] or 'ram', false
    for k = 1, told do there = there or out[k].k == kind and (out[k].id == nil or out[k].id == u.id) or out[k].id == u.id and SAME[out[k].k] == kind end
    if not there then n = warn(self, n, s, kind, danger.ph == 'now' and max(danger.lv, 0.85) or danger.lv * 0.8, nil, u.x, u.y, u.id) end
  end
  if ahead then
    local kind, there = (ahead.k == 'spikes' or ahead.k == 'chaser') and ahead.k or 'block', false
    for k = 1, told do there = there or out[k].k == kind or ahead.k == 'both' and out[k].k == 'spikes' end -- one mark is enough for one place
    if not there then n = warn(self, n, s, kind, clamp(1 - ahead.d / 400, 0.15, 1), ahead.eta, aheadX, aheadY) end
  end
  for k = #out, n + 1, -1 do out[k] = nil end
end

---------------------------------------------------------------------------------------------------
-- Everything
---------------------------------------------------------------------------------------------------

function Feed:build(i)
  local o, s = self.out, i.suspect
  if not s or not s.x then return nil end
  o.idle = i.idle and true or nil
  if i.idle then -- nothing of the last chase may shine through, whatever is still in the table
    local t = self.idleInput or {idle = true}
    self.idleInput = t
    t.suspect, t.damage, t.damageStart, t.now, t.real, t.paused, t.hideStock, t.alert = s, i.damage, i.damageStart, i.now, i.real, i.paused, i.hideStock, i.alert
    i = t
    self.down, self.top = 0, 0 -- the next chase counts for itself
  end
  local real = i.real or i.now or 0
  o.on, o.paused, o.hideStock = true, i.paused and true or false, i.hideStock ~= false
  o.t = round(whole(i.now), 100)
  o.clk = i.real and round(whole(i.real), 1000) or nil -- when this was true: the page evens out messages that come late with it
  o.st = M.status(i)

  local me = o.me
  me.x, me.y, me.h = round(whole(s.x), 100), round(whole(s.y), 100), round(atan2(s.dx or 0, s.dy or 1), 1000)
  me.vx, me.vy, me.v = round(whole(s.vx), 100), round(whole(s.vy), 100), round(whole(s.speed), 100)

  local h = i.heat
  if h then
    local t = o.heat or {}
    o.heat = t
    t.l, t.p, t.tr = h.level or 1, round(heatPart(h, i.levels), 100), (h.trend or 0) > 0 and 1 or (h.trend or 0) < 0 and -1 or 0
    t.n = i.names and i.names[h.level or 1] or nil
    self.top = max(self.top, h.level or 1)
    t.top = self.top -- the most it has been, for the end
  else o.heat = nil end

  o.bust = i.caught and 1 or round(clamp(whole(i.arrest), 0, 1), 1000)
  local part, left = M.escape(i)
  local away = (o.st == 'losing' or o.st == 'searching' or o.st == 'cooldown' or o.st == 'spotted') and part > 0
  o.esc = away and round(part, 1000) or 0
  o.escIn = away and max(0, floor(left + 0.99)) or nil

  -- hide and seek: where they look, and how close somebody is to finding the suspect
  local q = i.search
  if q and q.active and not i.caught then
    local t = self.search or {}
    self.search, o.search = t, t
    t.sus = round(clamp(whole(q.suspicion), 0, 1), 100)
    t.x, t.y, t.r = nil, nil, nil
    if q.x and q.y and whole(q.radius) > 0 then t.x, t.y, t.r = round(whole(q.x), 10), round(whole(q.y), 10), round(whole(q.radius), 10) end
    t.by = nil
    for _, u in ipairs(q.by ~= nil and i.units or {}) do -- its name, whatever they say it with
      if q.by == u or q.by == u.id or q.by == u.name then t.by = u.name end
    end
    if not t.by then t.by = type(q.by) == 'string' and q.by or type(q.by) == 'table' and type(q.by.name) == 'string' and q.by.name or nil end
  else o.search = nil end

  -- where it was last seen and how far around it they look: gone at once when somebody sees it
  local l = i.lookout
  if type(l) == 'table' and not i.caught and l.x and l.y and whole(l.r) > 0 then
    local t = self.lookout or {}
    self.lookout, o.lookout = t, t
    t.x, t.y, t.r = round(whole(l.x), 10), round(whole(l.y), 10), round(whole(l.r), 10)
  else o.lookout = nil end

  -- m to a place, s until the suspect is there, and whether the player may know of it already
  local W = M.WARN
  local function near(x, y, site)
    local d = sqrt((x - s.x) ^ 2 + (y - s.y) ^ 2)
    local eta = site and site.eta
    if not eta then
      local to = -((s.vx or 0) * (s.x - x) + (s.vy or 0) * (s.y - y)) / max(1, d)
      eta = to > 1 and d / to or 99
    end
    return d, eta, d < W.far and (d < W.near or eta < W.eta)
  end

  -- police cars. The ones at a roadblock are not on the map before the roadblock is
  local n, active, down = 0, 0, i.wrecked or 0
  for _, u in ipairs(i.units or {}) do
    local _
    local site = u.solo and STATE[u.solo.job] and u.solo.site
    local known = true
    if site and site.x and not site.passed and not u.out then _, _, known = near(site.x, site.y, site) end
    if u.x and u.dx and not u.gone and not u.joining and not known then active = active + 1
    elseif u.x and u.dx and not u.gone and not u.joining then
      n = n + 1
      local t = self.pool[n] or {}
      self.pool[n], o.units[n] = t, t
      t.id, t.n, t.s = u.id or n, u.name, unitState(u)
      t.x, t.y, t.h, t.v = round(whole(u.x), 100), round(whole(u.y), 100), round(atan2(u.dx, u.dy), 1000), round(whole(u.speed), 10)
      t.vx, t.vy = u.vx and round(whole(u.vx), 100) or nil, u.vy and round(whole(u.vy), 100) or nil -- a car that slides or reverses does not go where its nose points
      t.big = u.power and (u.power.heavy or 0) >= 0.7 and 1 or nil
      t.ram = isRam(u) and true or nil
      local see = not u.out and o.search and u.sight or nil -- how far it looks, and half the angle
      t.see, t.fan = see and round(clamp(whole(see.range), 0, 1000), 1) or nil, see and round(clamp(whole(see.half), 0.02, 3.14), 100) or nil
      if u.out then down = down + 1 else active = active + 1 end
    end
  end
  for k = #o.units, n + 1, -1 do o.units[k] = nil end
  self.down = max(self.down, down) -- old wrecks are cleared away, but they stay in the count
  o.count.on, o.count.down, o.count.coming = active, self.down, i.coming or 0

  local a = i.air
  if a and a.x and a.visible ~= false and a.mode ~= 'away' then
    local t = self.air or {}
    self.air, o.air = t, t
    t.x, t.y, t.h, t.sees, t.leaving = round(whole(a.x), 10), round(whole(a.y), 10), round(atan2(a.dx or 0, a.dy or 1), 1000), a.sees and true or false, a.mode == 'leave' or nil
  else o.air = nil end

  -- roadblocks and spikes, as soon as the player may know
  local blocks, b, ahead, aheadD, aheadX, aheadY = o.blocks, 0, nil, huge, nil, nil
  local function add(kind, x, y, dx, dy, half, d, eta, isAhead)
    b = b + 1
    local t = self.blockPool[b] or {}
    self.blockPool[b], blocks[b] = t, t
    t.k, t.x, t.y, t.h, t.w = kind, round(x, 10), round(y, 10), round(atan2(dx, dy), 1000), round(half, 10)
    if isAhead and d < aheadD then
      aheadD, aheadX, aheadY = d, x, y
      ahead = self.ahead or {}
      self.ahead = ahead
      ahead.k, ahead.d, ahead.eta = kind, floor(d + 0.5), eta and eta < 60 and round(max(0, eta), 10) or nil
    end
  end
  for _, site in ipairs(i.sites or {}) do
    if site.x and site.dx then
      local d, eta, known = near(site.x, site.y, site)
      if known then
        local front = not site.passed and not site.turned and (site.along or -1) < 0 and not site.gate
        add(site.kind == 'chaser' and 'chaser' or site.strips and site.strips[1] and 'both' or 'block', site.x, site.y, site.dx, site.dy, site.radius or 4, d, eta, front)
      end
    end
  end
  for _, strip in ipairs(i.strips or {}) do
    if strip.x then
      local site = strip.site
      local covered = false -- the roadblock it lies at already says so
      for _, other in ipairs(i.sites or {}) do if other == site then covered = true end end
      if not covered then
        local dx, dy = site and site.dx or strip.dx or 0, site and site.dy or strip.dy or 1
        local d, eta, known = near(strip.x, strip.y)
        local along = (s.x - strip.x) * dx + (s.y - strip.y) * dy
        if known then add('spikes', strip.x, strip.y, dx, dy, (strip.length or 6) * 0.5, d, eta, along < 0) end
      end
    end
  end
  for k = #blocks, b + 1, -1 do blocks[k] = nil end
  o.ahead = i.caught ~= true and ahead or nil

  local g = i.gadgets
  o.threat = not i.idle and not i.caught and i.fled ~= false and threat(self, s, i.units or {}, g) or nil
  if i.caught then for k = #o.warn, 1, -1 do o.warn[k] = nil end
  else warnings(self, i, s, o.threat, o.ahead, aheadX, aheadY) end

  local call = i.alert
  if type(call) == 'table' and call.text and call.n then
    local t = self.alert or {}
    self.alert, o.alert = t, t
    t.n, t.text, t.sub, t.tone = call.n, tostring(call.text), call.sub and tostring(call.sub) or nil, call.tone or 'info'
  else o.alert = nil end

  if g and (g.stun or 0) > 0 then
    local z = self.zap or {}
    self.zap, o.zap = z, z
    z.left, z.total = round(g.stun, 100), round(max(g.stunTime or 0, g.stun), 100)
  else o.zap = nil end

  -- the last things that pushed the heat up
  local news, k = o.news, 0
  local all = h and h.news or {}
  for at = max(1, #all - 2), #all do
    local e = all[at]
    if (h.time or 0) - (e.time or 0) < 7 then
      k = k + 1
      local t = self.newsPool[k] or {}
      self.newsPool[k], news[k] = t, t
      if not self.newsSeen[e] then
        self.newsId = (self.newsId or 0) + 1
        self.newsSeen[e] = self.newsId
      end
      t.id, t.why, t.p = self.newsSeen[e], e.why, max(1, floor((e.points or 0) + 0.5))
    end
  end
  for at = #news, k + 1, -1 do news[at] = nil end
  if k == 0 and next(self.newsSeen) then self.newsSeen = {} end

  -- the radio: only a new line, a few times, so that none is missed
  local r = i.radio
  if r and r ~= self.radioEntry then self.radioEntry, self.radioId, self.radioUntil = r, self.radioId + 1, real + 0.4 end
  if r and real < (self.radioUntil or 0) then
    local t = self.radioTable or {}
    self.radioTable, o.radio = t, t
    t.id, t.who, t.text = self.radioId, r.who or 'Police', r.text
  else o.radio = nil end

  o.cond = i.damage and round(1 - clamp((max(0, whole(i.damage) - whole(i.damageStart)) / M.WRECK) ^ 0.6, 0, 1), 100) or nil
  if s.limp and s.limp > 0 then o.cond = min(o.cond or 1, round(1 - 0.6 * clamp(s.limp, 0, 1), 100)) end

  -- the road ahead changes twice a second, so it does not go along every time
  if i.route and (i.route ~= self.routeSent or real - self.routeAt > 3) then
    self.routeSent, self.routeAt = i.route, real
    local list, m = {}, 0
    for _, p in ipairs(i.route) do
      local x, y = p[1] or p.x, p[2] or p.y
      if x and y and m < 160 then list[m + 1], list[m + 2], m = round(x, 10), round(y, 10), m + 2 end
    end
    o.route = list
  else o.route = nil end
  return o
end

-- the same without keeping a feed yourself, for a single chase at a time
local shared
function M.build(input)
  shared = shared or M.new()
  return shared:build(input)
end

-- how: 'escaped', 'busted' or 'stopped'. last: what build gave last, for the numbers on the final screen
function M.ending(how, last)
  local h, c = last and last.heat, last and last.count
  return {v = 1, on = false, how = how, t = last and last.t, level = h and h.l, top = h and h.top, down = c and c.down,
    hideStock = how == 'busted' and last and last.hideStock or nil} -- the game's own gauges come back after the final screen; who got away needs them at once
end

---------------------------------------------------------------------------------------------------
-- Streets for the map
---------------------------------------------------------------------------------------------------

local CELL = 250
-- all streets sorted into squares once per map, so that looking some up costs next to nothing
local function sortRoads(graph, positions, radius)
  local cells = {}
  for a, links in pairs(graph) do
    local p = positions[a]
    for b, edge in pairs(links) do
      local q = positions[b]
      if p and q and (tostring(a) < tostring(b) or not (graph[b] and graph[b][a])) then
        local x, y = (p.x + q.x) * 0.5, (p.y + q.y) * 0.5
        local key = floor(x / CELL) * 100000 + floor(y / CELL)
        local list = cells[key]
        if not list then list = {} cells[key] = list end
        local drive = type(edge) == 'table' and edge.drivability or 1
        local big = drive >= 0.9 and min(radius and radius[a] or 4, radius and radius[b] or 4) >= 4.5
        local n = #list
        list[n + 1], list[n + 2], list[n + 3], list[n + 4], list[n + 5] = floor(p.x + 0.5), floor(p.y + 0.5), floor(q.x + 0.5), floor(q.y + 0.5), big and 2 or drive < 0.5 and 0 or 1
      end
    end
  end
  return cells
end

-- flat list: x1, y1, x2, y2, kind (0 track, 1 street, 2 main road). nil while the page still has the right ones
function Feed:roads(graph, positions, radius, x, y, real)
  if not graph or not positions or not x then return end
  real = real or 0
  if graph ~= self.graph then self.graph, self.cells, self.roadX = graph, sortRoads(graph, positions, radius), nil end
  if self.roadX and (x - self.roadX) ^ 2 + (y - self.roadY) ^ 2 < M.MOVE ^ 2 and real - self.roadsAt < M.AGAIN then return end
  self.roadX, self.roadY, self.roadsAt = x, y, real
  local list, n, reach = {}, 0, M.REACH
  for cx = floor((x - reach) / CELL), floor((x + reach) / CELL) do
    for cy = floor((y - reach) / CELL), floor((y + reach) / CELL) do
      local cell = self.cells[cx * 100000 + cy]
      if cell then for k = 1, #cell do n = n + 1 list[n] = cell[k] end end
    end
  end
  return list
end

return M
