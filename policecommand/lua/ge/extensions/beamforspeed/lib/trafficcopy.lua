-- The rigid copies of the cars: reads the finished body of a car that stands there, writes it down as a shape and makes the objects that
-- are moved along the roads. This one does call the game (the maths is in trafficshape.lua).
-- A model: {name, folder = of its materials, own = true (it keeps its own colours: police cars), day, night = files of its shapes,
-- free = {day = {}, night = {}} = objects nobody uses, made = how many there are}

local shapeLib = require('/lua/ge/extensions/beamforspeed/lib/trafficshape')

local M = {}
local abs, floor, format = math.abs, math.floor, string.format

M.FOLDER = '/settings/beamforspeed/traffic/'
-- Of the shapes: a new number makes them all again. Those of version 1 could not be seen in the game (see nodeName in trafficshape.lua), those of
-- version 2 had no rims in their tyres and holes from afar, those of version 3 had no second texture map (black police cars) and torn liveries
M.VERSION = 5 -- those of version 4 had every hose and spring of the police cars in them (see slim.lua)
M.FINISH = {metallic = 0.35, roughness = 0.5, clearcoat = 1, clearcoatRoughness = 0.06} -- copies and real cars shine alike
local FINISH = M.FINISH

local paints, group, turnedNormals = {}, nil, nil

-- How much bigger than it is the game takes everything for when it chooses between fine and coarse: the player's Mesh quality. Only read, never set.
-- It is in the names of the files, so another setting makes the copies again
local bigger
local function meshSetting()
  if not bigger then
    local ok, v = pcall(function() return tonumber(VariableRegistry.get('$pref::TS::detailAdjust', 1)) end)
    bigger = ok and v and v >= 0.25 and v <= 5 and v or 1
  end
  return bigger
end
M.meshSetting = meshSetting

local function fileName(name, ending) return format('%s%s_%d_%d%s', M.FOLDER, name, M.VERSION, floor(meshSetting() * 100 + 0.5), ending) end
local function infoFile(name) return fileName(name, '.json') end

---------------------------------------------------------------------------------------------------
-- Colours
---------------------------------------------------------------------------------------------------

-- The paint of a car gets its shine from the car. A copy has no car, so it needs a paint of its own. folder: of the car's model
local function makePaints(folder)
  if paints[folder] then return paints[folder] end
  local mine, all = {}, {}
  paints[folder] = mine
  local file = M.FOLDER .. (folder == 'simple_traffic' and 'paint' or 'paint_' .. folder) .. '.materials.json'
  for _, path in ipairs(FS:findFiles('/vehicles/' .. folder .. '/', '*.materials.json', -1, true, false) or {}) do
    for name, def in pairs(jsonReadFile(path) or {}) do
      local colored = false
      if type(def) == 'table' and type(def.Stages) == 'table' then
        for _, stage in ipairs(def.Stages) do colored = colored or type(stage) == 'table' and stage.instanceDiffuse == true end
      end
      if colored then
        local copy = deepcopy(def)
        copy.name, copy.mapTo, copy.persistentId = 'bfs_' .. name, 'bfs_' .. name, nil
        for _, stage in ipairs(copy.Stages) do
          if type(stage) == 'table' and stage.instanceDiffuse == true then
            stage.metallicFactor, stage.roughnessFactor = FINISH.metallic, FINISH.roughness
            stage.clearCoatFactor, stage.clearCoatRoughnessFactor = FINISH.clearcoat, FINISH.clearcoatRoughness
          end
        end
        mine[name], all[copy.name] = true, copy
      end
    end
  end
  if next(all) then
    jsonWriteFile(file, all, true)
    loadJsonMaterialsFile(file)
  end
  return mine
end
M.makePaints = makePaints

function M.color(p) return format('%.4f %.4f %.4f 1', p[1] ^ 2.2, p[2] ^ 2.2, p[3] ^ 2.2) end -- as the copies want it

function M.colorsOf(veh) -- of a car that keeps its own
  local out = {}
  for i, c in ipairs({veh.color, veh.colorPalette0, veh.colorPalette1}) do
    out[i] = format('%.4f %.4f %.4f 1', c.x or c[1], c.y or c[2], c.z or c[3])
  end
  return out
end

---------------------------------------------------------------------------------------------------
-- Shapes
---------------------------------------------------------------------------------------------------

local function text(s) return type(s) == 'string' and s or require('ffi').string(s) end

-- where the liveries are: nearly every skin of the game is painted on the second map of the car (diffuseMapUseUV = 1)
local function secondMap(mesh, points)
  local ok, uv = pcall(function()
    if tonumber(mesh.uv2Count) ~= tonumber(points) then return end
    local list = require('ffi').new('float[?]', points * 2)
    return mesh:uv2Get(list) and list or nil
  end)
  return ok and uv or nil
end

-- The finished body of a car as the graphics card has it. The game's own exporter (util/export.lua) reads it the same way.
-- turned: are the normals stored like the points (height second), or height last?
local function readBody(veh, id, turned)
  local ffi = require('ffi')
  local mesh = GPUMesh.bng_getGPUMesh(id)
  if not mesh or mesh.verticesCount == 0 then return nil, 'no mesh' end
  local ok, shape = pcall(function()
    local n = mesh.verticesCount
    local pos, normal = ffi.new('float[?]', n * 3), ffi.new('float[?]', mesh.normalsCount * 3)
    local uv, index = ffi.new('float[?]', mesh.uv1Count * 2), ffi.new('unsigned int[?]', mesh.indicesCount)
    if not (mesh:verticesGet(pos) and mesh:normalsGet(normal) and mesh:uv1Get(uv) and mesh:indicesGet(index)) then error('unreadable', 0) end
    local uv2 = secondMap(mesh, n)
    local f, u = veh:getDirectionVector(), veh:getDirectionVectorUp()
    local r = f:cross(u)
    local fx, fy, fz, ux, uy, uz, rx, ry, rz = f.x, f.y, f.z, u.x, u.y, u.z, r.x, r.y, r.z
    local function own(x, y, z) return x * rx + y * ry + z * rz, x * fx + y * fy + z * fz, x * ux + y * uy + z * uz end
    local source = {
      pos = function(i) return own(pos[i * 3], -pos[i * 3 + 2], pos[i * 3 + 1]) end,
      normal = function(i)
        if turned then return own(normal[i * 3], -normal[i * 3 + 2], normal[i * 3 + 1]) end
        return own(normal[i * 3], normal[i * 3 + 1], normal[i * 3 + 2])
      end,
      uv = function(i) return uv[i * 2], 1 - uv[i * 2 + 1] end,
      uv2 = uv2 and function(i) return uv2[i * 2], 1 - uv2[i * 2 + 1] end,
      index = function(k) return index[k] end,
    }
    local names, out = veh:getMaterialNames(), shapeLib.new(mesh.indicesCount / 3 > shapeLib.BIG)
    for i = 0, mesh.flexmeshesCount - 1 do
      local part = mesh:flexmeshes(i)
      local pieces = ffi.new('gpuPrimitive_t[?]', part.primitivesCount)
      part:primitivesGet(pieces)
      for k = 0, part.primitivesCount - 1 do
        shapeLib.add(out, source, text(part.meshName), names[pieces[k].materialId + 1], pieces[k].startIndex, pieces[k].indexCount)
      end
    end
    for i = 0, tonumber(mesh.propmeshesCount or 0) - 1 do -- the rims: each has its own points, its own place and its own rotation
      local done, why = pcall(function()
        local prop = mesh:propmeshes(i)
        local name = text(prop.meshName)
        if not name:lower():find('wheel') and not name:lower():find('hubcap') then return end
        local points = tonumber(prop.verticesCount)
        local p, q, t, list = ffi.new('float[?]', points * 3), ffi.new('float[?]', prop.normalsCount * 3), ffi.new('float[?]', prop.uv1Count * 2), ffi.new('unsigned int[?]', prop.indicesCount)
        local pieces = ffi.new('gpuPrimitive_t[?]', prop.primitivesCount)
        if not (prop:verticesGet(p) and prop:normalsGet(q) and prop:uv1Get(t) and prop:indicesGet(list) and prop:primitivesGet(pieces)) then error('unreadable', 0) end
        local at, rot, t2 = prop.position, prop.rotation, secondMap(prop, points)
        local function turn(x, y, z, sign) -- by the rotation of the prop, then into the car's directions
          local a, b, c, w = rot.x * sign, rot.y * sign, rot.z * sign, rot.w
          local tx, ty, tz = 2 * (b * z - c * y), 2 * (c * x - a * z), 2 * (a * y - b * x)
          return own(x + w * tx + b * tz - c * ty, y + w * ty + c * tx - a * tz, z + w * tz + a * ty - b * tx)
        end
        local parts = {}
        for k = 0, prop.primitivesCount - 1 do parts[k + 1] = {names[pieces[k].materialId + 1], pieces[k].startIndex, pieces[k].indexCount} end
        local x, y, z = own(at.x, at.y, at.z)
        shapeLib.addProp(out, {count = points, pos = function(k) return p[k * 3], -p[k * 3 + 2], p[k * 3 + 1] end,
          normal = function(k) if turned then return q[k * 3], -q[k * 3 + 2], q[k * 3 + 1] end return q[k * 3], q[k * 3 + 1], q[k * 3 + 2] end,
          uv = function(k) return t[k * 2], 1 - t[k * 2 + 1] end, uv2 = t2 and function(k) return t2[k * 2], 1 - t2[k * 2 + 1] end, index = function(k) return list[k] end}, name, parts,
          {function(a, b, c) return turn(a, b, c, -1) end, function(a, b, c) return turn(a, b, c, 1) end}, x, y, z)
      end)
      if not done then out.noProp = tostring(why) end
    end
    return out
  end)
  mesh:free()
  if not ok then return nil, shape end
  return shape
end

-- which = 'day' or 'night' (its lights are on). body: {front, right, up} = as traffic.lua has measured it, kept for the next time
function M.bake(body, veh, model, which)
  local mine = makePaints(model.folder)
  local shape, why = readBody(veh, body.id, turnedNormals or false)
  if not shape then return nil, why end
  if turnedNormals == nil then
    local other = readBody(veh, body.id, true)
    turnedNormals = other ~= nil and shapeLib.agreement(other) > shapeLib.agreement(shape)
    if turnedNormals then shape = other end
  end
  local two
  for _, g in ipairs(shape.order) do two = two or g.two end
  local wheels, caps, rims = #shape.wheels, shapeLib.closeWheels(shape), 0
  for _, w in ipairs(shape.wheels) do if w.rim then rims = rims + 1 end end
  if which == 'day' then
    log(caps > 0 and 'W' or 'I', 'beamforspeed', format('Traffic: the shape of %s has %d tyres, %d with a rim of their own, %d closed with a plain cap%s, %d triangles, %s', model.name, wheels, rims, caps, shape.noProp and ' (' .. shape.noProp .. ')' or '', shape.triangles, two and 'both texture maps' or 'one texture map'))
  end
  local info
  info, why = shapeLib.finish(shape)
  if not info then return nil, why end
  if abs(info.length - veh:getInitialLength()) > 1 or abs(info.width - veh:getInitialWidth()) > 0.8 then return nil, 'not the size of the car' end
  local file = fileName(model.name .. '_' .. which, '.dae')
  if not writeFile(file, (shapeLib.text(shape, function(name) return mine[name] and 'bfs_' .. name or name end, meshSetting()))) then return nil, 'cannot write ' .. file end
  model[which], model.height = file, info.height
  if model.own and not model.colors then model.colors = M.colorsOf(veh) end
  if which == 'night' then
    model.known = {day = model.day, night = model.night, length = body.length, width = body.width, height = info.height,
      colors = model.colors, front = body.front, right = body.right, up = body.up}
    jsonWriteFile(infoFile(model.name), model.known, true)
  end
  return true
end

function M.onDisk(model) -- true: its shapes are there from an earlier time. model.known = how its car was measured then
  local info = jsonReadFile(infoFile(model.name))
  if type(info) ~= 'table' or not info.day or not info.night or model.own and not info.colors or not FS:fileExists(info.day) or not FS:fileExists(info.night) then return end
  model.day, model.night, model.colors, model.height = info.day, info.night, info.colors, info.height
  if info.up then model.known = info end
  return true
end

---------------------------------------------------------------------------------------------------
-- Objects
---------------------------------------------------------------------------------------------------

local function refresh(o) if o.updateInstanceRenderData then o:updateInstanceRenderData() end end -- without it colours and hiding may not reach the picture

function M.make(model, which)
  if not group then
    group = createObject('SimGroup')
    group.canSave = false
    group:registerObject(Sim.getUniqueName('beamforspeedTraffic'))
  end
  local o = createObject('TSStatic')
  o:setField('shapeName', 0, model[which])
  o:setField('dynamic', 0, 'true')
  o:setField('collisionType', 0, 'None')
  o:setField('decalType', 0, 'None')
  o.canSave = false
  o.useInstanceRenderData = true
  if model.colors then
    o:setField('instanceColor', 0, model.colors[1])
    o:setField('instanceColor1', 0, model.colors[2])
    o:setField('instanceColor2', 0, model.colors[3])
  end
  o:registerObject(Sim.getUniqueName('beamforspeedCopy'))
  if not simObjectExists(o) then error('the shape does not load: ' .. tostring(model[which]), 0) end
  group:addObject(o)
  o:setHidden(true)
  refresh(o)
  model.made = model.made + 1
  return {obj = o, model = model, which = which, shown = false}
end

function M.paint(copy, color)
  if copy.model.colors or copy.color == color then return end
  copy.color = color
  copy.obj:setField('instanceColor', 0, color)
  copy.obj:setField('instanceColor1', 0, color)
  copy.obj:setField('instanceColor2', 0, color)
  refresh(copy.obj)
end

function M.show(copy, yes)
  if copy.shown == yes then return end
  copy.shown = yes
  copy.obj:setHidden(not yes)
  refresh(copy.obj)
end

function M.size(copy) -- of its box in the world, as the game sees it: length and width depend on the way it looks
  local box = copy.obj:getWorldBox():getExtents()
  return box.x, box.y, box.z
end

function M.delete(copy) copy.obj:delete() end
function M.stop()
  local g = group
  group, paints = nil, {}
  if g then g:delete() end
end

return M
