-- The player's own cars, the page with the cards and the crew at work, with a small stand-in for the game.  python dev_tests/run_lua.py dev_tests/owned_test.lua
package.path = '?.lua;' .. package.path
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local good, bad, errors = 0, 0, {}
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
log = function(l, t, m) if l ~= 'I' and l ~= 'D' then errors[#errors + 1] = tostring(m) end end
local files, cars, player, nextId = {}, {}, 1, 1
local INFO = {['/vehicles/covet/info.json'] = {Name = 'Covet', Brand = 'Ibishu'}, ['/vehicles/bx/info.json'] = {Name = '200BX', Brand = 'Ibishu'}, ['/vehicles/sbr/info.json'] = {Name = 'SBR4', Brand = 'Hirochi'},
  ['/vehicles/covet/info_type_L_M.json'] = {Configuration = '1.5 L (M)', Power = 90, Weight = 960, Drivetrain = 'FWD', Value = 9000}, ['/vehicles/bx/info_200bx_gtz_M.json'] = {Configuration = 'GTz (M)', Power = 215, Weight = 1210, Drivetrain = 'RWD', Value = 24000}}
local CONFIGS = {['/vehicles/covet/type_L_M.pc'] = 1, ['/vehicles/bx/200bx_gtz_M.pc'] = 1, ['/vehicles/bx/200bx_gtz_M.jpg'] = 1, ['/vehicles/sbr/TT_AWD_S2_M.pc'] = 1}
local function slash(f) return f:sub(1, 1) == '/' and f or '/' .. f end
FS = {fileExists = function(_, f) f = slash(f) return INFO[f] ~= nil or CONFIGS[f] ~= nil or files[f] ~= nil end, directoryExists = function(_, f) return INFO[f .. '/info.json'] ~= nil end, removeFile = function(_, f) files[slash(f)] = nil end}
jsonReadFile = function(f) f = slash(f) return INFO[f] or files[f] end
jsonWriteFile = function(f, d, _, _, atomic) assert(atomic == true and f:find('^settings/beamforspeed/cars/career1_%d+%.json$'), f) files[slash(f)] = d return true end
local Car = {} Car.__index = Car
function Car:getID() return self.id end function Car:getJBeamFilename() return self.model end function Car:delete() cars[self.id] = nil end
local function make(model, file, parts) nextId = nextId + 1 cars[nextId] = setmetatable({id = nextId, model = model, file = file, parts = parts or {body = model}}, Car) return cars[nextId] end
getObjectByID = function(id) return cars[id] end
getPlayerVehicle = function() return cars[player] end
core_vehicle_manager = {getVehicleData = function(id) local c = cars[id] return c and {config = {partConfigFilename = c.file, parts = c.parts, paints = {1}}} end}
local swaps = {}
core_vehicles = {replaceVehicle = function(model, o) local c = cars[player] c.model = model swaps[#swaps + 1] = o.config
  if type(o.config) == 'table' then c.parts, c.file = o.config.parts, o.config.partConfigFilename else c.parts, c.file = {body = model}, o.config end end}

local owned = require('/lua/ge/extensions/beamforspeed/owned')
local purse, said, fresh = {money = 20000, stats = {escaped = 6, busted = 2, bestHeat = 6}}, {}, 0
local works = {purse = function() return purse end, say = function(t) said[#said + 1] = t end, id = function() return player end, file = function() return 'settings/beamforspeed/career1.json' end, fuel = function() return 0.4 end}
works.fresh = function(id, fuel) fresh = fresh + 1 owned.entered(id) works.full = fuel end
local function pay(n) if purse.money < n then return false end purse.money = purse.money - n return true end

player = make('covet', '/vehicles/covet/type_L_M.pc').id
owned.start(works)
owned.entered(player)
check(owned.count() == 1 and owned.current().name == 'Ibishu Covet' and owned.current().hp == 90 and owned.level() == 0, 'the first car is his, read from the game')
for _ = 1, 20 do owned.offence(2) end
check(owned.level() >= 2 and purse.dirty and purse.cars.list[1].points > 0, 'what the police see makes it hot: ' .. owned.level())
local page = owned.shopPage()
check(#page.cards == 3 and page.at == 2, 'for sale: only what the game has, opens at the best one he can pay')
check(owned.act('bx/200bx_gtz_M', 'take', pay) == 'bought' and purse.money == 20000 - 7800 and owned.count() == 2, 'bought')
page = owned.garagePage(300)
check(#page.cards == 3 and page.at == 1 and page.cards[1].tag and page.cards[2].picture == '/vehicles/bx/200bx_gtz_M.jpg' and page.cards[2].actions[1].price == 300 and page.cards[3].id == 'buy', 'the garage page')
cars[player].parts = {body = 'covet', wing = 'big'}
local a, id = owned.act('car2', 'drive', pay)
check(a == 'swap' and id == 2, 'driving it asks for the change')
local obj = owned.swap(id)
check(obj == player and cars[player].model == 'bx' and owned.current().id == 2 and owned.level() == 0 and fresh == 1, 'he sits in the other one, and nobody knows it')
check(files['/settings/beamforspeed/cars/career1_1.json'].parts.wing == 'big', 'the parts of the first one are kept')
owned.update(600, false, 0, 0)
local was = owned.book().list[1].points
check(owned.swap(1) == player and cars[player].model == 'covet' and cars[player].parts.wing == 'big' and works.full == 0.4 and owned.current().points == was and was > 0, 'and back: with its parts, its fuel and its heat')
local other = make('sbr', '/vehicles/sbr/TT_AWD_S2_M.pc')
local before = player player = other.id
local c = owned.entered(player)
check(c.loose and owned.level() < 2 and owned.count() == 2, 'a car that is not his: level ' .. owned.level())
page = owned.garagePage(0) local card = page.cards[page.at]
check(card.tag == 'Not yours yet' and card.actions[1].id == 'keep', 'it can be kept, for $' .. tostring(card.actions[1].price))
player = before owned.entered(player)
check(owned.current().id == 1 and #owned.book().list == 2, 'back in his own: the stolen one is forgotten')
player = other.id owned.entered(player) local money = purse.money
check(owned.act('car' .. owned.current().id, 'keep', pay) and purse.money < money and owned.count() == 3, 'kept')
check(owned.act('car1', 'sell', pay) == true and owned.count() == 2 and not files['/settings/beamforspeed/cars/career1_1.json'], 'sold, and its file is gone')
check(owned.act('car' .. owned.current().id, 'sell', pay) == false, 'not the one he sits in')
check(owned.words() == '2 cars, and cars for sale' and owned.painted() ~= nil, 'the row in the garage, and what new paint says')
owned.stop()
owned.start(works) owned.entered(player)
check(owned.count() == 2 and owned.current().model == 'sbr', 'after a new start it is all there')
do -- the tank: out of the save once, and never again while he plays
  owned.tank(0.35)
  local saved = {now = purse.cars.now, last = purse.cars.last, list = {}}
  for i, c in ipairs(purse.cars.list) do saved.list[i] = {} for k, v in pairs(c) do saved.list[i][k] = v end end
  owned.stop() purse.cars = saved owned.start(works)
  local _, full = owned.entered(player)
  local _, again = owned.entered(player)
  check(full == 0.35 and not again, 'the tank is as full as in the save, once')
end
purse.free = true owned.stop() owned.start(works) owned.entered(player)
check(owned.level() == 0 and not owned.fields() and not owned.words() and owned.count() == 0, 'nothing of it in freeplay')
purse.free = nil owned.stop() owned.start(works) owned.entered(player)

-- the save says one car, the game came up with another one of his
do
  local keep, was = purse.cars, player
  purse.cars = {now = 1, last = 2, list = {{id = 1, model = 'bx', name = 'A'}, {id = 2, model = 'covet', name = 'B', points = 30}}}
  owned.stop() owned.start(works)
  player = make('covet', '/vehicles/covet/type_L_M.pc').id
  owned.entered(player)
  check(owned.count() == 2 and owned.current().id == 2 and owned.level() == 3, 'the wrong one of his cars comes up: that one it is, none is made twice')
  owned.stop() purse.cars, player = keep, was owned.start(works) owned.entered(player)
end

-- the rivals at work
do
  local rivals, asked, busy, noise = require('/lua/ge/extensions/beamforspeed/rivalwork'), nil, nil, nil
  INFO['/vehicles/bx/info_street_tuned_M.json'], CONFIGS['/vehicles/bx/street_tuned_M.pc'] = {Configuration = 'Street Tuned (M)', Power = 332, Weight = 1326}, 1
  local before, n = purse.money, owned.count()
  purse.money, purse.rivals, purse.stats.bestHeat = 5000, nil, 6
  local yes, reason = true, nil
  rivals.start({purse = works.purse, say = works.say, ear = function(x) noise = x end, race = function(c) asked = c return yes, reason end, busy = function() return busy end, room = owned.room,
    gain = function(p) owned.gain(p.car[1], p.car[2], p.worth, rivals.HOT) end})
  check(rivals.on() and rivals.note() == 'Win 2 more street races' and rivals.act('quill', 'race') == false and not asked, 'the phone says what is missing: ' .. rivals.note())
  rivals.outcome({how = 'won'}) rivals.outcome({how = 'lost'}) rivals.outcome({how = 'won'})
  check(rivals.note() == 'Mara Quill is waiting' and purse.money == 5000, 'races against anybody count, and pay nothing here')
  busy = 'Lose the police first' check(rivals.act('quill', 'race') == false and rivals.page().cards[1].actions[1].off == busy, 'not in a chase') busy = nil
  yes, reason = false, 'No road here' check(rivals.act('quill', 'race') == false and said[#said] == 'No road here', 'when the race cannot be, it says why') yes, reason = true, nil
  check(rivals.act('quill', 'race') and asked.model == 'bx' and asked.config == 'street_tuned_M' and asked.prize == 600 and asked.kind == 'sprint', 'the challenge goes out')
  rivals.outcome({id = 'quill', how = 'off'}) check(purse.money == 5000, 'off: nothing')
  rivals.outcome({id = 'quill', how = 'lost'}) check(purse.money == 4400, said[#said])
  rivals.outcome({id = 'quill', how = 'won'})
  local c = purse.cars.list[#purse.cars.list]
  check(purse.money == 5000 and owned.count() == n + 1 and c.model == 'bx' and c.points == 25 and noise == 'money', said[#said])
  check(rivals.note() == 'Win 1 more street race', 'then the next one: ' .. rivals.note())
  check(rivals.act('dutch', 'race') == false, 'a car that is not installed is not raced')
  purse.free = true rivals.start({purse = works.purse, say = works.say, busy = function() end}) check(not rivals.on() and rivals.note() == nil, 'not in freeplay') purse.free = nil
  rivals.outcome({id = 'quill', how = 'won'})
  owned.act('car' .. c.id, 'sell', pay) check(purse.money == 12000, 'his car sold: half of what it counts for')
  purse.money = before
end

-- the crew at work
local crew = require('/lua/ge/extensions/beamforspeed/crewwork')
local me, watch, done = {id = 1, x = 0, y = 0, z = 0, dx = 1, dy = 0, speed = 20}, {on = true, heat = 6, unseen = 0}, {}
purse.money, purse.crew = 20000, {with = {'lookout', 'mechanic', 'decoy'}, uses = {}}
policecommand_boxTest = {decoy = function(s) done.decoy = s return true end, cool = function(l) done.cool = l return true end, ahead = function() return {{kind = 'roadblock', x = 600, y = 0, z = 0}, {kind = 'strip', x = 9000, y = 0, z = 0}} end}
crew.start({purse = works.purse, say = works.say, pay = pay, watch = function() return watch end, me = function() return me end, spot = function() return 500, 20, 0 end, guide = function(x) done.guide = x or false end,
  mend = function() done.mend = true end, nextCar = owned.nextCar, cars = owned.count, heat = owned.points, cool = owned.cool, jam = function(s) done.jam = s end, swap = function(n) done.swap = n return true end})
check(#crew.rows() == 3 and crew.note() == '3 with you', 'three on the phone')
local function call(n) for _, r in ipairs(crew.rows()) do if r.id == 'crew_' .. n then return r.run() and r end end end
money = purse.money call('lookout')
check(purse.money == money - 350 and #crew.places() == 1 and crew.looksOut() == 1500, 'the lookout: paid, and one roadblock near enough')
money = purse.money call('lookout') check(purse.money == money, 'he is busy: nothing is paid')
call('mechanic') check(done.guide == 500 and #crew.places() == 2, 'the mechanic waits up the road')
me.x, me.y, me.speed = 498, 20, 0
crew.update(1) local words, part = crew.prompt() check(words and part > 0 and not done.mend, words)
for _ = 1, 5 do crew.update(1) end check(done.mend and done.guide == false and not crew.prompt(), 'and the car is whole')
call('decoy') check(done.decoy == 45, 'the decoy draws them off')
local back, stays = crew.busted(3000) check(back == nil, 'no lawyer, no discount')
crew.act('decoy', 'pick') check(crew.act('lawyer', 'pick') == true, 'he comes along instead')
back, stays = crew.busted(3000) check(back == 1000 and stays == 0.4, 'busted for $3,000 with a lawyer: $' .. tostring(back) .. ' back')
page = crew.page() check(#page.cards == 8 and page.with.title == 'With you: 3 of 3' and page.cards[2].rows[2][2] == 'Level 1 of 3', 'the page of the crew')
local tried = 0
for _, set in ipairs({{'driver', 'plates', 'hacker'}, {'insider', 'lookout', 'decoy'}}) do
  purse.crew.with = set crew.stop() crew.start({purse = works.purse, say = works.say, pay = pay, watch = function() return watch end, me = function() return me end, spot = function() end, guide = nop or function() end, mend = function() end, nextCar = owned.nextCar, cars = owned.count,
    heat = function() return 50 end, cool = function(p) done.cooled = p end, jam = function(s) done.jam = s end, swap = function(n) done.swap = n return true end})
  watch.unseen = 0 call('driver') if set[1] == 'driver' then check(not done.swap, 'the runner does not come while they see him') end
  watch.unseen = 9 for _, n in ipairs(set) do call(n) end watch.on = false call('plates') watch.on = true
end
check(done.swap and done.cooled == 30 and done.jam == 20 and done.cool == 2, 'runner, plates, hacker and insider do their work')

-- the page
local sent, route, paused, blocked = {}, nil, false, false
guihooks = {trigger = function(name, d) assert(name == 'BeamForSpeedDeck') sent[#sent + 1] = d end}
simTimeAuthority = {pushPauseRequest = function() paused = true end, popPauseRequest = function() paused = false end}
core_input_actionFilter = {setGroup = function() end, addAction = function(_, _, yes) blocked = yes end}
local here = {name = 'beamforspeed-deck'}
extensions = {ui_router = {navigate = function(r) route = r end, getCurrent = function() return {resolved = here} end}}
local guard package.loaded['ge/extensions/ui/router/managers/guardManager'] = {addGuard = function(_, f) guard = f end, removeGuard = function() end}
local deck = require('/lua/ge/extensions/beamforspeed/deck')
deck.setup({money = function() return purse.money end, free = function() return false end, pages = {cars = {make = function() return owned.garagePage(0) end, act = function(k, x) return owned.act(k, x, pay) end}, shop = {make = owned.shopPage, act = function() end, back = 'cars'}}})
check(deck.open('cars') and paused and blocked and route == 'beamforspeed-deck' and #sent == 0, 'it opens: the game stands still, the keys are ours')
deck.ready() check(sent[1].kind == 'page' and sent[1].page == 'cars' and sent[1].money == math.floor(purse.money), 'the page gets its cards')
deck.update(0.1) check(guard({name = 'play'}, nil, {routeName = 'play'}) == false and sent[#sent].name == 'back', 'Escape is handed to the page')
deck.heard() deck.act('buy', 'shop') check(deck.page() == 'shop' and sent[#sent].canBack, 'on to the cars for sale')
deck.back() check(deck.page() == 'cars', 'back is one step') deck.back() check(not deck.isOpen() and not paused and not blocked and route == 'play', 'and then out: all goes on')
deck.open('cars') for _ = 1, 60 do deck.update(0.1) end check(not deck.isOpen() and not paused, 'a screen that never comes lets the player go')
if errors[1] == 'the screen did not come up' then table.remove(errors, 1) end
check(#errors == 0, 'no errors ' .. table.concat(errors, ' | '))
print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('owned_test: ' .. bad .. ' failed') end
