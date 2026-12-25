-- cashview.lua with a small stand-in for the game: where the circle goes, that nothing is left over, and how much is drawn.
-- Run: python dev_tests/run_lua.py dev_tests/cashview_test.lua     It does not prove how it looks: that takes the game.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = 'policecommand/?.lua;?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear') pcall(function() table.new = require('table.new') end)
log = function(l, _, m) if l ~= 'I' then print(l .. ' ' .. m) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local n, wrong = 0, 0
local function check(name, ok, what) n = n + 1 if not ok then wrong = wrong + 1 print('WRONG ' .. name .. ' ' .. tostring(what or '')) end end

local FILES = true
local made, sets, sounds, decalCalls, lastDecal = {}, 0, {}, 0, nil
local function object() local o = {fields = {}, setField = function(s, k, _, v) s.fields[k] = v sets = sets + 1 end, updateInstanceRenderData = function() end,
  registerObject = function(s, name) s.id = 1000 + #made s.name = name made[#made + 1] = s end, getId = function(s) return s.id end, delete = function(s) s.gone = true end,
  setPosRot = function(s, x, y, z, a, b, c, d) s.x, s.y, s.z, s.q = x, y, z, {a, b, c, d} end, setScale = function(s, v) s.big = {v.x, v.y, v.z} end} return o end
createObject, simObjectExists = object, function(o) return not o.gone end
scenetree = {findObject = function(name) for _, o in ipairs(made) do if o.name == name and not o.gone then return o end end end, findObjectById = function(id) for _, o in ipairs(made) do if o.id == id and not o.gone then return o end end end}
FS = {fileExists = function(_, f) return FILES and io.open('policecommand/' .. f:gsub('^/', '')) ~= nil end}
loadJsonMaterialsFile = function() end
ColorF = function(r, g, b, a) return {r = r, g = g, b = b, a = a} end
Engine = {Render = {DynamicDecalMgr = {addDecals = function(d, k) decalCalls, lastDecal = decalCalls + 1, d[1] check('one picture', k == 1) end}}, Audio = {intercomPlayPacenote = function(p) sounds[#sounds + 1] = p.filename return 1 end}}
local lines = 0
debugDrawer = {drawCylinder = function() lines = lines + 1 end, drawSphere = function() lines = lines + 1 end}
core_environment = {getLightState = function() return {isNight = false} end}
core_camera = {getPosition = function() return vec3(0, -30, 3) end}
-- the truck: 6 x 2.4 x 3 m at 0,0, looking along +Y. half: its axes
local truck = {half = {{1.2, 0, 0}, {0, 3, 0}, {0, 0, 1.5}}, dir = {0, 1, 0}, z = 1.5}
local walls, floorAt = {}, function() return 0 end
be = {getObjectOOBBCenterXYZ = function() return 0, 0, truck.z end, getObjectOOBBHalfAxisXYZ = function(_, _, i) return unpack(truck.half[i + 1]) end, getSurfaceHeightBelow = function(_, p) return floorAt(p.x, p.y) end}
castRayStatic = function(from, dir, d) -- walls: {ux, uy, how far}
  for _, w in ipairs(walls) do if dir.x * w[1] + dir.y * w[2] > 0.9 and w[3] < d then return w[3] end end return d end
getObjectByID = function() return {getDirectionVector = function() return vec3(unpack(truck.dir)) end} end

local C = require('lua/ge/extensions/beamforspeed/cashview')
check('the shapes are made', C.prepare() == true and #made == 7, #made)
for _, o in ipairs(made) do check('hidden at first', o.hidden == true and o.canSave == false and o.fields.collisionType == 'None') end

local function at() local x, y, z, r, bx, by, bz, side = C.place(1) return {x = x, y = y, z = z, r = r, bx = bx, by = by, bz = bz, side = side} end
local p = at() check('behind', p.side == 'behind' and math.abs(p.x) < 0.01 and math.abs(p.y + 3 + C.BEHIND) < 0.01 and p.z == 0, p.side .. ' ' .. p.y)
check('the bags come out of the doors', math.abs(p.by + 3) < 0.01 and p.bz > 0.8 and p.bz < 2)
walls = {{0, -1, 5}} p = at() check('a wall behind: beside it, on the right', p.side == 'right' and p.x > 4, p.side .. ' ' .. p.x)
walls = {{0, -1, 5}, {1, 0, 3}} p = at() check('and on the right: left', p.side == 'left' and p.x < -4)
walls = {{0, -1, 5}, {1, 0, 3}, {-1, 0, 3}} p = at() check('and left: in front', p.side == 'front' and p.y > 5)
walls = {{0, -1, 5}, {1, 0, 3}, {-1, 0, 3}, {0, 1, 3}} p = at() check('walls everywhere: all round', p.side == 'all round' and p.r >= 8 and p.x == 0)
walls = {} floorAt = function(_, y) return y < -4 and -6 or 0 end p = at() check('a drop behind it: beside it', p.side == 'right') floorAt = function() end p = at() check('no ground at all', p.side == 'all round')
floorAt = function() return 0 end
truck = {half = {{0, 0, 1.2}, {0, 3, 0}, {1.5, 0, 0}}, dir = {0, 1, 0}, z = 1.2} p = at() check('on its side', p.side == 'behind' and p.y < -6 and p.z == 0, p.y)
truck = {half = {{1.2, 0, 0}, {0, 0, 3}, {0, 1.5, 0}}, dir = {0, 0, 1}, z = 3} p = at() check('on its nose', p.side and p.r > 3 and p.x == p.x)

-- a whole robbery: 14 bags in 15 s
local me = {x = 0, y = -7, z = 0.5}
local zone, most, frames = made[1], 0, 0
C.update(me, 0.02) check('nothing to draw, nothing drawn', decalCalls == 0 and lines == 0)
sets = 0
for i = 1, 750 do
  C.zone(0, -6.4, 0, 5.2, i > 100)
  if i > 100 and i % 45 == 0 then check('a bag is free', C.bag(0, -3, 1.4)) end
  C.update(me, 0.02) frames = frames + 1 most = math.max(most, C.state().bags)
  if i == 80 then check('blue', zone.fields.instanceColor and tonumber(zone.fields.instanceColor:match('%S+ %S+ (%S+)')) > tonumber(zone.fields.instanceColor:match('%S+ (%S+)')), zone.fields.instanceColor) end
end
check('green with the player in it', tonumber(zone.fields.instanceColor:match('%S+ (%S+)')) > tonumber(zone.fields.instanceColor:match('%S+ %S+ (%S+)')), zone.fields.instanceColor)
check('the light is there', not zone.hidden and zone.big[1] == 5.2 and zone.y == -6.4) check('the ring on the road', decalCalls == 750 and math.abs(lastDecal.scale.x - 5.2 * 2.16) < 0.01)
check('a sound for each', #sounds == 14 and sounds[1] == sounds[2], #sounds) for _, f in ipairs(sounds) do check('the sound is there', FS:fileExists(f), f) end
check('at most three in the air', most <= 3 and most >= 1, most) check('few changes of colour: ' .. sets / frames .. ' per picture', sets / frames < 3) check('no lines', lines == 0)
local bag, top, side = made[2], 0, nil
C.bag(0, -3, 1.4) for _ = 1, 60 do C.update(me, 0.02) for i = 2, 7 do if not made[i].hidden and made[i].z then top = math.max(top, made[i].z) side = made[i] end end end
check('it jumps', top > 1.5 and top < 5, top)
local q = quat(side.q[1], side.q[2], side.q[3], side.q[4]) local face = q * vec3(0, -1, 0) check('its sign looks at the camera', face.y < -0.7, face.y)
for i = 2, 7 do check('all bags put away', made[i].hidden) end
for i = 1, 9 do check('six at a time at most', C.bag(0, -3, 1) == (i <= 6)) end
C.off() for _ = 1, 60 do C.update(me, 0.02) end check('off', zone.hidden and C.state().bags == 0) local d = decalCalls C.update(me, 0.02) check('and no picture any more', decalCalls == d)
C.zone(0, 0, 0, 5, false) C.update(nil, 0.02) C.remove() for _, o in ipairs(made) do check('gone', o.gone) end C.update(me, 0.02)
check('a second time', C.prepare() and #made == 14) C.remove()
-- the files are missing: lines and spheres
FILES = false lines = 0 check('no shapes', C.prepare() == false) C.zone(0, -6.4, 0, 5.2, false) C.bag(0, -3, 1) C.update(me, 0.02) check('the plain way', lines >= 33 and lines <= 34, lines) C.remove()
print(n .. ' checks, RESULT: ' .. (wrong == 0 and 'all ok' or wrong .. ' WRONG'))
