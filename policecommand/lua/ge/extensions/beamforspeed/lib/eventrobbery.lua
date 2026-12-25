-- The transports of money, in five tiers: from a small van nobody guards to a bank truck between two armoured police 4x4s. One set of rules for all:
--   drive    they drive a real route at a normal speed, and nobody knows more than what he sees
--   flee     the player has hit one of them or blocked the road: the driver wants to get away and does not mind what happens to the player.
--            Every hit and every wall costs the truck a part of its armour, and the less there is left, the wilder he drives
--   dying    the engine is gone, it rolls out
--   collect  it stands for good, the doors are open: whoever stands in the circle behind it gets the money, bag by bag. And so do the police come
--   carry    the money is only the player's when he has got away with it
-- The guards fight as long as it lasts, also when the truck stands: a patrol car becomes a car of the chase the moment the police come, an armoured
-- one is driven from here. Nobody drives off and leaves the player alone.
-- How they drive is in eventgetaway.lua, what one sees of the money in cashview.lua. No game calls here.

local looks = require('/lua/ge/extensions/beamforspeed/lib/eventlooks')
local core = require('/lua/ge/extensions/beamforspeed/lib/eventcore')
local kinds = require('/lua/ge/extensions/beamforspeed/lib/eventkinds')
local getaway = require('/lua/ge/extensions/beamforspeed/lib/eventgetaway')

local M = {}

local sqrt, max, min, floor, abs = math.sqrt, math.max, math.min, math.floor, math.abs
local far, money = core.far, kinds.money

-- hit: part of the armour a hit takes for every m/s above the first 1.5, most: at most by one hit. crash: damage of the car (as the game counts
-- it) that is worth the whole armour. police: s from the alarm until the police are there. quick: s in which a fast job is done, slow: a slow one.
-- engine: hp per tonne, at most times its own, extra weight on the wheels (g), help from outside (m/s2). The bank truck has 31 hp per tonne and
-- needs 28 s to 100 km/h: as it is, nobody would call that a getaway
-- at: heat the moment it is attacked. heat: when it is open, more: when the money is in the car. load: s it takes, bags: in so many slices.
-- weight: how often, against the other tiers and all the other events. second, first: who drives behind it and in front of it. need: not without him.
-- chance: how often there is one in front. pin: times the usual time it has to be held
M.RULES = {
  cash = {tier = 1, title = 'Cash van', weight = 1.7, every = 900, loot = {900, 1500}, heat = 3, load = 5, bags = 5, name = 'van', head = 'van', hit = 0.021, most = 0.2, crash = 45000, police = 110, quick = 45, slow = 130, engine = {115, 2.5, 0.12, 0.5}},
  guarded = {tier = 2, title = 'Guarded cash van', weight = 1.2, every = 1100, loot = {1800, 2800}, heat = 3, more = 4, load = 6, bags = 6, name = 'van', head = 'van', hit = 0.018, most = 0.17, crash = 52000, police = 90, quick = 50, slow = 140, engine = {120, 2.6, 0.12, 0.6},
    second = 'patrol', need = true},
  convoy = {tier = 3, title = 'Bank convoy', weight = 0.9, every = 1500, bank = true, loot = {4000, 6500}, heat = 4, more = 5, load = 8, bags = 8, name = 'truck', head = 'truck', hit = 0.0135, most = 0.13, crash = 90000, police = 100, quick = 60, slow = 170, engine = {80, 2.8, 0.12, 0.9},
    second = 'patrol', first = 'patrol', chance = 0.35},
  heavy = {tier = 4, title = 'Heavy bank convoy', weight = 0.5, every = 1800, bank = true, loot = {8500, 13000}, heat = 6, more = 7, load = 11, bags = 11, name = 'truck', head = 'truck', hit = 0.0115, most = 0.115, crash = 105000, police = 40, quick = 65, slow = 180, engine = {88, 3, 0.13, 1.1}, pin = 1.25,
    second = 'patrol', first = 'patrol', chance = 1, need = true},
  reserve = {tier = 5, title = 'Federal convoy', weight = 0.25, every = 2400, bank = true, loot = {18000, 28000}, at = 10, heat = 10, load = 15, bags = 14, name = 'truck', head = 'truck', hit = 0.0095, most = 0.1, crash = 125000, police = 0, quick = 70, slow = 200, engine = {96, 3.2, 0.14, 1.3}, pin = 1.5,
    second = 'armor', first = 'armor', chance = 1, need = true},
}
M.TIERS = {'cash', 'guarded', 'convoy', 'heavy', 'reserve'}
M.TOUGH = {0.2, 0.35, 0.55, 0.75, 1} -- how full the armour stands on the card, by tier
M.SEEN = 180                       -- m: this near the player hears of it
M.APART = 300                      -- s after one the player has met until the next transport of any tier
-- head: how he drives. The armoured 4x4 has 3.5 t and 292 hp: it takes twice as much, and it pushes
M.GUARDS = {
  patrol = {hit = 0.03, most = 0.3, head = 'guard', engine = {170, 1.8, 0.2, 0}, name = 'guard'},
  armor = {hit = 0.014, most = 0.15, head = 'armor', engine = {165, 2.4, 0.2, 0.8}, name = 'armoured guard'},
}
M.GUARD_AWAY, M.GUARD_LOST = 260, 15 -- m, and s until a guard gives up the player
M.TRUCK_LOST, M.TRUCK_BACK = 110, 60 -- m from the truck: a guard who has lost it that far wants the player, until he is as near as this again
M.GUARD_NEAR, M.GUARD_FAR = 60, 110 -- m: this near we drive him ourselves, beyond the other one the traffic brings him back over the roads
M.PIN, M.PIN_WEAK = 6, 3.5         -- s it has to be held until the driver gives up, with all of its armour and with nothing left
M.HOLD = 16                        -- m: so close the player counts as holding it
M.FLIP = 1.5                       -- s on its side or its roof
M.ZONE, M.BACK = 5.2, 3.4          -- m: the circle where the money comes in, and how far behind the doors its middle is (when nobody can look: see cashview.lua)
M.SLOW = 8                         -- m/s: and not faster than this. Rolling round it is allowed, the police are on their way
M.PATIENCE = 45                    -- s until somebody else has taken the money, and three times what it takes to load it
M.WARN, M.AWAY, M.AWAY_FOR = 200, 380, 12 -- m: he is getting away, he is gone after this many s
M.HOT = 240                        -- s of flight until the engine gives in bit by bit
M.GAP = 27                         -- m between the cars of the convoy
M.QUIET, M.QUIET_FAR = 45, 600     -- s and m: nobody ever came after the player
M.SPEED, M.RUN = 0.9, 1.6          -- times the limit, in the traffic
M.ORDER = 0.05                     -- s between two orders for him
M.TEXT = 2.5                       -- s a line stays before the next one, if it is not urgent
M.HURT = 12000                     -- damage of the player's car with which a job is no clean one any more

local function dollars(n) return money(floor(n / 50 + 0.5) * 50) end
local function percent(part) return max(1, floor(part * 20 + 0.5) * 5) .. ' %' end -- in steps, the bar shows the rest
local function order(c, e, a, speed, wild)
  if not a or not a.key then return end
  a.pace = speed
  c:goTo(a, e.goal.x, e.goal.y, e.goal.z, {speed = speed, reckless = wild, urgent = wild, siren = wild and a ~= e.truck,
    done = function() if a == e.truck then e.arrived = true end end})
end

-- A place to drive to, on the other side of the player if there is one: then they come past him
local function aim(c, e, lo)
  local me, best, score = c.me, nil, -1e9
  for _ = 1, 4 do
    local x, y, z = c.t.spot({near = core.point(e.x, e.y), min = lo or 1800, max = 5000, where = 'road'})
    if x then
      local d, mx, my = far(e.x, e.y, x, y), me.x - e.x, me.y - e.y
      local s = ((x - e.x) * mx + (y - e.y) * my) / (max(1, d) * max(1, sqrt(mx * mx + my * my))) + d / 10000
      if s > score then best, score = {x = x, y = y, z = z}, s end
    end
  end
  e.goal = best or e.goal
  return best ~= nil
end

-- They keep their distance: who is too close drives a little slower, who falls back a little faster
local function formation(c, e)
  local t = e.truck
  if not t.near then return end
  for i, name in ipairs({'first', 'second'}) do
    local a = e[name]
    if a and a.near and a.key then
      local gap = (a.x - t.x) * t.dx + (a.y - t.y) * t.dy
      if i == 2 then gap = -gap end
      -- in front of it: slower when the gap has grown. Behind it: the other way round
      local wide, tight = gap > M.GAP + 18, gap < M.GAP - 10
      local pace = M.SPEED * ((wide and (i == 1 and 0.7 or 1.25)) or (tight and (i == 1 and 1.2 or 0.75)) or 1)
      if abs(pace - a.pace) > 0.05 then order(c, e, a, pace) end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Driving him ourselves
---------------------------------------------------------------------------------------------------

-- True when his car is ours and somebody sits in it. Without a road network or a car the traffic drives him, as well as it can
local function takeWheel(c, e, a, kind, engine, beacon)
  if not c.o.net or not c.o.pose or not c:hold(a) then return false end
  local trail = a.head and a.head.trail
  a.head = getaway.new(kind, {net = c.o.net, closest = c.o.closest, random = c.o.random, log = c.o.log})
  a.handled, a.pose, a.head.trail = true, a.pose or {}, trail
  c.o.send(a.id, string.format('extensions.load("beamforspeed_getaway") beamforspeed_getaway.start(%d,%.2f,%.2f,%.2f,%d)', engine[1], engine[2], engine[3], engine[4], beacon or 0))
  return true
end

local text = {}
local function list(t)
  local n = #t
  for i = 1, n do text[i] = string.format('%.2f', t[i]) end
  return table.concat(text, ',', 1, n)
end

local others = {}
local GUARDS = {'first', 'second'}
-- lead: the truck a guard looks after. hunt: there is no truck to look after any more, he only wants the player
local function steer(c, e, a, W, dt, health, lead, hunt)
  local t = c.o.pose(a.id, a.pose)
  if not t then return end
  t.grip = a.grip
  a.head.friend = not hunt and (a ~= e.truck and e.truck and e.truck.id or e.second and e.second.id) or nil
  local cmd = (hunt and getaway.hunt or getaway.drive)(a.head, t, W.me, others, health, dt, lead)
  c.o.send(a.id, string.format('if policecommand_driver and beamforspeed_getaway then beamforspeed_getaway.word() policecommand_driver.drive(%.2f,%.2f,%.2f,%.2f,%s,{%s},{%s},{},{%s},0) end',
    cmd.x, cmd.y, cmd.z or 0, cmd.speed, cmd.push == 2 and '2' or cmd.push and 'true' or 'false', list(cmd.cars), list(cmd.path), list(cmd.road)))
end

local function quick(c, e, W, dt)
  if e.phase == 'wait' then return end
  e.orderIn = (e.orderIn or 0) - dt
  if e.orderIn > 0 then return end
  local step = M.ORDER - max(-M.ORDER, e.orderIn)
  e.orderIn = M.ORDER
  local t, flees = e.truck, e.phase == 'flee'
  local first, second = e.first, e.second
  first, second = first and first.held and first.head and not first.halted and first or nil, second and second.held and second.head and not second.halted and second or nil
  if not first and not second and not flees then return end
  local n = 0
  for _, name in ipairs({'cars', 'cops'}) do
    for _, o in ipairs(W[name] or {}) do if o.x and (name == 'cars' or not o.key) then n = n + 1 others[n] = o end end
  end
  for i = 1, 3 do -- each other they see as well. Nobody else knows about these cars
    local a = i == 1 and t or i == 2 and first or i == 3 and second or nil
    if a and a.held and a.pose and a.pose.x then n = n + 1 others[n] = a.pose end
  end
  for i = #others, n + 1, -1 do others[i] = nil end
  local drives = flees and t and t.head and t.held
  if drives then steer(c, e, t, W, step, e.health) end
  local lead = drives and t.pose or nil
  for i = 1, 2 do
    local g = i == 1 and first or i == 2 and second or nil
    if g then
      local away = lead and g.pose and g.pose.x and lead.x and far(g.pose.x, g.pose.y, lead.x, lead.y) or 0
      g.alone = not lead or away > (g.alone and M.TRUCK_BACK or M.TRUCK_LOST)
      steer(c, e, g, W, step, g.armour, not g.alone and lead or nil, g.alone)
    end
  end
end

---------------------------------------------------------------------------------------------------
-- What it costs him
---------------------------------------------------------------------------------------------------

-- Who ran into whom? The driver swerving into the player costs him little, the player coming at him costs him all of it
local function share(c, a)
  local me = c.me
  local rx, ry = a.x - me.x, a.y - me.y
  local d = max(0.1, sqrt(rx * rx + ry * ry))
  local mine = ((c.mvx or me.vx or 0) * rx + (c.mvy or me.vy or 0) * ry) / d
  local his = -((a.wx or a.vx) * rx + (a.wy or a.vy) * ry) / d
  return mine >= his and 1 or 0.4
end

local function wear(c, e, a, health, R, name, dt)
  local loss = 0
  if a.hit and a.hit > 1.5 then
    loss = min(R.most, (a.hit - 1.5) * R.hit) * share(c, a)
  end
  if a.touch and a.head then loss = loss + 0.006 * dt end -- metal on metal
  local now = a.id and c.o.damage(a.id)
  if now then
    a.damage = a.damage or now
    local more = now - a.damage
    if more > 0 and R.crash then loss = loss + min(0.15, more / R.crash) * (a.quiet < 1 and 0.3 or 1) end -- walls, poles, other cars
    if a.hit or more > 1500 then c:log(string.format('Robbery: %s %s, damage +%d, %d %% left', name, a.hit and string.format('hit with %.1f m/s', a.hit) or 'crashed', floor(more), floor((health - loss) * 100)), true) end
    a.damage = now -- also when it was made new
  end
  local broken = a.broken or 0
  if broken % 10 > (a.brokenBefore or 0) then loss, a.brokenBefore = loss + 0.12 * (broken % 10 - (a.brokenBefore or 0)), broken % 10 end -- a wheel or a tyre
  if broken >= 10 then loss = 1 end
  return max(0, health - loss)
end

---------------------------------------------------------------------------------------------------
-- From one part to the next
---------------------------------------------------------------------------------------------------

-- A guard the event does not drive itself goes over to the traffic: that one knows the roads, turns round and brings him back to the player
local function byRoad(c, e, g)
  if g.held then
    if g.handled then c.o.send(g.id, looks.wake()) end
    g.key, g.held, g.id, g.handled = c.t.giveBack(g.id, g.kind or 'civil'), nil, nil, nil
  end
  if not g.key then return c:release(e, g) end
  g.askIn, g.backIn = 0, 3
end

local function takeGuard(c, e, g)
  local G = g.rule
  return takeWheel(c, e, g, G.head, G.engine, 2)
end

-- The police come, or are there already: every guard that is one of their patrol cars is a car of the chase from now on, from where he is.
-- Whoever they have no place for stays with us and goes on as before
local names = {}
local function police(c, e, heat, why)
  for i = #names, 1, -1 do names[i] = nil end
  for _, name in ipairs(GUARDS) do
    local g = e[name]
    if g and g.police and not g.halted and (g.held or g.near) and c:hold(g) then
      if g.handled then c.o.send(g.id, looks.wake()) g.handled = nil end
      g.asked = true
      names[#names + 1] = g.id
    end
  end
  c.o.wanted(heat, why, names)
  for _, name in ipairs(GUARDS) do
    local g = e[name]
    if g and g.asked then
      g.asked = nil
      local left = false
      for _, id in ipairs(names) do left = left or id == g.id end
      if not left then
        for i, a in ipairs(e.actors) do if a == g then table.remove(e.actors, i) break end end
        e[name] = nil
        c:log(string.format('Robbery: the guard joins the chase as a police car, %d m from the player', floor(g.dist)))
      elseif not takeGuard(c, e, g) then byRoad(c, e, g) end
    end
  end
  e.joinIn = 3 + 4 * (e.joins or 0) -- every try stops him for a moment
end

local wreck
-- One step of every guard after the alarm. As long as the truck runs he stays with it; then, or when he has lost it, he comes after the player
local function guards(c, e, dt)
  if c.chase.on and (e.joins or 0) < 3 then
    e.joinIn = (e.joinIn or 0) - dt
    if e.joinIn <= 0 and (e.first and e.first.police or e.second and e.second.police) then
      e.joins = (e.joins or 0) + 1
      police(c, e, c.chase.heat or 1, 'Robbery: the guards')
    end
  end
  local runs = e.phase == 'flee' and e.truck and e.truck.head
  for _, name in ipairs(GUARDS) do
    local g = e[name]
    if g then
      g.armour = wear(c, e, g, g.armour, g.rule, g.rule.name, dt)
      g.far = (g.dist > M.GUARD_AWAY or not g.near) and (g.far or 0) + dt or 0
      if g.armour <= 0 then wreck(c, e, g)
      elseif g.far > (g.key and 3 or 1) * M.GUARD_LOST then
        c:log('Robbery: a guard gives up, he has lost the player')
        c:driveOn(e, g)
      elseif g.held then
        local h = g.head
        local with = runs and not g.alone
        if not h or g.dist > (with and M.GUARD_AWAY or M.GUARD_FAR) then byRoad(c, e, g)
        elseif not with then
          g.astray = h.off and (g.astray or 0) + dt or 0
          if (h.stuck or 0) > 5 or g.astray > 4 then byRoad(c, e, g) end
        end
      elseif g.key then
        g.backIn, g.askIn = (g.backIn or 0) - dt, (g.askIn or 0) - dt
        if g.backIn <= 0 and g.near and g.real and g.dist < M.GUARD_NEAR and takeGuard(c, e, g) then g.askIn = 0
        elseif g.askIn <= 0 then
          g.askIn = 3
          if not g.turned then g.turned = true c:log('Robbery: a guard turns round and comes after the player') end
          c:goTo(g, c.me.x, c.me.y, c.me.z, {speed = 1.8, reckless = true, urgent = true, siren = true})
        end
      end
    end
  end
end

function wreck(c, e, g)
  c:halt(g, looks.beacon(0))
  c:log('Robbery: a guard is out, wrecked')
  c:driveOn(e, g)
  if not e.first and not e.second and e.phase == 'flee' then c:say('The guards are out. Now the ' .. M.RULES[e.kind].name, 'good') else c:say('A guard is out', 'good') end
end

local function alarm(c, e, R, why)
  if not c:engage(e) then
    c:finish(e, 'failed', 'Not now. Finish what you are doing first')
    return
  end
  e.alarmed, e.why = true, why
  e.health, e.got, e.sent, e.pin, e.flip, e.gone = 1, 0, 0, 0, 0, 0
  e.luck, e.hurt = c:rnd(), c.me.damage or 0
  local t = e.truck
  if t.hit then e.health = wear(c, e, t, 1, R, R.name, 0) end -- the first hit counts as well
  if not takeWheel(c, e, t, R.head, R.engine) then
    if far(t.x, t.y, e.goal.x, e.goal.y) < 1500 then aim(c, e, 1800) end
    order(c, e, t, M.RUN, true)
    c:log('Robbery: the traffic drives the ' .. R.name .. ', no car or no roads for our own driver')
  end
  for _, name in ipairs(GUARDS) do
    local g = e[name]
    if g then
      g.armour = 1
      if not (g.police and c.chase.on) and not takeGuard(c, e, g) then byRoad(c, e, g) end
    end
  end
  if R.at or c.chase.on then
    e.called = R.at ~= nil
    police(c, e, R.at or c.chase.heat or 1, 'Robbery: ' .. R.title:lower())
  end
  e.arrived = false
  c:say((R.at and 'Alarm! Every police car in the city is on its way. Ram the ' or 'Alarm! Ram the ') .. R.name .. ' until its armour is gone', 'bad', true)
  return 'flee'
end

-- how good the job was, 0 to 1: mostly how fast it went, then how the player's car looks
local function score(c, e, R)
  local quickly = max(0, min(1, (R.slow - e.fled) / (R.slow - R.quick)))
  local clean = max(0, 1 - max(0, (c.me.damage or 0) - e.hurt) / M.HURT)
  return 0.55 * quickly + 0.3 * clean + 0.15 * e.luck, quickly, clean
end

local function open(c, e, R, how)
  local t = e.truck
  e.why, e.fled = how, e.fled or e.phaseTime
  local good, quickly, clean = score(c, e, R)
  e.loot = floor((R.loot[1] + (R.loot[2] - R.loot[1]) * good) / 50 + 0.5) * 50
  c:halt(t, R.bank and looks.bankDoors() or nil)
  t.need = false
  c:say(string.format('%s Take the money: %s inside%s', how, dollars(e.loot), quickly > 0.8 and ', a fast job' or clean > 0.8 and ', a clean job' or ''), 'good', true)
  c.o.crime('robbery', c.me.x, c.me.y, c.me.z, {})
  police(c, e, R.heat, 'Robbery: ' .. R.title:lower())
  return 'collect'
end

-- The circle where the player has to stand: behind the doors, or beside the truck when there is a wall. It follows a truck that is pushed about
local function circle(c, e, t, dt)
  local z = e.zone
  e.zoneIn = (e.zoneIn or 0) - dt
  if z and (e.zoneIn > 0 or far(t.x, t.y, z.tx, z.ty) < 0.6) then return z end
  e.zoneIn = 0.5
  local x, y, h, r, bx, by, bz, side
  if c.o.cash then x, y, h, r, bx, by, bz, side = c.o.cash.place(t.id) end
  if not x then
    local half = (t.pose and t.pose.length or 6.5) / 2
    bx, by, bz = t.x - t.dx * half, t.y - t.dy * half, (t.z or 0) + 1
    x, y, h, r, side = bx - t.dx * M.BACK, by - t.dy * M.BACK, t.z or 0, M.ZONE, 'behind'
  end
  if not z or z.side ~= side then c:log('Robbery: the circle is ' .. side .. (side == 'all round' and '' or ' the truck')) end
  z = z or {}
  z.x, z.y, z.z, z.r, z.bx, z.by, z.bz, z.side, z.tx, z.ty = x, y, h, r, bx, by, bz, side, t.x, t.y
  e.zone = z
  return z
end
local WHERE = {behind = 'behind the ', right = 'beside the ', left = 'beside the ', front = 'in front of the ', ['all round'] = 'round the '}

-- One line at a time, and not a new one every moment
local function task(c, e, words, urgent)
  if e.words ~= words and (urgent or not e.words or c.time - e.wordsAt > M.TEXT) then e.words, e.wordsAt = words, c.time end
  return e.words
end

local ACTS = {swerves = 'He swerves into you! Brake or push back', squeezes = 'He pushes you off the road! Brake', brakes = 'He brakes! Watch out', rams = 'He rams you! Get out of his way',
  ['waits for you'] = 'He wants you beside him. Stay behind and ram', ['backs off'] = 'He tries to get free. Block him', ['pushes free'] = 'He tries to get free. Block him'}

local function make(id)
  local R = M.RULES[id]
  local title = R.title
  -- the card at the side of the display: what is in it, how hard it is to open, who drives with it, what it costs
  local card = {name = title, tier = R.tier, tiers = #M.TIERS, reward = {lo = R.loot[1], hi = R.loot[2]}, armour = M.TOUGH[R.tier], heat = R.at or R.more or R.heat, how = 'Ram it until its armour is gone'}
  return {id = id, title = title, every = R.every, moves = true, life = 420, near = 180, forget = 2400, robbery = true,
    chaseOk = true, jumpOk = true, carOk = true, place = {where = 'road', straight = true}, quick = quick,
    bustedText = 'Busted. The money is gone',
    info = {flee = 'You are robbing a money transport. Ram it until its armour is gone or box it in, before the police arrive.', dying = 'The armour is gone. Stay close until it stops, then take the money.',
      collect = 'Stand in the circle until the money is in your car. The longer you stay, the more you get.', carry = 'The money is in your car. It is yours once the police have lost you.'},
    weight = function(c)
      for _, other in ipairs(M.TIERS) do if c.lastAt[other] and c.time - c.lastAt[other] < M.APART then return 0 end end
      return R.weight * (c.stock.bank and 1 or 1.4) -- without the big truck there are only the small ones
    end,
    can = function(c)
      for _, e in ipairs(c.events) do if e.rule.robbery then return false end end
      if R.bank and (not c.stock.bank or c:uses('bank')) then return false end
      return R.second ~= 'armor' or c.stock.armor ~= nil and not c:uses('armor') and not c:uses('armor2')
    end,
    finish = function(c) if c.o.cash then c.o.cash.off() end end,
    start = function(c, e, spot)
      if not aim(c, e) then return false end
      -- the truck first: without it there is no convoy. Then the guard behind it, and the one in front
      if not c:cast(e, 'truck', {id = R.bank and c.stock.bank or nil, stock = R.bank and 'bank' or nil, model = not R.bank and 'lansdale_facelift_security' or nil, x = e.x, y = e.y, z = e.z, dx = e.dx, dy = e.dy, look = {}}) then return false end
      for i, name in ipairs({'second', 'first'}) do
        local who = R[name]
        if who and (i == 1 or c:rnd() < (R.chance or 0)) then
          local m = i == 2 and M.GAP or -M.GAP
          local x, y, a = e.x + e.dx * m, e.y + e.dy * m, nil
          local stock = who == 'armor' and (i == 1 and 'armor' or 'armor2')
          if stock and c.stock[stock] then a = c:cast(e, name, {id = c.stock[stock], stock = stock, x = x, y = y, z = e.z, dx = e.dx, dy = e.dy, look = {beacon = true}})
          elseif not stock or i == 2 then -- there was only memory for one armoured car: a patrol car in front
            who = 'patrol'
            a = c:cast(e, name, {model = 'patrol', kind = 'patrol', x = x, y = y, z = e.z, dx = e.dx, dy = e.dy, look = {beacon = true}})
          end
          if a then a.need, a.off, a.police, a.rule = false, true, who == 'patrol', M.GUARDS[who] c:tell(a, looks.beacon(1))
          elseif R.need and i == 1 then return false end
        end
      end
      e.truck.off = true
      order(c, e, e.truck, M.SPEED)
      order(c, e, e.first, M.SPEED)
      order(c, e, e.second, M.SPEED)
      e.tries, e.stood = 0, 0
    end,
    phases = {
      wait = function(c, e, dt)
        local t = e.truck
        if e.arrived then return c:finish(e, 'gone') end -- the money is in the bank
        for _, name in ipairs({'first', 'second'}) do
          if e[name] and e[name].hit and e[name].hit > 2.5 then return alarm(c, e, R, 'the player hit the escort') end
        end
        if t.hit and t.hit > 2 then
          return alarm(c, e, R, string.format('the player hit it with %.1f m/s', t.hit))
        end
        if t.near then
          local front = (c.me.x - t.x) * t.dx + (c.me.y - t.y) * t.dy
          if t.speed < 1 then
            e.stood = e.stood + dt
            -- somebody parks across the road in front of it: that is a robbery too
            -- (not when he only waits at the same red light, with his back to it)
            local same = c.me.dx * t.dx + c.me.dy * t.dy
            if t.dist < 14 and front > 2 and same < 0.75 and c.me.speed < 2 and e.stood > 3 then return alarm(c, e, R, 'the player blocks the road') end
            if e.stood > 25 and t.dist > 25 then -- stuck, and nobody did it
              e.stood, e.tries = 0, e.tries + 1
              if e.tries > 3 then return c:finish(e, 'gone') end
              if e.tries > 1 then aim(c, e) end
              for _, a in ipairs(e.actors) do order(c, e, a, M.SPEED) end
            end
          else e.stood = 0 end
          e.formIn = (e.formIn or 0) - dt
          if e.formIn <= 0 then e.formIn = 2 formation(c, e) end
          if t.dist < M.SEEN and c:free() then
            c:offer(e, nil, nil, title)
            local n = (e.first and 1 or 0) + (e.second and 1 or 0)
            local kind = R.second == 'armor' and 'armoured 4x4' or 'patrol car'
            card.guards = n > 0 and string.format('%d %s%s', n, kind, n > 1 and 's' or '') or nil
            card.near = max(0, min(1, (M.SEEN - t.dist) / (M.SEEN - 40)))
            c.sign = card
            if not e.told then e.told = true c:say('A transport full of money is ahead of you. You can ram it open and take the money', nil, nil, {kind = 'event', title = title}) end
          end
        end
      end,

      flee = function(c, e, dt)
        local t, me = e.truck, c.me
        if e.arrived then -- (only when the traffic drives him) with somebody behind him he does not stop there
          e.arrived = false
          if t.dist > M.WARN or not aim(c, e, 900) then return c:finish(e, 'failed', 'The ' .. R.name .. ' is safe behind a gate') end
          order(c, e, t, M.RUN, true)
        end
        e.fled = e.phaseTime
        guards(c, e, dt)
        e.health = wear(c, e, t, e.health, R, R.name, dt)
        if e.phaseTime > M.HOT then -- nobody gets away from somebody who sits on his bumper for four minutes, and nobody follows for ever either
          if not e.hot then e.hot = true c:log('Robbery: the engine overheats') c:say('It has run too long and is getting weaker. Stay on it', 'good') end
          e.health = max(0, e.health - dt / 80)
        end
        local slow = t.speed < 1.8
        if e.health <= 0 then
          if t.head then c.o.send(t.id, 'if beamforspeed_getaway then beamforspeed_getaway.die() end') else c:halt(t) end
          e.why = 'the armour is used up'
          c:say('Its armour is gone! Stay with the ' .. R.name .. ' until it stops', 'good', true)
          return 'dying'
        end
        if t.head then -- it gets weaker
          local pull = e.health < 0.35 and 0.55 or 1
          if pull ~= (t.pull or 1) then
            t.pull = pull
            c.o.send(t.id, string.format('if beamforspeed_getaway then beamforspeed_getaway.tune(%d,%.2f,%.2f,0) end', floor(R.engine[1] * pull), R.engine[2], R.engine[3]))
            c:say('Its armour is almost gone. A few more hits', 'good')
          end
          if t.head.word ~= t.lastWord then
            t.lastWord = t.head.word
            if t.head.word == 'rams' or t.head.word == 'swerves' and c:rnd() < 0.35 then c.o.send(t.id, 'if beamforspeed_getaway then beamforspeed_getaway.honk() end') end
          end
        end
        -- held somewhere: he tries everything first, then he gives up
        local need = M.PIN_WEAK + (M.PIN - M.PIN_WEAK) * e.health * (R.pin or 1)
        if t.near and slow and t.dist < M.HOLD then e.pin = e.pin + dt
        elseif t.speed > 5 or t.dist > 40 then e.pin = 0
        else e.pin = max(0, e.pin - dt * 0.4) end
        if e.pin >= need then return open(c, e, R, 'The driver gives up!') end
        e.flip = (t.up or 1) < 0.45 and e.flip + dt or 0
        if e.flip >= M.FLIP then return open(c, e, R, 'It lies on its side!') end
        if t.near and t.dist < M.AWAY then e.gone = 0 else e.gone = e.gone + dt end
        if e.gone > M.AWAY_FOR then return c:finish(e, 'failed', 'The ' .. R.name .. ' got away') end

        -- they have called the police: whoever is quick is done before they come
        local left = R.police - e.phaseTime
        if left <= 0 and not e.called then
          e.called = true
          if not c.chase.on then police(c, e, max(2, R.heat - 1), 'Robbery: ' .. R.title:lower()) end
          c:say('The police are here. Finish it', 'bad')
        end
        local clock = left > 0 and not c.chase.on and left or nil
        local act = t.head and t.dist < 40 and ACTS[t.head.word]
        local words, tone = nil, nil
        if t.dist > M.WARN then words, tone = task(c, e, 'away', true), 'bad'
        elseif e.pin > 0.8 then words = task(c, e, 'hold', true)
        elseif act then words, tone = task(c, e, act, true), 'bad'
        elseif t.dist > 60 then words = task(c, e, 'catch')
        else words = task(c, e, 'ram') end
        local m = floor(t.dist / 10 + 0.5) * 10
        local line = words == 'away' and 'He is getting away: ' .. m .. ' m' or words == 'hold' and 'Hold it there: ' .. max(1, math.ceil(need - e.pin)) .. ' s'
          or words == 'catch' and 'Catch up: ' .. m .. ' m' or words == 'ram' and string.format('Ram it. Armour left: %s', percent(e.health)) or words
        c:show(e, line, e.health, clock, tone, t.x, t.y)
        c.view.partName = 'Armour'
      end,

      dying = function(c, e, dt)
        local t = e.truck
        if t.speed < 1 or e.phaseTime > 14 or not t.near then return open(c, e, R, R.bank and 'The back doors are open!' or 'It is broken open!') end
        guards(c, e, dt)
        c:show(e, 'Its armour is gone. Stay with it until it stops', 0, nil, 'good', t.x, t.y)
      end,

      collect = function(c, e, dt)
        local t, me = e.truck, c.me
        guards(c, e, dt)
        if c.chase.caught then return c:finish(e, 'failed', 'Busted. The money is gone') end
        if not t then -- somebody has taken it off the map
          if e.got < 50 then return c:finish(e, 'failed', 'The money is gone') end
          e.rx, e.ry = me.x, me.y
          if c.o.cash then c.o.cash.off() end
          return 'carry'
        end
        local z = circle(c, e, t, dt)
        local close = far(me.x, me.y, z.x, z.y) < z.r and abs((me.z or z.z) - z.z) < 4 and me.speed < M.SLOW
        if c.o.cash then c.o.cash.zone(z.x, z.y, z.z, z.r, close) end
        if close then
          e.got = min(e.loot, e.got + e.loot * dt / R.load)
          if e.sent < R.bags and e.got / e.loot * R.bags > e.sent then -- one bag for every slice of the money
            e.sent = e.sent + 1
            if c.o.cash then c.o.cash.bag(z.bx, z.by, z.bz) end
          end
        end
        local full = e.got >= e.loot
        if t.dist > 60 then e.away = (e.away or 0) + dt else e.away = 0 end
        if full or t.lost or e.phaseTime > M.PATIENCE + 3 * R.load or (e.away or 0) > 4 then
          if e.got < 50 then return c:finish(e, 'failed', 'You left the money behind') end
          e.rx, e.ry = me.x, me.y
          e.why = full and 'all of it' or 'a part of it'
          t.off = nil -- it stays where it is until the player is far away
          c:release(e, t)
          if c.o.cash then c.o.cash.off() end
          if R.more then police(c, e, R.more, 'Robbery: ' .. R.title:lower()) end
          c:say((full and 'You have it all: ' or 'You have ') .. dollars(e.got) .. '. Now lose the police', 'good', true)
          return 'carry'
        end
        c:show(e, close and 'Loading: ' .. dollars(e.got) .. ' of ' .. dollars(e.loot) or 'Stay in the circle ' .. WHERE[z.side] .. R.name, e.got / e.loot, M.PATIENCE + 3 * R.load - e.phaseTime, close and 'good' or nil, z.x, z.y)
      end,

      carry = function(c, e, dt)
        local me = c.me
        e.x, e.y = me.x, me.y
        guards(c, e, dt)
        local function paid(words)
          c:earn(e, e.got, title)
          return c:finish(e, 'done', words .. dollars(e.got))
        end
        if c.chase.on then
          e.chased, e.calm = true, 0
          if c.chase.caught then return c:finish(e, 'failed', 'Busted. The money is gone') end
        elseif e.chased then
          -- a moment, so that a chase that ended in handcuffs can say so first (busted)
          e.calm = (e.calm or 0) + dt
          if e.calm > 1 then return paid('The money is yours: ') end
        elseif e.phaseTime > M.QUIET and far(me.x, me.y, e.rx, e.ry) > M.QUIET_FAR then return paid('Nobody came after you. The money is yours: ')
        elseif e.phaseTime > 240 then return paid('The money is yours: ') end
        c:show(e, 'Lose the police with ' .. dollars(e.got), nil, nil, 'bad', false) -- no place to go to, so no mark
      end},
  }
end

M.LIST = {}
for i, id in ipairs(M.TIERS) do M[id] = make(id) M.LIST[i] = M[id] end

M.takeWheel, M.steer = takeWheel, steer -- also for others who do not want to be stopped: the drunk driver of eventkinds.lua

return M
