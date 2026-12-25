-- What gadgetView.flares hands to the game for a spike strip, for dev_tests/strip_picture.py. Prints: metres, alpha, picture, place, direction, size, colour
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = GAME .. '?.lua;' .. package.path
table.clear = require('table.clear') pcall(function() table.new = require('table.new') end)
nop, log = function() end, function(_, _, m) print('LOG ' .. tostring(m)) end
dofile(GAME .. 'mathlib.lua')
local night, length = arg[1] == 'night', tonumber(arg[2] or 3.9)
ColorF = function(r, g, b, a) return {r = r, g = g, b = b, a = a} end
FS = {fileExists = function() return true end}
be = {getSurfaceHeightBelow = function() return 0 end}
core_environment = {getLightState = function() return {isNight = night} end}
scenetree, createObject = {findObject = nop, findObjectById = nop}, function() return {setField = nop, registerObject = nop, getId = function() return 1 end} end
local at
Engine = {Render = {DynamicDecalMgr = {addDecals = function(list, n)
  for i = 1, n do
    local d = list[i]
    print(string.format('D %g %s %.3f %.3f %.3f %.4f %.4f %.3f %.3f %.3f %.3f %.3f %.3f', at, d.texture, d.position.x, d.position.y, d.position.z, d.forwardVec.x, d.forwardVec.y, d.scale.x, d.scale.y, d.color.r, d.color.g, d.color.b, d.color.a))
  end
end}}}
os.clock = function() return 1.15 end
package.path = '?.lua;' .. package.path
local view = dofile('policecommand/lua/ge/extensions/policecommand/gadgetView.lua')
local radius, open = 5.5, 2 * 5.5 + 0.3 - length -- the same as in lib/support.lua, on the right side
local site = {x = 0, y = 0, dx = 0, dy = 1, spikes = true, open = {at = open * 0.5 - radius, width = open}}
local strip = {x = radius + 0.3 - length * 0.5, y = 0, z = 0, dx = 0, dy = 1, length = length, site = site}
for k = 3, #arg do at = tonumber(arg[k]) view.flares({strip}, {x = 1.6, y = -at}) end
