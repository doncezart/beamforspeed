-- The player drives round and round one block at heat 5: how many police cars stand on the road, wrecks and all? The real boxTest.lua on the
-- real roads of east_coast_usa, see heat10_test.lua. A police car next to the player breaks down every WRECK seconds. Nobody sees further than SIGHT.
-- Run: [HEAT=5] [WRECK=20] [SEED=1] [ROUND=500, length of the block in m] [KMH=60] python dev_tests/run_lua.py dev_tests/block_test.lua
local HEAT, SEED, WRECK, SIGHT = tonumber(os.getenv('HEAT') or 5), tonumber(os.getenv('SEED') or 1), tonumber(os.getenv('WRECK') or 20), tonumber(os.getenv('SIGHT') or 120)
local file = assert(io.open('dev_tests/mock_game.lua')); local text = file:read('*a'); file:close()
local cut = assert(text:find("local own = newCar(", 1, true)); text = text:sub(1, cut - 1)
local function put(old, new) local a, b = text:find(old, 1, true); assert(a, 'mock_game.lua changed: ' .. old); text = text:sub(1, a - 1) .. new .. text:sub(b + 1) end
put("if l ~= 'D' then", "if l ~= 'D' and LOGGED(tostring(m)) then")
put("return BLIND and l > 26 and l * 0.5 or l end", "return l > " .. SIGHT .. " and l * 0.5 or l end")
put("getForward = function() return vec3(0, 1, 0) end", "getForward = function() return cars[playerId]:getDirectionVector() end")
put("cars[playerId].y - 8, 3)", "cars[playerId].y, 3)")
put("map = {objects", "ROADS_EAST(graph, positions, radius)\nmap = {objects")
put("  findClosestRoad = function(p)", "  findClosestRoad = CLOSEST, old = function(p)")

local LOG = {}
function LOGGED(m) if m:find('^Police at heat') then LOG[#LOG + 1] = m end return os.getenv('WHY') == '2' or m:find('trouble') or m:find('attempt') end
local cells, links = {}, {}
function ROADS_EAST(graph, positions, radius)
  for _, t in ipairs({graph, positions, radius}) do for k in pairs(t) do t[k] = nil end end
  local W = dofile('dev_tests/roads_east.lua')
  for id, p in pairs(W.nodes) do positions[id], radius[id], graph[id] = vec3(p[1], p[2], 0), p[4], {} end
  for _, l in ipairs(W.links) do
    local e = {inNode = l[1], outNode = l[2], drivability = l[3], speedLimit = l[4], oneWay = l[6]}
    graph[l[1]][l[2]], graph[l[2]][l[1]] = e, e
    local a, b = positions[l[1]], positions[l[2]]
    local k = {a, b, l[1], l[2]}
    local n = math.max(1, math.ceil((a - b):length() / 25))
    local was = {}
    for i = 0, n do
      local cx, cy = math.floor((a.x + (b.x - a.x) * i / n) / 50), math.floor((a.y + (b.y - a.y) * i / n) / 50)
      local key = cx * 10000 + cy
      if not was[key] then was[key] = true; cells[key] = cells[key] or {}; table.insert(cells[key], k) end
    end
  end
end
function CLOSEST(p)
  local best, bd
  local cx, cy = math.floor(p.x / 50), math.floor(p.y / 50)
  for reach = 1, 4, 3 do
    for x = cx - reach, cx + reach do for y = cy - reach, cy + reach do
      for _, l in ipairs(cells[x * 10000 + y] or {}) do
        local a, b = l[1], l[2]; local ex, ey = b.x - a.x, b.y - a.y
        local t = math.max(0, math.min(1, ((p.x - a.x) * ex + (p.y - a.y) * ey) / math.max(0.01, ex * ex + ey * ey)))
        local d = (a.x + ex * t - p.x) ^ 2 + (a.y + ey * t - p.y) ^ 2
        if not bd or d < bd then best, bd = l, d end
      end
    end end
    if best then break end
  end
  if best then return best[3], best[4], math.sqrt(bd) end
end

text = text .. [==[
local HEAT, SEED, WRECK = ...
math.randomseed(SEED); for _ = 1, 9 do math.random() end
local function block() -- the ring of roads whose length is nearest to ROUND, in the town
  local W, near, want = dofile('dev_tests/roads_east.lua'), {}, tonumber(os.getenv('ROUND') or 500)
  local function len(a, b) local p, q = W.nodes[a], W.nodes[b] return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) end
  for _, l in ipairs(W.links) do if (l[3] or 1) >= 0.8 and not l[6] then for _, e in ipairs({{l[1], l[2]}, {l[2], l[1]}}) do near[e[1]] = near[e[1]] or {}; near[e[1]][e[2]] = len(e[1], e[2]) end end end
  local best, off
  for _, l in ipairs(W.links) do local a, b = l[1], l[2]
    if near[a] and near[a][b] and W.nodes[a][1] > 500 and W.nodes[a][1] < 1000 and math.abs(W.nodes[a][2]) < 700 then
      local dist, prev, done = {[a] = 0}, {}, {}
      while true do local n, d; for k, v in pairs(dist) do if not done[k] and (not d or v < d) then n, d = k, v end end
        if not n or n == b or d > want * 1.5 then break end
        done[n] = true
        for k, v in pairs(near[n]) do if not (n == a and k == b) and d + v < (dist[k] or 1e9) then dist[k], prev[k] = d + v, n end end
      end
      local d = dist[b] and dist[b] + near[a][b]
      if d and (not off or math.abs(d - want) < off) then off = math.abs(d - want); best = {}; local n = b; while n do table.insert(best, 1, W.nodes[n]); n = prev[n] end best.len = d end
    end
  end
  local v, list, t, x0, x1, y0, y1 = tonumber(os.getenv('KMH') or 60) / 3.6, {}, 0, 1e9, -1e9, 1e9, -1e9
  while t < 700 do for i, p in ipairs(best) do local q = best[i % #best + 1]
    list[#list + 1] = t; list[#list + 1] = p[1]; list[#list + 1] = p[2]; t = t + math.max(0.05, math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) / v)
    x0, x1, y0, y1 = math.min(x0, p[1]), math.max(x1, p[1]), math.min(y0, p[2]), math.max(y1, p[2])
  end end
  print(string.format('the block: %.0f m round, %.0f x %.0f m, at %.0f, %.0f', best.len, x1 - x0, y1 - y0, best[1][1], best[1][2]))
  return list
end
local path = block(); local pi = 1
local own = newCar(vec3(path[2], path[3], 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); playerId = own.id; OWN = own; own.model = 'player'
local baseStep = step
local clock = 0
step = function(c, dt)
  if c ~= own then return baseStep(c, dt) end
  while path[pi + 5] and path[pi + 3] < clock do pi = pi + 3 end
  if not path[pi + 5] then return end
  local a, b = path[pi], path[pi + 3]; local t = clamp((clock - a) / (b - a), 0, 1)
  local x, y = path[pi + 1] + (path[pi + 4] - path[pi + 1]) * t, path[pi + 2] + (path[pi + 5] - path[pi + 2]) * t
  local vx, vy = (path[pi + 4] - path[pi + 1]) / (b - a), (path[pi + 5] - path[pi + 2]) / (b - a)
  local v = math.sqrt(vx * vx + vy * vy)
  c.v = c.v + (v - c.v) * math.min(1, dt * 4)
  if v > 2 then local want = math.atan2(-vx, vy); local d = (want - c.h + math.pi) % (2 * math.pi) - math.pi; c.h = c.h + d * math.min(1, dt * 5) end
  c.x, c.y = x, y
end
Engine.Platform = {getMemoryInfo = function() return {availableBytes = tonumber(os.getenv('MEM') or 12) * 1024 ^ 3} end}
local function run(sec, each) for i = 1, sec * 30 do
  if ext.getState() == 'run' then clock = clock + 1 / 30 end
  for _, c in pairs(cars) do step(c, 1 / 30) end
  tick = tick + 1; if tick % 6 == 0 then for _, c in pairs(cars) do report(c) end end
  for id in pairs(map.objects) do if not cars[id] then map.objects[id] = nil end end
  for id in pairs(cars) do map.objects[id] = map.objects[id] or {damage = 0, objectCollisions = {}} end
  local before = os.clock(); ext.onUpdate(1 / 30, 1 / 30); local ms = (os.clock() - before) * 1000; COST = COST or {n = 0, sum = 0, most = 0, slow = 0}; COST.n, COST.sum, COST.most, COST.slow = COST.n + 1, COST.sum + ms, math.max(COST.most, ms), COST.slow + (ms > 12 and 1 or 0)
  if each and each() then return true end end end
-- the patrol cars in the traffic: somewhere in the city, none of them near (in the recording none came back)
local traffic = {lent = function() local l = {} for id in pairs(select(2, ext.getChase()).lent) do if cars[id].far then l[#l + 1] = {id = id} end end return l end, reclaim = function(id) cars[id].far = nil return true end}
package.loaded['/lua/ge/extensions/beamforspeed/traffic'] = traffic
ext.city({patrol = function() end, keep = function() return false end}, 3, 1.8, tonumber(os.getenv('RATIO') or 494))
local line = ext.frameLine; ext.frameLine = function() local l = {line()} RECORDED = table.concat(l, ' | ') return unpack(l) end
ext.options({heat = true, startHeat = HEAT, maxCars = 10}); if os.getenv("FEWER") then ext.fewer(tonumber(os.getenv("FEWER"))) end
assert(ext.prepare()); for _ = 1, 3000 do ext.onUpdate(1 / 60, 1 / 60) if ext.getState() ~= 'garage' then break end end
for _, p in ipairs(ext.lendPatrols()) do cars[p.id].far = true end
local made = -1; for _, c in pairs(cars) do if c.model ~= 'spikestrip' then made = made + 1 end end
assert(ext.startOnPlayer({heat = HEAT})); run(5, function() return ext.getState() == 'run' end); assert(ext.getState() == 'run', select(2, ext.getState()))
local chase, desk, team = ext.getChase(); team.noArrest = true
local minutes, m, nextWreck, wrecked, popped, rams, was = {}, nil, WRECK, 0, 0, {}, {}
local shownAt = {}
local over = run(tonumber(os.getenv('SECONDS') or 610), function()
  if ext.getState() ~= 'run' then return true end
  if clock % 1 < 1 / 30 then ext.raise(HEAT, 'test') end
  if not m or #m > 0 and false then m = {on = 0, chase = 0, near = 0, n = 0, most = 0, ev = {}, low = 0} minutes[#minutes + 1] = m end
  local on, near, pack = 0, 0, 0
  for _, u in ipairs(chase.units) do if not u.out and u.x then
    local d = math.sqrt((u.x - own.x) ^ 2 + (u.y - own.y) ^ 2)
    on = on + 1; if d < 180 then near = near + 1 end
    if not u.solo or u.solo.job == 'free' then pack = pack + 1 end
    if u.ram and u.solo and u.solo.job == 'ram' then local r = rams[u.solo]; if not r then r = {near = 1e9, from = d, t = clock, said = nil}; rams[u.solo] = r; rams[#rams + 1] = r end
      if d < r.near then r.near = d end; if not r.said and (u.solo.eta or 99) < 8 then r.said = clock end; if u.solo.passed and not r.passed then r.passed = clock; r.speed = u.speed end end
  end end
  local awake, all = 0, 0
  for id, c in pairs(cars) do if c ~= own and not c.far and c.model ~= 'spikestrip' and c.active == 1 then awake = awake + 1 end end
  m.awake, m.top = (m.awake or 0) + awake, math.max(m.top or 0, awake); TOP = math.max(TOP or 0, awake); if awake > 10 then OVER = (OVER or 0) + 1 / 30 end
  m.heat = chase.heat and chase.heat.level or 0
  m.n, m.on, m.near, m.chase, m.most = m.n + 1, m.on + on, m.near + near, m.chase + pack, math.max(m.most, on)
  if near < 3 then m.low = m.low + 1 end
  for i = (EVENTS or 0) + 1, #team.events do local e = team.events[i].event or '?'; m.ev[e] = (m.ev[e] or 0) + 1; if os.getenv('WHY') == '3' then print(string.format('%6.1f %-16s %s', clock, e, team.events[i].text or '')) end end EVENTS = #team.events
  if clock >= nextWreck then
    local best, bd; for _, u in ipairs(chase.units) do if not u.out and not u.joining and u.x and not (u.solo and u.solo.job == 'ram') then local d = math.sqrt((u.x - own.x) ^ 2 + (u.y - own.y) ^ 2) if d < 60 and (not bd or d < bd) then best, bd = u, d end end end
    if best then ext.jolt(best.id, 30); wrecked = wrecked + 1; cars[best.id].v = 0; nextWreck = clock + WRECK end
  end
  if m.n >= 1800 then m = nil end
end)
local sum = {on = 0, near = 0, chase = 0, n = 0, low = 0}
print(string.format('heat %d, seed %d, %d cars made, %d knocked out in %.0f s%s', HEAT, SEED, made, wrecked, clock, ext.getState() ~= 'run' and ', it ended: ' .. tostring(select(2, ext.getState())) or ''))
print(string.format("SWAPS %d cars sent, %.1f per minute", #desk.sent, #desk.sent / clock * 60))
print('minute  heat  awake  most awake | involved  most  chase  within 180 m | roadblocks strips side roads head-on')
local total = {}
for i, q in ipairs(minutes) do if q.n > 300 then
  local e = q.ev; local function c(k) total[k] = (total[k] or 0) + (e[k] or 0) return e[k] or 0 end
  print(string.format('%4d %5d %7.1f %6d     | %6.1f %6d %7.1f %9.1f      | %6d %8d %8d %8d', i, q.heat, q.awake / q.n, q.top, q.on / q.n, q.most, q.chase / q.n, q.near / q.n, c('roadblock_set'), c('spikes_set'), c('side_go'), c('ram_run')))
  for k in pairs(sum) do sum[k] = sum[k] + q[k] end
end end
local min = sum.n / 1800
print(string.format('police per frame: %.2f ms on average, %.0f ms at most, %d of %d frames over 12 ms', COST.sum / COST.n, COST.most, COST.slow, COST.n))
local SMOOTH = COST.sum / COST.n < 8 and COST.slow < COST.n * 0.02
print(string.format('RESULT heat %d: %.1f involved, %.1f chase, %.1f within 180 m (fewer than 3 for %.0f %% of the time); per minute: %.2f roadblocks, %.2f strips, %.2f side roads, %.2f head-on',
  HEAT, sum.on / sum.n, sum.chase / sum.n, sum.near / sum.n, sum.low / sum.n * 100, total.roadblock_set / min, total.spikes_set / min, total.side_go / min, total.ram_run / min))
for _, r in ipairs(rams) do print(string.format('  head-on at %3.0f s: started %.0f m away, announced %.1f s before, closest %.1f m, %s', r.t, r.from, r.said and (r.passed or clock) - r.said or -1, r.near, r.passed and string.format('%.0f km/h then', r.speed * 3.6) or 'never got there')) end
if os.getenv('WHY') then for _, l in ipairs(LOGLINES or {}) do print(l) end end
do local n, l, weak = {}, {}, 0; for _, c in ipairs(desk.sent) do n[c.car] = (n[c.car] or 0) + 1 end for k, v in pairs(n) do l[#l + 1] = k .. ' ' .. v end table.sort(l); print('garage: ' .. tostring(desk.crewText)); print('sent: ' .. table.concat(l, ', ')) end
return {on = sum.on / sum.n, near = sum.near / sum.n, strips = total.spikes_set / min, sides = total.side_go / min, rams = total.ram_run / min, cars = made, smooth = SMOOTH}
]==]
if os.getenv('WHY') then LOGLINES = LOG end
local r = assert(loadstring(text, '@heat10'))(HEAT, SEED, WRECK)
local bad = false
local LIMIT = tonumber(os.getenv('LIMIT') or 10)
local function check(n, ok) print((ok and 'ok    ' or 'FAIL  ') .. n) bad = bad or not ok end
check('the police do not hold up the picture', r.smooth)
local want = ({[3] = 2.4, [5] = 3.6, [7] = 4.8, [10] = 7})[HEAT]; if want and os.getenv('FEWER') then want = math.min(want, tonumber(os.getenv('FEWER')) * 0.7) end -- thinned out: at most that many
print('RECORDED ' .. (RECORDED or 'nothing'))
if want then check(string.format('enough cars: %.1f, wanted %.1f on average', r.on, want), r.on >= want) end
check(string.format('never more than %d police cars awake: %d, over 10 for %.0f s', LIMIT, TOP, OVER or 0), TOP <= LIMIT)
print(bad and 'RESULT: FAILURES' or 'RESULT: all ok')
