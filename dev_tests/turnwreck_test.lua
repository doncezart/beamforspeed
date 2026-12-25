-- One police car turns round between two barriers while wrecks and other cars stand near it: does it get round, and does it run into them?
-- The car model is the one of turns.lua. The cars are not solid here, contact is only counted. Before: MOD=<installed mod> OLD=1 (OLD: the game
-- side of that version left out what stands beside and behind the car). Run: python dev_tests/run_lua.py dev_tests/turnwreck_test.lua
local f = assert(io.open('dev_tests/turns.lua')); local text = f:read('*a'); f:close()
arg = {'none'}
local r = assert(loadstring(text .. [==[
local OLD, abs, max = os.getenv('OLD'), math.abs, math.max
local function one(half, grip, lat, cars)
  local c = newCar(lat, 0, 0, 0); setup(c, half); local t, no, done, hits, hard, last, moves, gear = 0, 0, nil, 0, 0, -9, 0, 1
  while t < 45 do t = t + DT
    local x, y, dx, dy = front(c); local seen = {}
    for _, o in ipairs(cars) do
      local rx, ry = o[1] - x, o[2] - y; local ahead, side = rx * dx + ry * dy, abs(rx * dy - ry * dx)
      if OLD and ahead > -8 and side < 9 and rx * rx + ry * ry < 144 or not OLD and (o[1] - c.x) ^ 2 + (o[2] - c.y) ^ 2 < 24 * 24 then for _, v in ipairs({o[1], o[2], o[3], o[4], 0, 4.8}) do seen[#seen + 1] = v end end
    end
    step(c, {x = -half * 0.45, y = math.min(y - 25, -60), speed = 22, cars = seen, road = look(c, t)}, grip)
    if c.drv.doing == 'no room to turn' then no = no + DT end
    if c.gear ~= gear then gear, moves = c.gear, moves + 1 end
    x, y, dx, dy = front(c)
    for _, o in ipairs(cars) do for k = -4, 4 do for w = -1, 1 do
      local px, py = o[1] + o[3] * 0.6 * k + o[4] * w * 0.95, o[2] + o[4] * 0.6 * k - o[3] * w * 0.95
      local a, b = (px - x) * dx + (py - y) * dy, abs((px - x) * dy - (py - y) * dx)
      if a < 0 and a > -c.length and b < c.width * 0.5 and abs(c.vf) > 0.4 then if t - last > 1 then hits = hits + 1 if abs(c.vf) > 1.4 then hard = hard + 1 end end last = t end end end end
    if dy < -0.7 then done = done or t else done = nil end
    if done and t - done > 0.6 then return done, no, hits, hard, moves end
  end
  return nil, no, hits, hard, moves
end
local n, ok, gaveUp, stuck, hits, hard, times, moves, clean = 0, 0, 0, 0, 0, 0, {}, 0, 0
local LAY = {{{-1.5, 9, 1, 0}}, {{2, -10, 0, 1}}, {{-2.5, 2, 0, 1}}, {{-2.5, 7, 0.7, 0.7}, {2.5, -9, 1, 0}}, {{0, 11, 1, 0}, {-2.6, -8, 0, 1}}, {{-2.8, 4, 0, -1}, {-2.8, 11, 0, -1}, {-2.8, -3, 0, -1}}}
for _, half in ipairs({4.5, 6, 8}) do for _, g in ipairs(GRIPS) do for _, cars in ipairs(LAY) do for _, lat in ipairs({half * 0.5, half - 1.4}) do
  local t, no, h, hd, mv = one(half, g[2], lat, cars); n, hits, hard, moves = n + 1, hits + h, hard + hd, moves + mv
  if t then ok = ok + 1 times[#times + 1] = t if h == 0 then clean = clean + 1 end elseif no > 0 then gaveUp = gaveUp + 1 else stuck = stuck + 1 end
end end end end
print(string.format('%d turns with wrecks beside, behind and in front: %d got round (%d without touching one), median %.1f s; %d drove on to a better place, %d still at it after 45 s; %d contacts, %d of them hard; %.1f gear changes each',
  n, ok, clean, median(times), gaveUp, stuck, hits, hard, moves / n))
return {stuck = stuck, hard = hard, n = n}
]==], '@turnwreck'))('none')
