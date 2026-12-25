-- Statistics of a chase: counted per vehicle, only what happened in this chase, ready for the result page, and the lifetime records.
-- Run: python dev_tests/run_lua.py dev_tests/chasestats_test.lua [show]
package.path = 'policecommand/lua/ge/extensions/beamforspeed/lib/?.lua;' .. package.path
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local stats, law, rewards = require('chasestats'), require('law'), require('rewards')
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local function world() return {me = {id = 1, x = 0, y = 0, z = 0, dx = 1, dy = 0, vx = 0, vy = 0, vz = 0, speed = 0, damage = 0}, cars = {}, cops = {}, chase = {on = true, heat = 3, unseen = 0}} end
local function drive(s, W, v, time, each, dt)
  dt = dt or 1 / 60
  local t = 0
  while t < time - 1e-9 do
    t = t + dt
    W.me.speed = v
    if each then each(W, t) end
    W.me.x = W.me.x + W.me.speed * dt
    stats.update(s, W, dt)
  end
end
local function near(a, b, by) return math.abs(a - b) <= by end
local function row(r, name) for _, g in ipairs(r.groups) do for _, x in ipairs(g.rows) do if x.name == name then return x end end end end

print('Driving')
do
  for _, dt in ipairs({1 / 60, 0.1}) do
    local s, W = stats.new(), world()
    drive(s, W, 40, 100, function(W, t) if t > 50 then W.chase.heat = 6 end end, dt)
    check(near(s.time, 100, 0.2) and near(s.distance, 4000, 10) and near(s.top, 40, 0.01) and s.heat == 6, string.format('100 s at 40 m/s with %d frames per second: %.0f s, %.0f m, heat %d', 1 / dt + 0.5, s.time, s.distance, s.heat))
  end
  local s, W = stats.new(), world()
  drive(s, W, 20, 20, function(W, t) if math.abs(t - 10) < 0.009 then W.me.x = W.me.x + 5000 W.me.speed = 900 end end)
  check(near(s.distance, 400, 25) and s.top < 21, string.format('a teleport in the middle: %.0f m, top %.0f m/s', s.distance, s.top))
  local d = s.distance
  for _ = 1, 100 do stats.update(s, W, 0) end
  W.chase.on = false drive(s, W, 20, 5) check(s.distance == d and near(s.time, 20, 0.1), 'paused, and after the chase: nothing is added')
end

print('Damage')
do
  local f = stats.dollars
  print(string.format('        civil: 300 = $%.0f, 2,000 = $%.0f, 6,000 = $%.0f, 12,000 = $%.0f; police: 300 = $%.0f, 6,000 = $%.0f, 12,000 = $%.0f', f('civil', 300), f('civil', 2000), f('civil', 6000), f('civil', 12000), f('cop', 300), f('cop', 6000), f('cop', 12000)))
  check(f('civil', 300) < 1000 and f('civil', 300) > 300 and f('civil', 90000) == stats.PRICE.civil and f('cop', 5000) > 2 * f('civil', 5000), 'a scratch is some hundred dollars, a wreck the price of the car, police cars cost more')
  check(f('civil', nil) == 0 and f('civil', -5) == 0 and f('new', 100) > 0, 'junk is worth nothing')
  local s, W = stats.new(), world()
  W.cops[1] = {id = 5, x = 9, y = 0, damage = 7000, speed = 0}
  W.cars[1] = {id = 6, key = 'a', x = 9, y = 0, damage = 900, speed = 0, kind = 'civil'}
  drive(s, W, 20, 2)
  local p, t = stats.damage(s) check(p == 0 and t == 0, 'damage from before the chase does not count')
  drive(s, W, 20, 2, function(W, t) W.cops[1].damage = 7000 + t * 1500 end)
  p = stats.damage(s) check(near(p, f('cop', 3000), 30), 'what is new does: $' .. p)
  stats.hit(s, {kind = 'cop', id = 5, damage = 3000})
  check(stats.damage(s) == p, 'told twice, counted once')
  drive(s, W, 20, 1, function(W) W.cars[1].damage = 0 end)
  drive(s, W, 20, 1, function(W) W.cars[1].damage = 500 end)
  p, t = stats.damage(s) check(near(t, f('civil', 500), 10), 'repaired and hit: only the new part, $' .. t)
  for _ = 1, 3 do stats.hit(s, {kind = 'civil', id = 8, damage = 100}) end
  stats.offence(s, {kind = 'hitcar', id = 8, fine = 150})
  check(s.civilCount == 1, 'one driver hit three times is one driver')
  stats.hit(s, {kind = 'thing', damage = 900000}) stats.hit(s, {kind = 'thing', damage = 500})
  local _, _, things = stats.damage(s) check(things == 4300, 'a lamp and a fence: $' .. things)
end

print('Police cars')
do
  local s, W = stats.new(), world()
  for i = 1, 4 do W.cops[i] = {id = i, x = 0, y = 0, speed = 0, out = i == 4} end
  drive(s, W, 20, 3) check(s.copCount == 3 and s.copsMost == 3 and s.disabled == 0, 'three chase us, the fourth was a wreck before')
  drive(s, W, 20, 3, function(W, t) W.cops[1].out = true W.cops[2].out = t > 1 end) check(s.disabled == 2, 'two are out')
  stats.event(s, 'disabled', 1) stats.event(s, 'disabled', 3) stats.event(s, 'disabled', 3)
  drive(s, W, 20, 1) W.cops[3].out = true drive(s, W, 20, 1)
  check(s.disabled == 3, 'told by event and by the list: still ' .. s.disabled)
  drive(s, W, 20, 1, function(W) W.cops[1].out = false end) drive(s, W, 20, 1, function(W) W.cops[1].out = true end)
  check(s.disabled == 4, 'a new car with the same number may be disabled again')
  W.cops[5] = {id = 9, x = 0, y = 0, speed = 0, patrol = true} drive(s, W, 20, 1) check(s.copCount == 3, 'a patrol that is not in the chase does not count')
end

print('Laws')
do
  local s = stats.new()
  stats.offence(s, {kind = 'speeding', fine = 60}) stats.offence(s, {kind = 'speeding', fine = 130, same = true}) stats.offence(s, {kind = 'speeding', fine = 130, same = true})
  check(s.lawCount == 1 and s.fines == 130, 'one offence that got worse: 1, $130')
  stats.offence(s, {kind = 'speeding', fine = 260}) stats.offence(s, {kind = 'redlight', fine = 120}) stats.offence(s, {kind = 'brand new', fine = 100})
  check(s.lawCount == 4 and s.fines == 610 and s.laws.speeding == 2, 'then ' .. s.lawCount .. ' in all, $' .. s.fines)
  check(pcall(stats.result, s, 'escaped'), 'an unknown kind does not hurt the page')
end

local function chase(scale) -- a whole chase, with the other two libraries
  local s, W, l, r = stats.new(), world(), law.new(function() return 0.5 end), rewards.new()
  W.road = {on = true, limit = 13.9, against = false}
  for i = 1, 5 do W.cops[i] = {id = 50 + i, x = 0, y = 0, z = 0, dx = 1, dy = 0, speed = 30, siren = true, damage = 0} end
  local dt, t = 1 / 30, 0
  while t < 200 * scale do
    t = t + dt
    W.me.speed = 35 + 25 * math.sin(t / 9)
    W.me.vx, W.me.x = W.me.speed, W.me.x + W.me.speed * dt
    W.chase.heat = math.min(10, 3 + math.floor(t / 50))
    W.road.red, W.road.against = t % 21 < 0.2, t % 50 > 40
    W.me.dy, W.me.dx = (t % 30 > 27) and 0.6 or 0, (t % 30 > 27) and 0.8 or 1
    W.me.air = t % 60 > 58.7
    W.me.vz = W.me.air and 6.4 - 9.81 * (t % 60 - 58.7) or 0
    for i = 1, 5 do W.cops[i].x, W.cops[i].y = W.me.x - 10 * i, 3 W.cops[i].damage = math.max(0, t - 30 * i) * 60 * scale W.cops[i].out = W.cops[i].damage > 6000 end
    stats.update(s, W, dt)
    for _, o in ipairs(law.update(l, W, dt)) do stats.offence(s, o) end
    for _, e in ipairs(rewards.update(r, W, dt)) do stats.reward(s, e) end
  end
  stats.event(s, 'roadblock') stats.event(s, 'spikes') stats.event(s, 'power') stats.hit(s, {kind = 'civil', id = 7, damage = 2500})
  return s
end

print('The result page')
do
  local s = chase(1)
  local r = stats.result(s, 'escaped', {money = 1300})
  check(r.title == 'YOU GOT AWAY' and r.how == 'escaped' and r.money == 1300 and #r.best == 3 and #r.rows >= 6 and #r.rows <= 8 and #r.groups == 5, 'title, ' .. #r.rows .. ' rows, ' .. #r.best .. ' best, ' .. #r.groups .. ' groups')
  for _, g in ipairs(r.groups) do
    local t = {} for _, x in ipairs(g.rows) do t[#t + 1] = x.name .. ' ' .. x.value .. (x.note and ' (' .. x.note .. ')' or '') end
    print('        ' .. g.name .. ': ' .. table.concat(t, ', '))
  end
  local t = {} for _, x in ipairs(r.best) do t[#t + 1] = x.name .. ' ' .. x.value end print('        best: ' .. table.concat(t, ', '))
  local text = true
  for _, x in ipairs(r.rows) do if type(x.name) ~= 'string' or type(x.value) ~= 'string' or #x.name > 22 or #x.value > 14 then text = false end end
  check(text, 'short names and finished values')
  check(row(r, 'Time').value == '3:20' and row(r, 'Drivers hit').value == '1' and row(r, 'Roadblocks passed').value == '1', 'the numbers are the right ones')
  local e = stats.result(stats.new(), 'busted') check(#e.rows == 0 and #e.groups == 0 and e.title == 'BUSTED', 'nothing happened: an empty page, no error')
  local m = stats.new({mph = true}) local W = world() drive(m, W, 44.704, 60) check(row(stats.result(m, 'fined'), 'Top speed').value == '100 mph', 'in mph')
end

print('A lifetime')
do
  local first, second, third = chase(1), chase(1.5), chase(0.5)
  local save, names = stats.total(nil, first, 'escaped')
  check(save.chases == 1 and save.escaped == 1 and #names == 0, 'the first chase: nothing to beat yet')
  local before = stats.result(second, 'escaped', {save = save})
  local marked = 0 for _, x in ipairs(before.rows) do if x.note == 'New record' then marked = marked + 1 end end
  save, names = stats.total(save, second, 'escaped')
  check(marked > 0 and #names >= marked, 'a longer one: ' .. table.concat(names, ', '))
  local after = stats.result(second, 'escaped', {save = save})
  check(#after.rows == #before.rows and after.rows[1].note == before.rows[1].note, 'the page is the same before and after saving')
  local n = save.chases stats.total(save, second, 'escaped') check(save.chases == n, 'the same chase twice is added once')
  local _, none = stats.total(save, third, 'busted') check(#none == 0 and save.busted == 1 and save.chases == 3, 'a short one breaks nothing')
  check(near(save.sum.time, 200 + 300 + 100, 1), string.format('sums: %.0f s in all', save.sum.time))
  local plain = true
  local function look(t) for k, v in pairs(t) do if type(k) ~= 'string' or (type(v) ~= 'table' and type(v) ~= 'number') or v ~= v then plain = false end if type(v) == 'table' then look(v) end end end
  look(save) check(plain, 'only names and numbers in it: can be saved as JSON')
  local junk = stats.total({chases = 'x', best = {time = 0 / 0, top = 'fast'}, sum = 7, laws = {speeding = -3}}, chase(0.3), 'busted')
  check(junk.chases == 1 and junk.best.top > 10 and junk.sum.time > 10 and junk.laws.speeding >= 1, 'a damaged save is mended')
end

print('Garbage')
do
  local s, W = stats.new(), world()
  for i = 1, 60 do W.cars[i] = {id = i < 12 and i or nil, key = i, damage = 0, kind = 'civil', x = 0, y = 0} end
  for i = 1, 8 do W.cops[i] = {id = 100 + i, damage = 0, x = 0, y = 0} end
  drive(s, W, 20, 1)
  collectgarbage() collectgarbage('stop')
  local before = collectgarbage('count')
  for _ = 1, 10000 do W.me.x = W.me.x + 0.32 stats.update(s, W, 0.016) end
  local kb = collectgarbage('count') - before
  collectgarbage('restart')
  check(kb < 50, string.format('10,000 frames make %.1f KB of garbage', kb))
end

print(string.format('%d ok, %d failed', good, bad))
if bad > 0 then error('failed') end
