-- Beam for Speed as a game of its own: from the main menu into the city and back. The title screen (ui/ui-vue/mods/beamforspeedmenu) asks
-- here what is saved and says what to start; this file loads the map with the right car, puts it at a garage, starts the mode and saves
-- where everything is. Money and everything while driving belong to main.lua. The rules are in lib/career.lua.
-- Two modes: 'career' with three saves, and 'freeplay': any car, any map, nothing is saved but what was chosen last.
-- Console: beamforspeed_career.enter()   beamforspeed_career.leave()

local M = {}

local rules = require('/lua/ge/extensions/beamforspeed/lib/career')
local owned = require('/lua/ge/extensions/beamforspeed/owned')
local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')

local logTag = 'beamforspeed_career'
local SCREEN = 'menu.beamforspeed'   -- the route of the title screen
local TAB = 'beamforspeed'           -- our page in the pause menu
local CARD = '/ui/ui-vue/mods/beamforspeedmenu/'
local SAVE_EVERY, LOOK_EVERY = 30, 1 -- s
local LOAD_MOST = 25                 -- s of drawn frames without the map: then loading has failed (the loading itself is one single frame)
local SHOWN = 1.5                    -- s the title screen has to stay before we believe that it stays

local run                            -- the running game: {slot, map, phase = 'loading' | 'driving', ...}
local options                        -- settings/beamforspeed/options.json: {debug, mode, free = {map, model, config, rules}}
local tabIn = 0                      -- s until our page is put into the pause menu, nil = it is there
local fleet, fleetSince              -- the models for the list of all cars, in order; since when the game reads them
local message                        -- what the title screen has to say when it opens the next time
local wantScreen, shownFor = false   -- after leaving: the title screen shall open instead of the main menu
local troubles = {}

-- One line per kind of trouble. Returns what fn returned, or nil
local function try(what, fn, ...)
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  if not troubles[what] then troubles[what] = true log('E', logTag, what .. ' failed: ' .. tostring(a)) end
end

local function main() return beamforspeed_main end
local function isFile(path) return path ~= nil and FS:fileExists(path) and true or false end
local function slash(path) return path and (path:sub(1, 1) == '/' and path or '/' .. path) end
local function read(path) return isFile(path) and try('Reading ' .. path, jsonReadFile, path) or nil end
local function write(path, data) return try('Writing ' .. path, jsonWriteFile, path, data, true, nil, true) and true or false end

-- main.lua has to say which file it uses. One that cannot do that writes into the first save, whatever we ask for
local function slotCount() return main() and main().saveFile and rules.SLOTS or 1 end

local function getOptions()
  if not options then options = rules.options(read(rules.OPTIONS_FILE)) end
  return options
end
local function keepOptions() return write(rules.OPTIONS_FILE, getOptions()) end

local function readSlot(n) return rules.slot(n, read(rules.moneyFile(n)), read(rules.placeFile(n)), isFile(rules.moneyFile(n))) end

---------------------------------------------------------------------------------------------------
-- Maps and cars of the game
---------------------------------------------------------------------------------------------------

local function level(name) return name and try('Looking for a map', core_levels.getLevelByName, name) or nil end

local function translated(id, fallback)
  local s = type(id) == 'string' and _tr and _tr(id) or nil
  return type(s) == 'string' and s ~= '' and s or fallback
end

local function levelTitle(l) return translated(l.title, l.levelName) end

local function maps()
  local list = {}
  for _, l in ipairs(try('The list of maps', core_levels.getList) or {}) do
    if type(l) == 'table' and type(l.levelName) == 'string' then
      list[#list + 1] = {name = l.levelName, title = levelTitle(l), picture = type(l.previews) == 'table' and slash(l.previews[1]) or nil,
        mod = l.modID and (l.modTitle or l.modName or 'mod') or nil, hidden = l.isAuxiliary and true or false, noTraffic = l.supportsTraffic == false}
    end
  end
  return rules.maps(list, read(rules.MAPS_FILE))
end

local function modelThere(model) return type(model) == 'string' and model:find('^[%w_%-%.]+$') ~= nil and FS:directoryExists('/vehicles/' .. model) and true or false end

local function carName(model)
  local info = read('/vehicles/' .. model .. '/info.json')
  local name = type(info) == 'table' and ((type(info.Brand) == 'string' and info.Brand .. ' ' or '') .. translated(info.Name, '')) or ''
  return name ~= '' and name or model
end

-- the picture of a car: of its configuration, else of the model
local function carPicture(model, file)
  local own = type(file) == 'string' and file:match('^(.*)%.pc$')
  if own and isFile(slash(own) .. '.jpg') then return slash(own) .. '.jpg' end
  if own and isFile(slash(own) .. '.png') then return slash(own) .. '.png' end
  local default = '/vehicles/' .. model .. '/default.jpg'
  return isFile(default) and default or nil
end

local function ourPicture(id) -- our own render of a first car
  local file = '/ui/modules/apps/BeamForSpeedStyle/pictures/car_' .. id .. '.jpg'
  return isFile(file) and file or nil
end

local function configFile(c) return '/vehicles/' .. c.model .. '/' .. c.config .. '.pc' end

local function startCars()
  local out = {}
  for _, c in ipairs(rules.CARS) do
    if isFile(configFile(c)) then
      local f = rules.figures(c, read('/vehicles/' .. c.model .. '/info_' .. c.config .. '.json'))
      out[#out + 1] = {id = c.id, name = c.name, text = c.text, picture = ourPicture(c.id) or carPicture(c.model, configFile(c)), hp = f.hp, drive = f.drive, kg = f.kg, bars = rules.bars(f)}
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------
-- All cars, for freeplay. Reading them takes the game some seconds the first time; it has a way to do that in small steps, the one its own
-- vehicle selector uses
---------------------------------------------------------------------------------------------------

local FLEET_LONGEST, PORTION = 90, 16 -- s, models per answer

local clock = os.clockhp or os.clock
-- the game reads something in small steps now. Whoever asks for a map or a car meanwhile would break that
local function reading()
  local loader = util_asyncBulkLoader
  return loader and loader.isLoading and loader.isLoading() and not (fleetSince and clock() - fleetSince > FLEET_LONGEST) and true or false
end

local function pictureEnd(path, model) return type(path) == 'string' and path:lower():find('/vehicles/' .. model:lower() .. '/', 1, true) and path:match('%.(%a+)$') or nil end

-- true when the game knows all cars
local function readCars()
  local cars = core_vehicles
  if cars.isModelListLoaded and cars.isModelListLoaded() then return true end
  if not fleetSince then fleetSince = clock() end
  if reading() then return false end
  if not cars.isModelsDataLoaded() then
    if not util_asyncBulkLoader then extensions.load('util_asyncBulkLoader') end
    if util_asyncBulkLoader then util_asyncBulkLoader.loadVehicles() return false end
  end
  local from = clock() -- the files are read, some models are not worked out yet: a few at a time
  for name in pairs(cars.getModelsData()) do
    cars.getModel(name)
    if clock() - from > 0.03 then return false end
  end
  return true
end

local function listCars()
  local out = {}
  for name in pairs(core_vehicles.getModelsData()) do
    local e = core_vehicles.getModel(name)
    local m = e and e.model
    local kind = m and not m.missingJbeamFiles and e.configs and rules.kind(m.Type, m.isAuxiliary)
    if kind then out[#out + 1] = {key = name, kind = kind, name = rules.fullName(m.Brand, m.Name)} end
  end
  table.sort(out, function(a, b)
    local x, y = a.name:lower(), b.name:lower()
    if x ~= y then return x < y end
    return a.key < b.key
  end)
  return out
end

local OFFICIAL = 'BeamNG - Official'
-- What the player built on a car is found under the version it was built from too: an Ardente is a Vivace for the game, only its parts say so.
-- names: words of the names of the versions that come with the game. Returns those that many of its parts carry
local function builtFrom(model, key, names)
  local text = readFile and readFile(configFile({model = model, config = key}))
  if type(text) ~= 'string' then return end
  local count, out, most = {}, {}, 0
  for word in text:lower():gmatch('%a+') do if names[word] then count[word] = (count[word] or 0) + 1 most = math.max(most, count[word]) end end
  for word, n in pairs(count) do if n >= 8 and n * 2 >= most and not tostring(model):lower():find(word, 1, true) then out[#out + 1] = word end end
  table.sort(out)
  return out[1] and table.concat(out, ' ') or nil
end

local function describeModel(f)
  local e = core_vehicles.getModel(f.key)
  local out = {k = f.key, t = f.kind, name = f.name, c = {}}
  local official, from = false, nil
  local picture = pictureEnd(e.model.preview, f.key) and e.model.preview or nil
  for key, c in pairs(e.configs) do
    if type(c) == 'table' and not c.isAuxiliary then
      local v = {k = tostring(key), n = tostring(c.Configuration or key), p = pictureEnd(c.preview, f.key), hp = tonumber(c.Power) and math.floor(tonumber(c.Power)) or nil, tag = rules.tag(c['Config Type'])}
      if c.modID then v.mod, from = true, from or tostring(c.Source) elseif c.Source == 'Custom' then v.own = true elseif c.Source == OFFICIAL then official = true end
      if not picture and v.p then picture = c.preview end
      out.c[#out.c + 1] = v
    end
  end
  local names
  for _, v in ipairs(out.c) do
    if v.own then
      if not names then
        names = {}
        for _, o in ipairs(out.c) do if not o.own then for word in o.n:lower():gmatch('%a%a%a%a+') do names[word] = true end end end
      end
      v.s = try('Reading a car of the player', builtFrom, f.key, v.k, names)
    end
  end
  table.sort(out.c, function(a, b)
    local x, y = a.n:lower(), b.n:lower()
    if x ~= y then return x < y end
    return a.k < b.k
  end)
  out.pic, out.mod = picture, not official and from or nil
  return out
end

-- A portion of the list, from = number of the first model. {ready = false, part = 0..1} while the game still reads; next = where to go on, or nil
M.cars = function(from)
  if not core_vehicles then return {text = 'no cars'} end
  from = math.max(1, math.floor(tonumber(from) or 1))
  local known = false
  local ok = try('Reading all cars', function()
    known = readCars()
    if known then
      fleetSince = nil
      if not fleet or from == 1 then fleet = listCars() end -- a mod may have come or gone
    end
    return true
  end)
  if not ok or fleetSince and clock() - fleetSince > FLEET_LONGEST then fleetSince = nil return {text = 'The cars could not be read.'} end
  if not known then local t = clock() - (fleetSince or clock()) return {ready = false, part = t / (t + 6)} end
  local out = {}
  for i = from, math.min(#fleet, from + PORTION - 1) do out[#out + 1] = try('Reading the car ' .. fleet[i].key, describeModel, fleet[i]) end
  return {ready = true, models = out, total = #fleet, next = from + PORTION <= #fleet and from + PORTION or nil}
end

-- what freeplay starts with, as the title screen shows it. What is gone is replaced
local function freeChoice()
  local f, out = getOptions().free, {}
  local l = level(f.map)
  out.map, out.rules = l and l.levelName or nil, f.rules
  local model, config = f.model, f.config
  if not modelThere(model) or config and not isFile(configFile({model = model, config = config})) then
    model = nil
    for _, c in ipairs(rules.CARS) do if isFile(configFile(c)) then model, config = c.model, c.config break end end
  end
  if model then
    local info = config and read('/vehicles/' .. model .. '/info_' .. config .. '.json')
    out.model, out.config, out.car = model, config, carName(model)
    out.version = type(info) == 'table' and translated(info.Configuration, info.Configuration) or config
    if type(out.version) ~= 'string' then out.version = config end
    out.carPicture = carPicture(model, config and configFile({model = model, config = config}))
  end
  return out
end

-- What to spawn for a save: {model, options} for the game, and whether it is another car than the saved one
local function vehicleOf(c)
  if c and modelThere(c.model) then
    if c.config then
      local f = {parts = c.config.parts, vars = c.config.vars, paints = c.config.paints, licenseName = c.config.licenseName}
      if isFile(slash(c.config.partConfigFilename)) then f.partConfigFilename = c.config.partConfigFilename end
      return {c.model, {config = f}}
    end
    local file = c.file
    if type(file) == 'string' and file:sub(1, 1) == '{' then -- the car was already spawned from a table of parts once
      local t = try('Reading the parts of the car', deserialize, file)
      if type(t) == 'table' and type(t.parts) == 'table' then return {c.model, {config = t}} end
    elseif isFile(slash(file)) then return {c.model, {config = file}} end
    return {c.model, {}}
  end
  for _, s in ipairs(rules.CARS) do if isFile(configFile(s)) then return {s.model, {config = s.config}}, c ~= nil end end
end

---------------------------------------------------------------------------------------------------
-- What the title screen shows
---------------------------------------------------------------------------------------------------

local function control(action, fallback)
  local c = core_input_bindings and try('Reading the keys', core_input_bindings.getControlForAction, action)
  return type(c) == 'string' and c or fallback
end

local function slotList()
  local slots, all = {}, {}
  for n = 1, slotCount() do
    local s = readSlot(n)
    all[n] = s
    local out = {n = n, state = s.state}
    if s.wallet then
      local p, st = s.place, s.wallet.stats
      out.money, out.heat, out.escaped, out.busted, out.jobs = math.floor(s.wallet.money), st.bestHeat, st.escaped, st.busted, st.jobs
      out.time = p and p.playTime > 0 and rules.clock(p.playTime) or nil
      out.day = p and p.savedAt > 0 and os.date('%d %b, %H:%M', p.savedAt) or nil
      if s.car then
        if modelThere(s.car.model) then out.car, out.carPicture = s.car.name or carName(s.car.model), carPicture(s.car.model, s.car.picture or s.car.file)
        else out.car, out.note = s.car.name or s.car.model, 'This car is not installed any more. You get a start car instead.' end
      end
      if type(s.wallet.cars) == 'table' and type(s.wallet.cars.list) == 'table' and #s.wallet.cars.list > 1 then out.cars = try('The cars of a save', owned.cards, s.wallet.cars) end
      local l = level(s.map)
      if l then out.map, out.mapTitle, out.mapPicture = l.levelName, levelTitle(l), type(l.previews) == 'table' and slash(l.previews[1]) or nil
      elseif s.map then out.note = 'The map "' .. s.map .. '" is not installed any more. Pick another one.' end
      if s.state == 'rescued' then out.note = 'The save file was damaged. This is the last good copy.' end
    elseif s.state == 'broken' then out.note = 'This save cannot be read.' end
    slots[n] = out
  end
  return slots, rules.last(all)
end

M.state = function()
  if reading() then return {wait = true} end -- the game reads its cars, the list of maps has to wait for that
  local slots, last = slotList()
  local all, free = maps(), freeChoice()
  if not free.map and all[1] then free.map = all[1].name end
  local text = message
  message = nil
  return {slots = slots, last = last, mode = getOptions().mode, free = free, maps = all, cars = startCars(), message = text, start = wallet.START,
    keys = {action = control('beamforspeed_action', 't'), nitrous = control('beamforspeed_nitrous', 'g'), power = control('beamforspeed_power', 'y'), nextPower = control('beamforspeed_nextPower', 'u'), control = control('beamforspeed_control', ']'), nextControl = control('beamforspeed_nextControl', '['), window = control('beamforspeed_window', 'k')}}
end

---------------------------------------------------------------------------------------------------
-- Saving
---------------------------------------------------------------------------------------------------

-- the car with all its parts and paint, as the game can spawn it again
local function describeCar(id)
  local veh, data = getObjectByID(id), core_vehicle_manager.getVehicleData(id)
  local config = data and data.config
  if not veh or not config then return end
  local model = veh:getJBeamFilename()
  local parts = config.partsTree and core_vehicle_partmgmt.partsTreeToPartsMap(config.partsTree) or config.parts
  if type(parts) ~= 'table' or not next(parts) then return {model = model} end
  if not run.names[model] then run.names[model] = carName(model) end -- read once, not at every save
  return {model = model, name = run.names[model], picture = config.partConfigFilename,
    config = {partConfigFilename = config.partConfigFilename, parts = parts, vars = config.vars, paints = config.paints, licenseName = config.licenseName}}
end

local function look() -- where the player is, once per second
  local veh = getPlayerVehicle(0)
  if not veh then return end
  local p, d, u = veh:getPosition(), veh:getDirectionVector(), veh:getDirectionVectorUp()
  if rules.stands(u.z, p.x, p.y, p.z) then
    local a, b = run.pos, run.dir
    a[1], a[2], a[3], b[1], b[2], b[3], run.placed = p.x, p.y, p.z, d.x, d.y, d.z, true
  end
end

local function save()
  if not run or run.phase ~= 'driving' then return false end
  if run.mode == 'freeplay' then run.saveIn = SAVE_EVERY return true end -- nothing of it goes anywhere
  local money = main() and main().getSave() or run.money
  run.money = money
  local veh = getPlayerVehicle(0)
  run.car = veh and try('Saving the car', describeCar, veh:getID()) or run.car
  run.saveIn = SAVE_EVERY
  return write(rules.placeFile(run.slot), {version = rules.VERSION, map = run.map, rules = run.rules, pos = run.placed and run.pos or nil, dir = run.placed and run.dir or nil,
    car = run.car, playTime = math.floor(run.playTime), savedAt = os.time(), wallet = money})
end
M.save = function() return try('Saving', save) or false end

---------------------------------------------------------------------------------------------------
-- Into the game
---------------------------------------------------------------------------------------------------

-- Our tab is always there, with the options. on: a game of ours runs, its page comes first. on = nil: all away
local function pausePage(on)
  local menu = extensions.ui_pause_actions
  if not menu or not menu.registerModTab then return end
  menu.unregisterModTab(TAB)
  if on == nil then return end
  menu.registerModTab({id = TAB, label = 'Beam for Speed', icon = 'raceFlag', card2ComponentName = on and CARD .. 'KeysCard.vue' or nil})
  if on then menu.registerModButton({id = TAB .. '_game', tabId = TAB, label = 'Beam for Speed', icon = 'raceFlag', componentName = CARD .. 'PauseCard.vue'}) end
  menu.registerModButton({id = TAB .. '_options', tabId = TAB, label = 'Options', icon = 'adjust', componentName = CARD .. 'OptionsCard.vue'})
  tabIn = nil
  return true
end

local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end

-- to where the save says, or to a garage in a new game
local function placeCar()
  local veh = getPlayerVehicle(0)
  if not veh then return end
  local pos, dir
  if run.pos0 then pos, dir = vec3(run.pos0[1], run.pos0[2], run.pos0[3]), run.dir0 and vec3(run.dir0[1], run.dir0[2], run.dir0[3])
  else
    local p = rules.firstPlace(main() and main().getPlaces())
    if not p then return end -- a map without any: the start point of the map is good enough
    pos = vec3(p.x, p.y, p.z)
    local a, b = map.findClosestRoad(pos)
    local nodes = a and map.getMap().nodes
    local road = a and b and (nodes[a].pos + nodes[b].pos) / 2
    if road then dir = road - pos end -- it looks at the road
    if p.dx then -- and stands along the parking space: across it a wheel can be inside the wall of a house
      local side = road and (road.x - p.x) * p.dx + (road.y - p.y) * p.dy < 0 and -1 or 1
      dir = vec3(p.dx * side, p.dy * side, 0)
    end
  end
  if dir then dir.z = 0 end
  if not dir or dir:length() < 0.01 then dir = vec3(0, 1, 0) end
  dir:normalize()
  spawn.safeTeleport(veh, pos, quatFromDir(dir, vec3(0, 0, 1)), nil, nil, nil, nil, true)
end

-- the map is there and the car is in it, but the loading picture still covers everything
local function arrived()
  if not run or run.phase ~= 'loading' then server.fadeoutLoadingScreen() return end
  run.phase, run.showPlay = 'driving', true
  if map.load then try('Reading the roads', map.load) end -- the game does this only after us, but the garages and the traffic need them now
  try('Learning about the map', function()
    local known = read(rules.MAPS_FILE)
    known = type(known) == 'table' and known or {}
    local n = count(map.getMap().nodes)
    if n > 0 then known[run.map:lower()] = n end -- none at all means they were not read yet, and says nothing about the map
    write(rules.MAPS_FILE, known)
  end)
  local ok = try('Starting Beam for Speed', function() return main().start({file = run.file, mode = run.mode, rules = run.rules}) end)
  if not ok then run.failed = 'Beam for Speed could not start on this map.'
  else
    try('Placing the car', placeCar)
    try('Looking where the car is', look) -- leaving at once must not lose the place
    try('The page in the pause menu', pausePage, true)
  end
  server.fadeoutLoadingScreen() -- in any case, or the loading picture stays for ever
end

-- slot = nil: freeplay
local function begin(slot, mapName, vehicle, place, money, how)
  run = {slot = slot, mode = slot and 'career' or 'freeplay', rules = rules.rules(how), file = slot and rules.moneyFile(slot) or rules.FREE_FILE, map = mapName, phase = 'loading', waited = 0, playTime = place and place.playTime or 0, saveIn = 5, lookIn = 0,
    pos = {0, 0, 0}, dir = {0, 1, 0}, names = {}, money = money, car = place and place.car,
    pos0 = place and place.map and place.map:lower() == mapName:lower() and place.pos or nil}
  run.dir0 = run.pos0 and place.dir
  wantScreen, message = false, nil
  if getOptions().mode ~= run.mode then getOptions().mode = run.mode keepOptions() end -- the title screen offers it first the next time
  local ok, started = pcall(function()
    freeroam_freeroam.resetSpawningOptions()
    freeroam_freeroam.spawningOptionsHelper.trafficMode = 'disabled' -- the mode brings its own
    return freeroam_freeroam.startFreeroamByName(mapName, nil, nil, vehicle, arrived)
  end)
  if ok and started then return {ok = true} end
  if not ok then log('E', logTag, 'Starting the map failed: ' .. tostring(started)) end
  run = nil
  return {ok = false, text = 'This map could not be loaded.'}
end

local function refuse()
  if run then return {ok = false, text = 'A game is already running.'} end
  if reading() then return {ok = false, wait = true, text = 'The game still reads its cars.'} end
  if not main() then return {ok = false, text = 'Beam for Speed is not loaded. Restart the game.'} end
  if career_career and career_career.isActive() then return {ok = false, text = "Leave the game's own career first."} end
end

-- Goes on with a save. mapName: only when the save has none (or it is gone), or to move to another map
-- car: the id of another one of his cars, to start in that one
local function changeTo(slot, s, car)
  local id = tonumber(tostring(car):match('^car(%d+)$'))
  local cars, c, body = owned.choose(s.wallet.cars, id, rules.moneyFile(slot), s.place and s.place.car)
  if not cars then return false end
  s.wallet.cars, s.wallet.car = cars, {model = c.model, config = c.file}
  local money, place = wallet.data(s.wallet), read(rules.placeFile(slot)) or {version = rules.VERSION}
  place.wallet = money
  place.car = body and {model = c.model, name = c.name, picture = c.picture, config = {partConfigFilename = body.file, parts = body.parts, vars = body.vars, paints = body.paints, licenseName = body.licenseName}} or nil
  return write(rules.moneyFile(slot), money) and write(rules.placeFile(slot), place)
end

M.play = function(slot, mapName, car)
  local no = refuse()
  if no then return no end
  if not rules.goodSlot(slot) or slot > slotCount() then return {ok = false, text = 'There is no such save.'} end
  local s = readSlot(slot)
  if not s.wallet then return {ok = false, text = s.state == 'broken' and 'This save cannot be read. Start a new game in it.' or 'This save is empty.'} end
  local l = level(mapName or s.map)
  if not l then return {ok = false, needMap = true, text = s.map and 'The map of this save is gone. Pick another one.' or 'Pick a map to go on.'} end
  if s.state == 'rescued' then -- the copy becomes the save again, the damaged file is kept beside it
    if isFile(rules.moneyFile(slot)) then try('Keeping the damaged save', function() FS:copyFile(rules.moneyFile(slot), rules.asideFile(slot)) end) end
    if not write(rules.moneyFile(slot), wallet.data(s.wallet)) then return {ok = false, text = 'The save could not be repaired.'} end
  end
  if car then
    if not try('Changing the car', changeTo, slot, s, car) then return {ok = false, text = 'This car is not installed any more.'} end
    s = readSlot(slot)
  end
  local vehicle, other = vehicleOf(s.car)
  if not vehicle then return {ok = false, text = 'No car was found to start with.'} end
  local place = s.place or {playTime = 0}
  if other then place.car = nil end
  return begin(slot, l.levelName, vehicle, place, wallet.data(s.wallet), place.rules)
end

-- choice = {map, model, config, rules}: any car on any map. No save, no money
M.freeplay = function(choice)
  local no = refuse()
  if no then return no end
  choice = type(choice) == 'table' and choice or {}
  local l = level(choice.map)
  if not l then return {ok = false, needMap = true, text = 'This map is not installed. Pick another one.'} end
  if not modelThere(choice.model) then return {ok = false, text = 'This car is not installed. Pick another one.'} end
  local config = type(choice.config) == 'string' and isFile(configFile(choice)) and choice.config or nil
  local o = getOptions()
  o.free = {map = l.levelName, model = choice.model, config = config, rules = rules.rules(choice.rules)}
  o.mode = 'freeplay'
  keepOptions()
  return begin(nil, l.levelName, {choice.model, config and {config = configFile(o.free)} or {}}, nil, nil, o.free.rules)
end

-- The title screen has asked if that is all right. One copy is kept beside the saves
M.remove = function(slot)
  if run then return {ok = false, text = 'A game is running.'} end
  if not rules.goodSlot(slot) then return {ok = false, text = 'There is no such save.'} end
  for what, path in pairs({save = rules.moneyFile(slot), career = rules.placeFile(slot)}) do
    if isFile(path) then
      try('Keeping a copy of the save', function() FS:copyFile(path, rules.deletedFile(slot, what)) end)
      try('Deleting the save', function() FS:removeFile(path) end)
      if isFile(path) then return {ok = false, text = 'The save could not be deleted.'} end
    end
  end
  local slots, last = slotList()
  return {ok = true, slots = slots, last = last}
end

-- sure: the player has said yes to losing what is in the slot
M.newGame = function(slot, mapName, carId, sure)
  local no = refuse()
  if no then return no end
  if not rules.goodSlot(slot) or slot > slotCount() then return {ok = false, text = 'There is no such save.'} end
  local s = readSlot(slot)
  if s.state ~= 'empty' and not sure then return {ok = false, ask = true, text = 'This save will be lost.'} end
  local l, c = level(mapName), rules.startCar(carId)
  if not l then return {ok = false, needMap = true, text = 'This map is not installed.'} end
  if not c or not isFile(configFile(c)) then return {ok = false, text = 'This car is not installed.'} end
  if s.state == 'broken' then try('Keeping the damaged save', function() FS:copyFile(rules.moneyFile(slot), rules.asideFile(slot)) end) end
  try('The cars of the old save', owned.wipe, rules.moneyFile(slot))
  local fresh = wallet.data(wallet.new({car = {model = c.model, config = configFile(c):sub(2)}}))
  if not write(rules.moneyFile(slot), fresh) or not write(rules.placeFile(slot), {version = rules.VERSION, map = l.levelName, playTime = 0, savedAt = os.time(), wallet = fresh}) then
    return {ok = false, text = 'The save could not be written.'}
  end
  return begin(slot, l.levelName, {c.model, {config = c.config}}, nil, fresh)
end

-- the short way: the title screen, or right into the save played last
M.enter = function(slot)
  if slot then return M.play(slot) end
  if getMissionFilename() ~= '' then return {ok = false, text = 'Go to the main menu first.'} end
  try('Opening the title screen', function() extensions.ui_router.navigate(SCREEN) end)
  return {ok = true}
end

---------------------------------------------------------------------------------------------------
-- And back
---------------------------------------------------------------------------------------------------

-- the game's own vehicle selector was opened from our page: what is picked there is offered the next time
local function carNow()
  local veh = getPlayerVehicle(0)
  if not veh then return end
  local data = core_vehicle_manager.getVehicleData(veh:getID())
  local file = data and data.config and data.config.partConfigFilename
  local model = veh:getJBeamFilename()
  return model, type(file) == 'string' and file:match('([^/]+)%.pc$') or nil
end
local function watchCar()
  local model, config = carNow()
  if not model or model == run.carBefore[1] and config == run.carBefore[2] or model == 'unicycle' then return end
  run.carBefore = nil
  local f = getOptions().free
  if modelThere(model) then f.model, f.config = model, config keepOptions() end
end

local function finish() -- the game is over, whoever ended it
  if not run then return end
  M.save()
  try('The page in the pause menu', pausePage, false)
  run = nil
end

local function toScreen(text)
  message, wantScreen, shownFor = text, true, nil
  returnToMainMenu() -- the title screen is opened by our tile as soon as the main menu is there, see wants()
end

M.leave = function()
  if not run then return false end
  M.save()
  try('Stopping Beam for Speed', function() if main() then main().stop() end end)
  toScreen()
  return true
end

-- asked by our tile when the main menu opens. True: the title screen shall open now
M.wants = function() return wantScreen and getMissionFilename() == '' end
M.shown = function() shownFor = 0 end                             -- the title screen is there
M.gone = function(byPlayer) shownFor = nil if byPlayer then wantScreen = false end end

local function loadingFailed()
  local text = 'The map "' .. run.map .. '" could not be loaded.'
  log('W', logTag, text)
  run = nil
  toScreen(text)
  -- a map that breaks off leaves these two behind, and with them the loading picture
  for _, tag in ipairs({'worldReadyState', 'server.lua'}) do
    if core_gamestate.getLoadingStatus(tag) then core_gamestate.requestExitLoadingScreen(tag) end
  end
end

local function update(dt)
  if shownFor and not core_gamestate.loading() then -- at the end of the loading picture the game opens its main menu once more
    shownFor = shownFor + dt
    if shownFor > SHOWN then shownFor, wantScreen = nil, false end
  end
  if not run then return end
  if run.phase == 'loading' then
    run.waited = run.waited + math.min(dt, 0.1) -- the frame that loads the map is a long one and does not count
    if run.waited > LOAD_MOST then loadingFailed() end
    return
  end
  if run.failed then
    local text = run.failed
    finish()
    return toScreen(text)
  end
  if main() and not main().isOn() then -- switched off in its window: then this is an ordinary free drive from now on
    try('The page in the pause menu', pausePage, false)
    M.save()
    run = nil
    return
  end
  run.playTime, run.lookIn, run.saveIn = run.playTime + dt, run.lookIn - dt, run.saveIn - dt
  if run.lookIn <= 0 then
    run.lookIn = LOOK_EVERY
    try('Looking where the car is', look)
    if run.carBefore then try('Looking which car it is', watchCar) end
  end
  if run.saveIn <= 0 and not (beamforspeed_tuning and beamforspeed_tuning.isOpen()) then M.save() end -- in the garage it wears parts that are not paid for
end

M.onUpdate = function(dtReal)
  if tabIn then
    tabIn = tabIn - dtReal
    if tabIn <= 0 then tabIn = 2 try('The page in the pause menu', pausePage, run ~= nil and run.phase == 'driving') end
  end
  if run or shownFor then try('The game', update, dtReal) end end

-- the picture is there: away with the menus
M.onLoadingScreenFadeout = function()
  if run and run.showPlay then
    run.showPlay = nil
    try('Closing the menu', function() extensions.ui_router.navigate('play') end)
  end
end

M.onClientPreEndMission = function() if run and run.phase == 'driving' then M.save() end end -- the car is still there
M.onClientEndMission = function()
  if run and run.phase == 'driving' then -- the car is gone by now: what was saved a moment ago is right
    try('The page in the pause menu', pausePage, false)
    run = nil
  end
end
M.onExtensionUnloaded = function()
  if run then finish() end
  try('The page in the pause menu', pausePage, nil)
end
-- a mod was switched on or off: other cars
M.onModManagerReady = function() fleet = nil end
M.onModActivated, M.onModDeactivated = M.onModManagerReady, M.onModManagerReady

M.isRunning = function() return run ~= nil end
M.mode = function() return run and run.mode, run and run.rules end -- 'freeplay' or 'career', and 'arcade' or 'realistic'

-- The debug box on our options page. Off: nothing of the Police Command window is to be seen
M.debug = function() return getOptions().debug end
M.setDebug = function(on)
  getOptions().debug = on and true or false
  keepOptions()
  return options.debug
end

-- For the page in the pause menu, only in freeplay
M.changeCar = function()
  if not run or run.mode ~= 'freeplay' or run.phase ~= 'driving' then return false end
  local model, config = carNow()
  run.carBefore = {model or '', config}
  return try('Opening the vehicle selector', function() core_vehicles.openSelectorUI() return true end) or false
end
-- returns {rules, now}: now = false means that they count from the next start on
M.setRules = function(which)
  if not run or run.mode ~= 'freeplay' then return end
  which = rules.rules(which)
  getOptions().free.rules = which
  keepOptions()
  local now = main() and main().setRules and try('Changing the rules', function() main().setRules(which) return true end) or false
  if now then run.rules = which end
  return {rules = which, now = now}
end
M.getRun = function() -- for the page in the pause menu
  if not run then return end
  local money = main() and main().getSave() or run.money or {}
  local l = level(run.map)
  return {slot = run.slot, mode = run.mode, rules = run.rules, map = l and levelTitle(l) or run.map, money = math.floor(money.money or 0), unit = run.mode == 'freeplay' and 'points' or nil, time = rules.clock(run.playTime), heat = money.stats and money.stats.bestHeat or 0,
    keys = {action = control('beamforspeed_action', 't'), nitrous = control('beamforspeed_nitrous', 'g'), power = control('beamforspeed_power', 'y'), nextPower = control('beamforspeed_nextPower', 'u'), control = control('beamforspeed_control', ']'), nextControl = control('beamforspeed_nextControl', '['), window = control('beamforspeed_window', 'k')}}
end

return M
