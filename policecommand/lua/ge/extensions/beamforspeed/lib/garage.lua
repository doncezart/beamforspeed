-- Repair and respray: prices, colours and when a new colour shakes the police off.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.

local M = {}

local min, max, floor = math.min, math.max, math.floor

M.SCRATCH = 300                    -- below this damage number the body counts as whole
M.WRECK = 45000                    -- the game's damage number of a car that hardly holds together (the same as in the police display)
M.TYRE, M.WHEEL = 50, 150          -- dollars for a flat tyre and for a wheel that came off
M.FROM = {engine = 60, drive = 40, body = 20} -- dollars for the smallest repair
M.UPTO = {engine = 900, drive = 450, body = 500} -- and when nothing of it is left
M.LEAST = 0.02                     -- less damage than that is no work
M.TOGETHER = 0.88                  -- everything at once is a bit cheaper: about $1,800 for a wreck
M.ROWS = {{kind = 'tyres', name = 'Tyres'}, {kind = 'engine', name = 'Engine'}, {kind = 'drive', name = 'Drive'}, {kind = 'body', name = 'Body'}, {kind = 'all', name = 'Everything'}}
M.CARS = {kind = 'cars', name = 'Your cars'}
M.TUNING, M.RESPRAY = {kind = 'tuning', name = 'Tuning'}, {kind = 'spray', name = 'Respray'} -- not repairs, they come after those
M.ALL = 5                          -- the row for everything
M.SPRAY = 250
M.UNSEEN = 3                       -- s without any police car or helicopter seeing you before you drive in

M.COLORS = {
  {name = 'Midnight blue', 0.02, 0.05, 0.20}, {name = 'Racing red', 0.62, 0.02, 0.02}, {name = 'Sunset orange', 0.90, 0.28, 0.02},
  {name = 'Taxi yellow', 0.95, 0.68, 0.03}, {name = 'Forest green', 0.02, 0.18, 0.07}, {name = 'Mint', 0.35, 0.75, 0.58},
  {name = 'Ice blue', 0.42, 0.70, 0.88}, {name = 'Purple', 0.22, 0.04, 0.42}, {name = 'Pearl white', 0.90, 0.90, 0.87},
  {name = 'Silver', 0.52, 0.54, 0.57}, {name = 'Gun metal', 0.12, 0.13, 0.15}, {name = 'Black', 0.01, 0.01, 0.012},
}

-- what the player reads after it
M.DONE = {tyres = 'New tyres', engine = 'The engine is as new', drive = 'Gearbox, brakes and suspension are as new', body = 'The body is as new'}

local function round(dollars) return floor(dollars / 5 + 0.5) * 5 end

-- how bad the body is when only the game's damage number is known
function M.body(damage) return (damage or 0) < M.SCRATCH and 0 or min(1, damage / M.WRECK) ^ 0.7 end

-- bad: {flat, gone = numbers of wheels, engine, drive, body = 0 to 1}. Dollars, 0 = nothing to repair
function M.price(kind, bad)
  if kind == 'tyres' then return (bad.flat or 0) * M.TYRE + (bad.gone or 0) * M.WHEEL end
  if kind == 'all' then
    local sum, count = 0, 0
    for i = 1, 4 do
      local price = M.price(M.ROWS[i].kind, bad)
      if price > 0 then sum, count = sum + price, count + 1 end
    end
    return count > 1 and round(sum * M.TOGETHER) or sum
  end
  if kind == 'tuning' or kind == 'cars' then return 0 end -- it has its own prices
  if kind == 'spray' then return M.SPRAY end
  local part = max(0, min(1, bad[kind] or 0))
  return part < M.LEAST and 0 or round(M.FROM[kind] + (M.UPTO[kind] - M.FROM[kind]) * part)
end

local function hint(kind, bad)
  if kind == 'tyres' then
    local flat, gone = bad.flat or 0, bad.gone or 0
    return (flat > 0 and flat .. ' flat' or '') .. (flat > 0 and gone > 0 and ', ' or '') .. (gone > 0 and gone .. ' lost' or '')
  end
  if kind == 'all' then return 'Like new' end
  local part = bad[kind] or 0
  return kind == 'engine' and part >= 0.9 and 'Dead' or part > 0.6 and 'Bad' or part > 0.25 and 'Damaged' or 'Light damage'
end

-- The menu of a repair garage. Fills rows (kept by the caller) with {kind, name, price, hint, can, choice}. can: it is enough for it,
-- choice: there is something to do. tuning, spray: this garage does that too. cars: words about the cars that stand here, only in the career
function M.menu(rows, bad, money, tuning, spray, cars)
  local n = #M.ROWS + (tuning and 1 or 0) + (spray and 1 or 0)
  local last = cars and n + 1 or nil
  n = last or n
  for i = 1, n do
    local row = i == last and M.CARS or M.ROWS[i] or i == #M.ROWS + 1 and tuning and M.TUNING or M.RESPRAY
    local r = rows[i] or {}
    rows[i] = r
    r.kind, r.name, r.price = row.kind, row.name, M.price(row.kind, bad)
    r.choice = r.price > 0 or row.kind == 'tuning' or row.kind == 'cars'
    r.can = r.choice and money >= r.price
    r.hint = row.kind == 'cars' and cars or row.kind == 'tuning' and 'Parts and setup' or row.kind == 'spray' and 'New colour' or r.price == 0 and 'Fine' or hint(row.kind, bad)
  end
  for i = #rows, n + 1, -1 do rows[i] = nil end
  return rows
end

-- the row to begin with: everything, or when the money is short the first one it is enough for. The tyres are first, without them nobody gets away
function M.first(rows)
  if rows[M.ALL].can then return M.ALL end
  for i = 1, M.ALL do if rows[i].can then return i end end
  if rows[M.ALL].price == 0 and rows[M.ALL + 1] then return M.ALL + 1 end -- nothing is broken: then it is the tuning
  return M.ALL
end

-- the next row where there is something to do
function M.next(rows, at)
  for i = 1, #rows do
    local n = (at + i - 1) % #rows + 1
    if rows[n].choice then return n end
  end
  return at
end

-- The next colour. wanted: number in COLORS or nil for a random one. Never the one it has already.
function M.color(wanted, now, random)
  if wanted and M.COLORS[wanted] then return wanted end
  local n = (random or math.random)(1, #M.COLORS - 1)
  if now and n >= now then n = n + 1 end
  return n
end

-- The rule from GTA: a new colour ends the hunt, but only when nobody saw you drive in. unseen: s since anybody saw you.
-- Returns whether it works, and a short reason when it does not.
function M.shakesOff(chased, unseen, caught)
  if not chased or caught then return false end
  if (unseen or 0) < M.UNSEEN then return false, 'They saw you drive in' end
  return true
end

return M
