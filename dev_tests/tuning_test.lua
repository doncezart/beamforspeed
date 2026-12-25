-- The tuning garage without the game:  python dev_tests/run_lua.py dev_tests/tuning_test.lua [folder with unpacked cars] [car:config]
-- 1. the rules, with the real slots of four cars of the game (tuning_cars.lua)   2. the camera
-- 3. the whole visit, with a small car of our own: the game's own loader (only read, lua/common/jbeam) makes it anew, tuning.lua does the rest
-- With a folder of unpacked cars (it needs an index.txt of the .jbeam files) the visit is also tried with a car of the game.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/'
local OURS = 'policecommand/lua/ge/extensions/beamforspeed/'
local CARS, CAR = arg and arg[1], arg and arg[2]
local bad, good = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 print('  FAIL  ' .. text) end end

local loaded = {}
local realRequire = require
function require(name)
  if name:sub(1, 1) == '/' then
    if not loaded[name] then loaded[name] = assert(loadfile('policecommand' .. name .. '.lua'))() end
    return loaded[name]
  end
  return realRequire(name)
end
local rules = require('/lua/ge/extensions/beamforspeed/lib/tuningRules')
local load = require('/lua/ge/extensions/beamforspeed/lib/tuningLoad')
local camera = require('/lua/ge/extensions/beamforspeed/lib/tuningCamera')

---------------------------------------------------------------------------------------------------
print('1. the rules')
local cars = dofile('dev_tests/tuning_cars.lua')
local function slotsOf(car)
  local out = {}
  for i, s in ipairs(cars[car]) do
    local o, list = type(s[6]) == 'number' and cars[car][s[6]][6] or s[6], {}
    for k = 1, #o, 3 do list[#list + 1] = {part = o[k], name = o[k + 1], value = o[k + 2]} end
    out[i] = {id = s[1], path = s[2], words = s[3], coreSlot = s[4] == 1, part = s[5], options = list}
  end
  return out
end
for k = #cars.covet, 1, -1 do local n = 0 for _ in pairs(cars.covet[k]) do n = n + 1 end assert(n >= 5) end
local function find(items, category, name) for _, i in ipairs(items) do if i.category == category and i.name == name then return i end end end
for car in pairs(cars) do
  local slots = slotsOf(car)
  local part = {}
  for _, s in ipairs(slots) do part[s.path] = s.part end
  local now = function(path) return part[path] end
  local items = rules.items(slots)
  local cats, seen, twice, wrong, chosen = {}, {}, 0, 0, 0
  for _, i in ipairs(items) do
    cats[i.category] = (cats[i.category] or 0) + 1
    if seen[i.id] then twice = twice + 1 end
    seen[i.id] = true
    if rules.chosen(i, now) then chosen = chosen + 1 end
    for _, o in ipairs(i.options) do if type(o.price) ~= 'number' or o.price < 0 or o.price > rules.MOST or o.name == '' then wrong = wrong + 1 end end
  end
  for _, id in ipairs({'vinyl', 'bumpers', 'hood', 'lights', 'wheels', 'tyres', 'engine', 'exhaust', 'gearbox', 'suspension', 'brakes', 'weight', 'details'}) do check(cats[id], car .. ' has ' .. id) end
  check(twice == 0 and wrong == 0, car .. ': no item twice, every option has a name and a price')
  check(chosen > #items * 0.85, car .. ': what is on the car is found: ' .. chosen .. ' of ' .. #items)
  check(#items < #slots * 0.75 and #items > 30, car .. ': ' .. #slots .. ' slots become ' .. #items .. ' things')
  local engine = 0
  for _, i in ipairs(items) do if i.category == 'engine' or i.category == 'gearbox' then for _, o in ipairs(i.options) do if o.key == '' and rules.chosen(i, now) ~= 1 and not i.name:lower():find('cover') then engine = engine + 1 end end end end
  check(engine == 0, car .. ': an engine or a gearbox that is there cannot be left out')
end
do
  local slots = slotsOf('covet')
  local part = {}
  for _, s in ipairs(slots) do part[s.path] = s.part end
  local items = rules.items(slots)
  local all, bumper, lights = find(items, 'wheels', 'All wheels'), find(items, 'bumpers', 'Front Bumper'), find(items, 'lights', 'Headlights')
  local front, order = find(items, 'wheels', 'Front Wheels'), true
  for i = 2, #front.options do order = order and (front.options[i - 1].inch or 0) <= (front.options[i].inch or 0) end
  check(all and #all.slots == 2 and order and front.options[#front.options].inch >= 15, 'wheels: front and rear together, small ones first')
  check(bumper and bumper.options[1].name == 'None' and #bumper.options >= 5, 'the front bumper')
  check(lights and #lights.slots == 2, 'the left and the right headlight are one thing')
  check(find(items, 'spoiler', 'Spoiler').options[1].name == 'None', 'a spoiler may be left out')
  check(rules.category('licenseplate_design_2_1', 'License Plate Design') == nil and rules.category('covet_windshield', 'Windshield') == nil, 'number plates and glass are not shown')
  check(rules.category('mymod_front_bumper_x', 'Front Bumper') == 'bumpers' and rules.category('abc', 'something strange') == nil, 'a car of a mod')
  local b = rules.basket({})
  local was = function(path) return part[path] end
  local path = bumper.slots[1]
  local facts = function(p) for _, i in ipairs(items) do for _, o in ipairs(i.options) do for _, q in pairs(o.parts) do if q == p then return {name = o.name, value = o.value, category = i.category} end end end end end
  local other
  for _, o in ipairs(bumper.options) do if o.parts[path] ~= part[path] and o.price > 0 then other = o end end
  rules.put(b, other.parts, was)
  check(rules.bill(b, facts).total == other.price, 'the bill is the price in the list: ' .. other.price)
  b.want[path .. 'lip/'] = 'some_lip'
  rules.put(b, bumper.options[2].parts, was)
  check(b.want[path .. 'lip/'] == nil, 'what was chosen inside a part goes with it')
  rules.setPaint(b, {1, 0, 0})
  check(rules.bill(b, facts).total >= 250, 'paint costs')
  rules.undo(b) rules.undo(b)
  check(b.paint == nil and b.want[path] == other.parts[path], 'undo goes back one by one')
  rules.put(b, {[path] = part[path]}, was)
  check(b.want[path] == nil, 'the part that is on the car is no change')
  b.owned[other.parts[path]] = true
  rules.put(b, other.parts, was)
  check(rules.bill(b, facts).total == 0 and select(2, rules.cost(other, b.owned)), 'what was bought once is free')
  while rules.undo(b) do end
  check(rules.empty(b), 'and all the way back it is empty')
  check(rules.price('hood', nil) == 350 and rules.price('hood', 0 / 0) == 350 and rules.price('hood', 1e9) == rules.MOST and rules.price('hood', 283) == 280, 'odd prices in mods')
  local s = rules.sliders({['$camber_FR'] = {title = 'Camber', category = 'Wheel Alignment', subCategory = 'Front', type = 'range', unit = 'x', min = 0.95, max = 1.05, default = 1, val = 1, minDis = -5, maxDis = 5, stepDis = 0.1},
    ['$fuel'] = {type = 'range', min = 0, max = 50, val = 5}, ['$odd'] = {type = 'range', min = 1, max = 1}})
  check(#s == 1 and s[1].title == 'Front Camber' and math.abs(rules.real(s[1], 5) - 1.05) < 1e-9 and math.abs(rules.shown(s[1], 1)) < 1e-9 and rules.real(s[1], 99) <= 1.05 + 1e-9, 'sliders: one, in degrees, never too far')
end

---------------------------------------------------------------------------------------------------
print('2. the camera')
do
  local c = camera.new()
  local car = {x = 10, y = 20, z = 5, fx = 0, fy = -1, fz = 0, lx = 1, ly = 0, lz = 0, ux = 0, uy = 0, uz = 1, length = 4, width = 1.7, height = 1.4}
  local last, most
  for look in pairs(camera.LOOKS) do
    camera.to(c, look)
    most = 0
    for _ = 1, 120 do
      camera.update(c, 1 / 60)
      local x, y, z, tx, ty, tz = camera.place(c, car)
      if last then most = math.max(most, math.sqrt((x - last[1]) ^ 2 + (y - last[2]) ^ 2 + (z - last[3]) ^ 2)) end
      last = {x, y, z}
      assert(x == x and tx == tx and ty == ty and tz == tz)
    end
    check(most < 0.5, look .. ': glides, no jump: ' .. most)
    check(last[3] > 5.2 and (last[1] - 10) ^ 2 + (last[2] - 20) ^ 2 > 1, look .. ': above the floor and not in the car')
  end
  camera.to(c, 'front') for _ = 1, 120 do camera.update(c, 1 / 60) end
  local x, y = camera.place(c, car)
  check(y < 20 - 2, 'front is where the car looks to')
  local px, py = camera.place(c, car, function() return 2.5 end)
  check((px - x) ^ 2 + (py - y) ^ 2 > 0.1, 'a wall behind it: it comes nearer')
  camera.move(c, 720, -500, 0) for _ = 1, 200 do camera.update(c, 1 / 60) end
  check(c.now.pitch >= camera.LOW - 0.01 and c.now.dist >= camera.LOOKS.front.dist * camera.NEAR - 0.01, 'the player cannot pull it under the floor or into the car')
end

---------------------------------------------------------------------------------------------------
print('3. a visit')
if not io.open(GAME .. 'common/jbeam/loader.lua') then print('the game is not here, no visit') print(good .. ' good, ' .. bad .. ' bad') if bad > 0 then error('failed', 0) end return end

-- what the loader of the game needs around it
package.path = GAME .. 'common/?.lua;' .. GAME .. '?.lua;' .. GAME .. 'ge/?.lua;' .. package.path
vmType, shipping_build = 'game', true
function nop() end
local errors = {}
function log(level, tag, text) if level == 'E' and tostring(tag):find('beamforspeed') then errors[#errors + 1] = tostring(text) end if os.getenv('SHOW') and tag ~= 'interaction' and (level == 'E' or tostring(tag):find('beamforspeed')) then print('   ', level, tag, text) end end
function require_optional(n) local ok, m = pcall(realRequire, n) return ok and m or nil end
profilerPushEvent, profilerPopEvent, settings = nop, nop, {getValue = nop}
local FILES, index = {}, {}
FS = {findFiles = function(_, dir) local r = {} for _, f in ipairs(index) do if f:sub(1, #dir) == dir then r[#r + 1] = f end end return r end, fileExists = function(_, p) return FILES[p] ~= nil end, stat = nop}
function getCurrentTime() return os.clock() end
os.clockhp = os.clock
Engine = {getStartingArgs = function() return {} end, Audio = {playOnce = nop}}
realRequire('mathlib') realRequire('utils')
local ljson = realRequire('ljson')
local function text(p)
  if FILES[p] then return FILES[p] end
  local f = io.open(p:sub(1, 4) == 'lua/' and GAME .. p:sub(5) or p:sub(1, 5) == '/lua/' and GAME .. p:sub(6) or p:sub(2, 2) == ':' and p or (CARS or '') .. p, 'rb')
  if not f then return nil end
  local s = f:read('*a') f:close() return s
end
function jsonReadFile(p) local s = text(p) return s and ljson.decode(s) or nil end
extensions = {hook = nop, core_locales = {contextTranslate = function(t) return type(t) == 'table' and tostring(t.txt) or t end}, core_vehicles = {}}
_tr = function(s) return s end
local sb, ju = realRequire('string.buffer'), realRequire('jbeam/utils')
ju.stringBufferEncode, ju.stringBufferDecode = function(d) return sb.encode(d) end, function(b) return sb.decode(b) end
local loader = realRequire('jbeam/loader')

local function part(name, slotType, words, value, rest) return ('%q:{"information":{"authors":"us","name":%q,"value":%d},"slotType":%q,%s}'):format(name, words, value, slotType, rest) end
local function flex(mesh, group) return ('"flexbodies":[["mesh","[group]:","nonFlexMaterials"],[%q,["%s"]]]'):format(mesh, group) end
FILES['/vehicles/testcar/testcar.jbeam'] = '{' .. table.concat({
  part('testcar', 'main', 'Test Car', 9000, [=["slots":[["type","default","description"],["testcar_bumper_F","testcar_bumper_F","Front Bumper",{"coreSlot":true}],["testcar_hood","testcar_hood","Hood"],["testcar_spoiler","","Spoiler"],
    ["testcar_engine","testcar_engine","Engine",{"coreSlot":true}],["testcar_suspension_F","testcar_suspension_F","Front Suspension",{"coreSlot":true}],["paint_design","","Paint Design"],["testcar_steer","testcar_steer","Steering Wheel"]],
    "refNodes":[["ref:","back:","left:","up:"],["a","b","c","e"]],
    "flexbodies":[["mesh","[group]:","nonFlexMaterials"],["body",["body"]]],
    "nodes":[["id","posX","posY","posZ"],{"group":"body","nodeWeight":100},["a",0,0,0],["b",0,1,0],["c",1,0,0],["d",1,1,0],["e",0,0,1],["f",1,0,1],["g",0,1,1],["h",1,1,1]],
    "beams":[["id1:","id2:"],{"beamSpring":1000,"beamDamp":10,"beamDeform":1000,"beamStrength":1000},["a","b"],["a","c"],["a","e"],["b","d"],["c","d"],["e","f"],["g","h"],["a","h"]] ]=]),
  part('testcar_bumper_F', 'testcar_bumper_F', 'Front Bumper', 300, '"slots":[["type","default","description"],["testcar_lip","","Front Lip"]],' .. flex('bumper', 'bumper_F') .. ',"nodes":[["id","posX","posY","posZ"],{"group":"bumper_F","nodeWeight":4},["u1",0,-0.2,0],["u2",1,-0.2,0],["u3",0,-0.2,0.3],["u4",1,-0.2,0.3]]'),
  part('testcar_bumper_F_race', 'testcar_bumper_F', 'Race Front Bumper', 900, '"slots":[["type","default","description"],["testcar_lip","","Front Lip"]],' .. flex('bumper_race', 'bumper_F') .. ',"nodes":[["id","posX","posY","posZ"],{"group":"bumper_F","nodeWeight":1},["u1",0,-0.2,0],["u2",1,-0.2,0],["u3",0,-0.2,0.3],["u4",1,-0.2,0.3]]'),
  part('testcar_lip', 'testcar_lip', 'Lip', 120, flex('lip', 'bumper_F')),
  part('testcar_hood', 'testcar_hood', 'Hood', 280, flex('hood', 'hood') .. ',"nodes":[["id","posX","posY","posZ"],{"group":"hood","nodeWeight":4},["h1",0,0,1.1],["h2",1,0,1.1],["h3",0,0.5,1.1]]'),
  part('testcar_hood_vented', 'testcar_hood', 'Vented Hood', 520, flex('hood_vented', 'hood') .. ',"nodes":[["id","posX","posY","posZ"],{"group":"hood","nodeWeight":4},["h1",0,0,1.1],["h2",1,0,1.1],["h3",0,0.5,1.1]]'),
  part('testcar_spoiler_wing', 'testcar_spoiler', 'Wing', 1400, flex('wing', 'wing') .. ',"nodes":[["id","posX","posY","posZ"],{"group":"wing","nodeWeight":2},["w1",0,1,1.3],["w2",1,1,1.3],["w3",0,1.1,1.3]]'),
  part('testcar_engine', 'testcar_engine', 'Small Engine', 2000, '"powertrain":[["type","name","inputName","inputIndex"],["combustionEngine","mainEngine","dummy",0]],"mainEngine":{"torque":[["rpm","torque"],[0,0],[1000,90],[4000,130],[6000,110]],"maxRPM":6500,"inertia":0.1}'),
  part('testcar_engine_big', 'testcar_engine', 'Big Engine', 6000, '"powertrain":[["type","name","inputName","inputIndex"],["combustionEngine","mainEngine","dummy",0]],"mainEngine":{"torque":[["rpm","torque"],[0,0],[1000,190],[4000,330],[6000,310]],"maxRPM":6500,"inertia":0.1}'),
  part('testcar_suspension_F', 'testcar_suspension_F', 'Suspension', 500, '"variables":[["name","type","unit","category","default","min","max","title","description"],["$height_F","range","","Suspension",0,-0.1,0.1,"Ride Height","x",{"subCategory":"Front","minDis":-10,"maxDis":10,"stepDis":0.5}]],'
    .. '"beams":[["id1:","id2:"],{"beamSpring":50000,"beamDamp":10,"beamDeform":1000,"beamStrength":1000,"precompressionRange":"$height_F"},["a","g"],["c","h"]]'),
  part('testcar_paint', 'paint_design', 'Stripes', 400, '"skinName":"stripes"'),
  part('testcar_steer', 'testcar_steer', 'Steering Wheel', 100, '"props":[["func","mesh","idRef:","idX:","idY:","baseRotation","rotation","translation","min","max","offset","multiplier"],["steering","wheel_std","a","b","c",{"x":0,"y":0,"z":0},{"x":0,"y":0,"z":0},{"x":0,"y":0,"z":0},-1,1,0,1]]'),
  part('testcar_steer_race', 'testcar_steer', 'Race Steering Wheel', 300, '"props":[["func","mesh","idRef:","idX:","idY:","baseRotation","rotation","translation","min","max","offset","multiplier"],["steering","wheel_race","a","b","c",{"x":0,"y":0,"z":0},{"x":0,"y":0,"z":0},{"x":0,"y":0,"z":0},-1,1,0,1]]'),
}, ',\n') .. '}'

-- the game, as far as the garage sees it
local world
local function V(x, y, z) return {x = x, y = y, z = z} end
local function newWorld(car, start)
  world = {id = 77, car = car, spawns = 0, alpha = {}, sent = {}, routes = {}, commands = {}, money = 5000, says = {}, repair = 0, paidFor = {}, done = 0, cam = 'orbit', filter = false, queued = nil, broken = false, slow = 0}
  local w = world
  local veh = {}
  w.veh = veh
  function veh:getID() return w.id end
  function veh:getJBeamFilename() return w.car end
  function veh:queueLuaCommand(c) w.commands[#w.commands + 1] = c end
  function veh:setMeshAlpha(a, mesh) w.alpha[mesh] = a w.changes = (w.changes or 0) + 1 end
  function veh:setField(name, _, v) self[name] = v end
  function veh:getDirectionVector() return V(0, -1, 0) end
  function veh:getDirectionVectorUp() return V(0, 0, 1) end
  function veh:getInitialLength() return 4 end
  function veh:getInitialWidth() return 1.7 end
  function veh:getInitialHeight() return 1.4 end
  function veh:getSpawnWorldOOBB() return {getCenter = function() return V(0, 0, 0.7) end} end
  function veh:respawn(s) self.partConfig = s w.waiting, w.wait = s, w.slow end
  function w.make(cfg) -- what core/vehicle/manager.lua does
    if w.queued then cfg.additionalVehicleData = w.queued.data w.queued = nil end
    extensions.hook = function(name, a, b, vehicle, d, c, e) if name == 'onJbeamLoadingPhase2' and w.tuning then w.tuning.onJbeamLoadingPhase2(a, b, vehicle, d, c, e) end end
    local bundle = loader.loadJbeam(w.id, nil, {'/vehicles/' .. w.car .. '/', '/vehicles/common/'}, cfg)
    extensions.hook = nop
    if w.broken then return end
    local had = {}
    local keys = {}
    for k in pairs(bundle.vdata.flexbodies or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do local f = bundle.vdata.flexbodies[k] f.originalMesh = f.mesh if had[f.mesh] then f.mesh = f.mesh .. '_' .. k end had[f.mesh] = true f.meshLoaded = true end
    bundle.config.additionalVehicleData = nil
    bundle.config.paints = bundle.config.paints or {{baseColor = {1, 1, 1, 1}, metallic = 0, roughness = 0.5, clearcoat = 1, clearcoatRoughness = 0}}
    bundle.config.mainPartName, bundle.config.model = bundle.mainPartName, w.car
    w.bundle, w.alpha, w.spawns = bundle, {}, w.spawns + 1
    veh.partConfig = serialize(bundle.config)
    if w.tuning then w.tuning.onVehicleSpawned(w.id) end
  end
  w.make(start or {parts = {}, vars = {}, mainPartName = car})
  return w
end
getObjectByID = function(id) return world.veh and id == world.id and world.veh or nil end
getPlayerVehicle = function() return world.veh end
guihooks = {trigger = function(name, data) if name == 'BeamForSpeedGarage' then world.sent[#world.sent + 1] = data world.last = world.last or {} world.last[data.kind] = data end end}
core_vehicle_manager = {getVehicleData = function() return world.bundle end, queueAdditionalVehicleData = function(data) world.queued = data and {data = data} or nil end,
  liveUpdateVehicleColors = function(_, _, _, p) world.color = p.baseColor end}
core_vehicle_colors = {setVehiclePaint = function(_, p) world.color = p.baseColor world.bundle.config.paints[1] = p world.painted = true end}
createVehiclePaint = function(c, m) return {baseColor = {c.x, c.y, c.z, c.w}, metallic = m[1], roughness = m[2], clearcoat = m[3], clearcoatRoughness = m[4]} end
core_camera = {getActiveCamName = function() return world.cam end, setByName = function(_, n) world.cam = n end, exitCinematicCamera = function() world.cam = 'orbit' end, setPosRot = nop, setFOV = nop, getFovDeg = function() return 60 end}
commands = {isFreeCamera = function() return world.cam == 'free' end}
castRayStatic = function(_, _, far) return far end
core_input_actionFilter = {setGroup = nop, addAction = function(_, _, yes) world.filter = yes end}
-- the router like in the game: guards of the page first, then the old page says that it is gone and the new one that it is there
local guards = assert(loadfile(GAME .. 'ge/extensions/ui/router/managers/guardManager.lua'))()
package.preload['ge/extensions/ui/router/managers/guardManager'] = function() return guards end
local OURS = 'beamforspeed-garage'
extensions.ui_router = {getCurrent = function() return {resolved = world.page} end, navigate = function(name)
  local w = world
  if w.page and w.page.exitGuards and guards.executeGuards(w.page.exitGuards, {name = name}, {}, {routeName = name}).result == false then return {result = false, reason = 'guard_blocked_exit'} end
  w.routes[#w.routes + 1] = name
  local was = w.page and w.page.name
  if name == OURS and w.noScreen then return end
  w.page = {name = name}
  if w.tuning and was == OURS and name ~= OURS then w.tuning.gone() end
  if w.tuning and name == OURS then w.tuning.ready() end
end}

local function visit(car, start)
  loaded['/lua/ge/extensions/beamforspeed/tuning'] = nil
  errors = {}
  local w = newWorld(car, start)
  local t = require('/lua/ge/extensions/beamforspeed/tuning')
  w.tuning = t
  w.owned = {}
  t.setup({money = function() return w.money end, pay = function(n, what) if n > w.money then return false end w.money = w.money - n w.paidFor[#w.paidFor + 1] = what .. n return true end, say = function(s) w.says[#w.says + 1] = s end,
    repair = function() return w.repair end, fuel = function() return 0.4 end, owned = function() return w.owned end, done = function() w.done = w.done + 1 end})
  function w.run(s) -- time goes by
    for _ = 1, math.ceil(s * 30) do
      if w.waiting then
        w.wait = w.wait - 1 / 30
        if w.wait <= 0 then local c = w.waiting w.waiting = nil w.make(deserialize(c)) end
      end
      t.update(1 / 30)
    end
  end
  function w.ready() for _ = 1, 400 do if not t.isOpen() then return false end local S = t.test() if S.phase == 'look' and not S.job and not S.think and not S.thinkIn then return true end w.run(0.1) end return false end
  function w.item(name) for _, i in ipairs(w.last.list.items) do if i.name == name then return i end end end
  function w.opt(i, name) for k, op in ipairs(i.options) do if op.name == name then return k end end end
  function w.seen(mesh) return (w.alpha[mesh] or 1) == 1 end
  function w.parts() local r = {} local function walk(n) if n.chosenPartName and n.chosenPartName ~= '' then r[n.chosenPartName] = true end for _, c in pairs(n.children or {}) do walk(c) end end walk(deserialize(w.veh.partConfig).partsTree) return r end
  function w.clean() -- nothing of the garage is left
    local ours = 0
    for _, f in pairs(w.bundle.vdata.flexbodies) do if type(f) == 'table' and f.beamforspeed then ours = ours + 1 end end
    local hidden = 0
    for _, a in pairs(w.alpha) do if a ~= 1 then hidden = hidden + 1 end end
    return not t.isOpen() and w.filter == false and w.cam == 'orbit' and w.queued == nil and w.routes[#w.routes] == 'play' and ours == 0 and hidden == 0 and w.commands[#w.commands]:find('setFreeze%(0%)') ~= nil and w.done == 1
  end
  return w, t
end

index = {'/vehicles/testcar/testcar.jbeam', '/vehicles/common/nothing.jbeam'}
if not CARS then FILES[index[2]] = '{"nothing":{"information":{"name":"x"},"slotType":"nothing_fits_here"}}' else index[2] = nil for l in io.lines(CARS .. '/index.txt') do index[#index + 1] = l end end
do
  local w, t = visit('testcar')
  local before = w.parts()
  check(t.open('garage') and w.filter and w.cam == 'free' and w.routes[1] == 'beamforspeed-garage', 'open: keys, camera and screen are ours')
  check(w.ready(), 'the garage opens' .. (errors[1] and ': ' .. errors[1] or ''))
  check(w.spawns == 2, 'the car was made anew once: ' .. w.spawns - 1)
  t.cat('bumpers')
  local i = w.item('Front Bumper')
  check(w.last.list.cat == 'bumpers' and i and #i.options == 2 and i.fitted == 1, 'the list of bumpers')
  check(w.seen('bumper') and not w.seen('bumper_race') and not w.seen('wing') and not w.seen('hood_vented'), 'the other parts are on the car, but not to be seen')
  local n = w.spawns
  t.look(i.n, w.opt(i, 'Race Front Bumper'))
  check(not w.seen('bumper') and w.seen('bumper_race') and w.last.mark.see == 'live', 'looking at a bumper shows it in the same moment')
  local changes = w.changes
  t.look(i.n, w.opt(i, 'Race Front Bumper'))
  check(w.changes == changes, 'and nothing is told to the car twice')
  w.run(0.5)
  check(w.last.mark.stats.new.kg < w.last.mark.stats.now.kg, 'the bars follow: it is lighter')
  t.look(i.n, 0)
  check(w.seen('bumper') and not w.seen('bumper_race'), 'looking away takes it off')
  t.choose(i.n, w.opt(i, 'Race Front Bumper')) w.run(0.5)
  check(w.last.state.bill.total == 900 and w.money == 5000 and w.seen('bumper_race'), 'in the basket, not paid')
  local lip = w.item('Front Lip')
  check(lip ~= nil, 'the new bumper has a place for a lip')
  t.look(lip.n, w.opt(lip, 'Lip'))
  local see = w.last.mark.see
  check(see == 'live' and w.seen('lip') or see == 'load', 'a lip on a bumper that is only tried on: ' .. see)
  t.look(lip.n, 0)
  check(w.spawns == n, 'all that without making the car anew')
  t.cat('hood')
  i = w.item('Hood') t.look(i.n, 2) check(w.seen('hood_vented') and not w.seen('hood') and w.seen('bumper_race'), 'two things at once')
  t.cat('spoiler')
  check(w.seen('hood') and not w.seen('hood_vented'), 'another category takes off what was only looked at')
  i = w.item('Spoiler') t.choose(i.n, 2) check(w.seen('wing') and i.options[1].name == 'None', 'a wing where there was none') w.run(0.3)
  t.undo() w.run(0.3) check(not w.seen('wing') and w.last.state.bill.total == 900, 'undo')
  check(not w.parts().testcar_bumper_F_race, 'whoever saves the car now does not get what is not paid for')
  t.paint(1, 0, 0, 0.5, 0.3, false) check(w.color[1] == 1 and w.color[2] == 0 and w.last.state.bill.total == 900, 'a colour is live')
  t.noPaint() check(w.color[2] == 1, 'and gone again')
  t.paint(0, 0, 1, 0.5, 0.3, true) check(w.last.state.bill.total == 1150, 'a colour costs')
  t.cat('engine') i = w.item('Engine') t.look(i.n, w.opt(i, 'Big Engine')) w.run(0.5)
  check(w.last.mark.stats.new.power > 1.8 * w.last.mark.stats.now.power and w.last.mark.stats.new.bars.accel > w.last.mark.stats.now.bars.accel, 'a big engine: more power and acceleration')
  check(w.last.mark.see == 'none' and w.alpha.hood == 0.12, 'nothing to see, but the hood is open: ' .. w.last.mark.see)
  t.look(i.n, 0)
  t.cat('setup') check(w.alpha.hood == 1 and #w.last.list.sliders == 1, 'the hood closes, one slider')
  local many = #w.commands
  t.slide('$height_F', 5) w.run(0.3)
  local cmd = w.commands[#w.commands]
  check(#w.commands > many and select(2, cmd:gsub('{%d+,', '')) == 2 and cmd:find('setPrecompressionRatio') and w.spawns == n, 'the slider lifts the car that stands there, two springs: ' .. cmd:sub(1, 60))
  t.slide('$height_F', 0) w.run(0.3)
  check(w.commands[#w.commands]:find(',1%.00000}') ~= nil, 'and back')
  t.slide('$height_F', -5) w.run(0.3)
  check(t.pay() and w.money == 5000 - 1150 and w.paidFor[1] == 'tuning1150' and w.spawns == n, 'paying is instant')
  check(w.parts().testcar_bumper_F_race and w.owned.testcar.testcar_bumper_F_race, 'and what is paid for is saved with the car and belongs to the player')
  t.cat('bumpers') i = w.item('Front Bumper') check(i.fitted == i.chosen and i.options[i.fitted].name == 'Race Front Bumper' and i.options[1].own, 'both bumpers are ours now')
  t.cat('hood') i = w.item('Hood') t.choose(i.n, 2) w.run(0.3)
  t.leave() check(w.last.state.ask and w.last.state.ask.what == 'leave' and w.last.state.ask.price == 520, 'leaving asks') t.look(i.n, 1)
  t.leave('stay') check(t.isOpen() and not w.last.state.ask, 'stay')
  t.leave() t.leave('drop') w.run(4)
  local after = w.parts()
  check(w.clean(), 'outside nothing is left of the garage') check(w.spawns == n + 1, 'the car was made anew once more, with everything')
  check(after.testcar_bumper_F_race and after.testcar_hood and not after.testcar_hood_vented and before.testcar_bumper_F, 'the car has what was paid for and nothing else')
  check(math.abs(w.bundle.config.vars['$height_F'] + 0.05) < 1e-6 and w.bundle.config.paints[1].baseColor[3] == 1, 'with its height and its colour')
  local fuel = 0 for _, c in ipairs(w.commands) do if c:find('storedEnergy=s.energyCapacity%*0.4000') then fuel = fuel + 1 end end
  check(fuel >= 1, 'and the fuel it had')
  check(#errors == 0, 'no errors: ' .. tostring(errors[1]))
end
do -- things that need the black screen
  local w, t = visit('testcar') t.open() w.ready()
  local n = w.spawns
  t.cat('vinyl') local i = w.item('Paint Design') t.look(i.n, 2) check(w.last.mark.see == 'later', 'a vinyl cannot be shown at once: ' .. w.last.mark.see)
  t.choose(i.n, 2) check(w.last.state.black ~= nil and t.test().job, 'so the screen goes black') check(w.ready() and w.spawns == n + 1 and w.bundle.config.partsTree.children.paint_design.chosenPartName == 'testcar_paint', 'and then it is on the car')
  check(not w.parts().testcar_paint, 'still not saved')
  t.cat('weight') i = w.item('Steering Wheel') t.look(i.n, 2) check(w.last.mark.see == 'later' and w.seen('wheel_std'), 'a steering wheel is seen later, and the old one stays')
  t.leave() t.leave('drop') w.run(4) check(w.clean() and not w.parts().testcar_paint, 'and off again without paying')
end
do -- money and repair
  local w, t = visit('testcar') w.repair, w.money = 700, 600
  t.open() w.run(0.5) check(w.last.state.ask.what == 'repair' and not w.last.state.ask.can and w.spawns == 1, 'a broken car: asks first')
  t.leave('pay') w.run(1) check(w.spawns == 1 and w.last.no, 'no money, no repair') t.leave('drop') check(w.clean() and w.spawns == 1, 'and the car was not touched')
  w, t = visit('testcar') w.repair, w.money = 700, 800
  t.open() w.run(0.5) t.leave('pay') check(w.ready() and w.money == 100 and w.paidFor[1] == 'repair700', 'repaired and in')
  t.cat('spoiler') local i = w.item('Spoiler') t.choose(i.n, 2) w.run(0.3) check(not t.pay() and w.money == 100 and w.last.no, 'too expensive')
  t.leave() t.leave('pay') check(t.isOpen() and w.spawns == 2, 'buying and leaving does not work either') t.leave() t.leave('drop') w.run(4) check(w.clean(), 'leaving does')
end
do -- what can go wrong
  local w, t = visit('testcar') w.broken = true
  t.open() w.run(60) check(not t.isOpen() and w.filter == false and w.cam == 'orbit' and w.done == 1 and w.says[1], 'the car never comes back: out, and told so')
  check(w.waiting == nil and deserialize(w.veh.partConfig).partsTree ~= nil, 'with the old parts ordered')
  w, t = visit('testcar') w.noScreen = true t.open() w.run(12) check(w.clean() and w.says[1], 'the screen never comes up: out')
  check(w.spawns == 1, 'and the car was never touched') local shown = 0 for _, r in ipairs(w.routes) do if r == 'beamforspeed-garage' then shown = shown + 1 end end check(shown == 2, 'the screen was asked for twice')
  w, t = visit('testcar') w.noScreen = true t.open() w.run(1) w.noScreen = false w.run(1.5) check(w.ready() and t.isOpen(), 'a screen that comes at the second try: the garage opens')
  -- Escape: the game goes "back" to the road by itself. 23 Dec: that ended the visit with an error
  local nav = extensions.ui_router.navigate
  w, t = visit('testcar') t.open() w.ready() w.last.key = nil
  local r = nav('play') check(r and r.result == false and w.last.key and w.last.key.name == 'back' and w.page.name == 'beamforspeed-garage', 'Escape: the page stays and gets the key')
  t.heard() w.run(4) check(t.isOpen() and not w.says[1], 'and nothing ends')
  for _ = 1, 8 do nav('play') t.heard() w.run(0.1) end nav('pause') t.heard() check(t.isOpen() and w.page.name == 'beamforspeed-garage', 'Escape again and again: still there')
  t.leave() w.run(4) check(w.clean() and w.page.name == 'play' and w.page.exitGuards == nil, 'leaving works, and no guard stays behind')
  w, t = visit('testcar') t.open() w.ready() nav('play') local n = 0 while t.isOpen() and n < 100 do w.run(0.1) n = n + 1 end check(w.clean() and n <= 35, string.format('a page that is dead lets go after %.1f s', n / 10))
  w, t = visit('testcar') t.open() w.ready() nav('play') w.run(1.6) nav('play') w.run(1) check(t.isOpen() and w.page.name == 'beamforspeed-garage', 'a second Escape on a dead page goes through, and the page is loaded anew')
  t.gone() w.page = {name = 'play'} w.run(0.5) check(w.clean(), 'when it is lost a second time: out')
  w, t = visit('testcar') t.open() w.ready() nav('menu.freeroamLevels') n = 0 while t.isOpen() and n < 100 do w.run(0.1) n = n + 1 end check(not t.isOpen() and w.filter == false and w.cam == 'orbit' and n <= 5, string.format('another page was opened: out after %.1f s', n / 10))
  w, t = visit('testcar') t.open() w.ready() t.cat('spoiler') t.choose(w.item('Spoiler').n, 2) t.close() w.run(0.5) check(w.clean() and not w.parts().testcar_spoiler_wing, 'closed from outside: without what is not paid')
  w, t = visit('testcar') t.open() w.ready() w.veh = nil t.update(0.03) check(not t.isOpen() and w.filter == false and w.done == 1, 'the car is gone: out')
  w, t = visit('testcar') local real = load.inject load.inject = function() error('oops') end t.open() w.run(8) load.inject = real check(t.isOpen() and #errors == 1, 'no parts could be added: the garage still works, one line in the log')
  t.leave() w.run(4) check(w.clean(), 'and lets go')
  w, t = visit('testcar') real = load.run load.run = function() error('oops') end t.open() w.run(8) load.run = real w.run(1) check(not t.isOpen() and w.filter == false and w.says[1] and w.parts().testcar_bumper_F, 'the parts cannot be read: out, the car as it was')
  w, t = visit('testcar') w.bundle = nil check(t.open() == false and w.filter == false and #w.routes == 0, 'no data about the car: does not even open')
  w, t = visit('testcar') t.open() w.run(0.2) for _, f in ipairs({'cat', 'look', 'choose', 'undo', 'slide', 'paint', 'orbit', 'pay', 'noPaint'}) do t[f]('x', 1) end check(t.isOpen(), 'keys while the screen is black do nothing')
  w.ready() t.look(999, 1) t.choose(999, 1) t.cat('nonsense') t.slide('nothing', 1) t.leave('nonsense') check(true, 'nonsense from the screen does nothing')
end

if CARS and CAR then
  print('4. ' .. CAR)
  local model, name = CAR:match('([^:]+):(.+)')
  local pc = jsonReadFile('/vehicles/' .. model .. '/' .. name .. '.pc')
  local w, t = visit(model, {parts = pc.parts, vars = pc.vars, mainPartName = pc.mainPartName})
  local start = w.parts()
  local at = os.clock() t.open() check(w.ready(), 'opens: ' .. tostring(errors[1])) print(('   in after %.1f s of work, most of it the loader of the game'):format(os.clock() - at))
  local n, slowest = w.spawns, 0
  do
    local S, sum, line = t.test(), {}, {}
    for key, i in pairs(S.infos) do local c = S.categoryOf[key:match('^(.*)|')] or '?' sum[c] = (sum[c] or 0) + i.meshes end
    for c, x in pairs(sum) do line[#line + 1] = c .. ' ' .. x end
    table.sort(line)
    print('   meshes of the parts that were read: ' .. table.concat(line, ', '))
  end
  for _, c in ipairs(w.last.state.cats) do
    t.cat(c.id)
    local see = {}
    for _, i in ipairs(w.last.list.items) do
      for k = 1, #i.options do if t.isOpen() and not t.test().job then local a = os.clock() t.look(i.n, k) slowest = math.max(slowest, os.clock() - a) see[w.last.mark.see] = (see[w.last.mark.see] or 0) + 1 end end
      t.look(i.n, 0)
    end
    print(('   %-11s %2d things  live %3d  nothing to see %3d  later %3d  to be fetched %3d'):format(c.id, #w.last.list.items, see.live or 0, see.none or 0, see.later or 0, see.load or 0))
  end
  print(('   the slowest look %.1f ms'):format(slowest * 1000))
  -- shown must be what the game itself would show
  local wrong, tried = 0, 0
  for _, c in ipairs({'bumpers', 'hood', 'wheels', 'tyres', 'lights', 'body', 'spoiler', 'brakes', 'suspension', 'exhaust'}) do
    t.cat(c)
    for _, i in ipairs(w.last.list.items) do
      local k = i.chosen == 1 and 2 or 1
      t.look(i.n, k)
      if w.last.mark.see == 'live' and tried < 40 then
        tried = tried + 1
        local S = t.test()
        local cfg = {partsTree = load.with(S.paid.tree, S.hover.parts), vars = S.paid.vars, mainPartName = S.paid.main}
        local facts = assert(load.run(S.game, S.io, cfg))
        local want, have = {}, {}
        for _, m in ipairs(facts.meshes) do want[m.mesh] = (want[m.mesh] or 0) + 1 end
        for _, f in pairs(w.bundle.vdata.flexbodies) do if type(f) == 'table' and w.seen(f.mesh) then have[f.originalMesh] = (have[f.originalMesh] or 0) + 1 end end
        local off = {}
        for m, x in pairs(want) do if have[m] ~= x then off[#off + 1] = m .. ' ' .. (have[m] or 0) .. '/' .. x end end
        for m, x in pairs(have) do if not want[m] then off[#off + 1] = m .. ' ' .. x .. '/0' end end
        if off[1] then wrong = wrong + 1 print('   not the same: ' .. c .. ', ' .. i.name .. ' -> ' .. i.options[k].name .. ': ' .. table.concat(off, ', '):sub(1, 220)) end
      end
      t.look(i.n, 0)
    end
  end
  check(wrong <= tried * 0.1, 'what is shown is what the game would make: ' .. tried - wrong .. ' of ' .. tried)
  check(w.spawns == n, 'without making the car anew')
  t.cat('wheels')
  local wheels = w.last.list.items[1]
  for _, i in ipairs(w.last.list.items) do if #i.options > #wheels.options then wheels = i end end
  t.look(wheels.n, #wheels.options) local see = w.last.mark.see
  w.run(1) w.ready()
  for _, i in ipairs(w.last.list.items) do if i.name == wheels.name then wheels = i end end
  t.look(wheels.n, #wheels.options)
  check(see == 'load' and w.last.mark.see == 'live' and w.spawns == n + 1, 'the last of ' .. #wheels.options .. ' wheels is fetched when the player stays on it: ' .. see .. ', ' .. w.last.mark.see)
  t.look(wheels.n, 0)
  t.cat('setup')
  local moved, slow = {}, 0
  for _, s in ipairs(w.last.list.sliders) do
    local c = #w.commands
    t.slide(s.name, s.value + (s.to - s.value) * 0.5)
    for _ = 1, 20 do local a = os.clock() t.update(1 / 30) slow = math.max(slow, os.clock() - a) end
    local cmd = w.commands[#w.commands]
    if #w.commands > c and cmd:find('Precompression') then moved[#moved + 1] = s.title .. ' ' .. select(2, cmd:gsub('{%d+,', '')) end
    t.slide(s.name, s.value) w.run(0.5)
  end
  print('   ' .. #w.last.list.sliders .. ' sliders, live on the car (beams): ' .. table.concat(moved, ', '))
  print(('   the longest frame with them %.0f ms'):format(slow * 1000))
  t.leave() if w.last.state.ask then t.leave('drop') end w.run(6) check(w.clean(), 'and out')
  local same = true for p in pairs(start) do same = same and w.parts()[p] end
  check(same, 'with the parts it came with')
  check(#errors == 0, 'no errors: ' .. table.concat(errors, ' | '))
end

print(good .. ' good, ' .. bad .. ' bad')
if bad > 0 then error('failed', 0) end
