-- The driver's powers (beamforspeed/lib/powers.lua) and what the police make of smoke (policecommand/lib/blind.lua)
local root = os.getenv('MOD') or 'policecommand'
local P = dofile(root .. '/lua/ge/extensions/beamforspeed/lib/powers.lua')
local B = dofile(root .. '/lua/ge/extensions/policecommand/lib/blind.lua')
local good, bad = 0, 0
local function check(what, ok, more) if ok then good = good + 1 else bad = bad + 1 print('FAIL ' .. what .. ' ' .. tostring(more or '')) end end

local function drive(p, seconds, v, bonus, me)
  me = me or {x = 0, y = 0, z = 0, dx = 1, dy = 0, length = 4.6}
  me.speed = v
  for _ = 1, seconds * 50 do me.x = me.x + v / 50 P.update(p, 1 / 50, me, bonus) end
  return me
end

-- oil
local p = P.new()
check('starts on oil', P.fields(p)[1].pick and P.fields(p)[1].count == 2)
check('oil works', P.use(p).id == 'oil')
local _, why = P.use(p)
check('not twice at once', why == 'on', why)
local me = drive(p, 2, 30)
check('a line of oil', #p.oil >= 5 and #p.oil <= 12, #p.oil)
for i = 2, #p.oil do check('no holes', p.oil[i].x - p.oil[i - 1].x < P.OIL.every + 1) end
local d = p.oil[3]
check('a car on it', P.inOil(p, d.x - 2, d.y + 1, 1, 0, 4.8))
check('a car beside it', not P.inOil(p, d.x, d.y + 5, 1, 0, 4.8))
check('a car across it', P.inOil(p, d.x, d.y + 4, 0, 1, 4.8))
drive(p, P.OIL.life + 2, 30, false, me)
check('it dries', #p.oil == 0, #p.oil)

-- coming back
p = P.new()
P.use(p, 'jammer')
check('jammer on', P.on(p, 'jammer'))
drive(p, 13, 20)
check('jammer off', not P.on(p, 'jammer'))
_, why = P.use(p, 'jammer')
check('jammer empty', why == 'empty', why)
drive(p, 76, 20)
check('jammer back', p.items[3].count == 1, p.items[3].count)
local function wait(bonus) local q = P.new() P.use(q, 'pulse') local t = 0 while q.items[4].count < 1 do drive(q, 0.5, 20, bonus) t = t + 0.5 end return t end
local slow, fast = wait(false), wait(true)
check('wild driving brings it back sooner', fast < slow * 0.5, fast .. ' ' .. slow)
for _ = 1, 4 do P.next(p) end
check('round the list', p.pick == 1)

-- smoke
p = P.new()
P.use(p, 'smoke')
me = drive(p, 2.4, 35)
check('a bank of smoke', #p.clouds >= 12, #p.clouds)
for i = 2, #p.clouds do check('closed', p.clouds[i].x - p.clouds[i - 1].x < P.SMOKE.r * 1.6) end
local c = p.clouds[6]
check('hides', B.between(p.clouds, p.clouds[1].x - 20, 0, me.x, 0))
check('not beside', not B.between(p.clouds, p.clouds[1].x - 20, 12, me.x, 12))
local many = P.new()
P.use(many, 'smoke') drive(many, 2.4, 90)
check('never too many', #many.clouds <= P.MOST.clouds)

-- the picture of it, and the way it gets into the car
do
  local f = assert(io.open(root .. '/art/beamforspeed/smoke.datablocks.json')) local text = f:read('*a') f:close()
  check('the smoke lasts longer than the rule says', tonumber(text:match('"lifetimeMS": (%d+)')) - tonumber(text:match('"lifetimeVarianceMS": (%d+)')) >= P.SMOKE.life * 900)
  check('it has its number', text:find('"name": "BNGP_7301"', 1, true))
  local sent, there, loads, taken = nil, {}, 0, true
  FS = {fileExists = function() return true end}
  scenetree = {findObject = function(name) return there[name] end}
  loadJsonMaterialsFile = function() loads = loads + 1 if taken then there.BNGP_7301 = {} end end
  vec3 = vec3 or function() return {} end
  log = log or function() end
  Engine = {Audio = {intercomPlayPacenote = function() return true end}}
  getObjectByID = function() return {queueLuaCommand = function(_, t) sent = t end} end
  local real = require
  require = function(n) if n:find('lib/powers') then return P end return real(n) end
  local G = dofile(root .. '/lua/ge/extensions/beamforspeed/powers.lua')
  require = real
  local function press() G.start() G.next() G.use({id = 1, x = 0, y = 0, z = 0}) return sent end
  check('our smoke', press():find('beamforspeed_car.smoke(2.40,7301)', 1, true) and loadstring(sent), sent)
  press() check('read once', loads == 1, loads)
  there, taken = {}, false
  check('the smoke of the game when ours is not taken', press():find('beamforspeed_car.smoke(2.40,0)', 1, true), sent)
end

-- a police car drives into it before a bend
local function run(brave)
  local clouds = {}
  for i = 0, 11 do clouds[#clouds + 1] = {x = 40 + i * 4.5, y = 0, z = 0, r = 5.5} end
  local u = {x = 0, y = 0, z = 0, dx = 1, dy = 0, speed = 35, s = -60, officer = {}}
  local suspect = {x = 130, y = 40, z = 0, speed = 35}
  local n, seen, low = 0, {}, 99
  local first = true
  local function rand() if first then first = false return brave and 0.9 or 0.1 end return 0.9 end
  while u.x < 110 and n < 2000 do
    n = n + 1
    -- his orders: follow the bend from x = 70
    u.aimX, u.aimY, u.aimZ, u.wantSpeed, u.path, u.push = u.x + 20, u.x > 55 and 20 or 0, 0, 35, {{1, 1}}, true
    local r = B.drive(u, suspect, clouds, 0.02, rand)
    if r then seen[r] = (seen[r] or 0) + 0.02 end
    if r == 'road' and u.blind.time > B.MEMORY then
      check('no path in the smoke', u.path == nil and u.push == false)
      check('goes straight on', math.abs(u.aimY - u.y) < 6, u.aimY)
    end
    u.speed = math.max(u.wantSpeed, u.speed - 7 * 0.02)
    low = math.min(low, u.speed)
    u.x = u.x + u.speed * 0.02
  end
  return seen, low, u
end
local seen, low = run(false)
check('careful one slows down', low < 18, low)
check('sees nothing for a while', (seen.road or 0) > 1, seen.road)
check('and before it not the suspect', (seen.suspect or 0) > 0.1, seen.suspect)
seen, low = run(true)
check('brave one keeps going', low > 25, low)
-- after it all is as before
local u = {x = 0, y = 0, z = 0, dx = 1, dy = 0, speed = 30, s = -20, aimX = 20, aimY = 0, wantSpeed = 30, path = {1}, push = true}
check('no smoke, no change', not B.drive(u, {x = 20, y = 0, speed = 30}, {}, 0.02) and u.wantSpeed == 30 and u.path and u.push)
print(string.format('powers: %d ok, %d wrong   (pulse back after %.0f s, driving wild %.0f s)', good, bad, slow, fast))
