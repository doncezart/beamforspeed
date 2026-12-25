-- Traffic stops (lib/pullover.lua), and the city side of the garage: patrol cars out on the road, nobody made while driving
package.path = 'policecommand/lua/ge/extensions/policecommand/lib/?.lua;' .. package.path
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/policecommand/lib/', ''))) end
local stops, fleet = require('pullover'), require('fleet')
local fails = 0
local function check(what, ok) print((ok and 'ok   ' or 'FAIL ') .. what) if not ok then fails = fails + 1 end end
local function run(p, t, speed, near, seen) local got = {} for _ = 1, t * 20 do local r = stops.update(p, speed, near, seen ~= false, 0.05) if r then got[#got + 1] = r end end return got end

local p = stops.new(); run(p, 3, 20, 15); check('slowing down in time is fine', #run(p, 4, 6, 15) == 0)
local r = run(p, 9, 0.2, 7); check('stopped, waited: fined after 6 s', r[1] == 'done' and #r == 1 and #run(p, 5, 0, 7) == 0)
p = stops.new(); r = run(p, 12, 25, 20); check('driving on in front of them counts', r[1] == 'ignored' and #r == 1)
check('and again, but later', #run(p, 10, 25, 20) == 0 and #run(p, 10, 25, 20) == 1)
p = stops.new(); check('not when they are far behind or do not see it', #run(p, 30, 30, 200) == 0 and #run(p, 30, 30, 20, false) == 0)
p = stops.new(); run(p, 3, 0, 8); check('halfway', p.phase == 'stopped' and p.part > 0.2 and p.part < 0.7); r = run(p, 1, 9, 8); check('driving off while the officer walks up', r[1] == 'left' and p.part == 0)
p = stops.new(); r = run(p, 20, 0, 40); check('the officer has to be there first', #r == 0 and p.phase == 'stopped')
fleet.plain = true; local ratio, most, press, boost = fleet.tune('cruiser', 1, 500, 2); check('patrol cars stay as they are', ratio == 0 and most == 1 and press == 0 and boost == 0)
ratio = fleet.tune('cruiser', 2, 500, 2); check('from heat 3 on they are prepared', ratio > 400); fleet.plain = nil
for _, k in ipairs(fleet.PATROL) do check('patrol kind ' .. k, fleet.KINDS[k] and fleet.KINDS[k].heat[1] == 1 and not fleet.KINDS[k].fast) end
assert(fails == 0, fails .. ' failed'); print('all fine')
