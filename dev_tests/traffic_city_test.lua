-- The living city of Beam for Speed: the real traffic.lua against a small stand-in for the game. The rules are in traffic_test.lua.
-- Run: python dev_tests/run_lua.py dev_tests/traffic_city_test.lua     It proves the rules and that nothing breaks, not how it looks or feels.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = '?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
local problems = {}
log = function(l, _, m) if l == 'E' or l == 'W' then problems[#problems + 1] = tostring(m) end end
assert(pcall(dofile, GAME .. 'mathlib.lua'))
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local lib = function(n) return require('/lua/ge/extensions/beamforspeed/lib/' .. n) end

local good, bad = 0, 0
math.randomseed(tonumber(os.getenv('SEED') or 1))
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local floor, abs, sqrt, min, max = math.floor, math.abs, math.sqrt, math.min, math.max
local seed = 7
local function dice() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
local function never() return 0.5 end -- nobody is late, nobody honks by chance

---------------------------------------------------------------------------------------------------
-- The real traffic.lua
---------------------------------------------------------------------------------------------------
print('In the game')
local cars, statics, nextId, spawns, deleted, calls = {}, {}, 100, 0, 0, {}
local NOW, MOVING, frozen = 0, false, 0
local BROKEN -- what the graphics card says: nil = fine
local Car = {} Car.__index = Car
local HALF = quat(0, 0, 1, 0)
function Car:getID() return self.id end
Car.getId = Car.getID
function Car:setActive(a) self.active = a if a == 0 then self.v = 0 end end
function Car:getActive() return self.active == 1 end
function Car:delete() cars[self.id] = nil deleted = deleted + 1 map.objects[self.id] = nil end
function Car:getPosition() return vec3(self.x, self.y, self.z) end
function Car:getDirectionVector() return vec3(self.fx, self.fy, self.fz) end
function Car:getDirectionVectorUp() return vec3(0, 0, 1) end
function Car:getInitialLength() return self.length or 4.4 end
function Car:getInitialWidth() return self.width or 1.8 end
function Car:getRefNodeId() return 3 end
function Car:getClusterRotationSlow(n) assert(n == 3) local q = HALF * quatFromDir(vec3(self.fx, self.fy, self.fz), vec3(0, 0, 1)) return q.x, q.y, q.z, q.w end
local function turned(self, q) -- the way a car looks for a rotation of the game: half a turn away from quatFromDir
  local best = HALF:inversed() * q
  local f = best * vec3(0, 1, 0)
  self.fx, self.fy, self.fz = f.x, f.y, f.z
end
function Car:setClusterPosRelRot(n, x, y, z, a, b, c, d)
  assert(n == 3 and x == x and a == a)
  local q = quat(self:getClusterRotationSlow(3)) * quat(a, b, c, d)
  turned(self, q)
  self.x, self.y, self.z = x, y, z
  if ON_PUT then ON_PUT(self) end
  if self.watch then self.watch(self) end
end
function Car:setPositionRotation(x, y, z, a, b, c, d) turned(self, quat(a, b, c, d)) self.x, self.y, self.z, self.v = x, y, z, 0 if map.objects[self.id] then map.objects[self.id].damage = 0 end RESETS = (RESETS or 0) + 1 if ON_PUT then ON_PUT(self) end end
function Car:applyClusterVelocityScaleAdd(n, scale, x, y, z) assert(n == 3 and x == x) self.v = self.v * scale + x * self.fx + y * self.fy end
function Car:resetBrokenFlexMesh() end
function Car:setMeshAlpha(a, m) assert(m == '') self.alpha = a end
function Car:setMetallicPaintData(p) assert(#p == 3 and p[1].baseColor[4]) end
function Car:getMaterialNames() return {'traffic_paint', 'traffic_wheels', 'licenseplate-default'} end
function Car:getJBeamFilename() return self.jbeam or 'simple_traffic' end
function Car:queueLuaCommand(text)
  if self.active ~= 1 then return end
  local env = {FILTER_DIRECT = 1, math = math, ipairs = ipairs, pairs = pairs, type = type, table = table, vec3 = vec3, tostring = tostring,
    input = {event = function(n, v) assert(n and v) if n == 'parkingbrake' then self.brake = v end end},
    electrics = {horn = function(b) calls.horn = (calls.horn or 0) + (b and 1 or 0) end, set_warn_signal = function(v) self.hazard = v and true or false end, setLightsState = function(v) self.lights = v end,
      set_lightbar_signal = function(v) self.beacon = v end, values = {smoothShiftLogicAV = self.v}},
    ai = {setAggression = function(v) assert(v > 0 and v <= 1) end, setMode = function(m) assert(m == 'disabled') self.goal = nil end, setSlotTrafficTarget = function(x, y, z, v) assert(x == x and v >= 0) if v > 0.5 then self.brake = 0 end self.goal = {x, y, v, NOW} calls.orders = (calls.orders or 0) + 1 end},
    controller = {getController = function() end}, beamstate = {breakBreakGroup = function(g) assert(g == 'hoodlatch') self.hood = true end, deflateTire = function(k) self.flat = k end},
    wheels = {wheelIDs = {FL = 1, FR = 0}, wheels = {[0] = {}, [1] = {}}}, v = {data = {nodes = {{cid = 5, group = 'hood', pos = vec3(0, -2, 1)}}}}, obj = {applyForceVectorTime = function(_, c, f, t) assert(c == 5 and t > 1) self.held = f.z end}}
  setfenv(assert(loadstring(text), text), env)()
end
local function step(c, dt) -- a very simple car: turns towards its goal, speed as ordered
  if c.active ~= 1 or c.wreck then c.v = 0 return end
  local g = c.goal
  local want = g and NOW - g[4] < 0.5 and g[3] or 0
  if g then
    local rx, ry = g[1] - c.x, g[2] - c.y
    local len = max(0.1, sqrt(rx * rx + ry * ry))
    local side = (rx * c.fy - ry * c.fx) / len
    local rate = max(-1, min(1, side * 3)) * min(1, c.v / 5) * dt * 1.3
    c.fx, c.fy = c.fx * math.cos(rate) + c.fy * math.sin(rate), c.fy * math.cos(rate) - c.fx * math.sin(rate)
  end
  c.v = c.v + max(-8 * dt, min(3 * dt, (want - c.v) * 5 * dt))
  c.x, c.y = c.x + c.fx * c.v * dt, c.y + c.fy * c.v * dt
end
local function newCar(x, y, dx, dy, model)
  nextId = nextId + 1
  local c = setmetatable({id = nextId, x = x, y = y, z = 0.4, fx = dx, fy = dy, fz = 0, v = 0, active = 1, alpha = 1, model = model}, Car)
  cars[c.id] = c
  return c
end
getObjectByID = function(id) return cars[id] end
map = {objects = {}, getRoadRules = function() return {rightHandDrive = false} end}
be = {getSurfaceHeightBelow = function() return 0 end,
  getObjectPositionXYZ = function(_, id) local c = cars[id] if c then return c.x, c.y, c.z end end,
  getObjectVelocityXYZ = function(_, id) local c = cars[id] return c.fx * c.v, c.fy * c.v, 0 end,
  getObjectOOBBHalfAxisXYZ = function(_, id, i) if i == 2 then return 0, 0, 0.7 end local c = cars[id] if i == 0 then return c.fy * 0.9, -c.fx * 0.9, 0 end return c.fx * 2.2, c.fy * 2.2, 0 end,
  getObjectOOBBCenterXYZ = function(_, id) local c = cars[id] return c.x - c.fx * 0.4, c.y - c.fy * 0.4, 0.7 end}
core_vehicles = {spawnNewVehicle = function(m, o)
  assert(o.config and o.autoEnterVehicle == false and FS:fileExists('/vehicles/' .. m .. '/' .. o.config .. '.pc'))
  spawns = spawns + 1
  if MOVING then frozen = frozen + 1 end
  local f = o.rot * vec3(0, 1, 0)
  local c = newCar(o.pos.x, o.pos.y, f.x, f.y, o.config)
  c.folder, c.jbeam = m, m
  return c
end}
FREE_GB = 6 -- memory that is free
Engine = {Platform = {getMemoryInfo = function() return {availableBytes = FREE_GB * 1024 ^ 3} end}}
local cam = {pos = vec3(), dir = vec3(0, 1, 0)}
core_camera = {getPosition = function() return cam.pos end, getForward = function() return cam.dir end, getFovDeg = function() return 65 end}
castRayStatic = function(a, d, l) assert(a.x and d.x and l > 0) return l end -- nothing hides anything
local hour = 0
core_environment = {getTimeOfDay = function() return {time = hour} end}
core_solarTimeOfDay = {getSolarNightWindow = function() return 0.25, 0.75 end}
gameplay_traffic = {getState = function() return 'off' end}
local files = {}
FS = {fileExists = function(_, f) return files[f] ~= nil or f:find('%.pc$') ~= nil end, findFiles = function() return {'main.materials.json'} end}
jsonReadFile = function(f) if f == 'main.materials.json' then return {traffic_paint = {name = 'traffic_paint', Stages = {{instanceDiffuse = true, metallicFactor = 1}}}, traffic_main = {Stages = {{}}}} end return files[f] end
jsonWriteFile = function(f, t) files[f] = t return true end
writeFile = function(f, t) assert(#t > 1000) files[f] = t BAKED = (BAKED or 0) + 1 if MOVING then frozen = frozen + 1 end return true end
loadJsonMaterialsFile = function(f) assert(files[f].bfs_traffic_paint.Stages[1].metallicFactor < 1) end
deepcopy = function(t) if type(t) ~= 'table' then return t end local r = {} for k, v in pairs(t) do r[k] = deepcopy(v) end return r end
ColorF = function(r, g, b, a) return {asLinear4F = function() return {r, g, b, a} end} end
Sim = {getUniqueName = function(n) nextId = nextId + 1 return n .. nextId end}
simObjectExists = function(o) return o.there == true end
local Static = {} Static.__index = Static
function Static:setField(k, _, v) self[k] = v if k == 'shapeName' then assert(files[v]) end end
function Static:registerObject() self.there = true statics[self] = true end
function Static:addObject() end
function Static:setHidden(h) self.wantHidden = h end
function Static:updateInstanceRenderData() if self.wantHidden ~= nil then self.isHidden = self.wantHidden end self.painted = self.instanceColor end
function Static:getWorldBox() local o = self return {getExtents = function() return vec3(abs(o.fx) * 4.4 + abs(o.fy) * 1.8, abs(o.fy) * 4.4 + abs(o.fx) * 1.8, 1.4) end} end
function Static:setPosRot(x, y, z, a, b, c, d) assert(x == x and a == a) self.x, self.y, self.z = x, y, z local f = quat(a, b, c, d) * vec3(0, 1, 0) self.fx, self.fy = f.x, f.y self.moved = (self.moved or 0) + 1 end
function Static:delete() self.there = nil statics[self] = nil end
createObject = function(kind) return setmetatable({kind = kind, isHidden = false}, Static) end

-- the body of a car as the game's graphics card gives it: height second, turned as the car stands
local ffi = require('ffi')
ffi.cdef 'typedef struct gpuPrimitive_t { uint32_t startIndex; uint32_t indexCount; uint32_t materialId; } gpuPrimitive_t;'
GPUMesh = {bng_getGPUMesh = function(id)
  if BROKEN then return BROKEN() end
  local c = cars[id]
  local p, index, parts = {}, {}, {}
  local rx, ry = c.fy, -c.fx
  local function plate(name, mat, x0, x1, y0, y1, z, n)
    local first, base = #index, #p
    for i = 0, n do for k = 0, n do
      local x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * k / n
      p[#p + 1] = {rx * x + c.fx * y, ry * x + c.fy * y, z - c.z}
      if i > 0 and k > 0 then local a, b, d, e = base + (i - 1) * (n + 1) + k - 1, base + i * (n + 1) + k - 1, base + i * (n + 1) + k, base + (i - 1) * (n + 1) + k for _, v in ipairs({a, b, d, a, d, e}) do index[#index + 1] = v end end
    end end
    local many = #index - first
    parts[#parts + 1] = {meshName = name, primitivesCount = 1, primitivesGet = function(_, out) out[0].startIndex, out[0].indexCount, out[0].materialId = first, many, mat return true end}
  end
  plate('traffic_covet_body', 0, -0.9, 0.9, -2.6, 1.8, 1.4, 24)
  plate('traffic_covet_tires_01a', 1, -0.9, 0.9, -2, -1.4, 0, 6)
  plate('traffic_covet_tires_01a', 1, -0.9, 0.9, 0.7, 1.3, 0, 6)
  plate('licenseplate', 2, -50, 50, -50, 50, 1, 2)
  local function fill(list, per, fn) return function(_, out) for i, v in ipairs(list) do fn(out, (i - 1) * per, v) end return true end end
  FREE = (FREE or 0) + 1
  return {verticesCount = #p, normalsCount = #p, uv1Count = #p, indicesCount = #index, flexmeshesCount = #parts, flexmeshes = function(_, i) return parts[i + 1] end,
    verticesGet = fill(p, 3, function(o, n, v) o[n], o[n + 1], o[n + 2] = v[1], v[3], -v[2] end), normalsGet = fill(p, 3, function(o, n) o[n], o[n + 1], o[n + 2] = 0, 0, 1 end),
    uv1Get = fill(p, 2, function(o, n) o[n], o[n + 1] = 0.2, 0.3 end), indicesGet = fill(index, 1, function(o, n, v) o[n] = v end), free = function() FREE = FREE - 1 end}
end}

-- the town again, as the game gives it
local function give(nodes, links) -- nodes = {name = {x, y, r}}, links = {{a, b, limit}}
  local graph, pos, radius = {}, {}, {}
  for name, n in pairs(nodes) do pos[name], radius[name], graph[name] = vec3(n[1], n[2], 0), n[3], {} end
  for _, l in ipairs(links) do local e = {inNode = l[1], drivability = 1, lanes = '-+', speedLimit = l[3], oneWay = false} graph[l[1]][l[2]], graph[l[2]][l[1]] = e, e end
  map.getGraphpath = function() return {graph = graph, positions = pos, radius = radius} end
end
local function country() -- narrow roads: five of 4 km to the north, 250 m apart, joined every 500 m
  local nodes, links = {}, {}
  for i = 0, 4 do for k = 0, 40 do
    local n = i .. '_' .. k
    nodes[n] = {i * 250, k * 100, 3}
    if k > 0 then links[#links + 1] = {i .. '_' .. (k - 1), n, 22} end
    if i > 0 and k % 5 == 0 then links[#links + 1] = {(i - 1) .. '_' .. k, n, 16} end
  end end
  give(nodes, links)
end
local function town()
  local graph, pos, radius = {}, {}, {}
  local function link(a, b) local e = {inNode = a, drivability = 1, lanes = '-+', speedLimit = 16, oneWay = false} graph[a][b], graph[b][a] = e, e end
  for i = 0, 11 do for k = 0, 11 do local n = i .. '_' .. k pos[n], radius[n], graph[n] = vec3(i * 130, k * 130, 0), 4.5, {} if i > 0 then link((i - 1) .. '_' .. k, n) end if k > 0 then link(i .. '_' .. (k - 1), n) end end end
  map.getGraphpath = function() return {graph = graph, positions = pos, radius = radius} end
end
town()

local traffic = require('/lua/ge/extensions/beamforspeed/traffic')
local crowds = lib('trafficcrowd')
local player, S, popped, black
local function begin(o)
  cars, statics, map.objects, files, problems, spawns, deleted, BAKED, frozen, MOVING, BROKEN = {}, {}, {}, o.files or {}, {}, 0, 0, 0, 0, false, nil
  player = newCar(652, 600, 0, 1, 'player')
  popped, black = 0, false
  S = {me = {id = player.id, x = 652, y = 600, z = 0.4, dx = 0, dy = 1, speed = 0}, chase = false, cops = {}, clouds = {}, oil = {}, keep = {}}
  if o.dark then o.prepare, o.ready = function() black = true end, function() black = false end end
  return traffic.start(o)
end

local shownBefore, watching, spent, frames, STEP = {}, nil, 0, 0, 1 / 60
local function dist(a, x, y) return sqrt((a.x - (x or player.x)) ^ 2 + (a.y - (y or player.y)) ^ 2) end
-- every car that shows its body and every copy, as the picture has them
local function shownNow()
  local list = {}
  for _, c in pairs(cars) do if c ~= player and c.active == 1 and c.alpha > 0.5 then list[#list + 1] = {x = c.x - c.fx * 0.4, y = c.y - c.fy * 0.4, car = c} end end
  for o in pairs(statics) do if o.kind == 'TSStatic' and not o.isHidden and o.x then list[#list + 1] = {x = o.x, y = o.y, copy = o} end end
  return list
end
-- watching = {came, went, blink}: the nearest place where somebody was not there a frame ago, or is gone. Not the way traffic.lua counts it
local function compare(now, before)
  local function lone(list, other, what)
    for _, a in ipairs(list) do
      local d = dist(a)
      if d < watching[what] then
        local near = false
        for _, b in ipairs(other) do if abs(a.x - b.x) < (SAME or 6) and abs(a.y - b.y) < (SAME or 6) then near = true break end end
        if not near then watching[what], watching[what .. 'How'] = d, a.car and 'car' or 'copy' end
      end
    end
  end
  lone(now, before, 'came') lone(before, now, 'went')
end
local function frame(speed, turn)
  local dt = STEP
  NOW = NOW + dt
  player.v = speed or player.v
  MOVING = player.v > 2 and not black
  if turn then player.fx, player.fy = turn[1], turn[2] end
  player.x, player.y = player.x + player.fx * player.v * dt, player.y + player.fy * player.v * dt
  local me = S.me
  me.x, me.y, me.dx, me.dy, me.speed = player.x, player.y, player.fx, player.fy, player.v
  cam.pos:set(player.x - player.fx * 6, player.y - player.fy * 6, 2.5) cam.dir:set(player.fx, player.fy, -0.1)
  for id, c in pairs(cars) do
    if c ~= player and not c.byHand then step(c, dt) end
    if c.active == 1 then
      local o = map.objects[id] or c.kept or {pos = vec3(), vel = vec3(), dirVec = vec3(), dirVecUp = vec3(0, 0, 1), damage = 0}
      map.objects[id], c.kept = o, nil
      o.pos:set(c.x, c.y, c.z) o.vel:set(c.fx * c.v, c.fy * c.v, 0) o.dirVec:set(c.fx, c.fy, 0)
    else local o = map.objects[id] if o then c.kept = o map.objects[id] = nil end end
  end
  local t0 = os.clock()
  traffic.update(dt, dt, S)
  spent, frames = spent + os.clock() - t0, frames + 1
  if watching then
    local now = shownNow()
    if shownBefore.on then compare(now, shownBefore) end
    shownBefore, now.on = now, true
  else shownBefore.on = false end
end
local function seconds(n, speed) for _ = 1, n / STEP do frame(speed or 0) end end
local function count(fn) local n = 0 for _, c in pairs(cars) do if fn(c) then n = n + 1 end end return n end
local function live() return count(function(c) return c ~= player and c.active == 1 end) end
local function around(metres) local n = 0 for _, a in ipairs(shownNow()) do if dist(a) < metres then n = n + 1 end end return n end
local function noTrouble(what) check(#problems == 0, (what or 'no trouble in the log') .. (problems[1] and ': ' .. problems[1]:sub(1, 400) or '')) end
local function entry(key) for _, c in ipairs(traffic.cars()) do if c.key == key then return c end end end
local function some(fn) for _, c in ipairs(traffic.cars()) do if fn(c) then return c end end end
local function police(n) -- cars of the police garage, hidden
  local list = {}
  for i = 1, n do
    local c = newCar(-500, -500 - i * 10, 0, 1, 'police')
    c.active, c.jbeam, c.length, c.width = 0, 'sunburst2', 4.4, 1.8
    c.color, c.colorPalette0, c.colorPalette1 = {1, 1, 1, 1}, {0, 0, 0, 1}, {0, 0, 0, 1}
    list[i] = {id = c.id, car = i % 2 == 0 and 'saloon' or 'cruiser', length = 4.4, width = 1.8}
  end
  return list
end
local function big() -- 13 x 13 roads of 6 km
  local nodes, links = {}, {}
  for i = 0, 12 do for k = 0, 60 do
    nodes[i .. '_' .. k] = {i * 500, k * 100, 4.5}
    if k > 0 then links[#links + 1] = {i .. '_' .. (k - 1), i .. '_' .. k, 22} end
    if i > 0 and k % 5 == 0 then links[#links + 1] = {(i - 1) .. '_' .. k, i .. '_' .. k, 22} end
  end end
  give(nodes, links)
end
local function put(x, y, fx, fy) player.x, player.y = x, y if fx then player.fx, player.fy = fx, fy end end
local function load(o, lendAfter, n) -- the loading screen, as life.lua does it
  begin(o)
  if o.at then put(o.at[1], o.at[2]) end
  local list, last, falls, texts, k = nil, 0, 0, {}, 0
  for f = 1, 200 * 60 do
    frame(0)
    k = f
    if lendAfter and f == floor(lendAfter * 60) + 1 then list = police(n or 4) traffic.lend(list) end
    local part, text = traffic.progress()
    if part < last - 0.02 then falls = falls + 1 end
    last, texts[text or '?'] = part, true
    if traffic.isReady() then break end
    if part >= 1 then falls = falls + 100 end
  end
  return k / 60, list, falls, texts
end

local disk, lent
big()
print('The loading screen')
do
  local time, falls, texts
  time, lent, falls, texts = load({cars = 12, copies = 110, screen = true, patrols = true, at = {1502, 1500}}, 20)
  local i = traffic.info()
  check(traffic.isReady() and i.copies and FREE == 0, string.format('the first time ready after %.0f s, the police cars came after 20 s: %s', time, i.text))
  check(falls == 0 and texts['Building traffic: 1 of 16'] and texts['Waiting for the police cars'] and traffic.progress() == 1, 'the progress only goes up and is 1 only at the end')
  check(spawns == 16 and i.all == 1000 + 14, string.format('%d cars were made, %d drivers live here', spawns, i.all))
  local kinds, least = {}, 1e9
  for _, c in ipairs(traffic.cars()) do kinds[c.kind] = (kinds[c.kind] or 0) + 1 least = min(least, dist(c)) end
  check(least >= 38 and (kinds.civil or 0) > 30 and (kinds.racer or 0) > 0 and (kinds.patrol or 0) == 0, string.format('the streets are full: %d civil, %d racers, %d patrols, the nearest at %.0f m', kinds.civil or 0, kinds.racer or 0, kinds.patrol or 0, least))
  seconds(3)
  check(traffic.info().boxOk == true, 'the size of a copy in the world is right')
  check(#traffic.lent() == 4, 'four police cars are lent')
  local shown, painted = 0, 0
  for o in pairs(statics) do if o.kind == 'TSStatic' and not o.isHidden then shown = shown + 1 if o.painted == o.instanceColor then painted = painted + 1 end end end
  check(shown > 40 and painted == shown, string.format('%d copies can be seen, all in their colour', shown))
  noTrouble()
  disk = files
end

print('Ten minutes, 100 to 220 km/h')
do
  STEP = 1 / 30
  local before, all, keys, wantAll = spawns, {}, 0, traffic.info().all
  for _, c in ipairs(traffic.cars()) do all[c.key] = true keys = keys + 1 end
  watching = {came = 1e9, went = 1e9}
  spent, frames = 0, 0
  local reals, near, late, n, dense, jerk, short = 0, 0, 0, 0, 0, 0, 0
  local turns, dir = {{0, 1}, {1, 0}, {0, -1}, {-1, 0}}, 1
  local last = {}
  for f = 1, 600 * 30 do
    local speed = 28 + 33 * (0.5 - 0.5 * math.cos(f / 30 / 40))
    local out = player.fy > 0 and player.y > 5002 or player.fy < 0 and player.y < 998 or player.fx > 0 and player.x > 5002 or player.fx < 0 and player.x < 998
    if out then
      dir = dir % 4 + 1
      player.fx, player.fy = turns[dir][1], turns[dir][2]
      player.x, player.y = floor(player.x / 500 + 0.5) * 500 - player.fy * -2, floor(player.y / 500 + 0.5) * 500 - player.fx * 2
    end
    frame(speed)
    if f % 10 == 0 then
      n = n + 1
      local i = traffic.info()
      reals = max(reals, i.real)
      if i.all ~= wantAll then short = short + 1 end
      for _, c in ipairs(traffic.cars()) do
        if dist(c) < 700 then dense = dense + 1 end
        local fwd, w = (c.x - player.x) * player.fx + (c.y - player.y) * player.fy, abs((c.x - player.x) * player.fy - (c.y - player.y) * player.fx)
        local closing = player.v - c.speed * (c.dx * player.fx + c.dy * player.fy)
        if w < 4 and fwd > 0 and fwd < closing * 1.2 then near = near + 1 if not c.id then late = late + 1 end end
      end
    end
  end
  check(watching.came >= 700, string.format('the nearest car that appeared was %.0f m away (%s)', watching.came, tostring(watching.cameHow)))
  local gone = traffic.info().removed
  check(watching.went >= 700 or gone > 0, string.format('the nearest car that vanished was %.0f m away (%s), %d of them because the player drove into a copy; %d became another model in view', watching.went, tostring(watching.wentHow), gone, traffic.info().swapped))
  check(spawns == before and deleted == 0 and frozen == 0, 'nothing was made or removed on the way')
  check(short == 0, 'the number of drivers never changed: ' .. traffic.info().all)
  check(near > 20 and late <= near * 0.02, string.format('of %d looks at somebody 1.2 s away %d were still copies', near, late))
  check(dense / n > 25, string.format('%.0f cars within 700 m on average, at most %d real', dense / n, reals))
  local i = traffic.info()
  check(i.came == nil or i.came >= 700, string.format('traffic.lua counts the same: %s m', tostring(i.came and floor(i.came))))
  noTrouble()
  watching, STEP = nil, 1 / 60
  collectgarbage() -- what the test itself has left behind is not to be counted
  spent, frames = 0, 0
  for f = 1, 60 * 15 do frame(40) if player.y > 5000 or player.y < 1000 or player.x > 5000 or player.x < 1000 then put(1502, 1500, 0, 1) end end
  local ms = spent / frames * 1000
  check(ms < 1.5, string.format('%.2f ms per frame here', ms))
end

print('Cars somebody takes, police cars that are shared')
do
  put(1502, 1500, 0, 1)
  seconds(8)
  local racer
  for _ = 1, 90 do racer = some(function(c) return c.kind == 'racer' and dist(c) < 500 end) if racer then break end seconds(1) end
  check(racer ~= nil, 'a racer is around')
  local key, all = racer.key, traffic.info().all
  local about = traffic.racer(key)
  check(about and (about.style == 'calm' or about.style == 'wild') and about.ratio > 100 and about.model and traffic.racer(-5) == nil, string.format('he is %s, a %s with %d hp per tonne', about.style, about.model, about.ratio))
  local x, y, v = racer.x, racer.y, racer.speed
  local id, x2, y2, _, dx, dy, v2
  for _ = 1, 20 do id, x2, y2, _, dx, dy, v2 = traffic.take(key) if id then break end seconds(0.5) x, y, v = entry(key).x, entry(key).y, entry(key).speed end
  local c = cars[id]
  check(id and sqrt((x2 - x) ^ 2 + (y2 - y) ^ 2) < 0.5 and abs(v2 - v) < 0.5 and c.active == 1 and abs(c.v - v) < 1, 'his car is there where he was and as fast')
  c.byHand = true
  frame(0)
  check(not traffic.isOurs(id) and entry(key) == nil and traffic.info().all == all - 1, 'and is not in the traffic any more')
  for _ = 1, 60 do c.x, c.y = c.x + c.fx * c.v / 60, c.y + c.fy * c.v / 60 frame(0) end
  check(c.goal == nil and c.alpha == 1, 'nobody steers it, its body can be seen')
  c.byHand = nil
  local bx, by, bv = c.x, c.y, c.v
  local back = traffic.giveBack(id, 'racer')
  check(back == key and traffic.info().all == all and abs(c.x - bx) + abs(c.y - by) < 0.01 and c.v == bv, 'given back: the same driver, without a jerk')
  seconds(5)
  check(entry(key) and traffic.isOurs(id) ~= nil and traffic.racer(key).ratio == about.ratio, 'he drives on')
  noTrouble()

  -- an ordinary driver sits in the racer's own car, under the copy of another model: he gets it all the same, before the player is offered a race
  do
    local function up(fn, name) for i = 1, 60 do local n, v = debug.getupvalue(fn, i) if n == name then return v end if not n then return end end end
    local mind_, free_, toReal_, crowd_ = up(traffic.ownBody, 'mind'), up(traffic.ownBody, 'freeBody'), up(traffic.raceReady, 'toReal'), up(traffic.raceReady, 'crowd')
    local d, tried, had = crowd_.all[key], 0, 0
    local watch = traffic.watchRacers traffic.watchRacers = function() end -- it would send him somewhere else meanwhile
    for round = 1, 6 do
      -- everybody else out of his model, then civil drivers into it
      if d.x and d.model and d.body then
        local toCopy_, finish = up(traffic.ownBody, 'toCopy'), up(traffic.ownBody, 'finishLeaving')
        toCopy_(d) finish()
        local n = 0
        for _, o in ipairs(mind_.drivers) do
          local b = o.role == 'civil' and not o.real and o.copy and o.model ~= d.model and free_(d.model)
          if b and toReal_(o, b) then n = n + 1 assert(b.disguise) end
        end
        if n > 0 and not free_(d.model) then
          tried = tried + 1
          for _ = 1, 30 do frame(0) end -- they drive like that for half a second
          if traffic.raceReady(key) then
            local rid = traffic.take(key)
            if rid and d.model and rid ~= nil then had = had + 1 cars[rid].byHand = true frame(0) cars[rid].byHand = nil key = traffic.giveBack(rid, 'racer') d = crowd_.all[key] end
          end
        end
      end
      seconds(6)
    end
    traffic.watchRacers = watch
    check(tried >= 2 and had == tried, string.format('somebody else in his car %d times, he gets it %d times', tried, had))
    noTrouble()
  end

  -- six calls within a second
  local got, ids = 0, {}
  for _ = 1, 240 do if traffic.nearest('patrol', player.x, player.y, 750) then break end seconds(1) end -- they are rare: wait for one
  check(traffic.nearest('patrol', player.x, player.y, 750) ~= nil, 'a patrol comes by')
  local list = {}
  for _, e in ipairs(traffic.cars()) do if e.kind == 'patrol' then list[#list + 1] = e.key end end
  for k = 1, 6 do
    local e = traffic.nearest('patrol', player.x, player.y, 750)
    local pid = e and traffic.take(e.key)
    if pid then got = got + 1 ids[#ids + 1] = pid end
    for _ = 1, 8 do frame(0) end
  end
  check(got >= min(4, #list) and #traffic.lent() == 4 - got, string.format('%d patrols around, six calls in a second: %d cars, all there are', #list, got))
  local home
  for k, pid in ipairs(ids) do
    check(cars[pid].active == 1 and traffic.reclaim(pid) == true, 'the traffic has nothing to do with it')
    if k == 1 then
      cars[pid].brake = 1
      home = traffic.giveBack(pid, 'patrol', {car = 'cruiser', length = 4.4, width = 1.8})
      local there = false
      check(home and cars[pid].brake == 0, 'it is given back after a chase')
      traffic.goTo(home, 4500, 4500, 0, {done = function(key2, ok) there = ok and key2 == home traffic.vanish(home) end})
      local free = false
      for _ = 1, 60 * 400 do frame(0) free = traffic.reclaim(pid) if free then break end end
      check(free and dist(cars[pid]) > 200, string.format('it drives home; %.0f m away the garage has it back', dist(cars[pid])))
      check(traffic.where(home) ~= nil and not there, 'the driver is still on the way')
      STEP = 1 / 20
      for _ = 1, 20 * 1500 do frame(0) if there then break end end -- the player stands on a junction all the time: it can wait in his jam for minutes
      STEP = 1 / 60
      seconds(2)
      check(there and traffic.where(home) == nil, 'arrives at the station and is gone')
    else cars[pid].active = 0 end
  end
  local again = {}
  for _, l in ipairs(lent) do cars[l.id].active = 0 again[#again + 1] = l end
  traffic.lend(again)
  check(#traffic.lent() == 4 and traffic.info().all >= all, 'lent again: all four are back, and the drivers too: ' .. traffic.info().all)
  seconds(1)
  -- one that has never been here
  local stranger = newCar(player.x + 0.4, player.y + 60, 0, 1, 'police')
  stranger.jbeam, stranger.v = 'fullsize', 12
  frame(0)
  local key3 = traffic.giveBack(stranger.id, 'patrol', {car = 'swat', length = 5, width = 2})
  check(key3 and entry(key3) == nil and stranger.active == 1, 'a police car that was never lent goes on as a driver')
  seconds(1)
  check(entry(key3) and entry(key3).kind == 'patrol' and entry(key3).id == stranger.id, 'and is one of the traffic')
  check(traffic.reclaim(stranger.id) == false, 'not free while it is near')
  traffic.vanish(key3)
  put(1502, 2600)
  seconds(3)
  check(traffic.reclaim(stranger.id) == true and stranger.active == 0 and traffic.where(key3) == nil, 'gone when nobody is near')
  check(traffic.reclaim(987654) == true, 'a car the traffic does not know is free')
  noTrouble()
end

print('People who stand there, and where they are told to go')
do
  put(1502, 1500, 0, 1)
  seconds(4)
  local x, y, z, dx, dy, width = traffic.spot({near = {x = player.x, y = player.y}, min = 720, max = 2000, where = 'shoulder', straight = true})
  check(x and dist({x = x, y = y}) >= 715 and abs(dx * dx + dy * dy - 1) < 0.01 and width == 9, string.format('a place beside the road %.0f m away', x and dist({x = x, y = y}) or 0))
  check(traffic.spot({near = {player.x, player.y}, min = 200, max = 600, where = 'lane', out = true}) ~= nil, 'and one in the lane, out of sight')
  local all = traffic.info().all
  local key = traffic.park({model = 'covet_base', x = x, y = y, z = z, dx = dx, dy = dy, look = {hazards = true, hood = true, flat = 'FL'}, kind = 'actor'})
  check(key and traffic.info().all == all + 1 and traffic.where(key) == x, 'somebody stands there')
  put(x - dx * 500 + dy * 2, y - dy * 500, dx, dy)
  seconds(1)
  local e = entry(key)
  check(e and not e.real and e.kind == 'actor' and abs(e.x - x) < 0.01, 'from afar a copy')
  put(x - dx * 90 - dy * 3, y - dy * 90, dx, dy)
  local real
  for _ = 1, 60 * 20 do frame(0) real = entry(key) if real and real.real then break end end
  check(real and real.real, 'nearby a real car')
  if real and real.real then
    local c = cars[real.id]
    seconds(1)
    check(c.hazard == true and c.hood and c.held > 0 and c.flat == 1 and c.brake == 1, 'hazard lights, the hood is up, one flat tyre, the brake is on')
    check(abs(c.x - c.fx * 0.4 - x) < 0.3 and abs(c.y - c.fy * 0.4 - y) < 0.3 and c.v == 0, 'exactly where it was')
    check(traffic.tell(key, 'electrics.set_warn_signal(false)') and c.hazard == false, 'it can be told something')
    traffic.free(key)
    seconds(12)
    check(dist(entry(key) or {x = x, y = y}, x, y) > 15, string.format('set free it drives off: %.0f m', dist(entry(key) or {x = x, y = y}, x, y)))
  end
  traffic.vanish(key)
  put(x, y + (y > 3000 and -2000 or 2000))
  seconds(4)
  check(traffic.where(key) == nil and traffic.info().all == all, 'and is gone when nobody is near')

  -- a police car at an accident, and a truck of somebody else
  local px, py, pz, pdx, pdy = traffic.spot({near = {player.x, player.y}, min = 100, max = 400, where = 'shoulder'})
  local cop = traffic.park({model = 'patrol', kind = 'patrol', x = px, y = py, z = pz, dx = pdx, dy = pdy, look = {beacon = true}})
  check(cop ~= nil, 'a patrol stands there')
  local lit, kind
  put(px - pdx * 60, py - pdy * 60, pdx, pdy)
  for _ = 1, 60 * 10 do frame(0) local c = entry(cop) kind = c and c.kind if c and c.real and cars[c.id].beacon == 1 then lit = c.id break end end
  check(lit and kind == 'patrol', 'with its lights on')
  local arrived
  check(traffic.goTo(cop, 4500, 1000, 0, {speed = 1.6, reckless = true, urgent = true, siren = true, done = function(k2, ok) arrived = ok end}), 'it is sent somewhere')
  frame(0)
  local loud = lit and cars[lit].beacon == 2
  for _ = 1, 60 * 5 do if lit and cars[lit].brake == 0 then break end frame(0) end
  check(loud and cars[lit].brake == 0, 'its siren goes on, the brake off')
  STEP = 1 / 20
  for _ = 1, 20 * 1500 do frame(0) if arrived then break end end
  STEP = 1 / 60
  local ax, ay = traffic.where(cop)
  check(arrived and ax and sqrt((ax - 4500) ^ 2 + (ay - 1000) ^ 2) < 40, 'and it gets there, far away from the player')
  traffic.vanish(cop)
  seconds(1)
  check(traffic.where(cop) == nil, 'then it is not needed any more')
  local truck = newCar(-900, -900, 0, 1, 'truck')
  truck.active, truck.length = 0, 7
  local tx, ty, tz, tdx, tdy = traffic.spot({near = {player.x, player.y}, min = 900, max = 1500, where = 'lane'})
  local tkey = traffic.park({id = truck.id, x = tx, y = ty, z = tz, dx = tdx, dy = tdy, look = {}, kind = 'actor'})
  check(tkey and truck.active == 0, 'a truck far away is asleep')
  put(tx - tdx * 200, ty - tdy * 200, tdx, tdy)
  seconds(2)
  check(truck.active == 1 and abs(truck.x - tx) < 1 and abs(truck.y - ty) < 1 and entry(tkey) and entry(tkey).id == truck.id, 'nearby it stands there')
  check(traffic.reclaim(truck.id) == false, 'and is needed')
  local tid = traffic.take(tkey)
  check(tid == truck.id and traffic.where(tkey) == nil, 'somebody takes it')
  local tk = traffic.giveBack(tid, 'actor', {car = 'bank'})
  traffic.goTo(tk, 1500, 5000, 0, {})
  for _ = 1, 40 do seconds(1) if truck.v > 3 then break end end
  check(traffic.where(tk) and truck.v > 3, 'given back it drives where it is told')
  put(5000, 5000)
  traffic.vanish(tk)
  seconds(3)
  check(traffic.reclaim(truck.id) == true and truck.active == 0 and cars[truck.id], 'its owner has it back, hidden and in one piece')
  local fine = pcall(function()
    traffic.vanish(-1) traffic.free(-1) traffic.tell(-1, 'x') traffic.goTo(-1, 0, 0, 0) traffic.take(-1) traffic.where(-1) traffic.giveBack(-1, 'civil') traffic.park(nil)
  end)
  check(fine and traffic.goTo(-1, 0, 0, 0) == false, 'a key that is gone is no fault')
  noTrouble()
end

print('What the law wants to know')
do
  put(1502, 1250, 0, 1)
  seconds(1)
  local r = traffic.road(1502, 1250, 0, 0, 1)
  check(r.on and r.limit == 22 and not r.against and r.width == 9 and not r.junction and r.dist == 0, 'on the road, the right side')
  check(traffic.road(1498, 1250, 0, 0, 1).against, 'the wrong side')
  check(traffic.road(1502, 1497, 0, 0, 1).junction, 'a junction')
  r = traffic.road(1520, 1250, 0, 0, 1)
  check(not r.on and abs(r.dist - 15.5) < 0.1 and r.limit == 22, 'off the road, 15 m beside it')
  local light = 2
  core_trafficSignals = {getMapNodeSignals = function() return {['3_14'] = {['3_15'] = {{action = light}}}} end}
  put(1502, 1460, 0, 1)
  local red, early = false, false
  for _ = 1, 60 * 4 do frame(15) local q = traffic.road(player.x, player.y, 0, 0, 1).red if player.y < 1490 and q then early = true end red = red or q end
  check(red and not early, 'driven over a red light')
  seconds(3)
  light, red = 0, false
  put(1502, 1460, 0, 1)
  for _ = 1, 60 * 4 do frame(15) red = red or traffic.road(player.x, player.y, 0, 0, 1).red end
  check(not red, 'green is fine')
  core_trafficSignals = nil
  noTrouble()
end

print('Crashes, night, the player takes one')
do
  put(1502, 1500, 0, 1)
  seconds(3)
  local told
  traffic.onCrash(function(c) told = {c.id, c.key, c.kind} end)
  local victim, key
  for _ = 1, 60 * 120 do
    frame(0)
    for _, c in ipairs(traffic.cars()) do if c.id and c.speed > 4 and dist(c) < 70 and c.kind == 'civil' and cars[c.id].alpha == 1 then victim, key = cars[c.id], c.key end end
    if victim then break end
  end
  check(victim ~= nil, 'one comes past')
  if victim then
    for _ = 1, 40 do frame(0) end
    map.objects[victim.id].damage = map.objects[victim.id].damage + 5000 victim.wreck = true
    local lit
    for _ = 1, 30 do frame(0) lit = lit or victim.hazard end
    check(told and told[1] == victim.id and told[2] == key and told[3] == 'civil' and lit, 'a crash is noticed and told, the hazard lights go on')
    watching = {came = 1e9, went = 1e9}
    seconds(20)
    check(victim.active == 1 and watching.went >= 700, 'the wreck stays')
    watching = nil
    local wx = victim.x
    put(1502, 2100) -- 600 m on: not a new place, but far from the wreck
    victim.wreck = nil
    seconds(2)
    check(victim.x ~= wx or victim.active == 0, 'and is gone when the player is far from it')
  end
  local mine = some(function(c) return c.id and cars[c.id].alpha == 1 end)
  for _ = 1, 60 do if mine then break end seconds(1) mine = some(function(c) return c.id and cars[c.id].alpha == 1 end) end
  local all, id2 = traffic.info().all, mine.id
  S.me.id = id2
  frame(0) frame(0)
  check(not traffic.isOurs(id2) and traffic.info().all == all, 'the player takes one: it is left alone, its driver has another one')
  S.me.id = player.id
  hour = 0.5
  seconds(8)
  local night, day = 0, 0
  for o in pairs(statics) do if o.kind == 'TSStatic' and not o.isHidden then if o.shapeName:find('_night_') then night = night + 1 else day = day + 1 end end end
  check(night > 20 and day == 0, string.format('at night %d copies have their lights on, %d not', night, day))
  hour = 0
  noTrouble()
  traffic.stop()
  check(count(function(c) return c ~= player and c.model ~= 'police' and c.model ~= 'truck' and c.id ~= id2 end) == 0 and next(statics) == nil and cars[id2], 'stop takes everything away but the car the player took')
  check(cars[lent[1].id] ~= nil and #traffic.cars() == 0 and traffic.info().phase == 'off', 'and leaves the police cars to the police')
end

-- how deep is one car in another? A look at 15 x 7 points of the one, in the measures of the other. Not the way the mod does it
local function inside(a, b)
  for i = -7, 7 do for k = -3, 3 do
    local x, y = a.x + a.fx * i / 7 * a.l / 2 + a.fy * k / 3 * a.w / 2, a.y + a.fy * i / 7 * a.l / 2 - a.fx * k / 3 * a.w / 2
    local rx, ry = x - b.x, y - b.y
    if abs(rx * b.fx + ry * b.fy) < b.l / 2 and abs(rx * b.fy - ry * b.fx) < b.w / 2 then return true end
  end end
  return false
end
local function body(c) return {x = c.x - c.fx * 0.4, y = c.y - c.fy * 0.4, fx = c.fx, fy = c.fy, l = 4.4, w = 1.8, v = c.v} end

print('Fast and against the traffic on narrow roads')
country()
for round, speed in ipairs({55, 30}) do
  local time = load({cars = 12, copies = 60, screen = true, patrols = true, files = disk, at = {502, 100}}, 0)
  if round == 1 then check(time < 30 and BAKED <= 14, string.format('the next time it is ready after %.0f s', time)) end
  local solid, ghost, late, near, dense, n = 0, 0, 0, 0, 0, 0
  ON_PUT = function(c)
    local me, he = body(player), body(c)
    he.v = max(0, he.v)
    for t = 0, 0.25, 0.05 do
      local a, b = {x = me.x + me.fx * speed * t, y = me.y + me.fy * speed * t, fx = me.fx, fy = me.fy, l = me.l, w = me.w}, {x = he.x + he.fx * 18 * t, y = he.y + he.fy * 18 * t, fx = he.fx, fy = he.fy, l = he.l, w = he.w}
      if (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 < 40 and inside(a, b) then solid = solid + 1 break end
    end
  end
  for f = 1, 60 * 60 do
    player.x = 500 + math.sin(f / 90) * 1.7 -- weaves over both lanes
    frame(min(speed, 5 + f / 12))
    if player.y > 3600 then put(502, 200) end
    local me = body(player)
    for o in pairs(statics) do if o.kind == 'TSStatic' and not o.isHidden and o.x and (o.x - me.x) ^ 2 + (o.y - me.y) ^ 2 < 40 then
      local rides = false
      for _, c in pairs(cars) do if c ~= player and c.active == 1 and abs(c.x - o.x) < 1.5 and abs(c.y - o.y) < 2.5 then rides = true end end
      if not rides and inside(me, {x = o.x, y = o.y, fx = o.fx, fy = o.fy, l = 4.4, w = 1.8}) then ghost = ghost + 1 end
    end end
    if f % 6 == 0 then
      n = n + 1 dense = dense + around(300)
      for _, c in ipairs(traffic.cars()) do
        local fwd, w = (c.x - player.x) * player.fx + (c.y - player.y) * player.fy, abs((c.x - player.x) * player.fy - (c.y - player.y) * player.fx)
        local closing = player.v - c.speed * (c.dx * player.fx + c.dy * player.fy)
        if w < 4 and fwd > 0 and fwd < closing * 1.2 then near = near + 1 if not c.id then late = late + 1 end end
      end
    end
  end
  ON_PUT = nil
  local i = traffic.info()
  check(solid == 0 and ghost == 0, string.format('%.0f km/h: %d turned solid in the player, %d frames with a copy in the player', speed * 3.6, solid, ghost))
  check(near > 15 and late <= near * 0.03 and i.removed <= 1, string.format('of %d looks at somebody 1.2 s away %d were still copies, %d had to go because they were hit', near, late, i.removed))
  check(dense / n > 4, string.format('%.1f cars within 300 m on average', dense / n))
  noTrouble()
  if round == 1 then traffic.stop() end
end

print('Put somewhere else')
do
  local bad, tries, full = 0, 0, 1e9
  for k = 1, 24 do
    local list = {}
    for _, a in ipairs(shownNow()) do if (a.car ~= nil) == (k % 2 == 0) then list[#list + 1] = a end end
    local at = list[math.random(math.max(1, #list))]
    if at then
      tries = tries + 1
      local o = map.objects[player.id].pos
      local near = (o.x - at.x) ^ 2 + (o.y - at.y) ^ 2 < 160 ^ 2 -- a short way: the street stays as full as it is
      put(at.x, at.y)
      for f = 1, 30 do
        frame(0)
        if around(f == 1 and not near and 39 or 5) > 0 then bad = bad + 1 end
      end
      full = min(full, around(700))
      seconds(1)
    end
  end
  check(tries > 15 and bad == 0, string.format('put onto somebody %d times: %d times somebody was still there', tries, bad))
  put(502, 200) seconds(0.5) put(502, 3000) frame(0)
  check(around(39) == 0 and around(700) >= 15, string.format('2.8 km away: at once %d cars are around, nobody within 40 m (at least %d before)', around(700), full))
  local hit
  for _ = 1, 60 * 60 do frame(0) if around(30) > 0 then hit = true break end end
  map.objects[player.id].damage = 900 frame(0)
  local before = around(30)
  map.objects[player.id].damage = 0 frame(0)
  check(hit and before > 0 and around(7.5) == 0 and around(30) >= before - 1, string.format('a reset on the spot: %d of %d within 30 m stay, nobody stands where he is', around(30), before))
  traffic.arrive(player.x, player.y + 300, 0)
  local left = 0
  for _, a in ipairs(shownNow()) do if dist(a, player.x, player.y + 300) < 39 then left = left + 1 end end
  check(left == 0, 'a place can be made free before the player comes')
  check(traffic.clear(player.x + 9000, player.y, 40) == true, 'the police ask for a place where nobody is')
  local c = some(function(e) return dist(e) < 150 end)
  check(not c or traffic.clear(c.x, c.y, 20) == false, 'and nobody is taken away close to the player')
  local removed = traffic.info().removed -- on a bridge above them nobody is in the way
  player.z, S.me.z = 9, 9
  put(500, 300)
  local under = 0
  for _ = 1, 60 * 50 do frame(0) S.me.z = 9 if around(5) > 0 then under = under + 1 end end
  check(under > 0 and traffic.info().removed == removed, string.format('on a bridge: they drive along below (%d frames), nobody goes', under))
  player.z, S.me.z = 0.4, 0.4
  S.chase = true
  for k = 1, 6 do S.cops[k] = {id = 9000 + k, x = 0, y = -900, z = 0, dx = 0, dy = 1, speed = 0} end
  put(502, 200)
  local reals, k = 0, 0
  for f = 1, 60 * 30 do frame(min(30, f / 30)) if f > 600 and f % 6 == 0 then k = k + 1 reals = reals + traffic.info().real end end
  check(reals / k <= 7 and reals / k > 1.5, string.format('a chase with six police cars: %.1f real cars on average', reals / k))
  noTrouble()
  traffic.stop()
end

print('Without a loading screen, and when things go wrong')
do
  town()
  begin({cars = 7, copies = 40, files = disk})
  local nearest = 1e9
  local spawn = core_vehicles.spawnNewVehicle
  core_vehicles.spawnNewVehicle = function(m, o) nearest = min(nearest, sqrt((o.pos.x - player.x) ^ 2 + (o.pos.y - player.y) ^ 2)) return spawn(m, o) end
  seconds(3)
  for f = 1, 60 * 10 do frame(12) if player.y > 1300 then put(652, 130) end end
  local stay = count(function(c) return c ~= player and c.active == 1 and c.goal == nil and c.v == 0 end)
  check(nearest >= 100 and frozen == 0 and stay == 0, string.format('driving off at once: made %.0f m away at least, none while driving, %d left standing', nearest, stay))
  local was = spawns
  seconds(40)
  core_vehicles.spawnNewVehicle = spawn
  check(spawns > was and traffic.info().copies, 'it goes on when the player stands: ' .. traffic.info().text)
  noTrouble()
  traffic.stop()
  check(count(function(c) return c ~= player end) == 0 and next(statics) == nil, 'all gone')

  begin({cars = 7, copies = 0})
  seconds(20)
  local most, before = 0, spawns
  for k = 1, 60 * 40 do frame(min(20, k / 60)) most = max(most, live()) if player.y > 1300 then put(652, 130) end end
  check(traffic.isReady() and spawns == before and most <= 7 and most > 0, string.format('only real cars: at most %d at once', most))
  noTrouble()
  traffic.stop()

  local function broken(what, fn)
    begin({cars = 7, copies = 60, screen = true})
    BROKEN = fn
    for _ = 1, 60 * 190 do frame(0) if traffic.isReady() then break end end
    seconds(3)
    local i = traffic.info()
    check(traffic.isReady() and not i.copies and i.phase == 'ready' and traffic.progress() == 1, what .. ': ' .. i.text)
    traffic.stop()
  end
  broken('no mesh to read', function() return nil end)
  broken('the game throws', function() error('something new in the game') end)
  local real = createObject
  createObject = function(kind) if kind == 'TSStatic' then error('cannot') end return real(kind) end
  broken('no objects', nil)
  createObject = real
  -- the police cars never come
  local time = load({cars = 7, copies = 40, screen = true, patrols = true, files = disk})
  check(time > 55 and time < 90, string.format('no police cars: it does not wait for ever (%.0f s)', time))
  traffic.stop()
  gameplay_traffic.getState = function() return 'on' end
  check(traffic.start({}) == false, "it does not start next to the game's own traffic")
end

print(string.format('\n%d ok, %d failed', good, bad))
if bad > 0 then error('failed', 0) end
