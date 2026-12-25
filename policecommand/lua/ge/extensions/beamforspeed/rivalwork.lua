-- The ten rivals (lib/rivals.lua) in the game: their page (deck.lua), the challenge, and what happens to the money and the car afterwards.
-- main.lua gives start() what is needed:
--   o.purse(), o.say(text, tone), o.ear(sound), o.race(c) -> true or false, why (races.challenge), o.busy() -> why nobody races now or nil, o.gain(rival) -> his car is the player's now,
--   o.room() -> there is a place left in the garage
-- Every race comes by here once it is over, also those against anybody: outcome({id, how})

local M = {}

local rules = require('/lua/ge/extensions/beamforspeed/lib/rivals')
local facts = require('/lua/ge/extensions/beamforspeed/owned').facts
local o, book = nil, nil

local function file(model, config) return '/vehicles/' .. model .. '/' .. config .. '.pc' end
local function carOf(model, config)
  local f = facts(model, file(model, config))
  return f and {name = f.name, picture = f.picture}
end
local function have()
  local p = o.purse()
  return {free = p and p.free, money = p and p.money or 0, heat = p and p.stats and p.stats.bestHeat or 0}
end

function M.start(options)
  o, book = options, nil
  local p = o.purse()
  if not p or p.free then return end -- only the career has them
  p.rivals = p.rivals or {}
  book = rules.new(p.rivals)
end
function M.stop() o, book = nil, nil end
M.HOT = rules.HOT
function M.on() return book ~= nil end

function M.note() -- for the row on the phone
  if not book then return end
  local p = rules.next(book)
  if not p then return 'You beat them all' end
  local ok, why = rules.can(book, p.id, have())
  return ok and p.name .. ' is waiting' or why
end

function M.page() return book and rules.page(book, have(), carOf, o.busy()) end

-- a button on the page. true: the rival is on the way
function M.act(id, action)
  if not book or action ~= 'race' or not rules.get(id) then return false end
  local ok, why = rules.can(book, id, have())
  if ok then why = o.busy() ok = not why end
  local p = rules.get(id)
  if ok and not FS:fileExists(file(p.car[1], p.car[2])) then ok, why = false, 'This car is not installed' end
  if ok then ok, why = o.race({id = p.id, name = p.name, model = p.car[1], config = p.car[2], kind = p.kind, skill = p.skill, style = p.style, prize = rules.stake(book, id)}) end
  if not ok then o.say(why or p.name .. ' cannot come here', 'info') return false end
  o.say(p.name .. ' is on the way', 'info')
  return true
end

function M.outcome(r)
  if not book or type(r) ~= 'table' then return end
  local p, name = o.purse(), nil
  if r.how == 'won' then rules.streetWin(book) p.dirty = true end
  local who = r.id and rules.get(r.id)
  if not who then return end
  local got = rules.over(book, r.id, r.how, o.room())
  p.money, p.dirty = math.max(0, p.money + got.money), true
  name = who.name
  if r.how == 'off' then return o.say(name .. ' leaves. You keep your stake', 'info') end
  if r.how ~= 'won' then return o.say(string.format('%s wins. -$%s', name, rules.money(-got.money)), 'bad') end
  o.ear('money')
  local car = carOf(who.car[1], who.car[2])
  if got.car then o.gain(who) end
  o.say((got.last and 'You beat them all' or got.car and 'Yours now: ' .. (car and car.name or 'the car') or got.sold and 'No room for the car, so it was sold' or 'You won') .. '. +$' .. rules.money(got.money), 'good')
end

M.test = function() return book end -- for dev_tests

return M
