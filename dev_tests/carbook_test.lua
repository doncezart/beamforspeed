-- The lasting heat of a car, the crew's rules, and patrols that recognise a car.  python dev_tests/run_lua.py dev_tests/carbook_test.lua
package.path = 'policecommand/lua/ge/extensions/beamforspeed/lib/?.lua;' .. package.path
local realRequire = require; require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local book, crew, law, wallet = require('carbook'), require('crew'), require('law'), require('wallet')
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end

local b = book.new(nil)
local a = book.add(b, {model = 'covet', name = 'Covet', paid = 3000})
local c = book.add(b, {model = 'bx', name = 'BX', paid = 9000})
book.drive(b, a.id)
check(book.current(b) == a and book.count(b) == 2 and book.level(a) == 0, 'a new car is unknown')
for _ = 1, 5 * 60 do book.chase(a, 5, 0, 1) end
book.over(a, 'escaped', 5)
check(book.level(a) >= 1 and book.level(a) <= 2, 'one chase of 5 min at heat 5 and away: car heat ' .. book.level(a) .. string.format(' (%.1f)', a.points))
check(book.level(c) == 0, 'the other car knows nothing of it')
for _ = 1, 8 do for _ = 1, 5 * 60 do book.chase(a, 6, 0, 1) end book.over(a, 'escaped', 6) end
check(book.level(a) >= 7, 'nine chases: ' .. book.level(a) .. ' ' .. book.name(book.level(a)))
local p = a.points
book.chase(a, 6, 20, 60) check(a.points == p, 'nobody sees it: nothing is added')
check(book.startHeat(0, 3) == 3 and book.startHeat(4, 1) == 3 and book.startHeat(9, 3) == 7 and book.startHeat(10, 9) == 9, 'chases begin higher with a hot car')
local l0 = 0 for l = 0, 10 do local h = book.startHeat(l, 2) if h < l0 then check(false, 'start heat falls at ' .. l) end l0 = h end
local price = book.platePrice(a)
check(book.helps(a, 'plate') > 0 and book.renew(a, 'plate') == 45 and book.helps(a, 'plate') == 0, 'new plates help once, for $' .. price)
check(book.renew(a, 'paint') > 0 and book.renew(a, 'paint') == 0, 'and so does new paint')
book.hotter(a, 6) check(book.helps(a, 'plate') > 0, 'after new trouble they help again')
p = a.points book.drive(b, c.id) book.cool(b, true, 600) check(math.abs(p - a.points - math.min(p, 12)) < 0.01, 'a parked car cools down: 10 min, 12 points')
a.points = 50 book.over(a, 'busted', 5) check(a.points == 25, 'busted: half is forgotten')
local s = book.add(b, {model = 'sbr', name = 'SBR', loose = true})
book.drive(b, s.id) check(book.drive(b, c.id) == s and not book.get(b, s.id), 'a stolen car that was left is forgotten')
local again = book.new({list = b.list, now = b.now, last = b.last}) check(book.count(again) == 2 and book.current(again).id == c.id and book.get(again, a.id).points == 25, 'saved and read again')
check(book.count(book.new({list = {5, {}, {model = 'x', id = 'a'}}, now = 'z', last = -4})) <= 1, 'a damaged save does not break it')
local w = wallet.new({money = 100, cars = {list = b.list, now = b.now, last = b.last}, crew = {with = {'decoy'}}}) local d = wallet.data(w)
check(d.cars and #d.cars.list == 2 and d.crew.with[1] == 'decoy', 'the wallet keeps cars and crew')

-- patrols: how long it takes until they know the car. The patrol stands beside the road 25 m away and sees him
local function seen(level, kmh, sees)
  local l = law.new(function() return 0.5 end, {})
  local W = {time = 0, known = level, me = {id = 1, x = 0, y = 0, z = 0, dx = 1, dy = 0, vx = 0, vy = 0, vz = 0, speed = kmh / 3.6, damage = 0, slide = 0, air = false}, cars = {},
    cops = {{id = 90, x = 25, y = 4, z = 0, dx = -1, dy = 0, speed = 0, patrol = true}}, road = {on = true, limit = 60 / 3.6, against = false}, chase = {on = false, heat = 0, unseen = 0}, touching = {}, sees = function() return sees ~= false end}
  for i = 1, 60 * 20 do
    W.time = W.time + 0.05
    law.update(l, W, 0.05)
    local o = law.order(l)
    if o then return i * 0.05, o end
  end
end
check(seen(0, 40) == nil, 'an unknown car is left alone')
check(seen(1, 40) == nil, 'and so is one with car heat 1')
local t4, o4 = seen(4, 40) local t9 = seen(9, 40)
check(t4 and t9 and t9 < t4 and o4.act == 'stop' and o4.known, string.format('they recognise it after %.1f s at 4 and %.1f s at 9', t4 or -1, t9 or -1))
check(seen(9, 40, false) == nil, 'not through a wall')

-- the crew
local have, now = {escaped = 0, busted = 0, bestHeat = 0, cars = 1}, {money = 5000, chase = true, heat = 3}
local k = crew.new(nil)
check(crew.pick(k, 'lookout', have) and crew.pick(k, 'mechanic', have) and #k.saved.with == 2, 'two come along at the start')
check(not crew.pick(k, 'hacker', have), 'the hacker wants to see something first')
have.escaped = 5 check(crew.pick(k, 'hacker', have) and not crew.pick(k, 'decoy', have) and crew.places(15) == 4, 'after 5 escapes a third one, after 15 a fourth')
check(crew.pick(k, 'hacker', have) and #k.saved.with == 2, 'and he can be sent home')
check(crew.can(k, 'lookout', now) and not crew.can(k, 'plates', now) and not crew.can(k, 'insider', now) and not crew.can(k, 'lawyer', now), 'who can be called when')
now.heat = 6 check(crew.can(k, 'insider', now), 'the insider from heat 6')
now.money = 100 check(not crew.can(k, 'lookout', now), 'nothing without money') now.money = 5000
crew.called(k, 'lookout') check(not crew.can(k, 'lookout', now), 'then he is busy') crew.update(k, crew.REST + 1) check(crew.can(k, 'lookout', now), 'and comes again later')
local before = crew.price(k, 'lookout') local up for _ = 1, 3 do up = crew.called(k, 'lookout') end
check(up and crew.level(k, 'lookout') == 2 and crew.price(k, 'lookout') < before and crew.power(k, 'lookout') == 170, 'four calls: level 2, cheaper and better')
for _, one in ipairs(crew.PEOPLE) do if #one.power ~= 3 or not one.text or not one.icon then check(false, 'incomplete: ' .. one.id) end end
print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('carbook_test: ' .. bad .. ' failed') end
