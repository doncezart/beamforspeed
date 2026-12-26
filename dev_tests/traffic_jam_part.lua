-- (second half of traffic_jam_test.lua, it runs behind the stand-in for the game of traffic_city_test.lua)
local PART, SEED, MINUTES = arg[1], arg[2], arg[3]
math.randomseed(SEED)
STEP = 1 / 30
local R = lib('trafficroads')
local LOG = {}
log = function(l, _, m) if l == 'E' or l == 'W' then problems[#problems + 1] = tostring(m) end if l == 'I' and not tostring(m):find('appeared in the last minute') then LOG[#LOG + 1] = string.format('%6.1f %s', NOW, tostring(m)) end end

local W = dofile(os.getenv('ROADS') or 'dev_tests/roads_east.lua') -- or roads_west.lua: West Coast USA
local graph, pos, rad = {}, {}, {}
local function vec(p) return p and vec3(p[1], p[2], p[3]) or nil end
for id, p in pairs(W.nodes) do pos[id], rad[id], graph[id] = vec(p), p[4], {} end
for _, l in ipairs(W.links) do
  local d = {inNode = l[1], outNode = l[2], drivability = l[3], speedLimit = l[4], lanes = l[5], oneWay = l[6], inPos = vec(l[7]), inRadius = l[8] or nil, outPos = vec(l[9]), outRadius = l[10] or nil, gated = l[11] and 10000 or 0}
  graph[l[1]][l[2]], graph[l[2]][l[1]] = d, d
end
map.getGraphpath = function() return {graph = graph, positions = pos, radius = rad} end
local own = R.new(graph, pos, rad, 1) own:build()
local function surface(x, y, z)
  local e, s = own:nearest(x, y, z or 40, 40)
  return e and e.z + e.slope * s or z or 40
end
be.getSurfaceHeightBelow = function(_, x, y, z) if type(x) ~= 'number' then x, y, z = x.x, x.y, x.z end return surface(x, y, z) end
local lights = nil
core_trafficSignals = {getMapNodeSignals = function() return lights end}

---------------------------------------------------------------------------------------------------
-- An honest car
---------------------------------------------------------------------------------------------------
local crowd, mind
local crashes, touches, revs = 0, {}, {s = 0, most = 0, m = 0, last = nil}
function Car:queueLuaCommand(text)
  if self.active ~= 1 then return end
  local c = self
  c.pedal = c.pedal or {steering = 0, throttle = 0, brake = 0, parkingbrake = 0}
  local env = {FILTER_DIRECT = 1, math = math, ipairs = ipairs, pairs = pairs, type = type, table = table, vec3 = vec3, tostring = tostring, tonumber = tonumber,
    input = {event = function(n, v) assert(n and v) c.pedal[n] = v end},
    electrics = {values = {wheelspeed = c.v, smoothShiftLogicAV = c.v / 0.3}, horn = nop, set_warn_signal = function(v) c.hazard = v and true or false end, setLightsState = nop, set_lightbar_signal = nop},
    ai = {setAggression = function(v) assert(v > 0 and v <= 1) end, mode = c.slot and "slotTraffic" or "disabled", setMode = function(m) assert(m == 'disabled') if c.slot then c.pedal.steering, c.pedal.throttle, c.pedal.brake, c.pedal.parkingbrake = 0, 0, 0, 0 end c.slot = nil end,
      setSlotTrafficTarget = function(x, y, z, v) assert(x == x and v >= 0) c.slot = {x, y, v, NOW} end},
    controller = {getController = function() end, mainController = {setGearboxMode = function(m) c.mode = m end, shiftToGearIndex = nop}},
    beamstate = {breakBreakGroup = nop, deflateTire = nop}, wheels = {wheelIDs = {}, wheels = {}}, v = {data = {nodes = {}}}, obj = {applyForceVectorTime = nop}}
  setmetatable(env, {__index = function(_, k) error('no ' .. tostring(k) .. ' in ' .. text:sub(1, 200)) end})
  setfenv(assert(loadstring(text), text), env)()
end
local function clampTo(v, lo, hi) return max(lo, min(hi, v)) end
local function honest(c, dt) -- c.v along the car, c.w sideways (to the right)
  c.w, c.gear, c.pedal = c.w or 0, c.gear or 0, c.pedal or {steering = 0, throttle = 0, brake = 0, parkingbrake = 0}
  local p, g = c.pedal, c.slot
  local speed = sqrt(c.v * c.v + c.w * c.w)
  if g then -- ai.lua: updateGFX, targetFollowControl, driveToTarget
    local want = NOW - g[4] <= 0.5 and g[3] or 0
    local nx, ny = c.x + c.fx * 1.8, c.y + c.fy * 1.8
    local rx, ry = g[1] - nx, g[2] - ny
    local len = max(0.1, sqrt(rx * rx + ry * ry))
    p.throttle, p.brake = clampTo(want - speed, 0, 1), clampTo(speed - want, 0, 1)
    p.steering = math.asin(clampTo((rx * c.fy - ry * c.fx) / len, -1, 1))
    p.parkingbrake = speed < 0.15 and want <= 0.25 and 1 or 0
    if c.v < 0 and speed > 0.1 then p.brake = 0 end
  end
  -- the arcade gearbox: automaticGearbox.lua
  local av = c.v / 0.3
  local gas, stop = p.throttle, p.brake
  if c.gear < 0 and av <= 0.15 or c.gear <= 0 and av < -1 then gas, stop = stop, gas end
  c.shift = max(0, (c.shift or 0) - dt)
  if c.shift <= 0 then
    if abs(av) < 5 and gas <= 0 then stop = max(stop, 0.3) c.gear = 0 end
    if p.throttle > 0 and p.brake <= 0 and av > -1 and c.gear < 1 then c.gear, c.shift = 1, 0.5
    elseif p.brake > 0.1 and p.throttle <= 0 and av <= 0.15 and c.gear > -1 then c.gear, c.shift = -1, 0.5 end
  end
  if c.shift > 0.15 or c.gear == 0 or c.broken then gas = 0 end
  c.gas = (c.gas or 0) + clampTo(gas - (c.gas or 0), -4 * dt, 1.5 * dt)
  c.turn = (c.turn or 0) + clampTo(p.steering - (c.turn or 0), -2.2 * dt, 2.2 * dt)
  local slope = c.slope or 0 -- + = uphill
  local a = c.gas * c.gear * 4 * max(0.3, 1 - speed / 60) - 9.8 * slope
  local hold = max(stop * 7.5, p.parkingbrake > 0.5 and 5 or 0) + 0.12
  local v = c.v + a * dt
  if abs(v) <= hold * dt then v = 0 else v = v - hold * dt * (v > 0 and 1 or -1) end
  c.v = v
  c.w = abs(c.w) < 6 * dt and 0 or c.w - 6 * dt * (c.w > 0 and 1 or -1)
  local rate = c.v * math.tan(clampTo(c.turn, -1, 1) * 0.58) / 2.65
  local most = 6.5 / max(1, abs(c.v))
  rate = clampTo(rate, -most, most) * dt + (c.spin or 0) * dt
  c.spin = (c.spin or 0) * max(0, 1 - 4 * dt)
  c.fx, c.fy = c.fx * math.cos(rate) + c.fy * math.sin(rate), c.fy * math.cos(rate) - c.fx * math.sin(rate)
  c.x, c.y = c.x + (c.fx * c.v + c.fy * c.w) * dt, c.y + (c.fy * c.v - c.fx * c.w) * dt
  c.lookZ = (c.lookZ or 0) - dt
  if c.lookZ <= 0 then
    c.lookZ = 0.2
    local e, s = own:nearest(c.x, c.y, c.z, 40, c.fx, c.fy)
    if e then c.z, c.slope = e.z + e.slope * s + 0.4, clampTo(e.slope * (e.dx * c.fx + e.dy * c.fy), -0.2, 0.2) end
  end
  if c.v < -0.4 and not c.sledge then
    revs.s, revs.m, revs.most = revs.s + dt, revs.m - c.v * dt, max(revs.most, -c.v)
    c.revm = (c.revm or 0) - c.v * dt
    revs.far = max(revs.far or 0, c.revm)
  else c.revm = 0 end
end
local function box(c) return {x = c.x - c.fx * 0.4, y = c.y - c.fy * 0.4, fx = c.fx, fy = c.fy, l = c.length or 4.4, w = c.width or 1.8} end
local function depth(a, b) -- how deep two boxes are in each other and which way out: from b to a. nil = not at all
  local best, bx, by
  local rx, ry = a.x - b.x, a.y - b.y
  for i = 1, 4 do
    local o = i < 3 and a or b
    local nx, ny = o.fx, o.fy
    if i % 2 == 0 then nx, ny = o.fy, -o.fx end
    local function half(q) return abs(q.fx * nx + q.fy * ny) * q.l / 2 + abs(q.fy * nx - q.fx * ny) * q.w / 2 end
    local d = rx * nx + ry * ny
    local over = half(a) + half(b) - abs(d)
    if over <= 0 then return end
    if not best or over < best then best, bx, by = over, d < 0 and -nx or nx, d < 0 and -ny or ny end
  end
  return best, bx, by
end
local function collide(list)
  for i = 1, #list do for k = i + 1, #list do
    local a, b = list[i], list[k]
    if abs(a.x - b.x) < 7 and abs(a.y - b.y) < 7 and abs(a.z - b.z) < 3 then
      local A, B = box(a), box(b)
      local over, nx, ny = depth(A, B)
      if over then
        local avx, avy, bvx, bvy = a.fx * a.v + a.fy * (a.w or 0), a.fy * a.v - a.fx * (a.w or 0), b.fx * b.v + b.fy * (b.w or 0), b.fy * b.v - b.fx * (b.w or 0)
        local close = (bvx - avx) * nx + (bvy - avy) * ny
        local sa, sb = a.fixed and 0 or b.fixed and 1 or 0.5, b.fixed and 0 or a.fixed and 1 or 0.5
        a.x, a.y, b.x, b.y = a.x + nx * over * sa, a.y + ny * over * sa, b.x - nx * over * sb, b.y - ny * over * sb
        if close > 0 then
          local j = close * 1.15
          local function push(c, B2, s, way)
            if s == 0 then return end
            local ix, iy = nx * j * s * way, ny * j * s * way
            c.v, c.w = c.v + ix * c.fx + iy * c.fy, (c.w or 0) + ix * c.fy - iy * c.fx
            local cross = (-way) * ((a.x + b.x) / 2 - c.x) * iy
            c.spin = clampTo((c.spin or 0) + cross * 0.05, -1.5, 1.5)
          end
          push(a, A, sa, 1) push(b, B, sb, -1)
          if close > 0.8 then
            local hurt = (close - 0.8) ^ 2 * 150
            for _, c in ipairs({a, b}) do local o = map.objects[c.id] if o then o.damage = o.damage + hurt end if hurt > 6000 then c.broken = true end end
          end
          local key = min(a.id, b.id) .. ':' .. max(a.id, b.id)
          if NOW - (touches[key] or -9) > 3 and close > 0.15 then
            if a == player or b == player then crashesMe = (crashesMe or 0) + 1 else crashes = crashes + 1 end
            if DEBUG then
              print(string.format('   touch %.1f s: %d and %d at %.0f %.0f, %.1f m/s', NOW, a.id, b.id, a.x, a.y, close))
              for _, c in ipairs({a, b}) do
                local k
                for _, o in ipairs(mind.drivers) do if o.body and o.body.id == c.id then k = o end end
                if k then print(string.format('        #%s %s e%.0f/%.0f lat %.1f>%.1f off %.1f side %s v%.1f a%.1f vf%.1f real %.1f/%.1f %s/%s to %s hold %s since %.1f turn %.2f dir %.2f', tostring(k.key), k.mode, k.s, k.e.len, k.lat, k.latWant, k.offLat or 0, tostring(k.side), k.v, k.a, k.vf or 0, c.v, c.w or 0, tostring(k.why), tostring(k.no), tostring(k.whom and (k.whom.key or k.whom.kind)), tostring(k.hold ~= nil), k.body.since, c.turn or 0, k.hx * k.e.dx + k.hy * k.e.dy))
                else print('        ' .. (c == player and 'PLAYER' or 'nobody') .. string.format(' v %.1f', c.v)) end
              end
            end
          end
          touches[key] = NOW
        end
      end
    end
  end end
end
local list = {}
local function tick(speed, turn)
  local n = 0
  for _, c in pairs(cars) do
    if c.active == 1 then
      if c ~= player then c.byHand = true if not c.fixed then honest(c, STEP) end end
      n = n + 1 list[n] = c
    end
  end
  for i = n + 1, #list do list[i] = nil end
  table.sort(list, function(a, b) return a.id < b.id end)
  if speed then player.v = speed end
  collide(list)
  frame(player.v, turn)
  for _, c in ipairs(list) do local o = map.objects[c.id] if o then o.vel:set(c.fx * c.v + c.fy * (c.w or 0), c.fy * c.v - c.fx * (c.w or 0), 0) end end
end
be.getObjectVelocityXYZ = function(_, id) local c = cars[id] return c.fx * c.v + c.fy * (c.w or 0), c.fy * c.v - c.fx * (c.w or 0), 0 end
local oldPut = Car.setClusterPosRelRot
function Car:setClusterPosRelRot(...) oldPut(self, ...) self.w, self.spin, self.gas, self.turn, self.gear, self.shift, self.broken, self.lookZ, self.slot = 0, 0, 0, 0, 1, 0.3, nil, 0, nil self.pedal = nil end
local oldReset = Car.setPositionRotation
function Car:setPositionRotation(...) oldReset(self, ...) self.w, self.spin, self.gas, self.turn, self.gear, self.shift, self.broken, self.lookZ, self.slot = 0, 0, 0, 0, 1, 0.6, nil, 0, nil self.pedal = nil end

local function up(fn, name) for i = 1, 60 do local k, v = debug.getupvalue(fn, i) if not k then return end if k == name then return v end end end
local function begins(o)
  o.cars, o.copies, o.screen = o.cars or 12, o.copies or 110, true
  local t = load(o)
  crowd = up(traffic.take, 'crowd') mind = crowd.mind
  crashes, touches, revs = 0, {}, {s = 0, most = 0, m = 0}
  return t
end

---------------------------------------------------------------------------------------------------
-- The player: drives about like a normal one, and now and then stops at the side near a junction to look
---------------------------------------------------------------------------------------------------
local P, junctions = {}, {}
local function setPlayer(e, s, lane)
  P.e, P.s, P.lane, P.v, P.prev, P.plan = e, s, lane or 1, 0, nil, {}
  for i = 1, 3 do P.plan[i] = R.onward(P.plan[i - 1] or e, math.random) end
  local x, y, z, hx, hy = R.pose(nil, e, P.plan[1], s, R.lane(e, s, 1))
  player.x, player.y, player.z, player.fx, player.fy = x, y, z + 0.4, hx, hy
  S.me.z = z + 0.4
end
local function drivePlayer(top)
  local e = P.e
  local want = min(top or 99, e.limit)
  local c = P.plan[1] and R.corner(e, P.plan[1])
  if c and c.speed < 100 then want = min(want, sqrt(c.speed ^ 2 + 4 * max(0, e.len - P.s - c.cut))) end
  for _, o in ipairs(traffic.cars()) do
    local fwd, side = (o.x - player.x) * player.fx + (o.y - player.y) * player.fy, abs((o.x - player.x) * player.fy - (o.y - player.y) * player.fx)
    if fwd > 0 and fwd < 40 and side < 2.2 and abs(o.z - player.z) < 4 then want = min(want, sqrt(6 * max(0, fwd - 7.5))) end
  end
  P.stuck = P.v < 0.3 and (top or 99) > 0 and (P.stuck or 0) + STEP or 0
  if P.stuck > 20 then -- a player would find a way round. This one goes and drives somewhere else
    local n = junctions[math.random(#junctions)]
    P.jumps = (P.jumps or 0) + 1
    setPlayer(n.out[1], n.out[1].len / 2)
    P.stuck = 0
    return tick(0, {player.fx, player.fy})
  end
  P.v = P.v + clampTo(want - P.v, -6 * STEP, 2.5 * STEP)
  P.s = P.s + P.v * STEP
  while P.s > P.e.len do
    P.s, P.prev, P.e = P.s - P.e.len, P.e, table.remove(P.plan, 1)
    P.plan[#P.plan + 1] = R.onward(P.plan[#P.plan] or P.e, math.random)
  end
  local x, y, z, hx, hy = R.pose(P.prev, P.e, P.plan[1], P.s, R.lane(P.e, P.s, 1))
  player.x, player.y, player.z, S.me.z = x - hx * P.v * STEP, y - hy * P.v * STEP, z + 0.4, z + 0.4
  tick(P.v, {hx, hy})
end

do
  local seenPlaces = {}
  for _, n in pairs(own.nodes) do if n.junction and not seenPlaces[n.place] then seenPlaces[n.place] = true junctions[#junctions + 1] = n end end
  table.sort(junctions, function(a, b) return a.id < b.id end)
end
local function junctionNear(x, y, z, r) for _, n in pairs(own.nodes) do if n.junction and (n.x - x) ^ 2 + (n.y - y) ^ 2 < r * r and abs(n.z - z) < 6 then return n end end end

local stood, stands = {}, {}
local function measure() -- every half second: who stands how long
  for _, c in ipairs(traffic.cars()) do
    local d = crowd.all[c.key]
    local w = stood[c.key]
    if not w then w = {t = 0} stood[c.key] = w end
    local moved = w.x and (w.x - c.x) ^ 2 + (w.y - c.y) ^ 2 > 9
    if moved or not w.x or w.last ~= NOW - 0.5 and NOW - (w.last or 0) > 0.7 or d and (d.mode == 'park' or d.mode == 'wait') then
      w.x, w.y, w.t, w.told = c.x, c.y, 0, nil
    else w.t = w.t + 0.5 end
    w.last = NOW
    if w.t >= 20 and not w.told then
      local j = junctionNear(c.x, c.y, c.z, 45)
      local red = lights and d and d.atLight
      w.told = {key = c.key, x = c.x, y = c.y, real = c.real, junction = j ~= nil, mode = d and d.mode, at = NOW, t = w.t}
      stands[#stands + 1] = w.told
      if DEBUG then print(string.format('   stands %.0f s: %s at %.0f %.0f %s %s %s', NOW, tostring(c.key), c.x, c.y, c.real and 'real' or 'copy', d and d.mode or '?', j and 'junction' or ''))
        local k, n, met, loop = d, 0, {}, nil
        while k and k.whom and k.whom ~= k and n < 60 do
          if met[k] then loop = k break end
          met[k], k, n = true, k.whom, n + 1
        end
        local function show(k) return string.format('%s#%s%s e%.0f/%.0f lat %.1f>%.1f v%.1f a%.1f vf%.1f %s stood %.0f', k.kind == 'me' and 'PLAYER' or k.mode or k.kind, tostring(k.key or k.id), k.real and 'R' or '', k.s or 0, k.e and k.e.len or 0, k.lat or 0, k.latWant or 0, k.v or 0, k.a or 0, k.vf or 0, tostring(k.why) .. '/' .. tostring(k.no), stood[k.key] and stood[k.key].t or 0) end
        local q = d
        for _ = 1, 60 do
          if not q or not q.whom then break end
          if q.whom.kind == 'me' or q.whom.mode == 'wreck' then NOS = NOS or {} local w = tostring(q.why) .. '/' .. tostring(q.no) NOS[w] = (NOS[w] or 0) + 1 break end
          q = q.whom
        end
        print('        ' .. n .. ' ahead, ' .. (loop and 'LOOP ' or 'root ') .. show(k or d) .. (loop and ' <-> ' .. show(k.whom) or ''))
        local w = k or d
        if loop then w = {why = 'loop ' .. tostring(k.why) .. '/' .. tostring(k.whom.why)} end
        local r = (w.kind == 'me' and 'PLAYER' or (w.mode or w.kind or '') .. (w.real and 'R ' or ' ') .. tostring(w.why))
        ROOTS = ROOTS or {} ROOTS[r] = (ROOTS[r] or 0) + 1
        if DEBUG == 2 then
          for _, o in ipairs(mind.drivers) do if (o.x - c.x) ^ 2 + (o.y - c.y) ^ 2 < 400 then
            print(string.format('            #%s%s %s at %.1f %.1f dir %.2f %.2f lane %d lat %.1f>%.1f s %.1f/%.1f v %.1f a %.1f round %s side %s back %s why %s hold %s len %.1f off %.1f to %s', tostring(o.key), o.real and 'R' or '', o.mode, o.x, o.y, o.hx, o.hy, o.lane, o.lat, o.latWant, o.s, o.e.len, o.v, o.a,
              tostring(o.round and o.round - o.odo), tostring(o.side), tostring(o.backing), tostring(o.why), tostring(o.hold ~= nil), o.length, o.offLat or 0, tostring(o.whom and (o.whom.key or o.whom.kind))))
          end end
          for _, t in ipairs(S.things or {}) do print('            thing', t.kind, t.x, t.y) end
        end
      end
    end
    if w.told then w.told.t = w.t w.told.real = w.told.real or c.real end
  end
end
-- two cars in one place, real or copy. Counted once per pair and 10 s: same = both go the same way, facing = head to head, across
local clashes, clashAt = {same = 0, facing = 0, across = 0, all = 0, junction = 0}, {}
local BA, BB = {}, {}
local function inside()
  local D = mind.drivers
  for i = 1, #D do
    local a = D[i]
    if a.x and not a.unseen then
      for k = i + 1, #D do
        local b = D[k]
        if b.x and not b.unseen and abs(a.x - b.x) < 6 and abs(a.y - b.y) < 6 and abs(a.z - b.z) < 2.5 then
          BA.x, BA.y, BA.dx, BA.dy, BA.v, BA.length, BA.width = a.x, a.y, a.hx, a.hy, 0, (a.wreckLong or a.length) - 0.5, (a.wreckWide or a.width) - 0.4
          BB.x, BB.y, BB.dx, BB.dy, BB.v, BB.length, BB.width = b.x, b.y, b.hx, b.hy, 0, (b.wreckLong or b.length) - 0.5, (b.wreckWide or b.width) - 0.4
          if crowds.touch(BA, BB, 0, 0) then
            local key = min(a.key, b.key) .. ':' .. max(a.key, b.key)
            if NOW - (clashAt[key] or -99) > 10 then
              local along = a.hx * b.hx + a.hy * b.hy
              local how = along > 0.7 and 'same' or along < -0.7 and 'facing' or 'across'
              clashes[how], clashes.all = clashes[how] + 1, clashes.all + 1
              if junctionNear(a.x, a.y, a.z, 30) then clashes.junction = clashes.junction + 1 end
              if os.getenv('CLASH') then
                print(string.format('   clash %.1f s %s at %.0f %.0f', NOW, how, a.x, a.y))
                for _, k in ipairs({a, b}) do print(string.format('        #%s%s %s %s e%.0f/%.0f r%.1f two %s lat %.1f>%.1f side %s round %s v%.1f a%.1f %s/%s to %s hold %s arc %s odo %.0f len %.1f lost %s goes %s swing %s back %s h %.2f %.2f', tostring(k.key), k.real and 'R' or '', k.role, k.mode, k.s, k.e.len, R.half(k.e, k.s), tostring(k.e.two), k.lat, k.latWant, tostring(k.side), tostring(k.round and k.round - k.odo), k.v, k.a, tostring(k.why), tostring(k.no), tostring(k.whom and (k.whom.key or k.whom.kind)), tostring(k.hold ~= nil), tostring(k.arc and (k.arc.px and 'round' or k.arc.on and 'on' or 'soon')), k.odo, k.length, tostring(k.lost), tostring(k.goes and k.goes > mind.time), tostring(k.swing), tostring(k.backing ~= nil), k.hx, k.hy)) end
              end
            end
            clashAt[key] = NOW
          end
        end
      end
    end
  end
end
local function sums()
  local n, nj, sec, long, reals, wreck = 0, 0, 0, 0, 0, 0
  for _, s in ipairs(stands) do
    if s.mode == 'wreck' then wreck = wreck + 1 else
      n = n + 1 if s.junction then nj = nj + 1 end sec = sec + s.t long = max(long, s.t) if s.real then reals = reals + 1 end
    end
  end
  return n, nj, sec, long, reals, wreck
end
local function pile() -- the most cars that stand for more than 20 s within 35 m of each other
  local best = 0
  for _, a in pairs(stood) do if a.t >= 20 and NOW - a.last < 0.7 then
    local n = 0
    for _, b in pairs(stood) do if b.t >= 20 and NOW - b.last < 0.7 and (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 < 35 * 35 then n = n + 1 end end
    best = max(best, n)
  end end
  return best
end

if PART == 'all' or PART == 'drive' then
  print('Everyday traffic on the real roads, ' .. MINUTES .. ' min, seed ' .. SEED)
  if os.getenv('DEBUG') then DEBUG = tonumber(os.getenv('DEBUG')) end
  begins({at = {junctions[1 + SEED % #junctions].x, junctions[1 + SEED % #junctions].y}})
  local n0 = junctions[1 + SEED * 7 % #junctions]
  setPlayer(n0.out[1], n0.out[1].len / 2)
  local t0, worst, moving, all, realMoving, realAll = NOW, 0, 0, 0, 0, 0
  local tick2 = 0
  local met, metAt, gapMost = 0, NOW, 0 -- how often a racer comes near him, and the longest time without one. NOWATCH=1: by chance alone
  if os.getenv('HOUSES') then -- two thirds of all places further than 150 m are hidden behind one
    castRayStatic = function(a, d, l) local x, y = a.x + d.x * l, a.y + d.y * l if l > 150 and (floor(x / 40) * 7 + floor(y / 40) * 13) % 3 ~= 0 then return l * 0.5 end return l end
  end
  if os.getenv('NOWATCH') then traffic.watchRacers = nop end
  while NOW - t0 < MINUTES * 60 do
    local phase2 = (NOW - t0) % 100
    drivePlayer(phase2 > 60 and not os.getenv('SPEED') and 0 or tonumber(os.getenv('SPEED') or 22))
    tick2 = tick2 + 1
    if tick2 % 15 == 0 then
      measure() inside() worst = max(worst, pile())
      for _, c in ipairs(traffic.cars()) do if c.kind == 'racer' and (c.x - player.x) ^ 2 + (c.y - player.y) ^ 2 < 140 * 140 then if NOW - metAt > 15 then met = met + 1 end metAt = NOW end end
      gapMost = max(gapMost, NOW - metAt)
      waits, looksAt = (waits or 0) + NOW - metAt, (looksAt or 0) + 1
      if DEBUG and tick2 % 300 == 0 then
        local w, near, l = traffic.racing or {}, 1e9, ''
        for _, d in ipairs(mind.drivers) do if d.role == 'racer' then l = l .. string.format(' #%s %.0fm %s%s%s', tostring(d.key), sqrt((d.x - player.x) ^ 2 + (d.y - player.y) ^ 2), d.mode, d.goal and ' goal' or '', d.seek and ' seek' or '') .. string.format(' v%.0f %s', d.v, d.v < 1 and tostring(d.why) or '') end end
        print(string.format('   %4.0f s player %.0f,%.0f, next in %.0f s, sent %s |%s', NOW - t0, player.x, player.y, (w.next or 0) - mind.time, tostring(w.sent), l))
      end
      for _, c in ipairs(traffic.cars()) do all = all + 1 if c.speed > 1 then moving = moving + 1 end if c.real then realAll = realAll + 1 if c.speed > 1 then realMoving = realMoving + 1 end end end
    end
  end
  local n, nj, sec, long, reals, wreck = sums()
  print(string.format('  RACERS seed %d: met %d times in %d min, longest without one %.0f s, the last one %.1f s ago', SEED, met, MINUTES, gapMost, waits / looksAt))
  print(string.format('  RESULT seed %d: %d stood > 20 s (%d at junctions, %d real), %.0f s together, longest %.0f s, biggest jam %d, wrecks %d | %d touches (+%d player) | reverse %.1f s, %.1f m, longest %.1f m, up to %.1f m/s | %.0f %% moving, real %.0f %% | %d around, %.2f ms, player jumped %d x | in one place %d (same way %d, facing %d, across %d; %d at junctions)',
    SEED, n, nj, reals, sec, long, worst, wreck, crashes, crashesMe or 0, revs.s, revs.m, revs.far or 0, revs.most, moving / all * 100, realMoving / max(1, realAll) * 100, #mind.drivers, spent / frames * 1000, P.jumps or 0, clashes.all, clashes.same, clashes.facing, clashes.across, clashes.junction))
  if NOS then for k, v in pairs(NOS) do print('   first behind it ' .. v .. ' x ' .. k) end end
  if ROOTS then for k, v in pairs(ROOTS) do print('   root ' .. v .. ' x ' .. k) end end
  for i = 1, #LOG do if i <= 14 or DEBUG and (LOG[i]:find('Stuck:') or LOG[i]:find('racer #')) then print('   log ' .. LOG[i]:sub(1, 230)) end end
  noTrouble()
  traffic.stop()
end

-- After a chase: 90 s at 180 km/h with the police behind and a slow computer, then the player stands. How long until the streets are full again, and does
-- anybody appear or vanish where he can see it? With houses: two thirds of all places further than 150 m are hidden behind one
if PART == 'after' then
  local pace = lib('pace')
  DEBUG = os.getenv('DEBUG')
  local houses = os.getenv('HOUSES') ~= '0'
  SAME = 10 -- m: the map has about 40 joints where the road goes on up to 8 m further, and a car with it
  castRayStatic = function(a, d, l)
    local x, y = a.x + d.x * l, a.y + d.y * l
    if houses and l > 150 and (floor(x / 40) * 7 + floor(y / 40) * 13) % 3 ~= 0 then return l * 0.5 end
    return l
  end
  local mine = traffic.hidden and up(traffic.hidden, 'S') -- a copy behind a house is not drawn: that is not one that comes or goes
  if mine and mine.cover then mine.cover.step = nop end
  if DEBUG then print('  cover off', mine and mine.cover ~= nil) end
  begins({at = {junctions[1 + SEED % #junctions].x, junctions[1 + SEED % #junctions].y}})
  local n0 = junctions[1 + SEED * 7 % #junctions]
  setPlayer(n0.out[1], n0.out[1].len / 2)
  local function near(r) r = r or 700 local n = 0 for _, c in ipairs(traffic.cars()) do if (c.x - player.x) ^ 2 + (c.y - player.y) ^ 2 < r * r then n = n + 1 end end return n end
  local function secs(t) for _ = 1, t / STEP do tick(0, {player.fx, player.fy}) end end
  secs(20)
  local calm = near()
  S.chase, S.share = true, pace.TRAFFIC[3]
  local t0, sum, k = NOW, 0, 0
  while NOW - t0 < 90 do -- its speed is given, whatever is in the way
    P.v, P.s = 50, P.s + 50 * STEP
    while P.s > P.e.len do
      P.s, P.prev, P.e = P.s - P.e.len, P.e, table.remove(P.plan, 1)
      P.plan[#P.plan + 1] = R.onward(P.plan[#P.plan] or P.e, math.random)
    end
    local x, y, z, hx, hy = R.pose(P.prev, P.e, P.plan[1], P.s, 30)
    player.x, player.y, player.z, S.me.z = x - hx * P.v * STEP, y - hy * P.v * STEP, z + 0.4, z + 0.4
    tick(P.v, {hx, hy})
    sum, k = sum + near(), k + 1
  end
  S.chase = false
  local line, at = {}, NOW
  traffic.seenCame = nil
  watching = {came = 1e9, went = 1e9}
  local open = {came = 1e9}
  local step3 = 3
  for i = 0, 11 do
    line[#line + 1] = near() .. '/' .. near(400)
    if DEBUG then local f = 0 for _, d in ipairs(crowd.far) do if not d.away and (d.x - player.x) ^ 2 + (d.y - player.y) ^ 2 < 1500 ^ 2 then f = f + 1 end end print(string.format('  want %.0f of %d, share %.2f, filled %s, tried %s, %d near in the ring', crowd:thick(S) * crowd.nearMetres, #mind.drivers, S.share, tostring(crowd.filled), tostring(crowd.tried), f)) end
    for _ = 1, 5 do secs(1) if step3 > 0 and NOW - at > pace.BACK * (4 - step3) then step3 = step3 - 1 S.share = pace.TRAFFIC[step3] end end
  end
  print(string.format('  RESULT seed %d: %d within 700 m before, %.0f in the chase, then every 5 s (within 700/400 m): %s | nearest that came %.0f m (%s), went %.0f m | %.2f ms', SEED, calm, sum / k, table.concat(line, ' '), watching.came, tostring(watching.cameHow), watching.went, spent / frames * 1000))
  check(watching.came >= crowds.HIDDEN and watching.went >= 150, 'nobody comes nearer than 330 m or goes nearer than 150 m, and nearer than 700 m only behind a house')
  noTrouble()
  traffic.stop()
end

-- Bends with something solid beside them (24 Dec: a power pole at 770, -489 near the start, one car after the other drove into it).
-- The player stands there and looks on. How near does a real car come to the pole? They all steer honestly, so whoever cuts the corner is seen
if PART == 'corner' then
  local poles = {{770.2, -488.7, 0.2, 'power pole near the start', 775.4, -470}}
  for _, p in ipairs(poles) do
    begins({at = {p[5], p[6]}, cars = 14})
    local e, s = own:closest(p[5], p[6], 55, 0, -1, 12)
    setPlayer(e, s)
    player.x, player.y = player.x - 9, player.y -- beside the road
    local least, hits, passed, seen = 1e9, 0, 0, {}
    local t0 = NOW
    while NOW - t0 < MINUTES * 60 do
      tick(0, {player.fx, player.fy})
      for _, c in pairs(cars) do
        if c ~= player and c.active == 1 then
          local rx, ry = p[1] - c.x + c.fx * 0.4, p[2] - c.y + c.fy * 0.4
          local al, ac = abs(rx * c.fx + ry * c.fy) - (c.length or 4.4) / 2, abs(rx * c.fy - ry * c.fx) - (c.width or 1.8) / 2
          local air = (al > 0 and ac > 0 and sqrt(al * al + ac * ac) or max(al, ac)) - p[3]
          if air < 6 then
            local k = seen[c.id] or {at = -99, least = 9}
            if NOW - k.at > 5 then passed = passed + 1 k.least = 9 end
            if air < 0.05 and k.least >= 0.05 then hits = hits + 1 end
            k.at, k.least, seen[c.id] = NOW, min(k.least, air), k
            least = min(least, air)
          end
        end
      end
    end
    check(passed > 5 and hits == 0 and least > 0.35, string.format('%s: %d real cars came past it, %d drove into it, the nearest left %.2f m of air', p[4], passed, hits, least))
    noTrouble()
    traffic.stop()
  end
end

-- The end of a chase beside a junction (26 Dec: a patrol stood at the exit with an empty lane in front of it, everybody behind it for a minute). The places are from the recording
if PART == 'arrest' then
  DEBUG = tonumber(os.getenv('DEBUG') or '') or os.getenv('DEBUG')
  local n0 = junctionNear(-607, -180, 26, 14)
  begins({at = {-607, -180}, cars = 16})
  setPlayer(n0.out[1], 5)
  player.x, player.y, player.z, player.fx, player.fy, player.v = -616.4, -176.2, 26.9, -0.518, -0.855, 0
  S.me.z = 26.9
  local function secs(t) for _ = 1, t / STEP do tick(0, {player.fx, player.fy}) if floor(NOW * 2) ~= floor((NOW - STEP) * 2) then measure() end end end
  secs(5)
  local mine = {}
  for i, c in ipairs({{-612.7, -183.9, -145, 'patrol'}, {-607.1, -178.1, -128, 'civil'}, {-600.8, -172.1, 111, 'patrol'}, {-596, -171.9, -99, 'patrol'}, {-614.8, -192.1, 51, 'civil'}, {-603.2, -159.9, -168, 'patrol'}}) do
    local a = math.rad(c[3])
    for _, o in pairs(cars) do if o ~= player and o.active == 1 and not o.scene and (o.x - c[1]) ^ 2 + (o.y - c[2]) ^ 2 < 49 then o.x, o.y, o.z = o.x + 3000, o.y, -50 end end
    local v = newCar(c[1], c[2], math.sin(a), math.cos(a), 'police')
    v.scene = true
    v.z, v.v, v.w, v.gear, v.gas, v.turn, v.spin, v.shift, v.lookZ = 26.6, 0, 0, 1, 0, 0, 0, 0.3, 0
    map.objects[v.id] = map.objects[v.id] or {pos = vec3(v.x, v.y, v.z), vel = vec3(), dirVec = vec3(v.fx, v.fy, 0), dirVecUp = vec3(0, 0, 1), damage = 0}
    if i == 1 and os.getenv('DEAD') then v.broken = true end -- its engine does not start any more
    mine[i] = {car = v, key = traffic.giveBack(v.id, c[4], {car = 'police', length = 4.9, width = 1.95}), x = v.x, y = v.y}
  end
  for k = 1, tonumber(os.getenv('FOR') or 18) do
    secs(5)
    if os.getenv('WHY') then local d = crowd.all[mine[2].key] if d then print(string.format('   why %.0f s: no %s, stuck %s, stood %s, line %s, hold %s, gap to it %.1f, e %.0f/%.0f lat %.1f, half %.1f, me %s', k * 5, tostring(d.no), d.stuck and string.format('%.0f', mind.time - d.stuck) or '-', d.stood and string.format('%.0f', mind.time - d.stood) or '-', tostring(d.stop), tostring(d.hold ~= nil), sqrt((mine[1].car.x - mine[2].car.x) ^ 2 + (mine[1].car.y - mine[2].car.y) ^ 2) - 4.9, d.s, d.e.len, d.lat, R.half(d.e, d.s), tostring(d.goes and d.goes - mind.time))) end end
    for i, m in ipairs(mine) do
      local d = crowd.all[m.key]
      if k <= 3 or k % 3 == 0 then print(string.format('  %3.0f s  #%s car %d: went %.0f m, now %.1f %.1f, %.0f km/h %s, because of %s', k * 5, tostring(m.key), i, sqrt((m.car.x - m.x) ^ 2 + (m.car.y - m.y) ^ 2), m.car.x, m.car.y, m.car.v * 3.6,
        d and tostring(d.mode) .. ' ' .. tostring(d.why) .. (d.no and '/' .. tostring(d.no) or '') or 'gone', d and d.whom and tostring(d.whom.key or d.whom.kind) or '-')) end
    end
  end
  local left = 0
  for _, m in ipairs(mine) do if (m.car.x - m.x) ^ 2 + (m.car.y - m.y) ^ 2 > 400 then left = left + 1 end end
  local all = os.getenv('DEAD') and #mine - 1 or #mine -- one that is really broken down only rolls to the side
  check(left >= all, left .. ' of ' .. #mine .. ' cars left the junction in time')
  noTrouble()
  traffic.stop()
end
