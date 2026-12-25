-- Hiding from the helicopter in a forest, and being put somewhere else: lib/air.lua on flat ground with made-up woods.
-- Run: python dev_tests/run_lua.py dev_tests/hide_test.lua      MOD=<mod folder> SEED=n compares with another version (numbers only)
local MOD = os.getenv('MOD') or 'policecommand'
package.path = '?.lua;C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/?.lua;' .. package.path
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', MOD .. '/lua/ge/extensions/'))) end
local air = MOD == 'policecommand' and require('/lua/ge/extensions/policecommand/lib/air') or dofile(MOD .. '/lua/ge/extensions/policecommand/lib/air.lua')
local failed, count = 0, 0
local function check(ok, text) if os.getenv('MOD') then return end count = count + 1 if not ok then failed = failed + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local seed = tonumber(os.getenv('SEED') or 1) * 7919
local function random() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
for _ = 1, 10 do random() end

-- woods from x 0 to 400: a tree every `apart` m, or none
local function drive(name, apart, how, seconds)
  local cells, S = {}, 16
  if apart then for x = 0, 400, apart do for y = -200, 200, apart do
    local tx, ty = x + (random() - 0.5) * apart * 0.8, y + (random() - 0.5) * apart * 0.8
    local k = math.floor(tx / S) * 1000 + math.floor(ty / S)
    cells[k] = cells[k] or {} local c = cells[k] c[#c + 1] = {tx, ty, 2.6 + 2 * random(), 12 + 7 * random()}
  end end end
  local list = {}
  local function cover(x, y, z, ex, ey, ez) -- like helicopter.lua: what stands within 15 m, moved towards the eye
    local ox, oy = ex - x, ey - y local len = math.sqrt(ox * ox + oy * oy) local shift = len > 1 and math.min(6, len / 4) / len or 0
    local cx, cy, n = x + ox * shift, y + oy * shift, 0
    for i = math.floor((cx - 15) / S), math.floor((cx + 15) / S) do for j = math.floor((cy - 15) / S), math.floor((cy + 15) / S) do
      for _, t in ipairs(cells[i * 1000 + j] or {}) do if (t[1] - cx) ^ 2 + (t[2] - cy) ^ 2 < 225 then
        list[n + 1], list[n + 2], list[n + 3], list[n + 4], list[n + 5] = t[1], t[2], 0, t[3], t[4] n = n + 5 end end end end
    return n > 0 and air.shade(list, n, x, y, z, ex, ey, ez) or 0
  end
  local world = {ground = function() return 0 end, clear = function() return true end, cover = cover}
  local h = air.new({random = random, fuel = 1e6})
  local car = {x = -500, y = 0, z = 0, vx = 0, vy = 0, speed = 0, radio = true}
  local flips, seen, n, was, hideIn, first = 0, 0, 0, nil, 0, nil
  for i = 1, seconds * 30 do
    local t, dt = i / 30, 1 / 30
    local v = how(t, car) car.vx, car.speed = v, math.abs(v) car.x = car.x + v * dt
    car.radio = car.x < 0
    hideIn = hideIn - dt
    if air.thicket and hideIn <= 0 then hideIn = 0.4 local now = air.thicket(cover, car.x, car.y, 0.7) car.hide = (car.hide or now) + (now - (car.hide or now)) * 0.3 end
    air.update(h, car, world, dt) while #h.news > 0 do table.remove(h.news) end
    if car.x > 150 then
      n = n + 1 if h.sees then seen = seen + 1 end
      if was ~= nil and was ~= h.sees then flips = flips + 1 end was = h.sees
    end
  end
  print(string.format('    %-34s seen %3.0f %% of the time, changed %3d times in %.0f s, leaves overhead %.2f', name, 100 * seen / math.max(1, n), flips, n / 30, car.hide or -1))
  return seen / math.max(1, n), flips
end
local function park(t, c) return c.x < 200 and 20 or 0 end
local function creep(t, c) return c.x < 160 and 20 or 3 * (math.sin(t / 8) > 0 and 1 or -1) end
local function sneak(t, c) return c.x < 160 and 20 or 9 * (math.sin(t / 6) > 0 and 1 or -1) end
for _, w in ipairs({{'thick', 5.5}, {'normal', 8}, {'thin', 12}}) do
  local s1, f1 = drive(w[1] .. ' woods, standing', w[2], park, 180)
  local s2, f2 = drive(w[1] .. ' woods, creeping', w[2], creep, 180)
  local s3, f3 = drive(w[1] .. ' woods, driving about', w[2], sneak, 180)
  if w[1] ~= 'thin' then
    check(s1 < 0.14 and f1 <= 3, 'standing there: lost, and it stays that way')
    check(s2 < 0.18 and f2 <= 5, 'creeping about: the same')
    check(f3 <= 10, 'driving about: no flicker')
  else check(math.max(f1, f2, f3) <= 12, 'a few trees: no flicker either') end
end
local s = drive('open field, standing', nil, park, 120) check(s > 0.9, 'in the open it sees everything')
if air.forget then -- put 900 m away in the middle of a chase
  local world = {ground = function() return 0 end, clear = function() return true end}
  local h = air.new({random = random, fuel = 1e6}) local car = {x = 0, y = 0, z = 0, vx = 20, vy = 0, speed = 20, radio = true}
  for _ = 1, 40 * 30 do car.x = car.x + 20 / 30 air.update(h, car, world, 1 / 30) end
  local ox, sees = car.x, h.sees car.x, car.vx, car.speed, car.radio = car.x + 900, 0, 0, false air.forget(h, car, world)
  local far, ever = 0, false
  for _ = 1, 60 * 30 do air.update(h, car, world, 1 / 30) far = math.max(far, math.abs(h.x - ox)) ever = ever or h.sees end
  check(sees and not ever and far < 420, string.format('put 900 m away: it stays and searches there, at most %.0f m from the place', far))
end
if not os.getenv('MOD') then print(string.format('%d checks, %d failed', count, failed)) end
