-- What a robbery shows in the world: the circle of light behind the truck where the player has to stand, and the bags of money that jump from
-- the back of the truck into his car, each with its sound. The rules are in lib/eventrobbery.lua, events.lua passes its orders on.
-- One light, one picture on the road and at most six bags, made once on the loading screen and hidden when they are not needed.
-- The shapes come from dev_tests/make_cash.py. bag: 1 high, stands on the origin, its sign towards -Y. zone: radius 1, height 1.

local M = {}

local ART, STRIP = '/art/beamforspeed/', 'art/strip/'
local MATERIALS = ART .. 'cash.materials.json'
local BAGS = 6                            -- in the air at the same time
local FLIGHT = 0.8                        -- s a bag needs
local HIGH = 1.7                          -- m of light above the road
M.RADIUS = 5.2                            -- m of the circle
M.BEHIND = 3.4                            -- m from the back doors to its middle: with the nose at the doors one stands well inside
local ROOM = 2.4                          -- m behind the middle that have to be free of walls

local min, max, sin, abs, sqrt, floor = math.min, math.max, math.sin, math.abs, math.sqrt, math.floor

local objects, shown = {}, {}             -- by name: id or false; what it shows now
local ready                               -- nil: not tried yet, false: no shapes, plain spheres and lines instead
local zone = {on = false, level = 0, time = 0, green = 0}
local bags, nextSound = {}, 0
for i = 1, BAGS do bags[i] = {time = false, name = 'beamforspeedBag' .. i} end
local size, rot, color, decal, decals, a, b, dir, up -- made once, when the game's types are there
local bright = 1
local plain = {}                          -- the edge of the circle, for the plain way

local function types()
  if size then return end
  size, rot, a, b, dir, up = vec3(1, 1, 1), quat(), vec3(), vec3(), vec3(), vec3(0, 0, 1)
  color = ColorF(0.45, 1, 0.7, 0.6)
end

local function find(name) local id = objects[name] return id and scenetree.findObjectById(id) or nil end

local function shape(name, file)
  if objects[name] then return true end
  if not FS:fileExists(file) then error(file .. ' is missing') end
  local old = scenetree.findObject(name)  -- left over from before a reload of the scripts
  if old then old:delete() end
  local obj = createObject('TSStatic')
  obj:setField('shapeName', 0, file)
  obj:setField('dynamic', 0, 'true')
  obj.useInstanceRenderData = true
  obj:setField('collisionType', 0, 'None')
  obj:setField('decalType', 0, 'None')
  obj.hidden = true
  obj.canSave = false
  obj:registerObject(name)
  if not simObjectExists(obj) then error(name .. ' could not be made') end
  objects[name], shown[name] = obj:getId(), nil
end

-- on the loading screen: nothing has to be made while somebody drives
function M.prepare()
  if ready ~= nil then return ready end
  types()
  local ok, err = pcall(function()
    if FS:fileExists(MATERIALS) then loadJsonMaterialsFile(MATERIALS) end
    shape('beamforspeedZone', ART .. 'zone.dae')
    for i = 1, BAGS do shape(bags[i].name, ART .. 'bag.dae') end
  end)
  if not ok then log('W', 'beamforspeed', 'No shapes for the money, plain ones instead: ' .. tostring(err)) end
  ready = ok
  local fine, there = pcall(function() return Engine.Render.DynamicDecalMgr.addDecals and FS:fileExists(STRIP .. 'cash_zone.png') end)
  if fine and there then
    decal = {texture = STRIP .. 'cash_zone.png', position = vec3(), forwardVec = vec3(0, 1, 0), normal = vec3(0, 0, 1), scale = vec3(), color = ColorF(1, 1, 1, 1), fadeStart = 200, fadeEnd = 260}
    decals = {decal}
  end
  return ok
end

-- the colour of a shape, in steps, so that the game is only told about a change. level: 0 hides it
local function tint(name, r, g, bl, level)
  local obj = find(name)
  if not obj then return end
  local step = max(0, min(20, floor(level * 20 + 0.5)))
  local key = step == 0 and 0 or step * 1000 + floor(r * 20 + 0.5)
  if shown[name] ~= key then
    if step == 0 or (shown[name] or 0) == 0 then obj.hidden = step == 0 end
    shown[name] = key
    if step > 0 then
      local k = step / 20
      obj:setField('instanceColor', 0, string.format('%.3f %.3f %.3f 1', r * k, g * k, bl * k))
      obj:updateInstanceRenderData()
    end
  end
  return step > 0 and obj or nil
end

local function ground(x, y, z)
  a:set(x, y, z + 1.5)
  return be:getSurfaceHeightBelow(a)
end

---------------------------------------------------------------------------------------------------
-- Where to stand
---------------------------------------------------------------------------------------------------

-- The first free side of this vehicle: behind it, else beside it, else in front of it. Returns the middle of the circle, its radius, where the
-- bags come out, and which side it is. When there is a wall on every side: all round it
function M.place(id)
  local veh = id and getObjectByID(id)
  if not veh then return end
  types()
  local cx, cy, cz = be:getObjectOOBBCenterXYZ(id)
  local d = veh:getDirectionVector()
  local flat = sqrt(d.x * d.x + d.y * d.y)
  local dx, dy = 0, 1
  if flat > 0.2 then dx, dy = d.x / flat, d.y / flat end
  local low, reachB, reachS = 0, 0, 0
  for i = 0, 2 do -- how far its body goes, however it lies
    local ax, ay, az = be:getObjectOOBBHalfAxisXYZ(id, i)
    reachB, reachS, low = reachB + abs(ax * dx + ay * dy), reachS + abs(ax * dy - ay * dx), low + abs(az)
  end
  local floor_ = cz - low
  local bx, by, bz = cx - dx * reachB, cy - dy * reachB, max(floor_ + 0.9, cz)
  for i, side in ipairs({'behind', 'right', 'left', 'front'}) do
    local ux, uy, reach = -dx, -dy, reachB
    if i == 2 then ux, uy, reach = dy, -dx, reachS elseif i == 3 then ux, uy, reach = -dy, dx, reachS elseif i == 4 then ux, uy = dx, dy end
    local x, y = cx + ux * (reach + M.BEHIND), cy + uy * (reach + M.BEHIND)
    local z = ground(x, y, floor_ + 0.5)
    if z and abs(z - floor_) < 1.6 then
      a:set(cx, cy, floor_ + 0.9)
      dir:set(ux, uy, (z - floor_) / (reach + M.BEHIND))
      dir:normalize()
      local far = reach + M.BEHIND + ROOM
      if castRayStatic(a, dir, far) >= far - 0.05 then return x, y, z, M.RADIUS, bx, by, bz, side end
    end
  end
  return cx, cy, floor_, max(reachB, reachS) + 5, bx, by, bz, 'all round'
end

-- inside: the player stands in it. Called again and again as long as there is money to fetch
function M.zone(x, y, z, r, inside)
  local far = not zone.on or (zone.x - x) ^ 2 + (zone.y - y) ^ 2 > 0.25
  if far then
    zone.level = zone.on and zone.level or 0
    for i = #plain, 1, -1 do plain[i] = nil end
  end
  if not zone.on then nextSound = 0 end
  if not zone.on and core_environment and core_environment.getLightState then -- against daylight it has to be brighter
    local ok, light = pcall(core_environment.getLightState)
    bright = ok and light and light.isNight and 0.6 or 1
  end
  zone.on, zone.x, zone.y, zone.z, zone.r, zone.inside = true, x, y, z, r, inside and true or false
end

-- one bag, from here into the player's car
function M.bag(x, y, z)
  nextSound = nextSound + 1
  M.sound('cash')
  for _, g in ipairs(bags) do
    if not g.time then
      g.time, g.x, g.y, g.z = 0, x, y, z
      g.side = (nextSound % 3 - 1) * 0.35
      return true
    end
  end
  return false
end

function M.sound(name) -- on the channel of our other sounds, see ear() in main.lua
  local file = '/art/sound/beamforspeed/' .. name .. '.ogg'
  if not FS:fileExists(file) then return end -- a copy of the mod without this sound stays silent
  local ok, id = pcall(function() return Engine.Audio.intercomPlayPacenote({filename = file}) end)
  if not ok or not id then pcall(Engine.Audio.playOnce, 'AudioGui', file, {volume = 1}) end
end

---------------------------------------------------------------------------------------------------
-- Every picture
---------------------------------------------------------------------------------------------------

local BLUE, GREEN = {0.42, 0.78, 1}, {0.40, 1, 0.62}

local function drawZone(dt)
  zone.time = zone.time + dt
  zone.level = zone.on and min(1, zone.level + dt / 0.4) or max(0, zone.level - dt / 0.3)
  if zone.level <= 0 then
    if zone.lit then zone.lit = false tint('beamforspeedZone', 0, 0, 0, 0) end
    return
  end
  zone.lit = true
  zone.green = zone.inside and min(1, zone.green + dt / 0.25) or max(0, zone.green - dt / 0.25)
  local k, wave = zone.green, 0.88 + 0.12 * sin(zone.time * 3)
  local r, g, bl = BLUE[1] + (GREEN[1] - BLUE[1]) * k, BLUE[2] + (GREEN[2] - BLUE[2]) * k, BLUE[3] + (GREEN[3] - BLUE[3]) * k
  local level = zone.level * wave
  if decal then
    local s, c, turn = zone.r * 2 * 1.08, decal.color, zone.time * 0.25
    decal.position:set(zone.x, zone.y, zone.z)
    decal.forwardVec:set(sin(turn), math.cos(turn), 0)
    decal.scale:set(s, s, 1.6)
    c.r, c.g, c.b, c.a = r * 1.7 * bright, g * 1.7 * bright, bl * 1.7 * bright, 0.85 * level
    Engine.Render.DynamicDecalMgr.addDecals(decals, 1)
  end
  local obj = ready and tint('beamforspeedZone', r, g, bl, level * bright)
  if obj then
    obj:setPosRot(zone.x, zone.y, zone.z, 0, 0, 0, 1)
    size:set(zone.r, zone.r, HIGH)
    obj:setScale(size)
  elseif not decal or not ready then -- the plain way: a line on the road
    if not plain[1] then
      for i = 0, 31 do
        local w = i / 16 * math.pi
        local x, y = zone.x + sin(w) * zone.r, zone.y + math.cos(w) * zone.r
        local h = ground(x, y, zone.z)
        plain[i + 1] = vec3(x, y, (h and abs(h - zone.z) < 1.5 and h or zone.z) + 0.08)
      end
    end
    color.r, color.g, color.b, color.a = r, g, bl, 0.8 * level
    for i = 1, 32 do debugDrawer:drawCylinder(plain[i], plain[i % 32 + 1], 0.05, color) end
  end
end

local function drawBags(me, dt)
  for _, bag in ipairs(bags) do
    if bag.time then
      bag.time = bag.time + dt
      local t = bag.time / FLIGHT
      if t >= 1 or not me or not me.x then
        bag.time = false
        tint(bag.name, 0, 0, 0, 0)
      else
        local s = t * t * (3 - 2 * t) * 0.5 + t * 0.5 -- out of the door, over the top, into the car
        local tx, ty, tz = me.x, me.y, (me.z or bag.z) + 0.35
        local wide = sqrt((tx - bag.x) ^ 2 + (ty - bag.y) ^ 2)
        local arc = 4 * s * (1 - s)
        local off = bag.side * arc
        local x, y = bag.x + (tx - bag.x) * s + (ty - bag.y) / max(1, wide) * off, bag.y + (ty - bag.y) * s - (tx - bag.x) / max(1, wide) * off
        local z = bag.z + (tz - bag.z) * s + arc * (1.1 + 0.08 * min(20, wide))
        local big = 0.80 * min(1, 0.45 + t * 4) * (t > 0.8 and 1 - (t - 0.8) * 3 or 1)
        local obj = ready and tint(bag.name, GREEN[1], GREEN[2], GREEN[3], min(1, t * 8) * (t > 0.85 and (1 - t) / 0.15 or 1) * (0.75 + 0.25 * bright))
        if obj then
          -- its sign towards the camera, swinging a little
          local cam = core_camera and core_camera.getPosition and core_camera.getPosition()
          local turn = (cam and math.atan2(y - cam.y, x - cam.x) or 0) + 0.45 * sin(t * 7 + bag.side * 5)
          dir:set(math.cos(turn), sin(turn), 0)
          rot:setFromDir(dir, up)
          obj:setPosRot(x, y, z - big * 0.4, rot.x, rot.y, rot.z, rot.w)
          size:set(big, big, big)
          obj:setScale(size)
        elseif not ready then
          a:set(x, y, z) b:set(x, y, z + big * 0.45)
          color.r, color.g, color.b, color.a = GREEN[1], GREEN[2], GREEN[3], 0.6
          debugDrawer:drawSphere(a, big * 0.36, color)
          debugDrawer:drawSphere(b, big * 0.16, color)
        end
      end
    end
  end
end

-- me: the player {x, y, z}. Costs nothing as long as there is nothing to show
function M.update(me, dt)
  if ready == nil then return end
  if zone.on or zone.lit then drawZone(dt) end
  drawBags(me, dt)
end

function M.off() zone.on = false end      -- the light goes out, bags in the air still arrive

function M.remove()                       -- the mode ends, or the map
  zone.on, zone.lit, zone.level = false, false, 0
  for _, bag in ipairs(bags) do bag.time = false end
  for name, id in pairs(objects) do
    local obj = id and scenetree.findObjectById(id)
    if obj then obj:delete() end
    objects[name], shown[name] = nil, nil
  end
  decal, decals, ready = nil, nil, nil
end

-- for the tests
function M.state()
  local n = 0
  for _, bag in ipairs(bags) do if bag.time then n = n + 1 end end
  return {zone = zone.on, level = zone.level, bags = n, ready = ready}
end

return M
