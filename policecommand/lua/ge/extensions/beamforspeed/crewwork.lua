-- What the crew (lib/crew.lua) does in the game when it is called, the rows on the phone, and the page to choose who comes along (deck.lua).
-- main.lua gives start() what is needed:
--   o.purse(), o.say(text, tone), o.pay(amount), o.watch() -> {on, heat, unseen, caught}, o.me() -> {id, x, y, z, dx, dy, speed}, o.spot(near, far) -> x, y, z of a place
--   beside the road ahead, o.guide(x, y, z, name), o.mend() all parts new and the bottle full, o.nextCar() -> id in the garage or nil, o.swap(id), o.cool(points) car heat,
--   o.heat() -> points of the car, o.cars() -> how many he owns, o.jam(s)

local M = {}

local rules = require('/lua/ge/extensions/beamforspeed/lib/crew')
local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')
local FAR = 1500                 -- m the lookout sees
local REACH, STILL = 9, 1.5      -- m to the mechanic's corner, m/s
local WAITS = 240                -- s the mechanic waits

local o, crew, S = nil, nil, {}
local marks, pool = {}, {}

local function police() return policecommand_boxTest end
local function free() local p = o.purse() return p and p.free or false end
local function have()
  local p = o.purse()
  local s = p and p.stats or {}
  return {free = p and p.free, escaped = s.escaped, busted = s.busted, bestHeat = s.bestHeat, cars = o.cars()}
end
local function now()
  local p, w = o.purse(), o.watch()
  return {free = p and p.free, money = p and p.money, chase = w.on, heat = w.heat}
end

function M.start(options)
  o, S = options, {}
  local p = o.purse()
  if not p then return end
  p.crew = p.crew or {}
  crew = rules.new(p.crew)
  if p.free and not crew.saved.with[1] then crew.saved.with = {'lookout', 'mechanic', 'hacker', 'decoy'} end
end
function M.stop() o, crew, S, marks = nil, nil, {}, {} end

local DO = {}
function DO.lookout(power) S.look = power return true, 'Lookout. I have eyes on the road ahead', 'good' end
function DO.hacker(power) o.jam(power) S.jam = power return true, string.format('Hacker. The police radio is dead for %d s', power), 'good' end
function DO.decoy(power)
  if not police().decoy then return false end
  local me = o.me()
  local x, y, z = o.spot(700, 1400, true) -- where they think he is
  police().decoy(power, x or me.x - me.dx * 900, y or me.y - me.dy * 900, z or me.z)
  return true, 'Decoy. Half of them are mine now', 'good'
end
function DO.insider(power)
  if not police().cool then return false end
  police().cool(power, 60 + 15 * rules.level(crew, 'insider'))
  return true, string.format('Insider. Heat down by %d, and no roadblocks for a while', power), 'good'
end
function DO.mechanic(power)
  local x, y, z = o.spot(350, 900)
  if not x then return false, 'No place for him on this road' end
  S.van = {x = x, y = y, z = z, left = WAITS, work = power, done = 0}
  o.guide(x, y, z, 'Mechanic')
  return true, 'Mechanic. I wait for you up the road', 'info'
end
function DO.plates(power)
  if o.heat() < 5 then return false, 'Nobody knows this car' end
  if math.abs(o.me().speed) > STILL then return false, 'Stand still for him' end
  o.cool(power)
  return true, 'New plates. Your car has cooled down', 'good'
end
function DO.driver(power)
  local id, w = o.nextCar(), o.watch()
  if not id then return false, 'No other car in your garage' end
  if math.abs(o.me().speed) > STILL then return false, 'Stand still for him' end
  if w.on and (w.unseen or 0) < power then return false, 'They still see you' end
  if not o.swap(id) then return false, 'He cannot get to you now' end
  return true
end

-- from the phone. Returns true when he comes
function M.call(id)
  if not crew then return end
  local ok, why = rules.can(crew, id, now())
  if not ok then o.say(why, 'info') return false end
  local price = rules.price(crew, id)
  local done, text, tone = DO[id](rules.power(crew, id))
  if not done then o.say(text or 'He does not answer', 'info') return false end
  if price > 0 then o.pay(price) end
  if text then o.say(text, tone) end
  if rules.called(crew, id) and not free() then S.later = {3, rules.get(id).name .. ' trusts you more. ' .. rules.get(id).better} end
  return true
end

-- Busted, fine = dollars. Returns how much of it is given back, and what part of the car's heat stays
function M.busted(fine)
  if not crew or not rules.along(crew, 'lawyer') or rules.rests(crew, 'lawyer') > 0 then return end
  local pay = rules.price(crew, 'lawyer')
  local back = math.floor(fine * (1 - rules.power(crew, 'lawyer'))) - pay
  rules.called(crew, 'lawyer')
  return math.max(0, back), 0.4
end

function M.update(dt)
  if not crew then return end
  rules.update(crew, dt)
  if S.look then S.look = S.look - dt if S.look <= 0 then S.look = nil o.say('The lookout is gone', 'info') end end
  if S.later then S.later[1] = S.later[1] - dt if S.later[1] <= 0 then o.say(S.later[2], 'good') S.later = nil end end
  local v = S.van
  if v then
    local me = o.me()
    v.left = v.left - dt
    local near = me.id and (me.x - v.x) ^ 2 + (me.y - v.y) ^ 2 < REACH * REACH
    v.near = near
    if near and math.abs(me.speed) < STILL then
      v.done = v.done + dt
      if v.done >= v.work then S.van = nil o.mend() o.guide(nil) o.say('Go. She is as good as new', 'good') end
    elseif v.done > 0 then v.done = math.max(0, v.done - dt * 2) end
    if S.van and v.left <= 0 then S.van = nil o.guide(nil) o.say('The mechanic had to leave', 'info') end
  end
end

-- what is written at the bottom while he works: text, part
function M.prompt()
  local v = S.van
  if not v or not v.near then return end
  return v.done > 0 and 'The mechanic is at work' or 'Stop here for the mechanic', v.done / v.work
end

-- marks for the map: the mechanic, and what the lookout sees
local function put(kind, x, y, z, id)
  local n = #marks + 1
  local m = pool[n] or {}
  pool[n], marks[n] = m, m
  m.kind, m.x, m.y, m.z, m.id, m.vx, m.vy, m.range, m.sees, m.r, m.inside, m.always = kind, x, y, z, id, nil, nil, nil, nil, nil, nil, true
  return m
end
function M.places()
  for i = #marks, 1, -1 do marks[i] = nil end
  if not crew then return marks end
  if S.van then put('mechanic', S.van.x, S.van.y, S.van.z) end
  if S.look and police() and police().ahead then
    local me = o.me()
    for _, s in ipairs(police().ahead()) do if (s.x - me.x) ^ 2 + (s.y - me.y) ^ 2 < FAR * FAR then put(s.kind, s.x, s.y, s.z) end end
  end
  return marks
end
function M.looksOut() return crew and S.look and FAR or nil end

---------------------------------------------------------------------------------------------------
-- The phone and the page
---------------------------------------------------------------------------------------------------

function M.rows() -- for phone.lua: who is along
  local list, n = {}, now()
  for _, id in ipairs(crew and crew.saved.with or {}) do
    local p = rules.get(id)
    local ok, why = rules.can(crew, id, n)
    list[#list + 1] = {id = 'crew_' .. id, icon = p.icon, text = p.name, note = why or wallet.text(rules.price(crew, id)), off = not ok, run = function() M.call(id) return true end}
  end
  return list
end

function M.note()
  local n = crew and #crew.saved.with or 0
  return n == 0 and 'Nobody is with you' or n == 1 and '1 with you' or n .. ' with you'
end

function M.page()
  local cards, h = {}, have()
  local places = rules.places(h.escaped, h.free)
  for _, p in ipairs(rules.PEOPLE) do
    local along, ok, why = rules.along(crew, p.id), rules.open(p.id, h)
    local level, trust, more = rules.level(crew, p.id), rules.trust(crew, p.id)
    local value = p.power[level]
    cards[#cards + 1] = {id = p.id, name = p.name, icon = p.icon, tone = p.tone, text = p.text, big = wallet.text(rules.price(crew, p.id)),
      line = p.when == 'chase' and 'In a chase' or p.when == 'calm' and 'When nobody is after you' or p.when == 'busted' and 'When you are busted' or 'Any time',
      tag = along and 'With you' or nil, lock = not ok and why or nil, dim = not ok or nil,
      rows = {{'Now', p.id == 'lawyer' and string.format('%d%% of the fine', value * 100) or string.format('%s %s', tostring(value), p.unit)}, {'Trust', string.format('Level %d of 3', level)}},
      bars = trust and {{string.format('%s in %d calls', p.better, more), trust}} or nil,
      actions = {{id = 'pick', text = along and 'Send home' or 'Take along', off = not ok and why or not along and #crew.saved.with >= places and 'Send somebody home first' or nil}}}
  end
  local names = {}
  for _, id in ipairs(crew.saved.with) do names[#names + 1] = {icon = rules.get(id).icon, tone = rules.get(id).tone, name = rules.get(id).name} end
  return {title = 'Crew', sub = 'Call them over the phone. You pay when you call.', cards = cards, at = 1,
    with = {title = string.format('With you: %d of %d', #names, places), list = names, more = places < 4 and (places == 2 and 'A third one comes along after 5 escapes' or 'A fourth one comes along after 15 escapes') or nil}}
end
function M.act(id, action)
  if action ~= 'pick' or not crew then return false end
  local ok, why = rules.pick(crew, id, have())
  if not ok and why then o.say(why, 'info') end
  local p = o.purse()
  if p then p.dirty = true end
  return ok
end
M.test = function() return crew, S end -- for dev_tests

return M
