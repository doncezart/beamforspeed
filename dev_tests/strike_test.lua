-- The striking and the quick search of tactics.lua, on the straight road of tactics_test.lua (its stand-in cars do what they are told and do not collide).
-- Usage: python dev_tests/run_lua.py dev_tests/strike_test.lua
local file = assert(io.open('dev_tests/tactics_test.lua')); local text = file:read('*a'); file:close()
local a = assert(text:find('do -- a car waiting ahead', 1, true)); local b = assert(text:find("print(bad == 0", 1, true))
local head, n = text:sub(1, a - 1):gsub('offRoad = false,', 'offRoad = false, fury = w.o.fury, heat = w.o.heat, lost = w.o.lost, unseen = w.o.unseen, hideouts = w.o.hideouts,'); assert(n == 1)
local tests = [[
local function pack(o) o.cars = {{s = -14}, {s = -24, x = -1.8}, {s = -34}}; o.random = function() return o.roll or 0 end; return world(o) end
local function strikes(w) local kinds, by, both = {}, {}, false
  run(w, 30, function(u, w) local a = u.strike; if a and a.phase == 'strike' and not a.seen then a.seen = true; kinds[a.kind] = (kinds[a.kind] or 0) + 1; by[u.id] = true end
    if a and a.kind ~= 'swipe' and a.phase == 'strike' then for _, o in ipairs(w.units) do if o ~= u and o.strike and o.strike.phase == 'strike' and o.strike.kind ~= 'swipe' then both = true end end end end)
  local count = 0; for _, k in pairs(kinds) do count = count + k end; return count, kinds, both end
local n1, k1, both = strikes(pack({heat = 4})); check('heat 4: PITs reach the rear wheel', (k1.pit or 0) >= 2, k1.pit or 0); check('never two at its tail at once', not both)
local n2, k2 = strikes(pack({heat = 4, roll = 0.99})); check('and it is rammed', (k2.ram or 0) >= 1, k2.ram or 0) -- the cars here do not collide: one ends up inside the suspect and blocks the next
local n3 = strikes(pack({level = 1})); check('calm: no strikes', n3 == 0, n3)
local n4, k4 = strikes(pack({level = 2})); check('firm: pushes, but no PIT', n4 > 0 and not k4.pit, n4)
local w = pack({heat = 4, fury = 0}); check('fury 0 turns it off', strikes(w) == 0 and w.team.fury == 0)
w = pack({heat = 3}); run(w, 1); local low = w.team.fury; w = pack({heat = 5, fury = 1.4}); run(w, 1); check('fury grows with heat and difficulty', low < 1 and w.team.fury == 1.5, string.format('%.2f to %.2f', low, w.team.fury))
w = pack({heat = 5}); w.hazards = {{kind = 'strip', x = 2, y = 860, z = 0, dx = 0, dy = 1, half = 1.9}}; local early = 0; run(w, 20, function(u) if u.strike then early = early + 1 end end); check('spikes ahead: nobody strikes', early == 0, early)
for _, far in ipairs({false, true}) do -- a car stands in the way of a searching one. far: the places to look at are too far off by road
  local top, name = 0, far and 'search, no place in reach: ' or 'search: '
  w = world({lost = true, unseen = 5, speed = 0.1, y = 3500, cars = {{s = -3400, speed = 10}, {s = -3300, speed = 0, top = 0}}, hideouts = {{node = far and 'n30' or 'n12'}, {node = far and 'n35' or 'n9'}}})
  run(w, 20, function(u) if u.id == 1 then top = max(top, u.speed) end end)
  check(name .. 'faster than 24 m/s', top > 28, string.format('%.0f m/s', top)); check(name .. 'past the car that stands there', w.units[1].y > w.units[2].y + 50, string.format('%.0f m further', w.units[1].y - w.units[2].y))
end
]]
assert(loadstring(head .. tests .. text:sub(b), '@strike_test'))(...)
