-- A small stand-in for the vehicle side of BeamNG, for testing the suspect: the game's REAL ai.lua and graphpath.lua drive
-- a simple car (two axles, tyres that saturate, friction circle). Flat ground, no suspension, no weight transfer.
-- Returns world(options): build a road network, put cars, walls and spike strips on it, step it.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/'
if not SUSPECT_WORLD_LOADED then
  SUSPECT_WORLD_LOADED = true
  package.path = (os.getenv('MOD') or 'policecommand') .. '/lua/vehicle/?.lua;' .. GAME .. 'common/?.lua;' .. GAME .. 'vehicle/?.lua;' .. package.path
  table.clear, table.new = require('table.clear'), require('table.new')
  nop = function() end
  log, dump, dumps = nop, nop, tostring
  dofile(GAME .. 'common/mathlib.lua')
  dofile(GAME .. 'common/filters.lua')
  tableMerge = tableMerge or function(a, b) for k, x in pairs(b) do a[k] = x end return a end
  local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
  tableSize, tableSizeC = tableSize or count, tableSizeC or count
  package.loaded.particles = {getMaterialsParticlesTable = function() return {[10] = {name = 'ASPHALT'}, [11] = {name = 'DIRT'}, [4] = {name = 'RUBBER'}} end}
end
local graphpath = require('graphpath')
local sqrt, abs, sin, cos, atan2, min, max = math.sqrt, math.abs, math.sin, math.cos, math.atan2, math.min, math.max
local function clamp(x, a, b) return x < a and a or x > b and b or x end
local LF, LR, H = 1.25, 1.45, 1 / 240 -- m from the middle to the axles; physics step

-- o: nodes = {name = {x, y, radius}}, edges = {{a, b, drivability, oneWay}}, x, y, yaw (0 = north, clockwise), speed, grip, dirt, mod = path of the mod
return function(o)
  local W = {time = 0, cars = {}, walls = {}, poles = {}, gearing = 1, change = 0, mode = 'arcade', strips = {}, crashes = {}, stripHits = 0, off = 0, worstOff = 0, doing = {}, top = 0, offWheels = 0}
  local grip, dirt = o.grip or 0.9, o.dirt or 0.55
  local car = {x = o.x, y = o.y, yaw = o.yaw or 0, u = o.speed or 0, v = 0, r = 0, w = 1.9, len = 4.7}
  W.car = car

  -- the road network, in the game's own class
  local G = graphpath.newGraphpath(10, 10)
  for name, n in pairs(o.nodes) do G:setPointPositionRadius(name, vec3(n[1], n[2], 0), n[3] or 5) end
  for _, e in ipairs(o.edges) do
    local a, b = o.nodes[e[1]], o.nodes[e[2]]
    G:bidiEdge(e[1], e[2], sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2), e[3] or 1, 30, e[4] and '+' or '-+', e[4] or false, 0)
  end
  W.graph = G
  local function roadDist(x, y) -- metres outside the nearest road, negative = on it
    local best, a, b = 1e9
    for _, e in ipairs(o.edges) do
      local p, q = o.nodes[e[1]], o.nodes[e[2]]
      local ex, ey = q[1] - p[1], q[2] - p[2]
      local t = clamp(((x - p[1]) * ex + (y - p[2]) * ey) / (ex * ex + ey * ey), 0, 1)
      local d = sqrt((x - p[1] - ex * t) ^ 2 + (y - p[2] - ey * t) ^ 2) - ((p[3] or 5) + ((q[3] or 5) - (p[3] or 5)) * t)
      if d < best then best, a, b = d, e[1], e[2] end
    end
    return best, a, b
  end
  W.roadDist = roadDist

  objectId = 1
  local function nose() return sin(car.yaw), cos(car.yaw) end
  local objects = {}
  mapmgr = {mapData = G, objects = objects, rules = {rightHandDrive = false}, requestMap = nop,
    setSurfaceNormalBelow = function(n) n:set(0, 0, 1) end, surfaceNormalBelow = function() return vec3(0, 0, 1) end,
    findClosestRoad = function(p) local d, a, b = roadDist(p.x, p.y) return a, b, max(0, d) end,
    getObjects = function()
      for id, c in pairs(W.cars) do
        local t = objects[id] or {id = id, active = true, damage = 0, states = {}, pos = vec3(), dirVec = vec3(), dirVecUp = vec3(0, 0, 1), vel = vec3()}
        t.pos:set(c.x, c.y, 0.3); t.dirVec:set(c.dx, c.dy, 0); t.vel:set(c.dx * c.speed, c.dy * c.speed, 0)
        objects[id] = t
      end
      for id in pairs(objects) do if not W.cars[id] then objects[id] = nil end end
      return objects
    end}
  local function castRay(ox, oy, dx, dy, dist)
    for _, w in ipairs(W.walls) do
      local ex, ey = w[3] - w[1], w[4] - w[2]
      local det = dx * ey - dy * ex
      if abs(det) > 1e-9 then
        local t = ((w[1] - ox) * ey - (w[2] - oy) * ex) / det
        local s = ((w[1] - ox) * dy - (w[2] - oy) * dx) / det
        if t > 0 and t < dist and s >= 0 and s <= 1 then dist = t end
      end
    end
    for _, p in ipairs(W.poles) do -- x, y, radius
      local t, side = (p[1] - ox) * dx + (p[2] - oy) * dy, abs((p[1] - ox) * dy - (p[2] - oy) * dx)
      if t > 0 and side < p[3] and t - p[3] < dist then dist = max(0, t - p[3]) end
    end
    return dist
  end
  local function front() local dx, dy = nose() return car.x + dx * car.len / 2, car.y + dy * car.len / 2, 1.5 end
  local function velocity() local dx, dy = nose() return dx * car.u + dy * car.v, dy * car.u - dx * car.v, 0 end
  obj = {getGravity = function() return -9.81 end,
    getFrontPosition = function() return vec3(front()) end, getFrontPositionXYZ = front, getPosition = function() return vec3(car.x, car.y, 0.3) end,
    getDirectionVector = function() local x, y = nose() return vec3(x, y, 0) end, getDirectionVectorXYZ = function() local x, y = nose() return x, y, 0 end,
    getDirectionVectorUp = function() return vec3(0, 0, 1) end, getDirectionVectorUpXYZ = function() return 0, 0, 1 end,
    getVelocityXYZ = velocity, getSmoothRefVelocityXYZ = velocity, getVelocity = function() return vec3(velocity()) end,
    getSurfaceHeightBelow = function(_, p) return W.height and W.height(p.x, p.y) or 0 end, getInitialWidth = function() return car.w end, getInitialLength = function() return car.len end,
    getObjectInitialLength = function(_, id) return W.cars[id].length end, getObjectInitialWidth = function(_, id) return W.cars[id].width end,
    getObjectFrontPositionXYZ = function(_, id) local c = W.cars[id] return c.x + c.dx * c.length / 2, c.y + c.dy * c.length / 2, 0.5 end,
    getStaticFrictionCoef = function() return W.gripHere or grip end, getSimTime = function() return W.time end, getId = function() return 1 end,
    setSelfCollisionMode = nop, setAerodynamicsMode = nop, debugDrawProxy = {},
    castRayStatic = function(_, p, d, dist) return castRay(p.x, p.y, d.x, d.y, dist) end,
    queueGameEngineLua = function(_, t)
      local doing = t:match('fugitive%(%d+, "(.-)"%)')
      if doing and W.doing[#W.doing] ~= doing then W.doing[#W.doing + 1] = doing end
      if t:find('telemetry') then W.telemetry = t end
    end}
  local held = {steering = 0, throttle = 0, brake = 0, parkingbrake = 0}
  local now = {steering = 0, throttle = 0, brake = 0, parkingbrake = 0} -- what reaches the car, taken over once per frame like the game does
  local events = 0
  input = {event = function(n, x) assert(x == x, 'NaN in ' .. n); held[n] = x; if n == 'brake' then events = events + 1 end end,
    updateGFX = function(dt)
      if events > 1 then W.helped = (W.helped or 0) + dt end -- somebody spoke after the AI
      events = 0
      local d = 4 * dt
      now.steering = now.steering + clamp(clamp(held.steering, -1, 1) - now.steering, -d, d)
      now.throttle, now.brake, now.parkingbrake = clamp(held.throttle, 0, 1), clamp(held.brake, 0, 1), held.parkingbrake
    end}
  W.pedals = now
  electrics = {values = {gear = 'D', rpm = 2000, clutch = 0, smoothShiftLogicAV = 0, ignitionLevel = 2, throttle = 0, brake = 0}, stop_turn_signal = nop, set_warn_signal = nop, horn = nop, toggle_left_signal = nop, toggle_right_signal = nop, set_lightbar_signal = nop}
  sensors = {gx = 0, gy = 0, gz = -9.81, gx2 = 0}
  wheels = {wheels = {}, wheelCount = 4}
  for i = 0, 3 do wheels.wheels[i] = {lastSlip = 0, downForceRaw = 3500, isPropulsed = i > 1, contactMaterialID1 = 10, contactMaterialID2 = 4, node1 = i} end
  controller = {mainController = {setGearboxMode = function(m) W.mode = m end, shiftToGearIndex = function(i) W.lever = i end, gearboxMode = 'arcade'}, isFrozen = false}
  powertrain = {getDevicesByCategory = function() return {} end, getDevice = function() return {outputTorqueState = 1, type = 'automaticGearbox'} end, getDevices = function() return {} end, getOrderedDevices = function() return {} end}
  sounds, guihooks, dataLogger = {updateObjType = nop}, {message = nop, trigger = nop}, {logData = nop}
  v, thrusters, beamstate, playerInfo = {data = {}}, {applyVelocity = nop, applyAccel = nop}, {damage = 0}, {anyPlayerSeated = false}
  obj.getNodePosition = function(_, i) local x, y = nose() local a, m = i < 2 and LF or -LR, i % 2 == 0 and -0.8 or 0.8 return vec3(x * a + y * m, y * a - x * m, 0) end
  obj.getObjectCenterPosition = function(_, id) local c = W.cars[id] return vec3(c.x, c.y, 0.7) end
  obj.getObjectDirectionVector = function(_, id) local c = W.cars[id] return vec3(c.dx, c.dy, 0) end
  obj.getObjectDirectionVectorUp = function() return vec3(0, 0, 1) end
  obj.getObjectInitialHeight = function() return 1.5 end
  color = function() return 0 end
  package.loaded.aiDebugDraw = nil
  for name in pairs(package.loaded) do if name:find('policecommand') then package.loaded[name] = nil end end
  ai = dofile(GAME .. 'vehicle/ai.lua')
  do -- the same trick as in watcher.lua, for the tests' own eyes
    local d = require('aiDebugDraw')
    local init = d.init
    d.init = function(c) W.brain = c; return init(c) end
    pcall(d.enable)
    d.init, ai.debugDraw = init, nop
    d.policecommandBrain = W.brain -- it only comes out once
  end

  local hooks = {}
  function W.load(name)
    local e = dofile((o.mod or 'policecommand') .. '/lua/vehicle/extensions/policecommand/' .. name .. '.lua')
    hooks[#hooks + 1] = e
    return e
  end
  function W.addCar(id, x, y, dx, dy, speed, length, width, script)
    local n = sqrt(dx * dx + dy * dy)
    W.cars[id] = {x = x, y = y, dx = dx / n, dy = dy / n, speed = speed or 0, length = length or 4.9, width = width or 2, script = script}
    return W.cars[id]
  end

  local function push(bx, by, depth, vx0, vy0, id) -- out of something solid, and the speed into it is gone
    local dx, dy = nose()
    local vx, vy = velocity()
    local into = -((vx - vx0) * bx + (vy - vy0) * by)
    car.x, car.y = car.x + bx * depth, car.y + by * depth
    W.contact = W.time
    if into <= 0 then return end
    if into > 2 then W.crashes[#W.crashes + 1] = {time = W.time, speed = into, id = id, x = car.x, y = car.y} end
    vx, vy = vx + bx * into, vy + by * into
    car.u, car.v = vx * dx + vy * dy, vx * dy - vy * dx
  end
  local function touch()
    local dx, dy = nose()
    for id, c in pairs(W.cars) do
      local rx, ry = car.x - c.x, car.y - c.y
      if rx * rx + ry * ry < 49 then
        local best, bx, by = 1e9
        for k = 1, 4 do
          local ax, ay = dx, dy
          if k == 2 then ax, ay = dy, -dx elseif k == 3 then ax, ay = c.dx, c.dy elseif k == 4 then ax, ay = c.dy, -c.dx end
          local ra = car.len / 2 * abs(ax * dx + ay * dy) + car.w / 2 * abs(ax * dy - ay * dx)
          local rb = c.length / 2 * abs(ax * c.dx + ay * c.dy) + c.width / 2 * abs(ax * c.dy - ay * c.dx)
          local d = rx * ax + ry * ay
          local depth = ra + rb - abs(d)
          if depth < best then best, bx, by = depth, d < 0 and -ax or ax, d < 0 and -ay or ay end
        end
        if best > 0 and c.loose then -- a car with its brakes on, as heavy as this one: a hit moves it a bit, leaning on it hardly
          local vx, vy = velocity()
          local into = -((vx - (c.vx or 0)) * bx + (vy - (c.vy or 0)) * by)
          car.x, car.y = car.x + bx * best, car.y + by * best
          if into > 0 then
            vx, vy = vx + bx * into * 0.55, vy + by * into * 0.55
            car.u, car.v = vx * dx + vy * dy, vx * dy - vy * dx
            c.vx, c.vy = (c.vx or 0) - bx * into * 0.5, (c.vy or 0) - by * into * 0.5
          end
        elseif best > 0 then push(bx, by, best, c.dx * c.speed, c.dy * c.speed, id) end
      end
    end
    for _, w in ipairs(W.walls) do
      local ex, ey = w[3] - w[1], w[4] - w[2]
      local n = sqrt(ex * ex + ey * ey)
      ex, ey = ex / n, ey / n
      for k = -1, 1, 2 do for m = -1, 1, 2 do
        local px, py = car.x + dx * car.len / 2 * k + dy * car.w / 2 * m, car.y + dy * car.len / 2 * k - dx * car.w / 2 * m
        local along, side = (px - w[1]) * ex + (py - w[2]) * ey, (px - w[1]) * ey - (py - w[2]) * ex
        local mine = (car.x - w[1]) * ey - (car.y - w[2]) * ex
        if along > -0.2 and along < n + 0.2 and side * mine < 0 then
          local s = mine > 0 and 1 or -1
          push(ey * s, -ex * s, abs(side), 0, 0, 'wall')
        end
      end end
    end
    for _, p in ipairs(W.poles) do -- the nearest place of the body to the pole
      local rx, ry = p[1] - car.x, p[2] - car.y
      local a, b = rx * dx + ry * dy, rx * dy - ry * dx
      local ca, cb = clamp(a, -car.len / 2, car.len / 2), clamp(b, -car.w / 2, car.w / 2)
      local d = sqrt((a - ca) ^ 2 + (b - cb) ^ 2)
      if d < p[3] then
        local na, nb, depth
        if d > 0.001 then na, nb, depth = (ca - a) / d, (cb - b) / d, p[3] - d
        elseif car.w / 2 - abs(b) < car.len / 2 - abs(a) then na, nb, depth = 0, b > 0 and -1 or 1, car.w / 2 - abs(b) + p[3]
        else na, nb, depth = a > 0 and -1 or 1, 0, car.len / 2 - abs(a) + p[3] end
        W.clips = (W.clips or 0) + ((W.clipped or -9) < W.time - 1 and 1 or 0)
        W.clipped = W.time
        push(dx * na + dy * nb, dy * na - dx * nb, depth, 0, 0, 'pole')
      end
    end
    for _, s in ipairs(W.strips) do
      if not s.hit and not s.gone then
        for k = -1, 1, 2 do for m = -0.8, 0.8, 1.6 do
          local a = k < 0 and -LR or LF
          local px, py = car.x + dx * a + dy * m, car.y + dy * a - dx * m
          local ex, ey = s[3] - s[1], s[4] - s[2]
          local n = sqrt(ex * ex + ey * ey)
          local along, side = ((px - s[1]) * ex + (py - s[2]) * ey) / n, ((px - s[1]) * ey - (py - s[2]) * ex) / n
          if along > 0 and along < n and abs(side) < 0.3 and not s.hit then s.hit = W.time; W.stripHits = W.stripHits + 1 end
        end end
      end
    end
  end

  -- tyre: full side force at about 8 degrees, a bit less beyond it
  local function tyre(a)
    local q = a / 0.13
    local m = min(1, abs(q))
    local f = m * (1.5 - 0.5 * m * m)
    if abs(q) > 1.6 then f = max(0.88, 1 - (abs(q) - 1.6) * 0.08) end
    return q > 0 and -f or f
  end

  function W.step(dt)
    dt = dt or 1 / 60
    electrics.values.smoothShiftLogicAV, electrics.values.wheelspeed = abs(car.u) / 0.3, abs(car.u) -- the AI only brakes while this says the car rolls
    ai.updateGFX(dt)
    input.updateGFX(dt)
    electrics.values.throttle, electrics.values.brake = now.throttle, now.brake
    for _, h in ipairs(hooks) do h.updateGFX(dt) end
    local wasU = car.u
    electrics.values.gear = W.gearing < 0 and 'R' or 'D'
    for _ = 1, math.floor(dt / H + 0.5) do
      local dx, dy = nose()
      local mf, mr, offs = 0, 0, 0 -- grip per axle, from what each wheel stands on
      for m = -0.8, 0.8, 1.6 do
        local f = roadDist(car.x + dx * LF + dy * m, car.y + dy * LF - dx * m) > 0.05
        local b = roadDist(car.x - dx * LR + dy * m, car.y - dy * LR - dx * m) > 0.05
        mf, mr = mf + (f and dirt or grip) / 2, mr + (b and dirt or grip) / 2
        offs = offs + (f and 1 or 0) + (b and 1 or 0)
      end
      W.offWheels, W.gripHere = offs, (mf + mr) / 2
      local delta = now.steering * 0.6
      local Ff, Fr = mf * 9.81 * LR / (LF + LR), 1.08 * mr * 9.81 * LF / (LF + LR) -- what each axle can hold, per kg of car; a road car slides at the front first
      local s = car.u >= 0 and 1 or -1
      local drive, brakeF, brakeR = 0, 0, 0
      -- the gearbox: by itself it needs 1.3 s for a change of direction and waits until the car stands, told by hand 0.4 s
      local goes
      if W.mode == 'realistic' then goes = (W.lever or 2) < 0 and -1 or 1
      else goes = abs(car.u) < 0.3 and (now.brake > now.throttle and -1 or now.throttle > 0 and 1) or W.gearing end
      if goes ~= W.gearing then W.gearing, W.change = goes, W.mode == 'realistic' and 0.4 or 1.3 end
      W.change = max(0, W.change - H)
      local pull = W.change > 0 and 0 or 1
      if W.mode == 'realistic' then
        drive = pull * now.throttle * (goes > 0 and min(6.5, 150 / max(1, abs(car.u)), 0.85 * Fr) or car.u > -10 and -5 or 0)
        brakeF, brakeR = now.brake * Ff * 0.95, now.brake * Fr * 0.65
      elseif car.u > 0.3 or car.u > -0.3 and now.throttle > now.brake then
        drive = pull * now.throttle * min(6.5, 150 / max(1, abs(car.u)), 0.85 * Fr)
        brakeF, brakeR = now.brake * Ff * 0.95, now.brake * Fr * 0.65 -- front bias, anti-lock
      else -- arcade gearbox: the brake pedal is reverse
        drive = car.u > -10 and pull * -now.brake * 4 or 0
        brakeF, brakeR = now.throttle * Ff * 0.95, now.throttle * Fr * 0.65
      end
      if now.parkingbrake > 0.5 then brakeR = Fr end
      local Fxf, Fxr = -s * brakeF, drive - s * brakeR - 0.0004 * car.u * abs(car.u) - s * 0.1
      if abs(car.u) < 0.2 and drive == 0 then Fxf, Fxr, car.u = 0, 0, car.u * 0.9 end
      Fxf, Fxr = clamp(Fxf, -Ff, Ff), clamp(Fxr, -Fr, Fr)
      local vv = max(2.5, abs(car.u))
      local Fyf = tyre(atan2(car.v + LF * car.r, vv) - delta * s) * sqrt(max(0.04, Ff * Ff - Fxf * Fxf))
      local Fyr = tyre(atan2(car.v - LR * car.r, vv)) * sqrt(max(0.04, Fr * Fr - Fxr * Fxr))
      if abs(car.u) < 2.5 then Fyf = Fyf * (car.u / 2.5) ^ 2 end -- rolling without slip there (see below): turned wheels do not hold it back
      local ax = Fxr + Fxf * cos(delta) - Fyf * sin(delta) + car.v * car.r
      local ay = Fyr + Fyf * cos(delta) + Fxf * sin(delta) - car.u * car.r
      car.u, car.v = car.u + ax * H, car.v + ay * H
      car.r = car.r + (LF * Fyf * cos(delta) - LR * Fyr) / 1.6 * H -- 1.6 m^2: how hard it is to turn, per kg
      if abs(car.u) < 2.5 then -- crawling: rolls without slip
        local k = abs(car.u) / 2.5
        car.r = car.r * k + (1 - k) * car.u * math.tan(delta) / (LF + LR)
        car.v = car.v * k
      end
      car.yaw = car.yaw + car.r * H
      dx, dy = nose()
      car.x, car.y = car.x + (dx * car.u + dy * car.v) * H, car.y + (dy * car.u - dx * car.v) * H
    end
    for i = 0, 3 do
      wheels.wheels[i].lastSlip = abs(car.v) * 0.3 + (now.brake > 0.8 and 0.03 * abs(car.u) or 0)
      wheels.wheels[i].contactMaterialID1 = W.offWheels > i and 11 or 10
    end
    touch()
    sensors.gy = -(car.u - wasU) / dt
    for _, c in pairs(W.cars) do
      if c.script then c.script(c, W, dt) end
      if c.vx then
        local s = sqrt(c.vx ^ 2 + c.vy ^ 2)
        local k = max(0, 1 - 6.5 * dt / max(0.01, s))
        c.x, c.y, c.vx, c.vy = c.x + c.vx * dt, c.y + c.vy * dt, c.vx * k, c.vy * k
      end
      c.x, c.y = c.x + c.dx * c.speed * dt, c.y + c.dy * c.speed * dt
    end
    W.time = W.time + dt
    W.over = roadDist(car.x, car.y) + car.w / 2 -- metres its outer side is over the edge
    if W.over > 0.3 then W.off = W.off + dt end
    W.worstOff, W.top = max(W.worstOff, W.over), max(W.top, car.u)
  end

  -- what the game side sends: strips and roadblock cars within reach, 8 numbers each
  function W.hazardList(list, range)
    local out = {}
    for _, h in ipairs(list) do
      if not h.gone and (h.x - car.x) ^ 2 + (h.y - car.y) ^ 2 < (range or 250) ^ 2 then
        for _, n in ipairs({h.kind, h.x, h.y, h.dx, h.dy, h.half, h.gap or 99, h.width or 0}) do out[#out + 1] = n end
      end
    end
    return out
  end
  return W
end
