-- The AI suspect against roadblocks, strips, bends, police bumpers and roundabouts, with the game's real ai.lua at the wheel.
-- run_lua.py dev_tests/suspect_test.lua [only this scenario] [trace]      env MOD = other version of the mod, for comparing
local world = dofile('dev_tests/suspect_world.lua')
local MOD = os.getenv('MOD') or 'policecommand'
local only, trace = arg and arg[1] ~= '' and arg[1] or nil, arg and arg[2]
local sqrt, abs, sin, cos, pi, max, min = math.sqrt, math.abs, math.sin, math.cos, math.pi, math.max, math.min
local bad, ran = 0, 0
local function check(name, good, text)
  ran = ran + 1
  if not good then bad = bad + 1 end
  print(string.format('%s %-62s %s', good and 'ok   ' or 'FAIL ', name, text or ''))
end

-- a road from a list of pieces: {metres, degrees} (degrees 0 = straight, positive = right hand bend)
local function road(pieces, radius, step)
  local nodes, edges, x, y, a, n = {}, {}, 0, 0, 0, 0
  nodes.n0 = {0, 0, radius}
  for _, p in ipairs(pieces) do
    local count = max(1, math.floor(p[1] / (step or (p[2] ~= 0 and 12 or 40)) + 0.5))
    local len, turn = p[1] / count, math.rad(p[2]) / count
    for _ = 1, count do
      a = a + turn / 2
      x, y = x + sin(a) * len, y + cos(a) * len
      a = a + turn / 2
      n = n + 1
      nodes['n' .. n] = {x, y, radius}
      edges[n] = {'n' .. n - 1, 'n' .. n}
    end
  end
  return nodes, edges
end

local function begin(o)
  o.mod = MOD
  local W = world(o)
  local F = W.load('fugitive')
  W.F = F
  local dx, dy = sin(o.yaw or 0), cos(o.yaw or 0)
  if o.chaser ~= false then -- a police car behind it, always as fast as the suspect
    W.addCar(2, o.x - dx * (o.behind or 25), o.y - dy * (o.behind or 25), dx, dy, o.speed or 0, 4.9, 2, function(c)
      local rx, ry = W.car.x - c.x, W.car.y - c.y
      local d = sqrt(rx * rx + ry * ry)
      if d > 12 then c.dx, c.dy, c.speed = rx / d, ry / d, min(45, max(0, W.car.u + (d - 25) * 0.5)) else c.speed = 0 end
    end)
  end
  ai.setMode('flee') ai.setTargetObjectID(o.target or 2) ai.driveInLane('off')
  F.start(o.target or 2)
  return W, F
end

local sendTimer = 0
local function run(W, seconds, hazards, watch)
  sendTimer = 0
  for _ = 1, seconds * 60 do
    sendTimer = sendTimer - 1 / 60
    if sendTimer <= 0 then
      sendTimer = 0.3
      if hazards and W.F.hazards then W.F.hazards(W.hazardList(hazards)) end
      if W.car.u < 6 then
        local list = {}
        for _, c in pairs(W.cars) do if (c.x - W.car.x) ^ 2 + (c.y - W.car.y) ^ 2 < 1600 then for _, n in ipairs({c.x, c.y, c.dx, c.dy, c.speed, c.length}) do list[#list + 1] = n end end end
        W.F.police(list)
      end
    end
    W.step()
    if trace and W.time < (tonumber(os.getenv('UNTIL')) or 26) and math.floor(W.time * 60 + 0.5) % (tonumber(trace) or 30) == 0 then
      local route = W.brain.getCurrentRoute()
      print(string.format('   t %.1f  x %.1f y %.1f  v %.1f  st %.2f th %.2f br %.2f  want %.1f  over %.1f  %s %s', W.time, W.car.x, W.car.y, W.car.u, W.pedals.steering, W.pedals.throttle, W.pedals.brake, route and route.plan.targetSpeed or -1, W.over, ai.mode, W.doing[#W.doing] or ''))
    end
    if watch and watch(W) then return true end
  end
end
local function crash(W) local v = 0 for _, c in ipairs(W.crashes) do v = max(v, c.speed) end return v end
local function words(W) return table.concat(W.doing, ', ') end
local function scenario(name, f) if not only or name:find(only, 1, true) then f() end end

---------------------------------------------------------------------------------------------------
local BLOCK = 240
local straight, straightEdges = road({{1200, 0}}, 5)
-- cars standing across the road: {x, half its length}; strips: {from x, to x}
local function block(W, cars, strips, gap, width)
  local list = {}
  for i, c in ipairs(cars) do
    W.addCar(10 + i, c, BLOCK, i % 2 == 0 and -1 or 1, 0.15, 0, 4.9, 2)
    list[#list + 1] = {kind = 2, x = c, y = BLOCK, dx = 0, dy = 1, half = 2.55, gap = gap and gap - c, width = width}
  end
  for _, s in ipairs(strips) do
    W.strips[#W.strips + 1] = {s[1], BLOCK + 4, s[2], BLOCK + 4}
    list[#list + 1] = {kind = 1, x = (s[1] + s[2]) / 2, y = BLOCK + 4, dx = 0, dy = 1, half = (s[2] - s[1]) / 2, gap = gap and gap - (s[1] + s[2]) / 2, width = width}
  end
  return list
end

scenario('gap', function()
  for _, side in ipairs({-1, 1}) do
    for _, grip in ipairs({0.9, 0.5}) do
      local W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 40, speed = 30.5, grip = grip}
      local list = block(W, {-side * 2.5}, {}, side * 2.5, 5)
      local slowest, early = 99
      run(W, 14, list, function() slowest = min(slowest, W.car.u); if not early and W.car.x * side > 1.2 and side < 0 then early = BLOCK - W.car.y end return W.car.y > BLOCK + 60 end)
      check(string.format('one car across, gap %s, grip %.1f: goes through', side < 0 and 'left' or 'right', grip), crash(W) < 1 and W.car.y > BLOCK + 50, string.format('crash %.0f m/s, slowest %.0f m/s, over the edge %.1f m, moved over %s m before  [%s]', crash(W), slowest, W.worstOff, early and math.floor(early) or '-', words(W)))
    end
  end
end)

scenario('narrow', function() -- 2.9 m between two cars
  local W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 40, speed = 30.5}
  local list = block(W, {-3.4, 4.6}, {}, 0.55, 2.9)
  run(W, 16, list, function() return W.car.y > BLOCK + 60 end)
  check('two cars with 2.9 m between them: goes through the middle', crash(W) < 1 and W.car.y > BLOCK + 50, string.format('crash %.0f m/s, at x %.1f  [%s]', crash(W), W.car.x, words(W)))
end)

scenario('strip', function() -- the police idea: a car on one half, spikes on the other
  local W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 40, speed = 30.5}
  local list = block(W, {-2.5}, {{0.2, 5}})
  run(W, 16, list, function() return W.car.y > BLOCK + 60 end)
  check('car left, strip right, free verge: takes the verge', W.stripHits == 0 and crash(W) < 1 and W.car.y > BLOCK + 50, string.format('crash %.0f m/s, strips hit %d, over the edge %.1f m  [%s]', crash(W), W.stripHits, W.worstOff, words(W)))
end)

scenario('strip on the open side', function()
  local W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 40, speed = 30.5}
  W.walls = {{5.6, 100, 5.6, 700}, {-5.6, 100, -5.6, 700}} -- barriers, so no verge
  local list = block(W, {-2.5}, {{0.2, 5}})
  local back = run(W, 40, list, function() return W.car.y < BLOCK - 60 and cos(W.car.yaw) < -0.5 end)
  check('the same between barriers: turns round before it', back and W.stripHits == 0 and crash(W) < 4, string.format('crash %.0f m/s, strips hit %d, after %.0f s at y %.0f  [%s]', crash(W), W.stripHits, W.time, W.car.y, words(W)))
end)

scenario('no gap', function()
  local W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 40, speed = 30.5}
  W.walls = {{5.6, 100, 5.6, 700}, {-5.6, 100, -5.6, 700}}
  local list = block(W, {-2.6, 2.6}, {})
  local back = run(W, 40, list, function() return W.car.y < BLOCK - 60 and cos(W.car.yaw) < -0.5 end)
  check('two cars nose to tail between barriers: turns round', back and crash(W) < 4, string.format('crash %.0f m/s, after %.0f s at y %.0f  [%s]', crash(W), W.time, W.car.y, words(W)))
end)

scenario('late', function() -- comes into view 45 m ahead, no way to stop
  local W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = BLOCK - 45, speed = 33}
  W.walls = {{5.6, 100, 5.6, 700}, {-5.6, 100, -5.6, 700}}
  local list = block(W, {-2.5}, {{0.2, 5}})
  run(W, 6, list)
  check('car and strip seen far too late: rather the car than the spikes', W.stripHits == 0, string.format('crash %.0f m/s, strips hit %d  [%s]', crash(W), W.stripHits, words(W)))
end)

scenario('side road', function()
  local nodes, edges = road({{1200, 0}}, 5)
  nodes.s1, nodes.s2, nodes.s3 = {50, 160, 4}, {120, 170, 4}, {600, 180, 4}
  edges[#edges + 1], edges[#edges + 2], edges[#edges + 3] = {'n4', 's1'}, {'s1', 's2'}, {'s2', 's3'}
  local W = begin{nodes = nodes, edges = edges, x = 1.5, y = 40, speed = 30.5}
  local list = block(W, {-2.6, 2.6}, {})
  W.walls = {{5.6, 175, 5.6, 700}, {-5.6, 100, -5.6, 700}}
  run(W, 20, list, function() return W.car.x > 100 end)
  check('road closed behind a junction: takes the side road', W.car.x > 100 and crash(W) < 2, string.format('crash %.0f m/s, over the edge %.1f m  [%s]', crash(W), W.worstOff, words(W)))
end)

---------------------------------------------------------------------------------------------------
scenario('bend', function()
  for _, grip in ipairs({0.9, 0.5}) do
    for _, b in ipairs({{70, 90}, {40, 90}, {25, 100}}) do
      for _, fast in ipairs({1, 1.1, 1.2}) do -- 1.1: comes in 10 % faster than the game's plan allows, after a bump for example
        local lead = 260
        local nodes, edges = road({{lead, 0}, {b[1] * math.rad(b[2]), b[2]}, {300, 0}}, 4.5)
        local W = begin{nodes = nodes, edges = edges, x = 1.5, y = 10, speed = 25, grip = grip}
        local kicked
        run(W, 30, nil, function()
          if fast > 1 and not kicked and W.car.y > lead - 5 then kicked = true; W.car.u = W.car.u * fast end
          return abs(W.car.yaw - math.rad(b[2])) < 0.1 and W.car.x > b[1] + 60
        end)
        -- 20 % too fast is more than the tyres can do at first: only to see how far out it gets
        local show = fast > 1.15 and function(name, _, text) print(string.format('info  %-62s %s', name, text)) end or check
        show(string.format('bend %d m, grip %.1f%s: stays on the road', b[1], grip, fast > 1 and string.format(', %.0f %% too fast', fast * 100 - 100) or ''), W.worstOff < (fast > 1 and 0.8 or 0.4), string.format('over the edge %.1f m for %.1f s, %.1f s in all, helped %.0f %% of the time  [%s]', W.worstOff, W.off, W.time, (W.helped or 0) / W.time * 100, words(W)))
      end
    end
  end
end)

---------------------------------------------------------------------------------------------------
scenario('corner of a car', function() -- its nose against the rear corner of a police car that stands in front
  for _, side in ipairs({-1, 1}) do
    local W = begin{nodes = straight, edges = straightEdges, x = 0, y = 440, speed = 0, behind = 12}
    W.addCar(3, side * 1.3, 440 + 4.9, 0, 1, 0)
    local out = run(W, 25, nil, function() return W.car.y > 462 end)
    check('nose against a rear ' .. (side < 0 and 'right' or 'left') .. ' corner: gets round it', out and true or false, string.format('%.1f s  [%s]', W.time, words(W)))
  end
  -- the same with a car that crawls on, so that it is never quite standing still
  local W = begin{nodes = straight, edges = straightEdges, x = 0, y = 440, speed = 1, behind = 12}
  local c = W.addCar(3, 0.9, 440 + 4.9, 0, 1, 1.4)
  local out = run(W, 25, nil, function() return W.car.y > c.y + 9 or W.car.y < 412 end)
  check('pushing a car that crawls on at 1.4 m/s: gets round it', out and true or false, string.format('%.1f s  [%s]', W.time, words(W)))
  -- and spikes right behind that car
  W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 440, speed = 0, behind = 12}
  W.addCar(3, 2.6, 440 + 4.9, 0, 1, 0)
  W.strips = {{-5, 462, 0.6, 462}}
  out = run(W, 30, {{kind = 1, x = -2.2, y = 462, dx = 0, dy = 1, half = 2.8, gap = 5, width = 4.4}}, function() return W.car.y > 475 end)
  check('gets free with a strip right behind that car: not into the spikes', out and W.stripHits == 0, string.format('%.1f s, strips hit %d  [%s]', W.time, W.stripHits, words(W)))
end)

---------------------------------------------------------------------------------------------------
scenario('roundabout', function()
  for turn = 1, 3 do
    local nodes, edges = {}, {}
    local R = 18
    for i = 0, 11 do nodes['r' .. i] = {R * cos(i * pi / 6), R * sin(i * pi / 6), 4}; edges[#edges + 1] = {'r' .. i, 'r' .. (i + 1) % 12, 1, true} end
    for k = 0, 3 do
      local a = k * pi / 2
      for i = 1, 12 do
        local d = R + i * 30
        nodes['a' .. k .. '_' .. i] = {d * cos(a), d * sin(a), 4}
        edges[#edges + 1] = {i == 1 and 'r' .. k * 3 or 'a' .. k .. '_' .. i - 1, 'a' .. k .. '_' .. i}
      end
    end
    math.randomseed(turn)
    local W = begin{nodes = nodes, edges = edges, x = 1, y = -130, speed = 15}
    if turn > 1 then W.car.x, W.car.y, W.car.yaw, W.car.u = R, -2, 0, 8 end -- already going round
    W.cars[2].script = function(c) -- the police stay in the middle of things, right behind it
      local rx, ry = W.car.x - c.x, W.car.y - c.y
      local d = sqrt(rx * rx + ry * ry)
      c.dx, c.dy, c.speed = rx / d, ry / d, d > 10 and min(20, W.car.u + (d - 14)) or 0
    end
    local rounds, last = 0, nil
    local out = run(W, 60, nil, function()
      local d = sqrt(W.car.x ^ 2 + W.car.y ^ 2)
      local a = math.atan2(W.car.y, W.car.x)
      if d < 30 and last then local t = a - last; if t > pi then t = t - 2 * pi elseif t < -pi then t = t + 2 * pi end rounds = rounds + t / (2 * pi) end
      last = a
      return d > 70 and W.time > 12
    end)
    check('roundabout ' .. turn .. ': leaves within 1.6 rounds', out and abs(rounds) < 1.6, string.format('%.1f rounds, %.0f s  [%s]', rounds, W.time, words(W)))
  end
end)

---------------------------------------------------------------------------------------------------
scenario('limp', function() -- how damage is reported
  local W = begin{nodes = straight, edges = straightEdges, x = 0, y = 40, speed = 0}
  local tele
  local sendBefore = obj.queueGameEngineLua
  obj.queueGameEngineLua = function(_, text) local n = text:match('limp=([%d.]+)') if n then tele = tonumber(n) else sendBefore(obj, text) end end
  local watcher = W.load('watcher')
  local engine, shafts = {outputTorqueState = 1}, {}
  powertrain.getDevice = function() return engine end
  powertrain.getDevices = function() return shafts end
  local function read() watcher.start() watcher.updateGFX(1 / 60) return tele end
  local new = read()
  wheels.wheels[0].isTireDeflated = true
  local one = read()
  for i = 0, 3 do wheels.wheels[i].isTireDeflated = true end
  local four = read()
  shafts = {{isBroken = true}, {}}
  local shaft = read()
  engine.isDisabled = true
  local dead = read()
  check('limp: 0 new, small with one flat, over 0.3 after spikes, 1 with a dead engine', new == 0 and one > 0.05 and one < 0.3 and four > 0.3 and shaft > four and dead == 1, string.format('%s %s %s %s %s', new, one, four, shaft, dead))
end)

scenario('leaves no trace', function() -- stop() gives the game's AI its own settings back
  local W, F = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 40, speed = 20}
  local before = ai.getParameters().staticFrictionCoefMult
  run(W, 3, block(W, {-2.5}, {{0.2, 5}}))
  local map = W.brain.getMapData()
  local during = ai.getParameters().staticFrictionCoefMult
  F.stop()
  local p, clean = ai.getParameters(), true
  for _, links in pairs(map.graph) do for _, link in pairs(links) do if link.drivability ~= 1 then clean = false end end end
  local asked = #W.doing
  run(W, 2)
  check('stop() restores settings, roads and path finding', during ~= 0.95 and p.staticFrictionCoefMult == 0.95 and p.underSteerBrakeControl == 'on' and clean and rawget(map, 'getFleePath') == nil and #W.doing == asked, string.format('%s -> %s, %s', during, p.staticFrictionCoefMult, p.underSteerBrakeControl))
end)

scenario('slower car', function() -- a police car ahead at 15 m/s, in its lane
  local W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 40, speed = 30}
  local c = W.addCar(3, 1.5, 130, 0, 1, 15)
  local out = run(W, 20, nil, function() return W.car.y > c.y + 20 end)
  check('overtakes a police car at 15 m/s without touching it', out and crash(W) == 0 and W.worstOff < 1, string.format('crash %.0f m/s, %.1f s, over the edge %.1f m  [%s]', crash(W), W.time, W.worstOff, words(W)))
end)

---------------------------------------------------------------------------------------------------
-- Its own width: things next to its line, not on it
scenario('width', function()
  local function drive(name, cars, poles, walls, o)
    if os.getenv('ONE') and not name:find(os.getenv('ONE'), 1, true) then return end
    local clips, worst, through, time = 0, 0, 0, 0
    for run_ = 1, 4 do
      local W = begin{nodes = straight, edges = straightEdges, x = 1.5, y = 40 + run_ * 1.7, speed = o and o.speed or 26}
      W.walls, W.poles = walls or {}, poles
      local list = block(W, cars, {}, o and o.gap, o and o.width)
      local out = run(W, 22, list, function() return W.car.y > BLOCK + 60 end)
      clips, worst, through, time = clips + (W.clips or 0) + #W.crashes, max(worst, crash(W)), through + (out and 1 or 0), time + W.time / 4
      if trace then print(words(W)) end
    end
    check('width: ' .. name, clips == 0 and through == 4, string.format('%d of 4 through, touched something %d times, worst %.0f m/s, %.0f s', through, clips, worst, time))
  end
  drive('gap on the right with a pole at its edge', {-2.5}, {{4.6, BLOCK - 1, 0.15}}, nil, {gap = 2.5, width = 5})
  drive('a pole just before the gap', {-2.5}, {{4.0, BLOCK - 13, 0.15}}, nil, {gap = 2.5, width = 5})
  drive('trees along the way over the verge', {-2.6, 2.6}, {{6.1, BLOCK - 22, 0.25}, {9.6, BLOCK + 2, 0.25}, {6.3, BLOCK + 20, 0.25}}, nil)
  drive('trees on both verges, room between them when slow', {-2.6, 2.6}, {{6.1, BLOCK - 22, 0.25}, {9.8, BLOCK + 2, 0.25}, {-6.1, BLOCK - 22, 0.25}, {-9.8, BLOCK + 2, 0.25}}, nil)
  drive('2.9 m between two poles, off the middle', {}, {{-1.6, BLOCK, 0.15}, {1.6, BLOCK, 0.15}, {-4.4, BLOCK, 0.15}, {4.4, BLOCK, 0.15}})
  drive('a barrier that ends in the gap', {-3}, {}, {{3.6, BLOCK - 14, 3.6, BLOCK + 12}, {3.6, BLOCK - 14, 5.4, BLOCK - 14}}, {gap = 1.8, width = 3.6})
  drive('a pole on the road, no police', {}, {{1.9, BLOCK, 0.15}})
end)

---------------------------------------------------------------------------------------------------
-- Boxed in or blocked: how long until it is on its way again
scenario('boxed', function()
  local walls = {{5.6, -100, 5.6, 1100}, {-5.6, -100, -5.6, 1100}}
  local function free(name, cars, most, o)
    if os.getenv('ONE') and not name:find(os.getenv('ONE'), 1, true) then return end
    o = o or {}
    local sum, done, worst, said = 0, 0, 0, ''
    for i = 1, 4 do
      local W = begin{nodes = straight, edges = straightEdges, x = (o.x or 0) + i * 0.1, y = 440, yaw = o.yaw, speed = 0, behind = 40, chaser = false, target = 10}
      W.walls = o.open and {} or walls
      for k, c in ipairs(cars) do W.addCar(9 + k, c[1], c[2] + 400, c[3] or 0, c[4] or 1, 0).loose = o.loose end
      local out = run(W, 40, nil, function() return (W.car.x - (o.x or 0)) ^ 2 + (W.car.y - 440) ^ 2 > 25 * 25 end)
      sum, done, worst, said = sum + W.time / 4, done + (out and 1 or 0), max(worst, W.time), words(W)
    end
    check('boxed: ' .. name, done == 4 and worst < most, string.format('%d of 4 free, %.1f s on average, longest %.1f s  [%s]', done, sum, worst, said))
  end
  free('car in front and behind, a way out on the left', {{0.2, 34.6}, {0.6, 45.4}, {2.6, 40}}, 14)
  free('car across the road in front, one behind to the side', {{1, 46, 1, 0.1}, {3, 33}}, 14)
  free('nose against a wall, police behind', {{3.4, 33}, {0, 28}}, 14, {x = 2, yaw = 1.2})
  free('cars on all sides that can be shoved', {{0, 34.9}, {0, 45.1}, {2.2, 40}, {-2.2, 40}}, 30, {loose = true})
end)

print(string.format('RESULT: %d of %d ok', ran - bad, ran))
