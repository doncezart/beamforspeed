-- The flames of the nitrous and the blue light they throw on the road. They are drawn here and not as particles of the car: a particle is let go
-- in the world and flies on its own, so the faster the car the further it stays behind. These are shapes that are put back on the exhaust
-- in every picture. It has to happen right before drawing (onPreRender): onUpdate runs before the physics, and the car then drives on without
-- them, 1.4 m at 300 km/h. The shapes come from dev_tests/make_flame.py: along +Y, length 1, radius 1.

local M = {}

local ART = '/art/beamforspeed/'
local MATERIALS = ART .. 'main.materials.json'
local PIPES, LAMPS = 8, 2
local POPS = {0.06, 0.19}                 -- s after the end of the nitrous
local POP = 0.13                          -- s one orange pop lasts
local LAMP = {radius = '4.5', color = '0.25 0.45 1 1', castShadows = 'false', isEnabled = 'false', intensity = '0'}
local BLUE, ORANGE = '0.25 0.45 1 1', '1 0.45 0.12 1'
local POWER = 650                         -- lm
local SHORT, LONG, FAST = 0.42, 1.30, 83  -- m the flame is long when slow and at FAST m/s
local LEVELS = 16                         -- steps of brightness, as text made once

local min, max, sqrt, random, floor = math.min, math.max, math.sqrt, math.random, math.floor

local levels, light = {}, {}
for i = 0, LEVELS do
  levels[i] = string.format('%.3f %.3f %.3f 1', i / LEVELS, i / LEVELS, i / LEVELS)
  light[i] = tostring(floor(POWER * i / LEVELS))
end

local objects = {}                        -- by name: id, or false when it could not be made (no second try)
local bright, hue = {}, {}                -- what an object shows right now, so the game is only told about a change
local ends, count = {}, 0                 -- finish and start node of each pipe, one after the other
local grown, burning, strength, age = 0, false, 0, 0 -- age: s it burns
local pops = {}                           -- s until (above 0) or since (below 0) each pop; false = none
local flick = {}                          -- how each pipe flickers at the moment
local lit = false
local ready                               -- nil: not tried yet, false: the shapes can not be made, true: they are there
local dir, up, size, at, rot              -- made once, when the game's types are there

local function find(name)
  local id = objects[name]
  return id and scenetree.findObjectById(id) or nil
end

local function keep(obj, name)
  local old = scenetree.findObject(name)  -- left over from before a reload of the scripts
  if old then old:delete() end
  obj.canSave = false
  obj:registerObject(name)
  objects[name] = obj:getId()
end

local function shape(name, file)
  if objects[name] == nil then
    objects[name] = false
    if not FS:fileExists(file) then error(file .. ' is missing') end
    local obj = createObject('TSStatic')
    obj:setField('shapeName', 0, file)
    obj:setField('dynamic', 0, 'true')          -- it moves: no shortcuts for things that stand still
    obj.useInstanceRenderData = true
    obj:setField('collisionType', 0, 'None')
    obj:setField('decalType', 0, 'None')
    obj.hidden = true
    keep(obj, name)
    if not simObjectExists(obj) then objects[name] = false error(name .. ' could not be made') end
  end
  return find(name)
end

local function lamp(name)
  if objects[name] == nil then
    objects[name] = false
    local obj = createObject('PointLight')
    if not obj then return end
    for field, value in pairs(LAMP) do obj:setField(field, 0, value) end
    keep(obj, name)
  end
  return find(name)
end

local FLAME, CORE, BANG, GLOW = {}, {}, {}, {}
for i = 1, PIPES do FLAME[i], CORE[i], BANG[i], GLOW[i] = 'beamforspeedFlame' .. i, 'beamforspeedCore' .. i, 'beamforspeedPop' .. i, 'beamforspeedGlow' .. i end

-- Makes the shapes for the pipes this car has. Returns false when that does not work: then the car makes its particles, as before
function M.prepare()
  if ready ~= nil and count == 0 then return ready end
  if ready == false then return false end
  local ok, err = pcall(function()
    if ready == nil then
      if FS:fileExists(MATERIALS) then loadJsonMaterialsFile(MATERIALS) end
      dir, up, size, at, rot = vec3(), vec3(0, 0, 1), vec3(1, 1, 1), vec3(), quat()
    end
    for i = 1, count do
      if not shape(FLAME[i], ART .. 'flame.dae') or not shape(CORE[i], ART .. 'core.dae') or not shape(BANG[i], ART .. 'pop.dae') then error('a shape is gone') end
    end
  end)
  if not ok then log('E', 'beamforspeed_main', 'No shapes for the flames: ' .. tostring(err)) end
  ready = ok
  return ok
end

local function show(name, level)          -- level: 0 to 1
  local obj = find(name)
  if not obj then return end
  local step = max(0, min(LEVELS, floor(level * LEVELS + 0.5)))
  if bright[name] ~= step then
    if (bright[name] or 0) == 0 or step == 0 then obj.hidden = step == 0 end
    bright[name] = step
    obj:setField('instanceColor', 0, levels[step])
    obj:updateInstanceRenderData()
  end
  return step > 0 and obj or nil
end

local function put(obj, x, y, z, thick, long)
  obj:setPosRot(x, y, z, rot.x, rot.y, rot.z, rot.w)
  size:set(thick, long, thick)
  obj:setScale(size)
end

-- the exhaust ends of the car: {finish, start, finish, start, ...}, node numbers. An empty list when the exhaust is gone
function M.ends(list)
  local n = min(PIPES, floor(#list / 2))
  for i = n + 1, count do show(FLAME[i], 0) show(CORE[i], 0) show(BANG[i], 0) end
  for i = 1, max(#ends, #list) do ends[i] = list[i] end
  count = n
  if n > 0 then M.prepare() end
end

-- the nitrous begins or ends, right when the car says so
function M.burn(yes)
  if yes == burning then return end
  burning = yes
  if yes then age = 0 end
  if yes then pops[1], pops[2] = 0.02, false
  else pops[1], pops[2] = POPS[1], POPS[2] end
end

local function popping()                  -- how bright the orange is, 0 to 1
  local best = 0
  for i = 1, 2 do
    local p = pops[i]
    if p and p <= 0 then best = max(best, 1 + p / POP) end
  end
  return best
end

-- Every picture, after the physics. power: 0 to 1
function M.update(car, power, dtReal, dtSim)
  local still = burning and power > 0.02
  if still then strength = power end      -- the flame shrinks at the end with the strength it had
  if dtSim > 0 then
    if still then age = age + dtSim end
    grown = still and min(1, grown + dtReal / 0.04) or max(0, grown - dtReal / 0.10)
    for i = 1, 2 do
      if pops[i] then
        pops[i] = pops[i] - dtSim
        if pops[i] < -POP then pops[i] = false end
      end
    end
    for i = 1, count do flick[i] = 0.90 + 0.20 * random() end
  end
  -- the same course as the sound, see roaring in the car: a blow, it settles, it builds up
  local blow, build = math.exp(-(age / 0.22) ^ 2), 1 - math.exp(-age / 1.6)
  local full = min(1, strength)
  local orange = popping()
  if grown <= 0 and orange <= 0 or count == 0 then
    if lit then M.off(true) end
    return
  end
  local veh = getObjectByID(car or -1)
  if not veh then return M.off() end
  lit = true
  local vx, vy, vz = veh:getVelocityXYZ()
  local speed = sqrt(vx * vx + vy * vy + vz * vz)
  local fast = min(1, speed / FAST)
  local long = (SHORT + (LONG - SHORT) * fast) * (0.55 + 0.45 * full) * (0.86 + 0.14 * build + 0.50 * blow) * grown
  for i = 1, count do
    local x, y, z = veh:getNodeAbsPositionXYZ(ends[2 * i - 1])
    local sx, sy, sz = veh:getNodeAbsPositionXYZ(ends[2 * i])
    local dx, dy, dz = x - sx, y - sy, z - sz
    local len = sqrt(dx * dx + dy * dy + dz * dz)
    if len > 0.001 then dx, dy, dz = dx / len, dy / len, dz / len else dx, dy, dz = 0, 0, 1 end
    if i <= LAMPS then
      local obj = lamp(GLOW[i])
      if obj then
        at:set(x + dx * 0.35, y + dy * 0.35, z + dz * 0.35 + 0.1)
        obj:setPosition(at)
        local color = orange > grown * 0.6 and ORANGE or BLUE
        if hue[i] ~= color then hue[i] = color obj:setField('color', 0, color) end
        local step = max(0, min(LEVELS, floor(max(grown * full * (0.72 + 0.18 * build + 0.28 * blow), orange) * (flick[i] or 1) * LEVELS)))
        if bright[GLOW[i]] ~= step then
          bright[GLOW[i]] = step
          obj:setField('intensity', 0, light[step])
          obj:setField('isEnabled', 0, step > 0 and 'true' or 'false')
        end
        obj:postApply()
      end
    end
    -- the wind takes it along: a pipe at the side points outwards, and its flame lies back at speed
    if speed > 5 and dx * vx + dy * vy + dz * vz < speed * 0.5 then
      local k = 0.55 * fast / speed
      dx, dy, dz = dx - vx * k, dy - vy * k, dz - vz * k
    end
    if ready then
      dir:set(dx, dy, dz)
      dir:normalize()
      rot:setFromDir(dir, up)
      x, y, z = x - dir.x * 0.03, y - dir.y * 0.03, z - dir.z * 0.03 -- it begins inside the pipe
      local f = flick[i] or 1
      local flame, core, bang = show(FLAME[i], grown * (0.6 + 0.4 * full)), show(CORE[i], grown * (0.5 + 0.5 * full) * (0.85 + 0.15 * build + 0.15 * blow) * f), show(BANG[i], orange)
      if flame then put(flame, x, y, z, (0.092 + 0.02 * full) * (1 + 0.10 * build + 0.40 * blow), long * f) end
      if core then put(core, x, y, z, 0.050 * (1 + 0.30 * blow), long * 0.62 * (2 - f)) end
      if bang then put(bang, x, y, z, 0.10 + 0.07 * (1 - orange), 0.30 + 0.25 * (1 - orange) + 0.2 * fast) end
    end
  end
end

function M.off(soft)                      -- soft: it has burnt out by itself
  lit, grown = false, 0
  if not soft then burning, pops[1], pops[2] = false, false, false end
  for i = 1, PIPES do show(FLAME[i], 0) show(CORE[i], 0) show(BANG[i], 0) end
  for i = 1, LAMPS do
    local obj = find(GLOW[i])
    if obj then obj:setField('isEnabled', 0, 'false') obj:postApply() end
    bright[GLOW[i]] = nil
  end
end

function M.remove()                       -- the mode ends, or the map
  M.off()
  for name, id in pairs(objects) do
    local obj = id and scenetree.findObjectById(id)
    if obj then obj:delete() end
  end
  objects, bright, hue, ends, count, ready = {}, {}, {}, {}, 0, nil
end

return M
