-- The suspect against random roads: bends, a roadblock with one gap, poles, trees and barriers around it. Counts what it touches.
-- run_lua.py dev_tests/suspect_random.lua <first seed> <last seed> [story seed]     env MOD = other version of the mod, for comparing
local world = dofile('dev_tests/suspect_world.lua')
local MOD = os.getenv('MOD') or 'policecommand'
local from, to, story = tonumber(arg[1]), tonumber(arg[2]), tonumber(arg[3])
local sin, cos, sqrt, abs, max, min = math.sin, math.cos, math.sqrt, math.abs, math.max, math.min
local runs, clips, hard, through, time, touched, cars = 0, 0, 0, 0, 0, 0, 0
for seed = from, to do
  if not story or seed == story then
    math.randomseed(seed * 7919) for _ = 1, 5 do math.random() end
    local function r(a, b) return a + (b - a) * math.random() end
    local half, amp, wave, ph = r(4, 6), r(0, 14), r(45, 90), r(0, 6)
    local function line(y) return amp * sin(y / wave + ph) end
    local function at(y, side) -- a point beside the road
      local s = (line(y + 1) - line(y - 1)) / 2
      local n = sqrt(1 + s * s)
      return line(y) + side / n, y - side * s / n, s / n, 1 / n
    end
    local nodes, edges = {}, {}
    for i = 0, 60 do nodes['n' .. i] = {line(i * 15), i * 15, half}; if i > 0 then edges[i] = {'n' .. i - 1, 'n' .. i} end end
    local x0, y0, dx0, dy0 = at(60, r(-1, 1))
    local speed = r(18, 30)
    local W = world{nodes = nodes, edges = edges, x = x0, y = y0, yaw = math.atan2(dx0, dy0), speed = speed, mod = MOD}
    local F = W.load('fugitive')
    W.addCar(2, x0 - dx0 * 25, y0 - dy0 * 25, dx0, dy0, speed, 4.9, 2, function(c)
      local rx, ry = W.car.x - c.x, W.car.y - c.y
      local d = sqrt(rx * rx + ry * ry)
      if d > 12 then c.dx, c.dy, c.speed = rx / d, ry / d, min(45, max(0, W.car.u + (d - 25) * 0.5)) else c.speed = 0 end
    end)
    ai.setMode('flee') ai.setTargetObjectID(2) ai.driveInLane('off') F.start(2)
    local block = r(230, 280)
    local gap, wide = r(-half + 1, half - 1), r(2.7, 4.2) -- the way through, always passable
    local list = {}
    for s = -1, 1, 2 do for k = 0, 1 do
      local side = gap + s * (wide / 2 + 2.5 + k * 5.2)
      if abs(side) < half + 1.5 then
        local x, y, dx, dy = at(block + k, side)
        W.addCar(20 + s + k * 2, x, y, dy, -dx, 0, 4.9, 2)
        list[#list + 1] = {kind = 2, x = x, y = y, dx = dx, dy = dy, half = 2.45, gap = gap - side, width = wide}
      end
    end end
    local function clearOf(y, side, spare) return abs(y - block) > 14 or abs(side - gap) > wide / 2 + spare end
    for _ = 1, 16 do
      local y = r(block - 75, block + 70)
      local s = math.random() < 0.5 and -1 or 1
      local side = s * (math.random() < 0.35 and r(half * 0.55, half) or r(half, half + 4))
      local lonely = true
      for _, p in ipairs(W.poles) do if (p[4] - y) ^ 2 + (p[5] - side) ^ 2 < 14 ^ 2 and p[5] * side > 0 or abs(p[4] - y) < 14 and abs(p[5] - side) < 4 then lonely = false end end
      if lonely and clearOf(y, side, 0.25) then local x, yy = at(y, side); W.poles[#W.poles + 1] = {x, yy, r(0.1, 0.3), y, side} end
    end
    for s = -1, 1, 2 do
      if math.random() < 0.5 then
        local a, b, side = block - r(20, 70), block + r(-10, 60), s * (half + r(0.1, 1.2))
        if clearOf(block, side, 0.25) or b < block - 14 then
          for y = a, b, 5 do local x1, y1 = at(y, side) local x2, y2 = at(y + 5, side); W.walls[#W.walls + 1] = {x1, y1, x2, y2} end
        end
      end
    end
    local timer, last, mine, out = 0, 0, 0, false
    for i = 1, 40 * 60 do
      timer = timer - 1 / 60
      if timer <= 0 then timer = 0.3; F.hazards(W.hazardList(list)) end
      W.step()
      local hit = W.contact and W.contact > W.time - 0.02
      if hit and W.time - last > 1 then mine = mine + 1; if story then print(string.format('   TOUCH t %.1f x %.1f y %.1f v %.1f side %.1f half %.1f', W.time, W.car.x, W.car.y, W.car.u, W.car.x - line(W.car.y), half)) end end
      if hit then last = W.time end
      if story and i % 15 == 0 then print(string.format('   t %.1f y %.1f side %.2f v %.1f %s %s', W.time, W.car.y, W.car.x - line(W.car.y), W.car.u, ai.mode, W.doing[#W.doing] or '')) end
      if W.car.y > block + 90 then out = true break end
    end
    if story then print('   block', block, 'gap', gap, 'wide', wide) for _, p in ipairs(W.poles) do print(string.format('   pole y %.1f side %.2f', p[4], p[5])) end end
    runs, through, time = runs + 1, through + (out and 1 or 0), time + W.time
    clips, touched = clips + mine, touched + (mine > 0 and 1 or 0)
    for _, c in ipairs(W.crashes) do if c.speed > 5 then hard = hard + 1 end end
    if os.getenv('LIST') then io.write(seed, ':', mine, out and ' ' or '! ') end
  end
end
print(string.format('\n%d runs, %d through, touched something in %d of them, %d touches in all, %d hard hits, %.1f s on average', runs, through, touched, clips, hard, time / runs))
