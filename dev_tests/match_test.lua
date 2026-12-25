-- Who takes which place: the quick way must be as good as trying everything, and stay quick with many cars.
package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local match = require('policecommand/lib/tactics').match
local function all(costs, n, m)
  local best, used = math.huge, {}
  local function try(i, sum)
    if i > n then best = math.min(best, sum) return end
    for k = 1, m do if not used[k] then used[k] = true try(i + 1, sum + costs[i][k]) used[k] = false end end
  end
  try(1, 0) return best
end
math.randomseed(7)
local function table_(n, m) local c = {} for i = 1, n do c[i] = {} for k = 1, m do c[i][k] = math.random() * 60 - 12 end end return c end
local bad = 0
for t = 1, 600 do
  local n = t % 6 + 1 local m = n + t % 3
  local c = table_(n, m) local pick, sum = match(c, n, m)
  local seen, ok = {}, #pick == n
  for i = 1, n do ok = ok and not seen[pick[i]] seen[pick[i]] = true end
  if not ok or math.abs(sum - all(c, n, m)) > 1e-6 then bad = bad + 1 end
end
print((bad == 0 and '  ok    ' or '  FAIL  ') .. '600 times as good as trying everything, ' .. bad .. ' times not')
local t = os.clock() for _ = 1, 2000 do match(table_(14, 14), 14, 14) end t = (os.clock() - t) / 2
print((t < 0.5 and '  ok    ' or '  FAIL  ') .. string.format('14 cars: %.3f ms each', t))
if bad > 0 or t >= 0.5 then error('failed') end
