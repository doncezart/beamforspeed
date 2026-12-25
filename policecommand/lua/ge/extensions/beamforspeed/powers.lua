-- The driver's own tricks against the police, the game side: the keys, the calls into the cars, the oil on the road, the pulse and its sounds.
-- The rules are in lib/powers.lua, what the police make of it in policecommand/lib/blind.lua and in the police cars (vehicle policecommand/gadgets.lua).
-- main.lua calls start(o), update(...), use(), next(), fields() and stop().

local M = {}

local rules = require('/lua/ge/extensions/beamforspeed/lib/powers')

local LOAD = 'if not policecommand_gadgets then extensions.load("policecommand_gadgets") end '
local ART = 'art/strip/'
-- our own thick smoke. The game finds the emitter for the particles of a car by its number: BNGP_<number>, see lua/common/particles.json
local SMOKE, SMOKES = 7301, '/art/beamforspeed/smoke.datablocks.json'
local max, min, sqrt, floor, random = math.max, math.min, math.sqrt, math.floor, math.random

local p                     -- the state, see lib/powers.lua; nil while the mode is off
local o = {}                -- what main.lua gives: say(text, tone), id() of the player's car
local slipped = {}          -- [vehicle id] = time until which it has oil on its tyres
local ring                  -- the pulse on its way out: {x, y, z, time}
local decals, count = {}, 0
local faults = {}
local thick                 -- the number of our smoke, 0 when the game did not take it
local a = vec3()

local function safely(what, fn, ...)
  local ok, r = pcall(fn, ...)
  if ok then return r end
  if not faults[what] then
    faults[what] = true
    log('W', 'beamforspeed_powers', what .. ' failed: ' .. tostring(r))
  end
end

local function command(id, text)
  local veh = id and getObjectByID(id)
  if veh then veh:queueLuaCommand(text) end
end

-- in the driver's ear, on the channel of the police warnings, which is loud enough
local function sound(name)
  safely('A sound', function()
    local file = '/art/sound/policecommand_fx/' .. name .. '.ogg'
    if not FS:fileExists(file) then return end -- a copy of the mod without this sound stays silent
    if not Engine.Audio.intercomPlayPacenote({filename = file}) then Engine.Audio.playOnce('AudioGui', file, {volume = 1}) end
  end)
end

local function police() return policecommand_boxTest and policecommand_boxTest.getUnits and policecommand_boxTest.getUnits() or {} end

local function loadSmoke()
  thick = 0
  if not FS:fileExists(SMOKES) then return end
  local name = 'BNGP_' .. SMOKE
  if not scenetree.findObject(name) then loadJsonMaterialsFile(SMOKES) end
  if scenetree.findObject(name) then thick = SMOKE else log('W', 'beamforspeed_powers', 'The game did not take our smoke, its own is used') end
end

function M.start(options)
  p, o, slipped, ring, faults = rules.new(), options or {}, {}, nil, {}
  safely('Loading the smoke', loadSmoke)
end

function M.stop()
  if not p then return end
  p, ring = nil, nil
  for id in pairs(slipped) do command(id, 'if policecommand_gadgets then policecommand_gadgets.oil(0) end') end
  slipped = {}
  if policecommand_boxTest and policecommand_boxTest.powers then policecommand_boxTest.powers(nil, 0) end
end

local function pulse(me)
  local o_ = rules.PULSE
  ring = {x = me.x, y = me.y, z = me.z, time = 0}
  local hit = 0
  for _, u in ipairs(police()) do
    if u.id and u.x and not u.out and not u.gone then
      local rx, ry = u.x - me.x, u.y - me.y
      local d = max(0.5, sqrt(rx * rx + ry * ry))
      if d < o_.reach and math.abs((u.z or me.z) - me.z) < 5 then
        hit = hit + 1
        local k = o_.push * (1 - 0.5 * d / o_.reach)
        command(u.id, LOAD .. string.format('policecommand_gadgets.emp(%.2f) policecommand_gadgets.pull(%.2f,%.2f,0,0.45,true)', o_.dead, rx / d * k, ry / d * k))
      end
    end
  end
  return hit
end

local jamLeft = 0 -- s the radio is still dead
function M.jammed() return jamLeft > 0 end
function M.jam(s) -- somebody else cuts the radio, see crewwork.lua
  jamLeft = math.max(jamLeft, s)
  if policecommand_boxTest and policecommand_boxTest.powers then policecommand_boxTest.powers(M.clouds(), s) end
end

-- the key: uses the one that is picked
function M.use(me)
  if not p or not me or not me.x then return end
  local kind, why = rules.use(p)
  if not kind then
    if why == 'empty' then sound('power_empty') end
    return false
  end
  sound('power_' .. kind.id)
  if kind.id == 'smoke' then 
    command(me.id, string.format('if beamforspeed_car then beamforspeed_car.smoke(%.2f,%d) else ', kind.lasts, thick or 0) .. LOAD .. string.format('policecommand_gadgets.smoke(%.2f) end', kind.lasts))
  elseif kind.id == 'jammer' then
    jamLeft = kind.lasts
    if policecommand_boxTest and policecommand_boxTest.powers then policecommand_boxTest.powers(p.clouds, kind.lasts) end
  elseif kind.id == 'pulse' then
    local hit = safely('The pulse', pulse, me) or 0
    if o.say and hit > 0 then o.say(hit == 1 and 'One police car is dead for a moment' or hit .. ' police cars are dead for a moment', 'good') end
  end
  return true
end

function M.next()
  if not p then return end
  rules.next(p)
  sound('power_next')
end

function M.fields() return p and rules.fields(p) or nil end
function M.clouds() return p and p.clouds or nil end
function M.oil() return p and p.oil or nil end

---------------------------------------------------------------------------------------------------
-- What lies on the road
---------------------------------------------------------------------------------------------------

local function drawOil(me)
  count = 0
  for _, d in ipairs(p.oil) do
    if (d.x - me.x) ^ 2 + (d.y - me.y) ^ 2 < 220 * 220 then
      if d.ground == nil then -- the height of the road, once
        a:set(d.x, d.y, d.z + 1)
        d.ground = be:getSurfaceHeightBelow(a)
        if not d.ground or d.ground < d.z - 3 then d.ground = d.z - 0.4 end
        local angle = random() * 6.28
        d.fx, d.fy, d.size = math.cos(angle), math.sin(angle), 0.9 + 0.35 * random()
      end
      count = count + 1
      local q = decals[count]
      if not q then
        q = {texture = ART .. 'oil.png', position = vec3(), forwardVec = vec3(), normal = vec3(0, 0, 1), scale = vec3(), color = ColorF(1, 1, 1, 1), fadeStart = 200, fadeEnd = 260}
        decals[count] = q
      end
      local age, rest = p.time - (d.from - rules.OIL.life), d.till - p.time
      local grow = min(1, 0.45 + age * 1.2) * d.size
      q.position:set(d.x, d.y, d.ground)
      q.forwardVec:set(d.fx, d.fy, 0)
      q.scale:set(d.r * 2.5 * grow, d.r * 2.5 * grow, 1.2)
      q.color.a = min(1, rest / 4) * 0.93
    end
  end
  if count > 0 then Engine.Render.DynamicDecalMgr.addDecals(decals, count) end
end

local function drawRing(dt)
  ring.time = ring.time + dt
  local t = ring.time / 0.55
  if t >= 1 then ring = nil return end
  a:set(ring.x, ring.y, ring.z)
  local r = rules.PULSE.reach * (1 - (1 - t) ^ 2)
  debugDrawer:drawSphere(a, r, ColorF(1, 0.62, 0.25, 0.16 * (1 - t)))
  debugDrawer:drawSphere(a, r * 0.72, ColorF(1, 0.8, 0.5, 0.12 * (1 - t)))
end

-- me: {id, x, y, z, dx, dy, speed, length}. bonus: true while the driving earns something. others: civilian cars, see traffic.lua
function M.update(dtReal, dtSim, me, bonus, others)
  if not p or not me or not me.x then return end
  if dtSim > 0 then
    jamLeft = math.max(0, jamLeft - dtSim)
    if rules.update(p, dtSim, me, bonus) then sound('power_ready') end
    if policecommand_boxTest and policecommand_boxTest.powers then policecommand_boxTest.powers(p.clouds) end
    if p.oil[1] then
      for i = 1, 2 do
        for _, u in ipairs(i == 1 and police() or others or {}) do
          if u.id and u.x and u.dx and not u.gone and (u.speed or 0) > 4 and (slipped[u.id] or 0) < p.time + 0.8 and rules.inOil(p, u.x, u.y, u.dx, u.dy, u.length) then
            slipped[u.id] = p.time + rules.OIL.slide
            command(u.id, LOAD .. string.format('policecommand_gadgets.oil(%.2f,%.2f)', rules.OIL.slide, rules.OIL.grip))
          end
        end
      end
    end
  end
  if p.oil[1] then safely('The oil', drawOil, me) end
  if ring then safely('The ring', drawRing, dtReal) end
end

return M
