-- Money, what the player has done so far, and the car: everything that is saved.
-- Plain tables only and no game calls, so it can be tested outside BeamNG.
-- In freeplay the same purse counts points: it starts at 0, may go below zero, refuses nothing and is never saved (w.free, M.points).

local M = {}

local floor, max, min = math.floor, math.max, math.min

M.VERSION = 1
M.START = 1500                                   -- dollars at the very beginning
M.HEAT_PAY, M.TIME_PAY, M.TIME_MOST = 150, 2, 900 -- per heat level, per second, and how many seconds count
M.BUSTED_BASE, M.BUSTED_HEAT = 200, 100          -- the fine
M.FINE_MOST = 0.5                                -- never more than this part of what you have

local STATS = {'escaped', 'busted', 'fined', 'fines', 'tricks', 'bestHeat', 'longest', 'distance', 'jobs', 'jobsFailed', 'jobMoney', 'spentFuel', 'spentRepairs', 'cars'}

M.points = false                                 -- true while freeplay runs: every sum is points then. main.lua sets it

-- A sum of money the way the player reads it: "$1,250" or, in freeplay, "1,250 pts". plus: "+" in front of what he gets
function M.text(amount, plus)
  amount = tonumber(amount) or 0
  local v = floor(math.abs(amount) + 0.5)
  local t, n = string.format('%d', v), nil
  repeat t, n = t:gsub('^(%d+)(%d%d%d)', '%1,%2') until n == 0
  return (amount < 0 and v > 0 and '-' or plus and '+' or '') .. (M.points and t .. ' pts' or '$' .. t)
end
function M.unit() return M.points and 'points' or nil end -- the field `unit` of everything that goes to the display

local function number(v, low, high, default) -- a damaged file must not break the game
  if type(v) ~= 'number' or v ~= v or v < low or v > high then return default end
  return v
end

function M.new(saved)
  saved = type(saved) == 'table' and saved or {}
  local w = {version = M.VERSION, money = number(saved.money, 0, 1e9, M.START), stats = {}, settings = {}, dirty = false}
  local stats = type(saved.stats) == 'table' and saved.stats or {}
  for _, name in ipairs(STATS) do w.stats[name] = number(stats[name], 0, 1e12, 0) end
  local set = type(saved.settings) == 'table' and saved.settings or {}
  w.settings.minutes = number(set.minutes, 5, 120, nil)
  w.settings.color = number(set.color, 1, 100, nil)
  local car = saved.car
  if type(car) == 'table' and type(car.model) == 'string' then w.car = {model = car.model, config = type(car.config) == 'string' and car.config or nil} end
  w.tuning = type(saved.tuning) == 'table' and saved.tuning or {} -- the parts that were bought once
  w.cars = type(saved.cars) == 'table' and saved.cars or nil -- the garage, see lib/carbook.lua
  w.crew = type(saved.crew) == 'table' and saved.crew or {} -- who works for him, see lib/crew.lua
  w.rivals = type(saved.rivals) == 'table' and saved.rivals or {}
  w.record = type(saved.record) == 'table' and saved.record or {} -- the records of all chases, see lib/chasestats.lua
  return w
end

-- exactly what goes into the file
function M.data(w) return {version = w.version, money = floor(w.money * 100 + 0.5) / 100, stats = w.stats, settings = w.settings, car = w.car, tuning = w.tuning, record = w.record, cars = w.cars, crew = w.crew, rivals = w.rivals} end

-- w.free: freeplay. Everything can be had, and the points may go below zero
function M.play(w) w.free, w.money = true, 0 return w end
function M.has(w, amount) return w.free or w.money >= amount end

function M.earn(w, amount)
  if amount and amount > 0 then w.money, w.dirty = w.money + amount, true end
end

-- All or nothing. Returns true when it is paid.
function M.pay(w, amount, stat)
  if amount < 0 or not w.free and w.money < amount then return false end
  w.money, w.dirty = w.money - amount, true
  if stat then w.stats[stat] = w.stats[stat] + amount end
  return true
end

-- what getting away is worth. heat: the highest level. time: s of the chase
function M.reward(heat, time) return floor((heat * M.HEAT_PAY + min(M.TIME_MOST, time) * M.TIME_PAY) / 10 + 0.5) * 10 end

function M.fine(w, heat)
  local fine = M.BUSTED_BASE + heat * M.BUSTED_HEAT
  return floor(w.free and fine or min(w.money * M.FINE_MOST, fine))
end

-- As much of it as he can pay: all of it in freeplay
function M.most(w, amount) return w.free and amount or min(floor(w.money), amount) end

-- A chase is over. how: 'escaped' or 'busted'. Returns the dollars, less than 0 when they are gone
function M.chase(w, how, heat, time)
  local s = w.stats
  s.bestHeat, s.longest = max(s.bestHeat, heat), max(s.longest, floor(time))
  w.dirty = true
  if how == 'escaped' then
    s.escaped = s.escaped + 1
    local got = M.reward(heat, time)
    M.earn(w, got)
    return got
  end
  s.busted = s.busted + 1
  local fine = M.fine(w, heat)
  w.money = w.money - fine
  return -fine
end

-- A traffic fine, as much of it as there is money. Returns what was paid
function M.ticket(w, amount)
  amount = floor(max(0, amount or 0))
  if not w.free then amount = floor(min(w.money, amount)) end
  w.money, w.dirty = w.money - amount, true
  w.stats.fined, w.stats.fines = w.stats.fined + 1, w.stats.fines + amount
  return amount
end

-- A job is over. amount: dollars, or nil when it failed
function M.job(w, amount)
  local s = w.stats
  w.dirty = true
  if not amount then s.jobsFailed = s.jobsFailed + 1 return end
  s.jobs, s.jobMoney = s.jobs + 1, s.jobMoney + amount
  M.earn(w, amount)
end

return M
