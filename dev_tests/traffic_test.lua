-- The civilians of Beam for Speed: the rules on a made-up road network. The real traffic.lua is in traffic_city_test.lua.
-- Run: python dev_tests/run_lua.py dev_tests/traffic_test.lua     It proves the rules and that nothing breaks, not how it looks or feels.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
local problems = {}
log = function(l, _, m) if l == 'E' or l == 'W' then problems[#problems + 1] = tostring(m) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local lib = function(n) return require('/lua/ge/extensions/beamforspeed/lib/' .. n) end
local roads, minds, crowds, shapes = lib('trafficroads'), lib('trafficmind'), lib('trafficcrowd'), lib('trafficshape')

local good, bad = 0, 0
math.randomseed(tonumber(os.getenv('SEED') or 1))
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local floor, abs, sqrt, min, max = math.floor, math.abs, math.sqrt, math.min, math.max
local seed = tonumber(os.getenv('DICE') or 7) -- other dice: DICE=8
local function dice() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
local function never() return 0.5 end -- nobody is late, nobody honks by chance

-- a road network: nodes = {name = {x, y, r}}, links = {{a, b, lanes, limit, oneWay}}
local function network(nodes, links, side)
  local graph, pos, radius = {}, {}, {}
  for name, n in pairs(nodes) do pos[name], radius[name], graph[name] = vec3(n[1], n[2], n[4] or 0), n[3] or 4, {} end
  for _, l in ipairs(links) do
    local e = {inNode = l[1], drivability = 1, lanes = l[3] or '-+', speedLimit = l[4] or 20, oneWay = l[5] or false}
    graph[l[1]][l[2]], graph[l[2]][l[1]] = e, e
  end
  local net = roads.new(graph, pos, radius, side)
  local steps = 0
  while not net:build(5) do steps = steps + 1 end
  return net, graph, pos, radius, steps
end
local function straight(lanes, limit, oneWay, r) -- 3 km to the north
  local nodes, links = {}, {}
  for i = 0, 30 do nodes['n' .. i] = {0, i * 100, r or 4} if i > 0 then links[i] = {'n' .. i - 1, 'n' .. i, lanes, limit, oneWay} end end
  return network(nodes, links)
end
local function piece(net, x, y, dx, dy) return net:closest(x, y, 0, dx, dy, 5) end
local function car(kind, x, y, dx, dy, speed, siren) return {kind = kind, x = x, y = y, z = 0, dx = dx, dy = dy, speed = speed, long = 4.8, wide = 2, siren = siren} end
local SIZE = {length = 4.6, width = 1.85}
local function world(net, random) return minds.new(net, {random = random or never}) end
local function put(m, net, y, dir, v, kind, lane) local e, s = piece(net, 0, y, 0, dir) return m:add(e, s, lane or 1, v, SIZE, kind or 'calm') end
local function run(m, S, seconds, each) local dt = 1 / 60 for i = 1, seconds * 60 do for _, t in ipairs(S.things) do t.x, t.y = t.x + t.dx * t.speed * dt, t.y + t.dy * t.speed * dt end m:update(dt, S) if each and each(i * dt) then return i * dt end end end

print('Roads')
do
  local net, _, _, _, steps = straight()
  check(#net.edges == 60 and steps > 3, string.format('%d pieces, built in %d small steps', #net.edges, steps))
  local e = piece(net, 2, 550, 0, 1)
  check(roads.lane(e, 10, 1) > 1.5 and e.back and roads.lane(e.back, 10, 1) > 1.5, 'both directions have their lane on the right')
  local x = roads.point(e.back, 10, roads.lane(e.back, 10, 1))
  check(x < 0, 'the other direction is on the other side')
  local left = network({a = {0, 0}, b = {0, 100}}, {{'a', 'b', '+-'}}, -1)
  check(roads.lane(piece(left, -2, 50, 0, 1), 50, 1) < -1.5, 'on a left-hand map they drive on the left')
  local wide = network({a = {0, 0, 8}, b = {0, 100, 8}}, {{'a', 'b', '++++', 30, true}})
  local w = piece(wide, 0, 50, 0, 1)
  check(#w.lanes == 4 and w.lanes[1] > w.lanes[4] and not w.back, 'one-way with four lanes, outer one first')
end

do
  -- a one-way road that goes on only as a narrow slip road, one that ends, and a loop nobody comes out of again
  local nodes = {a = {0, 0}, b = {0, 200}, c = {0, 400}, d = {100, 200}, s1 = {100, 300, 1.6}, s2 = {50, 390, 1.6}, x = {-100, 200}, y = {-200, 200}, p = {300, 0}, q = {400, 0}, r = {400, 100}}
  local net = network(nodes, {{'a', 'b'}, {'b', 'c'}, {'b', 'd', '+', 20, true}, {'d', 's1', '+', 20, true}, {'s1', 's2', '+', 20, true}, {'s2', 'c', '+', 20, true},
    {'b', 'x', '+', 20, true}, {'x', 'y', '+', 20, true}, {'a', 'p', '+', 20, true}, {'p', 'q', '+', 20, true}, {'q', 'r', '+', 20, true}, {'r', 'p', '+', 20, true}})
  local stuck, slip, trap = 0, false, 0
  for _, e in ipairs(net.edges) do
    if #e.b.out == 0 then stuck = stuck + 1 end
    if e.a.id == 's1' then slip = true end
    if e.trap then trap = trap + 1 end
  end
  check(stuck == 0 and slip, 'no road ends in nothing: the narrow slip road is open')
  check(math.abs(net.cut - 200) < 1, string.format('the road to nowhere is closed: %.0f m', net.cut))
  check(trap == 1, 'where nobody comes out again nobody goes in')
end

print('Driving')
do
  local net = straight()
  local m = world(net)
  local a, b = put(m, net, 100, 1, 12), put(m, net, 130, 1, 5)
  b.pace = 0.4
  local least = 99
  run(m, {things = {}}, 40, function() least = min(least, b.y - a.y - 4.6) end)
  check(least > 2 and abs(a.v - b.v) < 1.5, string.format('the faster one follows: never closer than %.1f m', least))
  check(a.x > 1 and a.x < 3 and b.v > 6, 'they stay in their lane')
  -- something stands in the lane
  local m2 = world(net)
  local c = put(m2, net, 100, 1, 18)
  local hit, passed = false, false
  run(m2, {things = {car('other', 2, 250, 0, 1, 0)}}, 40, function() if abs(c.y - 250) < 4.7 and abs(c.x - 2) < 1.9 then hit = true end passed = passed or c.y > 262 end)
  check(not hit and passed, 'it stops behind a car that stands there and then goes round it')
  do -- a car that broke down at the edge and the wider tow truck in front of it: it plans for both, and nobody stays stuck beside them
    local m, stuck, done, touch = world(net), 0, 0, false
    local list = {} for i = 1, 3 do list[i] = put(m, net, 130 - i * 25, 1, 14) end
    run(m, {things = {car('other', 2.9, 250, 0, 1, 0), {kind = 'other', x = 2.5, y = 261, z = 0, dx = 0, dy = 1, speed = 0, long = 6.6, wide = 2.5}}}, 60, function()
      for _, c in ipairs(list) do if abs(c.y - 261) < 5.4 and abs(c.x - 2.5) < 2.1 then touch = true end end
    end)
    for _, c in ipairs(list) do if c.y > 270 or c.y < 0 or c.prev then done = done + 1 end end
    check(done == 3 and not touch, 'a broken-down car and a wider tow truck: all three get past (' .. done .. ')' .. (touch and ', but one touches the truck' or ''))
  end
  local m3 = world(net)
  local d = put(m3, net, 100, 1, 18)
  run(m3, {things = {car('cop', 0, 260, 1, 0, 0), car('cop', 4, 260, 1, 0, 0), car('cop', -4, 260, 1, 0, 0)}}, 30)
  check(d.v < 0.1 and d.y < 257 and d.y > 230, string.format('it stops at a roadblock, %.0f m before it', 260 - d.y))
  -- a bend
  local net4 = network({a = {0, 0}, b = {0, 200}, c = {200, 200}}, {{'a', 'b', '-+', 25}, {'b', 'c', '-+', 25}})
  local m4 = world(net4)
  local e = m4:add(piece(net4, 2, 50, 0, 1), 50, 1, 20, SIZE, 'calm')
  local fastest, jump, lx, ly = 0, 0, nil, nil
  run(m4, {things = {}}, 25, function(t) if lx and t > 0.1 then jump = max(jump, sqrt((e.x - lx) ^ 2 + (e.y - ly) ^ 2) - e.v / 60) end lx, ly = e.x, e.y if abs(e.x) < 12 and abs(e.y - 200) < 12 then fastest = max(fastest, e.v) end end)
  check(fastest > 2 and fastest < 9 and e.x > 60 and e.y < 199, string.format('round a corner at %.0f km/h and out in the right lane', fastest * 3.6))
  check(jump < 0.12, string.format('without a jump (%.2f m)', jump))
end

print('Junctions')
do
  local nodes = {m = {0, 0, 4}, n = {0, 300, 4}, s = {0, -300, 4}, e = {300, 0, 4}, w = {-300, 0, 4}}
  local function cross(l1, l2) return network(nodes, {{'s', 'm', '-+', l1}, {'m', 'n', '-+', l1}, {'w', 'm', '-+', l2}, {'m', 'e', '-+', l2}}) end
  local crashes, through, stopped = 0, 0, 0
  for round = 1, 12 do
    local net = cross(16, 16)
    local m = world(net, dice)
    for _, a in ipairs({{2, -150, 0, 1}, {-150, -2, 1, 0}, {-2, 150, 0, -1}, {150, 2, -1, 0}}) do
      for k = 0, 1 do
        local x, y = a[1] - a[3] * k * 22 , a[2] - a[4] * k * 22
        local e, s = net:closest(x, y, 0, a[3], a[4], 5)
        m:add(e, s, 1, 12, SIZE, 'calm')
      end
    end
    local touched = false
    run(m, {things = {}}, 60, function()
      for i, p in ipairs(m.drivers) do for k = i + 1, #m.drivers do local q = m.drivers[k]
        if (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 < 1.9 ^ 2 and p.v + q.v > 0.5 then touched = true end end end
    end)
    if touched then crashes = crashes + 1 end
    for _, d in ipairs(m.drivers) do if d.odo > 170 then through = through + 1 end if not d.done and d.v < 0.2 then stopped = stopped + 1 end end
  end
  check(crashes == 0, string.format('8 cars from four sides, 12 times: %d crashes', crashes))
  check(through > 90 and stopped == 0, string.format('%d of 96 are through after a minute, %d still wait', through, stopped))
  -- the bigger road first
  local net = cross(25, 10)
  local m = world(net)
  local small, big = m:add(net:closest(-40, -2, 0, 1, 0, 5), 260, 1, 9, SIZE, 'calm'), m:add(net:closest(2, -75, 0, 0, 1, 5), 225, 1, 20, SIZE, 'calm')
  local first
  run(m, {things = {}}, 12, function() if not first then if big.y > 3 then first = 'big' elseif small.x > 3 and abs(small.y) < 3 then first = 'small' end end end)
  check(first == 'big', 'the bigger road goes first')
  -- a police car with its siren
  local m2 = world(net)
  local d = m2:add(net:closest(2, -60, 0, 0, 1, 5), 240, 1, 12, SIZE, 'calm')
  local before
  run(m2, {things = {car('cop', -120, -2, 1, 0, 25, true)}, chase = true}, 5, function(t) if t < 4.5 and d.y > -3 then before = true end end)
  check(not before, 'they wait before a junction while a police car with its siren comes to it')
  local m3 = minds.new(net, {random = never, light = function(_, b) return b == 'm' and 'stop' or nil end})
  local r = m3:add(net:closest(2, -60, 0, 0, 1, 5), 240, 1, 12, SIZE, 'calm')
  run(m3, {things = {}}, 10)
  check(r.v < 0.1 and r.y < -4, 'and at a red light')
end

print('The player comes')
do
  local net = straight('-+', 20, false, 5)
  local function meets(kind, me, y, dir, v, random)
    local m = world(net, random)
    local d = put(m, net, y, dir, v, kind)
    local x0, slowest, gap, honk = d.lat, v, 99, false
    run(m, {things = {me}, chase = true}, 12, function() slowest = min(slowest, d.v) honk = honk or d.honk ~= nil if abs(me.y - d.y) < 5 then gap = min(gap, abs(me.x - d.x) - 1.93) end end)
    return gap, slowest, honk, d
  end
  local gap, slow = meets('calm', car('me', 0.6, 0, 0, 1, 50), 250, 1, 15)
  check(slow > 8, string.format('from behind at 180 km/h: whoever does not move does not stop in front of it either (%.0f km/h)', slow * 3.6))
  -- everybody reacts differently: many not at all, and those who do from another distance, another way to the side and at another pace
  local function crowd(kind, x, y, dir, v)
    local moved, far, from, slowest = 0, {}, {}, 99
    for _ = 1, 200 do
      local me = car('me', x, 0, 0, 1, v)
      local m = world(net, dice)
      local d = put(m, net, y, dir, 15, kind)
      local lane, most, begins = nil, 0, nil
      run(m, {things = {me}, chase = true}, 9, function(t)
        if t > 0.1 then
          lane = lane or d.lat
          local off = abs(d.lat - lane)
          if off > 0.25 and not begins then begins = abs(d.y - me.y) end
          most, slowest = max(most, off), min(slowest, d.v)
        end
      end)
      if begins then moved = moved + 1 far[#far + 1], from[#from + 1] = most, begins end
    end
    table.sort(far) table.sort(from)
    local n = max(1, #far)
    local function at(l, p) return l[max(1, floor(n * p + 0.5))] or 0 end
    return moved / 200, at(far, 0.1), at(far, 0.9), at(from, 0.1), at(from, 0.9), slowest
  end
  local function tells(name, lo, hi, ...)
    local share, f1, f9, d1, d9 = crowd(...)
    check(share > lo and share < hi and f9 - f1 > 0.35 and d9 > d1 * 1.4, string.format('%s: %.0f %% move over, by %.1f to %.1f m, from %.0f to %.0f m away', name, share * 100, f1, f9, d1, d9))
  end
  tells('he comes from behind in their lane', 0.2, 0.55, 'calm', 1.6, 250, 1, 50)
  tells('he passes beside them', 0.03, 0.3, 'calm', -2.4, 250, 1, 50)
  tells('he comes towards them on their side', 0.5, 0.95, 'calm', -1.6, 420, -1, 40)
  local gap2, slow2, honk = meets('nervous', car('me', -1.6, 0, 0, 1, 40), 420, -1, 15)
  check(gap2 > 0 and slow2 < 6 and honk, string.format('head-on: brakes to %.0f km/h, honks, gets out of the way (%.1f m)', slow2 * 3.6, gap2))
  local gap3 = meets('calm', car('me', 4.1, 0, 0, 1, 45), 250, 1, 15)
  local d3 = select(4, meets('calm', car('me', 4.1, 0, 0, 1, 45), 250, 1, 15))
  check(gap3 > -0.9 and d3.lat < 3, 'the player passes on the outside: it does not pull across in front')
  local late = 0
  for i = 1, 60 do local g = meets('nervous', car('me', 1.3, 0, 0, 1, 50), 250, 1, 15, dice) if g < 0 then late = late + 1 end end
  check(late > 24 and late < 60, string.format('a player who cuts through their lane: %d of 60 are too late', late))
  -- a turn right behind the place where he passes: it starts from the lane, however much they would like to make room
  local bend = network({a = {0, 0}, b = {0, 300}, c = {300, 300}}, {{'a', 'b', '-+', 20}, {'b', 'c', '-+', 20}})
  local worst, turns = 0, 0
  for i = 1, 80 do
    local m = world(bend, dice)
    local e, s = piece(bend, 0, 225, 0, 1)
    local d = m:add(e, s, 1, 13, SIZE, 'nervous')
    local seen
    run(m, {things = {car('me', 0.4, 40 + i, 0, 1, 40)}, chase = true}, 12, function()
      if d.arc and d.arc.on and not seen then seen = true turns = turns + 1 worst = max(worst, d.lat - roads.lane(d.e, d.s, d.lane)) end
    end)
  end
  check(turns > 15 and worst < 0.6, string.format('a turn just when he comes past: %d of them, at most %.1f m outside their lane where it starts', turns, worst))
  local m = world(net) local d = put(m, net, 300, 1, 15)
  run(m, {things = {car('me', 2.2, 0, 0, 1, 24)}, chase = false}, 8)
  check(d.mode == 'drive', 'somebody who just drives does not scare them')
  -- somebody who races the player: the same for him, also without police
  local function racing(race, y, v, dir, kind)
    local t, p = car('other', dir == -1 and -1.6 or 0.6, 0, 0, 1, v), car('me', 0.6, -60, 0, 1, v)
    t.race = race
    local m2 = world(net) local e = put(m2, net, y, dir or 1, 15, kind)
    local gap, slowest = 99, 99
    run(m2, {things = {t, p}, chase = false}, 18, function() slowest = min(slowest, e.v) if abs(t.y - e.y) < 5 then gap = min(gap, abs(t.x - e.x) - 1.93) end end)
    return gap, slowest, e
  end
  local g1, s1, e1 = racing(true, 250, 40) local g0 = racing(nil, 250, 40)
  check(g1 > 0.4 and s1 > 8 and g1 > g0, string.format('a rival from behind, the player right after him: they move over for him (%.1f m of room, %.1f m for anybody else)', g1, g0))
  check(e1.mode == 'drive', 'and drive on when both are through')
  local g2, s2 = racing(true, 420, 34, -1)
  check(g2 > 0.2 and s2 < 9, string.format('a rival head-on: slows down to %.0f km/h and gets out of the way (%.1f m)', s2 * 3.6, g2))
end

print('Police and crashes')
do
  local net = straight('-+', 20, false, 5)
  local m = world(net)
  local a, b = put(m, net, 200, 1, 15), put(m, net, 420, -1, 15)
  local cop = car('cop', 0.5, 0, 0, 1, 32, true)
  local stopped, hit, out
  local other = 99
  run(m, {things = {cop}, chase = true}, 13, function() other = min(other, b.v) if a.v < 0.2 then stopped, out = true, a.lat end if abs(cop.y - a.y) < 5 and abs(cop.x - a.x) < 1.95 then hit = true end end)
  check(stopped and out > 3.2 and not hit, string.format('siren behind: pulls over to the right (%.1f m) and stops', out or 0))
  check(other < 6, string.format('the one coming the other way slows down to %.0f km/h', other * 3.6))
  cop.speed, cop.y = 32, 2500
  run(m, {things = {cop}, chase = true}, 14)
  check(a.mode == 'drive' and a.v > 10 and a.lat < 3.2, 'and goes on afterwards, back in its lane')
  local m2 = world(net)
  local c, d, e = put(m2, net, 200, 1, 12), put(m2, net, 235, 1, 12), put(m2, net, 600, 1, 12)
  run(m2, {things = {}}, 0.5)
  m2:crash(d.x, d.y, 0, d, true)
  run(m2, {things = {}}, 4)
  check(d.mode == 'wreck' and d.hazard and d.v == 0 and c.mode == 'stop' and c.hazard and c.v < 0.2 and e.mode == 'drive', 'a crash: the wreck stays, the one behind stops with its hazard lights on, far away nobody cares')
  local gap = d.y - c.y
  run(m2, {things = {}}, 40)
  check(gap > 5 and c.y > d.y + 5 and not c.hazard, 'later it goes round the wreck and on')
  local m3 = world(net)
  local f = put(m3, net, 200, 1, 18)
  local slow = 99
  run(m3, {things = {}, clouds = {{x = 0, y = 320, r = 15}}}, 20, function() if abs(f.y - 320) < 12 then slow = min(slow, f.v) end end)
  check(slow < 8 and f.y > 340 and not f.hazard, string.format('smoke: through it at %.0f km/h', slow * 3.6))
end

print('Helpers and fans')
do
  local net = straight('-+', 20, false, 5.5)
  local function help(kind, S, back, speed)
    local m = world(net)
    local d = put(m, net, 400, 1, 15, kind)
    d.real, m.move = false, m.move
    m.chaseTime = 100
    local me = S.things[1]
    me.y = 400 - back
    local room, mode = 99, nil
    local dt = 1 / 60
    for _ = 1, 60 * 9 do
      for _, t in ipairs(S.things) do t.x, t.y = t.x + t.dx * t.speed * dt, t.y + t.dy * t.speed * dt end
      d.real = true m:update(dt, S) m:move(d, dt)
      if d.mode == 'block' or d.mode == 'guard' then mode = d.mode end
      if d.mode == 'block' and me.y < d.y + 5 then room = min(room, max(5.5 - (d.lat + 0.93), d.lat - 0.93 + 5.5)) end
      if S.chase then m.chaseTime = max(m.chaseTime, 100) end
    end
    return mode, room
  end
  local mode, room = help('helper', {things = {car('me', 1, 0, 0, 1, 40)}, chase = true, heat = 4}, 170)
  check(mode == 'block' and room >= minds.PASS - 0.01, string.format('a helper gets in the way and leaves %.1f m', room))
  check(help('calm', {things = {car('me', 1, 0, 0, 1, 40)}, chase = true, heat = 4}, 170) ~= 'block', 'others do not')
  local cop = car('cop', 1, 340, 0, 1, 30, true)
  check(help('fan', {things = {car('me', 1, 0, 0, 1, 40), cop}, chase = true}, -40) == 'guard', 'a fan drifts into the way of a police car once the player is past')
end

print('Coming and going')
local function b(x, y, dx, dy, v) return {x = x, y = y, dx = dx, dy = dy, length = 4.6, width = 1.9, v = v or 0} end
check(crowds.touch(b(0, 0, 0, 1), b(1.5, 3, 0, 1), 0, 0) and not crowds.touch(b(0, 0, 0, 1), b(2.2, 0, 0, 1), 0, 0) and crowds.touch(b(0, 0, 0, 1), b(2.2, 0, 1, 0), 0, 0), 'who touches whom, also across')
check(crowds.touch(b(0, 0, 0, 1, 55), b(0, 22, 0, -1, 20), 0.35, 0.3) and not crowds.touch(b(0, 0, 0, 1, 55), b(3, 22, 0, -1, 20), 0.35, 0.3) and not crowds.touch(b(0, 0, 0, 1, 55), b(0, 60, 0, -1, 20), 0.35, 0.3), 'and a moment later: head-on yes, in the other lane no')
check(crowds.density(10, true) == 1 and crowds.density(55, true) < 0.7 and crowds.density(55, true) > 0.6 and crowds.density(10, true, 0.5) == 0.5, 'fewer of them at 200 km/h in a chase')

local function grid(space, n, limit) -- roads both ways, space metres apart
  local nodes, links = {}, {}
  for i = 0, n do for k = 0, n do
    nodes[i .. '_' .. k] = {i * space, k * space, 4.5}
    if i > 0 then links[#links + 1] = {(i - 1) .. '_' .. k, i .. '_' .. k, '-+', limit} end
    if k > 0 then links[#links + 1] = {i .. '_' .. (k - 1), i .. '_' .. k, '-+', limit} end
  end end
  return network(nodes, links)
end

local function city(net, around) -- everybody on the map
  local m = world(net, dice)
  local c = crowds.new(net, m, dice)
  local n = c:size(around)
  for i = 1, n do
    local e, s, lane = c:place(nil, nil, nil, nil, 30)
    c:add(e, s, lane, SIZE, i % 14 == 0 and 'racer' or i % 29 == 0 and 'patrol' or 'civil', i % 28 == 0)
  end
  return m, c, n
end

print('Ten minutes on a big map')
do
  local net = grid(500, 12, 22)
  local m, c, n = city(net, 110)
  check(n == 1000 and c.count == 1000, string.format('%d drivers on %.0f km of road', n, c.metres / 1000))
  local me = car('me', 1502, 1500, 0, 1, 28)
  local S = {me = me, things = {me}, chase = false}
  local came, went, most, nearby, looks, farCost = 1e9, 1e9, 0, 0, 0, 0
  local function dist(d) return sqrt((d.x - me.x) ^ 2 + (d.y - me.y) ^ 2) end
  local function near(d, must) -- stands in for traffic.lua: they get a copy
    if not must and #m.drivers >= 110 then return false end
    c:wake(d)
    came = min(came, dist(d))
    return true
  end
  c:fill(S, 40, nil, near)
  local filled, least = #m.drivers, 1e9
  for _, d in ipairs(m.drivers) do least = min(least, dist(d)) end
  check(least >= 40 and filled > 40, string.format('at the start %d are around at once, nobody closer than %.0f m', filled, least))
  came = 1e9
  local keys = {}
  for k in pairs(c.all) do keys[k] = true end
  local dt, way, dir = 1 / 20, {{0, 1}, {1, 0}, {0, -1}, {-1, 0}}, 1
  for f = 1, 600 / dt do
    me.speed = 28 + 33 * (0.5 - 0.5 * math.cos(f * dt / 40)) -- 100 to 220 km/h
    me.x, me.y = me.x + me.dx * me.speed * dt, me.y + me.dy * me.speed * dt
    if me.x > 5000 or me.x < 1000 or me.y > 5000 or me.y < 1000 then -- round the map
      me.x, me.y = max(1000, min(5000, me.x)), max(1000, min(5000, me.y))
      dir = dir % 4 + 1
      me.dx, me.dy = way[dir][1], way[dir][2]
    end
    m:update(dt, S)
    local t0 = os.clock()
    c:look(me, dt)
    c:run(S, dt, near)
    c:tide(S, dt)
    farCost = farCost + os.clock() - t0
    for i = #m.drivers, 1, -1 do
      local d = m.drivers[i]
      local r = dist(d)
      if r > crowds.SLEEP then went = min(went, r) c:sleep(d) end
      if r < 700 then nearby = nearby + 1 end
    end
    looks, most = looks + 1, max(most, #m.drivers)
  end
  local same, sum = 0, 0
  for k in pairs(c.all) do sum = sum + 1 if keys[k] then same = same + 1 end end
  check(came >= 700, string.format('100 to 220 km/h: the nearest one appeared at %.0f m', came))
  check(went >= 700, string.format('the nearest one vanished at %.0f m', went))
  check(sum == 1000 and same == 1000 and #c.far + #m.drivers == 1000, 'still the same 1000 drivers with the same keys')
  check(nearby / looks > 25, string.format('%.0f of them within 700 m on average, at most %d awake', nearby / looks, most))
  check(farCost / looks < 0.0005, string.format('those far away cost %.3f ms per frame, for %d drivers', farCost / looks * 1000, #c.far))
end

print('In a town')
do
  local net = grid(120, 9, 14)
  local m, c, n = city(net, 60)
  local me = car('me', 482, 482, 0, 1, 0)
  local S = {me = me, things = {me}, chase = false}
  local function near(d, must) if not must and #m.drivers >= 60 then return false end c:wake(d) return true end
  c:fill(S, 40, nil, near)
  check(#m.drivers >= 40, string.format('a small map: %d drivers, %d around, the others are at home', n, #m.drivers))
  local touched, from = {}, {}
  for _, d in ipairs(m.drivers) do from[d] = d.odo end
  run(m, S, 90, function(t)
    if floor(t * 60) % 6 == 0 then for i, p in ipairs(m.drivers) do for k = i + 1, #m.drivers do local q = m.drivers[k]
      if (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 < 1.75 ^ 2 then touched[p.n * 1000 + q.n] = true end end end end end)
  local met = 0 for _ in pairs(touched) do met = met + 1 end
  local moving, all = 0, #m.drivers for _, d in ipairs(m.drivers) do if d.odo - (from[d] or 0) > 200 then moving = moving + 1 end end
  check(met <= 3, string.format('90 s in town with %d of them: %d pairs touched', all, met))
  check(moving >= all * 0.7, string.format('%d of %d got further than 200 m', moving, all))
end

print('200 km/h')
do
  local net = straight('-+', 22, false, 4.5)
  local worst, shut, cars, two, met = 99, 0, 0, 0, {}
  for round = 1, 25 do
    local m = world(net, dice)
    for y = 250, 2900, 100 do -- ten per km, some more to be hard
      if dice() < 0.55 then put(m, net, y + dice() * 40, 1, 18, nil) end
      if dice() < 0.55 then put(m, net, y + dice() * 40, -1, 18, nil) end
    end
    local me = car('me', 0, 50, 0, 1, 56)
    run(m, {me = me, things = {me}, chase = true}, 52, function()
      local l, r, spots = -4.5, 4.5, {} -- the widest gap in the road where the player is
      for _, d in ipairs(m.drivers) do if d.x and abs(d.y - me.y) < 6 then spots[#spots + 1] = d.x if not met[d] then met[d] = true cars = cars + 1 end end end
      if #spots > 1 then two = two + 1 end
      if #spots > 0 then
        table.sort(spots)
        local widest, at = 0, l
        for _, x in ipairs(spots) do widest = max(widest, x - 0.93 - at) at = max(at, x + 0.93) end
        widest = max(widest, r - at)
        worst = min(worst, widest)
        if widest < 2.3 then shut = shut + 1 end
      end
      return me.y > 2900
    end)
  end
  check(cars > 100 and shut == 0, string.format('%d cars met on 25 runs of 3 km: the road was shut in %d frames (two beside each other in %d), the tightest gap was %.1f m', cars, shut, two, worst))
end

print('The way to somewhere')
do
  local routes = lib('trafficroute')
  local net = grid(500, 12, 22)
  local from, goal = piece(net, 2, 250, 0, 1), piece(net, 5998, 5750, 0, 1)
  local search, list, steps, t0 = routes.new(from, goal), nil, 0, os.clock()
  repeat list = search:run(300) steps = steps + 1 until list ~= nil
  local metres, joined, last = 0, true, from
  for _, e in ipairs(list or {}) do metres, joined, last = metres + e.len, joined and e.a == last.b, e end
  check(list and (last == goal or last == goal.back) and joined and metres < 12500, string.format('a way of %.1f km over %d pieces in %d small steps, %.1f ms', metres / 1000, #(list or {}), steps, (os.clock() - t0) * 1000))
  local islands = network({a = {0, 0}, b = {0, 100}, c = {500, 0}, d = {500, 100}}, {{'a', 'b'}, {'c', 'd'}})
  check(routes.new(piece(islands, 0, 50, 0, 1), piece(islands, 500, 50, 0, 1)):run(1000) == false, 'no way: it says so')
  for _, awake in ipairs({true, false}) do -- with the player around, and far away from them
    local m = world(net, dice)
    local c = crowds.new(net, m, dice)
    c:size(60)
    local d = c:add(from, 100, 1, SIZE, 'civil')
    local me = car('me', 0, awake and 100 or -20000, 0, 1, 0)
    local S = {me = me, things = {me}, chase = false}
    if awake then c:wake(d) end
    d.boost, d.urgent, d.rush = 1.5, true, true
    local took = m:follow(d, from, list, {e = last, s = 200})
    local done, t = nil, 0
    for _ = 1, 900 / 0.05 do
      t = t + 0.05
      if awake then me.x, me.y = d.x or 0, (d.y or 0) - 300 end
      m:update(0.05, S)
      c:run(S, 0.05, function() return false end)
      done = m.arrived[1]
      if done then break end
    end
    check(took and done == d and d.mode == 'wait' and d.e == last and abs(d.s - 200) < 15, string.format('%s: there after %.0f s', awake and 'with the player around' or 'far away', t))
    m:resume(d)
    check(d.mode == 'drive' and not d.goal and not d.boost, 'and drives on')
  end
end

print('Racers and people who stand there')
do
  local net = straight('-+', 22, false, 4.5)
  local m = world(net)
  local e, s = piece(net, 2, 50, 0, 1)
  local wild = m:add(e, s, 1, 25, SIZE, nil, 'racer', true)
  local slow = put(m, net, 250, 1, 15, 'calm')
  slow.pace = 0.7
  local me = car('me', 0, -500, 0, 1, 0)
  local S = {me = me, things = {me}, chase = false}
  local top, hit = 0, false
  run(m, S, 40, function() top = max(top, wild.v) if wild.x and abs(wild.x - slow.x) < 1.7 and abs(wild.y - slow.y) < 4.4 then hit = true end end)
  check(top > 28 and top < 45, string.format('a wild racer goes up to %.0f km/h where 79 are allowed', top * 3.6))
  check(wild.y > slow.y + 20 and not hit, 'and overtakes without touching')
  m = world(net)
  e, s = piece(net, 2, 550, 0, 1)
  local parked = m:add(e, s, 1, 0, SIZE, nil, 'actor')
  parked.mode, parked.till, parked.lat, parked.latWant = 'park', 1e9, 2.2, 2.2
  parked.x, parked.y, parked.z, parked.hx, parked.hy = 2.2, 550, 0, 0, 1
  local d = put(m, net, 420, 1, 15, 'calm')
  local touched = false
  run(m, S, 60, function() if d.x and abs(d.x - parked.x) < 1.7 and abs(d.y - parked.y) < 4.4 then touched = true end end)
  check(d.y > 600 and not touched and parked.y == 550, 'others drive round somebody who stands in the lane')
  m = world(net)
  local drunk = put(m, net, 50, 1, 15, 'calm')
  drunk.drunk = true
  local lo, hi = 99, -99
  run(m, S, 40, function(t) if t > 5 then lo, hi = min(lo, drunk.lat), max(hi, drunk.lat) end end)
  check(hi - lo > 1.2, string.format('a drunk one needs %.1f m more of the road', hi - lo))
  m = world(net)
  local loud, quiet = put(m, net, 50, 1, 25, 'calm'), put(m, net, 160, 1, 12, 'calm')
  loud.siren, loud.urgent = true, true
  local moved = false
  run(m, S, 12, function() moved = moved or quiet.mode == 'pull' end)
  check(moved, 'they pull over for a police car of the traffic with its siren on')
end

print('Somebody turns round')
do
  local function scene(gap, behind)
    local net = straight(nil, 22, nil, 4)
    local m = world(net)
    local one = put(m, net, 1500, 1, 0, 'calm') -- a real car: the game moves it, here it only stands across the road
    m:update(1 / 60, {things = {}})
    one.real = true m:turnBack(one)
    local x, y = one.turnX, one.turnY
    local he = put(m, net, 1500 + gap, -1, gap > 30 and 14 or 0, 'calm')
    local next_ = behind and put(m, net, 1500 + gap + behind, -1, 0, 'calm') or nil
    m:update(1 / 60, {things = {}}) local least, back0 = 99, he.y
    run(m, {things = {}}, 9, function() one.x, one.y, one.v, one.turnTill = 0, 1500, 0, 1e9 least = min(least, he.y - 2.3 - 1500) end)
    return least, he.y - 2.3 - 1500, he.y - back0, next_ and next_.y or 0, one.turnWay
  end
  local least, stands_ = scene(60)
  check(least > 6, string.format('who comes towards him stops %.1f m before him and stays there: %.1f m', least, stands_))
  local _, now, moved = scene(8)
  check(moved > 1.5 and now > 7, string.format('who stands too close backs up %.1f m and leaves %.1f m', moved, now))
  local _, now2, moved2, behind = scene(8, 7)
  check(moved2 > 1 and behind > 1515.5, string.format('with somebody right behind him they both back up: %.1f m, now %.1f m', moved2, now2))
end

print('Nobody blocks the road for ever')
do
  -- something stands in the lane, queues from both sides, wild racers in them. kind of thing: a car of the police, somebody of an event, two of them, one in the middle
  local worst, jams, backed, through, touched, total, sent, far, long = 0, 0, 0, 0, 0, 0, 0, 0, 0
  for try = 1, 24 do
    local net = straight(nil, 22, nil, try % 3 == 0 and 5 or 4)
    local m = world(net, dice)
    local S, what = {things = {}}, try % 4
    if what == 0 then S.things[1] = car('cop', 2, 1500, 0, 1, 0)
    elseif what == 3 then S.things[1] = car('car', 0, 1500, 0, 1, 0)
    else
      for i = 1, what do local p = put(m, net, 1500 + i * 7, 1, 0, 'calm') p.mode, p.till, p.slow, p.v, p.role = 'park', 1e9, 0, 0, 'actor' end
    end
    local list, passed = {}, 0
    for i = 1, 14 do
      local wild = i == 3 or i == 6 or try > 12 and i == 9
      for _, dir in ipairs({1, -1}) do
        local e, s = piece(net, 0, 1500 - dir * (20 + i * 9), 0, dir)
        list[#list + 1] = m:add(e, s, 1, 0, SIZE, 'calm', wild and 'racer' or 'civil', wild)
        list[#list].way = dir
      end
    end
    local stood, most = {}, 0
    run(m, S, 240, function()
      for i, d in ipairs(list) do
        if d.x and not d.gone then
          if (d.y - 1500) * d.way > 25 and not d.past then d.past, through = true, through + 1 end
          stood[i] = abs(d.v) < 0.3 and d.y > 60 and d.y < 2940 and (stood[i] or 0) + 1 / 60 or 0
          most = max(most, stood[i])
          if d.backing then
            if not d.from then backed, d.from, d.since2 = backed + 1, d.odo, m.time end
            far, long = max(far, d.from - d.odo), max(long, m.time - d.since2)
          else d.from = nil if d.v < -0.01 then far = 99 end end
          if d.hopeless then sent = sent + 1 m:remove(d) end -- as traffic.lua does it when nobody sees that
        end
      end
      if m.frame % 30 == 0 then
        for i, a in ipairs(m.drivers) do for k = i + 1, #m.drivers do local b = m.drivers[k]
          if a.x and b.x and abs(a.y - b.y) < 4 and abs(a.x - b.x) < 1.5 and a.y > 60 and a.y < 2940 then touched = touched + 1 if os.getenv('SHOW') then print(try, m.time, a.y, a.x, a.hy, a.v, a.role, a.mode, b.y, b.x, b.hy, b.v, b.role, b.mode) end end end end
      end
    end)
    total, worst = total + #list, max(worst, most)
    if most > 60 then jams = jams + 1 end
  end
  check(jams == 0, string.format('24 times: nobody stands longer than %.0f s, %d jams, %d times one went back: %.1f m and %.1f s at most', worst, jams, backed, far, long))
  check(far < 9 and long < 8.1, 'nobody drives backwards for long')
  check(through >= total * 0.97 and sent <= total * 0.03 and touched <= 3, string.format('%d of %d got past, %d had to be sent somewhere else, %d looks at two in one place', through, total, sent, touched))
  -- two who have met nose to nose beside full lanes, as it was found
  local net = straight(nil, 22, nil, 4.5)
  local m = world(net, dice)
  local a, b = put(m, net, 1495, 1, 0), put(m, net, 1501.5, -1, 0)
  for i = 0, 5 do put(m, net, 1500 - i * 8, 1, 0) put(m, net, 1497 + i * 8, -1, 0) end
  for _, d in ipairs({a, b}) do d.role, d.wild, d.lat, d.latWant, d.side, d.round, d.push = 'racer', true, 0.15, 0.15, 0.15, 50, 3 end
  local free = run(m, {things = {}}, 90, function() return a.y > 1600 and b.y < 1400 end)
  check(free, string.format('two nose to nose: free after %.0f s', free or 90))
end

print('The shape of a car')
do
  local function box(shape, name, material, x0, x1, y0, y1, z0, z1, n)
    local p, q, index = {}, {}, {}
    for i = 0, n do for k = 0, n do
      for side = 0, 1 do p[#p + 1] = {x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * k / n, side == 0 and z0 or z1} q[#q + 1] = {0, 0, side == 0 and -1 or 1} end
      if i > 0 and k > 0 then for side = 0, 1 do
        local a, b, c, d = ((i - 1) * (n + 1) + k - 1) * 2 + side, (i * (n + 1) + k - 1) * 2 + side, (i * (n + 1) + k) * 2 + side, ((i - 1) * (n + 1) + k) * 2 + side
        for _, v in ipairs({a, b, c, a, c, d}) do index[#index + 1] = v end
      end end
    end end
    shapes.add(shape, {pos = function(i) return unpack(p[i + 1]) end, normal = function(i) return unpack(q[i + 1]) end, uv = function() return 0.25, 0.75 end, index = function(k) return index[k + 1] end}, name, material, 0, #index)
  end
  local s = shapes.new()
  box(s, 'traffic_covet_body', 'traffic_paint', -0.9, 0.9, -2.5, 1.7, 0.3, 1.4, 24)
  box(s, 'traffic_covet_suspension_F', 'traffic_main', -9, 9, -9, 9, -9, 9, 2)
  for _, y in ipairs({-1.8, 1}) do box(s, 'traffic_covet_tires_01a', 'traffic_wheels', -0.9, 0.9, y - 0.3, y + 0.3, -0.05, 0.6, 6) end
  check(shapes.agreement(s) > 0.99, 'the normals fit the triangles')
  local info, why = shapes.finish(s)
  check(info and abs(info.length - 4.2) < 0.01 and abs(info.width - 1.8) < 0.01 and abs(info.up - 0.05) < 0.01, 'measured: ' .. (info and string.format('%.1f x %.1f x %.1f m', info.length, info.width, info.height) or why))
  local text, counts = shapes.text(s, function(n) return n == 'traffic_paint' and 'bfs_traffic_paint' or n end)
  check(counts[1] > counts[2] * 0.99 and counts[2] >= counts[3] and counts[3] > counts[4] and counts[4] >= 4, string.format('four steps: %d, %d, %d, %d triangles', counts[1], counts[2], counts[3], counts[4]))
  do -- rims are no part of the skin: each is a prop with its own place. A tyre without one gets a plain cap, nobody drives on hollow wheels
    local w = shapes.new()
    box(w, 'traffic_covet_body', 'traffic_paint', -0.9, 0.9, -2.5, 1.7, 0.3, 1.4, 24)
    for _, x in ipairs({-0.8, 0.8}) do for _, y in ipairs({-1.8, 1}) do box(w, 'traffic_covet_tires_01a', 'traffic_wheels', x - 0.1, x + 0.1, y - 0.3, y + 0.3, 0, 0.6, 6) end end
    local p, index = {}, {}
    for i = 0, 23 do p[i] = {math.cos(i / 12 * math.pi) * 0.2, i % 2 * 0.1 - 0.05, math.sin(i / 12 * math.pi) * 0.2} end -- lies flat on its side: has to be turned
    for i = 0, 21 do for k = 0, 2 do index[#index + 1] = i + k end end
    local rim = {count = 24, pos = function(i) return p[i][1], p[i][2], p[i][3] end, normal = function() return 0, 1, 0 end, uv = function() return 0, 0 end, index = function(k) return index[k + 1] end}
    local turns = {function(a, b, c) return a, b, c end, function(a, b, c) return b, a, c end}
    local before = w.triangles
    local put = shapes.addProp(w, rim, 'traffic_covet_wheels_01a', {{'traffic_wheels', 0, #index}}, turns, 0.78, 1.05, 0.32)
    local lamp = shapes.addProp(w, rim, 'traffic_covet_needle', {{'traffic_wheels', 0, #index}}, turns, 0.78, 1.05, 0.32)
    check(#w.wheels == 4 and put and not lamp and w.triangles > before, 'a rim is put into its tyre, a needle is not')
    check(shapes.closeWheels(w) == 3, 'the three tyres without a rim are closed')
  end
  -- as the game reads it: the number at the end of a node's name is the size, and '_' or '-' in front of it makes it negative: never drawn
  local sizes, negative = {}, 0
  for name in text:gmatch('<node id="([^"]+)"') do
    local sign, number = name:match('([%-_]?)(%d+)$')
    if number then sizes[tonumber(number)] = true if sign ~= '' then negative = negative + 1 end end
  end
  check(negative == 0 and sizes[90] and sizes[38] and sizes[16] and sizes[3], 'every step has a size the game can use: ' .. negative .. ' are negative')
  local big = shapes.new(true)
  box(big, 'body', 'paint', -0.9, 0.9, -2.5, 1.7, 0.3, 1.4, 150)
  box(big, 'intake_big', 'engine', -0.3, 0.3, 1, 1.5, 0.5, 0.9, 30)
  check(big.triangles < 150 * 150 * 4 * 0.9 and not big.groups.engine, string.format('a complete car is made coarser as it is read: %d of %d triangles', big.triangles, 150 * 150 * 4))
  local opened, closed = 0, 0
  for _ in text:gmatch('<[a-zA-Z]') do opened = opened + 1 end
  for _ in text:gmatch('</') do closed = closed + 1 end
  for _ in text:gmatch('/>') do closed = closed + 1 end
  check(opened == closed and text:find('symbol="bfs_traffic_paint"', 1, true) and not text:find('nan') and not text:find('inf%s'), 'the file is well formed')
  local f = io.open(arg and arg[1] or 'nul', 'w') f:write(text) f:close()
  local wrong = shapes.new()
  box(wrong, 'body', 'traffic_paint', -0.9, 0.9, -2.5, 1.7, 0.3, 1.4, 24)
  check(select(2, shapes.finish(wrong)) == 'no wheels', 'something without wheels is refused')
end

print(string.format('\n%d ok, %d failed', good, bad))
if bad > 0 then error('failed', 0) end
