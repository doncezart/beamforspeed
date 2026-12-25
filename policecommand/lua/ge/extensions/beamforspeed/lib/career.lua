-- The rules of the title screen: three saves, what freeplay starts with, which maps come first, the cars a new game starts with.
-- Plain tables only and no game calls, so it can be tested outside BeamNG.
--
-- A save is two files. The first one is written by main.lua (money, what was done, see lib/wallet.lua) and is the one there always was.
-- The second one is ours: the map, the place, the car with all its parts and paint, the time played, and a copy of the first one.

local M = {}

local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')

local floor, max, min = math.floor, math.max, math.min

M.SLOTS, M.VERSION = 3, 1
local FOLDER = 'settings/beamforspeed/'

function M.goodSlot(n) return type(n) == 'number' and n >= 1 and n <= M.SLOTS and n == floor(n) end
function M.moneyFile(n) return FOLDER .. (n == 1 and 'save' or 'save' .. n) .. '.json' end -- the first one is the save from before there were slots
function M.placeFile(n) return FOLDER .. 'career' .. n .. '.json' end
function M.deletedFile(n, what) return FOLDER .. 'deleted_' .. what .. n .. '.json' end -- the last save that was deleted from this slot, just in case
M.OPTIONS_FILE = FOLDER .. 'options.json'                                -- the debug box, and what was chosen last. Belongs to no save
M.FREE_FILE = FOLDER .. 'freeplay.json'                                  -- what main.lua writes in freeplay. Never shown as a save
function M.asideFile(n) return FOLDER .. 'broken' .. n .. '.json' end   -- where a file that cannot be read is kept
M.MAPS_FILE = FOLDER .. 'maps.json'                                      -- how many roads each map turned out to have

---------------------------------------------------------------------------------------------------
-- Reading a save
---------------------------------------------------------------------------------------------------

local function number(v, low, high) if type(v) == 'number' and v == v and v >= low and v <= high then return v end end
local function text(v) if type(v) == 'string' and v ~= '' then return v end end
local function point(p, most)
  if type(p) ~= 'table' then return end
  local x, y, z = number(p[1], -most, most), number(p[2], -most, most), number(p[3], -most, most)
  return x and y and z and {x, y, z} or nil
end

function M.rules(v) return v == 'realistic' and v or 'arcade' end

-- What is in the options file, whatever state it is in
function M.options(saved)
  saved = type(saved) == 'table' and saved or {}
  local f = type(saved.free) == 'table' and saved.free or {}
  return {debug = saved.debug == true, mode = saved.mode == 'career' and 'career' or saved.mode == 'freeplay' and 'freeplay' or nil,
    free = {map = text(f.map), model = text(f.model), config = text(f.config), rules = M.rules(f.rules)}}
end

local function car(c)
  if type(c) ~= 'table' or not text(c.model) then return end
  local out = {model = c.model, name = text(c.name), picture = text(c.picture)}
  local f = c.config
  if type(f) == 'table' and type(f.parts) == 'table' and next(f.parts) then
    out.config = {partConfigFilename = text(f.partConfigFilename), parts = f.parts, vars = type(f.vars) == 'table' and f.vars or {}, paints = type(f.paints) == 'table' and f.paints or nil, licenseName = text(f.licenseName)}
  end
  return out
end

-- Our own file, or nil when nothing in it can be used. What is damaged is left out, the rest counts.
function M.place(saved)
  if type(saved) ~= 'table' then return end
  local p = {version = M.VERSION, map = text(saved.map), pos = point(saved.pos, 1e6), dir = point(saved.dir, 2), car = car(saved.car),
    rules = M.rules(saved.rules), playTime = number(saved.playTime, 0, 1e9) or 0, savedAt = number(saved.savedAt, 0, 1e12) or 0,
    wallet = type(saved.wallet) == 'table' and type(saved.wallet.money) == 'number' and saved.wallet or nil}
  if not p.map then p.pos, p.dir = nil, nil end -- a place without its map means nothing
  return p
end

-- What is in a slot. money, place: the files as they were read (nil = not there or not readable), there: the money file exists
-- state: 'empty', 'ok', 'rescued' (the money file is broken, the copy is good) or 'broken'
function M.slot(n, money, place, there)
  local s = {n = n, place = M.place(place)}
  if type(money) == 'table' then s.state, s.wallet = 'ok', wallet.new(money)
  elseif s.place and s.place.wallet then s.state, s.wallet = 'rescued', wallet.new(s.place.wallet)
  else s.state = there and 'broken' or 'empty' end
  if s.wallet then
    s.map = s.place and s.place.map
    s.car = s.place and s.place.car or s.wallet.car and {model = s.wallet.car.model, file = s.wallet.car.config} or nil
    -- the car was changed while only main.lua was running (the mode was started with its key): then its word is the newer one
    if s.place and s.place.car and s.wallet.car and s.wallet.car.model ~= s.place.car.model then s.car = {model = s.wallet.car.model, file = s.wallet.car.config} end
  end
  return s
end

-- the slot that Continue means: the one played last
function M.last(slots)
  local best
  for _, s in ipairs(slots) do
    if s.wallet and (not best or (s.place and s.place.savedAt or 0) > (best.place and best.place.savedAt or 0)) then best = s end
  end
  return best and best.n
end

---------------------------------------------------------------------------------------------------
-- Maps
---------------------------------------------------------------------------------------------------

-- The maps of the game that suit a chase, best first, with a few words about each
M.BEST = {
  {'west_coast_usa', 'City, highway and hills. The best place to start.'},
  {'italy', 'Villages, tight streets and a long coast road.'},
  {'east_coast_usa', 'Small towns and fast country roads.'},
  {'utah', 'Long desert roads with nowhere to hide.'},
  {'jungle_rock_island', 'Narrow roads through the jungle.'},
  {'industrial', 'Small. Tight corners between factories.'},
  {'automation_test_track', 'Wide, fast roads and a race track.'},
  {'snowy_mountain', 'Snow and mountain roads.'},
  {'johnson_valley', 'Dirt tracks across the desert.'},
  {'driver_training', 'A small training ground.'},
  {'small_island', 'One small island, few ways out.'},
  {'hirochi_raceway', 'A race track. Few roads to get lost on.'},
}
local POOR = {gridmap_v2 = true, smallgrid = true, derby = true, cliff = true, showroom_v2 = true, garage_v2 = true, template = true, autotest = true, glow_city = true}
M.ROADS_GOOD, M.ROADS_FEW = 250, 40 -- road points. Fewer than the second one: the police and the garages have nothing to work with

local place = {}
for i, m in ipairs(M.BEST) do place[m[1]] = i end

-- list: {name, title, picture, mod = its mod's name or nil, hidden, noTraffic}. learnt: [name in small letters] = road points, from earlier visits
-- Returns a new list, best first, each with note and good
function M.maps(list, learnt)
  local out = {}
  learnt = type(learnt) == 'table' and learnt or {}
  for _, m in ipairs(list) do
    local id = m.name:lower()
    local at, roads = place[id], number(learnt[id], 1, 1e9)
    if not m.hidden then
      local rank, note
      if roads and roads < M.ROADS_FEW then rank, note = 900, 'No usable roads were found here. Police and garages may be missing.'
      elseif at then rank, note = at, M.BEST[at][2]
      elseif POOR[id] or m.noTraffic then rank, note = 800, 'A test map with few roads. Police and garages may be missing.'
      elseif roads then rank, note = roads >= M.ROADS_GOOD and 100 or 200, roads >= M.ROADS_GOOD and 'Mod map with plenty of roads.' or 'Mod map with only a few roads.'
      else rank, note = 150, 'Mod map. Not tried yet.' end
      if not m.mod and roads and not at then note = note:gsub('^Mod map', 'Map') elseif not m.mod and not at and rank == 150 then note = 'Not tried yet.' end
      out[#out + 1] = {name = m.name, title = m.title, picture = m.picture, mod = m.mod, note = note, good = rank < 700, rank = rank}
    end
  end
  table.sort(out, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return tostring(a.title):lower() < tostring(b.title):lower()
  end)
  return out
end

---------------------------------------------------------------------------------------------------
-- Cars for a new game
---------------------------------------------------------------------------------------------------

-- The numbers are the game's own (info_<config>.json), for when they cannot be read
M.CARS = {
  {id = 'covet', model = 'covet', config = 'type_L_M', name = 'Ibishu Covet', text = 'Light and nimble. Weak, but it turns where a police car cannot.', hp = 108, kg = 1066, sprint = 9.1, top = 57, grip = 9.35, drive = 'FWD'},
  {id = 'bx', model = 'bx', config = '200bx_base_M', name = 'Ibishu 200BX', text = 'Rear wheel drive. Slides well, and sliding fills the nitrous.', hp = 145, kg = 1301, sprint = 8.5, top = 61.7, grip = 8.63, drive = 'RWD'},
  {id = 'barstow', model = 'barstow', config = '291m', name = 'Gavril Barstow', text = 'An old V8. Strong and heavy, but it does not like corners.', hp = 186, kg = 1626, sprint = 8.5, top = 56.8, grip = 7.53, drive = 'RWD'},
  {id = 'fullsize', model = 'fullsize', config = 'excop', name = 'Grand Marshal, ex police', text = 'An old police car. Heavy, so it takes hits and gives them back.', hp = 223, kg = 1881, sprint = 8.2, top = 63, grip = 8.28, drive = 'RWD'},
}

-- For the list of all cars. type: the game's word for a model. 'Car', 'Truck', or nil for what nobody can drive
local NOT_DRIVEN, HEAVY = {Prop = true, Trailer = true, Traffic = true, Debug = true}, {Truck = true, ['Heavy Machinery'] = true, Bus = true}
function M.kind(type_, auxiliary) if not auxiliary and not NOT_DRIVEN[type_ or ''] then return HEAVY[type_ or ''] and 'Truck' or 'Car' end end
-- the game's "Config Type", as far as one can pick it above the list
local TAGS = {Race = 'race', Rally = 'race', Drift = 'race', Police = 'police'}
function M.tag(configType) return TAGS[configType or ''] end
-- brand and name, without saying the brand twice
function M.fullName(brand, name)
  brand, name = text(brand), text(name) or '?'
  if not brand or name:lower():find(brand:lower(), 1, true) == 1 then return name end
  return brand .. ' ' .. name
end

function M.startCar(id) for _, c in ipairs(M.CARS) do if c.id == id then return c end end end

local function part(v, low, high) return max(0.08, min(1, (v - low) / (high - low))) end

-- Bars from 0 to 1. c: hp, kg, sprint (s to 60 mph), top (m/s), grip (m/s^2)
function M.bars(c)
  return {speed = part(c.top, 45, 70), push = part(12 - c.sprint, 0, 6), turn = part(c.grip, 6.5, 10), weight = part(c.kg, 800, 2100)}
end

-- the game's own numbers over ours, where they make sense
function M.figures(c, info)
  info = type(info) == 'table' and info or {}
  local data = type(info['Performance Data']) == 'table' and info['Performance Data'].lateralAcceleration
  return {hp = floor(number(info.Power, 1, 5000) or c.hp), kg = floor(number(info.Weight, 100, 50000) or c.kg), sprint = number(info['0-60 mph'], 1, 60) or c.sprint,
    top = number(info['Top Speed'], 5, 200) or c.top, grip = number(type(data) == 'table' and data.maxAcceleration, 1, 60) or c.grip, drive = text(info.Drivetrain) or c.drive}
end

---------------------------------------------------------------------------------------------------
-- While it runs
---------------------------------------------------------------------------------------------------

-- Remember this place? Only on its wheels, so that nobody comes back lying on the roof. up: the z of the car's up vector
function M.stands(up, x, y, z) return up > 0.7 and x == x and y == y and z == z and z > -5000 end

function M.clock(seconds)
  local m = floor((seconds or 0) / 60)
  if m < 1 then return 'just started' end
  if m < 60 then return m .. ' min' end
  return string.format('%d h %02d min', floor(m / 60), m % 60)
end

-- which place on the map a new game begins at: a repair garage if there is one, else any garage, else a pump
function M.firstPlace(places)
  local best, bestScore
  for i, p in ipairs(places or {}) do
    local score = (p.home and -1000 or 0) + ((p.kind == 'repair' or p.kind == 'both') and 0 or p.kind == 'spray' and 1000 or 2000) + i
    if not bestScore or score < bestScore then best, bestScore = p, score end
  end
  return best
end

return M
