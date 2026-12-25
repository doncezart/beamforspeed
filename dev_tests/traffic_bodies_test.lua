-- Copies and real cars on the real roads of East Coast (world_east.lua), along recorded drives: does anybody turn into another car in
-- view, is a body only seen when it is complete, how far away do copies turn real, how rare are the patrols, who looks like the police?
-- Run: python dev_tests/run_lua.py dev_tests/traffic_bodies_test.lua     The stand-in for the game is the one of traffic_city_test.lua.
local f = assert(io.open('dev_tests/traffic_city_test.lua', 'rb'))
local text = f:read('*a'):gsub('\r', '') f:close()
text = text:sub(1, assert(text:find('\nlocal disk, lent\n', 1, true)))
  .. '\nreturn {check = check, traffic = traffic, frame = frame, seconds = seconds, load = load, shownNow = shownNow, cars = function() return cars end, statics = function() return statics end, player = function() return player end, give = give, Car = Car, dist = dist, cam = cam, now = function() return NOW end, S = function() return S end, noTrouble = noTrouble, result = function() return good, bad end, step = function(v) STEP = v end}'
local T = assert(loadstring(text, 'stand-in'))()
local check, traffic, sqrt, abs, min, max, floor = T.check, T.traffic, math.sqrt, math.abs, math.min, math.max, math.floor

local W = dofile('dev_tests/world_east.lua')
do -- the map, flat: the stand-in knows no hills
  local graph, pos, radius = {}, {}, {}
  for i, n in ipairs(W.nodes) do pos['n' .. i], radius['n' .. i], graph['n' .. i] = vec3(n[1], n[2], 0), n[4], {} end
  for _, e in ipairs(W.edges) do
    local a, b = 'n' .. e[1], 'n' .. e[2]
    local d = {inNode = a, drivability = e[4], lanes = e[3] and '+' or nil, speedLimit = max(8, min(25, n and 0 or radius[a] * 4.5)), oneWay = e[3] or false}
    graph[a][b], graph[b][a] = d, d
  end
  map.getGraphpath = function() return {graph = graph, positions = pos, radius = radius} end
end

-- when was a body switched on, and is it shown too early?
local on, early, shows = T.Car.setActive, 0, 0
function T.Car:setActive(a) if a == 1 and self.active ~= 1 then self.woke, self.frames = T.now(), 0 end on(self, a) end
local alpha = T.Car.setMeshAlpha
function T.Car:setMeshAlpha(a, m)
  if a > 0.5 and (self.alpha or 1) <= 0.5 and self.active == 1 and self.hushed then shows = shows + 1 if T.now() - (self.woke or 0) < 0.2 then early = early + 1 end end
  if a < 0.5 then self.hushed = true end
  alpha(self, a, m)
end

-- a recorded drive as a line, and a point so many metres along it (to and fro)
local function track(d)
  local list, sum = {}, 0
  for _, p in ipairs(d) do
    local q = list[#list]
    local l = q and sqrt((p[2] - q[1]) ^ 2 + (p[3] - q[2]) ^ 2) or 0
    if not q or l > 4 then sum = sum + l list[#list + 1] = {p[2], p[3], sum} end
  end
  return list, sum
end
local function at(list, s, k)
  while k < #list - 1 and list[k + 1][3] < s do k = k + 1 end
  local a, b = list[k], list[k + 1]
  local l = max(0.1, b[3] - a[3])
  local t = (s - a[3]) / l
  return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, (b[1] - a[1]) / l, (b[2] - a[2]) / l, k
end
local tracks = {}
for _, d in ipairs(W.drives) do local l, sum = track(d) if sum > 2500 then tracks[#tracks + 1] = {l, sum} end end

local function name(a) -- what somebody sees there
  if a.car then return (a.car.folder and a.car.folder ~= 'simple_traffic' and a.car.folder .. '_' .. a.car.model or a.car.model == 'police' and 'police_' .. (a.car.id % 2 == T.lentOdd and 'cruiser' or 'saloon') or a.car.model):lower() end
  return (a.copy.shapeName:match('([^/]+)_%a+_%d+_%d+%.dae$'))
end

print('East Coast')
local time, lentCars = T.load({cars = 12, copies = 110, screen = true, patrols = true, at = {tracks[1][1][1][1], tracks[1][1][1][2]}}, 1)
for _, l in ipairs(lentCars) do if l.car == 'cruiser' then T.lentOdd = l.id % 2 end end
local i = traffic.info()
check(traffic.isReady() and i.copies, string.format('ready after %.0f s: %s, %d roads driven', time, i.text, #tracks))
local kinds, racers, police, wrong = {}, {}, 0, 0
local sum, patrols = {}, 0
local function census()
  for _, c in ipairs(traffic.cars()) do
    if c.kind == 'civil' then kinds[c.model] = (kinds[c.model] or 0) + 1 if tostring(c.model):find('police') or tostring(c.model):find('security') then wrong = wrong + 1 end end
    if c.kind == 'racer' then racers[c.model] = (racers[c.model] or 0) + 1 end
  end
end

T.step(1 / 30)
local go = tonumber(os.getenv('KM') or 5)
local handle = traffic.prop({car = 'cruiser', x = 100, y = 100, z = 0, dx = 1, dy = 0})
local parkedMoves
for _, kmh in ipairs({50, 100, 200}) do
  local v, looks, changed, holes, lookedAt = kmh / 3.6, {}, 0, 0, 0
  local list, flips, last, disguised, reals, held, frames, patrolNear, two = {}, 0, {}, 0, 0, 0, 0, 0, 0
  local when, disguisedNear, nearLooks = {}, 0, 0
  traffic.onReal = function(d, dist, speed, hidden)
    local px, py = T.player().x, T.player().y
    local fwd = ((d.x - px) * T.player().fx + (d.y - py) * T.player().fy) / max(1, dist)
    list[#list + 1] = {dist, fwd > 0.45, hidden, d.need, d.blocked and T.now() - 5 < (d.blockedAt or 0) + 1e9 and d.blocked}
    if last[d.key] and T.now() - last[d.key] < 15 then flips = flips + 1 end
    last[d.key] = T.now()
    if hidden then disguised = disguised + 1 end
  end
  for n = 1, 4 do
    local tr = tracks[(n - 1) % #tracks + 1]
    local s, k, length = 0, 1, min(tr[2], go * 1000 / 4)
    local P = T.player()
    while s < length do
      s = s + v / 30
      local x, y, dx, dy
      x, y, dx, dy, k = at(tr[1], s, k)
      P.x, P.y = x - dx * v / 30, y - dy * v / 30
      T.frame(v, {dx, dy})
      frames = frames + 1
      local shown, here = T.shownNow(), {}
      for _, c in ipairs(traffic.cars()) do here[c.key] = true end
      for key in pairs(looks) do if not here[key] then looks[key] = nil end end -- it was further away than 750 m: whoever comes then is somebody else
      for _, c in ipairs(traffic.cars()) do
        local d = T.dist(c)
        if d < 260 then
          local best, near = nil, 9
          for _, a in ipairs(shown) do local r = (a.x - c.x) ^ 2 + (a.y - c.y) ^ 2 if r < near then best, near = a, r end end
          local seen = ((c.x - T.cam.pos.x) * dx + (c.y - T.cam.pos.y) * dy) / max(1, d) > 0.6 -- 53 degrees to each side, the camera sees 50
          local look = best and name(best)
          if seen then
            lookedAt = lookedAt + 1
            if not look then holes = holes + 1 elseif looks[c.key] and looks[c.key] ~= look and s > 60 and T.now() - (when[c.key] or -99) < 60 then changed = changed + 1 if os.getenv('LOG') then print(kmh, 'changed', c.key, looks[c.key], look, floor(d), string.format('%.2f m off, %s', sqrt(near), best.car and 'body' or 'copy'), c.id, T.now() - when[c.key], c.speed) end end
          end
          if seen and look then looks[c.key], when[c.key] = look, T.now() end
          if d < 40 and c.id then nearLooks = nearLooks + 1 if best and best.copy then disguisedNear = disguisedNear + 1 end end
        end
      end
      if frames % 30 == 0 then
        census()
        reals, held = reals + traffic.info().real, held + 1
        local p = {}
        for _, c in ipairs(traffic.cars()) do if c.kind == 'patrol' then p[#p + 1] = c end end
        if #p > 0 then patrolNear = patrolNear + 1 end
        if #p > 1 then two = two + 1 end
      end
    end
    T.seconds(1)
  end
  local ahead = {}
  for _, l in ipairs(list) do if l[2] then ahead[#ahead + 1] = l end end
  table.sort(ahead, function(a, b) return a[1] < b[1] end)
  local function part(p) local l = ahead[max(1, math.ceil(#ahead * p))] return l and l[1] or 0 end
  local why = {}
  for _, l in ipairs(ahead) do if l[1] < 50 then local w = tostring(l[5] or 'came into reach there') why[w] = (why[w] or 0) + 1 end end
  local whyText = {} for w, n in pairs(why) do whyText[#whyText + 1] = n .. ' ' .. w end
  check(changed == 0, string.format('%d km/h: nobody becomes another car in view (%d looks, %d changes)', kmh, lookedAt, changed))
  check(holes <= lookedAt * 0.0005, string.format('  nobody is missing for a frame (%d)', holes))
  check(flips <= #list * 0.08, string.format('  %d copies turned real, %d again within 15 s', #list, flips))
  check(part(0.1) > (kmh == 200 and 60 or 25), string.format('  turned real ahead: nearest %.0f m, one in ten below %.0f m, half of them below %.0f m; closer than 50 m: %s', part(0), part(0.1), part(0.5), table.concat(whyText, ', ')))
  print(string.format('        %.1f real cars on average, %d got a body of another model under their copy, %.0f %% of the looks at real cars within 40 m', reals / held, disguised, disguisedNear / max(1, nearLooks) * 100))
  sum[#sum + 1] = {patrolNear / held, two / held, held}
end
check(early == 0 and shows > 20, string.format('a body is seen only after it had time to be complete (%d times, %d too early)', shows, early))
local a, b, n = 0, 0, 0
for _, s in ipairs(sum) do a, b, n = a + s[1] * s[3], b + s[2] * s[3], n + s[3] end
-- Round L: Round K had one near 14 % of the time, which was too rare
check(a / n > 0.2 and a / n < 0.65 and b / n < 0.2 and (traffic.patrols or 0) >= 4, string.format('%d patrols on the map, one is within 750 m %.0f %% of the time, two now and then (%.0f %%)', traffic.patrols, a / n * 100, b / n * 100))
local function many(t) local l, total, most = {}, 0, 0 for _, v in pairs(t) do total, most = total + v, max(most, v) end for m, v in pairs(t) do l[#l + 1] = string.format('%s %.0f %%', m, v / total * 100) end table.sort(l) return #l, most / total, table.concat(l, ', ') end
local n1, m1, t1 = many(kinds)
check(n1 >= 7 and m1 < 0.35 and wrong == 0, 'civilians: ' .. t1)
local n2, m2, t2 = many(racers)
check(n2 >= 4 and m2 < 0.45, 'racers: ' .. t2)
T.noTrouble()

print('Parked cars, damaged bodies, little memory')
do
  local found
  for o in pairs(T.statics()) do if o.x == 100 and o.y == 100 and not o.isHidden and o.shapeName:find('police_cruiser_day') then found = o end end
  check(handle and found and found.fx > 0.99, 'a parked police car stands there')
  check(traffic.unprop(handle) and not T.statics()[found] and traffic.unprop(handle) == false, 'and is taken away')
  -- every body that wakes up now has lost a part: none may be seen
  local put = T.Car.setClusterPosRelRot
  local broken, seen, n = {}, 0, 0
  function T.Car:setClusterPosRelRot(...) put(self, ...) if self.folder == 'simple_traffic' then broken[self] = T.now() n = n + 1 end end
  local reset = T.Car.setPositionRotation
  function T.Car:setPositionRotation(...) broken[self] = nil reset(self, ...) end
  local tr = tracks[1]
  local k = 1
  for s = 0, 1200, 0.5 do
    local x, y, dx, dy
    x, y, dx, dy, k = at(tr[1], s, k)
    local P = T.player()
    P.x, P.y = x, y
    for c, t in pairs(broken) do local o = map.objects[c.id] if o and T.now() - t < 0.2 then o.damage = 500 end if c.active == 1 and c.alpha > 0.5 and T.now() - t > 0.05 and T.now() - t < 30 then seen = seen + 1 end if c.active ~= 1 then broken[c] = nil end end
    T.frame(15, {dx, dy})
  end
  T.Car.setClusterPosRelRot = put
  check(n > 3 and seen == 0, string.format('%d bodies had lost a part on the way: none was seen (%d frames)', n, seen))
  traffic.onReal = nil
  traffic.stop()
  FREE_GB = 1.7
  T.load({cars = 12, copies = 110, screen = true, patrols = true, at = {tr[1][1][1], tr[1][1][2]}}, 1)
  local full, small = 0, {}
  for _, c in pairs(T.cars()) do if c.folder and c.folder ~= 'simple_traffic' then full = full + 1 end end
  for _, c in pairs(T.cars()) do if c.folder == 'simple_traffic' and (c.model:find('^bx_') or c.model:find('wide') or c.model:find('sport') or c.model:find('etk') or c.model:find('aero') or c.model:find('tuner')) then small[#small + 1] = c.model end end
  check(traffic.isReady() and full == 0 and #small == 4, string.format('with 1.7 GB free no complete car is made, the racers have %s', table.concat(small, ', ')))
  T.noTrouble()
  traffic.stop()
  check(next(T.statics()) == nil, 'nothing stays behind')
end
local good, bad = T.result()
print(string.format('\n%d ok, %d failed', good, bad))
if bad > 0 then error('failed', 0) end
