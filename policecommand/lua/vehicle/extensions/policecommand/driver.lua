-- Runs inside each police car. Tactics (game side) say where to go; driverCore decides how.
-- pursuit.lua works the pedals on the way forward. While it manoeuvres, senses.lua does, with quick gear changes.

local M = {}

local core = require('extensions/policecommand/driverCore')
local senses = require('extensions/policecommand/senses')
local pursuit = require('extensions/policecommand/pursuit')

local min, max, abs = math.min, math.max, math.abs

local state, cmd, age = core.new(), nil, 0
local manual, reported, reportTimer, teleTimer = false, nil, 0, 0 -- manual: it manoeuvres, with D and R picked by hand
local ready = false -- the game's AI is off and the gearbox changes by itself
local setup -- horsepower per tonne, most, press, boost: see pursuit.setup
local pedals = senses.pedals

-- A hard hit is measured on this car itself: how much its speed changes within a tenth of a second, in g. A heavy truck that is hit by
-- a small car hardly notices, a small one is thrown aside. What that means for the crew is decided on the game side.
local SPAN, HARD = 0.1, 6
local jolts, joltAt, calm, worst, worstFor = {}, 0, 2, 0, 0
local function jolt(dt)
  local vx, vy = obj:getVelocityXYZ()
  joltAt = joltAt % 32 + 1
  local now = jolts[joltAt] or {}
  jolts[joltAt] = now
  now[1], now[2], now[3] = vx, vy, dt
  if calm > 0 then calm = calm - dt return end -- just put here: its speed was given to it
  local time, i = 0, joltAt
  repeat
    time = time + (jolts[i] and jolts[i][3] or 9)
    i = (i - 2) % 32 + 1
  until time >= SPAN or i == joltAt or not jolts[i]
  local old = jolts[i]
  if old and i ~= joltAt then
    local g = math.sqrt((vx - old[1]) ^ 2 + (vy - old[2]) ^ 2) / max(time, SPAN) / 9.81
    if g > worst then worst = g end
  end
  if worst > HARD then
    worstFor = worstFor + dt
    if worstFor > 0.15 then
      obj:queueGameEngineLua(string.format('if policecommand_boxTest and policecommand_boxTest.jolt then policecommand_boxTest.jolt(%d, %.1f) end', objectId, worst))
      worst, worstFor, calm = 0, 0, 0.5
    end
  else worst, worstFor = 0, 0 end
end
local function settle() jolts, joltAt, calm, worst, worstFor = {}, 0, 2, 0, 0 end

-- shift late, like somebody in a hurry (nil: as the game sees fit)
local function hurry(how)
  local main = controller.mainController
  if main and main.setAggressionOverride then main.setAggressionOverride(how) end
end

local function off()
  senses.launch()
  if manual then senses.handBack() end
  if cmd or manual then
    ai.setMode('disabled')
    pedals(0, 0, 0, 0)
  end
  cmd, manual, reported, ready = nil, false, nil, false
  state, jolts, joltAt = core.new(), {}, 0
end

-- out of the chase for good: stands still with the hazard lights on
local function disable()
  off()
  ai.setMode('disabled')
  pedals(0, 0, 0, 1)
  electrics.set_lightbar_signal(0)
  electrics.set_warn_signal(true)
end

-- The chase is over for this car and somebody else drives it from now on: everything as it was before
local function release()
  off()
  ai.setMode('disabled')
  pedals(0, 0, 0, 0)
  hurry(nil)
  if controller.mainController and controller.mainController.setGearboxMode then controller.mainController.setGearboxMode('arcade') end
  electrics.set_warn_signal(false)
  electrics.set_lightbar_signal(0)
  setup = nil
  pursuit.setup(0, 1, 0, 0)
end

-- a fresh start, also for a car that was disabled before
local function join(lightbar, speed)
  off()
  settle()
  hurry(1)
  pedals(0, 0, 0, 0)
  electrics.set_warn_signal(false)
  electrics.set_lightbar_signal(lightbar)
  if speed then thrusters.applyVelocity(obj:getDirectionVector() * speed, 0.25) end -- as the game does with traffic
end

-- a pursuit car: see pursuit.setup. Also in the middle of a chase, when the heat goes up
local function tuned(ratio, most, press, boost)
  setup = {ratio, most, press, boost}
  pursuit.setup(ratio, most, press, boost)
end

local function filled(list, n) return type(list) == 'table' and #list >= n and list or nil end

-- cars: the other cars to keep clear of. path: x, y of the next points of the way it should take. walls: lines it must never drive over
-- (spike strips). road: the road it is on. All four may be empty or missing. See driverCore for the numbers in them
-- start: 1 = it waits and has to be gone in a moment, engine up; 2 = go, now
local function drive(x, y, z, speed, push, cars, path, walls, road, start)
  cmd = cmd or {}
  cmd.x, cmd.y, cmd.z, cmd.speed, cmd.push = x, y, z or 0, speed or 0, push or false
  cmd.start = start or 0
  cmd.cars, cmd.path, cmd.walls, cmd.road = filled(cars, 6), filled(path, 2), filled(walls, 4), filled(road, 6)
  age = 0
end

local function updateGFX(dt)
  if not cmd or dt <= 0 then return end
  age = age + dt
  if age > 1 then return off() end -- the game side went quiet

  local ego = senses.update(dt)
  jolt(dt)
  ego.grip = pursuit.grip(ego.rawGrip or ego.grip, ego.speed)
  local action, a, b, c = core.step(state, ego, cmd, senses.ray, dt, senses.piece)
  if action == 'pedals' then
    if not manual then
      if not ready then ai.setMode('disabled') end
      senses.takeOver()
      manual, ready = true, true
    end
    senses.work(a, b, c, dt)
    pursuit.push(ego, nil, a, dt)
    -- backing out of a roadblock, and turning round: off it goes
    if cmd.speed < -1 and b < 0 and state.doing == 'backing up' then pursuit.kick(ego, cmd.speed, dt)
    elseif state.doing == 'turning around' and abs(b) > 0.7 and b * ego.speed > -0.5 then pursuit.kick(ego, b * 4.5, dt) end
  else
    if manual then
      manual = false
      senses.handBack()
    end
    if not ready then
      ai.setMode('disabled')
      if controller.mainController then controller.mainController.setGearboxMode('arcade') end
      ready = true
    end
    if not (cmd.start == 1 and c <= 0.25 and abs(ego.speed) < 0.6 and senses.rev(dt)) then
      senses.launch()
      ego.dodge = state.doing ~= 'driving' or abs(state.shift or 0) > 0.15
      ego.push = cmd.push == 2 -- a PIT: that takes engine, also while it turns in
      local steer, throttle, brake, hand = pursuit.follow(ego, a, b, c, dt)
      pedals(steer, throttle, brake, hand)
      pursuit.push(ego, c, steer, dt)
      if c <= 0.5 or c > ego.speed + 3 and abs(steer) < 0.25 then pursuit.kick(ego, c, dt) end
    end
    state.given = min(c, 99) -- the speed it really goes for, for the recording
  end

  teleTimer = teleTimer - dt
  if teleTimer <= 0 then -- what the window shows: pedals and what it is busy with
    teleTimer = 0.2
    local e, esc, turn = electrics.values, state.escape, state.turn
    obj:queueGameEngineLua(string.format(
      'if policecommand_boxTest then policecommand_boxTest.telemetry(%d,{throttle=%.2f,brake=%.2f,steer=%.2f,gear=%q,rpm=%.0f,speed=%.2f,near=%d,free=%s,stuck=%.2f,way=%d,wayTime=%.2f,episodes=%d,turnTime=%s,retrace=%s,detour=%s,moves=%d,noRoom=%s,held=%s,boosting=%s,power=%.2f,ground=%q,x=%.1f,y=%.1f,grip=%.2f,given=%.1f,turning=%.3f,asked=%.3f,able=%.2f,sideways=%.2f}) end',
      objectId, e.throttle or 0, e.brake or 0, e.steering_input or 0, tostring(e.gear or '?'), e.rpm or 0, ego.speed, max(0, state.last - state.first + 1),
      state.free and string.format('%.1f', state.free) or 'nil', state.stuck, esc and esc.way or 0, esc and esc.time or 0, state.episodes or 0,
      turn and string.format('%.2f', turn.time or 0) or 'nil', tostring(state.retrace ~= nil), tostring(state.detour ~= nil), turn and turn.moves or 0, tostring(state.noRoom ~= nil), tostring(state.held > 0), tostring(pursuit.state().boosting), pursuit.tune.power, senses.ground() or '', ego.x, ego.y, obj:getStaticFrictionCoef(), state.given or 0, pursuit.state().turning, pursuit.state().asked, pursuit.state().able, ego.side or 0))
  end

  reportTimer = reportTimer - dt
  local doing = state.doing
  if doing ~= reported or reportTimer <= 0 then
    reported, reportTimer = doing, 1
    local e, broken = electrics.values, 0
    for _, wheel in pairs(wheels.wheels) do if wheel.isBroken then broken = broken + 1 end end
    local engine = powertrain.getDevice('mainEngine')
    if engine and (engine.isBroken or engine.isDisabled) then broken = broken + 10 end
    obj:queueGameEngineLua(string.format('if policecommand_boxTest then policecommand_boxTest.unitDoing(%d, %q, %.2f, %q, %.2f, %.0f, %d, %d) end',
      objectId, doing, ego.grip, tostring(e.gear or '?'), ego.speed, e.rpm or 0, state.escape and state.escape.way or 0, broken))
  end
end

M.drive = drive
M.off = off
M.disable = disable
M.release = release
M.join = join
M.tune = tuned
M.updateGFX = updateGFX
M.onReset = function()
  senses.launch()
  settle()
  if manual then senses.handBack() end
  cmd, manual, reported, ready = nil, false, nil, false
  state = core.new()
  pursuit.reset()
  if setup then pursuit.setup(setup[1], setup[2], setup[3], setup[4]) end
end

return M
