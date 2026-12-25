-- The cars the player owns in the career, and the heat each of them has with the police. That heat is not the heat of a chase: it stays with the
-- car, is saved with it, grows with everything the police see it do, and makes patrols recognise it later on.
-- Plain tables only and no game calls, so it can be tested outside BeamNG.
--   book = carbook.new(saved)       book.list = cars, book.now = id of the one he drives
--   car  = {id, model, name, file, picture, hp, kg, paid, points = 0 to 100, plate, paint = points it had since the last new plates / new paint,
--           loose = taken from somebody and not his yet, escaped, busted, top}
-- What a car is made of (its parts) is not in here, that would make every save slow: see owned.lua

local M = {}

local min, max, floor = math.min, math.max, math.floor

M.MOST = 12                      -- cars in the garage
M.TOP = 10
M.NAMES = {[0] = 'Unknown', 'Noticed', 'Noticed', 'Familiar', 'Familiar', 'Known', 'Known', 'Wanted', 'Wanted', 'Hunted', 'Most wanted'}
-- at which heat a chase begins when a patrol recognises the car, for each level of the car. 1 and 2: they only want it to stop
M.START = {1, 2, 2, 3, 4, 4, 5, 6, 7, 8}
M.OFFENCE = 0.55                 -- points for each point of weight of an offence the police know of, see lib/law.lua: speeding 0.5 to 1.6, a hit on a police car 3 to 5
M.CHASE = 0.25                   -- points per minute of a chase, for each level of its heat, while they see the car
M.ESCAPED = 0.8                  -- points for each level when it got away
M.BUSTED = 0.5                   -- what is left after they had it
M.FINED = 4                      -- points that a paid fine takes off
M.COOL, M.PARKED = 0.35, 1.2     -- points per minute while driving without trouble, and for each car that stands in the garage
M.PAINT, M.PLATES = 25, 45       -- the most points new paint and new plates take off
M.NEW = 4                        -- points it needs since the last time before the same thing helps again
M.PLATE_BASE, M.PLATE_LEVEL = 150, 90 -- dollars

local function number(v, low, high, default)
  if type(v) ~= 'number' or v ~= v or v < low or v > high then return default end
  return v
end
local function text(v) return type(v) == 'string' and v ~= '' and v or nil end

local function car(c, id)
  return {id = id, model = c.model, name = text(c.name), file = text(c.file), picture = text(c.picture), hp = number(c.hp, 1, 1e5), kg = number(c.kg, 1, 1e5),
    paid = number(c.paid, 0, 1e7, 0), points = number(c.points, 0, 100, 0), plate = number(c.plate, 0, 1e6, 0), paint = number(c.paint, 0, 1e6, 0),
    loose = c.loose == true or nil, escaped = number(c.escaped, 0, 1e6, 0), busted = number(c.busted, 0, 1e6, 0), top = number(c.top, 0, 10, 0), fuel = number(c.fuel, 0, 1), sold = nil}
end

function M.new(saved)
  local book = {list = {}, now = nil, last = 0}
  if type(saved) ~= 'table' or type(saved.list) ~= 'table' then return book end
  for _, c in ipairs(saved.list) do
    local id = type(c) == 'table' and number(c.id, 1, 1e6)
    if id and type(c.model) == 'string' and #book.list < M.MOST + 1 and not M.get(book, id) then
      book.list[#book.list + 1] = car(c, id)
      book.last = max(book.last, id)
    end
  end
  book.last = max(book.last, number(saved.last, 0, 1e6, 0))
  book.now = M.get(book, saved.now) and saved.now or book.list[1] and book.list[1].id or nil
  return book
end

function M.get(book, id) for _, c in ipairs(book.list) do if c.id == id then return c end end end
function M.current(book) return M.get(book, book.now) end
function M.count(book) local n = 0 for _, c in ipairs(book.list) do if not c.loose then n = n + 1 end end return n end
function M.full(book) return M.count(book) >= M.MOST end

function M.add(book, c)
  book.last = book.last + 1
  local new = car(c, book.last)
  book.list[#book.list + 1] = new
  return new
end

function M.remove(book, id)
  for i, c in ipairs(book.list) do if c.id == id then table.remove(book.list, i) if book.now == id then book.now = nil end return c end end
end

-- from now on he drives this one. A car he only took and has left is forgotten. Returns that one, if there was one
function M.drive(book, id)
  local before = M.current(book)
  book.now = id
  if before and before.loose and before.id ~= id then return M.remove(book, before.id) end
end

---------------------------------------------------------------------------------------------------
-- Heat
---------------------------------------------------------------------------------------------------

function M.level(c) return c and min(M.TOP, floor(c.points / 10 + 1e-6)) or 0 end
function M.part(c) return c and (c.points >= 100 and 1 or c.points / 10 % 1) or 0 end -- of the way to the next level
function M.name(level) return M.NAMES[level] or M.NAMES[0] end

local function hotter(c, points)
  if not c or not (points > 0) then return end
  c.points, c.plate, c.paint = min(100, c.points + points), min(1000, c.plate + points), min(1000, c.paint + points)
  c.top = max(c.top, M.level(c))
end
M.hotter = hotter

-- weight: how bad it was, see lib/law.lua. Only what the police know of
function M.offence(c, weight) hotter(c, (weight or 1) * M.OFFENCE) end

-- heat: of the chase. unseen: s since anybody saw the car
function M.chase(c, heat, unseen, dt) if (unseen or 0) < 5 then hotter(c, M.CHASE * heat * dt / 60) end end

function M.over(c, how, heat)
  if not c then return end
  if how == 'escaped' then c.escaped = c.escaped + 1 hotter(c, M.ESCAPED * heat)
  elseif how == 'busted' then c.busted, c.points = c.busted + 1, c.points * M.BUSTED
  elseif how == 'fined' then c.points = max(0, c.points - M.FINED) end
end

-- time passes. quiet: nobody is after him
function M.cool(book, quiet, dt)
  for _, c in ipairs(book.list) do
    if c.points > 0 then
      if c.id ~= book.now then c.points = max(0, c.points - M.PARKED * dt / 60) elseif quiet then c.points = max(0, c.points - M.COOL * dt / 60) end
    end
  end
end

-- New paint or new plates help once, then the police have to get to know the car again. what: 'paint' or 'plate'. Returns how many points it takes off
function M.helps(c, what)
  if not c or c.points <= 0 or c[what] < M.NEW then return 0 end
  return min(c.points, what == 'plate' and M.PLATES or M.PAINT)
end
function M.renew(c, what)
  local off = M.helps(c, what)
  if off > 0 then c.points, c[what] = c.points - off, 0 end
  return off
end
function M.platePrice(c) return M.PLATE_BASE + M.PLATE_LEVEL * M.level(c) end

-- the heat a chase begins with. level: of the car. heat: what it would be for an unknown car
function M.startHeat(level, heat)
  if not level or level <= 0 or not heat then return heat end
  return min(9, max(M.START[level] or 0, heat + floor(level / 3)))
end

return M
