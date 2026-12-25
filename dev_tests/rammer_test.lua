-- The heavy unit that comes head-on: it may change its lane once or twice, but not in the last moment. And nobody plans a box when nobody is near.
package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local base = 'policecommand/lib/'
local rammer, roadnet, heat, tactics = require(base .. 'rammer'), require(base .. 'roadnet'), require(base .. 'heat'), require(base .. 'tactics')
local bad = 0
local function check(ok, text) print((ok and '  ok    ' or '  FAIL  ') .. text) if not ok then bad = bad + 1 end end
local function dice(...) local list, i = {...}, 0 return function() i = i % #list + 1 return list[i] end end
local function path(bend) -- it drives south, the suspect north
  local p = {}
  for y = 520, -420, -12 do p[#p + 1] = {bend and bend * math.sin(y / 120) or 0, y, 0} end
  return p
end
-- dodge(t, eta): where the suspect is across the road. Returns the job, how far apart they pass, and the most it moved sideways in a second
local function drive(random, dodge, bend, pair)
  local plan = {points = path(bend), most = 3.5, starts = {{shift = 0}, pair and {shift = 2} or nil}}
  local solo = rammer.job(plan, 1, nil, random)
  local u, sus = {x = 0, y = 500, dx = 0, dy = -1, speed = 40}, {x = 0, y = 0, dx = 0, dy = 1, speed = 45}
  local t, dt, last, side, late = 0, 1 / 60, nil, 0, 0
  while t < 9 and not solo.passed do
    local d = solo.line:advance(u.x, u.y)
    sus.y = sus.y + sus.speed * dt
    sus.x = (bend and bend * math.sin(sus.y / 120) or 0) + dodge(t, solo.eta or 9)
    local before = solo.want
    rammer.update(solo, u, sus, dt)
    local shift = rammer.steer(solo, sus, dt)
    if solo.want ~= before and solo.eta < rammer.LAST then late = late + 1 end
    if last then side = math.max(side, math.abs(shift - last) / dt) end
    last = shift
    local x, y, _, dx, dy = solo.line:at(d + 40 * dt)
    u.x, u.y, u.dx, u.dy = x + dy * shift, y - dx * shift, dx, dy
    t = t + dt
  end
  return solo, math.abs(sus.x - u.x), side, late
end
print('The rammer')
local early = function(t) return t > 0.8 and 3 or 0 end
local solo, apart, side, late = drive(dice(0.5), early)
check(solo.passed and solo.changed == 1 and apart < 0.9, string.format('the suspect changes the lane early: it comes along, %.1f m apart', apart))
check(side < 3.5 and late == 0, string.format('it moves over with %.1f m/s, never in the last moment', side))
solo, apart = drive(dice(0.5), function(_, eta) return eta < 1.2 and 3 or 0 end)
check((solo.changed or 0) == 0 and apart > 2.5, string.format('a late dodge: it goes past, %.1f m apart', apart))
solo, apart = drive(dice(0.1), early) check((solo.changed or 0) == 0 and apart > 2.5, 'sometimes it does not change at all')
solo = drive(dice(0.9), function(t) return math.floor(t / 0.9) % 2 == 0 and -3 or 3 end) check(solo.changed <= 2, 'zigzag: twice at most')
solo = drive(dice(0.5), early, nil, true) check((solo.changed or 0) == 0, 'a pair stays on its lanes')
solo, apart = drive(dice(0.5), early, 25) check(solo.changed == 1 and apart < 1.3, string.format('in bends too, %.1f m apart', apart))
solo = drive(dice(0.5), function(t) return t > 0.8 and 30 or 0 end) check(math.abs(solo.want) <= 3.5, 'it never leaves the road for it')

print('Heat')
local function chase(speed, events)
  local h, t = heat.new(3), 0
  while h.level < 10 and t < 3600 do
    t = t + 0.1
    heat.update(h, speed, 0, 0.1)
    if events and t % 60 < 0.1 then -- a hard minute: a wreck, a ram, a roadblock, ten touches
      heat.add(h, 2.5, 'wreck') heat.add(h, 2, 'roadblock')
      heat.ram(h, {x = 0, y = 0, vx = 0, vy = 12}, {x = 0, y = 4, dx = 0, dy = 1, speed = 0, name = 'A'})
      for _ = 1, 10 do heat.add(h, 0.1, 'contact') end
    end
  end
  return t / 60
end
local hard, fast = chase(35, true), chase(45)
check(hard > 4.5 and hard < 9, string.format('heat 3 to 10 in a hard chase: %.1f minutes', hard))
check(fast > 8 and fast < 15, string.format('only by driving fast: %.1f minutes', fast))

print('Nobody near')
local near = tactics.new(10, dice(0.5))
for k, v in pairs({units = {{x = 0, y = -400}, {x = 0, y = 300, solo = {job = 'post'}}}, suspectAt = {x = 0, y = 0}}) do near[k] = v end
check(near:somebodyClose() == false, 'one is 400 m behind, one waits up the road: nobody is near')
local said = 0
near.sayOnce, near.leader, near.plays, near.play = function() said = said + 1 end, function() end, {}, 'chase'
near.fury, near.random = 1, dice(0.5)
near:decide({x = 0, y = 0, speed = 30}) check(near.play == 'chase' and said == 0, 'no box is planned, nothing is said')
near:setPlay('pin', 'Surround it') check(said == 0, 'and nobody says "Surround it"')
near.units[1].y = -30 near:decide({x = 0, y = 0, speed = 30}) check(near.play == 'box' and said == 1, 'one is there: "Set up the box"')
if bad > 0 then error(bad .. ' checks failed') end
