-- When does a police car count as stuck, when is it free again, when is it given up on. Usage: fitness_test.lua   env MOD = another version
package.path = (os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/policecommand/lib/?.lua;' .. package.path
local Fit = require('fitness')
local bad = false
local function check(name, ok) print((ok and 'ok    ' or 'FAIL  ') .. name) bad = bad or not ok end
-- speed(t) m/s, turn: radius of a circle or nil. Returns when it became stuck, was free again, was given up on
local function drive(seconds, speed, radius)
  local f, x, y, h, r, was = Fit.new(), 0, 0, 0, {}, false
  for i = 1, seconds * 20 do
    local t, v = i / 20, speed(i / 20)
    if radius then h = h + v / radius / 20 end
    x, y = x + math.sin(h) * v / 20, y + math.cos(h) * v / 20
    Fit.update(f, x, y, 30, false, 1 / 20)
    if f.struggling and not was then r.stuck = r.stuck or t elseif was and not f.struggling then r.free = r.free or t end
    if f.finished and not r.done then r.done = t end
    was = f.struggling
  end
  return r
end
local r = drive(60, function() return 0 end)
check(string.format('standing still: stuck after %.0f s, given up on after %.0f s', r.stuck or 99, r.done or 99), r.stuck and r.stuck < 20 and r.done and r.done > 26 and r.done < 36)
r = drive(60, function(t) return t < 18 and 0 or math.min(30, (t - 18) * 4) end)
check(string.format('gets loose after 18 s: free again %.1f s later', (r.free or 99) - 18), r.free and r.free - 18 < 4 and not r.done)
r = drive(60, function(t) return t % 2 < 1 and 1.5 or -1.5 end)
check(string.format('rocks back and forth: given up on after %.0f s', r.done or 99), r.done and r.done > 26 and r.done < 42)
r = drive(90, function() return 7 end, 7)
check(string.format('drives in circles: given up on after %.0f s', r.done or 99), r.done and r.done < 75)
r = drive(60, function() return 25 end)
check('drives normally: never stuck', not r.stuck and not r.done)
-- speed(t), given(t): a car that has clear road and does not get faster is broken
local function limp(seconds, speed, given)
  local f, y, r = Fit.new(), 0, {}
  for i = 1, seconds * 20 do
    local t = i / 20; local v = speed(t); y = y + v / 20
    Fit.update(f, 0, y, given(t) or v, false, 1 / 20, v, given(t))
    if f.lame then r.lame = r.lame or t end
    if f.finished then r.done = r.done or t end
  end
  return r
end
r = limp(40, function(t) return 13 + 2 * math.sin(t) end, function() return 40 end)
check(string.format('crippled, 47 km/h with full throttle: the others go past after %.0f s, out after %.0f s', r.lame or 99, r.done or 99), r.lame and r.lame < 12 and r.done and r.done < 17)
r = limp(40, function(t) return 13 end, function() return 14 end); check('held up behind somebody: not its fault', not r.lame)
r = limp(40, function(t) return math.min(40, t * 1.2) end, function() return 45 end); check('a slow one that still gains speed: fine', not r.lame and not r.done)
r = limp(40, function(t) return 13 end, function(t) return nil end); check('manoeuvring: not judged', not r.lame)
r = limp(60, function(t) return math.abs(12 * math.sin(t / 3)) end, function(t) return math.cos(t / 3) * math.sin(t / 3) > 0 and 25 or 5 end); check('stop and go: fine', not r.done)
print(bad and 'RESULT: FAILURES' or 'RESULT: all ok')
