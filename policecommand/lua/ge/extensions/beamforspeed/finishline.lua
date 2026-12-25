-- The finish of a street race: a wide checkered band across the road and a gate with a checkered beam over it, to be seen from far away.
-- The gate is made of four shapes that stand still (dev_tests/make_finish.py makes them) and are only shown while a race goes to them; the band is a picture laid on
-- the road, the way the game draws its route arrows. No walls: nobody can crash into the posts.

local M = {}

local ART = '/art/beamforspeed/'
local MATERIALS = ART .. 'finish.materials.json'
local BAND = 'art/beamforspeed/finish.color.png' -- 16 fields wide, 4 deep
local DEEP, HIGH, BEYOND = 5, 5.4, 1.1    -- m: the band along the road, the beam above it, the posts beside it
local NEAR = 350                          -- m from which the band is laid
local NAMES = {'beamforspeedPost1', 'beamforspeedPost2', 'beamforspeedBeam', 'beamforspeedSign'}
local FILES = {'post.dae', 'post.dae', 'beam.dae', 'sign.dae'}

local ids = {}                            -- of the shapes, false = could not be made
local spot                                -- {x, y, ...}: where the line is now, nil = nowhere
local band, list                          -- the picture on the road
local loaded, failed

local function find(i)
  if ids[i] == nil then
    ids[i] = false
    if not loaded then
      loaded = true
      if FS:fileExists(MATERIALS) then loadJsonMaterialsFile(MATERIALS) end
    end
    local file = ART .. FILES[i]
    if not FS:fileExists(file) then error(file .. ' is missing') end
    local old = scenetree.findObject(NAMES[i]) -- left over from before a reload of the scripts
    if old then old:delete() end
    local obj = createObject('TSStatic')
    obj:setField('shapeName', 0, file)
    obj:setField('dynamic', 0, 'true')
    obj:setField('collisionType', 0, 'None')
    obj:setField('decalType', 0, 'None')
    obj.canSave, obj.hidden = false, true
    obj:registerObject(NAMES[i])
    ids[i] = obj:getId()
  end
  return ids[i] and scenetree.findObjectById(ids[i]) or nil
end

local function stand(i, x, y, z, rot, sx, sy, sz)
  local obj = find(i)
  if not obj then return end
  obj:setPosRot(x, y, z, rot.x, rot.y, rot.z, rot.w)
  obj:setScale(vec3(sx, sy, sz))
  obj.hidden = false
end

local function ground(x, y, z)
  local g = be:getSurfaceHeightBelow(vec3(x, y, z + 2.5))
  return g and math.abs(g - z) < 3 and g or z
end

-- track: a route of raceRoute.lua, s: m along it
function M.show(track, s)
  local x, y, z, dx, dy = track:at(s, 0)
  if spot and spot.x == x and spot.y == y then return end
  local half = track:halfAt(s) + 0.4
  local _, _, before = track:at(math.max(0, s - 4), 0)
  local _, _, after = track:at(s + 4, 0)
  local slope = (after - before) / 8
  local n = 1 / math.sqrt(1 + slope * slope)
  spot = {x = x, y = y}
  band = band or {texture = BAND, position = vec3(), forwardVec = vec3(), normal = vec3(), scale = vec3(), color = ColorF(1, 1, 1, 0.95), fadeStart = 400, fadeEnd = 500}
  list = list or {band}
  band.position:set(x, y, ground(x, y, z))
  band.forwardVec:set(dx * n, dy * n, slope * n)
  band.normal:set(-dx * n * slope * n, -dy * n * slope * n, n * n)
  band.scale:set(half * 2, DEEP, 1.6)
  if failed then return end
  local ok, err = pcall(function()
    local rot = quatFromDir(vec3(dx, dy, 0), vec3(0, 0, 1)) -- +Y of the shapes looks along the road
    local out = half + BEYOND
    local ax, ay, bx, by = x + dy * out, y - dx * out, x - dy * out, y + dx * out
    local za, zb = ground(ax, ay, z), ground(bx, by, z)
    local top = math.max(z, za, zb) + HIGH
    stand(1, ax, ay, za - 0.3, rot, 1, 1, top + 1.2 - za + 0.3)
    stand(2, bx, by, zb - 0.3, rot, 1, 1, top + 1.2 - zb + 0.3)
    stand(3, x, y, top, rot, out * 2, 1, 1)
    stand(4, x, y, top, rot, 1, 1, 1)
  end)
  if not ok then failed = true log('E', 'beamforspeed_races', 'The finish gate can not be built: ' .. tostring(err)) end
end

function M.update(x, y) -- every order of the race: the band is handed over again and again, or it is gone
  M.lay = spot ~= nil and (x - spot.x) ^ 2 + (y - spot.y) ^ 2 < NEAR * NEAR
end
function M.draw() -- every picture
  if spot and M.lay then Engine.Render.DynamicDecalMgr.addDecals(list, 1) end
end

function M.hide()
  if not spot then return end
  spot, M.lay = nil, false
  for i = 1, #NAMES do
    local obj = ids[i] and scenetree.findObjectById(ids[i])
    if obj then obj.hidden = true end
  end
end

function M.remove()
  spot, M.lay = nil, false
  for i = 1, #NAMES do
    local obj = ids[i] and scenetree.findObjectById(ids[i])
    if obj then obj:delete() end
    ids[i] = nil
  end
  failed = nil
end

return M
