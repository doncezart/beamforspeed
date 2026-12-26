-- The radar detector: lib/detector.lua
local D = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/detector.lua')
local n, bad = 0, 0
local function check(ok, what) n = n + 1 if not ok then bad = bad + 1 print('FAILED ' .. what) else print('  ok    ' .. what) end end
-- kind(time) -> kind, distance, left. Returns the beeps {time, sound, level}
local function play(d, seconds, what)
  local beeps, time, look = {}, 0, 0
  while time < seconds do
    time, look = time + 1 / 60, look - 1 / 60
    if look <= 0 then look = 0.2 local k, dist, left = what(time) D.see(d, k, dist, nil, left, 'Speeding') end
    local s = D.update(d, 1 / 60) if s then beeps[#beeps + 1] = {time, s, d.level} end
  end
  return beeps
end
local function gaps(b) local least, most = 9, 0 for i = 2, #b do local g = b[i][1] - b[i - 1][1] least, most = math.min(least, g), math.max(most, g) end return least, most end
check(#play(D.new(), 5, function() end) == 0, 'nothing there: silent')
local d = D.new() local b = play(d, 10, function(t) return 'patrol', 300 - 30 * t end)
local quicker = true for i = 3, #b do if b[i][1] - b[i - 1][1] > b[i - 1][1] - b[i - 2][1] + 0.035 then quicker = false end end
check(quicker and #b > 15, #b .. ' beeps on the way to a police car, always quicker')
local one = true for i = 1, #b do if b[i][2] ~= 'detector_laser' then one = false end end
check(one and b[2][1] - b[1][1] > 0.7 and b[#b][1] - b[#b - 1][1] < 0.3, string.format('one sound only, from every %.2f s to every %.2f s right at him', b[2][1] - b[1][1], b[#b][1] - b[#b - 1][1]))
local least = gaps(b) check(least >= 0.23, string.format('never closer together than %.2f s, the sound is 0.19 s long', least))
d = D.new() b = play(d, 12, function(t) if t % 1.2 < 0.6 then return 'patrol', 150 end end) local _, most = gaps(b)
check(d.on and most < 0.8 and D.show(d, 40, 20) == nil and D.beeps(d) > 0.3, 'trees in between do not switch it off')
d = D.new() b = play(d, 5, function(t) if t < 0.15 then return 'patrol', 100 end end) check(#b == 0, 'one short look is nothing')
d = D.new() b = play(d, 6, function(t) if t < 3 then return 'patrol', 100 end end) check(b[#b][1] < 4.3 and not d.on, string.format('quiet %.1f s after he slowed down', b[#b][1] - 3))
d = D.new() b = play(d, 3.4, function(t) return 'laser', 250 - 40 * t, 3.5 - t end) local lo, hi = gaps(b)
check(b[1][1] < 0.3 and b[1][2] == 'detector_laser' and lo >= 0.22, string.format('the speed gun: at once, every %.2f to %.2f s', hi, lo))
local o = D.show(d, 45, 22.2) check(o.kind == 'laser' and o.speed == 162 and o.limit == 80 and o.left and o.left < 0.5 and o.level > 0.5, string.format('display: %s level %.2f left %.1f', o.kind, o.level, o.left))
do -- a speed gun beside the road: to be seen all the way, silent as long as he drives properly
  local e, sounds, from, to, k = D.new(), 0, nil, nil, nil
  for i = 0, 1200 do local t = i / 60 local dist = math.abs(300 - 22 * t)
    if i % 12 == 0 then if dist < 300 then D.see(e, 'gun', dist, 300, nil, 'Speed gun', true) else D.see(e) end end
    if D.update(e, 1 / 60) then sounds = sounds + 1 end
    local p = D.show(e, 22, 22.2) if p then from, to, k = from or t, t, k or p.calm end
  end
  check(from and from < 1 and to > 19 and sounds == 0 and k, string.format('a speed gun beside the road: shown from %.1f to %.1f s, silent, calm', from or -1, to or -1))
  D.off(e) D.see(e, 'laser', 200, 300, 3, 'Slow') D.update(e, 0.1) D.clear(e, 'Slow enough. You can go') D.see(e) D.update(e, 0.1)
  local p = D.show(e, 22, 22.2) check(p and p.text == 'Slow enough. You can go' and p.calm and not p.left, 'let go: says so') local s = 0 for _ = 1, 240 do if D.update(e, 1 / 60) then s = s + 1 end end
  check(s == 0 and D.show(e, 22, 22.2) == nil, 'and is gone after a moment')
end
check(o == D.show(d, 45, 22.2), 'the same table') D.off(d) check(D.show(d, 45, 22) == nil and D.update(d, 0.1) == nil, 'off in a chase')
do
  d = D.new() if jit then jit.off() end play(d, 1, function() return 'patrol', 100 end) collectgarbage() collectgarbage('stop') local k = collectgarbage('count')
  for _ = 1, 5000 do D.see(d, 'patrol', 100, nil, nil, 'x') D.update(d, 1 / 60) D.show(d, 40, 20) end k = collectgarbage('count') - k collectgarbage('restart') check(k < 1, string.format('no garbage: %.2f KB', k))
end
print(string.format('%d ok, %d failed', n - bad, bad)) if bad > 0 then error('detector_test failed') end
