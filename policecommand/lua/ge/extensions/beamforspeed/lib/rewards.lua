-- Small money for good driving: jumps, drifts, near misses and so on.
-- Plain tables only and no game calls, so it can be tested outside BeamNG. Units: metres, seconds, m/s.
-- Every frame:  for _, e in ipairs(rewards.update(r, W, dt)) do earn(e.money, e.text) end   (the list is used again, the entries are yours)
-- e = {kind, text, value, unit, money, amount (metres or seconds, for the statistics), combo, mult}. Nothing is paid before it has ended well.
-- All of them feed one chain: another kind, or one more close call, soon after the last one raises the multiplier of everything, and it creeps up
-- while something goes on. What goes on (high speed, wrong side, drift ...) is also worth more per second the longer it lasts.

local M = {}

local sqrt, abs, min, max, floor = math.sqrt, math.abs, math.min, math.max, math.floor
local atan2 = math.atan2 or math.atan
local PI = math.pi

M.MOST, M.MOST_FREE = 120, 1000 -- dollars for one entry, whatever the multiplier; points in freeplay
M.CHAIN = 6                     -- s without anything until the chain is over
M.STEP, M.CREEP, M.TOP = 0.25, 0.02, 5 -- what another kind or one more close call adds to the multiplier, what every second of something adds, the most
M.CRASH = 800                   -- damage within half a second that ends everything that was going on
M.SAME_FAR, M.SAME_LONG = 120, 240 -- m and s: the same trick again this near and this soon...
M.SAME = 0.55                   -- ...pays this much of the last one
M.KIND_FREE, M.ALL_FREE, M.ALL_SPAN = 40, 90, 150 -- dollars of one kind, and of everything, in about the last 4 minutes before it gets less
M.LEAST = 0.05                  -- and what is left of it at the very end
M.FORGET = 240                  -- s
M.SPEEDS = {{200, 0.7}, {230, 1}, {260, 1.4}, {300, 2}, {350, 2.6}} -- km/h, dollars per second at the beginning
M.SPEED_LEAST, M.SPEED_PART = 4, 20 -- s: shorter is nothing; so often it is paid while it goes on
M.GROW, M.GROWN = 15, 3         -- a second is worth twice as much after so many s, and never more than so many times as much
local CLOSE = {near = true, cop = true, needle = true} -- close calls: every single one raises the multiplier

local TEXT = {air = 'AIR TIME', jump = 'LONG JUMP', drift = 'DRIFT', near = 'NEAR MISS', cop = 'CLOSE CALL', needle = 'THREADED', weave = 'TRAFFIC WEAVE',
  speed = 'HIGH SPEED', against = 'WRONG SIDE', clean = 'CLEAN RUN', turn = 'HANDBRAKE TURN', spin = 'FULL TURN', jturn = 'J-TURN', draft = 'SLIPSTREAM', wheels = 'TWO WHEELS'}
M.TEXT = TEXT

local function none(t) for i = #t, 1, -1 do t[i] = nil end return t end

function M.new(o)
  local r = {mph = o and o.mph or false, free = o and o.free or false, mult = 1, itemId = 0, ids = {}, items = {}, itemPool = {}, past = {{}, {}, {}, {}}, pastN = 0, time = 0, frame = 0, list = {}, wait = {}, kinds = {}, combo = 0, comboLeft = 0, paidAt = {}, paidNext = 1, warm = {}, all = 0,
    recs = {}, cops = {}, pool = {}, metCar = {}, metCop = {}, out = {}, quiet = 0, damage = nil, sweep = 0, total = 0,
    air = {on = false, t = 0, off = 0}, land = {on = false}, drift = {on = false}, speed = {t = 0, off = 0, value = 0, part = 0, top = 0},
    against = {t = 0, off = 0, met = 0}, clean = {d = 0, n = 0, slow = 0}, turn = {on = false}, draft = {t = 0, off = 0}, wheels = {t = 0, off = 0},
    passes = {-1e9, -1e9, -1e9, -1e9, -1e9}, passKey = {}, passN = 0}
  for i = 1, 40 do r.paidAt[i] = {kind = false, x = 0, y = 0, time = -1e9} end
  return r
end

---------------------------------------------------------------------------------------------------
-- Money
---------------------------------------------------------------------------------------------------

local function endChain(r)
  r.combo, r.comboLeft, r.mult = 0, 0, 1
  for k in pairs(r.kinds) do r.kinds[k] = nil end
end

local function join(r, kind, again) -- it belongs to the chain now. again: also one that is in it already raises the multiplier
  if r.comboLeft <= 0 then
    endChain(r)
    r.kinds[kind], r.combo = true, 1
  elseif not r.kinds[kind] then
    r.kinds[kind], r.combo, r.mult = true, r.combo + 1, min(M.TOP, r.mult + M.STEP)
  elseif again then r.mult = min(M.TOP, r.mult + M.STEP) end
  r.comboLeft = M.CHAIN
end

-- What `rate` dollars per second are after t s of the same thing: every second is worth more than the one before
local function grown(rate, t)
  local full = M.GROW * (M.GROWN - 1)
  if t <= full then return rate * (t + t * t / (2 * M.GROW)) end
  return rate * (full + full * full / (2 * M.GROW) + (t - full) * M.GROWN)
end
M.grown = grown

-- What dollars of this kind are multiplied with now
local function factorOf(r, kind, x, y)
  local factor = r.mult
  for i = 1, #r.paidAt do -- the same trick at the same place
    local p = r.paidAt[i]
    if p.kind == kind and r.time - p.time < M.SAME_LONG and (p.x - x) ^ 2 + (p.y - y) ^ 2 < M.SAME_FAR ^ 2 then factor = factor * M.SAME end
  end
  if r.free then return factor end -- points buy nothing that matters, so they do not wear out
  -- the same trick all the time, and too much of everything
  local warm = r.warm[kind] or 0
  if warm > M.KIND_FREE then factor = factor * max(M.LEAST, 1 - (warm - M.KIND_FREE) / M.KIND_FREE) end
  if r.all > M.ALL_FREE then factor = factor * max(M.LEAST, 1 - (r.all - M.ALL_FREE) / M.ALL_SPAN) end
  return factor
end

local function worth(r, kind, base, x, y) return floor(min(r.free and M.MOST_FREE or M.MOST, base * factorOf(r, kind, x, y)) + 0.5) end

local function pay(r, e)
  local kind = e.kind
  join(r, kind, CLOSE[kind])
  local money = worth(r, kind, e.base, e.x, e.y)
  local p = r.paidAt[r.paidNext]
  p.kind, p.x, p.y, p.time = kind, e.x, e.y, r.time
  r.paidNext = r.paidNext % #r.paidAt + 1
  if money < 2 then return end -- not worth a word
  r.warm[kind], r.all, r.total = (r.warm[kind] or 0) + money, r.all + money, r.total + money
  r.list[#r.list + 1] = {kind = kind, text = e.text, value = e.value, unit = e.unit, money = money, amount = e.amount, combo = r.combo, mult = r.mult}
  r.pastN = r.pastN % #r.past + 1
  p = r.past[r.pastN]
  if not e.id then r.itemId = r.itemId + 1 end
  p.id, p.name, p.value, p.time = e.id or r.itemId, e.text, money, r.time
end

-- It is done; it counts when nothing goes wrong for another `wait` seconds
local function done(r, W, kind, base, amount, value, unit, wait, text)
  if #r.wait >= 12 then return end
  r.wait[#r.wait + 1] = {kind = kind, base = base, amount = amount, value = value, unit = unit, left = wait or 0, x = W.me.x, y = W.me.y, text = text or TEXT[kind], id = r.ids[kind]}
  r.ids[kind] = nil
end

local function tenth(v) return floor(v * 10 + 0.5) / 10 end
local function metres(r, v) if r.mph then return floor(v * 3.28084 + 0.5), 'ft' end return floor(v + 0.5), 'm' end

---------------------------------------------------------------------------------------------------
-- What goes on is lost
---------------------------------------------------------------------------------------------------

local function dropRunning(r)
  r.air.on, r.air.t, r.air.off, r.land.on, r.drift.on, r.turn.on = false, 0, 0, false, false, false
  local s = r.speed
  s.t, s.off, s.value, s.part, s.top = 0, 0, 0, 0, 0
  for k in pairs(r.ids) do r.ids[k] = nil end
  r.against.t, r.against.off, r.against.met = 0, 0, 0
  r.clean.d, r.clean.n, r.clean.slow = 0, 0, 0
  r.draft.t, r.draft.off, r.wheels.t, r.wheels.off = 0, 0, 0, 0
  for i = 1, #r.passes do r.passes[i] = -1e9 end
end

function M.crash(r) -- everything that was not paid yet is gone, and so is the combo
  dropRunning(r)
  none(r.wait)
  endChain(r)
  r.quiet = 1
end

local function moved(r) -- another car, a reset, a trip: no reward out of that, but the combo may stay
  dropRunning(r)
  none(r.wait)
  r.quiet = 1.5
  for k, e in pairs(r.recs) do r.pool[#r.pool + 1] = e r.recs[k] = nil end
  for k, e in pairs(r.cops) do r.pool[#r.pool + 1] = e r.cops[k] = nil end
end

---------------------------------------------------------------------------------------------------
-- Passing other cars
---------------------------------------------------------------------------------------------------

local function passed(r, W, e, isCop, siren, key)
  local me, now = W.me, r.time
  if e.touched or e.gap < -0.15 then return end
  local side, gap = e.side, max(0, e.gap)
  -- between two cars: one on each side at nearly the same time
  local other = side > 0 and r.leftAt or r.rightAt
  local otherKey = side > 0 and r.leftKey or r.rightKey
  if side > 0 then r.rightAt, r.rightKey, r.rightGap = now, key, gap else r.leftAt, r.leftKey, r.leftGap = now, key, gap end
  local fast = e.rel >= 12 and me.speed >= 12
  if fast and gap < 1.5 and other and now - other < 0.7 and otherKey ~= key and (side > 0 and r.leftGap or r.rightGap) < 1.5 then
    if not (r.metCar[key] and now - r.metCar[key] < 120) then
      r.metCar[key] = now
      done(r, W, 'needle', 17 + min(8, (e.rel - 12) * 0.3), gap, floor(me.speed * (r.mph and 2.23694 or 3.6) + 0.5), r.mph and 'mph' or 'km/h', 0.7)
    end
    r.leftAt, r.rightAt = nil, nil
    return
  end
  local value, unit = tenth(gap), 'm'
  if r.mph then value, unit = tenth(gap * 3.28084), 'ft' end
  if isCop and siren then
    if gap < 1.2 and e.rel >= 8 and me.speed >= 10 and not (r.metCop[key] and now - r.metCop[key] < 45) then
      r.metCop[key] = now
      done(r, W, 'cop', 9 + (1.2 - gap) * 6 + min(8, (e.rel - 8) * 0.3), gap, value, unit, 0.7)
    end
  else
    local met = isCop and r.metCop or r.metCar
    if gap < 1 and fast and not (met[key] and now - met[key] < 120) then
      met[key] = now
      done(r, W, 'near', 5 + (1 - gap) * 5 + min(7, (e.rel - 12) * 0.2), gap, value, unit, 0.7)
    end
  end
end

local function touched(list, key)
  for i = 1, #list do if list[i] == key then return true end end
end

local function justPassed(r, key)
  for i = 1, 5 do if r.passKey[i] == key and r.time - r.passes[i] < 60 then return true end end
end

-- One car beside, before or behind us. Everything is measured in the frame of our own car
local function look(r, W, recs, key, c, fx, fy, halfL, halfW, isCop, siren)
  local me = W.me
  local x, y = c.x - me.x, c.y - me.y
  if x > 45 or x < -45 or y > 45 or y < -45 then return end
  if abs((c.z or 0) - (me.z or 0)) > 2.5 then return end -- a bridge
  local e, new = recs[key], false
  if not e then
    e = table.remove(r.pool) or {}
    recs[key], new = e, true
  end
  local dx, dy = c.dx or fx, c.dy or fy
  local co, si = abs(dx * fx + dy * fy), abs(dx * fy - dy * fx)
  local L, Wd = (c.length or 4.7) / 2, (c.width or 1.9) / 2
  local a, b = x * fx + y * fy, x * fy - y * fx -- ahead, and to the right
  local reach, gap = halfL + co * L + si * Wd, abs(b) - halfW - si * L - co * Wd
  if new or e.frame ~= r.frame - 1 then e.inside, e.touched, e.gap, e.rel = false, false, 99, 0 e.a, e.b = a, b end
  local speed = c.speed or 0
  local vx, vy = me.vx - dx * speed, me.vy - dy * speed
  local rel = sqrt(vx * vx + vy * vy)
  if W.touching and c.id and touched(W.touching, c.id) then e.touched = true end
  local along = dx * me.vx + dy * me.vy
  if a < reach and a > -reach then
    if not e.inside then e.inside, e.gap, e.rel, e.from = true, 99, 0, e.a end
    e.rel = max(e.rel, rel)
    if gap < e.gap then e.gap, e.side = gap, b >= 0 and 1 or -1 end
  elseif e.inside or (e.a > 0) ~= (a > 0) then
    if not e.inside then -- so fast that it went by between two frames
      local part = e.a / (e.a - a)
      local at = e.b + (b - e.b) * part
      e.gap, e.side, e.rel, e.from = abs(at) - halfW - si * L - co * Wd, at >= 0 and 1 or -1, rel, e.a
    end
    e.inside = false
    if e.from > 0 and a < 0 or e.from < 0 and a > 0 then
      passed(r, W, e, isCop, siren, key)
      if e.gap < 5 and a < 0 and not e.touched then
        if along < 0 and speed > 4 then r.against.met = r.against.met + 1 end
        if along > 0 and speed > 5 and me.speed >= 22 and e.gap >= 0 and e.rel >= 5 and not justPassed(r, key) then -- overtaken
          r.passN = r.passN % 5 + 1
          r.passes[r.passN], r.passKey[r.passN] = r.time, key
          if r.time - r.passes[r.passN % 5 + 1] < 12 then
            for i = 1, 5 do r.passes[i] = -1e9 end
            done(r, W, 'weave', 16, 5, 5, 'cars', 0.7)
          end
        end
      end
    end
    e.touched = false
  end
  e.a, e.b, e.frame, e.seen = a, b, r.frame, r.time
  if a > reach + 2 and a < reach + 18 and abs(b) < 1.3 and speed > 27 and along > 0.9 * me.speed then r.behind = true end
end

local function sweep(r, recs)
  for k, e in pairs(recs) do
    if e.frame ~= r.frame then recs[k] = nil r.pool[#r.pool + 1] = e end
  end
end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

local function money(low, per, amount, most) return min(most, low + per * amount) end

local function jumps(r, W, dt, v)
  local me, a, g = W.me, r.air, r.land
  if me.air then
    if not a.on then
      a.on, a.t, a.x, a.y, a.v, a.fall, a.vz = true, 0, me.x, me.y, v, 0, me.vz
      a.damage = me.damage or 0
      if g.on then a.x, a.y, a.t, a.v, a.damage, a.fall = g.x, g.y, g.t, g.v, g.damage, g.fall g.on = false end -- it bounced: one jump
    end
    a.t, a.off = a.t + dt, 0
    if a.vz and me.vz then a.fall = a.fall + a.vz - me.vz a.vz = me.vz end
  elseif a.on then
    a.off = a.off + dt
    if a.off >= 0.1 then
      a.on = false
      -- a car that lies on its roof has no wheel on the ground either, but it does not fall
      local flew = not a.vz or a.fall > 0.5 * 9.81 * a.t
      local d = sqrt((me.x - a.x) ^ 2 + (me.y - a.y) ^ 2)
      if a.t >= 0.6 and a.v >= 8 and d >= 8 and flew and a.t < 12 then
        g.on, g.left, g.t, g.d, g.x, g.y, g.v, g.damage, g.fall = true, 1.2, a.t, d, a.x, a.y, a.v, a.damage, a.fall
      end
    end
  end
  if g.on and not a.on then
    g.left = g.left - dt
    if g.left <= 0 then
      g.on = false
      if v >= 5 and (me.damage or 0) - g.damage <= M.CRASH and (r.slip or 0) < 1 then
        done(r, W, 'air', money(6, 15, g.t - 0.6, 55), g.t, tenth(g.t), 's')
        if g.d >= 30 then
          local value, unit = metres(r, g.d)
          done(r, W, 'jump', money(6, 0.3, g.d - 30, 40), g.d, value, unit)
        end
      end
    end
  end
end

local function driftBase(d)
  -- round and round on one spot: only what leads somewhere counts
  local way = min(d.way, 2.5 * d.far)
  if d.t < 1 or way < 15 then return 0, way, 0 end
  local links = min(4, d.links)
  return min(70, (4 + d.score * (way / d.way) * 0.13 * min(2, 1 + d.t * (way / d.way) / M.GROW) + 3 * links) * (d.roadT > 0.5 * d.t and 1 or 0.5)), way, links
end

local function endDrift(r, W)
  local d = r.drift
  d.on = false
  local base, way, links = driftBase(d)
  if base <= 0 then return end
  local value, unit = metres(r, way)
  done(r, W, 'drift', base, way, value, unit, 0.5, links > 0 and 'LINKED DRIFT' or nil)
end

local function drifts(r, W, dt, v, slip, side)
  local d, me = r.drift, W.me
  local on = slip > 0.262 and slip < 1.75 and v >= 9 and not me.air
  if on then
    if not d.on then d.on, d.t, d.way, d.score, d.far, d.links, d.side, d.x, d.y, d.roadT, d.wild = true, 0, 0, 0, 0, 0, side, me.x, me.y, 0, 0 end
    d.off, d.wild = 0, 0
    d.t, d.way = d.t + dt, d.way + v * dt
    d.score = d.score + v * dt * min(1.5, 0.4 + slip)
    if W.road and W.road.on ~= false then d.roadT = d.roadT + dt end
    if side ~= d.side then
      d.sideT = (d.sideT or 0) + dt
      if d.sideT > 0.4 then d.side, d.links, d.sideT = side, d.links + 1, 0 end
    else d.sideT = 0 end
  elseif d.on then
    d.off = d.off + dt
    if slip >= 1.75 and v >= 4 then
      d.wild = d.wild + dt
      if d.wild > 0.4 then d.on = false return end -- spun out
    end
    if d.off > 0.8 then return endDrift(r, W) end
  else return end
  d.far = max(d.far, sqrt((me.x - d.x) ^ 2 + (me.y - d.y) ^ 2))
end

local function turns(r, W, dt, v, slip, turned, side)
  local t = r.turn
  if not t.on then
    if slip < 0.35 then t.armed = true end
    t.behind = (slip > 2.6 and v >= 7) and (t.behind or 0) + dt or 0
    if not W.me.air and (t.behind > 0.5 or (t.armed and slip > 0.5 and slip < 2.6 and v >= 10)) then
      t.on, t.armed, t.t, t.sum, t.way, t.air, t.back, t.good = true, false, 0, slip * -side, 0, 0, t.behind > 0.5, 0 -- the nose is that far round already
    end
    return
  end
  if t.back and slip > 2.6 then t.t, t.sum, t.way = 0, (PI - slip) * side, 0 if v < 3 then t.on = false end return end -- still going backwards
  t.t, t.sum, t.way, t.air = t.t + dt, t.sum + turned, t.way + v * dt, t.air + (W.me.air and dt or 0)
  if t.t > 6.5 or t.way > 50 or t.air > 0.3 then t.on = false return end
  if slip < 0.35 and v >= 7 then
    t.good = t.good + dt
    if t.good < 0.3 then return end
    t.on = false
    local deg = floor(abs(t.sum) * 180 / PI + 0.5)
    if t.back then if deg >= 135 then done(r, W, 'jturn', 18, deg, deg, 'deg', 0.4) end
    elseif deg >= 330 then done(r, W, 'spin', 22, deg, deg, 'deg', 0.4)
    elseif deg >= 75 then done(r, W, 'turn', deg >= 150 and 15 or 9, deg, deg, 'deg', 0.4, deg >= 150 and 'HANDBRAKE 180' or nil) end
  else t.good = 0 end
end

local function fast(r, W, dt, v)
  local s, kmh = r.speed, v * 3.6
  if W.me.air then return end
  if kmh >= M.SPEEDS[1][1] then
    local rate = 0
    for i = 1, #M.SPEEDS do if kmh >= M.SPEEDS[i][1] then rate = M.SPEEDS[i][2] end end
    s.t, s.part, s.off, s.top = s.t + dt, s.part + dt, 0, max(s.top, v)
    s.value = s.value + rate * min(M.GROWN, 1 + s.t / M.GROW) * dt
    if s.part < M.SPEED_PART then return end
  elseif s.t > 0 then
    s.off = s.off + dt
    if s.off <= 1.5 then return end
  else return end
  if s.t >= M.SPEED_LEAST and s.value > 0 then done(r, W, 'speed', s.value, s.top, floor(s.top * (r.mph and 2.23694 or 3.6)), r.mph and 'mph' or 'km/h') end
  s.value, s.part, s.top = 0, 0, 0
  if s.off > 0 then s.t = 0 end
end

local function againstBase(a)
  if a.t < 4 then return 0 end
  return min(50, grown(1.1, a.t)) * (a.met > 0 and 1 or 0.35) + min(16, 3 * a.met)
end

local function wrongSide(r, W, dt, v)
  local a, road = r.against, W.road
  if road and road.on ~= false and road.against and v >= 16.7 then
    if a.t == 0 then a.met = 0 end
    a.t, a.off = a.t + dt, 0
  elseif a.t > 0 then
    a.off = a.off + dt
    if a.off > 0.8 then
      if a.t >= 4 then done(r, W, 'against', againstBase(a), a.t, tenth(a.t), 's', 0.3) end
      a.t, a.off, a.met = 0, 0, 0
    end
  end
end

local function cleanRun(r, W, dt, v)
  local c, me = r.clean, W.me
  if W.touching and #W.touching > 0 then c.d, c.n = 0, 0 return end
  if v < 22 then
    c.slow = c.slow + dt
    if c.slow > 4 then c.d, c.n = 0, 0 end
    return
  end
  if c.d == 0 then c.x, c.y = me.x, me.y end
  c.slow, c.d = 0, c.d + v * dt
  local step = r.mph and 2414 or 2000 -- 1.5 miles
  if c.d >= step * (c.n + 1) then
    c.n = c.n + 1
    local far = sqrt((me.x - c.x) ^ 2 + (me.y - c.y) ^ 2)
    c.x, c.y = me.x, me.y
    done(r, W, 'clean', min(24, 9 + 3 * c.n) * (far > 500 and 1 or 0.3), c.d, tenth(c.d / (r.mph and 1609.34 or 1000)), r.mph and 'mi' or 'km')
  end
end

-- What goes on right now: is it one already, and what would it pay without the multiplier
local RUNS = {'speed', 'against', 'drift', 'wheels', 'draft', 'air'}
local function running(r, kind)
  if kind == 'speed' then return r.speed.t > 1, r.speed.value end
  if kind == 'against' then return r.against.t > 1.5, againstBase(r.against) end
  if kind == 'drift' then
    if not r.drift.on or r.drift.t <= 0.6 or min(r.drift.way, 2.5 * r.drift.far) <= 8 then return false, 0 end
    return true, (driftBase(r.drift))
  end
  if kind == 'wheels' then return r.wheels.t > 0.7, r.wheels.t >= 1.5 and money(-1, 6, r.wheels.t, 32) or 0 end
  if kind == 'draft' then return r.draft.t > 1.5, r.draft.t >= 3 and min(18, grown(1.4, r.draft.t)) or 0 end
  return r.air.on and r.air.t > 0.4 and r.air.t < 12, r.air.t >= 0.6 and money(6, 15, r.air.t - 0.6, 55) or 0
end

local function chain(r, dt)
  local n = 0
  for i = 1, #RUNS do
    if running(r, RUNS[i]) then
      if RUNS[i] ~= 'drift' or r.drift.way <= 2.5 * r.drift.far then n = n + 1 end -- round and round on one spot does not raise anything
      join(r, RUNS[i])
      if not r.ids[RUNS[i]] then r.itemId = r.itemId + 1 r.ids[RUNS[i]] = r.itemId end
    else r.ids[RUNS[i]] = nil end
  end
  if n > 0 then r.mult = min(M.TOP, r.mult + M.CREEP * n * dt) end
end

local function heldEnds(t, now, dt, pause) -- how long it went on, once it is over
  if now then t.t, t.off = t.t + dt, 0
  elseif t.t > 0 then
    t.off = t.off + dt
    if t.off > pause then local got = t.t t.t, t.off = 0, 0 return got end
  end
end

function M.update(r, W, dt)
  local list, me = none(r.list), W.me
  if not me or not (dt > 0) then return list end -- paused
  r.time, r.frame = r.time + dt, r.frame + 1
  if W.busy == 'shop' then moved(r) r.x = nil return list end
  local vx, vy = me.vx or (me.dx or 0) * (me.speed or 0), me.vy or (me.dy or 0) * (me.speed or 0)
  local v = sqrt(vx * vx + vy * vy) -- over the ground: falling is not speed
  local damage = me.damage or 0

  if r.x then
    local far = sqrt((me.x - r.x) ^ 2 + (me.y - r.y) ^ 2)
    if me.id ~= r.id or far > max(v, r.v, 5) * dt * 1.5 + 4 or damage < r.damage - 200 then moved(r) r.damage1, r.damage2 = nil, nil end
  end
  -- which way we slide: + when the way is to the left of the nose
  local n = sqrt((me.dx or 0) ^ 2 + (me.dy or 0) ^ 2)
  local fx, fy = n > 0.01 and me.dx / n or 0, n > 0.01 and me.dy / n or 1
  local ahead, left = vx * fx + vy * fy, vy * fx - vx * fy
  local slip = v > 2 and abs(atan2(left, ahead)) or 0
  r.slip = slip
  local heading = atan2(fy, fx)
  local turned = r.x and heading - r.heading or 0
  if turned > PI then turned = turned - 2 * PI elseif turned < -PI then turned = turned + 2 * PI end
  r.x, r.y, r.v, r.id, r.damage, r.heading = me.x, me.y, v, me.id, damage, heading

  -- a crash: a lot of damage within half a second
  r.damageIn = (r.damageIn or 0) - dt
  r.damage1, r.damage2 = r.damage1 or damage, r.damage2 or damage
  if damage - r.damage2 > M.CRASH then
    M.crash(r)
    r.damage1, r.damage2, r.damageIn = damage, damage, 0.25
  elseif r.damageIn <= 0 then r.damage2, r.damage1, r.damageIn = r.damage1, damage, 0.25 end

  local cool = 1 - dt / M.FORGET
  r.all, r.comboLeft = r.all * cool, max(0, r.comboLeft - dt)
  for k, w in pairs(r.warm) do r.warm[k] = w * cool end
  if r.comboLeft == 0 and r.combo > 0 then endChain(r) end
  if r.quiet > 0 then r.quiet = r.quiet - dt return list end

  jumps(r, W, dt, v)
  drifts(r, W, dt, v, slip, left > 0 and 1 or -1)
  turns(r, W, dt, v, slip, turned, left > 0 and 1 or -1)
  fast(r, W, dt, v)
  wrongSide(r, W, dt, v)
  cleanRun(r, W, dt, v)

  r.behind = false
  if v > 5 then
    me.vx, me.vy = vx, vy
    local halfL, halfW = (me.length or 4.7) / 2, (me.width or 1.9) / 2
    local cars, cops, chased = W.cars, W.cops, W.chase and W.chase.on
    if cops then for i = 1, #cops do
      local c = cops[i]
      look(r, W, r.cops, c.id, c, fx, fy, halfL, halfW, true, not c.out and (c.siren or (chased and not c.patrol)))
    end end
    if cars then for i = 1, #cars do
      local c = cars[i]
      local double = false -- a patrol may stand in both lists
      if c.kind == 'patrol' and c.id and cops then for j = 1, #cops do if cops[j].id == c.id then double = true break end end end
      if not double then look(r, W, r.recs, c.key or c.id, c, fx, fy, halfL, halfW, c.kind == 'patrol', false) end
    end end
  end
  r.sweep = r.sweep - dt
  if r.sweep <= 0 then r.sweep = 0.5 sweep(r, r.recs) sweep(r, r.cops) end

  local t = heldEnds(r.draft, r.behind and v >= 33, dt, 0.5)
  if t and t >= 3 then done(r, W, 'draft', min(18, grown(1.4, t)), t, tenth(t), 's', 0.3) end
  t = heldEnds(r.wheels, me.wheels == 2 and v >= 10 and slip < 0.8, dt, 0.2) -- me.wheels: how many touch the ground, may be missing
  if t and t >= 1.5 then done(r, W, 'wheels', money(-1, 6, t, 32), t, tenth(t), 's', 1) end

  chain(r, dt)

  -- what has ended well is paid now
  local touching = W.touching and #W.touching > 0
  for i = 1, #r.wait do
    local e = r.wait[i]
    e.left = e.left - dt
    if touching and (e.kind == 'near' or e.kind == 'cop' or e.kind == 'needle' or e.kind == 'weave') then e.kind = false end
  end
  local kept = 0
  for i = 1, #r.wait do
    local e = r.wait[i]
    r.wait[i] = nil
    if e.kind then
      if e.left <= 0 then pay(r, e) else kept = kept + 1 r.wait[kept] = e end
    end
  end
  return list
end

-- What goes on right now, for the display: {text, value, unit, part 0..1} or nil. The same table every time
function M.live(r)
  local o = r.out
  if r.quiet > 0 then return end
  if r.air.on and r.air.t > 0.4 then
    o.kind, o.value, o.unit, o.part = 'air', tenth(r.air.t), 's', min(1, r.air.t / 3)
  elseif r.drift.on and r.drift.t > 0.6 and min(r.drift.way, 2.5 * r.drift.far) > 8 then
    local way = min(r.drift.way, 2.5 * r.drift.far)
    o.kind, o.part = 'drift', min(1, way / 300)
    o.value, o.unit = metres(r, way)
  elseif r.wheels.t > 0.7 then o.kind, o.value, o.unit, o.part = 'wheels', tenth(r.wheels.t), 's', min(1, r.wheels.t / 5)
  elseif r.against.t > 1.5 then o.kind, o.value, o.unit, o.part = 'against', tenth(r.against.t), 's', min(1, r.against.t / 17)
  elseif r.speed.t > 0.5 and r.speed.off == 0 then
    o.kind, o.unit = 'speed', r.mph and 'mph' or 'km/h'
    o.value = floor(r.v * (r.mph and 2.23694 or 3.6))
    o.part = min(1, r.speed.part / M.SPEED_PART)
  elseif r.draft.t > 1.5 then o.kind, o.value, o.unit, o.part = 'draft', tenth(r.draft.t), 's', min(1, r.draft.t / 8)
  else return end
  o.text = TEXT[o.kind]
  return o
end

-- How many kinds are in the chain, how much time is left for the next one (1..0), and the multiplier (one decimal)
function M.combo(r) return r.combo, r.comboLeft / M.CHAIN, floor(r.mult * 10 + 0.5) / 10 end

-- For the display: at most four {id, name, value = what it pays, live = still going on}, the newest running ones first. The same tables every time
function M.show(r)
  local list, n = r.items, 0
  local function add(id, name, value, live)
    n = n + 1
    local e = r.itemPool[n] or {}
    r.itemPool[n], list[n] = e, e
    e.id, e.name, e.value, e.live = id, name, value, live
  end
  if r.quiet <= 0 and r.x then
    for i = 1, #RUNS do
      local kind = RUNS[i]
      local on, base = running(r, kind)
      if on and r.ids[kind] and n < 4 then add(r.ids[kind], kind == 'drift' and r.drift.links > 0 and 'LINKED DRIFT' or TEXT[kind], worth(r, kind, base, r.x, r.y), true) end
    end
  end
  for i = 0, #r.past - 1 do
    local p = r.past[(r.pastN - 1 - i) % #r.past + 1]
    if n < 4 and p.id and r.time - p.time < 3 then add(p.id, p.name, p.value, false) end
  end
  for i = #list, n + 1, -1 do list[i] = nil end
  return list
end

return M
