-- python dev_tests/run_lua.py dev_tests/smoothway_test.lua : lib/smoothWay.lua against the same thing worked out the long way
local M = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/smoothWay.lua')
local bad = 0
local function check(what, ok) if not ok then bad = bad + 1 end print((ok and 'ok    ' or 'WRONG ') .. what) end
local n, h = M.N, 3
local function cost(E, P, W, from, slope, long, K)
  local soft, sum = (long / h) ^ 4, 0
  local function at(i) return i == -1 and from - slope * h or i == 0 and from or E[i] end
  for i = 0, n - 1 do sum = sum + (i == 0 and 2 or 1) * soft * (at(i + 1) - 2 * at(i) + at(i - 1) + (K and K[i] * (i == 0 and 0.5 or 1) or 0)) ^ 2 end
  for i = 1, n do sum = sum + W[i] * (E[i] - P[i]) ^ 2 end
  return sum
end
local function lists(f) local t = {} for i = 1, n do t[i] = f(i) end return t end
math.randomseed(4)
for _, k in ipairs({{0, 0, 10}, {2, 0, 10}, {-1, 0.1, 20}, {1, -0.08, 35}}) do
  local P, W, lo, hi = lists(function(i) return i > 9 and 2 or 0 end), lists(function() return 1 end), lists(function() return -99 end), lists(function() return 99 end)
  local E = M.solve({}, P, W, lo, hi, k[1], k[2], k[3], h)
  local least, better = cost(E, P, W, k[1], k[2], k[3]), 0
  for _ = 1, 400 do local i = math.random(1, n) local was = E[i] E[i] = was + (math.random() - 0.5) * 0.02 if cost(E, P, W, k[1], k[2], k[3]) < least - 1e-9 then better = better + 1 end E[i] = was end
  check(string.format('from %.1f, %.2f per m, %d m long: nothing near it is better', k[1], k[2], k[3]), better == 0)
  check('it starts where the car is and as it moves', E[0] == k[1] and math.abs((E[1] - E[0]) / h - k[2]) < 0.06)
end
local E = M.solve({}, lists(function() return 5 end), lists(function() return 1 end), lists(function() return -2 end), lists(function() return 2 end), 0, 0, 12, h)
local most = 0 for i = 1, n do most = math.max(most, E[i]) end
check(string.format('it stays on the road: %.2f of 2 m', most), most < 2.25 and E[n] > 1.8)
do -- the road bends under him
  local K, P, W = {}, lists(function() return -1 end), lists(function() return 1 end)
  for i = 0, n - 1 do K[i] = i > 3 and i < 12 and 0.05 or i > 14 and -0.03 or 0 end
  local lo, hi = lists(function() return -99 end), lists(function() return 99 end)
  local C = M.solve({}, P, W, lo, hi, 0.5, 0.02, 25, h, K)
  local least, better = cost(C, P, W, 0.5, 0.02, 25, K), 0
  for _ = 1, 600 do local i = math.random(1, n) local was = C[i] C[i] = was + (math.random() - 0.5) * 0.02 if cost(C, P, W, 0.5, 0.02, 25, K) < least - 1e-9 then better = better + 1 end C[i] = was end
  check('with the bends of the road counted: nothing near it is better', better == 0)
  -- the line swings over by 3 m in front of somebody he passes: he drives nearly straight on
  local zero = lists(function() return 0 end)
  local R = {} for i = -1, n + 1 do R[i] = 1.5 * math.tanh((i - 8) / 3) end
  for i = 0, n - 1 do K[i] = R[i + 1] - 2 * R[i] + R[i - 1] end
  local A, B = M.solve({}, zero, W, lo, hi, 0, (R[0] - R[1]) / h, 40, h), M.solve({}, zero, W, lo, hi, 0, (R[0] - R[1]) / h, 40, h, K)
  local a, b = 0, 0
  for i = 1, n - 1 do a, b = math.max(a, math.abs(K[i] + (A[i + 1] - 2 * A[i] + A[i - 1]))), math.max(b, math.abs(K[i] + (B[i + 1] - 2 * B[i] + B[i - 1]))) end
  check(string.format('where the line swings over he turns less than the line: %.3f of %.3f', b, a), b < a * 0.6)
end
local worst, last = 0, nil
for x = 0, n - 1, 0.1 do local y = M.at(E, x) if last then worst = math.max(worst, math.abs(y - last)) end last = y end
check('and has no steps between its places', worst < 0.12)
ONE, BIG1, BIG2 = lists(function() return 1 end), lists(function() return -99 end), lists(function() return 99 end) local t = os.clock() for _ = 1, 20000 do M.solve(E, lists(function() return 1 end), ONE, BIG1, BIG2, 0, 0, 12, h) end
print(string.format('%.1f us each', (os.clock() - t) / 20000 * 1e6))
do -- far beside the road (racePilot.lua asks up to 120 m): it was cut off at 40 m, he got no orders any more and stood in the field
  package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
  local net = require('policecommand/lib/roadnet')
  local points = {}
  for i = 0, 40 do points[#points + 1] = {0, i * 10, 0} end
  local line = net.newLine(points)
  check('60 m beside the road: found only when asked for', not line:place(60, 200, 100, 300) and math.abs(select(2, line:place(60, 200, 100, 300, 120)) or 0) > 55)
end
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' WRONG') assert(bad == 0)
