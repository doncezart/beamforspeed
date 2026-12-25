-- The people who work for the player: what each one does, costs and needs, how well they know him, and who comes along.
-- He takes a few of them along and calls them over the phone. They are paid when they are called.
-- Plain tables only and no game calls, so it can be tested outside BeamNG. What the calls do in the game is in crewwork.lua.
--   c = crew.new(saved)   saved is written into: {with = {ids}, uses = {[id] = how often called}}

local M = {}

local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')

local min, max, floor = math.min, math.max, math.floor

M.REST = 200                    -- s until the same one can be called again
M.TRUST = {4, 12}               -- calls until he is at level 2 and 3
M.CHEAPER = 0.1                 -- for every level above the first
M.PLACES = {{0, 2}, {5, 3}, {15, 4}} -- escapes, and how many come along then

-- when: 'chase', 'calm' (nobody is after him) or 'any'. by level: what gets better, three numbers. need: what he must have done first
M.PEOPLE = {
  {id = 'lookout', name = 'Lookout', icon = 'search', tone = 'ice', price = 350, when = 'any', power = {120, 170, 220}, unit = 's',
    text = 'Shows every roadblock, strip and patrol up to 1.5 km away on your map.', better = 'Watches longer'},
  {id = 'mechanic', name = 'Mechanic', icon = 'repair', tone = 'good', price = 600, when = 'any', power = {5, 3.5, 2}, unit = 's of work',
    text = 'Waits at a corner ahead of you. Stop there for new tyres, a whole engine and a full bottle.', better = 'Works faster'},
  {id = 'hacker', name = 'Hacker', icon = 'radio', tone = 'blue', price = 700, when = 'any', power = {20, 27, 35}, unit = 's', need = {'escaped', 2, 'Get away 2 times'},
    text = 'Cuts the police radio. No roadblocks, no strips, nobody can call for help.', better = 'Holds the line longer'},
  {id = 'decoy', name = 'Decoy', icon = 'car', tone = 'accent', price = 900, when = 'chase', power = {45, 60, 80}, unit = 's', need = {'escaped', 3, 'Get away 3 times'},
    text = 'Drives the same car the other way. Half of the police follow it, and a search goes to the wrong place.', better = 'Stays out longer'},
  {id = 'plates', name = 'Plate maker', icon = 'plate', tone = 'caution', price = 800, when = 'calm', power = {30, 40, 50}, unit = 'car heat', need = {'escaped', 4, 'Get away 4 times'},
    text = 'Brings new plates to where you stand. Your car cools down without a garage.', better = 'Takes off more car heat'},
  {id = 'driver', name = 'Runner', icon = 'garage', tone = 'ice', price = 1100, when = 'any', power = {5, 4, 3}, unit = 's out of sight', need = {'cars', 2, 'Own 2 cars'},
    text = 'Brings the next car from your garage. Stand still where nobody sees you, and the chase is over.', better = 'Comes sooner'},
  {id = 'lawyer', name = 'Lawyer', icon = 'job', tone = 'ink', price = 500, when = 'busted', power = {0.5, 0.35, 0.2}, unit = 'of the fine', need = {'busted', 2, 'Get busted 2 times'},
    text = 'Works by himself when you are busted. You pay less, and the police forget most about your car.', better = 'Smaller fines'},
  {id = 'insider', name = 'Insider', icon = 'police', tone = 'blue', price = 1500, when = 'chase', power = {2, 2, 3}, unit = 'heat', from = 6, need = {'bestHeat', 6, 'Reach heat 6'},
    text = 'Somebody at the police. Takes heat out of the chase and holds back roadblocks. From heat 6 on.', better = 'Takes off more heat'},
}
local BY = {}
for _, p in ipairs(M.PEOPLE) do BY[p.id] = p end
function M.get(id) return BY[id] end

function M.new(saved)
  saved = type(saved) == 'table' and saved or {}
  local with, uses = {}, {}
  for _, id in ipairs(type(saved.with) == 'table' and saved.with or {}) do if BY[id] then with[#with + 1] = id end end
  for id, n in pairs(type(saved.uses) == 'table' and saved.uses or {}) do if BY[id] and type(n) == 'number' and n > 0 then uses[id] = floor(min(n, 1e6)) end end
  saved.with, saved.uses = with, uses
  return {saved = saved, rest = {}, time = 0}
end

function M.level(c, id) local n = c.saved.uses[id] or 0 return n >= M.TRUST[2] and 3 or n >= M.TRUST[1] and 2 or 1 end
function M.power(c, id) return BY[id].power[M.level(c, id)] end
function M.price(c, id) return floor(BY[id].price * (1 - M.CHEAPER * (M.level(c, id) - 1)) / 10 + 0.5) * 10 end
function M.places(escaped, free)
  local n = free and 4 or 2
  for _, p in ipairs(M.PLACES) do if (escaped or 0) >= p[1] then n = max(n, p[2]) end end
  return n
end

-- have: {escaped, busted, bestHeat, cars}. Returns true, or false and what is missing
function M.open(id, have)
  local n = BY[id].need
  if not n or have.free or (have[n[1]] or 0) >= n[2] then return true end
  return false, n[3]
end

function M.along(c, id) for i, w in ipairs(c.saved.with) do if w == id then return i end end end

-- takes somebody along or sends him home. Returns true, or false and why not
function M.pick(c, id, have)
  if not BY[id] then return false end
  local at = M.along(c, id)
  if at then table.remove(c.saved.with, at) return true end
  local ok, why = M.open(id, have)
  if not ok then return false, why end
  if #c.saved.with >= M.places(have.escaped, have.free) then return false, 'Everybody is taken. Send somebody home first' end
  c.saved.with[#c.saved.with + 1] = id
  return true
end

function M.update(c, dt) c.time = c.time + dt end
function M.rests(c, id) return max(0, (c.rest[id] or 0) - c.time) end

-- Can he be called now? now = {chase, heat, money, free}. Returns true, or false and why not
function M.can(c, id, now)
  local p = BY[id]
  if p.when == 'busted' then return false, 'Comes by himself when you are busted' end
  local rest = M.rests(c, id)
  if rest > 0 then return false, string.format('Busy for %d s', math.ceil(rest)) end
  if p.when == 'chase' and not now.chase then return false, 'Only in a chase' end
  if p.when == 'calm' and now.chase then return false, 'Lose the police first' end
  if p.from and (now.heat or 0) < p.from then return false, 'From heat ' .. p.from end
  if not now.free and (now.money or 0) < M.price(c, id) then return false, 'Costs ' .. wallet.text(M.price(c, id)) end
  return true
end

function M.called(c, id) -- it worked: he is busy for a while, and knows the player a little better. Returns true when he reached the next level
  local before = M.level(c, id)
  c.saved.uses[id], c.rest[id] = (c.saved.uses[id] or 0) + 1, c.time + M.REST
  return M.level(c, id) > before
end

-- how far it is to the next level, 0 to 1. nil: nothing above
function M.trust(c, id)
  local n, level = c.saved.uses[id] or 0, M.level(c, id)
  if level == 3 then return nil end
  local from = level == 1 and 0 or M.TRUST[level - 1]
  return (n - from) / (M.TRUST[level] - from), M.TRUST[level] - n
end

return M
