-- Draws and moves the police helicopter "Air 1". The flying and the looking are in lib/air.lua.
-- It is no vehicle: two plain scene objects (body and rotor) without collision, put in a new place every frame, plus a sound and a lamp.
-- The game's own floating arrows work the same way (lua/ge/extensions/core/groundMarkerArrows.lua).

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local air = require('/lua/ge/extensions/policecommand/lib/air')

local logTag = 'policecommand_helicopter'
local FOLDER = '/art/helicopter/'
local BODY, ROTOR, SOUND, MATERIALS = FOLDER .. 'helicopter_body.dae', FOLDER .. 'helicopter_rotor.dae', FOLDER .. 'rotor_loop.wav', FOLDER .. 'main.materials.json'
local ROTOR_UP = 1.95       -- m, the same number as ROTOR_AT in dev_tests/make_helicopter.py
local SPIN = 33             -- rad/s
local LAMP_RANGE, LAMP_POWER = 260, 300000 -- m and candela (the airport lamps in the game's maps have 12000)

-- can be switched off by hand: the lamp with real shadows costs more
M.sound, M.lamp, M.lampShadows = true, true, false

local h                     -- the flight, see lib/air.lua
local ids = {}              -- body, rotor, sound, lamp: object ids, or false when one could not be made
local shown, playing, lit = false, false, false
local angle, nightTimer, night = 0, 0, false
local raysAt, rayRate = 0, 0

-- reused every frame, so that nothing piles up
local up, pos, dir, from, noseVec, roofVec, down = vec3(0, 0, 1), vec3(), vec3(), vec3(), vec3(), vec3(), vec3()
local rot, spin, full, aimRot = quat(0, 0, 0, 1), quat(0, 0, 0, 1), quat(0, 0, 0, 1), quat(0, 0, 0, 1)
local aim = {x = 0, y = 0, z = 0}
local miss = 1e9            -- m between the middle of the light and the suspect
local state = {}

---------------------------------------------------------------------------------------------------
-- What lib/air.lua asks about the world
---------------------------------------------------------------------------------------------------

local world = {}

-- the highest thing at a place: ground, building, bridge, the hill above a tunnel
function world.ground(x, y)
  down:set(x, y, 3000)
  local z = be:getSurfaceHeightBelow(down)
  return z and z > -1e5 and z or nil
end

-- free line between two points? Terrain, buildings and trunks count; cars do not, and leaves are world.cover's job
function world.clear(ax, ay, az, bx, by, bz)
  from:set(ax, ay, az)
  dir:set(bx - ax, by - ay, bz - az)
  local dist = dir:length()
  if dist < 0.5 then return true end
  dir:setScaled(1 / dist)
  return castRayStatic(from, dir, dist) >= dist - 1
end

-- Trees in the game only have a hard trunk, rays go through the leaves. So: ask the forest what stands around the car.
local TREE = {'tree', 'fir', 'pine', 'oak', 'beech', 'palm', 'redwood', 'birch', 'spruce', 'maple', 'cypress', 'olive', 'juniper', 'eucalypt', 'poplar', 'willow', 'aspen', 'filler', 'wallblocker', 'tro_', 'jungle'}
local NOT = {'rock', 'stone', 'boulder', 'stump', 'trunk', 'log', 'dead', 'sign', 'fence', 'pole', 'post', 'rail', 'grill', 'planter', 'root'}
local kinds = {}            -- shape file -> {crown radius, height} or false
local trees = {}            -- flat: x, y, foot, crown radius, height
local function kindOf(item, file)
  local name = (file:match('([^/\\]+)%.%w+$') or file):lower()
  for _, w in ipairs(NOT) do if name:find(w, 1, true) then return false end end
  for _, w in ipairs(TREE) do
    if name:find(w, 1, true) then
      local box = item:getObjBox()
      if not box then return false end
      local a, b = box.minExtents, box.maxExtents
      local wide, high = math.sqrt(math.max(0.01, (b.x - a.x) * (b.y - a.y))), b.z - a.z
      return high > 0.5 and {wide * 0.42, high} or false
    end
  end
  return false
end

function world.cover(x, y, z, ex, ey, ez)
  local forest = core_forest and core_forest.getForestObject()
  local data = forest and forest:getData()
  if not data then return 0 end
  -- the crowns that can be in the way stand towards the helicopter
  local ox, oy = ex - x, ey - y
  local len = math.sqrt(ox * ox + oy * oy)
  local shift = len > 1 and math.min(6, len / 4) / len or 0
  pos:set(x + ox * shift, y + oy * shift, z)
  local items = data:getItemsCircle(pos, 15)
  local n = 0
  for i = 1, math.min(#items, 90) do
    local item = items[i]
    local file = item:getData():getShapeFile()
    local kind = kinds[file]
    if kind == nil then kind = kindOf(item, file) kinds[file] = kind end
    if kind then
      local scale = item:getScale()
      if type(scale) ~= 'number' then scale = scale and scale.z or 1 end
      if kind[2] * scale > 4.5 then -- a bush hides nothing from above
        local p = item:getPosition()
        trees[n + 1], trees[n + 2], trees[n + 3], trees[n + 4], trees[n + 5] = p.x, p.y, p.z, kind[1] * scale, kind[2] * scale
        n = n + 5
      end
    end
  end
  return n > 0 and air.shade(trees, n, x, y, z, ex, ey, ez) or 0
end

local safeCover = world.cover
world.cover = function(...) -- maps from elsewhere can have odd forests: then do without
  local ok, value = pcall(safeCover, ...)
  if ok then return value end
  log('W', logTag, 'cannot read the trees of this map: ' .. tostring(value))
  world.cover = nil
  return 0
end
local readTrees = world.cover

-- Everything tall in the forest around a place, for flying low: trees, and masts with the wires between them. The same list as above.
-- Rays do not help here, they go through leaves, and a wire has nothing to hit.
local WIRES = {'power', 'pylon', 'telephone', 'telegraph', 'utility', 'electric', 'highvoltage'}
local tallKinds = {}        -- shape file -> {radius, height} or false
local function tallKind(item, file)
  local box = item:getObjBox()
  if not box then return false end
  local a, b = box.minExtents, box.maxExtents
  local wide, high = math.max(b.x - a.x, b.y - a.y), b.z - a.z
  if high < 3 then return false end
  local name = (file:match('([^/\\]+)%.%w+$') or file):lower()
  for _, w in ipairs(WIRES) do if name:find(w, 1, true) then return {math.max(wide * 0.5, 22), high} end end -- the wires hang between the masts
  return {wide * 0.5, high}
end
local function readTall(x, y, r)
  local forest = core_forest and core_forest.getForestObject()
  local data = forest and forest:getData()
  if not data then return trees, 0 end
  pos:set(x, y, 0)
  local items, n = data:getItemsCircle(pos, r), 0
  for i = 1, math.min(#items, 500) do
    local item = items[i]
    local file = item:getData():getShapeFile()
    local kind = tallKinds[file]
    if kind == nil then kind = tallKind(item, file) tallKinds[file] = kind end
    if kind then
      local scale = item:getScale()
      if type(scale) ~= 'number' then scale = scale and scale.z or 1 end
      if kind[2] * scale > 5 then
        local p = item:getPosition()
        trees[n + 1], trees[n + 2], trees[n + 3], trees[n + 4], trees[n + 5] = p.x, p.y, p.z, kind[1] * scale, kind[2] * scale
        n = n + 5
      end
    end
  end
  return trees, n
end
local function safeTall(...)
  local ok, list, n = pcall(readTall, ...)
  if ok then return list, n end
  log('W', logTag, 'cannot read the trees of this map: ' .. tostring(list))
  world.tall = nil
  return trees, 0
end

-- the roads of the map, to guess where the suspect is going
local function roads()
  local graphpath = map and map.getGraphpath and map.getGraphpath()
  if not graphpath or not graphpath.graph or not graphpath.positions then return end
  local at = vec3()
  return {graph = graphpath.graph, positions = graphpath.positions, radius = graphpath.radius, closest = function(x, y, z)
    at:set(x, y, z)
    return map.findClosestRoad(at, 40)
  end}
end

local function isNight()
  local env = core_environment
  if not env then return false end
  if env.getLightState then
    local light = env.getLightState()
    return light and light.isNight or false
  end
  local tod = env.getTimeOfDay and env.getTimeOfDay()
  return tod and tod.time and tod.time > 0.23 and tod.time < 0.77 or false -- 0 is noon, 0.5 midnight
end

---------------------------------------------------------------------------------------------------
-- The objects
---------------------------------------------------------------------------------------------------

local function object(name) return ids[name] and scenetree.findObjectById(ids[name]) or nil end

local function register(obj, name)
  local old = scenetree.findObject(name) -- left over from before a reload of the scripts
  if old then old:delete() end
  obj.canSave = false
  obj:registerObject(name)
  if not simObjectExists(obj) then error(name .. ' could not be made') end
  return obj:getId()
end

local function makeShape(file, name)
  if not FS:fileExists(file) then error(file .. ' is missing') end
  local obj = createObject('TSStatic')
  obj:setField('shapeName', 0, file)
  obj:setField('dynamic', 0, 'true')            -- it moves: no shortcuts for things that stand still
  obj:setField('collisionType', 0, 'None')      -- nothing can touch it, and moving it never rebuilds the physics
  obj:setField('decalType', 0, 'None')
  obj:setPosition(vec3(0, 0, -900))
  obj.scale = vec3(1, 1, 1)
  obj.hidden = true
  return register(obj, name)
end

local function makeSound()
  if not FS:fileExists(SOUND) then error(SOUND .. ' is missing') end
  local obj = createObject('SFXEmitter')
  obj = Sim.upcast(obj) or obj
  obj:setTransform(MatrixF(true))
  for field, value in pairs({fileName = SOUND, playOnAdd = 'false', isLooping = 'true', is3D = 'true', isStreaming = 'false', volume = '0.75', pitch = '1',
    referenceDistance = '35', maxDistance = '900', fadeInTime = '0.6', fadeOutTime = '0.6', sourceGroup = 'AudioChannelEnvironment'}) do obj:setField(field, 0, value) end
  return register(obj, 'policecommand_air_sound')
end

local function makeLamp()
  local obj = createObject('SpotLight')
  for field, value in pairs({range = LAMP_RANGE, innerAngle = 7, outerAngle = 15, color = '0.93 0.96 1 1', intensityUnit = 'cd', intensity = LAMP_POWER, castShadows = M.lampShadows, isEnabled = false}) do
    obj:setField(field, 0, tostring(value))
  end
  return register(obj, 'policecommand_air_lamp')
end

-- one that fails is left out for this map, the rest still works
local function make(name, build, ...)
  if ids[name] ~= nil then return end
  local ok, id = pcall(build, ...)
  ids[name] = ok and id or false
  if not ok then log('W', logTag, 'the helicopter goes without its ' .. name .. ': ' .. tostring(id)) end
end

-- Makes everything ready but unseen, so that nothing stutters when it is needed. Good moment: when the chase starts.
function M.prepare()
  if ids.body == nil then pcall(function() if FS:fileExists(MATERIALS) then loadJsonMaterialsFile(MATERIALS) end end) end
  make('body', makeShape, BODY, 'policecommand_air_body')
  make('rotor', makeShape, ROTOR, 'policecommand_air_rotor')
  if M.sound then make('sound', makeSound) end
  if M.lamp then make('lamp', makeLamp) end
end

local function setSound(on)
  if on == playing then return end
  playing = on
  local obj = object('sound')
  if obj then pcall(function() if on then obj:play() else obj:stop() end end) end
end

local function setLamp(on)
  if on == lit then return end
  lit = on
  local obj = object('lamp')
  if obj then
    obj:setField('isEnabled', 0, on and 'true' or 'false')
    pcall(function() obj:postApply() end)
  end
end

local function hide()
  setSound(false)
  setLamp(false)
  if not shown then return end
  shown = false
  for _, name in ipairs({'body', 'rotor'}) do
    local obj = object(name)
    if obj then obj.hidden = true end
  end
end

local function draw(dt)
  noseVec:set(h.dx, h.dy, h.dz)
  roofVec:set(h.ux, h.uy, h.uz)
  rot:setFromDir(noseVec, roofVec)
  local body, blades = object('body'), object('rotor')
  if body then body:setPosRot(h.x, h.y, h.z, rot.x, rot.y, rot.z, rot.w) end
  if blades then
    angle = (angle + SPIN * dt) % (2 * math.pi)
    spin:setFromAxisAngle(up, angle)
    full:setMul2(spin, rot) -- first turn on its own axis, then lean with the body
    blades:setPosRot(h.x + h.ux * ROTOR_UP, h.y + h.uy * ROTOR_UP, h.z + h.uz * ROTOR_UP, full.x, full.y, full.z, full.w)
  end
  if not shown then
    shown = true
    if body then body.hidden = false end
    if blades then blades.hidden = false end
  end

  local sound = object('sound')
  if sound then
    pos:set(h.x, h.y, h.z)
    sound:setPosition(pos)
    setSound(true)
  end

  local lamp = object('lamp')
  if lamp then
    setLamp(night and h.mode ~= 'leave' and h.distance < LAMP_RANGE)
    if lit then
      -- on the suspect while they see it, otherwise sweeping around the last place they know
      local k, reach = h.know, h.sees and 0 or 18
      local tx, ty = k.x + math.cos(h.time * 0.9) * reach, k.y + math.sin(h.time * 0.7) * reach
      local follow = math.min(1, dt * 5)
      if (aim.x - tx) ^ 2 + (aim.y - ty) ^ 2 > 80 * 80 then aim.x, aim.y, aim.z = tx, ty, k.z end
      aim.x, aim.y, aim.z = aim.x + (tx - aim.x) * follow + (h.sees and k.vx * dt * (1 - follow) or 0), aim.y + (ty - aim.y) * follow + (h.sees and k.vy * dt * (1 - follow) or 0), aim.z + (k.z - aim.z) * follow
      miss = math.sqrt((aim.x - k.x) ^ 2 + (aim.y - k.y) ^ 2 + (aim.z - k.z) ^ 2)
      local lx, ly, lz = h.x + h.dx * 1.2 - h.ux * 1.4, h.y + h.dy * 1.2 - h.uy * 1.4, h.z + h.dz * 1.2 - h.uz * 1.4
      noseVec:set(aim.x - lx, aim.y - ly, aim.z - lz)
      noseVec:normalize()
      if math.abs(noseVec.z) > 0.98 then roofVec:set(h.dx, h.dy, h.dz) else roofVec:set(0, 0, 1) end
      aimRot:setFromDir(noseVec, roofVec)
      lamp:setPosRot(lx, ly, lz, aimRot.x, aimRot.y, aimRot.z, aimRot.w)
    end
  end
end

---------------------------------------------------------------------------------------------------
-- For boxTest.lua
---------------------------------------------------------------------------------------------------

-- send it in; does nothing when it is already there
function M.start(opts)
  if h and not h.gone then return air.call(h) end
  M.prepare()
  h = air.new(opts)
  world.cover, world.tall, world.net = readTrees, safeTall, nil
  nightTimer, raysAt, rayRate = 0, 0, 0
end

-- suspect: x, y, z, vx, vy, speed; radio = true while a police car sees it; path = the road points ahead. Returns whether it sees the suspect.
function M.update(dt, suspect)
  if not h then return false end
  nightTimer = nightTimer - dt
  if nightTimer <= 0 then
    nightTimer, night = 2, isNight()
    world.night = night
    world.net = world.net or roads()
    rayRate, raysAt = (h.rays - raysAt) / 2, h.rays
  end
  local sees = air.update(h, suspect, world, dt)
  if h.gone then
    hide()
    h = nil
    return false
  end
  if h.visible then draw(dt) else hide() end
  return sees
end

-- the next thing to say on the radio: event, text (or nothing)
function M.news()
  local item = h and table.remove(h.news, 1)
  if item then return item.event, item.text end
end

-- it flies home; keep calling update until active() is false
function M.stop() if h then air.dismiss(h) end end

function M.active() return h ~= nil end

-- the suspect was put somewhere else: they did not see that
function M.forget(suspect) if h then air.forget(h, suspect, world) end end

-- how well the woods hide a car at this place, 0..1. Asks the forest nine times: not every frame
function M.thicket(x, y, z) return readTrees and world.cover and air.thicket(world.cover, x, y, z + 0.7) or readTrees and air.thicket(readTrees, x, y, z + 0.7) or 0 end

-- the game is paused: no sound (update turns it on again)
function M.pause() setSound(false) end

-- for the information window and the HUD; nil when there is no helicopter. The same table every time.
function M.state()
  if not h then return end
  state.name, state.x, state.y, state.z, state.dx, state.dy = 'Air 1', h.x, h.y, h.z, h.dx, h.dy
  state.sees, state.visible, state.mode, state.doing, state.distance = h.sees, h.visible, h.mode, air.words(h), h.distance
  -- m ahead of the suspect (behind = negative), m to its right, m above it; what it is up to: lead, pass, tunnel, hover, orbit, search, arrive, leave
  state.ahead, state.right, state.height = air.from(h)
  state.move, state.swing, state.speed, state.vx, state.vy = h.move, h.swing > 0, math.sqrt(h.vx * h.vx + h.vy * h.vy), h.vx, h.vy
  state.guess, state.guessIn, state.sure = h.guess, h.guess and h.guessIn or nil, h.guess and h.sure or nil -- the exit it expects at the next junction: left, right, straight; m to it; 0..1
  state.lamp, state.light = lit, lit and h.sees and miss < 5 or false -- the lamp is on; its light is on the suspect
  state.fuel, state.cover, state.rays, state.drawn, state.night = h.fuel, h.cover, rayRate, ids.body and true or false, night
  return state
end

-- everything gone at once: test stopped, map closing, scripts reloading
function M.cleanup()
  hide()
  for name in pairs(ids) do
    local obj = object(name)
    if obj then pcall(function() obj:delete() end) end
  end
  table.clear(ids)
  table.clear(kinds)
  table.clear(tallKinds)
  world.net = nil
  h, shown, playing, lit = nil, false, false, false
end

return M
