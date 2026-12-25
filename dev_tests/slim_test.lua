-- Which pieces of a car nobody sits in are not loaded? With the real lists of seven police cars. run_lua.py
local good, bad = 0, 0
local function check(ok, what) if ok then good = good + 1 print('  ok    ' .. what) else bad = bad + 1 print('  FAIL  ' .. what) end end
local S = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/slim.lua')
local ORDER = {additionalVehicleData = {beamforspeedNoScreen = true, beamforspeedClosed = true}}
for _, c in ipairs(dofile('dev_tests/slim_meshes.lua')) do
  local car, all = {flexbodies = {}, props = {}}, #c[2] + #c[3]
  for i, m in ipairs(c[2]) do car.flexbodies[i - 1] = {mesh = m} end
  for i, m in ipairs(c[3]) do car.props[i - 1] = {mesh = m} end
  local n = S.strip(car, ORDER)
  local left, solid, there = {}, true, 0
  for _, list in ipairs({car.flexbodies, car.props}) do
    local k = 0 while list[k] do left[list[k].mesh], k, there = true, k + 1, there + 1 end
    local m = 0 for _ in pairs(list) do m = m + 1 end solid = solid and k == m
  end
  check(solid and there + n == all, string.format('%s: %d of %d pieces are not loaded', c[1], n, all))
  local lost = {}
  for _, m in ipairs(c[2]) do
    local name = m:lower()
    if not left[m] and (name:find('body') and not name:find('underbody') or name:find('door_') or name:find('bumper') or name:find('windshield$') or name:find('fender') or name:find('hood$') or name:find('light') and not name:find('_int$') or name:find('seat') or name:find('_dash$') or name:find('wheel') or name:find('lightbar') or name:find('taillight')) then lost[#lost + 1] = m end
  end
  check(#lost == 0, '  and nothing of its outside is missing' .. (#lost > 0 and ': ' .. table.concat(lost, ', ') or ''))
  if SHOW then local g = {} for _, l in ipairs({c[2], c[3]}) do for _, m in ipairs(l) do if not left[m] and not g[m] then g[m] = true g[#g + 1] = m end end end print(table.concat(g, ' ')) print('LEFT') local h = {} for k in pairs(left) do h[#h + 1] = k end table.sort(h) print(table.concat(h, ' ')) end
end
check(not S.useless('SPOTLIGHT', true) and not S.useless(nil, true) and not S.useless('bastion_pedal_gas') and S.useless('bastion_pedal_gas', true), 'lights stay, pedals too where he may get in')
local car = {flexbodies = {[0] = {mesh = 'x_strut_FL'}, {mesh = 'x_body'}}, props = nil}
check(S.strip(car, {}) == 0 and S.strip(car, nil) == 0 and S.strip(nil, ORDER) == 0 and car.flexbodies[1], 'his own car: everything')
check(S.strip(car, ORDER) == 1 and car.flexbodies[0].mesh == 'x_body' and not car.flexbodies[1], 'the list has no holes')
do -- lamps
  local props, k = {}, 0
  local function add(func, n, mesh) for i = 1, n do props[k] = {func = func, mesh = mesh or 'SPOTLIGHT', lightBrightness = 1, lightCastShadows = true, no = i} k = k + 1 end end
  for _, s in ipairs({'L', 'R'}) do for i = 1, 5 do add('lightbar_' .. s .. i .. '_r', 8) end end
  add('lowhighbeam', 6) add('steering', 1, 'x_steeringwheel') add('signal_L', 1, 'POINTLIGHT') add('beaconSpin', 16)
  local old = props[0]
  local car2 = {flexbodies = {[0] = {mesh = 'x_body'}}, props = props, mirrors = {1}}
  local gone, dark, all = S.strip(car2, ORDER)
  local n, bright, holes, shadow = 0, 0, false, false
  while car2.props[n] do local r = car2.props[n] n = n + 1 bright = math.max(bright, r.lightBrightness) if r.mesh == 'SPOTLIGHT' then shadow = shadow or r.lightCastShadows end end
  local total = 0 for _ in pairs(car2.props) do total = total + 1 end
  check(all == 103 and n == 16 and total == n and dark == all - 15, string.format('%d of %d lamps are left, every part of the bar has one', all - dark, all))
  check(bright <= 2.3 and not shadow and old.lightBrightness == 1 and old.lightCastShadows, 'they are brighter and throw no shadows, the list of the game is not touched')
  check(not car2.mirrors, 'no mirrors')
end
print(good .. ' ok, ' .. bad .. ' failed') print(bad == 0 and 'RESULT: all ok' or 'RESULT: WRONG')
