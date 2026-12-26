-- The policeman with the speed gun: lib/speedtrap.lua
local T = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/speedtrap.lua')
local n, bad = 0, 0
local function check(ok, what) n = n + 1 if not ok then bad = bad + 1 print('FAILED ' .. what) else print('  ok    ' .. what) end end
local dt = 0.2
local function new() local t = T.new(function() return 0.5 end) T.stand(t, 'k1', 0, 0, 0) return t end
-- drives past from y = -600. speed(time since the laser, distance) -> m/s; limit 25: too fast from 30 on
local function drive(t, speed, hidden)
  local me, news, at, since, v = {x = 0, y = -600, z = 0, speed = 0}, {}, {}, nil, nil
  for _ = 1, 400 do
    v = speed(since, me.y) me.speed = v me.y = me.y + v * dt
    if since then since = since + dt end
    local e = T.update(t, dt, me, v > 30, not (hidden and hidden(me.y)))
    if e then news[#news + 1] = e at[e] = {since or 0, math.abs(me.y)} if e == 'laser' then since = 0 end end
    if e == 'gone' or me.y > 1400 then break end
  end
  return table.concat(news, ' '), at
end
local s, at = drive(new(), function() return 45 end)
check(s == 'laser caught gone', 'too fast all the time: ' .. s)
check(at.laser[2] <= 250 and at.laser[2] > 215, string.format('measured from %.0f m', at.laser[2]))
check(at.caught[1] >= 2.9 and at.caught[1] <= 3.3, string.format('and %.1f s to slow down', at.caught[1]))
s, at = drive(new(), function(t) return t and math.max(27, 45 - 7 * t) or 45 end)
check(s == 'laser clear gone', 'brakes in time: ' .. s)
s = drive(new(), function() return 28 end) check(s == 'gone', 'as fast as allowed: ' .. s)
s, at = drive(new(), function(t) return t and math.max(27, 70 - 8 * t) or 70 end)
check(s == 'laser caught gone' and at.caught[1] <= 3.3, 'from 250 km/h even the best brakes are too late, 3 s are 3 s: ' .. s)
s = drive(new(), function(t) return t and math.max(40, 70 - 8 * t) or 70 end) check(s == 'laser caught gone', 'brakes, but not enough: ' .. s)
s = drive(new(), function() return 45 end, function(y) return y > -200 end) check(s == 'laser lost gone', 'a hill in between: ' .. s)
s = drive(new(), function() return 45 end, function(y) return y > -230 and y < -200 end) check(s == 'laser caught gone', 'a tree in between changes nothing: ' .. s)
do -- the unmarked car that hides
  local t = T.new(function() return 0.5 end) T.stand(t, 'h1', 0, 0, 0, true)
  check(T.secret(t, 'h1') and not T.secret(t, 'x') and T.decides(t, 'h1'), 'hidden: nobody knows of it') local news, at = drive(t, function() return 45 end)
  check(news == 'laser caught gone' and at.laser[2] <= 150 and at.caught[1] <= 3.3, string.format('it measures late, from %.0f m', at.laser[2])) check(not T.secret(t, 'h1'), 'and then it is no secret any more')
  t = T.new(function() return 0.5 end) T.stand(t, 'h1', 0, 0, 0, true) check(drive(t, function() return 28 end) == 'gone' and T.secret(t, 'h1') == false or t.shown == false, 'who drives properly never hears of it')
  t = T.new(math.random) local hides, open = 0, 0 for _ = 1, 400 do T.away(t) if t.hide then hides = hides + 1 else open = open + 1 end end check(hides > 140 and open > 140 and t.phase == 'none' and not t.hidden, 'one or the other, never both: ' .. hides .. ' hidden, ' .. open .. ' beside the road')
end
do -- when, and how often
  local t, tries, time, first = T.new(math.random), 0, 0, nil
  for _ = 1, 60 * 20 do time = time + 0.05 if T.wants(t, 0.05, false) then error('not now') end end
  check(tries == 0, 'never in a bad moment')
  t = T.new(function() return 0 end) time = 0
  while not T.wants(t, 0.05, true) do time = time + 0.05 end
  check(math.abs(time - T.FIRST[1]) < 1, 'the first after ' .. math.floor(time) .. ' s')
  for _ = 1, 200 do if T.wants(t, 0.05, true) then tries = tries + 1 end end check(tries <= 7, 'looks for a place ' .. tries .. ' times in 10 s')
  T.stand(t, 'a', 0, 0, 0) check(T.decides(t, 'a') and not T.decides(t, 'b') and not T.wants(t, 999, true), 'one at a time, and he decides himself')
  T.away(t) time = 0 while not T.wants(t, 0.05, true) do time = time + 0.05 end check(time >= T.EVERY[1] - 1, 'the next after ' .. math.floor(time) .. ' s')
end
do local t, e = new(), nil for i = 1, 2000 do e = T.update(t, dt, {x = 0, y = -600, z = 0, speed = 0}, false, false) if e then check(e == 'gone' and i * dt >= T.STAY, 'nobody comes: he leaves after ' .. i * dt .. ' s') break end end end
do
  local t, me = new(), {x = 0, y = -240, z = 0, speed = 45} for _ = 1, 100 do T.update(t, dt, me, true, true) end
  if jit then jit.off() end collectgarbage() collectgarbage('stop') local k = collectgarbage('count') for i = 1, 5000 do t.phase, t.left = 'laser', 3 T.update(t, dt, me, true, true) end
  k = collectgarbage('count') - k collectgarbage('restart') check(k < 1, string.format('no garbage: %.2f KB', k))
end
print(string.format('%d ok, %d failed', n - bad, bad)) if bad > 0 then error('speedtrap_test failed') end
