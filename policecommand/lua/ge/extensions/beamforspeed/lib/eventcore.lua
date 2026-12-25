-- Random events: what is the same for all of them. When one starts and where, who belongs to it, when it is over, and that nothing stays behind.
-- An event is a table of rules (see eventkinds.lua and eventrobbery.lua):
--   id, title      name inside the mod, name on the display
--   weight         how often it is picked: a number or function(c)
--   every          s before the same kind may come again
--   place          {where = 'shoulder'|'lane'|'road', straight}: where it stands; left out when it uses cars that are there already
--   can(c)         false: not possible now
--   start(c, e, spot)     puts the actors there; false = could not, nothing stays
--   phases[name](c, e, dt)  one step of a phase; returns the name of the next one or nil. The first is e.phase = 'wait'
--   chase = true   may start during a chase.  chaseOk = true: goes on during a chase
--   moves = true   follows its first actor.  life: s after which it goes when the player is far away.  near: m that count as having met it
--   quick(c, e, W, dt)  called 20 times per second while the player is in the middle of it: for somebody the event drives itself
--   jumpOk, carOk  goes on when the player is put somewhere else, or takes another car
-- Actors come from the traffic. Three ways: 'made' (put there for the event), 'lent' (a driver who was there anyway), and either of them can be
-- 'held' (its real car belongs to the event for a while).
-- Plain rules only and no game calls: what the game has to do comes in through o, so it can be tested outside BeamNG.

local looks = require('/lua/ge/extensions/beamforspeed/lib/eventlooks')

local M = {}

local sqrt, max, min, floor, abs = math.sqrt, math.max, math.min, math.floor, math.abs

M.FAR = 750                        -- m: nothing is put there nearer than this, seen or not
M.SPOT = 1150                      -- m: and nothing further away than this
M.AHEAD, M.ROUND = 980, 220        -- m: first it looks round the point so far ahead of the player: most of what is put elsewhere is never met
M.STAYS = 4                        -- s: so long somebody who is no longer needed stands there at least. Whoever was stopped never drives again: he goes when nobody sees him
M.HARM = 4000                      -- damage: with more than that he does not drive any more. Then he goes when nobody sees it
M.GONE = 700                       -- m: cars are only taken away beyond this
M.FORGET = 1300                    -- m: an event this far away is over. Out there it costs nothing to try again at a better place
M.BEHIND = 850                     -- m: and one that he has turned his back on goes a little sooner
M.AGAIN = 60                       -- s after which a kind that was never met may come again
M.APART = 400                      -- m between two events
M.MOST = 3                         -- events at the same time
M.FIRST, M.LEAST, M.MORE = 20, 25, 35 -- s until the first one, and between two: LEAST to LEAST + MORE
M.TRIES = 7                        -- places looked at, one per step
M.JUMP = 150                       -- m in one step: the player was put somewhere else
M.READ = 5                         -- s a message has the screen for itself before the next one may come
M.AFTER = 7                        -- s the end of an event stays on the display
M.LOST = 4                         -- s an actor may be missing while the player is near

-- o: say, earn, guide, crime, wanted, busy, traffic, random as in the contract, all of them safe to call,
--    damage(id) -> number or nil, where(id) -> x, y, z, speed, dx, dy, vx, vy, up of a real car or nil (the last five may be missing),
--    send(id, text) to a real car, log(text) one line
function M.new(o, kinds)
  local c = {o = o, t = o.traffic, kinds = {}, byId = {}, events = {}, left = {}, last = nil, lastAt = {}, skip = {}, time = 0, wait = M.FIRST, density = 1,
    index = {}, stock = {}, me = nil, chase = {on = false, heat = 0}, road = nil, count = {}, nextId = 0, view = {}, prompt = {}, hits = {}, news = {}, saidAt = -99, outro = {left = 0}}
  for _, k in ipairs(kinds) do
    c.kinds[#c.kinds + 1], c.byId[k.id] = k, k
    c.count[k.id] = {started = 0, met = 0, done = 0, failed = 0, gone = 0, earned = 0}
  end
  return setmetatable(c, {__index = M})
end

function M:log(text, minor) if self.o.log then self.o.log(text, minor) end end

-- One message at a time, each of them long enough to be read at speed. What comes in between waits, and only the newest of it.
-- now: the end of something does not wait
-- more = {kind = 'event', title = ..}: something new is going on nearby. It has its own line at the top and a quiet sound
function M:say(text, tone, now, more)
  if now or self.time - self.saidAt >= M.READ then
    self.news.text, self.saidAt = nil, self.time
    self.o.say(text, tone, more)
    if more and self.o.ear then self.o.ear('event_new') end
  else self.news.text, self.news.tone, self.news.at, self.news.more = text, tone, self.time, more end
end

local function far(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
M.far = far
function M.point(x, y) return {x, y, x = x, y = y} end -- traffic.spot may read either
function M:rnd() return self.o.random() end
function M:between(a, b) return a + (b - a) * self.o.random() end

---------------------------------------------------------------------------------------------------
-- Actors
---------------------------------------------------------------------------------------------------

local function actor(e, name, key, how)
  local a = {name = name, key = key, how = how, x = e.x, y = e.y, z = e.z, dx = 0, dy = 1, vx = 0, vy = 0, speed = 0, near = false, dist = 1e9, missing = 0, hits = 0, quiet = 9}
  e.actors[#e.actors + 1] = a
  e[name] = a
  return a
end

-- Puts somebody there. what: as traffic.park wants it. Returns the actor or nil
function M:cast(e, name, what)
  if self.me and far(what.x, what.y, self.me.x, self.me.y) < M.FAR - 60 then return end -- never where the player could see it come
  what.kind = what.kind or 'actor'
  local key = self.t.park(what)
  if not key then return end
  local a = actor(e, name, key, 'made')
  a.x, a.y, a.z, a.dx, a.dy, a.kind = what.x, what.y, what.z, what.dx, what.dy, what.kind
  a.stock = what.stock
  return a
end

-- Is one of the full vehicles (the bank truck, the tow truck) still out for an event?
function M:uses(what)
  for _, list in ipairs({self.events, self.left}) do
    for _, e in ipairs(list) do for _, a in ipairs(e.actors) do if a.stock == what then return true end end end
  end
  return false
end

-- A driver who is there anyway. car: an entry of traffic.cars()
function M:borrow(e, name, car)
  for _, list in ipairs({self.events, self.left}) do
    for _, other in ipairs(list) do
      for _, a in ipairs(other.actors) do if a.key == car.key then return end end
    end
  end
  local a = actor(e, name, car.key, 'lent')
  a.x, a.y, a.z, a.dx, a.dy, a.kind, a.speed, a.dist = car.x, car.y, car.z, car.dx, car.dy, car.kind, car.speed or 0, far(car.x, car.y, self.me.x, self.me.y)
  return a
end

-- Its real car belongs to the event from now on: somebody has to tell it what to do. False when there is no car for it
function M:hold(a)
  if a.held then return true end
  if not a.key then return false end
  local id = self.t.take(a.key)
  if not id then return false end
  a.held, a.id, a.key, a.missing = true, id, nil, 0
  return true
end

function M:goTo(a, x, y, z, how) if a.key then a.goal = true self.t.goTo(a.key, x, y, z, how) end end

-- Text for the car itself. It is sent again when a copy turns into a real car, so text has to be something that may be said twice
function M:tell(a, text)
  a.want = text
  if a.held then self.o.send(a.id, text) elseif a.key and a.near and a.real then self.t.tell(a.key, text) end
end

-- The event does not need this one any more
function M:release(e, a)
  for i, b in ipairs(e.actors) do if b == a then table.remove(e.actors, i) break end end
  if e[a.name] == a then e[a.name] = nil end
  if a.lost and a.how == 'lent' then return end
  if a.key and a.how == 'lent' then self.t.free(a.key) return end
  self.left[#self.left + 1] = {actors = {a}}
end

-- He drives on like everybody else. One who was made for the event is taken away later, when he is far off
function M:driveOn(e, a)
  if a.held and not a.halted then -- one the event has driven itself: the traffic has him back at once, not only when he is far away
    if a.handled then self.o.send(a.id, looks.wake()) end
    a.key, a.held, a.id, a.handled = self.t.giveBack(a.id, a.kind or 'civil'), nil, nil, nil
  end
  if a.key and a.how == 'made' and not a.stock then self.t.free(a.key) end
  self:release(e, a)
end

local function refresh(c, a, dt)
  local me = c.me
  if a.held then
    local x, y, z, speed, dx, dy, vx, vy, up = c.o.where(a.id)
    if x then
      a.x, a.y, a.z, a.speed, a.missing = x, y, z, speed or 0, 0
      if dx then a.dx, a.dy = dx, dy end
      a.wx, a.wy, a.up = vx, vy, up
    else a.missing = a.missing + dt end
    a.near, a.real = x ~= nil, true
    a.dist = far(a.x, a.y, me.x, me.y)
  else
    local car = c.index[a.key]
    if car then
      a.x, a.y, a.z, a.dx, a.dy, a.speed, a.id, a.missing, a.near = car.x, car.y, car.z, car.dx, car.dy, car.speed or 0, car.id, 0, true
      a.dist = far(a.x, a.y, me.x, me.y)
      a.lastDist = a.dist
      local real = car.real or car.id ~= nil
      if real and not a.real and a.want then c.t.tell(a.key, a.want) end
      a.real = real
    else
      a.near, a.real, a.id = false, false, nil
      if c.t.where then -- not in the contract: used when the traffic offers it
        local x, y, z = c.t.where(a.key)
        if x then a.x, a.y, a.z = x, y, z or a.z end
      end
      a.dist = far(a.x, a.y, me.x, me.y)
      -- one that drives has gone on from where it was seen last: only one that disappeared close to the player is really missing
      a.missing = a.dist < 600 and (not a.goal or (a.lastDist or 1e9) < 600) and a.missing + dt or 0
    end
  end
  if a.missing > M.LOST then a.lost = true end
  -- how hard the player hits it: the difference of speeds just before, because just after it is gone
  local vx, vy = a.held and a.wx or a.dx * a.speed, a.held and a.wy or a.dy * a.speed
  if a.id and c.hits[a.id] then
    local now, before = far(vx, vy, me.vx or 0, me.vy or 0), far(a.vx, a.vy, c.mvx or me.vx or 0, c.mvy or me.vy or 0)
    a.touch = true
    a.hit = a.quiet > 0.6 and max(now, before) or nil
    if a.hit and a.hit > 2 then a.hits = a.hits + 1 end
    a.quiet = 0
  else a.touch, a.hit, a.quiet = false, nil, a.quiet + dt end
  a.vx, a.vy = vx, vy
end

-- Cars nobody needs any more go when the player is far away or cannot see them. now: the mode ends
local function tidy(c, dt, now)
  for i = #c.left, 1, -1 do
    local a = c.left[i].actors[1]
    if c.me then refresh(c, a, dt) end
    a.leftFor = (a.leftFor or 0) + dt
    local hidden = not now and not a.lost and a.leftFor > M.STAYS and c.t.hidden and c.t.hidden(a.x, a.y, a.z, a.dx, a.dy)
    a.dark = hidden and (a.dark or 0) + dt or 0
    local away = now or a.lost or a.dist > M.GONE or (a.key and not a.near) or a.dark > 2
    if a.held and (away or a.dist > 300 and not a.halted) and not a.lost then
      local stopped = a.halted and not now
      if a.handled then c.o.send(a.id, looks.wake() .. ' ' .. looks.hazards(false)) end
      -- its real car goes back to the traffic, from there it is handled like the others
      a.key, a.held = c.t.giveBack(a.id, a.kind or 'civil'), nil
      a.id, a.missing, a.halted, a.handled = nil, 0, nil, nil
      if a.key and a.how == 'lent' then
        if not (stopped and c.t.sendAway and c.t.sendAway(a.key)) then c.t.free(a.key) end
        a.key = nil
      end
    end
    if not a.key then
      if a.lost or not a.held then table.remove(c.left, i) end
    elseif away then -- also when it is missing: the traffic may know better
      if a.key and a.how == 'made' then c.t.vanish(a.key) elseif a.key then c.t.free(a.key) end
      table.remove(c.left, i)
    end
  end
end

---------------------------------------------------------------------------------------------------
-- What an event may ask and say
---------------------------------------------------------------------------------------------------

-- The player is in the middle of this one now. False when he is busy with something else
function M:engage(e)
  if e.engaged then return true end
  if self.engaged or (self.busyWith and self.busyWith ~= 'event') then return false end
  if self.o.busy('event') == false then return false end
  e.engaged, self.engaged, e.carId = true, e, self.me and self.me.id
  return true
end

function M:disengage(e)
  if not e.engaged then return end
  e.engaged, self.engaged = false, nil
  if e.guided then e.guided = nil self.o.guide(nil) end
  self.o.busy(nil, 'event')
end

function M:guide(e, x, y, z, name) e.guided = true self.o.guide(x, y, z, name) end
function M:earn(e, amount, why)
  amount = floor(amount / 10 + 0.5) * 10
  if amount <= 0 then return 0 end
  self.count[e.kind].earned = self.count[e.kind].earned + amount
  self.o.earn(amount, why or e.rule.title)
  return amount
end

-- text: one line. left: s. part: 0..1. Only the one the player is in the middle of is shown.
-- x = false: there is no place to go to. (Giving the player's own place instead hung the mark of the event on the player.)
function M:show(e, text, part, left, tone, x, y)
  local v = self.view
  v.on, v.title, v.text, v.part, v.left, v.tone = true, e.rule.title, text, part, left, tone
  v.partName = nil
  if x == false then v.x, v.y = nil, nil else v.x, v.y = x or e.x, y or e.y end
end

-- His car stands, and nothing brings it back to life: neutral, brakes, handbrake, hazard lights
function M:halt(a, more)
  if self:hold(a) then
    a.halted, a.handled = true, true
    self:tell(a, looks.halt() .. ' ' .. looks.hazards(true) .. (more and ' ' .. more or ''))
    return true
  end
  if a.key then self:goTo(a, a.x, a.y, a.z, {speed = 0.1}) end -- no real car to hold: at least it does not drive on
  return false
end
M.AGAIN_AT = 40                    -- s until the same chance is announced again
function M:offer(e, text, key, name) -- name: what stands at its mark on the circle
  if self.engaged or self.busyWith or (self.chase.on and not e.rule.chaseOk) then return end
  -- A chance without a key is news, not a question: one quiet line at the top with its sound, once. After that only its mark shows where it is
  if text and not key then
    if not e.toldAt or self.time - e.toldAt > M.AGAIN_AT then
      self:say(text, nil, true, {kind = 'event', title = e.rule.title}) -- what has happened, and then what he can do
    end
    e.toldAt, self.told = self.time, e -- counts from when it was last near
    text, name = nil, name or e.rule.title
  end
  local p = self.prompt
  if p.on and p.dist <= e.dist then return end
  p.on, p.text, p.key, p.name, p.dist, p.x, p.y, p.z = true, text, key, name, e.dist, e.x, e.y, e.z
end
-- Somebody notices a car that stays behind him, not one that drives past or comes the other way. s for which the player has followed him, within so many m
function M:follows(e, a, dt, most, name)
  local me = self.me
  local rx, ry = a.x - me.x, a.y - me.y
  local same = me.dx * a.dx + me.dy * a.dy > 0.6 and rx * a.dx + ry * a.dy > 0
  local yes = a.near and a.dist < most and same and me.speed > 3 and me.speed < a.speed + 12 -- much faster than him: that is somebody about to go past
  name = name or 'followed'
  e[name] = yes and (e[name] or 0) + dt or max(0, (e[name] or 0) - dt * 2)
  return e[name]
end
function M:free() return not self.engaged and not self.busyWith end

-- how: 'done' (it went the way the player wanted), 'failed', 'gone' (nothing happened)
function M:finish(e, how, text, tone)
  if e.over then return end
  e.over = how
  local mine = e.engaged
  self:disengage(e)
  local n = self.count[e.kind]
  n[how] = (n[how] or 0) + 1
  if not e.met and self.lastAt[e.kind] then self.lastAt[e.kind] = self.time - (e.rule.every or 120) + M.AGAIN end
  tone = tone or (how == 'done' and 'good' or how == 'failed' and 'bad' or nil)
  if text then
    self:say(text, tone, true)
    local o = self.outro
    o.title, o.text, o.tone, o.left = e.rule.title, text, tone, M.AFTER
  end
  if mine or how ~= 'gone' then self:log(string.format('Event %s ends in %s after %d s: %s%s', e.kind, e.phase, floor(e.time), how, text and ', ' .. text or '')) end
  if e.rule.finish then e.rule.finish(self, e, how) end
  for i = #e.actors, 1, -1 do
    local a = e.actors[i]
    if a.off then self:driveOn(e, a) else self:release(e, a) end
  end
end

-- Is the player driving like an idiot? Near somebody who would mind
function M:reckless()
  local me = self.me
  local limit = self.road and self.road.limit or 22
  return me.speed > max(limit * 1.4, limit + 8) or (me.speed > 10 and abs(me.slide or 0) > 0.35) or (me.nitro and me.speed > 15) or false
end

-- A place about this far away, for somebody to go to
function M:target(lo, hi, where)
  local me = self.me
  local x, y, z, dx, dy = self.t.spot({near = M.point(me.x, me.y), min = lo, max = hi, where = where or 'road'})
  return x, y, z, dx, dy
end

-- A driver who is there anyway, between lo and hi m away. ahead: he should be in front of the player. test(car) -> bool
function M:driver(kinds, lo, hi, ahead, test)
  local me, best, bestScore = self.me, nil, -1e9
  for _, car in ipairs(self.list or {}) do
    if kinds[car.kind] and car.key then
      local x, y = car.x - me.x, car.y - me.y
      local d = sqrt(x * x + y * y)
      if d >= lo and d <= hi and (not test or test(car)) then
        local score = self:rnd() + (ahead and (x * me.dx + y * me.dy) / d or 0)
        if score > bestScore then best, bestScore = car, score end
      end
    end
  end
  return best
end

---------------------------------------------------------------------------------------------------
-- Choosing
---------------------------------------------------------------------------------------------------

local function weightOf(c, k)
  local w = k.weight or 1
  return type(w) == 'function' and w(c) or w
end

local function possible(c, k)
  if k.id == c.last or (c.skip[k.id] or -1) > c.time then return false end
  if c.lastAt[k.id] and c.time - c.lastAt[k.id] < (k.every or 120) then return false end
  if c.chase.on and not k.chase then return false end
  for _, e in ipairs(c.events) do if e.kind == k.id then return false end end
  return not k.can or k.can(c)
end

function M:choose()
  local sum, list = 0, {}
  for _, k in ipairs(self.kinds) do
    if possible(self, k) then
      local w = weightOf(self, k)
      if w > 0 then sum = sum + w list[#list + 1] = {k, sum} end
    end
  end
  local r = self:rnd() * sum
  for _, p in ipairs(list) do if r < p[2] then return p[1] end end
end

local function begin(c, k, spot)
  c.nextId = c.nextId + 1
  local e = {n = c.nextId, kind = k.id, rule = k, phase = 'wait', time = 0, phaseTime = 0, actors = {}, dist = 1e9,
    x = spot and spot.x or c.me.x, y = spot and spot.y or c.me.y, z = spot and spot.z or c.me.z, dx = spot and spot.dx or 0, dy = spot and spot.dy or 1, width = spot and spot.width or 3.5}
  if k.start(c, e, spot) == false then
    e.over = 'gone'
    for i = #e.actors, 1, -1 do c:release(e, e.actors[i]) end
    c.skip[k.id] = c.time + 40
    return
  end
  if k.moves and e.actors[1] then e.x, e.y, e.z, e.dist = e.actors[1].x, e.actors[1].y, e.actors[1].z, e.actors[1].dist end
  c.events[#c.events + 1] = e
  c.last, c.lastAt[k.id] = k.id, c.time
  c.count[k.id].started = c.count[k.id].started + 1
  return e
end

local function pause(c) return (M.LEAST + M.MORE * c:rnd()) / max(0.1, c.density) end

-- One place is looked at per step. It should be ahead of the player, so that he meets it
local function look(c)
  local s, me = c.search, c.me
  local p = s.kind.place
  s.tries = s.tries + 1
  local what = {near = M.point(me.x, me.y), min = M.FAR, max = M.SPOT, where = p.where, straight = p.straight, out = true}
  if me.speed > 5 and s.tries < M.TRIES then what.near, what.min, what.max = M.point(me.x + me.dx * M.AHEAD, me.y + me.dy * M.AHEAD), 0, M.ROUND end
  local x, y, z, dx, dy, width = c.t.spot(what)
  if x and far(x, y, me.x, me.y) >= M.FAR then
    local ok = true
    for _, e in ipairs(c.events) do if far(x, y, e.x, e.y) < M.APART then ok = false end end
    if ok then
      local d = far(x, y, me.x, me.y)
      local score = me.speed > 5 and ((x - me.x) * me.dx + (y - me.y) * me.dy) / d or 0.7
      if not s.spot or score > s.score then s.spot, s.score = {x = x, y = y, z = z, dx = dx, dy = dy, width = width}, score end
    end
  end
  if s.spot and s.score > 0.985 or s.tries >= M.TRIES then
    c.search = nil
    local e = s.spot and far(s.spot.x, s.spot.y, me.x, me.y) >= M.FAR and begin(c, s.kind, s.spot)
    if not s.spot then c.skip[s.kind.id] = c.time + 40 end
    c.wait = e and pause(c) or 4
  end
end

local function seek(c, dt)
  if c.density <= 0 or c.engaged or c.busyWith then c.search = nil return end
  c.wait = c.wait - dt
  if c.search then
    if c.chase.on and not c.search.kind.chase then c.search = nil return end
    return look(c)
  end
  if c.wait > 0 then return end
  local most = max(1, min(M.MOST, floor(3 * c.density + 0.5)))
  if #c.events >= most then c.wait = 3 return end
  local k = c:choose()
  if not k then c.wait = 5 return end
  if k.place then c.search = {kind = k, tries = 0} return end
  c.wait = begin(c, k) and pause(c) or 4
end

-- For the test window: this kind next, as soon as there is a place for it
function M:force(id)
  local k = self.byId[id]
  if not k or not self.me then return false end
  if k.can and not k.can(self) then return false end
  if k.place then self.search = {kind = k, tries = 0} return true end
  return begin(self, k) ~= nil
end

---------------------------------------------------------------------------------------------------
-- Every step
---------------------------------------------------------------------------------------------------

local function step(c, e, dt, jumped)
  local rule, me = e.rule, c.me
  e.time, e.phaseTime = e.time + dt, e.phaseTime + dt
  for _, a in ipairs(e.actors) do
    refresh(c, a, dt)
  end
  local lead = e.actors[1]
  if rule.moves and lead then e.x, e.y, e.z = lead.x, lead.y, lead.z end
  e.dist = far(e.x, e.y, me.x, me.y)
  for i = #e.actors, 1, -1 do
    local a = e.actors[i]
    if a.lost then
      if a.need ~= false then return c:finish(e, e.engaged and 'failed' or 'gone', e.engaged and 'It is over' or nil) end
      table.remove(e.actors, i)
      if e[a.name] == a then e[a.name] = nil end
    end
  end
  if not e.met and e.dist < (rule.near or 130) then
    e.met = true
    c.count[e.kind].met = c.count[e.kind].met + 1
    c.metAt = c.time
  end
  if e.engaged then
    if jumped and not rule.jumpOk then return c:finish(e, 'failed', rule.lostText or 'You left. It is over') end
    if me.id ~= e.carId and not rule.carOk then return c:finish(e, 'failed', rule.carText or 'You changed cars. It is over') end
  end
  if c.chase.on and not rule.chaseOk then
    if e.engaged then return c:finish(e, 'failed', rule.chaseText or 'The police are after you. It is over') end
    if e.lentOnly then return c:finish(e, 'gone') end -- the police need their cars, and nobody has time to look
  end
  if not e.engaged then
    local late = e.time > (rule.life or 420) and e.dist > M.FAR
    local behind = not e.met and not rule.moves and e.dist > M.BEHIND and me.speed > 5 and (e.x - me.x) * me.dx + (e.y - me.y) * me.dy < -0.3 * e.dist
    if (e.met and e.dist > M.GONE) or e.dist > (rule.forget or M.FORGET) or behind or late then return c:finish(e, 'gone') end
    if c.chase.on and not rule.chaseOk then return end -- it only stands there now
  end
  local nextPhase = rule.phases[e.phase](c, e, dt)
  if e.over then return end
  if nextPhase and nextPhase ~= e.phase then
    c:log(string.format('Event %s: %s -> %s after %d s%s', e.kind, e.phase, nextPhase, floor(e.phaseTime), e.why and ', ' .. e.why or ''))
    e.phase, e.phaseTime, e.why = nextPhase, 0, nil
  end
end

-- W: as in the contract. hits: {[id] = true} what the player touched since the last step
function M:update(W, dt, hits)
  local me = W.me
  if not me or not me.x then return end
  self.time = self.time + dt
  self.me, self.road, self.hits = me, W.road, hits or {}
  self.list = W.cars or {}
  self.busyWith = W.busy
  if W.busy == 'event' then self.busyWith = nil end
  local chase = W.chase
  self.chase.on, self.chase.heat, self.chase.caught, self.chase.unseen = chase and chase.on or false, chase and chase.heat or 0, chase and chase.caught or false, chase and chase.unseen or 0
  local index = self.index
  for k in pairs(index) do index[k] = nil end
  for _, car in ipairs(self.list) do if car.key then index[car.key] = car end end
  local jumped = self.px and far(me.x, me.y, self.px, self.py) > max(M.JUMP, me.speed * dt * 3) or false
  self.px, self.py = me.x, me.y
  self.view.on, self.prompt.on, self.sign = false, false, nil
  self.outro.left = self.outro.left - dt
  local news = self.news
  if news.text and self.time - self.saidAt >= M.READ then
    if self.time - news.at < 8 then self:say(news.text, news.tone, true, news.more) else news.text = nil end
  end

  for i = #self.events, 1, -1 do
    local e = self.events[i]
    if not e.over then step(self, e, dt, jumped) end
    if e.over then table.remove(self.events, i) end
  end
  tidy(self, dt)
  seek(self, dt)
  self.mvx, self.mvy = me.vx or 0, me.vy or 0
end

-- between two steps, for an event that drives somebody itself
function M:quick(W, dt)
  local e = self.engaged
  if e and not e.over and e.rule.quick then e.rule.quick(self, e, W, dt) end
end

function M:busted()
  local e = self.engaged
  if not e then return end
  if e.rule.busted then e.rule.busted(self, e) end
  self:finish(e, 'failed', e.rule.bustedText or 'Busted. It is over')
end

-- The mode ends: nobody waits for the player to be far away any more
function M:stop()
  for _, e in ipairs(self.events) do self:finish(e, 'gone') end
  self.events, self.search = {}, nil
  tidy(self, 0, true)
  tidy(self, 0, true)
  self.left = {}
end

return M
