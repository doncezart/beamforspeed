-- The switches of the car next to the speedometer: vehicle beamforspeed/controls.lua and ge beamforspeed/cockpit.lua, with cars that are only tables.
-- python dev_tests/run_lua.py dev_tests/controls_test.lua
local good, bad = 0, 0
local function check(yes, what) if yes then good = good + 1 else bad = bad + 1 print('  FAIL  ' .. what) end end
log = function(_, _, text) print('  log: ' .. tostring(text)) bad = bad + 1 end

local out = {} -- what the car says to the game side
obj = {getId = function() return 7 end, queueGameEngineLua = function(_, text) out[#out + 1] = text end}
local V = {}   -- the car of this test
controller = {getAllControllers = function() return V.controllers or {} end}
powertrain = {getDevices = function() return V.devices or {} end, setDeviceMode = function(name, mode) V.devices[name].mode = mode V.set = (V.set or 0) + 1 end}
electrics = {values = {}}
wheels = {wheelRotators = {}, toggleABSBehavior = function() electrics.values.hasABS = not electrics.values.hasABS end}
local C = dofile('policecommand/lua/vehicle/extensions/beamforspeed/controls.lua')

-- a controller 'driveModes': steps = {{key, name, controllers it sets...}, ...}
local function steps(name, about, list)
  local at, keys, byKey = 1, {}, {}
  for i, s in ipairs(list) do keys[i], byKey[s[1]] = s[1], {name = s[2], settings = s[3] and {{controllerName = s[3]}} or {}} end
  v.data[name] = about
  v.data.controller[#v.data.controller + 1] = {fileName = 'driveModes', name = name, enabledModes = keys, defaultMode = keys[1]}
  return {name = name, typeName = 'driveModes', getCurrentDriveModeKey = function() return keys[at] end, getDriveModeData = function(k) return byKey[k] end, nextDriveMode = function() at = at % #keys + 1 end}
end
local function new() v = {data = {controller = {}}} V = {controllers = {}, devices = {}} electrics.values.hasABS = nil wheels.wheelRotators = {} out = {} C.hello(true) end
local function pass(s) for _ = 1, math.floor(s / 0.05 + 0.5) do C.updateGFX(0.05) end end
local function says() local t = {} for i, c in ipairs(C.list()) do t[i] = c.name .. '=' .. c.state .. (c.tone ~= '' and '/' .. c.tone or '') end return table.concat(t, ' ') end
local function diff(name, uiName, mode, modes) V.devices[name] = {name = name, uiName = uiName, type = 'differential', mode = mode, defaultMode = mode, availableModes = modes or {'open', 'locked'}, uiSimpleModeControl = true} end

pass(1) check(#out == 0, 'nobody asked: silent')
new() pass(1) check(says() == '' and #out == 1 and out[1]:find('heard(7,{})', 1, true), 'a plain car: it says once that it has nothing')

-- a sports car with drive modes that set the ESC, and ABS
new() wheels.wheelRotators = {[0] = {hasABS = true}, {hasABS = true}} electrics.values.hasABS = true
V.controllers.a = steps('driveModes', {}, {{'comfort', 'Comfort', 'yawControl'}, {'ttSportPlus', 'ttSport+', 'yawControl'}, {'off', 'ESC & TC Off', 'tractionControl'}})
V.controllers.b = {name = 'esc', typeName = 'esc', getCurrentConfigData = function() return {name = 'ESC On'} end}
pass(1) check(says() == 'ESC=Comfort ABS=On', 'ESC with its steps only once, and ABS: ' .. says()) check(#out == 1, 'said once, not five times a second')
C.next('dm:driveModes') check(says() == 'ESC=Sport+ ABS=On' and #out == 2, 'next step, said at once: ' .. says())
C.next('dm:driveModes') check(says() == 'ESC=Off/off ABS=On', 'off is marked: ' .. says()) C.next('dm:driveModes') check(says() == 'ESC=Comfort ABS=On', 'and round')
C.next('abs') check(says() == 'ESC=Comfort ABS=Off/off', 'ABS off: ' .. says()) C.next('abs') check(says() == 'ESC=Comfort ABS=On', 'and on: ' .. says())

-- only the plain ESC of older cars, and one without
new() local on = true V.controllers.b = {name = 'esc', typeName = 'esc', getCurrentConfigData = function() return {name = on and 'ESC On' or 'ESC Off'} end, toggleESCMode = function() on = not on end}
pass(0.5) check(says() == 'ESC=On', 'ESC of its own: ' .. says()) C.next('esc') check(says() == 'ESC=Off/off', 'switched: ' .. says())
new() V.controllers.b = {name = 'esc', typeName = 'esc', getCurrentConfigData = function() end} pass(0.5) check(says() == '', 'the controller is there but the car has no ESC')

-- an off-roader: transfer case and lockers by controllers
new()
V.controllers = {steps('transfercaseControl', {uiName = 'Transfer Case'}, {{'2h', '2WD High Gear'}, {'4h', '4WD High Gear'}, {'4l', '4WD Low Gear'}}), steps('frontLockControl', {uiName = 'Front Locker'}, {{'off', 'Unlocked'}, {'on', 'Locked'}}),
  steps('rearLockControl', {}, {{'off', 'Unlocked'}, {'on', 'Locked'}}), steps('splitterControl', {}, {{'a', 'High'}, {'b', 'Low'}}), steps('driveModesOne', {}, {{'a', 'Only one'}})}
diff('rearDiff', 'Rear Differential', 'open') -- the one the locker switches
pass(0.5) check(says() == 'DRIVE=2WD DIFF F=Open DIFF R=Open', 'transfer case and both lockers, no splitter and nothing with one step: ' .. says())
C.next('dm:transfercaseControl') C.next('dm:transfercaseControl') C.next('dm:rearLockControl') check(says() == 'DRIVE=4 Low/on DIFF F=Open DIFF R=Locked/on', 'switched: ' .. says())

-- the powertrain itself
new() diff('rearDiff', 'Rear Differential', 'open') V.devices.driveshaft_F = {name = 'driveshaft_F', type = 'shaft', mode = 'disconnected', defaultMode = 'disconnected', availableModes = {'connected', 'disconnected'}, uiSimpleModeControl = true}
V.devices.rangebox = {name = 'rangebox', type = 'rangeBox', mode = 'high', availableModes = {'high', 'low'}, uiSimpleModeControl = true}
for _, s in ipairs({'L', 'R'}) do V.devices['hub' .. s] = {name = 'hub' .. s, type = 'shaft', connectedWheel = 'F' .. s, mode = 'connected', defaultMode = 'connected', availableModes = {'connected', 'disconnected'}, uiSimpleModeControl = true} end
V.devices.engine = {name = 'mainEngine', type = 'combustionEngine'}
pass(0.5) check(says() == 'DRIVE=2WD RANGE=High DIFF=Open HUBS=On', 'one differential needs no place in its name: ' .. says())
C.next('pt:DRIVE') C.next('pt:RANGE') C.next('pt:DIFF R') check(says() == 'DRIVE=4WD/on RANGE=Low/on DIFF=Locked/on HUBS=On', 'all of them switched: ' .. says())
V.set = 0 C.next('pt:HUBS') check(V.set == 2 and V.devices.hubL.mode == 'disconnected' and V.devices.hubR.mode == 'disconnected', 'both hubs together')
diff('frontDiff', 'Front Differential', 'lsd', {'lsd', 'locked'}) pass(0.5) check(says():find('DIFF F=LSD DIFF R=Locked/on', 1, true), 'new parts: it notices by itself: ' .. says())
V.devices.rearDiff.isPhysicallyDisconnected = true pass(0.5) check(not says():find('DIFF R') and says():find('DIFF=LSD', 1, true), 'torn off: gone')
local n = #out check(C.next('pt:DIFF R') == false and #out == n + 1, 'a switch that is gone: does nothing, and says what there is')

-- launch control, and one part that is broken
new() local ready = false V.controllers = {{name = 'twoStep', typeName = 'twoStepLaunch', getState = function() return {twoStep_enabled = ready} end, toggleTwoStep = function() ready = not ready end}}
pass(0.5) check(says() == 'LAUNCH=Off', 'launch control: ' .. says()) C.next('launch') check(says() == 'LAUNCH=On/on', 'armed: ' .. says())
local quiet, logged = log, 0 log = function() logged = logged + 1 end V.controllers[2] = {name = 'x', typeName = 'driveModes', getCurrentDriveModeKey = function() error('no') end} pass(3) check(says() == 'LAUNCH=On/on' and logged == 1, 'one that fails: the others stay, one line in the log') log = quiet

-- it ends by itself, and starts again
new() pass(1) n = #out pass(8) diff('rearDiff', '', 'open') pass(1) check(#out == n, 'nobody there any more: it stops looking') C.hello(false) pass(0.5) check(#out == n + 1, 'back: it goes on')

for _, w in ipairs({{'ESC & TC Off', 'Off'}, {'ttSport+', 'Sport+'}, {'Drift Mode', 'Drift'}, {'High (Center Diff Locked)', 'High lock'}, {'Low (Center Diff Locked)', 'Low lock'}, {'4WD Low Gear', '4 Low'}, {'2WD', '2WD'}, {'Unlocked', 'Open'}, {'Limited Slip', 'LSD'}, {'Lock 50%', '50%'}, {'auto', 'Auto'},
  {'Offroad', 'Offroad'}, {'Sport', 'Sport'}, {'Some very long name', 'Some'}}) do check(C.short(w[1]) == w[2], w[1] .. ' -> ' .. C.short(w[1])) end

-- the game side
local cmds, sent, cars = {}, {}, {}
local function auto(id) cars[id] = {x = 10, queueLuaCommand = function(_, t) cmds[#cmds + 1] = id .. ' ' .. t end, getSpawnWorldOOBB = function() return {getCenter = function() return {x = cars[id].x, y = 20, z = 1} end} end,
  getDirectionVectorXYZ = function() return 0, 1, 0 end, getVelocityXYZ = function() return 1, 2, 3 end} end
auto(7) auto(8)
getObjectByID = function(id) return cars[id] end
guihooks = {trigger = function(name, p) sent[#sent + 1] = name .. ' ' .. table.concat({p[2], p[3], p[4], p[5], p[6], p[7]}, ' ') end}
core_camera = {getForward = function() return {x = 0, y = 1, z = 0} end}
package.preload['/lua/ge/extensions/beamforspeed/carcard'] = function() return setmetatable({}, {__index = function() return function() end end}) end -- has its own test
local K = dofile('policecommand/lua/ge/extensions/beamforspeed/cockpit.lua')
K.start() K.update(0.1, 7) check(#cmds == 1 and cmds[1]:find('^7 .*extensions.load') and cmds[1]:find('hello(true)', 1, true), 'the car gets its part and is asked')
for _ = 1, 10 do K.update(0.1, 7) end check(#cmds == 1, 'not with every picture')
local L = {{id = 'a', name = 'ESC', state = 'On'}, {id = 'b', name = 'ABS', state = 'On'}, {id = 'c', name = 'DIFF', state = 'Open'}}
K.heard(8, L) local hud = {} K.fields(hud) check(#hud.controls == 0, 'another car says something: not ours')
K.heard(7, L) K.fields(hud) check(#hud.controls == 3 and hud.controls[1].pick and not hud.controls[2].pick and hud.controlsKey == ']' and hud.controlsNextKey == '[', 'three, the first one is picked, and the keys')
K.next() K.next() K.fields(hud) check(hud.controls[3].pick and not hud.controls[1].pick, 'two further') K.use() check(cmds[#cmds]:find('next("c")', 1, true), 'the picked one is switched')
K.heard(7, {L[3], L[1]}) K.fields(hud) check(hud.controls[1].pick, 'the car has changed: the picked one stays') K.heard(7, {L[1]}) K.fields(hud) check(hud.controls[1].pick, 'gone: the first one')
for _ = 1, 25 do K.update(0.1, 7) end check(cmds[#cmds]:find('hello(false)', 1, true), 'known: only asked to go on')
K.update(0.1, 8) K.fields(hud) check(#hud.controls == 0 and cmds[#cmds - 1]:find('^7 .*unload') and cmds[#cmds]:find('^8 .*load'), 'another car: the old one is let go') n = #cmds check(not K.use() and not K.next() and #cmds == n, 'nothing there: the keys do nothing')
K.update(0.1, nil) K.fields(hud) check(#hud.controls == 0, 'on foot: nothing')
K.pose(7) check(sent[1] == 'BeamForSpeedPose 10 20 0 0 1 2', 'where it is: ' .. tostring(sent[1])) K.pose(7) check(#sent == 1, 'nothing moves: not sent again') cars[7].x = 11 K.pose(7) check(#sent == 2, 'moved: sent') K.pose(nil) K.pose(99) check(#sent == 2, 'no car: nothing')
K.update(0.1, 7) K.stop() check(cmds[#cmds]:find('^7 .*unload'), 'the end: let go')
print(good .. ' ok, ' .. bad .. ' failed') if bad > 0 then error('failed') end
