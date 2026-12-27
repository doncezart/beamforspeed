-- The player leaves the road and creeps about on the grass, with stops, at heat 10 and eight police cars: how many of them are on top of each other?
-- Usage: crowd_sim.lua [stray|creep]   stray = off the road, creep = slowly along the road with stops.   env MOD = another version, SEEDS, CARS
local file = assert(io.open('dev_tests/town_sim.lua')); local text = file:read('*a'):gsub('\r', ''); file:close()
local function put(old, new) local a, b = text:find(old, 1, true); assert(a, 'town_sim.lua changed: ' .. old); text = text:sub(1, a - 1) .. new .. text:sub(b + 1) end
put('{{13, -3.7}, {13, 0}, {24, -3.7}}', '(function() local l = {} for i = 1, tonumber(os.getenv("CARS") or 8) do l[i] = {13 + 11 * math.floor((i - 1) / 2), i % 2 == 1 and -3.7 or 0} end return l end)()')
put('env.hazards = {}', 'env.hazards = {}; env.heat, env.fury = 10, 1; CROWD(sus, units, v, DT, t)')
put("local only, story = arg[1], arg[2]", "local only, story = arg[1], arg[2]; for seed = 1, tonumber(os.getenv('SEEDS') or 3) do CLEAR() local r = run(only or 'stray', seed, 110) SHOWCROWD(only or 'stray', seed, r) end os.exit(0)")
put("local function nearestRoute(", [[
do local base = makers.town
  local function made(off) return function() local inner, start = base(); local from, turn, h0
    return function(c, t, dt)
      if t < 14 then local cmd = inner(c, t, dt) if cmd then cmd.speed = math.min(cmd.speed, 16) end from = nil return cmd end
      if not from then from = {c.x, c.y} local nx, ny = nose(c) h0 = {nx, ny} end
      local k = t - 14
      if k % 22 > 13 then return {x = c.x + h0[1] * 9, y = c.y + h0[2] * 9, speed = 0} end -- stops for nine seconds
      if not off then local cmd = inner(c, t, dt) if cmd then cmd.speed = math.min(cmd.speed, 7) end return cmd end
      local a = k * 0.12; local px, py = from[1] + h0[2] * 34 + 16 * sin(a) + h0[1] * k * 0.8, from[2] - h0[1] * 34 + 16 * cos(a) + h0[2] * k * 0.8
      return {x = px, y = py, speed = 7}
    end, start end end
  makers.stray, makers.creep = made(true), made(false)
end
local function nearestRoute(]])
local m
function CLEAR() m = {n = 0, close = 0, most = 0, tight = 0, dirt = 0, moving = 0} end
function CROWD(sus, units, v, dt, t)
  if t < 16 then return end
  m.n = m.n + 1
  local c = 0
  for i, u in ipairs(units) do
    local d = math.sqrt((u.x - sus.x) ^ 2 + (u.y - sus.y) ^ 2)
    if d < 25 then c = c + 1 end
    if u.offRoad then m.dirt = m.dirt + 1 end
    if math.abs(u.speed or 0) > 1 then m.moving = m.moving + 1 end
    for j = i + 1, #units do if (u.x - units[j].x) ^ 2 + (u.y - units[j].y) ^ 2 < 7 * 7 then m.tight = m.tight + 1 end end
  end
  m.close, m.most = m.close + c, math.max(m.most, c)
end
function SHOWCROWD(name, seed, r) local n = math.max(1, m.n)
  print(string.format('CROWD;%s;%d;%.2f;%d;%.2f;%.2f;%.2f;%d;%d;%.0f', name, seed, m.close / n, m.most, m.tight / n, m.dirt / n, m.moving / n, r.crash, r.hits, r.first or 110)) end
assert(loadstring(text, '@crowd'))()
