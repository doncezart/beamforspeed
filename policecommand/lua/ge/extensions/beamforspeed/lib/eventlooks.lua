-- How a car on the scene gets its look: the text that is sent to the car itself (queueLuaCommand). Only text is made here, no game calls.
-- What the light cars of simple_traffic can do, looked up in the game: hazard lights, horn, every hood (break group "hoodlatch" in all of
-- them), flat tyres. Not: the "_parked" ones have no real tyres. No light bar. No doors, and no trunk that opens.

local M = {}

-- true or false, never 0: in Lua 0 counts as "yes", and electrics.lua would switch them on
function M.hazards(on) return 'electrics.set_warn_signal(' .. (on and 'true' or 'false') .. ')' end

-- 0 off, 1 lights, 2 lights and siren. Does nothing on a car without a light bar
function M.beacon(mode) return 'electrics.set_lightbar_signal(' .. (mode or 1) .. ')' end

-- Opens the hood and holds it up. The full cars have a latch and a catch that can be let go, the light ones a group of beams that has to be broken.
-- The push up is more than the hood weighs (18 kg), so it stands straight up, for ten minutes.
function M.hood()
  return [[if not bfsHood then bfsHood = true
    for _, name in ipairs({'hoodLatchCoupler', 'hoodCatchCoupler', 'hoodLatchCouplerL', 'hoodLatchCouplerR'}) do
      local c = controller.getController(name)
      if c and c.detachGroup then c.detachGroup() end
    end
    beamstate.breakBreakGroup('hoodlatch')
    local front, list = math.huge, {}
    for _, n in pairs(v.data.nodes) do
      local g = n.group
      local isHood = g == 'hood'
      if type(g) == 'table' then for _, name in pairs(g) do isHood = isHood or name == 'hood' end end
      if isHood and n.pos then list[#list + 1] = n front = math.min(front, n.pos.y) end
    end
    local first = {}
    for _, n in ipairs(list) do if n.pos.y < front + 0.12 then first[#first + 1] = n end end
    for _, n in ipairs(first) do obj:applyForceVectorTime(n.cid, vec3(0, 0, 260 / #first), 600) end
  end]]
end

-- wheel: 'FL', 'FR', 'RL' or 'RR'
function M.flat(wheel)
  return string.format("local w = wheels.wheelIDs['%s'] if w and wheels.wheels[w] and not wheels.wheels[w].isTireDeflated then beamstate.deflateTire(w) end", wheel or 'FL')
end

-- The way a driver stops for good. NEVER the brake pedal alone: in the arcade gearbox a held brake pedal is full throttle in reverse as soon as
-- the car stands (automaticGearbox.lua of the game: input brake > 0.1, throttle 0, wheels still: gear R, brake and throttle swap). That was the
-- drunk driver who had stopped and then rammed backwards. By hand the brake is a brake, and neutral stays neutral whatever happens to the car.
local NEUTRAL = "local m = controller.mainController if m and m.setGearboxMode then m.setGearboxMode('realistic') if m.shiftToGearIndex then pcall(m.shiftToGearIndex, 0) end end "
local OFF = "ai.setMode('disabled') if beamforspeed_getaway then beamforspeed_getaway.stop() end if beamforspeed_helm then beamforspeed_helm.stop() end "

-- stands where it is
function M.stand() return "ai.setMode('disabled') input.event('throttle', 0, FILTER_DIRECT) input.event('brake', 0, FILTER_DIRECT) input.event('parkingbrake', 1, FILTER_DIRECT)" end

-- comes to a stop as quickly as it can
-- and stays there: neutral, brakes and handbrake
function M.halt() return OFF .. NEUTRAL .. "input.event('throttle', 0, FILTER_DIRECT) input.event('brake', 1, FILTER_DIRECT) input.event('parkingbrake', 1, FILTER_DIRECT)" end

-- before a car that was stopped or pushed goes back into the traffic: the next driver needs the gearbox that shifts by itself, and no brakes
function M.wake()
  return OFF .. "local m = controller.mainController if m and m.setGearboxMode then m.setGearboxMode('arcade') end input.event('throttle', 0, FILTER_DIRECT) input.event('brake', 0, FILTER_DIRECT) input.event('parkingbrake', 0, FILTER_DIRECT)"
end

-- rolls when somebody pushes it: no brake, no gear. shiftToGearIndex(0) is neutral in every kind of gearbox. (In the arcade gearbox a car
-- without throttle brakes by itself, so that one is off here as well.)
function M.loose()
  return OFF .. NEUTRAL .. "input.event('throttle', 0, FILTER_DIRECT) input.event('brake', 0, FILTER_DIRECT) input.event('parkingbrake', 0, FILTER_DIRECT)"
end

-- the same, with somebody at the wheel who steers it out of the way: `right` m to the right of the line through x, y along dx, dy (vehicle beamforspeed/helm.lua)
function M.helm(x, y, dx, dy, right)
  return M.loose() .. string.format(" extensions.load('beamforspeed_helm') beamforspeed_helm.start(%.2f,%.2f,%.4f,%.4f,%.2f)", x, y, dx, dy, right)
end

-- the two doors at the back of the bank truck (armored_doors_R.jbeam): first the lock, then the latch, which only pushes the door open without the lock
function M.bankDoors()
  return "for _, n in ipairs({'doorRRLockCoupler', 'doorRLLockCoupler', 'doorRRLatchCoupler', 'doorRLLatchCoupler'}) do local c = controller.getController(n) if c and c.detachGroup then c.detachGroup() end end"
end

-- everything a look asks for: {hazards, hood, flat = 'FL', beacon = true or 1 or 2}
function M.all(look)
  local t = {}
  if look.hazards then t[#t + 1] = M.hazards(true) end
  if look.hood then t[#t + 1] = M.hood() end
  if look.flat then t[#t + 1] = M.flat(look.flat) end
  if look.beacon then t[#t + 1] = M.beacon(look.beacon == true and 1 or look.beacon) end
  return table.concat(t, ' ')
end

return M
