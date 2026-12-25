-- The powers as the display gets them, through extras.lua. Usage: run_lua.py dev_tests/extras_test.lua
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
log, nop = function() end, function() end
Engine = {Audio = {playOnce = nop}}
vec3 = function(x, y, z) return {x = x or 0, y = y or 0, z = z or 0, set = nop} end; ColorF, ColorI, String = vec3, vec3, tostring
vmin = nop
core_input_bindings = {getControlForAction = function(a) return ({beamforspeed_power = 'y', beamforspeed_nextPower = 'u'})[a] end}
FS = {fileExists = function() return true end}
map = {objects = {}}
local E = require('/lua/ge/extensions/beamforspeed/extras')
E.trafficOn = false
E.start({say = nop})
local bad = 0
local function check(ok, what) if not ok then bad = bad + 1 end print((ok and 'ok   ' or 'WRONG ') .. what) end
local hud = {}
E.fields(hud)
check(hud.powersN == 0 and hud.powersKey == 'y' and hud.powersNextKey == 'u', 'the count is there from the first message on, and both keys')
check(#hud.powers == 4 and hud.powers[1].pick and hud.powers[1].count == 2 and hud.powers[1].max == 2 and hud.powers[1].wait == nil, 'how many of each')
E.next() E.fields(hud)
check(hud.powersN == 1 and hud.powers[2].pick and not hud.powers[1].pick, 'next: the count goes up and the new one is picked in the same message')
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' WRONG')
