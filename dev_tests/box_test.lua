-- The box they agree on (boxin.lua) and the behaviours of single cars (roles.lua), in the world of tactics_test.lua with a suspect that has a mind of its own.
-- Usage: python dev_tests/run_lua.py dev_tests/box_test.lua   (LOG=1 prints one chase)
local file = assert(io.open('dev_tests/tactics_test.lua')); local text = file:read('*a'); file:close()
local a = assert(text:find('do -- a car waiting ahead', 1, true)); local b = assert(text:find("print(bad == 0", 1, true))
local head, n = text:sub(1, a - 1):gsub('offRoad = false,', 'offRoad = false, fury = w.o.fury, heat = w.o.heat,'); assert(n == 1)
local tests = [[
local LOG = os.getenv('LOG')
-- bumpers: cars can not drive through each other. The suspect wants 'v' and brakes for whoever is in front of it (a bit late)
local function solid(w, want)
  local s = w.sus
  local go = want
  for _, u in ipairs(w.units) do
    local gap, side = u.y - s.y - 5, abs(u.x - s.x)
    if side < 1.9 and u.y > s.y and gap < 0.2 then s.speed = min(s.speed, u.speed + 0.5); u.speed = max(u.speed, s.speed - 0.5) end
    if side < 1.9 and u.y < s.y and s.y - u.y < 5 then u.speed = min(u.speed, s.speed) end
  end
  s.speed = max(0, s.speed + max(-9 * DT, min(4 * DT, go - s.speed)))
end
local function chase(seed, o)
  local r = seed * 7919 % 2147483647; local function random() r = r * 48271 % 2147483647 return r / 2147483647 end
  o.random, o.cars = random, o.cars or {{s = -14}, {s = -24, x = -1.8}, {s = -34}, {s = 150, speed = 20, lead = true}}
  o.speed = o.speed or 30
  local w = world(o); w.roles, w.shut, w.first, w.text = {}, 0, nil, nil
  for _, u in ipairs(w.units) do u.officer = require('policecommand/lib/officers').new(u.id, random) end
  local v = o.speed
  run(w, o.seconds or 60, function(u, w)
    if u.id == 1 then solid(w, v); if w.sus.y > 3400 then local back = 2600; w.sus.y = w.sus.y - back; for _, k in ipairs(w.units) do k.y = k.y - back; k.lineL = nil end; w.T = Path.newTracker() end end
    if u.role and not u.solo and not w.team.boxIn then w.roles[u.role.name] = (w.roles[u.role.name] or 0) + DT end
    local p = w.team.boxIn; if p and p.call and w.team.wantAhead then w.asked = true end
    if p and p.phase == 'hold' and not p.seen then p.seen = true; w.shut = w.shut + 1; w.first = w.first or w.t; w.speeds = {w.sus.speed} end
    if p and p.seen then w.low = min(w.low or 99, w.sus.speed) end
    if LOG and u.id == #w.units and math.floor(w.t * 2) ~= w.last then w.last = math.floor(w.t * 2)
      local l = {string.format('%5.1f sus %4.1f box %s', w.t, w.sus.speed, p and p.phase or '-')}
      for _, k in ipairs(w.units) do l[#l + 1] = string.format('%5.0f/%4.1f %4.1f %-26s', k.s, k.l, k.speed, (k.text or ''):sub(1, 26)) end print(table.concat(l, ' | ')) end
  end)
  return w
end
local boxes, shut, low, kinds, times = 0, 0, 0, {}, {}
for seed = 1, LOG and 1 or 20 do
  local w = chase(seed, {heat = 4}); boxes = boxes + (w.team.boxes or 0); if w.shut > 0 then shut = shut + 1; times[#times + 1] = w.first; if w.low < 8 then low = low + 1 end end
  if w.team.boxWhy then kinds[w.team.boxWhy] = (kinds[w.team.boxWhy] or 0) + 1 end
end
for k, v in pairs(kinds) do print('      ended: ' .. k .. ' x' .. v) end
check('with a car ahead, they shut a box in most chases', shut >= 12, shut .. ' of 20, ' .. boxes .. ' tried')
check('and it slows the suspect down', low >= 10, low .. ' of 20 below 8 m/s')
if not LOG then
  local far = {{s = -14, top = 31}, {s = -24, x = -1.8, top = 31}, {s = -34, top = 31}}; local w = chase(3, {heat = 4, cars = far, seconds = 26})
  check('nobody ahead: they ask for a car in front', w.asked, w.team.boxWhy or '')
  local sum, all = 0, {}
  for seed = 1, 12 do local w = chase(seed + 50, {heat = 4, cars = {{s = -14}, {s = -24, x = -1.8}, {s = -40}, {s = 20}, {s = 45}}}); for k, v in pairs(w.roles) do all[k] = (all[k] or 0) + v; sum = sum + v end end
  local list, top, used = {}, 0, 0; for k, v in pairs(all) do list[#list + 1] = string.format('%s %.0f%%', k, 100 * v / sum); top = max(top, v / sum); if v / sum > 0.008 then used = used + 1 end end; table.sort(list)
  check('many different behaviours, none of them all the time', used >= 9 and top < 0.4, table.concat(list, ', '))
  w = chase(5, {level = 1}); check('calm: no box plan and no roles', not w.team.boxes and not next(w.roles))
end
]]
assert(loadstring(head .. tests .. text:sub(b), '@box_test'))(...)
