-- The player's own cars in the career: which car he sits in, what it is made of, the cars in the garage and the ones for sale, and the heat each
-- of them has with the police (the rules for that are in lib/carbook.lua). In freeplay all of this is off.
-- What a car is made of is long, so every car has a file of its own; the save only has the short list. The car he drives is saved by career.lua.
-- main.lua gives start() what it needs: o.purse() -> the wallet, o.say(text, tone), o.id() -> his car, o.damage() -> dollars to repair it,
--   o.fuel() -> 0 to 1, o.file() -> the save, o.fresh(id, fuel) the car was made anew

local M = {}

local rules = require('/lua/ge/extensions/beamforspeed/lib/carbook')

local logTag = 'beamforspeed_owned'
local FOLDER = 'settings/beamforspeed/cars/'
M.SELL = 0.5                      -- of what it cost
local o, book, S = nil, nil, {}
local objects = {}                -- [id of the object] = id in the book: cars he has driven since the start

-- for sale, from the cheap ones up. price: dollars in this game, not what the car would really cost
M.SALE = {
  {'covet', 'type_L_M', 2800}, {'bx', '200bx_base_M', 4200}, {'fullsize', 'excop', 5200}, {'bx', '200bx_gtz_M', 7800}, {'vivace', 'vivace_230S_DCT', 8600}, {'pessima', 'GTz', 9400},
  {'hopper', 'sport_M', 9900}, {'covet', 'custom', 11500}, {'sunburst2', 'sport_RS_M', 14000}, {'barstow', 'kingsnake', 15500}, {'bx', 'street_tuned_M', 17000},
  {'bastion', 'sport_gt_M', 21000}, {'etkc', 'kc6_360_M', 23500}, {'vivace', 'ardente_tuned', 28000}, {'sbr', 'TT_AWD_S2_M', 33000}, {'nine', 'nine_hotbeams', 36000},
  {'bastion', 'battlehawk_M', 39000}, {'etkc', 'kc8x_ttsport_plus_DCT', 47000}, {'bolide', '390gt', 62000}, {'scintilla', 'gts', 94000}, {'bolide', 'topspeed', 118000},
}

local function safely(what, fn, ...)
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  if not S[what] then S[what] = true log('E', logTag, what .. ' failed: ' .. tostring(a)) end
end
local function slash(path) return path:sub(1, 1) == '/' and path or '/' .. path end
local function isFile(path) return type(path) == 'string' and FS:fileExists(slash(path)) and true or false end
local function read(path) return isFile(path) and jsonReadFile(slash(path)) or nil end
local function translated(id, fallback)
  local s = type(id) == 'string' and _tr and _tr(id) or nil
  return type(s) == 'string' and s ~= '' and s or fallback
end

local names = {}
-- name of the car, its version, hp, kg, what it is really worth, its picture. file: of its configuration
local function facts(model, file)
  local key = model .. (file or '')
  if names[key] then return names[key] end
  local info = read('/vehicles/' .. model .. '/info.json')
  info = type(info) == 'table' and info or {}
  local own, config = nil, type(file) == 'string' and file:match('^/?(vehicles/.-)%.pc$')
  if config then own = read(config:gsub('/([^/]+)$', '/info_%1') .. '.json') end
  own = type(own) == 'table' and own or {}
  local f = {name = (type(info.Brand) == 'string' and info.Brand .. ' ' or '') .. (translated(info.Name, info.Name) or model), version = translated(own.Configuration, own.Configuration),
    hp = tonumber(own.Power), kg = tonumber(own.Weight), value = tonumber(own.Value), drive = own.Drivetrain}
  for _, end_ in ipairs({'.jpg', '.png'}) do if config and not f.picture and isFile(config .. end_) then f.picture = slash(config) .. end_ end end
  if not f.picture and isFile('/vehicles/' .. model .. '/default.jpg') then f.picture = '/vehicles/' .. model .. '/default.jpg' end
  names[key] = f
  return f
end
M.facts = function(model, file) return safely('Reading about a car', facts, model, file) or {name = model} end

---------------------------------------------------------------------------------------------------
-- What a car is made of
---------------------------------------------------------------------------------------------------

function M.bodyFile(save, id) return FOLDER .. tostring(save):match('([^/]+)%.json$') .. '_' .. id .. '.json' end

-- all parts and the paint of the car with this object id, as the game can make it again
function M.describe(id)
  local veh, data = getObjectByID(id), core_vehicle_manager.getVehicleData(id)
  local config = data and data.config
  if not veh or not config then return end
  local parts = config.partsTree and core_vehicle_partmgmt.partsTreeToPartsMap(config.partsTree) or config.parts
  local model = veh:getJBeamFilename()
  if type(parts) ~= 'table' or not next(parts) then return {model = model, file = config.partConfigFilename} end
  return {model = model, file = config.partConfigFilename, parts = parts, vars = config.vars, paints = config.paints, licenseName = config.licenseName}
end

local function keep(c) -- the car he drives now goes into its file
  local id = o and o.id()
  if not id or not c then return end
  local d = M.describe(id)
  if not d or d.model ~= c.model then return end
  c.file = type(d.file) == 'string' and d.file:find('%.pc$') and d.file or c.file
  c.fuel = o.fuel()
  jsonWriteFile(M.bodyFile(o.file(), c.id), d, false, nil, true)
end

-- {model, options} for core_vehicles
function M.vehicle(c, save)
  if not FS:directoryExists('/vehicles/' .. c.model) then return end
  local d = read(M.bodyFile(save, c.id))
  if type(d) == 'table' and d.model == c.model and type(d.parts) == 'table' and next(d.parts) then
    local f = {parts = d.parts, vars = d.vars, paints = d.paints, licenseName = d.licenseName}
    if isFile(d.file) then f.partConfigFilename = d.file end
    return {c.model, {config = f}}
  end
  if isFile(c.file) then return {c.model, {config = slash(c.file)}} end
  return {c.model, {}}
end

---------------------------------------------------------------------------------------------------
-- Which car it is
---------------------------------------------------------------------------------------------------

local function free() local p = o and o.purse() return not p or p.free or false end
function M.current() return book and not free() and rules.current(book) or nil end
function M.level() return rules.level(M.current()) end
function M.book() return book end

local function changed() -- everything that is saved with the money
  local p = o and o.purse()
  if p then p.cars, p.dirty = {list = book.list, now = book.now, last = book.last}, true end
end

local function newCar(id, loose)
  local d = M.describe(id) or {model = getObjectByID(id):getJBeamFilename()}
  local file = type(d.file) == 'string' and d.file:find('%.pc$') and d.file or nil
  local f = M.facts(d.model, file)
  return rules.add(book, {model = d.model, name = f.name, file = file, picture = f.picture, hp = f.hp, kg = f.kg, paid = 0, loose = loose})
end

local function drop(save, id)
  local path = '/' .. M.bodyFile(save, id)
  if FS:fileExists(path) then FS:removeFile(path) end
end
-- a new game begins in this save: its cars must not get the parts of the old ones
function M.wipe(save)
  local start = M.bodyFile(save, ''):gsub('%.json$', '')
  for _, path in ipairs(FS:findFiles('/' .. FOLDER, '*.json', 0, false, false) or {}) do
    local id = tostring(path):match('([^/]+)$'):match('^' .. start:match('([^/]+)$') .. '(%d+)%.json$')
    if id then drop(save, id) end
  end
end

-- He sits in this car now. Returns its entry, and how full its tank was in the save when it has just come from there (else nil)
function M.entered(id)
  if not book or free() or not id then return end
  local veh = getObjectByID(id)
  if not veh then return end
  if M.swapping then objects[id] = book.now return end
  local c, saved = objects[id] and rules.get(book, objects[id]), not S.begun
  if not c and not S.begun then -- the first one: that is the one from the save, unless it could not be made any more
    local now = rules.current(book)
    c = now and now.model == veh:getJBeamFilename() and now or nil
    if not c then for _, mine in ipairs(book.list) do if mine.model == veh:getJBeamFilename() and not mine.loose then c = mine break end end end -- another one of his
    if not c then c = newCar(id, false) end
  end
  if not c then
    c = newCar(id, true)
    rules.hotter(c, 6) -- not one of his: it is on a list somewhere
  end
  S.begun = true
  objects[id] = c.id
  local gone = rules.drive(book, c.id)
  if gone then -- a car he only took: nobody will ask for it again
    for obj, n in pairs(objects) do if n == gone.id then objects[obj] = nil end end
    drop(o.file(), gone.id)
  end
  S.told = rules.level(c)
  changed()
  return c, saved and c.fuel or nil
end
-- what is in its tank now, for the save
function M.tank(full) local c = M.current() if c then c.fuel = full end end

function M.start(options)
  o, S, objects = options, {}, {}
  local p = o.purse()
  book = p and not p.free and rules.new(p.cars) or nil
end
function M.stop() safely('Keeping the car', keep, M.current()) o, book, S, objects = nil, nil, {}, {} end

---------------------------------------------------------------------------------------------------
-- Its heat
---------------------------------------------------------------------------------------------------

function M.offence(weight) local c = M.current() if c then rules.offence(c, weight) changed() end end
function M.over(how, heat) local c = M.current() if c then rules.over(c, how, heat) changed() end end

-- on: a chase, with this heat; unseen: s since they saw him
function M.update(dt, on, heat, unseen)
  local c = M.current()
  if not c then return end
  if on then rules.chase(c, heat or 1, unseen, dt) end
  rules.cool(book, not on, dt)
  local level = rules.level(c)
  if level > (S.told or 0) and level >= 2 and (S.told or 0) < 2 and not on then o.say('The police know this car now. New plates or new paint help', 'bad') S.told = level
  elseif level < (S.told or 0) or level > (S.told or 0) and (S.told or 0) >= 2 then S.told = level end
  S.save = (S.save or 0) + dt
  if S.save > 20 then S.save = 0 changed() end
end

-- new paint at the garage: words about what it did, or nil
function M.painted()
  local c = M.current()
  if not c or c.points <= 0 then return end
  local off = rules.renew(c, 'paint')
  changed()
  return off > 0 and string.format('Car heat down to %d', rules.level(c)) or 'The police have not seen the last colour yet, so this one changes nothing'
end

-- the crew: how many he owns, which one comes next, and what they do to the heat
function M.count() return book and rules.count(book) or 0 end
function M.points() local c = M.current() return c and c.points or 0 end
function M.cool(points) local c = M.current() if c then c.points, c.plate = math.max(0, c.points - points), 0 changed() end end
function M.forget(part) local c = M.current() if c then c.points = c.points * part changed() end end
function M.nextCar()
  if free() or not book then return end
  local best
  for _, c in ipairs(book.list) do if c.id ~= book.now and not c.loose and (not best or c.points < best.points) then best = c end end -- the one the police know least
  return best and best.id
end
function M.words() -- for the row in the garage, nil when there is no garage of his own
  if free() or not book then return end
  local n = rules.count(book)
  return n == 1 and '1 car, and cars for sale' or n .. ' cars, and cars for sale'
end

local out = {}
function M.fields()
  local c = M.current()
  if not c or c.points < 1 then return end
  out.level, out.part, out.name = rules.level(c), math.floor(rules.part(c) * 50) / 50, rules.name(rules.level(c))
  return out
end

---------------------------------------------------------------------------------------------------
-- The garage. Both make the lists for the screen, see deck.lua
---------------------------------------------------------------------------------------------------

local function round(v, to) return math.floor(v / to + 0.5) * to end
function M.papers(c) -- what it costs to keep a car that was taken
  local v = M.facts(c.model, c.file).value or 30000
  return math.max(600, round(v ^ 1.3 / 400, 50))
end
function M.worth(c)
  local paid = c.paid
  if paid <= 0 then for _, s in ipairs(M.SALE) do if s[1] == c.model and (c.file or ''):find('/' .. s[2] .. '.pc', 1, true) then paid = s[3] end end end
  return round((paid > 0 and paid or 1600) * M.SELL, 50)
end

local function strength(hp, kg, drive) -- the lines under the name
  local rows = {}
  if hp then rows[#rows + 1] = {'Power', string.format('%d hp', math.floor(hp))} end
  if kg then rows[#rows + 1] = {'Weight', string.format('%d kg', math.floor(kg))} end
  if drive then rows[#rows + 1] = {'Drive', tostring(drive)} end
  return rows
end
local function bars(hp, kg) -- how strong it is for its weight, and how nimble
  if not hp or not kg then return end
  local r = hp / kg * 1000
  return {{'Speed', math.max(0.06, math.min(1, (r - 60) / 460))}, {'Agility', math.max(0.06, math.min(1, (2200 - kg) / 1250))}}
end

local function cardOf(c, here)
  local f, level = M.facts(c.model, c.file), rules.level(c)
  return {id = 'car' .. c.id, name = c.name or f.name, line = f.version, picture = c.picture or f.picture, rows = strength(c.hp or f.hp, c.kg or f.kg, f.drive), bars = bars(c.hp or f.hp, c.kg or f.kg),
    heat = level, heatPart = rules.part(c), heatName = rules.name(level), tag = c.loose and 'Not yours yet' or here and 'You drive this one' or nil, actions = {}}
end

-- for the title screen: the cars of a save that does not run, and the change to another one of them. saved = the wallet's cars
function M.cards(saved)
  local b, out = rules.new(saved), {}
  for _, c in ipairs(b.list) do
    local there = FS:directoryExists('/vehicles/' .. c.model)
    out[#out + 1] = cardOf(c, c.id == b.now)
    out[#out].actions = {{id = 'play', text = c.id == b.now and 'Go on' or 'Drive this one', off = not there and 'Not installed any more' or nil}}
  end
  return out
end
-- before: the car that is saved with the place. Returns the new list for the wallet, the car {model, file}, and what it is made of (or nil)
function M.choose(saved, id, file, before)
  local b = rules.new(saved)
  local c, now = rules.get(b, id), rules.current(b)
  if not c or not FS:directoryExists('/vehicles/' .. c.model) then return end
  if now and now ~= c and not now.loose and before and before.model == now.model and before.config then
    local f = before.config
    jsonWriteFile(M.bodyFile(file, now.id), {model = now.model, file = f.partConfigFilename, parts = f.parts, vars = f.vars, paints = f.paints, licenseName = f.licenseName}, false, nil, true)
  end
  if now ~= c then rules.drive(b, c.id) end
  local d = read(M.bodyFile(file, c.id))
  d = type(d) == 'table' and d.model == c.model and type(d.parts) == 'table' and next(d.parts) and d or nil
  return {list = b.list, now = b.now, last = b.last}, c, d
end

function M.garagePage(repair)
  local cards, p = {}, o.purse()
  repair = math.min(math.floor(p.money), repair or 0)
  local at = 1
  for i, c in ipairs(book.list) do
    local here, level = c.id == book.now, rules.level(c)
    if here then at = i end
    local card = cardOf(c, here)
    local function add(id, text, price, off) card.actions[#card.actions + 1] = {id = id, text = text, price = price, off = off or price and price > p.money and 'Not enough money' or nil} end
    if c.loose then add('keep', 'Keep it', M.papers(c), rules.full(book) and 'The garage is full' or nil)
    elseif not here then add('drive', 'Drive it', repair > 0 and repair or nil) if repair > 0 then card.note = 'The price is for the repair of the car you leave here' end end
    if c.points > 0 then
      local help = rules.helps(c, 'plate')
      add('plates', 'New plates', rules.platePrice(c), help <= 0 and 'They do not know these plates yet' or nil)
      if help > 0 then card.after = math.floor((c.points - help) / 10) end
    end
    if not here and not c.loose then card.actions[#card.actions + 1] = {id = 'sell', text = 'Sell it', gain = M.worth(c), sure = true} end
    cards[#cards + 1] = card
  end
  cards[#cards + 1] = {id = 'buy', name = 'Buy a car', line = string.format('%d of %d places taken', rules.count(book), rules.MOST), icon = 'plus', rows = {},
    actions = {{id = 'shop', text = 'See what is for sale', off = rules.full(book) and 'The garage is full' or nil}}}
  return {title = 'Your cars', sub = 'Every car has its own heat. The police recognise a hot one, and chases in it start harder.', cards = cards, at = at}
end

function M.shopPage()
  local cards, p, at = {}, o.purse(), 1
  for _, s in ipairs(M.SALE) do
    local file = '/vehicles/' .. s[1] .. '/' .. s[2] .. '.pc'
    if isFile(file) then
      local f = M.facts(s[1], file)
      if s[3] <= p.money then at = #cards + 1 end -- it opens at the best one he can pay
      cards[#cards + 1] = {id = s[1] .. '/' .. s[2], name = f.name, line = f.version, picture = f.picture, rows = strength(f.hp, f.kg, f.drive), bars = bars(f.hp, f.kg), dim = s[3] > p.money or nil,
        actions = {{id = 'take', text = 'Buy it', price = s[3], sure = true, off = s[3] > p.money and string.format('$%d more needed', math.ceil(s[3] - p.money)) or rules.full(book) and 'The garage is full' or nil}}}
    end
  end
  return {title = 'Cars for sale', sub = 'A new car is unknown to the police.', cards = cards, at = at}
end

-- Another car takes the place of this one, behind the black screen. Returns the object id of the new one
function M.swap(id)
  local c = book and rules.get(book, id)
  if not c or c.id == book.now then return end
  safely('Keeping the car', keep, rules.current(book))
  local v = M.vehicle(c, o.file())
  if not v then return end
  for obj, n in pairs(objects) do -- it may still stand somewhere on the road
    local veh = n == c.id and obj ~= o.id() and getObjectByID(obj)
    if veh then veh:delete() end
  end
  objects = {}
  M.swapping = true
  local before = book.now
  local gone = rules.drive(book, c.id)
  if gone then drop(o.file(), gone.id) end
  local ok, err = pcall(core_vehicles.replaceVehicle, v[1], v[2])
  local veh = getPlayerVehicle(0)
  if not ok or not veh or veh:getJBeamFilename() ~= c.model then
    log('E', logTag, 'The other car did not come: ' .. tostring(err))
    book.now, M.swapping = rules.get(book, before) and before or book.now, false
    return
  end
  S.told = rules.level(c)
  objects[veh:getID()] = c.id
  o.fresh(veh:getID(), c.fuel)
  c.fuel, M.swapping = nil, false
  changed()
  return veh:getID()
end

-- what the screen asks for. pay(amount) -> true. Returns true, or 'swap', id when the car has to be changed now, or 'shop'
function M.room() return book ~= nil and not rules.full(book) end
-- a car he won. points: of the heat it brings along. worth: dollars it counts as paid
function M.gain(model, config, worth, points)
  if not M.room() then return end
  local file = '/vehicles/' .. model .. '/' .. config .. '.pc'
  local f = M.facts(model, file)
  local new = rules.add(book, {model = model, name = f.name, file = file, picture = f.picture, hp = f.hp, kg = f.kg, paid = worth})
  rules.hotter(new, points)
  changed()
  return new.id
end

function M.act(card, action, pay)
  if action == 'shop' then return 'shop' end
  local id = tonumber(tostring(card):match('^car(%d+)$'))
  local c = id and rules.get(book, id)
  if action == 'take' then
    for _, s in ipairs(M.SALE) do
      if s[1] .. '/' .. s[2] == card and not rules.full(book) and pay(s[3]) then
        local file = '/vehicles/' .. s[1] .. '/' .. s[2] .. '.pc'
        local f = M.facts(s[1], file)
        local new = rules.add(book, {model = s[1], name = f.name, file = file, picture = f.picture, hp = f.hp, kg = f.kg, paid = s[3]})
        changed()
        return 'bought', new.id
      end
    end
    return false
  end
  if not c then return false end
  if action == 'drive' then return 'swap', id end
  if action == 'keep' and c.loose and not rules.full(book) and pay(M.papers(c)) then c.loose, c.paid = nil, M.papers(c) changed() return true end
  if action == 'plates' and rules.helps(c, 'plate') > 0 and pay(rules.platePrice(c)) then rules.renew(c, 'plate') S.told = nil changed() return true end
  if action == 'sell' and id ~= book.now and not c.loose then
    local p = o.purse()
    p.money = p.money + M.worth(c)
    rules.remove(book, id)
    FS:removeFile('/' .. M.bodyFile(o.file(), id))
    changed()
    return true
  end
  return false
end

return M
