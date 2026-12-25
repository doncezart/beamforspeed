-- What happened in one chase, and the records of a lifetime.
-- Plain tables only and no game calls, so it can be tested outside BeamNG. Units: metres, seconds, m/s, dollars.
--   s = stats.new({mph = false})            when the chase starts
--   stats.update(s, W, dt)                  every frame of it
--   stats.offence(s, o)                     what law.update returns
--   stats.reward(s, e)                      what rewards.update returns
--   stats.hit(s, {kind = 'cop'|'civil'|'thing', id, damage})   damage = the new damage of this hit, in the game's numbers
--   stats.see(s, kind, id, damage)          or simply what a car says its damage is, as often as you like: the first word is the start
--   stats.event(s, 'roadblock', amount)     anything else that can be counted, see M.EVENTS
--   stats.result(s, how, o), stats.total(save, s, how)

local M = {}

local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')

local sqrt, min, max, floor, format = math.sqrt, math.min, math.max, math.floor, string.format

-- a whole car in dollars. Police cars cost more, with all that is in them
M.PRICE = {cop = 52000, racer = 38000, civil = 19000}
M.WRECK = 12000                        -- damage from which a car is worth nothing
M.THING, M.THING_MOST = 0.6, 4000      -- fences, lamps: dollars per point of damage, and the most for one of them

-- what event() can be told of besides roadblock, spikes, near, jump, drift, disabled (amount = id of the car) and money
M.EVENTS = {spiked = 'Spikes hit', power = 'Powers used', hooked = 'Grapplers torn off', pit = 'PITs survived', helicopter = 'Helicopters shaken off', swap = 'Cars changed'}

local LAWS = {speeding = 'Speeding', redlight = 'Red lights', wrongside = 'Wrong side', reckless = 'Reckless driving', racing = 'Street racing', evading = 'Did not stop',
  hitcar = 'Cars hit', hitrun = 'Hit and run', hitcop = 'Police cars hit', property = 'Damaged property', theft = 'Stolen cars', robbery = 'Robbery', revving = 'Revving at police', known = 'Known car'}

function M.new(o)
  return {mph = o and o.mph or false, time = 0, distance = 0, top = 0, heat = 0, laws = {}, lawCount = 0, fines = 0, lawFine = {}, vehicles = {}, things = 0, thingCount = 0,
    events = {}, best = {}, money = 0, rewards = 0, cops = {}, copCount = 0, copsMost = 0, civils = {}, civilCount = 0, disabled = 0, out = {}, unseen = 0, hidden = 0}
end

---------------------------------------------------------------------------------------------------
-- Damage
---------------------------------------------------------------------------------------------------

-- damage in the game's numbers -> dollars. 300 is a scratch, 12,000 a write-off
function M.dollars(kind, damage)
  if not (damage and damage > 0) then return 0 end
  return (M.PRICE[kind] or M.PRICE.civil) * min(1, damage / M.WRECK) ^ 0.9
end

local function car(s, kind, id)
  local v = s.vehicles[id]
  if not v then v = {kind = kind, hits = 0, seen = 0} s.vehicles[id] = v end
  return v
end

local function civil(s, id)
  if id ~= nil then
    if s.civils[id] then return end
    s.civils[id] = true
  end
  s.civilCount = s.civilCount + 1
end

function M.see(s, kind, id, damage)
  if not (id and damage) then return end
  local v = car(s, kind, id)
  if not v.last then v.last = damage end
  if damage > v.last then v.seen = v.seen + damage - v.last end
  v.last = damage -- less than before: repaired, or another car in the same body. That is the new start
end

function M.hit(s, h)
  local damage = max(0, h.damage or 0)
  if h.kind == 'thing' then
    s.things, s.thingCount = s.things + min(M.THING_MOST, damage * M.THING), s.thingCount + 1
    return
  end
  local kind = h.kind or 'civil'
  local v = car(s, kind, h.id or kind)
  v.hits = v.hits + damage
  if kind ~= 'cop' then civil(s, h.id) end
end

function M.damage(s) -- dollars: police, traffic, things
  local cop, other = 0, 0
  for _, v in pairs(s.vehicles) do
    local d = M.dollars(v.kind, max(v.hits, v.seen)) -- both may tell of the same hit
    if v.kind == 'cop' then cop = cop + d else other = other + d end
  end
  local function round(x) return floor(x / 10 + 0.5) * 10 end
  return round(cop), round(other), round(s.things)
end

---------------------------------------------------------------------------------------------------
-- What happens
---------------------------------------------------------------------------------------------------

function M.offence(s, o)
  local kind = o.kind
  local fine, before = o.fine or 0, s.lawFine[kind] or 0
  if o.same then -- the same one again, worse or only now seen
    if s.laws[kind] then
      s.fines, s.lawFine[kind] = s.fines + max(0, fine - before), max(fine, before)
      return
    end
  end
  s.laws[kind], s.lawCount = (s.laws[kind] or 0) + 1, s.lawCount + 1
  s.fines, s.lawFine[kind] = s.fines + fine, fine
  if kind == 'hitcar' then civil(s, o.id or o.key) end
end

function M.event(s, what, amount)
  if what == 'money' then s.money = s.money + (amount or 0) return end
  if what == 'disabled' then
    if amount ~= nil then
      if s.out[amount] then return end
      s.out[amount] = 'told'
    end
    s.disabled = s.disabled + 1
    return
  end
  s.events[what] = (s.events[what] or 0) + 1
  if type(amount) == 'number' and amount > (s.best[what] or 0) then s.best[what] = amount end
end

function M.reward(s, e)
  s.money, s.rewards = s.money + (e.money or 0), s.rewards + 1
  local kind = e.kind
  if kind == 'cop' or kind == 'needle' then kind = 'near' end
  if kind == 'near' then M.event(s, 'near') -- the smallest gap is no record worth keeping
  elseif kind == 'air' then if (e.amount or 0) > (s.best.air or 0) then s.best.air = e.amount end
  elseif kind == 'jump' or kind == 'drift' then M.event(s, kind, e.amount) end
end

function M.update(s, W, dt)
  local me, chase = W.me, W.chase
  if not me or not (dt > 0) or (chase and chase.on == false) then return end
  s.time = s.time + dt
  local v = me.speed or 0
  if s.x and s.id == me.id then
    local d = sqrt((me.x - s.x) ^ 2 + (me.y - s.y) ^ 2)
    if d <= max(v, s.v, 5) * dt * 1.5 + 4 then
      s.distance = s.distance + d
      local slow = min(v, s.v) -- one wild number after a reset is no top speed
      if slow > s.top and slow < 200 and d > slow * dt * 0.3 then s.top = slow end
    end
  end
  s.x, s.y, s.v, s.id = me.x, me.y, v, me.id
  if chase then
    s.heat = max(s.heat, chase.heat or 0)
    if (chase.unseen or 0) > 0 then s.hidden = s.hidden + dt end
    s.unseen = max(s.unseen, chase.unseen or 0)
  end
  local cops, n = W.cops, 0
  if cops then for i = 1, #cops do
    local c = cops[i]
    if c.damage then M.see(s, 'cop', c.id, c.damage) end
    if not c.patrol and not c.out then
      n = n + 1
      if not s.cops[c.id] then s.cops[c.id], s.copCount = true, s.copCount + 1 end
    end
    if c.out then
      if s.out[c.id] == nil and s.cops[c.id] then s.disabled = s.disabled + 1 end -- it was driving in this chase
      s.out[c.id] = 'seen'
    elseif s.out[c.id] == 'seen' then s.out[c.id] = nil end -- repaired, or a new crew in the same car
  end end
  s.copsMost = max(s.copsMost, n)
  local cars = W.cars
  if cars then for i = 1, #cars do
    local c = cars[i]
    if c.damage and c.id and c.kind ~= 'patrol' then M.see(s, c.kind == 'racer' and 'racer' or 'civil', c.id, c.damage) end
  end end
end

---------------------------------------------------------------------------------------------------
-- Words and numbers
---------------------------------------------------------------------------------------------------

local function commas(v)
  local t = format('%d', floor(v + 0.5))
  local n
  repeat t, n = t:gsub('^(-?%d+)(%d%d%d)', '%1,%2') until n == 0
  return t
end
local function dollars(v) return wallet.text(v) end
local function clock(v) v = floor(v) return v >= 3600 and format('%d:%02d:%02d', floor(v / 3600), floor(v / 60) % 60, v % 60) or format('%d:%02d', floor(v / 60), v % 60) end
local function speed(s, v) return format('%d %s', floor(v * (s.mph and 2.23694 or 3.6) + 0.5), s.mph and 'mph' or 'km/h') end
local function long(s, v) return format('%.1f %s', v / (s.mph and 1609.34 or 1000), s.mph and 'mi' or 'km') end
local function short(s, v) return format('%d %s', floor(v * (s.mph and 3.28084 or 1) + 0.5), s.mph and 'ft' or 'm') end
local function times(_, v) return commas(v) end

-- key, name, how it is written, what a normal chase brings (decides the order), least that can be a record
local LINES = {
  {'time', 'Time', function(_, v) return clock(v) end, 240, 60},
  {'distance', 'Distance', long, 7000, 1000},
  {'top', 'Top speed', speed, 50, 20},
  {'heat', 'Highest heat', times, 5, 2},
  {'police', 'Damage to police', function(_, v) return dollars(v) end, 60000, 5000},
  {'traffic', 'Damage to traffic', function(_, v) return dollars(v) end, 25000, 5000},
  {'disabled', 'Police cars disabled', times, 3, 1},
  {'laws', 'Laws broken', times, 14, 5},
  {'fines', 'Fines due', function(_, v) return dollars(v) end, 3000, 1000},
  {'near', 'Near misses', times, 8, 3},
  {'jump', 'Longest jump', short, 40, 30},
  {'air', 'Longest air time', function(_, v) return format('%.1f s', v) end, 1.6, 0.8},
  {'drift', 'Longest drift', short, 110, 30},
  {'roadblock', 'Roadblocks passed', times, 2, 1},
  {'spikes', 'Spikes dodged', times, 2, 1},
  {'money', 'Money from driving', function(_, v) return dollars(v) end, 200, 50},
}

local function nameOf(l) return l[1] == 'money' and wallet.points and 'Points from driving' or l[2] end

local function numbers(s)
  local police, traffic, things = M.damage(s)
  local e, b = s.events, s.best
  return {time = s.time, distance = s.distance, top = s.top, heat = s.heat, police = police, traffic = traffic, things = things, disabled = s.disabled, laws = s.lawCount,
    fines = s.fines, near = e.near or 0, jump = b.jump or 0, air = b.air or 0, drift = b.drift or 0, roadblock = e.roadblock or 0, spikes = e.spikes or 0, money = s.money}
end
M.numbers = numbers

local function good(v) return type(v) == 'number' and v == v and v >= 0 and v < 1e12 and v or 0 end

local function records(save, now) -- which of these numbers beat the lifetime record. The first chase of a life has nothing to beat
  local best, list = type(save) == 'table' and type(save.best) == 'table' and save.best or nil, {}
  if best and good(save.chases) > 0 then
    for _, l in ipairs(LINES) do if now[l[1]] >= l[5] and now[l[1]] > good(best[l[1]]) * 1.0001 then list[l[1]] = true end end
  end
  return list
end

local TITLE = {escaped = 'YOU GOT AWAY', busted = 'BUSTED', fined = 'FINED', race = 'RACE OVER'}

-- Ready for the result page: {how, title, money, rows, groups, best}. o: {save = lifetime table, money = what the player gets or loses in all}, all optional.
-- rows and best start with what stands out most
function M.result(s, how, o)
  local now = numbers(s)
  local new = s.records or records(o and o.save, now)
  local order = {}
  for i, l in ipairs(LINES) do
    local v = now[l[1]]
    if v > 0 then order[#order + 1] = {name = nameOf(l), value = l[3](s, v), note = new[l[1]] and 'New record' or nil, key = l[1], score = min(3, v / l[4]) + (new[l[1]] and 1.5 or 0), i = i} end
  end
  table.sort(order, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.i < b.i end)
  local rows, best, at = {}, {}, {}
  for i, r in ipairs(order) do
    at[r.key] = r
    if i <= 8 then rows[i] = {name = r.name, value = r.value, note = r.note} end
    if i <= 3 then best[i] = {name = r.name, value = r.value, note = r.note} end
  end
  local groups = {}
  local function group(name, list) if #list > 0 then groups[#groups + 1] = {name = name, rows = list} end end
  local function pick(...)
    local list = {}
    for _, key in ipairs({...}) do local r = at[key] if r then list[#list + 1] = {name = r.name, value = r.value, note = r.note} end end
    return list
  end
  local drive = pick('time', 'distance', 'top')
  if s.time > 5 and s.distance > 0 then drive[#drive + 1] = {name = 'Average speed', value = speed(s, s.distance / s.time)} end
  group('Driving', drive)
  local laws = {}
  for kind, n in pairs(s.laws) do laws[#laws + 1] = {name = LAWS[kind] or 'Other', value = commas(n), n = n} end
  table.sort(laws, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
  for _, l in ipairs(laws) do l.n = nil end
  if at.fines then laws[#laws + 1] = {name = 'Fines due', value = at.fines.value, note = at.fines.note} end
  group('Laws broken', laws)
  local police = pick('heat')
  if s.copCount > 0 then police[#police + 1] = {name = 'Police cars met', value = commas(s.copCount), note = s.copsMost > 1 and s.copsMost .. ' at once' or nil} end
  for _, r in ipairs(pick('disabled', 'police', 'roadblock', 'spikes')) do police[#police + 1] = r end
  for _, what in ipairs({'spiked', 'pit', 'hooked', 'power', 'helicopter', 'swap'}) do
    if s.events[what] then police[#police + 1] = {name = M.EVENTS[what], value = commas(s.events[what])} end
  end
  group('Police', police)
  local traffic = pick('traffic')
  if s.civilCount > 0 then traffic[#traffic + 1] = {name = 'Drivers hit', value = commas(s.civilCount)} end
  if now.things > 0 then traffic[#traffic + 1] = {name = 'Other damage', value = dollars(now.things)} end
  group('Traffic', traffic)
  group('Style', pick('near', 'drift', 'jump', 'air', 'money'))
  return {how = how, title = TITLE[how] or 'CHASE OVER', unit = wallet.unit(), money = o and o.money or nil, rows = rows, groups = groups, best = best}
end

---------------------------------------------------------------------------------------------------
-- A lifetime
---------------------------------------------------------------------------------------------------

local SUMS = {'time', 'distance', 'police', 'traffic', 'things', 'disabled', 'laws', 'fines', 'near', 'roadblock', 'spikes', 'money'}

-- save: the lifetime table (nil or damaged: a new one). Adds this chase once and returns the table, and the names of the broken records.
-- Only text keys and numbers in it, so it can be saved as JSON
function M.total(save, s, how)
  save = type(save) == 'table' and save or {}
  local now = numbers(s)
  local new = s.records or records(save, now)
  if not s.records then
    s.records = new
    if type(save.best) ~= 'table' then save.best = {} end
    if type(save.sum) ~= 'table' then save.sum = {} end
    if type(save.laws) ~= 'table' then save.laws = {} end
    save.chases = good(save.chases) + 1
    if how then save[how] = good(save[how]) + 1 end
    for _, l in ipairs(LINES) do save.best[l[1]] = max(good(save.best[l[1]]), floor(now[l[1]] * 100 + 0.5) / 100) end
    for _, k in ipairs(SUMS) do save.sum[k] = floor((good(save.sum[k]) + now[k]) * 100 + 0.5) / 100 end
    for k, n in pairs(s.laws) do save.laws[k] = good(save.laws[k]) + n end
  end
  local names = {}
  for _, l in ipairs(LINES) do if new[l[1]] then names[#names + 1] = nameOf(l) end end
  return save, names
end

return M
