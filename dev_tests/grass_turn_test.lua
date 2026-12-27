-- One police car turns round on a road with flat grass on both sides: how far does it go over the edge, and how long does it take?
-- The car is the one of turns.lua. There the edge is a barrier; here the barrier stands 8 m further out and the driver knows about the grass, as in the game.
-- Run: python dev_tests/run_lua.py dev_tests/grass_turn_test.lua    Before: MOD=<older version of the mod>, OLD=1 (only prints)
local f = assert(io.open('dev_tests/turns.lua')); local text = f:read('*a'):gsub('\r', '') f:close()
arg = {'none'}
local r = assert(loadstring(text .. [==[
local GRASS, bad = 8, false
local function run(half, grip, v, lat, length)
  local c = newCar(lat, 0, 0, v, length, length and 2.3); setup(c, half + GRASS)
  local t, over, out, done, no, path = 0, 0, 0, nil, 0, {}
  while t < 45 do t = t + DT
    local x, y, _, dy = front(c)
    local road = look(c, t); road[5], road[6], road[7], road[8] = half, half, GRASS, GRASS
    local cmd = {x = -half * 0.45, y = min(y - 25, -60), speed = 22, cars = {}, road = road}
    if dy < -0.55 then for i = 1, 6 do path[i * 2 - 1], path[i * 2] = -half * 0.45, y - i * 7 end; cmd.path = path end
    step(c, cmd, grip); if c.drv.doing == 'no room to turn' then no = no + DT end
    local worst, all = 0, 0; corners(c, function(px) local d = abs(px) - half; worst = max(worst, d) if d > 0 then all = all + 1 end end)
    over = max(over, worst); if all >= 3 then out = out + DT end
    if dy < -0.7 then done = done or t else done = nil end
    if done and y < -30 then return {time = done, over = over, out = out, no = no} end
  end
  return {over = over, out = out, no = no}
end
for _, w in ipairs({{7}, {8.5}, {10}, {12}, {10, 7.5}}) do
  local times, over, most, out, no, fail, n = {}, 0, 0, 0, 0, 0, 0
  for _, g in ipairs(GRIPS) do for _, v in ipairs({0, 5, 9, 12}) do for _, lat in ipairs({-0.25, 0, 0.25}) do
    local q = run(w[1] * 0.5, g[2], v, lat * w[1], w[2]); n = n + 1
    if q.time then times[#times + 1] = q.time elseif q.no > 0 then no = no + 1 else fail = fail + 1 end
    over, most, out = over + q.over, max(most, q.over), out + q.out
  end end end
  print(string.format('%4.1f m road%s: %d turns, round in %4.1f s, a corner %3.1f m over the edge on average, %3.1f at most, whole car on the grass %3.1f s, drove on to a better place %d, failed %d', w[1], w[2] and ', truck' or '', n, median(times), over / n, most, out / n, no, fail))
  if not os.getenv('OLD') and (fail > 0 or w[1] >= 8.5 and not w[2] and (over / n > 1.8 or out / n > 0.5)) then bad = true print('FAIL  more than two wheels on the grass, or it does not get round') end
end
print(bad and 'RESULT: FAILURES' or 'RESULT: all ok')
]==], '@grass'))()
