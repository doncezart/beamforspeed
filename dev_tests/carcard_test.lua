-- The panel beside a racer's car (when, where, what) and the finish gate, against a stand-in for the game. Run: python dev_tests/run_lua.py dev_tests/carcard_test.lua
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end log = function(_, _, m) print('  LOG ' .. tostring(m)) end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local real = require
require = function(n) return real((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local size, sized = {1920, 1080}, 0
scenetree = {findObject = function(n) return n == 'Canvas' and {getWindowClientSizeXY = function() sized = sized + 1 return size[1], size[2] end} or nil end}
local eye = {pos = vec3(0, -7, 2.4), turn = quat(0, 0, 0, 1)}
core_camera = {getPosition = function() return eye.pos end, getQuat = function() return eye.turn end, getFovRad = function() return math.rad(60) end}
be = {getObjectByID = function(_, id) return id == 5 and {} or nil end, getObjectOOBBCenterXYZ = function() return 0, 0, 0.7 end, getObjectOOBBHalfAxisXYZ = function() return 0, 0, 0.7 end,
  getSurfaceHeightBelow = function(_, p) return 10 end}
jsonReadFile = function(p) if p == '/vehicles/bx/info_sport.json' then return {Weight = 1210} end error('no file') end
local cards = require('/lua/ge/extensions/beamforspeed/carcard')
local s = cards.stats(150, 1400)
check(s.hp == 210 and s.sprint > 6.2 and s.sprint < 9 and s.top > 225 and s.top < 255, string.format('210 hp, 1.4 t: 0-100 in %.1f s, %d km/h', s.sprint, s.top))
local f, e = cards.stats(500, 1500), cards.stats(70, 1300)
check(f.sprint < 5 and f.top > 300 and f.top < 360 and e.sprint > 11 and e.top < 200, string.format('750 hp: %.1f s, %d km/h. 91 hp: %.1f s, %d km/h', f.sprint, f.top, e.sprint, e.top))
check(cards.weight('bx', 'sport') == 1210 and cards.weight('bx', 'vehicles/bx/sport.pc') == 1210 and not cards.weight('bx', 'x') and not cards.weight(nil, nil), 'the weight comes from the info file, or nobody knows it')
print('When it is there')
local KMH = 1 / 3.6
local function drive(mem, secs, far, diff, same, key) local r for _ = 1, math.floor(secs * 60 + 0.5) do r = cards.interest(mem, 1 / 60, key or 'r1', far, diff * KMH, same ~= false) end return r end
local m = {}
check(drive(m, 5, 90, 0) == false and drive(m, 5, 30, 60) == false and drive(m, 5, 20, 3, false) == false, 'far away, much faster than him, or the other way: no panel')
check(drive(m, 0.2, 55, 25) == false and drive(m, 0.1, 55, 25) == 'r1', 'the player comes up behind him: there after a quarter of a second, from 60 m on')
check(drive(m, 9, 70, 42) == 'r1', 'a little further away or faster: it stays')
check(drive(m, 0.7, 20, 60) == 'r1' and drive(m, 0.2, 20, 60) == false, 'he drives past: gone after 0.8 s') m = {}
drive(m, 1, 20, 0) check(drive(m, 0.02, 80, 0) == false, 'he drives off: gone')
local turns, was = 0, false m = {}
for i = 1, 6000 do local now = cards.interest(m, 1 / 60, 'r1', 60 + 6 * math.sin(i / 37), (32 + 8 * math.sin(i / 53)) * KMH, true) if now ~= was then turns = turns + 1 was = now end end
check(turns <= 1, 'around the limits for 100 s: it changes ' .. turns .. ' times')
m = {} drive(m, 1, 20, 0) check(drive(m, 0.02, 20, 0, true, 'r2') == false and drive(m, 0.8, 20, 0, true, 'r2') == 'r2', 'somebody else: it begins again')
check(cards.interest(m, 1 / 60, nil) == false and m.on == false and m.key == nil, 'nobody (the race has ended, he has no number yet): no error')

print('Where it is')
local his = {key = 7, x = 3, y = 20, z = 0, title = 'Bastion Sport', tag = 'Reckless', stats = s, mine = f, go = 'Race him', goKey = 'T', kind = 'Take the lead', kindKey = 'U'}
local function at(x, y) his.x, his.y = x, y cards.set(his) return cards.place() end
local how, x, y, far = at(3, 20)
local half = math.tan(math.rad(30))
check(how == 1 and math.abs(x - (0.5 + 3 / (27 * half * 1920 / 1080) / 2)) < 1e-6 and math.abs(y - (0.5 + 0.85 / (27 * half) / 2)) < 1e-6 and math.abs(far - 27.2) < 0.1, string.format('in the picture: %.3f, %.3f, %.0f m', x, y, far))
size = {3440, 1440} for _ = 1, 61 do at(3, 20) end
local _, wide = cards.place() check(wide < x and sized < 5, 'a wider screen, looked up now and then only') size = {1920, 1080} for _ = 1, 61 do at(3, 20) end
check(at(-4, -8) == 2 and at(4, -8) == 3 and at(-30, 5) == 2, 'behind or beside the camera: at the side where he is')
his.id = 5 local _, _, up = at(3, 20) check(up == up and up ~= y, 'a real car: from its box') his.id = nil
local d = cards.fields() check(d.id == '7' and d.name == 'Bastion Sport' and d.his.hp == 210 and d.mine.hp == 750 and d.go == 'Race him' and cards.sees(7) and not cards.sees(nil), 'what stands on it')
local n = 0 while cards.place() do n = n + 1 end check(n >= 2 and n < 6 and not cards.fields(), 'nobody says it any more (a menu): gone after ' .. n .. ' pictures')
cards.set(his) cards.set(nil) check(not cards.place() and not cards.fields() and not cards.sees(7), 'the countdown: gone at once')
-- with the pose of the player's car
local sent = {}
guihooks = {trigger = function(n, p) sent[#sent + 1] = {n, unpack(p, 1, 11)} end}
getObjectByID = function(id) return id == 5 and {getSpawnWorldOOBB = function() return {getCenter = function() return vec3(1, 2, 0) end} end, getDirectionVectorXYZ = function() return 0, 1, 0 end, getVelocityXYZ = function() return 0, 5, 0 end} or nil end
local cockpit = require('/lua/ge/extensions/beamforspeed/cockpit')
cockpit.pose(5) check(#sent == 1 and sent[1][8] == 0 or sent[1][8] == 5 and sent[1][9] == nil, 'no panel: the pose is as short as before')
at(3, 20) cockpit.pose(5) check(#sent == 2 and sent[2][9] == 1 and sent[2][12] and math.abs(sent[2][10] - x) < 1e-6, 'a panel: its place comes with the pose')
cards.set(his) cockpit.pose(5) check(#sent == 2, 'nothing moves: nothing is sent')
cards.set(nil) cockpit.pose(5) check(#sent == 3 and sent[3][9] == nil, 'it goes: told once') cockpit.pose(5) check(#sent == 3, 'and not again')

print('The gate')
-- the gate
local things, asked = {}, 0
FS = {fileExists = function(_, p) local h = io.open('policecommand' .. p, 'rb') if h then h:close() end return h ~= nil end}
loadJsonMaterialsFile = function() asked = asked + 1 end
ColorF = function() return {} end
quatFromDir = quatFromDir or function() return quat() end
createObject = function(k) assert(k == 'TSStatic') return {setField = nop, registerObject = function(s, n) s.name = n things[#things + 1] = s s.i = #things end, getId = function(s) return s.i end, setPosRot = function(s, x, y, z) s.x, s.y, s.z = x, y, z end,
  setScale = function(s, v) s.size = v end, delete = function(s) things[s.i] = false end} end
scenetree = {findObject = nop, findObjectById = function(i) return things[i] or nil end}
local laid = 0
Engine = {Render = {DynamicDecalMgr = {addDecals = function(l, n) assert(n == 1 and l[1].texture and l[1].position) laid = laid + 1 end}}}
local gate = require('/lua/ge/extensions/beamforspeed/finishline')
local track = {at = function(_, s) return 0, s, 10, 0, 1 end, halfAt = function() return 5 end}
gate.show(track, 100)
check(#things == 4 and things[1].x == 6.5 and things[2].x == -6.5 and things[3].size.x == 13 and things[3].z == 15.4 and not things[4].hidden, 'two posts beside the road, the beam 5.4 m above it')
gate.update(0, -500) gate.draw() check(laid == 0, 'far away nothing is laid on the road') gate.update(0, 0) gate.draw() check(laid == 1, 'near it is')
gate.hide() gate.draw() check(laid == 1 and things[1].hidden and things[4].hidden, 'after the race it is gone') gate.show(track, 200) check(#things == 4 and things[3].y == 200 and asked == 1, 'the next race uses the same shapes')
gate.remove() check(not things[1] and not things[4], 'nothing stays behind')
print(string.format('%d ok, %d failed', good, bad))
