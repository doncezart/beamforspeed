-- What the police know about grip: every car, the suspect's included, reports how much its tyres hold where it is.
-- The cars behind then know about the ice before they are on it.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local floor, max, min = math.floor, math.max, math.min
local CELL = 5 -- m

function M.new() return {cells = {}, count = 0} end

local function key(x, y) return floor(x / CELL) * 65536 + floor(y / CELL) end

-- grip: 1 = dry asphalt, about 0.55 = packed snow, 0.4 = ice
function M.learn(map, x, y, grip)
  if not grip or grip < 0.1 then return end -- in the air
  grip = min(1.7, grip) -- good tyres on asphalt hold more than 1
  local k = key(x, y)
  local old = map.cells[k]
  if not old then map.count = map.count + 1 end
  map.cells[k] = old and old + (grip - old) * 0.4 or grip
end

-- the worst grip known within a car's width of a place, or nil
function M.at(map, x, y)
  local cells = map.cells
  local worst = cells[key(x, y)]
  for i = -1, 1, 2 do
    local a, b = cells[key(x + i * 2.5, y)], cells[key(x, y + i * 2.5)]
    if a then worst = min(worst or a, a) end
    if b then worst = min(worst or b, b) end
  end
  return worst and max(0.25, worst)
end

-- the material a wheel stands on, in words
local WORDS = {
  SNOW_PACKED = 'packed snow', ASPHALT = 'asphalt', ASPHALT_WET = 'wet asphalt', SNOW = 'snow', ICE = 'ice', MUD = 'mud', GRASS = 'grass', GRAVEL = 'gravel', SAND = 'sand',
  DIRT = 'dirt', DIRT_DUSTY = 'dusty dirt', ROCK = 'rock', COBBLESTONE = 'cobbles', METAL = 'metal', WOOD = 'wood', RUMBLE_STRIP = 'kerb',
}
function M.word(name) return name and (WORDS[name] or name:lower():gsub('_', ' ')) end

return M
