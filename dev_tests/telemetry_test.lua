-- the recorder: what it writes, how often, and that it stops by itself. python dev_tests/run_lua.py dev_tests/telemetry_test.lua
package.path = '?.lua;' .. package.path
nop = function() end local ok, bad = 0, 0
local function check(name, yes) if yes then ok = ok + 1 else bad = bad + 1 print('BAD  ' .. name) end end
local files, opens, count = {}, 0, 0
FS = {directoryExists = function() return true end, directoryCreate = nop, findFiles = function() local l = {} for i = 1, count do l[i] = 'x' end return l end}
local said = {}
log = function(_, _, t) said[#said + 1] = t end
getCurrentLevelIdentifier = function() return 'east_coast_usa' end
local real = io.open
io.open = function(name, how) opens = opens + 1 check('adds to the file', how == 'a') return {write = function(_, t) files[name] = (files[name] or '') .. t end, close = function() end} end
local T = dofile('policecommand/lua/ge/extensions/beamforspeed/telemetry.lua')
local W = {me = {id = 1, x = 0, y = 0, z = 5, speed = 30, dx = 0, dy = 1, ratio = 221, weight = 1500, gas = 0.87, brakes = 0, gear = 3}, cars = {{id = 7, x = 20, y = 3, speed = 12, dx = 1, dy = 0}, {id = 8, x = 900, y = 3}}}
local race = {phase = 'count', gas = 0.93, brakes = 0.05, gear = 4, revs = 6120, kind = 'sprint', ratio = 230, way = {nodes = {'a', 'b', 'c'}}, track = {goalS = 2000}, his = {x = 5, y = 5, speed = 31, dx = 0, dy = 1}, pilot = {s = 10, l = 1, why = 'bend'}, cmd = {speed = 40, slow = 2}}
for i = 1, 600 do W.me.y = i * 0.1 if i == 200 then race.phase = 'race' elseif i == 500 then race.phase = 'after' end T.update(W, race, 1 / 60) end
T.stop()
local name, text = next(files)
local n = {} for l in (text or ''):gmatch('[^\n]+') do local k = l:sub(1, 1) n[k] = (n[k] or 0) + 1 end
check('ten a second', math.abs((n.D or 0) - 100) <= 2)
check('the rival only in the race', math.abs((n.H or 0) - 50) <= 2)
check('one race with its roads', n.R == 1 and n.E == 1 and text:find('sprint,2000,230,a b c', 1, true))
check('the car', n.M == 1 and text:find('east_coast_usa,221,1500', 1, true))
check('others near, once a second', n.C >= 9 and n.C <= 11 and not text:find(',8,900', 1, true))
check('the feet of both', text:find(',0.87,0.00,3\n', 1, true) and text:find(',bend,0.93,0.05,4,6120\n', 1, true))
check('few writes', opens <= 3)
check('a name with the date', name:find('^beamforspeed/drives/drive_%d+%-%d+%-%d+_%d+%.csv$'))
files, opens = {}, 0 W.me.speed = 0
for i = 1, 1200 do T.update(W, nil, 1 / 60) end T.stop()
local _, t2 = next(files) local d = select(2, t2:gsub('D,', ''))
check('not while he stands', d < 40)
files, count = {}, 40 W.me.speed = 20
for i = 1, 600 do T.update(W, nil, 1 / 60) end
check('stops when there are enough files', next(files) == nil and said[#said]:find('no more'))
io.open = real
local t0 = os.clock() count = 0 io.open = function() return {write = function() end, close = function() end} end T.stop()
for i = 1, 60000 do T.update(W, nil, 1 / 60) end
local ms = (os.clock() - t0) / 60000 * 1000 io.open = real
check('costs nothing: ' .. ms, ms < 0.01)
print(string.format('telemetry: ok %d bad %d, %.4f ms a frame, %d characters for 10 s', ok, bad, ms, #text))
