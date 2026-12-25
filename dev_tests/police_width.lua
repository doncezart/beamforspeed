-- A police car with its real driver follows a way that leads past poles, trees and barrier ends. Does it touch them with its sides?
-- run_lua.py dev_tests/police_width.lua      env MOD = other version of the mod
local world = dofile('dev_tests/suspect_world.lua')
local MOD = os.getenv('MOD') or 'policecommand'
local sin, cos, max, floor = math.sin, math.cos, math.max, math.floor
local bad, ran = 0, 0
local function scene(name, line, poles, walls, speed)
  local clips, worst, through, time = 0, 0, 0, 0
  for try = 1, 6 do
    local nodes, edges = {n0 = {0, 0, 5}}, {}
    for i = 1, 40 do nodes['n' .. i] = {line(i * 15), i * 15, 5}; edges[i] = {'n' .. i - 1, 'n' .. i} end
    local W = world{nodes = nodes, edges = edges, x = line(20), y = 20 + try * 1.3, speed = speed, mod = MOD}
    W.poles, W.walls = poles, walls or {}
    local D = W.load('driver')
    local timer = 0
    for _ = 1, 25 * 60 do
      timer = timer - 1 / 60
      if timer <= 0 then
        timer = 0.1
        local path = {}
        local y = W.car.y + 6
        for i = 0, 12 do path[#path + 1], path[#path + 2] = line(y + i * 7), y + i * 7 end
        D.drive(path[25], path[26], 0, speed, false, {}, path, {}, {line(W.car.y), W.car.y, 0, 1, 5, 5})
      end
      W.step()
      if W.car.y > 330 then break end
    end
    clips, through, time = clips + (W.clips or 0) + #W.crashes, through + (W.car.y > 330 and 1 or 0), time + W.time / 6
    for _, c in ipairs(W.crashes) do worst = max(worst, c.speed) end
  end
  ran = ran + 1
  local good = clips == 0 and through == 6
  if not good then bad = bad + 1 end
  print(string.format('%s %-52s %d of 6 through, touched something %d times, worst %.0f m/s, %.0f s', good and 'ok   ' or 'FAIL ', name, through, clips, worst, time))
end
local function straight() return 1.5 end
for _, v in ipairs({15, 28}) do
  local s = string.format(' at %.0f km/h', v * 3.6)
  scene('pole on the line' .. s, straight, {{1.6, 200, 0.15}}, nil, v)
  scene('pole that only the right side touches' .. s, straight, {{2.4, 200, 0.15}}, nil, v)
  scene('pole that only the left side touches' .. s, straight, {{0.6, 200, 0.15}}, nil, v)
  scene('2.7 m between two poles, half a metre off' .. s, straight, {{0.65, 200, 0.15}, {3.35, 200, 0.15}}, nil, v)
  scene('barrier that ends on its side' .. s, straight, {}, {{2.2, 190, 2.2, 230}, {2.2, 190, 5, 190}}, v)
  scene('a slalom of three trees' .. s, straight, {{2.2, 180, 0.3}, {-0.6, 215, 0.3}, {2.2, 250, 0.3}}, nil, v)
  scene('bend with poles on its inner edge' .. s, function(y) return 12 * sin(y / 45) end, {{12 * sin(100 / 45) + 1.15, 100, 0.15}, {12 * sin(212 / 45) + 1.15, 212, 0.15}, {12 * sin(280 / 45) - 1.15, 280, 0.15}}, nil, v)
end
print(string.format('RESULT: %d of %d ok', ran - bad, ran))
