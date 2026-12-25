-- town_sim.lua with more cars and more numbers: how often the police hit the suspect, how close they are, how much they wait.
-- Usage as town_sim.lua. env CARS = cars in the chase (3 to 6), POWER = how strong the police cars are (1 = like the suspect), LEVEL = team level, HEAT, FURY
local file = assert(io.open('dev_tests/town_sim.lua')); local text = file:read('*a'); file:close()
local function put(old, new) local a, b = text:find(old, 1, true); assert(a, 'town_sim.lua changed: ' .. old); text = text:sub(1, a - 1) .. new .. text:sub(b + 1) end
put('Tactics.new(3)', 'Tactics.new(tonumber(os.getenv("LEVEL") or 3))')
put('{{13, -3.7}, {13, 0}, {24, -3.7}}', '(function() local l = {{13, -3.7}, {13, 0}, {24, -3.7}, {24, 0}, {35, -3.7}, {35, 0}}; for i = #l, (tonumber(os.getenv("CARS") or 5)) + 1, -1 do l[i] = nil end return l end)()')
put('c.drv.phase = i * 0.3;', 'c.drv.phase = i * 0.3; c.power = tonumber(os.getenv("POWER") or 1.15);')
put('if J > 0.7 then a.sinceCar', 'if not a.u and b.u and J > 0.5 then HIT(a, b, J, t) end; if J > 0.7 then a.sinceCar')
put('env.hazards = {}', 'env.hazards = {}; env.heat, env.fury = tonumber(os.getenv("HEAT") or 4), tonumber(os.getenv("FURY") or 1); WATCH(sus, units, v, S.slide, DT, team)')
put("local only, story = arg[1], arg[2]", "local only, story = arg[1], arg[2]; local A = {}")
put('print(string.format(\'first arrest', 'SHOW(name, r) print(string.format(\'first arrest')
local m = {}
local function clear() m = {contacts = 0, hard = 0, spins = 0, impulse = 0, moving = 0, near = 0, slow = 0, cars = 0, slowT = 0, slowNear = 0, last = -9, lastSpin = -9, by = {}, slowBy = {}, farBy = {}, t = 0} end
clear()
function ADD(l, u, dt) local k = ((u.text or '-') .. (os.getenv('WHY') == '2' and ' {' .. (u.limit or '-') .. (u.offRoad and ' OFF' or '') .. '}' or '')):gsub('Unit %d+', 'N'):gsub('left', 'x'):gsub('right', 'x'); l[k] = (l[k] or 0) + dt end
local function top(by) local l = {}; for k, n in pairs(by) do l[#l + 1] = {n, k} end; table.sort(l, function(a, b) return a[1] > b[1] end); local s = ''; for i = 1, math.min(7, #l) do s = s .. l[i][2] .. string.format(' %.0f, ', l[i][1]) end return s end
function HIT(sus, c, J, t)
  m.impulse = m.impulse + J
  if t - m.last > 1 and J > 0.7 then m.contacts = m.contacts + 1; m.last = t; local k = c.u.text:gsub('left', 'x'):gsub('right', 'x'); m.by[k] = (m.by[k] or 0) + 1 end
  if J > 1.8 and t - (m.lastHard or -9) > 1 then m.hard, m.lastHard = m.hard + 1, t end
end
function WATCH(sus, units, v, slide, dt, team)
  m.t = m.t + dt
  local close = 0
  for _, u in ipairs(units) do if not u.out then
    local d = math.sqrt((u.x - sus.x) ^ 2 + (u.y - sus.y) ^ 2); if d < 30 then close = close + 1 end
    if v > 6 then m.cars = m.cars + dt; if (u.wantSpeed or 9) < 8.3 and not (u.solo and u.solo.job == 'post') then m.slow = m.slow + dt; ADD(m.slowBy, u, dt) end; if d > 30 then ADD(m.farBy, u, dt) end end end end
  if v > 3 then m.moving = m.moving + dt; if close > 0 then m.near = m.near + dt end end
  if v < 11 and not team.caught then m.slowT = m.slowT + dt; m.slowNear = m.slowNear + close * dt end
  if slide > 0.6 and m.t - m.last < 2.5 and m.t - m.lastSpin > 4 then m.spins, m.lastSpin = m.spins + 1, m.t end
end
function SHOW(name, r)
  local min = m.moving / 60
local s = top(m.by); if os.getenv('WHY') then print('SLOW ' .. top(m.slowBy)); print('FAR  ' .. top(m.farBy)) end
  print(string.format('FURY %s | arrest %d first %.0f moving %.1f | contacts %d hard %d spins %d impulse %.0f | near %.1f | slowcars %.1f of %.1f | slowT %.1f slowNear %.1f | hits %d worst %.0f crash %d wrecked %d turns %d | pits %d', name, r.first and 1 or 0, r.first or 170, m.moving, m.contacts, m.hard, m.spins, m.impulse, m.near, m.slow, m.cars, m.slowT, m.slowNear, r.hits, r.worst * 3.6, r.crash, r.wrecked or 0, r.turns or 0, r.team.hits) .. ' | ' .. s)
  clear()
end
assert(loadstring(text, '@town_sim.lua'))(...)
