-- Traffic law: what counts as an offence, who sees it, what it costs, and when another driver calls the police.
-- Plain tables only and no game calls, so it can be tested outside BeamNG. Units: metres, seconds, m/s.
-- Every frame:  for _, o in ipairs(law.update(l, W, dt)) do ... end   (the list is used again, the entries are yours)
--   local order = law.order(l)   what the police decide: 'warn' (lights only), 'stop', 'raise' (more heat), 'drop' (they give up)
--   local call = law.call(l)     a driver has reached the police
--   local r = law.report(l)      during a chase: a crime that somebody suffered or saw has given him away, see giveAway()
-- At a stop: law.ticket(l) says the fine and the reasons, law.paid(l, cop) closes the matter.

local M = {}

local sqrt, abs, min, max, floor = math.sqrt, math.abs, math.min, math.max, math.floor

-- level 1, 2, 3 = how bad. hold: how long it has to go on. pause: how long until it counts again while it goes on
M.RULES = {
  speeding  = {text = 'Speeding', fine = {60, 130, 260}, weight = {1, 2, 3}, hold = {2, 1.5, 1.2}, pause = 30},
  redlight  = {text = 'Ran a red light', fine = {120}, weight = {1.5}, pause = 4},
  wrongside = {text = 'Drove on the wrong side', fine = {140, 220}, weight = {1.5, 2.5}, hold = {3.5, 9}, pause = 30},
  reckless  = {text = 'Reckless driving', fine = {200, 320}, weight = {2, 3}, pause = 45},
  racing    = {text = 'Street racing', fine = {300}, weight = {3}, hold = {4}, pause = 60},
  evading   = {text = 'Did not stop for the police', fine = {200}, weight = {2}, hold = {12}, pause = 30},
  hitcar    = {text = 'Hit a car', fine = {150, 300, 500}, weight = {2, 3, 5}, pause = 0},
  hitrun    = {text = 'Left the scene of a crash', fine = {350}, weight = {4}, pause = 0},
  hitcop    = {text = 'Hit a police car', fine = {400, 550, 700}, weight = {6, 7, 9}, pause = 0},
  property  = {text = 'Damaged property', fine = {100, 200}, weight = {1, 2}, pause = 0},
  theft     = {text = 'Stole a car', fine = {500}, weight = {5}, pause = 0},
  robbery   = {text = 'Robbery', fine = {900}, weight = {10}, pause = 0},
  revving   = {text = 'Revving at the police', fine = {80}, weight = {1}, pause = 30},
  other     = {text = 'Broke the law', fine = {100}, weight = {1}, pause = 0},
  known     = {text = 'Known car', fine = {120, 240, 400}, weight = {1, 1.5, 2}, pause = 0}, -- no offence of its own: they know this car, see recognise()
}
M.FINE_MOST = 1000                 -- one stop never costs more: a good escape pays $1,300
M.RANGE = 100                      -- m: how far a patrol notices things in front of it, see faces(): the fan on the map shows exactly this
M.LEVEL = 12                       -- m up or down: more than that is another road. For less than that W.sees() knows about bridges
M.KNOWN, M.KNOWN_RANGE = 2, 6     -- from this heat of the car on (see lib/carbook.lua) patrols recognise it, and m that they look further for every level
M.WARN, M.WARN_FOR = 120, 6        -- m outside of that circle, or so many s at the player's speed: from there on the display warns somebody who is breaking the law
M.OVER, M.OVER_LEAST = 0.2, 4.17   -- speeding starts 20 % over the limit, and at least 15 km/h
M.TOUCH = 3                        -- m/s: slower than this it was a nudge, nobody calls for that
M.CALL, M.CALL_MORE = 6, 9         -- s: a call takes 6 to 15
M.KNOCKED = 30                     -- m/s: after such a crash that driver calls nobody
M.JAMMED = 6                       -- s of jammer that end a call
M.WAIT = 20                        -- s: so long the clock of a driver who was hit stands still while the player stands next to him to settle it
M.PATIENCE = {30, 12, 26}          -- s a driver who was hit waits before he makes up his mind: the first minus the m/s of the crash, at least and at most
M.CALLS = {{3, 0.1}, {8, 0.35}, {16, 0.8}, {25, 1}} -- {m/s of the crash, how likely he calls the police then}: a scratch is often let go
M.PRICE, M.PRICE_MOST = {40, 1.4}, 900 -- $ for the other driver: a bit for the trouble, the rest grows like the damage does. All cars of one crash together at most
M.CALM = 10                        -- s after a stop or a chase in which small things are let go. It was 45 and for bad things too: whoever raced round the cars that had just chased him was invisible to them
M.REST = 30                        -- s in which a patrol that has just written a ticket lets small things go

M.GIVES = {driver = {2.5, 1.5}, witness = {3.5, 2}, patrol = {0, 0}} -- s until it has reached the police during a chase: at least, and up to so much more
M.TELLS = {speeding = 0.5, wrongside = 0.35, reckless = 0.5, property = 0.5} -- how likely somebody who only drives by reports it during a chase. From bad crashes on always

local HELD = {'speeding', 'wrongside', 'racing', 'evading'}
local HOUR, MILE = 3.6, 2.23694

local function none(t) for i = #t, 1, -1 do t[i] = nil end return t end

function M.new(random, o)
  local l = {random = random or math.random, mph = o and o.mph or false, time = 0, list = {}, book = {}, order_ = nil, on = {}, last = {},
    rest = {}, fresh = {}, crimes = {}, meter = 0, meterRest = 0, reds = -100, warnedAt = -1000, grace = -1000, raisedAt = -1000,
    callRest = -1000, turnIn = 0, lookIn = 0, jam = false, limitHold = 0}
  for _, kind in ipairs(HELD) do l.on[kind] = {t = {0, 0, 0}, off = 0, fired = 0, last = -1000, lastLevel = 0, seen = false, peak = 0, limit = 0, level = 0} end
  return l
end

local function shown(l, v) return floor(v * (l.mph and MILE or HOUR) + 0.5) end
local function sign(l, limit) return floor(limit * (l.mph and MILE or HOUR) / 5 + 0.5) * 5 end -- the number on the sign

local function words(l, kind, speed, limit)
  local text = (M.RULES[kind] or M.RULES.other).text
  if kind == 'speeding' and limit then
    local n = tostring(sign(l, limit))
    return string.format('%s: %d in %s %s zone', text, shown(l, speed), (n:find('^8') or n == '11' or n == '18') and 'an' or 'a', n)
  end
  return text
end

---------------------------------------------------------------------------------------------------
-- Who sees it
---------------------------------------------------------------------------------------------------

-- Which way they look. Somebody who came up from behind, or drove by on the next road behind their back, was wanted without anybody having seen him
M.NEAR = 22                        -- m: this close they notice him on every side
M.FAN, M.FAN_STILL = 1.2, 1.75     -- rad to each side of the bonnet: on the move, and parked, where they have time to look round
function M.fan(c) return (c.speed or 0) < 2 and M.FAN_STILL or M.FAN end
function M.faces(c, x, y)
  local rx, ry = x - c.x, y - c.y
  local d = sqrt(rx * rx + ry * ry)
  if d <= M.NEAR or not c.dx then return true end
  return (rx * c.dx + ry * c.dy) / d >= math.cos(M.fan(c))
end

-- How far this police car notices something this bad now, in m. 0: it does not care
local function range(l, c, weight)
  if l.peace then return 0 end
  if c.out or c.trap and weight <= 3 or weight < 3 and (l.time < l.grace or l.time < (l.calm or 0)) then return 0 end
  if (l.rest[c.id] or -1) > l.time or c.busy or (c.patrol and c.siren) then return weight >= 3 and M.RANGE * 0.5 or 0 end
  return M.RANGE + (l.known or 0) * M.KNOWN_RANGE
end

-- For the circle on the map: how far it notices somebody who drives too fast
function M.range(l, c) return range(l, c, 1) end

-- How bad this speed is: 0 = let go, 1 to 3
local function tooFast(speed, limit)
  local over = limit and speed - limit or 0
  if not limit or over < max(M.OVER_LEAST, limit * M.OVER) then return 0 end
  return (over >= 16.7 and over >= limit * 0.8) and 3 or (over >= 8.3 and over >= limit * 0.4) and 2 or 1
end
M.tooFast = tooFast

-- For the radar detector: the nearest patrol that would come for what he is doing right now: its entry, m, what it is. W.sees is not asked here
function M.hunter(l, W, reach)
  local me, cops = W.me, W.cops
  local hot = (l.known or 0) >= M.KNOWN or l.sought
  if not cops or l.jam or not (l.doing or hot) then return end
  local rule, best, bestD = M.RULES[l.doing or 'known'], nil, reach
  for i = 1, #cops do
    local c = cops[i]
    if c.patrol and not c.secret and abs((me.z or 0) - (c.z or 0)) < M.LEVEL then
      local d = sqrt((me.x - c.x) ^ 2 + (me.y - c.y) ^ 2)
      if d < bestD and (c.trap or range(l, c, rule.weight[1]) > 0 and M.faces(c, me.x, me.y)) then best, bestD = c, d end
    end
  end
  if best then return best, bestD, l.sought and not l.doing and 'They are looking for you' or rule.text end
end

-- The nearest police car that sees the player now. One that is busy or has just written a ticket only cares about bad things
local function watcher(l, W, weight)
  local me, cops, best, bestD = W.me, W.cops, nil, 1e9
  if not cops then return end
  for i = 1, #cops do
    local c = cops[i]
    local x, y = me.x - c.x, me.y - c.y
    local d = sqrt(x * x + y * y)
    if d < bestD and d <= M.RANGE + (l.known or 0) * M.KNOWN_RANGE and abs((me.z or 0) - (c.z or 0)) < M.LEVEL and d <= range(l, c, weight) and (c.trap or M.faces(c, me.x, me.y)) and (not W.sees or W.sees(c)) then best, bestD = c, d end
  end
  return best, bestD
end

-- What the player is doing right now that a patrol close by would come for: {text, near}, near = 1 inside of its circle, less further away. Or nil
function M.risk(l, W)
  local what, me, cops = l.doing, W.me, W.cops
  if not cops or W.chase and W.chase.on then return end
  local hot = (l.known or 0) >= M.KNOWN or l.sought
  if not what and not hot then return end
  local rule, near = M.RULES[what or 'known'], 0
  local reach = max(M.WARN, (me.speed or 0) * M.WARN_FOR)
  for i = 1, #cops do
    local c = cops[i]
    local r = c.patrol and abs((me.z or 0) - (c.z or 0)) < M.LEVEL and range(l, c, rule.weight[1]) or 0
    if r > 0 then
      local part = 1 - (sqrt((me.x - c.x) ^ 2 + (me.y - c.y) ^ 2) - r) / reach
      near = max(near, (c.trap or M.faces(c, me.x, me.y)) and part or min(part, 1) * 0.6) -- he has his back to him: only a word of warning
    end
  end
  if near <= 0 then return end
  l.riskOut = l.riskOut or {}
  l.riskOut.text, l.riskOut.near = what and rule.text or l.sought and 'They are looking for this car' or 'They may know this car', floor(min(1, near) * 100 + 0.5) / 100
  l.riskOut.know = hot and (l.know or 0) > 0.02 and floor(min(1, l.know) * 50 + 0.5) / 50 or nil -- how sure they are that it is this car
  return l.riskOut
end

---------------------------------------------------------------------------------------------------
-- The book: what the police know
---------------------------------------------------------------------------------------------------

local function bookFind(l, kind) for i = 1, #l.book do if l.book[i].kind == kind then return l.book[i] end end end

local function note(l, o) -- o: an offence the police know of now
  if l.stale then none(l.book) l.stale = nil end
  local b = bookFind(l, o.kind)
  if not b then
    b = {kind = o.kind, count = 0, fine = 0, weight = 0, text = o.text, speed = 0}
    l.book[#l.book + 1] = b
  end
  if not o.same or b.count == 0 then b.count = b.count + 1 end
  if o.x and o.weight >= b.weight then b.x, b.y, b.z = o.x, o.y, o.z end -- where it was
  b.fine, b.weight = max(b.fine, o.fine), max(b.weight, o.weight)
  if (o.speed or 0) - (o.limit or 0) >= b.speed then b.speed, b.text = (o.speed or 0) - (o.limit or 0), o.text end
end

local function bookWeight(l)
  local sum = 0
  for i = 1, #l.book do local b = l.book[i] sum = sum + b.weight * (1 + 0.5 * (min(b.count, 4) - 1)) end
  return sum
end

-- After a stop or a chase: time to get going again without a ticket for something small. Bad things count at once, and the cars that took part
-- see them like every patrol. That they recognise the car they have just dealt with takes the whole time
function M.rest(l, seconds) l.calm, l.calmKnown = l.time + min(seconds, M.CALM), l.time + seconds end

-- After "busted": he gets away in peace. Nobody comes after him, whatever it is, until he has been on his way for that long: the clock only runs
-- while he drives and no chase is on any more. The arrest itself takes 10 s and more, and a clock from its beginning was over before he could drive
M.PEACE, M.AWAY = 10, 3 -- s, m/s: this fast he is on his way
M.RAMS, M.SHOVES = 8, 3 -- m/s: one hit like this on a police car, or two like that, and the peace is over. Nobody lets himself be rammed
function M.letGo(l, seconds) l.peace, l.rams = seconds or M.PEACE, 0 end
function M.peaceful(l) return l.peace ~= nil end

local function peace(l, W, dt) -- true while it lasts: what happens now is never held against him
  if not l.peace then return false end
  if W.chase and W.chase.on and not W.chase.caught then l.peace = nil return false end -- he has brought them upon himself again: a robbery
  if not (W.chase and (W.chase.on or W.chase.coming)) and (W.me.speed or 0) > M.AWAY then l.peace = l.peace - dt end
  l.know, l.gun, l.angry, l.tip, l.order_, l.decideAt, l.running, l.through, l.verdict = 0, nil, nil, nil, nil, nil, nil, nil, nil
  none(l.fresh) none(l.crimes)
  if l.hit then l.hit.on, l.hit.caller = false, nil end
  if l.peace > 0 then return true end
  M.paid(l) -- the holds as well: what he does from now on counts from now on
  l.peace, l.grace = nil, -1000
  return false
end

-- 1 and 2: they want you to pull over. From 3 on they use their cars
function M.heatOf(weight) return weight < 3 and 1 or weight < 6 and 2 or weight < 9 and 3 or 4 end

-- money: what the player has, may be left out. Returns the fine, the reasons in words, how many offences.
-- The same thing again costs half each time, and nobody pays more than half of what he has
function M.ticket(l, money)
  local sum, laws, count = 0, {}, 0
  for _, b in ipairs(l.book) do
    sum, count = sum + b.fine * (1 + 0.5 * (min(b.count, 4) - 1)), count + b.count
    laws[#laws + 1] = b.count > 1 and string.format('%s (x%d)', b.text, b.count) or b.text
  end
  sum = min(sum, M.FINE_MOST)
  if money then sum = min(sum, money * 0.5) end
  return floor(sum / 10) * 10, laws, count
end

-- The stop is over. cop: the id of the car that wrote the ticket
function M.paid(l, cop)
  none(l.book)
  l.stale, l.order_, l.decideAt = nil, nil, nil
  l.grace, l.warnedAt = l.time + 8, -1000 -- time to get back into the traffic
  if cop then l.rest[cop] = l.time + M.REST end
  for _, kind in ipairs(HELD) do local e = l.on[kind] e.fired, e.off, e.t[1], e.t[2], e.t[3] = 0, 9, 0, 0, 0 end
  l.meter = 0
end

-- Everything is forgotten (another car, another map, the mode ends)
function M.reset(l)
  M.paid(l)
  l.know = 0
  l.grace, l.running, l.through, l.hit, l.peace = -1000, nil, nil, nil, nil
  none(l.fresh) none(l.crimes)
end

function M.order(l) local o = l.order_ l.order_ = nil return o end

function M.jammer(l, on) l.jam = on and true or false end

---------------------------------------------------------------------------------------------------
-- An offence happens
---------------------------------------------------------------------------------------------------

local function seen(l, o, cop)
  o.seenBy, o.cop = 'patrol', cop.id
  note(l, o)
  l.decideAt = l.decideAt or l.time + 0.8 + 0.7 * l.random() -- somebody has to look twice and pick up the radio
  l.decideCop, l.seenAt = cop.id, l.time
end

-- During a chase, above all while they search for him: whoever he hits, and whoever sees him do something bad, tells the police where that was.
-- One report at a time, the worse one counts. by: 'driver' (he was hit), 'witness', 'patrol'
local function giveAway(l, W, o, by)
  local chase = W.chase
  if not (chase and chase.on) or chase.caught or l.jam or W.jammer then return end
  local hard = min(1, o.weight / 8)
  local r = l.tip
  if r and r.hard >= hard then return end
  if not r and l.tipAt and l.time - l.tipAt < 8 and l.tipHard >= hard then return end -- they have just been told
  local g, me = M.GIVES[by], W.me
  r = r or {}
  l.tip = r
  r.x, r.y, r.z, r.dx, r.dy, r.hard, r.by, r.kind, r.text, r.left = o.x, o.y, o.z, me.dx, me.dy, hard, by, o.kind, o.text, g[1] + g[2] * l.random()
  r.o = o
end

-- What has reached the police now: {x, y, z (where it happened), dx, dy, hard = 0..1, by, kind, text}, once. nil otherwise
function M.report(l)
  local r = l.tip
  if not r or r.left > 0 then return end
  l.tip, l.tipAt, l.tipHard = nil, l.time, r.hard
  if not r.o.seenBy then -- now it stands in the book as well
    r.o.seenBy = 'witness'
    note(l, r.o)
    l.decideAt = l.decideAt or l.time + 0.5
  end
  return r
end

-- same: no new offence, only worse than a moment ago, or seen only now. Statistics must not count it twice
-- before: it happened some time ago and somewhere else, a patrol beside him now has not seen it
local function commit(l, W, kind, level, x, y, z, speed, limit, same, before)
  local rule = M.RULES[kind] or M.RULES.other
  level = min(level or 1, #rule.fine)
  local o = {kind = kind, level = level, text = words(l, kind, speed, limit), fine = rule.fine[level], weight = rule.weight[level],
    x = x, y = y, z = z, speed = speed, limit = limit, same = same or nil, car = W.me.id}
  local cop = not before and watcher(l, W, o.weight) or nil
  if cop then seen(l, o, cop) elseif not rule.hold and not before then -- over in a moment: somebody who looks up right after still sees it
    l.fresh[#l.fresh + 1] = {o = o, till = l.time + 0.7}
  end
  l.list[#l.list + 1] = o
  if cop then giveAway(l, W, o, 'patrol')
  elseif M.TELLS[kind] and o.weight >= 1.5 and W.chase and W.chase.on and not (l.tip and l.tip.hard * 8 >= o.weight) and l.random() < M.TELLS[kind] and M.bystander(l, W, x, y) then giveAway(l, W, o, 'witness') end
  return o
end

local function again(l, o, cop) -- it was unseen so far, and now a patrol looks
  local n = {kind = o.kind, level = o.level, text = o.text, fine = o.fine, weight = o.weight, x = o.x, y = o.y, z = o.z, speed = o.speed, limit = o.limit, same = true}
  seen(l, n, cop)
  l.list[#l.list + 1] = n
  return n
end

-- Something that goes on. level 0 = not now
local function held(l, W, kind, level, dt, speed, limit)
  local e, rule = l.on[kind], M.RULES[kind]
  local t, hold = e.t, rule.hold
  local now = 0
  for i = 1, #hold do
    t[i] = i <= level and min(t[i] + dt, 60) or max(0, t[i] - 2 * dt)
    if t[i] >= hold[i] and i <= level then now = i end
  end
  if level == 0 then
    e.off = e.off + dt
    if e.off > 3 then e.fired, e.seen, e.peak = 0, false, 0 end
    return
  end
  e.off = 0
  if (speed or 0) - (limit or 0) > e.peak then e.peak, e.speed, e.limit = (speed or 0) - (limit or 0), speed, limit end
  if now == 0 then return end
  local me, since = W.me, l.time - e.last
  local worse = now > e.fired and e.fired > 0
  local new = (e.fired == 0 and (since >= 12 or now > e.lastLevel)) or (e.fired > 0 and since >= rule.pause)
  if worse or new then
    if new and e.fired > 0 then e.peak, e.speed, e.limit = (speed or 0) - (limit or 0), speed, limit end
    local o = commit(l, W, kind, now, me.x, me.y, me.z, e.speed, e.limit, worse and not new)
    e.fired, e.lastLevel, e.level = max(now, new and 0 or e.fired), now, now
    if new then e.last = l.time end
    e.seen, e.o = o.seenBy ~= nil, o
  end
end

---------------------------------------------------------------------------------------------------
-- Other drivers call the police
---------------------------------------------------------------------------------------------------

local function same(c, key) return key ~= nil and (c.key == key or c.id == key) end

local function canCall(c) return c.kind ~= 'racer' and c.kind ~= 'patrol' and not c.wreck and (c.damage or 0) < 20000 end

local function startCall(l, W, c, heat, why, offence, crash) -- crash: over when the two of them settle it
  local r = l.running
  if r then -- one call at a time: it only gets worse
    r.crash = r.crash and crash
    if heat > r.heat then r.heat, r.why = heat, why end
    if #r.known < 8 then r.known[#r.known + 1] = offence end
    offence.seenBy = offence.seenBy or 'witness'
    return
  end
  if l.time < l.callRest or (W.chase and W.chase.on) then return end
  l.running = {key = c.key or c.id, id = c.id, x = c.x, y = c.y, z = c.z, px = offence.x or c.x, py = offence.y or c.y, pz = offence.z or c.z, car = offence.car, heat = heat, why = why, left = M.CALL + M.CALL_MORE * l.random(), jam = 0,
    noLine = l.random() < 0.2, known = {offence}, crash = crash}
  l.running.whole = l.running.left
  offence.seenBy = offence.seenBy or 'witness'
end

local function bystander(l, W, x, y, not1)
  local best, bestD = nil, 70
  for _, c in ipairs(W.cars or {}) do
    if c ~= not1 and canCall(c) then
      local d = sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2)
      if d < bestD and abs((c.z or 0) - (W.me.z or 0)) < M.LEVEL and (not W.sees or W.sees(c)) then best, bestD = c, d end
    end
  end
  return best
end

M.bystander = bystander

local function endCall(l) l.running, l.callRest = nil, l.time + 20 end

local function runCall(l, W, dt)
  local r, me = l.running, W.me
  if not r then return end
  if W.chase and W.chase.on then return endCall(l) end -- they are here already
  if r.crash and l.hit and l.hit.on and l.hit.still and l.hit.stood < M.WAIT then return end -- the player stays: that comes first
  if l.jam or W.jammer then
    r.jam = r.jam + dt
    if r.jam > M.JAMMED then endCall(l) end
    return
  end
  r.left = r.left - dt
  if r.left > 0 then return end
  if r.noLine then -- out of reach, once more
    r.noLine, r.left = false, 5 + 3 * l.random()
    r.whole = r.left
    return
  end
  -- they are told where it happened, not where he is now
  l.through = {x = r.px, y = r.py, z = r.pz, car = r.car, heat = r.heat, why = r.why, key = r.key}
  for _, o in ipairs(r.known) do if o.seenBy ~= 'patrol' then note(l, o) end end
  endCall(l)
end

-- After a call a patrol has found him: what is in the book counts
function M.found(l) if #l.book > 0 then l.stale, l.seenAt = nil, l.time end end

-- A call got through: {x, y, z, heat 1..3, why, key}, once. nil otherwise
function M.call(l) local c = l.through l.through = nil return c end

-- Somebody is on the phone: x, y, z, how much is left (1..0), key. nil when nobody is
function M.calling(l)
  local r = l.running
  if r then return r.x, r.y, r.z, max(0, r.left / r.whole), r.key end
end

---------------------------------------------------------------------------------------------------
-- Crashes
---------------------------------------------------------------------------------------------------

local function find(list, id) if list then for i = 1, #list do if list[i].id == id then return list[i] end end end end

-- What everybody did 0.1 to 0.2 s ago: when a touch is reported the speeds have already changed
local function store(l, id, x, y, vx, vy)
  local e = l.last[id]
  if not e then
    e = {hitAt = -1000, touchAt = -1000, level = 0, at = -1000}
    l.last[id] = e
  end
  if l.time - e.at > 0.5 then e.nx, e.ny, e.nvx, e.nvy = x, y, vx, vy end
  e.x, e.y, e.vx, e.vy = e.nx, e.ny, e.nvx, e.nvy
  e.nx, e.ny, e.nvx, e.nvy, e.at = x, y, vx, vy, l.time
end

local function storeAll(l, W, list)
  local me = W.me
  for i = 1, #list do
    local c = list[i]
    if c.id and abs(c.x - me.x) < 40 and abs(c.y - me.y) < 40 then store(l, c.id, c.x, c.y, (c.dx or 0) * (c.speed or 0), (c.dy or 0) * (c.speed or 0)) end
  end
end

function M.chance(speed) -- that somebody who was hit so hard calls the police
  local t = M.CALLS
  if speed <= t[1][1] then return t[1][2] end
  for i = 2, #t do
    local a, b = t[i - 1], t[i]
    if speed < b[1] then return a[2] + (b[2] - a[2]) * (speed - a[1]) / (b[1] - a[1]) end
  end
  return t[#t][2]
end

local function keepTrack(l, W, dt) -- how everybody moved a moment ago: what a hit was like is worked out from that
  l.turnIn = l.turnIn - dt
  if l.turnIn > 0 then return end
  l.turnIn = 0.1
  local me = W.me
  local speed = me.speed or 0
  store(l, 'me', me.x, me.y, me.vx or (me.dx or 0) * speed, me.vy or (me.dy or 0) * speed)
  if W.cars then storeAll(l, W, W.cars) end
  if W.cops then storeAll(l, W, W.cops) end
end

local function touch(l, W, id)
  local e, mine = l.last[id], l.last.me
  local car = find(W.cars, id)
  local cop = find(W.cops, id) or (car and car.kind == 'patrol' and car) or nil
  if not (cop or car) then return end -- a fence or something of the map: not our business
  if not e or not mine or not e.vx or not mine.vx then return end
  local fresh = l.time - e.touchAt > 1
  e.touchAt = l.time
  if not fresh then return end
  local x, y = e.x - mine.x, e.y - mine.y
  local d = max(0.1, sqrt(x * x + y * y))
  local my, their = (mine.vx * x + mine.vy * y) / d, -(e.vx * x + e.vy * y) / d
  local speed = max(my + their, 0.4 * sqrt((mine.vx - e.vx) ^ 2 + (mine.vy - e.vy) ^ 2))
  if speed < M.TOUCH then return end
  -- whose fault: the one who drove into the other. On the wrong side it is always the player
  if my < 1.5 or not (my >= their * 0.9 or (W.road and W.road.against)) then return end
  if l.peace then -- they have just let him go, but nobody lets himself be rammed
    if not cop or cop.out or speed < M.SHOVES or W.chase and W.chase.on then return end
    l.rams = (l.rams or 0) + 1
    if speed < M.RAMS and l.rams < 2 then return end
    M.paid(l)
    l.peace, l.grace = nil, -1000
  end
  local level = speed < 8 and 1 or speed < 16 and 2 or 3
  if l.time - e.hitAt < 5 and level <= e.level then return end
  e.hitAt, e.level = l.time, level
  local me = W.me
  if cop then
    local o = commit(l, W, 'hitcop', level, me.x, me.y, me.z)
    o.id, o.impact = id, speed
    if not o.seenBy and not cop.out then seen(l, o, cop) end -- the one who was hit knows it
    if o.seenBy then giveAway(l, W, o, 'patrol') end
    return
  end
  local o = commit(l, W, 'hitcar', level, me.x, me.y, me.z)
  o.id, o.key, o.impact = id, car.key, speed
  local r = l.running
  if r and speed >= 10 and same(car, r.key) then endCall(l) r = nil end -- that phone is broken now
  if car.kind == 'racer' then return end -- racers do not call the police
  if W.chase and W.chase.on and not W.chase.caught then
    if canCall(car) and speed < M.KNOCKED then giveAway(l, W, o, 'driver')
    elseif bystander(l, W, me.x, me.y, car) then giveAway(l, W, o, 'witness') end
  end
  if not (W.chase and W.chase.on) then
    l.hit = l.hit or {}
    local more, left = l.hit.on, max(M.PATIENCE[2], min(M.PATIENCE[3], M.PATIENCE[1] - speed))
    l.hit.z = me.z
    l.hit.x, l.hit.y, l.hit.time, l.hit.stood, l.hit.level, l.hit.o = me.x, me.y, 0, 0, max(level, l.hit.on and l.hit.level or 0), o
    if not l.hit.on then l.hit.price = 0 end
    l.hit.price = min(M.PRICE_MOST, l.hit.price + floor((M.PRICE[1] + M.PRICE[2] * speed * speed) / 10 + 0.5) * 10)
    local h = l.hit
    h.on, h.car, h.id, h.still, h.far = true, car.key or id, id, false, false
    h.left, h.whole = more and min(h.left, left) or left, more and h.whole or left
    h.chance = max(more and h.chance or 0, M.chance(speed))
    if not more then h.caller, h.reset, h.gone = nil, nil, nil end
    -- does he call when nobody comes back to him? He knows it now, the player does not
    local who, why = nil, nil
    if canCall(car) and speed < M.KNOCKED then
      if r or l.random() < M.chance(speed) then who, why = car, level == 3 and 'A bad crash' or 'A driver was hit' end
    elseif level == 3 and l.random() < 0.7 then who, why = bystander(l, W, me.x, me.y, car), 'Somebody saw a bad crash' end
    if who and r then startCall(l, W, who, level, why, o, true)
    elseif who and (not h.caller or level >= h.caller.heat) then h.caller = {key = who.key or who.id, id = who.id, x = who.x, y = who.y, z = who.z, heat = level, why = why} end
  end
end

-- After a crash: go to the other driver and settle it before his patience is over, or he may call the police, and it is hit and run
local function afterHit(l, W, dt)
  local h, me = l.hit, W.me
  if not h or not h.on then return end
  if W.chase and W.chase.on then h.on = false return end
  h.time = h.time + dt
  local d = sqrt((me.x - h.x) ^ 2 + (me.y - h.y) ^ 2)
  h.still, h.far = d < 40 and (me.speed or 0) < 1, h.time > 4 and d > 100
  if h.still then h.stood = h.stood + dt end
  if h.still and h.stood < M.WAIT then return end
  h.left = h.left - dt
  if h.left > 0 then return end
  h.on = false
  if h.o.seenBy == 'patrol' then l.seenAt = l.time end -- that one has only waited for the two of them
  local who = h.caller
  local car = who and find(W.cars, who.id)
  if car and not canCall(car) then who = nil end
  local run = h.far and (who or h.o.seenBy or l.running) and commit(l, W, 'hitrun', 1, h.x, h.y, h.z, nil, nil, nil, true) or nil
  if run then
    run.car = h.o.car
    if h.o.seenBy == 'patrol' then seen(l, run, {id = l.decideCop}) end -- that one saw him leave
  end
  if who then
    startCall(l, W, car or who, who.heat, who.why, h.o)
    if l.running and h.o.seenBy == nil then h.o.seenBy = 'witness' end
  end
  local r = l.running
  if r and run then
    r.heat, r.why = min(3, r.heat + 1), 'Hit and run'
    r.known[#r.known + 1] = run
    run.seenBy = run.seenBy or 'witness'
  end
  l.verdict = who and r and 'calls' or not h.o.seenBy and 'lets go' or nil
end

-- What the driver who was hit has made up his mind to do: 'calls' or 'lets go', once
function M.verdict(l) local v = l.verdict l.verdict = nil return v end

-- The matter the player can still settle with the driver he hit: {price, x, y, id, car = its key, left = s, whole, chance = that he calls}. Or nil
function M.claim(l) local h = l.hit return h and h.on and h.price and h.price > 0 and h or nil end

-- They have settled it: nobody calls the police any more, and nobody who saw it writes a ticket for it
function M.settle(l)
  local h = l.hit
  if not h or not h.on then return false end
  h.on = false
  if l.running and l.running.crash then endCall(l) end
  if l.through and (l.through.why == 'A driver was hit' or l.through.why == 'A bad crash') then l.through = nil end
  for i = #l.book, 1, -1 do if l.book[i].kind == 'hitcar' then table.remove(l.book, i) end end
  for i = #l.fresh, 1, -1 do if l.fresh[i].o.kind == 'hitcar' then table.remove(l.fresh, i) end end
  if #l.book == 0 then l.decideAt = nil end
  return true
end

-- The other driver is not there any more: put somewhere else, or gone when the player set his car back. Nobody waits, nobody calls
function M.vanished(l)
  if not M.settle(l) then return false end
  l.hit.caller, l.verdict = nil, nil
  return true
end

local function onlyHits(l) for i = 1, #l.book do if l.book[i].kind ~= 'hitcar' then return false end end return true end

---------------------------------------------------------------------------------------------------
-- What the police make of it
---------------------------------------------------------------------------------------------------

-- s out of sight after which they give up what is not worth a longer search, nil: it is. The escape bar counts to it as well
M.FAIR = 25 -- s a chase lasts at least: the first ones have to turn round before they can follow at all
function M.dropsAfter(l, heat, unseen)
  heat = heat or 1
  if heat > 2 or l.dropped or bookWeight(l) >= 6 then return end
  return max(heat <= 1 and 10 or 20, l.wasOn and l.raisedAt and M.FAIR - (l.time - l.raisedAt - (unseen or 0)) or 0)
end

local function decide(l, W)
  local chase, me = W.chase, W.me
  local on = chase and chase.on
  if l.wasOn and not on then l.stale, l.dropped = true, nil end -- the matter is closed, but ticket() still works until something new is seen
  if on and not l.wasOn then l.raisedAt = l.time end
  l.wasOn = on
  if not on and not l.stale and not (l.hit and l.hit.on) and #l.book > 0 and l.time - (l.seenAt or 0) > 25 then l.stale = true end -- nobody came after him
  if on and (chase.unseen or 0) > (M.dropsAfter(l, chase.heat, chase.unseen) or 1e9) then
    l.dropped, l.order_ = true, {act = 'drop', why = 'Not worth a longer search', x = me.x, y = me.y, z = me.z}
    return
  end
  if not l.decideAt or l.time < l.decideAt then return end
  if not on and l.hit and l.hit.on and not l.hit.far and onlyHits(l) then return end -- first they look if the two of them settle it
  local weight, cop = bookWeight(l), l.decideCop
  local heat = M.heatOf(weight)
  if on then
    local cop1 = bookFind(l, 'hitcop')
    if (chase.heat or 1) >= 3 or heat <= (chase.heat or 1) then l.decideAt = nil return end
    if not cop1 and l.time - l.raisedAt < 15 then return end -- one step at a time, but a hit on one of their own counts at once
    l.raisedAt, l.decideAt = l.time, nil
    l.order_ = {act = 'raise', heat = cop1 and heat or (chase.heat or 1) + 1, cop = cop, why = cop1 and cop1.text or l.book[#l.book].text, x = me.x, y = me.y, z = me.z}
    return
  end
  l.decideAt = nil
  if #l.book == 0 or l.stale then return end
  if weight <= 1.5 and l.time - l.warnedAt > 180 and l.random() < 0.5 then
    l.warnedAt, l.grace = l.time, l.time + 8 -- time to slow down; who goes on gets the ticket
    for i = 1, #HELD do l.on[HELD[i]].seen = false end
    l.order_ = {act = 'warn', heat = 0, cop = cop, why = l.book[1].text, x = me.x, y = me.y, z = me.z}
    none(l.book)
    return
  end
  local worst = l.book[1]
  for _, b in ipairs(l.book) do if b.weight > worst.weight then worst = b end end
  l.order_ = {act = 'stop', heat = heat, cop = cop, why = worst.text, x = worst.x or me.x, y = worst.y or me.y, z = worst.z or me.z}
end

-- Somebody else saw to it that the law was broken (an event, a race, a stolen car). witnesses: ids or keys of cars, may be left out.
-- The offence comes out of the next update()
function M.crime(l, kind, x, y, z, witnesses, level)
  if #l.crimes < 20 then l.crimes[#l.crimes + 1] = {kind = kind, x = x, y = y, z = z, witnesses = witnesses, level = level or 1} end
end

-- A speed gun has measured him, and he did not slow down. That car comes after him: the order is there after the next update()
function M.lasered(l, cop, speed, limit) l.gun = {id = cop, speed = speed, limit = limit} end

local function laser(l, W)
  local g, e, me = l.gun, l.on.speeding, W.me
  l.gun = nil
  local rule, level = M.RULES.speeding, max(1, tooFast(g.speed, g.limit))
  local o = {kind = 'speeding', level = level, text = words(l, 'speeding', g.speed, g.limit), fine = rule.fine[level], weight = rule.weight[level],
    x = me.x, y = me.y, z = me.z, speed = g.speed, limit = g.limit, same = e.fired > 0 or nil}
  seen(l, o, g)
  l.list[#l.list + 1] = o
  if e.fired == 0 then e.last = l.time end
  e.fired, e.lastLevel, e.level, e.seen, e.o = max(e.fired, level), level, level, true, o
  l.decideAt = nil
  if not (W.chase and W.chase.on) then l.order_ = {act = 'stop', heat = M.heatOf(bookWeight(l)), cop = g.id, why = o.text, x = me.x, y = me.y, z = me.z} end
end

-- He has revved his engine at this patrol car until it had enough. The order is there after the next update()
function M.provoked(l, cop) l.angry = cop end

local function angry(l, W)
  local cop, rule, me = l.angry, M.RULES.revving, W.me
  l.angry = nil
  if W.chase and W.chase.on then return end
  local o = {kind = 'revving', level = 1, text = rule.text, fine = rule.fine[1], weight = rule.weight[1], x = me.x, y = me.y, z = me.z}
  seen(l, o, {id = cop})
  l.list[#l.list + 1] = o
  l.decideAt = nil
  l.order_ = {act = 'stop', heat = M.heatOf(bookWeight(l)), cop = cop, why = o.text, x = me.x, y = me.y, z = me.z}
end

local function crimes(l, W)
  for i = 1, #l.crimes do
    local c, me = l.crimes[i], W.me
    local o = commit(l, W, c.kind, c.level, c.x or me.x, c.y or me.y, c.z or me.z)
    if o.weight >= 5 then giveAway(l, W, o, 'witness') end -- a robbery, a stolen car: somebody has suffered it
    local who = c.witnesses
    if type(who) ~= 'table' then who = who and {who} or {} end
    for _, key in ipairs(who) do
      local car
      for _, v in ipairs(W.cars or {}) do if same(v, key) then car = v break end end
      if car and canCall(car) then startCall(l, W, car, min(3, M.heatOf(o.weight)), o.text, o) break end
    end
  end
  none(l.crimes)
end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

-- A car the police have had trouble with before: a patrol that looks at it for long enough recognises it, and comes after it.
-- The hotter the car the quicker, and somebody who drives fast draws more eyes. dt: s since the last look
local function recognise(l, W, dt)
  local level = l.known or 0
  if level < M.KNOWN or W.chase and W.chase.on or W.busy == 'shop' or l.time < (l.calmKnown or 0) then l.know = 0 return end
  local cop, d = watcher(l, W, 1.5) -- not right after a ticket or a chase, see range()
  if not cop or not cop.patrol then l.know = max(0, (l.know or 0) - 0.12 * dt) return end
  local time = 11 - 0.95 * level -- s: 9 for a car they have seen before, 1.5 for the most wanted one
  local speed = W.me.speed or 0
  l.know = (l.know or 0) + dt / time * (1.5 - d / M.RANGE * 0.6) * (l.doing and 1.6 or speed < 14 and 0.6 or 1)
  if l.know < 1 then return end
  l.know = 0
  if l.decideAt or l.order_ then return end -- he comes anyway
  local rule, bad = M.RULES.known, level >= 8 and 3 or level >= 5 and 2 or 1
  local o = {kind = 'known', level = bad, text = rule.text, fine = rule.fine[bad], weight = rule.weight[bad]}
  note(l, o)
  l.seenAt = l.time
  l.order_ = {act = 'stop', heat = 1, cop = cop.id, why = 'They recognised your car', known = true, x = W.me.x, y = W.me.y, z = W.me.z}
end

local function stopAll(l) -- the player was put somewhere else: nothing goes on any more
  for _, kind in ipairs(HELD) do local e = l.on[kind] e.t[1], e.t[2], e.t[3], e.fired, e.off = 0, 0, 0, 0, 9 end
  l.meter, l.lastLimit, l.red = 0, nil, true
  if l.hit then l.hit.on = false end
  none(l.fresh)
  for _, e in pairs(l.last) do e.at, e.vx = -1000, nil end
end

function M.update(l, W, dt)
  local list, me = none(l.list), W.me
  if not me or not (dt > 0) then return list end -- paused
  l.time = l.time + dt
  if l.peace and W.touching then for i = 1, #W.touching do touch(l, W, W.touching[i]) end end
  if peace(l, W, dt) then
    keepTrack(l, W, dt)
    l.doing, l.x, l.y, l.speed, l.id = nil, me.x, me.y, me.speed or 0, me.id
    return list
  end
  local speed = me.speed or 0
  if l.x then
    local far = sqrt((me.x - l.x) ^ 2 + (me.y - l.y) ^ 2)
    if me.id ~= l.id or far > max(speed, l.speed, 5) * dt * 1.5 + 4 then stopAll(l) end
  end
  l.x, l.y, l.speed, l.id = me.x, me.y, speed, me.id
  l.doing = nil
  if W.busy == 'shop' then return list end

  local road = W.road
  local onRoad = road and road.on ~= false
  local limit = onRoad and road.limit or nil
  -- a lower limit counts after 2.5 s: time to brake, and a side street under a bridge does not count
  if limit and l.lastLimit and limit < l.lastLimit - 0.5 and l.limitHold < 2.5 then
    l.limitHold = l.limitHold + dt
    limit = l.lastLimit
  else l.limitHold, l.lastLimit = 0, limit end

  local level = tooFast(speed, limit)
  held(l, W, 'speeding', level, dt, speed, limit)
  if level > 0 then l.doing = 'speeding' end

  local against = (onRoad and road.against and speed > 8) and true or false
  if against and road.junction then against = nil end -- between two roads nobody knows which side is right
  if against ~= nil then held(l, W, 'wrongside', against and 2 or 0, dt) end
  if against and l.on.wrongside.t[1] > 1 then l.doing = l.doing or 'wrongside' end -- not for overtaking

  local red = onRoad and road.red or false
  if red and not l.red and speed > 3 and l.time - l.reds > M.RULES.redlight.pause then
    l.reds = l.time
    commit(l, W, 'redlight', 1, me.x, me.y, me.z)
  end
  l.red = red

  held(l, W, 'racing', (W.busy == 'race' and onRoad and speed > (limit or 14) * 1.2) and 1 or 0, dt)
  local chase = W.chase
  local flees = chase and chase.on and (chase.heat or 1) <= 2 and not chase.caught and speed > 14 and (chase.unseen or 0) < 2
  held(l, W, 'evading', flees and 1 or 0, dt)

  -- reckless: a bit of everything, long enough
  local wild = 0
  if onRoad then
    if abs(me.slide or 0) > 0.4 and abs(me.slide or 0) < 2.2 and speed > 12 then wild = wild + 1 end
    if against and speed > 20 then wild = wild + 0.7 end
    if me.air and speed > 15 then wild = wild + 0.8 end
    if wild > 0 and level >= 2 then wild = wild + (level - 1) * 0.4 end -- speed alone is speeding
  end
  if l.meter > 2 and wild > 0 then l.doing = 'reckless' end
  l.meter = max(0, min(12, l.meter + (wild > 0 and wild or -0.5) * dt))
  l.meterRest = max(0, l.meterRest - dt)
  if l.meter >= 5 and l.meterRest == 0 then
    commit(l, W, 'reckless', l.meter >= 9 and 2 or 1, me.x, me.y, me.z)
    l.meterRest = M.RULES.reckless.pause
  end

  -- crashes
  local touching = W.touching
  if touching then for i = 1, #touching do touch(l, W, touching[i]) end end
  keepTrack(l, W, dt)
  afterHit(l, W, dt)
  if #l.crimes > 0 then crimes(l, W) end
  runCall(l, W, dt)

  -- what goes on, or was over a moment ago, and nobody has seen yet
  l.lookIn = l.lookIn - dt
  if l.lookIn <= 0 then
    l.lookIn = 0.2
    l.known = W.known
    recognise(l, W, 0.2)
    for i = 1, #HELD do
      local e = l.on[HELD[i]]
      if e.fired > 0 and not e.seen and e.off == 0 then
        local cop = watcher(l, W, e.o.weight)
        if cop then e.seen = true giveAway(l, W, again(l, e.o, cop), 'patrol') end
      end
    end
    for i = #l.fresh, 1, -1 do
      local f = l.fresh[i]
      local cop = f.o.seenBy ~= 'patrol' and watcher(l, W, f.o.weight)
      if cop then giveAway(l, W, again(l, f.o, cop), 'patrol') end
      if cop or f.o.seenBy == 'patrol' or l.time > f.till then table.remove(l.fresh, i) end
    end
  end
  if l.tip then
    if W.chase and W.chase.on then l.tip.left = l.tip.left - dt else l.tip = nil end
  end
  decide(l, W)
  if l.gun then laser(l, W) end
  if l.angry then angry(l, W) end
  return list
end

return M
