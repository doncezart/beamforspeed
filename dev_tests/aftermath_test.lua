package.path = 'policecommand/lua/ge/extensions/beamforspeed/lib/?.lua;' .. package.path
local after = require('aftermath')
local fails = 0
local function check(what, ok) print((ok and 'ok   ' or 'FAIL ') .. what) if not ok then fails = fails + 1 end end
local function world(truck)
  local W = {me = {0, 0}, cars = {}, stocked = {}, hazard = {}, home = {}, seen = true, sent = 0}
  local G = {me = function() return W.me[1], W.me[2] end, pos = function(id) local c = W.cars[id] if c then return c[1], c[2], 0, 0 end end,
    seen = function(x, y) return W.seen end, drive = function(id) W.home[id] = true return 'k' .. id end, back = function(id) return W.home[id] == 'there' end,
    stock = function(id) W.stocked[#W.stocked + 1] = id W.cars[id] = nil end, hazards = function(id, on) W.hazard[id] = on end}
  if truck then G.truck = {free = function() return not W.busy end, send = function(x, y) W.sent = W.sent + 1 W.busy, W.at = true, nil return not W.noWay end, near = function(x, y) return W.at end, away = function() W.busy = false end} end
  W.a = after.new(G)
  function W.run(t) for _ = 1, t * 10 do after.update(W.a, 0.1) end end
  return W
end
local W = world(true); W.cars = {[1] = {30, 0}, [2] = {40, 0}, [3] = {60, 5}}
check('taken over', after.add(W.a, 1, 'cruiser', false) and after.add(W.a, 2, 'suv', true) and after.add(W.a, 3, 'suv', true)); W.run(3); check('wrecks blink, nobody vanishes', W.hazard[2] and #W.stocked == 0 and W.sent == 0)
W.run(6); check('the tow truck comes for one', W.sent == 1); W.at = true; W.run(5); check('it needs a moment', #W.stocked == 0); W.run(10); check('and nothing vanishes while the player looks', #W.stocked == 0)
W.seen = false; W.run(1); check('towed when he looks away', #W.stocked == 1 and W.a.towed == 1); W.at = nil; W.run(1); check('then the next one', W.sent == 2); W.at = true; W.run(9); check('towed as well', #W.stocked == 2 and after.counts(W.a) == 1)
W.home[1] = 'there'; W.run(1); check('the one that drove home is in the garage', #W.stocked == 3 and W.a.homes == 1 and #W.a.list == 0)
W = world(false); W.cars = {[1] = {30, 0}}; after.add(W.a, 1, 'suv', true); W.run(60); check('no tow truck: it stays', #W.stocked == 0); W.me = {250, 0}; W.run(1); check('still in sight: it stays', #W.stocked == 0); W.seen = false; W.run(1); check('out of range: cleared', #W.stocked == 1)
W = world(false); W.cars = {[1] = {30, 0}}; after.add(W.a, 1, 'suv', true); W.me = {600, 0}; W.run(1); check('far away: cleared', #W.stocked == 1)
W = world(true); W.cars = {[1] = {30, 0}, [2] = {50, 0}}; after.add(W.a, 1, 'suv', true); W.run(110); check('a truck that does not get there gives up and tries again', W.sent >= 2 and #W.stocked == 0); W.cars[1] = nil; W.run(1); check('a car somebody deleted', #W.a.list == 0 and not W.busy)
W = world(true); W.cars = {[1] = {30, 0}, [2] = {9, 9}}; after.add(W.a, 1, 'a', true); after.add(W.a, 2, 'b', false); check('needed again', after.drop(W.a, 2) and not after.has(W.a, 2)); after.clear(W.a); check('all in', #W.stocked == 1 and #W.a.list == 0)
local x, y, z, real = after.station('italy', 1000, 1000); check('nearest station in Italy', real and x > 1160 and y > 1100); x, y, z, real = after.station('small_island', 0, 0, {{10, 10, 1, links = 3}, {500, 500, 2, links = 3}, {510, 505, 2, links = 4}, {900, 900, 3, links = 2}}); check('elsewhere: where most junctions are', not real and x == 500 and z == 2); check('no roads at all', after.station('x', 0, 0) == nil)
assert(fails == 0, fails .. ' failed'); print('all fine')
