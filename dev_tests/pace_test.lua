-- lib/pace.lua: does it thin out when the computer cannot keep up, come back when it can, and not go up and down all the time?
package.path = (os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/?.lua;' .. package.path
local pace = require('beamforspeed/lib/pace')
local crowd = nil
local bad; local function check(n, c) print((c and 'ok    ' or 'FAIL  ') .. n) bad = bad or not c end
local function run(p, seconds, fps) -- fps: number or function(ease, time). Returns the steps
  local t, steps = 0, {}
  while t < seconds do local f = type(fps) == 'function' and fps(p.ease, t) or fps; local s = pace.update(p, 1 / f, false); if s then steps[#steps + 1] = {t, s} end t = t + 1 / f end
  return steps
end
local p = pace.new(); check('a fast computer keeps everything', #run(p, 600, 60) == 0 and p.ease == 0)
p = pace.new(); check('50 frames per second are fine too', #run(p, 600, 50) == 0)
p = pace.new(); local s = run(p, 60, 32); check(string.format('the run of 23 Dec, 32 frames per second: everything thinned out after %.0f s', s[#s][1]), p.ease == 3 and s[#s][1] < 34 and s[1][1] >= 14)
s = run(p, 200, 60); check('it runs well again: step by step back to everything', p.ease == 0 and #s >= 1 and s[1][1] >= 8 and s[#s][1] < 60)
p = pace.new(); s = run(p, 1200, function(e) return ({[0] = 40, 57, 60, 60})[e] end)
check(string.format('one step is enough, but it needs it all the time: %d changes in 20 minutes', #s), #s <= 40 and #s >= 1)
local below = 0; p = pace.new(); run(p, 1200, function(e, t) if e == 0 then below = below + 1 / 40 end return e == 0 and 40 or 57 end)
check(string.format('and it is slow for %.0f s of 1200', below), below < 120)
p = pace.new(); for _ = 1, 200 do pace.update(p, 0.3, true) pace.update(p, 2, false) end check('the menu and loading do not count', p.ease == 0 and not p.fps)
p = pace.new(); run(p, 61, 40); local a, w = pace.report(p); check('the report for the log', a and math.abs(a - 40) < 1 and math.abs(w - 40) < 1 and not pace.report(p))
for i = 1, 3 do check('step ' .. i .. ' is less than the one before', pace.TRAFFIC[i] < pace.TRAFFIC[i - 1] and pace.POLICE[i] < (i > 1 and pace.POLICE[i - 1] or 10)) end
do -- held at a number of frames on purpose: that is not a slow computer
  local function capped(cap, fps) local q = pace.new() for _ = 1, 90 * fps do pace.update(q, 1 / fps, false, cap) end return q.ease end
  check('the player holds it at 30: 30 is all there can be', capped(30, 30) == 0)
  check('held at 30 and only 20 come: that is slow', capped(30, 20) > 0)
  check('held at 60 and only 32 come: slow as well', capped(60, 32) > 0)
end
print('RESULT: ' .. (bad and 'FAILURES' or 'all ok'))
