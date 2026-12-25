-- The title screen's Lua: the rules on their own, then the real career.lua against a small stand-in for the game.
-- Run: python dev_tests/run_lua.py dev_tests/career_test.lua     It proves the saves and the order of things, not that the game loads a map.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
local lines = {}
log = function(l, _, m) if l == 'E' or l == 'W' then lines[#lines + 1] = l .. ' ' .. tostring(m) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local rules = require('/lua/ge/extensions/beamforspeed/lib/career')
local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')

print('Slots')
do
  check(rules.moneyFile(1) == 'settings/beamforspeed/save.json' and rules.moneyFile(2) == 'settings/beamforspeed/save2.json', 'the old save is slot 1, the others have their own file')
  check(rules.slot(1, nil, nil, false).state == 'empty', 'nothing there: empty')
  local old = rules.slot(1, {version = 1, money = 104.48, stats = {bestHeat = 10, busted = 2}, car = {model = 'vivace', config = 'vehicles/vivace/cool max hp.pc'}}, nil, true)
  check(old.state == 'ok' and old.wallet.money == 104.48 and old.car.model == 'vivace' and not old.map, 'an old save: money and car, no map yet')
  check(rules.slot(2, nil, nil, true).state == 'broken', 'a file that cannot be read: broken')
  check(rules.slot(2, nil, {map = 'italy', wallet = {money = 900}}, true).wallet.money == 900, 'the same with our copy beside it: rescued')
  local junk = rules.place({map = 5, pos = {1, 2, 0 / 0}, dir = 'x', car = {model = {}}, playTime = -4, savedAt = 'now', wallet = {money = 'lots'}})
  check(junk and not junk.map and not junk.pos and not junk.car and junk.playTime == 0 and not junk.wallet and rules.place('x') == nil, 'junk in our own file is left out')
  local s = rules.slot(1, {money = 5, car = {model = 'etk800'}}, {map = 'italy', car = {model = 'covet', config = {parts = {a = 'b'}}}}, true)
  check(s.car.model == 'etk800' and not s.car.config, 'another car since then: the newer word counts')
  local function p(at) return {wallet = {}, n = at, place = {savedAt = at}} end
  check(rules.last({p(1), p(3), p(2)}) == 3 and rules.last({{n = 1, state = 'empty'}}) == nil and rules.last({{n = 1, wallet = {}}}) == 1, 'Continue means the one played last')
  check(not rules.goodSlot(0) and not rules.goodSlot(4) and not rules.goodSlot(1.5) and not rules.goodSlot('1') and rules.goodSlot(3), 'only 1, 2 and 3 are slots')
end

print('Maps and cars')
do
  local list = {{name = 'smallgrid', title = 'Small grid', noTraffic = true}, {name = 'zz_mod', title = 'Zz', mod = 'x'}, {name = 'italy', title = 'Italy'}, {name = 'template', title = 'T', hidden = true},
    {name = 'West_Coast_USA', title = 'West Coast'}, {name = 'big_mod', title = 'Big', mod = 'x'}, {name = 'empty_mod', title = 'Empty', mod = 'x'}}
  local m = rules.maps(list, {big_mod = 4000, empty_mod = 3})
  local names = {} for i, e in ipairs(m) do names[i] = e.name end
  check(table.concat(names, ' ') == 'West_Coast_USA italy big_mod zz_mod smallgrid empty_mod', 'order: ' .. table.concat(names, ', '))
  check(m[1].good and m[3].good and not m[5].good and not m[6].good and m[6].note:find('No usable roads'), 'maps without roads say so')
  check(rules.maps(list, 'rubbish')[1].name == 'West_Coast_USA', 'a broken list of roads changes nothing')
  local ok = true
  for _, c in ipairs(rules.CARS) do for _, v in pairs(rules.bars(rules.figures(c, {Power = 'x', ['Performance Data'] = 3}))) do ok = ok and v >= 0.08 and v <= 1 end end
  check(ok, 'the bars stay between 0 and 1, also with rubbish in the info file')
  check(rules.clock(20) == 'just started' and rules.clock(1500) == '25 min' and rules.clock(7500) == '2 h 05 min', 'play time as text')
  check(rules.firstPlace({{kind = 'fuel'}, {kind = 'spray'}, {kind = 'repair', id = 7}}).id == 7 and rules.firstPlace({}) == nil, 'a new game begins at a repair garage')
end

---------------------------------------------------------------------------------------------------
-- A small game
---------------------------------------------------------------------------------------------------
local disk, broken, log2, mission = {}, {}, {}, ''
local function copy(t) if type(t) ~= 'table' then return t end local o = {} for k, v in pairs(t) do o[k] = copy(v) end return o end
local function key(p) return (p:gsub('^/', '')) end
local folders = {['/vehicles/covet'] = true, ['/vehicles/bx'] = true, ['/vehicles/vivace'] = true, ['/vehicles/barstow'] = true, ['/vehicles/fullsize'] = true}
for _, f in ipairs({'vehicles/covet/type_L_M.pc', 'vehicles/bx/200bx_base_M.pc', 'vehicles/barstow/291m.pc', 'vehicles/fullsize/excop.pc', 'vehicles/vivace/cool max hp.pc', 'vehicles/covet/type_L_M.jpg'}) do disk[f] = {} end
FS = {fileExists = function(_, p) return disk[key(p)] ~= nil or broken[key(p)] ~= nil end, directoryExists = function(_, p) return folders[p] or false end,
  removeFile = function(_, p) disk[key(p)], broken[key(p)] = nil, nil end,
  findFiles = function(_, dir) local out = {} for k in pairs(disk) do if k:sub(1, #dir - 1) == dir:sub(2) then out[#out + 1] = '/' .. k end end return out end,
  copyFile = function(_, a, b) if broken[key(a)] then broken[key(b)] = true else disk[key(b)] = copy(disk[key(a)]) end end}
jsonReadFile = function(p) return copy(disk[key(p)]) end
local writeFails
jsonWriteFile = function(p, t) if writeFails then return false end broken[key(p)] = nil disk[key(p)] = copy(t) return true end
deserialize = function(s) return loadstring('return ' .. s)() end
_tr = function(id) return id end
os.time = function() return 1000 end
getMissionFilename = function() return mission end
local levels = {{levelName = 'italy', title = 'Italy', previews = {'levels/italy/a.jpg'}}, {levelName = 'west_coast_usa', title = 'West Coast', previews = {}}, {levelName = 'torn', title = 'Torn', previews = {}}}
core_levels = {getList = function() return levels end, getLevelByName = function(n) for _, l in ipairs(levels) do if l.levelName:lower() == n:lower() then return l end end end}
local veh, routes, faded, pauseTabs, tags, unloads = nil, {}, 0, {}, {}, 0
local function newVeh(model) return {model = model, pos = vec3(1, 2, 3), dir = vec3(0, 1, 0), up = vec3(0, 0, 1), getID = function() return 9 end, getPosition = function(s) return s.pos end,
  getDirectionVector = function(s) return s.dir end, getDirectionVectorUp = function(s) return s.up end, getJBeamFilename = function(s) return s.model end} end
getPlayerVehicle = function() return veh end
getObjectByID = function() return veh end
local paints = {{baseColor = {1, 0, 0, 1}}}
core_vehicle_manager = {getVehicleData = function() return {config = {partConfigFilename = 'vehicles/covet/type_L_M.pc', partsTree = {x = 1}, vars = {['$a'] = 2}, paints = paints}} end}
core_vehicle_partmgmt = {partsTreeToPartsMap = function() return {covet_engine = 'covet_engine_turbo'} end}
map = {getMap = function() return {nodes = {a = {pos = vec3(10, 20, 0)}, b = {pos = vec3(10, 40, 0)}, c = {pos = vec3(0, 0, 0)}}} end, findClosestRoad = function() return 'a', 'b', 5 end}
local placed
spawn = {safeTeleport = function(v, pos, rot) placed = {pos = pos, rot = rot} v.pos = pos end}
server = {fadeoutLoadingScreen = function() faded = faded + 1 log2[#log2 + 1] = 'fade' end}
local loadingNow = false
core_gamestate = {loading = function() return loadingNow end, getLoadingStatus = function(t) return tags[t] end, requestExitLoadingScreen = function(t) tags[t] = false end}
local C, loads
local spawned
freeroam_freeroam = {spawningOptionsHelper = {}, resetSpawningOptions = function() freeroam_freeroam.spawningOptionsHelper = {} end,
  startFreeroamByName = function(name, _, _, vehicle, done)
    if not core_levels.getLevelByName(name) then return false end
    spawned, loads = vehicle, {name = name, done = done}
    return true
  end}
local function load() -- what the game does some frames later
  if loads.name == 'torn' then tags.worldReadyState, tags['server.lua'] = true, true return end
  mission, veh = '/levels/' .. loads.name, newVeh(spawned[1])
  loads.done()
  C.onLoadingScreenFadeout()
end
returnToMainMenu = function()
  if mission ~= '' then C.onClientPreEndMission() veh = nil if beamforspeed_main then beamforspeed_main.onClientEndMission() end C.onClientEndMission() end
  mission, unloads = '', unloads + 1
end
extensions = {ui_router = {navigate = function(r) routes[#routes + 1] = r end},
  ui_pause_actions = {registerModTab = function(t) pauseTabs[t.id] = t end, registerModButton = function(b) pauseTabs[b.id] = b end, unregisterModTab = function(id) pauseTabs = {} end}}
local mainFile, mainOn, purse, mainFails, told
beamforspeed_main = {start = function(o) told = o if mainFails then return false end mainFile, mainOn, purse = o and o.file or 'settings/beamforspeed/save.json', true, nil purse = wallet.new(jsonReadFile(mainFile)) return true end,
  stop = function() if mainOn then jsonWriteFile(mainFile, wallet.data(purse)) end mainOn, purse = false, nil end, isOn = function() return mainOn end, saveFile = function() return mainFile end,
  getSave = function() return purse and wallet.data(purse) end, getPlaces = function() return {{kind = 'fuel', x = 0, y = 0, z = 0}, {kind = 'repair', x = 10, y = 0, z = 5}} end}
beamforspeed_main.onClientEndMission = beamforspeed_main.stop
C = dofile('policecommand/lua/ge/extensions/beamforspeed/career.lua')
local function wait(s) for _ = 1, math.floor(s / 0.05 + 0.5) do C.onUpdate(0.05) end end
local SAVE = 'settings/beamforspeed/save.json'

print('Before anything')
do
  C.onUpdate(0.05)
  check(pauseTabs.beamforspeed and pauseTabs.beamforspeed_options and not pauseTabs.beamforspeed_game, 'the options are in the pause menu without a game')
  local s = C.state()
  check(s.free.model == 'covet' and s.free.rules == 'arcade' and s.free.map and s.free.carPicture == '/vehicles/covet/type_L_M.jpg' and not s.mode, 'freeplay offers a start car, a map and arcade')
  check(C.debug() == false and C.setDebug(true) == true and disk['settings/beamforspeed/options.json'].debug == true and C.debug() == true and C.setDebug(false) == false, 'the debug box: off at first, and kept')
  check(C.mode() == nil and C.getRun() == nil and C.changeCar() == false and C.setRules('arcade') == nil, 'nothing to change while nothing runs')
end

print('The old save')
do
  disk[SAVE] = {version = 1, money = 104.48, stats = {bestHeat = 10, busted = 2, distance = 26479}, settings = {}, car = {model = 'vivace', config = 'vehicles/vivace/cool max hp.pc'}}
  local s = C.state()
  check(#s.slots == 3 and s.last == 1 and s.slots[1].money == 104 and s.slots[1].heat == 10 and not s.slots[1].map and s.slots[2].state == 'empty', 'it is slot 1, with its money, and has no map yet')
  local r = C.play(1)
  check(not r.ok and r.needMap and not C.isRunning(), 'Continue asks for a map first: ' .. r.text)
  check(C.play(1, 'italy').ok and spawned[1] == 'vivace' and spawned[2].config == 'vehicles/vivace/cool max hp.pc', 'then it starts with the car of the save')
  check(freeroam_freeroam.spawningOptionsHelper.trafficMode == 'disabled', "the game's own traffic stays off")
  check(not C.play(1).ok, 'a second click while loading does nothing')
  load()
  check(told.mode == 'career' and told.rules == 'arcade' and C.mode() == 'career' and C.changeCar() == false, 'main.lua hears: career, arcade as before')
  check(mainOn and mainFile == SAVE and faded == 1 and routes[#routes] == 'play', 'map there: the mode runs on the old file, the picture opens once, the menu is closed')
  check(placed.pos.x == 10 and placed.pos.z == 5, 'the car stands at the repair garage')
  local d = placed.rot * vec3(0, 1, 0)
  check(math.abs(d.y - 1) < 0.01 and math.abs(d.x) < 0.01, 'and looks at the road')
  check(pauseTabs.beamforspeed ~= nil and pauseTabs.beamforspeed_game ~= nil, 'our page is in the pause menu')
end

print('Saving and leaving')
do
  purse.money = 777
  veh.pos, veh.dir = vec3(50, 60, 7), vec3(1, 0, 0)
  wait(6)
  local p = disk['settings/beamforspeed/career1.json']
  check(p and p.map == 'italy' and p.pos[1] == 50 and p.dir[1] == 1 and p.wallet.money == 777 and p.playTime >= 4, 'it saves by itself: map, place, money, time')
  check(p.car.config.parts.covet_engine == 'covet_engine_turbo' and p.car.config.paints[1].baseColor[1] == 1 and p.car.config.vars['$a'] == 2, 'the car with parts, tuning and paint')
  veh.pos, veh.up = vec3(99, 99, 1), vec3(0, 0, -1)
  wait(2)
  C.leave()
  p = disk['settings/beamforspeed/career1.json']
  check(p.pos[1] == 50 and disk[SAVE].money == 777, 'on the roof: the last place on the wheels counts')
  check(not mainOn and unloads == 1 and not C.isRunning() and pauseTabs.beamforspeed_game == nil and pauseTabs.beamforspeed_options ~= nil, 'left: the mode is off, the map is gone, its page in the pause menu too, the options stay')
  check(C.wants(), 'the title screen wants to open')
  C.shown() wait(0.5) check(C.wants(), 'still, if the main menu pushes itself in front right away')
  C.gone() C.shown() loadingNow = true wait(5) check(C.wants(), 'and while the loading picture is still there')
  loadingNow = false wait(2) check(not C.wants(), 'and no more once it has stayed')
  check(disk['settings/beamforspeed/maps.json'].italy == 3, 'it remembers how many roads the map has')
end

print('Another own car from the title screen')
do
  local PLACE, BODY = 'settings/beamforspeed/career1.json', function(id) return 'settings/beamforspeed/cars/save_' .. id .. '.json' end
  local save, place = copy(disk[SAVE]), copy(disk[PLACE])
  local now = place.car.model
  check(C.state().slots[1].cars == nil, 'one car: nothing to choose')
  disk[SAVE].cars = {now = 1, last = 3, list = {{id = 1, model = now, name = 'First', points = 40}, {id = 2, model = 'bx', name = 'Second', file = '/vehicles/bx/200bx_base_M.pc', points = 5}, {id = 3, model = 'gone', name = 'Third'}}}
  disk[BODY(2)] = {model = 'bx', file = '/vehicles/bx/200bx_base_M.pc', parts = {bx_engine = 'big'}, licenseName = 'ABC'}
  local cars = C.state().slots[1].cars
  check(#cars == 3 and cars[1].heat == 4 and cars[1].actions[1].text == 'Go on' and cars[2].actions[1].text == 'Drive this one' and cars[3].actions[1].off, 'the save shows its cars, one of them is not installed any more')
  check(not C.play(1, nil, 'car3').ok and not C.play(1, nil, 'car9').ok and not C.play(1, nil, 'rubbish').ok and not C.isRunning() and disk[SAVE].cars.now == 1, 'a car that is not there: nothing happens')
  local r = C.play(1, nil, 'car2')
  check(r.ok and spawned[1] == 'bx' and spawned[2].config.parts.bx_engine == 'big' and spawned[2].config.licenseName == 'ABC', 'the other one is spawned with its own parts')
  check(disk[SAVE].cars.now == 2 and disk[SAVE].car.model == 'bx' and disk[SAVE].money == save.money and disk[PLACE].pos[1] == place.pos[1], 'and it is the one in the save now, money and place stay')
  check(disk[BODY(1)] and disk[BODY(1)].model == now and next(disk[BODY(1)].parts), 'the one he came with is parked with its parts')
  load() returnToMainMenu() C.gone()
  disk[SAVE], disk[PLACE], disk[BODY(1)], disk[BODY(2)] = save, place, nil, nil
end

print('Entering again')
do
  local s = C.state()
  check(s.slots[1].map == 'italy' and s.slots[1].mapTitle == 'Italy' and s.slots[1].mapPicture == '/levels/italy/a.jpg' and s.slots[1].day, 'the slot shows the map now')
  -- main.lua writes the car as text; here it is the same model
  disk[SAVE].car = {model = 'vivace', config = '{parts={a="b"}}'}
  check(C.play(1).ok and type(spawned[2].config) == 'table' and spawned[2].config.parts.covet_engine and spawned[2].config.partConfigFilename == 'vehicles/covet/type_L_M.pc', 'Continue spawns the car with its parts')
  load()
  check(placed.pos.x == 50 and purse.money == 777, 'at the saved place with the saved money')
  returnToMainMenu()
  check(not C.isRunning() and not C.wants() and disk[SAVE].money == 777 and disk['settings/beamforspeed/career1.json'].pos[1] == 50, "left with the game's own button: saved as well, and the normal main menu stays")
  C.play(1, 'west_coast_usa') load()
  check(placed.pos.x == 10 and mission:find('west_coast'), 'the same save on another map: it starts at the garage there')
  beamforspeed_main.stop() C.onUpdate(0.05)
  check(not C.isRunning() and pauseTabs.beamforspeed_game == nil, 'switched off in its window: free drive, nothing of ours stays')
  returnToMainMenu()
end

print('A new game')
do
  local r = C.newGame(1, 'italy', 'covet')
  check(not r.ok and r.ask and disk[SAVE].money == 777, 'a used slot asks first and loses nothing')
  check(C.newGame(2, 'italy', 'bx').ok and spawned[1] == 'bx' and spawned[2].config == '200bx_base_M', 'an empty one starts at once')
  load()
  check(mainFile == 'settings/beamforspeed/save2.json' and purse.money == 1500 and disk[SAVE].money == 777, 'with its own file and $1500')
  C.leave()
  for _, n in ipairs({'save_1', 'save_12', 'save2_1', 'save_x'}) do disk['settings/beamforspeed/cars/' .. n .. '.json'] = {model = 'covet', parts = {a = 'b'}} end
  check(C.newGame(1, 'italy', 'covet', true).ok and disk[SAVE].money == 1500, 'after a yes the old one is overwritten')
  local function parked(n) return disk['settings/beamforspeed/cars/' .. n .. '.json'] ~= nil end
  check(not parked('save_1') and not parked('save_12') and parked('save2_1') and parked('save_x'), 'the parts of its old cars are gone, those of the other saves stay')
  load() C.leave()
  check(not C.newGame(3, 'atlantis', 'covet').ok and not C.newGame(3, 'italy', 'tank').ok and not C.newGame(9, 'italy', 'covet').ok and not disk['settings/beamforspeed/save3.json'], 'no such map, car or slot: nothing is written')
  writeFails = true
  r = C.newGame(3, 'italy', 'covet')
  writeFails = nil
  check(not r.ok and not C.isRunning(), 'the disk is full: ' .. tostring(r.text))
end

print('Freeplay')
do
  local function careerFiles() local n = {} for k in pairs(disk) do if k:find('beamforspeed/') and not k:find('options') and not k:find('freeplay') and not k:find('maps') then n[#n + 1] = k end end table.sort(n) return table.concat(n, ' ') end
  local before, purseBefore, playBefore = careerFiles(), disk[SAVE].money, disk['settings/beamforspeed/career1.json'].playTime
  local r = C.freeplay({map = 'italy', model = 'vivace', config = 'cool max hp', rules = 'realistic'})
  check(r.ok and spawned[1] == 'vivace' and spawned[2].config == '/vehicles/vivace/cool max hp.pc', 'any car on any map')
  load()
  check(told.file == 'settings/beamforspeed/freeplay.json' and told.mode == 'freeplay' and told.rules == 'realistic', 'main.lua hears: its own file, freeplay, realistic')
  local g = C.getRun()
  check(g.mode == 'freeplay' and g.rules == 'realistic' and select(2, C.mode()) == 'realistic', 'the page in the pause menu too')
  purse.money = 99999 wait(40)
  check(C.setRules('arcade').now == false and select(2, C.mode()) == 'realistic' and disk['settings/beamforspeed/options.json'].free.rules == 'arcade', 'rules changed, main.lua cannot do it while driving: from the next start on')
  local heard beamforspeed_main.setRules = function(x) heard = x end
  check(C.setRules('arcade').now and heard == 'arcade' and select(2, C.mode()) == 'arcade', 'and at once when it can')
  local opened core_vehicles = {openSelectorUI = function() opened = true end}
  check(C.changeCar() and opened, "change car opens the game's own selector")
  wait(2) veh.model = 'covet' wait(2)
  check(disk['settings/beamforspeed/options.json'].free.model == 'covet' and disk['settings/beamforspeed/options.json'].free.config == 'type_L_M', 'the new car is offered the next time')
  C.leave()
  check(careerFiles() == before and disk[SAVE].money == purseBefore and disk['settings/beamforspeed/career1.json'].playTime == playBefore, 'no save was made or changed')
  local s = C.state()
  check(#s.slots == 3 and s.mode == 'freeplay' and s.free.map == 'italy' and s.free.model == 'covet' and s.free.rules == 'arcade', 'and it is not in the list of saves; what was chosen is offered again')
  check(not C.freeplay({map = 'atlantis', model = 'covet'}).ok and not C.freeplay({map = 'italy', model = 'gone'}).ok and not C.freeplay('x').ok and not C.isRunning(), 'no such map or car: it says so')
  check(C.freeplay({map = 'italy', model = 'covet', config = 'gone'}).ok and spawned[2].config == nil, 'the configuration is gone: the plain car') load() C.leave()
  disk['settings/beamforspeed/options.json'] = {debug = 'yes', free = {map = 7, model = {}, rules = 'x'}, mode = 4}
  C = dofile('policecommand/lua/ge/extensions/beamforspeed/career.lua') s = C.state()
  check(C.debug() == false and s.free.model == 'covet' and s.free.rules == 'arcade' and s.free.map, 'rubbish in the options does no harm')
end

print('All cars')
do
  local read, busyNow, count = false, false, 0
  local models = {}
  for i = 1, 40 do models['m' .. i] = {model = {Brand = 'B', Name = 'Car ' .. string.format('%02d', i), Type = i % 2 == 0 and 'Truck' or 'Car', preview = '/vehicles/m' .. i .. '/default.jpg'},
    configs = {b = {Configuration = 'Zed', Source = 'BeamNG - Official', preview = '/vehicles/m' .. i .. '/b.png', Power = 120.7, ['Config Type'] = 'Rally'}, a = {Configuration = 'Alpha', Source = 'Custom', preview = '/ui/images/appDefault.png'}}} end
  models.box = {model = {Name = 'Box', Type = 'Prop'}, configs = {x = {}}} models.hid = {model = {Name = 'H', Type = 'Car', isAuxiliary = true}, configs = {x = {}}}
  models.modcar = {model = {Name = 'A mod', Type = 'Automation'}, configs = {x = {Source = 'Big mod', modID = 'Q'}}}
  models.viva = {model = {Name = 'Viva', Type = 'Car'}, configs = {base = {Configuration = 'Ardenta Sport', Source = 'BeamNG - Official'}, mine = {Configuration = 'cool max', Source = 'Custom'}, other = {Configuration = 'plain', Source = 'Custom'}}}
  readFile = function(f) return f:find('mine') and ('viva_door_ardenta '):rep(30) .. ('sport_seat '):rep(9) or f:find('other') and ('viva_door '):rep(30) .. ('ardenta_x '):rep(3) or nil end
  models.broken = {model = {Name = 'Broken', Type = 'Car'}, configs = {x = {Configuration = {}}}}
  core_vehicles = {isModelListLoaded = function() return read end, isModelsDataLoaded = function() return read end, getModelsData = function() return models end, getModel = function(n) return models[n] end}
  util_asyncBulkLoader = {isLoading = function() return busyNow end, loadVehicles = function() count = count + 1 busyNow = true end}
  local r = C.cars(1)
  check(r.ready == false and count == 1 and C.cars(1).part >= 0 and count == 1, 'the game reads them in small steps, asked once')
  check(C.state().wait and C.freeplay({map = 'italy', model = 'covet'}).wait and C.play(1).wait and not C.isRunning(), 'meanwhile nothing starts')
  read, busyNow = true, false
  local all, from, portions = {}, 1, 0
  repeat r = C.cars(from) portions = portions + 1 for _, m in ipairs(r.models) do all[#all + 1] = m end from = r.next until not from
  check(#all == 43 and portions == 3 and all[1].name == 'A mod' and all[1].mod == 'Big mod' and all[1].t == 'Car', 'all that can be driven, by name, in portions: ' .. #all)
  local v for _, m in ipairs(all) do if m.k == 'viva' then v = m end end
  check(v.c[2].n == 'cool max' and v.c[2].s == 'ardenta' and v.c[3].n == 'plain' and not v.c[3].s and not v.c[1].s, 'a car of the player is found under the version it was built from')
  local c = all[2]
  check(c.name == 'B Car 01' and c.c[1].n == 'Alpha' and c.c[1].own and not c.c[1].p and c.c[2].p == 'png' and c.c[2].hp == 120 and c.c[2].tag == 'race' and not c.mod, 'with versions, power, kind and picture')
  read = false util_asyncBulkLoader.loadVehicles = function() error('boom') end
  check(C.cars(1).text, 'reading fails: it says so') core_vehicles = nil check(C.cars(1).text, 'no list at all: too')
  util_asyncBulkLoader = nil
end

print('Deleting')
do
  check(C.newGame(3, 'italy', 'covet', true).ok, 'a save in slot 3') load() C.leave()
  local r = C.remove(3)
  check(r.ok and r.slots[3].state == 'empty' and not disk['settings/beamforspeed/save3.json'] and not disk['settings/beamforspeed/career3.json'] and disk['settings/beamforspeed/deleted_save3.json'], 'deleted, with one copy beside it')
  check(r.slots[1].money == 1500 and not C.remove(7).ok and C.remove(3).ok, 'the others stay')
end

print('Broken things')
do
  disk[SAVE], broken[SAVE] = nil, true
  local s = C.state()
  check(s.slots[1].state == 'rescued' and s.slots[1].money == 1500 and s.slots[1].note, 'the save file is damaged: the copy is shown')
  check(C.play(1).ok and disk[SAVE].money == 1500 and broken['settings/beamforspeed/broken1.json'], 'it goes on from the copy and keeps the damaged file')
  load() C.leave()
  disk['settings/beamforspeed/career1.json'], disk[SAVE], broken[SAVE] = nil, nil, true
  s = C.state()
  local r = C.play(1)
  check(s.slots[1].state == 'broken' and not r.ok and broken[SAVE], 'both gone: it says so and does not touch the file')
  check(C.newGame(1, 'italy', 'covet').ask and C.newGame(1, 'italy', 'covet', true).ok, 'a new game in it still asks')
  load() C.leave()
  disk['settings/beamforspeed/career1.json'].map = 'atlantis'
  s, r = C.state(), C.play(1)
  check(s.slots[1].note:find('atlantis') and r.needMap, 'the map is gone: ' .. r.text)
  disk[SAVE].car.model, disk['settings/beamforspeed/career1.json'].car = 'gone_mod_car', {model = 'gone_mod_car', config = {parts = {a = 'b'}}}
  s = C.state()
  check(s.slots[1].note and C.play(1, 'italy').ok and spawned[1] == 'covet', 'the car is gone: a start car instead')
  load() C.leave()
end

print('Loading that fails')
do
  C.newGame(3, 'torn', 'covet') load()
  wait(20) check(C.isRunning(), 'it waits a while')
  local n = unloads
  wait(10)
  check(not C.isRunning() and unloads == n + 1 and not tags.worldReadyState and not tags['server.lua'], 'then it gives up and lets go of the loading picture')
  check(C.wants() and C.state().message:find('torn'), 'back on the title screen with a message')
  check(C.state().message == nil, 'which is said once')
  check(C.play(3, 'italy').ok, 'and the next start works')
  mainFails = true
  local f = faded
  load() C.onUpdate(0.05)
  check(faded == f + 1 and not C.isRunning() and C.wants(), 'the mode does not start: back as well, the picture is opened first')
  mainFails = nil
  freeroam_freeroam.startFreeroamByName = function() error('boom') end
  local r = C.play(1, 'italy')
  check(not r.ok and not C.isRunning(), 'the game throws: ' .. r.text)
end

print('An old main.lua')
do
  beamforspeed_main.saveFile = nil
  check(#C.state().slots == 1 and not C.newGame(2, 'italy', 'covet').ok, 'only the first slot, so nothing is overwritten by accident')
  beamforspeed_main = nil
  check(not C.play(1).ok and #C.state().slots == 1, 'no main.lua: it says so')
end

print('Log lines: ' .. #lines) for _, l in ipairs(lines) do print('  ' .. l) end
print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('failed') end
