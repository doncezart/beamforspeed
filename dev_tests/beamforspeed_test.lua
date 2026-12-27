-- Beam for Speed: the rules on their own, the real main.lua against a small stand-in for the game, and the part inside the car.
-- Run: python dev_tests/run_lua.py dev_tests/beamforspeed_test.lua     It proves the rules and that nothing breaks, not how it feels.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;policecommand/lua/vehicle/?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
local errors = {}
log = function(l, _, m) if l == 'E' or l == 'W' then errors[#errors + 1] = tostring(m) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end

local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local function near(a, b, e) return math.abs(a - b) <= (e or 1e-6) end
local lib = function(n) return require('/lua/ge/extensions/beamforspeed/lib/' .. n) end
local nitrous, fuel, garage, wallet, places, chasewatch = lib('nitrous'), lib('fuel'), lib('garage'), lib('wallet'), lib('places'), lib('chasewatch')
local jobs = lib('jobs')
local shove = require('extensions/beamforspeed/shove')

print('Nitrous')
do
  local n = nitrous.new()
  nitrous.hold(n, true)
  local t = 0
  while nitrous.update(n, {speed = 30, share = 1}, 0.02) do t = t + 0.02 end
  check(near(t, 6, 0.1), string.format('a full bar lasts %.1f s', t))
  nitrous.hold(n, true)
  for _ = 1, 100 do nitrous.update(n, {speed = 30, share = 1}, 0.02) end
  check(not n.on, 'dry: it does not stutter while the key stays down')
  local function fill(how) local m = nitrous.new() m.left = 0 for _ = 1, 250 do nitrous.update(m, how, 0.02) end return m.left end
  local slow, fast, drift, wrong = fill({speed = 10}), fill({speed = 60}), fill({speed = 20, side = 8, ground = 1}), fill({speed = 20, oncoming = true})
  check(fill({speed = 0}) == 0 and slow > 0 and fast > slow * 2 and drift > fast and wrong > slow * 2, string.format('fills in 5 s: slow %.2f, fast %.2f, drift %.2f, oncoming %.2f', slow, fast, drift, wrong))
  local m = nitrous.new() m.left = 0.5
  nitrous.hold(m, true)
  nitrous.update(m, {speed = 30, share = 0}, 1)
  check(m.left == 0.5 and m.on, 'in the air nothing is used')
  check(not nitrous.update(m, {speed = 30, share = 1, blocked = true}, 1) and m.left == 0.5, 'EMP: off, and the bar stands still')
  m.left = 0.2
  check(nitrous.near(m, 7, 1, 2.5, 30, 30) and near(m.left, 0.2 + nitrous.MISS) and not nitrous.near(m, 7, 0, 2.5, 30, 30), 'a near miss counts once')
  do -- empty: nothing comes back for 5 s, and then slowly
    local e = nitrous.new() e.left = 0.08 nitrous.hold(e, true) for _ = 1, 30 do nitrous.update(e, {speed = 60, share = 1}, 0.02) end nitrous.hold(e, false)
    for _ = 1, 230 do nitrous.update(e, {speed = 60, share = 0}, 0.02) end nitrous.near(e, 7, 1, 2.5, 30, 30) check(e.left == 0, 'run dry: 4.6 s later there is still nothing')
    for _ = 1, 30 do nitrous.update(e, {speed = 60, share = 0}, 0.02) end check(e.left > 0, 'after 5 s it comes back')
    e.left, e.rest = 0, 0 for _ = 1, 3000 do nitrous.update(e, {speed = 60, share = 0}, 0.02) end check(e.left == 1, 'full again after a minute at high speed') e.left = 0 for _ = 1, 1250 do nitrous.update(e, {speed = 60, share = 0}, 0.02) end check(e.left < 0.85, string.format('and not after 25 s: %.2f', e.left))
  end
  check(not nitrous.near(m, 8, 1, 2, 30, 30, true) and not nitrous.near(m, 9, 1, 6, 30, 30) and not nitrous.near(m, 10, 1, 2, 2, 30), 'no near miss: a hit, far away, the same speed')
end

print('The push')
do
  local top = shove.topSpeed(150 * 735)
  check(top > 50 and top < 70 and shove.topSpeed(700 * 735) > 90, string.format('top speed: 150 hp %.0f km/h, 700 hp %.0f km/h', top * 3.6, shove.topSpeed(700 * 735) * 3.6))
  local f = function(v, steer, ground, up) return shove.share(v, top, steer or 0, ground or 1, up or 1) end
  check(f(5) == 1 and f(top * 0.95) < 0.5 and f(top * 1.1) == 0, string.format('electric: all of it at 5 m/s, %.2f near the top, nothing above it', f(top * 0.95)))
  check(f(20, 0, 0.25) == 0 and f(20, 0, 1, 0.3) == 0 and f(20, 1) < f(20) * 0.3 and f(-3) == 0, 'nothing in the air, on the roof or backwards, little while steering hard')
  local a, b, c = shove.shot(60e3), shove.shot(150e3), shove.shot(500e3)
  check(a == 40 and near(b, 92.8, 0.1) and c == 200 and shove.shot(2e6) == 260, string.format('a shot: %.0f kW for 60, %.0f for 150, %.0f for 500', a, b, c))
  check(shove.revs(500, 700) == 1 and shove.revs(700, 700) == 0 and shove.revs(750, 700) == 0 and near(shove.revs(682.5, 700), 0.5), 'it ends before the limiter')
end

print('Kinds of damage')
do
  local kinds = require('extensions/beamforspeed/kinds')
  local want = {body = {'etk800_body_sedan', 'covet_strut_bar', 'us_semi_cab_struts', 'etk800_fueltank', 'pickup_radsupport', 'sbr_rollcage_midengine', 'etk800_diffuser_R_tt', 'sbr_enginelid', 'etk800_bumper_F', 'us_semi_fifthwheel'},
    drive = {'etk800_brake_F', 'etk800_halfshafts_R', 'etk_transmission_8AT', 'pickup_coilover_IFS', 'sbr_driveshaft_midengine', 'etk800_differential_F', 'covet_swaybar_R', 'us_semi_hubs_0', 'pickup_axle'},
    engine = {'etk_engine_i6', 'etk800_radiator', 'etk_exhaust_i4_2.0_petrol', 'covet_turbo', 'v8_oilpan', 'etk_intake_i6'}}
  local wrong = {}
  for kind, names in pairs(want) do for _, n in ipairs(names) do if kinds.of('/etk800/etk800_engine/' .. n) ~= kind then wrong[#wrong + 1] = n end end end
  check(#wrong == 0, 'the names of real parts are sorted right ' .. table.concat(wrong, ' '))
  check(kinds.add(0, 1) == 1 and near(kinds.add(0.5, 0.5), 0.75) and kinds.body(45000) == 1 and kinds.body(100) == 0, 'troubles add up and never get past 1')
end

print('Fuel')
do
  -- 60 l and 200 hp, 60 l and 700 hp, 75 kWh and 400 hp: a third of the best power on average
  for _, c in ipairs({{60 * 32e6, 200, false}, {60 * 32e6, 700, false}, {75 * 3.6e6, 400, true}}) do
    local watts = c[2] * 735.5
    local minutes = c[1] / (watts * 0.33 / (c[3] and 0.88 or 0.3) * shove.thirst(c[1], watts, c[3], 28)) / 60
    check(minutes > 20 and minutes < 30.5, string.format('%d hp%s: %.0f minutes of hard driving', c[2], c[3] and ' electric' or '', minutes))
  end
  check(fuel.price(0, 60 * 32) == 96 and fuel.price(1, 60 * 32) == 0 and fuel.price(0.5, 60 * 32) == 48, 'half a tank costs half: $48 of $96')
  local full, money, t = 0.2, 500, 0
  while full < 1 - 1e-9 do local add, cost = fuel.pour(full, 60 * 32, false, money, 0.05) full, money, t = full + add, money - cost, t + 0.05 end
  check(near(money, 500 - 0.8 * 96, 0.01) and near(t, 7.2, 0.11), string.format('fills in %.1f s and costs what it said', t))
  local add, cost = fuel.pour(0, 60 * 32, false, 0.5, 1)
  check(cost == 0.5 and near(add, 0.5 / 96), 'only as much as there is money for')
  check(fuel.warning(0.5) == nil and fuel.warning(0.15) == 'low' and fuel.warning(0.05) == 'very low' and fuel.warning(0) == 'empty', 'warnings')
end

print('Garage')
do
  local function p(n) return garage.price('body', {body = garage.body(n)}) end
check(p(0) == 0 and p(200) == 0 and p(1000) > 0 and p(1000) < p(10000) and p(45000) == 500 and p(1e9) == 500, string.format('body: scratch $%d, dented $%d, wreck $%d', p(1000), p(10000), p(45000)))
  local wreck, tyre = {flat = 4, gone = 0, engine = 1, drive = 1, body = 1}, {flat = 2, gone = 1, engine = 0, drive = 0.01, body = 0}
  check(garage.price('all', wreck) == 1805 and garage.price('tyres', wreck) == 200, 'everything for a wreck: $' .. garage.price('all', wreck))
  check(garage.price('tyres', tyre) == 250 and garage.price('all', tyre) == 250 and garage.price('drive', tyre) == 0, 'only tyres: $50 for a flat one, $150 for a lost wheel, and everything costs the same then')
  local rows = garage.menu({}, wreck, 5000)
  check(#rows == 5 and rows[5].name == 'Everything' and garage.first(rows) == 5 and rows[5].price < rows[1].price + rows[2].price + rows[3].price + rows[4].price, 'the menu: four rows and everything, which is cheaper together')
  garage.menu(rows, wreck, 210)
  check(garage.first(rows) == 1 and rows[1].can and not rows[2].can and rows[1].hint == '4 flat' and rows[2].hint == 'Dead', '$210 is enough for the tyres: they are chosen')
  garage.menu(rows, tyre, 5000)
  check(garage.next(rows, 1) == 5 and garage.next(rows, 5) == 1 and rows[2].hint == 'Fine', 'a tap skips what is fine')
  local fine = {flat = 0, gone = 0, engine = 0, drive = 0, body = 0}
  garage.menu(rows, fine, 100, true)
  check(#rows == 6 and garage.first(rows) == 6 and garage.next(rows, 6) == 6 and rows[6].kind == 'tuning' and rows[6].can and rows[6].price == 0, 'a whole car: the tuning is what is left')
  garage.menu(rows, tyre, 5000, true, true)
  check(#rows == 7 and garage.first(rows) == 5 and garage.next(rows, 5) == 6 and garage.next(rows, 6) == 7 and garage.next(rows, 7) == 1 and rows[7].price == garage.SPRAY, 'repairs, tuning and respray in the only garage')
  garage.menu(rows, tyre, 5000)
  check(#rows == 5, 'and without them the menu is as before')
  check(garage.price('all', {flat = 0, gone = 0, engine = 0, drive = 0, body = 0}) == 0, 'nothing to repair')
  local seen = {}
  for i = 1, 11 do seen[garage.color(nil, 5, function() return i end)] = true end
  check(not seen[5] and garage.color(3, 5) == 3, 'a random colour is never the old one')
  local a, why = garage.shakesOff(true, 1, false)
  check(not a and why and garage.shakesOff(true, 4, false) and not garage.shakesOff(false, 99, false) and not garage.shakesOff(true, 99, true), 'respray: only unseen, only when chased, not in custody')
end

print('Places')
do
  local list = {}
  for i = 1, 40 do list[i] = {x = (i * 397) % 3000, y = (i * 811) % 3000, z = 0, name = 'p' .. i, rank = 4} end
  list[41] = {x = 100, y = 100, z = 0, name = 'real garage', rank = 1, kind = 'repair'}
  local a = places.share(places.spread(list, 6))
  local mixed = {}
  for i = 41, 1, -1 do mixed[#mixed + 1] = list[i] end
  local b, same, apart = places.spread(mixed, 6), true, true
  for i, p in ipairs(a) do same = same and b[i] == p for j = 1, i - 1 do apart = apart and math.sqrt((p.x - a[j].x) ^ 2 + (p.y - a[j].y) ^ 2) >= places.APART end end
  local kinds = {repair = 0, spray = 0}
  for _, p in ipairs(a) do kinds[p.kind] = kinds[p.kind] + 1 end
  check(#a == 6 and same and apart and a[1].name == 'real garage', "the map's own first, then spread out, the same ones every time")
  check(kinds.repair == 4 and kinds.spray == 2, 'two repair garages for every respray')
  check(places.share({{x = 0, y = 0}})[1].kind == 'both', 'a single place does both')
  local function pump(x, y, station, electric) return {x = x, y = y, z = 1, reach = 5, station = station, electric = electric} end
  local s = places.stations({pump(0, 0, 'a'), pump(10, 0, 'a'), pump(20, 0, 'a'), pump(500, 0, 'b'), pump(540, 0, 'c'), pump(580, 0, 'd'), pump(505, 5, 'e', true), pump(5000, 0), pump(5030, 0), pump(5100, 0)})
  check(#s == 5, 'ten pumps are five stations: ' .. #s)
  check(s[1].x == 10 and #s[1].spots == 3 and s[1].reach == 15 and s[2].x == 540 and #s[2].spots == 3 and s[3].electric and #s[4].spots == 2 and #s[5].spots == 1, 'in the middle of the pumps. Neighbours belong together in a row too, but petrol and electric do not')
  local d, q = places.to(s[1], 22, 0)
  check(d == 2 and q.x == 20 and places.nearest(s, nil, 22, 0) == s[1] and places.nearest(s, nil, 505, 5, function(p) return not p.electric end) == s[2], 'the nearest pump counts, and not one for other cars')
  local two = places.share({{x = 0, y = 0, kind = 'repair'}, {x = 0, y = 0, kind = 'repair'}})
  check(two[2].kind == 'spray', 'never only one kind')
  local graph, positions, radius = {}, {}, {}
  for i = 1, 30 do positions['n' .. i], radius['n' .. i], graph['n' .. i] = vec3(i * 50, 0, 0), i <= 15 and 5.5 or 3, {} end
  for i = 1, 29 do local e = {drivability = 1} graph['n' .. i]['n' .. i + 1], graph['n' .. i + 1]['n' .. i] = e, e end
  local busy, quiet = places.besideRoads(graph, positions, radius, true, function() return true end), places.besideRoads(graph, positions, radius, false, function() return true end)
  check(#busy == 15 and #quiet == 15 and math.abs(busy[1].y) > 5.5, 'pumps beside wide roads, garages beside narrow ones, never on the road')
end

print('Wallet')
do
  local w = wallet.new(nil)
  check(w.money == 1500 and wallet.pay(w, 500, 'spentRepairs') and not wallet.pay(w, 5000) and w.money == 1000 and w.stats.spentRepairs == 500, 'pays all or nothing')
  local got = wallet.chase(w, 'escaped', 6, 200)
  check(got == 1300 and w.money == 2300 and w.stats.escaped == 1 and w.stats.bestHeat == 6, 'got away from heat 6 after 200 s: $' .. got)
  local lost = wallet.chase(w, 'busted', 3, 50)
  check(lost == -500 and wallet.fine({money = 100}, 10) == 50, 'busted at heat 3: $500, never more than half of what you have')
  local d = wallet.data(wallet.new(wallet.data(w)))
  check(d.money == w.money and d.stats.escaped == 1 and d.stats.busted == 1, 'saved and loaded: the same')
  local odd = wallet.new({money = -5, stats = 'x', car = 7, settings = {minutes = 1e9}})
  check(odd.money == 1500 and odd.stats.escaped == 0 and odd.car == nil and odd.settings.minutes == nil, 'a damaged save file does no harm')
end

print('How a chase ends')
do
  local function play(steps) local w, out = chasewatch.new(), {} for _, s in ipairs(steps) do out[#out + 1] = chasewatch.update(w, s[1], s[2], s[3], s[4], s[5], 0.2) or '-' end return table.concat(out, ' '), w end
  local c = {suspect = {id = 1}, heat = {level = 4}, unseen = 0}
  check(play({{'run', '', c, {}, 1}, {'run', '', c, {}, 1}, {'idle', 'You got away! Results saved.', {}, nil, 1}, {'idle', '', {}, nil, 1}}) == 'started - escaped -', 'got away')
  check(play({{'run', '', c, {}, 1}, {'run', '', c, {caught = true}, 1}, {'run', '', c, {caught = true}, 1}, {'idle', 'Busted.', {}, nil, 1}}) == 'started busted - -', 'busted, once')
  check(play({{'run', '', c, {}, 1}, {'idle', 'Stopped.', {}, nil, 1}}) == 'started over', 'stopped by hand: no money')
  check(play({{'run', '', c, {}, 2}, {'idle', 'You got away!', {}, nil, 2}}) == '- -', 'an AI driver is no business of ours')
  check(play({{'run', '', c, {}, 1}, {'run', '', c, {caught = true}, 5}}) == 'started escaped', 'they catch the empty car: you got away')
end

print('Jobs')
do
  local graph, positions, radius = {}, {}, {}
  for i = 1, 60 do positions[i .. ''], radius[i .. ''], graph[i .. ''] = vec3(i * 60, 0, 0), 4, {} end
  for i = 1, 59 do local e = {drivability = 1, type = i > 50 and 'private' or nil} graph[i .. ''][i + 1 .. ''], graph[i + 1 .. ''][i .. ''] = e, e end
  local points = jobs.points(graph, positions, radius)
  local fine = #points > 40
  for _, p in ipairs(points) do fine = fine and math.abs(p.y) == 2 and p.x < 3120 and p.x > 60 end
  check(fine, 'they start on the side of public roads, never at a dead end: ' .. #points)
  check(#jobs.points(graph, positions, radius, 10) <= 10, 'big maps: only some of the points')
  math.randomseed(5)
  local cut = false
  local function length(a, b) if cut then return end return math.abs(positions[a].x - positions[b].x) * 1.2 end
  local offers, tries, right = {}, 0, true
  for _, kind in ipairs(jobs.ORDER) do local o repeat tries = tries + 1 o = jobs.offer(kind, points, offers, 1500, 0, '25', math.random, length) until o or tries > 200 offers[#offers + 1] = o end
  for i, o in ipairs(offers) do
    right = right and math.abs(o.x - o.goal.x) >= 600 and math.abs(o.x - 1500) <= 2000 and math.abs(o.x - 1500) >= 100 and o.metres >= 600
    for j = 1, i - 1 do right = right and math.abs(o.x - offers[j].x) >= 200 end
  end
  check(#offers == 3 and right, 'three offers, apart from each other, the goal 600 m away or more')
  cut = true
  local none = true
  for _ = 1, 50 do none = none and not jobs.offer('courier', points, {}, 1500, 0, '25', math.random, length) end
  check(none, 'no way by road: no job')
  check(jobs.pay('courier', 2000) == 420 and jobs.pay('hot', 2000) == 1200 and jobs.pay('getaway', 2000) == 1200, 'for 2 km: courier $420, hot $1200, getaway $1200 and what the chase pays')

  local function new(kind) return jobs.start({kind = kind, x = 0, y = 0, z = 0, goal = {x = 1000, y = 0, z = 0}, metres = 1000, pay = jobs.pay(kind, 1000), seconds = jobs.seconds(kind, 1000)}, 1, 500) end
  local function at(x, speed, more) local s = {x = x, y = 0, z = 0, speed = speed, car = 1, damage = 500, road = true, chased = false, unseen = 0} for k, v in pairs(more or {}) do s[k] = v end return s end
  local j = new('courier')
  check(not jobs.update(j, at(500, 20), 1) and not jobs.update(j, at(1000, 20), 1) and j.hint and jobs.update(j, at(1000, 0), 1) == 'done' and jobs.finish(j) == 260, 'courier: drive there, stop, $260')
  check(not jobs.update(j, at(1000, 0), 999), 'over is over')
  j = new('courier')
  check(jobs.update(j, at(500, 20), 90) == 'failed' and j.why == 'Too late', 'too late')
  j = new('courier') jobs.update(j, at(500, 20, {damage = 8000}), 1) jobs.update(j, at(500, 20, {damage = 0}), 1) jobs.update(j, at(500, 20, {car = 2, damage = 9000}), 1)
  local pay, lost = jobs.finish(j)
  check(j.hurt == 7500 and pay == 182 and lost == 78, 'damage costs pay; a repair or another car does not bring it back, and its old dents do not count')
  check(jobs.update(j, at(500, 20, {car = 2, damage = 50000}), 1) == 'failed', 'a wreck ends it')
  j = new('courier')
  check(jobs.update(j, at(500, 20, {news = 'busted'}), 1) == 'failed' and j.why == 'Busted', 'busted ends it')
  j = new('courier')
  check(not jobs.update(j, at(1000, 0, {car = false}), 1), 'not on foot')

  j = new('hot')
  check(not jobs.update(j, at(100, 20), 1) and not jobs.update(j, at(400, 0), 1) and not jobs.update(j, at(400, 20, {road = false}), 1) and jobs.update(j, at(400, 20), 1) == 'call', 'hot: the police are called on the way, only while driving on a road')
  check(not jobs.update(j, at(500, 20, {coming = true}), 30) and not jobs.update(j, at(1000, 0, {coming = true}), 1), 'no second call and no delivery while they are on their way')
  check(not jobs.update(j, at(1000, 0, {chased = true}), 1) and j.hint and jobs.update(j, at(1000, 0, {chased = true, unseen = 4}), 1) == 'done' and jobs.finish(j) == 750, 'hot: only out of sight, $750')
  j = new('hot') jobs.update(j, at(500, 20, {chased = true}), 1) jobs.update(j, at(500, 20, {news = 'escaped'}), 1)
  check(jobs.update(j, at(1000, 0), 1) == 'done' and jobs.finish(j) == 750, 'hot: or shake them off first')
  j = new('hot')
  local calls = 0
  for _ = 1, 100 do if jobs.update(j, at(500, 20), 1) == 'call' then calls = calls + 1 end end
  check(calls == 3 and jobs.update(j, at(1000, 0), 1) == 'done' and jobs.finish(j) == 260, 'nobody comes after three calls: paid like a courier')

  j = new('getaway')
  jobs.update(j, at(1000, 0), 2) jobs.update(j, at(1000, 10), 1)
  check(not jobs.update(j, at(1000, 0), 2) and jobs.update(j, at(1000, 0), 1) == 'aboard', 'getaway: stop for 3 s in one go')
  check(jobs.update(j, at(1010, 10), 1) == 'call' and not jobs.update(j, at(2000, 40, {chased = true}), 500), 'then the chase, without a clock')
  check(jobs.update(j, at(3000, 40, {news = 'escaped'}), 1) == 'done' and jobs.finish(j) == 1050, 'got away: $1050')
  j = new('getaway') jobs.update(j, at(1000, 0), 3)
  local out for _ = 1, 100 do out = out or (jobs.update(j, at(1500, 20), 1) == 'failed' and j.why) end
  check(out == 'Nobody came after you', 'it cannot hang when no police come')
  j = new('getaway') jobs.update(j, at(1000, 0), 3) jobs.update(j, at(1100, 20, {chased = true}), 1)
  check(jobs.update(j, at(1200, 0, {news = 'fined'}), 1) == 'failed' and j.why:find('took them'), 'getaway: a stop with a ticket ends it')
  for _, how in ipairs({'escaped', 'fined', 'over'}) do -- a chase before they are aboard is not theirs
    j = new('getaway') jobs.update(j, at(200, 20, {chased = true}), 1) jobs.update(j, at(400, 20, {news = how}), 1)
    check(jobs.update(j, at(1000, 0), 3) == 'aboard' and jobs.update(j, at(1010, 10), 1) == 'call', 'getaway: a chase on the way there, ' .. how .. ': the police still come for them')
  end
  local w = wallet.new()
  wallet.job(w, 260) wallet.job(w, nil)
  check(w.money == 1760 and w.stats.jobs == 1 and w.stats.jobsFailed == 1 and wallet.new(wallet.data(w)).stats.jobMoney == 260, 'counted and saved')
end

---------------------------------------------------------------------------------------------------
print('The mode, against a stand-in for the game')
local commands, sent, files, calls = {}, nil, {}, {}
local cars = {}
local Car = {}; Car.__index = Car
function Car:getID() return self.id end
function Car:getJBeamFilename() return self.model end
function Car:queueLuaCommand(t)
  assert(loadstring(t), t) commands[#commands + 1] = {self.id, t}
  local kind = t:match('mend%("(%w+)"%)') if kind then calls.mend = kind end
end
function Car:getNodeAbsPositionXYZ(n) return self.pos.x, self.pos.y - (n == 12 and 2 or 1.5), 0.3 end
function Car:getVelocityXYZ() return 0, VY or 0, 0 end
function Car:getDirectionVectorXYZ() return self.dir.x, self.dir.y, self.dir.z end
function Car:getSpawnWorldOOBB() return {getCenter = function() return vec3(self.pos) end} end
function Car:getInitialLength() return 4.6 end
function Car:getPositionXYZ() return self.pos.x, self.pos.y, self.pos.z end
function Car:getPosition() return vec3(self.pos) end
function Car:getDirectionVector() return vec3(self.dir) end
function Car:getDirectionVectorUp() return vec3(0, 0, 1) end
function Car:getActive() return true end
function Car:isPlayerControlled() return player == self.id end
local function car(id, x, y, model, config) cars[id] = setmetatable({id = id, model = model or 'etk800', partConfig = config or 'vehicles/etk800/854.pc', pos = vec3(x, y, 0), dir = vec3(0, 1, 0)}, Car) end
player, VY = 1, 0
car(1, 0, 0) car(2, 500, 3) car(3, 505, 3, 'etk800', 'vehicles/etk800/police.pc')
map = {objects = {}, findClosestRoad = function(p) return 'a', 'b', math.abs(p.x) end, getRoadRules = function() return {rightHandDrive = false} end,
  getGraphpath = function() return ROADS end, getMap = function() return {nodes = {a = {radius = 5}, b = {radius = 5}}} end}
local wide = {drivability = 1}
ROADS = {graph = {a = {b = wide}, b = {a = wide}}, positions = {a = vec3(0, -1000, 0), b = vec3(0, 1000, 0)}, radius = {a = 5, b = 5}}
for id, c in pairs(cars) do map.objects[id] = {pos = c.pos, vel = vec3(0, 0, 0), dirVec = c.dir, damage = 0, objectCollisions = {}} end
getObjectByID = function(id) return cars[id] end
getPlayerVehicle = function() return cars[player] end
getCurrentLevelIdentifier = function() return LEVEL end
be = {enterVehicle = function(_, p, veh) player = veh.id end, getSurfaceHeightBelow = function() return 0 end}
castRayStatic = function(_, _, len) return len end
local function spot(name, x, y) return {name = name, pos = vec3(x, y, 0.3)} end
freeroam_facilities = {getFacilities = function() return {gasStations = PUMPS, garages = {{parkingSpotNames = {'g'}}}, dealerships = {{parkingSpotNames = {'d'}}}} end,
  getParkingSpotsForFacility = function(f) return {f.parkingSpotNames[1] == 'g' and spot('g', 0, 900) or spot('d', 900, 0)} end}
PUMPS = {{id = 's', energyTypes = {'gasoline', 'diesel'}, pumps = {{'pump1', 'icon1'}, {'pump2', 'icon2'}, {'pump3', 'icon3'}}}}
local PUMP_AT = {pump1 = {-20, 300}, pump2 = {0, 300}, pump3 = {20, 300}}
-- things in the world: lights and shapes, by name
local things, ids = {}, {}
local Thing = {}; Thing.__index = Thing
function Thing:setField(k, _, value) assert(type(value) == 'string', k) self[k] = value end
function Thing:registerObject(name) assert(not things[name], name .. ' is there twice') self.name, things[name] = name, self end
function Thing:getId() self.id = self.id or #ids + 1 ids[self.id] = self return self.id end
function Thing:setPosition(p) self.at = vec3(p) end
function Thing:setPosRot(x, y, z, a, b, c, d) assert(d) self.at, self.rot = vec3(x, y, z), quat(a, b, c, d) end
function Thing:setScale(v) self.size = vec3(v) end
function Thing:updateInstanceRenderData() assert(self.useInstanceRenderData) end
function Thing:postApply() end
function Thing:delete() things[self.name] = nil ids[self.id] = nil end
createObject = function(kind) assert(kind == 'PointLight' or kind == 'TSStatic') return setmetatable({}, Thing) end
simObjectExists = function(o) return things[o.name] ~= nil end
loadJsonMaterialsFile = function(f) calls.materials = f end
local NOFILE
FS = {fileExists = function(_, f)
  if NOFILE and f:find(NOFILE, 1, true) then return false end
  if f:find('/deck.lua', 1, true) then return false end -- owned_test.lua
  if f:find('/tuning.lua', 1, true) then return TUNING == true end -- it has its own test
  local h = io.open('policecommand' .. (f:sub(1, 1) == '/' and f or '/' .. f), 'rb') if h then h:close() end return h ~= nil
end}
scenetree = {findObjectById = function(id) return ids[id] end, findObject = function(name) local p = PUMP_AT[name]
  return things[name] or p and {getPosition = function() return vec3(p[1], p[2], 0) end, getScale = function() return vec3(5, 6, 3) end} end}
gameplay_sites_sitesManager = {getCurrentLevelSitesFileByName = function() end, loadSites = function() end}
local original = function() end
freeroam_gasStations = {refuelCar = original}
gameplay_rawPois = {clear = nop}
settings = {getValue = function() return 'metric' end}
gameplay_traffic = {getState = function() return TRAFFIC end, getTrafficData = function() return {[2] = {}} end, removeTraffic = function(id, stop) calls.traffic = id end}
gameplay_walk = {removeVehicleFromBlacklist = nop}
core_groundMarkers = {setPath = function(p, how) calls.path, calls.paths = p or false, (calls.paths or 0) + 1 assert(not p or how.async) end}
core_vehicle_colors = {setVehiclePaint = function(i, paint, id) calls.paint = {i, paint, id} end}
createVehiclePaint = function(c) return {baseColor = {c.x, c.y, c.z, c.w}} end
spawn = {safeTeleport = function(veh, pos, rot) assert(veh and pos.x and rot.w) calls.repair = veh.id map.objects[veh.id].damage = 0 end}
career_career = {isActive = function() return CAREER end}
local heard = {}
Engine = {Audio = {playOnce = nop, intercomPlayPacenote = function(o) assert(FS:fileExists(o.filename), o.filename) heard[#heard + 1] = o.filename:match('([%w_]+)%.ogg$') calls.sound = (calls.sound or 0) + 1 calls.name = calls.name or {} calls.name[calls.sound] = heard[#heard] return calls.sound end,
  intercomStopPacenote = function(id) calls.hushed = (calls.hushed or 0) + (calls.name[id] == 'refuel_loop' and 1 or 0) end}}
ColorF = function(...) return {...} end; ColorI = ColorF; String = tostring
debugDrawer = {drawCylinder = function(_, a, b, r, c) assert(a.x and b.x and r > 0 and c) calls.drawn = (calls.drawn or 0) + 1 end, drawTextAdvanced = nop}
guihooks = {trigger = function(name, d) if name == 'BeamForSpeedPose' then calls.pose = d return end if name == 'BeamForSpeedWay' then calls.way = d calls.ways = (calls.ways or 0) + 1 return end assert(name == 'BeamForSpeedHud') sent = d calls.sent = (calls.sent or 0) + 1 end}
ui_message = function(t) calls.message = t end
jsonReadFile = function(f) return files[f] end
core_vehicle_manager = {getVehicleData = function(id) return cars[id] and {config = {partConfigFilename = cars[id].partConfig, parts = {body = 'x'}}} end}
jsonWriteFile = function(f, d, _, _, atomic) assert(atomic == true and f:find('^settings/beamforspeed/')) files[f] = d calls.saves = (calls.saves or 0) + 1 return true end
ui_imgui = {BoolPtr = function(v) return {[0] = v} end, IntPtr = function(v) return {[0] = v} end}
local POLICE = {state = 'idle', message = '', chase = {units = {}, wrecks = {}}, team = {}}
policecommand_boxTest = {showDisplay = function(yes) calls.display = yes end, getState = function() return POLICE.state, POLICE.message end, getChase = function() return POLICE.chase, nil, POLICE.team end,
  stop = function(t) POLICE.state, POLICE.message = 'idle', t end, suspectChanged = function(id) calls.told = id end}

local extra = {}
package.loaded['policecommand/lua/ge/extensions/beamforspeed/extras'] = {trafficOn = true, setTraffic = nop,
  start = function(o) assert(type(o.say) == 'function' and o.earn and o.pay and o.guide and o.money and o.record and o.trick) extra.on, extra.o = true, o end, stop = function() extra.on, extra.car = false, player end,
  update = function(dt, sim, id, bonus) assert(extra.on and dt and sim and type(bonus) == 'boolean') extra.id, extra.bonus, extra.n = id, bonus, (extra.n or 0) + 1 end,
  known = function(level) extra.known = level end, newCar = nop, jam = nop, spot = nop, outcome = nop, raceRoad = function() return extra.road, extra.roadAt, extra.road and 800 end, challenge = nop,
  again = function() extra.again = (extra.again or 0) + 1 end, fields = function(hud) hud.powers = {} end, places = function() return extra.places end, strength = function(p, w) extra.strong = p / w end,
  wanted = function(heat, why) extra.heat = heat if policecommand_boxTest.startOnPlayer then policecommand_boxTest.startOnPlayer({heat = heat}) end return true end,
  racer = function() return extra.near end, makeRoom = function() return true end, cards = nop, raceHold = function() return false end, raceKind = function() return false end, count = nop, reset = nop, raceKey = function() local was = extra.racer or false extra.racer = false return was end, closePage = function() local was = extra.page extra.page = false return was end, ticket = function(money) return 240, {'Speeding: 94 in a 50 zone'} end, over = function(how, money) extra.over = {how, money} end, use = function() extra.used = true end, next = function() extra.nexted = true end}
local M = require('/lua/ge/extensions/beamforspeed/main')
beamforspeed_main = M
local full, speed, share, damageFree = 0.5, 0, 0, true
local function run(seconds, silent)
  for _ = 1, math.floor(seconds / 0.02 + 0.5) do
    M.onUpdate(0.02, 0.02)
    M.onPreRender(0.02, 0.02)
    if not silent then for i = #commands, 1, -1 do -- what the real car would do with it
      local add = commands[i][1] == player and commands[i][2]:match('fill%(([%d.]+)%)')
      if add then full = full + tonumber(add) end
      local set = commands[i][1] == player and commands[i][2]:match('fill%(([%d.]+),true%)')
      if set then full = tonumber(set) end
      commands[i] = nil
    end end
    M.car(player, share, full, 60 * 32, false, speed, 0, 1, false, 60)
  end
end
local function go(x, y) cars[player].pos:set(x, y, 0) run(0.5) end
local function hold(s) M.action(true) run(s) M.action(false) run(0.3) end

LEVEL, CAREER, TRAFFIC = 'test', false, 'off'
local before = {}
for k in pairs(_G) do before[k] = true end
run(1)
check(not calls.sent and not calls.drawn and not calls.saves and #commands == 0, 'off: nothing sent, drawn or saved')
CAREER = true
check(not M.start() and not M.isOn(), "refuses while the game's career runs")
CAREER = false
check(M.start() and M.isOn(), 'starts')
run(0.5)
local list = M.getPlaces()
local kinds = {fuel = 0, repair = 0, spray = 0}
for _, p in ipairs(list) do kinds[p.kind] = kinds[p.kind] + 1 end
check(kinds.fuel == 1 and #list[1].spots == 3 and kinds.repair > 0 and kinds.spray > 0, string.format('places: %d pump, %d repair, %d respray', kinds.fuel, kinds.repair, kinds.spray))
check(sent.money == 1500 and sent.full == 0.5 and near(sent.fuel.left, 0.5) and sent.fuel.low == false and sent.fuel.electric == false and sent.nitro.left == 1 and sent.nitro.on == false, 'the display is fed')
check(calls.display == true and sent.alert.text == 'BEAM FOR SPEED' and sent.alert.tone == 'info', 'the police display stays on, and the first alert')
check(#sent.marks > 0 and #sent.marks <= 8 and sent.marks[1].kind == 'fuel' and sent.marks[1].y == 300, 'places around the car, nearest first: ' .. #sent.marks)
local function say(engine, bad) -- what the car reports
  M.lamps(player, {engine = engine, oil = false, coolant = false, battery = false, brakes = false, handbrake = false, lights = 0, abs = false, tc = false, left = false, right = false, door = false},
    {fl = bad.flat > 0 and 1 or 0, fr = 0, rl = 0, rr = bad.gone > 0 and 2 or 0}, bad)
end
local function hurt(flat, gone, engine, drive, body) return {flat = flat, gone = gone, wheels = 4, engine = engine, drive = drive, body = body} end
check(sent.lamps == nil and sent.tyres == nil and sent.parts.body == 0, 'no lamps before the car has spoken')
say(0, hurt(0, 0, 0, 0, 0)) run(0.1)
check(sent.lamps.engine == 0 and sent.tyres.fl == 0, 'lamps and tyres')
local n = sent.alert.n
say(1, hurt(2, 0, 0.3, 0, 0)) run(0.1)
check(sent.alert.n == n + 1 and sent.alert.text == 'TYRE BURST' and sent.alert.tone == 'bad' and near(sent.parts.tyres, 0.25) and sent.tyres.fl == 1 and sent.parts.engine == 0.3, 'a burst tyre is an alert')
say(2, hurt(2, 1, 1, 0, 0)) run(0.1)
check(sent.alert.text == 'ENGINE DEAD' and sent.alert.tone == 'danger', 'so is a dead engine')
say(0, hurt(0, 0, 0, 0, 0))

go(0, 300)
check(sent.prompt and sent.prompt:find('refuel, $48', 1, true) and (calls.drawn or 0) > 0, 'at the pump, with its marker: ' .. tostring(sent.prompt))
local poi = {} M.onGetRawPoiListForLevel('test', poi)
local stations = 0 for _, m in ipairs(sent.marks) do stations = stations + (m.kind == 'fuel' and 1 or 0) end
local pois = 0 for _, e in ipairs(poi) do if e.markerInfo.bigmapMarker.icon == 'poi_fuel_round' then pois = pois + 1 end end
check(stations == 1 and pois == 0, 'three pumps are one place for the display, and the big map has it from the game')
go(20, 300) check(sent.can, 'the pump at the side works') go(10, 300) check(not sent.can, 'between two pumps: no') go(0, 300)
do -- the panel of the pump
  local f = sent.fuel
  check(f.title == 'Gas station' and f.part == 0.5 and f.litres == 0 and f.cost == 0 and f.price == 1.6 and f.key == 'T' and not f.on and not f.full and not f.broke and near(f.left, 0.5), 'the panel of the pump, in the table of the gauge')
  heard = {} M.action(true) run(2.25) f = sent.fuel
  check(f.on and f.part > 0.65 and f.part < 0.8 and near(f.litres, (f.part - 0.5) * 60, 1.5) and near(f.cost, f.litres * 1.6, 0.2), string.format('holding it fills up: %.0f %%, %.1f l, $%.2f', f.part * 100, f.litres, f.cost))
  check(heard[1] == 'refuel_start' and heard[2] == 'refuel_loop' and #heard == 2, 'click, then the pump: ' .. table.concat(heard, ' '))
  local hushed = calls.hushed or 0 M.action(false) run(0.1) local cost, tank = sent.fuel.cost, full
  check((calls.hushed or 0) > hushed, 'and the pump is quiet at once, not when its sound is over')
  check(heard[3] == 'refuel_end' and not sent.fuel.on, 'letting go stops at once')
  run(2) check(#heard == 3 and full == tank and sent.fuel.cost == cost and near(M.getSave().money, 1500 - cost, 0.02), 'and what was bought stays bought: $' .. cost)
  M.action(true) run(1) speed = 5 run(0.3) check(not sent.fuel.on and sent.fuel.title == nil, 'he drives off: it stops') tank = full run(1) check(full == tank, 'with the key still down as well') M.action(false) speed = 0 run(0.5)
end
hold(7)
check(near(full, 1, 0.001) and near(M.getSave().money, 1452, 0.1) and sent.fuel.full and not sent.fuel.on, string.format('tank %.2f, money $%.2f', full, M.getSave().money))
full = 0.5 run(0.3) hold(2)
check(full > 0.6 and full < 0.8 and near(M.getSave().money, 1452 - (full - 0.5) * 96, 0.2), 'let go half way: paid for what is in it')
do
  local pour = fuel.pour local purse, tank = 5, full
  fuel.pour = function(a, b, c, _, e) local add, cost = pour(a, b, c, purse, e) purse = purse - cost return add, cost end
  heard = {} run(0.3) M.action(true) run(2.5)
  check(purse < 0.01 and near(full - tank, 5 / 96, 0.002) and sent.fuel.broke and not sent.fuel.on and heard[#heard] == 'refuel_end', 'no money left: it stops') M.action(false) run(0.3) fuel.pour = pour
end

go(0, 900)
check(sent.prompt == 'Nothing to repair', 'an undamaged car')
check(sent.menu == nil, 'no menu without damage')
say(1, hurt(2, 0, 0.5, 0, 0.5)) run(0.5)
local money = M.getSave().money
check(sent.menu and #sent.menu.rows == 5 and sent.menu.pick == 5 and sent.menu.rows[1].price == 100 and sent.menu.rows[3].hint == 'Fine' and not sent.menu.rows[3].can, 'the menu of the garage: ' .. sent.prompt)
local function tapped() M.action(true) run(0.1) M.action(false) run(0.3) return sent.menu.pick end
check(tapped() == 1 and tapped() == 2 and tapped() == 4 and tapped() == 5 and tapped() == 1, 'a tap goes on to the next, past what is fine')
hold(1) run(2)
check(calls.mend == 'tyres' and not calls.repair and money - M.getSave().money == 100 and sent.fade == 0 and sent.alert.text == 'REPAIRED' and sent.alert.sub == 'New tyres', 'only the tyres: $100, no reset')
M.reset(99) check(not calls.repair, 'a reset for another car: no') M.reset(1) check(calls.repair == 1, 'a reset when the car asks for it')
calls.repair, calls.mend = nil, nil
say(1, hurt(0, 0, 0.5, 0, 0.5)) run(0.5) money = M.getSave().money
local price = sent.menu.rows[5].price
hold(1) run(2)
check(calls.repair == 1 and not calls.mend and money - M.getSave().money == price, 'everything: like new, $' .. price)
say(1, hurt(4, 0, 1, 1, 1)) M.pay(M.getSave().money - 210) run(0.5)
check(sent.menu.pick == 1 and sent.can and not sent.menu.rows[5].can, 'with $210 a wreck still gets its tyres')
tapped() check(not sent.can and sent.prompt:find('Engine costs $900, you have $', 1, true), sent.prompt)
M.earn(3000) say(0, hurt(0, 0, 0, 0, 0)) run(0.5)

go(900, 0)
M.action(true) run(0.1) M.action(false) run(0.3)
check(sent.prompt:find('Midnight blue', 1, true), 'a tap picks a colour: ' .. tostring(sent.prompt))
POLICE.state, POLICE.chase.suspect, POLICE.chase.heat, POLICE.chase.unseen = 'run', {id = 1}, {level = 5}, 0
run(1) hold(1) run(2)
check(calls.paint and POLICE.state == 'run', 'respray while they watch: new colour, still hunted')
heard = {} run(0.5) local quiet = #heard POLICE.chase.heat.level = 6 run(0.5) POLICE.chase.heat.level = 5 run(0.3) POLICE.chase.heat.level = 6 run(0.3)
check(quiet == 0 and table.concat(heard, ' ') == 'heat_up', 'one level up is heard once: ' .. table.concat(heard, ' ')) heard = {}
POLICE.chase.unseen = 9 run(0.5)
money = M.getSave().money
hold(1) run(2)
check(POLICE.state == 'idle' and M.getSave().stats.escaped == 1 and M.getSave().money > money, 'respray unseen: they have lost you, and it pays')
check(table.concat(heard, ' ') == 'escaped', 'and it is heard: ' .. table.concat(heard, ' '))

go(500, 0)
check(not (sent.prompt or ''):find('take', 1, true), 'beside a car: nobody offers to take it: ' .. tostring(sent.prompt))
POLICE.state, POLICE.message, POLICE.chase.unseen = 'run', '', 9 run(0.5)
check(player == 1 and not sent.can, 'and the key has nothing to do there')
POLICE.message = 'You got away!'
POLICE.state, POLICE.team.caught = 'idle', false run(0.5)
cars[1].pos:set(-900, 0, 0) run(0.5)

go(-500, 0)
calls.path, calls.paths = nil, 0
local sends = calls.sent
heard = {} M.action(true) check(table.concat(heard, ' ') == 'directions', 'a tap for directions is heard')
check(calls.sent == sends + 1 and sent.route and sent.route.now.kind == 'fuel' and sent.route.next.kind == 'repair' and sent.route.left == 1 and sent.guide == 'fuel' and calls.paths == 0, 'a tap answers in the same picture: where to, and what comes next')
check(sent.route.now.name == 'Gas station' and sent.route.now.dist == 566 and sent.route.next.dist == 1029, 'with names and metres: ' .. sent.route.now.dist .. ', ' .. sent.route.next.dist)
local n, alerts = sent.route.n, sent.alert.n
run(0.1) M.action(false) run(0.4)
check(sent.route.n == n and calls.paths == 1 and calls.path.y == 300 and calls.path.x == 0 and sent.alert.n == alerts, 'letting go is no second tap. The road comes a moment later, and no alert')
local asked for _, m in ipairs(sent.marks) do if m.asked then asked = (asked or 0) + 1 check(m.kind == 'fuel', 'the station is marked as asked for') end end
check(asked == 1, 'one place is asked for')
calls.paths = 0
local seen = {}
for _ = 1, 3 do M.action(true) seen[#seen + 1] = sent.route.now.kind .. '>' .. sent.route.next.kind M.action(false) end
check(table.concat(seen, ' ') == 'repair>spray spray>off off>fuel' and sent.guide == false and calls.path == false, 'fast taps: ' .. table.concat(seen, ' ') .. '. No jobs here, so they are left out')
run(0.5) check(calls.paths == 1, 'and no road is worked out for them')
do -- a given way (a race): without the game's column, and a place he has passed is not one to go back to
  local how, before = nil, core_groundMarkers.setPath
  core_groundMarkers.setPath = function(p, h) how = h or how return before(p, h) end
  core_groundMarkers.routePlanner = {path = {{fixed = true}, {fixed = true}, {}, {fixed = true}}}
  M.leadTo(10, 900, 0, 'Checkpoint 1 of 3', {{0, 300, 0}, {0, 600, 0}})
  run(0.1)
  local path = core_groundMarkers.routePlanner.path
  do -- the way on the small map
    local was = core_groundMarkers.routePlanner.path
    core_groundMarkers.routePlanner.path = {{pos = vec3(0, 0, 0)}, {pos = vec3(0, 50, 0)}, {pos = vec3(60, 50, 0)}} run(0.6)
    check(calls.way and calls.way.points and #calls.way.points == 6 and calls.way.points[5] == 60, 'the directions are on the small map')
    local routes = {} M.onMinimapRouteOverride(routes) check(#routes == 0, 'the small map of the game draws them by itself')
    extra.road, extra.roadAt = {at = function(_, s, l) return s, l, 0 end, raceAt = function() return 2 end}, 100 run(0.6)
    check(calls.way.points[2] == 2 and calls.way.points[1] <= 100 and calls.way.points[#calls.way.points - 1] == 800, 'in a race it is the road of the race')
    M.onMinimapRouteOverride(routes) check(#routes == 1 and routes[1][#routes[1]].pos.x == 800, 'also on the small map of the game')
    extra.road, core_groundMarkers.routePlanner.path = nil, was run(0.6)
    check(calls.way.points == false, 'and then it is gone')
  end
  check(how.clearPathOnReachingTarget == false and #calls.path == 3 and not path[1].fixed and path[2].fixed and path[4].fixed, 'a given way: no column of the game on it, what is passed is passed')
  M.leadTo(10, 900, 0, 'A racer') check(how.clearPathOnReachingTarget == true, 'to one place: as ever')
  M.leadTo(nil) core_groundMarkers.setPath, core_groundMarkers.routePlanner = before, nil
  calls.paths = 1
end
M.action(true) M.action(false) run(3.5) check(sent.route and sent.route.left < 0.2, 'the picker runs out')
run(1) check(sent.route == nil and sent.guide == 'fuel', 'and closes, the directions stay')

speed, share, VY = 30, 1, 83
M.exhausts(player, {12, 11, 12, 11, 12, 11})
local function shapes(kind) local n = 0 for name, t in pairs(things) do if name:find(kind, 1, true) and not t.hidden then n = n + 1 end end return n end
check(shapes('beamforspeed') == 0 or shapes('Glow') == shapes('beamforspeed'), 'the shapes are made ahead of time and hidden')
local yes, left = M.boost() check(yes == false and left == 1, 'boost: off')
heard = {}
M.nitro(true) M.burn(player, true) run(0.06)
check(shapes('Pop') == 3 and heard[1] == 'nitro_start', 'it begins with an orange pop and its sound')
run(2)
check(sent.push and sent.nitro.on and sent.nitro.left < 0.75 and M.camera.push > 0.8, string.format('nitrous: bar at %.2f, the view gets wider', sent.nitro.left))
yes, left = M.boost() check(yes == true and near(left, sent.nitro.left, 0.01), 'boost: on')
local flame, glow = things.beamforspeedFlame1, things.beamforspeedGlow1
check(shapes('Flame') == 3 and shapes('Core') == 3 and shapes('Pop') == 0, 'a flame and a core at each of three pipes')
check(glow.isEnabled == 'true' and near(glow.at.y, cars[player].pos.y - 2.35) and not things.beamforspeedGlow3, 'a blue light at two of them')
local tip = flame.rot * vec3(0, 1, 0)
check(near(flame.at.y, cars[player].pos.y - 1.97, 0.001) and near(tip.y, -1) and flame.size.y > 1 and flame.size.y < 1.6, string.format('it points backwards and is %.2f m long at 300 km/h', flame.size.y))
cars[player].pos.y = cars[player].pos.y + 1.4 -- the physics moves the car between onUpdate and the drawing
M.onPreRender(0.02, 0.02)
check(near(flame.at.y, cars[player].pos.y - 1.97, 0.001), 'and in the same picture it is where the car is')
VY = 0 run(0.1) check(flame.size.y < 0.6, string.format('%.2f m when the car stands', flame.size.y))
M.exhausts(player, {12, 11}) run(0.1)
check(shapes('Flame') == 1, 'an exhaust that broke off has none')
M.onPreRender(0.02, 0) check(shapes('Flame') == 1, 'in a pause it stays')
M.nitro(false) M.burn(player, false) share = 0 run(0.1)
check(shapes('Pop') == 1, 'a pop at the end') run(1.4)
check(shapes('beamforspeed') - shapes('Glow') == 0 and glow.isEnabled == 'false', 'and it all goes out')
check(not sent.push and M.camera.push < 0.05, 'and back')
speed, share, full = 0, 0, 0 run(0.5)
heard = {} M.nitro(true) run(0.1) M.nitro(false)
check(heard[1] == 'nitro_dry' and #heard == 1, 'without fuel the nitrous only clicks')
check(sent.alert.text == 'OUT OF FUEL' and sent.fuel.low, 'out of fuel is an alert')
hold(6.5)
check(full > 0.09, 'out of fuel: a delivery brings a bit')

full = 0.4 run(0.3) speed = 60 heard = {} run(25) speed = 0
check(heard[1] == 'nitro_full' and #heard == 1 and sent.nitro.left == 1, 'full again: a soft tone, once')
check(extra.on and extra.id == player and extra.n > 100 and sent.powers, 'the powers and the traffic run along')
M.power() M.nextPower() check(extra.used and extra.nexted, 'and have their keys')
M.cockpit.heard(player, {{id = 'esc', name = 'ESC', state = 'On', tone = ''}, {id = 'abs', name = 'ABS', state = 'On', tone = ''}}) run(0.3) check(#sent.controls == 2 and sent.controls[1].pick and sent.controlsKey and sent.controlsNextKey, 'the switches of the car are in the message, with their keys')
M.nextControl() run(0.3) check(sent.controls[2].pick, 'the next one') M.control() check(commands[#commands][1] == player and commands[#commands][2]:find('next("abs")', 1, true), 'and its key switches it in the car') check(calls.pose and calls.pose[2] == cars[player].pos.x and calls.pose[3] == cars[player].pos.y, 'where the car is goes out with every picture')
full = 1 commands = {} M.onVehicleSpawned(player) run(0.3)
check(near(full, 0.4) and near(sent.full, 0.4) and sent.lamps == nil, 'a car with other parts: the tank is as full as before, and it has to say anew what is broken')

commands = {}
M.stop()
check(extra.on == false, 'they stop too')
local bye
for _, c in ipairs(commands) do bye = bye or c[1] == player and c[2]:find('beamforspeed_car.stop', 1, true) end
check(bye and freeroam_gasStations.refuelCar == original and calls.path == false and sent.on == false and M.camera.push == 0 and not next(things) and calls.display == false, 'off again: the car is let go, the pumps and the directions are as before')
local was, drawn = calls.sent, calls.drawn
commands = {} run(1, true)
check(calls.sent == was and calls.drawn == drawn and #commands == 0, 'and nothing runs any more')
local left = {}
for k in pairs(_G) do if not before[k] then left[#left + 1] = k end end
check(#left == 0, 'no global names left behind' .. table.concat(left, ' '))

-- a map with a long road, for the jobs
local flatRoads, flatNodes = ROADS, map.getMap
do
  local graph, positions, radius, nodes = {}, {}, {}, {}
  for i = 1, 80 do local n = 'r' .. i positions[n], radius[n], graph[n] = vec3(3000, i * 50, 0), 5, {} nodes[n] = {pos = positions[n], radius = 5} end
  for i = 1, 79 do local e = {drivability = 1} graph['r' .. i]['r' .. i + 1], graph['r' .. i + 1]['r' .. i] = e, e end
  ROADS = {graph = graph, positions = positions, radius = radius}
  map.getMap = function() return {nodes = nodes} end
  map.findClosestRoad = function(p) local i = math.max(1, math.min(79, math.floor(p.y / 50))) return 'r' .. i, 'r' .. i + 1, math.abs(p.x - 3000) end
  map.getPath = function(a, b) return {a, b} end
  map.getPathLen = function(p) return math.abs(positions[p[1]].y - positions[p[2]].y) end
end
POLICE.chase = {units = {}, wrecks = {}, heat = {level = 5}, unseen = 0} POLICE.team = {}
do -- a traffic fine, and what the city may ask the mode for
  M.start() run(1) local before = M.getSave().money extra.o.earn(500) check(M.getSave().money == before + 500, 'the city pays') 
  POLICE.state, POLICE.message, POLICE.chase.suspect = 'run', '', {id = player} run(0.5) POLICE.state, POLICE.message = 'idle', 'Fined. Results saved.' run(0.5)
  check(M.getSave().money == before + 260 and M.getSave().stats.fined == 1 and extra.over[1] == 'fined' and extra.over[2] == -240, 'stopped and fined: ' .. sent.alert.text .. ' / ' .. tostring(sent.alert.sub))
  extra.places = {{kind = 'patrol', x = sent.marks[1] and sent.marks[1].x or 0, y = 0, z = 0}} extra.o.guide(100, 50, 0, 'The bridge') run(0.5) check(sent.guide == 'event' and calls.path and calls.path.x == 100, 'directions to an event') extra.o.guide(nil) run(0.3) check(not sent.guide, 'and off again')
  do local before = sent.guide extra.racer = true M.action(true) run(0.1) M.action(false) run(0.3) check(extra.racer == false and sent.guide == before, 'a racer beside him: the key asks them and leaves the directions alone') end
  extra.places = nil M.strength(player, 300, 1500) check(extra.strong == 0.2, 'the car says how strong it is') extra.page = true M.action(true) run(0.1) M.action(false) check(extra.page == false and sent.guide == false, 'the key closes the result page and does nothing else') extra.o.trick(25) check(M.getSave().stats.tricks == 25, 'tricks are counted')
  do -- he has hit somebody
    local E, price, away, done = package.loaded['policecommand/lua/ge/extensions/beamforspeed/extras'], 260, 8, 0
    E.claim = function() if price then return price, away end end E.settle = function() price, done = nil, done + 1 return true end
    local money = M.getSave().money speed = 12 run(0.4) check(sent.prompt and sent.prompt:find('^Stop next to them'), 'driving: ' .. tostring(sent.prompt))
    speed = 0 run(0.4) check(sent.prompt and sent.prompt:find('exchange insurance, $260', 1, true), 'standing: ' .. tostring(sent.prompt))
    M.action(true) run(0.2) M.action(false) run(0.2) check(done == 0, 'a tap does not pay') hold(1.2) check(done == 1 and M.getSave().money == money - 260 and sent.alert.text:upper():find('^INSURANCE'), 'held: paid, ' .. tostring(sent.alert.text))
    run(0.4) check(not (sent.prompt or ''):find('insurance'), 'then it is over') E.claim, E.settle = nil, nil
  end
  M.stop()
end
policecommand_boxTest.startOnPlayer = function() calls.chases = (calls.chases or 0) + 1 POLICE.state = 'garage' end
local function chase() POLICE.state, POLICE.message, POLICE.chase.suspect, POLICE.chase.unseen = 'run', '', {id = player}, 0 run(0.5) end
local function job(kind) for _, o in ipairs((M.getJobs())) do if o.kind == kind then return o end end end
local function running() local _, j = M.getJobs() return j end
local function accept(kind) speed = 0 go(3000, 2000) run(6) local o = job(kind) go(o.x, o.y) hold(1) return o end
cars[1].pos:set(-9000, 0, 0) cars[2].pos:set(-9000, 50, 0) cars[3].pos:set(-9000, 90, 0) map.objects[player].damage = 0
full, speed, share = 1, 0, 0
M.start() go(3000, 2000) run(6)
check(#(M.getJobs()) == 3 and job('courier') and job('hot') and job('getaway'), 'three offers, one of each kind')
local before = calls.drawn
local o = job('courier') go(o.x, o.y)
check(sent.prompt:find('Courier: $' .. o.pay, 1, true) and sent.prompt:find('km, low risk. Hold {key} to accept', 1, true) and calls.drawn > before, sent.prompt)
hold(1)
check(running() and sent.job.kind == 'Courier' and sent.job.dist >= 595 and sent.job.left > 0 and calls.path.y == o.goal.y and #sent.marks <= 8 and (function() for _, m in ipairs(sent.marks) do if m.kind == 'goal' then return true end end end)() and #(M.getJobs()) == 0, 'accepted: one line on the display, the way on the road')
local money = M.getSave().money
heard = {} go(o.goal.x, o.goal.y) check(table.concat(heard, ' ') == 'money', 'the pay is heard: ' .. table.concat(heard, ' '))
check(not running() and not sent.job and M.getSave().money == money + o.pay and M.getSave().stats.jobs == 1 and calls.path == false, 'delivered: ' .. sent.note)
check(sent.alert.text == 'JOB DONE' and sent.alert.sub == '$' .. o.pay and sent.alert.tone == 'good', 'as an alert too')
o = accept('courier') map.objects[player].damage = 20000 run(0.5) money = M.getSave().money go(o.goal.x, o.goal.y)
check(M.getSave().money - money < o.pay * 0.41 and M.getSave().money > money, 'with damage: ' .. sent.note)
map.objects[player].damage = 20000
o = accept('courier') go(0, 900) say(1, hurt(0, 0, 0, 0.5, 0.6)) run(0.3) M.action(true) run(0.1) M.action(false) run(0.3)
if sent.menu.pick ~= 3 then for _ = 1, 3 do if sent.menu.pick ~= 3 then M.action(true) run(0.1) M.action(false) run(0.3) end end end
M.action(true) run(0.9) M.action(false) run(0.7) map.objects[player].damage = 0 run(0.3) map.objects[player].damage = 20000 run(1.5)
money = M.getSave().money go(o.goal.x, o.goal.y)
check(calls.mend == 'drive' and M.getSave().money == money + o.pay, 'a repair on the way that bends the rest again is no new damage')
map.objects[player].damage = 0 say(0, hurt(0, 0, 0, 0, 0))
accept('courier') M.giveUp() run(0.3)
check(not running() and M.getSave().stats.jobsFailed == 1, 'given up')
accept('courier') run(400)
check(not running() and M.getSave().stats.jobsFailed == 2 and sent.note == 'Job failed: too late', 'the clock runs out')
accept('courier') M.onVehicleDestroyed(player) run(0.5)
check(not running() and sent.note == 'Job failed: the car is gone', 'the car is gone')

TRAFFIC = 'on'
speed = 0 go(3000, 2000) run(6) o = job('hot') go(o.x, o.y)
check(sent.prompt:find('Turn traffic off', 1, true) and not sent.can, 'no hot job with traffic on')
TRAFFIC = 'off' run(0.3) hold(1)
speed = 20 go(3000, (o.y + o.goal.y) / 2)
check(running() and calls.chases == 1, 'hot: the police are called half way')
run(5) check(calls.chases == 1, 'once') chase()
speed = 0 go(o.goal.x, o.goal.y)
check(running() and sent.prompt == 'Not while they can see you', 'they are watching: no delivery')
money = M.getSave().money POLICE.chase.unseen = 5 run(0.5)
check(not running() and M.getSave().money == money + o.pay, 'out of sight: ' .. sent.note)
policecommand_boxTest.stop('You got away!') run(0.5)

o = accept('getaway') go(o.goal.x, o.goal.y)
check(running() and running().stage == 'drive', 'getaway: they are getting in') run(3.2)
check(running().stage == 'run' and sent.job.dist == nil and sent.job.goal == 'Get away', 'they are in')
speed = 20 run(0.5) check(calls.chases == 2, 'and the police come') chase()
money = M.getSave().money run(2) policecommand_boxTest.stop('You got away!') run(0.5)
check(not running() and M.getSave().money > money + o.pay, sent.note)
o = accept('getaway') go(o.goal.x, o.goal.y) run(3.2) speed = 20 run(0.5) chase() POLICE.team = {caught = true} run(0.5)
check(not running() and sent.note:find('Busted', 1, true) and sent.note:find('Job failed', 1, true), sent.note)
POLICE.state, POLICE.team, POLICE.message = 'idle', {}, 'Busted.' run(0.5)

accept('courier')
cars[2].pos:set(cars[player].pos.x + 3, cars[player].pos.y, 0) player = player == 1 and 2 or 1 cars[player].pos:set(3000, 2000, 0) run(0.5)
check(running(), 'another car in the middle of a job: it goes on')
M.onClientEndMission()
local kept = files['settings/beamforspeed/save.json'].stats
check(not M.isOn() and not running() and #(M.getJobs()) == 0 and kept.jobsFailed == 5 and sent.on == false, 'another map: the job is gone, and it counts as failed: ' .. kept.jobsFailed)
M.start() run(0.3) check(not running() and not sent.job, 'started again: no job left over') M.stop()
ROADS, map.getMap, POLICE.chase.suspect = flatRoads, flatNodes, nil
do -- the mode is started before the game has read the roads of the map
  M.stop() ROADS = {graph = {}, positions = {}, radius = {}}
  M.start() run(1)
  local none = extra.again or 0
  ROADS = flatRoads
  M.onNavgraphReloaded() run(1)
  check(none == 0 and extra.again == 1, 'the roads come later: the traffic is started again')
  M.onNavgraphReloaded()
  check(extra.again == 1, 'and only once')
end
map.findClosestRoad = function(p) return 'a', 'b', math.abs(p.x) end
player = 2 cars[2].pos:set(-500, 0, 0)

money = files['settings/beamforspeed/save.json'].money
local escapes = files['settings/beamforspeed/save.json'].stats.escaped
M.start() run(0.3)
check(M.getSave().money == money and M.getSave().stats.escaped == escapes and M.getSave().car.model == 'etk800', 'started again: everything is still there')
M.stop()
do -- the tuning garage
  local T, open = {}, nil
  beamforspeed_tuning = {setup = function(o) T.o = o end, open = function(p) open = p end, close = function() open = nil T.closed = true end, isOpen = function() return open ~= nil end, update = function(dt) T.dt = dt end}
  M.start({file = 'settings/beamforspeed/save2.json'}) run(0.3)
  check(M.saveFile() == 'settings/beamforspeed/save2.json' and M.getSave().money == 1500, 'another save')
  say(0, hurt(0, 0, 0, 0, 0)) go(0, 900)
  check(sent.menu and #sent.menu.rows == 6 and sent.menu.pick == 6 and sent.can and sent.prompt == 'Hold {key} to tune the car', 'a whole car in a garage: ' .. tostring(sent.prompt))
  hold(1)
  check(open and open.kind == 'repair' and T.dt and not sent.menu and not sent.prompt, 'open: nothing else is offered')
  check(T.o.money() == 1500 and T.o.pay(400, 'Exhaust') and not T.o.pay(5000, 'Engine') and M.getSave().money == 1100, 'it is paid from the same purse')
  check(T.o.repair() == 0 and near(T.o.fuel(), full), 'a whole car: nothing to repair first')
  say(0, hurt(1, 1, 1, 1, 1)) run(0.3) check(T.o.repair() == garage.price('all', hurt(1, 1, 1, 1, 1)) and T.o.repair() > 0, 'a wreck is paid first: $' .. T.o.repair())
  say(0, hurt(0, 0, 0, 0, 0)) run(0.3) T.o.owned().covet = {hood_x = true}
  local saves = calls.saves run(65) check(calls.saves == saves, 'nothing is saved while unpaid parts are on the car')
  local before = full M.nitro(true) full = 1 M.carReloaded() M.lamps(player, {engine = 2}, {}, hurt(0, 1, 1, 0, 0)) run(0.2)
  check(near(full, before) and not sent.push and sent.alert.text ~= 'ENGINE DEAD', 'new parts: the fuel stays, no nitrous and no alarm in there')
  M.nitro(false) open = nil run(0.3)
  check(files['settings/beamforspeed/save2.json'].money == 1100 and sent.menu, 'closed: saved, and the garage is there again')
  check(files['settings/beamforspeed/save2.json'].tuning.covet.hood_x, 'bought once, yours for good') M.stop() M.start({file = 'settings/beamforspeed/save2.json'}) run(0.3) go(0, 900)
  check(T.o.owned().covet.hood_x, 'also after a restart')
  POLICE.state, POLICE.chase.suspect, POLICE.chase.heat, POLICE.chase.unseen = 'run', {id = player}, {level = 1}, 0
  say(0, hurt(0, 0, 0, 0, 0)) run(0.5)
  check(not sent.can and sent.prompt == 'Tuning: lose the police first', 'not in a chase')
  POLICE.state, POLICE.chase.suspect, POLICE.message = 'idle', nil, '' run(0.3)
  hold(1) M.stop() check(T.closed and not open, 'the mode ends: it closes')
  beamforspeed_tuning.open = function() error('broken') end
  M.start({file = '../evil.json'}) check(M.saveFile() == 'settings/beamforspeed/save.json', 'a strange file name is not taken')
  go(0, 900) hold(1) check(M.isOn() and sent.alert.text == 'THE TUNING GARAGE IS CLOSED' and #errors == 1, 'a broken one breaks nothing else') errors[1] = nil
  M.stop() beamforspeed_tuning = nil
  -- the real one: loaded as an extension, and it takes what main.lua gives it
  local was, name = extensions, nil
  TUNING = true extensions = setmetatable({load = function(n) name = n beamforspeed_tuning = assert(loadfile('policecommand/lua/ge/extensions/beamforspeed/tuning.lua'))() end}, {__index = was})
  check(M.start() and name == 'beamforspeed_tuning' and M.isOn() and #errors == 0, 'the real tuning garage loads: ' .. tostring(errors[1]))
  run(1) check(#errors == 0 and not beamforspeed_tuning.isOpen(), 'and waits: ' .. tostring(errors[1]))
  M.stop() check(#errors == 0, 'and closes') TUNING, extensions, beamforspeed_tuning = nil, was, nil
  NOFILE = 'core.dae'
  M.start() run(0.2) commands = {} M.exhausts(player, {12, 11})
  check(commands[1] and commands[1][2]:find('puffs(true)', 1, true) and #errors == 1, 'no shapes: the car makes its own flames') errors[1], NOFILE = nil, nil
  M.stop()
end
do -- freeplay, the rules, the phone and the mechanic
  local blocked = {}
  core_input_actionFilter = {createActionTemplate = function(g) return g end, setGroup = nop, addAction = function(_, name, yes) blocked[name] = yes or nil end}
  policecommand_boxTest.startOnPlayer = nil POLICE.state = 'idle'
  local saves, was = calls.saves, files['settings/beamforspeed/save.json']
  check(M.start({mode = 'freeplay', rules = 'realistic'}) and next(blocked) ~= nil, 'realistic: the keys for setting back are blocked')
  map.objects[player].damage = 20000 run(0.5)
  check(sent.free == true and sent.mode == 'freeplay' and sent.rules == 'realistic' and sent.unit == 'points' and sent.money == 0, 'the display knows it: 0 points')
  calls.repair = nil
  M.phone() run(0.1) check(sent.phone and sent.phone.rows[1].text == 'Call the mechanic' and sent.phone.rows[1].off == false and sent.phone.rows[1].note:find('^[%d,]+ pts'), 'the phone: the mechanic, for points')
  local black = 0
  M.action(true) run(0.8) M.action(false) check(sent.phone == nil, 'called: the phone goes away')
  for _ = 1, 60 do run(0.1) black = math.max(black, sent.fade or 0) end
  check(calls.repair == player and black >= 0.99 and sent.fade == 0, string.format('dark, at the garage and whole, light again (%.2f)', black))
  check(sent.money < 0 and sent.unit == 'points', 'it is paid although there was nothing: ' .. sent.money)
  M.earn(5000) run(0.1) local plus = sent.money check(plus > 0, 'what pays money in the career pays points: ' .. plus)
  check(M.pay(9000) and M.getSave().money == plus - 9000, 'nothing is refused for too few points') run(0.1)
  check(calls.saves == saves and files['settings/beamforspeed/save.json'] == was, 'freeplay writes no save')
  run(0.5) check(not (sent.prompt or ''):find('%$'), 'no dollars in freeplay')
  M.stop() check(next(blocked) == nil and calls.saves == saves, 'leaving: keys free, nothing saved')
  M.start({mode = 'freeplay'}) run(0.1) check(sent.money == 0, 'the next freeplay starts at 0 again') M.stop()
  check(M.start({mode = 'freeplay', rules = 'arcade'}) and next(blocked) == nil, 'arcade: nothing is blocked') M.stop()
  M.start() run(0.3) check(sent.free == false and sent.unit == nil and sent.money == math.floor(M.getSave().money), 'the normal mode has money again')
  local had = M.getSave().money map.objects[player].damage = 20000 run(0.5) M.phone() run(0.1) check(sent.phone.rows[1].note:find('%$%d+'), 'career: it costs: ' .. sent.phone.rows[1].note)
  M.action(true) run(0.8) M.action(false) run(6) check(M.getSave().money < had and M.getSave().money >= 0, 'and it is paid')
  M.stop() core_input_actionFilter = nil
end
do -- the tank of his car is in the save, although the game fills every car it makes
  M.start() run(0.3) full = 0.3 run(0.3) M.stop()
  full = 1 M.start() run(0.5)
  check(near(full, 0.3, 0.02) and near(sent.full, 0.3, 0.02), string.format('back from the save the tank is as full as before: %.2f', full))
  full = 0.6 run(0.5) check(near(full, 0.6, 0.001), 'and from then on it is left alone') M.stop()
end
PUMPS = {}
M.start() run(0.2)
local pumps = 0
for _, p in ipairs(M.getPlaces()) do if p.kind == 'fuel' then pumps = pumps + 1 end end
check(pumps >= 1, 'a map without gas stations gets its own: ' .. pumps)
CAREER = true run(0.5)
check(not M.isOn(), "the game's career starts: off by itself")
check(#errors == 0, 'no errors or warnings in the log on the way')

---------------------------------------------------------------------------------------------------
print('Inside the car')
do
  -- the nitrous device and the bottle are the real files of the game, only the engine around them is made up
  local VE = GAME .. '../vehicle/'
  rerequire = function(n) return assert(loadfile(VE .. n .. '.lua'))() end
  package.preload['energyStorage/n2oTank'] = function() return rerequire('energyStorage/n2oTank') end
  local stub = {isExisting = false, updateGFX = nop}
  local engine = {name = 'mainEngine', type = 'combustionEngine', maxPower = 200, maxTorque = 300, maxRPM = 7000, idleRPM = 800, outputTorqueState = 1, maxTorqueRating = 500, throttle = 0.4, idleAV = 80, outputAV1 = 400,
    revLimiterAV = 733, tempRevLimiterAV = 7330, maxAV = 733, spentEnergyNitrousOxide = 0, torqueCurve = {}, nitrousOxideInjection = stub, thermals = {exhaustEndNodes = {{start = 1, finish = 2}, {start = 3, finish = 4}}}}
  local list = {engine}
  local tank = {energyType = 'gasoline', energyCapacity = 60 * 32e6, storedEnergy = 30 * 32e6, currentLeakRate = 0}
  local kitBottle = {name = 'n2oTank', type = 'n2oTank', energyType = 'n2o', energyCapacity = 100, storedEnergy = 60, remainingRatio = 0.6}
  local storages = {a = tank, n2oTank = kitBottle}
  local flames, v3, played, voice = {}, {0, 20, 0}, {}, {}
  powertrain = {getDevicesByCategory = function() return list end, getDevice = function() return engine end, getDevices = function() return list end}
  energyStorage = {getStorages = function() return storages end, getStorage = function(n) return storages[n] end}
  electrics = {values = {steering_input = 0, ignitionLevel = 2, gearIndex = 3, brake = 0, clutch = 0, lights_state = 1, signal_left_input = 1, door_FL_coupler_notAttached = 1}, setIgnitionLevel = function(l) calls.key = l end}
  local dm = {}
  damageTracker = {getDamage = function(g, n) return dm[g .. n] or false end, setDamage = function(g, n, value) dm[g .. n] = value end}
  beamstate = {damage = 0, damageExt = 0, getPartDamageData = function() return {} end, deflateTire = nop}
  local contact = 10
  wheels = {wheels = {}}
  for i = 0, 3 do wheels.wheels[i] = setmetatable({name = ({'FL', 'FR', 'RL', 'RR'})[i + 1], wheelID = i}, {__index = function(_, k) return k == 'contactMaterialID1' and contact or nil end}) end
  v = {data = {refNodes = {[0] = {ref = 0}}, mainEngine = {}, nodes = {[2] = {pos = vec3(0, 2, 0)}, [4] = {pos = vec3(0.5, 2, 0)}, [7] = {pos = vec3(0, 0, 0)}, [8] = {pos = vec3(0, 1.8, 0)}}}}
  thrusters = {applyAccel = function() error('no thrusters any more') end}
  local playing, asked, puffs
  obj = {getVelocityXYZ = function() return v3[1], v3[2], v3[3] end, getDirectionVectorXYZ = function() return 0, 0.995, 0.1 end, getDirectionVectorUpXYZ = function() return 0, 0, 1 end, getId = function() return 9 end,
    addParticleByNodesRelative = function(_, a, b, speed, kind) assert(speed < 0) if puffs then puffs[#puffs + 1] = {a, b, speed, kind} return end flames[kind] = (flames[kind] or 0) + 1 end, inWater = function() return false end, cutSFX = nop,
    createSFXSource = function(_, file, how, name, node) assert(FS:fileExists(file), file) local id = file:match('([%w_]+)%.ogg') voice[id] = {how = how, node = node} return id end,
    setVolumePitchCT = function(_, id, volume, pitch) voice[id].volume, voice[id].pitch = volume, pitch end,
    setNodeMass = nop, playSFX = function(_, id) played[#played + 1] = id if id == 'nitro_loop' or id == 'nitro_body' then playing = playing or {} playing[id] = true end end,
    stopSFX = function(_, id) if playing then playing[id] = nil if not next(playing) then playing = false end end end,
    queueGameEngineLua = function(_, t)
      assert(loadstring(t), t)
      if t:find('.car(', 1, true) then calls.report = t elseif t:find('.lamps(', 1, true) then calls.lamps = t elseif t:find('.reset(', 1, true) then asked = true elseif t:find('.exhausts(', 1, true) then calls.exhausts = t elseif t:find('.burn(', 1, true) then calls.burn = t end
    end}
  local power = {power = true}
  policecommand_gadgets = {pullLeft = 0, state = function() return power end}
  local C = require('extensions/beamforspeed/car')
  local function frame() -- in the order of the game: extensions first, then the engine
    C.updateGFX(0.02)
    for _, e in ipairs(list) do
      e.nitrousOxideTorque, e.engineVolumeCoef, e.invBurnEfficiencyCoef = 0, 1, 3
      if e.nitrousOxideInjection then e.nitrousOxideInjection.updateGFX(0.02) end
    end
  end
  frame()
  check(not calls.report, 'before the start: nothing')
  C.start(28)
  check(engine.nitrousOxideInjection ~= stub and storages.beamforspeedBottle and calls.exhausts:find('(9,{2,1,4,3,})', 1, true), "a car without a kit gets the game's device and a bottle")
  for _ = 1, 5 do frame() end
  check(engine.nitrousOxideTorque == 0, 'nothing before the key')
  C.nitrous(true, 0.8)
  local first
  for i = 1, 20 do frame() first = first or i == 3 and engine.nitrousOxideTorque end
  local kw = engine.nitrousOxideTorque * engine.outputAV1 / 1000
  check(kw > 70 and kw < 100 and first < engine.nitrousOxideTorque and engine.nitrousOxideTorque <= 226, string.format('%.0f kW more from the engine (it has 147), %.0f Nm, and it builds up', kw, engine.nitrousOxideTorque))
  check(engine.invBurnEfficiencyCoef == 3 and engine.maxTorqueRating > 500 + engine.nitrousOxideTorque and near(storages.beamforspeedBottle.remainingRatio, 0.8), 'the engine may take that much, and the bottle is as full as the bar')
  check(not next(flames) and playing and calls.burn:find('burn(9,true,false)', 1, true) and played[1] == 'nitro_start', 'the game side is told to draw the flames, and it hisses')
  local roar = voice.nitro_loop
  local slow, low = roar.volume, roar.pitch
  check(roar.how == 'AudioDefaultLoop3D' and voice.nitro_start.how == 'AudioDefault3D' and (roar.node == 2 or roar.node == 4) and slow > 0.6, string.format('at the exhaust, volume %.2f, pitch %.2f', slow, low))
  v3[2] = 83 engine.outputAV1 = 700 frame()
  check(roar.volume > slow and roar.pitch > low + 0.1 and roar.volume <= 1, string.format('louder and higher at speed: %.2f, %.2f', roar.volume, roar.pitch)) v3[2], engine.outputAV1 = 20, 400
  C.puffs(true) for _ = 1, 20 do C.nitrous(true, 0.8) frame() end
  check((flames[64] or 0) > 20 and (flames[66] or 0) > 20, 'particles only when it can not draw them') C.puffs(false)
  local ends = engine.thermals.exhaustEndNodes
  engine.thermals.exhaustEndNodes = {{start = 1, finish = 8}, {start = 3, finish = 7}} for _ = 1, 15 do C.nitrous(true, 0.8) frame() end
  check(calls.exhausts:find('(9,{8,1,})', 1, true), 'a pipe that broke off under the car has no flame, one that lost its tip still has')
  engine.thermals.exhaustEndNodes = ends for _ = 1, 15 do C.nitrous(true, 0.8) frame() end
  engine.outputAV1 = 100 frame()
  check(near(engine.nitrousOxideTorque, 225), 'at low revs not more than the clutch can take')
  engine.outputAV1 = 730 frame()
  check(engine.nitrousOxideTorque < 15, 'at the limiter it is gone')
  engine.outputAV1 = 400 electrics.values.gearIndex = 0 frame()
  check(engine.nitrousOxideTorque == 0, 'in neutral: nothing')
  electrics.values.gearIndex = 3 electrics.values.brake = 1 frame()
  check(engine.nitrousOxideTorque == 0, 'on the brake: nothing')
  electrics.values.brake = 0 C.nitrous(true, 0.8) for _ = 1, 20 do frame() end
  power.power = false frame()
  check(engine.nitrousOxideTorque == 0, 'EMP: nothing')
  check(calls.burn:find('burn(9,false,false)', 1, true) and played[#played] ~= 'nitro_end', 'and it ends without a sound of its own')
  local before, down = roar.volume, true
  check(playing and before > 0, 'the roar is not cut off')
  for _ = 1, 7 do frame() down = down and roar.volume <= before before = roar.volume end
  check(down and not playing and roar.volume == 0 and voice.nitro_body.volume == 0, 'it fades under the end sound in 0.12 s, and then both loops are stopped')
  for _ = 1, 25 do frame() end
  check(engine.maxTorqueRating == 500, 'and its limit is as before')
  power.power = true policecommand_gadgets.pullLeft = 0.4 C.nitrous(true, 0.8) for _ = 1, 20 do frame() end
  check(engine.nitrousOxideTorque > 100, 'the grappler does not stop it: it tears the strap off') policecommand_gadgets.pullLeft = 0
  contact = -1 C.nitrous(true, 0.8) frame()
  check(engine.nitrousOxideTorque == 0, 'wheels off the ground: nothing')
  contact = 10 C.nitrous(true, 0) for _ = 1, 10 do frame() end
  C.nitrous(true, 0.5) for _ = 1, 20 do frame() end
  check(engine.nitrousOxideTorque > 100, 'an empty bottle that fills up again works again')
  do -- a gear change, a bump, the traction control: it goes on burning. Letting go is silent, an empty bottle is not
    local function count(what) local n = 0 for _, p in ipairs(played) do if p == what then n = n + 1 end end return n end
    local starts, ends2 = count('nitro_start'), count('nitro_end')
    local least = 1e9
    for i = 1, 90 do C.nitrous(true, 0.5)
      electrics.values.clutch = i % 30 < 6 and 1 or 0 engine.outputTorqueState = i % 7 == 0 and 0 or 1 electrics.values.tcsActive = i > 40 and i % 10 < 5 contact = i % 45 < 4 and -1 or 10
      frame() if i > 60 and i % 30 > 16 then least = math.min(least, engine.nitrousOxideTorque) end end
    check(count('nitro_start') == starts and count('nitro_end') == ends2, 'three gear changes, bumps and traction control: no new start and no end sound')
    check(least > 60, string.format('and with grip coming and going it eases off instead of cutting out: at least %.0f Nm', least))
    electrics.values.clutch, engine.outputTorqueState, electrics.values.tcsActive, contact = 0, 1, false, 10
    for _ = 1, 60 do C.nitrous(true, 0.5) frame() end C.nitrous(false, 0.5) for _ = 1, 10 do frame() end
    check(count('nitro_end') == ends2, 'letting go: silent')
    for _ = 1, 20 do C.nitrous(true, 0.3) frame() end C.nitrous(false, 0) for _ = 1, 10 do frame() end
    check(count('nitro_end') == ends2 + 1, 'the bottle is empty: the end sound')
    for _ = 1, 20 do C.nitrous(true, 0.8) frame() end C.onReset() for _ = 1, 3 do frame() end
    local loud = 0 for _, vo in pairs(voice) do loud = math.max(loud, vo.volume or 0) end
    check(count('nitro_end') == ends2 + 1 and loud == 0, 'a reset: silent, every sound of the car')
    for _ = 1, 80 do frame() end C.nitrous(true, 0.5) for _ = 1, 20 do frame() end
  end
  for _ = 1, 30 do frame() end
  check(engine.nitrousOxideTorque == 0, 'the game side goes quiet: it ends by itself')
  C.nitrous(false) frame()
  local at = tank.storedEnergy
  tank.storedEnergy = at - 1e5 frame()
  check(at - tank.storedEnergy > 2e5, string.format('the engine drinks %.1f times as much', (at - tank.storedEnergy) / 1e5))
  C.fill(0.25)
  local had = tank.storedEnergy
  roar.volume = 0.8
  C.onReset() tank.storedEnergy = tank.energyCapacity engine.nitrousOxideInjection.reset() playing, roar.volume, voice.nitro_body.volume = {nitro_loop = true, nitro_body = true}, 0.8, 0.8 frame() -- the game starts all loops again
  check(not playing and roar.volume == 0 and voice.nitro_body.volume == 0, 'after a reset the roar of the nitrous stays silent')
  check(near(tank.storedEnergy, had, 1), 'a reset does not fill the tank')
  C.nitrous(true, 1) for _ = 1, 20 do frame() end
  check(engine.nitrousOxideTorque > 100, 'and the nitrous still works after it')
  C.onReset() check(not playing and roar.volume == 0 and voice.nitro_body.volume == 0, 'a reset while it burns: silent at once, no fading')
  C.nitrous(true, 1) for _ = 1, 10 do frame() end C.onReset()
  local loud = '' for name, v in pairs(voice) do if v.volume > 0 and name:find('nitro') then loud = loud .. name .. ' ' end end
  check(loud == '', 'nor does a blow that has just begun: ' .. loud)
  for _ = 1, 60 do frame() end
  -- how it feels: a blow, it settles, it builds up
  local function burnt(s) local list = {} for i = 1, s * 50 do C.nitrous(true, 1) frame() list[i] = {engine.nitrousOxideTorque, roar.volume, voice.nitro_body.volume, roar.pitch, tonumber(calls.report:match('%(9,([%d.]+)')), hit = voice.nitro_hit.volume} end return list end
  local function rest(s) for _ = 1, s * 50 do C.nitrous(false) frame() end end
  engine.outputAV1 = 500 rest(3)
  local n = #played
  local b = burnt(5)
  check(played[n + 1] == 'nitro_start' and played[n + 2] == 'nitro_hit' and b[5].hit == 1, 'it begins with a blow')
  check(voice.nitro_hit.volume == 0 and voice.nitro_start.volume == 0, 'and once the blow is over it is put away: the game plays every loud voice again on a reset')
  check(b[6][2] > b[30][2] + 0.15 and b[250][2] > b[30][2] + 0.05 and b[250][3] > b[30][3] + 0.15 and b[250][4] > b[30][4] + 0.03, string.format('the roar: %.2f, settles at %.2f, grows to %.2f. The weight under it %.2f to %.2f, pitch %.2f to %.2f', b[6][2], b[30][2], b[250][2], b[30][3], b[250][3], b[30][4], b[250][4]))
  local most, sum = 0, 0 for i = 1, 250 do most, sum = math.max(most, b[i][1]), sum + b[i][1] end
  local calm = b[250][1]
  check(most > calm * 1.15 and most <= 226 and sum / 250 < calm * 1.03, string.format('the push: %.0f Nm at first, then %.0f Nm. Over 5 s that is %.1f %% more', most, calm, 100 * (sum / 250 / calm - 1)))
  -- tapping: the same time on the bottle must not push more
  rest(3) local taps, on = 0, 0 for _ = 1, 10 do for _, x in ipairs(burnt(0.3)) do taps, on = taps + x[1], on + 1 end rest(0.3) end
  check(taps / on < calm * 1.03, string.format('tapping gives %.0f %% of holding it', 100 * taps / on / calm))
  engine.outputAV1 = 400 rest(1) check(not playing, 'silent in between')
  -- the smoke screen
  v.data.nodes = {{cid = 1, pos = vec3(0.7, 2.2, 0.4)}, {cid = 2, pos = vec3(0, 2.3, 0.4)}, {cid = 3, pos = vec3(-0.7, 2.2, 0.4)}, {cid = 4, pos = vec3(0, -2, 0.4)}}
  puffs = {} C.smoke(2.4, 7301) for _ = 1, 150 do C.nitrous(false) frame() end
  local sides = {} for _, p in ipairs(puffs) do sides[p[1]] = true check(p[2] == 4 and p[4] == 7301 and p[3] < -18, 'thrown back as fast as the car drives') end
  check(#puffs > 100 and #puffs < 300 and sides[1] and sides[2] and sides[3], #puffs .. ' puffs of our own smoke across the whole back')
  puffs = {} C.smoke(2.4, 0) for _ = 1, 150 do C.nitrous(false) frame() end
  check(#puffs > 300 and #puffs < 900, #puffs .. " of the game's when ours is not there")
  C.smoke(2) C.stop() C.start(28) puffs = {} for _ = 1, 10 do frame() end check(#puffs == 0, 'the smoke ends with the mode') puffs = nil
  C.wake() check(calls.key == 3, 'fuel again: the starter turns')
  check(calls.lamps:find('lights=1', 1, true) and calls.lamps:find('left=true,right=false,door=true', 1, true) and calls.lamps:find('flat=0,gone=0,wheels=4', 1, true), 'the lamps are reported')
  C.stop()
  check(engine.nitrousOxideInjection == stub and engine.maxTorqueRating == 500 and not storages.beamforspeedBottle and electrics.values.nitrousOxideOverride == 0 and not playing, 'stop leaves the engine as it was')

  -- a car with a kit
  local kit = rerequire('powertrain/nitrousOxideInjection')
  v.data.mainEngine.nitrousOxideInjection, v.data.n2o = 'n2o', {addedPower = 50, cutInRPM = 3500}
  engine.nitrousOxideInjection, engine.energyStorage = kit, {'a', 'n2oTank'}
  kit.init(engine, v.data.n2o) kit.registerStorage('n2oTank')
  C.start(28) C.nitrous(true, 0.5) for _ = 1, 20 do frame() end
  check(engine.nitrousOxideInjection == kit and kit.isActive and not storages.beamforspeedBottle and kitBottle.storedEnergy == 50 and engine.nitrousOxideTorque > 170, 'a car with a kit: its own device and bottle, as strong as in the others')
  C.nitrous(false) electrics.values.nitrousOxideArm, engine.throttle = 1, 1 frame() frame()
  check(engine.nitrousOxideTorque == 0, 'its own switch gives nothing for free')
  C.stop() electrics.values.nitrousOxideArm = 1 frame() frame()
  check(kitBottle.storedEnergy == 60 and near(engine.nitrousOxideTorque, 50000 / (math.floor(400 * 9.5493) * 0.104719755), 1), 'afterwards the kit is as it was')

  -- an electric car
  list[1] = {name = 'mainMotor', type = 'electricMotor', maxPower = 200, outputTorqueState = 1}
  flames = {}
  C.start(28) C.nitrous(true, 1) for _ = 1, 10 do frame() end
  check(near(list[1].outputTorqueState, 1.45) and not next(flames) and playing, 'electric: more torque, no flames')
  C.nitrous(false) for _ = 1, 8 do frame() end
  check(near(list[1].outputTorqueState, 1) and not playing, 'and back')
  C.stop()

  -----------------------------------------------------------------------------------------------
  print('Repairs, on a very small car')
  -- 4 wheels with a hub and two tyre nodes each, an engine and a body. The counters are local values like in the game
  local parts, burst = {}, {}
  local nodes, beams = {}, {}
  local place, start, length, broken, bent, moved, spring, friction, pressure, committed = {}, {}, {}, {}, {}, 0, {}, {}, {}, 0
  local function node(x, y, z, path, wheel) local id = #nodes + (nodes[0] and 1 or 0) nodes[id] = {cid = id, partPath = path, wheelID = wheel, frictionCoef = 1} start[id] = {x, y, z} return id end
  local function beam(a, b, path, wheel) local id = #beams + (beams[0] and 1 or 0) beams[id] = {cid = id, id1 = a, id2 = b, partPath = path, wheelID = wheel, beamSpring = 1000, beamDamp = 10, pressure = 300000} return id end
  local BODY, DRIVE, ENGINE = '/car/car_body', '/car/car_suspension_F', '/car/car_engine'
  local ref, back, left, up = node(0, 0, 0, BODY), node(0, 1, 0, BODY), node(1, 0, 0, BODY), node(0, 0, 1, BODY)
  local dent = node(0, -2, 0.5, BODY)
  local dentBeam, block = beam(ref, dent, BODY), node(0, -1.5, 0.4, ENGINE)
  beam(block, ref, ENGINE) beam(block, dent, ENGINE)
  v = {data = {nodes = nodes, beams = beams, wheels = {}, pressureGroups = {}, refNodes = {[0] = {ref = ref, back = back, left = left, up = up}}}}
  wheels = {wheels = {}}
  local arms = {}
  for i = 0, 3 do
    local x, y = i % 2 == 0 and 0.8 or -0.8, i < 2 and -1.4 or 1.4
    local hub, hub2 = node(x, y, 0, DRIVE), node(x * 1.2, y, 0, DRIVE)
    local t1, t2 = node(x, y, 0.3, nil, i), node(x, y, -0.3, nil, i)
    arms[i] = beam(ref, hub, DRIVE)
    beam(hub, hub2, DRIVE)
    local axle = beam(hub, t1, nil, i)
    v.data.pressureGroups['g' .. i] = 10 + i
    v.data.wheels[i] = {node1 = hub, node2 = hub2, treadNodes = {t1, t2}, treadBeams = {beam(t1, t2, nil, i)}, pressuredBeams = {beam(hub, t2, nil, i)}, pressureGroup = 'g' .. i, axle = axle}
    wheels.wheels[i] = {name = ({'FL', 'FR', 'RL', 'RR'})[i + 1], wheelID = i, startingPressure = 300000, brakeCoreTemperature = 20}
  end
  local function fresh()
    for id, p in pairs(start) do place[id] = vec3(p[1] + 100, p[2] + 50, p[3]) end
    for id, b in pairs(beams) do length[id], broken[id], bent[id] = place[b.id1]:distance(place[b.id2]) * 0.99, false, 0 end
    for i, w in pairs(wheels.wheels) do w.isBroken, w.isTireDeflated, w.isPunctured, w.isBrakeMolten, burst[i] = false, false, false, false, nil end
    for _, d in pairs(powertrain.getDevices()) do d.isBroken, d.isDisabled = false, false end
    for k in pairs(dm) do dm[k] = nil end
    for _, p in ipairs({BODY, DRIVE, ENGINE}) do parts[p] = {beamsBroken = 0, beamsDeformed = 0, beamCount = 10} end
    beamstate.damage, beamstate.damageExt, moved, committed = 0, 0, 0, 0
  end
  local partDamageData, wheelBrokenBeams = parts, burst
  beamstate = {getPartDamageData = function() local out = {} for path, p in pairs(partDamageData) do if p.beamsBroken + p.beamsDeformed > 0 then out[path] = {damage = math.min(1, p.beamsBroken + p.beamsDeformed / 7.5)} end end return out end,
    deflateTire = function(i) wheelBrokenBeams[i] = 2 wheels.wheels[i].isTireDeflated = true beamstate.damageExt = beamstate.damageExt + 1000 beamstate.damage = beamstate.damage + 1000 pressure[10 + i] = 102000 end,
    onBeamDeformed = function(id, how) bent[id] = how local p = parts[beams[id].partPath] if p then p.beamsDeformed = p.beamsDeformed + 1 end end,
    addDamage = function(x) beamstate.damageExt = beamstate.damageExt + x beamstate.damage = beamstate.damage + x end, deformGroupDamage = {hood = {eventCount = 5, damage = 1}}}
  energyStorage.getStorages = function() return {a = tank} end
  local deviceJbeamData = {mainEngine = {some = 1}, shaftFL = {some = 2}, gearbox = {some = 3}}
  local function device(name, kind, more)
    local d = {name = name, type = kind, energyStorage = name == 'mainEngine' and {'a'} or nil, deformGroups = {{groupType = 'main', groupNames = {'hood'}}}, deformGroupDamages = {main = 1}, deformGroupLastDamages = {main = 1}, outputTorqueState = 1,
      reset = function(d, data) assert(data == deviceJbeamData[name]) d.isBroken, d.isDisabled, d.outputTorqueState, d.renewed = false, false, 1, true end, registerStorage = function(d, n) d.stored = n end}
    for k, x in pairs(more or {}) do d[k] = x end
    return d
  end
  local motor = device('mainEngine', 'combustionEngine', {maxPower = 200, disable = function(d) d.isDisabled, d.outputTorqueState = true, 0 end, scaleOutputTorque = function(d, x) d.outputTorqueState = d.outputTorqueState * x end,
    getPartCondition = function(d, sub) if sub == 'turbocharger' then error('none') end return d.sick and 0.4 or 1, {sick = d.sick, sub = sub} end, setPartCondition = function(d, sub, km, how) if not sub then d.sick = how.sick end end})
  local shaft, box = device('shaftFL', 'shaft'), device('gearbox', 'automaticGearbox')
  list = {motor}
  powertrain = {getDevicesByCategory = function() return list end, getDevices = function() return {mainEngine = motor, shaftFL = shaft, gearbox = box} end, getDevice = function(n) return ({mainEngine = motor, shaftFL = shaft, gearbox = box})[n] end,
    reset = function() return deviceJbeamData end, calculateTreeInertia = nop, breakDevice = function(d) d.isBroken = true end}
  obj.getNodePosition = function(_, id) return vec3(place[id]) end
  obj.setNodePosition = function(_, id, p) place[id] = vec3(p) moved = moved + 1 end
  obj.getBeamRestLength = function(_, id) return length[id] end
  obj.setBeamLength = function(_, id, l) assert(l > 0) length[id] = l end
  obj.beamIsBroken = function(_, id) return broken[id] end
  obj.breakBeam = function(_, id) broken[id] = true end
  obj.getBeamDeformation = function(_, id) return bent[id] end
  obj.commitLoad = function() committed = committed + 1 end
  obj.setGroupPressure = function(_, g, p) pressure[g] = p end
  obj.setNodeFrictionSlidingCoefs = function(_, id, a, b) friction[id] = {a, b} end
  obj.setBeamSpringDamp = function(_, id, a, b, c, d) assert(a and b and c and d) spring[id] = a end
  obj.setBeamPressureRel = function(_, id, a, b, c, d) assert(a and b and c and d) spring[id] = a end
  obj.getEnvTemperature = function() return 293 end
  electrics.values.ignitionLevel = 2
  local D = require('extensions/beamforspeed/mend')
  local function wreck() -- a dent, a bent and torn suspension at the front left, a sick engine, a flat tyre at the rear right
    fresh()
    place[dent] = place[dent] + vec3(0.1, 0.5, 0) length[dentBeam] = 1.4 beamstate.onBeamDeformed(dentBeam, 0.3)
    local hub = v.data.wheels[0].node1 place[hub] = place[hub] + vec3(0.2, 0.3, 0)
    broken[arms[0]] = true parts[DRIVE].beamsBroken = 3
    motor.sick, motor.isDisabled, motor.outputTorqueState = true, true, 0 dm.engineengineDisabled = true shaft.isBroken = true
    beamstate.deflateTire(3) beamstate.damage = 20000
    return D.measure()
  end
  local s = wreck()
  check(s.flat == 1 and s.gone == 0 and s.engine == 1 and s.drive > 0.4 and s.drive < 0.7 and near(s.body, (19000 / 45000) ^ 0.7), string.format('measured: 1 flat, engine %.2f, drive %.2f, body %.2f', s.engine, s.drive, s.body))
  check(D.fix('tyres') and moved == 0 and not wheels.wheels[3].isTireDeflated and pressure[13] == 300000 and spring[v.data.wheels[3].treadBeams[1]] == 1000 and friction[v.data.wheels[3].treadNodes[1]][1] == 1 and burst[3] == nil, 'tyres: air, grip and springs are back without a reset, and it can burst again')
  s = D.measure()
  check(s.flat == 0 and s.engine == 1 and s.drive > 0.4 and s.body > 0.4, 'the rest is as bad as before')
  check(D.fix('engine') and moved == 0 and motor.renewed and motor.stored == 'a' and beamstate.deformGroupDamage.hood.damage == 0, 'engine: renewed in place, with its fuel')
  s = D.measure() check(s.engine == 0 and s.drive > 0.4 and s.body > 0.4, 'and only the engine')
  local function through(kind) -- a repair by way of a reset
    wreck()
    local dented = vec3(place[dent])
    check(D.fix(kind) == false, kind .. ': needs the reset')
    motor.sick = nil fresh()
    check(D.after() and committed == 1 and #errors == 0, 'the rest is put back ' .. (errors[1] or ''))
    return D.measure(), dented
  end
  local dented
  s, dented = through('drive')
  local hub = v.data.wheels[0].node1
  check(s.drive == 0 and s.engine == 1 and s.flat == 1 and near(s.body, (19000 / 45000) ^ 0.7, 1e-3), string.format('after the drive: engine %.2f, 1 flat, body %.2f as before', s.engine, s.body))
  check(place[dent]:distance(dented) < 1e-4 and length[dentBeam] == 1.4 and near(place[hub].x, start[hub][1] + 100, 1e-4) and not broken[arms[0]] and motor.sick and motor.isDisabled, 'the dent is there, the suspension is straight')
  s = through('body')
  check(s.body == 0 and s.engine == 1 and s.flat == 1 and s.drive > 0.3 and near(place[dent].y, start[dent][2] + 50, 1e-4) and near(place[hub].y, start[hub][2] + 50.3, 1e-4) and broken[arms[0]] and shaft.isBroken and not broken[dentBeam], 'after the body: it is smooth, the suspension is still torn')
  wreck() wheels.wheels[1].isBroken = true broken[v.data.wheels[1].axle] = true
  s = D.measure() check(s.gone == 1 and D.fix('tyres') == false, 'a wheel that came off needs the reset')
  motor.sick = nil fresh() D.after() s = D.measure()
  check(s.gone == 0 and s.flat == 0 and not broken[v.data.wheels[1].axle] and s.engine == 1 and broken[arms[0]], 'the wheel is back, the rest is still broken')
  wreck() D.fix('body') D.forget() check(not D.after(), 'a reset that never came leaves nothing behind')
  fresh() box.isBroken = true check(D.fix('drive') == false, 'a broken gearbox: by way of the reset') box.isBroken = false
  fresh() wheels.wheels[0].isBrakeMolten = true shaft.isBroken = true
  check(D.fix('drive') and not wheels.wheels[0].isBrakeMolten and not shaft.isBroken, 'brakes and a shaft: in place')
end

print(string.format('%d ok, %d failed', good, bad))
for _, e in ipairs(errors) do print('  log: ' .. e) end
if bad > 0 then error('failed', 0) end
