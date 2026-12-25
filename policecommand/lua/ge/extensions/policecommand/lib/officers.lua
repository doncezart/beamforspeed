-- Who sits in the police cars: four characters. They change a little how a car is driven, never enough to be unsafe.
--   speed    how fast into bends             gap      distance it keeps
--   contact  how readily it hits the suspect squeeze  how readily it goes for a gap
--   pit      how good it is at a PIT         patience how long it waits for the right moment
--   brave    0..1, who goes first            ordersOnly = no contact unless it was ordered

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

M.KINDS = {
  careful  = {word = 'careful',      speed = 0.95, gap = 1.2,  contact = 0.85, squeeze = 0.85, pit = 0.95, patience = 1.1,  brave = 0.2, ordersOnly = true},
  steady   = {word = 'steady',       speed = 1,    gap = 1,    contact = 1,    squeeze = 1,    pit = 1,    patience = 1,    brave = 0.5, ordersOnly = false},
  veteran  = {word = 'experienced',  speed = 1.02, gap = 1.05, contact = 1,    squeeze = 0.95, pit = 1.2,  patience = 1.2,  brave = 0.6, ordersOnly = false},
  reckless = {word = 'reckless',     speed = 1.07, gap = 0.85, contact = 1.2,  squeeze = 1.2,  pit = 0.9,  patience = 0.85, brave = 0.9, ordersOnly = false},
}

local decks = {} -- per team: which character sits in which of its four seats

-- Each team gets all four, in another order. The first seat leads, so no hothead and no beginner there.
local function deal(team, random)
  local lead = random() < 0.5 and 'veteran' or 'steady'
  local rest = {'careful', 'reckless', lead == 'veteran' and 'steady' or 'veteran'}
  for i = 3, 2, -1 do
    local k = math.min(i, math.floor(random() * i) + 1)
    rest[i], rest[k] = rest[k], rest[i]
  end
  decks[team] = {lead, rest[1], rest[2], rest[3]}
end

-- new people for a new session. Without this a replacement in a seat has the character of the one before it, like its name.
function M.deal() decks = {} end

function M.new(seat, random)
  local team = math.floor((seat - 1) / 4) + 1
  if not decks[team] then deal(team, random or math.random) end
  local id = decks[team][(seat - 1) % 4 + 1]
  local officer = {id = id}
  for k, v in pairs(M.KINDS[id]) do officer[k] = v end
  return officer
end

return M
