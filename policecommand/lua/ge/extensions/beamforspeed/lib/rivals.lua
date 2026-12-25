-- The ten best street racers of the city: who they are, what they drive, what one must have done before they race you, and what is at stake.
-- They are beaten from the tenth to the first. Who beats one gets the stake and the car.
-- Plain tables only and no game calls, so it can be tested outside BeamNG. The race itself is in races.lua.
--   r = rivals.new(saved)   saved is written into: {beaten = {[id] = times}, tried = {[id] = times lost}, wins = street races won}

local M = {}

local min, max, floor = math.min, math.max, math.floor

M.AGAIN = 0.25    -- of the stake when somebody is raced again who was beaten already
M.HOT = 25        -- points of car heat his car brings along: the police know these cars, see carbook.lua
M.FULL = 0.5      -- of what the car is worth, in dollars, when there is no room for it

-- car: model and configuration, all of them come with the game. worth: what it counts for when it is sold later. races, heat: street races won and the
-- highest chase heat it takes. kind: of the race, see raceRules.lua. skill: 0 to 1. style: as for the other racers
M.LIST = {
  {id = 'quill', n = 10, name = 'Mara Quill', line = 'Knows every side street', car = {'bx', 'street_tuned_M'}, worth = 14000, stake = 600, races = 2, heat = 2, kind = 'sprint', skill = 0.55, style = 'clean',
    text = 'Light, quick and patient. Waits for your first mistake.'},
  {id = 'dutch', n = 9, name = 'Dutch', line = 'Lives on the long straights', car = {'barstow', 'kingsnake'}, worth = 15000, stake = 1000, races = 4, heat = 3, kind = 'duel', skill = 0.58, style = 'wild',
    text = 'All engine. Hard to pass on a straight, slow through a bend.'},
  {id = 'sol', n = 8, name = 'Sol', line = 'Best when it rains', car = {'sunburst2', 'street_tuned'}, worth = 19000, stake = 1600, races = 6, heat = 4, kind = 'run', skill = 0.63, style = 'clean',
    text = 'Four driven wheels and no fear of a narrow road.'},
  {id = 'harrow', n = 7, name = 'Nell Harrow', line = 'Built the car alone', car = {'nine', 'nine_hotrod_60s'}, worth = 22000, stake = 2400, races = 8, heat = 5, kind = 'sprint', skill = 0.66, style = 'wild',
    text = 'An old body with far too much power. Starts better than anybody.'},
  {id = 'rook', n = 6, name = 'Rook', line = 'Never says a word', car = {'etkc', 'kc4_street_tuned_M'}, worth = 26000, stake = 3500, races = 10, heat = 5, kind = 'catch', skill = 0.7, style = 'clean',
    text = 'Goes first and dares you to catch up.'},
  {id = 'vane', n = 5, name = 'Idris Vane', line = 'Owns the hill roads', car = {'vivace', 'ardente_tuned'}, worth = 28000, stake = 5000, races = 13, heat = 6, kind = 'run', skill = 0.74, style = 'clean',
    text = 'Brakes late and is gone after every bend.'},
  {id = 'twins', n = 4, name = 'The Twins', line = 'Nobody knows which one drives', car = {'bastion', 'street_tuned'}, worth = 32000, stake = 7000, races = 16, heat = 7, kind = 'sprint', skill = 0.78, style = 'wild',
    text = 'Two tonnes and no patience. Leaves no room beside it.'},
  {id = 'reyes', n = 3, name = 'Juno Reyes', line = 'Has never been caught', car = {'sbr', 'custom'}, worth = 42000, stake = 10000, races = 20, heat = 8, kind = 'run', skill = 0.83, style = 'clean',
    text = 'Races best with the police behind.'},
  {id = 'halden', n = 2, name = 'Halden', line = 'Used to race for money', car = {'etkc', 'rennspecht_kr_A'}, worth = 52000, stake = 15000, races = 24, heat = 9, kind = 'sprint', skill = 0.88, style = 'clean',
    text = 'A real racing driver. No mistakes to wait for.'},
  {id = 'kade', n = 1, name = 'Vera Kade', line = 'Owns this city', car = {'bolide', 'topspeed'}, worth = 90000, stake = 25000, races = 30, heat = 10, kind = 'run', skill = 0.94, style = 'wild',
    text = 'The fastest car on the road, and the one everybody talks about.'},
}
local BY = {}
for _, p in ipairs(M.LIST) do BY[p.id] = p end
function M.get(id) return BY[id] end

local function counts(t)
  local out = {}
  for id, n in pairs(type(t) == 'table' and t or {}) do if BY[id] and type(n) == 'number' and n >= 1 then out[id] = floor(min(n, 1e6)) end end
  return out
end
function M.new(saved)
  saved = type(saved) == 'table' and saved or {}
  local wins = saved.wins
  saved.beaten, saved.tried, saved.wins = counts(saved.beaten), counts(saved.tried), type(wins) == 'number' and wins >= 0 and floor(min(wins, 1e6)) or 0
  return {saved = saved}
end

function M.beaten(r, id) return (r.saved.beaten[id] or 0) > 0 end
function M.left(r) local n = 0 for _, p in ipairs(M.LIST) do if not M.beaten(r, p.id) then n = n + 1 end end return n end
function M.next(r) for _, p in ipairs(M.LIST) do if not M.beaten(r, p.id) then return p end end end -- whose turn it is, nil: all are beaten
function M.streetWin(r) r.saved.wins = r.saved.wins + 1 end -- a race against anybody
function M.stake(r, id) return M.beaten(r, id) and floor(BY[id].stake * M.AGAIN / 50 + 0.5) * 50 or BY[id].stake end

-- have: {money, heat (the highest so far), free}. Returns true, or false and what is missing
function M.can(r, id, have)
  local p, now = BY[id], M.next(r)
  if not p then return false end
  if not M.beaten(r, id) then
    if now ~= p then return false, string.format('Beat number %d first', p.n + 1), true end
    if not have.free then
      if r.saved.wins < p.races then return false, string.format('Win %d more street race%s', p.races - r.saved.wins, p.races - r.saved.wins == 1 and '' or 's') end
      if (have.heat or 0) < p.heat then return false, 'Reach heat ' .. p.heat .. ' first' end
    end
  end
  if not have.free and (have.money or 0) < M.stake(r, id) then return false, string.format('$%d more needed', math.ceil(M.stake(r, id) - have.money)) end
  return true
end

-- The race is over. how: 'won', 'lost' or 'off' (nobody won, the stake goes back). room: his garage has a place left
-- Returns what the player gets or loses: {money, car = rival whose car is his now, first = beaten for the first time, last = that was the last one}
function M.over(r, id, how, room)
  local p, out = BY[id], {money = 0}
  if not p or how == 'off' then return out end
  local stake = M.stake(r, id)
  if how == 'won' then
    out.money, out.first = stake, not M.beaten(r, id)
    r.saved.beaten[id] = (r.saved.beaten[id] or 0) + 1
    if out.first then
      if room then out.car = p else out.money, out.sold = out.money + p.worth * M.FULL, true end
      out.last = M.next(r) == nil
    end
  else
    out.money = -stake
    r.saved.tried[id] = (r.saved.tried[id] or 0) + 1
  end
  return out
end

-- The page with the cards, see deck.js. facts(model, configuration) = {name, version, picture} of a car, or nil when it is not there. busy: why nobody races now
function M.page(r, have, facts, busy)
  local cards, at, now = {}, 1, M.next(r)
  for i, p in ipairs(M.LIST) do
    local ok, why, locked = M.can(r, p.id, have)
    local f, won, stake = facts(p.car[1], p.car[2]) or {}, M.beaten(r, p.id), M.stake(r, p.id)
    local card = {id = p.id, n = string.format('%02d', p.n), name = p.name, line = won and 'Lost to you' or p.line, picture = f.picture, dim = won or nil, actions = {}}
    if locked then card.lock = why
    else
      card.text = p.text
      card.rows = {{'Car', f.name or p.car[1]}, {'Stake', '$' .. M.money(stake)}}
      if not won then
        card.bars = {{'Races won', min(1, r.saved.wins / p.races), string.format('%d of %d', min(r.saved.wins, p.races), p.races), r.saved.wins >= p.races and 'good' or nil},
          {'Highest heat', min(1, (have.heat or 0) / p.heat), string.format('%d of %d', min(floor(have.heat or 0), p.heat), p.heat), (have.heat or 0) >= p.heat and 'good' or nil}}
        if have.free then card.bars = nil end
      end
    end
    card.actions[1] = {id = 'race', text = won and 'Race again' or 'Challenge', off = not ok and why or busy or nil}
    if p == now then at = i end
    cards[i] = card
  end
  if not now then at = #cards end
  return {title = 'Rivals', sub = now and 'Beat them one by one. Win, and the car is yours too.' or 'You beat them all. This city is yours.', cards = cards, at = at}
end

function M.money(n) -- 12500 -> 12,500
  local s = tostring(floor(n + 0.5))
  while true do
    local more, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2')
    s = more
    if k == 0 then return s end
  end
end

return M
