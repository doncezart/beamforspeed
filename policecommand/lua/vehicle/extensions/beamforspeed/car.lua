-- The part of Beam for Speed that sits in the player's own car: when the nitrous comes, its flames and sound, the thirst of the
-- engine, filling the tank, and a short report to the game side a few times per second. The nitrous device is in bottle.lua, repairs are in mend.lua.
-- It is only loaded into cars the player drives in this mode. Everything ends by itself when the game side goes quiet.

local M = {}

local shove = require('extensions/beamforspeed/shove')
local bottle = require('extensions/beamforspeed/bottle')
local mend = require('extensions/beamforspeed/mend')

local min, max = math.min, math.max

local EMPTY = 0.02          -- of the bar: it ran dry
local HOLD = 0.5            -- s the nitrous stays on without a word from the game side
local QUIET = 3             -- s without a word until everything here stops
local REPORT, LAMPS = 0.1, 0.2 -- s between two reports, and between two looks at the lamps
local MEASURE = 1           -- s between two looks at the damage
local FLAME = 0.015         -- s between two puffs of flame: so short that they make one steady flame
local OIL, WATER = 145, 118 -- degrees C, a little below what hurts the engine
local SOUNDS = 'art/sound/beamforspeed/' -- made by sounds/make_sounds.py
local STRIKE = 2            -- s: longer than any of the short sounds
local FAST = 83             -- m/s: the nitrous sounds highest from here on

local on, heard, minutes = false, 0, 28
local nitro, left, share, comes = 0, 1, 0, 0 -- s left without a word, how full the bar is, what this moment allows, what the engine gets
local top, watts, electric = 60, 0, false
local tanks = {}                         -- {storage, last = J a moment ago, thirst}
local keep                               -- how full the tank was before the game reset the car
local reportIn, flameIn, lampsIn, measureIn = 0, 0, 0, 0
local burns = false                      -- the nitrous can be heard and seen
local voices, held = {}, 0               -- the sounds: source, or false when it could not be made. s the nitrous burns
local fading, loudest = 0, {}            -- s until the loops are silent after it, and how loud they were
local LOOPS = {'nitro_loop', 'nitro_body'} -- gas, wind and flame, and the same deep down
local FADE = 0.12                        -- s
local smokeFor, smokeIn, smokeKind, tail = 0, 0, 0, nil -- s of smoke left, s until the next puffs, our own emitter or 0, where they come out
local pipes, sent                        -- the exhaust ends the car was built with: {node = position}, and what the game side knows of them
local puffing = false                    -- true: the game side could not draw the flames, the car lets particles go instead
local gadgets
local struck = {}                         -- the short sounds that are heard right now: s until they are over, see strike()
local quietFor = 0                       -- s after a reset in which the loops are kept silent
local waits                              -- s until we no longer expect the reset we asked for
local flaps = {}                         -- names under which the car says that a door, the hood or the trunk is open

local IGNORE = {air = true, n2o = true}

local failed = {}
local function safely(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and not failed[what] then
    failed[what] = true
    log('E', 'beamforspeed_car', what .. ' failed: ' .. tostring(err)) -- once, not in every frame
  end
end

local function engines()
  local ok, list = pcall(powertrain.getDevicesByCategory, 'engine')
  return ok and list or {}
end

---------------------------------------------------------------------------------------------------
-- Flames and sound. The flames are drawn by the game side (beamforspeed/glow.lua): particles of a car stay behind at speed
---------------------------------------------------------------------------------------------------

local function eachExhaust(fn)
  for _, e in ipairs(engines()) do
    for _, n in pairs(e.thermals and e.thermals.exhaustEndNodes or {}) do
      if n.finish and n.start then fn(n) end
    end
  end
end

local function built(cid) -- where a node was when the car was new
  local n = v.data.nodes and v.data.nodes[cid]
  return n and n.pos
end

-- When the exhaust breaks off, the game goes on with the end that is left, somewhere under the car. No flame there
local function atTheEnd(cid)
  if pipes[cid] ~= nil then return true end
  local p = built(cid)
  for _, q in pairs(pipes) do
    if p and q and (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2 < 1 then return true end
  end
  return false
end

local function tellPipes() -- which ends have a flame right now. Said again only when it changes
  if not pipes then
    pipes = {}
    eachExhaust(function(n) pipes[n.finish] = built(n.finish) or false end)
  end
  local text = ''
  eachExhaust(function(n) if atTheEnd(n.finish) and not obj:inWater(n.finish) then text = text .. n.finish .. ',' .. n.start .. ',' end end)
  if text == sent then return end
  sent = text
  obj:queueGameEngineLua(string.format('if beamforspeed_main then beamforspeed_main.exhausts(%d,{%s}) end', obj:getId(), text))
end

-- 64 is the game's blue flame and 66 its small one. Slow ones stay at the pipe, fast ones make the tail
local function puff(n)
  if obj:inWater(n.finish) then return end
  obj:addParticleByNodesRelative(n.finish, n.start, -3, 64, 0, 1)
  obj:addParticleByNodesRelative(n.finish, n.start, -14, 64, 0, 1)
  obj:addParticleByNodesRelative(n.finish, n.start, -26, 64, 0, 1)
  obj:addParticleByNodesRelative(n.finish, n.start, -7, 66, 0, 2)
  obj:addParticleByNodesRelative(n.finish, n.start, -12, 66, 0, 2)
end
function M.puffs(yes) puffing = yes and true or false end

local function voice(name, loop) -- a sound that sits on the car, at the exhaust
  if voices[name] == nil then
    voices[name] = false
    local file = SOUNDS .. name .. '.ogg'
    if FS:fileExists(file) then
      local ref = v.data.refNodes and v.data.refNodes[0]
      local node = ref and ref.ref or 0
      pcall(eachExhaust, function(n) node = n.finish end)
      local snd = obj:createSFXSource(file, loop and 'AudioDefaultLoop3D' or 'AudioDefault3D', 'beamforspeed_' .. name .. '_' .. obj:getId(), node)
      if snd then
        obj:setVolumePitchCT(snd, 0, 1, 1, 0)
        obj:stopSFX(snd)
        voices[name] = snd
      end
    end
    if not voices[name] then log('W', 'beamforspeed_car', 'No sound ' .. file) end
  end
  return voices[name]
end

-- The game starts every loop of a car again when it resets the car, at the volume it last had. So a loop that is not wanted is stopped and silent
local function hush(name)
  local snd = voices[name]
  if not snd then return end
  obj:setVolumePitchCT(snd, 0, 1, 1, 0)
  obj:cutSFX(snd)
  obj:stopSFX(snd)
end
local function silence()
  fading = 0
  for _, name in ipairs(LOOPS) do hush(name) end
end
local function mute() -- the short ones as well: the game plays every sound of a car once more when it resets the car
  silence()
  for name in pairs(voices) do struck[name] = nil hush(name) end
end

local function strike(name, volume)
  local snd = voice(name)
  if not snd then return end
  obj:setVolumePitchCT(snd, volume or 0.4, 1, 1, 0) -- the driver hears it from beamforspeed/main.lua, this is what the car itself adds to it
  obj:cutSFX(snd)
  obj:playSFX(snd)
  struck[name] = STRIKE
end

-- A short sound that is over is turned down to nothing. When the car is reset the game plays them all once more, before our onReset is asked
local function settle(dt)
  for name, left in pairs(struck) do
    struck[name] = left > dt and left - dt or nil
    if left <= dt then hush(name) end
  end
end

local function burn(yes)
  if yes == burns then return end
  burns = yes
  obj:queueGameEngineLua(string.format('if beamforspeed_main then beamforspeed_main.burn(%d,%s,%s) end', obj:getId(), tostring(yes), tostring(left <= EMPTY)))
  if yes then
    strike('nitro_start')
    strike('nitro_hit', 1)
    held, fading = 0, 0
    for _, name in ipairs(LOOPS) do
      local snd = voice(name, true)
      if snd then
        obj:setVolumePitchCT(snd, 0, 1, 1, 0)
        obj:cutSFX(snd)
        obj:playSFX(snd)
      end
    end
  else
    fading = FADE
    if left <= EMPTY then strike('nitro_end') end -- only when the bottle is empty. Letting go of the key makes no sound of its own
  end
end

local function fade(dt) -- the loops go out, and are stopped
  fading = fading - dt
  if fading <= 0 then return silence() end
  for _, name in ipairs(LOOPS) do
    local l = loudest[name]
    if voices[name] and l then obj:setVolumePitchCT(voices[name], l[1] * (fading / FADE) ^ 2, l[2] * (0.85 + 0.15 * fading / FADE), 1, 0) end
  end
end

local function tone(name, volume, pitch)
  if not voices[name] then return end
  local l = loudest[name] or {}
  loudest[name], l[1], l[2] = l, max(0, min(1, volume)), pitch
  obj:setVolumePitchCT(voices[name], l[1], pitch, 1, 0)
end

-- A blow, then it settles, then it builds up as long as it burns. Higher and louder with the speed and the revs
local function roaring(dt, speed)
  local e = engines()[1]
  local revs = e and min(1, max(0, (e.outputAV1 or 0) / max(100, e.maxAV or 700))) or 0
  local fast = min(1, max(0, speed / FAST))
  held = held + dt
  local come, blow, build = min(1, held / 0.03), math.exp(-(held / 0.22) ^ 2), 1 - math.exp(-held / 1.6)
  local strong = come * (0.75 + 0.25 * min(1, comes))
  local sway = 0.010 * math.sin(held * 2.3) + 0.007 * math.sin(held * 5.9 + 1) -- so it never stands still
  local pitch = 0.88 + 0.15 * fast + 0.13 * revs + 0.10 * build + 0.10 * blow + sway
  tone('nitro_loop', strong * (0.56 + 0.12 * fast + 0.10 * revs + 0.14 * build + 0.36 * blow + sway), pitch)
  tone('nitro_body', strong * (0.50 + 0.10 * fast + 0.06 * revs + 0.32 * build + 0.20 * blow - 2 * sway), 0.90 + 0.6 * (pitch - 0.90))
end

---------------------------------------------------------------------------------------------------
-- The smoke screen, see beamforspeed/powers.lua
---------------------------------------------------------------------------------------------------

-- kind: the number of our own emitter, 0 = only those of the game
function M.smoke(seconds, kind) smokeFor, smokeIn, smokeKind = max(0, min(6, seconds or 2)), 0, kind or 0 end

local function findTail() -- left, middle and right at the back, and one node in front of them for the direction
  local at, front = {}, nil
  for _, n in pairs(v.data.nodes or {}) do
    local p = n.pos
    if p and p.z < 1 and n.cid then
      local k = p.x > 0.35 and 1 or p.x < -0.35 and 3 or 2
      if not at[k] or p.y > at[k].pos.y then at[k] = n end
      if not front or p.y < front.pos.y then front = n end
    end
  end
  tail = {}
  for k = 1, 3 do if at[k] and at[k] ~= front then tail[#tail + 1] = at[k].cid end end
  tail.front = front and front.cid
end

-- The puffs are let go with the speed of the car. They are thrown back as fast, so the cloud stands on the road where the rules have it
local function smoking(dt, speed)
  smokeFor, smokeIn = smokeFor - dt, smokeIn - dt
  if smokeIn > 0 then return end
  smokeIn = min(0.05, max(0.02, 1.2 / max(1, speed))) -- about one row per metre
  if not tail then findTail() end
  for _, cid in ipairs(tail) do
    local back = -2 - 0.9 * max(0, speed) - 3 * math.random()
    if smokeKind > 0 then obj:addParticleByNodesRelative(cid, tail.front, back, smokeKind, 1.6, 1)
    else -- the thickest the game has: 35 is dense and small, 60 large and stays for 12 s, 24 fills up
      obj:addParticleByNodesRelative(cid, tail.front, back, 35, 1.4, 2)
      obj:addParticleByNodesRelative(cid, tail.front, back, 60, 1.6, 2)
      obj:addParticleByNodesRelative(cid, tail.front, back, 24, 1.6, 1)
    end
  end
end

local function off() -- no nitrous, whatever it was that ended it
  share = 0
  comes = bottle.update(0, 0, left)
  if burns then safely('The nitrous', burn, false) end
  safely('The quiet', silence) -- from here on nobody fades it out
end

---------------------------------------------------------------------------------------------------
-- Tank
---------------------------------------------------------------------------------------------------

local function findTanks()
  tanks, watts, electric = {}, 0, false
  for _, e in ipairs(engines()) do
    watts = watts + (e.maxPower or 0) * 735.5 -- the game counts in PS
    if e.type == 'electricMotor' then electric = true end
  end
  top = shove.topSpeed(watts)
  local whole = 0
  for _, s in pairs(energyStorage.getStorages() or {}) do
    if not IGNORE[s.energyType] and (s.energyCapacity or 0) > 0 and s.storedEnergy then
      tanks[#tanks + 1] = {storage = s, last = s.storedEnergy}
      whole = whole + s.energyCapacity
    end
  end
  for _, t in ipairs(tanks) do t.thirst = shove.thirst(whole, watts, t.storage.energyType == 'electricEnergy', minutes) end
end

local function fullness()
  local have, whole = 0, 0
  for _, t in ipairs(tanks) do have, whole = have + t.storage.storedEnergy, whole + t.storage.energyCapacity end
  return whole > 0 and have / whole or 1, whole
end

local function drink()
  for _, t in ipairs(tanks) do
    local s = t.storage
    local used = t.last - s.storedEnergy
    -- a leak is no thirst, and neither is a tank that somebody has just filled or emptied
    if used > 0 and used < s.energyCapacity * 0.02 and (s.currentLeakRate or 0) == 0 then s.storedEnergy = max(0, s.storedEnergy - used * (t.thirst - 1)) end
    t.last = s.storedEnergy
  end
end

-- ratio of a full tank to add (or to set, with exact)
function M.fill(ratio, exact)
  for _, t in ipairs(tanks) do
    local s = t.storage
    s.storedEnergy = max(0, min(s.energyCapacity, exact and ratio * s.energyCapacity or s.storedEnergy + ratio * s.energyCapacity))
    t.last = s.storedEnergy
  end
end

-- there is fuel again: turn the key, unless it was the driver who switched it off
function M.wake()
  local main = powertrain.getDevice('mainEngine')
  if main and main.type == 'combustionEngine' and not main.isBroken and not main.isDisabled and electrics.values.ignitionLevel == 2 then electrics.setIgnitionLevel(3) end
end

---------------------------------------------------------------------------------------------------
-- Orders from the game side, renewed several times per second
---------------------------------------------------------------------------------------------------

function M.start(howLong)
  minutes = howLong or minutes
  on, heard = true, QUIET
  findTanks()
  bottle.fit()
  flaps = {}
  for name in pairs(electrics.values) do if type(name) == 'string' and name:find('_notAttached$') then flaps[#flaps + 1] = name end end
  measureIn, lampsIn = 0, 0
  sent = nil
  pcall(tellPipes)
  for _, name in ipairs(LOOPS) do pcall(voice, name, true) end -- now and not at the first use, so nothing stutters then
  pcall(voice, 'nitro_start')
  pcall(voice, 'nitro_hit')
  pcall(voice, 'nitro_end')
end

function M.stop()
  on, nitro, smokeFor = false, 0, 0
  if bottle.count() > 0 or comes > 0 or burns or fading > 0 then pcall(off) end
  bottle.loosen()
end

-- yes: the key is held and there is some left. full: how full the bar on the display is
function M.nitrous(yes, full)
  heard = QUIET
  nitro, left = yes and HOLD or 0, full or left
end

-- 'tyres', 'engine', 'drive' or 'body'. Some repairs need the game to reset the car: the game side does that, and we put the rest back
function M.mend(kind)
  if mend.fix(kind) then measureIn, lampsIn = 0, 0
  else
    waits = 3
    obj:queueGameEngineLua(string.format('if beamforspeed_main then beamforspeed_main.reset(%d) end', obj:getId()))
  end
end

---------------------------------------------------------------------------------------------------

local function onGround()
  local down, all = 0, 0
  for _, w in pairs(wheels.wheels) do
    if not w.isBroken then
      all = all + 1
      if (w.contactMaterialID1 or -1) >= 0 or (w.downForceRaw or 0) > 0 then down = down + 1 end
    end
  end
  return all > 0 and down / all or 0
end

local function shut() -- the EMP of the police. Their grappler does not stop the nitrous: it is what tears the strap off
  gadgets = gadgets or rawget(_G, 'policecommand_gadgets')
  return gadgets and gadgets.state().power == false or false
end

local function yes(value) return value == true or type(value) == 'number' and value > 0 end

local LAMP = 'if beamforspeed_main then beamforspeed_main.lamps(%d,{engine=%d,oil=%s,coolant=%s,battery=%s,brakes=%s,handbrake=%s,lights=%d,abs=%s,tc=%s,left=%s,right=%s,door=%s},{%s},{flat=%d,gone=%d,wheels=%d,engine=%.3f,drive=%.3f,body=%.3f}) end'
local WHEELS = {'FL', 'FR', 'RL', 'RR'}
local tyres = {}

local function lamps() -- what the car knows about itself, for the little lights of the display
  local val, bad = electrics.values, mend.state()
  local oil, water, dead, stands = (val.oiltemp or 0) > OIL, (val.watertemp or 0) > WATER, true, false
  for _, e in ipairs(engines()) do
    dead = dead and (e.isBroken or e.isDisabled or false)
    if e.type == 'combustionEngine' then
      stands = stands or (e.outputAV1 or 0) < (e.idleAV or 60) * 0.3
      oil = oil or damageTracker.getDamage('engine', 'oilLevelCritical') == true
      water = water or damageTracker.getDamage('engine', 'coolantOverheating') == true
    end
  end
  local hot = false
  for i = 1, 4 do tyres[i] = nil end
  for _, w in pairs(wheels.wheels) do
    hot = hot or w.isBrakeMolten or (w.brakeThermalEfficiency or 1) < 0.6
    for i, name in ipairs(WHEELS) do -- a truck has more: the worst one of each corner counts
      if tostring(w.name):sub(1, 2) == name then tyres[i] = max(tyres[i] or 0, mend.tyre(w)) end
    end
  end
  local open = false
  for _, name in ipairs(flaps) do open = open or yes(val[name]) end
  obj:queueGameEngineLua(string.format(LAMP, obj:getId(), dead and engines()[1] and 2 or (yes(val.checkengine) or bad.engine > 0.15) and 1 or 0, tostring(oil), tostring(water),
    tostring(stands and (val.ignitionLevel or 2) >= 1), tostring(hot), tostring((val.parkingbrake or 0) > 0.1), min(2, max(0, val.lights_state or 0)),
    tostring(yes(val.absActive) or yes(val.abs)), tostring(yes(val.tcsActive) or yes(val.escActive)), tostring(yes(val.signal_left_input)), tostring(yes(val.signal_right_input)), tostring(open),
    string.format('fl=%d,fr=%d,rl=%d,rr=%d', tyres[1] or 0, tyres[2] or 0, tyres[3] or 0, tyres[4] or 0), bad.flat, bad.gone, bad.wheels, bad.engine, bad.drive, bad.body))
end

-- how high the engine turns, 0..1. An electric motor makes no noise: 0
local function revving()
  local e = not electric and engines()[1]
  return e and min(1, max(0, (e.outputAV1 or 0) / max(100, e.maxAV or 700))) or 0
end

local function updateGFX(dt)
  if not on or dt <= 0 then return end
  heard = heard - dt
  if heard <= 0 then return M.stop() end
  if keep then
    M.fill(keep, true)
    keep = nil
    mend.after()
    waits = nil
    measureIn, lampsIn = 0, 0
  end
  if waits then
    waits = waits - dt
    if waits <= 0 then waits = nil mend.forget() end
  end
  drink()
  if next(struck) then safely('The quiet', settle, dt) end
  if quietFor > 0 then
    quietFor = quietFor - dt
    if not burns then safely('The quiet', mute) end
  end

  local vx, vy, vz = obj:getVelocityXYZ()
  local nx, ny, nz = obj:getDirectionVectorXYZ()
  local speed = vx * nx + vy * ny + vz * nz
  if smokeFor > 0 then safely('The smoke', smoking, dt, speed) end
  local want = nitro > 0
  reportIn, lampsIn, measureIn = reportIn - dt, lampsIn - dt, measureIn - dt
  local ground, emp = 1, false
  if want or reportIn <= 0 then ground, emp = onGround(), shut() end
  nitro = nitro - dt
  share = 0
  if want and not emp then
    local _, _, uz = obj:getDirectionVectorUpXYZ()
    -- a combustion engine finds its own top speed, the air and the limiter see to that
    share = shove.share(speed, bottle.count() > 0 and 1e4 or top, electrics.values.steering_input or 0, ground, uz)
  end
  comes = bottle.update(dt, share, left, want and not emp)
  if comes > 0 then
    if not burns then safely('The nitrous', burn, true) end
    safely('The roar', roaring, dt, speed)
    if puffing then
      flameIn = flameIn - dt
      if flameIn <= 0 then
        flameIn = FLAME
        pcall(eachExhaust, puff)
      end
    end
  elseif burns then safely('The nitrous', burn, false)
  elseif fading > 0 then safely('The end of the roar', fade, dt) end

  if measureIn <= 0 then
    measureIn = MEASURE
    pcall(mend.measure)
  end
  if lampsIn <= 0 then
    lampsIn = LAMPS
    pcall(lamps)
    pcall(tellPipes)
  end
  if reportIn <= 0 then
    reportIn = REPORT
    local lx = -vx * ny + vy * nx -- m/s sideways
    local full, whole = fullness()
    obj:queueGameEngineLua(string.format('if beamforspeed_main then beamforspeed_main.car(%d,%.2f,%.4f,%.0f,%s,%.2f,%.2f,%.2f,%s,%.3f,%.2f,%.2f,%.2f,%d) end', obj:getId(), comes, full, whole / 1e6,
      tostring(electric), speed, lx, ground, tostring(emp), top, revving(), electrics.values.throttle or 0, electrics.values.brake or 0, tonumber(electrics.values.gearIndex) or 0))
  end
end

M.updateGFX = updateGFX
-- the game fills the tank and repairs the engine when it resets a car. The engine is right then, the tank stays as it was
M.onReset = function()
  if not on then
    if next(voices) then safely('The quiet', mute) end
    return
  end
  keep = tanks[1] and min(1, (fullness())) or 1
  bottle.wasReset()
  nitro, comes = 0, 0
  if burns then -- without a sound
    burns = false
    obj:queueGameEngineLua(string.format('if beamforspeed_main then beamforspeed_main.burn(%d,false,false) end', obj:getId()))
  end
  quietFor = 1
  safely('The quiet', mute)
end
M.onExtensionUnloaded = M.stop

return M
