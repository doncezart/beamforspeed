-- The stand-in for dashboards that are drawn by a web page: run from the scratch root with run_lua.py
package.path = 'policecommand/?.lua;' .. package.path
local good, bad = 0, 0
local function check(ok, what) if ok then good = good + 1 print('  ok    ' .. what) else bad = bad + 1 print('  FAIL  ' .. what) end end
local S = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/screens.lua')
local nav, abs = {fileName = 'beamNavigator', name = 'nav', screen = 1}, {fileName = 'adaptiveBrakes'}
local function car() return {controller = {[1] = nav, [2] = abs, [3] = {fileName = 'gauges/genericGauges'}, [4] = {fileName = 'etkGauges', name = 'x'}}} end
local c = car()
check(S.strip(c, {additionalVehicleData = {beamforspeedNoScreen = true}}) == 3, 'three dashboards go dark')
check(c.controller[1].fileName == S.STANDIN and c.controller[1].bfsScreen == 'beamNavigator' and c.controller[1].name == 'nav' and c.controller[1].screen == 1, 'what it was is kept')
check(nav.fileName == 'beamNavigator' and not nav.bfsScreen, "the game's own row is not touched")
check(c.controller[2] == abs, 'brakes stay')
for _, config in ipairs({false, {}, {additionalVehicleData = {}}, {additionalVehicleData = 'x'}}) do local d = car() check(S.strip(d, config) == 0 and d.controller[1] == nav, "the player's car: as it is") end
check(S.strip({}, {additionalVehicleData = {beamforspeedNoScreen = true}}) == 0 and S.strip(nil, nil) == 0, 'nothing there')
-- in the car
nop = function() end
local queued, log_ = {}, {}
playerInfo = {anyPlayerSeated = false}
obj = {queueLuaCommand = function(_, s) queued[#queued + 1] = s end}
local D = dofile('policecommand/lua/vehicle/controller/beamforspeed/darkScreen.lua')
D.name = 'nav'
controller = {getController = function(n) return n == 'nav' and D or nil end, unloadControllerExternal = function(n) log_[#log_ + 1] = 'out ' .. n end, loadControllerExternal = function(f, n, d) log_[#log_ + 1] = 'in ' .. f .. ' ' .. n .. ' ' .. tostring(d.screen) end}
D.init(c.controller[1])
for _ = 1, 100 do D.updateGFX(0.05) end check(#queued == 0, 'nobody sits in it: dark')
playerInfo.anyPlayerSeated = true
for _ = 1, 100 do D.updateGFX(0.05) end check(#queued == 1, 'he sits in it: asked once')
for _, s in ipairs(queued) do assert(loadstring(s))() end
check(log_[1] == 'out nav' and log_[2] == 'in beamNavigator nav 1' and #log_ == 2, 'the real one is back: ' .. table.concat(log_, ', '))
print(good .. ' ok, ' .. bad .. ' failed') print(bad == 0 and 'RESULT: all ok' or 'RESULT: WRONG')
