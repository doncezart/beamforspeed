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
local quicker = true for i = 3, #b do if b[i][2] == 'detector_beep' and b[i][1] - b[i - 1][1] > b[i - 1][1] - b[i - 2][1] + 0.03 then quicker = false end end
check(quicker and #b > 15, #b .. ' beeps on the way to a police car, always quicker')
check(b[1][2] == 'detector_beep' and b[2][1] - b[1][1] > 0.7 and b[#b][2] == 'detector_tone', string.format('from one every %.2f s to a steady tone right at him', b[2][1] - b[1][1]))
local least = gaps(b) check(least >= 0.14, string.format('never closer together than %.2f s', least))
d = D.new() b = play(d, 12, function(t) if t % 1.2 < 0.6 then return 'patrol', 150 end end) local _, most = gaps(b)
check(d.on and most < 0.8 and D.show(d, 40, 20) == nil and D.beeps(d) > 0.3, 'trees in between do not switch it off')
d = D.new() b = play(d, 5, function(t) if t < 0.15 then return 'patrol', 100 end end) check(#b == 0, 'one short look is nothing')
d = D.new() b = play(d, 6, function(t) if t < 3 then return 'patrol', 100 end end) check(b[#b][1] < 4.3 and not d.on, string.format('quiet %.1f s after he slowed down', b[#b][1] - 3))
d = D.new() b = play(d, 3.4, function(t) return 'laser', 250 - 40 * t, 3.5 - t end) local lo, hi = gaps(b)
check(b[1][1] < 0.3 and b[1][2] == 'detector_laser' and lo >= 0.22, string.format('the speed gun: two tones at once, every %.2f to %.2f s', hi, lo))
local o = D.show(d, 45, 22.2) check(o.kind == 'laser' and o.speed == 162 and o.limit == 80 and o.left and o.left < 0.5 and o.level > 0.5, string.format('display: %s level %.2f left %.1f', o.kind, o.level, o.left))
check(o == D.show(d, 45, 22.2), 'the same table') D.off(d) check(D.show(d, 45, 22) == nil and D.update(d, 0.1) == nil, 'off in a chase')
do
  d = D.new() if jit then jit.off() end play(d, 1, function() return 'patrol', 100 end) collectgarbage() collectgarbage('stop') local k = collectgarbage('count')
  for _ = 1, 5000 do D.see(d, 'patrol', 100, nil, nil, 'x') D.update(d, 1 / 60) D.show(d, 40, 20) end k = collectgarbage('count') - k collectgarbage('restart') check(k < 1, string.format('no garbage: %.2f KB', k))
end
print(string.format('%d ok, %d failed', n - bad, bad)) if bad > 0 then error('detector_test failed') end
