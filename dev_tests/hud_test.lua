-- Tests lib/hudFeed.lua: what the display of the chase gets to see.
-- Run: python dev_tests/run_lua.py dev_tests/hud_test.lua
local realRequire = require
package.path = '?.lua;' .. package.path
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local hudFeed = require('/lua/ge/extensions/policecommand/lib/hudFeed')
local heats = require('/lua/ge/extensions/policecommand/lib/heat')
local failed, count = 0, 0
local function check(ok, text) count = count + 1 if not ok then failed = failed + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end

local function suspect(o)
  local s = {id = 1, x = 0, y = 0, z = 0, dx = 0, dy = 1, vx = 0, vy = 30, speed = 30, length = 4.8, width = 2}
  for k, v in pairs(o or {}) do s[k] = v end
  return s
end
local function unit(id, x, y, o)
  local u = {id = id, name = 'Alpha ' .. id, seat = id, x = x, y = y, z = 0, dx = 0, dy = 1, speed = 30, length = 4.8, width = 2, power = {heavy = 0.4}}
  for k, v in pairs(o or {}) do u[k] = v end
  return u
end
local function input(o)
  local i = {now = 20, real = 20, suspect = suspect(), units = {}, fled = true, heat = heats.new(5), levels = heats.LEVELS, names = heats.NAMES, unseen = 0, arrest = 0}
  for k, v in pairs(o or {}) do i[k] = v end
  return i
end
-- every value has to be something the page can read: no nan, no inf, no functions, no loops
local function clean(v, depth)
  if type(v) == 'number' then return v == v and math.abs(v) < 1e9 end
  if type(v) == 'table' then
    if depth > 5 then return false end
    for k, x in pairs(v) do if type(k) ~= 'string' and type(k) ~= 'number' or not clean(x, depth + 1) then return false end end
    return true
  end
  return type(v) == 'string' or type(v) == 'boolean' or v == nil
end

print('Nothing there')
local f = hudFeed.new()
check(f:build({}) == nil, 'no suspect, no message')
check(clean(f:build({suspect = {x = 1, y = 2}}), 0), 'only a place is enough')
local bad = f:build({suspect = suspect({vx = 0 / 0, speed = 1 / 0}), units = {unit(1, 0 / 0, -10), {id = 2}}, heat = {}, gadgets = {}, sites = {{}}, strips = {{}}, damage = 0 / 0})
check(clean(bad, 0), 'broken numbers and empty tables do not get through')

print('Status')
local function status(o) return hudFeed.status(input(o)) end
check(status() == 'pursuit', 'seen: pursuit')
check(status({fled = false}) == 'pullover', 'not running yet: pull over')
check(status({unseen = 4, trail = 8}) == 'losing', 'out of sight: losing them')
check(status({unseen = 20, lost = true, lostFor = 5, giveUp = 60}) == 'searching', 'trail gone: searching')
check(status({unseen = 60, lost = true, lostFor = 45, giveUp = 60}) == 'cooldown', 'nearly away: cooldown')
check(status({unseen = 20, tip = 3}) == 'spotted', 'somebody phoned: spotted')
check(status({arrest = 0.4}) == 'busting', 'stands still: the arrest meter fills')
check(status({arrest = 1, caught = true}) == 'busted', 'caught: busted')
local d = f:build(input({unseen = 20, lost = true, lostFor = 15, giveUp = 60}))
check(d.esc == 0.25 and d.escIn == 45, 'a quarter of the escape is done, 45 s left')
local function away(o) o = f:build(input(o)) return o.esc, o.escIn end
local e, left = away({unseen = 1, trail = 10, giveUp = 40})
check(e == 0, 'out of sight for a moment only: no bar yet')
e, left = away({unseen = 5, trail = 10, giveUp = 40})
check(e == 0.1 and left == 45, 'the bar moves as soon as they lose sight, while they still have the trail')
e = away({unseen = 12, lost = true, lostFor = 2, trail = 10, giveUp = 40})
check(e == 0.24, 'and goes on from there in the search')
e, left = away({unseen = 5, trail = 10, giveUp = 40, dropAt = 20})
check(e == 0.25 and left == 15, 'they will give it up after 20 s: the bar counts to that')
e, left = away({unseen = 19.9, lost = true, lostFor = 9.9, trail = 10, giveUp = 40, dropAt = 20})
check(e > 0.99 and left <= 1, 'and is full when they do')
d = f:build(input())
check(d.esc == 0 and d.escIn == nil, 'seen again: the bar is empty')

print('Heat')
for level = 1, 10 do
  local h = heats.new(level)
  d = f:build(input({heat = h}))
  if d.heat.l ~= level or d.heat.p < 0 or d.heat.p > 1 or d.heat.n ~= heats.NAMES[level] then check(false, 'level ' .. level) end
end
check(d.heat.l == 10 and d.heat.n == 'Everything we have', 'all ten levels with their name')
check(f:build(input({heat = {level = 1, points = 5}})).heat.p == 0.5, 'half way to level 2')
local h = heats.new(5)
heats.add(h, 6, 'ran into Alpha 2')
d = f:build(input({heat = h}))
local id = d.news[1] and d.news[1].id
check(d.news[1] and d.news[1].why == 'ran into Alpha 2' and d.news[1].p == 6, 'what pushed it up')
heats.add(h, 3, 'ran into Alpha 2')
d = f:build(input({heat = h}))
check(#d.news == 1 and d.news[1].p == 9 and d.news[1].id == id, 'more of the same keeps its line')
h.time = h.time + 10
check(#f:build(input({heat = h})).news == 0, 'gone after a while')

print('Dangers')
local function threat(units, gadgets, o) o = o or {} o.units, o.gadgets = units, gadgets return hudFeed.new():build(input(o)).threat end
check(threat({unit(1, 0, -20)}) == nil, 'just following is no danger')
local t = threat({unit(1, 0, -15, {speed = 42})})
check(t and t.k == 'fast' and t.side == 0 and math.abs(t.c - 12) < 0.1 and math.abs(t.d - 10.2) < 0.1, 'closing in fast: 10.2 m, 12 m/s')
check(threat({unit(1, 0, -15, {speed = 20})}) == nil, 'falling back is no danger')
check(threat({unit(1, 0, 15, {speed = 10})}) == nil, 'a car in front is no danger from behind')
t = threat({unit(1, -2, -4, {strike = {kind = 'pit', side = -1, phase = 'strike'}})})
check(t and t.k == 'pit' and t.side == -1 and t.ph == 'now', 'PIT from the left, now')
t = threat({unit(1, 2, -9, {strike = {kind = 'pit', side = 1, phase = 'line up'}})})
check(t and t.k == 'pit' and t.side == 1 and t.ph == 'soon', 'PIT from the right, being lined up')
check(threat({unit(1, 2, -9, {strike = {kind = 'pit', side = 1, phase = 'after'}})}) == nil, 'over')
t = threat({unit(1, 2.4, -1, {strike = {kind = 'swipe', side = 1, phase = 'strike'}})})
check(t and t.k == 'swipe' and t.side == 1, 'hit from the right side')
local ram, near = unit(1, 0, -9, {strike = {kind = 'ram', side = 1, phase = 'line up'}}), unit(2, 0, -8)
t = threat({ram, near}, {emp = {unit = near, gap = 3}})
check(t.k == 'emp' and t.n == 'Alpha 2' and t.ph == 'now', 'the EMP is more urgent than a ram')
t = threat({ram, near}, {strap = {unit = near, on = true, strain = 0.4, wheel = 'RL', tip = 'WEAVE'}})
check(t.k == 'hooked' and t.lv == 0.6 and t.wheel == 'RL' and t.tip == 'WEAVE', 'the net is on a wheel: what the strap has left, and what to do')
t = threat({near}, {net = {unit = near, on = true, strain = 0.4, wheel = 'RL'}})
check(not t or t.k ~= 'hooked', 'the strap is gone, the rest of the net says nothing')
t = threat({near}, {strap = {unit = near, on = false, aim = 0.6}})
check(t.k == 'grappler' and t.ph == 'soon' and t.lv == 0.6 and t.wheel == nil, 'the grappler aims')
check(threat({unit(1, 0, -9, {out = true, strike = {kind = 'ram', phase = 'strike'}})}) == nil, 'a wreck does nothing')
check(threat({ram}, nil, {caught = true}) == nil, 'no warnings once it is over')
d = hudFeed.new():build(input({gadgets = {stun = 1.2, stunTime = 2}}))
check(d.zap and d.zap.left == 1.2 and d.zap.total == 2, 'hit by the EMP, 1.2 of 2 s left')

print('Police cars')
f = hudFeed.new()
d = f:build(input({coming = 1, wrecked = 1, units = {unit(1, 0, -20), unit(2, 0, -30, {launch = true}), unit(3, 0, 90, {solo = {job = 'post'}}), unit(4, 5, 5, {out = true, text = 'Knocked out'}), unit(5, 0, 0, {gone = true}), unit(6, 0, 0, {joining = 2})}}))
check(#d.units == 4, 'hidden cars and those on their way are not on the map')
check(d.units[1].s == 'chase' and d.units[2].s == 'launch' and d.units[3].s == 'block' and d.units[4].s == 'ko', 'what each of them does')
check(d.count.on == 3 and d.count.down == 2 and d.count.coming == 1, 'three in the chase, two out, one coming')
d = f:build(input({units = {unit(1, 0, -20)}}))
check(#d.units == 1 and d.count.down == 2, 'wrecks that were cleared away still count')

print('Roadblocks')
local function site(y, o) local s = {x = 0, y = y, dx = 0, dy = 1, radius = 5, along = -y, eta = y / 30, strips = {}, kind = 'anticipating', open = {at = 2}} for k, v in pairs(o or {}) do s[k] = v end return s end
local function blocks(sites, strips) return hudFeed.new():build(input({sites = sites, strips = strips})) end
check(blocks({site(400)}).ahead == nil, '400 m and 13 s away: not told yet')
d = blocks({site(190)})
check(d.ahead and d.ahead.k == 'block' and d.ahead.d == 190 and #d.blocks == 1, 'told at 190 m')
do local w = blocks({site(190, {kind = 'chaser'})}) check(w.ahead.k == 'chaser' and w.blocks[1].k == 'chaser' and #w.warn == 1 and w.warn[1].k == 'chaser', 'a waiting interceptor is no roadblock') end
check(blocks({site(420, {eta = 5})}).ahead ~= nil, 'told 5 s before it at high speed')
check(blocks({site(600, {eta = 5})}).ahead == nil, 'but never from further away than 450 m')
d = blocks({site(20, {passed = true, along = 12})})
check(d.ahead == nil and #d.blocks == 1, 'past it: no warning, still on the map')
check(blocks({site(100, {turned = true})}).ahead == nil, 'turned off before it')
local s = site(150)
s.strips[1] = {x = 0, y = 150, length = 8, site = s}
d = blocks({s}, s.strips)
check(d.ahead.k == 'both' and #d.blocks == 1, 'spikes at a roadblock are one thing')
d = blocks({}, {{x = 0, y = 120, length = 8, site = site(120)}})
check(d.ahead and d.ahead.k == 'spikes' and d.ahead.d == 120, 'spikes alone')
check(blocks({}, {{x = 0, y = -40, length = 8, site = site(-40)}}).ahead == nil, 'spikes behind are no warning')
d = blocks({site(150)})
local told = false
for _, b in ipairs(d.blocks) do if b.kind or b.open or b.gap then told = true end end
check(not told and d.ahead.kind == nil, 'its kind and its gap stay secret')
local far, close, gone = site(400), site(150), site(30, {passed = true, along = 9})
local function post(where, o) local u = unit(3, 0, 0, {solo = {job = 'post', site = where}}) for k, v in pairs(o or {}) do u[k] = v end return hudFeed.new():build(input({units = {u}, sites = {where}})) end
d = post(far)
check(#d.units == 0 and d.count.on == 1, 'its cars are not on the map before the warning, but they count')
check(post(close, {launch = true}).units[1].s == 'block', 'revving at the roadblock is not shown, it would tell the kind')
check(post(gone, {launch = true}).units[1].s == 'launch', 'once passed it is')
check(hudFeed.build(input()).st == 'pursuit', 'works without a feed of your own')

print('Where the dangers come from')
do
  local function warn(o) return hudFeed.new():build(input(o)).warn end
  local function near(a, b) return math.abs(a - b) < 0.002 end
  local p = math.pi
  local w = warn({warnings = {{kind = 'emp', level = 0.5, x = 0, y = 50}, {kind = 'side', level = 2, eta = 1.26, x = 30, y = 0, id = 7}, {kind = 'cutoff', level = -1, x = -30, y = 0}, {kind = 'chaser', x = 0, y = -80}}})
  check(#w == 4 and near(w[1].a, 0) and near(w[2].a, p / 2) and near(w[3].a, -p / 2) and near(math.abs(w[4].a), p), 'ahead 0, right +90, left -90, behind 180 degrees')
  check(w[1].d == 50 and w[2].l == 1 and w[3].l == 0 and w[4].l == 0 and w[2].eta == 1.3 and w[2].id == 7 and w[1].eta == nil, 'distance, level within 0..1, time, who')
  w = warn({suspect = suspect({dx = 1, dy = 0, vx = 30, vy = 0}), warnings = {{kind = 'emp', level = 1, x = 50, y = 0}, {kind = 'emp', level = 1, x = 0, y = 50}}})
  check(near(w[1].a, 0) and near(w[2].a, -p / 2), 'it turns with the car')
  check(clean(warn({warnings = {{}, 5, {kind = 'emp', level = 0 / 0, eta = 1 / 0, x = 5, y = 5}, {kind = 'emp', x = 0 / 0, y = 1}, {kind = 'emp', level = 1}}}), 0), 'broken entries do not get through')
  check(#warn({warnings = {{}, 5, {kind = 'emp', level = 1, x = 5, y = 5}}}) == 1, 'and do not stop the others')
  local many = {} for k = 1, 30 do many[k] = {kind = 'ram', level = 1, x = k, y = 1} end
  check(#warn({warnings = many}) == hudFeed.WARNINGS, 'never more than eight')
  local ram = unit(4, 0, -9, {strike = {kind = 'ram', side = 1, phase = 'strike'}})
  w = warn({units = {ram}})
  check(#w == 1 and w[1].k == 'ram' and w[1].id == 4 and w[1].l == 1 and near(math.abs(w[1].a), p), 'no list: an attack is still told')
  check(#warn({units = {ram}, warnings = {{kind = 'ram', level = 0.3, x = 0, y = -9, id = 4}}}) == 1 and #warn({units = {ram}, warnings = {{kind = 'cutoff', level = 0.3, x = 0, y = -9, id = 4}}}) == 1, 'the same car is told once')
  check(#warn({units = {ram}, warnings = {{kind = 'emp', level = 0.3, x = 0, y = -9, id = 5}}}) == 2, 'another one as well')
  local block = {x = 0, y = 150, dx = 0, dy = 1, radius = 5, along = -150, eta = 5, strips = {}}
  w = warn({sites = {block}})
  check(#w == 1 and w[1].k == 'block' and w[1].d == 150 and near(w[1].a, 0), 'no list: a roadblock ahead is still told')
  check(#warn({sites = {block}, warnings = {{kind = 'block', level = 0.3, x = 0, y = 150}}}) == 1, 'once')
  check(#warn({warnings = {{kind = 'emp', level = 1, x = 5, y = 5}}, caught = true}) == 0, 'none after the arrest')
  local f = hudFeed.new()
  f:build(input({warnings = many}))
  check(#f:build(input()).warn == 0, 'gone when they are over')
end

print('Outside a chase, and the words at the top')
do
  local f = hudFeed.new()
  f:build(input({wrecked = 3, heat = heats.new(8), units = {unit(1, 0, -9)}, alert = {n = 1, text = 'EMP'}}))
  local left = input({idle = true, units = {unit(1, 0, -9, {strike = {kind = 'ram', phase = 'strike'}})}, coming = 2, gadgets = {stun = 1}, warnings = {{kind = 'emp', level = 1, x = 1, y = 1}}, radio = {text = 'x'}, air = {x = 1, y = 1}, damage = 5000, damageStart = 0})
  local d = f:build(left)
  check(d.on and d.idle == true and d.st == 'idle' and d.me.v == 30 and d.cond < 1, 'only the car')
  check(d.heat == nil and #d.units == 0 and #d.warn == 0 and #d.blocks == 0 and #d.news == 0 and not (d.threat or d.zap or d.radio or d.air or d.search or d.ahead or d.route or d.alert) and d.count.on == 0 and d.bust == 0 and d.esc == 0, 'nothing of the last chase, even when it is still in the table')
  check(clean(d, 0) and hudFeed.new():build({idle = true, suspect = {x = 1, y = 2}}).idle, 'and nothing else is needed')
  d = f:build(input({heat = heats.new(2)}))
  check(d.idle == nil and d.heat.top == 2 and d.count.down == 0, 'the next chase starts at zero')
  d = f:build(input({alert = {n = 4, text = 'SPIKES AHEAD', sub = 'Right side, 300 m', tone = 'danger'}}))
  check(d.alert.n == 4 and d.alert.text == 'SPIKES AHEAD' and d.alert.sub and d.alert.tone == 'danger', 'the words at the top')
  check(f:build(input({alert = {}})).alert == nil and f:build(input()).alert == nil and f:build(input({alert = {n = 5, text = 7}})).alert.tone == 'info', 'half an alert does no harm')
end

print('Radio, road ahead, helicopter, damage')
f = hudFeed.new()
local entry = {text = 'Set up a PIT', event = 'pit', who = 'Alpha 1'}
d = f:build(input({radio = entry}))
check(d.radio and d.radio.who == 'Alpha 1' and d.radio.id == 1, 'a new line')
check(f:build(input({radio = entry, real = 21})).radio == nil, 'only sent for a moment')
check(f:build(input({radio = {text = 'x'}, real = 22})).radio.id == 2, 'the next one has the next number')
local route = {{0, 0, 0}, {0, 50, 0}}
check(#f:build(input({route = route, real = 30})).route == 4, 'the road ahead')
check(f:build(input({route = route, real = 30.1})).route == nil, 'not again while it is the same')
check(f:build(input({route = route, real = 34})).route ~= nil, 'but every few seconds, in case the page was loaded again')
d = f:build(input({air = {x = 5, y = 6, dx = 1, dy = 0, sees = true, visible = true, mode = 'follow'}}))
check(d.air and d.air.sees and math.abs(d.air.h - math.pi / 2) < 0.01, 'the helicopter sees it')
check(f:build(input({air = {x = 5, y = 6, visible = false, mode = 'away'}})).air == nil, 'the helicopter is at its base')
check(f:build(input({damage = 500, damageStart = 500})).cond == 1, 'old damage does not count')
local c1, c2 = f:build(input({damage = 5000})).cond, f:build(input({damage = 40000})).cond
check(c1 < 0.85 and c1 > 0.6 and c2 < 0.15 and c2 >= 0, string.format('condition goes down: %.2f, %.2f', c1, c2))
local e = hudFeed.ending('escaped', d)
check(e.on == false and e.how == 'escaped' and e.level == 5, 'the last message')
check(hudFeed.ending('stopped').on == false, 'the last message without a chase')

check(hudFeed.ending('busted', d).how == 'busted' and hudFeed.ending('busted', d).hideStock == true and hudFeed.ending('escaped', d).hideStock == nil, 'busted: the own gauges of the game wait for the final screen')
f = hudFeed.new()
f:build(input({heat = heats.new(8)}))
d = f:build(input({heat = heats.new(3), wrecked = 2, now = 95}))
e = hudFeed.ending('busted', d)
check(e.top == 8 and e.level == 3 and e.down == 2 and e.t == 95, 'time, top heat and wrecks for the final screen')
check(hudFeed.new():build(input({heat = heats.new(3)})).heat.top == 3, 'the next chase starts at its own heat')

print('Hide and seek')
f = hudFeed.new()
local look = {range = 90, half = 0.5}
local function seek(q, us, o) o = o or {} o.search, o.units, o.lost, o.lostFor, o.giveUp = q, us, true, 10, 60 return f:build(input(o)) end
d = seek({active = true, suspicion = 0.456, x = 10, y = 20, radius = 200, by = 2}, {unit(1, 0, 90, {sight = look}), unit(2, 0, -90), unit(3, 9, 9, {sight = look, out = true})})
check(d.st == 'searching' and d.search.sus == 0.46 and d.search.x == 10 and d.search.y == 20 and d.search.r == 200, 'the circle and the suspicion')
check(d.search.by == 'Alpha 2' and seek({active = true, by = 'Air 1'}, {}).search.by == 'Air 1' and seek({active = true, by = {name = 'Air 1'}}, {}).search.by == 'Air 1', 'who is looking')
d = seek({active = true, suspicion = 7, by = {}}, {unit(1, 0, 90, {sight = look}), unit(2, 0, -90)})
check(d.search.sus == 1 and d.search.x == nil and d.search.r == nil and d.search.by == nil and clean(d, 0), 'without a place, and with nonsense')
check(d.units[1].see == 90 and d.units[1].fan == 0.5 and d.units[2].see == nil, 'what each of them sees')
d = seek(nil, {unit(1, 0, 90, {sight = look})})
check(d.search == nil and d.units[1].see == nil and d.st == 'searching', 'no such thing: everything as before')
check(seek({active = false, suspicion = 1}, {}).search == nil and seek({active = true, suspicion = 1}, {}, {caught = true}).search == nil, 'not active, or caught: nothing')
check(clean(seek({active = true, suspicion = 0 / 0, x = 0 / 0, y = 1, radius = 1 / 0}, {unit(1, 0, 0, {sight = {}})}), 0), 'broken numbers do not get through')

print('Light on a spike strip')
do
  local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
  package.path = GAME .. '?.lua;' .. package.path
  table.clear = require('table.clear') pcall(function() table.new = require('table.new') end)
  nop, log = function() end, function() end
  dofile(GAME .. 'mathlib.lua')
  local sent, spheres, night, there, lamps, asked = nil, 0, false, true, {}, 0
  ColorF = function(r, g, b, a) return {r = r, g = g, b = b, a = a} end
  debugDrawer = {drawSphere = function() spheres = spheres + 1 end}
  FS = {fileExists = function() return there end}
  be = {getSurfaceHeightBelow = function(_, p) asked = asked + 1 return -0.05 * p.y end} -- downhill towards the strip, 5 %
  core_environment = {getLightState = function() return {isNight = night} end}
  scenetree = {findObject = nop, findObjectById = function(id) return lamps[id] end}
  createObject = function() local o = {setField = function(self, k, _, v) self[k] = v end, setPosition = nop, postApply = nop} o.registerObject = function(self) self.id = #lamps + 1 lamps[self.id] = self end
    o.getId = function(self) return self.id end o.delete = function(self) lamps[self.id] = nil end return o end
  local broken = false
  Engine = {Render = {DynamicDecalMgr = {addDecals = function(l, n) if broken then error('no such thing') end sent = {} for k = 1, n do sent[k] = l[k] end end}}}
  local view = require('/lua/ge/extensions/policecommand/gadgetView')
  local site = {x = 0, y = 0, dx = 0, dy = 1, spikes = true, open = {at = -1.8, width = 7.4}}
  local strip = {x = 3.85, y = 0, z = 0, dx = 0, dy = 1, length = 3.9, site = site}
  local function go(d, list) sent = nil view.flares(list or {strip}, {x = 1, y = -d}) return sent end
  local function sum(what) local n = 0 for _, p in ipairs(sent or {}) do if p.texture:find(what) then n = n + p.color.a end end return n end
  check(go(400) == nil and go(151) == nil, 'nothing from further away than 150 m')
  local far = go(130) and sum('band')
  local near = go(50) and sum('band')
  check(far > 0.02 and near > 0.8 and far < near * 0.5, string.format('fades in: %.2f at 130 m, %.2f at 50 m', far, near))
  check(go(1) and sum('band') < near and go(-3) == nil, 'gone once it is passed')
  go(60)
  local fits, flat, lane = true, true, 0
  for _, p in ipairs(sent) do
    if p.texture:find('band') or p.texture:find('carpet') then fits = fits and p.scale.x == 3.9 and math.abs(p.position.x - 3.85) < 1e-6 end
    if p.position.y <= 0 then flat = flat and math.abs(p.position.z + 0.05 * p.position.y) < 0.01 and math.abs(p.forwardVec.z + 0.05) < 0.001 end
    if p.texture:find('arrow') then lane = lane + 1 fits = fits and math.abs(p.position.x + 1.8) < 1e-6 end
  end
  check(fits and lane == 4, 'red exactly as wide as the strip, four arrows in the middle of the free lane')
  check(flat, 'it lies on the slope')
  local before = asked
  for d = 100, 5, -1 do go(d) end
  check(asked == before, 'the road is only measured once')
  check(#lamps == 0, 'no lamps by day')
  go(200) night = true go(40)
  check(#lamps == 2 and lamps[1].isEnabled == 'true', 'two lamps at night')
  go(40, {})
  check(sent == nil and lamps[1].isEnabled == 'false', 'the strip is taken away: dark')
  go(40) view.clearFlares()
  check(#lamps == 0, 'cleaned up')
  site.spikes = nil 
  local secret = {x = 3.85, y = 0, z = 0, dx = 0, dy = 1, length = 3.9, site = site}
  go(40, {secret})
  check(sum('arrow') == 0 and sum('band') > 0.8, 'at a roadblock the way through is not given away')
  collectgarbage() collectgarbage('stop')
  local kb, t = collectgarbage('count'), os.clock()
  for k = 1, 5000 do view.flares({strip}, {x = 1, y = -20 - k * 0.02}) end
  t, kb = (os.clock() - t) / 5, (collectgarbage('count') - kb) / 5000
  collectgarbage('restart')
  check(t < 0.1, string.format('%.4f ms and %.2f KB per frame', t, kb))
  check(spheres == 0, 'no floating balls')
  broken = true
  check(pcall(go, 40) and spheres == 6, 'the game cannot do it: the plain flares, no error')
  view.clearFlares() broken, spheres, there = false, 0, false
  go(40)
  check(spheres == 6 and sent == nil, 'the pictures are missing: the same')
  view.clearFlares() there = true
  go(40)
  check(sent ~= nil, 'the next chase tries again')
  Engine = nil view.clearFlares()
  check(pcall(view.flares, {strip}, {x = 0, y = -30}) and pcall(view.flares, nil, {x = 0, y = 0}), 'nothing of the game there: no error')
end

print('Streets')
local graph, positions, radius = {}, {}, {}
for i = 0, 200 do
  for j = 0, 40 do
    local n = i .. '_' .. j
    graph[n], positions[n], radius[n] = {}, {x = i * 50, y = j * 50, z = 0}, i % 5 == 0 and 6 or 3
  end
end
local function link(a, b) if graph[a] and graph[b] then graph[a][b], graph[b][a] = {drivability = 1}, {drivability = 1} end end
for i = 0, 200 do for j = 0, 40 do link(i .. '_' .. j, (i + 1) .. '_' .. j) link(i .. '_' .. j, i .. '_' .. (j + 1)) end end
f = hudFeed.new()
local t0 = os.clock()
local list = f:roads(graph, positions, radius, 5000, 1000, 0)
local t1 = os.clock()
check(#list % 5 == 0 and #list / 5 > 500 and #list / 5 < 3500, #list / 5 .. ' pieces of road around it')
print(string.format('        first time %.0f ms for %d crossings', (t1 - t0) * 1000, 201 * 41))
local seen, twice = {}, false
for i = 1, #list, 5 do local k = list[i] .. ',' .. list[i + 1] .. ',' .. list[i + 2] .. ',' .. list[i + 3] if seen[k] then twice = true end seen[k] = true end
check(not twice, 'no piece twice')
check(f:roads(graph, positions, radius, 5050, 1000, 1) == nil, 'not again after 50 m')
t0 = os.clock()
for _ = 1, 20 do f.roadX = nil f:roads(graph, positions, radius, 5300, 1000, 2) end
print(string.format('        after that %.2f ms each', (os.clock() - t0) * 50))
check(f:roads(graph, positions, radius, 5800, 1000, 3) ~= nil, 'again after 500 m')
check(f:roads(nil, nil, nil, 0, 0) == nil, 'no map, no streets')

print('Search area, the heavy one')
do
  local f = hudFeed.new()
  local d = f:build(input({lost = true, lookout = {x = 12.345, y = -7, r = 150.123, since = 4}}))
  check(d.lookout.x == 12.3 and d.lookout.y == -7 and d.lookout.r == 150.1, 'where they look goes along')
  check(f:build(input()).lookout == nil, 'gone at once when they see it')
  check(f:build(input({lookout = {x = 0 / 0, y = 1, r = 0}})).lookout == nil and f:build(input({caught = true, lookout = {x = 1, y = 1, r = 99}})).lookout == nil, 'broken or over: none')
  local ram = unit(7, 0, 200, {dy = -1, speed = 40, kind = 'ram'})
  d = f:build(input({units = {ram}}))
  check(d.units[1].ram == true and #d.warn == 1 and d.warn[1].k == 'rammer' and d.warn[1].id == 7 and d.warn[1].d == 200 and math.abs(d.warn[1].a) < 0.01, 'the heavy one from ahead is announced by itself')
  d = f:build(input({units = {ram}, warnings = {{kind = 'whatever', level = 0.4, eta = 3, x = 0, y = 200, id = 7}}}))
  check(#d.warn == 1 and d.warn[1].k == 'rammer' and d.warn[1].l == 0.4, 'and once, whatever the list calls it')
  check(#f:build(input({units = {unit(7, 0, 200, {dy = 1, speed = 40, kind = 'ram'})}})).warn == 0 and #f:build(input({units = {unit(7, 0, -60, {dy = -1, speed = 10, kind = 'ram'})}})).warn == 0, 'not when it drives away or is past')
  check(f:build(input({units = {unit(8, 0, 200, {dy = -1})}})).units[1].ram == nil, 'any other car is an ordinary one')
end

print('Cost')
local units = {}
for i = 1, 8 do units[i] = unit(i, i, -10 * i, i == 1 and {strike = {kind = 'ram', phase = 'line up'}} or nil) end
local i = input({units = units, sites = {site(150)}, gadgets = {stun = 0}, damage = 3000})
f:build(i)
collectgarbage() collectgarbage('stop')
local before = collectgarbage('count')
t0 = os.clock()
for _ = 1, 5000 do f:build(i) end
local ms, kb = (os.clock() - t0) / 5, (collectgarbage('count') - before) / 5000
collectgarbage('restart')
print(string.format('        %.4f ms and %.2f KB of garbage per message', ms, kb))
check(ms < 0.2 and kb < 1, 'cheap enough for 20 times a second')

do -- Round K: when it was true, and which way a car really goes
  local feed = require('/lua/ge/extensions/policecommand/lib/hudFeed').new()
  local s = {id = 1, x = 0, y = 0, dx = 0, dy = 1, vx = 0, vy = 0, speed = 0}
  local d = feed:build({now = 1, real = 12.34567, suspect = s, units = {{id = 2, x = 5, y = 5, dx = 0, dy = 1, speed = 8, vx = 0, vy = -8, name = 'A'}, {id = 3, x = 5, y = 9, dx = 0, dy = 1, speed = 8, name = 'B'}}})
  check(d.clk == 12.346 and d.units[1].vy == -8 and d.units[2].vx == nil, 'the clock of the game and the real speed go along, when they are known')
  check(feed:build({now = 1, suspect = s, units = {}}).clk == nil, 'no clock, no stamp')
end

print(string.format('%d checks, %d failed', count, failed))
if failed > 0 then error('failed') end
