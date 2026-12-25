-- The small brains one by one: heat, grip map, bad places and steep slopes, which car comes, where help from ahead goes.
local real = require; package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local L = 'policecommand/lib/'
local Path, troubles, surface, heat, fleet, support = require(L .. 'pathframe'), require(L .. 'trouble'), require(L .. 'surface'), require(L .. 'heat'), require(L .. 'fleet'), require(L .. 'support')
local bad; local function check(n, c) print((c and 'ok    ' or 'FAIL  ') .. n); bad = bad or not c end
math.randomseed(4)

-- the suspect leaves the road and drives up a slope
local function hill(slope)
  local road = {}; for i = 0, 40 do road[#road + 1] = {0, i * 20, 0} end
  local T = Path.newTracker()
  local px, py, pz = 0, 0, 0
  for i = 1, 1500 do
    T:setRoad(road, 4)
    local dx, dy, z = 0, 0.4, 0
    if py > 300 then dx, dy = 0.4, 0.02 end
    px, py = px + dx, py + dy
    z = math.max(0, math.min(20, (px - 30) * slope))
    local l = math.sqrt(dx * dx + dy * dy)
    T:update(px, py, z, dx / l, dy / l, 20, 0.02)
    if px > 110 then break end
  end
  return T
end
local list = troubles.new()
local steep, mild = hill(0.6), hill(0.2)
local car, jeep = {s = -110}, {s = -110, offroader = true}
local s, why = troubles.blocked(list, steep, car, 0.7, 10)
check('steep dirt: a normal car does not even try (' .. tostring(why) .. ')', why == 'too steep')
check('gentle dirt: everybody follows', not troubles.blocked(list, mild, car, 0.7, 10))
local medium = hill(0.45)
check('in between: only the off-roader follows', troubles.blocked(list, medium, car, 0.7, 10) and not troubles.blocked(list, medium, jeep, 0.7, 10))
local x, y = mild:pointAt(-50, 0)
troubles.add(list, x, y, 10, 'Unit 1 got stuck there')
s, why = troubles.blocked(list, mild, car, 0.7, 12); check('one got stuck: the next normal car goes round (' .. tostring(why) .. ')', why == 'Unit 1 got stuck there')
check('an off-roader may still try', not troubles.blocked(list, mild, jeep, 0.7, 12)); troubles.add(list, x, y, 20, 'x')
check('until a second one failed', troubles.blocked(list, mild, jeep, 0.7, 22) ~= nil); check('forgotten after some minutes', not troubles.blocked(list, mild, car, 0.7, 400))

-- grip
local m = surface.new(); surface.learn(m, 100, 200, 0.4)
check('ice remembered where it was', surface.at(m, 101, 201) < 0.45 and surface.at(m, 140, 200) == nil); surface.learn(m, 50, 50, 0.02); check('a car in the air teaches nothing', surface.at(m, 50, 50) == nil)
local bend = {}; for i = 0, 40 do local a = i * 0.05; bend[#bend + 1] = {40 * math.sin(a) + 0, 40 - 40 * math.cos(a), 0} end

-- heat
local h = heat.new(1); for i = 1, 60 * 20 do heat.update(h, 25, 0, 0.05) end; check(string.format('a minute of fleeing: %.0f points, level %d', h.points, h.level), h.points > 8 and h.points < 25)
heat.ram(h, {x = 0, y = 0, vx = 0, vy = 20}, {name = 'Unit 1', x = 0, y = 5, dx = 0, dy = 1, speed = 2}); check('ramming a police car costs: ' .. h.news[1].why, h.points > 25 and h.news[1].why == 'ran into Unit 1')
local before = h.points; heat.ram(h, {x = 0, y = 0, vx = 0, vy = 2}, {name = 'Unit 2', x = 0, y = -5, dx = 0, dy = 1, speed = 20}); check('getting rammed hardly costs', h.points - before < 1)
for i = 1, 40 * 20 do heat.update(h, 25, i * 0.05, 0.05) end; check(string.format('40 s out of sight: %.0f points', h.points), h.points < before - 20)
local c = heat.new(3); local p0 = c.points; for i = 1, 60 * 20 do heat.update(c, 12, 0, 0.05) end; check('driving calmly cools it slowly', c.points < p0 - 8)

-- cars
local function count(level, need, n) local t = {} for _ = 1, 2000 do local id = fleet.choose(level, need, {}, {}) t[id] = (t[id] or 0) + 1 end return function(id) return (t[id] or 0) / 20 end end
local a = count(1, {speed = 20}); check(string.format('level 1: %.0f%% plain patrol cars', a('cruiser')), a('cruiser') > 50 and a('armored') == 0 and a('fast') == 0)
a = count(3, {speed = 20, offRoad = true}); check('off the road: off-roaders come', a('suv') + a('heavy') + a('ranger') + a('climber') > 80)
a = count(4, {speed = 50}); local quick = a('fast') + a('highway') + a('super'); check(string.format('very fast suspect: %.0f%% fast cars', quick), quick > 60)
a = count(5, {role = 'block', speed = 30}); check('roadblock at level 5: vans and armoured trucks', a('van') + a('armored') > 50)
a = count(4, {role = 'side', speed = 30}); check('from the side: heavy cars', a('heavy') + a('ranger') + a('van') > 60)

-- places
local pts = {}; for i = 0, 60 do pts[#pts + 1] = {0, i * 20, 0} end
local function yes() return true end local function no() return false end
local _, py, _, _, dy, d = support.ahead(pts, 0, 100, 30, 2, yes, no); check('fresh car ahead: ' .. d .. ' m', d >= 180 and dy == 1 and py > 100)
check('never where the suspect can see it', support.ahead(pts, 0, 100, 30, 2, yes, yes) == nil)
print(bad and 'RESULT: FAILURES' or 'RESULT: all ok')
