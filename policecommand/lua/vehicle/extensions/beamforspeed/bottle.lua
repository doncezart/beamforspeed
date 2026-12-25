-- The nitrous itself: the game's own device (vehicle/powertrain/nitrousOxideInjection.lua), in every car with a combustion engine.
-- A car with a kit keeps its device and its bottle. A car without one gets the same device and a bottle while the mode runs.
-- We only say when it is on, keep the bottle as full as the bar on the display, and hold the extra torque in bounds.
-- An electric car has nothing to burn: its motors get more torque.

local M = {}

local shove = require('extensions/beamforspeed/shove')

local min, max, abs = math.min, math.max, math.abs

local BOTTLE = 'beamforspeedBottle'
local KICK, KICKS, RESTED = 0.35, 0.35, 2.5 -- so much more at the start, s until it has settled, s without nitrous until it kicks again as hard
local PAUSE = 0.6                        -- s: a gear change, a bump or a word of the traction control does not end it, it only holds its breath
local LEAST_GRIP = 0.4                   -- share that is left when the wheels keep spinning: the push waits for the grip, before the car's own electronics cut the engine
local CALM = 0.4                         -- s after the nitrous until the engine has its old limit of torque again

local shots = {}                         -- one per combustion engine, see fit()
local motors = {}                        -- electric motors with more torque right now: {engine, factor}
local kick, fresh = 1, 0                 -- see KICK: right now, and how hard this one began
local amount, since = 0, 9               -- how much of it the engine gets, s since it was on
local lit, gap, grip = false, 0, 1       -- it burns, s in which nothing came although it was asked for, see LEAST_GRIP

local function engines()
  local ok, list = pcall(powertrain.getDevicesByCategory, 'engine')
  return ok and list or {}
end

local function kitOf(e) -- what the car's own kit says, nil without one
  local own = v.data[e.name or '']
  local kit = own and own.nitrousOxideInjection and v.data[own.nitrousOxideInjection]
  return e.nitrousOxideInjection and e.nitrousOxideInjection.isExisting and type(kit) == 'table' and kit or nil
end

local function register(s) -- the game only takes a bottle with something in it
  s.device.reset()
  for _, b in ipairs(s.bottles) do
    b.storedEnergy, b.remainingRatio = b.energyCapacity, 1
    s.device.registerStorage(b.name)
  end
  s.lost = false
end

local function hold(s) -- the game's code does its work, and then we keep the result in bounds
  local e, game = s.engine, s.device.updateGFX
  s.device.updateGFX = function(dt)
    local before, burn = e.nitrousOxideTorque or 0, e.invBurnEfficiencyCoef
    game(dt)
    local extra = (e.nitrousOxideTorque or 0) - before
    if extra <= 0 then return end
    local limit = min(e.revLimiterAV or 1e9, e.tempRevLimiterAV or 1e9, e.maxAV or 1e9)
    e.nitrousOxideTorque = before + min(extra * kick, s.cap) * amount * shove.revs(e.outputAV1 or 0, limit)
    e.invBurnEfficiencyCoef = burn -- how fast the fuel goes is our own business
  end
end

local function fit(e)
  local kit = kitOf(e)
  local power = shove.shot((e.maxPower or 0) * 735.5) -- the game counts in PS
  local s = {engine = e, before = e.nitrousOxideInjection, kit = kit, cap = max(60, (e.maxTorque or 200) * shove.TORQUE), rating = e.maxTorqueRating, bottles = {}}
  local data = {}
  for k, value in pairs(kit or {}) do data[k] = value end
  data.addedPower = max(power, tonumber(data.addedPower) or 0)
  data.cutInRPM = data.cutInRPM or 2500
  s.over, s.arm = data.electricsOverrideName or 'nitrousOxideOverride', data.electricsArmName or 'nitrousOxideArm'
  local all = energyStorage.getStorages()
  if kit then
    s.device = e.nitrousOxideInjection
    for _, name in pairs(type(e.energyStorage) == 'table' and e.energyStorage or {e.energyStorage}) do
      local b = all[name]
      if b and b.type == 'n2oTank' then s.bottles[#s.bottles + 1] = b end
    end
    s.levels = {}
    for i, b in ipairs(s.bottles) do s.levels[i] = b.storedEnergy end
  else
    s.device = rerequire('powertrain/nitrousOxideInjection') -- a fresh one for this engine alone
    s.device.isExisting = false -- the torque curves the game shows stay those of the engine
  end
  if not s.bottles[1] then
    local b = all[BOTTLE] or require('energyStorage/n2oTank').new({name = BOTTLE, type = 'n2oTank', capacity = 4.54, startingCapacity = 4.54})
    all[BOTTLE], s.bottles[1], s.own = b, b, true
  end
  s.device.init(e, data)
  hold(s)
  register(s)
  if s.device.initSounds and not kit then s.device.initSounds(data) end
  e.nitrousOxideInjection = s.device
  s.data = data
  return s
end

local function loosen(s) -- the engine as it was
  local e = s.engine
  e.maxTorqueRating = s.rating
  electrics.values[s.over], electrics.values[s.arm] = 0, 0
  if s.kit then
    s.device.init(e, s.kit)
    register(s)
    for i, b in ipairs(s.bottles) do if s.levels[i] then b.storedEnergy, b.remainingRatio = s.levels[i], s.levels[i] / b.energyCapacity end end
  else e.nitrousOxideInjection = s.before end
  if s.own then energyStorage.getStorages()[BOTTLE] = nil end
  electrics.values.nitrousOxideActive = false
end

function M.fit()
  if shots[1] or motors[1] then return end
  for _, e in ipairs(engines()) do
    if e.type == 'combustionEngine' then
      local ok, s = pcall(fit, e)
      if ok then shots[#shots + 1] = s else log('E', 'beamforspeed_car', 'No nitrous for this engine: ' .. tostring(s)) end
    end
  end
end

local function calm() -- electric motors: as before
  for i = #motors, 1, -1 do
    local m = motors[i]
    m.engine.outputTorqueState = (m.engine.outputTorqueState or 1) / m.factor
    motors[i] = nil
  end
end

function M.loosen()
  calm()
  for i = #shots, 1, -1 do pcall(loosen, shots[i]) shots[i] = nil end
  amount, since, lit, gap, grip = 0, 9, false, 0, 1
end

-- The game has set the car back to new: the engine and its device forgot everything we told them, and that is right for the motors.
-- The bottles are registered again one frame later, when the game is done
function M.wasReset()
  for i = #motors, 1, -1 do motors[i] = nil end
  for _, s in ipairs(shots) do s.lost, s.engine.maxTorqueRating = true, s.rating end
  amount, since, lit, gap, grip = 0, 9, false, 0, 1
end

local function runs(e) return not e.isBroken and not e.isDisabled and not e.isStalled and (e.ignitionCoef or 1) > 0 and (e.outputAV1 or 0) > (e.idleAV or 60) * 0.5 end

local function yes(value) return value == true or type(value) == 'number' and value > 0 end

-- every frame. share: 0 to 1 what this moment allows. left: how full the bar is. held: the driver still asks for it.
-- Returns how much really comes, 0 to 1. Short gaps are bridged: it goes on burning, only the push rests
function M.update(dt, share, left, held)
  local val = electrics.values
  if (val.brake or 0) > 0.3 or (val.clutch or 0) > 0.5 or (val.gearIndex or 1) < 1 then share = 0 end
  if yes(val.tcsActive) or yes(val.escActive) then grip = max(LEAST_GRIP, grip - dt * 2.5) else grip = min(1, grip + dt * 0.7) end
  if share > 0 then gap = 0 else gap = gap + dt end
  if share > 0 and not lit then
    fresh = KICK * min(1, since / RESTED) -- tapping the key gives nothing extra
    lit = true
  elseif not held or gap > PAUSE then lit, amount = false, 0 end
  fresh = fresh * math.exp(-dt / KICKS)
  kick = 1 + fresh * grip
  local want = share * grip * (val.isShifting and 0.3 or 1) -- while it changes gear the engine turns free
  if share <= 0 then amount = 0 -- the clutch is open or the wheels are in the air
  elseif amount < want then amount = min(want, amount + dt / 0.1)
  else amount = max(want, amount - dt / 0.15) end
  local comes = 0
  for _, s in ipairs(shots) do
    local e = s.engine
    if s.lost then register(s) end
    local on = amount > 0 and runs(e)
    val[s.over], val[s.arm] = on and 1 or 0, 0 -- the switch of a kit does nothing here, the bar decides
    for _, b in ipairs(s.bottles) do
      b.storedEnergy = b.energyCapacity * (on and max(0.02, left) or left)
      b.remainingRatio = b.storedEnergy / b.energyCapacity
    end
    if on then comes = amount * kick -- above 1 while it kicks: the view and the flames follow
    elseif lit and runs(e) then comes = 0.05 end -- it holds its breath
  end
  since = comes > 0 and 0 or since + dt
  for _, s in ipairs(shots) do -- else the game breaks the engine for being too strong
    if (s.rating or 0) > 0 then s.engine.maxTorqueRating = since < CALM and s.rating + s.cap * 1.2 or s.rating end
  end
  if not shots[1] then
    if share > 0 and not motors[1] then
      for _, e in ipairs(engines()) do
        if e.type == 'electricMotor' and not e.isBroken and (e.outputTorqueState or 0) > 0 then
          e.outputTorqueState = e.outputTorqueState * (1 + shove.ELECTRIC)
          motors[#motors + 1] = {engine = e, factor = 1 + shove.ELECTRIC}
        end
      end
    elseif share <= 0 and motors[1] then calm() end
    comes = motors[1] and share or lit and motors[1] and 0.05 or 0
  end
  return comes
end

function M.count() return #shots end

return M
