-- Runs inside the car of somebody who tries to get away (the bank truck, the cash van) and of the guard behind it, for as long as that lasts.
-- Where to and how fast comes from the game side (lib/eventgetaway.lua), the pedals and the wheel are worked by policecommand/driver.lua, the
-- same one the police have: it turns round, backs out and gets free by itself. This starts it, gives the car the engine for it, lets it get
-- weaker, stops it for good, and tells the game side what is broken.

local M = {}

local pursuit = require('extensions/policecommand/pursuit')

local REPORT, QUIET = 0.25, 2     -- s between two reports, and without a word from the game side until nobody drives any more
local HORN = 1.2                  -- s

local on, reportIn, silent, horn = false, 0, 0, 0
local dead                        -- s since the engine gave up
local set

local function driver(name, ...)
  local d = rawget(_G, 'policecommand_driver')
  if d and d[name] then d[name](...) end
end

local function pedals(throttle, brake, hand)
  input.event('throttle', throttle, FILTER_DIRECT)
  input.event('brake', brake, FILTER_DIRECT)
  input.event('parkingbrake', hand, FILTER_DIRECT)
end

-- By hand and in neutral. In the arcade gearbox a held brake pedal turns into full throttle in reverse as soon as the car stands
local function neutral()
  local main = controller.mainController
  if not main then return end
  if main.setGearboxMode then main.setGearboxMode('realistic') end
  if main.shiftToGearIndex then pcall(main.shiftToGearIndex, 0) end
end

-- want: hp per tonne, most: what its engine is multiplied with at most, press: g of extra weight on the wheels at speed, boost: m/s2
function M.start(want, most, press, boost, beacon)
  extensions.load('policecommand_driver')
  if not on then driver('join', beacon or 0) end
  on, dead, reportIn, silent = true, nil, 0, 0
  M.tune(want, most, press, boost)
end

-- also on the way: a truck that has taken a lot loses its pull
function M.tune(want, most, press, boost)
  if set and set[1] == want and set[4] == boost then return end
  set = {want, most, press, boost}
  driver('tune', want or 0, most or 1, press or 0, boost or 0)
end

function M.word() silent = 0 end -- still on the run

function M.honk() horn = HORN electrics.horn(true) end

-- the engine gives up: it rolls out, and nobody can change that any more
function M.die()
  if dead then return end
  driver('off')
  on, dead = true, 0
  neutral()
  pedals(0, 0, 0)
  electrics.set_warn_signal(true)
end

-- nobody drives any more. The brakes are left as they are: whoever stops it says how
function M.stop()
  if not on then return end
  on = false
  if horn > 0 then horn = 0 electrics.horn(false) end
  if not dead then driver('off') end
  driver('tune', 0, 1, 0, 0) -- the engine it came with
  dead, set = nil, nil
end

function M.updateGFX(dt)
  if not on or dt <= 0 then return end
  if horn > 0 then horn = horn - dt if horn <= 0 then electrics.horn(false) end end
  if dead then
    dead = dead + dt
    pedals(0, math.min(0.6, dead * 0.25), dead > 6 and 1 or 0) -- a last bit of road, and then it stands
  end
  silent = silent + dt
  if silent > QUIET then
    local rolling = not dead
    M.stop()
    if rolling then neutral() pedals(0, 0.6, 0) end
    return
  end
  reportIn = reportIn - dt
  if reportIn <= 0 then
    reportIn = REPORT
    local broken = 0
    for _, wheel in pairs(wheels.wheels) do if wheel.isBroken then broken = broken + 1 elseif wheel.isTireDeflated then broken = broken + 0.5 end end
    local engine = powertrain.getDevice('mainEngine')
    if engine and (engine.isBroken or engine.isDisabled) then broken = broken + 10 end
    obj:queueGameEngineLua(string.format('if beamforspeed_events then beamforspeed_events.onGetaway(%d,%.2f,%.1f) end', objectId, math.max(0.25, obj:getStaticFrictionCoef()), broken))
  end
end

M.onReset = function() on, dead, set, horn = false, nil, nil, 0 end

return M
