-- Hideouts (beamforspeed/lib/hideouts.lua): python dev_tests/run_lua.py dev_tests/hideouts_test.lua
local M = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/hideouts.lua')
local good, bad = 0, 0
local function check(yes, what) if yes then good = good + 1 else bad = bad + 1 print('  FAIL  ' .. what) end end
-- a town of 21 x 21 crossings, 150 m apart, with a dirt dead end of 60 m at every third one
local graph, positions, radius = {}, {}, {}
local function link(a, b, data) graph[a][b], graph[b][a] = data, data end
local function node(id, x, y, r) graph[id], positions[id], radius[id] = {}, {x = x, y = y, z = 0}, r end
for i = 0, 20 do for j = 0, 20 do node(i .. '_' .. j, i * 150, j * 150, 4) end end
for i = 0, 20 do for j = 0, 20 do
  if i < 20 then link(i .. '_' .. j, (i + 1) .. '_' .. j, {drivability = 1, speedLimit = 22}) end
  if j < 20 then link(i .. '_' .. j, i .. '_' .. (j + 1), {drivability = 1, speedLimit = 14}) end
  if (i + j) % 3 == 0 then node('d' .. i .. '_' .. j, i * 150 + 45, j * 150 + 45, 2) link(i .. '_' .. j, 'd' .. i .. '_' .. j, {drivability = 0.4, speedLimit = 8}) end
end end
local seed = 7
local function random() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
local blocked = {}
local h = M.new({random = random, cover = function(x) return x > 1500 and 1 or 0 end, way = function(x, y) return not blocked[x .. ',' .. y] and 500 or nil end})
local steps = 0
repeat steps = steps + 1 until M.read(h, graph, positions, radius, 100)
check(steps > 3 and #h.places == 147, 'the map is read in pieces, only dead ends count: ' .. #h.places)
check(M.score({a = {drivability = 1, speedLimit = 30}}, 2) == 0 and M.score({a = {drivability = 0.05}}, 2) == 0 and M.score({}, 2) == 0, 'not beside a fast road, not where no car can go')
local me, seen, cops = {x = 1500, y = 1500, z = 0}, {x = 1500, y = 1300}, {{x = 1900, y = 1500}}
check(M.update(h, me, true, seen, cops, 1) == 1 and #h.list == 0, 'they have only just lost him: nothing yet')
local counts, first, same = {}, nil, 0
for round = 1, 60 do
  M.update(h, me, false, seen, cops, 0.2)
  check(#h.list == 0, 'they see him: gone')
  for _ = 1, 60 do M.update(h, me, true, seen, cops, 0.2) end
  counts[#h.list] = (counts[#h.list] or 0) + 1
  check(#h.list >= 2 and #h.list <= 4, 'two to four: ' .. #h.list)
  for i, p in ipairs(h.list) do
    local d = math.sqrt((p.x - me.x) ^ 2 + (p.y - me.y) ^ 2)
    check(d >= M.NEAR and d <= M.FAR, 'in reach')
    check(math.sqrt((p.x - seen.x) ^ 2 + (p.y - seen.y) ^ 2) >= M.SEEN, 'not where he was seen last')
    check(math.sqrt((p.x - 1900) ^ 2 + (p.y - 1500) ^ 2) >= M.POLICE, 'not beside a police car')
    for j = 1, i - 1 do check(math.sqrt((p.x - h.list[j].x) ^ 2 + (p.y - h.list[j].y) ^ 2) >= M.APART, 'apart') end
  end
  local now = h.list[1].x .. ',' .. h.list[1].y
  if now == first then same = same + 1 end
  first = now
end
check(same < 12, 'not always the same ones: ' .. same)
check(counts[2] and counts[3] and counts[4], 'two, three and four all happen')
local p = h.list[1]
local x, y = p.x, p.y
check(M.update(h, {x = x + 10, y = y, z = 0}, true, seen, cops, 0.2) == M.FACTOR and p.inside, 'in it they give up sooner')
check(M.update(h, {x = x + 40, y = y, z = 0}, true, seen, cops, 0.2) == 1 and not p.inside, 'and beside it not')
check(h.list[1].x == x and h.list[1].y == y, 'they stay where they are while the search goes on')
for _, q in ipairs(h.places) do blocked[q.x .. ',' .. q.y] = true end
M.update(h, me, false, seen, cops, 0.2) for _ = 1, 100 do M.update(h, me, true, seen, cops, 0.2) end
check(#h.list == 0 and h.tries == 12, 'no way there: none, and it does not try for ever')
print(good .. ' ok, ' .. bad .. ' failed')
if bad > 0 then error('failed') end
